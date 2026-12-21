import LeanPdf.Core.Raster.Image

/-!
# JBIG2 downsampling through the XObject loader (Plan.md §3, decoder plan §9)

Each synthetic stream paints a black rectangle on white. Expected values
are literal pixel averages calculated from that geometry. No production
sampling helper supplies expected values. See SRC/TEST/differential/jbig2/sampling.md.
-/

namespace LeanPdf.Tests.JBIG2Sampling

open Core Core.Content
open Core.Content.Run (nm)
open Core.Raster.Image (Extent Pixmap loadXObject)

private def be (n : Nat) : List UInt8 :=
  [(n >>> 24).toUInt8, (n >>> 16).toUInt8, (n >>> 8).toUInt8, n.toUInt8]

-- One 1×1 MMR pattern (V(-1), V(0)) repeated on a unit grid. Segment 2
-- refers to the retained pattern in segment 1. A singleton dictionary
-- needs no index planes.
private def paint (w h x y rw rh : Nat) : ByteArray :=
  let page := be 0 ++ [48, 0, 1] ++ be 19 ++ be w ++ be h ++ List.replicate 11 0
  let pattern := be 1 ++ [16, 1, 1] ++ be 8 ++ [1, 1, 1, 0, 0, 0, 0, 0x50]
  let region := be 2 ++ [22, 32, 1, 1] ++ be 38 ++ be rw ++ be rh ++ be x ++ be y ++ [0, 1]
  let grid := be rw ++ be rh ++ be 0 ++ be 0 ++ [1, 0, 0, 0]
  ⟨(page ++ pattern ++ region ++ grid).toArray⟩

private def extent (w h : Nat) : Extent :=
  { t := (w, h), q := ((w : Rat) ^ 2, (h : Rat) ^ 2) }

