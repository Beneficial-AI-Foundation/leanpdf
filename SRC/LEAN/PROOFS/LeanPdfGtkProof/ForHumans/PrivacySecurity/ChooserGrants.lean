import SPECS_FOR_HUMANS.«Privacy & Security».ChooserGrants
import LeanPdfGtkProof.ForHumans.PrivacySecurity.PrivilegedActions

/-!
# Proofs of the primary specs about the lean-gtk viewer: ChooserGrants

Task 30.19: `LeanPdfSpec.chooser_grant_is_selection` of `SPECS_FOR_HUMANS.«Privacy & Security».ChooserGrants`, from
`LeanPdfGtkProof.Turns` and `LeanPdfGtkProof.Effects`.
-/

namespace LeanPdf.Proofs

open LeanPdf.Shell.Effect LeanPdf.Shell.Gui LeanPdf.Shell.Gui.Proof
open LeanPdf.Shell.Gui.Files (child takeName Taken)
open LeanPdfSpec

/-- Which panels of the system the program asks for does not matter here. -/
@[reducible] private def anyPanel : Panels := ⟨fun _ => True⟩
attribute [local instance] anyPanel

private theorem any (s) : Asking s := fun _ _ _ => trivial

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
  (update_says m (any s) c hc).elim no_answer fun k => (h s c k).elim

private theorem later {c m} (h : cmdOk c) (b : BringsLater c m) : StatesNothing m := by
  refine nothing (no_says ?_)
  cases c <;> first
    | exact b.elim
    | exact b ▸ h
    | (obtain ⟨text, rfl | rfl⟩ := b <;> cases text <;> rfl)
    | (obtain ⟨text, rfl⟩ := b; first | exact h text | (cases text <;> rfl))

private theorem shown {c : Files.Chooser} {path} (h : c.taken = .file path) : ShownAs c path := by
  have take {name} (h : takeName c.windows c.folder name = .file path) :
      name.contains '/' = false ∧ path = child c.folder name := by
    unfold takeName at h
    split at h
    · cases h
    · exact ⟨Files.no_slash _ name ‹_›, (Taken.file.inj h).symm⟩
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
  · obtain ⟨-, _, -, rfl⟩ := h; rcases a with a | a <;> cases a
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
  · obtain ⟨-, _, -, rfl⟩ := h; cases a
  · obtain ⟨_, -, -, -, rfl⟩ := h; cases a
  · obtain ⟨k, hk, hd, h⟩ := h; exact key hd (.inl ⟨_, _, rfl, hk⟩) h
  · exact key h.1 (.inr ⟨_, rfl⟩) h.2
  · exact h.elim

private theorem says_drop {s m c path} (h : Says s m c) (a : answerIn c = some (.dropped path)) :
    s.opts.systemFiles = false ∧ ∃ paths, m = .files (.dropped paths) ∧ path ∈ paths := by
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
  · obtain ⟨hs, p, hp, rfl⟩ := h; cases a; exact ⟨hs, _, rfl, hp⟩
  · obtain ⟨_, -, -, -, rfl⟩ := h; cases a
  · obtain ⟨_, -, -, h⟩ := h; exact (noKey h).elim
  · exact (noKey h.2).elim
  · exact h.elim

private theorem start_ok (opts first) : ∀ c ∈ (begin opts first).2, cmdOk c := by
  unfold begin
  cases first with
  | file first => exact (w_watch _ (r := ⟨_, Work.await _ _ ++ Work.await _ _, []⟩) ⟨.append (await_ok _ _) (await_ok _ _), .nil⟩).cmds
  | failed why => exact fun _ h => (List.not_mem_nil h).elim
  | none =>
    dsimp only
    split
    · exact fun _ h => (List.not_mem_nil h).elim
    · exact fun c hc => (update_says _ (any _) c hc).elim id fun k => (no_says rfl _ _ k).elim

