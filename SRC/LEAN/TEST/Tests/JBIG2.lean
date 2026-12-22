import LeanPdf.Quarantine.JBIG2
import LeanPdf.Core.Raster.Image

/-!
# Embedded JBIG2 adapter (Plan.md §3, decoder integration plan §9, ISO 32000-1 §7.4.7)

These synthetic streams use short segment headers and a single MMR-coded
pattern. The expected samples, colours and stencil coverage are literal.
-/

namespace LeanPdf.Tests.JBIG2

open LeanPdf.Quarantine.JBIG2

private abbrev Bytes := List UInt8

private def u32 (n : Nat) : Bytes :=
  [(n >>> 24).toUInt8, (n >>> 16).toUInt8, (n >>> 8).toUInt8, n.toUInt8]

private def segment (id kind page : Nat) (payload : Bytes) (refs : List Nat := [])
    (keep := false) : ByteArray :=
  let flags := refs.length * 32 + keep.toNat
  ⟨(u32 id ++ [kind.toUInt8, flags.toUInt8] ++ refs.map Nat.toUInt8 ++
    [page.toUInt8] ++ u32 payload.length ++ payload).toArray⟩

private def info (w h : Nat) (black := false) (page := 1) (id := 1) : ByteArray :=
  let stripe : Bytes := if h == 0xffffffff then [128, 4] else [0, 0]
  segment id 48 page (u32 w ++ u32 h ++ List.replicate 8 0 ++ [if black then 4 else 0] ++ stripe)

-- One 1×1 black pattern. Against the initial white reference line the
-- two changes are V(-1), V(0), coded 010 1 with four padding bits.
private def patterns (keep := true) : ByteArray :=
  segment 0 16 0 ([1, 1, 1] ++ u32 0 ++ [0x50]) [] keep

-- One grid cell and one pattern require zero grey-scale bit planes.
private def image (x : Nat) (op : UInt8 := 0) (black := false) : ByteArray :=
  let region := u32 1 ++ u32 1 ++ u32 x ++ u32 0 ++ [op, 1]
  let grid := u32 1 ++ u32 1 ++ u32 0 ++ u32 0 ++ [1, 0, 0, 0]
  info 2 1 black ++ segment 2 22 1 (region ++ grid) [0]

private def require (label : String) (ok : Bool) : Except Error Unit :=
  unless ok do throw (.malformed 0 label)

private def malformed (r : Except Error ByteArray) (offset : Option Nat := none) : Bool :=
  match r with
  | .error (.malformed pos _) => offset.isNone || offset == some pos
  | _ => false

private def limited (k : LimitKind) (r : Except Error ByteArray) : Bool :=
  match r with
  | .error (.limitExceeded actual) => decide (actual = k)
  | _ => false

private def samples : Except Error Unit := do
  let white ← decode {} 9 2 none (info 9 2)
  require "white rows and zero padding" (white.toList == [255, 128, 255, 128])
  let black ← decode {} 9 2 (some ByteArray.empty) (info 9 2 true)
  require "black rows and empty globals" (black.toList == [0, 0, 0, 0])
  let shared := some (patterns true)
  let left ← decode {} 2 1 shared (image 0)
  let right ← decode {} 2 1 shared (image 1)
  require "shared dictionary and MSB-first placement" (left.toList == [64] && right.toList == [128])
  require "missing dictionary" (malformed (decode {} 2 1 none (image 0)))

private def raster : Except Error Unit := do
  let rows ← decode {} 2 1 (some (patterns true)) (image 0)
  let gray := some (Core.Content.Run.CSInfo.dev .gray (.gray Core.Content.Comp.zero))
  let dict : Core.Raster.Image.ImgDict :=
    { w := 2, h := 1, bpc := some 1, mask := false, decode := none, interp := false, cs := none }
  let reversed := { dict with decode := some [1, 0] }
  let normal ← Core.Raster.Image.srcOf {} dict gray rows
  let inverse ← Core.Raster.Image.srcOf {} reversed gray rows
  require "DeviceGray default" ((normal.row 2 0).toList == [0,0,0,255, 255,255,255,255])
  require "DeviceGray reversed" ((inverse.row 2 0).toList == [255,255,255,255, 0,0,0,255])
  let mask ← Core.Raster.Image.srcOf {} { dict with mask := true } none rows
  let reverseMask ← Core.Raster.Image.srcOf {} { reversed with mask := true } none rows
  require "stencil default" ((mask.row 2 0).toList == [0,0,0,255, 0,0,0,0])
  require "stencil reversed" ((reverseMask.row 2 0).toList == [0,0,0,0, 0,0,0,255])

