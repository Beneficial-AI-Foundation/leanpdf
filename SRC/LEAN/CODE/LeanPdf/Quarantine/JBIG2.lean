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

**Work of one image** (task 29.20). The decoder bounds each segment by itself: a 39-byte segment
may decode a region as large as the page limit, whatever the page, a text region may place its
symbols a million times, and a stream may have a million segments. `walk` therefore runs the
decoder's own control procedure under one allowance for the whole image, `imageWork` units of
about one decoded pixel. What a segment's header declares is charged before the segment is
decoded (`cost`); in symbol dictionaries and text regions, whose work the coded data decides,
each value, symbol and bitmap is charged as it is read (`textSource`, `dictSource`). An image
that stays within the allowance is decoded exactly as without it
(`Spec.Jbig2Work.decodeStructure_eq`).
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

/-! ## The work allowance (task 29.20) -/

/-- Work allowed for one image of `w` by `h` pixels. One unit is one pixel decided by a region
decoder, about 10 ns. At the largest size (`Limits.maxImagePixels`) that is four pixels for each
one of the image, on an A4 page at 600 dpi seventeen: a real page is decoded about once, and the
fixed part leaves room for a dictionary shared by the pages of a book. -/
def imageWork (w h : Nat) : Nat := (1 <<< 29) + 2 * (w * h)

/-- Take `n` units from the `k` that are left. -/
def take (k n offset : Nat) : Except _root_.JBIG2.Error Nat :=
  if n ≤ k then .ok (k - n)
  else .error (_root_.JBIG2.Error.limitExceeded .work .decode offset n k)

/-- Units for reading one coded integer or symbol number. -/
def codeCost : Nat := 16

/-- Units for a bitmap decoded pixel by pixel. -/
def bitmapCost (w h : Nat) : Nat := 64 + w * h

/-- Units per pixel of an arithmetic generic region: one with the nominal adaptive pixels of its
template (T.88 6.2.5.3), three with others, which the decoder reads one by one. (That takes twelve
times as long. Three keeps the largest image within the allowance in either case.) -/
def genericFactor (template : Nat) (at_ : List _root_.JBIG2.ATPixel) : Nat :=
  let nominal : List (Int × Int) := match template with
    | 0 => [(3, -1), (-3, -1), (2, -2), (-2, -2)]
    | 1 => [(3, -1)]
    | _ => [(2, -1)]
  if at_.map (fun p => (p.x, p.y)) == nominal then 1 else 3

/-- The same for a refinement region (T.88 6.3.5.3); template 1 has no adaptive pixels. -/
def refineFactor (template : Nat) (at_ : List _root_.JBIG2.ATPixel) : Nat :=
  if template != 0 || at_.map (fun p => (p.x, p.y)) == [(-1, -1), (-1, -1)] then 1 else 3

/-- Units for combining a bitmap into another: its bytes, and two for each row. -/
def placeCost (w h : Nat) : Nat := (w / 8 + 2) * h