private theorem listens {opts first} (s : State) (sub) (h : sub ∈ (program opts first).subscriptions s) : ListensOnly sub := by
  have h : sub ∈ [LeanGtk.Sub.activated .gesture, .rawKeys .held, .windowEvents .window, .scale .scaled] ++
      Canvas.subscriptions s ∨ sub ∈ Chrome.subscriptions s := by simpa [program, Overlay.subscriptions, Edit.subscriptions,
        Side.subscriptions, Files.subscriptions, Work.subscriptions, or_assoc] using h
  rcases h with h | h
  rotate_left
  · unfold Chrome.subscriptions at h
    rcases List.mem_cons.1 h with h | h
    · exact .inr (.inr (.inr (.inr (.inr ⟨_, h, fun _ => nothing (no_says rfl)⟩))))
    split at h
    · exact .inr (.inr (.inr (.inr (.inl ⟨_, List.mem_singleton.1 h, fun _ => nothing (no_says rfl)⟩))))
    · exact (List.not_mem_nil h).elim
  simp only [Canvas.subscriptions, List.cons_append, List.nil_append, List.mem_cons, List.not_mem_nil, or_false] at h
  rcases h with rfl | rfl | rfl | rfl | rfl | rfl
  · exact .inl rfl
  · exact .inr (.inl ⟨_, rfl, fun _ => nothing fun _ _ => id⟩)
  · exact .inr (.inr (.inl ⟨_, rfl, fun _ => nothing (no_says rfl)⟩))
  · exact .inr (.inr (.inr (.inl ⟨_, rfl, fun _ => nothing (no_says rfl)⟩)))
  · exact .inr (.inl ⟨_, rfl, fun _ => nothing (no_says rfl)⟩)
  · exact .inr (.inr (.inl ⟨_, rfl, fun e => nothing (no_says (by cases e <;> first | rfl | (rename_i b; cases b <;> rfl)))⟩))

private theorem quiet_nothing {m} (h : quiet m = true) : StatesNothing m := nothing (no_says h)

