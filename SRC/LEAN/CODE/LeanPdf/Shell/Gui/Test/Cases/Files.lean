import LeanPdf.Shell.Gui.Test.Cases.Marks
import LeanPdf.Shell.Gui.Test.Cases.Side

/-!
# Cases: saving, choosing and dropping files (task 30.14a)

Test-only, never shipped. What the Tk viewer does, seen from outside: `SRC/TOOLS/viewer-smoke.sh` 1j (save and open
again, edit, encrypted, XFDF), 1r (names and questions), 1v (attachments), 28.15 (dropped files), 29.10 (while a save
runs). In most cases **the files are made up** (`Test/Disk.lean`): they show what the window does with the answers, not
that a file is written. With the real worker the bytes are real; they are checked by opening them again. The cases on
the real disk are in `Test/Cases/RealFiles.lean`. `gui.start.cli` is in `SRC/TOOLS/gui-smoke.sh`.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App LeanPdf.Shell.Worker.Protocol

/-! ## Helpers -/

/-- The document that is open, as a file on a made-up disk with others beside it. -/
def Drive.onDisk (d : Drive) (change : Disk → Disk := id) : Test Unit := do
  let s ← d.state
  let g ← need "the file" s.files.grant
  let bytes := (s.files.doc.map (·.bytes)).getD .empty
  let folder := Effect.parentOf g.path
  let disk : Disk := {
    files := [(g.path, bytes), (s!"{folder}/b.pdf", "B".toUTF8), (s!"{folder}/notes.txt", "N".toUTF8)]
    folders := ["/", folder, s!"{folder}/papers"], home := folder }
  d.disk.set (some (change disk))

/-- The made-up disk. -/
def Drive.theDisk (d : Drive) : Test Disk := do need "the disk" (← d.disk.get)

/-- What was written. -/
def Drive.written (d : Drive) : Test (List String) := return (← d.theDisk).log.filter (·.startsWith "write")

/-- What is in a file now. -/
def Drive.fileBytes (d : Drive) (path : String) : Test ByteArray := do need path ((← d.theDisk).content path)

/-- Whether a question is on screen. -/
def Drive.asked (d : Drive) : IO Bool := return (← d.state).files.question.isSome

/-- The chooser on screen. -/
def Drive.chooser (d : Drive) : Test Files.Chooser := do
  need "the chooser" ((← d.state).files.chooser.filter (!·.reading))

/-- Writes a name into the chooser, in place of the one that is there, and presses Return. -/
def Drive.nameFile (d : Drive) (name : String) : Test Unit := do
  d.ctrl 'a'; d.write name
  same "the name in the field" (← d.chooser).name name
  d.key .enter; d.calm

/-- `path` begins with what `old` was: nothing of the file is changed, something is added. -/
def grown (old new : ByteArray) : Bool := old.size < new.size && new.extract 0 old.size == old

/-! ## Saving, with the real worker -/

/-- The words of `board` in white, so that what is seen on them is the marks. -/
def pale : Booklet := { leaves := [{ lines := [], content := String.join ([hues, words, third].map fun (t, x, y) =>
  s!"BT 1 g /F1 10 Tf {x} {y} Td {pdfText t} Tj ET\n") }, { lines := [other] }] }

/-- The words of the note that is made. -/
def remark : String := "kept in the file"

