import LeanPdf.Shell.Gui.Main
import LeanPdf.Shell.Run.Display
import LeanGtk.Tree.BundledFonts
import LeanGtk.View.Primitives
import LeanGtk.View.Modifiers

/-!
# How long the lean-gtk viewer takes for a frame (tasks 30.9, 30.10b)

Phase 30, Decision D30 (9); the method and the numbers are in `SRC/DOC/viewer-baseline.md`, "The
walking skeleton (30.9)". Test-only, never shipped:

    lake -R -Kgtk=true build viewer-gtk-times worker
    viewer-gtk-times [--scale=1|3/2|2|screen] [--route=late|timer|task] [--no-shm] [--blocks=N] [--bar]
        [--marks] [--ring=lost|flood] [--raw=OUT] [--trips=OUT] FILE.pdf

It runs the program of `viewer-gtk`, unchanged, with an interpreter whose display operations write down
when they began and ended. Someone else moves the wheel (`xdotool`). When the window is closed
(Control+Q) it prints:

* **a frame**: from the wake-up of the turn that drew it (the end of the last wait that blocked, or the
  end of the frame before if there was none since) until the last byte of its pixels, or of its request
  to copy the shared block, was taken by the socket. The server's own copy to the screen is not in the
  figure; the time until the server reports that copy (shared memory only) is printed beside it. The
  frames that follow input are split: those during which a render was asked for, on its way or
  delivered ("pages asked"), and the others ("pages there");
* **input to frame**: from the moment the program read the first wheel notch or key that the frame
  shows until the end of the frame. The viewer draws a scroll at most every 8 ms, so this contains
  waiting on purpose; it grows without bound if the program cannot keep up;
* **answers**: from the moment the worker's answer was complete until the program had it;
* **answer to picture**: from the same moment until the end of the first frame after the program had it, for pages that
  were in view when they were asked for (priority 0);
* **wake-ups**: how often the wait ended, per second;
* the operations that the monitor refused, and the blocks of shared memory.

`--scale` fixes the scale, 1 if it is not given, whatever the screen says, so that a figure does not depend on the
screen; with `screen` it is the screen's, as in `viewer-gtk`, which has no such option.
`--blocks=N` lets the interpreter refuse every block after the N-th.
`--raw` writes every display operation to a file, `--trips` appends a line for every render.
`--marks` puts 100 highlights and 30 notes on each of the first ten pages (`someMarks`).
`--ring=lost` rings never, so that every answer waits for the slow timer; `--ring=flood` rings some 10000 times a second
besides. Both are for `Route.late`.
`--bar` puts a line of text above the canvas, as a toolbar will: lean-gtk then has no fast path for the
scroll (`Graphics/Fast/PageShift.lean`) and draws the whole canvas for every frame.
-/

namespace GuiTests.FrameTimes

open LeanPdf.Shell LeanPdf.Shell.Run LeanPdf.Shell.Effect LeanPdf.Shell.App

/-- A display operation. -/
inductive Kind where
  | read | write | wait | reserve | fill | attach | ring
  deriving DecidableEq, Repr

/-- One finished operation. -/
structure Entry where
  /-- Which. -/
  kind : Kind
  /-- Its begin, ns. -/
  start : Nat
  /-- Its end, ns. -/
  stop : Nat
  /-- Bytes moved; of a wait: 1 if the server had sent something. -/
  size : Nat
  /-- A write from a batch of requests with pixels in it: the size of the batch, else 0. -/
  batch : Nat := 0
  /-- The write ended the batch. -/
  ended : Bool := false
  /-- A read brought a press of a button or of a key. -/
  input : Bool := false
  /-- A read brought the server's report on a shared block. -/
  copied : Bool := false

/-- The X11 event codes in what was read. Events have 32 bytes. The replies at the start are longer
and are not looked at: they come in reads of another size or of more than 4 KiB. -/
def codes (b : ByteArray) : List Nat :=
  if b.size % 32 != 0 || b.size > 4096 then []
  else (List.range (b.size / 32)).map fun i => ((b[i * 32]?).getD 0).toNat % 128

