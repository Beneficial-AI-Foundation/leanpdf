import LeanPdfGtkSpec
import LeanPdfGtkProof

/-!
# The primary specs about the lean-gtk viewer are proved (task 30.19)

As `SRC/LEAN/TOOLS/axioms.lean` for the default build: each primary spec of `GTK_SPECS_FOR_HUMANS` has its proof, and the
proof depends only on the three standard axioms. It needs a build with `-Kgtk=true`; `SRC/TOOLS/check-hygiene.sh` runs it
only then. A new primary spec there gets two lines here.
-/

example : LeanPdfSpec.viewer_effects_monitored := LeanPdf.Proofs.viewer_effects_monitored
example : LeanPdfSpec.privileged_after_gesture := LeanPdf.Proofs.privileged_after_gesture
example : LeanPdfSpec.chooser_grant_is_selection := LeanPdf.Proofs.chooser_grant_is_selection
example : LeanPdfSpec.panel_scene_eq_log := LeanPdf.Proofs.panel_scene_eq_log
example : LeanPdfSpec.viewer_file_requests_allowed := LeanPdf.Proofs.viewer_file_requests_allowed

#print axioms LeanPdf.Proofs.viewer_effects_monitored
#print axioms LeanPdf.Proofs.privileged_after_gesture
#print axioms LeanPdf.Proofs.chooser_grant_is_selection
#print axioms LeanPdf.Proofs.panel_scene_eq_log
#print axioms LeanPdf.Proofs.viewer_file_requests_allowed
