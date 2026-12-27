import GTK_SPECS_FOR_HUMANS.«Privacy & Security».ChooserGrants
import LeanPdfGtkProof.Turns.Answers

/-!
# Proofs of the primary specs about the lean-gtk viewer: ChooserGrants

Task 30.19: `LeanPdfSpec.chooser_grant_is_selection` of `GTK_SPECS_FOR_HUMANS.«Privacy & Security».ChooserGrants`, from
`LeanPdfGtkProof.Turns` and `LeanPdfGtkProof.Effects`.
-/

namespace LeanPdf.Proofs

open LeanPdf.Shell.Effect LeanPdf.Shell.Gui LeanPdf.Shell.Gui.Proof
open LeanPdf.Shell.Gui.Files (child takeName Taken)
open LeanPdfSpec

private theorem answer_app (fx : Fx) : answerIn (.app fx) = tells fx := by
  unfold answerIn tells
  cases fx <;> try rfl
  · rename_i f; cases f <;> rfl
  · rename_i f; cases f <;> rfl

private theorem no_answer {c} (h : cmdOk c) : answerIn c = none := by
  cases c <;> first | rfl | exact (answer_app _).trans h

private theorem no_says {m} (h : quiet m = true) (s c) : ¬ Says s m c := by
  intro k
  unfold Says at k
  split at k <;> first | exact k | cases h

private theorem nothing {m} (h : ∀ s c, ¬ Says s m c) : StatesNothing m := fun s c hc =>
  (update_says m s c hc).elim no_answer fun k => (h s c k).elim

private theorem later {c m} (h : cmdOk c) (b : BringsLater c m) : StatesNothing m := by
  refine nothing (no_says ?_)
  cases c <;> first
    | exact b.elim
    | exact b ▸ h
    | (obtain ⟨text, rfl⟩ := b; exact h text)

private theorem shown {c : Files.Chooser} {path} (h : c.taken = .file path) : ShownAs c path := by
  have take {name} (h : takeName c.folder name = .file path) :
      name.contains '/' = false ∧ path = child c.folder name := by
    unfold takeName at h
    split at h
    · cases h
    · exact ⟨Files.no_slash name ‹_›, (Taken.file.inj h).symm⟩
  unfold Files.Chooser.taken at h
  split at h
  · cases h
  · rename_i hr
    split at h
    · cases h
    · rename_i hk
      refine ⟨by simpa using hk, by simpa using hr, ?_⟩
      split at h
      · cases h
      · split at h
        · cases h
        · split at h
          · rename_i hs
            have t := take h
            refine ⟨_, t.1, t.2, ?_⟩
            split
            · exact .inl ⟨rfl, fun e => by simp [hs] at e⟩
            · exact .inr ⟨hs, rfl⟩
          · split at h
            · have t := take h
              exact ⟨_, t.1, t.2, .inl ⟨rfl, fun _ => ‹_›⟩⟩
            · cases h

