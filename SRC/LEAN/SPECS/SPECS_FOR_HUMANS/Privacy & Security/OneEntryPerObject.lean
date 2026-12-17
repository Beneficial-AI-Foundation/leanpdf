import LeanPdf.Core.Xref.Chain
import MODELS.Unambiguous

/-!
# Privacy & Security: one entry per object number

Primary spec (Plan.md §10, §4 S6; ISO 32000-2 §7.5.6; the VeriApps Guide's Appendix C.3.1): a
file's numbered parts resolve without ambiguity across incremental updates. The statement is
exactly that of the existing theorem in `LeanPdfProof.Spec.Unambiguous`, restated by
`LeanPdfProof.ForHumans.PrivacySecurity.OneEntryPerObject`; `resolveEntry` is in
`MODELS.Unambiguous`.
-/

namespace LeanPdfSpec

open LeanPdf LeanPdf.Core.Xref LeanPdf.Core.Xref.Chain LeanPdf.Spec.Unambiguous

/--PRIMARY SPEC
A PDF object's number can appear in several saved revisions. A lookup finds an entry exactly when
the history reads successfully and some revision lists that number. The newest such revision wins,
even if it marks the object as deleted. This describes resolveEntry, a reference lookup over the
unbudgeted revision reader loadChain. The viewers and API use loadChainB, which charges decodes to
a budget. The theorem loadChainB_eq equates its result with loadChain only for a starting budget
of at least maxRevisions × (maxFilters + 1) × (maxDecodedStreamBytes + file size). At the defaults
that requires 9 TiB plus 36,864 bytes per byte of the file, far above the 1 GiB available per
operation. No theorem establishes this lookup rule at Api.openBytes. It concerns strict opening
only. With repair enabled, a nonfinal error can instead lead to an index rebuilt by scanning the
file.
(primary-spec)
-/
def resolveEntry_eq_some_iff : Prop :=
  ∀ {limits : Limits} {bytes : ByteArray} {n : Nat} {e : XrefEntry},
    resolveEntry limits bytes n = .ok (some e) ↔
      ∃ revs, loadChain limits bytes = .ok revs ∧
        ∃ i, ∃ h : i < revs.length, (n, e) ∈ revs[i].1.entries ∧
          ∀ j, ∀ hj : j < i, n ∉ (revs[j]'(Nat.lt_trans hj h)).1.entries.map Prod.fst

end LeanPdfSpec
