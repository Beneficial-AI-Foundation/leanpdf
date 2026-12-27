import LeanPdf.Shell.Gui.Main
import LeanGtk.Backend.Win.Loop

/-!
# lean-gtk's Win32 host as an `App` program (task 30.17a)

Phase 30, Decision D30 (1) of the ledger; `SRC/DOC/gtk-shell-design.md` §3, §4.3 and Appendix A. What
`Host.lean` does for X11 and `HostMac.lean` for macOS: lean-gtk's loop for Windows (`Win.Loop`) runs over our
operations, and every call of the window is an `Op.window`, which the monitor checks. It is a module of its
own, so no other viewer has anything of it.

**Threads.** The shim runs the window on a thread of its own, so the program is an ordinary one: Lean's main
thread runs `main`, this loop, and nothing of Windows. When the loop ends, also by an error, its cleanup
closes the window, which ends that thread; then `Gui.main` stops the worker and leaves with the exit code.

**No late answers** (`Jobs.Ops.arrived`), for the reason in `HostMac.lean`: the program's own timer fetches
what the worker answers, so nothing has to end a wait from outside, and the shim's `wake` is not bound.

**What the window has here.** Title, bounds and full screen, input, input methods, frames, the clipboard, and
the tree for screen readers, which is made from the first question on. A tree that lean-gtk cannot make (a
name with a zero character) does not end the run here, as it would on macOS: there is none then
(`Stats.treeless`).

**What it has not.**

* `files`: the shim always lets files be dropped on the window. We have no call for their names before task
  30.17b, so the host answers that they are gone, and lean-gtk counts the drop as refused; asking would end
  the run.
* `dialog`, and our own chooser of files (`winHandlers`): not built before task 30.17b, and the window says so.
* `appearance`: off, as on macOS: the colours of our bars are fixed and light (`Chrome/Look.lean`).
* `pointer`: our operations have no call for the shape, so it stays the arrow.
-/

namespace LeanPdf.Shell.Gui.Host

open LeanPdf.Shell.Effect
open LeanGtk (Program LayoutFonts)

variable {σ μ ε ρ : Type}

/-- The state of the loop. The host keeps the last one, for the cleanup after an error. -/
abbrev WinState (σ μ ε ρ : Type) := LeanGtk.Win.Loop.State σ μ ε ρ μ .default

variable {S : Type}

/-- A coordinate as the shim reads it, a number with a sign in 32 bits. -/
def winCoordinate (x : Int) : UInt32 := (Int32.ofInt x).toUInt32

#guard winCoordinate (-1) == 0xffffffff && winCoordinate 7 == 7

/-- lean-gtk's Win32 operations on ours. -/
def win : LeanGtk.Win.Loop.Ops (Host μ ε ρ S) μ ε ρ μ where
  now := ask (.window .winNow)
  openWindow w h title := ask (.window (.winOpen w h title))
  configure s := ask (.window (.winConfigure s.title s.least.1 s.least.2 s.most.1 s.most.2 s.full))
  closeWindow := ask (.window .winClose)
  next ns := ask (.window (.winNext ns))
  present w h row rows := ask (.window (.winPresent w h row rows))
  readback w h := ask (.window (.winReadback w h))
  copy units deadline := ask (.window (.winCopy units deadline))
  paste most := ask (.window (.winPaste most))
  files _ := pure none
  dialog serial d deadline := ask (.window (.winDialog serial (LeanGtk.Win.Dialog.mode d.mode) d.title deadline))
  chosen := return (← ask (.window .winChosen) : Option NativeChoice).map (·.reply)
  appearance := ask (.window .winAppearance)
  ime a := ask (.window (.winIme a.serial (winCoordinate a.caret.x0) (winCoordinate a.caret.y0)
    (winCoordinate a.caret.x1) (winCoordinate a.caret.y1)))
  publish revision rows := ask (.window (.winPublish revision rows))
  request := ask (.window .winRequest)
  jobs := jobs

/-- One turn of the loop, from the state that is kept. -/
def winTurn : Unit → Host μ ε ρ (WinState σ μ ε ρ) (Sum LeanGtk.Win.Loop.Stats Unit) := fun _ => do
  match ← checked (← LeanGtk.Win.Loop.perform win (← getThe (WinState σ μ ε ρ))) with
  | .inl stats => return .inl stats
  | .inr next => set next; return .inr ()

/-- lean-gtk's configuration for Windows from that of the other hosts. The scale of the monitor comes with the
window; a scale that was asked for has no effect here. -/
def winConfig (fonts : LayoutFonts .default) (cfg : LeanGtk.Driver.Config) (checkFrames : Bool) :
    LeanGtk.Win.Loop.Config μ .default :=
  { backend := { fonts, background := cfg.background, applicationName := cfg.applicationName }
    size := cfg.size, stopAfter := cfg.stopAfter, checkFrames }

/-- The most characters of a window's title, as `macTitleMax`: lean-gtk ends the run for a title of more than
4096 bytes (`Win.Loop.Settings.of`), and a character has at most four. -/
def winTitleMax : Nat := 1000

/-- The program with titles that the window takes. It sends none with a zero character. -/
def winTitles (p : Program σ μ ε ρ) : Program σ μ ε ρ :=
  { p with scene := fun s =>
      let scene := p.scene s
      { scene with title := (scene.title.take winTitleMax).toString } }

/-- **The Windows host of the program `p`** as one program of the effect layer: it opens the window and returns
when the program ends. `checkFrames` reads every frame back and compares it, for tests. -/
def runWin (fonts : LayoutFonts .default) (h : Handlers μ ε ρ) (p : Program σ μ ε ρ)
    (cfg : LeanGtk.Driver.Config) (checkFrames : Bool := false) : App LeanGtk.Win.Loop.Stats :=
  match LeanGtk.Win.Loop.start (τ := μ) (winTitles p) (winConfig fonts cfg checkFrames) .ordinary with
  | .error e => .throw (.userError (toString e))
  | .ok s => Host.toApp h s do
    tryFinally (drive winTurn turns ()) do
      LeanGtk.Win.Loop.cleanup win (← getThe (WinState σ μ ε ρ))

end LeanPdf.Shell.Gui.Host

namespace LeanPdf.Shell.Gui

/-- The answer to an effect that the viewer for Windows does not have before task 30.17b: the chooser of files
says so in place of a folder. Our chooser knows only paths that begin with `/`. -/
def winMissing : Fx → Option Reply
  | .chooser (.start save _) =>
    let what := if save then "choosing where to save" else "choosing a file (name one on the command line)"
    some (.chooser (.listed "" (.error (notBuiltText what "30.17b"))))
  | _ => none

/-- The session's handlers without what is missing here. -/
def winHandlers (h : Host.Handlers Msg Fx Reply) : Host.Handlers Msg Fx Reply :=
  { h with effect := fun e => match winMissing e with
      | some r => return some r
      | none => h.effect e }

/-- The window on Windows. -/
def winHost : WindowHost := fun fonts handlers prog config =>
  return (← Host.runWin fonts (winHandlers handlers) prog config).code

/-- How the viewer runs on Windows: the keys of the other systems, and no dropped files before task 30.17b. -/
def winSetup : Setup := { takesDrops := false }

end LeanPdf.Shell.Gui
