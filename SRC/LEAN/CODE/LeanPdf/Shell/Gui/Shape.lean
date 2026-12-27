import LeanPdf.Shell.Gui.Edit
import LeanPdf.Shell.Gui.Overlay

/-!
# The shape of the pointer over the pages (task 30.36)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The rules are those of the Tk viewer
(`Toolbar.cursorFor`): an I-beam over text, a hand over links and marks, a cross while drawing.

The shape is a function of the state and the place, not a part of the state. lean-gtk asks for it after every
step and every frame, and tells the window only a change. So it follows the tool, the pages and the answers of
the worker at once, also under a pointer that rests, and a pointer that moves causes no message and no frame.
It must be cheap in return: `Overlay.within` and `Edit.marked` look into what is kept of each page.
-/

namespace LeanPdf.Shell.Gui

open LeanGtk (Point PointerShape)
open LeanPdf.Shell.App

/-- The shape for a name of Tk's; `none`: the arrow. -/
def shapeOf : String → Option PointerShape
  | "crosshair" => some .crosshair
  | "hand2" => some .pointer
  | "xterm" => some .text
  | _ => none

/-- What a press at a point of a page hits (`Toolbar.hitOf`): a mark, else a link, else a glyph. Links and text
are looked for only if the tool tells them apart. -/
def State.hitAt (s : State) (p : PagePoint) : Toolbar.Hit :=
  if Edit.marked s.edit p then .mark
  else if !Overlay.tells s then .empty
  else if ((s.overlay.links[p.page]?.join).bind (Links.linkAt · p.pt)).isSome then .link
  else if (s.overlay.glyphs[p.page]?).any fun t => Overlay.within t.get p.pt then .text
  else .empty

/-- The shape at a point of a page. -/
def State.shapeOn (s : State) (p : PagePoint) : Option PointerShape :=
  let mode := Toolbar.Mode.of s.edit.ui
  -- While drawing it does not matter what is there.
  shapeOf (Toolbar.cursorFor mode (if mode == .draw then .empty else s.hitAt p))

/-- **The shape at a point of the canvas**, logical pixels; `none`: the arrow. While a button is held it is the
one of the press, as in the Tk viewer, and a note that is moved has its own. -/
def State.shapeAt (s : State) (p : Point) : Option PointerShape :=
  if s.pages.isEmpty then none
  else match s.edit.drag, s.canvas.held with
    | some (.stroke ..), _ => some .crosshair
    | some (.move id _ _ far _), _ =>
      if far && (s.edit.marks.find? id).any (·.isNote) then some .move else some .pointer
    | _, some (.thumb ..) | _, some .other => none
    | _, _ => match s.overlay.press.filter (·.held) with
      | some d => s.shapeOn d.start
      | none => if s.canvas.onPages s.opts p then (Overlay.pointAt s p).bind s.shapeOn else none

end LeanPdf.Shell.Gui
