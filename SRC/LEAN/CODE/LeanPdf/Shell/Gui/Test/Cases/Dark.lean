import LeanPdf.Shell.Gui.Test.Cases.Files
import LeanPdf.Shell.Gui.Test.Cases.Select
import LeanPdf.Shell.Gui.Test.Cases.Window

/-!
# Cases: light and dark (task 30.44)

Test-only, never shipped. The system becomes dark and light again while the window shows its parts: bars, side panels, menus,
the chooser, a question, the find bar, notes, full screen. Each is looked at in both sets of colours (`Chrome/Colours.lean`).
How each system tells its mode is not part of these cases.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App
open Raster.Geom (Box)

/-- The system says that it is dark, or light. No time passes. -/
def Drive.system (d : Drive) (dark : Bool) (highContrast : Bool := false) : Test Unit := do
  d.send (.appearance { dark, highContrast })
  same "the colours" (← d.state).chrome.dark dark

/-- What must stay when the mode changes, as text. -/
def staying (s : State) : String :=
  s!"{digest s none} top {s.canvas.top} left {s.canvas.left} {repr s.chrome.field} {repr s.chrome.typing} {repr s.chrome.gotoText} \
    {repr s.chrome.popup} {repr s.chrome.row} {repr s.chrome.ring} {repr s.chrome.files.isSome} {s.chrome.fullScreen} \
    side {s.side.panel.info.title} {s.overlay.findText} {s.overlay.asked} question {s.files.question.isSome} \
    chooser {s.files.chooser.map fun c => (c.folder, c.name, c.top)} selected {s.overlay.selected} {s.edit.note.isOpen} {s.edit.ui.popover}"

/-- **Every text and icon in view stands out from what is behind it**, as the picture has it, and the two colours are in
`Colours.pairs`, over which the contrast is proved. What is behind it is the most frequent colour in its place. What lies
under the shade of a panel, or cannot be used now, is left out. -/
def Drive.contrast (d : Drive) (what : String) : Test Unit := do
  let s ← d.state
  let c := s.colours
  let pairs := (c.pairs s.chrome.dark).map fun p => (Chrome.packed p.front, Chrome.packed p.back)
  let gaps := if s.chrome.dark then [] else (c.pairs false).filterMap fun p =>
    if Colours.lightGaps.contains p.name then some (Chrome.packed p.front, Chrome.packed p.back) else none
  let picture ← d.picture
  let k := s.opts.scale.factor
  let mut looked := 0
  let nodes := (← d.nodes).takeWhile fun t => t.node.id.kind != .custom "Shade"
  for t in nodes do
    unless t.node.id.kind == .custom Chrome.Still.node do continue
    let p := t.node.source.props
    let some still := Chrome.Still.ofTag p.label p.text | continue
    if p.text.isEmpty || [c.inkOff, c.locked].any (Chrome.packed · == still.colour) then continue
    let r := t.node.frame ∩ t.node.clip.getD t.node.frame
    if decide r.IsEmpty then continue
    let mut seen : Std.HashMap Nat Nat := {}
    for y in [(r.y0.toRat * k).ceil.toNat : (r.y1.toRat * k).floor.toNat] do
      for x in [(r.x0.toRat * k).ceil.toNat : (r.x1.toRat * k).floor.toNat] do
        let q := Chrome.packed (picture.get x y)
        seen := seen.insert q (seen.getD q 0 + 1)
    let (behind, _) := seen.fold (fun (best : Nat × Nat) q n => if best.2 < n then (q, n) else best) (0, 0)
    looked := looked + 1
    let use : LeanGtk.ContrastUse := if still.kind == .icon then .boundary else .text
    unless LeanGtk.WCAG.passes (Chrome.unpacked still.colour) (Chrome.unpacked behind) use || gaps.contains (still.colour, behind) do
      fault s!"{what}: \"{p.text}\", {still.colour} on {behind}, does not stand out"
    unless pairs.contains (still.colour, behind) do
      fault s!"{what}: \"{p.text}\", {still.colour} on {behind}, is no pair of `Colours.pairs`"
  check s!"{what}: there are texts" (0 < looked)

