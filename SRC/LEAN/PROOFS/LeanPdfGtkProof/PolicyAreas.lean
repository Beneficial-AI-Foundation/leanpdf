import LeanPdfGtkProof.PolicyBasic

/-!
# No area but the files names a file (task 30.20)

`SRC/DOC/gtk-shell-design.md` §9; the predicates are in `PolicyBasic.lean`. Every step of every other area is gone through, in
the order of `Turns/Bars.lean`, `Canvas.lean`, `WorkSide.lean`, `Overlay.lean`, `Edit.lean` and `Chrome.lean`. The bars come
first, because Return on a control sends what a tap on it would.
-/

namespace LeanPdf.Shell.Gui.Proof.Policy

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui

section Bars
open LeanPdf.Shell.Gui Chrome Look

/-- A tap on the node, or on one below it, names no file. -/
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
  calm_let
  calm_let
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
syntax "calm_view" ("[" term,* "]")? : tactic
macro_rules
  | `(tactic| calm_view) => `(tactic| calm_view [])
  | `(tactic| calm_view [$ts,*]) => `(tactic|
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
      | calm_let
      | split
      | dsimp only)

/-- `iconButton` sends only `quiet` messages. -/
theorem calm_icon {s b a k i t tap o} (h : QuietO tap) : CalmV (iconButton s b a k i t tap o) := by
  unfold iconButton LeanGtk.Group iconAt; calm_view
/-- `textButton` sends only `quiet` messages. -/
theorem calm_text {s b a k t tap g} (h : QuietO tap) : CalmV (textButton s b a k t tap (birth s) g) := by
  unfold textButton LeanGtk.Group; calm_view
/-- `menubarView` sends only `quiet` messages. -/
theorem calm_menubar (s b) : CalmV (menubarView s b) := by unfold menubarView LeanGtk.Group; calm_view
/-- What a button of the tool bar sends is `quiet`. -/
theorem buttonTap_quiet (s t) : QuietO (buttonTap s t) := by unfold buttonTap; calm_view
/-- `choiceBox` sends only `quiet` messages. -/
theorem calm_choice (s b r k n p i) : CalmV (choiceBox s b r k n p i) := by
  unfold choiceBox LeanGtk.Group iconAt; calm_view
/-- `toolbarView` sends only `quiet` messages. -/
theorem calm_toolbar (s b) : CalmV (toolbarView s b) := by
  unfold toolbarView LeanGtk.Group; calm_view [calm_icon, buttonTap_quiet, calm_choice]
/-- `gotoView` sends only `quiet` messages. -/
theorem calm_goto (s b r) : CalmV (gotoView s b r) := by unfold gotoView LeanGtk.Group; calm_view [calm_text]
/-- `findView` sends only `quiet` messages. -/
theorem calm_find (s b r) : CalmV (findView s b r) := by unfold findView LeanGtk.Group; calm_view [calm_text]

/-- The bars send only `quiet` messages. -/
theorem calm_bars {s bands key v} (h : barsView s bands key = some v) : CalmV v := by
  unfold barsView at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff, Option.pure_def, Option.some.injEq] at h
  obtain ⟨_, _, _, _, rfl⟩ := h
  refine calm_id (calm_area ?_)
  unfold backdrop
  calm_view [calm_menubar, calm_toolbar, calm_goto, calm_find]

/-- The stop, if it is a control, names no file. -/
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

/-- **What Tab can reach names no file.** -/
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
end Bars

section Canvas
open Canvas

