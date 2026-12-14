import SafePdf.Api

/-!
# Correctness: the page image and positions on it (primary specs)

Plan.md §4 C2, §10; the VeriApps Guide's Appendix C.3.1 (each primary spec is a
`def … : Prop` directly after its PRIMARY SPEC docstring, proved under the same name in
`SafePdfProof.ForHumans.Correctness.PageImageAndPositions`). Ledger task 19.3c, Decisions 19.3.

Each statement is exactly that of an existing theorem of `SafePdf.Api`: `toPage_toScreen`,
`toScreen_toPage`, `toScreen_eq` and `renderPage_size`.
-/

namespace SafePdfSpec

open SafePdf SafePdf.Core

/--PRIMARY SPEC
Turning a point on the page into a position on the page image and back gives the same point, at every zoom above zero and each of the four rotations, in exact arithmetic with fractions. Rounding to whole pixels, and the viewer actually using these conversions to place notes, are outside this statement.
(primary-spec)
-/
def toPage_toScreen : Prop :=
  ∀ (info : Api.PageInfo) {zoom : Rat}, 0 < zoom → ∀ (rot : Api.Rotation) (p : Api.Pt),
    Api.toPage info zoom rot (Api.toScreen info zoom rot p) = p

/--PRIMARY SPEC
Turning a position on the page image into a point on the page and back gives the same position, with the same scope: exact arithmetic with fractions, zoom above zero, the four rotations.
(primary-spec)
-/
def toScreen_toPage : Prop :=
  ∀ (info : Api.PageInfo) {zoom : Rat}, 0 < zoom → ∀ (rot : Api.Rotation) (q : Api.Pt),
    Api.toScreen info zoom rot (Api.toPage info zoom rot q) = q

/--PRIMARY SPEC
The page-to-image conversion offered to the viewer is, by definition, the transformation the renderer uses to draw the page (its view matrix). That notes and selections are in fact placed through this conversion is the unverified shell's part and is not covered.
(primary-spec)
-/
def toScreen_eq : Prop :=
  ∀ (info : Api.PageInfo) (zoom : Rat) (rot : Api.Rotation) (p : Api.Pt),
    Api.toScreen info zoom rot p =
      (Raster.Geom.viewMatrix zoom (Raster.Geom.rotAdd info.rotation rot) info.cropBox).apply p

/--PRIMARY SPEC
A page image drawn successfully holds exactly four bytes per pixel (red, green, blue and opacity): its data size is four times its width times its height. This is about the size of the image, not about the colours of its pixels.
(primary-spec)
-/
def renderPage_size : Prop :=
  ∀ {d : Api.Document} {i : Nat} {zoom : Rat} {rot : Api.Rotation}
    {oc : Option Doc.OptionalContent.State} {img : Api.Image},
    Api.renderPage d i zoom rot oc = .ok img → img.data.size = 4 * img.w * img.h

end SafePdfSpec
