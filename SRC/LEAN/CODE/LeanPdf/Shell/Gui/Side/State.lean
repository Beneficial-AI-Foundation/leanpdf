import LeanPdf.Shell.Gui.Base
import LeanPdf.Shell.Gui.Fx
import LeanPdf.Shell.App.Sidebar.Model
import LeanPdf.Shell.App.Attach

/-!
# The side bar: its part of the state and its messages (tasks 30.10b, 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure data; `Gui/Side.lean` has the hooks. Only
row 30.13 edits this file. Lengths here are logical pixels.
-/

namespace LeanPdf.Shell.Gui.Side

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- A key in the list of thumbnails. -/
inductive ThumbKey where
  /-- To the thumbnail above. -/
  | up
  /-- To the thumbnail below. -/
  | down
  /-- Go to the selected page. -/
  | enter
  deriving DecidableEq, Repr

/-- **How far a document that has just been opened is on its way into the window**, if it opens the side bar with its
outline (task 30.56). The pages are to be drawn once, at the size and place that they keep, and the first one as early as
without a side bar. -/
inductive Opening where
  /-- It is there. -/
  | done
  /-- Whether it has an outline is not known yet: no picture is asked for, and no paper is shown. -/
  | asks
  /-- The side bar is open, and the canvas had this size before: the pictures are asked for as soon as it has its new one,
  in the same turn. The panel itself is drawn in the next turn, because its many texts take longer than anything else, and
  the worker draws the page in that time. -/
  | lays (before : Nat × Nat)
  deriving DecidableEq, Repr

/-- No picture is asked for yet for a canvas of this size. -/
def Opening.holds (o : Opening) (view : Nat × Nat) : Bool :=
  match o with
  | .done => false
  | .asks => true
  | .lays before => view == before

/-- The messages of the side bar. -/
inductive Msg where
  /-- Show or hide the side bar. -/
  | toggle
  /-- The document has left full screen and asks for this. -/
  | restore (mode : Doc.OpenSettings.PageMode)
  /-- Another page or document is shown than before the last message. Sent by the dispatcher. -/
  | turned
  /-- The button of a panel. -/
  | panel (p : Sidebar.Panel)
  /-- The divider was dragged this far from where it was; `true`: and let go. -/
  | drag (dx : Int) (done : Bool)
  /-- The wheel moved the panel by this much. -/
  | scroll (dy : Int)
  /-- A row of the outline was chosen. -/
  | outline (row : Nat)
  /-- Open or close a row of the outline. -/
  | outlineRow (row : Nat)
  /-- Show or hide the layer of this row. -/
  | layer (row : Nat)
  /-- Open or close a row of the layers. -/
  | layerRow (row : Nat)
  /-- A click on the thumbnail of this page. -/
  | thumb (page : Nat)
  /-- A key in the thumbnails. -/
  | thumbKey (k : ThumbKey)
  /-- The thumbnails lost the keyboard. -/
  | thumbBlur
  /-- Save an attachment to a file. -/
  | attachmentSave (row : Nat)
  /-- Ask for the size of an attachment. -/
  | attachmentSize (row : Nat)
  /-- A click on an attachment: selects it; a second one soon after saves it. -/
  | attachment (row : Nat)
  /-- A click on an attachment's icon on a page: the side bar shows its row, selected. It opens nothing. -/
  | attachmentIcon (row : Nat)
  /-- The time for the second click is over. -/
  | single (click : Nat)
  /-- The pages have waited long enough for the outline of this generation (`Opening.asks`). -/
  | outlineLate (gen : Nat)
  /-- The panel that opened with the document is drawn (`Opening.lays`). -/
  | unveiled

/-- **The side bar's part of the state.** -/
structure Part where
  /-- The side bar is shown. -/
  shown : Bool := false
  /-- The panel that is shown, or was last shown. -/
  panel : Sidebar.Panel := .outline
  /-- The width the user chose. -/
  width : Int := 236
  /-- The width when the drag of the divider began. -/
  grabbed : Option Int := none
  /-- The user has shown or hidden the side bar in this document, or has saved it and sees it again: an outline
  that comes later does not open it. -/
  touched : Bool := false
  /-- How far the panels are scrolled; one that is not here is at its top. -/
  tops : List (Sidebar.Panel × Int) := []
  /-- The entries of the outline; `none`: the worker has not answered yet. -/
  outline : Option (Array Links.Entry) := none
  /-- The outline of a document that is not open yet, and the generation it will have: that of the first document comes
  together with the facts (`outlineSerial`). -/
  early : Option (Nat × Answer) := none
  /-- What the first picture of a document waits for. -/
  opening : Opening := .done
  /-- The rows of the outline. -/
  outlineRows : List Sidebar.Row := []
  /-- Which of them are open. -/
  outlineOpen : Array Bool := #[]
  /-- The rows that are not inside a closed one (`Sidebar.visibleRows`). -/
  outlineSeen : Array Nat := #[]
  /-- The row chosen last. -/
  outlineAt : Option Nat := none
  /-- The layers of the document. -/
  config : Option Doc.OptionalContent.Config := none
  /-- Which layers are shown; `none`: as the document says. Pages, thumbnails and text are made with
  it, so a change is a `Notice.layers`. -/
  layers : Option Doc.OptionalContent.State := none
  /-- The rows of the layers. -/
  layerRows : List Sidebar.LayerRow := []
  /-- The same as a tree. -/
  layerTree : List Sidebar.Row := []
  /-- Which of them are open. -/
  layerOpen : Array Bool := #[]
  /-- The rows that are not inside a closed one. -/
  layerSeen : Array Nat := #[]
  /-- The attachments, with names safe to show. -/
  files : Array Doc.Attachments.Attachment := #[]
  /-- What decoding each of them gave (`none`: not tried). -/
  probes : Array (Option Attach.Probe) := #[]
  /-- The attachment selected. -/
  fileAt : Option Nat := none
  /-- Clicks on attachments so far, and the row on which a second one saves. -/
  fileClick : Nat × Option Nat := (0, none)
  /-- Where the thumbnails lie. -/
  slots : Array Sidebar.ThumbSlot := #[]
  /-- Height of all of them. -/
  height : Nat := 0
  /-- What they were laid out for: document generation and rotation. -/
  laidOut : Option (Nat × Doc.Rotation) := none
  /-- The thumbnails that are there, by page; at most `Sidebar.thumbBudget`. -/
  thumbs : List (Nat × LeanGtk.Image) := []
  /-- Pages whose thumbnail could not be made. -/
  thumbFailed : List Nat := []
  /-- The thumbnail selected by the keys; while there is one the thumbnails have the arrow keys. -/
  selected : Option Nat := none

end LeanPdf.Shell.Gui.Side