private def recovery : Except Error Unit := do
  let stale := patterns false
  let main := image 1
  let .ok pf := _root_.JBIG2.parseEmbedded _root_.JBIG2.Limits.default
    { main, globals := stale } | throw (.malformed 0 "expired reference fixture")
  let .error v := _root_.JBIG2.validateV _root_.JBIG2.Limits.default pf.orderEmbedded
    | throw (.malformed 0 "expired reference unexpectedly valid")
  require "strict violation" (v.rule == .deadReference)
  let rows ← decode {} 2 1 (some stale) main
  require "expired reference recovery" (rows.toList == [128])
  -- Like pdf.js issue17871, this violates retention and the page operator
  -- rule together. On a black page XOR clears the left pixel while OR
  -- would leave both black. An operator mismatch alone stays an error.
  let conflict := image 0 2 true
  require "operator mismatch alone" (malformed (decode {} 2 1 (some (patterns true)) conflict))
  let cleared ← decode {} 2 1 (some stale) conflict
  require "expired reference plus XOR" (cleared.toList == [128])
  require "recovery still rejects a second page" (malformed
    (decode {} 2 1 (some stale) (main ++ info 2 1 false 2 3)))

private def framing : Except Error Unit := do
  let magic := ByteArray.mk #[0x97,0x4a,0x42,0x32,0x0d,0x0a,0x1a,0x0a]
  let data := info 1 1
  require "standalone main" (malformed (decode {} 1 1 none (magic ++ data)) (some 0))
  require "standalone globals" (malformed (decode {} 1 1 (some (magic ++ patterns true)) data) (some 0))
  require "missing page" (malformed (decode {} 1 1 none ByteArray.empty))
  require "truncated payload" (malformed (decode {} 1 1 none (data.extract 0 (data.size - 1))))
  require "truncated globals" (malformed (decode {} 1 1 (some (ByteArray.mk #[0])) data))
  let ext := segment 2 62 1 (u32 0x80000042)
  require "necessary unknown extension" (match decode {} 1 1 none (data ++ ext) with
    | .error (.unsupported _) => true
    | _ => false)

private def dimensions : Except Error Unit := do
  let data := info 2 1
  require "zero width" (malformed (decode {} 0 1 none data) (some 0))
  require "zero height" (malformed (decode {} 2 0 none data) (some 0))
  -- The necessary extension would fail as unsupported in the decoding walk.
  let bad := data ++ segment 2 62 1 (u32 0x80000042)
  require "width preflight" (malformed (decode {} 1 1 none bad) (some 11))
  require "height preflight" (malformed (decode {} 2 2 none bad) (some 11))
  let unknown := info 3 0xffffffff
  require "no final stripe" (malformed (decode {} 3 4 none unknown))
  let stripes := unknown ++ segment 2 50 1 (u32 0) ++ segment 3 50 1 (u32 3)
  let rows ← decode {} 3 4 none stripes
  require "last stripe is inclusive" (rows.toList == [224,224,224,224])
  require "first stripe alone" (malformed (decode {} 3 1 none stripes) (some 11))
  require "off-by-one stripe height" (malformed (decode {} 3 3 none stripes) (some 11))

private def bounds : Except Error Unit := do
  let page := info 9 2
  let read := fun l => decode l 9 2 none page
  let _ ← read { maxImagePixels := 18, maxDecodedStreamBytes := 4, maxDecodedTotalBytes := 4 }
  require "pixel cap" (limited .imagePixels (read { maxImagePixels := 17 }))
  require "padded stream cap" (limited .decodedStreamBytes (read { maxDecodedStreamBytes := 3 }))
  require "padded total cap" (limited .decodedTotalBytes (read { maxDecodedTotalBytes := 3 }))
  let global := patterns true
  let main := image 0
  let bytes := global.size + main.size
  let shared := fun l => decode l 2 1 (some global) main
  let _ ← shared { maxInputBytes := bytes, maxDecodedTotalBytes := 2 }
  require "combined input cap" (limited .inputBytes (shared { maxInputBytes := bytes - 1 }))
  require "live dictionary and open page" (limited .decodedTotalBytes (shared { maxDecodedTotalBytes := 1 }))

/-- Run the deterministic JBIG2 adapter tests and return the number of failed groups. -/
def run : IO Nat := do
  let mut failures := 0
  for (label, result) in [("samples", samples), ("raster", raster), ("recovery", recovery),
      ("framing", framing), ("dimensions", dimensions), ("bounds", bounds)] do
    if let .error err := result then
      IO.eprintln s!"  FAIL JBIG2 {label}: {repr err}"
      failures := failures + 1
  return failures

end LeanPdf.Tests.JBIG2
