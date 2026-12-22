import LeanPdf.Shell.Run
import LeanPdf.Shell.App.Shim
import LeanPdf.Shell.App.Drop

/-!
# The Tk backend of the interpreter (task 17.4b)

Plan.md §6 "Phase 17 — Capability theorems"; ledger Decisions "2026-12-10 (17.1)" §1, §3.

An interpreter module (`LeanPdf.Shell.Run.*`, where the capability scan allows raw IO): the
`Run.Backend` of the Tk viewer, filled from the externs of `SRC/NATIVE/c/tk_shim.c`
(`LeanPdf.Shell.App.Shim`). Only this module calls them in the shipped `viewer`.

* `uiInit`: `Tcl_Init`/`Tk_Init`, the belt (task 17.6: `exec`, `socket`, `send` deleted) and
  `::leanpdf::emit`; `tclEval`, `photoPut`, `setEmitHandler`, `mainLoop`, `quit`.
* The dialogs render the viewer's own Tcl procedures by `DialogSpec.kind` / `ChoiceSpec.kind`
  (`::leanpdf::askOpenPath`, `askSavePath`, `askXfdfSave`, `askAttachSave`, `askXfdfOpen`, `ask`,
  `choose`,
  defined by the viewer's constant setup script; their smoke-mode answers `::leanpdf::autoPath`
  and `::leanpdf::autoAnswer` stay as they were), else `tk_getOpenFile`/`tk_getSaveFile`. The
  answer becomes a grant in `Run.runPrim` (`Op.askOpen`/`askSave`) or mints one in the monitor
  (`Op.askChoice`), so a file the user picked is the only file the viewer can touch.
* `askUri` shows an external address in the viewer's dialog `::leanpdf::askUri`; `openUri` hands a
  confirmed web address to the system's web browser (task 28.18): `xdg-open` on Linux,
  `/usr/bin/open` on macOS, each started without a shell and with the address as its one argument;
  `ShellExecuteW` on Windows, through the shim.
* `takeDrop` takes the next file dropped on the window from the shim's queue (task 28.15).
* `writable` is Tcl's `file writable`; `copyMode` copies a replaced file's permissions onto the
  temporary file of an atomic write (Tcl `file attributes -permissions`, Unix only). These Tcl
  calls happen here, inside the trusted interpreter: the program's own Tcl stream never names
  `file` (`Effect.tclStream_safe`).
-/

namespace LeanPdf.Shell.Run.Tk

open LeanPdf.Shell.Effect

/-- Evaluates a Tcl script, returning its result or throwing the Tcl error message. -/
def eval (script : String) : IO String := do
  let (status, result) ← LeanPdf.Shell.App.Shim.tclEvalRaw script
  if status == 0 then return result
  throw <| IO.userError s!"Tcl error {status}: {result}"

/-- Evaluates one command of literal words (`Tcl.cmd`, every word quoted). -/
def cmd (words : List String) : IO String :=
  eval (App.Tcl.Script.render ⟨[App.Tcl.cmd words]⟩)

/-- Loads Tcl/Tk (the belt deletes `exec`, `socket`, `send`) and registers
`::leanpdf::emit`. -/
def init : IO Unit := do
  LeanPdf.Shell.App.Shim.tkInitRaw (← IO.appPath).toString
  LeanPdf.Shell.App.Shim.registerEmit

/-- `-initialdir DIR`, when the spec has one. -/
def initialDir (spec : DialogSpec) : List String :=
  match spec.initialDir with
  | some d => ["-initialdir", d]
  | none => []

/-- The open dialog of `spec`. -/
def askOpen (spec : DialogSpec) : IO String :=
  match spec.kind with
  | "xfdf" => cmd ["::leanpdf::askXfdfOpen", spec.initialDir.getD "."]
  | _ => cmd (["::leanpdf::askOpenPath", "-parent", ".", "-title", spec.title] ++
      initialDir spec ++ spec.options)

/-- The save dialog of `spec`. -/
def askSave (spec : DialogSpec) : IO String :=
  let dir := spec.initialDir.getD "."
  let name := spec.initialFile.getD ""
  match spec.kind with
  | "saveAs" => cmd (["::leanpdf::askSavePath", dir, name] ++ spec.options)
  | "xfdfExport" => cmd (["::leanpdf::askXfdfSave", dir, name] ++ spec.options)
  | "attachment" => cmd (["::leanpdf::askAttachSave", dir, name] ++ spec.options)
  | _ => cmd (["tk_getSaveFile", "-parent", ".", "-title", spec.title] ++ initialDir spec ++
      (match spec.initialFile with | some f => ["-initialfile", f] | none => []) ++ spec.options)

