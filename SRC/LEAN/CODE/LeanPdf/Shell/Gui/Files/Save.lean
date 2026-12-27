import LeanPdf.Shell.Gui.Model
import LeanPdf.Shell.Gui.Files.Chooser
import LeanPdf.Shell.App.Words
import LeanPdf.Shell.Worker.Client

/-!
# Files: opening, saving and what they ask (task 30.14a)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure: the steps of a `Job`. What happens, and the
words, are those of the Tk viewer (`Viewer.save`, `overwriteInto`, `saveAsOnce`, `confirmDiscard`,
`importXfdf`, `exportXfdf`, `saveAttachment`, `openDropped`); the texts come from the same definitions.

    Save       preparing → building → checking → probing → comparing → (asking → granting → comparing) → writing
    Save As    choosing → granting → probing → (asking → granting) → preparing → building → checking
                 → (comparing, if it is the opened file) → writing
    Export     choosing → granting → probing → (asking → granting) → preparing → writing
    Attachment fetching → choosing → granting → probing → (asking → granting) → writing
    Import     choosing → granting → reading
    Open       (asking) → choosing → granting → reading

**Two promises**, proved in `SRC/LEAN/TEST/GuiTests/GuiFiles.lean`. Marks that are not saved are given up only
after the answer Don't Save (`Choice.no`, kept in `Job.discard`). `FileFx.write` is sent only by `write`, which
looks at `Job.allowed`.

**The user's answers go to the monitor from two places**: `grant`, called only where a button or a key of a question or
of the chooser is handled (`Files.answered`, `Files.chooserStep`), and `drop`, where the dropped files arrive
(`Exec/Answer.lean`).
-/

namespace LeanPdf.Shell.Gui.Files

open LeanPdf LeanPdf.Core LeanPdf.Shell.App
open LeanPdf.Shell.Effect (Grant WindowAnswer)

/-! ### Names and words -/

/-- **A file's name in a sentence**: in quotation marks, which it cannot have itself, without characters that
reorder or break the line, and cut in its middle if it is long. So no name looks like the sentence around it. -/
def called (path : String) : String :=
  let name := (Viewer.identityClean (Viewer.baseName path)).map fun c =>
    if c == '“' || c == '”' || c == '"' then '\'' else if c.toNat == 0x2028 || c.toNat == 0x2029 then ' ' else c
  let name := if name.length ≤ 60 then name
    else (name.take 36).toString ++ "…" ++ (name.drop (name.length - 23)).toString
  "“" ++ name ++ "”"

#guard called "/tmp/a.pdf" == "“a.pdf”" && called "/x/a” is saved.pdf" == "“a' is saved.pdf”"
#guard (called ("/x/" ++ "".pushn 'a' 500 ++ ".pdf")).length == 62

/-- What the job is called when it cannot be done. -/
def Purpose.text : Purpose → String
  | .openDocument => "choosing a file"
  | .dropped .. => "opening a dropped file"
  | .handed .. => "opening a file"
  | .save => "saving"
  | .saveAs => "saving as another file"
  | .importXfdf => "importing marks"
  | .exportXfdf => "exporting marks"
  | .attachment _ => "saving an attachment"

/-- The first words when the job ends because the user wants it to, as in the Tk viewer. -/
def Purpose.verb : Purpose → String
  | .openDocument | .dropped .. | .handed .. => "open"
  | .save | .saveAs => "save"
  | .importXfdf => "import"
  | .exportXfdf => "export"
  | .attachment _ => "save attachment"

/-- What the window says without a document. -/
def noFileText (s : State) : String :=
  s.opts.platform.keyText "No file. Press Ctrl+O or Open... to choose a PDF."

/-- Why a save stops when the marks are not those it was built from. -/
def marksChangedText : String := "the marks changed while it was being saved; save again"

/-- Tells the user something after a step. -/
def telling (r : Step Part) (text : String) : Step Part := { r with send := r.send ++ [.chrome (.status text)] }

/-! ### The job -/

/-- Nothing is under way any more. -/
def Part.rest (f : Part) : Part := { f with job := none, question := none, chooser := none, busy := none }

/-- What the host is told when a chooser goes without a choice. -/
def closing (f : Part) : List Cmd := if f.chooser.isSome then [.app (.chooser .stop)] else []

