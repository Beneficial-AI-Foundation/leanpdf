import LeanPdf.Shell.App.Main
import LeanPdf.Shell.Run.Tk

/-!
# Root of the Tk `viewer-dev` executable (task 29.9; Plan.md §6 Phase 12, `SRC/DOC/viewer.md`)

The development build of the Tk viewer: the program of `viewer` (`SRC/LEAN/APPS/LeanPdfViewer.lean`),
run by the same interpreter, with the in-process operations in its hooks
(`Fallback.InProcess.ops`). So `LEANPDF_VIEWER_WORKER=0` or a missing worker executable makes it
parse and render in its own process, unconfined, and its status line always says so. The release
`viewer` has no such reference: without a worker it opens nothing (ledger, Phase 29, P0 (a)). Never
shipped and not a default target: `lake build viewer-dev`.
-/

/-- Entry point of the `viewer-dev` executable. -/
def main (args : List String) : IO UInt32 :=
  LeanPdf.Shell.Run.run LeanPdf.Shell.Run.Tk.backend { args }
    (LeanPdf.Shell.App.Viewer.main args { fallback := some LeanPdf.Shell.App.Fallback.InProcess.ops })
