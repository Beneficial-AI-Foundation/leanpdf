import Std.Internal.UV.System
import Tests.Fuzz.Common
import Tests.Fuzz.Parser
import Tests.Fuzz.Content
import Tests.Fuzz.Filters
import Tests.Fuzz.Fonts
import Tests.Fuzz.Images
import Tests.Fuzz.Repair
import Tests.Fuzz.Worker
import Tests.Fuzz.Writer
import Tests.Fuzz.Xfdf

/-!
# Fuzz driver (Plan.md §6 Phase 0, §7 items 2–3; tasks 0.6, 13.6, 13.7, 29.4b, 29.7a, 29.8b)

Runs the registered targets (`targets`) one after the other. Each target generates cases from
its seeds and calls its entry points on every case:

| target | module | entry points |
|---|---|---|
| `parser` | `SRC/LEAN/TEST/Tests/Fuzz/Parser.lean` | `parse`, `parseObjectAt` (3), `parseIndirectAt`, `lexAll`, `runBytes` |
| `content` | `SRC/LEAN/TEST/Tests/Fuzz/Content.lean` | `interpBytes`, `runBytes`, `runBytes` and `Text.extractPage` on a host page |
| `filters` | `SRC/LEAN/TEST/Tests/Fuzz/Filters.lean` | Flate, LZW, ASCIIHex, ASCII85, RunLength, predictors, chains, CCITT, DCT, JPX |
| `fonts` | `SRC/LEAN/TEST/Tests/Fuzz/Fonts.lean` | TrueType (+ outlines), CFF, Type 1, CMap |
| `images` | `SRC/LEAN/TEST/Tests/Fuzz/Images.lean` | a page with one JPEG, fax, JPEG 2000 or JBIG2 image: whole, in tiles, and the decoder alone |
| `repair` | `SRC/LEAN/TEST/Tests/Fuzz/Repair.lean` | `Repair.repair`, `Open.repairOpen`, `Api.openBytes` |
| `worker` | `SRC/LEAN/TEST/Tests/Fuzz/Worker.lean` | the worker protocol's response decoder (body, frame, stream) and request decoder, with their round trip |
| `writer` | `SRC/LEAN/TEST/Tests/Fuzz/Writer.lean` | `Write.Annots.writeMarks` and Save (`Save.build`, twice, then unchanged) on random marks and host files, read back |
| `xfdf` | `SRC/LEAN/TEST/Tests/Fuzz/Xfdf.lean` | XFDF: the XML reader, `readXfdf`, and import, export, import |

Deterministic: all randomness comes from a SplitMix64 generator seeded by `--seed` (the same
seed for every target), so a campaign, and any input it reports, is reproduced exactly by
rerunning with the same arguments. `--target parser` gives the inputs and input hash of the
single-target driver of tasks 0.6 and 13.6.

Budget: every call is allowed a fixed part (`Target.baseMs`, 1000 ms unless the target says
otherwise, or `--budget-base-ms` for all) plus a rate per KiB of the case's size (per
entry point, `Target.budgetUs`, or `--budget-us-per-kib` for all): a linear budget. A call over
it is a FAILURE (`fuzz: FAIL ...` line, exit code 3), not a count. A call over twice its budget
is abandoned: its thread keeps running, and the campaign stops. A property violation
(`Outcome.violation`: a round trip that does not hold) is a failure too. `--time-limit S` bounds the
run time of each target by the wall clock (no new iteration starts after S seconds;
`--time-limit-for NAME S` overrides it for one target).

Clock (task 29.16): a call is charged the processor time of this process (`cpuMs`), not the wall
clock, so a busy machine does not fail it. A slower processor still would: on commit `0f31ead` the CI
run of the assertions build failed on iteration 7 of `worker` and of `writer`, inputs that take 37 %
and 30 % of their budget on the machine the budgets were measured on, and their cost is linear. So
a machine on which a fixed reference computation takes more than `referenceMs` gets every budget
multiplied by how much longer it takes (`machineFactor`, printed per target, at most 4 times), and a call
over its budget is judged with the factor measured again right then.

