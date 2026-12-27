import LeanPdf.Shell.Gui.Edit.Layout
import LeanPdf.Shell.Gui.Overlay.Draw
import LeanPdf.Core.Write.Annots

/-!
# Marks: what is drawn of them, kept from frame to frame (task 30.12b)

Phase 30, Decision D30 (9); `SRC/DOC/gtk-shell-design.md` §8. Pure. A frame of a scroll must not work out
again what has not changed: where the icons of a page are (`Store.screenIcons` makes room for each of them),
outlines, texts. So each page with marks has a `Sheet`: small images with their places on the page's picture.
It is made again when its marks, the zoom or the rotation change; its parts are computed when they are first
drawn.

**The highlights** are multiplied into the pixels under them, as the renderer does for those in the file:
black text stays black. lean-gtk paints only one colour over another, so the pixels are cut out of the page's
picture, multiplied (`Marks.multiplyRect`, as in the Tk viewer) and drawn over it. Until the picture of the
present zoom is there, a translucent colour stands in.

A drawing or text too large for an image (`imagePixels`) is drawn from its outline every time.
-/

namespace LeanPdf.Shell.Gui.Edit

open LeanPdf LeanPdf.Core LeanPdf.Shell.App
open Raster.Geom (Pt)
open LeanGtk (IRect DisplayList Rgba Image Path)
open Overlay (Placed Quad quadOf)

/-- Most pixels of a kept image: 4 MiB. -/
def imagePixels : Nat := 1 <<< 20

/-- An opaque colour, or one with an opacity in percent. -/
def colourOf (c : Marks.Rgb) (percent : Nat := 100) : Rgba :=
  .ofStraight ⟨UInt8.ofNat c.1, UInt8.ofNat c.2.1, UInt8.ofNat c.2.2, UInt8.ofNat (min 255 (percent * 255 / 100))⟩

/-! ### A page on the screen -/

/-- What the drawings of a page depend on. -/
structure Ground where
  /-- Device pixels per point. -/
  zoom : Rat
  /-- The rotation the page is shown with. -/
  turn : Doc.Rotation
  /-- The page box. -/
  box : Raster.Geom.Box

/-- From the page to its picture. -/
def Ground.matrix (g : Ground) : Raster.Geom.Aff := Raster.Geom.viewMatrix g.zoom g.turn g.box

/-- A point of the page on its picture, to 1/16 of a pixel: exact numbers of a pen have long denominators,
and the painter computes with them. -/
def Ground.at' (g : Ground) (p : Pt) : LeanGtk.Pt :=
  let q := g.matrix.apply p
  ⟨((q.x * 16).floor : Rat) / 16, ((q.y * 16).floor : Rat) / 16⟩

/-- The whole pixels that a box of the page covers on its picture. -/
def Ground.rect (g : Ground) (b : Raster.Geom.Box) : IRect :=
  (Placed.of g.matrix 0 0).rect true (quadOf b)

/-- The rectangle larger by `n` on every side. -/
def grown (n : Int) (r : IRect) : IRect := ⟨r.x0 - n, r.y0 - n, r.x1 + n, r.y1 + n⟩

/-- Something drawn in `rect` by `live`, as an image if it is not too large. -/
def spriteOf (rect : IRect) (live : Int → Int → DisplayList) : Sprite :=
  let (w, h) := (rect.width.toNat, rect.height.toNat)
  if w * h ≤ imagePixels then { rect, image := some (Chrome.paint w h (live (-rect.x0) (-rect.y0))), live }
  else { rect, image := none, live }

/-! ### Notes -/

/-- The colour of the dashed lines of notes. -/
def dashColour : Rgba := .ofRgb 0xc9 0x9a 0x00

/-- A dashed line one pixel (`k`) thick, 4 on and 2 off: along x or y. -/
def dashImage (k length : Nat) (upright : Bool) : Image :=
  let on (i : Nat) : Bool := i / k % 6 < 4
  let c := dashColour
  let pixel (b : Bool) (d : ByteArray) : ByteArray :=
    if b then (((d.push c.r).push c.g).push c.b).push 255 else (((d.push 0).push 0).push 0).push 0
  let (w, h) := if upright then (k, length) else (length, k)
  let bytes := (List.range h).foldl (init := ByteArray.emptyWithCapacity (4 * w * h)) fun d y =>
    (List.range w).foldl (fun d x => pixel (on (if upright then y else x)) d) d
  if ok : bytes.size = 4 * w * h then ⟨w, h, bytes, ok⟩ else Overlay.speck .transparent

