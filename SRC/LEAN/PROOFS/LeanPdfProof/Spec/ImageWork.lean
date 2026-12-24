import LeanPdfProof.Spec.RegionWork
import LeanPdfProof.Spec.Jbig2Work

/-!
# The image work of a page and of a tile (task 29.21)

Plan.md §3 rule 2 (resource limits), §5.2. Decoding the images of a page has one allowance,
`Limits.maxImageWork`, held in a purse (`Image.Purse`). Proved here:

* `loadImages_work`, `loadInlineFrom_work`: the images of a page, XObjects, masks and inline images
  together, are charged at most the allowance, and the allowance is never changed on the way.
* `pay_ok`: work that is paid for fitted what was left, and is charged in full. The JPEG decoder and
  the conversion to pixels run only after such a payment; how long a unit of theirs takes is
  measured, not proved (`SRC/DOC/render-work-calibration.md`).
* `CCITT.decode_le`, `JPX.decode_le` (beside their definitions) and
  `Jbig2Work.decode_le`: the three decoders that count while they decode spend at most what they
  were given. Their counts are exact: a fax code, a sample in a coding pass, a pixel of a region.
  `ccitt_eq`: the allowance changes no fax row.
* `foldItems_steps_le`, `windowItems_steps_le`: **painting**. The allowance bound of
  `RegionWork.windowPaths_steps_le` extended from path items to image items: a window that is stopped
  among paths and images counted at most its allowance plus one inner unit. An image that was refused
  counts one step more than the state has left (`Image.renderImage`), so the page stops at it.

Not covered: shadings (their steps are counted, but one shading is painted to its end), tiling
patterns and Type 3 glyphs. The last two get what the page has left since this task and stop inside the
item (`Tiling.CellPainter`), which is tested, not proved.
-/

namespace LeanPdf.Spec.ImageWork

open LeanPdf LeanPdf.Core LeanPdf.Core.Content
open LeanPdf.Core.Raster LeanPdf.Core.Raster.Geom
open LeanPdf.Core.Raster.Image (Purse CodecBudget ImageTable)

/-! ## 1. Loading the images of a page -/

