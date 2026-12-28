import LeanPdf.Shell.Gui.Test.Cases.Marks
import LeanPdf.Shell.Gui.Test.Cases.Select

/-!
# Cases: the shape of the pointer (task 30.36)

Test-only, never shipped. The shape is the one that lean-gtk told the window last.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App
open Raster.Geom (Box)

/-- The shape of the pointer over the window now. -/
def Drive.shape (d : Drive) : Test LeanGtk.PointerShape := do
  let m := (← d.machine.get).machine
  let (owner, _) ← need "the window" (← d.machine.get).window
  same "what the window was told" (repr (m.told owner)).pretty (repr (m.pointer owner)).pretty
  return m.told owner

/-- Checks the shape. -/
def Drive.points (d : Drive) (what : String) (want : LeanGtk.PointerShape) : Test Unit := do
  same what (repr (← d.shape)).pretty (repr want).pretty

/-- Moves the pointer to a point of page 1. -/
def Drive.hover (d : Drive) (x y : Rat) : Test Unit := do
  let (u, v) ← d.spot 0 x y
  d.move u v

/-- A document with text and a link over text. -/
def linkedBook : Booklet :=
  let link : Line := ("a link", 72, 500)
  { leaves := [{ lines := [words, link], links := [⟨boxIn link "a link", .goto 1 none none⟩] }, { lines := [other] }] }

/-- Text, links, marks and the tools; the pointer rests while the tool changes. -/
def shapeCase : Test Unit := linkedBook.onScript fun d _ => do
  d.whole; d.elapse 400; d.calm
  let word := boxIn words "second"
  let (x, y) := ((word.llx + word.urx) / 2, (word.lly + word.ury) / 2)
  d.hover x y; d.points "text" .text
  d.hover 80 503; d.points "a link" .pointer
  d.hover 300 300; d.points "paper" .arrow
  let c ← d.canvas
  d.move (c.x + c.w + 5) (c.y + 50); d.points "the scrollbar" .arrow
  d.move (c.x + 50) 5; d.points "the bar" .arrow
  -- The tool changes by a key, and the pointer does not move.
  d.hover 80 503
  for (tool, link) in [("Draw", LeanGtk.PointerShape.crosshair), ("Add text", .text), ("Highlight", .pointer), ("Select text", .pointer)] do
    d.press tool
    d.hover 80 503; d.points s!"{tool}: a link" link
  d.hover 300 300
  let (u, v) ← d.spot 0 300 300
  for (tool, shape) in [(Toolbar.Tool.draw, LeanGtk.PointerShape.crosshair), (.text, .text), (.select, .arrow)] do
    if let some (owner, _) := (← d.machine.get).window then d.send (.service owner (.edit (.tool tool)))
    d.points "the tool changes under a pointer at rest" shape
  d.move u v
  -- A drag keeps the shape of its press, also beside the text and outside the pages.
  d.elapse 600
  let (a, b) ← d.spot 0 x y
  d.down a b; d.move u v; d.points "a drag over paper" .text
  d.move (c.x + c.w + 5) v; d.points "a drag beside the pages" .text
  d.up u v; d.elapse 100; d.points "after it" .arrow
  d.clear
  -- Marks.
  let h ← d.light 0 words "second"
  d.hover x y; d.points "a highlight" .pointer
  d.menu 3 "Next page"; d.menu 3 "Previous page"; d.whole; d.clear
  if h.isHighlight then
    d.send (.service (← need "the window" (← d.machine.get).window).1 (.edit .showAll))
    d.hover x y; d.points "a hidden highlight" .text
    d.send (.service (← need "the window" (← d.machine.get).window).1 (.edit .showAll))
  d.noteOn 0 words "third"; d.write "n"; d.key .enter; d.key .escape; d.clear
  let n ← d.newest
  let i ← d.icon n
  d.hover (i.llx + 4) (i.lly + 4); d.points "a note" .pointer
  d.elapse 600
  let (a, b) ← d.spot 0 (i.llx + 4) (i.lly + 4)
  let (u, v) ← d.spot 0 (i.llx + 4) (i.lly - 100)
  d.down a b; d.move (a + 1) b; d.points "a note is pressed" .pointer
  d.move u v; d.points "a note is moved" .move
  d.up u v; d.elapse 100; d.points "it lies there" .pointer
  -- The divider of the side bar.
  d.key (.function 9); d.calm
  let sash := (← d.canvas).x - 3
  d.move sash (c.y + 200); d.points "the divider" .horizontal

