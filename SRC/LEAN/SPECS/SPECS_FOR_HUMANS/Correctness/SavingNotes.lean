import SafePdf.Core.Write.Incremental
import MODELS.Write
import MODELS.Unambiguous

/-!
# Correctness: saving notes into a PDF (primary specs)

Plan.md §4 C7/S8, §10; the VeriApps Guide's Appendix C.3.1 (each primary spec is a
`def … : Prop` directly after its PRIMARY SPEC docstring, proved under the same name in
`SafePdfProof.ForHumans.Correctness.SavingNotes`). Ledger task 19.3c, Decisions 19.3 (VAL-6:
the save specs sit under Correctness).

Each statement is exactly that of the same-named theorem in `SafePdf.Spec.Write`; the side
condition `EncKept` is the model `MODELS.Write`, the object lookup `resolveEntry` the model
`MODELS.Unambiguous` (the orchestrator added the two append-only specs at the wave-82
integration, once `resolveEntry` had moved).
-/

namespace SafePdfSpec

open SafePdf SafePdf.Core
open SafePdf.Core.Write.Incremental
open SafePdf.Spec.Write (EncKept)
open SafePdf.Core.Xref.Chain (loadChain)
open SafePdf.Spec.Unambiguous (resolveEntry)

/--PRIMARY SPEC
On a successful save of highlights and notes, the saved file is the original file with new bytes added at the end: the original bytes stay unchanged at the start, every object the save does not touch is found exactly where it was, and the result opens again without repair, each covered page listing its old notes in order followed by the new ones. This is proved of the bytes the Lean engine returns; reopening in the full viewer, rendering, and writing the bytes to disk (the unverified shell) are not covered.
Each planned page matches the object number and generation of the original page at its index.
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
Deleting a note does not erase it: editing or deleting notes also only adds bytes at the end of the file, so earlier revisions, deleted notes included, stay in the saved file — do not rely on deletion to remove sensitive text. On a successful save the original bytes stay unchanged at the start, untouched objects keep their entries, the result opens again without repair, each edited page lists its kept old notes followed by the new ones, and each replaced object reads back as its new version. The theorem proves the old bytes remain, not that every deleted note is readable (an encrypted one may not be); it concerns the bytes the Lean engine returns, and writing them to disk is done by the unverified shell, which is not covered. Each planned page matches the object number and generation of the original page at its index.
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
After a successful save of highlights and notes, the saved file opens again with the same encryption settings, and every original object the save does not replace, and that read back successfully before, reads back with exactly the same content. This assumes that opening the original file's bytes gives the document being saved, and that the save keeps its encryption entry (the file is unencrypted, or the save does not rewrite that entry: the condition EncKept). It is about the bytes the Lean engine produces; writing them to disk is done by the unverified shell and is not covered.
(primary-spec)
-/
def writeAnnots_value : Prop :=
  ∀ {ivSeed : ByteArray} {limits : Limits} {doc : Doc.Doc} {marks : Marks} {aux : List AuxStream}
    {out : ByteArray}, writeAnnots limits doc marks aux ivSeed = .ok out →
    Open.openFile limits doc.file.bytes = .ok doc.file → ∀ {p : Plan},
    plan limits doc marks aux ivSeed = .ok p → EncKept doc p →
    ∃ d', Open.openFile limits out = .ok d' ∧ d'.crypt = doc.file.crypt ∧
      ∀ n, n ∉ p.keys → ∀ g v, doc.file.getObject limits n g = .ok v →
        d'.getObject limits n g = .ok v

end SafePdfSpec
