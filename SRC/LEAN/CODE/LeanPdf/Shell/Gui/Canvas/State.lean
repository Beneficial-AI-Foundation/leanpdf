import LeanPdf.Shell.Gui.Base
import LeanPdf.Shell.App.Links

/-!
# The canvas: its part of the state and its messages (tasks 30.10b, 30.11)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure data; `Gui/Canvas.lean` has the hooks.
Only row 30.11 edits this file. All lengths are device pixels unless they are said to be logical.
-/

namespace LeanPdf.Shell.Gui.Canvas

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- Where to go in the document. -/
inductive Go where
  /-- The next page or spread. -/
  | next
  /-- The top of the previous page or spread. -/
  | prev
  /-- The bottom of the previous page or spread (Backspace, the wheel at the top of a page). -/
  | prevEnd
  /-- The first page. -/
  | first
  /-- The last page. -/
  | last
  /-- Back in the history of jumps. -/
  | back
  /-- Forward in the history of jumps. -/
  | forward
  /-- The top of a page (0-based). -/
  | page (index : Nat)
  /-- The target of a link or of an outline entry. -/
  | jump (target : Links.Jump)
  deriving DecidableEq, Repr

/-- A change of the zoom. `at?` is the point that keeps its place, logical pixels of the canvas; without
it, the middle. -/
inductive Zoom where
  /-- One step larger. -/
  | larger (at? : Option LeanGtk.Point := none)
  /-- One step smaller. -/
  | smaller (at? : Option LeanGtk.Point := none)
  /-- A choice of the zoom menu. -/
  | choose (c : Toolbar.ZoomChoice)

/-- The messages of the canvas. -/
inductive Msg where
  /-- Go somewhere. -/
  | go (g : Go)
  /-- The wheel moved by these logical pixels. -/
  | wheel (delta : LeanGtk.Point)
  /-- Scroll by device pixels. -/
  | scroll (dx dy : Int)
  /-- Bring a box of a page into view, page space. It is no jump: the history does not change. -/
  | reveal (page : Nat) (box : Raster.Geom.Box)
  /-- The primary button was pressed on the canvas here, or the pointer moved here while it is held:
  logical pixels of the canvas. The first one after a `released` is the press. -/
  | point (p : LeanGtk.Point)
  /-- Which keys are held: the one that makes the wheel zoom, and Shift. -/
  | holding (zoom shift : Bool)
  /-- The pointer is over the block of cells that begins here, logical pixels, and the wheel was turned there: 1 larger, -1
  smaller, 0 not at all (`Canvas.blocks`). -/
  | aim (block : Nat × Nat) (turn : Int)
  /-- The middle of the cell under the pointer: the turns that waited for it are carried out (`Part.turns`). -/
  | aimed (p : LeanGtk.Point)
  /-- The pointer has left a block or a cell: nothing changes. -/
  | passed
  /-- `View.wheelGapMs` have gone by (`Part.resting`). -/
  | rested
  /-- The window lost the keyboard focus: the release of a key or button may never come. -/
  | blurred
  /-- The last step of a scroll has been drawn: the pause before the next one begins. -/
  | drawn
  /-- The next step of a scroll may be drawn (`Part.pacing`). -/
  | step
  /-- Change the zoom. -/
  | zoom (z : Zoom)
  /-- Two fingers on a trackpad moved apart or together; the place is that of the canvas. -/
  | pinch (e : LeanGtk.MagnifyEvent)
  /-- Turn the view by a quarter. -/
  | rotate (clockwise : Bool)
  /-- Page by page, or a continuous column. -/
  | scrollMode (m : View.ScrollMode)
  /-- One page in a row, or two. -/
  | spread (m : View.SpreadMode)
  /-- The canvas has this size now. Sent by the dispatcher (`Gui/Update.lean`). -/
  | resized (size : Nat × Nat)
  /-- The window has another scale, and the canvas this size, device pixels. Sent by the dispatcher. -/
  | rescaled (size : Nat × Nat)
  /-- A mouse button was released (`Part.clicks`). Sent by the dispatcher. -/
  | released
  /-- The pictures that the view needs are asked for: the pages do not wait for the outline any more
  (`Side.Opening.asks`). Sent by the side bar. -/
  | settle
  /-- The scrollbars that the document hid are shown again, or hidden. Sent by the chrome. -/
  | bars (shown : Bool)

/-- The image of a whole page and the zoom it was drawn at. At another zoom it is shown scaled until the
right one comes. -/
structure Picture where
  /-- The pixels. -/
  image : LeanGtk.Image
  /-- Pixels per point; 0 if the page has changed since (another layer, a preview, a save). -/
  zoom : Rat

/-- An axis of the canvas. -/
inductive Axis where
  /-- From left to right. -/
  | x
  /-- From top to bottom. -/
  | y
  deriving DecidableEq, Repr

/-- What the primary button holds since it was pressed on the canvas. -/
inductive Held where
  /-- The thumb of a scrollbar, this far from its start. -/
  | thumb (axis : Axis) (grip : LeanGtk.Len)
  /-- The pages: moving is told to the marks and the overlay (`Gui.Msg.dragged`). -/
  | pages
  /-- The trough of a scrollbar: moving does nothing. -/
  | other
  deriving DecidableEq, Repr

/-- A point of a page and the point of the canvas where it is shown. -/
structure Anchor where
  /-- The page. -/
  page : Nat
  /-- The point in page space. -/
  pt : Raster.Geom.Pt
  /-- Where it is, from the left. -/
  x : Nat
  /-- Where it is, from the top. -/
  y : Nat

