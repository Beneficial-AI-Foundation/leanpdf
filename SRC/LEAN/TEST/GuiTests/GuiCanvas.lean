import GuiTests.Dispatch
import LeanPdf.Shell.Gui.Test.Drive

/-!
# The page canvas of the lean-gtk viewer (task 30.11)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure checks, run by the elaborator, and small
theorems: the layouts, rotation, the point that a zoom keeps, tiles and late answers, the scrollbars, the
wheel, the history, and what a document says about its first view. Seven pages of 612 × 792 points in a
window of 1200 × 960.
-/

namespace GuiTests.GuiCanvas

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.Gui LeanPdf.Shell.App GuiTests.Dispatch

/-- Seven pages are open. -/
def seven : State := after start [replies [(factsSerial, said (.docFacts (facts 7)))]]

/-- Messages of the canvas. -/
def does (s : State) (ms : List Canvas.Msg) : State := after s (ms.map .canvas)

/-- The pages of the layout in order, with the number of the row by their place. -/
def pagesAt (s : State) : List (Nat × Nat × Nat) := s.canvas.places.toList.map fun p => (p.page, p.x, p.y)

/-! ## Layouts -/

-- One column; nothing overlaps; the strip of the scrollbar is left out of the pages' room.
#guard seven.canvas.places.size == 7 && View.disjoint seven.canvas.places &&
  seven.canvas.port == (1186, 960) && seven.canvas.region.1 == 1186
-- Odd spreads: 0 1 | 2 3 | 4 5 | 6; even spreads: 0 | 1 2 | 3 4 | 5 6.
#guard
  let rows (m : View.SpreadMode) := ((does seven [.spread m]).canvas.places.toList.map (·.y)).eraseDups.length
  rows .none == 7 && rows .odd == 4 && rows .even == 4
#guard
  let c := (does seven [.spread .even]).canvas
  let y (p : Nat) := (View.placeOf c.places p).map (·.y)
  y 0 != y 1 && y 1 == y 2 && y 2 != y 3 && View.disjoint c.places
-- Page by page only the shown spread is laid out; the current page stays.
#guard
  let s := does seven [.go .last, .scrollMode .page]
  let t := does s [.spread .odd, .go .prev]
  (pagesAt s).map (·.1) == [6] && s.canvas.page == 6 &&
    (pagesAt t).map (·.1) == [4, 5] && t.canvas.page == 4 && t.canvas.top == 0
-- Another arrangement shows the current page from its top.
#guard
  let s := does seven [.go .next, .go .next, .spread .odd]
  s.canvas.page == 2 && (View.placeOf s.canvas.places 2).map View.topFor == some s.canvas.top
-- Right to left: the first page of a spread is on the right.
#guard
  let s := does { seven with canvas := { seven.canvas with rtl := true } } [.spread .odd]
  match View.placeOf s.canvas.places 0, View.placeOf s.canvas.places 1 with
  | some a, some b => b.x + b.w ≤ a.x && a.y == b.y
  | _, _ => false

/-- A page of the layout belongs to the document. -/
theorem rows_mem {c : Canvas.Part} {n p : Nat} {r : List Nat} (hr : r ∈ c.rows n) (hp : p ∈ r) : p < n := by
  unfold Canvas.Part.rows at hr
  split at hr
  · simp only [List.mem_singleton] at hr
    subst hr
    exact (View.mem_spreadPages.mp hp).1
  · simp only [View.spreads, List.mem_map] at hr
    obtain ⟨k, -, rfl⟩ := hr
    exact (View.mem_spreadPages.mp hp).1

/-! ## Rotation -/

-- A quarter turn swaps the sides and voids the pictures; four turns are none.
#guard
  let s := does seven [.zoom (.choose .actual)]
  let t := does s [.rotate true]
  let size (s : State) : Option (Nat × Nat) := (View.placeOf s.canvas.places 0).map fun p => (p.w, p.h)
  size s == (size t).map Prod.swap && t.canvas.images.all (·.isNone) && t.canvas.rot == .r90 &&
    size (does t [.rotate true, .rotate true, .rotate true]) == size s &&
    (does t [.rotate false]).canvas.rot == .r0

