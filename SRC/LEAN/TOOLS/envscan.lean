/-
Environment scan of the strict modules (Plan.md section 3 rule 3; tasks 13.9 and 18.5, issue #43).
Run by `SRC/TOOLS/check-hygiene.sh` after `SRC/LEAN/TOOLS/axioms.lean`:

    lake env lean --run SRC/LEAN/TOOLS/envscan.lean MODULE...

The module names are the strict modules, printed by `python3 -I SRC/TOOLS/hygiene.py modules`
(CODE's `Core/`, `Repair`, `Api`, `Quarantine/`, `Shell/Worker/Protocol`; all of SPECS and PROOFS), so the source scan and this scan share one
list.  The scan imports exactly those modules from the built `.olean`s (`lake build` first) and
inspects every constant they define, definitions as well as theorems, **after elaboration**: a
macro (from any module) that expands to `partial`, `unsafe`, `panic` or `xs[i]!` is invisible to
the source scan, which reads text, but its output is in the environment.  Checks:

* the axioms a constant depends on are within `propext`, `Classical.choice`, `Quot.sound`
  (so no `sorryAx` from `sorry`/`admit`, no `native_decide` axiom, no user axiom);
* no `axiom` declaration (`native_decide` adds one, `T._native.native_decide.ax_*`, reported
  as such);
* no `@[extern]`, no `@[implemented_by]` (except `T.ctorIdx`, implemented by the generated
  `T.ctorIdx._impl`);
* no `unsafe` (or `partial`-safety) constant except the compiler-generated `T.ctorIdx._impl` and
  the `_unsafe_rec` twin of a terminating definition (how well-founded recursion compiles);
* no `partial` (an opaque constant with an `_unsafe_rec` twin);
* no reference, in a definition's or theorem's value or in a type, to a constant that panics or
  traces at run time: `panic`/`panicCore`/`panicWithPos`/`panicWithPosWithDecl` (`panic!`,
  `unreachable!`, `assert!` and a bare `panic` all elaborate to one of them), the `dbg*` family
  (`dbg_trace`, `dbgTraceIfShared`, ...), or any constant whose name ends in `!` (`getElem!` from
  `xs[i]!`, also inside `s!"{xs[i]!}"`; `Array.get!`, `List.head!`, `Option.get!`, ...);
* no `IO`, `BaseIO`, `EIO`, `ST`, `EST` in a type or in a definition body, except the entries of
  `ioAllowed` below (each with its reason).

**The dependency closure (task 22.6).** The same rules apply to every constant of a
*dependency* module (one that is neither a project module (see `projectPrefixes`) nor the toolchain's own:
its `.olean` lies outside `<sysroot>/lib/lean`, as for `jpeg2000` and `jbig2`)
that is reachable from the strict modules' constants along `SRC/LEAN/TOOLS/capscan.lean`'s code
edges: the constants a definition's or opaque constant's value mentions, its `@[implemented_by]`
target, the `@[csimp]` replacement (task 29.13a), and `f._unsafe_rec` (the compiled body of a
`partial def`). Such violations are printed
with a `[dependency]` tag. Exceptions are named one by one in `depAllowed` with their reason and
printed on every run. The exception list is currently empty.

What it does not see (stated in README and SRC/DOC/safety.md): for the strict modules' own
constants only *direct* references are checked for the run-time rules (a strict definition calling
a non-strict project function that panics, or a toolchain library function that panics
internally, passes; axioms, by contrast, are followed transitively); in dependencies, only the
constants reached along code edges are judged (a dependency constant mentioned only in a type or
a proof, which never runs, is not; nor are dependency constants the strict modules do not reach);
toolchain (`Init`/`Std`/`Lean`) code is trusted, not scanned; a `local` `@[csimp]`, which leaves no
entry in the `.olean` (`capscan.lean` finds one in the compiled code of the shipped programs, if what
it puts in is project or dependency code or a capability); code that runs at **elaboration time** and leaves
no constant (`#eval`, `run_cmd`, a custom elaborator or macro defined in a non-strict module);
options that change checking without leaving a trace (`set_option debug.skipKernelTC`, which
the source scan rejects literally but a macro can emit; SRC/TOOLS/lean4lean-check.sh re-checks the
kernel terms).

It prints the counts and exits 1 when anything is found.  `ENVSCAN_LIB` (optional) names an extra
directory searched for `.olean`s first; the fixtures (`SRC/TOOLS/test-hygiene.sh`) use it.  This
file is outside the library and is never imported.

This is the strict-module part of Phase 13's scan, extended by task 18.5 with the run-time
reference rule and the `native_decide` label. The second part, `--reach` (task 29.13), is described
at `namespace Reach` below. The capability scan stays a file of its own, `SRC/LEAN/TOOLS/capscan.lean`
(ledger Decision D31 (5)).
-/
import Lean
open Lean

/-- Constants of a strict module that may mention `IO` (the optional file helper of the library
facade; `Api.lean` documents it as the only `IO` of the module). -/
def ioAllowed : List Name := [`LeanPdf.Api.openFile]

/-- `partial` constants of the shipped tree allowed by name (empty). Each entry must still be a
`partial` constant, or the scan fails (stale); an entry is judged only when its module (second
field) is scanned. `deriving Repr` on a nested inductive generates a `partial def` (an opaque
constant, invisible to the source scan): the two such instances found by task 18.5
(`PdfObject`, `OptionalContent.Order`) were replaced by hand-written structural `Repr`s in 18.11;
write such a `Repr` by hand rather than adding an entry here. -/
def partialAllowed : List (Name × Name × String) := []

/-- Names whose occurrence in a type or body is the forbidden effect (S4). -/
def ioNames : List Name := [`IO, `BaseIO, `EIO, `ST, `EST]

def mentionsIO (e : Expr) : Bool :=
  (e.find? fun x => x.isConst && ioNames.contains x.constName!).isSome

/-- Constants that panic or trace when run (task 18.5).  `panic!`, `unreachable!`, `assert!` and
`panic "…"` elaborate to the first four; `dbg_trace` to `dbgTrace`. -/
def runtimeForbidden : List Name :=
  [`panic, `panicCore, `panicWithPos, `panicWithPosWithDecl,
   `dbgTrace, `dbgTraceIfShared, `dbgTraceVal, `dbgStackTrace, `dbgSleep]

/-- Why a referenced constant is forbidden in a strict module, if it is. -/
def forbiddenRef (n : Name) : Option String :=
  if runtimeForbidden.contains n then some s!"references {n}"
  else match n with
    | .str _ s => if s.endsWith "!" then some s!"references {n} (a `!` operation)" else none
    | _ => none

/-- Constants a constant's declaration refers to (type, value, constructors). -/
def refs (ci : ConstantInfo) : Array Name :=
  let ns := ci.type.getUsedConstants
  let ns := match ci with
    | .defnInfo v => ns ++ v.value.getUsedConstants
    | .thmInfo v => ns ++ v.value.getUsedConstants
    | .opaqueInfo v => ns ++ v.value.getUsedConstants
    | .inductInfo v => ns ++ v.ctors.toArray
    | .ctorInfo v => ns.push v.induct
    | .recInfo v => ns ++ v.all.toArray
    | _ => ns
  ns

/-- Axioms a constant depends on, memoised over the whole environment. -/
partial def axiomsOf (env : Environment) (n : Name) :
    StateM (Std.HashMap Name NameSet) NameSet := do
  if let some s := (← get)[n]? then return s
  -- cut recursion on self-references (recursors, inductive types and constructors)
  modify (·.insert n {})
  let some ci := env.find? n | return {}
  let mut acc : NameSet := {}
  if let .axiomInfo _ := ci then acc := acc.insert n
  for r in refs ci do
    if r != n then
      acc := (← axiomsOf env r).foldl (·.insert ·) acc
  modify (·.insert n acc)
  return acc

def allowedAxioms : List Name := [`propext, `Classical.choice, `Quot.sound]

/-- `native_decide` (v4.36) proves its goal from an auxiliary axiom `T._native.native_decide.ax_*`. -/
def isNativeDecideAxiom (n : Name) : Bool :=
  n.components.any (· == `native_decide)

/-! ## The dependency closure (task 22.6) -/

/-- Module prefixes of the project. A module outside them whose `.olean` is not in the
toolchain's `lib/lean` is a **dependency** module (including `jpeg2000`, `jbig2` and,
in the fixtures, the planted `PlantedDep.*` modules). -/
def projectPrefixes : List Name :=
  [`LeanPdf, `LeanPdfSpec, `LeanPdfProof, `MODELS, `SPECS_FOR_HUMANS, `SECONDARY_SPECS, `LeanPdfGtkProof]

/-- The dependency modules of `env`: neither project modules nor the toolchain's own (`Init`,
`Std`, `Lean`, `Lake`, found under `<sysroot>/lib/lean`). -/
def depModules (env : Environment) : IO NameSet := do
  let tool := toString ((← findSysroot) / "lib" / "lean")
  let mut out : NameSet := {}
  for m in env.header.moduleNames do
    if projectPrefixes.any (·.isPrefixOf m) then continue
    let p ← try pure (some (← findOLean m)) catch _ => pure none
    match p with
    | some f => unless (toString f).startsWith tool do out := out.insert m
    | none => out := out.insert m
  return out

/-- `f` → the `g` of each `@[csimp] theorem : @f = @g`, of every module: the compiler puts `g` in
the place of `f`. Read from the modules' entries: the extension's own state is empty unless the
environment is loaded with its extensions. A `local` one leaves no entry; `capscan.lean` finds it in
the compiled code. -/
def csimpOf (env : Environment) : Std.HashMap Name (Array Name) := Id.run do
  let mut out : Std.HashMap Name (Array Name) := {}
  for i in [0:env.header.moduleNames.size] do
    for e in Compiler.CSimp.ext.ext.getModuleEntries env i do
      let e := match e with
        | .global e => e
        | .scoped _ e => e
      out := out.insert e.fromDeclName ((out.getD e.fromDeclName #[]).push e.toDeclName)
  return out

/-- The code edges of `SRC/LEAN/TOOLS/capscan.lean`'s graph (`nodeOf`): the constants a definition's or
opaque constant's **value** mentions, its `@[implemented_by]` target, and `n._unsafe_rec` when it
exists (the compiled body of a `partial def`, linked by name only) and back from it; and (task
29.13a) the `@[csimp]` replacements of `n` and of each of these. Those of a toolchain constant are
found where it is mentioned, since the walk does not enter the toolchain. The Lean function behind
an `@[extern]` is not followed: the `@[extern]` itself is a violation. -/
def codeEdges (env : Environment) (csimp : Std.HashMap Name (Array Name)) (n : Name)
    (ci : ConstantInfo) : Array Name := Id.run do
  let vals : Array Name := match ci with
    | .defnInfo d => d.value.getUsedConstants
    | .opaqueInfo d => d.value.getUsedConstants
    | _ => #[]
  let vals := match Compiler.getImplementedBy? env n with
    | some impl => vals.push impl
    | none => vals
  let ur := Name.str n "_unsafe_rec"
  let vals := if env.contains ur then vals.push ur else vals
  let mut out := match n with
    | .str base "_unsafe_rec" => vals.push base
    | _ => vals
  out := out ++ csimp.getD n #[]
  -- a replacement can have one itself: the loop also visits what it adds
  let mut i := 0
  while h : i < out.size do
    for t in csimp.getD out[i] #[] do
      unless out.contains t do out := out.push t
    i := i + 1
  return out

/-- The dependency constants reached from `roots` along `codeEdges`. The walk follows project
and dependency constants only: a toolchain constant (`Init`, `Std`, `Lean`) cannot refer back to
a package that imports it, except by a package's `@[csimp]`, which `codeEdges` adds. -/
def depClosure (env : Environment) (csimp : Std.HashMap Name (Array Name)) (deps : NameSet)
    (roots : Array Name) : Array Name := Id.run do
  let modOf (n : Name) : Option Name :=
    (env.getModuleIdxFor? n).bind fun i => env.header.moduleNames[i.toNat]?
  let follow (n : Name) : Bool := match modOf n with
    | some m => deps.contains m || projectPrefixes.any (·.isPrefixOf m)
    | none => false
  let mut seen : Std.HashSet Name := Std.HashSet.ofArray roots
  let mut todo := roots
  let mut out : Array Name := #[]
  let mut i := 0
  -- each iteration consumes one queued name; each name is queued once
  while h : i < todo.size do
    let n := todo[i]
    i := i + 1
    let some ci := env.find? n | continue
    if let some m := modOf n then
      if deps.contains m then out := out.push n
    for r in codeEdges env csimp n ci do
      unless seen.contains r do
        seen := seen.insert r
        if follow r then todo := todo.push r
  return out

/-- Exceptions for **dependency** constants, by name, each with its module and the reason it
is accepted. The list is currently empty.
They are printed on every run, and an entry that no longer matches a violation fails as stale.
Never a blanket skip (e.g. of every derived `Repr`): each constant is named. -/
def depAllowed : List (Name × Name × String) := []

/-- Counters of one scan population (the strict modules, or the dependency closure). -/
structure Counts where
  /-- Definitions. -/
  defs : Nat := 0
  /-- Theorems. -/
  thms : Nat := 0
  /-- Inductives, constructors, recursors, opaque constants, axioms. -/
  other : Nat := 0
  /-- Compiler-generated `T.ctorIdx._impl`. -/
  impls : Nat := 0
  /-- `_unsafe_rec` twins of terminating definitions. -/
  twins : Nat := 0
  /-- `partial` constants. -/
  partials : Nat := 0

/-- Apply the rules of the module doc to one constant `nm`. Returns the violations (each
prefixed by `at_`) and the updated counters and axiom memo. `partialOk` says the constant is
on `partialAllowed` (a `partial` there is counted, not reported). `csimp`: see `csimpOf`. -/
def checkConst (env : Environment) (csimp : Std.HashMap Name (Array Name)) (memo : Std.HashMap Name NameSet) (c : Counts)
    (nm : Name) (ci : ConstantInfo) (at_ : String) (partialOk : Bool) :
    Array String × Counts × Std.HashMap Name NameSet := Id.run do
  let mut bad : Array String := #[]
  let mut c := c
  match ci with
  | .thmInfo _ => c := { c with thms := c.thms + 1 }
  | .defnInfo _ => c := { c with defs := c.defs + 1 }
  | _ => c := { c with other := c.other + 1 }
  if let .axiomInfo _ := ci then
    if isNativeDecideAxiom nm then
      bad := bad.push s!"{at_}: axiom declaration (generated by native_decide)"
    else
      bad := bad.push s!"{at_}: axiom declaration"
  -- axioms of the constant
  let (axs, memo') := (axiomsOf env nm).run memo
  let extraAx := axs.toList.filter (fun a => !allowedAxioms.contains a && a != nm)
  unless extraAx.isEmpty do
    bad := bad.push s!"{at_}: depends on disallowed axiom(s): {", ".intercalate (extraAx.map toString)}"
  if isExtern env nm then
    bad := bad.push s!"{at_}: @[extern]"
  -- partial: an opaque constant with an `_unsafe_rec` twin
  let isPartial := (match ci with | .opaqueInfo _ => true | _ => false)
    && env.contains (nm ++ `_unsafe_rec)
  if isPartial then
    c := { c with partials := c.partials + 1 }
    unless partialOk do bad := bad.push s!"{at_}: partial"
  else if let some tgt := Compiler.getImplementedBy? env nm then
    -- `T.ctorIdx` is compiled through the generated `T.ctorIdx._impl`
    unless nm.getString! == "ctorIdx" && tgt == nm ++ `_impl do
      bad := bad.push s!"{at_}: @[implemented_by] {tgt}"
  if ci.isUnsafe || ci.isPartial then
    let isIdx := nm.getString! == "_impl" && nm.getPrefix.getString! == "ctorIdx"
    let base := nm.getPrefix
    -- a twin is compiler-made with `partial` safety; a hand-written `unsafe def f._unsafe_rec`
    -- (the compiler links the twin by name) is reported as unsafe
    let isTwin := nm.getString! == "_unsafe_rec" && env.contains base && ci.isPartial
    if isIdx then c := { c with impls := c.impls + 1 }
    else if isTwin then
      c := { c with twins := c.twins + 1 }
      -- the twin of a `partial` is reported at the opaque constant
    else bad := bad.push s!"{at_}: unsafe"
  -- run-time panics and traces (task 18.5): direct references in the type or value
  let used := match ci with
    | .defnInfo v => ci.type.getUsedConstants ++ v.value.getUsedConstants
    | .thmInfo v => ci.type.getUsedConstants ++ v.value.getUsedConstants
    | .opaqueInfo v => ci.type.getUsedConstants ++ v.value.getUsedConstants
    | _ => ci.type.getUsedConstants
  let mut seenRefs : NameSet := {}
  for r in used do
    if seenRefs.contains r then continue
    seenRefs := seenRefs.insert r
    if let some why := forbiddenRef r then
      bad := bad.push s!"{at_}: {why}"
    -- a theorem does not run, so nothing is put in the place of what it mentions
    if let .thmInfo _ := ci then continue
    for t in csimp.getD r #[] do
      if let some why := forbiddenRef t then
        bad := bad.push s!"{at_}: {why}, which @[csimp] puts in the place of {r}"
  unless ioAllowed.contains nm do
    let inBody := match ci with
      | .defnInfo v => mentionsIO v.value
      | _ => false
    if mentionsIO ci.type || inBody then
      bad := bad.push s!"{at_}: IO/BaseIO/EIO/ST in a type"
  return (bad, c, memo')

def strictMain (mods : List String) : IO UInt32 := do
  if mods.isEmpty then
    IO.eprintln "envscan: no modules given (use SRC/TOOLS/check-hygiene.sh)"
    return 2
  let extra := match (← IO.getEnv "ENVSCAN_LIB") with
    | some d => [System.FilePath.mk d]
    | none => []
  initSearchPath (← findSysroot) extra
  let names := mods.map String.toName
  let env ← try importModules (names.toArray.map fun m => {module := m}) {} 0
    catch e =>
      IO.eprintln s!"envscan: cannot import the strict modules ({e}); run `lake build` first"
      return 2
  let strict : NameSet := names.foldl (·.insert ·) {}
  let mut bad : Array String := #[]
  let mut cs : Counts := {}
  let mut memo : Std.HashMap Name NameSet := {}
  let mut allowedSeen : NameSet := {}
  let mut roots : Array Name := #[]
  let csimp := csimpOf env
  if csimp.isEmpty then bad := bad.push "no @[csimp] replacement found at all: the scan cannot follow them"
  for (nm, ci) in env.constants.map₁.toList do
    let some mi := env.getModuleIdxFor? nm | continue
    let mn := env.header.moduleNames[mi.toNat]!
    unless strict.contains mn do continue
    roots := roots.push nm
    let ok := (partialAllowed.find? (·.1 == nm)).isSome
    let (b, cs', memo') := checkConst env csimp memo cs nm ci s!"{nm} ({mn})" ok
    bad := bad ++ b
    if ok && cs'.partials > cs.partials then allowedSeen := allowedSeen.insert nm
    cs := cs'
    memo := memo'
  IO.println s!"envscan: {mods.length} strict modules, {cs.defs} definitions, {cs.thms} theorems, {cs.other} other constants (inductives, constructors, recursors, opaque)"
  IO.println s!"envscan: {cs.impls} ctorIdx._impl, {cs.twins} _unsafe_rec twins (terminating definitions), {cs.partials} partial"
  for (n, m, why) in partialAllowed do
    if strict.contains m then
      if allowedSeen.contains n then
        IO.println s!"envscan: allowlisted partial {n} ({why})"
      else
        bad := bad.push s!"{n} ({m}): stale partialAllowed entry (no longer partial; remove it)"
  -- task 22.6: the same rules on every dependency constant the strict modules reach
  let deps ← depModules env
  let closure := depClosure env csimp deps roots
  let mut dc : Counts := {}
  let mut depMods : NameSet := {}
  let mut depExcused : Array String := #[]
  let mut depSeen : NameSet := {}
  for nm in closure do
    let some ci := env.find? nm | continue
    let some mi := env.getModuleIdxFor? nm | continue
    let mn := env.header.moduleNames[mi.toNat]!
    depMods := depMods.insert mn
    let (b, dc', memo') := checkConst env csimp memo dc nm ci s!"[dependency] {nm} ({mn})" false
    dc := dc'
    memo := memo'
    match depAllowed.find? (·.1 == nm) with
    | some (_, _, why) =>
      unless b.isEmpty do depSeen := depSeen.insert nm
      for v in b do depExcused := depExcused.push s!"{v} — excepted: {why}"
    | none => bad := bad ++ b
  IO.println s!"envscan: dependency closure: {closure.size} constants in {depMods.size} of {deps.size} dependency modules reached from the strict modules along capscan's code edges ({dc.defs} definitions, {dc.thms} theorems, {dc.other} other; {dc.impls} ctorIdx._impl, {dc.twins} _unsafe_rec twins, {dc.partials} partial)"
  for (n, m, why) in depAllowed do
    if depSeen.contains n then
      IO.println s!"envscan: dependency exception {n} ({m}): {why}"
    else
      bad := bad.push s!"{n} ({m}): stale depAllowed entry (not reached or no longer a violation; remove it)"
  for e in depExcused.qsort (· < ·) do IO.println s!"envscan: excepted {e}"
  let sorted := bad.qsort (· < ·)
  for b in sorted do IO.println s!"envscan: {b}"
  if sorted.isEmpty then
    IO.println "hygiene: environment scan OK"
    return 0
  IO.eprintln s!"envscan: {sorted.size} violation(s)"
  return 1

/-!
# The reach scan (`--reach`; task 29.13, Plan.md §6 Phase 12, ledger Decision D31 (5))

    lake env lean --run SRC/LEAN/TOOLS/envscan.lean --reach                      # the release GUIs
    lake env lean --run SRC/LEAN/TOOLS/envscan.lean --reach --gtk viewer-gtk     # a preview viewer on lean-gtk
    lake env lean --run SRC/LEAN/TOOLS/envscan.lean --reach --exe NAME=MODULE    # another program

**What it shows.** The process with the window never works on the document: from the code of the
release Tk viewer and from every function the macOS app can call in the Lean library, no path of
the call graph leads to a PDF parser, interpreter, renderer, writer or image decoder (`targets`).
Only the confined worker has them.

**Roots.** `viewer`: the `main` of `SRC/LEAN/APPS/LeanPdfViewer.lean`. `macos-ffi`: the C API's
modules (`ffiModules`, read from `lakefile.lean`). `viewer-gtk`, `viewer-gtk-mac` and `viewer-gtk-win` (`gtkViewers`, task
30.58): the `main`s of the preview on Linux, macOS and Windows, one in each run, because each has a `main`. All: every `@[export]` of a project or
dependency module they import (C can call it), every initialiser (`initialize`, `builtin_initialize`,
`@[init]`) and every constant that uses `unsafeIO`, `unsafeEIO` or `unsafeBaseIO`. Left out: the
exports of `testOnlyExports`, see there.

**Edges**, from a constant to what its compiled code can run: every definition its value mentions
(so instances, matchers, structure projections, and the functions put into a closure, a structure, a
`Thunk` or a reference: a function that is called through a variable was mentioned by name where the
variable was filled); the `@[implemented_by]` target; the `@[csimp]` replacement; the `_unsafe_rec`
twin (the code of a recursive or `partial` definition) and back from it (its calls name the twins of
the functions it calls); from an `@[extern "sym"]` the Lean
function with `@[export sym]`. The value of a replaced or `@[extern]` definition is followed as well
(the interpreter and constant folding use it). So the walk takes too many paths, never too few: both
branches of an `if`, and closures that are never called. Types and proofs are erased and not followed.

**Exceptions** (`exceptions`) name a target that a release root does reach, with the reason. The walk
goes on through them, so nothing hides behind one; the scan prints how many further targets lie
there. An exception that is not reached is stale and fails the scan, and so does a target pattern or a
`mustCover` name that matches nothing (a renamed function).

**Constants computed at start.** Lean computes a definition without parameters when its module is
initialised (or lays it out as static data), before `main` and whether or not anything uses it. The parser's modules have some
(tables, and the inputs of their `#guard`s), so a release GUI does run parser code at start, on
texts that are part of the program. The scan counts these constants and fails if one of them can
reach a target and also `unsafeIO` or its kin or C code of ours: without these its value cannot
depend on a file.

**The shipped binary** (`--binary GROUP=FILE`, repeatable; needs `nm`). The linker drops code that
nothing refers to, C and Swift code included. Every target whose code is still in the symbol table
must be explained by the constants computed at start, and the test-only exports must be gone. Lambdas
alone of a target are printed, not refused: the functions of a module share equal closures. A
binary in which hardly any reachable constant is found (stripped) fails.

**What it does not see.** A `local` `@[csimp]`, which leaves no entry (`capscan.lean` compares the
compiled code of the same programs with these edges and fails on one). C, Swift and Tcl code: which exports they call (all of them are roots), and
what they do with a function pointer Lean gave them (the function was mentioned in Lean code, so it
is in the walk if that code is). C code that calls a Lean function by its symbol without
`@[export]`, code loaded at run time, and the Lean runtime and toolchain libraries as binaries. Other
processes: the worker, and the browser opened for a link. Whether what the GUI does run is correct.
The binary check covers the first two for the macOS app, by the linker.
-/

namespace Reach

/-- A set of constants, by name or by module. -/
inductive Pat where
  /-- One constant. -/
  | exact (n : Name)
  /-- Every constant below this name. -/
  | ns (n : Name)
  /-- Every constant of this module and of the modules below it. -/
  | module (m : Name)
  /-- Every constant of a dependency (`jpeg2000`, `jbig2`): a module that is neither the
  project's nor the toolchain's. -/
  | dependency
  /-- The constants of this module whose type mentions a parsed document (`docTypes`). -/
  | onDoc (m : Name)

/-- The types of a parsed document. -/
def docTypes : List Name :=
  [`LeanPdf.Core.Doc.Doc, `LeanPdf.Core.Open.OpenDoc, `LeanPdf.Document, `LeanPdf.Api.Document,
   `LeanPdf.Core.Raster.Region.PreparedPage]

/-- How a pattern is printed. -/
def Pat.show : Pat → String
  | .exact n => toString n
  | .ns n => s!"{n}.*"
  | .module m => s!"module {m}"
  | .dependency => "every dependency module"
  | .onDoc m => s!"module {m} on a parsed document"

/-- **What the GUI processes must not reach.** Whole modules where the GUIs need nothing of them,
so a new entry point there is covered without a new line; else the functions that take or return a
parsed document, and single names. -/
def targets : List (Pat × String) := [
  (.module `LeanPdf.Core.Open, "opening a PDF"),
  (.module `LeanPdf.Core.Parse, "opening a PDF"),
  (.module `LeanPdf.Core.Xref, "the xref parser"),
  (.module `LeanPdf.Repair, "the repair parser"),
  (.exact `LeanPdf.Api.openBytes, "the library's open"),
  (.exact `LeanPdf.Api.openBytesUser, "the library's open"),
  (.exact `LeanPdf.Api.openFile, "the library's open"),
  (.onDoc `LeanPdf.Api, "the library on a parsed document"),
  (.module `LeanPdf.Core.ObjParse, "the object parser"),
  (.onDoc `LeanPdf.Core.Doc, "reading a parsed document"),
  (.module `LeanPdf.Core.Filter, "a stream decoder"),
  (.module `LeanPdf.Core.Content.Run, "the content interpreter"),
  (.module `LeanPdf.Core.Content.Interp, "the content interpreter"),
  (.module `LeanPdf.Core.Text, "text extraction"),
  (.onDoc `LeanPdf.Core.Annot, "reading annotations"),
  (.onDoc `LeanPdf.Core.Raster.Glyph, "the page renderer"),
  (.exact `LeanPdf.Core.Raster.Glyph.renderPage, "the page renderer"),
  (.exact `LeanPdf.Core.Raster.Glyph.renderPageR, "the page renderer"),
  (.module `LeanPdf.Core.Raster.Region, "the region renderer"),
  (.module `LeanPdf.Core.Raster.Fill, "the rasterizer"),
  (.module `LeanPdf.Core.Raster.Stroke, "the rasterizer"),
  (.module `LeanPdf.Core.Raster.Shading, "the rasterizer"),
  (.module `LeanPdf.Core.Raster.Tiling, "the rasterizer"),
  (.module `LeanPdf.Core.Raster.Transparency, "the rasterizer"),
  (.module `LeanPdf.Core.Raster.Type3, "the rasterizer"),
  (.module `LeanPdf.Core.Raster.Image, "the image loader"),
  (.module `LeanPdf.Quarantine, "an image decoder"),
  (.dependency, "an image decoder package"),
  (.module `LeanPdf.Core.Write.Incremental, "the writer"),
  (.module `LeanPdf.Core.Write.Serialize, "the writer"),
  (.module `LeanPdf.Core.Write.Encrypt, "the writer"),
  (.onDoc `LeanPdf.Core.Write.Annots, "the writer"),
  (.onDoc `LeanPdf.Shell.App.Save, "building a save or a preview"),
  (.onDoc `LeanPdf.Shell.Worker.Serve, "the worker's answers"),
  (.onDoc `LeanPdf.Shell.App.Links, "reading links and the outline"),
  (.onDoc `LeanPdf.Shell.Fonts.Missing, "reading a page's fonts"),
  (.ns `LeanPdf.Shell.App.Fallback.InProcess, "the in-process fallback (viewer-dev only)"),
  (.module `LeanPdf.Shell.App.Smoke, "test code of viewer-test"),
  (.module `LeanPdf.Shell.App.Xfdf, "the XFDF parser and writer"),
  (.module `LeanPdf.Core.Font.TrueType, "a font parser"),
  (.module `LeanPdf.Core.Font.CFF, "a font parser"),
  (.module `LeanPdf.Core.Font.Type1, "a font parser")]

/-- Entry points that must exist and be covered by `targets` (the list of task 29.13). -/
def mustCover : List Name := [
  `LeanPdf.Core.Open.openFile, `LeanPdf.Core.Open.openFileB, `LeanPdf.Core.Open.openFileWith,
  `LeanPdf.Core.ObjParse.parseObject, `LeanPdf.Core.ObjParse.parseIndirect,
  `LeanPdf.parseWith, `LeanPdf.parseUser, `LeanPdf.parseObjectAt,
  `LeanPdf.Core.Content.runBytes, `LeanPdf.Core.Text.extractDocPage,
  `LeanPdf.Core.Annot.extractDocPageAnnots, `LeanPdf.Core.Raster.Glyph.renderPage,
  `LeanPdf.Core.Raster.Glyph.renderDocPage, `LeanPdf.Core.Raster.Glyph.renderDocPagePartial,
  `LeanPdf.Core.Raster.Region.renderDocPageRegion, `LeanPdf.Core.Raster.Region.prepareDocPage,
  `LeanPdf.Core.Raster.Region.renderRegionPartial, `LeanPdf.Core.Write.Incremental.writeAnnots,
  `LeanPdf.Core.Write.Incremental.writeUpdate, `LeanPdf.Core.Write.Annots.buildEdits,
  `LeanPdf.Api.openBytes, `LeanPdf.Api.openBytesUser, `LeanPdf.Api.openFile,
  `LeanPdf.Quarantine.DCT.decode, `LeanPdf.Quarantine.CCITT.decode, `LeanPdf.Quarantine.JPX.decode,
  `LeanPdf.Quarantine.JPX.decodeChannels, `LeanPdf.Quarantine.JBIG2.decode,
  `LeanPdf.Core.Doc.Doc.mk, `LeanPdf.Core.Open.OpenDoc.mk,
  `LeanPdf.Shell.App.Save.build, `LeanPdf.Shell.App.Save.preview,
  `LeanPdf.Shell.App.Fallback.InProcess.ops]

/-- A program to scan. -/
structure Group where
  /-- Its name. -/
  name : String
  /-- Its root modules. -/
  modules : List Name
  /-- Named roots, beside exports and initialisers. -/
  roots : List Name

/-- **The preview viewers on lean-gtk** (task 30.58): the same program, with a root for each system. -/
def gtkViewers : List Group := [⟨"viewer-gtk", [`LeanPdfViewerGtk], [`main]⟩,
  ⟨"viewer-gtk-mac", [`LeanPdfViewerGtkMac], [`main]⟩, ⟨"viewer-gtk-win", [`LeanPdfViewerGtkWin], [`main]⟩]

/-- A target that the roots of `groups` do reach, and why that is accepted. -/
structure Allowed where
  /-- The groups whose roots reach it. In each of them it must be reached, else it is stale. -/
  groups : List String
  /-- The target. -/
  pat : Pat
  /-- Why it is accepted. -/
  reason : String

/-- Why the font parsers are accepted in the Tk viewer. -/
def fontReason : String :=
  "parses the system's font files, and those in LEANPDF_FONT_DIR, not a font of the PDF: with \
   LEANPDF_SUBST_FONTS=report the viewer prints which of them it can use"

/-- The viewers with a window that are written in Lean. -/
def windowed : List String := "viewer" :: gtkViewers.map (·.name)

/-- **The exceptions** (ledger Decisions, task 29.13; for the lean-gtk viewers 30.58). -/
def exceptions : List Allowed := [
  { groups := "macos-ffi" :: windowed, pat := .module `LeanPdf.Shell.App.Xfdf
    reason := "reads and writes XFDF files, which the user picks for import and export, under Xfdf.Limits; \
      no PDF" },
  { groups := windowed, pat := .module `LeanPdf.Core.Font.TrueType, reason := fontReason },
  { groups := windowed, pat := .module `LeanPdf.Core.Font.CFF, reason := fontReason },
  { groups := windowed, pat := .module `LeanPdf.Core.Font.Type1, reason := fontReason },
  { groups := gtkViewers.map (·.name), pat := .module `LeanGtk
    reason := "the toolkit that draws the window. It imports nothing of ours, so it has no PDF code; the walk goes on through it" }]

/-- **Exports that only tests call**: constant, C symbol, caller. They are compiled into
`libleanpdfffi.a`, so C code could call them, and they do reach targets. They are left out of the
roots because no code of the app names them (checked: no `.c`, `.h`, `.m` or `.swift` file under
`SRC/NATIVE` outside `tests/`), so the linker drops them from the app (checked by `--binary`). One
that does not exist or reaches no target any more is stale. -/
def testOnlyExports : List (Name × String × String) := [
  (`LeanPdf.Shell.Ffi.V2.testRender, "leanpdf_lean_doc_test_render", "core_test.c"),
  (`LeanPdf.Shell.FfiMarks.testSave, "leanpdf_marks_lean_test_save", "marks_test.c")]

/-- Constants that run IO inside a pure term. -/
def unsafeIO : List Name := [`unsafeIO, `unsafeEIO, `unsafeBaseIO]

/-- What the scan needs to know about the environment. -/
structure Ctx where
  /-- The environment. -/
  env : Environment
  /-- Dependency modules (`depModules`). -/
  deps : NameSet
  /-- `@[csimp]` replacements, of every module (read from the modules' entries: the extension's own
  state is empty unless the environment is loaded with its extensions). -/
  csimp : Std.HashMap Name (Array Name)
  /-- C symbol → the Lean function exported under it. -/
  exported : Std.HashMap String Name
  /-- The edges of every constant that a project or dependency constant can reach (`Ctx.edges`). -/
  graph : Std.HashMap Name (Array Name) := {}

/-- The module of a constant. -/
def Ctx.modOf (c : Ctx) (n : Name) : Name :=
  ((c.env.getModuleIdxFor? n).bind fun i => c.env.header.moduleNames[i.toNat]?).getD .anonymous

/-- Does `p` contain the constant `n`? -/
def Ctx.has (c : Ctx) (p : Pat) (n : Name) : Bool :=
  match p with
  | .exact m => n == m
  | .ns m => m.isPrefixOf n && n != m
  | .module m => m.isPrefixOf (c.modOf n)
  | .dependency => c.deps.contains (c.modOf n)
  | .onDoc m => c.modOf n == m && match c.env.find? n with
    | some ci => (ci.type.find? fun e => e.isConst && docTypes.contains e.constName!).isSome
    | none => false

/-- Why `n` is a target, if it is one: it has code or builds a value, and a pattern has it.
Constructors count only where they build a parsed document. -/
def Ctx.target? (c : Ctx) (n : Name) : Option String :=
  match c.env.find? n with
  | some (.defnInfo _) | some (.opaqueInfo _) | some (.axiomInfo _) =>
    (targets.find? fun (p, _) => c.has p n).map (·.2)
  | some (.ctorInfo v) => if docTypes.contains v.induct then some "building a parsed document" else none
  | _ => none

/-- What the code of `n` can run (module doc, "Edges"). -/
def Ctx.edges (c : Ctx) (n : Name) : Array Name := Id.run do
  let some ci := c.env.find? n | return #[]
  let mut out : Array Name := match ci with
    | .defnInfo v => v.value.getUsedConstants
    | .opaqueInfo v => v.value.getUsedConstants
    | _ => #[]
  if let some t := Compiler.getImplementedBy? c.env n then out := out.push t
  out := out ++ c.csimp.getD n #[]
  let twin := Name.str n "_unsafe_rec"
  if c.env.contains twin then out := out.push twin
  if let .str base "_unsafe_rec" := n then out := out.push base
  if isExtern c.env n then
    if let some t := (getExternNameFor c.env `c n).bind (c.exported[·]?) then out := out.push t
  return out.filter fun m => match c.env.find? m with
    | some (.defnInfo _) | some (.opaqueInfo _) | some (.axiomInfo _) => true
    | some (.ctorInfo v) => docTypes.contains v.induct
    | _ => false

/-- The graph below `roots`. -/
def Ctx.graphOf (c : Ctx) (roots : Array Name) : Std.HashMap Name (Array Name) := Id.run do
  let mut g : Std.HashMap Name (Array Name) := {}
  let mut todo := roots
  let mut i := 0
  -- a constant is queued at most once per edge into it
  while h : i < todo.size do
    let n := todo[i]
    i := i + 1
    if g.contains n then continue
    let es := c.edges n
    g := g.insert n es
    for m in es do
      unless g.contains m do todo := todo.push m
  return g

/-- Breadth-first walk from `roots`: every constant reached, with the one it was reached from (a
root: itself). -/
def Ctx.walk (c : Ctx) (roots : Array Name) : Std.HashMap Name Name := Id.run do
  let mut parent : Std.HashMap Name Name := {}
  let mut queue : Array Name := #[]
  for r in roots do
    unless parent.contains r do
      parent := parent.insert r r
      queue := queue.push r
  let mut i := 0
  -- each round takes one queued name; each name is queued once
  while h : i < queue.size do
    let n := queue[i]
    i := i + 1
    for m in c.graph.getD n #[] do
      unless parent.contains m do
        parent := parent.insert m n
        queue := queue.push m
  return parent

/-- A shortest path from a root to `n`. -/
def pathTo (parent : Std.HashMap Name Name) (n : Name) : String := Id.run do
  let mut out := [n]
  let mut cur := n
  for _ in [0:parent.size] do
    let p := parent.getD cur cur
    if p == cur then break
    out := p :: out
    cur := p
  return " → ".intercalate (out.map fun m => toString ((privateToUserName? m).getD m))

/-- Is a constant of type `t` a value computed at start: no function (after unfolding the type's
head, so `IO α` is a function), no type and no proof? -/
def isValueType (env : Environment) (t : Expr) : Bool := Id.run do
  let mut t := t
  for _ in [0:32] do
    match t with
    | .forallE .. | .sort _ => return false
    | .mdata _ e => t := e
    | .letE _ _ v b _ => t := b.instantiate1 v
    | _ =>
      let some (.defnInfo d) := t.getAppFn.constName?.bind env.find? | return true
      t := (d.value.instantiateLevelParams d.levelParams t.getAppFn.constLevels!).beta t.getAppArgs
  return true

/-- The modules imported by `mods`, directly or not, and `mods`. -/
def Ctx.imports (c : Ctx) (mods : List Name) : NameSet := Id.run do
  let mut seen : NameSet := {}
  let mut todo := mods.toArray
  let mut i := 0
  -- a module is queued at most once per import statement
  while h : i < todo.size do
    let m := todo[i]
    i := i + 1
    if seen.contains m then continue
    seen := seen.insert m
    if let some md := (c.env.getModuleIdx? m).bind fun j => c.env.header.moduleData[j.toNat]? then
      todo := todo ++ md.imports.map (·.module)
  return seen

/-- The files under `dir` with a line that names `needle`, by extension, without `tests` and
`build` folders. -/
partial def filesNaming (dir : System.FilePath) (needle : String) : IO (Array String) := do
  let mut out := #[]
  for e in ← dir.readDir do
    if ← e.path.isDir then
      unless e.fileName == "tests" || e.fileName == "build" do
        out := out ++ (← filesNaming e.path needle)
    else if ["c", "h", "m", "swift"].contains (e.path.extension.getD "") then
      if ((← IO.FS.readFile e.path).splitOn needle).length > 1 then out := out.push e.path.toString
  return out

/-- The C API's root modules, from `def ffiModules` of `lakefile.lean` (as `capscan.lean`). -/
def ffiModules : IO (List Name) := do
  let ls := ((← IO.FS.readFile "lakefile.lean").splitOn "\n").toArray
  let some i := ls.findIdx? (·.startsWith "def ffiModules")
    | throw (IO.userError "lakefile.lean: no `def ffiModules`")
  let ms := (((ls[i + 1]?.getD "").splitOn "`").drop 1).map fun w =>
    (w.takeWhile fun ch => ch.isAlphanum || ch == '.' || ch == '_').toString.toName
  if ms.isEmpty then throw (IO.userError "lakefile.lean: `ffiModules` lists no module")
  return ms

/-- The Lean constant behind the code symbol `sym` of a binary, if `sym` belongs to the project or
a dependency: the symbol without `_init_` and the package prefix, demangled, and then the longest
prefix that is a constant (the compiler appends `_boxed`, `_redArg`, `_lam_0`, `_at_…_spec_0`). -/
def Ctx.constOf (c : Ctx) (prefixes : List String) (sym : String) : Option Name := Id.run do
  for s in [sym, (sym.dropPrefix "_").toString] do
    let s := (s.dropPrefix "_init_").toString
    for p in prefixes do
      if s.startsWith p then
        let mut n := Name.demangle (s.drop p.length).toString
        for _ in [0:64] do
          if n.isAnonymous then return none
          if c.env.contains n then return some n
          n := n.getPrefix
  return none

/-- Command line of `--reach`. -/
structure Opts where
  /-- Programs given with `--exe NAME=MODULE` (then the release GUIs are not scanned). -/
  exes : List Group := []
  /-- Modules allowed with `--allow MODULE`, for every `--exe` program (the self-test). -/
  allow : List Name := []
  /-- The preview viewer of `gtkViewers` that is scanned instead (`--gtk NAME`), with its `exceptions`. -/
  gtk : Option Group := none
  /-- Shipped binaries, `--binary GROUP=FILE`. -/
  binaries : List (String × String) := []

/-- Parses the command line. -/
def parseArgs : List String → Opts → Except String Opts
  | [], o => .ok o
  | "--exe" :: a :: r, o => match a.splitOn "=" with
    | [n, m] => parseArgs r { o with exes := o.exes ++ [⟨n, [m.toName], [`main]⟩] }
    | _ => .error s!"--exe expects NAME=MODULE, got {a}"
  | "--gtk" :: a :: r, o => match gtkViewers.find? (·.name == a) with
    | some g => parseArgs r { o with gtk := some g }
    | none => .error s!"--gtk expects one of {gtkViewers.map (·.name)}, got {a}"
  | "--allow" :: a :: r, o => parseArgs r { o with allow := o.allow ++ [a.toName] }
  | "--binary" :: a :: r, o => match a.splitOn "=" with
    | [n, f] => parseArgs r { o with binaries := o.binaries ++ [(n, f)] }
    | _ => .error s!"--binary expects GROUP=FILE, got {a}"
  | a :: _, _ => .error s!"unknown argument {a}"

/-- The names of `ns`, the first few in full. -/
def few (ns : Array Name) (k : Nat := 4) : String :=
  let l := ((ns.map toString).qsort (· < ·)).toList
  ", ".intercalate (l.take k) ++ (if l.length > k then s!", … ({l.length} in all)" else "")

/-- Entry point of `--reach`. Exit code 0: clean; 1: a path, a stale entry; 2: usage, not built. -/
def run (args : List String) : IO UInt32 := do
  let t0 ← IO.monoMsNow
  let o ← match parseArgs args {} with
    | .ok o => pure o
    | .error e => do IO.eprintln s!"reach: {e}"; return 2
  let release := o.exes.isEmpty && o.gtk.isNone
  let groups ← if release then
      pure [⟨"viewer", [`LeanPdfViewer], [`main]⟩, ⟨"macos-ffi", ← ffiModules, []⟩]
    else pure (o.gtk.toList ++ o.exes)
  let exceptions := if o.exes.isEmpty then exceptions else
    o.allow.map fun m => ⟨o.exes.map (·.name), .module m, "--allow"⟩
  let extra := match (← IO.getEnv "ENVSCAN_LIB") with
    | some d => [System.FilePath.mk d]
    | none => []
  initSearchPath (← findSysroot) extra
  let imports : Array Import := (groups.flatMap (·.modules)).toArray.map fun m => {module := m}
  let env ← try importModules imports {} 0
    catch e =>
      IO.eprintln s!"reach: cannot import the programs' modules ({e}); \
        run `lake build +LeanPdfViewer LeanPdfFfi` first, for --gtk the root of that viewer"
      return 2
  let deps := groups.foldl (fun d g => g.modules.foldl (·.erase ·) d) (← depModules env)
  let ours (m : Name) : Bool := deps.contains m || projectPrefixes.any (·.isPrefixOf m) ||
    groups.any (·.modules.contains m)
  let mut bad : Array String := #[]
  -- exports, by symbol
  let mut byMod : Std.HashMap Name (Array Name) := {}
  let mut exported : Std.HashMap String Name := {}
  for h : i in [0:env.header.moduleNames.size] do
    let m := env.header.moduleNames[i]
    unless ours m do continue
    let ns := (env.header.moduleData[i]?.map (·.constNames)).getD #[]
    byMod := byMod.insert m ns
    for n in ns do
      if let some s := getExportNameFor? env n then exported := exported.insert s.toString n
  let csimp := csimpOf env
  if csimp.isEmpty then bad := bad.push "no @[csimp] replacement found at all: the scan cannot follow them"
  let c : Ctx := { env, deps, exported, csimp }
  let c := { c with graph := c.graphOf (byMod.fold (fun acc _ ns => acc ++ ns) #[]) }
  let isAllowed (g : String) (n : Name) : Bool :=
    exceptions.any fun x => x.groups.contains g && c.has x.pat n
  -- the lists themselves: every name and pattern still means something
  if release then
    let all := byMod.fold (fun acc _ ns => acc ++ ns) #[]
    for n in mustCover do
      if !env.contains n then bad := bad.push s!"entry point {n} does not exist (renamed? fix mustCover)"
      else if (c.target? n).isNone then bad := bad.push s!"entry point {n} is covered by no target"
    for (p, _) in targets do
      if let .module `LeanPdf.Shell.App.Smoke := p then continue  -- viewer-test only
      unless all.any (c.has p) do bad := bad.push s!"target {p.show} matches nothing (renamed?)"
  for g in groups do
    let mods := (c.imports g.modules).toList.filter ours
    let mut exports : Array Name := #[]
    let mut inits : Array Name := #[]
    let mut values : Array Name := #[]
    for m in mods do
      for n in byMod.getD m #[] do
        if (getExportNameFor? env n).isSome then
          unless testOnlyExports.any (·.1 == n) do exports := exports.push n
        if let some f := getInitFnNameFor? env n then inits := inits.push f
        if let some f := getBuiltinInitFnNameFor? env n then inits := inits.push f
        if isIOUnitInitFn env n || isIOUnitBuiltinInitFn env n then inits := inits.push n
        match env.find? n with
        | some (.defnInfo d) =>
          if d.value.getUsedConstants.any (unsafeIO.contains ·) then inits := inits.push n
          else if isValueType env d.type then values := values.push n
        | some (.opaqueInfo d) =>
          if d.value.getUsedConstants.any (unsafeIO.contains ·) then inits := inits.push n
        | _ => pure ()
    for r in g.roots do
      unless env.contains r do bad := bad.push s!"{g.name}: root {r} not found"
    let parent := c.walk (g.roots.toArray ++ exports ++ inits)
    let hits := (parent.toArray.filterMap fun (n, _) => (c.target? n).map (n, ·)).qsort
      fun a b => a.1.toString < b.1.toString
    let forbidden := hits.filter fun (n, _) => !isAllowed g.name n
    IO.println s!"reach: {g.name} {g.modules}: from {g.roots.length} main, {exports.size} exports and \
      {inits.size} initialisers {parent.size} definitions are reachable, {hits.size} of them targets, \
      {hits.size - forbidden.size} allowed"
    -- a line with a shortest path for each kind of target (an entry point if one is reached) and
    -- for each further entry point
    let mut kinds : Array (String × Array Name) := #[]
    for (n, w) in forbidden do
      kinds := match kinds.findIdx? (·.1 == w) with
        | some i => kinds.modify i fun (w, ns) => (w, ns.push n)
        | none => kinds.push (w, #[n])
    let rank (n : Name) : Nat := ((pathTo parent n).splitOn " → ").length +
      if mustCover.contains n then 0 else 1000000
    let mut shown : NameSet := {}
    for (w, ns) in kinds do
      let first := ns.foldl (fun b n => if rank n < rank b then n else b) ns[0]!
      shown := shown.insert first
      bad := bad.push s!"{g.name}: reaches {first} ({w}; {ns.size} such): {pathTo parent first}"
    for n in mustCover do
      if parent.contains n && !isAllowed g.name n && !shown.contains n then
        bad := bad.push s!"{g.name}: reaches {n}: {pathTo parent n}"
    for x in exceptions do
      unless x.groups.contains g.name do continue
      let ns := hits.filterMap fun (n, _) => if c.has x.pat n then some n else none
      if ns.isEmpty then
        bad := bad.push s!"{g.name}: exception {x.pat.show} is stale: not reached (remove it)"
      else
        let on := c.walk ns
        let behind := (on.toArray.filter fun (n, _) =>
          (c.target? n).isSome && !c.has x.pat n).size
        IO.println s!"reach: {g.name}: exception {x.pat.show}: {ns.size} constants reached, \
          {behind} other targets behind them: {x.reason}"
    -- values computed at start
    let start := c.walk values
    let isOutside (n : Name) : Bool := unsafeIO.contains n || (isExtern env n && ours (c.modOf n))
    -- backwards from the outside to the values that can reach it, then forwards from those
    let mut callers : Std.HashMap Name (Array Name) := {}
    let mut back : Array Name := #[]
    for (n, _) in start do
      if isOutside n then back := back.push n
      for m in c.graph.getD n #[] do callers := callers.insert m ((callers.getD m #[]).push n)
    let reachOutside := { c with graph := callers }.walk back
    for v in values do
      unless reachOutside.contains v do continue
      let own := c.walk #[v]
      if let some (t, _) := own.toArray.find? fun (n, _) => (c.target? n).isSome then
        bad := bad.push s!"{g.name}: the value {v}, computed at start, can reach the outside, so it \
          may depend on it ({pathTo reachOutside v}, read backwards), and the target {t}: {pathTo own t}"
    let startHits := start.toArray.filter fun (n, _) => (c.target? n).isSome
    let entries := mustCover.filter start.contains
    IO.println s!"reach: {g.name}: {values.size} values are computed when the program starts, whatever \
      it opens; they refer to {startHits.size} targets, with fixed inputs only; entry points among \
      them: {if entries.isEmpty then "none" else few entries.toArray 5}"
    if release then
      for (n, sym, caller) in testOnlyExports do
        unless mods.contains (c.modOf n) || g.name != "macos-ffi" do
          bad := bad.push s!"test-only export {n}: not in {g.name} (stale)"
        if g.name != "macos-ffi" then continue
        if (getExportNameFor? env n).map toString != some sym then
          bad := bad.push s!"test-only export {n}: not exported as {sym} (stale)"
          continue
        let k := ((c.walk #[n]).toArray.filter fun (m, _) => (c.target? m).isSome).size
        if k == 0 then bad := bad.push s!"test-only export {n} reaches no target (stale: make it a root)"
        let users ← filesNaming "SRC/NATIVE" sym
        for f in users do
          bad := bad.push s!"test-only export {n} ({sym}) is named by {f}, which is no test"
        IO.println s!"reach: {g.name}: test-only export {sym}, called by {caller} alone: no root; \
          {k} targets behind it; in the static library; no code of the app names it, so the linker \
          drops it (checked by --binary)"
    -- the shipped binary
    for (bg, file) in o.binaries do
      unless bg == g.name do continue
      let nm ← IO.Process.output { cmd := "nm", args := #[file] }
      if nm.exitCode != 0 then
        bad := bad.push s!"{g.name}: nm {file} failed: {nm.stderr}"
        continue
      let prefixes := (mods.map fun m => mkPackageSymbolPrefix
        ((env.getModuleIdx? m).bind env.getModulePackageByIdx?)).eraseDups
      let mut live : NameSet := {}
      let mut odd : NameSet := {}
      let mut startCode : NameSet := {}
      -- of these functions the program has more than lambdas; `lambdas`: targets of which it has none
      let mut whole : NameSet := {}
      let mut lambdas : NameSet := {}
      for l in nm.stdout.splitOn "\n" do
        let [_, kind, sym] := l.splitOn " " | continue
        for (_, e, _) in testOnlyExports do
          if sym == e || sym == "_" ++ e then
            bad := bad.push s!"{g.name}: {file} contains the test-only export {e}"
        unless kind == "T" || kind == "t" do continue
        -- a constant subexpression, which the functions of a module share: no code of this function
        if ["___closed__", "___boxed__const__"].any fun t => (sym.splitOn t).length > 1 then continue
        let some n := c.constOf prefixes sym | continue
        let isLambda := (sym.splitOn "___lam__").length > 1
        unless isLambda do whole := whole.insert n
        if parent.contains n then live := live.insert n
        else if (c.target? n).isSome && !isAllowed g.name n then
          if start.contains n then startCode := startCode.insert n
          else if isLambda then lambdas := lambdas.insert n
          else odd := odd.insert n
      -- Functions of a module share equal closures (`fun e => e.page`) through one constant, so a
      -- lambda can be linked for another function, under the name of one that is not in the program.
      -- What such a lambda calls is a function with a symbol of its own, and is judged by that.
      for n in lambdas do if whole.contains n then odd := odd.insert n
      let shared := lambdas.toArray.filter (!whole.contains ·)
      unless shared.isEmpty do
        IO.println s!"reach: {g.name}: {file}: only lambdas, shared with other functions, of \
          {few shared 12}"
      if live.toList.length < 100 then
        bad := bad.push s!"{g.name}: {file} shows only {live.toList.length} reachable functions \
          (stripped?): the check sees nothing"
      unless odd.isEmpty do
        bad := bad.push s!"{g.name}: {file} contains code of targets that no root and no value \
          computed at start reaches: {few odd.toArray 12}"
      IO.println s!"reach: {g.name}: {file}: {live.toList.length} reachable functions in the symbol \
        table; code of {startCode.toList.length} targets, all used by values computed at start"
  for (bg, _) in o.binaries do
    unless groups.any (·.name == bg) do bad := bad.push s!"--binary {bg}: no such program"
  let ms := (← IO.monoMsNow) - t0
  for b in bad do IO.println s!"reach: VIOLATION {b}"
  if bad.isEmpty then
    IO.println s!"hygiene: reach scan OK ({targets.length} target patterns, {ms} ms)"
    return 0
  IO.println s!"reach: {bad.size} violation(s) ({ms} ms)"
  return 1

end Reach

/-- `envscan.lean --reach …`: the reach scan; else the scan of the strict modules given. -/
def main (args : List String) : IO UInt32 :=
  match args with
  | "--reach" :: r => Reach.run r
  | _ => strictMain args