private def load (w h : Nat) (data : ByteArray) (ext : Extent) (extras : Dict := [])
    (bytes := 4096) (raw := false) : Except Error Pixmap × Filter.Budget :=
  let image : Dict := [(nm "Width", .int w), (nm "Height", .int h), (nm "BitsPerComponent", .int 1)]
  let cs : Dict := if (Dict.get? extras (nm "ImageMask")).isSome ||
      (Dict.get? extras (nm "ColorSpace")).isSome then [] else [(nm "ColorSpace", .name (nm "DeviceGray"))]
  let filter : Dict := if raw then [] else [(nm "Filter", .name (nm "JBIG2Decode"))]
  let objects : List (Nat × IndirectBody) := [(1, .stream ⟨extras ++ image ++ cs ++ filter, data⟩),
    (2, .stream ⟨image ++ [(nm "ColorSpace", .name (nm "DeviceGray"))], ByteArray.mk #[0xe0]⟩)]
  let src : Source Filter.Budget :=
    { fetch := fun b n _ => ((objects.lookup n).elim (.error (.malformed 0 "missing object")) .ok, b)
      decode := fun b _ st =>
        let (r, b) := Filter.decodeStreamB {} b st.dict st.data
        (r.bind (fun | .data d => pure d | _ => throw (.malformed 0 "unexpected codec")), b) }
  loadXObject {} src ⟨bytes⟩ [] 1 0 (some ext) .document

private def check (label : String) (ok : Bool) : Except Error Unit :=
  unless ok do throw (.malformed 0 label)

private def rgba (label : String) (p : Pixmap) (w h : Nat) (values : List UInt8) : Except Error Unit :=
  check s!"{label} got {p.w}×{p.h} {p.data.toList}"
    (p.w == w && p.h == h && p.data.toList == values)

private def gray (label : String) (p : Pixmap) (w h : Nat) (values : List UInt8) : Except Error Unit :=
  rgba label p w h (values.flatMap fun v => [v,v,v,255])

private def narrow : Except Error Unit := do
  let line := paint 3 1 1 0 1 1
  gray "native" (← (load 3 1 line (extent 3 1)).1) 3 1 [255,0,255]
  -- Each interval covers one white pixel and half the black one.
  gray "horizontal" (← (load 3 1 line (extent 2 1)).1) 2 1 [170,170]
  let col := paint 1 3 0 1 1 1
  gray "vertical" (← (load 1 3 col (extent 1 2)).1) 1 2 [170,170]
  let tie := paint 4 1 1 0 1 1
  gray "round 127.5 up" (← (load 4 1 tie (extent 3 1)).1) 3 1 [191,128,255]
  let spot := paint 3 3 1 1 1 1
  gray "two axes" (← (load 3 3 spot (extent 2 2)).1) 2 2 [227,227,227,227]

private def blocks : Except Error Unit := do
  -- One white pixel above and to the left, two below and to the right.
  -- At R=2 the 7×5 grid starts with [191,127,127,127,127,191,255].
  -- Each target row spans 2½ reduced rows. Direct 13×9 overlap instead
  -- would produce [103,57,148,146,113,179].
  let a := paint 13 9 1 1 10 6
  let t := extent 3 2
  let out ← (load 13 9 a t [(nm "Interpolate", .bool true)]).1
  check "retain interpolation" out.interpolate
  gray "R=2" out 3 2 [94,51,182,174,153,218]
  let rev ← (load 13 9 a t [(nm "Decode", .array [.int 1,.int 0])]).1
  gray "inversion before block floor" rev 3 2 [160,204,73,80,102,36]
  -- At R=4 the last block has nine pixels and eight are white.
  -- Its mean is floor(255·8/9) = 226. The right column and bottom
  -- row of the reduced grid both have smaller blocks.
  let b := paint 23 19 1 1 20 16
  gray "R=4" (← (load 23 19 b t).1) 3 2 [54,25,102,92,68,130]

private def colour : Except Error Unit := do
  let fn := PdfObject.dict [(nm "FunctionType", .int 2), (nm "Domain", .array [.int 0,.int 1]),
    (nm "C0", .array [.int 1,.int 0,.int 0]), (nm "C1", .array [.int 0,.int 0,.int 1]), (nm "N", .int 1)]
  let cs := PdfObject.array [.name (nm "DeviceN"), .array [.name (nm "Spot")], .name (nm "DeviceRGB"), fn]
  let data := paint 3 1 1 0 1 1
  let p ← (load 3 1 data (extent 2 1) [(nm "ColorSpace", cs)]).1
  rgba "one third red, two thirds blue" p 2 1 [85,0,170,255, 85,0,170,255]

private def controls : Except Error Unit := do
  -- The integer box filter groups [white] and [black,white]. All four
  -- controls keep those intervals. The external mask is fully opaque.
  let line := paint 3 1 1 0 1 1
  let t := extent 2 1
  gray "raw one-bit" (← (load 3 1 (ByteArray.mk #[0xa0]) t (raw := true)).1) 2 1 [255,128]
  gray "external mask" (← (load 3 1 line t [(nm "SMask", .ref 2 0)]).1) 2 1 [255,128]
  let st ← (load 3 1 line t [(nm "ImageMask", .bool true)]).1
  rgba "stencil" st 2 1 [0,0,0,0, 0,0,0,128]
  let keyed ← (load 3 1 line t [(nm "Mask", .array [.int 0,.int 0])]).1
  rgba "transparent black key" keyed 2 1 [255,255,255,255, 255,255,255,128]

private def budgets : Except Error Unit := do
  let data := paint 13 9 1 1 10 6
  let charge := data.size + 2 * 9
  let read := fun n => load 13 9 data (extent 3 2) [] (charge + n)
  let (r, b) := read 25
  gray "packed rows plus 24 RGBA bytes" (← r) 3 2 [94,51,182,174,153,218]
  check "one byte left" (b.remaining == 1)
  let (r, b) := read 4
  let pm ← r
  check "fit remaining bytes" (pm.w == 1 && pm.h == 1 && b.remaining == 0)
  let (r, b) := read 3
  check "RGBA cap" (match r with
    | .error (.limitExceeded .decodedTotalBytes) => b.remaining == 3
    | _ => false)

/-- Exercise the production loader's JBIG2 reduction and its exclusions. -/
def run : IO Nat := do
  let mut failures := 0
  for (label, result) in [("narrow", narrow), ("blocks", blocks), ("colour", colour),
      ("controls", controls), ("budgets", budgets)] do
    if let .error e := result then
      IO.eprintln s!"  FAIL JBIG2 sampling {label}: {repr e}"
      failures := failures + 1
  return failures

end LeanPdf.Tests.JBIG2Sampling
