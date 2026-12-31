import LeanPdf.Shell.Gui.Stills
import LeanPdf.Shell.Gui.View
import LeanPdf.Shell.Gui.Work

/-!
# The dispatcher (tasks 30.9, 30.10b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. `update` takes one message from outside
and handles it together with everything that follows from it in the same turn: each step of an area may
send messages to others (`Step.send`), and these are handled before anything else.

* A message of an area goes to that area's `update` and changes only its part (`handle_canvas` and the
  other theorems below).
* A key is offered to the files (a question is open), to an open menu or field of the chrome, the marks, the overlay, the side bar, the canvas
  and the chrome; the first that takes it ends the search. Escape that nobody takes is `Msg.escape`.
* Presses come from `LeanGtk.Sub.activated`, so that Copy has the activation it needs; `Sub.rawKeys`
  adds the repeats of a held key.
* A press goes to the chrome, which knows what is where; over the pages it comes back as `Msg.pressed` and
  `Msg.pointer`, which is offered to the marks, then to the overlay.
* The dispatcher counts the clicks (`Clicks.next`) and adds the pointer's place on the canvas
  (`State.onCanvas`). While the question about a link is open, a press goes only to it; while a question about
  files or the chooser is open (`Files.Part.modal`), to nobody: their buttons have taps of their own.
* News go to all areas, each of which may change its own part.
* An answer of the worker goes to the area that wants it (`answer`).
* While a save runs, what would change the document is refused (`Msg.whileBusy`); so it is while a file is read,
  except to quit (`Files.Part.leaves`).
* Another scale of the window (`Msg.scaled`) goes to the canvas first, which keeps the page in view, then to all
  areas as news: none of them keeps a picture that was made for the old one.
* At the end the canvas learns its size, if the others leave it another one (`State.room`), and the chrome
  and the side bar learn that another page is shown (`turned`); requests for texts that nobody waits for any more are
  dropped (`Overlay.leave`); a message about a view that is gone is
  forgotten (`Chrome.forget`); the new texts and icons of the window are
  drawn (`State.drawStills`).

A row that fills in the hooks of its area does not edit this file. The checks are in
`SRC/LEAN/TEST/GuiTests/Dispatch.lean`.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf.Shell.App

/-- What one message gives: the state after it, commands, and the messages that follow from it. -/
structure Turn where
  /-- The state. -/
  state : State
  /-- The commands. -/
  cmds : List Cmd := []
  /-- What is handled next. -/
  send : List Msg := []

/-- The step of the canvas in the whole state. -/
def Turn.canvas (s : State) (r : Step Canvas.Part) : Turn := ⟨{ s with canvas := r.part }, r.cmds, r.send⟩
/-- The step of the overlay in the whole state. -/
def Turn.overlay (s : State) (r : Step Overlay.Part) : Turn := ⟨{ s with overlay := r.part }, r.cmds, r.send⟩
/-- The step of the marks in the whole state. -/
def Turn.edit (s : State) (r : Step Edit.Part) : Turn := ⟨{ s with edit := r.part }, r.cmds, r.send⟩
/-- The step of the chrome in the whole state. -/
def Turn.chrome (s : State) (r : Step Chrome.Part) : Turn := ⟨{ s with chrome := r.part }, r.cmds, r.send⟩
/-- The step of the side bar in the whole state. -/
def Turn.side (s : State) (r : Step Side.Part) : Turn := ⟨{ s with side := r.part }, r.cmds, r.send⟩
/-- The step of the files in the whole state. -/
def Turn.files (s : State) (r : Step Files.Part) : Turn := ⟨{ s with files := r.part }, r.cmds, r.send⟩
/-- The step of the requests in the whole state. -/
def Turn.work (s : State) (r : Step Work.Part) : Turn := ⟨{ s with work := r.part }, r.cmds, r.send⟩

/-- **Whom an answer goes to.** -/
def answer (w : Want) (a : Answer) (s : State) : Turn :=
  match w with
  | .page _ | .tile .. => .canvas s (Canvas.answer w a s)
  | .thumbnail _ | .outline _ | .attachmentSize .. => .side s (Side.answer w a s)
  | .text .. | .links .. => .overlay s (Overlay.answer w a s)
  | .fonts .. => .chrome s (Chrome.answer w a s)
  | .facts _ | .attachment .. | .save _ => .files s (Files.answer w a s)
  | .preview .. => .edit s (Edit.answer w a s)

