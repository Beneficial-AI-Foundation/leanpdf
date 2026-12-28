import LeanPdf.Shell.Gui.Edit.Draw
import LeanPdf.Shell.Gui.Edit.Panels
import LeanPdf.Shell.Gui.Edit.Pointer
import LeanPdf.Shell.Gui.Edit.Preview

/-!
# Marks: what the tools do (tasks 30.10b, 30.12b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; the hooks of `Gui/Model.lean`. Pure. Only row
30.12 edits this file and those of `Edit/`:

* `State`: the part of the state and the messages; `Words`: what the user is told;
* `Layout`: where everything is; `Sheet`, `Draw`: the marks over the pages; `Panels`: what lies over them;
* `Change`: every change of the marks, the note editor, the text box; `Tools`: the tools and their pop-overs;
  `Pointer`: presses and drags on the pages; `Preview`: edits of marks that are in the file.

A change of the marks sends `Notice.marks`; a new preview for edited saved marks `Notice.preview`. On
`Notice.marks` this area makes its sheets anew and asks for a preview if one is needed. Saving is row 30.14.
-/

namespace LeanPdf.Shell.Gui.Edit

open LeanPdf.Shell.App

/-- A press beside the note editor closes it and keeps what was typed. One on the icon of the note that is
shown leaves it open: the click opens it again. -/
def clickAway (s : State) (e : Part) : Step Part :=
  let same := (e.note.id?.bind e.marks.find?).any fun m =>
    (pageAt s s.clicks.position).any fun p => p.page == m.page && onIcon s e m p.pt
  if same then .same e else noteStep s e (.clickAway e.noteText)

/-- The text of the note editor changed. -/
def noteTyped (s : State) (e : Part) (text : String) : Part :=
  match e.note with
  | .edit _ =>
    let prior := e.noteCaret.filter fun _ => e.noteClicks == s.clicks.serial
    { e with noteText := text, noteBefore := e.noteText, noteCaret := caretAfter prior e.noteText text
             noteClicks := s.clicks.serial }
  | _ => e

/-- After a step a mark may be dragged, or its text typed, or not any more: its sheet follows. -/
def settle (s : State) (r : Step Part) : Step Part := { r with part := turned s r.part }

/-- **What is under way becomes marks** (`Viewer.settleEdits`): a stroke is a drawing, a mark that is dragged
stays where it was, the text box and the note end as with a click elsewhere. -/
def storeOpen (s : State) (e : Part) : Step Part :=
  let r := match e.drag with
    | some (.stroke page points _) => endStroke s e page points
    | _ => .same { e with drag := none }
  andThen (andThen r (commitBox s)) fun e =>
    if e.note.isOpen then noteStep s e (.clickAway e.noteText) else .same e

/-- What a message does. -/
def act (m : Msg) (s : State) : Step Part :=
  let e := s.edit
  match m with
  | .tool t => tool s e t
  | .highlight c => highlight s { e with ui := { e.ui with picker := false } } c
  | .highlightTool => turn s e (·.toggleTool) (highlightToolText ·.tool)
  | .showAll => showAll e
  | .note position => andThen (settled s e) (addNote s · position)
  | .noteEvent ev => noteStep s e ev
  | .noteText text => if tooLong e.noteText text then .say e tooLongText else .same (noteTyped s e text)
  | .noteTap => if 2 ≤ s.clicks.count then noteStep s e .doubleClick else .same e
  | .noteScroll d =>
    let most := ((noteBox s).bind fun b => (shownNote s b).map fun (_, h) => h - (noteTextBox b).h).getD 0
    .same { e with noteTop := (max 0 (min most (e.noteTop + d))).toNat }
  | .deleteNote => match e.note with
    | .view _ => noteStep s { e with selected := none } .deleteButton
    | _ => .same e
  | .deleteMark => deleteMark s e
  | .undo => undoRedo s e true
  | .redo => undoRedo s e false
  | .picker => .same { e with ui := { e.ui with picker := !e.ui.picker } }
  | .selected => if e.ui.tool && s.overlay.sel.isSome then highlight s e none else .same e
  | .deselect => .same { e with selected := none, ui := { e.ui with picker := false } }
  | .highlightPop x y drag => highlightPop e x y drag
  | .editorPop x y drag => editorPop e x y drag
  | .boxText text => match e.box with
    | some b => if tooLong b.text text then .say e tooLongText else .same { e with box := some { b with text } }
    | none => .same e
  | .commitBox => commitBox s e
  | .storeOpen => storeOpen s e
  | .imported marks => put e marks
  | .dismiss .note => if e.note.isOpen then clickAway s e else .same e
  | .dismiss t => .same { e with ui := t.closeUi e.ui }

/-- A message of the area. -/
def update (m : Msg) (s : State) : Step Part := settle s (act m s)

