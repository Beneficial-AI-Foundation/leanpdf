import LeanPdfGtkProof.Turns.Whole

/-!
# Where an answer of the user comes from (task 30.19)

`SRC/DOC/gtk-shell-design.md` §9. The steps that state an answer: a choice in the chooser, the yes to a question, a drop,
the yes to a link.
-/

namespace LeanPdf.Shell.Gui.Proof

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui Files

variable [Panels]

/-- The step's commands state no answer, or are described by `P`; what it sends states none. -/
structure OkP {π : Type} (P : Gui.Cmd → Prop) (r : Step π) : Prop where
  /-- Its commands. -/
  cmds : ∀ c ∈ r.cmds, cmdOk c ∨ P c
  /-- Its messages. -/
  send : Sends r.send

/-- A step that states no answer satisfies every description of answers. -/
theorem Ok.any {π : Type} {P : Gui.Cmd → Prop} {r : Step π} (h : Ok r) : OkP P r :=
  ⟨fun _ hc => .inl (h.cmds _ hc), h.send⟩
/-- A weaker description of the answers. -/
theorem OkP.imp {π : Type} {P Q : Gui.Cmd → Prop} {r : Step π} (h : OkP P r) (f : ∀ c, P c → Q c) : OkP Q r :=
  ⟨fun c hc => (h.cmds c hc).imp id (f c), h.send⟩
/-- The clock that may be added states no answer. -/
theorem p_watched {P} {r : Step Part} (h : OkP P r) : OkP P (watched r) := by
  unfold watched
  split
  · refine ⟨fun c hc => ?_, h.send⟩
    rcases List.mem_append.1 hc with hc | hc
    · exact h.cmds c hc
    · exact .inl (List.mem_singleton.1 hc ▸ rfl)
  · exact h
/-- `grant` states the one answer it gets. -/
theorem p_grant {P : Gui.Cmd → Prop} (f j a) (h : P (.app (.chooser (.answer a)))) : OkP P (grant f j a) :=
  ⟨fun _ hc => .inr (List.mem_singleton.1 hc ▸ h), .nil⟩

/-- The act takes the file `path`: the name is taken, by the button or Return, or with the second click on its row. -/
def Takes (s : State) (c : Files.Chooser) (a : ChooserAct) (path : String) : Prop :=
  c.taken = .file path ∧ (a = .confirm ∨ ∃ row name, a = .pick row ∧ c.row = some row ∧
    c.rows[row]? = some (name, false) ∧ 2 ≤ s.clicks.count)

/-- What the chooser answers for a file. -/
def answerFor (c : Files.Chooser) (path : String) : WindowAnswer := if c.save then .saved path else .opened path

/-- **The chooser answers only with the file that is taken.** -/
theorem p_chooser (s j c a) : OkP (fun cmd => ∃ path, Takes s c a path ∧
    cmd = .app (.chooser (.answer (answerFor c path)))) (chooserStep s j c a) := by
  unfold chooserStep
  dsimp only
  split
  · exact (ok_same _).any
  · cases a with
    | confirm =>
      dsimp only
      split
      · exact Ok.any (by step_ok)
      · exact Ok.any (by step_ok)
      · rename_i path ht
        exact p_grant _ _ _ ⟨path, ⟨ht, .inl rfl⟩, rfl⟩
    | pick row =>
      dsimp only
      split
      · exact (ok_same _).any
      · rename_i name folder hr
        split
        · exact Ok.any (by step_ok)
        · split
          · rename_i hf hc
            simp only [Bool.not_eq_true] at hf
            simp only [Bool.and_eq_true, decide_eq_true_eq, beq_iff_eq] at hc
            split
            · exact Ok.any (by step_ok)
            · exact Ok.any (by step_ok)
            · rename_i path ht
              exact p_grant _ _ _ ⟨path, ⟨ht, .inr ⟨row, name, rfl, hc.2, hf ▸ hr, hc.1⟩⟩, rfl⟩
          · exact Ok.any (by step_ok)
    | _ => exact Ok.any (by step_ok [f_cancelled])

