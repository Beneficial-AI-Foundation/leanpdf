import LeanPdf.Shell.Effect
import SPECS_FOR_HUMANS.«Privacy & Security».OpeningLinks

/-!
# Proofs of the Privacy & Security primary specs: OpeningLinks

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`LeanPdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».OpeningLinks` is proved here under the same
name in `LeanPdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.web_address_confirmed` holds: it is
`LeanPdf.Shell.Effect.web_address_confirmed`. -/
theorem web_address_confirmed : LeanPdfSpec.web_address_confirmed :=
  @LeanPdf.Shell.Effect.web_address_confirmed

/-- `LeanPdfSpec.web_address_confirmed_tk` holds: it is
`LeanPdf.Shell.Effect.web_address_confirmed_tk`. -/
theorem web_address_confirmed_tk : LeanPdfSpec.web_address_confirmed_tk :=
  @LeanPdf.Shell.Effect.web_address_confirmed_tk

end LeanPdf.Proofs
