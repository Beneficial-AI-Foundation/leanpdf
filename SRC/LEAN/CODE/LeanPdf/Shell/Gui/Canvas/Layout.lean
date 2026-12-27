import LeanPdf.Shell.Gui.Canvas.State

/-!
# The canvas: where the pages lie (task 30.11)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. Zoom, rows, places and anchors are those
of the Tk viewer (`Viewer.baseZoom`, `Viewer.computeLayout`, `Viewer.applyScroll`), made of the functions of
`App/View.lean`, whose theorems hold for the results as they stand:

* the rows are `View.spreads` or one `View.spreadPages` (`mem_spreadPages`: each page is in one spread);
* the places are `View.layoutRows` (`stack_pairwise`: nothing overlaps), mirrored from right to left;
* a page is in tiles exactly if `View.tiled` says so, and is then laid out at its real size
  (`tiled_size` below);
* a point stays where it is by `Geom.toPage` and `Geom.toScreen`, of which `View.reanchor` is made.
-/

namespace LeanPdf.Shell.Gui.Canvas

open LeanPdf LeanPdf.Core LeanPdf.Core.Raster.Geom LeanPdf.Shell.App

/-- Thickness of a scrollbar, logical pixels. -/
def barWidth : Nat := 14

/-- Most pixels of a page image that is only shown under or before tiles: 2²² (16 MiB). -/
def backdropPixels : Nat := 1 <<< 22

/-- The longest side of a page image that the worker draws; a page above it is cut (`Clip.pageSize`). -/
def pageSide : Nat := ({} : Limits).maxPageSide

/-- The nearest pixel; below zero: zero. -/
def nearest (r : Rat) : Nat := (r + 1 / 2).floor.toNat

/-- A page's own rotation and the user's. -/
def Part.turn (c : Part) (g : PageGeom) : Doc.Rotation := rotAdd g.rotate c.rot

/-! ### Zoom and size -/

/-- The zoom of a layout, chosen for page `basis` as `Viewer.baseZoom` does. The strip of the vertical
scrollbar does not count as room; that of the horizontal one only appears if a page is too wide. -/
def Part.baseZoom (c : Part) (o : Options) (pages : Array PageGeom) (basis : Nat) : Rat :=
  match pages[basis]? with
  | none => 1
  | some g =>
    let (pw, ph) := View.boxSize (c.turn g) g.box
    let (fw, fh) := View.fitBox c.spread pw ph
    c.choice.zoomWith (View.fitCanvasW c.spread (c.view.1 - c.strip)) c.view.2 o.scaling fw fh
      (decide (pw ≤ ph))

/-- The size of a page in the layout, as `Viewer.ViewParams.size`: its real size if it is shown in tiles,
else that of the worker's image. -/
def pageSize (z : Rat) (r : Doc.Rotation) (box : Box) : Nat × Nat :=
  if View.tiled Budget.ceilings.pagePixels z r box then View.pageImageSize z r box
  else Raster.Clip.pageSize pageSide z r box

/-- The zoom of the whole page's image: a page shown in tiles gets a coarser one. -/
def wholeZoom (z : Rat) (r : Doc.Rotation) (box : Box) : Rat :=
  if View.tiled Budget.ceilings.pagePixels z r box then View.backdropZoom backdropPixels z r box else z

/-- Page `p` is shown in tiles. -/
def Part.tiled (c : Part) (p : Nat) : Bool :=
  match c.whole[p]?, c.zooms[p]? with
  | some w, some z => w < z
  | _, _ => false

/-- **A page is laid out larger than the largest image exactly if it is in tiles.** -/
theorem tiled_size (z : Rat) (r : Doc.Rotation) (box : Box) :
    Budget.ceilings.pagePixels < (pageSize z r box).1 * (pageSize z r box).2 ↔
      View.tiled Budget.ceilings.pagePixels z r box = true := by
  unfold pageSize
  split
  · rename_i h
    simp [View.tiled]
  · rename_i h
    refine ⟨fun big => absurd ?_ h, fun t => absurd t h⟩
    refine decide_eq_true (Nat.lt_of_lt_of_le big (Nat.mul_le_mul ?_ ?_)) <;> exact Nat.min_le_right _ _

/-- A page that is not in tiles is asked for at its zoom. -/
theorem wholeZoom_untiled {z : Rat} {r : Doc.Rotation} {box : Box}
    (h : View.tiled Budget.ceilings.pagePixels z r box = false) : wholeZoom z r box = z := by
  simp [wholeZoom, h]

/-! ### Places -/

/-- The rows: the shown spread, or all spreads. -/
def Part.rows (c : Part) (n : Nat) : List (List Nat) :=
  match c.mode with
  | .page => [View.spreadPages c.spread n (View.spreadOf c.spread c.shown)]
  | .vertical => View.spreads c.spread n

