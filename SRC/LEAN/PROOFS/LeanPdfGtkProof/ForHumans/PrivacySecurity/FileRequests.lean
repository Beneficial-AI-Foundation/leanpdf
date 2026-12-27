import LeanPdfGtkProof.PolicyExec
import LeanPdfGtkProof.PolicyRun

/-!
# Proofs of the primary specs about the lean-gtk viewer: FileRequests

Task 30.20: `LeanPdfSpec.viewer_file_requests_allowed` of `GTK_SPECS_FOR_HUMANS.«Privacy & Security».FileRequests`, from
`PolicyRun.lean` (the program) and `PolicyExec.lean` (the start, and what carries out the commands).
-/

namespace LeanPdf.Proofs

open LeanPdf.Shell.Effect LeanPdf.Shell.Gui LeanPdf.Shell.Gui.Proof LeanPdf.Shell.Gui.Proof.Policy
open LeanPdfSpec

/-- The permissions of a list. -/
private abbrev In (granted : List Grant) : Grant → Prop := (· ∈ granted)

private theorem drops_append (a b) : permissionsOfDrops (a ++ b) = permissionsOfDrops a ++ permissionsOfDrops b :=
  List.flatMap_append

private theorem names {granted fx} (h : MayFx (In granted) fx) : NamesOnly granted fx := by
  cases fx with
  | file f => cases f <;> exact h
  | chooser f =>
    cases f with
    | start _ _ dir =>
      cases dir with
      | none => trivial
      | some d => exact h d rfl
    | answer a => cases a <;> first | exact h | trivial
    | _ => trivial
  | _ => trivial

private theorem next_ok {granted n} (h : ∀ g ∈ permissionOfNext n, g ∈ granted) : ThenOk (In granted) n := by
  cases n <;> first | trivial | exact h _ List.mem_cons_self

private theorem honest {granted sys m} (h : HonestAnswer granted sys m) (d : ∀ paths, m ≠ .files (.dropped paths)) :
    Honest (In granted) m := by
  unfold Honest
  split
  · exact next_ok h.1
  · exact h.1 _ List.mem_cons_self
  · exact h.1 _ List.mem_cons_self
  · exact ⟨h.1 _ List.mem_cons_self, h.2 _ _ (.inr rfl)⟩
  · exact ⟨h.1 _ List.mem_cons_self, h.2 _ _ (.inl rfl)⟩
  · exact h.1 _ List.mem_cons_self
  · exact h.1 _ List.mem_cons_self
  · exact (d _ rfl).elim
  · trivial

private theorem of_honest {granted m} (h : Honest (In granted) m) (sys) : HonestAnswer granted sys m := by
  unfold Honest at h
  split at h
  · rename_i n
    refine ⟨fun g hg => ?_, fun _ _ e => e.elim nofun nofun⟩
    cases n <;> first
      | exact (List.not_mem_nil hg).elim
      | (cases List.mem_singleton.1 hg; exact h)
  · exact ⟨fun g hg => List.mem_singleton.1 hg ▸ h, fun _ _ e => e.elim nofun nofun⟩
  · exact ⟨fun g hg => List.mem_singleton.1 hg ▸ h, fun _ _ e => e.elim nofun nofun⟩
  · refine ⟨fun g hg => List.mem_singleton.1 hg ▸ h.1, fun _ _ e => ?_⟩
    rcases e with e | e <;> cases e
    exact h.2
  · refine ⟨fun g hg => List.mem_singleton.1 hg ▸ h.1, fun _ _ e => ?_⟩
    rcases e with e | e <;> cases e
    exact h.2
  · exact ⟨fun g hg => List.mem_singleton.1 hg ▸ h, fun _ _ e => e.elim nofun nofun⟩
  · exact ⟨fun g hg => List.mem_singleton.1 hg ▸ h, fun _ _ e => e.elim nofun nofun⟩
  · exact h.elim
  · rename_i h1 h2 h3 h4 h5 h6 h7 h8
    refine ⟨fun g hg => ?_, fun a g e => ?_⟩
    · unfold permissionsIn at hg
      split at hg <;> first
        | exact (List.not_mem_nil hg).elim
        | exact (h1 _ rfl).elim
        | exact (h2 _ _ rfl).elim
        | exact (h3 _ _ rfl).elim
        | exact (h4 _ _ rfl).elim
        | exact (h5 _ _ rfl).elim
        | exact (h6 _ _ _ rfl).elim
        | exact (h7 _ rfl).elim
        | exact (h8 _ rfl).elim
    · rcases e with rfl | rfl
      · exact (h5 _ _ rfl).elim
      · exact (h4 _ _ rfl).elim

