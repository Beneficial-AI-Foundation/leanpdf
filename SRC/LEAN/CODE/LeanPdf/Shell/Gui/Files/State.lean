import LeanPdf.Shell.Gui.Base
import LeanPdf.Shell.Gui.Fx

/-!
# Files: their part of the state and their messages (tasks 30.10b, 30.14a)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure data; `Gui/Files.lean` has the hooks. Only
row 30.14 edits this file. **This part owns the open document.**

What the user starts here takes many turns: questions, the chooser, operations on files, the worker. All that
is under way is one `Job`, whose `Stage` says what it waits for. An answer that no stage waits for changes
nothing.
-/

namespace LeanPdf.Shell.Gui.Files

open LeanPdf LeanPdf.Core LeanPdf.Shell.App
open LeanPdf.Shell.Effect (Grant WindowAnswer)

/-- What a job is for. -/
inductive Purpose where
  /-- Open a document that the user chooses. -/
  | openDocument
  /-- Open a dropped document; `ignored` files came with it. -/
  | dropped (path : String) (ignored : Nat)
  /-- Open a document that macOS handed to the viewer; `ignored` files came with it. -/
  | handed (path : String) (ignored : Nat)
  /-- Save the marks into the opened file. -/
  | save
  /-- Save the document as another file. -/
  | saveAs
  /-- Read marks from an XFDF file. -/
  | importXfdf
  /-- Write the marks to an XFDF file. -/
  | exportXfdf
  /-- Save the attachment of this row. -/
  | attachment (row : Nat)
  deriving DecidableEq, Repr

/-- What the user wants, and what would lose marks that are not saved. -/
inductive Then where
  /-- Close the document. -/
  | close
  /-- End the viewer. -/
  | quit
  /-- Open another document. -/
  | openDocument
  /-- Open this dropped document; `ignored` files came with it. -/
  | dropped (path : String) (ignored : Nat)
  /-- Open this document that macOS handed to the viewer; `ignored` files came with it. -/
  | handed (path : String) (ignored : Nat)
  deriving DecidableEq, Repr

/-- A question in the window. -/
inductive Question where
  /-- The marks are not saved: save them before going on? -/
  | unsaved (next : Then)
  /-- Write into the opened file? `chosen`: Save As named it. -/
  | overwrite (target : Grant) (chosen : Bool)
  /-- Replace this other file? -/
  | replace (target : Grant)
  /-- The opened file is not what it was. -/
  | changed (target : Grant) (disk : Save.DiskState)

/-- The user's answer to a question. -/
inductive Choice where
  /-- Do it: save, overwrite, replace. -/
  | yes
  /-- Go on without: do not save. -/
  | no
  /-- Use another file. -/
  | saveAs
  /-- Leave everything as it is. -/
  | cancel
  deriving DecidableEq, Repr

