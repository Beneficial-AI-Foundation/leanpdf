import LeanPdf.Shell.Gui.Test.Answers

/-!
# Cases: the pages (task 30.15)

Test-only, never shipped. Pages, zoom, rotation, layouts, the wheel, the scrollbars, tiles. The pages are
plates in one colour (`plain`), so that a case sees in the pixels which page is where.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App

/-- Checks that a zoom has kept the point at `(x, y)` of the canvas to within `far` device pixels. -/
def kept (what : String) (before after : State) (x y : Nat) (far : Rat) : Test Unit := do
  match under before x y, under after x y, after.canvas.zooms[0]? with
  | some (p, a), some (q, b), some z =>
    check s!"{what}: the point stays within {far} pixels"
      (p == q && (a.x - b.x).abs * z ≤ far && (a.y - b.y).abs * z ≤ far)
  | _, _, _ => fault s!"{what}: no page there"

/-- Next, previous, first, last: menu, tool bar and keys. -/
def pagesCase : Test Unit := onPages 6 fun d => do
  d.menu 3 "Next page"; d.calm
  d.isOn "Go > Next page" 1; d.drawn 1
  d.press "Next page"; d.calm
  d.isOn "the button ∨" 2; d.showsPage 2
  d.press "Previous page"; d.isOn "the button ∧" 1
  d.menu 3 "Last page"; d.calm
  d.isOn "Go > Last page" 5; d.showsPage 5
  d.clickBox (← d.heading 3)
  check "Next page cannot be chosen on the last page" ((← d.row? "Next page").any (!·.2))
  d.key .escape
  d.menu 3 "Previous page"; d.isOn "Go > Previous page" 4
  d.menu 3 "First page"; d.isOn "Go > First page" 0
  d.key .end; d.isOn "End" 5
  d.key .home; d.isOn "Home" 0
  d.calm; d.drawn 0
  -- What is shown was asked for once, and nothing is asked for again.
  check "every page in view has its image" ((← d.state).canvas.inView.all (← d.state).canvas.pictured)

