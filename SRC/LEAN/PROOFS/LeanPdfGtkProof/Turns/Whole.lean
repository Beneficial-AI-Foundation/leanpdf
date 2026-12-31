import LeanPdfGtkProof.Turns.Canvas
import LeanPdfGtkProof.Turns.WorkSide
import LeanPdfGtkProof.Turns.Overlay
import LeanPdfGtkProof.Turns.Edit
import LeanPdfGtkProof.Turns.Files
import LeanPdfGtkProof.Turns.Chrome

/-!
# A whole turn of the lean-gtk viewer (task 30.19)

`SRC/DOC/gtk-shell-design.md` §9. `Gui.update` handles a message and all that follows from it. Here: a command of the
turn that states an answer of the user comes from the first message itself (`update_cmds`), and the log that the files
panel shows changes only by the message that brings one (`update_files`).
-/

namespace LeanPdf.Shell.Gui.Proof

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui

variable [Panels]

/-- What a turn issues and sends states no answer. -/
structure OkT (t : Turn) : Prop where
  /-- Its commands. -/
  cmds : Cmds t.cmds
  /-- Its messages. -/
  send : Sends t.send

/-- The log that the panel shows is as before, or the panel is closed. -/
def KeepsS (s t : State) : Prop := t.chrome.files = none ∨ t.chrome.files = s.chrome.files

omit [Panels] in
/-- Nothing has changed. -/
theorem KeepsS.refl (s : State) : KeepsS s s := .inr rfl
omit [Panels] in
/-- Two changes, one after the other. -/
theorem KeepsS.trans {a b c : State} (h : KeepsS a b) (k : KeepsS b c) : KeepsS a c :=
  k.elim .inl fun e => h.elim (fun h => .inl (e.trans h)) fun h => .inr (e.trans h)

/-- A step of the files area may ask for a panel later in the turn too: the option stays. -/
theorem Asking.keep {s t : State} (hs : Asking s) (h : t.opts.systemFiles = s.opts.systemFiles) : Asking t :=
  fun k => hs (h ▸ k)

/-- Both facts about a turn that begins at `s`. -/
def Good (s : State) (t : Turn) : Prop := OkT t ∧ KeepsS s t.state
/-- The same for one that may not be taken. -/
def GoodO (s : State) (t : Option Turn) : Prop := ∀ u, t = some u → Good s u

/-- A step of the area as a turn (`canvas`). -/
theorem g_canvas {s r} (h : Ok r) : Good s (.canvas s r) := ⟨⟨h.cmds, h.send⟩, .inr rfl⟩
/-- A step of the area as a turn (`overlay`). -/
theorem g_overlay {s r} (h : Ok r) : Good s (.overlay s r) := ⟨⟨h.cmds, h.send⟩, .inr rfl⟩
/-- A step of the area as a turn (`edit`). -/
theorem g_edit {s r} (h : Ok r) : Good s (.edit s r) := ⟨⟨h.cmds, h.send⟩, .inr rfl⟩
/-- A step of the area as a turn (`side`). -/
theorem g_side {s r} (h : Ok r) : Good s (.side s r) := ⟨⟨h.cmds, h.send⟩, .inr rfl⟩
/-- A step of the area as a turn (`files`). -/
theorem g_files {s r} (h : Ok r) : Good s (.files s r) := ⟨⟨h.cmds, h.send⟩, .inr rfl⟩
/-- A step of the area as a turn (`work`). -/
theorem g_work {s r} (h : Ok r) : Good s (.work s r) := ⟨⟨h.cmds, h.send⟩, .inr rfl⟩
/-- A step of the area as a turn (`chrome`). -/
theorem g_chrome {s r} (h : Ok r) (k : Keeps s.chrome r) : Good s (.chrome s r) := ⟨⟨h.cmds, h.send⟩, k⟩
/-- No turn is taken. -/
theorem g_none {s} : GoodO s none := fun _ h => (Option.some_ne_none _ h.symm).elim
/-- A turn that is taken. -/
theorem g_some {s t} (h : Good s t) : GoodO s (some t) := fun _ e => Option.some.inj e ▸ h
/-- A step of an area as a turn. -/
theorem g_map {s : State} {π : Type} {r : Option (Step π)} {f : Step π → Turn} (h : ∀ t, r = some t → Good s (f t)) :
    GoodO s (r.map f) := by
  cases r with
  | none => exact g_none
  | some r => exact g_some (h r rfl)
