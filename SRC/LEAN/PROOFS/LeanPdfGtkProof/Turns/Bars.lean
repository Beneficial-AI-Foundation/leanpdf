import LeanPdfGtkProof.Turns.Basic

/-!
# What the controls of the bars send (task 30.19)

`SRC/DOC/gtk-shell-design.md` §9. Tab goes round the controls of the bars (`Chrome.stops`), and Return sends what a tap on
the control would. So the taps of the bars are gone through here: none of them states an answer (`stops_quiet`).
-/

namespace LeanPdf.Shell.Gui.Proof

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui Chrome Look

/-- A tap on the node, or on one below it, states no answer. -/
inductive Calm : LeanGtk.Node Gui.Msg → Prop
  /-- From the node's own tap and its children. -/
  | mk (n : LeanGtk.Node Gui.Msg) (tap : QuietO n.handlers.onTap) (kids : ∀ c ∈ n.children, Calm c) : Calm n

/-- The nodes of an array are `Calm`. -/
def CalmAll (ns : Array (LeanGtk.Node Gui.Msg)) : Prop := ∀ n ∈ ns, Calm n

/-- The block adds only `Calm` nodes. -/
def CalmV {α : Type} (v : LeanGtk.ViewM Gui.Msg α) : Prop := ∀ acc, CalmAll acc → CalmAll (v.run acc).2

/-- No node, no message. -/
theorem calmAll_nil : CalmAll #[] := fun _ h => by simp at h
/-- The nodes of a view alone. -/
theorem CalmV.nodes {v : LeanGtk.ViewM Gui.Msg PUnit} (h : CalmV v) : CalmAll v.nodes := h _ calmAll_nil
/-- A block without a node. -/
theorem calm_pure {α : Type} (a : α) : CalmV (pure a) := fun _ h => h
/-- A block without a node, written out. -/
theorem calm_unit : CalmV (⟨fun acc => (⟨⟩, acc)⟩ : LeanGtk.ViewM Gui.Msg PUnit) := fun _ h => h
/-- Two blocks, one after the other. -/
theorem calm_bind {α β : Type} {v : LeanGtk.ViewM Gui.Msg α} {f : α → LeanGtk.ViewM Gui.Msg β}
    (h : CalmV v) (hf : ∀ a, CalmV (f a)) : CalmV (v >>= f) := fun acc ha => hf _ _ (h acc ha)
/-- A single node. -/
theorem calm_emit {n : LeanGtk.Node Gui.Msg} (h : Calm n) : CalmV (.emit n) := by
  intro acc ha m hm
  exact (Array.mem_push.1 hm).elim (ha m) (fun e => e ▸ h)
