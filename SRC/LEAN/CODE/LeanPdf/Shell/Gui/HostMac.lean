import LeanPdf.Shell.Gui.Main
import LeanGtk.Backend.Mac.Loop

/-!
# lean-gtk's AppKit host as an `App` program (task 30.16a)

Phase 30, Decision D30 (1) of the ledger; `SRC/DOC/gtk-shell-design.md` §3, §4.2 and Appendix A. What
`Host.lean` does for X11: lean-gtk's loop for macOS (`Mac.Loop`) runs over our operations, and every call of
the window is an `Op.window`, which the monitor checks. It is a module of its own, so the viewer for Linux
has nothing of it.

**No late answers** (`Jobs.Ops.arrived`). The loop waits for as long as nothing is due, and what the worker
answers is fetched by the program's own timer (`Options.route`), which is due every 15 ms while a request is
open. So nothing has to end a wait from outside, and the shim's `wake` is not bound.

**What the window has here.** Title and bounds, input, frames through shared surfaces, the clipboard, and the
shim's own first menu with About, Hide and Quit (⌘Q asks the program, as the red button does). What lean-gtk
offers beyond this stays out until task 30.16b, because our operations have no call for it: full screen,
dropped and opened files, input methods, the shapes of the pointer, the message for About. Without a call
lean-gtk counts a request for full screen as refused, refuses a drop while it is over the window, takes the
characters that a key brings, and leaves the arrow. Two services have their calls and stay off:

* `appearance`: the colours of our bars are fixed and light (`Chrome/Look.lean`), and lean-gtk's own fields
  would follow a dark system beside them.
* `accessibility`: lean-gtk ends the run when a name has a zero character (`Mac/Ax.lean`, `text`), and a
  document can have such a title in its outline.
-/

namespace LeanPdf.Shell.Gui.Host

open LeanPdf.Shell.Effect
open LeanGtk (Program LayoutFonts)

variable {σ μ ε ρ : Type}

/-- The state of the loop. The host keeps the last one, for the cleanup after an error. -/
abbrev MacState (σ μ ε ρ : Type) := LeanGtk.Mac.Loop.State σ μ ε ρ μ .default

variable {S : Type}

/-- lean-gtk's AppKit operations on ours. -/
def mac : LeanGtk.Mac.Loop.Ops (Host μ ε ρ S) μ ε ρ μ where
  now := ask (.window .macNow)
  openWindow w h title := ask (.window (.macOpen w h title))
  closeWindow := ask (.window .macClose)
  configure s := ask (.window (.macConfigure s.title s.least.1 s.least.2 s.most.1 s.most.2))
  next ms := ask (.window (.macNext ms))
  present w h pixels := ask (.window (.macPresent w h pixels))
  readback w h budget := ask (.window (.macReadback w h budget))
  jobs := jobs

/-- The surfaces that the window server shares with us. -/
def macSurfaces : LeanGtk.Mac.Surfaces.Ops (Host μ ε ρ S) where
  inUse := ask (.window .macSurfacesInUse)
  create slot w h := ask (.window (.macSurfaceCreate slot w h))
  write slot row rows := ask (.window (.macSurfaceWrite slot row rows))
  assign slot := ask (.window (.macSurfaceShow slot))
  clear := ask (.window .macSurfacesClear)

/-- Menu bar and appearance. -/
def macService : LeanGtk.Mac.Service.Request → Host μ ε ρ S ByteArray :=
  LeanGtk.Mac.Service.send fun revision rows => ask (.window (.macService revision rows))

/-- The clipboard. A chosen file would come with the same answer (`NativeChoice.path`); the monitor has its
grant from there. -/
def macTransfer : LeanGtk.Mac.Service.TransferCall → UInt32 → Host μ ε ρ S ByteArray :=
  LeanGtk.Mac.Service.transfer fun op serial expiry data cap =>
    return (← ask (.window (.macTransfer op serial expiry data cap)) : NativeChoice).reply

/-- The accessibility tree. -/
def macTree (revision : UInt64) (rows : LeanGtk.Mac.Ax.Rows) : Host μ ε ρ S Unit :=
  ask (.window (.macAccessibility revision rows))

/-- What of lean-gtk's services the viewer uses (module doc). -/
def macServices : LeanGtk.Mac.Service.Config σ μ := { pasteboard := true }

/-- One turn of the loop, from the state that is kept. -/
def macTurn : Unit → Host μ ε ρ (MacState σ μ ε ρ) (Sum LeanGtk.Mac.Loop.Stats Unit) := fun _ => do
  match ← checked (← LeanGtk.Mac.Loop.perform mac (← getThe (MacState σ μ ε ρ))
      (some macService) (some macTransfer) (some macTree) (some macSurfaces)) with
  | .inl stats => return .inl stats
  | .inr next => set next; return .inr ()

/-- lean-gtk's configuration for macOS from that of the other hosts. The scale of the screen comes with the
window; a scale that was asked for has no effect here. -/
def macConfig (fonts : LayoutFonts .default) (cfg : LeanGtk.Driver.Config) (checkFrames : Bool) :
    LeanGtk.Mac.Loop.Config μ .default :=
  { backend := { fonts, background := cfg.background, applicationName := cfg.applicationName }
    size := cfg.size, stopAfter := cfg.stopAfter, checkFrames }

/-- The most characters of a window's title. A document can bring 500 for its title and 500 for a page label
(`Links.maxTitle`), and with the rest of the line these can just pass lean-gtk's limit. -/
def macTitleMax : Nat := 1000

/-- The program with titles that the window takes: lean-gtk ends the run for one of more than 4096 bytes
(`Mac.Loop.Settings.of`), and a character has at most four. The program sends none with a zero character. -/
def shortTitles (p : Program σ μ ε ρ) : Program σ μ ε ρ :=
  { p with scene := fun s =>
      let scene := p.scene s
      { scene with title := (scene.title.take macTitleMax).toString } }

/-- **The macOS host of the program `p`** as one program of the effect layer: it opens the window and returns
when the program ends. `checkFrames` reads every frame back and compares it, for tests. -/
def runMac (fonts : LayoutFonts .default) (h : Handlers μ ε ρ) (p : Program σ μ ε ρ)
    (cfg : LeanGtk.Driver.Config) (checkFrames : Bool := false) : App LeanGtk.Mac.Loop.Stats :=
  match LeanGtk.Mac.Loop.start (τ := μ) (shortTitles p) (macConfig fonts cfg checkFrames) .ordinary macServices with
  | .error e => .throw (.userError (toString e))
  | .ok s => Host.toApp h s do
    tryFinally (drive macTurn turns ()) do
      LeanGtk.Mac.Loop.cleanup mac (← getThe (MacState σ μ ε ρ))

end LeanPdf.Shell.Gui.Host

namespace LeanPdf.Shell.Gui

/-- The window on macOS. -/
def macHost : WindowHost := fun fonts handlers prog config =>
  return (← Host.runMac fonts handlers prog config).code

/-- How the viewer runs on macOS: ⌘ in place of Ctrl, the button order of the system, the pixels of the
trackpad. -/
def macSetup : Setup := { platform := .aqua }

end LeanPdf.Shell.Gui
