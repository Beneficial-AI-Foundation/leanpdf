import LeanPdfGtkProof.ForHumans.PrivacySecurity.ViewerEffects
import LeanPdfGtkProof.ForHumans.PrivacySecurity.PrivilegedActions
import LeanPdfGtkProof.ForHumans.PrivacySecurity.ChooserGrants
import LeanPdfGtkProof.ForHumans.PrivacySecurity.FilesPanel
import LeanPdfGtkProof.ForHumans.PrivacySecurity.FileRequests

/-!
# The proofs about the lean-gtk viewer (task 30.19)

Phase 30, Decision D30 (4). Root of the library `LeanPdfGtkProof`, which exists only with the build option `gtk`. Each
primary spec of `LeanPdfGtkSpec` is proved as `LeanPdf.Proofs.<name>` under `LeanPdfGtkProof/ForHumans/`.
-/
