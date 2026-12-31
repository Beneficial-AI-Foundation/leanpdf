import LeanPdf.Shell.Gui.Test.Answers

/-!
# Cases: the window around the pages (task 30.15)

Test-only, never shipped. Menus against the command table, keys, the tool bar and its fields, title, status
line, full screen, warnings, the list of files touched, and what Escape and a click elsewhere close. Menus
and controls are used as a user does, with the pointer at the place where they are drawn.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App

/-- The commands of a menu with whether they can run now, as the command table says. -/
def tableOf (s : State) (m : Menu.Menu) : List (String × String × Bool) :=
  m.entries.filterMap fun e => e.cmd?.map fun c => (c.label, c.accelOn s.opts.platform, s.can c)

/-- Opens every menu and compares its rows with the command table. -/
def Drive.menusAgree (d : Drive) (when' : String) : Test Unit := do
  for (m, i) in Menu.menubar.zipIdx do
    d.clickBox (← d.heading i)
    let s ← d.state
    -- A menu in which nothing can be chosen does not open.
    let some' := (Chrome.rows s (.menu i)).any (·.live)
    same s!"{when'}: a click on {m.label} opens its menu" (s.chrome.popup == some (.menu i)) some'
    unless some' do continue
    let shown ← d.shown
    for (title, keys, live) in tableOf s m do
      match (Chrome.rows s (.menu i)).find? (·.title == title) with
      | none => fault s!"{when'}: {m.label} has no row {title}"
      | some r =>
        same s!"{when'}: the keys of {title}" r.keys keys
        same s!"{when'}: {title} can be chosen" r.live live
        check s!"{when'}: {title} is in the window" (shown.contains title && (keys.isEmpty || shown.contains keys))
    d.key .escape
    check s!"{when'}: Escape closes {m.label}" (← d.state).chrome.popup.isNone

/-- The menus are the command table, whatever is open. -/
def commandsCase : Test Unit := do
  scripted (fun _ => none) fun d _ => d.menusAgree "no document"
  onPages 5 fun d => do
    d.menusAgree "the first page"
    d.key .end; d.calm
    d.menusAgree "the last page"
    d.key (.character '0'); d.press "Previous page"; d.calm
    d.clickBox (← need "the page field" (Chrome.pieceBox (← d.state) (· == .field)))
    d.write "2"; d.key .enter; d.calm
    check "a jump gives Back something to do" (← d.state).context.canBack
    d.menusAgree "after a jump"
    -- A row that cannot be chosen does nothing.
    d.key .home; d.calm
    d.clickBox (← d.heading 3)
    let (_, live) ← need "the row" (← d.row? "Previous page")
    check s!"Previous page is off on page {(← d.state).canvas.page + 1}" !live
    d.choose "Previous page"
    check "a row that is off leaves the menu open" ((← d.state).chrome.popup == some (.menu 3))
  -- A menu stays open while pages arrive.
  let f := facts 3
  scripted (fun | .render .. => none | r => plain f [] r) fun d w => do
    d.elapse 100
    d.clickBox (← d.heading 2)
    w.answer.set (plain f)
    d.elapse 200
    check "the menu is open after the page came" ((← d.state).chrome.popup == some (.menu 2))
    check "the page has come" ((← d.state).canvas.pictured 0)

/-- Check marks. -/
def marksCase : Test Unit := onPages 4 fun d => do
  let on : Test (List String) := do
    d.clickBox (← d.heading 2)
    let rows := (Chrome.rows (← d.state) (.menu 2)).filter (·.checked)
    -- As many marks are drawn as rows are on.
    let drawn := (← d.nodes).filter fun t =>
      let p := t.node.source.props
      t.node.id.kind == .custom Chrome.Still.node && p.label.startsWith "i" && p.text == "check"
    same "check marks in the window" drawn.length rows.length
    d.key .escape
    return rows.map (·.title)
  same "at the start" (← on) ["Vertical Scrolling", "No Spreads"]
  d.menu 2 "Sidebar"; d.menu 2 "Odd Spreads"; d.menu 2 "Page Scrolling"
  same "after three choices" (← on) ["Sidebar", "Page Scrolling", "Odd Spreads"]
  d.menu 2 "Sidebar"
  same "the side bar is off again" (← on) ["Page Scrolling", "Odd Spreads"]

/-- The context menu of the pages. -/
def contextCase : Test Unit := onPages 4 fun d => do
  let (x, y) ← d.middle
  d.click x y 3
  let s ← d.state
  check "the right button opens it" (s.chrome.popup == some .context)
  let b ← need "the menu" (Chrome.menuBox s .context (Chrome.rows s .context))
  check "at the pointer" (b.x ≤ x && x ≤ b.x + b.w && b.y ≤ y + 2 && y ≤ b.y + b.h)
  for t in ["Copy", "Select All on Page", "Find...", "Add note...", "Sidebar", "Go to page..."] do d.reads t
  d.choose "Go to page..."
  check "its rows act" (← d.state).chrome.gotoText.isSome
  d.key .escape
  d.click x y 3
  d.click (x - 300) (y + 100)
  check "a click elsewhere closes it" (← d.state).chrome.popup.isNone
  d.clickBox (← d.heading 0) 3
  check "over the bars there is none" ((← d.state).chrome.popup != some .context)
  -- In a corner it stays in the window.
  d.key .escape
  let c ← d.canvas
  d.click (c.x + c.w - 4) (c.y + c.h - 4) 3
  let s ← d.state
  let b ← need "the menu" (Chrome.menuBox s .context (Chrome.rows s .context))
  let (w, h) := Chrome.inner s
  check "it stays in the window" (0 ≤ b.x && b.x + b.w ≤ w && 0 ≤ b.y && b.y + b.h ≤ h)

/-- About. -/
def aboutCase : Test Unit := onPages 2 fun d => do
  d.menu 4 "About LeanPDF"
  d.reads s!"Version {Menu.appVersion}"
  d.reads Menu.licence
  d.reads Menu.sourceUrl
  let top := (← d.state).canvas.top
  d.key .pageDown
  same "the pages do not move under it" (← d.state).canvas.top top
  d.press "Close"
  check "Close" !(← d.state).chrome.about
  check "it is gone from the window" !(← d.says "Version ")
  d.menu 4 "About LeanPDF"; d.key .escape
  check "Escape" !(← d.state).chrome.about

/-- The warning of an x64 program on an ARM64 machine, and the note in the status line. -/
def emulationCase : Test Unit := do
  let worker := plain (facts 3) []
  let opts : Options := { emulated := true }
  scripted worker (opts := opts) fun d _ => do
    d.calm
    check "it is open when the document has come" (← d.state).chrome.warning
    d.reads Viewer.emulationTitle
    d.reads "For documents you do not trust, prefer"
    let top := (← d.state).canvas.top
    d.key .pageDown
    same "the pages do not move under it" (← d.state).canvas.top top
    d.press "Continue"
    check "Continue closes it" !(← d.state).chrome.warning
    check "it is gone from the window" !(← d.says Viewer.emulationTitle)
    check s!"the status line says it: {← d.status}" ((← d.status).endsWith s!"; {Viewer.emulationNote}")
    d.key .pageDown; d.calm
    check "still on the next page" ((← d.status).endsWith s!"; {Viewer.emulationNote}")
  scripted worker (opts := opts) fun d _ => do
    d.key .escape
    check "Escape closes it" !(← d.state).chrome.warning
  -- In a small window what does not fit is cut, and the button is there.
  scripted worker (opts := { opts with size := (420, 300) }) fun d _ => do
    d.reads "…"
    d.press "Continue"
    check "Continue in a small window" !(← d.state).chrome.warning
  scripted worker fun d _ => do
    d.calm
    check "elsewhere there is none" (!(← d.state).chrome.warning && !(← d.status).contains Viewer.emulationNote)

/-- What a command can change, as text. -/
def digest (s : State) (ended : Option UInt32) : String :=
  s!"page {s.canvas.page} zoom {s.canvas.choice.key} rotation {View.rotDeg s.canvas.rot} \
    mode {(Toolbar.ViewChoice.ofModes s.canvas.mode s.canvas.spread).key} side {s.side.shown} pages {s.pages.size} \
    goto {s.chrome.gotoText.isSome} about {s.chrome.about} find {s.overlay.findOpen} status {s.chrome.status} \
    chooser {(s.files.chooser.map (·.title)).getD ""} \
    ended {ended.isSome}"

/-- The event of a key of the table. -/
def eventOf (k : Menu.Key) : Option (LeanGtk.LogicalKey × LeanGtk.Modifiers) :=
  let named : List LeanGtk.LogicalKey := [.delete, .left, .right, .up, .down, .home, .end, .pageUp,
    .pageDown, .function 9, .character '+', .character '-', .character '=']
  let logical := (named.find? (symbol · == k.sym)).orElse fun _ => match k.sym.toList with
    | [c] => some (.character (if k.shift then c.toUpper else c))
    | _ => none
  logical.map fun l => (l, { control := k.primary, shift := k.shift, alt := k.alt })

/-- The commands whose accelerator another area takes first: Home, End and the page keys scroll, as in the Tk
viewer, where they also only turn the page at its edge. -/
def scrolls : List Menu.Cmd := [.prevPage, .nextPage]

/-- **Every shortcut does what its menu row does.** Both are tried in the same state, a middle page after a
jump. -/
def keysCase : Test Unit := do
  let ready (d : Drive) : Test Unit := do
    d.clickBox (← need "the page field" (Chrome.pieceBox (← d.state) (· == .field)))
    d.write "4"; d.key .enter
    d.clickBox (← need "the page field" (Chrome.pieceBox (← d.state) (· == .field)))
    d.write "3"; d.key .enter
    d.key .left { alt := true }
    d.calm
  for (m, i) in Menu.menubar.zipIdx do
    for c in m.entries.filterMap (·.cmd?) do
      if scrolls.contains c then continue
      let some key := c.keyOn .other | continue
      let some (k, mods) := eventOf key | fault s!"{c.label}: no such key {key.sym}"; continue
      onPages 6 fun d => do
        ready d
        let before := digest (← d.state) none
        let live := (← d.state).can c
        d.key k mods
        let byKey := digest (← d.state) (← d.ended.get)
        -- The key says why nothing happens where the row is only grey.
        let told := (← d.state).hears c && !live
        onPages 6 fun e => do
          ready e
          e.menu i c.label
          let byMenu := digest (← e.state) (← e.ended.get)
          same s!"{key.label .other} and {m.label} > {c.label}" byMenu (if told then before else byKey)
        check s!"{c.label}: something happens exactly if it can run" ((byKey != before) == (live || told))
        if told then check s!"{c.label}: the reason is said" !(← d.state).chrome.status.isEmpty
  -- The menus themselves by the keyboard.
  onPages 6 fun d => do
    for (m, i) in Menu.menubar.zipIdx do
      let letter ← need "the letter" (m.label.toList[m.underline]?)
      d.key (.character letter.toLower) { alt := true }
      check s!"Alt+{letter} opens {m.label}" ((← d.state).chrome.popup == some (.menu i))
      d.key .escape
    d.key (.function 10)
    d.key .right; d.key .right; d.key .right
    check "F10 and Right three times" ((← d.state).chrome.popup == some (.menu 3))
    d.key .enter
    d.calm
    -- The first row that can be chosen in Go on the first page is Next page.
    check "the menu is closed" (← d.state).chrome.popup.isNone
    d.isOn "Enter chose the first row that is on" 1

/-- **The zoom by the keys of Windows**: with Control lean-gtk tells the keys of the signs and of the number pad only by their
virtual-key codes (`meant`). Also from a field and from a note, and on no other system. -/
def windowsKeysCase : Test Unit := do
  let zoom (d : Drive) : Test Rat := return (← d.state).canvas.zooms[0]?.getD 0
  let ctrl (d : Drive) (code : UInt32) (shift : Bool := false) : Test Unit := do
    d.key (.other code) { control := true, shift }; d.calm
  let round (d : Drive) (what : String) : Test Unit := do
    for (code, shift, larger) in [(0xBB, false, true), (0xBB, true, true), (0xBD, false, false), (0x6B, false, true),
        (0x6D, false, false)] do
      let before ← zoom d
      ctrl d code shift
      let after ← zoom d
      check s!"{what}: the key {code}, Shift {shift}: {before} to {after}" (if larger then before < after else after < before)
    ctrl d 0x60
    check s!"{what}: 0 of the number pad: {(← d.state).canvas.choice.key}" ((← d.state).canvas.choice == .actual)
  scripted (plain (facts 3)) (path := "C:/docs/a.pdf") (windows := true) fun d _ => do
    d.calm
    round d "the pages"
    let still ← zoom d
    ctrl d 0x36; d.key (.other 0xBB); d.key .insert { control := true }; d.calm
    same "Control and another key, the key without Control, Control and Insert" (← zoom d) still
    d.ctrl 'f'; d.write "ab"
    round d "the find bar"
    same "its text" (← d.state).overlay.findText "ab"
    d.key .escape
  onPages 3 fun d => do
    let before ← zoom d
    for code in [0xBB, 0xBD, 0x6B, 0x6D, 0x60] do ctrl d code
    same "elsewhere these numbers are other keys" (← zoom d) before

/-- The tool bar: buttons, page field, boxes, tooltips, a narrow window. -/
def toolbarCase : Test Unit := do
  let f := facts 12
  let f := { f with pages := f.pages.zipIdx.map fun (p, i) => { p with label := ["i", "ii"].getD i (toString (i - 1)) } }
  scripted (plain f) fun d _ => do
    d.calm
    d.reads "(1 of 12)"
    let field ← need "the page field" (Chrome.pieceBox (← d.state) (· == .field))
    -- A label, a number, a wrong entry, Escape.
    d.clickBox field; d.write "ii"; d.key .enter; d.calm
    same "the label ii" (← d.state).canvas.page 1; d.showsPage 1
    d.reads "(2 of 12)"
    d.clickBox field; d.write "12"; d.key .enter; d.calm
    same "the number 12" (← d.state).canvas.page 11
    d.clickBox field; d.write "99"; d.key .enter
    same "no page 99" (← d.state).canvas.page 11
    d.reads "no page with label or number \"99\""
    d.clickBox field; d.write "5"; d.key .escape
    check "Escape gives up" ((← d.state).chrome.field.isNone && (← d.state).canvas.page == 11)
    -- What is written is no command.
    let zoom := (← d.state).canvas.choice
    d.clickBox field; d.write "0r+"
    check "keys in the field are text" ((← d.state).canvas.choice == zoom && (← d.state).canvas.rot == .r0)
    same "the field" (← d.state).chrome.field (some "0r+")
    d.key .escape
    -- The zoom box.
    for (row, choice) in [("50%", Toolbar.ZoomChoice.pct 50), ("Page Width", .pageWidth), ("Page Fit", .pageFit),
        ("Actual Size", .actual), ("Automatic Zoom", .auto)] do
      d.clickBox (← need "the zoom box" (Chrome.pieceBox (← d.state) (· == .zoom)))
      d.choose row
      check s!"the zoom box: {row}" ((← d.state).canvas.choice == choice)
      d.reads row
    d.press "Zoom in"; d.press "Zoom in"
    d.reads (← d.state).canvas.choice.label
    -- Buttons that cannot be used, and tooltips.
    for b in Toolbar.buttons do
      let s ← d.state
      if b.act == .more then continue
      let at' ← need b.tip (Chrome.pieceBox s (· == .button b))
      d.move (at'.x + at'.w / 2) (at'.y + at'.h / 2)
      check s!"no tooltip at once: {b.tip}" !(← d.state).chrome.tip
      d.elapse 700
      check s!"the tooltip {b.tip}" ((← d.state).chrome.tip && (← d.says b.tip))
      let (x, y) ← d.middle
      d.move x y
      check s!"it goes with the pointer" !(← d.state).chrome.tip
      unless b.enabled s.context do
        let before := digest s none
        d.clickBox at'
        same s!"{b.tip} is off" (digest (← d.state) (← d.ended.get)) before
    d.press "Toggle sidebar (F9)"
    check "the side bar's button" (← d.state).side.shown
    -- A click counts however long the button is held, and wherever the pointer goes before the release over the button.
    let side ← need "the side bar's button" (← d.control? "Toggle sidebar (F9)")
    d.move side.1 side.2; d.down side.1 side.2; d.elapse 600; d.up side.1 side.2
    check "a long press" !(← d.state).side.shown
    d.down side.1 side.2; d.move (side.1 + 40) side.2; d.move (side.1 + 2) side.2; d.up (side.1 + 2) side.2
    check "away and back" (← d.state).side.shown
    d.down side.1 side.2; d.move (side.1 + 40) (side.2 + 200); d.up (side.1 + 40) (side.2 + 200)
    check "a release elsewhere is no click" (← d.state).side.shown
    -- The pointer comes and presses before the window shows another picture: the press is on what was there.
    let some (owner, _) := (← d.machine.get).window | stop "no window"
    let point (action : LeanGtk.PointerAction) (x y : Int) :=
      d.send (.native owner (.pointer { action, position := Drive.at' x y }))
    point .move side.1 side.2; point (.down 1) side.1 side.2; point (.up 1) side.1 side.2; d.settle
    check "a press that comes with the pointer" !(← d.state).side.shown
  -- What has no room is in the » menu.
  onPages 6 (opts := { size := (420, 600) }) fun d => do
    let left := Chrome.leftOut (← d.state)
    check "a narrow bar leaves buttons out" !left.isEmpty
    d.clickBox (← need "»" (Chrome.pieceBox (← d.state) Chrome.Piece.isMore))
    check "the » menu" ((← d.state).chrome.popup == some .more)
    let rows := (Chrome.rows (← d.state) .more).map (·.title)
    check "they are there" (left.all fun b => rows.contains b.tip)
    d.choose "Last page"; d.calm
    d.showsPage 5

/-- Title and status line. -/
def titleCase : Test Unit := do
  scripted (fun _ => none) (path := "/tmp/some folder/a b.pdf") fun d _ => do
    same "while it opens" (← d.title) "a b.pdf - LeanPDF"
    d.reads "opening /tmp/some folder/a b.pdf..."
  onPages 3 fun d => do
    same "open" (← d.title) "a.pdf - page 1/3 - LeanPDF"
    d.key .end; d.calm
    same "the last page" (← d.title) "a.pdf - page 3/3 - LeanPDF"
    d.key (.character '0'); d.key (.character 'r'); d.calm
    let status ← d.status
    check s!"the status line: {status}" (status.startsWith "/tmp/a.pdf: page 3/3, 100% (")
    for part in ["rotation 90", "1052x813 px"] do d.reads part
    d.ctrl 'w'; d.calm
    same "closed" (← d.title) "LeanPDF"

/-- Close and quit. -/
def closeCase : Test Unit := do
  onPages 3 fun d => do
    d.ctrl 'w'; d.calm
    check "Ctrl+W closes the document, not the window" ((← d.state).pages.isEmpty && (← d.ended.get).isNone)
    let (x, y) ← d.middle
    check "no page is left in the window" ((← d.pixel x y) != colour 0)
    d.key .pageDown; d.wheel x y 3; d.click x y
    d.menusAgree "closed"
    d.ctrl 'q'
    same "Ctrl+Q ends the viewer" (← d.ended.get) (some 0)
  onPages 3 fun d => do
    d.native (.window .closeRequested)
    same "the window's own button ends it" (← d.ended.get) (some 0)
  onPages 3 fun d => do
    d.menu 0 "Quit"
    same "File > Quit" (← d.ended.get) (some 0)

/-- **Quit while a file is read that never ends**: a pipe that nobody writes to. -/
def hangCase : Test Unit := do
  let pipe := (← IO.FS.realPath (← read).dir) / "pipe.pdf"
  let sh (script : String) : Test Unit := do
    let r ← IO.Process.output { cmd := "/bin/sh", args := #["-c", script, "sh", pipe.toString] }
    unless r.exitCode == 0 do fault s!"{script}: {r.stderr}"
  sh "[ -p \"$1\" ] || mkfifo \"$1\""
  for (what, leave) in [("Ctrl+Q", fun (d : Drive) => d.ctrl 'q'), ("the window's button", (·.native (.window .closeRequested)))] do
    onFile (← (squares 2).save "two.pdf") fun d => do
      d.ctrl 'o'; d.calm
      d.write "pipe.pdf"; d.key .enter; d.elapse 100
      same "it is read" (← d.status) s!"reading {pipe}..."
      d.ctrl 'w'; d.elapse 100
      same s!"{what}: closing waits for the file" (← d.state).pages.size 2
      leave d
      same s!"{what} does not" (← d.ended.get) (some 0)
    -- The read ends now, so that this program can end.
    sh "echo x > \"$1\""

/-- Full screen asked for by the document. -/
def fullScreenCase : Test Unit := do
  let f := { facts 4 with openSettings := {
    mode := some .fullScreen, prefs := { nonFullScreen := .useThumbs, hideToolbar := true } } }
  scripted (plain f) fun d _ => do
    d.calm
    check "full screen" (← d.state).chrome.fullScreen
    d.reads "LeanPDF is showing a.pdf"
    -- The toolkit's own strip is over everything: the first line that is ours is below it.
    let line ← need "the identity line" (Chrome.bandBox (← d.state) .identity)
    let dark ← d.count ⟨line.x, line.y + 32, line.w, line.h⟩ (· == (21, 20, 26))
    check s!"the identity line is below the strip: {dark}" ((line.w * line.h * 3 / 4).toNat < dark)
    d.showsPage 0
    d.menu 3 "Next page"; d.calm
    d.showsPage 1
    d.key .escape; d.calm
    let s ← d.state
    check "Escape leaves full screen" !s.chrome.fullScreen
    check "then the thumbnails are open, as the document says" (s.side.shown && s.side.panel == .thumbnails)
    check "the tool bar is still hidden, and the identity line says who draws"
      (!(Chrome.above s).contains .toolbar && (Chrome.above s).contains .identity)
    d.key .escape; d.calm
    let s ← d.state
    check "Escape shows the tool bar" ((Chrome.above s).contains .toolbar && !(Chrome.above s).contains .identity)
    d.reads "toolbar, menu bar and scroll bars shown"

/-- The warning about fonts has a line of its own while its page is shown. -/
def fontsCase : Test Unit := do
  let f := facts 3
  let answer : Worker.Protocol.Request → Option Answer
    | .pageInfo 1 => said (.pageInfo "" 612 792 0 { faces := [], type0 := true })
    | r => plain f [] r
  scripted answer fun d _ => do
    d.calm
    let warned : IO Bool := return (Chrome.below (← d.state)).contains .fonts
    check "page 1 has no warning" !(← warned)
    d.menu 3 "Next page"; d.calm
    check "page 2 has one" (← warned)
    d.reads "text on this page"
    let b ← need "the line" (Chrome.bandBox (← d.state) .fonts)
    let n ← d.count b (· == (255, 241, 194))
    check s!"it is drawn: {n}" ((b.w * b.h / 2).toNat < n)
    d.key (.character '+') { shift := true }; d.calm
    check "it stays when the zoom changes" (← warned)
    d.menu 3 "Next page"; d.calm
    check "page 3 has none" !(← warned)
    d.menu 3 "Previous page"; d.calm
    check "it comes back with its page" (← warned)

/-- Repaired and encrypted. -/
def flagsCase : Test Unit := do
  for (r, e, title) in [(true, false, " (repaired)"), (false, true, " (encrypted)"), (true, true, " (repaired, encrypted)"),
      (false, false, "")] do
    scripted (plain { facts 2 with repaired := r, encrypted := e }) fun d _ => do
      d.calm
      same "title" (← d.title) s!"a.pdf{title} - page 1/2 - LeanPDF"
      let status ← d.status
      same "the status line explains repaired" ((status.splitOn "the file is damaged").length == 2) r
      same "the status line explains encrypted" ((status.splitOn "empty user password").length == 2) e

/-- The same with files. -/
def flagsFileCase : Test Unit := do
  onFile "SRC/TEST/fixtures-write/broken-xref.pdf" fun d => do
    check "a damaged file is opened and says so" (((← d.title).splitOn "(repaired)").length == 2)
  onFile "SRC/TEST/fixtures-write/encrypted/aes-256.pdf" fun d => do
    check "an encrypted file is opened and says so" (((← d.title).splitOn "(encrypted)").length == 2)

/-- A document that hides the bars, with a title that looks like another program. -/
def honestCase : Test Unit := do
  let title := "Your Bank - Log in"
  let f := { facts 3 with openSettings := {
    title := some title.toUTF8.toList
    prefs := { hideToolbar := true, hideMenubar := true, hideWindowUI := true, displayDocTitle := true } } }
  scripted (plain f) fun d _ => do
    d.calm
    let s ← d.state
    same "the document's title is in the title bar" (← d.title) s!"{title} - page 1/3 - LeanPDF"
    check "the bars are hidden" (Chrome.above s == [.identity])
    d.reads "LeanPDF is showing a.pdf (/tmp/a.pdf) - this line is drawn by LeanPDF, never by the document"
    let b ← need "the identity line" (Chrome.bandBox s .identity)
    same "it is at the top" (b.x, b.y) (0, 0)
    check "the document's title is nowhere in the window" !(← d.says title)
    d.showsPage 0
    d.key .escape; d.calm
    check "Escape shows the bars" (Chrome.above (← d.state) == [.menubar, .toolbar])

/-- What Escape and a click elsewhere close. -/
def dismissCase : Test Unit := onPages 6 fun d => do
  let (x, y) ← d.middle
  let bar : IO Bool := return (← d.state).chrome.gotoText.isSome
  d.ctrl 'g'
  check "Ctrl+G opens the go-to bar" (← bar)
  d.reads "Go to page (number or label):"
  d.write "4"; d.key .escape
  check "Escape closes it" (!(← bar) && (← d.state).canvas.page == 0)
  d.ctrl 'g'; d.click x y
  check "a click on the page closes it" !(← bar)
  d.ctrl 'g'; d.write "4"; d.press "Go"; d.calm
  check "Go goes and closes it" (!(← bar) && (← d.state).canvas.page == 3)
  d.ctrl 'g'; d.write "x"; d.key .enter
  check "a wrong entry stays to be corrected" ((← d.state).chrome.gotoText == some "x")
  d.press "Close"
  check "its button closes it" !(← bar)
  -- A menu: Escape, a press elsewhere, its heading, another heading.
  let menu : IO (Option Chrome.Popup) := return (← d.state).chrome.popup
  d.clickBox (← d.heading 0); d.key .escape
  check "Escape closes a menu" ((← menu) == none)
  d.clickBox (← d.heading 0); d.click x y
  check "a press elsewhere closes a menu" ((← menu) == none)
  d.clickBox (← d.heading 0); d.clickBox (← d.heading 0)
  check "a second click on the heading closes it" ((← menu) == none)
  d.clickBox (← d.heading 0)
  let b ← d.heading 2
  d.move (b.x + 5) (b.y + 5)
  check "the pointer goes from menu to menu" ((← menu) == some (.menu 2))
  d.key .escape
  -- A click on a heading is a click elsewhere: the go-to bar closes. F10 leaves it, and then Escape closes
  -- the topmost first.
  d.ctrl 'g'; d.key (.function 10)
  check "F10 opens a menu over the bar" ((← menu).isSome && (← bar))
  d.key .escape
  check "the menu first" ((← menu) == none && (← bar))
  d.key .escape
  check "then the bar" !(← bar)
  -- Escape with nothing open changes nothing.
  let before := digest (← d.state) none
  d.key .escape
  same "Escape with nothing open" (digest (← d.state) none) before

/-- The list of files touched is the monitor's log. -/
def filesCase : Test Unit := do
  onFile (← (squares 2).save "a file with a name that is long enough to need more than one line of the panel of files touched, in every window that a case opens.pdf") fun d => do
    d.menu 4 "Files touched..."
    let s ← d.state
    let shown ← need "the panel" s.chrome.files
    let (_, log) ← d.monitor
    check "the panel has the entries of the monitor's log" (shown == log)
    check "the file is among them, read" (log.any fun e => e.kind == .read && e.path.endsWith "a case opens.pdf")
    -- Every line of the log can be brought into view, whole.
    let (_, _, width, fits) := Chrome.filesShape s
    let lines := Chrome.fileLines width log
    same "the lines are the rows" (String.join lines) (String.join (Menu.panelRows log))
    let mut seen : List String := []
    d.key .home
    for _ in [: lines.length / fits + 2] do
      seen := (← d.shown) ++ seen
      d.key .pageDown
    for l in lines do check s!"in the window: {l}" (seen.contains l)
    d.press "Close"
    check "Close" (← d.state).chrome.files.isNone
    d.menu 4 "Files touched..."; d.key .escape
    check "Escape" (← d.state).chrome.files.isNone

/-- Every control has a name, and no two of them the same key. -/
def treeCase : Test Unit := onPages 5 fun d => do
  let look (when' : String) : Test Unit := do
    let mut controls := 0
    for t in ← d.nodes do
      let n := t.node
      if n.id.kind == .custom "Control" then
        controls := controls + 1
        check s!"{when'}: a control without a name" (n.source.props.accessibilityLabel.any (!·.isEmpty))
        check s!"{when'}: a control without a role" n.source.props.accessibilityRole.isSome
    check s!"{when'}: there are controls" (10 < controls)
    let ids := (← d.nodes).map (·.id)
    let repeated := ids.zip (ids.drop 1) |>.any fun (a, b) => a == b
    check s!"{when'}: two nodes with one identity" !repeated
  look "at the start"
  d.press "Toggle sidebar (F9)"; d.calm; look "with the side bar"
  d.ctrl 'g'; look "with the go-to bar"
  d.key .escape
  d.clickBox (← d.heading 1); look "with a menu"

/-- The cases of this file. -/
def windowCases : List Case := [
  { name := "gui.menu.commands", what := "every menu against the command table: rows, keys, what can run", run := commandsCase },
  { name := "gui.menu.marks", what := "check marks", run := marksCase },
  { name := "gui.menu.context", what := "the context menu of the pages", run := contextCase },
  { name := "gui.menu.about", what := "the About window", run := aboutCase },
  { name := "gui.keys.table", what := "every shortcut does what its menu row does; the menus by the keyboard"
    run := keysCase },
  { name := "gui.keys.windows", what := "Control with + and -, also of the number pad, as Windows tells them", run := windowsKeysCase },
  { name := "gui.toolbar.fields", what := "buttons, page field, boxes, tooltips, a narrow window", run := toolbarCase },
  { name := "gui.input.dismiss", what := "what Escape and a click elsewhere close", run := dismissCase },
  { name := "gui.window.title", what := "title and status line", run := titleCase },
  { name := "gui.window.close", what := "close, quit, the window's own button", run := closeCase },
  { name := "gui.window.close/hangs", needs := .pipe, what := "Quit while a file is read that never ends", run := hangCase },
  { name := "gui.window.fullscreen", what := "full screen asked for by the document; Escape", run := fullScreenCase },
  { name := "gui.warn.fonts", what := "the warning about fonts stays while its page is shown", run := fontsCase },
  { name := "gui.warn.flags", what := "repaired and encrypted in title and status line", run := flagsCase },
  { name := "gui.warn.flags/worker", needs := .worker, what := "the same with files", run := flagsFileCase },
  { name := "gui.warn.emulation", what := "the warning of an x64 program on an ARM64 machine", run := emulationCase },
  { name := "gui.warn.honest", what := "the identity line of a document that hides the bars", run := honestCase },
  { name := "gui.files.panel", needs := .worker, what := "the files touched are the monitor's log, whole", run := filesCase },
  { name := "gui.a11y.tree", what := "every control has a name and a role", run := treeCase }]

end LeanPdf.Shell.Gui.Test