/-- Zoom steps, the fits, rotation: sizes and pixels. 100 % is 85/64 pixels a point and not 4/3: the zoom is a
number of 64ths (`View.pctZoom`), as in the Tk viewer. -/
def zoomCase : Test Unit := onPages 3 fun d => do
  let expect (what : String) (size : Nat × Nat) : Test Unit := do
    d.calm
    same s!"{what}: size of page 1" (sizeOf' (← d.state) 0) size
    d.drawn 0
  d.key (.character '0'); expect "100 %" (813, 1052)
  d.key (.character 'r'); expect "rotated right" (1052, 813)
  check "the current page stays" ((← d.state).canvas.page == 0)
  d.key (.character 'r'); expect "rotated twice" (813, 1052)
  same "rotation" (View.rotDeg (← d.state).canvas.rot) 180
  d.key (.character 'R') { shift := true }; expect "rotated back" (1052, 813)
  d.key (.character 'R') { shift := true }; expect "upright" (813, 1052)
  d.key (.character '+') { shift := true }; d.calm
  let larger := sizeOf' (← d.state) 0
  check s!"+ is larger: {larger}" (813 < larger.1)
  d.drawn 0
  d.key (.character '-'); d.key (.character '-'); d.calm
  let smaller := sizeOf' (← d.state) 0
  check s!"- is smaller: {smaller}" (smaller.1 < 813)
  d.drawn 0
  d.key (.character 'f'); d.calm
  let s ← d.state
  let (w, h) := sizeOf' s 0
  check s!"f: the page fits: {w}x{h}" (h ≤ s.canvas.port.2 && s.canvas.port.2 < h + 40 && w ≤ s.canvas.port.1)
  d.drawn 0
  d.key (.character 'w'); d.calm
  let s ← d.state
  let (w, _) := sizeOf' s 0
  check s!"w: the width fits: {w}" (w ≤ s.canvas.port.1 && s.canvas.port.1 < w + 40)
  d.drawn 0
  d.menu 2 "Actual size"; expect "View > Actual size" (813, 1052)
  d.menu 2 "Rotate left"; expect "View > Rotate left" (1052, 813)
  d.reads "rotation 270"
  -- While the image of the new zoom is on its way the old one is shown scaled: never an empty page.
  d.key (.character '+') { shift := true }
  d.showsPage 0

/-- Scrolling by keys and by the scrollbar; the point that a zoom keeps. -/
def anchorCase : Test Unit := onPages 5 fun d => do
  d.key (.character '0'); d.calm
  let top : IO Nat := return (← d.state).canvas.top
  let h := (← d.state).canvas.port.2
  d.key .down; same "Down" (← top) (h / 10)
  d.key .up; same "Up" (← top) 0
  d.key .space; same "Space" (← top) (h * 9 / 10)
  d.key .space { shift := true }; same "Shift+Space" (← top) 0
  d.key .pageDown; d.key .pageDown; same "Page Down twice" (← top) (2 * (h * 9 / 10))
  d.key .pageUp; same "Page Up" (← top) (h * 9 / 10)
  d.calm
  let (w, h) := (← d.state).canvas.port
  for (name, k) in [("+", LeanGtk.LogicalKey.character '+'), ("-", .character '-'), ("r", .character 'r'),
      ("R", .character 'R')] do
    let before ← d.state
    d.key k { shift := name == "+" || name == "R" }
    let after ← d.state
    if name == "+" || name == "-" then kept name before after (w / 2) (h / 2) 2
    else
      -- A turned page is no wider than the window: only its height can be kept.
      let to := (before.canvas.anchor before.pages (w / 2) (h / 2)).bind (after.canvas.placeAnchor after.pages)
      check s!"{name}: the point stays at its height" (to.any fun t => (t.2 : Int) - after.canvas.top ≤ 1 &&
        (after.canvas.top : Int) - t.2 ≤ 1)
    d.calm
  -- The scrollbar: a drag of the thumb to the end, a press in the trough.
  d.key .home; d.calm
  let c ← d.canvas
  let bar := c.x + c.w + 7
  -- The thumb's sides are straight and its ends are round.
  let (_, thumb) := (← d.state).canvas.barRects .y ⟨c.x, c.y, c.x + c.w, c.y + c.h⟩
  let rgb (k : LeanGtk.Rgba) := (k.r.toNat, k.g.toNat, k.b.toNat)
  for x in [thumb.x0, thumb.x1 - 1] do
    same "the side of the thumb" (← d.pixel x ((thumb.y0 + thumb.y1) / 2)) (rgb Colours.light.thumb)
    for y in [thumb.y0, thumb.y1 - 1] do
      same "beside the thumb's round end" (← d.pixel x y) (rgb Colours.light.trough)
  d.drag bar (c.y + 10) bar (c.y + c.h + 40)
  let s ← d.state
  same "the thumb dragged to the end" s.canvas.top (s.canvas.region.2 - s.canvas.port.2)
  d.isOn "the end" 4; d.calm; d.drawn 4
  d.click bar (c.y + 20)
  same "a press above the thumb" (← top) (s.canvas.region.2 - s.canvas.port.2 - h * 9 / 10)
  check "nothing is held" (← d.state).canvas.held.isNone
  -- Another size of the window: the start of the document stays, and the layout follows.
  d.key .home; d.resize 900 700; d.calm
  let s ← d.state
  same "the window" s.window (900, 700)
  same "the top" s.canvas.top 0
  d.drawn 0

/-- The colours at the middles of the parts in view of two pages. -/
def Drive.seesBoth (d : Drive) (p q : Nat) : Test Unit := do d.drawn p; d.drawn q

/-- Every scroll and spread mode. -/
def modesCase : Test Unit := do
  onPages 6 fun d => do
    d.key (.character 'f'); d.calm
    let pages : IO (List Nat) := return (← d.state).canvas.places.toList.map (·.page)
    let rows : IO Nat := return ((← d.state).canvas.places.toList.map (·.y)).eraseDups.length
    d.menu 2 "Page Scrolling"; d.calm
    same "Page Scrolling: pages in the layout" (← pages) [0]; d.drawn 0
    d.menu 2 "Odd Spreads"; d.calm
    same "odd spreads: the first" (← pages) [0, 1]; d.seesBoth 0 1
    d.menu 3 "Next page"; d.calm
    same "odd spreads: the second" (← pages) [2, 3]; d.seesBoth 2 3
    d.menu 2 "Even Spreads"; d.calm
    same "even spreads keep the page" (← pages) [1, 2]; d.seesBoth 1 2
    d.menu 3 "First page"; d.calm
    same "even spreads: the first page is alone" (← pages) [0]; d.drawn 0
    d.menu 2 "Vertical Scrolling"; d.calm
    same "vertical, even spreads: rows" (← rows) 4
    d.menu 2 "Odd Spreads"; d.calm
    same "vertical, odd spreads: rows" (← rows) 3; d.seesBoth 0 1
    d.reads "odd spreads"
    d.menu 2 "No Spreads"; d.calm
    same "vertical, no spreads: rows" (← rows) 6; d.drawn 0
    check "no pages overlap" (View.disjoint (← d.state).canvas.places)
  -- Right to left: the first page of a spread is on the right.
  let f := { facts 4 with openSettings := { layout := some .twoPageLeft, prefs := { direction := .r2l } } }
  scripted (plain f) fun d _ => do
    d.calm
    let a ← need "page 1" (← d.pageBox 0)
    let b ← need "page 2" (← d.pageBox 1)
    check "right to left: page 1 is on the right" (b.x + b.w ≤ a.x)
    d.seesBoth 0 1

/-- The wheel: notches, over the edges of pages, sideways, with Control. -/
def wheelCase (pauses : Bool := true) : Test Unit := onPages 4 (opts := { pauses }) fun d => do
  let (x, y) ← d.middle
  d.key (.character '0'); d.calm
  let h := (← d.state).canvas.port.2
  d.wheel x y 5
  same "five notches" (← d.state).canvas.top (Canvas.nearest (5 * h / 10 : Rat))
  d.wheel x y (-2)
  -- Parts of a pixel are kept, not lost.
  same "two back" (← d.state).canvas.top (Canvas.nearest (3 * h / 10 : Rat))
  -- Notches that come faster than frames lose nothing.
  d.wheel x y 6 (ms := 0); d.elapse 30
  same "six at once" (← d.state).canvas.top (Canvas.nearest (9 * h / 10 : Rat))
  -- Page by page: down to the bottom, a push over the edge turns the page, and back.
  d.menu 2 "Page Scrolling"; d.calm
  let bottom := (← d.state).canvas.region.2 - (← d.state).canvas.port.2
  for _ in [:40] do
    if (← d.state).canvas.page == 0 then d.wheel x y 1
  d.isOn "the wheel over the edge" 1
  let top := (← d.state).canvas.top
  check s!"it goes on from the top of the next page: {top}" (top ≤ h / 10)
  for _ in [:40] do
    if (← d.state).canvas.page == 1 then d.wheel x y (-1)
  d.isOn "and back" 0
  check "at the bottom of the page before" (bottom ≤ (← d.state).canvas.top + h / 10)
  -- Sideways: the wheel's own axis, and with Shift held.
  for _ in [:6] do d.key (.character '+') { shift := true }
  d.calm
  let left := (← d.state).canvas.left
  d.wheel x y 0 2
  let more := (← d.state).canvas.left
  check s!"the other axis scrolls sideways: {left} to {more}" (left < more)
  d.keyEvent .shift true
  d.wheel x y (-2) (mods := { shift := true })
  d.keyEvent .shift false { shift := true }
  same "Shift and the wheel go back" (← d.state).canvas.left left
  -- Control: a zoom about the pointer, at most half a cell of 32 points away from it.
  -- A page wider than the window, so that both directions can be kept.
  d.menu 2 "Vertical Scrolling"; d.calm
  check "the page is wider than the window" ((← d.state).canvas.port.1 < (← d.state).canvas.region.1)
  d.wheel x y 8; d.calm
  let c ← d.canvas
  let (px, py) := ((x - 150 - c.x).toNat, (y - 100 - c.y).toNat)
  let before ← d.state
  d.move (x - 150) (y - 100)
  let views : IO Nat := return (← d.state).view.nodes.foldl (fun n v => n + Drive.viewsIn v) 0
  let without ← views
  d.keyEvent .control true
  let extra := (← views) - without
  check s!"few views for it: {extra}" (64 ≤ extra && extra ≤ 200)
  d.wheel (x - 150) (y - 100) (-1) (mods := { control := true })
  d.keyEvent .control false { control := true }
  let after ← d.state
  check "Control and the wheel zoom" (before.canvas.zooms[0]?.getD 0 < after.canvas.zooms[0]?.getD 0)
  kept "Control and the wheel" before after px py 18
  check "the grid for the wheel goes away" after.canvas.aiming.isNone
  -- From block to block while Control stays down.
  d.keyEvent .control true
  for (dx, dy, turn) in [(-290, 130, 1), (170, -210, -1), (-30, 210, 1), (-29, 211, -1)] do
    let (u, v) := (x + dx, y + dy)
    let before ← d.state
    d.move u v
    d.wheel u v turn (mods := { control := true })
    let after ← d.state
    check "the zoom changes" (before.canvas.zooms[0]? != after.canvas.zooms[0]?)
    kept s!"Control and the wheel at {dx}, {dy}" before after (u - c.x).toNat (v - c.y).toNat 18
  d.keyEvent .control false { control := true }
  d.calm
  let after ← d.state
  d.wheel x y 1
  check "then the wheel scrolls again" (after.canvas.top < (← d.state).canvas.top)

/-- The view-mode box follows the menus, and they follow it. -/
def modeMenuCase : Test Unit := onPages 6 fun d => do
  let choice : IO Toolbar.ViewChoice := return let c := (← d.state).canvas; .ofModes c.mode c.spread
  let marked (index : Nat) (titles : List String) : Test Unit := do
    let on := (Chrome.rows (← d.state) (.menu index)).filter (·.checked)
    same "checked in the View menu" (on.map (·.title)) titles
  for (row, want, titles) in [("Single Page", Toolbar.ViewChoice.single, ["Page Scrolling", "No Spreads"]),
      ("Two Pages", .two, ["Page Scrolling", "Odd Spreads"]),
      ("Two Pages Scrolling", .twoScroll, ["Vertical Scrolling", "Odd Spreads"]),
      ("Vertical Scrolling", .vertical, ["Vertical Scrolling", "No Spreads"])] do
    let b ← need "the view-mode box" (Chrome.pieceBox (← d.state) (· == .view))
    d.clickBox b
    d.choose row
    check s!"the box chooses {row}" ((← choice) == want)
    marked 2 titles
  d.menu 2 "Page Scrolling"; d.menu 2 "Even Spreads"
  check "the box follows the menu" ((← choice) == .two)
  let icon := (← choice).key
  let icons := (← d.nodes).filterMap fun t =>
    let p := t.node.source.props
    if t.node.id.kind == .custom Chrome.Still.node && p.label.startsWith "i" then some p.text else none
  check s!"the box shows the icon {icon}" (icons.contains icon)

/-- The pages are laid out in the area beside the side bar. -/
def sideAreaCase : Test Unit := onPages 4 fun d => do
  d.key (.character 'w'); d.calm
  let wide ← d.state
  d.key (.function 9); d.calm
  let s ← d.state
  check "F9 shows the side bar" s.side.shown
  same "canvas and side bar fill the window" (s.canvas.view.1 + Side.inset s) s.window.1
  check "the width fits again" ((sizeOf' s 0).1 < (sizeOf' wide 0).1 && (sizeOf' s 0).1 ≤ s.canvas.port.1)
  d.drawn 0
  -- The scrollbar with the side bar open: it is where the canvas ends, and its drag scrolls.
  let c ← d.canvas
  let bar := c.x + c.w + 7
  d.drag bar (c.y + 10) bar (c.y + c.h + 40)
  let t ← d.state
  same "a drag of the scrollbar beside the side bar" t.canvas.top (t.canvas.region.2 - t.canvas.port.2)
  d.key .home; d.key (.function 9); d.calm
  same "without it the pages are as before" (sizeOf' (← d.state) 0) (sizeOf' wide 0)
  d.drawn 0

/-- Two device pixels for each logical one. -/
def scaleCase : Test Unit := onPages 3 (opts := { scale := ⟨2, by decide⟩, size := (900, 700) }) fun d => do
  let s ← d.state
  same "the window, device pixels" s.window (1800, 1400)
  d.key (.character '0'); d.calm
  same "100 %" (sizeOf' (← d.state) 0) (1626, 2104)
  d.drawn 0
  d.menu 3 "Next page"; d.calm
  d.isOn "the menus are where they are drawn" 1
  d.showsPage 1

/-- 800 %: tiles. -/
def deepCase : Test Unit := onPages 3 fun d => do
  for _ in [:20] do d.key (.character '+') { shift := true }
  d.calm
  let s ← d.state
  check "the steps end at 800 %" (s.canvas.choice == .pct 800)
  d.reads "800%"
  check "the page is in tiles" (s.canvas.tiled s.canvas.page)
  check "nothing coarse is left" s.canvas.sharp
  let (x, y) ← d.middle
  d.showsPage s.canvas.page
  -- Scrolling asks for the tiles that come into view and gives up those far away.
  for _ in [:4] do
    d.wheel x y 10; d.calm
    let s ← d.state
    check "sharp after scrolling" s.canvas.sharp
    d.showsPage s.canvas.page
  let bytes := (← d.state).canvas.tiles.foldl (fun n (_, t, _) => n + 4 * t.w * t.h) 0
  check s!"the tiles that are kept have a bound: {bytes} bytes" (bytes ≤ Budget.ceilings.poolBytes)
  d.key (.character '0'); d.calm
  check "at 100 % no tile is left" ((← d.state).canvas.tiles.isEmpty)
  d.showsPage (← d.state).canvas.page

/-- The real worker's tiles: an edge at 800 % is sharp. -/
def deepSharpCase : Test Unit := do
  onFile (← (squares 1).save "one.pdf") fun d => do
    for _ in [:20] do d.key (.character '+') { shift := true }
    d.calm
    let s ← d.state
    check "the page is in tiles" (s.canvas.tiled 0)
    -- Scroll so that the square's left edge (156 points) is in the middle.
    let z := s.canvas.zooms[0]?.getD 1
    let c ← d.canvas
    let b ← need "page 1" (← d.pageBox 0)
    let edge := b.x + (156 * z).floor
    let notches := (edge - (c.x + c.w / 2)) / (c.w / 10)
    let (x, y) ← d.middle
    d.wheel x y 0 notches; d.calm
    let s ← d.state
    check "sharp" s.canvas.sharp
    let b ← need "page 1" (← d.pageBox 0)
    let edge := b.x + (156 * z).floor
    let y := b.y + (396 * z).floor
    let y := if c.y < y && y < c.y + c.h then y else c.y + c.h / 2
    let p ← d.picture
    let mixed := (List.range 40).filter fun (i : Nat) =>
      let q := p.get (edge - 20 + (i : Int)) y
      let q := (q.r.toNat, q.g.toNat, q.b.toNat)
      q != (255, 255, 255) && q != colour 0
    check s!"the edge is at most two pixels wide: {mixed.length}" (mixed.length ≤ 2)
    same "white before the edge" (← d.pixel (edge - 4) y) (255, 255, 255)
    same "red after it" (← d.pixel (edge + 4) y) (colour 0)

/-- Checks the colour in the middle of the canvas, to a level or two. -/
def Drive.showsColour (d : Drive) (want : Nat × Nat × Nat) : Test Unit := do
  let (x, y) ← d.middle
  let (r, g, b) ← d.pixel x y
  let near (a b : Nat) : Bool := a ≤ b + 2 && b ≤ a + 2
  check s!"the middle has the colour {want}: {(r, g, b)}" (near r want.1 && near g want.2.1 && near b want.2.2)

/-- A page that the renderer gave up in the middle. -/
def stoppedCase : Test Unit := do
  -- 1400 fills of the whole page use up the allowance of 128 steps a pixel at every zoom.
  let fills := "0.8 0.9 1 rg\n" ++ String.join (List.replicate 1400 "0 0 612 792 re f\n")
  let p : Paper := { sheets := [{ content := fills ++ "1 0 0 rg 40 742 30 30 re f\n" }, { content := square 1 }] }
  onFile (← p.save "stopped.pdf") fun d => do
    check "the page is known to be not complete" ((← d.state).canvas.unfinished.contains 0)
    d.reads "not complete"
    d.showsColour (204, 230, 255)
    d.key .end; d.calm
    d.showsPage 1
    d.key .home; d.calm
    let text ← d.status
    check s!"the status line says so again: {text}" ((text.splitOn "page drawn partly").length == 2)
/-- The cases of this file. -/
def viewCases : List Case := [
  { name := "gui.view.pages", what := "next, previous, first and last page by menu, button and key", run := pagesCase },
  { name := "gui.view.zoom-rotate", what := "zoom steps, fits, both rotations: sizes and pixels", run := zoomCase },
  { name := "gui.view.anchor", what := "scroll keys, the scrollbar, the point that a zoom keeps, another window size"
    run := anchorCase },
  { name := "gui.view.modes", what := "both scroll modes with all spreads, right to left", run := modesCase },
  { name := "gui.view.wheel", what := "notches, over the edge of a page, sideways, zoom about the pointer"
    run := wheelCase },
  { name := "gui.view.wheel-direct", what := "the same without the pause between the steps, as on macOS"
    run := wheelCase (pauses := false) },
  { name := "gui.view.mode-menu", what := "the view-mode box and the View menu follow each other", run := modeMenuCase },
  { name := "gui.view.side-area", what := "the pages fit the area beside the side bar; its scrollbar", run := sideAreaCase },
  { name := "gui.view.scale", what := "two device pixels for each logical one", run := scaleCase },
  { name := "gui.view.deep", what := "800 % in tiles, scrolling there, back to 100 %", run := deepCase },
  { name := "gui.view.deep/worker", needs := .worker, what := "an edge at 800 % is sharp", run := deepSharpCase },
  { name := "gui.view.stopped", needs := .worker, what := "a page that is not complete says so and is not asked for again"
    run := stoppedCase }]

end LeanPdf.Shell.Gui.Test
