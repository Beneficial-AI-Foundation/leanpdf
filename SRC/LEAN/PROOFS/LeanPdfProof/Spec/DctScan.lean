import LeanPdf.Quarantine.DCT

/-!
# Work of the JPEG scans (tasks 29.18, 29.18a)

Plan.md §3 (quarantine zone; design rule 2, bounded work), §5.1 (reference definition, efficient
implementation, equivalence). Three facts about `LeanPdf.Quarantine.DCT`:

* `decodeScan_eq_full`: the scan decoder stops at the first MCU row after which the data can
  bring nothing more, and returns the same planes and the same position as `decodeScanFull`, the
  decoder before that change, which walks every MCU of the frame when a restart interval is set;
* `decodePlanes_scans`: at most four scans of a sequential frame are decoded (one per component),
  whatever the number of scans in the data;
* `decodePlanes_visits`: the scans of a progressive frame visit at most `maxVisits` blocks
  (task 29.18a; what one scan does is in `Spec/DctProg.lean`).
-/

namespace LeanPdf.Spec.DctScan

open LeanPdf LeanPdf.Quarantine.DCT

/-! ## The early stop -/

/-- **The reference**: `decodeScan` without the early stop for scans with a restart interval. -/
def decodeScanFull (d : ByteArray) (cs : Array SComp) (mcusX mcusY ri pos : Nat) (buf : ByteArray) :
    ByteArray × Nat := Id.run do
  let mut br : BR := { pos }
  let mut preds : Array Int := Array.replicate cs.size 0
  let mut buf := buf
  let mut m := 0
  for my in [0:mcusY] do
    -- Out of data with no restart interval: every remaining MCU stays grey (time bound).
    if br.short ∧ ri = 0 then break
    for mx in [0:mcusX] do
      if 0 < ri ∧ 0 < m ∧ m % ri = 0 then
        let ins := br.short
        br := restart d br
        if br.stop then br := { br with insuf := ins }
        preds := Array.replicate cs.size 0
      m := m + 1
      if br.short then continue
      for ci in [0:cs.size] do
        let c := cs.getD ci default
        for by_ in [0:c.v] do
          for bx in [0:c.h] do
            let r := decodeBlock d c.dc.get c.ac.get c.q br (preds.getD ci 0)
            br := r.1
            preds := preds.setIfInBounds ci r.2.1
            buf := idctScaled c.ss r.2.2 buf
              (c.off + ((my * c.v + by_) * c.ss) * c.stride + (mx * c.h + bx) * c.ss) c.stride
  return (buf, br.pos)

/-- Two loops over one list whose bodies keep the relation `R`, where the second may stop early in
related states; from then on (`D`) the first only has to keep `D`. -/
theorem forIn_rel {α β γ : Type} (R D : β → γ → Prop)
    (f : α → β → Id (ForInStep β)) (g : α → γ → Id (ForInStep γ))
    (h : ∀ a b c, R b c → (∃ b' c', f a b = pure (.yield b') ∧ g a c = pure (.yield c') ∧ R b' c') ∨
      (g a c = pure (.done c) ∧ D b c))
    (hD : ∀ a b c, D b c → ∃ b', (f a b = pure (.yield b') ∨ f a b = pure (.done b')) ∧ D b' c)
    (l : List α) (b : β) (c : γ) (hr : R b c) :
    R (forIn l b f : Id β) (forIn l c g : Id γ) ∨ D (forIn l b f : Id β) (forIn l c g : Id γ) := by
  have hDl : ∀ (l : List α) (b : β) (c : γ), D b c → D (forIn l b f : Id β) c := by
    intro l
    induction l with
    | nil => intro b c h; exact h
    | cons a l ih =>
      intro b c hd
      obtain ⟨b', h1 | h1, h2⟩ := hD a b c hd
      · rw [List.forIn_cons, h1]; exact ih b' c h2
      · rw [List.forIn_cons, h1]; exact h2
  induction l generalizing b c with
  | nil => exact Or.inl hr
  | cons a l ih =>
    rcases h a b c hr with ⟨b', c', h1, h2, h3⟩ | ⟨h1, h2⟩
    · rw [List.forIn_cons, List.forIn_cons, h1, h2]; exact ih b' c' h3
    · right
      have := hDl (a :: l) b c h2
      rw [show (forIn (a :: l) c g : Id γ) = c by rw [List.forIn_cons, h1]; rfl]
      exact this

