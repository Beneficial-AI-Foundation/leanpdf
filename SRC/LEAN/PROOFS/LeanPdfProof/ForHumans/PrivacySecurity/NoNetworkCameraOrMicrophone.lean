import LeanPdf.Shell.Effect
import SPECS_FOR_HUMANS.«Privacy & Security».NoNetworkCameraOrMicrophone

/-!
# Proofs of the Privacy & Security primary specs: NoNetworkCameraOrMicrophone

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`LeanPdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».NoNetworkCameraOrMicrophone` is proved here under the same
name in `LeanPdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.no_network` holds: it is
`LeanPdf.Shell.Effect.no_network`. -/
theorem no_network : LeanPdfSpec.no_network :=
  @LeanPdf.Shell.Effect.no_network

/-- `LeanPdfSpec.no_camera` holds: it is
`LeanPdf.Shell.Effect.no_camera`. -/
theorem no_camera : LeanPdfSpec.no_camera :=
  @LeanPdf.Shell.Effect.no_camera

/-- `LeanPdfSpec.no_microphone` holds: it is
`LeanPdf.Shell.Effect.no_microphone`. -/
theorem no_microphone : LeanPdfSpec.no_microphone :=
  @LeanPdf.Shell.Effect.no_microphone

end LeanPdf.Proofs
