/-
Environment scan of the strict modules (Plan.md section 3 rule 3; tasks 13.9 and 18.5, issue #43).
Run by `SRC/TOOLS/check-hygiene.sh` after `SRC/LEAN/TOOLS/axioms.lean`:

    lake env lean --run SRC/LEAN/TOOLS/envscan.lean MODULE...

The module names are the strict modules, printed by `python3 -I SRC/TOOLS/hygiene.py modules`
(CODE's `Core/`, `Repair`, `Api`, `Quarantine/`; all of SPECS and PROOFS), so the source scan and this scan share one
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
its `.olean` is not under `<sysroot>/lib/lean`; at the pin, the 47 modules of the `jpeg2000`
package) that is reachable from the strict modules' constants along `SRC/LEAN/TOOLS/capscan.lean`'s code
edges: the constants a definition's or opaque constant's value mentions, its `@[implemented_by]`
target, and `f._unsafe_rec` (the compiled body of a `partial def`). Such violations are printed
with a `[dependency]` tag. Exceptions are named one by one in `depAllowed` with their reason and
printed on every run (empty at the pin); there is no blanket skip.

What it does not see (stated in README and SRC/DOC/safety.md): for the strict modules' own
constants only *direct* references are checked for the run-time rules (a strict definition calling
a non-strict project function that panics, or a toolchain library function that panics
internally, passes; axioms, by contrast, are followed transitively); in the dependency, only the
constants reached along code edges are judged (a dependency constant mentioned only in a type or
a proof, which never runs, is not; nor are dependency constants the strict modules do not reach);
toolchain (`Init`/`Std`/`Lean`) code is trusted, not scanned; code that runs at **elaboration time** and leaves
no constant (`#eval`, `run_cmd`, a custom elaborator or macro defined in a non-strict module);
options that change checking without leaving a trace (`set_option debug.skipKernelTC`, which
the source scan rejects literally but a macro can emit; SRC/TOOLS/lean4lean-check.sh re-checks the
kernel terms).

It prints the counts and exits 1 when anything is found.  `ENVSCAN_LIB` (optional) names an extra
directory searched for `.olean`s first; the fixtures (`SRC/TOOLS/test-hygiene.sh`) use it.  This
file is outside the library and is never imported.

This is the strict-module part of Phase 13's `SRC/LEAN/TOOLS/envscan.lean` (PR #25, not on main),
extended by task 18.5 with the run-time reference rule and the `native_decide` label; whichever
lands second folds the two (the reach guard and the capability scan live there and in
`SRC/LEAN/TOOLS/capscan.lean`).
-/
import Lean
open Lean

/-- Constants of a strict module that may mention `IO` (the optional file helper of the library
facade; `Api.lean` documents it as the only `IO` of the module). -/
def ioAllowed : List Name := [`SafePdf.Api.openFile]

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
toolchain's `lib/lean` is a **dependency** module (the pinned `jpeg2000` package; in the
fixtures, the planted `PlantedDep.*` modules). -/
def projectPrefixes : List Name :=
  [`SafePdf, `SafePdfSpec, `SafePdfProof, `MODELS, `SPECS_FOR_HUMANS, `SECONDARY_SPECS]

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

/-- The code edges of `SRC/LEAN/TOOLS/capscan.lean`'s graph (`nodeOf`): the constants a definition's or
opaque constant's **value** mentions, its `@[implemented_by]` target, and `n._unsafe_rec` when it
exists (the compiled body of a `partial def`, linked by name only). -/
def codeEdges (env : Environment) (n : Name) (ci : ConstantInfo) : Array Name :=
  let vals : Array Name := match ci with
    | .defnInfo d => d.value.getUsedConstants
    | .opaqueInfo d => d.value.getUsedConstants
    | _ => #[]
  let vals := match Compiler.getImplementedBy? env n with
    | some impl => vals.push impl
    | none => vals
  let ur := Name.str n "_unsafe_rec"
  if env.contains ur then vals.push ur else vals

/-- The dependency constants reached from `roots` along `codeEdges`. The walk follows project
and dependency constants only: a toolchain constant (`Init`, `Std`, `Lean`) cannot refer back to
a package that imports it. -/
def depClosure (env : Environment) (deps : NameSet) (roots : Array Name) : Array Name := Id.run do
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
    for r in codeEdges env n ci do
      unless seen.contains r do
        seen := seen.insert r
        if follow r then todo := todo.push r
  return out

/-- Exceptions for **dependency** constants, by name, each with its module and the reason it
is accepted (empty: the closure reached from the strict modules has no violation at the pin).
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
on `partialAllowed` (a `partial` there is counted, not reported). -/
def checkConst (env : Environment) (memo : Std.HashMap Name NameSet) (c : Counts)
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
  unless ioAllowed.contains nm do
    let inBody := match ci with
      | .defnInfo v => mentionsIO v.value
      | _ => false
    if mentionsIO ci.type || inBody then
      bad := bad.push s!"{at_}: IO/BaseIO/EIO/ST in a type"
  return (bad, c, memo')

def main (mods : List String) : IO UInt32 := do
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
  for (nm, ci) in env.constants.map₁.toList do
    let some mi := env.getModuleIdxFor? nm | continue
    let mn := env.header.moduleNames[mi.toNat]!
    unless strict.contains mn do continue
    roots := roots.push nm
    let ok := (partialAllowed.find? (·.1 == nm)).isSome
    let (b, cs', memo') := checkConst env memo cs nm ci s!"{nm} ({mn})" ok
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
  let closure := depClosure env deps roots
  let mut dc : Counts := {}
  let mut depMods : NameSet := {}
  let mut depExcused : Array String := #[]
  let mut depSeen : NameSet := {}
  for nm in closure do
    let some ci := env.find? nm | continue
    let some mi := env.getModuleIdxFor? nm | continue
    let mn := env.header.moduleNames[mi.toNat]!
    depMods := depMods.insert mn
    let (b, dc', memo') := checkConst env memo dc nm ci s!"[dependency] {nm} ({mn})" false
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
