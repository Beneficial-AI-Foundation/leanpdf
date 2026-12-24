import LeanPdfProof.Spec.DctProg

/-!
# The output pass of a progressive JPEG (task 29.18a)

Plan.md §3 (quarantine zone), §5.1 (reference definition, efficient implementation, equivalence).
The output pass visits every block of the frame whatever the scans held. `idctAll_eq_full` and
`smoothComp_eq_full`: its shortcuts for blocks of zeros (`greyBlock`) and for 1 × 1 blocks, which
need their DC only, give the planes of the passes before task 29.18a.
-/

namespace LeanPdf.Spec.DctOutput

open LeanPdf LeanPdf.Quarantine.DCT LeanPdf.Spec.DctProg

/-- **The reference** for `idctAll`: every block goes through the transform. -/
def idctAllFull (f : Frame) (coef : ByteArray) (qlat : Array (Array Int)) (buf : ByteArray) :
    ByteArray := Id.run do
  let mut buf := buf
  for ci in [0:f.comps.size] do
    let c := f.comps.getD ci default
    let off := f.offs.getD ci 0
    let st := f.bstride c
    let l := f.lays.getD ci {}
    let poff := f.poffs.getD ci 0
    let pst := f.pstride c
    let q := qlat.getD ci #[]
    for by_ in [0:f.mcusY * c.v] do
      for bx in [0:f.mcusX * c.h] do
        let base := off + (by_ * st + bx) * l.bb
        let blk := (Array.range 64).map fun i => cval l coef base i * g q i
        buf := idctScaled c.ss blk buf (poff + by_ * c.ss * pst + bx * c.ss) pst
  return buf


/-- **The reference** for `smoothComp`: every block is smoothed and transformed in full. -/
def smoothCompFull (f : Frame) (coef : ByteArray) (q : Array Int) (cb pb : Array Int)
    (lastGood ci : Nat) (buf : ByteArray) : ByteArray := Id.run do
  let c := f.comps.getD ci default
  let off := f.offs.getD ci 0
  let st := f.bstride c
  let l := f.lays.getD ci {}
  let poff := f.poffs.getD ci 0
  let pst := f.pstride c
  let hb := (f.dh c + 7) / 8
  let wb := (f.dw c + 7) / 8
  let lastI := f.mcusY - 1
  let lastCol := wb - 1
  let mut buf := buf
  for iy in [0:f.mcusY] do
    let blockRows := if iy < lastI then c.v else (if hb % c.v = 0 then c.v else hb % c.v)
    let bits := if lastGood < iy then pb else cb
    let chg := (List.range 9).all fun k => bits.getD (k + 1) 0 == -1
    for br in [0:blockRows] do
      let r := iy * c.v + br
      let rp := if 0 < br ∨ 0 < iy then r - 1 else r
      let rpp := if 1 < br ∨ 1 < iy then r - 2 else rp
      let rn := if br + 1 < blockRows ∨ iy < lastI then r + 1 else r
      let rnn := if br + 2 < blockRows ∨ iy + 1 < lastI then r + 2 else rn
      let rows := #[rpp, rp, r, rn, rnn]
      let mut cols : Array Nat := #[0, 0, 0, 0, 0]
      for b in [0:wb] do
        if b = 0 ∧ 0 < lastCol then cols := cols.setIfInBounds 3 1
        if b + 1 < lastCol then cols := cols.setIfInBounds 4 (b + 2)
        let cs := cols
        let dc := fun (i : Nat) =>
          let i := i - 1
          cget l coef (off + (rows.getD (i / 5) 0 * st + cs.getD (i % 5) 0) * l.bb) 0
        let base := off + (r * st + b) * l.bb
        let ws := (Array.range 64).map fun i => cval l coef base i
        let ws := smoothBlock ws dc q bits chg
        let blk := (Array.range 64).map fun i => g ws i * g q i
        buf := idctScaled c.ss blk buf (poff + r * c.ss * pst + b * c.ss) pst
        cols := #[cs.getD 1 0, cs.getD 2 0, cs.getD 3 0, cs.getD 4 0, cs.getD 4 0]
  return buf


set_option maxRecDepth 20000 in
/-- Every position of a block has a zig-zag index. -/
theorem natural_surj : ∀ p, p < 64 → ∃ k, k < 64 ∧ natural.getD k 63 = p := by decide

