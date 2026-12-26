import LeanPdf.Core.Raster.Region

/-!
# The render work allowance of a region render (task 29.5)

Plan.md §3 rule 2 (resource limits), §6 Phase 16 "Deep zoom" (tiles). A window of a prepared page
has a render work allowance of its own (`Region.windowAllowance`): one number for every window,
whatever the zoom and the page. Proved here:

* `renderItems_limit`: painting a display list never changes the allowance it started with, for
  **every** item kind (paths, text, images, shadings, tiling patterns, Type 3 glyphs, groups, soft
  masks). So the stop flag (`TState.exceeded`) compares the counted work with the allowance of the
  configuration, not with something a painter left behind.
* `renderRegion_steps`: a window `renderRegion` returns counted at most `windowAllowance` steps, for
  every item kind; `renderPageR_steps` is the same for a whole page and `Config.renderAllowance`.
* `windowPaths_steps_le`: the work of a window that is **stopped**, for path items: at most
  `windowAllowance` plus one inner unit (`Clip.ItemUnit`), the analogue of
  `Clip.renderItemsCountedAt_steps_le_limit`. Images, shadings, patterns and Type 3 glyphs have no
  such bound: they are only covered by the stop between items, as on a page.

"Steps" is the counter `RState.steps`; what it does not count (the preparation, the construction of
stroke geometry tables, the compositing of transparency layers) is not bounded here.
-/

namespace LeanPdf.Spec.RegionWork

open LeanPdf LeanPdf.Core LeanPdf.Core.Content
open LeanPdf.Core.Raster LeanPdf.Core.Raster.Geom
open LeanPdf.Core.Raster.Transparency (Painter)

/-! ## 1. The transparency driver keeps what its painter keeps -/

/-- `f` (e.g. the allowance of a renderer state) is changed by none of a painter's operations. -/
structure Keeps {S α : Type} (P : Painter S) (f : S → α) : Prop where
  /-- Replacing the buffer keeps `f`. -/
  setBuf : ∀ s b, f (P.setBuf s b) = f s
  /-- Replacing the transparency state keeps `f`. -/
  setTx : ∀ s t, f (P.setTx s t) = f s
  /-- Painting an item keeps `f`. -/
  paint : ∀ s it, f (P.paint s it) = f s
  /-- Charging work keeps `f`. -/
  charge : ∀ s n, f (P.charge s n) = f s

section Driver
variable {S α : Type} {P : Painter S} {f : S → α} (hP : Keeps P f) (W H : Nat)
include hP

/-- An item painted plainly or inside its own layer. -/
theorem paintFx_keeps (s : S) (it : DisplayItem) :
    f (Transparency.paintFx P W H s it) = f s := by
  unfold Transparency.paintFx
  split
  · dsimp only; split <;> simp only [hP.setTx, hP.paint]
  · simp only [hP.setBuf, hP.setTx, hP.paint]

/-- Materialising a lazy knockout frame. -/
theorem materializeS_keeps (s : S) : f (Transparency.materializeS P W H s) = f s := by
  unfold Transparency.materializeS
  split
  · exact hP.setTx _ _
  · rfl

variable {paintC : S → DisplayItem → S} (hC : ∀ s it, f (paintC s it) = f s)
include hC

/-- A knockout element. -/
theorem knockItem_keeps (r : Fill.IRect) (base : ByteArray) (s : S) (it : DisplayItem) :
    f (Transparency.knockItem P W H paintC r base s it) = f s := by
  simp only [Transparency.knockItem, hP.setBuf, hP.setTx, hP.paint, hC]

/-- A knockout element under a lazy frame. -/
theorem knockItemL_keeps (r : Fill.IRect) (ps : List (Fill.IRect × ByteArray))
    (rest : List Transparency.Layer) (s : S) (it : DisplayItem) :
    f (Transparency.knockItemL P W H paintC r ps rest s it) = f s := by
  simp only [Transparency.knockItemL, hP.setBuf, hP.setTx, hP.paint, hC]

