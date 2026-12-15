/-!
# Why the document worker stopped (task 18.9, issue #48)

Plan.md §6 "Phase 18" (exit clause 5) and §6 Phase 12 ("Restricted, stoppable document
worker"). Pure text for the GUI side: when a worker stops, both shells (the Tk viewer through
`Worker.ClientApp`, the macOS app through `Worker.Client` and `Ffi.V2`) **lead with the
kernel-reported exit status** mapped to status text (`reason`), then append the worker's last
stderr line as **untrusted detail** (`lastLine`, `describe`).

* The exit status is trustworthy: the kernel reports it (`waitpid`, `GetExitCodeProcess`). On
  Linux and macOS the Lean runtime gives a normal exit as its code and a death by signal `n` as
  `128 + n` (checked against `IO.Process.Child.wait`); our worker never exits with a code above
  128 itself there.
* Windows has no signals (task 20.5, ledger Decisions 2026-12-15 (20.1) (h)): `Child.wait`
  returns the process's exit code as it is, so the `128 + n` rule applies only off Windows
  (`reasonOn`). A crash ends the process with an NTSTATUS value (`≥ 0x80000000`, e.g.
  `0xC0000005`), shown in hex and named. The worker's `SIGABRT` handler exits with
  `exitAbort` (134, read as "SIGABRT" on every platform). The viewer's kill
  (`Child.kill` → `TerminateProcess`) leaves `windowsKillCode`, measured on the runner; it is
  the same code as the serve loop's "input ended inside a request", so on Windows that code
  names both.
* The worker's exit codes are fixed here and used by the worker itself
  (`Worker.Startup.Failure.exitCode`, `Worker.Startup.program`) and by the watchdogs of
  `SRC/NATIVE/c/worker_sandbox.c`: `exitEnvironment` (3), `exitConfinement` (4),
  `exitBadArgs` (5), `exitMemory` (6, the memory watchdog), `exitCpu` (7, the Windows CPU-time
  watchdog; POSIX uses `SIGXCPU`); the serve loop (`Worker.Serve.serveStep`) ends with 0 (end
  of input or `quit`), 1 (end of input inside a frame) or 2 (an oversized request). The
  Windows worker is two-stage (Decisions (20.4)): stage 1 ends with stage 2's exit code, so
  the client reads the same codes.
