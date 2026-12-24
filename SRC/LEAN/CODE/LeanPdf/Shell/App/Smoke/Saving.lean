import LeanPdf.Shell.App.Smoke.Save
import LeanPdf.Shell.App.Smoke.Drop
import LeanPdf.Shell.App.Smoke.Modes

/-!
# Viewer smoke driver: saves and previews through the document worker (task 29.10)

Plan.md §6 Phase 12 ("Restricted, stoppable document worker"). The mode `saving` of `viewer-test`
(`SRC/TOOLS/viewer-smoke.sh`, case 29.10): the viewer's process builds, checks and previews nothing
itself; a worker that stalls or stops reading ends the save at its deadline with a message, the
window goes on meanwhile, and the file on disk stays byte for byte as it was.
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
    check "the word" false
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
    let ended ← pumpUntil (return (← st.get).previewAsk.isNone)
    let s4 ← st.get
    check "stalled preview: message" (ended && (← k.status) == previewRefusal
      s!"the document took too long (no answer within {limit}; its worker was stopped)") (← k.status)
    check "stalled preview: the window goes on" ((← gap) < 250) s!"largest gap {← gap} ms"
    check "stalled preview: the earlier one stays" (colourIn s4.preview == some .green)
    stall []
    fresh
    -- 2c. A preview that arrives after its edit.
    recolour .blue
    let came ← pumpUntil (return (← st.get).previewAsk.isNone)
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

end LeanPdf.Shell.App.Viewer.Smoke