/-- What the user does in the chooser. -/
inductive ChooserAct where
  /-- Writes a name. -/
  | edit (name : String)
  /-- Clicks a row: a folder opens; a file gives its name, and is taken with a double click. -/
  | pick (row : Nat)
  /-- Goes up or down in the list. -/
  | move (by' : Int)
  /-- Scrolls the list by rows. -/
  | scroll (by' : Int)
  /-- Goes to the folder above. -/
  | parent
  /-- Shows all files, or only those of the type again. -/
  | all
  /-- Lists the folder again. -/
  | retry
  /-- Takes the name in the field. -/
  | confirm
  /-- Closes the chooser without a choice. -/
  | cancel
  deriving DecidableEq, Repr

/-- What came of a panel of the system. -/
inductive PanelAnswer where
  /-- The user chose this file; `save`: in the panel for saving. -/
  | chosen (path : String) (save : Bool)
  /-- The user closed it. -/
  | cancelled
  /-- There was no panel, or its answer cannot be used. -/
  | failed
  deriving DecidableEq, Repr

/-- The messages about files. -/
inductive Msg where
  /-- Ask for a document to open. -/
  | openDocument
  /-- Files were dropped on the window. -/
  | dropped (paths : List String)
  /-- Close the document. -/
  | close
  /-- Save the marks into the opened file. -/
  | save
  /-- Save as another file. -/
  | saveAs
  /-- Read marks from an XFDF file. -/
  | importXfdf
  /-- Write the marks to an XFDF file. -/
  | exportXfdf
  /-- Save this attachment. -/
  | saveAttachment (row : Nat)
  /-- End the viewer. -/
  | quit
  /-- Ask about unsaved marks if there are any, then do this. The four messages above that let the document go
  mean the same. -/
  | goOn (next : Then)
  /-- The user answered the question. -/
  | answered (c : Choice)
  /-- The user did something in the chooser. -/
  | chooser (a : ChooserAct)
  /-- An operation on a file is done. -/
  | done (r : FileReply)
  /-- An operation of the chooser is done. -/
  | chooserDone (r : ChooserReply)
  /-- The panel of the system with this number is over. -/
  | panel (number : Nat) (a : PanelAnswer)
  /-- The user pressed a key or a button in the window, long after this panel was asked for: it is not there. -/
  | noPanel
  /-- The panel with this number was asked for `panelLate` ago. -/
  | panelLate (number : Nat)
  /-- The user opened a file with the viewer in the Finder or the Dock. Of several there is one message for each. -/
  | openedOutside (path : String)
  /-- The timer: when it was started, this many of them had come. -/
  | handedOver (count : Nat)
  /-- The timer: is the answer of the host there (`Files.watched`)? -/
  | tick

/-- What follows an open. -/
structure AfterOpen where
  /-- The document was saved and is opened again: the view stays as it is. -/
  keepView : Bool := false
  /-- The message to end with. -/
  status : Option String := none
  /-- What the user wanted when the marks were saved first. -/
  next : Option Then := none

/-- A document that waits for the worker's facts. -/
structure Opening where
  /-- The grant it was read through. -/
  grant : Grant
  /-- Its bytes. -/
  bytes : ByteArray
  /-- What follows. -/
  after : AfterOpen := {}

/-- **What the program starts with.** -/
inductive First where
  /-- This document: it was read before the window opened, and the worker is asked for its facts. -/
  | file (o : Opening)
  /-- No file was named: the user is asked for one. -/
  | none
  /-- The file that was named could not be read; `why` says so. -/
  | failed (why : String)

instance : Coe Opening First := ⟨.file⟩

/-- The chooser. -/
structure Chooser where
  /-- Which one it is: `Part.turns` when it opened, which no other chooser has. -/
  number : Nat := 0
  /-- It chooses the name of a file that is written. -/
  save : Bool
  /-- What it is called. -/
  title : String
  /-- The ending of the files that are shown; empty: all are. -/
  ext : String
  /-- The folder it shows. -/
  folder : String := ""
  /-- All that is in the folder, with a mark for folders. -/
  entries : List (String × Bool) := []
  /-- The rows of the list: what of the entries is shown, folders first. -/
  rows : Array (String × Bool) := #[]
  /-- The first row on screen. -/
  top : Nat := 0
  /-- The row that is chosen. -/
  row : Option Nat := none
  /-- All files are shown. -/
  all : Bool := false
  /-- The name in the field. -/
  name : String := ""
  /-- What is wrong with the folder or the name; empty: nothing. -/
  problem : String := ""
  /-- The host reads a folder: until it is there nothing can be taken, and the chooser says so. -/
  reading : Bool := true
  /-- `folder` was read: a file in it can be taken. -/
  known : Bool := false
  /-- How often the timer has looked for its list in vain. -/
  waited : Nat := 0
  /-- Names are those of Windows (`Options.windows`). -/
  windows : Bool := System.Platform.isWindows

/-- What a job waits for. -/
inductive Stage where
  /-- What stands at the dropped paths, or, if `handed`, at those that macOS handed to the viewer. -/
  | looking (paths : List String) (handed : Bool)
  /-- The worker's bytes of the attachment. -/
  | fetching
  /-- The user, in the chooser. -/
  | choosing
  /-- The user, in the panel of the system with this number. `late`: it was asked for a while ago. -/
  | panel (number : Nat) (late : Bool)
  /-- The user, at `Part.question`. -/
  | asking
  /-- The grant for this answer. -/
  | granting (answer : WindowAnswer)
  /-- The bytes of the target. -/
  | reading
  /-- What stands at the target and at the opened file. -/
  | probing
  /-- The date and random bytes. -/
  | preparing
  /-- The worker's update. -/
  | building
  /-- The strict check of the new file. -/
  | checking
  /-- What the disk holds of the opened file. -/
  | comparing
  /-- The end of writing. -/
  | writing
  deriving DecidableEq

/-- What the worker made of a save. -/
structure Built where
  /-- The marks it was made from. -/
  store : Worker.Protocol.StoreFacts
  /-- Marks added, changed or deleted. -/
  marks : Nat
  /-- Bytes appended. -/
  appended : Nat
  /-- All marks of the new file. -/
  total : Nat := 0
  /-- Marks of the file that were deleted. -/
  deleted : Nat

/-- **What is under way.** -/
structure Job where
  /-- What it is for. -/
  purpose : Purpose
  /-- What it waits for. -/
  stage : Stage
  /-- What the user wanted when the marks had to be saved first. -/
  next : Option Then := none
  /-- The user said that the unsaved marks may be lost (`Choice.no`), or there were none. -/
  discard : Bool := false
  /-- The file it is about, as soon as it is known. -/
  target : Option Grant := none
  /-- **Writing into `target` is allowed**: this session wrote it before, the user confirmed it, or the user
  named it and nothing was there. -/
  allowed : Bool := false
  /-- It is allowed because nothing was there: it is written only if there still is nothing. -/
  fresh : Bool := false
  /-- The target is the opened file. -/
  into : Bool := false
  /-- What is written. -/
  bytes : ByteArray := .empty
  /-- For a save: what `bytes` are made of. -/
  built : Option Built := none

/-- **The part of the state that belongs to files.** -/
structure Part where
  /-- The number of the last document that was opened: the worker's name for it. -/
  serial : Nat := 0
  /-- The grant the document was read through; its path names the document. -/
  grant : Option Grant := none
  /-- The open document. -/
  doc : Option Opened := none
  /-- The document that is being opened. -/
  opening : Option Opening := none
  /-- The last open failed. -/
  failed : Bool := false
  /-- What the window waits for while a save runs, e.g. `saving to a.pdf`: until it is done, only
  messages that look at the document are handled (`Msg.whileBusy`). -/
  busy : Option String := none
  /-- The files that this session wrote: saving into them again asks nothing. -/
  own : List Grant := []
  /-- What is under way. -/
  job : Option Job := none
  /-- The question that waits for the user. -/
  question : Option Question := none
  /-- The open chooser. -/
  chooser : Option Chooser := none
  /-- The button of the question, or the stop of the chooser, that has the keyboard. -/
  focus : Nat := 0
  /-- How often Tab moved it, or a dialog opened. -/
  turns : Nat := 0
  /-- A timer runs that looks for the host's answer. -/
  ticking : Bool := false
  /-- Files that macOS handed to the viewer and that nothing was done about yet: more of them may come. -/
  handed : List String := []

/-- A question or the chooser is on screen: it gets every key and every press. -/
def Part.modal (f : Part) : Bool := f.question.isSome || f.chooser.isSome

/-- A panel of the system is open, or was asked for. It hangs on the window, which then gets no key and no press. -/
def Part.panel (f : Part) : Bool := f.job.any (·.stage matches .panel ..)

/-- The host is to answer at this stage: it reads, writes or looks at the disk. -/
def Stage.host : Stage → Bool
  | .looking .. | .reading | .probing | .preparing | .checking | .comparing | .writing => true
  | .fetching | .choosing | .panel .. | .asking | .granting _ | .building => false

/-- **Something of the host is awaited**: a job's operation, or the list of a folder. -/
def Part.waits (f : Part) : Bool := f.job.any (·.stage.host) || f.chooser.any (·.reading)

/-- **The document may go although `busy` says what the window waits for**: a file is only read, and that may never end (a
pipe, a folder of another computer). Nothing is written, and unsaved marks are asked about as always. -/
def Part.leaves (f : Part) : Bool := f.job.any (·.stage == .reading)

/-- The text of a wish, for the question and the messages, in the words of the Tk viewer. -/
def Then.text : Then → String
  | .close => "closing"
  | .quit => "quitting"
  | .openDocument | .dropped .. | .handed .. => "opening another file"

end LeanPdf.Shell.Gui.Files
