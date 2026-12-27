import LeanGtk.Core.Len

/-!
Axiom-audit fixture (task 30.9): a theorem proved with `sorry` in a file that imports lean-gtk. In a
build with the option `gtk` the audit must fail and name it. Not part of the library: compiled into a
temporary directory by `run.sh`.
-/

namespace AxiomAuditFixture.GtkSorry

/-- Proved by `sorry`. -/
theorem unproved (x : LeanGtk.Len) : x + 0 = x := by sorry

end AxiomAuditFixture.GtkSorry