/-- What `pageWants` sends is `quiet`. -/
theorem pageWants_ok (s c b) : Sends (pageWants s c b) := by unfold pageWants; calm_ok
/-- What `tileWants` sends is `quiet`. -/
theorem tileWants_ok (s c) : Sends (tileWants s c) := by unfold tileWants; calm_ok
/-- `Canvas.settle`: what follows names no file. -/
theorem c_settle (s c) : Ok (Canvas.settle s c) := by unfold Canvas.settle; calm_ok [pageWants_ok, tileWants_ok]
/-- `Canvas.paced`: what follows names no file. -/
theorem c_paced {r} (h : Ok r) : Ok (Canvas.paced r) := by unfold Canvas.paced; calm_ok
/-- `scroll`: what follows names no file. -/
theorem c_scroll (s c x y) : Ok (scroll s c x y) := by unfold scroll; calm_ok [c_paced, c_settle]
/-- `scrollTo`: what follows names no file. -/
theorem c_scrollTo (s c x y) : Ok (scrollTo s c x y) := by unfold scrollTo; calm_ok [c_scroll]
/-- `scrollAlong`: what follows names no file. -/
theorem c_along (s c a d) : Ok (scrollAlong s c a d) := by unfold scrollAlong; calm_ok [c_scroll]
/-- `goTo`: what follows names no file. -/
theorem c_goTo (s c p b) : Ok (goTo s c p b) := by unfold goTo; calm_ok [c_settle]
/-- `turnTo`: what follows names no file. -/
theorem c_turnTo (s c p b) : Ok (turnTo s c p b) := by unfold turnTo; calm_ok [c_goTo]
/-- `jump`: what follows names no file. -/
theorem c_jump (s c j) : Ok (jump s c j) := by unfold jump; calm_ok [c_settle]
/-- `revisit`: what follows names no file. -/
theorem c_revisit (s c t n) : Ok (revisit s c t n) := by unfold revisit; calm_ok [c_settle]
/-- `go`: what follows names no file. -/
theorem c_go (s c g) : Ok (go s c g) := by unfold go; calm_ok [c_turnTo, c_goTo, c_jump, c_revisit]
/-- `wheel`: what follows names no file. -/
theorem c_wheel (s c d) : Ok (wheel s c d) := by unfold wheel; calm_ok [c_goTo, c_scrollTo]
/-- `anchored`: what follows names no file. -/
theorem c_anchored (s c d x y) : Ok (anchored s c d x y) := by unfold anchored; calm_ok [c_settle]
/-- `setZoom`: what follows names no file. -/
theorem c_setZoom (s c z p) : Ok (setZoom s c z p) := by unfold setZoom; calm_ok [c_anchored]
/-- `setView`: what follows names no file. -/
theorem c_setView (s c m p) : Ok (setView s c m p) := by unfold setView; calm_ok [c_goTo]
/-- `rotate`: what follows names no file. -/
theorem c_rotate (s c b) : Ok (rotate s c b) := by unfold rotate; calm_ok [c_anchored]
/-- `keep`: what follows names no file. -/
theorem c_keep (s c v t) : Ok (keep s c v t) := by unfold keep; calm_ok [c_goTo, c_settle]
/-- `resize`: what follows names no file. -/
theorem c_resize (s c v) : Ok (resize s c v) := c_keep ..
/-- `rescale`: what follows names no file. -/
theorem c_rescale (s c v) : Ok (rescale s c v) := c_keep ..
/-- `point`: what follows names no file. -/
theorem c_point (s c p) : Ok (point s c p) := by unfold point; calm_ok [c_scrollTo, c_along]
/-- `pinch`: what follows names no file. -/
theorem c_pinch (s c e) : Ok (pinch s c e) := by unfold pinch; calm_ok [c_setZoom]
/-- `turned`: what follows names no file. -/
theorem c_turned (c p) : Ok (turned c p) := by
  unfold turned; calm_ok <;> (rename_i m h; rw [List.eq_of_mem_replicate h]; rfl)
/-- `Part.unaimed`: what follows names no file. -/
theorem c_unaimed (c : Part) (s) : Ok (c.unaimed s) := c_turned ..
/-- `aim`: what follows names no file. -/
theorem c_aim (c b t) : Ok (aim c b t) := by unfold aim; calm_ok
/-- `Canvas.update`: what follows names no file. -/
theorem c_update (m s) : Ok (Canvas.update m s) := by
  unfold Canvas.update
  calm_ok [c_go, c_wheel, c_scroll, c_settle, c_point, c_paced, c_setZoom, c_rotate, c_setView, c_resize, c_rescale,
    c_pinch, c_turned, c_unaimed, c_aim]
/-- `Canvas.notice`: what follows names no file. -/
theorem c_notice (n s) : Ok (Canvas.notice n s) := by unfold Canvas.notice; calm_ok [c_settle, c_paced]
/-- `noted`: what follows names no file. -/
theorem c_noted (c p b) : Ok (noted c p b) := by unfold noted; calm_ok
/-- `Canvas.answer`: what follows names no file. -/
theorem c_answer (w a s) : Ok (Canvas.answer w a s) := by unfold Canvas.answer; calm_ok [c_noted]
/-- If `Canvas.key` takes a step, what follows names no file. -/
theorem c_key (k a s) : OkO (Canvas.key k a s) := by unfold Canvas.key; calm_ok [c_go, c_along]
end Canvas

