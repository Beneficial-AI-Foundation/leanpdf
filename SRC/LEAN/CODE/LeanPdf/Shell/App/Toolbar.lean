import LeanPdf.Shell.App.Menu
import LeanPdf.Shell.App.Toolbar.Model

/-!
# Toolbar: the scripts of the buttons (tasks 9.7, 10.6, 10.8; Plan.md §6 Phases 9 and 10, §8 native app, §10 `SRC/LEAN/CODE/LeanPdf/Shell/`)

The toolbar's model is in `App/Toolbar/Model.lean` (task 30.10a), in the same namespace. Here is what
needs Tcl (unverified shell code, total):

* **Scripts** (`Button.script`): the constant Tcl script of each button.
-/

namespace LeanPdf.Shell.App.Toolbar

open Menu (Cmd Ctx)

/-! ## Buttons and layout -/

/-- The Tcl script of a button (constant: a command's script, `::leanpdf::emit tool NAME`,
or the overflow menu). -/
def Button.script (b : Button) : String :=
  match b.act with
  | .cmd c => c.script
  | .tool _ => s!"::leanpdf::emit tool {b.icon}"
  | .more => "::leanpdf::postMore"

end LeanPdf.Shell.App.Toolbar
