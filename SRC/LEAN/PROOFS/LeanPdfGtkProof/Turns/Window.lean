import SPECS_FOR_HUMANS.«Privacy & Security».FilesPanel

/-!
# Which texts are in the window (task 30.19)

`SRC/DOC/gtk-shell-design.md` §9.5. A view of lean-gtk is a function that appends nodes. `Grows` says that it keeps the
nodes that are there, `Shows t` that it adds one with the text `t`.
-/

namespace LeanPdf.Shell.Gui.Proof

open LeanGtk (Node ViewM)
open LeanPdf.Shell.Gui
open LeanPdfSpec (Inside)

/-- One of the nodes, or one in it, has the text. -/
def Has (t : String) (ns : Array (Node Gui.Msg)) : Prop := ∃ top ∈ ns, ∃ n, Inside top n ∧ n.props.text = t

/-- The view keeps the nodes that are there. -/
def Grows {α : Type} (v : ViewM Gui.Msg α) : Prop := ∀ acc, ∀ n ∈ acc, n ∈ (v.run acc).2

/-- The view adds a node with the text. -/
def Shows {α : Type} (t : String) (v : ViewM Gui.Msg α) : Prop := ∀ acc, Has t (v.run acc).2

variable {α β : Type} {t : String}

/-- A child of a child of the top is in the top. -/
theorem inside_under {top c n : Node Gui.Msg} (h : c ∈ top.children) (d : Inside c n) : Inside top n := by
  induction d with
  | top => exact .child .top h
  | child _ hc ih => exact .child ih hc

/-- A block without a node. -/
theorem grows_pure (a : α) : Grows (pure a) := fun _ _ h => h
/-- A block without a node, written out. -/
theorem grows_mk (a : α) : Grows (⟨fun acc => (a, acc)⟩ : ViewM Gui.Msg α) := fun _ _ h => h
/-- Two blocks, one after the other. -/
theorem grows_bind {x : ViewM Gui.Msg α} {f : α → ViewM Gui.Msg β} (h : Grows x) (k : ∀ a, Grows (f a)) :
    Grows (x >>= f) := fun acc n hn => k _ _ n (h acc n hn)
/-- One of two blocks. -/
theorem grows_ite {c : Prop} [Decidable c] {x y : ViewM Gui.Msg α} (h : Grows x) (k : Grows y) :
    Grows (if c then x else y) := by split <;> assumption
/-- A single node. -/
theorem grows_emit (n : Node Gui.Msg) : Grows (.emit n) := fun _ _ h => Array.mem_push_of_mem _ h
/-- A view whose nodes are changed. -/
theorem grows_map (f : Node Gui.Msg → Node Gui.Msg) (v) : Grows (.mapNodes f v) :=
  fun _ _ h => Array.mem_append_left _ h

/-- A loop: each round keeps the nodes. -/
theorem grows_loop (xs : List α) (f : α → β → ViewM Gui.Msg (ForInStep β)) (h : ∀ a ∈ xs, ∀ b, Grows (f a b)) (b : β) :
    Grows (forIn xs b f) := by
  rw [ViewM.forIn_list]
  induction xs generalizing b with
  | nil => exact grows_pure b
  | cons x xs ih =>
    rw [List.forIn_cons]
    refine grows_bind (h x List.mem_cons_self b) fun r => ?_
    cases r
    · exact grows_pure _
    · exact ih (fun a ha => h a (List.mem_cons_of_mem _ ha)) _

/-- What the first of two blocks shows. -/
theorem shows_left {x : ViewM Gui.Msg α} {f : α → ViewM Gui.Msg β} (h : Shows t x) (k : ∀ a, Grows (f a)) :
    Shows t (x >>= f) := fun acc => (h acc).imp fun top hh => ⟨k _ _ top hh.1, hh.2⟩
/-- What the second of two blocks shows. -/
theorem shows_right {x : ViewM Gui.Msg α} {f : α → ViewM Gui.Msg β} (k : ∀ a, Shows t (f a)) : Shows t (x >>= f) :=
  fun acc => k _ (x.run acc).2
