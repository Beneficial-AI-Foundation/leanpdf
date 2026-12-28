import LeanPdf.Shell.Gui.Main
import LeanPdf.Shell.Gui.Test.Disk
import LeanPdf.Shell.Run
import LeanGtk.Backend.Headless

/-!
# Driving the lean-gtk viewer without a display (task 30.15)

Phase 30, Decision D30. **Test-only, never shipped**: nothing that `viewer-gtk` imports may import a module
of `Gui/Test/` (`SRC/LEAN/TOOLS/capscan.lean`, `moduleFaults`).

A `Drive` is one run of the viewer: the pure program of `Gui/Update.lean`, unchanged, on lean-gtk's
headless backend for applications (`LeanGtk.Headless.Multi`). It runs the same `Windows` runtime as the X11
host, so the layout, the painting and the strip of a window in full screen are the ones of the viewer. What the host does for the
program is done here:

* **effects** go to the same code as in the viewer (`Session.effect`, `Gui/Exec/`), run by our own
  interpreter (`Run.Ctx`) under the monitor. So a session can use the real, confined worker (`live`); the
  interpreter has no display, and an attempt to use one is an error;
* or the **worker's answers are written by the case** (`scripted`): then a request can also stay without an
  answer, or fail;
* **time** is a number that `elapse` moves on, from one timer of the program to the next. Only while a real
  worker has something to answer does the driver really wait.

Input is what a user does: moves, presses, the wheel, keys (`click`, `key`, `wheel`, `write`). Each goes
through the hit test and the routing of the toolkit. What is looked at is the state (`state`), what the
window says (`shown`) and its pixels (`pixel`, `picture`).

A check that fails is noted and the case goes on (`check`); `need` ends it. `finish` ends a run: it also
fails if the monitor refused anything or the toolkit reported an error.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf.Shell LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanGtk (HitTarget)

/-- The toolkit's side of a run. -/
abbrev Machine := LeanGtk.Headless.Multi.Round State Msg Fx Reply .default

/-- The viewer's window with the name that the toolkit gave it; `none` once it is closed. -/
def Machine.window (m : Machine) :
    Option (LeanGtk.WindowRoster.Owner × LeanGtk.Windows.WindowState Msg .default) :=
  m.machine.state.windows.toList.head?

/-- What every case gets. -/
structure Env where
  /-- The toolkit's fonts. -/
  fonts : LeanGtk.LayoutFonts .default
  /-- The folder of this case, for the files it writes. -/
  dir : System.FilePath
  /-- The folder with the pinned papers, if there is one. -/
  corpus : Option System.FilePath
  /-- What went wrong so far. -/
  faults : IO.Ref (Array String)
  /-- Pictures written so far. -/
  pictures : IO.Ref Nat
  /-- Write a picture of the window at the end of every run (`--pictures`). -/
  keep : Bool := false

/-- A case, or a part of one. -/
abbrev Test := ReaderT Env IO

/-- Notes something that is wrong. -/
def fault (what : String) : Test Unit := do (← read).faults.modify (·.push what)

/-- **Checks something**; the case goes on. -/
def check (what : String) (ok : Bool) : Test Unit := unless ok do fault what

/-- Checks that two values are the same, and says both if they are not. -/
def same {α : Type} [BEq α] [ToString α] (what : String) (got want : α) : Test Unit :=
  unless got == want do fault s!"{what}: {got}, expected {want}"

/-- Ends the case. -/
def stop {α : Type} (what : String) : Test α := throw (IO.userError what)

/-- What must be there for the case to go on. -/
def need {α : Type} (what : String) : Option α → Test α
  | some a => return a
  | none => stop s!"missing: {what}"

/-- The value of a result of the toolkit. -/
def given {α : Type} (what : String) : LeanGtk.Result α → Test α
  | .ok a => return a
  | .error e => stop s!"{what}: {e}"

