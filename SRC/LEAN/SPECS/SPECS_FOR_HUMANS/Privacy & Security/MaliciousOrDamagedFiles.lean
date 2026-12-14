import SafePdf.Core.Xref.Chain
import SafePdf.Core.Doc
import MODELS.XrefTerm
import MODELS.Doc

/-!
# Privacy & Security: malicious or damaged files

Primary specs (Plan.md §10, §5.2, §4 S2/S3; the VeriApps Guide's Appendix C.3.1): reading a
file's revision history and its page tree takes bounded work and rejects loops. Each statement
is exactly that of the existing theorem named in its proof (`SafePdfProof.ForHumans.
PrivacySecurity.MaliciousOrDamagedFiles`); the models it mentions are in `MODELS.XrefTerm` and
`MODELS.Doc`.
-/

namespace SafePdfSpec

section RevisionChain

open SafePdf SafePdf.Core.Xref SafePdf.Core.Xref.Chain SafePdf.Spec.XrefTerm

/--PRIMARY SPEC
However a file is built, reading its history of saved revisions (each incremental save adds an
index section that points back to the one before) parses at most 4096 such sections under the
default limits, and never more sections than the file has bytes; when the read succeeds, no
revision is listed twice. The count comes from a copy of the reader that also counts and gives
the same result by definition, and it bounds the number of sections read, not the time or memory
each one takes. This is proved for the reader without a decoding budget; the viewer's budgeted
reader is proved to agree with it only when the budget is at least about 9 TiB plus 36,864 bytes
per byte of the file (loadChainB_eq), far above the 1 GiB an operation actually starts with.
(primary-spec)
-/
def loadChain_reads_bounded : Prop :=
  ∀ (limits : Limits) (bytes : ByteArray),
    (loadChainCounted limits bytes).1 = loadChain limits bytes ∧
      (loadChainCounted limits bytes).2 ≤ bytes.size ∧
      (loadChainCounted limits bytes).2 ≤ limits.maxRevisions ∧
      ∀ revs, loadChain limits bytes = .ok revs → (revs.map Revision.offset).Nodup

/--PRIMARY SPEC
If a file's history of revisions loops back on itself (following the back-pointers from the
file's starting point reaches a section that leads round to itself again), reading the history
returns an error instead of going round forever; loops of every length are covered. A loop the
reader never reaches, for example one behind a back-pointer that cannot be read, is outside this
promise. As in the previous entry, this is proved for the reader without a decoding budget, which
the viewer's budgeted reader is proved to match only for budgets above about 9 TiB (more for
larger files). (primary-spec)
-/
def loadChain_cycle_rejected : Prop :=
  ∀ {limits : Limits} {bytes : ByteArray} {start o o1 : Nat},
    findStartxref bytes = .ok start → PrevReach limits bytes start o →
    PrevStep limits bytes o o1 → PrevReach limits bytes o1 o →
    ∃ e, loadChain limits bytes = .error e

end RevisionChain

section PageTree

open SafePdf
open SafePdf.Core.Open (OpenDoc)
open SafePdf.Core.Doc SafePdf.Spec.PageTree

/--PRIMARY SPEC
If an entry of a document's page tree (the structure that lists its pages, in groups that can
contain further groups) lists itself or an entry above it as one of its children, opening the
document returns an error instead of looping. This assumes the file's index opens and names the
top of the page tree, and covers loops reached by following children from that top; a looping
entry that is never reached is not covered. (primary-spec)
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
In a page tree whose entries are all well formed, a page or group that can be reached along two
routes with different chains of entries above it makes reading the page tree fail with a loop
error instead of counting it twice. Well formed means that every entry reached without repeating
one is either missing (a dangling link) or a readable page or group within the depth limit; the
same child listed twice under one parent is not covered, and the promise is about the page-tree
reader, not every part of the app. (primary-spec)
-/
def walk_shared_error : Prop :=
  ∀ {d : OpenDoc} {limits : Limits} {n g : Nat},
    WellFormedTree d limits (n, g) → ∀ {anc1 anc2 : List ((Nat × Nat) × Attrs)}
    {x : Nat × Nat}, Descends d limits (n, g) anc1 x → Descends d limits (n, g) anc2 x →
    anc1 ≠ anc2 → Live d limits x →
    ∃ o m, walk d limits n g = .error (.cycle o m)

end PageTree

end SafePdfSpec
