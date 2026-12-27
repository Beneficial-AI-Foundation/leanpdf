import Lean

/-!
# Capability scan (task 17.3b; Plan.md §6 "Phase 17 — Capability theorems")

Ledger Decisions "2026-12-10 (17.1)" §1, §6 and §7. Phase 17 makes the shell's effects Lean
values (`LeanPdf.Shell.Effect`) run by one trusted interpreter (`LeanPdf.Shell.Run`, plus any
`LeanPdf.Shell.Run.*` submodule). This scan enforces, on every hygiene run, that the shipped
executables reach capability-bearing IO **only** through that interpreter. It stands in for
Phase 13's `SRC/LEAN/TOOLS/envscan.lean` (PR #25, not on main); whichever lands second folds the two.

Run from the repository root after the executables' root modules are built:

    lake env lean --run SRC/LEAN/TOOLS/capscan.lean              # viewer, worker, inspect, LeanPdfFfi,
                                                                 # and viewer-gtk when it is built
    lake env lean --run SRC/LEAN/TOOLS/capscan.lean --selftest   # synthetic-graph unit cases
    lake env lean --run SRC/LEAN/TOOLS/capscan.lean --emit-policy  # the C-API policy lines needed now

`SRC/TOOLS/check-hygiene.sh` builds the three root modules' `.olean`s (no Tk needed: only
linking `viewer` needs Tk) and the `LeanPdfFfi` library, runs the first two commands above,
then the planted-module fixtures (`SRC/TOOLS/capscan-fixtures/run.sh`). Exit code 0 = clean,
1 = violation, stale allowlist entry or C-API policy breach, 2 = usage or missing `.olean`.

## What is scanned

Coverage (Decisions §6): the shipped Lean executables `viewer` (root `LeanPdfViewer`),
`worker` (`LeanPdfWorker`) and `inspect` (`LeanPdfInspect`). The test-only executables
`tests`, `fuzz`, `worker-probe` and the future `viewer-test` are **not** scanned: they are
never shipped and drive the shipped code from outside (the probe deliberately opens sockets).
`extract` is an example client of the library API, not a shipped executable, and is not
scanned either.

The C API (`lean_lib LeanPdfFfi`, the `ffiModules` of `lakefile.lean`, linked into LeanPdf.app)
is scanned too, under a different rule (task 18.4, section "The C API" below).

For each executable the scan imports its root module's environment and walks the constants
reachable from:
* `main`;
* every `@[export]` declared in a project module of that environment (C code calls it: the Tk
  shim's `leanpdf_gui_dispatch`);
* every `initialize`/`[init]` function declared in a project or **dependency** module of that
  environment (they run at startup whether or not `main` reaches them; dependencies since task
  22.6);
* every project or dependency constant that references `unsafeBaseIO`/`unsafeEIO`/`unsafeIO` (a
  pure-typed closed term can run IO when the module is initialised).

A **dependency** module (task 22.6) is one that is neither a project module nor the toolchain's
own (its `.olean` lies outside `<sysroot>/lib/lean`). This includes modules loaded from
`jpeg2000` and `jbig2`. Each executable's report gives how many of its reachable constants lie in
dependency modules.

Edges are the constants a definition's **value** mentions (types are erased at run time and
proofs never run), plus what the compiler puts in their place (task 29.13a): the
`@[implemented_by]` target, the `@[csimp]` replacement, the Lean function with `@[export sym]` for
an `@[extern "sym"]`, and `f._unsafe_rec` for an `f` that has one, and back from it to `f` (its
calls name the twins of the functions it calls). The twin matters: a `partial def f` is an `opaque` whose value is a dummy inhabitant; the
compiler takes its code from the unsafe definition `f._unsafe_rec`, linked by name only (no
attribute), so a scan that followed values alone would miss every partial def.
Compiler-generated auxiliary constants (`_private.*`, `match_*`, `_unsafe_rec`, `_spec*`,
`_cstage*`, `proof_*`, instances, `_lambda*`) are ordinary constants of the module that
declares them, so they are attributed to that module (`Environment.getModuleIdxFor?`).