/-- An item under a possible knockout frame. -/
theorem paintK_keeps (fast : Bool) (s : S) (it : DisplayItem) :
    f (Transparency.paintK P W H paintC fast s it) = f s := by
  unfold Transparency.paintK
  split
  · split
    · exact hC _ _
    · exact knockItem_keeps hP W H hC _ _ _ _
  · exact hC _ _

/-- An item under a possible lazy knockout frame. -/
theorem paintKL_keeps (s : S) (it : DisplayItem) :
    f (Transparency.paintKL P W H paintC s it) = f s := by
  unfold Transparency.paintKL
  split
  · split
    · dsimp only
      split
      · split
        · exact hC _ _
        · rw [hC, hP.setTx]
      · exact knockItemL_keeps hP W H hC _ _ _ _ _
    · rw [paintK_keeps hP W H hC, materializeS_keeps hP]
  · rw [paintK_keeps hP W H hC, materializeS_keeps hP]
  · exact paintK_keeps hP W H hC _ _ _

/-- An item, a run that fills and strokes as its own knockout group. -/
theorem paintKTL_keeps (s : S) (it : DisplayItem) :
    f (Transparency.paintKTL P W H paintC s it) = f s := by
  unfold Transparency.paintKTL
  split
  · dsimp only
    split
    · rw [hP.setTx, paintKL_keeps hP W H hC, paintKL_keeps hP W H hC, hP.setTx,
        materializeS_keeps hP]
    · rw [hC, materializeS_keeps hP]
  · exact paintKL_keeps hP W H hC _ _

omit hC in
/-- **The transparency driver keeps `f`** when the painter's operations do, at every soft-mask
nesting. -/
theorem renderTx_keeps (n : Nat) (s : S) (it : DisplayItem) :
    f (Transparency.renderTx P W H n s it) = f s := by
  cases it with
  | groupBegin g =>
    simp only [Transparency.renderTx, hP.setBuf, hP.setTx, materializeS_keeps hP]
  | groupEnd => simp only [Transparency.renderTx, hP.setBuf, hP.setTx]
  | softMask id info items =>
    cases n with
    | zero => simp only [Transparency.renderTx]
    | succ n => simp only [Transparency.renderTx, hP.setTx, hP.charge]
  | _ =>
    cases n <;>
      (simp only [Transparency.renderTx]
       exact paintKTL_keeps hP W H (paintFx_keeps hP W H) _ _)

end Driver

/-! ## 2. The item painters keep the allowance -/

/-- An image. -/
theorem renderImage_limit (cfg : Fill.Config) (m : Aff) (W H : Nat) (tbl : Image.ImageTable)
    (st : Clip.RState) (src : ImageSource) (ctm : Matrix) (fill : FillStyle) (clip : Content.Clip) :
    (Image.renderImage cfg m W H tbl st src ctm fill clip).limit = st.limit := by
  unfold Image.renderImage; split <;> rfl

/-- A shading. -/
theorem renderShading_limit (cfg : Fill.Config) (m : Aff) (W H : Nat) (tbl : Shading.ShadingTable)
    (st : Clip.RState) (r : ResRef) (name : Name) (ctm : Matrix) (alpha : Comp)
    (clip : Content.Clip) :
    (Shading.renderShading cfg m W H tbl st r name ctm alpha clip).limit = st.limit := by
  unfold Shading.renderShading; split <;> rfl

/-- A mask painted with a shading pattern. -/
theorem paintPattern_limit (cfg : Fill.Config) (m : Aff) (W H : Nat) (st : Clip.RState)
    (pat : Shading.Pattern) (base : Matrix) (mk : Fill.Mask) (alpha : Comp) (cc : Clip.ClipCache)
    (s : Nat) (mkp : Option Fill.IRect) :
    (Shading.paintPattern cfg m W H st pat base mk alpha cc s mkp).limit = st.limit := by
  unfold Shading.paintPattern; rfl

