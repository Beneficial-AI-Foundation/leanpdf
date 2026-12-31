import LeanPdf.Shell.Gui.HostWin
import LeanPdf.Shell.Run.DisplayWin
import LeanPdf.Shell.Views.Raster
import LeanGtk.Tree.BundledFonts
import GuiTests.WindowTimes

/-!
# A run of the lean-gtk viewer in a window of Windows that plays its own input (tasks 30.17a, 30.17b)

Test-only, never shipped. `lake build windowsGtkApp` links it like the viewer itself, and
`SRC/NATIVE/windows/gtk/fake.sh` with a stand-in for Win32 on any system:

    viewer-gtk-win-smoke OUT-DIR FILE.pdf [SAVED.pdf OTHER.pdf]

It is `MacSmoke.lean` for Windows: the program of `viewer-gtk-win.exe`, unchanged, on the backend
`Run.DisplayWin`, with a `Backend.window` that also writes down what goes through it. Keys, wheel and the
request to close are not sent by the system: they are records in lean-gtk's own layout (`docs/windows.md`)
that `winNext` returns between the real ones. So the run shows that the window opens, that it holds every
frame (each is read back and compared, `checkFrames`), that the program answers to input, that the clipboard
takes and gives text, and that closing ends the program. It does not show that Windows turns a key or a wheel
into these records.

With two more names it also marks text and asks for the dialogs of Windows to save the file and to open another one.
Somebody else answers them, with files of these names: `window.py`, or `FAKE_DIALOG` of the stand-in. The step ends when the
window has the title of that file, which takes the grant for the answer (`Run/DisplayWin.lean`).

The clipboard of the machine is overwritten.

    viewer-gtk-win-smoke --watch FILE.pdf

plays nothing and shows the program until its window is closed: `window.py --keys` sends it real keys. It writes down each key
that the shim tells, and the title of the window ends with the zoom, here and in the run above.

    viewer-gtk-win-smoke --scroll|--pages LOG FILE.pdf

measures (`WindowTimes.lean`).

It prints one line for each step and a summary, writes the last picture that was read back to
`OUT-DIR/window.png`, and ends with 0 if every step came to its end, the program ended with 0, no command was
refused by lean-gtk and no operation by the monitor.
-/

namespace GuiTests.WinSmoke

open LeanPdf.Shell LeanPdf.Shell.Run LeanPdf.Shell.Effect LeanPdf.Shell.App

/-- What went through the window so far. -/
structure Seen where
  /-- Frames shown. -/
  frames : Nat := 0
  /-- When the last one was shown, ns; 0: none yet. -/
  last : Nat := 0
  /-- Pictures of pages, or of tiles of them, that the program was given. -/
  pictures : Nat := 0
  /-- Clipboard transfers that succeeded: 1 for reading, 2 for writing, and the bytes. -/
  transfers : Array (Nat × Nat) := #[]
  /-- Kinds of the records that the shim itself gave (`Win/Event.lean`), in order of appearance. -/
  tags : Array Nat := #[]
  /-- The content's width and height in pixels, and the dots per inch. -/
  size : Nat × Nat × Nat := (0, 0, 0)
  /-- The titles that the window was given. -/
  titles : Array String := #[]
  /-- Shapes of the pointer that were asked for. -/
  shapes : Array Nat := #[]
  /-- The last picture that was read back: width, height, bytes (blue first). -/
  picture : Option (Nat × Nat × ByteArray) := none

/-- The 32-bit number at `i`, the low byte first; 0 beyond the end. -/
def word (b : ByteArray) (i : Nat) : Nat :=
  let at' (k : Nat) := ((b[i + k]?).getD 0).toNat
  at' 0 + 256 * (at' 1 + 256 * (at' 2 + 256 * at' 3))

