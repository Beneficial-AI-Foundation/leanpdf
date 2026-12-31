import LeanPdf.Shell.Gui.Test.Cases.Files
import LeanPdf.Shell.Gui.Test.Cases.Open

/-!
# Cases: files on the real disk (task 30.14b)

Test-only, never shipped. The program with its real interpreter, monitor, worker and disk, without a display: what
`Exec/Files.lean` does, and **what the files hold afterwards**. Every case works in its own folder. The reader that
confirms a saved file is a new viewer; `SRC/TOOLS/gui-smoke.sh` also asks `inspect`.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App

/-! ## Helpers -/

/-- Runs the viewer as it ships on `name` in the folder of the case, by its whole path. -/
def onReal (name : String) (act : Drive → Test Unit) : Test Unit := do
  let dir ← IO.FS.realPath (← read).dir
  onFile (dir / name) act (backend := ← shipped)

/-- One highlight on the word `word` of the first page. -/
def Drive.mark (d : Drive) (word : String := "green") : Test Unit := do
  d.whole
  discard <| d.light 0 hues word
  d.clear

/-! ## Saving -/

/-- Save, Save again, Save As over a file; the rights of the files; a new viewer reads the marks. -/
def realSaveCase : Test Unit := do
  fresh ["own.pdf", "other.pdf", "free.pdf"]
  let file ← pale.paper.save "own.pdf"
  let before ← IO.FS.readBinFile file
  puts "other.pdf" "other"
  let own ← restrict "own.pdf" "600"
  let others ← restrict "other.pdf" "640"
  aside "free.pdf" "free.old"
  let left ← names
  onReal "own.pdf" fun d => do
    d.mark
    d.ctrl 's'; d.calm
    d.reads "Save 1 new or changed mark(s) into “own.pdf”?"
    check "nothing is written before the answer" ((← onDiskNow "own.pdf") == before)
    d.press "Overwrite"; d.calm
    d.begins "saved 1 new, changed or deleted mark(s)"
    let first ← onDiskNow "own.pdf"
    check "the old bytes are at the start" (grown before first)
    same "its rights" (← rights "own.pdf") own
    d.mark "line"
    d.ctrl 's'; d.calm
    check "the second save asks nothing" !(← d.asked)
    let second ← onDiskNow "own.pdf"
    check "and is an update of the first" (grown first second)
    same "its rights after the second" (← rights "own.pdf") own
    -- Over another file: asked about, not written before the answer.
    d.key (.character 's') { control := true, shift := true }; d.calm
    same "the folder of the opened file" (← d.chooser).folder (← folderName)
    d.nameFile "other"
    d.reads "Replace this file?"
    check "not before the answer" ((← onDiskNow "other.pdf") == "other".toUTF8)
    d.press "Replace"; d.calm
    check "the same document" ((← onDiskNow "other.pdf") == second)
    same "the rights of the file that was there" (← rights "other.pdf") others
    check "the first file is as it was" ((← onDiskNow "own.pdf") == second)
    same "it is the open one" (← d.title) "other.pdf - page 1/2 - LeanPDF"
    -- A new name asks nothing.
    d.key (.character 's') { control := true, shift := true }; d.calm
    d.nameFile "free"
    check "a new file" ((← onDiskNow "free.pdf") == second)
    let kept (l : List String) : List String := l.filter fun n => !n.startsWith "free" && !n.endsWith "png"
    same "nothing else is left in the folder" (kept (← names)) (kept left)
  onReal "other.pdf" fun d => do same "a new viewer reads the marks" (← d.marks).length 2

