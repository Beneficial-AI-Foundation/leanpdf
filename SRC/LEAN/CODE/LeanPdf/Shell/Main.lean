import LeanPdf.Shell.Inspect
import LeanPdf.Shell.Run

/-!
# Entry point of the `inspect` executable (Plan.md §10 `SRC/LEAN/CODE/LeanPdf/Shell/`; task 17.4c, Plan.md §6
"Phase 17 — Capability theorems")

The inspector's `main` is the interpreter run of the effect-layer program `Inspect.main`: the
default backend (no Tk, no worker sandbox) and a monitor configured with the command line and
`cliOutputs` (paths named on the command line or by an inspector output variable may become
writable grants).
-/

/-- Entry point of the `inspect` executable (unverified shell). Its `main` is in
`SRC/LEAN/APPS/LeanPdfInspect.lean`: an executable root inside the `LeanPdf` library would be both a
library module and an executable root, which probe-lean (VeriLib's atomizer) rejects. -/
def LeanPdf.Shell.inspectMain (args : List String) : IO UInt32 :=
  LeanPdf.Shell.Run.run LeanPdf.Shell.Run.Backend.default { args, cliOutputs := true }
    (LeanPdf.Shell.Inspect.main args)