private theorem system : SystemStatesNothing := by
  refine ⟨fun menus e s row hr => ?_, fun m e => ?_, fun f e file => ?_⟩
  · cases e
    unfold Chrome.systemMenus LeanGtk.MenuCommands.build at hr
    dsimp only at hr
    obtain ⟨cmd, hc, rfl⟩ := List.mem_map.1 hr
    obtain ⟨⟨m, i⟩, -, hc⟩ := List.mem_flatMap.1 hc
    obtain ⟨⟨r, k⟩, hk, rfl⟩ := List.mem_map.1 hc
    have hq : Sends r.send := by
      have hr : r ∈ Chrome.systemRows s i m := (List.mem_zipIdx' hk).2 ▸ List.getElem_mem _
      unfold Chrome.systemRows at hr
      rcases List.mem_append.1 hr with hr | hr
      · exact rows_quiet s _ r (List.mem_filter.1 hr).1
      · split at hr
        · exact List.mem_singleton.1 hr ▸ .cons rfl .nil
        · exact (List.not_mem_nil hr).elim
    unfold Chrome.systemCommand LeanGtk.MenuCommands.Command.row
    dsimp only
    cases hs : r.send with
    | nil => exact ⟨quiet_nothing (m := .chrome .dismissPanel) rfl, fun _ e => (Option.some_ne_none _ e.symm).elim⟩
    | cons m rest =>
      have q : quiet m = true := hq m (hs ▸ List.mem_cons_self)
      dsimp only [List.head?_cons]
      cases m with
      | command c a =>
        exact ⟨quiet_nothing (m := .command c none) rfl, fun f e act =>
          Option.some.inj e ▸ quiet_nothing (m := .command c (some act)) rfl⟩
      | _ => exact ⟨quiet_nothing q, fun _ e => (Option.some_ne_none _ e.symm).elim⟩
  · cases e; exact quiet_nothing rfl
  · cases e; exact quiet_nothing rfl

private theorem gives {e : LeanPdf.Shell.Effect.Event} {g : Grant}
    {asks : Prop} (h : e.OpSat fun β o => ToolkitOp β o ∨ OwnOp β o ∨ EmulatorOp asks β o) (hg : g ∈ e.mints) : GivesPermission e g := by
  cases e with
  | issue o =>
    cases o <;> simp only [Event.mints, Op.issueMints, List.not_mem_nil] at hg
    case cliGrant p out =>
      have h : out = false := h.elim False.elim (·.elim id False.elim)
      subst h
      exact .inr (.inl ⟨p, rfl, List.mem_singleton.1 hg⟩)
    case windowAnswer a => exact .inl ⟨a, rfl, hg⟩
  | ret o r =>
    cases o
    case window c =>
      refine .inr (.inr ⟨c, r, rfl, ?_⟩)
      change g ∈ c.mints r at hg
      cases c
      case macTransfer op _ _ _ _ =>
        change g ∈ (if op = 6 then NativeChoice.mints r else []) at hg
        split at hg
        · obtain ⟨p, hp, rfl⟩ := List.mem_map.1 hg
          exact ⟨‹_›, Option.mem_toList.1 hp, rfl⟩
        · exact (List.not_mem_nil hg).elim
      case macFiles =>
        rcases List.mem_append.1 hg with hg | hg
        · obtain ⟨p, hp, rfl⟩ := List.mem_map.1 hg
          exact .inl ⟨hp, rfl⟩
        · obtain ⟨p, hp, rfl⟩ := List.mem_map.1 hg
          exact .inr ⟨hp, rfl⟩
      case winChosen =>
        cases r with
        | none => exact (List.not_mem_nil hg).elim
        | some choice =>
          obtain ⟨p, hp, rfl⟩ := List.mem_map.1 hg
          exact ⟨choice, rfl, Option.mem_toList.1 hp, rfl⟩
      case winFiles =>
        cases r with
        | none => exact (List.not_mem_nil hg).elim
        | some drop =>
          obtain ⟨p, hp, rfl⟩ := List.mem_map.1 hg
          exact ⟨drop, rfl, hp, rfl⟩
      all_goals exact (List.not_mem_nil hg).elim
    all_goals first
      | exact (List.not_mem_nil hg).elim
      | exact (h.elim id (·.elim id id)).elim
  | _ => exact (List.not_mem_nil hg).elim

/-- `LeanPdfSpec.chooser_grant_is_selection` holds. -/
theorem chooser_grant_is_selection : LeanPdfSpec.chooser_grant_is_selection := by
  refine ⟨fun s m path c hc a => ?_, fun s m g c hc a => ?_, ⟨system_names_files, fun s m path c hc a => ?_⟩,
    ⟨fun s m c hc m' b => ?_, fun opts first c hc => ⟨no_answer (start_ok _ _ c hc), fun m' => later (start_ok _ _ c hc)⟩,
      fun r => nothing fun _ _ => id, system, fun _ _ s sub h => listens s sub h⟩, fun session fx mc c hr a ha => ?_,
    fun system fonts args setup mc c hr e he g hg => gives (main_trace fonts args setup (system_plain system) hr e he) hg⟩
  · rcases update_says m (any s) c hc with ok | h
    · rcases a with a | a <;> cases (no_answer ok).symm.trans a
    · exact says_file h a
  · rcases update_says m (any s) c hc with ok | h
    · cases (no_answer ok).symm.trans a
    · exact says_over h a
  · rcases update_says m (any s) c hc with ok | h
    · cases (no_answer ok).symm.trans a
    · exact says_drop h a
  · rcases update_says m (any s) c hc with ok | h
    · exact later ok b
    · obtain ⟨fx, rfl⟩ := says_app h
      exact b.elim
  · have h := (App.reach_allOps (Within.closed 2)
      (effect_ops (n := 0) (asks := False) (allow := fun a => tells fx = some a) session fx fun _ h => h) hr).2.2 _ ha
    exact (answer_app fx).trans h

/-- **A text that comes into a text field states no answer**, whether it is typed or pasted from another program: not
in the page field, the go-to bar, the find bar, a note, an added text, nor in the name of the chooser. lean-gtk gives
the program a paste only as such a change (its `field_paste_once`), so it opens and saves nothing before the user
confirms (part (1) of `chooser_grant_is_selection`). -/
theorem field_text_states_nothing (text : String) :
    ∀ m ∈ ([.chrome (.page (.edit text)), .chrome (.goto (.edit text)), .overlay (.find (.edit text)),
      .edit (.noteText text), .edit (.boxText text), .files (.chooser (.edit text))] : List Msg), StatesNothing m := by
  intro m h
  simp only [List.mem_cons, List.not_mem_nil, or_false] at h
  rcases h with rfl | rfl | rfl | rfl | rfl | rfl
  iterate 5 exact quiet_nothing rfl
  refine nothing fun s c h => ?_
  obtain ⟨_, _, -, ⟨-, h⟩, -⟩ := h
  rcases h with h | ⟨_, _, h, -⟩ <;> cases h

end LeanPdf.Proofs
