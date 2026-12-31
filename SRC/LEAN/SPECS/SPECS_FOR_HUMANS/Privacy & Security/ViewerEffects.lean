import LeanPdf.Shell.Effect.AllOps
import MODELS.Systems

/-!
# Privacy & Security: what the lean-gtk viewer does outside itself

Primary spec (task 30.19; Decision D30 (4) in progress.md, `SRC/DOC/gtk-shell-design.md` §9.2; the VeriApps
Guide's Appendix C.3.1). It speaks about `Gui.main`, the program that the executables run, and composes
`LeanGtk.Spec.window_runtime_footprint` (X11) and `LeanGtk.Spec.host_footprint` (macOS, Windows).
-/

namespace LeanPdfSpec

open LeanPdf.Shell.Effect LeanPdf.Shell.Gui
open LeanGtk (Runtime.Mode Windows.Machine Windows.Output)

/-- The operations that lean-gtk's window loop stands for: the variable `DISPLAY`, the clock, random bytes, the
X credentials at the start, the connection to the display, shared picture memory, the window calls of macOS and
Windows. The viewer's start makes one of these calls itself, on macOS and Windows: how much room the screen has. -/
def ToolkitOp : OpPred := fun _ o => match o with
  | .getEnv k => k = .display
  | .monoNanos | .randomBytes _ | .startupAuthority _ | .displayConnect _ | .displayRead ..
  | .displayWrite .. | .displayWait .. | .displayClose _ | .displayReserve _ | .displayFill ..
  | .displayAttach .. | .window _ => True
  | _ => False

/-- The operations of the viewer's own code. In this order: files and folders; the chooser and the user's answers;
the web browser and the log; the document worker; variables of the fixed list, the terminal and the end of the
process; time and random bytes; the date; memory and tasks inside the process. -/
def OwnOp : OpPred := fun _ o => match o with
  | .cliGrant _ output => output = false
  | .readFile .. | .writeFileAtomic .. | .query .. | .startupFonts _
  | .chooserBegin .. | .chooserEnd | .listDir _ | .windowAnswer _
  | .openUri _ | .filesTouched
  | .workerFound | .workerSpawn _ | .workerSend .. | .workerRecv .. | .workerPoll _ | .workerKill _ | .workerStderr _
  | .getEnv _ | .writeStdout .. | .writeStderr .. | .exit _
  | .monoNanos | .sleep _ | .randomBytes _
  | .currentDate
  | .newRef _ | .getRef _ | .setRef .. | .modifyGetRef .. | .fork .. | .await _ | .poll _
  | @Op.newPromise _ _ | .resolve .. => True
  | _ => False

/-- The question whether the program is x64 code that an emulator runs on another processor. It is allowed only if
`asks`. -/
def EmulatorOp (asks : Prop) : OpPred := fun _ o => match o with
  | .x64Emulated => asks
  | _ => False

/-- The application effects in the output of one turn of lean-gtk's X11 runtime are commands of the program: they
waited in `before`, or the program's reaction to the messages of this turn gave them. -/
def EffectsOfProgram (p : LeanGtk.Program State Msg Fx Reply) {lim : LeanGtk.Limits} (mode : Runtime.Mode Msg)
    (before : Windows.Machine State Msg Fx Reply lim) (out : Windows.Output Msg Fx) : Prop :=
  ∀ x ∈ out.effects, (x.1, LeanGtk.Cmd.app x.2.2) ∈ before.waiting ∨
    LeanGtk.Cmd.app x.2.2 ∈ (LeanGtk.Windows.folded mode p before.state.model out.processed).commands

/--PRIMARY SPEC
This is about the additional viewer built on the lean-gtk window toolkit, on Linux (X11), macOS and Windows.
First part, the same on the three systems: whatever the user, the document and the system do, everything that the running
viewer asks of the outside is on two fixed lists, one for the window toolkit and one for the viewer's own code, and
each request that is carried out was allowed by the capability monitor at that moment. This holds for the whole
program, from its start to its end, with every background task it starts.
The toolkit's list has nothing about other programs or web addresses, and it reads and writes no document. On macOS and
Windows it has the system's panels to open and to save a file, and the names of files that are dropped on the window; on macOS
also of files that are opened with the viewer in the Finder. By the answer of a panel, by a drop, or by a file opened in this way, the system tells the
monitor which file the user has chosen (`chooser_grant_is_selection`).
The viewer's list has no writing of a file except in one step through a permission, no creation of folders, no output
file named on the command line, no reading from the terminal, and nothing of the Tcl/Tk viewer; it has no network
operation, because there is none. On Windows alone the viewer has one more question: whether an emulator runs it.
The viewer's list, and not the toolkit's, has the question for the date and the time of day. The viewer asks it once for each
save of the PDF, into the same file or another one, when it begins to make the new file, so also if the user then answers
Cancel. It writes the answer into the saved file, on each mark that is new or changed. So whoever reads the file can see on
which day and at what time, to the second, the user saved the mark. The time is in UTC: the user's time zone is neither asked
for nor written. The viewer also asks once for each export of the marks to an XFDF file, after the user has chosen the file and
has agreed to replace it if it is there. It writes the answer, in the same form, on every mark in that file: so the file shows
when it was exported, not when each mark was made. If the system does not give the date, the marks are saved or exported
without one. When the viewer asks and what it writes is tested, not proved.
Second part: in each step of the toolkit's runtime the requests that it passes on for the viewer are commands that the
viewer's own code gave; on macOS and Windows they are exactly those in the step's own record of accepted commands.
Trusted: that the interpreter carries out what an operation says and nothing else (on Windows it shows a text for the
terminal in a message box if there is no terminal), the system's window code, and that the viewer for each system starts
with the setup for it. Not proved: that the toolkit's loop around these steps, which on Linux is private code of lean-gtk,
hands the viewer's handler exactly the requests of the step. The first part does not depend on this. The separate document
worker is another program with its own theorems.
(primary-spec)
-/
def viewer_effects_monitored : Prop :=
  ((∀ (system : System) fonts args setup (mc : MonitorConfig) (c : LeanPdf.Shell.Effect.Config),
      App.Reach mc (main fonts args setup system.host) c →
        (∀ e ∈ c.trace, e.OpSat fun β o => ToolkitOp β o ∨ OwnOp β o ∨ EmulatorOp (setup.asksEmulation = true) β o) ∧
        ∀ {β : Type} (pre post : List LeanPdf.Shell.Effect.Event) (o : Op β), c.trace = pre ++ .issue o :: post →
          Policy.check (pre.foldl Monitor.after (Monitor.init mc)) o = .allow) ∧
    ∀ system : System, system.setup.asksEmulation = true ↔ system = .windows) ∧
  (∀ (opts : Options) (first : Files.First) (lim : LeanGtk.Limits) (mode : Runtime.Mode Msg),
    let p := System.linux.program opts first
    (∀ (cfg : LeanGtk.Runtime.Config Msg lim) serialize next out,
      LeanGtk.Windows.start (ρ := Reply) p cfg mode serialize = .ok (next, out) →
        ∃ before : Windows.Machine State Msg Fx Reply lim, before.state.model = p.init.1 ∧
          (∀ x ∈ before.waiting, x.2 ∈ p.init.2) ∧ EffectsOfProgram p mode before out) ∧
    ∀ m : Windows.Machine State Msg Fx Reply lim,
      EffectsOfProgram p mode m (LeanGtk.Windows.resume p m mode).2 ∧
      ∀ input next out, LeanGtk.Windows.step p m input mode = .ok (next, out) → EffectsOfProgram p mode m out) ∧
  ∀ system : System, system ≠ .linux →
    ∀ (opts : Options) (first : Files.First) (lim : LeanGtk.Limits) (mode : Runtime.Mode Msg)
      (s : LeanGtk.Runtime.State State Msg lim) input commands,
      let out := (LeanGtk.Runtime.stepWith mode (system.program opts first) s input commands).2
      out.effects = (out.records.filterMap fun r => LeanGtk.Commands.effect? r.request).toArray

end LeanPdfSpec