**The compiled code is checked against these edges** (task 29.13a). An `attribute [local csimp]`
changes the code of the rest of its section and leaves no entry in the `.olean`, so no list of
attributes is complete. But the `.olean` holds the compiled code (Lean's IR). For every reachable
project or dependency constant, each project or dependency constant and each capability that its
compiled code calls must be reachable from it along the edges; one that is not is a violation
("compiled code calls it"), in any module and for the C API as well.

## Capability primitives (Decisions §7)

A constant is a **primitive** when it is a `def`/`opaque` and either
1. its name starts with one of `capabilityPrefixes` (`IO.FS.*` incl. handles, streams and
   directories, `IO.Process.*`, the `System.FilePath` IO queries, `IO.getEnv`, stdio and
   `IO.print*`/`IO.eprint*`, `IO.getRandomBytes`, `IO.appPath`, `IO.currentDir`, `IO.sleep`,
   `IO.monoMsNow`/`IO.monoNanosNow`, `Std.Async.*`, `Std.Net.*`, `Std.Http.*`,
   `Std.Internal.UV.*`) **and** its type is effectful (mentions `IO`, `EIO`, `BaseIO` or
   `IO.RealWorld`; so `IO.FS.Mode` or a `Std.Net.SocketAddress` value is data, not a
   capability), or
2. it is `@[extern]` and either declared in a project or dependency module (whatever its type:
   our own C code, or a package's, can do anything; dependencies since task 22.6) or effectful. Pure library externs (`Nat.add`, `ByteArray.push`) are
   arithmetic, not capabilities. Effectful library externs that are not capabilities
   (Decisions §7: "refs and tasks are not capabilities") are listed in `notCapabilities`:
   `ST`/`IO.Ref` cells, tasks and promises, mutexes/channels/cancel tokens, heartbeats.

A library constant (any module outside the project) that reaches a primitive through library
code is **tainted** (e.g. a `Std.Time` helper that reads the zone database through `IO.FS`).

A **violation** is a reachable project constant, in a module that is not `LeanPdf.Shell.Run`
or below it, or a reachable dependency constant (task 22.6: neither decoder has its own
interpreter), whose value directly references a primitive or a tainted library constant. Project
modules are `LeanPdf.*` and the executables' root modules (`SRC/LEAN/APPS/*.lean`, so an `IO.println`
in `SRC/LEAN/APPS/*.lean`'s `main` counts as outside `Run`). The `@[extern]` declarations themselves
(`Shim`, `Sandbox`) are primitives, not violations; their callers outside `Run` are.

## The lean-gtk viewer (task 30.8; ledger Decision D30 (2), (5), (6))

`viewer-gtk` (root `LeanPdfViewerGtk`) is a fourth root, scanned when it is built, and the viewer for macOS
(root `LeanPdfViewerGtkMac`, task 30.16a) a fifth, on Linux too. It exists only
with the build option `gtk`; without it one line says that it was not scanned, and the three other
executables are judged as before (`--require viewer-gtk` turns the line into a failure).

* **lean-gtk is a dependency like any other** (D30 (2)): a reachable constant of a `LeanGtk` module
  that references a primitive, an `@[extern]` of lean-gtk included, is a violation, also when only
  `LeanPdf.Shell.Run*` calls it. So the interpreter declares its own `@[extern]`s on lean-gtk's C
  symbols, and the scan compares their types, borrow marks included, with lean-gtk's own
  declarations of the same symbols (`externPeers`): a wrong type would be undefined behaviour in C.
* **Local replacements in lean-gtk are followed** (`scanGraph`). lean-gtk uses `attribute [local csimp]`
  for speed. Its calls that only the compiled code shows are added to the graph and judged; the rule
  "compiled code calls it" stays as it is for every other module and executable.
* **Modules, not only constants** (`moduleFaults`): what an executable imports is linked and
  initialised even if `main` does not reach it. No `LeanGtk` module at all may be imported by an
  executable that is not the lean-gtk viewer (D30 (5)), which also means that none of its constants
  is reachable there. The lean-gtk viewer may import neither the umbrella `LeanGtk` nor a sound
  module (D30 (6)): one with `Audio`, `Pulse` or `Sound` in a component of its name. No scanned
  executable may import the test driver `LeanPdf.Shell.Gui.Test` (`guiTests`, task 30.15).

## The allowlist

`allowlist` names the modules still waiting to be ported to the effect layer, each with the
task that removes it. Violations in an allowlisted module are reported but do not fail.
An allowlisted module with no violation in any scanned executable is a **stale** entry and
fails the scan, so the list only shrinks honestly. **It must be empty at M17.**

## The C API (task 18.4)

The `LeanPdfFfi` exports are called straight from C (`SRC/NATIVE/macos/leanpdf_core.c`); they are plain
`IO`, not `App` programs, so no reference monitor stands in front of them and the "only through
`Run`" rule does not describe them. Instead each export's effects are **recorded**:
`SRC/TOOLS/capscan-ffi-policy.txt` gives, per C symbol, the capability classes it may reach
(`capClass`: `fs`, `fs.query`, `env`, `self-path`, `spawn`, `process`, `exit`, `stdio`, `clock`,
`random`, `net`, `async`, `extern:NAME`), and `[init:LeanPdfFfi]` those of the library's
initialisers. The scan imports the library's root modules (read from `lakefile.lean`) into one
environment, finds the exports **by attribute** (`exportsOf`), and computes for each the classes
of every primitive reachable from it in **any** module, `Run.*` included (`capsOf`). It fails
when an export has no policy line, reaches a class not on its line, or when a line is stale (a
class no longer reached, or no such export). Reachability is static: a closure stored in the
document handle is attributed to the export that builds it (`open_bytes`), not to the export
that later runs it.

## Fixtures

The decision procedure is the pure `check` over a `Graph` (constants → module, value
references, primitive reason) and the pure `judge` over its results and the allowlist. The
`--selftest` mode feeds them synthetic graphs (instant). `SRC/TOOLS/capscan-fixtures/run.sh`
compiles a few planted modules into a temporary directory with `lean -o` (seconds: they
import only `Init`/`Std`) and runs the real environment extraction on them through the
`--exe`/`--project`/`--run`/`--allow`/`--search` options below.

    --exe NAME=MODULE   scan this executable instead of the built-in three (repeatable)
    --gtk-exe NAME=MODULE  the same for an executable that is a lean-gtk viewer
    --require NAME      a target that is not built is a failure (for `viewer-gtk`)
    --only NAME         only this built-in target: an executable, `externs` or `LeanPdfFfi`. Without it the
                        scan starts itself once for each of them, one after the other, because all of them
                        in one process need more than 8 GB; a part without an answer is a failure
    --extern-peers M=P1,P2  compare the @[extern]s of module M with those of P1, P2 (repeatable;
                        with --exe, --gtk-exe or --ffi the built-in comparison is dropped)
    --project PREFIX    project module prefix (repeatable; replaces `LeanPdf` + the roots)
    --run PREFIX        interpreter module prefix (repeatable; replaces `LeanPdf.Shell.Run`)
    --allow MODULE      allowlist entry (repeatable; replaces the built-in allowlist, which
                        is also dropped whenever --exe is given)
    --search DIR        prepend DIR to the `.olean` search path
    --olean-dir DIR     where to look for the roots' `.olean`s (default `.lake/build/lib/lean`)
    --verbose           list every violation (default: only those outside the allowlist)
    --ffi NAME=M1,M2    scan this C-API library (its root modules) instead of `LeanPdfFfi`
                        (repeatable; --exe or --ffi drop every built-in target)
    --policy FILE       the C-API policy (default `SRC/TOOLS/capscan-ffi-policy.txt`)
    --emit-policy       print the policy lines the C-API exports need now, do not judge

This file is outside the library and is never imported.
-/

open Lean

namespace Capscan

/-! ## Configuration -/

/-- A shipped executable: its Lake name and its root module. -/
structure Exe where
  /-- The `lean_exe` name in `lakefile.lean`. -/
  name : String
  /-- The root module, whose `main` is the entry point. -/
  root : Name
  /-- Is it a lean-gtk viewer (task 30.8)? Only such an executable may import lean-gtk. -/
  gtk : Bool := false
  deriving Inhabited

/-- The shipped executables (Decisions 17.1 §6). Test-only executables are not listed. -/
def shippedExes : List Exe :=
  [{ name := "viewer", root := `LeanPdfViewer }, { name := "worker", root := `LeanPdfWorker },
   { name := "inspect", root := `LeanPdfInspect }]

/-- The lean-gtk viewer (task 30.8), built only with the option `gtk`. -/
def gtkViewer : Exe := { name := "viewer-gtk", root := `LeanPdfViewerGtk, gtk := true }

/-- The same for macOS (task 30.16a). No Lake executable has this root: `SRC/NATIVE/macos/gtk/build.sh` links it. -/
def gtkViewerMac : Exe := { name := "viewer-gtk (macOS)", root := `LeanPdfViewerGtkMac, gtk := true }

/-- The same for Windows (task 30.17a), linked by the Lake target `windowsGtkApp`. -/
def gtkViewerWin : Exe := { name := "viewer-gtk (Windows)", root := `LeanPdfViewerGtkWin, gtk := true }

/-- All of them. -/
def gtkViewers : List Exe := [gtkViewer, gtkViewerMac, gtkViewerWin]

/-- The root of lean-gtk's modules; as a module, its umbrella. -/
def toolkitRoot : Name := `LeanGtk

/-- Interpreter modules whose `@[extern]`s stand on lean-gtk's C symbols, with the lean-gtk modules
that declare the same symbols (D30 (2)). -/
def externPeers : List (Name × List Name) :=
  [(`LeanPdf.Shell.Run.Display,
    [`LeanGtk.Driver.Posix, `LeanGtk.Driver.Shm, `LeanGtk.Driver.Assets]),
   (`LeanPdf.Shell.Run.DisplayMac, [`LeanGtk.Driver.Mac, `LeanGtk.Driver.Assets]),
   (`LeanPdf.Shell.Run.DisplayWin, [`LeanGtk.Driver.Win, `LeanGtk.Driver.Assets])]

/-- The interpreter modules: `LeanPdf.Shell.Run` and its submodules (Decisions 17.1 §1). -/
def runPrefixes : List Name := [`LeanPdf.Shell.Run]

/-- **The allowlist** (must be empty at M17): modules that still use raw capability IO
outside `LeanPdf.Shell.Run`, one per line, with the task that ports them to the effect layer
(the module's violation count on 2026-12-10, all three executables together, in the comment).
An entry whose module no longer violates is reported as stale and fails the scan. -/
def allowlist : List (Name × String) := [
  -- ALLOWLIST-BEGIN (one module per line: module, task that removes it; -- count (executables))
  -- (empty since task 17.4b: every shipped executable reaches capability IO only through Run)
  -- ALLOWLIST-END
]

/-- Name prefixes of capability-bearing primitives (Decisions 17.1 §7). A constant under one of
these prefixes is a primitive when its type is effectful (`effectfulType`). -/
def capabilityPrefixes : List Name := [
  `IO.FS, `IO.Process,
  `System.FilePath.pathExists, `System.FilePath.isDir, `System.FilePath.readDir,
  `System.FilePath.metadata, `System.FilePath.walkDir,
  `IO.getEnv,
  `IO.getStdin, `IO.getStdout, `IO.getStderr, `IO.setStdin, `IO.setStdout, `IO.setStderr,
  `IO.print, `IO.println, `IO.eprint, `IO.eprintln,
  `IO.getRandomBytes, `IO.appPath, `IO.appDir, `IO.currentDir, `IO.sleep,
  `IO.monoMsNow, `IO.monoNanosNow,
  `Std.Async, `Std.Net, `Std.Http, `Std.Internal.UV]

/-- Effectful library externs that are not capabilities (Decisions 17.1 §7: refs and tasks are
not capabilities): mutable cells, tasks, promises, synchronisation, heartbeats. A name here is
exempt together with everything below it. -/
def notCapabilities : List Name := [
  `ST.Prim, `IO.mkRef, `IO.Ref,
  `IO.asTask, `IO.mapTask, `IO.mapTasks, `IO.bindTask, `IO.bindTasks, `IO.wait, `IO.waitAny,
  `BaseIO.asTask, `BaseIO.mapTask, `BaseIO.mapTasks, `BaseIO.bindTask, `BaseIO.bindTasks,
  `EIO.asTask, `EIO.mapTask, `EIO.mapTasks, `EIO.bindTask, `EIO.bindTasks,
  `IO.cancel, `IO.checkCanceled, `IO.getTaskState, `IO.hasFinished, `IO.Promise,
  `IO.CancelToken, `IO.Mutex, `IO.BaseMutex, `IO.Condvar, `IO.Channel, `Std.Mutex,
  `Std.BaseMutex, `Std.Condvar, `Std.Channel, `Std.CloseableChannel,
  `IO.getNumHeartbeats, `IO.addHeartbeats]

/-- Constants whose use marks a closed term that can run IO at module initialisation. -/
def unsafeIOConsts : List Name := [`unsafeBaseIO, `unsafeEIO, `unsafeIO]

/-- Scan parameters: which modules are the project's, which are the interpreter, the
allowlist. -/
structure Config where
  /-- Module prefixes of the project (violations are only reported in these modules). -/
  project : List Name
  /-- Module prefixes of the interpreter (capability IO allowed). -/
  run : List Name
  /-- Allowlisted modules (with the task that removes each). -/
  allow : List (Name × String)
  /-- Dependency modules (task 22.6): modules of the environment that are neither project
  modules nor the toolchain's own (`Init`, `Std`, `Lean`, `Lake`, whose `.olean`s lie under the
  sysroot's `lib/lean`). Includes loaded modules of `jpeg2000` and `jbig2`. Filled per
  environment by `depModules`. -/
  deps : Std.HashSet Name := {}
  deriving Inhabited

/-- `n` is `p` or lies below `p`, component-wise (`LeanPdf.Shell.Runner` is not below
`LeanPdf.Shell.Run`). -/
def under (ps : List Name) (n : Name) : Bool := ps.any (·.isPrefixOf n)

/-- Is module `m` a project module? -/
def Config.isProject (c : Config) (m : Name) : Bool := under c.project m

/-- Is module `m` an interpreter module? -/
def Config.isRun (c : Config) (m : Name) : Bool := under c.run m

/-- Is module `m` a dependency module (task 22.6)? -/
def Config.isDep (c : Config) (m : Name) : Bool := c.deps.contains m

/-- Is a constant of module `m` judged by `check`: a project module outside the interpreter, or
a dependency module (neither pinned decoder has its own interpreter, so any capability
reached there is a violation)? -/
def Config.judged (c : Config) (m : Name) : Bool :=
  (c.isProject m && !c.isRun m) || c.isDep m

/-! ## The pure core: constant graph, reachability, violations -/

/-- One constant of the graph. -/
structure Node where
  /-- The module that declares it. -/
  module : Name
  /-- Constants its value references, plus its `@[implemented_by]` target and `_unsafe_rec`
  body. -/
  refs : Array Name
  /-- Why it is a capability primitive, if it is one. -/
  prim? : Option String := none
  deriving Inhabited

/-- A constant graph. Names without a node are leaves (no value, nothing to follow). -/
abbrev Graph := Std.HashMap Name Node

/-- A project constant outside the interpreter that directly references a capability. -/
structure Violation where
  /-- The offending constant. -/
  const : Name
  /-- Its module. -/
  module : Name
  /-- The primitive or tainted library constant it references. -/
  target : Name
  /-- Why `target` is a capability (for a tainted constant: the primitive it reaches). -/
  why : String
  deriving Inhabited, BEq

/-- The result of scanning one executable. -/
structure Result where
  /-- Number of constants reachable from the roots. -/
  reached : Nat
  /-- The violations, in discovery order. -/
  violations : Array Violation
  /-- Reachable constants declared in dependency modules (task 22.6). -/
  depReached : Nat := 0
  /-- Dependency modules declaring at least one reachable constant. -/
  depModsReached : Nat := 0
  /-- Dependency modules in the environment. -/
  depMods : Nat := 0
  /-- Imported modules that may not be there, with the reason (`moduleFaults`). -/
  faults : Array (Name × String) := #[]
  /-- Edges found only in lean-gtk's compiled code (`scanGraph`). -/
  followed : Nat := 0
  deriving Inhabited

/-- Breadth-first closure of `roots` over `refs` (with a visited set; terminates because the
`fuel` bound is the graph size plus the roots, and each step marks a new name). -/
def reach (g : Graph) (roots : Array Name) : Std.HashSet Name := Id.run do
  let mut seen : Std.HashSet Name := {}
  let mut todo : Array Name := #[]
  for r in roots do
    unless seen.contains r do
      seen := seen.insert r
      todo := todo.push r
  let mut i := 0
  -- every iteration consumes one queued name; each name is queued once
  for _ in [0:g.size + roots.size + 1] do
    if h : i < todo.size then
      let n := todo[i]
      i := i + 1
      if let some nd := g[n]? then
        for r in nd.refs do
          unless seen.contains r do
            seen := seen.insert r
            todo := todo.push r
    else break
  return seen

/-- The tainted constants among `seen`: the primitives, and every library (non-project)
constant that reaches a tainted one through its references. Maps each to the reason
(a primitive's reason, or `reaches <primitive>`). -/
def taint (cfg : Config) (g : Graph) (seen : Std.HashSet Name) : Std.HashMap Name String :=
  Id.run do
  -- reverse edges among reachable library constants
  let mut rev : Std.HashMap Name (Array Name) := {}
  let mut out : Std.HashMap Name String := {}
  let mut todo : Array Name := #[]
  for n in seen do
    let some nd := g[n]? | continue
    if let some w := nd.prim? then
      out := out.insert n w
      todo := todo.push n
    if !cfg.isProject nd.module then
      for r in nd.refs do
        rev := rev.insert r ((rev.getD r #[]).push n)
  let mut i := 0
  for _ in [0:seen.size + 1] do
    if h : i < todo.size then
      let n := todo[i]
      i := i + 1
      let why := match g[n]? with
        | some { prim? := some w, .. } => s!"reaches {n}, {w}"
        | _ => out.getD n ""
      for p in rev.getD n #[] do
        unless out.contains p do
          out := out.insert p why
          todo := todo.push p
    else break
  return out

/-- **The check.** Reach from `roots`, taint, then every reachable project constant outside
the interpreter that references a tainted constant is a violation. -/
def check (cfg : Config) (g : Graph) (roots : Array Name) : Result := Id.run do
  let seen := reach g roots
  let bad := taint cfg g seen
  let mut vs : Array Violation := #[]
  for n in seen do
    let some nd := g[n]? | continue
    unless cfg.judged nd.module do continue
    for r in nd.refs do
      if let some why := bad[r]? then
        vs := vs.push { const := n, module := nd.module, target := r, why }
  let sorted := vs.qsort fun a b =>
    a.module.toString < b.module.toString ||
      (a.module == b.module && a.const.toString < b.const.toString) ||
      (a.module == b.module && a.const == b.const && a.target.toString < b.target.toString)
  let mut depReached := 0
  let mut depMs : Std.HashSet Name := {}
  for n in seen do
    let some nd := g[n]? | continue
    if cfg.isDep nd.module then
      depReached := depReached + 1
      depMs := depMs.insert nd.module
  return { reached := seen.size, violations := sorted, depReached,
           depModsReached := depMs.size, depMods := cfg.deps.size }

/-- Is `m` one of lean-gtk's sound modules (D30 (6): `Audio`, `Backend.Audio`, `Backend.Pulse`,
`Driver.*Audio`, and what else has sound in its name)? -/
def isSound (m : Name) : Bool :=
  under [toolkitRoot] m && m.components.any fun c =>
    ["Audio", "Pulse", "Sound"].any fun w => (c.toString.splitOn w).length > 1

/-- The modules of `viewer-gtk-test` (task 30.15): test code, which no scanned executable may import. -/
def guiTests : Name := `LeanPdf.Shell.Gui.Test

/-- **The rules on imported modules** (module doc, "The lean-gtk viewer"): the modules `mods` of an
executable that may not be there, each with the reason. `gtk`: it is a lean-gtk viewer. -/
def moduleFaults (gtk : Bool) (mods : Array Name) : Array (Name × String) :=
  mods.filterMap fun m =>
    if under [guiTests] m then some (m, "the test driver of the lean-gtk viewer (viewer-gtk-test), never shipped")
    else if !under [toolkitRoot] m then none
    else if !gtk then some (m, "a lean-gtk module in an executable that is not the lean-gtk viewer")
    else if m == toolkitRoot then some (m, "the umbrella of lean-gtk")
    else if isSound m then some (m, "a sound module of lean-gtk")
    else none

/-- The verdict over all scanned executables. -/
structure Verdict where
  /-- Violations in modules not on the allowlist (fail). -/
  unlisted : Array (String × Violation)
  /-- Allowlisted modules with their violation count (all executables together). -/
  listed : Array (Name × Nat)
  /-- Allowlisted modules that no longer violate anywhere (fail). -/
  stale : Array Name
  /-- Imported modules that may not be there, all executables together (fail). -/
  faults : Nat := 0
  deriving Inhabited

/-- Did the scan pass? -/
def Verdict.ok (v : Verdict) : Bool := v.unlisted.isEmpty && v.stale.isEmpty && v.faults == 0

/-- Judge the per-executable results against the allowlist. `complete` is false when an
executable was skipped; staleness is then not judged (a skipped executable may hold the
module's only violations). -/
def judge (cfg : Config) (rs : Array (String × Result)) (complete : Bool) : Verdict := Id.run do
  let allowed := cfg.allow.map (·.1)
  let mut unlisted := #[]
  for (e, r) in rs do
    for v in r.violations do
      unless allowed.contains v.module do unlisted := unlisted.push (e, v)
  let mut listed := #[]
  let mut stale := #[]
  for m in allowed do
    -- count distinct (constant, target) pairs; the same constant is reached from several exes
    let mut pairs : Std.HashSet (Name × Name) := {}
    for (_, r) in rs do
      for v in r.violations do
        if v.module == m then pairs := pairs.insert (v.const, v.target)
    listed := listed.push (m, pairs.size)
    if pairs.size == 0 && complete then stale := stale.push m
  return { unlisted, listed, stale, faults := rs.foldl (fun n (_, r) => n + r.faults.size) 0 }

/-! ## The C API: exports under a recorded effect policy (task 18.4) -/

/-- The capability class of primitive `p` (module doc, "The C API"). `own` says `p` is declared
in a project module (then it is one of our `@[extern]`s, which can do anything in C, and is
named individually). -/
def capClass (p : Name) (own : Bool) : String :=
  let s := p.toString
  let has (t : String) := (s.splitOn t).length > 1
  let netish := has "TCP" || has "UDP" || has "DNS" || has "Socket" || has "socket"
  if own then s!"extern:{s}"
  else if under [`Std.Net, `Std.Http] p then "net"
  else if under [`Std.Async, `Std.Internal.UV, `Std.Internal.Async] p then
    if netish then "net" else "async"
  else if under [`IO.Process.spawn, `IO.Process.output, `IO.Process.run, `IO.Process.Child] p then
    "spawn"
  else if under [`IO.Process.exit] p then "exit"
  else if under [`IO.Process] p then "process"
  else if under [`IO.FS.Stream, `IO.getStdin, `IO.getStdout, `IO.getStderr, `IO.setStdin,
      `IO.setStdout, `IO.setStderr, `IO.print, `IO.println, `IO.eprint, `IO.eprintln] p then "stdio"
  else if under [`System.FilePath.pathExists, `System.FilePath.isDir,
      `System.FilePath.metadata, `IO.FS.Handle.isTty] p then "fs.query"
  else if under [`System.FilePath.readDir, `System.FilePath.walkDir, `IO.FS] p then "fs"
  else if under [`IO.getEnv] p then "env"
  else if under [`IO.appPath, `IO.appDir, `IO.currentDir] p then "self-path"
  else if under [`IO.monoMsNow, `IO.monoNanosNow, `IO.sleep, `Std.Time.Timestamp.now,
      `Std.Time.Timestamp.getSystemTime, `Std.Time.PlainDateTime.now, `Std.Time.ZonedDateTime.now] p then "clock"
  else if under [`IO.getRandomBytes] p then "random"
  else s!"extern:{s}"

/-- The capability classes reached from `roots` in `g`, each with one primitive that
witnesses it (sorted by class). Every reachable primitive counts, **in any module**: an export
is called straight from C, with no reference monitor in front of it, so a primitive inside
`LeanPdf.Shell.Run.*` reached from an export is as much the export's capability as one in its
own module. -/
def capsOf (cfg : Config) (g : Graph) (roots : Array Name) : Array (String × Name) := Id.run do
  let seen := reach g roots
  let mut m : Std.HashMap String Name := {}
  for n in seen do
    let some nd := g[n]? | continue
    if nd.prim?.isSome then
      let c := capClass n (cfg.isProject nd.module || cfg.isDep nd.module)
      match m[c]? with
      | some w => if n.toString < w.toString then m := m.insert c n
      | none => m := m.insert c n
  return m.toArray.qsort (·.1 < ·.1)

/-- One export of a C-API library (or its pseudo-export `[init:LIB]`: the library's
initialisers, run when the C side initialises the Lean modules) with the capability classes it
reaches. -/
structure ExportUse where
  /-- The C symbol (`@[export sym]`), or `[init:LIB]`. -/
  sym : String
  /-- The Lean constant (`.anonymous` for `[init:…]`). -/
  const : Name
  /-- Capability classes with a witness primitive. -/
  caps : Array (String × Name)
  deriving Inhabited

/-- A recorded policy: C symbol → the capability classes it may reach. -/
abbrev Policy := List (String × List String)

/-- Parse a policy file: one `SYMBOL CLASS…` per line (`SYMBOL -` for none), `#` comments.
A symbol given twice, or a line with no class and no `-`, is an error. -/
def parsePolicy (text : String) : Except String Policy := do
  let mut out : Policy := []
  let mut ln := 0
  for raw in text.splitOn "\n" do
    ln := ln + 1
    let line := ((raw.splitOn "#").headD "").trimAscii.toString
    if line.isEmpty then continue
    let ws := (line.splitOn " ").filter (!·.isEmpty)
    match ws with
    | sym :: rest@(_ :: _) =>
      if out.any (·.1 == sym) then throw s!"line {ln}: {sym} listed twice"
      out := out ++ [(sym, if rest == ["-"] then [] else rest)]
    | _ => throw s!"line {ln}: expected SYMBOL CLASS… or SYMBOL -"
  return out

/-- The verdict of the C-API exports against the policy. -/
structure PolicyVerdict where
  /-- Exports with no policy line (fail). -/
  unlisted : Array String
  /-- `(symbol, class)`: a class reached but not in the export's line (fail). -/
  excess : Array (String × String)
  /-- `(symbol, class)`: a class in the line no longer reached, or `(symbol, "(no such
  export)")` (fail: the policy only describes what exists). -/
  stale : Array (String × String)
  deriving Inhabited

/-- Did the exports pass? -/
def PolicyVerdict.ok (v : PolicyVerdict) : Bool :=
  v.unlisted.isEmpty && v.excess.isEmpty && v.stale.isEmpty

/-- **The policy judgement.** Each export must have a line, reach nothing outside it, and
reach everything in it; a line naming no export is stale. `complete` is false when a library
was skipped; lines naming no export are then not judged. -/
def judgePolicy (uses : Array ExportUse) (pol : Policy) (complete : Bool) : PolicyVerdict :=
  Id.run do
  let mut v : PolicyVerdict := { unlisted := #[], excess := #[], stale := #[] }
  for u in uses do
    match pol.find? (·.1 == u.sym) with
    | none => v := { v with unlisted := v.unlisted.push u.sym }
    | some (_, allowed) =>
      for (c, _) in u.caps do
        unless allowed.contains c do v := { v with excess := v.excess.push (u.sym, c) }
      for c in allowed do
        unless u.caps.any (·.1 == c) do v := { v with stale := v.stale.push (u.sym, c) }
  if complete then
    for (s, _) in pol do
      unless uses.any (·.sym == s) do v := { v with stale := v.stale.push (s, "(no such export)") }
  return v

/-! ## From a Lean environment to a graph -/

/-- The constants `ty` mentions include `IO`, `EIO`, `BaseIO` or `IO.RealWorld`. -/
def effectfulType (ty : Expr) : Bool :=
  ty.getUsedConstants.any fun c => c == ``IO || c == ``EIO || c == ``BaseIO || c == ``IO.RealWorld

/-- The module that declares `n` (`.anonymous` for the main module). -/
def moduleOf (env : Environment) (n : Name) : Name :=
  match env.getModuleIdxFor? n with
  | some i => env.header.moduleNames[i.toNat]?.getD .anonymous
  | none => .anonymous

/-- Why `n` is a capability primitive in `env`, if it is (module doc, "Capability
primitives"). -/
def primitive? (cfg : Config) (env : Environment) (n : Name) (ci : ConstantInfo) :
    Option String :=
  let isCode := match ci with
    | .defnInfo _ | .opaqueInfo _ => true
    | _ => false
  if !isCode || under notCapabilities n then none
  else
    let eff := effectfulType ci.type
    let m := moduleOf env n
    -- task 22.6: a dependency's `@[extern]` is foreign code too, whatever its type
    if isExtern env n && (cfg.isProject m || cfg.isDep m || eff) then some "@[extern]"
    else if under capabilityPrefixes n && eff then some "§7 name"
    else none

/-- What the compiler puts in the place of a constant and only an attribute elsewhere says
(task 29.13a). -/
structure Links where
  /-- `f` → the `g` of each `@[csimp] theorem : @f = @g`, of every module. Read from the modules'
  entries: `importModules` without `loadExts` leaves the extension's own state empty. -/
  csimp : Std.HashMap Name (Array Name) := {}
  /-- C symbol → the Lean function exported under it. -/
  exported : Std.HashMap String Name := {}
  /-- Function of lean-gtk → what only its compiled code calls (`scanGraph`). -/
  compiled : Std.HashMap Name (Array Name) := {}

/-- The links of `env`. -/
def linksOf (env : Environment) : Links := Id.run do
  let mut csimp : Std.HashMap Name (Array Name) := {}
  let mut exported : Std.HashMap String Name := {}
  for i in [0:env.header.moduleNames.size] do
    for e in Compiler.CSimp.ext.ext.getModuleEntries env i do
      let e := match e with
        | .global e => e
        | .scoped _ e => e
      csimp := csimp.insert e.fromDeclName ((csimp.getD e.fromDeclName #[]).push e.toDeclName)
    for (n, sym) in exportAttr.ext.getModuleEntries env i do
      exported := exported.insert sym.toString n
  return { csimp, exported }

/-- The graph node of a constant: module, value references and what the compiler puts in their
place (module doc, "What is scanned"), primitive. -/
def nodeOf (cfg : Config) (env : Environment) (l : Links) (n : Name) (ci : ConstantInfo) : Node :=
  let vals : Array Name := match ci with
    | .defnInfo d => d.value.getUsedConstants
    | .opaqueInfo d => d.value.getUsedConstants
    | _ => #[]
  let refs := match Compiler.getImplementedBy? env n with
    | some impl => vals.push impl
    | none => vals
  -- a `partial def f` is an `opaque f` compiled from `f._unsafe_rec` (by name, no attribute)
  let unsafeRec := Name.str n "_unsafe_rec"
  let refs := if env.contains unsafeRec then refs.push unsafeRec else refs
  let refs := match n with
    | .str base "_unsafe_rec" => refs.push base
    | _ => refs
  let refs := refs ++ l.csimp.getD n #[] ++ l.compiled.getD n #[]
  let refs := if isExtern env n then
      match (getExternNameFor env `c n).bind (l.exported[·]?) with
      | some f => refs.push f
      | none => refs
    else refs
  { module := moduleOf env n, refs, prim? := primitive? cfg env n ci }

/-- The graph of everything reachable from `roots` in `env` (only the reachable part is
materialised). -/
def graphOf (cfg : Config) (env : Environment) (l : Links) (roots : Array Name) : Graph := Id.run do
  let mut g : Graph := {}
  let mut todo := roots
  let mut i := 0
  let mut seen : Std.HashSet Name := Std.HashSet.ofArray roots
  -- each iteration consumes one queued name; each name is queued once
  while h : i < todo.size do
    let n := todo[i]
    i := i + 1
    let some ci := env.find? n | continue
    let nd := nodeOf cfg env l n ci
    g := g.insert n nd
    for r in nd.refs do
      unless seen.contains r do
        seen := seen.insert r
        todo := todo.push r
  return g

/-- The functions a compiled function body calls or puts into a closure. -/
partial def irCalls : IR.FnBody → Array Name
  | .vdecl _ _ e b =>
    let here := match e with
      | .fap f _ => #[f]
      | .pap f _ => #[f]
      | _ => #[]
    here ++ irCalls b
  | .jdecl _ _ v b => irCalls v ++ irCalls b
  | .case _ _ _ cs => cs.foldl (fun acc c => acc ++ irCalls c.body) #[]
  | .set _ _ _ b | .setTag _ _ b | .uset _ _ _ b | .sset _ _ _ _ _ b | .inc _ _ _ _ b
  | .dec _ _ _ _ b | .del _ b => irCalls b
  | _ => #[]

/-- What a module in Lean's module format (`module` in its first line) keeps outside its `.olean`: its
compiled code and its initialisers are in the files `.ir.sig` and `.ir` beside it. -/
structure Separate where
  /-- Module → its compiled declarations. -/
  code : Std.HashMap Name (Array IR.Decl) := {}
  /-- The functions its `initialize`s run, and those of `@[init]`. -/
  inits : Array Name := #[]

/-- The entries of one extension in a module file, as the type that extension writes. -/
private unsafe def entriesAsImpl (α : Type) (es : Array EnvExtensionEntry) : Array α := unsafeCast es
@[implemented_by entriesAsImpl]
private opaque entriesAs (α : Type) (es : Array EnvExtensionEntry) : Array α := #[]

/-- Reads the `.ir` files of the project's and the dependencies' modules. A module of that format
without the file is left out, and `unseenCalls` then reports each of its functions in the graph. -/
def separateOf (cfg : Config) (env : Environment) : IO Separate := do
  let mut out : Separate := {}
  for m in env.header.moduleNames do
    unless cfg.isProject m || cfg.isDep m do continue
    let some f ← try pure (some (← findOLean m)) catch _ => pure none | continue
    let ir := f.withExtension "ir"
    unless ← ir.pathExists do continue
    -- `.ir` may point into `.ir.sig`: the two are read together
    let sig := f.withExtension "ir.sig"
    let parts ← readModuleDataParts ((if ← sig.pathExists then #[sig] else #[]) ++ #[ir])
    for (ext, es) in parts.flatMap (·.1.entries) do
      if ext == IR.declMapExt.name then
        out := { out with code := out.code.insert m (out.code.getD m #[] ++ entriesAs IR.Decl es) }
      else if ext == regularInitAttr.ext.name || ext == builtinInitAttr.ext.name then
        for (n, f) in entriesAs (Name × Name) es do
          out := { out with inits := (out.inits.push n) ++ (if f.isAnonymous then #[] else #[f]) }
  return out

/-- **The compiled code against the graph** (module doc). `g` is the graph below `roots`. A
function the compiler made (`f._lam_0`, `f._at_.g.spec_0`, `f._closed_0`) is no constant: its
calls count for the constant that calls it. One of the toolchain's stands for the constant it is
named after. -/
def unseenCalls (cfg : Config) (env : Environment) (l : Links) (sep : Separate) (roots : Array Name)
    (g : Graph) :
    Array Violation := Id.run do
  let ours (m : Name) : Bool := cfg.isProject m || cfg.isDep m
  let mut code : Std.HashMap Name (Array Name) := {}
  let mut out : Array Violation := #[]
  for h : i in [0:env.header.moduleNames.size] do
    let m := env.header.moduleNames[i]
    unless ours m do continue
    for d in sep.code[m]?.getD (IR.declMapExt.getModuleEntries env i) do
      match d with
      | .fdecl f _ _ b _ => code := code.insert f (irCalls b)
      | .extern f .. =>
        -- a Lean `module` file keeps its code in an `.ir` file (`separateOf`); without that file the
        -- check would see nothing
        if g.contains f && !isExtern env f then
          out := out.push { const := f, module := m, target := f, why := "its compiled code is neither in the .olean nor in an .ir file" }
  let mut callsOf : Array (Name × Node × Array Name) := #[]
  for (n, nd) in g do
    unless ours nd.module && code.contains n do continue
    let mut seen : Std.HashSet Name := {n}
    let mut todo : Array Name := #[n]
    let mut calls : Array Name := #[]
    let mut i := 0
    -- each round takes one queued name; each name is queued once
    while h : i < todo.size do
      let f := todo[i]
      i := i + 1
      for c in code.getD f #[] do
        if seen.contains c then continue
        seen := seen.insert c
        if env.contains c then calls := calls.push c
        else
          -- `f._redArg` and `f._boxed` are `f` itself
          let base := match c with
            | .str b "_redArg" | .str b "_boxed" => if b != n && env.contains b then some b else none
            | _ => none
          if let some b := base then calls := calls.push b
          else if code.contains c then todo := todo.push c
          else
            let mut b := c
            while !b.isAnonymous && !env.contains b do b := b.getPrefix
            calls := calls.push (if b.isAnonymous then c else b)
    callsOf := callsOf.push (n, nd, calls.filter fun c => c != n && !nd.refs.contains c)
  -- the same graph, with what only the compiled code calls: which of that is a capability?
  let all := graphOf cfg env l (callsOf.foldl (fun acc (_, _, cs) => acc ++ cs) roots)
  let bad := taint cfg all (Std.HashSet.ofArray (all.toArray.map (·.1)))
  for (n, nd, calls) in callsOf do
    let calls := calls.filter fun c => ours (moduleOf env c) || bad.contains c || !env.contains c
    if calls.isEmpty then continue
    let below := reach all #[n]
    for c in calls do
      unless below.contains c do
        out := out.push { const := n, module := nd.module, target := c
                          why := "compiled code calls it, the definition does not: a local @[csimp]?" }
  return out

/-- The extra roots of an environment: `[init]` functions declared in project or dependency
modules (task 22.6: a dependency's initialisers run at startup too), and constants of those
modules that reference `unsafeBaseIO`/`unsafeEIO`/`unsafeIO`. -/
def startupRoots (cfg : Config) (env : Environment) : Array Name := Id.run do
  let mut out := #[]
  for h : i in [0:env.header.moduleNames.size] do
    let m := env.header.moduleNames[i]
    unless cfg.isProject m || cfg.isDep m do continue
    let some md := env.header.moduleData[i]? | continue
    for n in md.constNames do
      if let some f := getInitFnNameFor? env n then out := out.push f
      if isIOUnitInitFn env n then out := out.push n
      if let some ci := env.find? n then
        let vals := match ci with
          | .defnInfo d => d.value.getUsedConstants
          | .opaqueInfo d => d.value.getUsedConstants
          | _ => #[]
        if vals.any (unsafeIOConsts.contains ·) then out := out.push n
  return out

/-- The `@[export]`s declared in project modules of `env`, as `(C symbol, constant)`, sorted by
symbol. Found by attribute, so a new export is covered (and must get a policy line) without
editing this file. -/
def exportsOf (cfg : Config) (env : Environment) : Array (String × Name) := Id.run do
  let mut out := #[]
  for h : i in [0:env.header.moduleNames.size] do
    unless cfg.isProject env.header.moduleNames[i] do continue
    let some md := env.header.moduleData[i]? | continue
    for n in md.constNames do
      if let some s := getExportNameFor? env n then out := out.push (s.toString, n)
  return out.qsort (·.1 < ·.1)

/-- The dependency modules of `env` (task 22.6): not project modules, and their `.olean` is not
under the toolchain's `<sysroot>/lib/lean` (a module whose `.olean` cannot be found counts as a
dependency too). Needs the search path initialised. -/
def depModules (cfg : Config) (env : Environment) : IO (Std.HashSet Name) := do
  let tool := toString ((← findSysroot) / "lib" / "lean")
  let mut out : Std.HashSet Name := {}
  for m in env.header.moduleNames do
    if cfg.isProject m then continue
    let p ← try pure (some (← findOLean m)) catch _ => pure none
    match p with
    | some f => unless (toString f).startsWith tool do out := out.insert m
    | none => out := out.insert m
  return out

/-! ## Synthetic self-test (the pure core on hand-made graphs) -/

/-- A fixture configuration: project `P`, interpreter `P.Run`. -/
def fxCfg (allow : List Name := []) (deps : List Name := []) : Config :=
  { project := [`P], run := [`P.Run], allow := allow.map (·, "fixture"),
    deps := Std.HashSet.ofList deps }

/-- Build a graph from `(constant, module, refs, primitive?)` rows. -/
def mkGraph (rows : List (Name × Name × List Name × Option String)) : Graph :=
  rows.foldl (fun g (n, m, rs, p) => g.insert n { module := m, refs := rs.toArray, prim? := p }) {}

/-- The library half of every synthetic graph: a primitive `IO.FS.readFile`, a library helper
`Lib.slurp` that reaches it, and a harmless library function. -/
def libRows : List (Name × Name × List Name × Option String) := [
  (`IO.FS.readFile, `Init.System.IO, [], some "IO.FS.readFile"),
  (`Std.Net.connect, `Std.Net, [], some "Std.Net.connect"),
  (`Lib.slurp, `Lib, [`Lib.helper, `IO.FS.readFile], none),
  (`Lib.helper, `Lib, [], none),
  (`Lib.pure, `Lib, [`Lib.helper], none)]

/-- One synthetic case: its name, the graph, the roots, the allowlist, and the expected
`(violating constants, stale modules)`. -/
structure Case where
  /-- Shown in the output. -/
  name : String
  /-- The graph's project rows (library rows `libRows` are added). -/
  rows : List (Name × Name × List Name × Option String)
  /-- The allowlist. -/
  allow : List Name := []
  /-- Expected violating constants (sorted by module, then name). -/
  expectViol : List Name
  /-- Expected stale allowlist modules. -/
  expectStale : List Name := []
  /-- Dependency modules (task 22.6). -/
  deps : List Name := []
  /-- The roots (`main`, plus a dependency initialiser where the case needs one). -/
  roots : List Name := [`main]

/-- The synthetic cases. -/
def cases : List Case := [
  { name := "clean: main → Run → IO.FS.readFile"
    rows := [(`main, `P.App, [`P.Run.read, `Lib.pure], none),
             (`P.Run.read, `P.Run, [`IO.FS.readFile], none)]
    expectViol := [] },
  { name := "planted: main → helper → IO.FS.readFile outside Run"
    rows := [(`main, `P.App, [`P.helper], none),
             (`P.helper, `P.Shell.Viewer, [`IO.FS.readFile], none)]
    expectViol := [`P.helper] },
  { name := "planted: tainted library helper (Lib.slurp reaches IO.FS.readFile)"
    rows := [(`main, `P.App, [`Lib.slurp], none)]
    expectViol := [`main] },
  { name := "planted: network primitive in a Run look-alike (P.Runner is not P.Run)"
    rows := [(`main, `P.App, [`P.Runner.go], none),
             (`P.Runner.go, `P.Runner, [`Std.Net.connect], none)]
    expectViol := [`P.Runner.go] },
  { name := "planted: own @[extern] called outside Run"
    rows := [(`main, `P.App, [`P.Shim.eval], none),
             (`P.Shim.eval, `P.Shim, [], some "@[extern] P.Shim.eval")]
    expectViol := [`main] },
  { name := "unreachable violation is ignored"
    rows := [(`main, `P.App, [`Lib.pure], none),
             (`P.dead, `P.App, [`IO.FS.readFile], none)]
    expectViol := [] },
  { name := "cycle through a partial def (implemented_by edge) terminates"
    rows := [(`main, `P.App, [`P.loop], none),
             (`P.loop, `P.App, [`P.loop._unsafe_rec], none),
             (`P.loop._unsafe_rec, `P.App, [`P.loop._unsafe_rec, `IO.FS.readFile], none)]
    expectViol := [`P.loop._unsafe_rec] },
  { name := "allowlisted module passes"
    rows := [(`main, `P.App, [`P.helper], none),
             (`P.helper, `P.Shell.Viewer, [`IO.FS.readFile], none)]
    allow := [`P.Shell.Viewer]
    expectViol := [] },
  { name := "stale allowlist entry fails"
    rows := [(`main, `P.App, [`P.Run.read], none),
             (`P.Run.read, `P.Run, [`IO.FS.readFile], none)]
    allow := [`P.Shell.Viewer]
    expectViol := []
    expectStale := [`P.Shell.Viewer] },
  { name := "clean: pure dependency code (task 22.6)"
    rows := [(`main, `P.App, [`D.decode], none),
             (`D.decode, `D, [`Lib.pure], none)]
    deps := [`D]
    expectViol := [] },
  { name := "planted: pure-typed @[extern] in a dependency is a primitive (task 22.6)"
    rows := [(`main, `P.App, [`D.decode], none),
             (`D.decode, `D, [`D.idct], none),
             (`D.idct, `D, [], some "@[extern]")]
    deps := [`D]
    expectViol := [`D.decode, `main] },
  { name := "planted: dependency initialiser reaching IO.FS is a root and a violation (task 22.6)"
    rows := [(`main, `P.App, [`Lib.pure], none),
             (`D.initFn, `D, [`IO.FS.readFile], none)]
    deps := [`D]
    roots := [`main, `D.initFn]
    expectViol := [`D.initFn] }]

/-- The synthetic cases of `moduleFaults`: name, lean-gtk viewer or not, modules, the refused ones. -/
def moduleCases : List (String × Bool × List Name × List Name) := [
  ("no lean-gtk module in the Tk viewer", false, [`Init, `P.App, `LeanGtkish.Audio], []),
  ("planted: a lean-gtk module in the Tk viewer", false, [`P.App, `LeanGtk.View.Text],
    [`LeanGtk.View.Text]),
  ("lean-gtk without sound in its viewer", true, [`P.App, `P.Audio, `LeanGtk.Backend.X11.Host], []),
  ("planted: the test driver in a viewer", true, [`P.App, `LeanPdf.Shell.Gui.Main, `LeanPdf.Shell.Gui.Test.Drive],
    [`LeanPdf.Shell.Gui.Test.Drive]),
  ("planted: the umbrella", true, [`LeanGtk, `LeanGtk.View.Text], [`LeanGtk]),
  ("planted: sound modules", true, [`LeanGtk.Audio.Mix, `LeanGtk.Backend.Audio.Null,
      `LeanGtk.Backend.Pulse.Address, `LeanGtk.Driver.MacAudio, `LeanGtk.App.SoundBoard,
      `LeanGtk.Driver.Shm],
    [`LeanGtk.Audio.Mix, `LeanGtk.Backend.Audio.Null, `LeanGtk.Backend.Pulse.Address,
      `LeanGtk.Driver.MacAudio, `LeanGtk.App.SoundBoard])]

/-- One synthetic C-API case: export rows `(symbol, root constant)`, the policy, and the expected
`(unlisted, excess, stale)` symbols. -/
structure FfiCase where
  /-- Shown in the output. -/
  name : String
  /-- Project rows of the graph (library rows `libRows` are added). -/
  rows : List (Name × Name × List Name × Option String)
  /-- The exports. -/
  exports : List (String × Name)
  /-- The policy. -/
  policy : Policy
  /-- Expected `(unlisted, excess, stale)` symbols. -/
  expect : List String × List String × List String

/-- The synthetic C-API cases. The `P.Run` module gives no exemption to an export. -/
def ffiCases : List FfiCase :=
  let rows : List (Name × Name × List Name × Option String) := [
    (`P.zoom, `P.View, [`Lib.pure], none),
    (`P.open, `P.Doc, [`P.Run.read], none),
    (`P.Run.read, `P.Run, [`IO.FS.readFile], none),
    (`P.view, `P.View, [`P.helper], none),
    (`P.helper, `P.Util, [`Lib.slurp], none)]
  let base : List (String × Name) := [("c_zoom", `P.zoom), ("c_open", `P.open)]
  [{ name := "exports within their policy (fs through Run still counts)"
     rows, exports := base, policy := [("c_zoom", []), ("c_open", ["fs"])]
     expect := ([], [], []) },
   { name := "planted: a pure export reaches IO.FS through a library helper"
     rows, exports := base ++ [("c_view", `P.view)]
     policy := [("c_zoom", []), ("c_open", ["fs"]), ("c_view", [])]
     expect := ([], ["c_view"], []) },
   { name := "export without a policy line fails"
     rows, exports := base, policy := [("c_open", ["fs"])]
     expect := (["c_zoom"], [], []) },
   { name := "stale policy class (no longer reached) fails"
     rows, exports := base, policy := [("c_zoom", ["env"]), ("c_open", ["fs"])]
     expect := ([], [], ["c_zoom"]) },
   { name := "stale policy line (export gone) fails"
     rows, exports := base, policy := [("c_zoom", []), ("c_open", ["fs"]), ("c_gone", [])]
     expect := ([], [], ["c_gone"]) }]

/-- Run the synthetic cases; returns the number of failures. -/
def selftest : IO Nat := do
  let mut fails := 0
  for c in ffiCases do
    let cfg := fxCfg
    let g := mkGraph (libRows ++ c.rows)
    let uses := c.exports.toArray.map fun (s, n) => { sym := s, const := n, caps := capsOf cfg g #[n] }
    let v := judgePolicy uses c.policy true
    let got := (v.unlisted.toList, (v.excess.map (·.1)).toList, (v.stale.map (·.1)).toList)
    let ok := got == c.expect
    unless ok do fails := fails + 1
    IO.println s!"[{if ok then "ok" else "FAIL"}] C API: {c.name}: {if v.ok then "scan passes" else "scan fails"}; unlisted/excess/stale {got}"
  for c in cases do
    let cfg := fxCfg c.allow c.deps
    let r := check cfg (mkGraph (libRows ++ c.rows)) c.roots.toArray
    let v := judge cfg #[("fixture", r)] true
    let gotViol := (v.unlisted.map (·.2.const)).toList
    let gotStale := v.stale.toList
    let ok := gotViol == c.expectViol && gotStale == c.expectStale
    unless ok do fails := fails + 1
    let verdict := if v.ok then "scan passes" else "scan fails"
    IO.println s!"[{if ok then "ok" else "FAIL"}] {c.name}: {verdict}; violations {gotViol}, stale {gotStale}"
  for (name, gtk, mods, expect) in moduleCases do
    let got := (moduleFaults gtk mods.toArray).toList.map (·.1)
    let ok := got == expect
    unless ok do fails := fails + 1
    IO.println s!"[{if ok then "ok" else "FAIL"}] modules: {name}: refused {got}"
  let total := cases.length + ffiCases.length + moduleCases.length
  IO.println s!"capscan selftest: {total - fails}/{total} cases as expected"
  return fails

/-! ## Driver -/

/-- Command-line options. -/
structure Opts where
  /-- Executables to scan. -/
  exes : List Exe := []
  /-- Project prefixes given with `--project`. -/
  project : List Name := []
  /-- Interpreter prefixes given with `--run`. -/
  run : List Name := []
  /-- Allowlist given with `--allow` (`none`: the built-in one). -/
  allow : Option (List Name) := none
  /-- Extra search-path directories. -/
  search : List System.FilePath := []
  /-- Directory of the roots' `.olean`s. -/
  oleanDir : System.FilePath := ".lake/build/lib/lean"
  /-- List every violation. -/
  verbose : Bool := false
  /-- Run the synthetic self-test. -/
  selftest : Bool := false
  /-- C-API libraries given with `--ffi` (name, root modules). -/
  ffi : List (String × List Name) := []
  /-- The C-API policy file (`none`: the built-in `SRC/TOOLS/capscan-ffi-policy.txt`). -/
  policy : Option System.FilePath := none
  /-- Targets that must be built (`--require`). -/
  require : List String := []
  /-- The built-in targets to scan (`--only`); empty: each in a process of its own. -/
  only : List String := []
  /-- The comparisons of `@[extern]`s given with `--extern-peers`. -/
  peers : List (Name × List Name) := []
  /-- Print the policy the C-API exports currently need, instead of judging. -/
  emitPolicy : Bool := false

/-- Parse the command line. -/
def parseArgs : List String → Opts → Except String Opts
  | [], o => .ok o
  | "--selftest" :: r, o => parseArgs r { o with selftest := true }
  | "--verbose" :: r, o => parseArgs r { o with verbose := true }
  | "--exe" :: a :: r, o =>
    match a.splitOn "=" with
    | [n, m] => parseArgs r { o with exes := o.exes ++ [{ name := n, root := m.toName }] }
    | _ => .error s!"--exe expects NAME=MODULE, got {a}"
  | "--gtk-exe" :: a :: r, o =>
    match a.splitOn "=" with
    | [n, m] => parseArgs r { o with exes := o.exes ++ [{ name := n, root := m.toName, gtk := true }] }
    | _ => .error s!"--gtk-exe expects NAME=MODULE, got {a}"
  | "--require" :: a :: r, o => parseArgs r { o with require := o.require ++ [a] }
  | "--only" :: a :: r, o => parseArgs r { o with only := o.only ++ [a] }
  | "--extern-peers" :: a :: r, o =>
    match a.splitOn "=" with
    | [m, ps] =>
      parseArgs r { o with peers := o.peers ++ [(m.toName, (ps.splitOn ",").map String.toName)] }
    | _ => .error s!"--extern-peers expects MODULE=PEER,PEER…, got {a}"
  | "--project" :: a :: r, o => parseArgs r { o with project := o.project ++ [a.toName] }
  | "--run" :: a :: r, o => parseArgs r { o with run := o.run ++ [a.toName] }
  | "--allow" :: a :: r, o => parseArgs r { o with allow := some ((o.allow.getD []) ++ [a.toName]) }
  | "--search" :: a :: r, o => parseArgs r { o with search := o.search ++ [(a : System.FilePath)] }
  | "--olean-dir" :: a :: r, o => parseArgs r { o with oleanDir := a }
  | "--ffi" :: a :: r, o =>
    match a.splitOn "=" with
    | [n, ms] => parseArgs r { o with ffi := o.ffi ++ [(n, (ms.splitOn ",").map String.toName)] }
    | _ => .error s!"--ffi expects NAME=MODULE,MODULE…, got {a}"
  | "--policy" :: a :: r, o => parseArgs r { o with policy := some a }
  | "--emit-policy" :: r, o => parseArgs r { o with emitPolicy := true }
  | a :: _, _ => .error s!"unknown argument {a}"

/-- The olean of module `m` under `dir`. -/
def oleanPath (dir : System.FilePath) (m : Name) : System.FilePath :=
  (m.components.foldl (fun p c => p / c.toString) dir).addExtension "olean"

/-- The graph below `roots`, its check, and the comparison with the compiled code (`unseenCalls`).

In a lean-gtk viewer (`gtk`) a call that only the compiled code of a lean-gtk function shows becomes an
edge, and the graph is built again until there is no new one. lean-gtk replaces slow definitions by
fast ones with `attribute [local csimp]`, which leaves no other trace. So the replacement is walked and
judged like any other code of lean-gtk, instead of being refused unseen. In every other module, and in
every other executable, such a call stays a violation. -/
def scanGraph (gtk : Bool) (cfg : Config) (env : Environment) (sep : Separate) (roots : Array Name) :
    Result := Id.run do
  let mut l := linksOf env
  let mut followed := 0
  let mut g := graphOf cfg env l roots
  let mut hidden := unseenCalls cfg env l sep roots g
  -- a bound for safety: what is left after it is reported
  for _ in [0:100] do
    let new := hidden.filter fun v =>
      gtk && under [toolkitRoot] v.module && v.target != v.const && env.contains v.target
    if new.isEmpty then break
    for v in new do
      l := { l with compiled := l.compiled.insert v.const ((l.compiled.getD v.const #[]).push v.target) }
    followed := followed + new.size
    g := graphOf cfg env l roots
    hidden := unseenCalls cfg env l sep roots g
  let r := check cfg g roots
  return { r with violations := r.violations ++ hidden, followed }

/-- Scan one executable: import its root, build the graph, check. -/
def scanExe (cfg : Config) (e : Exe) : IO Result := do
  let env ← importModules #[{ module := e.root }] {} (loadExts := false)
  let cfg := { cfg with deps := ← depModules cfg env }
  -- `@[export]`s are entry points too: C code (e.g. the Tk shim's dispatch) calls them
  let sep ← separateOf cfg env
  let roots := #[`main] ++ startupRoots cfg env ++ sep.inits ++ (exportsOf cfg env).map (·.2)
  return { scanGraph e.gtk cfg env sep roots with
           faults := moduleFaults e.gtk env.header.moduleNames }

/-- The type of an `@[extern]` for the comparison: a constant of the project or a dependency (an
opaque type of the C side) counts by the last part of its name, everything else as it is. The
borrow marks (`@&`) are part of the type; the names of the arguments are not. -/
def peerType (cfg : Config) (env : Environment) (ty : Expr) : Expr :=
  ty.replace fun
    | .const n us =>
      let m := moduleOf env n
      match n with
      | .str _ last => if cfg.isProject m || cfg.isDep m then some (.const (.str .anonymous last) us) else none
      | _ => none
    | _ => none

/-- **The interpreter's `@[extern]`s against lean-gtk's** (module doc): each one that module `m`
declares must have the C name and the type of one declared in `peers`. The number compared and what is
wrong. -/
def scanPeers (cfg : Config) (m : Name) (peers : List Name) : IO (Nat × Array String) := do
  let env ← importModules ((m :: peers).toArray.map ({ module := · })) {} (loadExts := false)
  let cfg := { cfg with deps := ← depModules cfg env }
  let externs (ms : List Name) : Array (Name × String × Expr) := Id.run do
    let mut out := #[]
    for h : i in [0:env.header.moduleNames.size] do
      unless ms.contains env.header.moduleNames[i] do continue
      let some md := env.header.moduleData[i]? | continue
      for n in md.constNames do
        if isExtern env n then
          if let (some sym, some ci) := (getExternNameFor env `c n, env.find? n) then
            out := out.push (n, sym, peerType cfg env ci.type)
    return out
  let theirs := externs peers
  let mut bad := #[]
  let ours := externs [m]
  for (n, sym, ty) in ours do
    let n := (privateToUserName? n).getD n
    match theirs.filter (·.2.1 == sym) with
    | #[] => bad := bad.push s!"{n}: no @[extern] for {sym} in {peers}"
    | ts =>
      for (t, _, ty') in ts do
        unless ty == ty' do
          bad := bad.push s!"{n}: the type for {sym} is not that of {(privateToUserName? t).getD t}: {ty} / {ty'}"
  if ours.isEmpty then bad := bad.push s!"{m}: no @[extern] to compare"
  return (ours.size, bad)

/-- Is lean-gtk among the packages of this build (the option `gtk` is on)? -/
def toolkitAvailable : IO Bool := do
  (← searchPathRef.get).anyM fun dir => (dir / toolkitRoot.toString).isDir

/-- Print one executable's result. -/
def report (cfg : Config) (verbose : Bool) (e : Exe) (r : Result) : IO Unit := do
  let allowed := cfg.allow.map (·.1)
  let mods := r.violations.foldl (fun (acc : Array Name) v =>
    if acc.contains v.module then acc else acc.push v.module) #[]
  let listedMods := mods.filter allowed.contains
  let unlisted := r.violations.filter (!allowed.contains ·.module)
  IO.println s!"capscan {e.name} ({e.root}): {r.reached} reachable constants, \
    {r.violations.size} violations ({unlisted.size} not allowlisted), \
    {listedMods.size} allowlisted modules still violating; dependency code: {r.depReached} \
    reachable constants in {r.depModsReached} of {r.depMods} dependency modules, judged like \
    project code outside Run (pure @[extern]s are primitives, initialisers are roots)"
  if r.followed > 0 then
    IO.println s!"  {r.followed} calls seen only in the compiled code of lean-gtk (local @[csimp]) were \
      followed and judged too"
  for (m, why) in r.faults.toList.take (if verbose then r.faults.size else 20) do
    IO.println s!"  [MODULE] {e.name} imports {m}: {why}"
  if !verbose && r.faults.size > 20 then IO.println s!"      … {r.faults.size - 20} more (--verbose)"
  for m in mods do
    let vs := r.violations.filter (·.module == m)
    let tag := if allowed.contains m then "allowlisted" else "VIOLATION"
    IO.println s!"  [{tag}] {m}: {vs.size}"
    let shown := if verbose || !allowed.contains m then vs else #[]
    for v in shown do
      let c := (privateToUserName? v.const).getD v.const
      IO.println s!"      {c} → {v.target} ({v.why})"
    if 0 < shown.size && shown.size < vs.size then IO.println s!"      … {vs.size - shown.size} more (--verbose)"

/-- The C-API library's root modules, read from `lakefile.lean`'s `def ffiModules` (the line
after it lists them as backquoted names), so the scan and `lake build macosFfi` cannot drift. -/
def lakefileFfiModules : IO (Except String (List Name)) := do
  let text ← IO.FS.readFile "lakefile.lean"
  let ls := (text.splitOn "\n").toArray
  let some i := ls.findIdx? (·.startsWith "def ffiModules") | return .error "lakefile.lean: no `def ffiModules`"
  let body := ls[i + 1]?.getD ""
  let ms := ((body.splitOn "`").drop 1).filterMap fun w =>
    let n := (w.takeWhile fun c => c.isAlphanum || c == '.' || c == '_').toString
    if n.isEmpty then none else some n.toName
  return if ms.isEmpty then .error "lakefile.lean: `ffiModules` lists no module" else .ok ms

/-- Scan one C-API library: import its roots into one environment, find its `@[export]`s, and
compute the capability classes each reaches (plus `[init:NAME]` for the initialisers). Second: the
calls of its compiled code that the graph does not have (`unseenCalls`). -/
def scanFfi (cfg : Config) (name : String) (mods : List Name) :
    IO (Array ExportUse × Array Violation) := do
  let env ← importModules (mods.toArray.map ({ module := · })) {} (loadExts := false)
  let cfg := { cfg with deps := ← depModules cfg env }
  let exps := exportsOf cfg env
  let sep ← separateOf cfg env
  let inits := startupRoots cfg env ++ sep.inits
  let l := linksOf env
  let roots := exps.map (·.2) ++ inits
  let g := graphOf cfg env l roots
  let uses := exps.map fun (s, n) => { sym := s, const := n, caps := capsOf cfg g #[n] }
  return (uses.push { sym := s!"[init:{name}]", const := .anonymous, caps := capsOf cfg g inits },
    unseenCalls cfg env l sep roots g)

/-- The policy line an export needs now (`--emit-policy`). -/
def policyLine (u : ExportUse) : String :=
  let cs := if u.caps.isEmpty then "-" else " ".intercalate (u.caps.map (·.1)).toList
  s!"{u.sym} {cs}"

/-- The name of the comparison of the `@[extern]`s for `--only`. -/
def externsPart : String := "externs"

/-- The name of the C API for `--only`. -/
def ffiPart : String := "LeanPdfFfi"

/-- The built-in targets, each of which is scanned in a process of its own. -/
def parts : List String := (shippedExes ++ gtkViewers).map (·.name) ++ [externsPart, ffiPart]

/-- The exit code of the whole scan from those of its parts: 0 when all passed, 2 when a target was skipped and the
others passed. Any other code is a failure, also that of a part that was killed (137), and so is a scan of nothing. -/
def wholeCode (codes : List UInt32) : UInt32 :=
  if codes.isEmpty || codes.any (fun c => c != 0 && c != 2) then 1 else if codes.contains 2 then 2 else 0

#guard wholeCode [0, 0] == 0 && wholeCode [0, 2, 0] == 2 && wholeCode [2, 1] == 1 && wholeCode [0, 137] == 1 &&
  wholeCode [] == 1

/-- **The built-in targets, one process after the other** (`--only`). The verdict of each is its own: the built-in
allowlist is empty, so no entry has to be judged over all of them. -/
def runParts (args : List String) : IO UInt32 := do
  let t0 ← IO.monoMsNow
  let mut codes : List UInt32 := []
  for part in parts do
    let out ← IO.Process.output {
      cmd := "lean", args := (["--run", "SRC/LEAN/TOOLS/capscan.lean", "--only", part] ++ args).toArray }
    let done := (out.stdout.splitOn "\n").any (·.startsWith "capscan: OK ")
    -- code 0 without the last line is no answer
    let code := if out.exitCode == 0 && !done then 1 else out.exitCode
    for l in out.stdout.splitOn "\n" do
      unless l.isEmpty || (code == 0 && l.startsWith "capscan: OK ") do IO.println l
    IO.eprint out.stderr
    if wholeCode [code] == 1 then
      IO.println s!"capscan {part}: FAILED, exit {out.exitCode} (137: killed, for example for want of memory)"
    codes := codes ++ [code]
  let ms := (← IO.monoMsNow) - t0
  let bad := (codes.filter fun c => wholeCode [c] == 1).length
  let code := wholeCode codes
  if code == 1 then IO.println s!"capscan: FAILED: {bad} of {codes.length} targets ({ms} ms)"
  else if code == 2 then IO.println s!"capscan: incomplete (a target was skipped; {ms} ms)"
  else IO.println s!"capscan: OK ({codes.length} targets, each in a process of its own: {parts}; {ms} ms)"
  return code

#guard allowlist.isEmpty

/-- Entry point. -/
def run (args : List String) : IO UInt32 := do
  let o ← match parseArgs args {} with
    | .ok o => pure o
    | .error e => do IO.eprintln s!"capscan: {e}"; return 2
  if o.selftest then
    return if (← selftest) == 0 then 0 else 1
  -- `--exe`/`--ffi` replace the built-in targets (and the built-in allowlist and policy)
  let custom := !o.exes.isEmpty || !o.ffi.isEmpty || !o.peers.isEmpty
  if !custom && o.only.isEmpty && !o.emitPolicy then return ← runParts args
  if let some n := o.only.find? (!parts.contains ·) then
    IO.eprintln s!"capscan: --only {n}: no such target, there are {parts}"
    return 2
  let wanted (n : String) : Bool := o.only.isEmpty || o.only.contains n
  let exes := if custom then o.exes else shippedExes.filter (wanted ·.name)
  let ffis ← if custom then pure o.ffi else if !wanted ffiPart then pure [] else
    match ← lakefileFfiModules with
    | .ok ms => pure [(ffiPart, ms)]
    | .error e => do IO.eprintln s!"capscan: {e}"; return 2
  let cfg : Config := {
    project := if o.project.isEmpty then
      `LeanPdf :: (shippedExes ++ gtkViewers ++ o.exes).map (·.root) else o.project
    run := if o.run.isEmpty then runPrefixes else o.run
    allow := match o.allow with
      | some l => l.map (·, "--allow")
      | none => if custom then [] else allowlist }
  initSearchPath (← findSysroot) o.search
  let t0 ← IO.monoMsNow
  let mut rs : Array (String × Result) := #[]
  let mut complete := true
  for e in exes do
    let p := oleanPath o.oleanDir e.root
    unless ← p.pathExists do
      IO.println s!"capscan {e.name}: SKIPPED, {p} not built (lake build +{e.root})"
      complete := false
      continue
    let r ← scanExe cfg e
    report cfg o.verbose e r
    rs := rs.push (e.name, r)
  -- the lean-gtk viewers: roots like the others when they are built (tasks 30.8, 30.16a)
  let mut absent := false
  for e in (if custom then [] else gtkViewers.filter (wanted ·.name)) do
    let why ← do
      if !(← toolkitAvailable) then pure (some "the option gtk is off")
      else if !(← (oleanPath o.oleanDir e.root).pathExists) then pure (some s!"{e.root} is not built")
      else pure none
    match why with
    | none =>
      let r ← scanExe cfg e
      report cfg o.verbose e r
      rs := rs.push (e.name, r)
    | some why =>
      -- `--require viewer-gtk` is about both
      let needed := o.require.contains gtkViewer.name
      absent := absent || needed
      IO.println s!"capscan {e.name}: {if needed then "MISSING" else "not scanned"}, {why}"
  -- its interpreter's foreign functions against lean-gtk's declarations
  let mut badPeers := 0
  for (m, ps) in (if custom then o.peers else if wanted externsPart then externPeers else []) do
    let there ← if custom then pure true
      else if !(← toolkitAvailable) then pure false
      else (m :: ps).allM fun n => do
        try (← findOLean n).pathExists catch _ => pure false
    if there then
      let (n, bad) ← scanPeers cfg m ps
      IO.println s!"capscan {m}: {n} @[extern]s compared with {ps}, {bad.size} faults"
      for b in bad do IO.println s!"  [EXTERN] {b}"
      badPeers := badPeers + bad.size
    else
      absent := absent || o.require.contains gtkViewer.name
      IO.println s!"capscan {m}: @[extern]s not compared, lean-gtk's {ps} are not built (the option gtk)"
  -- the C-API libraries: every export against its policy line
  let mut uses : Array ExportUse := #[]
  let mut ffiComplete := true
  let mut unseen : Array Violation := #[]
  for (name, mods) in ffis do
    let missing ← mods.filterM fun m => do return !(← (oleanPath o.oleanDir m).pathExists)
    unless missing.isEmpty do
      IO.println s!"capscan {name}: SKIPPED, {missing} not built (lake build {name})"
      ffiComplete := false
      continue
    let (us, hidden) ← scanFfi cfg name mods
    unseen := unseen ++ hidden
    let nCaps := (us.filter (!·.caps.isEmpty)).size
    IO.println s!"capscan {name} ({mods}): {us.size - 1} @[export]s + initialisers, \
      {nCaps} reaching a capability"
    uses := uses ++ us
  if o.emitPolicy then
    for u in uses do IO.println (policyLine u)
    return 0
  let polPath := o.policy.getD "SRC/TOOLS/capscan-ffi-policy.txt"
  let pol ← if ffis.isEmpty then pure [] else do
    let text ← try IO.FS.readFile polPath catch e => do
      IO.eprintln s!"capscan: cannot read the C-API policy {polPath}: {e}"; return 2
    match parsePolicy text with
    | .ok p => pure p
    | .error e => do IO.eprintln s!"capscan: {polPath}: {e}"; return 2
  let pv := judgePolicy uses pol ffiComplete
  for u in uses do
    if u.caps.isEmpty then continue
    let ws := ", ".intercalate (u.caps.map fun (c, w) => s!"{c} (e.g. {w})").toList
    IO.println s!"  {u.sym}{if u.const.isAnonymous then "" else s!" ({u.const})"}: {ws}"
  for s in pv.unlisted do
    IO.println s!"  [POLICY] {s}: @[export] with no line in {polPath} (needs: \
      {(uses.find? (·.sym == s)).map policyLine |>.getD s})"
  for (s, c) in pv.excess do
    let w := (uses.find? (·.sym == s)).bind (·.caps.find? (·.1 == c)) |>.map (·.2) |>.getD .anonymous
    IO.println s!"  [POLICY] {s}: reaches {c} (via {w}), not allowed by its line"
  for (s, c) in pv.stale do
    if c == "(no such export)" then
      IO.println s!"  [POLICY] {s}: STALE policy line, no such export (remove it)"
    else
      IO.println s!"  [POLICY] {s}: STALE policy class {c}, no longer reached (remove it)"
  for x in unseen do
    IO.println s!"  [VIOLATION] {x.module}: {(privateToUserName? x.const).getD x.const} → {x.target} ({x.why})"
  let v := judge cfg rs complete
  for (m, k) in v.listed do
    let task := (cfg.allow.find? (·.1 == m)).map (·.2) |>.getD ""
    IO.println s!"  allowlist {m} ({task}): {k} violations{if k == 0 then (if complete then " — STALE, remove it" else " (not judged: an executable was skipped)") else ""}"
  let ms := (← IO.monoMsNow) - t0
  let allDone := complete && ffiComplete
  if !allDone then
    IO.println "capscan: incomplete (a target was skipped); stale entries not judged"
  if v.ok && pv.ok && unseen.isEmpty && !absent && badPeers == 0 then
    IO.println s!"capscan: OK ({rs.size} executables, {v.listed.size} allowlisted modules; \
      {ffis.length} C-API libraries, {uses.size} exports+initialisers within {polPath}; {ms} ms)"
    return (if allDone then 0 else 2)
  else
    IO.println s!"capscan: FAILED: {v.unlisted.size} violations outside the allowlist, \
      {v.stale.size} stale allowlist entries, {v.faults} modules that may not be imported, \
      {badPeers} faults in @[extern]s{if absent then ", a required target is missing" else ""}; C API: {pv.unlisted.size} exports without a \
      policy line, {pv.excess.size} capabilities beyond the policy, {pv.stale.size} stale \
      policy entries, {unseen.size} calls only in compiled code ({ms} ms)"
    return 1

end Capscan

/-- Entry point of `lake env lean --run SRC/LEAN/TOOLS/capscan.lean`. -/
def main (args : List String) : IO UInt32 := Capscan.run args
