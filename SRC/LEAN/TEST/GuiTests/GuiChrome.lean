import LeanPdf.Shell.Gui.Update
import LeanGtk.App.Snapshot

/-!
# The window around the pages (task 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure checks, run by the elaborator:

    lake build GuiTests

They cover: the menus are the command table; what can run now; the buttons that do not fit are in the
overflow menu; the page field and the go-to bar; presses, menus and keys; what a document hides, full
screen; the status line; the panels of the side bar; and that the panel of the files touched is the log.
How it looks was checked by eye.
-/

namespace GuiTests.GuiChrome

open LeanPdf.Shell LeanPdf.Shell.Gui LeanPdf.Shell.App
open Chrome (Popup)

/-! ## Helpers -/

/-- The facts of a document of `n` pages with labels `i, ii, 3, 4, …`. -/
def facts (n : Nat) : Worker.Protocol.DocFacts :=
  { repaired := false, encrypted := false
    pages := (List.range n).map fun i => ⟨⟨0, 0, 612, 792⟩, 0, ["i", "ii"].getD i (toString (i + 1)), 0⟩
    openSettings := {}, layers := none, attachments := ⟨[], [], 0, false⟩, protection := {}, saved := []
    store := {} }

/-- The state when the window opens. -/
def start (o : Options := {}) : State := State.initial o { grant := ⟨"/tmp/a.pdf", .cli⟩, bytes := .empty }

/-- The state after messages from outside. -/
def after (s : State) (ms : List Msg) : State := ms.foldl (fun s m => (update m s).1) s

/-- An answer to the request for `want`, if there is one under way. -/
def reply (s : State) (want : Want) (r : Worker.Protocol.Response) : State :=
  after s ((s.work.pending.filter (·.want == want)).map fun p =>
    .reply (.work [(p.serial, .response r 0)]))

/-- A document is open. -/
def openedWith (f : Worker.Protocol.DocFacts) (o : Options := {}) : State :=
  reply (start o) (.facts firstDocument) (.docFacts f)

/-- Twelve pages are open. -/
def opened : State := openedWith (facts 12)

/-- A press of a key. -/
def press (k : LeanGtk.LogicalKey) (m : LeanGtk.Modifiers := {}) : Msg :=
  .key { physical := 0, logical := k, down := true, modifiers := m }

/-- A click at a point of the window: what the gestures report. -/
def click (x y : Int) (button : UInt8 := 1) : Msg :=
  let e : LeanGtk.Event := { raw := .pointer { action := .down button, position := ⟨.ofPx x, .ofPx y⟩ } }
  match (LeanGtk.Activation.State.initial.observe e).2 with
  | some act => .gesture e act
  | none => .chrome (.status "no gesture")

/-- All nodes of a window. -/
def nodesOf (n : LeanGtk.Node Msg) : List (LeanGtk.Node Msg) :=
  n :: n.children.attach.toList.flatMap fun c => nodesOf c.val
termination_by sizeOf n
decreasing_by
  have h := Array.sizeOf_lt_of_mem c.property
  cases n
  simp at h ⊢
  omega

/-- The identities of all nodes. -/
def idsOf (n : LeanGtk.Retained Msg) : List LeanGtk.NodeId :=
  n.id :: n.children.attach.toList.flatMap fun c => idsOf c.val
termination_by sizeOf n
decreasing_by
  have h := Array.sizeOf_lt_of_mem c.property
  cases n
  simp at h ⊢
  omega

/-- The texts that the window shows. -/
def texts (s : State) : List String :=
  (s.view.nodes.toList.flatMap nodesOf).filterMap fun n =>
    if n.kind == .custom Chrome.Still.node && !n.props.label.startsWith "i" then some n.props.text else none

/-- The icons that the window shows. -/
def icons (s : State) : List String :=
  (s.view.nodes.toList.flatMap nodesOf).filterMap fun n =>
    if n.kind == .custom Chrome.Still.node && n.props.label.startsWith "i" then some n.props.text else none

/-! ## Menus -/

/-- A menu of the command table as it should be shown: title, keys, and whether it can be chosen. -/
def expected (s : State) (es : List Menu.Entry) : List (String × String × Bool) := es.filterMap fun
  | .cmd c | .check c _ => some (c.label, c.accelOn s.opts.platform, s.can c)
  | _ => none

/-- The rows of a menu that are commands. -/
def shown (s : State) (p : Popup) : List (String × String × Bool) :=
  (Chrome.rows s p).filterMap fun r => match r.send with
    | [.command _ _] => some (r.title, r.keys, true)
    | _ => none

-- Every menu of the menu bar has the commands of the table that can run now, in its order.
#guard (List.range Menu.menubar.length).all fun i =>
  ((Menu.menubar[i]?).map fun m => (expected opened m.entries).filter (·.2.2) ==
    (shown opened (.menu i))).getD false
-- And its other rows are there but cannot be chosen.
#guard (List.range Menu.menubar.length).all fun i =>
  ((Menu.menubar[i]?).map fun m => (expected opened m.entries).all fun (t, k, _) =>
    (Chrome.rows opened (.menu i)).any fun r => r.title == t && r.keys == k).getD false
