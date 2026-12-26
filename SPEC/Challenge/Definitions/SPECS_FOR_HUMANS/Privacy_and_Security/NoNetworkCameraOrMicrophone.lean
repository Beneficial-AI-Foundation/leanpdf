import LeanPdf.Shell.Effect

/-!
# Privacy & Security: no network, camera or microphone

Primary specs (Plan.md §10, §3; the VeriApps Guide's Appendix C.3.1 and C.2.6): the Lean
programs' fixed list of operations (`LeanPdf.Shell.Effect.Op`) has no network, camera or
microphone operation. Each statement is exactly that of the existing theorem in
`LeanPdf.Shell.Effect`, restated by `LeanPdfProof.ForHumans.PrivacySecurity.
NoNetworkCameraOrMicrophone`.
-/

namespace LeanPdfSpec

open LeanPdf.Shell.Effect

/--PRIMARY SPEC
The fixed list of operations used by the Linux and Windows viewer, rendering worker and inspector has no
operation labelled for network access. The theorem checks the labels in Op.cap. It does not verify
the implementation of each operation. Handing a web address to the web browser has a label of its
own, because the browser is another program and makes the connection itself; the topic OpeningLinks
says when that may happen. Two operations send commands to Tcl/Tk, a general scripting
language. The viewer checks command words and removes Tcl's socket command at startup. Separate
build checks examine raw input and output calls and look for network references in our compiled
code, including the macOS app's Swift code. The linked Lean runtime and window toolkits contain
networking code. The interpreter that performs the operations is reviewed by hand and lies outside
the proof.
(primary-spec)
-/
def no_network : Prop :=
  ∀ {α : Type} (o : Op α), o.cap ≠ .network

/--PRIMARY SPEC
No operation in the Lean programs' fixed list carries a camera label. The theorem checks the
labels in Op.cap. It does not verify what the operations do. Separate build checks look for camera
interfaces and libraries in the compiled viewer, worker and macOS app, and for a camera permission
request in the macOS app. The Swift code is outside the proof.
(primary-spec)
-/
def no_camera : Prop :=
  ∀ {α : Type} (o : Op α), o.cap ≠ .camera

/--PRIMARY SPEC
No operation in the Lean programs' fixed list carries a microphone label. The theorem checks the
labels in Op.cap. It does not verify what the operations do. Separate build checks look for
microphone and audio-input interfaces and libraries in the compiled viewer, worker and macOS app,
and for a microphone permission request in the macOS app. The Swift code is outside the proof.
(primary-spec)
-/
def no_microphone : Prop :=
  ∀ {α : Type} (o : Op α), o.cap ≠ .microphone

end LeanPdfSpec