/-! ## The point that a zoom keeps -/

/-- The point of a page under a point of the canvas. -/
def under (s : State) (x y : Nat) : Option (Nat × Raster.Geom.Pt) :=
  (s.canvas.anchor s.pages x y).map fun a => (a.page, a.pt)

-- The same point of the page is under the pointer after a zoom, within a device pixel.
#guard
  let p : LeanGtk.Point := ⟨.ofPx 700, .ofPx 500⟩
  let s := does seven [.go .next, .scroll 0 300]
  [does s [.zoom (.larger (some p))], does s [.zoom (.larger (some p)), .zoom (.larger (some p))],
    does s [.zoom (.larger (some p)), .zoom (.larger (some p)), .zoom (.smaller (some p))]].all fun t =>
      match under s 700 500, under t 700 500, t.canvas.zooms[0]? with
      | some (p, a), some (q, b), some z =>
        p == q && t.canvas.zooms != s.canvas.zooms && (a.x - b.x) * z ≤ 1 && (b.x - a.x) * z ≤ 1 &&
          (a.y - b.y) * z ≤ 1 && (b.y - a.y) * z ≤ 1
      | _, _, _ => false
-- Steps reach 800 % and stop there.
#guard
  let s := does seven (List.replicate 20 (.zoom .larger))
  s.canvas.choice == .pct 800 && (does s [.zoom .larger]).canvas.choice == .pct 800

/-- **Nothing changed, nothing moves**: putting a point back where it was found leaves the view as it is.
(The clamp changes nothing in a view that is inside its region.) -/
theorem restore_same {c : Canvas.Part} {pages : Array PageGeom} {x y : Nat} (inside : c.clamp = c) :
    c.restore pages (c.anchor pages x y) = c := by
  unfold Canvas.Part.restore
  cases h : c.anchor pages x y with
  | none => rfl
  | some a => simp only [Option.bind_some, Canvas.Part.placeAnchor_anchor h]; exact inside

/-! ## Tiles and late answers -/

/-- The first page at 800 %. -/
def deep : State := does seven [.zoom (.choose (.pct 800))]

/-- The tiles asked for, with their priorities. -/
def tilesAsked (s : State) : List (View.Key × View.Tile × Nat) := s.asked.filterMap fun (w, prio) =>
  match w with
  | .tile k t => some (k, t, prio)
  | _ => none

/-- An answer of `n` white pixels. -/
def white (w h : Nat) : Answer := said (.image w h ⟨Array.replicate (4 * w * h) 255⟩ true)

-- A page above the largest image is laid out at its real size, and shown in tiles over a small image.
#guard deep.canvas.tiled 0 && !seven.canvas.tiled 0 &&
  (View.placeOf deep.canvas.places 0).map (fun p => (p.w, p.h)) == some (6522, 8440) &&
  (deep.canvas.whole[0]?.any fun z =>
    let (w, h) := View.pageImageSize z .r0 ⟨0, 0, 612, 792⟩
    w * h ≤ Canvas.backdropPixels)
-- At most `tileJobs` requests at a time, never with priority 0, those in view first.
#guard (tilesAsked deep).length == Canvas.tileJobs && (tilesAsked deep).all (·.2.2 == 1)
-- A tile that comes is shown with the next step, and the next one is asked for.
#guard
  match (tilesAsked deep).head? with
  | none => false
  | some (k, t, _) =>
    let s := after { deep with canvas := { deep.canvas with pacing := true } }
      [.answer (.tile k t) (white t.w t.h), .notice .delivered]
    let u := does s [.step]
    s.canvas.arrived.length == 1 && s.canvas.tiles.isEmpty && u.canvas.hasTile 0 t && u.canvas.pacing &&
      (after deep [.answer (.tile k t) (white t.w t.h), .notice .delivered]).canvas.hasTile 0 t
-- One of the wrong size, zoom, rotation or generation is not.
#guard
  match (tilesAsked deep).head? with
  | none => false
  | some (k, t, _) =>
    [({ k with zoom := 1 }, t.w), ({ k with rot := .r90 }, t.w), ({ k with gen := 9 }, t.w)].all
        (fun (k, w) => (after deep [.answer (.tile k t) (white w t.h)]).canvas.arrived.isEmpty) &&
      (after deep [.answer (.tile k t) (white 1 1)]).canvas.arrived.all (·.2.2.isNone)
