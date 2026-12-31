import LeanPdf.Shell.Effect
import SPECS_FOR_HUMANS.«Privacy & Security».LocalDisplay

/-!
# Proofs of the Privacy & Security primary specs: LocalDisplay

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`LeanPdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».LocalDisplay` is proved here under the same
name in `LeanPdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.display_ops_local` holds: it is
`LeanPdf.Shell.Effect.display_ops_local`. -/
theorem display_ops_local : LeanPdfSpec.display_ops_local :=
  @LeanPdf.Shell.Effect.display_ops_local

end LeanPdf.Proofs
