import SafePdf.Shell.App.Viewer
import SafePdf.Shell.Run

/-!
# The worker's stop reason reaches the user (task 18.9, issue #48)

Plan.md §6 "Phase 18" (exit clause 5). Fake workers — shell scripts that write a stderr line
and exit (or die by a signal) before reading anything, as the real worker does when it cannot
confine itself (under Rosetta: `seccomp(SET_MODE_FILTER, TSYNC) failed`, exit 4) — stand in
for the `worker` executable in both shells' clients:

* **Tk viewer** (`Worker.ClientApp` run by the interpreter `Run`, the fake as
  `Backend.workerExe`, the terminal a buffer as `Backend.stderr`, Tcl recorded by
  `Backend.tclEval`): a page render fails with a text that leads with the mapped exit status
  ("it could not confine itself (exit 4)") and appends the stderr line as untrusted detail;
  the status line built from it the way `Viewer.showStatus` does goes out through
  `Viewer.setStatus` (an `Op.tcl` of quoted words: the monitor allows it, and the line is one
  quoted word of `.status configure -text`); the terminal gets the same text.
* **macOS app** (`Worker.Session`, the `IO` client of `Ffi.V2`, the fake as
  `SessionConfig.exe`, the terminal as `SessionConfig.report`): the same text.
* A hostile stderr tail (escape sequences, control bytes, Tcl metacharacters, more than 256
  bytes) is cut to its last line within `Stop.tailBytes` and sanitized to printable ASCII; the
  memory watchdog's exit 6 and a death by SIGKILL are mapped.
-/

namespace SafePdf.Tests.WorkerStop

open SafePdf SafePdf.Shell SafePdf.Shell.Effect SafePdf.Shell.Worker

/-- Reports a failed check; 1 on failure. -/
def check (what : String) (ok : Bool) : IO Nat := do
  if ok then return 0
  IO.println s!"  FAIL worker-stop: {what}"
  return 1

/-- The Rosetta refusal line of issue #48. -/
def rosettaLine : String :=
  "SafePDF document worker: it did not start, because it could not confine itself: \
    seccomp(SET_MODE_FILTER, TSYNC) failed: Invalid argument"

/-- Writes an executable shell script `name` with `body` into `dir`; its absolute path. -/
def fakeWorker (dir : System.FilePath) (name body : String) : IO System.FilePath := do
  let p := dir / name
  IO.FS.writeFile p s!"#!/bin/sh\n{body}\n"
  IO.setAccessRights p { user := { read := true, write := true, execution := true } }
  return p

