import LeanPdf.Shell.Gui.Canvas.Draw
import LeanPdf.Shell.Gui.OpenSettings

/-!
# The canvas: what it does (tasks 30.9, 30.10b, 30.11)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §2.3 and §8; the hooks of `Gui/Model.lean`. Pure.
Only row 30.11 edits this file and those of `Gui/Canvas/`: `State` (the part and its messages), `Layout`
(where the pages lie, points that stay), `Pictures` (images and tiles), `Bars` (scrollbars), `Draw`.

What the canvas does is what the page area of the Tk viewer does, by the same functions of `App/View.lean`,
`App/Links.lean` and `App/Toolbar/Model.lean`: the wheel is `View.wheelStep` (nothing is swallowed, a push
past the edge turns the page), the zoom steps are `View.stepInZ` and `View.stepOutZ` (always strictly
larger or smaller), next and previous are `View.nextPage` and `View.prevPage`, Back and Forward are
`Links.History` (`History.back_push`).

Every change ends in `settle`, which compares the pictures that the view needs with those that are there
or asked for. At most one step of a scroll is drawn every `stepNs`, except on macOS (`Options.pauses`).
-/

namespace LeanPdf.Shell.Gui.Canvas

open LeanPdf LeanPdf.Core LeanPdf.Core.Raster.Geom LeanPdf.Shell.App

/-! ### Scrolling -/

/-- The step is drawn, and the next one waits (`Part.pacing`). The pause begins when the frame has been
painted: a timer without delay is handled after it. -/
def paced (r : Step Part) : Step Part :=
  { r with part := { r.part with pacing := true }, cmds := .after 0 (.canvas .drawn) :: r.cmds }

/-- Scrolls by device pixels; no work when nothing moves. The first step is drawn at once, further ones
at most every `stepNs`, or at once too without `Options.pauses`. -/
def scroll (s : State) (c : Part) (dx dy : Int) : Step Part :=
  if c.pacing && s.opts.pauses then .same { c with owed := (c.owed.1 + dx, c.owed.2 + dy) }
  else
    let t := { c with left := (c.left + dx).toNat, top := (c.top + dy).toNat }.clamp
    if t.left == c.left && t.top == c.top then .same c
    else if s.opts.pauses then paced (settle s t) else settle s t

/-- Scrolls to a position. -/
def scrollTo (s : State) (c : Part) (left top : Nat) : Step Part :=
  if c.pacing && s.opts.pauses then .same { c with owed := (left - c.left, top - c.top) }
  else scroll s c (left - c.left) (top - c.top)

/-- One press of an arrow key: a tenth of the view, as in the Tk viewer. -/
def Part.notch (c : Part) : Axis → Int
  | .x => max 1 (c.port.1 / 10 : Nat)
  | .y => max 1 (c.port.2 / 10 : Nat)

/-- Nine tenths of the view: Page Down, and a press on the trough of a scrollbar. -/
def Part.screen (c : Part) : Axis → Int
  | .x => max 1 (c.port.1 * 9 / 10 : Nat)
  | .y => max 1 (c.port.2 * 9 / 10 : Nat)

/-- Scrolls along an axis. -/
def scrollAlong (s : State) (c : Part) (a : Axis) (d : Int) : Step Part :=
  if a == .x then scroll s c d 0 else scroll s c 0 d

/-! ### Going to a page, history -/

/-- Shows page `p` from its top, or down to its bottom. -/
def goTo (s : State) (c : Part) (p : Nat) (bottom : Bool := false) : Step Part :=
  let c := if c.mode == .page then c.arrange s.opts s.pages p else c
  match View.placeOf c.places p with
  | none => .same c
  | some pl =>
    let top := match c.mode, bottom with
      | .page, false => 0
      | .page, true => c.region.2
      | .vertical, false => View.topFor pl
      | .vertical, true => View.bottomFor pl c.port.2
    let t := { c with top, owed := (0, 0), wheel := {} }.clamp
    settle s { t with own := some (p, t.top) }

/-- Shows page `p`, or stays if it is the current one, as `Viewer.goTo`. -/
def turnTo (s : State) (c : Part) (p : Nat) (bottom : Bool := false) : Step Part :=
  if p == c.page then .same c else goTo s c p bottom

/-- The next page or spread. -/
def Part.next (c : Part) (n : Nat) : Nat := View.nextPage c.spread n c.page

