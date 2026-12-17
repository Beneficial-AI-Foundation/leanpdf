import LeanPdfProof.Spec.Unambiguous
import SPECS_FOR_HUMANS.«Privacy & Security».OneEntryPerObject

/-!
# Proofs of the Privacy & Security primary specs: OneEntryPerObject

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`LeanPdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».OneEntryPerObject` is proved here under the same
name in `LeanPdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.resolveEntry_eq_some_iff` holds: it is
`LeanPdf.Spec.Unambiguous.resolveEntry_eq_some_iff`. -/
theorem resolveEntry_eq_some_iff : LeanPdfSpec.resolveEntry_eq_some_iff :=
  @LeanPdf.Spec.Unambiguous.resolveEntry_eq_some_iff

end LeanPdf.Proofs
