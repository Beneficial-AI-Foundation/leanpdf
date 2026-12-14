/-!
Axiom-audit fixture (task 18.3): a planted axiom in a module **outside** the audited prefix,
standing for a dependency. `AxiomAuditFixture.Transitive` uses it through a definition; the
audit must follow the dependency into this module and fail there. Not part of the library.
-/

namespace PlantedLib

/-- A fourth axiom in non-project code. -/
axiom trustMe : ∀ n : Nat, n < 1000

/-- A clean-looking lemma whose proof rests on `trustMe`. -/
theorem small (n : Nat) : n < 1000 := trustMe n

end PlantedLib
