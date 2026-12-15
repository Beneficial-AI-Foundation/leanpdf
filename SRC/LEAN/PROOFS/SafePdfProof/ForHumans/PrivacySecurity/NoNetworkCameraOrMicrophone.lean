import SafePdf.Shell.Effect
import SPECS_FOR_HUMANS.«Privacy & Security».NoNetworkCameraOrMicrophone

/-!
# Proofs of the Privacy & Security primary specs: NoNetworkCameraOrMicrophone

Plan.md §10 (proofs library), the VeriApps Guide's Appendix C.3.1: each primary spec
`SafePdfSpec.<name>` of
`SPECS_FOR_HUMANS.«Privacy & Security».NoNetworkCameraOrMicrophone` is proved here under the same
name in `SafePdf.Proofs`, by the existing theorem that states it (nothing is re-proved).
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.no_network` holds: it is
`SafePdf.Shell.Effect.no_network`. -/
theorem no_network : SafePdfSpec.no_network :=
  @SafePdf.Shell.Effect.no_network

/-- `SafePdfSpec.no_camera` holds: it is
`SafePdf.Shell.Effect.no_camera`. -/
theorem no_camera : SafePdfSpec.no_camera :=
  @SafePdf.Shell.Effect.no_camera

/-- `SafePdfSpec.no_microphone` holds: it is
`SafePdf.Shell.Effect.no_microphone`. -/
theorem no_microphone : SafePdfSpec.no_microphone :=
  @SafePdf.Shell.Effect.no_microphone

end SafePdf.Proofs
