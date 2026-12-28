import SPECS_FOR_HUMANS.«Privacy & Security».ViewerEffects

/-!
# The operations of the whole lean-gtk viewer (task 30.19)

Phase 30, Decision D30 (4); `SRC/DOC/gtk-shell-design.md` §9.2. `App.AllOps` for `Gui.main`: the window's loop, the
handlers of the program's effects, the worker session and every task that any of them starts.
-/

namespace LeanPdf.Shell.Gui.Proof

open LeanPdfSpec (ToolkitOp OwnOp EmulatorOp)
open LeanPdf.Shell.Effect LeanPdf.Shell.Worker.ClientApp

/-- Those of `ToolkitOp` and `OwnOp`, and of `EmulatorOp asks`, that state only answers of `allow`, and start only tasks of such
operations; tasks are nested at most `n` deep. -/
def Within (asks : Prop) (allow : WindowAnswer → Prop) : Nat → OpPred
  | 0, _, o => match o with
    | .fork .. => False
    | .windowAnswer a => allow a
    | .x64Emulated => asks
    | o => ToolkitOp _ o ∨ OwnOp _ o
  | n + 1, _, o => match o with
    | .fork p _ => p.AllOps (Within asks allow n)
    | .windowAnswer a => allow a
    | .x64Emulated => asks
    | o => ToolkitOp _ o ∨ OwnOp _ o

variable {asks : Prop} {allow : WindowAnswer → Prop}

/-- What is within the bound for `n` nested tasks is within the one for more. -/
theorem Within.succ (n : Nat) : ∀ β (o : Op β), Within asks allow n β o → Within asks allow (n + 1) β o := by
  induction n with
  | zero => intro β o h; cases o <;> simp_all [Within]
  | succ n ih =>
    intro β o h
    cases o <;> first
      | exact h
      | exact App.AllOps.mono ih _ h

/-- `Within` admits a task only with all operations of its program. -/
theorem Within.closed (n : Nat) : (Within asks allow n).Closed := by
  intro β o h
  cases o <;> first
    | exact ⟨fun _ ht => (List.not_mem_nil ht).elim, rfl⟩
    | (cases n <;> first
        | exact h.elim
        | exact (h.elim id id).elim
        | (refine ⟨fun t ht => ?_, rfl⟩
           cases List.mem_singleton.1 ht
           exact ⟨App.AllOps.mono (Within.succ _) _ h, trivial⟩))

/-- What the monitor sees is one of the viewer's operations. -/
theorem Within.own (n : Nat) {β : Type} {o : Op β} (h : Within asks allow n β o) :
    ToolkitOp β o ∨ OwnOp β o ∨ EmulatorOp asks β o := by
  cases n <;> cases o <;> first
    | exact .inr (.inr h)
    | simp_all [Within, ToolkitOp, OwnOp]

/-! ### Loops -/

/-- A loop over a list: the operations of its rounds. -/
theorem allOps_forIn {P : OpPred} {α β : Type} (l : List α) (b : β) (f : α → β → App (ForInStep β))
    (h : ∀ a b, (f a b).AllOps P) : (forIn l b f : App β).AllOps P := by
  induction l generalizing b with
  | nil => trivial
  | cons a l ih =>
    rw [List.forIn_cons]
    refine ⟨h a b, fun x => ?_⟩
    cases x with
    | done => trivial
    | yield b => exact ih b

/-- A loop over an array: the operations of its rounds. -/
theorem allOps_forIn_array {P : OpPred} {α β : Type} (l : Array α) (b : β) (f : α → β → App (ForInStep β))
    (h : ∀ a b, (f a b).AllOps P) : (forIn l b f : App β).AllOps P := by
  rw [← Array.forIn_toList]; exact allOps_forIn _ _ _ h