/-- What cannot be written, and what another program did meanwhile. -/
def realRefusalCase : Test Unit := do
  fresh ["a.pdf", "locked.pdf"]
  if ← ((← read).dir / "shut").pathExists then reopen "shut"
  let file ← pale.paper.save "a.pdf"
  let before ← IO.FS.readBinFile file
  IO.FS.createDirAll ((← read).dir / "shut")
  copies "a.pdf" "shut/in.pdf"
  puts "locked.pdf" "locked"
  allows "locked.pdf" false
  shut "shut"
  if ← mayAll then
    reopen "shut"
    stop "this case cannot run as root, who may write everywhere"
  onReal "a.pdf" fun d => do
    d.mark
    let saveAs : Test Unit := do d.key (.character 's') { control := true, shift := true }; d.calm
    saveAs; d.nameFile "locked"
    d.tells "cannot save: locked.pdf is read-only; choose another name"
    check "the read-only file" ((← onDiskNow "locked.pdf") == "locked".toUTF8)
    saveAs; d.press "Folder shut"; d.calm; d.nameFile "new"
    d.tells "cannot save: the folder of new.pdf is not writable; choose another folder"
    same "the read-only folder" (← names "shut") ["in.pdf"]
    -- Another program writes the opened file, before Save and while the question is there.
    d.ctrl 's'; d.calm; d.reads "Save 1 new"
    IO.FS.writeBinFile file "theirs".toUTF8
    d.press "Overwrite"; d.calm
    d.reads "File changed on disk"
    check "theirs stays" ((← onDiskNow "a.pdf") == "theirs".toUTF8)
    d.press "Cancel"
    d.begins "not saved: a.pdf changed on disk since it was opened"
    check "the mark is there" (← d.state).edit.marks.dirty
    d.ctrl 's'; d.calm
    d.reads "File changed on disk"; d.key .escape
    check "theirs stays again" ((← onDiskNow "a.pdf") == "theirs".toUTF8)
    -- As it was opened, it can be saved.
    IO.FS.writeBinFile file before
    d.ctrl 's'; d.calm; d.press "Cancel"
    d.tells "save cancelled"
    check "a cancelled question writes nothing" ((← onDiskNow "a.pdf") == before)
    -- A new name that another program takes while the file is made is not overwritten.
    saveAs
    aside "late.pdf" "late.old"
    d.ctrl 'a'; d.write "late"
    d.key .enter
    d.until' "it is being checked" fun s => s.files.job.any (·.stage == .checking)
    IO.FS.writeBinFile ((← read).dir / "late.pdf") "late".toUTF8
    d.calm
    d.tells s!"cannot save to late.pdf: {madeMeanwhileText}"
    check "it is not overwritten" ((← onDiskNow "late.pdf") == "late".toUTF8)
  -- Save in a folder that cannot be written.
  onReal "shut/in.pdf" fun d => do
    d.mark; d.ctrl 's'; d.calm
    d.begins "cannot save: the folder of in.pdf is not writable"
    check "the file is whole" ((← onDiskNow "shut/in.pdf") == before)
    same "nothing beside it" (← names "shut") ["in.pdf"]
  reopen "shut"

/-- Workers that die while a save runs: the file stays whole, the marks stay, and the next save works. -/
def realKillCase : Test Unit := do
  let file ← pale.paper.save "a.pdf"
  let before ← IO.FS.readBinFile file
  onReal "a.pdf" fun d => do
    d.mark
    let (w, _) ← d.worker
    standsStill w
    d.ctrl 's'
    d.until' "the update is being made" fun s => s.files.job.any (·.stage == .building)
    d.elapse 50
    killed w
    d.calm
    check s!"the worker of the document: {← d.status}" ((← d.status).startsWith "cannot save to a.pdf: ")
    check "the file is whole" ((← onDiskNow "a.pdf") == before)
    check "the mark is there" (← d.state).edit.marks.dirty
    -- The worker of the check: the next one that is started. A task kills it as soon as it is there.
    let mut caught := false
    for _ in [:20] do
      if caught then break
      let (_, known) ← d.worker
      let hunt ← IO.asTask (prio := .dedicated) do
        for _ in [:5000] do
          if let some w := (← d.ctx.workers.get)[known]? then
            try killed w catch _ => pure ()
            return
          IO.sleep 1
      d.ctrl 's'; d.calm
      discard <| IO.wait hunt
      -- It may have answered just before.
      caught := (← d.status).startsWith "cannot save to a.pdf: "
      check "the file is whole after it" ((← onDiskNow "a.pdf") == before)
      if ← d.asked then d.key .escape
    check "the worker of the check was caught" caught
    check "the mark is still there" (← d.state).edit.marks.dirty
    d.ctrl 's'; d.calm; d.press "Overwrite"; d.calm
    d.begins "saved 1 "
    check "then it is saved" (grown before (← onDiskNow "a.pdf"))

