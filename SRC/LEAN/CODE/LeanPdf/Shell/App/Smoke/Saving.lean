import LeanPdf.Shell.App.Smoke.Save
import LeanPdf.Shell.App.Smoke.Drop
import LeanPdf.Shell.App.Smoke.Modes

/-!
# Viewer smoke driver: saves and previews through the document worker (task 29.10)

Plan.md §6 Phase 12 ("Restricted, stoppable document worker"). The mode `saving` of `viewer-test`
(`SRC/TOOLS/viewer-smoke.sh`, case 29.10): the viewer's process builds, checks and previews nothing
itself; a worker that stalls or stops reading ends the save at its deadline with a message, the
window goes on meanwhile, and the file on disk stays byte for byte as it was.

The mode `full` (case 29.11): marks that Save would refuse cannot be made, and two highlights on one
text with a comment are saved (task 29.8d).
-/

namespace LeanPdf.Shell.App.Viewer.Smoke

open LeanPdf.Shell
open LeanPdf.Core.Raster.Geom (Pt Box)

/-- A 10 ms heartbeat that keeps its largest gap (ms) in `::leanpdf::hbMax`. -/
def heartbeatScript : String := "proc ::leanpdf::hb {} {
  set n [clock milliseconds]
  set d [expr {$n - $::leanpdf::hbLast}]
  if {$d > $::leanpdf::hbMax} { set ::leanpdf::hbMax $d }
  set ::leanpdf::hbLast $n
  after 10 ::leanpdf::hb
}
set ::leanpdf::hbMax 0
set ::leanpdf::hbLast [clock milliseconds]
::leanpdf::hb"

/-- What a smoke step does while the save it started runs: the next `smoke` event of that time carries
it out (`Smoke.backend`), once. -/
initialize busyAct : IO.Ref (Option (IO Unit)) ← IO.mkRef none

/-- The commands refused while a save runs. -/
def refusedCommands : List (List String) :=
  [["highlight", "yellow"], ["undo"], ["redo"], ["markDelete"], ["deleteKey"], ["backspace"], ["note"],
   ["tool", "draw"], ["press", "60", "60"], ["word", "60", "60"], ["hlTool"], ["showAll"],
   ["noteEv", "editbtn"], ["save"], ["saveAs"], ["openFile"], ["close"], ["quit"], ["importXfdf"],
   ["exportXfdf"], ["find", "next", "world"], ["selectall"], ["copy"], ["escape"]]

/-- Smoke steps of saving and previewing through the worker (`LEANPDF_VIEWER_SMOKE_MODE=saving`; run
with `LEANPDF_WORKER_DEADLINE_MS`, e.g. 3000, on `doc.pdf`, a text PDF of two pages with `world` on the
first; `cert.pdf`, a certified document that permits no annotations, `enc.pdf`, an encrypted one, and
`other.pdf` lie next to it). Every check writes `ok NAME` or `FAIL NAME: DETAIL` into `saving.txt`:

* a save with `saveBuild`, later one with `strictCheck` stalled: `refusedCommands` and a dropped file
  are refused with a word, a page turn and a zoom are not; at the deadline the message, the file and the marks as before, no
  temporary file; Close answered Save with a stalled check keeps the document; then the same save works;
* the reopen after a save from the worker's facts, a preview of a recoloured saved mark; with a stalled
  `preview` text and links still answer and the window goes on;
* a refused save (`cert.pdf`), Save As… (with a stroke still being drawn), an encrypted file;
* this process parsed nothing in all of it (`State.parsed`).

