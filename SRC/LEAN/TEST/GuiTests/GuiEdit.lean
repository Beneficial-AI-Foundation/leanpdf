import GuiTests.GuiChrome
import GuiTests.GuiOverlay
import LeanGtk.Dev.Preview

/-!
# The marks in the lean-gtk viewer (task 30.12b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure checks, run by the elaborator, and small
theorems, for the paths of the program: messages, keys and the pointer go through `Gui.update`. What the marks
and the note editor mean is checked and proved in `App/Marks.lean` and `App/Note.lean`. Seven pages as in
`GuiTests/GuiOverlay.lean`, with the bars of the window.
-/

namespace GuiTests.GuiEdit

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.Gui LeanPdf.Shell.App
open GuiTests.Dispatch GuiTests.GuiOverlay

/-! ## Helpers -/

/-- A window with bars and a document with these saved marks. -/
def with' (saved : List Marks.Mark := []) (fonts : Option (LeanGtk.LayoutFonts .default) := none) : State :=
  let store : Marks.Store := { marks := saved.toArray, nextId := saved.length, saved := saved.map (·.id), base := saved }
  answered (s := after (State.initial { fonts } first)
    [replies [(factsSerial, said (.docFacts { facts 7 with store := .ofStore store }))]]) (n := 9)

/-- No marks. -/
def none' : State := with'

/-- A drag over text; the worker's answers with the text of the pages come after it. -/
def select (s : State) (a b : LeanGtk.Point) : State := answered (s := drag s a b) (n := 9)

/-- The words "page 1 begins" are selected. -/
def selection : State := select none' (at' none' 0 72 705) (at' none' 0 148 705)

/-- They are highlighted. -/
def lit : State := after selection [press (.character 'h')]

/-- The marks. -/
def marksOf (s : State) : List Marks.Mark := s.edit.marks.marks.toList