/-- Another program has the opened file open for writing. Its full name is known nevertheless. Linux and macOS replace the file;
Windows does not let anybody, so the user is told and nothing is changed, and later it can be saved. -/
def realHeldCase : Test Unit := do
  let file ← pale.paper.save "held.pdf"
  let before ← IO.FS.readBinFile file
  let left ← names
  onReal "held.pdf" fun d => do
    d.mark
    let env ← read
    -- The handle is used at the end: Lean closes a file as soon as nothing refers to it any more.
    IO.FS.withFile file .append fun h => (do
      same "its full name" (← (← shipped).realPath file.toString) s!"{← folderName}/held.pdf"
      d.ctrl 's'; d.calm; d.press "Overwrite"; d.calm
      if System.Platform.isWindows then
        d.begins "cannot save to held.pdf: "
        check s!"it says that nothing was lost: {← d.status}" ((← d.status).endsWith "the file was not changed")
        check "the file is whole" ((← onDiskNow "held.pdf") == before)
        check "the mark is there" (← d.state).edit.marks.dirty
      else d.begins "saved 1 "
      h.flush : Test Unit).run env
    if System.Platform.isWindows then
      d.ctrl 's'; d.calm; d.press "Overwrite"; d.calm
      d.begins "saved 1 "
    check "it is saved" (grown before (← onDiskNow "held.pdf"))
    let kept (l : List String) : List String := l.filter (!·.endsWith "png")
    same "nothing else is left in the folder" (kept (← names)) (kept left)

/-- Open, export, import and an attachment, from and to the real disk. A dropped file needs a display: the monitor
takes none without (`gui.open.drop` in `SRC/TOOLS/gui-smoke.sh`). -/
def realOpenCase : Test Unit := do
  discard <| pale.paper.save "a.pdf"
  discard <| attached.save "b.pdf"
  IO.FS.createDirAll ((← read).dir / "papers")
  copies "a.pdf" "papers/c.pdf"
  puts "notes.txt" "x"
  linkTo "dead.pdf" "nowhere.pdf"
  for f in ["a.xfdf", "saved-1"] do aside f ("old." ++ f)
  onReal "a.pdf" fun d => do
    let dir ← folderName
    d.mark
    d.menu 0 "Export annotations..."; d.calm; d.press "Save"; d.calm
    d.tells "exported 1 mark(s) to a.xfdf"
    d.ctrl 'z'
    d.menu 0 "Import annotations..."; d.calm; d.press "a.xfdf"; d.press "Open"; d.calm
    d.tells "a.xfdf: 1 imported, 0 already present, 0 skipped"
    d.ctrl 'z'
    -- A folder, back up, a file that is not there, a file.
    d.ctrl 'o'; d.calm
    d.press "Folder papers"; d.calm
    same "the folder's files" ((← d.chooser).rows.toList.map (·.1)) ["c.pdf"]
    d.press "Up"; d.calm
    same "the folder above" (← d.chooser).folder dir
    d.nameFile "nothing.pdf"
    d.reads "there is no file with this name here"
    d.nameFile "dead.pdf"
    check s!"a link to nothing: {← d.status}" (((← d.status).splitOn "could not be read").length == 2)
    same "the document stays" (← d.title) "a.pdf - page 1/2 - LeanPDF"
    d.ctrl 'o'; d.calm; d.nameFile "b.pdf"; d.calm
    same "it is open" ((← d.state).files.grant.map (·.path)) (some s!"{dir}/b.pdf")
    let a ← need "the attachment" (← d.state).side.files[0]?
    let (x, y) ← need "its row" (← d.control? a.name)
    d.click x y; d.calm; d.click x y 3; d.choose "Save attachment as..."; d.calm
    d.nameFile "saved-1"
    same "its bytes" (← onDiskNow "saved-1").toList (List.replicate 100 'x'.toUInt8)

