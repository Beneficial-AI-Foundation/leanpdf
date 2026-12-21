import LeanPdf.Shell.Effect
import SPECS_FOR_HUMANS.«Privacy & Security».WindowToolkitCommands

/-!
# Proofs of the Privacy & Security primary specs: WindowToolkitCommands

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`LeanPdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».WindowToolkitCommands` is proved here under the same
name in `LeanPdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.tclStream_safe` holds: it is
`LeanPdf.Shell.Effect.tclStream_safe`. -/
theorem tclStream_safe : LeanPdfSpec.tclStream_safe :=
  @LeanPdf.Shell.Effect.tclStream_safe

end LeanPdf.Proofs
