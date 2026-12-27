import LeanPdf.Shell.Gui.Files.Dialog

/-!
# Files: open, close, save (tasks 30.10b, 30.14a)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; the hooks of `Gui/Model.lean`. Pure. Only row
30.14 edits this file, the modules of `Gui/Files/` and `Exec/Files.lean`:

| Module | What |
|---|---|
| `Files/State.lean` | the part of the state, a job and its stages, the messages |
| `Files/Chooser.lean` | the chooser: rows, names, what is confirmed |
| `Files/Save.lean` | the steps of a job: open, save, import, export, attachments, dropped files |
| `Files/Dialog.lean` | how the questions and the chooser look |

**This area owns the document.** Every change of `Part.doc` sends `Notice.opened` or `Notice.closed`.

**The program is ready, the operations are not.** Until the human has decided (task 30.7b) `Exec/Files.lean`
refuses every `FileFx` and `ChooserFx`. A refusal ends the job: the user is told, no chooser opens, and the
document and its marks stay as they are. Don't Save and Cancel need no operation and work.
-/

namespace LeanPdf.Shell.Gui.Files

open LeanPdf LeanPdf.Core LeanPdf.Shell.App
open LeanPdf.Shell.Effect (Grant)

/-- Only a job at a stage that waits for this goes on; an answer that nothing waits for changes nothing. -/
def withJob (f : Part) (waits : Stage → Bool) (go : Job → Step Part) : Step Part :=
  match f.job with
  | some j => if waits j.stage then go j else .same f
  | none => .same f

/-- **The user's answer to a question.** -/
def answered (s : State) (c : Choice) : Step Part :=
  let f := s.files
  match f.job, f.question with
  | some j, some q =>
    let another : Step Part := choose s f { purpose := .saveAs, stage := .choosing, next := j.next }
    match q, c with
    | .unsaved _, .yes => match f.grant with
      | none => .same f.rest
      | some g => match f.owned g with
        | some own => prepare s f { purpose := .save, stage := .preparing, next := j.next, target := some own, allowed := true, into := true }
        -- The question says that Save writes into the opened file, so it is the confirmation.
        | none => grant f { purpose := .save, stage := .asking, next := j.next, target := some g, into := true } (.overwrite g)
    | .unsaved next, .no => go s f true next
    | .unsaved next, _ => .say f.rest s!"{next.text} cancelled: there are unsaved marks"
    | .overwrite g _, .yes => grant f j (.overwrite g)
    | .overwrite _ false, .saveAs => another
    | .overwrite .., _ => fail f "save cancelled"
    | .replace g, .yes => grant f j (.overwrite g)
    -- As with the system's dialogs: the user chooses again.
    | .replace g, _ => choose s f { purpose := j.purpose, stage := .choosing, next := j.next, bytes := j.bytes }
        { chooserOf s j.purpose with name := Viewer.baseName g.path } (some (folderOf g.path))
    | .changed .., .saveAs => another
    | .changed g _, _ => fail f s!"not saved: {Drop.shownName (Viewer.baseName g.path)} changed on disk since it was opened; \
        nothing was written (Save As… writes a new file)"
  | _, _ => .same f

/-- **What the user does in the chooser.** -/
def chooserStep (s : State) (j : Job) (c : Chooser) (a : ChooserAct) : Step Part :=
  let f := s.files
  let put (c : Chooser) : Step Part := .same { f with chooser := some c }
  let list (path : String) : Step Part := { part := f, cmds := [.app (.chooser (.list path))] }
  -- The field keeps the keyboard, whatever is clicked.
  let typing (r : Step Part) : Step Part :=
    { r with part := { r.part with focus := 0 }, cmds := r.cmds ++ [.focus (nameFieldId f)] }
  let confirm (c : Chooser) : Step Part := match c.taken with
    | .folder path => typing (list path)
    | .no why => put { c with problem := why }
    | .file path => grant f j (if c.save then .saved path else .opened path)
  match a with
  | .edit name => put { c with name := (name.take 1000).toString, row := none, problem := "" }
  | .pick row => match c.rows[row]? with
    | none => .same f
    | some (name, folder) =>
      if folder then typing (list (child c.folder name))
      else if 2 ≤ s.clicks.count && c.row == some row then confirm c
      else typing (put (c.choose row))
  | .move by' => put (c.move by')
  | .scroll by' => put (c.scroll by')
  | .parent => typing (list (folderOf c.folder))
  | .all => put ({ c with all := !c.all, problem := "" }.relist)
  | .retry => typing (list c.folder)
  | .confirm => confirm c
  | .cancel => cancelled f

