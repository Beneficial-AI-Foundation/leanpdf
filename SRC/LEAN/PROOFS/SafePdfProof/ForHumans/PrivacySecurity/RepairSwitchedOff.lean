import SafePdf.Api
import SPECS_FOR_HUMANS.«Privacy & Security».RepairSwitchedOff

/-!
# Proofs of the Privacy & Security primary specs: RepairSwitchedOff

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`SafePdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».RepairSwitchedOff` is proved here under the same
name in `SafePdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.openBytes_strict` holds: it is
`SafePdf.Api.openBytes_strict`. -/
theorem openBytes_strict : SafePdfSpec.openBytes_strict :=
  @SafePdf.Api.openBytes_strict

/-- `SafePdfSpec.openBytes_strict_no_repair` holds: it is
`SafePdf.Api.openBytes_strict_no_repair`. -/
theorem openBytes_strict_no_repair : SafePdfSpec.openBytes_strict_no_repair :=
  @SafePdf.Api.openBytes_strict_no_repair

end SafePdf.Proofs
