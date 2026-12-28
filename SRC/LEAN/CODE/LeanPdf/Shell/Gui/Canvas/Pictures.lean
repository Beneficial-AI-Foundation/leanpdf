import LeanPdf.Shell.Gui.Canvas.Layout
import LeanPdf.Shell.Gui.Model

/-!
# The canvas: images and tiles (task 30.11)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; Decisions 16.8 and 16.12 of the Tk viewer. Pure.
A page of at most `Budget.ceilings.pagePixels` is one image. A larger one is a coarse image of the whole
page (`Part.whole`) and over it tiles of `View.tileSide` pixels at the real zoom. Which tiles, in which
order and how many is `View.viewTiles`, so its theorems hold for `Part.wantedTiles`: they fit the budget
(`View.viewTiles_fit`), those in view come first (`View.viewTiles_visible`), and each lies in its page
(`View.viewTiles_mem` with `View.tilesFor_inside`).

A late answer is dropped twice: `Work` knows its number no more (`Gui.late_answer_dropped`), and
`Canvas.answer` takes only the key that it would ask for now.
-/

namespace LeanPdf.Shell.Gui.Canvas

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- What the image of the whole page `p` is asked for by, in generation `gen`. -/
def Part.key (c : Part) (gen p : Nat) : View.Key :=
  { gen, page := p, zoom := c.whole[p]?.getD 1, rot := c.rot }

/-- What the tiles of page `p` are asked for by. -/
def Part.tileKey (c : Part) (gen p : Nat) : View.Key :=
  { gen, page := p, zoom := c.zooms[p]?.getD 1, rot := c.rot }

/-- The image of the page is there: at its zoom, or for a page in tiles at least as fine as needed. -/
def Part.pictured (c : Part) (p : Nat) : Bool :=
  match c.images[p]?.join, c.whole[p]? with
  | some i, some z => i.zoom == z || c.tiled p && z < i.zoom
  | _, _ => false

/-! ### Tiles -/

/-- What the tiles of a view may cost, in the measure of `View.tileCost`, as in the Tk viewer. The pixels
themselves take a quarter of it. -/
def tileBudget : Nat := Budget.ceilings.photoPoolBytes - Budget.ceilings.thumbReserve

/-- Most requests for tiles at a time. -/
def tileJobs : Nat := 8

/-- The pages in view that are shown in tiles, the current one first. -/
def Part.tiledPages (c : Part) : List View.TiledPage :=
  let view := c.inView.filter c.tiled
  (view.filter (· == c.page) ++ view.filter (· != c.page)).filterMap fun p =>
    (View.placeOf c.places p).map fun pl =>
      ⟨p, pl.w, pl.h, View.pageBand pl c.left c.top c.port.1 c.port.2⟩

/-- **The tiles of the view**: those in view, then a ring around them, as many as the budget allows. -/
def Part.wantedTiles (c : Part) : List (Nat × View.Tile) := View.viewTiles c.tiledPages tileBudget

/-- One of these answers is for tile `t` of page `p`. -/
def answered (tiles : List (View.Key × View.Tile × Option LeanGtk.Image)) (p : Nat) (t : View.Tile) : Bool :=
  tiles.any fun (k, u, _) => k.page == p && u.col == t.col && u.row == t.row

/-- Tile `t` of page `p` has been answered and is shown. -/
def Part.hasTile (c : Part) (p : Nat) (t : View.Tile) : Bool := answered c.tiles p t

/-- Shows the tiles that have arrived. -/
def Part.absorb (c : Part) : Part := { c with tiles := c.arrived ++ c.tiles, arrived := [] }

/-- **Nothing coarse or old is in view.** -/
def Part.sharp (c : Part) : Bool :=
  (c.inView.all fun p => c.tiled p || c.pictured p || c.failed.contains p) &&
    (View.viewVisible c.tiledPages).all fun (p, t) => c.hasTile p t

/-- `Part.lay`, which keeps what is shown until the new pictures come. -/
def Part.arrange (c : Part) (o : Options) (pages : Array PageGeom) (basis : Nat) : Part :=
  c.lay o pages basis c.sharp

/-- The pages have changed but not their size: all pictures are asked for again and shown until then. -/
def Part.stale (c : Part) : Part :=
  { c with
    images := c.images.map (·.map ({ · with zoom := 0 })), failed := [], unfinished := [], tiles := [], arrived := []
    before := if c.sharp || c.before.isEmpty then c.tiles.filterMap fun (k, t, i) => i.map (k, t, ·)
      else c.before }

/-! ### What the canvas wants from the worker -/