/-- A path filled with a device colour or a shading pattern. -/
theorem renderFill_limit (cfg : Fill.Config) (m : Aff) (W H : Nat) (tbl : Shading.ShadingTable)
    (st : Clip.RState) (p : Path) (rule : FillRule) (style : FillStyle) (clip : Content.Clip) :
    (Shading.renderFill cfg m W H tbl st p rule style clip).limit = st.limit := by
  unfold Shading.renderFill
  split
  · unfold Shading.renderPatternFill; exact paintPattern_limit ..
  · exact Clip.renderItem_limit ..

/-- A path stroked with a device colour or a shading pattern. -/
theorem renderStroke_limit (cfg : Fill.Config) (m : Aff) (W H : Nat) (stroke : Clip.StrokeFn)
    (tbl : Shading.ShadingTable) (st : Clip.RState) (p : Path) (style : StrokeStyle)
    (clip : Content.Clip) :
    (Shading.renderStroke cfg m W H stroke tbl st p style clip).limit = st.limit := by
  unfold Shading.renderStroke
  split
  · unfold Shading.renderPatternStroke; exact paintPattern_limit ..
  · exact Clip.renderItem_limit ..

/-- A mask painted with a tiling pattern. -/
theorem renderTiling_limit (paint : Tiling.CellPainter) (m : Aff) (W H : Nat) (st : Clip.RState)
    (pat : Tiling.Tiling) (pm : Aff) (color : Color) (mk : Fill.Mask) (alpha : Nat)
    (P mkp : Option Fill.IRect) :
    (Tiling.renderTiling paint m W H st pat pm color mk alpha P mkp).limit = st.limit := by
  unfold Tiling.renderTiling
  dsimp only
  split
  · rfl
  · split
    · rfl
    · split <;> rfl

/-- The masks of a glyph run. -/
theorem paintAll_limit (cfg : Fill.Config) (m : Aff) (W H : Nat)
    (look : Color → Option (Shading.Pattern × Matrix))
    (tl : Color → Option (Tiling.Tiling × Aff × Color)) (paint : Tiling.CellPainter)
    (cm : Option Fill.Mask) (cc : Clip.ClipCache)
    (l : List (Fill.Mask × Color × Comp × Nat × Option Fill.IRect)) :
    ∀ (s : Nat) (st : Clip.RState),
      (Glyph.paintAll cfg m W H look tl paint cm cc s st l).limit = st.limit := by
  induction l with
  | nil => intro s st; rfl
  | cons e rest ih =>
    intro s st
    obtain ⟨mk, col, a, w, mkp⟩ := e
    simp only [Glyph.paintAll]
    rw [ih]
    split
    · exact paintPattern_limit ..
    · split
      · unfold Tiling.paintTilingMask; exact renderTiling_limit ..
      · exact Clip.paintMask_limit ..

/-- A run of a Type 3 font. -/
theorem renderRun_limit (cfg : Fill.Config) (paint : Tiling.CellPainter) (m : Aff) (W H : Nat)
    (fi : Text.FontInfo) (f : Type3.T3Font) (st : Clip.RState) (gc : Type3.GlyphCache) (r : GlyphRun)
    (clip : Content.Clip) :
    (Type3.renderRun cfg paint m W H fi f st gc r clip).1.limit = st.limit := by
  unfold Type3.renderRun; split <;> rfl

/-- Any item. -/
theorem renderItemWith_limit (cfg : Fill.Config) (m : Aff) (W H : Nat) (stroke : Clip.StrokeFn)
    (pf : Glyph.PageFonts) (paint : Tiling.CellPainter) (st : Glyph.TState) (it : DisplayItem) :
    (Glyph.renderItemWith cfg m W H stroke pf paint st it).rs.limit = st.rs.limit := by
  cases it with
  | glyphRun r clip =>
    simp only [Glyph.renderItemWith]
    split
    · rfl
    · split
      · exact renderRun_limit ..
      · exact paintAll_limit ..
  | image => simp only [Glyph.renderItemWith]; exact renderImage_limit ..
  | shading => simp only [Glyph.renderItemWith]; exact renderShading_limit ..
  | fillPath =>
    simp only [Glyph.renderItemWith]
    split
    · unfold Tiling.renderTilingFill; exact renderTiling_limit ..
    · exact renderFill_limit ..
  | strokePath =>
    simp only [Glyph.renderItemWith]
    split
    · unfold Tiling.renderTilingStroke; exact renderTiling_limit ..
    · exact renderStroke_limit ..
  | _ => simp only [Glyph.renderItemWith]; exact Clip.renderItem_limit ..