/-- The question is about writing over the file of `g`. -/
def Asks (f : Part) (g : Grant) : Prop :=
  (∃ next, f.question = some (.unsaved next) ∧ f.grant = some g ∧ f.owned g = none) ∨
  (∃ b, f.question = some (.overwrite g b)) ∨ f.question = some (.replace g)

/-- **A question answers only with yes, for the file it is about.** -/
theorem p_answered {s} (hs : Asking s) (c) : OkP (fun cmd => ∃ g, c = .yes ∧ Asks s.files g ∧
    cmd = .app (.chooser (.answer (.overwrite g)))) (answered s c) := by
  unfold answered
  dsimp only
  split
  · rename_i j q hj hq
    split
    · split
      · exact (ok_same _).any
      · rename_i g hg
        split
        · exact (f_prepare ..).any
        · rename_i ho
          exact p_grant _ _ _ ⟨g, rfl, .inl ⟨_, hq, hg, ho⟩, rfl⟩
    · exact (f_go hs ..).any
    · exact (ok_say ..).any
    · exact p_grant _ _ _ ⟨_, rfl, .inr (.inl ⟨_, hq⟩), rfl⟩
    · exact (f_choose hs ..).any
    · exact (f_fail ..).any
    · exact p_grant _ _ _ ⟨_, rfl, .inr (.inr hq), rfl⟩
    · exact (f_choose hs ..).any
    · exact (f_choose hs ..).any
    · exact (f_fail ..).any
  · exact (ok_same _).any

/-- A drop answers only with paths that were dropped. -/
theorem p_drop (f paths g w) : OkP (fun cmd => g = false ∧ ∃ p ∈ paths, cmd = .app (.chooser (.answer (.dropped p))))
    (drop f paths g w) := by
  unfold drop
  split
  · exact (ok_say ..).any
  · split
    · exact (ok_say ..).any
    · rename_i first rest hf
      have sub (p) (hp : p ∈ first :: rest) : p ∈ paths := by
        rw [← hf] at hp; exact (List.mem_filter.1 hp).1
      refine ⟨fun c hc => ?_, .nil⟩
      rcases List.mem_append.1 hc with hc | hc
      · obtain ⟨p, hp, rfl⟩ := List.mem_map.1 hc
        cases g with
        | true => exact (List.not_mem_nil hp).elim
        | false =>
        refine .inr ⟨rfl, p, sub p ?_, rfl⟩
        rcases List.mem_cons.1 (List.mem_eraseDups.1 hp) with rfl | hp
        · exact List.mem_cons_self
        · exact (List.mem_filter.1 (List.mem_of_mem_take hp)).1
      · exact .inl (List.mem_singleton.1 hc ▸ rfl)

/-- The yes to a link answers only with the address that was asked about. -/
theorem p_link (o yes) : OkP (fun cmd => ∃ u, yes = true ∧ o.asked = some u ∧ Links.openable u = true ∧
    cmd = .app (.link (.openUri u))) (Overlay.answered o yes) := by
  unfold Overlay.answered
  split
  · exact (ok_same _).any
  · rename_i u hu
    dsimp only
    split
    · exact (ok_say ..).any
    · rename_i hy
      split
      · rename_i ho
        refine ⟨fun c hc => ?_, .nil⟩
        rcases List.mem_cons.1 hc with rfl | hc
        · exact .inr ⟨u, by simpa using hy, hu, ho, rfl⟩
        · refine .inl ?_
          split at hc
          · exact List.mem_singleton.1 hc ▸ rfl
          · exact (List.not_mem_nil hc).elim
      · exact (ok_say ..).any

/-! ### Keys -/

