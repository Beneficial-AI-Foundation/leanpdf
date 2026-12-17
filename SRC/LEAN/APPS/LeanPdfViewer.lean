import LeanPdf.Shell.App.Main
import LeanPdf.Shell.Run.Tk

/-!
# Root of the Tk `viewer` executable (task 8.2a; Plan.md §6 Phase 8, `SRC/DOC/viewer.md`)

Outside the `LeanPdf` library for the reason in `SRC/LEAN/APPS/LeanPdfInspect.lean`. The viewer's code
stays in `LeanPdf.Shell.App.Main`. Since task 17.4b (Plan.md §6 "Phase 17 — Capability
theorems") `main` runs the viewer's `App` program through the interpreter (`Run.run`) with the
Tk backend (`Run.Tk.backend`); the reference monitor knows the command line, so the file named
there is the only path the program may read without a dialog.
-/

/-- Entry point of the `viewer` executable. -/
def main (args : List String) : IO UInt32 :=
  LeanPdf.Shell.Run.run LeanPdf.Shell.Run.Tk.backend { args } (LeanPdf.Shell.App.main args)