/-- **Files opened with the viewer from outside, on the real disk, through the monitor.** The shim's part is made up: the window
gives the names for one number. Of two files both get a grant, exactly these, and one is read. -/
def realOutsideCase : Test Unit := do
  discard <| pale.paper.save "a.pdf"
  copies "a.pdf" "ünïcode 100%.pdf"
  puts "notes.txt" "x"
  let dir ← IO.FS.realPath (← read).dir
  let paths := ["notes.txt", "ünïcode 100%.pdf"].map fun (n : String) => (dir / n).toString
  let base ← shipped
  let window : (c : Effect.WindowCall) → IO c.Result
    | .macFiles 7 _ => return { reply := .empty, paths := [], opened := paths }
    | c => base.window c
  onFile (dir / "a.pdf") (backend := { base with window }) fun d => do
    let grants : Test (List (String × Bool)) :=
      return (← d.ctx.state.get).mon.grants.map fun g => (g.path, g.source == .handed)
    let old ← grants
    -- Without the event there is no grant: the monitor refuses, and the file stays closed.
    d.openOutside paths; d.elapse 100; d.calm
    check s!"no event, no file: {← d.status}" (((← d.status).splitOn "not a granted path").length == 2)
    let (refused, _) ← d.monitor
    check "the monitor refused" (refused > 0)
    d.refuses.set refused
    same "no grant" (← grants) old
    discard <| d.ctx.run (Effect.App.perform (.window (.macFiles 7 1000)))
    same "exactly the files of the event" ((← grants).filter (!old.contains ·)) (paths.map (·, true))
    d.openOutside paths; d.elapse 100; d.calm
    same "it is open" ((← d.state).files.grant.map (·.path)) paths[1]?
    d.tells "opened ünïcode 100%.pdf; 1 other file ignored"
    check "the other one was not read" !((← d.ctx.state.get).mon.log.any fun e => e.kind == .read && e.path == paths.headD "")

/-- A folder with 20 000 files: the window goes on, and says what it does. -/
def realFolderCase : Test Unit := do
  discard <| pale.paper.save "a.pdf"
  let many := (← read).dir / "many"
  IO.FS.createDirAll many
  if !(← (many / "file 20000.pdf").pathExists) then
    for i in [1:20001] do IO.FS.writeFile (many / s!"file {i}.pdf") ""
  onReal "a.pdf" fun d => do
    d.ctrl 'o'; d.calm
    d.press "Folder many"
    let start ← IO.monoMsNow
    let mut (longest, last, said, turns) := (0, start, false, 0)
    for _ in [:100000] do
      if !(← d.state).files.waits then break
      d.elapse 17
      turns := turns + 1
      if ← d.says Files.readingText then said := true
      let now ← IO.monoMsNow
      longest := max longest (now - last); last := now
    let time := (← IO.monoMsNow) - start
    IO.println s!"  20 000 files: {time} ms, the longest of {turns} turns {longest} ms"
    same "all are listed" (← d.chooser).entries.length 20000
    -- It says so after some looks for the answer (`Files.slow`), one in each turn here, and not after a time.
    check s!"it said so ({time} ms, {turns} turns)" (said || turns ≤ Files.slow + 2)
    check s!"the longest turn: {longest} ms" (longest < 1000)
    d.key .escape

/-- **The file is named with a doubled slash, or by way of `..`**: the chooser starts in its folder, and the button for the
folder above leads there. -/
def realNameCase : Test Unit := do
  let env ← read
  IO.FS.createDirAll (env.dir / "outer" / "inner" / "deep")
  discard <| pale.paper.save "a.pdf"
  copies "a.pdf" "outer/inner/b.pdf"
  let dir ← folderName
  let above (name : String) : Test Unit := do
    onFile (backend := ← shipped) name fun d => do
      d.ctrl 'o'; d.calm
      same s!"{name}: the folder of the file" (← d.chooser).folder s!"{dir}/outer/inner"
      d.press "Up"; d.calm
      same s!"{name}: the folder above" (← d.chooser).folder s!"{dir}/outer"
      check s!"{name}: it is listed" ((← d.chooser).entries.contains ("inner", true))
      d.key .escape
  above s!"{dir}//outer/inner/b.pdf"
  -- Nothing stands before the letter of a drive.
  unless System.Platform.isWindows do above s!"/{dir}/outer/inner/b.pdf"
  above s!"{dir}/outer/inner/deep/../b.pdf"

