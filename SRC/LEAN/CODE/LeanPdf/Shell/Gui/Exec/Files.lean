import LeanPdf.Shell.Gui.Exec.Answer
import LeanPdf.Shell.Worker.ClientApp
import LeanPdf.Shell.App.Paths
import LeanPdf.Api

/-!
# Carrying out `Fx.file` and `Fx.chooser` (tasks 30.10b, 30.14, 30.14b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. The operations are those of the Tk viewer
(`Viewer.saveTo`, `overwriteInto`, `dialogDirOf`, `openFile`), each through its grant.

**The window never waits for a disk.** An operation runs in a task of its own (`Desk.run`), and the program looks
for its end with a timer (`FileFx.collect`, sent by `Files.watched`), as it does for the worker. The program has one job at a
time, so only the last operation is wanted: the end of an older one is forgotten.

**The chooser's operations go one after the other** (`Desk.inTurn`). The monitor allows a listing only while a
chooser is open, so one that is still to begin when the user closes the chooser must come before
`Op.chooserEnd`. Only what the user answered is told at once.
-/

namespace LeanPdf.Shell.Gui.Exec

open LeanPdf LeanPdf.Core LeanPdf.Shell.Effect LeanPdf.Shell.App

/-- A task that ends with an answer. -/
abbrev Errand := Task (Except IO.Error Reply)

/-- What is under way with the files. -/
structure Desk where
  /-- The operation whose answer the program waits for. -/
  wanted : IO.Ref (Option Errand)
  /-- The last operation of a chooser. -/
  last : IO.Ref (Option Errand)
  /-- The addresses that are being handed to the browser, the oldest first. -/
  links : IO.Ref (List Errand)
  /-- How the worker of a check is run. -/
  worker : Worker.ClientApp.Config
  /-- The test stall of that worker (`Worker.ClientApp.Session.stall`); 0 in the program that ships. -/
  stall : IO.Ref Nat
  /-- The requests that it applies to. -/
  stallOn : IO.Ref (List String)
  /-- Paths are those of Windows (`Options.windows`). -/
  windows : Bool

/-- Nothing is under way. -/
def Desk.new (worker : Worker.ClientApp.Config) (stall : IO.Ref Nat) (stallOn : IO.Ref (List String))
    (windows : Bool := System.Platform.isWindows) : App Desk :=
  return { wanted := ← App.mkRef none, last := ← App.mkRef none, links := ← App.mkRef [], worker, stall, stallOn, windows }

/-- Runs an operation in a task; its answer is the one that is wanted now. -/
def Desk.run (d : Desk) (p : App FileReply) : App Unit := do
  App.setRef d.wanted (some (← App.asTask (dedicated := true) (Reply.file <$> p)))

/-- Runs an operation of the chooser after those before it. -/
def Desk.inTurn (d : Desk) (p : App ChooserReply) : App Unit := do
  let before ← App.getRef d.last
  let t ← App.asTask (dedicated := true) do
    if let some t := before then discard <| App.wait t
    Reply.chooser <$> p
  App.setRef d.last (some t)
  App.setRef d.wanted (some t)

/-- The answer that is wanted, once it is there. -/
def Desk.collect (d : Desk) : App (Option Reply) := do
  match ← App.getRef d.wanted with
  | none => return none
  | some t =>
    if !(← App.hasFinished t) then return none
    App.setRef d.wanted none
    match ← App.wait t with
    | .ok r => return some r
    | .error e => return some (.file (.failed (toString e)))

/-- Whether something is under way that the program waits for. -/
def Desk.waiting (d : Desk) : App Bool := do
  if let some t ← App.getRef d.wanted then
    if !(← App.hasFinished t) then return true
  for t in ← App.getRef d.links do
    if !(← App.hasFinished t) then return true
  return false

/-! ### Files -/

/-- Reads a file, as `Viewer.openFile`. -/
def read (g : Grant) (cap : Nat) : App (Except String ByteArray) :=
  App.tryCatch (do
      match ← App.perform (.readFile g cap .inputBytes) with
      | .ok bytes => return .ok bytes
      | .error e => return .error (Api.pdfOpenMessage e))
    fun e => return .error (toString e)

/-- What stands at a path that the monitor knows. The system may not say the full name of a file that is there, for example
on a share whose upper folders are closed to the user: then it is not `sure` which file this is. -/
def look (path : String) : App Target := do
  let (real, sure) : String × Bool ← App.tryCatch (return (← App.perform (.query .realPath path), true))
    fun e => return (path, e matches .noFileOrDirectory ..)
  let isDir : Bool ← App.perform (.query .isDir path)
  let present : Bool ← App.perform (.query .pathExists path)
  let fileWritable ← if present then App.perform (.query .writable path) else pure false
  let dirWritable : Bool ← App.perform (.query .writable (parentOf path))
  let realDirWritable ← if real == path then pure dirWritable else App.perform (.query .writable (parentOf real))
  return { isDir, present, fileWritable, dirWritable, realDirWritable, real, sure }