/-- A node without a tap and without children. -/
theorem calm_leaf {n : LeanGtk.Node Gui.Msg} (h : n.handlers.onTap = none) (k : n.children = #[]) : Calm n :=
  .mk n (h ▸ .none) (k ▸ calmAll_nil)
/-- A node without a tap. -/
theorem calm_box {n : LeanGtk.Node Gui.Msg} (h : n.handlers.onTap = none) (k : CalmAll n.children) : Calm n :=
  .mk n (h ▸ .none) k
/-- A view as one node. -/
theorem calm_one {v : LeanGtk.ViewM Gui.Msg PUnit} (h : CalmV v) : Calm v.one := by
  unfold LeanGtk.ViewM.one
  dsimp only
  split
  · exact h.nodes _ (Array.getElem_mem _)
  · exact calm_box rfl h.nodes
/-- A change of the nodes that leaves handlers and children. -/
theorem calm_map {v : LeanGtk.ViewM Gui.Msg PUnit} {f : LeanGtk.Node Gui.Msg → LeanGtk.Node Gui.Msg} (h : CalmV v)
    (same : ∀ n, (f n).handlers = n.handlers ∧ (f n).children = n.children) : CalmV (v.mapNodes f) := by
  intro acc ha m hm
  rcases Array.mem_append.1 hm with hm | hm
  · exact ha m hm
  · obtain ⟨n, hn, rfl⟩ := Array.mem_map.1 hm
    obtain ⟨_, tap, kids⟩ := h.nodes n hn
    exact .mk _ ((same n).1 ▸ tap) ((same n).2 ▸ kids)
/-- A loop over a list. -/
theorem calm_for {α β : Type} {xs : List α} {init : β} {f : α → β → LeanGtk.ViewM Gui.Msg (ForInStep β)}
    (h : ∀ a b, CalmV (f a b)) : CalmV (forIn xs init f) := by
  rw [LeanGtk.ViewM.forIn_list]
  induction xs generalizing init with
  | nil => exact calm_pure _
  | cons x xs ih =>
    rw [List.forIn_cons]
    refine calm_bind (h _ _) fun r => ?_
    cases r
    · exact calm_pure _
    · exact ih

/-- `place` sends only `quiet` messages. -/
theorem calm_place {b a v} (h : CalmV v) : CalmV (place b a v) := calm_map h fun _ => ⟨rfl, rfl⟩
/-- `area` sends only `quiet` messages. -/
theorem calm_area {b v} (h : CalmV v) : CalmV (area b v) := by
  refine calm_map (calm_emit (calm_box rfl ?_)) fun _ => ⟨rfl, rfl⟩
  intro c hc
  rw [Array.mem_singleton.1 hc]
  exact calm_one (calm_emit (calm_box rfl h.nodes))
/-- `v.id` sends only `quiet` messages. -/
theorem calm_id {α : Type} [LeanGtk.Storable α] {v : LeanGtk.ViewM Gui.Msg PUnit} {k : α} (h : CalmV v) :
    CalmV (v.id k) := by
  obtain ⟨_, tap, kids⟩ := calm_one h
  exact calm_emit (.mk _ tap kids)
/-- `picture` sends only `quiet` messages. -/
theorem calm_picture (b a d) : CalmV (picture b a d) := calm_place (calm_emit (calm_leaf rfl rfl))
/-- `still` sends only `quiet` messages. -/
theorem calm_still (s b a t l) : CalmV (still s b a t l) := calm_place (calm_emit (calm_leaf rfl rfl))
/-- `label` sends only `quiet` messages. -/
theorem calm_label (s b a t c l k) : CalmV (label s b a t c l k) := by
  unfold label
  peel_let
  peel_let
  split
  · with_reducible exact calm_unit
  · with_reducible exact calm_still ..
/-- `control` sends only `quiet` messages. -/
theorem calm_control {s b a k n tap g d t r c} (h : QuietO tap) : CalmV (control s b a k n tap g d t r c) := by
  refine calm_bind (calm_place (calm_emit (.mk _ h calmAll_nil))) fun _ => ?_
  split
  · exact calm_bind (calm_place (calm_id
      (calm_map (calm_emit (calm_box rfl (CalmV.nodes (calm_emit (.mk _ h calmAll_nil))))) fun _ => ⟨rfl, rfl⟩)))
      fun _ => calm_place (calm_emit (calm_leaf rfl rfl))
  · exact calm_unit
/-- `field` sends only `quiet` messages. -/
theorem calm_field (s b a w n v c) : CalmV (field s b a w n v c) := by
  refine calm_place (calm_id (calm_emit (calm_box rfl ?_)))
  refine CalmV.nodes ?_
  refine calm_id (calm_map (calm_map (calm_emit ?_) fun _ => ⟨rfl, rfl⟩) fun _ => ⟨rfl, rfl⟩)
  exact calm_leaf rfl rfl

/-- Goes through a block of views. -/
syntax "calm" ("[" term,* "]")? : tactic
macro_rules
  | `(tactic| calm) => `(tactic| calm [])
  | `(tactic| calm [$ts,*]) => `(tactic|
    repeat' first
      | with_reducible exact calm_pure _
      | with_reducible exact calm_label ..
      | with_reducible exact calm_picture ..
      | with_reducible exact calm_still ..
      | with_reducible exact calm_field ..
      $[| with_reducible apply $ts]*
      | with_reducible refine calm_control ?_
      | with_reducible assumption
      | with_reducible exact QuietO.none
      | with_reducible exact QuietO.some rfl
      | with_reducible refine calm_for fun _ _ => ?_
      | with_reducible refine calm_bind ?_ fun _ => ?_
      | dsimp (zeta := false) only
      | peel_let
      | split
      | dsimp only)

/-- `iconButton` sends only `quiet` messages. -/
theorem calm_icon {s b a k i t tap o} (h : QuietO tap) : CalmV (iconButton s b a k i t tap o) := by
  unfold iconButton LeanGtk.Group iconAt; calm
/-- `textButton` sends only `quiet` messages. -/
theorem calm_text {s b a k t tap g} (h : QuietO tap) : CalmV (textButton s b a k t tap (birth s) g) := by
  unfold textButton LeanGtk.Group; calm
/-- `menubarView` sends only `quiet` messages. -/
theorem calm_menubar (s b) : CalmV (menubarView s b) := by unfold menubarView LeanGtk.Group; calm
/-- What a button of the tool bar sends is `quiet`. -/
theorem buttonTap_quiet (s t) : QuietO (buttonTap s t) := by unfold buttonTap; calm
/-- `choiceBox` sends only `quiet` messages. -/
theorem calm_choice (s b r k n p i) : CalmV (choiceBox s b r k n p i) := by
  unfold choiceBox LeanGtk.Group iconAt; calm
/-- `toolbarView` sends only `quiet` messages. -/
theorem calm_toolbar (s b) : CalmV (toolbarView s b) := by
  unfold toolbarView LeanGtk.Group; calm [calm_icon, buttonTap_quiet, calm_choice]
/-- `gotoView` sends only `quiet` messages. -/
theorem calm_goto (s b r) : CalmV (gotoView s b r) := by unfold gotoView LeanGtk.Group; calm [calm_text]
/-- `findView` sends only `quiet` messages. -/
theorem calm_find (s b r) : CalmV (findView s b r) := by unfold findView LeanGtk.Group; calm [calm_text]

/-- The bars send only `quiet` messages. -/
theorem calm_bars {s bands key v} (h : barsView s bands key = some v) : CalmV v := by
  unfold barsView at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.pure_def, Option.some.injEq] at h
  obtain ⟨_, _, _, _, rfl⟩ := h
  refine calm_id (calm_area ?_)
  unfold backdrop
  calm [calm_menubar, calm_toolbar, calm_goto, calm_find]