/-- The choice dialog of `spec`: a yes/no message box (`kind = "yesno"`, keys `yes`/`no`) or
the viewer's `::leanpdf::choose`. -/
def askChoice (spec : ChoiceSpec) : IO String :=
  match spec.kind with
  | "yesno" => cmd ["::leanpdf::ask", "yesno", spec.title, spec.msg]
  | _ => cmd (["::leanpdf::choose", spec.title, spec.msg, spec.dflt, spec.cancel] ++
      spec.buttons.flatMap fun (k, l) => [k, l])

/-- The path of the next file dropped on the window, empty when none is left. An entry that gives no
path (`Drop.entryPath?`: another scheme, another host, not UTF-8) is passed over, so that it does
not hide the files after it. -/
def takeDrop : IO String := do
  for _ in [0:App.Drop.maxEntries + 1] do
    let (kind, bytes) ← LeanPdf.Shell.App.Shim.takeDropRaw
    if kind == 0 then return ""
    if let some path := App.Drop.entryPath? kind bytes then return path
  return ""

/-- The External link dialog (`::leanpdf::askUri`). Only the answer of its button Open in Browser,
which it has only when `canOpen`, gives `openInBrowser`. -/
def askUri (address : String) (canOpen : Bool) : IO UriAnswer := do
  match ← cmd ["::leanpdf::askUri", address, if canOpen then "1" else "0"] with
  | "browse" => return if canOpen then .openInBrowser else .cancel
  | "copy" => return .copy
  | _ => return .cancel

/-! ## Opening a web address (task 28.18) -/

/-- How long `runOpener` waits for the program it started, in milliseconds. The window does not
react meanwhile, so it is short; an opener that fails (no browser is set up) ends well within it. -/
def openerWaitMs : Nat := 1000

/-- Why an address was not opened, from the exit code of the opener `name`. Code 3 of `xdg-open` is
"a required tool could not be found"; 255 is what a child process of Lean's `spawn` ends with when
the program cannot be executed. -/
def exitReason (name : String) (code : UInt32) : String :=
  if name == "xdg-open" && code == 3 then "xdg-open found no web browser"
  else if code == 255 then s!"{name} could not be started"
  else s!"{name} reported an error (exit code {code})"

/-- Starts the program `prog` (an absolute path) with the arguments `args` and `env` changed in its
environment. No shell is involved: each argument reaches the program as it is.

The program gets the null device as its three standard streams, `/` as its folder and (Unix) a
session of its own, so it does not end with the viewer's terminal. It gets no other open file of the
viewer: Lean marks the pipes to the document worker close-on-exec, the shim what Tk has opened.

Waits at most `waitMs` for it to end: `.error` with the reason when it failed by then. One that
still runs counts as having opened the address, since some openers run as long as the browser does.
A thread waits for its end, so that it leaves no zombie. -/
def runOpener (prog : String) (args : Array String) (env : Array (String × Option String) := #[])
    (waitMs : Nat := openerWaitMs) : IO (Except String Unit) := do
  let name := (System.FilePath.fileName prog).getD prog
  if !(← System.FilePath.pathExists prog) then return .error s!"{name} was not found"
  let child ← IO.Process.spawn { cmd := prog, args, env, cwd := some "/", setsid := true,
                                 stdin := .null, stdout := .null, stderr := .null }
  let ended ← IO.asTask child.wait .dedicated
  for _ in [0:waitMs / 20] do
    if ← IO.hasFinished ended then break
    IO.sleep 20
  if !(← IO.hasFinished ended) then return .ok ()
  match ended.get with
  | .ok code => return if code == 0 then .ok () else .error (exitReason name code)
  | .error e => throw e

/-- The folders searched for `xdg-open`: those of `PATH` that are absolute, so that never a program
in the current folder (an empty or relative entry), where a downloaded document may lie, is run; the
usual ones when `PATH` names none. -/
def searchDirs (path : Option String) : List String :=
  match ((path.getD "").splitOn ":").filter (·.startsWith "/") with
  | [] => ["/usr/local/bin", "/usr/bin", "/bin"]
  | dirs => dirs

#guard searchDirs (some "/a:/b/c") == ["/a", "/b/c"]
#guard searchDirs (some ":.:bin:/a:") == ["/a"]
#guard searchDirs none == searchDirs (some ".") && (searchDirs none).contains "/usr/bin"

/-- The first program `name` in the folders `searchDirs path`. -/
def findProgram (path : Option String) (name : String) : IO (Option String) := do
  for dir in searchDirs path do
    let p := (dir : System.FilePath) / name
    if (← p.pathExists) && !(← p.isDir) then return some p.toString
  return none

/-- Changes to the environment of a program started from the Linux release archive. Its launcher
(`SRC/TOOLS/packaging/linux/leanpdf`) points `LD_LIBRARY_PATH`, `TCL_LIBRARY` and `TK_LIBRARY` at the
archive's own folder `lib`; a browser must not load its libraries from there. `lib` is that folder,
`get` the viewer's environment. No change when the viewer was not started by the launcher. -/
def openerEnv (lib : String) (get : String → Option String) : Array (String × Option String) :=
  if get "TCL_LIBRARY" != some (lib ++ "/tcl9.0") then #[] else
    let rest := (((get "LD_LIBRARY_PATH").getD "").splitOn ":").filter fun d => d != lib && d != ""
    #[("LD_LIBRARY_PATH", if rest.isEmpty then none else some (":".intercalate rest)),
      ("TCL_LIBRARY", none), ("TK_LIBRARY", none)]

