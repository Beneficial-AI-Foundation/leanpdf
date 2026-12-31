import LeanPdf.Shell.Effect
import Std.Data.TreeSet.Lemmas

/-!
# The monitor as the interpreter holds it (task 29.23a)

Plan.md §6 "Phase 17 — Capability theorems"; ledger row 29.23a.

`Effect.Monitor` is the model that the capability theorems speak about: plain lists in the order of
the trace. Run as it stands it is slow in a long session, because `Monitor.after` copies each list to
add at its end and `Policy.check` walks the grants and paths one by one: a drop of `n` files cost
time in `n²`, and so did `n` writes of the inspector into its output folder.

`Live` holds the same state for the interpreter (`LeanPdf.Shell.Run`): the lists newest first, so
that adding does not copy, and two search trees beside them for the look-ups. The trees carry a proof
that they answer as the lists do, so no `Live` can disagree with its lists. `Live.mon` is the model
state it stands for, and three theorems say that the interpreter's monitor **is** the model's:

* `Live.mon_init`: it starts as `Monitor.init`;
* `Live.mon_after`: after an event it is `Monitor.after`;
* `Live.check_eq`: its verdict is `Policy.check`, the words of a refusal included.

Trees and not hash tables: file names come from outside, and a tree has no bad case for names chosen
to collide. A tree is also never copied when something else still holds the old state.

What still depends on the past, and why that is fine: `Live.log` lists the whole log for the
files-touched panel, which shows all of it; a write that no grant of its own covers looks through the
command-line output folders (`outputs`; the inspector mints one a run); the output paths read from
the environment and the unused confirmations of web addresses are kept as in the model (at most a
few: the viewer opens an address right after its confirmation), and so are the home folders read from
the environment, the display connections (one a run) and the open file chooser of the lean-gtk viewer. The chooser keeps
what its own listings showed, until it closes.
-/

namespace LeanPdf.Shell.Effect

/-- A number for each source, for the order of grants. -/
def Source.tag : Source → Nat
  | .openDialog => 0
  | .saveDialog => 1
  | .confirmed => 2
  | .cli => 3
  | .cliOutput => 4
  | .drop => 5
  | .handed => 6

/-- Different sources have different numbers. -/
theorem Source.tag_inj {a b : Source} (h : a.tag = b.tag) : a = b := by
  cases a <;> cases b <;> simp_all [Source.tag]

/-- The order of grants: by path, then by source. -/
def Grant.cmp : Grant → Grant → Ordering :=
  compareLex (compareOn (·.path)) (compareOn fun g => g.source.tag)

instance : Std.TransCmp Grant.cmp := inferInstanceAs (Std.TransCmp (compareLex _ _))

/-- Only equal grants compare equal. -/
theorem Grant.cmp_eq {a b : Grant} : Grant.cmp a b = .eq ↔ a = b := by
  constructor
  · intro h
    simp only [Grant.cmp, compareLex, Ordering.then_eq_eq, compareOn, Std.compare_eq_iff_eq] at h
    cases a; cases b
    simp only at h
    rw [h.1, Source.tag_inj h.2]
  · rintro rfl
    exact Std.ReflCmp.compare_self

/-- Adds the elements of a list to a set. -/
def addAll {α : Type} {cmp : α → α → Ordering} (s : Std.TreeSet α cmp) (l : List α) :
    Std.TreeSet α cmp :=
  l.foldl (·.insert ·) s

/-- **Adding to the list and to the set keeps them in step**: a set that answers as `l` does answers,
after `addAll new`, as `l` with `new` put in front. -/
theorem contains_addAll {α : Type} [BEq α] [LawfulBEq α] {cmp : α → α → Ordering} [Std.TransCmp cmp]
    (hc : ∀ a b, cmp a b = .eq ↔ a = b) {s : Std.TreeSet α cmp} {l : List α}
    (h : ∀ a, s.contains a = l.contains a) (new : List α) (a : α) :
    (addAll s new).contains a = (new.reverse ++ l).contains a := by
  induction new generalizing s l with
  | nil => simpa [addAll] using h a
  | cons x xs ih =>
    rw [addAll, List.foldl_cons, ← addAll, ih (l := x :: l), List.reverse_cons, List.append_assoc]
    · rfl
    · intro b
      rw [Std.TreeSet.contains_insert, h b, Bool.eq_iff_iff]
      simp [hc, @eq_comm _ x b]