In the mode `saving-deaf` the worker that checks (started by a script, `LEANPDF_VIEWER_WORKER_EXE`)
never reads what it is sent, and `doc.pdf` is larger than any pipe holds: the same ending. -/
def smokeSaving (st : IO.Ref State) (dir : String) (deaf : Bool) : IO Unit := do
  -- A `smoke` event meant for a save that ended early (`busyAct`) starts nothing new.
  if (← st.get).smokeStep != 0 then return
  st.modify ({ · with smokeStep := 1 })
  let out : System.FilePath := (dir : System.FilePath) / "saving.txt"
  let file (name : String) : String := ((dir : System.FilePath) / name).toString
  let check (name : String) (ok : Bool) (detail : String := "") : IO Unit :=
    appendLine out (if ok then s!"ok {name}" else s!"FAIL {name}: {detail}")
  let k := saveKit st
  let some ses := (← st.get).worker | do
    check "worker session" false
    discard <| run ["destroy", "."]
  let nowMs : IO Nat := return (← IO.monoNanosNow) / 1000000
  let emit (words : List String) : IO Unit := discard <| run ("::leanpdf::emit" :: words)
  let answer (a : String) : IO Unit := discard <| run ["set", "::leanpdf::autoAnswer", a]
  let stall (names : List String) : IO Unit := do
    ses.setStall (if names.isEmpty then 0 else 600000)
    ses.setStallOn names
  -- The document's next request starts a new worker (a stall holds only for workers started later).
  let fresh : IO Unit :=
    st.modify fun s => { s with srcSerial := s.srcSerial + 1, workerSrc := none }
  let deadline := ses.cfg.deadlineMs
  let limit := s!"{deadline / 1000} s"
  let temps : IO Nat := return ((← (dir : System.FilePath).readDir).filter fun e =>
    e.fileName.endsWith ".tmp").size
  let same (a b : ByteArray) : Bool := Save.sameBytes a b
  let word : IO (Option Box) := do
    let .ok ix ← pageIndex st 0 | return none
    let some (a, b) := (ix.hits (Select.normQuery "world"))[0]? | return none
    return (Select.rangeBoxes ix.cells a b).head?
  let highlightAt (b : Box) (c : Marks.Color) : IO Unit := do
    if let some (marks, _) := (← st.get).marks.addHighlight 0 c [b] then
      st.modify ({ · with marks })
      inViewer (marksChanged st)
      drawOverlay st
  let parsedNothing (when_ : String) : IO Unit := do
    let s ← st.get
    check s!"{when_}: parsed false" (s.parsed.isNone && s.view.isNone) "this process parsed the document"
  discard <| Run.Tk.eval heartbeatScript
  let beat : IO Unit := discard <| Run.Tk.eval
    "set ::leanpdf::hbMax 0; set ::leanpdf::hbLast [clock milliseconds]"
  let gap : IO Nat := return ((← run ["set", "::leanpdf::hbMax"]).toNat?).getD 99999
  let path := file "doc.pdf"
  let some world ← word | do
    let why := match ← pageIndex st 0 with
      | .ok ix => s!"asked again, the page has {ix.cells.size} characters"
      | .error e => s!"asked again: {e}"
    let s ← ses.state.get
    check "the word" false s!"{why}; {s.spawns} workers started, {s.timeouts} timeouts, last stop {s.lastStop}; {← k.status}"
    discard <| run ["destroy", "."]
  -- A save that must end at the deadline with `want`: what is tried meanwhile, and what stays.
  let stalledSave (name : String) (cmd : List String) (want : String) : IO Unit := do
    let before ← IO.FS.readBinFile path
    let marks := (← st.get).marks
    let page0 := (← st.get).page
    let zoom0 := (← st.get).zoomSel
    let tried ← IO.mkRef false
    let words := s!"saving to {path}"
    let refused (what : String) (act : IO Unit) : IO Unit := do
      setStatus "?"
      act
      check s!"{name}: {what} waits" ((← k.status) == busyText words) (← k.status)
    -- 300 ms after the start: a view command, then everything that must wait.
    busyAct.set <| some do
      emit ["next"]
      check s!"{name}: a page turn meanwhile" ((← st.get).page == page0 + 1) s!"page {(← st.get).page}"
      check s!"{name}: the page turn keeps the words" ((← k.status) == words ++ "...") (← k.status)
      -- A new zoom asks for the page again, as the most urgent request there is.
      emit ["zoom", "in"]
      check s!"{name}: a zoom meanwhile" ((← st.get).zoomSel != zoom0)
      for c in refusedCommands do refused (" ".intercalate c) (emit c)
      refused "a dropped file" do
        Shim.testDrop (file "other.pdf") false
        discard <| run ["update"]
      check s!"{name}: the drop is not kept" ((← takeRaw).isEmpty)
      check s!"{name}: a menu's check mark goes back" ((← run ["set", Menu.showAllVar]) == "1")
      setStatus s!"{words}..."
      tried.set true
    discard <| run ["after", "300", "::leanpdf::emit smoke"]
    -- As in the viewer, a page turn waits at most 100 ms for its page.
    st.modify ({ · with syncWaitMs := some 100 })
    let kills0 := (← ses.state.get).kills
    beat
    let t0 ← nowMs
    emit cmd
    let ms := (← nowMs) - t0
    discard <| run ["update"]
    let g ← gap
    let s ← st.get
    check s!"{name}: all were tried" (← tried.get)
    check s!"{name}: ends at the deadline" (deadline ≤ ms && ms < 2 * deadline + 5000) s!"{ms} ms"
    check s!"{name}: message" ((← k.status) == want) (← k.status)
    -- The zoom asked for the page: it waits for the save, which is not made twice.
    if name == "stalled saveBuild" then
      check s!"{name}: not interrupted" ((← ses.state.get).kills == kills0)
    check s!"{name}: the window goes on" (g < 250) s!"largest gap {g} ms"
    check s!"{name}: the file is untouched" (same before (← IO.FS.readBinFile path))
    check s!"{name}: no temporary file" ((← temps) == 0)
    check s!"{name}: every mark is kept, unsaved"
      (s.doc.isSome && s.marks.marks == marks.marks && s.marks.dirty && s.busy.isNone)
      s!"{s.marks.marks.size} marks, dirty {s.marks.dirty}, busy {s.busy}"
    st.modify ({ · with syncWaitMs := none, zoomSel := zoom0 })
    refresh st
    inViewer (goTo st page0)
  answer "overwrite"
  if deaf then
    highlightAt world .yellow
    stalledSave "deaf check" ["save"] "cannot save to doc.pdf: checking the saved file took too long"
    parsedNothing "deaf check"
  else
    -- 1. A save whose update stalls (no preview yet, so the pages asked for meanwhile go to the same
    -- worker), then the same save and its reopen.
    let orig ← IO.FS.readBinFile path
    highlightAt world .yellow
    stall ["saveBuild"]
    fresh
    stalledSave "stalled saveBuild" ["save"] s!"cannot save to doc.pdf: the document took too long (no \
      answer within {limit}; its worker was stopped)"
    stall []
    fresh
    emit ["save"]
    let s1 ← st.get
    let now1 ← IO.FS.readBinFile path
    check "save: written" (Save.isPrefix orig now1 && orig.size < now1.size) s!"{now1.size} bytes"
    check "save: reopened from the facts"
      (s1.doc.isSome && s1.marks.marks.size == 1 && !s1.marks.dirty && s1.path == some path &&
        (s1.doc.any fun o => same o.bytes now1)) s!"{s1.marks.marks.size} marks, dirty {s1.marks.dirty}"
    check "save: message" ((← k.status).startsWith s!"saved 1 new, changed or deleted mark(s) as an \
      incremental update ({now1.size - orig.size} bytes appended) to {path}; 1 marks in the file")
      (← k.status)
    check "save: the marks in the file" ((← fileMarks path) == "1 1") (← fileMarks path)
    parsedNothing "save"
    -- 2. The preview of a changed saved mark.
    let some saved := (← st.get).marks.marks[0]? | check "saved mark" false
    let colourIn (bytes : Option ByteArray) : Option Marks.Color := do
      let .ok d := LeanPdf.Api.openBytes (← bytes) { allowRepair := false } | none
      return (← (Save.readMarks d.doc limits).find? (·.id == saved.id)).color
    let recolour (c : Marks.Color) : IO Unit := do
      st.modify ({ · with markSel := some saved.id })
      emit ["highlight", c.name]
    recolour .green
    let s2 ← st.get
    check "preview: the change is in it" (colourIn s2.preview == some .green)
    check "preview: the document's bytes stay" (s2.doc.any fun o => same o.bytes now1)
    -- 2b. A preview that stalls: text and links are answered, the earlier preview stays.
    stall ["preview"]
    fresh
    st.modify ({ · with openWaitMs := some 0 })
    beat
    let t0 ← nowMs
    recolour .pink
    check "stalled preview: the edit does not wait" ((← nowMs) - t0 < 1000) s!"{(← nowMs) - t0} ms"
    check "stalled preview: awaited" (← st.get).previewAsk.isSome
    st.modify fun s => { s with texts := s.texts.map fun _ => none, links := s.links.map fun _ => none }
    let texts0 := (← st.get).workerTexts
    let links0 := (← st.get).workerLinks
    let t1 ← nowMs
    let found ← word
    discard <| linksOf st 0
    let s3 ← st.get
    check "stalled preview: text and links answered" (found == some world && s3.workerTexts > texts0 &&
      s3.workerLinks > links0 && (← nowMs) - t1 < deadline) s!"{(← nowMs) - t1} ms"
    beat
    let ended ← pumpUntil (return (← st.get).previewAsk.isNone) (2 * deadline + 5000)
    let s4 ← st.get
    check "stalled preview: message" (ended && (← k.status) == previewRefusal
      s!"the document took too long (no answer within {limit}; its worker was stopped)") (← k.status)
    check "stalled preview: the window goes on" ((← gap) < 250) s!"largest gap {← gap} ms"
    check "stalled preview: the earlier one stays" (colourIn s4.preview == some .green)
    stall []
    fresh
    -- 2c. A preview that arrives after its edit.
    recolour .blue
    let came ← pumpUntil (return (← st.get).previewAsk.isNone) (2 * deadline + 5000)
    check "late preview: shown" (came && colourIn (← st.get).preview == some .blue)
      s!"there {came}, colour {repr (colourIn (← st.get).preview)}, status {← k.status}"
    st.modify ({ · with openWaitMs := none })
    parsedNothing "preview"
    -- 3. Saves whose check stalls.
    stall ["strictCheck"]
    fresh
    stalledSave "stalled strictCheck" ["save"]
      "cannot save to doc.pdf: checking the saved file took too long"
    answer "save"
    stalledSave "close with a stalled check" ["close"]
      "cannot save to doc.pdf: checking the saved file took too long; closing cancelled"
    parsedNothing "stalled saves"
    -- What waited works now, on the same marks.
    stall []
    answer "overwrite"
    emit ["save"]
    let now2 ← IO.FS.readBinFile path
    check "after the stalls: saved" (Save.isPrefix now1 now2 && now1.size < now2.size &&
      !(← st.get).marks.dirty && (← st.get).preview.isNone) (← k.status)
    check "after the stalls: the marks in the file" ((← fileMarks path) == "1 1") (← fileMarks path)
    -- 4. A refused save.
    openPath st (file "cert.pdf")
    let cert ← IO.FS.readBinFile (file "cert.pdf")
    smokeNoteAt st 100 100 "refused"
    discard <| run ["set", "::leanpdf::lastAsk", ""]
    emit ["save"]
    check "refused save: message" ((← k.status) == s!"cannot save to cert.pdf: {Save.certifiedRefusal 1}")
      (← k.status)
    check "refused save: nothing asked" ((← k.lastAsk) == "") (← k.lastAsk)
    check "refused save: the file is untouched" (same cert (← IO.FS.readBinFile (file "cert.pdf")))
    check "refused save: the mark is kept" (← st.get).marks.dirty
    parsedNothing "refused save"
    -- 5. Save As…, with a stroke still being drawn.
    openPath st (file "other.pdf")
    let other ← IO.FS.readBinFile (file "other.pdf")
    emit ["tool", "draw"]
    sendEvent ".c" "<ButtonPress-1>" ["-x", "300", "-y", "300"]
    sendEvent ".c" "<Motion>" ["-x", "340", "-y", "330", "-state", "256"]
    sendEvent ".c" "<Motion>" ["-x", "380", "-y", "300", "-state", "256"]
    check "save as: a stroke is being drawn" (← st.get).inkStroke.isSome
    let target := file "copy.pdf"
    withAutoPath target (emit ["saveAs"])
    let s5 ← st.get
    check "save as: written and opened" (s5.path == some target && s5.marks.marks.size == 1 &&
      !s5.marks.dirty) (← k.status)
    check "save as: the original stays" (same other (← IO.FS.readBinFile (file "other.pdf")))
    check "save as: the marks in the file" ((← fileMarks target) == "1 1") (← fileMarks target)
    parsedNothing "save as"
    -- 6. An encrypted file.
    openPath st (file "enc.pdf")
    let enc ← IO.FS.readBinFile (file "enc.pdf")
    smokeNoteAt st 100 100 "encrypted"
    answer "overwrite"
    emit ["save"]
    let enc2 ← IO.FS.readBinFile (file "enc.pdf")
    check "encrypted: written" (Save.isPrefix enc enc2 && enc.size < enc2.size) (← k.status)
    check "encrypted: reopened" ((← st.get).marks.marks.size == 1 && !(← st.get).marks.dirty)
      (← k.status)
    check "encrypted: the marks in the file" ((← fileMarks (file "enc.pdf")) == "1 1")
      (← fileMarks (file "enc.pdf"))
    parsedNothing "encrypted"
  appendLine out "done"
  st.modify ({ · with marks := {} })
  discard <| run ["destroy", "."]

