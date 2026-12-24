import LeanPdf.Shell.Worker.Protocol
import LeanPdf.Shell.Effect

/-!
# Document worker: test hooks (task 12.2c)

Plan.md §6 Phase 12, "Restricted, stoppable document worker"; §6 "Phase 17 — Capability
theorems" (task 17.2). Test behaviour of the `worker` executable, called by
`LeanPdf.Shell.Worker.Serve.serveLoop` before it answers a request.

The hooks are reached from the shipped worker's `main` (the flags are parsed there), so they
are not test-only code in the capability sense. Task 17.2 therefore made them `App` programs:
their only operations are `Op.sleep` and `Op.monoNanos` (capability `clock`), covered by
`Serve.worker_ops_stdio_only` like the rest of the serve loop; no raw `IO` is left here.

* **Stall** (command-line flag `--test-stall-ms=N`): before answering a `render` request (and,
  since task 16.11, a `renderRegion` request: `SRC/NATIVE/macos/tests/core_test.c` cancels one)
  the worker sleeps `N` ms (at most ten minutes), so the viewer's smoke test
  (`SRC/TOOLS/viewer-smoke.sh`, case 12.2c) can check that the GUI keeps handling events while a
  render runs and that a render past the deadline kills the worker. The flag
  `--test-stall-on=NAMES` (tasks 13.14a, 29.7a, 29.7b; `Protocol.stallNames`, comma-separated:
  `openDoc`, `docFacts`, `saveBuild`, `strictCheck`, `preview`, `render`, `renderRegion`) moves the
  stall to exactly the named requests, so that a stalled open or save can be tested; without it the two renders stall. A client asks for a stall only
  from test code (`Session.setStall`, `setStallOn`: the smoke modes of `viewer-test`;
  `Client.spawn`'s `env`: the suites and the C tests), so a released viewer never passes the
  flags. They are flags, not an environment
  variable: the worker refuses a non-empty environment (task 12.2b). The flag can only slow the
  worker down; it changes nothing about its confinement or its answers.
* **Spin** (task 12.3, `--test-spin-ms=N`): before a `render` or a `renderRegion` the worker
  busy-loops `N` ms, so the `worker` suite can check the CPU-time fence (`Op.selfFence`,
  `RLIMIT_CPU`).
-/

namespace LeanPdf.Shell.Worker.TestHooks

open LeanPdf.Shell.Effect

/-- The longest stall the hook makes (ms). -/
def maxStallMs : Nat := 600000

/-- The stall requested on the command line (`--test-stall-ms=N`, capped at `maxStallMs`); 0
without the flag. -/
def stallOfArgs (args : List String) : Nat :=
  match args.findSome? (fun a => (a.dropPrefix? "--test-stall-ms=").bind (·.toString.toNat?)) with
  | some ms => min ms maxStallMs
  | none => 0

#guard stallOfArgs [] == 0
#guard stallOfArgs ["--test-stall-ms=1500"] == 1500
#guard stallOfArgs ["--test-stall-ms=99999999"] == maxStallMs

/-- The loop of `spin`: at most `fuel` clock reads, until the monotonic clock passes
`deadline` (ns). -/
def spinGo (deadline : Nat) : Nat → App Unit
  | 0 => pure ()
  | fuel + 1 => App.bind (App.op .monoNanos) fun now =>
    if now < deadline then spinGo deadline fuel else pure ()

/-- The clock reads `spin` makes at most: one per nanosecond of the longest spin, far more than
a spin can make (each read takes longer than a nanosecond). -/
def spinFuel : Nat := maxStallMs * 1000000

/-- Busy-loops (uses CPU time) for `ms` milliseconds (task 17.2: an `App` program over
`Op.monoNanos`). -/
def spin (ms : Nat) : App Unit :=
  App.bind (App.op .monoNanos) fun start => spinGo (start + ms * 1000000) spinFuel

/-- The name of a request for `--test-stall-on` (`Protocol.stallNames`); `none` for the requests
that cannot be named. -/
def reqName : Protocol.Request → Option String
  | .openDoc .. | .openDocUser .. => some "openDoc"
  | .docFacts => some "docFacts"
  | .saveBuild .. => some "saveBuild"
  | .strictCheck .. => some "strictCheck"
  | .preview .. => some "preview"
  | .render .. => some "render"
  | .renderRegion .. => some "renderRegion"
  | _ => none

/-- Whether `req` is a render of a page or of a window. -/
def isRender : Protocol.Request → Bool
  | .render .. | .renderRegion .. => true
  | _ => false

/-- Whether the stall applies to `req` under the names `on`: the named requests, or the renders
when there are no names. -/
def stalls (on : List String) (req : Protocol.Request) : Bool :=
  if on.isEmpty then isRender req else (reqName req).any on.contains

#guard [Protocol.Request.openDoc .empty true, .openDocUser .empty .empty, .docFacts,
  .saveBuild {} "" .empty, .strictCheck .empty {} {}, .preview {} "",
  .render 0 1 0 none, .renderRegion 0 1 0 none 0 0 1 1].all fun r =>
    (reqName r).any Protocol.stallNames.contains && stalls Protocol.stallNames r
#guard stalls [] (.render 0 1 0 none) && stalls [] (.renderRegion 0 1 0 none 0 0 1 1) &&
  !stalls [] .docFacts && !stalls [] (.openDoc .empty true)
#guard stalls ["openDoc"] (.openDoc .empty true) && !stalls ["openDoc"] (.render 0 1 0 none) &&
  !stalls ["openDoc"] .docFacts && !stalls [] (.saveBuild {} "" .empty) &&
  !stalls ["saveBuild"] (.strictCheck .empty {} {}) && !stalls Protocol.stallNames .outline

/-- **Before answering `req`**: sleep `stallMs` ms when the stall applies to it (`stalls` under
`stallOn`; see the module doc), then, before a render, busy-loop `spinMs` ms (task 12.3,
`--test-spin-ms=N`, capped at `maxStallMs`: exercises the worker's CPU-time fence); nothing
otherwise. Task 17.2: an `App` program whose only operations are `Op.sleep` and `Op.monoNanos`
(capability `clock`). -/
def beforeRequest (stallMs : Nat) (req : Protocol.Request) (spinMs : Nat := 0)
    (stallOn : List String := []) : App Unit :=
  App.bind (if stallMs > 0 && stalls stallOn req then App.op (.sleep stallMs.toUInt32) else pure ())
    fun _ => if spinMs > 0 && isRender req then spin (min spinMs maxStallMs) else pure ()

end LeanPdf.Shell.Worker.TestHooks
