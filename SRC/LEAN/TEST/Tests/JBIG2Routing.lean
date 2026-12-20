import LeanPdf.Core.Raster.Image

/-!
# JBIG2 image routes (Plan.md §3, decoder integration plan §9.3)

Drive the production display-list and XObject loaders with in-memory PDF
objects. The source accepts only ordinary byte filters and charges each
stage against the same document allowance as the pixel decoders.
-/

namespace LeanPdf.Tests.JBIG2Routing

open Core Core.Content
open Core.Content.Run (nm)
open Core.Raster.Image (loadImages loadXObject Pixmap)

private abbrev Objects := List (Nat × IndirectBody)

private def source (l : Limits) (objects : Objects) : Source Filter.Budget :=
  { fetch := fun s n _ => ((objects.lookup n).elim (.error (.malformed 0 "missing object")) .ok, s)
    decode := fun s _ st =>
      let (r, s) := Filter.decodeStreamB l s st.dict st.data
      (r.bind (fun | .data bytes => pure bytes | _ => throw (.malformed 0 "unexpected codec")), s) }

-- Embedded page information for two white pixels. The optional global
-- supplies a 1×1 black MMR pattern (010 1) to a single-cell halftone.
private def page := ByteArray.mk #[
  0,0,0,1,48,0,1,0,0,0,19, 0,0,0,2,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0]

private def globalData := ByteArray.mk #[
  0,0,0,0,16,1,0,0,0,0,8, 1,1,1,0,0,0,0,0x50]

private def mainData (x : UInt8 := 0) := page ++ ByteArray.mk #[
  0,0,0,2,22,32,0,1,0,0,0,38,
  0,0,0,1,0,0,0,1,0,0,0,x,0,0,0,0,0,1,
  0,0,0,1,0,0,0,1,0,0,0,0,0,0,0,0,1,0,0,0]

private def codec := PdfObject.name (nm "JBIG2Decode")
private def hex := PdfObject.name (nm "ASCIIHexDecode")
private def reversePair := PdfObject.array [.int 1, .int 0]
private def gray := PdfObject.name (nm "DeviceGray")
private def parms := PdfObject.dict [(nm "JBIG2Globals", .ref 9 0)]
private def globals := IndirectBody.stream ⟨[], globalData⟩

private def params (extra : Dict := []) (stencil := false) : Dict :=
  let defaults : Dict := [(nm "Filter", codec), (nm "Width", .int 2), (nm "Height", .int 1)] ++
    (if stencil then [(nm "ImageMask", .bool true)]
     else [(nm "ColorSpace", gray), (nm "BitsPerComponent", .int 1)])
  extra ++ defaults.filter fun kv => (Dict.get? extra kv.1).isNone

private def image (extra : Dict := []) (stencil := false) : IndirectBody :=
  .stream ⟨params (extra ++ [(nm "DecodeParms", parms)]) stencil, mainData 0⟩

private def load (body : IndirectBody) (others : Objects := [(9, globals)]) (bytes := 4096)
    (l : Limits := {}) : Except Error Pixmap × Filter.Budget :=
  loadXObject l (source l ((1, body) :: others)) ⟨bytes⟩ [] 1 0 none .document

private def check (label : String) (ok : Bool) : Except Error Unit :=
  unless ok do throw (.malformed 0 label)

private def pixels (label : String) (pm : Pixmap) (expected : List UInt8) : Except Error Unit :=
  check s!"{label} got {pm.w}×{pm.h} {pm.data.toList}"
    (pm.w == 2 && pm.h == 1 && pm.data.toList == expected)

private def limit (k : LimitKind) (result : Except Error Pixmap) : Bool :=
  match result with
  | .error (.limitExceeded actual) => decide (actual = k)
  | _ => false

private def malformed (result : Except Error Pixmap) : Bool :=
  match result with
  | .error (.malformed ..) => true
  | _ => false

private def blackWhite : List UInt8 := [0,0,0,255, 255,255,255,255]
private def whiteBlack : List UInt8 := [255,255,255,255, 0,0,0,255]
private def inputCharge := globalData.size + (mainData 0).size

private def xobjects : Except Error Unit := do
  let plain ← (load (.stream ⟨params [], page⟩) []).1
  pixels "no globals" plain [255,255,255,255, 255,255,255,255]
  let normal ← (load (image [])).1
  pixels "default Decode" normal blackWhite
  let rev ← (load (image [(nm "Decode", reversePair), (nm "ColorSpace", .array [gray])])).1
  pixels "singleton DeviceGray with inverted Decode" rev whiteBlack
  let st ← (load (image [] true)).1
  check "stencil without explicit BPC" st.stencil
  pixels "paint sample zero" st [0,0,0,255, 0,0,0,0]
  let st' ← (load (image [(nm "Decode", reversePair)] true)).1
  pixels "paint sample one" st' [0,0,0,0, 0,0,0,255]

