import LeanPdfGtkProof.Turns.Basic

/-!
# What a turn can lead to: requests and the side bar (task 30.19)

`SRC/DOC/gtk-shell-design.md` §9; the predicates are in `Turns/Basic.lean`.
-/

namespace LeanPdf.Shell.Gui.Proof

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui

variable [Panels]

section Work
open Work
/-- The commands of `await` state no answer. -/
theorem await_ok (s n) : Cmds (await s n) := by unfold await; step_ok
/-- `watch`: what follows states no answer. -/
theorem w_watch (s) {r} (h : Ok r) : Ok (watch s r) := by unfold watch; step_ok
/-- `Work.ask`: what follows states no answer. -/
theorem w_ask (s w p) : Ok (Work.ask s w p) := by unfold Work.ask; step_ok [w_watch, await_ok]
/-- `dropAll`: what follows states no answer. -/
theorem w_dropAll (w g) : Ok (dropAll w g) := by unfold dropAll; step_ok
/-- `deliver`: what follows states no answer. -/
theorem w_deliver (s r) : Ok (deliver s r) := by unfold deliver; step_ok [w_watch]
/-- `Work.update`: what follows states no answer. -/
theorem w_update (m s) : Ok (Work.update m s) := by
  unfold Work.update; step_ok [w_ask, w_dropAll, w_deliver, w_watch]
/-- `Work.notice`: what follows states no answer. -/
theorem w_notice (n s) : Ok (Work.notice n s) := by unfold Work.notice; step_ok [w_dropAll]
end Work

/-! ### Side bar -/

section Side
open Side
/-- `Side.settle`: what follows states no answer. -/
theorem s_settle (s) {r} (h : Ok r) : Ok (Side.settle s r) := by unfold Side.settle; step_ok
/-- `Side.follow`: what follows states no answer. -/
theorem s_follow (s p e) : Ok (Side.follow s p e) := by unfold Side.follow; step_ok
/-- `toggleLayer`: what follows states no answer. -/
theorem s_layer (s r) : Ok (toggleLayer s r) := by unfold toggleLayer; step_ok
/-- `Side.update`: what follows states no answer. -/
theorem s_update (m s) : Ok (Side.update m s) := by
  unfold Side.update; step_ok [s_settle, s_follow, s_layer]
/-- `lay`: what follows states no answer. -/
theorem s_lay (s p) : Ok (lay s p) := by unfold lay; step_ok
/-- `openWith`: what follows states no answer. -/
theorem s_openWith (s p m c) : Ok (openWith s p m c) := by unfold openWith; step_ok [s_lay]
/-- `outlined`: what follows states no answer. -/
theorem s_outlined (s a) : Ok (outlined s a) := by unfold outlined; step_ok [s_lay]
/-- `openOutlined`: what follows states no answer. -/
theorem s_openOutlined (s p a) : Ok (openOutlined s p a) := by unfold openOutlined; step_ok [s_lay]
/-- `Side.notice`: what follows states no answer. -/
theorem s_notice (n s) : Ok (Side.notice n s) := by unfold Side.notice; step_ok [s_settle, s_openWith, s_openOutlined]
/-- `Side.answer`: what follows states no answer. -/
theorem s_answer (w a s) : Ok (Side.answer w a s) := by unfold Side.answer; step_ok [s_outlined]
/-- If `Side.key` takes a step, what follows states no answer. -/
theorem s_key (k a s) : OkO (Side.key k a s) := by unfold Side.key; step_ok [s_update]
end Side

end LeanPdf.Shell.Gui.Proof