/-- A record of the shim: its first twelve numbers, the text of a key, characters of one unit each, and no time. -/
def record (tag : Nat) (code modifiers : Nat := 0) (x y dy : Int := 0) (dpi lines virtual : Nat := 0)
    (text : List Nat := []) : ByteArray :=
  let low (n : Nat) : List UInt8 := [n.toUInt8, (n / 256).toUInt8, (n / 65536).toUInt8, (n / 16777216).toUInt8]
  let signed (n : Int) : Nat := (n % 4294967296).toNat
  let head := [tag, code, modifiers, 0, signed x, signed y, 0, signed dy, dpi, lines, virtual,
    2 * text.length].flatMap low
  let label := (text.flatMap fun u => [u.toUInt8, (u / 256).toUInt8]).take 80
  ⟨(head ++ label ++ List.replicate (88 - label.length) 0).toArray⟩

#guard (record 14 (code := 0x2E) (modifiers := 4) (virtual := 0x43) (text := [3])).size == 136 &&
  word (record 13 (dy := -120)) 28 == 0xffffff88 && word (record 14 (text := [0x63])) 44 == 2 &&
  word (record 14 (text := [0x63])) 48 == 0x63

/-- Left Control as a modifier. -/
def control : Nat := 4

/-- A key with its press and release. -/
def key (scan virtual : Nat) (text : List Nat) (modifiers : Nat := 0) : List ByteArray :=
  [record 14 (code := scan) (modifiers := modifiers) (virtual := virtual) (text := text),
    record 15 (code := scan) (modifiers := modifiers) (virtual := virtual)]

/-- The left Control key goes down. -/
def press : ByteArray := record 14 (code := 0x1D) (modifiers := control) (virtual := 0x11)

/-- It goes up. -/
def release : ByteArray := record 15 (code := 0x1D) (virtual := 0x11)

/-- Keys pressed while the left Control key is held. -/
def holding (inner : List ByteArray) : List ByteArray := press :: inner ++ [release]

/-- The zoom at the end of the last title (`withZoom`), percent. -/
def Seen.zoom (s : Seen) : Nat := ((s.titles.back?.bind fun t => ((t.splitOn " ").reverse[1]?).bind (·.toNat?))).getD 0

/-- A letter with Control. Windows gives the control character as its text. -/
def shortcut (scan : Nat) (letter : Char) : List ByteArray :=
  key scan letter.toNat [letter.toNat - 64] control

/-- Whether the last picture is dark: the background of the status line, in the middle of the lowest row but one. -/
def Seen.isDark (s : Seen) : Option Bool := s.picture.map fun (w, h, b) =>
    let i := 4 * ((h - 2) * w + w / 2)
    (List.range 3).foldl (fun n k => n + ((b[i + k]?).getD 0).toNat) 0 < 300

/-- One step: records to play, and what must be seen after them, compared with what was seen before. -/
structure Step where
  /-- Its name in the output. -/
  name : String
  /-- The records, for the size of the content. -/
  play : Seen → List ByteArray
  /-- Whether it is done, from what was seen when it began and what is seen now. -/
  done : Seen → Seen → Bool

/-- A wheel record in the middle of the window: notches towards the user (down the page), or away from him. -/
def wheel (notches : Int) (s : Seen) (modifiers : Nat := 0) : ByteArray :=
  record 13 (modifiers := modifiers) (x := s.size.1 / 2) (y := s.size.2.1 / 2) (dy := -120 * notches) (lines := 3)

/-- The pointer enters the window in its middle. -/
def hover (s : Seen) : ByteArray := record 8 (x := s.size.1 / 2) (y := s.size.2.1 / 2)

/-- The pointer goes over the content in rows, so that it comes over a line of text somewhere. -/
def sweep (s : Seen) : List ByteArray :=
  (List.range 9).flatMap fun (c : Nat) => (List.range 80).map fun (r : Nat) =>
    record 10 (x := s.size.1 * (c + 1) / 10) (y := s.size.2.1 * r / 80)

/-- The window comes to a display with `dpi` dots per inch, with the same number of pixels. -/
def display (dpi : Nat) (s : Seen) : ByteArray := record 1 (x := s.size.1) (y := s.size.2.1) (dpi := dpi)

