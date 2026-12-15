import SECONDARY_SPECS.MemoryBookkeeping

/-!
# Proofs: secondary spec, the viewer's memory bookkeeping

Plan.md §10; the VeriApps Guide's Appendix C.3.1: each spec of
`SECONDARY_SPECS.MemoryBookkeeping`
is proved here under the same name, in namespace `SafePdf.Proofs`, by the existing theorem
it restates (no re-proof). Ledger task 19.3c, Decisions 19.3.
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.used_le_ceiling` holds: it is `SafePdf.Shell.App.Budget.Pool.used_le_ceiling`. -/
theorem used_le_ceiling : SafePdfSpec.used_le_ceiling := @SafePdf.Shell.App.Budget.Pool.used_le_ceiling

end SafePdf.Proofs