section Work
open Work
/-- The commands of `await` name no file. -/
theorem await_ok (s n) : Cmds (await s n) := by unfold await; calm_ok
/-- `watch`: what follows names no file. -/
theorem w_watch (s) {r} (h : Ok r) : Ok (watch s r) := by unfold watch; calm_ok
/-- `Work.ask`: what follows names no file. -/
theorem w_ask (s w p) : Ok (Work.ask s w p) := by unfold Work.ask; calm_ok [w_watch, await_ok]
/-- `dropAll`: what follows names no file. -/
theorem w_dropAll (w g) : Ok (dropAll w g) := by unfold dropAll; calm_ok
/-- `deliver`: what follows names no file. -/
theorem w_deliver (s r) : Ok (deliver s r) := by unfold deliver; calm_ok [w_watch]
/-- `Work.update`: what follows names no file. -/
theorem w_update (m s) : Ok (Work.update m s) := by
  unfold Work.update; calm_ok [w_ask, w_dropAll, w_deliver, w_watch]
/-- `Work.notice`: what follows names no file. -/
theorem w_notice (n s) : Ok (Work.notice n s) := by unfold Work.notice; calm_ok [w_dropAll]
end Work

/-! ### Side bar -/

section Side
open Side
/-- `Side.settle`: what follows names no file. -/
theorem s_settle (s) {r} (h : Ok r) : Ok (Side.settle s r) := by unfold Side.settle; calm_ok
/-- `Side.follow`: what follows names no file. -/
theorem s_follow (s p e) : Ok (Side.follow s p e) := by unfold Side.follow; calm_ok
/-- `toggleLayer`: what follows names no file. -/
theorem s_layer (s r) : Ok (toggleLayer s r) := by unfold toggleLayer; calm_ok
/-- `Side.update`: what follows names no file. -/
theorem s_update (m s) : Ok (Side.update m s) := by
  unfold Side.update; calm_ok [s_settle, s_follow, s_layer]
/-- `lay`: what follows names no file. -/
theorem s_lay (s p) : Ok (lay s p) := by unfold lay; calm_ok
/-- `openWith`: what follows names no file. -/
theorem s_openWith (s p m c) : Ok (openWith s p m c) := by unfold openWith; calm_ok [s_lay]
/-- `outlined`: what follows names no file. -/
theorem s_outlined (s a) : Ok (outlined s a) := by unfold outlined; calm_ok [s_lay]
/-- `openOutlined`: what follows names no file. -/
theorem s_openOutlined (s p a) : Ok (openOutlined s p a) := by unfold openOutlined; calm_ok [s_lay]
/-- `Side.notice`: what follows names no file. -/
theorem s_notice (n s) : Ok (Side.notice n s) := by unfold Side.notice; calm_ok [s_settle, s_openWith, s_openOutlined]
/-- `Side.answer`: what follows names no file. -/
theorem s_answer (w a s) : Ok (Side.answer w a s) := by unfold Side.answer; calm_ok [s_outlined]
/-- If `Side.key` takes a step, what follows names no file. -/
theorem s_key (k a s) : OkO (Side.key k a s) := by unfold Side.key; calm_ok [s_update]
end Side

section Overlay
open Overlay
/-- `look`: what follows names no file. -/
theorem o_look (s o) : Ok (look s o) := by unfold look; calm_ok
/-- `leave`: what follows names no file. -/
theorem o_leave (s o) : Ok (leave s o) := by unfold leave; calm_ok
/-- `rested`: what follows names no file. -/
theorem o_rested (s o) : Ok (rested s o) := by unfold rested; calm_ok
/-- `Overlay.settle`: what follows names no file. -/
theorem o_settle (s) {r} (h : Ok r) : Ok (Overlay.settle s r) := by unfold Overlay.settle; calm_ok
/-- `Overlay.andThen`: what follows names no file. -/
theorem o_andThen {r f} (h : Ok r) (hf : ∀ p, Ok (f p)) : Ok (Overlay.andThen r f) := by
  unfold Overlay.andThen; calm_ok [hf]