/-- A Tk-viewer run: the render of page 1 through `ClientApp.Session` with the worker `exe`;
the status line `Viewer.showStatus` would show, what the terminal got, the Tcl scripts. -/
def viewerRun (exe : System.FilePath) (pdf : ByteArray) :
    IO (Option String × String × Array String) := do
  let err ← IO.mkRef ({} : IO.FS.Stream.Buffer)
  let tcl ← IO.mkRef (#[] : Array String)
  let backend : Run.Backend :=
    { workerExe := pure exe, stderr := pure (IO.FS.Stream.ofBuffer err)
      tclEval := fun s => do tcl.modify (·.push s); pure "" }
  let ctx ← Run.Ctx.new backend {}
  let reply ← ctx.run do
    let s ← ClientApp.Session.start {}
    s.setDoc (some (1, pdf, false))
    let (_, t) ← s.submit 1 (.render 0 1 0 none) 0
    let r ← App.wait t
    s.shutdown
    return r
  let status ← match App.Viewer.outOfReply 20000 reply with
    | some (.error e, _) =>
      let msg := s!"doc.pdf: page 1: cannot render: {App.Viewer.pageErr e}"
      ctx.run (App.Viewer.setStatus msg)
      pure (some msg)
    | _ => pure none
  return (status, String.fromUTF8! (← err.get).data, ← tcl.get)

/-- A macOS-app run: the render of page 1 through the `IO` `Worker.Session`; the failure text
and what was reported to the terminal. -/
def appRun (exe : System.FilePath) (pdf : ByteArray) : IO (Option String × Array String) := do
  let rep ← IO.mkRef (#[] : Array String)
  let s ← Session.start { exe, report := fun l => rep.modify (·.push l) }
  s.setDoc (some (1, pdf, false))
  let (_, t) ← s.submit 1 (.render 0 1 0 none) 0
  let r ← IO.wait t
  s.shutdown
  let text := match r with
    | .failed (.exited d) => some d
    | _ => none
  return (text, ← rep.get)

/-- Whether `s` contains `t`. -/
def has (s t : String) : Bool := (s.splitOn t).length > 1

/-- The suite. -/
def run : IO Nat := do
  let dir ← IO.FS.createTempDir
  let pdf ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  let mut fails := 0
  try
    let reason := "it could not confine itself (exit 4)"
    let detail := s!"its last message (untrusted): {rosettaLine}"
    let rosetta ← fakeWorker dir "worker" s!"echo '{rosettaLine}' >&2\nexit 4"
    -- Tk viewer
    let (status, term, tcl) ← viewerRun rosetta pdf
    IO.println s!"  worker-stop: status line: {status.getD "(none)"}"
    IO.println s!"  worker-stop: terminal: {term.trimAsciiEnd.toString}"
    let st := status.getD ""
    fails := fails + (← check "Tk: the status line leads with the mapped exit status"
      (has st s!"cannot render: the document worker stopped: {reason}; {detail}"))
    fails := fails + (← check "Tk: the status line went out as quoted Tcl words"
      (tcl.any fun s => s.startsWith ".status configure -text " && has s "(exit 4)"))
    fails := fails + (← check "Tk: the terminal shows the same text"
      (has term s!"SafePDF viewer: the document worker stopped: {reason}; {detail}"))
    -- macOS app (IO client)
    let (text, reps) ← appRun rosetta pdf
    IO.println s!"  worker-stop: app: {text.getD "(none)"}"
    fails := fails + (← check "app: the failure leads with the mapped exit status"
      (text == some s!"{reason}; {detail}"))
    fails := fails + (← check "app: the terminal gets the same text" (reps == #[s!"{reason}; {detail}"]))
    -- a hostile tail and other statuses
    IO.FS.writeBinFile (dir / "hostile.bin")
      ("earlier line\n".toUTF8 ++ ⟨Array.replicate 400 0x41⟩ ++
        "\n\x1b[31m[exec rm -rf /] $HOME \\x65\x07\r\n\n".toUTF8)
    let hostile ← fakeWorker dir "hostile" s!"cat '{dir / "hostile.bin"}' >&2\nexit 6"
    let (status, term, _) ← viewerRun hostile pdf
    IO.println s!"  worker-stop: hostile: {status.getD "(none)"}"
    let st := status.getD ""
    fails := fails + (← check "hostile: mapped exit 6"
      (has st "it went over its memory limit (exit 6)"))
    fails := fails + (← check "hostile: last line, sanitized"
      (has st "its last message (untrusted): ?[31m[exec rm -rf /] $HOME \\x65?" &&
        !has st "earlier" && !st.any (fun c => c.toNat < 0x20 || c.toNat ≥ 0x7f)))
    fails := fails + (← check "hostile: the terminal line is sanitized too"
      (has term "?[31m[exec rm -rf /]" && !has term "\x1b"))
    let killed ← fakeWorker dir "killed" "echo 'about to die' >&2\nkill -9 $$"
    let killedText : Option String := (← appRun killed pdf).1
    fails := fails + (← check "killed: signal 9 mapped"
      (killedText == some "it was killed by signal 9 (SIGKILL); its last message (untrusted): about to die"))
    let silent ← fakeWorker dir "silent" "exit 3"
    let silentText : Option String := (← appRun silent pdf).1
    fails := fails + (← check "silent: exit 3 mapped, no detail"
      (silentText == some "it refused to run with an inherited environment (exit 3)"))
  finally
    IO.FS.removeDirAll dir
  return fails

end SafePdf.Tests.WorkerStop
