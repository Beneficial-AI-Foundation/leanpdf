import LeanPdf.Shell.Gui.Host
import LeanPdf.Shell.Gui.Update
import LeanPdf.Shell.Gui.Chrome.Fonts
import LeanPdf.Shell.Gui.Exec.Work
import LeanPdf.Shell.Gui.Exec.Files
import LeanPdf.Shell.Gui.Exec.Links
import LeanPdf.Shell.Gui.Exec.Log
import LeanPdf.Shell.Fonts
import LeanPdf.Api

/-!
# The lean-gtk viewer: start, worker session, effects (tasks 30.9, 30.10b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §2.3 and §8. `viewer-gtk FILE` shows the document;
without a name the window asks for one. The file is read here, through the grant of the command line, and parsed and rendered only by the confined worker, as in the Tk viewer
(`Worker.ClientApp`).

The window is opened after the worker has been started and asked for the document facts, so nothing
waits for a parser. Answers arrive by the route of `Options.route`: they end the wait of the window,
a timer looks for them, or a task of the toolkit is held until they are there.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.Effect LeanPdf.Shell.App

/-- How the program is run. `viewer-gtk` uses the defaults; the measuring program of
`SRC/LEAN/TEST/GuiTests/` varies them. -/
structure Setup where
  /-- Device pixels per logical pixel, whatever the screen says: for tests and measurements. `none`: the screen's,
  also when it changes (`Msg.scaled`). -/
  scale : Option LeanGtk.Scale := none
  /-- How the worker's answers arrive. -/
  route : Route := .late
  /-- Hand the pixels to the server in shared memory. -/
  sharedMemory : Bool := true
  /-- Whose keys and button order hold. -/
  platform : Menu.Platform := .other
  /-- Files can be dropped on the window. -/
  takesDrops : Bool := true
  /-- The system has the panels for files (`Options.systemFiles`). -/
  systemFiles : Bool := false
  /-- The menus are in the menu bar of the system (`Options.systemMenu`). -/
  systemMenu : Bool := false
  /-- The steps of a scroll keep a pause (`Options.pauses`). -/
  pauses : Bool := true
  /-- Ask at the start whether the program is x64 code on an ARM64 machine (`Options.emulated`). -/
  asksEmulation : Bool := false
  /-- Paths and names of files are those of Windows (`Options.windows`). -/
  windows : Bool := System.Platform.isWindows

/-- The limits of the worker, as in the Tk viewer. -/
def limits : Limits := {}

/-- Says on the terminal why something failed. If that fails too there is nobody to tell. -/
def complain (what : String) (e : IO.Error) : App Unit :=
  App.tryCatch (App.eprintln s!"viewer-gtk: {what}: {Save.oneLine (toString e)}") fun _ => return ()

/-- Each group of effects by its own file of `Gui/Exec/`. None waits: what takes time runs in a task, and its answer is
collected later. -/
def Session.carry (s : Session) : Fx → App (Option Reply)
  | .work f => s.work f
  | .file f => Exec.file s.desk f
  | .chooser f => Exec.chooser s.desk f
  | .link f => Exec.link s.desk f
  | .log f => Exec.log f

/-- **Carries out an effect. An error in it never ends the viewer**, which would lose marks that are not saved: the reason,
also a refusal of the monitor, goes to the terminal, and the program gets the answer `Fx.failed`. -/
def Session.effect (s : Session) (fx : Fx) : App (Option Reply) :=
  App.tryCatch (s.carry fx) fun e => do complain fx.name e; return some fx.failed

/-- What `--help` prints. -/
def usage : String :=
  "usage: viewer-gtk [FILE.pdf]
Shows FILE in a window, or asks for a file.
The menus (File, Edit, View, Go, Help) have every command with its key. Alt and the underlined letter
opens a menu, Tab goes round the bars, Escape closes what is open.
LEANPDF_VIEWER_GEOMETRY=WxH: size of the window at the start, 200 to 10000 each (default 1200x960).
LEANPDF_VIEWER_VIEW=single|continuous|facing|continuous-facing: how files open that do not say so.
Exit codes: 0 the window was closed, 1 the document worker is missing, 2 wrong usage, 3 no display."

/-- What the command line asks for. -/
inductive CommandLine where
  /-- Print the usage text, and end. -/
  | help
  /-- Show this file, or ask for one. -/
  | show (file : Option String)
  /-- It is wrong: print the usage text to the terminal's error output, and end with 2. -/
  | wrong
  deriving DecidableEq, Repr

/-- **Reads the command line**, as the Tk viewer does: at most one name. A name may start with a dash; only the
two words for help are none. -/
def commandLine : List String → CommandLine
  | [] => .show none
  | ["--help"] | ["-h"] => .help
  | [file] => .show (some file)
  | _ => .wrong

