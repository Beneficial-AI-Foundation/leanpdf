import LeanPdf.Shell.Gui.Test.Cases.Files
import LeanPdf.Shell.Gui.Test.Cases.Open

/-!
# Cases: how a document asks to be opened (task 30.38)

Test-only, never shipped. The settings of the table in `SRC/DOC/viewer.md`, "Document open settings", one after the
other, against the rules of the Tk viewer; the user's own choice; other documents afterwards; a save. The cases with
the worker read the settings from a file, the others get them as the worker sends them. The first look at them
together is `gui.open.settings` (`Cases/Open.lean`).
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App LeanPdf.Shell.Worker.Protocol

/-- The facts of `n` pages with these settings. -/
def asking (n : Nat) (o : OpenFacts) : DocFacts := { facts n with openSettings := o }

/-- The settings of a document that sets only these preferences. -/
def preferring (prefs : Doc.OpenSettings.Prefs) : OpenFacts := { prefs }

/-- An outline of one entry. -/
def chapter : List OutlineItem := [{ title := "A chapter", depth := 0, target := .page 1 .fit, count := none }]

/-- The panel that is shown. -/
def panelOf (s : State) : Option Sidebar.Panel := if Side.visible s then some s.side.panel else none

/-- Whether the status line says this once. -/
def Drive.once (d : Drive) (part : String) : Test Unit := do
  same s!"\"{part}\" in the status line: {← d.status}" ((← d.status).splitOn part).length 2

/-- Checks that the window has all its bars and is not in full screen. -/
def Drive.wholeWindow (d : Drive) (what : String) : Test Unit := do
  let s ← d.state
  check s!"{what}: all bars, no full screen, no identity line"
    (Chrome.above s == [.menubar, .toolbar] && s.chrome.hidden == {} && !s.chrome.fullScreen)

/-- The six layouts, and the view that the user has set for documents without one. -/
def layoutsCase : Test Unit := do
  let mine : View.ScrollMode × View.SpreadMode := (.page, .even)
  let look (o : OpenFacts) (want : View.ScrollMode × View.SpreadMode) (pages : List Nat) (opts : Options) : Test Unit :=
    scripted (plain (asking 5 o)) (opts := opts) fun d _ => do
      d.calm
      let s ← d.state
      check s!"{repr o.layout}: {repr (s.canvas.mode, s.canvas.spread)}" ((s.canvas.mode, s.canvas.spread) == want)
      if want.1 == .page then same s!"{repr o.layout}: the pages shown" (s.canvas.places.toList.map (·.page)) pages
      d.drawn 0
  for (l, want, pages) in [(Doc.OpenSettings.PageLayout.singlePage, (View.ScrollMode.page, View.SpreadMode.none), [0]),
      (.oneColumn, (.vertical, .none), []), (.twoColumnLeft, (.vertical, .odd), []),
      (.twoColumnRight, (.vertical, .even), []), (.twoPageLeft, (.page, .odd), [0, 1]),
      (.twoPageRight, (.page, .even), [0])] do
    look { layout := some l } want pages { mode := mine }
  look {} mine [0] { mode := mine }
  look { issues := [.badValue "PageLayout"] } mine [0] { mode := mine }
  look {} (.vertical, .none) [] {}

/-- A file of five pages with a named destination and these entries of the catalog. -/
def acting (catalog : String) : Paper :=
  { squares 5 with catalog := s!"/Dests << /here [{pageObject 3} 0 R /FitH 792] >> {catalog}" }

/-- Checks that this point of the page is at the top of the canvas, within a pixel. -/
def Drive.atTop (d : Drive) (what : String) (p : Nat) (y : Rat) : Test Unit := do
  let s ← d.state
  let z := s.canvas.zooms[p]?.getD 1
  match under s (s.canvas.port.1 / 2) 0 with
  | some (q, pt) => check s!"{what}: page {q + 1}, {pt.y.floor} at the top" (p == q && (pt.y - y).abs * z ≤ 2)
  | none => fault s!"{what}: no page at the top"