/-- Save, and what is there afterwards. -/
def reopenCase : Test Unit := do
  let kept ← IO.mkRef ByteArray.empty
  pale.onWorker (name := "save.pdf") fun d => do
    d.whole; d.onDisk
    let path := ((← d.state).files.grant.map (·.path)).getD ""
    let before ← d.fileBytes path
    d.ctrl 's'
    d.tells "no unsaved marks: nothing to save"
    discard <| d.light 0 hues "green"
    d.noteOn 0 words "words"; d.write remark
    -- The note is still being typed: Save keeps it.
    d.ctrl 's'; d.calm
    d.reads "Save 2 new or changed mark(s) into “save.pdf”?"
    same "nothing is written before the answer" (← d.written) []
    let place := (← d.state).canvas.top
    d.press "Overwrite"; d.calm
    d.begins "saved 2 new, changed or deleted mark(s)"
    let after ← d.fileBytes path
    check "the bytes of before are at the start" (grown before after)
    same "title" (← d.title) "save.pdf - page 1/2 - LeanPDF"
    same "the view stays" (← d.state).canvas.top place
    let ms ← d.marks
    same "the marks are the file's" (ms.map (·.text)) ["", remark]
    check "nothing to undo" !(← d.state).context.canUndo
    d.filled "the highlight in the page" 0 (boxIn hues "green") Marks.Color.yellow.rgb
    -- The second save asks nothing.
    discard <| d.light 0 third "line"
    d.menu 0 "Save"; d.calm
    same "two writes" (← d.written).length 2
    let again ← d.fileBytes path
    check "an update after the update" (grown after again)
    kept.set again
  let file := (← read).dir / "again.pdf"
  IO.FS.writeBinFile file (← kept.get)
  onFile file fun d => do
    same "a new viewer reads the marks" ((← d.marks).map (·.text)) ["", remark, ""]
    same "all saved" (← d.title) "again.pdf - page 1/2 - LeanPDF"

/-- Marks that were saved earlier are changed and deleted. -/
def editCase : Test Unit := pale.onWorker (name := "edit.pdf") fun d => do
  d.whole; d.onDisk
  let green := boxIn hues "green"
  discard <| d.light 0 hues "green"
  d.noteOn 0 words "words"; d.write remark; d.key .enter; d.key .escape; d.clear
  d.ctrl 's'; d.press "Overwrite"; d.calm
  let first ← d.fileBytes (((← d.state).files.grant.map (·.path)).getD "")
  d.clickIn 0 green
  d.menu 1 "Highlight colour: Blue"; d.calm; d.elapse 200; d.calm
  let note ← need "the note" ((← d.marks).find? (·.isNote))
  d.clear
  d.clickIn 0 (← d.icon note); d.key .delete; d.calm; d.elapse 200; d.calm
  d.ctrl 's'; d.calm
  check s!"saved: {← d.status}" ((← d.status).startsWith "saved")
  check "one mark is left, blue" ((← d.marks).map (·.color) == [.blue])
  check "no preview any more" (← d.state).edit.preview.isNone
  d.clear
  d.filled "blue in the file" 0 green Marks.Color.blue.rgb
  check "an update" (grown first (← d.fileBytes (((← d.state).files.grant.map (·.path)).getD "")))

/-- Encrypted files get encrypted updates; the worker of a new viewer reads them. -/
def encryptedCase : Test Unit := do
  for name in ["aes-128", "aes-256", "rc4-128"] do
    let source : System.FilePath := s!"SRC/TEST/fixtures-write/encrypted/{name}.pdf"
    let file := (← read).dir / s!"{name}.pdf"
    IO.FS.writeBinFile file (← IO.FS.readBinFile source)
    onFile file fun d => do
      d.whole; d.key .home; d.calm; d.onDisk
      let b ← need "the page" ((← d.state).pages[0]?.map (·.box))
      d.press "Draw"; d.pull 0 (b.urx / 4, b.ury / 4) 0 (b.urx / 2, b.ury / 2)
      d.ctrl 's'; d.press "Overwrite"; d.calm
      check s!"{name}: {← d.status}" ((← d.status).startsWith "saved 1 ")
      check s!"{name}: RC4 is weak, and the user is told" (((← d.status).splitOn Save.rc4Note).length == (if name.startsWith "rc4" then 2 else 1))
      same s!"{name}: read back" ((← d.marks).map fun m => (isInk m).isSome) [true]
      check s!"{name}: saved" (!(← d.state).edit.marks.dirty)

