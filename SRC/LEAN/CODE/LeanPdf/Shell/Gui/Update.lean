import LeanPdf.Shell.Gui.Model

/-!
# What a message does (task 30.9)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. Every change of the state ends in
`settle`, which compares the pages in view with the images and the open requests, and asks for or
cancels renders.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- Keeps the scroll position inside the region. -/
def State.clamp (s : State) : State :=
  { s with left := min s.left (s.region.1 - s.view.1), top := min s.top (s.region.2 - s.view.2) }

/-- The zoom of page `g` under the choice, capped to `maxPagePixels`. -/
def State.zoomOf (s : State) (g : PageGeom) : Rat :=
  let (w, h) := View.boxSize g.rotate g.box
  (View.capZoom maxPagePixels (s.choice.zoom s.view.1 s.view.2 s.opts.scaling w h) g.rotate g.box).1

/-- The point of the document at the middle of the canvas: a page and the place inside it as a
fraction of its height. -/
def State.middle (s : State) : Option (Nat × Rat) := do
  let y := s.top + s.view.2 / 2
  let p ← View.pageAt s.places (s.left + s.view.1 / 2) y
  let pl ← View.placeOf s.places p
  return (p, if pl.h == 0 then 0 else ((y : Int) - pl.y : Rat) / pl.h)

/-- Computes the places again after a new size, zoom or document, and keeps `State.middle` in the
middle. If a page's zoom changed, all images and requests are void. -/
def State.relayout (s : State) : State × List Cmd :=
  let middle := s.middle
  let zooms := s.pages.map s.zoomOf
  let sizes := (s.pages.zip zooms).map fun (g, z) => View.pixelSize z g.rotate g.box
  let (places, w, h) := View.layoutRows sizes ((List.range sizes.size).map ([·])) s.view.1 s.view.2 false
  let top := (do
    let (p, f) ← middle
    let pl ← View.placeOf places p
    return ((pl.y : Rat) + f * pl.h - (s.view.2 / 2 : Nat)).floor.toNat).getD s.top
  let t := { s with zooms, places, region := (w, h), top, left := (w - s.view.1) / 2 }.clamp
  if zooms == s.zooms then (t, [])
  else
    ({ t with images := Array.replicate s.pages.size none, failed := [],
              pending := s.pending.filter (·.page.isNone) },
      s.pending.filterMap fun p => p.page.map fun _ => .app (.cancel p.serial))

/-- How many pages before and after those in view keep their images: 3, or fewer when the pages are so
large that twice as many would hold more than 2²⁶ pixels (256 MiB). At least 1, as `View.wantedPages`
asks for one. -/
def State.reach (s : State) : Nat :=
  let largest := s.places.foldl (fun n p => max n (p.w * p.h)) 1
  max 1 (min 3 ((1 <<< 25) / largest))

/-- The command that brings the answer of request `serial`. -/
def State.await (s : State) (serial : Nat) : List Cmd :=
  match s.opts.route with
  | .task => [.task ⟨fun _ => .waiting serial⟩]
  | .timer => []

/-- Starts the timer if answers are awaited and none runs. -/
def State.watch (s : State) : State × List Cmd :=
  if s.opts.route == .timer && !s.ticking && !s.pending.isEmpty then
    ({ s with ticking := true }, [.after (pollMs * 1000000) .tick])
  else (s, [])

/-- Drops the images of pages that are far from the view (`State.reach`). Only the turn that takes new
images calls it, never a turn that scrolls: a page that loses its image changes the display list, and
lean-gtk would draw that frame whole instead of moving the last one (`Canvas.lean`). -/
def State.prune (s : State) : State :=
  let inView := View.visiblePages s.places s.top (s.top + s.view.2)
  match inView.head?, inView.getLast? with
  | some lo, some hi =>
    { s with images := s.images.mapIdx fun i x =>
        if i + s.reach < lo || hi + s.reach < i then none else x }
  | _, _ => s

