import LeanPdf.Shell.Effect
import LeanPdf.Shell.App.Save
import LeanPdf.Shell.Worker.Client

/-!
# The effects of the lean-gtk viewer (task 30.10b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. The pure program asks for something of the
outside only by an `Fx`, which lean-gtk hands to `Main.Session.effect`; the answer comes back as a
`Reply` and becomes a message. This file is only types and does not know lean-gtk.

The effects are in groups, and each group is carried out by one file of `Gui/Exec/`, so that the rows
that build them do not meet:

| Group | Carried out in | Row |
|---|---|---|
| `Fx.work` | `Exec/Work.lean` | 30.9; the preview's session: 30.14 |
| `Fx.file`, `Fx.chooser` | `Exec/Files.lean` | 30.14 |
| `Fx.link` | `Exec/Links.lean` | 30.12 |
| `Fx.log` | `Exec/Log.lean` | 30.13 |

What is not built yet is answered by `Reply.notBuilt`, which the user sees; no effect ends in silence.
Copying is not here: it is lean-gtk's `Cmd.clipboardWrite`, which needs the user's activation.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf.Shell.Effect (Grant FileEntry)
open LeanPdf.Shell.App

/-- Which document a request to the worker is about. -/
inductive Source where
  /-- The open document. -/
  | document
  /-- The open document with the edits of its saved marks (`Edit.Preview`), in a session of its own. -/
  | preview
  deriving DecidableEq, Repr

/-- Requests to the document worker. `serial` is the program's number of a request. -/
inductive WorkFx where
  /-- Queue a request; `prio` 0 is the most urgent. -/
  | ask (serial : Nat) (source : Source) (req : Worker.Protocol.Request) (prio : Nat)
  /-- Drop a request that is no longer wanted. -/
  | cancel (serial : Nat)
  /-- Make a queued request more urgent. -/
  | raise (serial prio : Nat)
  /-- Collect the answers that are there. -/
  | collect
  /-- The document that later requests are about: its number and bytes. -/
  | setDoc (source : Source) (doc : Option (Nat × ByteArray))

/-- Operations on files. Every one names a grant or a path that the monitor knows. -/
inductive FileFx where
  /-- Read a file, at most `Limits.maxInputBytes`. -/
  | read (g : Grant)
  /-- Compare the file on disk with the bytes that were opened (`Save.diskStateApp`). -/
  | compare (opened : ByteArray) (g : Grant)
  /-- Write a file in one step (`Save.writeAtomicApp`). -/
  | write (g : Grant) (bytes : ByteArray) (resolve : Bool)
  /-- Ask what stands at `path` (`Save.targetProblem` judges the answer). -/
  | probe (path : String)
  /-- Random bytes for a save (`Save.seedApp`). -/
  | seed (encrypted : Bool)
  /-- The date for a save (`Save.pdfDate`). No operation of `Shell/Effect.lean` gives it without Tk yet. -/
  | date

/-- What the user answered in a dialog that the viewer drew in its own window. **Only the type**: the
operation that turns it into a grant waits for the human's decision (task 30.7b); the text is that of
Appendix B of the design note, which then replaces this one. -/
inductive WindowAnswer where
  /-- The file confirmed in the open chooser. -/
  | opened (path : String)
  /-- The file confirmed in the save chooser. -/
  | saved (path : String)
  /-- A file dropped on the window. -/
  | dropped (path : String)
  /-- Writing into this file is confirmed. -/
  | overwrite (target : Grant)
  /-- Opening this web address is confirmed. -/
  | link (address : String)
  deriving DecidableEq, Repr

/-- The file chooser and the answers that give grants. **Only the type** (task 30.7b), as
`WindowAnswer`. -/
inductive ChooserFx where
  /-- A chooser is shown, starting in the folder `start`. -/
  | start (save : Bool) (start : String)
  /-- List a folder. -/
  | list (path : String)
  /-- The chooser is gone. -/
  | stop
  /-- The user's answer. -/
  | answer (a : WindowAnswer)

/-- An address for one line of the window: whole up to 120 characters, else its first 119 and `…`, as
`Viewer.statusUri`. The question about a link and the clipboard have the whole address. -/
def statusUri (u : String) : String :=
  if u.length ≤ 120 then u else (u.take 119).toString ++ "…"

