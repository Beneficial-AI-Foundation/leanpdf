import LeanPdf.Shell.Gui.Test.Words

/-!
# Cases: select, find, links and fills (tasks 30.12a, 30.15a)

Test-only, never shipped. What the Tk viewer does, seen from outside: `SRC/TOOLS/viewer-smoke.sh` 1d
(selecting, copying, finding), 1e (jumps), 10.10 (colours over ink and paper), 12.5 (text that a page does not
show), 28.18 (addresses). New against it: a selection over several pages, and a search that goes along with the
typing.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App LeanPdf.Shell.Worker.Protocol
open Raster.Geom (Box)

/-! ## Selecting and copying -/

/-- The first line of the pages below. -/
def fox : Line := ("The quick brown fox jumps", 72, 700)
/-- The second. -/
def dog : Line := ("over the lazy dog today", 72, 686)
/-- The last of the first page. -/
def foot : Line := ("last words of page one", 72, 60)
/-- The first of the second page. -/
def head : Line := ("Second page begins", 72, 740)

/-- Two pages with these lines. -/
def prose : Booklet := { leaves := [⟨[fox, dog, foot], [], [], "", "", 0⟩, ⟨[head], [], [], "", "", 0⟩] }

/-- Selecting on one page, and copying. -/
def copyCase : Test Unit := prose.onWorker fun d => do
  same "copying without a selection" (← d.copy) "nothing"
  d.tells "nothing selected (drag over text, double-click a word, or Ctrl+A)"
  d.over 0 fox "quick brown"
  same "a drag" (← d.chosen) "quick brown"
  d.tells "page 1: selected 11 characters (Ctrl+C copies)"
  same "Ctrl+C" (← d.copy) "quick brown"
  d.tells "copied 11 characters"
  same "the selection stays" (← d.chosen) "quick brown"
  -- Backwards, and over two lines.
  let (b, f, l) := (boxIn fox "quick", boxIn fox "fox", boxIn dog "lazy")
  d.pull 0 ((boxIn fox "brown").urx - 1, b.lly + 5) 0 (b.llx + 1, b.lly + 5)
  same "a drag from right to left" (← d.chosen) "quick brown"
  d.sweep 0 f 0 l
  same "a drag over two lines" (← d.copy) "fox jumps\nover the lazy"
  d.pull 0 (l.urx - 1, l.lly + 5) 0 (f.llx + 1, f.lly + 5)
  same "upwards" (← d.copy) "fox jumps\nover the lazy"
  -- Clicks.
  d.clickIn 0 (boxIn dog "dog")
  same "a click selects nothing, and clears the selection" (← d.chosen) ""
  d.clickIn 0 (boxIn dog "dog") 2
  same "a double click" (← d.copy) "dog"
  d.clickIn 0 (boxIn dog "dog") 3
  same "a triple click" (← d.copy) "over the lazy dog today"
  d.clickIn 0 (boxIn dog "dog"); d.clickIn 0 (boxIn dog "dog")
  same "two slow clicks" (← d.chosen) ""
  -- After a double click a drag goes on by words.
  d.elapse 600
  let (x, y) ← d.spot 0 ((boxIn fox "quick").llx + 14) (b.lly + 5)
  let (u, v) ← d.spot 0 (f.llx + 2) (f.lly + 5)
  d.click x y; d.drag x y u v
  same "a drag by words" (← d.copy) "quick brown fox"
  -- Everything, by key and by menu; Copy from both menus.
  let all := "The quick brown fox jumps\nover the lazy dog today\n\nlast words of page one"
  d.ctrl 'a'
  same "Ctrl+A" (← d.copy) all
  d.key .escape
  same "Escape clears the selection" (← d.chosen) ""
  d.copied.set #[]
  d.menu 1 "Select All on Page"; d.menu 1 "Copy"
  same "Edit > Copy" (← d.clip) all
  d.copied.set #[]
  d.over 0 fox "brown"
  d.clickIn 0 (boxIn fox "brown") (button := 3)
  d.choose "Copy"
  same "Copy in the context menu" (← d.clip) "brown"
  -- What is selected is text, not a place on the screen.
  d.key (.character '+') { shift := true }; d.key (.character 'r'); d.calm
  same "after a zoom and a rotation" (← d.copy) "brown"
  d.ctrl 'w'; d.calm
  same "nothing is left when the document is closed" (← d.copy) "nothing"

