import JPEG2000.Image
import LeanPdf.Core.Error
import LeanPdf.Core.Limits

/-!
# JPEG 2000 image adapter (Plan.md §3, decoder integration plan §9, M10 task 10.2a)

`decode` takes the original PDF dimensions and the payload after preceding filters.
It uses the stages of the pinned pure JPEG2000 decoder, splitting header admission from
tile reconstruction to check the PDF dimensions first. Channel selection comes before
palette expansion and display scaling. This lets a PDF Indexed palette replace JP2
colour columns while still selecting an independently mapped JP2 opacity column.

The raster consumer passes the returned dimensions, `bpc := 8`, component count and
interleaved bytes to `Raster.Image.Src.ofPlan`. Use its resolved PDF conversion, or choose
one from the embedded space and profile. Indexed bytes use `Norm.index`. Mask bytes use
a separate one-component source; for a stencil use the stencil conversion with 8-bit
input. The caller owns PDF Decode, external masks, matte removal and compositing. In
particular the adapter reports associated colours unchanged so matte removal happens once.
`decodeChannels` also exposes exact signed samples and precisions for consumers that
need native sample units (e.g. colour keys or ICC conversion).

**Work of one image** (task 29.19). The decoder's limits bound what is allocated, not the time.
Its fast kernels work in 32 bits; a component that does not fit is decoded again in unbounded
integers, about 10 to 20 times slower, and a file of 120 bytes can ask for that on 2^26
samples. `Work` charges the coding passes before the fast kernels run and the exact kernels
before they start; `geometryLimits` bounds the bookkeeping per tile, component and resolution
before the header is parsed. `native` runs the decoder's own stages under these charges: an
image it returns is the one `JPEG2000.Decode.nativeFromHeader` returns
(`Spec.JpxWork.native_eq`).
-/

namespace LeanPdf.Quarantine.JPX

/-- Colour interpretation selected by the PDF image or mask dictionary. -/
inductive Colour where
  /-- Honour JP2 colour layout, palette, ICC or sYCC conversion. -/
  | embedded
  /-- Interpret mapped colour channels in the resolved PDF space, including DeviceN. -/
  | pdf (components : Nat)
  /-- Use the codestream index feeding the JP2 colour columns for the PDF's palette. -/
  | indexed
  /-- PDF image-mask stencil. Its sole colour channel must have one-bit samples. -/
  | stencil
  /-- External soft mask: one colour channel, or a JP2 with only opacity. -/
  | mask
  /-- Extract the declared whole-image opacity from a JP2, even if it also has colours. -/
  | opacity
  deriving BEq, Inhabited

/-- Resolved PDF space for interpreting bare codestreams during page rendering.
See the PDF.js channel-grid comparisons in SRC/DOC/jpx-pages.md. -/
inductive RenderSpace where
  /-- Device colour, with the arity given by `Colour.pdf`. -/
  | device
  /-- DeviceN tint inputs, before the PDF tint transform. -/
  | deviceN
  /-- Other PDF spaces, or no PDF colour declaration. -/
  | other
  deriving BEq, Inhabited

/-- PDF colour precedence, embedded soft-mask selection and wavelet reduction. -/
structure Options where
  colour : Colour := .embedded
  smaskInData : Nat := 0
  reduce : Nat := 0
  /-- Rendering requests a preferred scale. Clamp it to the available, nonempty
  resolutions and try coarser resolutions when the reconstruction byte budget binds. -/
  fit : Bool := false
  /-- PDF colour-key ranges in native component units, before display scaling. -/
  key : List (Int × Int) := []
  /-- Page rendering interprets bare channel counts in the PDF space and checks
  requested opacity. The standalone API defaults to strict JPX channel selection. -/
  renderSpace : Option RenderSpace := none
  deriving Inhabited

/-- Reduced image geometry and colour metadata. Embedded space ranges refer to the input.
The embedded ICC profile bytes are retained only when the JP2 colour space governs. -/
structure Geometry where
  w : Nat
  h : Nat
  x0 : Nat
  y0 : Nat
  space : Option JPEG2000.Color.ColourSpace
  iccProfile : Option ByteArray

