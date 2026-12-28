import LeanPdfGtkProof.PolicyFiles

/-!
# A whole turn of the viewer names only permissions that it holds (task 30.20)

Phase 30, Decision D30 (4); `SRC/DOC/gtk-shell-design.md` §9. From the steps of the areas (`PolicyAreas.lean`,
`PolicyFiles.lean`) to `Gui.update`, as `Turns/Whole.lean` does for the user's answers.
-/

namespace LeanPdf.Shell.Gui.Proof.Policy

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui

variable {K : Grant → Prop}

/-- With more grants a message stays `Honest`. -/
theorem Honest.mono {L : Grant → Prop} (h : ∀ g, K g → L g) {m : Gui.Msg} (k : Honest K m) : Honest L m := by
  unfold Honest at k
  split at k
  · exact ThenOk.mono h k
  · exact h _ k
  · exact h _ k
  · exact ⟨h _ k.1, k.2⟩
  · exact ⟨h _ k.1, k.2⟩
  · exact h _ k
  · exact h _ k
  · exact k.elim
  · unfold Honest
    split <;> first | trivial | simp_all
/-- With more grants an operation stays allowed. -/
theorem MayFx.mono {L : Grant → Prop} (h : ∀ g, K g → L g) {f : Fx} (k : MayFx K f) : MayFx L f := by
  unfold MayFx at k
  split at k
  · exact h _ k
  · exact h _ k
  · exact ⟨h _ k.1, k.2⟩
  · exact fun p hp => (k p hp).imp fun g hg => ⟨h g hg.1, hg.2⟩
  · exact fun d hd => (k d hd).imp fun g hg => ⟨h g hg.1, hg.2⟩
  · exact h _ k
  · unfold MayFx
    split <;> first | trivial | simp_all
/-- So does a command. -/
theorem May.mono {L : Grant → Prop} (h : ∀ g, K g → L g) {c : Gui.Cmd} (k : May K c) : May L c := by
  cases c <;> first
    | exact MayFx.mono h k
    | exact Honest.mono h k
    | exact fun t => Honest.mono h (k t)
    | trivial

/-- A turn keeps the invariant, and what it issues and sends names only grants of `K`. -/
structure FineT (K : Grant → Prop) (t : Turn) : Prop where
  /-- The files' part. -/
  part : Held K t.state.files
  /-- The commands. -/
  cmds : ∀ c ∈ t.cmds, May K c
  /-- The messages. -/
  send : ∀ m ∈ t.send, Honest K m

/-- The same for one that may not be taken. -/
def FineO (K : Grant → Prop) (t : Option Turn) : Prop := ∀ u, t = some u → FineT K u

/-- `quiet` messages name nothing. -/
theorem honest_all {l} (h : Sends l) : ∀ m ∈ l, Honest K m := fun m hm => honest_quiet (h m hm)

/-- A step of an area other than the files. -/
theorem t_ok {π : Type} {r : Step π} (h : Ok r) {s : State} (k : Held K s.files) : FineT K ⟨s, r.cmds, r.send⟩ :=
  ⟨k, fun c hc => may_ok (h.cmds c hc), honest_all h.send⟩
/-- A step of the files area. -/
theorem t_files {s : State} {r} (h : Fine K r) : FineT K (.files s r) := ⟨h.part, h.cmds, h.send⟩
/-- A turn that only sends messages. -/
theorem t_send {s : State} {l} (k : Held K s.files) (h : ∀ m ∈ l, Honest K m) : FineT K { state := s, send := l } :=
  ⟨k, all_nil, h⟩
/-- No turn is taken. -/
theorem t_none : FineO K none := fun _ h => (Option.some_ne_none _ h.symm).elim
/-- A step that may not be taken, as a turn. -/
theorem t_map {π : Type} {r : Option (Step π)} {f : Step π → Turn} (h : ∀ t, r = some t → FineT K (f t)) :
    FineO K (r.map f) := by
  cases r with
  | none => exact t_none
  | some r => exact fun _ e => Option.some.inj e ▸ h r rfl

/-- The answer of the worker, given to all areas. -/
theorem t_answer (w a) {s : State} (k : Held K s.files) : FineT K (answer w a s) := by
  unfold answer
  split <;> first
    | exact t_files (p_answer _ _ k)
    | exact t_ok (c_answer ..) k
    | exact t_ok (s_answer ..) k
    | exact t_ok (o_answer ..) k
    | exact t_ok (h_answer ..) k
    | exact t_ok (e_answer ..) k

