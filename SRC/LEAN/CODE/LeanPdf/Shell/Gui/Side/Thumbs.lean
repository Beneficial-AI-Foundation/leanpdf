import LeanPdf.Shell.Gui.Side.Layout
import LeanPdf.Shell.Gui.Command

/-!
# The thumbnails: where they lie and which are drawn (task 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure; the rules are those of
`App/Sidebar/Model.lean` (task 9.r9). A thumbnail is asked for only when the panel shows it or would show
it soon (`Sidebar.thumbsWanted`), at most `jobs` at a time and after the pages, and at most
`Sidebar.thumbBudget` are kept.
-/

namespace LeanPdf.Shell.Gui.Side

open LeanPdf LeanPdf.Shell.App

/-- Thumbnails asked for at the same time, as in the Tk viewer (`Viewer.thumbJobs`). -/
def jobs : Nat := 2

/-- Thumbnails that are asked for beyond those in view, on each side. -/
def reach : Nat := 3

/-- The size of a page as it is shown, page units. -/
def pageSize (s : State) (g : PageGeom) : Rat × Rat :=
  View.boxSize (Core.Raster.Geom.rotAdd g.rotate s.canvas.rot) g.box

/-- What a thumbnail is asked for with. -/
def thumbKey (s : State) (page : Nat) : View.Key :=
  let w := ((s.pages[page]?).map fun g => (pageSize s g).1).getD 0
  let zoom := if w ≤ 0 then 1 else Sidebar.thumbW * s.opts.scale.factor / w
  { gen := s.gen, page, zoom, rot := s.canvas.rot }

/-- Lays the thumbnails out, if the document or the rotation is another one. -/
def Part.layThumbs (p : Part) (s : State) : Part :=
  if p.laidOut == some (s.gen, s.canvas.rot) then p
  else
    let (slots, height) := Sidebar.thumbLayout <| s.pages.toList.map fun g =>
      let (w, h) := pageSize s g
      Sidebar.thumbSize w h
    { p with slots, height, laidOut := some (s.gen, s.canvas.rot), thumbs := [], thumbFailed := [] }

/-- Scrolls so that the thumbnail of `page` is in view. -/
def Part.seeThumb (p : Part) (s : State) (page : Nat) : Part :=
  match p.slots[page]? with
  | some t => p.see s t.y t.bottom
  | none => p

/-- **The end of every change of the side bar**: asks for the thumbnails that the panel needs, and drops
the requests that it does not need any more and the images that are too many. -/
def settle (s : State) (r : Step Part) : Step Part :=
  let p := r.part
  let shows := visible { s with side := p } && p.panel == .thumbnails
  let p := if shows then p.layThumbs s else p
  let open' := s.asked.filterMap fun (a : Want × Nat) => match a.1 with
    | .thumbnail k => some k
    | _ => none
  let wanted := if !shows then [] else
    let top := (p.top s).toNat
    Sidebar.thumbsWanted p.slots top (top + (listBox s).h.toNat) reach
  let stale := open'.filter fun k => k != thumbKey s k.page || !wanted.contains k.page
  let running := open'.filter (!stale.contains ·)
  let missing := wanted.filter fun q =>
    !p.thumbs.any (·.1 == q) && !p.thumbFailed.contains q && !running.any (·.page == q)
  let gone := if shows then
      Sidebar.thumbEvict (p.thumbs.map (·.1)) wanted Sidebar.thumbBudget s.canvas.page
    else []
  { r with
    part := if gone.isEmpty then p else { p with thumbs := p.thumbs.filter (!gone.contains ·.1) }
    send := r.send ++ stale.map (fun k => .work (.drop (.thumbnail k))) ++
      (missing.take (jobs - running.length)).map fun q => .work (.ask (.thumbnail (thumbKey s q)) 2) }

end LeanPdf.Shell.Gui.Side
