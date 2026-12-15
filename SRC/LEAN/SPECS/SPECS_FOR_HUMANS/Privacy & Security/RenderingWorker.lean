import SafePdf.Shell.Worker.Serve

/-!
# Privacy & Security: the rendering worker

Primary spec (Plan.md §10, Decisions 17.1 §5; the VeriApps Guide's Appendix C.3.1): after
startup the worker's loop uses only its standard streams, the clock and its own lifecycle. The
statement is exactly that of `SafePdf.Shell.Worker.Serve.worker_ops_stdio_only`, restated by
`SafePdfProof.ForHumans.PrivacySecurity.RenderingWorker`.
-/

namespace SafePdfSpec

open SafePdf SafePdf.Shell.Effect SafePdf.Shell.Worker.Serve

/--PRIMARY SPEC
For every input, the rendering worker's main loop can only read its input, write its output or
error stream, read the clock, sleep, set its own processor-time limit and exit: it touches no
files, windows, environment variables or random numbers. This is proved in the model of the loop;
startup, which reads the fonts before locking the worker down, comes before the loop and is not
part of it. The operating system's confinement of the worker process is tested, not proved, so it
is not covered. (primary-spec)
-/
def worker_ops_stdio_only : Prop :=
  ∀ (limits : Limits) (stallMs spinMs fuel : Nat) (st : State),
    App.AllOps ServeOp (serve limits stallMs spinMs fuel st) ∧
    ∀ (mc : MonitorConfig) (c : SafePdf.Shell.Effect.Config),
      App.Reach mc (serve limits stallMs spinMs fuel st) c →
      ∀ e ∈ c.trace, e.cap = .stdio ∨ e.cap = .clock ∨ e.cap = .lifecycle

end SafePdfSpec
