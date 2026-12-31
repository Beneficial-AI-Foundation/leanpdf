import LeanPdf.Shell.Gui.Update

/-!
# The dispatcher of the lean-gtk viewer (task 30.10b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure checks, run by the elaborator: building
this module is running them.

    lake build GuiTests

They cover: every group of messages reaches its area; what an area changes elsewhere it says by a
message; what is not built is said; a late answer is dropped; what happens while a save runs; and the
canvas's requests, on three pages of 612 × 792 points in the default window. That a message changes no
other area's part is proved, not tested (`Gui.handle_canvas` and the theorems after it), as is
`Gui.late_answer_dropped`.
-/

namespace GuiTests.Dispatch

open LeanPdf.Shell LeanPdf.Shell.Gui LeanPdf.Shell.App

/-! ## Helpers -/

/-- A page of the worker's facts. -/
def pageFacts : Worker.Protocol.PageFacts := ⟨⟨0, 0, 612, 792⟩, 0, "", 0⟩

/-- The facts of a document of `n` pages. -/
def facts (n : Nat) : Worker.Protocol.DocFacts :=
  { repaired := false, encrypted := false, pages := List.replicate n pageFacts, openSettings := {}
    layers := none, attachments := ⟨[], [], 0, false⟩, protection := {}, saved := [], store := {} }

/-- The document that the program waits for at the start. -/
def first : Files.Opening := { grant := ⟨"/tmp/a.pdf", .cli⟩, bytes := .empty }

/-- The state when the window opens, without its bars: the canvas has the whole window. -/
def start : State := State.initial { bars := false } first

/-- An answer of the worker. -/
def said (r : Worker.Protocol.Response) : Answer := .response r 0

/-- The state after messages from outside. -/
def after (s : State) (ms : List Msg) : State := ms.foldl (fun s m => (update m s).1) s

/-- Answers of the worker as they come from the effect. -/
def replies (rs : List (Nat × Answer)) : Msg := .reply (.work rs)

/-- Three pages without an outline are open. -/
def opened : State := after start [replies [(outlineSerial, said (.outline [])), (factsSerial, said (.docFacts (facts 3)))]]

/-- The number of the first request after the start: the one for the first page. -/
def pageSerial : Nat := outlineSerial + 1

/-- A press of a key. -/
def press (k : LeanGtk.LogicalKey) (m : LeanGtk.Modifiers := {}) : Msg :=
  .key { physical := 0, logical := k, down := true, modifiers := m }

/-- The pages asked for, with their priorities. -/
def pagesAsked (s : State) : List (Nat × Nat) := s.asked.filterMap fun (w, prio) => match w with
  | .page k => some (k.page, prio)
  | _ => none

/-- The effects among the commands, by name. -/
def effects (cmds : List Cmd) : List String := cmds.filterMap fun
  | .app f => some f.name
  | _ => none

/-- Whether a command ends the program. -/
def quits (cmds : List Cmd) : Bool := cmds.any fun | .quit => true | _ => false

/-- The area a message belongs to. -/
def areaOf : Msg → String
  | .canvas _ => "canvas" | .overlay _ => "overlay" | .edit _ => "edit" | .chrome _ => "chrome"
  | .side _ => "side" | .files _ => "files" | .work _ => "work" | _ => "shared"

/-! ## The start and the canvas -/

-- The start waits for the facts and the outline, and nothing else.
#guard start.asked == [(.facts firstDocument, 0), (.outline 1, 0)] && start.pages.size == 0
-- The document is there; the page in view is asked for first, then the next one.
#guard opened.pages.size == 3 && opened.files.opening.isNone && opened.files.grant == some first.grant &&
  pagesAsked opened == [(0, 0), (1, 1)] && opened.gen == 1
-- A document that the worker refuses: the user is told, nothing is open.
#guard
  let s := after start [replies [(factsSerial, said (.error .pageFailed "broken"))]]
  s.pages.size == 0 && s.files.failed && s.chrome.status == "/tmp/a.pdf could not be opened: broken"
-- Two notches in one step of time: the first is drawn at once, the second with the step.
#guard
  let notch : Msg := .canvas (.wheel ⟨0, 48⟩)
  let s := after opened [notch]
  let t := after s [notch]
  s.canvas.top == 96 && t.canvas.top == 96 && (after t [.canvas .step]).canvas.top == 192 &&
    (after s [.canvas .step]).canvas.pacing == false
