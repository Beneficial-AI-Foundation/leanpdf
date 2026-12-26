import LeanPdf.Api

/-!
# Correctness: the page image and positions on it (primary specs)

Plan.md §4 C2, §10; the VeriApps Guide's Appendix C.3.1 (each primary spec is a
`def … : Prop` directly after its PRIMARY SPEC docstring, proved under the same name in
`LeanPdfProof.ForHumans.Correctness.PageImageAndPositions`). Ledger task 19.3c, Decisions 19.3.

The round trips and corner statement are from `LeanPdf.Core.Raster.Geom`.
`toScreen_eq` and `renderPage_size` are from `LeanPdf.Api`.
-/

namespace LeanPdfSpec

open LeanPdf LeanPdf.Core
open LeanPdf.Core.Raster.Geom (Box Pt toPage toScreen screenSize)

/--PRIMARY SPEC
Turning a point on the page into a position on the page image and back gives the same point, at every zoom above zero, each of the four rotations and every page box, in exact arithmetic with fractions. The Linux and Windows viewer calls Core.Raster.Geom.toScreen and Geom.toPage to map clicks and page boxes. The macOS app calls Geom.toScreen through its foreign function interface and calculates the inverse in Swift with floating-point numbers, outside this theorem. Api.toScreen and Api.toPage also add the page's own rotation to the user's (Api.toPage_toScreen). The separate corner lemmas fix the direction of rotation. Pixel rounding and how viewers use these conversions to place notes and selections are outside this theorem.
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
Converting a page point to an image position applies the page's view matrix with the page rotation
added to the user's rotation. This follows by unfolding Api.toScreen, which uses
Core.Raster.Geom.viewMatrix on the crop box. The code of Core.Raster.Glyph.renderDocPage uses the
same matrix, but no theorem establishes that link. How the viewers place notes and selections
using Geom.toScreen and Geom.toPage lies outside this proof.
(primary-spec)
-/
def toScreen_eq : Prop :=
  ∀ (info : Api.PageInfo) (zoom : Rat) (rot : Api.Rotation) (p : Api.Pt),
    Api.toScreen info zoom rot p =
      (Raster.Geom.viewMatrix zoom (Raster.Geom.rotAdd info.rotation rot) info.cropBox).apply p

/--PRIMARY SPEC
A successfully rendered page image has exactly four bytes per pixel, or four times its width times
its height in bytes. This relates the buffer returned by Api.renderPage to its own dimensions. It
does not establish the expected dimensions, colours or interpretation of individual bytes. Even an
empty image could satisfy this count. A page that needs more than its work allowance is an error
here, not an image. The viewers show what the document worker draws. It calls
Core.Raster.Glyph.renderDocPagePartial, which returns such a page as far as it was painted, marked
incomplete. Glyph.renderDocPagePartial_size proves the same size rule for it, complete or not, and
Region.renderRegionPartial_ok proves it for the tiles shown at a deep zoom.
(primary-spec)
-/
def renderPage_size : Prop :=
  ∀ {d : Api.Document} {i : Nat} {zoom : Rat} {rot : Api.Rotation}
    {oc : Option Doc.OptionalContent.State} {img : Api.Image},
    Api.renderPage d i zoom rot oc = .ok img → img.data.size = 4 * img.w * img.h

end LeanPdfSpec
