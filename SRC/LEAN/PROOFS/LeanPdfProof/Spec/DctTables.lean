import LeanPdfProof.Spec.DctScan

/-!
# Huffman tables of a JPEG (task 29.18a)

Plan.md §3 (quarantine zone; design rule 2, bounded work), §5.1 (reference definition, efficient
implementation, equivalence). A `DHT` segment is checked when it is read and its 65,536-entry
lookup tables are built when a decoded scan first uses them. `buildHuff_eq` and
`parseDHT_eq_full`: errors and tables are those of `buildHuffFull` and `parseDHTFull`, which build
every table at once, as the decoder did before.
-/

namespace LeanPdf.Spec.DctTables

open LeanPdf LeanPdf.Quarantine.DCT LeanPdf.Spec.DctScan

/-- **The reference**: check and build in one pass. -/
def buildHuffFull (counts : Array Nat) (syms : Array Nat) (isDC : Bool) : Except Error (Array UInt32) := do
  if 256 < syms.size then throw (bad 0 "Huffman table with more than 256 symbols")
  if isDC && syms.any (15 < ·) then throw (bad 0 "DC Huffman symbol above 15")
  let mut lut : Array UInt32 := Array.replicate 65536 0
  let mut code := 0
  let mut k := 0
  for l in [1:17] do
    let n := counts.getD (l - 1) 0
    for _ in [0:n] do
      let sym := syms.getD k 0
      let span := 2 ^ (16 - l)
      lut := fillLut (UInt32.ofNat (l * 256 + sym)) span (code * span) lut
      code := code + 1
      k := k + 1
    if 2 ^ l ≤ code then throw (bad 0 "bad Huffman table (code overflow)")
    code := code * 2
  return lut


/-- DC and AC lookup tables by slot (`#[]`: undefined). -/
abbrev Tabs := Array (Array UInt32) × Array (Array UInt32)

/-- The lookup table of a slot. -/
def view (t : Option HuffTab) : Array UInt32 := match t with
  | some t => t.get
  | none => #[]

/-- The lookup tables of a decoder state. -/
def tabs (st : St) : Tabs := (st.dc.map view, st.ac.map view)

/-- **The reference** for `parseDHT`: every table is built as it is read. -/
def parseDHTFull (d : ByteArray) (a e : Nat) (tabs : Tabs) : Except Error Tabs := do
  let mut p := a
  let mut tabs := tabs
  for _ in [0:8 * 4] do
    if e ≤ p then break
    let tc := rd d p / 16
    let th := rd d p % 16
    if 1 < tc ∨ 3 < th then throw (bad p "bad DHT table class or index")
    if e < p + 17 then throw (bad p "DHT segment too short")
    let counts := (Array.range 16).map fun i => rd d (p + 1 + i)
    let total := counts.foldl (· + ·) 0
    if e < p + 17 + total then throw (bad p "DHT segment too short")
    let syms := (Array.range total).map fun i => rd d (p + 17 + i)
    let lut ← buildHuffFull counts syms (tc = 0)
    tabs := if tc = 0 then (tabs.1.setIfInBounds th lut, tabs.2)
      else (tabs.1, tabs.2.setIfInBounds th lut)
    p := p + 17 + total
  return tabs


/-- A loop that checks and builds against one loop that checks and one that builds. -/
theorem forIn_split {α β γ δ ε : Type} (f : α → β → Except ε (ForInStep β))
    (c : α → γ → Except ε (ForInStep γ)) (b : α → δ → Id (ForInStep δ)) (R : β → γ → δ → Prop)
    (h : ∀ a x y z, R x y z → (∃ e, f a x = .error e ∧ c a y = .error e) ∨
      ∃ x' y' z', f a x = .ok (.yield x') ∧ c a y = .ok (.yield y') ∧ b a z = pure (.yield z') ∧ R x' y' z')
    (l : List α) (x : β) (y : γ) (z : δ) (hr : R x y z) :
    (∃ e, forIn l x f = .error e ∧ forIn l y c = .error e) ∨
      ∃ x' y', forIn l x f = .ok x' ∧ forIn l y c = .ok y' ∧ R x' y' (forIn l z b : Id δ) := by
  induction l generalizing x y z with
  | nil => exact .inr ⟨x, y, rfl, rfl, hr⟩
  | cons a l ih =>
    rcases h a x y z hr with ⟨e, h1, h2⟩ | ⟨x', y', z', h1, h2, h3, h4⟩
    · exact .inl ⟨e, by rw [List.forIn_cons, h1]; rfl, by rw [List.forIn_cons, h2]; rfl⟩
    · rcases ih x' y' z' h4 with ⟨e, h5, h6⟩ | ⟨x'', y'', h5, h6, h7⟩
      · exact .inl ⟨e, by rw [List.forIn_cons, h1]; exact h5, by rw [List.forIn_cons, h2]; exact h6⟩
      · exact .inr ⟨x'', y'', by rw [List.forIn_cons, h1]; exact h5,
          by rw [List.forIn_cons, h2]; exact h6, by rw [List.forIn_cons, h3]; exact h7⟩

