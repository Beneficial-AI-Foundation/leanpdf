import LeanPdf.Shell.Gui.Canvas
import LeanPdf.Shell.Gui.Overlay
import LeanPdf.Shell.Gui.Edit
import LeanPdf.Shell.Gui.Chrome
import LeanPdf.Shell.Gui.Side
import LeanPdf.Shell.Gui.Files
import LeanGtk.View.Builder

/-!
# How the parts of the view fit together (task 30.10b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The areas give their parts, this file
puts them together:

    Chrome.top
    Side.panel | Canvas.view, with Edit.layer and Overlay.layer over each page
    Chrome.bottom
    and over all: Edit.dialog, Chrome.dialog, Overlay.dialog, Files.dialog (the last one on top)

An area that shows nothing gives `none`. While all do, **the canvas is the window's only content**, which
lean-gtk's fast path for scrolling needs. The canvas gets what the others leave (`State.room`), so a side
bar that opens makes the pages fit again without a word to the canvas.
-/

namespace LeanPdf.Shell.Gui

open LeanGtk

/-- What is left of the window for the canvas, device pixels; at least one. -/
def State.room (s : State) : Nat × Nat :=
  let (top, bottom) := Chrome.insets s
  (max 1 (s.window.1 - Side.inset s), max 1 (s.window.2 - top - bottom))

/-- The top left corner of the canvas, logical pixels of the window. -/
def State.corner (s : State) : Point := ⟨s.opts.logical (Side.inset s), s.opts.logical (Chrome.insets s).1⟩

/-- What is drawn over a page: marks below, selection and hits above. -/
def State.layers (s : State) : Canvas.Layer := fun p frame =>
  Edit.layer s p frame ++ Overlay.layer s p frame

/-- The canvas with its layers. -/
def State.canvasView (s : State) (minimum : Size := ⟨.ofPx 1, .ofPx 1⟩) : LeanGtk.View Msg :=
  Canvas.view s.canvas s.layers minimum

/-- The content of the window. -/
def State.view (s : State) : LeanGtk.View Msg :=
  let size : Size := ⟨s.opts.logical s.room.1, s.opts.logical s.room.2⟩
  let middle : LeanGtk.View Msg := match Side.panel s with
    | none => s.canvasView size
    | some panel => HStack (spacing := 0) do panel; s.canvasView size
  let page : LeanGtk.View Msg := match Chrome.top s, Chrome.bottom s with
    | none, none => if (Side.panel s).isNone then s.canvasView else middle
    | top, bottom => VStack (spacing := 0) do
        if let some v := top then v
        middle
        if let some v := bottom then v
  match [Edit.dialog s, Chrome.dialog s, Overlay.dialog s, Files.dialog s].filterMap id with
  | [] => page
  | dialogs => ZStack do
      page
      for d in dialogs do d

end LeanPdf.Shell.Gui
