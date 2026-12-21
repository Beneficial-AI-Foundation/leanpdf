import LeanPdf.Core.Open
import LeanPdf.Repair

/-!
# C4 hypothesis model: when the repair path must agree with the strict path (Plan.md §5, §5.4, §10; task 12.7, moved to SPECS by task 19.3b)

The definitions the repair-conservativity theorem `LeanPdfProof.Spec.RepairAgree.repair_agrees_with_strict`
is stated with. Why the hypothesis is needed (the `repair-diff.pdf` counterexample) and what it
leaves open: see that module's documentation.

## The hypothesis (`Hyp`)

Let `hits` be the raw header hits of the repair scan (`Repair.scanRaw`, newest first): every
`N G obj` header at a boundary that is not inside an object the scan already parsed and jumped
over (rules R1, R2). For a strictly opened document `d` (`Core.Open.strictOpen`):

* H1 `zero`: the strict section has `0 → free 0 65535`;
* H2 `entries`: every other strict entry is in use (no free entry for `n ≥ 1`, no compressed
  entry), and points at the **newest** scan hit of its object number, with the same
  generation (`newestHit hits n = some (n, g, off)`);
* H3 `covered`: every object number the scan finds has an in-use strict entry;
* H4 `cap`: the scan's distinct object numbers fit in `limits.maxObjects`;
* H5 `trailer`: the repaired trailer has the strict `/Root` and no `/Encrypt`; with H7
  (task 12.7e, checked in the same `trailerOk`): the repaired section has **no compressed
  entry**, i.e. repair rule R6 (object-stream members) added nothing, so the repaired
  section is the scanned one (`Repair.repair_scan`). H7 is new: without it, a strictly valid
  file with an object stream whose members are free or absent in the strict xref (an orphan
  container) would get those members back after repair, and `getObject` would differ;
  `RepairAgreeExt.c4_comp` covers files where R6 does add entries;
* H6 `plain`: the strict document has no decryption state.

`Hyp` is decidable (`instDecidableHyp`); `check limits bytes` (in `LeanPdfProof.Spec.RepairAgree`)
runs the strict path and decides
it.
-/

namespace LeanPdf.Spec.RepairAgree

open LeanPdf
open LeanPdf.Core.Open
open LeanPdf.Core.Xref (XrefEntry XrefSection Trailer)
open LeanPdf.Repair (scanRaw keepAsc keyLe scanObjects scanSection toEntries)

/-! ## Newest hit per object number (rule R3) -/

/-- The raw header hits `(num, gen, offset)` of the repair scan, newest first (R1, R2). -/
def hits (limits : Limits) (bytes : ByteArray) : List (Nat × Nat × Nat) :=
  (scanRaw limits bytes).1

/-- The newest hit of object number `n` in a newest-first hit list. -/
def newestHit (raw : List (Nat × Nat × Nat)) (n : Nat) : Option (Nat × Nat × Nat) :=
  raw.find? (fun y => y.1 == n)

/-- The hits the repair scan keeps before its `maxObjects` cap (R3). -/
def newestHits (raw : List (Nat × Nat × Nat)) : List (Nat × Nat × Nat) :=
  keepAsc (raw.mergeSort keyLe) 1

/-! ## The hypothesis -/

/-- Condition H2 on one strict entry: object 0 may be `free 0 65535`; every other entry is in
use and points at the newest scan hit of its number with the same generation. -/
def EntryOk (raw : List (Nat × Nat × Nat)) : Nat × XrefEntry → Prop
  | (n, .free a g) => n = 0 ∧ a = 0 ∧ g = 65535
  | (_, .compressed _ _) => False
  | (n, .inUse off g) => 1 ≤ n ∧ newestHit raw n = some (n, g, off)

/-- `EntryOk` is decidable. -/
instance (raw : List (Nat × Nat × Nat)) : DecidablePred (EntryOk raw) := fun x =>
  match x with
  | (n, .free a g) => inferInstanceAs (Decidable (n = 0 ∧ a = 0 ∧ g = 65535))
  | (_, .compressed _ _) => inferInstanceAs (Decidable False)
  | (n, .inUse off g) => inferInstanceAs (Decidable (1 ≤ n ∧ newestHit raw n = some (n, g, off)))

/-- Whether an entry is in use. -/
def isInUse : XrefEntry → Bool
  | .inUse _ _ => true
  | _ => false

/-- Whether an entry is compressed. -/
def isComp : XrefEntry → Bool
  | .compressed _ _ => true
  | _ => false

/-- Whether a list of entries has no compressed entry. -/
def noComp (es : List (Nat × XrefEntry)) : Bool := es.all (fun x => !isComp x.2)

/-- Condition H5: the repair path's trailer exists, has the strict `/Root`, and no
`/Encrypt`; and H7 (task 12.7e): the repaired section has no compressed entry, i.e. repair
rule R6 (object-stream members) added nothing (`Repair.repair_scan`). -/
def trailerOk (limits : Limits) (bytes : ByteArray) (d : OpenDoc) : Bool :=
  match Repair.repair limits bytes with
  | .ok (sec, tr) => !tr.encrypted && tr.root? == d.trailer.root? && noComp sec.entries
  | .error _ => false

/-- **The C4 hypothesis** for the strictly opened document `d` of `bytes` (H1–H6, see the
module doc). -/
def Hyp (limits : Limits) (bytes : ByteArray) (d : OpenDoc) : Prop :=
  (0, XrefEntry.free 0 65535) ∈ d.xref.entries ∧
  (∀ x ∈ d.xref.entries, EntryOk (hits limits bytes) x) ∧
  (∀ x ∈ hits limits bytes, ∃ e ∈ d.xref.entries, e.1 = x.1 ∧ isInUse e.2 = true) ∧
  (newestHits (hits limits bytes)).length ≤ limits.maxObjects ∧
  trailerOk limits bytes d = true ∧
  d.crypt.isNone = true

/-- `Hyp` is decidable. -/
instance instDecidableHyp (limits : Limits) (bytes : ByteArray) (d : OpenDoc) :
    Decidable (Hyp limits bytes d) := by
  unfold Hyp; infer_instance

end LeanPdf.Spec.RepairAgree
