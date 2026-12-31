import LeanPdf.Shell.Gui.Overlay.Text
import LeanPdf.Shell.Gui.Canvas.Bars

/-!
# The overlay: selecting and copying (task 30.12a)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. Which glyphs belong to a selection is decided by
`App/Select.lean` alone, as in the Tk viewer: `nearest`, `wordAt`, `lineAt`, `rangeText`.

A drag knows two points of the document, not of the window, so it stays right while the pages scroll under
it. If the text of its pages is not there yet, the selection appears with the text, also after the
release. The selection follows the pointer with every movement, so that each costs one frame. Only while the pointer is at
an edge a timer runs, which moves the pages every `followNs`.
-/

namespace LeanPdf.Shell.Gui.Overlay

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- The pause between two steps of the pages while the pointer is held at an edge, 16 ms. -/
def followNs : Nat := 16000000

/-- How far a press may move and still be a click, logical pixels. -/
def slop : Nat := 3

/-- The page and the point of it at a place of the canvas (logical pixels), or the nearest one. -/
def pointAt (s : State) (p : LeanGtk.Point) : Option PagePoint :=
  let c := s.canvas
  let (x, y) := Canvas.device s.opts p
  (c.anchor s.pages (min x.toNat (c.port.1 - 1)) (min y.toNat (c.port.2 - 1))).map fun a => ⟨a.page, a.pt⟩

/-! ### From points to glyphs -/

/-- The whole that cell `i` belongs to. -/
def Grain.around (g : Grain) (cells : Array Select.Cell) (i : Nat) : Nat × Nat :=
  match g with
  | .glyph => (i, i)
  | .word => Select.wordAt cells i
  | .line => Select.lineAt cells i

/-- The first and the last cell of what is selected at a point; on a page without text, its beginning. -/
def spots (o : Part) (g : Grain) (p : PagePoint) : Spot × Spot :=
  let cells := o.cells p.page
  match Select.nearest cells p.pt with
  | none => (⟨p.page, 0⟩, ⟨p.page, 0⟩)
  | some i => let (a, b) := g.around cells i; (⟨p.page, a⟩, ⟨p.page, b⟩)

/-- The order of the document. -/
def Spot.before (a b : Spot) : Bool := a.page < b.page || a.page == b.page && a.cell ≤ b.cell

/-- **What a drag selects**: from the first to the last of the wholes at its two ends. -/
def Drag.selection (d : Drag) (o : Part) : Selection :=
  let (a, b) := spots o d.grain d.start
  let (a', b') := spots o d.grain d.stop
  ⟨if a.before a' then a else a', if b.before b' then b' else b⟩

/-- What the user is told about a selection. -/
def about (s : State) (o : Part) : String :=
  let copies := s.opts.platform.keyText "(Ctrl+C copies)"
  match o.sel with
  | none => ""
  | some sel =>
    let place := if sel.first.page == sel.last.page then s!"page {sel.first.page + 1}"
      else s!"pages {sel.first.page + 1} to {sel.last.page + 1}"
    if o.complete then s!"{place}: selected {o.selected.length} characters {copies}"
    else s!"{place}: the text is being read"

/-- Why nothing can be selected on page `p`. -/
def noText (o : Part) (p : Nat) : String :=
  match o.text p with
  | some (.error why) => s!"page {p + 1}: no text: {why}"
  | _ => s!"page {p + 1}: no text"

/-- **The selection of the drag**, if the texts at its ends are there. After the release this ends the drag. -/
def resolve (s : State) (o : Part) : Step Part :=
  match o.press with
  | none => .same o.drawn
  | some d =>
    if !d.selects || (o.text d.start.page).isNone || (o.text d.stop.page).isNone then .same o
    else
      let o := { o with press := if d.held then some d else none }
      let t := { o with sel := some (d.selection o) }
      if t.ranges.isEmpty then
        let o := { o with sel := none }.drawn
        if d.held then .same o else .say o (noText o d.start.page)
      else if d.held then .same t.drawn
      else { Step.say t.drawn (about s t) with send := [.chrome (.status (about s t)), .edit .selected] }

/-! ### The pointer -/

/-- How far the pages move in one step along an axis of `length` pixels when the pointer is at `at'`: not at
all unless it is within `margin` of the edge, faster the further it is. The margin is needed in a window
that fills the screen, where the pointer cannot leave it. -/
def pull (margin length : Nat) (at' : Int) : Int :=
  let step (past : Int) : Int := min (max 1 (length / 8 : Nat)) (2 + past)
  if at' < margin then -step (margin - at')
  else if (length : Int) - margin ≤ at' then step (at' - (length - margin))
  else 0