/-- Whether a transfer `op` with at least `least` bytes came since `a`. -/
def moved (op least : Nat) (a b : Seen) : Bool :=
  (b.transfers.extract a.transfers.size b.transfers.size).any fun t => t.1 == op && t.2 ≥ least

/-- **The steps.** The window has the focus from the second one on, whether the system gave it or not. -/
def steps : List Step := [
  { name := "a page is drawn", play := fun _ => [], done := fun _ b => b.pictures > 0 && b.frames > 1 },
  { name := "the pointer gets another shape over the text", play := fun s => record 2 :: hover s :: sweep s ++ sweep s
    done := fun a b => b.shapes.size > a.shapes.size },
  -- `size` stays: it is what the shim said, so the second step goes back to the display's own scale.
  { name := "on a display with twice the scale new pictures come", play := fun s => [display (2 * s.size.2.2) s]
    done := fun a b => b.pictures > a.pictures && b.frames > a.frames },
  { name := "back on the first display new pictures come", play := fun s => [display s.size.2.2 s]
    done := fun a b => b.pictures > a.pictures && b.frames > a.frames },
  -- lean-gtk leaves out a wheel before the pointer has entered the window.
  { name := "the wheel scrolls", play := fun s => record 2 :: hover s :: List.replicate 12 (wheel 2 s)
    done := fun a b => b.frames > a.frames + 1 },
  -- A step of its own: the canvas takes the wheel for the zoom from the next frame on.
  { name := "Control goes down", play := fun _ => [press], done := fun _ _ => true },
  { name := "Control and the wheel zoom, and new pictures come"
    play := fun s => [wheel (-1) s control, wheel (-1) s control, release]
    done := fun a b => b.pictures > a.pictures && b.frames > a.frames },
  -- As the shim tells them: no text while Control is held.
  { name := "Control and the key of + zoom in", play := fun _ => holding (key 0x0D 0xBB [] control)
    done := fun a b => a.zoom < b.zoom && b.pictures > a.pictures },
  { name := "Control and - of the number pad zoom out", play := fun _ => holding (key 0x4A 0x6D [] control)
    done := fun a b => 0 < b.zoom && b.zoom < a.zoom },
  { name := "Control and 0 of the number pad give 100 %", play := fun _ => holding (key 0x52 0x60 [] (control + 512))
    done := fun _ b => b.zoom == 100 },
  { name := "Control A and C put text on the clipboard"
    play := fun _ => holding (shortcut 0x1E 'A' ++ shortcut 0x2E 'C'), done := moved 2 1 },
  { name := "Control F and V paste it into the find bar"
    play := fun _ => holding (shortcut 0x21 'F' ++ shortcut 0x2F 'V'), done := moved 1 1 },
  { name := "a letter is typed there", play := fun _ => key 0x1E 0x41 [0x61], done := fun a b => b.frames > a.frames },
  { name := "Escape closes the bar", play := fun _ => key 0x01 0x1B [0x1b], done := fun a b => b.frames > a.frames },
  { name := "Windows becomes dark, and the window too", play := fun _ => [record 18 (code := 9) (lines := 100)]
    done := fun a b => a.isDark == some false && b.isDark == some true },
  { name := "a light contrast theme comes", play := fun _ => [record 18 (code := 3) (lines := 100)]
    done := fun _ b => b.isDark == some false },
  { name := "a dark one comes", play := fun _ => [record 18 (code := 10) (lines := 100)], done := fun _ b => b.isDark == some true },
  { name := "Windows is light again", play := fun _ => [record 18 (lines := 100)], done := fun _ b => b.isDark == some false }]