/-- Over several pages; texts that come late; a page without text. -/
def acrossCase : Test Unit := do
  let blank : Leaf := ⟨[], [], [], "", "", 0⟩
  let book : Booklet := { leaves := [⟨[fox, foot], [], [], "", "", 0⟩, ⟨[head, dog], [], [], "", "", 0⟩, blank] }
  book.onScript fun d s => do
    -- The worker is slow with texts.
    s.answer.set fun | .pageIndex .. => none | r => book.answer r
    let (x, y) ← d.middle
    d.wheel x y 8; d.calm
    d.sweep 0 (boxIn foot "words") 1 (boxIn head "Second")
    same "no text is there yet" (← d.copy) "nothing"
    s.answer.set book.answer
    d.elapse 200
    d.tells "pages 1 to 2: selected 25 characters (Ctrl+C copies)"
    same "over the edge of a page" (← d.copy) "words of page one\n\nSecond"
    -- The same upwards.
    d.sweep 0 (boxIn foot "words") 1 (boxIn head "Second")
    let text ← d.chosen
    let (a, b) := (boxIn head "Second", boxIn foot "words")
    d.pull 1 (a.urx - 1, a.lly + 5) 0 (b.llx + 1, b.lly + 5)
    same "upwards" (← d.chosen) text
  -- The pages move while the pointer is held at the edge.
  book.onScript fun d _ => do
    let (x, y) ← d.spot 0 ((boxIn fox "quick").llx + 1) ((boxIn fox "quick").lly + 5)
    let c ← d.canvas
    let before := (← d.state).canvas.top
    d.elapse 600
    d.move x y; d.down x y
    d.move (x + 5) (c.y + c.h - 60); d.move (x + 10) (c.y + c.h - 1)
    d.elapse 3000
    let after := (← d.state).canvas.top
    check "the pages move with the pointer at the edge" (before + 500 < after)
    d.move x (c.y + c.h / 2)
    d.elapse 100
    let rest := (← d.state).canvas.top
    d.elapse 500
    same "away from the edge they stand" (← d.state).canvas.top rest
    d.up x (c.y + c.h / 2)
    d.elapse 100
    let text ← d.chosen
    check s!"all from the start of the drag: {text}" (text.startsWith "quick brown fox jumps\nlast words of page one\n\nSecond page begins")
  -- Pages side by side.
  book.onScript (opts := { mode := (.page, .odd) }) fun d _ => do
    d.sweep 0 (boxIn foot "page") 1 (boxIn dog "over")
    same "from the left page to the right one" (← d.copy) "page one\n\nSecond page begins\nover"
    d.clear
    d.clickIn 1 (boxIn dog "lazy") 3
    same "a line of the right page" (← d.copy) dog.1
  -- Nothing to select.
  book.onScript fun d _ => do
    d.key .end; d.calm
    d.ctrl 'a'
    d.tells "page 3: no text"
    d.pull 2 (200, 300) 2 (300, 400)
    d.tells "page 3: no text"
    same "nothing is copied" (← d.copy) "nothing"

/-- Turned pages: by the document, by the view, by both. -/
def rotatedCase : Test Unit := do
  for turn in [0, 1, 2, 3] do
    let book : Booklet := { leaves := [⟨[fox, dog], [], [], "", "", turn⟩] }
    book.onWorker fun d => do
      d.whole
      for view in [0, 1, 2, 3] do
        let what := s!"page turned by {90 * turn}, view by {90 * view}"
        same what (View.rotDeg (← d.state).canvas.rot) (90 * view)
        d.over 0 fox "quick brown"
        same s!"{what}: a drag" (← d.copy) "quick brown"
        d.clear
        d.clickIn 0 (boxIn dog "lazy") 2
        same s!"{what}: a double click" (← d.copy) "lazy"
        -- The band is on the word, and nowhere else on the line.
        let blue : Nat × Nat × Nat → Bool := fun (r, _, b) => r + 20 < b
        let on ← d.boxOf 0 (boxIn dog "lazy")
        let beside ← d.boxOf 0 (boxIn dog "over")
        let n ← d.count on blue
        check s!"{what}: {n} of {on.w * on.h} pixels of the word are blue" (on.w * on.h * 8 ≤ n * 10)
        same s!"{what}: blue pixels beside it" (← d.count beside blue) 0
        d.clear
        d.key (.character 'r'); d.calm

