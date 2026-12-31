import Lean.Elab.Tactic
import LeanPdfGtkProof.Effects

/-!
# Which steps name no file (task 30.20)

Phase 30, Decision D30 (4); `SRC/DOC/gtk-shell-design.md` §9. As `Turns/Basic.lean`, with another question: does a step ask
for an operation on a file or of the chooser, or send a message that names a permission? Only the files area does
(`PolicyFiles.lean`); that no other area does is gone through in `PolicyAreas.lean`.
-/

namespace LeanPdf.Shell.Gui.Proof.Policy

open LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Gui

/-- A message that names no permission for a file. -/
def quiet : Gui.Msg → Bool
  | .files (.goOn (.dropped ..)) | .files (.goOn (.handed ..)) | .files (.openedOutside _) | .files (.dropped _) | .files (.done _) | .files (.chooserDone _) | .files (.panel ..)
  | .reply _ => false
  | _ => true

/-- An effect for files or for the chooser. -/
def forFiles : Fx → Bool
  | .file _ | .chooser _ => true
  | _ => false

/-- All messages of a list are `quiet`. -/
def Sends (l : List Gui.Msg) : Prop := ∀ m ∈ l, quiet m = true

/-- The same for a message that may not be there. -/
def QuietO (m : Option Gui.Msg) : Prop := ∀ t, m = some t → quiet t = true

variable {π α : Type}

/-- No message. -/
theorem Sends.nil : Sends [] := fun _ h => (List.not_mem_nil h).elim
/-- One more message. -/
theorem Sends.cons {c l} (h : quiet c = true) (t : Sends l) : Sends (c :: l) := by
  intro x hx; exact (List.mem_cons.1 hx).elim (fun e => e ▸ h) (t x)
