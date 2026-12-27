import LeanPdfGtkProof.PolicyAreas

/-!
# The files area names only permissions that it holds (task 30.20)

Phase 30, Decision D30 (4); `SRC/DOC/gtk-shell-design.md` §9. `K` are the grants that the monitor has given. **The
invariant** (`Held`): every grant in the files' part of the state is one of `K`, and one that may be written through is
writable where the part says that writing is allowed. Every step of the area keeps it, asks only for operations that
name such a grant (`May`) and sends only messages that do (`Honest`).
-/

namespace LeanPdf.Shell.Gui.Proof.Policy

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui Files

variable {K : Grant → Prop}

/-- A file that was dropped, or handed over by macOS, and that the user still wants to open, has its grant. -/
def ThenOk (K : Grant → Prop) : Then → Prop
  | .dropped path _ => K ⟨path, .drop⟩
  | .handed path _ => K ⟨path, .handed⟩
  | _ => True

/-- The message names only grants of `K`. -/
def Honest (K : Grant → Prop) : Gui.Msg → Prop
  | .files (.goOn next) => ThenOk K next
  | .files (.done (.read g _)) | .reply (.file (.read g _)) => K g
  | .files (.chooserDone (.granted a g)) | .reply (.chooser (.granted a g)) => K g ∧ g ∈ a.mints
  | .files (.panel _ (.chosen path save)) => K (systemGrant path save)
  | .files (.openedOutside path) => K ⟨path, .handed⟩
  | .files (.dropped _) => False
  | _ => True

/-- The operation names only grants of `K`, and one to write only a writable one. -/
def MayFx (K : Grant → Prop) : Fx → Prop
  | .file (.read g _) | .file (.compare _ g) => K g
  | .file (.write g ..) => K g ∧ g.writable = true
  | .file (.probe paths) => ∀ p ∈ paths, ∃ g, K g ∧ g.path = p
  | .chooser (.start _ _ dir) => ∀ d, dir = some d → ∃ g, K g ∧ folderOf g.path = d
  | .chooser (.answer (.overwrite g)) => K g
  | _ => True

/-- The command asks only for what `MayFx` allows, and a message that it brings later is `Honest`. -/
def May (K : Grant → Prop) : Gui.Cmd → Prop
  | .app fx => MayFx K fx
  | .after _ m => Honest K m
  | .task t => Honest K (t.run ())
  | .clipboardRead k => ∀ t, Honest K (k t)
  | _ => True

/-- What the job holds. -/
structure JobOk (K : Grant → Prop) (j : Job) : Prop where
  /-- Its target. -/
  target : ∀ g, j.target = some g → K g
  /-- If writing is allowed, the target is writable. -/
  allowed : j.allowed = true → ∀ g, j.target = some g → g.writable = true
  /-- While the target of anything but Save is looked at, it is writable too: then it is the user's own choice. -/
  probing : j.stage = .probing → j.purpose ≠ .save → ∀ g, j.target = some g → g.writable = true
  /-- While it is written, it is writable. -/
  writing : j.stage = .writing → ∀ g, j.target = some g → g.writable = true
  /-- The files that are looked at: dropped, or handed over by macOS. -/
  looking : ∀ paths h, j.stage = .looking paths h →
    (h = false → ∀ p ∈ candidates paths, K ⟨p, .drop⟩) ∧ (h = true → ∀ p ∈ paths, K ⟨p, .handed⟩)
  /-- What follows. -/
  next : ∀ n, j.next = some n → ThenOk K n

/-- What a question names. -/
def QuestionOk (K : Grant → Prop) : Question → Prop
  | .unsaved next => ThenOk K next
  | .overwrite g _ | .replace g | .changed g _ => K g

/-- **The invariant**: the files' part of the state holds only grants of `K`. -/
structure Held (K : Grant → Prop) (f : Part) : Prop where
  /-- The one of the open document. -/
  grant : ∀ g, f.grant = some g → K g
  /-- The one of the document that is being opened, and what follows it. -/
  opening : ∀ o, f.opening = some o → K o.grant ∧ ∀ n, o.after.next = some n → ThenOk K n
  /-- The files that were written. -/
  own : ∀ g ∈ f.own, K g ∧ g.writable = true
  /-- What is under way. -/
  job : ∀ j, f.job = some j → JobOk K j
  /-- The question on screen. -/
  question : ∀ q, f.question = some q → QuestionOk K q
  /-- The files that macOS handed over and that wait. -/
  handed : ∀ p ∈ f.handed, K ⟨p, .handed⟩

/-- A step of the area keeps the invariant, and what follows from it names only grants of `K`. -/
structure Fine (K : Grant → Prop) (r : Step Part) : Prop where
  /-- The part. -/
  part : Held K r.part
  /-- The commands. -/
  cmds : ∀ c ∈ r.cmds, May K c
  /-- The messages. -/
  send : ∀ m ∈ r.send, Honest K m

/-! ### More grants -/

variable {L : Grant → Prop}

/-- With more grants a wish stays allowed. -/
theorem ThenOk.mono (h : ∀ g, K g → L g) {n : Then} (k : ThenOk K n) : ThenOk L n := by
  cases n <;> first | exact h _ k | trivial
/-- With more grants the job's stay. -/
theorem JobOk.mono (h : ∀ g, K g → L g) {j : Job} (k : JobOk K j) : JobOk L j :=
  ⟨fun g e => h g (k.target g e), k.allowed, k.probing, k.writing, fun ps b e =>
    ⟨fun c p m => h _ ((k.looking ps b e).1 c p m), fun c p m => h _ ((k.looking ps b e).2 c p m)⟩,
    fun n e => (k.next n e).mono h⟩