/-- **The monitor state of the interpreter.** The fields named `…Rev` are the lists of `Monitor`
newest first. -/
structure Live where
  /-- `Monitor.cfg`. -/
  cfg : MonitorConfig
  /-- `Monitor.grants`, newest first. -/
  grantsRev : List Grant := []
  /-- The grants, for look-ups. -/
  grantSet : Std.TreeSet Grant Grant.cmp := ∅
  /-- The set of grants answers as the list. -/
  grants_ok : ∀ g, grantSet.contains g = grantsRev.contains g := by simp
  /-- The command-line output grants (`Monitor.canWrite`), newest first. -/
  outputs : List Grant := []
  /-- They are those of the list. -/
  outputs_ok : outputs = grantsRev.filter (·.source == .cliOutput) := by rfl
  /-- `Monitor.metaPaths`, newest first. -/
  metaRev : List String := []
  /-- The paths metadata queries may name, for look-ups. -/
  metaSet : Std.TreeSet String := ∅
  /-- The set of paths answers as the list. -/
  meta_ok : ∀ p, metaSet.contains p = metaRev.contains p := by simp
  /-- `Monitor.envOutputs`. -/
  envOutputs : List String := []
  /-- `Monitor.startup`. -/
  startup : Bool := true
  /-- `Monitor.log`, newest first. -/
  logRev : List FileEntry := []
  /-- `Monitor.refusals`. -/
  refusals : Nat := 0
  /-- `Monitor.uris`. -/
  uris : List String := []
  /-- `Monitor.homes`. -/
  homes : List String := []
  /-- `Monitor.displays`. -/
  displays : List DisplayId := []
  /-- `Monitor.chooser`. -/
  chooser : Option Chooser := none

/-- The initial state. -/
def Live.init (cfg : MonitorConfig) : Live := { cfg }

/-- The files-touched log, in order. -/
def Live.log (l : Live) : List FileEntry := l.logRev.reverse

/-- **The model state that `l` stands for.** -/
def Live.mon (l : Live) : Monitor :=
  { cfg := l.cfg, grants := l.grantsRev.reverse, metaPaths := l.metaRev.reverse
    envOutputs := l.envOutputs, startup := l.startup, log := l.log, refusals := l.refusals
    uris := l.uris, homes := l.homes, displays := l.displays, chooser := l.chooser }

/-- **The state after an event**, in time that does not depend on how many came before (`log n` for
the look-up trees). -/
def Live.after (l : Live) (e : Event) : Live :=
  { cfg := l.cfg
    grantsRev := e.mints.reverse ++ l.grantsRev
    grantSet := addAll l.grantSet e.mints
    grants_ok := contains_addAll (fun _ _ => Grant.cmp_eq) l.grants_ok _
    outputs := e.mints.reverse.filter (·.source == .cliOutput) ++ l.outputs
    outputs_ok := by rw [l.outputs_ok, List.filter_append]
    metaRev := e.metaNames.reverse ++ l.metaRev
    metaSet := addAll l.metaSet e.metaNames
    meta_ok := contains_addAll (fun _ _ => Std.compare_eq_iff_eq) l.meta_ok _
    envOutputs := l.envOutputs ++ e.envOutputs
    startup := l.startup && !e.endsStartup
    logRev := e.files.reverse ++ l.logRev
    refusals := l.refusals + e.refusals
    uris := e.urisAfter l.uris
    homes := l.homes ++ e.homes
    displays := l.displays ++ e.displays
    chooser := e.chooserAfter l.chooser }

/-- The model state without the lists that grow with the session: all that the rules other than
those of grants and paths look at. -/
def Live.rest (l : Live) : Monitor :=
  { cfg := l.cfg, envOutputs := l.envOutputs, startup := l.startup, uris := l.uris
    homes := l.homes, displays := l.displays, chooser := l.chooser }

/-- `Monitor.canWrite` by look-up. -/
def Live.canWrite (l : Live) (g : Grant) : Bool :=
  (l.grantSet.contains g && g.writable) || l.outputs.any fun d => isChildPath d.path g.path