private theorem says_file {s m c path} (h : Says s m c)
    (a : answerIn c = some (.opened path) ∨ answerIn c = some (.saved path)) :
    ∃ chooser, s.files.chooser = some chooser ∧ ConfirmsName s chooser m ∧ ShownAs chooser path ∧
      answerIn c = some (if chooser.save then .saved path else .opened path) := by
  have same {ch : Files.Chooser} {p} (e : c = .app (.chooser (.answer (answerFor ch p)))) :
      p = path ∧ answerIn c = some (if ch.save then .saved path else .opened path) := by
    subst e
    change some (answerFor ch p) = _ ∨ some (answerFor ch p) = _ at a
    change _ ∧ some (answerFor ch p) = _
    unfold answerFor at a ⊢
    split at a <;> simp_all
  have key {k} (hd : k.down = true) (hm : (∃ e act, m = .gesture e act ∧ e.raw = .key k) ∨ ∃ act, m = .key k act)
      (h : KeyAnswers k s c) : ∃ chooser, s.files.chooser = some chooser ∧ ConfirmsName s chooser m ∧
        ShownAs chooser path ∧ answerIn c = some (if chooser.save then .saved path else .opened path) := by
    obtain ⟨hr, ⟨he, ch, p, -, hc, t, e⟩ | ⟨-, _, _, -, -, -, e⟩⟩ := h
    · obtain ⟨rfl, ha⟩ := same e
      exact ⟨ch, hc, ⟨_, .inr ⟨k, ⟨hd, hr, hm⟩, he, rfl⟩, t.2⟩, shown t.1, ha⟩
    · subst e; rcases a with a | a <;> cases a
  unfold Says at h
  split at h
  · obtain ⟨ch, p, hc, t, e⟩ := h
    obtain ⟨rfl, ha⟩ := same e
    exact ⟨ch, hc, ⟨_, .inl rfl, t.2⟩, shown t.1, ha⟩
  · obtain ⟨_, -, -, rfl⟩ := h; rcases a with a | a <;> cases a
  · obtain ⟨_, -, rfl⟩ := h; rcases a with a | a <;> cases a
  · obtain ⟨_, -, -, -, rfl⟩ := h; rcases a with a | a <;> cases a
  · obtain ⟨k, hk, hd, h⟩ := h; exact key hd (.inl ⟨_, _, rfl, hk⟩) h
  · exact key h.1 (.inr ⟨_, rfl⟩) h.2
  · exact h.elim

private theorem about {s : State} {g} (h : Asks s.files g) : AsksAbout s g :=
  h.imp (fun ⟨n, a, b, _⟩ => ⟨n, a, b⟩) id

private theorem says_over {s m c g} (h : Says s m c) (a : answerIn c = some (.overwrite g)) :
    SaysYes s m ∧ AsksAbout s g := by
  have noFile {ch p} (e : c = .app (.chooser (.answer (answerFor ch p)))) : False := by
    subst e
    change some (answerFor ch p) = _ at a
    unfold answerFor at a
    split at a <;> cases a
  have key {k} (hd : k.down = true) (hm : (∃ e act, m = .gesture e act ∧ e.raw = .key k) ∨ ∃ act, m = .key k act)
      (h : KeyAnswers k s c) : SaysYes s m ∧ AsksAbout s g := by
    obtain ⟨hr, ⟨-, _, _, -, -, -, e⟩ | ⟨hk, q, g', hq, hy, ha, e⟩⟩ := h
    · exact (noFile e).elim
    · subst e; cases a
      exact ⟨.inr ⟨k, q, ⟨hd, hr, hm⟩, hk, hq, hy⟩, about ha⟩
  unfold Says at h
  split at h
  · obtain ⟨_, _, -, -, e⟩ := h; exact (noFile e).elim
  · obtain ⟨_, rfl, ha, rfl⟩ := h; cases a; exact ⟨.inl rfl, about ha⟩
  · obtain ⟨_, -, rfl⟩ := h; cases a
  · obtain ⟨_, -, -, -, rfl⟩ := h; cases a
  · obtain ⟨k, hk, hd, h⟩ := h; exact key hd (.inl ⟨_, _, rfl, hk⟩) h
  · exact key h.1 (.inr ⟨_, rfl⟩) h.2
  · exact h.elim

