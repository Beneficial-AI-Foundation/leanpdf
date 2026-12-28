import LeanPdf.Shell.Gui.Overlay.Selection
import LeanPdf.Shell.Gui.Overlay.Search
import LeanPdf.Shell.Gui.Overlay.Follow
import LeanPdf.Shell.Gui.Overlay.Draw

/-!
# Selection, find, links: what they do (tasks 30.10b, 30.12a)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; the hooks of `Gui/Model.lean`. Pure. Only row
30.12 edits this file, `Exec/Links.lean` and the modules of `Gui/Overlay/`:

| Module | What |
|---|---|
| `Overlay/State.lean` | the part, the messages, what is selected on each page |
| `Overlay/Text.lean` | texts and links from the worker; which are needed |
| `Overlay/Selection.lean` | drags, words, lines, all; copying |
| `Overlay/Search.lean` | the search, one step at a time |
| `Overlay/Follow.lean` | a click on a link; the question about an address |
| `Overlay/Draw.lean` | bands and hits |

**A press is one on the pages exactly if the canvas holds it** (`Canvas.Held.pages`): lean-gtk gives the press
to the view it hits before it reports it to the program, so a press on a scrollbar, a bar or a dialog
starts nothing here and leaves the selection as it is.

Every change ends in `settle`, which asks for the texts and links that are missing. Those of the pages in view
are asked for when the pages rest (`Overlay.lacks`), for the shape of the pointer (`Gui/Shape.lean`). Requests that
nobody waits for any more are dropped (`Overlay.spare`), as those for pictures are.
-/

namespace LeanPdf.Shell.Gui.Overlay

open LeanPdf.Shell.App

/-- One step after another: `next` goes on from the part that `r` leaves. -/
def andThen (r : Step Part) (next : Part → Step Part) : Step Part :=
  let t := next r.part
  { part := t.part, cmds := r.cmds ++ t.cmds, send := r.send ++ t.send }

/-- What waited for a text or for links goes on: a drag, Select All, a click, the search. -/
def resume (s : State) (o : Part) : Step Part :=
  let r := match o.all with
    | some p => if (o.text p).isSome then selectPage s o p else .same o
    | none => if o.press.isSome || !o.bands.isEmpty || o.sel.isSome then resolve s o else .same o
  andThen (andThen r (clicked s)) (advance s looks)

/-- A message of the area. -/
def update (m : Msg) (s : State) : Step Part :=
  let o := s.overlay
  settle s <| match m with
  | .selectAll => selectAll s o
  | .unselect => .same o.unselected
  | .copy act => copy s o act
  | .find f => find s o f
  | .search => advance s looks o
  | .look => look s o
  | .rested => rested s o
  | .leave => leave s o
  | .searchOver serial => overdue o serial
  | .follow => if o.moved || o.press.isSome then follow s { o with following := false } else .same { o with following := false }
  | .hover position => .same { o with pointer := position }
  | .openLink address => ask o address
  | .linkAnswer yes => answered o yes
  | .linkCopy => match o.asked with
    | none => .same o
    | some u => .same { o with asked := none, answered := some (some u) }
  | .linkScroll lines => .same (scrolled o lines)
  | .linkTick => { part := o, cmds := if o.handing == 0 then [] else [.app (.link .collect), linkWatch] }
  | .linkDone address (.ok ()) => .say { o with handing := o.handing - 1 } s!"opened in the browser: {statusUri address}"
  | .linkDone address (.error e) => .say { o with handing := o.handing - 1 } s!"cannot open the address: {e} ({statusUri address})"
  | .dismiss .find => .same { o.unsought with findOpen := false }
  | .dismiss _ => .same o