/-- The steps with the dialogs of Windows, which end with these names of files chosen. -/
def dialogs (saved other : String) : List Step :=
  let titled (name : String) (b : Seen) : Bool := b.titles.back?.any (·.startsWith (name ++ " - page "))
  [{ name := "Control A selects the text", play := fun _ => holding (shortcut 0x1E 'A'), done := fun a b => b.frames > a.frames },
    { name := "H marks it", play := fun _ => key 0x23 0x48 [0x68], done := fun a b => b.frames > a.frames },
    { name := s!"Control Shift S, and the dialog of Windows gives {saved}"
      play := fun _ => [press, record 14 (code := 0x2A) (modifiers := 5) (virtual := 0x10)] ++ key 0x1F 0x53 [0x13] 5 ++
        [record 15 (code := 0x2A) (modifiers := 4) (virtual := 0x10), release]
      done := fun _ b => titled saved b },
    { name := s!"Control O, and the dialog of Windows gives {other}"
      play := fun _ => holding (shortcut 0x18 'O'), done := fun _ b => titled other b }]

/-- What is still to do. -/
structure Script where
  /-- What was seen. -/
  seen : Seen := {}
  /-- What was seen when the step at the head began. -/
  before : Seen := {}
  /-- Records to play next. -/
  queue : List ByteArray := []
  /-- The step under way and those after it. -/
  steps : List Step := steps
  /-- When the step under way began, ns. -/
  since : Nat := 0
  /-- The step under way has played its records. -/
  played : Bool := false
  /-- Steps that did not come to their end. -/
  failed : Nat := 0
  /-- The request to close was played. -/
  closing : Bool := false
  /-- What the check of the bell said (`bell`); `none`: not done yet. -/
  bell : Option (Except String String) := none

/-- Nanoseconds without a frame that count as rest: only then does the next step begin. -/
def rest : Nat := 300000000

/-- How long a step may take, ns. -/
def patience : Nat := 20000000000

/-- The next move at the time `now`: the record to play, a line to print, and the script after it. -/
def Script.move (s : Script) (now : Nat) : Option ByteArray × Option String × Script :=
  match s.queue, s.steps with
  | r :: more, _ => (some r, none, { s with queue := more })
  | [], [] =>
    if s.closing || s.seen.last == 0 && s.failed == 0 then (none, none, s)
    else (some (record 4), some "the request to close is played", { s with closing := true })
  | [], step :: more =>
    if s.since == 0 then (none, none, { s with since := now })
    else if !s.played then
      if s.seen.last != 0 && now < s.seen.last + rest then (none, none, s)
      else (none, none, { s with played := true, before := s.seen, queue := step.play s.seen, since := now })
    else
      let time := (now - s.since) / 1000000
      if step.done s.before s.seen then
        (none, some s!"ok      {step.name} ({time} ms, frame {s.seen.frames})",
          { s with steps := more, since := now, played := false })
      else if now > s.since + patience then
        (none, some s!"FAILED  {step.name}: not seen within {time} ms",
          { s with steps := more, since := now, played := false, failed := s.failed + 1 })
      else (none, none, s)

/-- Writes down what was seen. -/
def see (script : IO.Ref Script) (f : Seen → Seen) : IO Unit := script.modify fun s => { s with seen := f s.seen }

/-- **The bell** (`Backend.ring`): a ring before a wait ends it, two rings end only one, and a ring from another thread
ends a wait under way. A record of the shim that comes in between is given back, and the check is made again. The worker
rings too, when a picture of a page is ready, and that ends a wait too early: then the check is made again as well, at most
`tries` times. A bell that rings by itself, or twice for one ring, fails every time. -/
def bell (base : Backend) (tries : Nat := 20) : IO (Sum ByteArray (Except String String)) := do
  let next (ns : UInt64) : IO (Option ByteArray × Nat) := do
    let begin ← IO.monoNanosNow
    let r : Option ByteArray ← base.window (.winNext ns)
    return (r, ((← IO.monoNanosNow) - begin) / 1000000)
  base.ring; base.ring
  let (r, before) ← next 2000000000
  if let some r := r then return .inl r
  let (r, quiet) ← next 60000000
  if let some r := r then return .inl r
  let other ← IO.asTask (do IO.sleep 100; base.ring) .dedicated
  let (r, during) ← next 2000000000
  discard <| IO.wait other
  if let some r := r then return .inl r
  let what := s!"a ring before a wait ended it after {before} ms, the next wait of 60 ms took {quiet} ms, a ring after \
    100 ms ended a third one after {during} ms"
  let early := quiet < 40 || during < 50
  if before < 1000 && !early && during < 1500 then return .inr (.ok what)
  match tries with
  | tries + 1 => if early then bell base tries else return .inr (.error what)
  | 0 => return .inr (.error what)