/-- A loop whose body never stops and keeps `P` keeps `P`. -/
theorem forIn_inv {α β : Type} (P : β → Prop) (f : α → β → Id (ForInStep β))
    (h : ∀ a b, P b → ∃ b', f a b = pure (.yield b') ∧ P b') (l : List α) (b : β) (hb : P b) :
    P (forIn l b f : Id β) := by
  induction l generalizing b with
  | nil => exact hb
  | cons a l ih =>
    obtain ⟨b', h1, h2⟩ := h a b hb
    rw [List.forIn_cons, h1]; exact ih b' h2

/-- A marker found by `nextMarker` is there: `FF c`, ending at the returned position. -/
theorem nextMarker_some {d : ByteArray} {fuel i c a : Nat} (h : nextMarker d fuel i = some (c, a)) :
    2 ≤ a ∧ a ≤ d.size ∧ rd d (a - 2) = 0xFF ∧ rd d (a - 2 + 1) = c ∧ c ≠ 0 ∧ c ≠ 0xFF := by
  induction fuel generalizing i with
  | zero => simp [nextMarker] at h
  | succ n ih =>
    unfold nextMarker at h
    split at h
    · cases h
    · split at h
      · dsimp only at h
        split at h
        · exact ih h
        · split at h
          · exact ih h
          · cases h
            refine ⟨by omega, by omega, ?_, ?_, ?_, ?_⟩ <;> simp_all
      · exact ih h

/-- No restart marker follows position `p`: a restart from there stops, and stays there. -/
def NoRst (d : ByteArray) (p : Nat) : Prop :=
  ∀ br : BR, br.pos = p → (restart d br).stop = true ∧ (restart d br).pos = p

/-- After a restart that stops, every later one stops at the same position. -/
theorem noRst_of_stop {d : ByteArray} {br : BR} (h : (restart d br).stop = true) :
    NoRst d (restart d br).pos := by
  intro br' hp
  unfold restart at h ⊢ hp
  cases hn : nextMarker d d.size br.pos with
  | none =>
    rw [hn] at hp
    simp only at hp
    have : nextMarker d d.size br'.pos = none := by
      rw [hp]; cases hs : d.size with
      | zero => rfl
      | succ n => unfold nextMarker; simp [hs]
    simp [this]
  | some r =>
    obtain ⟨c, a⟩ := r
    rw [hn] at hp h
    obtain ⟨h2, hs, hff, hc, hc0, hcf⟩ := nextMarker_some hn
    by_cases hr : 0xD0 ≤ c ∧ c ≤ 0xD7
    · simp [hr] at h
    · simp only [hr, ite_false] at hp ⊢
      have : nextMarker d d.size br'.pos = some (c, a) := by
        rw [hp]
        obtain ⟨n, hn⟩ : ∃ n, d.size = n + 1 := ⟨d.size - 1, by omega⟩
        rw [hn]; unfold nextMarker
        rw [ite_eq_right (by omega), ite_eq_left hff]
        simp only [hc, hc0, hcf, ite_false]
        congr 2; omega
      simp [this, hr]

/-- The states of the two decoders while both run. -/
def Live (d : ByteArray) (s : BR × Array Int × ByteArray × Nat)
    (t : BR × Array Int × ByteArray × Nat × Bool) : Prop :=
  s = (t.1, t.2.1, t.2.2.1, t.2.2.2.1) ∧ (t.2.2.2.2 = true → t.1.short = true ∧ NoRst d t.1.pos)

/-- The states after the early stop: the reference can change neither planes nor position. -/
def Over (d : ByteArray) (ri : Nat) (s : BR × Array Int × ByteArray × Nat)
    (t : BR × Array Int × ByteArray × Nat × Bool) : Prop :=
  s.2.2.1 = t.2.2.1 ∧ s.1.pos = t.1.pos ∧ s.1.short = true ∧ (ri = 0 ∨ NoRst d s.1.pos)