* The stderr tail is attacker-influenced once the worker has read document bytes: only its
  last `tailBytes` bytes are kept (the interpreter's `Op.workerStderr`), the last non-empty
  line is taken, and every byte outside printable ASCII becomes `?`. The text reaches the Tk
  viewer only as a quoted data word (`Op.tcl`: the status line's `-text`, a canvas item's
  `-text`), never inside an evaluated script; the macOS app shows it as a plain string.

This module is pure (no `IO`): the shells' clients and the interpreter import it.
-/

namespace SafePdf.Shell.Worker.Stop

/-- Exit code of a worker that refused to serve with an inherited (non-empty) environment
(`Startup.Failure.environment`). -/
def exitEnvironment : UInt8 := 3

/-- Exit code of a worker that could not install its resource fences or confine itself
(`Startup.Failure.confinement`; e.g. seccomp TSYNC refused under Rosetta, issue #48). -/
def exitConfinement : UInt8 := 4

/-- Exit code of a worker given an argument it does not understand (`Startup.program`). -/
def exitBadArgs : UInt8 := 5

/-- Exit code of the memory watchdog (`SRC/NATIVE/c/worker_sandbox.c`, `_exit(6)`): the footprint went
above the memory fence, or could not be read. -/
def exitMemory : UInt8 := 6

/-- Exit code of the CPU-time watchdog of the Windows worker (`SRC/NATIVE/c/worker_sandbox.c`,
`TerminateProcess` with 7; ledger Decisions 2026-12-15 (20.1) (a), (20.4)): the current request
used more CPU time than the fence allows. On Linux and macOS the CPU fence is `RLIMIT_CPU`, so
such a worker dies by `SIGXCPU` (`128 + 24`) instead. -/
def exitCpu : UInt8 := 7

/-- Exit code of the Windows worker's `SIGABRT` handler (`128 + 6`, as a POSIX death by
`SIGABRT` reads; ledger Decisions 2026-12-15 (20.1) (h)). -/
def exitAbort : UInt8 := 134

/-- The exit code of a Windows process ended by `IO.Process.Child.kill` (Lean's
`TerminateProcess` call): 1, measured on `windows-latest` (task 20.5, run 49583635681). It is
also the serve loop's "input ended inside a request" code, so on Windows `reason` names both. A
viewer that kills the
two-stage worker kills stage 1 and sees this code; the job object then ends stage 2. -/
def windowsKillCode : UInt32 := 1

/-- How many bytes of the worker's stderr are kept (the tail; `Op.workerStderr`). -/
def tailBytes : Nat := 256

/-- How long a client waits for a worker whose output ended to exit before it kills it (ms). -/
def exitWaitMs : Nat := 500

/-- A name for the portable signal numbers (the same on Linux and macOS). -/
def signalName : Nat → String
  | 6 => " (SIGABRT)"
  | 9 => " (SIGKILL)"
  | 11 => " (SIGSEGV)"
  | 15 => " (SIGTERM)"
  | 24 => " (SIGXCPU, the CPU-time fence)"
  | _ => ""

/-- `n` as 8 upper-case hexadecimal digits with a `0x` prefix (an NTSTATUS value as Windows
documents it; `n < 2^32`). -/
def hex32 (n : Nat) : String :=
  let d := Nat.toDigits 16 n
  let d := (List.replicate (8 - d.length) '0') ++ d
  "0x" ++ String.ofList (d.map Char.toUpper)

/-- A name for the NTSTATUS values a crashed or ended Windows process exits with
(`GetExitCodeProcess`; ntstatus.h). -/
def ntstatusName : Nat → String
  | 0x80000003 => " (breakpoint)"
  | 0xC0000005 => " (access violation)"
  | 0xC000001D => " (illegal instruction)"
  | 0xC0000017 => " (no memory)"
  | 0xC0000022 => " (access denied)"
  | 0xC0000094 => " (integer division by zero)"
  | 0xC00000FD => " (stack overflow)"
  | 0xC0000135 => " (a DLL was not found)"
  | 0xC0000139 => " (a DLL entry point was not found)"
  | 0xC000013A => " (Ctrl+C)"
  | 0xC0000142 => " (a DLL failed to initialize)"
  | 0xC0000374 => " (heap corruption)"
  | 0xC0000409 => " (fail-fast or stack buffer overrun)"
  | _ => ""

/-- **The status text of an exit status on Windows (`windows = true`) or POSIX (`false`).**
Leads with the mapped reason; the raw code (or signal, or NTSTATUS in hex) is always shown.

* Every platform: the worker's own codes 0–7.
* POSIX: `128 + n` is a death by signal `n` (the Lean runtime's encoding of `waitpid`).
* Windows: no signals. `windowsKillCode` is what `IO.Process.Child.kill` (`TerminateProcess`)
  leaves; it is also the serve loop's "input ended inside a request" code (see there).
  `exitAbort` (134) is the worker's `SIGABRT` handler (`SRC/NATIVE/c/worker_sandbox.c`, since the
  UCRT's `abort()` would exit with 3). Values `≥ 0x80000000` are NTSTATUS values (a crash, or
  the system ending the process), shown in hex and named by `ntstatusName`. -/
def reasonOn (windows : Bool) (status : UInt32) : String :=
  let n := status.toNat
  if n == exitEnvironment.toNat then
    s!"it refused to run with an inherited environment (exit {n})"
  else if n == exitConfinement.toNat then s!"it could not confine itself (exit {n})"
  else if n == exitBadArgs.toNat then s!"it did not understand its arguments (exit {n})"
  else if n == exitMemory.toNat then s!"it went over its memory limit (exit {n})"
  else if n == exitCpu.toNat then s!"it went over its CPU-time limit (exit {n})"
  else if n == 0 then "it ended (exit 0)"
  else if windows && n == windowsKillCode.toNat then
    s!"it was stopped by the viewer or another program, or its input ended inside a request \
      (exit {n})"
  else if n == 1 then "its input ended inside a request (exit 1)"
  else if n == 2 then "it refused an oversized request (exit 2)"
  else if windows then
    if n == exitAbort.toNat then s!"the runtime aborted (exit {n}, SIGABRT)"
    else if n ≥ 0x80000000 then s!"Windows ended it with status {hex32 n}{ntstatusName n}"
    else s!"it exited with status {n}"
  else if n > 128 then s!"it was killed by signal {n - 128}{signalName (n - 128)}"
  else s!"it exited with status {n}"

/-- **The status text of an exit status** on this platform (`reasonOn` with
`System.Platform.isWindows`). -/
def reason (status : UInt32) : String := reasonOn System.Platform.isWindows status

/-- A byte as a printable ASCII character (`?` for anything else). -/
def printable (b : UInt8) : Char :=
  if 0x20 ≤ b && b < 0x7f then Char.ofNat b.toNat else '?'

/-- The bytes of `bs` without the trailing ones satisfying `p`. -/
def dropTrailing (p : UInt8 → Bool) (bs : List UInt8) : List UInt8 :=
  (bs.reverse.dropWhile p).reverse

/-- **The last non-empty line of a stderr tail**, sanitized: at most `tailBytes` bytes, every
byte outside printable ASCII shown as `?`, blanks at the end dropped. Empty when there is none. -/
def lastLine (tail : ByteArray) : String :=
  let bs := (tail.toList.drop (tail.size - tailBytes))
  let blank (b : UInt8) : Bool := b == 10 || b == 13 || b == 32 || b == 9
  let bs := dropTrailing blank bs
  let line := (bs.reverse.takeWhile (· != 10)).reverse
  String.ofList (line.map printable)

/-- **Why the worker stopped**, as status text: the mapped exit status (`reason`) when the
process was reaped, else `detail` (what the client saw: "end of output", a write error); then
the last stderr line (`lastLine`), marked as the worker's own, untrusted words. -/
def describe (status : Option UInt32) (tail : ByteArray) (detail : String) : String :=
  let lead := match status with
    | some s => reason s
    | none => detail
  let line := lastLine tail
  if line.isEmpty then lead else s!"{lead}; its last message (untrusted): {line}"

#guard reason 4 == "it could not confine itself (exit 4)"
#guard reason 42 == "it exited with status 42"
#guard reason 7 == "it went over its CPU-time limit (exit 7)"
#guard hex32 0xC0000005 == "0xC0000005" && hex32 0x3 == "0x00000003"
-- Both arms written down, whatever platform elaborates this file.
#guard reason 137 == (if System.Platform.isWindows then "it exited with status 137"
  else "it was killed by signal 9 (SIGKILL)")
