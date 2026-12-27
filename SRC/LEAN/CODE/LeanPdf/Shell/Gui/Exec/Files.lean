import LeanPdf.Shell.Gui.Fx

/-!
# Carrying out `Fx.file` and `Fx.chooser` (tasks 30.10b, 30.14)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Only row 30.14 edits this file. Nothing is
built yet, and every effect says so. The operations for the chooser and for the answers that give grants
do not exist before the human has decided (task 30.7b). The file named on the command line is read before
the window opens (`Main.readFile`).
-/

namespace LeanPdf.Shell.Gui.Exec

open LeanPdf.Shell.Effect

/-- Carries out an operation on a file. -/
def file (f : FileFx) : App (Option Reply) := return some (.notBuilt (Fx.file f).name "30.14")

/-- Carries out an operation of the chooser. -/
def chooser (f : ChooserFx) : App (Option Reply) :=
  return some (.notBuilt (Fx.chooser f).name "30.14, after the decision 30.7b")

end LeanPdf.Shell.Gui.Exec
