import GTK_SPECS_FOR_HUMANS.«Privacy & Security».PrivilegedActions
import LeanPdfGtkProof.Turns.Answers
import LeanGtk.Proofs.Privacy.Footprint
import LeanGtk.Proofs.Security.Activation
import LeanGtk.Proofs.Correctness.WindowRuntime

/-!
# Proofs of the primary specs about the lean-gtk viewer: PrivilegedActions

Task 30.19: `LeanPdfSpec.privileged_after_gesture` of `GTK_SPECS_FOR_HUMANS.«Privacy & Security».PrivilegedActions`,
from lean-gtk's `window_runtime_authority`, `host_authority`, `activation_gate` and `activation_trace`, and
`LeanPdfGtkProof.Turns`.
-/

namespace LeanPdf.Proofs

open LeanPdf.Shell.Effect LeanPdf.Shell.Gui LeanPdf.Shell.Gui.Proof

private theorem acts {p : LeanGtk.Program State Msg Fx Reply} {lim : LeanGtk.Limits}
    {before judging : LeanGtk.Windows.Machine State Msg Fx Reply lim}
    {result : LeanGtk.Windows.Machine State Msg Fx Reply lim × LeanGtk.Windows.Output Msg Fx}
    (h1 : LeanGtk.Spec.WindowAuthority p judging result.2.records.toList)
    (h2 : before.clipboard = none → LeanGtk.Spec.WindowAuthority p judging result.1.clipboard.toList) :
    LeanPdfSpec.ActsAfterGesture p before judging result := by
  intro x hx token action hq
  have hw := hx.elim (h1 x) fun hx => h2 hx.1 x hx.2
  obtain ⟨hc, route, hj, hacc⟩ := hw.2 token action hq
  have gate := LeanGtk.Proofs.activation_gate Msg Fx lim route.activation token action
  refine ⟨hc, route, hj, gate.1.1 hacc, fun history hh => ?_⟩
  have hex := gate.2
  rw [ite_eq_left hacc, hh] at hex
  obtain ⟨-, -, time, h1, -, h3⟩ := LeanGtk.Proofs.activation_trace Msg Fx lim history _ token _ hex
  exact ⟨time, h1, hh ▸ h3⟩

/-- **Only the setup says whether the system names the files.** -/
theorem system_names_files : LeanPdfSpec.SystemNamesFiles := by
  have draw (s : State) : s.drawStills.opts = s.opts := by
    unfold State.drawStills
    split
    · rfl
    · dsimp only
      split <;> rfl
  refine ⟨⟨rfl, rfl, rfl⟩, fun opts first => ?_, fun s m => update_opts m s⟩
  unfold begin
  cases first with
  | file | failed => dsimp only; rw [draw]; rfl
  | none =>
    dsimp only
    split
    · dsimp only; rw [draw]; rfl
    · exact update_opts _ _

/-- `LeanPdfSpec.privileged_after_gesture` holds. -/
theorem privileged_after_gesture : LeanPdfSpec.privileged_after_gesture := by
  refine ⟨fun opts first lim mode m => ?_, ⟨rfl, fun system _ opts first lim mode s input commands => ?_⟩, fun s m address h => ?_,
    system_names_files, fun s m token action h => ?_⟩
  · have h := LeanGtk.Proofs.window_runtime_authority _ _ _ _ lim mode (program opts first) m
    refine ⟨acts h.1 h.2.1, fun input result hs => ?_⟩
    obtain ⟨t, -, -, ha, h1, h2⟩ := h.2.2 input result.1 result.2 hs
    exact ⟨t, ha, acts h1 h2⟩
  · intro p r hr token action hq
    obtain ⟨hc, hacc⟩ := (LeanGtk.Proofs.host_authority _ _ _ _ lim mode p s input commands r hr).2 token _ hq
    exact ⟨hc, (LeanGtk.Proofs.activation_gate Msg Fx lim _ token action).1.1 hacc⟩
  · letI : Panels := ⟨fun _ => True⟩
    rcases update_says m (s := s) (fun _ _ _ => trivial) _ h with ok | says
    · cases ok
    · unfold Says at says
      split at says
      · obtain ⟨_, _, -, -, e⟩ := says; cases e
      · obtain ⟨_, -, -, e⟩ := says; cases e
      · obtain ⟨-, _, -, e⟩ := says; cases e
      · obtain ⟨u, rfl, hu, ho, e⟩ := says
        cases e
        exact ⟨rfl, hu, ho⟩
      · obtain ⟨k, -, -, -, ⟨-, _, _, -, -, -, e⟩ | ⟨-, _, _, -, -, -, e⟩⟩ := says <;> cases e
      · obtain ⟨-, -, ⟨-, _, _, -, -, -, e⟩ | ⟨-, _, _, -, -, -, e⟩⟩ := says <;> cases e
      · exact says.elim
  · letI : Panels := ⟨fun d => s.opts.systemFiles = true ∧ d.mode ≠ .directory⟩
    rcases update_says m (s := s)
      (fun h d k => show s.opts.systemFiles = true ∧ d.mode ≠ .directory from ⟨h, k⟩) _ h with ok | says
    · cases action <;> first | exact .inl ⟨_, rfl⟩ | exact .inr ⟨ok.1, _, rfl, ok.2⟩ | exact ok.elim
    · obtain ⟨fx, e⟩ := says_app says
      cases action <;> cases e

end LeanPdf.Proofs
