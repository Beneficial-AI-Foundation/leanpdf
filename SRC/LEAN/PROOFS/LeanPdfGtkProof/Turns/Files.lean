import LeanPdfGtkProof.Turns.Basic

/-!
# What a turn can lead to: files (task 30.19)

`SRC/DOC/gtk-shell-design.md` §9; the predicates are in `Turns/Basic.lean`.
-/

namespace LeanPdf.Shell.Gui.Proof

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui

variable [Panels]

section Files
open Files
/-- `withJob`: what follows states no answer. -/
theorem f_withJob (f w) {g} (h : ∀ j, Ok (g j)) : Ok (withJob f w g) := by unfold withJob; step_ok [h]
/-- `watched`: what follows states no answer. -/
theorem f_watched {r} (h : Ok r) : Ok (watched r) := by unfold watched; step_ok
/-- The commands of `closing` state no answer. -/
theorem f_closing (f) : Cmds (closing f) := by unfold closing; step_ok
/-- `fail`: what follows states no answer. -/
theorem f_fail (f t) : Ok (fail f t) := by unfold fail; step_ok [f_closing]
/-- `cancelled`: what follows states no answer. -/
theorem f_cancelled (f) : Ok (cancelled f) := by unfold cancelled; step_ok [f_fail]
/-- `leave`: what follows states no answer. -/
theorem f_leave (f) : Ok (leave f) := by unfold leave; step_ok
/-- `Files.start`: what follows states no answer. -/
theorem f_start (f o) : Ok (Files.start f o) := by unfold Files.start; step_ok [f_leave]
/-- `chooseHere`: what follows states no answer. -/
theorem f_chooseHere (s f j c d) : Ok (chooseHere s f j c d) := by unfold chooseHere; step_ok
/-- `choosePanel`: what follows states no answer. -/
theorem f_choosePanel (on : ∀ d, d.mode ≠ .directory → Panels.on d) (f j c a) : Ok (choosePanel f j c a) :=
  ⟨.cons (on _ (by dsimp only; split <;> exact nofun)) (.cons rfl .nil), .cons rfl (.cons rfl .nil)⟩
/-- `choose`: what follows states no answer. -/
theorem f_choose {s} (hs : Asking s) (f j c d) : Ok (choose s f j c d) := by
  unfold choose
  repeat' split
  all_goals first
    | exact f_chooseHere ..
    | (rename_i h; exact f_choosePanel (hs (Bool.and_eq_true_iff.1 h).1) ..)
/-- `Files.readFile`: what follows states no answer. -/
theorem f_readFile (f j g) : Ok (Files.readFile f j g) := by unfold Files.readFile; step_ok
/-- `Files.ask`: what follows states no answer. -/
theorem f_ask (f j q) : Ok (Files.ask f j q) := by unfold Files.ask; step_ok
/-- `Files.go`: what follows states no answer. -/
theorem f_go {s} (hs : Asking s) (f d t) : Ok (Files.go s f d t) := by
  unfold Files.go; step_ok [f_leave, f_choose hs, f_readFile]
/-- `goOn`: what follows states no answer. -/
theorem f_goOn {s} (hs : Asking s) (n) : Ok (goOn s n) := by unfold goOn; step_ok [f_ask, f_go hs, f_closing]
/-- `cannot`: what follows states no answer. -/
theorem f_cannot (f j w) : Ok (cannot f j w) := f_fail ..
/-- `prepare`: what follows states no answer. -/
theorem f_prepare (s f j) : Ok (prepare s f j) := by unfold prepare; step_ok [f_cannot]
/-- `probe`: what follows states no answer. -/
theorem f_probe (f j) : Ok (probe f j) := by unfold probe; step_ok
/-- `Files.compare`: what follows states no answer. -/
theorem f_compare (f j) : Ok (Files.compare f j) := by unfold Files.compare; step_ok
/-- `Files.write`: what follows states no answer. -/
theorem f_write (s f j) : Ok (Files.write s f j) := by unfold Files.write; step_ok [f_cannot]
/-- `proceed`: what follows states no answer. -/
theorem f_proceed (s f j) : Ok (proceed s f j) := by unfold proceed; step_ok [f_write, f_compare, f_prepare]
/-- `save`: what follows states no answer. -/
theorem f_save (s) : Ok (save s) := by unfold save; step_ok [f_prepare]
/-- `probed`: what follows states no answer. -/
theorem f_probed (s f j t) : Ok (probed s f j t) := by
  unfold probed; step_ok [f_cannot, f_fail, f_compare, f_proceed, f_ask]