/-- The first part returns `a`, and what follows shows the text. -/
theorem shows_after {x : ViewM Gui.Msg α} {f : α → ViewM Gui.Msg β} {a : α} (go : ∀ acc, (x.run acc).1 = a)
    (h : Shows t (f a)) : Shows t (x >>= f) := by
  intro acc
  change Has t ((f (x.run acc).1).run (x.run acc).2).2
  rw [go]
  exact h _
/-- A node with the text. -/
theorem shows_emit {n : Node Gui.Msg} (h : n.props.text = t) : Shows t (.emit n) :=
  fun _ => ⟨n, Array.mem_push_self, n, .top, h⟩

/-- A stack shows what is in it. -/
theorem shows_in {n : Node Gui.Msg} {v : LeanGtk.View Gui.Msg} (e : n.children = v.nodes) (h : Shows t v) :
    Shows t (.emit n) := fun _ =>
  let ⟨_, ht, m, hm, hx⟩ := h #[]
  ⟨n, Array.mem_push_self, m, inside_under (e ▸ ht) hm, hx⟩

/-- A change of the outer nodes that leaves the text and what is in them. -/
theorem shows_map {f : Node Gui.Msg → Node Gui.Msg} {v} (ht : ∀ n, (f n).props.text = n.props.text)
    (hc : ∀ n, (f n).children = n.children) (h : Shows t v) : Shows t (.mapNodes f v) := by
  intro acc
  obtain ⟨top, htop, m, hm, hx⟩ := h #[]
  have mem : f top ∈ acc ++ v.nodes.map f := Array.mem_append_right _ (Array.mem_map_of_mem htop)
  cases hm with
  | top => exact ⟨f top, mem, f top, .top, (ht top).trans hx⟩
  | child d hc' =>
    refine ⟨f top, mem, _, ?_, hx⟩
    have lift : ∀ {n}, Inside top n → ∀ c ∈ n.children, Inside (f top) c := by
      intro n d
      induction d with
      | top => exact fun c h => .child .top ((hc top).symm ▸ h)
      | child _ h ih => exact fun c h' => .child (ih _ h) h'
    exact lift d _ hc'

/-- A loop shows what the rounds after the first show. -/
theorem shows_later {xs : List α} {f : α → PUnit → ViewM Gui.Msg (ForInStep PUnit)} {x : α} {b}
    (go : ∀ acc, ((f x b).run acc).1 = .yield ⟨⟩) (h : Shows t (forIn xs ⟨⟩ f)) : Shows t (forIn (x :: xs) b f) := by
  rw [ViewM.forIn_list] at h ⊢
  rw [List.forIn_cons]
  exact shows_after go h

/-- A loop shows what one of its rounds shows, when every round goes on to the next. -/
theorem shows_loop {xs : List α} {f : α → PUnit → ViewM Gui.Msg (ForInStep PUnit)} {x : α} (hx : x ∈ xs)
    (go : ∀ a b acc, ((f a b).run acc).1 = .yield ⟨⟩) (g : ∀ a ∈ xs, ∀ b, Grows (f a b)) (h : ∀ b, Shows t (f x b)) (b) :
    Shows t (forIn xs b f) := by
  rw [ViewM.forIn_list]
  induction xs generalizing b with
  | nil => exact (List.not_mem_nil hx).elim
  | cons y xs ih =>
    rw [List.forIn_cons]
    rcases List.mem_cons.1 hx with rfl | hx
    · refine shows_left (h b) fun r => ?_
      cases r
      · exact grows_pure _
      · have k := grows_loop xs f (fun a ha => g a (List.mem_cons_of_mem _ ha)) ‹_›
        rw [ViewM.forIn_list] at k
        exact k
    · exact shows_after (go y b) (ih hx (fun a ha => g a (List.mem_cons_of_mem _ ha)) _)

