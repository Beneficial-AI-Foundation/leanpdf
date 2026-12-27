import GTK_SPECS_FOR_HUMANS.«Privacy & Security».FileRequests
import LeanPdfGtkProof.Effects

/-!
# What carries out a command names no other files (task 30.20)

Phase 30, Decision D30 (4); `SRC/DOC/gtk-shell-design.md` §9.6. `App.AllOps` cannot say that a path is known because an
operation before has returned it. So here a program is gone through together with what the monitor has given so far
(`Good`), and `onward_good` carries this over to every run, with the program's tasks and anything else in between.
-/

namespace LeanPdf.Shell.Gui.Proof.Policy

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui LeanPdf.Shell.Worker.ClientApp
open LeanPdfSpec (Onward At AboutFiles NoFileRefused HonestCommandLine NamesOnly startAndRead permissionsOfFirst)

/-! ### What the monitor has given -/

/-- Permissions, and paths that may be looked at. -/
structure Know where
  /-- The permissions. -/
  grants : List Grant
  /-- The paths. -/
  names : List String

/-- Nothing is lost. -/
def Know.Le (K L : Know) : Prop := K.grants ⊆ L.grants ∧ K.names ⊆ L.names

/-- What a monitor has given. -/
def known (m : Monitor) : Know := ⟨m.grants, m.metaPaths⟩

/-- After an operation has started. -/
def Know.issued {β : Type} (K : Know) (o : Op β) : Know :=
  ⟨K.grants ++ o.issueMints, K.names ++ (Effect.Event.issue o).metaNames⟩
/-- After it has returned. -/
def Know.returned {β : Type} (K : Know) (o : Op β) (r : β) : Know :=
  ⟨K.grants ++ o.retMints r, K.names ++ (Effect.Event.ret o r).metaNames⟩
/-- After both. -/
def Know.after {β : Type} (K : Know) (o : Op β) (r : β) : Know := (K.issued o).returned o r

variable {K L M : Know} {β : Type}

/-- `Know.Le` for the same. -/
theorem Know.Le.refl (K : Know) : K.Le K := ⟨fun _ h => h, fun _ h => h⟩
/-- `Know.Le` in two steps. -/
theorem Know.Le.trans (h : K.Le L) (k : L.Le M) : K.Le M := ⟨fun _ x => k.1 (h.1 x), fun _ x => k.2 (h.2 x)⟩
/-- An operation takes nothing back. -/
theorem le_after {β : Type} (K : Know) (o : Op β) (r : β) : K.Le (K.after o r) :=
  ⟨fun _ h => List.mem_append_left _ (List.mem_append_left _ h), fun _ h => List.mem_append_left _ (List.mem_append_left _ h)⟩
/-- The same after an operation. -/
theorem after_mono {β : Type} (h : K.Le L) (o : Op β) (r : β) : (K.after o r).Le (L.after o r) := by
  constructor <;> intro x hx <;> simp only [Know.after, Know.issued, Know.returned, List.mem_append] at hx ⊢
  · exact hx.imp (·.imp (@h.1 _) id) id
  · exact hx.imp (·.imp (@h.2 _) id) id
/-- What is known after the start of an operation. -/
theorem known_issued {m : Monitor} (h : K.Le (known m)) (o : Op β) : (K.issued o).Le (known (m.after (.issue o))) :=
  ⟨fun _ x => List.mem_append.2 ((List.mem_append.1 x).imp (@h.1 _) id),
    fun _ x => List.mem_append.2 ((List.mem_append.1 x).imp (@h.2 _) id)⟩
/-- What is known after the end of an operation. -/
theorem known_returned {m : Monitor} (h : K.Le (known m)) (o : Op β) (r : β) :
    (K.returned o r).Le (known (m.after (.ret o r))) :=
  ⟨fun _ x => List.mem_append.2 ((List.mem_append.1 x).imp (@h.1 _) id),
    fun _ x => List.mem_append.2 ((List.mem_append.1 x).imp (@h.2 _) id)⟩
/-- An event takes nothing back. -/
theorem known_after (m : Monitor) (e : Effect.Event) : (known m).Le (known (m.after e)) :=
  ⟨fun _ h => List.mem_append_left _ h, fun _ h => List.mem_append_left _ h⟩

/-! ### Programs -/

/-- The operation names only a file that is known, to write only a writable one. -/
def Known (K : Know) : {β : Type} → Op β → Prop
  | _, .readFile g .. => g ∈ K.grants
  | _, .writeFileAtomic g .. => g ∈ K.grants ∧ g.writable = true
  | _, .query _ p => p ∈ K.names
  | _, .writeFile .. | _, .createDirAll _ | _, .uiSetHandler _ => False
  | _, _ => True

/-- The operation gives the permission for the command line honestly, if this is assumed (`H`). -/
def Fair (H : Prop) : {β : Type} → Op β → β → Prop
  | _, .cliGrant path output => fun g => H → g ∈ (Op.cliGrant path output).issueMints
  | _, _ => fun _ => True

/-- The task that an operation starts satisfies `F`. -/
def TaskIs (F : {γ : Type} → App γ → Prop) : {β : Type} → Op β → Prop
  | _, .fork p _ => F p
  | _, _ => True

