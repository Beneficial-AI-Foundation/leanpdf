import LeanPdf.Shell.Gui.Test.Words

/-!
# Cases: the side bar, and jumps in the document (task 30.15)

Test-only, never shipped. The divider, thumbnails, attachments, layers with their pixels; the outline, the
go-to bar, Back and Forward. Saving an attachment is built by row 30.14, which adds its cases to
`Cases/Files.lean`; links in pages are built by row 30.12a.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App

/-- Opens a panel of the side bar by its button. -/
def Drive.panel (d : Drive) (p : Sidebar.Panel) : Test Unit := do
  d.press p.info.tip; d.calm
  check s!"the panel {p.info.title}" (Side.visible (← d.state) && (← d.state).side.panel == p)

/-- The divider, dragged. -/
def dividerCase : Test Unit := onPages 4 fun d => do
  d.key (.character 'w'); d.key (.function 9); d.calm
  let place : IO Chrome.Box := return Side.box (← d.state)
  let grab (dx : Int) (steps : Nat := 8) : Test Unit := do
    let b ← place
    let (x, y) := (b.x + b.w - Side.divider / 2, b.y + b.h / 2)
    d.drag x y (x + dx) y steps
  let before ← place
  grab 100; d.calm
  let wide ← place
  same "100 pixels wider" wide.w (before.w + 100)
  let s ← d.state
  same "canvas and side bar fill the window" (s.canvas.view.1 + Side.inset s) s.window.1
  check "the pages are laid out again" ((sizeOf' s 0).1 ≤ s.canvas.port.1 && s.canvas.port.1 < (sizeOf' s 0).1 + 40)
  d.drawn 0
  grab (-100); d.calm
  same "and back" (← place).w before.w
  grab (-500); d.calm
  same "never narrower than its buttons" (← place).w (Side.fitWidth (← d.state) 0)
  grab 5000 40; d.calm
  let s ← d.state
  check "never over the pages" (160 ≤ s.canvas.view.1)
  d.key (.function 9); d.key (.function 9); d.calm
  same "the width stays when it is closed and opened" (← place).w (Side.box s).w

/-- Thumbnails: only those near the view, the current page, clicks and keys. -/
def thumbsCase : Test Unit := do
  scripted (plain (facts 120)) fun d w => do
    d.calm
    d.key (.function 9); d.calm
    d.panel .thumbnails
    let there : IO (List Nat) := return (← d.state).side.thumbs.map (·.1)
    let few ← there
    check s!"only those near the view are made: {few.length}" (0 < few.length && few.length < 20 && few.contains 0)
    -- Each is a picture of its page.
    let look (p : Nat) : Test Unit := do
      let s ← d.state
      let t ← need s!"slot {p}" s.side.slots[p]?
      let q := Side.slotBox s t
      let seen := cut q (Side.listBox s)
      if seen.h < 10 then fault s!"thumbnail {p + 1} is not in view"
      else same s!"thumbnail {p + 1}" (← d.pixel (seen.x + seen.w / 2) (seen.y + seen.h / 2)) (colour p)
    look 0; look 1
    d.press "page 2/120"; d.calm
    same "a click goes to the page" (← d.state).canvas.page 1
    d.drawn 1
    -- The keys.
    d.key .down; d.key .down
    same "Down twice selects" (← d.state).side.selected (some 3)
    same "without going there" (← d.state).canvas.page 1
    d.key .enter; d.calm
    same "Enter goes there" (← d.state).canvas.page 3
    d.key .escape
    check "Escape gives the keys back" (← d.state).side.selected.isNone
    let top := (← d.state).canvas.top
    d.key .down
    check "to the pages" (top < (← d.state).canvas.top)
    -- The current page is in view after a long jump, and the memory has a bound.
    d.key .end; d.calm
    look 119
    let b := Side.listBox (← d.state)
    for _ in [:60] do d.wheel (b.x + b.w / 2) (b.y + b.h / 2) (-10); d.elapse 30
    d.calm
    look 0
    let kept := (← there).length
    check s!"at most {Sidebar.thumbBudget} are kept: {kept}" (kept ≤ Sidebar.thumbBudget)
    same "the pages did not scroll with it" (← d.state).canvas.page 119
    check "nothing is asked for in vain" (← w.asked.get).isEmpty

