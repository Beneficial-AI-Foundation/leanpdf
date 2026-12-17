import SPECS_FOR_HUMANS.Correctness.ReadingThePdfFormat
import LeanPdfProof.Spec.LexEquiv
import LeanPdfProof.Spec.ObjEquiv
import LeanPdfProof.Spec.RoundTripCore
import LeanPdfProof.Spec.Content
import LeanPdfProof.Spec.RepairAgree

/-!
# Proofs of the primary specs: Correctness — reading the PDF format

Plan.md §10 and the VeriApps Guide's Appendix C.3.1: each primary spec
`LeanPdfSpec.<name>` (in `SPECS_FOR_HUMANS.Correctness.ReadingThePdfFormat`) is proved here
under the same name in the namespace `LeanPdf.Proofs`, by the existing theorem (nothing is
re-proved); task 19.3b.
-/

namespace LeanPdf.Proofs

/-- Proof of `LeanPdfSpec.repair_agrees_with_strict`: `Spec.RepairAgree.repair_agrees_with_strict`. -/
theorem repair_agrees_with_strict : LeanPdfSpec.repair_agrees_with_strict :=
  @LeanPdf.Spec.RepairAgree.repair_agrees_with_strict

/-- Proof of `LeanPdfSpec.step_iff_exec`: `Spec.Content.step_iff_exec`. -/
theorem step_iff_exec : LeanPdfSpec.step_iff_exec :=
  LeanPdf.Spec.Content.step_iff_exec

/-- Proof of `LeanPdfSpec.parseObject_print`: `Spec.RoundTripCore.parseObject_print`. -/
theorem parseObject_print : LeanPdfSpec.parseObject_print :=
  LeanPdf.Spec.RoundTripCore.parseObject_print

/-- Proof of `LeanPdfSpec.parseObj_ok_iff`: `Spec.ObjEquiv.parseObj_ok_iff`. -/
theorem parseObj_ok_iff : LeanPdfSpec.parseObj_ok_iff :=
  @LeanPdf.Spec.ObjEquiv.parseObj_ok_iff

/-- `LeanPdfSpec.next_eq` follows from `LeanPdf.Spec.LexEquiv.next_eq`. -/
theorem next_eq : LeanPdfSpec.next_eq :=
  @LeanPdf.Spec.LexEquiv.next_eq

end LeanPdf.Proofs