/-- What the turn gives, in the words of the spec. -/
private theorem turn {s : State} {granted m} (k : Held (In granted) s.files) (h : HonestAnswer granted s.opts.systemFiles m) :
    FineP (In (granted ++ permissionsOfDrops (update m s).2)) (update m s) ∧ InOrder granted (update m s).2 := by
  have same (f : FineP (In granted) (update m s)) :
      FineP (In (granted ++ permissionsOfDrops (update m s).2)) (update m s) ∧ InOrder granted (update m s).2 := by
    have up {L : List Grant} : ∀ g, In granted g → In (granted ++ L) g := fun _ => List.mem_append_left _
    refine ⟨⟨f.1.mono up, fun c hc => May.mono up (f.2 c hc)⟩, fun a fx b e => names ?_⟩
    exact MayFx.mono (up (L := permissionsOfDrops a)) (f.2 (.app fx) (e ▸ List.mem_append_right _ List.mem_cons_self))
  by_cases d : ∃ paths, m = .files (.dropped paths)
  · obtain ⟨paths, rfl⟩ := d
    cases hs : s.opts.systemFiles with
    | true =>
      refine same (t_named paths k fun p hp => h.1 _ ?_)
      unfold permissionsIn
      rw [hs]
      exact List.mem_map.2 ⟨p, dropped_mem hp, rfl⟩
    | false =>
      rcases t_drop paths k hs with f | ⟨ask, ⟨rest, e⟩, f⟩
      · exact same f
      · generalize hc : ask.map (fun p => (.app (.chooser (.answer (.dropped p))) : Cmd)) = first at e
        have mem : ∀ p ∈ ask, (⟨p, .drop⟩ : Grant) ∈ permissionsOfDrops first := fun p hp =>
          List.mem_flatMap.2 ⟨_, hc ▸ List.mem_map_of_mem hp, List.mem_cons_self⟩
        refine ⟨f _ (fun _ => List.mem_append_left _) fun p hp => List.mem_append_right _ ?_, fun a fx b eq => ?_⟩
        · rw [e, drops_append]; exact List.mem_append_left _ (mem p hp)
        · have late (x) (ha : a = first ++ x) : NamesOnly (granted ++ permissionsOfDrops a) fx := by
            have g := f (In (granted ++ permissionsOfDrops a)) (fun _ => List.mem_append_left _) fun p hp => by
              rw [ha, drops_append]
              exact List.mem_append_right _ (List.mem_append_left _ (mem p hp))
            exact names (g.2 (.app fx) (eq ▸ List.mem_append_right _ List.mem_cons_self))
          rcases List.append_eq_append_iff.1 (e.symm.trans eq) with ⟨x, ha, -⟩ | ⟨x, ha, hb⟩
          · exact late x ha
          · cases x with
            | nil => exact late [] (by rw [ha, List.append_nil, List.append_nil])
            | cons c x =>
              cases (List.cons.inj hb).1
              have hm : (.app fx : Cmd) ∈ first := ha ▸ List.mem_append_right _ List.mem_cons_self
              rw [← hc] at hm
              obtain ⟨p, -, hp⟩ := List.mem_map.1 hm
              cases hp
              trivial
  · exact same (t_update m k (honest h fun paths e => d ⟨paths, e⟩))

private theorem first_ok {first : Files.First} {granted} (h : ∀ g ∈ permissionsOfFirst first, g ∈ granted) :
    ∀ o, first = .file o → In granted o.grant ∧ ∀ n, o.after.next = some n → ThenOk (In granted) n := by
  rintro o rfl
  refine ⟨h _ List.mem_cons_self, fun n hn => next_ok fun g hg => h g (List.mem_cons_of_mem _ ?_)⟩
  rw [hn]
  exact List.mem_flatMap.2 ⟨n, List.mem_cons_self, hg⟩

/-- The invariant in every state that the program can reach. -/
private theorem reaches {s granted} (h : Reaches s granted) : Held (In granted) s.files := by
  induction h with
  | start opts first granted h => exact (t_begin opts first (first_ok h)).1
  | message m _ hm ih => exact (turn ih hm).1.1
  | more g _ ih => exact ih.mono fun _ => List.mem_cons_of_mem _

private theorem later {granted c m} (h : May (In granted) c) (d : ∀ a r, c ≠ .openDialog a r) (b : BringsLater c m) :
    Honest (In granted) m := by
  cases c <;> first
    | exact b.elim
    | exact b ▸ h
    | exact (d _ _ rfl).elim
    | (obtain ⟨text, rfl⟩ := b; exact h text)

