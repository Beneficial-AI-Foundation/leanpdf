import LeanPdf.Core.Xref.Chain
import LeanPdf.Core.Doc
import MODELS.XrefTerm
import MODELS.Doc

/-!
# Privacy & Security: malicious or damaged files

Primary specs (Plan.md §10, §5.2, §4 S2/S3; the VeriApps Guide's Appendix C.3.1): reading a
file's revision history and its page tree takes bounded work and rejects loops. Each statement
is exactly that of the existing theorem named in its proof (`LeanPdfProof.ForHumans.
PrivacySecurity.MaliciousOrDamagedFiles`); the models it mentions are in `MODELS.XrefTerm` and
`MODELS.Doc`.
-/

namespace LeanPdfSpec

section RevisionChain

open LeanPdf LeanPdf.Core.Xref LeanPdf.Core.Xref.Chain LeanPdf.Spec.XrefTerm

/--PRIMARY SPEC
However a file is built, reading its history of saved revisions parses at most 4096 index sections
under the default limits, and never more sections than the file has bytes. On success the list
contains no repeated revision offset. The unbudgeted reader loadChain takes the result of
loadChainCounted, which counts section parses, including cross-reference streams. The count bounds
neither the time nor the memory each parse takes. The viewers and API use loadChainB, which
charges decodes to a budget. The theorem loadChainB_eq equates its result with loadChain only for
a starting budget of at least maxRevisions × (maxFilters + 1) × (maxDecodedStreamBytes + file
size). At the defaults that requires 9 TiB plus 36,864 bytes per byte of the file, far above the 1
GiB available per operation. No theorem bounds the parse count of loadChainB.
(primary-spec)
-/
def loadChain_reads_bounded : Prop :=
  ∀ (limits : Limits) (bytes : ByteArray),
    (loadChainCounted limits bytes).1 = loadChain limits bytes ∧
      (loadChainCounted limits bytes).2 ≤ bytes.size ∧
      (loadChainCounted limits bytes).2 ≤ limits.maxRevisions ∧
      ∀ revs, loadChain limits bytes = .ok revs → (revs.map Revision.offset).Nodup

/--PRIMARY SPEC
If a file's history of revisions loops back on itself, reading the history returns an error
instead of going round forever. This covers loops of any length reachable from the starting index
by following readable back-pointers. A loop behind an unreadable pointer is outside the guarantee.
The proof concerns the unbudgeted reader loadChain. The viewers and API use loadChainB, which
charges decodes to a budget. The theorem loadChainB_eq equates its result with loadChain only for
a starting budget of at least maxRevisions × (maxFilters + 1) × (maxDecodedStreamBytes + file
size). At the defaults that requires 9 TiB plus 36,864 bytes per byte of the file, far above the 1
GiB available per operation. For the default budget, rejection rests on the code and tests.
(primary-spec)
-/
def loadChain_cycle_rejected : Prop :=
  ∀ {limits : Limits} {bytes : ByteArray} {start o o1 : Nat},
    findStartxref bytes = .ok start → PrevReach limits bytes start o →
    PrevStep limits bytes o o1 → PrevReach limits bytes o1 o →
    ∃ e, loadChain limits bytes = .error e

end RevisionChain

section PageTree

open LeanPdf
open LeanPdf.Core.Open (OpenDoc)
open LeanPdf.Core.Doc LeanPdf.Spec.PageTree

/--PRIMARY SPEC
If an entry in the tree that lists a document's pages lists itself or an ancestor as a child,
opening the document returns an error instead of looping. This assumes the file opens and its
catalog identifies the root of the page tree. It covers loops reachable from that root. The
theorem concerns openDoc, which opens the file with Core.Open.openFile and walks the tree with
Core.Doc.ofOpen, both without a decoding budget. The viewers and API use Core.Doc.ofSession, the
budgeted walker. The theorem ofSession_eq relates it to ofOpen. Agreement requires an exact
object-stream cache at the start and at least one decode allowance, (maxFilters + 1) ×
(maxDecodedStreamBytes + file size), left after the walk. At the defaults even one allowance
exceeds the whole 1 GiB starting budget.
(primary-spec)
-/
def openDoc_cycle_error : Prop :=
  ∀ {limits : Limits} {bytes : ByteArray} {d : OpenDoc}
    {rn rg pn pg : Nat} {cat : Dict} {ys : List (Nat × Nat)} {y : Nat × Nat},
    Core.Open.openFile limits bytes = .ok d →
    d.trailer.root? = some (rn, rg) →
    d.getObject limits rn rg = .ok (.obj (.dict cat)) →
    Dict.get? cat (Name.ofString "Pages") = some (.ref pn pg) →
    KidPath d limits (pn, pg) ys →
    Kid d limits (((pn, pg) :: ys).getLast (List.cons_ne_nil _ _)) y →
    y.1 ∈ ((pn, pg) :: ys).map Prod.fst →
    ∃ e, openDoc limits bytes = .error e

/--PRIMARY SPEC
In a well-formed page tree, reaching a live page or group through two different chains of
ancestors makes the walk fail with a cycle error instead of counting it twice. Every entry reached
without repetition must be a dangling link or a readable page or group within the depth limit. The
shared entry must be live, so a dangling link does not qualify. Listing the same child twice under
one parent gives identical ancestor chains and is outside the theorem. The proof concerns the
unbudgeted Core.Doc.walk. The viewers and API use walkB through Core.Doc.ofSession. The theorems
walkB_sim and ofSession_eq relate these walks. Agreement requires an exact object-stream cache at
the start and at least one decode allowance, (maxFilters + 1) × (maxDecodedStreamBytes + file
size), left after the walk. At the defaults even one allowance exceeds the whole 1 GiB starting
budget.
(primary-spec)
-/
def walk_shared_error : Prop :=
  ∀ {d : OpenDoc} {limits : Limits} {n g : Nat},
    WellFormedTree d limits (n, g) → ∀ {anc1 anc2 : List ((Nat × Nat) × Attrs)}
    {x : Nat × Nat}, Descends d limits (n, g) anc1 x → Descends d limits (n, g) anc2 x →
    anc1 ≠ anc2 → Live d limits x →
    ∃ o m, walk d limits n g = .error (.cycle o m)

end PageTree

end LeanPdfSpec