-- End goes to the last page, from its top: the first page is no longer wanted, the last one is urgent.
#guard
  let (s, cmds) := update (press .end) opened
  (View.placeOf s.canvas.places 2).map View.topFor == some s.canvas.top && pagesAsked s == [(1, 1), (2, 0)] &&
    effects cmds == ["cancelling a request", "a request to the worker"]
-- An image that arrives is kept; an answer that nobody waits for is dropped.
#guard
  let image := said (.image 1 1 ⟨#[0, 0, 0, 255]⟩ true)
  let s := after opened [replies [(pageSerial, image), (9, image)]]
  s.canvas.images.map (·.isSome) == #[true, false, false] && pagesAsked s == [(1, 1)]
-- An image that is not complete is shown, and the user is told; one of a wrong size is refused.
#guard
  let s := after opened [replies [(pageSerial, said (.image 1 1 ⟨#[0, 0, 0, 255]⟩ false))]]
  let t := after opened [replies [(pageSerial, said (.image 2 1 ⟨#[0, 0, 0, 255]⟩ true))]]
  s.canvas.unfinished == [0] && s.chrome.status == "page 1 is not complete" &&
    t.canvas.failed == [0] && t.canvas.images.all (·.isNone)
-- Another zoom voids images and requests, and keeps the middle of the view.
#guard
  let s := after opened [press (.character '-')]
  s.canvas.choice == .pct 100 && s.canvas.zooms[0]? == some (85 / 64) &&
    pagesAsked s == [(0, 0), (1, 1)] && s.work.pending.length == 2
-- Commands that jump: the last page is the current one although its middle is not in the middle.
#guard
  let s := after opened [.command .lastPage]
  s.canvas.page == 2 && (after s [.command .prevPage]).canvas.page == 1 &&
    (after s [.command .firstPage]).canvas.page == 0
-- The canvas follows the size of the window without a word of the canvas's own.
#guard
  let s := after opened [.window (.resized ⟨800, 600⟩)]
  s.window == (800, 600) && s.canvas.view == (800, 600)

/-! ## Late answers -/

/-- The image of page 1, asked for before the zoom changed. -/
def lateImage : Msg := replies [(pageSerial, said (.image 1 1 ⟨#[0, 0, 0, 255]⟩ true))]

-- This request was given up with the old zoom: its answer reaches nobody, and starts nothing.
#guard
  let s := after opened [press (.character '-')]
  let (t, cmds) := update lateImage s
  t.canvas.images.all (·.isNone) && t.asked == s.asked && effects cmds == [] &&
    (handle (.work (.answers [(pageSerial, .cancelled)])) s).send.isEmpty
-- The same after the document was closed.
#guard
  let s := after opened [.command .close]
  let t := after s [lateImage]
  s.pages.size == 0 && s.asked == [] && t.canvas.images.size == 0
-- Even if it came through, an area takes only an image that it would ask for now.
#guard
  let k : View.Key := { opened.canvas.key opened.gen 0 with zoom := 7 }
  (after opened [.answer (.page k) (said (.image 1 1 ⟨#[0, 0, 0, 255]⟩ true))]).canvas.images.all (·.isNone)
-- The same want is asked for once.
#guard
  let ask : Msg := .work (.ask (.text 1 0) 1)
  (after opened [ask, ask]).work.pending.length == opened.work.pending.length + 1
-- The timer runs while something is asked, and only then.
#guard opened.work.ticking && !(after opened [.command .close, .work .tick, replies []]).work.ticking

/-- How often the commands ask to be told of an answer, and how many timers of the requests they start, with their time in ms. -/
def looks (cmds : List Cmd) : Nat × List Nat :=
  (cmds.countP fun | .app (.work .watch) => true | _ => false,
    cmds.filterMap fun | .after ns (.work .tick) => some (ns / 1000000) | _ => none)

/-- An image for the first page. -/
def firstImage : Nat × Answer := (pageSerial, said (.image 1 1 ⟨#[0, 0, 0, 255]⟩ true))

-- `Route.late`: the facts bring requests, so the program asks to be told again, once; the slow timer runs too. News ends
-- the question, and it is asked again while something is awaited. What the slow timer collects does not end it.
#guard
  let (t, again) := update (.reply (.news none [firstImage])) opened
  let (u, twice) := update (replies [firstImage]) opened
  opened.work.watching && looks again == (1, []) && looks twice == (0, []) && t.work.watching && t.work.ticking &&
    u.work.watching && t.canvas.images[0]?.any (·.isSome) && t.asked == u.asked
-- The slow timer goes on while something is asked. News when nothing is asked starts nothing.
#guard
  let (t, cmds) := update (.work .tick) opened
  let (_, on) := update (replies []) t
  let empty := after opened [.command .close, .reply (.news none [])]
  let (_, off) := update (replies []) (after empty [.work .tick])
  effects cmds == ["collecting answers"] && looks on == (0, [slowMs]) && looks off == (0, []) && !empty.work.watching
-- News can say why a worker was replaced.
#guard
  let t := after opened [.reply (.news (some "it died") [])]
  t.chrome.status == Work.stoppedText "it died" && t.work.watching
-- `Route.timer`: only the fast timer.
#guard
  let s := after (State.initial { bars := false, route := .timer } first) [.work .tick]
  let (t, cmds) := update (replies [(factsSerial, said (.docFacts (facts 3)))]) s
  looks cmds == (0, [pollMs]) && !t.work.watching

/-! ## Every message reaches its area, and says what it does elsewhere -/

-- What saves, opens and exports, and that nothing is lost when an operation fails: `GuiTests/GuiFiles.lean`.

-- Every effect that is not built comes back as this, and the user sees it.
#guard (after opened [.reply (.notBuilt "the file chooser" "30.14")]).chrome.status ==
  "not built yet: the file chooser (task 30.14)"

/-- The commands that can run with a document and nothing else, by area. -/
def commandAreas : List (String × List Menu.Cmd) :=
  ["canvas", "overlay", "edit", "chrome", "side", "files"].map fun a =>
    (a, Menu.Cmd.all.filter fun c => areaOf (route none c) == a)

-- Every command has an area; together they are all.
#guard (commandAreas.map (·.2.length)).sum == Menu.Cmd.all.length
#guard commandAreas.map (fun (a, cs) => (a, cs.length)) ==
  [("canvas", 18), ("overlay", 3), ("edit", 7), ("chrome", 2), ("side", 1), ("files", 7)]
-- A command that cannot run does nothing: no mark is selected.
#guard (handle (.command .deleteMark) opened).send.isEmpty
-- Without a document only Open, Quit and About can.
#guard Menu.Cmd.all.filter (·.enabled start.context) == [.openFile, .quit, .about]
-- While the first file is being opened Close ends that, by key and in the menu; a late answer changes nothing.
#guard start.can .close && !(State.empty {} "").can .close &&
  (let s := after start [press (.character 'w') { control := true }]
   s.files.opening.isNone && !s.can .close && (after s [replies [(factsSerial, said (.docFacts (facts 7)))]]).pages.isEmpty)

/-! ## Keys with and without activation -/

/-- The gesture that lean-gtk reports for a press of `k`, with its activation. -/
def gesture (k : LeanGtk.LogicalKey) (m : LeanGtk.Modifiers := {}) : Option Msg :=
  let e : LeanGtk.Event := { raw := .key { physical := 0, logical := k, down := true, modifiers := m } }
  ((LeanGtk.Activation.State.initial.observe e).2).map (.gesture e)

-- The release of a mouse button gives the canvas's node another key, so that it loses the focus and the
-- ring that would make each frame of a scroll slow; the pages do not move and are not asked for again.
#guard
  let up : LeanGtk.Event := { raw := .pointer { position := ⟨5, 5⟩, action := .up 1 } }
  match (LeanGtk.Activation.State.initial.observe up).2 with
  | none => false
  | some act =>
    let (s, cmds) := run mostSteps [.gesture up act] opened []
    let key (s : State) := (s.canvasView.one.children[0]?).map (·.key)
    s.canvas.clicks == 1 && key s != key opened && s.canvas.top == opened.canvas.top && cmds.isEmpty

-- A command of a key brings the activation of the press to the area: Copy needs it.
#guard (gesture (.character 'c') { control := true }).any fun m =>
  match (handle m opened).send with
  | [.command .copy (some act)] => match route (some act) .copy with
    | .overlay (.copy (some _)) => true
    | _ => false
  | _ => false
-- lean-gtk reports a press as a gesture and as a raw key: it counts once. Repeats count.
#guard
  let k : LeanGtk.KeyEvent := { physical := 0, logical := .down, down := true }
  let s := after opened ((gesture .down).toList ++ [.held k])
  s.canvas.top == 96 && (after s [.canvas .step, .held { k with «repeat» := true }]).canvas.top == 192

/-! ## Transients, Escape -/

/-- The find bar and the Highlight tool's pop-over are open. -/
def busyWindow : State :=
  { opened with overlay := { opened.overlay with findOpen := true }
                edit := { opened.edit with ui := { opened.edit.ui with popover := true } } }

-- Escape closes the topmost, then the next; then nothing is left.
#guard
  let s := after busyWindow [press .escape]
  let t := after s [press .escape]
  s.opened == [.find] && t.opened == [] && (after t [press .escape]).opened == []
-- Escape also ends the selection.
#guard
  let s : State := { opened with overlay := { opened.overlay with sel := some ⟨⟨0, 1⟩, ⟨0, 2⟩⟩ } }
  (after s [press .escape]).overlay.sel == none
-- A press on the pages closes the find bar and keeps the pop-over, whose tool it uses.
#guard (after busyWindow [.pressed .pages]).opened == [.hlPop]
-- A bar that opens closes its rival.
#guard (after busyWindow [.opening .goto]).opened == [.hlPop]

/-! ## Closing, and while a save runs -/

-- Quit ends the program: by key, by command, by the window's button.
#guard [press (.character 'q') { control := true }, .command .quit, .window .closeRequested].all fun m =>
  quits (update m opened).2
-- Not while a mark is not saved: nothing is lost before the question about it is built.
#guard
  let mark : Marks.Store := { marks := #[default], nextId := 2 }
  let s : State := { opened with edit := { opened.edit with marks := mark } }
  s.edit.marks.dirty && !quits (update (.command .quit) s).2 &&
    (after s [.command .close]).pages.size == 3

/-- A save runs. -/
def saving : State := { opened with files := { opened.files with busy := some "saving to a.pdf" } }

-- What looks at the document works; what would change it, and the end, have to wait.
#guard (after saving [.canvas (.wheel ⟨0, 48⟩)]).canvas.top == 96 &&
  (after saving [.command .lastPage]).canvas.page == 2
#guard [Msg.command .close, .command .undo, .window .closeRequested, .files .save, .edit .undo,
    press (.character 'q') { control := true }, press .escape].all fun m =>
  let (s, cmds) := update m saving
  s.chrome.status == "saving to a.pdf: please wait until it has finished" && !quits cmds &&
    s.pages.size == 3
-- What only tidies up is dropped without a word.
#guard (after saving [.pressed .pages]).chrome.status == ""

/-! ## A second document -/

-- The bytes of another file: the old document goes at once, with its requests, because the worker
-- answers for the new one from now on; then the canvas starts again.
#guard
  let asked := after opened [.command .openFile, .reply (.chooser (.listed 1 "/tmp" (.ok [("b.pdf", false)]))),
    .files (.chooser (.pick 0)), .files (.chooser .confirm),
    .reply (.chooser (.granted (.opened "/tmp/b.pdf") ⟨"/tmp/b.pdf", .openDialog⟩))]
  let (s, cmds) := update (.reply (.file (.read ⟨"/tmp/b.pdf", .openDialog⟩ (.ok .empty)))) asked
  let serial := (s.work.pending.getLast?.map (·.serial)).getD 0
  let t := after s [replies [(serial, said (.docFacts (facts 5)))]]
  effects cmds == ["cancelling a request", "cancelling a request", "another document for the worker",
      "a request to the worker"] &&
    s.pages.size == 0 && s.asked == [(.facts 2, 0)] && t.pages.size == 5 && t.gen == 3 &&
    t.canvas.top == 0 && pagesAsked t == [(0, 0), (1, 1)] &&
    t.work.pending.all fun p => p.want.gen == some t.gen
-- The same document again after a save: it stays on screen, and so does the place in it.
#guard
  let s := after opened [.canvas (.wheel ⟨0, 48⟩), .canvas .step]
  let again : Files.Opening := { first with after := { keepView := true } }
  let step := Files.start s.files again
  let t := after { s with files := step.part } step.send
  let u := after t [replies [(t.work.next - 1, said (.docFacts (facts 3)))]]
  t.pages.size == 3 && u.files.opening.isNone && u.canvas.top == s.canvas.top && u.gen == 2 &&
    u.canvas.images.size == 3

end GuiTests.Dispatch