/-- The text region back end `src` with every step charged to the allowance in the state. The
symbol `id` is charged as placed when its number is read. -/
def textSource {σ : Type} (p : _root_.JBIG2.Text.Params) (src : _root_.JBIG2.Text.Source σ) :
    _root_.JBIG2.Text.Source (σ × Nat) where
  int t s :=
    match take s.2 codeCost 0 with
    | .error e => .error e
    | .ok k => match src.int t s.1 with
      | .error e => .error e
      | .ok (v, s) => .ok (v, s, k)
  symbolId s :=
    match src.symbolId s.1 with
    | .error e => .error e
    | .ok (id, s') =>
      let place := (p.symbols[id]?).elim 0 fun b => placeCost b.width b.height
      match take s.2 (codeCost + place) 0 with
      | .error e => .error e
      | .ok k => .ok (id, s', k)
  refine rp s :=
    match take s.2 (refineFactor rp.grTemplate rp.atPixels * bitmapCost rp.width rp.height +
        placeCost rp.width rp.height) 0 with
    | .error e => .error e
    | .ok k => match src.refine rp s.1 with
      | .error e => .error e
      | .ok (b, s) => .ok (b, s, k)
  offset s := src.offset s.1

/-- The symbol dictionary back end `src` with every step charged to the allowance in the state;
`agg` is the back end of its aggregate symbols, itself charged by `textSource`, and `factor` the
cost of a pixel of a directly coded symbol. -/
def dictSource {σ τ : Type} (factor : Nat) (src : _root_.JBIG2.SymbolDict.Source σ)
    (agg : _root_.JBIG2.Text.Params → _root_.JBIG2.Text.Source τ) (get : σ → τ)
    (set : σ → τ → σ) : _root_.JBIG2.SymbolDict.Source (σ × Nat) where
  int t s :=
    match take s.2 codeCost 0 with
    | .error e => .error e
    | .ok k => match src.int t s.1 with
      | .error e => .error e
      | .ok (v, s) => .ok (v, s, k)
  symbolId s :=
    match take s.2 codeCost 0 with
    | .error e => .error e
    | .ok k => match src.symbolId s.1 with
      | .error e => .error e
      | .ok (v, s) => .ok (v, s, k)
  direct w h s :=
    match take s.2 (factor * bitmapCost w h) 0 with
    | .error e => .error e
    | .ok k => match src.direct w h s.1 with
      | .error e => .error e
      | .ok (b, s) => .ok (b, s, k)
  refine rp s :=
    match take s.2 (refineFactor rp.grTemplate rp.atPixels * bitmapCost rp.width rp.height) 0 with
    | .error e => .error e
    | .ok k => match src.refine rp s.1 with
      | .error e => .error e
      | .ok (b, s) => .ok (b, s, k)
  aggregate tp s :=
    match take s.2 (bitmapCost tp.width tp.height) 0 with
    | .error e => .error e
    | .ok k => match _root_.JBIG2.Text.decodeWith tp (textSource tp (agg tp)) (get s.1, k) with
      | .error e => .error e
      | .ok (b, t, k) => .ok (b, set s.1 t, k)
  collective w h s :=
    -- Decoded once, then cut into its symbols.
    match take s.2 (2 * bitmapCost w h) 0 with
    | .error e => .error e
    | .ok k => match src.collective w h s.1 with
      | .error e => .error e
      | .ok (b, s) => .ok (b, s, k)
  offset s := src.offset s.1

open _root_.JBIG2 in
/-- `JBIG2.decodeTextSegment` under the allowance `k`. -/
def textSegment (L : _root_.JBIG2.Limits) (data : Reader) (referred : List Referred) (k : Nat) :
    Except _root_.JBIG2.Error ((RegionInfo × Bitmap) × Nat) := do
  let (hd, r) ← parseTextRegionHeader data
  let n := Referred.numSymbols referred
  L.check .symbolsTotal n .text r.pos
  let k ← take k (bitmapCost hd.region.width hd.region.height / 64 + n) data.pos
  let symbols := Referred.symbols referred
  match hd.huffFlags with
  | none =>
    let len := Spec.SymbolDict.ceilLog2 n
    if hd.flags.huff then throw (_root_.JBIG2.Error.unsupported .text r.pos 0 2)
    Text.checkRegion L hd symbols.size r.pos
    Text.checkCodeLen L len r.pos
    let p := Text.Params.ofHeader hd symbols len (some L)
    let (b, _, k) ← Text.decodeWith p
      (textSource p (Text.arithSource (Text.refineContextCount p) p.symCodeLen))
      (MQ.Dec.ofReader r (Text.freshContexts p), k)
    return ((hd.region, b), k)
  | some hf =>
    Text.checkRegion L hd n r.pos
    let empty := Huffman.FastTable.ofCoded []
    let tb ← TextSegment.selectTables hf (Referred.tables referred) r.pos empty
    let k ← take k (64 * n) data.pos
    let (symCodes, r) ← TextSegment.readSymbolCodes n r
    let tb := { tb with symCodes }
    Text.checkRegion L hd symbols.size r.pos
    let p := Text.Params.ofHeader hd symbols 0 (some L)
    let (b, _, k) ← Text.decodeWith p (textSource p (Text.huffSource p tb))
      (⟨BitReader.ofReader r .text, MQ.freshContexts (Text.refineContextCount p)⟩, k)
    return ((hd.region, b), k)

open _root_.JBIG2 in
/-- `JBIG2.SymbolSegment.decodeArith` under the allowance `k`. -/
def dictArith (L : _root_.JBIG2.Limits) (hd : SymbolDictHeader) (inputs : Array Bitmap)
    (r : Reader) (start : Option SymbolContexts) (k : Nat) :
    Except _root_.JBIG2.Error ((SymbolDict.Result × ByteArray × ByteArray) × Nat) := do
  SymbolDict.checkDict L hd inputs.size r.pos
  let p := SymbolDict.Params.ofHeader hd inputs (some L)
  let R := SymbolDict.refineContextCount p
  let (gb, gr) ← match start with
    | some c =>
      if c.gb.size = SymbolDict.genericContextCount p ∧ c.gr.size = R then pure (c.gb, c.gr)
      else throw (_root_.JBIG2.Error.malformed .symbolDict r.pos 1 22)
    | none => pure (SymbolDict.freshGeneric p, MQ.freshContexts R)
  let cx := gr ++ MQ.freshContexts (IntDecode.intContextsSize p.codeLen)
  let d := MQ.Dec.ofReader r cx
  if p.huff then throw (_root_.JBIG2.Error.unsupported .symbolDict d.pos 0 2)
  let (res, st, k) ← SymbolDict.decode p
    (dictSource (genericFactor p.template p.atPixels) (SymbolDict.arithSource p)
      (fun tp => Text.arithSource (Text.refineContextCount tp) tp.symCodeLen)
      (·.d) fun s d => { s with d }) (⟨d, gb⟩, k)
  return ((res, st.gb, st.d.cx.extract 0 R), k)

open _root_.JBIG2 in
/-- `JBIG2.SymbolSegment.decodeHuffman` under the allowance `k`. -/
def dictHuffman (L : _root_.JBIG2.Limits) (hd : SymbolDictHeader) (inputs : Array Bitmap)
    (tb : SymbolDict.HuffTables) (r : Reader) (start : Option SymbolContexts) (k : Nat) :
    Except _root_.JBIG2.Error ((SymbolDict.Result × ByteArray) × Nat) := do
  SymbolDict.checkDict L hd inputs.size r.pos
  let p := SymbolDict.Params.ofHeader hd inputs (some L)
  let R := SymbolDict.refineContextCount p
  let gr ← match start with
    | some c =>
      if c.gr.size = R then pure c.gr
      else throw (_root_.JBIG2.Error.malformed .symbolDict r.pos 1 22)
    | none => pure (MQ.freshContexts R)
  let br := BitReader.ofReader r .symbolDict
  if !p.huff then throw (_root_.JBIG2.Error.unsupported .symbolDict (br.bpos / 8) 0 2)
  let agg := SymbolDict.aggTables p
  let (res, st, k) ← SymbolDict.decode p
    (dictSource 1 (SymbolDict.huffSource p tb agg) (fun tp => Text.huffSource tp agg) id
      fun _ s => s) (⟨br, gr⟩, k)
  return ((res, st.gr), k)

open _root_.JBIG2 in
/-- `JBIG2.decodeSymbolSegment` under the allowance `k`. -/
def dictSegment (L : _root_.JBIG2.Limits) (data : Reader) (referred : List Referred) (k : Nat) :
    Except _root_.JBIG2.Error (SymbolDictionary × Nat) := do
  let (hd, r) ← parseSymbolDictHeader data
  let fl := hd.flags
  if fl.huff && !fl.refAgg && (fl.ctxUsed || fl.ctxRetained) then
    throw (_root_.JBIG2.Error.malformed .symbolDict data.pos (if fl.ctxUsed then 0 else 1) 23)
  let dicts := Referred.dicts referred
  let n := Referred.numSymbols referred
  L.check .symbolsTotal n .symbolDict r.pos
  -- Gathering and exporting the symbols, and the code table of aggregates.
  let k ← take k ((if fl.refAgg then 64 else 2) * (n + hd.numNewSyms)) data.pos
  let inputs := Referred.symbols referred
  let start ← SymbolSegment.startContexts hd dicts data.pos
  if fl.huff then
    let tb ← SymbolSegment.selectTables fl (Referred.tables referred) data.pos
    let ((res, gr), k) ← dictHuffman L hd inputs tb r start k
    return ({ symbols := res.exported,
              contexts := if fl.ctxRetained then some (SymbolSegment.retained hd .empty gr)
                else none }, k)
  else
    let ((res, gb, gr), k) ← dictArith L hd inputs r start k
    return ({ symbols := res.exported,
              contexts := if fl.ctxRetained then some (SymbolSegment.retained hd gb gr)
                else none }, k)

/-- Units for each segment, whatever it holds. -/
def segmentCost : Nat := 64

open _root_.JBIG2 in
/-- Units charged for a node before it is decoded: what its data header declares. A header that
does not parse costs nothing here, because the decoder stops at it. Symbol dictionaries and text
regions are charged further while they are decoded. -/
def cost (inp : Input) (st : Control.State) (n : Node) : Nat :=
  let data := (inp.dataReader n.seg).toOption
  -- The page is copied when a region is placed on it; one unit moves 1,024 pixels.
  let page := ((st.page? (Control.pageOf n)).map fun p => p.bitmap.width * p.bitmap.height).getD 0
  segmentCost + match n.type with
  | .pageInfo => 1024
  | .immediateGeneric | .immediateLosslessGeneric | .intermediateGeneric =>
    1024 + page / 1024 + ((data.bind fun r => (parseGenericRegionHeader r).toOption).elim 0
      fun (h, _) => n.seg.dataLen + bitmapCost h.region.width h.region.height *
        if h.flags.mmr then 1 else genericFactor h.flags.template h.atPixels)
  | .intermediateRefine | .immediateRefine | .immediateLosslessRefine =>
    1024 + page / 1024 + ((data.bind fun r => (parseRefineRegionHeader r).toOption).elim 0
      fun (h, _) => refineFactor h.flags.template h.atPixels *
        bitmapCost h.region.width h.region.height)
  | .patternDict => 1024 + ((data.bind fun r => (parsePatternDictHeader r).toOption).elim 0
      -- The decoder uses an adaptive pixel one pattern to the left; then the patterns are cut out.
      fun (h, _) => (h.grayMax + 1) * (4 * bitmapCost h.width h.height))
  | .intermediateHalftone | .immediateHalftone | .immediateLosslessHalftone =>
    1024 + page / 1024 + ((data.bind fun r => (parseHalftoneHeader r).toOption).elim 0
      fun (h, _) => bitmapCost h.region.width h.region.height / 64 +
        match Control.referredPatterns st n with
        | .ok d => Halftone.work (Halftone.paramsOf h d.header.width d.header.height) d.patterns.size
        | .error _ => 0)
  | .symbolDict => 1024
  | .intermediateText | .immediateText | .immediateLosslessText => 1024 + page / 1024
  | .tables => 1024 + 128 * n.seg.dataLen
  | .endOfStripe | .endOfPage => page / 1024
  | _ => 0

open _root_.JBIG2 in
/-- `JBIG2.Control.step` under the allowance `k`. The two segment types with charged stages are
decoded here, and the decoder's step then uses their result. (`k'` is at most `k`: the sources only
take. The minimum makes that evident.) -/
def step (L : _root_.JBIG2.Limits) (opt : DecodeOptions) (inp : Input) (st : Control.State)
    (i : Nat) (n : Node) (k : Nat) : Except _root_.JBIG2.Error (Control.Next × Nat) :=
  match take k (cost inp st n) n.seg.headerStart with
  | .error e => .error e
  | .ok k =>
    match n.type with
    | .symbolDict => do
      let r ← inp.dataReader n.seg
      let refs ← Control.referredInputs st n
      let (d, k') ← dictSegment (L.forSegment n.seg.dataLen) r refs k
      return (← Control.step L opt inp st i n { Control.fast with symbolDict := fun _ _ _ => .ok d }, min k k')
    | .intermediateText | .immediateText | .immediateLosslessText => do
      let r ← inp.dataReader n.seg
      let _ ← Control.openPage st n
      let refs ← Control.referredInputs st n
      let (b, k') ← textSegment (L.forSegment n.seg.dataLen) r refs k
      return (← Control.step L opt inp st i n { Control.fast with text := fun _ _ _ => .ok b }, min k k')
    | _ =>
      match Control.step L opt inp st i n with
      | .error e => .error e
      | .ok x => .ok (x, k)

open _root_.JBIG2 in
/-- `JBIG2.Control.walk` under the allowance `k`. -/
def walk (L : _root_.JBIG2.Limits) (opt : DecodeOptions) (inp : Input) :
    List Node → Nat → Control.State → Nat → Except _root_.JBIG2.Error (Control.State × Nat)
  | [], _, st, k => .ok (st, k)
  | n :: rest, i, st, k =>
    if opt.pages.decodes (Control.pageOf n) then
      match step L opt inp st i n k with
      | .error e => .error e
      | .ok (.stop st', k) => .ok (st', k)
      | .ok (.cont st', k) =>
        let next := Control.releaseReferred opt st' n
        match L.check .retainedBytes (next.retained + next.buffered) .page n.seg.dataStart with
        | .error e => .error e
        | .ok _ => walk L opt inp rest (i + 1) next k
    else walk L opt inp rest (i + 1) (Control.releaseReferred opt st n) k

open _root_.JBIG2 in
/-- `JBIG2.decodeStructure` under the allowance `k`. -/
def decodeStructure (L : _root_.JBIG2.Limits) (opt : DecodeOptions) (inp : Input)
    (s : Structure) (k : Nat) : Except _root_.JBIG2.Error (Array Page) := do
  let (st, _) ← walk L opt inp s.nodes.toList 0 {} k
  let st ← Control.emitAll L st 0 Control.fast
  return orderPages (pageNumbers s) st.pages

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
  let pages ← decodeStructure l { opt with pages := .only number } inp g (imageWork w h)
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
