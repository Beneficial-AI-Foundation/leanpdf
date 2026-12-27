import LeanPdf.Shell.Gui.View

/-!
# Drawing the texts and icons of the window (task 30.13)

Phase 30, Decision D30 (9). Pure. After every turn the dispatcher looks through the window for pictures
that are not drawn yet (`Chrome/Still.lean`) and draws them, so that the frame of this turn already has
them. Looking through the window costs as much as building it once more, well under a millisecond.
-/

namespace LeanPdf.Shell.Gui

open Chrome (Still Stills)

/-- The pictures that a part of the window shows, added to `found`. -/
def stillsIn (n : LeanGtk.Node Msg) (found : List Still) : List Still :=
  let found := if n.kind == .custom Still.node then
      ((Still.ofTag n.props.label n.props.text).map (· :: found)).getD found
    else found
  n.children.attach.foldl (fun found c => stillsIn c.val found) found
termination_by sizeOf n
decreasing_by
  have h := Array.sizeOf_lt_of_mem c.property
  cases n
  simp at h ⊢
  omega

/-- Most pictures that are kept; then those that the window does not show go. -/
def mostStills : Nat := 1500

/-- Draws the pictures of the window that are missing. -/
def State.drawStills (s : State) : State :=
  match s.opts.fonts with
  | none => s
  | some fonts =>
    let shown := s.view.nodes.foldl (fun found n => stillsIn n found) []
    let have' := s.chrome.stills
    if shown.all have'.contains then s
    else
      let base := if have'.size < mostStills then have'
        else shown.foldl (fun (m : Stills) t => (have'[t]?).elim m (m.insert t)) {}
      let all := shown.foldl (fun (m : Stills) t =>
        if m.contains t then m else m.insert t (t.image fonts s.opts.scale.factor)) base
      { s with chrome := { s.chrome with stills := all } }

end LeanPdf.Shell.Gui