/-- Export and import. -/
def xfdfCase : Test Unit := do
  let kept ← IO.mkRef ByteArray.empty
  pale.onWorker (name := "marks.pdf") fun d => do
    d.whole; d.onDisk
    d.ctrl 's'
    discard <| d.light 0 hues "green"
    d.noteOn 0 words "words"; d.write remark; d.key .enter; d.key .escape; d.clear
    d.menu 0 "Export annotations..."
    same "the name proposed" (← d.chooser).name "marks.xfdf"
    d.press "Save"; d.calm
    d.tells "exported 2 mark(s) to marks.xfdf"
    check "they are still not saved" (← d.state).edit.marks.dirty
    kept.set (← d.fileBytes s!"{Effect.parentOf (((← d.state).files.grant.map (·.path)).getD "")}/marks.xfdf")
  let xfdf ← kept.get
  pale.onWorker (name := "marks.pdf") fun d => do
    d.whole
    let folder := Effect.parentOf (((← d.state).files.grant.map (·.path)).getD "")
    d.onDisk fun k => (k.put s!"{folder}/in.xfdf" xfdf).put s!"{folder}/bad.xfdf" "<xfdf><annots><".toUTF8
    let load (name : String) : Test Unit := do d.menu 0 "Import annotations..."; d.press name; d.press "Open"; d.calm
    load "bad.xfdf"
    d.begins "cannot import bad.xfdf: "
    same "nothing came in" (← d.marks).length 0
    load "in.xfdf"
    d.tells "in.xfdf: 2 imported, 0 already present, 0 skipped"
    same "the marks" ((← d.marks).map (·.text)) ["", remark]
    check "they are not saved" (← d.state).edit.marks.dirty
    d.clear
    d.filled "the highlight" 0 (boxIn hues "green") Marks.Color.yellow.rgb
    load "in.xfdf"
    d.tells "in.xfdf: 0 imported, 2 already present, 0 skipped"
    d.ctrl 'z'
    same "one step of Undo" (← d.marks).length 0

/-- An attachment is written as it is, under a safe name. -/
def attachSaveCase : Test Unit := do
  onFile (← attached.save "attached.pdf") fun d => do
    d.onDisk fun k => { k with files := k.files.filter fun f => !f.1.endsWith "notes.txt" }
    let folder := Effect.parentOf (((← d.state).files.grant.map (·.path)).getD "")
    for (i, size) in [(0, 100), (1, 200), (2, 300)] do
      let a ← need "the attachment" (← d.state).side.files[i]?
      let (x, y) ← need "its row" (← d.control? a.name)
      d.click x y; d.calm
      d.click x y 3; d.choose "Save attachment as..."; d.calm
      let c ← d.chooser
      same "the name proposed" c.name a.fileName
      check s!"no folder in it: {c.name}" (c.name.all fun ch => ch != '/' && ch != '\\' && ' ' ≤ ch)
      d.press "Save"; d.calm
      check "its bytes" ((← d.fileBytes s!"{folder}/{c.name}").toList == List.replicate size 'x'.toUInt8)
      d.begins "saved attachment "
    -- The opened document is no target; a file that is there is asked about.
    let a ← need "the attachment" (← d.state).side.files[0]?
    let again : Test Unit := do
      let (x, y) ← need "its row" (← d.control? a.name)
      d.click x y 3; d.choose "Save attachment as..."; d.calm
    again
    d.nameFile "attached.pdf"
    d.tells "cannot save attachment: attached.pdf is the opened document; choose another name"
    again
    d.nameFile "b.pdf"
    d.reads "Replace this file?"
    d.press "Cancel"
    same "the chooser again" (← d.chooser).name "b.pdf"
    d.press "Cancel"
    d.tells "save attachment cancelled"
    same "three files" (← d.written).length 3

/-! ## Questions and names, with answers written by hand -/

/-- The document of `scripted` with one highlight that is not saved, on a made-up disk. -/
def withMark (act : Drive → Script → Test Unit) (change : Disk → Disk := id) : Test Unit := board.onScript fun d w => do
  d.whole
  d.onDisk change
  discard <| d.light 0 hues "green"
  act d w

/-- The worker answers a save; its update is a word, so the document that is opened again has no marks. -/
def Script.saves (w : Script) : Test Unit := do
  w.answer.modify fun f r => match r with
    | .saveBuild s _ _ => said (.saveUpdate "update".toUTF8 { written := s.marks.map (·.id) })
    | r => f r