/-- `/OpenAction`: a place, wherever the bars and the side bar then are. -/
def actionCase : Test Unit := do
  let there := pageObject 2
  -- The place stays when the bars go, the side bar opens, and when the window changes.
  for more in ["", "/PageMode /UseThumbs", "/ViewerPreferences << /HideToolbar true /HideMenubar true /HideWindowUI true >>",
      "/PageMode /FullScreen", "/PageLayout /SinglePage /PageMode /UseThumbs"] do
    onFile (← (acting s!"/OpenAction [{there} 0 R /XYZ 0 500 1.5] {more}").save "xyz.pdf") fun d => do
      d.isOn s!"{more}: the page" 2
      check s!"{more}: the zoom" ((← d.state).canvas.choice == .pct 150)
      d.atTop more 2 500
      d.resize 900 700; d.calm
      d.atTop s!"{more}, in a smaller window" 2 500
      -- What the user does then counts.
      d.key .pageDown; d.calm
      let top := (← d.state).canvas.top
      d.key (.function 9); d.calm
      check s!"{more}: the side bar does not lead back" (top - 400 < (← d.state).canvas.top)
  for (action, page, zoom) in [(s!"[{there} 0 R /Fit]", 2, Toolbar.ZoomChoice.pageFit),
      (s!"[{there} 0 R /FitH 700]", 2, .pageWidth), (s!"[{there} 0 R /FitV 0]", 2, .pageFit),
      (s!"[{there} 0 R /XYZ null null null]", 2, .auto), (s!"[{there} 0 R /XYZ 0 792 0]", 2, .auto),
      (s!"[{there} 0 R /XYZ 0 792 90000]", 2, .pct 800), (s!"[{there} 0 R /XYZ 0 792 0.0001]", 2, .pct 25),
      (s!"<< /S /GoTo /D [{there} 0 R /Fit] >>", 2, .pageFit), ("/here", 3, .pageWidth),
      ("<< /S /GoTo /D /here >>", 3, .pageWidth)] do
    onFile (← (acting s!"/OpenAction {action}").save "act.pdf") fun d => do
      d.isOn action page
      let s ← d.state
      check s!"{action}: the zoom {s.canvas.choice.key}" (s.canvas.choice == zoom)
      check s!"{action}: nothing to go back to" !s.context.canBack
      check s!"{action}: no note: {← d.status}" s.chrome.openNote.isEmpty

/-- An `/OpenAction` that is no place in the document: a note, and nothing else happens. -/
def neverCase : Test Unit := do
  for (action, note) in [
      ("<< /S /JavaScript /JS (app.alert\\(1\\)) >>", "open action /JavaScript ignored (not executed)"),
      ("<< /S /URI /URI (https://example.org/) >>", "open action /URI ignored (not executed)"),
      ("<< /S /Launch /F (x.sh) >>", "open action /Launch ignored (not executed)"),
      ("<< /S /Named /N /LastPage >>", "open action /Named ignored (not executed)"),
      ("<< /S /GoToR /F (b.pdf) /D [1 /Fit] >>", "open action /GoToR ignored (not executed)"),
      ("[99 0 R /Fit]", "open destination is not a page of the document"),
      ("/nowhere", "open destination \"nowhere\" not found"),
      ("<< /S 7 >>", "invalid /OpenAction ignored"), ("42", "invalid /OpenAction ignored")] do
    onFile (← (acting s!"/OpenAction {action}").save "never.pdf") fun d => do
      d.once note
      d.showsPage 0
      let s ← d.state
      check s!"{action}: the beginning, automatic zoom" (s.canvas.page == 0 && s.canvas.top == 0 && s.canvas.choice == .auto)
      check s!"{action}: no question" s.overlay.asked.isNone
      let (_, log) ← d.monitor
      check s!"{action}: no address and no other file: {repr log}" (log.all fun e => !(e.path.splitOn "example").length > 1 &&
        !e.path.endsWith "b.pdf" && !e.path.endsWith "x.sh")

