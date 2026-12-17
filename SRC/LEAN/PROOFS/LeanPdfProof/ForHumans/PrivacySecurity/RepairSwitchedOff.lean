import LeanPdf.Api
import SPECS_FOR_HUMANS.«Privacy & Security».RepairSwitchedOff

/-!
# Proofs of the Privacy & Security primary specs: RepairSwitchedOff

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`LeanPdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».RepairSwitchedOff` is proved here under the same
name in `LeanPdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.openBytes_strict` holds: it is
`LeanPdf.Api.openBytes_strict`. -/
theorem openBytes_strict : LeanPdfSpec.openBytes_strict :=
  @LeanPdf.Api.openBytes_strict

/-- `LeanPdfSpec.openFileBLogged_false` follows from `LeanPdf.Core.Open.openFileBLogged_false`. -/
theorem openFileBLogged_false : LeanPdfSpec.openFileBLogged_false :=
  @LeanPdf.Core.Open.openFileBLogged_false

end LeanPdf.Proofs
