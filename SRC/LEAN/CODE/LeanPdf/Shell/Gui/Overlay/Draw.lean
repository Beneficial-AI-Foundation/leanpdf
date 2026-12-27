import LeanPdf.Shell.Gui.Overlay.Text
import LeanPdf.Shell.Gui.Canvas.Draw

/-!
# The overlay: how selection and hits look (task 30.12a)

Phase 30, Decision D30 (9); `SRC/DOC/gtk-shell-design.md` §8. Pure. The colours and the rounding are those of
the Tk viewer: bands to the nearest pixel, so that joined bands stay joined, hits outwards.

**The two kinds are drawn in two ways, each the faster one for it** (`SRC/DOC/viewer-baseline.md` has the
numbers): a band is large, and lean-gtk fills a rectangle row by row (`.fill`); a hit is small, there are
hundreds, and an image of one pixel, stretched, has no path to be built.

This runs for every frame of a scroll. So the boxes come from `Thunk`s that are computed once
(`Part.bands`, `Found.quads`), only what is in view is drawn, and the numbers are whole ones: `Placed` has
the matrix of `Geom.toScreen` over one denominator.
-/

namespace LeanPdf.Shell.Gui.Overlay

open LeanPdf LeanPdf.Core LeanPdf.Shell.App
open LeanGtk (IRect DisplayList Rgba)

/-- The selection: `#3874f2`, alpha 90. -/
def bandColour : Rgba := .ofStraight ⟨0x38, 0x74, 0xf2, 90⟩

/-- A colour as an image of one pixel. -/
def speck (c : Rgba) : LeanGtk.Image := ⟨1, 1, ⟨#[c.r, c.g, c.b, c.a]⟩, rfl⟩

/-- A hit: yellow, half transparent. -/
def hitSpeck : LeanGtk.Image := speck (.ofStraight ⟨0xff, 0xff, 0, 128⟩)

/-- The current hit: orange. -/
def currentSpeck : LeanGtk.Image := speck (.ofStraight ⟨0xff, 0xa5, 0, 128⟩)

/-- An affine map from the 1/1024 points of `Quad` to pixels: `x' = (a x + c y + e) / d`, and `y'` the same
with `b` and `f`. -/
structure Placed where
  /-- See above. -/
  a : Int
  /-- See above. -/
  b : Int
  /-- See above. -/
  c : Int
  /-- See above. -/
  d' : Int
  /-- See above. -/
  e : Int
  /-- See above. -/
  f : Int
  /-- The denominator. -/
  den : Int

/-- The matrix `m`, with the page's picture at `(x, y)`. -/
def Placed.of (m : Raster.Geom.Aff) (x y : Int) : Placed :=
  let n := [m.a, m.b, m.c, m.d, m.e, m.f].foldl (fun n r => n.lcm r.den) 1
  let whole (r : Rat) : Int := r.num * (n / r.den : Nat)
  { a := whole m.a, b := whole m.b, c := whole m.c, d' := whole m.d
    e := (whole m.e + x * n) * 1024, f := (whole m.f + y * n) * 1024, den := n * 1024 }

/-- Where a rectangle of the page lies on the screen: rounded to the nearest pixel, or outwards. A quarter
turn keeps it a rectangle. -/
def Placed.rect (t : Placed) (outwards : Bool) (q : Quad) : IRect :=
  let x0 := t.a * q.x0 + t.c * q.y0 + t.e
  let x1 := t.a * q.x1 + t.c * q.y1 + t.e
  let y0 := t.b * q.x0 + t.d' * q.y0 + t.f
  let y1 := t.b * q.x1 + t.d' * q.y1 + t.f
  let lo (v : Int) := (if outwards then v else v + t.den / 2).fdiv t.den
  let hi (v : Int) := (if outwards then v + t.den - 1 else v + t.den / 2).fdiv t.den
  ⟨lo (min x0 x1), lo (min y0 y1), hi (max x0 x1), hi (max y0 y1)⟩

/-- **What is drawn over page `p`**, whose picture lies at `frame`: the hits, over them the selection. -/
def paint (s : State) (p : Nat) (frame : IRect) : List DisplayList :=
  let o := s.overlay
  let bands := o.bands.filter (·.1.1 == p)
  let found := if o.query.isEmpty then none else o.counts[p]?.join
  if bands.isEmpty && found.all (·.count == 0) then []
  else match s.pages[p]?, s.canvas.zooms[p]? with
    | some g, some z =>
      let c := s.canvas
      let t := Placed.of (Raster.Geom.viewMatrix z (c.turn g) g.box) frame.x0 frame.y0
      -- The part of the page's picture that the canvas shows.
      let port : IRect := match View.placeOf c.places p with
        | some pl =>
          let x := frame.x0 - pl.x + c.left
          let y := frame.y0 - pl.y + c.top
          ⟨x, y, x + c.port.1, y + c.port.2⟩
        | none => frame
      let seen := (Canvas.common port frame).getD ⟨0, 0, 0, 0⟩
      let hits := match found with
        | none => []
        | some found => found.quads.get.toList.zipIdx.flatMap fun (qs, k) =>
          let image := if o.hit == some (p, k) then currentSpeck else hitSpeck
          qs.toList.filterMap fun q => (Canvas.common (t.rect true q) seen).bind fun r =>
            Canvas.stretched seen image r
      let selected := bands.flatMap fun b => b.2.get.toList.filterMap fun q =>
        (Canvas.common (t.rect false q) seen).map fun r =>
          .fill (.ofRect ⟨.ofPx r.x0, .ofPx r.y0, .ofPx r.x1, .ofPx r.y1⟩) .nonzero (.solid bandColour)
      hits ++ selected
    | _, _ => []

end LeanPdf.Shell.Gui.Overlay