/-- Every operation of the program is `Known` when it comes, and at the end `Q` holds; tasks satisfy `F`. -/
def GoodW (H : Prop) (F : {γ : Type} → App γ → Know → Prop) : {α : Type} → App α → Know → (α → Know → Prop) → Prop
  | _, .pure a, K, Q => Q a K
  | _, .bind m f, K, Q => GoodW H F m K fun x L => GoodW H F (f x) L Q
  | _, .op o, K, Q => Known K o ∧ TaskIs (F · K) o ∧ ∀ r, Fair H o r → Q r (K.after o r)
  | _, .throw _, _, _ => True
  | _, .tryCatch m h, K, Q => GoodW H F m K Q ∧ ∀ e, GoodW H F (h e) K Q

/-- The same with tasks that are nested at most `n` deep. -/
def Good (H : Prop) : Nat → {α : Type} → App α → Know → (α → Know → Prop) → Prop
  | 0 => GoodW H fun _ _ => False
  | n + 1 => GoodW H fun p K => Good H n p K fun _ _ => True

variable {H : Prop} {n : Nat} {α : Type}

/-- With more that is known an operation stays `Known`. -/
theorem Known.mono (h : K.Le L) {o : Op β} (k : Known K o) : Known L o := by
  cases o <;> first
    | exact h.1 k
    | exact ⟨h.1 k.1, k.2⟩
    | exact h.2 k
    | exact k

/-- With more that is known, and for a weaker end, a program stays good. -/
theorem goodW_mono {F : {γ : Type} → App γ → Know → Prop} (hF : ∀ {γ : Type} (p : App γ) {K L : Know}, K.Le L → F p K → F p L) :
    {α : Type} → (p : App α) → {K L : Know} → {Q R : α → Know → Prop} → K.Le L → (∀ a K L, K.Le L → Q a K → R a L) →
      GoodW H F p K Q → GoodW H F p L R
  | _, .pure a, _, _, _, _, h, hQ, k => hQ a _ _ h k
  | _, .bind m f, _, _, _, _, h, hQ, k =>
    goodW_mono hF m h (fun x _ _ h k => goodW_mono hF (f x) h hQ k) k
  | _, .op o, _, _, _, _, h, hQ, k =>
    ⟨k.1.mono h, by
      have t := k.2.1
      cases o <;> first | trivial | exact hF _ h t, fun r hr => hQ r _ _ (after_mono h o r) (k.2.2 r hr)⟩
  | _, .throw _, _, _, _, _, _, _, _ => trivial
  | _, .tryCatch m c, _, _, _, _, h, hQ, k =>
    ⟨goodW_mono hF m h hQ k.1, fun e => goodW_mono hF (c e) h hQ (k.2 e)⟩

/-- `goodW_mono` for `Good`. -/
theorem Good.mono (n : Nat) {α : Type} (p : App α) {K L : Know} {Q R : α → Know → Prop} (h : K.Le L)
    (hQ : ∀ a K L, K.Le L → Q a K → R a L) (k : Good H n p K Q) : Good H n p L R := by
  induction n generalizing α K L with
  | zero => exact goodW_mono (fun _ _ _ _ h => h) p h hQ k
  | succ n ih => exact goodW_mono (fun p _ _ h k => ih p h (fun _ _ _ _ h => h) k) p h hQ k

/-- Two programs, one after the other. -/
theorem good_bind {m : App β} {f : β → App α} {Q : α → Know → Prop} (h : Good H n m K fun x L => Good H n (f x) L Q) :
    Good H n (m >>= f) K Q := by cases n <;> exact h
/-- A result. -/
theorem good_pure {a : α} {Q : α → Know → Prop} (h : Q a K) : Good H n (pure a) K Q := by cases n <;> exact h
/-- A program with a handler for errors. -/
theorem good_try {m : App α} {c : IO.Error → App α} {Q : α → Know → Prop} (h : Good H n m K Q) (k : ∀ e, Good H n (c e) K Q) :
    Good H n (App.tryCatch m c) K Q := by cases n <;> exact ⟨h, k⟩
/-- One operation that starts no task. -/
theorem good_op {o : Op α} {Q : α → Know → Prop} (h : Known K o) (t : ∀ F : {γ : Type} → App γ → Prop, TaskIs F o)
    (k : ∀ r, Fair H o r → Q r (K.after o r)) : Good H n (App.perform o) K Q := by cases n <;> exact ⟨h, t _, k⟩
/-- A task. -/
theorem good_task {p : App β} {d : Bool} {Q : Task (Except IO.Error β) → Know → Prop} (h : Good H n p K fun _ _ => True)
    (k : ∀ r L, K.Le L → Q r L) : Good H (n + 1) (App.asTask p d) K Q := ⟨trivial, h, fun r _ => k r _ (le_after ..)⟩

/-! ### Runs -/

/-- What follows a value. -/
def After (H : Prop) (n : Nat) : {α β : Type} → Stack α β → α → Know → Prop
  | _, _, .done, _, _ => True
  | _, _, .bind f k, a, K => Good H n (f a) K (After H n k)
  | _, _, .handle _ k, a, K => After H n k a K

/-- What follows an error. -/
def Caught (H : Prop) (n : Nat) : {α β : Type} → Stack α β → Know → Prop
  | _, _, .done, _ => True
  | _, _, .bind _ k, K => Caught H n k K
  | _, _, .handle h k, K => (∀ e, Good H n (h e) K (After H n k)) ∧ Caught H n k K

