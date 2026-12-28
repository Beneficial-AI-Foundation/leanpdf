import LeanPdf.Shell.Gui.Canvas
import LeanPdf.Shell.Gui.Overlay
import LeanPdf.Shell.Gui.Edit
import LeanPdf.Shell.Gui.Chrome
import LeanPdf.Shell.Gui.Side
import LeanPdf.Shell.Gui.Files
import LeanPdf.Shell.Gui.Shape
import LeanGtk.View.Builder
import LeanGtk.View.DragDrop
import LeanGtk.View.Environment

/-!
# How the parts of the view fit together (task 30.10b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The areas give their parts, this file
puts them together:

    Chrome.top
    Side.panel | Canvas.view, with Edit.layer and Overlay.layer over each page
    Chrome.bottom
    and over all: Edit.dialog, Chrome.dialog, Overlay.dialog, Files.dialog (the last one on top)

An area that shows nothing gives `none`. Without the window's bars (`Options.bars`) **the canvas is its only
content**, which lean-gtk's fastest path for scrolling needs. The canvas gets what the others leave (`State.room`), so a side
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

/-- A point of the window as a point of the canvas; for one beside the canvas, negative or beyond its size. -/
def State.onCanvas (s : State) (p : Point) : Point := p - s.corner

/-- A point of the canvas as a point of the window. -/
def State.onWindow (s : State) (p : Point) : Point := p + s.corner

/-- What is drawn over a page: marks below, selection and hits above. -/
def State.layers (s : State) : Canvas.Layer := fun p frame =>
  Edit.layer s p frame ++ Overlay.layer s p frame

/-- The canvas with its layers and the shapes of the pointer over it. -/
def State.canvasView (s : State) (minimum : Size := ⟨.ofPx 1, .ofPx 1⟩) : LeanGtk.View Msg :=
  -- Pages that may still move are not shown as empty paper first.
  let canvas := if s.side.opening != .done then { s.canvas with places := #[] } else s.canvas
  (Canvas.view canvas s.layers minimum s.colours).pointerAt s.shapeAt

/-- The canvas of the whole window. -/
def State.pagesView (s : State) (size : Size) : LeanGtk.View Msg :=
  let canvas := s.canvasView size
  -- Only a Mac tells of a pinch.
  if s.opts.platform == .aqua then canvas.onMagnify fun e => .canvas (.pinch e) else canvas

/-- `v` with files that can be dropped on it and on everything in it (`Options.takesDrops`). A drop names files; nothing is
read yet. -/
def State.takingFiles (s : State) (v : LeanGtk.View Msg) : LeanGtk.View Msg :=
  if s.opts.takesDrops then v.onDropFiles fun files => .files (.dropped (files.toList.map (·.nameOn s.opts.windows))) else v

/-- **The content of the window.** With its bars the window always has the same frame, a stack of depth over
a stack of rows, so that a dialog that opens gives no node another identity (`Look.fieldId` counts on it).
Files can be dropped on the pages and on the bars, but not on a dialog, which lies over them.

lean-gtk's own fields are told the mode of our colours, so that both change in the same frame. The size of the system's
texts is kept from them: our boxes have fixed sizes, and what is in them would be cut off. More contrast is not kept from them. -/
def State.view (s : State) : LeanGtk.View Msg :=
  let size : Size := ⟨s.opts.logical s.room.1, s.opts.logical s.room.2⟩
  if !s.opts.bars then s.canvasView size
  else
    let page : LeanGtk.View Msg := VStack (spacing := 0) (alignment := .leading) do
      if let some v := Chrome.top s then v
      match Side.panel s with
      | none => s.pagesView size
      | some panel => HStack (spacing := 0) do panel; s.pagesView size
      if let some v := Chrome.bottom s then v
    let window : LeanGtk.View Msg := ZStack (alignment := ⟨.leading, .top⟩) do
      s.takingFiles page
      for d in [Edit.dialog s, Chrome.dialog s, Overlay.dialog s, Files.dialog s] do
        if let some v := d then v
    (window.environment .colorScheme (if s.chrome.dark then .dark else .light)).environment .textScale 1

end LeanPdf.Shell.Gui