/-- What a key of a question or of the chooser answers. -/
def KeyAnswers (k : LeanGtk.KeyEvent) (s : State) (cmd : Gui.Cmd) : Prop :=
  k.repeat = false ∧
  ((k.logical = .enter ∧ ∃ c path, s.files.question = none ∧ s.files.chooser = some c ∧
      Takes s c (chooserStop s.files c).2 path ∧ cmd = .app (.chooser (.answer (answerFor c path)))) ∨
   ((k.logical = .enter ∨ k.logical = .space) ∧ ∃ q g, s.files.question = some q ∧
      s.files.pressed (questionWords s q).2.2 = .yes ∧ Asks s.files g ∧
      cmd = .app (.chooser (.answer (.overwrite g)))))

/-- A question that is answered with something else than yes states no answer. -/
theorem p_no {s} (hs : Asking s) (c) (h : c ≠ .yes) (P) : OkP P (answered s c) := (p_answered hs c).imp fun _ ⟨_, e, _⟩ => (h e).elim
/-- An act of the chooser that takes no file states no answer. -/
theorem p_act (s j c a) (h : ∀ p, ¬ Takes s c a p) (P) : OkP P (chooserStep s j c a) :=
  (p_chooser s j c a).imp fun _ ⟨p, t, _⟩ => (h p t).elim

omit [Panels] in
/-- The act is no confirmation. -/
theorem no_take {s c a p} (h : a ≠ .confirm) (k : ∀ r, a ≠ .pick r) : ¬ Takes s c a p := by
  rintro ⟨-, e | ⟨r, -, e, -⟩⟩
  · exact h e
  · exact k r e

/-- A key while a question is open. -/
theorem p_questionKey {s} (hs : Asking s) (q k) (hq : s.files.question = some q) : OkP (KeyAnswers k s) (questionKey s q k) := by
  have press (hk : k.logical = .enter ∨ k.logical = .space) : OkP (KeyAnswers k s)
      (if k.repeat then .same s.files else answered s (s.files.pressed (questionWords s q).2.2)) := by
    split
    · exact (ok_same _).any
    · rename_i hr
      exact (p_answered hs _).imp fun _ ⟨g, hy, ha, hc⟩ => ⟨by simpa using hr, .inr ⟨hk, q, g, hq, hy, ha, hc⟩⟩
  unfold questionKey
  dsimp only
  split
  · refine p_no hs _ ?_ _; exact nofun
  · exact press (.inl ‹_›)
  · exact press (.inr ‹_›)
  all_goals exact Ok.any (by step_ok)

/-- A key while the chooser is open. -/
theorem p_chooserKeys (s j c k) (hq : s.files.question = none) (hc : s.files.chooser = some c) :
    OkP (KeyAnswers k s) (chooserKeys s j c k) := by
  unfold chooserKeys
  dsimp only
  split
  · refine p_act _ _ _ _ (fun _ => no_take ?_ ?_) _ <;> exact nofun
  · split
    · exact (ok_same _).any
    · rename_i hr
      exact (p_chooser _ _ _ _).imp fun _ ⟨p, t, e⟩ => ⟨by simpa using hr, .inl ⟨‹_›, c, p, hq, hc, t, e⟩⟩
  · refine p_act _ _ _ _ (fun _ => no_take ?_ ?_) _ <;> exact nofun
  · refine p_act _ _ _ _ (fun _ => no_take ?_ ?_) _ <;> exact nofun
  · refine p_act _ _ _ _ (fun _ => no_take ?_ ?_) _ <;> exact nofun
  · refine p_act _ _ _ _ (fun _ => no_take ?_ ?_) _ <;> exact nofun
  all_goals exact Ok.any (by step_ok)

