import SafePdf.Shell.Effect
import SPECS_FOR_HUMANS.«Privacy & Security».WhichFilesTheAppTouches

/-!
# Proofs of the Privacy & Security primary specs: WhichFilesTheAppTouches

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`SafePdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».WhichFilesTheAppTouches` is proved here under the same
name in `SafePdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.fs_ops_user_justified` holds: it is
`SafePdf.Shell.Effect.fs_ops_user_justified`. -/
theorem fs_ops_user_justified : SafePdfSpec.fs_ops_user_justified :=
  @SafePdf.Shell.Effect.fs_ops_user_justified

/-- `SafePdfSpec.cliGrant_named` holds: it is
`SafePdf.Shell.Effect.cliGrant_named`. -/
theorem cliGrant_named : SafePdfSpec.cliGrant_named :=
  @SafePdf.Shell.Effect.cliGrant_named

/-- `SafePdfSpec.fs_ops_covered` holds: it is
`SafePdf.Shell.Effect.fs_ops_covered`. -/
theorem fs_ops_covered : SafePdfSpec.fs_ops_covered :=
  @SafePdf.Shell.Effect.fs_ops_covered

/-- `SafePdfSpec.filesTouched_eq_fsOps` holds: it is
`SafePdf.Shell.Effect.filesTouched_eq_fsOps`. -/
theorem filesTouched_eq_fsOps : SafePdfSpec.filesTouched_eq_fsOps :=
  @SafePdf.Shell.Effect.filesTouched_eq_fsOps

end SafePdf.Proofs