/-- What follows stays good with more that is known. -/
theorem After.mono : {α β : Type} → (k : Stack α β) → ∀ a K L, K.Le L → After H n k a K → After H n k a L
  | _, _, .done, _, _, _, _, _ => trivial
  | _, _, .bind f k, a, _, _, h, g => Good.mono n (f a) h (After.mono k) g
  | _, _, .handle _ k, a, _, _, h, g => After.mono k a _ _ h g
/-- The same after an error. -/
theorem Caught.mono : {α β : Type} → (k : Stack α β) → ∀ K L, K.Le L → Caught H n k K → Caught H n k L
  | _, _, .done, _, _, _, _ => trivial
  | _, _, .bind _ k, _, _, h, g => Caught.mono k _ _ h g
  | _, _, .handle c k, _, _, h, g => ⟨fun e => Good.mono n (c e) h (After.mono k) (g.1 e), Caught.mono k _ _ h g.2⟩

/-- A thread that is good when `K` is known. -/
def Fit (H : Prop) (n : Nat) (K : Know) : Thread → Prop
  | .run p k => Good H n p K (After H n k) ∧ Caught H n k K
  | .wait o k => (∀ r, Fair H o r → After H n k r (K.returned o r)) ∧ Caught H n k K

/-- A good thread: some depth of tasks, and some part of what is known, are enough. -/
def Sound (H : Prop) (K : Know) (t : Thread) : Prop := ∃ n L, L.Le K ∧ Fit H n L t

/-- More that is known does no harm. -/
theorem Sound.mono (h : K.Le L) {t : Thread} : Sound H K t → Sound H L t := fun ⟨n, M, hM, f⟩ => ⟨n, M, hM.trans h, f⟩

/-- A silent step. -/
theorem fit_silent {t t' : Thread} (h : Thread.Silent t t') (f : Fit H n K t) : Fit H n K t' := by
  cases h with
  | bind => cases n <;> exact f
  | tryCatch => cases n <;> exact ⟨f.1.1, f.1.2, f.2⟩
  | pureBind => cases n <;> exact f
  | pureHandle => cases n <;> exact ⟨f.1, f.2.2⟩
  | throwBind => cases n <;> exact ⟨trivial, f.2⟩
  | throwHandle _ h k => exact ⟨f.2.1 _, f.2.2⟩

/-- An error in the program. -/
theorem fit_throw {k : Stack α β} (e) (h : Caught H n k K) : Fit H n K (.run (App.throw e) k) := by
  cases n <;> exact ⟨trivial, h⟩

/-- The monitor allows what is known. -/
theorem known_allowed {m : Monitor} (h : K.Le (known m)) {o : Op β} (k : Known K o) (a : AboutFiles o) :
    Policy.check m o = .allow := by
  cases o <;> first
    | exact a.elim
    | exact k.elim
    | skip
  · have : m.canRead _ = true := List.contains_iff_mem.2 (h.1 k)
    simp [Policy.check, Op.fits, Op.toolkit?, Policy.rule, this, Decision.need]
  · rename_i g _ _ _
    have : m.canWrite g = true := by
      unfold Monitor.canWrite
      rw [show m.grants.contains g = true from List.contains_iff_mem.2 (h.1 k.1), k.2]; rfl
    simp [Policy.check, Op.fits, Op.toolkit?, Policy.rule, this, Decision.need]
  · rename_i p
    have : m.metaPaths.contains p = true := List.contains_iff_mem.2 (h.2 k)
    simp only [Policy.check, Op.fits, Op.toolkit?, Policy.rule, this, Decision.need, ite_true]

