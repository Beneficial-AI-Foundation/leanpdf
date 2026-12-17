import SECONDARY_SPECS.MemoryBookkeeping

/-!
# Proofs: secondary spec, the viewer's memory bookkeeping

Plan.md §10; the VeriApps Guide's Appendix C.3.1: each spec of
`SECONDARY_SPECS.MemoryBookkeeping`
is proved here under the same name, in namespace `LeanPdf.Proofs`, by the existing theorem
it restates (no re-proof). Ledger task 19.3c, Decisions 19.3.
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.used_le_ceiling` holds: it is `LeanPdf.Shell.App.Budget.Pool.used_le_ceiling`. -/
theorem used_le_ceiling : LeanPdfSpec.used_le_ceiling := @LeanPdf.Shell.App.Budget.Pool.used_le_ceiling

end LeanPdf.Proofs
