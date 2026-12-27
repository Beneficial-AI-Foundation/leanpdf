import LeanPdf.Shell.Gui.Chrome.Layout
import LeanPdf.Shell.Gui.Overlay.Selection

/-!
# Marks: where everything is (task 30.12b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. From a point of the canvas to one of a page and
back, and the places of what the marks put over the window: the bubble with its colour picker, the note
editor, the text box and the pop-overs of the tools. All of these places are computed from the state when
they are needed, so they follow scrolling and zooming by themselves. They are in the coordinates of the
window's content (`Chrome.Box`), logical pixels; sizes and rules are those of `App/Bubble.lean`.

`Chrome.placeAt` asks `placeAt` here, so that a press on one of them is none on the pages.
-/

namespace LeanPdf.Shell.Gui.Edit

open LeanPdf LeanPdf.Core LeanPdf.Shell.App
open Raster.Geom (Pt)
open Chrome (Box)

/-! ### Pages -/

/-- The page box of page `p`, as the marks need it. -/
def pageBox (s : State) (p : Nat) : Raster.Geom.Box := (s.pages[p]?.map (·.box)).getD Save.letterBox

/-- The zoom of page `p`, device pixels per point. -/
def zoomOf (s : State) (p : Nat) : Rat := s.canvas.zooms[p]?.getD 1

