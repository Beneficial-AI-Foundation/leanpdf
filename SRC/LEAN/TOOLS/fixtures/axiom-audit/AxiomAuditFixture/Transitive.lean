import PlantedLib.Ax

/-!
Axiom-audit fixture (task 18.3): a project theorem that reaches a planted axiom only
transitively, through `PlantedLib.small` in a module outside the audited prefix. The audit
must fail and name `bounded`. Not part of the library: compiled by `run.sh`.
-/

namespace AxiomAuditFixture.Transitive

/-- Depends on `PlantedLib.trustMe` through `PlantedLib.small`. -/
theorem bounded (n : Nat) : n < 2000 := Nat.lt_trans (PlantedLib.small n) (by decide)

end AxiomAuditFixture.Transitive
