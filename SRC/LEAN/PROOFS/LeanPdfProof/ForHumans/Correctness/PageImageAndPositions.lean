import SPECS_FOR_HUMANS.Correctness.PageImageAndPositions

/-!
# Proofs: Correctness, the page image and positions on it

Plan.md §10; the VeriApps Guide's Appendix C.3.1: each spec of
`SPECS_FOR_HUMANS.Correctness.PageImageAndPositions`
is proved here under the same name, in namespace `LeanPdf.Proofs`, by the existing theorem
it restates (no re-proof). Ledger task 19.3c, Decisions 19.3.
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.toPage_toScreen` follows from `LeanPdf.Core.Raster.Geom.toPage_toScreen`. -/
theorem toPage_toScreen : LeanPdfSpec.toPage_toScreen :=
  @LeanPdf.Core.Raster.Geom.toPage_toScreen

/-- `LeanPdfSpec.toScreen_toPage` follows from `LeanPdf.Core.Raster.Geom.toScreen_toPage`. -/
theorem toScreen_toPage : LeanPdfSpec.toScreen_toPage :=
  @LeanPdf.Core.Raster.Geom.toScreen_toPage

/-- `LeanPdfSpec.toScreen_corner_r0` follows from `LeanPdf.Core.Raster.Geom.toScreen_corner_r0`. -/
theorem toScreen_corner_r0 : LeanPdfSpec.toScreen_corner_r0 :=
  @LeanPdf.Core.Raster.Geom.toScreen_corner_r0

/-- `LeanPdfSpec.toScreen_eq` holds: it is `LeanPdf.Api.toScreen_eq`. -/
theorem toScreen_eq : LeanPdfSpec.toScreen_eq := @LeanPdf.Api.toScreen_eq

/-- `LeanPdfSpec.renderPage_size` holds: it is `LeanPdf.Api.renderPage_size`. -/
theorem renderPage_size : LeanPdfSpec.renderPage_size := @LeanPdf.Api.renderPage_size

end LeanPdf.Proofs
