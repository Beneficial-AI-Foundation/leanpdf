import LeanPdf.Shell.Gui.Model
import LeanGtk.View.Basic

/-!
# The canvas: what it does and how it looks (tasks 30.9, 30.10b, 30.11)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §2.3 and §8; the hooks of `Gui/Model.lean`. Pure.
Only row 30.11 edits this file. So far: one continuous column that scrolls and zooms.

Every change ends in `settle`, which compares the pages in view with the images and the requests under
way, and says what the canvas wants now and what not any more.

**The speed of scrolling rests on the shape of the display list** (`draw`). lean-gtk's
`Graphics/Fast/PageShift.lean` moves the old picture and draws only the exposed strip when two frames
differ by a vertical shift of the same list of clipped, transformed images. Therefore

* a page without an image is a **1 × 1 white image** stretched over its place, not a rectangle;
* the list holds whole blocks of pages (`block`), not just those in view, so it rarely changes while
  the document scrolls;
* a turn that scrolls never drops an image (`Part.prune`);
* at most one step of a scroll is drawn every `stepNs`;
* the canvas is the only view in the window, and the grey around the pages is the window's background.
-/

namespace LeanPdf.Shell.Gui.Canvas

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-! ### Where things are -/

/-- Keeps the scroll position inside the region. -/
def Part.clamp (c : Part) : Part :=
  { c with left := min c.left (c.region.1 - c.view.1), top := min c.top (c.region.2 - c.view.2) }

/-- The zoom of page `g` under the choice, capped to `maxPagePixels`. -/
def Part.zoomOf (c : Part) (o : Options) (g : PageGeom) : Rat :=
  let (w, h) := View.boxSize g.rotate g.box
  (View.capZoom maxPagePixels (c.choice.zoom c.view.1 c.view.2 o.scaling w h) g.rotate g.box).1

/-- The point of the document at the middle of the canvas: a page and the place inside it as a
fraction of its height. -/
def Part.middle (c : Part) : Option (Nat × Rat) := do
  let y := c.top + c.view.2 / 2
  let p ← View.pageAt c.places (c.left + c.view.1 / 2) y
  let pl ← View.placeOf c.places p
  return (p, if pl.h == 0 then 0 else ((y : Int) - pl.y : Rat) / pl.h)

/-- **The current page** (0-based): the one the viewer went to while the view stays there (`Part.own`),
else the one in the middle. -/
def Part.page (c : Part) : Nat :=
  let middle := (c.middle.map (·.1)).getD 0
  match c.own with
  | some (p, top) => if top == c.top then p else middle
  | none => middle

/-- The pages in view. -/
def Part.inView (c : Part) : List Nat := View.visiblePages c.places c.top (c.top + c.view.2)

/-- Computes the places again after a new size, zoom or document, and keeps `Part.middle` in the
middle. If a page's zoom changed, all images are void. -/
def Part.relayout (c : Part) (o : Options) (pages : Array PageGeom) : Part :=
  let middle := c.middle
  let zooms := pages.map (c.zoomOf o)
  let sizes := (pages.zip zooms).map fun (g, z) => View.pixelSize z g.rotate g.box
  let (places, w, h) := View.layoutRows sizes ((List.range sizes.size).map ([·])) c.view.1 c.view.2 false
  let top := (do
    let (p, f) ← middle
    let pl ← View.placeOf places p
    return ((pl.y : Rat) + f * pl.h - (c.view.2 / 2 : Nat)).floor.toNat).getD c.top
  let t := { c with zooms, places, region := (w, h), top, left := (w - c.view.1) / 2 }.clamp
  if zooms == c.zooms then t
  else { t with images := Array.replicate pages.size none, failed := [], unfinished := [] }

/-! ### What the canvas wants from the worker -/

/-- How many pages before and after those in view keep their images: 3, or fewer when the pages are so
large that twice as many would hold more than 2²⁶ pixels (256 MiB). At least 1, as `View.wantedPages`
asks for one. -/
def Part.reach (c : Part) : Nat :=
  let largest := c.places.foldl (fun n p => max n (p.w * p.h)) 1
  max 1 (min 3 ((1 <<< 25) / largest))

/-- Drops the images of pages that are far from the view (`Part.reach`). Only the turn that takes new
images calls it, never a turn that scrolls: a page that loses its image changes the display list, and
lean-gtk would draw that frame whole instead of moving the last one. -/
def Part.prune (c : Part) : Part :=
  match c.inView.head?, c.inView.getLast? with
  | some lo, some hi =>
    { c with images := c.images.mapIdx fun i x =>
        if i + c.reach < lo || hi + c.reach < i then none else x }
  | _, _ => c

/-- The image of page `p` that the canvas would show now, in generation `gen`. -/
def Part.key (c : Part) (gen p : Nat) : View.Key :=
  { gen, page := p, zoom := c.zooms[p]?.getD 1, rot := c.rot }