/-- **News**: every area sees the state after the areas before it. The requests come first, so that no
area finds one under way that is void. -/
def notice (n : Notice) (s : State) : Turn :=
  let s := if n.voids then { s with gen := s.gen + 1 } else s
  let steps : List (State → Turn) := [
    fun s => .work s (Work.notice n s), fun s => .files s (Files.notice n s),
    fun s => .side s (Side.notice n s), fun s => .edit s (Edit.notice n s),
    fun s => .overlay s (Overlay.notice n s), fun s => .chrome s (Chrome.notice n s),
    fun s => .canvas s (Canvas.notice n s)]
  steps.foldl (init := { state := s }) fun t step =>
    let u := step t.state
    { state := u.state, cmds := t.cmds ++ u.cmds, send := t.send ++ u.send }

/-- **A key**: the first area that takes it. While a save runs the marks and the overlay are not
asked. -/
def key (k : LeanGtk.KeyEvent) (act : Option LeanGtk.UserActivation) (s : State) : Turn :=
  let free := s.files.busy.isNone
  -- Before the fields too: they leave Control with a sign to the commands, but no key that they do not know.
  let sign := meant s.opts.windows k
  let takers : List (Unit → Option Turn) := [
    fun _ => (Files.key k act s).map (.files s),
    fun _ => (Chrome.first sign act s).map (.chrome s),
    fun _ => if free then (Edit.key sign act s).map (.edit s) else none,
    fun _ => if free then (Overlay.key sign act s).map (.overlay s) else none,
    fun _ => (Side.key sign act s).map (.side s),
    fun _ => (Canvas.key sign act s).map (.canvas s),
    fun _ => (Chrome.key sign act s).map (.chrome s),
    fun _ => if k.logical == .escape then some { state := s, send := [.escape] } else none]
  if k.down then (takers.findSome? (· ())).getD { state := s } else { state := s }

/-- The transients that are open anywhere. -/
def State.opened (s : State) : List Toolbar.Transient :=
  Edit.opened s.edit ++ Chrome.opened s.chrome ++ Overlay.opened s.overlay

/-- The message that closes a transient: to the area it belongs to. -/
def dismiss (t : Toolbar.Transient) : Msg :=
  match t with
  | .note | .picker | .hlPop | .edPop => .edit (.dismiss t)
  | .goto => .chrome (.dismiss t)
  | .find => .overlay (.dismiss t)

/-- What takes the place of a message while a save runs; `none`: it is handled. -/
def held (m : Msg) (s : State) : Option (List Msg) :=
  match s.files.busy, m.whileBusy with
  | none, _ | some _, .handle => none
  | some what, .refuse =>
    if s.files.leaves && m matches .command .quit _ then none else some [.chrome (.status (busyText what))]
  | some _, .ignore => some []

/-- What the answer to an effect becomes. -/
def replied : Reply → Msg
  | .work answers => .work (.answers answers)
  | .news why rs => .work (.news why rs)
  | .stopped why => .work (.stopped why)
  | .file r => .files (.done r)
  | .chooser r => .files (.chooserDone r)
  | .link address r => .overlay (.linkDone address r)
  | .log entries => .chrome (.files entries)
  | .notBuilt what row => .chrome (.status (notBuiltText what row))
  | .failed text => .chrome (.status text)

/-- **The user did something**: it may open a panel of the system for a while (`State.action`). `down`: a press, which says
that no panel hangs on the window (`Files.noPanel`). Only where the system has panels. -/
def Turn.acted (act : LeanGtk.UserActivation) (down : Bool) (t : Turn) : Turn :=
  if !t.state.opts.systemFiles || t.state.action.any (act.serial ≤ ·.serial) then t
  else { state := { t.state with action := some act }
         cmds := t.cmds ++ [.after actionTime (.actionOver act.serial)]
         send := (if down && t.state.files.panel then [.files .noPanel] else []) ++ t.send }

