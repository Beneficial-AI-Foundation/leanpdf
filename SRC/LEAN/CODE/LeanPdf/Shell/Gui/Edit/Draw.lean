import LeanPdf.Shell.Gui.Edit.Sheet

/-!
# Marks: how they look over the pages (task 30.12b)

Phase 30, Decision D30 (9); `SRC/DOC/gtk-shell-design.md` §8. Pure. This runs for every frame of a scroll: it
only places what `Edit/Sheet.lean` keeps, and leaves out what is not in view. The colours are those of the Tk
viewer.
-/

namespace LeanPdf.Shell.Gui.Edit

open LeanPdf LeanPdf.Core LeanPdf.Shell.App
open LeanGtk (IRect DisplayList Rgba)
open Overlay (Placed Quad quadOf)

/-- The frame around the selected mark. -/
def selectionColour : Rgba := .ofRgb 0x00 0x60 0xdf

/-- **What stands in for a highlight** until the pixels under it are there: over white it is exactly the
colour, over black the colour without its white part. -/
def veil (c : Marks.Rgb) : Rgba :=
  let low := min c.1 (min c.2.1 c.2.2)
  let a := 255 - low
  let up (n : Nat) : UInt8 := UInt8.ofNat ((n - low) * 255 / max 1 a)
  .ofStraight ⟨up c.1, up c.2.1, up c.2.2, UInt8.ofNat a⟩

/-- The rectangle moved by `(x, y)`. -/
def moved (x y : Int) (r : IRect) : IRect := ⟨r.x0 + x, r.y0 + y, r.x1 + x, r.y1 + y⟩

/-- A filled rectangle, where it is in view. -/
def filled (seen : IRect) (c : Rgba) (r : IRect) : Option DisplayList :=
  (Canvas.common r seen).map fun r => .fill (.ofRect ⟨.ofPx r.x0, .ofPx r.y0, .ofPx r.x1, .ofPx r.y1⟩) .nonzero (.solid c)

/-- A frame `n` pixels thick inside a rectangle. -/
def framed (seen : IRect) (c : Rgba) (n : Int) (r : IRect) : List DisplayList :=
  [⟨r.x0, r.y0, r.x1, r.y0 + n⟩, ⟨r.x0, r.y1 - n, r.x1, r.y1⟩, ⟨r.x0, r.y0, r.x0 + n, r.y1⟩, ⟨r.x1 - n, r.y0, r.x1, r.y1⟩].filterMap
    fun q => (Canvas.common q seen).bind fun q => Canvas.stretched seen (Overlay.speck c) q

/-- A sprite with the corner of the page's picture at `(x, y)`; `ratio`: how much larger the page is now than
when the sprite was made. -/
def Sprite.draw (t : Sprite) (seen : IRect) (x y : Int) (ratio : Rat := 1) : Option DisplayList :=
  let edge (n : Int) : Int := if ratio == 1 then n else (ratio * n).floor
  let r : IRect := ⟨x + edge t.rect.x0, y + edge t.rect.y0, x + edge t.rect.x1, y + edge t.rect.y1⟩
  match t.image with
  | some i => Canvas.stretched seen i r
  | none => if ratio != 1 then none else (Canvas.common r seen).map fun r => .clip (.rect r) (t.live x y)

/-- The part of a page's picture that the canvas shows. -/
def seenOf (c : Canvas.Part) (p : Nat) (frame : IRect) : IRect :=
  let port : IRect := match View.placeOf c.places p with
    | some pl => let x := frame.x0 - pl.x + c.left; let y := frame.y0 - pl.y + c.top; ⟨x, y, x + c.port.1, y + c.port.2⟩
    | none => frame
  (Canvas.common port frame).getD ⟨0, 0, 0, 0⟩