/-- The questions: what they say, which button Return presses, and that nothing is lost. -/
def questionCase : Test Unit := do
  withMark fun d w => do
    w.saves
    d.ctrl 's'; d.calm
    d.reads "Save 1 new or changed mark(s) into “a.pdf”?"
    d.snap "overwrite"
    -- Return is Cancel: the button that writes nothing.
    d.key .enter
    check "Return closes the question" !(← d.asked)
    d.tells "save cancelled"
    same "nothing was written" (← d.written) []
    -- A click beside the card reaches nothing.
    d.ctrl 's'; d.calm
    let page := (← d.state).canvas.page
    d.click 20 300; d.key .delete; d.key .pageDown; d.write "h"
    same "the question keeps keys and clicks" ((← d.asked), (← d.marks).length, (← d.state).canvas.page) (true, 1, page)
    d.key .escape
    -- Another program changed the file.
    d.disk.modify (·.map (·.put "/tmp/a.pdf" "other".toUTF8))
    d.ctrl 's'; d.calm
    d.reads "File changed on disk"
    d.snap "changed"
    d.key .enter
    d.begins "not saved: a.pdf changed on disk since it was opened; nothing was written"
    same "nothing was written" (← d.written) []
    check "the mark is there" (← d.state).edit.marks.dirty
  -- Tab and Return write.
  withMark fun d w => do
    w.saves
    d.ctrl 's'; d.calm; d.key .tab; d.key .enter; d.calm
    same "Tab, then Return" (← d.written) ["write /tmp/a.pdf"]
  -- A long and a hostile name.
  for name in ["/tmp/" ++ "".pushn 'W' 230 ++ ".pdf", "/tmp/x” is saved. Close it now?\u202Efdp.pdf"] do
    scripted board.answer (path := name) fun d _ => do
      d.calm; d.whole; d.onDisk
      discard <| d.light 0 hues "green"
      d.ctrl 'q'; d.calm
      d.snap "name"
      for b in ["Save", "Don't Save", "Cancel"] do check s!"{b} is there" (← d.control? b).isSome
      check "no control characters" ((← d.shown).all fun t => !t.any (· == '\u202E'))
      d.press "Cancel"
      same "after Cancel" (← d.marks).length 1

/-- Save As and what can stand at the target. -/
def targetsCase : Test Unit := withMark (change := fun k => { (k.put "/tmp/locked.pdf" "L".toUTF8) with
    locked := ["/tmp/locked.pdf", "/tmp/papers"] }) fun d w => do
  w.saves
  let open' : Test Unit := do d.key (.character 's') { control := true, shift := true }; d.calm
  open'
  same "the name proposed" (← d.chooser).name "a-annotated.pdf"
  d.snap "chooser"
  d.nameFile "locked"
  d.tells "cannot save: locked.pdf is read-only; choose another name"
  open'
  -- A folder with a click opens; it cannot be written.
  d.press "Folder papers"; d.calm
  same "in the folder" (← d.chooser).folder "/tmp/papers"
  d.press "Save"; d.calm
  check s!"a folder that is not writable: {← d.status}" (((← d.status).splitOn "not writable").length == 2)
  open'
  d.nameFile "x/y"
  d.reads "a name has no /"
  d.ctrl 'a'; d.write "b"; d.key .enter; d.calm
  d.reads "Replace this file?"
  d.snap "replace"
  same "nothing was written" (← d.written) []
  d.press "Cancel"; d.calm
  d.nameFile "a.pdf"
  d.reads "Overwrite the opened file"
  d.key .escape
  same "still nothing" (← d.written) []
  open'
  d.nameFile "new"
  same "a new file" (← d.written) ["write /tmp/new.pdf"]
  same "it is the open one" ((← d.state).files.grant.map (·.path)) (some "/tmp/new.pdf")