/-- The page's painter keeps the allowance. -/
theorem painterG_keeps (cfg : Fill.Config) (m : Aff) (W H : Nat) (stroke : Clip.StrokeFn)
    (pf : Glyph.PageFonts) :
    Keeps (Glyph.painterG cfg m W H stroke pf) (fun s : Glyph.TState => s.rs.limit) where
  setBuf := fun _ _ => rfl
  setTx := fun _ _ => rfl
  charge := fun _ _ => rfl
  paint := fun s it => by
    show (Glyph.renderItemG cfg m W H stroke pf s it).rs.limit = s.rs.limit
    unfold Glyph.renderItemG
    split
    · rfl
    · exact renderItemWith_limit ..

/-! ## 3. Display lists, pages and windows -/

/-- The page loop keeps what the painter keeps. -/
theorem loopTx_keeps {α : Type} {P : Painter Glyph.TState} {f : Glyph.TState → α}
    (hP : Keeps P f) (W H k : Nat) (items : Array DisplayItem) :
    ∀ (n i : Nat) (s : Glyph.TState), f (Glyph.loopTx P W H k items n i s) = f s := by
  intro n
  induction n with
  | zero => intro i s; rfl
  | succ n ih =>
    intro i s
    simp only [Glyph.loopTx]
    split
    · rfl
    · split
      · rfl
      · rw [ih, renderTx_keeps hP]

/-- Closing the open layers of a stopped page keeps what the painter keeps. -/
theorem closeLayers_keeps {α : Type} {P : Painter Glyph.TState} {f : Glyph.TState → α}
    (hP : Keeps P f) (W H : Nat) :
    ∀ (n : Nat) (s : Glyph.TState), f (Glyph.closeLayers P W H n s) = f s := by
  intro n
  induction n with
  | zero => intro s; rfl
  | succ n ih =>
    intro s
    simp only [Glyph.closeLayers]
    split
    · rfl
    · rw [ih, renderTx_keeps hP]

/-- **The allowance of a finished render is the configuration's**, for every item kind. -/
theorem renderItems_limit (cfg : Fill.Config) (m : Aff) (W H : Nat) (pf : Glyph.PageFonts)
    (items : DisplayList) (stroke : Clip.StrokeFn) :
    (Glyph.renderItems cfg m W H pf items stroke).rs.limit = cfg.renderAllowance W H := by
  have hP := painterG_keeps cfg m W H stroke pf
  have hl := loopTx_keeps hP W H Transparency.maxMaskDepth
    (Glyph.liftSh Transparency.maxMaskDepth items)
    (Glyph.liftSh Transparency.maxMaskDepth items).size 0
    { rs := { buf := Clip.whiteBuf W H, limit := cfg.renderAllowance W H } }
  simp only [Glyph.renderItems]
  generalize Glyph.loopTx _ _ _ _ _ _ _ _ = s at hl ⊢
  split
  · exact (closeLayers_keeps hP W H _ s).trans hl
  · exact hl

/-- A display list whose render was not stopped counted at most its allowance. -/
theorem renderItems_steps (cfg : Fill.Config) (m : Aff) (W H : Nat) (pf : Glyph.PageFonts)
    (items : DisplayList) (stroke : Clip.StrokeFn)
    (h : (Glyph.renderItems cfg m W H pf items stroke).exceeded = false) :
    (Glyph.renderItems cfg m W H pf items stroke).rs.steps ≤ cfg.renderAllowance W H := by
  rw [← renderItems_limit cfg m W H pf items stroke]
  simpa [Glyph.TState.exceeded] using h