/-- **The end of every change**: wants the images that the view needs (`View.wantedPages`: the pages in
view first, then one before and one after), and drops the wants it does not need any more. -/
def settle (s : State) (c : Part) : Step Part :=
  let inView := c.inView
  let wanted := View.wantedPages c.places c.top (c.top + c.view.2)
  let current (k : View.Key) : Bool := wanted.contains k.page && k == c.key s.gen k.page
  let open' : List (View.Key × Nat) := s.work.pending.filterMap fun p => match p.want with
    | .page k => some (k, p.prio)
    | _ => none
  let drops := open'.filterMap fun (k, _) => if current k then none else some (.work (.drop (.page k)))
  let asks := (inView ++ wanted.filter (!inView.contains ·)).filterMap fun p =>
    if (c.images[p]?.join).isSome || c.failed.contains p then none
    else
      let k := c.key s.gen p
      let prio := if inView.contains p then 0 else 1
      if open'.any fun (k', prio') => k' == k && prio' ≤ prio then none
      else some (.work (.ask (.page k) prio))
  { part := c, send := drops ++ asks }

/-! ### Scrolling, zoom, jumps -/

/-- Scrolls by device pixels; no work when nothing moves. The first step is drawn at once, further ones
at most every `stepNs`. -/
def scroll (s : State) (c : Part) (dx dy : Int) : Step Part :=
  if c.pacing then .same { c with owed := (c.owed.1 + dx, c.owed.2 + dy) }
  else
    let t := { c with left := (c.left + dx).toNat, top := (c.top + dy).toNat }.clamp
    if t.left == c.left && t.top == c.top then .same c
    else
      let r := settle s { t with pacing := true }
      { r with cmds := .after stepNs (.canvas .step) :: r.cmds }

/-- Changes the zoom. -/
def setZoom (s : State) (c : Part) (choice : Toolbar.ZoomChoice) : Step Part :=
  settle s ({ c with choice }.relayout s.opts s.pages)

/-- The zoom that the zoom steps start from: that of the page in the middle, as in the Tk viewer. -/
def Part.current (c : Part) (o : Options) : Rat :=
  match c.choice.mode, c.middle with
  | some (.scale p), _ => View.pctZoom p o.scaling
  | _, some (p, _) => c.zooms[p]?.getD 1
  | _, none => 1

/-- One notch of the wheel or an arrow key: a tenth of the view, as in the Tk viewer. -/
def Part.notch (c : Part) : Int := max 1 (c.view.2 / 10 : Nat)

/-- Shows page `p` with its top edge, or with its bottom edge, at that edge of the canvas. -/
def goTo (s : State) (c : Part) (p : Nat) (bottom : Bool := false) : Step Part :=
  match View.placeOf c.places p with
  | none => .same c
  | some pl =>
    let top := if bottom then pl.y + pl.h - c.view.2 else pl.y - View.margin
    let t := { c with top, owed := (0, 0) }.clamp
    settle s { t with own := some (p, t.top) }

/-- A jump. -/
def go (s : State) (c : Part) : Go → Step Part
  | .next => goTo s c (View.nextPage c.spread s.pages.size c.page)
  | .prev => goTo s c (View.prevPage c.spread c.page)
  | .prevEnd => goTo s c (View.prevPage c.spread c.page) true
  | .first => goTo s c 0
  | .last => goTo s c (s.pages.size - 1)
  | .page p => goTo s c p
  | .back => .notBuilt c "going back" "30.11"
  | .forward => .notBuilt c "going forward" "30.11"
  | .jump _ => .notBuilt c "going to the target of a link" "30.11"

/-! ### The hooks -/

/-- A message of the canvas. The zoom keeps the middle of the view; `at?` is for row 30.11. -/
def update (m : Msg) (s : State) : Step Part :=
  let c := s.canvas
  match m with
  | .go g => go s c g
  | .wheel d =>
    let step (l : LeanGtk.Len) : Int := l.units * c.notch / (48 * 64)
    scroll s c (step d.x) (step d.y)
  | .scroll dx dy => scroll s c dx dy
  | .step => scroll s { c with pacing := false, owed := (0, 0) } c.owed.1 c.owed.2
  | .zoom (.larger _) => match View.stepInZ (c.current s.opts) s.opts.scaling with
    | some p => setZoom s c (.pct p)
    | none => .same c
  | .zoom (.smaller _) => match View.stepOutZ (c.current s.opts) s.opts.scaling with
    | some p => setZoom s c (.pct p)
    | none => .same c
  | .zoom (.choose z) => setZoom s c z
  | .rotate _ => .notBuilt c "turning the pages" "30.11"
  | .scrollMode _ => .notBuilt c "another scroll mode" "30.11"
  | .spread _ => .notBuilt c "another arrangement of the pages" "30.11"
  | .released => .same { c with clicks := c.clicks + 1 }
  | .resized view => settle s ({ c with view }.relayout s.opts s.pages)

