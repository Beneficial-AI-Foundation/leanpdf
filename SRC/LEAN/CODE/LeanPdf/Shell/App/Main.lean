import LeanPdf.Shell.App.Viewer

/-!
# Entry point of the `viewer` executable (task 8.2a; Plan.md §6 Phase 8, §8, §10)

The native viewer shell (unverified). See `LeanPdf.Shell.App.Viewer` and `SRC/DOC/viewer.md`.

The bib-lean reader mode (`viewer --biblean`, tasks 10.1–10.4) was removed in task 17.10
(2026-12-10, Plan.md §6 "Phase 17 — Capability theorems": bib-lean is out of scope, so the
viewer opens no network connection).
-/

/-- The `viewer` executable's program; its `main` (`SRC/LEAN/APPS/LeanPdfViewer.lean`) runs it through
the interpreter (task 17.4b). -/
def LeanPdf.Shell.App.main (args : List String) : LeanPdf.Shell.Effect.App UInt32 :=
  LeanPdf.Shell.App.Viewer.main args
