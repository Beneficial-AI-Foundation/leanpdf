import LeanPdf.Shell.Gui.Test.Corpus

/-!
# How long the lean-gtk viewer takes in a window of macOS and of Windows (task 30.21)

Phase 30, Decision D30 (9); the method and the numbers are in `SRC/DOC/viewer-baseline.md`, "The new viewer beside
the existing ones (30.21)". Test-only, never shipped. `MacSmoke.lean` and `WinSmoke.lean` have the two ways to run:

    LeanPdfGtkSmoke --scroll LOG FILE.pdf        viewer-gtk-win-smoke --scroll LOG FILE.pdf
    LeanPdfGtkSmoke --pages LOG FILE.pdf         viewer-gtk-win-smoke --pages LOG FILE.pdf

Both run the viewer unchanged, with its real host, monitor and worker, in a real window. `SRC/TOOLS/gui-times.py`
starts them, reads the log and the memory, and makes the tables.

`--scroll` is `FrameTimes.lean` for these systems. When the first pages are drawn and the window has rested, the wheel
is turned by records in lean-gtk's own layout, as in the smoke runs: `notches` of them, `gap` apart, 15 down and 15 up,
so that no new page comes. A line for each frame, in ns:

* `frame WOKE SHOWN INPUT`: the end of the last wait that blocked, or of the frame before if there was none since;
  the return of the call that gave the picture to the system; when the first notch was given that it shows, 0 if none.
  What the system then does with the picture (its compositor, the screen) is not in it.

`LeanPdfGtkSmoke --feel SCENE LOG FILE.pdf` gives other inputs than the wheel, 120 a second as a trackpad does
(`MacSmoke.feel`): scrolling at 300 %, a pinch, a selection that is dragged. The log is that of `--scroll`, with a line `status`
and lean-gtk's counts: `merged`, inputs that it took together with the next one, and `unchanged`, frames that were not shown because no
pixel was another one.

`--pages` is the corpus pass of `Gui/Test/Corpus.lean` with its log. The memory is 0 there: `gui-times.py` reads it.
Both logs also have `window W H SCALE`, as the window's code told it last: pixels, and the scale in percent.
-/

namespace GuiTests.WindowTimes

open LeanPdf.Shell LeanPdf.Shell.Run LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui.Test

/-- The notches of a run. -/
def notches : Nat := 1200

/-- The time between two of them, ns: that of the runs on Linux. -/
def gap : Nat := 17000000

/-- How long the window rests before the first notch and after the last, ns. -/
def rest : Nat := 1500000000

/-- A frame, as the log has it. -/
structure Frame where
  /-- The wake-up of its turn. -/
  woke : Nat
  /-- When the system had it. -/
  shown : Nat
  /-- When its first notch was given; 0: it has none. -/
  input : Nat

/-- What was seen. -/
structure Meter where
  /-- The wheel is turned. -/
  scroll : Bool
  /-- When the wait ended last that blocked, or the last frame, ns. -/
  woke : Nat := 0
  /-- When the last wait ended. -/
  turned : Nat := 0
  /-- The longest time between two waits. -/
  longest : Nat := 0
  /-- How many were longer than 5 s. -/
  long : Nat := 0
  /-- When the first notch was given that no frame has shown; 0: none. -/
  input : Nat := 0
  /-- Notches that were given. -/
  given : Nat := 0
  /-- When the first was given. -/
  begun : Nat := 0
  /-- The pointer came to the window. -/
  entered : Bool := false
  /-- How many of `Inputs.before` were given. -/
  prepared : Nat := 0
  /-- The time between two inputs, ns. -/
  every : Nat := gap
  /-- The request to close was given. -/
  closing : Bool := false
  /-- The frames. -/
  frames : Array Frame := #[]
  /-- The size of the window in pixels, and its scale in percent. -/
  size : Nat × Nat × Nat := (0, 0, 0)

/-- What a system calls the inputs that are played. -/
structure Inputs where
  /-- The pointer comes to the middle of the window. -/
  enter : ByteArray
  /-- A notch down the document, or up. -/
  wheel : Bool → ByteArray
  /-- The request to close. -/
  close : ByteArray
  /-- What is given before the inputs that are measured. The window rests after it. -/
  before : List ByteArray := []
  /-- The inputs that are measured, if they are not the notches: the first has the number 0. -/
  step : Option (Nat → ByteArray) := none

