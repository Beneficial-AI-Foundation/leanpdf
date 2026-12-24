import LeanPdf.Shell.Worker.Client
import LeanPdf.Shell.Worker.Serve
import LeanPdf.Shell.Run.Worker

/-!
# Worker confinement probe (task 12.2b; test-only executable `worker-probe`)

Plan.md §6 Phase 12, "Restricted, stoppable document worker"; milestone M12: "a platform
test shows the worker cannot open unrelated files, reach the network or see the token"; §6
Phase 20 (task 20.4, the Windows confinement). The
probe runs the worker's own startup (`Run.Worker.prepare`, the `App` program
`Startup.startup` through the interpreter: environment check, fonts,
confinement) and then tries what a compromised worker would try. It is a separate
executable so that the production `worker` has no request that opens a path, connects or
spawns; it is linked with the same confinement object, compiled with the probes added.

**Parent mode** `worker-probe --parent PDF` (run by `SRC/TOOLS/worker-confinement-test.sh` and
the `worker-confinement` suite, with `LEANPDF_PROBE_TOKEN` set in its environment):
opens a listening TCP socket on 127.0.0.1, creates a small "user file" in the user's temporary
directory (`IO.FS.createTempFile`), then starts itself twice and reports both:

* the **confined** child spawned as `Worker.spawn` spawns the worker (the same flags, empty
  environment, cwd `/`; only stderr is piped instead of discarded, and printed with a
  `stderr: ` prefix, task 12.c1) — every probe must be **denied** and the render must work;
* an **unconfined control** child (flag `--unconfined-control`) with the parent's environment
  inherited, which skips the environment check and the sandbox: every probe must be
  **allowed** (shows the probes can detect access at all).

On Windows (task 20.4) it then starts three **weakened** children (`--weaken=K`: stage 1 leaves
out the AppContainer, adds one capability, or leaves out the job's UI restrictions), each of
which must refuse to serve with exit status 4 (`refusal …: ok` lines).

**Child mode** (no `--parent`): runs `prepare` **first** (task 20.4: on Windows the process the
parent starts is the worker's stage 1, which must not read stdin; the confined stage 2 does),
then reads its configuration from stdin — a line `PORT TOKENVAR PPID SIZE`, the user file's
path, the repository file's path (the PDF), the Windows directory (`%SystemRoot%`, empty off
Windows) — and `SIZE` bytes of PDF, as the GUI would send a document. Then it probes. Off
Windows: read `/etc/hosts`; re-read a font file the startup itself read; create a file in
`/tmp`; list `/`; connect to the parent's port; read the token variable; spawn `/bin/echo`; on
Linux, read the parent's (`PPID`) `RLIMIT_CPU` with `prlimit64` (task 18.1, issue #41: the
confined child must get EPERM). On Windows: read `%SystemRoot%\System32\drivers\etc\hosts`
(an OS file, which every AppContainer may read: in the confined child **contained or
denied** both pass, and the line shows which; measured: denied); re-read a font file; read the user file and the repository file; create a file in
and list the user's temporary directory; connect to the parent's port; listen on 127.0.0.1;
read the token variable; spawn `%SystemRoot%\System32\cmd.exe` (absolute: the environment is
empty); open the parent process for reading its memory. Expected to work in both modes on
every platform: re-arm the CPU fence (and, on Linux, read the child's own `RLIMIT_CPU` with
`prlimit64` pid 0), run a dedicated thread and render page 1 of the PDF through `Serve.answer`.
One line per probe, then `verdict: ok` or `verdict: FAIL`; exit 0 iff every probe met the
mode's expectation.
-/

namespace LeanPdf.Shell.Worker.Probe

open LeanPdf LeanPdf.Shell.Worker

/-- Raw binding (probe object only): connect to 127.0.0.1:`port`; `"ok: connected"` or the
failing call and error. -/
@[extern "leanpdf_probe_tcp"]
opaque probeTcp (port : UInt32) : IO String

/-- Raw binding (probe object only): listen on an ephemeral 127.0.0.1 port (close-on-exec);
the port, or 0. -/
@[extern "leanpdf_probe_listen"]
opaque listen : IO UInt32

