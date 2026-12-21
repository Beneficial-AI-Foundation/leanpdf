import LeanPdf.Shell.Worker.Probe

/-!
# Root of the test-only `worker-probe` executable (task 12.2b; Plan.md §6 Phase 12)

Outside the `LeanPdf` library for the reason in `SRC/LEAN/APPS/LeanPdfInspect.lean`. The probe's code
stays in `LeanPdf.Shell.Worker.Probe`.
-/

/-- Entry point of `worker-probe` (child mode, or `--parent PDF`). -/
def main (args : List String) : IO UInt32 :=
  LeanPdf.Shell.Worker.Probe.main args