/-- News: what belongs to the document goes with it; the texts depend on the layers. A search goes on after
them from what is still there. -/
def notice (n : Notice) (s : State) : Step Part :=
  let o := s.overlay
  match n with
  | .opened _ | .closed =>
    .same { findOpen := o.findOpen && !s.pages.isEmpty, findText := o.findText, searches := o.searches
            following := o.following, handing := o.handing, looking := o.looking, askedTurns := o.askedTurns
            texts := Array.replicate s.pages.size none
            glyphs := Array.replicate s.pages.size (.pure #[])
            links := Array.replicate s.pages.size none }
  | .layers => settle s <| resume s { o with
      texts := Array.replicate s.pages.size none, glyphs := Array.replicate s.pages.size (.pure #[]), counts := #[], hit := none, sel := none, bands := []
      press := none, all := none, search := o.search.map ({ · with cur := none }) }
  | .escaped =>
    let o := o.unselected
    -- F3 marks hits without the bar; Escape is then the way to be rid of them. With the bar it closes that.
    .same (if o.findOpen then o else o.unsought)
  | .delivered => settle s <| resume s o
  -- The requests under way are void; the texts are those of the document, not of the preview.
  | .preview => settle s <| .same o
  -- Bands and hits are kept in units of the page.
  | .marks | .scaled => .same o

/-- **An answer: the text or the links of a page.** One of another generation is of another document or of
other layers, and changes nothing. What waits for it goes on with `Notice.delivered`, which follows. -/
def answer (w : Want) (a : Answer) (s : State) : Step Part :=
  let o := s.overlay
  match w with
  | .text gen p =>
    if gen != s.gen then .same o
    else match indexOf a with
      | some t => .same { o with
          texts := o.texts.setIfInBounds p (some t)
          glyphs := o.glyphs.setIfInBounds p <| match t with
            | .ok ix => .mk fun _ => ix.cells.map fun c => (quadOf c.box, c.box)
            | .error _ => .pure #[] }
      | none => .same o
  | .links gen p =>
    if gen != s.gen then .same o
    else match linksOf s.pages.size a with
      | some l => .same { o with links := o.links.setIfInBounds p (some l) }
      | none => .same o
  | _ => .same o

/-- The event that brought the user's answer to the question is over: it brings the activation to copy. -/
def finished (o : Part) (address : Option String) (act : Option LeanGtk.UserActivation) : Step Part :=
  match address, act with
  | some u, some act => copyAddress o u act
  | _, _ => .same { o with answered := none }

/-- The keys of the question, and F3 and Shift+F3 for the next and the previous hit. What is typed into the
find bar is the chrome's part (`Chrome.first`). -/
def key (k : LeanGtk.KeyEvent) (act : Option LeanGtk.UserActivation) (s : State) : Option (Step Part) :=
  let o := s.overlay
  match o.asked, o.answered with
  | some u, _ => some (questionKey o u k act)
  | none, some address => some (finished o address act)
  | none, none => match k.logical with
    | .function 3 =>
      if s.pages.isEmpty then none else some (settle s (seekNext s o (!k.modifiers.shift)))
    | _ => none

/-- The button is released: a selection ends, or it was a click. -/
def released (s : State) (o : Part) (p : Pointer) : Option (Step Part) :=
  if p.action == .up 1 && o.press.any (·.held) then some (settle s (andThen (release s o p) (clicked s))) else none

/-- The pointer, when the marks do not take it. -/
def pointer (p : Pointer) (act : Option LeanGtk.UserActivation) (s : State) : Option (Step Part) :=
  let o := s.overlay
  match o.answered, p.action with
  | some address, .up _ => some (finished o address act)
  -- A click beside the buttons of the question takes the focus from them.
  | none, .up _ => if o.asked.isSome then some { part := o, cmds := o.linkFocus } else released s o p
  | _, .down 1 => if s.canvas.held == some .pages then some (settle s (press s o p)) else none
  | _, .move => if o.press.isSome then some (settle s (move s o p)) else none
  | _, _ => none

/-- The transients that are open. -/
def opened (o : Part) : List Toolbar.Transient := if o.findOpen then [.find] else []

/-- What the area listens to. Presses already come as `Msg.pointer`. -/
def subscriptions (_ : State) : List (LeanGtk.Sub Gui.Msg) := []

/-- What is drawn over a page: hits and the bands of the selection. -/
def layer (s : State) (page : Nat) (frame : LeanGtk.IRect) : List LeanGtk.DisplayList := paint s page frame

/-- The question about a link, over the whole window. -/
def dialog (s : State) : Option (LeanGtk.View Gui.Msg) := s.overlay.asked.map (question s)

end LeanPdf.Shell.Gui.Overlay
