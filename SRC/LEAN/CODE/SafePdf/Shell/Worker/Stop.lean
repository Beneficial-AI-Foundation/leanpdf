/-!
# Why the document worker stopped (task 18.9, issue #48)

Plan.md §6 "Phase 18" (exit clause 5) and §6 Phase 12 ("Restricted, stoppable document
worker"). Pure text for the GUI side: when a worker stops, both shells (the Tk viewer through
`Worker.ClientApp`, the macOS app through `Worker.Client` and `Ffi.V2`) **lead with the
kernel-reported exit status** mapped to status text (`reason`), then append the worker's last
stderr line as **untrusted detail** (`lastLine`, `describe`).

* The exit status is trustworthy: the kernel reports it (`waitpid`). The Lean runtime gives a
  normal exit as its code and a death by signal `n` as `128 + n` (checked against
  `IO.Process.Child.wait`); our worker never exits with a code above 128 itself.
* The worker's exit codes are fixed here and used by the worker itself
  (`Worker.Startup.Failure.exitCode`, `Worker.Startup.program`) and by the memory watchdog of
  `SRC/NATIVE/c/worker_sandbox.c` (`_exit(6)`): `exitEnvironment` (3), `exitConfinement` (4),
  `exitBadArgs` (5), `exitMemory` (6); the serve loop (`Worker.Serve.serveStep`) ends with 0
  (end of input or `quit`), 1 (end of input inside a frame) or 2 (an oversized request).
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

/-- **The status text of an exit status** (`128 + n`: killed by signal `n`). Leads with the
mapped reason; the raw code or signal is always shown. -/
def reason (status : UInt32) : String :=
  let n := status.toNat
  if n == exitEnvironment.toNat then
    s!"it refused to run with an inherited environment (exit {n})"
  else if n == exitConfinement.toNat then s!"it could not confine itself (exit {n})"
  else if n == exitBadArgs.toNat then s!"it did not understand its arguments (exit {n})"
  else if n == exitMemory.toNat then s!"it went over its memory limit (exit {n})"
  else if n == 0 then "it ended (exit 0)"
  else if n == 1 then "its input ended inside a request (exit 1)"
  else if n == 2 then "it refused an oversized request (exit 2)"
  else if n > 128 then s!"it was killed by signal {n - 128}{signalName (n - 128)}"
  else s!"it exited with status {n}"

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
#guard reason 137 == "it was killed by signal 9 (SIGKILL)"
#guard reason 42 == "it exited with status 42"
#guard lastLine "a\nSafePDF document worker: it did not start\n\n".toUTF8 ==
  "SafePDF document worker: it did not start"
#guard lastLine (ByteArray.mk #[0x41, 0x1b, 0x5b, 0xff, 0x0a]) == "A?[?"
#guard (lastLine (ByteArray.mk (Array.replicate 1000 0x61))).length == tailBytes
#guard describe (some 4) "x: no\n".toUTF8 "end of output" ==
  "it could not confine itself (exit 4); its last message (untrusted): x: no"
#guard describe none ByteArray.empty "end of output" == "end of output"

end SafePdf.Shell.Worker.Stop