/-- The point of page `p` at a place of the canvas (logical pixels), also beside the page: a drag that began
on it. -/
def pointOn (s : State) (p : Nat) (at' : LeanGtk.Point) : Option Pt := do
  let c := s.canvas
  let pl ← View.placeOf c.places p
  let g ← s.pages[p]?
  let z ← c.zooms[p]?
  guard (0 < z)
  let (x, y) := Canvas.device s.opts at'
  return Raster.Geom.toPage z (c.turn g) g.box ⟨x + c.left - (pl.x : Rat), y + c.top - (pl.y : Rat)⟩

/-- The top left corner of the canvas, device pixels of the window (`State.corner`, which imports this
area). -/
def corner (s : State) : Int × Int := (s.window.1 - s.canvas.view.1, (Chrome.taken s).1)

/-- A point of the window as a point of the canvas, logical pixels. -/
def onCanvas (s : State) (p : LeanGtk.Point) : LeanGtk.Point :=
  let (x, y) := corner s
  p - ⟨s.opts.logical x.toNat, s.opts.logical y.toNat⟩

/-- Page and point under a point of the window, if it is on the part of the canvas that shows pages. -/
def pageAt (s : State) (p : LeanGtk.Point) : Option PagePoint :=
  let q := onCanvas s p
  if s.canvas.onPages s.opts q then Overlay.pointAt s q else none

/-- The canvas without its scrollbars, in the window's content. -/
def canvasBox (s : State) : Box :=
  let k := s.opts.scale.factor
  let (x, y) := corner s
  ⟨(x / k).floor, (y / k).floor - Chrome.strip s, (s.canvas.port.1 / k).floor, (s.canvas.port.2 / k).floor⟩

/-- A rectangle of the scroll region, in logical pixels of it. Bubbles are placed there, as in the Tk viewer.
-/
def regionRect (s : State) (p : Nat) (b : Raster.Geom.Box) : Option Bubble.Rect := do
  let pl ← View.placeOf s.canvas.places p
  let (x0, y0, x1, y1) ← s.canvas.boxOn s.pages p b
  let k := s.opts.scale.factor
  return ⟨(pl.x + x0) / k, (pl.y + y0) / k, (pl.x + x1) / k, (pl.y + y1) / k⟩

/-- A point of the scroll region (logical pixels) in the window's content. -/
def fromRegion (s : State) (x y : Rat) : Int × Int :=
  let k := s.opts.scale.factor
  let c := canvasBox s
  ((x - s.canvas.left / k + 1 / 2).floor + c.x, (y - s.canvas.top / k + 1 / 2).floor + c.y)

/-- A rectangle of the scroll region as a box of the window's content. Its size stays the same while the
pages move. -/
def windowBox (s : State) (r : Bubble.Rect) : Box :=
  let (x, y) := fromRegion s r.x0 r.y0
  ⟨x, y, (r.x1 - r.x0).ceil, (r.y1 - r.y0).ceil⟩

/-! ### The bubble -/

/-- A selected mark, if it is there. -/
def selectedMark (e : Part) : Option Marks.Mark := e.selected.bind e.marks.find?

/-- The selection on the last of its pages: page and rectangles. The bubble hangs on it. -/
def selectionBoxes (s : State) : Option (Nat × List Raster.Geom.Box) := do
  let ((p, _, _), quads) ← s.overlay.bands.getLast?
  let box (q : Overlay.Quad) : Raster.Geom.Box := ⟨q.x0 / 1024, q.y0 / 1024, q.x1 / 1024, q.y1 / 1024⟩
  return (p, quads.get.toList.map box)

/-- **The bubble and where it is**, in logical pixels of the scroll region: after a selection the one with
Highlight and Add comment, on a selected highlight, text or drawing the one for it. None while a button is
held on the pages, and none while a text box is open. -/
def bubbleAt (s : State) : Option (Bubble.Kind × Bubble.Rect) :=
  let e := s.edit
  if e.drag.isSome || e.box.isSome || s.overlay.press.isSome || s.pages.isEmpty then none
  else
    let k := s.opts.scale.factor
    let area : Bubble.Rect := ⟨0, 0, s.canvas.region.1 / k, s.canvas.region.2 / k⟩
    let on (p : Nat) (boxes : List Raster.Geom.Box) (kind : Bubble.Kind) : Option (Bubble.Kind × Bubble.Rect) :=
      (Bubble.place (boxes.filterMap (regionRect s p)) kind.width Bubble.height area).map (kind, ·)
    let mark := selectedMark e
    let selection := (selectionBoxes s).filter (!·.2.isEmpty)
    match selection, mark.filter (·.isEditor) with
    | none, some m => m.box.bind fun b => on m.page [b] .editor
    | _, _ => (Bubble.kindFor selection.isSome (mark.any (·.isHighlight)) e.ui).bind fun kind =>
      match kind, selection, mark with
      | .float, some (p, boxes), _ => on p boxes .float
      | .edit, _, some m => on m.page m.quads .edit
      | _, _, _ => none

/-- Where the colour picker of the bubble is, if it is open. -/
def pickerAt (s : State) (bubble : Option (Bubble.Kind × Bubble.Rect)) : Option Bubble.Rect :=
  let k := s.opts.scale.factor
  match bubble with
  | some (.edit, r) =>
    if s.edit.ui.picker then some (Bubble.pickerRect r ⟨0, 0, s.canvas.region.1 / k, s.canvas.region.2 / k⟩) else none
  | _ => none

/-! ### The note editor and the text box -/

/-- The size of the note editor, logical pixels. -/
def noteSize : Int × Int := (300, 172)

/-- The text in the note editor, relative to its box. -/
def noteTextBox (b : Box) : Box := ⟨b.x + 13, b.y + 33, b.w - 26, b.h - 33 - 47⟩

/-- **Where the note editor is**: beside the icon of its note, at its height, moved so that it stays over the
canvas. -/
def noteBox (s : State) : Option Box := do
  let m ← s.edit.note.id?.bind s.edit.marks.find?
  let c := canvasBox s
  let (w, h) := noteSize
  let icon := ((s.edit.marks.screenIcons (pageBox s m.page) m.page).get? m.id).bind (regionRect s m.page)
  let (x, y) := match icon with
    | some r => fromRegion s (r.x1 + 8) r.y0
    | none => (c.x + 40, c.y + 40)
  -- If there is no room to the right, it goes to the left of the icon, not over it.
  let x := match icon with
    | some r => if x + w ≤ c.x + c.w then x else (fromRegion s r.x0 r.y0).1 - 8 - w
    | none => x
  return ⟨max c.x (min x (c.x + c.w - w)), max c.y (min y (c.y + c.h - h)), w, h⟩

/-- **The open text box**: where its text begins (window's content, logical pixels), the font size there, and
the size that its text needs with that size, about. -/
def textBoxAt (s : State) (t : TextBox) : Option (Int × Int × Rat × Int × Int) := do
  let pad := Write.Annots.ftPad
  let p : Pt := ⟨t.corner.pt.x + pad, t.corner.pt.y - pad⟩
  let r ← regionRect s t.corner.page ⟨p.x, p.y, p.x, p.y⟩
  let (x, y) := fromRegion s r.x0 r.y0
  let size := max 4 (t.size * zoomOf s t.corner.page / s.opts.scale.factor)
  let lines := Write.Annots.textLines t.text
  let widest := (lines.map Write.Annots.lineEm).foldl max 0
  -- lean-gtk's font is a little wider than Helvetica; a line must not wrap while it is typed.
  let w := ((widest * 6 / 5 + 3) * size).ceil
  return (x, y, size, w, (lines.length * (size * 3 / 2)).ceil + 4)

/-- A text with its caret set for lean-gtk's editor, in a view of this size. `caret`: `none` at its end. -/
def textLayout (s : State) (text : String) (caret : Option Nat) (w h : Int) (size lineHeight : Rat) :
    Option (LeanGtk.EditorLayout .default) := do
  let fonts ← s.opts.fonts
  let made : LeanGtk.Result (LeanGtk.EditorLayout .default) := do
    let b ← LeanGtk.TextBuffer.ofString .default text
    let b := match caret with | some n => b.select n n | none => b
    LeanGtk.EditorLayout.make (fonts.face .body) b ⟨.ofPx w, .ofPx h⟩ (.ofRat size) (.ofRat lineHeight)
  made.toOption

/-- The text of a note that is only shown, scrolled by `noteTop`, and the height it needs, logical pixels. -/
def shownNote (s : State) (b : Box) : Option (LeanGtk.EditorLayout .default × Int) := do
  let t := noteTextBox b
  let l ← textLayout s s.edit.noteText none t.w t.h 14 18
  let h := max t.h l.paragraph.size.h.toRat.ceil
  -- lean-gtk's editor scrolls to its caret; here the wheel decides.
  return ({ l with scroll := ⟨0, .ofPx (min (h - t.h) s.edit.noteTop)⟩ }, h)

/-! ### The pop-overs of the tools -/

/-- Where the pop-over of a tool is: under its button, right-aligned with it (`Popover.left`). -/
def popBox (s : State) (t : Toolbar.Tool) (height : Rat) : Option Box := do
  let bar ← Chrome.bandBox s .toolbar
  let b ← Chrome.pieceBox s fun
    | .button b => b.act == .tool t
    | _ => false
  let x := (Bubble.Popover.left b.x b.w (Chrome.inner s).1).floor
  return ⟨x, bar.y + bar.h + 4, Bubble.Popover.width.ceil, height.ceil⟩

/-- The pop-over of the Highlight tool, if it is open. -/
def highlightPopBox (s : State) : Option Box :=
  if s.edit.ui.popover && !s.pages.isEmpty then popBox s .highlight Bubble.Popover.height else none

/-- The pop-over of Add text or Draw, if it is open. -/
def editorPopBox (s : State) : Option Box :=
  let u := s.edit.ui
  if !u.edPop || s.pages.isEmpty then none
  else match u.editor with
    | .none => none
    | .text => popBox s .text (Bubble.EdPop.height .text)
    | .draw => popBox s .draw (Bubble.EdPop.height .draw)

/-- **What of this area a point of the window's content hits.** -/
def placeAt (s : State) (x y : Int) : Option Place :=
  if (highlightPopBox s).any (·.has x y) then some .highlightPop
  else if (editorPopBox s).any (·.has x y) then some .editorPop
  else if s.edit.note.isOpen && (noteBox s).any (·.has x y) then some .note
  else none

end LeanPdf.Shell.Gui.Edit
