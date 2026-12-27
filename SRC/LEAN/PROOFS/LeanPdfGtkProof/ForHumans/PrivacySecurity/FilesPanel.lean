import LeanPdfGtkProof.Turns.Panel
import LeanPdfGtkProof.Turns.Window

/-!
# Proofs of the primary specs about the lean-gtk viewer: FilesPanel

Task 30.19: `LeanPdfSpec.panel_scene_eq_log` of `GTK_SPECS_FOR_HUMANS.«Privacy & Security».FilesPanel`, from
`LeanPdfGtkProof.Turns`.
-/

namespace LeanPdf.Proofs

open LeanPdf.Shell.Effect LeanPdf.Shell.Gui LeanPdf.Shell.Gui.Proof

private theorem join_ofList (l : List (List Char)) : String.join (l.map String.ofList) = String.ofList l.flatten := by
  apply String.toList_injective
  rw [String.toList_join, String.toList_ofList]
  induction l with
  | nil => rfl
  | cons a l ih => simp_all [List.flatMap_cons]

private theorem empty_files (opts why) : (State.empty opts why).chrome.files = none := rfl

/-- Which panels of the system the program asks for does not matter here. -/
@[reducible] private def anyPanel : Panels := ⟨fun _ => True⟩
attribute [local instance] anyPanel

private theorem any (s) : Asking s := fun _ _ _ => trivial

/-- `LeanPdfSpec.panel_scene_eq_log` holds. -/
theorem panel_scene_eq_log : LeanPdfSpec.panel_scene_eq_log := by
  refine ⟨⟨rfl, fun s log => update_opens log s, fun opts first => ?_⟩, fun s m log h => ?_, fun opts first s log hb hl => ?_,
    fun width log => ?_⟩
  · unfold begin
    cases first with
    | file first => exact drawStills_files _
    | failed why => exact drawStills_files _
    | none =>
      dsimp only
      split
      · exact drawStills_files _
      generalize Files.noFileText _ = why
      have g := g_handle (.files .openDocument) (any (State.empty opts why)) rfl
      exact (update_files _ (any _) g.1.send g.2).elim id fun e => e.trans (empty_files opts why)
  · rcases update_log m (any s) h with h | h | h
    · exact .inl h
    · exact .inr (.inr h)
    · exact .inr (.inl h)
  · dsimp only
    intro line hline ne
    obtain ⟨v, hv, g, k⟩ := shows_dialog s log hb hl (shows_files s log hline ne)
    have h := shows_window s hb hv g k #[]
    rintro (_ | _ | _)
    · exact h
    · exact has_plain (noZero_drawn line) h
    · exact h
  · refine ⟨(LeanPdf.Shell.App.Menu.panelRows log).map fun row => (Chrome.cutRow width row.toList).map String.ofList, ?_, ?_⟩
    · unfold Chrome.fileLines
      rw [List.flatMap_def]
    · rw [List.map_map]
      refine (List.map_congr_left fun row _ => ?_).trans (List.map_id _)
      change String.join ((Chrome.cutRow width row.toList).map String.ofList) = row
      rw [join_ofList, Chrome.cutRow_join, String.ofList_toList]

end LeanPdf.Proofs