/-- **One message.** -/
def handle (m : Msg) (s : State) : Turn :=
  match m with
  | .canvas m => .canvas s (Canvas.update m s)
  | .overlay m => .overlay s (Overlay.update m s)
  | .edit m => .edit s (Edit.update m s)
  | .chrome m => .chrome s (Chrome.update m s)
  | .side m => .side s (Side.update m s)
  | .files m => .files s (Files.update m s)
  | .work m => .work s (Work.update m s)
  | .gesture e act => match e.raw with
    | .key k => (key k (some act) s).acted act k.down
    | .pointer p => Turn.acted act (p.action matches .down _) <|
      let there : Pointer := { action := p.action, position := p.position, modifiers := p.modifiers
                               onCanvas := s.onCanvas p.position, clicks := max 1 s.clicks.count }
      let tell (p : Pointer) : Msg := if s.overlay.asked.isSome then .pointer p (some act) else .chrome (.press p (some act))
      -- A question about files or the chooser gets the taps on its own nodes; nothing else gets a press.
      let tell (p : Pointer) : List Msg := if s.files.modal then [] else [tell p]
      match p.action with
      | .down button =>
        let clicks := s.clicks.next button p.position
        { state := { s with clicks, chrome := s.chrome.grab p.action }, cmds := [.after clickGap (.pauseOver clicks.serial)]
          send := tell { there with clicks := clicks.count } }
      | .up _ => { state := { s with chrome := s.chrome.grab p.action }, send := tell there ++ [.canvas .released] }
      | _ => { state := s, send := tell there }
    | _ => { state := s }
  | .held k => if k.repeat then key k none s else { state := s }
  | .key k act => key k act s
  | .pointer p act => match held m s with
    | some instead => { state := s, send := instead }
    | none => (((Edit.pointer p act s).map (Turn.edit s)).orElse fun _ =>
        (Overlay.pointer p act s).map (.overlay s)).getD { state := s }
  | .dragged p => { state := s, send :=
      [.pointer { action := .move, position := s.onWindow p, onCanvas := p, clicks := max 1 s.clicks.count }] }
  | .pauseOver n =>
    { state := if s.clicks.serial == n then { s with clicks.count := 0 } else s }
  | .actionOver n => { state := if s.action.any (·.serial == n) then { s with action := none } else s }
  | .window (.resized size) => { state := { s with size, window := s.opts.pixels size } }
  | .window .closeRequested => { state := s, send := [.command .quit] }
  | .window _ => { state := s }
  | .scaled scale =>
    if scale == s.opts.scale then { state := s }
    else
      let opts := { s.opts with scale }
      let s := { s with opts, window := opts.pixels s.size }
      { state := s, send := [.canvas (.rescaled s.room), .notice .scaled] }
  | .command c act =>
    -- Before the document goes, what is being typed becomes a mark: whoever asks about unsaved marks counts it.
    -- And what is saved has it.
    let first : List Msg :=
      if [.openFile, .close, .quit, .save, .saveAs, .exportXfdf].contains c then [.edit .storeOpen] else []
    let t : Turn := { state := s, send := (held m s).getD (if s.hears c then first ++ [route act c] else []) }
    -- A row of the system's menu bar brings its action here first.
    (act.map (t.acted · false)).getD t
  | .pressed place => { state := s, send := (Toolbar.onClick s.opened place.path).map dismiss }
  | .opening t => { state := s, send := (Toolbar.onOpen s.opened t).map dismiss }
  | .escape =>
    let closed := (Toolbar.onEscape s.opened).map dismiss
    { state := s, send := (held m s).getD
        ((if closed.isEmpty then [.chrome .escapeWindow] else closed) ++ [.notice .escaped]) }
  | .notice n => notice n s
  | .answer w a => answer w a s
  | .reply r => { state := s, send := [replied r] }

/-- Most messages that one message from outside can lead to in its turn. Only a circle of messages
between areas would reach it. -/
def mostSteps : Nat := 10000

/-- Handles the messages, each with what follows from it before the next. `cmds` are the commands so
far, the last first. If `mostSteps` is used up the rest is dropped and the user is told. -/
def run : Nat → List Msg → State → List Cmd → State × List Cmd
  | _, [], s, cmds => (s, cmds)
  | 0, _ :: _, s, cmds =>
    ({ s with chrome := Chrome.say s s.chrome "internal: the messages of a turn have no end" }, cmds)
  | n + 1, m :: rest, s, cmds =>
    let t := handle m s
    run n (t.send ++ rest) t.state (t.cmds.reverse ++ cmds)

/-- **The program's reaction to a message from outside.** -/
def update (m : Msg) (s : State) : State × List Cmd :=
  let (t, cmds) := run mostSteps ((held m s).getD [m]) s []
  let (t, cmds) := if t.room == t.canvas.view then (t, cmds)
    else run mostSteps [.canvas (.resized t.room)] t cmds
  let (t, cmds) :=
    if !t.opts.bars || t.gen == s.gen && t.canvas.page == s.canvas.page then (t, cmds)
    else run mostSteps [.chrome .turned, .side .turned] t cmds
  let (t, cmds) := if Overlay.lacks t then run mostSteps [.overlay .look] t cmds else (t, cmds)
  let (t, cmds) := if (Overlay.spare t).isEmpty then (t, cmds) else run mostSteps [.overlay .leave] t cmds
  ({ t with chrome := Chrome.forget t }.drawStills, cmds.reverse)

/-! ### What the types promise

An area's message changes no other part, and neither the options, the window nor the generation. The
rest of its effect is in `Turn.send`. -/

theorem handle_canvas (m : Canvas.Msg) (s : State) :
    (handle (.canvas m) s).state = { s with canvas := (Canvas.update m s).part } := rfl
theorem handle_overlay (m : Overlay.Msg) (s : State) :
    (handle (.overlay m) s).state = { s with overlay := (Overlay.update m s).part } := rfl
