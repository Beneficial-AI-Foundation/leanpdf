import MODELS.XrefTerm
import MODELS.Doc
import MODELS.Unambiguous
import MODELS.Systems
import MODELS.UserAnswers
import SPECS_FOR_HUMANS.«Privacy & Security».ChooserGrants
import SPECS_FOR_HUMANS.«Privacy & Security».FileRequests
import SPECS_FOR_HUMANS.«Privacy & Security».FilesPanel
import SPECS_FOR_HUMANS.«Privacy & Security».LocalDisplay
import SPECS_FOR_HUMANS.«Privacy & Security».MaliciousOrDamagedFiles
import SPECS_FOR_HUMANS.«Privacy & Security».NoNetworkCameraOrMicrophone
import SPECS_FOR_HUMANS.«Privacy & Security».OneEntryPerObject
import SPECS_FOR_HUMANS.«Privacy & Security».OpeningLinks
import SPECS_FOR_HUMANS.«Privacy & Security».PrivilegedActions
import SPECS_FOR_HUMANS.«Privacy & Security».RenderingWorker
import SPECS_FOR_HUMANS.«Privacy & Security».RepairSwitchedOff
import SPECS_FOR_HUMANS.«Privacy & Security».ShownLinkAddresses
import SPECS_FOR_HUMANS.«Privacy & Security».ViewerEffects
import SPECS_FOR_HUMANS.«Privacy & Security».WhichFilesTheAppTouches
import SPECS_FOR_HUMANS.«Privacy & Security».WindowToolkitCommands
import MODELS.Lex
import MODELS.Object
import MODELS.RoundTrip
import MODELS.ObjectStream
import MODELS.Content
import MODELS.RepairAgree
import SPECS_FOR_HUMANS.Correctness.ReadingThePdfFormat
import MODELS.FlateWork
import MODELS.Write
import SPECS_FOR_HUMANS.Stability.SizeAndWorkLimits
import SPECS_FOR_HUMANS.Correctness.PageImageAndPositions
import SPECS_FOR_HUMANS.Correctness.SavingNotes
import SPECS_FOR_HUMANS.Correctness.TextAndSearch
import SPECS_FOR_HUMANS.Correctness.UndoAndRedo
import SECONDARY_SPECS.MemoryBookkeeping

/-!
# LeanPdfSpec — what is promised about leanpdf

Umbrella module of the specification library `LeanPdfSpec` (`SRC/LEAN/SPECS`; Plan.md §10, the
VeriApps Guide's Appendix C.1). It imports only the code (`LeanPdf.*`), never the proofs
(`LeanPdfProof.*`). The statements arrive with task 19.3: primary specs under
`SPECS_FOR_HUMANS/<Category>/`, secondary specs under `SECONDARY_SPECS/`, and the reference
models they need under `MODELS/`. This module holds no declarations of its own: it imports
the statement modules (one line each, added by the task that writes them).
-/
