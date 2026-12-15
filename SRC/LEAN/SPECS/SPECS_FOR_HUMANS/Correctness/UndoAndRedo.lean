import SafePdf.Shell.App.Marks

/-!
# Correctness: Undo and Redo (primary specs)

Plan.md §6 Phase 10 (task 10.7), §10; the VeriApps Guide's Appendix C.3.1 (each primary spec
is a `def … : Prop` directly after its PRIMARY SPEC docstring, proved under the same name in
`SafePdfProof.ForHumans.Correctness.UndoAndRedo`). Ledger task 19.3c, Decisions 19.3.

The statements restate `undo_redo` and `redo_undo` in `SafePdf.Shell.App.Marks.History`.
-/

namespace SafePdfSpec

open SafePdf.Shell.App.Marks

/--PRIMARY SPEC
After a successful Redo, an immediate Undo restores the notes and both lists of undo and redo
steps, whatever state the history was in. Both viewers call History.redo and History.undo. The
restored history ends any group of edits and sets its last snapshot to the original notes, even if
the previous snapshot disagreed with them. The theorem covers the pure notes store and history.
Event handling and the rest of the viewer state are outside the model.
(primary-spec)
-/
def undo_redo : Prop :=
  ∀ (h h' : History) (s s' : Store),
    h.redo s = some (h', s') → h'.undo s' = some ({ h.seal with last := s.marks }, s)

/--PRIMARY SPEC
If the history agrees with the current notes and Undo succeeds, an immediate Redo restores the notes and the sealed history exactly. This covers History.undo and History.redo on the pure notes store and history. The rest of the viewer's state and its event handling are outside this model.
(primary-spec)
-/
def redo_undo : Prop :=
  ∀ (h h' : History) (s s' : Store), h.last = s.marks →
    h.undo s = some (h', s') → h'.redo s' = some (h.seal, s)

end SafePdfSpec