/-- `Part.linkFocus` only moves the focus. -/
theorem o_linkFocus (o : Part) : Cmds o.linkFocus := by
  intro c hc
  unfold Part.linkFocus at hc
  obtain ⟨_, -, rfl⟩ := Option.map_eq_some_iff.1 (Option.mem_toList.1 hc)
  exact trivial
/-- `Overlay.ask`: what follows names no file. -/
theorem o_ask (o a) : Ok (Overlay.ask o a) := by unfold Overlay.ask; calm_ok [o_linkFocus]
/-- `Overlay.clicked`: what follows names no file. -/
theorem o_clicked (s o) : Ok (Overlay.clicked s o) := by unfold Overlay.clicked; calm_ok [o_ask]
/-- `copyAddress`: what follows names no file. -/
theorem o_copyAddress (o u a) : Ok (copyAddress o u a) := by unfold copyAddress; calm_ok
/-- The no to a link names no file. -/
theorem o_no (o) : Ok (Overlay.answered o false) := by
  unfold Overlay.answered
  split
  · exact ok_same _
  · exact ok_say _ _
/-- An answer to the question about a link names no file. -/
theorem o_answered (o yes) : Ok (Overlay.answered o yes) := by
  unfold Overlay.answered; calm_ok
/-- `Overlay.questionKey`: what follows names no file. -/
theorem o_questionKey (o u k a) : Ok (Overlay.questionKey o u k a) := by
  unfold Overlay.questionKey; calm_ok [o_no, o_copyAddress, o_linkFocus]
/-- `resolve`: what follows names no file. -/
theorem o_resolve (s o) : Ok (resolve s o) := by unfold resolve; calm_ok
/-- `Overlay.follow`: what follows names no file. -/
theorem o_follow (s o) : Ok (Overlay.follow s o) := by unfold Overlay.follow; calm_ok [o_resolve]
/-- `Overlay.press`: what follows names no file. -/
theorem o_press (s o p) : Ok (Overlay.press s o p) := by unfold Overlay.press; calm_ok [o_resolve]
/-- `Overlay.move`: what follows names no file. -/
theorem o_move (s o p) : Ok (Overlay.move s o p) := by unfold Overlay.move; calm_ok [o_follow]
/-- `release`: what follows names no file. -/
theorem o_release (s o p) : Ok (release s o p) := by unfold release; calm_ok [o_resolve]
/-- `selectPage`: what follows names no file. -/
theorem o_selectPage (s o p) : Ok (selectPage s o p) := by unfold selectPage; calm_ok
/-- `selectAll`: what follows names no file. -/
theorem o_selectAll (s o) : Ok (selectAll s o) := by unfold selectAll; calm_ok [o_selectPage]
/-- `copy`: what follows names no file. -/
theorem o_copy (s o a) : Ok (copy s o a) := by unfold copy; calm_ok
/-- `ended`: what follows names no file. -/
theorem o_ended (o n) : Ok (ended o n) := ok_say ..
/-- `stopped`: what follows names no file. -/
theorem o_stopped (o) : Ok (stopped o) := by unfold stopped; calm_ok [o_ended]
/-- `advance`: what follows names no file. -/
theorem o_advance (s n o) : Ok (advance s n o) := by
  induction n generalizing o with
  | zero => unfold advance; calm_ok
  | succ n ih => unfold advance; calm_ok [ih, o_ended, o_stopped]
/-- `seekNext`: what follows names no file. -/
theorem o_seekNext (s o f) : Ok (seekNext s o f) := by unfold seekNext seek; calm_ok [o_advance]
/-- `Overlay.find`: what follows names no file. -/
theorem o_find (s o f) : Ok (Overlay.find s o f) := by unfold Overlay.find seek; calm_ok [o_advance, o_seekNext, o_stopped, o_ended]
/-- `overdue`: what follows names no file. -/
theorem o_overdue (o n) : Ok (overdue o n) := by unfold overdue; calm_ok [o_stopped]
/-- `resume`: what follows names no file. -/
theorem o_resume (s o) : Ok (resume s o) := by
  unfold resume; calm_ok [o_andThen, o_selectPage, o_resolve, o_clicked, o_advance]
