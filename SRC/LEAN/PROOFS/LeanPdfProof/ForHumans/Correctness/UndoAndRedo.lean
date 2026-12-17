import SPECS_FOR_HUMANS.Correctness.UndoAndRedo

/-!
# Proofs: Correctness, Undo and Redo

Plan.md §10; the VeriApps Guide's Appendix C.3.1: each spec of
`SPECS_FOR_HUMANS.Correctness.UndoAndRedo`
is proved here under the same name, in namespace `LeanPdf.Proofs`, by the existing theorem
it restates (no re-proof). Ledger task 19.3c, Decisions 19.3.
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.undo_redo` holds: it is `LeanPdf.Shell.App.Marks.History.undo_redo`. -/
theorem undo_redo : LeanPdfSpec.undo_redo := @LeanPdf.Shell.App.Marks.History.undo_redo

/-- `LeanPdfSpec.redo_undo` follows from `LeanPdf.Shell.App.Marks.History.redo_undo`. -/
theorem redo_undo : LeanPdfSpec.redo_undo :=
  @LeanPdf.Shell.App.Marks.History.redo_undo

end LeanPdf.Proofs