private def colour : Except Error Unit := do
  let fn := PdfObject.dict [(nm "FunctionType", .int 2), (nm "Domain", .array [.int 0, .int 1]),
    (nm "C0", .array [.int 1, .int 0, .int 0]), (nm "C1", .array [.int 0, .int 0, .int 1]),
    (nm "N", .int 1)]
  let cs := PdfObject.array [.name (nm "DeviceN"), .array [.name (nm "Spot")],
    .name (nm "DeviceRGB"), .ref 3 0]
  let pm ← (load (image [(nm "ColorSpace", cs)]) [(3, .obj fn), (9, globals)]).1
  pixels "one tint input" pm [255,0,0,255, 0,0,255,255]
  let key := PdfObject.array [.int 0, .int 0]
  let keyed ← (load (image [(nm "Decode", reversePair), (nm "Mask", key)])).1
  pixels "colour key tests raw sample before Decode" keyed [255,255,255,0, 0,0,0,255]

private def indirect : Except Error Unit := do
  -- Indirect arrays, indirect entries, two byte filters on the main image
  -- and a separately filtered globals stream shared by two XObjects.
  let d := params [(nm "Filter", .ref 3 0), (nm "DecodeParms", .ref 4 0),
    (nm "Width", .ref 10 0), (nm "ColorSpace", .ref 11 0)]
  let packet := fun (data : ByteArray) => (ByteArray.mk #[(data.size - 1).toUInt8] ++ data).push 128
  let main := fun x => IndirectBody.stream ⟨d, Filter.Ascii.asciiHexEncode (packet (mainData x))⟩
  let objs : Objects := [(1, main 0), (2, main 1),
    (3, .obj (.array [.ref 5 0, .name (nm "RunLengthDecode"), .ref 6 0])),
    (4, .obj (.array [.null, .null, .ref 7 0])), (5, .obj hex), (6, .obj codec), (7, .obj parms),
    (9, .stream ⟨[(nm "Filter", .ref 5 0)], Filter.Ascii.asciiHexEncode globalData⟩),
    (10, .obj (.int 2)), (11, .obj gray)]
  let left := ImageSource.xobject (nm "Left") 1 0
  let right := ImageSource.xobject (nm "Right") 2 0
  let item := fun im => DisplayItem.image im Matrix.identity ({} : GState).fillStyle []
  let (table, b) := loadImages {} (source {} objs) ⟨4096⟩ [] #[item left, item right, item left] [] .document
  let some a := table.pixmap left | throw (.malformed 0 "missing left XObject")
  let some c := table.pixmap right | throw (.malformed 0 "missing right XObject")
  pixels "left" a blackWhite
  pixels "right" c whiteBlack
  let charge := inputCharge + (packet (mainData 0)).size + 1 + 8
  check s!"cache, stage and page charges {b.remaining}"
    (table.pixels == 4 && table.xobjs.length == 2 && b.remaining == 4096 - 2 * charge)
  let (tooMany, b) := loadXObject { maxFilters := 2 } (source {} objs) ⟨4096⟩ [] 1 0 none .document
  check "indirect filter count" (limit .filters tooMany && b.remaining == 4096)

private def rawBase (soft : Bool) : IndirectBody :=
  let key := if soft then "SMask" else "Mask"
  let d : Dict := [(nm "Width", .int 2), (nm "Height", .int 1), (nm "ColorSpace", gray),
    (nm "BitsPerComponent", .int 8), (nm key, .ref 2 0)]
  .stream ⟨d, ByteArray.mk #[17,42]⟩

private def masks : Except Error Unit := do
  let soft := image []
  let hard := image [] true
  let (res, b) := load (rawBase true) [(2, soft), (9, globals)]
  pixels "soft mask" (← res) [17,17,17,0, 42,42,42,255]
  check "mask prefix, packed mask, base and RGBA" (b.remaining == 4096 - inputCharge - 1 - 2 - 8)
  let explicit ← (load (rawBase false) [(2, hard), (9, globals)]).1
  pixels "explicit mask" explicit [17,17,17,255, 42,42,42,0]
  let reverse ← (load (rawBase true) [(2, image [(nm "Decode", reversePair)]), (9, globals)]).1
  pixels "inverted soft mask" reverse explicit.data.toList
  let both := image [(nm "SMask", .ref 2 0), (nm "Mask", .ref 3 0)]
  let (res, b) := load both [(2, soft), (3, hard), (9, globals)]
  pixels "soft mask takes precedence" (← res) [0,0,0,0, 255,255,255,255]
  check "two packed streams and one RGBA" (b.remaining == 4096 - 2 * (inputCharge + 1) - 8)

private def quotas : Except Error Unit := do
  let read := fun n => load (image []) [(9, globals)] n
  let (ok, b) := read (inputCharge + 1 + 8)
  pixels "exact budget" (← ok) blackWhite
  check "nothing left" (b.remaining == 0)
  let (small, b) := read (inputCharge + 1 + 4)
  let pm ← small
  check "fit remaining RGBA bytes" (pm.w == 1 && pm.h == 1 && b.remaining == 0)
  let (over, b) := read (inputCharge + 1 + 3)
  check "RGBA exhausted" (limit .decodedTotalBytes over && b.remaining == 3)
  let (over, b) := read inputCharge
  check "no packed allowance" (limit .decodedTotalBytes over && b.remaining == 0)
  let (over, b) := read (inputCharge - 1)
  check "earlier global charge survives" (limit .decodedTotalBytes over &&
    b.remaining == inputCharge - 1 - globalData.size)
  let (over, b) := load (image []) [(9, globals)] 4096 { maxImagePixels := 1 }
  check "pixel limit before filters" (limit .imagePixels over && b.remaining == 4096)
  let (over, _) := load (image []) [(9, globals)] 4096 { maxDecodedStreamBytes := 32 }
  check "stream limit" (limit .decodedStreamBytes over)
  for soft in [false, true] do
    let (over, b) := load (rawBase soft) [(2, image [] (!soft)), (9, globals)] inputCharge
    check "mask quota reaches caller" (limit .decodedTotalBytes over && b.remaining == 0)

private def invalid : Except Error Unit := do
  let bad := fun d => (load (.stream ⟨params d, page⟩) []).1
  check "width mismatch" (malformed (bad [(nm "Width", .int 3)]))
  check "BPC mismatch" (malformed (bad [(nm "BitsPerComponent", .int 8)]))
  check "RGB" (malformed (bad [(nm "ColorSpace", .name (nm "DeviceRGB"))]))
  check "missing dictionary" (malformed (bad [(nm "DecodeParms", parms)]))
  check "globals not a stream" (malformed (load (image []) [(9, .obj (.dict []))]).1)
  check "globals cannot use another codec" (malformed (load (image [])
    [(9, .stream ⟨[(nm "Filter", codec)], globalData⟩)]).1)
  check "cyclic DecodeParms" (malformed (load (.stream ⟨params [(nm "DecodeParms", .ref 7 0)], page⟩)
    [(7, .obj (.ref 7 0))]).1)
  check "nonterminal JBIG2" (malformed (bad [(nm "Filter", .array [codec, hex])]))
  check "truncation" (malformed (load (.stream ⟨params [], page.extract 0 20⟩)).1)
  let ignored ← (load (rawBase true) [(2, .stream ⟨params [], ByteArray.empty⟩)]).1
  pixels "malformed subsidiary mask" ignored [17,17,17,255, 42,42,42,255]

private def inlineExclusion : Except Error Unit := do
  let inlineSrc := ImageSource.inline (params []) page
  let item := DisplayItem.image inlineSrc Matrix.identity ({} : GState).fillStyle []
  let (table, b) := loadImages {} (source {} []) ⟨4096⟩ [] #[item] [] .document
  let some pm := table.pixmap inlineSrc | throw (.malformed 0 "missing inline fallback")
  check "inline codec excluded" (pm.w == 1 && pm.h == 1 && pm.data.toList == [128,128,128,255] &&
    table.pixels == 0 && b.remaining == 4096)

/-- Run the production JBIG2 routing checks and return the number of failed groups. -/
def run : IO Nat := do
  let mut failures := 0
  for (label, result) in [("XObjects", xobjects), ("colour", colour),
      ("indirect", indirect), ("masks", masks),
      ("quotas", quotas), ("invalid", invalid), ("inline", inlineExclusion)] do
    if let .error e := result then
      IO.eprintln s!"  FAIL JBIG2 routing {label}: {repr e}"
      failures := failures + 1
  return failures

end LeanPdf.Tests.JBIG2Routing
