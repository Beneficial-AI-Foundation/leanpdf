import LeanPdf.Quarantine.JPX

/-!
# Work of the JPEG 2000 images (task 29.19)

Plan.md §3 (quarantine zone; design rule 2, bounded work). Facts about the work limits of
`LeanPdf.Quarantine.JPX`:

* `native_eq`: an image decoded under the work allowance is the image that the pinned decoder's
  `JPEG2000.Decode.nativeFromHeader` returns, so the limits change no pixel;
* `component_spends`: a component is decoded only if its coding passes fit in what is left, and
  the kernels in unbounded integers run only if their cost fits too; both are taken from it;
* `geometryLimits_work` and `geometryLimits_ordinary`: the bookkeeping per tile, component and
  resolution of an accepted header is at most `geometryWork`, and an image of at most four
  components and 16,384 tiles, or of one component in any tiling, keeps the decoder's limits.
-/

namespace LeanPdf.Spec.JpxWork

open LeanPdf.Quarantine.JPX

private theorem bind_ok {ε α β : Type} {x : Except ε α} {f : α → Except ε β} {b : β}
    (h : (x >>= f) = .ok b) : ∃ a, x = .ok a ∧ f a = .ok b := by
  cases x with
  | error e => cases h
  | ok a => exact ⟨a, rfl, h⟩

private theorem throw_eq {ε α : Type} (e : ε) : (throw e : Except ε α) = .error e := rfl

/-! ## The allowance -/

/-- Charging passes takes exactly their number, which was available. -/
theorem takePasses_ok {w w' : Work} {n : Nat} (h : w.takePasses n = .ok w') :
    w'.passes + n = w.passes ∧ w'.exact = w.exact := by
  unfold Work.takePasses at h
  split at h
  · cases h; exact ⟨by simp only; omega, rfl⟩
  · cases h

/-- Charging exact work takes exactly its number, which was available. -/
theorem takeExact_ok {w w' : Work} {n : Nat} (h : w.takeExact n = .ok w') :
    w'.exact + n = w.exact ∧ w'.passes = w.passes := by
  unfold Work.takeExact at h
  split at h
  · cases h; exact ⟨by simp only; omega, rfl⟩
  · cases h

/-! ## Components -/

/-- The decoder's irreversible component is the fast attempt, and the exact kernels when that
fails. -/
theorem irreversible_eq {L : JPEG2000.Limits} {data : ByteArray}
    {tc : JPEG2000.Tier2.Geometry.TileCompGeom} {depth F reduce : Nat}
    {ps : Array (Array JPEG2000.Tier2.Packet.PrecinctOut)}
    (ht : tc.params.transform = .irreversible97) :
    JPEG2000.IrreversibleDispatch.component L data tc depth F reduce ps =
      match fast97? L data tc depth F reduce ps with
      | some q => .ok q
      | none => JPEG2000.IrreversibleDispatch.component L data tc depth F reduce ps false := by
  have hne : (tc.params.transform != .irreversible97) = false := by rw [ht]; rfl
  unfold fast97? JPEG2000.IrreversibleDispatch.component JPEG2000.Limits.check
    JPEG2000.Limits.checkLe
  simp only [hne, JPEG2000.Limits.bound, Bool.false_eq_true, ↓reduceIte]
  by_cases h1 : reduce > tc.params.levels
  · have : ¬ reduce ≤ tc.params.levels := by omega
    simp [h1, this, bind, Except.bind, throw_eq]
  by_cases h2 : ¬ tc.params.levels ≤ L.maxDecompLevels
  · simp [h1, h2, bind, Except.bind]
  by_cases h3 : (JPEG2000.Assemble.reduceRect tc.rect reduce).x1 <
      (JPEG2000.Assemble.reduceRect tc.rect reduce).x0 ∨
      (JPEG2000.Assemble.reduceRect tc.rect reduce).y1 <
      (JPEG2000.Assemble.reduceRect tc.rect reduce).y0
  · simp [h1, Nat.le_of_not_lt (fun h => h2 (Nat.not_le_of_lt h)), h3, bind, Except.bind, throw_eq]
  have h2 : tc.params.levels ≤ L.maxDecompLevels := by omega
  have h1' : reduce ≤ tc.params.levels := by omega
  simp only [h1, h2, h3, h1', not_false_eq_true, and_self, ↓reduceIte, bind, Except.bind, pure,
    Except.pure]
  unfold JPEG2000.IrreversibleDispatch.tryCompact
  cases JPEG2000.IrreversibleDispatch.compactBands L data tc depth F reduce ps with
  | error e => rfl
  | ok p =>
    simp only
    cases JPEG2000.IrreversibleDispatch.compactSpatial p
      (JPEG2000.Assemble.reduceRect tc.rect reduce) (tc.params.levels - reduce) F <;> rfl

