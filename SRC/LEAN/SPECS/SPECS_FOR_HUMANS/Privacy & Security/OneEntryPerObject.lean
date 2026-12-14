import SafePdf.Core.Xref.Chain
import MODELS.Unambiguous

/-!
# Privacy & Security: one entry per object number

Primary specs (Plan.md §10, §4 S6; ISO 32000-2 §7.5.6; the VeriApps Guide's Appendix C.3.1): a
file's numbered parts resolve without ambiguity across incremental updates. Each statement is
exactly that of the existing theorem in `SafePdfProof.Spec.Unambiguous`, restated by
`SafePdfProof.ForHumans.PrivacySecurity.OneEntryPerObject`; `resolveEntry` is in
`MODELS.Unambiguous`.
-/

namespace SafePdfSpec

open SafePdf SafePdf.Core.Xref SafePdf.Core.Xref.Chain SafePdf.Spec.Unambiguous

/--PRIMARY SPEC
Every part of a PDF (a page, a font, an image and so on) has an object number, which each saved
revision's index can list. Looking a number up finds an entry exactly when the history of
revisions reads successfully and some revision lists that number, and the entry found is the one
from the newest such revision (it may mark the part as deleted); this does not promise that every
lookup succeeds. Proved for the reader without a decoding budget, which the viewer's budgeted
reader is proved to match only for budgets above about 9 TiB (more for larger files).
(primary-spec)
-/
def resolveEntry_eq_some_iff : Prop :=
  ∀ {limits : Limits} {bytes : ByteArray} {n : Nat} {e : XrefEntry},
    resolveEntry limits bytes n = .ok (some e) ↔
      ∃ revs, loadChain limits bytes = .ok revs ∧
        ∃ i, ∃ h : i < revs.length, (n, e) ∈ revs[i].1.entries ∧
          ∀ j, ∀ hj : j < i, n ∉ (revs[j]'(Nat.lt_trans hj h)).1.entries.map Prod.fst

/--PRIMARY SPEC
When the indexes of all of a file's revisions are combined, the combined index lists each object
number at most once, so no part of the file has two competing entries. (primary-spec)
-/
def mergeChain_keys_nodup : Prop :=
  ∀ (revs : List Revision), ((mergeChain revs).entries.map Prod.fst).Nodup

end SafePdfSpec
