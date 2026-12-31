/-
Umbrella module of the proofs library `LeanPdfProof` (`SRC/LEAN/PROOFS`; Plan.md §10, the
VeriApps Guide's Appendix C.1). Shared registry: every module under
`SRC/LEAN/PROOFS/LeanPdfProof/` is imported here (the orchestrator adds the lines). The modules
`LeanPdfProof.Spec.*` are the former `LeanPdf/Spec/` files, moved whole by task 19.2a; their
namespaces (`LeanPdf.Spec…`) are unchanged, so every declaration keeps its name.
`LeanPdfGtkProof.*`, the proofs about the lean-gtk viewer, are modules of this library too (task
30.27); their umbrella `LeanPdfGtkProof` is imported last.
-/
import LeanPdfProof.Spec.Lex
import LeanPdfProof.Spec.Object
import LeanPdfProof.Spec.LexEquiv
import LeanPdfProof.Spec.RoundTrip
import LeanPdfProof.Spec.ObjEquiv
import LeanPdfProof.Spec.RoundTripCore
import LeanPdfProof.Spec.XrefTerm
import LeanPdfProof.Spec.FlateWork
import LeanPdfProof.Spec.Unambiguous
import LeanPdfProof.Spec.PrefixStable
import LeanPdfProof.Spec.Doc
import LeanPdfProof.Spec.Content
import LeanPdfProof.Spec.DctOutput
import LeanPdfProof.Spec.DctProg
import LeanPdfProof.Spec.DctScan
import LeanPdfProof.Spec.DctTables
import LeanPdfProof.Spec.Jbig2Work
import LeanPdfProof.Spec.JpxWork
import LeanPdfProof.Spec.Write
import LeanPdfProof.Spec.WritePrefix
import LeanPdfProof.Spec.RepairAgree
import LeanPdfProof.Spec.RepairAgreeFree
import LeanPdfProof.Spec.RepairAgreeBytes
import LeanPdfProof.Spec.RasterError
import LeanPdfProof.Spec.RasterError2
import LeanPdfProof.Spec.RepairAgreeExt
import LeanPdfProof.Spec.RepairAgreeComp
import LeanPdfProof.Spec.RepairAgreeEncComp
import LeanPdfProof.Spec.Budget
import LeanPdfProof.Spec.FixedFast
import LeanPdfProof.Spec.ContentTokenize
import LeanPdfProof.Spec.WriteCap
import LeanPdfProof.Spec.RegionWork
import LeanPdfProof.Spec.ImageWork
import LeanPdfProof.ForHumans.PrivacySecurity.LocalDisplay
import LeanPdfProof.ForHumans.PrivacySecurity.MaliciousOrDamagedFiles
import LeanPdfProof.ForHumans.PrivacySecurity.NoNetworkCameraOrMicrophone
import LeanPdfProof.ForHumans.PrivacySecurity.OneEntryPerObject
import LeanPdfProof.ForHumans.PrivacySecurity.OpeningLinks
import LeanPdfProof.ForHumans.PrivacySecurity.RenderingWorker
import LeanPdfProof.ForHumans.PrivacySecurity.RepairSwitchedOff
import LeanPdfProof.ForHumans.PrivacySecurity.ShownLinkAddresses
import LeanPdfProof.ForHumans.PrivacySecurity.WhichFilesTheAppTouches
import LeanPdfProof.ForHumans.PrivacySecurity.WindowToolkitCommands
import LeanPdfProof.ForHumans.Correctness.ReadingThePdfFormat
import LeanPdfProof.ForHumans.Stability.SizeAndWorkLimits
import LeanPdfProof.ForHumans.Correctness.PageImageAndPositions
import LeanPdfProof.ForHumans.Correctness.SavingNotes
import LeanPdfProof.ForHumans.Correctness.TextAndSearch
import LeanPdfProof.ForHumans.Correctness.UndoAndRedo
import LeanPdfProof.ForHumans.Secondary.MemoryBookkeeping
import LeanPdfGtkProof