#guard commandLine [] == .show none && commandLine ["-h"] == .help && commandLine ["--help"] == .help
#guard commandLine ["-x.pdf"] == .show (some "-x.pdf") && commandLine ["--", "a.pdf"] == .wrong &&
  commandLine ["a.pdf", "b.pdf"] == .wrong && commandLine ["--help", "a.pdf"] == .wrong

/-- Reads the file named on the command line (`Op.cliGrant`), with its grant, or says why not. -/
def readFile (file : String) : App (Except String (Grant × ByteArray)) :=
  App.tryCatch (do
      let g ← App.perform (.cliGrant file false)
      let _ : Nat ← App.perform (.query .size g.path)
      let dir : Bool ← App.perform (.query .isDir g.path)
      if dir then return .error "is a directory"
      match ← App.perform (.readFile g limits.maxInputBytes .inputBytes) with
      | .ok bytes => return .ok (g, bytes)
      | .error e => return .error (Api.pdfOpenMessage e))
    fun e => return .error (toString e)

/-- Starts the worker as the Tk viewer does (`Viewer.workerStart`): the same limits and the same font
search from the environment. -/
def startWorker : App (Except String Worker.ClientApp.Session) := do
  let (exe, found) ← App.perform .workerFound
  if !found then return .error s!"no document worker at {exe}"
  let noSubst := (← App.getEnv .substFonts) == some "0"
  let home := (← App.getEnv .home).filter (!·.isEmpty)
  let fontDirs := Fonts.splitDirs (← App.getEnv .fontDir)
  .ok <$> Worker.ClientApp.Session.start {
    limits
    start := { limits, noSubst, home, fontDirs, memLimitMiB := Budget.ceilings.workerMemMiB,
               cpuLimitS := Budget.ceilings.workerCpuS } }

/-- Reads a window size `WxH`, each side 200 to 10000. -/
def parseSize (text : String) : Option (Nat × Nat) := do
  let [w, h] := text.splitOn "x" | none
  let (w, h) := (← w.toNat?, ← h.toNat?)
  if 200 ≤ w && w ≤ 10000 && 200 ≤ h && h ≤ 10000 then some (w, h) else none

/-- The window size of the Tk viewer. -/
def usualSize : Nat × Nat := (1200, 960)

/-- **The most that fits on the screen** of a Mac or of Windows, from what the window's room says: width and height in
logical pixels, each half of the number. It opens no larger than that, and not smaller than the window's least size. -/
def fitting (room : UInt64) : Nat × Nat :=
  let least (most n : Nat) : Nat := if n == 0 then most else max 200 (min most n)
  (least usualSize.1 (room >>> 32).toNat, least usualSize.2 (room &&& 0xffffffff).toNat)

#guard fitting (((1440 : UInt64) <<< 32) ||| 789) == (1200, 789)
#guard fitting (((1024 : UInt64) <<< 32) ||| 1200) == (1024, 960)
-- 1080 lines at 150 % and at 100 %, and the display of a test machine, 1024 by 768, each without task bar and frame.
#guard fitting (((1269 : UInt64) <<< 32) ||| 660) == (1200, 660) && fitting (((1904 : UInt64) <<< 32) ||| 1001) == usualSize &&
  fitting (((1008 : UInt64) <<< 32) ||| 681) == (1008, 681)
#guard fitting 0 == usualSize && fitting (((5 : UInt64) <<< 32) ||| 5) == (200, 200)

/-- The window size of `LEANPDF_VIEWER_GEOMETRY`, or the Tk viewer's; on a Mac and on Windows no larger than the screen has
room for. If the system does not say, or the window is none of Windows, it is the Tk viewer's. -/
def startSize (platform : Menu.Platform := .other) (windows : Bool := false) : App (Nat × Nat) := do
  if let some size := (← App.getEnv .viewerGeometry).bind parseSize then return size
  if platform == .aqua then
    App.tryCatch (return fitting (← App.perform (.window .macRoom))) fun _ => return usualSize
  else if windows then
    App.tryCatch (return fitting (← App.perform (.window .winRoom))) fun _ => return usualSize
  else return usualSize

/-- A viewer whose window is not open yet. -/
structure Ready where
  /-- The worker session, asked for the document facts. -/
  session : Session
  /-- The program's options. -/
  opts : Options
  /-- The document that the program waits for, or why there is none. -/
  first : Files.First
  /-- The host's configuration. -/
  config : LeanGtk.Driver.Config
  /-- Fonts of the system for the window's own text. -/
  more : Array (LeanGtk.Face .default) := #[]

