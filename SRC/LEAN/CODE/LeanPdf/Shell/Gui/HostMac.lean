import LeanPdf.Shell.Gui.Main
import LeanPdf.Shell.Gui.Chrome.System
import LeanGtk.Backend.Mac.Loop

/-!
# lean-gtk's AppKit host as an `App` program (tasks 30.16a, 30.16b)

Phase 30, Decision D30 (1) of the ledger; `SRC/DOC/gtk-shell-design.md` §3, §4.2 and Appendix A. What
`Host.lean` does for X11: lean-gtk's loop for macOS (`Mac.Loop`) runs over our operations, and every call of
the window is an `Op.window`, which the monitor checks. It is a module of its own, so the viewer for Linux
has nothing of it.

**Late answers** (`Jobs.Ops.arrived`). The loop waits for as long as nothing is due. When the worker has answered,
the interpreter calls the shim's `lgtk_mac_wake` (`Run.Backend.ring`), which ends this wait or the next one, and the
loop asks for the late answer after every wait.

**What the window has here.** Title and bounds, input, frames through shared surfaces, the clipboard, full screen,
the shapes of the pointer, input methods, and from the system: the menus (`Chrome/System.lean`), the application menu
with our About, the Open and Save panels (`Files/Panel.lean`), files dropped on the window, and the names for
VoiceOver (`plainNames`), and whether it is dark (`appearance`: once after the first frame, then with each change; the
window is light until then). Files that are opened with the viewer in the Finder or the Dock are told to the
program, one message for each, after the first frame at the earliest (`Files/Panel.lean`, `openedOutside`).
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
  dragAnswer := some fun takes => ask (.window (.macDragAnswer takes))
  fullScreen := some fun on => ask (.window (.macFullScreen on))
  ime := some fun a =>
    let at' (n : Int) : UInt32 := (Int32.ofInt n).toUInt32
    ask (.window (.macIme a.serial (at' a.caret.x0) (at' a.caret.y0) (at' a.caret.x1) (at' a.caret.y1)))
  -- A shape that cannot be shown is no reason to end the run: lean-gtk counts it.
  pointer := some fun shape => tryCatch (do ask (.window (.macPointer (LeanGtk.Mac.Pointer.number shape))); return true)
    fun _ => return false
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

/-- The clipboard, the panels, and the names of files. A chosen file comes with the same answer (`NativeChoice.path`), and
dropped ones too (`NativeDrop.paths`); the monitor has its grants from there, and lean-gtk reads the same names out
of the reply. -/
def macTransfer : LeanGtk.Mac.Service.TransferCall → UInt32 → Host μ ε ρ S ByteArray :=
  fun call cap => match call with
    | .files serial => return (← ask (.window (.macFiles serial cap)) : NativeDrop).reply
    | call => LeanGtk.Mac.Service.transfer (fun op serial expiry data cap =>
        return (← ask (.window (.macTransfer op serial expiry data cap)) : NativeChoice).reply) call cap

/-- The accessibility tree. -/
def macTree (revision : UInt64) (rows : LeanGtk.Mac.Ax.Rows) : Host μ ε ρ S Unit :=
  ask (.window (.macAccessibility revision rows))

/-- What lean-gtk says about a panel, in the words of the files. -/
def panelAnswer : LeanGtk.Mac.Panels.Completion → Msg
  | .selected g => .files (.panel g.dialog.id (.chosen g.path (g.dialog.mode == .saveFile)))
  | .cancelled d => .files (.panel d.id .cancelled)
  | .failed d => .files (.panel d.id .failed)

/-- What of lean-gtk's services the viewer uses (module doc). -/
def macServices : LeanGtk.Mac.Service.Config State Msg :=
  { menu := some Chrome.systemMenus, pasteboard := true, accessibility := true, appearance := true
    panel := some panelAnswer
    about := some (.command .about)
    opened := some fun file => .files (.openedOutside file.path) }