/-- The calls of the window, played into by the script and written down. -/
def window (base : Backend) (script : IO.Ref Script) : (c : WindowCall) → IO c.Result
  | .winNext ns => do
    -- Between two steps, once.
    let now ← script.get
    if now.bell.isNone && now.seen.pictures > 0 && !now.played && now.queue.isEmpty then
      match ← bell base with
      | .inl r => return some r
      | .inr said => script.modify fun s => { s with bell := some said }
    let (played, line, next) := (← script.get).move (← IO.monoNanosNow)
    script.set next
    if let some line := line then
      IO.println line
      (← IO.getStdout).flush
    if let some r := played then return some r
    -- The script is asked again after 20 ms, also when the program would wait for longer.
    let r : Option ByteArray ← base.window (.winNext (min ns 20000000))
    if let some r := r then
      let tag := word r 0
      see script fun s => { s with
        tags := if s.tags.contains tag then s.tags else s.tags.push tag
        size := if tag == 1 then (word r 16, word r 20, word r 32) else s.size }
    return r
  | .winPresent w h row rows => do
    let _ : Unit ← base.window (.winPresent w h row rows)
    let now ← IO.monoNanosNow
    see script fun s => { s with frames := s.frames + 1, last := now }
  | .winReadback w h => do
    let b : ByteArray ← base.window (.winReadback w h)
    see script fun s => { s with picture := some (w.toNat, h.toNat, b) }
    return b
  | .winConfigure title a b c d full => do
    let _ : Unit ← base.window (.winConfigure title a b c d full)
    see script fun s =>
      { s with titles := if s.titles.back? == some title then s.titles else s.titles.push title }
  | .winCopy units deadline => do
    let done : Bool ← base.window (.winCopy units deadline)
    if done then see script fun s => { s with transfers := s.transfers.push (2, units.size) }
    return done
  | .winPaste most => do
    let text : Option ByteArray ← base.window (.winPaste most)
    if let some b := text then see script fun s => { s with transfers := s.transfers.push (1, b.size) }
    return text
  | .winPointer shape => do
    let _ : Unit ← base.window (.winPointer shape)
    see script fun s => { s with shapes := s.shapes.push shape.toNat }
  | c => base.window c

/-- The session's handlers, counting the pictures of pages and of their tiles that the program is given. -/
def counting (h : Gui.Host.Handlers Gui.Msg Gui.Fx Gui.Reply) (asked : IO.Ref (List Nat))
    (script : IO.Ref Script) : Gui.Host.Handlers Gui.Msg Gui.Fx Gui.Reply :=
  let count (answers : List (Nat × Gui.Answer)) : App Unit := do
    let renders ← App.getRef asked
    let n := (answers.filter fun a => renders.contains a.1).length
    if n > 0 then
      App.modifyRef script fun s => { s with seen := { s.seen with pictures := s.seen.pictures + n } }
  { h with
    effect := fun e => do
      match e with
      | .work (.ask serial _ (.render ..) _) | .work (.ask serial _ (.renderRegion ..) _) =>
        App.modifyRef asked (serial :: ·)
      | _ => pure ()
      let r ← h.effect e
      if let some r := r then count r.answers
      return r
    arrived := do
      let late ← h.arrived
      if let some (_, some r) := late then count r.answers
      return late }

/-- The program with the zoom of the page at the end of its titles: `… - 125 %`. -/
def withZoom {ε ρ : Type} (p : LeanGtk.Program Gui.State Gui.Msg ε ρ) : LeanGtk.Program Gui.State Gui.Msg ε ρ :=
  { p with scene := fun s =>
      let scene := p.scene s
      { scene with title := s!"{scene.title} - {View.zoomPct (s.canvas.zooms[s.canvas.page]?.getD 0) s.opts.scaling} %" } }

