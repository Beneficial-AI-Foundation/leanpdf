import LeanPdfProof.Spec.XrefTerm
import LeanPdfProof.Spec.Doc
import SPECS_FOR_HUMANS.«Privacy & Security».MaliciousOrDamagedFiles

/-!
# Proofs of the Privacy & Security primary specs: MaliciousOrDamagedFiles

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`LeanPdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».MaliciousOrDamagedFiles` is proved here under the same
name in `LeanPdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.loadChain_reads_bounded` holds: it is
`LeanPdf.Spec.XrefTerm.loadChain_reads_bounded`. -/
theorem loadChain_reads_bounded : LeanPdfSpec.loadChain_reads_bounded :=
  @LeanPdf.Spec.XrefTerm.loadChain_reads_bounded

/-- `LeanPdfSpec.loadChain_cycle_rejected` holds: it is
`LeanPdf.Spec.XrefTerm.loadChain_cycle_rejected`. -/
theorem loadChain_cycle_rejected : LeanPdfSpec.loadChain_cycle_rejected :=
  @LeanPdf.Spec.XrefTerm.loadChain_cycle_rejected

/-- `LeanPdfSpec.openDoc_cycle_error` holds: it is
`LeanPdf.Spec.PageTree.openDoc_cycle_error`. -/
theorem openDoc_cycle_error : LeanPdfSpec.openDoc_cycle_error :=
  @LeanPdf.Spec.PageTree.openDoc_cycle_error

/-- `LeanPdfSpec.walk_shared_error` holds: it is
`LeanPdf.Spec.PageTree.walk_shared_error`. -/
theorem walk_shared_error : LeanPdfSpec.walk_shared_error :=
  @LeanPdf.Spec.PageTree.walk_shared_error

end LeanPdf.Proofs