theorem handle_edit (m : Edit.Msg) (s : State) :
    (handle (.edit m) s).state = { s with edit := (Edit.update m s).part } := rfl
theorem handle_chrome (m : Chrome.Msg) (s : State) :
    (handle (.chrome m) s).state = { s with chrome := (Chrome.update m s).part } := rfl
theorem handle_side (m : Side.Msg) (s : State) :
    (handle (.side m) s).state = { s with side := (Side.update m s).part } := rfl
theorem handle_files (m : Files.Msg) (s : State) :
    (handle (.files m) s).state = { s with files := (Files.update m s).part } := rfl
theorem handle_work (m : Work.Msg) (s : State) :
    (handle (.work m) s).state = { s with work := (Work.update m s).part } := rfl

/-- **A late answer reaches no area**: when no request with one of these numbers is open, the areas are
sent nothing. -/
theorem late_answer_dropped (replies : List (Nat × Answer)) (s : State)
    (late : ∀ r ∈ replies, ∀ p ∈ s.work.pending, p.serial ≠ r.1) :
    (handle (.work (.answers replies)) s).send = [] := by
  have none_known : (replies.filterMap fun r =>
      (s.work.pending.find? (·.serial == r.1)).map fun p => Msg.answer p.want r.2) = [] := by
    rw [List.filterMap_eq_nil_iff]
    intro r hr
    have : s.work.pending.find? (·.serial == r.1) = none :=
      List.find?_eq_none.mpr fun p hp => by simpa using late r hr p hp
    simp [this]
  simp only [handle, Turn.work, Work.update, Work.deliver, Work.watch]
  split <;> simp [none_known]

/-! ### The program -/

/-- The number of the document that `State.initial` waits for. -/
def firstDocument : Nat := 1

/-- **The state when the window opens**: `Main.start` has read the file and has asked the worker for the
facts, so that nobody waits for the window. -/
def State.initial (opts : Options) (first : Files.Opening) : State :=
  let size : LeanGtk.Size := ⟨.ofPx opts.size.1, .ofPx opts.size.2⟩
  let window := opts.pixels size
  let s : State := {
    opts, size, window
    canvas := { view := window, mode := opts.mode.1, spread := opts.mode.2 }
    files := { serial := firstDocument, opening := some first }
    chrome := { warning := opts.emulated }
    work := { next := outlineSerial + 1
              pending := [{ serial := factsSerial, want := .facts firstDocument, prio := 0 },
                -- The session sends it when the facts are there (`Session.withOutline`). The document will have generation 1.
                { serial := outlineSerial, want := .outline 1, prio := 0 }] } }
  { s with canvas := { s.canvas with view := s.room } }

/-- **The state without a document**, with `text` in the status line. -/
def State.empty (opts : Options) (text : String) : State :=
  let s := State.initial opts { grant := ⟨"", .cli⟩, bytes := .empty }
  let s := { s with files := {}, work := { next := outlineSerial + 1 } }
  { s with chrome := Chrome.say s s.chrome text }

/-- What happens at the start: the worker is asked already; or the user is asked for a file, as in the Tk viewer;
or the window says why the file that was named is not there. -/
def begin (opts : Options) : Files.First → State × List Cmd
  | .file first =>
    let s := State.initial opts first
    let r := Work.watch s { part := s.work, cmds := Work.await s factsSerial ++ Work.await s outlineSerial }
    ({ s with work := r.part }.drawStills, r.cmds)
  | .none =>
    let s := State.empty opts ""
    -- A panel of the system needs an action of the user, and there was none: the window says how to open a file.
    if opts.systemFiles then ((State.empty opts (Files.noFileText s)).drawStills, []) else update (.files .openDocument) (.empty opts (Files.noFileText s))
  | .failed why =>
    let s := State.empty opts why
    ({ s with files.failed := true }.drawStills, [])

/-- **The program**: the state at the start, `update`, the window, and what it listens to. -/
def program (opts : Options) (first : Files.First) : LeanGtk.Program State Msg Fx Reply where
  init := begin opts first
  update := update
  scene s := { LeanGtk.Window (Chrome.title s) s.view with
    options := { initial := some ⟨.ofPx s.opts.size.1, .ofPx s.opts.size.2⟩, minimum := some ⟨200, 200⟩
                 fullScreen := s.chrome.fullScreen } }
  subscriptions s := [.activated .gesture, .rawKeys .held, .windowEvents .window, .scale .scaled] ++
    Canvas.subscriptions s ++ Overlay.subscriptions s ++ Edit.subscriptions s ++
    Chrome.subscriptions s ++ Side.subscriptions s ++ Files.subscriptions s ++ Work.subscriptions s
  onEffect _ r := some (.reply r)

end LeanPdf.Shell.Gui