/-- A key that the files area takes. -/
theorem p_fileKey (k a) {s} (hs : Asking s) (r) (h : Files.key k a s = some r) : OkP (KeyAnswers k s) r := by
  unfold Files.key at h
  cases hp : Files.pressed k s with
  | none => rw [hp] at h; cases h
  | some r' =>
    rw [hp] at h
    rw [← Option.some.inj h]
    refine p_watched ?_
    unfold Files.pressed at hp
    split at hp
    · exact Option.some.inj hp ▸ p_questionKey hs _ _ ‹_›
    · exact Option.some.inj hp ▸ p_chooserKeys _ _ _ _ ‹_› ‹_›
    · cases hp

/-! ### The whole program -/

/-- **What a message that may state an answer states.** -/
def Says (s : State) (m : Gui.Msg) (cmd : Gui.Cmd) : Prop :=
  match m with
  | .files (.chooser a) => ∃ c path, s.files.chooser = some c ∧ Takes s c a path ∧
      cmd = .app (.chooser (.answer (answerFor c path)))
  | .files (.answered c) => ∃ g, c = .yes ∧ Asks s.files g ∧ cmd = .app (.chooser (.answer (.overwrite g)))
  | .files (.dropped paths) => s.opts.systemFiles = false ∧ ∃ p ∈ paths, cmd = .app (.chooser (.answer (.dropped p)))
  | .overlay (.linkAnswer yes) => ∃ u, yes = true ∧ s.overlay.asked = some u ∧ Links.openable u = true ∧
      cmd = .app (.link (.openUri u))
  | .gesture e _ => ∃ k, e.raw = .key k ∧ k.down = true ∧ KeyAnswers k s cmd
  | .key k _ => k.down = true ∧ KeyAnswers k s cmd
  | _ => False

omit [Panels] in
/-- What states an answer is an operation of the shell. -/
theorem says_app {s m cmd} (h : Says s m cmd) : ∃ fx, cmd = .app fx := by
  unfold Says at h
  split at h
  · obtain ⟨_, _, -, -, e⟩ := h; exact ⟨_, e⟩
  · obtain ⟨_, -, -, e⟩ := h; exact ⟨_, e⟩
  · obtain ⟨-, _, -, e⟩ := h; exact ⟨_, e⟩
  · obtain ⟨_, -, -, -, e⟩ := h; exact ⟨_, e⟩
  · obtain ⟨k, -, -, -, ⟨-, _, _, -, -, -, e⟩ | ⟨-, _, _, -, -, -, e⟩⟩ := h <;> exact ⟨_, e⟩
  · obtain ⟨-, -, ⟨-, _, _, -, -, -, e⟩ | ⟨-, _, _, -, -, -, e⟩⟩ := h <;> exact ⟨_, e⟩
  · exact h.elim

/-- A key: an answer comes from a question or the chooser. -/
theorem p_key (k a) {s} (hs : Asking s) : (∀ c ∈ (key k a s).cmds, cmdOk c ∨ k.down = true ∧ KeyAnswers k s c) ∧
    Sends (key k a s).send ∧ KeepsS s (key k a s).state := by
  by_cases hd : k.down = true
  · cases hf : Files.key k a s with
    | none =>
      have g := g_key k a s fun _ => hf
      exact ⟨fun c hc => .inl (g.1.cmds c hc), g.1.send, g.2⟩
    | some r =>
      have p := p_fileKey k a hs r hf
      have e : key k a s = .files s r := by simp [key, hd, hf]
      rw [e]
      exact ⟨fun c hc => (p.cmds c hc).imp id fun h => ⟨hd, h⟩, p.send, .inr rfl⟩
  · have g := g_key k a s fun h => (hd h).elim
    exact ⟨fun c hc => .inl (g.1.cmds c hc), g.1.send, g.2⟩

