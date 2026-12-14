import SafePdfProof.Spec.XrefTerm
import SafePdfProof.Spec.Doc
import SPECS_FOR_HUMANS.«Privacy & Security».MaliciousOrDamagedFiles

/-!
# Proofs of the Privacy & Security primary specs: MaliciousOrDamagedFiles

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`SafePdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».MaliciousOrDamagedFiles` is proved here under the same
name in `SafePdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.loadChain_reads_bounded` holds: it is
`SafePdf.Spec.XrefTerm.loadChain_reads_bounded`. -/
theorem loadChain_reads_bounded : SafePdfSpec.loadChain_reads_bounded :=
  @SafePdf.Spec.XrefTerm.loadChain_reads_bounded

/-- `SafePdfSpec.loadChain_cycle_rejected` holds: it is
`SafePdf.Spec.XrefTerm.loadChain_cycle_rejected`. -/
theorem loadChain_cycle_rejected : SafePdfSpec.loadChain_cycle_rejected :=
  @SafePdf.Spec.XrefTerm.loadChain_cycle_rejected

/-- `SafePdfSpec.openDoc_cycle_error` holds: it is
`SafePdf.Spec.PageTree.openDoc_cycle_error`. -/
theorem openDoc_cycle_error : SafePdfSpec.openDoc_cycle_error :=
  @SafePdf.Spec.PageTree.openDoc_cycle_error

/-- `SafePdfSpec.walk_shared_error` holds: it is
`SafePdf.Spec.PageTree.walk_shared_error`. -/
theorem walk_shared_error : SafePdfSpec.walk_shared_error :=
  @SafePdf.Spec.PageTree.walk_shared_error

end SafePdf.Proofs