#guard reason 134 == (if System.Platform.isWindows then "the runtime aborted (exit 134, SIGABRT)"
  else "it was killed by signal 6 (SIGABRT)")
#guard reason 152 == (if System.Platform.isWindows then "it exited with status 152"
  else "it was killed by signal 24 (SIGXCPU, the CPU-time fence)")
#guard reason 0xC0000005 == (if System.Platform.isWindows
  then "Windows ended it with status 0xC0000005 (access violation)"
  else "it was killed by signal 3221225349")
#guard reason windowsKillCode == (if System.Platform.isWindows
  then "it was stopped by the viewer or another program, or its input ended inside a request (exit 1)"
  else "its input ended inside a request (exit 1)")
-- POSIX (Linux, macOS): unchanged texts.
#guard reasonOn false 1 == "its input ended inside a request (exit 1)"
#guard reasonOn false 6 == "it went over its memory limit (exit 6)"
#guard reasonOn false 143 == "it was killed by signal 15 (SIGTERM)"
#guard reasonOn false 129 == "it was killed by signal 1"
-- Windows: no signals; NTSTATUS in hex.
#guard reasonOn true 6 == "it went over its memory limit (exit 6)"
#guard reasonOn true 7 == "it went over its CPU-time limit (exit 7)"
#guard reasonOn true 3 == "it refused to run with an inherited environment (exit 3)"
#guard reasonOn true 129 == "it exited with status 129"
#guard reasonOn true 0xC00000FD == "Windows ended it with status 0xC00000FD (stack overflow)"
#guard reasonOn true 0xC0000409 ==
  "Windows ended it with status 0xC0000409 (fail-fast or stack buffer overrun)"
#guard reasonOn true 0xC0000017 == "Windows ended it with status 0xC0000017 (no memory)"
#guard reasonOn true 0xC0000420 == "Windows ended it with status 0xC0000420"
#guard reasonOn true 0xFFFFFFFF == "Windows ended it with status 0xFFFFFFFF"
#guard lastLine "a\nSafePDF document worker: it did not start\n\n".toUTF8 ==
  "SafePDF document worker: it did not start"
#guard lastLine (ByteArray.mk #[0x41, 0x1b, 0x5b, 0xff, 0x0a]) == "A?[?"
#guard (lastLine (ByteArray.mk (Array.replicate 1000 0x61))).length == tailBytes
#guard describe (some 4) "x: no\n".toUTF8 "end of output" ==
  "it could not confine itself (exit 4); its last message (untrusted): x: no"
#guard describe none ByteArray.empty "end of output" == "end of output"

end SafePdf.Shell.Worker.Stop