/-- **With more grants the invariant stays.** -/
theorem Held.mono (h : ∀ g, K g → L g) {f : Part} (k : Held K f) : Held L f :=
  ⟨fun g e => h g (k.grant g e), fun o e => ⟨h _ (k.opening o e).1, fun n m => ((k.opening o e).2 n m).mono h⟩,
    fun g m => ⟨h g (k.own g m).1, (k.own g m).2⟩, fun j e => (k.job j e).mono h, fun q e => by
      have := k.question q e
      cases q <;> first | exact h _ this | exact ThenOk.mono h this, fun p m => h _ (k.handed p m)⟩

/-! ### Quiet things name nothing -/

/-- Nothing holds of what is not there. -/
theorem none_all {α : Type} {P : α → Prop} : ∀ x, none = some x → P x := by nofun
/-- A quiet message is `Honest`. -/
theorem honest_quiet {m : Gui.Msg} (h : quiet m = true) : Honest K m := by
  cases m with
  | files m => cases m with
    | goOn n => cases n <;> first | trivial | cases h
    | done | chooserDone | panel | dropped | openedOutside => cases h
    | _ => trivial
  | reply => cases h
  | _ => trivial
/-- A command that is `cmdOk` may be given. -/
theorem may_ok {c : Gui.Cmd} (h : cmdOk c) : May K c := by
  cases c with
  | app fx => cases fx <;> first | exact trivial | cases h
  | after _ m => exact honest_quiet h
  | task t => exact honest_quiet h
  | clipboardRead k => exact fun t => honest_quiet (h t)
  | _ => trivial

/-! ### Parts -/

/-- Without a job and a question. -/
theorem Held.rest {f : Part} (h : Held K f) : Held K f.rest :=
  ⟨h.grant, h.opening, h.own, (fun _ e => nomatch e), (fun _ e => nomatch e), h.handed⟩
/-- The job waits. -/
theorem Held.wait {f : Part} (h : Held K f) {j : Job} {st b} (k : JobOk K { j with stage := st }) :
    Held K (f.wait j st b) :=
  ⟨h.grant, h.opening, h.own, fun _ e => Option.some.inj e ▸ k, (fun _ e => nomatch e), h.handed⟩
