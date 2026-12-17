import LeanPdf.Shell.Effect
import SPECS_FOR_HUMANS.«Privacy & Security».WhichFilesTheAppTouches

/-!
# Proofs of the Privacy & Security primary specs: WhichFilesTheAppTouches

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`LeanPdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».WhichFilesTheAppTouches` is proved here under the same
name in `LeanPdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.fs_ops_user_justified` holds: it is
`LeanPdf.Shell.Effect.fs_ops_user_justified`. -/
theorem fs_ops_user_justified : LeanPdfSpec.fs_ops_user_justified :=
  @LeanPdf.Shell.Effect.fs_ops_user_justified

/-- `LeanPdfSpec.cliGrant_named` holds: it is
`LeanPdf.Shell.Effect.cliGrant_named`. -/
theorem cliGrant_named : LeanPdfSpec.cliGrant_named :=
  @LeanPdf.Shell.Effect.cliGrant_named

/-- `LeanPdfSpec.fs_ops_covered` holds: it is
`LeanPdf.Shell.Effect.fs_ops_covered`. -/
theorem fs_ops_covered : LeanPdfSpec.fs_ops_covered :=
  @LeanPdf.Shell.Effect.fs_ops_covered

/-- `LeanPdfSpec.filesTouched_eq_fsOps` holds: it is
`LeanPdf.Shell.Effect.filesTouched_eq_fsOps`. -/
theorem filesTouched_eq_fsOps : LeanPdfSpec.filesTouched_eq_fsOps :=
  @LeanPdf.Shell.Effect.filesTouched_eq_fsOps

end LeanPdf.Proofs
