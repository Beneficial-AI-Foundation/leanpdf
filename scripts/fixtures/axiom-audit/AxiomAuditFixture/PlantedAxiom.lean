/-!
Axiom-audit fixture (task 18.3): a planted fourth axiom. `planted` is a project `axiom` and
`uses_planted` a theorem that depends on it; neither is listed anywhere. The audit must fail
and name both. Not part of the library: compiled into a temporary directory by `run.sh`.
-/

namespace AxiomAuditFixture.PlantedAxiom

/-- A fourth axiom (inconsistent on purpose). -/
axiom planted : False

/-- A clean neighbour: must not be reported. -/
theorem clean_neighbour : 1 + 1 = 2 := rfl

/-- Depends on `planted`. -/
theorem uses_planted : 1 = 2 := planted.elim

end AxiomAuditFixture.PlantedAxiom
