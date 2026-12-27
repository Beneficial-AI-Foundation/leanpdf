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
| `Fx.file`, `Fx.chooser` | `Exec/Files.lean`; the user's answers: `Exec/Answer.lean` | 30.14, 30.14b |
| `Fx.link` | `Exec/Links.lean` | 30.12, 30.14b |
| `Fx.log` | `Exec/Log.lean` | 30.13 |

What is not built yet is answered by `Reply.notBuilt`; an operation on files that fails ends the job that waits for it
(`FileReply.failed`). The user sees both, and no effect ends in silence.
Copying is not here: it is lean-gtk's `Cmd.clipboardWrite`, which needs the user's activation.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf.Shell.Effect (Grant FileEntry WindowAnswer)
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
  /-- Collect the answers that are there; if there is none, the answer to this comes later, with the next of them
  (`Reply.news`). -/
  | watch
  /-- The document that later requests are about: its number and bytes. -/
  | setDoc (source : Source) (doc : Option (Nat × ByteArray))

/-- **What must stand at the target right before it is written.** The user's answer, and what the disk held then, are
older than the write. -/
inductive Before where
  /-- Whatever is there: the user said that it may be replaced. -/
  | asked
  /-- Nothing: the user chose a new name. -/
  | nothing
  /-- The opened file as it was opened. A symbolic link to it stays one. -/
  | opened (bytes : ByteArray)

/-- Why a new file is not written after all. -/
def madeMeanwhileText : String := "another program has made a file with this name meanwhile; nothing was written"

/-- Why the opened file is not written after all. -/
def changedMeanwhileText : String := "it changed on disk meanwhile; nothing was written"

/-- Operations on files. Every one names a grant or a path that the monitor knows. **The answer comes with
`collect`**, which the program sends from a timer while it waits for one. -/
inductive FileFx where
  /-- Read a file, at most `cap` bytes. -/
  | read (g : Grant) (cap : Nat)
  /-- Compare the file on disk with the bytes that were opened (`Save.diskStateApp`). -/
  | compare (opened : ByteArray) (g : Grant)
  /-- Write a file in one step (`Save.writeAtomicApp`), if what stands there is what `before` says. -/
  | write (g : Grant) (bytes : ByteArray) (before : Before)
  /-- Ask what stands at these paths (`Save.targetProblem` judges the answer). -/
  | probe (paths : List String)
  /-- What a new file needs from the system: random bytes for an encrypted document (`Save.seedApp`), and, if the
  marks are to be `dated`, the date (`Op.currentDate`, `Save.pdfDate`). -/
  | prepare (encrypted dated : Bool)
  /-- The strict check of a save in a fresh worker (`Worker.ClientApp.strictCheckFresh`): the file may be
  written only if it passes. -/
  | check (bytes : ByteArray) (store : Worker.Protocol.StoreFacts) (plan : Worker.Protocol.PlanFacts)
  /-- Bring the answer to the last operation on files or of the chooser, if it is there. -/
  | collect

/-- The file chooser, and the answers that give grants. The answer to `start` and `list` comes with
`FileFx.collect`. `number` is that of the chooser on screen (`Files.Chooser.number`); the answer has it too. -/
inductive ChooserFx where
  /-- A chooser is shown. It starts in the folder `dir` if there is one that can be used, else at home
  (`Save.dialogDir`), and the answer is the list of that folder. -/
  | start (number : Nat) (save : Bool) (dir : Option String)
  /-- List a folder. -/
  | list (number : Nat) (path : String)
  /-- The chooser is gone. -/
  | stop
  /-- **The user's answer**, told to the monitor. Sent only where the user's input is handled
  (`Exec/Answer.lean`). -/
  | answer (a : WindowAnswer)

/-- An address for one line of the window: whole up to 120 characters, else its first 119 and `…`, as
`Viewer.statusUri`. The question about a link and the clipboard have the whole address. -/
def statusUri (u : String) : String :=
  if u.length ≤ 120 then u else (u.take 119).toString ++ "…"

/-- Links that lead out of the document. -/
inductive LinkFx where
  /-- Hand an address to the web browser. Only after the user confirmed it (`Overlay.Part.asked`). -/
  | openUri (address : String)
  /-- Bring what became of an address, if it is known. -/
  | collect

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
  /-- The folder of `real` can be written: the opened file is written there, and a link to it stays one. -/
  realDirWritable : Bool
  /-- The path without symbolic links: two names of one file have the same. -/
  real : String
  /-- The system said so, or that there is nothing. If not, `real` is only the path that was asked for, and this file can be
  any other one that is there. -/
  sure : Bool
  deriving DecidableEq, Repr