/-- Damaged values: each is noted once, the others hold. -/
def damagedCase : Test Unit := do
  let p := acting "/PageLayout 3 /PageMode /Sideways /ViewerPreferences << /HideToolbar 1 /HideMenubar (yes) \
    /Direction /Up /NonFullScreenPageMode /FullScreen /CenterWindow null /DisplayDocTitle true >>"
  let n := freeObject 5
  onFile (← { p with objects := ["<< /Title 12 >>"], trailer := s!"/Info {n} 0 R" }.save "damaged.pdf") fun d => do
    for k in ["PageLayout", "PageMode", "HideToolbar", "HideMenubar", "Direction", "NonFullScreenPageMode", "Title"] do
      d.once s!"invalid /{k} ignored"
    d.wholeWindow "damaged values"
    same "the file's name is the title" (← d.title) "damaged.pdf - page 1/5 - LeanPDF"
    d.showsPage 0
  onFile (← (acting "/ViewerPreferences [1 2]").save "prefs.pdf") fun d => do
    d.once "invalid /ViewerPreferences ignored"
    d.wholeWindow "preferences that are no dictionary"
  -- A title of blanks and one with characters that turn the text round.
  for (title, shown) in [("   ", "a.pdf"), ("x\u202Efdp.exe", "x fdp.exe")] do
    let o := { preferring { displayDocTitle := true } with title := some ([0xEF, 0xBB, 0xBF] ++ title.toUTF8.toList) }
    scripted (plain (asking 2 o)) fun d _ => do
      d.calm
      same "the title" (← d.title) s!"{shown} - page 1/2 - LeanPDF"

/-- `/PageMode` when the outline comes later than the document, and the user's own choice. -/
def panelsCase : Test Unit := do
  let run (mode : Option Doc.OpenSettings.PageMode) (outline : List OutlineItem) (act : Drive → IO Unit → Test Unit) : Test Unit :=
    scripted (fun | .outline => none | r => plain (asking 3 { mode }) outline r) fun d w => do
      d.elapse 200
      act d (w.answer.set (plain (asking 3 { mode }) outline))
  for (mode, before, after) in [(none, none, some Sidebar.Panel.outline), (some .useNone, none, none),
      (some .useOutlines, none, some .outline), (some .useThumbs, some .thumbnails, some .thumbnails),
      -- Without layers and attachments the rule for the outline holds.
      (some .useOC, none, some .outline), (some .useAttachments, none, some .outline), (some .fullScreen, none, none)] do
    run mode chapter fun d comes => do
      check s!"{repr mode}: before the outline comes" (panelOf (← d.state) == before)
      comes; d.calm
      check s!"{repr mode}: and then" (panelOf (← d.state) == after)
  run (some .useOutlines) [] fun d comes => do
    comes; d.calm
    check "UseOutlines without an outline" (panelOf (← d.state)).isNone
  -- The user has opened and closed the side bar before the outline comes.
  run (some .useOutlines) chapter fun d comes => do
    d.key (.function 9); d.key (.function 9)
    comes; d.calm
    check "closed by the user" (panelOf (← d.state)).isNone
  -- The user has left full screen before the outline comes: the mode for afterwards holds.
  let f := asking 3 { mode := some .fullScreen, prefs := { nonFullScreen := .useOutlines } }
  scripted (fun | .outline => none | r => plain f chapter r) fun d w => do
    d.elapse 200
    d.key .escape
    check "the outline is not there yet" (panelOf (← d.state)).isNone
    w.answer.set (plain f chapter); d.calm
    check "it opens when it comes" (panelOf (← d.state) == some .outline)