/-- Two lists of messages. -/
theorem Sends.append {l l'} (h : Sends l) (t : Sends l') : Sends (l ++ l') := fun x hx =>
  (List.mem_append.1 hx).elim (h x) (t x)
/-- Messages made from a list. -/
theorem Sends.map {l : List α} {f : α → Gui.Msg} (h : ∀ a, quiet (f a) = true) : Sends (l.map f) := by
  intro x hx; obtain ⟨a, -, rfl⟩ := List.mem_map.1 hx; exact h a
/-- Messages made from some elements of a list. -/
theorem Sends.filterMap {l : List α} {f : α → Option Gui.Msg} (h : ∀ a, QuietO (f a)) : Sends (l.filterMap f) := by
  intro x hx; obtain ⟨a, -, ha⟩ := List.mem_filterMap.1 hx; exact h a x ha
/-- Several messages for each element of a list. -/
theorem Sends.flatMap {l : List α} {f : α → List Gui.Msg} (h : ∀ a, Sends (f a)) : Sends (l.flatMap f) := by
  intro x hx; obtain ⟨a, -, ha⟩ := List.mem_flatMap.1 hx; exact h a x ha
/-- A message that may not be there, as a list. -/
theorem Sends.toList {o : Option Gui.Msg} (h : QuietO o) : Sends o.toList := by
  intro x hx; exact h x (Option.mem_toList.1 hx)
/-- No message. -/
theorem QuietO.none : QuietO none := fun _ h => (Option.some_ne_none _ h.symm).elim
/-- A message that is there. -/
theorem QuietO.some {m} (h : quiet m = true) : QuietO (some m) := fun _ e => Option.some.inj e ▸ h
/-- A message made from a value that may not be there. -/
theorem QuietO.map {o : Option α} {f : α → Gui.Msg} (h : ∀ a, quiet (f a) = true) : QuietO (o.map f) := by
  cases o with
  | none => exact .none
  | some a => exact .some (h a)

/-- A command that asks nothing of files or of the chooser, and whose message, if it brings one later, is `quiet`. What a
panel of the system says comes from the system. -/
def cmdOk : Gui.Cmd → Prop
  | .app fx => forFiles fx = false
  | .after _ m => quiet m = true
  | .task t => quiet (t.run ()) = true
  | .clipboardRead k => ∀ t, quiet (k t) = true
  | _ => True

/-- All commands of a list are `cmdOk`. -/
def Cmds (l : List Gui.Cmd) : Prop := ∀ c ∈ l, cmdOk c

/-- **What follows from a step names no file.** -/
structure Ok {π : Type} (r : Step π) : Prop where
  /-- Its commands. -/
  cmds : Cmds r.cmds
  /-- Its messages. -/
  send : Sends r.send

/-- The same for a step that may not be taken. -/
def OkO {π : Type} (r : Option (Step π)) : Prop := ∀ t, r = some t → Ok t

/-- No command. -/
theorem Cmds.nil : Cmds [] := fun _ h => (List.not_mem_nil h).elim
/-- One more command. -/
theorem Cmds.cons {c l} (h : cmdOk c) (t : Cmds l) : Cmds (c :: l) := by
  intro x hx; exact (List.mem_cons.1 hx).elim (fun e => e ▸ h) (t x)
/-- Two lists of commands. -/
theorem Cmds.append {l l'} (h : Cmds l) (t : Cmds l') : Cmds (l ++ l') := fun x hx =>
  (List.mem_append.1 hx).elim (h x) (t x)
/-- Commands made from a list. -/
theorem Cmds.map {l : List α} {f : α → Gui.Cmd} (h : ∀ a, cmdOk (f a)) : Cmds (l.map f) := by
  intro x hx; obtain ⟨a, -, rfl⟩ := List.mem_map.1 hx; exact h a
/-- A step that does nothing. -/
theorem ok_same (p : π) : Ok (.same p) := ⟨.nil, .nil⟩
/-- A step that only says something. -/
theorem ok_say (p : π) (t) : Ok (.say p t) := ⟨.nil, .cons rfl .nil⟩
/-- No step is taken. -/
theorem okO_none : OkO (none : Option (Step π)) := fun _ h => (Option.some_ne_none _ h.symm).elim
/-- A step that is taken. -/
theorem okO_some {r : Step π} (h : Ok r) : OkO (some r) := fun _ e => Option.some.inj e ▸ h
/-- A step that is changed. -/
theorem okO_map {π ρ : Type} {r : Option (Step π)} {f : Step π → Step ρ} (h : OkO r) (hf : ∀ r, Ok r → Ok (f r)) :
    OkO (r.map f) := by
  cases r with
  | none => exact okO_none
  | some r => exact okO_some (hf r (h r rfl))

open Lean Meta in
/-- What `calm_let` does with a goal. All of it is in `MetaM`: a lift from `CoreM` or into `TacticM` brings in types that
name `EIO`, which the strict modules may not mention. -/
def calmLet (goal : MVarId) : MetaM (List MVarId) := goal.withContext do
  let target ← instantiateMVars (← goal.getType)
  let .app p (.letE name type value body _) := target | throwError "no let"
  let fact (x : Expr) : MetaM (Option Expr) := forallTelescope type fun args result => do
    let result ← whnfR result
    let y := mkAppN x args
    let prop? ← match result.getAppFnArgs with
      | (``Step, _) => some <$> mkAppM ``Ok #[y]
      | (``List, #[e]) =>
        if (← withReducible (isDefEq e (mkConst ``Gui.Msg))) then some <$> mkAppM ``Sends #[y]
        else if e.isAppOf ``LeanGtk.Cmd || e.isConstOf ``Gui.Cmd then some <$> mkAppM ``Cmds #[y] else pure none
      | (``Option, #[e]) =>
        if e.isAppOf ``Step then some <$> mkAppM ``OkO #[y]
        else if e.isConstOf ``Gui.Msg then some <$> mkAppM ``QuietO #[y] else pure none
      | _ => pure none
    prop?.mapM (mkForallFVars args ·)
  let rest ← withLocalDeclD name type fun x => do
    let q := Expr.app p (body.instantiate1 x)
    match ← fact x with
    | some h => mkForallFVars #[x] (.forallE `fact h q .default)
    | none => mkForallFVars #[x] q
  let next ← mkFreshExprSyntheticOpaqueMVar rest
  let .mvar nextId := next | throwError "no goal"
  match ← fact value with
  | some h =>
    let own ← mkFreshExprSyntheticOpaqueMVar h.headBeta
    let .mvar ownId := own | throwError "no goal"
    goal.assign (mkAppN next #[value, own])
    let (_, rest) ← nextId.introNP 2
    return [ownId, rest]
  | none =>
    goal.assign (mkApp next value)
    let (_, rest) ← nextId.introNP 1
    return [rest]

open Lean Meta Elab Tactic in
/-- For a goal `P (let x := v; b)`: goes on with `P b` for every `x`. If `v` is a step, commands or messages, or a
function that gives such, its own goal comes first and `P b` may use it. -/
elab "calm_let" : tactic => liftMetaTactic calmLet

/-- A step that needs a value. -/
theorem okO_bind {π α : Type} {o : Option α} {f : α → Option (Step π)} (h : ∀ a, OkO (f a)) : OkO (o >>= f) := by
  cases o with
  | none => exact okO_none
  | some a => exact h a
/-- The same, with what is known of the value. -/
theorem okO_bind' {π α : Type} {o : Option α} {f : α → Option (Step π)} (h : ∀ a, o = some a → OkO (f a)) :
    OkO (o >>= f) := by
  cases o with
  | none => exact okO_none
  | some a => exact h a rfl
/-- The same for `Option.bind`. -/
theorem okO_optionBind {π α : Type} {o : Option α} {f : α → Option (Step π)} (h : ∀ a, OkO (f a)) :
    OkO (o.bind f) := okO_bind h
/-- A step that is taken, as `pure`. -/
theorem okO_pure {r : Step π} (h : Ok r) : OkO (pure r) := okO_some h

/-- A step that is written out. -/
theorem ok_mk {p : π} {c s} (h : Cmds c) (t : Sends s) : Ok ⟨p, c, s⟩ := ⟨h, t⟩

open Lean Meta Elab Tactic in
/-- Takes a step apart that is written out, and no other one. -/
elab "calm_parts" : tactic => withMainContext do
  let goal ← getMainGoal
  let .app _ step := (← instantiateMVars (← goal.getType)).consumeMData | throwError "no step"
  unless step.consumeMData.isAppOf ``Step.mk do throwError "not written out"
  replaceMainGoal (← goal.apply (mkConst ``ok_mk))

open Lean Meta Elab Tactic in
/-- Applies a fact of the context about a step, commands or messages. -/
elab "calm_fact" : tactic => withMainContext do
  let goal ← getMainGoal
  let head := (← instantiateMVars (← goal.getType)).getAppFn.constName?
  unless head matches some ``Ok | some ``OkO | some ``Cmds | some ``Sends | some ``QuietO do throwError "no step"
  for h in (← getLCtx) do
    if h.isImplementationDetail then continue
    let type ← instantiateMVars h.type
    unless type.getForallBody.getAppFn.constName? == head do continue
    let saved ← saveState
    try
      replaceMainGoal (← withReducible (goal.apply h.toExpr))
      return
    catch _ => restoreState saved
  throwError "no fact"

/-- Goes through a step; the facts about its parts are in the context or are given. -/
syntax "calm_ok" ("[" term,* "]")? : tactic
macro_rules
  | `(tactic| calm_ok) => `(tactic| calm_ok [])
  | `(tactic| calm_ok [$ts,*]) => `(tactic|
    repeat' first
      | with_reducible exact ok_same _
      | with_reducible exact ok_say _ _
      | with_reducible exact okO_none
      $[| with_reducible apply $ts]*
      | with_reducible assumption
      | calm_fact
      | calm_let
      | with_reducible exact Cmds.nil
      | with_reducible exact Sends.nil
      | with_reducible exact QuietO.none
      | with_reducible refine okO_some ?_
      | with_reducible refine okO_pure ?_
      | with_reducible refine okO_bind fun _ => ?_
      | with_reducible refine okO_optionBind fun _ => ?_
      | with_reducible refine Cmds.cons ?_ ?_
      | with_reducible refine Sends.cons ?_ ?_
      | with_reducible refine Cmds.append ?_ ?_
      | with_reducible refine Sends.append ?_ ?_
      | with_reducible refine Cmds.map fun _ => ?_
      | with_reducible refine Sends.map fun _ => ?_
      | with_reducible refine Sends.filterMap fun _ => ?_
      | with_reducible refine Sends.flatMap fun _ => ?_
      | with_reducible refine Sends.toList ?_
      | with_reducible refine QuietO.some ?_
      | with_reducible refine QuietO.map fun _ => ?_
      | calm_parts
      | (guard_target =~ (quiet _ = true); exact rfl)
      | (guard_target =~ (cmdOk _); first | exact rfl | exact trivial | exact fun _ => rfl)
      | dsimp (zeta := false) only
      | split
      | dsimp only
      | with_reducible refine Ok.cmds ?_
      | with_reducible refine Ok.send ?_
      | (guard_target =~ (∀ _, _); intro _)
      | contradiction)

end LeanPdf.Shell.Gui.Proof.Policy
