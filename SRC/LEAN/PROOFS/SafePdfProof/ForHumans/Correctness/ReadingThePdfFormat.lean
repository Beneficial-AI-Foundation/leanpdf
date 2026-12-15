import SPECS_FOR_HUMANS.Correctness.ReadingThePdfFormat
import SafePdfProof.Spec.LexEquiv
import SafePdfProof.Spec.ObjEquiv
import SafePdfProof.Spec.RoundTripCore
import SafePdfProof.Spec.Content
import SafePdfProof.Spec.RepairAgree

/-!
# Proofs of the primary specs: Correctness — reading the PDF format

Plan.md §10 and the VeriApps Guide's Appendix C.3.1: each primary spec
`SafePdfSpec.<name>` (in `SPECS_FOR_HUMANS.Correctness.ReadingThePdfFormat`) is proved here
under the same name in the namespace `SafePdf.Proofs`, by the existing theorem (nothing is
re-proved); task 19.3b.
-/

namespace SafePdf.Proofs

/-- Proof of `SafePdfSpec.repair_agrees_with_strict`: `Spec.RepairAgree.repair_agrees_with_strict`. -/
theorem repair_agrees_with_strict : SafePdfSpec.repair_agrees_with_strict :=
  @SafePdf.Spec.RepairAgree.repair_agrees_with_strict

/-- Proof of `SafePdfSpec.step_iff_exec`: `Spec.Content.step_iff_exec`. -/
theorem step_iff_exec : SafePdfSpec.step_iff_exec :=
  SafePdf.Spec.Content.step_iff_exec

/-- Proof of `SafePdfSpec.parseObject_print`: `Spec.RoundTripCore.parseObject_print`. -/
theorem parseObject_print : SafePdfSpec.parseObject_print :=
  SafePdf.Spec.RoundTripCore.parseObject_print

/-- Proof of `SafePdfSpec.parseObj_ok_iff`: `Spec.ObjEquiv.parseObj_ok_iff`. -/
theorem parseObj_ok_iff : SafePdfSpec.parseObj_ok_iff :=
  @SafePdf.Spec.ObjEquiv.parseObj_ok_iff

/-- `SafePdfSpec.next_eq` follows from `SafePdf.Spec.LexEquiv.next_eq`. -/
theorem next_eq : SafePdfSpec.next_eq :=
  @SafePdf.Spec.LexEquiv.next_eq

end SafePdf.Proofs
