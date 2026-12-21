import LeanPdf.Core.Xref.Chain

/-!
# Model: the `/Prev` relation between cross-reference sections

Plan.md §10 (specification library), §5.2, §4 S2; the VeriApps Guide's Appendix C.1 (SPECS holds
"any definitions needed only to state them"). Moved verbatim from `LeanPdfProof.Spec.XrefTerm`
by task 19.3a, keeping its namespace (`LeanPdf.Spec.XrefTerm`), so every proof that uses these
names is unchanged. The primary spec `LeanPdfSpec.loadChain_cycle_rejected` is stated with them.
-/

namespace LeanPdf.Spec.XrefTerm

open LeanPdf LeanPdf.Core.Xref LeanPdf.Core.Xref.Chain

/-- One `/Prev` step: the section at `o` (classic table or xref stream, `parseSection`)
parses and its trailer's `/Prev` is `o'`. -/
def PrevStep (limits : Limits) (bytes : ByteArray) (o o' : Nat) : Prop :=
  ∃ sec tr, parseSection limits bytes o = .ok (sec, tr) ∧ tr.prev? = some o'

/-- Reflexive-transitive closure of `PrevStep`: a `/Prev` path from `o` to `t`. -/
inductive PrevReach (limits : Limits) (bytes : ByteArray) : Nat → Nat → Prop
  /-- The empty path. -/
  | refl (o : Nat) : PrevReach limits bytes o o
  /-- One step, then a path. -/
  | step {o o' t : Nat} : PrevStep limits bytes o o' → PrevReach limits bytes o' t →
      PrevReach limits bytes o t

end LeanPdf.Spec.XrefTerm