/-- Keeps the scroll position inside the region. -/
def Part.clamp (c : Part) : Part :=
  { c with left := min c.left (c.region.1 - c.port.1), top := min c.top (c.region.2 - c.port.2) }

/-- **The layout**, with the zoom chosen for page `basis`. The scroll position is only clamped. Images
and tiles stay if the zoom does; at another zoom images are shown scaled, and so are the tiles of the
zoom before if they covered the view (`sharp`; else those that are shown scaled already). -/
def Part.lay (c : Part) (o : Options) (pages : Array PageGeom) (basis : Nat) (sharp : Bool) : Part :=
  let c := { c with shown := basis, strip := (o.scale.edge (.ofPx barWidth)).toNat }
  let z := c.baseZoom o pages basis
  let rows := c.rows pages.size
  let sizes : Array (Nat × Nat) := pages.mapIdx fun p g =>
    if c.mode == .vertical || rows.any (·.contains p) then pageSize z (c.turn g) g.box else (0, 0)
  let place (h : Nat) := View.layoutRows sizes rows (c.view.1 - c.strip) h (c.mode == .page)
  let first := place c.view.2
  let port := (c.view.1 - c.strip,
    if first.2.1 ≤ c.view.1 - c.strip then c.view.2 else c.view.2 - c.strip)
  let (places, w, h) := if port.2 == c.view.2 then first else place port.2
  let places := if c.rtl && c.spread != .none then places.map (View.mirrorPlace w) else places
  let whole := pages.map fun g => wholeZoom z (c.turn g) g.box
  let t := { c with
    port, places, region := (w, h), whole, zooms := pages.map fun _ => z
    images := if c.images.size == pages.size then c.images else Array.replicate pages.size none }.clamp
  if t.zooms == c.zooms && whole == c.whole then t
  else
    { t with failed := [], unfinished := [], tiles := [], arrived := []
             before := if sharp || c.before.isEmpty then c.tiles.filterMap fun (k, t, i) => i.map (k, t, ·) else c.before }

/-! ### Which page -/

/-- **The current page** (0-based). Page by page: the shown one. Else the one that the viewer went to
while the view stays there (`Part.own`), else the one in the middle. -/
def Part.page (c : Part) : Nat :=
  let middle := (View.pageAt c.places (c.left + c.port.1 / 2) (c.top + c.port.2 / 2)).getD 0
  match c.mode, c.own with
  | .page, _ => c.shown
  | .vertical, some (p, top) => if top == c.top then p else middle
  | .vertical, none => middle

/-- The pages in view. -/
def Part.inView (c : Part) : List Nat := View.visiblePages c.places c.top (c.top + c.port.2)

/-! ### Points that stay where they are -/

/-- A point of a page and the point of the canvas where it is shown. -/
structure Anchor where
  /-- The page. -/
  page : Nat
  /-- The point in page space. -/
  pt : Pt
  /-- Where it is, from the left. -/
  x : Nat
  /-- Where it is, from the top. -/
  y : Nat

/-- What is shown at a point of the canvas: a point of the page there, or of the nearest one. -/
def Part.anchor (c : Part) (pages : Array PageGeom) (x y : Nat) : Option Anchor := do
  let p ← View.pageAt c.places (c.left + x) (c.top + y)
  let pl ← View.placeOf c.places p
  let g ← pages[p]?
  let z ← c.zooms[p]?
  guard (0 < z)
  return ⟨p, toPage z (c.turn g) g.box ⟨(c.left + x : Nat) - (pl.x : Rat), (c.top + y : Nat) - (pl.y : Rat)⟩, x, y⟩

/-- The scroll position that shows the anchor at its point of the canvas, before clamping. -/
def Part.placeAnchor (c : Part) (pages : Array PageGeom) (a : Anchor) : Option (Nat × Nat) := do
  let pl ← View.placeOf c.places a.page
  let g ← pages[a.page]?
  let z ← c.zooms[a.page]?
  let q := toScreen z (c.turn g) g.box a.pt
  return (nearest (q.x + pl.x - a.x), nearest (q.y + pl.y - a.y))

/-- Where a box of page `p` lies on the page's picture, as `Viewer.Slot.rect`: left, top, right, bottom in
pixels from the picture's corner. -/
def Part.boxOn (c : Part) (pages : Array PageGeom) (p : Nat) (b : Box) : Option (Rat × Rat × Rat × Rat) := do
  let g ← pages[p]?
  let z ← c.zooms[p]?
  let u := toScreen z (c.turn g) g.box ⟨b.llx, b.lly⟩
  let v := toScreen z (c.turn g) g.box ⟨b.urx, b.ury⟩
  return (min u.x v.x, min u.y v.y, max u.x v.x, max u.y v.y)