/-- The three that hide something, one by one: what goes, what says who draws, and how it comes back. -/
def hiddenCase : Test Unit := do
  for (what, p, bars) in [("the tool bar", { hideToolbar := true : Doc.OpenSettings.Prefs }, [Chrome.Band.identity, .menubar]),
      ("the menu bar", { hideMenubar := true }, [.identity, .toolbar]),
      ("the scroll bars", { hideWindowUI := true }, [.identity, .menubar, .toolbar])] do
    scripted (plain (asking 4 (preferring p))) fun d _ => do
      d.calm
      let s ← d.state
      check s!"{what}: hidden" (Chrome.above s == bars)
      same s!"{what}: the pages have the room of the bar" (s.canvas.view.1 - s.canvas.port.1) (if p.hideWindowUI then 0 else 14)
      let edge ← d.pixel (s.window.1 - 4) (s.window.2 / 2)
      d.reads "LeanPDF is showing a.pdf"
      d.once "the document hides parts of the window (Escape shows them)"
      -- The commands work all the same.
      d.ctrl 'g'; d.write "3"; d.key .enter; d.calm
      d.isOn s!"{what}: Ctrl+G" 2
      d.key (.character 'f'); d.key .home; d.key .escape; d.calm
      d.wholeWindow s!"{what}, after Escape"
      if p.hideWindowUI then
        check "the scroll bar is back" (edge != (← d.pixel (s.window.1 - 4) (s.window.2 / 2)))
      check s!"{what}: the note is gone" (((← d.status).splitOn "hides parts").length == 1)

/-- Nothing of a document's settings is left for the next one, whether it opens or not. -/
def nextCase : Test Unit := do
  let f := asking 6 { layout := some .twoPageRight, mode := some .fullScreen, title := some "One".toUTF8.toList
                      dest := some { name := none, target := .index 4, page := some 4, fitSpec := .fit }
                      issues := [.badValue "Title"]
                      prefs := { hideToolbar := true, hideMenubar := true, hideWindowUI := true, displayDocTitle := true
                                 direction := .r2l, nonFullScreen := .useThumbs } }
  scripted (plain f) fun d w => do
    d.calm
    let s ← d.state
    check "the first one has it all" (s.chrome.fullScreen && s.canvas.rtl && s.canvas.page == 4 && s.canvas.mode == .page)
    d.reads "LeanPDF is showing a.pdf"
    w.answer.set fun _ => none
    d.opensNext "second.pdf"; d.elapse 100
    d.wholeWindow "while the second one opens"
    -- What the user does now is about no document; the view for the start holds, as in the Tk viewer.
    d.key (.character '+') { shift := true }; d.key (.function 9)
    w.answer.set (plain (facts 3)); d.calm
    d.wholeWindow "the second one"
    let s ← d.state
    check "the arrangement" (s.canvas.mode == .vertical && s.canvas.spread == .none && !s.canvas.rtl)
    check "the place" (s.canvas.page == 0 && s.canvas.top == 0 && s.canvas.choice == .auto)
    check "no side bar, no note" ((panelOf s).isNone && (Chrome.notes s).isEmpty)
    same "the title" (← d.title) "second.pdf - page 1/3 - LeanPDF"
    -- The first again, then one that cannot be opened, and Close.
    w.answer.set (plain f); d.opensNext "third.pdf"; d.calm
    check "full screen again" (← d.state).chrome.fullScreen
    w.answer.set fun | .docFacts => said (.error .openFailed "it is broken") | _ => none
    d.opensNext "broken.pdf"; d.calm
    d.wholeWindow "one that cannot be opened"
    w.answer.set (plain f); d.opensNext "fourth.pdf"; d.calm
    d.ctrl 'w'; d.calm
    d.wholeWindow "after Close"