/-- **Whether input that waited may be merged.** While a frame is built, lean-gtk takes the pointer moves that wait as the
last of them, which is right for scrolling, a pinch and a selection. A stroke needs every place: with the Draw tool, and
as long as a stroke is drawn, the pointer is a cross (`Shape.lean`), and nothing else has that shape. -/
def macMerges (shape : LeanGtk.PointerShape) : Bool := shape != .crosshair

/-- The operations with input that comes one by one: lean-gtk looks for more input behind a record with a wait of 0 ms
(`Mac.Loop.State.read`), and is told that there is none. That record then comes with the next wait. A wait for the
first record must be longer than 0 here (`macTurn`). -/
def macSingle : LeanGtk.Mac.Loop.Ops (Host μ ε ρ S) μ ε ρ μ :=
  { mac with next := fun ms => if ms == 0 then return none else mac.next ms }

/-- One turn of the loop, from the state that is kept. -/
def macTurn : Unit → Host μ ε ρ (MacState σ μ ε ρ) (Sum LeanGtk.Mac.Loop.Stats Unit) := fun _ => do
  let s ← getThe (MacState σ μ ε ρ)
  let poll ms resume := if macMerges s.pointer.wish then s.wait mac ms resume else s.wait macSingle (max ms 1) resume
  match ← checked (← LeanGtk.Mac.Loop.performWith poll mac s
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

/-- A text without the character that ends a text in C. -/
def noZero (s : String) : String := if s.contains '\x00' then s.map fun c => if c == '\x00' then ' ' else c else s

#guard noZero "a\x00b" == "a b" && noZero "é" == "é"

/-- **A node with names that the system can read out**: lean-gtk ends the run for one with a zero character
(`Mac/Ax.lean`, `text`), and names come from documents: titles, labels, files. Only the names change, not the keys. -/
def plainNames (n : LeanGtk.Node μ) : LeanGtk.Node μ :=
  { n with
    props := { n.props with
      text := noZero n.props.text, label := noZero n.props.label
      accessibilityLabel := n.props.accessibilityLabel.map noZero
      accessibilityValue := n.props.accessibilityValue.map noZero }
    children := n.children.attach.map fun c => plainNames c.val }
termination_by sizeOf n
decreasing_by
  have h := Array.sizeOf_lt_of_mem c.property
  cases n
  simp at h ⊢
  omega

/-- The program with titles that the window takes: lean-gtk ends the run for one of more than 4096 bytes
(`Mac.Loop.Settings.of`), and a character has at most four. The program sends none with a zero character. -/
def macTexts (p : Program σ μ ε ρ) : Program σ μ ε ρ :=
  { p with scene := fun s =>
      let scene := p.scene s
      { scene with title := noZero (scene.title.take macTitleMax).toString, content := scene.content.mapNodes plainNames } }

/-- **The macOS host of the program `p`** as one program of the effect layer: it opens the window and returns
when the program ends. `checkFrames` reads every frame back and compares it, for tests. -/
def runMac (fonts : LayoutFonts .default) (h : Handlers Msg ε ρ) (p : Program State Msg ε ρ)
    (cfg : LeanGtk.Driver.Config) (checkFrames : Bool := false) : App LeanGtk.Mac.Loop.Stats :=
  match LeanGtk.Mac.Loop.start (τ := Msg) (macTexts p) (macConfig fonts cfg checkFrames) .ordinary macServices with
  | .error e => .throw (.userError (toString e))
  | .ok s => Host.toApp h s do
    tryFinally (drive macTurn turns ()) do
      LeanGtk.Mac.Loop.cleanup mac (← getThe (MacState State Msg ε ρ))

end LeanPdf.Shell.Gui.Host

namespace LeanPdf.Shell.Gui

/-- The window on macOS. -/
def macHost : WindowHost := fun fonts handlers prog config =>
  return (← Host.runMac fonts handlers prog config).code

/-- How the viewer runs on macOS: ⌘ in place of Ctrl, the button order of the system, the pixels of the
trackpad, the system's panels for files and its menu bar, and no pause between the steps of a scroll. -/
def macSetup : Setup := { platform := .aqua, systemFiles := true, systemMenu := true, pauses := false }

end LeanPdf.Shell.Gui