/-- The allowance a window starts with is at most `windowAllowance`, for a window `renderRegion`
accepts. -/
theorem windowCfg_allowance_le (pp : Region.PreparedPage) (x y w h : Nat)
    (hw : w * h ≤ Region.maxRegionPixels) :
    (pp.windowCfg x y w h).renderAllowance w h ≤ Region.windowAllowance pp.cfg := by
  have hm : pp.cfg.renderStepFactor * (w * h) ≤ pp.cfg.renderStepFactor * Region.maxRegionPixels :=
    Nat.mul_le_mul_left _ hw
  simp only [Region.PreparedPage.windowCfg]
  split <;> simp only [Fill.Config.renderAllowance, Region.windowAllowance] <;> omega

/-- **Work bound of a returned window** (the companion of `Region.renderRegion_pixels`): a window
`renderRegion` returns counted at most `windowAllowance` steps, whatever the page, the zoom and
the kinds of its items. -/
theorem renderRegion_steps {pp : Region.PreparedPage} {x y w h : Nat} {img : Clip.Image}
    (hr : Region.renderRegion pp x y w h = .ok img) :
    (Region.windowState pp x y w h).rs.steps ≤ Region.windowAllowance pp.cfg := by
  have hc : (Region.windowState pp x y w h).exceeded = false := Region.renderRegion_complete hr
  have hp : w * h ≤ Region.maxRegionPixels := by
    have hw := (Region.renderRegion_eq hr).1
    simp only [Region.PreparedPage.windowOk, Bool.and_eq_true, decide_eq_true_eq] at hw
    exact hw.1.1
  exact Nat.le_trans (renderItems_steps _ _ _ _ _ _ _ hc) (windowCfg_allowance_le pp x y w h hp)

/-- **Work bound of a stopped window, path items**: painting the path items `items` as a window
of the page counts at most `windowAllowance` steps plus `U`, `U` bounding one inner unit of every
item (a clip level, one fill, one stroke's outline fill) in the window. The companion of
`Clip.renderItemsCountedAt_steps_le_limit`. -/
theorem windowPaths_steps_le (pp : Region.PreparedPage) (x y w h U : Nat) (items : DisplayList)
    (stroke : Clip.StrokeFn) (hw : w * h ≤ Region.maxRegionPixels)
    (hU : ∀ it ∈ items.toList, Clip.ItemUnit (pp.windowCfg x y w h) w h U it) :
    (Clip.renderItemsCounted (pp.windowCfg x y w h) (Region.regionMatrix pp.view x y) w h items
      stroke).steps ≤ Region.windowAllowance pp.cfg + U :=
  Nat.le_trans (Clip.renderItemsCountedAt_steps_le_limit _ _ _ _ _ U items stroke hU)
    (Nat.add_le_add_right (windowCfg_allowance_le pp x y w h hw) U)

/-- **Work bound of a complete page**: a page render that was not stopped counted at most the
page's allowance, whatever its items. -/
theorem renderPageR_steps (page : Doc.Page) (zoom : Rat) (rot : Doc.Rotation)
    (pf : Glyph.PageFonts) (items : DisplayList) (cfg : Fill.Config) (stroke : Clip.StrokeFn)
    (h : (Glyph.renderPageR page zoom rot pf items cfg stroke).exceeded = false) :
    let r := rotAdd page.rotate rot
    let bx := Box.ofRect page.cropBox
    let sz := Clip.pageSize cfg.maxPageSide zoom r bx
    (Glyph.renderItems cfg (viewMatrix zoom r bx) sz.1 sz.2 pf items stroke).rs.steps ≤
      cfg.renderAllowance sz.1 sz.2 :=
  renderItems_steps _ _ _ _ _ _ _ h

end LeanPdf.Spec.RegionWork