/-- The decoder's reversible component on the packets of the store. -/
theorem reversible_eq {L : JPEG2000.Limits} {h : JPEG2000.Header.Header} {data : ByteArray}
    {g : JPEG2000.Progression.Layout} {coding : JPEG2000.Header.Coding}
    {store : Option JPEG2000.Tier2.Packet.TileCodeBlocks} {reduce : Nat} {c : Fin g.numComps} :
    JPEG2000.ReversibleDispatch.component L data h.siz g coding store c reduce =
      JPEG2000.ReversibleDispatch.tileComp L data (g.comp c)
        (h.siz.components.getD c default).depth.toNat
        (JPEG2000.Assemble.fracBitsOf h.siz (coding.mctApplies h.siz) c) reduce
        (packets store c) := by
  cases store <;> rfl

/-- A component decoded under the allowance is the decoder's. -/
theorem component_eq {L : JPEG2000.Limits} {h : JPEG2000.Header.Header} {data : ByteArray}
    {g : JPEG2000.Progression.Layout} {coding : JPEG2000.Header.Coding}
    {store : Option JPEG2000.Tier2.Packet.TileCodeBlocks} {reduce : Nat} {c : Fin g.numComps}
    {w w' : Work} {s : JPEG2000.TileDispatch.Spatial}
    (hc : component L h data g coding store reduce c w = .ok (s, w')) :
    JPEG2000.TileDispatch.component L h data g coding store c reduce = .ok s := by
  unfold component at hc
  simp only at hc
  split at hc
  · cases hc
  split at hc
  · rename_i ht
    unfold JPEG2000.TileDispatch.component
    simp only [ht]
    rw [reversible_eq]
    unfold JPEG2000.ReversibleDispatch.tileComp
    have hne : ((g.comp c).params.transform != .reversible53) = false := by rw [ht]; rfl
    simp only [hne, Bool.false_eq_true, ↓reduceIte, bind, Except.bind, pure,
      Except.pure]
    split at hc
    · rename_i p hp
      cases hc
      simp only [hp]; rfl
    · rename_i hp
      simp only [hp]
      split at hc
      · cases hc
      split at hc
      · cases hc
      rename_i p' hp'
      simp only [hp']
      split at hc
      · cases hc
      rename_i s' hs'
      cases hc
      simp only [hs']; rfl
  · rename_i ht
    unfold JPEG2000.TileDispatch.component
    simp only [ht]
    show JPEG2000.TileDispatch.Spatial.irrev <$>
      JPEG2000.IrreversibleDispatch.component L data (g.comp c) _ _ reduce (packets store c) = _
    rw [irreversible_eq ht]
    split at hc
    · rename_i q hq
      cases hc
      simp only [hq]; rfl
    · rename_i hq
      simp only [hq]
      split at hc
      · cases hc
      split at hc
      · cases hc
      rename_i q' hq'
      cases hc
      simp only [hq']; rfl

/-- **What a component spends**: its passes were available; and either the fast kernels decoded
it and nothing else is taken, or its exact cost was available too and is taken. -/
theorem component_spends {L : JPEG2000.Limits} {h : JPEG2000.Header.Header} {data : ByteArray}
    {g : JPEG2000.Progression.Layout} {coding : JPEG2000.Header.Coding}
    {store : Option JPEG2000.Tier2.Packet.TileCodeBlocks} {reduce : Nat} {c : Fin g.numComps}
    {w w' : Work} {s : JPEG2000.TileDispatch.Spatial}
    (hc : component L h data g coding store reduce c w = .ok (s, w')) :
    let passes := passWork ((g.comp c).params.levels - reduce) (packets store c)
    w'.passes + passes = w.passes ∧
      (w'.exact = w.exact ∨ w'.exact + exactCost (g.comp c) reduce passes = w.exact) := by
  unfold component at hc
  simp only at hc ⊢
  split at hc
  · cases hc
  rename_i w1 h1
  have ⟨a1, a2⟩ := takePasses_ok h1
  split at hc
  · split at hc
    · cases hc; exact ⟨a1, .inl a2⟩
    split at hc
    · cases hc
    rename_i w2 h2
    have ⟨b1, b2⟩ := takeExact_ok h2
    split at hc
    · cases hc
    split at hc
    · cases hc
    cases hc
    exact ⟨by omega, .inr (by omega)⟩
  · split at hc
    · cases hc; exact ⟨a1, .inl a2⟩
    split at hc
    · cases hc
    rename_i w2 h2
    have ⟨b1, b2⟩ := takeExact_ok h2
    split at hc
    · cases hc
    cases hc
    exact ⟨by omega, .inr (by omega)⟩

/-! ## Tiles -/

/-- The component loop is the decoder's. -/
theorem components_eq {α β : Type} (cs : Array β)
    (f : Fin cs.size → Work → Except JPEG2000.Error (α × Work))
    (f' : (i : Nat) → β → (h : i < cs.size) → Except JPEG2000.Error α)
    (hf : ∀ i w s w', f i w = .ok (s, w') → f' i.1 cs[i] i.2 = .ok s) :
    ∀ (n i : Nat) (h : i + n = cs.size) (out : Array α) (w : Work) (r : Array α × Work),
      components f n i h out w = .ok r →
      Array.mapFinIdxM.map cs f' n i (by omega) out = .ok r.1
  | 0, i, h, out, w, r, hr => by
    unfold components at hr; cases hr; rfl
  | n + 1, i, h, out, w, r, hr => by
    unfold components at hr
    split at hr
    · cases hr
    · rename_i x w1 hx
      unfold Array.mapFinIdxM.map
      have := hf _ _ _ _ hx
      simp only [Fin.getElem_fin] at this
      simp only [this, bind, Except.bind]
      exact components_eq cs f f' hf n (i + 1) (by omega) _ _ _ hr

/-- The colour transform under the allowance is the decoder's. -/
theorem ict_eq {L : JPEG2000.Limits} {y cb cr : JPEG2000.IrreversibleDispatch.Spatial}
    {w w' : Work} {r} (h : ict L y cb cr w = .ok (r, w')) :
    JPEG2000.IrreversibleDispatch.ict L y cb cr = .ok r := by
  unfold ict at h
  unfold JPEG2000.IrreversibleDispatch.ict
  obtain ⟨u, h1, h⟩ := bind_ok h
  rw [h1]
  simp only [bind, Except.bind] at h ⊢
  split at h
  · rename_i hc
    rw [ite_eq_left hc]
    split at h
    · rename_i out ho
      rw [ho]; cases h; rfl
    · rename_i ho
      rw [ho]
      simp only
      split at h
      · cases h
      split at h
      · cases h
      cases h; rfl
  · cases h

/-- The sources after the colour transform are the decoder's. -/
theorem sources_eq {L : JPEG2000.Limits} {mct : Bool} {ps : Array JPEG2000.TileDispatch.Spatial}
    {w w' : Work} {r} (h : sources L mct ps w = .ok (r, w')) :
    JPEG2000.TileDispatch.sources L mct ps = .ok r := by
  unfold sources at h
  split at h
  · rename_i y cb cr h0 h1 h2
    obtain ⟨⟨⟨r1, g1, b1⟩, w1⟩, hi, h⟩ := bind_ok h
    cases h
    unfold JPEG2000.TileDispatch.sources
    simp only [h0, h1, h2, ict_eq hi, bind, Except.bind, pure, Except.pure]
    rfl
  · obtain ⟨a, ha, h⟩ := bind_ok h
    cases h; exact ha

/-- A tile decoded under the allowance is the decoder's. -/
theorem tile_eq {L : JPEG2000.Limits} {h : JPEG2000.Header.Header} {data : ByteArray}
    {g : JPEG2000.Progression.Layout} {coding : JPEG2000.Header.Coding}
    {store : Option JPEG2000.Tier2.Packet.TileCodeBlocks} {reduce : Nat} {w w' : Work} {r}
    (ht : tile L h data g coding store reduce w = .ok (r, w')) :
    JPEG2000.TileDispatch.tile L h data g coding store reduce = .ok r := by
  unfold tile at ht
  obtain ⟨u, h1, ht⟩ := bind_ok ht
  obtain ⟨⟨ps, w1⟩, h2, ht⟩ := bind_ok ht
  unfold JPEG2000.TileDispatch.tile
  rw [h1]
  have := components_eq g.comps (component L h data g coding store reduce)
    (fun i _ hi => JPEG2000.TileDispatch.component L h data g coding store ⟨i, hi⟩ reduce)
    (fun i w s w' hc => component_eq hc) _ _ _ _ _ _ h2
  have hm : g.comps.mapFinIdxM (fun i _ hi =>
      JPEG2000.TileDispatch.component L h data g coding store ⟨i, hi⟩ reduce) = .ok ps := this
  simp only [bind, Except.bind]
  rw [hm]
  exact sources_eq ht

/-! ## The image -/

/-- Two loops over the same list with related states: when the first succeeds, so does the
second, and the results are related. -/
theorem forIn_sim {α β γ ε : Type} (R : β → γ → Prop) {f : α → β → Except ε (ForInStep β)}
    {g : α → γ → Except ε (ForInStep γ)}
    (h : ∀ a b c x, R b c → f a b = .ok x →
      ∃ b' c', x = .yield b' ∧ g a c = .ok (.yield c') ∧ R b' c') :
    ∀ {l : List α} {b : β} {c : γ} {r : β} {x : Except ε γ}, R b c → forIn l b f = .ok r →
      forIn l c g = x → ∃ r', x = .ok r' ∧ R r r'
  | [], b, c, r, x, hr, hl, hx => by
    simp only [List.forIn_nil, pure, Except.pure, Except.ok.injEq] at hl hx
    subst hl; exact ⟨c, hx.symm, hr⟩
  | a :: l, b, c, r, x, hr, hl, hx => by
    rw [List.forIn_cons] at hl hx
    obtain ⟨y, hy, hl⟩ := bind_ok hl
    obtain ⟨b', c', rfl, hc, hr'⟩ := h a b c y hr hy
    rw [hc] at hx
    exact forIn_sim R h hr' hl hx

/-- One tile under the allowance: the decoder's centred tile, written by the decoder. -/
theorem step_eq {L : JPEG2000.Limits} {h : JPEG2000.Header.Header} {data : ByteArray}
    {reduce t : Nat} {tcb : Option JPEG2000.Tier2.Packet.TileCodeBlocks}
    {dst : Array JPEG2000.NativeOutput.OutputComponent} {w : Work}
    {r : Array JPEG2000.NativeOutput.OutputComponent × Work}
    (hs : step L h data reduce (dst, w) (t, tcb) = .ok r) :
    ∃ out, JPEG2000.Decode.centeredTile L h data reduce t tcb = .ok out ∧ out.saturated = 0 ∧
      JPEG2000.NativeOutput.writeTile L h.siz reduce out.layout out.coding dst out.sources
        = .ok r.1 := by
  unfold step at hs
  simp only at hs
  obtain ⟨⟨g, coding⟩, h1, hs⟩ := bind_ok hs
  obtain ⟨⟨src, w1⟩, h2, hs⟩ := bind_ok hs
  obtain ⟨d, h3, hs⟩ := bind_ok hs
  cases hs
  refine ⟨⟨g, coding, src, 0⟩, ?_, rfl, h3⟩
  unfold JPEG2000.Decode.centeredTile
  simp only [h1, bind, Except.bind, tile_eq h2]
  rfl

/-- What the tile loop keeps: the same output, passes and tile cursor. -/
def Same (b : (Array JPEG2000.NativeOutput.OutputComponent × Work) × Nat × Nat × Nat)
    (c : Array JPEG2000.NativeOutput.OutputComponent × Nat × Nat × Nat) : Prop :=
  b.1.1 = c.1 ∧ b.2 = c.2

set_option hygiene false in
/-- The loop of `native_eq`, once the source of the packet headers is known. -/
local macro "tile_loop" : tactic => `(tactic| (
  split at hn
  · cases hn
  rename_i r hr
  cases hn
  split
  all_goals
    rename_i he
    obtain ⟨r', h1, h2, h3⟩ := forIn_sim Same (by
      rintro t ⟨⟨pl, w⟩, p, s, j⟩ ⟨pl', p', s', j'⟩ x ⟨h2, h3⟩ hf
      cases h2; cases h3
      cases hj : h.tiles[j]? with
      | none =>
        simp only [hj, Option.isSome_none, Bool.false_eq_true, ↓reduceIte] at hf ⊢
        split at hf
        · cases hf
        rename_i r hs
        obtain ⟨out, ho, hz, hw⟩ := step_eq hs
        cases hf
        simp only [ho, hw, hz]
        exact ⟨_, _, rfl, rfl, rfl, rfl⟩
      | some tp =>
        by_cases hi : tp.index = t
        · simp only [hj, hi, Option.isSome_some, ↓reduceIte] at hf ⊢
          split at hf
          · cases hf
          rename_i hs hhs
          split at hf
          · cases hf
          rename_i tcb ht
          split at hf
          · cases hf
          rename_i r hs
          obtain ⟨out, ho, hz, hw⟩ := step_eq hs
          cases hf
          simp only [ho, hw, hz]
          exact ⟨_, _, rfl, rfl, rfl, rfl⟩
        · simp only [hj, hi, Option.isSome_none, Bool.false_eq_true, ↓reduceIte] at hf ⊢
          split at hf
          · cases hf
          rename_i r hs
          obtain ⟨out, ho, hz, hw⟩ := step_eq hs
          cases hf
          simp only [ho, hw, hz]
          exact ⟨_, _, rfl, rfl, rfl, rfl⟩) ⟨rfl, rfl⟩ hr he
    first
    | (cases h1; done)
    | (cases h1; rw [h2, h3])))

/-- **No pixel changes**: an image decoded under the work allowance is the one the pinned
decoder returns without it. -/
theorem native_eq {L : JPEG2000.Limits} {h : JPEG2000.Header.Header} {data : ByteArray}
    {reduce : Nat} {w w' : Work} {img : JPEG2000.CodestreamImage}
    (hn : native L h data reduce w = .ok (img, w')) :
    JPEG2000.Decode.nativeFromHeader L h data reduce = .ok img := by
  unfold native at hn
  obtain ⟨initial, h0, hn⟩ := bind_ok hn
  unfold JPEG2000.Decode.nativeFromHeader
  rw [h0]
  simp only [bind, Except.bind]
  unfold JPEG2000.Decode.withTiles at hn ⊢
  simp only [bind, Except.bind, pure, Except.pure, Std.Legacy.Range.forIn_eq_forIn_range'] at hn ⊢
  -- The loop over the tiles, for either source of the packet headers.
  cases hp : h.ppm.segments.isEmpty with
  | true =>
    simp only [hp, ↓reduceIte] at hn ⊢
    tile_loop
  | false =>
    simp only [hp, Bool.false_eq_true, ↓reduceIte] at hn ⊢
    split at hn
    · cases hn
    tile_loop

/-! ## Geometry -/

/-- **The bookkeeping is bounded**: the resolutions of all components of all tiles, and the
further cost of each component, are at most `geometryWork`. -/
theorem geometryLimits_work {L L' : JPEG2000.Limits} {tiles comps : Nat}
    (h : geometryLimits L tiles comps = some L') :
    tiles * comps * (perTileComp tiles + L'.maxDecompLevels) ≤ geometryWork := by
  unfold geometryLimits at h
  simp only at h
  split at h
  · cases h
  · rename_i hr
    cases h
    simp only
    have h1 : perTileComp tiles + min L.maxDecompLevels
        (geometryWork / max 1 (tiles * comps) - perTileComp tiles) ≤
        geometryWork / max 1 (tiles * comps) := by omega
    calc tiles * comps * _ ≤ max 1 (tiles * comps) * (geometryWork / max 1 (tiles * comps)) :=
          Nat.mul_le_mul (Nat.le_max_right _ _) h1
      _ ≤ geometryWork := Nat.mul_div_le _ _

/-- **Ordinary images keep the decoder's limits**: at most four components and 16,384 tiles, or
one component in any tiling of the format (65,535 tiles), at up to 32 decomposition levels. -/
theorem geometryLimits_ordinary {L : JPEG2000.Limits} {tiles comps : Nat}
    (hl : L.maxDecompLevels ≤ 32)
    (h : comps ≤ 4 ∧ tiles ≤ 16384 ∨ comps ≤ 1 ∧ tiles ≤ 65535) :
    geometryLimits L tiles comps = some L := by
  have key : perTileComp tiles + L.maxDecompLevels ≤ geometryWork / max 1 (tiles * comps) := by
    rw [Nat.le_div_iff_mul_le (by omega)]
    unfold perTileComp geometryWork
    rcases h with ⟨hc, ht⟩ | ⟨hc, ht⟩
    · have hm : max 1 (tiles * comps) ≤ 65536 :=
        Nat.max_le.2 ⟨by omega, Nat.le_trans (Nat.mul_le_mul ht hc) (by omega)⟩
      have : tiles / 1024 ≤ 16 := by omega
      calc _ ≤ 53 * 65536 := Nat.mul_le_mul (by omega) hm
        _ ≤ _ := by decide
    · have hm : max 1 (tiles * comps) ≤ 65535 :=
        Nat.max_le.2 ⟨by omega, Nat.le_trans (Nat.mul_le_mul ht hc) (by omega)⟩
      have : tiles / 1024 ≤ 63 := by omega
      calc _ ≤ 100 * 65535 := Nat.mul_le_mul (by omega) hm
        _ ≤ _ := by decide
  unfold geometryLimits
  simp only
  rw [ite_eq_right (by omega), Nat.min_eq_left (by omega)]

end LeanPdf.Spec.JpxWork