Memory (task 13.c3, 29.16): each target has a ceiling (`Target.maxRssMiB`) for the growth of the
process's resident set over its size when the target starts. It is watched every 50 ms, and growing
past it is a FAILURE that stops the campaign at once (exit code 3). A `memory` line gives the peak
(Linux: the kernel's `VmHWM`, reset when the target starts; elsewhere the peak of the process).

Repeating one case: a failure prints a `fuzz: replay with: ...` line with the seed and the iteration;
`--iteration N` generates the campaign's cases up to `N` and runs only that one. It needs the same
commit, since the seed files are part of what the generator draws from.

Findings (`SRC/TEST/fuzz-findings/README.md`): a problem a target found is not fixed by the
fuzzing task; it is kept there and left out of the gating run by a narrow filter in its target,
either by not generating its inputs or by counting it as `known` instead of a failure.
`--findings` lifts the filters. One filter is left: `xfdf`, I1, a dragged icon on a default place
(its module doc). F1 to F6 and W1 are fixed; F1, F4 and F5 are regression cases of `xfdf` and `writer`.

Usage:
```
lake exe fuzz [--target NAME|all]... [--iters N] [--iters-for NAME N] [--seed S] [--max-len L]
              [--slow-ms T] [--seeds DIR]... [--long] [--long-bytes B] [--recipe NAME]
              [--time-limit S] [--time-limit-for NAME S] [--budget-base-ms M]
              [--budget-us-per-kib U] [--dump-failures DIR] [--findings] [--replay FILE] [--iteration N]
```
`--replay FILE` runs each selected target that takes plain bytes (`xfdf`; `fonts`: the font kind is
sniffed; `images`: a PDF file, its first page) once on the file and prints each entry point's time and budget.
Defaults: every target, 10000 iterations each, seed 1, max length 4096, slow threshold 100 ms,
each target's own seed directories (missing directories are skipped), each target's budget
(fixed part plus per-entry-point rate), no time limit, no repetition.

Exit code: 0 when the campaign completes with no failure; 1 if the shell part raised an
uncaught exception; 2 on bad arguments; 3 if some call went over its budget, was abandoned, or
violated its target's property. Each call is timed separately; calls slower than `--slow-ms`
are reported with the entry point, position and input prefix. Per target, the summary has one
line per entry point and a total line with an input hash: the same arguments give the same
inputs and outcome counts.
-/

namespace LeanPdf.Fuzz

/-- The registered targets, in campaign order. -/
def targets : Array Target :=
  #[Parser.target, Content.target, Filters.target, Fonts.target, Images.target, Repair.target,
    Worker.target, Writer.target, Xfdf.target]

/-! ## Command line -/

/-- Parse command-line arguments. -/
def parseArgs (cfg : Config) : List String → Except String Config
  | [] => .ok cfg
  | "--iters" :: v :: rest => num v >>= fun n => parseArgs { cfg with iters := n } rest
  | "--iters-for" :: t :: v :: rest =>
    num v >>= fun n => parseArgs { cfg with itersFor := (t, n) :: cfg.itersFor } rest
  | "--seed" :: v :: rest => num v >>= fun n => parseArgs { cfg with seed := n } rest
  | "--max-len" :: v :: rest => num v >>= fun n => parseArgs { cfg with maxLen := n } rest
  | "--slow-ms" :: v :: rest => num v >>= fun n => parseArgs { cfg with slowMs := n } rest
  | "--long" :: rest => parseArgs { cfg with long := true } rest
  | "--long-bytes" :: v :: rest => num v >>= fun n => parseArgs { cfg with longBytes := n } rest
  | "--recipe" :: v :: rest => parseArgs { cfg with recipe := some v } rest
  | "--time-limit" :: v :: rest => num v >>= fun n => parseArgs { cfg with timeLimit := n } rest
  | "--time-limit-for" :: t :: v :: rest =>
    num v >>= fun n => parseArgs { cfg with timeLimitFor := (t, n) :: cfg.timeLimitFor } rest
  | "--budget-base-ms" :: v :: rest =>
    num v >>= fun n => parseArgs { cfg with budgetBaseMs := some n } rest
  | "--budget-us-per-kib" :: v :: rest =>
    num v >>= fun n => parseArgs { cfg with budgetUsPerKiB := n } rest
  | "--seeds" :: v :: rest =>
    parseArgs { cfg with seedDirs := some (cfg.seedDirs.getD [] ++ [v]) } rest
  | "--target" :: v :: rest =>
    -- the first `--target` replaces the default `all`
    let ts := if cfg.targets == ["all"] then [v] else cfg.targets ++ [v]
    parseArgs { cfg with targets := ts } rest
  | "--dump-failures" :: v :: rest => parseArgs { cfg with dumpDir := some v } rest
  | "--findings" :: rest => parseArgs { cfg with findings := true } rest
  | "--replay" :: v :: rest => parseArgs { cfg with replayFile := some v } rest
  | "--iteration" :: v :: rest => num v >>= fun n => parseArgs { cfg with iteration := some n } rest
  | a :: _ => .error s!"unknown or incomplete argument: {a}"
