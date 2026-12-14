import SafePdf.Core.Write.Incremental
import MODELS.Write

/-!
# Correctness: saving notes into a PDF (primary specs)

Plan.md §4 C7/S8, §10; the VeriApps Guide's Appendix C.3.1 (each primary spec is a
`def … : Prop` directly after its PRIMARY SPEC docstring, proved under the same name in
`SafePdfProof.ForHumans.Correctness.SavingNotes`). Ledger task 19.3c, Decisions 19.3 (VAL-6:
the save specs sit under Correctness).

The statement is exactly that of `SafePdf.Spec.Write.writeAnnots_value`; its side condition
`EncKept` is the model `MODELS.Write`.
-/

namespace SafePdfSpec

open SafePdf SafePdf.Core
open SafePdf.Core.Write.Incremental
open SafePdf.Spec.Write (EncKept)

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