/-- **One run of the viewer.** -/
structure Drive where
  /-- The program. -/
  program : LeanGtk.Program State Msg Fx Reply
  /-- The toolkit's side: state, layout, picture. -/
  machine : IO.Ref Machine
  /-- The interpreter, with the monitor. -/
  ctx : Run.Ctx
  /-- Carries out an effect. -/
  carry : LeanGtk.EffectId → Fx → IO (LeanGtk.Backend.Jobs.Answer Reply)
  /-- Whether the window's wait was ended since the last call (`Run.Backend.ring`). Only then is `arrived` asked, as
  in lean-gtk's loops, so that an answer without a ring stays where it is. -/
  rung : IO Bool
  /-- One late answer that is there. -/
  arrived : IO (Option (LeanGtk.EffectId × Option Reply))
  /-- Effects that were left for later, with their windows. -/
  parked : IO.Ref (List (LeanGtk.EffectId × LeanGtk.WindowRoster.Owner))
  /-- Answers of the case in place of what `carry` would do: for an effect that is not built yet, or that
  must fail. -/
  instead : IO.Ref (Fx → Option Reply)
  /-- Files that are made up (`Test/Disk.lean`); `none`: the program's own answers. -/
  disk : IO.Ref (Option Disk)
  /-- Whether a real worker has something to answer. -/
  waiting : IO Bool
  /-- Ends the worker. -/
  shut : IO Unit
  /-- Effects that wait to be carried out. -/
  todo : IO.Ref (Array (LeanGtk.WindowRoster.Owner × LeanGtk.EffectId × Fx))
  /-- What was put on the clipboard, the last at the end. -/
  copied : IO.Ref (Array String)
  /-- The exit code, once the program has ended. -/
  ended : IO.Ref (Option UInt32)
  /-- The frames painted so far. -/
  frames : IO.Ref Nat
  /-- How many operations the monitor is to refuse in this case (`Drive.refusing`). -/
  refuses : IO.Ref Nat

namespace Drive

/-! ### The loop -/

/-- **Checks that no two siblings in the window have the same key**: lean-gtk would drop the keys of them all and go
by their places, so a node could get the focus or the caret of another one. It looks at the tree that lean-gtk has
kept, which costs far less than to make the view once more. -/
def keys (m : Machine) : Test Unit := do
  let some tree := m.window.bind (·.2.tree) | return
  for e in LeanGtk.Keyed.diagnostics tree do
    let what := s!"two siblings have the key {e.key.toText}"
    unless (← (← read).faults.get).contains what do fault what

/-- Takes over what a round of the toolkit gave. -/
def accept (d : Drive) (m : Machine) : Test Unit := do
  d.machine.set m
  keys m
  for step in m.steps do
    let out := step.output
    for e in out.failures do fault s!"the toolkit reports: {e}"
    for e in out.refusals do fault s!"the toolkit refused a command: {e}"
    unless out.tasks.isEmpty do fault "a task was started: this driver has no tasks"
    d.frames.modify (· + out.frames.size)
    d.todo.modify (· ++ out.effects.toArray)
    for (_, r) in out.records do
      if let .clipboardWrite _ text := r.command then d.copied.modify (·.push text)
    if let some code := out.exit then d.ended.set (some code)

/-- Gives the toolkit one input. A text field that asks for the text of the clipboard then gets it, as from the window
system. -/
def send (d : Drive) (input : LeanGtk.Windows.Input Msg Reply) : Test Unit := do
  if (← d.ended.get).isSome then return
  let m ← given "a round of the toolkit" (LeanGtk.Headless.Multi.send d.program (← d.machine.get) input)
  d.accept m
  for paste in m.pastes do
    d.accept (← given "a paste" (LeanGtk.Headless.Multi.send d.program (← d.machine.get) paste))

/-- **Another program puts a text on the clipboard.** -/
def lends (d : Drive) (text : String) : IO Unit := d.machine.modify ({ · with clipboard := some text })

/-- Carries out all effects that wait, and those that follow from them. -/
def settle (d : Drive) : Test Unit := do
  for _ in [:1000] do
    let todo ← d.todo.swap #[]
    if todo.isEmpty then
      if !(← d.rung) then return
      for _ in [:1000] do
        let some (id, reply) ← d.arrived | break
        match (← d.parked.get).lookup id with
        | none => fault "a late answer for an effect that does not wait"
        | some owner =>
          d.parked.modify (·.filter (·.1 != id))
          d.send (match reply with | some r => .effectDone owner id r | none => .acknowledge owner id)
    for (owner, id, fx) in todo do
      let own := (← d.instead.get) fx
      let answer ← if own.isSome then pure (.now own) else match (← d.disk.get).bind (·.answer fx) with
        | some (r, disk) => d.disk.set (some disk); pure (.now r)
        | none => d.carry id fx
      match answer with
      | .now (some reply) => d.send (.effectDone owner id reply)
      | .now none => d.send (.acknowledge owner id)
      | .later => d.parked.modify ((id, owner) :: ·)
  fault "effects without an end"