/-- Every permission of a monitor has its path and its folder among the paths that may be looked at. -/
private theorem has (mc : MonitorConfig) (history : List LeanPdf.Shell.Effect.Event) :
    ∀ g ∈ (known (history.foldl Monitor.after (Monitor.init mc))).grants,
      Has (known (history.foldl Monitor.after (Monitor.init mc))) g := by
  have go (m : Monitor) (h : ∀ g ∈ m.grants, g.path ∈ m.metaPaths ∧ parentOf g.path ∈ m.metaPaths) :
      ∀ g ∈ (history.foldl Monitor.after m).grants, g.path ∈ (history.foldl Monitor.after m).metaPaths ∧
        parentOf g.path ∈ (history.foldl Monitor.after m).metaPaths := by
    induction history generalizing m with
    | nil => exact h
    | cons e l ih =>
      refine ih (m.after e) fun g hg => ?_
      rcases List.mem_append.1 hg with hg | hg
      · exact (h g hg).imp (List.mem_append_left _) (List.mem_append_left _)
      · have p : g.path ∈ e.mints.map (·.path) := List.mem_map_of_mem hg
        constructor <;> refine List.mem_append_right _ (List.mem_flatMap.2 ⟨g.path, List.mem_append_left _ p, ?_⟩)
        · exact List.mem_cons_self
        · exact List.mem_cons_of_mem _ List.mem_cons_self
  exact fun g hg => ⟨hg, go _ (fun _ h => (List.not_mem_nil h).elim) g hg⟩

/-- `LeanPdfSpec.viewer_file_requests_allowed` holds. -/
theorem viewer_file_requests_allowed : LeanPdfSpec.viewer_file_requests_allowed := by
  have up {α : Type} {K} : Up K fun (_ : α) (_ : Know) => True := fun _ _ _ => trivial
  refine ⟨fun args setup mc cap c hr hc => ?_, ⟨fun opts first granted h => ?_, fun s granted h m hm => (turn (reaches h) hm).2⟩,
    fun s granted h m hm c hc d m' b sys => ?_, fun session mc history c => ?_, fun mon a g hg sys => ?_,
    fun granted g cap bytes sys h => ?_⟩
  · exact (onward_good (x_startAndRead args setup cap) hr fun _ => hc).2.2
  · intro a fx b e
    have f := (t_begin opts first (first_ok h)).2 (.app fx) (e ▸ List.mem_append_right _ List.mem_cons_self)
    exact names (May.mono (fun _ => List.mem_append_left _) f)
  · exact of_honest (later ((turn (reaches h) hm).1.2 c hc) d b) sys
  · refine ⟨fun fx h hr => ?_, fun m hr => ?_, fun id hr => ?_, fun hr => ?_⟩
    · exact (onward_good (H := False) (x_effect session fx (has mc history) h) hr False.elim).2.2
    · refine (onward_good (H := False) (n := 0) (else_good 0 _ ?_ up) hr False.elim).2.2
      dsimp only [Session.handlers]
      unfold complain
      elsewhere [check_ops]
    · refine (onward_good (H := False) (n := 0) (else_good 0 _ ?_ up) hr False.elim).2.2
      dsimp only [Session.handlers]
      unfold complain
      elsewhere [park_ops]
    · refine (onward_good (H := False) (n := 0) (else_good 0 _ ?_ up) hr False.elim).2.2
      dsimp only [Session.handlers]
      unfold complain
      elsewhere [arrived_ops]
  · refine ⟨fun x hx => ?_, fun a' g' e => ?_⟩
    · cases List.mem_singleton.1 hx
      exact List.mem_append_right _ hg
    · rcases e with e | e <;> cases e
      exact hg
  · refine ⟨fun x hx => List.mem_singleton.1 hx ▸ h, fun _ _ e => e.elim nofun nofun⟩

/-- The assumption is not empty: a viewer that has read the file on its command line, was told to open another one, and got
the user's choice and then the bytes, all honestly, is a run that the theorem speaks about. -/
example (opts : Options) (bytes : ByteArray) (path : String) :
    let cli : Grant := ⟨"/a.pdf", .cli⟩
    let chosen : Grant := ⟨path, .openDialog⟩
    ∃ s, Reaches s [chosen, cli] ∧
      ∀ s', s' = (update (.reply (.chooser (.granted (.opened path) chosen))) s).1 →
        ∃ granted, Reaches (update (.reply (.file (.read chosen (.ok bytes)))) s').1 granted := by
  intro cli chosen
  have a := Reaches.more chosen (.start opts (.file { grant := cli, bytes }) [cli] fun _ h => h)
  have h (sys) : HonestAnswer [chosen, cli] sys (.reply (.chooser (.granted (.opened path) chosen))) :=
    ⟨fun g hg => List.mem_singleton.1 hg ▸ List.mem_cons_self, fun a g e => by
      rcases e with e | e <;> cases e; exact List.mem_cons_self⟩
  refine ⟨_, a, ?_⟩
  rintro _ rfl
  exact ⟨_, .message _ (.message _ a (h _)) ⟨fun g hg => List.mem_singleton.1 hg ▸
    List.mem_append_left _ List.mem_cons_self, fun _ _ e => e.elim nofun nofun⟩⟩

end LeanPdf.Proofs
