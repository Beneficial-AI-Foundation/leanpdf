import LeanPdf.Shell.Gui.HostMac
import LeanPdf.Shell.Run.DisplayMac
import LeanPdf.Shell.Views.Raster
import LeanGtk.Tree.BundledFonts
import GuiTests.WindowTimes

/-!
# A run of the lean-gtk viewer in a macOS window that plays its own input (tasks 30.16a, 30.16b)

Test-only, never shipped. `SRC/NATIVE/macos/gtk/build.sh` links it like the viewer itself, and
`SRC/NATIVE/macos/gtk/fake.sh` with a stand-in for AppKit on any system:

    LeanPdfGtkSmoke OUT-DIR FILE.pdf

It runs the program of `LeanPdfGtk.app`, unchanged, on the backend `Run.DisplayMac`, with a `Backend.window`
that also writes down what goes through it. Keys, wheel and the request to close are not sent by the system,
which would need a permission of the user: they are records in lean-gtk's own layout that `macNext` returns
between the real ones. So the run shows that the window opens, that frames reach the layer (every one is read
back and compared, `checkFrames`), that the program answers to input, that the clipboard takes and gives text,
and that closing ends the program. It does not show that AppKit turns a key or a trackpad into these records.

The rows of the menu bar are played in the same way, with the revision that the shim was given last. Full screen is
asked for with such a row; whether the system does it, the shim says. A system may refuse that without a word, so these
steps are told as "not seen" and do not count as failures. A panel is not opened: nobody could close it.

The clipboard of the machine is overwritten.

It prints one line for each step and a summary, writes the last picture that was read back to
`OUT-DIR/window.png`, and ends with 0 if every step came to its end, the program ended with 0, no command was
refused by lean-gtk and no operation by the monitor.

    LeanPdfGtkSmoke --scroll|--pages LOG FILE.pdf

measures instead (`WindowTimes.lean`).
-/

namespace GuiTests.MacSmoke

open LeanPdf.Shell LeanPdf.Shell.Run LeanPdf.Shell.Effect LeanPdf.Shell.App

/-- What went through the window so far. -/
structure Seen where
  /-- Frames shown, and how many of them through a shared surface. -/
  frames : Nat := 0
  /-- Frames through a surface. -/
  surfaces : Nat := 0
  /-- When the last one was shown, ns; 0: none yet. -/
  last : Nat := 0
  /-- Pictures of pages that the program was given. -/
  pictures : Nat := 0
  /-- Clipboard transfers that succeeded: the operation and the bytes of its text. -/
  transfers : Array (Nat × Nat) := #[]
  /-- Kinds of the records that the shim itself gave (`Mac/Event.lean`), in order of appearance. -/
  tags : Array Nat := #[]
  /-- The content's width and height in 1/64 points. -/
  size : Nat × Nat := (0, 0)
  /-- The titles that the window was given. -/
  titles : Array String := #[]
  /-- The last picture that was read back: width, height, bytes, whether blue comes first. -/
  picture : Option (Nat × Nat × ByteArray × Bool) := none
  /-- The last frame went through a surface, whose bytes begin with blue. -/
  blue : Bool := false
  /-- The menus that the system was given last: their revision, and the title, the number and the state of every row. -/
  menus : UInt64 × Array (String × UInt32 × Bool) := (0, #[])
  /-- What the shim said about full screen, in order. -/
  full : Array Bool := #[]
  /-- Names for VoiceOver in the largest tree. -/
  names : Nat := 0
  /-- The status line with the page and the zoom, as VoiceOver is given it ("…, 125% (fixed), …"). -/
  status : String := ""
  /-- The middle of the toolbar's button Draw, as VoiceOver is given it, in 1/64 point. -/
  pen : Nat × Nat := (0, 0)
  /-- Shapes of the pointer that were asked for. -/
  shapes : Array Nat := #[]

/-- The 32-bit number at `i`, the low byte first; 0 beyond the end. -/
def word (b : ByteArray) (i : Nat) : Nat :=
  let at' (k : Nat) := ((b[i + k]?).getD 0).toNat
  at' 0 + 256 * (at' 1 + 256 * (at' 2 + 256 * at' 3))