/-- `prepared`: what follows states no answer. -/
theorem f_prepared (s f j d t) : Ok (prepared s f j d t) := by unfold prepared; step_ok [f_write]
/-- `built`: what follows states no answer. -/
theorem f_built (f j b r a) : Ok (built f j b r a) := by unfold built; step_ok [f_cannot]
/-- `checked`: what follows states no answer. -/
theorem f_checked (s f j b t) : Ok (checked s f j b t) := by unfold checked; step_ok [f_probe, f_compare, f_write]
/-- `compared`: what follows states no answer. -/
theorem f_compared (s f j d) : Ok (compared s f j d) := by unfold compared; step_ok [f_ask, f_write]
/-- `wrote`: what follows states no answer. -/
theorem f_wrote (s f j) : Ok (wrote s f j) := by unfold wrote; step_ok [f_start]
/-- `imported`: what follows states no answer. -/
theorem f_imported (s f n b) : Ok (imported s f n b) := by unfold imported; step_ok [f_fail]
/-- `attachment`: what follows states no answer. -/
theorem f_attachment (s r) : Ok (attachment s r) := by unfold attachment; step_ok
/-- `dropped`: what follows states no answer. -/
theorem f_dropped (f p t) : Ok (dropped f p t) := by unfold dropped; step_ok
/-- `pickHanded`: what follows states no answer. -/
theorem f_pickHanded (f p t) : Ok (pickHanded f p t) := by unfold pickHanded; step_ok
/-- `granted`: what follows states no answer. -/
theorem f_granted (s j a g) : Ok (granted s j a g) := by
  unfold granted; step_ok [f_readFile, f_probe, f_proceed, f_cannot]
/-- `fileDone`: what follows states no answer. -/
theorem f_fileDone (s r) : Ok (fileDone s r) := by
  unfold fileDone
  step_ok [f_withJob, f_imported, f_fail, f_start, f_dropped, f_pickHanded, f_probed, f_prepared, f_cannot, f_checked, f_compared, f_wrote]
/-- `chooserDone`: what follows states no answer. -/
theorem f_chooserDone (s r) : Ok (chooserDone s r) := by unfold chooserDone; step_ok [f_withJob, f_granted, f_fail]
/-- `tick`: what follows states no answer. -/
theorem f_tick (f) : Ok (tick f) := by unfold tick; step_ok
/-- `panelDone`: what follows states no answer. -/
theorem f_panelDone (s n a) : Ok (panelDone s n a) := by
  unfold panelDone; step_ok [f_probe, f_readFile, f_cancelled, f_chooseHere]
/-- `panelOld`: what follows states no answer. -/
theorem f_panelOld (f n) : Ok (panelOld f n) := by unfold panelOld; step_ok
/-- `noPanel`: what follows states no answer. -/
theorem f_noPanel (f) : Ok (noPanel f) := by unfold noPanel; step_ok
/-- `openedOutside`: what follows states no answer. -/
theorem f_openedOutside (f p) : Ok (openedOutside f p) := by unfold openedOutside; step_ok
/-- `handedOver`: what follows states no answer. -/
theorem f_handedOver (s n) : Ok (handedOver s n) := by unfold handedOver; step_ok [f_closing]
/-- Every message to the files but an answer to a question, what is done in the chooser, and a drop. -/
theorem f_update (m) {s} (hs : Asking s) (h : quiet (.files m) = true) : Ok (Files.update m s) := by
  unfold Files.update
  apply f_watched
  unfold step
  cases m with
  | answered | chooser | dropped => cases h
  | _ => step_ok [f_goOn hs, f_save, f_choose hs, f_attachment, f_fileDone, f_chooserDone, f_tick, f_panelDone,
      f_panelOld, f_noPanel, f_openedOutside, f_handedOver]
/-- `Files.notice`: what follows states no answer. -/
theorem f_notice (n s) : Ok (Files.notice n s) := by unfold Files.notice; step_ok
/-- `Files.opened`: what follows states no answer. -/
theorem f_opened (f n a) : Ok (Files.opened f n a) := by unfold Files.opened; step_ok [f_leave]
/-- `Files.answer`: what follows states no answer. -/
theorem f_answer (w a) {s} (hs : Asking s) : Ok (Files.answer w a s) := by
  unfold Files.answer Files.replied
  step_ok [f_watched, f_opened, f_withJob, f_choose hs, f_fail, f_built]
end Files

end LeanPdf.Shell.Gui.Proof
