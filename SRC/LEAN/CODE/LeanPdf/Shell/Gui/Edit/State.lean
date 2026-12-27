import LeanPdf.Shell.Gui.Base
import LeanPdf.Shell.Gui.Overlay.State
import LeanPdf.Shell.App.Note
import LeanPdf.Shell.App.Bubble
import Std.Data.TreeMap

/-!
# Marks: their part of the state and their messages (tasks 30.10b, 30.12)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure data; `Gui/Edit.lean` has the hooks. Only
row 30.12 edits this file and those of `Gui/Edit/`. The marks, their history, the note editor's modes and the state of the tools
are those of `App/Marks.lean`, `App/Note.lean` and `App/Bubble.lean`.
-/

namespace LeanPdf.Shell.Gui.Edit

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- The messages of the marks. -/
inductive Msg where
  /-- A button of the tool bar. -/
  | tool (t : Toolbar.Tool)
  /-- Highlight the selection, or recolour the selected highlight; `none`: in the current colour. -/
  | highlight (c : Option Marks.Color)
  /-- Turn the Highlight tool on or off. -/
  | highlightTool
  /-- Show or hide all highlights. -/
  | showAll
  /-- Add a note to the selection, or at a point (logical pixels of the window). -/
  | note (position : Option LeanGtk.Point)
  /-- An event of the note editor. -/
  | noteEvent (e : Note.Event)
  /-- The text of the note editor changed. -/
  | noteText (text : String)
  /-- A click in the text of a note that is only shown: a double click edits it. -/
  | noteTap
  /-- The text of a note that is only shown was scrolled by this many logical pixels. -/
  | noteScroll (by' : Int)
  /-- Delete the note that is shown (not while it is edited). -/
  | deleteNote
  /-- Delete the selected mark. -/
  | deleteMark
  /-- Undo the last edit. -/
  | undo
  /-- Redo the last undone edit. -/
  | redo
  /-- The colour button of the bubble: show or hide the five colours. -/
  | picker
  /-- The user has finished selecting text: with the Highlight tool it is highlighted at once. Sent by the
  overlay. -/
  | selected
  /-- A press on the pages that starts to select text: no mark is selected any more. Sent by the overlay. -/
  | deselect
  /-- A press on the pop-over of the Highlight tool, in its own pixels; `drag`: the pointer moved. -/
  | highlightPop (x y : Int) (drag : Bool)
  /-- The same for the pop-over of Add text and Draw. -/
  | editorPop (x y : Int) (drag : Bool)
  /-- The text of the text box changed. -/
  | boxText (text : String)
  /-- Put the text box into the marks. -/
  | commitBox
  /-- The document may go away: what is drawn and typed becomes marks first. Sent before Open, Close and Quit. -/
  | storeOpen
  /-- The marks with those of an XFDF file, for which there is room (`Files.imported`): a step of the history. -/
  | imported (marks : Marks.Store)
  /-- Close a transient of this area. -/
  | dismiss (t : Toolbar.Transient)

/-- The open box of the Add text tool. -/
structure TextBox where
  /-- The mark it edits; `none`: a new one. -/
  id : Option Nat
  /-- Its upper left corner. -/
  corner : PagePoint
  /-- Font size. -/
  size : Nat
  /-- Colour of the text. -/
  rgb : Marks.Rgb
  /-- What is typed so far. -/
  text : String

/-- The pages as they look with the edits of the saved marks: the bytes to render them from. -/
structure Preview where
  /-- Its number in the preview's session. -/
  serial : Nat
  /-- The document's bytes and the update. -/
  bytes : ByteArray

/-- What a preview has to show: the saved marks that are changed and the ids of those that are deleted. -/
structure Edited where
  /-- The changed ones, as they are now. -/
  changed : List Marks.Mark := []
  /-- The deleted ones. -/
  deleted : List Nat := []

/-- There is nothing to show. -/
def Edited.none (e : Edited) : Bool := e.changed.isEmpty && e.deleted.isEmpty

/-- Both show the same. -/
def Edited.same (a b : Edited) : Bool :=
  a.deleted == b.deleted && Marks.sameMarks a.changed.toArray b.changed.toArray

/-- What the pages have to show of edited saved marks. -/
def edited (m : Marks.Store) : Edited := ⟨m.changedSaved, m.deletedSaved⟩

/-- **A mark as it is drawn**: its place on the page's picture and, unless it is too large to keep, its
image. `live` draws it anew with the picture's corner at a point. -/
structure Sprite where
  /-- Where it is, device pixels from the corner of the page's picture. -/
  rect : LeanGtk.IRect
  /-- Its image, of the size of `rect`. -/
  image : Option LeanGtk.Image
  /-- Without an image: what is drawn. -/
  live : Int → Int → LeanGtk.DisplayList := fun _ _ => .container []

/-- **A stroke on the screen while it is drawn**, in square tiles on the page's picture: with each point only the
tiles that it touches are painted, so a long stroke costs no more than a short one. -/
structure Trail where
  /-- The tiles by column and row. -/
  tiles : Std.TreeMap (Int × Int) LeanGtk.Image (fun a b => compareLex (compareOn Prod.fst) (compareOn Prod.snd) a b) := {}

/-- What a drag that began on the pages or on a pop-over does. -/
inductive Drag where
  /-- It draws a stroke. `trail`: what is seen of it. -/
  | stroke (page : Nat) (points : Array Raster.Geom.Pt) (trail : Trail)
  /-- It moves a mark: the point of the press and the last point. `far`: the pointer has left the place of
  the press, so it is no click any more. `look`: what follows the pointer. -/
  | move (id : Nat) (start last : Raster.Geom.Pt) (far : Bool) (look : Thunk (List Sprite))
  /-- It moves the thickness slider of the Highlight tool. -/
  | thickness
  /-- It moves a slider of the Add text or Draw pop-over. -/
  | slider (row : Nat)
  /-- The press has done what it does: nothing follows from the drag. -/
  | done

/-- **The pixels under the highlights of a picture**, multiplied with their colours: lean-gtk has no such
paint. The picture is that of a whole page or a tile. -/
structure Tint where
  /-- The generation of the picture. -/
  gen : Nat
  /-- The tile; `none`: the whole page. -/
  tile : Option View.Tile
  /-- The size of the picture. -/
  size : Nat × Nat
  /-- The zoom it was drawn for. -/
  zoom : Rat
  /-- The pieces, device pixels from its corner. Computed when they are first drawn. -/
  pieces : Thunk (Array (LeanGtk.IRect × LeanGtk.Image))

/-- A stroke of a drawing with its pen. -/
structure Stroke where
  /-- Its points. -/
  points : List Raster.Geom.Pt
  /-- The width, points of the page. -/
  width : Nat
  /-- The opacity in percent. -/
  opacity : Nat
  /-- The colour. -/
  rgb : Marks.Rgb
  deriving DecidableEq

/-- **What the viewer draws of the marks of a page**, kept from frame to frame (`Edit/Sheet.lean`). -/
structure Sheet where
  /-- The page. -/
  page : Nat
  /-- The zoom and the rotation of the view it is made for. -/
  stand : Rat × Doc.Rotation
  /-- The marks of the page. -/
  marks : List Marks.Mark
  /-- Those of them that are in the file. -/
  saved : List Nat
  /-- The mark that is not drawn, because it is dragged or its text is typed. -/
  aside : Option Nat
  /-- The boxes of the icons of its notes. -/
  icons : Thunk Marks.Icons
  /-- Where a press hits one of its marks, for the shape of the pointer: icons, boxes and the rectangles about
  text; and whether it is a highlight, which can be hidden. -/
  solid : Thunk (Array (Overlay.Quad × Raster.Geom.Box × Bool))
  /-- The rectangles of the highlights that are not in the file. -/
  bands : Thunk (Array (Overlay.Quad × Marks.Rgb))
  /-- Everything else that the viewer draws: icons, texts, drawings, dashed lines. -/
  sprites : Thunk (Array Sprite)
  /-- The strokes of the drawings with their images: the next sheet of the page takes them over. -/
  strokes : Thunk (List (Stroke × Sprite))
  /-- The highlights on the pictures that are there. -/
  tints : List Tint := []

/-- **The part of the state that belongs to the marks.** Where the bubble is, and its colour picker, is
computed from this and the canvas (`Edit.bubbleAt`), so it is never out of date. -/
structure Part where
  /-- The marks of the open document. -/
  marks : Marks.Store := {}
  /-- What Undo and Redo go to. -/
  history : Marks.History := {}
  /-- The selected mark. -/
  selected : Option Nat := none
  /-- The current colour for highlights. -/
  colour : Marks.Color := .yellow
  /-- Tools, pop-overs, colour picker, their settings, "Show all". -/
  ui : Bubble.Ui := {}
  /-- The note editor. -/
  note : Note.Mode := .closed
  /-- The text in the note editor. -/
  noteText : String := ""
  /-- That text before its last change. lean-gtk's editor makes a new line at Return before the program
  hears of the key (need N5); this is the text that Return saves. -/
  noteBefore : String := ""
  /-- Where the caret of the note editor is, in characters as the reader sees them; `none`: the program does
  not know, because the caret was moved by a key or a click, or could be in two places (need N5). -/
  noteCaret : Option Nat := none
  /-- `State.clicks.serial` when `noteCaret` was set: a press since then may have moved the caret. -/
  noteClicks : Nat := 0
  /-- How far the text of a note that is only shown is scrolled, logical pixels. -/
  noteTop : Nat := 0
  /-- The open text box. -/
  box : Option TextBox := none
  /-- The drawing that further strokes join. -/
  ink : Option Nat := none
  /-- What the drag under way does. -/
  drag : Option Drag := none
  /-- What is drawn of the marks, page by page. -/
  sheets : List Sheet := []
  /-- The preview of edited saved marks. -/
  preview : Option Preview := none
  /-- What it shows. -/
  shown : Edited := {}
  /-- What the preview under way will show. -/
  asked : Option Edited := none
  /-- The number of the last preview. -/
  previews : Nat := 0

end LeanPdf.Shell.Gui.Edit