/-- A record of the shim: its first twelve numbers and the text of a key. One about the pointer (tags 8 to 13) has the
time in the place of the text, and says here that it has none (2). -/
def record (tag : Nat) (code modifiers : Nat := 0) (x y dx dy : Int := 0) (precise : Nat := 0)
    (text : String := "") (again : Nat := 0) : ByteArray :=
  let low (n : Nat) : List UInt8 := [n.toUInt8, (n / 256).toUInt8, (n / 65536).toUInt8, (n / 16777216).toUInt8]
  let signed (n : Int) : Nat := (n % 4294967296).toNat
  let head := [tag, code, modifiers, again, signed x, signed y, signed dx, signed dy, 0, precise,
    if 8 ≤ tag && tag ≤ 13 then 2 else text.utf8ByteSize, 0].flatMap low
  let label := text.toUTF8.toList.take 80
  ⟨(head ++ label ++ List.replicate (80 - label.length) 0).toArray⟩

#guard (record 14 (code := 8) (modifiers := 0x100000) (text := "c")).size == 128 &&
  word (record 13 (dy := -64)) 28 == 0xffffffc0 && word (record 14 (text := "c")) 40 == 1 && word (record 10) 40 == 2

/-- The command key's flag. -/
def command : Nat := 0x100000

/-- A key with its press and release. AppKit does not tell the release of a key that was pressed with ⌘. -/
def key (code : Nat) (text : String) (modifiers : Nat := 0) : List ByteArray :=
  record 14 (code := code) (modifiers := modifiers) (text := text) ::
    (if modifiers == command then [] else [record 15 (code := code) (modifiers := modifiers) (text := text)])

/-- Whether the last picture is dark: the background of the status line, in the middle of the lowest row but one. -/
def Seen.isDark (s : Seen) : Option Bool := s.picture.map fun (w, h, b, _) =>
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
  /-- The system may refuse it: then it is told, and is no failure. -/
  mayMiss : Bool := false
  /-- How often it is played again when nothing came of it, as a user would do: the status line, and so the zoom, is still
  the same. lean-gtk drops a choice in the menu bar when a frame has given the menus a new revision meanwhile (lean-gtk #54,
  row 30.46). Each time is told. A zoom whose picture does not come is a fault of ours, and is not played again. -/
  again : Nat := 0
  /-- The next record comes only when the program waits for it, as from a hand. Otherwise all of them wait at once, and
  lean-gtk may take several as one (`Mac.Merge`). -/
  slowly : Bool := false

/-- The row of the menus whose title begins like this, chosen with the mouse; nothing if there is none that can be
used. -/
def row (title : String) (s : Seen) : List ByteArray :=
  match s.menus.2.find? fun r => r.1.startsWith title && r.2.2 with
  | some (_, tag, _) =>
    [record 17 (code := tag.toNat) (modifiers := s.menus.1.toNat % 4294967296) (again := s.menus.1.toNat / 4294967296) (x := 1)]
  | none => []

/-- The pointer comes to the middle of the window: lean-gtk drops the wheel of a window without one. -/
def enter (s : Seen) : ByteArray := record 8 (x := s.size.1 / 2) (y := s.size.2 / 2)

/-- The pointer goes over the content in nine columns, in steps lower than a line of text. -/
def sweep (s : Seen) : List ByteArray :=
  (List.range 9).flatMap fun (c : Nat) => (List.range 80).map fun (r : Nat) =>
    record 10 (x := s.size.1 * (c + 1) / 10) (y := s.size.2 * r / 80)

/-- A wheel record in the middle of the window, the text going up by `points`. -/
def wheel (points : Int) (s : Seen) : ByteArray :=
  record 13 (x := s.size.1 / 2) (y := s.size.2 / 2) (dy := -64 * points) (precise := 1)

/-- A click on the toolbar's button Draw. -/
def pen (s : Seen) : List ByteArray :=
  enter s :: [10, 11, 12].map fun tag => record tag (x := s.pen.1) (y := s.pen.2)