/-- **Every run of a good program**: no operation about files is refused. -/
theorem onward_good {p : App α} {mon : Monitor} (g : Good H n p (known mon) fun _ _ => True) {c : Effect.Config}
    (hr : Onward (At p mon) c) (hc : H → HonestCommandLine c) :
    (∀ t ∈ c.threads, Sound H (known c.mon) t) ∧ c.handlers = [] ∧ NoFileRefused c := by
  induction hr with
  | refl =>
    refine ⟨fun t ht => ?_, rfl, fun _ _ _ h => (List.not_mem_nil h).elim⟩
    cases List.mem_singleton.1 ht
    exact ⟨n, _, .refl _, g, trivial⟩
  | meanwhile e _ ih =>
    obtain ⟨ht, hh, hn⟩ := ih hc
    exact ⟨fun t h => (ht t h).mono (known_after _ e), hh, hn⟩
  | step _ hs ih =>
    cases hs with
    | silent pre post t t' hs m tr s =>
      obtain ⟨ht, hh, hn⟩ := ih hc
      refine ⟨fun u hu => ?_, hh, hn⟩
      simp only [List.mem_append, List.mem_cons] at hu ht
      rcases hu with hu | rfl | hu
      · exact ht u (.inl hu)
      · obtain ⟨n, L, hL, f⟩ := ht t (.inr (.inl rfl))
        exact ⟨n, L, hL, fit_silent s f⟩
      · exact ht u (.inr (.inr hu))
    | finish pre post t hs m tr _ =>
      obtain ⟨ht, hh, hn⟩ := ih hc
      refine ⟨fun u hu => ht u ?_, hh, hn⟩
      simp only [List.mem_append, List.mem_cons] at hu ⊢
      exact hu.imp id .inr
    | issue pre post o k hs m tr _ =>
      obtain ⟨ht, hh, hn⟩ := ih fun h path out g hg => hc h path out g (List.mem_append_left _ hg)
      obtain ⟨n, L, hL, f⟩ := ht (.run (.op o) k) (List.mem_append_right _ List.mem_cons_self)
      have le := known_after m (.issue o)
      have fo : Known L o ∧ (∀ t ∈ o.spawned, Sound H L t) ∧ ∀ r, Fair H o r → After H n k r (L.after o r) := by
        cases n with
        | zero =>
          refine ⟨f.1.1, fun t h => ?_, f.1.2.2⟩
          have a := f.1.2.1
          cases o <;> first | exact (List.not_mem_nil h).elim | exact a.elim
        | succ n =>
          refine ⟨f.1.1, fun t h => ?_, f.1.2.2⟩
          have a := f.1.2.1
          cases o <;> first
            | exact (List.not_mem_nil h).elim
            | (cases List.mem_singleton.1 h; exact ⟨n, L, .refl _, a, trivial⟩)
      refine ⟨fun u hu => ?_, ?_, fun β q why h => ?_⟩
      · simp only [List.mem_append, List.mem_cons] at hu ht
        rcases hu with (hu | rfl | hu) | hu
        · exact (ht u (.inl hu)).mono le
        · exact ⟨n, L.issued o, known_issued hL o, fo.2.2, Caught.mono k _ _ ⟨fun _ => List.mem_append_left _, fun _ => List.mem_append_left _⟩ f.2⟩
        · exact (ht u (.inr (.inr hu))).mono le
        · exact (fo.2.1 u hu).mono (hL.trans le)
      · have : o.handlers = [] := by
          have a := fo.1
          cases o <;> first | rfl | exact a.elim
        exact (congrArg (hs ++ ·) this).trans ((List.append_nil _).trans hh)
      · rcases List.mem_append.1 h with h | h
        · exact hn _ _ _ h
        · cases List.mem_singleton.1 h
    | refuse pre post o k hs m tr why no =>
      obtain ⟨ht, hh, hn⟩ := ih fun h path out g hg => hc h path out g (List.mem_append_left _ hg)
      obtain ⟨n, L, hL, f⟩ := ht (.run (.op o) k) (List.mem_append_right _ List.mem_cons_self)
      have le := known_after m (.refuse o why)
      have kn : Known L o := by cases n <;> exact f.1.1
      refine ⟨fun u hu => ?_, hh, fun β q why' h => ?_⟩
      · simp only [List.mem_append, List.mem_cons] at hu ht
        rcases hu with hu | rfl | hu
        · exact (ht u (.inl hu)).mono le
        · exact ⟨n, L, hL.trans le, fit_throw _ f.2⟩
        · exact (ht u (.inr (.inr hu))).mono le
      · rcases List.mem_append.1 h with h | h
        · exact hn _ _ _ h
        · cases List.mem_singleton.1 h
          intro a
          cases no.symm.trans (known_allowed hL kn a)
    | ret pre post o k hs m tr r =>
      obtain ⟨ht, hh, hn⟩ := ih fun h path out g hg => hc h path out g (List.mem_append_left _ hg)
      obtain ⟨n, L, hL, f⟩ := ht (.wait o k) (List.mem_append_right _ List.mem_cons_self)
      have le := known_after m (.ret o r)
      have fair : Fair H o r := by
        cases o <;> first
          | trivial
          | exact fun h => hc h _ _ _ (List.mem_append_right _ List.mem_cons_self)
      refine ⟨fun u hu => ?_, hh, fun β q why' h => ?_⟩
      · simp only [List.mem_append, List.mem_cons] at hu ht
        rcases hu with hu | rfl | hu
        · exact (ht u (.inl hu)).mono le
        · refine ⟨n, L.returned o r, known_returned hL o r, ?_, Caught.mono k _ _ ⟨fun _ => List.mem_append_left _, fun _ => List.mem_append_left _⟩ f.2⟩
          have a := f.1 r fair
          cases n <;> exact a
        · exact (ht u (.inr (.inr hu))).mono le
      · rcases List.mem_append.1 h with h | h
        · exact hn _ _ _ h
        · cases List.mem_singleton.1 h
    | fail pre post o k hs m tr e =>
      obtain ⟨ht, hh, hn⟩ := ih fun h path out g hg => hc h path out g (List.mem_append_left _ hg)
      obtain ⟨n, L, hL, f⟩ := ht (.wait o k) (List.mem_append_right _ List.mem_cons_self)
      have le := known_after m (.fail o e)
      refine ⟨fun u hu => ?_, hh, fun β q why' h => ?_⟩
      · simp only [List.mem_append, List.mem_cons] at hu ht
        rcases hu with hu | rfl | hu
        · exact (ht u (.inl hu)).mono le
        · exact ⟨n, L, hL.trans le, fit_throw _ f.2⟩
        · exact (ht u (.inr (.inr hu))).mono le
      · rcases List.mem_append.1 h with h | h
        · exact hn _ _ _ h
        · cases List.mem_singleton.1 h
    | callback ts hs m tr h args hm =>
      obtain ⟨-, hh, -⟩ := ih fun h path out g hg => hc h path out g (List.mem_append_left _ hg)
      dsimp only at hh
      rw [hh] at hm
      exact (List.not_mem_nil hm).elim

