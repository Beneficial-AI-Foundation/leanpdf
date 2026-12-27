import LeanPdf.Shell.Gui.Test.Cases.Files
import LeanPdf.Shell.Gui.Test.Cases.Open
import LeanPdf.Shell.Run.Display

/-!
# Cases: files on the real disk (task 30.14b)

Test-only, never shipped. The program with its real interpreter, monitor, worker and disk, without a display: what
`Exec/Files.lean` does, and **what the files hold afterwards**. Every case works in its own folder. The reader that
confirms a saved file is a new viewer; `SRC/TOOLS/gui-smoke.sh` also asks `inspect`.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App

/-! ## Helpers -/

/-- Runs a command of the shell in the folder of the case; what it says. -/
def shell (command : String) : Test String := do
  let r ← IO.Process.output { cmd := "/bin/sh", args := #["-c", command], cwd := (← read).dir }
  unless r.exitCode == 0 do fault s!"{command}: {r.stderr}"
  return r.stdout.trimAscii.toString

/-- The bytes of a file in the folder of the case. -/
def onDiskNow (name : String) : Test ByteArray := do IO.FS.readBinFile ((← read).dir / name)

/-- The rights of a file, octal. -/
def mode (name : String) : Test String := shell s!"stat -c %a '{name}' 2> /dev/null || stat -f %Lp '{name}'"

/-- The names in the folder, so that nothing half-written is left. -/
def names : Test String := do return " ".intercalate ((← shell "ls -A").splitOn "\n")

/-- Runs the viewer as it ships on `name` in the folder of the case, by its whole path. -/
def onReal (name : String) (act : Drive → Test Unit) : Test Unit := do
  let dir ← IO.FS.realPath (← read).dir
  onFile (dir / name) act (backend := ← Run.Display.backend)

/-- An empty folder for a run: what an earlier run left is given back its rights and its names. -/
def fresh (files : List String) : Test Unit := do
  for f in files do discard <| shell s!"if [ -e '{f}' ]; then chmod u+rwx '{f}'; fi"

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
  discard <| shell "chmod 600 own.pdf; printf other > other.pdf; chmod 640 other.pdf; if [ -e free.pdf ]; then mv free.pdf free.old; fi"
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
    same "its rights" (← mode "own.pdf") "600"
    d.mark "line"
    d.ctrl 's'; d.calm
    check "the second save asks nothing" !(← d.asked)
    let second ← onDiskNow "own.pdf"
    check "and is an update of the first" (grown first second)
    same "its rights after the second" (← mode "own.pdf") "600"
    -- Over another file: asked about, not written before the answer.
    d.key (.character 's') { control := true, shift := true }; d.calm
    same "the folder of the opened file" (← d.chooser).folder (← IO.FS.realPath (← read).dir).toString
    d.nameFile "other"
    d.reads "Replace this file?"
    check "not before the answer" ((← onDiskNow "other.pdf") == "other".toUTF8)
    d.press "Replace"; d.calm
    check "the same document" ((← onDiskNow "other.pdf") == second)
    same "the rights of the file that was there" (← mode "other.pdf") "640"
    check "the first file is as it was" ((← onDiskNow "own.pdf") == second)
    same "it is the open one" (← d.title) "other.pdf - page 1/2 - LeanPDF"
    -- A new name asks nothing.
    d.key (.character 's') { control := true, shift := true }; d.calm
    d.nameFile "free"
    check "a new file" ((← onDiskNow "free.pdf") == second)
    same "nothing else is left in the folder" (← shell "ls -A | grep -v '^free\\|png$' | wc -l")
      (toString ((left.splitOn " ").filter fun n => !n.startsWith "free" && !n.endsWith "png").length)
  onReal "other.pdf" fun d => do same "a new viewer reads the marks" (← d.marks).length 2

/-- What cannot be written, and what another program did meanwhile. -/
def realRefusalCase : Test Unit := do
  fresh ["a.pdf", "locked.pdf", "shut"]
  let file ← pale.paper.save "a.pdf"
  let before ← IO.FS.readBinFile file
  discard <| shell "mkdir -p shut; cp a.pdf shut/in.pdf; printf locked > locked.pdf; chmod 444 locked.pdf; chmod 555 shut"
  if (← shell "id -u") == "0" then
    discard <| shell "chmod 755 shut"
    stop "this case cannot run as root, who may write everywhere"
  onReal "a.pdf" fun d => do
    d.mark
    let saveAs : Test Unit := do d.key (.character 's') { control := true, shift := true }; d.calm
    saveAs; d.nameFile "locked"
    d.tells "cannot save: locked.pdf is read-only; choose another name"
    check "the read-only file" ((← onDiskNow "locked.pdf") == "locked".toUTF8)
    saveAs; d.press "Folder shut"; d.calm; d.nameFile "new"
    d.tells "cannot save: the folder of new.pdf is not writable; choose another folder"
    same "the read-only folder" (← shell "ls -A shut") "in.pdf"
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
    discard <| shell "if [ -e late.pdf ]; then mv late.pdf late.old; fi"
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
    same "nothing beside it" (← shell "ls -A shut") "in.pdf"
  discard <| shell "chmod 755 shut"

/-- Workers that die while a save runs: the file stays whole, the marks stay, and the next save works. -/
def realKillCase : Test Unit := do
  let file ← pale.paper.save "a.pdf"
  let before ← IO.FS.readBinFile file
  onReal "a.pdf" fun d => do
    d.mark
    let (pid, _) ← d.worker
    signal "STOP" pid
    d.ctrl 's'
    d.until' "the update is being made" fun s => s.files.job.any (·.stage == .building)
    d.elapse 50
    signal "KILL" pid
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
            discard <| IO.Process.output { cmd := "kill", args := #["-KILL", toString w.child.pid] }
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

/-- Open, export, import and an attachment, from and to the real disk. A dropped file needs a display: the monitor
takes none without (`gui.open.drop` in `SRC/TOOLS/gui-smoke.sh`). -/
def realOpenCase : Test Unit := do
  discard <| pale.paper.save "a.pdf"
  discard <| attached.save "b.pdf"
  discard <| shell "mkdir -p papers; cp a.pdf papers/c.pdf; printf x > notes.txt; ln -sf nowhere.pdf dead.pdf
    for f in a.xfdf saved-*; do if [ -e $f ]; then mv $f old.$f; fi; done"
  onReal "a.pdf" fun d => do
    let dir := Effect.parentOf (((← d.state).files.grant.map (·.path)).getD "")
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

/-- A folder with 20 000 files: the window goes on, and says what it does. -/
def realFolderCase : Test Unit := do
  discard <| pale.paper.save "a.pdf"
  discard <| shell "mkdir -p many; cd many; if [ ! -e 'file 20000.pdf' ]; then seq 20000 | sed \"s/.*/'file &.pdf'/\" | xargs touch; fi"
  onReal "a.pdf" fun d => do
    d.ctrl 'o'; d.calm
    d.press "Folder many"
    let start ← IO.monoMsNow
    let mut (longest, last, said) := (0, start, false)
    for _ in [:100000] do
      if !(← d.state).files.waits then break
      d.elapse 17
      if ← d.says Files.readingText then said := true
      let now ← IO.monoMsNow
      longest := max longest (now - last); last := now
    let time := (← IO.monoMsNow) - start
    IO.println s!"  20 000 files: {time} ms, the longest turn {longest} ms"
    same "all are listed" (← d.chooser).entries.length 20000
    check s!"it said so ({time} ms)" (said || time < 200)
    check s!"the longest turn: {longest} ms" (longest < 1000)
    d.key .escape

/-- The cases of this file. -/
def realFilesCases : List Case := [
  { name := "gui.save.reopen/disk", needs := .worker, shell := true, what := "Save and Save As on the real disk; rights 0600 and 0640", run := realSaveCase },
  { name := "gui.save.targets/disk", needs := .worker, shell := true, what := "read-only, changed meanwhile, made meanwhile, cancelled: what the disk holds", run := realRefusalCase },
  { name := "gui.save.stall/disk", needs := .worker, shell := true, what := "workers killed while a save runs; the file stays whole", run := realKillCase },
  { name := "gui.chooser.grant/disk", needs := .worker, shell := true, what := "open, export, import, attachment on the real disk", run := realOpenCase },
  { name := "gui.chooser.grant/large", needs := .worker, shell := true, what := "a folder with 20 000 files", run := realFolderCase }]

end LeanPdf.Shell.Gui.Test