/-- The codes of one length: `n` steps of the same loop in `Except` and in `Id`. -/
theorem fill_loop {α ε : Type} (F : α → Array UInt32 × Nat × Nat → Array UInt32 × Nat × Nat)
    (hF : ∀ a s, (F a s).2.1 = s.2.1 + 1) (l : List α) (s : Array UInt32 × Nat × Nat) :
    (forIn l s (fun a s => pure (.yield (F a s))) : Except ε _) =
        .ok (forIn l s (fun a s => pure (.yield (F a s))) : Id _) ∧
      (forIn l s (fun a s => pure (.yield (F a s))) : Id _).2.1 = s.2.1 + l.length := by
  induction l generalizing s with
  | nil => exact ⟨rfl, rfl⟩
  | cons a l ih =>
    obtain ⟨h1, h2⟩ := ih (F a s)
    rw [List.forIn_cons, List.forIn_cons]
    refine ⟨h1, h2.trans ?_⟩
    rw [hF, List.length_cons]; omega

/-- **Checking first and building later** gives the errors and the table of building at once. -/
theorem buildHuff_eq (counts syms : Array Nat) (isDC : Bool) :
    buildHuffFull counts syms isDC = (checkHuff counts syms isDC).map fun _ => huffLut counts syms := by
  unfold buildHuffFull checkHuff huffLut
  simp only [Std.Legacy.Range.forIn_eq_forIn_range']
  by_cases h1 : 256 < syms.size
  · rw [ite_eq_left h1, ite_eq_left h1]; rfl
  rw [ite_eq_right h1, ite_eq_right h1]
  by_cases h2 : (isDC && syms.any fun x => decide (15 < x)) = true
  · rw [ite_eq_left h2, ite_eq_left h2]; rfl
  rw [ite_eq_right h2, ite_eq_right h2]
  refine (?_ : ∀ (x : Except Error (Array UInt32 × Nat × Nat)) (y : Except Error Nat)
      (z : Id (Array UInt32 × Nat × Nat)),
      ((∃ e, x = .error e ∧ y = .error e) ∨ ∃ x' y', x = .ok x' ∧ y = .ok y' ∧ (x' = z ∧ y' = x'.2.1)) →
      (x.bind fun s => pure s.1) = (y.bind fun _ => pure ()).map fun _ => z.1) _ _ _
    (forIn_split _ _ _ (fun (x : Array UInt32 × Nat × Nat) (y : Nat)
      (z : Array UInt32 × Nat × Nat) => x = z ∧ y = x.2.1) ?_ _ _ _ _ ⟨rfl, rfl⟩)
  · rintro x y z (⟨e, rfl, rfl⟩ | ⟨x', y', rfl, rfl, rfl, _⟩) <;> rfl
  · rintro l ⟨lut, code, k⟩ y _ ⟨rfl, hy⟩
    replace hy : code = y := hy.symm
    subst hy
    dsimp only
    obtain ⟨h3, h4⟩ := fill_loop (ε := Error) (fun (_ : Nat) (s : Array UInt32 × Nat × Nat) =>
      (fillLut (UInt32.ofNat (l * 256 + syms.getD s.2.2 0)) (2 ^ (16 - l)) (s.2.1 * 2 ^ (16 - l)) s.1,
        s.2.1 + 1, s.2.2 + 1)) (fun _ _ => rfl) (List.range' 0 [:counts.getD (l - 1) 0].size) (lut, code, k)
    rw [h3]
    dsimp only at h4 ⊢
    generalize (forIn (List.range' 0 [:counts.getD (l - 1) 0].size) (lut, code, k) _ : Id _) = v at h4 ⊢
    have h5 : v.2.1 = code + counts.getD (l - 1) 0 := by
      rw [h4]; simp [Std.Legacy.Range.size]
    rw [← h5]
    by_cases h6 : 2 ^ l ≤ v.2.1
    · left
      refine ⟨bad 0 "bad Huffman table (code overflow)", ?_, by rw [ite_eq_left h6]; rfl⟩
      show (if _ then _ else _) = _
      rw [ite_eq_left h6]; rfl
    · right
      refine ⟨_, _, _, ?_, by rw [ite_eq_right h6]; rfl, rfl, rfl, rfl⟩
      show (if _ then _ else _) = _
      rw [ite_eq_right h6]; rfl

/-- Filling keeps the size of the table. -/
theorem fillLut_size (e : UInt32) (n i : Nat) (t : Array UInt32) : (fillLut e n i t).size = t.size := by
  induction n generalizing i t with
  | zero => rfl
  | succ n ih => unfold fillLut; rw [ih]; simp

/-- Every lookup table has 65,536 entries: a defined slot is what the scans before asked for with
`size = 65536`. -/
theorem huffLut_size (counts syms : Array Nat) : (huffLut counts syms).size = 65536 := by
  unfold huffLut
  simp only [Std.Legacy.Range.forIn_eq_forIn_range']
  refine forIn_inv (fun s : Array UInt32 × Nat × Nat => s.1.size = 65536) _ ?_ _ _ (by simp)
  intro l s hs
  refine ⟨_, rfl, ?_⟩
  refine forIn_inv (fun s : Array UInt32 × Nat × Nat => s.1.size = 65536) _ ?_ _ _ hs
  intro _ s hs
  exact ⟨_, rfl, (fillLut_size ..).trans hs⟩

/-- A loop seen through `φ`. -/
theorem forIn_view {α β γ ε : Type} (φ : β → γ) (f : α → β → Except ε (ForInStep β))
    (g : α → γ → Except ε (ForInStep γ))
    (h : ∀ a b, (∃ e, f a b = .error e ∧ g a (φ b) = .error e) ∨
      (∃ b', f a b = .ok (.yield b') ∧ g a (φ b) = .ok (.yield (φ b'))) ∨
      ∃ b', f a b = .ok (.done b') ∧ g a (φ b) = .ok (.done (φ b')))
    (l : List α) (b : β) : (forIn l b f).map φ = forIn l (φ b) g := by
  induction l generalizing b with
  | nil => rfl
  | cons a l ih =>
    rw [List.forIn_cons, List.forIn_cons]
    rcases h a b with ⟨e, h1, h2⟩ | ⟨b', h1, h2⟩ | ⟨b', h1, h2⟩
    · rw [h1, h2]; rfl
    · rw [h1, h2]; exact ih b'
    · rw [h1, h2]; rfl

/-- **A `DHT` segment** defines the same tables as when each was built at once, or fails with the
same error. -/
theorem parseDHT_eq_full (d : ByteArray) (a e : Nat) (st : St) :
    (parseDHT d a e st).map tabs = parseDHTFull d a e (tabs st) := by
  unfold parseDHT parseDHTFull
  simp only [Std.Legacy.Range.forIn_eq_forIn_range']
  refine (?_ : ∀ (x : Except Error (Nat × St)) (y : Except Error (Nat × Tabs)),
      x.map (fun s => (s.1, tabs s.2)) = y →
      (x.bind fun s => pure s.2).map tabs = y.bind fun s => pure s.2) _ _
    (forIn_view (fun s : Nat × St => (s.1, tabs s.2)) _ _ ?_ _ _)
  · rintro (_ | _) _ rfl <;> rfl
  · rintro _ ⟨p, st⟩
    dsimp only
    by_cases h1 : e ≤ p
    · rw [ite_eq_left h1, ite_eq_left h1]; exact .inr (.inr ⟨_, rfl, rfl⟩)
    rw [ite_eq_right h1, ite_eq_right h1]
    by_cases h2 : 1 < rd d p / 16 ∨ 3 < rd d p % 16
    · rw [ite_eq_left h2, ite_eq_left h2]; exact .inl ⟨_, rfl, rfl⟩
    rw [ite_eq_right h2, ite_eq_right h2]
    by_cases h3 : e < p + 17
    · rw [ite_eq_left h3, ite_eq_left h3]; exact .inl ⟨_, rfl, rfl⟩
    rw [ite_eq_right h3, ite_eq_right h3]
    generalize (Array.range 16).map (fun i => rd d (p + 1 + i)) = counts
    generalize counts.foldl (· + ·) 0 = total
    by_cases h4 : e < p + 17 + total
    · rw [ite_eq_left h4, ite_eq_left h4]; exact .inl ⟨_, rfl, rfl⟩
    rw [ite_eq_right h4, ite_eq_right h4]
    generalize (Array.range total).map (fun i => rd d (p + 17 + i)) = syms
    rw [buildHuff_eq]
    cases checkHuff counts syms (decide (rd d p / 16 = 0)) with
    | error e => exact .inl ⟨e, rfl, rfl⟩
    | ok _ =>
      refine .inr (.inl ⟨_, rfl, ?_⟩)
      by_cases h5 : rd d p / 16 = 0
      · simp only [h5, ite_true, tabs, Array.map_setIfInBounds]; rfl
      · simp only [h5, ite_false, tabs, Array.map_setIfInBounds]; rfl

end LeanPdf.Spec.DctTables