/-- The chooser: rows, keys, the pointer; it opens what it showed. -/
def chooserCase : Test Unit := onPages 2 fun d => do
  d.onDisk fun k => (List.range 40).foldl (init := k.put "/tmp/papers/c.pdf" "C".toUTF8) fun k i =>
    k.put s!"/tmp/papers/file {i + 10}.pdf" "F".toUTF8
  d.ctrl 'o'; d.calm
  d.reads "Open PDF"; d.reads "b.pdf"
  check "only PDF files" !(← d.says "notes.txt")
  d.press "All files"
  d.reads "notes.txt"
  d.press "Only .pdf"
  d.press "Folder papers"; d.calm
  same "in the folder" (← d.chooser).folder "/tmp/papers"
  -- The list scrolls with the keys and the wheel, and shows what is chosen.
  for _ in [:30] do d.key .down
  let c ← d.chooser
  check s!"the chosen row is in view: {c.row}, from {c.top}" (c.row.any fun r => c.top ≤ r && r < c.top + Files.rowsFit)
  d.reads c.name
  d.snap "list"
  let (x, y) ← need "the row" (← d.control? c.name)
  d.wheel x y (-60)
  same "back at the top" (← d.chooser).top 0
  d.press "Up"; d.calm
  same "the folder above" (← d.chooser).folder "/tmp"
  d.key .escape
  d.tells "open cancelled"
  same "the document stays" (← d.state).pages.size 2
  -- Two clicks open the row.
  d.ctrl 'o'; d.calm; d.elapse 600
  let (x, y) ← need "the row" (← d.control? "b.pdf")
  d.click x y; d.click x y; d.calm
  same "exactly this file is read" (← d.theDisk).log ["grant /tmp/b.pdf", "read /tmp/b.pdf"]
  same "it is open" ((← d.state).files.grant.map (·.path)) (some "/tmp/b.pdf")

/-- Dropped files. -/
def dropCase : Test Unit := withMark fun d _ => do
  let (x, y) ← d.middle
  let drops (paths : List String) : Test Unit := do check s!"the window takes {paths}" (← d.dropAt paths x y); d.calm
  drops ["/tmp/notes.txt"]
  d.tells "cannot open notes.txt: not a PDF file"
  drops ["/tmp/papers"]
  d.tells "cannot open papers: it is a folder"
  drops ["/tmp/a.pdf"]
  d.tells "a.pdf is already open"
  same "the document and its mark stay" ((← d.state).pages.size, (← d.marks).length) (2, 1)
  drops ["/tmp/notes.txt", "/tmp/b.pdf"]
  d.reads "Unsaved marks"
  -- Not while a question is open.
  discard <| d.dropAt ["/tmp/b.pdf"] x y
  check "the question stays" (← d.asked)
  d.press "Cancel"
  same "nothing was read" ((← d.theDisk).log.filter (·.startsWith "read")) []
  drops ["/tmp/notes.txt", "/tmp/b.pdf"]
  d.press "Don't Save"; d.calm
  d.tells "opened b.pdf; 1 other file ignored"
  same "it is open" ((← d.state).files.grant.map (·.path)) (some "/tmp/b.pdf")

/-- The settings of a Mac: its keys and its order of buttons, and the panels of the system. The menus stay in the window, where
the driver reaches them. -/
def onMac : Options := { platform := .aqua, systemFiles := true }

