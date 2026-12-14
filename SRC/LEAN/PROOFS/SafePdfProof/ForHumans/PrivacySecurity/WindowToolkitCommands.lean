import SafePdf.Shell.Effect
import SPECS_FOR_HUMANS.«Privacy & Security».WindowToolkitCommands

/-!
# Proofs of the Privacy & Security primary specs: WindowToolkitCommands

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`SafePdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».WindowToolkitCommands` is proved here under the same
name in `SafePdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.tclStream_safe` holds: it is
`SafePdf.Shell.Effect.tclStream_safe`. -/
theorem tclStream_safe : SafePdfSpec.tclStream_safe :=
  @SafePdf.Shell.Effect.tclStream_safe

end SafePdf.Proofs