/-- `Overlay.notice`: what follows names no file. -/
theorem o_notice (n s) : Ok (Overlay.notice n s) := by unfold Overlay.notice; calm_ok [o_settle, o_resume]
/-- `Overlay.answer`: what follows names no file. -/
theorem o_answer (w a s) : Ok (Overlay.answer w a s) := by unfold Overlay.answer; calm_ok
/-- `finished`: what follows names no file. -/
theorem o_finished (o u a) : Ok (finished o u a) := by unfold finished; calm_ok [o_copyAddress]
/-- If `Overlay.key` takes a step, what follows names no file. -/
theorem o_key (k a s) : OkO (Overlay.key k a s) := by
  unfold Overlay.key; calm_ok [o_questionKey, o_finished, o_settle, o_seekNext]
/-- If `released` takes a step, what follows names no file. -/
theorem o_released (s o p) : OkO (released s o p) := by
  unfold released; calm_ok [o_settle, o_andThen, o_release, o_clicked]
/-- If `Overlay.pointer` takes a step, what follows names no file. -/
theorem o_pointer (p a s) : OkO (Overlay.pointer p a s) := by
  unfold Overlay.pointer
  calm_ok [o_finished, o_settle, o_press, o_move, o_linkFocus, o_released]
/-- Every message to the overlay: the yes to a link names an address, no file. -/
theorem o_update (m s) : Ok (Overlay.update m s) := by
  unfold Overlay.update
  cases m with
  | linkAnswer =>
    dsimp (zeta := false) only
    calm_ok [o_settle, o_answered]
  | _ =>
    calm_ok [o_settle, o_selectAll, o_copy, o_find, o_advance, o_look, o_rested, o_leave, o_overdue, o_follow, o_ask]
end Overlay

section Edit
open Edit
/-- `Edit.andThen`: what follows names no file. -/
theorem e_andThen {r f} (h : Ok r) (hf : ∀ p, Ok (f p)) : Ok (Edit.andThen r f) := by
  unfold Edit.andThen; exact ⟨h.cmds.append (hf _).cmds, h.send.append (hf _).send⟩
/-- `Edit.telling`: what follows names no file. -/
theorem e_telling {r t} (h : Ok r) : Ok (Edit.telling r t) := by unfold Edit.telling; calm_ok
/-- `put`: what follows names no file. -/
theorem e_put (e m b) : Ok (put e m b) := by unfold put; calm_ok
/-- `dropMark`: what follows names no file. -/
theorem e_dropMark (e i) : Ok (dropMark e i) := by unfold dropMark; calm_ok [e_telling, e_put]
/-- `noteNewline`: what follows names no file. -/
theorem e_newline (s e) : Ok (noteNewline s e) := by unfold noteNewline; calm_ok
/-- `noteEffect`: what follows names no file. -/
theorem e_effect (s e f) : Ok (noteEffect s e f) := by unfold noteEffect; calm_ok [e_put, e_dropMark, e_newline, e_telling]
/-- All effects of the note editor in turn: what follows names no file. -/
theorem e_effects (s) (fx : List Note.Effect) {r} (h : Ok r) :
    Ok (fx.foldl (fun r x => Edit.andThen r (noteEffect s · x)) r) := by
  induction fx generalizing r with
  | nil => exact h
  | cons x fx ih => exact ih (e_andThen h fun _ => e_effect ..)
/-- Giving up the selection sends a `quiet` message. -/
theorem e_unselect : Sends unselect := .cons rfl .nil
/-- `noteStep`: what follows names no file. -/
theorem e_note (s e v) : Ok (noteStep s e v) := by
  unfold noteStep; calm_ok [e_telling, e_effects]
