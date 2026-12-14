import SPECS_FOR_HUMANS.Correctness.SavingNotes
import SafePdfProof.Spec.Write

/-!
# Proofs: Correctness, saving notes into a PDF

Plan.md §10; the VeriApps Guide's Appendix C.3.1: each spec of
`SPECS_FOR_HUMANS.Correctness.SavingNotes`
is proved here under the same name, in namespace `SafePdf.Proofs`, by the existing theorem
it restates (no re-proof). Ledger task 19.3c, Decisions 19.3.
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.save_appends_only` holds: it is `SafePdf.Spec.Write.save_appends_only`. -/
theorem save_appends_only : SafePdfSpec.save_appends_only := @SafePdf.Spec.Write.save_appends_only

/-- `SafePdfSpec.save_edits_appends_only` holds: it is
`SafePdf.Spec.Write.save_edits_appends_only`. -/
theorem save_edits_appends_only : SafePdfSpec.save_edits_appends_only :=
  @SafePdf.Spec.Write.save_edits_appends_only

/-- `SafePdfSpec.writeAnnots_value` holds: it is `SafePdf.Spec.Write.writeAnnots_value`. -/
theorem writeAnnots_value : SafePdfSpec.writeAnnots_value := @SafePdf.Spec.Write.writeAnnots_value

end SafePdf.Proofs