/-- Several steps in turn. -/
theorem t_steps (steps : List (State → Turn)) (h : ∀ f ∈ steps, ∀ t : State, Held K t.files → FineT K (f t)) (t : Turn)
    (g : FineT K t) :
    FineT K (steps.foldl (init := t) fun t step =>
      let u := step t.state
      { state := u.state, cmds := t.cmds ++ u.cmds, send := t.send ++ u.send }) := by
  induction steps generalizing t with
  | nil => exact g
  | cons f fs ih =>
    refine ih (fun f hf => h f (List.mem_cons_of_mem _ hf)) _ ?_
    have u := h f List.mem_cons_self t.state g.part
    exact ⟨u.part, all_append g.cmds u.cmds, all_append g.send u.send⟩

/-- A notice, given to all areas. -/
theorem t_notice (n) {s : State} (k : Held K s.files) : FineT K (notice n s) := by
  unfold notice
  dsimp only
  refine t_steps _ ?_ _ ⟨?_, all_nil, all_nil⟩
  · simp only [List.mem_cons, List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq]
    exact ⟨fun t k => t_ok (s := { t with work := (Work.notice n t).part }) (w_notice n t) k, fun _ k => t_files (p_notice _ k),
      fun t k => t_ok (s := { t with side := (Side.notice n t).part }) (s_notice n t) k,
      fun t k => t_ok (s := { t with edit := (Edit.notice n t).part }) (e_notice n t) k,
      fun t k => t_ok (s := { t with overlay := (Overlay.notice n t).part }) (o_notice n t) k,
      fun t k => t_ok (s := { t with chrome := (Chrome.notice n t).part }) (h_notice n t) k,
      fun t k => t_ok (s := { t with canvas := (Canvas.notice n t).part }) (c_notice n t) k⟩
  · split <;> exact k

/-- The first of several turns that is taken. -/
theorem t_first {s : State} (k : Held K s.files) (fs : List (Unit → Option Turn)) (h : ∀ f ∈ fs, FineO K (f ())) :
    FineT K ((fs.findSome? (· ())).getD { state := s }) := by
  cases e : fs.findSome? (· ()) with
  | none => exact t_send k all_nil
  | some t =>
    obtain ⟨f, hf, ht⟩ := List.exists_of_findSome?_eq_some e
    exact h f hf t ht

/-- A key. -/
theorem t_key (k a) {s : State} (h : Held K s.files) : FineT K (key k a s) := by
  unfold key
  dsimp only
  split
  · refine t_first h _ ?_
    simp only [List.mem_cons, List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq]
    refine ⟨t_map fun r e => t_files (p_key _ _ h r e), t_map fun r e => t_ok (h_first _ _ _ r e) h, ?_, ?_,
      t_map fun r e => t_ok (s_key _ _ _ r e) h, t_map fun r e => t_ok (c_key _ _ _ r e) h,
      t_map fun r e => t_ok (h_key _ _ _ r e) h, ?_⟩
    · split
      · exact t_map fun r e => t_ok (e_key _ _ _ r e) h
      · exact t_none
    · split
      · exact t_map fun r e => t_ok (o_key _ _ _ r e) h
      · exact t_none
    · split
      · exact fun _ e => Option.some.inj e ▸ t_send h (all_one trivial)
      · exact t_none
  · exact t_send h all_nil

/-- What a gesture becomes while a save runs. -/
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
/-- What closes a dialog is `quiet`. -/
theorem dismiss_quiet (t) : quiet (dismiss t) = true := by cases t <;> rfl
/-- What a command of the menu becomes is `quiet`. -/
theorem route_quiet (a c) : quiet (route a c) = true := by cases c <;> rfl
/-- The first messages of a turn name only grants of `K` if the message itself does. -/
theorem held_getD {m s l} (h : ∀ m ∈ l, Honest K m) : ∀ x ∈ (held m s).getD l, Honest K x := by
  cases e : held m s with
  | none => exact h
  | some l => exact honest_all (held_quiet e)

/-- That the user did something is noted. -/
theorem t_acted {t : Turn} (a d) (g : FineT K t) : FineT K (t.acted a d) := by
  unfold Turn.acted
  split
  · exact g
  · refine ⟨g.part, all_append g.cmds (all_one trivial), all_append ?_ g.send⟩
    split
    · exact all_one trivial
    · exact all_nil

