import LeanPdf.Shell.App.Links

/-!
# Handing a web address to the system's browser (task 28.18)

An interpreter module (`LeanPdf.Shell.Run.*`, where the capability scan allows raw IO), shared by the
two viewers (`Run/Tk.lean`, `Run/Display.lean`); moved out of `Run/Tk.lean` in task 30.14b. Nothing
here needs Tcl or the Tk shim: the Windows opener of the Tk viewer, which is in the shim, stayed in `Run/Tk.lean`; that of
the lean-gtk viewer is in `Run/FilesWin.lean`.

`openerEnv` changes something only when `TCL_LIBRARY` names the release archive's own folder, that is,
when our launcher started the program. A viewer without Tcl that is started otherwise passes its
environment on as it is.
-/

namespace LeanPdf.Shell.Run.Opener

open LeanPdf.Shell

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

/-- Hands an address to the web browser of macOS or Linux (Windows: `Run.Tk.systemOpener`). On Linux it runs the first `xdg-open` in the
user's `PATH`, not a fixed `/usr/bin/xdg-open`: some systems (NixOS, Guix) keep it elsewhere, and
who can change the user's `PATH` can already run programs as the user. -/
def systemOpener (address : String) : IO (Except String Unit) := do
  if System.Platform.isOSX then return ← runOpener "/usr/bin/open" #[address]
  let some prog ← findProgram (← IO.getEnv "PATH") "xdg-open"
    | return .error "xdg-open was not found (it is in the package xdg-utils)"
  let lib := ((← IO.appDir).parent.getD "/" / "lib").toString
  let vars ← ["LD_LIBRARY_PATH", "TCL_LIBRARY", "TK_LIBRARY"].mapM fun k => return (k, ← IO.getEnv k)
  runOpener prog #[address] (openerEnv lib fun k => (vars.lookup k).join)

/-- Why Windows did not open an address, from the result of `ShellExecuteW` (above 32: it did). -/
def windowsReason (code : UInt32) : Option String :=
  if code > 32 then none
  else if code == 31 || code == 27 then some "no program is set to open web addresses"
  else if code == 5 then some "Windows denied access"
  else some s!"Windows reported error {code}"

/-- Hands `address` to `opener`, after checking once more that it is a web address that may be opened
(`Links.openable`; the monitor has checked it already). An exception becomes the reason. -/
def openWith (opener : String → IO (Except String Unit)) (address : String) :
    IO (Except String Unit) := do
  if !App.Links.openable address then return .error "it is not a web address that may be opened"
  try opener address catch e => return .error (toString e)

end LeanPdf.Shell.Run.Opener