/-- The time of the toolkit's clock, ns. -/
def now (d : Drive) : IO Nat := return (← d.machine.get).machine.state.global.clock.now

/-- When the toolkit wants to be woken. -/
def wakeAt (d : Drive) : IO (Option Nat) := return (← d.machine.get).steps.back?.bind (·.output.plan.wakeAt)

/-- **Lets time pass**, milliseconds: every timer fires at its time. -/
def elapse (d : Drive) (ms : Nat) : Test Unit := do
  let stop := (← d.now) + ms * 1000000
  for _ in [:100000] do
    d.settle
    let now ← d.now
    if stop ≤ now || (← d.ended.get).isSome then return
    let next := max (now + 1) (((← d.wakeAt).map (min stop)).getD stop)
    -- A real worker works while the clock is looked at.
    if ← d.waiting then IO.sleep 1
    d.send (.clock next)
  fault "time does not pass"

/-- The viewer's state. -/
def state (d : Drive) : IO State := return (← d.machine.get).machine.state.model

/-- **Waits until `ok` holds**, at most `seconds` of real time (or of the clock, without a real worker). -/
def until' (d : Drive) (what : String) (ok : State → Bool) (seconds : Nat := 30) : Test Unit := do
  let start ← IO.monoMsNow
  -- The clock runs faster than real time, so only the time without a request at the worker counts.
  let mut idle := 0
  for _ in [:1000000] do
    d.settle
    if ok (← d.state) then return
    let real := (← IO.monoMsNow) - start
    let waits ← d.waiting
    if seconds * 1000 < (if waits then real else idle) || (← d.ended.get).isSome then stop s!"did not happen in {seconds} s: {what}"
    d.elapse 5
    unless waits do idle := idle + 5
  stop s!"did not happen: {what}"

/-- Whether nothing more is to come: no request, no operation on a file, no step of a scroll, no tile. -/
def quiet (s : State) : Bool :=
  s.work.pending.isEmpty && !s.canvas.pacing && s.canvas.arrived.isEmpty && s.files.opening.isNone && !s.files.waits &&
    s.overlay.handing == 0

/-- Waits until everything asked for is there, and the frame that shows it is painted. -/
def calm (d : Drive) (seconds : Nat := 60) : Test Unit := do
  d.until' "the window is complete" quiet seconds
  d.elapse 40

/-! ### What the window shows -/

/-- The nodes that are on the screen, the topmost first. -/
def nodes (d : Drive) : IO (List (HitTarget Msg .default)) := do
  return (((← d.machine.get).window.bind (·.2.host.route.root)).map HitTarget.frontToBack).getD []

/-- **The texts that the window shows**, the topmost first. -/
def shown (d : Drive) : IO (List String) := do
  return (← d.nodes).filterMap fun t =>
    let p := t.node.source.props
    if t.node.id.kind == .custom Chrome.Still.node && !p.label.startsWith "i" then some p.text
    else if t.node.id.kind == .text || t.node.id.kind == .textField then some p.text
    else none

/-- Whether the window shows a text that contains `part`. -/
def says (d : Drive) (part : String) : IO Bool := return (← d.shown).any fun t => (t.splitOn part).length > 1

/-- Checks that the window shows a text that contains `part`. -/
def reads (d : Drive) (part : String) : Test Unit := do
  unless ← d.says part do fault s!"the window does not say \"{part}\""

/-- The status line, whole: what does not fit is cut off in the window. -/
def status (d : Drive) : IO String := return Chrome.statusText (← d.state)

/-- The title of the window. -/
def title (d : Drive) : IO String := return ((← d.machine.get).window.map (·.2.title)).getD ""

/-- The window's picture. -/
def picture (d : Drive) : Test LeanGtk.Surface := do
  return (← need "the picture of the window" ((← d.machine.get).window.bind (·.2.front))).surface