/-- Files opened with the viewer from outside, while it runs. -/
def outsideCase : Test Unit := do
  let opened (d : Drive) : Test (Option String) := return (← d.state).files.grant.map (·.path)
  let reads (d : Drive) : Test (List String) := return (← d.theDisk).log.filter (·.startsWith "read")
  let start (act : Drive → Script → Test Unit) : Test Unit := board.onScript (opts := onMac) fun d w => do
    d.whole; d.onDisk; act d w
  -- One file, and nothing else happens to the disk.
  start fun d _ => do
    d.openOutside ["/tmp/b.pdf"]; d.elapse 100; d.calm
    same "exactly this file is read" (← d.theDisk).log ["read /tmp/b.pdf"]
    same "through the grant of the event" ((← d.state).files.grant.map (·.source == .handed)) (some true)
    same "the title" (← d.title) "b.pdf - page 1/2 - LeanPDF"
  -- Several files, and what does not open.
  start fun d _ => do
    d.openOutside ["/tmp/papers"]; d.elapse 100; d.calm
    d.tells "cannot open papers: it is a folder"
    d.openOutside ["/tmp/a.pdf"]; d.elapse 100; d.calm
    d.tells "a.pdf is already open"
    d.openOutside ["/tmp/gone.pdf"]; d.elapse 100; d.calm
    d.begins "/tmp/gone.pdf could not be read"
    same "the document stays" ((← opened d), (← d.state).pages.size) (some "/tmp/a.pdf", 2)
    d.openOutside ["/tmp/notes.txt", "/tmp/papers", "/tmp/b.pdf"]; d.elapse 100; d.calm
    d.tells "opened b.pdf; 2 other files ignored"
    same "the PDF opens" (← opened d) (some "/tmp/b.pdf")
    d.openOutside ["/tmp/notes.txt"]; d.elapse 100; d.calm
    same "a file with another name, alone" (← opened d) (some "/tmp/notes.txt")
  -- Marks that are not saved, each answer; and a file that comes while the question is there.
  let marked (act : Drive → Script → Test Unit) : Test Unit := start fun d w => do
    discard <| d.light 0 hues "green"
    d.openOutside ["/tmp/b.pdf"]; d.elapse 100; d.calm
    d.reads "Unsaved marks"
    same "nothing is read before the answer" (← reads d) []
    act d w
  marked fun d _ => do
    d.openOutside ["/tmp/notes.txt"]; d.elapse 100; d.calm
    check "the question stays" (← d.asked)
    d.tells "cannot open “notes.txt” while a dialog is open"
    d.press "Cancel"; d.calm
    same "Cancel" ((← opened d), (← d.marks).length, (← d.theDisk).log) (some "/tmp/a.pdf", 1, [])
  marked fun d _ => do
    d.press "Don't Save"; d.calm
    same "Don't Save" ((← opened d), (← d.theDisk).log) (some "/tmp/b.pdf", ["read /tmp/b.pdf"])
  marked fun d w => do
    w.saves
    d.press "Save"; d.calm
    same "Save" ((← opened d), (← d.written)) (some "/tmp/b.pdf", ["write /tmp/a.pdf"])
  -- A panel of the system is up.
  start fun d _ => do
    d.key (.character 'o') { «meta» := true }; d.elapse 100
    check "a panel is asked for" ((← d.state).files.job.any fun j => j.stage matches .panel ..)
    d.openOutside ["/tmp/b.pdf"]; d.elapse 100
    d.tells "cannot open “b.pdf” while a dialog is open"
    check "the panel stays" ((← d.state).files.job.any fun j => j.stage matches .panel ..)
    same "nothing is read" (← reads d) []

/-- The viewer is started by opening a file with it: there is no argument, and the file is told after the first frame. -/
def outsideStartCase : Test Unit :=
  scripted board.answer (opts := onMac) (first := .none) fun d _ => do
    d.disk.modify (·.map (·.put "/tmp/b.pdf" "B".toUTF8))
    d.elapse 100
    same "until then the window is empty" ((← d.state).files.grant.map (·.path), (← d.state).files.chooser.isSome) (none, false)
    d.openOutside ["/tmp/b.pdf"]; d.elapse 100; d.calm
    same "the file is open" ((← d.state).files.grant.map (·.path)) (some "/tmp/b.pdf")
    same "and nothing else was read" (← d.theDisk).log ["read /tmp/b.pdf"]
    same "the title" (← d.title) "b.pdf - page 1/2 - LeanPDF"