/-- The interpreter `base` with a record of every display operation. -/
def record (base : Backend) (log : IO.Ref (Array Entry)) (blocks : Option Nat) (rings : Option String) : IO Backend := do
  let made ← IO.mkRef 0
  let timed {α : Type} (act : IO α) (entry : Nat → Nat → α → Entry) : IO α := do
    let start ← IO.monoNanosNow
    let a ← act
    let stop ← IO.monoNanosNow
    log.modify (·.push (entry start stop a))
    return a
  return { base with
    displayRead := fun d n => timed (base.displayRead d n) fun start stop b =>
      let cs := codes (b.getD .empty)
      { kind := .read, start, stop, size := (b.map (·.size)).getD 0
        input := cs.any fun c => c == 2 || c == 4
        copied := cs.any fun c => 64 ≤ c && c < 128 }
    displayWrite := fun d b o => timed (base.displayWrite d b o) fun start stop size =>
      { kind := .write, start, stop, size, ended := o + size ≥ b.size
        batch := if b.size ≥ 65536 then b.size else 0 }
    displayWait := fun d w ns => timed (base.displayWait d w ns) fun start stop r =>
      { kind := .wait, start, stop, size := if r.readable then 1 else 0 }
    -- Without `Route.late` nothing rings, as before task 30.28.
    ring := if rings.isNone then timed base.ring fun start stop _ => { kind := .ring, start, stop, size := 0 } else pure ()
    displayReserve := fun n => do
      if (← made.modifyGet fun k => (k, k + 1)) ≥ blocks.getD (1 <<< 62) then
        throw (.userError "no block left (--blocks)")
      timed (base.displayReserve n) fun start stop _ =>
        { kind := .reserve, start, stop, size := n }
    displayFill := fun m o b => timed (base.displayFill m o b) fun start stop _ =>
      { kind := .fill, start, stop, size := b.size }
    displayAttach := fun d m b => timed (base.displayAttach d m b) fun start stop size =>
      { kind := .attach, start, stop, size } }

/-- A frame. -/
structure Frame where
  /-- The wake-up of its turn. -/
  start : Nat
  /-- When the last byte was handed over. -/
  stop : Nat
  /-- When its first input was read; 0: it has none. -/
  input : Nat
  /-- When the server reported its copy; 0: no shared memory. -/
  copied : Nat := 0
  /-- It went through the socket, not through shared memory. -/
  socket : Bool := false

/-- The frames of a record: a filled block of shared memory and the write after it, or a batch of
written requests of 64 KiB or more. lean-gtk sends at most 16 MiB in one batch, then waits for the
server and sends the rest; so a batch of 15 MiB or more is followed by one of the same frame. -/
def frames (log : Array Entry) : Array Frame := Id.run do
  let mut out : Array Frame := #[]
  let mut wake := (log[0]?.map (·.start)).getD 0
  let mut input := 0
  let mut later := 0         -- input read while a frame was on its way: the next frame shows it
  let mut filled := false
  let mut blocked := wake    -- the end of the last wait that blocked
  let mut writing := false   -- inside a batch with pixels: its waits are part of the frame
  for e in log do
    match e.kind with
    | .wait =>
      if e.stop - e.start ≥ 100000 then
        blocked := e.stop
        if !writing then wake := e.stop
    | .read =>
      if e.copied then
        if let some f := out.back? then
          if f.copied == 0 && !f.socket then out := out.pop.push { f with copied := e.start }
      if e.input then
        if writing then later := if later == 0 then e.start else later
        else if input == 0 then input := e.start
    | .fill =>
      if writing then        -- the large batch before was a whole frame after all
        writing := false
        wake := blocked
        input := later
        later := 0
      filled := true
    | .write | .attach =>
      if e.batch > 0 then writing := !e.ended || e.batch ≥ 15 <<< 20
      if e.batch > 0 && !writing || filled then
        out := out.push { start := wake, stop := e.stop, input, socket := !filled }
        input := later
        later := 0
        filled := false
        wake := e.stop
    | .reserve | .ring => pure ()
  return out