/-- `Policy.rule` by look-up. The rules that name no grant and no path are those of `Policy.rule`
itself. -/
def Live.rule (l : Live) {α : Type} (o : Op α) : Decision :=
  match o with
  | .readFile g .. => .need (l.grantSet.contains g) s!"read of {g.path}: no grant"
  | .writeFile g _ | .writeFileAtomic g .. | .createDirAll g =>
    .need (l.canWrite g) s!"write of {g.path}: no writable grant"
  | .query _ p => .need (l.metaSet.contains p) s!"query of {p}: not a granted path"
  | .askChoice _ (some t) => .need (l.grantSet.contains t) s!"confirm of {t.path}: no grant"
  | .chooserBegin _ start =>
    .need (l.metaSet.contains start || l.homes.contains start)
      s!"chooser at {start}: not a known folder"
  | .windowAnswer (.overwrite g) =>
    .need (l.grantSet.contains g) s!"answer {(WindowAnswer.overwrite g).label}: not offered"
  | o => Policy.rule l.rest o

/-- **The verdict of the monitor** (`Policy.check`) by look-up. -/
def Live.check (l : Live) {α : Type} (o : Op α) : Decision :=
  if o.fits l.cfg.toolkit then l.rule o else .refuse Policy.wrongToolkit

/-- The interpreter's monitor starts as the model's. -/
theorem Live.mon_init (cfg : MonitorConfig) : (Live.init cfg).mon = Monitor.init cfg := rfl

/-- **After every event the interpreter's monitor is the model's.** -/
theorem Live.mon_after (l : Live) (e : Event) : (l.after e).mon = l.mon.after e := by
  simp [Live.mon, Live.after, Live.log, Monitor.after]

/-- A grant is found in the set exactly when the model has it. -/
theorem Live.grant_mem (l : Live) (g : Grant) : l.grantSet.contains g = l.mon.grants.contains g := by
  rw [l.grants_ok, Bool.eq_iff_iff]; simp [Live.mon]

/-- A path is found in the set exactly when the model has it. -/
theorem Live.meta_mem (l : Live) (p : String) :
    l.metaSet.contains p = l.mon.metaPaths.contains p := by
  rw [l.meta_ok, Bool.eq_iff_iff]; simp [Live.mon]

/-- The rule for writing is the model's. -/
theorem Live.canWrite_eq (l : Live) (g : Grant) : l.canWrite g = l.mon.canWrite g := by
  rw [Live.canWrite, Monitor.canWrite, l.grant_mem, l.outputs_ok, List.any_filter]
  simp [Live.mon]

/-- The rules by look-up are the model's. -/
theorem Live.rule_eq (l : Live) {α : Type} (o : Op α) : l.rule o = Policy.rule l.mon o := by
  cases o
  case askChoice spec t => cases t <;> simp [Live.rule, Policy.rule, l.grant_mem]
  case chooserBegin sv start =>
    simp only [Live.rule, Policy.rule, Monitor.mayStartChooser, l.meta_mem]; rfl
  case windowAnswer a =>
    cases a
    case overwrite g => simp only [Live.rule, Policy.rule, Monitor.mayAnswer, l.grant_mem]
    all_goals rfl
  all_goals first
    | rfl
    | simp only [Live.rule, Policy.rule, Monitor.canRead, l.grant_mem, l.canWrite_eq, l.meta_mem]

/-- **The interpreter's monitor allows and refuses exactly what `Policy.check` does**, with the same
words. -/
theorem Live.check_eq (l : Live) {α : Type} (o : Op α) : l.check o = Policy.check l.mon o := by
  rw [Live.check, Policy.check, l.rule_eq]; rfl

/-- **Over a whole trace**: the interpreter's monitor after the events `tr` is the model's, so what
the theorems of `Effect` say of the monitor of a reachable configuration (`reach_inv`) holds of it,
the files-touched log (`filesTouched_eq_fsOps`) included. -/
theorem Live.mon_foldl (cfg : MonitorConfig) (tr : List Event) :
    (tr.foldl Live.after (Live.init cfg)).mon = tr.foldl Monitor.after (Monitor.init cfg) := by
  suffices ∀ l : Live, (tr.foldl Live.after l).mon = tr.foldl Monitor.after l.mon from this _
  induction tr with
  | nil => exact fun _ => rfl
  | cons e es ih => intro l; rw [List.foldl_cons, List.foldl_cons, ih, l.mon_after]

end LeanPdf.Shell.Effect