-- Another zoom gives up the requests; what was shown stays until the new pictures come.
#guard
  let s := after seven [replies [(pageSerial, said (.image 1 1 ⟨#[0, 0, 0, 255]⟩ true))]]
  let t := does s [.zoom .larger]
  s.canvas.sharp && !t.canvas.sharp && t.canvas.images.map (·.isSome) == s.canvas.images.map (·.isSome) &&
    (tilesAsked (does deep [.zoom .smaller])).all fun (k, _) => some k.zoom != deep.canvas.zooms[0]?

/-- **An answer for another zoom, rotation or generation changes nothing.** -/
theorem late_tile (k : View.Key) (t : View.Tile) (a : Answer) (s : State)
    (h : k ≠ s.canvas.tileKey s.gen k.page) :
    (Canvas.answer (.tile k t) a s).part = s.canvas ∧ (Canvas.answer (.tile k t) a s).send = [] := by
  simp [Canvas.answer, h, Step.same]

/-- The same for the image of a page. -/
theorem late_page (k : View.Key) (a : Answer) (s : State) (h : k ≠ s.canvas.key s.gen k.page) :
    (Canvas.answer (.page k) a s).part = s.canvas ∧ (Canvas.answer (.page k) a s).send = [] := by
  simp [Canvas.answer, h, Step.same]

/-! ## Another scale of the window -/

/-- What lean-gtk sends when the scale goes from `a` to `b` halves and the size in device pixels stays. -/
def scaled (s : State) (b : Nat) : List Msg :=
  let k : LeanGtk.Scale := ((LeanGtk.Scale.ofRat? (b / 2)).getD .one)
  [.window (.resized ⟨.ofRat (s.window.1 / k.factor), .ofRat (s.window.2 / k.factor)⟩), .scaled k]

-- What the middle of the view shows is there again: at every scale, in the document and at its end, and also
-- although lean-gtk tells the logical size before the scale. The size in device pixels stays. There and back is not to
-- the pixel at the end of the document, where a page that fits the width is cut to another height.
#guard
  [Toolbar.ZoomChoice.actual, .pct 200, .pageFit, .pageWidth].all fun choice =>
    [[], [Canvas.Msg.go .next, .go .next], [.scroll 0 1500], [.go .last, .step, .scroll 0 99999]].all fun way =>
      let s := does seven (.zoom (.choose choice) :: way)
      [2, 3, 4].all fun b =>
        let t := after s (scaled s b)
        let u := after t (scaled t 2)
        t.opts.scale.factor == (b : Rat) / 2 && t.window == (1200, 960) && t.canvas.view == (1200, 960) &&
          t.canvas.page == s.canvas.page && u.canvas.page == s.canvas.page && u.canvas.zooms == s.canvas.zooms &&
          (u.canvas.top - s.canvas.top) + (s.canvas.top - u.canvas.top) ≤ 8
-- At twice the scale a page at 100 % has twice the pixels, and is asked for with them; the picture that is there is
-- stretched until then.
#guard
  let s := after (does seven [.zoom (.choose .actual)]) [replies [(pageSerial, said (.image 1 1 ⟨#[0, 0, 0, 255]⟩ true))]]
  let t := after s (scaled s 4)
  let size (s : State) := (View.placeOf s.canvas.places 0).map fun p => (p.w, p.h)
  size s == some (813, 1052) && size t == some (1626, 2104) &&
    (t.asked.filterMap fun (w, _) => match w with | .page k => some k | _ => none).all fun k =>
      some k.zoom == t.canvas.zooms[0]? && some k.zoom != s.canvas.zooms[0]?
-- A tile for the old scale that comes late is not taken, neither by its number nor by its key.
#guard
  let s := deep
  let t := after s (scaled s 1)
  match (tilesAsked s).head?, s.work.pending.find? (fun p => p.want matches .tile ..) with
  | some (k, tile, _), some p =>
    let late := after t [replies [(p.serial, white tile.w tile.h)], .answer (.tile k tile) (white tile.w tile.h)]
    late.canvas.arrived.isEmpty && late.canvas.tiles.isEmpty && !(tilesAsked t).isEmpty &&
      (tilesAsked t).all fun (k', _) => k'.zoom != k.zoom
  | _, _ => false
-- The scale that the window has is no news.
#guard (update (.scaled .one) seven).2.isEmpty && (update (.scaled .one) seven).1.asked == seven.asked

/-! ## Scrollbars -/

/-- A point in the middle of the vertical bar. -/
def onBar (y : Int) : Canvas.Msg := .point ⟨.ofPx 1193, .ofPx y⟩

-- The thumb is held where it was taken: the end of the way is the end of the document, far outside too.
#guard
  let s := does seven [onBar 5, .drawn, onBar 5]
  let t := does s [onBar 5000]
  s.canvas.top == 0 && t.canvas.top == t.canvas.region.2 - t.canvas.port.2 &&
    (does t [.drawn, .step, onBar (-700)]).canvas.top == 0 &&
    (does t [.released]).canvas.held == none
-- A press beside it turns by nine tenths of the view, once.
#guard
  let s := does seven [onBar 900]
  s.canvas.top == 864 && (does s [.step, onBar 905]).canvas.top == 864
-- A press on the pages scrolls nothing, wherever the pointer goes; the bars are not pages.
#guard
  let s := does seven [.point ⟨600, 400⟩, onBar 900]
  s.canvas.top == 0 && s.canvas.held == some .pages &&
    s.canvas.onPages s.opts ⟨600, 400⟩ && !s.canvas.onPages s.opts ⟨1193, 400⟩
-- The horizontal bar is there when a page is too wide, and takes its room from the pages.
#guard !seven.canvas.hasBar .x && deep.canvas.hasBar .x && deep.canvas.port == (1186, 946)

/-! ## The wheel -/

-- A notch is a tenth of the view, as `View.wheelPixels` says of 120 units of Tk.
#guard (does seven [.wheel ⟨0, 48⟩]).canvas.top == 96 && View.wheelPixels .notch (-120) 960 == 96
-- Both axes at once; Shift turns the wheel sideways.
#guard
  let s := does deep [.wheel ⟨48, 48⟩]
  s.canvas.left == deep.canvas.left + 118 && s.canvas.top == deep.canvas.top + 94 &&
    (does deep [.holding false true, .wheel ⟨0, 48⟩]).canvas.left == deep.canvas.left + 118
-- Page by page the edge holds first, then a push turns the page.
#guard
  let s := does seven ([.scrollMode .page] ++ List.replicate 4 (.wheel ⟨0, 48⟩) ++ [.drawn, .step])
  let t := does s [.wheel ⟨0, 48⟩]
  s.canvas.page == 0 && s.canvas.top == s.canvas.region.2 - s.canvas.port.2 &&
    t.canvas.page == 1 && t.canvas.top == 0 && (does t [.wheel ⟨0, -48⟩]).canvas.page == 0
-- While the zoom key is held blocks cover the canvas exactly, and cells of at most 32 points each block; not while a
-- button is.
#guard [1920, 1080, 3840, 2160, 1200, 257, 17, 5].all fun n =>
  let covers (xs : List (Nat × Nat)) (start stop : Nat) :=
    xs.map (·.1) ++ [stop] == start :: xs.map (·.2) && xs.all fun x => x.1 < x.2
  let blocks := Canvas.spans Canvas.blockSide n
  covers blocks 0 n && blocks.all fun x =>
    covers (Canvas.cellSpans x.1 n) x.1 x.2 && (Canvas.cellSpans x.1 n).all fun y => y.2 - y.1 ≤ 32
#guard (does seven [.holding true false]).canvas.aiming == some ⟨1200, 960⟩ &&
  (does seven [.point ⟨600, 400⟩, .holding true false]).canvas.aiming.isNone &&
  (does seven [.holding true false, .blurred]).canvas.aiming.isNone
-- A press on a cell keeps the cells until its release, also if the key is released before.
#guard
  let s := does seven [.holding true false, .point ⟨600, 400⟩, .holding false false]
  s.canvas.held == some .pages && s.canvas.aiming.isSome && (does s [.released]).canvas.aiming.isNone &&
    (does seven [.holding true false, .point ⟨600, 400⟩, .released]).canvas.aiming.isSome

-- Only the block under the pointer has cells, so there are few views; the pages stay where they are.
#guard
  let s := does seven [.holding true false]
  let t := does s [.aim (512, 256) 0]
  let views (s : State) := (s.canvasView ⟨1200, 960⟩).nodes.foldl (fun n v => n + Gui.Test.Drive.viewsIn v) 0
  views seven == 2 && views s ≤ 40 && views t == views s + 64 + 8 + 1 && t.canvas.top == s.canvas.top
-- A turn of the wheel over a block waits for its cells; if they never come it is about the middle of the block.
#guard
  let zoom (s : State) := s.canvas.zooms[0]?.getD 0
  let s := does seven [.holding true false, .aim (512, 256) 1, .aim (512, 256) 1]
  let t := does s [.aimed ⟨528, 272⟩]
  let same := does seven [.zoom (.larger (some ⟨528, 272⟩)), .zoom (.larger (some ⟨528, 272⟩))]
  let gone := does s [.holding false false]
  let block := does seven [.zoom (.larger (some ⟨640, 384⟩)), .zoom (.larger (some ⟨640, 384⟩))]
  zoom s == zoom seven && s.canvas.turns == 2 && zoom seven < zoom t && t.canvas.turns == 0 &&
    (zoom t, t.canvas.top) == (zoom same, same.canvas.top) && gone.canvas.aiming.isNone && gone.canvas.turns == 0 &&
    (zoom gone, gone.canvas.top) == (zoom block, block.canvas.top) &&
    (does s [.blurred]).canvas.turns == 0
-- A press keeps the cells that it may be on, wherever the pointer goes.
#guard (does seven [.holding true false, .aim (0, 0) 0, .point ⟨20, 20⟩, .aim (512, 256) 0]).canvas.spot == some (0, 0)

/-! ## Jumps and the history -/

-- Back returns to the same pixel, Forward to the target; a page that is not there is said.
#guard
  let s := does seven [.scroll 0 777]
  let t := does s [.go (.jump ⟨4, some 72, some 400⟩)]
  let back := does t [.go .back]
  t.canvas.page == 4 && back.canvas.top == s.canvas.top && back.canvas.page == s.canvas.page &&
    (does back [.go .forward]).canvas.top == t.canvas.top &&
    (does s [.go (.jump ⟨7, none, none⟩)]).chrome.status == "destination page 8 is not in the document" &&
    (does seven [.go .back]).chrome.status == "nothing to go back to" &&
    (does seven [.go .forward]).chrome.status == "nothing to go forward to"
-- The target's top is at the top of the view.
#guard (under (does seven [.go (.jump ⟨4, none, some 400⟩)]) 600 0).any fun (p, at') =>
  p == 4 && at'.y ≤ 401 && 399 ≤ at'.y

/-! ## Room and first view -/

-- A window that shrinks, as for a side bar that opens, makes the pages fit again; the page stays.
#guard
  let s := does seven [.zoom (.choose .pageWidth), .go .next, .go .next]
  let t := after s [.window (.resized ⟨900, 960⟩)]
  let w (s : State) := (View.placeOf s.canvas.places 2).map (·.w)
  s.canvas.page == 2 && t.canvas.page == 2 && w s == some 1167 && w t == some 861 &&
    (View.placeOf t.canvas.places 2).map View.topFor == some t.canvas.top
-- `/PageLayout /TwoPageRight` with `/Direction /R2L`.
#guard
  let n := 7
  let settings : Core.Doc.OpenSettings.Settings n :=
    { layout := some .twoPageRight, prefs := { direction := .r2l } }
  let f := { facts n with openSettings := Worker.Protocol.OpenFacts.ofSettings settings }
  let c := (after start [replies [(factsSerial, said (.docFacts f))]]).canvas
  (c.mode, c.spread, c.rtl) == (.page, .even, true)

end GuiTests.GuiCanvas
