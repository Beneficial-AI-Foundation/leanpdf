import LeanPdfGtkProof.Turns.Bars

/-!
# What a turn can lead to: bars, menus and panels (task 30.19)

`SRC/DOC/gtk-shell-design.md` §9; the predicates are in `Turns/Basic.lean`. Besides what is sent: a step of the chrome
leaves the log of the files panel as it is or closes the panel (`Keeps`).
-/

namespace LeanPdf.Shell.Gui.Proof

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui

section Chrome
open Chrome

section
variable [Panels]

/-- `Chrome.edited`: what follows states no answer. -/
theorem h_edited (s c t) : Ok (edited s c t) := by unfold edited; step_ok
/-- `Chrome.goto`: what follows states no answer. -/
theorem h_goto (s p t) : Ok (Chrome.goto s p t) := by unfold Chrome.goto; step_ok

omit [Panels] in
/-- Every row of a menu states no answer. -/
theorem rowOf_quiet (s c) : Sends (rowOf s c).send := by unfold rowOf; step_ok
omit [Panels] in
/-- The rows with colours send `quiet` messages. -/
theorem colours_quiet (s t) : ∀ r ∈ colourRows s t, Sends r.send := by
  intro r hr
  obtain ⟨c, -, rfl⟩ := List.mem_map.1 hr
  step_ok
omit [Panels] in
/-- The rows of a menu of the bar send `quiet` messages. -/
theorem rowsOf_quiet (s t e) : ∀ r ∈ rowsOf s t e, Sends r.send := by
  intro r hr
  unfold rowsOf at hr
  split at hr
  · exact List.mem_singleton.1 hr ▸ rowOf_quiet _ _
  · exact List.mem_singleton.1 hr ▸ rowOf_quiet _ _
  · exact List.mem_singleton.1 hr ▸ .nil
  · exact colours_quiet _ _ r hr
omit [Panels] in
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
        step_ok [rowOf_quiet]
      · split at hr
        · exact (List.not_mem_nil hr).elim
        · exact List.mem_singleton.1 hr ▸ .nil
    · obtain ⟨b, -, rfl⟩ := List.mem_map.1 hr
      cases b
      · exact .nil
      · exact rowOf_quiet _ _
  · obtain ⟨z, -, rfl⟩ := List.mem_map.1 hr
    step_ok
  · obtain ⟨z, -, rfl⟩ := List.mem_map.1 hr
    step_ok
  · obtain ⟨e, -, hr⟩ := List.mem_flatMap.1 hr
    split at hr
    · rw [List.mem_singleton.1 hr]
      step_ok [rowOf_quiet]
    · exact rowsOf_quiet _ _ _ r hr
  · rw [List.mem_singleton.1 hr]
    step_ok

/-- `Chrome.choose`: what follows states no answer. -/
theorem h_choose (s r) : Ok (Chrome.choose s r) := by
  unfold Chrome.choose
  dsimp only
  split
  · exact ok_same _
  · rename_i r' hr
    have q : Sends r'.send := by
      obtain ⟨p, -, hr⟩ := Option.bind_eq_some_iff.1 hr
      exact rows_quiet _ _ _ (List.mem_of_getElem? hr)
    step_ok
/-- `Chrome.pressed`: what follows states no answer. -/
theorem h_pressed (s p b a) : Ok (Chrome.pressed s p b a) := by unfold Chrome.pressed; step_ok
/-- `c.fill`: what follows states no answer. -/
theorem h_fill (c : Part) (on) : Ok (c.fill on) := by unfold Part.fill; step_ok
/-- Every message to the chrome; the log of the files is one, but it is only shown. -/
theorem h_update (m s) : Ok (Chrome.update m s) := by
  unfold Chrome.update; step_ok [h_edited, h_goto, h_choose, h_pressed, h_fill]
/-- `Chrome.notice`: what follows states no answer. -/
theorem h_notice (n s) : Ok (Chrome.notice n s) := by unfold Chrome.notice; step_ok
/-- `Chrome.answer`: what follows states no answer. -/
theorem h_answer (w a s) : Ok (Chrome.answer w a s) := by unfold Chrome.answer; step_ok
/-- `menuKey`: what follows states no answer. -/
theorem h_menuKey (s p k a) : Ok (menuKey s p k a) := by unfold menuKey; step_ok [h_choose]
/-- If `panelKey` takes a step, what follows states no answer. -/
theorem h_panelKey (s k) : OkO (panelKey s k) := by unfold panelKey; step_ok [h_update]
/-- `tab`: what follows states no answer. -/
theorem h_tab (s b) : Ok (tab s b) := by unfold tab; step_ok
/-- If `ringKey` takes a step, what follows states no answer. -/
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
  step_ok [h_tab]