/-- A block that passes the test for the whole band has only zeros. -/
theorem coef_zero {l : CLay} {cb : ByteArray} {base : Nat}
    (h : bandZero (bandMask l 0 63) cb base = true) {p : Nat} (hp : p < 64) : cval l cb base p = 0 := by
  obtain ⟨k, hk, rfl⟩ := natural_surj p hp
  unfold cval
  rw [band_cget h (Nat.zero_le _) (by omega)]
  split <;> rfl

/-- Sixty-four zeros. -/
theorem map_zero {f : Nat → Int} (h : ∀ p, p < 64 → f p = 0) :
    (Array.range 64).map f = Array.replicate 64 0 := by
  apply Array.ext
  · simp
  · intro i h1 h2
    simp only [Array.getElem_map, Array.getElem_range, Array.getElem_replicate]
    exact h i (by simpa using h2)

/-- A block of zeros reads as zero. -/
theorem g_zero (n i : Nat) : g (Array.replicate n 0) i = 0 := by
  unfold g; by_cases h : i < n <;> simp [Array.getD, h]

set_option maxRecDepth 20000 in
/-- **The transform of a block of zeros** is level 128 everywhere. -/
theorem greyBlock_eq {ss : Nat} (h : ss = 8 ∨ ss = 4 ∨ ss = 2) (buf : ByteArray) (o stride : Nat) :
    idctScaled ss (Array.replicate 64 0) buf o stride = greyBlock ss buf o stride := by
  have w8 : (List.range' 0 8).foldl (fun ws col => pass1 (Array.replicate 64 0) col ws) (Array.replicate 64 0) = Array.replicate 64 0 := by decide
  have w4 : (List.range' 0 8).foldl (fun ws col => pass1r4 (Array.replicate 64 0) col ws) (Array.replicate 32 0) = Array.replicate 32 0 := by decide
  have w2 : (List.range' 0 8).foldl (fun ws col => pass1r2 (Array.replicate 64 0) col ws) (Array.replicate 16 0) = Array.replicate 16 0 := by decide
  have v0 : rangeLimit (descale 0 5) = 128 := by decide
  have p8 : ∀ row b o, pass2 (Array.replicate 64 0) row b o =
      setB (setB (setB (setB (setB (setB (setB (setB b o 128) (o + 1) 128) (o + 2) 128)
        (o + 3) 128) (o + 4) 128) (o + 5) 128) (o + 6) 128) (o + 7) 128 := by
    intro row b o; unfold pass2; simp [g_zero, v0]
  have p4 : ∀ row b o, pass2r4 (Array.replicate 32 0) row b o =
      setB (setB (setB (setB b o 128) (o + 1) 128) (o + 2) 128) (o + 3) 128 := by
    intro row b o; unfold pass2r4; simp [g_zero, v0]
  have p2 : ∀ row b o, pass2r2 (Array.replicate 16 0) row b o = setB (setB b o 128) (o + 1) 128 := by
    intro row b o; unfold pass2r2; simp [g_zero, v0]
  unfold idctScaled greyBlock idctStore
  rcases h with rfl | rfl | rfl
  · simp [Std.Legacy.Range.forIn_eq_forIn_range', Std.Legacy.Range.size, w8, p8]
  · simp [Std.Legacy.Range.forIn_eq_forIn_range', Std.Legacy.Range.size, w4, p4]
  · simp [Std.Legacy.Range.forIn_eq_forIn_range', Std.Legacy.Range.size, w2, p2]

/-- The 1 × 1 transform reads the DC only. -/
theorem idctScaled_one (c : Array Int) (buf : ByteArray) (o stride : Nat) :
    idctScaled 1 c buf o stride = setB buf o (rangeLimit (descale (g c 0) 3)) := by
  unfold idctScaled
  simp

/-- The first of sixty-four values. -/
theorem g_map (f : Nat → Int) : g ((Array.range 64).map f) 0 = f 0 := by
  simp [g, Array.getD]

/-- **One block of the output pass**: `idctBlock` is the dequantised block through the transform. -/
theorem idctBlock_eq (ss : Nat) (l : CLay) (coef : ByteArray) (base : Nat) (q : Array Int)
    (buf : ByteArray) (o stride : Nat) :
    idctBlock ss l (bandMask l 0 63) coef base q buf o stride =
      idctScaled ss ((Array.range 64).map fun i => cval l coef base i * g q i) buf o stride := by
  unfold idctBlock
  split
  · rename_i h; subst h
    rw [idctScaled_one, g_map]
  · split
    · rename_i h
      simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq] at h
      rw [map_zero fun p hp => by rw [coef_zero h.2 hp, Int.zero_mul],
        greyBlock_eq (by rcases h.1 with (h | h) | h <;> simp [h])]
    · rfl

/-- **The output pass is unchanged.** -/
theorem idctAll_eq_full (f : Frame) (coef : ByteArray) (qlat : Array (Array Int)) (buf : ByteArray) :
    idctAll f coef qlat buf = idctAllFull f coef qlat buf := by
  unfold idctAll idctAllFull
  simp only [idctBlock_eq]

/-- `forIn_inv` for the elements of the list. -/
theorem forIn_inv_mem {α β : Type} (P : β → Prop) (f : α → β → Id (ForInStep β)) (l : List α)
    (h : ∀ a, a ∈ l → ∀ b, P b → ∃ b', f a b = pure (.yield b') ∧ P b') (b : β) (hb : P b) :
    P (forIn l b f : Id β) := by
  induction l generalizing b with
  | nil => exact hb
  | cons a l ih =>
    obtain ⟨b', h1, h2⟩ := h a (List.mem_cons_self ..) b hb
    rw [List.forIn_cons, h1]
    exact ih (fun a ha => h a (List.mem_cons_of_mem _ ha)) b' h2

/-- Between equal DC values the smoothing estimate is zero. -/
theorem smoothPred_zero {q0 qk al : Int} (h : 0 ≤ qk) : smoothPred q0 qk al 0 = 0 := by
  have h1 : (qk * 128 + 0) / (qk * 256) = 0 := by
    rcases Int.le_iff_lt_or_eq.1 h with h | rfl
    · exact Int.ediv_eq_zero_of_lt (by omega) (by omega)
    · rfl
  unfold smoothPred
  simp only [Int.mul_zero, Int.le_refl, ite_true, h1]
  split
  · rename_i h2
    have := Int.pow_pos (n := 2) (m := al.toNat) (by decide)
    omega
  · rfl

/-- `forIn_inv_mem` for a loop over an array. -/
theorem forIn_inv_arr {α β : Type} (P : β → Prop) (f : α → β → Id (ForInStep β)) (l : Array α)
    (h : ∀ a, a ∈ l.toList → ∀ b, P b → ∃ b', f a b = pure (.yield b') ∧ P b') (b : β) (hb : P b) :
    P (forIn l b f : Id β) := by
  rw [← Array.forIn_toList]
  exact forIn_inv_mem P f _ h b hb

/-- The DC of a smoothed block. -/
theorem smoothBlock_dc (ws : Array Int) (dc : Nat → Int) (q bits : Array Int) (chg : Bool) (hs : 0 < ws.size) :
    g (smoothBlock ws dc q bits chg) 0 =
      if chg then smoothPred (g q 0) (g q 0) 0 (smoothDC dc) else g ws 0 := by
  unfold smoothBlock
  dsimp only
  refine (?_ : ∀ w : Array Int, (0 < w.size ∧ g w 0 = g ws 0) →
    g (if chg = true then w.setIfInBounds 0 (smoothPred (g q 0) (g q 0) 0 (smoothDC dc)) else w) 0 =
      if chg then smoothPred (g q 0) (g q 0) 0 (smoothDC dc) else g ws 0) _
    (forIn_inv_arr (fun w => 0 < w.size ∧ g w 0 = g ws 0) _ _ ?_ _ ⟨hs, rfl⟩)
  · rintro w ⟨h1, h2⟩
    cases chg
    · simpa using h2
    · simp [g, Array.getD, h1]
  · rintro ⟨k, pos, e, e'⟩ ha w ⟨h1, h2⟩
    have hp : pos ≠ 0 := by
      simp only [List.mem_cons, Prod.mk.injEq, List.not_mem_nil, or_false] at ha
      omega
    have h3 : ∀ x, g (w.setIfInBounds pos x) 0 = g w 0 := by
      intro x
      simp only [g, Array.getD_eq_getD_getElem?, Array.getElem?_setIfInBounds_ne hp]
    dsimp only
    split
    · exact ⟨w, rfl, h1, h2⟩
    · split
      · exact ⟨_, rfl, by simpa using h1, (h3 _).trans h2⟩
      · exact ⟨w, rfl, h1, h2⟩

/-- What `zeroWindow` tests. -/
theorem zeroWindow_spec {dc : Nat → Int} : ∀ {n : Nat}, zeroWindow dc n = true → ∀ i, 1 ≤ i → i ≤ n → dc i = 0
  | 0, _, i, h1, h2 => by omega
  | n + 1, h, i, h1, h2 => by
    unfold zeroWindow at h
    split at h
    · rename_i h0
      by_cases hi : i = n + 1
      · rw [hi]; exact h0
      · exact zeroWindow_spec h i h1 (by omega)
    · cases h

/-- Writing a zero into a block of zeros. -/
theorem set_zero (i : Nat) : (Array.replicate 64 (0 : Int)).setIfInBounds i 0 = Array.replicate 64 0 := by
  apply Array.ext
  · simp
  · intro j h1 h2; simp

/-- A block of zeros between DC values of zero stays one when smoothed. -/
theorem smoothBlock_zero {dc : Nat → Int} {q bits : Array Int} {chg : Bool} (hq : ∀ i, 0 ≤ g q i)
    (hd : zeroWindow dc 25 = true) :
    smoothBlock (Array.replicate 64 0) dc q bits chg = Array.replicate 64 0 := by
  have d1 := zeroWindow_spec hd
  have hdc : smoothDC dc = 0 := by
    unfold smoothDC; simp (discharger := decide) only [d1]; rfl
  unfold smoothBlock
  dsimp only
  rw [hdc, smoothPred_zero (hq 0)]
  refine (?_ : ∀ w : Array Int, w = Array.replicate 64 0 →
    (if chg = true then w.setIfInBounds 0 0 else w) = Array.replicate 64 0) _
    (forIn_inv_arr (fun w => w = Array.replicate 64 0) _ _ ?_ _ rfl)
  · rintro w rfl
    split
    · exact set_zero 0
    · rfl
  · rintro ⟨k, pos, e, e'⟩ ha w rfl
    have he : e = 0 ∧ e' = 0 := by
      simp (discharger := decide) only [List.mem_cons, Prod.mk.injEq, List.not_mem_nil, or_false,
        d1] at ha
      omega
    obtain ⟨rfl, rfl⟩ := he
    dsimp only
    split
    · exact ⟨_, rfl, rfl⟩
    · split
      · refine ⟨_, rfl, ?_⟩
        rw [ite_self, smoothPred_zero (hq pos), set_zero]
      · exact ⟨_, rfl, rfl⟩

/-- **One smoothed block**: `smoothIdct` is the smoothed, dequantised block through the transform. -/
theorem smoothIdct_eq (ss : Nat) (l : CLay) (coef : ByteArray) (base : Nat) (dc : Nat → Int)
    (q bits : Array Int) (chg : Bool) (buf : ByteArray) (o stride : Nat) :
    smoothIdct ss l (bandMask l 0 63) coef base dc q bits chg (q.all (0 ≤ ·)) buf o stride =
      idctScaled ss ((Array.range 64).map fun i =>
        g (smoothBlock ((Array.range 64).map fun i => cval l coef base i) dc q bits chg) i * g q i)
        buf o stride := by
  unfold smoothIdct
  split
  · rename_i h; subst h
    rw [idctScaled_one, g_map, smoothBlock_dc _ _ _ _ _ (by simp), g_map]
  · split
    · rename_i h
      simp only [Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq] at h
      obtain ⟨⟨⟨hs, hq⟩, hz⟩, hw⟩ := h
      have hq' : ∀ i, 0 ≤ g q i := by
        intro i
        unfold g
        by_cases hi : i < q.size
        · have := Array.all_eq_true.1 hq i hi
          simpa [Array.getD, hi] using this
        · simp [Array.getD, hi]
      rw [map_zero fun p hp => coef_zero hz hp, smoothBlock_zero hq' hw,
        map_zero fun p _ => by rw [g_zero, Int.zero_mul],
        greyBlock_eq (by rcases hs with (h | h) | h <;> simp [h])]
    · rfl

/-- **The smoothing pass is unchanged.** -/
theorem smoothComp_eq_full (f : Frame) (coef : ByteArray) (q cb pb : Array Int) (lastGood ci : Nat)
    (buf : ByteArray) : smoothComp f coef q cb pb lastGood ci buf = smoothCompFull f coef q cb pb lastGood ci buf := by
  unfold smoothComp smoothCompFull
  simp only [smoothIdct_eq]

end LeanPdf.Spec.DctOutput
