import LeanPdfGtkProof.ForHumans.PrivacySecurity.ViewerEffects
import LeanPdfGtkProof.ForHumans.PrivacySecurity.PrivilegedActions
import LeanPdfGtkProof.ForHumans.PrivacySecurity.ChooserGrants
import LeanPdfGtkProof.ForHumans.PrivacySecurity.FilesPanel
import LeanPdfGtkProof.ForHumans.PrivacySecurity.FileRequests

/-!
# The proofs about the lean-gtk viewer (task 30.19)

Phase 30, Decision D30 (4). Umbrella of the modules `LeanPdfGtkProof.*`, which belong to the library `LeanPdfProof`. The
primary specs about this viewer in `SPECS_FOR_HUMANS.«Privacy & Security»` (`viewer_effects_monitored`,
`privileged_after_gesture`, `chooser_grant_is_selection`, `panel_scene_eq_log`, `viewer_file_requests_allowed`) are proved
as `LeanPdf.Proofs.<name>` under `LeanPdfGtkProof/ForHumans/`. `display_ops_local` holds for every program that uses
lean-gtk; its proof is in `LeanPdfProof/ForHumans/`.
-/
