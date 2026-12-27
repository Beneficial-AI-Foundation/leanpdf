import LeanPdf.Shell.Gui.Base
import LeanPdf.Shell.App.Links

/-!
# The canvas: its part of the state and its messages (tasks 30.10b, 30.11)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure data; `Gui/Canvas.lean` has the hooks.
Only row 30.11 edits this file. All lengths are device pixels.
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

/-- A change of the zoom. `at?` is the point that keeps its place, logical pixels of the window. -/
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
  /-- Scroll by device pixels (keys, scrollbars). -/
  | scroll (dx dy : Int)
  /-- The next step of a scroll may be drawn (`Part.pacing`). -/
  | step
  /-- Change the zoom. -/
  | zoom (z : Zoom)
  /-- Turn the view by a quarter. -/
  | rotate (clockwise : Bool)
  /-- Page by page, or a continuous column. -/
  | scrollMode (m : View.ScrollMode)
  /-- One page in a row, or two. -/
  | spread (m : View.SpreadMode)
  /-- The canvas has this size now. Sent by the dispatcher (`Gui/Update.lean`). -/
  | resized (size : Nat × Nat)
  /-- A mouse button was released (`Part.clicks`). Sent by the dispatcher. -/
  | released

/-- **The canvas's part of the state.** -/
structure Part where
  /-- Size of the canvas. -/
  view : Nat × Nat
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
  /-- The zoom of every page, pixels per point. -/
  zooms : Array Rat := #[]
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
  /-- A scroll was drawn less than `stepNs` ago: until `Msg.step` comes, further scrolling is only
  added up in `owed`. -/
  pacing : Bool := false
  /-- Scrolling that is not drawn yet. -/
  owed : Int × Int := (0, 0)
  /-- Wheel movement below a pixel and pushes past a page's edge (page by page). -/
  wheel : View.Wheels := {}
  /-- The page images at the current zoom. -/
  images : Array (Option LeanGtk.Image) := #[]
  /-- Pages that could not be rendered at this zoom; they are not asked for again. -/
  failed : List Nat := []
  /-- Pages whose image is not complete, because the renderer spent its allowance. -/
  unfinished : List Nat := []
  /-- The tiles of pages too large for one image. -/
  tiles : List (View.Key × View.Tile × Option LeanGtk.Image) := []
  /-- Where Back and Forward go. -/
  history : Links.History := {}
  /-- Releases of a mouse button so far: the key of the canvas's node. lean-gtk gives the keyboard focus
  to a node that takes the wheel when it is clicked, and draws a ring over it; with the ring its fast
  path for scrolling (`PageShift`) is off and every frame is painted whole. A program can neither refuse
  the focus nor give it up, but a node with another key is another node, which does not have it. Keys
  come by subscription and need no focus. -/
  clicks : Nat := 0

end LeanPdf.Shell.Gui.Canvas
