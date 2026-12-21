/-!
Axiom-audit fixture (task 18.3): a theorem proved with `sorry` (`sorryAx`). The audit must
fail and name it. Not part of the library: compiled into a temporary directory by `run.sh`
(the compile prints the usual "declaration uses 'sorry'" warning).
-/

namespace AxiomAuditFixture.Sorry

/-- Proved by `sorry`. -/
theorem unproved (n : Nat) : n + 0 = n := by sorry

end AxiomAuditFixture.Sorry