/-- The dashed frame around a rectangle, as four thin images. -/
def dashed (k : Nat) (r : IRect) : List Sprite :=
  let (w, h) := (r.width.toNat, r.height.toNat)
  if w == 0 || h == 0 then []
  else
    let across := some (dashImage k w false)
    let down := some (dashImage k h true)
    [{ rect := ⟨r.x0, r.y0, r.x1, r.y0 + k⟩, image := across }, { rect := ⟨r.x0, r.y1 - k, r.x1, r.y1⟩, image := across },
     { rect := ⟨r.x0, r.y0, r.x0 + k, r.y1⟩, image := down }, { rect := ⟨r.x1 - k, r.y0, r.x1, r.y1⟩, image := down }]

/-- The ends of the line from a moved icon to its text (`Viewer.leaderEnds`): the point of the first
rectangle nearest to the icon's centre, and the point of the icon nearest to that. -/
def leaderEnds (q icon : Raster.Geom.Box) : Pt × Pt :=
  let into (lo hi v : Rat) : Rat := max lo (min hi v)
  let a : Pt := ⟨into q.llx q.urx ((icon.llx + icon.urx) / 2), into q.lly q.ury ((icon.lly + icon.ury) / 2)⟩
  (a, ⟨into icon.llx icon.urx a.x, into icon.lly icon.ury a.y⟩)

