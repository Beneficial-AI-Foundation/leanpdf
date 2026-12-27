import Lean

/-!
# Axiom audit by rule (task 18.3; Plan.md §6 "Phase 18", issue #43)

Every declaration of the project must depend only on the three standard axioms `propext`,
`Classical.choice` and `Quot.sound` (CLAUDE.md, Plan.md §3). `SRC/LEAN/TOOLS/axioms.lean` checks this
with `#print axioms` for a hand-kept list of named top-level theorems; a theorem missing from
that list was never audited. This script audits **by rule** instead: it imports every module of
the project, walks the built environment, and checks **every constant** declared in a project
module.

Run from the repository root after the modules are built:

    lake env lean --run SRC/LEAN/TOOLS/axiom-audit.lean                 # audit the project
    lake env lean --run SRC/LEAN/TOOLS/axiom-audit.lean --list-modules  # the modules it imports

`SRC/TOOLS/check-hygiene.sh` builds the listed modules' `.olean`s (`lake build +M …`), runs the
audit, then the planted fixtures (`SRC/TOOLS/fixtures/axiom-audit/run.sh`). Exit code 0 = clean,
1 = violation (or nothing audited), 2 = usage error or a module that cannot be imported.

## What is audited

* **Modules.** Every module whose name starts with `LeanPdf`, `LeanPdfSpec` or `LeanPdfProof`
  (string prefixes; task 19.2a), or with `MODELS`, `SPECS_FOR_HUMANS` or `SECONDARY_SPECS` (the
  SPECS modules named by folder, ledger Decisions 19.3 wave 82; task 19.3a) or `GTK_SPECS_FOR_HUMANS` (task 30.19): every `.lean` file under the three libraries' source
  directories `SRC/LEAN/CODE` (`LeanPdf.lean` and `LeanPdf/**`: the libraries `LeanPdf`,
  `LeanPdfApp`, `LeanPdfCore`, `LeanPdfFfi`, plus modules only the executables import),
  `SRC/LEAN/SPECS` (`LeanPdfSpec`) and `SRC/LEAN/PROOFS` (`LeanPdfProof`, incl. the former
  `LeanPdf/Spec/` files), and the executables' root modules
  `SRC/LEAN/APPS/LeanPdf*.lean` (`LeanPdfViewer`, `LeanPdfWorker`, `LeanPdfInspect`, …). The import
  list is discovered from the source tree, not kept by hand, so a new file is audited without
  an edit here; every module of the imported environment whose name has the prefix is
  audited too, and a source module that was not audited fails the run. The executables'
  roots each declare `main`, so they cannot share one environment: the library modules are
  imported together and each root in an environment of its own (each module is audited once,
  in the first environment that contains it). Stale `.olean`s are not detected here:
  `check-hygiene.sh` runs `lake build +M` for every listed module first.
* **The lean-gtk viewer** (task 30.9, ledger Decision D30 (11)). The modules that import `LeanGtk` can
  be built only with the build option `gtk`. They are named one by one in `gtkModules`, and in a build
  without the option (no `lean-gtk` in `LEAN_PATH`) exactly these are left out, with a line that names
  them; with the option they are audited like all others. The list must be exact in both builds: a
  source file that imports `LeanGtk` or a listed module and is not listed fails the run, and so does a
  listed module that has no file or imports neither (`gtkFaults`).
* **Count.** "audited theorems" are the theorems found by walking the environment's constant
  table; "environment theorems" are the distinct theorem names in the modules' own
  declaration lists (`ModuleData.constants`), enumerated independently. They must be equal,
  and every name of the second set must be in the first.
  A theorem that a project module declares under a name that another module holds in the environment (an equation
  lemma of a library function, realised twice) is audited as the project module has it, and named (task 30.19).
* **Declarations.** Every constant whose declaring module (`Environment.getModuleIdxFor?`) is
  one of those modules, of every kind: theorems (`ConstantInfo.thmInfo`), definitions
  (including `Prop`-valued definitions and instances, `decide`/`native_decide` auxiliaries and
  other compiler-generated `_private`/`match_`/`proof_`/`eq_` constants), opaques (incl.
  `partial def`s), inductives, constructors, recursors and any `axiom` itself. Nothing is
  excluded. The headline count is the theorems: "audited theorems = environment theorems"
  is printed so the two can be compared; the other kinds are counted alongside.
