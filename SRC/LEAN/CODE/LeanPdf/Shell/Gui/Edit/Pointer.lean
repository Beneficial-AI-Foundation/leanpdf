import LeanPdf.Shell.Gui.Edit.Tools
import LeanPdf.Shell.Gui.Edit.Sheet

/-!
# Marks: the pointer on the pages (task 30.12b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The marks are asked before the overlay. They take
a press that belongs to them: with the Draw tool every one, else one on the icon of a note, on an added text or
on a drawing, which can be dragged. A press on a highlight goes to the overlay, because a drag there selects
text; if it was a click, the marks take the release (`clicked`).
-/

namespace LeanPdf.Shell.Gui.Edit

open LeanPdf LeanPdf.Core LeanPdf.Shell.App
open Raster.Geom (Pt)

/-- The sheet of page `p` anew: its marks are the same, but one of them is dragged or not dragged any more. -/
def renew (s : State) (e : Part) (p : Nat) : Part :=
  match e.sheets.find? (·.page == p) with
  | none => e
  | some old =>
    let t := { sheetOf s e e.marks.markFacts p old.marks with icons := old.icons, bands := old.bands, tints := old.tints }
    { e with sheets := e.sheets.map fun u => if u.page == p then t else u }

/-- What follows the pointer when mark `m` is dragged. -/
def lookOf (s : State) (e : Part) (m : Marks.Mark) : Thunk (Option Sprite) :=
  let g := groundOf s m.page
  let icon := if m.isNote then (iconsOn s e m.page).get? m.id else none
  let fonts := s.opts.fonts
  let k := hairline s
  .mk fun _ =>
    if m.isNote then icon.map fun b =>
      let r := g.rect b
      let side := max 1 ((b.urx - b.llx) * g.zoom + 1 / 2).floor.toNat
      { rect := ⟨r.x0 - 1, r.y0 - 1, r.x0 + side + 1, r.y0 + side + 1⟩, image := some (noteIcon g.turn k side m.color) }
    else bodyOf g fonts k m