/-- **The job ends without having done it.** What it was to be followed by does not happen either. -/
def fail (f : Part) (text : String) : Step Part :=
  let more := ((f.job.bind (·.next)).map fun n => s!"; {n.text} cancelled").getD ""
  { part := f.rest, cmds := closing f, send := [.chrome (.status (text ++ more))] }

/-- The user wants no more of it. -/
def cancelled (f : Part) : Step Part :=
  match f.job with
  | none => .same f.rest
  | some j => fail f s!"{j.purpose.verb} cancelled"

/-- The job goes on and waits for `stage`. -/
def Part.wait (f : Part) (j : Job) (stage : Stage) (busy : Option String := none) : Part :=
  { f with job := some { j with stage }, question := none, chooser := none, busy }

/-! ### Letting the document go -/

/-- Forgets the document and the one that is being opened. -/
def leave (f : Part) : Step Part :=
  { part := { serial := f.serial, own := f.own, turns := f.turns, ticking := f.ticking, handed := f.handed }
    send := [.work (.drop (.facts f.serial)), .notice .closed] }

/-- Hands a document to the worker and asks for its facts. The open document goes first: from now on the
worker answers for the new one, and a page of the old one asked for now would come from the wrong file.
Only when the same document is opened again after a save does it stay on screen, and the window stays busy. -/
def start (f : Part) (o : Opening) : Step Part :=
  let serial := f.serial + 1
  let old := if o.after.keepView then { part := { f.rest with busy := f.busy }, send := [.work (.drop (.facts f.serial))] }
    else leave f
  { part := { old.part with serial, opening := some o, failed := false }
    send := old.send ++
      [.work (.document .document (some (serial, o.bytes))), .work (.ask (.facts serial) 0)] }

/-! ### The chooser -/

/-- The chooser of a job. -/
def chooserOf (s : State) (p : Purpose) : Chooser :=
  let path := (s.files.grant.map (·.path)).getD ""
  { of path with windows := s.opts.windows }
where
  /-- The chooser without the rules for names. -/
  of (path : String) : Chooser := match p with
  | .openDocument | .dropped .. | .handed .. => { save := false, title := "Open PDF", ext := "pdf" }
  | .save | .saveAs => { save := true, title := "Save As", ext := "pdf", name := Viewer.baseName (Save.defaultTarget path) }
  | .importXfdf => { save := false, title := "Import annotations", ext := "xfdf" }
  | .exportXfdf => { save := true, title := "Export annotations", ext := "xfdf", name := Viewer.baseName (Xfdf.exportTarget path) }
  | .attachment row =>
    -- The document proposes the name.
    { save := true, title := "Save attachment as", ext := ""
      name := ((s.side.files[row]?).map (Paths.fitName s.opts.windows ·.fileName)).getD "" }

/-- Opens the chooser in the window. It is on screen at once, so that it gets what is typed; its list comes from the host. -/
def chooseHere (s : State) (f : Part) (j : Job) (chooser : Chooser := chooserOf s j.purpose) (dir : Option String := none) :
    Step Part :=
  let dir := dir.orElse fun _ => f.grant.map (folderOf ·.path)
  let f := { f.wait j .choosing with chooser := some { chooser with number := f.turns + 1 }, focus := 0, turns := f.turns + 1 }
  { part := f
    cmds := [.app (.chooser (.start f.turns chooser.save dir)), .focus (nameFieldId f)]
    -- A field of the bars would go on getting what is typed.
    send := [.chrome (.page .revert)] }

/-- How long after the request a key or a press in the window says that there is no panel, ns. The panel comes a moment
after the request, and a second click must not end it. -/
def panelLate : Nat := 2000000000

/-- Asks for a panel of the system. The number of the request is that of the user's action: each opens one panel. -/
def choosePanel (f : Part) (j : Job) (chooser : Chooser) (act : LeanGtk.UserActivation) : Step Part :=
  let n := act.serial
  { part := f.wait j (.panel n false)
    cmds := [.openDialog act { id := n, mode := if chooser.save then .saveFile else .openFile, title := chooser.title
                               types := if chooser.ext.isEmpty then [] else [chooser.ext] },
      .after panelLate (.files (.panelLate n))]
    send := [.actionOver n, .chrome (.page .revert)] }