* **Rule.** The axioms a constant depends on are collected by the algorithm of
  `Lean.CollectAxioms.collect` (behind `#print axioms`), walking types and
  values transitively through every module, **including** imported library code, with one
  shared cache (restated below: Lean's is module-private in v4.36). It does **not** read the
  precomputed per-module axiom tables stored in the `.olean`s, so the answer is recomputed
  from the kernel terms rather than read back from data the compiler wrote. A constant whose
  set contains anything other than `propext`, `Classical.choice`, `Quot.sound` is a
  violation (e.g. `sorryAx`; the `…._native.native_decide.ax_…` axiom that `native_decide`
  adds in v4.36, older versions' `Lean.ofReduceBool`; a project `axiom`; an axiom of a
  dependency reached through its lemmas).

What the audit cannot see: code substituted at run time (`@[implemented_by]`, `@[extern]`) is
not part of the kernel term, so it has no axioms to find; those are the hygiene source scan's
and the capability scan's business.

## Options

    --prefix P       project module-name prefix (string; repeatable; default `LeanPdf`,
                     `LeanPdfSpec`, `LeanPdfProof`, `MODELS`, `SPECS_FOR_HUMANS`,
                     `SECONDARY_SPECS`, `GTK_SPECS_FOR_HUMANS`)
    --module M       import M (repeatable; replaces discovery from the source tree)
    --search DIR     prepend DIR to the `.olean` search path
    --list-modules   print the discovered modules, one per line, and exit
    --root R         audit the program's root module R alone (the audit starts itself so for each program:
                     `importModules` keeps its memory, about 1 GB, until the process ends)
    --verbose        print the axiom histogram per declaration kind

The planted fixtures (`SRC/LEAN/TOOLS/fixtures/axiom-audit/`, run by
`SRC/TOOLS/fixtures/axiom-audit/run.sh`) use `--prefix`/`--module`/`--search`.
This file is outside the library and is never imported.
-/

open Lean

namespace AxiomAudit

/-- The axioms every project declaration may depend on (Plan.md §3). -/
def allowedAxioms : List Name := [``propext, ``Classical.choice, ``Quot.sound]

/-- Command-line options. -/
structure Opts where
  prefixes : List String := []
  modules : List Name := []
  /-- One program's root: only what it declares itself; the rest is audited without `--root`. -/
  root : Option Name := none
  search : List System.FilePath := []
  listModules : Bool := false
  verbose : Bool := false

/-- Parse the command line. -/
def parseArgs : List String → Opts → Except String Opts
  | [], o => .ok o
  | "--prefix" :: p :: r, o => parseArgs r { o with prefixes := o.prefixes ++ [p] }
  | "--module" :: m :: r, o => parseArgs r { o with modules := o.modules ++ [m.toName] }
  | "--root" :: m :: r, o => parseArgs r { o with root := some m.toName }
  | "--search" :: d :: r, o => parseArgs r { o with search := o.search ++ [(d : System.FilePath)] }
  | "--list-modules" :: r, o => parseArgs r { o with listModules := true }
  | "--verbose" :: r, o => parseArgs r { o with verbose := true }
  | a :: _, _ => .error s!"unknown argument {a}"

/-- The module name of a source file `rel` (relative to its source directory, `.lean`). -/
def moduleOfPath (rel : System.FilePath) : Name :=
  (rel.withExtension "").components.foldl (fun n c => Name.str n c) .anonymous

/-- The libraries' source directories (task 19.2a): CODE, SPECS, PROOFS. -/
def libSrcDirs : List System.FilePath := ["SRC/LEAN/CODE", "SRC/LEAN/SPECS", "SRC/LEAN/PROOFS"]