/-- A document with three layers: a red and a blue square of which one is shown, and a green one that is
locked. -/
def layered : Paper :=
  let n := freeObject 2
  let marks := "/OC /A BDC 1 0 0 rg 60 500 150 100 re f EMC /OC /B BDC 0 0 1 rg 260 500 150 100 re f EMC \
    /OC /C BDC 0 .6 0 rg 160 350 150 100 re f EMC"
  let extra := s!"/Resources << /Properties << /A {n} 0 R /B {n + 1} 0 R /C {n + 2} 0 R >> >>"
  { sheets := [{ content := marks, extra }, { content := marks, extra }]
    objects := ["<< /Type /OCG /Name (Red square) >>", "<< /Type /OCG /Name (Blue square) >>",
      "<< /Type /OCG /Name (Locked green) >>"]
    catalog := s!"/PageMode /UseOC /OCProperties << /OCGs [{n} 0 R {n + 1} 0 R {n + 2} 0 R] /D << \
      /Order [[(Shapes) {n} 0 R {n + 1} 0 R] {n + 2} 0 R] /OFF [{n + 1} 0 R] /Locked [{n + 2} 0 R] \
      /RBGroups [[{n} 0 R {n + 1} 0 R]] >> >>" }

/-- The pixel at a point of a page, points from its lower left corner. -/
def Drive.pagePixel (d : Drive) (p : Nat) (x y : Nat) (height : Nat := 792) : Test (Nat × Nat × Nat) := do
  let b ← need s!"page {p + 1}" (← d.pageBox p)
  let z := (← d.state).canvas.zooms[p]?.getD 1
  d.pixel (b.x + (x * z).floor) (b.y + ((height - y : Int) * z).floor)

