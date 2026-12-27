import LeanPdf.Shell.Run
import LeanPdf.Shell.Run.Opener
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

/-! ## Opening a web address (task 28.18; the shared part is `Run/Opener.lean`) -/

export Opener (openerWaitMs runOpener findProgram openWith)

/-- Why Windows did not open an address, from the result of `ShellExecuteW` (above 32: it did). -/
def windowsReason (code : UInt32) : Option String :=
  if code > 32 then none
  else if code == 31 || code == 27 then some "no program is set to open web addresses"
  else if code == 5 then some "Windows denied access"
  else some s!"Windows reported error {code}"

/-- Hands an address to this system's web browser: `ShellExecuteW` on Windows, through the shim, else
`Opener.systemOpener`. -/
def systemOpener (address : String) : IO (Except String Unit) := do
  if System.Platform.isWindows then
    match windowsReason (← LeanPdf.Shell.App.Shim.shellOpen address) with
    | none => return .ok ()
    | some why => return .error why
  Opener.systemOpener address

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
