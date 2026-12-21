import SPECS_FOR_HUMANS.Stability.SizeAndWorkLimits
import LeanPdfProof.Spec.Budget
import LeanPdfProof.Spec.FlateWork

/-!
# Proofs: Stability, size and work limits

Plan.md §10; the VeriApps Guide's Appendix C.3.1: each spec of
`SPECS_FOR_HUMANS.Stability.SizeAndWorkLimits`
is proved here under the same name, in namespace `LeanPdf.Proofs`, by the existing theorem
it restates (no re-proof). Ledger task 19.3c, Decisions 19.3.
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.page_contents_within_budget` holds: it is `LeanPdf.Spec.Budget.page_contents_within_budget`. -/
theorem page_contents_within_budget : LeanPdfSpec.page_contents_within_budget := @LeanPdf.Spec.Budget.page_contents_within_budget

/-- `LeanPdfSpec.decodeStreamB_size_le` follows from `LeanPdf.Core.Filter.decodeStreamB_size_le`. -/
theorem decodeStreamB_size_le : LeanPdfSpec.decodeStreamB_size_le :=
  @LeanPdf.Core.Filter.decodeStreamB_size_le

/-- `LeanPdfSpec.flateDecodeW_steps_le` holds: it is `LeanPdf.Spec.FlateWork.flateDecodeW_steps_le`. -/
theorem flateDecodeW_steps_le : LeanPdfSpec.flateDecodeW_steps_le := @LeanPdf.Spec.FlateWork.flateDecodeW_steps_le

/-- `LeanPdfSpec.decode_pixels` holds: it is `LeanPdf.Quarantine.DCT.decode_pixels`. -/
theorem decode_pixels : LeanPdfSpec.decode_pixels := @LeanPdf.Quarantine.DCT.decode_pixels

/-- `LeanPdfSpec.outline_bounded` holds: it is `LeanPdf.Api.outline_bounded`. -/
theorem outline_bounded : LeanPdfSpec.outline_bounded := @LeanPdf.Api.outline_bounded

end LeanPdf.Proofs
