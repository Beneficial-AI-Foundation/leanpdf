import GuiTests.GuiEdit
import LeanPdf.Shell.Gui.Test.Disk

/-!
# Files in the lean-gtk viewer (tasks 30.14a, 30.14b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure checks, run by the elaborator, and theorems about
the program. The viewer is played against files and a worker that this file makes up (`World`): messages go through
`Gui.update`, and every effect is answered as the host answers, only at once; or every operation fails (`failing`).

**What is proved** (`Promise`, at the end), about every step of this area, for every state of the program:

* `lets_go_only_if_allowed`, `lost_only_by_no`: while marks are not saved, no step ends the viewer or closes the
  document but the answer Don't Save to the question about them, and what follows from it.
* `writes_only_allowed`: whatever happened before, `FileFx.write` goes only to a path that the user said yes to, or
  whose name the user chose and where the host found nothing.

This is about the area of the files, the only one that sends `Cmd.quit`, `Notice.closed` and `FileFx`;
it says nothing about the host.
-/

namespace GuiTests.GuiFiles

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.Gui LeanPdf.Shell.App
open LeanPdf.Shell.Gui.Test (Disk)
open GuiTests.Dispatch GuiTests.GuiOverlay GuiTests.GuiEdit

/-! ## A world to play in -/

/-- The viewer, its files, and a worker that knows the marks of every file it made. -/
structure World where
  /-- The viewer. -/
  s : State
  /-- The files. -/
  disk : Disk
  /-- Every operation on files fails as a whole. -/
  failing : Bool := false
  /-- The document at the worker. -/
  doc : ByteArray := .empty
  /-- The marks of the documents that the worker made. -/
  made : List (ByteArray × List Marks.Mark) := []
  /-- The protection of the documents. -/
  protection : Worker.Protocol.ProtectionFacts := {}
  /-- What the worker says instead of an update. -/
  no : String := ""
  /-- The viewer has ended. -/
  ended : Bool := false

/-- What the worker answers. -/
def World.worker (w : World) : Worker.Protocol.Request → Option (Answer × World)
  | .docFacts =>
    let marks := (w.made.lookup w.doc).getD []
    let store : Marks.Store := { marks := marks.toArray, nextId := marks.length + 1, saved := marks.map (·.id), base := marks }
    some (said (.docFacts { facts 7 with store := .ofStore store, protection := w.protection }), w)
  | .saveBuild store _ seed =>
    if !w.no.isEmpty then some (said (.error .pageFailed w.no), w)
    else if w.protection.methods.isSome && seed.size < 64 then some (said (.error .pageFailed "no seed"), w)
    else
      let update := s!"[{store.marks.length}]".toUTF8
      some (said (.saveUpdate update { written := store.marks.map (·.id) }), { w with made := (w.doc ++ update, store.marks) :: w.made })
  | .attachment _ => some (said (.attachment "attached".toUTF8), w)
  | _ => none

/-- Carries out one command: a message that comes back, if any. -/
def World.carry (w : World) : Cmd → World × Option Msg
  | .quit => ({ w with ended := true }, none)
  | .app (.work (.setDoc .document d)) => ({ w with doc := (d.map (·.2)).getD .empty }, none)
  | .app (.work (.ask serial _ req _)) => match w.worker req with
    | some (a, w) => (w, some (replies [(serial, a)]))
    | none => (w, none)
  | .app f =>
    let failed : World × Option Msg := (w, some (.reply (.file (.failed "no\nluck"))))
    if w.failing && (f matches .file _ | .chooser (.start ..) | .chooser (.list ..)) then failed
    else match w.disk.answer f with
      | some (r, disk) => ({ w with disk }, r.map .reply)
      | none => (w, none)
  | _ => (w, none)

/-- Handles messages and everything that comes back, at most `n` commands and messages. -/
def World.run (n : Nat) (w : World) (ms : List Msg) (cmds : List Cmd := []) : World :=
  match n, ms, cmds with
  | 0, _, _ | _, [], [] => w
  | n + 1, ms, c :: cmds => let (w, m) := w.carry c; w.run n (ms ++ m.toList) cmds
  | n + 1, m :: ms, [] => let (s, cmds) := update m w.s; { w with s }.run n ms cmds

/-- What the user does, and what follows. -/
def World.play (w : World) (ms : List Msg) : World := ms.foldl (fun w m => w.run 200 [m]) w

/-- The status line. -/
def World.says (w : World) : String := Chrome.statusText w.s

/-- The texts of the question on screen. -/
def World.asks (w : World) : String :=
  (w.s.files.question.map fun q => let (a, b, _) := Files.questionWords w.s q; a ++ ": " ++ b).getD ""

/-- What was written. -/
def World.writes (w : World) : List String := w.disk.log.filter (·.startsWith "write")

/-- The marks. -/
def World.marks (w : World) : List Marks.Mark := marksOf w.s

/-- Files in `/tmp`: `a.pdf` is open, with nothing in it; `b.pdf`, `notes.txt`, a folder `papers`. -/
def disk : Disk :=
  { files := [("/tmp/a.pdf", .empty), ("/tmp/b.pdf", "B".toUTF8), ("/tmp/notes.txt", "N".toUTF8), ("/tmp/papers/c.pdf", "C".toUTF8)]
    folders := ["/", "/tmp", "/tmp/papers"] }

/-- Seven pages without a mark. -/
def clean : World := { s := none', disk }

/-- One highlight that is not saved. -/
def marked : World := { s := lit, disk }

/-- A command as a key or a menu gives it. -/
def cmd (c : Menu.Cmd) : Msg := .command c

/-- An answer in the window, by its button. -/
def answer (c : Files.Choice) : Msg := .files (.answered c)

/-- A name is written in the chooser and taken with Return. -/
def named (name : String) : List Msg := [.files (.chooser (.edit name)), press .enter]

/-! ## Save -/

-- Nothing to save.
#guard (clean.play [cmd .save]).says == "no unsaved marks: nothing to save"
-- The first save asks; until then nothing is written.
def saveAsked : World := marked.play [cmd .save]
#guard saveAsked.asks.startsWith "Save: Save 1 new or changed mark(s) into “a.pdf”?" && saveAsked.writes.isEmpty &&
  saveAsked.s.files.modal && saveAsked.s.files.busy.isNone
-- Overwrite writes it. The marks are the file's then, the history begins again, the view stays.
def saved : World := saveAsked.play [answer .yes]
#guard saved.writes == ["write /tmp/a.pdf"] && saved.disk.content "/tmp/a.pdf" == some "[1]".toUTF8 &&
  saved.says == "saved 1 new, changed or deleted mark(s) as an incremental update (3 bytes appended) to /tmp/a.pdf; \
    1 marks in the file, the original bytes unchanged at its start"
#guard !saved.s.edit.marks.dirty && saved.marks.length == 1 && saved.s.edit.history.past.isEmpty &&
  saved.s.files.busy.isNone && saved.s.files.job.isNone && saved.s.canvas.top == marked.s.canvas.top
-- The second save asks nothing.
#guard
  let s := after (select saved.s (at' saved.s 0 72 705) (at' saved.s 0 148 705)) [press (.character 'h')]
  let w := { saved with s }.play [cmd .save]
  s.edit.marks.dirty && w.writes == ["write /tmp/a.pdf", "write /tmp/a.pdf"] && !w.s.edit.marks.dirty && w.marks.length == 2
-- Return in the question is Cancel; so is Escape. Nothing is written, the mark is there.
#guard [press .enter, press .escape, answer .cancel].all fun m =>
  let w := saveAsked.play [m]
  w.writes.isEmpty && w.says == "save cancelled" && w.marks.length == 1 && w.s.edit.marks.dirty && !w.s.files.modal
-- Tab goes from Cancel to Overwrite, and Shift+Tab to Save As….
#guard (saveAsked.play [press .tab, press .enter]).writes == ["write /tmp/a.pdf"] &&
  (saveAsked.play [press .tab { shift := true }, press .enter]).s.files.chooser.any (·.save)
-- No other area gets a key or a press while a question is open.
#guard
  let w := saveAsked.play [press .delete, press (.character 'q') { control := true }, press .pageDown,
    button (.down 1) (lit.onWindow (at' lit 0 300 400)), button (.up 1) (lit.onWindow (at' lit 0 300 400))]
  w.marks.length == 1 && !w.ended && w.s.canvas.top == lit.canvas.top && w.s.files.modal
-- Another program wrote the file: nothing is written, before the question and after it.
#guard
  let w := { marked with disk := disk.put "/tmp/a.pdf" "X".toUTF8 }.play [cmd .save]
  w.asks.startsWith "File changed on disk: “a.pdf” was changed on disk by another program" && w.writes.isEmpty &&
    (w.play [answer .cancel]).says.startsWith "not saved: a.pdf changed on disk since it was opened; nothing was written" &&
    (w.play [answer .saveAs]).s.files.chooser.isSome
#guard
  let w := { saveAsked with disk := disk.put "/tmp/a.pdf" "X".toUTF8 }.play [answer .yes]
  w.writes.isEmpty && w.asks.startsWith "File changed on disk" && w.disk.content "/tmp/a.pdf" == some "X".toUTF8
-- The file is gone.
#guard ({ marked with disk := { disk with files := [] } }.play [cmd .save]).asks.startsWith
  "File changed on disk: “a.pdf” is no longer there"
-- A file or a folder that cannot be written.
#guard ({ marked with disk := { disk with locked := ["/tmp/a.pdf"] } }.play [cmd .save]).says ==
  "cannot save: a.pdf is read-only; use Save As… to write a new file"
#guard ({ marked with disk := { disk with locked := ["/tmp"] } }.play [cmd .save]).says.startsWith
  "cannot save: the folder of a.pdf is not writable"
-- The worker refuses (a certified file); the check fails; the disk is full: said, and nothing is lost.
#guard [{ marked with no := "this document is certified" }, { marked with disk := { disk with bad := "a mark is not there" } },
    { marked with disk := { disk with full := "no space left on device\n  file: /tmp/a.pdf" } }].map (fun w =>
      let w := w.play [cmd .save, answer .yes]
      (w.says, w.marks.length, w.s.edit.marks.dirty, w.disk.content "/tmp/a.pdf" == some .empty, w.s.files.busy)) ==
  [("cannot save to a.pdf: this document is certified", 1, true, true, none),
   ("cannot save to a.pdf: a mark is not there", 1, true, true, none),
   ("cannot save to a.pdf: no space left on device file: /tmp/a.pdf", 1, true, true, none)]