/-- A turn that only sends messages. -/
theorem g_send {s t : State} {l} (k : KeepsS s t) (h : Sends l) : Good s { state := t, send := l } := ⟨⟨.nil, h⟩, k⟩

/-- The answer of the worker, given to all areas. -/
theorem g_answer (w a) {s} (hs : Asking s) : Good s (answer w a s) := by
  unfold answer
  split
  · exact g_canvas (c_answer ..)
  · exact g_canvas (c_answer ..)
  · exact g_side (s_answer ..)
  · exact g_side (s_answer ..)
  · exact g_side (s_answer ..)
  · exact g_overlay (o_answer ..)
  · exact g_overlay (o_answer ..)
  · exact g_chrome (h_answer ..) (k_answer ..)
  · exact g_files (f_answer _ _ hs)
  · exact g_files (f_answer _ _ hs)
  · exact g_files (f_answer _ _ hs)
  · exact g_edit (e_answer ..)

/-- Several steps in turn. -/
theorem g_steps {s : State} (steps : List (State → Turn)) (h : ∀ f ∈ steps, ∀ t, Good t (f t)) (t : Turn) (g : Good s t) :
    Good s (steps.foldl (init := t) fun t step =>
      let u := step t.state
      { state := u.state, cmds := t.cmds ++ u.cmds, send := t.send ++ u.send }) := by
  induction steps generalizing t with
  | nil => exact g
  | cons f fs ih =>
    refine ih (fun f hf => h f (List.mem_cons_of_mem _ hf)) _ ?_
    have u := h f List.mem_cons_self t.state
    exact ⟨⟨g.1.cmds.append u.1.cmds, g.1.send.append u.1.send⟩, g.2.trans u.2⟩

/-- A notice, given to all areas. -/
theorem g_notice (n s) : Good s (notice n s) := by
  unfold notice
  dsimp only
  refine g_steps _ ?_ _ ⟨⟨.nil, .nil⟩, ?_⟩
  · simp only [List.mem_cons, List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq]
    exact ⟨fun _ => g_work (w_notice ..), fun _ => g_files (f_notice ..), fun _ => g_side (s_notice ..),
      fun _ => g_edit (e_notice ..), fun _ => g_overlay (o_notice ..), fun _ => g_chrome (h_notice ..) (k_notice ..),
      fun _ => g_canvas (c_notice ..)⟩
  · split <;> exact .inr rfl

/-- The first of several turns that is taken. -/
theorem g_first {s : State} (fs : List (Unit → Option Turn)) (h : ∀ f ∈ fs, GoodO s (f ())) :
    Good s ((fs.findSome? (· ())).getD { state := s }) := by
  cases e : fs.findSome? (· ()) with
  | none => exact g_send (.refl s) .nil
  | some t =>
    obtain ⟨f, hf, ht⟩ := List.exists_of_findSome?_eq_some e
    exact h f hf t ht

/-- **A key that no question and no chooser takes** states no answer. -/
theorem g_key (k a s) (h : k.down = true → Files.key k a s = none) : Good s (key k a s) := by
  unfold key
  dsimp only
  split
  · rename_i down
    rw [h down]
    refine g_first _ ?_
    simp only [List.mem_cons, List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq]
    refine ⟨g_none, g_map fun r h => g_chrome (h_first _ _ _ r h) (k_first _ _ _ r h), ?_, ?_,
      g_map fun r h => g_side (s_key _ _ _ r h), g_map fun r h => g_canvas (c_key _ _ _ r h),
      g_map fun r h => g_chrome (h_key _ _ _ r h) (k_key _ _ _ r h), ?_⟩
    · split
      · exact g_map fun r h => g_edit (e_key _ _ _ r h)
      · exact g_none
    · split
      · exact g_map fun r h => g_overlay (o_key _ _ _ r h)
      · exact g_none
    · split
      · exact g_some (g_send (.refl s) (.cons rfl .nil))
      · exact g_none
  · exact g_send (.refl s) .nil

