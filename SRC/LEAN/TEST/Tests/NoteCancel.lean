import LeanPdf.Shell.App.Save
import LeanPdf.Shell.App.Xfdf
import LeanPdf.Shell.App.Note

/-!
# Cancelling a new note must not leak its draft on a later save (issue #9)

Phase 24, D24. Exercise the same store, undo history and serializers as the viewer.
An unrelated edit forces an actual incremental PDF update even after cancellation.

Since the merge of Phase 16 (2026-12-21) both viewers close the note editor through its mode
machine (`Shell.App.Note.step`), so `exerciseMachine` repeats the check on that path: a new
note with a typed draft closed by Escape, Cancel or the window's close button (D24 Cancel)
leaves no trace in the PDF or the XFDF; a click-away or opening another note (D24 Away)
keeps the draft; the note with a stored text keeps it on a Cancel-kind close.
-/

namespace LeanPdf.Tests.NoteCancel

open LeanPdf.Core LeanPdf.Shell.App
open LeanPdf.Shell.App.Marks (Store History CloseKind)

private def draft := "discard this draft"

/-- Apply the editor's close decision as the viewer does. -/
private def closeNote (s : Store) (id : Nat) (kind : CloseKind) : Store :=
  match s.onUnsavedClose id kind draft with
  | .keep => s
  | .delete => s.removeWithComment id
  | .save text => s.setText id text

/-- Read the PDF and XFDF back independently. Check the complete annotation lists. -/
private def roundTrip (doc : Doc.Doc) (store : Store) (expected : List String) :
    Except String Unit := do
  let date := "D:20261218120000Z"
  let (pdf, _, n) ← Save.build {} doc store date ByteArray.empty
  unless n > 0 && pdf.size > doc.file.bytes.size do throw "missing incremental update"
  let .ok reopened := Api.openBytes pdf { allowRepair := false } | throw "PDF reopen failed"
  let marks := Save.readMarks reopened.doc {}
  unless marks.map (·.text) == expected do throw s!"PDF notes: {marks.map (·.text)}"
  let xml := Xfdf.toXfdf store (Save.pageBox doc) date
  let .ok report := Xfdf.readXfdf {} xml.toUTF8 (some doc.pages.size) | throw "XFDF read failed"
  let (imported, _, duplicates) := Xfdf.importItems {} report.items
  let texts := imported.marks.toList.map (·.text)
  unless report.skippedCount == 0 && duplicates == 0 && texts == expected do
    throw s!"XFDF notes: {texts}"

/-- The note added before the draft must survive cancellation and both history steps. -/
private def exercise (doc : Doc.Doc) (kind : CloseKind) : Except String Unit := do
  let initial := Store.load (Save.readMarks doc {})
  let (prior, oldId) := initial.addNote 0 .yellow "keep me" (.point ⟨100, 100⟩)
  unless Marks.sameMarks (closeNote prior oldId kind).marks prior.marks do throw "stored text changed"
  let (editing, id) := prior.addNote 0 .yellow "" (.point ⟨300, 400⟩)
  let closed := closeNote editing id kind
  let expected := if kind == .cancel then ["keep me"] else ["keep me", draft]
  unless closed.dirty do throw "prior unsaved edit lost"
  roundTrip doc closed expected
  let history := ((History.start prior.marks).record editing.marks).record closed.marks
  let some (h, undone) := history.undo closed | throw "missing undo"
  unless Marks.sameMarks undone.marks editing.marks do throw "undo changed the empty note"
  let some (_, redone) := h.redo undone | throw "missing redo"
  unless Marks.sameMarks redone.marks closed.marks do throw "redo changed the closed notes"
  roundTrip doc redone expected

/-- The close events of the editor's mode machine (Phase 16), with their D24 kind. -/
private def machineCloses (other : Nat) : List (String × Note.Event × CloseKind) :=
  [("escape", .escape draft, .cancel), ("cancel button", .cancelButton draft, .cancel),
   ("close button", .closeButton draft, .cancel), ("click-away", .clickAway draft, .away),
   ("open another note", .openNote other draft, .away)]

/-- **Issue #9 through the mode machine**: the new note is opened (it opens in edit, its
stored text is empty), the draft is in the widget, and the editor gets event `e`; its store
effects are applied as the viewers apply them (`Note.run`). -/
private def exerciseMachine (doc : Doc.Doc) (name : String) (e : Note.Event) (kind : CloseKind) :
    Except String Unit := do
  let initial := Store.load (Save.readMarks doc {})
  let (prior, oldId) := initial.addNote 0 .yellow "keep me" (.point ⟨100, 100⟩)
  -- A note with a stored text keeps it on a Cancel-kind close (opened in view, then edit).
  if kind == .cancel then
    let (_, m0, _) := Note.run prior .closed (.openNote oldId "")
    let (_, m1, _) := Note.run prior m0 .editButton
    let (kept, _, _) := Note.run prior m1 (match e with
      | .escape _ => .escape draft | .cancelButton _ => .cancelButton draft
      | _ => .closeButton draft)
    unless Marks.sameMarks kept.marks prior.marks do throw s!"{name}: stored text changed"
  let (editing, id) := prior.addNote 0 .yellow "" (.point ⟨300, 400⟩)
  let (s0, mode, _) := Note.run editing .closed (.openNote id "")
  unless mode == .edit id do throw s!"{name}: a new note must open in edit"
  let (closed, _, fx) := Note.run s0 mode e
  if kind == .cancel && fx.any (fun | .save .. => true | _ => false) then
    throw s!"{name}: the draft was saved"
  let expected := if kind == .cancel then ["keep me"] else ["keep me", draft]
  unless closed.dirty do throw s!"{name}: prior unsaved edit lost"
  match roundTrip doc closed expected with
  | .error m => throw s!"{name}: {m}"
  | .ok () => pure ()
  let history := ((History.start prior.marks).record editing.marks).record closed.marks
  let some (h, undone) := history.undo closed | throw s!"{name}: missing undo"
  let some (_, redone) := h.redo undone | throw s!"{name}: missing redo"
  match roundTrip doc redone expected with
  | .error m => throw s!"{name} after redo: {m}"
  | .ok () => pure ()

/-- Repeat with Away as a positive control for both writers. -/
def run : IO Nat := do
  let bytes ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  let .ok opened := Api.openBytes bytes { allowRepair := false } | return 1
  let mut failures := 0
  for kind in [CloseKind.cancel, .away] do
    if let .error msg := exercise opened.doc kind then
      IO.println s!"  note-cancel {repr kind}: {msg}"
      failures := failures + 1
  for (name, e, kind) in machineCloses 1 do
    if let .error msg := exerciseMachine opened.doc name e kind then
      IO.println s!"  note-cancel (mode machine): {msg}"
      failures := failures + 1
  return failures

end LeanPdf.Tests.NoteCancel