/-- Layers: which are shown, in the list and on the page. -/
def layersCase : Test Unit := do
  onFile (← layered.save "layers.pdf") fun d => do
    d.key (.character 'f'); d.calm
    check "the document asks for the layers" (Side.visible (← d.state) && (← d.state).side.panel == .layers)
    for t in ["Shapes", "Red square", "Blue square", "Locked green"] do d.reads t
    let white := (255, 255, 255)
    let sees (when' : String) (red blue : Nat × Nat × Nat) : Test Unit := do
      d.calm
      same s!"{when'}: red" (← d.pagePixel 0 135 550) red
      same s!"{when'}: blue" (← d.pagePixel 0 335 550) blue
      same s!"{when'}: green" (← d.pagePixel 0 235 400) (0, 153, 0)
    sees "at the start" (255, 0, 0) white
    d.press "Blue square"
    sees "one of a radio group" white (0, 0, 255)
    d.press "Red square"
    sees "the other" (255, 0, 0) white
    d.press "Red square"
    sees "none of them" white white
    d.press "Locked green"
    d.reads "layer Locked green is locked"
    sees "a locked layer stays" white white
    d.press "Close"
    check "the group is closed" !(← d.says "Blue square")
    d.press "Open"
    d.reads "Blue square"

/-- A document with attachments. -/
def attached : Paper :=
  let n := freeObject 1
  let names := ["notes.txt", "..\\\\..\\\\evil\\rname.txt", "a very long name of a table that does not fit into the row.csv"]
  let files := names.zipIdx.map fun (name, i) =>
    s!"<< /Type /Filespec /F ({name}) /UF ({name}) /Desc (File {i + 1}) /EF << /F {n + i} 0 R >> >>"
  { sheets := [{ content := square 0
                 extra := s!"/Annots [<< /Type /Annot /Subtype /FileAttachment /Rect [500 700 520 720] /FS {n + 5} 0 R >>]" }]
    objects := (List.range 3).map (fun i => stream "/Type /EmbeddedFile" ("".pushn 'x' (100 * (i + 1)))) ++ files
    catalog := s!"/PageMode /UseAttachments /Names << /EmbeddedFiles << /Names \
      [{String.join ((List.range 3).map fun i => s!"(k{i}) {n + 3 + i} 0 R ")}] >> >>" }

/-- Attachments: names, sizes, a click. -/
def attachCase : Test Unit := do
  onFile (← attached.save "attached.pdf") fun d => do
    let s ← d.state
    check "the document asks for the attachments" (Side.visible s && s.side.panel == .attachments)
    same "attachments" s.side.files.size 3
    d.reads "notes.txt"
    -- A name is shown as it is, but its control characters cannot write over the line.
    for a in s.side.files do
      check s!"a name that is safe to show: {a.name}" (a.name.all fun c => ' ' ≤ c && c != '\x7f')
    d.press "notes.txt"; d.calm
    d.reads "notes.txt"
    same "it is selected" (← d.state).side.fileAt (some 0)
    d.reads "100 B"
    -- The tooltip has what the row cannot say; the status line has the name that does not fit, whole.
    let long ← need "the long name" s.side.files[2]?
    let (x, y) ← need "its row" (← d.control? long.name)
    d.move x y; d.elapse 700
    d.reads "File 3"
    d.click x y; d.calm
    check "the whole name after a click" (((← d.status).splitOn long.name).length == 2)
    -- A click on its icon on the page opens the side bar at the row, also from another panel, and saves nothing.
    d.press "notes.txt"; d.calm
    d.menu 2 "Sidebar"; d.calm
    check "the side bar is closed" !(Side.visible (← d.state))
    let icon : Raster.Geom.Box := ⟨500, 700, 520, 720⟩
    d.clickIn 0 icon; d.calm
    let s ← d.state
    check "the icon opens the attachments" (Side.visible s && s.side.panel == .attachments)
    same "at its row" s.side.fileAt (some 2)
    check s!"and says which one: {← d.status}" (((← d.status).splitOn long.name).length == 2)
    d.clickIn 0 icon 2; d.calm
    let s ← d.state
    same "a double click keeps it" s.side.fileAt (some 2)
    check "and saves nothing" (s.files.chooser.isNone && s.files.job.isNone)
    d.panel .thumbnails; d.calm
    d.clickIn 0 icon; d.calm
    check "from another panel" ((← d.state).side.panel == .attachments)
    -- Beside the icon nothing happens.
    d.press "notes.txt"; d.calm
    d.clickIn 0 ⟨440, 700, 460, 720⟩; d.calm
    same "beside it" (← d.state).side.fileAt (some 0)

/-- An outline of three chapters; the second has two sections and is closed. -/
def chapters : List Worker.Protocol.OutlineItem := [
  { title := "First", depth := 0, target := .page 0 .fit, count := none },
  { title := "Second", depth := 0, target := .page 3 .fit, count := some (-2) },
  { title := "Second, one", depth := 1, target := .page 4 .fit, count := none },
  { title := "Second, two", depth := 1, target := .page 5 (.xyz none (some ⟨400, 0⟩) none), count := none },
  { title := "Nowhere", depth := 0, target := .unresolved "gone", count := none },
  { title := "Third", depth := 0, target := .page 8 .fit, count := none }]

/-- Outline, go-to bar, Back and Forward. -/
def jumpCase : Test Unit := scripted (plain (facts 12) chapters) fun d _ => do
  d.calm
  check "an outline opens the side bar" (Side.visible (← d.state) && (← d.state).side.panel == .outline)
  check "a closed entry hides what is in it" !(← d.says "Second, one")
  d.press "Third"; d.calm
  d.isOn "Third" 8; d.showsPage 8
  d.press "Open"
  d.press "Second, two"; d.calm
  d.isOn "Second, two" 5
  let s ← d.state
  match under s (s.canvas.port.1 / 2) 0 with
  | some (p, pt) =>
    check s!"the top of the view is at the target: page {p + 1}, {pt.y.floor}" (p == 5 && (pt.y - 400).abs ≤ 12)
  | none => fault "no page at the top of the view"
  let at' := (← d.state).canvas.top
  d.press "Nowhere"
  same "an entry without a target goes nowhere" (← d.state).canvas.top at'
  check "and says so" (!(← d.state).chrome.status.isEmpty)
  -- Back and Forward: keys and menu.
  d.key .left { alt := true }; d.calm
  d.isOn "Back" 8
  d.menu 3 "Back"; d.calm
  d.isOn "Back again" 0
  d.key .left { alt := true }
  check "there is nothing further back" !(← d.state).context.canBack
  d.isOn "the first page stays" 0
  d.menu 3 "Forward"; d.key .right { alt := true }; d.calm
  d.isOn "Forward twice" 5
  same "to the same place" (← d.state).canvas.top at'
  -- A new jump forgets what was ahead.
  d.key .left { alt := true }
  d.ctrl 'g'; d.write "2"; d.key .enter; d.calm
  d.isOn "the go-to bar" 1
  check "nothing is ahead" !(← d.state).context.canForward
  d.key .left { alt := true }; d.calm
  d.isOn "Back from there" 8

/-- **The side bar that opens with a document is there before its first page**, so the page is drawn once and does not
move. An outline that takes long, or a document whose side bar does not depend on it, holds up no page. -/
def beforeCase : Test Unit := do
  let f := facts 12
  let noOutline : Worker.Protocol.Request → Option Answer := fun | .outline => none | r => plain f [] r
  -- A thumbnail is smaller than the page by far.
  let firstPages (w : Script) : IO (List Rat) :=
    return (← w.all.get).toList.filterMap fun | .render 0 zoom .. => if 1 < zoom then some zoom else none | _ => none
  scripted (plain f chapters) fun d w => do
    d.calm
    check "the side bar is open" (Side.visible (← d.state) && (← d.says "Second"))
    same "the first page is asked for once" (← firstPages w).length 1
    let order := (← w.all.get).toList.filterMap fun
      | .docFacts => some "facts" | .outline => some "outline" | .render .. => some "page" | _ => none
    same "after the outline" (order.take 3) ["facts", "outline", "page"]
    d.drawn 0
  scripted (plain f) fun d w => do
    d.calm
    check "no outline, no side bar" !(Side.visible (← d.state))
    same "without an outline once too" (← firstPages w).length 1
    d.drawn 0
  -- The outline takes long.
  scripted (fun _ => none) fun d w => do
    w.answer.set fun | .docFacts => said (.docFacts f) | _ => none
    d.elapse 30
    w.answer.set noOutline
    same "the page waits" (← firstPages w).length 0
    d.elapse (Side.holdNs / 1000000)
    same "but not long" (← firstPages w).length 1
    d.elapse 40
    d.drawn 0
    w.answer.set (plain f chapters); d.calm
    check "the side bar opens when the outline is there" (Side.visible (← d.state) && (← d.says "Second"))
    d.drawn 0
  -- The document names another panel, or none.
  for mode in [Doc.OpenSettings.PageMode.useThumbs, .useNone] do
    let settings : Doc.OpenSettings.Settings 12 := { mode := some mode }
    let f := { f with openSettings := Worker.Protocol.OpenFacts.ofSettings settings }
    scripted (fun | .outline => none | r => plain f [] r) fun d w => do
      same "nothing to wait for" (← firstPages w).length 1
      d.drawn 0
    scripted (plain f chapters) fun d w => do
      d.calm
      same "the outline does not change it" (Side.visible (← d.state)) (mode matches .useThumbs)
      check "nor does it show" !(← d.says "Second")
      same "one size of the first page" (← firstPages w).length 1
  -- The document goes before its outline came: that is of no use to the empty window.
  scripted (fun | .docFacts | .outline => none | r => plain f chapters r) fun d w => do
    d.ctrl 'w'
    w.answer.set (plain f chapters); d.calm
    check "nothing of it is left" ((← d.state).pages.isEmpty && (← d.state).side.outline.isNone && (← d.state).side.early.isNone)

/-- The cases of this file. -/
def sideCases : List Case := [
  { name := "gui.nav.jump", what := "outline, go-to bar, Back and Forward", run := jumpCase },
  { name := "gui.side.before", what := "the side bar that opens with a document is there before its first page", run := beforeCase },
  { name := "gui.side.divider", what := "the width of the side bar; the pages are laid out again", run := dividerCase },
  { name := "gui.side.thumbs", what := "thumbnails near the view only; clicks and keys", run := thumbsCase },
  { name := "gui.side.attach", needs := .worker, what := "names, sizes, tooltip; a click on the icon on the page (saving: row 30.14)", run := attachCase },
  { name := "gui.side.layers", needs := .worker, what := "layers, a radio group, a lock, with pixels", run := layersCase }]

end LeanPdf.Shell.Gui.Test
