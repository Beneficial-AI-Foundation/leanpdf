import SPECS_FOR_HUMANS.Correctness.PageImageAndPositions

/-!
# Proofs: Correctness, the page image and positions on it

Plan.md §10; the VeriApps Guide's Appendix C.3.1: each spec of
`SPECS_FOR_HUMANS.Correctness.PageImageAndPositions`
is proved here under the same name, in namespace `SafePdf.Proofs`, by the existing theorem
it restates (no re-proof). Ledger task 19.3c, Decisions 19.3.
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.toPage_toScreen` follows from `SafePdf.Core.Raster.Geom.toPage_toScreen`. -/
theorem toPage_toScreen : SafePdfSpec.toPage_toScreen :=
  @SafePdf.Core.Raster.Geom.toPage_toScreen

/-- `SafePdfSpec.toScreen_toPage` follows from `SafePdf.Core.Raster.Geom.toScreen_toPage`. -/
theorem toScreen_toPage : SafePdfSpec.toScreen_toPage :=
  @SafePdf.Core.Raster.Geom.toScreen_toPage

/-- `SafePdfSpec.toScreen_corner_r0` follows from `SafePdf.Core.Raster.Geom.toScreen_corner_r0`. -/
theorem toScreen_corner_r0 : SafePdfSpec.toScreen_corner_r0 :=
  @SafePdf.Core.Raster.Geom.toScreen_corner_r0

/-- `SafePdfSpec.toScreen_eq` holds: it is `SafePdf.Api.toScreen_eq`. -/
theorem toScreen_eq : SafePdfSpec.toScreen_eq := @SafePdf.Api.toScreen_eq

/-- `SafePdfSpec.renderPage_size` holds: it is `SafePdf.Api.renderPage_size`. -/
theorem renderPage_size : SafePdfSpec.renderPage_size := @SafePdf.Api.renderPage_size

end SafePdf.Proofs
