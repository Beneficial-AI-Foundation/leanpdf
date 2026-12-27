import LeanPdf.Shell.Gui.Canvas.Pictures
import LeanPdf.Shell.Gui.Canvas.Bars
import LeanPdf.Shell.Gui.Chrome.Colours
import LeanGtk.View.Builder

/-!
# The canvas: how it looks (task 30.11)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. One node of lean-gtk draws everything: the
pages in view, what other areas draw over them, and the scrollbars.

**The speed rests on the kind of the items.** Everything here but the colour around the pages (`around`) is an image without smoothing, stretched to
a rectangle of whole pixels: lean-gtk's `Graphics/Tree/Fast/Spans.lean` copies such images row by row. A
plain colour is an image of one pixel. An image drawn with smoothing or turned is computed pixel by
pixel. A scrollbar in the window turns off lean-gtk's other fast path, which moves the last picture
(`Graphics/Fast/PageShift.lean`); `SRC/DOC/viewer-baseline.md` has the numbers.
-/

namespace LeanPdf.Shell.Gui.Canvas

open LeanGtk
open LeanPdf.Shell.App

/-- The colour that the window is filled with before anything is drawn: the one around the pages in the light set. lean-gtk
takes it once, at the start (`Backend.Config.background`), so the canvas draws the one of the dark set itself (`around`). -/
def background : Rgba := Colours.light.canvas

/-- An image of one opaque pixel. -/
def dot (r g b : UInt8) : Image := ⟨1, 1, ⟨#[r, g, b, 255]⟩, rfl⟩

/-- The paper of a page that has no image yet. -/
def sheet : Image := dot 255 255 255

/-- An image of one pixel of an opaque colour. -/
def dotOf (c : Rgba) : Image := dot c.r c.g c.b

/-- What two rectangles share; `none`: nothing. -/
def common (a b : IRect) : Option IRect :=
  let r : IRect := ⟨max a.x0 b.x0, max a.y0 b.y0, min a.x1 b.x1, min a.y1 b.y1⟩
  if r.x0 < r.x1 && r.y0 < r.y1 then some r else none

/-- The image stretched over `place`, where that lies in `port`. -/
def stretched (port : IRect) (i : Image) (place : IRect) : Option DisplayList :=
  if i.w == 0 || i.h == 0 then none
  else (common place port).map fun visible =>
    .clip (.rect visible) (.transform
      ⟨((place.x1 - place.x0 : Int) : Rat) / i.w, 0, 0, ((place.y1 - place.y0 : Int) : Rat) / i.h,
        place.x0, place.y0⟩ (.image i .nearest))

/-- Where a tile lies on a page whose picture starts at `(x, y)`, when the page is `ratio` times as large
as when the tile was drawn. Neighbours meet without a gap. -/
def tileRect (x y : Int) (ratio : Rat) (t : View.Tile) : IRect :=
  let edge (n : Nat) : Int := (ratio * n).floor
  ⟨x + edge t.x, y + edge t.y, x + edge (t.x + t.w), y + edge (t.y + t.h)⟩

/-- The picture of a page: its image or paper; over it the tiles of the zoom before until everything is
sharp; over these its tiles. Under a tile nothing is painted: where a page is in tiles, what is coarse
or old is drawn only in the places of those that are missing. These places cover all that is in view
(`View.tilesFor_covers`). -/
def picture (c : Part) (port : IRect) (p : View.Place) (place : IRect) : List DisplayList :=
  let z := c.zooms[p.page]?.getD 1
  let whole := (c.images[p.page]?.join.map (·.image)).getD sheet
  let old := c.before.filter fun (k, _) => k.page == p.page && 0 < k.zoom
  let coarse (port : IRect) : List DisplayList :=
    (stretched port whole place).toList ++ old.filterMap fun (k, t, i) =>
      stretched port i (tileRect place.x0 place.y0 (z / k.zoom) t)
  if c.tiled p.page then
    let shown := c.tiles.filterMap fun (k, t, i) => if k.page == p.page then i.map (t, ·) else none
    let missing := (View.viewVisible (c.tiledPages.filter (·.page == p.page))).filter
      fun (_, t) => !shown.any (·.1 == t)
    missing.flatMap (fun (_, t) => ((common (tileRect place.x0 place.y0 1 t) port).map coarse).getD []) ++
      shown.filterMap fun (t, i) => stretched port i (tileRect place.x0 place.y0 1 t)
  else if c.pictured p.page then (stretched port whole place).toList
  else coarse port