/-- **Paid work fitted**: `pay` lets work start only when it fits what is left of the purse, and then
charges it in full. -/
theorem pay_ok {σ : Type} {b : CodecBudget σ} {limits : Limits} {s s' : σ × Purse} {n : Nat}
    (h : b.withPurse.pay limits s n = (.ok (), s')) :
    s'.2.used = s.2.used + n ∧ s'.2.used ≤ s'.2.total := by
  unfold CodecBudget.pay CodecBudget.withPurse at h
  dsimp only at h
  split at h
  · rename_i hn
    cases h
    exact ⟨Purse.spend_used (Nat.le_trans hn (Nat.min_le_left _ _)), Purse.le _⟩
  · cases h

/-- `foldDeep` keeps what every step keeps. -/
theorem foldDeep_keeps {α : Type} (P : α → Prop) (f : α → DisplayItem → α)
    (hf : ∀ a it, P a → P (f a it)) :
    ∀ (n : Nat) (items : DisplayList) (a : α), P a → P (DisplayList.foldDeep f n a items) := by
  have list : ∀ (g : α → DisplayItem → α), (∀ a it, P a → P (g a it)) →
      ∀ (l : List DisplayItem) (a : α), P a → P (l.foldl g a) := by
    intro g hg l
    induction l with
    | nil => intro a h; exact h
    | cons x xs ih => intro a h; exact ih _ (hg _ _ h)
  intro n
  induction n with
  | zero =>
    intro items a h
    unfold DisplayList.foldDeep
    rw [← Array.foldl_toList]
    exact list f hf _ _ h
  | succ n ih =>
    intro items a h
    unfold DisplayList.foldDeep
    rw [← Array.foldl_toList]
    refine list _ (fun a it h => ?_) _ _ h
    split
    · exact ih _ _ (hf _ _ h)
    · exact hf _ _ h

/-- Adding an image XObject keeps the allowance. -/
theorem add_total {σ : Type} (src : Source σ) (acc : ImageTable × σ) (num gen : Nat)
    (exts : List ((Nat × Nat) × Image.Extent)) (budget : CodecBudget σ) :
    (ImageTable.add src acc num gen exts budget).1.purse.total = acc.1.purse.total :=
  Image.addImage_total ..

/-- **The images of a page are charged at most `Limits.maxImageWork`** (XObjects and their masks). -/
theorem loadImages_work {σ : Type} (limits : Limits) (src : Source σ) (s : σ) (res : Dict)
    (items : DisplayList) (exts : List ((Nat × Nat) × Image.Extent)) (budget : CodecBudget σ)
    (work : Nat) :
    let t := (Image.loadImages limits src s res items exts budget work).1
    t.purse.total = limits.maxImageWork ∧ t.purse.used ≤ limits.maxImageWork := by
  have h : (Image.loadImages limits src s res items exts budget work).1.purse.total =
      limits.maxImageWork := by
    unfold Image.loadImages
    refine foldDeep_keeps (fun a : ImageTable × σ => a.1.purse.total = limits.maxImageWork) _
      (fun a it ha => ?_) _ _ _ rfl
    split
    · exact (Image.addImage_total ..).trans ha
    · exact ha
  exact ⟨h, h ▸ Purse.le _⟩

/-- **So are its inline images**, from the same allowance. -/
theorem loadInlineFrom_work (t : ImageTable) (src : Source Filter.Budget) (b : Filter.Budget)
    (view : Option Aff) (items : DisplayList) :
    let t' := (t.loadInlineFrom src b view items).1
    t'.purse.total = t.purse.total ∧ t'.purse.used ≤ t.purse.total := by
  have h : (t.loadInlineFrom src b view items).1.purse.total = t.purse.total := by
    unfold ImageTable.loadInlineFrom
    refine foldDeep_keeps (fun a : ImageTable × Filter.Budget => a.1.purse.total = t.purse.total) _
      (fun a it ha => ?_) _ _ _ rfl
    split
    · exact (Image.addInline_total ..).trans ha
    · exact ha
  exact ⟨h, h ▸ Purse.le _⟩

/-! ## 2. The fax decoder -/

open LeanPdf.Quarantine in
/-- **The allowance changes no fax row**: with iterations left over, the rows are those of the
decoder's full number of iterations. -/
theorem ccitt_eq (p : CCITT.Params) (maxRows : Nat) (b : ByteArray) (fuel more : Nat)
    (st : CCITT.St) (h : 0 < (CCITT.runLeft p maxRows b fuel st).2) :
    (CCITT.runLeft p maxRows b fuel st).1 = CCITT.run p maxRows b (fuel + more) st := by
  rw [CCITT.runLeft_eq, CCITT.runLeft_mono p maxRows b fuel more st h]

/-! ## 3. Painting paths and images -/

/-- One inner unit of a path or an image in a `W × H` buffer costs at most `U`: a path as in
`Clip.ItemUnit`, in a plain colour (`pf` holds no pattern for it); an image one level of its clip, one
compositing of the buffer and the reads of one downscale. -/
def Unit (cfg : Fill.Config) (W H U : Nat) (pf : Glyph.PageFonts) : DisplayItem → Prop
  | .image _ _ _ clip => W * H + pf.images.limits.maxImagePixels < U ∧ ∀ cp ∈ clip,
      Clip.pathCost cfg W H cp.path + (W * H + pf.images.limits.maxImagePixels) ≤ U
  | .fillPath p r s clip => Clip.ItemUnit cfg W H U (.fillPath p r s clip) ∧
      pf.tilings.tileOf s.color s.pattern = none ∧ pf.shadings.patternOf s.color s.pattern = none
  | .strokePath p s clip => Clip.ItemUnit cfg W H U (.strokePath p s clip) ∧
      pf.tilings.tileOf s.color s.pattern = none ∧ pf.shadings.patternOf s.color s.pattern = none
  | _ => False

/-- One path or image adds at most the room and one inner unit. -/
theorem renderItemWith_steps_le_room (cfg : Fill.Config) (m : Aff) (W H U : Nat)
    (stroke : Clip.StrokeFn) (pf : Glyph.PageFonts) (paint : Tiling.CellPainter) (st : Glyph.TState)
    (it : DisplayItem) (hU : Unit cfg W H U pf it) :
    (Glyph.renderItemWith cfg m W H stroke pf paint st it).rs.steps ≤
      st.rs.steps + st.rs.room + U := by
  cases it with
  | image src ctm fill clip =>
    simp only [Glyph.renderItemWith]
    exact Image.renderImage_steps_le_room cfg m W H U pf.images st.rs src ctm fill clip hU.2 hU.1
  | fillPath p r s clip =>
    obtain ⟨h, ht, hs⟩ := hU
    simp only [Glyph.renderItemWith, ht, Shading.renderFill, hs]
    exact Clip.renderItem_steps_le_room cfg m W H U stroke st.rs _ h
  | strokePath p s clip =>
    obtain ⟨h, ht, hs⟩ := hU
    simp only [Glyph.renderItemWith, ht, Shading.renderStroke, hs]
    exact Clip.renderItem_steps_le_room cfg m W H U stroke st.rs _ h
  | _ => exact hU.elim

/-- **The allowance bound for paths and images**: painting them one after another, each only while
the allowance is not spent (`Glyph.renderItemG`), counts at most the allowance plus one inner unit. -/
theorem foldItems_steps_le (cfg : Fill.Config) (m : Aff) (W H U : Nat) (stroke : Clip.StrokeFn)
    (pf : Glyph.PageFonts) :
    ∀ (l : List DisplayItem) (st : Glyph.TState), (∀ it ∈ l, Unit cfg W H U pf it) →
      st.rs.steps ≤ st.rs.limit + U →
      (l.foldl (Glyph.renderItemG cfg m W H stroke pf) st).rs.steps ≤ st.rs.limit + U
  | [], _, _, h => h
  | it :: rest, st, hl, h => by
    have hlim : (Glyph.renderItemG cfg m W H stroke pf st it).rs.limit = st.rs.limit :=
      (RegionWork.painterG_keeps cfg m W H stroke pf).paint st it
    have hs : (Glyph.renderItemG cfg m W H stroke pf st it).rs.steps ≤ st.rs.limit + U := by
      unfold Glyph.renderItemG
      split
      · exact h
      · rename_i hn
        have := renderItemWith_steps_le_room cfg m W H U stroke pf
          (Glyph.cellPainterD { cfg with page := none } stroke pf Tiling.maxTileDepth) st it
          (hl it (List.mem_cons_self ..))
        simp only [Clip.RState.room] at this
        omega
    have := foldItems_steps_le cfg m W H U stroke pf rest _
      (fun x hx => hl x (List.mem_cons_of_mem _ hx)) (hlim ▸ hs)
    rw [hlim] at this
    exact this

/-- **Work bound of a stopped window, paths and images**: the paths and images `items` painted as a
window of a prepared page count at most `windowAllowance` steps plus one inner unit. The companion of
`RegionWork.windowPaths_steps_le`. Decoding is not among them: painting decodes nothing. -/
theorem windowItems_steps_le (pp : Region.PreparedPage) (x y w h U : Nat) (items : DisplayList)
    (stroke : Clip.StrokeFn) (hw : w * h ≤ Region.maxRegionPixels)
    (hU : ∀ it ∈ items.toList, Unit (pp.windowCfg x y w h) w h U pp.fonts it) :
    (items.toList.foldl
      (Glyph.renderItemG (pp.windowCfg x y w h) (Region.regionMatrix pp.view x y) w h stroke pp.fonts)
      { rs := { buf := Clip.whiteBuf w h
                limit := (pp.windowCfg x y w h).renderAllowance w h } }).rs.steps ≤
      Region.windowAllowance pp.cfg + U :=
  Nat.le_trans (foldItems_steps_le _ _ _ _ _ _ _ _ _ hU (Nat.zero_le _))
    (Nat.add_le_add_right (RegionWork.windowCfg_allowance_le pp x y w h hw) U)

end LeanPdf.Spec.ImageWork
