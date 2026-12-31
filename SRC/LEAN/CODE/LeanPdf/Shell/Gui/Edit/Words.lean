import LeanPdf.Shell.Gui.Edit.State

/-!
# Marks: what the user is told (task 30.12b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The sentences of the Tk viewer
(`App/Viewer.lean`, which needs Tk, so they are written again here).
-/

namespace LeanPdf.Shell.Gui.Edit

open LeanPdf.Shell.App

/-- What a mark is called (`Viewer.markName`). -/
def markName (m : Marks.Mark) : String :=
  match m.kind with
  | .note .. => "note"
  | .highlight _ => s!"{m.color.name} highlight"
  | .freeText .. => "text box"
  | .ink .. => "drawing"

/-- What the user is told when a mark was selected. -/
def selectedText (m : Marks.Mark) : String :=
  match m.kind with
  | .freeText .. => "text box selected (drag to move it; Delete removes it; double-click edits it)"
  | .ink .. => "drawing selected (drag to move it; Delete removes it)"
  | .note .. => "note selected (drag the icon to move it; a click opens it, Delete removes it)"
  | .highlight _ =>
    s!"{markName m} selected (Delete removes it; a colour in the Highlight menu recolours it)"

/-- How a note is edited. -/
def noteHelp : String := "Return saves, Ctrl+Return starts a new line, Escape cancels"

/-- What the user is told after a step of the note editor from mode `m` to `m'` (`Viewer.noteStepStatus`);
`none`: what the effects said stays. -/
def noteStepText (m m' : Note.Mode) (e : Note.Event) (fx : List Note.Effect) : Option String :=
  let deleted := fx.any fun | .delete _ => true | _ => false
  let saved := fx.any fun | .save .. => true | _ => false
  let opened := fx.any fun | .openWindow .. => true | _ => false
  let reloaded := fx.any fun | .reload _ => true | _ => false
  let isEdit : Note.Mode → Bool := fun | .edit _ => true | _ => false
  let cancel := match e with
    | .escape _ | .cancelButton _ | .closeButton _ => true
    | _ => false
  if deleted then
    some (if e == .deleteButton then "note deleted" else if cancel then "note discarded" else "empty note removed")
  else if saved then none
  else if isEdit m' && !(isEdit m && m.id? == m'.id?) then some s!"editing the note: {noteHelp}"
  else if opened then some "note: double-click the text (or Edit) to change it"
  else if reloaded && isEdit m && !isEdit m' then some "note edits discarded"
  else match e with
    | .enter _ | .saveButton _ => if isEdit m then some "note unchanged" else none
    | _ => none

/-- What the user is told after note `m` of the marks `s` was moved (`Viewer.noteMoveStatus`). -/
def noteMovedText (s : Marks.Store) (m moved : Marks.Mark) : String :=
  match moved.kind with
  | .note _ (.quads _ none) => "the note's icon is back at its place"
  | .note _ (.quads _ (some _)) =>
    if s.isComment m then
      s!"comment moved (it stays the comment of its {m.color.name} highlight; the dashed line leads to it)"
    else "note moved (it stays anchored to its text; the dashed line leads to it)"
  | _ => "note moved"

/-- What the user is told when the Highlight tool is turned on or off. -/
def highlightToolText (on : Bool) : String :=
  if on then "Highlight tool on: choose the highlight colour, then select text (it is highlighted at once; \
    Escape closes the pop-over, the button ends the tool)"
  else "Highlight tool off"

/-- What the user is told when Add text or Draw is turned on or off. -/
def editorText : Bubble.Editor → String
  | .text => "Add text: click on the page to place a text box (font colour and size in the pop-over; Escape \
      closes it, the button ends the mode)"
  | .draw => "Draw: drag on the page to draw (colour, thickness and opacity in the pop-over apply to the next \
      strokes; strokes on one page with the same settings form one drawing until Escape or the end of the mode)"
  | .none => "Add text / Draw off"

/-- What the user is told when Select text is chosen. -/
def selectToolText : String :=
  "Select text: drag over the text to select it; click a link to follow it, a mark to select it"

/-- Why the change of a saved mark is not on the screen; saving would say the same. -/
def previewRefusal (why : String) : String := s!"cannot show the change of a saved mark: {why}"

end LeanPdf.Shell.Gui.Edit