-- Without a document only Open, Quit and About are left.
#guard ((List.range Menu.menubar.length).flatMap fun i => (shown (start) (.menu i)).map (·.1)) ==
  [Menu.Cmd.openFile, .close, .quit, .about].map (·.label)
-- A check mark shows what is on: vertical scrolling, no spreads; the side bar once it is open.
#guard ((Chrome.rows opened (.menu 2)).filter (·.checked)).map (·.title) == ["Vertical Scrolling", "No Spreads"]
#guard ((Chrome.rows (after opened [.command .outline]) (.menu 2)).filter (·.checked)).any (·.title == "Sidebar")

-- The heading opens its menu; the row is chosen by the keys and does what the command does.
#guard
  let s := after opened [.chrome (.popup (.menu 4))]
  s.chrome.popup == some (.menu 4) && (texts s).contains "About LeanPDF" &&
    (after s [press .down, press .enter]).chrome.about &&
    (after s [press .escape]).chrome.popup.isNone
-- F10 and Alt with the letter open a menu; right goes to the next one.
#guard (after opened [press (.function 10)]).chrome.popup == some (.menu 0)
#guard (after opened [press (.character 'v') { alt := true }]).chrome.popup == some (.menu 2)
#guard (after opened [press (.function 10), press .right]).chrome.popup == some (.menu 1)
-- A press beside the menu closes it and does nothing else; one on the heading leaves it to the tap.
#guard
  let s := after opened [.chrome (.popup (.menu 0))]
  let t := after s [click 700 500]
  t.chrome.popup.isNone && t.canvas.top == s.canvas.top && (after s [click 20 10]).chrome.popup.isSome
