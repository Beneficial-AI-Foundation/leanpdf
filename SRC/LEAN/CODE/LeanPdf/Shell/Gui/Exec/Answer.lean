import LeanPdf.Shell.Gui.Fx

/-!
# What the user answered in the window (task 30.14b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8 and §10. **The one place of the program that states an
answer of the user to the monitor** (`Op.windowAnswer`). It is reached only by two effects, and each of them is sent
only where an input of the user is handled:

* `ChooserFx.answer`: `Files.grant`, from the chooser's Open and Save (`Files.chooserStep`) and from the buttons of
  a question (`Files.answered`), and `Files.drop`, from files dropped on the window;
* `LinkFx.openUri`: `Overlay.answered`, from the button Open in Browser of the question about a link.

No timer, no answer of the worker or of the disk and no state that is restored leads here; the theorem
`chooser_grant_is_selection` (task 30.19) is about this.
-/

namespace LeanPdf.Shell.Gui.Exec

open LeanPdf.Shell.Effect

/-- **States the user's answer to the monitor**; the grants that it gives (`WindowAnswer.mints`). -/
def tell (a : WindowAnswer) : App (List Grant) := do
  App.perform (.windowAnswer a)
  return a.mints

end LeanPdf.Shell.Gui.Exec
