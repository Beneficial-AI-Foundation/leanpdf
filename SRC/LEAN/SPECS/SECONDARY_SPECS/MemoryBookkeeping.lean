import SafePdf.Shell.App.Budget

/-!
# Secondary spec: the viewer's memory bookkeeping

Plan.md §3 S3, §10; the VeriApps Guide's Appendix C.3.1 (secondary specs are marked SECONDARY
SPEC and do not appear in `specs.csv`). Ledger task 19.3c, VAL-5: the pool invariant is a fact
about the viewer's own bookkeeping, not a user-visible promise, so it is a secondary spec. Its
proof is `SafePdf.Proofs.used_le_ceiling` in `SafePdfProof.ForHumans.Secondary.MemoryBookkeeping`.
-/

namespace SafePdfSpec

open SafePdf.Shell.App.Budget

/--SECONDARY SPEC
The viewer's record of memory set aside for work in progress never exceeds its ceiling: the data
structure cannot represent an over-ceiling state (`Pool.inv`). This is about the viewer's own
bookkeeping, not a measurement of the memory actually used.
-/
def used_le_ceiling : Prop :=
  ∀ (p : Pool), p.used ≤ p.ceiling

end SafePdfSpec