/-- That line, dashed. -/
def leader (g : Ground) (k : Nat) (q icon : Raster.Geom.Box) : Sprite :=
  let (a, b) := leaderEnds q icon
  let (a, b) := (g.at' a, g.at' b)
  let rect : IRect := grown (k + 1) ⟨(min a.x b.x).floor, (min a.y b.y).floor, (max a.x b.x).ceil, (max a.y b.y).ceil⟩
  spriteOf rect fun x y =>
    let p := (Path.empty.moveTo ⟨a.x + x, a.y + y⟩).lineTo ⟨b.x + x, b.y + y⟩
    .stroke p { width := k, dash := #[4 * k, 2 * k] } (.solid dashColour)

/-- The outline of a part of the note glyph, taken to the screen by `at'`. -/
def glyphPath (at' : Rat → Rat → LeanGtk.Pt) (segments : List Write.Annots.GlyphSeg) : Path :=
  segments.foldl (init := Path.empty) fun p seg => match seg with
    | .move x y => p.moveTo (at' x y)
    | .line x y => p.lineTo (at' x y)
    | .curve x1 y1 x2 y2 x y => p.cubicTo (at' x1 y1) (at' x2 y2) (at' x y)
    | .close => p.close

/-- **The icon of a note** `side` device pixels wide, with an empty pixel around: `Write.Annots.noteGlyph`, the
geometry of the icon in the file, turned with the page. -/
def noteIcon (turn : Doc.Rotation) (k : Rat) (side : Nat) (c : Marks.Color) : Image :=
  let g := Write.Annots.noteGlyph
  let z : Rat := side / Write.Annots.noteSide
  let m := Raster.Geom.viewMatrix z turn ⟨0, 0, Write.Annots.noteSide, Write.Annots.noteSide⟩
  let at' (x y : Rat) : LeanGtk.Pt := let q := m.apply ⟨x, y⟩; ⟨q.x + 1, q.y + 1⟩
  let byte (v : Rat) : UInt8 := UInt8.ofNat (v * 255 + 1 / 2).floor.toNat
  let ink : Rgba := .ofRgb (byte g.ink.1) (byte g.ink.2.1) (byte g.ink.2.2)
  let (r, gr, b) := c.rgb
  let shade (n : Nat) : Nat := (n * g.foldShade).floor.toNat
  let pen (w : Rat) : LeanGtk.StrokeStyle := { width := max k (w * z), cap := .round, join := .round }
  let body := glyphPath at' g.body
  let fold := glyphPath at' g.fold
  Chrome.paint (side + 2) (side + 2) <| .container <|
    [.fill body .nonzero (.solid (colourOf c.rgb)), .fill fold .nonzero (.solid (colourOf (shade r, shade gr, shade b))),
     .stroke body (pen g.outline) (.solid ink), .stroke fold (pen g.outline) (.solid ink)] ++
    g.lines.map fun (p, q) =>
      .stroke ((Path.empty.moveTo (at' p.1 p.2)).lineTo (at' q.1 q.2)) (pen g.lineWidth) (.solid ink)

/-! ### Texts and drawings -/

/-- The path of a stroke with the corner of the page's picture at `(x, y)`; one point is a dot. -/
def strokePath (g : Ground) (x y : Int) (points : List Pt) : Path :=
  let put (p : Pt) : LeanGtk.Pt := let q := g.at' p; ⟨q.x + x, q.y + y⟩
  match points with
  | [] => .empty
  | [p] => let q := put p; (Path.empty.moveTo q).lineTo ⟨q.x + 1 / 16, q.y⟩
  | p :: rest => rest.foldl (fun path q => path.lineTo (put q)) (Path.empty.moveTo (put p))

/-- The pen of a drawing: at least one pixel (`k`) wide. -/
def pen (g : Ground) (k : Rat) (width : Nat) : LeanGtk.StrokeStyle :=
  { width := max k (width * g.zoom), cap := .round, join := .round }

/-- A drawing: its strokes. -/
def ink (g : Ground) (k : Rat) (strokes : List (List Pt)) (width opacity : Nat) (rgb : Marks.Rgb) : Option Sprite :=
  let box := (Write.Annots.inkBox (strokes.map (·.map Marks.ptPair)) width).map Marks.boxOfRect
  box.map fun b => spriteOf (grown (2 + k.ceil) (g.rect b)) fun x y =>
    .container (strokes.map fun points =>
      .stroke (strokePath g x y points) (pen g k width) (.solid (colourOf rgb opacity)))

/-- The font size at which a line of an added text is set before it is placed. -/
def setSize : Nat := 16

/-- **An added text**: each line in lean-gtk's own font, stretched to the width that the line has in Helvetica,
the font of the file, so that it fills the box that the file will have. -/
def freeText (g : Ground) (fonts : Option (LeanGtk.LayoutFonts .default)) (m : Marks.Mark) (text : String) (pos : Pt)
    (size : Nat) (rgb : Marks.Rgb) : Option Sprite := do
  let fonts ← fonts
  let box ← m.box
  let v := g.matrix
  let glyphs := (Write.Annots.textLines text).zipIdx.flatMap fun (line, i) =>
    let shown := String.ofList (line.map Write.Annots.drawnChar)
    let set : LeanGtk.Result (Array LeanGtk.OutlineGlyph) := do
      let leaf ← LeanGtk.TextLeaf.ofString (fonts.face .body) (.ofPx setSize) shown
      let p := leaf.natural {}
      let paint ← p.paint (.solid (colourOf rgb)) ⟨0, 0⟩
      -- From the set line to the page: `down` and `along` points per pixel of it.
      let down : Rat := size / setSize
      let natural := p.contentWidth.toRat
      let along := if natural == 0 then down else Write.Annots.lineEm line * size / natural
      let x0 := pos.x + Write.Annots.ftPad
      let base := pos.y - Write.Annots.ftPad - size - i * Write.Annots.lineFactor * size
      let y0 := base + down * p.metrics.baseline.toRat
      let toPage : LeanGtk.Aff := ⟨along, 0, 0, -down, x0, y0⟩
      let toScreen : LeanGtk.Aff := ⟨v.a, v.b, v.c, v.d, v.e, v.f⟩
      return paint.glyphs.map fun o => { o with placement := o.placement * (toPage * toScreen) }
    (set.toOption.getD #[]).toList
  let glyphs := glyphs.toArray
  return spriteOf (grown 2 (g.rect box)) fun x y =>
    .glyphRun (glyphs.map fun o => { o with placement := o.placement * LeanGtk.Aff.translate x y }) (.solid (colourOf rgb))

/-! ### Sheets -/

/-- What of a mark the viewer draws itself: what is not in the file, a comment (its icon in the file has no
appearance of its own), and an added text for which the renderer has no font. -/
def drawsIcon (f : Marks.MarkFacts) (m : Marks.Mark) : Bool := m.isNote && (!f.isSaved m.id || f.isComment m)

/-- See `drawsIcon`. -/
def drawsBody (hasFont : Bool) (f : Marks.MarkFacts) (m : Marks.Mark) : Bool :=
  !f.isSaved m.id || m.isFreeText && !hasFont

/-- The body of a text or drawing as it is drawn. -/
def bodyOf (g : Ground) (fonts : Option (LeanGtk.LayoutFonts .default)) (k : Nat) (m : Marks.Mark) : Option Sprite :=
  match m.kind with
  | .freeText t p size rgb => freeText g fonts m t p size rgb
  | .ink strokes w o rgb => ink g k strokes w o rgb
  | _ => none

/-- The images of the marks of a page: first the dashed lines of all notes, so that none crosses an icon,
then the icons, texts and drawings in their order. Without the marks `except`, which something else shows. -/
def spritesOf (g : Ground) (fonts : Option (LeanGtk.LayoutFonts .default)) (hasFont : Bool) (k : Nat) (f : Marks.MarkFacts)
    (icons : Marks.Icons) (marks : List Marks.Mark) : Array Sprite :=
  let lines := marks.flatMap fun m =>
    if !m.isNote then [] else
    m.quads.flatMap (fun q => dashed k (g.rect q)) ++
      (if m.iconMoved then match m.quads.head?, icons.get? m.id with
        | some q, some b => [leader g k q b]
        | _, _ => [] else [])
  -- Notes of one size and colour share their image.
  let step := fun (acc : List ((Nat × Marks.Color) × Image) × List Sprite) (m : Marks.Mark) =>
    let (made, out) := acc
    if m.isNote then
      match if drawsIcon f m then icons.get? m.id else none with
      | none => acc
      | some b =>
        let r := g.rect b
        let side := max 1 ((b.urx - b.llx) * g.zoom + 1 / 2).floor.toNat
        let (image, made) := match made.find? (·.1 == (side, m.color)) with
          | some (_, i) => (i, made)
          | none => let i := noteIcon g.turn k side m.color; (i, ((side, m.color), i) :: made)
        (made, { rect := ⟨r.x0 - 1, r.y0 - 1, r.x0 + side + 1, r.y0 + side + 1⟩, image := some image } :: out)
    else if m.isEditor && drawsBody hasFont f m then (made, (bodyOf g fonts k m).toList ++ out)
    else acc
  (lines ++ (marks.foldl step ([], [])).2.reverse).toArray

/-- Most highlights on a page for which overlapping ones are multiplied with each other; beyond, each is
multiplied with the page alone. -/
def mostCrossed : Nat := 500

/-- **The pieces of a picture under highlights**, multiplied. `bands` are their rectangles on the picture. -/
def tinted (i : Image) (bands : Array (IRect × Marks.Rgb)) : Array (IRect × Image) :=
  let whole : IRect := ⟨0, 0, i.w, i.h⟩
  let cut := bands.filterMap fun (r, c) => (Canvas.common r whole).map (·, c)
  cut.filterMap fun (r, c) =>
    let (w, h) := (r.width.toNat, r.height.toNat)
    let under := Marks.cropRgba i.bytes i.w r.x0.toNat r.y0.toNat w h
    let over := if cut.size ≤ mostCrossed then cut.filterMap fun (q, d) => (Canvas.common q r).map (·, d) else #[(r, c)]
    let data := over.foldl (init := under) fun d (q, c) =>
      Marks.multiplyRect d w (q.x0 - r.x0).toNat (q.y0 - r.y0).toNat (q.x1 - r.x0).toNat (q.y1 - r.y0).toNat c
    if ok : data.size = 4 * w * h then some (r, ⟨w, h, data, ok⟩) else none

/-- The view that the sheet of page `p` must be made for. -/
def standOf (s : State) (p : Nat) : Rat × Doc.Rotation := (zoomOf s p, s.canvas.rot)

/-- What the drawings of page `p` depend on. -/
def groundOf (s : State) (p : Nat) : Ground :=
  { zoom := zoomOf s p, turn := (s.pages[p]?.map s.canvas.turn).getD .r0, box := pageBox s p }

/-- Device pixels of a line that is one logical pixel thick. -/
def hairline (s : State) : Nat := max 1 (s.opts.scale.factor + 1 / 2).floor.toNat

/-- The marks that something else shows: the one that is dragged, and the text in the open box. -/
def aside (e : Part) (id : Nat) : Bool :=
  (match e.drag with | some (.move i _ _ true _) => i == id | _ => false) || e.box.any (·.id == some id)

/-- The sheet of page `p` with these marks. -/
def sheetOf (s : State) (e : Part) (facts : Marks.MarkFacts) (p : Nat) (marks : List Marks.Mark) : Sheet :=
  let g := groundOf s p
  let store := e.marks
  let icons : Thunk Marks.Icons := .mk fun _ => store.screenIcons g.box p
  let hasFont := (s.opts.subst.get? .helvetica).isSome
  let shown := marks.filter (!aside e ·.id)
  { page := p, stand := standOf s p, marks, icons
    bands := .mk fun _ => (marks.filter fun m => m.isHighlight && !facts.isSaved m.id).toArray.flatMap fun m =>
      (m.quads.map fun q => (quadOf q, m.color.rgb)).toArray
    sprites := .mk fun _ => spritesOf g s.opts.fonts hasFont (hairline s) facts icons.get shown }

/-- The highlights of a sheet on the pictures that the canvas has now. A piece for a picture that is still the
same is kept. -/
def Sheet.tint (s : State) (t : Sheet) : Sheet :=
  let c := s.canvas
  let g := groundOf s t.page
  let bands := t.bands
  let make (gen : Nat) (tile : Option View.Tile) (zoom : Rat) (i : Image) : Tint :=
    let (x, y) := (tile.map fun t => ((t.x : Int), (t.y : Int))).getD (0, 0)
    { gen, tile, zoom, size := (i.w, i.h)
      pieces := .mk fun _ =>
        let at' := Placed.of g.matrix (-x) (-y)
        tinted i (bands.get.map fun (q, rgb) => (at'.rect false q, rgb)) }
  let old (gen : Nat) (tile : Option View.Tile) (zoom : Rat) : Option Tint :=
    t.tints.find? fun u => u.gen == gen && u.tile == tile && u.zoom == zoom
  if !t.marks.any (·.isHighlight) then t
  else if c.tiled t.page then
    { t with tints := (c.arrived ++ c.tiles).filterMap fun (k, tile, i) =>
        if k.page != t.page then none
        else i.map fun i => (old k.gen (some tile) k.zoom).getD (make k.gen (some tile) k.zoom i) }
  else
    { t with tints := match c.images[t.page]?.join with
        | none => []
        -- A picture that waits for its successor (zoom 0) keeps its pieces.
        | some p => if p.zoom == 0 && !t.tints.isEmpty then t.tints
          else [(old s.gen none p.zoom).getD (make s.gen none p.zoom p.image)] }

/-- **Makes the sheets that are missing or out of date.** `anew`: all of them, because the marks have changed. -/
def fresh (s : State) (e : Part) (anew : Bool) : Part :=
  if e.marks.marks.isEmpty then { e with sheets := [] }
  else if anew then
    let facts := e.marks.markFacts
    let pages := e.marks.marks.foldl (init := (∅ : Std.TreeMap Nat (List Marks.Mark))) fun t m =>
      t.insert m.page (m :: t.getD m.page [])
    { e with sheets := pages.toList.map fun (p, marks) => (sheetOf s e facts p marks.reverse).tint s }
  else
    let facts : Thunk Marks.MarkFacts := .mk fun _ => e.marks.markFacts
    { e with sheets := e.sheets.map fun t =>
        (if t.stand == standOf s t.page then t else sheetOf s e facts.get t.page t.marks).tint s }

/-- The boxes of the icons on page `p`. -/
def iconsOn (s : State) (e : Part) (p : Nat) : Marks.Icons :=
  match e.sheets.find? (·.page == p) with
  | some t => t.icons.get
  | none => e.marks.screenIcons (pageBox s p) p

end LeanPdf.Shell.Gui.Edit