/-- Exact selected channels on the reduced reference grid. The optional soft mask records
whether the colours are premultiplied. -/
structure Channels extends Geometry where
  colours : Array JPEG2000.Channel
  indexed : Bool
  alpha : Option JPEG2000.SoftMask

/-- One byte of coverage per reduced pixel; associated colours require the PDF matte rule. -/
structure Alpha where
  data : ByteArray
  premultiplied : Bool

/-- Row-major eight-bit raster sources. Indexed bytes are literal indices, all other
colour and opacity samples are linearly scaled over their individual signed/depth ranges. -/
structure Image extends Geometry where
  nc : Nat
  data : ByteArray
  alpha : Option Alpha
  /-- Coverage from the PDF colour key, when it applies instead of a soft mask. -/
  keyMask : Option ByteArray := none

private def byteCap (l : Limits) := min l.maxDecodedStreamBytes l.maxDecodedTotalBytes

private def byteLimit (l : Limits) : LimitKind :=
  if l.maxDecodedTotalBytes < l.maxDecodedStreamBytes then .decodedTotalBytes else .decodedStreamBytes

private def checkBytes (l : Limits) (n : Nat) : Except Error Unit :=
  if n ≤ byteCap l then pure () else throw (.limitExceeded (byteLimit l))

private def decoderLimits (l : Limits) : JPEG2000.Limits :=
  { maxInputBytes := l.maxInputBytes, maxImageArea := l.maxImagePixels,
    maxDecodedBytes := byteCap l }

private def translate (l : Limits) (e : JPEG2000.Error) : Error :=
  match e with
  | .malformed loc _ | .truncated loc _ => .malformed (loc.offset.getD 0) s!"JPX: {e}"
  | .unsupported .. => .unsupported s!"JPX: {e}"
  | .limitExceeded _ k _ _ => .limitExceeded (match k with
    | .inputBytes => .inputBytes
    | .imageSide | .imageArea => .imagePixels
    | .decodedBytes | .workSamples => byteLimit l
    -- No separate PDF limit kind exists for the decoder's packet and table quotas.
    | _ => .decodedStreamBytes)

/-! ## Work limits (task 29.19) -/

/-- Work still allowed for one image. One unit is one sample visited by one coding pass. -/
structure Work where
  /-- For the coding passes. -/
  passes : Nat
  /-- For the kernels in unbounded integers. -/
  exact : Nat
  deriving Repr, Inhabited, DecidableEq

/-- Pass work allowed whatever the file size: 32 passes over each of the 2^26 samples that an
image has at most under the default limits. -/
def passBase : Nat := 1 <<< 31

/-- Further pass work per byte of the file. Samples with more than 32 passes have more than
eight bits; an encoder spends far more than 1/256 byte on each of their passes. -/
def passPerByte : Nat := 256

/-- Work allowed in unbounded integers. The fast kernels fail when a value leaves 32 bits, far
outside the range of 8-bit and 16-bit samples, so an encoder's image does not come here. -/
def exactWork : Nat := 1 <<< 26

/-- Exact work per sample of a component besides its coding passes. -/
def exactPerSample : Nat := 32

/-- Exact work per sample of the irreversible colour transform. -/
def exactPerColour : Nat := 8

/-- Allowance of a file of `size` bytes. -/
def Work.start (size : Nat) : Work :=
  { passes := passBase + size * passPerByte, exact := exactWork }

/-- Charge coding passes. -/
def Work.takePasses (w : Work) (n : Nat) : Except JPEG2000.Error Work :=
  if n ≤ w.passes then .ok { w with passes := w.passes - n }
  else .error (.unsupported (.at .tier1) "more coding work than one image may have")

/-- Charge work in unbounded integers. -/
def Work.takeExact (w : Work) (n : Nat) : Except JPEG2000.Error Work :=
  if n ≤ w.exact then .ok { w with exact := w.exact - n }
  else .error (.unsupported (.at .dwt) "too many samples outside 32 bits")

