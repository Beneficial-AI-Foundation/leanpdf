import LeanGtk.Tree.ToLayout
import LeanPdf.Shell.App.Toolbar.Model
import LeanPdf.Shell.Worker.Serve
import LeanGtk.App.Program

/-!
# What all parts of the lean-gtk viewer share (tasks 30.9, 30.10b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §2.3 and §8. Pure: the options of a run, the open
document, and the numbers that bound the work. All lengths are **device pixels** unless they are said to
be logical, so that scrolling moves the picture by whole pixels.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- What the canvas needs to know of a page (as `Viewer.PageGeom`, which comes with Tk). -/
structure PageGeom where
  /-- The effective CropBox. -/
  box : Raster.Geom.Box
  /-- `/Rotate`. -/
  rotate : Doc.Rotation

/-- **The open document as the window holds it** (as `Viewer.Opened`, which comes with Tk): the bytes
that were read and what the document worker said about them. This process has not parsed them. -/
structure Opened where
  /-- The bytes. -/
  bytes : ByteArray
  /-- The pages. -/
  pages : Array PageGeom
  /-- Everything the worker said about the document: labels, settings for the start, layers,
  attachments, protection, the saved marks. -/
  facts : Worker.Protocol.DocFacts
  /-- What the facts say of the pages' annotation lists. -/
  room : Save.Room
  /-- The page labels, without control characters. -/
  labels : Array String

/-- A text of the document or the system for one line of the window: control characters become spaces. -/
def oneLine (s : String) : String :=
  String.ofList (s.toList.map fun c => if c.toNat < 32 || c.toNat == 127 then ' ' else c)

/-- The document of `bytes` and the worker's facts (a rotation outside 0 to 3 counts as 0, as in the Tk
viewer; an honest worker sends none). -/
def Opened.ofFacts (bytes : ByteArray) (facts : Worker.Protocol.DocFacts) : Opened :=
  { bytes, facts, room := Worker.Serve.roomOf facts
    labels := (facts.pages.map fun p => oneLine p.label).toArray
    pages := (facts.pages.map fun p =>
      ({ box := p.crop, rotate := (Worker.rotationOfNat? p.rotation).getD .r0 } : PageGeom)).toArray }

/-- How a late answer of the worker reaches the program (requirement G3). -/
inductive Route where
  /-- While something is asked, a timer looks for answers every `pollMs`. -/
  | timer
  /-- Each request holds a task of the toolkit, which ends with the answer (`Host.Handlers.check`). -/
  | task
  deriving DecidableEq, Repr

/-- What stays the same during a run. -/
structure Options where
  /-- Device pixels per logical pixel. The program cannot ask lean-gtk for it (requirement G6a), so
  it is fixed here and in the host's configuration. -/
  scale : LeanGtk.Scale := .one
  /-- The size of the window at the start, logical pixels. -/
  size : Nat × Nat := (1200, 960)
  /-- How answers arrive. -/
  route : Route := .timer
  /-- The view a file without `/PageLayout` opens in (`LEANPDF_VIEWER_VIEW`). -/
  mode : View.ScrollMode × View.SpreadMode := (.vertical, .none)
  /-- Whose keys and button order hold. -/
  platform : Menu.Platform := .other
  /-- The window has its bars, menus and panels. Without them the canvas is its only content, for tests
  and measurements of the canvas alone. -/
  bars : Bool := true
  /-- The toolkit's fonts, to draw the texts of the bars once and for all (`Chrome/Still.lean`). Without
  them, as in tests, these texts are in the window but nothing is drawn. -/
  fonts : Option (LeanGtk.LayoutFonts .default) := none
  /-- The substitutes for fonts that a document does not embed, as the worker finds them too: with them
  the window knows which fonts are missing on a page. -/
  subst : Core.Raster.Subst.SubstFonts := {}

/-- The timer's interval, as in the Tk viewer (`Viewer.pollMs`). -/
def pollMs : Nat := 15

/-- **The shortest time between two steps of a scroll**, 8 ms: about half a frame at 60 Hz, so that the
wait and the frame together stay under the 16.7 ms of D30 (9). Without it every notch would draw a frame
of its own. When the server is slower than the input, lean-gtk finds both blocks of shared memory in
use and sends whole frames through the socket instead (`Backend/X11/Shm.lean`, `Share.plan`); the
server's reports that a block is free again wait behind the input that is queued, so it does not
recover before the input ends, and the picture falls seconds behind (measured in task 30.9). -/
def stepNs : Nat := 8000000

/-- Most pixels of one page image (64 MiB of RGBA). A page that would be larger is shown at a lower
zoom (`View.capZoom`); tiles for deep zoom belong to task 30.11. -/
def maxPagePixels : Nat := 1 <<< 24

/-- Device pixels per point at 100 %: 96 pixels per inch, times the scale. -/
def Options.scaling (o : Options) : Rat := 4 / 3 * o.scale.factor

/-- A size of the toolkit in device pixels. -/
def Options.pixels (o : Options) (size : LeanGtk.Size) : Nat × Nat :=
  ((o.scale.edge size.w).toNat, (o.scale.edge size.h).toNat)

/-- Device pixels as a length of the toolkit. -/
def Options.logical (o : Options) (n : Nat) : LeanGtk.Len := .ofRat (n / o.scale.factor)

/-- A point of a page, page space. -/
structure PagePoint where
  /-- The page. -/
  page : Nat
  /-- The point. -/
  pt : Raster.Geom.Pt

/-- What the pointer did over the pages. lean-gtk's tap has no position, button, click count or
modifiers (need N10), so the dispatcher makes this value from `LeanGtk.Sub.activated`, which reports
presses and releases anywhere in the window. Moves are not reported (need N2), and the count of clicks
is always 1: both are for task 30.12. -/
structure Pointer where
  /-- What happened, the button with it. -/
  action : LeanGtk.PointerAction
  /-- Where, logical pixels of the window. -/
  position : LeanGtk.Point
  /-- 1 for a click, 2 for a double click (a word), 3 for a triple click (a line). -/
  clicks : Nat := 1
  /-- The modifier keys. -/
  modifiers : LeanGtk.Modifiers := {}

/-- What a press hit, as far as it closes something open (`Toolbar.onClick`). -/
inductive Place where
  /-- The pages. -/
  | pages
  /-- The button of a tool. -/
  | tool (t : Toolbar.Tool)
  /-- The note editor. -/
  | note
  /-- The pop-over of the Highlight tool. -/
  | highlightPop
  /-- The pop-over of Add text and Draw. -/
  | editorPop
  /-- The go-to bar. -/
  | goto
  /-- The find bar. -/
  | find
  /-- Anything else. -/
  | elsewhere
  deriving DecidableEq, Repr

/-- The name of the place in `Toolbar.Transient.keepPaths`, which speaks in the paths of the Tk
window. -/
def Place.path : Place → String
  | .pages => Toolbar.pagePath
  | .tool .highlight => ".bar.highlight"
  | .tool .text => ".bar.text"
  | .tool .draw => ".bar.draw"
  | .tool _ | .elsewhere => "."
  | .note => ".note"
  | .highlightPop => ".hlbar"
  | .editorPop => ".edbar"
  | .goto => ".goto"
  | .find => ".find"

-- The tool of a pop-over leaves it open, another tool closes it.
#guard Toolbar.onClick [.hlPop, .goto] (Place.tool .highlight).path == [.goto] &&
  Toolbar.onClick [.hlPop] (Place.tool .draw).path == [.hlPop] &&
  Toolbar.onClick [.find, .note] Place.find.path == [.note]

end LeanPdf.Shell.Gui
