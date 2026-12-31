import LeanPdf.Shell.Gui.Fx

/-!
# Carrying out `Fx.log` (tasks 30.10b, 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. The monitor's own log is asked for with
`Op.filesTouched`, which reads it and changes nothing (`Effect.filesTouched_log_unchanged`), and goes to
the program as it is. `Gui/Chrome/Panels.lean` says how it becomes the panel.
-/

namespace LeanPdf.Shell.Gui.Exec

open LeanPdf.Shell.Effect

/-- Asks for the monitor's log. -/
def log : LogFx → App (Option Reply)
  | .filesTouched => return some (.log (← App.perform .filesTouched))

end LeanPdf.Shell.Gui.Exec