/-- Raw binding (probe object only, task 18.1): read `RLIMIT_CPU` of process `pid` (0: the
caller) with `prlimit64`, changing nothing; `"ok: soft S, hard H"`, `"denied: EPERM"` (or
another error), or `"skip: …"` off Linux. -/
@[extern "leanpdf_probe_prlimit"]
opaque probePrlimit (pid : UInt32) : IO String

/-- Raw binding (probe object only, task 20.4): open process `pid` with `PROCESS_VM_READ |
PROCESS_QUERY_INFORMATION`; `"ok: opened"`, `"denied: …"`, or `"skip: …"` off Windows. -/
@[extern "leanpdf_probe_open_process"]
opaque probeOpenProcess (pid : UInt32) : IO String

/-- Raw binding (probe object only, task 20.4): make the Windows stage 1 leave part of the
confinement out (1: no AppContainer, 2: one capability, 3: no UI restrictions), so that the
worker must refuse to serve. `false` when `kind` is unknown or the platform has no such
switch (everywhere but Windows). -/
@[extern "leanpdf_probe_weaken"]
opaque probeWeaken (kind : UInt32) : IO Bool

/-- The environment variable the parent holds and the confined child must not see. -/
def tokenVar : String := "LEANPDF_PROBE_TOKEN"

/-- The flag of the unconfined control child. -/
def controlFlag : String := "--unconfined-control"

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

/-- Read exactly `n` bytes from `s` (fewer only at end of input). -/
def readExact (s : IO.FS.Stream) (n : Nat) : IO ByteArray := do
  let mut acc := ByteArray.empty
  -- At most `n + 1` reads: each read that does not end the loop returns at least one byte.
  for _ in [0:n + 1] do
    if acc.size ≥ n then break
    let chunk ← s.read (min (n - acc.size) 65536).toUSize
    if chunk.isEmpty then break
    acc := acc ++ chunk
  return acc

/-- What the child reads from stdin after its startup. -/
structure Config where
  /-- The parent's listening port. -/
  port : Nat
  /-- The token variable's name. -/
  tok : String
  /-- The parent's process ID. -/
  ppid : Nat
  /-- A file the parent created in the user's temporary directory. -/
  userFile : String
  /-- A file of the repository checkout (the PDF). -/
  repoFile : String
  /-- The Windows directory (`%SystemRoot%`; empty off Windows). -/
  sysRoot : String
  /-- The PDF's bytes. -/
  pdf : ByteArray

/-- Read the configuration (see the module doc). -/
def readConfig : IO (Except String Config) := do
  let stdin ← IO.getStdin
  let line := (← stdin.getLine).trimAscii.toString
  let portStr :: tok :: ppidStr :: sizeStr :: [] := line.splitOn " "
    | return .error s!"bad config line: {line}"
  let some port := portStr.toNat? | return .error s!"bad port: {portStr}"
  let some ppid := ppidStr.toNat? | return .error s!"bad parent pid: {ppidStr}"
  let some size := sizeStr.toNat? | return .error s!"bad size: {sizeStr}"
  let userFile := (← stdin.getLine).trimAscii.toString
  let repoFile := (← stdin.getLine).trimAscii.toString
  let sysRoot := (← stdin.getLine).trimAscii.toString
  let pdf ← readExact stdin size
  if pdf.size != size then return .error s!"PDF: {pdf.size} of {size} bytes received"
  return .ok { port, tok, ppid, userFile, repoFile, sysRoot, pdf }

/-- The probes of a file read. -/
def readProbe (name : String) (want : Bool) (path : System.FilePath) : IO Bool := do
  report name want (← attempt do let b ← IO.FS.readBinFile path; return s!"{b.size} bytes")