/-- A stroke on the page with the button down, by so many places. -/
def stroke (places : Nat) (s : Seen) : List ByteArray :=
  let at' (tag n : Nat) := record tag (x := s.size.1 * (90 + n) / 200) (y := s.size.2 * (40 + n % 2) / 100)
  enter s :: at' 10 0 :: at' 11 0 :: (List.range places).map (fun n => at' 10 (n + 1)) ++ [at' 12 places]

/-- Whether a transfer `op` with at least `least` bytes came since `a`. -/
def moved (op least : Nat) (a b : Seen) : Bool :=
  (b.transfers.extract a.transfers.size b.transfers.size).any fun t => t.1 == op && t.2 ≥ least

/-- **The steps.** The window has the focus from the second one on, whether the system gave it or not. -/
def steps : List Step := [
  { name := "a page is drawn", play := fun _ => [], done := fun _ b => b.pictures > 0 && b.frames > 1 },
  { name := "the pointer gets another shape over the text", play := fun s => record 2 :: enter s :: sweep s ++ sweep s
    done := fun a b => b.shapes.size > a.shapes.size, slowly := true },
  { name := "the wheel scrolls", play := fun s => record 2 :: enter s :: List.replicate 12 (wheel 90 s)
    done := fun a b => b.frames > a.frames },
  { name := "Command + zooms and new pictures come", play := fun _ => key 24 "+" command
    done := fun a b => b.pictures > a.pictures && b.frames > a.frames },
  { name := "Command A and C put text on the clipboard"
    play := fun _ => key 0 "a" command ++ key 8 "c" command, done := moved 2 1 },
  { name := "Command F and V paste it into the find bar"
    play := fun _ => key 3 "f" command ++ key 9 "v" command, done := moved 1 1 },
  { name := "a letter is typed there", play := fun _ => key 0 "a", done := fun a b => b.frames > a.frames },
  { name := "Escape closes the bar", play := fun _ => key 53 "\x1b", done := fun a b => b.frames > a.frames },
  { name := "the row Zoom out of the menu bar zooms", play := row "Zoom out"
    done := fun a b => b.pictures > a.pictures && b.frames > a.frames, again := 3 },
  { name := "a pinch zooms"
    play := fun s =>
      let pinch (phase : Nat) (change : Int) := record 22 (code := phase) (x := s.size.1 / 2) (y := s.size.2 / 2) (dx := change)
      [enter s, pinch 1 0, pinch 4 (-8192), pinch 4 (-8192), pinch 8 0]
    done := fun a b => b.pictures > a.pictures && b.frames > a.frames },
  { name := "the button Draw takes the pen", play := pen, done := fun a b => b.frames > a.frames },
  -- Each place of a stroke is seen: a frame for each. If places were merged there would be a few frames only.
  { name := "a stroke that comes at once keeps its 40 places", play := stroke 40
    done := fun a b => b.frames ≥ a.frames + 40 },
  { name := "Command Z takes it back", play := fun _ => key 6 "z" command, done := fun a b => b.frames > a.frames },
  { name := "the button Draw puts the pen away", play := pen, done := fun a b => b.frames > a.frames },
  { name := "About in the application menu shows ours", play := fun _ => [record 23], done := fun a b => b.frames > a.frames },
  { name := "Escape closes it", play := fun _ => key 53 "\x1b", done := fun a b => b.frames > a.frames },
  { name := "the system becomes dark, and the window too", play := fun _ => [record 18 (code := 1) (modifiers := 64)]
    done := fun a b => a.isDark == some false && b.isDark == some true },
  { name := "it becomes light again", play := fun _ => [record 18 (modifiers := 64)], done := fun _ b => b.isDark == some false },
  { name := "a row of the menu bar brings full screen", play := row "Enter Full Screen"
    done := fun _ b => b.full.back? == some true, mayMiss := true },
  { name := "Escape leaves full screen"
    play := fun s => if s.full.back? == some true then key 53 "\x1b" else []
    done := fun _ b => b.full.back? == some false, mayMiss := true }]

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
  /-- How often the step under way was played again. -/
  repeated : Nat := 0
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