/-- The pages whose images the view needs: those in view, one before and one after
(`View.wantedPages`); page by page, the spreads before and after. -/
def Part.wantedPages (c : Part) (n : Nat) : List Nat :=
  match c.mode with
  | .vertical => View.wantedPages c.places c.top (c.top + c.port.2)
  | .page =>
    let at' (p : Nat) := View.spreadPages c.spread n (View.spreadOf c.spread p)
    (at' c.shown ++ at' (View.nextPage c.spread n c.shown) ++ at' (View.prevPage c.spread c.shown)).eraseDups

/-- How many pages before and after those in view keep their images: 3, or fewer when the pages are so
large that twice as many would hold more than 2²⁶ pixels (256 MiB). At least 1, as `View.wantedPages`
asks for one. -/
def Part.reach (c : Part) : Nat :=
  let largest := c.places.foldl (fun n p => max n (p.w * p.h)) 1
  max 1 (min 3 ((1 <<< 25) / largest))

/-- Page `p` is at most `Part.reach` pages before or after those in view. -/
def Part.near (c : Part) (p : Nat) : Bool :=
  match c.inView.head?, c.inView.getLast? with
  | some lo, some hi => lo ≤ p + c.reach && p ≤ hi + c.reach
  | _, _ => false

/-- **A page that was asked for in advance is still waited for** although the view does not want it any more: its image
would be kept if it was there (`Part.prune`), and nothing in view is missing. A reader who turns back would otherwise ask
for it again and again, and each time a slow one is given up the worker is ended (`Worker.ClientApp.Session.abortCheck`). -/
def Part.lingers (c : Part) (p : Nat) : Bool := c.near p && c.sharp

/-- Drops the images of pages far from the view (`Part.near`) and the tiles the view does not want. Only
the turn that takes new ones calls it. -/
def Part.prune (c : Part) (n : Nat) : Part :=
  if c.inView.isEmpty then c else
    let pages := c.wantedPages n
    let tiles := c.wantedTiles
    { c with
      images := c.images.mapIdx fun i x => if !c.near i && !pages.contains i then none else x
      tiles := c.tiles.filter fun (k, t, _) => tiles.contains (k.page, t) }

/-- The requests for page images: what to drop and what to ask for. The pages in view first; the others
wait behind the tiles, if there are any. -/
def pageWants (s : State) (c : Part) (behind : Bool) : List Gui.Msg :=
  let inView := c.inView
  let wanted := c.wantedPages s.pages.size
  let missing (p : Nat) : Bool := !c.pictured p && !c.failed.contains p
  let needed (p : Nat) : Bool := wanted.contains p && missing p
  let asked := s.work.pending.filterMap fun p => match p.want with
    | .page k => some (k, p.prio)
    | _ => none
  let drops := asked.filterMap fun (k, _) =>
    if missing k.page && k == c.key s.gen k.page && (wanted.contains k.page || c.lingers k.page) then none
    else some (.work (.drop (.page k)))
  let asks := (inView ++ wanted.filter (!inView.contains ·)).filterMap fun p =>
    let k := c.key s.gen p
    let prio := if inView.contains p then 0 else if behind then 3 else 1
    if !needed p || asked.any fun (k', prio') => k' == k && prio' ≤ prio then none
    else some (.work (.ask (.page k) prio))
  drops ++ asks

/-- The requests for tiles: those in view with priority 1, the ring with 2, `tileJobs` at a time. Never 0:
a request of priority 0 may stop another one that runs. -/
def tileWants (s : State) (c : Part) : List Gui.Msg :=
  let visible := (View.viewVisible c.tiledPages).length
  let missing := (c.wantedTiles.zipIdx.map fun ((p, t), i) => (p, t, if i < visible then 1 else 2)).filter
    fun (p, t, _) => !c.hasTile p t && !answered c.arrived p t
  let asked := s.work.pending.filterMap fun p => match p.want with
    | .tile k t => some (k, t, p.prio)
    | _ => none
  let (keep, drops) := asked.partition fun (k, t, _) =>
    k == c.tileKey s.gen k.page && missing.any fun (p, u, _) => p == k.page && u == t
  let isAsked (p : Nat) (t : View.Tile) := keep.any fun (k, u, _) => k.page == p && u == t
  let raise := missing.filter fun (p, t, prio) =>
    keep.any fun (k, u, prio') => k.page == p && u == t && prio < prio'
  let new := (missing.filter fun (p, t, _) => !isAsked p t).take (tileJobs - keep.length)
  (drops.map fun (k, t, _) => .work (.drop (.tile k t))) ++
    (raise ++ new).map fun (p, t, prio) => .work (.ask (.tile (c.tileKey s.gen p) t) prio)

/-- **The end of every change**: asks for the pictures that the view needs and drops the requests for
those that it does not need any more. Nothing is asked for while the side bar may still open with the document. -/
def settle (s : State) (c : Part) : Step Part :=
  if s.side.opening.holds c.view then .same c else
  let c := if !c.before.isEmpty && c.sharp then { c with before := [] } else c
  let tiles := tileWants s c
  { part := c, send := pageWants s c (!c.tiledPages.isEmpty) ++ tiles }

/-- Every tile that the canvas keeps room for fits the budget, however large the pages and the view. -/
theorem Part.wantedTiles_fit (c : Part) : (c.wantedTiles.map View.tileCost).sum ≤ tileBudget :=
  View.viewTiles_fit _ _

/-- If the tiles in view fit the budget, all of them are wanted, before any other. -/
theorem Part.wantedTiles_visible {c : Part}
    (h : ((View.viewVisible c.tiledPages).map View.tileCost).sum ≤ tileBudget) :
    View.viewVisible c.tiledPages <+: c.wantedTiles :=
  View.viewTiles_visible h

end LeanPdf.Shell.Gui.Canvas
