import GTK_SPECS_FOR_HUMANS.«Privacy & Security».Systems

/-!
# Privacy & Security: what the lean-gtk viewer shows as "Files touched"

Primary spec (task 30.19; Decision D30 (4) in progress.md, `SRC/DOC/gtk-shell-design.md` §9.5; the VeriApps
Guide's Appendix C.3.1). It exists only with the build option `gtk`.
-/

namespace LeanPdfSpec

open LeanPdf.Shell.Effect LeanPdf.Shell.Gui

/-- A node of the window that is `top` or lies somewhere in it. -/
inductive Inside (top : LeanGtk.Node Msg) : LeanGtk.Node Msg → Prop
  /-- `top` itself. -/
  | top : Inside top top
  /-- A child of a node that lies in it. -/
  | child {n c : LeanGtk.Node Msg} : Inside top n → c ∈ n.children → Inside top c

/-- A text as the window draws it: characters that could reorder or break the line are spaces. -/
def drawn (t : String) : String :=
  if t.any LeanPdf.Shell.App.Links.unsafeChar then LeanPdf.Shell.App.Viewer.identityClean t else t

/--PRIMARY SPEC
This is about the panel "Files touched" of the additional viewer built on the lean-gtk window toolkit, on Linux (X11),
macOS and Windows. The panel shows the capability monitor's own log:
(1) The viewer gets the log by the operation that asks the monitor for it, and passes on what that operation returned.
When it has come, the panel is open with exactly this log. At the start no log is shown.
(2) In every state and for every message: a log that is shown afterwards was shown before, or is the one that this
message brings.
(3) While the panel is open, and the window has its bars as it always has for a user, the window contains each line of the list that is on screen, as far as the user has
scrolled. This holds for the window as each of the three systems gets it; on macOS the viewer first replaces the zero
character by a space in all texts.
(4) The list has one row for each entry of the log, in the same order. A row that is too long is cut into several
lines, and these lines together are the row: nothing is left out.
Trusted: that the operation returns the monitor's log (the interpreter, as for the Tcl/Tk viewer); lean-gtk's layout
and drawing, and the drawing of the texts. A character that could change the order of the text or break a line
is shown as a space. The system's own panels on macOS and Windows look into folders without the monitor, so this is not in
the log; what the viewer does with the chosen file is.
The panel shows the log of the moment when it was opened; it does not change while it is
open.
(primary-spec)
-/
def panel_scene_eq_log : Prop :=
  ((Exec.log .filesTouched = do return some (.log (← App.perform .filesTouched))) ∧
    (∀ s log, (update (.reply (.log log)) s).1.chrome.files = some log) ∧
    ∀ opts first, (begin opts first).1.chrome.files = none) ∧
  (∀ s m log, (update m s).1.chrome.files = some log →
    s.chrome.files = some log ∨ m = .reply (.log log) ∨ m = .chrome (.files log)) ∧
  (∀ opts first s log, s.opts.bars = true → s.chrome.files = some log →
    let (_, _, width, fits) := Chrome.filesShape s
    ∀ line ∈ ((Chrome.fileLines width log).drop s.chrome.filesTop).take fits, drawn line ≠ "" →
      ∀ system : System,
        ∃ top ∈ ((system.program opts first).scene s).content.nodes, ∃ n, Inside top n ∧ n.props.text = drawn line) ∧
  ∀ width log, ∃ rows : List (List String), Chrome.fileLines width log = rows.flatten ∧
    rows.map String.join = LeanPdf.Shell.App.Menu.panelRows log

end LeanPdfSpec