/-- A loop over numbers: the operations of its rounds. -/
theorem allOps_forIn_range {P : OpPred} {β : Type} (r : Std.Legacy.Range) (b : β) (f : Nat → β → App (ForInStep β))
    (h : ∀ a b, (f a b).AllOps P) : (forIn r b f : App β).AllOps P := by
  rw [Std.Legacy.Range.forIn_eq_forIn_range']; exact allOps_forIn _ _ _ h

/-- `mapM` over a list: the operations of its rounds. -/
theorem allOps_mapM {P : OpPred} {α β : Type} (l : List α) (f : α → App β) (h : ∀ a, (f a).AllOps P) :
    (l.mapM f).AllOps P := by
  have loop (l : List α) (done : List β) : (List.mapM.loop f l done).AllOps P := by
    induction l generalizing done with
    | nil => trivial
    | cons a l ih => exact ⟨h a, fun b => ih _⟩
  exact loop l []

/-! ### Going through a program -/

/-- An operation that neither starts a task nor states an answer. -/
def plainOp {β : Type} : Op β → Bool
  | .cliGrant _ output => !output
  | .fork .. | .windowAnswer _ | .writeFile .. | .createDirAll _ | .askOpen _ | .askSave _ | .takeDrop | .askChoice ..
  | .askUri _ | .uiInit | .tcl _ | .tclScript _ | .photoPut .. | .uiSetHandler _ | .uiMainLoop | .uiQuit
  | .readStdin _ | .endStartup | .selfEnvCount | .selfFence .. | .selfConfine | .selfArmCpu | .x64Emulated
  | .awaitAny .. | .cancel _ => false
  | _ => true

variable {n : Nat}

/-- A plain operation is allowed. -/
theorem ops_op {β : Type} {o : Op β} (h : plainOp o = true) : (App.op o).AllOps (Within asks allow n) := by
  change Within asks allow n β o
  cases n <;> cases o <;> simp_all [Within, ToolkitOp, OwnOp, plainOp]

/-- A task is allowed if all operations of its program are. -/
theorem ops_fork {β : Type} {p : App β} {d : Bool} (h : p.AllOps (Within asks allow n)) :
    (App.op (.fork p d)).AllOps (Within asks allow (n + 1)) := h

/-- An answer that is allowed may be stated. -/
theorem ops_answer {a : WindowAnswer} (h : allow a) : (App.op (.windowAnswer a)).AllOps (Within asks allow n) := by
  cases n <;> exact h

/-- A program with a handler for errors. -/
theorem ops_try {P : OpPred} {α : Type} {m : App α} {h : IO.Error → App α} (hm : m.AllOps P)
    (hh : ∀ e, (h e).AllOps P) : (App.tryCatch m h).AllOps P := ⟨hm, hh⟩

/-- Two programs, one after the other. -/
theorem ops_bind {P : OpPred} {α β : Type} {m : App β} {f : β → App α} (hm : m.AllOps P)
    (hf : ∀ x, (f x).AllOps P) : (m >>= f).AllOps P := ⟨hm, hf⟩

/-- A program whose result is changed. -/
theorem ops_map {P : OpPred} {α β : Type} {m : App β} {f : β → α} (hm : m.AllOps P) :
    (f <$> m).AllOps P := ⟨hm, fun _ => trivial⟩

/-- A program whose result is dropped. -/
theorem ops_discard {P : OpPred} {α : Type} {m : App α} (hm : m.AllOps P) : (discard m).AllOps P :=
  ⟨hm, fun _ => trivial⟩

/-- The same operations with deeper nested tasks allowed. -/
theorem ops_up {α : Type} {p : App α} (h : p.AllOps (Within asks allow n)) : p.AllOps (Within asks allow (n + 1)) :=
  App.AllOps.mono (Within.succ n) p h

/-- A plain operation that names no file and hands no address to the browser. -/
def workerOp {β : Type} : Op β → Bool
  | .readFile .. | .writeFileAtomic .. | .query .. | .cliGrant .. | .openUri _ | .chooserBegin .. | .chooserEnd | .listDir _ => false
  | o => plainOp o

/-- Bounds on operations, for `n` nested tasks each, that leave the operations for the document worker free. What follows
about the worker's client and session holds for all of them (`Within`; `PolicyExec.lean` has another). -/
class ForWorker (P : Nat → OpPred) : Prop where
  /-- Such an operation is allowed. -/
  op : ∀ {n : Nat} {β : Type} {o : Op β}, workerOp o = true → P n β o
  /-- So is a task of a program that is. -/
  fork : ∀ {n : Nat} {β : Type} {p : App β} {d : Bool}, p.AllOps (P n) → P (n + 1) _ (.fork p d)

instance : ForWorker (Within asks allow) where
  op {n _ o} h := ops_op (n := n) (o := o) (by cases o <;> first | exact h | cases h)
  fork h := h

/-- An operation for the worker is allowed. -/
theorem ops_worker {P : Nat → OpPred} [ForWorker P] {β : Type} {o : Op β} (h : workerOp o = true) :
    (App.op o).AllOps (P n) := ForWorker.op h
/-- A task is allowed if all operations of its program are. -/
theorem ops_task {P : Nat → OpPred} [ForWorker P] {β : Type} {p : App β} {d : Bool} (h : p.AllOps (P n)) :
    (App.op (.fork p d)).AllOps (P (n + 1)) := ForWorker.fork h

/-- Goes through a program; the facts about its parts are in the context or are given. -/
syntax "all_ops" ("[" term,* "]")? : tactic
macro_rules
  | `(tactic| all_ops) => `(tactic| all_ops [])
  | `(tactic| all_ops [$ts,*]) => `(tactic|
    repeat' first
      | with_reducible_and_instances exact App.allOps_pure _
      $[| with_reducible apply $ts]*
      | with_reducible assumption
      | with_reducible refine ops_bind ?_ fun _ => ?_
      | with_reducible refine ops_try ?_ fun _ => ?_
      | with_reducible refine ops_map ?_
      | with_reducible refine ops_discard ?_
      | with_reducible refine allOps_forIn _ _ _ fun _ _ => ?_
      | with_reducible refine allOps_forIn_array _ _ _ fun _ _ => ?_
      | with_reducible refine allOps_forIn_range _ _ _ fun _ _ => ?_
      | with_reducible refine allOps_mapM _ _ fun _ => ?_
      | exact ops_op rfl
      | exact ops_worker rfl
      | exact App.allOps_pure _
      | refine ops_fork ?_
      | refine ops_task ?_
      | split
      | dsimp only
      | intro _)

/-! ### The client of the worker -/

section
variable {P : Nat → OpPred} [ForWorker P]

/-- The operations of `App.monoMsNow` are allowed. -/
theorem ms_ops : App.monoMsNow.AllOps (P n) := by unfold App.monoMsNow; all_ops

/-- The operations of `c.stopped` are allowed. -/
theorem stopped_ops (c : Client) (e) : (c.stopped e).AllOps (P n) := by
  unfold Client.stopped; all_ops [ms_ops]

/-- The operations of `c.readFrame` are allowed. -/
theorem readFrame_ops (c : Client) (cap : Nat) : (c.readFrame cap).AllOps (P n) := by
  unfold Client.readFrame; all_ops

/-- The operations of `c.ask` are allowed. -/
theorem ask_ops (c : Client) (f) : (c.ask f).AllOps (P n) := by
  unfold Client.ask Client.sendRaw Client.readResponse; all_ops [readFrame_ops]

/-- The operations of `c.watch` are allowed. -/
theorem watch_ops (c : Client) (t ms) {g : App (Option Worker.ClientError)} (h : g.AllOps (P n)) :
    (c.watch t ms g).AllOps (P n) := by
  unfold Client.watch; all_ops [ms_ops]

/-- The operations of `c.request` are allowed. -/
theorem request_ops (c : Client) (r ms) {g : App (Option Worker.ClientError)} (h : g.AllOps (P (n + 1))) :
    (c.request r ms g).AllOps (P (n + 1)) := by
  unfold Client.request; all_ops [ask_ops, watch_ops]

/-- The operations of `c.killedBySignal` are allowed. -/
theorem killed_ops (c : Client) (e) : (c.killedBySignal e).AllOps (P n) := by
  unfold Client.killedBySignal; all_ops [ms_ops]

/-- The operations of `spawn` are allowed. -/
theorem spawn_ops (l s t o) : (spawn l s t o).AllOps (P n) := by unfold spawn; all_ops

/-- The operations of `startReady` are allowed. -/
theorem ready_ops (l s t o ms) {g : App (Option Worker.ClientError)} (h : g.AllOps (P (n + 1))) (again) :
    (startReady l s t o ms g again).AllOps (P (n + 1)) := by
  induction again with
  | zero => unfold startReady; all_ops [spawn_ops, request_ops]
  | succ k ih => unfold startReady; all_ops [spawn_ops, request_ops, killed_ops]

/-- The operations of `strictCheckFresh` are allowed. -/
theorem strictCheck_ops (l s b st pl ms t o) : (strictCheckFresh l s b st pl ms t o).AllOps (P (n + 1)) := by
  unfold strictCheckFresh; all_ops [ready_ops, request_ops, stopped_ops]

/-! ### The worker session -/

/-- The session with one worker, as `Gui.Session` holds it. -/
abbrev WSession := Worker.ClientApp.Session

/-- The operations of `s.next` are allowed. -/
theorem next_ops (s : WSession) (w) : (s.next w).AllOps (P n) := by
  unfold Session.next; all_ops
/-- The operations of `s.gone` are allowed. -/
theorem gone_ops (s : WSession) (d) : (s.gone d).AllOps (P n) := by unfold Session.gone; all_ops
/-- The operations of `s.abortCheck` are allowed. -/
theorem abort_ops (s : WSession) (q e) : (s.abortCheck q e).AllOps (P n) := by
  unfold Session.abortCheck; all_ops
/-- The operations of `s.dropClient` are allowed. -/
theorem dropClient_ops (s : WSession) : s.dropClient.AllOps (P n) := by
  unfold Session.dropClient; all_ops
/-- The operations of `s.openIn` are allowed. -/
theorem openIn_ops (s : WSession) (c d) : (s.openIn c d).AllOps (P (n + 1)) := by
  unfold Session.openIn; all_ops [request_ops, gone_ops]
/-- The operations of `s.ensureClient` are allowed. -/
theorem ensure_ops (s : WSession) (d) : (s.ensureClient d).AllOps (P (n + 1)) := by
  unfold Session.ensureClient; all_ops [ready_ops, gone_ops, openIn_ops, stopped_ops, dropClient_ops]
/-- The operations of `s.serve` are allowed. -/
theorem serve_ops (s : WSession) (q d) : (s.serve q d).AllOps (P (n + 1)) := by
  unfold Session.serve; all_ops [ensure_ops, gone_ops, ms_ops, ask_ops, abort_ops, stopped_ops, dropClient_ops]
/-- The operations of `s.run` are allowed. -/
theorem run_ops (s : WSession) : s.run.AllOps (P (n + 1)) := by
  unfold Session.run; all_ops [next_ops, serve_ops, dropClient_ops]
/-- The operations of `Session.start` are allowed. -/
theorem start_ops (c) : (Session.start c).AllOps (P (n + 2)) := by
  unfold Session.start; all_ops [run_ops]
/-- The operations of `Session.wakeUp` are allowed. -/
theorem wake_ops (w) : (Session.wakeUp w).AllOps (P n) := by unfold Session.wakeUp; all_ops
/-- The operations of `s.submit` are allowed. -/
theorem wsubmit_ops (s : WSession) (d r p) : (s.submit d r p).AllOps (P n) := by
  unfold Worker.ClientApp.Session.submit; all_ops [ms_ops, wake_ops]
/-- The operations of `s.setDoc` are allowed. -/
theorem setDoc_ops (s : WSession) (d) : (s.setDoc d).AllOps (P n) := by
  unfold Session.setDoc; all_ops [wake_ops]
/-- The operations of `s.raise` are allowed. -/
theorem raise_ops (s : WSession) (i p) : (s.raise i p).AllOps (P n) := by
  unfold Session.raise; all_ops [ms_ops]
/-- The operations of `s.cancel` are allowed. -/
theorem cancel_ops (s : WSession) (i) : (s.cancel i).AllOps (P n) := by
  unfold Session.cancel; all_ops
/-- The operations of `s.shutdown` are allowed. -/
theorem wshutdown_ops (s : WSession) (ms) : (s.shutdown ms).AllOps (P n) := by
  unfold Worker.ClientApp.Session.shutdown; all_ops [wake_ops, ms_ops]
/-- The operations of `s.takeLastStop` are allowed. -/
theorem lastStop_ops (s : WSession) : s.takeLastStop.AllOps (P n) := by
  unfold Session.takeLastStop; all_ops

/-! ### The handlers of the program's effects -/

open LeanPdf.Shell.Gui LeanPdf.Shell.App

/-- The operations of `s.collect` are allowed. -/
theorem collect_ops (s : Gui.Session) (w) : (s.collect w).AllOps (P n) := by
  unfold Gui.Session.collect; all_ops
/-- The operations of `s.of` are allowed. -/
theorem of_ops (s : Gui.Session) (w) : (s.of w).AllOps (P n) := by unfold Gui.Session.of; all_ops
/-- The operations of `s.submit` are allowed. -/
theorem submit_ops (s : Gui.Session) (i r p w) : (s.submit i r p w).AllOps (P n) := by
  unfold Gui.Session.submit; all_ops [of_ops, wsubmit_ops]
/-- The operations of `s.setDocument` are allowed. -/
theorem setDocument_ops (s : Gui.Session) (d) : (s.setDocument d).AllOps (P n) := by
  unfold Gui.Session.setDocument; all_ops [setDoc_ops]
/-- The operations of `s.setPreview` are allowed. -/
theorem setPreview_ops (s : Gui.Session) (d) : (s.setPreview d).AllOps (P (n + 2)) := by
  unfold Gui.Session.setPreview; all_ops [setDoc_ops, start_ops]
/-- The operations of `s.withOpen` are allowed. -/
theorem withOpen_ops (s : Gui.Session) (i) {f : WSession → Nat → App Unit}
    (h : ∀ w i, (f w i).AllOps (P n)) : (s.withOpen i f).AllOps (P n) := by
  unfold Gui.Session.withOpen; all_ops [of_ops, h]
/-- The operations of `s.lastStop` are allowed. -/
theorem glastStop_ops (s : Gui.Session) : s.lastStop.AllOps (P n) := by
  unfold Gui.Session.lastStop; all_ops [lastStop_ops]
/-- The operations of `s.withOutline` are allowed. -/
theorem withOutline_ops (s : Gui.Session) (d) : (s.withOutline d).AllOps (P n) := by
  unfold Gui.Session.withOutline; all_ops [submit_ops, collect_ops]

/-- The operations of `s.news` are allowed. -/
theorem news_ops (s : Gui.Session) : s.news.AllOps (P n) := by
  unfold Gui.Session.news; all_ops [glastStop_ops, collect_ops, withOutline_ops]
/-- The operations of `s.work` are allowed. -/
theorem work_ops (s : Gui.Session) (f) : (s.work f).AllOps (P (n + 2)) := by
  unfold Gui.Session.work
  all_ops [submit_ops, withOpen_ops, glastStop_ops, collect_ops, withOutline_ops, setDocument_ops, setPreview_ops, cancel_ops, raise_ops, news_ops]
/-- The operations of `s.shutdown` are allowed. -/
theorem gshutdown_ops (s : Gui.Session) : s.shutdown.AllOps (P n) := by
  unfold Gui.Session.shutdown; all_ops [wshutdown_ops]
/-- The operations of `s.check` are allowed. -/
theorem check_ops (s : Gui.Session) (m) : (s.check m).AllOps (P n) := by
  unfold Gui.Session.check; all_ops [collect_ops, withOutline_ops]

/-- The operations of `s.park` are allowed. -/
theorem park_ops (s : Gui.Session) (id) : (s.park id).AllOps (P n) := by unfold Gui.Session.park; all_ops
/-- The operations of `s.arrived` are allowed. -/
theorem arrived_ops (s : Gui.Session) : s.arrived.AllOps (P n) := by
  unfold Gui.Session.arrived; all_ops [news_ops]
end

open LeanPdf.Shell.Gui LeanPdf.Shell.App

/-- The operations of `d.run` are allowed. -/
theorem run_ops' (d : Exec.Desk) {p : App FileReply} (h : p.AllOps (Within asks allow n)) :
    (d.run p).AllOps (Within asks allow (n + 1)) := by unfold Exec.Desk.run; all_ops
/-- The operations of `d.inTurn` are allowed. -/
theorem inTurn_ops (d : Exec.Desk) {p : App ChooserReply} (h : p.AllOps (Within asks allow n)) :
    (d.inTurn p).AllOps (Within asks allow (n + 1)) := by unfold Exec.Desk.inTurn; all_ops
/-- The operations of `d.collect` are allowed. -/
theorem dcollect_ops (d : Exec.Desk) : d.collect.AllOps (Within asks allow n) := by unfold Exec.Desk.collect; all_ops
/-- The operations of `Exec.read` are allowed. -/
theorem read_ops (g c) : (Exec.read g c).AllOps (Within asks allow n) := by unfold Exec.read; all_ops
/-- The operations of `Exec.look` are allowed. -/
theorem look_ops (p) : (Exec.look p).AllOps (Within asks allow n) := by unfold Exec.look; all_ops
/-- The operations of `Save.diskStateApp` are allowed. -/
theorem disk_ops (o g) : (Save.diskStateApp o g).AllOps (Within asks allow n) := by unfold Save.diskStateApp; all_ops
/-- The operations of `Save.seedApp` are allowed. -/
theorem seed_ops (e) : (Save.seedApp e).AllOps (Within asks allow n) := by unfold Save.seedApp; all_ops
/-- The operations of `Exec.prepare` are allowed. -/
theorem prepare_ops (e t) : (Exec.prepare e t).AllOps (Within asks allow n) := by
  unfold Exec.prepare Exec.date; all_ops [seed_ops]
/-- The operations of `Exec.write` are allowed. -/
theorem write_ops (g b f) : (Exec.write g b f).AllOps (Within asks allow n) := by
  unfold Exec.write Save.writeAtomicApp; all_ops [disk_ops]
/-- The operations of `Exec.file` are allowed. -/
theorem file_ops (d f) : (Exec.file d f).AllOps (Within asks allow (n + 2)) := by
  unfold Exec.file
  all_ops [dcollect_ops, run_ops', read_ops, look_ops, disk_ops, prepare_ops, write_ops, strictCheck_ops]
/-- The operations of `Exec.startFolder` are allowed. -/
theorem folder_ops (w s d) : (Exec.startFolder w s d).AllOps (Within asks allow n) := by
  unfold Exec.startFolder; cases d <;> dsimp only [Option.elim] <;> all_ops
/-- The operations of `Exec.list` are allowed. -/
theorem list_ops (k p) : (Exec.list k p).AllOps (Within asks allow n) := by unfold Exec.list; all_ops
/-- The operations of `Exec.begin` are allowed. -/
theorem begin_ops (k w s d) : (Exec.begin k w s d).AllOps (Within asks allow n) := by
  unfold Exec.begin; all_ops [folder_ops, list_ops]
/-- An operation of the chooser whose error goes to the chooser. -/
theorem forChooser_ops (k p) {q : App ChooserReply} (h : q.AllOps (Within asks allow n)) :
    (Exec.forChooser k p q).AllOps (Within asks allow n) := by unfold Exec.forChooser; all_ops
/-- The operations of `Exec.tell` are allowed. -/
theorem tell_ops {a} (h : allow a) : (Exec.tell a).AllOps (Within asks allow n) := by
  exact ⟨ops_answer h, fun _ => trivial⟩
/-- The operations of `Exec.log` are allowed. -/
theorem log_ops (f) : (Exec.log f).AllOps (Within asks allow n) := by unfold Exec.log; all_ops

/-- The answer to the monitor that an effect stands for. -/
def tells : Fx → Option WindowAnswer
  | .chooser (.answer a) => some a
  | .link (.openUri u) => some (.link u)
  | _ => none

/-- The operations of `Exec.chooser` are allowed. -/
theorem chooser_ops (d f) (h : ∀ a, f = .answer a → allow a) : (Exec.chooser d f).AllOps (Within asks allow (n + 1)) := by
  unfold Exec.chooser
  all_ops [inTurn_ops, forChooser_ops, begin_ops, list_ops]
  exact tell_ops (h _ rfl)
/-- The operations of `Exec.link` are allowed. -/
theorem link_ops (d f) (h : ∀ u, f = .openUri u → allow (.link u)) : (Exec.link d f).AllOps (Within asks allow (n + 1)) := by
  unfold Exec.link
  all_ops
  exact tell_ops (h _ rfl)

/-- What the terminal is told is allowed. -/
theorem complain_ops (w e) : (complain w e).AllOps (Within asks allow n) := by unfold complain; all_ops
/-- The guard against errors adds only a line on the terminal. -/
theorem effect_guard {s : Gui.Session} {f : Fx} (h : (s.carry f).AllOps (Within asks allow n)) :
    (s.effect f).AllOps (Within asks allow n) := by
  unfold Gui.Session.effect; all_ops [complain_ops]

/-- **The handler of an effect states only the answer that the effect stands for.** -/
theorem effect_ops (s : Gui.Session) (f : Fx) (h : ∀ a, tells f = some a → allow a) :
    (s.effect f).AllOps (Within asks allow (n + 2)) := by
  refine effect_guard ?_
  cases f with
  | work f => exact work_ops s f
  | file f => exact file_ops _ f
  | chooser f => exact chooser_ops _ f fun a ha => h a (by subst ha; rfl)
  | link f => exact link_ops _ f fun u hu => h _ (by subst hu; rfl)
  | log f => exact log_ops f

/-! ### The window and the whole program -/

section
variable {μ ε ρ : Type}

/-- What the handlers do consists of allowed operations. -/
structure Allowed (asks : Prop) (allow : WindowAnswer → Prop) (n : Nat) (h : Host.Handlers μ ε ρ) : Prop where
  /-- An effect. -/
  effect : ∀ e, (h.effect e).AllOps (Within asks allow n)
  /-- A look at a task. -/
  check : ∀ m, (h.check m).AllOps (Within asks allow n)
  /-- The note of a late answer. -/
  park : ∀ id, (h.park id).AllOps (Within asks allow n)
  /-- A late answer. -/
  arrived : h.arrived.AllOps (Within asks allow n)

/-- A request of the host, when effects and checks are allowed. -/
theorem perform_ops {h : Host.Handlers μ ε ρ} (ha : Allowed asks allow n h)
    (r : Host.Req μ ε) : (r.perform h).AllOps (Within asks allow n) := by
  cases r <;> first
    | exact ha.effect _
    | exact ha.check _
    | exact ha.arrived
    | (unfold Host.Req.perform; all_ops [ha.effect, ha.park])
    | exact ops_op rfl

/-- A tree of requests of the host. -/
theorem tree_ops {h : Host.Handlers μ ε ρ} (ha : Allowed asks allow n h)
    {α : Type} (t : Host.Tree μ ε ρ α) :
    (t.toApp h).AllOps (Within asks allow n) := by
  induction t with
  | pure a => trivial
  | ask r k ih => exact ⟨⟨⟨perform_ops ha r, fun _ => trivial⟩, fun _ => trivial⟩, ih⟩

/-- A program of the host. -/
theorem host_ops {h : Host.Handlers μ ε ρ} (ha : Allowed asks allow n h)
    {S α : Type} (s : S) (x : Host.Host μ ε ρ S α) :
    (Host.Host.toApp h s x).AllOps (Within asks allow n) := by
  refine ⟨tree_ops ha _, fun r => ?_⟩
  dsimp only
  split <;> trivial
end

/-- A window that adds nothing to what the handlers do but the operations of `Within`. -/
def Plain (host : WindowHost) : Prop :=
  ∀ (asks : Prop) (allow : WindowAnswer → Prop) (n : Nat) fonts (h : Host.Handlers Msg Fx Reply) prog config,
    Allowed asks allow n h →
    (host fonts h prog config).AllOps (Within asks allow n)

/-- The host for X11 adds only operations that are allowed. -/
theorem x11_plain : Plain x11Host := fun _ _ _ _ _ _ _ ha => ⟨host_ops ha _ _, fun _ => trivial⟩

/-- The host for macOS adds only operations that are allowed. -/
theorem mac_plain : Plain macHost := fun _ _ _ _ _ _ _ ha => by
  refine ⟨?_, fun _ => trivial⟩
  unfold Host.runMac
  split
  · trivial
  · exact host_ops ha _ _

/-- The host for Windows adds only operations that are allowed. -/
theorem win_plain : Plain winHost := fun _ _ _ _ _ _ _ ha => by
  refine ⟨?_, fun _ => trivial⟩
  unfold Host.runWin
  split
  · trivial
  · exact host_ops ha _ _

/-- The host of each system adds only operations that are allowed. -/
theorem system_plain : ∀ system : LeanPdfSpec.System, Plain system.host
  | .linux => x11_plain
  | .macOS => mac_plain
  | .windows => win_plain

/-- The operations of `startWorker` are allowed. -/
theorem workerStart_ops {P : Nat → OpPred} [ForWorker P] : startWorker.AllOps (P (n + 2)) := by
  unfold startWorker; all_ops [start_ops]
/-- The operations of `readFile` are allowed. -/
theorem gread_ops (f) : (readFile f).AllOps (Within asks allow n) := by unfold readFile; all_ops
/-- The operations of `Chrome.readFonts` are allowed. -/
theorem fonts_ops {P : Nat → OpPred} [ForWorker P] (l) : (Chrome.readFonts l).AllOps (P n) := by unfold Chrome.readFonts; all_ops
/-- The operations of `startSize` are allowed. -/
theorem size_ops {P : Nat → OpPred} [ForWorker P] (p w) : (startSize p w).AllOps (P n) := by unfold startSize; all_ops
/-- The operations of `Exec.Desk.new` are allowed. -/
theorem desk_ops {P : Nat → OpPred} [ForWorker P] (w a b p) : (Exec.Desk.new w a b p).AllOps (P n) := by unfold Exec.Desk.new; all_ops
/-- The viewer asks about an emulator only if its setup says so. -/
theorem emulated_ops {asks : Prop} (h : asks) : (App.perform .x64Emulated).AllOps (Within asks allow n) := by
  change Within asks allow n Bool .x64Emulated
  cases n <;> exact h
/-- The operations of `Gui.start` are allowed. -/
theorem gstart_ops (args setup) : (Gui.start args setup).AllOps (Within (setup.asksEmulation = true) allow (n + 2)) := by
  unfold Gui.start
  all_ops [workerStart_ops, gread_ops, fonts_ops, size_ops, desk_ops, setDocument_ops, submit_ops]
  all_goals exact emulated_ops ‹_›
/-- `App.exit` is allowed. -/
theorem exit_ops {α : Type} (c) : (App.exit c : App α).AllOps (Within asks allow n) :=
  (App.allOps_exit c).2 (ops_op (o := Op.exit c) rfl)

/-- **Every operation of the viewer**, those of its tasks included. -/
theorem main_ops (fonts args setup) {host : WindowHost} (hh : Plain host) :
    (Gui.main fonts args setup host).AllOps (Within (setup.asksEmulation = true) (fun _ => True) (n + 2)) := by
  have ha (s : Gui.Session) : Allowed (setup.asksEmulation = true) (fun _ => True) (n + 2) s.handlers :=
    ⟨fun e => effect_ops s e fun _ _ => trivial, fun m => by dsimp only [Gui.Session.handlers]; all_ops [check_ops, complain_ops],
      fun id => by dsimp only [Gui.Session.handlers]; all_ops [park_ops, complain_ops],
      by dsimp only [Gui.Session.handlers]; all_ops [arrived_ops, complain_ops]⟩
  unfold Gui.main Ready.show
  all_ops [gstart_ops, gshutdown_ops, exit_ops]
  exact hh _ _ _ _ _ _ _ (ha _)

/-- What the monitor sees of the viewer. -/
theorem main_trace (fonts args setup) {host : WindowHost} (hh : Plain host) {mc : MonitorConfig}
    {c : Effect.Config} (hr : App.Reach mc (Gui.main fonts args setup host) c) :
    ∀ e ∈ c.trace, e.OpSat fun β o => ToolkitOp β o ∨ OwnOp β o ∨ EmulatorOp (setup.asksEmulation = true) β o := by
  intro e he
  have h := (App.reach_allOps (Within.closed 2) (main_ops (n := 0) fonts args setup hh) hr).2.2 e he
  cases e <;> first
    | exact Within.own _ h
    | exact h

end LeanPdf.Shell.Gui.Proof