private theorem says_drop {s m c path} (h : Says s m c) (a : answerIn c = some (.dropped path)) :
    ∃ paths, m = .files (.dropped paths) ∧ path ∈ paths := by
  have noFile {ch p} (e : c = .app (.chooser (.answer (answerFor ch p)))) : False := by
    subst e
    change some (answerFor ch p) = _ at a
    unfold answerFor at a
    split at a <;> cases a
  have noKey {k} (h : KeyAnswers k s c) : False := by
    obtain ⟨-, ⟨-, _, _, -, -, -, e⟩ | ⟨-, _, _, -, -, -, e⟩⟩ := h
    · exact noFile e
    · subst e; cases a
  unfold Says at h
  split at h
  · obtain ⟨_, _, -, -, e⟩ := h; exact (noFile e).elim
  · obtain ⟨_, -, -, rfl⟩ := h; cases a
  · obtain ⟨p, hp, rfl⟩ := h; cases a; exact ⟨_, rfl, hp⟩
  · obtain ⟨_, -, -, -, rfl⟩ := h; cases a
  · obtain ⟨_, -, -, h⟩ := h; exact (noKey h).elim
  · exact (noKey h.2).elim
  · exact h.elim

private theorem start_ok (opts first) : ∀ c ∈ (begin opts first).2, cmdOk c := by
  unfold begin
  cases first with
  | file first => exact (w_watch _ (r := ⟨_, Work.await _ _, []⟩) ⟨await_ok _ _, .nil⟩).cmds
  | failed why => exact fun _ h => (List.not_mem_nil h).elim
  | none => exact fun c hc => (update_says _ _ c hc).elim id fun k => (no_says rfl _ _ k).elim

private theorem listens {opts first} (s : State) (sub) (h : sub ∈ (program opts first).subscriptions s) : ListensOnly sub := by
  have h : sub ∈ [LeanGtk.Sub.activated .gesture, .rawKeys .held, .windowEvents .window, .scale .scaled] ++
      Canvas.subscriptions s := by simpa [program, Overlay.subscriptions, Edit.subscriptions, Chrome.subscriptions,
        Side.subscriptions, Files.subscriptions, Work.subscriptions] using h
  simp only [Canvas.subscriptions, List.cons_append, List.nil_append, List.mem_cons, List.not_mem_nil, or_false] at h
  rcases h with rfl | rfl | rfl | rfl | rfl | rfl
  · exact .inl rfl
  · exact .inr (.inl ⟨_, rfl, fun _ => nothing fun _ _ => id⟩)
  · exact .inr (.inr (.inl ⟨_, rfl, fun _ => nothing (no_says rfl)⟩))
  · exact .inr (.inr (.inr ⟨_, rfl, fun _ => nothing (no_says rfl)⟩))
  · exact .inr (.inl ⟨_, rfl, fun _ => nothing (no_says rfl)⟩)
  · exact .inr (.inr (.inl ⟨_, rfl, fun e => nothing (no_says (by cases e <;> first | rfl | (rename_i b; cases b <;> rfl)))⟩))

/-- `LeanPdfSpec.chooser_grant_is_selection` holds. -/
theorem chooser_grant_is_selection : LeanPdfSpec.chooser_grant_is_selection := by
  refine ⟨fun s m path c hc a => ?_, fun s m g c hc a => ?_, fun s m path c hc a => ?_,
    ⟨fun s m c hc m' b => ?_, fun opts first c hc => ⟨no_answer (start_ok _ _ c hc), fun m' => later (start_ok _ _ c hc)⟩,
      fun r => nothing fun _ _ => id, fun _ _ s sub h => listens s sub h⟩, fun session fx mc c hr a ha => ?_⟩
  · rcases update_says m s c hc with ok | h
    · rcases a with a | a <;> cases (no_answer ok).symm.trans a
    · exact says_file h a
  · rcases update_says m s c hc with ok | h
    · cases (no_answer ok).symm.trans a
    · exact says_over h a
  · rcases update_says m s c hc with ok | h
    · cases (no_answer ok).symm.trans a
    · exact says_drop h a
  · rcases update_says m s c hc with ok | h
    · exact later ok b
    · obtain ⟨fx, rfl⟩ := says_app h
      exact b.elim
  · have h := (App.reach_allOps (Within.closed 2)
      (effect_ops (n := 0) (allow := fun a => tells fx = some a) session fx fun _ h => h) hr).2.2 _ ha
    exact (answer_app fx).trans h

end LeanPdf.Proofs