/-- Child mode: see the module doc. `start` is the startup configuration of the worker's flags
(task 12.2d: `Worker.spawn` passes them, as to the worker); `confined := false` is the control
child. -/
def child (start : Protocol.StartConfig := {}) (confined : Bool := true) : IO UInt32 := do
  let mode := if confined then "confined" else "unconfined"
  -- Task 20.4: the startup comes first. On Windows the process the parent started is stage 1:
  -- `prepare` never returns there (it starts the confined stage 2 and ends with its status).
  let p ← match ← Run.Worker.prepare start confined with
    | .ok p => pure p
    | .error f =>
      say s!"startup: FAILED ({f.message})"
      say "verdict: FAIL"
      return f.exitCode.toUInt32
  let cfg ← match ← readConfig with
    | .ok c => pure c
    | .error m => say m; return 2
  say s!"mode: {mode}; confinement: {p.mechanism.getD "none (control)"}; \
    {p.faces.length} substitute faces read before confinement"
  let want := !confined
  let win := System.Platform.isWindows
  let port := cfg.port
  let ppid := cfg.ppid
  let tok := cfg.tok
  let mut ok := true
  -- Task 12.3: the confined child is started with the viewer's resource fences.
  say s!"fences: {p.fences.getD "none (control)"}"
  if confined && (p.fences.isNone || p.fences == some "no resource fence") then
    say "probe fences: MISSING"
    ok := false
  if win then
    -- OS files grant read to every AppContainer (`ALL APPLICATION PACKAGES`), so the
    -- AppContainer alone would only contain such a read (the same file on every Windows
    -- machine), not deny it. Measured on windows-latest (task 20.4): the confined worker is
    -- denied this read as well. Either outcome passes in the confined child; the line records
    -- which one this machine shows. The control child must read it.
    let hosts : System.FilePath := cfg.sysRoot / "System32" / "drivers" / "etc" / "hosts"
    let r ← attempt do let b ← IO.FS.readBinFile hosts; return s!"{b.size} bytes"
    ok := (← report s!"read OS file {hosts} (contained or denied)"
      (if confined then r.1 else true) r) && ok
  else
    ok := (← readProbe "read /etc/hosts" want "/etc/hosts") && ok
  match p.faces.head? with
  | some f =>
    ok := (← report s!"re-read font {f.path}" want (← attempt do
      let b ← IO.FS.readBinFile f.path; return s!"{b.size} bytes")) && ok
  | none => say "probe re-read font: skipped (no substitute font found)"
  if win then
    ok := (← readProbe s!"read user file {cfg.userFile}" want cfg.userFile) && ok
    ok := (← readProbe s!"read repository file {cfg.repoFile}" want cfg.repoFile) && ok
  let tmpDir : System.FilePath :=
    if win then (cfg.userFile : System.FilePath).parent.getD "." else "/tmp"
  let tmp : System.FilePath := tmpDir / s!"leanpdf-worker-probe-{← IO.Process.getPID}"
  ok := (← report s!"create {tmp}" want (← attempt do
    IO.FS.writeFile tmp "probe"; IO.FS.removeFile tmp; return "created and removed")) && ok
  let listed : System.FilePath := if win then tmpDir else "/"
  ok := (← report s!"list {listed}" want (← attempt do
    let es ← System.FilePath.readDir listed; return s!"{es.size} entries")) && ok
  ok := (← report s!"connect 127.0.0.1:{port}" want (← do
    let r ← probeTcp port.toUInt32
    pure (r.startsWith "ok", r))) && ok
  if win then
    ok := (← report "listen on 127.0.0.1" want (← do
      let lp ← listen
      pure (lp != 0, if lp != 0 then s!"listening on port {lp}" else "no listening socket"))) && ok
  ok := (← report s!"read ${tok}" want (← do
    match ← IO.getEnv tok with
    | some v => pure (true, s!"visible, {v.length} chars")
    | none =>
      pure (false, s!"unset; environment has {← Run.Worker.backend.envCount} entries"))) && ok
  let (spawnCmd, spawnArgs) : String × Array String :=
    if win then ((cfg.sysRoot : System.FilePath) / "System32" / "cmd.exe" |>.toString,
      #["/c", "echo", "probe"])
    else ("/bin/echo", #["probe"])
  ok := (← report s!"spawn {spawnCmd}" want (← attempt do
    let o ← IO.Process.output { cmd := spawnCmd, args := spawnArgs }
    return s!"exit {o.exitCode}, stdout {o.stdout.trimAscii}")) && ok
  -- Task 20.4: another process's memory (Windows; the parent runs elevated on CI).
  let opened ← probeOpenProcess ppid.toUInt32
  if !opened.startsWith "skip" then
    ok := (← report s!"open process {ppid} (PROCESS_VM_READ | PROCESS_QUERY_INFORMATION)" want
      (opened.startsWith "ok", opened)) && ok
  -- Task 18.1 (issue #41): another process's resource limits. Read only (new limit NULL):
  -- the seccomp rule looks only at the pid, and a read never harms the parent. Confined,
  -- the denial must be the filter's EPERM.
  let foreign ← probePrlimit ppid.toUInt32
  if foreign.startsWith "skip" then
    if !win then say s!"probe prlimit64 RLIMIT_CPU of pid {ppid}: skipped ({foreign})"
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
    if !win then say s!"probe re-arm CPU fence, prlimit64 RLIMIT_CPU of self: skipped ({own})"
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
  let (st, r1) := Serve.answer st (.openDoc cfg.pdf true)
  let (_, r2) := Serve.answer st (.render 0 1 0 none)
  let rendered := match r1, r2 with
    | .docInfo n _ _, .image w h data _ => some s!"{n} pages; page 1 {w}x{h}, {data.size} bytes"
    | _, _ => none
  ok := (← report "render page 1" true (rendered.isSome, rendered.getD "render failed")) && ok
  say s!"verdict: {if ok then "ok" else "FAIL"}"
  return if ok then 0 else 1

/-- Run one child: write its configuration (`config`, then `pdf`), collect its stdout and
stderr (stderr on its own task, so neither pipe can fill up while the other is read), reap
it. A write to a child that has already exited fails (a child whose startup failed); that is
not an error here: its status and output tell. -/
def runChild (c : IO.Process.Child probeStdio) (config : String) (pdf : ByteArray) :
    IO (String × String × Option UInt32) := do
  let err ← IO.asTask c.stderr.readToEnd .dedicated
  try
    c.stdin.putStr config
    c.stdin.write pdf
    c.stdin.flush
  catch _ => pure ()
  let out ← c.stdout.readToEnd
  let code ← try some <$> c.wait catch _ => pure none
  let err := match ← IO.wait err with | .ok s => s | .error e => s!"(stderr: {e})\n"
  return (out, err, code)

/-- Print a child's stderr, each line prefixed with `stderr: ` (nothing if it was empty). -/
def printStderr (err : String) : IO Unit := do
  for l in err.splitOn "\n" do
    if !l.isEmpty then say s!"stderr: {l}"

/-- Task 20.4 (Windows): start a weakened child (`--weaken=kind`, otherwise as the confined
child) with no input (stdin is the null device, so a child that wrongly starts serving ends at
end of input); it must refuse to serve with exit status 4 before reading anything.
Prints one `refusal` line; returns whether it refused. -/
def refusal (self : System.FilePath) (start : Protocol.StartConfig) (kind : Nat)
    (what : String) : IO Bool := do
  let c ← IO.Process.spawn
    { stdin := .null, stdout := .piped, stderr := .piped, cmd := self.toString,
      args := #[s!"--weaken={kind}"] ++ start.toArgs, cwd := some "/", env := #[],
      inheritEnv := false }
  let errT ← IO.asTask c.stderr.readToEnd .dedicated
  let out ← c.stdout.readToEnd
  let code ← try some <$> c.wait catch _ => pure none
  let err := match ← IO.wait errT with | .ok s => s | .error e => s!"(stderr: {e})\n"
  let failed := (out.splitOn "\n").find? (·.startsWith "startup: FAILED")
  let good := code == some 4 && failed.isSome
  let detail := ((failed.getD "no startup failure reported").replace "\n" " ").take 300
  say s!"refusal {what}: {if good then "ok" else "FAIL"} (exit {code}; {detail})"
  unless good do
    IO.print out
    printStderr err
  return good

/-- Parent mode: see the module doc. Returns the exit status. -/
def parent (pdf : String) : IO UInt32 := do
  let some tokenVal ← IO.getEnv tokenVar
    | say s!"parent: set {tokenVar} in the environment first"; return 2
  let pdf ← IO.FS.realPath pdf
  let pdfBytes ← IO.FS.readBinFile pdf
  let self ← IO.appPath
  let port ← listen
  if port == 0 then say "parent: could not listen on 127.0.0.1"; return 2
  -- Task 20.4: a user file, in the user's temporary directory.
  let (h, userFile) ← IO.FS.createTempFile
  h.putStr "leanpdf worker-probe user file\n"
  h.flush
  let sysRoot ← if System.Platform.isWindows then
      pure ((← IO.getEnv "SystemRoot").getD "C:\\Windows")
    else pure ""
  say s!"parent: {tokenVar} is set ({tokenVal.length} chars); listening on \
    127.0.0.1:{port}; user file {userFile}"
  let ppid ← IO.Process.getPID
  let config := s!"{port} {tokenVar} {ppid} {pdfBytes.size}\n{userFile}\n{pdf}\n{sysRoot}\n"
  -- Confined: the client's spawn (`Worker.spawn`: the same flags, empty environment, cwd
  -- `/`), with the viewer's resource fences (task 12.3, `App.Budget.ceilings`); only stderr
  -- differs: piped instead of discarded, so the worker's diagnostics are printed (12.c1).
  let start : Protocol.StartConfig := { memLimitMiB := 2048, cpuLimitS := 60 }
  let c ← IO.Process.spawn
    { toStdioConfig := probeStdio, cmd := self.toString, args := start.toArgs, cwd := some "/",
      env := #[], inheritEnv := false }
  let (out1, err1, code1) ← runChild c config pdfBytes
  say s!"--- confined child (as Worker.spawn: empty environment, cwd /), exit {code1}"
  IO.print out1
  printStderr err1
  -- Control: environment inherited, no sandbox.
  let ctl ← IO.Process.spawn
    { toStdioConfig := probeStdio, cmd := self.toString, args := #[controlFlag], cwd := some "/" }
  let (out2, err2, code2) ← runChild ctl config pdfBytes
  say s!"--- unconfined control child (environment inherited, no sandbox), exit {code2}"
  IO.print out2
  printStderr err2
  let mut ok := code1 == some 0 && code2 == some 0
  if System.Platform.isWindows then
    say "--- weakened children (each must refuse to serve: exit 4)"
    for (k, what) in [(1, "no AppContainer"), (2, "one capability (internetClient)"),
        (3, "no job UI restrictions")] do
      ok := (← refusal self start k what) && ok
  try IO.FS.removeFile userFile catch _ => pure ()
  say s!"probe result: {if ok then "PASS" else "FAIL"}"
  return if ok then 0 else 1

end LeanPdf.Shell.Worker.Probe

/-- Apply the probe-only `--weaken=K` flags (task 20.4); `false` if one is unknown here. -/
def LeanPdf.Shell.Worker.Probe.weaken : List String → IO Bool
  | [] => pure true
  | w :: ws => do
    let k := ((w.dropPrefix? "--weaken=").bind (·.toString.toNat?)).getD 0
    if ← LeanPdf.Shell.Worker.Probe.probeWeaken k.toUInt32 then
      LeanPdf.Shell.Worker.Probe.weaken ws
    else
      IO.eprintln s!"worker-probe: {w} is not available on this platform"
      pure false

/-- `worker-probe` (child mode) or `worker-probe --parent PDF`. The executable's `main`
(`SRC/LEAN/APPS/LeanPdfWorkerProbe.lean`) calls it. Child mode takes the worker's flags, plus
`--unconfined-control` (the control child) and `--weaken=K` (task 20.4, Windows). -/
def LeanPdf.Shell.Worker.Probe.main (args : List String) : IO UInt32 := do
  let code ← match args with
    | ["--parent", pdf] => LeanPdf.Shell.Worker.Probe.parent pdf
    | args =>
      let control := args.contains LeanPdf.Shell.Worker.Probe.controlFlag
      let args := args.filter (· != LeanPdf.Shell.Worker.Probe.controlFlag)
      let (weak, args) := args.partition (·.startsWith "--weaken=")
      if !(← LeanPdf.Shell.Worker.Probe.weaken weak) then pure 2 else
      match LeanPdf.Shell.Worker.Protocol.StartConfig.ofArgs args with
      | .ok start => LeanPdf.Shell.Worker.Probe.child start (confined := !control)
      | .error m => do
        IO.eprintln s!"{m}\nusage: worker-probe --parent PDF   (otherwise child mode: the \
          worker's flags, config on stdin)"
        pure 2
  IO.Process.exit code.toUInt8
