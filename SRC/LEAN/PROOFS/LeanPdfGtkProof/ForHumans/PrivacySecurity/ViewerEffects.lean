import LeanPdfGtkProof.Effects
import LeanGtk.Proofs.Privacy.Footprint
import LeanGtk.Proofs.Privacy.MultiFootprint

/-!
# Proofs of the primary specs about the lean-gtk viewer: ViewerEffects

Task 30.19: `LeanPdfSpec.viewer_effects_monitored` of `SPECS_FOR_HUMANS.«Privacy & Security».ViewerEffects`, from
`LeanPdfGtkProof.Effects` and lean-gtk's `window_runtime_footprint` and `host_footprint`.
-/

namespace LeanPdf.Proofs

open LeanPdf.Shell.Effect LeanPdf.Shell.Gui

private theorem of_turn {p : LeanGtk.Program State Msg Fx Reply} {lim : LeanGtk.Limits}
    {mode : LeanGtk.Runtime.Mode Msg} {m next : LeanGtk.Windows.Machine State Msg Fx Reply lim}
    {out : LeanGtk.Windows.Output Msg Fx} {writes pastes}
    (h : LeanGtk.Spec.TurnFootprint mode p m next out writes pastes) :
    LeanPdfSpec.EffectsOfProgram p mode m out := by
  obtain ⟨-, ⟨o, -, -, he, -⟩, -⟩ := h
  exact fun x hx => (he x hx).imp id And.right

/-- `LeanPdfSpec.viewer_effects_monitored` holds. -/
theorem viewer_effects_monitored : LeanPdfSpec.viewer_effects_monitored := by
  refine ⟨⟨fun system fonts args setup mc c hr =>
      ⟨LeanPdf.Shell.Gui.Proof.main_trace fonts args setup (LeanPdf.Shell.Gui.Proof.system_plain system) hr,
        fun pre post o he => reach_issue_checked hr he⟩, fun system => ?_⟩,
    fun opts first lim mode => ?_, fun system _ opts first lim mode s input commands => ?_⟩
  · cases system <;> simp [LeanPdfSpec.System.setup, macSetup, winSetup]
  · obtain ⟨h1, h2⟩ := LeanGtk.Proofs.window_runtime_footprint _ _ _ _ lim mode (program opts first)
    refine ⟨fun cfg serialize next out h => ?_, fun m => ⟨of_turn (h2 m).1, fun i n o h =>
      let ⟨_, _, _, ht⟩ := (h2 m).2 i n o h; of_turn ht⟩⟩
    obtain ⟨t, w, hm, hw, ht⟩ := h1 cfg serialize next out h
    refine ⟨t, hm, fun x hx => ?_, of_turn ht⟩
    rw [hw] at hx
    obtain ⟨y, hy, rfl⟩ := List.mem_map.1 hx
    exact hy
  · exact congrArg (fun o => o.effects)
      ((LeanGtk.Proofs.host_footprint _ _ _ _ lim mode (system.program opts first)).2 s input commands).1

end LeanPdf.Proofs
