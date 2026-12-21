/-!
Axiom-audit fixture (task 18.3): a clean module. Its theorems use only the three standard
axioms (`propext` through `simp`, `Classical.choice` through `Classical.em`); the audit must
pass. Not part of the library: compiled into a temporary directory by `run.sh`.
-/

namespace AxiomAuditFixture.Clean

/-- No axiom at all. -/
theorem refl_nat (n : Nat) : n = n := rfl

/-- `propext` (and friends) through `simp`. -/
theorem and_true_iff (p : Prop) : (p ∧ True) = p := by simp

/-- `Classical.choice` through excluded middle. -/
theorem em (p : Prop) : p ∨ ¬p := Classical.em p

/-- A definition with a recursive equation, so compiler-generated theorems exist too. -/
def double : Nat → Nat
  | 0 => 0
  | n + 1 => double n + 2

/-- Uses the equation lemmas of `double`. -/
theorem double_succ (n : Nat) : double (n + 1) = double n + 2 := by simp [double]

end AxiomAuditFixture.Clean
