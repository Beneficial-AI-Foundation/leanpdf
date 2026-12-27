import LeanPdfGtkProof.Turns.Basic

/-!
# What a turn can lead to: the pages (task 30.19)

`SRC/DOC/gtk-shell-design.md` §9; the predicates are in `Turns/Basic.lean`.
-/

namespace LeanPdf.Shell.Gui.Proof

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui

section Canvas
open Canvas

theorem pageWants_ok (s c b) : Sends (pageWants s c b) := by unfold pageWants; step_ok
theorem tileWants_ok (s c) : Sends (tileWants s c) := by unfold tileWants; step_ok
theorem c_settle (s c) : Ok (Canvas.settle s c) := by unfold Canvas.settle; step_ok [pageWants_ok, tileWants_ok]
theorem c_paced {r} (h : Ok r) : Ok (Canvas.paced r) := by unfold Canvas.paced; step_ok
theorem c_scroll (s c x y) : Ok (scroll s c x y) := by unfold scroll; step_ok [c_paced, c_settle]
theorem c_scrollTo (s c x y) : Ok (scrollTo s c x y) := by unfold scrollTo; step_ok [c_scroll]
theorem c_along (s c a d) : Ok (scrollAlong s c a d) := by unfold scrollAlong; step_ok [c_scroll]
theorem c_goTo (s c p b) : Ok (goTo s c p b) := by unfold goTo; step_ok [c_settle]
theorem c_turnTo (s c p b) : Ok (turnTo s c p b) := by unfold turnTo; step_ok [c_goTo]
theorem c_jump (s c j) : Ok (jump s c j) := by unfold jump; step_ok [c_settle]
theorem c_revisit (s c t n) : Ok (revisit s c t n) := by unfold revisit; step_ok [c_settle]
theorem c_go (s c g) : Ok (go s c g) := by unfold go; step_ok [c_turnTo, c_goTo, c_jump, c_revisit]
theorem c_wheel (s c d) : Ok (wheel s c d) := by unfold wheel; step_ok [c_goTo, c_scrollTo]
theorem c_anchored (s c d x y) : Ok (anchored s c d x y) := by unfold anchored; step_ok [c_settle]
theorem c_setZoom (s c z p) : Ok (setZoom s c z p) := by unfold setZoom; step_ok [c_anchored]
theorem c_setView (s c m p) : Ok (setView s c m p) := by unfold setView; step_ok [c_goTo]
theorem c_rotate (s c b) : Ok (rotate s c b) := by unfold rotate; step_ok [c_anchored]
theorem c_keep (s c v t) : Ok (keep s c v t) := by unfold keep; step_ok [c_goTo, c_settle]
theorem c_resize (s c v) : Ok (resize s c v) := c_keep ..
theorem c_rescale (s c v) : Ok (rescale s c v) := c_keep ..
theorem c_point (s c p) : Ok (point s c p) := by unfold point; step_ok [c_scrollTo, c_along]
theorem c_update (m s) : Ok (Canvas.update m s) := by
  unfold Canvas.update
  step_ok [c_go, c_wheel, c_scroll, c_settle, c_point, c_paced, c_setZoom, c_rotate, c_setView, c_resize, c_rescale]
theorem c_notice (n s) : Ok (Canvas.notice n s) := by unfold Canvas.notice; step_ok [c_settle, c_paced]
theorem c_noted (c p b) : Ok (noted c p b) := by unfold noted; step_ok
theorem c_answer (w a s) : Ok (Canvas.answer w a s) := by unfold Canvas.answer; step_ok [c_noted]
theorem c_key (k a s) : OkO (Canvas.key k a s) := by unfold Canvas.key; step_ok [c_go, c_along]
end Canvas

end LeanPdf.Shell.Gui.Proof