/-- The mark at a point: an icon, text or drawing before a highlight, the last one made first. Hidden highlights
are not hit. -/
def markAt (s : State) (e : Part) (at' : PagePoint) : Option Marks.Mark :=
  ((e.marks.hitAt (pageBox s at'.page) at'.page at'.pt).bind e.marks.find?).filter fun m => e.ui.showAll || !m.isHighlight

/-- The point is on the icon of note `m`, not on the text that it is about. -/
def onIcon (s : State) (e : Part) (m : Marks.Mark) (p : Pt) : Bool :=
  m.isNote && ((iconsOn s e m.page).get? m.id).any (Marks.Box.contains · p)

/-- The distance on the screen that makes a press a drag, device pixels: a note must not move when it is
opened. -/
def dragSlop (m : Marks.Mark) : Rat := if m.isNote then 4 else 2

/-- How far `a` is from `b` on the screen: device pixels along x and y together. -/
def apart (z : Rat) (a b : Pt) : Rat := z * ((if a.x ≤ b.x then b.x - a.x else a.x - b.x) + (if a.y ≤ b.y then b.y - a.y else a.y - b.y))

/-- **A press on the pages.** `none`: it is one for the text. -/
def press (s : State) (e : Part) (p : Pointer) : Option (Step Part) :=
  match Overlay.pointAt s p.onCanvas with
  | none => none
  | some at' =>
    let ui := { e.ui with picker := false }
    -- With a box open the press only ends the typing.
    if e.box.isSome then some (commitBox s { e with ui, drag := some .done })
    else if e.ui.editor == .draw then
      some { part := { e with ui, selected := none, drag := some (.stroke at'.page #[at'.pt]) }, send := unselect }
    else
      match markAt s e at' with
      | none => none
      | some m =>
        let icon := onIcon s e m at'.pt
        if !icon && !m.isEditor then none
        else
          let e := { e with ui, selected := some m.id }
          let r : Step Part :=
            if m.isFreeText && 2 ≤ p.clicks then
              match m.kind with
              | .freeText text pos size rgb =>
                let e := { e with drag := some .done, box := some { id := some m.id, corner := ⟨m.page, pos⟩, size, rgb, text } }
                { part := renew s e m.page, cmds := [.focus boxFieldId] }
              | _ => .same e
            else if icon && 2 ≤ p.clicks then
              andThen (openNote s { e with drag := some .done } m.id) (noteStep s · .doubleClick)
            else .same { e with drag := some (.move m.id at'.pt at'.pt false (lookOf s e m)) }
          some { r with send := unselect ++ r.send }

/-- The pointer moved while something is dragged on the pages. -/
def move (s : State) (e : Part) (p : Pointer) : Step Part :=
  match e.drag with
  | some (.stroke page points) =>
    match pointOn s page p.onCanvas, points.back? with
    | some pt, some last =>
      if apart (zoomOf s page) last pt < 1 then .same e
      else .same { e with drag := some (.stroke page (points.push pt)) }
    | _, _ => .same e
  | some (.move id start last far look) =>
    match e.marks.find? id with
    | none => .same e
    | some m => match pointOn s m.page p.onCanvas with
      | none => .same e
      | some pt =>
        if far then .same { e with drag := some (.move id start pt true look) }
        else if apart (zoomOf s m.page) start pt < dragSlop m then .same { e with drag := some (.move id start last false look) }
        else
          let e := renew s { e with drag := some (.move id start pt true look) } m.page
          if m.isNote then .say e "moving the note (release to drop it)" else .same e
  | _ => .same e

/-- **The end of a stroke**: it joins the drawing under way if page and pen are the same, else begins one. -/
def endStroke (s : State) (e : Part) (page : Nat) (points : Array Pt) : Step Part :=
  let u := e.ui
  let e := { e with drag := none }
  let (marks, id) := match e.ink.filter fun id => e.marks.inkJoins id page u.inkThick u.inkOpacity u.inkColor with
    | some id => (e.marks.addStroke id points.toList, id)
    | none => e.marks.add page .yellow (.ink [points.toList] u.inkThick u.inkOpacity u.inkColor)
  match refused s e marks with
  | some why => .say e s!"drawing not added: {why}"
  | none =>
    let n := match (marks.find? id).map (·.kind) with | some (.ink strokes ..) => strokes.length | _ => 1
    telling (put { e with ink := some id } marks)
      s!"page {page + 1}: drawing with {n} stroke{if n == 1 then "" else "s"} (Escape ends it; Delete removes it)"

/-- The end of a drag of mark `id`; if it has not moved the press was a click, which opens a note. -/
def endMove (s : State) (e : Part) (id : Nat) (start last : Pt) (far : Bool) (clicks : Nat) : Step Part :=
  let e := { e with drag := none }
  match e.marks.find? id with
  | none => .same e
  | some m =>
    if !far then
      if m.isNote && clicks ≤ 1 then openNote s e id
      else .say e (selectedText m)
    else
      let (dx, dy) := (last.x - start.x, last.y - start.y)
      let marks := if m.isNote then e.marks.moveNote (pageBox s m.page) id dx dy else e.marks.translate id dx dy
      match refused s e marks with
      | some why => .say (renew s e m.page) s!"mark not moved: {why}"
      | none =>
        -- Even if it ends where it began, the sheet must show it again.
        let r := put (renew s e m.page) marks
        telling r (match marks.find? id with
          | some after => if m.isNote then noteMovedText marks m after else s!"{markName m} moved"
          | none => "")

/-- Opens a text box for a new text. -/
def newBox (s : State) (e : Part) (at' : PagePoint) : Step Part :=
  let (marks, _) := e.marks.add at'.page .yellow (.freeText "" at'.pt e.ui.ftSize e.ui.ftColor)
  match refused s e marks with
  | some why => .say e s!"text not added: {why}"
  | none =>
    { part := { e with selected := none
                       box := some { id := none, corner := at', size := e.ui.ftSize, rgb := e.ui.ftColor, text := "" } }
      cmds := [.focus boxFieldId]
      send := unselect ++ [.chrome (.status s!"page {at'.page + 1}: type the text (a click elsewhere or Escape finishes it)")] }

/-- **A click on the text**: the overlay has the press and has not selected anything with it. On a highlight or the
text of a note it is the marks'; with Add text it places a box. `none`: it is the overlay's, perhaps on a
link. -/
def clicked (s : State) (e : Part) (p : Pointer) : Option (Step Part) := do
  let d ← s.overlay.press
  guard (d.held && !d.selects && near Overlay.slop p.position d.origin)
  match markAt s e d.start with
  | some m =>
    let e := { e with selected := some m.id }
    let r := if m.isNote then openNote s e m.id else .say e (selectedText m)
    return { r with send := unselect ++ r.send }
  | none => if e.ui.editor == .text then return newBox s e d.start else none

/-- The secondary button: selects the mark for the menu that opens. -/
def pick (s : State) (e : Part) (p : Pointer) : Step Part :=
  match (pageAt s p.position).bind (markAt s e) with
  | some m => .say { e with selected := some m.id } (selectedText m)
  | none => .same { e with selected := none }

/-- **The pointer.** `none`: the overlay's. -/
def pointer' (p : Pointer) (s : State) : Option (Step Part) :=
  let e := s.edit
  match p.action, e.drag with
  | .down 1, _ => if s.canvas.held == some .pages then press s e p else none
  | .down 3, _ => if s.pages.isEmpty then none else some (pick s e p)
  | .move, some (.stroke ..) | .move, some (.move ..) => some (move s e p)
  | .move, some _ => some (.same e)
  | .up 1, some (.stroke page points) => some (endStroke s (move s e p).part page
      (match (move s e p).part.drag with | some (.stroke _ q) => q | _ => points))
  | .up 1, some (.move id ..) =>
    let e := (move s e p).part
    match e.drag with
    | some (.move _ start last far _) => some (endMove s e id start last far p.clicks)
    | _ => some (.same { e with drag := none })
  | .up 1, some _ => some (.same { e with drag := none })
  | .up 1, none => clicked s e p
  | _, _ => none

end LeanPdf.Shell.Gui.Edit
