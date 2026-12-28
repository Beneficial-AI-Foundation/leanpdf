import LeanPdfGtkProof.Turns.Basic

/-!
# What a turn can lead to: selection, find and links (task 30.19)

`SRC/DOC/gtk-shell-design.md` §9; the predicates are in `Turns/Basic.lean`.
-/

namespace LeanPdf.Shell.Gui.Proof

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui

variable [Panels]

section Overlay
open Overlay
/-- `look`: what follows states no answer. -/
theorem o_look (s o) : Ok (look s o) := by unfold look; step_ok
/-- `leave`: what follows states no answer. -/
theorem o_leave (s o) : Ok (leave s o) := by unfold leave; step_ok
/-- `rested`: what follows states no answer. -/
theorem o_rested (s o) : Ok (rested s o) := by unfold rested; step_ok
/-- `Overlay.settle`: what follows states no answer. -/
theorem o_settle (s) {r} (h : Ok r) : Ok (Overlay.settle s r) := by unfold Overlay.settle; step_ok
/-- `Overlay.andThen`: what follows states no answer. -/
theorem o_andThen {r f} (h : Ok r) (hf : ∀ p, Ok (f p)) : Ok (Overlay.andThen r f) := by
  unfold Overlay.andThen; step_ok [hf]
/-- `Part.linkFocus` only moves the focus. -/
theorem o_linkFocus (o : Part) : Cmds o.linkFocus := by
  intro c hc
  unfold Part.linkFocus at hc
  obtain ⟨_, -, rfl⟩ := Option.map_eq_some_iff.1 (Option.mem_toList.1 hc)
  exact trivial
/-- `Overlay.ask`: what follows states no answer. -/
theorem o_ask (o a) : Ok (Overlay.ask o a) := by unfold Overlay.ask; step_ok [o_linkFocus]
/-- `Overlay.clicked`: what follows states no answer. -/
theorem o_clicked (s o) : Ok (Overlay.clicked s o) := by unfold Overlay.clicked; step_ok [o_ask]
/-- `copyAddress`: what follows states no answer. -/
theorem o_copyAddress (o u a) : Ok (copyAddress o u a) := by unfold copyAddress; step_ok
/-- The no to a link states no answer. -/
theorem o_no (o) : Ok (Overlay.answered o false) := by
  unfold Overlay.answered
  split
  · exact ok_same _
  · exact ok_say _ _
/-- `Overlay.questionKey`: what follows states no answer. -/
theorem o_questionKey (o u k a) : Ok (Overlay.questionKey o u k a) := by
  unfold Overlay.questionKey; step_ok [o_no, o_copyAddress, o_linkFocus]
/-- `resolve`: what follows states no answer. -/
theorem o_resolve (s o) : Ok (resolve s o) := by unfold resolve; step_ok
/-- `Overlay.follow`: what follows states no answer. -/
theorem o_follow (s o) : Ok (Overlay.follow s o) := by unfold Overlay.follow; step_ok [o_resolve]
/-- `Overlay.press`: what follows states no answer. -/
theorem o_press (s o p) : Ok (Overlay.press s o p) := by unfold Overlay.press; step_ok [o_resolve]
/-- `Overlay.move`: what follows states no answer. -/
theorem o_move (s o p) : Ok (Overlay.move s o p) := by unfold Overlay.move; step_ok [o_follow]
/-- `release`: what follows states no answer. -/
theorem o_release (s o p) : Ok (release s o p) := by unfold release; step_ok [o_resolve]
/-- `selectPage`: what follows states no answer. -/
theorem o_selectPage (s o p) : Ok (selectPage s o p) := by unfold selectPage; step_ok
/-- `selectAll`: what follows states no answer. -/
theorem o_selectAll (s o) : Ok (selectAll s o) := by unfold selectAll; step_ok [o_selectPage]
/-- `copy`: what follows states no answer. -/
theorem o_copy (s o a) : Ok (copy s o a) := by unfold copy; step_ok
/-- `ended`: what follows states no answer. -/
theorem o_ended (o n) : Ok (ended o n) := ok_say ..
/-- `stopped`: what follows states no answer. -/
theorem o_stopped (o) : Ok (stopped o) := by unfold stopped; step_ok [o_ended]
/-- `advance`: what follows states no answer. -/
theorem o_advance (s n o) : Ok (advance s n o) := by
  induction n generalizing o with
  | zero => unfold advance; step_ok
  | succ n ih => unfold advance; step_ok [ih, o_ended, o_stopped]
/-- `seekNext`: what follows states no answer. -/
theorem o_seekNext (s o f) : Ok (seekNext s o f) := by unfold seekNext seek; step_ok [o_advance]
/-- `Overlay.find`: what follows states no answer. -/
theorem o_find (s o f) : Ok (Overlay.find s o f) := by unfold Overlay.find seek; step_ok [o_advance, o_seekNext, o_stopped, o_ended]
/-- `overdue`: what follows states no answer. -/
theorem o_overdue (o n) : Ok (overdue o n) := by unfold overdue; step_ok [o_stopped]
/-- `resume`: what follows states no answer. -/
theorem o_resume (s o) : Ok (resume s o) := by
  unfold resume; step_ok [o_andThen, o_selectPage, o_resolve, o_clicked, o_advance]
/-- `Overlay.notice`: what follows states no answer. -/
theorem o_notice (n s) : Ok (Overlay.notice n s) := by unfold Overlay.notice; step_ok [o_settle, o_resume]
/-- `Overlay.answer`: what follows states no answer. -/
theorem o_answer (w a s) : Ok (Overlay.answer w a s) := by unfold Overlay.answer; step_ok
/-- `finished`: what follows states no answer. -/
theorem o_finished (o u a) : Ok (finished o u a) := by unfold finished; step_ok [o_copyAddress]
/-- If `Overlay.key` takes a step, what follows states no answer. -/
theorem o_key (k a s) : OkO (Overlay.key k a s) := by
  unfold Overlay.key; step_ok [o_questionKey, o_finished, o_settle, o_seekNext]
/-- If `released` takes a step, what follows states no answer. -/
theorem o_released (s o p) : OkO (released s o p) := by
  unfold released; step_ok [o_settle, o_andThen, o_release, o_clicked]
/-- If `Overlay.pointer` takes a step, what follows states no answer. -/
theorem o_pointer (p a s) : OkO (Overlay.pointer p a s) := by
  unfold Overlay.pointer
  step_ok [o_finished, o_settle, o_press, o_move, o_linkFocus, o_released]
/-- Every message to the overlay but the yes to a link. -/
theorem o_update (m s) (h : quiet (.overlay m) = true) : Ok (Overlay.update m s) := by
  unfold Overlay.update
  cases m with
  | linkAnswer => cases h
  | _ =>
    step_ok [o_settle, o_selectAll, o_copy, o_find, o_advance, o_look, o_rested, o_leave, o_overdue, o_follow, o_ask]
end Overlay

end LeanPdf.Shell.Gui.Proof