/-- `--watch`: the program until its window is closed. -/
def watch (file : String) : IO UInt32 := do
  let base ← DisplayWin.backend
  let said (line : String) : IO Unit := do IO.println line; (← IO.getStdout).flush
  let window : (c : WindowCall) → IO c.Result
    | .winNext ns => do
      let r : Option ByteArray ← base.window (.winNext ns)
      if let some r := r then
        if word r 0 == 14 then
          let text := (List.range (word r 44 / 2)).map fun i => word r (48 + 2 * i) % 65536
          said s!"key {word r 4} code {word r 40} modifiers {word r 8} text {text}"
      return r
    | c => base.window c
  let ctx ← Ctx.new { base with window } { args := [file], toolkit := .leanGtk }
  let host : Gui.WindowHost := fun fonts handlers prog config =>
    return (← Gui.Host.runWin fonts handlers (withZoom prog) config).code
  let .ok fonts := LeanGtk.Driver.bundledFonts fun f => DisplayWin.font f.ctorIdx.toUInt8 | return 3
  let code ← ctx.run do
    match ← Gui.start [file] Gui.winSetup with
    | .error code => return code
    | .ok r => r.show (r.fonts fonts) (host := host)
  said s!"watch: exit code {code}, refused by the monitor: {(← ctx.state.get).mon.refusals}"
  return code

/-- Red, green, blue and alpha of a picture whose bytes begin with blue. -/
def rgba (b : ByteArray) : ByteArray :=
  b.size.fold (init := ByteArray.emptyWithCapacity b.size) fun i _ out =>
    out.push ((b[match i % 4 with | 0 => i + 2 | 2 => i - 2 | _ => i]?).getD 0)

/-- The run, with `more` steps at the end: the exit code of this program. -/
def run (dir : System.FilePath) (file : String) (more : List Step := []) : IO UInt32 := do
  let fonts ← match LeanGtk.Driver.bundledFonts fun f => DisplayWin.font f.ctorIdx.toUInt8 with
    | .error e => IO.eprintln s!"smoke: the linked fonts: {e}"; return 3
    | .ok fonts => pure fonts
  IO.FS.createDirAll dir
  let script ← IO.mkRef ({ steps := steps ++ more } : Script)
  let asked ← IO.mkRef []
  let stats ← IO.mkRef (none : Option LeanGtk.Win.Loop.Stats)
  let base ← DisplayWin.backend
  let ctx ← Ctx.new { base with window := window base script } { args := [file], toolkit := .leanGtk }
  let host : Gui.WindowHost := fun fonts handlers prog config => do
    let s ← Gui.Host.runWin fonts (counting handlers asked script) (withZoom prog) config (checkFrames := true)
    App.setRef stats (some s)
    return s.code
  -- Without a window a ring does nothing: here, and after the end.
  base.ring
  let begin ← IO.monoNanosNow
  let code ← ctx.run do
    match ← Gui.start [file] Gui.winSetup with
    | .error code => return code
    | .ok r => r.show (r.fonts fonts) (host := host)
  base.ring
  let time := ((← IO.monoNanosNow) - begin) / 1000000
  let s ← script.get
  let refusals := (← ctx.state.get).mon.refusals
  if let some (w, h, b) := s.seen.picture then
    IO.FS.writeBinFile (dir / "window.png") (LeanPdf.Shell.Views.Raster.pngBytes { w, h, data := rgba b })
  IO.println s!"run:                    {time} ms, exit code {code}"
  IO.println s!"frames:                 {s.seen.frames}"
  let refused ← match ← stats.get with
    | none => IO.println "lean-gtk:               no statistics, the loop ended with an error"; pure 1
    | some t =>
      IO.println s!"lean-gtk:               {t.frames} frames, {t.checked} read back and equal, \
        {t.refused} commands refused, {t.dropped} halves of characters dropped"
      if let some e := t.refusal then IO.println s!"  the first of them:    {e}"
      if let some e := t.treeless then IO.println s!"  no accessibility tree: {e}"
      pure (t.refused + (t.frames - t.checked))
  IO.println s!"pictures of pages:      {s.seen.pictures}"
  IO.println s!"clipboard, op and size: {s.seen.transfers}"
  IO.println s!"records of the shim:    {s.seen.tags}"
  IO.println s!"content, pixels:        {s.seen.size.1} x {s.seen.size.2.1} at {s.seen.size.2.2} dots per inch"
  IO.println s!"titles:                 {s.seen.titles}"
  IO.println s!"shapes of the pointer:  {s.seen.shapes}"
  let (rang, bell) := match s.bell with
    | none => (false, "not checked")
    | some (.ok said) => (true, said)
    | some (.error said) => (false, s!"FAILED: {said}")
  IO.println s!"bell:                   {bell}"
  IO.println s!"refused by the monitor: {refusals}"
  let left := s.steps.length + (if s.closing then 0 else 1)
  let good := code == 0 && rang && s.failed == 0 && left == 0 && refused == 0 && refusals == 0
  IO.println (if good then "smoke: passed" else s!"smoke: FAILED ({s.failed} steps failed, {left} not reached)")
  return if good then 0 else 1