/-- The colour of a pixel of the window: red, green, blue. -/
def pixel (d : Drive) (x y : Int) : Test (Nat × Nat × Nat) := do
  let c := (← d.picture).get x y
  return (c.r.toNat, c.g.toNat, c.b.toNat)

/-- How many of the pixels in a box (device pixels) have a colour for which `is` holds. -/
def count (d : Drive) (b : Chrome.Box) (is : Nat × Nat × Nat → Bool) : Test Nat := do
  let p ← d.picture
  let mut n := 0
  for y in [b.y.toNat : (b.y + b.h).toNat] do
    for x in [b.x.toNat : (b.x + b.w).toNat] do
      let c := p.get x y
      if is (c.r.toNat, c.g.toNat, c.b.toNat) then n := n + 1
  return n

/-- Where the canvas is in the window, device pixels. -/
def canvas (d : Drive) : IO Chrome.Box := do
  let s ← d.state
  return ⟨(s.window.1 : Int) - s.canvas.view.1, (Chrome.taken s).1, s.canvas.port.1, s.canvas.port.2⟩

/-- Writes the window's picture into the folder of the case. -/
def snap (d : Drive) (name : String) : Test Unit := do
  let png ← given "the picture" (LeanGtk.Png.encode (← d.picture))
  let env ← read
  IO.FS.writeBinFile (env.dir / s!"{← env.pictures.modifyGet fun n => (n, n + 1)}-{name}.png") png

/-! ### What the user does -/

/-- A frame passes after each thing that the user does. -/
def native (d : Drive) (e : LeanGtk.RawEvent) (ms : Nat := 17) : Test Unit := do
  if let some (owner, _) := (← d.machine.get).window then d.send (.native owner e)
  d.elapse ms

/-- The number of views in a part of the window. -/
def viewsIn (n : LeanGtk.Node Msg) : Nat :=
  n.children.attach.foldl (fun k c => k + viewsIn c.val) 1
termination_by sizeOf n
decreasing_by
  have h := Array.sizeOf_lt_of_mem c.property
  cases n
  simp at h ⊢
  omega

/-- A point in logical pixels of the window. -/
def at' (x y : Int) : LeanGtk.Point := ⟨.ofPx x, .ofPx y⟩