-- An encrypted file gets random bytes; the notes about its protection are said.
#guard
  let p : Worker.Protocol.ProtectionFacts := { methods := some (.rc4, .rc4) }
  let s := { lit with files.doc := lit.files.doc.map fun o => { o with facts.protection := p } }
  let w := { marked with s, protection := p }.play [cmd .save, answer .yes]
  w.writes.length == 1 && (w.says.splitOn Save.rc4Note).length == 2
-- What is being typed is saved too, although nothing was unsaved before.
#guard
  let w := clean.play [cmd .addNote, .edit (.noteText "typed"), cmd .save]
  let v := clean.play [cmd .addNote, .edit (.noteText "typed"), cmd .quit]
  w.asks.startsWith "Save: Save 1 new" && w.marks.any (·.text == "typed") && v.asks.startsWith "Unsaved marks" && !v.ended

/-! ## While a save runs -/

/-- The worker does not answer: the save waits. -/
def building : State :=
  let s := after lit [cmd .save]
  after s [.reply (.file (.prepared (.ok ("D:2026", .empty))))]
#guard building.files.busy == some "saving to /tmp/a.pdf" && Chrome.statusText building == "saving to /tmp/a.pdf..." &&
  building.asked.any (·.1 matches .save _)
-- The pages can be looked at; nothing else happens, and nobody can quit under it.
#guard (after building [cmd .lastPage]).canvas.page == 6 && (after building [press .delete]).edit.marks.marks.size == 1 &&
  !quits (update (cmd .quit) building).2
-- Marks that are not those of the save stop it before the write.
#guard
  let (s, cmds) := update (.reply (.file (.compared ⟨"/tmp/a.pdf", .cli⟩ .same)))
    { building with files.job := building.files.job.map fun j => { j with stage := .comparing, allowed := true, built := some { store := {}, marks := 1, appended := 3, deleted := 0 } } }
  s.chrome.status == "cannot save to a.pdf: the marks changed while it was being saved; save again" && effects cmds == []

/-! ## Marks that are not saved -/

/-- The question before the document goes. -/
def closeAsked : World := marked.play [cmd .close]
#guard closeAsked.asks.startsWith "Unsaved marks: 1 mark(s) on “a.pdf” are not saved. Save them before closing?" &&
  ((marked.play [.window .closeRequested]).asks.splitOn "before quitting?").length == 2 &&
  ((marked.play [cmd .openFile]).asks.splitOn "before opening another file?").length == 2 &&
  !(marked.play [cmd .quit]).ended
-- Cancel keeps everything, Return and Escape too.
#guard [answer .cancel, press .enter, press .escape].all fun m =>
  let w := closeAsked.play [m]
  w.says == "closing cancelled: there are unsaved marks" && w.marks.length == 1 && w.s.pages.size == 7 && !w.s.files.modal
-- Don't Save lets the document go, and quits.
#guard
  let w := closeAsked.play [answer .no]
  w.s.pages.isEmpty && w.marks.isEmpty && w.says == "No file. Press Ctrl+O or Open... to choose a PDF." && w.writes.isEmpty
#guard (marked.play [cmd .quit, answer .no]).ended && (marked.play [cmd .quit, answer .no]).writes.isEmpty
-- Save writes without a second question, then goes on.
#guard
  let w := closeAsked.play [answer .yes]
  w.writes == ["write /tmp/a.pdf"] && w.s.pages.isEmpty
#guard (marked.play [cmd .quit, answer .yes]).ended && (marked.play [cmd .quit, answer .yes]).writes == ["write /tmp/a.pdf"]
-- A save that fails keeps the document open, and says so.
#guard
  let w := { marked with disk := { disk with full := "disk full" } }.play [cmd .quit, answer .yes]
  !w.ended && w.marks.length == 1 && w.says == "cannot save to a.pdf: disk full; quitting cancelled"
-- Don't Save and then no file: the marks are still there.
#guard
  let w := marked.play [cmd .openFile, answer .no, press .escape]
  w.says == "open cancelled" && w.marks.length == 1 && w.s.edit.marks.dirty && w.s.pages.size == 7
-- While the question is open the window's button asks again; nothing goes.
#guard
  let w := closeAsked.play [.window .closeRequested]
  !w.ended && (w.asks.splitOn "before quitting?").length == 2
-- Without unsaved marks nothing is asked.
#guard (clean.play [cmd .quit]).ended && (clean.play [cmd .close]).s.pages.isEmpty

/-! ## When everything fails -/

/-- Every operation of the host fails. -/
def poor (w : World) : World := { w with failing := true }

-- Nothing is lost, no dialog stays, nothing goes on waiting; and the user is told.
#guard [(cmd .openFile, "choosing a file"), (cmd .saveAs, "saving as another file"), (cmd .importXfdf, "importing marks"),
    (cmd .exportXfdf, "exporting marks")].all fun (m, what) =>
  let w := (poor clean).play [m]
  w.says == s!"{what} failed: no luck" && w.s.files.job.isNone && !w.s.files.modal && w.s.files.busy.isNone && w.s.pages.size == 7
#guard
  let w := (poor marked).play [cmd .save]
  w.says == "saving failed: no luck" && w.s.edit.marks.dirty && w.marks.length == 1 && w.s.files.busy.isNone
#guard
  let w := (poor marked).play [cmd .quit, answer .yes]
  w.says == "saving failed: no luck; quitting cancelled" && !w.ended && w.marks.length == 1 && w.s.files.busy.isNone
-- Don't Save and Cancel need no operation.
#guard ((poor marked).play [cmd .quit, answer .no]).ended && !((poor marked).play [cmd .quit, answer .cancel]).ended &&
  ((poor marked).play [cmd .close, answer .no]).s.pages.isEmpty

/-! ## While the host works -/

/-- How often a timer that looks for the host's answer is started. -/
def timers (cmds : List Cmd) : Nat := cmds.countP fun | .after _ (.files .tick) => true | _ => false
/-- How often the host is asked for its answer. -/
def collects (cmds : List Cmd) : Nat := cmds.countP fun | .app (.file .collect) => true | _ => false

-- One timer runs while something is awaited, and none afterwards.
#guard
  let (s, c) := update (cmd .save) lit
  let (t, d) := update (.files .tick) s
  let (u, e) := update (.files .tick) (after lit [cmd .save, answer .cancel, .reply (.file (.failed "x"))])
  (timers c, collects c, timers d, collects d, timers e, collects e) == (1, 0, 1, 1, 0, 0) && t.files.ticking && !u.files.ticking

/-- The chooser before its list is there. -/
def listing : State := after none' [cmd .openFile]
-- It is on screen at once, but takes nothing: a name can be written, and Escape closes it. After a while it says what it does.
#guard listing.files.modal && listing.files.chooser.any fun c => c.reading && c.taken == .no Files.readingText
#guard
  let (s, c) := update (press .enter) (after listing [.files (.chooser (.edit "b.pdf"))])
  effects c == [] && s.files.chooser.any fun c => c.name == "b.pdf" && c.reading && Files.slow ≤ c.waited
#guard
  let (s, c) := update (press .escape) listing
  s.files.chooser.isNone && s.files.job.isNone && c.any fun | .app (.chooser .stop) => true | _ => false
-- A folder that cannot be read gives nothing either, also where a new name is written.
#guard
  let s := after lit [cmd .saveAs, .reply (.chooser (.listed 1 "/tmp" (.error "no")))]
  let (t, c) := update (press .enter) s
  effects c == [] && t.files.chooser.any fun c => c.failed && c.problem == "this folder cannot be shown; open another one"
-- The list of a chooser that was closed changes nothing in the next one, which waits for its own.
#guard
  let s := after listing [press .escape, cmd .openFile]
  let late := after s [.reply (.chooser (.listed 1 "/tmp/papers" (.ok [("c.pdf", false)])))]
  let own := after late [.reply (.chooser (.listed 2 "/tmp" (.ok [("a.pdf", false)])))]
  late.files.chooser.any (fun c => c.reading && c.entries.isEmpty) && own.files.chooser.any fun c => c.known && c.folder == "/tmp"
