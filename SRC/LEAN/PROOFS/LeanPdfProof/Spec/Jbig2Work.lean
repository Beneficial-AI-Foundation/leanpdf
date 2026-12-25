import LeanPdf.Quarantine.JBIG2

/-!
# Work of the JBIG2 images (task 29.20)

Plan.md §3 (quarantine zone; design rule 2, bounded work). Facts about the work allowance of
`LeanPdf.Quarantine.JBIG2`:

* `walk_eq`, `decodeStructure_eq`: an image decoded under the allowance is the image that the
  pinned decoder's `JBIG2.decodeStructure` returns, so the allowance changes no pixel;
* `walk_cost`: what the headers of all decoded segments declare adds up to at most the allowance,
  and each segment costs at least `segmentCost` (`cost_ge`).

What symbol dictionaries and text regions take while they are decoded is charged by `textSource`
and `dictSource` before each step (`take_ok`); the tests hold them to it.
-/

namespace LeanPdf.Spec.Jbig2Work

open LeanPdf.Quarantine.JBIG2
open _root_.JBIG2 (Reader Referred RegionInfo Bitmap)

private theorem bind_ok {ε α β : Type} {x : Except ε α} {f : α → Except ε β} {b : β}
    (h : (x >>= f) = .ok b) : ∃ a, x = .ok a ∧ f a = .ok b := by
  cases x with
  | error e => cases h
  | ok a => exact ⟨a, rfl, h⟩

private theorem ok_bind {ε α β : Type} (a : α) (f : α → Except ε β) :
    ((Except.ok a : Except ε α) >>= f) = f a := rfl

private theorem pure_bind_ok {ε α β : Type} (a : α) (f : α → Except ε β) :
    ((pure a : Except ε α) >>= f) = f a := rfl

/-- What `take` returns is what is left. -/
theorem take_ok {k n o k' : Nat} (h : take k n o = .ok k') : k' + n = k := by
  unfold take at h
  split at h
  · cases h; omega
  · cases h

/-! ## Text regions -/