/-- What is left of a rectangle without another: at most four pieces, above, below, left and right of it. -/
def without (r hole : IRect) : List IRect :=
  match common r hole with
  | none => [r]
  | some h =>
    [⟨r.x0, r.y0, r.x1, h.y0⟩, ⟨r.x0, h.y1, r.x1, r.y1⟩, ⟨r.x0, h.y0, h.x0, h.y1⟩, ⟨h.x1, h.y0, r.x1, h.y1⟩].filter
      fun p => p.x0 < p.x1 && p.y0 < p.y1

#guard without ⟨0, 0, 10, 10⟩ ⟨2, 3, 5, 20⟩ == [⟨0, 0, 10, 3⟩, ⟨0, 3, 2, 10⟩, ⟨5, 3, 10, 10⟩]
#guard without ⟨0, 0, 10, 10⟩ ⟨10, 0, 12, 10⟩ == [⟨0, 0, 10, 10⟩] && without ⟨0, 0, 4, 4⟩ ⟨-1, -1, 5, 5⟩ == []

/-- The rectangles around the pages in a frame: first what lies left and right of all of them, then the rest between and
beside them. With many small pages the rest is not cut, because each piece costs time too. -/
def margins (frame : IRect) (pages : List IRect) : List IRect × List IRect :=
  match pages with
  | [] => ([frame], [])
  | p :: ps =>
    let x0 := ps.foldl (fun x q => min x q.x0) p.x0
    let x1 := ps.foldl (fun x q => max x q.x1) p.x1
    let middle : IRect := ⟨x0, frame.y0, x1, frame.y1⟩
    ([⟨frame.x0, frame.y0, x0, frame.y1⟩, ⟨x1, frame.y0, frame.x1, frame.y1⟩],
      if 8 < pages.length then [middle] else pages.foldl (fun rs q => rs.flatMap (without · q)) [middle])

#guard margins ⟨0, 0, 10, 10⟩ [⟨2, 0, 8, 4⟩, ⟨3, 5, 7, 10⟩] ==
  ([⟨0, 0, 2, 10⟩, ⟨8, 0, 10, 10⟩], [⟨2, 4, 8, 5⟩, ⟨2, 5, 3, 10⟩, ⟨7, 5, 8, 10⟩])

/-- **The colour around the pages, where the window is not filled with it.** Three things keep it cheap. The places of the
pages are left out, because they are painted anyway. The pieces are solid shapes, which lean-gtk fills in bulk
(`FastSolid.fillRect`), and not images, which it computes pixel by pixel. And lean-gtk compares two pictures item by item
in their order (`LeanGtk/Graphics/Damage.lean`): the sides stay the same while the pages scroll, so they are not painted
again, and everything is one item, so that the pages keep their places in the list. -/
def around (colours : Colours) (frame : IRect) (pages : List IRect) : List DisplayList :=
  if colours.canvas == background then []
  else
    let paint (r : IRect) : DisplayList :=
      .fill (.ofRect ⟨.ofPx r.x0, .ofPx r.y0, .ofPx r.x1, .ofPx r.y1⟩) .nonzero (.solid colours.canvas)
    let (sides, rest) := margins frame pages
    [.container [.container (sides.map paint), .container (rest.map paint)]]

/-- What another area draws over page `p`, whose picture lies in the given frame (`Gui/View.lean`). -/
abbrev Layer := (p : Nat) → IRect → List DisplayList

