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

/-- The result alone. -/
private def decode (l : Limits) (w h : Nat) (globals : Option ByteArray) (b : ByteArray) :
    Except Error ByteArray :=
  (Quarantine.JBIG2.decode l w h globals b).result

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

/-! ## The work allowance (task 29.20) -/

open _root_.JBIG2 (DecodeOptions Input) in
/-- Units left of `k` after all segments of an embedded stream, and whether its pages are those
of the pinned decoder. -/
private def left (globals data : ByteArray) (k : Nat) : Except _root_.JBIG2.Error (Nat × Bool) := do
  let L := _root_.JBIG2.Limits.default
  let inp : Input := { main := data, globals }
  let g ← _root_.JBIG2.validate L (← _root_.JBIG2.parseEmbedded L inp).orderEmbedded
    DecodeOptions.strict.graph
  let (_, k') ← (walk L .strict inp g.nodes.toList 0 {} k).mapError (·.1)
  let (ours, _) ← (decodeStructure L .strict inp g k).mapError (·.1)
  let theirs ← _root_.JBIG2.decodeStructure L .strict inp g
  return (k', ours.map (·.toPdfSamples false) == theirs.map (·.toPdfSamples false))

private def u16 (n : Nat) : Bytes := [(n >>> 8).toUInt8, n.toUInt8]

private def box (w h : Nat) (op : UInt8 := 0) : Bytes := u32 w ++ u32 h ++ u32 0 ++ u32 0 ++ [op]

/-- An arithmetic generic region with template 0; `at_` are its adaptive pixels. -/
private def generic (id w h : Nat) (at_ : Bytes := [3, 255, 253, 255, 2, 254, 254, 254]) : ByteArray :=
  segment id 38 1 (box w h ++ [0] ++ at_ ++ [0, 0])

/-- The `n` low bits of `v`, the highest first. -/
private def bits (n v : Nat) : List Bool := (List.range n).reverse.map fun i => v.testBit i

private def pack (bs : List Bool) : Bytes := (List.range ((bs.length + 7) / 8)).map fun i =>
  ((List.range 8).foldl (fun a j => 2 * a + (bs.getD (8 * i + j) false).toNat) 0).toUInt8

/-- A Huffman dictionary of one white symbol, `w` by `h`, coded by MMR. -/
private def symbols (w h : Nat) : ByteArray :=
  -- Height by table B.4, width by B.2 (escapes of six bits), end of class, size by B.1.
  let head := [true, true, true, true, false] ++ bits 6 (h - 12) ++ [true, true, true, true, false] ++
    bits 6 (w - 11) ++ List.replicate 6 true ++ [false] ++ bits 4 ((h + 7) / 8)
  -- One vertical mode code (a single one bit) for each white row, then the export flags 0, 1.
  segment 0 0 0 (u16 1 ++ u32 1 ++ u32 1 ++ pack head ++ List.replicate ((h + 7) / 8) 255 ++
    pack (bits 5 0 ++ bits 5 1)) [] true

/-- A Huffman text region that places the symbol of `symbols` `n` times. -/
private def text (w h n : Nat) : ByteArray :=
  -- The symbol number has the one-bit code 0; every other value has a code of zeros too.
  let table : Bytes := [1] ++ List.replicate 16 0
  let zeros := 3 + 9 + 4 * (n - 1)
  let last := (List.range ((zeros + 2 + 7) / 8)).map fun i =>
    if i == (zeros + 1) / 8 then (128 >>> ((zeros + 1) % 8)).toUInt8 else 0
  segment 2 6 1 (box w h ++ u16 0x11 ++ u16 0 ++ u32 n ++ table ++ [0] ++ last) [0]

/-- `text 64 64 n` with a code of `len` bits for the symbol number, whose length is itself written in a
code of `run` bits. -/
private def longText (len run n : Nat) : ByteArray :=
  let head := (List.range 35).flatMap (fun i => bits 4 (if i == len then run else 0)) ++
    List.replicate run false
  segment 2 6 1 (box 64 64 ++ u16 0x11 ++ u16 0 ++ u32 n ++ pack head ++
    pack (List.replicate (11 + len + (3 + len) * (n - 1)) false ++ [false, true])) [0]

/-- A Huffman dictionary of `n < 16` symbols of 0 x 65,536 pixels. -/
private def emptySymbols (n : Nat) : ByteArray :=
  segment 0 0 0 (u16 1 ++ u32 n ++ u32 n ++ pack (List.replicate 5 true ++ bits 32 (65536 - 76) ++
    List.replicate n false ++ List.replicate 6 true ++ bits 5 0) ++ pack (bits 5 0 ++ bits 5 n)) [] true

/-- An empty dictionary, and one that refers to it `n` times. -/
private def manyRefs (n : Nat) : ByteArray :=
  let empty : Bytes := u16 1 ++ u32 0 ++ u32 0 ++ [0]
  segment 0 0 0 empty [] true ++ ⟨(u32 2 ++ ([0] : Bytes) ++ u32 (7 <<< 29 + n) ++
    List.replicate ((n + 8) / 8) 255 ++ List.replicate n 0 ++ [0] ++ u32 empty.length ++ empty).toArray⟩

/-- A page of 64 x 64 pixels with `count` MMR regions of `w` by `h` white pixels. -/
def whiteRegions (count w h : Nat) : ByteArray :=
  (List.range count).foldl (fun b k => b ++ segment (2 + k) 38 1
    (box w h ++ [1] ++ List.replicate ((h + 7) / 8) 255)) (info 64 64)

private def allowance : Except Error Unit := do
  let plenty := 1 <<< 24
  let used := fun (label : String) (globals data : ByteArray) => do
    match left globals data plenty with
    | .ok (k, same) =>
      require s!"{label}: the decoder's pixels" same
      let n := plenty - k
      -- The allowance is exact: what an image used is enough, and one unit less is not.
      require s!"{label}: enough" ((left globals data n).toOption.map (·.1) == some 0)
      require s!"{label}: one unit short" (match left globals data (n - 1) with
        | .error e => e.kind == .limitExceeded .work | _ => false)
      pure n
    | .error _ => throw (.malformed 0 s!"{label}: fixture")
  let none' := ByteArray.empty
  let page := info 64 64
  let empty ← used "page" none' page
  let one ← used "generic region" none' (page ++ generic 2 64 64)
  -- Its pixels, and what it costs before the first one: until task 29.22a the bound was
  -- `empty + 6000`, but the 65,536 contexts of template 0 take 30 µs, which were not charged.
  require "a region costs its pixels and its contexts"
    (empty + 4096 + contextCost 0 ≤ one && one ≤ empty + 4096 + contextCost 0 + 1500)
  let two ← used "two regions" none' (page ++ generic 2 64 64 ++ generic 3 64 64)
  require "regions add up" (two - one == one - empty)
  let large ← used "region larger than its page" none' (page ++ generic 2 256 256)
  require "a region is charged at its own size" (empty + 65536 ≤ large)
  let slow ← used "other adaptive pixels" none' (page ++ generic 2 64 64 [128, 128, 253, 255, 2, 254, 254, 254])
  require "other adaptive pixels cost three times as much" (empty + 3 * 4096 ≤ slow)
  let refine := segment 2 42 1 (box 64 64 4 ++ [0, 255, 255, 255, 255, 0, 0])
  let refined ← used "refinement region" none' (page ++ refine)
  require "a refinement costs its pixels" (empty + 4096 ≤ refined)
  let halftone ← used "halftone" (patterns true) (image 0)
  let plain ← used "halftone without its region" none' (info 2 1)
  require "patterns and halftone are charged" (plain + 2 * 1024 ≤ halftone)
  let shared := symbols 40 40
  let dict ← used "symbols" shared page
  require "a dictionary costs its symbols" (empty + 1600 ≤ dict)
  let ten ← used "text" shared (page ++ text 64 64 10)
  let twenty ← used "more text" shared (page ++ text 64 64 20)
  -- Two codes and one symbol of 40 rows of 7 units each.
  require "each placed symbol is charged" (twenty - ten == 10 * (2 * codeCost + placeCost 40 40))
  let table := segment 2 53 1 ([0x36] ++ u32 0 ++ u32 1 ++ [0x20, 0x22, 0])
  let tabled ← used "code table" none' (page ++ table)
  require "a code table costs its bytes" (empty + 128 * 12 ≤ tabled)
  -- A stripe on a page of unknown height copies the page.
  let tall := segment 1 48 1 (u32 4096 ++ u32 0xffffffff ++ List.replicate 9 0 ++ [0x8f, 0xff])
  let s1 := tall ++ segment 2 50 1 (u32 1023)
  let a ← used "first stripe" none' s1
  let b ← used "second stripe" none' (s1 ++ segment 3 50 1 (u32 2047))
  require "the page is charged when it is copied" (4096 ≤ b - a)
  -- Through the adapter, a 64 x 64 image: two regions of 2^28 pixels fit in 2^29 units almost,
  -- and with adaptive pixels of its own the first is refused before it is decoded.
  require "allowance of an image" (imageWork 64 64 == 2 ^ 29 + 49152 &&
    imageWork 16384 16384 == 2 ^ 29 + 3 * 2 ^ 30)
  require "refused before decoding" (limited .decodedStreamBytes (decode {} 64 64 none
    (page ++ generic 2 16384 16384 [128, 128, 253, 255, 2, 254, 254, 254])))

/-- What segments and values cost beside their pixels (task 29.22a). The numbers are times measured on
the Mac the unit was set on, at 10 ns a unit; with the charges of 29.20 each line fails. -/
private def starts : Except Error Unit := do
  let used := fun (label : String) (globals data : ByteArray) => do
    match left globals data (1 <<< 24) with
    | .ok (k, same) =>
      require s!"{label}: the decoder's pixels" same
      pure ((1 <<< 24) - k)
    | .error _ => throw (.malformed 0 s!"{label}: fixture")
  let none' := ByteArray.empty
  let page := info 64 64
  let empty ← used "page" none' page
  let pixel ← used "one pixel" none' (page ++ generic 2 1 1)
  require "a region of one pixel costs 30 µs" (empty + 3000 ≤ pixel)
  let rows ← used "empty rows" none' (page ++ generic 2 0 65536)
  require "a row without pixels costs 16 ns" (empty + 2 * 65536 ≤ rows)
  let refined ← used "empty refined rows" none'
    (page ++ segment 2 42 1 (box 0 65536 4 ++ [0, 255, 255, 255, 255, 0, 0]))
  require "a refined row without pixels costs 41 ns" (empty + 4 * 65536 ≤ refined)
  let mmr ← used "MMR" none' (whiteRegions 1 64 64)
  let padded ← used "MMR with more data" none' (page ++ segment 2 38 1
    (box 64 64 ++ [1] ++ List.replicate 108 255))
  require "MMR data costs two units a bit" (padded - mmr == 100 * 16)
  let pattern ← used "pattern" none' (page ++ segment 2 16 1 ([0, 16, 16] ++ u32 9 ++ [0, 0]))
  require "a pattern pixel is read one by one" (empty + 12 * 2560 + 2048 ≤ pattern)
  let flat ← used "one empty symbol" (emptySymbols 1) page
  let flats ← used "eleven empty symbols" (emptySymbols 11) page
  require "a symbol costs its rows" (flat + 10 * 65536 / 5 ≤ flats)
  let short ← used "short code" (symbols 40 40) (page ++ longText 1 1 10)
  let long ← used "long code" (symbols 40 40) (page ++ longText 13 1 10)
  require "a code outside the lookup table costs 37 µs" (short + 10 * 3700 ≤ long)
  let run ← used "long run code" (symbols 40 40) (page ++ longText 1 13 10)
  require "so does a length in such a code" (short + 3700 ≤ run)
  -- Checking the references comes before the walk, so only `decode` charges it.
  let refs := fun n => Quarantine.JBIG2.decode {} 64 64 (some (manyRefs n)) (info 64 64 (id := 3))
  require "references: fixture" ((refs 1000).result.toBool && (refs 2000).result.toBool)
  require "references cost their square" ((refs 1000).used + 3000 * 1000 / 9 ≤ (refs 2000).used)
  require "references are refused before they are checked"
    (match Quarantine.JBIG2.decode {} 64 64 (some (manyRefs 2000)) (info 64 64 (id := 3)) 100000 with
      | ⟨.error (.limitExceeded .renderWork), n⟩ => n < 50000
      | _ => false)

/-- Run the deterministic JBIG2 adapter tests and return the number of failed groups. -/
def run : IO Nat := do
  let mut failures := 0
  for (label, result) in [("samples", samples), ("raster", raster), ("recovery", recovery),
      ("framing", framing), ("dimensions", dimensions), ("bounds", bounds),
      ("allowance", allowance), ("starts", starts)] do
    if let .error err := result then
      IO.eprintln s!"  FAIL JBIG2 {label}: {repr err}"
      failures := failures + 1
  return failures

end LeanPdf.Tests.JBIG2
