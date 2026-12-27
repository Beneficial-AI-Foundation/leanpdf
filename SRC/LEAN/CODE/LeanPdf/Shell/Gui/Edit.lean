import LeanPdf.Shell.Gui.Model

/-!
# Marks: what the tools do (tasks 30.10b, 30.12)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; the hooks of `Gui/Model.lean`. Pure. Only row
30.12 edits this file, and with it `Edit/State.lean`. So far the area only says what is not built.

A change of the marks sends `Notice.marks`; a new preview for edited saved marks `Notice.preview`.
-/

namespace LeanPdf.Shell.Gui.Edit

open LeanPdf.Shell.App

/-- What a message asks for, in words. -/
def Msg.what : Msg → String
  | .tool t => s!"the tool \"{t.tip}\""
  | .highlight _ | .highlightTool | .highlightPop .. => "highlighting"
  | .showAll => "showing and hiding highlights"
  | .note _ | .noteEvent _ | .noteText _ | .deleteNote => "notes"
  | .deleteMark => "deleting a mark"
  | .undo => "undo"
  | .redo => "redo"
  | .editorPop .. | .boxText _ | .commitBox => "adding text and drawing"
  | .dismiss _ => "closing a pop-over"

/-- A message of the area. -/
def update (m : Msg) (s : State) : Step Part :=
  let e := s.edit
  match m with
  | .dismiss .note => .same { e with note := .closed, noteText := "" }
  | .dismiss t => .same { e with ui := t.closeUi e.ui }
  | m => .notBuilt e m.what "30.12"

/-- News: marks belong to their document; colour, tools and their settings stay. Reading the saved marks
of a new document (`DocFacts.store`) belongs to row 30.12. -/
def notice (n : Notice) (s : State) : Step Part :=
  match n with
  | .opened _ | .closed => .same { colour := s.edit.colour, ui := s.edit.ui }
  | .escaped =>
    .same { s.edit with selected := none, ink := none, ui := { s.edit.ui with picker := false } }
  | .layers | .preview | .marks | .delivered => .same s.edit

/-- An answer: the preview of edited saved marks. -/
def answer (_ : Want) (_ : Answer) (s : State) : Step Part :=
  .notBuilt s.edit "showing edited saved marks" "30.12"

/-- The keys of the note editor and of the text box. -/
def key (_ : LeanGtk.KeyEvent) (_ : Option LeanGtk.UserActivation) (_ : State) : Option (Step Part) := none

/-- The pointer over the pages: asked before the overlay. -/
def pointer (_ : Pointer) (_ : Option LeanGtk.UserActivation) (_ : State) : Option (Step Part) := none

/-- The transients that are open. -/
def opened (e : Part) : List Toolbar.Transient :=
  (if e.note == .closed then [] else [.note]) ++ (if e.ui.picker then [.picker] else []) ++
    (if e.ui.popover then [.hlPop] else []) ++ (if e.ui.edPop then [.edPop] else [])

/-- What the area listens to. -/
def subscriptions (_ : State) : List (LeanGtk.Sub Gui.Msg) := []

/-- What is drawn over a page: marks that are not saved, the bubble. -/
def layer (_ : State) (_page : Nat) (_frame : LeanGtk.IRect) : List LeanGtk.DisplayList := []

/-- The note editor and the pop-overs, over the whole window. -/
def dialog (_ : State) : Option (LeanGtk.View Gui.Msg) := none

end LeanPdf.Shell.Gui.Edit