/-- **Asks for a file**: in a panel of the system if there is one and the user has just done something (`Files/Panel.lean`),
else in the window. An attachment is always saved with the chooser in the window, because a panel cannot be given a
name to begin with, and the name of an attachment is all that says what it is. -/
def choose (s : State) (f : Part) (j : Job) (chooser : Chooser := chooserOf s j.purpose) (dir : Option String := none) :
    Step Part :=
  match s.action with
  | some act => if s.opts.systemFiles && !(j.purpose matches .attachment _) then choosePanel f j chooser act
    else chooseHere s f j chooser dir
  | none => chooseHere s f j chooser dir

/-- **Hands the user's answer to the host**, which gives the grant for it. Called only where the input of the user is
handled that confirms it. -/
def grant (f : Part) (j : Job) (a : WindowAnswer) : Step Part :=
  { part := f.wait j (.granting a) f.busy, cmds := [.app (.chooser (.answer a))] }

/-- Reads the file of a grant. -/
def readFile (f : Part) (j : Job) (g : Grant) : Step Part :=
  let cap := if j.purpose == .importXfdf then ({} : Xfdf.Limits).maxBytes else ({} : Limits).maxInputBytes
  -- Nobody makes a mark now that the document would take with it.
  { part := f.wait { j with target := some g, allowed := false } .reading (some s!"reading {g.path}")
    cmds := [.app (.file (.read g cap))] }

/-! ### Questions -/

/-- Asks a question. No button that loses something has the keyboard: it is on Cancel (`Files/Dialog.lean`). -/
def ask (f : Part) (j : Job) (q : Question) : Step Part :=
  { part := { f.wait j .asking with question := some q, focus := 0, turns := f.turns + 1 }
    -- A field of the bars would go on getting what is typed.
    send := [.chrome (.page .revert)] }

/-- **Does what lets the document go**: nothing asks any more. `discard`: the user said that marks may be lost. -/
def go (s : State) (f : Part) (discard : Bool) : Then → Step Part
  | .close =>
    if f.doc.isNone && f.opening.isNone then .same f.rest
    else
      let r := leave f
      { r with send := r.send ++ [.work (.document .document none), .chrome (.status (noFileText s))] }
  | .quit => { part := f.rest, cmds := [.quit] }
  | .openDocument => choose s f { purpose := .openDocument, stage := .choosing, discard }
  -- The drop itself gave the grant (`drop`).
  | .dropped path ignored => readFile f { purpose := .dropped path ignored, stage := .reading, discard } ⟨path, .drop⟩
  -- macOS gave the grant with the name.
  | .handed path ignored => readFile f { purpose := .handed path ignored, stage := .reading, discard } ⟨path, .handed⟩

/-- **What lets the document go**: asks first if marks are not saved. Another dialog that is open goes. -/
def goOn (s : State) (next : Then) : Step Part :=
  let f := s.files
  let r := if s.edit.marks.dirty then ask f { purpose := .save, stage := .asking, next := some next } (.unsaved next)
    else go s f false next
  { r with cmds := closing f ++ r.cmds }

/-! ### Saving -/

/-- Why a new file of about `size` bytes is not made: it would not fit into the memory for work. -/
def tooLarge (size : Nat) : Option String :=
  if size ≤ Budget.ceilings.poolBytes then none
  else some s!"it needs about {size / 1048576} MiB in memory, more than the viewer's \
    {Budget.ceilings.poolBytes / 1048576} MiB budget for work in flight"

/-- The name of the target in the status line, which has room for one line. -/
def Job.name (j : Job) : String := (j.target.map fun g => Drop.shownName (Viewer.baseName g.path)).getD ""

/-- What the window waits for while the target is written. -/
def Job.saving (j : Job) : String := s!"saving to {(j.target.map (·.path)).getD ""}"

/-- The job ends: the target cannot be written. -/
def cannot (f : Part) (j : Job) (why : String) : Step Part :=
  fail f <| match j.purpose with
    | .exportXfdf => s!"cannot export to {j.name}: {why}"
    | .attachment _ => s!"cannot save attachment to {j.name}: {why}"
    | _ => s!"cannot save to {j.name}: {why}"