/-- Asks for the renders that the view needs (`View.wantedPages`: the pages in view first, then one
before and one after), and cancels the others. -/
def State.settle (s : State) : State × List Cmd := Id.run do
  let bottom := s.top + s.view.2
  let inView := View.visiblePages s.places s.top bottom
  let wanted := View.wantedPages s.places s.top bottom
  let mut cmds : List Cmd := []
  let mut keep : List Pending := []
  for p in s.pending do
    match p.page with
    | none => keep := keep ++ [p]
    | some page =>
      if !wanted.contains page then cmds := .app (.cancel p.serial) :: cmds
      else if p.prio != 0 && inView.contains page then
        cmds := .app (.raise p.serial) :: cmds
        keep := keep ++ [{ p with prio := 0 }]
      else keep := keep ++ [p]
  let mut next := s.next
  for page in inView ++ wanted.filter (!inView.contains ·) do
    if (s.images[page]?.join).isSome || s.failed.contains page || keep.any (·.page == some page) then
      continue
    let prio := if inView.contains page then 0 else 1
    cmds := s.await next ++ .app (.render next page (s.zooms[page]?.getD 1) prio) :: cmds
    keep := keep ++ [{ serial := next, page := some page, prio }]
    next := next + 1
  let (t, timer) := { s with pending := keep, next }.watch
  return (t, cmds.reverse ++ timer)

/-- Scrolls by device pixels; no work when nothing moves. The first step is drawn at once, further ones
at most every `stepNs`. -/
def State.scroll (s : State) (dx dy : Int) : State × List Cmd :=
  if s.pacing then ({ s with owed := (s.owed.1 + dx, s.owed.2 + dy) }, [])
  else
    let t := { s with left := (s.left + dx).toNat, top := (s.top + dy).toNat }.clamp
    if t.left == s.left && t.top == s.top then (s, [])
    else
      let (u, cmds) := { t with pacing := true }.settle
      (u, .after stepNs .step :: cmds)

/-- Changes the zoom. -/
def State.setZoom (s : State) (choice : Toolbar.ZoomChoice) : State × List Cmd :=
  let (t, a) := { s with choice }.relayout
  let (u, b) := t.settle
  (u, a ++ b)

/-- The zoom steps start from the zoom of the page in the middle, as in the Tk viewer. -/
def State.current (s : State) : Rat :=
  match s.choice.mode, s.middle with
  | some (.scale p), _ => View.pctZoom p s.opts.scaling
  | _, some (p, _) => s.zooms[p]?.getD 1
  | _, none => 1

/-- One notch of the wheel or an arrow key: a tenth of the view, as in the Tk viewer. -/
def State.notch (s : State) : Int := max 1 (s.view.2 / 10 : Nat)

/-- What a pressed key does. -/
def State.key (s : State) (k : LeanGtk.KeyEvent) : State × List Cmd :=
  let page : Int := (s.view.2 * 9 / 10 : Nat)
  match k.logical with
  | .down => s.scroll 0 s.notch
  | .up => s.scroll 0 (-s.notch)
  | .right => s.scroll s.notch 0
  | .left => s.scroll (-s.notch) 0
  | .pageDown => s.scroll 0 page
  | .pageUp => s.scroll 0 (-page)
  | .space => s.scroll 0 (if k.modifiers.shift then -page else page)
  | .home => s.scroll 0 (-s.top)
  | .end => s.scroll 0 s.region.2
  | .character c =>
    if c == '+' || c == '=' then
      match View.stepInZ s.current s.opts.scaling with
      | some p => s.setZoom (.pct p)
      | none => (s, [])
    else if c == '-' then
      match View.stepOutZ s.current s.opts.scaling with
      | some p => s.setZoom (.pct p)
      | none => (s, [])
    else if c == '0' then s.setZoom .auto
    else if c == 'q' && k.modifiers.control then (s, [.quit])
    else (s, [])
  | _ => (s, [])