/-- The selection follows the pointer: the pages move if it is at the edge, and a timer looks again. If the
canvas does not hold the button any more, the release was lost. While that timer runs (`following`), a movement of the
pointer changes the selection only: the pages move with the timer, however often the pointer does. -/
def follow (s : State) (o : Part) : Step Part :=
  match o.press with
  | none => .same { o with following := false }
  | some d =>
    let held := d.held && s.canvas.held == some .pages
    let d := { d with stop := (pointAt s d.pointer).getD d.stop, held }
    let (x, y) := Canvas.device s.opts d.pointer
    let margin := (s.opts.scale.edge (.ofPx 8)).toNat
    let (dx, dy) := if d.selects && held then (pull margin s.canvas.port.1 x, pull margin s.canvas.port.2 y) else (0, 0)
    let moves := (dx != 0 || dy != 0) && !o.following
    let r := resolve s { o with press := some d, following := moves || o.following }
    { part := r.part
      cmds := r.cmds ++ (if moves then [.after followNs (.overlay .follow)] else [])
      send := r.send ++ (if moves then [.canvas (.scroll dx dy)] else []) }

/-- Nothing is selected, and no press waits for anything. -/
def Part.unselected (o : Part) : Part := { o with sel := none, bands := [], press := none, click := none, all := none }

/-- A press on the pages: the selection goes, and a drag begins. The second and third press of a multiple
click select at once. -/
def press (s : State) (o : Part) (p : Pointer) : Step Part :=
  let o := o.unselected
  match pointAt s p.onCanvas with
  | none => .same o
  | some start =>
    let grain : Grain := if p.clicks == 2 then .word else if p.clicks == 3 then .line else .glyph
    let d : Drag := { grain, start, stop := start, origin := p.position, pointer := p.onCanvas
                      selects := grain != .glyph }
    let r := resolve s { o with press := some d }
    { r with send := .edit .deselect :: r.send }

/-- The pointer moved while the button is held. -/
def move (s : State) (o : Part) (p : Pointer) : Step Part :=
  match o.press with
  | none => .same o
  | some d =>
    let d := { d with pointer := p.onCanvas, selects := d.selects || !near slop p.position d.origin }
    follow s { o with press := some d }

/-- The button is released: a press that has not moved was a click, which may be on a link. -/
def release (s : State) (o : Part) (p : Pointer) : Step Part :=
  match o.press with
  | none => .same o
  | some d =>
    if d.selects || !near slop p.position d.origin then
      let d := { d with pointer := p.onCanvas, stop := (pointAt s p.onCanvas).getD d.stop, selects := true, held := false }
      resolve s { o with press := some d }
    else .same { o with press := none, click := some d.start }

/-! ### Commands -/

/-- Selects all text of page `p`, now or when it is there. -/
def selectPage (s : State) (o : Part) (p : Nat) : Step Part :=
  let o := { o with sel := none, press := none, click := none, all := none }
  if (o.text p).isNone then .say { o with all := some p }.drawn s!"page {p + 1}: the text is being read"
  else match (o.cells p).size with
    | 0 => .say o.drawn (noText o p)
    | n + 1 =>
      let o := { o with sel := some ⟨⟨p, 0⟩, ⟨p, n⟩⟩ }.drawn
      .say o (about s o)

/-- Selects all text of the current page, as the Tk viewer. -/
def selectAll (s : State) (o : Part) : Step Part :=
  if s.pages.isEmpty then .same o else selectPage s o s.canvas.page

/-- Most bytes of a text for the clipboard (lean-gtk's `Limits.clipboard`, which refuses in silence). -/
def clipboardBytes : Nat := 1 <<< 24

/-- Copies the selection. -/
def copy (s : State) (o : Part) (act : Option LeanGtk.UserActivation) : Step Part :=
  if o.sel.isNone then
    .say o (s.opts.platform.keyText "nothing selected (drag over text, double-click a word, or Ctrl+A)")
  else if !o.complete then .say o "the page text is being read"
  else match act with
    | none => .say o "copying needs a key or a button"
    | some act =>
      let text := o.selected
      if clipboardBytes < text.utf8ByteSize then .say o "the selected text is too large for the clipboard"
      else { Step.say o (Select.copyStatus text.length o.unseen) with cmds := [.clipboardWrite act text] }

end LeanPdf.Shell.Gui.Overlay