/-- A part that differs only in what holds no grant. -/
theorem Held.same {f f' : Part} (h : Held K f) (g : f'.grant = f.grant) (o : f'.opening = f.opening) (w : f'.own = f.own)
    (j : f'.job = f.job) (q : f'.question = f.question) (n : f'.handed = f.handed := by rfl) : Held K f' :=
  ⟨g ▸ h.grant, o ▸ h.opening, w ▸ h.own, j ▸ h.job, q ▸ h.question, n ▸ h.handed⟩
/-- Another stage that looks at nothing. -/
theorem JobOk.at {j j' : Job} (h : JobOk K j) (t : j'.target = j.target) (a : j'.allowed = true → j.allowed = true)
    (n : j'.next = j.next) (p : j'.stage ≠ .probing) (w : j'.stage ≠ .writing)
    (l : ∀ ps b, j'.stage ≠ .looking ps b) : JobOk K j' :=
  ⟨t ▸ h.target, fun x => t ▸ h.allowed (a x), fun e => (p e).elim, fun e => (w e).elim, fun ps b e => (l ps b e).elim, n ▸ h.next⟩
/-- A job without a target. -/
theorem jobOk_none {j : Job} (t : j.target = none) (n : ∀ m, j.next = some m → ThenOk K m)
    (l : ∀ ps b, j.stage ≠ .looking ps b) : JobOk K j :=
  ⟨fun g e => by simp [t] at e, fun _ g e => by simp [t] at e, fun _ _ g e => by simp [t] at e,
    fun _ g e => by simp [t] at e, fun ps b e => (l ps b e).elim, n⟩

/-- A list with one element. -/
theorem all_one {α : Type} {P : α → Prop} {a : α} (h : P a) : ∀ x ∈ [a], P x := fun _ e => List.mem_singleton.1 e ▸ h
/-- A list without one. -/
theorem all_nil {α : Type} {P : α → Prop} : ∀ x ∈ ([] : List α), P x := fun _ e => (List.not_mem_nil e).elim
/-- One more. -/
theorem all_cons {α : Type} {P : α → Prop} {a : α} {l : List α} (h : P a) (t : ∀ x ∈ l, P x) : ∀ x ∈ a :: l, P x :=
  fun _ e => (List.mem_cons.1 e).elim (fun e => e ▸ h) (t _)
/-- Two lists. -/
theorem all_append {α : Type} {P : α → Prop} {l l' : List α} (h : ∀ x ∈ l, P x) (t : ∀ x ∈ l', P x) : ∀ x ∈ l ++ l', P x :=
  fun _ e => (List.mem_append.1 e).elim (h _) (t _)

/-! ### The steps -/

/-- Nothing but the part changes. -/
theorem fine_same {f : Part} (h : Held K f) : Fine K (.same f) := ⟨h, all_nil, all_nil⟩
/-- The user is told something. -/
theorem fine_say {f : Part} (h : Held K f) (t) : Fine K (.say f t) := ⟨h, all_nil, all_one trivial⟩
/-- `closing` only ends the chooser. -/
theorem p_closing (f : Part) : ∀ c ∈ closing f, May K c := by
  unfold closing; split
  · exact all_one trivial
  · exact all_nil
/-- `fail` holds nothing more. -/
theorem p_fail {f : Part} (h : Held K f) (t) : Fine K (fail f t) := ⟨h.rest, p_closing f, all_one trivial⟩
/-- `cannot` holds nothing more. -/
theorem p_cannot {f : Part} (h : Held K f) (j w) : Fine K (cannot f j w) := p_fail h _
/-- `cancelled` holds nothing more. -/
theorem p_cancelled {f : Part} (h : Held K f) : Fine K (cancelled f) := by
  unfold cancelled; split
  · exact fine_same h.rest
  · exact p_fail h _
/-- `leave` keeps only the files that were written, and those from outside that wait. -/
theorem p_leave {f : Part} (h : Held K f) : Fine K (leave f) := by
  unfold leave
  exact ⟨⟨none_all, none_all, h.own, none_all, none_all, h.handed⟩, all_nil, all_cons trivial (all_one trivial)⟩
/-- `Files.start` takes over the grant of the new document. -/
theorem p_start {f : Part} (h : Held K f) {o : Opening} (g : K o.grant) (n : ∀ n, o.after.next = some n → ThenOk K n) :
    Fine K (Files.start f o) := by
  unfold Files.start
  by_cases v : o.after.keepView = true
  · simp only [v, ite_true]
    have k := h.rest
    exact ⟨⟨k.grant, fun _ e => Option.some.inj e ▸ ⟨g, n⟩, k.own, k.job, k.question, k.handed⟩, all_nil,
      all_append (all_one trivial) (all_cons trivial (all_one trivial))⟩
  · simp only [v]
    have l := p_leave h
    exact ⟨⟨l.part.grant, fun _ e => Option.some.inj e ▸ ⟨g, n⟩, l.part.own, l.part.job, l.part.question, l.part.handed⟩, all_nil,
      all_append l.send (all_cons trivial (all_one trivial))⟩
/-- `chooseHere` starts in the folder of a file that the viewer has, or at home. -/
theorem p_chooseHere (s) {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) (c) {dir : Option String}
    (d : ∀ x, dir = some x → ∃ g, K g ∧ folderOf g.path = x) : Fine K (chooseHere s f j c dir) := by
  unfold chooseHere
  refine ⟨(h.wait (j := j) (st := .choosing) (b := none) (k.at rfl id rfl (by nofun) (by nofun) (by nofun))).same rfl rfl rfl rfl rfl, all_cons (fun x e => ?_) (all_one trivial), all_one trivial⟩
  cases dir with
  | some y => exact d x e
  | none =>
    obtain ⟨g, hg, rfl⟩ := Option.map_eq_some_iff.1 e
    exact ⟨g, h.grant g hg, rfl⟩
/-- `choosePanel` names nothing. -/
theorem p_choosePanel {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) (c a) : Fine K (choosePanel f j c a) :=
  ⟨h.wait (k.at rfl id rfl (by nofun) (by nofun) (by nofun)), all_cons trivial (all_one trivial), all_cons trivial (all_one trivial)⟩
/-- `choose` is one of the two. -/
theorem p_choose (s) {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) (c) {dir : Option String}
    (d : ∀ x, dir = some x → ∃ g, K g ∧ folderOf g.path = x) : Fine K (choose s f j c dir) := by
  unfold choose
  cases s.action with
  | none => exact p_chooseHere s h k _ d
  | some act =>
    dsimp only
    generalize (s.opts.systemFiles && _) = b
    cases b
    · exact p_chooseHere s h k _ d
    · exact p_choosePanel h k ..
/-- `Files.readFile` reads through the grant it gets. -/
theorem p_readFile {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) {g} (kg : K g) : Fine K (Files.readFile f j g) :=
  ⟨h.wait ⟨fun _ e => Option.some.inj e ▸ kg, nofun, nofun, nofun, nofun, k.next⟩, all_one kg, all_nil⟩
/-- `Files.ask` holds what the question names. -/
theorem p_ask {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) {q} (kq : QuestionOk K q) : Fine K (Files.ask f j q) := by
  have w := h.wait (j := j) (st := .asking) (b := none) (k.at rfl id rfl (by nofun) (by nofun) (by nofun))
  exact ⟨⟨w.grant, w.opening, w.own, w.job, fun _ e => Option.some.inj e ▸ kq, w.handed⟩, all_nil, all_one trivial⟩
/-- `grant` states an answer that `MayFx` allows. -/
theorem p_grant {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) {a} (ka : MayFx K (.chooser (.answer a))) :
    Fine K (Files.grant f j a) := ⟨h.wait (k.at rfl id rfl (by nofun) (by nofun) (by nofun)), all_one ka, all_nil⟩
/-- `Files.go` opens a dropped file, or one from outside, through its grant. -/
theorem p_go (s) {f : Part} (h : Held K f) (d) {n : Then} (kn : ThenOk K n) : Fine K (Files.go s f d n) := by
  cases n with
  | close =>
    unfold Files.go
    dsimp only
    split
    · exact fine_same h.rest
    · have l := p_leave h
      exact ⟨l.part, l.cmds, all_append l.send (all_cons trivial (all_one trivial))⟩
  | quit => exact ⟨h.rest, all_one trivial, all_nil⟩
  | openDocument =>
    show Fine K (choose s f { purpose := .openDocument, stage := .choosing, discard := d })
    refine p_choose s h ?_ _ none_all; exact jobOk_none rfl none_all (by nofun)
  | dropped p i | handed p i => refine p_readFile h ?_ kn; exact jobOk_none rfl none_all (by nofun)
/-- `goOn` asks first or goes. -/
theorem p_goOn {s : State} (h : Held K s.files) {n : Then} (kn : ThenOk K n) : Fine K (goOn s n) := by
  have r : Fine K (if s.edit.marks.dirty then Files.ask s.files { purpose := .save, stage := .asking, next := some n } (.unsaved n)
      else Files.go s s.files false n) := by
    split
    · exact p_ask h (by exact jobOk_none rfl (by rintro _ ⟨⟩; exact kn) (by nofun)) kn
    · exact p_go s h _ kn
  exact ⟨r.part, all_append (p_closing _) r.cmds, r.send⟩
/-- `prepare` names no file. -/
theorem p_prepare (s) {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) : Fine K (prepare s f j) := by
  unfold prepare
  split
  · exact fine_same h.rest
  · dsimp only
    split
    · exact p_cannot h ..
    · exact ⟨h.wait (k.at rfl id rfl (by nofun) (by nofun) (by nofun)), all_one trivial, all_nil⟩
/-- `probe` looks at the target and the open file. -/
theorem p_probe {f : Part} (h : Held K f) {j : Job} (k : JobOk K j)
    (w : j.purpose ≠ .save → ∀ g, j.target = some g → g.writable = true) : Fine K (probe f j) := by
  refine ⟨h.wait ⟨k.target, k.allowed, fun _ => w, nofun, nofun, k.next⟩, all_one fun p hp => ?_, all_nil⟩
  obtain ⟨g, hg, rfl⟩ := List.mem_map.1 hp
  refine ⟨g, ?_, rfl⟩
  rcases List.mem_append.1 hg with hg | hg
  · exact k.target g (Option.mem_toList.1 hg)
  · exact h.grant g (Option.mem_toList.1 hg)
/-- `Files.compare` reads the open file through its grant. -/
theorem p_compare {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) : Fine K (Files.compare f j) := by
  unfold Files.compare
  split
  · exact ⟨h.wait (k.at rfl id rfl (by nofun) (by nofun) (by nofun)), all_one (h.grant _ ‹_›), all_nil⟩
  · exact fine_same h.rest
/-- **`Files.write` writes through a writable grant.** -/
theorem p_write (s) {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) : Fine K (Files.write s f j) := by
  unfold Files.write
  split
  · exact p_cannot h ..
  · split
    · rename_i a t
      exact ⟨h.wait ⟨k.target, k.allowed, nofun, fun _ => k.allowed a, nofun, k.next⟩,
        all_one ⟨k.target _ t, k.allowed a _ t⟩, all_nil⟩
    · exact p_cannot h ..
/-- `proceed` writes, compares or prepares. -/
theorem p_proceed (s) {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) : Fine K (proceed s f j) := by
  unfold proceed
  repeat' split
  · exact p_write s h k
  · exact p_compare h k
  · exact p_prepare s h k
/-- The grant of a file that this session wrote. -/
theorem owned_ok {f : Part} (h : Held K f) {g o} (e : f.owned g = some o) : K o ∧ o.writable = true :=
  h.own o (List.mem_of_find?_eq_some e)
/-- `save` goes on with the grant of the open file, or with the one it was written through. -/
theorem p_save {s : State} (h : Held K s.files) : Fine K (save s) := by
  unfold save
  dsimp only
  split
  · exact fine_same h
  · rename_i g hg
    split
    · exact fine_say h _
    · split
      · rename_i o ho
        exact p_prepare s h ⟨fun _ e => Option.some.inj e ▸ (owned_ok h ho).1, fun _ _ e => Option.some.inj e ▸ (owned_ok h ho).2,
          nofun, nofun, nofun, nofun⟩
      · exact p_prepare s h ⟨fun _ e => Option.some.inj e ▸ h.grant g hg, nofun, nofun, nofun, nofun, nofun⟩
/-- What is known of the target decides; writing is allowed only through a writable grant. -/
theorem p_probed (s) {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) (st : j.stage = .probing) (found) :
    Fine K (probed s f j found) := by
  unfold probed
  split
  · exact p_cannot h ..
  · rename_i g t e
    obtain ⟨g', hg, e⟩ := Option.bind_eq_some_iff.1 e
    obtain ⟨t', -, e⟩ := Option.map_eq_some_iff.1 e
    cases e
    dsimp only
    split
    · exact p_cannot h ..
    · have fresh (p : j.purpose ≠ .save) : JobOk K { j with allowed := true, fresh := true } :=
        ⟨k.target, fun _ => k.probing st p, fun _ => k.probing st, k.writing, k.looking, k.next⟩
      split
      · split
        · exact p_fail h _
        · exact p_compare h k
      · rename_i p
        have p : j.purpose ≠ .save := by simp [p]
        split
        · exact p_fail h _
        · split
          · split
            · rename_i o ho
              have w := owned_ok h ho
              exact p_proceed s h ⟨fun _ e => Option.some.inj e ▸ w.1, fun _ _ e => Option.some.inj e ▸ w.2,
                fun _ _ _ e => Option.some.inj e ▸ w.2, fun _ _ e => Option.some.inj e ▸ w.2, k.looking, k.next⟩
            · refine p_ask h (j := { j with into := true }) ⟨k.target, k.allowed, k.probing, k.writing, k.looking, k.next⟩ ?_
              exact k.target _ hg
          · split
            · exact p_ask h k (q := .replace _) (k.target _ hg)
            · exact p_proceed s h (fresh p)
      · rename_i p
        have p : j.purpose ≠ .save := by simp [p]
        split
        · exact p_fail h _
        · split
          · exact p_ask h k (q := .replace _) (k.target _ hg)
          · exact p_proceed s h (fresh p)
      · split
        · exact p_fail h _
        · split
          · exact p_ask h k (q := .replace _) (k.target _ hg)
          · exact p_proceed s h (fresh ‹_›)
/-- `prepared` writes the marks, or asks the worker. -/
theorem p_prepared (s) {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) (st : j.stage = .preparing) (d t) :
    Fine K (prepared s f j d t) := by
  unfold prepared
  split
  · exact fine_same h.rest
  · dsimp only
    split
    · exact p_write s h (k.at rfl id rfl (by simp [st]) (by simp [st]) (by simp [st]))
    · exact ⟨h.wait (k.at rfl id rfl (by nofun) (by nofun) (by nofun)), all_nil, all_one trivial⟩
/-- `built` asks for the check. -/
theorem p_built {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) (b r a) : Fine K (built f j b r a) := by
  unfold built
  split
  · exact fine_same h.rest
  · split
    · exact p_cannot h ..
    · split
      · exact p_cannot h ..
      · exact ⟨h.wait (k.at rfl id rfl (by nofun) (by nofun) (by nofun)), all_one trivial, all_nil⟩
/-- `checked` looks, compares or writes. -/
theorem p_checked (s) {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) (st : j.stage = .checking) (b t) :
    Fine K (checked s f j b t) := by
  have k' : JobOk K { j with built := some { b with total := t } } := k.at rfl id rfl (by simp [st]) (by simp [st]) (by simp [st])
  unfold checked
  dsimp only
  split
  · rename_i p
    exact p_probe h k' fun n => (n (by simpa using p)).elim
  · split
    · exact p_compare h k'
    · exact p_write s h k'
/-- `compared` writes if it is allowed, else it asks. -/
theorem p_compared (s) {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) (d) : Fine K (compared s f j d) := by
  unfold compared
  split
  · exact fine_same h.rest
  · repeat' split
    · exact p_ask h k (k.target _ ‹_›)
    · exact p_write s h k
    · exact p_ask h k (k.target _ ‹_›)
/-- `wrote` keeps the grant that it has written through. -/
theorem p_wrote (s) {f : Part} (h : Held K f) {j : Job} (k : JobOk K j) (w : j.stage = .writing) : Fine K (wrote s f j) := by
  unfold wrote
  split
  · exact fine_same h.rest
  · rename_i g hg
    have own : ∀ x ∈ g :: f.own.filter (·.path != g.path), K x ∧ x.writable = true :=
      all_cons ⟨k.target g hg, k.writing w g hg⟩ fun x hx => h.own x (List.mem_filter.1 hx).1
    have h' : Held K { f with own := g :: f.own.filter (·.path != g.path) } := ⟨h.grant, h.opening, own, h.job, h.question, h.handed⟩
    have r' : Held K { f.rest with own := g :: f.own.filter (·.path != g.path) } :=
      ⟨h.grant, h.opening, own, none_all, none_all, h.handed⟩
    dsimp only
    split
    · exact p_start h' (k.target g hg) k.next
    · exact p_start h' (k.target g hg) k.next
    · exact fine_say r' _
    · exact fine_say r' _
/-- `imported` names no file. -/
theorem p_imported (s) {f : Part} (h : Held K f) (n b) : Fine K (imported s f n b) := by
  unfold imported
  split
  · exact fine_same h.rest
  · split
    · exact p_fail h _
    · dsimp only
      split
      · exact p_fail h _
      · refine ⟨h.rest, all_nil, all_append ?_ (all_one trivial)⟩
        split
        · exact all_nil
        · exact all_one trivial
/-- `attachment` asks the worker. -/
theorem p_attachment {s : State} (h : Held K s.files) (r) : Fine K (attachment s r) := by
  unfold attachment
  dsimp only
  repeat' split
  · exact fine_same h
  · exact fine_say h _
  · exact ⟨h.wait (by exact jobOk_none rfl none_all (by nofun)), all_nil, all_one trivial⟩
/-- Without effects, `findM?` is `find?`. -/
theorem findM_id {α : Type} (l : List α) (g : α → Bool) : (l.findM? (m := Id) fun p => (pure (g p) : Id Bool)) = l.find? g := by
  induction l with
  | nil => rfl
  | cons a l ih =>
    unfold List.findM? List.find?
    cases hg : g a
    · simpa [hg] using ih
    · simp; rfl
/-- What `Drop.choose` takes is one of the files that it looked at. -/
theorem choose_mem {name : String → String} {folder opened : String → Id Bool} {paths : List String} {p n}
    (h : Id.run (Drop.choose name folder opened paths) = .take p n) :
    p ∈ (paths.filter fun p => Drop.hasPdfName (name p)).take Drop.maxLookups := by
  cases paths with
  | nil => cases h
  | cons a l =>
    unfold Drop.choose at h
    dsimp only at h
    rw [show (fun f => do return !(← folder f) : String → Id Bool) = fun f => pure (!(folder f).run) from rfl, findM_id] at h
    generalize hf : List.find? _ _ = r at h
    cases r with
    | none =>
      dsimp [Id.run, bind, pure] at h
      cases h
    | some f =>
      dsimp [Id.run, bind, pure] at h
      split at h
      · cases h
      · cases h
        exact List.mem_of_find?_eq_some hf
/-- `dropped` goes on with a file that has its grant. -/
theorem p_dropped {f : Part} (h : Held K f) {paths} (k : ∀ p ∈ candidates paths, K ⟨p, .drop⟩) (found) :
    Fine K (Files.dropped f paths found) := by
  unfold Files.dropped
  dsimp only
  split
  · exact fine_say h.rest _
  · exact fine_say h.rest _
  · rename_i p i e
    exact ⟨h.rest, all_nil, all_cons trivial (all_one (k p (choose_mem e)))⟩

/-- `pickHanded` goes on with a file that has its grant. -/
theorem p_pickHanded {f : Part} (h : Held K f) {paths} (k : ∀ p ∈ paths, K ⟨p, .handed⟩) (found) :
    Fine K (pickHanded f paths found) := by
  unfold pickHanded
  dsimp only
  split
  · rename_i p e
    have m : p ∈ paths := by
      rcases Option.or_eq_some_iff.1 e with e | ⟨-, e⟩ <;> exact List.mem_of_mem_take (List.mem_of_find?_eq_some e)
    repeat' split
    all_goals first
      | exact fine_say h.rest _
      | exact ⟨h.rest, all_nil, all_cons trivial (all_one (k p m))⟩
  · exact fine_say h.rest _

/-- All files of one action are there: they have their grants. -/
theorem p_handedOver {s : State} (h : Held K s.files) (n) : Fine K (handedOver s n) := by
  unfold handedOver
  dsimp only
  split
  · exact fine_same h
  · split
    · exact fine_same h
    · rename_i first rest e
      have k : ∀ p ∈ first :: rest, K ⟨p, .handed⟩ := fun p hp => h.handed p (List.mem_of_mem_take (e ▸ hp))
      have g : Held K { s.files with handed := [] } := ⟨h.grant, h.opening, h.own, h.job, h.question, all_nil⟩
      split
      · exact fine_say g _
      · split
        · exact fine_say g _
        · refine ⟨g.wait ⟨nofun, nofun, nofun, nofun, fun ps b e => ⟨fun c => ?_, fun _ p hp => ?_⟩, nofun⟩,
            all_append (p_closing _) (all_one fun p hp => ?_), all_nil⟩
          · cases e
            cases c
          · cases e
            exact h.handed p hp
          · rcases List.mem_append.1 hp with hp | hp
            · exact ⟨_, k p hp, rfl⟩
            · obtain ⟨x, hx, rfl⟩ := List.mem_map.1 hp
              exact ⟨x, h.grant x (Option.mem_toList.1 hx), rfl⟩

/-- The files of a drop that are looked at. -/
def dropped' (windows : Bool) (paths : List String) : List String :=
  match paths.filter (Paths.isAbsolute windows) with
  | [] => []
  | first :: rest => (first :: candidates (first :: rest)).eraseDups

/-- The grants of a drop that the files area states to the monitor itself, one for each file. -/
theorem p_drop {f : Part} (h : Held K f) (paths granted windows) (k : ∀ p ∈ dropped' windows paths, K ⟨p, .drop⟩) :
    Fine K (drop f paths granted windows) := by
  unfold drop
  unfold dropped' at k
  split
  · exact fine_say h _
  · split
    · exact fine_say h _
    · rename_i first rest e
      rw [e] at k
      dsimp only at k ⊢
      refine ⟨h.wait ⟨nofun, nofun, nofun, nofun, fun ps b e => ⟨fun _ p hp => ?_, fun c => ?_⟩, nofun⟩, all_append ?_ (all_one fun p hp => ?_), all_nil⟩
      · cases e
        exact k p (List.mem_eraseDups.2 (List.mem_cons_of_mem _ hp))
      · cases e
        cases c
      · intro c hc
        obtain ⟨p, -, rfl⟩ := List.mem_map.1 hc
        trivial
      · rcases List.mem_append.1 hp with hp | hp
        · exact ⟨_, k p hp, rfl⟩
        · obtain ⟨g, hg, rfl⟩ := List.mem_map.1 hp
          exact ⟨g, h.grant g (Option.mem_toList.1 hg), rfl⟩

/-- `granted` goes on with the grant that the answer gave. -/
theorem p_granted {s : State} (h : Held K s.files) {j : Job} (k : JobOk K j) {a g} (kg : K g) (m : g ∈ a.mints) :
    Fine K (granted s j a g) := by
  unfold granted
  dsimp only
  cases a with
  | opened p => exact p_readFile h k kg
  | saved p =>
    cases List.mem_singleton.1 m
    exact p_probe h ⟨fun _ e => Option.some.inj e ▸ kg, nofun, fun _ _ _ e => Option.some.inj e ▸ rfl,
      fun _ _ e => Option.some.inj e ▸ rfl, k.looking, k.next⟩ fun _ _ e => Option.some.inj e ▸ rfl
  | overwrite t =>
    cases List.mem_singleton.1 m
    dsimp only
    split
    · exact p_proceed s h ⟨fun _ e => Option.some.inj e ▸ kg, fun _ _ e => Option.some.inj e ▸ rfl,
        fun _ _ _ e => Option.some.inj e ▸ rfl, fun _ _ e => Option.some.inj e ▸ rfl, k.looking, k.next⟩
    · exact p_cannot h ..
  | dropped | link => exact fine_same h
/-- `withJob` goes on with the job that waits. -/
theorem p_withJob {f : Part} (h : Held K f) {w} {go : Job → Step Part}
    (k : ∀ j, w j.stage = true → JobOk K j → Fine K (go j)) : Fine K (withJob f w go) := by
  unfold withJob
  split
  · split
    · exact k _ ‹_› (h.job _ ‹_›)
    · exact fine_same h
  · exact fine_same h
/-- An answer about a file goes to the job that waits for it. -/
theorem p_fileDone {s : State} (h : Held K s.files) {r} (hr : Honest K (.files (.done r))) : Fine K (fileDone s r) := by
  unfold fileDone
  cases r with
  | read g r =>
    dsimp only
    refine p_withJob h fun j _ k => ?_
    split
    · exact p_imported s h ..
    · exact p_fail h _
    · exact p_fail (f := { s.files with failed := true }) (h.same rfl rfl rfl rfl rfl) _
    · split
      · exact p_fail h _
      · exact p_start h hr nofun
  | probed found =>
    dsimp only
    refine p_withJob h fun j w k => ?_
    split
    · exact p_dropped h ((k.looking _ _ ‹_›).1 rfl) _
    · exact p_pickHanded h ((k.looking _ _ ‹_›).2 rfl) _
    · refine p_probed s h k ?_ _
      split at w <;> simp_all
  | prepared r =>
    dsimp only
    refine p_withJob h fun j w k => ?_
    split
    · exact p_prepared s h k (by simpa using w) ..
    · exact p_cannot h ..
  | checked r =>
    dsimp only
    refine p_withJob h fun j w k => ?_
    split
    · exact p_checked s h k (by simpa using w) ..
    · exact p_cannot h ..
    · exact fine_same h.rest
  | compared _ d => exact p_withJob h fun j _ k => p_compared s h k d
  | wrote _ r =>
    dsimp only
    refine p_withJob h fun j w k => ?_
    split
    · exact p_wrote s h k (by simpa using w)
    · exact p_cannot h ..
  | failed why =>
    dsimp only
    split
    · split
      · exact p_fail h _
      · exact fine_same h
    · exact fine_same h
/-- The chooser of the part holds no grant. -/
theorem Held.chooser {f : Part} (h : Held K f) (c) : Held K { f with chooser := c } := h.same rfl rfl rfl rfl rfl
/-- An answer about the chooser. -/
theorem p_chooserDone {s : State} (h : Held K s.files) {r} (hr : Honest K (.files (.chooserDone r))) :
    Fine K (chooserDone s r) := by
  unfold chooserDone
  cases r with
  | listed =>
    refine p_withJob h fun _ _ _ => ?_
    split
    · exact fine_same h
    · split
      · exact fine_same h
      · exact fine_same (h.chooser _)
  | refused =>
    refine p_withJob h fun _ _ _ => ?_
    have go (t) : Fine K { fail s.files t with cmds := (fail s.files t).cmds ++ [.app (.chooser .stop)] } :=
      ⟨(p_fail h t).part, all_append (p_fail h t).cmds (all_one trivial), (p_fail h t).send⟩
    exact go _
  | granted a g => exact p_withJob h fun j _ k => p_granted h k hr.1 hr.2
  | stopped => exact fine_same h
/-- The timer. -/
theorem p_tick {f : Part} (h : Held K f) : Fine K (tick f) := by
  refine ⟨h.same rfl rfl rfl rfl rfl, ?_, all_nil⟩
  unfold tick
  dsimp only
  split
  · exact all_one trivial
  · exact all_nil
/-- A panel of the system is over: its file has the grant that the system gave. -/
theorem p_panelDone {s : State} (h : Held K s.files) (n) {a} (ha : Honest K (.files (.panel n a))) :
    Fine K (panelDone s n a) := by
  unfold panelDone
  dsimp only
  split
  · exact fine_same h
  · rename_i j hj
    have k := h.job j hj
    split
    · split
      · exact fine_same h
      · split
        · exact p_probe h ⟨fun _ e => Option.some.inj e ▸ ha, nofun, fun _ _ _ e => Option.some.inj e ▸ rfl,
            fun _ _ e => Option.some.inj e ▸ rfl, k.looking, k.next⟩ fun _ _ e => Option.some.inj e ▸ rfl
        · exact p_readFile h k ha
        · exact p_cancelled h
        · exact p_chooseHere s h k _ none_all
    · exact fine_same h
/-- The user's answer to a question: the file that it names is held already. -/
theorem p_answered {s : State} (h : Held K s.files) (c) : Fine K (answered s c) := by
  unfold answered
  dsimp only
  split
  · rename_i j q hj hq
    have k := h.job j hj
    have kq := h.question q hq
    have another : Fine K (choose s s.files { purpose := .saveAs, stage := .choosing, next := j.next }) :=
      p_choose s h (by exact jobOk_none rfl k.next (by nofun)) _ none_all
    split
    · split
      · exact fine_same h.rest
      · rename_i g hg
        split
        · rename_i o ho
          have w := owned_ok h ho
          exact p_prepare s h ⟨fun _ e => Option.some.inj e ▸ w.1, fun _ _ e => Option.some.inj e ▸ w.2,
            nofun, nofun, nofun, k.next⟩
        · refine p_grant h ?_ (h.grant g hg)
          exact ⟨fun _ e => Option.some.inj e ▸ h.grant g hg, by nofun, by nofun, by nofun, by nofun, k.next⟩
    · exact p_go s h _ kq
    · exact fine_say h.rest _
    · exact p_grant h k kq
    · exact another
    · exact p_fail h _
    · exact p_grant h k kq
    · exact p_choose s h (by exact jobOk_none rfl k.next (by nofun)) _ fun _ e => ⟨_, kq, Option.some.inj e⟩
    · exact another
    · exact p_fail h _
  · exact fine_same h
/-- The keyboard goes back to the field. -/
theorem p_typing {r : Step Part} (h : Fine K r) (n) :
    Fine K { r with part := { r.part with focus := 0 }, cmds := r.cmds ++ [.focus n] } :=
  ⟨h.part.same rfl rfl rfl rfl rfl, all_append h.cmds (all_one trivial), h.send⟩
/-- What the user does in the chooser names no grant: the monitor gives one for a file that is taken. -/
theorem p_chooserStep {s : State} (h : Held K s.files) {j : Job} (k : JobOk K j) (c a) : Fine K (chooserStep s j c a) := by
  have put (c) : Fine K (.same { s.files with chooser := some c }) := fine_same (h.chooser _)
  have list (c : Files.Chooser) (p) :
      Fine K { part := { s.files with chooser := some c.asking }, cmds := [.app (.chooser (.list c.number p))] } :=
    ⟨h.chooser _, all_one trivial, all_nil⟩
  have begun (c' : Files.Chooser) :
      Fine K { part := { s.files with chooser := some c' }, cmds := [.app (.chooser (.start c.number c.save none))] } :=
    ⟨h.chooser _, all_one none_all, all_nil⟩
  have confirm (c : Files.Chooser) : Fine K (match c.taken with
      | .folder path =>
        let r : Step Part := { part := { s.files with chooser := some c.asking }, cmds := [.app (.chooser (.list c.number path))] }
        { r with part := { r.part with focus := 0 }, cmds := r.cmds ++ [.focus (nameFieldId s.files)] }
      | .no why => .same { s.files with chooser := some { c with problem := why } }
      | .file path => Files.grant s.files j (if c.save then .saved path else .opened path)) := by
    split
    · exact p_typing (list ..) _
    · exact put _
    · exact p_grant h k (by split <;> trivial)
  unfold chooserStep
  dsimp only
  split
  · exact put _
  · split
    · exact put _
    · split
      · exact fine_same h
      · split
        · exact p_typing (list ..) _
        · split
          · exact confirm c
          · exact p_typing (put _) _
    · exact put _
    · exact put _
    · split
      · exact fine_same h
      · exact p_typing (list ..) _
    · exact put _
    · split
      · exact p_typing (begun ..) _
      · exact p_typing (list ..) _
    · exact confirm c
    · exact p_cancelled h
/-- The timer that may be started names nothing. -/
theorem p_watched {r : Step Part} (h : Fine K r) : Fine K (watched r) := by
  unfold watched
  split
  · exact ⟨h.part.same rfl rfl rfl rfl rfl, all_append h.cmds (all_one trivial), h.send⟩
  · exact h
/-- **Every message to the files area** but a drop, which is `p_drop`. -/
theorem p_step (m) {s : State} (h : Held K s.files) (hm : Honest K (.files m)) : Fine K (step m s) := by
  unfold step
  dsimp only
  cases m with
  | openDocument | close | quit => exact p_goOn h trivial
  | goOn n => exact p_goOn h hm
  | dropped => exact hm.elim
  | save => exact p_save h
  | saveAs | importXfdf | exportXfdf =>
    dsimp only
    split
    · exact fine_same h
    · exact p_choose s h (by exact jobOk_none rfl none_all (by nofun)) _ none_all
  | saveAttachment r => exact p_attachment h r
  | answered c => exact p_answered h c
  | chooser a =>
    dsimp only
    split
    · split
      · exact p_chooserStep h (h.job _ ‹_›) ..
      · exact fine_same h
    · exact fine_same h
  | done r => exact p_fileDone h hm
  | chooserDone r => exact p_chooserDone h hm
  | panel n a => exact p_panelDone h n hm
  | noPanel =>
    dsimp only
    unfold noPanel
    repeat' split
    all_goals first | exact fine_same h | exact fine_same h.rest
  | panelLate n =>
    dsimp only
    unfold panelOld
    split
    · split
      · rename_i j hj _
        exact fine_same ⟨h.grant, h.opening, h.own,
          fun _ e => Option.some.inj e ▸ (h.job j hj).at rfl id rfl (by nofun) (by nofun) (by nofun), h.question, h.handed⟩
      · exact fine_same h
    · exact fine_same h
  | openedOutside p =>
    exact ⟨⟨h.grant, h.opening, h.own, h.job, h.question, all_append h.handed (all_one hm)⟩, all_one trivial, all_nil⟩
  | handedOver n => exact p_handedOver h n
  | tick => exact p_tick h
/-- **A message to the files area** keeps the invariant. -/
theorem p_update (m) {s : State} (h : Held K s.files) (hm : Honest K (.files m)) : Fine K (Files.update m s) :=
  p_watched (p_step m h hm)
/-- News name no file. -/
theorem p_notice (n) {s : State} (h : Held K s.files) : Fine K (Files.notice n s) := by
  unfold Files.notice
  dsimp only
  split
  · exact ⟨h, all_nil, all_one trivial⟩
  · exact ⟨h, all_nil, all_one trivial⟩
  · exact fine_same h
/-- The facts of the document that is opened: it is open now. -/
theorem p_opened {f : Part} (h : Held K f) (n a) : Fine K (Files.opened f n a) := by
  unfold Files.opened
  split
  · exact fine_same h
  · rename_i o ho
    have k := h.opening o ho
    split
    · exact fine_same h
    · split
      · refine ⟨⟨fun _ e => Option.some.inj e ▸ k.1, nofun, h.own, h.job, h.question, h.handed⟩, all_nil,
          all_append (all_cons trivial fun m hm => ?_) fun m hm => ?_⟩
        · obtain ⟨t, -, rfl⟩ := List.mem_map.1 hm
          trivial
        · obtain ⟨t, ht, rfl⟩ := List.mem_map.1 hm
          exact k.2 t (Option.mem_toList.1 ht)
      · have l := p_leave h
        exact ⟨l.part.same rfl rfl rfl rfl rfl, l.cmds, all_append l.send (all_one trivial)⟩
/-- An answer of the worker. -/
theorem p_answer (w a) {s : State} (h : Held K s.files) : Fine K (Files.answer w a s) := by
  refine p_watched ?_
  unfold Files.replied
  dsimp only
  split
  · exact p_opened h ..
  · refine p_withJob h fun j st k => ?_
    split
    · refine p_choose s h ?_ _ none_all; exact k.at rfl id rfl (by simp_all) (by simp_all) (by simp_all)
    · exact fine_same h.rest
    · exact p_fail h _
  · refine p_withJob h fun j _ k => ?_
    split
    · exact p_built h k ..
    · exact fine_same h.rest
  · exact fine_same h
/-- The keyboard goes somewhere, or not. -/
theorem may_focus (b : Prop) [Decidable b] (n) : ∀ c ∈ (if b then [.focus n] else [] : List Gui.Cmd), May K c := by
  split
  · exact all_one trivial
  · exact all_nil
/-- A key in a question or in the chooser. -/
theorem p_key (k a) {s : State} (h : Held K s.files) : ∀ r, Files.key k a s = some r → Fine K r := by
  intro r hr
  unfold Files.key at hr
  obtain ⟨r, hp, rfl⟩ := Option.map_eq_some_iff.1 hr
  clear hr
  refine p_watched ?_
  have part {f : Part} (g : f.grant = s.files.grant) (o : f.opening = s.files.opening) (w : f.own = s.files.own)
    (j : f.job = s.files.job) (q : f.question = s.files.question) (n : f.handed = s.files.handed) : Held K f :=
    h.same g o w j q n
  unfold Files.pressed at hp
  split at hp
  · cases hp
    unfold questionKey
    dsimp only
    split
    · exact p_answered h _
    · split
      · exact fine_same h
      · exact p_answered h _
    · split
      · exact fine_same h
      · exact p_answered h _
    all_goals exact fine_same (part rfl rfl rfl rfl rfl rfl)
  · cases hp
    have j := h.job _ ‹_›
    unfold chooserKeys
    dsimp only
    split
    · exact p_chooserStep h j ..
    · split
      · exact fine_same h
      · exact p_chooserStep h j ..
    all_goals first
      | exact p_chooserStep h j ..
      | exact fine_same h
      | skip
    all_goals
      refine ⟨part rfl rfl rfl rfl rfl rfl, ?_, all_nil⟩
      dsimp only
      exact may_focus _ _
  · cases hp

end LeanPdf.Shell.Gui.Proof.Policy