/-- What an answer to an effect becomes names what the answer does. -/
theorem honest_replied {r} (h : Honest K (.reply r)) : Honest K (replied r) := by
  cases r with
  | file r => cases r <;> exact h
  | chooser r => cases r <;> exact h
  | _ => trivial

/-- **One message**, unless it is about dropped files. -/
theorem t_handle (m) {s : State} (k : Held K s.files) (h : Honest K m) : FineT K (handle m s) := by
  cases m with
  | canvas m => exact t_ok (c_update ..) k
  | overlay m => exact t_ok (o_update ..) k
  | edit m => exact t_ok (e_update ..) k
  | chrome m => exact t_ok (h_update ..) k
  | side m => exact t_ok (s_update ..) k
  | files m => exact t_files (p_update _ k h)
  | work m => exact t_ok (w_update ..) k
  | gesture e a =>
    have tells (p : Pointer) (q : Bool) : ∀ m ∈ (if q = true then [] else [if s.overlay.asked.isSome = true then
        Gui.Msg.pointer p (some a) else .chrome (.press p (some a))]), Honest K m := by
      split
      · exact all_nil
      · split <;> exact all_one trivial
    unfold handle
    dsimp only
    split
    · exact t_acted _ _ (t_key _ _ k)
    · refine t_acted _ _ ?_
      split
      · exact ⟨k, all_one trivial, tells _ _⟩
      · exact t_send k (all_append (tells _ _) (all_one trivial))
      · exact t_send k (tells _ _)
    · exact t_send k all_nil
  | held e =>
    unfold handle
    dsimp only
    split
    · exact t_key _ _ k
    · exact t_send k all_nil
  | key e a => exact t_key _ _ k
  | pointer p a =>
    unfold handle
    dsimp only
    split
    · exact t_send k (honest_all (held_quiet ‹_›))
    · cases hp : Edit.pointer p a s with
      | some r => exact t_ok (e_pointer _ _ _ r hp) k
      | none =>
        cases hq : Overlay.pointer p a s with
        | some r => exact t_ok (o_pointer _ _ _ r hq) k
        | none => exact t_send k all_nil
  | dragged p => exact t_send k (all_one trivial)
  | pauseOver n =>
    refine t_send ?_ all_nil
    split <;> exact k
  | window e =>
    cases e with
    | resized => exact t_send (s := { s with size := _, window := _ }) k all_nil
    | closeRequested => exact t_send k (all_one trivial)
    | _ => exact t_send k all_nil
  | scaled scale =>
    unfold handle
    dsimp only
    split
    · exact t_send k all_nil
    · exact ⟨k, all_nil, all_cons trivial (all_one trivial)⟩
  | command c a =>
    unfold handle
    dsimp only
    have acted {t : Turn} (g : FineT K t) : FineT K ((a.map (t.acted · false)).getD t) := by
      cases a with
      | none => exact g
      | some a => exact t_acted _ _ g
    refine acted (t_send k (held_getD ?_))
    split
    · refine all_append ?_ (all_one (honest_quiet (route_quiet ..)))
      split
      · exact all_one trivial
      · exact all_nil
    · exact all_nil
  | pressed p => exact t_send k (honest_all (.map dismiss_quiet))
  | opening t => exact t_send k (honest_all (.map dismiss_quiet))
  | escape =>
    unfold handle
    dsimp only
    refine t_send k (held_getD (all_append ?_ (all_one trivial)))
    split
    · exact all_one trivial
    · exact honest_all (.map dismiss_quiet)
  | notice n => unfold handle; exact t_notice n k
  | actionOver n =>
    refine t_send ?_ all_nil
    split <;> exact k
  | answer w a => unfold handle; exact t_answer w a k
  | reply r => exact t_send k (all_one (honest_replied h))

/-! ### All that follows -/

/-- What a run gives: the invariant, and commands that name only grants of `K`. -/
def FineP (K : Grant → Prop) (p : State × List Gui.Cmd) : Prop := Held K p.1.files ∧ ∀ c ∈ p.2, May K c