/-! ### Programs that have nothing to do with files -/

/-- Neither about files nor the command line, and no handler; so are the tasks, nested at most `n` deep. -/
def Elsewhere : Nat → OpPred
  | 0, _, o => match o with
    | .fork .. | .readFile .. | .writeFile .. | .writeFileAtomic .. | .createDirAll _ | .query .. | .cliGrant ..
    | .uiSetHandler _ => False
    | _ => True
  | n + 1, _, o => match o with
    | .fork p _ => p.AllOps (Elsewhere n)
    | .readFile .. | .writeFile .. | .writeFileAtomic .. | .createDirAll _ | .query .. | .cliGrant ..
    | .uiSetHandler _ => False
    | _ => True

instance : ForWorker Elsewhere where
  op {n _ o} h := by cases n <;> cases o <;> first | trivial | cases h
  fork h := h

/-- The end `Q` stays true with more that is known, whatever the result. -/
def Up (K : Know) (Q : α → Know → Prop) : Prop := ∀ a L, K.Le L → Q a L

/-- Such a program is good, if its tasks are. -/
theorem goElse {F : {γ : Type} → App γ → Know → Prop}
    (hF : ∀ {γ : Type} {p : App γ} {d : Bool} {K : Know}, Elsewhere n _ (.fork p d) → F p K) :
    {α : Type} → (p : App α) → {K : Know} → {Q : α → Know → Prop} → p.AllOps (Elsewhere n) → Up K Q → GoodW H F p K Q
  | _, .pure a, _, _, _, hQ => hQ a _ (.refl _)
  | _, .bind m f, _, _, h, hQ => goElse hF m h.1 fun a _ le => goElse hF (f a) (h.2 a) fun b M l => hQ b M (le.trans l)
  | _, .op o, _, _, h, hQ => by
    refine ⟨?_, ?_, fun r _ => hQ r _ (le_after ..)⟩
    · cases n <;> cases o <;> first | trivial | exact h.elim
    · cases o <;> first | trivial | exact hF h
  | _, .throw _, _, _, _, _ => trivial
  | _, .tryCatch m c, _, _, h, hQ => ⟨goElse hF m h.1 hQ, fun e => goElse hF (c e) (h.2 e) hQ⟩
/-- Such a program is good. -/
theorem else_good (n : Nat) {α : Type} (p : App α) {K : Know} {Q : α → Know → Prop} (h : p.AllOps (Elsewhere n))
    (hQ : Up K Q) : Good H n p K Q := by
  induction n generalizing α K with
  | zero =>
    have go : ∀ {α : Type} (p : App α) {K : Know} {Q : α → Know → Prop}, p.AllOps (Elsewhere 0) → Up K Q →
        GoodW H (fun _ _ => False) p K Q := by
      intro α p
      exact goElse (n := 0) (F := fun _ _ => False) (fun h => h.elim) p
    exact go p h hQ
  | succ n ih => exact goElse (n := n + 1) (fun h => ih _ h fun _ _ _ => trivial) p h hQ

/-! ### The effects -/

/-- What a program for files needs: the permission, its path and its folder. -/
def Has (K : Know) (g : Grant) : Prop := g ∈ K.grants ∧ g.path ∈ K.names ∧ parentOf g.path ∈ K.names

/-- An operation that is not about files, and is no task. -/
def elseOp {β : Type} : Op β → Bool
  | .fork .. | .readFile .. | .writeFile .. | .writeFileAtomic .. | .createDirAll _ | .query .. | .cliGrant ..
  | .uiSetHandler _ => false
  | _ => true
/-- Such an operation is allowed. -/
theorem else_op {o : Op β} (h : elseOp o = true) : (App.op o).AllOps (Elsewhere n) := by
  change Elsewhere n β o
  cases n <;> cases o <;> first | trivial | cases h

/-- Goes through a program that has nothing to do with files. -/
syntax "elsewhere" ("[" term,* "]")? : tactic
macro_rules
  | `(tactic| elsewhere) => `(tactic| elsewhere [])
  | `(tactic| elsewhere [$ts,*]) => `(tactic| (all_ops [$ts,*]; all_goals exact else_op (by rfl)))

/-- One operation about a path or a file. -/
theorem file_op {o : Op α} {Q : α → Know → Prop} (h : Known K o) (t : ∀ F : {γ : Type} → App γ → Prop, TaskIs F o)
    (hQ : Up K Q) : Good H n (App.perform o) K Q := good_op h t fun r _ => hQ r _ (le_after ..)

/-- After an operation the end is still to come. -/
theorem Up.of (h : K.Le L) {Q : α → Know → Prop} (hQ : Up K Q) : Up L Q := fun a M k => hQ a M (h.trans k)

/-- A program whose result is changed. -/
theorem good_map {m : App β} {f : β → α} {Q : α → Know → Prop} (h : Good H n m K fun x L => Q (f x) L) :
    Good H n (f <$> m) K Q := good_bind (by cases n <;> exact h)