where
  num (v : String) : Except String Nat :=
    match v.toNat? with
    | some n => .ok n
    | none => .error s!"not a natural number: {v}"

/-- Usage text. -/
def usage : String :=
  "usage: fuzz [--target NAME|all]... [--iters N] [--iters-for NAME N] [--seed S] [--max-len L] \
    [--slow-ms T] [--seeds DIR]... [--long] [--long-bytes B] [--recipe NAME] [--time-limit S] \
    [--time-limit-for NAME S] [--budget-base-ms M] [--budget-us-per-kib U] \
    [--dump-failures DIR] [--findings] [--replay FILE] [--iteration N]; targets: " ++ ", ".intercalate (targets.toList.map (·.name))

/-! ## Statistics -/

/-- Per-entry-point counters. -/
structure Stat where
  /-- Calls returning `.ok`. -/
  ok : Nat := 0
  /-- `Error.malformed` (and lexer errors). -/
  malformed : Nat := 0
  /-- `Error.limitExceeded`. -/
  limit : Nat := 0
  /-- `Error.unsupported`. -/
  unsupported : Nat := 0
  /-- Cases the entry point does not apply to. -/
  skipped : Nat := 0
  /-- Calls slower than the threshold. -/
  slow : Nat := 0
  /-- Calls over their linear budget (failures). -/
  over : Nat := 0
  /-- Calls abandoned after twice their budget (failures). -/
  abandoned : Nat := 0
  /-- Property violations (failures). -/
  violations : Nat := 0
  /-- Violations of recorded findings (excluded from the gating run, not failures). -/
  known : Nat := 0
  /-- Largest cost in microseconds per KiB among cases of at least `calibMin` bytes. -/
  maxUsKiB : Nat := 0
  /-- Slowest call in milliseconds of processor time. -/
  maxMs : Nat := 0
  /-- The largest share of its budget a call took, in percent, and its iteration. -/
  worst : Nat × Nat := (0, 0)

/-- Record one outcome class and duration. -/
def Stat.record (s : Stat) (c : Nat) (ms : Nat) (isSlow : Bool) (isOver : Bool)
    (usKiB : Nat) (bad : Bool) (share : Nat × Nat) : Stat :=
  let s := match c with
    | 0 => { s with ok := s.ok + 1 }
    | 1 => { s with malformed := s.malformed + 1 }
    | 2 => { s with limit := s.limit + 1 }
    | _ => { s with unsupported := s.unsupported + 1 }
  { s with
    slow := s.slow + (if isSlow then 1 else 0)
    over := s.over + (if isOver then 1 else 0)
    violations := s.violations + (if bad then 1 else 0)
    maxMs := max s.maxMs ms
    worst := if share.1 > s.worst.1 then share else s.worst
    maxUsKiB := max s.maxUsKiB usKiB }

/-! ## Campaign loop -/

/-- Cases below this size run inline; larger ones run in a watched thread so that a call that
never finishes is abandoned instead of hanging the campaign. -/
def watchBytes : Nat := 65536