/-- A save opens the file again: the view is the user's, and the settings are not applied again. -/
def settingsSavedCase : Test Unit := do
  let f := { board.facts with openSettings := {
    layout := some .singlePage, mode := some .useThumbs, title := some "A title".toUTF8.toList
    dest := some { name := none, target := .index 1, page := some 1, fitSpec := .fit }
    prefs := { hideToolbar := true, displayDocTitle := true } } }
  scripted (fun | .docFacts => said (.docFacts f) | .outline => said (.outline chapter) | r => board.answer r) fun d w => do
    d.calm; d.onDisk; w.saves
    d.isOn "the page of the action" 1
    check "the thumbnails" (panelOf (← d.state) == some .thumbnails)
    -- The user has it otherwise.
    d.key .escape
    d.menu 2 "Vertical Scrolling"; d.key (.function 9); d.key .home; d.menu 2 "Actual size"; d.calm
    discard <| d.light 0 hues "green"
    let before ← d.state
    d.ctrl 's'; d.press "Overwrite"; d.calm
    check s!"saved: {← d.status}" ((← d.status).startsWith "saved ")
    let s ← d.state
    check "the arrangement stays" (s.canvas.mode == .vertical && s.canvas.choice == .actual)
    same "the place stays" (s.canvas.page, s.canvas.top) (before.canvas.page, before.canvas.top)
    check "the side bar stays closed" (panelOf s).isNone
    d.wholeWindow "after the save"
    same "the title stays" (← d.title) "A title - page 1/2 - LeanPDF"
  -- One that is saved in full screen stays there.
  let f := { f with openSettings := { mode := some .fullScreen, prefs := { nonFullScreen := .useThumbs } } }
  scripted (fun | .docFacts => said (.docFacts f) | r => board.answer r) fun d w => do
    d.calm; d.onDisk; w.saves
    -- Without Escape, which would leave it.
    d.over 0 hues "green"; d.key (.character 'h')
    d.ctrl 's'; d.press "Overwrite"; d.calm
    check s!"saved: {← d.status}" ((← d.status).startsWith "saved ")
    check "still in full screen, without the side bar" ((← d.state).chrome.fullScreen && (panelOf (← d.state)).isNone)
    d.reads "LeanPDF is showing a.pdf"
    d.key .escape; d.key .escape; d.calm
    check "Escape leaves it, to the thumbnails" (!(← d.state).chrome.fullScreen && panelOf (← d.state) == some .thumbnails)

/-- `/FitWindow` and `/CenterWindow`: the window keeps the size that the user gave it, and says so. -/
def windowSizeCase : Test Unit := do
  scripted (plain (asking 2 (preferring { fitWindow := true, centerWindow := true }))) (opts := { size := (900, 700) }) fun d _ => do
    d.calm
    same "the size" (← d.state).window (900, 700)
    d.once "/FitWindow ignored (the window keeps its size)"
    d.once "/CenterWindow ignored (the window keeps its place)"
    d.wholeWindow "nothing else"
  scripted (plain (asking 2 (preferring { fitWindow := true }))) fun d _ => do
    d.calm
    check "only what the document asks for" (((← d.status).splitOn "CenterWindow").length == 1)

/-- The cases of this file. -/
def settingsCases : List Case := [
  { name := "gui.open.settings/layouts", what := "/PageLayout, and the user's view for the start", run := layoutsCase },
  { name := "gui.open.settings/action", needs := .worker, what := "/OpenAction: page, place, zoom, whatever is hidden or open"
    run := actionCase },
  { name := "gui.open.settings/never", needs := .worker, what := "scripts, addresses, other files, pages that are not there"
    run := neverCase },
  { name := "gui.open.settings/damaged", needs := .worker, what := "damaged values are noted, the others hold", run := damagedCase },
  { name := "gui.open.settings/panels", what := "/PageMode with an outline that comes late", run := panelsCase },
  { name := "gui.open.settings/hidden", what := "/HideToolbar, /HideMenubar, /HideWindowUI and Escape", run := hiddenCase },
  { name := "gui.open.settings/next", what := "nothing is left for the next document", run := nextCase },
  { name := "gui.open.settings/saved", what := "a save applies nothing again", run := settingsSavedCase },
  { name := "gui.open.settings/window", what := "/FitWindow and /CenterWindow are noted", run := windowSizeCase }]

end LeanPdf.Shell.Gui.Test
