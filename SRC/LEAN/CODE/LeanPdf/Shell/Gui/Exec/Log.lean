import LeanPdf.Shell.Gui.Fx

/-!
# Carrying out `Fx.log` (tasks 30.10b, 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Only row 30.13 edits this file. Nothing is
built yet, and the effect says so. The operation is there: `Op.filesTouched`, answered by `Reply.log`.
-/

namespace LeanPdf.Shell.Gui.Exec

open LeanPdf.Shell.Effect

/-- Asks for the monitor's log. -/
def log (f : LogFx) : App (Option Reply) := return some (.notBuilt (Fx.log f).name "30.13")

end LeanPdf.Shell.Gui.Exec