/-- A path stays known. -/
theorem name_le {p : String} (h : K.Le L) (k : p ∈ K.names) : p ∈ L.names := h.2 k
/-- A permission stays given. -/
theorem grant_le {g : Grant} (h : K.Le L) (k : g ∈ K.grants) : g ∈ L.grants := h.1 k
/-- The full name that the system says is known then, and so is its folder. -/
theorem good_real {p : String} {Q : String → Know → Prop} (h : p ∈ K.names)
    (k : ∀ r L, K.Le L → r ∈ L.names → parentOf r ∈ L.names → Q r L) : Good H n (App.perform (.query .realPath p)) K Q :=
  good_op h (fun _ => trivial) fun r _ => k r _ (le_after ..) (List.mem_append_right _ List.mem_cons_self)
    (List.mem_append_right _ (List.mem_cons_of_mem _ List.mem_cons_self))
/-- What a look at a path needs. -/
theorem known_query {q p} (h : p ∈ K.names) : Known K (.query q p) := h
/-- What reading needs. -/
theorem known_read {g c m} (h : g ∈ K.grants) : Known K (.readFile g c m) := h
/-- What writing needs. -/
theorem known_write {g b k r} (h : g ∈ K.grants) (w : g.writable = true) : Known K (.writeFileAtomic g b k r) := ⟨h, w⟩

/-- The end with more that is known. -/
theorem up_at {Q : α → Know → Prop} (h : Up K Q) {a : α} (le : K.Le L) : Q a L := h a L le