/-- Milliseconds with three digits. -/
def ms (ns : Nat) : String :=
  let us := (ns + 500) / 1000
  let rest := toString (us % 1000)
  s!"{us / 1000}.{"".pushn '0' (3 - rest.length)}{rest}"

/-- Number, median, 95th and 99th percentile (nearest rank) and maximum. -/
def summary (xs : Array Nat) : String :=
  let s := xs.qsort (· < ·)
  let rank (p : Nat) : Nat := (s[(s.size * p + 99) / 100 - 1]?).getD 0
  if s.isEmpty then "none"
  else s!"n {s.size}  median {ms (rank 50)}  p95 {ms (rank 95)}  p99 {ms (rank 99)}  max {ms (rank 100)} ms"

/-- When a request was sent, answered and delivered. -/
structure Trip where
  /-- The program's number. -/
  serial : Nat
  /-- Sent to the session. -/
  sent : Nat
  /-- How urgent it was then. -/
  prio : Nat
  /-- Answered by the worker; 0: not yet. -/
  done : Nat := 0
  /-- The program cancelled it. -/
  cancelled : Bool := false
  /-- Given to the program, or cancelled by it; 0: not yet. -/
  got : Nat := 0

/-- The handlers of `s` with a record of every render. -/
def watched (s : Gui.Session) (trips : IO.Ref (Array Trip)) :
    Gui.Host.Handlers Gui.Msg Gui.Fx Gui.Reply :=
  let mark (serial : Nat) (f : Trip → Trip) : App Unit :=
    App.modifyRef trips (·.map fun t => if t.serial == serial then f t else t)
  let got (r : List (Nat × Gui.Answer)) : App Unit := do
    let now ← App.monoNanosNow
    for (serial, _) in r do mark serial fun t => { t with got := now }
  { s.handlers with
    check := fun m => do
      let answer ← s.check m
      if let some (.work (.answers r)) := answer then got r
      return answer
    effect := fun e => do
      let replies ← s.effect e
      if let .work (.cancel serial) := e then
        let now ← App.monoNanosNow
        mark serial fun t => { t with got := now, cancelled := true }
      if let .work (.ask serial _ (.render ..) prio) := e then
        let now ← App.monoNanosNow
        App.modifyRef trips (·.push { serial, sent := now, prio })
        let requests ← App.getRef s.requests
        let marked ← requests.mapM fun r => do
          if r.serial != serial then return r
          -- The answer goes on by a promise, whose end rings as that of the session does.
          let p ← App.newPromise
          let _ ← App.asTask do
            let a ← App.wait r.reply
            let now ← App.monoNanosNow
            mark serial fun t => { t with done := now }
            App.resolve p a
          return { r with reply := p.resultD .cancelled }
        App.setRef s.requests marked
      if let some r := replies then got r.answers
      return replies
    arrived := do
      let late ← s.arrived
      if let some (_, some r) := late then got r.answers
      return late }

/-- The program with a line of text above the canvas. -/
def withBar (p : LeanGtk.Program Gui.State Gui.Msg Gui.Fx Gui.Reply) :
    LeanGtk.Program Gui.State Gui.Msg Gui.Fx Gui.Reply :=
  { p with scene := fun s =>
      let w := p.scene s
      let size (n : Nat) : LeanGtk.Len := .ofRat (n / s.opts.scale.factor)
      { w with content := LeanGtk.VStack (spacing := 0) do
          (LeanGtk.Text s!"{s.canvas.top} of {s.canvas.region.2}").frame (height := some 40)
          s.canvasView ⟨size s.canvas.view.1, size s.canvas.view.2 - 40⟩ } }

