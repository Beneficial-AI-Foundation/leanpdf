import LeanPdf.Shell.Gui.Fx

/-!
# Carrying out `Fx.link` (tasks 30.10b, 30.12)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Only row 30.12 edits this file. Nothing is
built yet, and the effect says so: `Op.openUri` wants the user's confirmation, and how a confirmation in
the viewer's own window reaches the monitor waits for the human's decision (task 30.7b).
-/

namespace LeanPdf.Shell.Gui.Exec

open LeanPdf.Shell.Effect

/-- Hands an address to the web browser. -/
def link (f : LinkFx) : App (Option Reply) :=
  return some (.notBuilt (Fx.link f).name "30.12, after the decision 30.7b")

end LeanPdf.Shell.Gui.Exec
