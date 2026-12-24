# Sanitizers (tasks 13.11, 29.15)

`SRC/TOOLS/sanitize.sh` builds our hand-written C with AddressSanitizer (ASan) and
UndefinedBehaviorSanitizer (UBSan), and the C that Lean generates with UBSan in trap mode, and runs the
suites, the fuzzer, the confinement test, the viewer smoke and the C API's tests on that build. The
header of the script says what each step does. It has a workspace of its own (`.lake/sanitize-ws`), so
the normal build does not change.

| Where | Command | What runs |
|---|---|---|
| Linux, macOS | `SRC/TOOLS/sanitize.sh` | everything the platform has |
| CI | job `sanitizers` of `ci.yml`, one run on Linux and one on macOS | the same; on macOS without the viewer (no Tk there) |

## 1. What is instrumented

| Code | Sanitizers | Linux | macOS | Windows |
|---|---|---|---|---|
| `SRC/NATIVE/c/worker_sandbox.c` | ASan, UBSan | the Linux arm | the macOS arm | no (about 1,000 lines) |
| `SRC/NATIVE/c/tk_shim.c` | ASan, UBSan | the X11 arm | the aqua arm | no |
| `SRC/NATIVE/macos/leanpdf_*.c` (the C API) and its tests | ASan, UBSan | over a stand-in for libdispatch, without `select_test` | with the system's libdispatch | — |
| the C generated for this package, `jpeg2000` and `jbig2`, with `lean.h`'s inline functions | UBSan, trap mode | yes | yes | no |
| Lean's runtime and libraries, Tcl/Tk, the Swift app | none | | | |

UBSan in trap mode needs no runtime library: undefined behaviour ends the process with `SIGTRAP` or
`SIGILL`, without a message. The check `function` is off for the generated C, because Lean calls closures
through casts by design.

## 2. What they do not see

Lean's objects come from the runtime's own allocator (mimalloc), which ASan does not know. An access of our
C outside a `ByteArray`, or to an object that was already freed, is **not** reported. The canary
(`SRC/TOOLS/sanitize-canary.c`, step 1) shows it:

| Case | Result |
|---|---|
| `memset` one byte past a `malloc`ed block; read of a freed one | ASan reports |
| `1 << 40` on an `int` in our C | UBSan reports |
| the same shift in C compiled as Lean's is | `SIGTRAP` or `SIGILL` |
| one byte past a small or a 1 MiB `ByteArray`; read of a freed constructor | **nothing** |
| `lean_array_set_core` out of range | `leanpdf_assert.h` aborts |

ASan sees what goes through `malloc`: our own buffers and strings, Tcl/Tk's memory, and every copy between
one of those and a Lean object. For the generated C, the proofs say that array accesses are in range, and the
assertions build (`SRC/TOOLS/asserts.sh`) checks most of them at run time (not string reads at a proved
position, nor accesses inside Lean's prebuilt libraries).

## 3. Reports from the confined worker

The client starts the worker with an empty environment and drops its stderr, and the confined worker can
open no file. So `SRC/TOOLS/sanitize-hooks.c`, linked into the sanitizer build only, holds the options and
opens the report file `logs/san/EXE.PID.log` before `main`. The step `selftest` proves the path: a worker
with an overflow, and one with a bad shift, planted right after the confinement, must end with exit
status 86 and a report that names the planted function.

`sanitize.sh` compiles `worker_sandbox.c` with two of its functions renamed, and the hooks take their
place, so nothing in the shipped file knows about sanitizers.

**A worker that does not answer** (13.c7). In the CI of the old branch a sanitized worker three times gave
no answer for 80 s to the first render after an XFDF import; it was killed and left nothing. The cause was
never found, and it did not happen elsewhere. The hooks therefore watch the time since the worker took its
last request; after 20, 40 and 60 s the request thread writes its stack into the log. The step `selftest` checks
this with a request that hangs. The script prints the stacks of requests that took so long and counts
the workers that were only waiting for the next one. Not carried over from the old branch: the name of the request, and the state of the process
in `/proc`. If the stall comes back it becomes a row of the ledger; after 20 CI runs without it the
search ends.

## 4. Facts that cost time

* macOS: the system's headers turn `_FORTIFY_SOURCE=2` on when it is not defined, so `-U_FORTIFY_SOURCE`
  is not enough; `-D_FORTIFY_SOURCE=0` is. Otherwise the checked `memset` traps before ASan can report.
* macOS: ASan names the frames of a report by attaching `atos` to the running process, which can wait for a
  permission for ever. The build uses `symbolize=0`, and `sanitize-helper.py` names the frames from the
  file.
* macOS: the linker strips `__asan_default_options`, which nothing refers to; it needs
  `__attribute__((used))`. Without the options a sanitized worker hung at its exit.
* macOS: `use_sigaltstack=0` is needed (13.c1): Lean's threads free their signal stack, macOS goes on
  reporting it, and ASan would unmap it.
* macOS: `strict_string_checks` reports CoreGraphics, which calls `strndup(p, 128)` on 128 bytes without a
  zero; it is off in the macOS viewers and on everywhere else.
* Linux: gcc links ASan and UBSan as two libraries, each with its own report file (13.c2).
* Linux: ASan needs `vm.mmap_rnd_bits` of 28 or less with older runtimes; the CI job sets it.
* LeakSanitizer runs in the glue tests on Linux only: in the worker its `ptrace` is refused, and Apple's
  toolchain has none for arm64.

## 5. Results

macOS arm64 (M5 Max, Apple clang 21, Tk 9.1), 2026-12-24, all steps, 710 s with 8 jobs (the first build of
the workspace takes about 2 minutes more):

| Step | Result |
|---|---|
| canary, objects, selftest | as in §2 and §3; traps in all 324 generated objects that read a constructor's field |
| confinement, suites, fuzz smoke | passed: 63 suites, 8 targets |
| viewer smoke (background mode) | passed; what the background mode always skips on macOS was skipped |
| C API tests | `core_test` 312, `view_test` 363, `marks_test` 342, `select_test` 87 checks, 0 failures |
| processes | 504 workers, 6 probes and 70 viewers; 0 reports |

**Finding:** `marks_test.c` searched an XFDF export with `strstr`; an export has a length and no
terminating zero, so the test read past the 613-byte block. Fixed in the test. The C API and the
Swift app use the length. Nothing was reported in the code we ship.

**Linux** runs only in CI: the job `sanitizers (ubuntu-24.04)` passed first on `fcb33ec`, and on `d744e5f`
both jobs passed, Linux and macOS (ledger, Log 2026-12-24). The stand-in for libdispatch was also tried on
the Mac (`--stand-in`): the same three tests pass over it.