/-- Clicks at a point of page 1. -/
def clickAt (s : State) (x y : Int) (n : Nat := 1) : State := clicks s n (at' s 0 x y)

/-- What lean-gtk's editor sends when a text is typed, then the key. -/
def typed (s : State) (text : String) (k : LeanGtk.LogicalKey := .character 'x') (m : LeanGtk.Modifiers := {}) : State :=
  after s [.edit (.noteText text), press k m]

/-- The middle of the icon of a mark, page units. -/
def iconOf (s : State) (id : Nat) : Int × Int :=
  match (Edit.iconsOn s s.edit 0).get? id with
  | some b => (((b.llx + b.urx) / 2).floor, ((b.lly + b.ury) / 2).floor)
  | none => (0, 0)

/-! ## Highlights -/

-- `h` highlights the selection, which is gone then; the highlight is selected and not saved.
#guard selection.overlay.sel.isSome && lit.overlay.sel.isNone && (marksOf lit).length == 1 &&
  lit.edit.selected == some 0 && lit.edit.marks.dirty && !none'.edit.marks.dirty
#guard (Chrome.title lit).startsWith "* " && !(Chrome.title none').startsWith "* "
-- The bubble: after a selection, on the selected highlight, and none while a button is held.
#guard (Edit.bubbleAt selection).map (·.1) == some .float && (Edit.bubbleAt lit).map (·.1) == some .edit &&
  (Edit.bubbleAt none').isNone &&
  (Edit.bubbleAt (after lit (down lit (at' lit 0 300 400)))).isNone
-- A colour recolours the selected highlight; without one it is the colour of the next.
#guard (marksOf (after lit [.edit (.highlight (some .blue))])).map (·.color) == [.blue]
#guard
  let s := after none' [.edit (.highlight (some .pink))]
  s.edit.colour == .pink && (marksOf s).isEmpty
-- A click on the text selects the highlight, one beside it nothing.
#guard
  let s := clickAt lit 300 400
  s.edit.selected == none && (clickAt s 80 705).edit.selected == some 0
-- The Highlight tool highlights a selection as soon as it is made.
#guard
  let s := after none' [.edit (.tool .highlight)]
  let t := select s (at' s 0 72 705) (at' s 0 148 705)
  s.edit.ui.tool && s.edit.ui.popover && (marksOf t).length == 1 && t.overlay.sel.isNone
-- "Show all" off: the highlight is not selected any more and cannot be hit.
#guard
  let s := after lit [.edit .showAll]
  s.edit.selected == none && (clickAt s 80 705).edit.selected == none &&
    (clickAt (after s [.edit .showAll]) 80 705).edit.selected == some 0
-- The selection over two pages gives a highlight on each, in one step.
#guard
  let small := after none' ((List.range 5).map fun _ => press (.character '-'))
  let s := select small (at' small 0 72 705) (at' small 1 148 705)
  let t := after s [press (.character 'h')]
  (marksOf t).map (·.page) == [0, 1] && (marksOf (after t [.edit .undo])).isEmpty

/-! ## Notes -/

/-- A new note on the selection. -/
def noted : State := after selection [.edit (.note none)]

#guard noted.edit.note == .edit 0 && noted.opened == [.note] && noted.edit.selected == some 0
-- Return saves without the new line that lean-gtk's editor has made; the note is shown then.
#guard
  let s := typed (typed noted "ab") "ab\n" .enter
  s.edit.note == .view 0 && (marksOf s).map (·.text) == ["ab"] && s.edit.noteText == "ab"
#guard
  let s := typed (typed noted "ab") "a\nb" .enter
  (marksOf s).map (·.text) == ["ab"]
-- Shift and Return, and Control and Return, make a new line.
#guard (typed (typed noted "ab") "ab\n" .enter { shift := true }).edit.noteText == "ab\n"
#guard
  let s := after (typed noted "ab") [press .enter { control := true }]
  s.edit.note == .edit 0 && s.edit.noteText == "ab\n" &&
    (marksOf (typed (typed s "ab\nc") "ab\nc\n" .enter)).map (·.text) == ["ab\nc"]
-- After an arrow key the program does not know the caret, and says what to do.
#guard
  let s := after (typed noted "ab") [press .left, press .enter { control := true }]
  s.edit.noteText == "ab" && s.chrome.status.startsWith "press Shift+Return"
-- Escape discards a new note; a click elsewhere keeps what was typed, and nothing of an empty one.
#guard
  let s := typed noted "draft"
  (marksOf (after s [press .escape])).isEmpty && (marksOf (clickAt s 300 400)).map (·.text) == ["draft"] &&
    (clickAt s 300 400).edit.note == .closed && (marksOf (clickAt noted 300 400)).isEmpty
/-- A note with a text, not open. -/
def written : State := clickAt (typed noted "text") 300 400

-- Its icon opens it read-only, a double click for typing; Escape goes back, then closes.
#guard
  let (x, y) := iconOf written 0
  let s := clickAt written x y
  let t := clickAt written x y 2
  s.edit.note == .view 0 && t.edit.note == .edit 0 && (after t [press .escape]).edit.note == .view 0 &&
    (after s [press .escape]).edit.note == .closed && 
    -- A click later, not a double click.
    (clickAt (after s [.pauseOver s.clicks.serial]) x y).edit.note == .view 0
-- Delete removes the note that is shown, but writes while it is edited.
#guard
  let (x, y) := iconOf written 0
  (marksOf (after (clickAt written x y) [press .delete])).isEmpty &&
    (marksOf (after (clickAt written x y 2) [press .delete])).length == 1
-- The wheel scrolls a long note that is shown, no further than its end; it opens at its begin.
#guard
  let long := "\n".intercalate ((List.range 30).map toString)
  let s := typed (typed noted long) (long ++ "\n") .enter
  let up := after s [.edit (.noteScroll (-50))]
  s.edit.note == .view 0 && s.edit.noteTop == 0 && up.edit.noteTop == 0
-- Dragging the icon moves it and does not open the note.
#guard
  let (x, y) := iconOf written 0
  let s := drag written (at' written 0 x y) (at' written 0 (x + 60) (y - 80))
  s.edit.note == .closed && (marksOf s).any (·.iconMoved) && s.edit.drag.isNone &&
    (marksOf (after s [.edit .undo])).all (!·.iconMoved)
-- A comment on a highlight has its colour, goes with it, and is opened by the second command.
#guard
  let s := after (after lit [.edit (.highlight (some .green))]) [.edit (.note none)]
  let t := clickAt (typed s "c") 300 400
  let u := after (clickAt t 74 705) [.edit (.note none)]
  (marksOf s).map (·.color) == [.green, .green] && (marksOf u).length == 2 && u.edit.note == .view 1 &&
    (marksOf (after (clickAt t 74 705) [.edit .deleteMark])).isEmpty

#guard Edit.entered "ab" "ab\n" == "ab" && Edit.entered "ab" "\nab" == "ab" && Edit.entered "a\nb" "a\n\nb" == "a\nb" &&
  Edit.entered "abc" "a\n" == "abc" && Edit.entered "ab" "ab" == "ab" && Edit.entered "ab" "abc" == "abc"
-- A text grows to the limit and not beyond it; a longer one from a file can change and shrink.
#guard
  let w (n : Nat) := String.ofList (List.replicate n 'w')
  !Edit.tooLong "" (w 20000) && Edit.tooLong (w 20000) (w 20001) && !Edit.tooLong (w 30000) (w 30000) &&
    !Edit.tooLong (w 30000) (w 29999)
#guard Edit.caretAfter none "ab" "axb" == some 2 && Edit.caretAfter none "ab" "abb" == none &&
  Edit.caretAfter (some 1) "ab" "abb" == some 2 && Edit.caretAfter (some 2) "bb" "b" == some 1

/-! ## Added texts and drawings -/

/-- The Add text tool, a click and a text. -/
def writing : State := after (clickAt (after none' [.edit (.tool .text)]) 300 400) [.edit (.boxText "Hello")]

#guard writing.edit.box.any (·.id.isNone) && (marksOf writing).isEmpty
#guard
  let s := after writing [press .escape]
  (marksOf s).map (·.text) == ["Hello"] && s.edit.selected == some 0 && (Edit.bubbleAt s).map (·.1) == some .editor
-- A click elsewhere finishes the text and does nothing else; without a text nothing is left.
#guard
  let s := clickAt writing 100 500
  s.edit.box.isNone && (marksOf s).length == 1 && (marksOf (after writing [.edit (.boxText " "), press .escape])).isEmpty
-- A double click edits it, a drag moves it; its sheet does not draw it meanwhile, and draws it again after.
#guard
  let s := after writing [press .escape]
  let t := clickAt s 305 392 2
  let shown (s : State) := (s.edit.sheets.map (·.aside)) == [none]
  t.edit.box.any (·.id == some 0) && !shown t && shown (after t [press .escape]) &&
    (marksOf (after t [.edit (.boxText "Bye"), press .escape])).map (·.text) == ["Bye"]
#guard
  let s := after writing [press .escape]
  let t := drag s (at' s 0 305 392) (at' s 0 355 342)
  (marksOf t).length == 1 && !Marks.sameMarks s.edit.marks.marks t.edit.marks.marks &&
    Marks.sameMarks s.edit.marks.marks (after t [.edit .undo]).edit.marks.marks
-- The size of the selected text follows the slider: one step of the history for the whole drag.
#guard
  let s := after writing [press .escape]
  let past := s.edit.history.past.length
  let t := after s [.edit (.editorPop 50 108 false), .edit (.editorPop 60 108 true), .edit (.editorPop 90 108 true)]
  t.edit.ui.ftSize != 10 && t.edit.history.past.length == past + 1
-- Strokes with the same pen on a page are one drawing until Escape.
#guard
  let s := after none' [.edit (.tool .draw)]
  let stroke (s : State) (y : Int) := drag s (at' s 0 100 y) (at' s 0 200 y)
  let two := stroke (stroke s 500) 450
  (marksOf two).length == 1 && two.overlay.sel.isNone && two.edit.drag.isNone &&
    [LeanGtk.LogicalKey.delete, .backspace].all (fun k => (marksOf (after two [press k])).isEmpty) &&
    (marksOf (stroke (after two [press .escape, press .escape]) 400)).length == 2

/-! ## Select, delete, undo, redo -/

#guard (marksOf (after lit [press .delete])).isEmpty && (marksOf (after lit [press .backspace])).isEmpty
#guard (after none' [.edit .deleteMark]).chrome.status == "no mark selected (click a highlight or note)"
#guard (after none' [.edit .undo]).chrome.status == "nothing to undo"

/-- **Redo after Undo gives the marks before**, for the messages of this program: undoing the last step
and redoing it. -/
theorem redo_undo_marks (h : Marks.History) (m m' m'' : Marks.Store) (h' h'' : Marks.History)
    (u : h.undo m = some (h', m')) (r : h'.redo m' = some (h'', m'')) : m''.marks = m.marks := by
  cases h with | mk past future last merging =>
  cases past with
  | nil => simp [Marks.History.undo] at u
  | cons b rest =>
    simp only [Marks.History.undo, Option.some.injEq, Prod.mk.injEq] at u
    obtain ⟨rfl, rfl⟩ := u
    simp only [Marks.History.redo, Option.some.injEq, Prod.mk.injEq] at r
    obtain ⟨_, rfl⟩ := r
    rfl

/-- The same on the way of the keys, after each kind of change. -/
def undoneAndRedone (s : State) : Bool :=
  let t := after s [press (.character 'z') { control := true }]
  let u := after t [press (.character 'z') { control := true, shift := true }]
  !Marks.sameMarks s.edit.marks.marks t.edit.marks.marks && Marks.sameMarks s.edit.marks.marks u.edit.marks.marks

#guard [lit, after lit [.edit (.highlight (some .red))], after lit [press .delete], written, after writing [press .escape]].all
  undoneAndRedone

/-! ## Marks of the file, and the preview -/

/-- A highlight and a text that are in the file. -/
def saved : State := with' [⟨0, 0, .blue, .highlight [⟨72, 700, 200, 712⟩]⟩, ⟨1, 0, .yellow, .freeText "in the file" ⟨300, 400⟩ 12 (0, 0, 0)⟩]

/-- The numbers of the previews that are asked for. -/
def previewsAsked (s : State) : List Nat := s.work.pending.filterMap fun p => match p.want with
  | .preview .. => some p.serial
  | _ => none

/-- The answer to them. -/
def shown (s : State) (update : ByteArray := "update".toUTF8) : State :=
  after s ((previewsAsked s).map fun n => replies [(n, said (.preview (some update)))])

#guard (marksOf saved).length == 2 && !saved.edit.marks.dirty && previewsAsked saved == [] &&
  (clickAt saved 80 705).edit.selected == some 0
-- An edit of a saved mark asks for a preview; a new mark needs none.
#guard (previewsAsked (after (clickAt saved 80 705) [press .delete])).length == 1 &&
  (previewsAsked (after selection [press (.character 'h')])).isEmpty
-- With the preview the pages are drawn anew from it; when the edit is undone, from the document.
#guard
  let s := shown (after (clickAt saved 80 705) [press .delete])
  let t := after s [.edit .undo]
  s.edit.preview.isSome && s.gen == saved.gen + 1 && previewsAsked s == [] && t.edit.preview.isNone &&
    t.gen == saved.gen + 2 && !t.edit.marks.dirty
-- Another edit before the answer: the first request is dropped, and its answer changes nothing.
#guard
  let s := after (clickAt saved 80 705) [press .delete]
  let t := clickAt s 305 392
  let u := after t [press .delete]
  match previewsAsked s, previewsAsked u with
  | [a], [b] => a != b && (after u [replies [(a, said (.preview (some .empty)))]]).edit.preview.isNone
  | _, _ => false
-- A refusal is said, and the pages stay.
#guard
  let s := after (clickAt saved 80 705) [press .delete]
  let t := after s ((previewsAsked s).map fun n => replies [(n, said (.error .pageFailed "too large"))])
  t.edit.preview.isNone && t.gen == s.gen && t.chrome.status == "cannot show the change of a saved mark: too large"

/-- **An answer for another document changes nothing**: a preview of another generation leaves the marks'
part of the state as it was and sends nothing. -/
theorem old_preview_dropped (s : State) (gen : Nat) (r : Worker.Protocol.Request) (a : Answer) (h : gen ≠ s.gen) :
    Edit.answer (.preview gen r) a s = .same s.edit := by
  simp only [Edit.answer, Edit.takePreview]
  split
  · simp [h]
  · rfl

/-- And so does one for a document that is closed. -/
theorem closed_preview_dropped (s : State) (gen : Nat) (r : Worker.Protocol.Request) (a : Answer)
    (h : s.files.doc = none) : Edit.answer (.preview gen r) a s = .same s.edit := by
  simp [Edit.answer, Edit.takePreview, h]

-- Another document: no mark, no history, no editor of the one before stays; the tools do.
#guard
  let s := after noted [.edit (.highlight (some .red)), .notice (.opened false)]
  (marksOf s).isEmpty && s.edit.note == .closed && s.edit.history.past.isEmpty && s.edit.colour == .red

/-! ## The panels -/

-- A press on the note editor or a pop-over is none on the pages.
#guard
  match Edit.noteBox noted with
  | some b => Chrome.placeAt noted ⟨.ofPx (b.x + 5), .ofPx (b.y + 5)⟩ == .note
  | none => false
#guard
  let s := after none' [.edit (.tool .draw)]
  match Edit.editorPopBox s with
  | some b => Chrome.placeAt s ⟨.ofPx (b.x + 5), .ofPx (b.y + 5)⟩ == .editorPop
  | none => false
-- The context menu adds a note where it was opened.
#guard
  let p := none'.onWindow (at' none' 0 300 400)
  let s := after none' [button (.down 3) p, button (.up 3) p]
  let add := (Chrome.rows s .context).find? (·.title == Menu.Cmd.addNote.label)
  match (add.map (·.send)).getD [] with
  | [m] => (marksOf (after s [m])).any fun m => match m.kind with
    | .note _ (.point q) => (q.x - 300).abs ≤ 2 && (q.y - 400).abs ≤ 2
    | _ => false
  | _ => false

/-- The check of `Cmd.focus`: with the fonts, the note editor and the text box are in the window by the identities
that the program gives lean-gtk, and no two siblings have the same key. -/
def focusFinds : IO Unit := do
  let s := with' (fonts := some (← LeanGtk.Preview.loadFonts))
  let note := after s [.edit (.note none)]
  let box := clickAt (after s [.edit (.tool .text)]) 300 400
  for (what, s, id) in [("note", note, Edit.noteFieldId 0), ("text box", box, Edit.boxFieldId)] do
    match LeanGtk.Snapshot.keyed .default none s.view with
    | .error _ => throw (.userError s!"{what}: no view")
    | .ok tree =>
      unless (GuiChrome.idsOf tree).contains id do throw (.userError s!"{what}: not at its path")
      unless (LeanGtk.Keyed.diagnostics tree).isEmpty do throw (.userError s!"{what}: keys")

#eval focusFinds

end GuiTests.GuiEdit