/-- The previous page or spread. -/
def Part.prev (c : Part) : Nat := View.prevPage c.spread c.page

/-- Shows page `p` at scroll position `at'`, which may depend on the layout with that page. -/
def Part.showAt (c : Part) (s : State) (p : Nat) (at' : Part → Option (Nat × Nat)) : Part :=
  let c := if c.mode == .page then c.arrange s.opts s.pages p else c
  let (left, top) := (at' c).getD (c.left, c.top)
  let t := { c with left, top, owed := (0, 0), wheel := {} }.clamp
  { t with own := some (p, t.top) }

/-- The scroll position for a destination, as `Viewer.ScrollTo.dest`: a coordinate that it leaves open
is the page's left or top edge. -/
def Part.target (c : Part) (pages : Array PageGeom) (j : Links.Jump) : Option (Nat × Nat) := do
  let g ← pages[j.page]?
  c.placeAnchor pages ⟨j.page, ⟨j.left.getD g.box.llx, j.top.getD g.box.ury⟩, 0, 0⟩

/-- A jump: the place before it goes to the history, as `Viewer.jumpTo`. -/
def jump (s : State) (c : Part) (j : Links.Jump) : Step Part :=
  if s.pages.size ≤ j.page then .say c s!"destination page {j.page + 1} is not in the document"
  else settle s (({ c with history := c.history.push c.loc }).showAt s j.page (·.target s.pages j))

/-- A move in the history. -/
def revisit (s : State) (c : Part) (to : Option (Links.Loc × Links.History)) (none' : String) : Step Part :=
  match to with
  | none => .say c none'
  | some (l, history) => settle s (({ c with history }).showAt s l.page fun c =>
      some (nearest (l.x * c.region.1), nearest (l.y * c.region.2)))

/-- Goes somewhere. -/
def go (s : State) (c : Part) (g : Go) : Step Part :=
  if s.pages.isEmpty then .same c
  else match g with
  | .next => turnTo s c (c.next s.pages.size)
  | .prev => turnTo s c c.prev
  | .prevEnd => turnTo s c c.prev true
  | .first => goTo s c 0
  | .last => turnTo s c (s.pages.size - 1)
  | .page p => jump s c ⟨p, none, none⟩
  | .jump j => jump s c j
  | .back => revisit s c (c.history.goBack c.loc) "nothing to go back to"
  | .forward => revisit s c (c.history.goForward c.loc) "nothing to go forward to"

/-! ### The wheel -/

/-- The wheel along one axis (`View.wheelStep`), from where the view will be. lean-gtk gives 48 logical
pixels for a notch, which scrolls a tenth of the view (`View.wheelPixels`); on macOS it gives the pixels
of the trackpad. The time is always 0: `Msg.rested` forgets the state after a pause. -/
def Part.wheelAlong (c : Part) (o : Options) (a : Axis) (d : LeanGtk.Len) : View.Wheel × View.WheelAct :=
  let (w, view, region, top) := match a with
    | .x => (c.wheel.x, c.port.1, c.region.1, c.goal.1)
    | .y => (c.wheel.y, c.port.2, c.region.2, c.goal.2)
  let (kind, px) := if o.platform == .aqua then (View.WheelKind.pixel, d.toRat * o.scale.factor)
    else (.notch, d.toRat * view / 480)
  View.wheelStep w 0 px (a == .y && c.mode == .page) top view region
    (View.wheelThreshold kind view (region - view))

/-- The wheel or a trackpad moved, along both axes at once. -/
def wheel (s : State) (c : Part) (d : LeanGtk.Point) : Step Part :=
  if s.pages.isEmpty then .same c
  else
    let d := if c.shift && d.x == 0 then ⟨d.y, 0⟩ else d
    let (x, ax) := c.wheelAlong s.opts .x d.x
    let (y, ay) := c.wheelAlong s.opts .y d.y
    let c := { c with wheel := ⟨x, y⟩ }
    let turn (q : Nat) (bottom : Bool) : Step Part :=
      if q == c.page then .same { c with wheel := ⟨x, { y with acc := 0 }⟩ }
      else
        let r := goTo s c q bottom
        { r with part := { r.part with wheel := ⟨x, y⟩ } }
    let place (act : View.WheelAct) (now : Nat) : Nat := match act with
      | .scrollTo p => p
      | _ => now
    let r := match ay with
      | .next => turn (c.next s.pages.size) false
      | .prev => turn c.prev true
      | _ => scrollTo s c (place ax c.goal.1) (place ay c.goal.2)
    if r.part.wheel == {} then r
    else if r.part.resting then { r with part := { r.part with wheeled := true } }
    else { r with part := { r.part with resting := true, wheeled := false }
                  cmds := r.cmds ++ [.after (View.wheelGapMs * 1000000) (.canvas .rested)] }

/-! ### Zoom, rotation, layout -/

/-- Lays the pages out for a changed `c'`, and keeps the point of the document that `c` shows at
`(x, y)` in its place. -/
def anchored (s : State) (c c' : Part) (x y : Nat) : Step Part :=
  let a := c.anchor s.pages x y
  settle s ((({ c' with owed := (0, 0), wheel := {} }).arrange s.opts s.pages c.page).restore s.pages a)

/-- The point that a zoom keeps: the given one, else the middle of the pages. -/
def Part.pivot (c : Part) (o : Options) (at? : Option LeanGtk.Point) : Nat × Nat :=
  match at? with
  | some p => (min c.port.1 (device o p).1.toNat, min c.port.2 (device o p).2.toNat)
  | none => (c.port.1 / 2, c.port.2 / 2)

/-- Changes the zoom. -/
def setZoom (s : State) (c : Part) (choice : Toolbar.ZoomChoice) (at? : Option LeanGtk.Point) : Step Part :=
  let (x, y) := c.pivot s.opts at?
  anchored s c { c with choice } x y

/-- The zoom that the zoom steps start from: the fixed one, or the one that a fit gave. -/
def Part.current (c : Part) (o : Options) : Rat :=
  match c.choice.mode with
  | some (.scale p) => View.pctZoom p o.scaling
  | _ => c.zooms[c.page]?.getD 1

/-- **A pinch**: the zoom follows the fingers, about the place of the pointer, within the zoom steps. -/
def pinch (s : State) (c : Part) (e : LeanGtk.MagnifyEvent) : Step Part :=
  if s.pages.isEmpty then .same c
  else
    let pct (p : Nat) : Rat := View.pctZoom p s.opts.scaling
    let now := ((if e.phase == .began then none else c.pinching).getD (c.current s.opts))
    let next := e.zoom now (pct View.minPct) (pct View.maxPct)
    let c := { c with pinching := if e.phase.last then none else some next }
    let choice : Toolbar.ZoomChoice := .pct (max View.minPct (min View.maxPct (View.zoomPct next s.opts.scaling)))
    if e.change == 0 || c.choice == choice then .same c else setZoom s c choice (some e.position)

/-- Another arrangement of the pages: the current page stays, from its top, as `Viewer.setViewMode`. -/
def setView (s : State) (c : Part) (mode : View.ScrollMode) (spread : View.SpreadMode) : Step Part :=
  if mode == c.mode && spread == c.spread then .same c
  else
    let p := c.page
    goTo s (({ c with mode, spread }).arrange s.opts s.pages p) p

/-- Turns the pages; what is in the middle stays there. -/
def rotate (s : State) (c : Part) (clockwise : Bool) : Step Part :=
  let turned := { c with
    rot := if clockwise then View.rotCw c.rot else View.rotCcw c.rot
    images := c.images.map fun _ => none, tiles := [], arrived := [], before := [], failed := [], unfinished := [] }
  anchored s c turned (c.port.1 / 2) (c.port.2 / 2)

/-- What is in view now. -/
def Part.staying (c : Part) (pages : Array PageGeom) : Stay :=
  let p := c.page
  { page := p
    middle := c.anchor pages (c.port.1 / 2) (c.port.2 / 2)
    start := c.top == 0
    there := match c.own, View.placeOf c.places p with
      | some (_, top), some pl => top == c.top && c.mode == View.ScrollMode.vertical && c.top == View.topFor pl
      | _, _ => false
    own := c.own.any fun (own : Nat × Nat) => own.2 == c.top }

/-- **The canvas has another size or scale**: a page the viewer went to is shown from its top as before, the start
of the document stays, else what was in the middle is there again. The place at which the document asked to be
opened is shown again at the top: the bars that it hides and the panel that it opens change the size at once. -/
def keep (s : State) (c : Part) (view : Nat × Nat) (stay : Stay) : Step Part :=
  let p := stay.page
  let t := ({ c with view, owed := (0, 0) }).arrange s.opts s.pages p
  if let some j := stay.target then
    let r := settle s (t.showAt s j.page (·.target s.pages j))
    { r with part := { r.part with stay := some stay } }
  else
  let u := t.restore s.pages (stay.middle.map fun a => { a with x := t.port.1 / 2, y := t.port.2 / 2 })
  let u := if stay.start then { u with top := 0 } else u
  let r := if stay.there then goTo s u p else settle s { u with own := if stay.own then some (p, u.top) else none }
  { r with part := { r.part with stay := some stay } }

/-- The canvas has another size. -/
def resize (s : State) (c : Part) (view : Nat × Nat) : Step Part :=
  keep s c view ((c.stay.filter (·.target.isSome)).getD (c.staying s.pages))

/-- **The window has another scale.** Pages and tiles are asked for at the new zoom; until they are there the old
ones are shown stretched, and an answer for the old zoom is dropped (`answer`). A scrollbar that is held lets
go. -/
def rescale (s : State) (c : Part) (view : Nat × Nat) : Step Part :=
  let held := match c.held with
    | some (.thumb ..) => some .other
    | h => h
  let aiming := c.aiming.map fun _ => ⟨s.opts.logical view.1, s.opts.logical view.2⟩
  keep s { c with held, aiming } view (c.stay.getD (c.staying s.pages))

/-! ### The scrollbars -/

/-- The primary button is pressed at a point, or the pointer moves there while it is held. -/
def point (s : State) (c : Part) (p : LeanGtk.Point) : Step Part :=
  let (x, y) := device s.opts p
  match c.held with
  | some .other => .same c
  | some .pages => { part := c, send := [.dragged p] }
  | some (.thumb a grip) =>
    if a == .x then scrollTo s c (c.dragged .x grip x) c.goal.2
    else scrollTo s c c.goal.1 (c.dragged .y grip y)
  | none => match c.press x y with
    | .pages => .same { c with held := some (if c.onPages s.opts p then .pages else .other) }
    | .grab a grip => .same { c with held := some (.thumb a grip) }
    | .turn a forward =>
      scrollAlong s { c with held := some .other } a (if forward then c.screen a else -c.screen a)

/-! ### The wheel that zooms -/

/-- The zoom steps that waited, about this point. -/
def turned (c : Part) (p : LeanGtk.Point) : Step Part :=
  { part := { c with turns := 0 }
    send := List.replicate c.turns.natAbs (.canvas (.zoom (if 0 < c.turns then .larger (some p) else .smaller (some p)))) }

/-- The cells go away. A turn of the wheel that still waits for them is about the middle of its block. -/
def Part.unaimed (c : Part) (s : State) : Step Part :=
  let (x, y) := c.spot.getD (0, 0)
  let upTo (start : Nat) (length : LeanGtk.Len) := (start, min (start + blockSide) (length.units / 64).toNat)
  let size := c.aiming.getD ⟨s.opts.logical c.view.1, s.opts.logical c.view.2⟩
  turned { c with aiming := none, spot := none } (middleOf (upTo x size.w) (upTo y size.h))

/-- The pointer comes over a block of cells, or the wheel turns there. While a button is held the cells stay as they are,
because the press may be on one of them. -/
def aim (c : Part) (block : Nat × Nat) (turn : Int) : Step Part :=
  if c.aiming.isNone || c.held.isSome then .same c
  else .same { c with spot := some block, turns := c.turns + turn }

/-! ### The hooks -/

/-- Whether the message leaves the pages where they are (`Part.stay`). -/
def rests (c : Part) : Msg → Bool
  | .drawn | .holding .. | .aim .. | .aimed _ | .passed | .rested | .blurred | .released | .rescaled _ | .resized _ | .settle | .bars _ => true
  | .step => c.owed == (0, 0)
  | _ => false

/-- A message of the canvas. -/
def update (m : Msg) (s : State) : Step Part :=
  let c := if rests s.canvas m then s.canvas else { s.canvas with stay := none }
  match m with
  | .go g => go s c g
  | .wheel d => wheel s c d
  | .scroll dx dy => scroll s c dx dy
  | .reveal p box =>
    if s.pages.size ≤ p then .same c
    else
      -- What is owed is scrolled first: the box may be in view then.
      let (left, top) := c.goal
      settle s (({ c with left, top, owed := (0, 0) }).showAt s p (·.showing s.pages p box))
  | .point p => point s c p
  | .holding zoom shift =>
    let size : LeanGtk.Size := ⟨s.opts.logical c.view.1, s.opts.logical c.view.2⟩
    let c := { c with shift, zoomKey := zoom }
    if c.held.isSome then .same c
    else if zoom && !s.pages.isEmpty then .same { c with aiming := some size }
    else c.unaimed s
  | .aim block turn => aim c block turn
  | .aimed p => turned c p
  | .passed => .same c
  | .rested =>
    if c.wheeled then
      { part := { c with wheeled := false }
        cmds := [.after (View.wheelGapMs * 1000000) (.canvas .rested)] }
    else .same { c with wheel := {}, resting := false }
  | .blurred =>
    .same { c with held := none, aiming := none, spot := none, turns := 0, zoomKey := false, shift := false }
  | .drawn => { part := c, cmds := [.after stepNs (.canvas .step)] }
  | .step =>
    let r := scroll s { c.absorb with pacing := false, owed := (0, 0) } c.owed.1 c.owed.2
    if c.arrived.isEmpty || r.part.pacing then r else paced (settle s r.part)
  | .zoom (.larger p) => match View.stepInZ (c.current s.opts) s.opts.scaling with
    | some z => setZoom s c (.pct z) p
    | none => .same c
  | .zoom (.smaller p) => match View.stepOutZ (c.current s.opts) s.opts.scaling with
    | some z => setZoom s c (.pct z) p
    | none => .same c
  | .zoom (.choose z) => setZoom s c z none
  | .pinch e => pinch s c e
  | .rotate clockwise => rotate s c clockwise
  | .scrollMode m => setView s c m c.spread
  | .spread m => setView s c c.mode m
  | .released =>
    let c := { c with clicks := c.clicks + 1, held := none }
    if c.zoomKey then .same c else c.unaimed s
  | .resized view => resize s c view
  | .rescaled view => rescale s c view
  | .settle => settle s c
  | .bars shown => if c.bare == !shown then .same c else resize s { c with bare := !shown } c.view

/-- **A document opens**: as its open settings say, else in the view of the options with the automatic
zoom from the top (`OpenSettings.plan`; `Viewer.resetOpenView`, `Viewer.applyOpenSettings`). -/
def openView (s : State) : Part :=
  let c := s.canvas
  let blank : Part := { view := c.view, mode := s.opts.mode.1, spread := s.opts.mode.2, clicks := c.clicks,
                        held := c.held, pacing := c.pacing, resting := c.resting }
  match s.files.doc with
  | none => blank.arrange s.opts #[] 0
  | some doc =>
    let p := OpenSettings.plan s.opts doc
    let blank := { blank with mode := p.view.1, spread := p.view.2, rtl := p.rtl, choice := p.zoom, bare := p.hidden.scrollbars }
    match p.jump with
    | some j =>
      let c := (blank.arrange s.opts doc.pages j.page).showAt s j.page (·.target doc.pages j)
      { c with stay := some { c.staying doc.pages with target := some j } }
    | none => { blank.arrange s.opts doc.pages 0 with own := some (0, 0) }

/-- News: another document starts as it says, the same one after a save stays where it is; void images are
asked for again; when answers have come, pictures far from the view go. -/
def notice (n : Notice) (s : State) : Step Part :=
  let c := s.canvas
  match n with
  | .opened keepView =>
    if keepView then settle s ({ c with stay := none }.stale.arrange s.opts s.pages (min c.page (s.pages.size - 1)))
    else settle s (openView s)
  | .closed => settle s (openView s)
  | .layers | .preview => settle s c.stale
  | .delivered =>
    if c.pacing || c.arrived.isEmpty then settle s (c.prune s.pages.size)
    else paced (settle s (c.absorb.prune s.pages.size))
  | .scaled | .marks | .escaped => .same c

/-- The pixels of an answer. The renderer's pages are opaque (`Core.Raster.Clip`), so their bytes are
lean-gtk's premultiplied ones and need no conversion. The size must be that of the request, if one is
given. `none`: the request was given up. -/
def imageOf (a : Answer) (size : Option (Nat × Nat) := none) : Except (Option String) (LeanGtk.Image × Bool) :=
  match a.get fun | .image w h rgba complete => some (w, h, rgba, complete) | _ => none with
  | .error why => .error why
  | .ok (w, h, rgba, complete) =>
    if ok : rgba.size = 4 * w * h then
      if size.all (· == (w, h)) then .ok (⟨w, h, rgba, ok⟩, complete)
      else .error (some "the worker sent an image of a wrong size")
    else .error (some "the worker sent an image of a wrong size")

/-- Remembers that page `p` is not complete, and says so once. -/
def noted (c : Part) (p : Nat) (complete : Bool) : Step Part :=
  if complete || c.unfinished.contains p then .same c
  else .say { c with unfinished := p :: c.unfinished } s!"page {p + 1} is not complete"

/-- What the status line says of a page without a picture, as in the Tk viewer. -/
def cannotText (p : Nat) (why : String) : String := s!"page {p + 1}: cannot render: {why}"

/-- **A page image or a tile, if it is still one that the canvas shows**: the key says for which
generation, zoom and rotation it was drawn. -/
def answer (w : Want) (a : Answer) (s : State) : Step Part :=
  let c := s.canvas
  match w with
  | .page k =>
    if k != c.key s.gen k.page then .same c
    else match imageOf a with
      | .ok (image, complete) =>
        noted { c with images := c.images.setIfInBounds k.page (some ⟨image, k.zoom⟩) } k.page complete
      | .error (some why) => .say { c with failed := k.page :: c.failed } (cannotText k.page why)
      | .error none => .same c
  | .tile k t =>
    if k != c.tileKey s.gen k.page || !c.tiled k.page || c.hasTile k.page t || answered c.arrived k.page t then .same c
    else match imageOf a (some (t.w, t.h)) with
      | .ok (image, complete) => noted { c with arrived := (k, t, some image) :: c.arrived } k.page complete
      | .error (some why) => .say { c with arrived := (k, t, none) :: c.arrived } (cannotText k.page why)
      | .error none => .same c
  | _ => .same c

/-- The keys that scroll: arrows, Page Up and Down, Space and Backspace, Home and End, without Control or
Alt. At the edge of the document or of the page they turn the page, as `::leanpdf::step` in the Tk
viewer. -/
def key (k : LeanGtk.KeyEvent) (_ : Option LeanGtk.UserActivation) (s : State) : Option (Step Part) :=
  let c := { s.canvas with stay := none }
  let step (a : Axis) (forward : Bool) (d : Int) : Option (Step Part) :=
    let (now, last) := match a with
      | .x => (c.goal.1, c.region.1 - c.port.1)
      | .y => (c.goal.2, c.region.2 - c.port.2)
    some <| if forward then (if last ≤ now then go s c .next else scrollAlong s c a d)
      else if now == 0 then go s c (if a == .y then .prevEnd else .prev)
      else scrollAlong s c a (-d)
  if k.modifiers.control || k.modifiers.alt || k.modifiers.meta || s.pages.isEmpty then none
  else match k.logical with
    | .down => step .y true (c.notch .y)
    | .up => step .y false (c.notch .y)
    | .right => step .x true (c.notch .x)
    | .left => step .x false (c.notch .x)
    | .pageDown => step .y true (c.screen .y)
    | .pageUp | .backspace => step .y false (c.screen .y)
    | .space => step .y (!k.modifiers.shift) (c.screen .y)
    | .home => some (go s c .first)
    | .end => some (go s c .last)
    | _ => none

/-- What a key event says of the keys that change what the wheel does: Control (on macOS Command) and
Shift. -/
def holding (o : Options) (k : LeanGtk.KeyEvent) : Msg :=
  let zoomKey : LeanGtk.LogicalKey := if o.platform == .aqua then .meta else .control
  let m := k.modifiers
  .holding (if k.logical == zoomKey then k.down else if o.platform == .aqua then m.meta else m.control)
    (if k.logical == .shift then k.down else m.shift)

/-- The canvas listens to the keys that change what the wheel does, and to the loss of the focus, after
which nobody reports their release. `.window .mapped` changes nothing. -/
def subscriptions (s : State) : List (LeanGtk.Sub Gui.Msg) :=
  [.rawKeys fun k => .canvas (holding s.opts k),
   .windowEvents fun
    | .focus false => .canvas .blurred
    | _ => .window .mapped]

end LeanPdf.Shell.Gui.Canvas