-- With an open menu the keys that scroll do nothing.
#guard (after opened [.chrome (.popup (.menu 0)), press .pageDown]).canvas.top == opened.canvas.top
-- The right button opens the context menu over the pages, not over the bars.
#guard (after opened [click 600 500 3]).chrome.popup == some .context
#guard (after opened [click 600 50 3]).chrome.popup.isNone
-- While a menu is open the pointer opens the one whose heading it reaches.
#guard (after opened [.chrome (.popup (.menu 0)),
  .chrome (.hover { key := "menu 3", clicks := 0, tip := "", at' := ⟨0, 0, 1, 1⟩ } true)]).chrome.popup == some (.menu 3)

/-! ## The tool bar -/

/-- A narrow window. -/
def narrow : State := openedWith (facts 12) { size := (420, 600) }

/-- The names of the buttons in the tool bar. -/
def buttons (s : State) : List String := (Chrome.tools s).filterMap fun
  | (.button b, _) => some b.path
  | _ => none

-- In a wide window all buttons fit. In a narrow one some do not: what is left out is in the menu.
#guard (Chrome.leftOut opened).isEmpty
#guard !(Chrome.leftOut narrow).isEmpty && (buttons narrow).length < (buttons opened).length &&
  (buttons narrow ++ (Chrome.leftOut narrow).map (·.path)).length == (buttons opened).length
#guard (Chrome.rows narrow .more).length > (Chrome.rows opened .more).length
-- No piece of the bar leaves the window, or covers another one.
#guard [opened, narrow].all fun s =>
  let bs := (Chrome.tools s).map (·.2)
  let (w, _) := Chrome.inner s
  bs.all (fun b => 0 ≤ b.x && b.x + b.w ≤ w) && (bs.zip (bs.drop 1)).all fun (a, b) => a.x + a.w ≤ b.x
-- Every icon in use is drawn.
#guard (icons opened ++ icons narrow ++ Toolbar.ViewChoice.all.map (·.key) ++
  Sidebar.panels.map (·.icon)).all fun name => !(Chrome.icon name).isEmpty

/-! ## Fields -/

-- The page field shows the label of the page. A click in it, then a label and Enter, goes there.
#guard Chrome.pageText opened == "i"
/-- The middle of the page field. -/
def fieldAt : Int × Int := ((Chrome.pieceBox opened (· == .field)).map fun b => (b.x + 5, b.y + 10)).getD (0, 0)

/-- A label is typed into the page field. -/
def typed (text : String) : State :=
  after opened [click fieldAt.1 fieldAt.2, .chrome (.page (.edit text))]
#guard (typed "ii").chrome.typing == some .page && (after (typed "ii") [press .enter]).canvas.page == 1
#guard (after (typed "12") [press .enter]).canvas.page == 11
#guard
  let s := after (typed "99") [press .enter]
  s.canvas.page == 0 && Chrome.statusText s == "no page with label or number \"99\"" && s.chrome.typing.isNone
-- Escape gives up; so does a click on the page. Keys that write are no commands meanwhile.
#guard (after (typed "12") [press .escape]).canvas.page == 0
#guard (after (typed "12") [click 600 500]).chrome.typing.isNone
#guard (after (typed "1") [press (.character '+')]).canvas.choice == opened.canvas.choice
-- The go-to bar: opened by its command, it has the keyboard; a wrong entry stays.
#guard
  let s := after opened [.command .gotoPage]
  s.chrome.typing == some .goto && s.canvas.view.2 < opened.canvas.view.2 &&
    (after s [.chrome (.goto (.edit "3")), press .enter]).canvas.page == 2 &&
    (after s [.chrome (.goto (.edit "x")), press .enter]).chrome.gotoText == some "x" &&
    (after s [press .escape]).chrome.gotoText.isNone
-- `Cmd.focus` finds the fields by the identities that lean-gtk gives them; and no two siblings have the
-- same key, with a menu open, a side bar and without.
#guard
  let s := after opened [.command .gotoPage]
  match LeanGtk.Snapshot.keyed .default none s.view with
  | .error _ => false
  | .ok tree => (idsOf tree).contains (Look.fieldId s.chrome .goto) &&
      (idsOf tree).contains (Look.fieldId s.chrome .page) && (LeanGtk.Keyed.diagnostics tree).isEmpty

/-! ## The document's wishes, the status line -/

/-- A document that opens in full screen and hides the tool bar. -/
def full : State := openedWith { facts 12 with
  openSettings := { mode := some .fullScreen, prefs := { hideToolbar := true } } }

-- Full screen shows who draws the window; Escape leaves it, then shows the tool bar again.
#guard full.chrome.fullScreen && (texts full).any (·.startsWith "LeanPDF is showing a.pdf") &&
  !(Chrome.above full).contains .toolbar
#guard
  let s := after full [press .escape]
  !s.chrome.fullScreen && !(Chrome.above s).contains .toolbar &&
    (Chrome.above (after s [press .escape])).contains .toolbar
-- What the status line says of the file.
#guard (Chrome.statusText (openedWith { facts 3 with repaired := true, encrypted := true })).length >
  (Chrome.statusText (openedWith (facts 3))).length
-- Messages of the document on the page that is shown: the warning about fonts has a bar of its own.
#guard
  let s := reply opened (.fonts opened.gen 0) (.pageInfo "" 612 792 0 { faces := [], type0 := true })
  (Chrome.below s).contains .fonts && !(Chrome.below opened).contains .fonts

/-! ## The files touched -/

/-- A log with a name longer than a line. -/
def log : List Effect.FileEntry :=
  [⟨.query, "/tmp/a.pdf"⟩, ⟨.read, "/tmp/" ++ String.ofList (List.replicate 300 'x')⟩]

-- The panel has the rows of the log, whole and in order.
#guard (Chrome.fileLines 60 log).foldl (· ++ ·) "" == (Menu.panelRows log).foldl (· ++ ·) ""
#guard
  let s := after opened [.chrome (.files log)]
  (Chrome.fileLines (Chrome.filesShape s).2.2.1 log).all ((texts s).contains ·) &&
    (after s [press .escape]).chrome.files.isNone

/-! ## The side bar -/

/-- An outline: two chapters, the first with a section. -/
def outline : List Worker.Protocol.OutlineItem :=
  [{ title := "One", depth := 0, count := none, target := .none },
   { title := "Section", depth := 1, count := none, target := .none },
   { title := "Two", depth := 0, count := none, target := .none }]

/-- The outline has come, and the panel is drawn. -/
def withOutline : State := after (reply opened (.outline opened.gen) (.outline outline)) [.side .unveiled]

-- It opens the side bar, unless the user has said what he wants; the canvas gets narrower.
#guard !opened.side.shown && withOutline.side.shown && withOutline.canvas.view.1 < opened.canvas.view.1 &&
  withOutline.canvas.view.1 + Side.inset withOutline == withOutline.window.1
#guard !(reply (after opened [.command .outline, .command .outline]) (.outline opened.gen) (.outline outline)).side.shown
-- A closed chapter hides its section.
#guard (texts withOutline).contains "One" && !(texts withOutline).contains "Section" &&
  (texts (after withOutline [.side (.outlineRow 0)])).contains "Section"

/-- The thumbnails under way. -/
def thumbs (s : State) : List Nat := s.asked.filterMap fun (w, _) => match w with
  | .thumbnail k => some k.page
  | _ => none

-- Thumbnails are asked for only while their panel is open, two at a time, after the pages.
#guard (thumbs withOutline).isEmpty
#guard
  let s := after withOutline [.side (.panel .thumbnails)]
  thumbs s == [0, 1] || (thumbs s).length == Side.jobs
#guard (thumbs (after withOutline [.side (.panel .thumbnails), .command .outline])).isEmpty
-- The arrow keys belong to the thumbnails after a click on one, until a click elsewhere.
#guard
  let s := after withOutline [.side (.panel .thumbnails), .side (.thumb 0), press .down, press .down]
  s.side.selected == some 2 && s.canvas.page == 0 && (after s [press .enter]).canvas.page == 2 &&
    (after s [click 900 500]).side.selected.isNone
-- The divider: its drag sets the width, within limits.
#guard
  let s := after withOutline [.side (.drag 50 false), .side (.drag 80 true)]
  s.side.width == withOutline.side.width + 80 && s.side.grabbed.isNone &&
    (after s [.side (.drag 9000 true)]).canvas.view.1 ≥ 100

end GuiTests.GuiChrome
