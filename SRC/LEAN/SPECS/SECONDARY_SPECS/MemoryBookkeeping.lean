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
The Linux viewer's recorded reservations for work and for photos stay within each pool's own
ceiling. Pool.used_le_ceiling follows directly from Pool.inv, which every pool must carry. It says
nothing about actual memory use or whether the ceiling stays fixed. The viewer starts both pools
empty with fixed ceilings. Pool.release_ceiling and Pool.makeRoom_ceiling prove that releasing a
reservation and making room preserve the ceiling. There is no corresponding theorem for
Pool.reserve, Pool.admit or Pool.admitPhoto, and the shell could construct a new pool with a
different ceiling. The macOS app does not use this structure.
-/
def used_le_ceiling : Prop :=
  ∀ (p : Pool), p.used ≤ p.ceiling

end SafePdfSpec