omit [Panels] in
/-- What a gesture becomes is `quiet`. -/
theorem held_quiet {m s l} (h : held m s = some l) : Sends l := by
  have kept {c : Prop} [Decidable c] {x : List Gui.Msg} (h : (if c then none else some x) = some l) : x = l := by
    split at h
    · cases h
    · exact Option.some.inj h
  unfold held at h
  split at h
  · cases h
  · cases h
  · exact kept h ▸ .cons rfl .nil
  · cases h; exact .nil
omit [Panels] in
/-- What closes a dialog is `quiet`. -/
theorem dismiss_quiet (t) : quiet (dismiss t) = true := by cases t <;> rfl
omit [Panels] in
/-- What a command of the menu becomes is `quiet`. -/
theorem route_quiet (a c) : quiet (route a c) = true := by cases c <;> rfl
omit [Panels] in
/-- The first messages of a turn are `quiet` if the message itself is. -/
theorem held_getD {m s l} (h : Sends l) : Sends ((held m s).getD l) := by
  cases e : held m s with
  | none => exact h
  | some l => exact held_quiet e

/-- That the user did something is noted, and states no answer. -/
theorem g_acted {s t} (a d) (g : Good s t) : Good s (t.acted a d) := by
  unfold Turn.acted
  split
  · exact g
  · refine ⟨⟨g.1.cmds.append (.cons rfl .nil), .append ?_ g.1.send⟩, g.2⟩
    split
    · exact .cons rfl .nil
    · exact .nil

omit [Panels] in
/-- `Chrome.Part.grab` leaves the log. -/
theorem grab_files (c : Chrome.Part) (a) : (c.grab a).files = c.files := by
  unfold Chrome.Part.grab; split <;> rfl

/-- The pointer states no answer: buttons have messages of their own. -/
theorem g_gesture_pointer (e : LeanGtk.Event) (a s) (h : ∀ k, e.raw ≠ .key k) : Good s (handle (.gesture e a) s) := by
  unfold handle
  dsimp only
  split
  · rename_i k hk; exact (h k hk).elim
  · refine g_acted _ _ ?_
    split
    · refine ⟨⟨.cons rfl .nil, ?_⟩, .inr (grab_files ..)⟩
      dsimp only
      split
      · exact .nil
      · split <;> exact .cons rfl .nil
    · refine g_send (.inr (grab_files ..)) (.append ?_ (.cons rfl .nil))
      split
      · exact .nil
      · split <;> exact .cons rfl .nil
    · refine g_send (.refl s) ?_
      split
      · exact .nil
      · split <;> exact .cons rfl .nil
  · exact g_send (.refl s) .nil

