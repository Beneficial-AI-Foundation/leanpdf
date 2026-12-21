import JBIG2.Image
import LeanPdf.Core.Error
import LeanPdf.Core.Limits

/-!
# Embedded JBIG2 images (Plan.md §3, decoder integration plan §9, ISO 32000-1 §7.4.7)

The caller supplies both streams after preceding filters. Use the pinned
decoder's embedded pipeline in stages so the PDF dimensions can be checked
before the walk allocates a page or decodes any dictionaries. Only an
expired reference permits a second validation, with the same limits.

The result is the raw one-bit sample buffer for the same raster path as
CCITT. The raster consumer applies the image dictionary's Decode array,
stencil interpretation and mask composition.
-/

namespace LeanPdf.Quarantine.JBIG2

private def byteLimit (l : Limits) : LimitKind :=
  if l.maxDecodedTotalBytes < l.maxDecodedStreamBytes then .decodedTotalBytes
  else .decodedStreamBytes

private def decoderLimits (l : Limits) : _root_.JBIG2.Limits :=
  let base := _root_.JBIG2.Limits.default
  { base with
    maxPageArea := min base.maxPageArea l.maxImagePixels
    maxDecodedBytes := min base.maxDecodedBytes (min l.maxDecodedStreamBytes l.maxDecodedTotalBytes)
    maxRetainedBytes := min base.maxRetainedBytes l.maxDecodedTotalBytes }

private def translate (l : Limits) (e : _root_.JBIG2.Error) : Error :=
  match e.kind with
  | .truncated => .malformed e.offset "JBIG2 stream truncated"
  | .malformed => .malformed e.offset "Malformed JBIG2 stream"
  | .unsupported => .unsupported "JBIG2 coding feature"
  | .limitExceeded k => .limitExceeded (match k with
    | .pageSide | .pageArea | .symbolSide | .gridCells => .imagePixels
    | .decodedBytes => byteLimit l
    | .retainedBytes => .decodedTotalBytes
    -- PDF has no separate quotas for decoder work or table entries.
    | _ => .decodedStreamBytes)

-- Keep the violation tag until the recovery decision. The public validate
-- erases it, so a general malformed-stream retry would be too broad.
private def validateGraph (l : _root_.JBIG2.Limits) (pf : _root_.JBIG2.ParsedFile) :
    Except _root_.JBIG2.Error (_root_.JBIG2.Structure × _root_.JBIG2.DecodeOptions) := do
  let strict := _root_.JBIG2.DecodeOptions.strict
  match _root_.JBIG2.validateV l pf strict.graph with
  | .ok g => return (g, strict)
  | .error v =>
    if v.rule != .deadReference then throw v.toError
    -- The two pdf.js issue17871 images also request XOR on a page
    -- whose default OR is marked non-overridable. Honour the region
    -- operator only on this recovery path. Keep all other checks.
    let retry := { strict with graph := { strict.graph with deadRefs := true }, lenientOp := true }
    let g ← _root_.JBIG2.validate l pf retry.graph
    return (g, retry)

-- The final end row is zero-based, just as in PageState.finalHeight.
private def stripedHeight (inp : _root_.JBIG2.Input) (g : _root_.JBIG2.Structure)
    (number : Nat) : Except _root_.JBIG2.Error Nat := do
  let last := g.nodes.foldl (fun acc node =>
    if node.type == .endOfStripe && _root_.JBIG2.Control.pageOf node == number then some node
    else acc) none
  let some node := last | throw (.malformed .page 0 0 6)
  let r ← inp.dataReader node.seg
  let (stripe, _) ← _root_.JBIG2.parseEndOfStripe (r.withStage .page)
  return stripe.endRow + 1

private def decodePage (l : _root_.JBIG2.Limits) (w h : Nat) (inp : _root_.JBIG2.Input) :
    Except _root_.JBIG2.Error _root_.JBIG2.Page := do
  let pf ← _root_.JBIG2.parseEmbedded l inp
  let (g, opt) ← validateGraph l pf.orderEmbedded
  let number ← _root_.JBIG2.embeddedPage opt g
  -- Neither mode selects the first of several pages. Exactly one page
  -- information index remains after embeddedPage succeeds.
  let some idx := g.pages[0]? | throw (.malformed .decode 0 0 1)
  let some node := g.nodes[idx]? | throw (.malformed .decode 0 0 1)
  unless node.type == .pageInfo && _root_.JBIG2.Control.pageOf node == number do
    throw (.malformed .decode node.seg.headerStart 0 1)
  let r ← inp.dataReader node.seg
  let (info, _) ← _root_.JBIG2.parsePageInfo l (r.withStage .page)
  if info.width != w then throw (.malformed .decode r.pos info.width 4)
  let height ← match info.height? with
    | some height => pure height
    | none => stripedHeight inp g number
  if height != h then throw (.malformed .decode r.pos height 5)
  let pages ← _root_.JBIG2.decodeStructure l { opt with pages := .only number } inp g
  let some page := pages[0]? | throw (.malformed .decode 0 0 1)
  page.checkDims w h
  return page

/-- Decode an embedded JBIG2 image with optional decoded JBIG2Globals.
Returns exactly `height * ceil(width / 8)` bytes, MSB first, with zero
padding and sample zero for black. Apply PDF Decode once downstream. -/
def decode (limits : Limits) (width height : Nat) (globals : Option ByteArray)
    (data : ByteArray) : Except Error ByteArray := do
  if width == 0 || height == 0 then throw (.malformed 0 "Empty JBIG2 image dimensions")
  if width * height > limits.maxImagePixels then throw (.limitExceeded .imagePixels)
  let bytes := _root_.JBIG2.Bitmap.strideOf width * height
  if bytes > min limits.maxDecodedStreamBytes limits.maxDecodedTotalBytes then
    throw (.limitExceeded (byteLimit limits))
  let shared := globals.getD ByteArray.empty
  if data.size + shared.size > limits.maxInputBytes then throw (.limitExceeded .inputBytes)
  -- startsWithFileId converts its argument to a list. Give it only the ID prefix.
  if _root_.JBIG2.startsWithFileId (data.extract 0 8) ||
      _root_.JBIG2.startsWithFileId (shared.extract 0 8) then
    throw (.malformed 0 "JBIG2 file header in embedded stream")
  let page ← (decodePage (decoderLimits limits) width height
    { main := data, globals := shared }).mapError (translate limits)
  let rows := page.toPdfSamples false
  if rows.size != bytes then throw (.malformed 0 "Incorrect JBIG2 sample length")
  return rows

end LeanPdf.Quarantine.JBIG2
