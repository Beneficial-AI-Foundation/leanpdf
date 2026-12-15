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
* `kill`: on Linux and macOS, have another program end it at once (`/bin/sh -c 'kill -9
  <pid>'`, a death by `SIGKILL`); on Windows, relay the exit code of a copy of itself that it
  ends with `Child.kill` (`TerminateProcess`), as the two-stage worker's stage 1 relays stage
  2's (`killSelf`).
* `hang` (or the argument `--hang`): sleep for 30 s, then exit 98 (the suite kills it first).

An unknown action exits with 97, an unreadable file with 96.
-/

namespace SafePdf.Tests.FakeWorker

/-- Ends this process from outside on POSIX (a death by `SIGKILL`); returns only if that
failed. On Windows, the shape of the two-stage worker (Decisions (20.4)) instead: this process
(stage 1) starts a copy of itself that hangs (`--hang`), ends it with `Child.kill`
(`TerminateProcess`), and exits with its exit code, as stage 1 relays stage 2's. (`taskkill`
does not work from the fake's empty environment: measured on `windows-latest`, task 20.5.) -/
def killSelf : IO UInt32 := do
  if System.Platform.isWindows then
    let child ← IO.Process.spawn
      { cmd := (← IO.appPath).toString, args := #["--hang"]
        stdin := .null, stdout := .null, stderr := .null }
    IO.sleep 200
    child.kill
    child.wait
  else
    let pid ← IO.Process.getPID
    let child ← IO.Process.spawn
      { cmd := "/bin/sh", args := #["-c", s!"kill -9 {pid}"]
        stdin := .null, stdout := .null, stderr := .null }
    discard child.wait
    IO.sleep 10000
    return 99

/-- The fake: reads `<appPath without extension>.fake` and acts on it (see the module doc). -/
def run (args : List String) : IO UInt32 := do
  if args == ["--hang"] then IO.sleep 30000; return 98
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
  | ["kill"] => killSelf
  | ["hang"] => IO.sleep 30000; return 98
  | _ => return 97

end SafePdf.Tests.FakeWorker

/-- The fake worker's entry point. -/
def main (args : List String) : IO UInt32 := SafePdf.Tests.FakeWorker.run args