/-- **A message that states no answer leads to none**, and leaves the log of the panel. -/
theorem g_handle (m) {s} (hs : Asking s) (h : quiet m = true) : Good s (handle m s) := by
  cases m with
  | canvas m => exact g_canvas (c_update ..)
  | overlay m => exact g_overlay (o_update _ _ h)
  | edit m => exact g_edit (e_update ..)
  | chrome m => exact g_chrome (h_update ..) (k_update _ _ h)
  | side m => exact g_side (s_update ..)
  | files m => exact g_files (f_update _ hs h)
  | work m => exact g_work (w_update ..)
  | gesture | held | key | reply => cases h
  | pointer p a =>
    unfold handle
    dsimp only
    split
    · exact g_send (.refl s) (held_quiet ‹_›)
    · cases hp : Edit.pointer p a s with
      | some r => exact g_edit (e_pointer _ _ _ r hp)
      | none =>
        cases hq : Overlay.pointer p a s with
        | some r => exact g_overlay (o_pointer _ _ _ r hq)
        | none => exact g_send (.refl s) .nil
  | dragged p => exact g_send (.refl s) (.cons rfl .nil)
  | pauseOver n =>
    refine g_send ?_ .nil
    split <;> exact .inr rfl
  | window e =>
    cases e with
    | resized => exact g_send (.inr rfl) .nil
    | closeRequested => exact g_send (.refl s) (.cons rfl .nil)
    | _ => exact g_send (.refl s) .nil
  | scaled scale =>
    unfold handle
    dsimp only
    split
    · exact g_send (.refl s) .nil
    · exact g_send (.inr rfl) (.cons rfl (.cons rfl .nil))
  | command c a =>
    unfold handle
    dsimp only
    have acted {t : Turn} (g : Good s t) : Good s ((a.map (t.acted · false)).getD t) := by
      cases a with
      | none => exact g
      | some a => exact g_acted _ _ g
    refine acted ?_
    refine g_send (.refl s) (held_getD ?_)
    split
    · refine .append ?_ (.cons (route_quiet ..) .nil)
      split
      · exact .cons rfl .nil
      · exact .nil
    · exact .nil
  | pressed p => exact g_send (.refl s) (.map dismiss_quiet)
  | opening t => exact g_send (.refl s) (.map dismiss_quiet)
  | escape =>
    unfold handle
    dsimp only
    refine g_send (.refl s) (held_getD (.append ?_ (.cons rfl .nil)))
    split
    · exact .cons rfl .nil
    · exact .map dismiss_quiet
  | notice n => unfold handle; exact g_notice n s
  | actionOver n =>
    refine g_send ?_ .nil
    split <;> exact .inr rfl
  | answer w a => unfold handle; exact g_answer w a hs

/-! ### The options stay -/

omit [Panels] in
/-- That the user did something changes no option. -/
theorem acted_files (t : Turn) (a d) : (t.acted a d).state.opts.systemFiles = t.state.opts.systemFiles := by
  unfold Turn.acted; split <;> rfl
/-- A turn that may not be taken changes no option. -/
def OptsO (s : State) (t : Option Turn) : Prop := ∀ u, t = some u → u.state.opts = s.opts

omit [Panels] in
/-- No turn is taken. -/
theorem optsO_none {s} : OptsO s none := fun _ h => (Option.some_ne_none _ h.symm).elim
omit [Panels] in
/-- A step of an area as a turn. -/
theorem optsO_map {s : State} {π : Type} {r : Option (Step π)} {f : Step π → Turn} (h : ∀ r, (f r).state.opts = s.opts) :
    OptsO s (r.map f) := by
  cases r with
  | none => exact optsO_none
  | some r => exact fun _ e => Option.some.inj e ▸ h r
omit [Panels] in
/-- The first of several turns that is taken, when none changes an option. -/
theorem first_opts {s : State} (fs : List (Unit → Option Turn))
    (h : ∀ f ∈ fs, OptsO s (f ())) :
    (((fs.findSome? (· ())).getD { state := s } : Turn)).state.opts.systemFiles = s.opts.systemFiles := by
  cases e : fs.findSome? (· ()) with
  | none => rfl
  | some t =>
    obtain ⟨f, hf, ht⟩ := List.exists_of_findSome?_eq_some e
    exact congrArg _ (h f hf t ht)
omit [Panels] in
/-- A key changes no option. -/
theorem key_files (k a s) : (key k a s).state.opts.systemFiles = s.opts.systemFiles := by
  unfold key
  dsimp only
  split
  · refine first_opts _ ?_
    simp only [List.mem_cons, List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq]
    refine ⟨optsO_map fun _ => rfl, optsO_map fun _ => rfl, ?_, ?_, optsO_map fun _ => rfl, optsO_map fun _ => rfl,
      optsO_map fun _ => rfl, ?_⟩
    · split
      · exact optsO_map fun _ => rfl
      · exact optsO_none
    · split
      · exact optsO_map fun _ => rfl
      · exact optsO_none
    · split
      · exact fun _ e => Option.some.inj e ▸ rfl
      · exact optsO_none
  · rfl
