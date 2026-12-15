import SafePdf.Shell.App.Links
import SPECS_FOR_HUMANS.«Privacy & Security».ShownLinkAddresses

/-!
# Proofs of the Privacy & Security primary specs: ShownLinkAddresses

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`SafePdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».ShownLinkAddresses` is proved here under the same
name in `SafePdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.uriText_ascii` holds: it is
`SafePdf.Shell.App.Links.uriText_ascii`. -/
theorem uriText_ascii : SafePdfSpec.uriText_ascii :=
  @SafePdf.Shell.App.Links.uriText_ascii

end SafePdf.Proofs