/-- Reads the file, starts the worker and asks it for the document facts; or the exit code, after a
message on the terminal. A file that cannot be read is no reason to end: the window says why. -/
def start (args : List String) (setup : Setup) : App (Except UInt32 Ready) := do
  let file ← match commandLine args with
    | .help => App.println usage; return .error 0
    | .wrong => App.eprintln usage; return .error 2
    | .show file => pure file
  let first : Files.First ← match file with
    | none => pure .none
    | some file => match ← readFile file with
      | .ok (grant, bytes) => pure (.file { grant, bytes })
      | .error e => pure (.failed s!"{file} could not be read: {Save.oneLine e}")
  let worker ← match ← startWorker with
    | .ok w => pure w
    | .error e => App.eprintln s!"viewer-gtk: {e}"; return .error 1
  let emulated ← if setup.asksEmulation then App.perform .x64Emulated else pure false
  let session : Session := { worker, requests := ← App.mkRef [], document := ← App.mkRef 0, preview := ← App.mkRef none
                             watch := ← App.mkRef none
                             desk := ← Exec.Desk.new worker.cfg worker.stall worker.stallOn setup.windows }
  if let .file { bytes, .. } := first then
    session.setDocument (some (firstDocument, bytes))
    discard <| session.submit factsSerial .docFacts 0
  -- While the worker reads the document. The monitor allows and logs it only at the start.
  let (subst, faces) ← Chrome.readFonts limits
  let size ← startSize setup.platform setup.windows
  let mode := ((← App.getEnv .viewerView).bind View.viewModeOf).getD (.vertical, .none)
  let config : LeanGtk.Driver.Config := {
    size := ⟨.ofPx size.1, .ofPx size.2⟩, scale := setup.scale, background := Canvas.background,
    applicationName := "LeanPDF", windowClass := "LeanPDF", sharedMemory := setup.sharedMemory }
  return .ok { session, config, more := Chrome.usable faces, first
               opts := { scale := setup.scale.getD .one, size, route := setup.route, mode, subst,
                         platform := setup.platform
                         takesDrops := setup.takesDrops, systemFiles := setup.systemFiles
                         systemMenu := setup.systemMenu, pauses := setup.pauses, windows := setup.windows, emulated } }

/-- What the loop asks of a session. No error in it ends the loop (`Session.effect`). -/
def Session.handlers (s : Session) : Host.Handlers Msg Fx Reply :=
  { effect := s.effect
    check := fun m => App.tryCatch (s.check m) fun e => do complain "a request to the worker" e; return some (.work (.answers []))
    late := (· matches .work .watch)
    park := fun id => App.tryCatch (s.park id) (complain "waiting for answers")
    -- Asked again when the next answer comes.
    arrived := App.tryCatch s.arrived fun e => do complain "collecting answers" e; return none }

/-- The fonts of the window: the toolkit's own, and behind them those of the system. -/
def Ready.fonts (r : Ready) (own : LeanGtk.LayoutFonts .default) : LeanGtk.LayoutFonts .default :=
  Chrome.withFonts own r.more

/-- What runs the program in a window until it ends, and its exit code. The root of each system chooses it, so
that no viewer has the window of another system in it. -/
abbrev WindowHost := LeanGtk.LayoutFonts .default → Host.Handlers Msg Fx Reply →
  LeanGtk.Program State Msg Fx Reply → LeanGtk.Driver.Config → App UInt32

/-- The window on an X11 display. -/
def x11Host : WindowHost := fun fonts handlers prog config =>
  return (← Host.runX11 fonts handlers prog config).code

/-- Opens the window, returns when it is closed, and stops the worker. `fonts` are those of `Ready.fonts`. The
measuring program gives its own handlers and scene. -/
def Ready.show (r : Ready) (fonts : LeanGtk.LayoutFonts .default)
    (handlers : Host.Handlers Msg Fx Reply := r.session.handlers)
    (prog : LeanGtk.Program State Msg Fx Reply := program { r.opts with fonts := some fonts } r.first)
    (host : WindowHost := x11Host) : App UInt32 := do
  let result : Except IO.Error UInt32 ← App.tryCatch (Except.ok <$> host fonts handlers prog r.config)
    fun e => return .error e
  r.session.shutdown
  match result with
  | .ok code => return code
  | .error e => App.eprintln s!"viewer-gtk: {e}"; return 3

/-- **The viewer.** `fonts` are the toolkit's own fonts, linked into the executable. It ends the process
as soon as the window is closed, as the Tk viewer does: the runtime would wait for a request that is
still running. -/
def main (fonts : LeanGtk.Result (LeanGtk.LayoutFonts .default)) (args : List String)
    (setup : Setup := {}) (host : WindowHost := x11Host) : App UInt32 := do
  let code ← match fonts with
    | .error e => App.eprintln s!"viewer-gtk: the linked fonts: {e}"; pure 3
    | .ok fonts => match ← start args setup with
      | .ok r => r.show (r.fonts fonts) (host := host)
      | .error code => pure code
  App.exit (if code > 255 then 1 else code.toUInt8)

end LeanPdf.Shell.Gui