/-- Cases of at least this size count for the calibration figure (microseconds per KiB). -/
def calibMin : Nat := 65536

/-- Processor time this process has used, in milliseconds (`getrusage`: Linux, macOS, Windows). The
driver runs one call at a time, so the difference over a call is the call's own time, however busy
the machine is; waiting for a processor is not counted (tasks 29.4b, 29.16). -/
def cpuMs : IO Nat := do
  let u ← Std.Internal.UV.System.getrusage
  return (u.userTime + u.systemTime).toNat

/-- The reference computation: pure Lean over bytes, lists and large numbers, what the entry points
are made of. -/
@[noinline] def referenceWork (n : Nat) : Nat := Id.run do
  let mut b := ByteArray.emptyWithCapacity n
  for i in [0:n] do b := b.push (i * 167 + n).toUInt8
  let (x, l) := b.foldl (init := (0, ([] : List Nat))) fun (x, l) c =>
    ((x * 128 + c.toNat) % 2 ^ 1024, (c.toNat * 31 + x % 7) :: l)
  return l.foldl (fun a c => (a * 31 + c) % 1000003) x

/-- Size of the reference computation. -/
def referenceSize : Nat := 92000

/-- The processor time, in milliseconds, up to which a machine is held to the budgets as they are
written. The Mac on which the budgets were last measured (M5 Max, 2026-12-24) takes 40 ms, two thirds
of it. -/
def referenceMs : Nat := 60

/-- The largest factor `machineFactor` gives, in percent. -/
def maxFactor : Nat := 400

/-- How much slower than `referenceMs` this machine is now, in percent (100 to `maxFactor`): the
reference computation, the fastest of three runs. In CI the processors are about three times slower
than the machine the budgets were measured on, four jobs share them, and in the assertions build
(`SRC/TOOLS/asserts.sh`) the code itself is slower; the reference slows down in the same way, a
super-linear input does not. -/
def machineFactor : IO Nat := do
  let mut best := 0
  for i in [0:3] do
    let t0 ← cpuMs
    let v ← IO.lazyPure fun _ => referenceWork (referenceSize + i)
    if v == 1 <<< 1100 then IO.println "?"
    let t ← (· - t0) <$> cpuMs
    best := if i == 0 then t else min best t
  return min maxFactor (max 100 (best * 100 / referenceMs))

/-- A call is also abandoned when it has taken this many times its budget by the wall clock, so that
a call that waits for ever without using a processor ends too. -/
def wallFactor : Nat := 40

/-- The linear budget of entry point `k` of target `t` on `size` bytes, in milliseconds. -/
def Config.budgetMs (cfg : Config) (t : Target) (k size : Nat) : Nat :=
  let us := if cfg.budgetUsPerKiB == 0 then t.budgetUs[k]?.getD 25000 else cfg.budgetUsPerKiB
  cfg.budgetBaseMs.getD t.baseMs + (size * us) / (1024 * 1000)

/-- Call entry point `k` of case `c` and time it: the outcome (`none` when abandoned after twice the
budget, `some none` when the entry point does not apply) and its processor time in milliseconds. `budget` is already adjusted to the machine. Large
cases run in a dedicated thread that is polled every millisecond. -/
def timedCall (c : Case) (k : Nat) (budget : Nat) : IO (Option (Option Outcome) × Nat) := do
  let t0 ← cpuMs
  if c.workFor k < watchBytes then
    -- `lazyPure` forces the pure call to run here, between the two clock reads
    let r ← IO.lazyPure (fun _ => c.run k)
    return (some r, (← cpuMs) - t0)
  else
    let w0 ← IO.monoMsNow
    let task := Task.spawn (prio := .dedicated) fun _ => c.run k
    let mut fin ← IO.hasFinished task
    while !fin do
      if (← cpuMs) - t0 > 2 * budget || (← IO.monoMsNow) - w0 > wallFactor * budget then break
      IO.sleep 1
      fin ← IO.hasFinished task
    return (if fin then some task.get else none, (← cpuMs) - t0)

