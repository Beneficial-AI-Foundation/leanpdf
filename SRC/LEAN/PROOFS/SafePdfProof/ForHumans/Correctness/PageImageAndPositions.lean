import SPECS_FOR_HUMANS.Correctness.PageImageAndPositions

/-!
# Proofs: Correctness, the page image and positions on it

Plan.md §10; the VeriApps Guide's Appendix C.3.1: each spec of
`SPECS_FOR_HUMANS.Correctness.PageImageAndPositions`
is proved here under the same name, in namespace `SafePdf.Proofs`, by the existing theorem
it restates (no re-proof). Ledger task 19.3c, Decisions 19.3.
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.toPage_toScreen` holds: it is `SafePdf.Api.toPage_toScreen`. -/
theorem toPage_toScreen : SafePdfSpec.toPage_toScreen := @SafePdf.Api.toPage_toScreen

/-- `SafePdfSpec.toScreen_toPage` holds: it is `SafePdf.Api.toScreen_toPage`. -/
theorem toScreen_toPage : SafePdfSpec.toScreen_toPage := @SafePdf.Api.toScreen_toPage

/-- `SafePdfSpec.toScreen_eq` holds: it is `SafePdf.Api.toScreen_eq`. -/
theorem toScreen_eq : SafePdfSpec.toScreen_eq := @SafePdf.Api.toScreen_eq

/-- `SafePdfSpec.renderPage_size` holds: it is `SafePdf.Api.renderPage_size`. -/
theorem renderPage_size : SafePdfSpec.renderPage_size := @SafePdf.Api.renderPage_size

end SafePdf.Proofs