/-- The executables' source directory (srcDir of every `lean_exe` with a `LeanPdf*` root). -/
def appsDir : System.FilePath := "SRC/LEAN/APPS"

/-- The executables' root modules from the source tree (run from the repository root):
`SRC/LEAN/APPS/LeanPdf*.lean`. -/
def discoverRoots : IO (Array Name) := do
  let mut ms : Array Name := #[]
  if ← appsDir.isDir then
    for e in ← appsDir.readDir do
      if e.fileName.startsWith "LeanPdf" && e.fileName.endsWith ".lean" then
        ms := ms.push (moduleOfPath e.fileName)
  return ms

/-- The project's modules from the source tree (run from the repository root): every `.lean`
file under `libSrcDirs` (module name = path inside its source directory) and the executables'
roots (`discoverRoots`). Sorted. -/
def discoverModules : IO (Array Name) := do
  let mut ms : Array Name := #[]
  for d in libSrcDirs do
    if ← d.isDir then
      for f in ← d.walkDir do
        if f.extension == some "lean" then
          let some rel := f.toString.dropPrefix? (d.toString ++ "/") | continue
          ms := ms.push (moduleOfPath rel.toString)
  ms := ms ++ (← discoverRoots)
  return ms.qsort (·.toString < ·.toString)

/-! ## The modules that need the build option `gtk` (task 30.9) -/

