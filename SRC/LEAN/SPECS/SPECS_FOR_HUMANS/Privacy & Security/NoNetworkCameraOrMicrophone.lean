import SafePdf.Shell.Effect

/-!
# Privacy & Security: no network, camera or microphone

Primary specs (Plan.md §10, §3; the VeriApps Guide's Appendix C.3.1 and C.2.6): the Lean
programs' fixed list of operations (`SafePdf.Shell.Effect.Op`) has no network, camera or
microphone operation. Each statement is exactly that of the existing theorem in
`SafePdf.Shell.Effect`, restated by `SafePdfProof.ForHumans.PrivacySecurity.
NoNetworkCameraOrMicrophone`.
-/

namespace SafePdfSpec

open SafePdf.Shell.Effect

/--PRIMARY SPEC
None of the operations the Lean programs (the Linux viewer, the rendering worker and the
inspector) are written against uses the network: this is true by construction, because no such
operation exists in their one fixed list. That the programs can act only through that list rests
on how Lean's types work and on a build-time scan showing that only the small trusted interpreter
does real input and output; another scan finds no reference to networking in our code in the
built programs, including the macOS app's Swift code, although the Lean runtime and window
toolkits linked into them do contain networking code. The interpreter, the Swift code and those
libraries are not covered by the proof. (primary-spec)
-/
def no_network : Prop :=
  ∀ {α : Type} (o : Op α), o.cap ≠ .network

/--PRIMARY SPEC
No operation in the Lean programs' fixed list uses a camera: true by construction, as for the
network. Build-time scans look for camera interfaces and libraries in the built viewer, worker
and macOS app, and for a camera permission request in the macOS app; the macOS app's own code is
scanned, not proved, so it is not covered. (primary-spec)
-/
def no_camera : Prop :=
  ∀ {α : Type} (o : Op α), o.cap ≠ .camera

/--PRIMARY SPEC
No operation in the Lean programs' fixed list uses a microphone: true by construction, as for the
network. Build-time scans look for microphone and other audio-input interfaces and libraries in
the built viewer, worker and macOS app, and for a microphone permission request in the macOS app;
the macOS app's own code is scanned, not proved, so it is not covered. (primary-spec)
-/
def no_microphone : Prop :=
  ∀ {α : Type} (o : Op α), o.cap ≠ .microphone

end SafePdfSpec
