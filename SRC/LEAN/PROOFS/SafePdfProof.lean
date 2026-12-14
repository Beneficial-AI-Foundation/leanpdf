/-
Umbrella module of the proofs library `SafePdfProof` (`SRC/LEAN/PROOFS`; Plan.md §10, the
VeriApps Guide's Appendix C.1). Shared registry: every module under
`SRC/LEAN/PROOFS/SafePdfProof/` is imported here (the orchestrator adds the lines). The modules
`SafePdfProof.Spec.*` are the former `SafePdf/Spec/` files, moved whole by task 19.2a; their
namespaces (`SafePdf.Spec…`) are unchanged, so every declaration keeps its name.
-/
import SafePdfProof.Spec.Lex
import SafePdfProof.Spec.Object
import SafePdfProof.Spec.LexEquiv
import SafePdfProof.Spec.RoundTrip
import SafePdfProof.Spec.ObjEquiv
import SafePdfProof.Spec.RoundTripCore
import SafePdfProof.Spec.XrefTerm
import SafePdfProof.Spec.FlateWork
import SafePdfProof.Spec.Unambiguous
import SafePdfProof.Spec.PrefixStable
import SafePdfProof.Spec.Doc
import SafePdfProof.Spec.Content
import SafePdfProof.Spec.Write
import SafePdfProof.Spec.WritePrefix
import SafePdfProof.Spec.RepairAgree
import SafePdfProof.Spec.RepairAgreeFree
import SafePdfProof.Spec.RepairAgreeBytes
import SafePdfProof.Spec.RasterError
import SafePdfProof.Spec.RasterError2
import SafePdfProof.Spec.RepairAgreeExt
import SafePdfProof.Spec.RepairAgreeComp
import SafePdfProof.Spec.RepairAgreeEncComp
import SafePdfProof.Spec.Budget
import SafePdfProof.ForHumans.PrivacySecurity.MaliciousOrDamagedFiles
import SafePdfProof.ForHumans.PrivacySecurity.NoNetworkCameraOrMicrophone
import SafePdfProof.ForHumans.PrivacySecurity.OneEntryPerObject
import SafePdfProof.ForHumans.PrivacySecurity.RenderingWorker
import SafePdfProof.ForHumans.PrivacySecurity.RepairSwitchedOff
import SafePdfProof.ForHumans.PrivacySecurity.ShownLinkAddresses
import SafePdfProof.ForHumans.PrivacySecurity.WhichFilesTheAppTouches
import SafePdfProof.ForHumans.PrivacySecurity.WindowToolkitCommands
import SafePdfProof.ForHumans.Correctness.ReadingThePdfFormat
import SafePdfProof.ForHumans.Stability.SizeAndWorkLimits
import SafePdfProof.ForHumans.Correctness.PageImageAndPositions
import SafePdfProof.ForHumans.Correctness.SavingNotes
import SafePdfProof.ForHumans.Correctness.TextAndSearch
import SafePdfProof.ForHumans.Correctness.UndoAndRedo
import SafePdfProof.ForHumans.Secondary.MemoryBookkeeping
