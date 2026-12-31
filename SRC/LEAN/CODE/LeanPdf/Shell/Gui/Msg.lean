import LeanPdf.Shell.Gui.Canvas.State
import LeanPdf.Shell.Gui.Overlay.State
import LeanPdf.Shell.Gui.Edit.State
import LeanPdf.Shell.Gui.Chrome.State
import LeanPdf.Shell.Gui.Side.State
import LeanPdf.Shell.Gui.Files.State
import LeanPdf.Shell.Gui.Work.State

/-!
# The messages of the lean-gtk viewer (task 30.10b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8, which has the account of the 72 event names of
`App/Viewer.lean` (checked by `SRC/LEAN/TEST/GuiTests/account.py`). Pure.

A message either belongs to one area, whose `update` handles it, or is shared: then the dispatcher
(`Gui/Update.lean`) decides which areas see it. The messages of an area are declared in its own
`State.lean`, so a row that needs another one does not edit this file.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf.Shell.App

/-- **News for all areas.** Each area may answer by changing its own part (its hook `notice`). -/
inductive Notice where
  /-- Another document is open (`Files.Part.doc`); `keepView`: the same one after a save. -/
  | opened (keepView : Bool)
  /-- The document was closed. -/
  | closed
  /-- Other layers are shown (`Side.Part.layers`): every image and text index is void. -/
  | layers
  /-- The pages are drawn from other bytes (`Edit.Part.preview`): every image is void. -/
  | preview
  /-- The window has another scale (`Options.scale`): pictures in device pixels are of a wrong size. The canvas
  has laid the pages out for it already (`Canvas.Msg.rescaled`). -/
  | scaled
  /-- The marks changed. -/
  | marks
  /-- Escape was pressed: whatever it closed, the selection, the selected mark and the drawing that
  strokes join end. -/
  | escaped
  /-- All answers of the worker that came together have been given out. -/
  | delivered
  deriving DecidableEq, Repr

/-- Whether the news voids what the worker made: then `State.gen` goes up. -/
def Notice.voids : Notice → Bool
  | .opened _ | .closed | .layers | .preview => true
  | .scaled | .marks | .escaped | .delivered => false

/-- **A message to the program.** `act` is the user's activation of the event that led to the message,
which lean-gtk wants to see before it writes the clipboard. -/
inductive Msg where
  /-- For the canvas (30.11). -/
  | canvas (m : Canvas.Msg)
  /-- For selection, find and links (30.12). -/
  | overlay (m : Overlay.Msg)
  /-- For the marks (30.12). -/
  | edit (m : Edit.Msg)
  /-- For the window's chrome (30.13). -/
  | chrome (m : Chrome.Msg)
  /-- For the side bar (30.13). -/
  | side (m : Side.Msg)
  /-- For the files (30.14). -/
  | files (m : Files.Msg)
  /-- For the requests to the worker (30.14). -/
  | work (m : Work.Msg)
  /-- A press or release of a button or a press of a key, with its activation. It becomes `key` or
  `pointer`. -/
  | gesture (event : LeanGtk.Event) (act : LeanGtk.UserActivation)
  /-- A key event without activation. Only the repeats of a held key count: lean-gtk reports the first
  press as a `gesture` too. -/
  | held (event : LeanGtk.KeyEvent)
  /-- A key: offered to the areas in turn. -/
  | key (event : LeanGtk.KeyEvent) (act : Option LeanGtk.UserActivation := none)
  /-- The pointer over the pages: offered to the marks, then to the overlay. -/
  | pointer (p : Pointer) (act : Option LeanGtk.UserActivation := none)
  /-- The pointer moved while the primary button is held since a press on the pages: logical pixels of the
  canvas, also outside of it. Sent by the canvas; it becomes `pointer`. -/
  | dragged (onCanvas : LeanGtk.Point)
  /-- `clickGap` has gone by since press `serial` (`State.clicks`). -/
  | pauseOver (serial : Nat)
  /-- This action of the user can open no panel any more: `actionTime` has gone by, or it has opened one. -/
  | actionOver (serial : Nat)
  /-- An event of the window. -/
  | window (event : LeanGtk.WindowEvent)
  /-- The window is drawn with this many device pixels per logical pixel from now on. -/
  | scaled (scale : LeanGtk.Scale)
  /-- A command of a menu, a button or a key (`Gui/Command.lean` says whom it goes to). -/
  | command (c : Menu.Cmd) (act : Option LeanGtk.UserActivation := none)
  /-- A press at this place: it closes the transients that do not keep it (`Toolbar.onClick`). -/
  | pressed (place : Place)
  /-- This transient opens: its rivals close first (`Toolbar.onOpen`). -/
  | opening (t : Toolbar.Transient)
  /-- Escape: closes the topmost transient (`Toolbar.onEscape`), else leaves full screen. -/
  | escape
  /-- News for all areas. -/
  | notice (n : Notice)
  /-- An answer of the worker for the area that wants it. -/
  | answer (w : Want) (a : Answer)
  /-- The answer to an effect. -/
  | reply (r : Reply)

/-- The program's commands to lean-gtk. -/
abbrev Cmd := LeanGtk.Cmd Msg Fx

/-- What happens to a message while a save runs (`Files.Part.busy`). -/
inductive WhileBusy where
  /-- It is handled. -/
  | handle
  /-- The user is told to wait. -/
  | refuse
  /-- Nothing: it follows a press that was refused, or only tidies up. -/
  | ignore
  deriving DecidableEq, Repr

/-- The commands that only look at the document. -/
def looks : Menu.Cmd → Bool
  | .outline | .zoomIn | .zoomOut | .actualSize | .fitPage | .fitWidth | .rotateCw | .rotateCcw
  | .scrollPage | .scrollVertical | .spreadNone | .spreadOdd | .spreadEven | .prevPage | .nextPage
  | .firstPage | .lastPage | .gotoPage | .back | .forward | .about => true
  | _ => false

/-- **What may happen while a save runs**, as in the Tk viewer (`Viewer.busyEvents`, `busySilent`): what
looks at the document, and what comes from the system. No mark is made that the written file would
lack, and no document goes away under the save. It is asked for messages from outside and, wherever
they come from, for commands, the pointer and Escape; not for what areas send each other. -/
def Msg.whileBusy : Msg → WhileBusy
  | .canvas _ | .chrome _ | .work _ | .gesture .. | .held _ | .key .. | .window _ | .scaled _ | .opening _ | .notice _ | .answer ..
  | .reply _ => .handle
  | .side (.attachmentSave _) | .side (.attachmentSize _) | .side (.attachment _) | .side (.attachmentIcon _) => .refuse
  | .side _ => .handle
  | .overlay (.hover _) | .overlay .look | .overlay .rested | .overlay .leave | .overlay (.linkDone ..) | .overlay .follow | .overlay .search
  | .overlay (.searchOver _) | .overlay .linkTick => .handle
  | .overlay _ | .edit _ => .refuse
  | .files (.done _) | .files (.chooserDone _) | .files .tick | .files (.panel ..) | .files .noPanel
  | .files (.panelLate _) | .files (.openedOutside _) | .files (.handedOver _) => .handle
  | .files _ => .refuse
  | .pointer p _ => match p.action with
    | .down _ => .refuse
    | _ => .ignore
  | .pressed _ | .dragged _ => .ignore
  | .pauseOver _ | .actionOver _ => .handle
  | .command c _ => if looks c then .handle else .refuse
  | .escape => .refuse

/-- What the user is told then. -/
def busyText (what : String) : String := s!"{what}: please wait until it has finished"

end LeanPdf.Shell.Gui