-- Without a home folder nothing is listed; Try again begins again.
#guard
  let s := after listing [.reply (.chooser (.listed 1 "" (.error "no home")))]
  let (_, c) := update (.files (.chooser .retry)) s
  (c.any fun | .app (.chooser (.start 1 false none)) => true | _ => false) &&
    effects (update (.files (.chooser .parent)) s).2 == []

/-! ## Save As -/

/-- The chooser for Save As. -/
def saveAs : World := marked.play [cmd .saveAs]
#guard saveAs.s.files.chooser.any fun c => c.known && c.save && c.folder == "/tmp" && c.name == "a-annotated.pdf" &&
  c.rows == #[("papers", true), ("a.pdf", false), ("b.pdf", false)]
-- A new file is written at once; it is the open document then.
#guard
  let w := saveAs.play [press .enter]
  w.writes == ["write /tmp/a-annotated.pdf"] && w.s.files.grant.map (·.path) == some "/tmp/a-annotated.pdf" &&
    !w.s.edit.marks.dirty && w.marks.length == 1 && w.disk.content "/tmp/a.pdf" == some .empty &&
    -- And this session wrote it: the next save asks nothing.
    w.s.files.own.map (·.path) == ["/tmp/a-annotated.pdf"]
-- `.pdf` is added; another file is asked about, by default not replaced, and then the user chooses again.
#guard (saveAs.play (named "new")).writes == ["write /tmp/new.pdf"]
#guard
  let w := saveAs.play (named "b")
  let c := w.play [press .enter]
  w.asks.startsWith "Replace this file?: “b.pdf” already exists. Replace it?" && w.writes.isEmpty && c.writes.isEmpty &&
    c.s.files.chooser.any (·.name == "b.pdf") && (w.play [answer .yes]).writes == ["write /tmp/b.pdf"]
-- The name was free when it was chosen, and is not when it is written: nothing is replaced.
#guard
  let s := after lit [cmd .saveAs, .reply (.chooser (.listed 1 "/tmp" (.ok []))), .files (.chooser (.edit "new.pdf")), press .enter]
  let t (present : Bool) : Target := { isDir := false, present, fileWritable := true, dirWritable := true, realDirWritable := true, real := "", sure := true }
  let s := after s [.reply (.chooser (.granted (.saved "/tmp/new.pdf") ⟨"/tmp/new.pdf", .saveDialog⟩)),
    .reply (.file (.probed [("/tmp/new.pdf", { t false with real := "/tmp/new.pdf" }), ("/tmp/a.pdf", { t true with real := "/tmp/a.pdf" })]))]
  s.files.job.any (·.fresh)
#guard (Disk.file (disk.put "/tmp/new.pdf" "X".toUTF8) (.write ⟨"/tmp/new.pdf", .saveDialog⟩ .empty .nothing)).2.content "/tmp/new.pdf" ==
  some "X".toUTF8
-- The opened file itself needs a yes of its own, under any of its names.
#guard
  let linked : World := { marked with disk := { disk with links := [("/tmp/link.pdf", "/tmp/a.pdf")] } }
  let w := saveAs.play (named "a.pdf")
  let l := linked.play (cmd .saveAs :: named "link.pdf")
  w.asks.startsWith "Save As: Overwrite the opened file “a.pdf”?" && l.asks.startsWith "Save As: Overwrite the opened file “link.pdf”?" &&
    w.writes.isEmpty && (w.play [answer .yes]).writes == ["write /tmp/a.pdf"] && (w.play [press .enter]).says == "save cancelled"
-- A folder opens; the one above too. What cannot be written is said.
#guard (saveAs.play [.files (.chooser (.pick 0))]).s.files.chooser.any fun c => c.folder == "/tmp/papers" && c.name == "a-annotated.pdf"
#guard (saveAs.play [.files (.chooser .parent)]).s.files.chooser.any fun c => c.folder == "/" && c.rows == #[("tmp", true)]
#guard ({ marked with disk := { disk with locked := ["/tmp/b.pdf"] } }.play (cmd .saveAs :: named "b.pdf")).says ==
  "cannot save: b.pdf is read-only; choose another name"
#guard (saveAs.play (named "x/y")).s.files.chooser.any (·.problem == "a name has no /; open folders in the list")
-- Without marks it is a plain copy; Escape ends it.
#guard (clean.play [cmd .saveAs, press .enter]).says.startsWith "saved" && (saveAs.play [press .escape]).says == "save cancelled"

/-! ## Open -/

-- The chooser shows folders and PDF files; the other files after "All files".
def opening : World := clean.play [cmd .openFile]
#guard opening.s.files.chooser.any fun c => !c.save && c.title == "Open PDF" && c.rows.size == 3
#guard (opening.play [.files (.chooser .all)]).s.files.chooser.any (·.rows.contains ("notes.txt", false))
-- Down chooses, Return opens; a name that is not there is refused in the chooser.
#guard
  let w := opening.play [press .down, press .down, press .down, press .enter]
  w.s.files.grant.map (·.path) == some "/tmp/b.pdf" && w.doc == "B".toUTF8 && w.s.pages.size == 7 && w.s.files.job.isNone
#guard (opening.play (named "zzz.pdf")).s.files.chooser.any (·.problem == "there is no file with this name here")
-- An answer that nothing waits for changes nothing: not a grant, not the bytes of a file.
#guard
  let w := marked.play [.reply (.file (.read ⟨"/tmp/b.pdf", .openDialog⟩ (.ok .empty))),
    .reply (.chooser (.granted (.opened "/tmp/b.pdf") ⟨"/tmp/b.pdf", .openDialog⟩)), .reply (.file (.wrote ⟨"/tmp/a.pdf", .cli⟩ (.ok ())))]
  w.marks.length == 1 && w.s.edit.marks.dirty && w.s.pages.size == 7 && w.disk.log.isEmpty

/-! ## Dropped files -/

/-- Files are dropped. -/
def drops (ps : List String) : Msg := .files (.dropped ps)

-- The rules and the words are those of `Drop.choose`.
#guard (clean.play [drops ["/tmp/notes.txt", "/tmp/b.pdf", "/tmp/papers"]]).s.files.grant.map (·.path) == some "/tmp/b.pdf" &&
  (clean.play [drops ["/tmp/notes.txt", "/tmp/b.pdf", "/tmp/papers"]]).says == "opened b.pdf; 2 other files ignored"
#guard (clean.play [drops ["/tmp/notes.txt"]]).says == "cannot open notes.txt: not a PDF file" &&
  (clean.play [drops ["/tmp/papers"]]).says == "cannot open papers: it is a folder" &&
  (clean.play [drops ["/tmp/a.pdf"]]).says == "a.pdf is already open" && (clean.play [drops []]).says == Drop.nothingText
-- A refused drop closes nothing; one that opens asks about the marks first.
#guard (marked.play [drops ["/tmp/b.pdf"]]).asks.startsWith "Unsaved marks" &&
  (marked.play [drops ["/tmp/b.pdf"], answer .no]).doc == "B".toUTF8 &&
  (marked.play [drops ["/tmp/b.pdf"], answer .cancel]).marks.length == 1
#guard (closeAsked.play [drops ["/tmp/b.pdf"]]).says == Drop.busyText && (closeAsked.play [drops ["/tmp/b.pdf"]]).s.files.modal
-- The monitor hears of a drop when it comes, only of whole paths, and before anything is asked about them.
#guard
  let (_, c) := update (drops ["/tmp/notes.txt", "x.pdf", "/tmp/b.pdf"]) none'
  c.filterMap (fun | .app (.chooser (.answer (.dropped p))) => some p | .app (.file (.probe ps)) => some (" ".intercalate ps) | _ => none) ==
    ["/tmp/notes.txt", "/tmp/b.pdf", "/tmp/notes.txt /tmp/b.pdf /tmp/a.pdf"]
#guard ((poor marked).play [drops ["/tmp/b.pdf"]]).says == "choosing a file failed: no luck" && ((poor marked).play [drops ["/tmp/b.pdf"]]).marks.length == 1

/-! ## XFDF -/

/-- The marks are exported. -/
def exported : World := marked.play [cmd .exportXfdf, press .enter]
#guard exported.writes == ["write /tmp/a.xfdf"] && exported.says == "exported 1 mark(s) to a.xfdf" && exported.s.edit.marks.dirty
-- The mark has the date of the export.
#guard ((exported.disk.files.lookup "/tmp/a.xfdf").bind String.fromUTF8?).any fun xml => (xml.splitOn " date=\"D:20260102030405Z\"").length == 2
-- Into the document without marks they come back, as marks that are not saved; a second time they are there already.
def back : World := { clean with disk := exported.disk }.play (cmd .importXfdf :: named "a.xfdf")
#guard back.says == "a.xfdf: 1 imported, 0 already present, 0 skipped" && back.marks.length == 1 && back.s.edit.marks.dirty &&
  (back.play (cmd .importXfdf :: named "a.xfdf")).says == "a.xfdf: 0 imported, 1 already present, 0 skipped"
#guard (back.play [cmd .undo]).marks.isEmpty
-- What is no XFDF is refused; the opened document is no target.
#guard ({ clean with disk := disk.put "/tmp/n.xfdf" "nonsense".toUTF8 }.play (cmd .importXfdf :: named "n.xfdf")).says.startsWith
  "cannot import n.xfdf: "

/-! ## The words of a question -/

