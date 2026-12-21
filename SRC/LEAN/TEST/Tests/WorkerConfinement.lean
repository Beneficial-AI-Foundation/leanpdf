import LeanPdf.Shell.Worker.ExeName

/-!
# Worker confinement suite (task 12.2b)

Plan.md §6 Phase 12, "Restricted, stoppable document worker"; milestone M12 "a platform
test shows the worker cannot open unrelated files, reach the network or see the token".
Drives the built executables (default targets `worker` and `worker-probe`):

* the production `worker` started with a **non-empty environment** refuses to serve: exit
  status 3, nothing on stdout;
* `worker-probe --parent` (see `LeanPdf.Shell.Worker.Probe`), run with
  `LEANPDF_PROBE_TOKEN` in its environment: the child started exactly like the client starts
  the worker is confined (file reads, a file re-read after startup, file creation, directory
  listing, a TCP connect to 127.0.0.1, the token variable and process spawning all denied;
  a thread and a render still work), and the unconfined control child is allowed all of
  them. On Linux (task 18.1, issue #41) the confined child's `prlimit64` on the parent's pid
  fails with the filter's EPERM, while its own (pid 0) re-arms the CPU fence and reads its
  limit back; the control child may read the parent's limit. `SRC/TOOLS/worker-confinement-test.sh` runs the same probe and prints every line.
* Windows (task 20.4): the confined child (the worker's stage 2, in the AppContainer
  `LeanPDF.Worker` and the job object) is denied the user file, a repository file, creating
  a file in and listing the user's temporary directory, the parent's port, listening, the
  token, `cmd.exe` and opening the parent process; an OS file (`hosts`) may be read
  (contained) or denied (measured on windows-latest: denied). Three weakened workers (no AppContainer, one capability, no job UI
  restrictions) refuse to serve with exit status 4.
* Windows, task 21.5b (ledger Decisions 2026-12-15 (21.5b)): the confinement line says
  "dynamic code prohibited", or under x64 emulation on an ARM64 machine "dynamic code allowed
  (x64 emulation …)"; on a GitHub x64 runner (`RUNNER_ARCH=X64`) it must be the former. A worker
  started with only `PROCESSOR_ARCHITECTURE=AMD64` exits 3 natively and serves under emulation
  (Windows adds that entry itself there); with a second entry it exits 3 everywhere.

Rendering through the confined worker is also covered by the `worker` suite (renders
byte-equal to in-process rendering), since every `worker` now confines itself.
-/

namespace LeanPdf.Tests.WorkerConfinement

/-- Report a failed check. -/
def check (what : String) (ok : Bool) : IO Nat := do
  if ok then return 0
  IO.println s!"  FAIL worker-confinement: {what}"
  return 1

/-- A built executable (absolute path), if present (`name.exe` on Windows). -/
def exe (name : String) : IO (Option System.FilePath) := do
  let p : System.FilePath := ".lake/build/bin" / LeanPdf.Shell.Worker.exeFileName name
  if ← p.pathExists then return some (← IO.FS.realPath p) else return none

/-- The production worker refuses a non-empty environment (the test runner's own, plus a
token). Not `inheritEnv := false` with a non-empty `env`: in Lean 4.36 that spawn crashes
the child (SIGSEGV even for `/usr/bin/env`, task 12.2b). -/
def refusesEnvironment (w : System.FilePath) : IO Nat := do
  let out ← IO.Process.output
    { cmd := w.toString, cwd := some "/", env := #[("LEANPDF_PROBE_TOKEN", some "secret")],
      stdin := .null }
  let mut f := 0
  f := f + (← check s!"worker with an environment exits 3 (got {out.exitCode})" (out.exitCode == 3))
  f := f + (← check "worker with an environment writes nothing to stdout" out.stdout.isEmpty)
  return f

/-- Task 20.4, Windows: the named denials of the confined child (the AppContainer and job
object of the two-stage worker), the OS file it may read (contained, not denied), and the
three weakened workers that must refuse to serve (exit 4). -/
def windowsChecks (conf lines : List String) : IO Nat := do
  let line (pre : String) := conf.filter (·.startsWith s!"probe {pre}")
  let deniedOne (what pre : String) : IO Nat := do
    check s!"confined child: {what} denied ({line pre})"
      ((line pre).length == 1 && (line pre).all (·.contains ": denied ("))
  let mut f := 0
  -- An OS file: contained (readable) or denied, either passes; the probe line says which.
  f := f + (← check s!"confined child: the OS file probe ran ({line "read OS file"})"
    ((line "read OS file").length == 1))
  f := f + (← deniedOne "the user file" "read user file")
  f := f + (← deniedOne "a repository file" "read repository file")
  f := f + (← deniedOne "a file in the user's temporary directory" "create ")
  f := f + (← deniedOne "listing the user's temporary directory" "list ")
  f := f + (← deniedOne "connecting to the parent's port" "connect 127.0.0.1:")
  f := f + (← deniedOne "listening" "listen on 127.0.0.1")
  f := f + (← deniedOne "the token" "read $")
  f := f + (← deniedOne "process creation (cmd.exe)" "spawn ")
  f := f + (← deniedOne "opening the parent process" "open process ")
  f := f + (← check "confined child: the confinement is the AppContainer + job object"
    (conf.any fun l => l.startsWith "mode: confined; confinement: Windows AppContainer LeanPDF.Worker"))
  let refusals := lines.filter (·.startsWith "refusal ")
  f := f + (← check s!"three weakened workers refuse to serve with exit 4 ({refusals})"
    (refusals.length == 3 && refusals.all (·.contains ": ok (exit (some 4);")))
  return f

/-- Task 21.5b, Windows: the dynamic-code mitigation as the confinement line reports it, and the
stage-1 exception for x64 emulation (exactly the one entry Windows adds, nothing more). -/
def windowsEmulationChecks (w : System.FilePath) (conf : List String) : IO Nat := do
  let mode := conf.filter (·.startsWith "mode: confined; confinement: Windows AppContainer")
  let emulated := mode.any (·.contains "dynamic code allowed (x64 emulation on an ARM64 machine)")
  let mut f := 0
  f := f + (← check s!"confined child: dynamic code prohibited, or allowed only under x64 emulation ({mode})"
    (mode.length == 1 && (emulated || mode.all (·.contains "dynamic code prohibited"))))
  if (← IO.getEnv "RUNNER_ARCH") == some "X64" then
    f := f + (← check "a GitHub x64 runner is not detected as x64 emulation" (!emulated))
  let spawn (env : Array (String × Option String)) := IO.Process.output
    { cmd := w.toString, cwd := some "/", env, inheritEnv := false, stdin := .null }
  let one ← spawn #[("PROCESSOR_ARCHITECTURE", some "AMD64")]
  f := f + (← if emulated then
      check s!"x64 emulation: PROCESSOR_ARCHITECTURE=AMD64 alone is accepted (exit {one.exitCode}, {one.stderr})"
        (one.exitCode == 0)
    else
      check s!"native: PROCESSOR_ARCHITECTURE=AMD64 alone exits 3 (got {one.exitCode})"
        (one.exitCode == 3))
  let two ← spawn #[("PROCESSOR_ARCHITECTURE", some "AMD64"), ("LEANPDF_PROBE_TOKEN", some "secret")]
  f := f + (← check s!"PROCESSOR_ARCHITECTURE=AMD64 and a second entry exit 3 (got {two.exitCode})"
    (two.exitCode == 3))
  return f

/-- The probe: every confined attempt denied, every control attempt allowed. -/
def probe (w p : System.FilePath) : IO Nat := do
  let pdf ← IO.FS.realPath "SRC/TEST/golden/text/latin.pdf"
  let out ← IO.Process.output
    { cmd := p.toString, args := #["--parent", pdf.toString], stdin := .null
      env := #[("LEANPDF_PROBE_TOKEN", some "probe-token-value")] }
  let lines := out.stdout.splitOn "\n"
  -- Split at the control child's header: the confined part comes first.
  let (conf, ctl) := lines.span (!·.startsWith "--- unconfined")
  let probes (ls : List String) := ls.filter (·.startsWith "probe ")
  let denied (ls : List String) := (probes ls).filter (·.contains ": denied (")
  let mut f := 0
  f := f + (← check s!"probe exits 0 (got {out.exitCode}):\n{out.stdout}{out.stderr}"
    (out.exitCode == 0))
  f := f + (← check "probe reports PASS" (lines.contains "probe result: PASS"))
  -- Seven attempts must be denied in the confined child (six if no substitute font exists).
  f := f + (← check s!"confined child: ≥ 6 denied probes (got {(denied conf).length})"
    ((denied conf).length ≥ 6))
  f := f + (← check "control child: no denied probe" ((denied ctl).isEmpty))
  f := f + (← check "confined child: render still works"
    (conf.any (·.startsWith "probe render page 1: ALLOWED")))
  -- Task 18.1 (issue #41): prlimit64 only on the calling process (Linux; macOS and Windows
  -- have none).
  if !System.Platform.isOSX && !System.Platform.isWindows then
    let foreign (ls : List String) := ls.filter (·.startsWith "probe prlimit64 RLIMIT_CPU of pid")
    f := f + (← check "confined child: prlimit64 on the parent's pid denied with EPERM"
      ((foreign conf).length == 1 && (foreign conf).all (·.contains ": denied (denied: EPERM)")))
    f := f + (← check "control child: prlimit64 on the parent's pid allowed"
      ((foreign ctl).length == 1 && (foreign ctl).all (·.contains ": ALLOWED (ok: ")))
    f := f + (← check "confined child: CPU fence re-armed and own limit read (prlimit64 pid 0)"
      (conf.any (·.startsWith "probe re-arm CPU fence, prlimit64 RLIMIT_CPU of self: ALLOWED")))
  if System.Platform.isWindows then
    f := f + (← windowsChecks conf lines)
    f := f + (← windowsEmulationChecks w conf)
  return f

/-- Run the suite. -/
def run : IO Nat := do
  let some w ← exe "worker"
    | check "worker executable at .lake/build/bin/worker (run `lake build worker`)" false
  let some p ← exe "worker-probe"
    | check "probe executable at .lake/build/bin/worker-probe (run `lake build worker-probe`)"
        false
  return (← refusesEnvironment w) + (← probe w p)

end LeanPdf.Tests.WorkerConfinement