/-- A view as one node, as a frame takes it. -/
theorem has_one {v : LeanGtk.View Gui.Msg} (h : Shows t v) : Has t #[v.one] := by
  obtain ⟨top, ht, m, hm, hx⟩ := h #[]
  change top ∈ v.nodes at ht
  refine ⟨_, Array.mem_singleton.2 rfl, m, ?_, hx⟩
  unfold ViewM.one
  dsimp only
  split
  · rename_i h1
    obtain ⟨i, hi, e⟩ := Array.mem_iff_getElem.1 ht
    have : i = 0 := by omega
    subst this
    exact e ▸ hm
  · exact inside_under ht hm

/-- A frame shows what is in it. -/
theorem shows_frame {v : LeanGtk.View Gui.Msg} {w h mw mh xw xh a} (k : Shows t v) :
    Shows t (v.frame w h mw mh xw xh a) := fun _ =>
  let ⟨_, ht, m, hm, hx⟩ := has_one k
  ⟨_, Array.mem_push_self, m, inside_under ht hm, hx⟩
/-- A view that is clipped. -/
theorem shows_clipped {v : LeanGtk.View Gui.Msg} (k : Shows t v) : Shows t v.clipped :=
  shows_map (fun _ => rfl) (fun _ => rfl) k
/-- An area of the window shows what is in it. -/
theorem shows_area {b : Chrome.Box} {v : LeanGtk.View Gui.Msg} (k : Shows t v) : Shows t (Look.area b v) :=
  shows_clipped (shows_frame (shows_in rfl k))
/-- `Look.area` keeps the nodes that are there. -/
theorem grows_area (b v) : Grows (Look.area b v) := grows_map _ _
/-- `Look.place` keeps the nodes that are there. -/
theorem grows_place (b a v) : Grows (Look.place b a v) := grows_map _ _
/-- `Look.label` keeps the nodes that are there. -/
theorem grows_label (s b a x c l k) : Grows (Look.label s b a x c l k) := by
  unfold Look.label
  refine grows_ite (grows_mk _) ?_
  unfold Look.still
  exact grows_place _ _ _
/-- `Look.control` keeps the nodes that are there. -/
theorem grows_control (s b a k x tap f r c) : Grows (Look.control s b a k x tap f r c) :=
  grows_bind (grows_place _ _ _) fun _ =>
    grows_ite (grows_bind (grows_place _ _ _) fun _ => grows_place _ _ _) (grows_pure _)
/-- `Look.textButton` keeps the nodes that are there. -/
theorem grows_button (s b a k x tap) : Grows (Look.textButton s b a k x tap) :=
  grows_bind (grows_control _ _ _ _ _ _ _ _ _) fun _ => grows_label _ _ _ _ _ _ _

/-- A text in the font with equal widths is in the window as it is drawn. -/
theorem shows_mono {s b a x c l} (h : LeanPdfSpec.drawn x ≠ "") :
    Shows (LeanPdfSpec.drawn x) (Look.label s b a x c l .mono) := by
  unfold Look.label
  dsimp only
  change Shows _ (if (LeanPdfSpec.drawn x).isEmpty then _ else _)
  rw [ite_eq_right (by simpa using h)]
  exact shows_map (fun _ => rfl) (fun _ => rfl) (shows_emit rfl)

/-- **The files panel has each line of the list that is on screen.** -/
theorem shows_files (s : State) (log) {line}
    (h : line ∈ ((Chrome.fileLines (Chrome.filesShape s).2.2.1 log).drop s.chrome.filesTop).take (Chrome.filesShape s).2.2.2)
    (ne : LeanPdfSpec.drawn line ≠ "") : Shows (LeanPdfSpec.drawn line) (Chrome.filesView s log) := by
  unfold Chrome.filesView Chrome.card
  dsimp only
  refine shows_area (shows_right fun _ => shows_right fun _ => ?_)
  unfold LeanGtk.Group
  refine shows_right fun _ => shows_right fun _ => shows_right fun _ => shows_right fun _ => ?_
  obtain ⟨i, hi, e⟩ := List.mem_iff_getElem.1 h
  refine shows_left ?_ fun _ => grows_button _ _ _ _ _ _
  refine shows_loop (x := (line, i)) (List.mem_iff_getElem.2 ⟨i, by simpa using hi, by simp [e]⟩) (fun _ _ _ => rfl)
    (fun _ _ _ => grows_bind (grows_label _ _ _ _ _ _ _) fun _ => grows_pure _) (fun _ => ?_) _
  exact shows_left (shows_mono ne) fun _ => grows_pure _