/-- If `typingKey` takes a step, what follows states no answer. -/
theorem h_typingKey (f k s) : OkO (typingKey f k s) := by
  unfold typingKey; dsimp only; step_ok [h_tab]
/-- If `Chrome.first` takes a step, what follows states no answer. -/
theorem h_first (k a s) : OkO (Chrome.first k a s) := by
  unfold Chrome.first; step_ok [h_menuKey, h_panelKey, h_typingKey, h_ringKey]
/-- If `Chrome.key` takes a step, what follows states no answer. -/
theorem h_key (k a s) : OkO (Chrome.key k a s) := by
  unfold Chrome.key; step_ok [h_tab]

end

/-! ### The log that the panel shows -/

/-- The step leaves the log of the panel as it is, or closes the panel. -/
def Keeps (c : Part) (r : Step Part) : Prop := r.part.files = none ∨ r.part.files = c.files

/-- The same for a step that may not be taken. -/
def KeepsO (c : Part) (r : Option (Step Part)) : Prop := ∀ t, r = some t → Keeps c t

/-- A step that leaves the log. -/
theorem keeps_of {c : Part} {r : Step Part} (h : r.part.files = c.files) : Keeps c r := .inr h
/-- `c.shut` leaves the log. -/
theorem shut_files (c : Part) : c.shut.files = c.files := rfl
/-- `c.still` leaves the log. -/
theorem still_files (c : Part) : c.still.files = c.files := by unfold Part.still; split <;> rfl
/-- `c.pop` leaves the log. -/
theorem pop_files (c : Part) (p) : (c.pop p).files = c.files := still_files c.shut
/-- `c.write` leaves the log. -/
theorem write_files (c : Part) (f) : (c.write f).files = c.files := rfl
/-- `Chrome.say` leaves the log. -/
theorem say_files (s c t) : (Chrome.say s c t).files = c.files := rfl
/-- `Chrome.forget` leaves the log. -/
theorem forget_files (s) : (Chrome.forget s).files = s.chrome.files := by unfold Chrome.forget; dsimp only; split <;> rfl
/-- No step is taken. -/
theorem keepsO_none {c} : KeepsO c none := fun _ h => (Option.some_ne_none _ h.symm).elim
/-- A step that is taken. -/
theorem keepsO_some {c r} (h : Keeps c r) : KeepsO c (some r) := fun _ e => Option.some.inj e ▸ h

/-- Goes through a step for `Keeps`. -/
syntax "keeps" ("[" term,* "]")? : tactic
macro_rules
  | `(tactic| keeps) => `(tactic| keeps [])
  | `(tactic| keeps [$ts,*]) => `(tactic|
    repeat' first
      $[| with_reducible exact $ts]*
      | with_reducible exact keepsO_none
      | with_reducible refine keepsO_some ?_
      | contradiction
      | split
      | (simp only [Keeps, Step.same, Step.say, shut_files, still_files, pop_files, write_files, say_files, true_or,
          or_true]; done)
      | dsimp only)

/-- `Chrome.edited` leaves the log. -/
theorem k_edited (s c t) (h : c.files = s.chrome.files) : Keeps s.chrome (edited s c t) := by
  unfold edited
  split <;> exact .inr h
/-- `Chrome.goto` leaves the log or closes the panel. -/
theorem k_goto (s p t) (h : p.files = s.chrome.files) : Keeps s.chrome (Chrome.goto s p t) := by
  unfold Chrome.goto; split <;> exact .inr h