/-- `src'` answers as `src` does, on the first part of its state, whenever it answers. -/
structure TextSim {σ : Type} (src' : _root_.JBIG2.Text.Source (σ × Nat))
    (src : _root_.JBIG2.Text.Source σ) : Prop where
  int : ∀ {t s v s'}, src'.int t s = .ok (v, s') → src.int t s.1 = .ok (v, s'.1)
  symbolId : ∀ {s v s'}, src'.symbolId s = .ok (v, s') → src.symbolId s.1 = .ok (v, s'.1)
  refine : ∀ {rp s v s'}, src'.refine rp s = .ok (v, s') → src.refine rp s.1 = .ok (v, s'.1)
  offset : ∀ s, src'.offset s = src.offset s.1

/-- Charging a text region back end keeps its answers. -/
theorem textSource_sim {σ : Type} (scan : Scan σ) (p : _root_.JBIG2.Text.Params)
    (src : _root_.JBIG2.Text.Source σ) : TextSim (textSource scan p src) src where
  int h := by
    simp only [textSource] at h
    split at h
    · cases h
    split at h
    · cases h
    · rename_i hs; cases h; exact hs
  symbolId h := by
    simp only [textSource] at h
    split at h
    · cases h
    split at h
    · cases h
    rename_i hs
    split at h
    · cases h
    · cases h; exact hs
  refine h := by
    simp only [textSource] at h
    split at h
    · cases h
    split at h
    · cases h
    · rename_i hs; cases h; exact hs
  offset _ := rfl

section Text
variable {σ : Type} {src' : _root_.JBIG2.Text.Source (σ × Nat)}
  {src : _root_.JBIG2.Text.Source σ} (H : TextSim src' src)
include H

/-- Integers that must not be out of band. -/
theorem text_value {t s v s'} (h : src'.value t s = .ok (v, s')) :
    src.value t s.1 = .ok (v, s'.1) := by
  unfold _root_.JBIG2.Text.Source.value at h ⊢
  split at h
  · rename_i hs; cases h; rw [H.int hs]
  · cases h
  · cases h

/-- The bitmap of a symbol instance. -/
theorem text_instanceBitmap {p id s v s'}
    (h : _root_.JBIG2.Text.instanceBitmap p src' id s = .ok (v, s')) :
    _root_.JBIG2.Text.instanceBitmap p src id s.1 = .ok (v, s'.1) := by
  unfold _root_.JBIG2.Text.instanceBitmap at h ⊢
  split at h
  · cases h
  rename_i sym hsym
  simp only at h ⊢
  split at h
  · cases h
  rename_i ri s1 hri
  have hri' : (if p.refine then src.value .iari s.1 else .ok (0, s.1)) = .ok (ri, s1.1) := by
    split at hri
    · rename_i hp; rw [ite_eq_left hp]; exact text_value H hri
    · rename_i hp; rw [ite_eq_right hp]; cases hri; rfl
  rw [hri']
  simp only
  split at h
  · rename_i h0; cases h; rw [ite_eq_left h0]
  rename_i h0
  rw [ite_eq_right h0]
  split at h
  · cases h
  rename_i h1; rw [text_value H h1]; simp only
  split at h
  · cases h
  rename_i h2; rw [text_value H h2]; simp only
  split at h
  · cases h
  rename_i h3; rw [text_value H h3]; simp only
  split at h
  · cases h
  rename_i h4; rw [text_value H h4]; simp only
  split at h
  · cases h
  rename_i h5
  rw [ite_eq_right h5]
  split at h
  · cases h
  rename_i h6
  rw [H.offset] at h6
  rw [h6]
  exact H.refine h

/-- One symbol instance. -/
theorem text_instanceStep {p st s v s'}
    (h : _root_.JBIG2.Text.instanceStep p src' st s = .ok (v, s')) :
    _root_.JBIG2.Text.instanceStep p src st s.1 = .ok (v, s'.1) := by
  unfold _root_.JBIG2.Text.instanceStep at h ⊢
  split at h
  · cases h
  rename_i c s1 hc
  have hc' : _root_.JBIG2.Text.readCurT p src s.1 = .ok (c, s1.1) := by
    unfold _root_.JBIG2.Text.readCurT at hc ⊢
    split at hc
    · rename_i hp; rw [ite_eq_left hp]; cases hc; rfl
    · rename_i hp; rw [ite_eq_right hp]; exact text_value H hc
  rw [hc']; simp only
  split at h
  · cases h
  rename_i h1; rw [H.symbolId h1]; simp only
  split at h
  · cases h
  rename_i h2; rw [text_instanceBitmap H h2]
  cases h; rfl

/-- The start of a strip. -/
theorem text_startStrip {p st s v s'}
    (h : _root_.JBIG2.Text.startStrip p src' st s = .ok (v, s')) :
    _root_.JBIG2.Text.startStrip p src st s.1 = .ok (v, s'.1) := by
  unfold _root_.JBIG2.Text.startStrip at h ⊢
  split at h
  · cases h
  rename_i h1; rw [text_value H h1]; simp only
  split at h
  · cases h
  rename_i h2; rw [text_value H h2]
  exact text_instanceStep H h

/-- The instances of a region. -/
theorem text_stripLoop {p} : ∀ {n st s v s'},
    _root_.JBIG2.Text.stripLoop p src' n st s = .ok (v, s') →
    _root_.JBIG2.Text.stripLoop p src n st s.1 = .ok (v, s'.1)
  | 0, st, s, v, s', h => by
    unfold _root_.JBIG2.Text.stripLoop at h ⊢
    split at h
    · rename_i h1; rw [H.int h1]; cases h; rfl
    · cases h
    · cases h
  | n + 1, st, s, v, s', h => by
    unfold _root_.JBIG2.Text.stripLoop at h ⊢
    split at h
    · cases h
    · rename_i h1; rw [H.int h1]; simp only
      split at h
      · cases h
      rename_i h2; rw [text_startStrip H h2]
      exact text_stripLoop h
    · rename_i h1; rw [H.int h1]; simp only
      split at h
      · cases h
      rename_i h2; rw [text_instanceStep H h2]
      exact text_stripLoop h

/-- A text region decoded under the allowance is the decoder's. -/
theorem text_decodeWith {p s v s'} (h : _root_.JBIG2.Text.decodeWith p src' s = .ok (v, s')) :
    _root_.JBIG2.Text.decodeWith p src s.1 = .ok (v, s'.1) := by
  unfold _root_.JBIG2.Text.decodeWith at h ⊢
  split at h
  · rename_i st s1 hl
    have : _root_.JBIG2.Text.decodeLoop p src s.1 = .ok (st, s1.1) := by
      unfold _root_.JBIG2.Text.decodeLoop at hl ⊢
      split at hl
      · cases hl
      rename_i h1; rw [text_value H h1]; simp only
      split at hl
      · cases hl; rfl
      · split at hl
        · cases hl
        rename_i h2; rw [text_startStrip H h2]
        exact text_stripLoop H hl
    rw [this]; cases h; rfl
  · cases h

end Text

/-! ## Symbol dictionaries -/

/-- `src'` answers as `src` does, on the first part of its state, whenever it answers. -/
structure DictSim {σ : Type} (src' : _root_.JBIG2.SymbolDict.Source (σ × Nat))
    (src : _root_.JBIG2.SymbolDict.Source σ) : Prop where
  int : ∀ {t s v s'}, src'.int t s = .ok (v, s') → src.int t s.1 = .ok (v, s'.1)
  symbolId : ∀ {s v s'}, src'.symbolId s = .ok (v, s') → src.symbolId s.1 = .ok (v, s'.1)
  direct : ∀ {w h s v s'}, src'.direct w h s = .ok (v, s') → src.direct w h s.1 = .ok (v, s'.1)
  refine : ∀ {rp s v s'}, src'.refine rp s = .ok (v, s') → src.refine rp s.1 = .ok (v, s'.1)
  aggregate : ∀ {tp s v s'}, src'.aggregate tp s = .ok (v, s') →
    src.aggregate tp s.1 = .ok (v, s'.1)
  collective : ∀ {w h s v s'}, src'.collective w h s = .ok (v, s') →
    src.collective w h s.1 = .ok (v, s'.1)
  offset : ∀ s, src'.offset s = src.offset s.1

/-- Charging a symbol dictionary back end keeps its answers. -/
theorem dictSource_sim {σ τ : Type} (scan : Scan σ) (aggScan : Scan τ) (factor cut : Nat)
    (src : _root_.JBIG2.SymbolDict.Source σ)
    (agg : _root_.JBIG2.Text.Params → _root_.JBIG2.Text.Source τ) (get : σ → τ) (set : σ → τ → σ)
    (hagg : ∀ tp s b t, _root_.JBIG2.Text.decodeWith tp (agg tp) (get s) = .ok (b, t) →
      src.aggregate tp s = .ok (b, set s t)) :
      DictSim (dictSource scan aggScan factor cut src agg get set) src where
  int h := by
    simp only [dictSource] at h
    split at h
    · cases h
    split at h
    · cases h
    rename_i hs
    split at h
    · cases h
    · cases h; exact hs
  symbolId h := by
    simp only [dictSource] at h
    split at h
    · cases h
    split at h
    · cases h
    · rename_i hs; cases h; exact hs
  direct h := by
    simp only [dictSource] at h
    split at h
    · cases h
    split at h
    · cases h
    · rename_i hs; cases h; exact hs
  refine h := by
    simp only [dictSource] at h
    split at h
    · cases h
    split at h
    · cases h
    · rename_i hs; cases h; exact hs
  aggregate h := by
    simp only [dictSource] at h
    split at h
    · cases h
    split at h
    · cases h
    · rename_i hs; cases h; exact hagg _ _ _ _ (text_decodeWith (textSource_sim _ _ _) hs)
  collective h := by
    simp only [dictSource] at h
    split at h
    · cases h
    split at h
    · cases h
    · rename_i hs; cases h; exact hs
  offset _ := rfl

section Dict
variable {σ : Type} {src' : _root_.JBIG2.SymbolDict.Source (σ × Nat)}
  {src : _root_.JBIG2.SymbolDict.Source σ} (H : DictSim src' src)
include H

/-- Integers that must not be out of band. -/
theorem dict_value {t s v s'} (h : src'.value t s = .ok (v, s')) :
    src.value t s.1 = .ok (v, s'.1) := by
  unfold _root_.JBIG2.SymbolDict.Source.value at h ⊢
  split at h
  · rename_i hs; cases h; rw [H.int hs]
  · cases h
  · cases h

/-- The bitmap of a new symbol. -/
theorem dict_symbolBitmap {p w ht syms s v s'}
    (h : _root_.JBIG2.SymbolDict.symbolBitmap p src' w ht syms s = .ok (v, s')) :
    _root_.JBIG2.SymbolDict.symbolBitmap p src w ht syms s.1 = .ok (v, s'.1) := by
  unfold _root_.JBIG2.SymbolDict.symbolBitmap at h ⊢
  split at h
  · rename_i hp; rw [ite_eq_left hp]
    split at h
    · cases h
    rename_i n s1 h1; rw [dict_value H h1]; simp only
    split at h
    · cases h
    rename_i h2; rw [ite_eq_right h2]
    split at h
    · rename_i h3; rw [ite_eq_left h3]
      unfold _root_.JBIG2.SymbolDict.refineOne at h ⊢
      split at h
      · cases h
      rename_i h4; rw [H.symbolId h4]; simp only
      split at h
      · cases h
      rename_i h5; rw [dict_value H h5]; simp only
      split at h
      · cases h
      rename_i h6; rw [dict_value H h6]; simp only
      split at h
      · cases h
      exact H.refine h
    · rename_i h3; rw [ite_eq_right h3]
      split at h
      · cases h
      rename_i h4
      rw [H.offset] at h4
      rw [h4]
      exact H.aggregate h
  · rename_i hp; rw [ite_eq_right hp]
    exact H.direct h

/-- One new symbol. -/
theorem dict_addSymbol {p ht w work ws syms s v v2 s'}
    (h : _root_.JBIG2.SymbolDict.addSymbol p src' ht w work ws syms s = .ok (v, v2, s')) :
    _root_.JBIG2.SymbolDict.addSymbol p src ht w work ws syms s.1 = .ok (v, v2, s'.1) := by
  unfold _root_.JBIG2.SymbolDict.addSymbol at h ⊢
  split at h
  · cases h
  rename_i h1
  rw [H.offset] at h1
  rw [h1]; simp only
  split at h
  · rename_i hp; rw [ite_eq_left hp]; cases h; rfl
  · rename_i hp; rw [ite_eq_right hp]
    split at h
    · cases h
    rename_i h2; rw [dict_symbolBitmap H h2]; cases h; rfl

/-- The symbols of a height class. -/
theorem dict_classLoop {p ht} : ∀ {m symW work ws syms s v v2 s'},
    _root_.JBIG2.SymbolDict.classLoop p src' ht m symW work ws syms s = .ok (v, v2, s') →
    _root_.JBIG2.SymbolDict.classLoop p src ht m symW work ws syms s.1 = .ok (v, v2, s'.1)
  | 0, _, _, _, _, _, _, _, _, h => by
    unfold _root_.JBIG2.SymbolDict.classLoop at h ⊢
    split at h
    · rename_i h1; rw [H.int h1]; cases h; rfl
    · cases h
    · cases h
  | m + 1, _, _, _, _, _, _, _, _, h => by
    unfold _root_.JBIG2.SymbolDict.classLoop at h ⊢
    split at h
    · cases h
    · rename_i h1; rw [H.int h1]; cases h; rfl
    · rename_i h1; rw [H.int h1]; simp only
      split at h
      · cases h
      rename_i h2; rw [ite_eq_right h2]
      split at h
      · cases h
      rename_i h3; rw [dict_addSymbol H h3]
      exact dict_classLoop h

/-- The end of a height class. -/
theorem dict_finishClass {p ht ws syms s v s'}
    (h : _root_.JBIG2.SymbolDict.finishClass p src' ht ws syms s = .ok (v, s')) :
    _root_.JBIG2.SymbolDict.finishClass p src ht ws syms s.1 = .ok (v, s'.1) := by
  unfold _root_.JBIG2.SymbolDict.finishClass at h ⊢
  split at h
  · rename_i hp; rw [ite_eq_left hp]
    simp only at h ⊢
    split at h
    · cases h
    rename_i h1
    rw [H.offset] at h1
    rw [h1]; simp only
    split at h
    · cases h
    rename_i h2; rw [H.collective h2]; cases h; rfl
  · rename_i hp; rw [ite_eq_right hp]; cases h; rfl

/-- The height classes. -/
theorem dict_heightLoop {p} : ∀ {fuel e work st s v s'},
    _root_.JBIG2.SymbolDict.heightLoop p src' fuel e work st s = .ok (v, s') →
    _root_.JBIG2.SymbolDict.heightLoop p src fuel e work st s.1 = .ok (v, s'.1)
  | 0, _, _, _, _, _, _, h => by
    unfold _root_.JBIG2.SymbolDict.heightLoop at h ⊢
    split at h
    · rename_i h1; rw [ite_eq_left h1]; cases h; rfl
    · cases h
  | fuel + 1, _, _, ⟨_, _, _⟩, _, _, _, h => by
    unfold _root_.JBIG2.SymbolDict.heightLoop at h ⊢
    split at h
    · rename_i h1; rw [ite_eq_left h1]; cases h; rfl
    rename_i h1; rw [ite_eq_right h1]
    split at h
    · cases h
    rename_i h2; rw [dict_value H h2]; simp only
    split at h
    · cases h
    rename_i h3
    rw [h3]
    simp only at h ⊢
    split at h
    · cases h
    rename_i h4; rw [dict_classLoop H h4]; simp only
    split at h
    · cases h
    rename_i h5; rw [dict_finishClass H h5]; simp only
    split at h
    · rename_i h6; rw [ite_eq_left h6]
      split at h
      · cases h
      · exact dict_heightLoop h
    · rename_i h6; rw [ite_eq_right h6]
      exact dict_heightLoop h

/-- The export flags. -/
theorem dict_exportLoop {total} : ∀ {fuel i cur idx s v s'},
    _root_.JBIG2.SymbolDict.exportLoop src' total fuel i cur idx s = .ok (v, s') →
    _root_.JBIG2.SymbolDict.exportLoop src total fuel i cur idx s.1 = .ok (v, s'.1)
  | 0, _, _, _, _, _, _, h => by
    unfold _root_.JBIG2.SymbolDict.exportLoop at h
    cases h
  | fuel + 1, _, _, _, _, _, _, h => by
    unfold _root_.JBIG2.SymbolDict.exportLoop at h ⊢
    split at h
    · cases h
    rename_i h1; rw [dict_value H h1]; simp only
    split at h
    · cases h
    rename_i h2; rw [ite_eq_right h2]
    simp only at h ⊢
    split at h
    · rename_i h3; rw [ite_eq_left h3]; cases h; rfl
    · rename_i h3; rw [ite_eq_right h3]
      exact dict_exportLoop h

/-- A symbol dictionary decoded under the allowance is the decoder's. -/
theorem dict_decode {p s v s'} (h : _root_.JBIG2.SymbolDict.decode p src' s = .ok (v, s')) :
    _root_.JBIG2.SymbolDict.decode p src s.1 = .ok (v, s'.1) := by
  unfold _root_.JBIG2.SymbolDict.decode at h ⊢
  split at h
  · cases h
  rename_i h1; rw [dict_heightLoop H h1]; simp only
  split at h
  · cases h
  rename_i h2; rw [dict_exportLoop H h2]; simp only
  split at h
  · cases h
  rename_i h3
  rw [H.offset] at h3
  rw [h3]; cases h; rfl

end Dict

/-! ## Segments -/

/-- A text region segment decoded under the allowance is the decoder's. -/
theorem textSegment_eq {L : _root_.JBIG2.Limits} {data : Reader} {refs : List Referred}
    {k k' : Nat} {r : RegionInfo × Bitmap} (h : textSegment L data refs k = .ok (r, k')) :
    _root_.JBIG2.decodeTextSegment L data refs = .ok r := by
  unfold textSegment at h
  unfold _root_.JBIG2.decodeTextSegment
  obtain ⟨⟨hd, rd⟩, h1, h⟩ := bind_ok h
  obtain ⟨u, h2, h⟩ := bind_ok h
  obtain ⟨k1, h3, h⟩ := bind_ok h
  simp only [h1, h2, ok_bind]
  simp only at h
  split at h
  · rename_i hf
    simp only [hf]
    unfold _root_.JBIG2.Text.decodeRegion
    split at h
    · obtain ⟨_, h4, _⟩ := bind_ok h; cases h4
    rename_i hh
    obtain ⟨_, h4, h⟩ := bind_ok h
    obtain ⟨_, h5, h⟩ := bind_ok h
    obtain ⟨⟨b, d, k2⟩, h6, h⟩ := bind_ok h
    have h7 := text_decodeWith (textSource_sim _ _ _) h6
    cases h
    simp only [hh, Bool.false_eq_true, ↓reduceIte, h4, h5, ok_bind, _root_.JBIG2.Text.decodeE]
    simp only [h7, ok_bind]
    rfl
  · rename_i hf hhf
    simp only [hhf]
    obtain ⟨_, h4, h⟩ := bind_ok h
    obtain ⟨tb, h5, h⟩ := bind_ok h
    obtain ⟨k2, h6, h⟩ := bind_ok h
    obtain ⟨k2', h6', h⟩ := bind_ok h
    obtain ⟨⟨sc, rd2⟩, h7, h⟩ := bind_ok h
    obtain ⟨_, h8, h⟩ := bind_ok h
    obtain ⟨⟨b, d, k3⟩, h9, h⟩ := bind_ok h
    have h10 := text_decodeWith (textSource_sim _ _ _) h9
    cases h
    simp only [h4, h5, h7, ok_bind]
    unfold _root_.JBIG2.Text.decodeRegionHuffman _root_.JBIG2.Text.decodeHuffman
    simp only [h8, ok_bind]
    simp only [h10, ok_bind]
    rfl

/-- The arithmetic back end's aggregates are text regions on its MQ decoder. -/
theorem arith_agg (p : _root_.JBIG2.SymbolDict.Params) (tp : _root_.JBIG2.Text.Params)
    (s : _root_.JBIG2.SymbolDict.ArithState) (b : Bitmap) (t : _root_.JBIG2.MQ.Dec)
    (h : _root_.JBIG2.Text.decodeWith tp
      (_root_.JBIG2.Text.arithSource (_root_.JBIG2.Text.refineContextCount tp) tp.symCodeLen) s.d
        = .ok (b, t)) :
    (_root_.JBIG2.SymbolDict.arithSource p).aggregate tp s = .ok (b, { s with d := t }) := by
  simp only [_root_.JBIG2.SymbolDict.arithSource, _root_.JBIG2.Text.decodeE, h]

set_option hygiene false in
/-- The end of `dictArith_eq`, once the starting contexts are known. -/
local macro "arith_tail" : tactic => `(tactic| (
  simp only at h
  unfold _root_.JBIG2.SymbolDict.decodeArith
  split at h
  · obtain ⟨_, h4, _⟩ := bind_ok h; cases h4
  rename_i hh
  obtain ⟨⟨res, st, k2⟩, h3, h⟩ := bind_ok h
  have h4 := dict_decode (dictSource_sim _ _ _ _ _ _ _ _ (arith_agg _)) h3
  cases h
  rw [ite_eq_right hh, h4]
  rfl))

/-- The Huffman back end's aggregates are text regions on its state. -/
theorem huff_agg (p : _root_.JBIG2.SymbolDict.Params) (tb : _root_.JBIG2.SymbolDict.HuffTables)
    (agg : _root_.JBIG2.Text.HuffTables) (tp : _root_.JBIG2.Text.Params)
    (s : _root_.JBIG2.Text.HuffState) (b : Bitmap) (t : _root_.JBIG2.Text.HuffState)
    (h : _root_.JBIG2.Text.decodeWith tp (_root_.JBIG2.Text.huffSource tp agg) (id s)
      = .ok (b, t)) :
    (_root_.JBIG2.SymbolDict.huffSource p tb agg).aggregate tp s = .ok (b, t) := h

/-- An arithmetic dictionary decoded under the allowance is the decoder's. -/
theorem dictArith_eq {L : _root_.JBIG2.Limits} {hd inputs r start k x k'}
    (h : dictArith L hd inputs r start k = .ok (x, k')) :
    _root_.JBIG2.SymbolSegment.decodeArith L hd inputs r start = .ok x := by
  unfold dictArith at h
  unfold _root_.JBIG2.SymbolSegment.decodeArith
  obtain ⟨_, h1, h⟩ := bind_ok h
  simp only [h1, ok_bind]
  cases start with
  | none =>
    obtain ⟨_, h2, h⟩ := bind_ok h
    cases h2
    simp only [pure_bind_ok]
    arith_tail
  | some c =>
    simp only at h ⊢
    split at h
    · rename_i hc
      obtain ⟨_, h2, h⟩ := bind_ok h
      cases h2
      simp only [ite_eq_left hc, pure_bind_ok]
      arith_tail
    · obtain ⟨_, h2, _⟩ := bind_ok h; cases h2

set_option hygiene false in
/-- The end of `dictHuffman_eq`, once the starting contexts are known. -/
local macro "huff_tail" : tactic => `(tactic| (
  try simp only at h
  unfold _root_.JBIG2.SymbolDict.decodeHuffman
  split at h
  · obtain ⟨_, h4, _⟩ := bind_ok h; cases h4
  rename_i hh
  obtain ⟨⟨res, st, k2⟩, h3, h⟩ := bind_ok h
  have h4 := dict_decode (dictSource_sim _ _ _ _ _ _ _ _ (huff_agg _ _ _)) h3
  cases h
  rw [ite_eq_left (by simpa using hh)]
  simp only at h4
  rw [h4]
  rfl))

/-- A Huffman dictionary decoded under the allowance is the decoder's. -/
theorem dictHuffman_eq {L : _root_.JBIG2.Limits} {hd inputs tb r start k x k'}
    (h : dictHuffman L hd inputs tb r start k = .ok (x, k')) :
    _root_.JBIG2.SymbolSegment.decodeHuffman L hd inputs tb r start = .ok x := by
  unfold dictHuffman at h
  unfold _root_.JBIG2.SymbolSegment.decodeHuffman
  obtain ⟨_, h1, h⟩ := bind_ok h
  simp only [h1, ok_bind]
  cases start with
  | none =>
    obtain ⟨_, h2, h⟩ := bind_ok h
    cases h2
    simp only [pure_bind_ok]
    huff_tail
  | some c =>
    simp only at h ⊢
    split at h
    · rename_i hc
      obtain ⟨_, h2, h⟩ := bind_ok h
      cases h2
      rw [ite_eq_left hc]
      simp only [pure_bind_ok]
      huff_tail
    · obtain ⟨_, h2, _⟩ := bind_ok h; cases h2

/-- A symbol dictionary segment decoded under the allowance is the decoder's. -/
theorem dictSegment_eq {L : _root_.JBIG2.Limits} {data : Reader} {refs : List Referred}
    {k k' : Nat} {d : _root_.JBIG2.SymbolDictionary}
    (h : dictSegment L data refs k = .ok (d, k')) :
    _root_.JBIG2.decodeSymbolSegment L data refs = .ok d := by
  unfold dictSegment at h
  unfold _root_.JBIG2.decodeSymbolSegment
  obtain ⟨⟨hd, rd⟩, h1, h⟩ := bind_ok h
  simp only [h1, ok_bind]
  simp only at h
  split at h
  · obtain ⟨_, h4, _⟩ := bind_ok h; cases h4
  rename_i hh
  rw [ite_eq_right hh]
  obtain ⟨_, h2, h⟩ := bind_ok h
  obtain ⟨k1, _, h⟩ := bind_ok h
  obtain ⟨st, h3, h⟩ := bind_ok h
  simp only [h2, h3, ok_bind]
  split at h
  · rename_i hf
    rw [ite_eq_left hf]
    obtain ⟨tb, h4, h⟩ := bind_ok h
    obtain ⟨⟨⟨res, gr⟩, k2⟩, h5, h⟩ := bind_ok h
    simp only [h4, ok_bind, dictHuffman_eq h5]
    cases h; rfl
  · rename_i hf
    rw [ite_eq_right hf]
    obtain ⟨⟨⟨res, gb, gr⟩, k2⟩, h5, h⟩ := bind_ok h
    simp only [ok_bind, dictArith_eq h5]
    cases h; rfl

/-! ## The image -/

open _root_.JBIG2 (DecodeOptions Input Node Structure Page) in
/-- **What a segment costs**: at least what its header declares (`cost`), and that much was
left. -/
theorem step_cost {L : _root_.JBIG2.Limits} {opt : DecodeOptions} {inp : Input}
    {st : _root_.JBIG2.Control.State} {i : Nat} {n : Node} {k k' : Nat}
    {x : _root_.JBIG2.Control.Next} (h : step L opt inp st i n k = .ok (x, k')) :
    k' + cost inp st n ≤ k := by
  unfold step at h
  split at h
  · cases h
  rename_i k1 hk
  have hk := take_ok hk
  split at h
  · obtain ⟨r, h1, h⟩ := bind_ok h
    obtain ⟨refs, h2, h⟩ := bind_ok h
    obtain ⟨⟨d, k2⟩, h3, h⟩ := bind_ok h
    obtain ⟨y, h4, h⟩ := bind_ok h
    cases h; omega
  iterate 3
    obtain ⟨r, h1, h⟩ := bind_ok h
    obtain ⟨ps, h0, h⟩ := bind_ok h
    obtain ⟨refs, h2, h⟩ := bind_ok h
    obtain ⟨⟨d, k2⟩, h3, h⟩ := bind_ok h
    obtain ⟨y, h4, h⟩ := bind_ok h
    cases h; omega
  · split at h
    · cases h
    · cases h; omega

open _root_.JBIG2 (DecodeOptions Input Node Structure Page) in
/-- One segment under the allowance is the decoder's step. -/
theorem step_eq {L : _root_.JBIG2.Limits} {opt : DecodeOptions} {inp : Input}
    {st : _root_.JBIG2.Control.State} {i : Nat} {n : Node} {k k' : Nat}
    {x : _root_.JBIG2.Control.Next} (h : step L opt inp st i n k = .ok (x, k')) :
    _root_.JBIG2.Control.step L opt inp st i n = .ok x := by
  unfold step at h
  split at h
  · cases h
  split at h
  · rename_i ht
    obtain ⟨r, h1, h⟩ := bind_ok h
    obtain ⟨refs, h2, h⟩ := bind_ok h
    obtain ⟨⟨d, k2⟩, h3, h⟩ := bind_ok h
    obtain ⟨y, h4, h⟩ := bind_ok h
    cases h
    have h5 := dictSegment_eq h3
    rw [← h4]
    unfold _root_.JBIG2.Control.step
    simp only [ht, _root_.JBIG2.Control.fast, h1, h2, h5, ok_bind]
  iterate 3
    rename_i ht
    obtain ⟨r, h1, h⟩ := bind_ok h
    obtain ⟨ps, h0, h⟩ := bind_ok h
    obtain ⟨refs, h2, h⟩ := bind_ok h
    obtain ⟨⟨d, k2⟩, h3, h⟩ := bind_ok h
    obtain ⟨y, h4, h⟩ := bind_ok h
    cases h
    have h5 := textSegment_eq h3
    rw [← h4]
    unfold _root_.JBIG2.Control.step
    simp only [ht, _root_.JBIG2.Control.fast, h1, h2, h5, h0, ok_bind]
  · split at h
    · cases h
    · rename_i h1; cases h; exact h1

open _root_.JBIG2 (DecodeOptions Input Node Structure Page) in
/-- **No pixel changes, segment by segment**: a walk that stays within the allowance ends in the
state of the decoder's walk. -/
theorem walk_eq {L : _root_.JBIG2.Limits} {opt : DecodeOptions} {inp : Input} :
    ∀ {ns : List Node} {i : Nat} {st st' : _root_.JBIG2.Control.State} {k k' : Nat},
      walk L opt inp ns i st k = .ok (st', k') →
      _root_.JBIG2.Control.walk L opt inp ns i st = .ok st'
  | [], _, _, _, _, _, h => by
    unfold walk at h; cases h; rfl
  | n :: rest, i, st, st', k, k', h => by
    unfold walk at h
    unfold _root_.JBIG2.Control.walk _root_.JBIG2.Control.walkWith
    split at h
    · rename_i hd; rw [ite_eq_left hd]
      split at h
      · cases h
      · rename_i h1; cases h; rw [step_eq (stepOr_ok h1)]
      · rename_i h1; rw [step_eq (stepOr_ok h1)]
        simp only at h ⊢
        split at h
        · cases h
        rename_i h2; rw [h2]
        exact walk_eq h
    · rename_i hd; rw [ite_eq_right hd]
      exact walk_eq h

/-- The segments that `walk` decodes, with the state each one meets: the costs of the nodes of the
selected pages, up to an end-of-file segment. -/
def costs (L : _root_.JBIG2.Limits) (opt : _root_.JBIG2.DecodeOptions) (inp : _root_.JBIG2.Input) :
    List _root_.JBIG2.Node → Nat → _root_.JBIG2.Control.State → List Nat
  | [], _, _ => []
  | n :: rest, i, st =>
    if opt.pages.decodes (_root_.JBIG2.Control.pageOf n) then
      cost inp st n :: match _root_.JBIG2.Control.step L opt inp st i n with
        | .ok (.cont st') =>
          costs L opt inp rest (i + 1) (_root_.JBIG2.Control.releaseReferred opt st' n)
        | _ => []
    else costs L opt inp rest (i + 1) (_root_.JBIG2.Control.releaseReferred opt st n)

open _root_.JBIG2 (DecodeOptions Input Node Structure Page) in
/-- **One allowance for the whole image**: what the headers of all decoded segments declare adds
up to at most the allowance. Each cost is at least `segmentCost`, so this bounds the number of
decoded segments too. -/
theorem walk_cost {L : _root_.JBIG2.Limits} {opt : DecodeOptions} {inp : Input} :
    ∀ {ns : List Node} {i : Nat} {st st' : _root_.JBIG2.Control.State} {k k' : Nat},
      walk L opt inp ns i st k = .ok (st', k') → k' + (costs L opt inp ns i st).sum ≤ k
  | [], _, _, _, _, _, h => by
    unfold walk at h; cases h; simp [costs]
  | n :: rest, i, st, st', k, k', h => by
    unfold walk at h
    unfold costs
    split at h
    · rename_i hd; rw [ite_eq_left hd]
      split at h
      · cases h
      · rename_i h1; cases h
        replace h1 := stepOr_ok h1
        have := step_cost h1
        rw [step_eq h1]
        simpa using this
      · rename_i h1
        replace h1 := stepOr_ok h1
        have h2 := step_cost h1
        rw [step_eq h1]
        simp only at h ⊢
        split at h
        · cases h
        have h3 := walk_cost h
        simp only [List.sum_cons]
        omega
    · rename_i hd; rw [ite_eq_right hd]
      exact walk_cost h

/-- No segment is free. -/
theorem cost_ge (inp : _root_.JBIG2.Input) (st : _root_.JBIG2.Control.State)
    (n : _root_.JBIG2.Node) : segmentCost ≤ cost inp st n := by
  unfold cost; exact Nat.le_add_right _ _

open _root_.JBIG2 (DecodeOptions Input Node Structure Page) in
/-- **No pixel changes**: the pages decoded under the allowance are the pages of the pinned
decoder's `JBIG2.decodeStructure`. -/
theorem decodeStructure_eq {L : _root_.JBIG2.Limits} {opt : DecodeOptions} {inp : Input}
    {s : Structure} {k k' : Nat} {ps : Array Page}
    (h : decodeStructure L opt inp s k = .ok (ps, k')) :
    _root_.JBIG2.decodeStructure L opt inp s = .ok ps := by
  unfold decodeStructure at h
  obtain ⟨⟨st, k1⟩, h1, h⟩ := bind_ok h
  obtain ⟨st2, h2, h⟩ := bind_ok h
  cases h
  replace h2 : _root_.JBIG2.Control.emitAll L st 0 _root_.JBIG2.Control.fast = .ok st2 := by
    cases he : _root_.JBIG2.Control.emitAll L st 0 _root_.JBIG2.Control.fast with
    | error e => rw [he] at h2; cases h2
    | ok x => rw [he] at h2; cases h2; rfl
  unfold _root_.JBIG2.decodeStructure
  have h3 := walk_eq h1
  unfold _root_.JBIG2.Control.walk at h3
  rw [h3]
  simp only [bind, Except.bind]
  rw [h2]
  rfl

open _root_.JBIG2 (DecodeOptions Input Node Structure Page) in
/-- **What the image is charged covers its segments** (task 29.21): the units that `decodeStructure`
took from `k` are at least what the headers of the decoded segments declare. -/
theorem decodeStructure_cost {L : _root_.JBIG2.Limits} {opt : DecodeOptions} {inp : Input}
    {s : Structure} {k k' : Nat} {ps : Array Page}
    (h : decodeStructure L opt inp s k = .ok (ps, k')) :
    k' + (costs L opt inp s.nodes.toList 0 {}).sum ≤ k := by
  unfold decodeStructure at h
  obtain ⟨⟨st, k1⟩, h1, h⟩ := bind_ok h
  obtain ⟨st2, _, h⟩ := bind_ok h
  cases h
  exact walk_cost h1

/-- **An image spends at most what it was given** (task 29.21). -/
theorem decode_le (limits : LeanPdf.Limits) (w h : Nat) (globals : Option ByteArray)
    (data : ByteArray) (left : Nat) : (decode limits w h globals data left).used ≤ left := by
  unfold decode
  dsimp only
  split
  · exact Nat.zero_le _
  · split
    · dsimp only; omega
    · split
      · dsimp only; omega
      · split
        · dsimp only; omega
        · split <;> (dsimp only; omega)

end LeanPdf.Spec.Jbig2Work
