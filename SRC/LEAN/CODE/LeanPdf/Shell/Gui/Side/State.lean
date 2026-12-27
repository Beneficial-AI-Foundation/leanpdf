import LeanPdf.Shell.Gui.Base
import LeanPdf.Shell.App.Sidebar.Model
import LeanPdf.Shell.App.Attach

/-!
# The side bar: its part of the state and its messages (tasks 30.10b, 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure data; `Gui/Side.lean` has the hooks. Only
row 30.13 edits this file.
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
  /-- The user dragged the divider to this width, device pixels. -/
  | width (w : Nat)
  /-- A row of the outline was chosen. -/
  | outline (row : Nat)
  /-- Open or close a row of the outline. -/
  | outlineRow (row : Nat)
  /-- Show or hide the layer of this row. -/
  | layer (row : Nat)
  /-- Open or close a row of the layers. -/
  | layerRow (row : Nat)
  /-- The thumbnails were scrolled to this place, device pixels. -/
  | thumbScroll (top : Nat)
  /-- A press on the thumbnails at this height of their scroll region, device pixels. -/
  | thumbPress (y : Nat)
  /-- A key in the thumbnails. -/
  | thumbKey (k : ThumbKey)
  /-- The thumbnails lost the focus. -/
  | thumbBlur
  /-- Save an attachment to a file. -/
  | attachmentSave (row : Nat)
  /-- Ask for the size of an attachment. -/
  | attachmentSize (row : Nat)
  /-- An attachment was selected. -/
  | attachment (row : Nat)

/-- **The side bar's part of the state.** -/
structure Part where
  /-- The side bar is shown. -/
  shown : Bool := false
  /-- The panel that is shown, or was last shown. -/
  panel : Sidebar.Panel := .outline
  /-- The width the user chose, device pixels; `none`: the default. -/
  width : Option Nat := none
  /-- The entries of the outline; `none`: the worker has not answered yet. -/
  outline : Option (Array Links.Entry) := none
  /-- The rows of the outline. -/
  outlineRows : List Sidebar.Row := []
  /-- Which of them are open. -/
  outlineOpen : Array Bool := #[]
  /-- Which layers are shown; `none`: as the document says. Pages, thumbnails and text are made with
  it, so a change is a `Notice.layers`. -/
  layers : Option Doc.OptionalContent.State := none
  /-- The rows of the layers. -/
  layerRows : List Sidebar.LayerRow := []
  /-- The same as a tree. -/
  layerTree : List Sidebar.Row := []
  /-- Which of them are open. -/
  layerOpen : Array Bool := #[]
  /-- What decoding each attachment gave (`none`: not tried). -/
  attachments : Array (Option Attach.Probe) := #[]
  /-- Where the thumbnails lie. -/
  slots : Array Sidebar.ThumbSlot := #[]
  /-- Height of their scroll region. -/
  height : Nat := 0
  /-- What the thumbnails were laid out for: document generation and rotation. -/
  laidOut : Option (Nat × Doc.Rotation) := none
  /-- Their scroll position. -/
  top : Nat := 0
  /-- The thumbnails that are there, by page; at most `Sidebar.thumbBudget`. -/
  thumbs : List (Nat × LeanGtk.Image) := []
  /-- The thumbnail selected by the keys. -/
  selected : Option Nat := none

end LeanPdf.Shell.Gui.Side
