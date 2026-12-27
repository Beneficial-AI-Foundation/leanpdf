import LeanPdf.Shell.Gui.Canvas.Pictures
import LeanPdf.Shell.Gui.Canvas.Bars
import LeanGtk.View.Builder

/-!
# The canvas: how it looks (task 30.11)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. One node of lean-gtk draws everything: the
pages in view, what other areas draw over them, and the scrollbars.

**The speed rests on the kind of the items.** Everything here is an image without smoothing, stretched to
a rectangle of whole pixels: lean-gtk's `Graphics/Tree/Fast/Spans.lean` copies such images row by row. A
plain colour is an image of one pixel. An image drawn with smoothing or turned is computed pixel by
pixel. A scrollbar in the window turns off lean-gtk's other fast path, which moves the last picture
(`Graphics/Fast/PageShift.lean`); `SRC/DOC/viewer-baseline.md` has the numbers.
-/

namespace LeanPdf.Shell.Gui.Canvas

open LeanGtk
open LeanPdf.Shell.App

/-- The colour around the pages, as in the Tk viewer's light theme. -/
def background : Rgba := .ofRgb 0xf0 0xf0 0xf4

/-- An image of one opaque pixel. -/
def dot (r g b : UInt8) : Image := ⟨1, 1, ⟨#[r, g, b, 255]⟩, rfl⟩

/-- The paper of a page that has no image yet. -/
def sheet : Image := dot 255 255 255

/-- The trough of a scrollbar. -/
def trough : Image := dot 0xe4 0xe4 0xe9

/-- The thumb of a scrollbar. -/
def thumb : Image := dot 0xa6 0xa6 0xb0

/-- The thumb while it is held. -/
def thumbHeld : Image := dot 0x7c 0x7c 0x88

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

/-- What another area draws over page `p`, whose picture lies in the given frame (`Gui/View.lean`). -/
abbrev Layer := (p : Nat) → IRect → List DisplayList

/-- **The canvas's picture** in its frame. -/
def draw (c : Part) (layers : Layer) (frame : IRect) : DisplayList :=
  let port : IRect := ⟨frame.x0, frame.y0, frame.x0 + c.port.1, frame.y0 + c.port.2⟩
  let pages := (c.places.toList.filter (·.meets c.top (c.top + c.port.2))).flatMap fun p =>
    let x := frame.x0 + p.x - c.left
    let y := frame.y0 + p.y - c.top
    let place : IRect := ⟨x, y, x + p.w, y + p.h⟩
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
      (stretched frame trough track).toList ++
        (if rest then (stretched frame (if held then thumbHeld else thumb) slider).toList else [])
    else []
  .container (pages ++ bar .y ++ bar .x)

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
def view (c : Part) (layers : Layer := fun _ _ => []) (minimum : Size := ⟨.ofPx 1, .ofPx 1⟩) :
    LeanGtk.View Gui.Msg :=
  let pages : LeanGtk.View Gui.Msg := .emit {
    kind := .custom "PageCanvas"
    key := some (LeanGtk.Storable.encode c.clicks)
    props := {
      minimum := c.aiming.getD minimum, clipped := true,
      accessibilityLabel := some "Pages", accessibilityRole := some .image,
      draw := some fun frame _ _ => draw c layers frame }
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