/-- `Chrome.aboutView` keeps the nodes that are there. -/
theorem grows_about (s) : Grows (Chrome.aboutView s) := grows_area _ _
/-- `Chrome.warningView` keeps the nodes that are there. -/
theorem grows_warning (s) : Grows (Chrome.warningView s) := grows_area _ _
/-- The open menu keeps the nodes. -/
theorem grows_menu {s p v} (h : Chrome.menuView s p = some v) : Grows v := by
  unfold Chrome.menuView at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨b, -, h⟩ := h
  rw [← Option.some.inj h]
  exact grows_bind (grows_place _ _ _) fun _ => grows_place _ _ _
/-- The tooltip keeps the nodes. -/
theorem grows_tip {s v} (e : Chrome.tipView s = some v) : Grows v := by
  have h := e
  unfold Chrome.tipView at h
  simp only [Option.bind_eq_bind, Option.bind_eq_some_iff] at h
  obtain ⟨_, -, spot, -, _, -, h⟩ := h
  rw [← Option.some.inj h]
  exact grows_bind (grows_place _ _ _) fun _ =>
    grows_loop _ _ (fun _ _ _ => grows_bind (grows_label _ _ _ _ _ _ _) fun _ => grows_pure _) _

/-- One of the views in a block, which all keep the nodes. -/
theorem shows_views {vs : List (LeanGtk.View Gui.Msg)} {v} (h : v ∈ vs) (g : ∀ v ∈ vs, Grows v) (k : Shows t v) :
    Shows t (LeanGtk.Group do for v in vs do v) := by
  unfold LeanGtk.Group
  exact shows_loop h (fun _ _ _ => rfl) (fun v hv _ => grows_bind (g v hv) fun _ => grows_pure _)
    (fun _ => shows_left k fun _ => grows_pure _) _

/-- Several views, one after the other. -/
theorem grows_views {vs : List (LeanGtk.View Gui.Msg)} (g : ∀ v ∈ vs, Grows v) :
    Grows (LeanGtk.Group do for v in vs do v) := by
  unfold LeanGtk.Group
  exact grows_loop _ _ (fun v hv _ => grows_bind (g v hv) fun _ => grows_pure _) _

/-- The panels of the bars: all keep the nodes, and the one with the files is among them. -/
theorem shows_dialog (s : State) (log) (hb : s.opts.bars = true) (hl : s.chrome.files = some log)
    (k : Shows t (Chrome.filesView s log)) : ∃ v, Chrome.dialog s = some v ∧ Grows v ∧ Shows t v := by
  unfold Chrome.dialog
  rw [hb]
  dsimp only [Bool.not_true, Bool.false_eq_true, ite_false]
  rw [ite_eq_right (by simp), hl]
  have g : ∀ v ∈ ((some log).map (Chrome.filesView s)).toList ++ (if s.chrome.about then [Chrome.aboutView s] else []) ++
      (if s.chrome.warning then [Chrome.warningView s] else []) ++
      (s.chrome.popup.bind (Chrome.menuView s)).toList ++ (Chrome.tipView s).toList, Grows v := by
    intro v hv
    simp only [List.mem_append, Option.mem_toList, Option.map_some, Option.some.injEq,
      Option.bind_eq_some_iff] at hv
    rcases hv with (((rfl | hv) | hv) | ⟨p, -, hv⟩) | hv
    · exact grows_area _ _
    · split at hv
      · exact List.mem_singleton.1 hv ▸ grows_about s
      · exact (List.not_mem_nil hv).elim
    · split at hv
      · exact List.mem_singleton.1 hv ▸ grows_warning s
      · exact (List.not_mem_nil hv).elim
    · exact grows_menu hv
    · exact grows_tip hv
  exact ⟨_, rfl, grows_views g, shows_views (by simp) g k⟩