/-- The grant for the user's answer is there. -/
def granted (s : State) (j : Job) (a : WindowAnswer) (g : Grant) : Step Part :=
  let f := s.files
  let read (cap : Nat) : Step Part :=
    -- Nobody makes a mark now that the document would take with it.
    { part := f.wait { j with target := some g, allowed := false } .reading (some s!"reading {g.path}")
      cmds := [.app (.file (.read g cap))] }
  match a with
  | .opened _ | .dropped _ => read (if j.purpose == .importXfdf then ({} : Xfdf.Limits).maxBytes else ({} : Limits).maxInputBytes)
  | .saved _ => probe f { j with target := some g, allowed := false }
  | .overwrite t =>
    if t.path = g.path then proceed s f { j with target := some g, allowed := true } else cannot f j "it was not confirmed"
  | .link _ => .same f

/-- An answer about a file. -/
def fileDone (s : State) (r : FileReply) : Step Part :=
  let f := s.files
  match r with
  | .read g r => withJob f (· == .reading) fun j =>
    match j.purpose, r with
    | .importXfdf, .ok bytes => imported s f j.name bytes
    | .importXfdf, .error e => fail f s!"cannot import {j.name}: {Save.oneLine e}"
    | _, .error e => fail { f with failed := true } s!"{g.path} could not be read: {Save.oneLine e}"
    | p, .ok bytes =>
      if s.edit.marks.dirty && !j.discard then fail f "the marks are not saved, so the document stays open"
      else
        let status := match p with
          | .dropped path ignored =>
            if ignored == 0 then none else some (Drop.openedText (Viewer.baseName (Drop.noEndSeparator path)) ignored)
          | _ => none
        start f { grant := g, bytes, after := { status } }
  | .probed found => withJob f (fun | .probing | .looking _ => true | _ => false) fun j => match j.stage with
    | .looking paths => dropped f paths found
    | _ => probed s f j found
  | .prepared r => withJob f (· == .preparing) fun j => match r with
    | .ok (date, seed) => prepared s f j date seed
    | .error e => cannot f j (Save.oneLine e)
  | .checked r => withJob f (· == .checking) fun j => match r, j.built with
    | .ok total, some b => checked s f j b total
    | .error e, _ => cannot f j (Save.oneLine e)
    | _, none => .same f.rest
  | .compared _ d => withJob f (· == .comparing) fun j => compared s f j d
  | .wrote _ r => withJob f (· == .writing) fun j => match r with
    | .ok () => wrote s f j
    | .error e => cannot f j (Save.oneLine e)
  | .refused row => refusedStep s row
where
  /-- **The operation is missing**: the job ends, and what the user has stays. -/
  refusedStep (s : State) (row : String) : Step Part :=
    let f := s.files
    match f.job with
    | none => .same f
    | some j => match j.stage with
      -- What the names say of a dropped file needs no operation.
      | .looking paths =>
        if (candidates paths).isEmpty then dropped f paths [] else fail f (notBuiltText "opening a dropped file" row)
      | _ =>
        let more := if j.purpose == .openDocument && f.doc.isNone then "; name the file on the command line" else ""
        fail f (notBuiltText j.purpose.text row ++ more)

/-- An answer about the chooser. -/
def chooserDone (s : State) (r : ChooserReply) : Step Part :=
  let f := s.files
  match r with
  | .listed folder r => withJob f (· == .choosing) fun _ => match f.chooser with
    | none => .same f
    | some c =>
      if c.shown then .same { f with chooser := some (c.listed folder r) }
      else
        let f := { f with chooser := some (c.listed folder r), focus := 0, turns := f.turns + 1 }
        { part := f, cmds := [.focus (nameFieldId f)], send := [.chrome (.page .revert)] }
  | .granted a g => withJob f (· == .granting a) fun j => granted s j a g
  | .refused row => fileDone s (.refused row)

/-- A message of the area. -/
def update (m : Msg) (s : State) : Step Part :=
  let f := s.files
  match m with
  | .openDocument => goOn s .openDocument
  | .close => goOn s .close
  | .quit => goOn s .quit
  | .goOn next => goOn s next
  | .dropped paths => drop f paths
  | .save => save s
  | .saveAs => if f.doc.isNone then .same f else choose s f { purpose := .saveAs, stage := .choosing }
  | .importXfdf => if f.doc.isNone then .same f else choose s f { purpose := .importXfdf, stage := .choosing }
  | .exportXfdf => if f.doc.isNone then .same f else choose s f { purpose := .exportXfdf, stage := .choosing }
  | .saveAttachment row => attachment s row
  | .answered c => answered s c
  | .chooser a => match f.job, f.chooser with
    | some j, some c => if j.stage == .choosing then chooserStep s j c a else .same f
    | _, _ => .same f
  | .done r => fileDone s r
  | .chooserDone r => chooserDone s r