/-- **Writes a file in one step**, after a last look at what stands there. -/
def write (g : Grant) (bytes : ByteArray) (before : Before) : App (Except String Unit) :=
  App.tryCatch (do
      let why ← match before with
        | .asked => pure none
        | .nothing =>
          let present : Bool ← App.perform (.query .pathExists g.path)
          pure (if present then some madeMeanwhileText else none)
        | .opened old =>
          pure (if (← Save.diskStateApp old g) == .same then none else some changedMeanwhileText)
      if let some why := why then return .error why
      .ok <$> Save.writeAtomicApp g bytes (resolve := before matches .opened _))
    fun e => return .error (toString e)

/-- **The date for the marks of a save**, as the Tk viewer writes it (`Save.pdfDate`): UTC, to the second. Empty if the
system does not give it: that is no reason not to save. -/
def date : App String :=
  App.tryCatch (return Save.pdfDate (← App.perform .currentDate)) fun _ => return ""

/-- Random bytes, if the document is encrypted, and then the date, if it is wanted. -/
def prepare (encrypted dated : Bool) : App (Except String (String × ByteArray)) := do
  match ← Save.seedApp encrypted with
  | .error e => return .error e
  | .ok seed => return .ok (← if dated then date else pure "", seed)

/-- **Carries out an operation on a file.** -/
def file (d : Desk) (f : FileFx) : App (Option Reply) := do
  match f with
  | .collect => d.collect
  | .read g cap => d.run (.read g <$> read g cap); return none
  | .compare opened g => d.run (.compared g <$> Save.diskStateApp opened g); return none
  | .write g bytes before => d.run (.wrote g <$> write g bytes before); return none
  | .probe paths => d.run (.probed <$> paths.mapM fun p => return (p, ← look p)); return none
  | .prepare encrypted dated => d.run (.prepared <$> prepare encrypted dated); return none
  | .check bytes store plan =>
    let (stall, on) := (← App.getRef d.stall, ← App.getRef d.stallOn)
    let checked := Worker.ClientApp.strictCheckFresh d.worker.limits d.worker.start bytes store plan d.worker.deadlineMs stall on
    d.run (return .checked ((← checked).map (·.length)))
    return none

/-! ### The chooser -/

/-- **The folder in which a chooser starts** (`Viewer.dialogDirOf`): `dir`, if it is a folder that can be used, else
the home folder. The monitor knows a relative name only by the path that the system gives for it; the same goes for a path
with `\` on Windows, which this viewer keeps with `/` (`Paths`), and for one with `//` or `..` in it, where the folder above
is not the one that the text says: the system names the folder, so that a link on the way counts. -/
def startFolder (windows save : Bool) (dir : Option String) : App (Option String) := do
  let usable (dir : String) : App (Option String) :=
    App.tryCatch (do
        let dir ← if Paths.isTidy windows dir then pure dir else App.perform (.query .realPath dir)
        let isDir : Bool ← App.perform (.query .isDir dir)
        let mayWrite : Bool ← if save then App.perform (.query .writable dir) else pure true
        return if isDir && mayWrite then some dir else none)
      fun _ => return none
  match ← dir.elim (pure none) usable with
  | some dir => return some dir
  | none => return (← App.getEnv .home).filter (Paths.isPlain windows)

/-- Lists a folder of the chooser that is open. -/
def list (number : Nat) (path : String) : App ChooserReply := do
  match ← App.perform (.listDir path) with
  | some entries => return .listed number path (.ok (entries.map fun e => (e.name, e.isDir)))
  | none => return .listed number path (.error "it cannot be read")

/-- Opens a chooser and lists its first folder. Without a home folder there is none. -/
def begin (number : Nat) (windows save : Bool) (dir : Option String) : App ChooserReply := do
  match ← startFolder windows save dir with
  | none => return .listed number "" (.error s!"no home folder ({if windows then "USERPROFILE" else "HOME"}); name a file on the command line")
  | some dir =>
    App.perform (.chooserBegin save dir)
    list number dir

/-- An operation of this chooser that fails says so to it alone: it is no reason to end what the user does after it. -/
def forChooser (number : Nat) (path : String) (p : App ChooserReply) : App ChooserReply :=
  App.tryCatch p fun e => return .listed number path (.error (toString e))

/-- **Carries out an operation of the chooser.** -/
def chooser (d : Desk) (f : ChooserFx) : App (Option Reply) := do
  match f with
  | .start number save dir => d.inTurn (forChooser number (dir.getD "") (begin number d.windows save dir)); return none
  | .list number path => d.inTurn (forChooser number path (list number path)); return none
  | .stop =>
    d.inTurn (do App.perform .chooserEnd; return .stopped)
    App.setRef d.wanted none
    return none
  | .answer a => match ← tell a with
    | g :: _ => return some (.chooser (.granted a g))
    | [] => return none

end LeanPdf.Shell.Gui.Exec