/-- Totals of one target's run. -/
structure Totals where
  /-- Iterations done. -/
  iters : Nat := 0
  /-- Failures (over budget, abandoned, property violations). -/
  failures : Nat := 0
  /-- Abandoned calls (still running). -/
  abandoned : Nat := 0

/-- Write a failing case's input into the dump directory (if any). -/
def dump (cfg : Config) (t : Target) (it : Nat) (entry : String) (c : Case) : IO Unit := do
  let some d := cfg.dumpDir | return
  IO.FS.createDirAll d
  let safe := String.ofList (entry.toList.map fun ch => if ch.isAlphanum then ch else '_')
  let p : System.FilePath := d / s!"{t.name}-{safe}-seed{cfg.seed}-it{it}.bin"
  IO.FS.writeBinFile p c.input
  IO.println s!"fuzz: input written to {p}"

/-- The arguments that run iteration `it` of target `t` once more, alone. The inputs of a campaign
depend on the seed files too: use the same commit. -/
def replayLine (cfg : Config) (t : Target) (it : Nat) : String :=
  let long := if cfg.long then s!" --long --long-bytes {cfg.longBytes}" else ""
  let recipe := (cfg.recipe.map (" --recipe " ++ ·)).getD ""
  let seeds := String.join ((cfg.seedDirs.getD []).map (" --seeds " ++ ·))
  s!"fuzz: replay with: lake exe fuzz --target {t.name} --seed {cfg.seed} --max-len {cfg.maxLen}\
    {long}{recipe}{seeds}{if cfg.findings then " --findings" else ""} --iteration {it}"

/-! ## Memory (task 13.c3) -/

/-- The resident set of this process and its peak, in KiB: `VmRSS` and `VmHWM` of Linux's
`/proc/self/status`; elsewhere the peak since the process started for both (`getrusage`), so the
growth over a target's start is exact only for the first target of a process
(`SRC/TOOLS/fuzz.sh` gives each target a process of its own). -/
def memKiB : IO (Nat × Nat) := do
  let txt ← try IO.FS.readFile "/proc/self/status" catch _ => pure ""
  let field (k : String) : Option Nat :=
    match (txt.splitOn "\n").find? (·.startsWith k) with
    | some l => ((l.drop k.length).toString.trimAscii.toString.splitOn " ").head?.bind (·.toNat?)
    | none => none
  match field "VmRSS:", field "VmHWM:" with
  | some r, some h => return (r, h)
  | _, _ =>
    let peak := (← Std.Internal.UV.System.getrusage).maxRSS.toNat
    return (peak, peak)

/-- Reset the kernel's peak resident set (`VmHWM`) to the current one (Linux: `5` into
`/proc/self/clear_refs`); `false` when that is not possible. -/
def resetPeak : IO Bool :=
  try IO.FS.writeFile "/proc/self/clear_refs" "5"; return true catch _ => return false

/-- Poll the resident set every 50 ms until `stop` is set, keeping the largest seen in `peak`
(KiB). When it exceeds `startKiB + capMiB` MiB the campaign stops at once with a `FAIL memory`
line and exit code 3: a generator or decoder that allocates without bound fails within 50 ms
instead of being killed by the system. -/
def watchMemory (cfg : Config) (t : Target) (startKiB : Nat) (stop : IO.Ref Bool)
    (peak at_ : IO.Ref Nat) : IO Unit := do
  let name := t.name
  let capMiB := t.maxRssMiB
  while !(← stop.get) do
    let (r, _) ← memKiB
    peak.modify (max · r)
    if r > startKiB + capMiB * 1024 then
      IO.println s!"fuzz: FAIL memory [{name}]: resident set {r / 1024} MiB, \
        {(r - startKiB) / 1024} MiB above the {startKiB / 1024} MiB at the start, \
        cap {capMiB} MiB, in or after iteration {← at_.get}; stopping"
      IO.println (replayLine cfg t (← at_.get))
      (← IO.getStdout).flush
      IO.Process.exit 3
    IO.sleep 50

