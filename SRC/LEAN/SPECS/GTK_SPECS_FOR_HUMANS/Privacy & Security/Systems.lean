import LeanPdf.Shell.Gui.HostMac
import LeanPdf.Shell.Gui.HostWin

/-!
# The three systems of the lean-gtk viewer

For the primary specs about this viewer (tasks 30.19, 30.17c; Decision D30 (4) in progress.md, `SRC/DOC/gtk-shell-design.md`
§9): what is different on Linux, macOS and Windows, so that each spec can speak about all three in the same words. It exists
only with the build option `gtk`.
-/

namespace LeanPdfSpec

open LeanPdf.Shell.Gui

/-- A system that the viewer is built for. -/
inductive System where
  /-- Linux, with the X11 display server. -/
  | linux
  /-- macOS. -/
  | macOS
  /-- Windows. -/
  | windows

/-- How the viewer is set up on the system. -/
def System.setup : System → Setup
  | .linux => {}
  | .macOS => macSetup
  | .windows => winSetup

/-- What runs the viewer in a window of the system. -/
def System.host : System → WindowHost
  | .linux => x11Host
  | .macOS => macHost
  | .windows => winHost

/-- The viewer's program as it runs in that window: on macOS a zero character in a text is a space, on macOS and Windows a
title that is too long for the system is cut. Nothing else is different. -/
def System.program (system : System) (opts : Options) (first : Files.First) : LeanGtk.Program State Msg Fx Reply :=
  match system with
  | .linux => LeanPdf.Shell.Gui.program opts first
  | .macOS => Host.macTexts (LeanPdf.Shell.Gui.program opts first)
  | .windows => Host.winTitles (LeanPdf.Shell.Gui.program opts first)

/-- Whether the system names the files that the user chooses, with its own panels to open and to save and with its own list of
dropped files (`systemFiles`), is a matter of the setup: it does on macOS and Windows and not on Linux, and nothing changes
that while the viewer runs. -/
def SystemNamesFiles : Prop :=
  (System.linux.setup.systemFiles = false ∧ System.macOS.setup.systemFiles = true ∧
    System.windows.setup.systemFiles = true) ∧
  (∀ opts first, (begin opts first).1.opts.systemFiles = opts.systemFiles) ∧
  ∀ s m, (update m s).1.opts.systemFiles = s.opts.systemFiles

end LeanPdfSpec