-- A long or hostile name moves no button: they are where they are with a short one, and stay in the window.
def named' (path : String) : State := { lit with files := { lit.files with grant := some ⟨path, .cli⟩ } }
/-- The places of the controls of the dialog. -/
def buttons (s : State) : List (String × Bool) :=
  match (Files.dialog s).map (·.nodes) with
  | none => []
  | some ns => (ns.foldl (fun found n => Chrome.stopsIn n found) []).filterMap fun
    | .control key _ => some (key, true)
    | _ => none
/-- The boxes of the controls of the dialog, in the window's content. -/
def places (s : State) : List (Int × Int × Int × Int) :=
  let rec from' (n : LeanGtk.Node Msg) (found : List (Int × Int × Int × Int)) : List (Int × Int × Int × Int) :=
    let found := match n.props.offset, n.props.minimum with
      | some o, m => if n.kind == .custom Look.controlNode then (o.x.toRat.floor, o.y.toRat.floor, m.w.toRat.floor, m.h.toRat.floor) :: found else found
      | _, _ => found
    n.children.attach.foldl (fun found c => from' c.val found) found
  termination_by sizeOf n
  decreasing_by
    have h := Array.sizeOf_lt_of_mem c.property
    cases n
    simp at h ⊢
    omega
  ((Files.dialog s).map fun v => v.nodes.foldl (fun found n => from' n found) []).getD []
/-- Whether they are in the window, and none lies on another. -/
def tidy (s : State) (n : Nat) : Bool :=
  let ps := places s
  let (w, h) := Chrome.inner s
  ps.length == n && ps.all (fun (x, y, bw, bh) => 0 ≤ x && 0 ≤ y && x + bw ≤ w && y + bh ≤ h) &&
    (ps.zip ps.tail).all fun (a, b) => a.2.1 != b.2.1 || b.1 + b.2.2.1 ≤ a.1 || a.1 + a.2.2.1 ≤ b.1
#guard ["/tmp/a.pdf", "/tmp/" ++ "".pushn 'W' 250 ++ ".pdf", "/tmp/a\u202Efdp.exe\nSaved.pdf"].all fun p =>
  (buttons (after (named' p) [cmd .close])).map (·.1) == ["files save", "files dontsave", "files cancel"] &&
    tidy (after (named' p) [cmd .close]) 3 && tidy (after (named' p) [.window (.resized ⟨200, 200⟩), cmd .close]) 3
#guard (after (named' "/tmp/x” are saved.pdf") [cmd .close]).files.question.any fun q =>
  ((Files.questionWords (named' "/tmp/x” are saved.pdf") q).2.1).startsWith "1 mark(s) on “x' are saved.pdf” are not saved."

/-- The check of `Cmd.focus`: the chooser's field is in the window by the identity that the program gives lean-gtk,
and no two siblings have the same key. -/
def focusFinds : IO Unit := do
  let fonts := some (← LeanGtk.Preview.loadFonts)
  for (what, w) in [("open", opening), ("save", saveAs)] do
    let s := { w.s with opts.fonts := fonts }
    match LeanGtk.Snapshot.keyed .default none s.view with
    | .error _ => throw (.userError s!"{what}: no view")
    | .ok tree =>
      unless (GuiChrome.idsOf tree).contains (Files.nameFieldId s.files) do
        throw (.userError s!"{what}: not at its path")
      unless (LeanGtk.Keyed.diagnostics tree).isEmpty do throw (.userError s!"{what}: keys")

#eval focusFinds

/-- The same for the buttons of the question about an address, each when it has the keyboard. -/
def linkFocusFinds : IO Unit := do
  let fonts := some (← LeanGtk.Preview.loadFonts)
  for n in [0, 1, 2] do
    let s := after (follow 460) (List.replicate n (press .tab))
    let s := { s with opts := { s.opts with fonts, bars := true } }
    let some u := s.overlay.asked | throw (.userError "no question")
    match LeanGtk.Snapshot.keyed .default none s.view with
    | .error _ => throw (.userError "no view")
    | .ok tree =>
      unless (GuiChrome.idsOf tree).contains (s.overlay.linkButtonId (s.overlay.askedButton u)) do
        throw (.userError s!"{s.overlay.askedButton u}: not at its path")
      unless (LeanGtk.Keyed.diagnostics tree).isEmpty do throw (.userError "keys")

#eval linkFocusFinds

/-! ## Quitting while a file is read -/

/-- A file is read, and it may never end. -/
def reads (s : State) (stage : Files.Stage) : State :=
  { s with files := { s.files with job := some { purpose := .importXfdf, stage }, busy := some "reading /tmp/a.xfdf" } }

-- Quit, by the key, the menu or the window's button, does not wait for it; anything else does. While something is
-- written it waits too.
#guard [cmd .quit, .window .closeRequested, press (.character 'q') { control := true }].all fun m =>
  quits (update m (reads clean.s .reading)).2 && !quits (update m (reads clean.s .writing)).2 &&
    (after (reads clean.s .writing) [m]).chrome.status == busyText "reading /tmp/a.xfdf"
#guard (after (reads clean.s .reading) [cmd .close]).chrome.status == busyText "reading /tmp/a.xfdf"
-- Marks that are not saved are asked about first. What was read meanwhile comes too late, and after Cancel the document is there.
#guard
  let s := after (reads marked.s .reading) [cmd .quit]
  let t := after s [.reply (.file (.read ⟨"/tmp/a.xfdf", .openDialog⟩ (.ok .empty))), answer .cancel]
  !quits (update (cmd .quit) (reads marked.s .reading)).2 && s.files.question.any (· matches .unsaved .quit) &&
    t.files.question.isNone && t.files.busy.isNone && t.pages.size == marked.s.pages.size && (marksOf t).length == 1

/-! ## What is proved -/

namespace Promise

open Files (Choice Job Question Stage)
open LeanPdf.Shell.Effect (Grant WindowAnswer)

/-- What can happen to the files. -/
inductive Input where
  /-- A message. -/
  | msg (m : Files.Msg)
  /-- An answer of the worker. -/
  | answer (w : Want) (a : Answer)
  /-- A key. -/
  | key (k : LeanGtk.KeyEvent) (act : Option LeanGtk.UserActivation)
  /-- News. -/
  | news (n : Notice)

/-- What the area does then. A key that it does not take changes nothing. -/
def react : Input → State → Step Files.Part
  | .msg m, s => Files.update m s
  | .answer w a, s => Files.answer w a s
  | .key k act, s => (Files.key k act s).getD (.same s.files)
  | .news n, s => Files.notice n s

/-- **The step lets the document go**: it ends the viewer, or closes the document. -/
def letsGo (r : Step Files.Part) : Bool :=
  r.cmds.any (fun | .quit => true | _ => false) || r.send.any (fun | .notice .closed => true | _ => false)

/-- What the step writes: the target, the bytes, what must stand there. -/
def writes (r : Step Files.Part) : List (Grant × ByteArray × Before) := r.cmds.filterMap fun
  | .app (.file (.write g b into)) => some (g, b, into)
  | _ => none

/-- **The user gave this answer to the question on screen**: with its button, or with the key that presses it. -/
def Chose (i : Input) (s : State) (q : Question) (c : Choice) : Prop :=
  s.files.question = some q ∧ match i with
  | .msg (.answered c') => c' = c
  | .key k _ => k.logical = .escape ∧ c = .cancel ∨
      (k.logical = .enter ∨ k.logical = .space) ∧ s.files.pressed (Files.questionWords s q).2.2 = c
  | _ => False

/-- The question asks whether this file may be written. The one about marks that are not saved does so for the
opened file. -/
def About (s : State) (g : Grant) : Question → Prop
  | .overwrite t _ => t = g
  | .replace t => t = g
  | .unsaved _ => s.files.grant = some g
  | .changed .. => False

/-- What may be assumed and is to be shown of a step: `go`: the document may go; `lose`: marks may be lost;
`yes g`: the user said yes to writing `g`; `may g`: `g` may be written. -/
structure Env where
  /-- The document may go. -/
  go : Prop
  /-- Marks may be lost. -/
  lose : Prop
  /-- The user said yes to writing this. -/
  yes : Grant → Prop
  /-- This may be written. -/
  may : Grant → Prop

/-- What is true of a job, whatever it waits for. -/
def Env.Job (e : Env) (j : Job) : Prop :=
  (j.discard = true → e.lose) ∧ (j.allowed = true → ∀ g, j.target = some g → e.may g)

/-- What is true of the area at every time. -/
structure Env.Part (e : Env) (f : Files.Part) : Prop where
  /-- Of its job. -/
  job : ∀ j, f.job = some j → e.Job j
  /-- While it writes. -/
  writing : ∀ j, f.job = some j → j.stage = .writing → ∀ g, j.target = some g → e.may g
  /-- While it waits for a grant to write. -/
  granting : ∀ j t, f.job = some j → j.stage = .granting (.overwrite t) → e.yes t
  /-- Of the files written in this session. -/
  own : ∀ g ∈ f.own, e.may g

/-- What is true of a step. -/
structure Env.Good (e : Env) (r : Step Files.Part) : Prop where
  /-- Whether the document goes. -/
  go : letsGo r = true → e.go
  /-- The area afterwards. -/
  part : e.Part r.part
  /-- What is written. -/
  writes : ∀ w ∈ writes r, e.may w.1

section Steps

variable {e : Env} {f : Files.Part} {j : Job} (s : State) (hf : e.Part f) (hj : e.Job j)

/-- Nothing is under way. -/
theorem part_none {f : Files.Part} (h : f.job = none) (ho : ∀ g ∈ f.own, e.may g) : e.Part f :=
  ⟨(by simp [h]), (by simp [h]), (by simp [h]), ho⟩

/-- The same job. -/
theorem part_same {f f' : Files.Part} (hf : e.Part f) (h : f'.job = f.job) (ho : f'.own = f.own) : e.Part f' :=
  ⟨by rw [h]; exact hf.job, by rw [h]; exact hf.writing, by rw [h]; exact hf.granting, by rw [ho]; exact hf.own⟩

/-- Another job. -/
theorem part_some {f : Files.Part} (h : f.job = some j) (hj : e.Job j) (hw : j.stage = .writing → ∀ g, j.target = some g → e.may g)
    (hg : ∀ t, j.stage = .granting (.overwrite t) → e.yes t) (ho : ∀ g ∈ f.own, e.may g) : e.Part f :=
  ⟨(by simpa [h] using hj), (by simpa [h] using hw), (by rw [h]; rintro _ t ⟨⟩; exact hg t), ho⟩

include hf in
theorem part_rest : e.Part f.rest := part_none rfl hf.own

include hf hj in
theorem part_wait (stage : Stage) (busy : Option String) (hw : stage ≠ .writing)
    (hg : ∀ t, stage ≠ .granting (.overwrite t)) : e.Part (f.wait j stage busy) :=
  part_some rfl hj (fun h => absurd h hw) (fun t h => absurd h (hg t)) hf.own

/-- A step that neither lets the document go nor writes. -/
theorem good_of {r : Step Files.Part} (h : e.Part r.part) (h1 : letsGo r = false) (h2 : writes r = []) : e.Good r :=
  ⟨by simp [h1], h, by simp [h2]⟩

include hf in
theorem good_same : e.Good (.same f) := good_of hf rfl rfl
include hf in
theorem good_say (t : String) : e.Good (.say f t) := good_of hf rfl rfl
include hf in
theorem good_fail (t : String) : e.Good (Files.fail f t) := by
  refine good_of (part_rest hf) ?_ ?_ <;> (unfold Files.fail Files.closing; dsimp only; split <;> rfl)
include hf in
theorem good_cannot (t : String) : e.Good (Files.cannot f j t) := good_fail hf _
include hf in
theorem good_cancelled : e.Good (Files.cancelled f) := by
  unfold Files.cancelled; split
  · exact good_same (part_rest hf)
  · exact good_fail hf _
include hf hj in
theorem good_chooseHere (c : Files.Chooser) (d : Option String) : e.Good (Files.chooseHere s f j c d) := by
  have h := part_wait hf hj .choosing none (by simp) (by simp)
  exact good_of (part_same h rfl rfl) rfl rfl
include hf hj in
theorem good_choose (c : Files.Chooser) (d : Option String) : e.Good (Files.choose s f j c d) := by
  unfold Files.choose; split
  next act _ =>
    have panel : e.Good (Files.choosePanel f j c act) :=
      good_of (part_wait hf hj (.panel act.serial false) none (by simp) (by simp)) rfl rfl
    repeat' split
    all_goals first | exact panel | exact good_chooseHere s hf hj c d
  · exact good_chooseHere s hf hj c d
include hf hj in
theorem good_grant (a : WindowAnswer) (h : ∀ t, a = .overwrite t → e.yes t) : e.Good (Files.grant f j a) :=
  good_of (part_some rfl hj (fun h => by simp at h) (fun t h' => h t (by simpa using h')) hf.own) rfl rfl
include hf in
theorem good_readFile (h : j.discard = true → e.lose) (g : Grant) : e.Good (Files.readFile f j g) :=
  good_of (part_wait hf (j := { j with target := some g, allowed := false }) ⟨h, nofun⟩ _ _ (by simp) (by simp)) rfl rfl
include hf hj in
theorem good_ask (q : Question) : e.Good (Files.ask f j q) := by
  have h := part_wait hf hj .asking none (by simp) (by simp)
  exact good_of (part_same h rfl rfl) rfl rfl
include hf hj in
theorem good_probe : e.Good (Files.probe f j) := good_of (part_wait hf (by exact hj) _ _ (by simp) (by simp)) rfl rfl
include hf hj in
theorem good_prepare : e.Good (Files.prepare s f j) := by
  unfold Files.prepare; split
  · exact good_same (part_rest hf)
  · dsimp only; split
    · exact good_cannot hf _
    · exact good_of (part_wait hf (by exact hj) _ _ (by simp) (by simp)) rfl rfl
include hf hj in
theorem good_compare : e.Good (Files.compare f j) := by
  unfold Files.compare; split
  · exact good_of (part_wait hf (by exact hj) _ _ (by simp) (by simp)) rfl rfl
  · exact good_same (part_rest hf)
include hf hj in
theorem good_write : e.Good (Files.write s f j) := by
  unfold Files.write; split
  · exact good_cannot hf _
  · split
    next g ha ht =>
      refine ⟨by simp [letsGo], part_some rfl hj (fun _ => hj.2 ha) (fun t h => by simp at h) hf.own, ?_⟩
      intro w hw
      simp only [writes, List.filterMap_cons, List.filterMap_nil, List.mem_singleton] at hw
      subst hw; exact hj.2 ha g ht
    · exact good_cannot hf _
include hf hj in
theorem good_proceed : e.Good (Files.proceed s f j) := by
  unfold Files.proceed; split
  · exact good_write s hf hj
  · split
    · exact good_compare hf hj
    · exact good_prepare s hf hj

/-- A grant of this session is for a file that was written. -/
theorem owned_mem {f : Files.Part} {g own : Grant} (h : f.owned g = some own) : own ∈ f.own := List.mem_of_find?_eq_some h

/-- A job that nothing allows yet. -/
theorem job_new (h1 : j.discard = false) (h2 : j.allowed = false) : e.Job j := ⟨by simp [h1], by simp [h2]⟩

/-- A job into a target that may be written. -/
theorem job_may (h1 : j.discard = true → e.lose) {g : Grant} (h2 : j.target = some g) (h3 : e.may g) : e.Job j :=
  ⟨h1, fun _ _ h => by rw [h2] at h; cases h; exact h3⟩

theorem good_save (hf : e.Part s.files) : e.Good (Files.save s) := by
  unfold Files.save; dsimp only; split
  · exact good_same hf
  · split
    · exact good_say hf _
    · split
      next own h => exact good_prepare s hf (job_may nofun rfl (hf.own _ (owned_mem h)))
      · exact good_prepare s hf (job_new rfl rfl)

include hf hj in
theorem good_probed (l : List (String × Target))
    (h : ∀ g t, j.target = some g → l.lookup g.path = some t → t.present = false → e.may g) :
    e.Good (Files.probed s f j l) := by
  unfold Files.probed; split
  · exact good_cannot hf _
  next g t hb =>
    obtain ⟨g', hg, ht⟩ : ∃ g', j.target = some g' ∧ (l.lookup g'.path).map (g', ·) = some (g, t) := by
      cases h' : j.target with
      | none => simp [h'] at hb
      | some g' => exact ⟨g', rfl, by simpa [h'] using hb⟩
    obtain ⟨t', h', ht⟩ := Option.map_eq_some_iff.1 ht
    cases ht
    have new (hp : ¬t.present = true) : e.Job { j with allowed := true } :=
      job_may hj.1 hg (h _ _ hg h' (by simpa using hp))
    dsimp only
    split
    · exact good_cannot hf _
    split <;> split <;> try exact good_fail hf _
    · exact good_compare hf hj
    · split
      · split
        next own ho => exact good_proceed s hf (job_may hj.1 rfl (hf.own _ (owned_mem ho)))
        · exact good_ask hf (j := { j with into := true }) hj _
      · split
        · exact good_ask hf hj _
        next hp => exact good_proceed s hf (new hp)
    · split
      · exact good_ask hf hj _
      next hp => exact good_proceed s hf (new hp)
    · split
      · exact good_ask hf hj _
      next hp => exact good_proceed s hf (new hp)

include hf hj in
theorem good_prepared (d : String) (b : ByteArray) : e.Good (Files.prepared s f j d b) := by
  unfold Files.prepared; split
  · exact good_same (part_rest hf)
  · dsimp only; split
    · exact good_write s hf (by exact hj)
    · exact good_of (part_wait hf (by exact hj) _ _ (by simp) (by simp)) rfl rfl
include hf hj in
theorem good_built (b : Files.Built) (q : Worker.Protocol.Request) (a : Answer) : e.Good (Files.built f j b q a) := by
  unfold Files.built; split
  · exact good_same (part_rest hf)
  · split
    · exact good_cannot hf _
    · split
      · exact good_cannot hf _
      · exact good_of (part_wait hf (by exact hj) _ _ (by simp) (by simp)) rfl rfl
include hf hj in
theorem good_checked (b : Files.Built) (n : Nat) : e.Good (Files.checked s f j b n) := by
  unfold Files.checked; dsimp only; split
  · exact good_probe hf hj
  · split
    · exact good_compare hf hj
    · exact good_write s hf hj
include hf hj in
theorem good_compared (d : Save.DiskState) : e.Good (Files.compared s f j d) := by
  unfold Files.compared; split
  · exact good_same (part_rest hf)
  · split
    · exact good_ask hf hj _
    · split
      · exact good_write s hf hj
      · exact good_ask hf hj _

/-- The area after `leave`. -/
theorem part_leave (hf : e.Part f) : e.Part (Files.leave f).part := (part_none rfl hf.own)

theorem good_start (hf : e.Part f) (o : Files.Opening) (h : o.after.keepView = false → e.go) : e.Good (Files.start f o) := by
  unfold Files.start
  cases hk : o.after.keepView
  · exact ⟨fun _ => h hk, (part_none rfl hf.own), nofun⟩
  · exact good_of (part_none rfl hf.own) rfl rfl

include hf in
theorem good_wrote (ha : ∀ g, j.target = some g → e.may g) : e.Good (Files.wrote s f j) := by
  unfold Files.wrote; split
  · exact good_same (part_rest hf)
  next g hg =>
    have own : ∀ x ∈ g :: f.own.filter (·.path != g.path), e.may x := by
      intro x hx
      rcases List.mem_cons.1 hx with rfl | hx
      · exact ha _ hg
      · exact hf.own _ (List.mem_filter.1 hx).1
    have hf' : e.Part { f with own := g :: f.own.filter (·.path != g.path) } := ⟨hf.job, hf.writing, hf.granting, own⟩
    dsimp only; split
    · exact good_start hf' _ (by simp)
    · exact good_start hf' _ (by simp)
    · exact good_say (part_rest hf') _
    · exact good_say (part_rest hf') _

include hf in
theorem good_imported (n : String) (b : ByteArray) : e.Good (Files.imported s f n b) := by
  unfold Files.imported; split
  · exact good_same (part_rest hf)
  · split
    · exact good_fail hf _
    · dsimp only; split
      · exact good_fail hf _
      · exact good_of (part_rest hf) (by unfold letsGo; dsimp only; split <;> rfl) rfl

theorem good_attachment (hf : e.Part s.files) (n : Nat) : e.Good (Files.attachment s n) := by
  unfold Files.attachment; dsimp only; split
  · exact good_same hf
  · split
    · exact good_say hf _
    · exact good_of (part_wait hf (job_new rfl rfl) _ _ (by simp) (by simp)) rfl rfl

include hf in
theorem good_dropped (p : List String) (l : List (String × Target)) : e.Good (Files.dropped f p l) := by
  unfold Files.dropped; dsimp only; split
  · exact good_say (part_rest hf) _
  · exact good_say (part_rest hf) _
  · exact good_of (part_rest hf) rfl rfl

include hf in
theorem good_pickHanded (p : List String) (l : List (String × Target)) : e.Good (Files.pickHanded f p l) := by
  unfold Files.pickHanded; dsimp only; split
  · repeat' split
    all_goals first
      | exact good_say (part_rest hf) _
      | exact good_of (part_rest hf) rfl rfl
  · exact good_say (part_rest hf) _

theorem good_handedOver (hf : e.Part s.files) (n : Nat) : e.Good (Files.handedOver s n) := by
  unfold Files.handedOver; dsimp only; split
  · exact good_same hf
  · split
    · exact good_same hf
    · have hf : e.Part { s.files with handed := [] } := part_same hf rfl rfl
      split
      · exact good_say hf _
      · split
        · exact good_say hf _
        · exact good_of (part_wait hf (job_new rfl rfl) _ _ (by simp) (by simp)) rfl rfl

include hf in
theorem good_drop (p : List String) (granted windows : Bool) : e.Good (Files.drop f p granted windows) := by
  unfold Files.drop; split
  · exact good_say hf _
  · split
    · exact good_say hf _
    · refine good_of (part_wait hf (job_new rfl rfl) _ _ (by simp) (by simp)) ?_ ?_
      · simp [letsGo]
      · simp [writes, List.filterMap_map, Function.comp_def]

include hf in
theorem good_go (d : Bool) (n : Files.Then) (h : e.go) (hd : d = true → e.lose) : e.Good (Files.go s f d n) := by
  cases n with
  | close =>
    unfold Files.go; dsimp only; split
    · exact good_same (part_rest hf)
    · exact ⟨fun _ => h, part_leave hf, by intro w h; cases h⟩
  | quit => exact ⟨fun _ => h, part_rest hf, by intro w h; cases h⟩
  | openDocument =>
    exact good_choose (j := { purpose := .openDocument, stage := .choosing, discard := d }) s hf ⟨hd, by simp⟩ _ _
  | dropped p i | handed p i => exact good_readFile hf (by exact hd) _

theorem good_panelDone (hf : e.Part s.files) (n : Nat) (a : Files.PanelAnswer) : e.Good (Files.panelDone s n a) := by
  unfold Files.panelDone; dsimp only; split
  · exact good_same hf
  next j hj =>
    split
    · split
      · exact good_same hf
      · split
        · exact good_probe hf ⟨(hf.job j hj).1, nofun⟩
        · exact good_readFile hf (hf.job j hj).1 _
        · exact good_cancelled hf
        · exact good_chooseHere s hf (hf.job j hj) _ _
    · exact good_same hf

include hf in
theorem good_panelOld (n : Nat) : e.Good (Files.panelOld f n) := by
  unfold Files.panelOld; split
  next j hj =>
    split
    · exact good_same (part_some rfl (hf.job j hj) (fun h => by simp at h) (fun t h => by simp at h) hf.own)
    · exact good_same hf
  · exact good_same hf

include hf in
theorem good_noPanel : e.Good (Files.noPanel f) := by
  unfold Files.noPanel; split
  · split
    · exact good_same (part_rest hf)
    · exact good_same hf
  · exact good_same hf

/-- More commands of the chooser change nothing of this. -/
theorem good_closing {r : Step Files.Part} (h : e.Good r) (g : Files.Part) :
    e.Good { r with cmds := Files.closing g ++ r.cmds } := by
  unfold Files.closing; split
  · exact ⟨h.go, h.part, h.writes⟩
  · exact h

theorem good_goOn (hf : e.Part s.files) (n : Files.Then) (h : s.edit.marks.dirty = false → e.go) :
    e.Good (Files.goOn s n) := by
  unfold Files.goOn; dsimp only
  refine good_closing ?_ _
  split
  · exact good_ask hf (job_new rfl rfl) _
  next hd => exact good_go s hf _ _ (h (by simpa using hd)) nofun

/-- What a job's answer does. -/
theorem good_withJob (hf : e.Part f) (w : Stage → Bool) (go : Job → Step Files.Part)
    (h : ∀ j, f.job = some j → w j.stage = true → e.Good (go j)) : e.Good (Files.withJob f w go) := by
  unfold Files.withJob; split
  next j hj => split
               next hw => exact h j hj hw
               · exact good_same hf
  · exact good_same hf

theorem good_chooserStep (hf : e.Part s.files) (hj : e.Job j) (c : Files.Chooser) (a : Files.ChooserAct) :
    e.Good (Files.chooserStep s j c a) := by
  have put (c : Files.Chooser) : e.Good (.same { s.files with chooser := some c }) :=
    good_same (part_same hf rfl rfl)
  have asking (f : Fx) (h : (f matches .file _) = false) :
      e.Good { part := { s.files with chooser := some c.asking }, cmds := [.app f] } := by
    refine good_of (part_same hf rfl rfl) rfl ?_
    cases f <;> first | rfl | cases h
  have list (p : String) := asking (.chooser (.list c.number p)) rfl
  have typing {r : Step Files.Part} (h : e.Good r) :
      e.Good { r with part := { r.part with focus := 0 }, cmds := r.cmds ++ [.focus (Files.nameFieldId s.files)] } :=
    ⟨by have := h.go; simpa [letsGo] using this, ⟨h.part.job, h.part.writing, h.part.granting, h.part.own⟩,
      by have := h.writes; simpa [writes] using this⟩
  have confirm (d : Files.Chooser) : e.Good (match d.taken with
      | .folder path => { part := { s.files with chooser := some c.asking, focus := 0 }
                          cmds := [.app (.chooser (.list c.number path))] ++ [.focus (Files.nameFieldId s.files)] }
      | .no why => .same { s.files with chooser := some { d with problem := why } }
      | .file path => Files.grant s.files j (if d.save then .saved path else .opened path)) := by
    split
    · exact typing (list _)
    · exact put _
    · exact good_grant hf hj _ (by intro t; split <;> nofun)
  unfold Files.chooserStep; dsimp only
  split
  · exact put _
  cases a <;> dsimp only
  · exact put _
  · split
    · exact good_same hf
    · split
      · exact typing (list _)
      · split
        · exact confirm _
        · exact typing (put _)
  · exact put _
  · exact put _
  · split
    · exact good_same hf
    · exact typing (list _)
  · exact put _
  · split
    · exact typing (asking _ rfl)
    · exact typing (list _)
  · exact confirm c
  · exact good_cancelled hf

theorem good_granted (hf : e.Part s.files) (hj : e.Job j) (a : WindowAnswer) (g : Grant)
    (h : ∀ t, a = .overwrite t → t.path = g.path → e.may g) : e.Good (Files.granted s j a g) := by
  unfold Files.granted
  cases a <;> dsimp only
  · exact good_readFile hf hj.1 _
  · exact good_probe hf (j := { j with target := some g, allowed := false, fresh := false }) ⟨hj.1, nofun⟩
  · exact good_same hf
  · split
    next hp => exact good_proceed s hf (job_may hj.1 rfl (h _ rfl hp))
    · exact good_cannot hf _
  · exact good_same hf

theorem good_fileDone (hf : e.Part s.files) (r : FileReply)
    (hread : ∀ g b j, r = .read g (.ok b) → s.files.job = some j → s.edit.marks.dirty = false ∨ j.discard = true → e.go)
    (hnew : ∀ l j g t, r = .probed l → s.files.job = some j → j.target = some g → l.lookup g.path = some t →
      t.present = false → e.may g) : e.Good (Files.fileDone s r) := by
  unfold Files.fileDone
  cases r <;> dsimp only
  case read g r =>
    refine good_withJob hf _ _ fun j hj _ => ?_
    split
    · exact good_imported s hf _ _
    · exact good_fail hf _
    · exact good_fail (f := { s.files with failed := true }) (part_same hf rfl rfl) _
    next b _ => split
                · exact good_fail hf _
                next h =>
                  refine good_start hf _ fun _ => hread g b j rfl hj ?_
                  cases h1 : s.edit.marks.dirty <;> cases h2 : j.discard <;> simp_all
  case compared => exact good_withJob hf _ _ fun j hj _ => good_compared s hf (hf.job j hj) _
  case wrote =>
    refine good_withJob hf _ _ fun j hj hs => ?_
    split
    · exact good_wrote s hf (hf.writing j hj (by simpa using hs))
    · exact good_cannot hf _
  case probed l =>
    refine good_withJob hf _ _ fun j hj _ => ?_
    split
    · exact good_dropped hf _ _
    · exact good_pickHanded hf _ _
    · exact good_probed s hf (hf.job j hj) l fun g t h1 h2 h3 => hnew l j g t rfl hj h1 h2 h3
  case prepared =>
    refine good_withJob hf _ _ fun j hj _ => ?_
    split
    · exact good_prepared s hf (hf.job j hj) _ _
    · exact good_cannot hf _
  case checked =>
    refine good_withJob hf _ _ fun j hj _ => ?_
    split
    · exact good_checked s hf (hf.job j hj) _ _
    · exact good_cannot hf _
    · exact good_same (part_rest hf)
  case failed =>
    split
    · split
      · exact good_fail hf _
      · exact good_same hf
    · exact good_same hf

theorem good_chooserDone (hf : e.Part s.files) (r : ChooserReply)
    (h : ∀ t g, r = .granted (.overwrite t) g → e.yes t → t.path = g.path → e.may g) : e.Good (Files.chooserDone s r) := by
  unfold Files.chooserDone
  cases r <;> dsimp only
  case listed =>
    refine good_withJob hf _ _ fun j hj _ => ?_
    split
    · exact good_same hf
    · split
      · exact good_same hf
      · exact good_same (part_same hf rfl rfl)
  case granted a g =>
    refine good_withJob hf _ _ fun j hj hs => good_granted s hf (hf.job j hj) a g ?_
    rintro t rfl hp
    exact h t g rfl (hf.granting j t hj (by simpa using hs)) hp
  case refused =>
    refine good_withJob hf _ _ fun j _ _ => ?_
    have f := good_fail hf s!"cannot {j.purpose.verb}: it was not allowed; nothing was opened or written"
    exact ⟨by have := f.go; simpa [letsGo] using this, f.part, by have := f.writes; simpa [writes] using this⟩
  case stopped => exact good_same hf

theorem good_answered (hf : e.Part s.files) (c : Choice)
    (hno : c = .no → ∀ n, s.files.question = some (.unsaved n) → e.go ∧ e.lose)
    (hyes : c = .yes → ∀ q g, s.files.question = some q → About s g q → e.yes g) : e.Good (Files.answered s c) := by
  unfold Files.answered; dsimp only; split
  next j q hj hq =>
    have another : e.Good (Files.choose s s.files { purpose := .saveAs, stage := .choosing, next := j.next }) :=
      good_choose s hf (job_new rfl rfl) _ _
    split
    · split
      · exact good_same (part_rest hf)
      next g hg => split
                   next own h => exact good_prepare s hf (job_may nofun rfl (hf.own _ (owned_mem h)))
                   · refine good_grant hf (job_new rfl rfl) _ ?_
                     rintro t ⟨⟩; exact hyes rfl _ _ hq hg
    · obtain ⟨h1, h2⟩ := hno rfl _ hq
      exact good_go s hf _ _ h1 fun _ => h2
    · exact good_say (part_rest hf) _
    · exact good_grant hf (hf.job j hj) _ (by rintro t ⟨⟩; exact hyes rfl _ _ hq rfl)
    · exact another
    · exact good_fail hf _
    · exact good_grant hf (hf.job j hj) _ (by rintro t ⟨⟩; exact hyes rfl _ _ hq rfl)
    · exact good_choose s hf (job_new rfl rfl) _ _
    · exact another
    · exact good_fail hf _
  · exact good_same hf

theorem good_tick (hf : e.Part f) : e.Good (Files.tick f) := by
  unfold Files.tick; split <;> exact good_of (part_same hf rfl rfl) rfl rfl

/-- The timer that looks for the host's answer changes nothing of this. -/
theorem good_watched {r : Step Files.Part} (h : e.Good r) : e.Good (Files.watched r) := by
  unfold Files.watched; split
  · exact ⟨by have := h.go; simpa [letsGo] using this, part_same h.part rfl rfl,
      by have := h.writes; simpa [writes] using this⟩
  · exact h

end Steps

/-- **Every step of the area**, by what the user and the host did. -/
theorem good_react {e : Env} (i : Input) (s : State) (hf : e.Part s.files)
    (clean : s.edit.marks.dirty = false → e.go)
    (lost : ∀ g b j, i = .msg (.done (.read g (.ok b))) → s.files.job = some j → j.discard = true → e.go)
    (facts : ∀ n a, i = .answer (.facts n) a → s.files.opening.isSome → e.go)
    (hno : ∀ n, Chose i s (.unsaved n) .no → e.go ∧ e.lose)
    (hyes : ∀ q g, Chose i s q .yes → About s g q → e.yes g)
    (grants : ∀ t g, i = .msg (.chooserDone (.granted (.overwrite t) g)) → e.yes t → t.path = g.path → e.may g)
    (new : ∀ l j g t, i = .msg (.done (.probed l)) → s.files.job = some j → j.target = some g →
      l.lookup g.path = some t → t.present = false → e.may g) : e.Good (react i s) := by
  cases i with
  | msg m =>
    unfold react Files.update
    refine good_watched ?_
    unfold Files.step
    cases m <;> dsimp only
    case answered c =>
      exact good_answered s hf c (by rintro rfl n h; exact hno n ⟨h, rfl⟩) (by rintro rfl q g h; exact hyes q g ⟨h, rfl⟩)
    case done r =>
      refine good_fileDone s hf r ?_ ?_
      · rintro g b j rfl hj (h | h)
        · exact clean h
        · exact lost g b j rfl hj h
      · rintro l j g t rfl; exact new l j g t rfl
    case chooserDone r => exact good_chooserDone s hf r (by rintro t g rfl; exact grants t g rfl)
    case chooser a =>
      split
      next j c hj _ => split
                       · exact good_chooserStep s hf (hf.job j hj) c a
                       · exact good_same hf
      · exact good_same hf
    case save => exact good_save s hf
    case saveAttachment n => exact good_attachment s hf n
    case dropped p => exact good_drop hf p _ _
    case panel n a => exact good_panelDone s hf n a
    case noPanel => exact good_noPanel hf
    case panelLate n => exact good_panelOld hf n
    case openedOutside p => exact good_of (part_same hf rfl rfl) rfl rfl
    case handedOver n => exact good_handedOver s hf n
    case tick => exact good_tick hf
    case saveAs => split <;> first | exact good_same hf | exact good_choose s hf (job_new rfl rfl) _ _
    case importXfdf => split <;> first | exact good_same hf | exact good_choose s hf (job_new rfl rfl) _ _
    case exportXfdf => split <;> first | exact good_same hf | exact good_choose s hf (job_new rfl rfl) _ _
    all_goals exact good_goOn s hf _ clean
  | answer w a =>
    unfold react Files.answer
    refine good_watched ?_
    unfold Files.replied
    cases w <;> dsimp only
    case facts n =>
      unfold Files.opened; split
      · exact good_same hf
      next o ho =>
        have hg : e.go := facts n a rfl (by simp [ho])
        split
        · exact good_same hf
        · split
          · refine ⟨fun _ => hg, (part_same hf rfl rfl), nofun⟩
          · exact ⟨fun _ => hg, (part_none rfl hf.own), nofun⟩
    case attachment =>
      refine good_withJob hf _ _ fun j hj _ => ?_
      split
      · exact good_choose s hf (by exact hf.job j hj) _ _
      · exact good_same (part_rest hf)
      · exact good_fail hf _
    case save =>
      refine good_withJob hf _ _ fun j hj _ => ?_
      split
      · exact good_built hf (hf.job j hj) _ _ _
      · exact good_same (part_rest hf)
    all_goals exact good_same hf
  | key k act =>
    unfold react Files.key Files.pressed; dsimp only; split
    next q hq =>
      refine good_watched (r := Files.questionKey s q k) ?_
      have turn (n : Nat) : e.Good (.same { s.files with focus := n, turns := s.files.turns + 1 }) :=
        good_same (part_same hf rfl rfl)
      have press (h : k.logical = .enter ∨ k.logical = .space) :
          e.Good (Files.answered s (s.files.pressed (Files.questionWords s q).2.2)) :=
        good_answered s hf _ (fun hc n hn => hno n ⟨hn, .inr ⟨h, by rw [hq] at hn; cases hn; exact hc⟩⟩)
          (fun hc q' g hn => hyes q' g ⟨hn, .inr ⟨h, by rw [hq] at hn; cases hn; exact hc⟩⟩)
      unfold Files.questionKey; dsimp only
      split
      · exact good_answered s hf _ nofun nofun
      next h => split <;> first | exact good_same hf | exact press (.inl h)
      next h => split <;> first | exact good_same hf | exact press (.inr h)
      all_goals first | exact turn _ | exact good_same hf
    next j c _ hj _ =>
      refine good_watched (r := Files.chooserKeys s j c k) ?_
      have act (a : Files.ChooserAct) := good_chooserStep s hf (hf.job j hj) c a
      unfold Files.chooserKeys; dsimp only
      split
      case h_7 =>
        refine good_of (part_same hf rfl rfl) ?_ ?_
        · unfold letsGo; dsimp only; repeat' split
          all_goals rfl
        · unfold writes; dsimp only; repeat' split
          all_goals rfl
      case h_2 => split <;> first | exact good_same hf | exact act _
      all_goals first | exact act _ | exact good_same hf
    · exact good_same hf
  | news n =>
    unfold react Files.notice; dsimp only
    split
    · exact good_of hf rfl rfl
    · exact good_of hf rfl rfl
    · exact good_same hf

/-! ### The promises -/

/-- **While marks are not saved, nothing lets the document go without Don't Save**: no step of the files ends the
viewer or closes the document, but this answer to the question about them, or the file that is read for a job
that began with it (`lost_only_by_no`), or the facts of a document that is being opened already: then the marks of
the one before went earlier, or are in the file that was saved. -/
theorem lets_go_only_if_allowed (i : Input) (s : State) (dirty : s.edit.marks.dirty = true)
    (h : letsGo (react i s) = true) :
    (∃ next, Chose i s (.unsaved next) .no) ∨
    (∃ g b j, i = .msg (.done (.read g (.ok b))) ∧ s.files.job = some j ∧ j.discard = true) ∨
    (∃ n a, i = .answer (.facts n) a ∧ s.files.opening.isSome) := by
  let e : Env := ⟨(∃ next, Chose i s (.unsaved next) .no) ∨
    (∃ g b j, i = .msg (.done (.read g (.ok b))) ∧ s.files.job = some j ∧ j.discard = true) ∨
    (∃ n a, i = .answer (.facts n) a ∧ s.files.opening.isSome), True, fun _ => True, fun _ => True⟩
  refine (good_react (e := e) i s
    ⟨fun _ _ => ⟨fun _ => trivial, fun _ _ _ => trivial⟩, fun _ _ _ _ _ => trivial, fun _ _ _ _ => trivial, fun _ _ => trivial⟩
    (by simp [dirty]) (fun g b j h1 h2 h3 => .inr (.inl ⟨g, b, j, h1, h2, h3⟩)) (fun n a h1 h2 => .inr (.inr ⟨n, a, h1, h2⟩))
    (fun n h => ⟨.inl ⟨n, h⟩, trivial⟩) (fun _ _ _ _ => trivial) (fun _ _ _ _ _ => trivial)
    (fun _ _ _ _ _ _ _ _ _ => trivial)).go h

/-- **Marks may be lost only after Don't Save**: a job gets `discard` from this answer to the question about them,
and from nothing else. -/
theorem lost_only_by_no (i : Input) (s : State) (j : Job) (h : (react i s).part.job = some j) (hd : j.discard = true) :
    (∃ next, Chose i s (.unsaved next) .no) ∨ ∃ j', s.files.job = some j' ∧ j'.discard = true := by
  let e : Env := ⟨True, (∃ next, Chose i s (.unsaved next) .no) ∨ ∃ j', s.files.job = some j' ∧ j'.discard = true, fun _ => True, fun _ => True⟩
  exact ((good_react (e := e) i s
    ⟨fun j' hj => ⟨fun hd => .inr ⟨j', hj, hd⟩, fun _ _ _ => trivial⟩, fun _ _ _ _ _ => trivial, fun _ _ _ _ => trivial, fun _ _ => trivial⟩
    (fun _ => trivial) (fun _ _ _ _ _ _ => trivial) (fun _ _ _ _ => trivial)
    (fun n h => ⟨trivial, .inl ⟨n, h⟩⟩) (fun _ _ _ _ => trivial) (fun _ _ _ _ _ => trivial)
    (fun _ _ _ _ _ _ _ _ _ => trivial)).part.job j h).1 hd

/-- **What happened to the files since the viewer started**, the last first: what came, and the whole state at that
time. The other areas may have changed anything of theirs in between. -/
inductive Past : List (Input × State) → Files.Part → Prop where
  /-- The start: no job, nothing written. -/
  | start {f : Files.Part} : f.job = none → f.own = [] → Past [] f
  /-- One more step. -/
  | step {past : List (Input × State)} {s : State} (i : Input) : Past past s.files → Past ((i, s) :: past) (react i s).part

/-- **The user allowed writing here**: said yes to a question about exactly this path, or chose a name for which the
host then found nothing on the disk. -/
def Allowed (past : List (Input × State)) (g : Grant) : Prop :=
  (∃ i s q t, (i, s) ∈ past ∧ Chose i s q .yes ∧ About s t q ∧ t.path = g.path) ∨
  (∃ l s j t, (.msg (.done (.probed l)), s) ∈ past ∧ s.files.job = some j ∧ j.target = some g ∧
    l.lookup g.path = some t ∧ t.present = false)

/-- What holds of the files with this past. -/
def pastEnv (past : List (Input × State)) : Env :=
  { go := True, lose := True, may := Allowed past
    yes := fun t => ∃ i s q, (i, s) ∈ past ∧ Chose i s q .yes ∧ About s t q }

/-- More past allows no less. -/
theorem part_more {past : List (Input × State)} {f : Files.Part} (x : Input × State) (h : (pastEnv past).Part f) :
    (pastEnv (x :: past)).Part f := by
  have may (g : Grant) : Allowed past g → Allowed (x :: past) g := by
    rintro (⟨i, s, q, t, h, r⟩ | ⟨l, s, j, t, h, r⟩)
    · exact .inl ⟨i, s, q, t, List.mem_cons_of_mem _ h, r⟩
    · exact .inr ⟨l, s, j, t, List.mem_cons_of_mem _ h, r⟩
  refine ⟨fun j hj => ⟨fun _ => trivial, fun ha g hg => may g ((h.job j hj).2 ha g hg)⟩,
    fun j hj hs g hg => may g (h.writing j hj hs g hg), fun j t hj hs => ?_, fun g hg => may g (h.own g hg)⟩
  obtain ⟨i, s, q, h, r⟩ := h.granting j t hj hs
  exact ⟨i, s, q, List.mem_cons_of_mem _ h, r⟩

/-- One step more. -/
theorem good_past {past : List (Input × State)} (i : Input) (s : State) (h : (pastEnv past).Part s.files) :
    (pastEnv ((i, s) :: past)).Good (react i s) := by
  refine good_react i s (part_more _ h) (fun _ => trivial) (fun _ _ _ _ _ _ => trivial) (fun _ _ _ _ => trivial)
    (fun _ _ => ⟨trivial, trivial⟩) (fun q g h1 h2 => ⟨i, s, q, List.mem_cons_self, h1, h2⟩) ?_ ?_
  · rintro t g rfl ⟨i, s', q, h, h1, h2⟩ hp
    exact .inl ⟨i, s', q, t, h, h1, h2, hp⟩
  · rintro l j g t rfl h1 h2 h3 h4
    exact .inr ⟨l, s, j, t, List.mem_cons_self, h1, h2, h3, h4⟩

/-- The files of a viewer with this past. -/
theorem part_past {past : List (Input × State)} {f : Files.Part} (h : Past past f) : (pastEnv past).Part f := by
  induction h with
  | start hj ho => exact part_none hj (by simp [ho])
  | step i _ ih => exact (good_past i _ ih).part

/-- **Nothing is written that the user has not allowed**: whatever happened before, a step that sends
`FileFx.write` writes to a path that the user said yes to in a question about it, or whose name the user chose and
where the host found nothing. (That nothing is there still at the time of the write is for the host to see.) -/
theorem writes_only_allowed {past : List (Input × State)} {s : State} (h : Past past s.files) (i : Input)
    (w : Grant × ByteArray × Before) (hw : w ∈ writes (react i s)) : Allowed ((i, s) :: past) w.1 :=
  (good_past i s (part_past h)).writes w hw

/-- The viewer starts so. -/
theorem starts (opts : Options) (o : Files.Opening) (why : String) :
    Past [] (State.initial opts o).files ∧ Past [] (State.empty opts why).files :=
  ⟨.start rfl rfl, .start rfl rfl⟩

end Promise

end GuiTests.GuiFiles
