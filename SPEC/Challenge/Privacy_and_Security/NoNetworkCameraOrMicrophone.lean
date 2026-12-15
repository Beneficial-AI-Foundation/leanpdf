import Challenge.Definitions.SPECS_FOR_HUMANS.Privacy_and_Security.NoNetworkCameraOrMicrophone

namespace SafePdf.Proofs

/-- The fixed list of operations used by the Linux viewer, rendering worker and inspector has no operation labelled for network access. The theorem checks the labels in Op.cap. It does not verify the implementation of each operation. Two operations send commands to Tcl/Tk, a general scripting language. The viewer checks command words and removes Tcl's socket command at startup. Separate build checks examine raw input and output calls and look for network references in our compiled code, including the macOS app's Swift code. The linked Lean runtime and window toolkits contain networking code. The interpreter that performs the operations is reviewed by hand and lies outside the proof. -/
theorem no_network : SafePdfSpec.no_network := sorry

/-- No operation in the Lean programs' fixed list carries a camera label. The theorem checks the labels in Op.cap. It does not verify what the operations do. Separate build checks look for camera interfaces and libraries in the compiled viewer, worker and macOS app, and for a camera permission request in the macOS app. The Swift code is outside the proof. -/
theorem no_camera : SafePdfSpec.no_camera := sorry

/-- No operation in the Lean programs' fixed list carries a microphone label. The theorem checks the labels in Op.cap. It does not verify what the operations do. Separate build checks look for microphone and audio-input interfaces and libraries in the compiled viewer, worker and macOS app, and for a microphone permission request in the macOS app. The Swift code is outside the proof. -/
theorem no_microphone : SafePdfSpec.no_microphone := sorry

end SafePdf.Proofs