/-- Run one target and print its summary: one line per entry point, then a total line with the
input hash (same arguments → same summary lines, apart from timing-dependent slow counts; the
slowest-call times are on separate `timing` and `calibration` lines). `abandoned0` counts the
calls abandoned by earlier targets (still running). -/
def runTarget (cfg : Config) (t : Target) (abandoned0 : Nat) : IO Totals := do
  let files ← loadSeedFiles t.name (cfg.seedDirs.getD t.seedDirs)
  let gen ← t.load cfg files
  let iters := (cfg.iteration.map (· + 1)).getD (cfg.itersOf t.name)
  let timeLimit := cfg.timeLimitOf t.name
  let rate := if cfg.budgetUsPerKiB == 0 then toString t.budgetUs else toString cfg.budgetUsPerKiB
  IO.println s!"fuzz: [{t.name}] iters={iters} seed={cfg.seed} max-len={cfg.maxLen} \
    long={cfg.long} long-bytes={cfg.longBytes} time-limit={timeLimit}s \
    budget={cfg.budgetBaseMs.getD t.baseMs}ms+{rate}us/KiB"
  -- memory (task 13.c3): peak reset, start size, watcher for a target with a cap
  let peakReset ← resetPeak
  let startKiB := (← memKiB).1
  let at_ ← IO.mkRef 0
  let stopWatch ← IO.mkRef false
  let polled ← IO.mkRef startKiB
  let watcher ← if t.maxRssMiB > 0 then
      some <$> IO.asTask (prio := .dedicated) (watchMemory cfg t startKiB stopWatch polled at_)
    else pure none
  let factor ← machineFactor
  IO.println s!"fuzz: [{t.name}] machine factor {factor}%"
  let start ← IO.monoNanosNow
  let mut g : Rng := ⟨cfg.seed.toUInt64⟩
  let mut stats : Array Stat := t.entries.map (fun _ => {})
  let mut slowInputs := 0
  let mut failures := 0
  let mut abandoned := abandoned0
  let mut done := 0
  let mut totalBytes := 0
  let mut maxBytes := 0
  let mut hash : UInt64 := 0xcbf29ce484222325
  for it in [0:iters] do
    if timeLimit > 0 && (← IO.monoNanosNow) - start > timeLimit * 1000000000 then
      IO.println s!"fuzz: time limit {timeLimit}s reached after {done} iterations ({t.name})"
      break
    -- the abandoned call still uses the processor time that later calls are measured by
    if abandoned > 0 then
      IO.println s!"fuzz: [{t.name}] stopping, a call was abandoned and is still running"
      break
    at_.set it
    let (c, g') := gen g
    g := g'
    if cfg.iteration.any (· != it) then continue
    done := done + 1
    totalBytes := totalBytes + c.input.size
    maxBytes := max maxBytes c.input.size
    hash := fnv hash c.input
    let mut slowHere := false
    for k in [0:t.entries.size] do
      if abandoned > 0 then break
      let name := s!"{t.name}.{t.entries[k]?.getD "?"}"
      let work := c.workFor k
      let budget := cfg.budgetMs t k work
      let (r?, ms) ← timedCall c k (budget * factor / 100)
      let usKiB := if work ≥ calibMin then ms * 1000 * 1024 / work else 0
      match r? with
      | none =>
        abandoned := abandoned + 1
        failures := failures + 1
        stats := stats.modify k fun s => { s with abandoned := s.abandoned + 1, maxMs := max s.maxMs ms }
        IO.println s!"fuzz: FAIL abandoned iteration {it} {name}: no result after \
          {ms} ms of processor time (budget {budget} ms), {work} bytes, {c.desc}, prefix {hexPrefix c.input 32}"
        IO.println (replayLine cfg t it)
        dump cfg t it name c
      | some none =>
        stats := stats.modify k fun s => { s with skipped := s.skipped + 1 }
      | some (some o) =>
        let isSlow := ms > cfg.slowMs
        -- the machine may have become slower since the target started: ask again
        let allowed ← if ms ≤ budget then pure budget
          else pure (budget * (max factor (← machineFactor)) / 100)
        let isOver := ms > allowed
        if ms > budget && !isOver then
          IO.println s!"fuzz: note: iteration {it} {name}: {ms} ms is over {budget} ms, but within \
            the {allowed} ms this machine is allowed now"
        stats := stats.modify k (·.record o.cls ms isSlow isOver usKiB o.violation.isSome (ms * 100 / max 1 (budget * factor / 100), it))
        if let some why := o.known then
          stats := stats.modify k fun s => { s with known := s.known + 1 }
          if (stats[k]?.map (·.known)).getD 0 == 1 then
            IO.println s!"fuzz: KNOWN iteration {it} {name}: {why} (further ones only counted)"
        if let some why := o.violation then
          failures := failures + 1
          IO.println s!"fuzz: FAIL property iteration {it} {name}: {why}; {c.input.size} bytes, \
            {c.desc}, prefix {hexPrefix c.input 32}"
          IO.println (replayLine cfg t it)
          dump cfg t it name c
        if isOver then
          failures := failures + 1
          IO.println s!"fuzz: FAIL over budget iteration {it} {name}: {ms} ms > \
            {allowed} ms (budget {budget} ms), {work} bytes, {usKiB} us/KiB, {c.desc}, prefix {hexPrefix c.input 32}"
          IO.println (replayLine cfg t it)
          dump cfg t it name c
        else if isSlow then
          slowHere := true
          IO.println s!"fuzz: SLOW iteration {it} {name}: \
            {ms} ms of {budget} ms, {work} bytes, {c.desc}, prefix {hexPrefix c.input 32}"
    if slowHere then slowInputs := slowInputs + 1
  for k in [0:t.entries.size] do
    let s := stats[k]?.getD {}
    IO.println s!"fuzz: summary {t.name}.{t.entries[k]?.getD "?"}: ok={s.ok} \
      error={s.malformed + s.limit + s.unsupported} (malformed {s.malformed}, \
      limit {s.limit}, unsupported {s.unsupported}) skipped={s.skipped} slow(>{cfg.slowMs}ms)={s.slow} \
      over-budget={s.over} abandoned={s.abandoned} violations={s.violations} known={s.known}"
  -- timing varies between runs, so it is kept off the summary lines
  let maxes := (List.range t.entries.size).map fun k =>
    s!"{t.entries[k]?.getD "?"}={(stats[k]?.getD {}).maxMs}"
  IO.println s!"fuzz: [{t.name}] timing (slowest call, ms): {" ".intercalate maxes}"
  let shares := (List.range t.entries.size).map fun k =>
    let w := (stats[k]?.getD {}).worst
    s!"{t.entries[k]?.getD "?"}={w.1}%@{w.2}"
  IO.println s!"fuzz: [{t.name}] largest share of a budget (at iteration): {" ".intercalate shares}"
  let rates := (List.range t.entries.size).map fun k =>
    s!"{t.entries[k]?.getD "?"}={(stats[k]?.getD {}).maxUsKiB}"
  IO.println s!"fuzz: [{t.name}] calibration (worst us/KiB on cases >= {calibMin} bytes): \
    {" ".intercalate rates}"
  stopWatch.set true
  if let some w := watcher then discard <| IO.wait w
  let (_, hwm) ← memKiB
  let peakKiB := max (← polled.get) (if peakReset then hwm else 0)
  let growthKiB := peakKiB - startKiB
  -- the peak varies between runs, so it is kept off the summary lines
  IO.println s!"fuzz: [{t.name}] memory: peak resident set {peakKiB / 1024} MiB \
    ({growthKiB / 1024} MiB above the {startKiB / 1024} MiB at the start{
    if peakReset then "" else ", sampled"}), cap {
    if t.maxRssMiB > 0 then s!"{t.maxRssMiB} MiB" else "none"}"
  if t.maxRssMiB > 0 && growthKiB > t.maxRssMiB * 1024 then
    failures := failures + 1
    IO.println s!"fuzz: FAIL memory [{t.name}]: peak {growthKiB / 1024} MiB above the start, \
      cap {t.maxRssMiB} MiB"
  let elapsed := ((← IO.monoNanosNow) - start) / 1000000
  IO.println s!"fuzz: [{t.name}] total: iters={done} entry-points={t.entries.size} \
    slow-inputs={slowInputs} failures={failures} bytes={totalBytes} max-bytes={maxBytes} \
    input-hash={hashHex hash} elapsed-ms={elapsed}"
  (← IO.getStdout).flush
  return { iters := done, failures, abandoned := abandoned - abandoned0 }

