import SPECS_FOR_HUMANS.Correctness.SavingNotes
import LeanPdfProof.Spec.Write

/-!
# Proofs: Correctness, saving notes into a PDF

Plan.md §10; the VeriApps Guide's Appendix C.3.1: each spec of
`SPECS_FOR_HUMANS.Correctness.SavingNotes`
is proved here under the same name, in namespace `LeanPdf.Proofs`, by the existing theorem
it restates (no re-proof). Ledger task 19.3c, Decisions 19.3.
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.save_appends_only` holds: it is `LeanPdf.Spec.Write.save_appends_only`. -/
theorem save_appends_only : LeanPdfSpec.save_appends_only := @LeanPdf.Spec.Write.save_appends_only

/-- `LeanPdfSpec.save_edits_appends_only` holds: it is
`LeanPdf.Spec.Write.save_edits_appends_only`. -/
theorem save_edits_appends_only : LeanPdfSpec.save_edits_appends_only :=
  @LeanPdf.Spec.Write.save_edits_appends_only

/-- `LeanPdfSpec.writeUpdate_page_kept` follows from `LeanPdf.Spec.Write.writeUpdate_page_kept`. -/
theorem writeUpdate_page_kept : LeanPdfSpec.writeUpdate_page_kept :=
  @LeanPdf.Spec.Write.writeUpdate_page_kept

/-- `LeanPdfSpec.save_edits_preserve_untouched_objects` follows from `LeanPdf.Spec.Write.c7Value'`. -/
theorem save_edits_preserve_untouched_objects : LeanPdfSpec.save_edits_preserve_untouched_objects :=
  @LeanPdf.Spec.Write.c7Value'

end LeanPdf.Proofs
