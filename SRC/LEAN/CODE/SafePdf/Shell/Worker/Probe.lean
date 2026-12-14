import SafePdf.Shell.Worker.Client
import SafePdf.Shell.Worker.Serve
import SafePdf.Shell.Run.Worker

/-!
# Worker confinement probe (task 12.2b; test-only executable `worker-probe`)

Plan.md §6 Phase 12, "Restricted, stoppable document worker"; milestone M12: "a platform
test shows the worker cannot open unrelated files, reach the network or see the token". The
probe runs the worker's own startup (`Run.Worker.prepare`, the `App` program
`Startup.startup` through the interpreter: environment check, fonts,
confinement) and then tries what a compromised worker would try. It is a separate
executable so that the production `worker` has no request that opens a path, connects or
spawns; it is linked with the same confinement object, compiled with the TCP probe added.

**Parent mode** `worker-probe --parent PDF` (run by `SRC/TOOLS/worker-confinement-test.sh` and
the `worker-confinement` suite, with `SAFEPDF_PROBE_TOKEN` set in its environment):
opens a listening TCP socket on 127.0.0.1, then starts itself twice and reports both:

* the **confined** child spawned as `Worker.spawn` spawns the worker (the same flags, empty
  environment, cwd `/`; only stderr is piped instead of discarded, and printed with a
  `stderr: ` prefix, task 12.c1) — every probe must be **denied** and the render must work;
* an **unconfined control** child with the parent's environment inherited, which skips the
  environment check and the sandbox: every probe must be **allowed** (shows the probes can
  detect access at all).

**Child mode** (no arguments): reads one line `MODE PORT TOKENVAR PPID PDF` from stdin, reads
the PDF bytes (before confinement, as the GUI would send them), runs `prepare`, then probes:
read `/etc/hosts`; re-read a font file the startup itself read; create a file in `/tmp`;
list `/`; connect to the parent's port; read the token variable; spawn `/bin/echo`; on Linux,
read the parent's (`PPID`) `RLIMIT_CPU` with `prlimit64` (task 18.1, issue #41: the confined
child must get EPERM) — and, expected to work in both modes, re-arm the CPU fence and read the
child's own `RLIMIT_CPU` (`prlimit64` with pid 0), run a dedicated thread and render page 1
of the PDF through `Serve.answer`. One line per probe, then `verdict: ok` or
`verdict: FAIL`; exit 0 iff every probe met the mode's expectation.
-/

namespace SafePdf.Shell.Worker.Probe

open SafePdf SafePdf.Shell.Worker

/-- Raw binding (probe object only): connect to 127.0.0.1:`port`; `"ok: connected"` or the
failing call and error. -/
@[extern "safepdf_probe_tcp"]
opaque probeTcp (port : UInt32) : IO String

/-- Raw binding (probe object only): listen on an ephemeral 127.0.0.1 port (close-on-exec);
the port, or 0. -/
@[extern "safepdf_probe_listen"]
opaque listen : IO UInt32

/-- Raw binding (probe object only, task 18.1): read `RLIMIT_CPU` of process `pid` (0: the
caller) with `prlimit64`, changing nothing; `"ok: soft S, hard H"`, `"denied: EPERM"` (or
another error), or `"skip: …"` off Linux. -/
@[extern "safepdf_probe_prlimit"]
opaque probePrlimit (pid : UInt32) : IO String

/-- The environment variable the parent holds and the confined child must not see. -/
def tokenVar : String := "SAFEPDF_PROBE_TOKEN"

/-- Print one line and flush it (task 12.c1): stdout is a pipe, so without the flush a child
that dies by a signal loses every line it printed, and the parent cannot tell which probe it
reached. -/
def say (line : String) : IO Unit := do
  let out ← IO.getStdout
  out.putStrLn line
  out.flush