/-- The targets selected by the configuration, or an error naming an unknown one. -/
def selected (cfg : Config) : Except String (Array Target) :=
  if cfg.targets.contains "all" then .ok targets
  else cfg.targets.foldlM (init := #[]) fun acc n =>
    match targets.find? (·.name == n) with
    | some t => .ok (acc.push t)
    | none => .error s!"unknown target {n}; known: {", ".intercalate (targets.toList.map (·.name))}"

/-- Run the selected targets once on the file `path` (`--replay`). Returns the number of
failures. -/
def replay (cfg : Config) (ts : Array Target) (path : String) : IO Nat := do
  let b ← IO.FS.readBinFile path
  let mut failures := 0
  let factor ← machineFactor
  for t in ts do
    let some c := t.replay cfg b
      | IO.println s!"fuzz: replay [{t.name}] does not take this input, skipped"
    for k in [0:t.entries.size] do
      let name := s!"{t.name}.{t.entries[k]?.getD "?"}"
      let work := c.workFor k
      let budget := cfg.budgetMs t k work * factor / 100
      let (r?, ms) ← timedCall c k budget
      match r? with
      | none =>
        failures := failures + 1
        IO.println s!"fuzz: replay {name}: abandoned after {ms} ms (budget {budget} ms), {b.size} bytes"
      | some none => pure ()
      | some (some o) =>
        let bad := o.violation.isSome || ms > budget
        if bad then failures := failures + 1
        IO.println s!"fuzz: replay {name}: {ms} ms (budget {budget} ms), {b.size} bytes, class {o.cls}\
          {(o.violation.map (s!", VIOLATION " ++ ·)).getD ""}{(o.known.map (s!", known " ++ ·)).getD ""}\
          {if ms > budget then ", OVER BUDGET" else ""}"
  return failures

/-- Run the campaign over the selected targets and print the overall summary line. Returns the
number of failures. -/
def campaign (cfg : Config) : IO Nat := do
  let ts ← match selected cfg with
    | .ok ts => pure ts
    | .error e => throw (IO.userError e)
  if let some f := cfg.replayFile then return ← replay cfg ts f
  if let some n := cfg.recipe then
    for t in ts do
      unless t.recipeNames.contains n do
        throw (IO.userError s!"target {t.name} has no recipe {n}; known: \
          {", ".intercalate t.recipeNames.toList}")
  let start ← IO.monoNanosNow
  let mut failures := 0
  let mut abandoned := 0
  let mut iters := 0
  for t in ts do
    if abandoned > 0 then
      IO.println s!"fuzz: [{t.name}] not run, an abandoned call is still running"
      continue
    let r ← runTarget cfg t abandoned
    failures := failures + r.failures
    abandoned := abandoned + r.abandoned
    iters := iters + r.iters
  let elapsed := ((← IO.monoNanosNow) - start) / 1000000
  IO.println s!"fuzz: summary: targets={ts.size} iters={iters} failures={failures} \
    elapsed-ms={elapsed}"
  return failures

end LeanPdf.Fuzz

/-- Entry point of the `fuzz` executable. -/
def main (args : List String) : IO UInt32 := do
  match LeanPdf.Fuzz.parseArgs {} args with
  | .error e =>
    IO.eprintln e
    IO.eprintln LeanPdf.Fuzz.usage
    return 2
  | .ok cfg =>
    try
      let failures ← LeanPdf.Fuzz.campaign cfg
      -- an abandoned call may still be running: leave without waiting for its thread
      if failures > 0 then
        IO.eprintln s!"fuzz: {failures} failure(s) (over budget, abandoned or property)"
        (← IO.getStdout).flush
        IO.Process.exit 3
      return 0
    catch e =>
      IO.eprintln s!"fuzz: CRASH (uncaught exception): {e}"
      return 1