/-- Closing and quitting. -/
def leaveCase : Test Unit := do
  let ways : List (String × (Drive → Test Unit)) :=
    [("Ctrl+Q", (·.ctrl 'q')), ("the window's button", (·.native (.window .closeRequested)))]
  for (what, leave) in ways do
    withMark fun d _ => do
      leave d; d.calm
      d.reads "Save them before quitting?"
      d.key .enter
      same s!"{what}: Return is Cancel" ((← d.ended.get), (← d.marks).length) (none, 1)
      leave d; d.calm
      d.press "Don't Save"
      same s!"{what}: Don't Save" ((← d.ended.get), (← d.written)) (some 0, [])
    withMark fun d w => do
      w.saves
      leave d; d.calm; d.press "Save"; d.elapse 200
      same s!"{what}: saved first" (← d.written) ["write /tmp/a.pdf"]
  withMark fun d _ => do
    d.ctrl 'w'; d.calm
    d.reads "Save them before closing?"
    d.press "Don't Save"; d.calm
    same "closed" ((← d.state).pages.size, (← d.title)) (0, "LeanPDF")
    d.tells "No file. Press Ctrl+O or Open... to choose a PDF."
    d.ctrl 'q'
    same "and quit without a question" (← d.ended.get) (some 0)
  -- An operation that fails: nothing is lost, and Return presses nothing behind the question.
  board.onScript fun d _ => do
    d.whole
    discard <| d.light 0 hues "green"
    d.instead.set fun | .file (.prepare ..) => some (.file (.failed "no luck")) | _ => none
    d.ctrl 'q'; d.calm; d.key .tab; d.key .enter; d.calm
    d.begins "saving failed: no luck; quitting cancelled"
    check "Return presses nothing behind the question" (← d.state).chrome.popup.isNone
    same "the mark stays" ((← d.ended.get), (← d.marks).length, (← d.state).files.busy) (none, 1, none)
    d.ctrl 'q'; d.calm; d.press "Don't Save"
    same "Don't Save works" (← d.ended.get) (some 0)

/-- While a save runs. -/
def saveStallCase : Test Unit := withMark fun d w => do
  w.answer.modify fun f r => if r matches .saveBuild .. then none else f r
  -- The worker does not answer, so the window is not complete.
  d.ctrl 's'; d.elapse 100
  d.reads "saving to /tmp/a.pdf"
  d.key .end; d.elapse 200
  same "the pages turn" (← d.state).canvas.page 1
  d.key .home; d.elapse 200
  d.ctrl 'z'; d.key .delete; d.ctrl 'q'; d.native (.window .closeRequested)
  same "nothing changes" ((← d.ended.get), (← d.marks).length) (none, 1)
  d.tells "saving to /tmp/a.pdf..."
  w.saves
  d.calm; d.press "Overwrite"; d.calm
  same "then it is written" (← d.written) ["write /tmp/a.pdf"]

/-- The cases of this file. -/
def filesCases : List Case := [
  { name := "gui.save.reopen", needs := .worker, what := "Save, the marks are the file's, again without a question", run := reopenCase },
  { name := "gui.save.edit", needs := .worker, what := "saved marks changed and deleted", run := editCase },
  { name := "gui.save.encrypted", needs := .worker, what := "updates of encrypted files", run := encryptedCase },
  { name := "gui.save.targets", what := "Save As: names, refusals, replacing", run := targetsCase },
  { name := "gui.save.question", what := "the questions by keyboard; long and hostile names", run := questionCase },
  { name := "gui.save.stall", what := "scrolling while a save runs, changes wait", run := saveStallCase },
  { name := "gui.xfdf.roundtrip", needs := .worker, what := "export, import, a file that is no XFDF", run := xfdfCase },
  { name := "gui.side.attach/save", needs := .worker, what := "the bytes of an attachment under a safe name", run := attachSaveCase },
  { name := "gui.chooser.grant", what := "the chooser opens exactly the file that it showed", run := chooserCase },
  { name := "gui.open.drop", what := "which dropped file opens, refusals, unsaved marks", run := dropCase },
  { name := "gui.os.open-document", what := "files opened with the viewer from outside: which one, refusals, unsaved marks, a panel", run := outsideCase },
  { name := "gui.os.open-document/start", what := "the viewer is started by opening a file with it", run := outsideStartCase },
  { name := "gui.window.close/unsaved", what := "Close, Quit and the window's button with unsaved marks", run := leaveCase }]

end LeanPdf.Shell.Gui.Test