/-- The project modules that import `LeanGtk`, directly or through each other: they exist only in a
build with `-Kgtk=true` (the `gtk` part of `lakefile.lean`). -/
def gtkModules : List Name := [
  `LeanPdf.Shell.Gui.Base, `LeanPdf.Shell.Gui.Canvas, `LeanPdf.Shell.Gui.Canvas.Bars,
  `LeanPdf.Shell.Gui.Canvas.Draw, `LeanPdf.Shell.Gui.Canvas.Layout,
  `LeanPdf.Shell.Gui.Canvas.Pictures, `LeanPdf.Shell.Gui.Canvas.State, `LeanPdf.Shell.Gui.Chrome,
  `LeanPdf.Shell.Gui.Chrome.Bars, `LeanPdf.Shell.Gui.Chrome.Colours, `LeanPdf.Shell.Gui.Chrome.Fonts,
  `LeanPdf.Shell.Gui.Chrome.Icons, `LeanPdf.Shell.Gui.Chrome.Layout,
  `LeanPdf.Shell.Gui.Chrome.Look, `LeanPdf.Shell.Gui.Chrome.Menus, `LeanPdf.Shell.Gui.Chrome.Panels,
  `LeanPdf.Shell.Gui.Chrome.State, `LeanPdf.Shell.Gui.Chrome.Still, `LeanPdf.Shell.Gui.Chrome.System, `LeanPdf.Shell.Gui.Chrome.Words,
  `LeanPdf.Shell.Gui.Command, `LeanPdf.Shell.Gui.Edit,
  `LeanPdf.Shell.Gui.Edit.Change, `LeanPdf.Shell.Gui.Edit.Draw, `LeanPdf.Shell.Gui.Edit.Layout,
  `LeanPdf.Shell.Gui.Edit.Panels, `LeanPdf.Shell.Gui.Edit.Pointer, `LeanPdf.Shell.Gui.Edit.Preview,
  `LeanPdf.Shell.Gui.Edit.Sheet, `LeanPdf.Shell.Gui.Edit.State, `LeanPdf.Shell.Gui.Edit.Tools,
  `LeanPdf.Shell.Gui.Edit.Words,
  `LeanPdf.Shell.Gui.Exec.Work, `LeanPdf.Shell.Gui.Files, `LeanPdf.Shell.Gui.Files.Chooser,
  `LeanPdf.Shell.Gui.Files.Dialog, `LeanPdf.Shell.Gui.Files.Panel, `LeanPdf.Shell.Gui.Files.Save, `LeanPdf.Shell.Gui.Files.State,
  `LeanPdf.Shell.Gui.Host, `LeanPdf.Shell.Gui.HostMac, `LeanPdf.Shell.Gui.HostWin, `LeanPdf.Shell.Gui.Main, `LeanPdf.Shell.Gui.Model,
  `LeanPdf.Shell.Gui.Msg, `LeanPdf.Shell.Gui.OpenSettings, `LeanPdf.Shell.Gui.Overlay, `LeanPdf.Shell.Gui.Overlay.Draw,
  `LeanPdf.Shell.Gui.Overlay.Follow, `LeanPdf.Shell.Gui.Overlay.Search,
  `LeanPdf.Shell.Gui.Overlay.Selection, `LeanPdf.Shell.Gui.Overlay.State, `LeanPdf.Shell.Gui.Overlay.Text,
  `LeanPdf.Shell.Gui.Side, `LeanPdf.Shell.Gui.Side.Layout, `LeanPdf.Shell.Gui.Side.Panels,
  `LeanPdf.Shell.Gui.Shape, `LeanPdf.Shell.Gui.Side.State, `LeanPdf.Shell.Gui.Side.Thumbs, `LeanPdf.Shell.Gui.Stills,
  `LeanPdf.Shell.Gui.Test.Answers, `LeanPdf.Shell.Gui.Test.Cases.Dark, `LeanPdf.Shell.Gui.Test.Cases.Files, `LeanPdf.Shell.Gui.Test.Cases.RealFiles,
  `LeanPdf.Shell.Gui.Test.Cases.Marks, `LeanPdf.Shell.Gui.Test.Cases.Open,
  `LeanPdf.Shell.Gui.Test.Cases.Screen, `LeanPdf.Shell.Gui.Test.Cases.Select,
  `LeanPdf.Shell.Gui.Test.Cases.Settings, `LeanPdf.Shell.Gui.Test.Cases.Shape, `LeanPdf.Shell.Gui.Test.Cases.Side,
  `LeanPdf.Shell.Gui.Test.Cases.Text,
  `LeanPdf.Shell.Gui.Test.Cases.View, `LeanPdf.Shell.Gui.Test.Cases.Window,
  `LeanPdf.Shell.Gui.Test.Corpus, `LeanPdf.Shell.Gui.Test.Drive, `LeanPdf.Shell.Gui.Test.Main,
  `LeanPdf.Shell.Gui.Test.System, `LeanPdf.Shell.Gui.Test.Words,
  `LeanPdf.Shell.Gui.Update, `LeanPdf.Shell.Gui.View,
  `LeanPdf.Shell.Gui.Work, `LeanPdf.Shell.Gui.Work.State, `LeanPdfViewerGtk, `LeanPdfViewerGtkMac,
  `LeanPdfViewerGtkWin,
  `LeanPdfViewerGtkTest,
  `LeanPdfGtkSpec, `GTK_SPECS_FOR_HUMANS.«Privacy & Security».ChooserGrants,
  `GTK_SPECS_FOR_HUMANS.«Privacy & Security».FileRequests,
  `GTK_SPECS_FOR_HUMANS.«Privacy & Security».FilesPanel,
  `GTK_SPECS_FOR_HUMANS.«Privacy & Security».PrivilegedActions,
  `GTK_SPECS_FOR_HUMANS.«Privacy & Security».Systems,
  `GTK_SPECS_FOR_HUMANS.«Privacy & Security».ViewerEffects, `LeanPdfGtkProof, `LeanPdfGtkProof.Effects,
  `LeanPdfGtkProof.ForHumans.PrivacySecurity.ChooserGrants,
  `LeanPdfGtkProof.ForHumans.PrivacySecurity.FileRequests,
  `LeanPdfGtkProof.ForHumans.PrivacySecurity.FilesPanel,
  `LeanPdfGtkProof.ForHumans.PrivacySecurity.PrivilegedActions,
  `LeanPdfGtkProof.ForHumans.PrivacySecurity.ViewerEffects, `LeanPdfGtkProof.PolicyAreas,
  `LeanPdfGtkProof.PolicyBasic, `LeanPdfGtkProof.PolicyExec, `LeanPdfGtkProof.PolicyFiles, `LeanPdfGtkProof.PolicyRun,
  `LeanPdfGtkProof.Turns.Answers,
  `LeanPdfGtkProof.Turns.Bars, `LeanPdfGtkProof.Turns.Basic, `LeanPdfGtkProof.Turns.Canvas,
  `LeanPdfGtkProof.Turns.Chrome, `LeanPdfGtkProof.Turns.Edit, `LeanPdfGtkProof.Turns.Files,
  `LeanPdfGtkProof.Turns.Overlay, `LeanPdfGtkProof.Turns.Panel, `LeanPdfGtkProof.Turns.Whole,
  `LeanPdfGtkProof.Turns.Window, `LeanPdfGtkProof.Turns.WorkSide]

