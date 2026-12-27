import GuiTests.GuiCanvas

/-!
# How a document asks to be opened (task 30.38)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure checks, run by the elaborator:

    lake -R -Kgtk=true build GuiTests

They cover `Gui/OpenSettings.lean`, what each area takes from it, and what a worker could send that the core never
does. The same with files and pixels: the cases `gui.open.settings/…` of `viewer-gtk-test`.
-/

namespace GuiTests.GuiOpenSettings

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.Gui LeanPdf.Shell.App
open Worker.Protocol (OpenFacts DocFacts DestFacts)
open GuiTests.Dispatch GuiTests.GuiCanvas

/-- Seven pages with these settings. -/
def asking (o : OpenFacts) : DocFacts := { facts 7 with openSettings := o }

/-- The plan for them. -/
def planOf (o : OpenFacts) (opts : Options := {}) : OpenSettings.Plan := OpenSettings.plan opts (.ofFacts .empty (asking o))

/-- The window when the facts have come. -/
def opened (o : OpenFacts) : State := after (State.initial {} first) [replies [(factsSerial, said (.docFacts (asking o)))]]

/-- A destination on a page, by its index. -/
def to (page : Nat) (fitSpec : Doc.Nav.Fit) : OpenFacts :=
  { dest := some { name := none, target := .index page, page := some page, fitSpec } }

/-! ## The plan -/

-- No settings: the user's view, the beginning, everything shown, nothing said.
#guard
  let p := planOf {} { mode := (.page, .odd) }
  p.view == (.page, .odd) && !p.rtl && p.zoom == .auto && p.jump.isNone && p.mode.isNone && p.hidden == {} &&
    p.title.isNone && p.note == "" && !p.fullScreen
-- A layout of the document goes before the user's view.
#guard (planOf { layout := some .oneColumn } { mode := (.page, .odd) }).view == (.vertical, .none)
-- A page that the document does not have, which the core never sends: no place, and no zoom either.
#guard (planOf (to 6 .fit)).jump.isSome && (planOf (to 7 .fit)).jump.isNone && (planOf (to 7 .fit)).zoom == .auto
-- The zoom of `/XYZ`; an unknown one keeps the automatic zoom.
#guard (planOf (to 1 (.xyz none none (some ⟨15, 1⟩)))).zoom == .pct 150 &&
  (planOf (to 1 (.xyz none none (some ⟨0, 0⟩)))).zoom == .auto &&
  (planOf (to 1 (.xyz none none (some ⟨-2, 0⟩)))).zoom == .auto && (planOf (to 1 .fit)).zoom == .pageFit
-- The title only if it is asked for, and not a blank one.
#guard
  let title (t : String) (ask : Bool) := (planOf { title := some t.toUTF8.toList, prefs := { displayDocTitle := ask } }).title
  title "A title" true == some "A title" && (title "A title" false).isNone && (title " \n " true).isNone &&
    (planOf { prefs := { displayDocTitle := true } }).title.isNone
-- The notes: first what is damaged, then the window; nothing of the window in full screen.
#guard (planOf { issues := [.badValue "PageMode", .actionIgnored "JavaScript".toUTF8.toList]
                 prefs := { fitWindow := true, centerWindow := true } }).note ==
  "; invalid /PageMode ignored; open action /JavaScript ignored (not executed)\
   ; /FitWindow ignored (the window keeps its size); /CenterWindow ignored (the window keeps its place)"
#guard (planOf { mode := some .fullScreen, prefs := { fitWindow := true, centerWindow := true } }).note == ""
-- The page mode in full screen and after it.
#guard
  let p := planOf { mode := some .fullScreen, prefs := { nonFullScreen := .useOutlines } }
  p.modeNow true == some .fullScreen && p.modeNow false == some .useOutlines &&
    (planOf { mode := some .useThumbs }).modeNow false == some .useThumbs && ((planOf {}).modeNow false).isNone

/-! ## The window -/

/-- Page 3 is at the top of the canvas with its height 500, to within a pixel. -/
def holds (s : State) : Bool :=
  (under s (s.canvas.port.1 / 2) 0).any fun (p, pt) => p == 2 && (pt.y - 500).abs * s.canvas.zooms[2]?.getD 1 ≤ 1

/-- A place in the middle of page 3. -/
def middle : OpenFacts := to 2 (.xyz none (some ⟨500, 0⟩) none)

-- The place holds while the window finds its size: bars that go, a panel that opens, another size, another scale.
#guard holds (opened middle)
#guard holds (opened { middle with prefs := { hideToolbar := true, hideMenubar := true, hideWindowUI := true } })
#guard holds (opened { middle with mode := some .useThumbs })
-- Page by page too, at a zoom where the rest of the page fills the canvas.
#guard holds (opened { to 2 (.xyz none (some ⟨500, 0⟩) (some ⟨2, 0⟩)) with mode := some .useThumbs, layout := some .singlePage })
#guard holds (after (opened middle) [.window (.resized ⟨.ofPx 800, .ofPx 700⟩)])
#guard
  match LeanGtk.Scale.ofRat? 2 with
  | some two => holds (after (opened middle) [.window (.resized ⟨.ofPx 800, .ofPx 700⟩), .scaled two])
  | none => false
-- When the user has moved, by a key, the wheel or a command, it holds no more.
#guard
  [press .pageDown, .canvas (.wheel ⟨0, .ofPx 200⟩), .command .nextPage].all fun m =>
    let s := after (opened middle) [m, .canvas .drawn, .canvas .step]
    let t := after s [.window (.resized ⟨.ofPx 800, .ofPx 700⟩)]
    !holds s && !holds t && s.canvas.page == t.canvas.page

-- How to get the window back can be read, however long the path is and whatever else is said: the line is cut at its end.
#guard
  let path := "/a/" ++ "".pushn 'x' 200 ++ "/report.pdf"
  let f := { hideToolbar := true, hideMenubar := true, hideWindowUI := true : Doc.OpenSettings.Prefs }
  let o : OpenFacts := { mode := some .fullScreen, prefs := f, issues := [.badValue "PageLayout", .badValue "Direction"] }
  let s := after (State.initial { size := (800, 600) } { grant := ⟨path, .cli⟩, bytes := .empty })
    [replies [(factsSerial, said (.docFacts (asking o)))]]
  match (Chrome.statusText s).splitOn Viewer.hiddenNote with
  | [before, _] => before.startsWith "report.pdf: page 1/7" && Look.width (before ++ Viewer.hiddenNote) < 780
  | _ => false

-- A save opens the document again and changes nothing of the view.
#guard
  let s := after (opened { middle with prefs := { hideToolbar := true }, mode := some .useThumbs })
    [press .escape, .side .toggle, .canvas (.go .last), .canvas (.zoom (.choose .actual))]
  let t := after s [.notice (.opened true)]
  t.canvas.page == 6 && t.canvas.top == s.canvas.top && t.canvas.choice == .actual && !t.side.shown &&
    t.chrome.hidden == {} && !(after s [.notice (.opened false)]).chrome.hidden == {}

end GuiTests.GuiOpenSettings