/-- **The canvas's picture** in its frame. -/
def draw (c : Part) (layers : Layer) (frame : IRect) (colours : Colours := .light) : DisplayList :=
  let port : IRect := ⟨frame.x0, frame.y0, frame.x0 + c.port.1, frame.y0 + c.port.2⟩
  let placeOf (p : View.Place) : IRect :=
    let x := frame.x0 + p.x - c.left
    let y := frame.y0 + p.y - c.top
    ⟨x, y, x + p.w, y + p.h⟩
  let shown := c.places.toList.filter (·.meets c.top (c.top + c.port.2))
  let pages := shown.flatMap fun p =>
    let place := placeOf p
    picture c port p place ++ match layers p.page place with
      | [] => []
      | over => [.clip (.rect port) (.container over)]
  let bar (a : Axis) : List DisplayList :=
    if c.hasBar a then
      let (track, slider) := c.barRects a frame
      let held := match c.held with
        | some (.thumb b _) => a == b
        | _ => false
      let rest := (c.bar a).axis.maxOffset != 0
      (stretched frame (dotOf colours.trough) track).toList ++
        (if rest then (stretched frame (dotOf (if held then colours.thumbHeld else colours.thumb)) slider).toList else [])
    else []
  .container (around colours frame ((shown.map placeOf).filterMap (common port)) ++ pages ++ bar .y ++ bar .x)

/-! ### The wheel that zooms

lean-gtk gives a view the wheel's movement without the pointer's position and without modifier keys (need
N1), and a program gets no wheel events otherwise. So while the key is held that makes the wheel zoom, the
canvas is covered with a grid of invisible cells, each of which knows where it is: the zoom keeps the
point in the middle of the cell under the pointer, at most half a cell away from it. -/

/-- The side of a cell, logical pixels, in a canvas of this length; about 64 cells in a row at most. -/
def cellSide (length : Nat) : Nat := max 32 (length / 64)

/-- The cells of one axis: where they start and end. -/
def cellSpans (length : Nat) : List (Nat × Nat) :=
  let side := cellSide length
  (List.range ((length + side - 1) / side)).map fun i => (i * side, min length ((i + 1) * side))

/-- The message of the wheel over a cell. -/
def aimed (x y : Nat × Nat) (d : Point) : Option Gui.Msg :=
  let at' : Point := ⟨.ofRat ((x.1 + x.2 : Nat) / 2), .ofRat ((y.1 + y.2 : Nat) / 2)⟩
  if d.y < 0 then some (.canvas (.zoom (.larger (some at'))))
  else if 0 < d.y then some (.canvas (.zoom (.smaller (some at'))))
  else none

/-- The grid over a canvas of this size (whole logical pixels). -/
def cells (w h : Nat) : LeanGtk.View Gui.Msg :=
  let row (y : Nat × Nat) : LeanGtk.View Gui.Msg := HStack (spacing := 0) do
    for x in cellSpans w do
      .emit { kind := .custom "PageCanvasCell"
              props := { minimum := ⟨.ofPx (x.2 - x.1 : Nat), .ofPx (y.2 - y.1 : Nat)⟩
                         draw := some fun _ _ _ => .container [] }
              handlers := { onAdjust := some fun
                | .wheel d => aimed x y d
                -- A press with the key held is one on the pages.
                | .point p _ => some (.canvas (.point (p + ⟨.ofPx x.1, .ofPx y.1⟩)))
                | _ => none } }
  VStack (spacing := 0) do
    for y in cellSpans h do row y

/-- The canvas. As the only view of the window it fills it; beside other views it must be given its
size as `minimum`, because a custom view takes no more than that from a stack. -/
def view (c : Part) (layers : Layer := fun _ _ => []) (minimum : Size := ⟨.ofPx 1, .ofPx 1⟩)
    (colours : Colours := .light) : LeanGtk.View Gui.Msg :=
  let pages : LeanGtk.View Gui.Msg := .emit {
    kind := .custom "PageCanvas"
    key := some (LeanGtk.Storable.encode c.clicks)
    props := {
      minimum := c.aiming.getD minimum, clipped := true,
      accessibilityLabel := some "Pages", accessibilityRole := some .image,
      draw := some fun frame _ _ => draw c layers frame colours }
    handlers := { onAdjust := some fun
      | .wheel d => some (.canvas (.wheel d))
      | .point p _ => some (.canvas (.point p))
      | _ => none } }
  match c.aiming with
  | none => pages
  | some size => ZStack do
      pages
      cells (size.w.units / 64).toNat (size.h.units / 64).toNat

end LeanPdf.Shell.Gui.Canvas