/-- The dialog of the files area keeps the nodes. -/
theorem grows_files {s : State} {v} (h : Files.dialog s = some v) : Grows v := by
  unfold Files.dialog at h
  split at h
  · exact Option.some.inj h ▸ grows_area _ _
  · exact Option.some.inj h ▸ (by unfold Files.chooserView; exact grows_emit _)
  · cases h
/-- The question about a link keeps the nodes. -/
theorem grows_link {s : State} {v} (h : Overlay.dialog s = some v) : Grows v := by
  unfold Overlay.dialog at h
  obtain ⟨u, -, h⟩ := Option.map_eq_some_iff.1 h
  exact h ▸ grows_emit _

/-- What the panels of the bars show is in the window. -/
theorem shows_window (s : State) (hb : s.opts.bars = true) {v} (hv : Chrome.dialog s = some v) (g : Grows v)
    (k : Shows t v) : Shows t s.view := by
  unfold State.view
  rw [hb]
  dsimp only [Bool.not_true, Bool.false_eq_true, ite_false]
  refine shows_map (fun _ => rfl) (fun _ => rfl) (shows_map (fun _ => rfl) (fun _ => rfl) ?_)
  refine shows_in rfl (shows_right fun _ => ?_)
  refine shows_left ?_ fun _ => grows_pure _
  refine shows_later ?_ ?_
  · intro acc
    cases Edit.dialog s <;> rfl
  refine shows_loop (x := Chrome.dialog s) (by simp) (fun a _ _ => by cases a <;> rfl) (fun a ha _ => ?_) (fun _ => ?_) _
  · split
    · rename_i w
      refine grows_bind ?_ fun _ => grows_pure _
      simp only [List.mem_cons, List.not_mem_nil, or_false] at ha
      rcases ha with ha | ha | ha
      · exact Option.some.inj (ha.trans hv) ▸ g
      · exact grows_link ha.symm
      · exact grows_files ha.symm
    · exact grows_pure _
  · rw [hv]
    exact shows_left k fun _ => grows_pure _

/-! ### The texts as macOS gets them -/

/-- A drawn text has no character that ends a text in C. -/
theorem noZero_drawn (t : String) : Host.noZero (LeanPdfSpec.drawn t) = LeanPdfSpec.drawn t := by
  have h : (LeanPdfSpec.drawn t).contains '\x00' = false := by
    rw [String.contains_char_eq, decide_eq_false_iff_not]
    unfold LeanPdfSpec.drawn
    split
    · unfold LeanPdf.Shell.App.Viewer.identityClean
      intro h
      rw [String.toList_map] at h
      obtain ⟨c, -, e⟩ := List.mem_map.1 h
      split at e
      · cases e
      · subst e; contradiction
    · rename_i h
      intro k
      exact h ((String.contains_bool_eq ..).trans (List.any_eq_true.2 ⟨_, k, rfl⟩))
  unfold Host.noZero
  rw [ite_eq_right (by simp [h])]

/-- What is in a node is in it with the names that the system can read out. -/
theorem inside_plain {top n : Node Gui.Msg} (h : Inside top n) : Inside (Host.plainNames top) (Host.plainNames n) := by
  induction h with
  | top => exact .top
  | @child n c _ hc ih =>
    refine .child ih ?_
    rw [Host.plainNames]
    exact Array.mem_map.2 ⟨⟨c, hc⟩, Array.mem_attach _ _, rfl⟩

/-- **A text without that character is in the window on macOS too.** -/
theorem has_plain {v : LeanGtk.View Gui.Msg} (z : Host.noZero t = t) (h : Has t v.nodes) :
    Has t (v.mapNodes Host.plainNames).nodes := by
  obtain ⟨top, ht, n, hn, e⟩ := h
  rw [ViewM.nodes_mapNodes]
  refine ⟨_, Array.mem_map.2 ⟨top, ht, rfl⟩, _, inside_plain hn, ?_⟩
  rw [Host.plainNames]
  exact (congrArg Host.noZero e).trans z

end LeanPdf.Shell.Gui.Proof
