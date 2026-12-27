import LeanPdfGtkProof.Turns.Basic

/-!
# What a turn can lead to: marks and notes (task 30.19)

`SRC/DOC/gtk-shell-design.md` §9; the predicates are in `Turns/Basic.lean`.
-/

namespace LeanPdf.Shell.Gui.Proof

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui

section Edit
open Edit
theorem e_andThen {r f} (h : Ok r) (hf : ∀ p, Ok (f p)) : Ok (Edit.andThen r f) := by
  unfold Edit.andThen; exact ⟨h.cmds.append (hf _).cmds, h.send.append (hf _).send⟩
theorem e_telling {r t} (h : Ok r) : Ok (Edit.telling r t) := by unfold Edit.telling; step_ok
theorem e_put (e m b) : Ok (put e m b) := by unfold put; step_ok
theorem e_dropMark (e i) : Ok (dropMark e i) := by unfold dropMark; step_ok [e_telling, e_put]
theorem e_newline (s e) : Ok (noteNewline s e) := by unfold noteNewline; step_ok
theorem e_effect (s e f) : Ok (noteEffect s e f) := by unfold noteEffect; step_ok [e_put, e_dropMark, e_newline, e_telling]
theorem e_effects (s) (fx : List Note.Effect) {r} (h : Ok r) :
    Ok (fx.foldl (fun r x => Edit.andThen r (noteEffect s · x)) r) := by
  induction fx generalizing r with
  | nil => exact h
  | cons x fx ih => exact ih (e_andThen h fun _ => e_effect ..)
theorem e_unselect : Sends unselect := .cons rfl .nil
theorem e_note (s e v) : Ok (noteStep s e v) := by
  unfold noteStep; step_ok [e_telling, e_effects]
theorem e_openNote (s e i) : Ok (openNote s e i) := e_note ..
theorem e_commitBox (s e) : Ok (commitBox s e) := by unfold commitBox; step_ok [e_put, e_telling]
theorem e_highlight (s e c) : Ok (highlight s e c) := by unfold highlight; step_ok [e_unselect, e_put, e_telling]
theorem e_addNote (s e p) : Ok (addNote s e p) := by unfold addNote; step_ok [e_unselect, e_put, e_telling, e_openNote, e_andThen, e_note]
theorem e_deleteMark (s e) : Ok (deleteMark s e) := by unfold deleteMark; step_ok [e_dropMark, e_note, e_andThen]
theorem e_undo (s e b) : Ok (undoRedo s e b) := by unfold undoRedo; step_ok [e_andThen, e_commitBox, e_note, e_put, e_telling]
theorem e_settled (s e) : Ok (settled s e) := by unfold settled; step_ok [e_note, e_andThen, e_commitBox]
theorem e_turn (s e f t) : Ok (Edit.turn s e f t) := by unfold Edit.turn; step_ok [e_andThen, e_telling, e_settled]
theorem e_tool (s e t) : Ok (tool s e t) := by unfold tool; step_ok [e_telling, e_settled, e_turn, e_andThen, e_highlight, e_addNote]
theorem e_showAll (e) : Ok (showAll e) := by unfold showAll; step_ok [e_put, e_telling]
theorem e_hlPop (e x y b) : Ok (highlightPop e x y b) := by unfold highlightPop; step_ok [e_telling, e_put, e_showAll]
theorem e_restyle (e f b) : Ok (restyle e f b) := by unfold restyle; step_ok [e_put]
theorem e_slide (e r x) : Ok (slideTo e r x) := by unfold slideTo; step_ok [e_telling, e_restyle]
theorem e_popped (e x y b) : Ok (editorPop.popped e x y b) := by
  unfold editorPop.popped; step_ok [e_telling, e_restyle, e_slide]
theorem e_edPop (e x y b) : Ok (editorPop e x y b) := by unfold editorPop; step_ok [e_popped]
theorem e_drawnAnew (s) : Sends (drawnAnew s) := by unfold drawnAnew; step_ok
theorem e_seek (s e) : Ok (seekPreview s e) := by unfold seekPreview; step_ok [e_drawnAnew]
theorem e_take (s e g a) : Ok (takePreview s e g a) := by unfold takePreview; step_ok [e_drawnAnew]
theorem e_press (s e p) : OkO (Edit.press s e p) := by unfold Edit.press; step_ok [e_unselect, e_commitBox, e_andThen, e_openNote, e_note]
theorem e_move (s e p) : Ok (Edit.move s e p) := by unfold Edit.move; step_ok
theorem e_endStroke (s e p q) : Ok (endStroke s e p q) := by unfold endStroke; step_ok [e_telling, e_put]
theorem e_endMove (s e i p q f c) : Ok (endMove s e i p q f c) := by
  unfold endMove; step_ok [e_put, e_openNote, e_telling, e_note]
theorem e_newBox (s e p) : Ok (newBox s e p) := by unfold newBox; step_ok [e_unselect]
theorem e_clicked (s e p) : OkO (Edit.clicked s e p) := by unfold Edit.clicked; step_ok [e_unselect, e_openNote, e_newBox]
theorem e_pick (s e p) : Ok (pick s e p) := by unfold pick; step_ok
theorem e_pointed (p s) : OkO (pointed p s) := by unfold pointed; step_ok [e_press, e_pick, e_move, e_endStroke, e_endMove, e_clicked]
theorem e_clickAway (s e) : Ok (clickAway s e) := by unfold clickAway; step_ok [e_note]
theorem e_settle (s) {r} (h : Ok r) : Ok (Edit.settle s r) := by unfold Edit.settle; step_ok
theorem e_store (s e) : Ok (storeOpen s e) := by unfold storeOpen; step_ok [e_andThen, e_endStroke, e_commitBox, e_note]
theorem e_act (m s) : Ok (act m s) := by
  unfold act
  step_ok [e_tool, e_highlight, e_turn, e_showAll, e_andThen, e_settled, e_addNote, e_note, e_deleteMark, e_undo,
    e_hlPop, e_edPop, e_commitBox, e_store, e_put, e_clickAway]
theorem e_update (m s) : Ok (Edit.update m s) := e_settle s (e_act m s)
theorem e_notice (n s) : Ok (Edit.notice n s) := by unfold Edit.notice; step_ok [e_seek]
theorem e_answer (w a s) : Ok (Edit.answer w a s) := by unfold Edit.answer; step_ok [e_take]
theorem e_noteKey (s e k) : OkO (noteKeyDown s e k) := by unfold noteKeyDown; step_ok [e_note]
theorem e_keyDown (k s) : OkO (keyDown k s) := by
  unfold keyDown; step_ok [e_noteKey, e_note, e_deleteMark, e_commitBox, e_update]
theorem e_key (k a s) : OkO (Edit.key k a s) := okO_map (e_keyDown k s) fun _ => e_settle s
theorem e_pointer (p a s) : OkO (Edit.pointer p a s) := okO_map (e_pointed p s) fun _ => e_settle s
end Edit

end LeanPdf.Shell.Gui.Proof