omit [Panels] in
/-- **Whether the system has the panels for files stays as it was at the start.** -/
theorem handle_files' (m s) : (handle m s).state.opts.systemFiles = s.opts.systemFiles := by
  cases m with
  | gesture e a =>
    unfold handle
    dsimp only
    split
    · exact (acted_files ..).trans (key_files ..)
    · refine (acted_files ..).trans ?_
      split <;> rfl
    · rfl
  | held k => unfold handle; dsimp only; split <;> first | exact key_files .. | rfl
  | key k a => exact key_files ..
  | pointer p a =>
    unfold handle
    dsimp only
    split
    · rfl
    · cases Edit.pointer p a s with
      | some r => rfl
      | none => cases Overlay.pointer p a s <;> rfl
  | pauseOver | actionOver => unfold handle; dsimp only; split <;> rfl
  | window e => cases e <;> rfl
  | scaled => unfold handle; dsimp only; split <;> rfl
  | command c a =>
    cases a with
    | none => rfl
    | some a => exact acted_files ..
  | notice n =>
    change (notice n s).state.opts.systemFiles = _
    unfold notice
    dsimp only [List.foldl, Turn.work, Turn.files, Turn.side, Turn.edit, Turn.overlay, Turn.chrome, Turn.canvas]
    split <;> rfl
  | answer w a =>
    change (answer w a s).state.opts.systemFiles = _
    unfold answer
    split <;> rfl
  | _ => rfl