/-- **The list of a chooser that was closed comes while another one is open**: the timer, Escape and Ctrl+O in one turn of the
loop, as after a long frame. The list belongs to neither. -/
def realLateListCase : Test Unit := do
  discard <| pale.paper.save "a.pdf"
  IO.FS.createDirAll ((← read).dir / "papers")
  copies "a.pdf" "papers/c.pdf"
  onReal "a.pdf" fun d => do
    let dir ← folderName
    d.ctrl 'o'; d.calm
    let some (x, y) ← d.control? "Folder papers" | stop "no row for the folder"
    let some (owner, _) := (← d.machine.get).window | stop "no window"
    let point (action : LeanGtk.PointerAction) := d.send (.native owner (.pointer { action, position := Drive.at' x y }))
    let press (k : LeanGtk.LogicalKey) (mods : LeanGtk.Modifiers := {}) := do
      d.send (.native owner (.key { physical := 1, logical := k, down := true, modifiers := mods }))
      d.send (.native owner (.key { physical := 1, logical := k, down := false, modifiers := mods }))
    point .move; point (.down 1); point (.up 1)
    d.settle
    check "the folder is being read" ((← d.state).files.chooser.any (·.reading))
    -- The disk answers, but nobody looks yet.
    while ← d.waiting do IO.sleep 1
    let next ← need "the timer" (← d.wakeAt)
    d.send (.clock next)
    press .escape
    press (.character 'o') { control := true }
    d.settle
    if (← d.state).files.chooser.any (!·.reading) then
      same "the new chooser does not show the old one's list" (← d.chooser).folder dir
      d.write "c.pdf"; d.key .enter
    d.calm
    same "the folder of the opened file" (← d.chooser).folder dir
    d.key .escape

/-- **The monitor refuses the user's answer**: the viewer goes on, says so, has no grant and nothing is opened or written. The
mark is still there and can be saved afterwards. -/
def realRefusedCase : Test Unit := do
  let file ← pale.paper.save "a.pdf"
  let before ← IO.FS.readBinFile file
  copies "a.pdf" "b.pdf"
  aside "new.pdf" "new.old"
  onReal "a.pdf" fun d => do
    -- As the command line named it: on Windows that is another spelling than `realPath`'s.
    let some own := (← d.state).files.grant.map (·.path) | stop "no document"
    let stands (what : String) : Test Unit := do
      let (s, live) := (← d.state, (← d.ctx.state.get).live)
      same s!"{what}: it runs" (← d.ended.get) none
      check s!"{what}: nothing is under way" (s.files.job.isNone && !s.files.modal)
      same s!"{what}: the document" (s.files.grant.map (·.path)) (some own)
      check s!"{what}: the file is whole" ((← onDiskNow "a.pdf") == before)
      same s!"{what}: the grants" (live.grantsRev.map (·.path)) [own]
      check s!"{what}: b.pdf was not touched" !(live.log.any fun e => (e.path.splitOn "b.pdf").length > 1)
    -- Refused are the answer and then the end of the chooser, for the monitor allows nothing of the window meanwhile.
    d.ctrl 'o'; d.calm; d.press "b.pdf"
    d.refusing 2 do d.press "Open"; d.calm
    d.tells "cannot open: it was not allowed; nothing was opened or written"
    stands "open"
    -- Save, with a mark, and Save As.
    d.mark
    d.ctrl 's'; d.calm
    d.refusing 2 do d.press "Overwrite"; d.calm
    d.tells "cannot save: it was not allowed; nothing was opened or written"
    stands "save"
    d.key (.character 's') { control := true, shift := true }; d.calm
    d.refusing 2 do d.nameFile "new"
    d.tells "cannot save: it was not allowed; nothing was opened or written"
    stands "save as"
    check "no new file" !(← ((← read).dir / "new.pdf").pathExists)
    -- The question before the document goes: it stays, with its mark.
    d.ctrl 'o'; d.calm
    d.refusing 2 do d.press "Save"; d.calm
    d.begins "cannot save: it was not allowed; nothing was opened or written; opening another file cancelled"
    stands "the question"
    check "the mark is there" (← d.state).edit.marks.dirty
    -- And now it is saved.
    d.ctrl 's'; d.calm; d.press "Overwrite"; d.calm
    d.begins "saved 1 "
    check "the mark is in the file" (grown before (← onDiskNow "a.pdf"))
    check "no mark is left unsaved" !(← d.state).edit.marks.dirty

/-! ## The date of a saved mark (task 30.47) -/

/-- `/M` and `/CreationDate` of every mark of ours in a file of the case, in the file's order; `none`: no such entry. -/
def dates (name : String) : Test (List (Option String × Option String)) := do
  let .ok o := Api.openBytes (← onDiskNow name) | stop s!"{name} cannot be opened"
  (Save.scan o.doc {}).mapM fun e => do
    let some (n, g) := e.ref | stop "a mark without an object"
    let some mark := Doc.Nav.fetchDict o.doc {} n g | stop "a mark that is no dictionary"
    let text (key : String) : Option String := match Doc.Nav.getL o.doc {} mark key with
      | .string b => String.fromUTF8? b
      | _ => none
    return (text "M", text "CreationDate")

/-- The `date` of every mark in an XFDF text. -/
def exportDates (xml : String) : List String :=
  ((xml.splitOn " date=\"").drop 1).map fun rest => (rest.takeWhile (· != '"')).toString

/-- **The export that the Tk viewer makes** of these marks of the bytes `before` (`Viewer.exportXfdf`), dated `date`. -/
def exportAsTk (before : ByteArray) (marks : Marks.Store) (date : String) : Test String := do
  let .ok o := Api.openBytes before | stop "the file before cannot be opened"
  return Xfdf.toXfdf marks (Save.pageBox o.doc) date (some "a.pdf")

/-- **The file that the Tk viewer makes** of the bytes `before` and these marks, when Tcl's clock says `seconds`
(`Viewer.nowDate`, `Viewer.buildSave`, which is `Save.build` by `Worker.Serve.saveThrough_eq`). `none`: with an empty date. -/
def asTk (before : ByteArray) (marks : Marks.Store) (seconds : Option Int) : Test ByteArray := do
  let .ok o := Api.openBytes before | stop "the file before cannot be opened"
  match Save.build {} o.doc marks ((seconds.map Save.pdfDate).getD "") .empty with
  | .ok (bytes, _, _) => return bytes
  | .error e => stop e

/-- Both entries. -/
def both (made created : String) : Option String × Option String := (some made, some created)

/-- **The date of a mark is that of the save**: a new mark, a changed one, a second save, an encrypted file; the same
bytes as the Tk viewer's. An export has its own date on every mark. The monitor sees one question for each save, also into
another file, and for each export, and none for anything else. -/
def realDateCase : Test Unit := do
  let file ← pale.paper.save "a.pdf"
  aside "a.xfdf" "old.xfdf"
  aside "copy.pdf" "copy.old"
  let first ← IO.FS.readBinFile file
  let now ← IO.mkRef (951786061 : Int)
  let backend := { ← shipped with currentDate := now.get }
  let (one, two, three) := ("D:20000229010101Z", "D:20261120144414Z", "D:20270101054414Z")
  onFile (← IO.FS.realPath file) (backend := backend) (record := true) fun d => do
    let asked (n : Nat) (what : String) : Test Unit := do
      same s!"{what}: questions for the date" (← d.events "issue currentDate") n
      same s!"{what}: answers" (← d.events "ret currentDate") n
    d.mark
    d.elapse 2000; d.calm
    asked 0 "open, mark, wait"
    d.ctrl 's'; d.calm; d.press "Cancel"
    asked 1 "a save that the user gives up"
    check "it writes nothing" ((← onDiskNow "a.pdf") == first)
    let marks := (← d.state).edit.marks
    d.ctrl 's'; d.calm; d.press "Overwrite"; d.calm
    asked 2 "a new mark"
    same "a new mark" (← dates "a.pdf") [both one one]
    let second ← onDiskNow "a.pdf"
    check "the bytes of the Tk viewer" (second == (← asTk first marks (some 951786061)))
    -- A mark of the file is changed and another one is new. The second save has no question.
    now.set 1795185854
    d.whole; d.clear
    d.clickIn 0 (boxIn hues "green")
    d.menu 1 "Highlight colour: Blue"; d.calm; d.elapse 200; d.calm; d.clear
    asked 2 "a change and its preview"
    d.mark "pink"
    let marks := (← d.state).edit.marks
    d.ctrl 's'; d.calm
    asked 3 "the second save"
    same "changed: a new /M, the old /CreationDate" (← dates "a.pdf") [both two one, both two two]
    check "the bytes of the Tk viewer again" ((← onDiskNow "a.pdf") == (← asTk second marks (some 1795185854)))
    -- What is not changed keeps its date.
    now.set 1798782254
    d.mark "red"
    d.ctrl 's'; d.calm
    asked 4 "the third save"
    same "only the new mark has the new date" (← dates "a.pdf") [both two one, both two two, both three three]
    d.ctrl 's'; d.calm
    d.tells "no unsaved marks: nothing to save"
    asked 4 "nothing to save"
    -- An export: every mark has the date of the export. A chooser that is closed and a file that is not replaced have no question.
    now.set 1798782255
    let exporting (button : String) : Test Unit := do d.menu 0 "Export annotations..."; d.calm; d.press button; d.calm
    exporting "Cancel"
    asked 4 "an export that the user gives up"
    let marks := (← d.state).edit.marks
    exporting "Save"
    d.tells "exported 3 mark(s) to a.xfdf"
    asked 5 "an export"
    let out := String.fromUTF8! (← onDiskNow "a.xfdf")
    same "the marks in the export" (exportDates out) (.replicate 3 "D:20270101054415Z")
    check "the export of the Tk viewer" (out == (← exportAsTk (← onDiskNow "a.pdf") marks "D:20270101054415Z"))
    exporting "Save"
    d.press "Cancel"; d.calm
    asked 5 "an export that would replace a file"
    same "the document keeps its dates" (← dates "a.pdf") [both two one, both two two, both three three]
    -- Save As: none for a chooser that is closed, one for the file.
    now.set 0
    let saveAs : Test Unit := do d.key (.character 's') { control := true, shift := true }; d.calm
    saveAs; d.key .escape; d.calm
    asked 5 "a chooser that is closed"
    saveAs; d.nameFile "copy"; d.calm
    asked 6 "Save As"
    same "the copy: no mark is changed" (← dates "copy.pdf") (← dates "a.pdf")
  now.set 1798782254
  -- An encrypted file. The dates in it are read through its key.
  IO.FS.writeBinFile ((← read).dir / "secret.pdf") (← IO.FS.readBinFile "SRC/TEST/fixtures-write/encrypted/aes-256.pdf")
  onFile ((← IO.FS.realPath (← read).dir) / "secret.pdf") (backend := backend) (record := true) fun d => do
    d.whole; d.key .home; d.calm
    let b ← need "the page" ((← d.state).pages[0]?.map (·.box))
    d.press "Draw"; d.pull 0 (b.urx / 4, b.ury / 4) 0 (b.urx / 2, b.ury / 2)
    d.ctrl 's'; d.calm; d.press "Overwrite"; d.calm
    d.begins "saved 1 "
    same "encrypted: one question" (← d.events "issue currentDate") 1
    same "encrypted" (← dates "secret.pdf") [both three three]
    let plain := String.ofList ((← onDiskNow "secret.pdf").toList.map fun c => Char.ofNat c.toNat)
    same "not in plain text" (plain.splitOn three).length 1
  -- The clock of the system.
  let before ← Run.Date.current
  onReal "a.pdf" fun d => do
    d.mark "blue"; d.ctrl 's'; d.calm; d.press "Overwrite"; d.calm
  let after ← Run.Date.current
  let some (some made, some created) := (← dates "a.pdf")[3]? | stop "no fourth mark"
  check s!"the system's date: {made}" (made == created && Save.pdfDate before ≤ made && made ≤ Save.pdfDate after)

/-- **The system does not give the date**: the marks are saved and exported all the same, with empty dates or none, and nothing else is different.
A later save dates what is changed then. -/
def realNoDateCase : Test Unit := do
  let file ← pale.paper.save "a.pdf"
  aside "a.xfdf" "none.xfdf"
  let first ← IO.FS.readBinFile file
  let works ← IO.mkRef false
  let clock : IO Int := do if ← works.get then return 951786061 else throw (IO.userError "no clock")
  onFile (← IO.FS.realPath file) (backend := { ← shipped with currentDate := clock }) (record := true) fun d => do
    d.mark
    let marks := (← d.state).edit.marks
    d.ctrl 's'; d.calm
    d.reads "Save 1 new or changed mark(s) into “a.pdf”?"
    d.press "Overwrite"; d.calm
    d.begins "saved 1 new, changed or deleted mark(s)"
    same "one question" (← d.events "issue currentDate") 1
    same "without an answer" (← d.events "fail currentDate") 1
    same "empty" (← dates "a.pdf") [both "" ""]
    check "nothing else is different" ((← onDiskNow "a.pdf") == (← asTk first marks none))
    check "no mark is left unsaved" !(← d.state).edit.marks.dirty
    d.menu 0 "Export annotations..."; d.calm; d.press "Save"; d.calm
    d.tells "exported 1 mark(s) to a.xfdf"
    same "the export: a question" (← d.events "issue currentDate") 2
    same "the export: without an answer" (← d.events "fail currentDate") 2
    let out := String.fromUTF8! (← onDiskNow "a.xfdf")
    same "the export has no date" (exportDates out) []
    check "the mark is in it" ((out.splitOn "<highlight ").length == 2)
    works.set true
    d.whole; d.clear
    d.clickIn 0 (boxIn hues "green")
    d.menu 1 "Highlight colour: Blue"; d.calm; d.elapse 200; d.calm; d.clear
    d.ctrl 's'; d.calm
    same "dated by the next change" (← dates "a.pdf") [both "D:20000229010101Z" "D:20000229010101Z"]

/-- The cases of this file. -/
def realFilesCases : List Case := [
  { name := "gui.save.reopen/disk", needs := .worker, what := "Save and Save As on the real disk; rights 0600 and 0640", run := realSaveCase },
  { name := "gui.save.targets/disk", needs := .worker, what := "read-only, changed meanwhile, made meanwhile, cancelled: what the disk holds", run := realRefusalCase },
  { name := "gui.save.stall/disk", needs := .worker, what := "workers killed while a save runs; the file stays whole", run := realKillCase },
  { name := "gui.save.targets/held", needs := .worker, what := "another program has the file open", run := realHeldCase },
  { name := "gui.save.date", needs := .worker, what := "the date of a mark: new, changed, saved again, encrypted; of an export; as the Tk viewer; one question each", run := realDateCase },
  { name := "gui.save.date/none", needs := .worker, what := "the system gives no date: the marks are saved and exported without", run := realNoDateCase },
  { name := "gui.chooser.grant/disk", needs := .worker, what := "open, export, import, attachment on the real disk", run := realOpenCase },
  { name := "gui.chooser.grant/large", needs := .worker, what := "a folder with 20 000 files", run := realFolderCase },
  { name := "gui.chooser.grant/names", needs := .worker, what := "a file named with // or ..: the folder above", run := realNameCase },
  { name := "gui.os.open-document/disk", needs := .worker, what := "files from outside through the monitor, on the real disk", run := realOutsideCase },
  { name := "gui.chooser.grant/late", needs := .worker, what := "the list of a closed chooser comes while another is open", run := realLateListCase },
  { name := "gui.policy.refused", needs := .worker, what := "the monitor refuses answers: the viewer goes on, and the mark is saved later", run := realRefusedCase }]

end LeanPdf.Shell.Gui.Test
