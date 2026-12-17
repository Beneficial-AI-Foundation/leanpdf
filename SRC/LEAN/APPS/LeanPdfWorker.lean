import LeanPdf.Shell.Worker.Main

/-!
# Root of the `worker` executable (tasks 12.2a, 12.2b; Plan.md §6 Phase 12)

Outside the `LeanPdf` library for the reason in `SRC/LEAN/APPS/LeanPdfInspect.lean`. The worker's code
stays in `LeanPdf.Shell.Worker.Main`.
-/

/-- Entry point of the document worker. -/
def main (args : List String) : IO UInt32 :=
  LeanPdf.Shell.Worker.main args