#guard openerEnv "/x/lib" (fun _ => some "/x/lib") == #[]
#guard openerEnv "/x/lib" (fun k => some (if k == "TCL_LIBRARY" then "/x/lib/tcl9.0" else "/x/lib")) ==
  #[("LD_LIBRARY_PATH", none), ("TCL_LIBRARY", none), ("TK_LIBRARY", none)]
#guard (openerEnv "/x/lib" fun k =>
  some (if k == "TCL_LIBRARY" then "/x/lib/tcl9.0" else "/x/lib:/o:/p"))[0]? ==
  some ("LD_LIBRARY_PATH", some "/o:/p")

/-- Why Windows did not open an address, from the result of `ShellExecuteW` (above 32: it did). -/
def windowsReason (code : UInt32) : Option String :=
  if code > 32 then none
  else if code == 31 || code == 27 then some "no program is set to open web addresses"
  else if code == 5 then some "Windows denied access"
  else some s!"Windows reported error {code}"

/-- Hands an address to this system's web browser. On Linux it runs the first `xdg-open` in the
user's `PATH`, not a fixed `/usr/bin/xdg-open`: some systems (NixOS, Guix) keep it elsewhere, and
who can change the user's `PATH` can already run programs as the user. -/
def systemOpener (address : String) : IO (Except String Unit) := do
  if System.Platform.isWindows then
    match windowsReason (← LeanPdf.Shell.App.Shim.shellOpen address) with
    | none => return .ok ()
    | some why => return .error why
  if System.Platform.isOSX then return ← runOpener "/usr/bin/open" #[address]
  let some prog ← findProgram (← IO.getEnv "PATH") "xdg-open"
    | return .error "xdg-open was not found (it is in the package xdg-utils)"
  let lib := ((← IO.appDir).parent.getD "/" / "lib").toString
  let vars ← ["LD_LIBRARY_PATH", "TCL_LIBRARY", "TK_LIBRARY"].mapM fun k => return (k, ← IO.getEnv k)
  runOpener prog #[address] (openerEnv lib fun k => (vars.lookup k).join)

/-- Hands `address` to `opener`, after checking once more that it is a web address that may be opened
(`Links.openable`; the monitor has checked it already). An exception becomes the reason. -/
def openWith (opener : String → IO (Except String Unit)) (address : String) :
    IO (Except String Unit) := do
  if !App.Links.openable address then return .error "it is not a web address that may be opened"
  try opener address catch e => return .error (toString e)

/-- Whether `path` is writable (Tcl `file writable`). -/
def writable (path : String) : IO Bool := return (← cmd ["file", "writable", path]) == "1"

/-- Copies the permissions of `target`, when it exists, onto `tmp` (Unix only; task 9.r2). A
failure aborts the atomic write (its temporary file is removed). -/
def copyMode (target : String) (tmp : System.FilePath) : IO Unit := do
  if (← cmd ["set", "::tcl_platform(platform)"]) != "unix" then return
  if !(← System.FilePath.pathExists target) then return
  let mode ← cmd ["file", "attributes", target, "-permissions"]
  discard <| cmd ["file", "attributes", tmp.toString, "-permissions", mode]

/-- **The Tk viewer's backend.** -/
def backend : Backend :=
  { uiInit := init
    tclEval := eval
    photoPut := LeanPdf.Shell.App.Shim.photoPut
    setEmitHandler := LeanPdf.Shell.App.Shim.setEmitHandler
    mainLoop := LeanPdf.Shell.App.Shim.mainLoop
    quit := LeanPdf.Shell.App.Shim.quit
    x64OnArm64 := LeanPdf.Shell.App.Shim.x64OnArm64
    askOpen, askSave, takeDrop, askChoice, askUri, openUri := openWith systemOpener, writable, copyMode }

end LeanPdf.Shell.Run.Tk
