import SPECS_FOR_HUMANS.Correctness.UndoAndRedo

/-!
# Proofs: Correctness, Undo and Redo

Plan.md §10; the VeriApps Guide's Appendix C.3.1: each spec of
`SPECS_FOR_HUMANS.Correctness.UndoAndRedo`
is proved here under the same name, in namespace `SafePdf.Proofs`, by the existing theorem
it restates (no re-proof). Ledger task 19.3c, Decisions 19.3.
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.undo_redo` holds: it is `SafePdf.Shell.App.Marks.History.undo_redo`. -/
theorem undo_redo : SafePdfSpec.undo_redo := @SafePdf.Shell.App.Marks.History.undo_redo

/-- `SafePdfSpec.redo_undo` follows from `SafePdf.Shell.App.Marks.History.redo_undo`. -/
theorem redo_undo : SafePdfSpec.redo_undo :=
  @SafePdf.Shell.App.Marks.History.redo_undo

end SafePdf.Proofs