/-- Moves the pointer. -/
def move (d : Drive) (x y : Int) : Test Unit := do
  let inside := ((← d.machine.get).window.map (·.2.host.route.stream.inside)).getD false
  d.native (.pointer { action := if inside then .move else .enter, position := at' x y })

/-- Presses a button of the pointer where it is. -/
def down (d : Drive) (x y : Int) (button : UInt8 := 1) (mods : LeanGtk.Modifiers := {}) : Test Unit :=
  d.native (.pointer { action := .down button, position := at' x y, modifiers := mods })

/-- Releases it. -/
def up (d : Drive) (x y : Int) (button : UInt8 := 1) (mods : LeanGtk.Modifiers := {}) : Test Unit :=
  d.native (.pointer { action := .up button, position := at' x y, modifiers := mods })

/-- **A click** at a point of the window. -/
def click (d : Drive) (x y : Int) (button : UInt8 := 1) : Test Unit := do
  d.move x y; d.down x y button; d.up x y button

/-- A click in the middle of a box of the window's content (`Chrome.Box`). -/
def clickBox (d : Drive) (b : Chrome.Box) (button : UInt8 := 1) : Test Unit := do
  d.click (b.x + b.w / 2) (b.y + b.h / 2 + Chrome.strip (← d.state)) button

/-- A drag with the primary button, in `steps` moves. -/
def drag (d : Drive) (x y x' y' : Int) (steps : Nat := 8) : Test Unit := do
  d.move x y
  d.down x y
  for i in [1 : steps + 1] do d.move (x + (x' - x) * i / steps) (y + (y' - y) * i / steps)
  d.up x' y'

/-- Moves the wheel by notches at a point: positive down (`dy`) and to the right (`dx`). -/
def wheel (d : Drive) (x y : Int) (dy : Int) (dx : Int := 0) (mods : LeanGtk.Modifiers := {}) (ms : Nat := 17) :
    Test Unit := do
  d.move x y
  for _ in [:max dy.natAbs dx.natAbs] do
    d.native (.scroll { position := at' x y, delta := at' (48 * dx.sign) (48 * dy.sign), modifiers := mods }) ms

/-- One transition of a key. The physical code only has to tell the keys apart. -/
def keyEvent (d : Drive) (k : LeanGtk.LogicalKey) (isDown : Bool) (mods : LeanGtk.Modifiers := {})
    («repeat» : Bool := false) : Test Unit :=
  let physical : UInt32 := match k with
    | .character c => 256 + c.toLower.toNat.toUInt32
    | .control => 37 | .shift => 50 | .alt => 64
    | _ => 1
  d.native (.key { physical, logical := k, down := isDown, modifiers := mods, «repeat» })

/-- **A key**, pressed and released, with the modifier keys pressed before and released after it: the viewer
remembers from these whether Control is held. -/
def key (d : Drive) (k : LeanGtk.LogicalKey) (mods : LeanGtk.Modifiers := {}) : Test Unit := do
  let held : List LeanGtk.LogicalKey := (if mods.control then [.control] else []) ++
    (if mods.shift then [.shift] else []) ++ (if mods.alt then [.alt] else [])
  for m in held do d.keyEvent m true
  d.keyEvent k true mods; d.keyEvent k false mods
  for m in held do d.keyEvent m false mods

/-- A key of the command table with Control. -/
def ctrl (d : Drive) (c : Char) : Test Unit := d.key (.character c) { control := true }

/-- Writes a text: keys with their characters, as a keyboard sends them. -/
def write (d : Drive) (text : String) : Test Unit := do
  for c in text.toList do
    d.keyEvent (.character c) true
    d.native (.text (.commit (String.singleton c)))
    d.keyEvent (.character c) false

/-- **Drops files on the window** at a point: as after the drag of another program, the toolkit looks for the node
there that takes files, and gives it the names. `false`: nothing there takes files. -/
def dropAt (d : Drive) (paths : List String) (x y : Int) : Test Bool := do
  let m ← d.machine.get
  let some (owner, _) := m.window | return false
  let some targets := m.machine.fileTargets owner | return false
  let some target := LeanGtk.FileDrop.targetAt targets.tree targets.accepts (at' x y) | return false
  let uris := String.join (paths.map fun p => s!"file://{p.replace " " "%20"}\r\n")
  let payload ← given "the dropped files" (LeanGtk.FileDrop.decode .default uris.toUTF8)
  let some queued := m.machine.fileDrop owner ⟨target, at' x y, payload⟩ | return false
  let mut machine := queued
  for _ in [:1000] do
    unless machine.busy do break
    let (next, output) := LeanGtk.Windows.resume d.program machine .ordinary
    machine := next
    d.accept { m with machine, steps := #[{ output, surfaces := #[] }] }
  d.elapse 40
  return true

/-- **Files are opened with the viewer in the Finder or the Dock**: as lean-gtk's loop for macOS tells it, one message for each
(`Mac.Service.Config.opened`). -/
def openOutside (d : Drive) (paths : List String) : Test Unit := do
  let (owner, _) ← need "the window" (← d.machine.get).window
  for p in paths do d.send (.service owner (.files (.openedOutside p)))

/-- Changes the size of the window, logical pixels. -/
def resize (d : Drive) (w h : Nat) : Test Unit := d.native (.window (.resized ⟨.ofPx w, .ofPx h⟩))

/-- **The screen of the window has another scale from now on**: the size in device pixels stays, as under X11. -/
def rescale (d : Drive) (factor : Rat) : Test Unit := do
  let scale ← need "a scale above 0" (LeanGtk.Scale.ofRat? factor)
  if let some (owner, _) := (← d.machine.get).window then d.send (.scale owner scale)
  d.elapse 17

/-! ### Controls -/

/-- The control with this name, if it is on the screen and can be reached: the middle of what is seen of
it. -/
def control? (d : Drive) (name : String) : IO (Option (Int × Int)) := do
  let some root := (← d.machine.get).window.bind (·.2.host.route.root) | return none
  return (HitTarget.frontToBack root).findSome? fun t => do
    guard (t.node.source.props.accessibilityLabel == some name)
    let r := t.node.frame ∩ t.node.clip.getD t.node.frame
    guard (!decide r.IsEmpty)
    let p : LeanGtk.Point := ⟨⟨(r.x0.units + r.x1.units) / 2⟩, ⟨(r.y0.units + r.y1.units) / 2⟩⟩
    guard ((LeanGtk.hitTest root p).map HitTarget.id == some t.id)
    return (p.x.toRat.floor, p.y.toRat.floor)

/-- **Clicks a control by its name**, as a screen reader would call it. One that is not there may be a question that comes
after an answer of the worker (the file to save is built and checked first), so that is waited for. -/
def press (d : Drive) (name : String) (button : UInt8 := 1) : Test Unit := do
  if (← d.control? name).isNone then d.calm
  let (x, y) ← need s!"the control \"{name}\"" (← d.control? name)
  d.click x y button

/-- The heading of a menu. -/
def heading (d : Drive) (index : Nat) : Test Chrome.Box := do
  let hs := Chrome.headings (← d.state)
  need s!"menu {index}" ((hs.find? (·.1 == index)).map (·.2.2))

/-- The row with this title in the open menu: its place, and whether it can be chosen. -/
def row? (d : Drive) (title : String) : IO (Option (Chrome.Box × Bool)) := do
  let s ← d.state
  let some p := s.chrome.popup | return none
  let rs := Chrome.rows s p
  let some m := Chrome.menuBox s p rs | return none
  return ((Chrome.rowBoxes m.w rs).find? fun (_, r, _) => r.title == title).map fun (_, r, b) =>
    (⟨m.x + b.x, m.y + b.y, b.w, b.h⟩, r.live)

/-- **Chooses a row of the open menu** with the pointer. -/
def choose (d : Drive) (title : String) : Test Unit := do
  let (b, _) ← need s!"the row \"{title}\"" (← d.row? title)
  d.clickBox b

/-- Chooses a command in menu `index` of the menu bar with the pointer. -/
def menu (d : Drive) (index : Nat) (title : String) : Test Unit := do
  d.clickBox (← d.heading index)
  d.choose title

/-! ### The end -/

/-- What the monitor refused, and the files it saw touched. -/
def monitor (d : Drive) : IO (Nat × List FileEntry) := do
  let live := (← d.ctx.state.get).live
  return (live.mon.refusals, live.log)

/-- How many events of a recorded run have this label (`Effect.Event.label`) or one that begins with it. -/
def events (d : Drive) (label : String) : IO Nat :=
  return (← d.ctx.state.get).trace.foldl (fun n l => if l.startsWith label then n + 1 else n) 0

/-- **While `act` runs the real monitor refuses every operation of the window**, as if this program had the other toolkit;
`n` of them come. The end of a chooser is carried out in a thread of its own (`Exec/Files.lean`, `inTurn`), and the case does
not see when: so this waits for the `n` refusals, at most 10 s, before the monitor allows the window's operations again. -/
def refusing (d : Drive) (n : Nat) (act : Test Unit) : Test Unit := do
  let set (t : Effect.Toolkit) : IO Unit := d.ctx.state.modify fun s =>
    { s with live := { s.live with cfg := { s.live.cfg with toolkit := t } } }
  let (before, _) ← d.monitor
  set .tk
  try
    act
    let start ← IO.monoMsNow
    while (← d.monitor).1 - before < n && (← IO.monoMsNow) - start < 10000 do IO.sleep 1
  finally set .leanGtk
  same "refused now" ((← d.monitor).1 - before) n
  d.refuses.modify (· + n)

/-- **Ends the run**: the worker stops, and the monitor must have refused nothing (`gui.policy.zero`), or
exactly what the case has forced. -/
def finish (d : Drive) : Test Unit := do
  if (← read).keep && (← d.ended.get).isNone then d.snap "end"
  d.shut
  let (refusals, _) ← d.monitor
  let expected ← d.refuses.get
  unless refusals == expected do fault s!"the monitor refused {refusals} operations, expected {expected}"

end Drive

/-! ## Starting a run -/

/-- Puts a program on the headless backend, with the configuration of the X11 host. -/
private def launch (opts : Options) (first : Files.First) (ctx : Run.Ctx)
    (carry : LeanGtk.EffectId → Fx → IO (LeanGtk.Backend.Jobs.Answer Reply)) (rung : IO Bool)
    (arrived : IO (Option (LeanGtk.EffectId × Option Reply))) (waiting : IO Bool) (shut : IO Unit) : Test Drive := do
  let fonts := (← read).fonts
  let p := program { opts with fonts := some fonts } first
  let size : LeanGtk.Size := ⟨.ofPx opts.size.1, .ofPx opts.size.2⟩
  let (w, h) := opts.pixels size
  let m ← given "the first round of the toolkit" <| LeanGtk.Headless.Multi.start p {
    context := { fonts, scale := opts.scale, constraints := .tight size, clip := some (.ofOriginSize ⟨0, 0⟩ size) }
    target := { w, h, background := Canvas.background }
    applicationName := "LeanPDF" }
  let d : Drive := {
    program := p, machine := ← IO.mkRef m, ctx, carry, rung, arrived, parked := ← IO.mkRef [], waiting, shut, todo := ← IO.mkRef #[]
    instead := ← IO.mkRef fun _ => none, disk := ← IO.mkRef none, copied := ← IO.mkRef #[], ended := ← IO.mkRef none, frames := ← IO.mkRef 0, refuses := ← IO.mkRef 0 }
  d.accept m
  d.native (.window .mapped)
  d.native (.window (.focus true))
  return d

/-- **The viewer on a file, with the real worker**: `Gui.start` reads the file through the grant of the
command line and starts the worker, exactly as `viewer-gtk` does. `none`: it ended before it had a window,
with this code. `record`: every operation goes into the trace (`Drive.events`). -/
def live (file : System.FilePath) (opts : Options → Options := id) (backend : Run.Backend := .default) (record : Bool := false) :
    Test (Except UInt32 Drive) := do
  let args := [file.toString]
  let rung ← IO.mkRef false
  let ctx ← Run.Ctx.new { backend with ring := do backend.ring; rung.set true } { args, toolkit := .leanGtk } record
  match ← ctx.run (start args {}) with
  | .error code => return .error code
  | .ok r =>
    let s := r.session
    let waiting : IO Bool := do
      for q in ← s.requests.get do if !(← IO.hasFinished q.reply) then return true
      ctx.run s.desk.waiting
    .ok <$> launch (opts r.opts) r.first ctx (fun id fx => ctx.run ((Host.Req.defer id fx : Host.Req Msg Fx).perform s.handlers))
      (rung.swap false) (ctx.run s.arrived) waiting
      (ctx.run s.shutdown)

/-- **Runs a case on a file with the real worker**, from the open document to the end. -/
def onFile (file : System.FilePath) (act : Drive → Test Unit) (opts : Options → Options := id)
    (backend : Run.Backend := .default) (record : Bool := false) : Test Unit := do
  match ← live file opts backend record with
  | .error code => fault s!"{file} was not opened, exit code {code}"
  | .ok d =>
    try
      d.calm
      act d
    catch e =>
      fault (toString e)
      try d.snap "failed" catch _ => pure ()
    d.finish

/-! ## Scripted answers -/

/-- A worker whose answers the case writes. -/
structure Script where
  /-- Answers a request; `none`: not yet. The case may change it. -/
  answer : IO.Ref (Worker.Protocol.Request → Option Answer)
  /-- The requests without an answer: number, request, how urgent. -/
  asked : IO.Ref (List (Nat × Worker.Protocol.Request × Nat))
  /-- All requests so far, the last at the end. -/
  all : IO.Ref (Array Worker.Protocol.Request)
  /-- How many were cancelled. -/
  cancelled : IO.Ref Nat
  /-- The effect `WorkFx.watch` that waits. -/
  watch : IO.Ref (Option LeanGtk.EffectId)
  /-- Its rings are lost. -/
  deaf : IO.Ref Bool

/-- The answers that are there. With the facts of the first document its outline is asked for, as in `Session.withOutline`. -/
private def Script.collect (s : Script) : IO (List (Nat × Answer)) := do
  let answer ← s.answer.get
  let (done, rest) := (← s.asked.get).partition fun (_, r, _) => (answer r).isSome
  let done := done.filterMap fun (n, r, _) => (answer r).map (n, ·)
  s.asked.set rest
  if done.any fun (n, a) => n == factsSerial && a matches .response (.docFacts _) _ then
    s.all.modify (·.push .outline)
    match answer .outline with
    | some a => return (outlineSerial, a) :: done
    | none => s.asked.modify (· ++ [(outlineSerial, .outline, 0)])
  return done

/-- Carries out what the program wants from the worker. -/
private def Script.work (s : Script) : WorkFx → IO (Option Reply)
  | .ask serial _ req prio => do
    s.asked.modify (· ++ [(serial, req, prio)])
    s.all.modify (·.push req)
    return none
  | .cancel serial => do
    s.asked.modify (·.filter (·.1 != serial))
    s.cancelled.modify (· + 1)
    return none
  | .raise serial prio => do
    s.asked.modify (·.map fun (n, r, p) => if n == serial then (n, r, prio) else (n, r, p))
    return none
  | .collect => return some (.work (← s.collect))
  | .watch => do
    let done ← s.collect
    return if done.isEmpty then none else some (.news none done)
  | .setDoc .. => return none

/-- Whether an answer can be collected. -/
private def Script.ready (s : Script) : IO Bool := do
  let answer ← s.answer.get
  return (← s.asked.get).any fun (_, r, _) => (answer r).isSome

/-- **Runs a case with scripted answers**: no worker, and no real file: the disk is made up (`Drive.onDisk` gives it more).
Its paths begin with `/`, so the rules are not those of Windows, on every system. -/
def scripted (answer : Worker.Protocol.Request → Option Answer) (act : Drive → Script → Test Unit)
    (opts : Options := {}) (path : String := "/tmp/a.pdf") (windows : Bool := false)
    (first : Files.First := .file { grant := ⟨path, .cli⟩, bytes := .empty }) : Test Unit := do
  let opts := { opts with windows }
  let s : Script := {
    answer := ← IO.mkRef answer, asked := ← IO.mkRef (if first matches .file _ then [(factsSerial, .docFacts, 0)] else [])
    all := ← IO.mkRef #[.docFacts]
    cancelled := ← IO.mkRef 0, watch := ← IO.mkRef none, deaf := ← IO.mkRef false }
  let ctx ← Run.Ctx.new .default { args := [path], toolkit := .leanGtk }
  let desk ← ctx.run (do Exec.Desk.new {} (← App.mkRef 0) (← App.mkRef []))
  let carry (id : LeanGtk.EffectId) : Fx → IO (LeanGtk.Backend.Jobs.Answer Reply)
    | .work .watch => do
      let news ← s.work .watch
      if news.isSome then return .now news
      s.watch.set (some id)
      return .later
    | .work f => .now <$> s.work f
    | .file f => .now <$> ctx.run (Exec.file desk f)
    | .chooser f => .now <$> ctx.run (Exec.chooser desk f)
    | .link f => .now <$> ctx.run (Exec.link desk f)
    | .log f => .now <$> ctx.run (Exec.log f)
  -- The worker of a script rings as soon as it has an answer that nobody was told of.
  let rung : IO Bool := do return !(← s.deaf.get) && (← s.watch.get).isSome && (← s.ready)
  let arrived : IO (Option (LeanGtk.EffectId × Option Reply)) := do
    let some id ← s.watch.get | return none
    let some news ← s.work .watch | return none
    s.watch.set none
    return some (id, some news)
  let d ← launch opts first ctx carry rung arrived (ctx.run desk.waiting) (return ())
  let folder := Effect.parentOf path
  d.disk.set (some { files := [(path, .empty)], folders := ["/", folder], home := folder, windows := opts.windows })
  try
    d.elapse 40
    act d s
  catch e =>
    fault (toString e)
    try d.snap "failed" catch _ => pure ()
  d.finish

/-! ## Cases -/

/-- What a case needs. -/
inductive Needs where
  /-- Nothing: the worker's answers are written in the case (**H** in `viewer-gtk-differences.md`). -/
  | nothing
  /-- The worker (**W**). -/
  | worker
  /-- The worker and the pinned papers. -/
  | papers
  /-- The worker, and a file that is a pipe, which Windows does not have. -/
  | pipe
  deriving DecidableEq, Repr

/-- **A case**, named as in `SRC/DOC/viewer-gtk-differences.md`. A case with a part has it after a slash. -/
structure Case where
  /-- Its name. -/
  name : String
  /-- What it checks, in one line. -/
  what : String
  /-- What it needs. -/
  needs : Needs := .nothing
  /-- The case. -/
  run : Test Unit

end LeanPdf.Shell.Gui.Test
