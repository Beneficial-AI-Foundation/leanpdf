import LeanPdf.Shell.App.Menu
import LeanPdf.Shell.App.View
import LeanPdf.Shell.App.Links
import LeanPdf.Shell.App.Bubble
import LeanPdf.Shell.App.Toolbar.Model

/-!
# Toolbar: the scripts of the buttons and the tool state (tasks 9.7, 10.6, 10.8; Plan.md §6 Phases 9 and 10, §8 native app, §10 `SRC/LEAN/CODE/LeanPdf/Shell/`)

The toolbar's model is in `App/Toolbar/Model.lean` (task 30.10a), in the same namespace. Here is the
rest (unverified shell code, total, checked by `#guard`s and small theorems):

* **Scripts** (`Button.script`): the constant Tcl script of each button.
* **Active tool** (`Mode.of`, `pressed`, `selectTool`; task 10.8): read off the tool state `Bubble.Ui`.
  Not Tk by itself, but `App/Bubble.lean` imports `App/Menu.lean`.
* **Closing a transient** (`Transient.closeUi`, task 10.6) in that tool state.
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

/-! ## The active tool and the pointer cursor (task 10.8) -/

/-- The active tool of tool state `u`. -/
def Mode.of (u : Bubble.Ui) : Mode :=
  match u.editor with
  | .text => .text
  | .draw => .draw
  | .none => if u.tool then .highlight else .select

/-- Whether the button of tool `t` shows pressed in tool state `u`: exactly the active
mode's. -/
def pressed (u : Bubble.Ui) (t : Tool) : Bool := (Mode.of u).tool == t

/-- The Select text button: turns the other tools off (with their pop-overs). -/
def selectTool (u : Bubble.Ui) : Bubble.Ui :=
  { u with tool := false, popover := false, editor := .none, edPop := false }

/-- The default tool state has Select text active. -/
theorem Mode.of_default : Mode.of {} = .select := rfl

/-- The Select text button always makes Select text the active tool. -/
theorem Mode.of_selectTool (u : Bubble.Ui) : Mode.of (selectTool u) = .select := rfl

/-- Exactly one tool button shows pressed, whatever the tool state. -/
theorem pressed_unique (u : Bubble.Ui) : (modeTools.filter (pressed u)).length = 1 := by
  unfold pressed Mode.of
  cases u.editor <;> (try cases u.tool) <;> decide

/-- Turning Add text or Draw off (its button again) returns to Select text when it was the
active tool before. -/
theorem Mode.of_selectEditor_twice (u : Bubble.Ui) (e : Bubble.Editor) (h : Mode.of u = .select) :
    Mode.of ((u.selectEditor e).selectEditor e) = .select := by
  unfold Mode.of at h ⊢
  unfold Bubble.Ui.selectEditor
  cases hu : u.editor <;> cases e <;> rw [hu] at h <;> simp_all <;> split <;> simp_all

/-- Turning Highlight off (its button again, without a selection) returns to Select text when
it was the active tool before. -/
theorem Mode.of_toolClick_twice (u : Bubble.Ui) (h : Mode.of u = .select) :
    Mode.of ((u.toolClick false).1.toolClick false).1 = .select := by
  unfold Mode.of at h ⊢
  unfold Bubble.Ui.toolClick
  cases hu : u.editor <;> rw [hu] at h <;> simp_all <;> split <;> simp_all

-- Select text is the default and pressed; Highlight, Add text, Draw take over and give back.
#guard Mode.of {} == .select && modeTools.filter (pressed {}) == [.select]
#guard Mode.of ({} : Bubble.Ui).toggleTool == .highlight &&
  Mode.of (({} : Bubble.Ui).selectEditor .draw) == .draw &&
  Mode.of (({} : Bubble.Ui).selectEditor .text) == .text
#guard Mode.of ((({} : Bubble.Ui).selectEditor .draw).selectEditor .draw) == .select
#guard Mode.of (((({} : Bubble.Ui).toolClick false).1).toolClick false).1 == .select
#guard Mode.of (selectTool (({} : Bubble.Ui).selectEditor .draw)) == .select &&
  !(selectTool (({} : Bubble.Ui).selectEditor .draw)).edPop &&
  !(selectTool ({ tool := true, popover := true } : Bubble.Ui)).popover
-- Escape closes the pop-over and keeps the tool (task 10.6).
#guard Mode.of ({ editor := .draw, edPop := true } : Bubble.Ui).escape == .draw
#guard Mode.of ({ tool := true, popover := true } : Bubble.Ui).escape == .highlight

/-! ## Transients and their dismissal (task 10.6) -/

/-- Closing transient `t` in the tool state (`Bubble.Ui`): the picker and the pop-overs are
flags there (the tool and the mode stay on); the others live in Tk only. -/
def Transient.closeUi : Transient → Bubble.Ui → Bubble.Ui
  | .picker, u => { u with picker := false }
  | .hlPop, u => { u with popover := false }
  | .edPop, u => { u with edPop := false }
  | _, u => u

-- Closing a pop-over keeps its tool or mode on.
#guard (Transient.hlPop.closeUi { tool := true, popover := true }) ==
  ({ tool := true, popover := false } : Bubble.Ui)
#guard (Transient.edPop.closeUi { editor := .text, edPop := true }).editor == .text

end LeanPdf.Shell.App.Toolbar
