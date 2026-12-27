import LeanPdf.Shell.Gui.Fx

/-!
# Carrying out `Fx.file` and `Fx.chooser` (tasks 30.10b, 30.14)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Only row 30.14 edits this file.

**Every operation is refused**, and `Files.update` tells the user what could not be done. Reading a file that
the user chose, writing any file, and the answers that give grants need operations that change published
statements; they do not exist before the human has decided (task 30.7b), and task 30.14b then carries them out
here. The file named on the command line is read before the window opens (`Main.readFile`).
-/

namespace LeanPdf.Shell.Gui.Exec

open LeanPdf.Shell.Effect

/-- The row that carries these operations out, as the user is told. -/
def waitingRow : String := "30.14b, after the decision 30.7b"

/-- Refuses an operation on a file. -/
def file (_ : FileFx) : App (Option Reply) := return some (.file (.refused waitingRow))

/-- Refuses an operation of the chooser. -/
def chooser (_ : ChooserFx) : App (Option Reply) := return some (.chooser (.refused waitingRow))

end LeanPdf.Shell.Gui.Exec
