import SPECS_FOR_HUMANS.Stability.SizeAndWorkLimits
import SafePdfProof.Spec.Budget
import SafePdfProof.Spec.FlateWork

/-!
# Proofs: Stability, size and work limits

Plan.md §10; the VeriApps Guide's Appendix C.3.1: each spec of
`SPECS_FOR_HUMANS.Stability.SizeAndWorkLimits`
is proved here under the same name, in namespace `SafePdf.Proofs`, by the existing theorem
it restates (no re-proof). Ledger task 19.3c, Decisions 19.3.
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.page_contents_within_budget` holds: it is `SafePdf.Spec.Budget.page_contents_within_budget`. -/
theorem page_contents_within_budget : SafePdfSpec.page_contents_within_budget := @SafePdf.Spec.Budget.page_contents_within_budget

/-- `SafePdfSpec.decodeStreamB_size_le` follows from `SafePdf.Core.Filter.decodeStreamB_size_le`. -/
theorem decodeStreamB_size_le : SafePdfSpec.decodeStreamB_size_le :=
  @SafePdf.Core.Filter.decodeStreamB_size_le

/-- `SafePdfSpec.flateDecodeW_steps_le` holds: it is `SafePdf.Spec.FlateWork.flateDecodeW_steps_le`. -/
theorem flateDecodeW_steps_le : SafePdfSpec.flateDecodeW_steps_le := @SafePdf.Spec.FlateWork.flateDecodeW_steps_le

/-- `SafePdfSpec.decode_pixels` holds: it is `SafePdf.Quarantine.DCT.decode_pixels`. -/
theorem decode_pixels : SafePdfSpec.decode_pixels := @SafePdf.Quarantine.DCT.decode_pixels

/-- `SafePdfSpec.outline_bounded` holds: it is `SafePdf.Api.outline_bounded`. -/
theorem outline_bounded : SafePdfSpec.outline_bounded := @SafePdf.Api.outline_bounded

end SafePdf.Proofs