/-- Links that lead out of the document. -/
inductive LinkFx where
  /-- Hand an address to the web browser. Only after the user confirmed it (`Overlay.Part.asked`). -/
  | openUri (address : String)

/-- The monitor's log. -/
inductive LogFx where
  /-- The files touched so far. -/
  | filesTouched

/-- **An effect of the program.** -/
inductive Fx where
  /-- For the document worker. -/
  | work (f : WorkFx)
  /-- For files. -/
  | file (f : FileFx)
  /-- For the file chooser. -/
  | chooser (f : ChooserFx)
  /-- For the web browser. -/
  | link (f : LinkFx)
  /-- For the monitor's log. -/
  | log (f : LogFx)

/-- An answer of the worker. -/
abbrev Answer := Worker.Reply

/-- What `f` takes from the worker's response, or why there is nothing: the text of a failure, and
`none` for a request that was cancelled. -/
def Answer.get {α : Type} (a : Answer) (f : Worker.Protocol.Response → Option α) :
    Except (Option String) α :=
  match a with
  | .response (.error _ message) _ => .error (some message)
  | .response r _ => match f r with
    | some x => .ok x
    | none => .error (some "the worker sent another answer")
  | .failed e => .error (some (toString e))
  | .cancelled => .error none

/-- What stands at a path (`FileFx.probe`): the arguments of `Save.targetProblem`. -/
structure Target where
  /-- It is a folder. -/
  isDir : Bool
  /-- There is something. -/
  present : Bool
  /-- It can be written. -/
  fileWritable : Bool
  /-- Its folder can be written. -/
  dirWritable : Bool
  deriving DecidableEq, Repr

/-- Answers to `FileFx`. -/
inductive FileReply where
  /-- The bytes of a file, or why it could not be read. -/
  | read (g : Grant) (r : Except String ByteArray)
  /-- What the disk holds. -/
  | compared (g : Grant) (r : Save.DiskState)
  /-- A file was written, or why not. -/
  | wrote (g : Grant) (r : Except String Unit)
  /-- What stands at a path. -/
  | probed (path : String) (r : Target)
  /-- Random bytes, or why there are none. -/
  | seed (r : Except String ByteArray)
  /-- The date, as PDF writes it. -/
  | date (text : String)

/-- Answers to `ChooserFx`. Only the type, as there. -/
inductive ChooserReply where
  /-- The entries of a folder with a mark for folders, or why it could not be listed. -/
  | listed (path : String) (r : Except String (List (String × Bool)))
  /-- The grant for an answer. -/
  | granted (a : WindowAnswer) (g : Grant)

/-- **The answer to an effect.** -/
inductive Reply where
  /-- The finished requests with their numbers. -/
  | work (answers : List (Nat × Answer))
  /-- About a file. -/
  | file (r : FileReply)
  /-- About the chooser. -/
  | chooser (r : ChooserReply)
  /-- An address was handed to the browser, or why not. -/
  | link (address : String) (r : Except String Unit)
  /-- The files touched. -/
  | log (entries : List FileEntry)
  /-- The effect is not carried out yet: what was asked for, and the row that builds it. -/
  | notBuilt (what row : String)

/-- **The one text for what does not work yet.** -/
def notBuiltText (what row : String) : String := s!"not built yet: {what} (task {row})"

/-- What an effect is called when it is not built. -/
def Fx.name : Fx → String
  | .work (.ask ..) => "a request to the worker"
  | .work (.cancel _) => "cancelling a request"
  | .work (.raise ..) => "hurrying a request"
  | .work .collect => "collecting answers"
  | .work (.setDoc ..) => "another document for the worker"
  | .file (.read g) => s!"reading {g.path}"
  | .file (.compare _ g) => s!"comparing {g.path}"
  | .file (.write g ..) => s!"writing {g.path}"
  | .file (.probe p) => s!"looking at {p}"
  | .file (.seed _) => "random bytes for a save"
  | .file .date => "the date for a save"
  | .chooser (.answer (.dropped p)) => s!"opening the dropped file {p}"
  | .chooser _ => "the file chooser"
  | .link (.openUri a) => s!"opening {statusUri a}"
  | .log .filesTouched => "the list of files touched"

end LeanPdf.Shell.Gui
