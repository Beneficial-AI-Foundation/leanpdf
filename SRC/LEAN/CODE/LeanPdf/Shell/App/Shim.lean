/-!
# Tk shim bindings (task 8.2a; Plan.md §8 native app, §10 `SRC/LEAN/CODE/LeanPdf/Shell/`)

Lean side of `SRC/NATIVE/c/tk_shim.c` (trusted, unverified shell). Adapted from the sibling project
bib-lean's `BibLean/Gui/Shim.lean` (same author/organisation); `photoPut` is new.

The shim owns one Tcl interpreter per process, used only from the thread running `main`.
Every user event reaches Lean as the Tcl command `::leanpdf::emit arg …`, which the shim
forwards to `guiDispatch` as the array of its argument words; `guiDispatch` calls the
handler installed with `setEmitHandler`. Strings coming back from Tcl have Tcl's NUL
encoding (`C0 80`) decoded.

**The belt** (task 17.6, defence in depth beside the reference monitor's Tcl check): right
after Tk starts, the shim deletes the Tcl commands `exec` (start a process), `socket` (network)
and `send` (Tcl from other clients of the display; deleting it also withdraws the application
from the display's registry). It is done in C rather than by a Lean-emitted script, so that no
script the viewer issues names a forbidden word (`Effect.tclStream_safe`). `open` and `file`
stay: Tk's own file dialog uses them (on X11 `tk_getOpenFile`/`tk_getSaveFile` are Tcl code
that Tcl's autoloader loads on first use, reading `tclIndex` with `open`, and that lists folders
with `file` and `glob`; ledger Decisions 17.1 §9).

These externs exist only in the `viewer` executable (the shim object is linked there and
nowhere else, see `lakefile.lean`); this module must not be imported by `LeanPdf.lean`,
the inspector or the tests.
-/

namespace LeanPdf.Shell.App.Shim

/-- Raw binding: creates the interpreter and loads Tcl and Tk (`Tcl_FindExecutable` with
`argv0`, `Tcl_CreateInterp`, `Tcl_Init`, `Tk_Init`), then deletes the Tcl commands `exec`,
`socket` and `send` (the belt of task 17.6; `send` stays only after `setTestOptions` asked for
it). Idempotent. -/
@[extern "leanpdf_tk_init"]
opaque tkInitRaw (argv0 : @& String) : IO Unit

/-- Raw binding (test executable only, task 17.6): options of the next `tkInitRaw`. `keepSend`:
do not delete Tk's `send` (the corpus driver's drive mode). `background` (macOS only, task
10.11): a smoke run that must never activate the application or show a window (Tk's
activation calls are overridden, every toplevel is kept transparent and off screen);
`traceActivation`: log each blocked activation call to stderr. The shipped `viewer` never calls
it, so it reads none of the test variables these come from (task 17.4a). -/
@[extern "leanpdf_tk_test_options"]
opaque setTestOptions (keepSend background traceActivation : Bool) : IO Unit

/-- Raw binding: evaluates a script at global level and returns the Tcl status code
(`0` = `TCL_OK`, `1` = `TCL_ERROR`, …) with the interpreter's result string. -/
@[extern "leanpdf_tcl_eval"]
opaque tclEvalRaw (script : @& String) : IO (UInt32 × String)

/-- Raw binding: defines the Tcl command `::leanpdf::emit arg …`, which calls
`guiDispatch #[arg, …]`. -/
@[extern "leanpdf_tk_register_emit"]
opaque registerEmit : IO Unit

/-- Replaces the pixels of the existing photo image `name` by a `w × h` RGBA buffer (rows top
to bottom, 4 bytes per pixel, at least `4·w·h` bytes); resizes the photo. -/
@[extern "leanpdf_tk_photo_put"]
opaque photoPut (name : @& String) (w h : UInt32) (rgba : @& ByteArray) : IO Unit

/-- Runs the Tk event loop until the main window `.` is destroyed or `quit` is called. -/
@[extern "leanpdf_tk_mainloop"]
opaque mainLoop : IO Unit

/-- Makes `mainLoop` return after the event being processed. -/
@[extern "leanpdf_tk_quit"]
opaque quit : IO Unit

/-- Whether this process is x64 code emulated on an ARM64 machine (Windows on ARM; ledger
Decisions 2026-12-15 (21.5b)): the document worker then runs without its dynamic-code
mitigation. False off Windows and when Windows cannot tell. -/
@[extern "leanpdf_tk_x64_on_arm64"]
opaque x64OnArm64 : IO Bool

/-- Raw binding (task 28.15): takes the next entry of the last drop on the window: its kind (0: none
left, 1: a path, 2: a line of a `text/uri-list`) and its bytes. `Drop.entryPath?` reads them. The
shim reports a drop with `::leanpdf::emit drop`, which names no file. -/
@[extern "leanpdf_tk_take_drop"]
opaque takeDropRaw : IO (UInt32 × ByteArray)

/-- Raw binding (test executable only, task 28.15): queues `text` as a drop would, one path or
(`uriList`) a whole `text/uri-list`, and reports it. Tcl's `event generate` cannot make the window
system's messages. The shipped `viewer` never calls it. -/
@[extern "leanpdf_tk_test_drop"]
opaque testDrop (text : @& String) (uriList : Bool) : IO Unit

/-- Raw binding (Windows only, task 28.18): hands `address` to the program registered for it, with
`ShellExecuteW` and the verb `open`; a result above 32 is success. It checks nothing: only
`Run.Tk.systemOpener` calls it, after `Links.openable`. Elsewhere it fails. -/
@[extern "leanpdf_tk_shell_open"]
opaque shellOpen (address : @& String) : IO UInt32

/-- The handler `guiDispatch` forwards every `::leanpdf::emit` call to. -/
initialize emitHandler : IO.Ref (Array String → IO Unit) ← IO.mkRef fun _ => pure ()

/-- Installs the handler for `::leanpdf::emit` calls, replacing the previous one. -/
def setEmitHandler (h : Array String → IO Unit) : IO Unit :=
  emitHandler.set h

/-- Called by the shim for every `::leanpdf::emit arg …` (C name `leanpdf_gui_dispatch`)
with the argument words. An exception becomes a Tcl error in the Tk callback that emitted
the message. -/
@[export leanpdf_gui_dispatch]
def guiDispatch (args : Array String) : IO Unit := do
  (← emitHandler.get) args

/-- Creates the interpreter, loads Tk, deletes `exec`, `socket` and `send` (task 17.6) and
registers `::leanpdf::emit`. -/
def init : IO Unit := do
  tkInitRaw (← IO.appPath).toString
  registerEmit

/-- Evaluates a Tcl script, returning its result or throwing the Tcl error message. -/
def eval (script : String) : IO String := do
  let (status, result) ← tclEvalRaw script
  if status == 0 then return result
  throw <| IO.userError s!"Tcl error {status}: {result}"

end LeanPdf.Shell.App.Shim
