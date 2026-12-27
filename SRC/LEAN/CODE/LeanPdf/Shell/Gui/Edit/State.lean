import LeanPdf.Shell.Gui.Base
import LeanPdf.Shell.App.Note
import LeanPdf.Shell.App.Bubble

/-!
# Marks: their part of the state and their messages (tasks 30.10b, 30.12)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure data; `Gui/Edit.lean` has the hooks. Only
row 30.12 edits this file. The marks, their history, the note editor's modes and the state of the tools
are those of `App/Marks.lean`, `App/Note.lean` and `App/Bubble.lean`.
-/

namespace LeanPdf.Shell.Gui.Edit

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- The messages of the marks. -/
inductive Msg where
  /-- A button of the tool bar. -/
  | tool (t : Toolbar.Tool)
  /-- Highlight the selection, or recolour the selected highlight; `none`: in the current colour. -/
  | highlight (c : Option Marks.Color)
  /-- Turn the Highlight tool on or off. -/
  | highlightTool
  /-- Show or hide all highlights. -/
  | showAll
  /-- Add a note to the selection, or at a point (logical pixels of the window). -/
  | note (position : Option LeanGtk.Point)
  /-- An event of the note editor. -/
  | noteEvent (e : Note.Event)
  /-- The text of the note editor changed. -/
  | noteText (text : String)
  /-- Delete the note that is shown (not while it is edited). -/
  | deleteNote
  /-- Delete the selected mark. -/
  | deleteMark
  /-- Undo the last edit. -/
  | undo
  /-- Redo the last undone edit. -/
  | redo
  /-- A press on the pop-over of the Highlight tool, in its own pixels; `drag`: the pointer moved. -/
  | highlightPop (x y : Int) (drag : Bool)
  /-- The same for the pop-over of Add text and Draw. -/
  | editorPop (x y : Int) (drag : Bool)
  /-- The text of the text box changed. -/
  | boxText (text : String)
  /-- Put the text box into the marks. -/
  | commitBox
  /-- Close a transient of this area. -/
  | dismiss (t : Toolbar.Transient)

/-- The open box of the Add text tool. -/
structure TextBox where
  /-- The mark it edits; `none`: a new one. -/
  id : Option Nat
  /-- Its upper left corner. -/
  corner : PagePoint
  /-- Font size. -/
  size : Nat
  /-- Colour of the text. -/
  rgb : Marks.Rgb
  /-- What is typed so far. -/
  text : String

/-- What a drag that began on the pages or on a pop-over does. -/
inductive Drag where
  /-- It draws a stroke. -/
  | stroke (page : Nat) (points : Array Raster.Geom.Pt)
  /-- It moves a mark: the point of the press and the last point. -/
  | move (id : Nat) (start last : Raster.Geom.Pt)
  /-- It moves the thickness slider of the Highlight tool. -/
  | thickness
  /-- It moves a slider of the Add text or Draw pop-over. -/
  | slider (row : Nat)
  /-- The press hit the bubble or its colour picker: nothing follows from the drag. -/
  | bubble

/-- The pages as they look with the edits of the saved marks: the bytes to render them from. -/
structure Preview where
  /-- Its number in the preview's session. -/
  serial : Nat
  /-- The document's bytes and the update. -/
  bytes : ByteArray

/-- **The part of the state that belongs to the marks.** -/
structure Part where
  /-- The marks of the open document. -/
  marks : Marks.Store := {}
  /-- What Undo and Redo go to. -/
  history : Marks.History := {}
  /-- The selected mark. -/
  selected : Option Nat := none
  /-- The current colour for highlights. -/
  colour : Marks.Color := .yellow
  /-- Tools, pop-overs, colour picker, their settings, "Show all". -/
  ui : Bubble.Ui := {}
  /-- The bubble on screen and where. -/
  bubble : Option (Bubble.Kind × Bubble.Rect) := none
  /-- The bubble's colour picker on screen. -/
  picker : Option Bubble.Rect := none
  /-- The note editor. -/
  note : Note.Mode := .closed
  /-- The text in the note editor. -/
  noteText : String := ""
  /-- The last press was on the icon of the note that is shown: it does not close the editor. -/
  keepNote : Bool := false
  /-- The open text box. -/
  box : Option TextBox := none
  /-- The drawing that further strokes join. -/
  ink : Option Nat := none
  /-- What the drag under way does. -/
  drag : Option Drag := none
  /-- The preview of edited saved marks. -/
  preview : Option Preview := none
  /-- The number of the last preview that was asked for. -/
  previews : Nat := 0

end LeanPdf.Shell.Gui.Edit