/-- **The early stop changes nothing**: `decodeScan` returns the planes and the position of the
walk over every MCU. -/
theorem decodeScan_eq_full (d : ByteArray) (cs : Array SComp) (mcusX mcusY ri pos : Nat)
    (buf : ByteArray) :
    decodeScan d cs mcusX mcusY ri pos buf = decodeScanFull d cs mcusX mcusY ri pos buf := by
  unfold decodeScan decodeScanFull
  simp only [Std.Legacy.Range.forIn_eq_forIn_range']
  refine (?_ : ∀ (s : BR × Array Int × ByteArray × Nat)
    (t : BR × Array Int × ByteArray × Nat × Bool), (Live d s t ∨ Over d ri s t) →
      (t.2.2.1, t.1.pos) = (s.2.2.1, s.1.pos)) _ _ (forIn_rel (Live d) (Over d ri) _ _ ?_ ?_ _ _ _ ?_)
  · rintro s t (⟨rfl, _⟩ | ⟨h1, h2, _⟩)
    · rfl
    · rw [h1, h2]
  · -- one MCU row, both running
    rintro my s ⟨br, preds, buf, m, dead⟩ ⟨rfl, hd⟩
    dsimp only at hd ⊢
    by_cases hstop : br.short = true ∧ (ri = 0 ∨ dead = true)
    · right
      rw [ite_eq_left hstop]
      refine ⟨rfl, rfl, rfl, hstop.1, ?_⟩
      exact hstop.2.imp id fun h => (hd h).2
    · left
      rw [ite_eq_right hstop, ite_eq_right (fun h => hstop ⟨h.1, Or.inl h.2⟩)]
      refine ⟨_, _, rfl, rfl, ?_⟩
      have h0 : Live d (br, preds, buf, m) (br, preds, buf, m, dead) := ⟨rfl, hd⟩
      refine (forIn_rel (Live d) (fun _ _ => False) _ _ ?_ (fun _ _ _ h => h.elim) _ _ _
        h0).resolve_right id
      clear hstop h0 hd br preds buf m dead
      rintro mx s ⟨br, preds, buf, m, dead⟩ ⟨rfl, hd⟩
      left
      dsimp only at hd ⊢
      by_cases hr : 0 < ri ∧ 0 < m ∧ m % ri = 0
      · simp only [hr, and_self, ite_true]
        by_cases hs : (restart d br).stop = true
        · simp only [hs, ite_true]
          by_cases hb : ({ restart d br with stop := true, insuf := br.short } : BR).short = true
          · simp only [hb, ite_true]
            refine ⟨_, _, rfl, rfl, rfl, fun h => ?_⟩
            exact ⟨hb, noRst_of_stop hs⟩
          · simp only [hb]
            refine ⟨_, _, rfl, rfl, rfl, fun h => ?_⟩
            exfalso
            apply hb
            have : br.short = true := by simpa using h
            show (br.short || _) = true
            rw [this]; rfl
        · simp only [hs]
          by_cases hb : (restart d br).short = true
          · simp only [hb, ite_true]
            exact ⟨_, _, rfl, rfl, rfl, fun h => by simp at h⟩
          · simp only [hb]
            exact ⟨_, _, rfl, rfl, rfl, fun h => by simp at h⟩
      · simp only [hr, ite_false]
        by_cases hb : br.short = true
        · simp only [hb, ite_true]
          exact ⟨_, _, rfl, rfl, rfl, hd⟩
        · simp only [hb]
          exact ⟨_, _, rfl, rfl, rfl, fun h => absurd (hd h).1 hb⟩
  · -- one MCU row of the reference after the stop
    rintro my ⟨br, preds, buf, m⟩ t ⟨h1, h2, h3, h4⟩
    dsimp only at h1 h2 h3 h4 ⊢
    by_cases hz : ri = 0
    · exact ⟨_, Or.inr (by rw [ite_eq_left ⟨h3, hz⟩]), h1, h2, h3, Or.inl hz⟩
    · rw [ite_eq_right (fun h => hz h.2)]
      refine ⟨_, Or.inl rfl, ?_⟩
      have h0 : Over d ri (br, preds, buf, m) t := ⟨h1, h2, h3, h4⟩
      refine forIn_inv (fun s => Over d ri s t) _ ?_ _ _ h0
      clear h0 h1 h2 h3 h4 br preds buf m
      rintro mx ⟨br, preds, buf, m⟩ ⟨h1, h2, h3, h4⟩
      dsimp only at h1 h2 h3 h4 ⊢
      have hn := h4.resolve_left hz
      by_cases hr : 0 < ri ∧ 0 < m ∧ m % ri = 0
      · obtain ⟨hs, hp⟩ := hn br rfl
        have hb : ({ restart d br with stop := true, insuf := br.short } : BR).short = true := by
          rw [h3]; rfl
        simp only [hr, and_self, ite_true, hs, hb]
        exact ⟨_, rfl, h1, hp.trans h2, hb, Or.inr (by rw [hp]; exact hn)⟩
      · simp only [hr, ite_false, h3, ite_true]
        exact ⟨_, rfl, h1, h2, h3, h4⟩
  · exact ⟨rfl, fun h => by cases h⟩

/-! ## One scan per component -/

/-- Marking components as decoded leaves no more undecoded ones, and fewer if one was not. -/
theorem count_foldl (l : List SComp) (dn : Array Bool) :
    (l.foldl (fun dn c => dn.setIfInBounds c.idx true) dn).count false ≤ dn.count false ∧
      ((∃ c ∈ l, dn.getD c.idx true = false) →
        (l.foldl (fun dn c => dn.setIfInBounds c.idx true) dn).count false < dn.count false) := by
  have set_le : ∀ (dn : Array Bool) (i : Nat),
      (dn.setIfInBounds i true).count false ≤ dn.count false ∧
      (dn.getD i true = false → (dn.setIfInBounds i true).count false < dn.count false) := by
    intro dn i
    by_cases hi : i < dn.size
    · have hs : dn.setIfInBounds i true = dn.set i true hi := by simp [Array.setIfInBounds, hi]
      rw [hs, Array.count_set hi]
      cases hv : dn[i]
      · have : 0 < dn.count false := Array.count_pos_iff.2 (hv ▸ Array.getElem_mem hi)
        simp; omega
      · simp [Array.getD, hi, hv]
    · simp [Array.setIfInBounds, Array.getD, hi]
  induction l generalizing dn with
  | nil => simp
  | cons c l ih =>
    simp only [List.foldl_cons]
    obtain ⟨i1, i2⟩ := ih (dn.setIfInBounds c.idx true)
    obtain ⟨s1, s2⟩ := set_le dn c.idx
    refine ⟨Nat.le_trans i1 s1, ?_⟩
    by_cases hc : dn.getD c.idx true = false
    · exact fun _ => Nat.lt_of_le_of_lt i1 (s2 hc)
    · rintro ⟨x, hx, hf⟩
      rcases List.mem_cons.1 hx with rfl | hx
      · exact absurd hf hc
      · refine Nat.lt_of_lt_of_le (i2 ⟨x, hx, ?_⟩) s1
        have hne : c.idx ≠ x.idx := fun h => hc (h ▸ hf)
        simpa [Array.getD_eq_getD_getElem?, Array.getElem?_setIfInBounds_ne hne] using hf

/-- Scans decoded so far and components still to decode: at most four in a sequential frame; and
the blocks visited by progressive scans: at most `maxVisits`. -/
def Bounded (st : St) : Prop :=
  st.visits ≤ maxVisits ∧ match st.frame with
  | none => st.scans = 0
  | some f => f.prog = false → st.scans + st.done.count false ≤ 4

/-- The bound reads only the frame, the two counts and the decoded components. -/
theorem Bounded.congr {st st' : St} (h : Bounded st) (h1 : st'.frame = st.frame)
    (h2 : st'.scans = st.scans) (h3 : st'.done = st.done) (h4 : st'.visits = st.visits) :
    Bounded st' := by
  unfold Bounded at *; rw [h1, h2, h3, h4]; exact h

/-- `Bounded` reads four fields only: states with the same ones. -/
def Same (st st' : St) : Prop :=
  st'.frame = st.frame ∧ st'.scans = st.scans ∧ st'.done = st.done ∧ st'.visits = st.visits

/-- The standard Huffman tables leave the frame and the counts alone. -/
theorem same_withStdHuff (st : St) : Same st st.withStdHuff := by
  unfold St.withStdHuff
  simp only [Std.Legacy.Range.forIn_eq_forIn_range']
  refine forIn_inv (Same st) _ ?_ _ _ ⟨rfl, rfl, rfl, rfl⟩
  intro i b h
  by_cases h1 : (b.dc.getD i none).isNone = true <;> by_cases h2 : (b.ac.getD i none).isNone = true <;>
    simp only [h1, h2, ite_true] <;> exact ⟨_, rfl, h⟩

/-- An `Except` loop whose body keeps `P` in every state it hands on keeps `P`. -/
theorem forIn_except_inv {α β ε : Type} (P : β → Prop) (f : α → β → Except ε (ForInStep β))
    (h : ∀ a b s, P b → f a b = .ok s → P s.value)
    (l : List α) (b r : β) (hb : P b) (hr : forIn l b f = .ok r) : P r := by
  induction l generalizing b with
  | nil => cases hr; exact hb
  | cons a l ih =>
    rw [List.forIn_cons] at hr
    cases hf : f a b with
    | error e => rw [hf] at hr; cases hr
    | ok s =>
      rw [hf] at hr
      cases s with
      | done b' => cases hr; exact h a b _ hb hf
      | yield b' => exact ih b' (h a b _ hb hf) hr

/-- An error ends the computation. -/
theorem error_bind {α β ε : Type} (e : ε) (k : β → Except ε α) :
    (Except.error e).bind k = .error e := rfl

/-- What follows a check that passed. -/
theorem of_check {α ε : Type} {c : Prop} [Decidable c] {e : ε} {x : Except ε α} {r : α}
    (h : (if c then .error e else x) = .ok r) : ¬c ∧ x = .ok r := by
  by_cases hc : c
  · rw [ite_eq_left hc] at h; cases h
  · rw [ite_eq_right hc] at h; exact ⟨hc, h⟩

/-- What follows a step that succeeded. -/
theorem of_step {α β ε : Type} {x : Except ε β} {k : β → Except ε α} {r : α}
    (h : x.bind k = .ok r) : ∃ v, x = .ok v ∧ k v = .ok r := by
  cases x with
  | error e => cases h
  | ok v => exact ⟨v, rfl, h⟩

/-- A `DHT` segment changes the Huffman tables only. -/
theorem same_parseDHT {d : ByteArray} {a e : Nat} {st st' : St}
    (h : parseDHT d a e st = .ok st') : Same st st' := by
  unfold parseDHT at h
  simp only [Std.Legacy.Range.forIn_eq_forIn_range', bind, Except.bind, pure, Except.pure, throw,
    throwThe, MonadExceptOf.throw] at h
  split at h
  · cases h
  · rename_i v hv
    cases h
    refine forIn_except_inv (fun s => Same st s.2) _ ?_ _ _ _ ⟨rfl, rfl, rfl, rfl⟩ hv
    intro i b s hb hf
    repeat' split at hf
    all_goals first | (cases hf; done) | (cases hf; exact hb)

/-- A frame header starts the count: no scan yet, at most four components to decode. -/
theorem bounded_parseSOF {limits : Limits} {d : ByteArray} {a len : Nat} {st st' : St} {prog : Bool}
    {scale : Nat} (h0 : Bounded st) (h : parseSOF limits d a len st prog scale = .ok st') :
    Bounded st' := by
  unfold parseSOF at h
  simp only [bind, pure, Except.pure, throw, throwThe, MonadExceptOf.throw, error_bind] at h
  obtain ⟨hf, h⟩ := of_check h
  have hs : st.scans = 0 := by
    unfold Bounded at h0
    cases hfr : st.frame with
    | none => rw [hfr] at h0; exact h0.2
    | some f => simp [hfr] at hf
  obtain ⟨_, h⟩ := of_check h
  obtain ⟨_, h⟩ := of_check h
  obtain ⟨_, h⟩ := of_check h
  obtain ⟨_, h⟩ := of_check h
  obtain ⟨hnf, h⟩ := of_check h
  obtain ⟨_, h⟩ := of_check h
  obtain ⟨_, h⟩ := of_check h
  obtain ⟨_, _, h⟩ := of_step h
  obtain ⟨_, h⟩ := of_check h
  obtain ⟨_, _, h⟩ := of_step h
  obtain ⟨_, h⟩ := of_check h
  obtain ⟨_, h⟩ := of_check h
  obtain ⟨_, h⟩ := of_check h
  cases h
  refine ⟨h0.1, fun _ => ?_⟩
  simp only [hs, Array.count_replicate_self]
  omega

/-- A sequential scan is counted only when it decodes a component for the first time. -/
theorem bounded_parseSOS {d : ByteArray} {a len e q : Nat} {st st' : St} (h0 : Bounded st)
    (h : parseSOS d a len e st = .ok (st', q)) : Bounded st' := by
  obtain ⟨s1, s2, s3, s4⟩ := same_withStdHuff st
  unfold parseSOS at h
  simp only [bind, Except.bind, pure, Except.pure, throw, throwThe, MonadExceptOf.throw] at h
  cases hf : st.frame with
  | none => simp only [hf] at h; cases h
  | some f =>
  simp only [hf] at h
  split at h
  · cases h
  split at h
  · cases h
  rename_i v _
  split at h
  · cases h
  split at h
  · cases h; exact h0.congr s1 s2 s3 s4
  · rename_i hany
    cases h
    unfold Bounded at h0 ⊢
    simp only [s1, s2, s3, s4, hf] at h0 hany ⊢
    refine ⟨h0.1, fun hp => ?_⟩
    have h1 := h0.2 hp
    have h2 := (count_foldl v.toList st.done).2 (by
      simp only [Bool.not_eq_true, Bool.not_eq_false', Array.any_eq_true'] at hany
      obtain ⟨c, hc, hd⟩ := hany
      exact ⟨c, Array.mem_toList_iff.2 hc, by simpa using hd⟩)
    rw [← Array.foldl_toList]
    omega

/-- A progressive scan leaves the frame alone and keeps the visited blocks under the bound. -/
theorem frame_parseSOSProg {d : ByteArray} {f : Frame} {a len e q : Nat} {st st' : St}
    (h : parseSOSProg d f a len e st = .ok (st', q)) :
    st'.frame = st.frame ∧ st'.visits ≤ maxVisits := by
  unfold parseSOSProg at h
  simp only [bind, pure, Except.pure, throw, throwThe, MonadExceptOf.throw, error_bind] at h
  obtain ⟨_, h⟩ := of_check h
  obtain ⟨_, h⟩ := of_check h
  obtain ⟨_, _, h⟩ := of_step h
  obtain ⟨_, h⟩ := of_check h
  obtain ⟨hv, h⟩ := of_check h
  obtain ⟨_, _, h⟩ := of_step h
  obtain ⟨_, _, h⟩ := of_step h
  cases h
  refine ⟨rfl, Nat.le_trans ?_ (Nat.le_of_not_lt hv)⟩
  exact Nat.add_le_add_left (Nat.mul_le_mul_right _ (Nat.min_le_left _ _)) _

/-- A scan keeps the bound. -/
theorem bounded_parseScan {d : ByteArray} {a len e q : Nat} {st st' : St} (h0 : Bounded st)
    (h : parseScan d a len e st = .ok (st', q)) : Bounded st' := by
  unfold parseScan at h
  split at h
  · rename_i f hf
    split at h
    · rename_i hp
      split at h
      · cases h
      · obtain ⟨h1, h2⟩ := frame_parseSOSProg h
        unfold Bounded
        rw [h1, hf]
        refine ⟨h2, fun hp' => ?_⟩
        rw [hp] at hp'; cases hp'
    · exact bounded_parseSOS h0 h
  · cases h

/-- The marker loop keeps the bound. -/
theorem bounded_segLoop {limits : Limits} {d : ByteArray} {scale : Nat} (fuel : Nat) :
    ∀ {pos : Nat} {st st' : St}, Bounded st → segLoop limits d scale fuel pos st = .ok st' →
      Bounded st' := by
  induction fuel with
  | zero => intro pos st st' h0 h; cases h; exact h0
  | succ n ih =>
    intro pos st st' h0 h
    unfold segLoop at h
    dsimp only at h
    by_cases h1 : st.complete = true
    · rw [ite_eq_left h1] at h; cases h; exact h0
    rw [ite_eq_right h1] at h
    cases hm : nextMarker d d.size pos with
    | none => rw [hm] at h; cases h; exact h0
    | some r =>
    obtain ⟨m, p⟩ := r
    rw [hm] at h
    dsimp only at h
    generalize rd16 d p = len at h
    by_cases h2 : m = 0xD9
    · rw [ite_eq_left h2] at h; cases h; exact h0
    rw [ite_eq_right h2] at h
    by_cases h3 : (0xD0 ≤ m ∧ m ≤ 0xD8) ∨ m = 0x01
    · rw [ite_eq_left h3] at h; exact ih h0 h
    rw [ite_eq_right h3] at h
    obtain ⟨_, h⟩ := of_check h
    by_cases h4 : d.size < p + 2 ∨ d.size < p + len
    · rw [ite_eq_left h4] at h
      split at h
      · cases h
      · cases h; exact h0
    rw [ite_eq_right h4] at h
    by_cases h5 : m = 0xC0 ∨ m = 0xC1 ∨ m = 0xC2
    · rw [ite_eq_left h5] at h
      split at h
      · exact ih (bounded_parseSOF h0 ‹_›) h
      · cases h
    rw [ite_eq_right h5] at h
    by_cases h6 : m = 0xC4
    · rw [ite_eq_left h6] at h
      split at h
      · rename_i hd
        have hs := same_parseDHT hd
        exact ih (h0.congr hs.1 hs.2.1 hs.2.2.1 hs.2.2.2) h
      · cases h
    rw [ite_eq_right h6] at h
    by_cases h7 : m = 0xDB
    · rw [ite_eq_left h7] at h
      split at h
      · exact ih (by exact h0.congr rfl rfl rfl rfl) h
      · cases h
    rw [ite_eq_right h7] at h
    by_cases h8 : m = 0xDD
    · rw [ite_eq_left h8] at h
      have h := (of_check h).2
      exact ih (by exact h0.congr rfl rfl rfl rfl) h
    rw [ite_eq_right h8] at h
    by_cases h9 : m = 0xDA
    · rw [ite_eq_left h9] at h
      split at h
      · exact ih (bounded_parseScan h0 ‹_›) h
      · cases h
    rw [ite_eq_right h9] at h
    obtain ⟨_, h⟩ := of_check h
    obtain ⟨_, h⟩ := of_check h
    by_cases h10 : m = 0xE0
    · rw [ite_eq_left h10] at h
      exact ih (by exact h0.congr rfl rfl rfl rfl) h
    rw [ite_eq_right h10] at h
    by_cases h11 : m = 0xEE
    · rw [ite_eq_left h11] at h
      refine ih ?_ h
      split
      · exact h0.congr rfl rfl rfl rfl
      · exact h0
    rw [ite_eq_right h11] at h
    exact ih h0 h

/-- What the marker loop hands on keeps the bound through the output pass. -/
theorem bounded_decodePlanes {limits : Limits} {d : ByteArray} {scale : Nat} {st : St}
    (h : decodePlanes limits d scale = .ok st) : Bounded st := by
  unfold decodePlanes at h
  dsimp only at h
  split at h
  · cases h
  · cases hs : segLoop limits d scale d.size (skipWs d d.size 0 + 2) {} with
    | error e => rw [hs] at h; cases h
    | ok s =>
      rw [hs] at h
      have hb : Bounded s := bounded_segLoop _ ⟨Nat.zero_le _, rfl⟩ hs
      cases h
      have hfl : Same s s.flush := by
        unfold St.flush; repeat' split
        all_goals exact ⟨rfl, rfl, rfl, rfl⟩
      exact hb.congr hfl.1 hfl.2.1 hfl.2.2.1 hfl.2.2.2

/-- **At most four scans of a sequential JPEG are decoded**, whatever its data repeats: each
decoded scan holds a component that no earlier one held, and a frame has at most four. (A
progressive frame: at most `maxScans`.) -/
theorem decodePlanes_scans {limits : Limits} {d : ByteArray} {scale : Nat} {st : St} {f : Frame}
    (h : decodePlanes limits d scale = .ok st) (hf : st.frame = some f) (hp : f.prog = false) :
    st.scans ≤ 4 := by
  have hb := (bounded_decodePlanes h).2
  rw [hf] at hb
  have := hb hp
  omega

/-- **The progressive scans of a decoded JPEG visit at most `maxVisits` blocks together**, whatever
the number of scans and however few bytes an end-of-band run takes. -/
theorem decodePlanes_visits {limits : Limits} {d : ByteArray} {scale : Nat} {st : St}
    (h : decodePlanes limits d scale = .ok st) : st.visits ≤ maxVisits :=
  (bounded_decodePlanes h).1

end LeanPdf.Spec.DctScan
