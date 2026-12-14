import SafePdfProof.Spec.Unambiguous
import SPECS_FOR_HUMANS.«Privacy & Security».OneEntryPerObject

/-!
# Proofs of the Privacy & Security primary specs: OneEntryPerObject

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`SafePdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».OneEntryPerObject` is proved here under the same
name in `SafePdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.resolveEntry_eq_some_iff` holds: it is
`SafePdf.Spec.Unambiguous.resolveEntry_eq_some_iff`. -/
theorem resolveEntry_eq_some_iff : SafePdfSpec.resolveEntry_eq_some_iff :=
  @SafePdf.Spec.Unambiguous.resolveEntry_eq_some_iff

/-- `SafePdfSpec.mergeChain_keys_nodup` holds: it is
`SafePdf.Spec.Unambiguous.mergeChain_keys_nodup`. -/
theorem mergeChain_keys_nodup : SafePdfSpec.mergeChain_keys_nodup :=
  @SafePdf.Spec.Unambiguous.mergeChain_keys_nodup

end SafePdf.Proofs