/-- The marks of a page for measurements (`--marks`): 100 highlights, some over each other, and 30 notes, ten
of them at a point. -/
def someMarks (page : Nat) (store : Marks.Store) : Marks.Store :=
  let colours := Marks.Color.all
  let colour (i : Nat) : Marks.Color := colours.getD (i % colours.length) .yellow
  let lines := (List.range 100).foldl (init := store) fun s i =>
    let (x, y) : Rat × Rat := (72 + 230 * (i % 2 : Nat), 740 - 13 * (i / 2 : Nat))
    (s.add page (colour i) (.highlight [⟨x, y, x + 240, y + 12⟩])).1
  (List.range 30).foldl (init := lines) fun s (i : Nat) =>
    let y : Rat := 740 - 23 * (i : Rat)
    (s.addNote page (colour i) s!"note {i}" (if i % 3 == 0 then .point ⟨40, y⟩ else .quads [⟨100, y, 300, y + 12⟩] none)).1

/-- The program with these marks on its first ten pages, as soon as the document is open. The command to quit
ends it although they are not saved. -/
def withMarks (p : LeanGtk.Program Gui.State Gui.Msg Gui.Fx Gui.Reply) : LeanGtk.Program Gui.State Gui.Msg Gui.Fx Gui.Reply :=
  { p with update := fun m s =>
      let (t, cmds) := p.update m s
      if t.files.question matches some (.unsaved .quit) then
        (t, .quit :: cmds)
      else if t.pages.isEmpty || !t.edit.marks.marks.isEmpty then (t, cmds)
      else
        let marks := (List.range (min 10 t.pages.size)).foldl (fun s p => someMarks p s) t.edit.marks
        ({ t with edit := Gui.Edit.fresh t { t.edit with marks } true }, cmds) }

/-- The value of an option `--name=value`. -/
def option (args : List String) (name : String) : Option String :=
  args.findSome? fun a => (a.dropPrefix? s!"--{name}=").map (·.toString)

/-- The scale that `--scale` names: `none` for the word `screen`, 1 for what is none of the others. -/
def scaleOf : String → Option LeanGtk.Scale
  | "screen" => none
  | "2" => some ⟨2, by decide⟩
  | "3/2" => LeanGtk.Scale.ofRat? (3 / 2)
  | _ => some .one

/-- Prints the results. -/
def report (log : Array Entry) (trips : Array Trip) (refusals : Nat) : IO Unit := do
  let fs := frames log
  let time (f : Frame) := f.stop - f.start
  let asked (f : Frame) : Bool := trips.any fun t => t.sent ≤ f.stop && (t.got == 0 || f.start ≤ t.got)
  let moved := fs.filter (·.input != 0)
  let (during, rest) := moved.partition asked
  IO.println s!"frames, pages there:   {summary (rest.map time)}"
  IO.println s!"frames, pages asked:   {summary (during.map time)}"
  IO.println s!"frames without input:  {summary ((fs.filter (·.input == 0)).map time)}"
  IO.println s!"input to frame:        {summary (moved.map fun f => f.stop - f.input)}"
  IO.println s!"through the socket:    {(fs.filter (·.socket)).size} of {fs.size} frames"
  IO.println s!"hand-over to copied:   \
    {summary ((fs.filter (·.copied != 0)).map fun f => f.copied - f.stop)}"
  let answered := trips.filter fun t => t.got != 0 && t.done != 0 && !t.cancelled
  IO.println s!"worker, render:        {summary (answered.map fun t => t.done - t.sent)}"
  IO.println s!"page asked to there:   {summary (answered.map fun t => t.got - t.sent)}"
  IO.println s!"answer to program:     {summary (answered.map fun t => t.got - t.done)}"
  let shown := (answered.filter (·.prio == 0)).filterMap fun t => (fs.find? (t.got < ·.stop)).map fun f => f.stop - t.done
  IO.println s!"answer to picture:     {summary shown}"
  let waits := log.filter (·.kind == .wait)
  let ending := (log.back?.map (·.stop)).getD 0
  let quiet := waits.filter fun e => ending < e.stop + 5000000000
  IO.println s!"wake-ups, last 5 s:    {quiet.size}"
  let begin := (log[0]?.map (·.start)).getD 0
  IO.println s!"wake-ups, all:         {waits.size} in {ms (ending - begin)} ms, \
    {(waits.filter fun e => 100000 ≤ e.stop - e.start).size} after a wait of 0.1 ms or more; rings {(log.filter (·.kind == .ring)).size}"
  let busy := waits.filter fun e => answered.any fun t => t.sent ≤ e.stop && e.stop ≤ t.got
  -- the requests overlap: the length of their union
  let (length, _) := (answered.qsort (·.sent < ·.sent)).foldl (init := (0, 0)) fun (n, upto) t =>
    (n + (t.got - max t.sent upto), max upto t.got)
  IO.println s!"wake-ups, asked:       {busy.size} in {ms length} ms"
  let blocks := log.filter (·.kind == .reserve)
  IO.println s!"shared blocks:         {blocks.size}, {blocks.foldl (· + ·.size) 0} bytes; \
    fills {(log.filter (·.kind == .fill)).size}"
  let written := (log.filter (·.kind == .write)).foldl (· + ·.size) 0
  IO.println s!"written to the socket: {written} bytes"
  IO.println s!"refused by the monitor: {refusals}"

