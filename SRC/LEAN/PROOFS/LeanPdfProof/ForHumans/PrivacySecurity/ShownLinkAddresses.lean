import LeanPdf.Shell.App.Links
import SPECS_FOR_HUMANS.«Privacy & Security».ShownLinkAddresses

/-!
# Proofs of the Privacy & Security primary specs: ShownLinkAddresses

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`LeanPdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».ShownLinkAddresses` is proved here under the same
name in `LeanPdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.uriText_ascii` holds: it is
`LeanPdf.Shell.App.Links.uriText_ascii`. -/
theorem uriText_ascii : LeanPdfSpec.uriText_ascii :=
  @LeanPdf.Shell.App.Links.uriText_ascii

end LeanPdf.Proofs