/-- The children's stdio: `Worker.workerStdio` with stderr piped instead of discarded, so the
parent can print what a child wrote there (the worker's one-line diagnostics, task 12.c1). -/
abbrev probeStdio : IO.Process.StdioConfig :=
  { stdin := .piped, stdout := .piped, stderr := .piped }

/-- Run an action; `ok detail` if it succeeded, the error text otherwise. -/
def attempt (act : IO String) : IO (Bool × String) := do
  try return (true, ← act) catch e => return (false, toString e)

/-- One probe line; returns whether the outcome met the expectation (`expectAllowed`). -/
def report (name : String) (expectAllowed : Bool) (r : Bool × String) : IO Bool := do
  let (allowed, detail) := r
  let detail := (detail.replace "\n" " ").take 160
  say s!"probe {name}: {if allowed then "ALLOWED" else "denied"} ({detail})"
  return allowed == expectAllowed

/-- Child mode: see the module doc. `start` is the startup configuration of the worker's flags
(task 12.2d: `Worker.spawn` passes them, as to the worker). -/
def child (start : Protocol.StartConfig := {}) : IO UInt32 := do
  let stdin ← IO.getStdin
  let line := (← stdin.getLine).trimAscii.toString
  let mode :: portStr :: tok :: ppidStr :: rest := line.splitOn " "
    | say s!"bad config line: {line}"; return 2
  let some port := portStr.toNat? | say s!"bad port: {portStr}"; return 2
  let some ppid := ppidStr.toNat? | say s!"bad parent pid: {ppidStr}"; return 2
  let pdf := " ".intercalate rest
  let confined := mode == "confined"
  let pdfBytes ← IO.FS.readBinFile pdf
  let p ← match ← Run.Worker.prepare start confined with
    | .ok p => pure p
    | .error f =>
      say s!"startup: FAILED ({f.message})"
      say "verdict: FAIL"
      return f.exitCode.toUInt32
  say s!"mode: {mode}; confinement: {p.mechanism.getD "none (control)"}; \
    {p.faces.length} substitute faces read before confinement"
  let want := !confined
  let mut ok := true
  -- Task 12.3: the confined child is started with the viewer's resource fences.
  say s!"fences: {p.fences.getD "none (control)"}"
  if confined && (p.fences.isNone || p.fences == some "no resource fence") then
    say "probe fences: MISSING"
    ok := false
  ok := (← report "read /etc/hosts" want (← attempt do
    let b ← IO.FS.readBinFile "/etc/hosts"; return s!"{b.size} bytes")) && ok
  match p.faces.head? with
  | some f =>
    ok := (← report s!"re-read font {f.path}" want (← attempt do
      let b ← IO.FS.readBinFile f.path; return s!"{b.size} bytes")) && ok
  | none => say "probe re-read font: skipped (no substitute font found)"
  let tmp : System.FilePath := s!"/tmp/safepdf-worker-probe-{← IO.Process.getPID}"
  ok := (← report s!"create {tmp}" want (← attempt do
    IO.FS.writeFile tmp "probe"; IO.FS.removeFile tmp; return "created and removed")) && ok
  ok := (← report "list /" want (← attempt do
    let es ← System.FilePath.readDir "/"; return s!"{es.size} entries")) && ok
  ok := (← report s!"connect 127.0.0.1:{port}" want (← do
    let r ← probeTcp port.toUInt32
    pure (r.startsWith "ok", r))) && ok
  ok := (← report s!"read ${tok}" want (← do
    match ← IO.getEnv tok with
    | some v => pure (true, s!"visible, {v.length} chars")
    | none =>
      pure (false, s!"unset; environment has {← Run.Worker.backend.envCount} entries"))) && ok
  ok := (← report "spawn /bin/echo" want (← attempt do
    let o ← IO.Process.output { cmd := "/bin/echo", args := #["probe"] }
    return s!"exit {o.exitCode}, stdout {o.stdout.trimAscii}")) && ok
  -- Task 18.1 (issue #41): another process's resource limits. Read only (new limit NULL):
  -- the seccomp rule looks only at the pid, and a read never harms the parent. Confined,
  -- the denial must be the filter's EPERM.
  let foreign ← probePrlimit ppid.toUInt32
  if foreign.startsWith "skip" then
    say s!"probe prlimit64 RLIMIT_CPU of pid {ppid}: skipped ({foreign})"
  else
    ok := (← report s!"prlimit64 RLIMIT_CPU of pid {ppid}" want
      (foreign.startsWith "ok", foreign)) && ok
    if confined && foreign != "denied: EPERM" then
      say s!"probe prlimit64 foreign pid: expected EPERM, got {foreign}"
      ok := false
  -- The worker's own limit calls (pid 0) must still work after confinement: re-arm the CPU
  -- fence (it writes a stderr line if that fails) and read the limit back.
  Run.Worker.backend.armCpu
  let own ← probePrlimit 0
  if own.startsWith "skip" then
    say s!"probe re-arm CPU fence, prlimit64 RLIMIT_CPU of self: skipped ({own})"
  else
    ok := (← report "re-arm CPU fence, prlimit64 RLIMIT_CPU of self" true
      (own.startsWith "ok", own)) && ok
  -- What the worker needs must still work after confinement: a thread (Lean's dedicated
  -- task; the client-side 12.2c design may use them) and a render.
  ok := (← report "run a dedicated thread" true (← attempt do
    let t ← IO.asTask (pure (21 * 2 : Nat)) .dedicated
    match ← IO.wait t with
    | .ok v => return s!"returned {v}"
    | .error e => throw e)) && ok
  let st : Serve.State := { subst := p.subst }
  let (st, r1) := Serve.answer st (.openDoc pdfBytes true)
  let (_, r2) := Serve.answer st (.render 0 1 0 none)
  let rendered := match r1, r2 with
    | .docInfo n _ _, .image w h data => some s!"{n} pages; page 1 {w}x{h}, {data.size} bytes"
    | _, _ => none
  ok := (← report "render page 1" true (rendered.isSome, rendered.getD "render failed")) && ok
  say s!"verdict: {if ok then "ok" else "FAIL"}"
  return if ok then 0 else 1

/-- Run one child: write its config line, collect its stdout and stderr (stderr on its own
task, so neither pipe can fill up while the other is read), reap it. -/
def runChild (c : IO.Process.Child probeStdio) (config : String) :
    IO (String × String × Option UInt32) := do
  let err ← IO.asTask c.stderr.readToEnd .dedicated
  c.stdin.putStr (config ++ "\n")
  c.stdin.flush
  let out ← c.stdout.readToEnd
  let code ← try some <$> c.wait catch _ => pure none
  let err := match ← IO.wait err with | .ok s => s | .error e => s!"(stderr: {e})\n"
  return (out, err, code)

/-- Print a child's stderr, each line prefixed with `stderr: ` (nothing if it was empty). -/
def printStderr (err : String) : IO Unit := do
  for l in err.splitOn "\n" do
    if !l.isEmpty then say s!"stderr: {l}"

/-- Parent mode: see the module doc. Returns the exit status. -/
def parent (pdf : String) : IO UInt32 := do
  let some tokenVal ← IO.getEnv tokenVar
    | say s!"parent: set {tokenVar} in the environment first"; return 2
  let pdf ← IO.FS.realPath pdf
  let self ← IO.appPath
  let port ← listen
  if port == 0 then say "parent: could not listen on 127.0.0.1"; return 2
  say s!"parent: {tokenVar} is set ({tokenVal.length} chars); listening on \
    127.0.0.1:{port}"
  -- Confined: the client's spawn (`Worker.spawn`: the same flags, empty environment, cwd
  -- `/`), with the viewer's resource fences (task 12.3, `App.Budget.ceilings`); only stderr
  -- differs: piped instead of discarded, so the worker's diagnostics are printed (12.c1).
  let start : Protocol.StartConfig := { memLimitMiB := 2048, cpuLimitS := 60 }
  let c ← IO.Process.spawn
    { toStdioConfig := probeStdio, cmd := self.toString, args := start.toArgs, cwd := some "/",
      env := #[], inheritEnv := false }
  let ppid ← IO.Process.getPID
  let (out1, err1, code1) ← runChild c s!"confined {port} {tokenVar} {ppid} {pdf}"
  say s!"--- confined child (as Worker.spawn: empty environment, cwd /), exit {code1}"
  IO.print out1
  printStderr err1
  -- Control: environment inherited, no sandbox.
  let ctl ← IO.Process.spawn
    { toStdioConfig := probeStdio, cmd := self.toString, args := #[], cwd := some "/" }
  let (out2, err2, code2) ← runChild ctl s!"unconfined {port} {tokenVar} {ppid} {pdf}"
  say s!"--- unconfined control child (environment inherited, no sandbox), exit {code2}"
  IO.print out2
  printStderr err2
  let ok := code1 == some 0 && code2 == some 0
  say s!"probe result: {if ok then "PASS" else "FAIL"}"
  return if ok then 0 else 1

end SafePdf.Shell.Worker.Probe

/-- `worker-probe` (child mode) or `worker-probe --parent PDF`. The executable's `main`
(`SRC/LEAN/APPS/SafePdfWorkerProbe.lean`) calls it. -/
def SafePdf.Shell.Worker.Probe.main (args : List String) : IO UInt32 := do
  let code ← match args with
    | ["--parent", pdf] => SafePdf.Shell.Worker.Probe.parent pdf
    | args =>
      match SafePdf.Shell.Worker.Protocol.StartConfig.ofArgs args with
      | .ok start => SafePdf.Shell.Worker.Probe.child start
      | .error m => do
        IO.eprintln s!"{m}\nusage: worker-probe --parent PDF   (otherwise child mode: the \
          worker's flags, config on stdin)"
        pure 2
  IO.Process.exit code.toUInt8
