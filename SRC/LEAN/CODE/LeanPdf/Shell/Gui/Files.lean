import LeanPdf.Shell.Gui.Files.Dialog
import LeanPdf.Shell.Gui.Files.Panel

/-!
# Files: open, close, save (tasks 30.10b, 30.14a)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; the hooks of `Gui/Model.lean`. Pure. Only row
30.14 edits this file, the modules of `Gui/Files/` and `Exec/Files.lean`:

| Module | What |
|---|---|
| `Files/State.lean` | the part of the state, a job and its stages, the messages |
| `Files/Chooser.lean` | the chooser: rows, names, what is confirmed |
| `Files/Save.lean` | the steps of a job: open, save, import, export, attachments, dropped files |
| `Files/Panel.lean` | the panels of macOS and Windows in place of the chooser, and files opened from outside |
| `Files/Dialog.lean` | how the questions and the chooser look |

**This area owns the document.** Every change of `Part.doc` sends `Notice.opened` or `Notice.closed`.

**The host answers later** (`Exec/Files.lean`): while something of it is awaited a timer looks for it (`watched`). An
operation that fails ends the job: the user is told, and the document and its marks stay as they are.
-/

namespace LeanPdf.Shell.Gui.Files

open LeanPdf LeanPdf.Core LeanPdf.Shell.App
open LeanPdf.Shell.Effect (Grant WindowAnswer)

/-- Only a job at a stage that waits for this goes on; an answer that nothing waits for changes nothing. -/
def withJob (f : Part) (waits : Stage → Bool) (go : Job → Step Part) : Step Part :=
  match f.job with
  | some j => if waits j.stage then go j else .same f
  | none => .same f

/-- **Looks for the host's answer**: starts the timer if something is awaited and none runs. -/
def watched (r : Step Part) : Step Part :=
  if r.part.waits && !r.part.ticking then
    { r with part := { r.part with ticking := true }, cmds := r.cmds ++ [.after (pollMs * 1000000) (.files .tick)] }
  else r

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

/-- While a folder is read a name can be written, and the chooser closed; the rest waits for the new list. -/
def ChooserAct.anytime : ChooserAct → Bool
  | .edit _ | .cancel => true
  | _ => false

/-- **What the user does in the chooser.** -/
def chooserStep (s : State) (j : Job) (c : Chooser) (a : ChooserAct) : Step Part :=
  let f := s.files
  let put (c : Chooser) : Step Part := .same { f with chooser := some c }
  let list (path : String) : Step Part := { part := { f with chooser := some c.asking }, cmds := [.app (.chooser (.list c.number path))] }
  if c.reading && !a.anytime then put { c with waited := max slow c.waited } else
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
  | .parent => match Paths.up c.windows c.folder with
    | none => .same f
    | some above => typing (list above)
  | .all => put ({ c with all := !c.all, problem := "" }.relist)
  | .retry =>
    if c.folder.isEmpty then typing { part := { f with chooser := some c.asking }, cmds := [.app (.chooser (.start c.number c.save none))] }
    else typing (list c.folder)
  | .confirm => confirm c
  | .cancel => cancelled f

/-- The grant for the user's answer is there. -/
def granted (s : State) (j : Job) (a : WindowAnswer) (g : Grant) : Step Part :=
  let f := s.files
  match a with
  | .opened _ => readFile f j g
  | .saved _ => probe f { j with target := some g, allowed := false, fresh := false }
  | .overwrite t =>
    if t.path = g.path then proceed s f { j with target := some g, allowed := true, fresh := false } else cannot f j "it was not confirmed"
  -- A drop is told when it comes; nothing waits for its grant.
  | .dropped _ | .link _ => .same f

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
          | .dropped path ignored | .handed path ignored =>
            if ignored == 0 then none else some (Drop.openedText (Viewer.baseName (Drop.noEndSeparator path)) ignored)
          | _ => none
        start f { grant := g, bytes, after := { status } }
  | .probed found => withJob f (fun | .probing | .looking .. => true | _ => false) fun j => match j.stage with
    | .looking paths false => dropped f paths found
    | .looking paths true => pickHanded f paths found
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
  | .failed why => match f.job with
    | some j => if f.waits then fail f s!"{j.purpose.text} failed: {Save.oneLine why}" else .same f
    | none => .same f

/-- An answer about the chooser. -/
def chooserDone (s : State) (r : ChooserReply) : Step Part :=
  let f := s.files
  match r with
  | .listed number folder r => withJob f (· == .choosing) fun _ => match f.chooser with
    | none => .same f
    -- The list of a chooser that was closed: the monitor does not know it for this one.
    | some c => if c.number != number then .same f else .same { f with chooser := some (c.listed folder r) }
  | .granted a g => withJob f (· == .granting a) fun j => granted s j a g
  -- As if the user had not answered: the job ends, and with it the chooser that the monitor may still know.
  | .refused a => withJob f (fun | .granting b => a == b | .looking .. => (a matches .dropped _) | _ => false) fun j =>
    let r := fail f s!"cannot {j.purpose.verb}: it was not allowed; nothing was opened or written"
    { r with cmds := r.cmds ++ [.app (.chooser .stop)] }
  | .stopped => .same f

/-- The timer: asks for the answer that is awaited. -/
def tick (f : Part) : Step Part :=
  { part := { f with ticking := false, chooser := f.chooser.map fun c => { c with waited := c.waited + 1 } }
    cmds := if f.waits then [.app (.file .collect)] else [] }

/-- What a message of the area does. -/
def step (m : Msg) (s : State) : Step Part :=
  let f := s.files
  match m with
  | .openDocument => goOn s .openDocument
  | .close => goOn s .close
  | .quit => goOn s .quit
  | .goOn next => goOn s next
  | .dropped paths => drop f paths s.opts.systemFiles s.opts.windows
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
  | .panel n a => panelDone s n a
  | .noPanel => noPanel f
  | .panelLate n => panelOld f n
  | .openedOutside path => openedOutside f path
  | .handedOver n => handedOver s n
  | .tick => tick f

/-- A message of the area. -/
def update (m : Msg) (s : State) : Step Part := watched (step m s)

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

/-- What an answer of the worker does: the facts of a document, the bytes of an attachment, the update of a save. -/
def replied (w : Want) (a : Answer) (s : State) : Step Part :=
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

/-- An answer of the worker. -/
def answer (w : Want) (a : Answer) (s : State) : Step Part := watched (replied w a s)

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

/-- What a key does in a question or in the chooser. -/
def pressed (k : LeanGtk.KeyEvent) (s : State) : Option (Step Part) :=
  match s.files.question, s.files.job, s.files.chooser with
  | some q, _, _ => some (questionKey s q k)
  | none, some j, some c => some (chooserKeys s j c k)
  | _, _, _ => none

/-- **The keys of a question or of the chooser**: asked first, before every other area, and while one is open no
other area gets a key. -/
def key (k : LeanGtk.KeyEvent) (_ : Option LeanGtk.UserActivation) (s : State) : Option (Step Part) :=
  (pressed k s).map watched

/-- What the area listens to. -/
def subscriptions (_ : State) : List (LeanGtk.Sub Gui.Msg) := []

/-- The question or the chooser, over the whole window. -/
def dialog (s : State) : Option (LeanGtk.View Gui.Msg) :=
  match s.files.question, s.files.chooser with
  | some q, _ => some (questionView s q)
  | none, some c => some (chooserView s c)
  | none, none => none

end LeanPdf.Shell.Gui.Files