/-- A run over several messages. -/
theorem t_run (n) (ms : List Gui.Msg) {s : State} {cmds} (h : ∀ m ∈ ms, Honest K m) (p : FineP K (s, cmds)) :
    FineP K (run n ms s cmds) := by
  induction n generalizing ms s cmds with
  | zero => cases ms <;> exact p
  | succ n ih =>
    cases ms with
    | nil => exact p
    | cons m rest =>
      have g := t_handle m p.1 (h m List.mem_cons_self)
      unfold run
      refine ih _ (all_append g.send fun x hx => h x (List.mem_cons_of_mem _ hx)) ⟨g.part, all_append ?_ p.2⟩
      exact fun c hc => g.cmds c (List.mem_reverse.1 hc)

/-- A run only adds to the commands so far. -/
theorem run_adds (n) (ms : List Gui.Msg) (s cmds) : ∃ more, (run n ms s cmds).2 = more ++ cmds := by
  induction n generalizing ms s cmds with
  | zero => cases ms <;> exact ⟨[], rfl⟩
  | succ n ih =>
    cases ms with
    | nil => exact ⟨[], rfl⟩
    | cons m rest =>
      unfold run
      obtain ⟨more, h⟩ := ih ((handle m s).send ++ rest) (handle m s).state ((handle m s).cmds.reverse ++ cmds)
      exact ⟨more ++ (handle m s).cmds.reverse, by rw [h, List.append_assoc]⟩

/-- Drawing the texts leaves the files. -/
theorem drawStills_part (s : State) : s.drawStills.files = s.files := by
  unfold State.drawStills
  split
  · rfl
  · dsimp only
    split <;> rfl

/-- What holds of the first run of `update` holds at its end, if every further run of `quiet` messages keeps it. -/
theorem update_from (m s) {Q : State × List Gui.Cmd → Prop} {n} (hn : n = mostSteps)
    (first : Q (run n ((held m s).getD [m]) s []))
    (more : ∀ ms, Sends ms → ∀ p, Q p → Q (run mostSteps ms p.1 p.2))
    (last : ∀ t c, Q (t, c) → Q (({ t with chrome := Chrome.forget t } : State).drawStills, c)) :
    Q ((update m s).1, (update m s).2.reverse) := by
  subst hn
  unfold update
  generalize run mostSteps ((held m s).getD [m]) s [] = p at first ⊢
  obtain ⟨t, cmds⟩ := p
  dsimp only
  have h1 : Q (if t.room == t.canvas.view then (t, cmds) else run mostSteps [.canvas (.resized t.room)] t cmds) := by
    split
    · exact first
    · exact more _ (.cons rfl .nil) (t, cmds) first
  generalize (if t.room == t.canvas.view then (t, cmds)
      else run mostSteps [.canvas (.resized t.room)] t cmds) = p at h1 ⊢
  obtain ⟨t1, cmds1⟩ := p
  dsimp only
  have h2 : Q (if !t1.opts.bars || t1.gen == s.gen && t1.canvas.page == s.canvas.page then (t1, cmds1)
      else run mostSteps [.chrome .turned, .side .turned] t1 cmds1) := by
    split
    · exact h1
    · exact more _ (.cons rfl (.cons rfl .nil)) (t1, cmds1) h1
  generalize (if !t1.opts.bars || t1.gen == s.gen && t1.canvas.page == s.canvas.page then (t1, cmds1)
      else run mostSteps [.chrome .turned, .side .turned] t1 cmds1) = p at h2 ⊢
  obtain ⟨t2, cmds2⟩ := p
  dsimp only
  have h3 : Q (if Overlay.lacks t2 then run mostSteps [.overlay .look] t2 cmds2 else (t2, cmds2)) := by
    split
    · exact more _ (.cons rfl .nil) (t2, cmds2) h2
    · exact h2
  generalize (if Overlay.lacks t2 then run mostSteps [.overlay .look] t2 cmds2 else (t2, cmds2)) = p at h3 ⊢
  obtain ⟨t3, cmds3⟩ := p
  dsimp only
  have h4 : Q (if (Overlay.spare t3).isEmpty then (t3, cmds3) else run mostSteps [.overlay .leave] t3 cmds3) := by
    split
    · exact h3
    · exact more _ (.cons rfl .nil) (t3, cmds3) h3
  generalize (if (Overlay.spare t3).isEmpty then (t3, cmds3) else run mostSteps [.overlay .leave] t3 cmds3) = p at h4 ⊢
  obtain ⟨t4, cmds4⟩ := p
  dsimp only
  rw [List.reverse_reverse]
  exact last _ _ h4

