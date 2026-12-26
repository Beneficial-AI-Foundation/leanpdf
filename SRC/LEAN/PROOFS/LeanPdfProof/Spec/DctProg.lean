import LeanPdfProof.Spec.DctScan

/-!
# Work of the progressive JPEG scans (task 29.18a)

Plan.md §3 (quarantine zone; design rule 2, bounded work), §5.1 (reference definition, efficient
implementation, equivalence). `progScan_eq_full`: the decoder of a progressive scan returns what
`progScanFull` returns, the decoder before task 29.18a, which walks every MCU of the frame whatever
the data. Two shortcuts are justified:

* the walk stops at the first row after which no MCU can change anything: the data ran short, and
  there is no restart interval or no `RSTn` where the reader stands (`settled`);
* a block inside an end-of-band run whose band is zero (`bandZero`, a few bytes read) has no
  correction bit to read, so only the run is counted down (`acRefine_eq`, `idle_eq`).
-/

namespace LeanPdf.Spec.DctProg

open LeanPdf LeanPdf.Quarantine.DCT

/-! ## The reference -/

/-- **The reference** for `acRefine`: every coefficient of the band is looked at. -/
def acRefineFull (d : ByteArray) (lut : Array UInt32) (ss se al eob : Nat) (l : CLay) (base : Nat)
    (br : BR) (coef : ByteArray) : BR × Nat × ByteArray :=
  let (br, k, eob, coef) := if eob = 0 then refLoop d lut se al l base 64 ss br coef
    else (br, ss, eob, coef)
  if 0 < eob then
    let (br, coef) := refTail d se al l base 64 k br coef
    (br, eob - 1, coef)
  else (br, 0, coef)


/-- **The reference** for `progMCU`, with `acRefineFull`. -/
def progMCUFull (d : ByteArray) (cs : Array SComp) (mode : PMode) (ss se al my mx : Nat) (br : BR) (preds : Array Int) (eob : Nat)
    (coef : ByteArray) : Except Error (BR × Array Int × Nat × ByteArray) := do
  let mut br := br
  let mut preds := preds
  let mut eob := eob
  let mut coef := coef
  for ci in [0:cs.size] do
    let c := cs.getD ci default
    for by_ in [0:c.v] do
      for bx in [0:c.h] do
        let base := c.off + ((my * c.v + by_) * c.stride + (mx * c.h + bx)) * c.lay.bb
        match mode with
        | .dcFirst =>
          let r := dcFirst d c.dc.get al br (preds.getD ci 0) c.lay coef base
          if r.2.1 < -2147483648 ∨ 2147483647 < r.2.1 then
            throw (bad r.1.pos "DC coefficient out of range")
          br := r.1
          preds := preds.setIfInBounds ci r.2.1
          coef := r.2.2
        | .dcRefine =>
          let r := dcRefine d al br c.lay coef base
          br := r.1
          coef := r.2
        | .acFirst =>
          if 0 < eob then eob := eob - 1
          else
            let r := acFirstLoop d c.ac.get se al c.lay base 64 ss br coef
            br := r.1
            eob := r.2.1
            coef := r.2.2
        | .acRefine =>
          let r := acRefineFull d c.ac.get ss se al eob c.lay base br coef
          br := r.1
          eob := r.2.1
          coef := r.2.2
  return (br, preds, eob, coef)

/-- **The reference** for `progScan`: every MCU of the frame is walked. -/
def progScanFull (d : ByteArray) (cs : Array SComp) (mode : PMode) (ss se al mcusX mcusY ri pos : Nat)
    (coef : ByteArray) (rowDiv : Nat := 1) : Except Error (ByteArray × Nat × Nat) := do
  let mut br : BR := { pos }
  let mut preds : Array Int := Array.replicate cs.size 0
  let mut eob := 0
  let mut coef := coef
  let mut m := 0
  let mut lastGood := 0
  for my in [0:mcusY] do
    for mx in [0:mcusX] do
      if !br.short then lastGood := my / rowDiv
      if 0 < ri ∧ 0 < m ∧ m % ri = 0 then
        let ins := br.short
        br := restart d br
        if br.stop then br := { br with insuf := ins }
        preds := Array.replicate cs.size 0
        eob := 0
      m := m + 1
      if !br.short then
        let r ← progMCUFull d cs mode ss se al my mx br preds eob coef
        br := r.1
        preds := r.2.1
        eob := r.2.2.1
        coef := r.2.2.2
  return (coef, br.pos, lastGood)