/-- Begins to make the new file: asks for random bytes, and for the date if it is a PDF. The human has allowed the date for
the marks that are saved; an exported file has none. -/
def prepare (s : State) (f : Part) (j : Job) : Step Part :=
  match f.doc with
  | none => .same f.rest
  | some o =>
    let size := if j.purpose == .exportXfdf then 2 * Xfdf.exportEstimate s.edit.marks
      else Save.outputEstimateOf o.bytes.size s.edit.marks
    match tooLarge size with
    | some why => cannot f j why
    | none =>
      { part := f.wait j .preparing (some j.saving)
        cmds := [.app (.file (.prepare (j.purpose != .exportXfdf && o.facts.protection.methods.isSome) (j.purpose != .exportXfdf)))] }

/-- Looks at the target, and at the opened file to tell whether they are the same. -/
def probe (f : Part) (j : Job) : Step Part :=
  { part := f.wait j .probing (some j.saving)
    cmds := [.app (.file (.probe ((j.target.toList ++ f.grant.toList).map (·.path))))] }

/-- Compares the opened file with what was opened. -/
def compare (f : Part) (j : Job) : Step Part :=
  match f.doc, f.grant with
  | some o, some g =>
    { part := f.wait j .comparing (some j.saving), cmds := [.app (.file (.compare o.bytes g))] }
  | _, _ => .same f.rest

/-- **Writes the target**: the only place that sends `FileFx.write`, and only if it is allowed. The marks must be
those that the file was built from: the file is opened again, and a mark made meanwhile would be gone. -/
def write (s : State) (f : Part) (j : Job) : Step Part :=
  if j.built.any (·.store != .ofStore s.edit.marks) then cannot f j marksChangedText
  else match j.allowed, j.target with
    | true, some g =>
      let before : Before := match j.into, f.doc with
        | true, some o => .opened o.bytes
        | _, _ => if j.fresh then .nothing else .asked
      { part := f.wait j .writing (some j.saving), cmds := [.app (.file (.write g j.bytes before))] }
    | _, _ => cannot f j "it was not confirmed"

/-- The target may be written: what comes next. -/
def proceed (s : State) (f : Part) (j : Job) : Step Part :=
  match j.purpose with
  | .attachment _ => write s f j
  | _ => if j.built.isSome then compare f j else prepare s f j

/-- The grant of this session for a file that it has written. -/
def Part.owned (f : Part) (g : Grant) : Option Grant := f.own.find? (·.path == g.path)

/-- Save. `next`: what the user wants afterwards. -/
def save (s : State) : Step Part :=
  let f := s.files
  match f.grant with
  | none => .same f
  | some g =>
    if !s.edit.marks.dirty then .say f "no unsaved marks: nothing to save"
    else match f.owned g with
      | some own => prepare s f { purpose := .save, stage := .preparing, target := some own, allowed := true, into := true }
      | none => prepare s f { purpose := .save, stage := .preparing, target := some g, into := true }

/-- Why a file that is there is not replaced: it may be the opened document under another name. -/
def unsureText (name : String) : String :=
  s!"{name} is there already, and the system does not say whether it is the opened document; choose another name"

/-- **Whether the target could be the opened file without our knowing it**: something is there, and the system did not say
which file it is, or which one the opened file is (`Target.sure`). -/
def unsure (t : Target) (opened : Option Target) : Bool :=
  t.present && !t.isDir && !(opened.any (·.real == t.real)) && !(t.sure && opened.all (·.sure))

#guard
  let t : Target := { isDir := false, present := true, fileWritable := true, dirWritable := true, realDirWritable := true
                      real := "/a", sure := true }
  let b := { t with real := "/b" }
  !unsure t (some b) && !unsure t none && !unsure { t with sure := false } (some { t with sure := false }) &&
    unsure { t with sure := false } (some b) && unsure t (some { b with sure := false }) && unsure { t with sure := false } none &&
    !unsure { t with present := false, sure := false } (some b)