/-- Moving the pointer makes no frame, no request and no timer; pages that scroll under it change its shape. -/
def stillCase : Test Unit := linkedBook.onScript fun d script => do
  d.key (.character '0'); d.calm; d.elapse 1000; d.calm
  d.hover 59 503; d.elapse 500
  let frames ← d.frames.get
  let asked := (← script.all.get).size
  let wake ← d.wakeAt
  let clicks := (← d.state).canvas.clicks
  let mut shapes : List LeanGtk.PointerShape := []
  for i in [:200] do
    d.hover (60 + i) 503
    let now ← d.shape
    if shapes.head? != some now then shapes := now :: shapes
  same "arrow, hand, arrow" shapes.length 3
  same "frames" (← d.frames.get) frames
  same "requests" (← script.all.get).size asked
  same "presses" (← d.state).canvas.clicks clicks
  check "no timer" ((← d.wakeAt) == wake)
  d.elapse 5000
  same "frames later" (← d.frames.get) frames
  -- The wheel moves the pages under a pointer that rests.
  let word := boxIn words "second"
  let (a, b) ← d.spot 0 ((word.llx + word.urx) / 2) ((word.lly + word.ury) / 2)
  d.move a b; d.points "text" .text
  d.wheel a b 5; d.elapse 500; d.points "the text has gone" .arrow

/-- Texts are asked for when pages rest, not while they scroll. -/
def restCase : Test Unit := do
  let book : Booklet := { leaves := (List.range 40).map fun _ => { lines := [words] } }
  book.onScript fun d script => do
    d.key (.character '0'); d.calm; d.elapse 1000; d.calm
    let first ← script.texts
    check "those in view" (0 < first && first ≤ 3)
    let m ← d.middle
    for _ in [:100] do d.wheel m.1 m.2 3
    check "it scrolled" (5 < (← d.state).canvas.page)
    same "none meanwhile" (← script.texts) first
    d.elapse 1000; d.calm
    let s ← d.state
    check "then those in view" (s.canvas.inView.all fun p => (s.overlay.text p).isSome && (s.overlay.links[p]?.join).isSome)
    check "and no others" ((← script.texts) ≤ first + s.canvas.inView.length)

/-- **Texts and links that nobody waits for any more are given up**, as pictures are; what a selection or a search
waits for is not. -/
def givenUpCase : Test Unit := do
  let book : Booklet := { leaves := (List.range 12).map fun _ => { lines := [words] } }
  book.onScript fun d script => do
    let slow : Worker.Protocol.Request → Option Answer := fun | .pageIndex .. | .viewLinks _ => none | r => book.answer r
    let awaited : Test (List Nat) := return ((← script.asked.get).filterMap fun
      | (_, .pageIndex p _, _) | (_, .viewLinks p, _) => some p
      | _ => none).eraseDups
    -- The text of the first page takes long.
    script.answer.set slow
    d.menu 2 "Page Scrolling"; d.key (.character '0'); d.elapse 1000
    same "the page rests: its text and links are asked for" (← awaited) [0]
    for p in [1:6] do
      d.menu 3 "Next page"; d.elapse 60
      d.isOn "the reader goes on" p
      same s!"on page {p + 1} nobody waits for the first one" ((← awaited).filter (· != p)) []
    d.elapse 1000
    same "the page where the reader rests" (← awaited) [5]
    -- Back on a page that was left: its text is asked for again, and comes.
    d.key .home; d.elapse 1000
    same "again for the first page" (← awaited) [0]
    script.answer.set book.answer
    d.elapse 1000
    let s ← d.state
    check "it is there" ((s.overlay.text 0).isSome && (s.overlay.links[0]?.join).isSome)
    -- A selection waits for its page, also when that is out of view.
    script.answer.set slow
    d.menu 3 "Next page"; d.menu 3 "Next page"; d.elapse 1000
    d.ctrl 'a'
    d.menu 3 "Next page"; d.elapse 60
    same "Select All still waits for its page" (← awaited) [2]
    script.answer.set book.answer
    d.elapse 100
    same "and gets it" (← d.chosen) words.1
    -- So does a search.
    d.key .escape
    script.answer.set slow
    d.ctrl 'f'; d.write "zebra"; d.elapse 100
    let texts : Test (List Nat) := return (← script.asked.get).filterMap fun | (_, .pageIndex p _, _) => some p | _ => none
    let far ← texts
    check s!"a search asks for pages out of view: {far}" (1 < far.length)
    -- A press would close the find bar.
    let (x, y) ← d.middle
    let from' := (← d.state).canvas.page
    d.wheel x y 20
    check "the wheel turns the page" (from' < (← d.state).canvas.page)
    let still ← texts
    check s!"and still waits for {far}: {still}" ((far.filter (from' < ·)).all still.contains)
    script.answer.set book.answer
    d.elapse 1000
    check s!"it comes to its end: {← d.status}" (← d.state).overlay.search.isNone

/-- The cases of this file. -/
def shapeCases : List Case := [
  { name := "gui.tool.cursors/shape", what := "the shape of the pointer over text, links, marks and with every tool", run := shapeCase },
  { name := "gui.tool.cursors/still", what := "a pointer that moves makes no frame and no request", run := stillCase },
  { name := "gui.tool.cursors/rest", what := "texts and links are asked for when the pages rest", run := restCase },
  { name := "gui.tool.cursors/leave", what := "and given up when nobody waits for them any more", run := givenUpCase }]

end LeanPdf.Shell.Gui.Test