/-- `openNote`: what follows names no file. -/
theorem e_openNote (s e i) : Ok (openNote s e i) := e_note ..
/-- `commitBox`: what follows names no file. -/
theorem e_commitBox (s e) : Ok (commitBox s e) := by unfold commitBox; calm_ok [e_put, e_telling]
/-- `highlight`: what follows names no file. -/
theorem e_highlight (s e c) : Ok (highlight s e c) := by unfold highlight; calm_ok [e_unselect, e_put, e_telling]
/-- `addNote`: what follows names no file. -/
theorem e_addNote (s e p) : Ok (addNote s e p) := by unfold addNote; calm_ok [e_unselect, e_put, e_telling, e_openNote, e_andThen, e_note]
/-- `deleteMark`: what follows names no file. -/
theorem e_deleteMark (s e) : Ok (deleteMark s e) := by unfold deleteMark; calm_ok [e_dropMark, e_note, e_andThen]
/-- `undoRedo`: what follows names no file. -/
theorem e_undo (s e b) : Ok (undoRedo s e b) := by unfold undoRedo; calm_ok [e_andThen, e_commitBox, e_note, e_put, e_telling]
/-- `settled`: what follows names no file. -/
theorem e_settled (s e) : Ok (settled s e) := by unfold settled; calm_ok [e_note, e_andThen, e_commitBox]
/-- `Edit.turn`: what follows names no file. -/
theorem e_turn (s e f t) : Ok (Edit.turn s e f t) := by unfold Edit.turn; calm_ok [e_andThen, e_telling, e_settled]
/-- `tool`: what follows names no file. -/
theorem e_tool (s e t) : Ok (tool s e t) := by unfold tool; calm_ok [e_telling, e_settled, e_turn, e_andThen, e_highlight, e_addNote]
/-- `showAll`: what follows names no file. -/
theorem e_showAll (e) : Ok (showAll e) := by unfold showAll; calm_ok [e_put, e_telling]
/-- `highlightPop`: what follows names no file. -/
theorem e_hlPop (e x y b) : Ok (highlightPop e x y b) := by unfold highlightPop; calm_ok [e_telling, e_put, e_showAll]
/-- `restyle`: what follows names no file. -/
theorem e_restyle (e f b) : Ok (restyle e f b) := by unfold restyle; calm_ok [e_put]
/-- `slideTo`: what follows names no file. -/
theorem e_slide (e r x) : Ok (slideTo e r x) := by unfold slideTo; calm_ok [e_telling, e_restyle]
/-- `editorPop.popped`: what follows names no file. -/
theorem e_popped (e x y b) : Ok (editorPop.popped e x y b) := by
  unfold editorPop.popped; calm_ok [e_telling, e_restyle, e_slide]
/-- `editorPop`: what follows names no file. -/
theorem e_edPop (e x y b) : Ok (editorPop e x y b) := by unfold editorPop; calm_ok [e_popped]
/-- What `drawnAnew` sends is `quiet`. -/
theorem e_drawnAnew (s) : Sends (drawnAnew s) := by unfold drawnAnew; calm_ok
/-- `seekPreview`: what follows names no file. -/
theorem e_seek (s e) : Ok (seekPreview s e) := by unfold seekPreview; calm_ok [e_drawnAnew]
/-- `takePreview`: what follows names no file. -/
theorem e_take (s e g a) : Ok (takePreview s e g a) := by unfold takePreview; calm_ok [e_drawnAnew]
/-- If `Edit.press` takes a step, what follows names no file. -/
theorem e_press (s e p) : OkO (Edit.press s e p) := by unfold Edit.press; calm_ok [e_unselect, e_commitBox, e_andThen, e_openNote, e_note]
/-- `Edit.move`: what follows names no file. -/
theorem e_move (s e p) : Ok (Edit.move s e p) := by unfold Edit.move; calm_ok
/-- `endStroke`: what follows names no file. -/
theorem e_endStroke (s e p q) : Ok (endStroke s e p q) := by unfold endStroke; calm_ok [e_telling, e_put]
/-- `endMove`: what follows names no file. -/
theorem e_endMove (s e i p q f c) : Ok (endMove s e i p q f c) := by
  unfold endMove; calm_ok [e_put, e_openNote, e_telling, e_note]
