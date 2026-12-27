import LeanPdf.Shell.Gui.Files.Save

/-!
# Files: the panels of the system, and files opened from outside (tasks 30.16b, 30.34)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. On macOS the Open and Save panels of AppKit stand in for
the chooser in the window (`Options.systemFiles`). `Files.choose` asks for one with the user's last action, which lean-gtk
wants to see; without one, or if there is no panel, the chooser in the window opens.

    choosing a file   panel → reading | probing, as after `granting`

**Whose word the grant is.** The panel's answer becomes a grant in the interpreter, which reads the name out of the shim's
reply (`Run/DisplayMac.lean`, `chosen`; `WindowCall.mints`). This area never sends the monitor a `WindowAnswer` for it.
`systemGrant` only names that grant, so that the file can be read or written through it. If it named another one the
monitor would refuse it. So what is trusted is AppKit and the shim: that the name they report is the one the user confirmed
in the panel. The question whether an existing file may be replaced is asked again in the window, although AppKit has asked it:
writing over a file has its own grant and its own proof (`GuiTests/GuiFiles.lean`), which know only our question.

**Files opened from outside** are those that the user opens with the viewer in the Finder, by Open With, with the Dock icon
or by `open -a`. The interpreter gives their grants in the same way, when it reads the names out of the shim's reply
(`DisplayMac.handed`), and only to be read.

    collecting (`Part.handed`) → looking → (asking) → reading

* lean-gtk sends one message for each file, one after the other, and does not say how many come. They are collected until
  none has come for a moment (`handedPause`), so that of several files one opens and the rest is told of.
* Which one opens is decided as in `LeanPdf.app` (`FileDrop.choose` with `anyName`): the first whose name ends in `.pdf`
  and that is no folder; if there is none, the first that is no folder, because the user has named this app for it.
* A question, a panel and any other job that is under way go first, as for a drop: the user is told, and nothing opens.
  The chooser for a document gives way, since the user has now said which one: without a file on the command line it is
  open when the files of the start arrive.
-/

namespace LeanPdf.Shell.Gui.Files

open LeanPdf.Shell.App
open LeanPdf.Shell.Effect (Grant)

/-- **The grant that a panel of the system gave**: the only place that makes this value. -/
def systemGrant (path : String) (save : Bool) : Grant := ⟨path, if save then .saveDialog else .openDialog⟩

/-- **A panel is over.** Its answer counts only for the job that waits for it. -/
def panelDone (s : State) (number : Nat) (a : PanelAnswer) : Step Part :=
  let f := s.files
  match f.job with
  | none => .same f
  | some j =>
    match j.stage with
    | .panel n _ =>
      if n != number then .same f
      else match a with
        | .chosen path true => probe f { j with target := some (systemGrant path true), allowed := false, fresh := false }
        | .chosen path false => readFile f j (systemGrant path false)
        | .cancelled => cancelled f
        | .failed => chooseHere s f j
    | _ => .same f

/-- The panel was asked for a while ago. -/
def panelOld (f : Part) (number : Nat) : Step Part :=
  match f.job with
  | some j => if j.stage == .panel number false then .same { f with job := some { j with stage := .panel number true } } else .same f
  | none => .same f

/-- **The window gets keys and presses again**, so no panel hangs on it: a request that lean-gtk refused without a word
must not leave a job that waits for ever. -/
def noPanel (f : Part) : Step Part :=
  match f.job with
  | some j => if j.stage matches .panel _ true then .same f.rest else .same f
  | none => .same f

/-- How long after one file from outside another of the same action may come, ns. -/
def handedPause : Nat := 50000000

/-- **A file was opened with the viewer from outside**, in the Finder or the Dock. It is kept until no more come. -/
def openedOutside (f : Part) (path : String) : Step Part :=
  let handed := f.handed ++ [path]
  { part := { f with handed }, cmds := [.after handedPause (.files (.handedOver handed.length))] }

/-- The chooser for a document that is to be opened is all that is under way. -/
def Part.choosesDocument (f : Part) : Bool :=
  f.question.isNone && f.chooser.isSome && f.job.any fun j => j.purpose == .openDocument && j.stage == .choosing

/-- Why a file from outside is not opened now. -/
def handedWaitText (path : String) : String := s!"cannot open {called path} while a dialog is open"

/-- **All files of one action are there** (or this timer is not the last one). They wait for nothing: what is under way goes
first, and they are forgotten. -/
def handedOver (s : State) (count : Nat) : Step Part :=
  let f := s.files
  if count != f.handed.length then .same f
  else match f.handed.take Drop.maxLookups with
    | [] => .same f
    | first :: rest =>
      let paths := f.handed
      let f := { f with handed := [] }
      match f.busy with
      | some what => .say f (busyText what)
      | none =>
        if (f.modal || f.job.isSome || s.overlay.asked.isSome) && !f.choosesDocument then .say f (handedWaitText first)
        else
          { part := f.wait { purpose := .openDocument, stage := .looking paths true } (.looking paths true)
            cmds := closing f ++ [.app (.file (.probe (first :: rest ++ f.grant.toList.map (·.path))))] }

/-- **Which of the files from outside opens**, by what is known of them (module doc). As for a drop, the open text box and
note are stored only when one does. -/
def pickHanded (f : Part) (paths : List String) (found : List (String × Target)) : Step Part :=
  let name (p : String) : String := Viewer.baseName (Drop.noEndSeparator p)
  let folder (p : String) : Bool := (found.lookup p).any (·.isDir)
  let known := paths.take Drop.maxLookups
  let ignored := paths.length - 1
  let others := if ignored == 0 then "" else s!"; {Drop.ignoredText ignored}"
  match (known.find? fun p => Drop.hasPdfName (name p) && !folder p).or (known.find? fun p => !folder p) with
  | some p =>
    let same := match found.lookup p, f.grant.bind (found.lookup ·.path) with
      | some a, some b => a.real == b.real
      | _, _ => false
    if same then .say f.rest s!"{Drop.shownName (name p)} is already open{others}"
    else { part := f.rest, send := [.edit .storeOpen, .files (.goOn (.handed p ignored))] }
  | none => .say f.rest s!"cannot open {Drop.shownName (name (paths.headD ""))}: it is a folder{others}"

end LeanPdf.Shell.Gui.Files