/-- `--scroll` and `--pages` (`WindowTimes.lean`). -/
def times (scroll : Bool) (log : System.FilePath) (file : String) : IO UInt32 := do
  let .ok fonts := LeanGtk.Driver.bundledFonts fun f => DisplayWin.font f.ctorIdx.toUInt8 | return 3
  let base ← DisplayWin.backend
  WindowTimes.run scroll log file base Gui.winSetup Gui.winHost fonts fun meter => fun
    | .winNext ns => do
      let seen : Seen := { size := (← meter.get).size }
      let r ← WindowTimes.next meter { enter := hover seen, wheel := fun down => wheel (if down then 1 else -1) seen, close := record 4 }
        ns.toNat fun ns => base.window (.winNext ns.toUInt64)
      if let some r := r then
        if word r 0 == 1 then meter.modify ({ · with size := (word r 16, word r 20, word r 32 * 100 / 96) })
      return r
    | .winPresent w h row rows => do
      let _ : Unit ← base.window (.winPresent w h row rows)
      WindowTimes.shown meter
    | c => base.window c

end GuiTests.WinSmoke

/-- Entry point. It ends the process at once, as the viewer does. A run that hangs is ended after three
minutes. -/
def main (args : List String) : IO UInt32 := do
  let go (act : IO UInt32) (seconds : UInt32 := 180) : IO UInt32 := do
    let watchdog : IO Unit := do
      IO.sleep (seconds * 1000)
      IO.println s!"smoke: FAILED, no end after {seconds} s"
      (← IO.getStdout).flush
      IO.Process.exit 6
    discard <| IO.asTask watchdog .dedicated
    let code ← try act catch e => IO.eprintln s!"smoke: {e}"; pure 5
    (← IO.getStdout).flush
    IO.Process.exit code.toUInt8
  match args with
  | ["--scroll", log, file] => go (GuiTests.WinSmoke.times true log file)
  | ["--pages", log, file] => go (GuiTests.WinSmoke.times false log file) 900
  | ["--watch", file] => go (GuiTests.WinSmoke.watch file)
  | [dir, file] => go (GuiTests.WinSmoke.run dir file)
  | [dir, file, saved, other] => go (GuiTests.WinSmoke.run dir file (GuiTests.WinSmoke.dialogs saved other))
  | _ => IO.eprintln "usage: viewer-gtk-win-smoke OUT-DIR FILE.pdf [SAVED.pdf OTHER.pdf]\n       viewer-gtk-win-smoke --watch FILE.pdf\n       viewer-gtk-win-smoke --scroll|--pages LOG FILE.pdf"; return 2
