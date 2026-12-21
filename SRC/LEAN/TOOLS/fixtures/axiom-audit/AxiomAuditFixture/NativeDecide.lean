/-!
Axiom-audit fixture (task 18.3): `native_decide`, which trusts the compiler (in v4.36 through
an auxiliary axiom `…._native.native_decide.ax_…`, earlier through `Lean.ofReduceBool`). The
audit must fail and name the theorem. Not part of the library:
compiled into a temporary directory by `run.sh`.
-/

namespace AxiomAuditFixture.NativeDecide

/-- Proved by evaluating compiled code. -/
theorem by_native : 2 ^ 10 = 1024 := by native_decide

end AxiomAuditFixture.NativeDecide