/-- Is the option on? The same test as in `SRC/TOOLS/check-hygiene.sh`. -/
def gtkOption : IO Bool :=
  return ((← IO.getEnv "LEAN_PATH").getD "").splitOn ":" |>.any fun d =>
    (d.splitOn "/").contains "lean-gtk"

/-- The source file of a discovered module. -/
def sourceOf (m : Name) : IO (Option System.FilePath) :=
  (libSrcDirs ++ [appsDir]).findSomeM? fun d => do
    let f := (m.components.foldl (fun p c => p / c.getString!) d).addExtension "lean"
    return if ← f.pathExists then some f else none

/-- The modules that the header of a source file imports, as Lean reads it. -/
def importsOf (file : System.FilePath) : IO (Array Name) := do
  let (imports, _, _) ← Elab.parseImports (← IO.FS.readFile file) file.toString
  return imports.map (·.module)

/-- What is wrong with `gtkModules` for the discovered modules `mods`. -/
def gtkFaults (mods : Array Name) : IO (Array String) := do
  let mut out : Array String := #[]
  for m in gtkModules do
    unless mods.contains m || mods.isEmpty do out := out.push s!"gtkModules names {m}, which has no source file"
  for m in mods do
    let some f ← sourceOf m | out := out.push s!"no source file found for {m}"
    let needs := (← importsOf f).filter fun i => (`LeanGtk).isPrefixOf i || gtkModules.contains i
    match gtkModules.contains m, needs[0]? with
    | false, some i => out := out.push s!"{m} imports {i}: name it in gtkModules (and in the gtk part \
        of lakefile.lean)"
    | true, none => out := out.push s!"gtkModules names {m}, which needs no lean-gtk"
    | _, _ => pure ()
  return out

/-- A short label for a constant's kind. -/
def kindOf : ConstantInfo → String
  | .thmInfo _ => "theorem"
  | .defnInfo _ => "def"
  | .opaqueInfo _ => "opaque"
  | .axiomInfo _ => "axiom"
  | .inductInfo _ => "inductive"
  | .ctorInfo _ => "constructor"
  | .recInfo _ => "recursor"
  | .quotInfo _ => "quot"

/-- Is module `m` a project module (its name starts with one of `prefixes`)? -/
def isProject (prefixes : List String) (m : Name) : Bool :=
  prefixes.any (m.toString.startsWith ·)

/-! ## The collector

`Lean.CollectAxioms.collect` (the algorithm behind `#print axioms`) is module-private in
v4.36, so it is restated here, with the same traversal: an axiom contributes itself and its
type's axioms; a definition, theorem or opaque its type and value; a constructor or recursor
its type; an inductive its type and its constructors; `Quot` primitives nothing. Results are
cached per constant across the whole run. A constant is marked with an empty set while it is
being visited (the cycle inductive ↔ constructors), as Lean does. Unlike `collectAxioms` it
never consults the per-module tables the compiler precomputes into the `.olean`s: every
answer is recomputed from the kernel terms. -/

/-- The collector's state: finished constants with their sorted axiom sets. -/
abbrev Cache := NameMap (Array Name)

/-- Insert every name of `axs` into `s`. -/
def insertAll (s : NameSet) (axs : Array Name) : NameSet := axs.foldl (·.insert ·) s

mutual
/-- The axioms of constant `c` (sorted), using and extending the cache. -/
partial def axiomsOf (env : Environment) (c : Name) : StateM Cache (Array Name) := do
  if let some axs := (← get).find? c then return axs
  modify (·.insert c #[])
  let s : NameSet ← match env.find? c with
    | some (.axiomInfo v) => pure ((← axiomsOfExpr env v.type).insert c)
    | some (.defnInfo v) => pure <| insertAll (← axiomsOfExpr env v.type) (← axiomsOfExpr env v.value).toArray
    | some (.thmInfo v) => pure <| insertAll (← axiomsOfExpr env v.type) (← axiomsOfExpr env v.value).toArray
    | some (.opaqueInfo v) => pure <| insertAll (← axiomsOfExpr env v.type) (← axiomsOfExpr env v.value).toArray
    | some (.quotInfo _) => pure {}
    | some (.ctorInfo v) => axiomsOfExpr env v.type
    | some (.recInfo v) => axiomsOfExpr env v.type
    | some (.inductInfo v) => do
      let mut s ← axiomsOfExpr env v.type
      for k in v.ctors do s := insertAll s (← axiomsOf env k)
      pure s
    | none => pure {}
  let r := s.toArray.qsort Name.lt
  modify (·.insert c r)
  return r

/-- The union of the axioms of the constants `e` mentions. -/
partial def axiomsOfExpr (env : Environment) (e : Expr) : StateM Cache NameSet :=
  e.getUsedConstants.foldlM (init := {}) fun s k => return insertAll s (← axiomsOf env k)
end

/-- One offending declaration. -/
structure Violation where
  const : Name
  module : Name
  kind : String
  axioms : Array Name

/-- The running totals over all import groups. -/
structure Tally where
  /-- Project modules audited so far (each is audited in the first group that contains it). -/
  done : NameSet := {}
  /-- Declarations audited, by kind. -/
  kinds : Std.HashMap String Nat := {}
  /-- Theorems audited (by name). -/
  audThms : NameSet := {}
  /-- Theorems declared in the audited modules, from the modules' own declaration lists
  (distinct names: an equation lemma such as `f.eq_1` is realised on demand and can be
  stored by two modules; the environment keeps the first). -/
  envThms : NameSet := {}
  /-- `kind: axioms` → count, for `--verbose`. -/
  hist : Std.HashMap String Nat := {}
  violations : Array Violation := #[]
  /-- Theorems of a project module that another module holds in the environment, and the project module. -/
  copies : Array (Name × Name) := #[]

/-- Audit one import group: import `mods` into a fresh environment and audit every constant
declared in a project module not audited by an earlier group. -/
def auditGroup (prefixes : List String) (mods : Array Name) (t : Tally) : IO Tally := do
  let env ← importModules (mods.map ({ module := · })) {} (loadExts := false)
  let modNames := env.header.moduleNames
  let fresh (m : Name) := isProject prefixes m && !t.done.contains m
  -- Every constant declared in a fresh project module (imported constants live in `map₁`).
  let decls : Array (Name × Name × ConstantInfo) := env.constants.map₁.fold (init := #[])
    fun acc n ci =>
      match env.getModuleIdxFor? n with
      | some i =>
        let m := modNames[i.toNat]!
        if fresh m then acc.push (n, m, ci) else acc
      | none => acc
  -- One shared cache per environment; no precomputed tables, see "The collector".
  let results : Array (Array Name) :=
    (decls.mapM fun (d : Name × Name × ConstantInfo) => axiomsOf env d.1).run' {}
  let mut t := t
  for (n, m, ci) in decls, axs in results do
    let k := kindOf ci
    t := { t with kinds := t.kinds.insert k (t.kinds.getD k 0 + 1) }
    if k == "theorem" then t := { t with audThms := t.audThms.insert n }
    let key := s!"{k}: {if axs.isEmpty then "none" else ", ".intercalate (axs.toList.map toString)}"
    t := { t with hist := t.hist.insert key (t.hist.getD key 0 + 1) }
    if axs.any (!allowedAxioms.contains ·) then
      let v : Violation := { const := n, module := m, kind := k, axioms := axs }
      t := { t with violations := t.violations.push v }
  -- A project module's own copy of a theorem whose name another module holds in this environment: an equation
  -- lemma of a library function that both have realised (task 30.19). The copy itself is audited.
  for m in modNames, d in env.header.moduleData do
    if fresh m then
      for c in d.constants do
        if kindOf c == "theorem" && !t.audThms.contains c.name then
          let value := (c.value? (allowOpaque := true)).getD c.type
          let own : StateM Cache NameSet := do
            return insertAll (← axiomsOfExpr env c.type) (← axiomsOfExpr env value).toArray
          let axs := (own.run' {}).run
          t := { t with audThms := t.audThms.insert c.name, copies := t.copies.push (c.name, m) }
          if axs.toArray.any (!allowedAxioms.contains ·) then
            let v : Violation := { const := c.name, module := m, kind := "theorem", axioms := axs.toArray }
            t := { t with violations := t.violations.push v }
  -- The comparison count, enumerated independently: each module's own declaration list.
  for m in modNames, d in env.header.moduleData do
    if fresh m then
      for c in d.constants do
        if kindOf c == "theorem" then t := { t with envThms := t.envThms.insert c.name }
  for m in modNames do
    if fresh m then t := { t with done := t.done.insert m }
  return t

/-- Audits the program with the root module `root` in a process of its own (every root declares `main`, so each
needs its own environment). Its lines are passed on. The numbers of its theorems and declarations, or `none` when
it did not end with 0. -/
def auditRoot (root : Name) (o : Opts) : IO (Option (Nat × Nat)) := do
  let flags := o.prefixes.flatMap (["--prefix", ·]) ++ o.search.flatMap (["--search", ·.toString]) ++
    (if o.verbose then ["--verbose"] else [])
  let out ← IO.Process.output {
    cmd := (← IO.appPath).toString
    args := (["--run", "SRC/LEAN/TOOLS/axiom-audit.lean", "--root", root.toString] ++ flags).toArray }
  unless out.stderr.isEmpty do IO.eprint out.stderr
  let mut counts := none
  for l in out.stdout.splitOn "\n" do
    match l.splitOn " " with
    | ["TALLY", a, b] => counts := do return (← a.toNat?, ← b.toNat?)
    | _ => unless l.isEmpty do IO.println l
  if out.exitCode == 0 then
    if counts.isNone then IO.println s!"axiom-audit: {root}: no result"
    return counts
  IO.println s!"axiom-audit: FAILED: program {root}, exit {out.exitCode} (137: killed, probably for lack of memory)"
  return none

/-- Entry point. -/
def run (args : List String) : IO UInt32 := do
  let o ← match parseArgs args {} with
    | .ok o => pure o
    | .error e => do IO.eprintln s!"axiom-audit: {e}"; return 2
  let prefixes := if o.prefixes.isEmpty then ["LeanPdf", "LeanPdfSpec", "LeanPdfProof", "MODELS",
      "SPECS_FOR_HUMANS", "SECONDARY_SPECS", "GTK_SPECS_FOR_HUMANS"]
    else o.prefixes
  let mut mods := o.modules.toArray
  let mut others : Array Name := #[]
  if o.modules.isEmpty then
    mods ← discoverModules
    let faults ← gtkFaults mods
    unless faults.isEmpty do
      for f in faults do IO.eprintln s!"axiom-audit: {f}"
      return 1
    unless ← gtkOption do
      let left := mods.filter gtkModules.contains
      mods := mods.filter (!gtkModules.contains ·)
      -- on stderr with `--list-modules`: its output is a list of modules
      unless left.isEmpty do
        (if o.listModules then IO.eprintln else IO.println) s!"axiom-audit: SKIPPED, they need the \
          build option gtk (-Kgtk=true): {", ".intercalate (left.toList.map toString)}"
  if o.listModules then
    for m in mods do IO.println m
    return 0
  if mods.isEmpty then
    IO.eprintln "axiom-audit: no modules to import (run from the repository root)"
    return 2
  initSearchPath (← findSysroot) o.search
  let t0 ← IO.monoMsNow
  let roots ← discoverRoots
  let mut t : Tally := {}
  -- The programs' roots are audited one by one below, or this is such a run.
  if let some root := o.root then
    t := { t with done := mods.foldl (fun s m => if roots.contains m || m == root then s else s.insert m) {} }
    mods := #[root]
  else if o.modules.isEmpty then
    others := mods.filter roots.contains
    mods := mods.filter (!roots.contains ·)
  try
    t ← auditGroup prefixes mods t
  catch e =>
    IO.eprintln s!"axiom-audit: import failed: {e}\n  (build the modules first: \
      lake build $(lake env lean --run SRC/LEAN/TOOLS/axiom-audit.lean --list-modules | sed 's/^/+/'))"
    return 2
  let ms := (← IO.monoMsNow) - t0
  let missing := mods.filter (!t.done.contains ·)
  let audThms := t.audThms.size
  let envThms := t.envThms.size
  let unaudited := t.envThms.toArray.filter (!t.audThms.contains ·)
  let total := t.kinds.fold (fun acc _ c => acc + c) 0
  let byKind := t.kinds.toArray.qsort (·.1 < ·.1)
  let what := match o.root with
    | some root => s!"program {root}"
    | none => s!"{t.done.size} modules with prefix {prefixes} ({mods.size} source modules)"
  IO.println s!"axiom-audit: {what}"
  IO.println s!"axiom-audit: audited theorems {audThms}, environment theorems {envThms} \
    in those modules{if audThms == envThms && unaudited.isEmpty then " (equal)" else " — MISMATCH"} \
    ({(t.audThms.toArray.filter (!·.isInternalDetail)).size} of them user-named, the rest \
    generated: equation lemmas, `proof_n`, `_private` …)"
  IO.println s!"axiom-audit: audited {total} declarations in all \
    ({", ".intercalate (byKind.toList.map fun (k, c) => s!"{c} {k}")})"
  if o.verbose then
    for (k, c) in t.hist.toArray.qsort (·.1 < ·.1) do IO.println s!"  {c}\t{k}"
  for (n, m) in t.copies do IO.println s!"  own copy audited: theorem {n} of {m} (another module holds the name)"
  for n in unaudited do IO.println s!"  NOT AUDITED: theorem {n} (declared by a project module, \
    owned by another)"
  for m in missing do IO.println s!"  NOT AUDITED: source module {m} is not a project module"
  for v in t.violations.qsort (fun a b => a.const.toString < b.const.toString) do
    let c := (privateToUserName? v.const).getD v.const
    IO.println s!"  VIOLATION {v.kind} {c} ({v.module}) depends on {v.axioms.toList}"
  if audThms != envThms || !unaudited.isEmpty || (audThms == 0 && o.root.isNone) || !missing.isEmpty then
    IO.println s!"axiom-audit: FAILED: coverage ({audThms} theorems audited, {envThms} in \
      the environment, {missing.size} source modules not audited; {ms} ms)"
    return 1
  if t.violations.isEmpty then
    if o.root.isSome then
      IO.println s!"TALLY {audThms} {total}"
      return 0
    let mut sum := (audThms, total)
    let mut failed := 0
    for root in others do
      match ← auditRoot root o with
      | some (a, b) => sum := (sum.1 + a, sum.2 + b)
      | none => failed := failed + 1
    unless failed == 0 do
      IO.println s!"axiom-audit: FAILED: {failed} of {others.size} programs"
      return 1
    IO.println s!"axiom-audit: OK ({sum.1} theorems, {sum.2} declarations, \
      only {allowedAxioms}; {others.size} programs each in a process of its own; {(← IO.monoMsNow) - t0} ms)"
    return 0
  IO.println s!"axiom-audit: FAILED: {t.violations.size} declarations depend on an axiom \
    outside {allowedAxioms} ({ms} ms)"
  return 1

end AxiomAudit

/-- Entry point of `lake env lean --run SRC/LEAN/TOOLS/axiom-audit.lean`. -/
def main (args : List String) : IO UInt32 := AxiomAudit.run args
