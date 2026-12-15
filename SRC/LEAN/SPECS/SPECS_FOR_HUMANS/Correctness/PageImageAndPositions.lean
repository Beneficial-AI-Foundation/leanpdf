import SafePdf.Api

/-!
# Correctness: the page image and positions on it (primary specs)

Plan.md §4 C2, §10; the VeriApps Guide's Appendix C.3.1 (each primary spec is a
`def … : Prop` directly after its PRIMARY SPEC docstring, proved under the same name in
`SafePdfProof.ForHumans.Correctness.PageImageAndPositions`). Ledger task 19.3c, Decisions 19.3.

The round trips and corner statement are from `SafePdf.Core.Raster.Geom`.
`toScreen_eq` and `renderPage_size` are from `SafePdf.Api`.
-/

namespace SafePdfSpec

open SafePdf SafePdf.Core
open SafePdf.Core.Raster.Geom (Box Pt toPage toScreen screenSize)

/--PRIMARY SPEC
Turning a point on the page into a position on the page image and back gives the same point, at every zoom above zero, each of the four rotations and every page box, in exact arithmetic with fractions. The Linux viewer calls Core.Raster.Geom.toScreen and Geom.toPage to map clicks and page boxes. The macOS app calls Geom.toScreen through its foreign function interface and calculates the inverse in Swift with floating-point numbers, outside this theorem. Api.toScreen and Api.toPage also add the page's own rotation to the user's (Api.toPage_toScreen). The separate corner lemmas fix the direction of rotation. Pixel rounding and how viewers use these conversions to place notes and selections are outside this theorem.
(primary-spec)
-/
def toPage_toScreen : Prop :=
  ∀ {z : Rat}, 0 < z → ∀ (r : Doc.Rotation) (bx : Box) (p : Pt),
    toPage z r bx (toScreen z r bx p) = p

/--PRIMARY SPEC
Turning a position on the page image into a point on the page and back gives the same position. This holds for Core.Raster.Geom.toPage and Geom.toScreen in exact arithmetic with fractions, for every zoom above zero, each of the four rotations and every page box. The library's corresponding theorem is Api.toScreen_toPage.
(primary-spec)
-/
def toScreen_toPage : Prop :=
  ∀ {z : Rat}, 0 < z → ∀ (r : Doc.Rotation) (bx : Box) (q : Pt),
    toScreen z r bx (toPage z r bx q) = q

/--PRIMARY SPEC
With no rotation, the page box's upper-left corner maps to the page image's top left and its lower-right corner to the opposite corner. Four lemmas fix the direction of Core.Raster.Geom.toScreen for each rotation. The two page corners that map to those image corners are upper left and lower right at 0 degrees (toScreen_corner_r0), lower left and upper right at 90 degrees clockwise (toScreen_corner_r90), lower right and upper left at 180 degrees (toScreen_corner_r180), and upper right and lower left at 270 degrees (toScreen_corner_r270). The image corners are the origin and the displayed width and height at that zoom, with width and height swapped at 90 and 270 degrees. These results concern the conversion alone. They do not establish that the renderer uses the same matrix.
(primary-spec)
-/
def toScreen_corner_r0 : Prop :=
  ∀ (z : Rat) (bx : Box),
    toScreen z .r0 bx ⟨bx.llx, bx.ury⟩ = ⟨0, 0⟩ ∧
      toScreen z .r0 bx ⟨bx.urx, bx.lly⟩ =
        ⟨(screenSize z .r0 bx).1, (screenSize z .r0 bx).2⟩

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
