import LeanPdfGtkProof.Turns.Answers

/-!
# The panel with the files touched is open once the log is there (task 30.19)

`SRC/DOC/gtk-shell-design.md` §9.5. After the message that brings the log only `calm` messages follow in the same turn:
requests for pictures and texts, and that the canvas has another size or another page is shown. None of them closes the
panel (`update_opens`).
-/

namespace LeanPdf.Shell.Gui.Proof

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui

/-- What can follow in the turn that brings the log. -/
def calm : Gui.Msg → Bool
  | .work (.ask ..) | .work (.drop _) | .canvas (.resized _) | .chrome .turned | .side .turned | .overlay .look
  | .overlay .leave => true
  | _ => false

/-- All messages of a list are `calm`. -/
def Calms (l : List Gui.Msg) : Prop := ∀ m ∈ l, calm m = true

/-- No message. -/
theorem Calms.nil : Calms [] := fun _ h => (List.not_mem_nil h).elim
/-- One more message. -/
theorem Calms.cons {c l} (h : calm c = true) (t : Calms l) : Calms (c :: l) := fun x hx =>
  (List.mem_cons.1 hx).elim (fun e => e ▸ h) (t x)
/-- Two lists of messages. -/
theorem Calms.append {l l'} (h : Calms l) (t : Calms l') : Calms (l ++ l') := fun x hx =>
  (List.mem_append.1 hx).elim (h x) (t x)
/-- Messages made from a list. -/
theorem Calms.map {α : Type} {l : List α} {f : α → Gui.Msg} (h : ∀ a, calm (f a) = true) : Calms (l.map f) := by
  intro x hx; obtain ⟨a, -, rfl⟩ := List.mem_map.1 hx; exact h a
/-- The same for a message that may not be there. -/
def CalmO (o : Option Gui.Msg) : Prop := ∀ t, o = some t → calm t = true
/-- No message. -/
theorem CalmO.none : CalmO none := fun _ h => (Option.some_ne_none _ h.symm).elim
/-- A message that is there. -/
theorem CalmO.some {m} (h : calm m = true) : CalmO (some m) := fun _ e => Option.some.inj e ▸ h
/-- Messages made from some elements of a list. -/
theorem Calms.filterMap {α : Type} {l : List α} {f : α → Option Gui.Msg} (h : ∀ a, CalmO (f a)) :
    Calms (l.filterMap f) := by
  intro x hx; obtain ⟨a, -, ha⟩ := List.mem_filterMap.1 hx; exact h a x ha

/-- A message that may not be there, as a list. -/
theorem Calms.toList {o : Option Gui.Msg} (h : CalmO o) : Calms o.toList := by
  intro x hx; exact h x (Option.mem_toList.1 hx)

/-- Goes through a list of messages. -/
macro "calms" : tactic => `(tactic|
  repeat' first
    | with_reducible exact Calms.nil
    | with_reducible exact CalmO.none
    | with_reducible refine CalmO.some ?_
    | with_reducible refine Calms.cons ?_ ?_
    | (guard_target =~ (calm _ = true); exact rfl)
    | (exact Calms.nil)
    | with_reducible refine Calms.append ?_ ?_
    | with_reducible refine Calms.filterMap fun _ => ?_
    | with_reducible refine Calms.toList ?_
    | split
    | dsimp only)

/-- What `Canvas.pageWants` sends is `calm`. -/
theorem n_page (s c b) : Calms (Canvas.pageWants s c b) := by
  unfold Canvas.pageWants
  calms
/-- What `Canvas.tileWants` sends is `calm`. -/
theorem n_tile (s c) : Calms (Canvas.tileWants s c) := by
  unfold Canvas.tileWants
  exact .append (.map fun _ => rfl) (.map fun _ => rfl)
/-- What `Canvas.settle` sends is `calm`. -/
theorem n_settle (s c) : Calms (Canvas.settle s c).send := by
  unfold Canvas.settle
  split
  · exact .nil
  · exact .append (n_page _ _ _) (n_tile _ _)
/-- What `Canvas.goTo` sends is `calm`. -/
theorem n_goTo (s c p b) : Calms (Canvas.goTo s c p b).send := by
  unfold Canvas.goTo
  dsimp only
  split
  · exact .nil
  · exact n_settle _ _
/-- What `Canvas.keep` sends is `calm`. -/
theorem n_keep (s c v t) : Calms (Canvas.keep s c v t).send := by
  unfold Canvas.keep
  dsimp only
  split
  · exact n_settle _ _
  · split
    · exact n_goTo _ _ _ _
    · exact n_settle _ _
/-- `Work.ask` sends no message. -/
theorem n_ask (s w p) : (Work.ask s w p).send = [] := by
  unfold Work.ask
  dsimp only
  split
  · split <;> rfl
  · unfold Work.watch; split <;> rfl
/-- What `Side.settle` sends is `calm`. -/
theorem n_side (s r) (h : Calms r.send) : Calms (Side.settle s r).send := by
  unfold Side.settle
  exact .append (.append h (.map fun _ => rfl)) (.map fun _ => rfl)
/-- What `Overlay.settle` sends is `calm`. -/
theorem n_overlay (s r) (h : Calms r.send) : Calms (Overlay.settle s r).send := by
  unfold Overlay.settle
  dsimp only
  refine .append (.append h ?_) ?_ <;> calms

/-- What `Overlay.leave` sends is `calm`. -/
theorem n_leave (s o) : Calms (Overlay.leave s o).send := by
  unfold Overlay.leave
  exact .map fun _ => rfl

/-- A `calm` message sends on only such messages and leaves the panel. -/
theorem n_handle (m s) (h : calm m = true) :
    Calms (handle m s).send ∧ (handle m s).state.chrome.files = s.chrome.files := by
  unfold calm at h
  split at h
  · rename_i w p
    refine ⟨?_, rfl⟩
    have e : (handle (.work (.ask w p)) s).send = [] := n_ask s w p
    rw [e]; exact .nil
  · exact ⟨.nil, rfl⟩
  · exact ⟨n_keep _ _ _ _, rfl⟩
  · refine ⟨?_, ?_⟩
    · unfold handle Chrome.update
      dsimp only [Turn.chrome]
      calms
    · unfold handle Chrome.update
      dsimp only [Turn.chrome]
      split <;> rfl
  · refine ⟨?_, rfl⟩
    unfold handle Side.update
    dsimp only [Turn.side]
    split
    · exact .nil
    · refine n_side _ _ ?_
      calms
  · refine ⟨n_overlay _ _ ?_, rfl⟩
    dsimp only
    unfold Overlay.look
    split <;> exact .nil
  · exact ⟨n_overlay _ _ (n_leave _ _), rfl⟩
  · cases h

/-- A run over `calm` messages leaves the panel. -/
theorem n_run (n) (ms : List Gui.Msg) (s cmds) (h : Calms ms) : (run n ms s cmds).1.chrome.files = s.chrome.files := by
  induction n generalizing ms s cmds with
  | zero => cases ms <;> rfl
  | succ n ih =>
    cases ms with
    | nil => rfl
    | cons m rest =>
      have g := n_handle m s (h m List.mem_cons_self)
      unfold run
      exact (ih _ _ _ (g.1.append fun x hx => h x (List.mem_cons_of_mem _ hx))).trans g.2

/-- The end of a turn leaves the panel. -/
theorem n_tail (m s) : (update m s).1.chrome.files = (run mostSteps ((held m s).getD [m]) s []).1.chrome.files := by
  unfold update
  generalize run mostSteps ((held m s).getD [m]) s [] = r
  obtain ⟨t, cmds⟩ := r
  dsimp only
  have h1 : (if t.room == t.canvas.view then (t, cmds)
      else run mostSteps [.canvas (.resized t.room)] t cmds).1.chrome.files = t.chrome.files := by
    split
    · rfl
    · exact n_run _ _ _ _ (.cons rfl .nil)
  generalize (if t.room == t.canvas.view then (t, cmds)
      else run mostSteps [.canvas (.resized t.room)] t cmds) = p at h1 ⊢
  obtain ⟨t1, cmds1⟩ := p
  dsimp only at h1 ⊢
  have h2 : (if !t1.opts.bars || t1.gen == s.gen && t1.canvas.page == s.canvas.page then (t1, cmds1)
      else run mostSteps [.chrome .turned, .side .turned] t1 cmds1).1.chrome.files = t.chrome.files := by
    split
    · exact h1
    · exact (n_run _ _ _ _ (.cons rfl (.cons rfl .nil))).trans h1
  generalize (if !t1.opts.bars || t1.gen == s.gen && t1.canvas.page == s.canvas.page then (t1, cmds1)
      else run mostSteps [.chrome .turned, .side .turned] t1 cmds1) = p at h2 ⊢
  obtain ⟨t2, cmds2⟩ := p
  dsimp only at h2 ⊢
  have h3 : (if Overlay.lacks t2 then run mostSteps [.overlay .look] t2 cmds2 else (t2, cmds2)).1.chrome.files =
      t.chrome.files := by
    split
    · exact (n_run _ _ _ _ (.cons rfl .nil)).trans h2
    · exact h2
  generalize (if Overlay.lacks t2 then run mostSteps [.overlay .look] t2 cmds2 else (t2, cmds2)) = p at h3 ⊢
  obtain ⟨t3, cmds3⟩ := p
  dsimp only at h3 ⊢
  have h4 : (if (Overlay.spare t3).isEmpty then (t3, cmds3) else run mostSteps [.overlay .leave] t3 cmds3).1.chrome.files =
      t.chrome.files := by
    split
    · exact h3
    · exact (n_run _ _ _ _ (.cons rfl .nil)).trans h3
  generalize (if (Overlay.spare t3).isEmpty then (t3, cmds3) else run mostSteps [.overlay .leave] t3 cmds3) = p at h4 ⊢
  obtain ⟨t4, cmds4⟩ := p
  rw [drawStills_files]
  exact (forget_files t4).trans h4

/-- **When the log is there the panel is open and has it.** -/
theorem update_opens (log s) : (update (.reply (.log log)) s).1.chrome.files = some log := by
  have e : held (.reply (.log log)) s = none := by unfold held; split <;> first | rfl | contradiction
  rw [n_tail, e, Option.getD_none, show mostSteps = 9997 + 1 + 1 + 1 from rfl, run,
    show (handle (.reply (.log log)) s).send ++ [] = [.chrome (.files log)] from rfl, run,
    show (handle (.chrome (.files log)) (handle (.reply (.log log)) s).state).send ++ [] = [] from rfl, run]
  rfl

end LeanPdf.Shell.Gui.Proof
