import LeanPdf.Core.Write.Incremental
import MODELS.Unambiguous

/-!
# Correctness: saving notes into a PDF (primary specs)

Plan.md §4 C7/S8, §10; the VeriApps Guide's Appendix C.3.1 (each primary spec is a
`def … : Prop` directly after its PRIMARY SPEC docstring, proved under the same name in
`LeanPdfProof.ForHumans.Correctness.SavingNotes`). Ledger task 19.3c, Decisions 19.3 (VAL-6:
the save specs sit under Correctness).

Each statement restates the same-named theorem in `LeanPdf.Spec.Write`, except
`save_edits_preserve_untouched_objects`, which restates `c7Value'` (19.m2).
The object lookup `resolveEntry` comes from `MODELS.Unambiguous`.
-/

namespace LeanPdfSpec

open LeanPdf LeanPdf.Core
open LeanPdf.Core.Write.Incremental
open LeanPdf.Core.Xref.Chain (loadChain)
open LeanPdf.Spec.Unambiguous (resolveEntry)

/--PRIMARY SPEC
When the add-only writer successfully saves highlights and notes, it appends bytes to the original
file. Untouched objects keep their index entries and the result reopens without repair. Each
rewritten page matches the original page at its index, including object number and generation. Its
old notes stay in order, followed by references to the new ones. This covers the bytes returned by
writeAnnots and reopening the index and catalog with the unbudgeted Core.Open.openFile. Only tests
call this add-only form of writeUpdate. The viewers save through the document worker in two steps
that together are Save.build (Worker.Serve.saveThrough_eq), which sends edits to writeUpdate through
Annots.writeEdits. No theorem says what Save.build writes, or covers reopening in the full viewer,
rendering the saved page or writing the bytes to disk.
(primary-spec)
-/
def save_appends_only : Prop :=
  ∀ {ivSeed : ByteArray} {limits : Limits} {doc : Doc.Doc} {marks : Marks} {aux : List AuxStream}
    {out : ByteArray}, writeAnnots limits doc marks aux ivSeed = .ok out →
    (∃ u, out = doc.file.bytes ++ u) ∧
    ∃ p revs sec' tr' off' d',
      plan limits doc marks aux ivSeed = .ok p ∧
      loadChain limits out = .ok ((sec', tr', off') :: revs) ∧
      loadChain limits doc.file.bytes = .ok revs ∧
      tr'.prev? = some p.start ∧ Xref.findStartxref doc.file.bytes = .ok p.start ∧
      sec'.entries.map Prod.fst = p.keys ∧
      (∀ n, n ∉ p.keys → resolveEntry limits out n = resolveEntry limits doc.file.bytes n) ∧
      Open.openFile limits out = .ok d' ∧ d'.repaired = false ∧
      p.pages.map (fun pp => (pp.index, pp.annots.map Prod.snd)) = marks ∧
      ∀ pp ∈ p.pages,
        (∃ pg, doc.pages[pp.index]? = some pg ∧ pg.num = pp.num ∧ pg.gen = pp.gen) ∧
        annotsOf doc.file limits pp.num pp.gen = .ok pp.old ∧
        annotsOf d' limits pp.num pp.gen = .ok (pp.old ++ pp.refs) ∧
        ∀ a ∈ pp.annots, d'.getObject limits a.1 0 = .ok (.obj (.dict a.2)) ∧
          doc.file.trailer.size ≤ a.1

/--PRIMARY SPEC
Deleting a note leaves earlier revisions in the saved file. Do not rely on deletion to remove
sensitive text. A successful edit or deletion only appends bytes, so the old bytes remain even if
a deleted note is unreadable, for example because it was encrypted. Untouched objects keep their
index entries. Each rewritten page matches the original page at its index, including object number
and generation, and lists the retained notes in order followed by new ones. Each replaced object
reads back as its new version. The proof covers the bytes returned by writeUpdate and reopening
without repair with the unbudgeted Core.Open.openFile. A save in the viewers is Save.build, done in
two steps by the document worker (Worker.Serve.saveThrough_eq, given 32 random bytes when the
document is encrypted; without them the save is refused): it computes edits, calls writeUpdate
through Annots.writeEdits for changes, then checks a strict reopen with Api.openBytes, the page list
and the notes. No theorem says what Save.build or Annots.writeEdits writes. The choice of edits,
those checks and the shell's disk writes lie outside this proof.
(primary-spec)
-/
def save_edits_appends_only : Prop :=
  ∀ {ivSeed : ByteArray} {limits : Limits} {doc : Doc.Doc} {edits : Edits}
    {sups : List Supersede} {aux : List AuxStream} {out : ByteArray},
    writeUpdate limits doc edits sups aux ivSeed = .ok out →
    (∃ u, out = doc.file.bytes ++ u) ∧
    ∃ p revs sec' tr' off' d',
      planUpdate limits doc edits sups aux ivSeed = .ok p ∧
      loadChain limits out = .ok ((sec', tr', off') :: revs) ∧
      loadChain limits doc.file.bytes = .ok revs ∧
      tr'.prev? = some p.start ∧ Xref.findStartxref doc.file.bytes = .ok p.start ∧
      sec'.entries.map Prod.fst = p.keys ∧
      (∀ n, n ∉ p.keys → resolveEntry limits out n = resolveEntry limits doc.file.bytes n) ∧
      Open.openFile limits out = .ok d' ∧ d'.repaired = false ∧
      p.pages.map (fun pp => (pp.index, pp.removed, pp.annots.map Prod.snd)) =
        edits.map (fun e => (e.index, refObjs e.remove, e.add)) ∧
      (∀ pp ∈ p.pages,
        (∃ pg, doc.pages[pp.index]? = some pg ∧ pg.num = pp.num ∧ pg.gen = pp.gen) ∧
        annotsOf doc.file limits pp.num pp.gen = .ok pp.old ∧
        (∀ r ∈ pp.removed, r ∈ pp.old) ∧
        annotsOf d' limits pp.num pp.gen =
          .ok (pp.old.filter (fun o => decide (o ∉ pp.removed)) ++ pp.refs) ∧
        ∀ a ∈ pp.annots, d'.getObject limits a.1 0 = .ok (.obj (.dict a.2)) ∧
          doc.file.trailer.size ≤ a.1) ∧
      ∀ s ∈ sups,
        (∃ od, doc.file.getObject limits s.1 s.2.1 = .ok (.obj (.dict od))) ∧
        d'.getObject limits s.1 s.2.1 = .ok (.obj (.dict s.2.2))

/--PRIMARY SPEC
A successful save preserves every entry except the annotation list in the page record for each edited page, including the references to its content, size, resources and parent. The record belongs to the page at the edited index in the original document. This compares entries in the original and saved page dictionaries, such as the reference to a content stream. The separate object preservation guarantee covers the contents of untouched objects. This theorem concerns the bytes returned by writeUpdate and the unbudgeted opener Core.Open.openFile. It does not cover Save.build or rendering the saved page.
(primary-spec)
-/
def writeUpdate_page_kept : Prop :=
  ∀ {ivSeed : ByteArray} {limits : Limits} {doc : Doc.Doc} {edits : Edits}
    {sups : List Supersede} {aux : List AuxStream} {out : ByteArray},
    writeUpdate limits doc edits sups aux ivSeed = .ok out →
    ∃ p d', planUpdate limits doc edits sups aux ivSeed = .ok p ∧
      Open.openFile limits out = .ok d' ∧
      ∀ pp ∈ p.pages,
        (∃ pg, doc.pages[pp.index]? = some pg ∧ pg.num = pp.num ∧ pg.gen = pp.gen) ∧
        ∃ pd pd', doc.file.getObject limits pp.num pp.gen = .ok (.obj (.dict pd)) ∧
          d'.getObject limits pp.num pp.gen = .ok (.obj (.dict pd')) ∧
          ∀ k, k ≠ nameAnnots → Dict.lookup pd' k = Dict.lookup pd k

/--PRIMARY SPEC
After a successful save that adds, edits or deletes notes, every untouched original object that could be read before reads back with the same content, and the decryption state stays the same, encrypted or not. This holds for writeUpdate, which a save in the viewers reaches through the document worker, Save.build and Annots.writeEdits. Reading back uses the unbudgeted opener Core.Open.openFile. The theorem assumes that opening the original bytes with openFile gives the document's original file state. The theorem openFile_self establishes this for a document opened without repair by the unbudgeted Doc.openDoc. The document worker uses a budgeted open for which this condition remains unproved. No theorem says what Save.build writes.
(primary-spec)
-/
def save_edits_preserve_untouched_objects : Prop :=
  ∀ {ivSeed : ByteArray} {limits : Limits} {doc : Doc.Doc} {edits : Edits}
    {sups : List Supersede} {aux : List AuxStream} {out : ByteArray},
    writeUpdate limits doc edits sups aux ivSeed = .ok out →
    Open.openFile limits doc.file.bytes = .ok doc.file →
    ∃ p d', planUpdate limits doc edits sups aux ivSeed = .ok p ∧ Open.openFile limits out = .ok d' ∧
      d'.crypt = doc.file.crypt ∧
      ∀ n, n ∉ p.keys → ∀ g v, doc.file.getObject limits n g = .ok v →
        d'.getObject limits n g = .ok v

end LeanPdfSpec