/-- **Looks at the window in both modes.** The change is one frame, and keeps everything else; back in the light, the
picture is the same to the byte. With `--pictures` both are written. -/
def Drive.both (d : Drive) (what : String) : Test Unit := do
  let keep := (← read).keep
  let state := staying (← d.state)
  let light ← d.picture
  d.contrast s!"{what}, light"
  if keep then d.snap s!"{what}-light"
  let frames ← d.frames.get
  d.system true
  same s!"{what}: frames of the change" (← d.frames.get) (frames + 1)
  same s!"{what}: what the window shows stays" (staying (← d.state)) state
  d.contrast s!"{what}, dark"
  if keep then d.snap s!"{what}-dark"
  let dark ← d.picture
  check s!"{what}: the picture changes" (dark.bytes != light.bytes)
  d.system false
  same s!"{what}: everything is there again" (staying (← d.state)) state
  check s!"{what}: light again, the same picture" ((← d.picture).bytes == light.bytes)

/-- The warning of an x64 program on an ARM64 machine, which only Windows shows. -/
def darkWarningCase : Test Unit :=
  scripted (plain (facts 3) []) (opts := { emulated := true }) fun d _ => do
    d.calm
    check "it is open" (← d.state).chrome.warning
    d.both "warning"

/-- The parts of the window one after the other. -/
def surfaces (d : Drive) (size : String) : Test Unit := do
  let both (what : String) := d.both s!"{size}{what}"
  d.whole; d.onDisk; d.elapse 1000; d.calm
  both "window"
  -- The paper of the page is the same in both.
  let paper ← need "the page" (← d.pageBox 0)
  let c ← d.canvas
  let inside := cut paper c
  let light ← d.picture
  d.system true
  let dark ← d.picture
  let mut other := 0
  for y in [inside.y.toNat : (inside.y + inside.h).toNat] do
    for x in [inside.x.toNat : (inside.x + inside.w).toNat] do
      if light.get x y != dark.get x y then other := other + 1
  same s!"{size}: pixels of the page that change" other 0
  -- Around it there is nothing of the light set.
  let ring := Colours.dark.canvas
  same s!"{size}: beside the page" (← d.pixel (c.x + 1) (c.y + c.h / 2)) (ring.r.toNat, ring.g.toNat, ring.b.toNat)
  let lights ← d.count ⟨0, 0, dark.w, c.y⟩ fun (r, g, b) => 235 < r && 235 < g && 235 < b
  check s!"{size}: the bars are dark: {lights} light pixels" (lights * 20 < dark.w * c.y.toNat)
  d.system false
  d.ctrl 'o'; d.calm
  check "the chooser is open" (← d.state).files.chooser.isSome
  both "chooser"
  d.key .escape
  d.key (.function 9); d.calm; both "side"
  d.key (.function 9); d.calm
  d.clickBox (← d.heading 1); d.key .down; both "menu"
  d.key .escape
  d.clickIn 0 (around 400 400) (button := 3); both "context"
  d.key .escape
  d.ctrl 'f'; d.write "second"; d.calm; both "find"
  d.key .escape; d.clear
  d.ctrl 'g'; d.write "2"; both "goto"
  d.key .escape
  d.over 0 words "second"; both "bubble"
  d.press "Highlight"; d.press "Highlight color"; both "picker"
  d.key .escape; d.clear
  d.press "Highlight"; both "highlight-tool"
  d.press "Draw"; both "draw-tool"
  d.press "Select text"; d.clear
  d.noteOn 0 third "third"; d.write "a note"; both "note-writing"
  d.key .enter; both "note-reading"
  d.key .escape; d.clear
  d.press "Add text"; d.clickIn 0 (around 300 300); d.write "typed"; both "text-box"
  d.key .escape; d.press "Select text"; d.clear
  d.ctrl 'q'; d.calm
  check "a question is asked" (← d.asked)
  both "question"
  d.key .escape
  d.menu 4 "Files touched..."; both "files"
  d.key .escape
  d.menu 4 "About LeanPDF"; both "about"
  d.key .escape
  d.key .tab; both "ring"
  d.key .escape

