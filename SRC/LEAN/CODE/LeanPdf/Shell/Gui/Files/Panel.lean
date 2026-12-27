import LeanPdf.Shell.Gui.Files.Save

/-!
# Files: the panels of the system (task 30.16b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. On macOS the Open and Save panels of AppKit stand in for
the chooser in the window (`Options.systemFiles`). `Files.choose` asks for one with the user's last action, which lean-gtk
wants to see; without one, or if there is no panel, the chooser in the window opens.

    choosing a file   panel → reading | probing, as after `granting`

**Whose word the grant is.** The panel's answer becomes a grant in the interpreter, which reads the name out of the shim's
reply (`Run/DisplayMac.lean`, `chosen`; `WindowCall.mints`). This area never sends the monitor a `WindowAnswer` for it.
`systemGrant` only names that grant, so that the file can be read or written through it. If it named another one the
monitor would refuse it. So what is trusted is AppKit and the shim: that the name they report is the one the user confirmed
in the panel. The question whether an existing file may be replaced is asked again in the window, although AppKit has asked it:
writing over a file has its own grant and its own proof (`GuiTests/GuiFiles.lean`), which know only our question.
-/

namespace LeanPdf.Shell.Gui.Files

open LeanPdf.Shell.Effect (Grant)

/-- **The grant that a panel of the system gave**: the only place that makes this value. -/
def systemGrant (path : String) (save : Bool) : Grant := ⟨path, if save then .saveDialog else .openDialog⟩

/-- **A panel is over.** Its answer counts only for the job that waits for it. -/
def panelDone (s : State) (number : Nat) (a : PanelAnswer) : Step Part :=
  let f := s.files
  match f.job with
  | none => .same f
  | some j =>
    match j.stage with
    | .panel n _ =>
      if n != number then .same f
      else match a with
        | .chosen path true => probe f { j with target := some (systemGrant path true), allowed := false, fresh := false }
        | .chosen path false => readFile f j (systemGrant path false)
        | .cancelled => cancelled f
        | .failed => chooseHere s f j
    | _ => .same f

/-- The panel was asked for a while ago. -/
def panelOld (f : Part) (number : Nat) : Step Part :=
  match f.job with
  | some j => if j.stage == .panel number false then .same { f with job := some { j with stage := .panel number true } } else .same f
  | none => .same f

/-- **The window gets keys and presses again**, so no panel hangs on it: a request that lean-gtk refused without a word
must not leave a job that waits for ever. -/
def noPanel (f : Part) : Step Part :=
  match f.job with
  | some j => if j.stage matches .panel _ true then .same f.rest else .same f
  | none => .same f

/-- **A file was opened with the viewer from outside**, in the Finder or the Dock. It has no grant yet. -/
def openedOutside (f : Part) (path : String) : Step Part :=
  .notBuilt f s!"opening {called path} from the Finder or the Dock" "30.34"

end LeanPdf.Shell.Gui.Files