/-- `newBox`: what follows names no file. -/
theorem e_newBox (s e p) : Ok (newBox s e p) := by unfold newBox; calm_ok [e_unselect]
/-- If `Edit.clicked` takes a step, what follows names no file. -/
theorem e_clicked (s e p) : OkO (Edit.clicked s e p) := by unfold Edit.clicked; calm_ok [e_unselect, e_openNote, e_newBox]
/-- `pick`: what follows names no file. -/
theorem e_pick (s e p) : Ok (pick s e p) := by unfold pick; calm_ok
/-- If `pointed` takes a step, what follows names no file. -/
theorem e_pointed (p s) : OkO (pointed p s) := by unfold pointed; calm_ok [e_press, e_pick, e_move, e_endStroke, e_endMove, e_clicked]
/-- `clickAway`: what follows names no file. -/
theorem e_clickAway (s e) : Ok (clickAway s e) := by unfold clickAway; calm_ok [e_note]
/-- `Edit.settle`: what follows names no file. -/
theorem e_settle (s) {r} (h : Ok r) : Ok (Edit.settle s r) := by unfold Edit.settle; calm_ok
/-- `storeOpen`: what follows names no file. -/
theorem e_store (s e) : Ok (storeOpen s e) := by unfold storeOpen; calm_ok [e_andThen, e_endStroke, e_commitBox, e_note]
/-- `act`: what follows names no file. -/
theorem e_act (m s) : Ok (act m s) := by
  unfold act
  calm_ok [e_tool, e_highlight, e_turn, e_showAll, e_andThen, e_settled, e_addNote, e_note, e_deleteMark, e_undo,
    e_hlPop, e_edPop, e_commitBox, e_store, e_put, e_clickAway]
/-- `Edit.update`: what follows names no file. -/
theorem e_update (m s) : Ok (Edit.update m s) := e_settle s (e_act m s)
/-- `Edit.notice`: what follows names no file. -/
theorem e_notice (n s) : Ok (Edit.notice n s) := by unfold Edit.notice; calm_ok [e_seek]
/-- `Edit.answer`: what follows names no file. -/
theorem e_answer (w a s) : Ok (Edit.answer w a s) := by unfold Edit.answer; calm_ok [e_take]
/-- If `noteKeyDown` takes a step, what follows names no file. -/
theorem e_noteKey (s e k) : OkO (noteKeyDown s e k) := by unfold noteKeyDown; calm_ok [e_note]
/-- If `keyDown` takes a step, what follows names no file. -/
theorem e_keyDown (k s) : OkO (keyDown k s) := by
  unfold keyDown; calm_ok [e_noteKey, e_note, e_deleteMark, e_commitBox, e_update]
/-- If `Edit.key` takes a step, what follows names no file. -/
theorem e_key (k a s) : OkO (Edit.key k a s) := okO_map (e_keyDown k s) fun _ => e_settle s
/-- If `Edit.pointer` takes a step, what follows names no file. -/
theorem e_pointer (p a s) : OkO (Edit.pointer p a s) := okO_map (e_pointed p s) fun _ => e_settle s
end Edit

section Chrome
open Chrome

section

/-- `Chrome.edited`: what follows names no file. -/
theorem h_edited (s c t) : Ok (edited s c t) := by unfold edited; calm_ok
/-- `Chrome.goto`: what follows names no file. -/
theorem h_goto (s p t) : Ok (Chrome.goto s p t) := by unfold Chrome.goto; calm_ok

/-- Every row of a menu names no file. -/
theorem rowOf_quiet (s c) : Sends (rowOf s c).send := by unfold rowOf; calm_ok
/-- The rows with colours send `quiet` messages. -/
theorem colours_quiet (s t) : ∀ r ∈ colourRows s t, Sends r.send := by
  intro r hr
  obtain ⟨c, -, rfl⟩ := List.mem_map.1 hr
  calm_ok
/-- The rows of a menu of the bar send `quiet` messages. -/
theorem rowsOf_quiet (s t e) : ∀ r ∈ rowsOf s t e, Sends r.send := by
  intro r hr
  unfold rowsOf at hr
  split at hr
  · exact List.mem_singleton.1 hr ▸ rowOf_quiet _ _
  · exact List.mem_singleton.1 hr ▸ rowOf_quiet _ _
  · exact List.mem_singleton.1 hr ▸ .nil
  · exact colours_quiet _ _ r hr
