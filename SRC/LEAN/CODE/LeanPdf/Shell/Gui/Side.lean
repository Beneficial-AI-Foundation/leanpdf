import LeanPdf.Shell.Gui.Model

/-!
# The side bar: what it does and how it looks (tasks 30.10b, 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; the hooks of `Gui/Model.lean`. Pure. Only row
30.13 edits this file, and with it `Side/State.lean`. So far the area only says what is not built.

A change of `Part.layers` sends `Notice.layers`. `inset` must say what the panel takes: the canvas gets
the rest and fits its pages to it (`Gui/View.lean`).
-/

namespace LeanPdf.Shell.Gui.Side

/-- What a message asks for, in words. -/
def Msg.what : Msg → String
  | .toggle | .panel _ | .width _ | .restore _ | .turned => "the side bar"
  | .outline _ | .outlineRow _ => "the outline"
  | .layer _ | .layerRow _ => "the layers"
  | .thumbScroll _ | .thumbPress _ | .thumbKey _ | .thumbBlur => "the thumbnails"
  | .attachmentSave _ | .attachmentSize _ | .attachment _ => "the attachments"

/-- A message of the area. -/
def update (m : Msg) (s : State) : Step Part :=
  match m with
  | .turned => .same s.side
  | m => .notBuilt s.side m.what "30.13"

/-- News: what belongs to the document goes with it. -/
def notice (n : Notice) (s : State) : Step Part :=
  match n with
  | .opened _ | .closed => .same { shown := s.side.shown, panel := s.side.panel, width := s.side.width }
  | .layers | .preview => .same { s.side with thumbs := [] }
  | .marks | .escaped | .delivered => .same s.side

/-- An answer: a thumbnail, the outline, the size of an attachment. -/
def answer (_ : Want) (_ : Answer) (s : State) : Step Part :=
  .notBuilt s.side "filling the side bar" "30.13"

/-- The keys of the panel that has the focus. -/
def key (_ : LeanGtk.KeyEvent) (_ : Option LeanGtk.UserActivation) (_ : State) : Option (Step Part) := none

/-- What the area listens to. -/
def subscriptions (_ : State) : List (LeanGtk.Sub Gui.Msg) := []

/-- The width that the area takes from the window on the left, device pixels. -/
def inset (_ : State) : Nat := 0

/-- The panel. -/
def panel (_ : State) : Option (LeanGtk.View Gui.Msg) := none

end LeanPdf.Shell.Gui.Side