/-- The side panels with rows, the tooltip, full screen and the question about a link. -/
def darkSideCase : Test Unit := do
  scripted (plain (facts 12) chapters) fun d _ => do
    d.calm; d.press "Open"; d.press "Second, two"; d.calm; d.both "outline"
    let (x, y) ← need "a row" (← d.control? "Third")
    d.move x y; d.both "outline-hover"
    let (x, y) ← need "a button" (← d.control? "Zoom in")
    d.move x y; d.elapse 1000
    check "a tooltip" (← d.state).chrome.tip
    d.both "tooltip"
  onFile (← layered.save "layers.pdf") fun d => do d.both "layers"
  onFile (← attached.save "attached.pdf") fun d => do d.press "notes.txt"; d.calm; d.both "attachments"
  let missing : Worker.Protocol.Request → Option Answer
    | .pageInfo .. => said (.pageInfo "" 612 792 0 { faces := [], type0 := true })
    | r => plain (facts 2) [] r
  scripted missing fun d _ => do
    d.calm
    check "the warning about fonts" ((Chrome.below (← d.state)).contains .fonts)
    d.both "fonts"
  scripted (plain { facts 4 with openSettings := { mode := some .fullScreen } }) fun d _ => do
    d.calm
    check "full screen" (← d.state).chrome.fullScreen
    d.both "full-screen"
  let link := linkOver fox s!"/A << /S /URI /URI {pdfText web} >>"
  let book : Booklet := { leaves := [{ lines := [fox], extra := s!"/Annots [{link}]" }] }
  book.onWorker fun d => do
    d.clickIn 0 (boxIn fox "quick"); d.calm
    check "the question about the link" (← d.state).overlay.asked.isSome
    d.both "link"

/-- A page with words, on which marks can be put. -/
def darkCase : Test Unit := board.onScript fun d _ => surfaces d ""

/-- The same on a screen of twice the scale. -/
def darkTwiceCase : Test Unit := do
  let some scale := LeanGtk.Scale.ofRat? 2 | fault "the scale"
  board.onScript (opts := { scale }) fun d _ => surfaces d "2x-"

/-- Dark from the start, another document, many pages in view, a page that is moved, and more contrast. -/
def darkOnCase : Test Unit := onPages 40 fun d => do
  d.system true
  let ring := Colours.dark.canvas
  let paint := (ring.r.toNat, ring.g.toNat, ring.b.toNat)
  -- Beside the pages, between two, and where the scrollbars meet.
  let outside (what : String) : Test Unit := do
    let s ← d.state
    let c ← d.canvas
    let boxes := (← (List.range 40).mapM fun p => d.pageBox p).filterMap id
    let light := Canvas.background
    let mut wrong := 0
    for y in [0 : c.h.toNat / 7] do
      for x in [0 : c.w.toNat / 7] do
        let (u, v) := (c.x + 7 * x, c.y + 7 * y)
        unless boxes.any (·.has u v) do
          if (← d.pixel u v) != paint then wrong := wrong + 1
    same s!"{what}: points beside the pages without the colour" wrong 0
    let corner ← d.pixel (s.window.1 - 2) (c.y + c.h + 2)
    check s!"{what}: nothing of the light set" (corner != (light.r.toNat, light.g.toNat, light.b.toNat))
  d.calm; outside "one page"
  d.wheel (← d.middle).1 (← d.middle).2 5; d.calm; outside "scrolled"
  for _ in [:12] do d.key (.character '-')
  d.calm; outside "many pages"
  for _ in [:20] do d.key (.character '+') { shift := true }
  d.calm; outside "a page wider than the window"
  d.system true (highContrast := true)
  d.key (.character '0'); d.calm; outside "with more contrast"
  -- Our boxes have fixed sizes, so larger texts of the system change nothing.
  d.system true
  let usual ← d.picture
  d.send (.appearance { dark := true, textScale := 3 / 2 })
  check "larger texts of the system" ((← d.picture).bytes == usual.bytes)
  -- The pages are as they are drawn, in the dark too.
  d.showsPage (← d.state).canvas.page

/-- The mode stays when another document is opened. -/
def darkOpenCase : Test Unit := board.onScript fun d _ => do
  d.whole; d.onDisk
  d.system true
  let (x, y) ← d.middle
  check "the file is taken" (← d.dropAt ["/tmp/b.pdf"] x y)
  d.calm
  same "it is open" ((← d.state).files.grant.map (·.path)) (some "/tmp/b.pdf")
  check "dark still" (← d.state).chrome.dark
  d.contrast "the other document, dark"

/-- The cases of this file. -/
def darkCases : List Case := [
  { name := "gui.look.dark/parts", what := "every part of the window in both modes: one frame, contrast, back to the same bytes", run := darkCase },
  { name := "gui.look.dark/warning", what := "the warning about x64 emulation in both modes", run := darkWarningCase },
  { name := "gui.look.dark/twice", what := "the same at scale 2", run := darkTwiceCase },
  { name := "gui.look.dark/side", needs := .worker, what := "outline, layers, attachments, a tooltip, the warning about fonts, full screen, the question about a link", run := darkSideCase },
  { name := "gui.look.dark/around", what := "the colour around the pages while they move and change their size", run := darkOnCase },
  { name := "gui.look.dark/open", what := "another document in the dark", run := darkOpenCase }]

end LeanPdf.Shell.Gui.Test