/-- The rows of a menu send `quiet` messages. -/
theorem rows_quiet (s p) : ∀ r ∈ rows s p, Sends r.send := by
  intro r hr
  unfold rows at hr
  split at hr
  · split at hr
    · exact (List.not_mem_nil hr).elim
    · rcases List.mem_append.1 hr with hr | hr
      · obtain ⟨e, -, hr⟩ := List.mem_flatMap.1 hr
        exact rowsOf_quiet _ _ _ r hr
      · split at hr
        · simp only [List.mem_cons, List.not_mem_nil, or_false] at hr
          exact hr.elim (fun e => e ▸ .nil) (fun e => e ▸ .cons rfl .nil)
        · exact (List.not_mem_nil hr).elim
  · dsimp only at hr
    rcases List.mem_append.1 hr with hr | hr
    · rcases List.mem_append.1 hr with hr | hr
      · obtain ⟨b, -, rfl⟩ := List.mem_map.1 hr
        calm_ok [rowOf_quiet]
      · split at hr
        · exact (List.not_mem_nil hr).elim
        · exact List.mem_singleton.1 hr ▸ .nil
    · obtain ⟨b, -, rfl⟩ := List.mem_map.1 hr
      cases b
      · exact .nil
      · exact rowOf_quiet _ _
  · obtain ⟨z, -, rfl⟩ := List.mem_map.1 hr
    calm_ok
  · obtain ⟨z, -, rfl⟩ := List.mem_map.1 hr
    calm_ok
  · obtain ⟨e, -, hr⟩ := List.mem_flatMap.1 hr
    split at hr
    · rw [List.mem_singleton.1 hr]
      calm_ok [rowOf_quiet]
    · exact rowsOf_quiet _ _ _ r hr
  · rw [List.mem_singleton.1 hr]
    calm_ok

/-- `Chrome.choose`: what follows names no file. -/
theorem h_choose (s r) : Ok (Chrome.choose s r) := by
  unfold Chrome.choose
  dsimp only
  split
  · exact ok_same _
  · rename_i r' hr
    have q : Sends r'.send := by
      obtain ⟨p, -, hr⟩ := Option.bind_eq_some_iff.1 hr
      exact rows_quiet _ _ _ (List.mem_of_getElem? hr)
    calm_ok
/-- `Chrome.pressed`: what follows names no file. -/
theorem h_pressed (s p b a) : Ok (Chrome.pressed s p b a) := by unfold Chrome.pressed; calm_ok
/-- `c.fill`: what follows names no file. -/
theorem h_fill (c : Part) (on) : Ok (c.fill on) := by unfold Part.fill; calm_ok
/-- Every message to the chrome; the log of the files is one, but it is only shown. -/
theorem h_update (m s) : Ok (Chrome.update m s) := by
  unfold Chrome.update; calm_ok [h_edited, h_goto, h_choose, h_pressed, h_fill]
/-- `Chrome.notice`: what follows names no file. -/
theorem h_notice (n s) : Ok (Chrome.notice n s) := by unfold Chrome.notice; calm_ok
/-- `Chrome.answer`: what follows names no file. -/
theorem h_answer (w a s) : Ok (Chrome.answer w a s) := by unfold Chrome.answer; calm_ok
/-- `menuKey`: what follows names no file. -/
theorem h_menuKey (s p k a) : Ok (menuKey s p k a) := by unfold menuKey; calm_ok [h_choose]
/-- If `panelKey` takes a step, what follows names no file. -/
theorem h_panelKey (s k) : OkO (panelKey s k) := by unfold panelKey; calm_ok [h_update]
/-- `tab`: what follows names no file. -/
theorem h_tab (s b) : Ok (tab s b) := by unfold tab; calm_ok
/-- If `ringKey` takes a step, what follows names no file. -/
theorem h_ringKey (s k a) : OkO (ringKey s k a) := by
  unfold ringKey
  refine okO_bind fun ring => ?_
  dsimp only
  refine okO_bind' fun tap htap => ?_
  obtain ⟨x, hx, htap⟩ := List.exists_of_findSome?_eq_some htap
  have q : quiet tap = true := by
    have := stops_quiet s x hx
    split at htap
    · split at htap
      · exact Option.some.inj htap ▸ this
      · cases htap
    · cases htap
  calm_ok [h_tab]
/-- If `typingKey` takes a step, what follows names no file. -/
theorem h_typingKey (f k s) : OkO (typingKey f k s) := by
  unfold typingKey; dsimp only; calm_ok [h_tab]
/-- If `Chrome.first` takes a step, what follows names no file. -/
theorem h_first (k a s) : OkO (Chrome.first k a s) := by
  unfold Chrome.first; calm_ok [h_menuKey, h_panelKey, h_typingKey, h_ringKey]
/-- If `Chrome.key` takes a step, what follows names no file. -/
theorem h_key (k a s) : OkO (Chrome.key k a s) := by
  unfold Chrome.key; calm_ok [h_tab]

end

end Chrome

end LeanPdf.Shell.Gui.Proof.Policy