/-- The stop, if it is a control, states no answer. -/
def CalmStop : Stop → Prop
  | .field _ => True
  | .control _ tap => quiet tap = true

/-- The stops of the Tab key that are found in a node send only `quiet` messages. -/
theorem calm_stopsIn (n : LeanGtk.Node Gui.Msg) (found : List Stop) (h : Calm n) (hf : ∀ x ∈ found, CalmStop x) :
    ∀ x ∈ stopsIn n found, CalmStop x := by
  induction h generalizing found with
  | mk n tap kids ih =>
    unfold stopsIn
    dsimp only
    rw [← Array.foldl_toList]
    have go (l : List { x // x ∈ n.children }) (found : List Stop) (hf : ∀ x ∈ found, CalmStop x) :
        ∀ x ∈ l.foldl (fun found c => stopsIn c.val found) found, CalmStop x := by
      induction l generalizing found with
      | nil => exact hf
      | cons c l il => exact il _ (ih c.val c.property found hf)
    apply go
    split
    · intro x hx
      exact (List.mem_cons.1 hx).elim (fun e => e ▸ trivial) (hf x)
    · split
      · cases ht : n.handlers.onTap with
        | none => exact hf
        | some t =>
          intro x hx
          exact (List.mem_cons.1 hx).elim (fun e => e ▸ tap t ht) (hf x)
      · exact hf

/-- **What Tab can reach states no answer.** -/
theorem stops_quiet (s) : ∀ x ∈ stops s, CalmStop x := by
  intro x hx
  unfold stops at hx
  rw [List.mem_reverse] at hx
  cases hv : barsView s (above s) Look.topKey with
  | none => simp [hv] at hx
  | some v =>
    simp only [hv, Option.map_some, Option.getD_some, ← Array.foldl_toList] at hx
    have calm : ∀ n ∈ v.nodes.toList, Calm n := fun n hn => (calm_bars hv).nodes n (Array.mem_def.2 hn)
    revert x
    have go (l : List (LeanGtk.Node Gui.Msg)) (calm : ∀ n ∈ l, Calm n) (found : List Stop)
        (hf : ∀ x ∈ found, CalmStop x) : ∀ x ∈ l.foldl (fun found n => stopsIn n found) found, CalmStop x := by
      induction l generalizing found with
      | nil => exact hf
      | cons c l il =>
        exact il (fun n hn => calm n (List.mem_cons_of_mem _ hn)) _ (calm_stopsIn c found (calm c List.mem_cons_self) hf)
    exact go _ calm [] (fun _ h => (List.not_mem_nil h).elim)

end LeanPdf.Shell.Gui.Proof
