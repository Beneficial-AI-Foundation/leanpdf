import LeanPdf.Shell.Gui.HostMac
import LeanPdf.Shell.Gui.HostWin

/-!
# Model: the user's answers in the commands of the lean-gtk viewer

For the primary specs `chooser_grant_is_selection` and `viewer_file_requests_allowed` (tasks 30.19, 30.20; Decision
D30 (4) in progress.md, `SRC/DOC/gtk-shell-design.md` §9.4, §9.6). Both need these definitions. They stand here and not
in the file of the first spec, because no file of `SPECS_FOR_HUMANS` imports another: `SPEC/Challenge` has a copy of each,
and a copy that imported another spec's original would declare its names a second time (task 30.27).
-/

namespace LeanPdfSpec

open LeanPdf.Shell.Effect LeanPdf.Shell.Gui

/-- The answer of the user that a command of the program states to the monitor. -/
def answerIn : Cmd → Option WindowAnswer
  | .app (.chooser (.answer a)) => some a
  | .app (.link (.openUri address)) => some (.link address)
  | _ => none

/-- The message `m` can come to the program later because of the command: when a timer ends, a background task is
done, the clipboard is read, or a panel of the system is over. -/
def BringsLater : Cmd → Msg → Prop
  | .after _ m', m => m = m'
  | .task t, m => m = t.run ()
  | .clipboardRead reply, m => ∃ text, m = reply text
  | .openDialog .., m => ∃ result, m = Host.panelAnswer result ∨ m = Host.winPanelAnswer result
  | _, _ => False

end LeanPdfSpec
