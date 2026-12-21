import LeanPdf

/-!
# Cyclic `/Prev` chains under small budgets (task 22.3, finding G2)

Plan.md §4 S2 (cyclic structure is rejected), S3 (limits), S7 (repaired files are flagged);
§6 Phase 22; `SRC/DOC/review-2-response.md` G2.

The reviewer's case: an xref stream whose `/Prev` is itself, opened with repair on under
`maxDecodedTotalBytes := 10`. The strict path charges the xref stream's decode to the document
budget, so it stops with `limitExceeded .decodedTotalBytes` before it meets the revisited
offset; that error used to be non-final, the repair path ran on the exhausted budget and the
file opened with `repaired = true`. Since 22.3 an exhausted budget is final
(`Error.isFinal`), so the file is rejected.

Fixtures (`SRC/TEST/adversarial/generate.py`, never opened as a document by a viewer):

* `xrefstm-prev-self.pdf`: one uncompressed xref stream (49 data bytes), `/Prev` = its own
  offset;
* `xrefstm-prev-cycle.pdf`: two uncompressed xref streams (56 data bytes each) whose `/Prev`
  point at each other;
* `xref-prev-self.pdf`, `xref-prev-cycle.pdf` (classic tables, decode nothing: a cycle at
  every budget).

Each is opened with repair on (and off) under every budget `maxDecodedTotalBytes` in
`0 … 255` and under `Limits.default`, through `Api.openBytes`, `LeanPdf.parseLogged`,
`Core.Open.openFileB` / `openFileBLogged` and `Core.Open.Session.openLogged`; every open must
fail, with a cycle or the budget error, and run the repair path zero times. Each file is also
checked to be repairable on its own (`Core.Open.repairOpen`), so the rejection is the final
error's doing, not the scan's; and the budget error must actually occur for the xref-stream
fixtures (else the sweep would not exercise G2).

Not covered (other limit kinds stay non-final by decision, task 22.3): a caller who lowers
`maxRevisions` below the revisions met before the revisit, or `maxDecodedStreamBytes` below
one xref stream while the budget does not bind, still sends a cyclic file to the repair path
(observed: `xrefstm-prev-cycle.pdf` under `maxRevisions := 1`, both xref-stream fixtures
under `maxDecodedStreamBytes := 10`, open repaired).
-/

namespace LeanPdf.Tests.PrevCycleBudget

open LeanPdf LeanPdf.Core

/-- Directory of the adversarial corpus. -/
def advDir : System.FilePath := "SRC/TEST" / "adversarial"

/-- The fixtures: file name, and whether the budget error must occur for some budget. -/
def fixtures : List (String × Bool) :=
  [("xrefstm-prev-self.pdf", true), ("xrefstm-prev-cycle.pdf", true),
   ("xref-prev-self.pdf", false), ("xref-prev-cycle.pdf", false)]

/-- The budgets tried: every `maxDecodedTotalBytes` below 256. -/
def budgets : List Nat := List.range 256

/-- Report a failed check. -/
def check (what : String) (ok : Bool) : IO Nat := do
  if ok then return 0
  IO.println s!"  FAIL prev-cycle-budget: {what}"
  return 1

/-- How a rejection ended: `cycle`, `budget` (the exhausted document budget) or other. -/
def kind (e : Error) : String :=
  match e with
  | .cycle _ _ => "cycle"
  | .limitExceeded .decodedTotalBytes => "budget"
  | e => s!"other {reprStr e}"

/-- All opens of `bytes` under `limits`, repair on and off. Returns the failures and the
rejection kind seen (that of `openFileB` with repair on), or `none` if it opened. -/
def openAll (name : String) (limits : Limits) (bytes : ByteArray) :
    IO (Nat × Option String) := do
  let tag := s!"{name} maxDecodedTotalBytes={limits.maxDecodedTotalBytes}"
  let mut f := 0
  let budget := Filter.Budget.init limits
  -- the budgeted open, repair on
  let k := match (Open.openFileB limits budget bytes).1 with
    | .error e => some (kind e)
    | .ok _ => none
  f := f + (← check s!"{tag}: openFileB opened ({k})" (k == some "cycle" || k == some "budget"))
  for allow in [true, false] do
    let ((r, _, _), log) := Open.openFileBLogged limits budget bytes allow
    f := f + (← check s!"{tag} allowRepair={allow}: openFileBLogged must fail, 0 attempts"
      ((match r with | .error e => e.isFinal | .ok _ => false) && log.attempts == 0 &&
        !log.refused))
    let (r2, log2) := Open.Session.openLogged limits bytes allow
    f := f + (← check s!"{tag} allowRepair={allow}: Session.openLogged must fail, 0 attempts"
      ((match r2 with | .error _ => true | .ok _ => false) && log2.attempts == 0))
    let (r3, log3) := parseLogged limits bytes allow
    f := f + (← check s!"{tag} allowRepair={allow}: parseLogged must fail, 0 attempts"
      ((match r3 with | .error _ => true | .ok _ => false) && log3.attempts == 0))
    f := f + (← check s!"{tag} allowRepair={allow}: Api.openBytes must reject (.pdf, not repairRefused)"
      (match Api.openBytes bytes { limits, allowRepair := allow } with
        | .error (.pdf e) => e.isFinal
        | _ => false))
  return (f, k)

/-- Run the suite; returns the number of failures. -/
def run : IO Nat := do
  let mut f := 0
  for (name, needBudget) in fixtures do
    let bytes ← IO.FS.readBinFile (advDir / name)
    -- the file is repairable on its own: the rejection below is the final error's doing
    f := f + (← check s!"{name}: repairOpen alone must open it"
      (match Open.repairOpen Limits.default bytes with | .ok _ => true | .error _ => false))
    -- unbudgeted reader: a cycle (`openFile_cycle`)
    f := f + (← check s!"{name}: openFile (unbudgeted) must give a cycle error"
      (match Open.openFile Limits.default bytes with | .error (.cycle _ _) => true | _ => false))
    let mut nCycle := 0
    let mut nBudget := 0
    for b in budgets do
      let (g, k) ← openAll name { Limits.default with maxDecodedTotalBytes := b } bytes
      f := f + g
      if k == some "cycle" then nCycle := nCycle + 1
      if k == some "budget" then nBudget := nBudget + 1
    let (g, k) ← openAll name Limits.default bytes
    f := f + g
    f := f + (← check s!"{name}: under Limits.default the rejection is the cycle ({k})"
      (k == some "cycle"))
    if needBudget then
      f := f + (← check s!"{name}: some budget must stop the strict path before the revisit"
        (nBudget > 0))
    IO.println s!"  {name}: {budgets.length} budgets + default, rejected at all: {nBudget} by the budget, {nCycle} by the cycle"
  return f

end LeanPdf.Tests.PrevCycleBudget