/-- Goes through a program about files; that the end `Q` stays true is in the context as `hQ`. -/
macro "goes" hQ:term : tactic => `(tactic|
  repeat' first
    | with_reducible assumption
    | with_reducible exact Know.Le.refl _
    | with_reducible refine good_bind ?_
    | with_reducible refine good_map ?_
    | with_reducible refine good_pure ?_
    | with_reducible refine good_try ?_ fun _ => ?_
    | with_reducible refine up_at $hQ ?_
    | with_reducible refine Know.Le.trans ?_ (by assumption)
    | with_reducible refine name_le (by assumption) ?_
    | with_reducible refine grant_le (by assumption) ?_
    | refine good_real ?_ fun _ _ _ _ _ => ?_
    | refine file_op (known_query ?_) (fun _ => trivial) fun _ _ _ => ?_
    | refine file_op (known_read ?_) (fun _ => trivial) fun _ _ _ => ?_
    | refine file_op (known_write ?_ ?_) (fun _ => trivial) fun _ _ _ => ?_
    | refine file_op (o := .getEnv _) trivial (fun _ => trivial) fun _ _ _ => ?_
    | refine good_pure ?_
    | split
    | dsimp only)

/-- `Exec.read`. -/
theorem x_read {g : Grant} (h : g ∈ K.grants) (cap) {Q : _ → Know → Prop} (hQ : Up K Q) : Good H n (Exec.read g cap) K Q := by
  unfold Exec.read; goes hQ
/-- `Save.diskStateApp`. -/
theorem x_disk {g : Grant} (h : g ∈ K.grants) (b) {Q : _ → Know → Prop} (hQ : Up K Q) :
    Good H n (Save.diskStateApp b g) K Q := by unfold Save.diskStateApp; goes hQ
/-- `Exec.write`. -/
theorem x_write {g : Grant} (h : Has K g) (w : g.writable = true) (b before) {Q : _ → Know → Prop} (hQ : Up K Q) :
    Good H n (Exec.write g b before) K Q := by
  obtain ⟨h1, h2, h3⟩ := h
  unfold Exec.write Save.writeAtomicApp Save.diskStateApp; goes hQ
/-- `Exec.look`. -/
theorem x_look {p : String} (h : p ∈ K.names) (d : parentOf p ∈ K.names) {Q : _ → Know → Prop} (hQ : Up K Q) :
    Good H n (Exec.look p) K Q := by unfold Exec.look; goes hQ

/-- `Exec.look` at several paths. -/
theorem x_looks (paths : List String) (h : ∀ p ∈ paths, p ∈ K.names ∧ parentOf p ∈ K.names) {Q : _ → Know → Prop}
    (hQ : Up K Q) : Good H n (paths.mapM fun p => do return (p, ← Exec.look p)) K Q := by
  have loop (l : List String) (done) (L) (le : K.Le L) (hl : ∀ p ∈ l, p ∈ K.names ∧ parentOf p ∈ K.names) :
      Good H n (List.mapM.loop (fun p => do return (p, ← Exec.look p)) l done : App (List (String × Target))) L Q := by
    induction l generalizing done L with
    | nil => exact good_pure (hQ _ _ le)
    | cons p l ih =>
      have hp := hl p List.mem_cons_self
      exact good_bind (good_bind (x_look (le.2 hp.1) (le.2 hp.2) fun a M le' =>
        good_pure (ih _ M (le.trans le') fun q hq => hl q (List.mem_cons_of_mem _ hq))))
  exact loop paths [] K (.refl _) h

/-- `Exec.startFolder`. -/
theorem x_folder (w s : Bool) (dir : Option String) (h : ∀ d, dir = some d → d ∈ K.names) {Q : _ → Know → Prop}
    (hQ : Up K Q) : Good H n (Exec.startFolder w s dir) K Q := by
  unfold Exec.startFolder App.getEnv
  cases dir with
  | none => dsimp only [Option.elim]; goes hQ
  | some d =>
    have hd := h d rfl
    dsimp only [Option.elim]
    goes hQ

/-- The rest of a program has nothing to do with files. -/
theorem good_rest {m : App α} {f : α → App β} {Q : β → Know → Prop} (hm : ∀ {R : α → Know → Prop}, Up K R → Good H n m K R)
    (hf : ∀ a, (f a).AllOps (Elsewhere n)) (hQ : Up K Q) : Good H n (m >>= f) K Q :=
  good_bind (hm fun a _ le => else_good n _ (hf a) (hQ.of le))

/-- `Exec.forChooser` of `Exec.begin`. -/
theorem x_begin (k p) (w s : Bool) (dir : Option String) (h : ∀ d, dir = some d → d ∈ K.names) {Q : _ → Know → Prop}
    (hQ : Up K Q) : Good H n (Exec.forChooser k p (Exec.begin k w s dir)) K Q := by
  unfold Exec.forChooser Exec.begin
  refine good_try (good_rest (fun hR => x_folder w s dir h hR) (fun a => ?_) hQ) fun _ => good_pure (hQ _ _ (.refl _))
  unfold Exec.list
  elsewhere

/-- An operation in a task of the desk. -/
theorem x_run (d : Exec.Desk) {p : App FileReply} (h : ∀ {R : FileReply → Know → Prop}, Up K R → Good H n p K R)
    {Q : _ → Know → Prop} (hQ : Up K Q) : Good H (n + 1) (d.run p) K Q := by
  unfold Exec.Desk.run
  exact good_bind (good_task (good_bind (h fun _ _ _ => good_pure trivial)) fun r L le =>
    file_op trivial (fun _ => trivial) fun a _ le' => hQ a _ (le.trans le'))

/-- An operation of the chooser, after those before it. -/
theorem x_turn (d : Exec.Desk) {p : App ChooserReply}
    (h : ∀ {L} {R : ChooserReply → Know → Prop}, K.Le L → Up L R → Good H n p L R) {Q : _ → Know → Prop} (hQ : Up K Q) :
    Good H (n + 1) (d.inTurn p) K Q := by
  unfold Exec.Desk.inTurn
  refine good_bind (file_op trivial (fun _ => trivial) fun before L le => good_bind (good_task ?_ fun t L' le' => ?_))
  · dsimp only
    split
    · refine good_bind (good_bind (file_op trivial (fun _ => trivial) fun _ _ l => good_pure ?_))
      exact good_bind (h (le.trans l) fun _ _ _ => good_pure trivial)
    · exact good_bind (h le fun _ _ _ => good_pure trivial)
  · exact good_bind (file_op trivial (fun _ => trivial) fun _ _ l => file_op trivial (fun _ => trivial) fun a _ l' =>
      hQ a _ (((le.trans le').trans l).trans l'))

/-- **An effect that names only files that are known.** -/
theorem x_effect (s : Gui.Session) (fx : Fx) (all : ∀ g ∈ K.grants, Has K g) (h : NamesOnly K.grants fx) :
    Good H 2 (s.effect fx) K fun _ _ => True := by
  unfold Gui.Session.effect
  have up {α : Type} {K} : Up K fun (_ : α) (_ : Know) => True := fun _ _ _ => trivial
  refine good_try ?_ fun e => else_good _ _ (by unfold complain; elsewhere) up
  cases fx with
  | work f => exact else_good 2 _ (work_ops (n := 0) s f) up
  | log f => exact else_good _ _ (by change (Exec.log f).AllOps _; unfold Exec.log; elsewhere) up
  | link f => exact else_good _ _ (by change (Exec.link s.desk f).AllOps _; unfold Exec.link Exec.tell; elsewhere) up
  | file f =>
    change Good H 2 (Exec.file s.desk f) K _
    unfold Exec.file
    cases f with
    | collect => exact else_good _ _ (by unfold Exec.Desk.collect; elsewhere) up
    | read g cap =>
      exact good_bind (x_run _ (fun hR => good_bind (x_read h cap fun a _ l => good_pure (hR _ _ l))) fun _ _ _ => good_pure trivial)
    | compare b g =>
      exact good_bind (x_run _ (fun hR => good_bind (x_disk h b fun a _ l => good_pure (hR _ _ l))) fun _ _ _ => good_pure trivial)
    | write g b f =>
      exact good_bind (x_run _ (fun hR => good_bind (x_write (all g h.1) h.2 b f fun a _ l => good_pure (hR _ _ l)))
        fun _ _ _ => good_pure trivial)
    | probe paths =>
      refine good_bind (x_run _ (fun hR => good_bind (x_looks paths (fun p hp => ?_) fun a _ l => good_pure (hR _ _ l)))
        fun _ _ _ => good_pure trivial)
      obtain ⟨g, hg, rfl⟩ := h p hp
      exact (all g hg).2
    | prepare e t => exact else_good _ _ (by unfold Exec.Desk.run Exec.prepare Exec.date Save.seedApp; elsewhere) up
    | check b st pl =>
      exact else_good _ _ (by unfold Exec.Desk.run; elsewhere [strictCheck_ops]) up
  | chooser f =>
    change Good H 2 (Exec.chooser s.desk f) K _
    unfold Exec.chooser
    cases f with
    | start k save dir =>
      refine good_bind (x_turn _ (fun le hR => x_begin k _ _ _ dir (fun d e => le.2 ?_) hR) fun _ _ _ => good_pure trivial)
      subst e
      obtain ⟨g, hg, rfl⟩ := h
      exact (all g hg).2.2
    | list k p => exact else_good _ _ (by unfold Exec.Desk.inTurn Exec.forChooser Exec.list; elsewhere) up
    | stop => exact else_good _ _ (by unfold Exec.Desk.inTurn; elsewhere) up
    | answer a => exact else_good _ _ (by unfold Exec.tell; elsewhere) up

/-! ### The start -/

/-- `Gui.readFile`: the permission that it returns is given. -/
theorem x_readFile (file : String) {Q : Except String (Grant × ByteArray) → Know → Prop}
    (h : ∀ L, K.Le L → (∀ g b, g ∈ L.grants → Q (.ok (g, b)) L) ∧ ∀ e, Q (.error e) L) :
    Good True n (Gui.readFile file) K Q := by
  unfold Gui.readFile
  refine good_try (good_bind (good_op trivial (fun _ => trivial) fun g hg => ?_)) fun e => good_pure ((h _ (.refl _)).2 _)
  have hg := hg trivial
  have le := le_after K (.cliGrant file false) g
  have a : g ∈ (K.after (.cliGrant file false) g).grants := List.mem_append_left _ (List.mem_append_right _ hg)
  have b : g.path ∈ (K.after (.cliGrant file false) g).names := by
    refine List.mem_append_left _ (List.mem_append_right _ ?_)
    exact List.mem_flatMap.2 ⟨g.path, List.mem_append_left _ (List.mem_map_of_mem hg), List.mem_cons_self⟩
  generalize K.after (.cliGrant file false) g = L at le a b
  refine good_bind (file_op (known_query b) (fun _ => trivial) fun _ L1 l1 => ?_)
  refine good_bind (file_op (known_query (l1.2 b)) (fun _ => trivial) fun _ L2 l2 => ?_)
  split
  · exact good_pure ((h _ ((le.trans l1).trans l2)).2 _)
  · refine good_bind (file_op (known_read ((l1.trans l2).1 a)) (fun _ => trivial) fun _ L3 l3 => ?_)
    have k := h _ (((le.trans l1).trans l2).trans l3)
    split
    · exact good_pure (k.1 _ _ (((l1.trans l2).trans l3).1 a))
    · exact good_pure (k.2 _)

/-- A part of the start that has nothing to do with files, and what follows it. -/
theorem good_then {m : App β} {f : β → App α} {Q : α → Know → Prop} (hm : m.AllOps (Elsewhere n))
    (hf : ∀ a L, K.Le L → Good H n (f a) L Q) : Good H n (m >>= f) K Q := good_bind (else_good n m hm hf)

/-- **The start of the viewer**: the permissions that it hands over are given. -/
theorem x_start (args setup) : Good True 2 (Gui.start args setup) K fun r L =>
    ∀ ready, r = .ok ready → ∀ g ∈ permissionsOfFirst ready.first, g ∈ L.grants := by
  have no {L : Know} {c : UInt32} : ∀ ready, (Except.error c : Except UInt32 Ready) = .ok ready →
      ∀ g ∈ permissionsOfFirst ready.first, g ∈ L.grants := fun _ h => nomatch h
  unfold Gui.start
  repeat' first
    | refine good_pure (Q := fun r L => ∀ ready, r = .ok ready → ∀ g ∈ permissionsOfFirst ready.first, g ∈ L.grants) ?_
    | exact no
    | refine good_bind (x_readFile _ fun _ _ => ⟨fun _ _ _ => ?_, fun _ => ?_⟩)
    | with_reducible refine good_bind (good_pure ?_)
    | (refine good_then ?_ ?_
       focus
         elsewhere [workerStart_ops, fonts_ops, size_ops, desk_ops, setDocument_ops, submit_ops]
         done
       intro _ _ _)
    | split
    | dsimp only
  all_goals
    intro ready e g hg
    cases e
    first
      | exact (List.not_mem_nil hg).elim
      | (cases List.mem_singleton.1 hg
         repeat' first
           | with_reducible assumption
           | with_reducible refine grant_le (by assumption) ?_)

/-- The start, and the reading after it. -/
theorem x_startAndRead (args setup cap) : Good True 2 (startAndRead args setup cap) K fun _ _ => True := by
  unfold startAndRead
  refine good_bind (Good.mono 2 _ (.refl _) (fun r L M le h => ?_) (x_start args setup))
  cases r with
  | error => exact good_pure (Q := fun _ _ => True) trivial
  | ok ready =>
    have h := h ready rfl
    dsimp only
    refine good_bind (Good.mono 2 _ (.refl _) (Q := fun _ _ => True) (fun _ _ _ _ _ => good_pure (Q := fun _ _ => True) trivial) ?_)
    have h : ∀ g ∈ permissionsOfFirst ready.first, g ∈ M.grants := fun g hg => le.1 (h g hg)
    clear le
    generalize permissionsOfFirst ready.first = l at h
    induction l generalizing M with
    | nil => exact good_pure (Q := fun _ _ => True) trivial
    | cons g l ih =>
      rw [List.forIn_cons]
      refine good_bind (good_bind (good_map (file_op (o := .readFile g cap .inputBytes) (h g List.mem_cons_self)
        (fun _ => trivial) fun _ N l => good_pure ?_)))
      exact (ih N fun x hx => l.1 (h x (List.mem_cons_of_mem _ hx)))

end LeanPdf.Shell.Gui.Proof.Policy
