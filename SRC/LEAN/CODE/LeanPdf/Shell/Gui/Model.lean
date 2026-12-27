import LeanPdf.Shell.App.Toolbar
import LeanGtk.App.Program

/-!
# State, messages and effects of the lean-gtk viewer (task 30.9)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §2.3 and §8. The walking skeleton: one document
in a continuous column. Pure. `Update.lean` says what a message does, `Canvas.lean` how the state
looks, `Main.lean` carries out the effects. All lengths are **device pixels** unless they are said to
be logical, so that scrolling moves the picture by whole pixels.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- What the canvas needs to know of a page. -/
structure PageGeom where
  /-- The effective CropBox. -/
  box : Raster.Geom.Box
  /-- `/Rotate`. -/
  rotate : Doc.Rotation

/-- How a late answer of the worker reaches the program (requirement G3). -/
inductive Route where
  /-- While something is asked, a timer looks for answers every `pollMs`. -/
  | timer
  /-- Each request holds a task of the toolkit, which ends with the answer (`Host.Handlers.check`). -/
  | task
  deriving DecidableEq, Repr

/-- An answer of the worker. -/
inductive Answer where
  /-- The pages of the document. -/
  | pages (pages : Array PageGeom)
  /-- A page image; `complete := false`: the renderer spent its allowance. -/
  | image (image : LeanGtk.Image) (complete : Bool)
  /-- No answer, and why. -/
  | failed (why : String)
  /-- The request was cancelled. -/
  | cancelled

/-- An effect of the program (`Main.effect`). `serial` names a request of the program. -/
inductive Fx where
  /-- Render a page at `zoom` pixels per point. -/
  | render (serial page : Nat) (zoom : Rat) (prio : Nat)
  /-- Drop a request that is no longer wanted. -/
  | cancel (serial : Nat)
  /-- Make a queued request urgent. -/
  | raise (serial : Nat)
  /-- Collect the answers that are there. -/
  | poll

/-- The replies to `Fx.poll`: the finished requests. -/
abbrev Replies := List (Nat × Answer)

/-- A message to the program. -/
inductive Msg where
  /-- The wheel moved by these logical pixels. -/
  | wheel (delta : LeanGtk.Point)
  /-- A key. -/
  | key (event : LeanGtk.KeyEvent)
  /-- An event of the window. -/
  | window (event : LeanGtk.WindowEvent)
  /-- The timer of `Route.timer`. -/
  | tick
  /-- The next step of a scroll may be drawn (`State.pacing`). -/
  | step
  /-- Request `serial` has no answer yet: only held by a task of `Route.task`, never delivered. -/
  | waiting (serial : Nat)
  /-- Answers of the worker. -/
  | answers (replies : Replies)

/-- A request without an answer. -/
structure Pending where
  /-- Its number. -/
  serial : Nat
  /-- The page it renders; `none`: the document facts. -/
  page : Option Nat
  /-- 0: the page is in view. -/
  prio : Nat

/-- What stays the same during a run. -/
structure Options where
  /-- Device pixels per logical pixel. The program cannot ask lean-gtk for it (requirement G6a), so
  it is fixed here and in the host's configuration. -/
  scale : LeanGtk.Scale := .one
  /-- The size of the window at the start, logical pixels. -/
  size : Nat × Nat := (1200, 960)
  /-- How answers arrive. -/
  route : Route := .timer
  /-- The document's name for the title. -/
  name : String := ""

/-- The state of the viewer. -/
structure State where
  /-- The options. -/
  opts : Options
  /-- Size of the canvas. -/
  view : Nat × Nat
  /-- The pages; empty until the worker has answered. -/
  pages : Array PageGeom := #[]
  /-- The chosen zoom. -/
  choice : Toolbar.ZoomChoice := .auto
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
  /-- A scroll was drawn less than `stepNs` ago: until `Msg.step` comes, further scrolling is only
  added up in `owed`. -/
  pacing : Bool := false
  /-- Scrolling that is not drawn yet. -/
  owed : Int × Int := (0, 0)
  /-- The page images at the current zoom. -/
  images : Array (Option LeanGtk.Image) := #[]
  /-- Pages that could not be rendered at this zoom; they are not asked for again. -/
  failed : List Nat := []
  /-- Requests without an answer. -/
  pending : List Pending := []
  /-- The next serial number. -/
  next : Nat := 1
  /-- A timer of `Route.timer` runs. -/
  ticking : Bool := false
  /-- The last failure, for the title. -/
  error : Option String := none

/-- The timer's interval, as in the Tk viewer (`Viewer.pollMs`). -/
def pollMs : Nat := 15

/-- **The shortest time between two steps of a scroll**, 8 ms: about half a frame at 60 Hz, so that the
wait and the frame together stay under the 16.7 ms of D30 (9). Without it every notch would draw a frame
of its own. When the server is slower than the input, lean-gtk finds both blocks of shared memory in
use and sends whole frames through the socket instead (`Backend/X11/Shm.lean`, `Share.plan`); the
server's reports that a block is free again wait behind the input that is queued, so it does not
recover before the input ends, and the picture falls seconds behind (measured in task 30.9). -/
def stepNs : Nat := 8000000

/-- The serial number of the request for the document facts, made before the window opens. -/
def factsSerial : Nat := 0

/-- Most pixels of one page image (64 MiB of RGBA). A page that would be larger is shown at a lower
zoom (`View.capZoom`); tiles for deep zoom belong to task 30.11. -/
def maxPagePixels : Nat := 1 <<< 24

/-- Device pixels per point at 100 %: 96 pixels per inch, times the scale. -/
def Options.scaling (o : Options) : Rat := 4 / 3 * o.scale.factor

/-- The viewer's commands to lean-gtk. -/
abbrev Cmd := LeanGtk.Cmd Msg Fx

end LeanPdf.Shell.Gui