/-- Every message but those that bring a log: what is stated, what is sent, the log of the panel. -/
theorem p_handle (m) {s} (hs : Asking s) (h : ∀ l, m ≠ .chrome (.files l)) (h' : ∀ r, m ≠ .reply r) :
    (∀ c ∈ (handle m s).cmds, cmdOk c ∨ Says s m c) ∧ Sends (handle m s).send ∧ KeepsS s (handle m s).state := by
  by_cases q : quiet m = true
  · have g := g_handle m hs q
    exact ⟨fun c hc => .inl (g.1.cmds c hc), g.1.send, g.2⟩
  have files {m : Files.Msg} (p : OkP (Says s (.files m)) (Files.step m s)) :
      (∀ c ∈ (handle (.files m) s).cmds, cmdOk c ∨ Says s (.files m) c) ∧ Sends (handle (.files m) s).send ∧
        KeepsS s (handle (.files m) s).state :=
    have w := p_watched p
    ⟨w.cmds, w.send, .inr rfl⟩
  cases m with
  | files m =>
    cases m with
    | chooser a =>
      apply files
      unfold step
      dsimp only
      split
      · rename_i j c hj hc
        split
        · exact (p_chooser _ _ _ _).imp fun _ ⟨p, t, e⟩ => ⟨c, p, hc, t, e⟩
        · exact (ok_same _).any
      · exact (ok_same _).any
    | answered c => exact files (p_answered hs c)
    | dropped paths => exact files (p_drop s.files paths _ _)
    | _ => exact (q rfl).elim
  | overlay m =>
    cases m with
    | linkAnswer yes =>
      have p := p_link s.overlay yes
      have w : OkP (Says s (.overlay (.linkAnswer yes))) (Overlay.update (.linkAnswer yes) s) :=
        ⟨p.cmds, (o_settle s (r := ⟨(Overlay.answered s.overlay yes).part, [], (Overlay.answered s.overlay yes).send⟩)
          ⟨.nil, p.send⟩).send⟩
      exact ⟨w.cmds, w.send, .inr rfl⟩
    | _ => exact (q rfl).elim
  | chrome m =>
    cases m with
    | files l => exact (h l rfl).elim
    | _ => exact (q rfl).elim
  | reply r => exact (h' r rfl).elim
  | gesture e a =>
    by_cases hk : ∃ k, e.raw = .key k
    · obtain ⟨k, hk⟩ := hk
      have p := p_key k (some a) hs
      have e' : handle (.gesture e a) s = (key k (some a) s).acted a k.down := by simp only [handle, hk]
      rw [e']
      unfold Turn.acted
      split
      · exact ⟨fun c hc => (p.1 c hc).imp id fun h => ⟨k, hk, h⟩, p.2⟩
      · refine ⟨fun c hc => ?_, .append ?_ p.2.1, p.2.2⟩
        · rcases List.mem_append.1 hc with hc | hc
          · exact (p.1 c hc).imp id fun h => ⟨k, hk, h⟩
          · exact .inl (List.mem_singleton.1 hc ▸ rfl)
        · split
          · exact .cons rfl .nil
          · exact .nil
    · have g := g_gesture_pointer e a s fun k hk' => hk ⟨k, hk'⟩
      exact ⟨fun c hc => .inl (g.1.cmds c hc), g.1.send, g.2⟩
  | held k =>
    unfold handle
    dsimp only
    split
    · rename_i hr
      have p := p_key k none hs
      exact ⟨fun c hc => (p.1 c hc).imp id fun h => by simp [KeyAnswers, hr] at h, p.2⟩
    · exact ⟨fun _ h => (List.not_mem_nil h).elim, .nil, .refl s⟩
  | key k a => exact p_key k a hs
  | _ => exact (q rfl).elim

/-- **Where an answer comes from**, for every message in every state. -/
theorem update_says (m) {s} (hs : Asking s) : ∀ c ∈ (update m s).2, cmdOk c ∨ Says s m c := by
  intro c hc
  by_cases hl : ∃ l, m = .chrome (.files l)
  · obtain ⟨l, rfl⟩ := hl
    rcases update_cmds _ hs (fun _ h => (List.not_mem_nil h).elim) c hc with ok | ⟨-, h⟩
    · exact .inl ok
    · exact (List.not_mem_nil h).elim
  by_cases hr : ∃ r, m = .reply r
  · obtain ⟨r, rfl⟩ := hr
    have mild : ∀ x ∈ (handle (.reply r) s).send, Mild x := by
      intro x hx
      rw [List.mem_singleton.1 hx]
      cases r <;> first | exact .inl rfl | exact .inr ⟨_, rfl⟩
    rcases update_cmds _ hs mild c hc with ok | ⟨-, h⟩
    · exact .inl ok
    · exact (List.not_mem_nil h).elim
  have p := p_handle m hs (fun l h => hl ⟨l, h⟩) (fun r h => hr ⟨r, h⟩)
  rcases update_cmds m hs (fun x hx => .inl (p.2.1 x hx)) c hc with ok | ⟨-, h⟩
  · exact .inl ok
  · exact p.1 c h

/-- The message that brings a log: the panel shows it, or something in the same turn has closed it. -/
theorem update_brings (log) {s} (hs : Asking s) :
    (update (.chrome (.files log)) s).1.chrome.files = none ∨ (update (.chrome (.files log)) s).1.chrome.files = some log := by
  have t := (update_tail (.chrome (.files log)) hs (n := 9999 + 1) rfl).2
  have e : held (.chrome (.files log)) s = none := by unfold held; split <;> first | rfl | contradiction
  rw [e, Option.getD_none, run, show (handle (.chrome (.files log)) s).send ++ [] = [] from rfl, run] at t
  exact t

/-- The same for the answer of the monitor, which becomes that message. -/
theorem update_reply (log) {s} (hs : Asking s) :
    (update (.reply (.log log)) s).1.chrome.files = none ∨ (update (.reply (.log log)) s).1.chrome.files = some log := by
  have t := (update_tail (.reply (.log log)) hs (n := 9998 + 1 + 1) rfl).2
  have e : held (.reply (.log log)) s = none := by unfold held; split <;> first | rfl | contradiction
  rw [e, Option.getD_none, run, show (handle (.reply (.log log)) s).send ++ [] = [.chrome (.files log)] from rfl, run,
    show (handle (.chrome (.files log)) (handle (.reply (.log log)) s).state).send ++ [] = [] from rfl, run] at t
  exact t

/-- **What the files panel shows is a log that a message brought.** -/
theorem update_log (m) {s} (hs : Asking s) {log} (h : (update m s).1.chrome.files = some log) :
    s.chrome.files = some log ∨ m = .chrome (.files log) ∨ m = .reply (.log log) := by
  have keep (k : KeepsS s (update m s).1) : s.chrome.files = some log :=
    k.elim (fun e => (Option.some_ne_none _ (h.symm.trans e)).elim) fun e => e.symm.trans h
  by_cases hl : ∃ l, m = .chrome (.files l)
  · obtain ⟨l, rfl⟩ := hl
    have k := update_brings l hs
    exact k.elim (fun e => (Option.some_ne_none _ (h.symm.trans e)).elim) fun e =>
      .inr (.inl (by rw [Option.some.inj (h.symm.trans e)]))
  by_cases hr : ∃ r, m = .reply r
  · obtain ⟨r, rfl⟩ := hr
    cases r with
    | log l =>
      have k := update_reply l hs
      exact k.elim (fun e => (Option.some_ne_none _ (h.symm.trans e)).elim) fun e =>
        .inr (.inr (by rw [Option.some.inj (h.symm.trans e)]))
    | _ => exact .inl (keep (update_files _ hs (.cons rfl .nil) (.refl s)))
  have p := p_handle m hs (fun l h => hl ⟨l, h⟩) (fun r h => hr ⟨r, h⟩)
  exact .inl (keep (update_files m hs p.2.1 p.2.2))

end LeanPdf.Shell.Gui.Proof
