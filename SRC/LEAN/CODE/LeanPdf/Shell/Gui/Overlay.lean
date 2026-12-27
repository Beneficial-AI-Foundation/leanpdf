import LeanPdf.Shell.Gui.Model

/-!
# Selection, find, links: what they do (tasks 30.10b, 30.12)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; the hooks of `Gui/Model.lean`. Pure. Only row
30.12 edits this file, and with it `Overlay/State.lean` and `Exec/Links.lean`. So far the area only says
what is not built.

`layer` draws over the pages. An empty list costs nothing; a list whose shape stays the same while the
document scrolls keeps the fast path only if it holds clipped, transformed images (`Gui/Canvas.lean`).
-/

namespace LeanPdf.Shell.Gui.Overlay

open LeanPdf.Shell.App

/-- A message of the area. -/
def update (m : Msg) (s : State) : Step Part :=
  let o := s.overlay
  match m with
  | .selectAll => .notBuilt o "selecting text" "30.12"
  | .copy _ => .notBuilt o "copying text" "30.12"
  | .find .stop => .same { o with findOpen := false, query := #[], hit := none, findNote := "" }
  | .find _ => .notBuilt o "finding text" "30.12"
  | .hover position => .same { o with pointer := position }
  | .openLink address => .notBuilt o s!"asking whether to open {address}" "30.12"
  | .linkAnswer yes => match o.asked with
    | none => .same o
    | some address =>
      { part := { o with asked := none }, cmds := if yes then [.app (.link (.openUri address))] else [] }
  | .linkDone address (.ok ()) => .say o s!"opened in the browser: {address}"
  | .linkDone address (.error e) => .say o s!"{address} could not be opened: {e}"
  | .dismiss .find => .same { o with findOpen := false, query := #[], hit := none, findNote := "" }
  | .dismiss _ => .same o

/-- News: what belongs to the document goes with it; text and links depend on the layers. -/
def notice (n : Notice) (s : State) : Step Part :=
  let o := s.overlay
  match n with
  | .opened _ | .closed => .same { findOpen := o.findOpen, findText := o.findText, pointer := o.pointer }
  | .layers => .same { o with texts := #[], sel := none, press := none, hit := none, counts := none }
  | .escaped => .same { o with sel := none, press := none }
  | .preview | .marks | .delivered => .same o

/-- An answer: a text index or the links of a page. -/
def answer (w : Want) (_ : Answer) (s : State) : Step Part :=
  .notBuilt s.overlay (match w with | .links .. => "using links" | _ => "using text") "30.12"

/-- The keys of the find bar. -/
def key (_ : LeanGtk.KeyEvent) (_ : Option LeanGtk.UserActivation) (_ : State) : Option (Step Part) := none

/-- The pointer over the pages, when the marks do not take it. -/
def pointer (_ : Pointer) (_ : Option LeanGtk.UserActivation) (_ : State) : Option (Step Part) := none

/-- The transients that are open. -/
def opened (o : Part) : List Toolbar.Transient := if o.findOpen then [.find] else []

/-- What the area listens to: `LeanGtk.Sub.activated` for the pointer belongs here (need N10). -/
def subscriptions (_ : State) : List (LeanGtk.Sub Gui.Msg) := []

/-- What is drawn over a page: bands of the selection, hits, frames of links. -/
def layer (_ : State) (_page : Nat) (_frame : LeanGtk.IRect) : List LeanGtk.DisplayList := []

/-- The question about a link, over the whole window. -/
def dialog (_ : State) : Option (LeanGtk.View Gui.Msg) := none

end LeanPdf.Shell.Gui.Overlay