/-- `Chrome.Part.fill` leaves the log. -/
theorem k_fill {c c' : Part} (h : c'.files = c.files) (on) : Keeps c (c'.fill on) := .inr h
/-- `Chrome.choose` leaves the log or closes the panel. -/
theorem k_choose (s r) : Keeps s.chrome (Chrome.choose s r) := by unfold Chrome.choose; keeps
/-- `Chrome.pressed` leaves the log or closes the panel. -/
theorem k_pressed (s p b a) : Keeps s.chrome (Chrome.pressed s p b a) := by unfold Chrome.pressed; keeps
/-- A text that names no page stays in its field. -/
theorem k_stays {c : Part} {r : Step Part} (g : Keeps c r) (t : Option String) (f : Option Typing) (n : Nat) :
    Keeps c (if r.send.isEmpty then { r with part := { r.part with gotoText := t, typing := f, fields := n } } else r) := by
  split
  · exact g
  · exact g
/-- **Only the message that brings a log changes the log that is shown**, but for closing the panel. -/
theorem k_update (m s) (h : quiet (.chrome m) = true) : Keeps s.chrome (Chrome.update m s) := by
  unfold Chrome.update
  cases m with
  | files => cases h
  | goto f =>
    cases f with
    | commit =>
      dsimp only
      cases s.chrome.gotoText with
      | none => exact .inr rfl
      | some text =>
        have g := k_goto s { s.chrome.still with gotoText := none } text (still_files _)
        dsimp only at g ⊢
        generalize Chrome.goto s _ text = r at g ⊢
        exact k_stays g _ _ _
    | _ => dsimp only; keeps [k_edited _ _ _ (write_files ..)]
  | _ => dsimp only; keeps [k_edited _ _ _ (write_files ..), k_choose _ _, k_pressed _ _ _ _, k_goto _ _ _ (still_files _), k_fill rfl _, k_fill (shut_files _) _]
/-- `Chrome.notice` leaves the log or closes the panel. -/
theorem k_notice (n s) : Keeps s.chrome (Chrome.notice n s) := by unfold Chrome.notice; keeps
/-- `Chrome.answer` leaves the log or closes the panel. -/
theorem k_answer (w a s) : Keeps s.chrome (Chrome.answer w a s) := by unfold Chrome.answer; keeps
/-- `menuKey` leaves the log or closes the panel. -/
theorem k_menuKey (s p k a) : Keeps s.chrome (menuKey s p k a) := by unfold menuKey; keeps [k_choose _ _]
/-- If `panelKey` takes a step, it leaves the log or closes the panel. -/
theorem k_panelKey (s k) : KeepsO s.chrome (panelKey s k) := by unfold panelKey; keeps [k_update _ _ rfl]
/-- `tab` leaves the log or closes the panel. -/
theorem k_tab (s b) : Keeps s.chrome (tab s b) := by unfold tab; keeps
/-- If `ringKey` takes a step, it leaves the log or closes the panel. -/
theorem k_ringKey (s k a) : KeepsO s.chrome (ringKey s k a) := by
  intro t ht
  unfold ringKey at ht
  obtain ⟨_, -, ht⟩ := Option.bind_eq_some_iff.1 ht
  dsimp only at ht
  obtain ⟨_, -, ht⟩ := Option.bind_eq_some_iff.1 ht
  split at ht
  · exact Option.some.inj ht ▸ k_tab _ _
  · split at ht
    · exact Option.some.inj ht ▸ .inr rfl
    · exact Option.some.inj ht ▸ .inr rfl
    · exact Option.some.inj ht ▸ .inr rfl
    · cases ht
/-- If `typingKey` takes a step, it leaves the log or closes the panel. -/
theorem k_typingKey (f k s) : KeepsO s.chrome (typingKey f k s) := by unfold typingKey; keeps [k_tab _ _]
/-- If `Chrome.first` takes a step, it leaves the log or closes the panel. -/
theorem k_first (k a s) : KeepsO s.chrome (Chrome.first k a s) := by
  unfold Chrome.first; keeps [k_menuKey _ _ _ _, k_panelKey _ _, k_typingKey _ _ _, k_ringKey _ _ _]
/-- If `Chrome.key` takes a step, it leaves the log or closes the panel. -/
theorem k_key (k a s) : KeepsO s.chrome (Chrome.key k a s) := by
  unfold Chrome.key
  dsimp only
  split
  · exact keepsO_some (.inr rfl)
  · split
    · exact keepsO_some (.inr rfl)
    · split
      · exact keepsO_some (k_tab _ _)
      · split
        · exact keepsO_none
        · split
          · keeps
          · split
            · exact keepsO_none
            · intro t ht
              obtain ⟨w, -, ht⟩ := Option.bind_eq_some_iff.1 ht
              cases ht; exact .inr (pop_files _ (.menu w.1))
          · exact keepsO_none
end Chrome

end LeanPdf.Shell.Gui.Proof