/-- Takes one answer; an answer to a request that is no longer open is dropped. -/
def State.take (s : State) (serial : Nat) (a : Answer) : State × List Cmd :=
  match s.pending.find? (·.serial == serial) with
  | none => (s, [])
  | some p =>
    let s := { s with pending := s.pending.filter (·.serial != serial) }
    match a, p.page with
    | .pages pages, none => { s with pages }.relayout
    | .image i complete, some page =>
      ({ s with images := s.images.setIfInBounds page (some i),
                error := if complete then s.error else some s!"page {page + 1} is not complete" }, [])
    | .failed why, some page => ({ s with failed := page :: s.failed, error := some why }, [])
    | .failed why, none => ({ s with error := some why }, [])
    | _, _ => (s, [])

/-- One message. -/
def update (m : Msg) (s : State) : State × List Cmd :=
  match m with
  | .wheel d =>
    let step (l : LeanGtk.Len) : Int := l.units * s.notch / (48 * 64)
    s.scroll (step d.x) (step d.y)
  | .key k => if k.down then s.key k else (s, [])
  | .window (.resized size) =>
    let view := ((s.opts.scale.edge size.w).toNat, (s.opts.scale.edge size.h).toNat)
    if view == s.view then (s, [])
    else
      let (t, a) := { s with view }.relayout
      let (u, b) := t.settle
      (u, a ++ b)
  | .window .closeRequested => (s, [.quit])
  | .window _ => (s, [])
  | .tick => ({ s with ticking := false }, [.app .poll])
  | .step => { s with pacing := false, owed := (0, 0) }.scroll s.owed.1 s.owed.2
  | .waiting _ => (s, [])
  | .answers replies => Id.run do
    let mut s := s
    let mut cmds : List Cmd := []
    for (serial, a) in replies do
      let (t, c) := s.take serial a
      s := t
      cmds := cmds ++ c
    let (t, c) := s.prune.settle
    return (t, cmds ++ c)

/-- The state when the window opens: the document facts are already asked for. -/
def State.initial (opts : Options) : State :=
  { opts
    view := ((opts.scale.edge (.ofPx opts.size.1)).toNat, (opts.scale.edge (.ofPx opts.size.2)).toNat)
    pending := [{ serial := factsSerial, page := none, prio := 0 }] }

/-! ### Checks: three pages of 612 × 792 points in the default window -/

/-- The state after the document facts. -/
private def opened : State × List Cmd :=
  update (.answers [(factsSerial, .pages (Array.replicate 3 ⟨⟨0, 0, 612, 792⟩, .r0⟩))]) (State.initial {})

/-- The pages of the open requests with their priorities. -/
private def State.asked (s : State) : List (Option Nat × Nat) := s.pending.map fun p => (p.page, p.prio)

-- The page in view is asked for first, then the next one.
#guard opened.1.asked == [(some 0, 0), (some 1, 1)]
-- Two notches in one step of time: the first is drawn at once, the second with the step.
#guard
  let s := (update (.wheel ⟨0, 48⟩) opened.1).1
  let t := (update (.wheel ⟨0, 48⟩) s).1
  s.top == 96 && t.top == 96 && (update .step t).1.top == 192 && (update .step s).1.pacing == false
-- The end of the document: the first page is no longer wanted, the last one is urgent.
#guard
  let s := (update (.key { physical := 0, logical := .end, down := true }) opened.1).1
  s.top == s.region.2 - s.view.2 && s.asked == [(some 1, 1), (some 2, 0)]
-- An image that arrives is kept; one that nobody waits for is dropped.
#guard
  let s := (update (.answers [(1, .image ⟨1, 1, ⟨#[0, 0, 0, 255]⟩, rfl⟩ true), (9, .cancelled)]) opened.1).1
  s.images.map (·.isSome) == #[true, false, false] && s.asked == [(some 1, 1)]
-- Another zoom voids images and requests, and keeps the middle of the view.
#guard
  let s := (update (.key { physical := 0, logical := .character '-', down := true }) opened.1).1
  s.choice == .pct 100 && s.zooms[0]? == some (85 / 64) && s.asked == [(some 0, 0), (some 1, 1)]

end LeanPdf.Shell.Gui
