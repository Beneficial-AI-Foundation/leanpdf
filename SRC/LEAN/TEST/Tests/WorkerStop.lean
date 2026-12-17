import LeanPdf.Shell.App.Viewer
import LeanPdf.Shell.Run

/-!
# The worker's stop reason reaches the user (task 18.9, issue #48)

Plan.md §6 "Phase 18" (exit clause 5) and "Phase 20" (task 20.5, Windows). Fake workers —
copies of the test-only `worker-fake` executable (`Tests.FakeWorker`; portable, where the
`#!/bin/sh` scripts of task 18.9 could not start on Windows) that write a stderr line and exit
(or are killed) before reading anything, as the real worker does when it cannot confine itself
(under Rosetta: `seccomp(SET_MODE_FILTER, TSYNC) failed`, exit 4) — stand in for the `worker`
executable in both shells' clients:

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
  memory watchdog's exit 6, the Windows CPU watchdog's exit 7 and abort handler's 134 are
  mapped, and so is a killed worker: a death by SIGKILL from another program on Linux and
  macOS; on Windows, a fake that relays the code of a copy of itself ended by
  `TerminateProcess` (the two-stage worker's shape).
* **A worker found dead before a request** (task 21.5c; seen on the Windows machine in 21.3b,
  where a worker killed with `taskkill` while idle was replaced with no word): the session
  replaces it and keeps its mapped stop reason once for the status line
  (`ClientApp.Session.takeLastStop`); the terminal gets the same text.
* The viewer's own kill (`IO.Process.Child.kill`, as `Client.kill` does) leaves `128 + 9`
  (SIGKILL) on POSIX and `Stop.windowsKillCode` on Windows; the suite prints the code.
-/

namespace LeanPdf.Tests.WorkerStop

open LeanPdf LeanPdf.Shell LeanPdf.Shell.Effect LeanPdf.Shell.Worker

/-- Reports a failed check; 1 on failure. -/
def check (what : String) (ok : Bool) : IO Nat := do
  if ok then return 0
  IO.println s!"  FAIL worker-stop: {what}"
  return 1

/-- The Rosetta refusal line of issue #48. -/
def rosettaLine : String :=
  "SafePDF document worker: it did not start, because it could not confine itself: \
    seccomp(SET_MODE_FILTER, TSYNC) failed: Invalid argument"

/-- The built fake worker (`Tests.FakeWorker`, the test-only `worker-fake` executable that
`lake build tests` builds). -/
def fakeExe : System.FilePath := ".lake/build/bin" / exeFileName "worker-fake"

/-- A fake worker `name` in `dir`: a copy of `fakeExe` (`name.exe` on Windows) and its
`name.fake` (the first line `action`, then `stderr`, written to stderr before the action);
its absolute path. -/
def fakeWorkerBytes (dir : System.FilePath) (name action : String) (stderr : ByteArray) :
    IO System.FilePath := do
  let p := dir / exeFileName name
  IO.FS.writeBinFile p (← IO.FS.readBinFile fakeExe)
  IO.setAccessRights p { user := { read := true, write := true, execution := true } }
  IO.FS.writeBinFile (p.withExtension "fake") ((action ++ "\n").toUTF8 ++ stderr)
  return p

/-- `fakeWorkerBytes` with a text line for stderr (none when empty). -/
def fakeWorker (dir : System.FilePath) (name action line : String) : IO System.FilePath :=
  fakeWorkerBytes dir name action (if line.isEmpty then .empty else (line ++ "\n").toUTF8)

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

/-- Task 21.5c: a Tk-viewer session whose worker died between requests (killed while idle, as
in the 21.3b check on the Windows machine). The fake `exe` is spawned and left to exit, and the
session holds it for document 1 as if it were alive; a render then finds it dead, replaces it,
and keeps why it stopped (`Session.takeLastStop`, which `Viewer.showStatus` puts in the status
line). The reason taken first, a second take (cleared: `none`), and what the terminal got. -/
def idleDeathRun (exe : System.FilePath) (pdf : ByteArray) :
    IO (Option String × Option String × String) := do
  let err ← IO.mkRef ({} : IO.FS.Stream.Buffer)
  let backend : Run.Backend :=
    { workerExe := pure exe, stderr := pure (IO.FS.Stream.ofBuffer err)
      tclEval := fun _ => pure "" }
  let ctx ← Run.Ctx.new backend {}
  let (first, second) ← ctx.run do
    let s ← ClientApp.Session.start {}
    s.setDoc (some (1, pdf, false))
    let c ← ClientApp.spawn {} {} 0
    let mut waited := 0
    while (← c.exited?).isNone && waited < 10000 do
      App.sleep 1
      waited := waited + 1
    App.setRef s.client (some (c, 1))
    let (_, t) ← s.submit 1 (.render 0 1 0 none) 0
    discard <| App.wait t
    let first ← s.takeLastStop
    let second ← s.takeLastStop
    s.shutdown
    return (first, second)
  return (first, second, String.fromUTF8! (← err.get).data)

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

/-- Removes `dir`, trying again for up to five seconds: on Windows the executable of a process
that was just killed can stay locked for a moment (seen on the ARM64 verification machine:
`operation not permitted (error code: 4048)` on `hang.exe`, which aborted the whole test run). -/
def removeDirRetry (dir : System.FilePath) : IO Unit := do
  for _ in [0:50] do
    try
      IO.FS.removeDirAll dir
      return
    catch _ =>
      IO.sleep 100
  IO.FS.removeDirAll dir

/-- The suite. -/
def run : IO Nat := do
  unless ← fakeExe.pathExists do
    return ← check s!"fake worker at {fakeExe} (run `lake build tests`)" false
  let dir ← IO.FS.createTempDir
  let pdf ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  let mut fails := 0
  try
    let reason := "it could not confine itself (exit 4)"
    let detail := s!"its last message (untrusted): {rosettaLine}"
    let rosetta ← fakeWorker dir "worker" "exit 4" rosettaLine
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
    -- a worker that died between requests (task 21.5c)
    let (first, second, term2) ← idleDeathRun rosetta pdf
    IO.println s!"  worker-stop: found dead before a request: {first.getD "(none)"}"
    fails := fails + (← check "idle death: the session keeps the stop reason"
      (first == some s!"{reason}; {detail}"))
    fails := fails + (← check "idle death: the reason is taken once" second.isNone)
    fails := fails + (← check "idle death: the terminal shows the same text"
      (has term2 s!"SafePDF viewer: the document worker stopped: {reason}; {detail}"))
    -- a hostile tail and other statuses
    let hostileBytes := "earlier line\n".toUTF8 ++ ⟨Array.replicate 400 0x41⟩ ++
      "\n\x1b[31m[exec rm -rf /] $HOME \\x65\x07\r\n\n".toUTF8
    let hostile ← fakeWorkerBytes dir "hostile" "exit 6" hostileBytes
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
    -- killed: by SIGKILL from another program on POSIX; on Windows a `TerminateProcess`ed
    -- child whose code the fake relays, as the two-stage worker's stage 1 does
    let killed ← fakeWorker dir "killed" "kill" "about to die"
    let killedText : Option String := (← appRun killed pdf).1
    IO.println s!"  worker-stop: killed: {killedText.getD "(none)"}"
    let killedReason := if System.Platform.isWindows then Stop.reason Stop.windowsKillCode
      else "it was killed by signal 9 (SIGKILL)"
    fails := fails + (← check s!"killed: mapped as {killedReason}"
      (killedText == some s!"{killedReason}; its last message (untrusted): about to die"))
    let silent ← fakeWorker dir "silent" "exit 3" ""
    let silentText : Option String := (← appRun silent pdf).1
    fails := fails + (← check "silent: exit 3 mapped, no detail"
      (silentText == some "it refused to run with an inherited environment (exit 3)"))
    let cpu ← fakeWorker dir "cpu" "exit 7" "safe-pdf worker: CPU time fence"
    let cpuText : Option String := (← appRun cpu pdf).1
    fails := fails + (← check "cpu: exit 7 mapped"
      (cpuText == some "it went over its CPU-time limit (exit 7); its last message (untrusted): \
        safe-pdf worker: CPU time fence"))
    let abort ← fakeWorker dir "abort" "exit 134" "safe-pdf worker: SIGABRT: the runtime aborted"
    let abortText : Option String := (← appRun abort pdf).1
    IO.println s!"  worker-stop: abort: {abortText.getD "(none)"}"
    fails := fails + (← check "abort: exit 134 reads SIGABRT"
      (abortText.any (has · "SIGABRT")))
    -- the viewer's own kill (`Child.kill`, what `Client.kill` does): the code it leaves
    let hang ← fakeWorker dir "hang" "hang" ""
    let child ← IO.Process.spawn
      { cmd := hang.toString, stdin := .null, stdout := .null, stderr := .null }
    IO.sleep 200
    child.kill
    let code ← child.wait
    IO.println s!"  worker-stop: Child.kill leaves exit code {code} ({Stop.hex32 code.toNat}): \
      {Stop.reason code}"
    let expected := if System.Platform.isWindows then Stop.windowsKillCode else 128 + 9
    fails := fails + (← check s!"Child.kill: exit code {code}, expected {expected}"
      (code == expected))
  finally
    removeDirRetry dir
  return fails

end LeanPdf.Tests.WorkerStop