/-- News: another document starts at its top, the same one after a save stays where it is; voided images
are asked for again; when answers have come, images far from the view go. -/
def notice (n : Notice) (s : State) : Step Part :=
  let c := s.canvas
  let blank : Part := { view := c.view, choice := c.choice, mode := c.mode, spread := c.spread }
  match n with
  | .opened keepView =>
    let c := if keepView then { c with zooms := #[] } else blank
    settle s (c.relayout s.opts s.pages)
  | .closed => settle s blank
  | .layers | .preview => settle s { c with images := c.images.map fun _ => none, failed := [], unfinished := [] }
  | .delivered => settle s c.prune
  | .marks | .escaped => .same c

/-- A page image, if it is still the one that the canvas shows. The renderer's pages are opaque
(`Core.Raster.Clip`), so their bytes are lean-gtk's premultiplied ones and need no conversion. -/
def answer (w : Want) (a : Answer) (s : State) : Step Part :=
  let c := s.canvas
  match w with
  | .page k =>
    if k != c.key s.gen k.page then .same c
    else
      let failed (why : String) : Step Part := .say { c with failed := k.page :: c.failed } why
      match a.get fun | .image w h rgba complete => some (w, h, rgba, complete) | _ => none with
      | .ok (w, h, rgba, complete) =>
        if size : rgba.size = 4 * w * h then
          let c := { c with images := c.images.setIfInBounds k.page (some ⟨w, h, rgba, size⟩) }
          if complete then .same c
          else .say { c with unfinished := k.page :: c.unfinished } s!"page {k.page + 1} is not complete"
        else failed "the worker sent an image of a wrong size"
      | .error (some why) => failed why
      | .error none => .same c
  | _ => .notBuilt c "showing a tile" "30.11"

/-- The keys that scroll: arrows, Page Up and Down, Space, Home and End, without Control or Alt. -/
def key (k : LeanGtk.KeyEvent) (_ : Option LeanGtk.UserActivation) (s : State) : Option (Step Part) :=
  let c := s.canvas
  let page : Int := (c.view.2 * 9 / 10 : Nat)
  if k.modifiers.control || k.modifiers.alt || k.modifiers.meta then none
  else match k.logical with
    | .down => some (scroll s c 0 c.notch)
    | .up => some (scroll s c 0 (-c.notch))
    | .right => some (scroll s c c.notch 0)
    | .left => some (scroll s c (-c.notch) 0)
    | .pageDown => some (scroll s c 0 page)
    | .pageUp => some (scroll s c 0 (-page))
    | .space => some (scroll s c 0 (if k.modifiers.shift then -page else page))
    | .home => some (scroll s c 0 (-c.top))
    | .end => some (scroll s c 0 c.region.2)
    | _ => none

/-- Nothing yet: the wheel comes through the view. -/
def subscriptions (_ : State) : List (LeanGtk.Sub Gui.Msg) := []

/-! ### How it looks -/

open LeanGtk

/-- The colour around the pages, as in the Tk viewer's light theme. -/
def background : Rgba := .ofRgb 0xf0 0xf0 0xf4

/-- The paper of a page that has no image yet. -/
def sheet : Image := ⟨1, 1, ⟨#[255, 255, 255, 255]⟩, rfl⟩

/-- The display list holds the pages in blocks of this many. -/
def block : Nat := 32

/-- One page in its frame. -/
def paper (image : Option Image) (frame : IRect) : DisplayList :=
  .clip (.rect frame) <| match image with
    | some i => .transform ⟨1, 0, 0, 1, frame.x0, frame.y0⟩ (.image i .nearest)
    | none => .transform ⟨frame.x1 - frame.x0, 0, 0, frame.y1 - frame.y0, frame.x0, frame.y0⟩
        (.image sheet .nearest)

/-- What another area draws over page `p`, whose picture lies in the given frame (`Gui/View.lean`). -/
abbrev Layer := (p : Nat) → IRect → List DisplayList

/-- The pages of all blocks that reach into the view, each followed by its layers. -/
def draw (c : Part) (layers : Layer) (frame : IRect) : DisplayList :=
  let lo := (c.inView.head?.getD 0) / block * block
  let hi := ((c.inView.getLast?.getD 0) / block + 1) * block
  .container <| (c.places.extract lo hi).toList.flatMap fun p =>
    let x := frame.x0 + p.x - c.left
    let y := frame.y0 + p.y - c.top
    let at' : IRect := ⟨x, y, x + p.w, y + p.h⟩
    paper (c.images[p.page]?.join) at' :: layers p.page at'

/-- The canvas. As the only view of the window it fills it; beside other views it must be given its
size as `minimum`, because a custom view takes no more than that from a stack. -/
def view (c : Part) (layers : Layer := fun _ _ => []) (minimum : Size := ⟨.ofPx 1, .ofPx 1⟩) :
    LeanGtk.View Gui.Msg :=
  .emit {
    kind := .custom "PageCanvas"
    key := some (LeanGtk.Storable.encode c.clicks)
    props := {
      minimum, clipped := true,
      accessibilityLabel := some "Pages", accessibilityRole := some .image,
      draw := some fun frame _ _ => draw c layers frame }
    handlers := { onAdjust := some fun
      | .wheel d => some (.canvas (.wheel d))
      | _ => none } }

end LeanPdf.Shell.Gui.Canvas
