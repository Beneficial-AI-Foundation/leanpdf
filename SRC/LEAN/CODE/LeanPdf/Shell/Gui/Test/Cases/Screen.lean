import LeanPdf.Shell.Gui.Test.Words

/-!
# Cases: the scale of the screen (task 30.29)

Test-only, never shipped. The screen of the window gets another scale while the viewer runs, as when the
window is moved to another monitor.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App

/-- 1, then 2, 3/2 and back: pages, thumbnails and texts of the window are drawn at the new size. -/
def rescaleCase : Test Unit := onPages 6 (opts := { size := (1200, 900) }) fun d => do
  d.key (.character '0'); d.key (.function 9); d.calm
  d.menu 3 "Next page"; d.menu 3 "Next page"; d.calm
  let first ← d.state
  let (w, h) := first.canvas.port
  for k in [(2 : Rat), 3 / 2, 1] do
    let before ← d.state
    d.rescale k
    let s ← d.state
    same s!"scale {k}: the scale" s.opts.scale.factor k
    same s!"scale {k}: the window, device pixels" s.window (1200, 900)
    d.isOn s!"scale {k}" 2
    -- The first view with it still has the old pictures, but in the right place and size.
    check s!"scale {k}: the page is not blank meanwhile" ((← d.pixel (← d.middle).1 (← d.middle).2) != white)
    d.calm
    let s ← d.state
    let z := View.pctZoom 100 s.opts.scaling
    same s!"scale {k}: size of page 3" (sizeOf' s 2) (Canvas.pageSize z .r0 ⟨0, 0, 612, 792⟩)
    d.drawn 2
    check s!"scale {k}: every picture in view has its size" (s.canvas.inView.all fun p =>
      (s.canvas.images[p]?.join).any fun i => (i.image.w, i.image.h) == sizeOf' s p)
    check s!"scale {k}: the thumbnails too" (!s.side.thumbs.isEmpty && s.side.thumbs.all fun (_, i) =>
      ((i.w : Int) - (App.Sidebar.thumbW * k).floor).natAbs ≤ 1)
    -- The page was shown from its top, and is again.
    let top (s : State) := (View.placeOf s.canvas.places 2).map View.topFor
    check s!"scale {k}: the top of the page" (top before == some before.canvas.top && top s == some s.canvas.top)
    -- The bars are where they are drawn.
    d.menu 3 "Next page"; d.isOn s!"scale {k}: the menu" 3
    d.menu 3 "Previous page"; d.isOn s!"scale {k}: the menu, back" 2
    d.calm
  same "the view at the end" (← d.state).canvas.port (w, h)
  -- In the middle of a page the same point stays.
  d.key .down; d.calm
  for k in [(2 : Rat), 1] do
    let before ← d.state
    d.rescale k; d.calm
    let s ← d.state
    let middle (s : State) := under s (s.canvas.port.1 / 2) (s.canvas.port.2 / 2)
    check s!"scale {k}: what was in the middle is in the middle" (match middle before, middle s with
      | some (p, a), some (q, b) => p == q && (a.y - b.y).abs ≤ 2
      | _, _ => false)
  -- The end of the document stays in view.
  d.key .end; d.calm
  for k in [(2 : Rat), 1] do
    d.rescale k; d.calm
    d.isOn s!"scale {k}: the end" 5
    d.showsPage 5

/-- The answers for the old scale do not come in time: they are given up, and nothing is drawn at a wrong size.
Tiles at 800 %, and at 400 % of twice the scale. -/
def lateCase : Test Unit := scripted (plain (facts 2)) (opts := { size := (1200, 900) }) fun d script => do
  d.calm
  let answer ← script.answer.get
  for _ in [:20] do d.key (.character '+') { shift := true }
  d.calm
  check "tiles" ((← d.state).canvas.tiled 0 && (← d.state).canvas.sharp)
  script.answer.set fun r => match r with | .render .. | .renderRegion .. => none | r => answer r
  d.wheel (← d.middle).1 (← d.middle).2 10
  let old := (← script.asked.get).map (·.1)
  check "tiles are asked for" (!old.isEmpty)
  d.rescale (3 / 2)
  check "the old requests are given up" ((← script.asked.get).all fun (n, _) => !old.contains n)
  check "others are asked for" (!(← script.asked.get).isEmpty)
  d.showsPage 0
  script.answer.set answer
  d.calm
  let s ← d.state
  check "sharp" s.canvas.sharp
  check "every tile has the new zoom" (s.canvas.tiles.all fun (k, _) => some k.zoom == s.canvas.zooms[0]?)
  d.showsPage 0

/-- The marks follow: a highlight, a drawing and a note lie where they did on the page. -/
def markedCase : Test Unit := do
  let line : Line := ("some words here", 72, 700)
  let book : Booklet := { leaves := [{ lines := [line] }] }
  book.onScript (opts := { size := (1200, 900) }) fun d _ => do
    d.whole
    d.over 0 line "words"; d.key (.character 'h'); d.clear; d.calm
    d.press "Draw"; d.pull 0 (300, 400) 0 (400, 400); d.press "Select text"; d.clear; d.calm
    for k in [(2 : Rat), 1] do
      d.rescale k; d.calm
      d.filled s!"scale {k}: the highlight" 0 (boxIn line "words") Marks.Color.yellow.rgb
      let near ← d.boxOf 0 ⟨310, 396, 390, 404⟩
      check s!"scale {k}: the stroke" (0 < (← d.count near (· != white)))
      let away ← d.boxOf 0 ⟨310, 420, 390, 500⟩
      same s!"scale {k}: nothing beside it" (← d.count away (· != white)) 0

/-- The cases of this file. -/
def screenCases : List Case := [
  { name := "gui.view.scale/change", what := "another scale while running: 2, 3/2, 1; pages, thumbnails, bars", run := rescaleCase },
  { name := "gui.view.scale/late", what := "pictures for the old scale that are still asked for", run := lateCase },
  { name := "gui.view.scale/marks", what := "marks follow the scale", run := markedCase }]

end LeanPdf.Shell.Gui.Test