/-- The scroll position that shows a box of page `p`: along an axis where it is not all in view, its
middle goes to the middle (`Viewer.scrollToHit`). -/
def Part.showing (c : Part) (pages : Array PageGeom) (p : Nat) (b : Box) : Option (Nat × Nat) := do
  let pl ← View.placeOf c.places p
  let (x0, y0, x1, y1) ← c.boxOn pages p b
  let axis (now view origin : Nat) (lo hi : Rat) : Nat :=
    let (lo, hi) := (origin + lo, origin + hi)
    if lo < now || (now + view : Nat) < hi then nearest ((lo + hi) / 2 - (view : Rat) / 2) else now
  return (axis c.left c.port.1 pl.x x0 x1, axis c.top c.port.2 pl.y y0 y1)

/-- Scrolls so that the anchor is at its point of the canvas, as far as the region allows. -/
def Part.restore (c : Part) (pages : Array PageGeom) (a : Option Anchor) : Part :=
  match a.bind (c.placeAnchor pages) with
  | some (left, top) => { c with left, top }.clamp
  | none => c

/-- Rounding moves a point that can be shown by at most half a pixel. -/
theorem nearest_close {r : Rat} (h : 0 ≤ r) : r - 1 / 2 < nearest r ∧ (nearest r : Rat) ≤ r + 1 / 2 := by
  have lo := Rat.floor_le (r + 1 / 2)
  have hi := Rat.lt_floor_add_one (r + 1 / 2)
  have pos : 0 ≤ (r + 1 / 2).floor := Rat.le_floor_iff.mpr (by simp; grind)
  have cast : ((nearest r : Nat) : Rat) = ((r + 1 / 2).floor : Rat) := by
    unfold nearest
    rw [← Rat.intCast_natCast, Int.toNat_of_nonneg pos]
  rw [cast]
  constructor <;> grind

/-- A whole number of pixels is not rounded. -/
theorem nearest_nat (n : Nat) : nearest n = n := by
  have h : ((n : Rat) + 1 / 2).floor = n := by
    have lo : (n : Int) ≤ ((n : Rat) + 1 / 2).floor := Rat.le_floor_iff.mpr (by
      rw [Rat.intCast_natCast]; grind)
    have hi : ((n : Rat) + 1 / 2).floor < (n : Int) + 1 := Rat.floor_lt_iff.mpr (by
      rw [Rat.intCast_add, Rat.intCast_natCast]; simp; grind)
    omega
  simp [nearest, h]

/-- **An anchor put back into the same layout moves nothing** (C2, `toScreen_toPage`), wherever it is. -/
theorem Part.placeAnchor_anchor {c : Part} {pages : Array PageGeom} {x y : Nat} {a : Anchor}
    (h : c.anchor pages x y = some a) : c.placeAnchor pages a = some (c.left, c.top) := by
  simp only [Part.anchor, Option.bind_eq_bind, Option.bind_eq_some_iff, guard] at h
  obtain ⟨p, -, pl, hpl, g, hg, z, hz, u, hu, h⟩ := h
  split at hu
  · rename_i pos
    cases h
    simp only [Part.placeAnchor, hpl, hg, hz, Option.bind_eq_bind, Option.bind_some,
      toScreen_toPage pos, Option.pure_def, Option.some.injEq, Prod.mk.injEq]
    have e (a b : Nat) (r : Rat) : ((a + b : Nat) : Rat) - r + r - b = (a : Rat) := by
      simp only [Rat.natCast_add]; grind
    simp only [e, nearest_nat, and_self]
  · simp at hu

/-! ### Places in the history -/

/-- Where the view will be when all scrolling that is owed has been drawn. -/
def Part.goal (c : Part) : Nat × Nat :=
  let t := { c with left := (c.left + c.owed.1).toNat, top := (c.top + c.owed.2).toNat }.clamp
  (t.left, t.top)

/-- Where the view is now. -/
def Part.loc (c : Part) : Links.Loc := ⟨c.page, (c.left : Rat) / c.region.1, (c.top : Rat) / c.region.2⟩

/-- **Back returns to the same pixel** as long as the layout is the same. -/
theorem nearest_fraction {n r : Nat} (h : 0 < r) : nearest ((n : Rat) / r * r) = n := by
  have : (r : Rat) ≠ 0 := by exact_mod_cast Nat.pos_iff_ne_zero.mp h
  rw [Rat.div_mul_cancel this, nearest_nat]

end LeanPdf.Shell.Gui.Canvas