/-- Pass work of the resolutions `0 … nl` of a component: over its code-blocks, area times
passes. -/
def passWork (nl : Nat) (precs : Array (Array JPEG2000.Tier2.Packet.PrecinctOut)) : Nat :=
  (precs.extract 0 (nl + 1)).foldl (fun n res => res.foldl (fun n prec => prec.bands.foldl
    (fun n b => b.blocks.foldl
      (fun n cb => n + JPEG2000.Tier2.Geometry.rectArea cb.geom.rect * cb.numPasses) n) n) n) 0

/-- The packets of component `c` in a tile; none in a tile without tile-parts. -/
def packets (store : Option JPEG2000.Tier2.Packet.TileCodeBlocks) (c : Nat) :
    Array (Array JPEG2000.Tier2.Packet.PrecinctOut) :=
  (store.map (·.comps.getD c #[])).getD #[]

/-- The fast irreversible attempt, under the preconditions that
`JPEG2000.IrreversibleDispatch.component` checks first. -/
def fast97? (L : JPEG2000.Limits) (data : ByteArray) (tc : JPEG2000.Tier2.Geometry.TileCompGeom)
    (depth F reduce : Nat) (precs : Array (Array JPEG2000.Tier2.Packet.PrecinctOut)) :
    Option JPEG2000.IrreversibleDispatch.Spatial :=
  let r := JPEG2000.Assemble.reduceRect tc.rect reduce
  if reduce ≤ tc.params.levels ∧ tc.params.levels ≤ L.maxDecompLevels ∧
      ¬ (r.x1 < r.x0 ∨ r.y1 < r.y0) then
    match JPEG2000.IrreversibleDispatch.tryCompact L data tc depth F reduce precs with
    | .ok q => q
    | .error _ => none
  else none

/-- Exact work of component `c` of a tile. -/
def exactCost (tc : JPEG2000.Tier2.Geometry.TileCompGeom) (reduce passes : Nat) : Nat :=
  exactPerSample * JPEG2000.Tier2.Geometry.rectArea (JPEG2000.Assemble.reduceRect tc.rect reduce)
    + passes

/-- `JPEG2000.TileDispatch.component` under a work allowance. The passes are charged first; the
exact kernels are charged when the fast ones have failed, before they start. -/
def component (L : JPEG2000.Limits) (h : JPEG2000.Header.Header) (data : ByteArray)
    (g : JPEG2000.Progression.Layout) (coding : JPEG2000.Header.Coding)
    (store : Option JPEG2000.Tier2.Packet.TileCodeBlocks) (reduce : Nat) (c : Fin g.numComps)
    (w : Work) : Except JPEG2000.Error (JPEG2000.TileDispatch.Spatial × Work) :=
  let tc := g.comp c
  let depth := (h.siz.components.getD c default).depth.toNat
  let F := JPEG2000.Assemble.fracBitsOf h.siz (coding.mctApplies h.siz) c
  let precs := packets store c
  let passes := passWork (tc.params.levels - reduce) precs
  match w.takePasses passes with
  | .error e => .error e
  | .ok w =>
    match tc.params.transform with
    | .reversible53 =>
      match JPEG2000.ReversibleDispatch.compactPlane? L data tc depth F reduce precs with
      | some p => .ok (.rev (.plane p), w)
      | none =>
        match w.takeExact (exactCost tc reduce passes) with
        | .error e => .error e
        | .ok w =>
          match JPEG2000.WideAssembly.tileComp L data tc depth F reduce precs with
          | .error e => .error e
          | .ok p =>
            match JPEG2000.ReversibleDispatch.wideSource L p (tc.params.levels - reduce) with
            | .error e => .error e
            | .ok s => .ok (.rev s, w)
    | .irreversible97 =>
      match fast97? L data tc depth F reduce precs with
      | some q => .ok (.irrev q, w)
      | none =>
        match w.takeExact (exactCost tc reduce passes) with
        | .error e => .error e
        | .ok w =>
          match JPEG2000.IrreversibleDispatch.component L data tc depth F reduce precs false with
          | .error e => .error e
          | .ok q => .ok (.irrev q, w)

/-- `JPEG2000.IrreversibleDispatch.ict` with its exact matrix charged before it starts. -/
def ict (L : JPEG2000.Limits) (y cb cr : JPEG2000.IrreversibleDispatch.Spatial) (w : Work) :
    Except JPEG2000.Error ((JPEG2000.IrreversibleDispatch.Spatial ×
      JPEG2000.IrreversibleDispatch.Spatial × JPEG2000.IrreversibleDispatch.Spatial) × Work) := do
  let area := JPEG2000.Tier2.Geometry.rectArea y.rect + JPEG2000.Tier2.Geometry.rectArea cb.rect +
    JPEG2000.Tier2.Geometry.rectArea cr.rect
  L.check (.at .mct) .workSamples area
  if JPEG2000.WideReversible.SameShape y.rect cb.rect cr.rect ∧ JPEG2000.WideICT.Ordered y.rect ∧
      JPEG2000.WideICT.Ordered cb.rect ∧ JPEG2000.WideICT.Ordered cr.rect ∧ cb.bits = y.bits ∧
      cr.bits = y.bits then
    match JPEG2000.IrreversibleDispatch.compactICT y cb cr with
    | some out => return (out, w)
    | none =>
      let w ← w.takeExact (exactPerColour * area)
      let (r, g, b) ← JPEG2000.WideICT.ictInverse L y.toWide cb.toWide cr.toWide
      return ((.wide r, .wide g, .wide b), w)
  else throw (.malformed (.at .mct) "incompatible ICT component grids or fractional bits")

/-- `JPEG2000.TileDispatch.sources` with the exact irreversible colour transform charged. -/
def sources (L : JPEG2000.Limits) (mct : Bool) (ps : Array JPEG2000.TileDispatch.Spatial)
    (w : Work) : Except JPEG2000.Error (Array JPEG2000.NativeOutput.Source × Work) := do
  match mct, ps[0]?, ps[1]?, ps[2]? with
  | true, some (JPEG2000.TileDispatch.Spatial.irrev y), some (JPEG2000.TileDispatch.Spatial.irrev cb),
      some (JPEG2000.TileDispatch.Spatial.irrev cr) =>
    let ((r, g, b), w) ← ict L y cb cr w
    return ((((ps.map (·.source)).setIfInBounds 0 r.source).setIfInBounds 1
      g.source).setIfInBounds 2 b.source, w)
  | _, _, _, _ => return (← JPEG2000.TileDispatch.sources L mct ps, w)

/-- The components `i, i + 1, …` (`n` of them) of a tile, appended to `out`. -/
def components {α : Type} {m : Nat} (f : Fin m → Work → Except JPEG2000.Error (α × Work)) :
    (n i : Nat) → i + n = m → Array α → Work → Except JPEG2000.Error (Array α × Work)
  | 0, _, _, out, w => .ok (out, w)
  | n + 1, i, h, out, w =>
    match f ⟨i, by omega⟩ w with
    | .error e => .error e
    | .ok (x, w) => components f n (i + 1) (by omega) (out.push x) w

/-- `JPEG2000.TileDispatch.tile` under a work allowance. -/
def tile (L : JPEG2000.Limits) (h : JPEG2000.Header.Header) (data : ByteArray)
    (g : JPEG2000.Progression.Layout) (coding : JPEG2000.Header.Coding)
    (store : Option JPEG2000.Tier2.Packet.TileCodeBlocks) (reduce : Nat) (w : Work) :
    Except JPEG2000.Error (Array JPEG2000.NativeOutput.Source × Work) := do
  L.check JPEG2000.Assemble.loc .workSamples (g.comps.foldl (fun n tc =>
    n + JPEG2000.Tier2.Geometry.rectArea (JPEG2000.Assemble.reduceRect tc.rect reduce)) 0)
  let (ps, w) ← components (component L h data g coding store reduce) g.numComps 0 (by omega)
    (Array.emptyWithCapacity g.numComps) w
  sources L (coding.mctApplies h.siz) ps w

/-- Reconstruct one tile and write it to the output. -/
def step (L : JPEG2000.Limits) (h : JPEG2000.Header.Header) (data : ByteArray) (reduce : Nat)
    (st : Array JPEG2000.NativeOutput.OutputComponent × Work)
    (t : Nat × Option JPEG2000.Tier2.Packet.TileCodeBlocks) :
    Except JPEG2000.Error (Array JPEG2000.NativeOutput.OutputComponent × Work) := do
  let (dst, w) := st
  let (g, coding) ← JPEG2000.Progression.Layout.ofHeader h t.1
  let (src, w) ← tile L h data g coding t.2 reduce w
  return (← JPEG2000.NativeOutput.writeTile L h.siz reduce g coding dst src, w)

/-- `JPEG2000.Decode.nativeFromHeader` under the work allowance of the file. -/
def native (L : JPEG2000.Limits) (h : JPEG2000.Header.Header) (data : ByteArray) (reduce : Nat) :
    Except JPEG2000.Error JPEG2000.CodestreamImage := do
  let initial ← JPEG2000.NativeOutput.allocOutput L h.siz reduce
  JPEG2000.Decode.withTiles L h data (initial, Work.start data.size) (fun t tcb => .ok (t, tcb))
    (fun _ => 0) (step L h data reduce) fun (ds, _) sat => ⟨h, reduce, ds.map .native, sat⟩

/-- Bookkeeping allowed per image, in units of one resolution of one component of one tile
(1 to 2 microseconds). An image of at most four components and 16,384 tiles stays below it, and
so does one of a single component in any tiling (`Spec.JpxWork.geometryLimits_ordinary`). -/
def geometryWork : Nat := 1 <<< 23

/-- Bookkeeping per component of a tile besides its resolutions, among `tiles` tiles: each
component looks its tile up in a list. -/
def perTileComp (tiles : Nat) : Nat := 5 + tiles / 1024

/-- Limits for an image of `tiles` tiles and `comps` components: as many decomposition levels as
`geometryWork` leaves room for, and `none` if it leaves none. -/
def geometryLimits (L : JPEG2000.Limits) (tiles comps : Nat) : Option JPEG2000.Limits :=
  let room := geometryWork / max 1 (tiles * comps)
  if room < perTileComp tiles then none
  else some { L with maxDecompLevels := min L.maxDecompLevels (room - perTileComp tiles) }

/-- Parse the header with the limits that its tile grid leaves. The main header is read first,
as `JPEG2000.Header.parse` does, so its errors are the same. -/
def parseHeader (L : JPEG2000.Limits) (bytes : ByteArray) :
    Except JPEG2000.Error (JPEG2000.Limits × JPEG2000.Header.Header) := do
  let c ← JPEG2000.Box.parseFile L bytes
  let r ← JPEG2000.TilePart.rangeReader bytes
    { offset := c.codestream.start, length := c.codestream.len }
  let (mh, _) ← JPEG2000.Marker.parseMainHeader L r
  -- The decoder's own refusals of a grid come first.
  JPEG2000.Header.checkGeometry L mh
  let tiles := JPEG2000.TilePart.numTiles mh.siz
  let some L := geometryLimits L tiles mh.siz.csiz
    | throw (.limitExceeded (.at .marker) .tiles tiles geometryWork)
  return (L, ← JPEG2000.Header.parse L bytes)

private structure Selection where
  mapping : JPEG2000.Color.Mapping
  nc : Nat
  alphaAssociated : Option Bool
  missingTints : Nat := 0

private def componentOf : JPEG2000.Color.Source → Nat
  | .direct c | .palette c _ => c

private def select (opts : Options) (mapping : JPEG2000.Color.Mapping)
    (layout : JPEG2000.Color.ChannelLayout) : Except Error Selection := do
  let source := fun (i : Nat) => mapping.sources[i]?.elim
    (throw (.malformed 0 "JPX: missing mapped channel")) pure
  let colours ← layout.colours.mapM source
  let alpha ← layout.alpha.mapM source
  let selected ← match opts.colour with
    | .pdf n =>
      if colours.size != n then
        throw (.malformed 0 s!"JPX: {colours.size} colours for {n}-component PDF colour space")
      pure colours
    | .indexed =>
      let some first := colours[0]? | throw (.malformed 0 "JPX: missing index channel")
      let index := componentOf first
      unless colours.all (fun c => componentOf c == index) do
        throw (.malformed 0 "JPX: Indexed colour channels use different codestream components")
      pure #[.direct index]
    | .stencil =>
      if mapping.sources.size != 1 || colours.size != 1 then
        throw (.malformed 0 "JPX: stencil needs one colour channel")
      pure colours
    | .mask =>
      if colours.size == 1 then pure colours
      else if colours.isEmpty && alpha.isSome then pure alpha.toArray
      else throw (.malformed 0 "JPX: mask needs one sample channel")
    | .opacity =>
      if alpha.isNone then throw (.malformed 0 "JPX: missing opacity channel")
      pure alpha.toArray
    | .embedded => pure colours
  if selected.isEmpty then throw (.malformed 0 "JPX: no colour channels")
  if selected.size > 32 then throw (.unsupported "JPX: raster supports at most 32 colour channels")
  let useAlpha := opts.smaskInData != 0 && opts.colour != .stencil && opts.colour != .mask && opts.colour != .opacity
  let mask := if useAlpha then alpha else none
  return { mapping := { mapping with sources := selected ++ mask.toArray }, nc := selected.size,
           alphaAssociated := mask.map fun _ => opts.smaskInData == 2 || layout.premultiplied }

private def channelSelection (l : Limits) (L : JPEG2000.Limits) (opts : Options)
    (hdr : Option JPEG2000.Box.Jp2Header) (n : Nat) (known : Option Nat) :
    Except Error Selection := do
  let mapping ← match hdr with
    | some h => (JPEG2000.Color.resolveMapping L h n).mapError (translate l)
    | none => pure (JPEG2000.Color.identityMapping n)
  let defs := hdr.bind (·.cdef)
  -- CDEF identifies colour and opacity independently of COLR under a PDF override.
  -- Without CDEF, COLR can distinguish mapped colours from trailing auxiliary channels.
  let count := match opts.colour with
    | .embedded => known
    | .pdf k => if defs.isNone && known == some k then known else none
    | .indexed | .mask | .stencil => if defs.isNone then known else none
    | .opacity => none
  let layout ← (JPEG2000.Color.channelLayout count mapping.sources.size defs).mapError (translate l)
  if opts.colour == .embedded && known.any (· != layout.colours.size) then
    throw (.malformed 0 "JPX: too few channels for embedded colour space")
  -- On the PDF.js channel grid, the same raw A,B samples are two declared tints,
  -- undeclared gray, or gray with straight opacity, depending on the dictionary.
  match hdr, opts.renderSpace, opts.colour, opts.smaskInData, n with
  | none, some _, .embedded, 0, 2 => return ← select opts mapping { colours := #[0] }
  | none, some .device, .pdf 1, 1, 2 => return ← select opts mapping { colours := #[0], alpha := some 1 }
  | none, some .device, .pdf 3, 1, 3 => return ← select opts mapping layout  -- opaque RGB
  | none, some .deviceN, .pdf k, 0, _ =>
    if n < k then
      if k > 32 then throw (.unsupported "JPX: raster supports at most 32 colour channels")
      let s ← select { opts with colour := .pdf n } mapping layout
      return { s with missingTints := k - n }
  | _, _, _, _, _ => pure ()
  let s ← select opts mapping layout
  if opts.renderSpace.isSome && opts.smaskInData != 0 && s.alphaAssociated.isNone then
    throw (.malformed 0 "JPX: SMaskInData requires whole-image opacity")
  return s

private def channelsFromHeader (l : Limits) (L : JPEG2000.Limits) (header : JPEG2000.Header.Header)
    (bytes : ByteArray) (opts : Options) : Except Error Channels := do
  let err := translate l
  let orig := JPEG2000.Header.imageRect header.siz
  let rect := JPEG2000.Assemble.reduceRect orig opts.reduce
  if rect.width == 0 || rect.height == 0 then throw (.unsupported "JPX: empty reduced image grid")
  let area := rect.width * rect.height
  let cellBytes := if header.siz.components.all JPEG2000.NativeOutput.compact then 4 else 8
  let L := { L with maxWorkSamples := min L.maxWorkSamples (byteCap l / cellBytes) }
  let hdr := header.container.bind (·.header)
  let space := hdr.map JPEG2000.Color.resolveColourSpace |>.getD .unknown
  let selection ← channelSelection l L opts hdr header.siz.components.size (space.numColours bytes)
  let profile := match opts.colour, space with
    | .embedded, .icc range => some range
    | _, _ => none
  let keyPlane := selection.alphaAssociated.isNone && !opts.key.isEmpty &&
    opts.key.length == selection.nc + selection.missingTints
  let packedChannels := selection.mapping.sources.size + selection.missingTints + (if keyPlane then 1 else 0)
  checkBytes l (area * packedChannels + (profile.map (·.len)).getD 0)
  let decoded ← (native L header bytes opts.reduce).mapError err
  let comps : Array JPEG2000.Color.Channel := decoded.comps.map fun c =>
    { plane := c.samples, format := { depth := c.depth, signed := c.signed, dx := c.dx, dy := c.dy } }
  let mapped ← (JPEG2000.Color.applyMapping L selection.mapping comps).mapError err
  if opts.colour == .stencil && !mapped.all (fun c => c.format.depth == 1) then
    throw (.malformed 0 "JPX: stencil samples must have one-bit precision")
  let sycc := space == .sYCC || (space == .unknown && JPEG2000.Image.looksSycc decoded.comps)
  let (space, mapped) ←
    if opts.colour == .embedded && sycc then
      (JPEG2000.Image.convertSycc L rect.x0 rect.y0 (Array.range selection.nc) mapped).mapError err
    else pure (space, mapped)
  -- Missing tints share one unsigned zero plane. Charge each interleaved output tint.
  let fresh := mapped.foldl (fun cells c =>
    if JPEG2000.Image.atFullRes rect.width rect.height c then cells else cells + area)
    (if selection.missingTints > 0 then area else 0)
  (L.check JPEG2000.Image.loc .workSamples fresh).mapError err
  checkBytes l (mapped.foldl (fun size c => size + area * JPEG2000.Header.bytesPerSample c.format.depth)
    (area * selection.missingTints))
  let full ← mapped.mapM fun c => do
    let plane ← (JPEG2000.Image.upsample rect.x0 rect.y0 rect.width rect.height c).mapError err
    pure ({ plane, depth := c.format.depth, signed := c.format.signed } : JPEG2000.Channel)
  let alpha ← selection.alphaAssociated.mapM fun premultiplied => do
    let channel ← (JPEG2000.Image.pick full selection.nc).mapError err
    pure ({ channel, premultiplied } : JPEG2000.SoftMask)
  let mut colours := full.extract 0 selection.nc
  if selection.missingTints > 0 then
    let zero := JPEG2000.Bytes.Plane.zero rect.width rect.height
    colours := colours ++ Array.replicate selection.missingTints { plane := zero, depth := 8, signed := false }
  return { w := rect.width, h := rect.height, x0 := rect.x0, y0 := rect.y0,
           space := if opts.colour == .embedded then some space else none,
           iccProfile := profile.map fun r => bytes.extract r.start (r.start + r.len),
           colours, alpha, indexed := opts.colour == .indexed }

/-- Decode selected channels at native precision. Both input forms use SIZ geometry.
Work-plane groups are bounded in cells using four bytes for compact samples and eight
when any native component needs wide storage. These and the decoder's logical byte
checks are per allocation group. The caller can pass the remaining document allowance
in `maxDecodedTotalBytes`; page and pixmap allocations are accounted for by raster. -/
def decodeChannels (l : Limits) (width height : Nat) (bytes : ByteArray) (opts : Options := {}) :
    Except Error Channels := do
  if width == 0 || height == 0 then throw (.malformed 0 "JPX: empty PDF image dimensions")
  if width * height > l.maxImagePixels then throw (.limitExceeded .imagePixels)
  if opts.smaskInData > 2 then throw (.malformed 0 "JPX: invalid /SMaskInData")
  let L := decoderLimits l
  let err := translate l
  (L.check JPEG2000.Decode.loc .decompLevels opts.reduce).mapError err
  let (L, header) ← (parseHeader L bytes).mapError err
  let orig := JPEG2000.Header.imageRect header.siz
  if orig.width != width || orig.height != height then
    throw (.malformed 0 s!"JPX: SIZ {orig.width}×{orig.height} differs from PDF {width}×{height}")
  let decodeAt := fun reduce => channelsFromHeader l L header bytes { opts with reduce }
  if !opts.fit then return ← decodeAt opts.reduce
  -- Only the actual tile-component coding parameters determine the available levels.
  let maxLevel := header.tiles.foldl (fun k t =>
    t.coding.comps.foldl (fun k c => min k c.levels) k) L.maxDecompLevels
  let mut last := Error.unsupported "JPX: no usable resolution"
  -- Wavelet reduction of palette indices can produce new index values before lookup.
  let palette := (header.container.bind (·.header)).any (·.pclr.isSome)
  let start := if palette then 0 else min opts.reduce maxLevel
  -- Odd origins can leave a coarsened reference grid empty. Its finer levels are usable.
  let start := (List.range (start + 1)).foldl (fun k j =>
    let r := JPEG2000.Assemble.reduceRect orig j
    if r.width > 0 && r.height > 0 then j else k) 0
  for j in [start:maxLevel + 1] do
    let r := JPEG2000.Assemble.reduceRect orig j
    if r.width == 0 || r.height == 0 then break
    match decodeAt j with
    | .ok img => return img
    | .error (.limitExceeded k) =>
      unless k == .decodedStreamBytes || k == .decodedTotalBytes do throw (.limitExceeded k)
      last := .limitExceeded k
    | .error e => throw e
  throw last

private def indexBytes (c : JPEG2000.Channel) (area : Nat) : Except Error ByteArray := do
  let mut out := ByteArray.emptyWithCapacity area
  for i in [0:area] do
    let some index := c.get? i | throw (.malformed 0 "JPX: missing index sample")
    -- PDF hival is at most 255. Preserve exact indices through that range; the PDF
    -- palette conversion subsequently clamps to its own hival.
    out := out.push (min 255 index.toNat).toUInt8
  return out

/-- Decode raster-ready source and mask bytes. Whole-image opacity is omitted for mode 0
and when the file has none. Mode 2 or an associated CDEF channel sets `premultiplied`. -/
def decode (l : Limits) (width height : Nat) (bytes : ByteArray) (opts : Options := {}) :
    Except Error Image := do
  let c ← decodeChannels l width height bytes opts
  let useKey := c.alpha.isNone && !opts.key.isEmpty && opts.key.length == c.colours.size
  let keyMask ← if useKey then do
      let pairs := c.colours.zip opts.key.toArray
      let mut mask := ByteArray.emptyWithCapacity (c.w * c.h)
      for i in [0:c.w * c.h] do
        let inside := pairs.all fun (ch, lo, hi) =>
          (ch.get? i).any fun v => lo ≤ v && v ≤ hi
        mask := mask.push (if inside then 0 else 255)
      pure (some mask)
    else pure none
  let pack := fun cs => (JPEG2000.interleave (decoderLimits l) c.w c.h cs false).mapError (translate l)
  let data ← if c.indexed then do
      let some index := c.colours[0]? | throw (.malformed 0 "JPX: missing index channel")
      indexBytes index (c.w * c.h)
    else pack c.colours
  let alpha ← c.alpha.mapM fun m => do
    let data ← pack #[m.channel]
    pure ({ data, premultiplied := m.premultiplied } : Alpha)
  return { toGeometry := c.toGeometry, nc := c.colours.size, data, alpha, keyMask }

end LeanPdf.Quarantine.JPX