/-- News: with other layers the requests of the generation before are void, so an attachment is asked for again. -/
def notice (n : Notice) (s : State) : Step Part :=
  let f := s.files
  match n, f.job with
  | .layers, some { purpose := .attachment row, stage := .fetching, .. }
  | .preview, some { purpose := .attachment row, stage := .fetching, .. } =>
    { part := f, send := [.work (.ask (.attachment s.gen row) 0)] }
  | _, _ => .same f

/-- **The facts of the document that is being opened.** Those of another one do not count. -/
def opened (f : Part) (serial : Nat) (a : Answer) : Step Part :=
  match f.opening with
  | none => .same f
  | some o =>
    if serial != f.serial then .same f
    else match a.get fun | .docFacts d => some d | _ => none with
      | .ok facts =>
        { part := { f with opening := none, grant := some o.grant, doc := some (.ofFacts o.bytes facts), busy := none }
          send := .notice (.opened o.after.keepView) ::
            (o.after.status.toList.map fun t => .chrome (.status t)) ++
            (o.after.next.toList.map fun n => .files (.goOn n)) }
      | .error why =>
        let text := why.getD "the request was given up"
        let r := leave f
        { part := { r.part with failed := true }
          send := r.send ++ [.chrome (.status s!"{o.grant.path} could not be opened: {text}")] }

/-- An answer: the facts of a document, the bytes of an attachment, the update of a save. -/
def answer (w : Want) (a : Answer) (s : State) : Step Part :=
  let f := s.files
  match w with
  | .facts serial => opened f serial a
  | .attachment _ row => withJob f (· == .fetching) fun j =>
    match a.get fun | .attachment b => some b | _ => none with
    | .ok bytes => choose s f { j with bytes }
    | .error none => .same f.rest
    | .error (some why) =>
      fail f s!"cannot save attachment {((s.side.files[row]?).map (·.name)).getD ""}: {why}"
  | .save req => withJob f (· == .building) fun j => match j.built with
    | some b => built f j b req a
    | none => .same f.rest
  | _ => .same f

/-- The keys of a question: Tab and the arrows go round the buttons, Return and Space press the one with the
ring, Escape is Cancel. -/
def questionKey (s : State) (q : Question) (k : LeanGtk.KeyEvent) : Step Part :=
  let f := s.files
  let buttons := (questionWords s q).2.2
  let n := buttons.length
  let turn (by' : Nat) : Step Part := .same { f with focus := (f.focus + by') % max 1 n, turns := f.turns + 1 }
  match k.logical with
  | .escape => answered s .cancel
  | .enter | .space => if k.repeat then .same f else answered s (f.pressed buttons)
  | .tab => turn (if k.modifiers.shift then n - 1 else 1)
  | .right | .down => turn 1
  | .left | .up => turn (n - 1)
  | _ => .same f

/-- The keys of the chooser: up, down and the page keys go through the list, Return takes the name or presses the
button with the ring, Tab goes round, Escape closes. The rest is for the field. -/
def chooserKeys (s : State) (j : Job) (c : Chooser) (k : LeanGtk.KeyEvent) : Step Part :=
  let f := s.files
  let n := (chooserStops c).length
  let act (a : ChooserAct) : Step Part := chooserStep s j c a
  let page : Int := rowsFit
  match k.logical with
  | .escape => act .cancel
  | .enter => if k.repeat then .same f else act (chooserStop f c).2
  | .down => act (.move 1)
  | .up => act (.move (-1))
  | .pageDown => act (.move page)
  | .pageUp => act (.move (-page))
  | .tab =>
    let f := { f with focus := (f.focus + if k.modifiers.shift then n - 1 else 1) % n, turns := f.turns + 1 }
    { part := f, cmds := if f.focus == 0 then [.focus (nameFieldId f)] else [] }
  | _ => .same f

/-- **The keys of a question or of the chooser**: asked first, before every other area, and while one is open no
other area gets a key. -/
def key (k : LeanGtk.KeyEvent) (_ : Option LeanGtk.UserActivation) (s : State) : Option (Step Part) :=
  match s.files.question, s.files.job, s.files.chooser with
  | some q, _, _ => some (questionKey s q k)
  | none, some j, some c => if c.shown then some (chooserKeys s j c k) else none
  | _, _, _ => none

/-- What the area listens to. -/
def subscriptions (_ : State) : List (LeanGtk.Sub Gui.Msg) := []

/-- The question or the chooser, over the whole window. -/
def dialog (s : State) : Option (LeanGtk.View Gui.Msg) :=
  match s.files.question, s.files.chooser with
  | some q, _ => some (questionView s q)
  | none, some c => if c.shown then some (chooserView s c) else none
  | none, none => none

end LeanPdf.Shell.Gui.Files