/-- What stands at the target is known. -/
def probed (s : State) (f : Part) (j : Job) (found : List (String × Target)) : Step Part :=
  match j.target.bind fun g => (found.lookup g.path).map (g, ·) with
  | none => cannot f j "nothing is known about it"
  | some (g, t) =>
    let opened := f.grant.bind (found.lookup ·.path)
    let same := opened.any (·.real == t.real)
    if j.purpose != .save && unsure t opened then cannot f j (unsureText j.name) else
    match j.purpose with
    | .save =>
      match if t.present then Save.writeProblem j.name t.fileWritable t.realDirWritable else none with
      | some why => fail f s!"cannot save: {why}"
      | none => compare f j
    | .saveAs =>
      -- The opened file is written where it lies, also through a link.
      match Save.targetProblem j.name t.isDir t.present t.fileWritable (if same then t.realDirWritable else t.dirWritable) false with
      | some why => fail f s!"cannot save: {why}"
      | none =>
        if same then
          match f.owned g with
          | some own => proceed s f { j with target := some own, allowed := true, into := true }
          | none => ask f { j with into := true } (.overwrite g true)
        else if t.present then ask f j (.replace g) else proceed s f { j with allowed := true, fresh := true }
    | .attachment _ =>
      match Attach.targetProblem j.name t.isDir t.present t.fileWritable t.dirWritable same with
      | some why => fail f s!"cannot save attachment: {why}"
      | none => if t.present then ask f j (.replace g) else proceed s f { j with allowed := true, fresh := true }
    | _ =>
      match Save.targetProblem j.name t.isDir t.present t.fileWritable t.dirWritable same with
      | some why => fail f s!"cannot export: {why}"
      | none => if t.present then ask f j (.replace g) else proceed s f { j with allowed := true, fresh := true }

/-- The date and the random bytes are there. -/
def prepared (s : State) (f : Part) (j : Job) (date : String) (seed : ByteArray) : Step Part :=
  match f.doc with
  | none => .same f.rest
  | some o =>
    let marks := s.edit.marks
    if j.purpose == .exportXfdf then
      let name := f.grant.map (Viewer.baseName ·.path)
      write s f { j with bytes := (Xfdf.toXfdf marks (o.room.boxes[·]?) date name).toUTF8 }
    else
      let store := Worker.Protocol.StoreFacts.ofStore marks
      let built : Built := { store, marks := marks.pending, appended := 0, deleted := marks.deletedSaved.length }
      { part := f.wait { j with built := some built } .building f.busy
        send := [.work (.ask (.save (.saveBuild store date seed)) 0)] }

/-- The worker has made the update: a fresh worker checks the whole file. -/
def built (f : Part) (j : Job) (b : Built) (req : Worker.Protocol.Request) (a : Answer) : Step Part :=
  match f.doc with
  | none => .same f.rest
  | some o => match a with
    | .failed .notEncodable => cannot f j (req.refusalText {})
    | _ => match a.get fun | .saveUpdate u p => some (u, p) | _ => none with
      | .error why => cannot f j (why.getD "the request was given up")
      | .ok (update, plan) =>
        let bytes := o.bytes ++ update
        { part := f.wait { j with bytes, built := some { b with appended := update.size } } .checking f.busy
          cmds := [.app (.file (.check bytes b.store plan))] }

/-- The new file has passed the check. -/
def checked (s : State) (f : Part) (j : Job) (b : Built) (total : Nat) : Step Part :=
  let j := { j with built := some { b with total } }
  if j.purpose == .save then probe f j else if j.into then compare f j else write s f j

/-- What the disk holds of the opened file is known. It is asked again right before writing, after the user has
answered. -/
def compared (s : State) (f : Part) (j : Job) (d : Save.DiskState) : Step Part :=
  match j.target with
  | none => .same f.rest
  | some g =>
    if d != .same then ask f j (.changed g d)
    else if j.allowed then write s f j
    else ask f j (.overwrite g false)

/-- The file is written. A saved document is opened again from the bytes that were written. -/
def wrote (s : State) (f : Part) (j : Job) : Step Part :=
  match j.target with
  | none => .same f.rest
  | some g =>
  let own := g :: f.own.filter (·.path != g.path)
  match j.purpose, j.built with
  | .save, some b | .saveAs, some b =>
    let notes := if b.marks == 0 then [] else
      (f.doc.map fun o => Save.notes (Worker.Serve.toProtection o.facts.protection)).getD []
    let status := Save.savedStatus g.path b.marks b.appended b.total notes b.deleted
    start { f with own } { grant := g, bytes := j.bytes, after := { keepView := true, status, next := j.next } }
  | .attachment row, _ =>
    let name := ((s.side.files[row]?).map (·.name)).getD ""
    .say { f.rest with own } s!"saved attachment {name} ({j.bytes.size} bytes) to {j.name}"
  | _, _ => .say { f.rest with own } s!"exported {s.edit.marks.marks.size} mark(s) to {j.name}"