/-- News: marks belong to their document; colour, tools and their settings stay. -/
def notice (n : Notice) (s : State) : Step Part :=
  let e := s.edit
  match n with
  | .opened _ | .closed =>
    let marks := (s.files.doc.map (·.facts.store.toStore)).getD {}
    let e' : Part := { marks, history := .start marks.marks, colour := e.colour, ui := { e.ui with picker := false }
                       previews := e.previews }
    { part := fresh s e' true, send := if e.preview.isSome then [.work (.document .preview none)] else [] }
  | .escaped => .same { e with selected := none, ink := none, ui := { e.ui with picker := false } }
  | .marks =>
    let e := { e with selected := e.selected.filter fun id => (e.marks.find? id).isSome }
    seekPreview s (fresh s e true)
  -- The pictures are other ones, perhaps of another zoom or rotation.
  | .delivered => .same (fresh s e false)
  -- Requests of the generation before are void; if the preview was one of them it is asked for again.
  -- Lines and icons are as thick as the scale says, so every sheet is made anew, and what a drag shows too.
  | .scaled =>
    let drag := e.drag.map fun
      | .stroke page points _ =>
        let from' := points.toList
        .stroke page points <| (from'.zip (from'.take 1 ++ from')).foldl (init := {}) fun t (b, a) => drawn s e page t a b
      | .move id start last far look =>
        .move id start last far (((e.marks.find? id).map (lookOf s { e with sheets := [] })).getD look)
      | d => d
    .same (fresh s { e with drag, sheets := [] } true)
  | .layers | .preview => seekPreview s { e with asked := none }

/-- An answer: the preview of edited saved marks. -/
def answer (w : Want) (a : Answer) (s : State) : Step Part :=
  match w with
  | .preview gen _ => takePreview s s.edit gen a
  | _ => .same s.edit

/-- A key that writes or moves in a text; the others, such as Ctrl+S, are commands also while one is typed
(as `Chrome.typingKey`). -/
def writes (k : LeanGtk.KeyEvent) : Bool :=
  match k.logical with
  | .function _ => false
  | .character c => !(k.modifiers.control || k.modifiers.meta) || ['a', 'z', 'y', 'x', 'c', 'v'].contains c.toLower
  | _ => true

/-- The caret may be anywhere after this key, or something is selected. -/
def moves (k : LeanGtk.KeyEvent) : Bool :=
  match k.logical with
  | .left | .right | .up | .down | .home | .end | .pageUp | .pageDown => true
  | .character c => (k.modifiers.control || k.modifiers.meta) && ['a', 'z', 'y'].contains c.toLower
  | _ => false

/-- A key of the note editor while it is for typing. lean-gtk's editor has done its part already. -/
def noteKeyDown (s : State) (e : Part) (k : LeanGtk.KeyEvent) : Option (Step Part) :=
  -- What the next key changes is told from the text after this one.
  let e' := { e with noteBefore := e.noteText, noteCaret := if moves k then none else e.noteCaret }
  match k.logical with
  | .escape => some (noteStep s e' (.escape e.noteText))
  | .enter =>
    if k.modifiers.control || k.modifiers.meta then some (noteStep s e' .newline)
    else if k.modifiers.shift || k.modifiers.alt then some (.same e')
    else
      let text := entered e.noteBefore e.noteText
      some (noteStep s { e' with noteText := text, noteBefore := text } (.enter text))
  | _ => if writes k then some (.same e') else none

/-- What a key does. -/
def keyDown (k : LeanGtk.KeyEvent) (s : State) : Option (Step Part) :=
  let e := s.edit
  if e.box.isSome then
    if k.logical == .escape then some (commitBox s e) else if writes k then some (.same e) else none
  else match e.note, k.logical with
    | .edit _, _ => noteKeyDown s e k
    | .view _, .escape => some (noteStep s e (.escape e.noteText))
    | .view _, .delete | .view _, .backspace => some (update .deleteNote s)
    | _, .backspace => if e.selected.isSome && !k.modifiers.alt then some (deleteMark s e) else none
    | _, _ => none

/-- The keys of the note editor and of the text box; Backspace deletes the selected mark. -/
def key (k : LeanGtk.KeyEvent) (_ : Option LeanGtk.UserActivation) (s : State) : Option (Step Part) :=
  (keyDown k s).map (settle s)

/-- The pointer over the pages: asked before the overlay. -/
def pointer (p : Pointer) (_ : Option LeanGtk.UserActivation) (s : State) : Option (Step Part) :=
  (pointed p s).map (settle s)

/-- The transients that are open. -/
def opened (e : Part) : List Toolbar.Transient :=
  (if e.note.isOpen then [.note] else []) ++ (if e.ui.picker then [.picker] else []) ++
    (if e.ui.popover then [.hlPop] else []) ++ (if e.ui.edPop then [.edPop] else [])

/-- What the area listens to. -/
def subscriptions (_ : State) : List (LeanGtk.Sub Gui.Msg) := []

/-- What is drawn over a page: the marks that the page's picture does not have. -/
def layer (s : State) (page : Nat) (frame : LeanGtk.IRect) : List LeanGtk.DisplayList := paint s page frame

/-- The note editor, the bubble and the pop-overs, over the whole window. -/
def dialog (s : State) : Option (LeanGtk.View Gui.Msg) := panels s

end LeanPdf.Shell.Gui.Edit
