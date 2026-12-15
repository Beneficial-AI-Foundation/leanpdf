/-!
# A portable fake document worker (task 20.5)

Plan.md §6 Phase 20 (Windows port) and Phase 18 (exit clause 5). Test-only: the `worker-stop`
suite (`Tests.WorkerStop`) stands this executable in for the `worker` the clients start, so
that it runs on Windows too (`CreateProcess` cannot start the `#!/bin/sh` scripts it used
before). It is built by `lake build tests` (the `tests` executable `needs` it), is not a
default target and is never shipped.

The suite copies the executable under a new name `<name>` (`<name>.exe` on Windows) and writes
`<name>.fake` next to it. The fake reads that file (found through `IO.appPath`, since the
clients start a worker with an empty environment and its own arguments): its first line is the
action, the rest is written to stderr verbatim before the action.

* `exit N`: exit with status `N`.
* `kill`: have another program end it at once: `/bin/sh -c 'kill -9 <pid>'` (a death by
  `SIGKILL`) on Linux and macOS, `taskkill /F /PID <pid>` (`TerminateProcess`) on Windows.
* `hang`: sleep for 30 s, then exit 98 (the suite kills it first).

An unknown action exits with 97, an unreadable file with 96.
-/

namespace SafePdf.Tests.FakeWorker

/-- Windows' `taskkill`, by absolute path: the fake runs with an empty environment, so there is
no `SystemRoot` to read (the `windows-latest` runner's system directory). -/
def taskkill : String := "C:\\Windows\\System32\\taskkill.exe"

/-- Ends this process from outside: a death by `SIGKILL` on POSIX, `TerminateProcess` on
Windows. Returns only if that failed. -/
def killSelf : IO Unit := do
  let pid ← IO.Process.getPID
  let (cmd, args) :=
    if System.Platform.isWindows then (taskkill, #["/F", "/PID", toString pid])
    else ("/bin/sh", #["-c", s!"kill -9 {pid}"])
  let child ← IO.Process.spawn { cmd, args, stdin := .null, stdout := .null, stderr := .null }
  discard child.wait
  IO.sleep 10000

/-- The fake: reads `<appPath without extension>.fake` and acts on it (see the module doc). -/
def run : IO UInt32 := do
  let me ← IO.appPath
  let spec ← try IO.FS.readBinFile (me.withExtension "fake") catch _ => return 96
  let nl := (spec.toList.findIdx? (· == 10)).getD spec.size
  let action := (String.fromUTF8? (spec.extract 0 nl)).getD ""
  let rest := spec.extract (nl + 1) spec.size
  let err ← IO.getStderr
  err.write rest
  err.flush
  match action.splitOn " " with
  | ["exit", n] => return n.toNat?.getD 97 |>.toUInt32
  | ["kill"] => killSelf; return 99
  | ["hang"] => IO.sleep 30000; return 98
  | _ => return 97

end SafePdf.Tests.FakeWorker

/-- The fake worker's entry point. -/
def main : IO UInt32 := SafePdf.Tests.FakeWorker.run