/-! ## Blocks with nothing to refine -/

/-- A read at a machine index is the read at its value. -/
theorem uget_eq {b : ByteArray} {i : USize} {n : Nat} (h : i.toNat < b.size) (hn : i.toNat = n)
    (h' : n < b.size) : b.uget i h = b.get n h' := by subst hn; rfl

/-- A byte inside the array. -/
theorem rdB_eq {b : ByteArray} {i : Nat} (h : i < b.size) : rdB b i = b.get i h := by
  unfold rdB; exact dite_eq_left h

/-- What `clearFrom` answers `true` to: the bits of `m` from `i` on are clear in `cb`. -/
theorem clearFrom_sound (m cb : ByteArray) (o : USize) (hs : o.toNat + m.size < 4294967296) (i : USize) (h : clearFrom m cb o i = true) :
    ∀ j, i.toNat ≤ j → j < m.size → rdB cb (o.toNat + j) &&& rdB m j = 0 := by
  have hsz : (4294967296 : Nat) ≤ USize.size := USize.le_size
  have hm : m.usize.toNat = m.size := by
    simp only [ByteArray.usize, USize.toNat_ofNat']
    exact Nat.mod_eq_of_lt (Nat.lt_of_lt_of_le (by omega) hsz)
  induction i using clearFrom.induct (m := m) (cb := cb) (o := o) with
  | case1 i h1 h2 h3 ih =>
    unfold clearFrom at h
    rw [dite_eq_left h1, dite_eq_left h2, ite_eq_left h3] at h
    have hi : i.toNat < m.size := usize_lt h1
    have hi1 : (i + 1).toNat = i.toNat + 1 := by
      rw [USize.toNat_add, USize.toNat_one]
      exact Nat.mod_eq_of_lt (Nat.lt_of_lt_of_le (by omega) hsz)
    have hoi : (o + i).toNat = o.toNat + i.toNat := by
      rw [USize.toNat_add]
      exact Nat.mod_eq_of_lt (Nat.lt_of_lt_of_le (by omega) hsz)
    intro j hj hjm
    by_cases hji : j = i.toNat
    · subst hji
      have h4 := usize_lt h2
      rw [hoi] at h4
      rw [rdB_eq h4, rdB_eq hi]
      rw [← uget_eq (usize_lt h2) hoi h4]; exact h3
    · exact ih h j (by omega) hjm
  | case2 i h1 h2 h3 => unfold clearFrom at h; rw [dite_eq_left h1, dite_eq_left h2, ite_eq_right h3] at h; cases h
  | case3 i h1 h2 => unfold clearFrom at h; rw [dite_eq_left h1, dite_eq_right h2] at h; cases h
  | case4 i h1 =>
    intro j hj hjm
    exfalso; apply h1; rw [USize.lt_iff_toNat_lt, hm]; omega

/-- `bandZero` says that the bits of the mask are clear in the block. -/
theorem bandZero_sound {m cb : ByteArray} {base : Nat} (h : bandZero m cb base = true) :
    0 < m.size ∧ ∀ j, j < m.size → rdB cb (base + j) &&& rdB m j = 0 := by
  unfold bandZero at h
  split at h
  · rename_i h1
    have hsz : (4294967296 : Nat) ≤ USize.size := USize.le_size
    have hb : base.toUSize.toNat = base := by
      simp only [Nat.toUSize, USize.toNat_ofNat']
      exact Nat.mod_eq_of_lt (Nat.lt_of_lt_of_le (by omega) hsz)
    refine ⟨h1.1, fun j hj => ?_⟩
    have := clearFrom_sound m cb base.toUSize (by rw [hb]; exact h1.2) 0 h j (by simp) hj
    rwa [hb] at this
  · cases h

/-- The two byte readers agree. -/
theorem rd_eq_rdB (b : ByteArray) (i : Nat) : rd b i = (rdB b i).toNat := by
  by_cases h : i < b.size
  · rw [rdB_eq h]; unfold rd; exact dite_eq_left h
  · unfold rd rdB; rw [dite_eq_right h, dite_eq_right h]; rfl

/-- A byte other than zero lies in the array. -/
theorem rdB_pos {b : ByteArray} {i : Nat} (h : rdB b i ≠ 0) : i < b.size := by
  by_cases hi : i < b.size
  · exact hi
  · exact absurd (show rdB b i = 0 by unfold rdB; exact dite_eq_right hi) h

/-- **A block that passes the test has only zeros in the band.** -/
theorem band_cget {l : CLay} {ss se : Nat} {cb : ByteArray} {base k : Nat}
    (h : bandZero (bandMask l ss se) cb base = true) (h1 : ss ≤ k) (h2 : k ≤ se) :
    cget l cb base (natural.getD k 63) = 0 := by
  obtain ⟨hp, hz⟩ := bandZero_sound h
  unfold bandMask at hp hz
  dsimp only at hp hz
  by_cases hc : bandCovers l (bandBits l ss se) ss se = true
  · simp only [hc, ite_true] at hp hz
    generalize bandBits l ss se = m at *
    unfold bandCovers at hc
    simp only [Bool.and_eq_true, decide_eq_true_eq, List.all_eq_true, List.mem_range] at hc
    have hk := hc.2 k (by omega)
    simp only [h1, h2, and_self, decide_true, Bool.not_true, Bool.false_or] at hk
    generalize natural.getD k 63 = p at hk ⊢
    unfold cget
    dsimp only
    by_cases hs : l.slot.getD p 64 < 64
    · simp only [hs, ite_true, Bool.and_eq_true, beq_iff_eq] at hk ⊢
      have z : ∀ i, rdB m i = 255 → rd cb (base + i) = 0 := by
        intro i hi
        have := hz i (rdB_pos (by rw [hi]; decide))
        rw [hi] at this
        rw [rd_eq_rdB]
        have h3 : rdB cb (base + i) = 0 := by
          generalize rdB cb (base + i) = x at this
          have h4 := congrArg UInt8.toNat this
          rw [UInt8.toNat_and, show (255 : UInt8).toNat = 2 ^ 8 - 1 from rfl,
            Nat.and_two_pow_sub_one_eq_mod, Nat.mod_eq_of_lt x.toNat_lt] at h4
          exact UInt8.toNat_inj.1 h4
        rw [h3]; rfl
      rw [z _ hk.1, show base + 2 * l.slot.getD p 64 + 1 = base + (2 * l.slot.getD p 64 + 1) by omega,
        z _ hk.2]
      rfl
    · simp only [hs, ite_false, beq_iff_eq] at hk ⊢
      have h0 : rdB m (2 * l.nk + p / 8) ≠ 0 := by
        intro h0; rw [rd_eq_rdB, h0] at hk; simp at hk
      have := hz _ (rdB_pos h0)
      rw [← Nat.add_assoc] at this
      have h3 : rd cb (base + 2 * l.nk + p / 8) >>> (p % 8) % 2 ≠ 1 := by
        intro h4
        have h5 := congrArg UInt8.toNat this
        rw [UInt8.toNat_and, ← rd_eq_rdB, ← rd_eq_rdB] at h5
        have h6 := congrArg (fun x => x.testBit (p % 8)) h5
        simp only [Nat.testBit_and] at h6
        simp only [Nat.testBit_eq_decide_div_mod_eq, ← Nat.shiftRight_eq_div_pow] at h6
        rw [hk, h4] at h6
        simp at h6
      simp only [h3, ite_false]
  · rw [ite_eq_right hc] at hp
    exact absurd hp (Nat.lt_irrefl 0)

/-- Over zeros the refinement after an end of band reads and changes nothing. -/
theorem refTail_zero {d : ByteArray} {se al : Nat} {l : CLay} {base : Nat} {br : BR} {coef : ByteArray} :
    ∀ (fuel k : Nat), (∀ j, k ≤ j → j ≤ se → cget l coef base (natural.getD j 63) = 0) →
      refTail d se al l base fuel k br coef = (br, coef) := by
  intro fuel
  induction fuel with
  | zero => intros; rfl
  | succ n ih =>
    intro k h
    unfold refTail
    by_cases hk : se < k
    · rw [ite_eq_left hk]
    · rw [ite_eq_right hk]
      dsimp only
      rw [h k (Nat.le_refl _) (by omega)]
      simp only [ne_eq, not_true_eq_false, ite_false]
      exact ih (k + 1) fun j h1 h2 => h j (by omega) h2

/-- **The refinement of a block with the shortcut is the refinement without it.** -/
theorem acRefine_eq (d : ByteArray) (lut : Array UInt32) (ss se al eob : Nat) (l : CLay) (base : Nat)
    (br : BR) (coef : ByteArray) :
    acRefine d lut ss se al eob l (bandMask l ss se) base br coef =
      acRefineFull d lut ss se al eob l base br coef := by
  unfold acRefine acRefineFull
  generalize 64 = fuel
  generalize (if eob = 0 then refLoop d lut se al l base fuel ss br coef else (br, ss, eob, coef)) = r
  obtain ⟨br, k, eob, coef⟩ := r
  dsimp only
  have hz : (k == ss && bandZero (bandMask l ss se) coef base) = true →
      refTail d se al l base fuel k br coef = (br, coef) := by
    intro hz
    simp only [Bool.and_eq_true, beq_iff_eq] at hz
    obtain ⟨rfl, hz⟩ := hz
    exact refTail_zero fuel k fun j h1 h2 => band_cget hz h1 h2
  generalize refTail d se al l base fuel k br coef = t at hz ⊢
  by_cases h : 0 < eob
  · rw [ite_eq_left h, ite_eq_left h]
    split
    · rename_i h1; rw [hz h1]
    · rfl
  · rw [ite_eq_right h, ite_eq_right h]

/-- A block inside an end-of-band run whose band is zero: only the run changes. -/
theorem acRefine_idle {d : ByteArray} {lut : Array UInt32} {ss se al eob : Nat} {l : CLay} {base : Nat}
    {br : BR} {coef : ByteArray} (he : 0 < eob) (hz : bandZero (bandMask l ss se) coef base = true) :
    acRefineFull d lut ss se al eob l base br coef = (br, eob - 1, coef) := by
  unfold acRefineFull
  generalize 64 = fuel
  rw [ite_eq_right (show ¬eob = 0 by omega)]
  dsimp only
  rw [ite_eq_left he, refTail_zero fuel ss fun j h1 h2 => band_cget hz h1 h2]

/-! ## The early stop -/

/-- Two `Except` loops over one list whose bodies fail together or keep the relation `R`; the second
may stop early, after which (`D`) the first neither fails nor leaves `D`. -/
theorem forIn_relE {α β γ ε : Type} (R D : β → γ → Prop)
    (f : α → β → Except ε (ForInStep β)) (g : α → γ → Except ε (ForInStep γ))
    (h : ∀ a b c, R b c →
      (∃ e, f a b = .error e ∧ g a c = .error e) ∨
      (∃ b' c', f a b = .ok (.yield b') ∧ g a c = .ok (.yield c') ∧ R b' c') ∨
      (g a c = .ok (.done c) ∧ D b c))
    (hD : ∀ a b c, D b c → ∃ b', f a b = .ok (.yield b') ∧ D b' c)
    (l : List α) (b : β) (c : γ) (hr : R b c) :
    (∃ e, forIn l b f = .error e ∧ forIn l c g = .error e) ∨
      ∃ b' c', forIn l b f = .ok b' ∧ forIn l c g = .ok c' ∧ (R b' c' ∨ D b' c') := by
  have hDl : ∀ (l : List α) (b : β) (c : γ), D b c → ∃ b', forIn l b f = .ok b' ∧ D b' c := by
    intro l
    induction l with
    | nil => intro b c h; exact ⟨b, rfl, h⟩
    | cons a l ih =>
      intro b c hd
      obtain ⟨b', h1, h2⟩ := hD a b c hd
      obtain ⟨b'', h3, h4⟩ := ih b' c h2
      exact ⟨b'', by rw [List.forIn_cons, h1]; exact h3, h4⟩
  induction l generalizing b c with
  | nil => exact .inr ⟨b, c, rfl, rfl, .inl hr⟩
  | cons a l ih =>
    rcases h a b c hr with ⟨e, h1, h2⟩ | ⟨b', c', h1, h2, h3⟩ | ⟨h1, h2⟩
    · exact .inl ⟨e, by rw [List.forIn_cons, h1]; rfl, by rw [List.forIn_cons, h2]; rfl⟩
    · rcases ih b' c' h3 with ⟨e, h4, h5⟩ | ⟨b'', c'', h4, h5, h6⟩
      · exact .inl ⟨e, by rw [List.forIn_cons, h1]; exact h4, by rw [List.forIn_cons, h2]; exact h5⟩
      · exact .inr ⟨b'', c'', by rw [List.forIn_cons, h1]; exact h4,
          by rw [List.forIn_cons, h2]; exact h5, h6⟩
    · obtain ⟨b', h3, h4⟩ := hDl (a :: l) b c h2
      exact .inr ⟨b', c, h3, by rw [List.forIn_cons, h1]; rfl, .inr h4⟩

/-- One MCU, whatever the masks save. -/
theorem progMCU_eq (d : ByteArray) (cs : Array SComp) (mode : PMode) (ss se al my mx : Nat) (br : BR)
    (preds : Array Int) (eob : Nat) (coef : ByteArray) :
    progMCU d cs (cs.map fun c => bandMask c.lay ss se) (bandMask (default : SComp).lay ss se) mode
        ss se al my mx br preds eob coef =
      progMCUFull d cs mode ss se al my mx br preds eob coef := by
  have h : ∀ ci, (cs.map fun c => bandMask c.lay ss se).getD ci (bandMask (default : SComp).lay ss se) =
      bandMask (cs.getD ci default).lay ss se := by
    intro ci
    by_cases hi : ci < cs.size <;> simp [Array.getD, hi]
  unfold progMCU progMCUFull
  cases mode <;> simp only [h, acRefine_eq]

/-- Is the MCU a block inside an end-of-band run with nothing to decode or refine? -/
abbrev idle (cs : Array SComp) (mode : PMode) (ss se my mx : Nat) (br : BR) (eob : Nat)
    (coef : ByteArray) : Bool :=
  decide (0 < eob) && !br.short &&
      decide (cs.size = 1 ∧ (cs.getD 0 default).h = 1 ∧ (cs.getD 0 default).v = 1) &&
      (mode == .acFirst || (mode == .acRefine &&
        bandZero (bandMask (cs.getD 0 default).lay ss se) coef
          ((cs.getD 0 default).off + (my * (cs.getD 0 default).stride + mx) *
            (cs.getD 0 default).lay.bb)))

/-- An idle MCU changes the end-of-band run only. -/
theorem idle_eq {d : ByteArray} {cs : Array SComp} {mode : PMode} {ss se al my mx : Nat} {br : BR}
    {preds : Array Int} {eob : Nat} {coef : ByteArray}
    (h : idle cs mode ss se my mx br eob coef = true) :
    br.short = false ∧ progMCUFull d cs mode ss se al my mx br preds eob coef = .ok (br, preds, eob - 1, coef) := by
  unfold idle at h
  simp only [Bool.and_eq_true, Bool.or_eq_true, decide_eq_true_eq, Bool.not_eq_true', beq_iff_eq] at h
  obtain ⟨⟨⟨he, hs⟩, h1, h2, h3⟩, hm⟩ := h
  refine ⟨hs, ?_⟩
  unfold progMCUFull
  simp only [Std.Legacy.Range.forIn_eq_forIn_range', Std.Legacy.Range.size, h1, h2, h3,
    Nat.sub_zero, Nat.add_sub_cancel, Nat.div_one, List.range'_one, List.forIn_cons, List.forIn_nil]
  rcases hm with rfl | ⟨rfl, hz⟩
  · simp only [he, ite_true]
    rfl
  · rw [show my * 1 + 0 = my by omega, show mx * 1 + 0 = mx by omega]
    simp only [acRefine_idle he hz]
    rfl

/-- What follows the restart in one MCU step is the same in both decoders. -/
theorem tail_eq (d : ByteArray) (cs : Array SComp) (mode : PMode) (ss se al my mx : Nat) (br : BR)
    (preds : Array Int) (eob : Nat) (coef : ByteArray) (m lg : Nat) :
    (if idle cs mode ss se my mx br eob coef = true then
      (pure (.yield (br, preds, eob - 1, coef, m, lg)) :
        Except Error (ForInStep (BR × Array Int × Nat × ByteArray × Nat × Nat)))
    else if (!br.short) = true then do
      let r ← progMCU d cs (cs.map fun c => bandMask c.lay ss se) (bandMask (default : SComp).lay ss se)
        mode ss se al my mx br preds eob coef
      pure (.yield (r.1, r.2.1, r.2.2.1, r.2.2.2, m, lg))
    else pure (.yield (br, preds, eob, coef, m, lg))) =
    if (!br.short) = true then do
      let r ← progMCUFull d cs mode ss se al my mx br preds eob coef
      pure (.yield (r.1, r.2.1, r.2.2.1, r.2.2.2, m, lg))
    else pure (.yield (br, preds, eob, coef, m, lg)) := by
  by_cases h : idle cs mode ss se my mx br eob coef = true
  · obtain ⟨h1, h2⟩ := idle_eq (d := d) (al := al) (preds := preds) h
    rw [ite_eq_left h, ite_eq_left (by rw [h1]; rfl), h2]
    rfl
  · rw [ite_eq_right h, progMCU_eq]

/-- `settled` depends on the position alone. -/
theorem settled_congr {d : ByteArray} {br br' : BR} (h : br'.pos = br.pos) : settled d br' = settled d br := by
  unfold settled restart; rw [h]

/-- The state of the walk: reader, predictions, end-of-band run, coefficients, MCU count and last row
with data. -/
abbrev PSt := BR × Array Int × Nat × ByteArray × Nat × Nat

/-- The states after the stop: the reference can change neither coefficients, position nor last row. -/
def Over (d : ByteArray) (ri : Nat) (s t : PSt) : Prop :=
  s.2.2.2.1 = t.2.2.2.1 ∧ s.1.pos = t.1.pos ∧ s.2.2.2.2.2 = t.2.2.2.2.2 ∧ s.1.short = true ∧
    (ri = 0 ∨ settled d s.1 = true)

/-- A loop in `Except` whose body neither fails nor stops and keeps `P` keeps `P`. -/
theorem forIn_invE {α β ε : Type} (P : β → Prop) (f : α → β → Except ε (ForInStep β))
    (h : ∀ a b, P b → ∃ b', f a b = .ok (.yield b') ∧ P b') (l : List α) (b : β) (hb : P b) :
    ∃ b', forIn l b f = .ok b' ∧ P b' := by
  induction l generalizing b with
  | nil => exact ⟨b, rfl, hb⟩
  | cons a l ih =>
    obtain ⟨b', h1, h2⟩ := h a b hb
    obtain ⟨b'', h3, h4⟩ := ih b' h2
    exact ⟨b'', by rw [List.forIn_cons, h1]; exact h3, h4⟩

/-- A step computed the same way on both sides. -/
theorem yield_or {D : PSt → PSt → Prop} {s : PSt} (x : Except Error PSt) :
    let g : Except Error (ForInStep PSt) := x.bind fun s =>
      pure (.yield (s.1, s.2.1, s.2.2.1, s.2.2.2.1, s.2.2.2.2.1, s.2.2.2.2.2))
    (∃ e, g = .error e ∧ g = .error e) ∨ (∃ b c, g = .ok (.yield b) ∧ g = .ok (.yield c) ∧ b = c) ∨
      (g = .ok (.done s) ∧ D s s) := by
  cases x with
  | error e => exact .inl ⟨e, rfl, rfl⟩
  | ok v => exact .inr (.inl ⟨v, v, rfl, rfl, rfl⟩)

/-- A row of the reference in which every step keeps `P`. -/
theorem inv_step {P : PSt → Prop} {f : Nat → PSt → Except Error (ForInStep PSt)} {l : List Nat} {s : PSt}
    (h : ∀ a b, P b → ∃ b', f a b = .ok (.yield b') ∧ P b') (hs : P s) :
    ∃ b', ((forIn l s f : Except Error PSt).bind fun s =>
      pure (ForInStep.yield (s.1, s.2.1, s.2.2.1, s.2.2.2.1, s.2.2.2.2.1, s.2.2.2.2.2))) = .ok (ForInStep.yield b') ∧ P b' := by
  obtain ⟨v, h1, h2⟩ := forIn_invE P f h l s hs
  exact ⟨v, by rw [h1]; rfl, h2⟩

/-- **The shortcuts change nothing**: `progScan` returns the coefficients, the position and the last
row of the walk over every MCU, or the same error. -/
theorem progScan_eq_full (d : ByteArray) (cs : Array SComp) (mode : PMode)
    (ss se al mcusX mcusY ri pos : Nat) (coef : ByteArray) (rowDiv : Nat) :
    progScan d cs mode ss se al mcusX mcusY ri pos coef rowDiv =
      progScanFull d cs mode ss se al mcusX mcusY ri pos coef rowDiv := by
  unfold progScan progScanFull
  simp only [Std.Legacy.Range.forIn_eq_forIn_range']
  simp only [tail_eq]
  refine (?_ : ∀ (x y : Except Error PSt), ((∃ e, x = .error e ∧ y = .error e) ∨
      ∃ s t, x = .ok s ∧ y = .ok t ∧ (s = t ∨ Over d ri s t)) →
    (y.bind fun t => pure (t.2.2.2.1, t.1.pos, t.2.2.2.2.2)) =
      (x.bind fun s => pure (s.2.2.2.1, s.1.pos, s.2.2.2.2.2))) _ _
    (forIn_relE (fun s t => s = t) (Over d ri) _ _ ?_ ?_ _ _ _ ?_)
  · rintro x y (⟨e, rfl, rfl⟩ | ⟨s, t, rfl, rfl, rfl | ⟨h1, h2, h3, _⟩⟩)
    · rfl
    · rfl
    · show Except.ok _ = Except.ok _
      rw [h1, h2, h3]
  · rintro my s _ rfl
    by_cases hstop : (s.1.short && (ri == 0 || settled d s.1)) = true
    · right; right
      rw [ite_eq_left hstop]
      simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq] at hstop
      exact ⟨rfl, rfl, rfl, rfl, hstop.1, hstop.2⟩
    · rw [ite_eq_right hstop]
      exact yield_or _
  · rintro my s t h0
    refine inv_step ?_ h0
    clear h0 s
    rintro mx ⟨br, preds, eob, coef, m, lg⟩ ⟨h1, h2, h3, h4, h5⟩
    dsimp only at h1 h2 h3 h4 h5 ⊢
    simp only [h4, Bool.not_true]
    by_cases hr : 0 < ri ∧ 0 < m ∧ m % ri = 0
    · have hs := h5.resolve_left (by omega)
      have hs' := hs
      unfold settled at hs
      simp only [Bool.and_eq_true, beq_iff_eq] at hs
      have hb : ({ restart d br with stop := true, insuf := true } : BR).short = true := rfl
      simp only [hr, and_self, ite_true, hs.1, hb]
      refine ⟨_, rfl, h1, hs.2.trans h2, h3, hb, .inr ?_⟩
      exact (settled_congr (br := br) hs.2).trans hs'
    · simp only [hr, ite_false]
      exact ⟨_, rfl, h1, h2, h3, h4, h5⟩
  · rfl

end LeanPdf.Spec.DctProg