/-- Smoke steps of a full page and of a shared comment (`LEANPDF_VIEWER_SMOKE_MODE=full`, tasks 29.8d,
29.11) on `full.pdf`: two text pages, `world` and `safe` on the first, which holds 4,090 annotations of
another program. Every check writes `ok NAME` or `FAIL NAME: DETAIL` into `full.txt`:

* `world` highlighted twice, in yellow and in green, and commented: the comment is the first
  highlight's, its icon yellow; a note at the page's corner keeps the point of its icon; with a text box
  and a drawing the page is full; each further mark is refused with a word and changes nothing (no text
  box opens), also by an import (`more.xfdf`: a note for each page), of which nothing is taken, and the second page still takes marks;
* the marks are saved and read back; the first highlight is deleted: the comment stays, its icon is
  green, undo and redo, and so it is saved again. -/
def smokeFull (st : IO.Ref State) (dir : String) : IO Unit := do
  if (← st.get).smokeStep != 0 then return
  st.modify ({ · with smokeStep := 1 })
  let out : System.FilePath := (dir : System.FilePath) / "full.txt"
  let file (name : String) : String := ((dir : System.FilePath) / name).toString
  let check (name : String) (ok : Bool) (detail : String := "") : IO Unit :=
    appendLine out (if ok then s!"ok {name}" else s!"FAIL {name}: {detail}")
  let k := saveKit st
  let path := file "full.pdf"
  let emit (words : List String) : IO Unit := discard <| run ("::leanpdf::emit" :: words)
  let marks : IO Marks.Store := return (← st.get).marks
  let select (page : Nat) (w : String) : IO Unit := do
    let .ok ix ← pageIndex st page | check s!"the text of page {page + 1}" false
    let some (a, b) := (ix.hits (Select.normQuery w))[0]? | check s!"the word {w}" false
    st.modify ({ · with sel := some (page, a, b), markSel := none })
  -- The ids of the highlights that have a comment, and the fill colours of the items of mark `id`.
  let owners : IO (List Nat) := do
    let s ← marks
    return (s.marks.toList.filter fun m => (s.commentOf m).isSome).map (·.id)
  let iconHas (id : Nat) (c : Marks.Color) : IO Bool := do
    let items := (← run [".c", "find", "withtag", s!"m{id}&&note"]).splitOn " "
    items.anyM fun i => do
      if i.isEmpty then return false
      let fill ← try run [".c", "itemcget", i, "-fill"] catch _ => pure ""
      return fill.toUpper == c.hex
  let stroke (y : Rat) : IO Unit := do
    st.modify ({ · with inkSession := none, inkStroke := some (0, #[⟨100, y⟩, ⟨200, y + 20⟩]) })
    inViewer (inkEnd st)
  -- 1. Two highlights and their comment.
  select 0 "world"
  emit ["highlight", "yellow"]
  select 0 "world"
  emit ["highlight", "green"]
  emit ["note"]
  discard <| run [".note.t", "insert", "end", "shared"]
  discard <| run [".note.b.save", "invoke"]
  discard <| run ["::leanpdf::noteEv", "escape"]
  check "shared: the comment is the first highlight's" ((← owners) == [1] && (← marks).marks.size == 3)
    s!"{← owners}, {(← marks).marks.size} marks"
  check "shared: a yellow icon" ((← iconHas 3 .yellow) && !(← iconHas 3 .green))
  -- 2. A note at the page's lower right corner, a text box, a drawing: the page is full.
  smokeNoteAt st 608 4 "corner"
  check "corner: the point of the icon" ((← marks).find? 4 |>.any (·.kind.same (.note "corner" (.point ⟨598, 14⟩))))
    s!"{((← marks).find? 4).map (reprStr ·.kind)}"
  inViewer (ftOpenAt st none 0 ⟨100, 600⟩ "" 12 (0, 0, 0))
  discard <| run [".c.ft", "insert", "end", "typed"]
  discard <| inViewer (commitFt st)
  stroke 500
  let full ← marks
  check "full: six marks" (full.marks.size == 6 && full.dirty) s!"{full.marks.size}, {← k.status}"
  -- 3. Everything that would add a seventh.
  let why := "page 1 would hold 4097 annotations, more than the 4096 a PDF reader here looks at"
  let refused (what words : String) (act : IO Unit) : IO Unit := do
    let before ← marks
    setStatus "?"
    act
    check s!"full: {what}: refused with a word" ((← k.status) == s!"{words}: {why}") (← k.status)
    check s!"full: {what}: nothing is changed" ((← marks).marks == before.marks &&
      (← st.get).ftEdit.isNone && (← run ["winfo", "exists", ".note"]) != "1")
  let undo0 := (← st.get).markHist.past.length
  let everyKind (when_ : String) : IO Unit := do
    refused s!"{when_}, highlight" "highlight not added" do
      select 0 "safe"
      emit ["highlight", "pink"]
    refused s!"{when_}, comment on a selection" "note not added" do
      select 0 "safe"
      emit ["note"]
    st.modify ({ · with sel := none, markSel := none })
    refused s!"{when_}, note" "note not added" (emit ["note", "60", "60"])
    refused s!"{when_}, text box" "text not added"
      (inViewer (ftOpenAt st none 0 ⟨100, 400⟩ "" 12 (0, 0, 0)))
    refused s!"{when_}, drawing" "drawing not added" (stroke 300)
  everyKind "before the save"
  check "full: no undo step" ((← st.get).markHist.past.length == undo0)
  refused "import" "more.xfdf: nothing imported" (importPath st (file "more.xfdf"))
  select 1 "second"
  emit ["highlight", "yellow"]
  check "full: page 2 takes a mark" ((← marks).marks.size == 7) (← k.status)
  emit ["undo"]
  -- 4. The save, and the page is as full afterwards.
  discard <| run ["set", "::leanpdf::autoAnswer", "overwrite"]
  let orig ← IO.FS.readBinFile path
  emit ["save"]
  let s1 ← marks
  check "save: six marks" ((← k.status).startsWith "saved 6 new, changed or deleted mark(s)" &&
    s1.marks.size == 6 && !s1.dirty && (← fileMarks path) == "6 6") (← k.status)
  check "save: the original is a prefix" (Save.isPrefix orig (← IO.FS.readBinFile path))
  check "save: the comment is the first highlight's" ((← owners) == [1] && (← iconHas 3 .yellow))
  refused "after the save, highlight" "highlight not added" do
    select 0 "safe"
    emit ["highlight", "pink"]
  -- 5. The first highlight goes: the comment stays on the text.
  st.modify ({ · with sel := none, markSel := some 1 })
  emit ["markDelete"]
  discard <| pumpUntil (return (← st.get).previewAsk.isNone)
  let gone : IO Bool := return (← owners) == [2] && (← marks).marks.size == 5 &&
    (← iconHas 3 .green) && !(← iconHas 3 .yellow)
  check "delete: the comment stays, a green icon" (← gone) s!"{← owners}, {(← marks).marks.size} marks"
  emit ["undo"]
  check "undo: as in the file" ((← owners) == [1] && !(← marks).dirty && (← iconHas 3 .yellow))
  emit ["redo"]
  check "redo: the comment stays" (← gone)
  emit ["save"]
  check "save again: the comment is the second highlight's" (!(← marks).dirty && (← gone) &&
    (← fileMarks path) == "5 5") (← k.status)
  appendLine out "done"
  st.modify ({ · with marks := {} })
  discard <| run ["destroy", "."]

/-- The mode `starts` (task 29.12c): `count` workers started one after the other, each asked for `info`
and stopped, from a task as the session does it, with the event loop running. `retry`: as the viewer
starts them (`ClientApp.startReady`); otherwise a single try each. Writes to `starts.txt` how many gave
no answer, and why the first did not. -/
def smokeStarts (st : IO.Ref State) (dir : String) (count : Nat) : IO Unit := do
  if (← st.get).smokeStep != 0 then return
  st.modify ({ · with smokeStep := 1 })
  let out : System.FilePath := (dir : System.FilePath) / "starts.txt"
  for retry in [false, true] do
    let task ← inViewer <| Effect.App.asTask (dedicated := true) (show Effect.App (Nat × String) from do
      let mut lost := 0
      let mut why := ""
      for _ in [0:count] do
        let (c, dead) ← Worker.ClientApp.startReady limits {} 0 [] 20000 (pure none)
          (if retry then Worker.ClientApp.maxStarts - 1 else 0)
        if let some e := dead then
          lost := lost + 1
          if why.isEmpty then why := s!"{e}, status {← c.exited?}"
        discard c.kill
      return (lost, why))
    repeat
      if ← IO.hasFinished task then break
      discard <| run ["update"]
      IO.sleep 1
    match ← IO.wait task with
    | .ok (lost, why) =>
      appendLine out s!"{if retry then "as the viewer" else "one try"}: {count} started, {lost} without an answer {why}"
    | .error e => appendLine out s!"FAIL {e}"
  appendLine out "done"
  discard <| run ["destroy", "."]

end LeanPdf.Shell.App.Viewer.Smoke