/-- Answers to `FileFx`. -/
inductive FileReply where
  /-- The bytes of a file, or why it could not be read. -/
  | read (g : Grant) (r : Except String ByteArray)
  /-- What the disk holds. -/
  | compared (g : Grant) (r : Save.DiskState)
  /-- A file was written, or why not. -/
  | wrote (g : Grant) (r : Except String Unit)
  /-- What stands at the paths. -/
  | probed (r : List (String × Target))
  /-- The date, as PDF writes it (empty: it was not asked for, or the system does not give it), and the random bytes,
  or why there are none. -/
  | prepared (r : Except String (String × ByteArray))
  /-- The number of marks read back from the checked file, or why it must not be written. -/
  | checked (r : Except String Nat)
  /-- The operation failed as a whole. Whatever waits for it ends. -/
  | failed (why : String)

/-- Answers to `ChooserFx`. -/
inductive ChooserReply where
  /-- The entries of a folder with a mark for folders, or why it could not be listed, for the chooser with this number. The
  user may have closed it meanwhile and opened another one, which the list does not belong to. -/
  | listed (number : Nat) (path : String) (r : Except String (List (String × Bool)))
  /-- The grant for an answer. -/
  | granted (a : WindowAnswer) (g : Grant)
  /-- The monitor did not take this answer, or it did not get there: there is no grant. -/
  | refused (a : WindowAnswer)
  /-- The chooser is gone; nobody waits for this. -/
  | stopped

/-- **The answer to an effect.** -/
inductive Reply where
  /-- The finished requests with their numbers. -/
  | work (answers : List (Nat × Answer))
  /-- The answer to `WorkFx.watch`: the finished requests, and why a worker was replaced. -/
  | news (stopped : Option String) (answers : List (Nat × Answer))
  /-- A worker was found dead and replaced; why it stopped. The answers come with the next `WorkFx.collect`. -/
  | stopped (why : String)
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
  /-- The effect failed, and no job waits for it: what the user reads. -/
  | failed (text : String)

/-- The answers of the worker in a reply. -/
def Reply.answers : Reply → List (Nat × Answer)
  | .work answers | .news _ answers => answers
  | _ => []

/-- **The one text for what does not work yet.** -/
def notBuiltText (what row : String) : String := s!"not built yet: {what} (task {row})"

/-- What an effect is called when it is not built. -/
def Fx.name : Fx → String
  | .work (.ask ..) => "a request to the worker"
  | .work (.cancel _) => "cancelling a request"
  | .work (.raise ..) => "hurrying a request"
  | .work .collect => "collecting answers"
  | .work .watch => "waiting for answers"
  | .work (.setDoc ..) => "another document for the worker"
  | .file (.read g _) => s!"reading {g.path}"
  | .file (.compare _ g) => s!"comparing {g.path}"
  | .file (.write g ..) => s!"writing {g.path}"
  | .file (.probe _) => "looking at files"
  | .file (.prepare ..) => "the date for a new file"
  | .file (.check ..) => "the check of a new file"
  | .file .collect | .link .collect => "collecting answers"
  | .chooser _ => "the file chooser"
  | .link (.openUri a) => s!"opening {statusUri a}"
  | .log .filesTouched => "the list of files touched"

/-- **What becomes of an effect that fails in the thread of the window.** The program ends what it was for; the reason goes to
the terminal (`Session.effect`). In no case is there a grant, a file that was written, or an address that was opened. -/
def Fx.failed : Fx → Reply
  | .work (.ask serial ..) => .work [(serial, .response (.error .pageFailed "the document worker could not be asked") 0)]
  | .work .collect | .work .watch => .stopped "its answers could not be collected"
  | .work _ => .failed "the document worker could not be told"
  | .file .collect => .file (.failed "the end of the operation is not known")
  | .file _ => .file (.failed "it could not be started; nothing was opened or written")
  | .chooser (.start number _ dir) => .chooser (.listed number (dir.getD "") (.error "it could not be asked for"))
  | .chooser (.list number path) => .chooser (.listed number path (.error "it could not be asked for"))
  | .chooser .stop => .chooser .stopped
  | .chooser (.answer a) => .chooser (.refused a)
  | .link (.openUri address) => .link address (.error "it was not allowed; nothing was opened")
  | .link .collect => .link "" (.error "what became of it is not known")
  | .log .filesTouched => .failed "the list of files touched could not be read"

end LeanPdf.Shell.Gui