/-- Text that the page does not show is copied, and the user is told. -/
def unseenCase : Test Unit := do
  let book : Booklet := { leaves := [
    { lines := [fox], content := "BT /F1 10 Tf 3 Tr 72 600 Td (secret words) Tj ET\n" }] }
  book.onWorker fun d => do
    d.ctrl 'a'
    check "Select All takes it" ((← d.copy).endsWith "secret words")
    let hidden := "; the copied text includes 12 characters that are not visible on the page (invisible text, e.g. an OCR layer)"
    check s!"and Copy says so: {← d.status}" ((← d.status).endsWith hidden)
    d.over 0 fox "quick"
    same "text that is seen" (← d.copy) "quick"
    d.tells "copied 5 characters"

/-- Ligatures, accents, and letters of a script that is read from right to left. -/
def lettersCase : Test Unit := do
  -- Codes 1 to 6 of the font: the ligatures fi and ffi, e with acute, alef, bet, gimel.
  let map := "/CIDInit /ProcSet findresource begin 12 dict begin begincmap\n1 begincodespacerange <00> <FF> endcodespacerange\n\
    6 beginbfchar\n<01> <00660069>\n<02> <006600660069>\n<03> <00E9>\n<04> <05D0>\n<05> <05D1>\n<06> <05D2>\nendbfchar\n\
    endcmap end end\n"
  let book : Booklet := {
    leaves := [{ lines := [fox], content :=
      "BT /F2 10 Tf 72 600 Td <01> Tj ET BT /F1 10 Tf 78 600 Td (nd the o) Tj ET BT /F2 10 Tf 126 600 Td <02> Tj ET \
       BT /F1 10 Tf 132 600 Td (ce caf) Tj ET BT /F2 10 Tf 168 600 Td <03> Tj ET BT /F2 10 Tf 72 500 Td <060504> Tj ET\n" }]
    fonts := s!"/F2 {freeObject 1 + 1} 0 R"
    objects := [s!"<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding /FirstChar 0 /LastChar 6 \
      /Widths [600 600 600 600 600 600 600] /ToUnicode {freeObject 1 + 2} 0 R >>", stream "" map] }
  book.onWorker fun d => do
    let at' (x : Int) (n : Int) (y : Int) : Box := ⟨x, y - 2, x + 6 * n, y + 8⟩
    d.sweep 0 (at' 72 1 600) 0 (at' 168 1 600)
    same "ligatures and an accent" (← d.copy) "find the office café"
    d.clickIn 0 (at' 78 3 600) 2
    same "a double click on a word with a ligature" (← d.copy) "find"
    -- One glyph is one glyph: a ligature is selected whole.
    d.sweep 0 (at' 126 1 600) 0 (at' 126 1 600)
    same "the ligature alone" (← d.copy) "ffi"
    -- The letters stand from right to left; the text is in the order of the page, as in the Tk viewer.
    d.clickIn 0 (at' 78 1 500) 2
    same "Hebrew letters" (← d.copy) "\u05d2\u05d1\u05d0"
    d.pull 0 (89, 503) 0 (79, 503)
    same "from the right one to the middle one" (← d.copy) "\u05d1\u05d0"
    d.ctrl 'f'; d.write "office"; d.key .enter; d.calm
    d.begins "\"office\": hit 1/1 on page 1"

/-! ## Finding -/

/-- Five pages: hits on the second (two), the third (one) and the fifth (one). -/
def zoo : Booklet := { leaves := [
  { lines := [("no animals here", 72, 700)] },
  { lines := [("the Cat sees a cat", 72, 700), ("dogs", 72, 300)] },
  { lines := [("one more CAT", 72, 100)] },
  { lines := [("nothing", 72, 700)] },
  { lines := [("a cat at the end", 72, 700), ("zebra  crossing", 72, 400)] }] }

/-- Hits, counts, next, previous, wrap. -/
def findCase : Test Unit := zoo.onWorker fun d => do
  let hit : IO (Option (Nat × Nat)) := return (← d.state).overlay.hit
  d.ctrl 'f'
  d.reads "Find:"
  d.write "cat"; d.calm; d.elapse 300
  same "the search goes along with the typing" (← hit) (some (1, 0))
  d.isOn "the first hit" 1
  d.begins "\"cat\": hit 1/2 on page 2"
  d.key .enter; d.calm
  same "Return goes on" (← hit) (some (1, 1))
  d.key .enter; d.calm
  same "to the next page with one" (← hit) (some (2, 0))
  -- The hit is in view.
  discard <| d.spot 2 ((boxIn ("one more CAT", 72, 100) "CAT").llx + 1) 103
  d.key (.function 3); d.calm
  same "F3" (← hit) (some (4, 0))
  d.tells "\"cat\": hit 1/1 on page 5, 4 of 4 in the document"
  d.key (.function 3); d.calm
  same "from the last hit to the first" (← hit) (some (1, 0))
  d.tells "\"cat\": hit 1/2 on page 2, 1 of 4 in the document (wrapped)"
  d.key (.function 3) { shift := true }; d.calm
  same "Shift+F3 back over the start" (← hit) (some (4, 0))
  d.tells "\"cat\": hit 1/1 on page 5, 4 of 4 in the document (wrapped)"
  d.key .enter { shift := true }; d.calm
  same "Shift+Return" (← hit) (some (2, 0))
  d.press "Previous"; d.calm
  same "Previous: the last hit of the page before" (← hit) (some (1, 1))
  d.press "Next"; d.calm
  same "Next" (← hit) (some (2, 0))
  -- Spaces count as one, and upper case as lower case.
  d.key .escape
  check "Escape closes the bar" !(← d.state).overlay.findOpen
  same "and forgets the hits" (← hit) none
  d.key .home; d.calm
  d.menu 1 "Find..."
  d.ctrl 'a'; d.write "ZEBRA   crossing"; d.key .enter; d.calm
  same "another query" (← hit) (some (4, 0))
  d.tells "\"zebra crossing\": hit 1/1 on page 5, 1 of 1 in the document (wrapped)"
  d.ctrl 'a'; d.write "unicorn"; d.key .enter; d.calm
  d.tells "\"unicorn\": not found"
  same "no hit is left" (← hit) none
  d.ctrl 'a'; d.key .delete; d.key .enter
  d.tells "search: empty query"
  d.press "Close"
  check "Close" !(← d.state).overlay.findOpen

/-- How many texts were asked for. -/
def Script.texts (s : Script) : IO Nat :=
  return ((← s.all.get).filter fun | .pageIndex .. => true | _ => false).size

/-- Pages are asked for only as far as the search has to go; it stops at 400 pages or after 60 s. -/
def stopCase : Test Unit := do
  let far : Booklet := { leaves := (List.range 450).map fun i =>
    { lines := [(if i == 5 then "a cat" else if i == 430 then "zebra" else "nothing", 72, 700)] } }
  far.onScript fun d s => do
    same "no text before it is needed" (← s.texts) 0
    d.ctrl 'f'; d.write "cat"; d.calm; d.elapse 100
    same "found" (← d.state).overlay.hit (some (5, 0))
    let asked ← s.texts
    check s!"{asked} pages were asked for, not the whole document" (6 ≤ asked && asked ≤ 24)
    d.key .escape; d.key .home; d.calm
    d.ctrl 'f'; d.ctrl 'a'
    -- The word at once, not letter by letter: every letter begins a search with an allowance of its own.
    d.native (.text (.commit "zebra")); d.elapse 2000; d.calm
    d.begins "\"zebra\": not found in the "
    check s!"it says how to go on: {← d.status}" ((← d.status).endsWith "pages searched so far (this search's work allowance is used up); search again to go on")
    let asked ← s.texts
    check s!"after {asked} pages" (400 ≤ asked && asked < 440)
    d.key .enter; d.elapse 1000; d.calm
    same "the next one goes on from there" (← d.state).overlay.hit (some (430, 0))
    d.isOn "it goes there" 430
  -- A worker that does not answer.
  zoo.onScript fun d s => do
    s.answer.set fun | .pageIndex p _ => if p == 0 then zoo.answer (.pageIndex p none) else none | r => zoo.answer r
    d.ctrl 'f'; d.write "x"
    d.elapse 59000
    check "after 59 s it still searches" (← d.state).overlay.search.isSome
    d.elapse 2000
    d.tells "\"x\": not found in the 1 pages searched so far (this search's work allowance is used up); search again to go on"
    check "then it has ended" (← d.state).overlay.search.isNone
    s.answer.set zoo.answer
    d.ctrl 'a'; d.write "end"; d.elapse 200
    same "and another search works" (← d.state).overlay.hit (some (4, 0))

/-! ## Links -/

/-- A link annotation over a line. -/
def linkOver (l : Line) (action : String) : String :=
  let b := boxIn l l.1
  s!"<< /Type /Annot /Subtype /Link /Rect [{b.llx.floor} {b.lly.floor} {b.urx.floor} {b.ury.floor}] /Border [0 0 0] {action} >>"

/-- Lines with these links on them, one below the other. -/
def linked (names : List String) : List Line := names.zipIdx.map fun (n, i) => (n, 72, 700 - 30 * i)

/-- Links into the document, and Back. -/
def jumpLinkCase : Test Unit := do
  for turn in [0, 1] do
    let lines := linked ["to page three", "to no page", "to a name"]
    let acts := [s!"/Dest [{pageObject 2} 0 R /XYZ 0 400 null]", "/Dest [99 0 R /Fit]", "/Dest (nowhere)"]
    let annots := " ".intercalate ((lines.zip acts).map fun (l, a) => linkOver l a)
    let book : Booklet := { leaves := [{ lines, turn, extra := s!"/Annots [{annots}]" }, { lines := [head] },
      { lines := [("the target", 72, 380)] }, { lines := [head] }] }
    book.onWorker fun d => do
      d.whole
      for view in [0, 1] do
        let what := s!"page turned by {90 * turn}, view by {90 * view}"
        d.clickIn 0 (boxIn (lines[0]?.getD fox) "page"); d.calm
        d.isOn s!"{what}: the link" 2
        discard <| d.spot 2 80 382
        d.key .left { alt := true }; d.calm
        d.isOn s!"{what}: Back" 0
        d.key .right { alt := true }; d.calm
        d.isOn s!"{what}: Forward" 2
        d.menu 3 "Back"; d.calm
        d.isOn s!"{what}: Back again" 0
        -- Beside a link, or with a drag over it, nothing happens.
        let b := boxIn (lines[0]?.getD fox) "page"
        d.clickIn 0 ⟨b.llx, b.lly - 15, b.urx, b.lly - 5⟩; d.calm
        d.isOn s!"{what}: beside the link" 0
        d.over 0 (lines[0]?.getD fox) "page three"; d.calm
        d.isOn s!"{what}: a drag over the link" 0
        same s!"{what}: it selects" (← d.chosen) "page three"
        d.clear
        d.clickIn 0 (boxIn (lines[1]?.getD fox) "page"); d.calm
        d.isOn s!"{what}: a link to no page" 0
        check s!"{what}: and says so: {← d.status}" (((← d.status).splitOn "page").length > 1 && (← d.chosen) == "")
        d.clickIn 0 (boxIn (lines[2]?.getD fox) "name"); d.calm
        d.isOn s!"{what}: a name that is not there" 0
        check s!"{what}: says the name: {← d.status}" (((← d.status).splitOn "nowhere").length == 2)
        d.key (.character 'r'); d.calm

/-- A press with Control held is a press, as in the Tk viewer: Control only changes what the wheel does. -/
def heldKeyCase : Test Unit := do
  let to : Line := ("to page three", 72, 640)
  let book : Booklet := { leaves := [
    { lines := [fox, to], links := [⟨boxIn to to.1, .goto 2 none none⟩] }, { lines := [head] }, { lines := [dog] }] }
  book.onScript fun d _ => do
    d.keyEvent .control true
    d.over 0 fox "quick brown"
    same "a drag" (← d.chosen) "quick brown"
    check "nothing of the wheel's grid has the focus" ((← d.machine.get).window.map (·.2.host.route.focus)).join.isNone
    d.clickIn 0 (boxIn to "page"); d.calm
    d.isOn "a click on a link" 2
    d.keyEvent .control false { control := true }
    d.key .home; d.calm; d.clear
    -- Control is released before the button.
    let b := boxIn fox "brown fox"
    let (x, y) ← d.spot 0 (b.llx + 1) (b.lly + 5)
    let (u, v) ← d.spot 0 (b.urx - 1) (b.lly + 5)
    d.elapse 600
    d.keyEvent .control true
    d.move x y; d.down x y; d.move (x + 20) y
    d.keyEvent .control false { control := true }
    d.move u v; d.up u v
    same "Control released during a drag" (← d.chosen) "brown fox"
    d.clear
    let (x, y) ← d.middle
    let zoom := (← d.state).canvas.zooms[0]?
    d.wheel x y 1; d.calm
    check "then the wheel scrolls" ((← d.state).canvas.zooms[0]? == zoom && 0 < (← d.state).canvas.top)

/-- An address that a shell, a browser or a reader could take for something else. -/
def web : String := "https://example.org/a%20b?x=1&y=2;z=$HOME%41'd[exit_7]*|<>"

/-- The question before an address leaves the document. -/
def addressCase : Test Unit := do
  let long := "https://example.org/" ++ "".pushn 'l' 5000 ++ "/end"
  let mid := "https://example.org/" ++ "".pushn 'm' 500 ++ "/end"
  let bad := ["file:///etc/passwd", "http://example.org/\"-new-window", "http://good.example\\@bad.example/", "javascript:x"]
  let addresses := [web, mid, long] ++ bad
  let plain : Line := ("text without a link", 72, 400)
  let lines := linked ((List.range addresses.length).map fun i => s!"link number {i}")
  let annots := " ".intercalate ((lines.zip addresses).map fun (l, a) => linkOver l s!"/A << /S /URI /URI {pdfText a} >>")
  let book : Booklet := { leaves := [{ lines := lines ++ [plain], extra := s!"/Annots [{annots}]" }] }
  book.onWorker fun d => do
    let asked : IO (Option String) := return (← d.state).overlay.asked
    let click (i : Nat) : Test Unit := do
      d.clickIn 0 (boxIn (lines[i]?.getD fox) "number"); d.calm
    let button (name : String) : IO Bool := return (← d.control? name).isSome
    -- The lines of the address that the window shows.
    let seen (u : String) : Test Bool := do
      let shown ← d.shown
      return (Overlay.addressLines u).all shown.contains
    click 0
    same "it asks" (← asked) (some web)
    check "the address is shown whole" (← seen web)
    check "and read out whole" ((← d.nodes).any (·.node.source.props.accessibilityLabel == some web))
    for w in ["author", "web", "browser, another program", "internet"] do d.reads w
    for b in ["Cancel", "Copy Address", "Open in Browser"] do check s!"the button {b}" (← button b)
    -- Every way out that opens nothing.
    let gone (what : String) : Test Unit := do
      same s!"{what}: the question is gone" (← asked) none
      d.tells s!"external link not followed: {web}"
    d.press "Cancel"; gone "Cancel"
    click 0; d.key .enter; gone "Return, for Cancel is the default"
    click 0; d.key .escape; gone "Escape"
    click 0; d.key .space; gone "Space, too"
    -- Tab stays in the question, and lean-gtk presses the button that has the ring.
    click 0
    let ring : Test String := do let o := (← d.state).overlay; return (o.asked.map o.askedButton).getD "nothing"
    let bars := (← d.state).chrome.ring
    for want in ["link open", "link copy", "link cancel", "link open"] do
      d.key .tab; same "Tab" (← ring) want
    for want in ["link cancel", "link copy"] do
      d.key .tab { shift := true }; same "Shift+Tab" (← ring) want
    check "no control behind the question has the keyboard" ((← d.state).chrome.ring == bars && bars.isNone)
    for k in [LeanGtk.LogicalKey.enter, .space] do
      if (← asked).isNone then click 0; d.key .tab { shift := true }
      d.copied.set #[]
      d.key k
      same "the ring's button copies" ((← d.copied.get).toList, (← asked)) ([web], none)
      d.tells s!"copied the link address to the clipboard (not opened): {web}"
    d.instead.set fun
      | .link (.openUri u) => some (.link (if u == web then u else "another address") (.ok ()))
      | _ => none
    for k in [LeanGtk.LogicalKey.enter, .space] do
      click 0; d.key .tab
      -- A click beside the buttons does not take the keyboard from them.
      d.click 20 200; d.key k; d.elapse 100
      d.tells s!"opened in the browser: {web}"
      same "the question is gone" (← asked) none
    d.instead.set fun _ => none
    -- While it is open nothing else happens.
    click 0
    let (x, y) ← d.middle
    let page := (← d.state).canvas.top
    d.wheel x y 3; d.key .pageDown; d.click 20 200; d.key (.character 'r'); d.elapse 100
    same "it stays open" (← asked) (some web)
    same "the pages do not move" (← d.state).canvas.top page
    same "nor turn" (View.rotDeg (← d.state).canvas.rot) 0
    -- Copying.
    d.copied.set #[]
    d.press "Copy Address"
    same "Copy Address" (← d.copied.get).toList [web]
    d.tells s!"copied the link address to the clipboard (not opened): {web}"
    same "it closes the question" (← asked) none
    click 0
    same "Ctrl+C" (← d.copy) web
    same "closes it too" (← asked) none
    -- The next click and key are the user's again.
    d.clickIn 0 (boxIn (lines[0]?.getD fox) "number") 2; d.calm
    d.key .escape; d.key .escape
    d.clickIn 0 (boxIn plain "without") 2
    same "text can be selected again" (← d.chosen) "without"
    d.clear
    -- The yes sends this address once; what became of it is said. (A browser of the test: `gui.link.open`.)
    d.instead.set fun _ => none
    click 0
    d.refusing 1 do d.press "Open in Browser"; d.elapse 100
    d.begins "cannot open the address: it was not allowed; nothing was opened ("
    same "after a refusal nothing is under way" (← d.state).overlay.handing 0
    for (r, said) in [(.ok (), "opened in the browser: "), (.error "no browser", "cannot open the address: no browser (")] do
      d.instead.set fun
        | .link (.openUri u) => some (.link (if u == web then u else "another address") r)
        | _ => none
      click 0; d.press "Open in Browser"; d.elapse 100
      d.begins said
      check s!"the address: {← d.status}" (((← d.status).splitOn web).length == 2)
      same "nothing is waited for" (← d.state).overlay.handing 0
    d.instead.set fun _ => none
    -- Addresses that cannot be opened.
    for (u, i) in bad.zipIdx do
      click (i + 3)
      same s!"{u}: it asks" (← asked) (some u)
      check s!"{u}: shown exactly" (← seen u)
      check s!"{u}: no button for the browser" !(← button "Open in Browser")
      d.reads "It can't be opened from here"
      d.copied.set #[]
      d.press "Copy Address"
      same s!"{u}: it can be copied" (← d.clip) u
    -- Long ones.
    click 1
    check "500 characters are all in view" (← seen mid)
    d.key .escape
    click 2
    d.reads s!"The address has {long.length} characters and does not fit here: scroll down to read all of it."
    let parts := Overlay.addressLines long
    let has (n : Nat) : IO Bool := return (← d.shown).contains ((parts[n]?).getD "?")
    let last := parts.length - 1
    check "it opens at the start" ((← has 0) && !(← has last))
    d.key .end
    check "End" (← has last)
    d.key .home
    check "Home" ((← has 0) && !(← has last))
    let mut read : List String := []
    for _ in [: parts.length / Overlay.addressFits + 1] do
      read := (← d.shown) ++ read
      d.key .pageDown
    check "Page Down shows every line" (parts.all read.contains)
    d.key .home
    d.wheel x y 3
    check "the wheel" !(← has 0)
    same "copied whole" (← d.copy) long
    let t ← d.status
    check s!"short in the status line: {t.length}" (t.length < 200)

/-! ## Colours -/

/-- The colours of selection and hits over paper and ink. -/
def fillsCase : Test Unit := do
  let (a, b) : Line × Line := (("cat and cat", 72, 700), ("dark under", 72, 640))
  let ink := boxIn b "under"
  let book : Booklet := { leaves := [{ lines := [a, b], ink := [(ink.llx.floor, ink.lly.floor + 3, 30, 4)] }] }
  book.onScript fun d _ => do
    -- The scripted pages are white: the paper.
    d.over 0 a "and"
    d.filled "the selection on paper" 0 (boxIn a "and") (185, 206, 250)
    d.filled "paper beside it" 0 ⟨200, 690, 300, 710⟩ white
    d.ctrl 'f'; d.write "cat"; d.elapse 200
    let second := boxIn ("....... cat", 72, 700) "cat"
    d.filled "the current hit" 0 (boxIn a "cat") (255, 210, 127)
    d.filled "another hit" 0 second (255, 255, 127)
    d.key .enter; d.elapse 100
    d.filled "the current hit after Return" 0 second (255, 210, 127)
    d.key .escape
    d.filled "no hit after Escape" 0 second white
  book.onWorker fun d => do
    let core : Box := ⟨ink.llx + 2, ink.lly + 4, ink.urx - 2, ink.lly + 6⟩
    d.filled "ink" 0 core (0, 0, 0)
    d.over 0 b "under"
    d.filled "the selection over ink" 0 core (20, 41, 85)
    d.clear; d.ctrl 'f'; d.write "under"; d.elapse 300; d.calm
    d.filled "the hit over ink" 0 core (128, 83, 0)
  -- The bands of lines that follow each other touch, and do not overlap: one colour, without a seam.
  let lines : List Line := (List.range 40).map fun (i : Nat) => (s!"line number {i + 10} of forty", 72, 720 - 12 * i)
  let column : Booklet := { leaves := [{ lines }] }
  column.onScript fun d _ => do
    d.whole
    d.ctrl 'a'
    same "a band a line" ((← d.state).overlay.bands.map fun b => b.2.get.size) [40]
    d.filled "forty lines, one colour" 0 ⟨74, 720 - 12 * 39, 200, 726⟩ (185, 206, 250)

/-- The cases of this file. -/
def selectCases : List Case := [
  { name := "gui.select.copy", needs := .worker, what := "drags, words, lines, all; Copy by key and menus", run := copyCase },
  { name := "gui.select.copy/pages", what := "over several pages, texts that come late, the edge, no text", run := acrossCase },
  { name := "gui.select.copy/rotated", needs := .worker, what := "sixteen ways to turn a page", run := rotatedCase },
  { name := "gui.select.copy/unseen", needs := .worker, what := "text that the page does not show", run := unseenCase },
  { name := "gui.select.copy/letters", needs := .worker, what := "ligatures, accents, right to left", run := lettersCase },
  { name := "gui.find.wrap", needs := .worker, what := "hits, counts, next, previous, over the end", run := findCase },
  { name := "gui.find.wrap/stop", what := "pages asked for as needed; 400 pages, 60 s", run := stopCase },
  { name := "gui.nav.jump/links", needs := .worker, what := "links in the document and Back, also on turned pages", run := jumpLinkCase },
  { name := "gui.nav.jump/control", what := "a drag and a click on a link while Control is held", run := heldKeyCase },
  { name := "gui.link.confirm", needs := .worker, what := "the question about an address: whole, Cancel, copying, hostile, long"
    run := addressCase },
  { name := "gui.look.fills", needs := .worker, what := "the colours of selection and hits over paper and ink", run := fillsCase }]

end LeanPdf.Shell.Gui.Test