/-- The highlights of a page: the multiplied pixels, and where they are not there yet the veil. -/
def highlights (s : State) (t : Sheet) (frame seen : IRect) : List DisplayList :=
  let c := s.canvas
  let zoom := zoomOf s t.page
  let tiled := c.tiled t.page
  let usable := t.tints.filter fun u => match u.tile with
    | none => !tiled && ((u.size.1 : Int), (u.size.2 : Int)) == (frame.width, frame.height)
    | some _ => tiled && u.zoom == zoom
  let whole := if tiled then
      (View.viewVisible (c.tiledPages.filter (·.page == t.page))).all fun (_, v) => usable.any (·.tile == some v)
    else !usable.isEmpty
  let veils := if whole then [] else
    let at' := Placed.of (groundOf s t.page).matrix frame.x0 frame.y0
    t.bands.get.toList.filterMap fun (q, rgb) => filled seen (veil rgb) (at'.rect false q)
  veils ++ usable.flatMap fun u =>
    let (x, y) := (u.tile.map fun v => ((v.x : Int), (v.y : Int))).getD (0, 0)
    u.pieces.get.toList.filterMap fun (r, i) => Canvas.stretched seen i (moved (frame.x0 + x) (frame.y0 + y) r)

/-- How far a drag has moved its mark, whole pixels. -/
def shift (g : Ground) (a b : Raster.Geom.Pt) : Int × Int :=
  let (p, q) := (g.matrix.apply a, g.matrix.apply b)
  ((q.x - p.x + 1 / 2).floor, (q.y - p.y + 1 / 2).floor)

/-- What the frame of the selected mark goes around: the icon of a note, the box of a text or drawing, the
lines of a highlight. -/
def outlined (s : State) (m : Marks.Mark) : List Raster.Geom.Box :=
  let e := s.edit
  if m.isNote then ((iconsOn s e m.page).get? m.id).toList
  else if m.isEditor then m.box.toList
  else if e.ui.showAll then m.quads else []

/-- What a drag shows on page `p`: the stroke so far, or the mark under the pointer with its frame. -/
def dragging (s : State) (p : Nat) (g : Ground) (frame seen : IRect) : List DisplayList :=
  let e := s.edit
  let k := hairline s
  match e.drag with
  | some (.stroke q points) =>
    if q != p then [] else
    [.clip (.rect seen) (.stroke (strokePath g frame.x0 frame.y0 points.toList) (pen g k e.ui.inkThick)
      (.solid (colourOf e.ui.inkColor e.ui.inkOpacity)))]
  | some (.move id start last true look) =>
    match e.marks.find? id with
    | none => []
    | some m =>
      if m.page != p then [] else
      let (dx, dy) := shift g start last
      let boxes := outlined s m
      let line := match if m.isNote then m.quads.head? else none, boxes with
        | some q, [b] =>
          let far : Raster.Geom.Box := ⟨b.llx + last.x - start.x, b.lly + last.y - start.y, b.urx + last.x - start.x, b.ury + last.y - start.y⟩
          ((leader g k q far).draw seen frame.x0 frame.y0).toList
        | _, _ => []
      line ++ ((look.get.bind (·.draw seen (frame.x0 + dx) (frame.y0 + dy))).toList) ++
        boxes.flatMap fun b => framed seen selectionColour (2 * k) (moved (frame.x0 + dx) (frame.y0 + dy) (grown (3 * k) (g.rect b)))
  | _ => []

/-- **What is drawn of the marks over page `p`**, whose picture lies at `frame`. -/
def paint (s : State) (p : Nat) (frame : IRect) : List DisplayList :=
  let e := s.edit
  let seen := seenOf s.canvas p frame
  let g := groundOf s p
  let still := match e.sheets.find? (·.page == p) with
    | none => []
    | some t =>
      let ratio := if t.stand.1 == 0 then 0 else zoomOf s p / t.stand.1
      let sprites := if t.stand.2 != s.canvas.rot || ratio == 0 then [] else
        t.sprites.get.toList.filterMap (·.draw seen frame.x0 frame.y0 ratio)
      let selected := match selectedMark e with
        | some m => if m.page != p || aside e m.id then [] else
          let k := hairline s
          (outlined s m).flatMap fun b =>
            framed seen selectionColour (2 * k) (moved frame.x0 frame.y0 (grown (3 * k) (g.rect b)))
        | none => []
      (if e.ui.showAll then highlights s t frame seen else []) ++ sprites ++ selected
  still ++ dragging s p g frame seen

end LeanPdf.Shell.Gui.Edit