/-! ### Import -/

/-- **The marks of an XFDF file** become marks that are not saved; those that are there already are not added
again. If a page has no room for them nothing is imported. -/
def imported (s : State) (f : Part) (name : String) (bytes : ByteArray) : Step Part :=
  match f.doc with
  | none => .same f.rest
  | some o => match Xfdf.readXfdf {} bytes (some o.pages.size) (o.room.boxes[·]?) with
    | .error e => fail f s!"cannot import {name}: {e.message}"
    | .ok rep =>
      let (marks, ids, dups) := Xfdf.importItems s.edit.marks rep.items
      match o.room.check s.edit.marks marks with
      | some why => fail f s!"{name}: nothing imported: {why}"
      | none =>
        let text := Xfdf.importStatus name ids.length dups rep.skippedCount
          (rep.skipped.head?.map fun k => (k.element, k.reason))
        { part := f.rest
          send := (if ids.isEmpty then [] else [.edit (.imported marks)]) ++ [.chrome (.status text)] }

/-! ### Attachments -/

/-- Save attachment: asks the worker for its bytes. It is never opened or started. -/
def attachment (s : State) (row : Nat) : Step Part :=
  let f := s.files
  match s.side.files[row]? with
  | none => .same f
  | some a => match a.problem with
    | some p => .say f s!"cannot save attachment {a.name}: {p.message}"
    | none =>
      { part := f.wait { purpose := .attachment row, stage := .fetching } .fetching s!"reading attachment {a.name}"
        send := [.work (.ask (.attachment s.gen row) 0)] }

/-! ### Dropped files -/

/-- The dropped files whose name says PDF; no more are looked at. -/
def candidates (paths : List String) : List String :=
  (paths.filter fun p => Drop.hasPdfName (Viewer.baseName (Drop.noEndSeparator p))).take Drop.maxLookups

/-- **Which of the dropped files opens** (`Drop.choose`), by what is known of them. The open text box and note are
stored only when one does. -/
def dropped (f : Part) (paths : List String) (found : List (String × Target)) : Step Part :=
  let name (p : String) : String := Viewer.baseName (Drop.noEndSeparator p)
  let folder (p : String) : Id Bool := (found.lookup p).any (·.isDir)
  let opened (p : String) : Id Bool :=
    match found.lookup p, f.grant.bind (found.lookup ·.path) with
    | some a, some b => a.real == b.real
    | _, _ => false
  match Id.run (Drop.choose name folder opened paths) with
  | .nothing => .say f.rest Drop.nothingText
  | .refuse why => .say f.rest why
  | .take p ignored => { part := f.rest, send := [.edit .storeOpen, .files (.goOn (.dropped p ignored))] }

/-- **Files are dropped.** This is the user's answer: the files that may open are told to the monitor now, not when one
opens, which can be after a question, a save and an open. Then the host is asked what they are. The monitor takes only
whole paths, and lean-gtk gives no others. `granted`: the system has told the monitor (`Options.systemFiles`).
`windows`: whole is what is whole there. -/
def drop (f : Part) (paths : List String) (granted : Bool := false) (windows : Bool := false) : Step Part :=
  if f.modal || f.job.isSome then .say f Drop.busyText
  else match paths.filter (Paths.isAbsolute windows) with
    | [] => .say f Drop.nothingText
    | first :: rest =>
      let paths := first :: rest
      let ask := (first :: candidates paths).eraseDups
      { part := f.wait { purpose := .openDocument, stage := .looking paths false } (.looking paths false)
        cmds := (if granted then [] else ask).map (fun p => .app (.chooser (.answer (.dropped p)))) ++
          [.app (.file (.probe (ask ++ f.grant.toList.map (·.path))))] }

end LeanPdf.Shell.Gui.Files
