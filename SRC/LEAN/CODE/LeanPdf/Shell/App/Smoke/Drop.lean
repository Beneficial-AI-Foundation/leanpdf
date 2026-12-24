import LeanPdf.Shell.App.Smoke.Save

/-!
# Viewer smoke driver: files dropped on the window (tasks 28.15, 28.16; issue #21)

No Plan.md section (an issue response, ledger Phase 28, Decision D28 (3)). Mode `drop` of the test
executable (`LEANPDF_VIEWER_SMOKE_MODE=drop`), run by `SRC/TOOLS/viewer-smoke.sh` and
`SRC/TOOLS/viewer-smoke-windows.sh`: the shim's queue, then what the viewer does with a drop, then
drags made by another process. Every check writes one line to `drop.txt`: `ok NAME`, or
`FAIL NAME: DETAIL`; the line `done` ends the file.
-/

namespace LeanPdf.Shell.App.Viewer.Smoke

open LeanPdf.Shell

/-- What to do while a dialog is up: the window to wait for, the action, and how many times the
window is still looked for. -/
structure DialogAct where
  /-- The dialog's window. -/
  win : String
  /-- Runs once the window exists; it must close the dialog. -/
  act : IO Unit
  /-- Looks left. -/
  tries : Nat := 200

/-- The action of the dialog a smoke step has started and is waiting in. The step's `smoke` events
that arrive meanwhile (in the dialog's event loop) carry it out (`runDialogAct`). -/
initialize dialogAct : IO.Ref (Option DialogAct) ← IO.mkRef none

/-- For a `smoke` event inside a dialog's event loop: carries out `dialogAct` once its window is up,
else looks again in 50 ms. False when there is none, so that the event starts the next step. -/
def runDialogAct : IO Bool := do
  let some d ← dialogAct.get | return false
  if (← run ["winfo", "exists", d.win]) == "1" && (← run ["winfo", "viewable", d.win]) == "1" then
    dialogAct.set none
    d.act
  else if d.tries > 0 then
    dialogAct.set (some { d with tries := d.tries - 1 })
    discard <| run ["after", "50", "::leanpdf::emit smoke"]
  return true

/-- Runs the event loop until `cond` holds; false after about `ms` milliseconds. -/
def pumpUntil (cond : IO Bool) (ms : Nat := 10000) : IO Bool := do
  for _ in [0:ms / 25] do
    discard <| run ["update"]
    if ← cond then return true
    IO.sleep 25
  return false

/-- Everything left in the shim's queue, taken as the interpreter does, without a grant. -/
def takeRaw : IO (Array String) := do
  let mut out := #[]
  for _ in [0:Drop.maxEntries + 1] do
    let p ← Run.Tk.takeDrop
    if p.isEmpty then break
    out := out.push p
  return out

/-- The `file:` address of an absolute path, every byte but letters, digits, `/`, `.`, `-` and `_`
escaped. -/
def fileUri (path : String) : String :=
  let hex (n : UInt8) : Char := "0123456789ABCDEF".toList.getD n.toNat '0'
  "file://" ++ String.ofList (path.toUTF8.toList.flatMap fun b =>
    let c := Char.ofNat b.toNat
    if b < 128 && (c.isAlphanum || "/.-_".toList.contains c) then [c]
    else ['%', hex (b / 16), hex (b % 16)])

/-- The checks of the shim's queue (task 28.15). They take the queue themselves, before the viewer's
handler sees the event: nothing here returns to the event loop. -/
def smokeDropQueue (same : String → String → String → IO Unit) : IO Unit := do
  same "queue none" s!"{← takeRaw}" "#[]"
  Shim.testDrop "/tmp/a b%20é.pdf" false
  same "queue path" s!"{← takeRaw}" "#[/tmp/a b%20é.pdf]"
  same "queue path again" s!"{← takeRaw}" "#[]"
  Shim.testDrop "# a comment\r\nfile:///tmp/a%20b.pdf\r\n\r\nhttp://example.org/x.pdf\r\nfile://other/y.pdf\r\nfile://localhost/tmp/%C3%A9.txt" true
  same "queue list" s!"{← takeRaw}" "#[/tmp/a b.pdf, /tmp/é.txt]"
  Shim.testDrop "file:///old1\nfile:///old2" true
  discard <| Run.Tk.takeDrop
  Shim.testDrop "file:///new" true
  same "queue replaced" s!"{← takeRaw}" "#[/new]"
  let lines (n : Nat) := "\n".intercalate (List.replicate n "file:///a")
  Shim.testDrop (lines Drop.maxEntries) true
  same "queue most" s!"{(← takeRaw).size}" "10000"
  Shim.testDrop (lines (Drop.maxEntries + 1)) true
  same "queue too many" s!"{(← takeRaw).size}" "0"
  Shim.testDrop ("file:///" ++ "".pushn 'a' (4 * 1024 * 1024)) true
  same "queue too long" s!"{(← takeRaw).size}" "0"
  if (← run ["tk", "windowingsystem"]) == "aqua" then
    discard <| run ["::tk::mac::OpenDocument", "/tmp/a b.pdf", "/tmp/é [x] $y.pdf"]
    same "queue OpenDocument" s!"{← takeRaw}" "#[/tmp/a b.pdf, /tmp/é [x] $y.pdf]"

/-- The checks of the viewer (task 28.16), on the open document `doc.pdf` of the smoke folder `dir`;
the other files are copies of it made here. -/
def smokeDropViewer (st : IO.Ref State) (dir : String)
    (check : String → Bool → String → IO Unit) (same : String → String → String → IO Unit) :
    IO Unit := do
  let ws ← run ["tk", "windowingsystem"]
  let file (name : String) : String := ((dir : System.FilePath) / name).toString
  let bytes ← IO.FS.readBinFile (file "doc.pdf")
  let one := file "one.pdf"
  let two := file "two [x] $y é.PDF"
  let txt := file "notes.txt"
  let folder := file "folder.pdf"
  for p in [one, two, txt] do IO.FS.writeBinFile p bytes
  IO.FS.writeFile (file "bad.pdf") "no PDF\n"
  IO.FS.createDirAll folder
  let set (var value : String) : IO Unit := discard <| run ["set", s!"::leanpdf::{var}", value]
  let get (var : String) : IO String := run ["set", s!"::leanpdf::{var}"]
  let status : IO String := run [".status", "cget", "-text"]
  let shownFile : IO String := return ((← st.get).path.map baseName).getD "<none>"
  let has (w : String) : IO Bool := return (← run ["winfo", "exists", w]) == "1"
  -- A drop is over when it has set the status line: every one does.
  let dropped (act : IO Unit) : IO String := do
    discard <| run ["update"]
    setStatus "?"
    act
    if !(← pumpUntil (return (← status) != "?")) then return "<no answer>"
    status
  let drop (path : String) : IO String := dropped (Shim.testDrop path false)
  let dropAll (paths : List String) : IO String :=
    dropped (Shim.testDrop ("\r\n".intercalate (paths.map fileUri)) true)
  -- What a refused drop must leave as it is: the document (and that it was not opened again), its
  -- marks, the place in it.
  let kept : IO String := do
    syncMenus st -- the title follows marks that a step changed directly
    let s ← st.get
    return s!"{s.path} {s.thOpenNs} {s.marks.marks.size} {s.marks.dirty} {s.page} \
      {← run [".c", "yview"]} {← run ["wm", "title", "."]}"
  let refused (name : String) (act : IO String) (want : String) : IO Unit := do
    let before ← kept
    same name (← act) want
    same s!"{name}: all kept" (← kept) before
  -- The event of the queue checks: their drops are taken already.
  same "nothing left" (← dropped (Shim.testDrop "" false)) Drop.nothingText

  -- One file.
  goTo st 1
  refused "text file" (drop txt) "cannot open notes.txt: not a PDF file"
  refused "folder" (drop folder) "cannot open folder.pdf: it is a folder"
  refused "folder without the ending" (drop dir)
    s!"cannot open {baseName (Drop.noEndSeparator dir)}: it is a folder"
  refused "name with controls" (drop "/x/a\u202eb\nc.txt") "cannot open a b c.txt: not a PDF file"
  refused "no file at all" (dropped (Shim.testDrop "http://example.org/x.pdf" true)) Drop.nothingText
  refused "open file" (drop (file "doc.pdf")) "doc.pdf is already open"
  refused "open file by another name" (drop s!"{folder}/../doc.pdf") "doc.pdf is already open"
  let r ← drop one
  check "a PDF opens" ((← shownFile) == "one.pdf" && (← st.get).doc.isSome && (← st.get).page == 0) r
  check "its status" (r.startsWith one && (r.splitOn "ignored").length == 1) r
  check "its grant" (((← st.get).grant.map (·.source)) == some .drop) ""
  let r ← drop two
  check "ending in capitals, odd name" ((← shownFile) == "two [x] $y é.PDF" && r.startsWith two) r

  -- Several files. The hook takes a list only as addresses, which cannot name a Windows drive;
  -- there the drag from another process brings several.
  if ws != "win32" then
    refused "several, no PDF" (dropAll [txt, folder])
      "cannot open notes.txt: not a PDF file; 1 other file ignored"
    refused "several, open file first" (dropAll [two, one, txt])
      "two [x] $y é.PDF is already open; 2 other files ignored"
    let r ← dropAll [txt, folder, one, two]
    let told := "; opened one.pdf; 3 other files ignored"
    check "several, the first PDF opens" ((← shownFile) == "one.pdf" && r.endsWith told) r
    goTo st 1
    let r ← status
    check "still told on the next page" (r.endsWith told) r
    let t0 ← IO.monoMsNow
    let r ← dropAll (List.replicate (Drop.maxEntries - 1) txt ++ [two])
    let ms := (← IO.monoMsNow) - t0
    check s!"10000 files ({ms} ms)" ((← shownFile) == "two [x] $y é.PDF" &&
      r.endsWith "; 9999 other files ignored") r

  -- A file named .pdf with other content is treated as File > Open treats it.
  let r ← drop (file "bad.pdf")
  check "bad content" ((← st.get).doc.isNone && (← st.get).openFailed) r
  refused "text file, no document" (drop txt) "cannot open notes.txt: not a PDF file"
  let r ← drop one
  check "a PDF opens with no document" ((← shownFile) == "one.pdf" && (← st.get).doc.isSome) r

  -- An open text box or note, on a clean copy of `path`; what is typed is `typed`.
  let typed := "typed [exit 7] $x"
  let content (w : String) : IO String := do
    try run [w, "get", "1.0", "end - 1 chars"] catch _ => pure "<none>"
  let texts : IO (List String) := return (← st.get).marks.marks.toList.map (·.text)
  let openBox : IO Unit := do
    ftOpenAt st none 0 ⟨100, 600⟩ "" 12 (0, 0, 0)
    discard <| run [".c.ft", "insert", "end", typed]
  let openNoteEditor : IO Unit := do
    let s ← st.get
    let (marks, id) := s.marks.add 0 .yellow (.note "" (.point ⟨200, 500⟩))
    st.modify ({ · with marks })
    marksChanged st
    openNote st id
    discard <| run [".note.t", "insert", "end", typed]
  let clean : IO Unit := do
    discard <| commitFt st
    discard <| run ["::leanpdf::noteClose"]
    st.modify ({ · with marks := {}, markSel := none })
    if (← shownFile) != "one.pdf" then openPath st one
  let answer (a : String) : IO Unit := do set "autoAnswer" a; set "lastAsk" ""
  -- File > Open: what is being typed counts as unsaved (found lost by reading, 28.c4).
  let viaMenu : IO String := do
    let old ← get "autoPath"
    set "autoPath" two
    setStatus "?"
    discard <| run [".menubar.file", "invoke", Menu.Cmd.openFile.label]
    let _ ← pumpUntil (return (← status) != "?")
    set "autoPath" old
    status
  let settled (how what : String) (opener : IO Unit) (act : IO String) : IO Unit := do
    clean
    opener
    answer "cancel"
    let r ← act
    check s!"{how}, {what}: the question comes, Cancel keeps the text"
      ((← get "lastAsk").contains "one.pdf" && (← shownFile) == "one.pdf" &&
        (← texts) == [typed] && (← st.get).marks.dirty && !(← has ".c.ft") && !(← has ".note"))
      s!"file {← shownFile}, texts {repr (← texts)}, asked '{← get "lastAsk"}', status '{r}'"
    answer "dontsave"
    let r ← act
    check s!"{how}, {what}: Don't Save opens" ((← shownFile) == baseName two &&
      (← texts).isEmpty && !(← st.get).marks.dirty && !(← get "lastAsk").isEmpty) r
  settled "File > Open" "text box" openBox viaMenu
  settled "File > Open" "note" openNoteEditor viaMenu
  settled "drop" "text box" openBox (drop two)
  settled "drop" "note" openNoteEditor (drop two)
  -- Close, Quit, Save, Save As and the export of annotations settle it too (28.c4, 28.c6).
  let written (path : String) : IO (List String) := do
    match LeanPdf.Api.openBytes (← IO.FS.readBinFile path) { allowRepair := false } with
    | .ok d => return (Save.readMarks d.doc limits).map (·.text)
    | .error e => return [s!"error {e.message}"]
  let command (c a : String) : IO String := do
    answer a
    setStatus "?"
    discard <| run ["::leanpdf::emit", c]
    let _ ← pumpUntil (return (← status) != "?")
    status
  let fresh : IO Unit := do
    clean
    IO.FS.writeBinFile one bytes
    openPath st one
  for (what, opener) in [("text box", openBox), ("note", openNoteEditor)] do
    for (c, title) in [("close", "Close"), ("quit", "Quit")] do
      fresh
      opener
      let r ← command c "cancel"
      check s!"{title}, {what}: the question comes, Cancel keeps the text"
        ((← get "lastAsk").contains "one.pdf" && (← shownFile) == "one.pdf" &&
          (← texts) == [typed] && (← st.get).marks.dirty)
        s!"file {← shownFile}, texts {repr (← texts)}, asked '{← get "lastAsk"}', status '{r}'"
    fresh
    opener
    let r ← command "save" "overwrite"
    check s!"Save, {what}: the text is in the file" ((← written one) == [typed] &&
      !(← st.get).marks.dirty) s!"file {repr (← written one)}, texts {repr (← texts)}, status '{r}'"
    let old ← get "autoPath"
    for (c, title, target) in [("saveAs", "Save As", "copy.pdf"),
        ("exportXfdf", "Export", "copy.xfdf")] do
      fresh
      opener
      try IO.FS.removeFile (file target) catch _ => pure ()
      set "autoPath" (file target)
      let r ← command c "yes"
      let ok ← if c == "saveAs" then pure ((← written (file target)) == [typed])
        else pure (((← IO.FS.readFile (file target)).splitOn typed).length == 2)
      check s!"{title}, {what}: the text is in the file" ok
        s!"texts {repr (← texts)}, status '{r}'"
    set "autoPath" old
  -- A cancelled Save leaves the note open, for reading, with the text stored; so does Save As then.
  -- (On `two`, which this run has not saved: a second save of `one` asks nothing.)
  clean
  openPath st two
  openNoteEditor
  for c in ["save", "saveAs"] do
    let old ← get "autoPath"
    set "autoPath" two
    let r ← command c "cancel"
    set "autoPath" old
    check s!"{c} cancelled: the note stays open" ((← has ".note") &&
      (← content ".note.t") == typed && (← noteModeNow st) matches .view _ &&
      (← texts) == [typed] && r == "save cancelled") s!"{← content ".note.t"}, status '{r}'"
  fresh
  -- A refused drop leaves both open, with what was typed.
  clean
  answer "cancel"
  openBox
  refused "text file, text box open" (drop txt) "cannot open notes.txt: not a PDF file"
  refused "open file, text box open" (drop one) "one.pdf is already open"
  check "the text box is still open" ((← has ".c.ft") && (← st.get).ftEdit.isSome &&
    (← content ".c.ft") == typed) (← content ".c.ft")
  clean
  openNoteEditor
  refused "text file, note open" (drop txt) "cannot open notes.txt: not a PDF file"
  check "the note is still open" ((← has ".note") &&
    (← content ".note.t") == typed) (← content ".note.t")
  same "no question for a refused drop" (← get "lastAsk") ""

  -- Unsaved marks: Save writes them into the open file, then the drop opens.
  clean
  openBox
  discard <| commitFt st
  goTo st 1
  answer "cancel"
  let before ← kept
  let r ← drop two
  same "unsaved marks, Cancel: status" r "opening another file cancelled: there are unsaved marks"
  same "unsaved marks, Cancel: all kept" (← kept) before
  answer "save"
  let r ← drop two
  check "unsaved marks, Save" ((← shownFile) == baseName two && (← fileMarks one) == "1 1" &&
    (← IO.FS.readBinFile one).size > bytes.size) s!"{← fileMarks one} {r}"

  -- A drop while a dialog is up. `during` starts a dialog (the call returns when it is closed) and
  -- drops a PDF from inside its event loop.
  IO.FS.writeBinFile one bytes
  clean
  openBox
  discard <| commitFt st
  answer ""
  let during (name win : String) (start close : IO Unit) : IO Unit := do
    let before ← kept
    let ran ← IO.mkRef false
    dialogAct.set <| some { win, act := do
      try
        ran.set true
        check s!"{name}: counted" (← dialogUp) ""
        -- A second question would answer itself, and be seen here.
        answer "cancel"
        same s!"{name}: drop" (← drop two) Drop.busyText
        same s!"{name}: no second question" (← get "lastAsk") ""
        answer ""
        same s!"{name}: queue emptied" s!"{← takeRaw}" "#[]"
        check s!"{name}: still up" (← has win) ""
        same s!"{name}: nothing opened" (← kept) before
      catch e => check s!"{name}: no error" false (toString e)
      close }
    discard <| run ["after", "50", "::leanpdf::emit smoke"]
    start
    check s!"{name}: was up" (← ran.get) ""
    dialogAct.set none
    check s!"{name}: counted no more" (!(← dialogUp)) (← get "dialogs")
  let press (b : String) : IO Unit := discard <| run [b, "invoke"]
  during "question of a drop" ".choose" (do Shim.testDrop two false; discard <| run ["update"])
    (press ".choose.f.b.cancel")
  same "question of a drop: cancelled" (← status)
    "opening another file cancelled: there are unsaved marks"
  during "question of Close" ".choose" (discard <| run ["::leanpdf::emit", "close"])
    (press ".choose.f.b.cancel")
  set "autoConfirm" "0"
  during "external link" ".uri" (confirmUri "https://example.org/") (press ".uri.b.cancel")
  -- Tk's own file dialog: the real one on X11, put in place of the system's elsewhere (a smoke run
  -- must not show a system dialog).
  clean
  answer ""
  if ws != "x11" then
    Shim.eval "rename tk_getOpenFile ::leanpdf::sysOpen
      proc tk_getOpenFile {args} { ::tk::dialog::file:: open {*}$args }" |> discard
  during "file dialog" ".__tk_filedialog" (discard <| run ["::leanpdf::emit", "openFile"])
    (discard <| run ["set", "::tk::Priv(selectFilePath)", ""])
  same "file dialog: cancelled" (← status) "open cancelled"
  if ws != "x11" then
    discard <| Shim.eval "rename tk_getOpenFile {}; rename ::leanpdf::sysOpen tk_getOpenFile"
  if ws == "x11" then
    during "About box" ".__tk__messagebox" (discard <| run ["::leanpdf::about"])
      (press ".__tk__messagebox.ok")
  for c in ["tk_messageBox", "tk_getOpenFile", "tk_getSaveFile", "::leanpdf::askSavePath"] do
    check s!"{c} is counted" (!(← run ["trace", "info", "execution", c]).isEmpty) ""
  -- Afterwards a drop opens again.
  let r ← drop two
  check "a PDF opens after the dialogs" ((← shownFile) == baseName two) r
  same "monitor refusals" s!"{← refusals}" "0"

/-- Smoke steps of the files dropped on the window (`LEANPDF_VIEWER_SMOKE_MODE=drop`). Step 0 runs
`smokeDropQueue` and `smokeDropViewer`, opens `doc.pdf` again and leaves the file `up`. Then, on X11
and Windows, another process drags over the window (`SRC/TOOLS/xdnd-source.py`,
`SRC/TOOLS/wm-dropfiles.py`); every 100 ms the file `seen` gets one line, `COUNT|FILE|STATUS`, until
the scripts leave the file `dragged` (at most 90 s). -/
def smokeDrop (st : IO.Ref State) (dir : String) : IO Unit := do
  if ← runDialogAct then return
  let file (name : String) : System.FilePath := (dir : System.FilePath) / name
  let line (l : String) : IO Unit := IO.FS.withFile (file "drop.txt") .append fun h => h.putStrLn l
  let s ← st.get
  st.modify ({ · with smokeStep := s.smokeStep + 1 })
  let again : IO Unit := discard <| run ["after", "100", "::leanpdf::emit smoke"]
  let finish : IO Unit := do
    line "done"
    discard <| run ["destroy", "."]
    -- On Windows Tcl may still run events that were queued before the window went; here some come
    -- for certain. The viewer must not touch its widgets then (the scripts fail on a `Tcl error`).
    for e in [["viewChanged"], ["renderMore"], ["poll"], ["openPoll"], ["hover", "", ""], ["resize", "300", "300"],
        ["next"]] do
      discard <| run ("::leanpdf::emit" :: e)
  if s.smokeStep == 0 then
    IO.FS.writeFile (file "drop.txt") ""
    let check (name : String) (ok : Bool) (detail : String) : IO Unit :=
      line (if ok then s!"ok {name}" else s!"FAIL {name}: {detail.replace "\n" " | "}")
    let same (name got want : String) : IO Unit := check name (got == want) s!"'{got}', want '{want}'"
    discard <| run ["update"]
    smokeDropQueue same
    smokeDropViewer st dir check same
    if (← run ["tk", "windowingsystem"]) == "aqua" then finish
    else
      openPath st (file "doc.pdf").toString
      IO.FS.writeFile (file "up") ""
      again
    return
  let status ← run [".status", "cget", "-text"]
  IO.FS.writeFile (file "seen.new")
    s!"{s.smokeStep}|{((← st.get).path.map baseName).getD "<none>"}|{status}\n"
  -- The reader may have the file open (Windows refuses then): the next step writes it again.
  try IO.FS.rename (file "seen.new") (file "seen") catch _ => pure ()
  if (← (file "dragged").pathExists) || s.smokeStep > 900 then finish else again

end LeanPdf.Shell.App.Viewer.Smoke