omit [Panels] in
/-- The same for a run. -/
theorem run_opts (n) (ms : List Gui.Msg) (s cmds) : (run n ms s cmds).1.opts.systemFiles = s.opts.systemFiles := by
  induction n generalizing ms s cmds with
  | zero => cases ms <;> rfl
  | succ n ih => cases ms with
    | nil => rfl
    | cons m rest => unfold run; exact (ih _ _ _).trans (handle_files' m s)

/-! ### All that follows -/

/-- What a part of a turn adds to the state `t` and the commands `cmds`: no answer and no log. -/
def Tail (t : State) (cmds : List Gui.Cmd) (p : State × List Gui.Cmd) : Prop :=
  (∀ c ∈ p.2, cmdOk c ∨ c ∈ cmds) ∧ KeepsS t p.1

/-- A run over `quiet` messages adds only `cmdOk` commands and keeps the log or closes the panel. -/
theorem run_tail {t cmds} (n) (ms : List Gui.Msg) (s more) (hs : Asking s) (h : Sends ms) (p : Tail t cmds (s, more)) :
    Tail t cmds (run n ms s more) := by
  induction n generalizing ms s more with
  | zero => cases ms with
    | nil => exact p
    | cons => exact ⟨p.1, p.2.trans (.inr rfl)⟩
  | succ n ih =>
    cases ms with
    | nil => exact p
    | cons m rest =>
      have g := g_handle m hs (h m List.mem_cons_self)
      unfold run
      refine ih _ _ _ (hs.keep (handle_files' m s)) (g.1.send.append fun x hx => h x (List.mem_cons_of_mem _ hx)) ⟨fun c hc => ?_, p.2.trans g.2⟩
      exact (List.mem_append.1 hc).elim (fun hc => .inl (g.1.cmds c (List.mem_reverse.1 hc))) (p.1 c)

omit [Panels] in
/-- Drawing the texts leaves the panel. -/
theorem drawStills_files (s : State) : s.drawStills.chrome.files = s.chrome.files := by
  unfold State.drawStills
  split
  · rfl
  · dsimp only
    split <;> rfl

/-- **The end of a turn** adds no answer and no log to what the first messages gave. -/
theorem update_tail (m) {s} (hs : Asking s) {n} (hn : n = mostSteps) :
    Tail (run n ((held m s).getD [m]) s []).1 (run n ((held m s).getD [m]) s []).2 (update m s) := by
  subst hn
  unfold update
  have a0 := hs.keep (run_opts mostSteps ((held m s).getD [m]) s [])
  generalize run mostSteps ((held m s).getD [m]) s [] = r at a0 ⊢
  obtain ⟨t, cmds⟩ := r
  have h0 : Tail t cmds (t, cmds) := ⟨fun _ h => .inr h, .refl t⟩
  dsimp only
  have h1 : Tail t cmds (if t.room == t.canvas.view then (t, cmds)
      else run mostSteps [.canvas (.resized t.room)] t cmds) := by
    split
    · exact h0
    · exact run_tail _ _ _ _ a0 (.cons rfl .nil) h0
  have a1 : Asking (if t.room == t.canvas.view then (t, cmds)
      else run mostSteps [.canvas (.resized t.room)] t cmds).1 := by
    split
    · exact a0
    · exact Asking.keep a0 (run_opts ..)
  generalize (if t.room == t.canvas.view then (t, cmds)
      else run mostSteps [.canvas (.resized t.room)] t cmds) = p at h1 a1 ⊢
  obtain ⟨t1, cmds1⟩ := p
  dsimp only
  have h2 : Tail t cmds (if !t1.opts.bars || t1.gen == s.gen && t1.canvas.page == s.canvas.page then (t1, cmds1)
      else run mostSteps [.chrome .turned, .side .turned] t1 cmds1) := by
    split
    · exact h1
    · exact run_tail _ _ _ _ a1 (.cons rfl (.cons rfl .nil)) h1
  have a2 : Asking (if !t1.opts.bars || t1.gen == s.gen && t1.canvas.page == s.canvas.page then (t1, cmds1)
      else run mostSteps [.chrome .turned, .side .turned] t1 cmds1).1 := by
    split
    · exact a1
    · exact Asking.keep a1 (run_opts ..)
  generalize (if !t1.opts.bars || t1.gen == s.gen && t1.canvas.page == s.canvas.page then (t1, cmds1)
      else run mostSteps [.chrome .turned, .side .turned] t1 cmds1) = p at h2 a2 ⊢
  obtain ⟨t2, cmds2⟩ := p
  dsimp only
  have h3 : Tail t cmds (if Overlay.lacks t2 then run mostSteps [.overlay .look] t2 cmds2 else (t2, cmds2)) := by
    split
    · exact run_tail _ _ _ _ a2 (.cons rfl .nil) h2
    · exact h2
  have a3 : Asking (if Overlay.lacks t2 then run mostSteps [.overlay .look] t2 cmds2 else (t2, cmds2)).1 := by
    split
    · exact Asking.keep a2 (run_opts ..)
    · exact a2
  generalize (if Overlay.lacks t2 then run mostSteps [.overlay .look] t2 cmds2 else (t2, cmds2)) = p at h3 a3 ⊢
  obtain ⟨t3, cmds3⟩ := p
  dsimp only
  have h4 : Tail t cmds (if (Overlay.spare t3).isEmpty then (t3, cmds3) else run mostSteps [.overlay .leave] t3 cmds3) := by
    split
    · exact h3
    · exact run_tail _ _ _ _ a3 (.cons rfl .nil) h3
  generalize (if (Overlay.spare t3).isEmpty then (t3, cmds3) else run mostSteps [.overlay .leave] t3 cmds3) = p at h4 ⊢
  obtain ⟨t4, cmds4⟩ := p
  refine ⟨fun c hc => h4.1 c (List.mem_reverse.1 hc), h4.2.trans (.inr ?_)⟩
  rw [drawStills_files]
  exact forget_files t4

/-- What a message may send on: what states no answer, or the log for the panel, which gives nothing further. -/
def Mild (m : Gui.Msg) : Prop := quiet m = true ∨ ∃ log, m = .chrome (.files log)

/-- A run over `Mild` messages adds only `cmdOk` commands. -/
theorem run_mild {cmds : List Gui.Cmd} (n) (ms : List Gui.Msg) (s more) (hs : Asking s) (h : ∀ m ∈ ms, Mild m) (p : ∀ c ∈ more, cmdOk c ∨ c ∈ cmds) :
    ∀ c ∈ (run n ms s more).2, cmdOk c ∨ c ∈ cmds := by
  induction n generalizing ms s more with
  | zero => cases ms <;> exact p
  | succ n ih =>
    cases ms with
    | nil => exact p
    | cons m rest =>
      have g : OkT (handle m s) := by
        rcases h m List.mem_cons_self with q | ⟨log, rfl⟩
        · exact (g_handle m hs q).1
        · exact ⟨.nil, .nil⟩
      unfold run
      refine ih _ _ _ (hs.keep (handle_files' m s)) (fun x hx => ?_) (fun c hc => ?_)
      · exact (List.mem_append.1 hx).elim (fun hx => .inl (g.send x hx)) fun hx => h x (List.mem_cons_of_mem _ hx)
      · exact (List.mem_append.1 hc).elim (fun hc => .inl (g.cmds c (List.mem_reverse.1 hc))) (p c)

/-- **An answer of the user comes from the message itself**, not from what follows from it. -/
theorem update_cmds (m) {s} (hs : Asking s) (sends : ∀ x ∈ (handle m s).send, Mild x) :
    ∀ c ∈ (update m s).2, cmdOk c ∨ held m s = none ∧ c ∈ (handle m s).cmds := by
  intro c hc
  rcases (update_tail m hs (n := 9999 + 1) rfl).1 c hc with ok | hc
  · exact .inl ok
  cases e : held m s with
  | some l =>
    rw [e] at hc
    exact ((run_tail (t := s) (cmds := []) _ _ _ _ hs (held_quiet e) ⟨fun _ h => .inr h, .refl s⟩).1 c hc).elim .inl
      fun h => (List.not_mem_nil h).elim
  | none =>
    rw [e, Option.getD_none, run] at hc
    refine (run_mild _ _ _ _ (hs.keep (handle_files' m s)) ?_ (fun _ h => .inr h) c hc).imp id fun h => ⟨rfl, ?_⟩
    · simpa using sends
    · simpa using h

/-- The log that the panel shows after a message, if what it sends on brings none. -/
theorem update_files (m) {s} (hs : Asking s) (sends : Sends (handle m s).send) (k : KeepsS s (handle m s).state) :
    KeepsS s (update m s).1 := by
  refine .trans ?_ (update_tail m hs (n := 9999 + 1) rfl).2
  cases e : held m s with
  | some l => exact (run_tail (t := s) (cmds := []) _ _ _ _ hs (held_quiet e) ⟨fun _ h => .inr h, .refl s⟩).2
  | none =>
    rw [Option.getD_none, run]
    exact (run_tail (t := s) (cmds := _) _ _ _ _ (hs.keep (handle_files' m s)) (by simpa using sends) ⟨fun _ h => .inr h, k⟩).2

omit [Panels] in
/-- **Whether the system has the panels for files stays**, whatever message comes. -/
theorem update_opts (m s) : (update m s).1.opts.systemFiles = s.opts.systemFiles := by
  have draw (s : State) : s.drawStills.opts = s.opts := by
    unfold State.drawStills
    split
    · rfl
    · dsimp only
      split <;> rfl
  unfold update
  have a0 := run_opts mostSteps ((held m s).getD [m]) s []
  generalize run mostSteps ((held m s).getD [m]) s [] = r at a0 ⊢
  obtain ⟨t, cmds⟩ := r
  dsimp only at a0 ⊢
  rw [draw]
  refine Eq.trans ?_ a0
  have step {c : Prop} [Decidable c] {t t' : State} {cs cs' : List Gui.Cmd} {ms : List Gui.Msg}
      (h : t'.opts.systemFiles = t.opts.systemFiles) :
      (if c then (t', cs) else run mostSteps ms t' cs').1.opts.systemFiles = t.opts.systemFiles := by
    split
    · exact h
    · exact (run_opts ..).trans h
  have step' {c : Prop} [Decidable c] {t t' : State} {cs cs' : List Gui.Cmd} {ms : List Gui.Msg}
      (h : t'.opts.systemFiles = t.opts.systemFiles) :
      (if c then run mostSteps ms t' cs' else (t', cs)).1.opts.systemFiles = t.opts.systemFiles := by
    split
    · exact (run_opts ..).trans h
    · exact h
  exact step (step' (step (step rfl)))

end LeanPdf.Shell.Gui.Proof