/-- The program. -/
def run (args : List String) : IO UInt32 := do
  let files := args.filter (!·.startsWith "--")
  let fonts ← match LeanGtk.Driver.bundledFonts fun f => Display.font f.ctorIdx.toUInt8 with
    | .error e => IO.eprintln s!"viewer-gtk-times: the linked fonts: {e}"; return 3
    | .ok fonts => pure fonts
  let log ← IO.mkRef #[]
  let trips ← IO.mkRef #[]
  let route : Gui.Route := match option args "route" with
    | some "task" => .task
    | some "timer" => .timer
    | _ => .late
  let base ← Display.backend
  let backend ← record base log ((option args "blocks").bind (·.toNat?)) (if route != .late then some "none" else if option args "ring" == some "lost" then some "lost" else none)
  if option args "ring" == some "flood" then
    let flood : IO Unit := do
      for _ in [0:1 <<< 40] do
        for _ in [0:20] do base.ring
        IO.sleep 2
    discard <| IO.asTask flood .dedicated
  let ctx ← Ctx.new backend { args := files, toolkit := .leanGtk }
  let setup : Gui.Setup := {
    scale := scaleOf ((option args "scale").getD "1")
    route
    sharedMemory := !args.contains "--no-shm" }
  let code ← ctx.run do
    match ← Gui.start files setup with
    | .error code => return code
    | .ok r =>
      let fonts := r.fonts fonts
      let p := Gui.program { r.opts with fonts := some fonts } r.first
      let p := if args.contains "--marks" then withMarks p else p
      r.show fonts (watched r.session trips) (if args.contains "--bar" then withBar p else p)
  let log ← log.get
  if let some out := option args "raw" then
    IO.FS.withFile out .write fun h => do
      for e in log do
        h.putStrLn s!"{reprStr e.kind} {e.start} {e.stop} {e.size} {e.input} {e.copied}"
  if let some out := option args "trips" then
    IO.FS.withFile out .append fun h => do
      for t in ← trips.get do
        h.putStrLn s!"{files.headD ""} {t.serial} {t.sent} {t.done} {t.got} {t.cancelled}"
  report log (← trips.get) (← ctx.state.get).mon.refusals
  return code

end GuiTests.FrameTimes

/-- Entry point of `viewer-gtk-times`. It ends the process at once, as the viewer does. -/
def main (args : List String) : IO UInt32 := do
  let code ← GuiTests.FrameTimes.run args
  (← IO.getStdout).flush
  IO.Process.exit (if code > 255 then 1 else code.toUInt8)