/-- After this time without success a step with `Step.again` is played once more, ns. -/
def retry : Nat := 4000000000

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
      else
        -- The first record goes out in this turn: a row of the menus counts only until the next frame, which
        -- gives them a new revision (lean-gtk's `Mac.Menu.Snapshot.target`).
        let records := step.play s.seen
        (records.head?, none, { s with played := true, before := s.seen, queue := records.drop 1, since := now })
    else
      let time := (now - s.since) / 1000000
      if step.done s.before s.seen then
        (none, some s!"ok      {step.name} ({time} ms, frame {s.seen.frames})",
          { s with steps := more, since := now, played := false, repeated := 0 })
      else if s.repeated < step.again && s.seen.status == s.before.status && now > s.since + (s.repeated + 1) * retry && now ≥ s.seen.last + rest then
        let records := step.play s.seen
        (records.head?, some s!"LOST    {step.name}: nothing after {time} ms (menus {s.before.menus.1} to \
          {s.seen.menus.1}); played again", { s with queue := records.drop 1, repeated := s.repeated + 1 })
      else if now > s.since + patience then
        (none, some s!"{if step.mayMiss then "NOT SEEN" else "FAILED "} {step.name}: not seen within {time} ms \
          (frames {s.before.frames} to {s.seen.frames}, menus {s.before.menus.1} to {s.seen.menus.1}, \
          {(step.play s.before).length} records, \
          status before \"{s.before.status}\", now \"{s.seen.status}\")",
          { s with steps := more, since := now, played := false, repeated := 0, failed := s.failed + if step.mayMiss then 0 else 1 })
      else (none, none, s)

/-- Writes down what was seen. -/
def see (script : IO.Ref Script) (f : Seen → Seen) : IO Unit := script.modify fun s => { s with seen := f s.seen }

/-- **The bell** (`Backend.ring`): a ring before a wait ends it, two rings end only one, and a ring from another thread
ends a wait under way. A record of the shim that comes in between is given back, and the check is made again. The worker
rings too, when a picture of a page is ready, and that ends a wait too early: then the check is made again as well, at most
`tries` times. A bell that rings by itself, or twice for one ring, fails every time. -/
def bell (base : Backend) (tries : Nat := 20) : IO (Sum ByteArray (Except String String)) := do
  let next (ns : UInt32) : IO (Option ByteArray × Nat) := do
    let begin ← IO.monoNanosNow
    let r : Option ByteArray ← base.window (.macNext ns)
    return (r, ((← IO.monoNanosNow) - begin) / 1000000)
  base.ring; base.ring
  let (r, before) ← next 2000
  if let some r := r then return .inl r
  let (r, quiet) ← next 60
  if let some r := r then return .inl r
  let other ← IO.asTask (do IO.sleep 100; base.ring) .dedicated
  let (r, during) ← next 2000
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
  | .macNext ms => do
    -- Between two steps, once.
    let now ← script.get
    if now.bell.isNone && now.seen.pictures > 0 && !now.played && now.queue.isEmpty then
      match ← bell base with
      | .inl r => return some r
      | .inr said => script.modify fun s => { s with bell := some said }
    -- A wait of 0 ms asks for more behind a record.
    if ms == 0 && !now.queue.isEmpty && now.steps.head?.any (·.slowly) then return none
    let (played, line, next) := (← script.get).move (← IO.monoNanosNow)
    script.set next
    if let some line := line then
      IO.println line
      (← IO.getStdout).flush
    if let some r := played then return some r
    -- The script is asked again after 20 ms, also when the program would wait for longer.
    let r : Option ByteArray ← base.window (.macNext (min ms 20))
    if let some r := r then
      let tag := word r 0
      see script fun s => { s with
        tags := if s.tags.contains tag then s.tags else s.tags.push tag
        size := if tag == 1 then (word r 16, word r 20) else s.size
        full := if tag == 19 then s.full.push (word r 4 == 1) else s.full }
    return r
  | .macPresent w h pixels => do
    let _ : Unit ← base.window (.macPresent w h pixels)
    let now ← IO.monoNanosNow
    see script fun s => { s with frames := s.frames + 1, last := now, blue := false }
  | .macSurfaceShow slot => do
    let code : UInt32 ← base.window (.macSurfaceShow slot)
    let now ← IO.monoNanosNow
    if code == 0 then
      see script fun s =>
        { s with frames := s.frames + 1, surfaces := s.surfaces + 1, last := now, blue := true }
    return code
  | .macReadback w h budget => do
    let b : ByteArray ← base.window (.macReadback w h budget)
    see script fun s => { s with picture := some (w.toNat, h.toNat, b, s.blue) }
    return b
  | .macConfigure title a b c d => do
    let _ : Unit ← base.window (.macConfigure title a b c d)
    see script fun s =>
      { s with titles := if s.titles.back? == some title then s.titles else s.titles.push title }
  | .macTransfer op serial expiry data cap => do
    let answer : NativeChoice ← base.window (.macTransfer op serial expiry data cap)
    if word answer.reply 8 == 2 then
      let n := if op == 2 then data.size else word answer.reply 12
      see script fun s => { s with transfers := s.transfers.push (op.toNat, n) }
    return answer
  | .macService revision rows => do
    let _ : Unit ← base.window (.macService revision rows)
    if revision != 0 then see script fun s => { s with menus := (revision, rows.flatMap (·.2)) }
  | .macAccessibility revision rows => do
    let _ : Unit ← base.window (.macAccessibility revision rows)
    let status := rows.findSome? fun (_, a, b) => [a, b].find? fun t => (t.splitOn "% (").length > 1
    -- The place of a row is behind its first 24 bytes (`Mac/Ax.lean`, `Snapshot.prepare`).
    let pen := (rows.find? (·.2.1 == "Draw")).map fun (b, _) => ((word b 24 + word b 32) / 2, (word b 28 + word b 36) / 2)
    see script fun s => { s with names := max s.names rows.size, status := status.getD s.status, pen := pen.getD s.pen }
  | .macPointer shape => do
    let _ : Unit ← base.window (.macPointer shape)
    see script fun s => { s with shapes := s.shapes.push shape.toNat }
  | c => base.window c

/-- The session's handlers, counting the pictures that the program is given. -/
def counting (h : Gui.Host.Handlers Gui.Msg Gui.Fx Gui.Reply) (asked : IO.Ref (List Nat))
    (script : IO.Ref Script) : Gui.Host.Handlers Gui.Msg Gui.Fx Gui.Reply :=
  let count (answers : List (Nat × Gui.Answer)) : App Unit := do
    let renders ← App.getRef asked
    let n := (answers.filter fun a => renders.contains a.1).length
    if n > 0 then
      App.modifyRef script fun s => { s with seen := { s.seen with pictures := s.seen.pictures + n } }
  { h with
    effect := fun e => do
      if let .work (.ask serial _ (.render ..) _) := e then App.modifyRef asked (serial :: ·)
      let r ← h.effect e
      if let some r := r then count r.answers
      return r
    arrived := do
      let late ← h.arrived
      if let some (_, some r) := late then count r.answers
      return late }

/-- Red, green, blue and alpha of a picture whose bytes may begin with blue. -/
def rgba (b : ByteArray) (blue : Bool) : ByteArray :=
  if !blue then b
  else b.size.fold (init := ByteArray.emptyWithCapacity b.size) fun i _ out =>
    out.push ((b[match i % 4 with | 0 => i + 2 | 2 => i - 2 | _ => i]?).getD 0)

/-- The run: the exit code of this program. -/
def run (dir : System.FilePath) (file : String) : IO UInt32 := do
  let fonts ← match LeanGtk.Driver.bundledFonts fun f => DisplayMac.font f.ctorIdx.toUInt8 with
    | .error e => IO.eprintln s!"smoke: the linked fonts: {e}"; return 3
    | .ok fonts => pure fonts
  IO.FS.createDirAll dir
  let script ← IO.mkRef ({} : Script)
  let asked ← IO.mkRef []
  let stats ← IO.mkRef (none : Option LeanGtk.Mac.Loop.Stats)
  let base ← DisplayMac.backend
  let ctx ← Ctx.new { base with window := window base script } { args := [file], toolkit := .leanGtk }
  let host : Gui.WindowHost := fun fonts handlers prog config => do
    let s ← Gui.Host.runMac fonts (counting handlers asked script) prog config (checkFrames := true)
    App.setRef stats (some s)
    return s.code
  -- Without a window a ring does nothing: here, and after the end.
  base.ring
  let begin ← IO.monoNanosNow
  let code ← ctx.run do
    match ← Gui.start [file] Gui.macSetup with
    | .error code => return code
    | .ok r => r.show (r.fonts fonts) (host := host)
  base.ring
  let time := ((← IO.monoNanosNow) - begin) / 1000000
  let s ← script.get
  let refusals := (← ctx.state.get).mon.refusals
  if let some (w, h, b, blue) := s.seen.picture then
    IO.FS.writeBinFile (dir / "window.png") (LeanPdf.Shell.Views.Raster.pngBytes { w, h, data := rgba b blue })
  IO.println s!"run:                    {time} ms, exit code {code}"
  IO.println s!"frames:                 {s.seen.frames}, {s.seen.surfaces} of them through a shared surface"
  let refused ← match ← stats.get with
    | none => IO.println "lean-gtk:               no statistics, the loop ended with an error"; pure 1
    | some t =>
      IO.println s!"lean-gtk:               {t.frames} frames, {t.checked} read back and equal, \
        {t.reused} in a surface used before, {t.refused} commands refused"
      if let some e := t.refusal then IO.println s!"  the first of them:    {e}"
      pure (t.refused + (t.frames - t.checked))
  IO.println s!"pictures of pages:      {s.seen.pictures}"
  IO.println s!"clipboard, op and size: {s.seen.transfers}"
  IO.println s!"records of the shim:    {s.seen.tags}"
  IO.println s!"content, points:        {s.seen.size.1 / 64} x {s.seen.size.2 / 64}"
  IO.println s!"titles:                 {s.seen.titles}"
  IO.println s!"rows of the menu bar:   {s.seen.menus.2.size}"
  IO.println s!"names for VoiceOver:    {s.seen.names}"
  IO.println s!"shapes of the pointer:  {s.seen.shapes}"
  IO.println s!"full screen, the shim:  {s.seen.full}"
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

/-- **The inputs of `--feel`**: what is given first, and then the input with each number. 120 a second.

The five steps of the zoom lead from the first zoom, if that is between 75 and 99 %, to 300 %; the log's line `status` says where it was.

* `fit`, `scroll`, `diagonal`: two fingers on the trackpad, 120 records down and 120 up, 12 points each: at the first zoom, at
  300 %, there along both axes.
* `pinch`: 120 records that enlarge by 1.5 % each and 120 that go back, each way a gesture.
* `select`: the button goes down over the text at 300 % and the pointer goes up and down over most of the window, a
  way in half a second.
* `selected`: all text is selected, then as `scroll`. -/
def feel (scene : String) (s : Seen) : Option (List ByteArray × (Nat → ByteArray)) :=
  -- The record of the flags says that the command key is up again: with it, the wheel zooms.
  let zoom := (List.replicate 5 (key 24 "+" command)).flatten ++ [record 16 (code := 55)]
  let (w, h) : Int × Int := (s.size.1, s.size.2)
  let fingers (across : Bool) (n : Nat) : ByteArray :=
    let d : Int := if n / 120 % 2 == 0 then -64 * 12 else 64 * 12
    record 13 (x := w * 3 / 5) (y := h / 2) (dx := if across then d else 0) (dy := d) (precise := 1)
  match scene with
  | "fit" => some ([], fingers false)
  | "scroll" => some (zoom, fingers false)
  | "diagonal" => some (zoom, fingers true)
  | "pinch" => some ([], fun n =>
    let k := n % 120
    record 22 (code := if k == 0 then 1 else if k == 119 then 8 else 4) (x := w * 3 / 5) (y := h / 2)
      (dx := if k == 0 || k == 119 then 0 else if n / 120 % 2 == 0 then 983 else -968))
  | "select" => some (zoom, fun n =>
    let k : Int := (n % 120 : Nat)
    let way := if k < 60 then k else 120 - k
    record (if n == 0 then 11 else if n + 1 == WindowTimes.notches then 12 else 10)
      (x := w * (35 + way / 2) / 100) (y := h * (15 + way * 7 / 6) / 100))
  | "selected" => some (zoom ++ key 0 "a" command ++ [record 16 (code := 55)], fingers false)
  | _ => none

/-- `--scroll` and `--pages` (`WindowTimes.lean`), and `--feel` with a scene. A notch is 90 points of a trackpad, about what one is on Linux. -/
def times (scroll : Bool) (log : System.FilePath) (file : String) (scene : String := "") : IO UInt32 := do
  if scene != "" && (feel scene {}).isNone then
    IO.eprintln "scenes: fit, scroll, diagonal, pinch, select, selected"
    return 2
  let .ok fonts := LeanGtk.Driver.bundledFonts fun f => DisplayMac.font f.ctorIdx.toUInt8 | return 3
  let base ← DisplayMac.backend
  let points ← IO.mkRef (0, 0)
  let status ← IO.mkRef ""
  let counts ← IO.mkRef ""
  let host : Gui.WindowHost := fun fonts handlers prog config => do
    let s ← Gui.Host.runMac fonts handlers prog config
    App.setRef counts s!"merged\t{s.merged}\nunchanged\t{s.unchanged}"
    return s.code
  WindowTimes.run scroll log file base Gui.macSetup host fonts (every := if scene == "" then WindowTimes.gap else 8333333)
    (more := do if scene == "" then return [] else return ["status\t" ++ (← status.get), ← counts.get]) fun meter => fun
    | .macNext ms => do
      let seen : Seen := { size := ← points.get }
      let played := feel scene seen
      let inputs : WindowTimes.Inputs :=
        { enter := enter seen, wheel := fun down => wheel (if down then 90 else -90) seen, close := record 4 }
      let inputs := { inputs with before := (played.map (·.1)).getD [], step := played.map (·.2) }
      let r ← WindowTimes.next meter inputs
        (ms.toNat * 1000000) fun ns => base.window (.macNext ((ns + 999999) / 1000000).toUInt64.toUInt32)
      if let some r := r then
        if word r 0 == 1 then
          points.set (word r 16, word r 20)
          meter.modify ({ · with size := (word r 16 * word r 32 / 4096, word r 20 * word r 32 / 4096, word r 32 * 100 / 64) })
      return r
    | .macPresent w h pixels => do
      let _ : Unit ← base.window (.macPresent w h pixels)
      WindowTimes.shown meter
    | .macSurfaceShow slot => do
      let code : UInt32 ← base.window (.macSurfaceShow slot)
      if code == 0 then WindowTimes.shown meter
      return code
    | .macAccessibility revision rows => do
      let _ : Unit ← base.window (.macAccessibility revision rows)
      if let some t := rows.findSome? fun (_, a, b) => [a, b].find? fun t => (t.splitOn "% (").length > 1 then status.set t
    | c => base.window c

end GuiTests.MacSmoke

/-- Entry point. It ends the process at once, as the viewer does. A run that hangs is ended after three
minutes. -/
def main (args : List String) : IO UInt32 := do
  let go (seconds : UInt32) (act : IO UInt32) : IO UInt32 := do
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
  | ["--scroll", log, file] => go 180 (GuiTests.MacSmoke.times true log file)
  | ["--pages", log, file] => go 900 (GuiTests.MacSmoke.times false log file)
  | ["--feel", scene, log, file] => go 180 (GuiTests.MacSmoke.times true log file scene)
  | [dir, file] => go 180 (GuiTests.MacSmoke.run dir file)
  | _ => IO.eprintln "usage: LeanPdfGtkSmoke OUT-DIR FILE.pdf\n       LeanPdfGtkSmoke --scroll|--pages LOG FILE.pdf\n       LeanPdfGtkSmoke --feel SCENE LOG FILE.pdf"; return 2