/-- **The next move** at the time `now`: the record to give at once, or how long nothing is to be given, ns. -/
def Meter.move (m : Meter) (i : Inputs) (now : Nat) : Except Nat (ByteArray × Meter) :=
  let last := (m.frames.back?.map (·.shown)).getD 0
  let quiet := if last + rest ≤ now then 0 else last + rest - now
  if !m.scroll || m.closing || m.frames.isEmpty then .error rest
  else if m.given == 0 && quiet != 0 && (m.prepared == 0 || i.before.length ≤ m.prepared) then .error quiet
  else if !m.entered then .ok (i.enter, { m with entered := true })
  else if let some r := i.before[m.prepared]? then .ok (r, { m with prepared := m.prepared + 1 })
  else if m.given < notches then
    let due := if m.given == 0 then now else m.begun + m.given * m.every
    if now < due then .error (due - now)
    else .ok ((i.step.map (· m.given)).getD (i.wheel (m.given / 15 % 2 == 0)), { m with
      given := m.given + 1, begun := if m.given == 0 then now else m.begun, input := if m.input == 0 then now else m.input })
  else if quiet != 0 then .error quiet
  else .ok (i.close, { m with closing := true })

/-- The wait of the program for at most `most` ns, with the inputs played into it. `wait` is that of the system. -/
def next (meter : IO.Ref Meter) (inputs : Inputs) (most : Nat) (wait : Nat → IO (Option ByteArray)) :
    IO (Option ByteArray) := do
  let now ← IO.monoNanosNow
  meter.modify fun m => if m.turned == 0 then m else
    { m with longest := max m.longest (now - m.turned), long := m.long + if m.turned + 5000000000 < now then 1 else 0 }
  let answer ← match (← meter.get).move inputs now with
    | .ok (r, m) => meter.set m; pure (some r)
    | .error pause => do
      let r ← wait (min most pause)
      let after ← IO.monoNanosNow
      if now + 100000 ≤ after then meter.modify ({ · with woke := after })
      match r with
      | some r => pure (some r)
      | none => match (← meter.get).move inputs after with
        | .ok (r, m) => meter.set m; pure (some r)
        | .error _ => pure none
  let turned ← IO.monoNanosNow
  meter.modify ({ · with turned })
  return answer

/-- A frame was given to the system. -/
def shown (meter : IO.Ref Meter) : IO Unit := do
  let now ← IO.monoNanosNow
  meter.modify fun m =>
    { m with frames := m.frames.push { woke := if m.woke == 0 then now else m.woke, shown := now, input := m.input }, woke := now, input := 0 }

/-- **One run**: `window` gives the calls of the window with the meter around them, `host` opens it. -/
def run (scroll : Bool) (log : System.FilePath) (file : String) (base : Backend) (setup : Gui.Setup)
    (host : Gui.WindowHost) (fonts : LeanGtk.LayoutFonts .default)
    (window : IO.Ref Meter → (c : WindowCall) → IO c.Result) (every : Nat := gap)
    (more : IO (List String) := pure []) : IO UInt32 := do
  let meter ← IO.mkRef { scroll, every }
  let ctx ← Ctx.new { base with window := window meter } { args := [file], toolkit := .leanGtk }
  let trace ← IO.mkRef { since := ← IO.monoNanosNow }
  let code ← ctx.run do
    match ← Gui.start [file] setup with
    | .error code => return code
    | .ok r =>
      if scroll then r.show (r.fonts fonts) (host := host)
      else
        let own := r.fonts fonts
        r.show own (Corpus.answered r.session trace false) (Corpus.driven (Gui.program { r.opts with fonts := some own } r.first))
          (host := host)
  let m ← meter.get
  let refused := (← ctx.state.get).live.mon.refusals
  let (w, h, scale) := m.size
  let lines := (← trace.get).lines.reverse ++
    (if scroll then m.frames.toList.map fun f => s!"frame\t{f.woke}\t{f.shown}\t{f.input}" else []) ++
    (← more) ++ [s!"window\t{w}\t{h}\t{scale}"] ++ Corpus.ending m.longest m.long 0 0 refused code
  IO.FS.writeFile log ("\n".intercalate lines ++ "\n")
  return if scroll && m.given < notches then 1 else code

end GuiTests.WindowTimes