/-- **What stays in view when the canvas gets another size or scale** (`Canvas.keep`). -/
structure Stay where
  /-- The current page. -/
  page : Nat
  /-- What is in the middle. -/
  middle : Option Anchor
  /-- The view begins where the document does. -/
  start : Bool
  /-- The view is at the top of a page that the viewer went to. -/
  there : Bool
  /-- The viewer chose the scroll position. -/
  own : Bool
  /-- The place at which the document asked to be opened: it is at the top of the view, whatever the size. -/
  target : Option Links.Jump := none

/-- **The canvas's part of the state.** -/
structure Part where
  /-- Size of the canvas. -/
  view : Nat × Nat
  /-- The part of it that shows pages, at the top left: the rest belongs to the scrollbars. -/
  port : Nat × Nat := view
  /-- Thickness of a scrollbar. -/
  strip : Nat := 0
  /-- There are no scrollbars: the document hides them (`/HideWindowUI`). The pages have their room. -/
  bare : Bool := false
  /-- The chosen zoom. -/
  choice : Toolbar.ZoomChoice := .auto
  /-- The user's rotation, added to each page's own. -/
  rot : Doc.Rotation := .r0
  /-- Page by page, or a continuous column. -/
  mode : View.ScrollMode := .vertical
  /-- One page in a row, or two. -/
  spread : View.SpreadMode := .none
  /-- Spreads run from right to left. -/
  rtl : Bool := false
  /-- Page by page: the page that is shown. Otherwise the page the last layout took its zoom from. -/
  shown : Nat := 0
  /-- The zoom of every page, pixels per point. -/
  zooms : Array Rat := #[]
  /-- The zoom at which the image of the whole page is asked for: `zooms`, or less for a page that is
  shown in tiles (`Part.tiled`). -/
  whole : Array Rat := #[]
  /-- Where the pages lie in the scroll region. -/
  places : Array View.Place := #[]
  /-- Size of the scroll region. -/
  region : Nat × Nat := (0, 0)
  /-- The scroll position: the region's point at the canvas's top left corner. -/
  left : Nat := 0
  /-- See `left`. -/
  top : Nat := 0
  /-- The page the viewer itself went to and the scroll position it chose for it: while the view stays
  there, that is the current page, not the one in the middle. -/
  own : Option (Nat × Nat) := none
  /-- What was in view before the last change of the size, as long as nothing has moved since; also where the
  document asked to be opened, until something moves. lean-gtk tells a
  new scale in two messages, first the logical size and then the scale; with the new size and the old scale the
  end of the document may not be where it was, so the second message starts from here. -/
  stay : Option Stay := none
  /-- A step of a scroll was drawn less than `stepNs` ago: until `Msg.step` comes, further scrolling is only
  added up in `owed`. -/
  pacing : Bool := false
  /-- Scrolling that is not drawn yet. -/
  owed : Int × Int := (0, 0)
  /-- Wheel movement below a pixel and pushes past a page's edge (page by page). -/
  wheel : View.Wheels := {}
  /-- A timer runs that forgets `wheel` after a pause (`Msg.rested`): the program has no clock. -/
  resting : Bool := false
  /-- The wheel has moved since that timer was started. -/
  wheeled : Bool := false
  /-- What the primary button holds. -/
  held : Option Held := none
  /-- The key is held that makes the wheel zoom: the logical size of the canvas, which is then covered
  with cells that know where they are (`Canvas.blocks`). -/
  aiming : Option LeanGtk.Size := none
  /-- The block of cells under the pointer: where it begins, logical pixels. Only this one has its cells. -/
  spot : Option (Nat × Nat) := none
  /-- Zoom steps that wait for the cells of that block: larger ones, or smaller ones if negative. -/
  turns : Int := 0
  /-- The key is still held: the cells stay while a button is held, because the press may be on one of them, and
  go with its release if this is `false` then. -/
  zoomKey : Bool := false
  /-- Shift is held: the wheel scrolls sideways. -/
  shift : Bool := false
  /-- The exact zoom of the pinch that is under way: the zoom itself moves in steps of 1 %, and one event can be
  less. -/
  pinching : Option Rat := none
  /-- The page images, at the present rotation. -/
  images : Array (Option Picture) := #[]
  /-- Pages that could not be rendered at this zoom; they are not asked for again. -/
  failed : List Nat := []
  /-- Pages whose image is not complete, because the renderer spent its allowance. -/
  unfinished : List Nat := []
  /-- The tiles of pages too large for one image, at the present zoom; `none`: it could not be drawn. -/
  tiles : List (View.Key × View.Tile × Option LeanGtk.Image) := []
  /-- Tiles that have come and are not shown yet: they wait for the next step (`pacing`), because every
  frame of a page in tiles is painted whole. -/
  arrived : List (View.Key × View.Tile × Option LeanGtk.Image) := []
  /-- The tiles of the zoom before, shown scaled until the page is sharp again (`Part.sharp`). -/
  before : List (View.Key × View.Tile × LeanGtk.Image) := []
  /-- Where Back and Forward go. -/
  history : Links.History := {}
  /-- Releases of a mouse button so far: the key of the canvas's node. lean-gtk gives the keyboard focus
  to a node that takes the wheel when it is clicked, and draws a ring over it; with the ring its fast
  path for scrolling (`PageShift`) is off and every frame is painted whole. A program can neither refuse
  the focus nor give it up, but a node with another key is another node, which does not have it. Keys
  come by subscription and need no focus. -/
  clicks : Nat := 0

end LeanPdf.Shell.Gui.Canvas