/-- From the first run to the whole turn. -/
theorem t_from (m s) {n} (hn : n = mostSteps) (first : FineP K (run n ((held m s).getD [m]) s [])) : FineP K (update m s) := by
  have h := update_from (Q := FineP K) m s hn first (fun ms q p h => t_run _ ms (honest_all q) h)
    fun t c h => ⟨by rw [drawStills_part]; exact h.1, h.2⟩
  exact ⟨h.1, fun c hc => h.2 c (List.mem_reverse.2 hc)⟩

/-- **A whole turn**, unless it is about dropped files. -/
theorem t_update (m) {s : State} (k : Held K s.files) (h : Honest K m) : FineP K (update m s) :=
  t_from m s rfl (t_run _ _ (held_getD (all_one h)) ⟨k, all_nil⟩)

/-! ### Dropped files -/

/-- The command states that a file was dropped. -/
def StatesDrop (c : Gui.Cmd) : Prop := ∃ p, c = .app (.chooser (.answer (.dropped p)))

/-- A drop: either nothing in it needs a grant, or its commands begin with the answers for all files that are needed. -/
theorem t_drop {s : State} (paths) (k : Held K s.files) (hs : s.opts.systemFiles = false) :
    FineP K (update (.files (.dropped paths)) s) ∨
      ∃ ask : List String, (∃ rest, (update (.files (.dropped paths)) s).2 =
        ask.map (fun p => .app (.chooser (.answer (.dropped p)))) ++ rest) ∧
        ∀ L : Grant → Prop, (∀ g, K g → L g) → (∀ p ∈ ask, L ⟨p, .drop⟩) → FineP L (update (.files (.dropped paths)) s) := by
  cases e : held (.files (.dropped paths)) s with
  | some l =>
    refine .inl (t_from _ s rfl ?_)
    rw [e]
    exact t_run _ _ (honest_all (held_quiet e)) ⟨k, all_nil⟩
  | none =>
    by_cases d : (∃ t, Files.step (.dropped paths) s = .say s.files t)
    · obtain ⟨t, d⟩ := d
      refine .inl (t_from _ s (n := 9999 + 1) rfl ?_)
      rw [e, Option.getD_none, run]
      have g : FineT K (handle (.files (.dropped paths)) s) :=
        t_files (r := Files.update (.dropped paths) s) (p_watched (d ▸ fine_say k t))
      exact t_run _ _ (all_append g.send all_nil) ⟨g.part, all_append (fun c hc => g.cmds c (List.mem_reverse.1 hc)) all_nil⟩
    · refine .inr ⟨dropped' s.opts.windows paths, ?_, fun L hL hp => t_from _ s (n := 9999 + 1) rfl ?_⟩
      · obtain ⟨tail, ht⟩ : ∃ tail, (handle (.files (.dropped paths)) s).cmds =
            (dropped' s.opts.windows paths).map (fun p => .app (.chooser (.answer (.dropped p)))) ++ tail := by
          have w (r : Step Files.Part) : ∃ x, (Files.watched r).cmds = r.cmds ++ x := by
            unfold Files.watched
            split <;> first | exact ⟨_, rfl⟩ | exact ⟨[], (List.append_nil _).symm⟩
          obtain ⟨x, hx⟩ := w (Files.step (.dropped paths) s)
          change ∃ tail, (Files.watched (Files.step (.dropped paths) s)).cmds = _
          rw [hx]
          change ¬ ∃ t, Files.drop s.files paths s.opts.systemFiles s.opts.windows = _ at d
          change ∃ tail, (Files.drop s.files paths s.opts.systemFiles s.opts.windows).cmds ++ x = _
          rw [hs] at d ⊢
          unfold Files.drop at d ⊢
          unfold dropped'
          split
          · rename_i c; exact (d ⟨_, by rw [ite_eq_left c]⟩).elim
          · rename_i c
            rw [ite_eq_right c] at d
            split
            · rename_i c; exact (d ⟨_, by rw [c]⟩).elim
            · rename_i c
              rw [c]
              exact ⟨_, List.append_assoc ..⟩
        have h := update_from (Q := fun p => ∃ more, p.2 = more ++ (handle (.files (.dropped paths)) s).cmds.reverse)
          (.files (.dropped paths)) s (n := 9999 + 1) rfl
          (by
            rw [e, Option.getD_none, run]
            obtain ⟨more, h⟩ := run_adds 9999 ((handle (.files (.dropped paths)) s).send ++ [])
              (handle (.files (.dropped paths)) s).state ((handle (.files (.dropped paths)) s).cmds.reverse ++ [])
            exact ⟨more, by rw [h, List.append_nil]⟩)
          (fun ms _ p ⟨x, hx⟩ => by
            obtain ⟨more, h⟩ := run_adds mostSteps ms p.1 p.2
            exact ⟨more ++ x, by rw [h, hx, List.append_assoc]⟩)
          fun _ _ h => h
        obtain ⟨more, h⟩ := h
        have h := congrArg List.reverse h
        dsimp only at h
        rw [List.reverse_reverse, List.reverse_append, List.reverse_reverse, ht, List.append_assoc] at h
        exact ⟨_, h⟩
      · rw [e, Option.getD_none, run]
        have g : FineT L (handle (.files (.dropped paths)) s) :=
          t_files (r := Files.update (.dropped paths) s) (p_watched (p_drop (k.mono hL) _ _ _ hp))
        exact t_run _ _ (all_append g.send all_nil) ⟨g.part, all_append (fun c hc => g.cmds c (List.mem_reverse.1 hc)) all_nil⟩

/-- A drop whose files the system has named to the monitor. -/
theorem t_named {s : State} (paths) (k : Held K s.files) (h : ∀ p ∈ dropped' s.opts.windows paths, K ⟨p, .drop⟩) :
    FineP K (update (.files (.dropped paths)) s) := by
  refine t_from _ s (n := 9999 + 1) rfl ?_
  cases e : held (.files (.dropped paths)) s with
  | some l => exact t_run _ _ (honest_all (held_quiet e)) ⟨k, all_nil⟩
  | none =>
    rw [Option.getD_none, run]
    have g : FineT K (handle (.files (.dropped paths)) s) :=
      t_files (r := Files.update (.dropped paths) s) (p_watched (p_drop k _ _ _ h))
    exact t_run _ _ (all_append g.send all_nil) ⟨g.part, all_append (fun c hc => g.cmds c (List.mem_reverse.1 hc)) all_nil⟩

/-- The files that are looked at are among those that were dropped. -/
theorem dropped_mem {w paths p} (h : p ∈ dropped' w paths) : p ∈ paths := by
  unfold dropped' at h
  split at h
  · exact (List.not_mem_nil h).elim
  · rename_i first rest e
    have m : p ∈ first :: rest := by
      rcases List.mem_cons.1 (List.mem_eraseDups.1 h) with rfl | h
      · exact List.mem_cons_self
      · unfold Files.candidates at h
        exact (List.mem_filter.1 (List.mem_of_mem_take h)).1
    exact (List.mem_filter.1 (e ▸ m)).1

/-! ### The start -/

/-- Without anything of a file. -/
theorem held_empty {f : Files.Part} (a : f.grant = none) (b : f.opening = none) (c : f.own = []) (d : f.job = none)
    (e : f.question = none) (h : f.handed = []) : Held K f :=
  ⟨a ▸ none_all, b ▸ none_all, c ▸ all_nil, d ▸ none_all, e ▸ none_all, h ▸ all_nil⟩

/-- **The start of the program.** -/
theorem t_begin (opts) (first : Files.First) (h : ∀ o, first = .file o → K o.grant ∧ ∀ n, o.after.next = some n → ThenOk K n) :
    FineP K (begin opts first) := by
  unfold begin
  cases first with
  | file o =>
    refine ⟨?_, fun c hc => may_ok ((w_watch _ (r := ⟨_, Work.await _ _ ++ Work.await _ _, []⟩) ⟨.append (await_ok _ _) (await_ok _ _), .nil⟩).cmds c hc)⟩
    dsimp only
    rw [drawStills_part]
    exact ⟨none_all, fun _ e => Option.some.inj e ▸ h o rfl, all_nil, none_all, none_all, all_nil⟩
  | failed why =>
    refine ⟨?_, all_nil⟩
    dsimp only
    rw [drawStills_part]
    exact held_empty rfl rfl rfl rfl rfl rfl
  | none =>
    dsimp only
    split
    · refine ⟨?_, all_nil⟩
      dsimp only
      rw [drawStills_part]
      exact held_empty rfl rfl rfl rfl rfl rfl
    · exact t_update _ (held_empty rfl rfl rfl rfl rfl rfl) trivial

end LeanPdf.Shell.Gui.Proof.Policy
