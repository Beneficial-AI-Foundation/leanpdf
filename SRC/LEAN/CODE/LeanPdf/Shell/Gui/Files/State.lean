import LeanPdf.Shell.Gui.Base
import LeanPdf.Shell.Gui.Fx
import LeanGtk.Widgets.FileChooser

/-!
# Files: their part of the state and their messages (tasks 30.10b, 30.14)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure data; `Gui/Files.lean` has the hooks. Only
row 30.14 edits this file. **This part owns the open document.**
-/

namespace LeanPdf.Shell.Gui.Files

open LeanPdf LeanPdf.Core LeanPdf.Shell.App
open LeanPdf.Shell.Effect (Grant)

/-- What a file chooser is open for. -/
inductive Purpose where
  /-- Open a document. -/
  | openDocument
  /-- Save the document as another file. -/
  | saveAs
  /-- Read marks from an XFDF file. -/
  | importXfdf
  /-- Write the marks to an XFDF file. -/
  | exportXfdf
  /-- Save the attachment of this row. -/
  | attachment (row : Nat)
  deriving DecidableEq, Repr

/-- What the user wanted when the viewer had to ask about unsaved marks. -/
inductive Then where
  /-- Close the document. -/
  | close
  /-- End the viewer. -/
  | quit
  /-- Open another document. -/
  | openDocument
  deriving DecidableEq, Repr

/-- A question in the window. -/
inductive Question where
  /-- The marks are not saved: save them before going on? -/
  | unsaved (next : Then)
  /-- Write into the opened file? -/
  | overwrite (target : Grant)
  /-- The opened file is not what it was. -/
  | changed (target : Grant) (disk : Save.DiskState)
  /-- The document needs a password. -/
  | password

/-- The user's answer to a question. -/
inductive Choice where
  /-- Do it: save, overwrite. -/
  | yes
  /-- Go on without: do not save. -/
  | no
  /-- Use another file. -/
  | saveAs
  /-- This is the password. -/
  | password (text : String)
  /-- Leave everything as it is. -/
  | cancel
  deriving DecidableEq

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
  /-- The user answered the question. -/
  | answered (c : Choice)
  /-- The user did something in the chooser. -/
  | chooser (a : LeanGtk.FileChooser.Action)
  /-- An operation on a file is done. -/
  | done (r : FileReply)
  /-- An operation of the chooser is done. -/
  | chooserDone (r : ChooserReply)

/-- What follows an open. -/
structure AfterOpen where
  /-- The document was saved and is opened again: the view stays as it is. -/
  keepView : Bool := false
  /-- The page to go to. -/
  page : Option Nat := none
  /-- The message to end with. -/
  status : Option String := none
  /-- What the user should know about this open. -/
  note : String := ""

/-- A document that waits for the worker's facts. -/
structure Opening where
  /-- The grant it was read through. -/
  grant : Grant
  /-- Its bytes. -/
  bytes : ByteArray
  /-- What follows. -/
  after : AfterOpen := {}

/-- The chooser. -/
structure Chooser where
  /-- What it is for. -/
  purpose : Purpose
  /-- The folder it shows. -/
  folder : String
  /-- What is in the folder. -/
  listing : LeanGtk.FileChooser.Listing := .loading
  /-- The chosen or typed name. -/
  name : String := ""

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
  /-- The question that waits for the user. -/
  question : Option Question := none
  /-- The open chooser. -/
  chooser : Option Chooser := none

end LeanPdf.Shell.Gui.Files
