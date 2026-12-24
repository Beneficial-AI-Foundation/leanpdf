import LeanPdf.Shell.App.Smoke.Panels
import LeanPdf.Shell.App.Smoke.DeepZoom
import LeanPdf.Shell.App.Smoke.Drop
import LeanPdf.Shell.App.Smoke.Links
import LeanPdf.Shell.App.Smoke.Saving
import LeanPdf.Shell.Run.Tk

/-!
# The viewer's test executable: smoke dispatcher and hooks (task 17.4a)

Plan.md §6 "Phase 17 — Capability theorems" (ledger Decisions 17.1 §8): `viewer-test`
(`SRC/LEAN/APPS/LeanPdfViewerTest.lean`) is the viewer plus its test drivers and is never shipped. It
reads the test-only environment (`LEANPDF_VIEWER_SMOKE`, `LEANPDF_VIEWER_SMOKE_MODE`,
`LEANPDF_VIEWER_DRIVE`, `LEANPDF_VIEWER_PLATFORM`, `LEANPDF_WORKER_DEADLINE_MS`,
`LEANPDF_SMOKE_OPENER`, `LEANPDF_VIEWER_TEST_FALLBACK`, `LEANPDF_VIEWER_WORKER_EXE`, and on macOS
`LEANPDF_SMOKE_FOREGROUND`, `LEANPDF_SMOKE_TRACE_ACTIVATION`) into a `Viewer.Hooks` record
(`hooksOfEnv`) and the shim's test options (`shimOptionsOfEnv`, task 17.6) and runs
`Viewer.main` with them. The shipped `viewer` runs
`Viewer.main` with the empty record, so none of this code or these variables is in it.
-/

namespace LeanPdf.Shell.App.Viewer.Smoke

open LeanPdf.Shell
open LeanPdf.Core.Doc (Doc)
open LeanPdf.Core.Raster (Clip.Image)
open LeanPdf.Core.Raster.Geom (Pt Box rotAdd toPage toScreen)

/-- Exercise the independent page warning through status changes and page switches (D25). -/
private def smokeFontWarning (st : IO.Ref State) (dir : String) : IO Unit := do
  let file := (dir : System.FilePath) / "warning.txt"
  let record (step : String) : IO Unit := do
    discard <| run ["update", "idletasks"]
    let s ← st.get
    let dim (key : String) := inViewer (run ["winfo", key, ".fontWarning"])
    let label ← run [".fontWarning", "cget", "-text"]
    let status ← run [".status", "cget", "-text"]
    IO.FS.withFile file .append fun h => do
      h.putStrLn s!"{step} {s.page} {s.paintsHelvetica} {(← dim "manager") == "pack"} \
        {← dim "width"} {← dim "height"} {← dim "reqwidth"} {← dim "reqheight"}|{label}|{status}"
  record "open"
  find st ["next", "Total"]
  record "find"
  zoom st "actual" none
  record "zoom"
  setStatus "another message"
  record "status"
  goTo st 1
  record "embedded"
  goTo st 0
  record "return"
  discard <| run ["wm", "geometry", ".", "640x720"]
  discard <| run ["update"]
  record "narrow"
  discard <| run ["destroy", "."]

/-- One step of the smoke test. Every step but the last schedules the next one 300 ms later
(the prefetch runs 100 ms after a page is shown). Files written into the smoke directory:
* step 0: `f` (fit page; the viewer opens in Automatic Zoom);
* step 1: `page-1.ppm` (fit page), then `Next`;
* step 2: `page-2.ppm`, `state.txt` (title, status, page; the status says whether page 2
  came from the prefetched cache); then `Home`, `0` (100 %);
* step 3: `zoom-100.ppm`, then `+`; step 4: `zoom-in.ppm` (125 %), then `-` `-`;
* step 5: `zoom-out.ppm` (75 %), then `r`; step 6: `rot.ppm` (75 %, 90°), then `R` and
  `+` ×4 (200 %), and the scroll test: `Down`, `Next` must scroll within page 1; `Next`
  repeated must reach page 2; `Prior` at the top of page 2 must reach the bottom of page 1;
  results in `view.txt`.
A document that failed to open ends after step 2. -/
def smoke (st : IO.Ref State) : IO Unit := do
  let s ← st.get
  let some dir := s.smokeDir | return
  if s.smokeMode == "fontWarning" then smokeFontWarning st dir; return
  if s.smokeMode == "text" then smokeText st dir; return
  if s.smokeMode == "worker" then
    try smokeWorker st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "worker.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "opening" || s.smokeMode == "fallback" then
    try
      if s.smokeMode == "opening" then smokeOpening st dir else smokeFallback st dir
    catch e =>
      -- Appended, after the lines already written.
      appendLine ((dir : System.FilePath) / s!"{s.smokeMode}.txt") s!"error: {e}"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "nav" then smokeNav st dir; return
  if s.smokeMode == "menu" then smokeMenu st dir; return
  if s.smokeMode == "toolbar" then smokeToolbar st dir; return
  if s.smokeMode == "bubble" then
    try smokeBubble st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "bubble.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "save" || s.smokeMode == "reopen" || s.smokeMode == "encrypted" ||
      s.smokeMode == "edit" then
    let name := s!"{s.smokeMode}.txt"
    try
      if s.smokeMode == "save" then smokeSave st dir
      else if s.smokeMode == "reopen" then smokeReopen st dir
      else if s.smokeMode == "edit" then smokeEdit st dir
      else smokeEncrypted st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / name) s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "files" then
    try smokeFiles st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "files.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "undo" then
    try smokeUndo st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "undo.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "xfdf" then
    try smokeXfdf st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "xfdf.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "modes" || s.smokeMode == "scroll" then
    let name := s!"{s.smokeMode}.txt"
    try
      if s.smokeMode == "modes" then smokeModes st dir else smokeScroll st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / name) s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "wheelflow" then
    try smokeWheelFlow st dir
    catch e =>
      -- Task 10.c2: appended, after the lines already written.
      appendLine ((dir : System.FilePath) / "wheelflow.txt") s!"error: {e}"
      progressLine s!"wheelflow-progress: error: {e}"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "async" then
    try smokeAsync st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "async.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "keys" then
    try smokeKeys st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "keys.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "r4" then
    try smokeR4 st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "r4.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "honest" then
    try smokeHonest st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "honest.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "opensettings" then
    try smokeOpenSettings st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "opensettings.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "thumbs" || s.smokeMode == "thumbperf" then
    try
      if s.smokeMode == "thumbs" then smokeThumbs st dir else smokeThumbPerf st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / s!"{s.smokeMode}.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "interleave" then
    try smokeInterleave st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "interleave.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "deepzoom" then
    try smokeDeepZoom st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "deepzoom.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "stopped" then
    try smokeStopped st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "stopped.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "attach" then
    try smokeAttach st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "attach.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "layers" then
    try smokeLayers st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "layers.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "notemove" then
    try smokeNoteMove st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "notemove.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "noteclose" then
    try smokeNoteClose st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "noteclose.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "tint" then
    try smokeTint st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "tint.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "dismiss" then
    try smokeDismiss st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "dismiss.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "tools" then
    try smokeTools st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "tools.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "savedlg" then
    try smokeSaveDialogs st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "savedlg.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "lockdown" then
    try smokeLockdown st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "lockdown.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "drop" then
    try smokeDrop st dir
    catch e =>
      -- Appended, after the checks already written.
      appendLine ((dir : System.FilePath) / "drop.txt") s!"FAIL no error: {e}"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "links" then
    try smokeLinks st dir
    catch e =>
      -- Appended, after the checks already written.
      appendLine ((dir : System.FilePath) / "links.txt") s!"FAIL no error: {e}"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "saving" || s.smokeMode == "saving-deaf" then
    try smokeSaving st dir (s.smokeMode == "saving-deaf")
    catch e =>
      -- Appended, after the checks already written.
      appendLine ((dir : System.FilePath) / "saving.txt") s!"FAIL no error: {e}"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "starts" || s.smokeMode == "starts-long" then
    try smokeStarts st dir (if s.smokeMode == "starts" then 30 else 2000)
    catch e =>
      appendLine ((dir : System.FilePath) / "starts.txt") s!"FAIL no error: {e}"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "full" then
    try smokeFull st dir
    catch e =>
      -- Appended, after the checks already written.
      appendLine ((dir : System.FilePath) / "full.txt") s!"FAIL no error: {e}"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "editors" || s.smokeMode == "editors-shot" then
    try
      if s.smokeMode == "editors" then smokeEditors st dir else smokeEditorsShot st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "editors.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "m9" || s.smokeMode == "m9-reopen" || s.smokeMode == "m9-shot" then
    let name := s!"{s.smokeMode}.txt"
    try
      if s.smokeMode == "m9" then smokeM9 st dir
      else if s.smokeMode == "m9-shot" then smokeM9Shot st dir
      else smokeM9Reopen st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / name) s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  if s.smokeMode == "marks" then
    try smokeMarks st dir
    catch e =>
      IO.FS.writeFile ((dir : System.FilePath) / "marks.txt") s!"error: {e}\n"
      discard <| run ["destroy", "."]
    return
  st.modify ({ · with smokeStep := s.smokeStep + 1 })
  -- Writing an empty photo fails in Tk; that only means there is nothing to write.
  let write (name : String) : IO Unit :=
    try discard <| run [photoOf (← st.get).page, "write", ((dir : System.FilePath) / name).toString,
      "-format", "ppm"]
    catch _ => pure ()
  let next : IO Unit := discard <| run ["after", "300", "::leanpdf::emit smoke"]
  let yview : IO String := run [".c", "yview"]
  match s.smokeStep with
  | 0 =>
    -- Fit page first (the default is Automatic Zoom, task 9.7), so that Next turns the page
    -- and the prefetch of page 2 happens before step 1 looks at it.
    sendKey "f"
    next
  | 1 =>
    write "page-1.ppm"
    if s.pageCount ≥ 2 then sendKey "Next"
    next
  | 2 =>
    if s.pageCount ≥ 2 then write "page-2.ppm"
    let title ← run ["wm", "title", "."]
    let status ← run [".status", "cget", "-text"]
    -- Task 19.7: the page area's messages (a file that cannot open, a page that failed to
    -- render), one line each, newlines as ` | `.
    let canvasText (tag : String) : IO String := do
      if (← run [".c", "find", "withtag", tag]).isEmpty then return ""
      return (← run [".c", "itemcget", tag, "-text"]).replace "\n" " | "
    IO.FS.writeFile ((dir : System.FilePath) / "state.txt")
      s!"title: {title}\nstatus: {status}\npage: {(← st.get).page + 1}/{s.pageCount}\n\
        open-message: {← canvasText "openerr"}\npage-message: {← canvasText "perr"}\n"
    if s.pageCount ≥ 2 then
      sendKey "Home"; sendKey "0"; next
    else discard <| run ["destroy", "."]
  | 3 => write "zoom-100.ppm"; sendKey "plus"; next
  | 4 => write "zoom-in.ppm"; sendKey "minus"; sendKey "minus"; next
  | 5 => write "zoom-out.ppm"; sendKey "r"; next
  | 6 =>
    write "rot.ppm"
    sendKey "R"
    for _ in [0:4] do sendKey "plus"
    let x0 ← run [".c", "xview"]
    let y0 ← yview
    sendKey "Down"
    let y1 ← yview
    sendKey "Next"
    let y2 ← yview
    let p2 := (← st.get).page + 1
    let mut n := 0
    while (← st.get).page == 0 && n < 30 do
      sendKey "Next"; n := n + 1
    let p3 := (← st.get).page + 1
    let y3 ← yview
    sendKey "Prior"
    let p4 := (← st.get).page + 1
    let y4 ← yview
    let s' ← st.get
    IO.FS.writeFile ((dir : System.FilePath) / "view.txt")
      s!"scaling-milli: {(s'.scaling * 1000).floor}\nzoom: {View.zoomPct s'.shownZoom s'.scaling}\n\
        x0: {x0}\ny0: {y0}\ny-down: {y1}\ny-pagedown: {y2}\npage-after-pagedown: {p2}\n\
        pagedowns: {n}\npage-after-pagedowns: {p3}\ny-page2: {y3}\n\
        page-after-prior: {p4}\ny-prior: {y4}\ncache-entries: {s'.cache.entries.size}\n\
        status: {← run [".status", "cget", "-text"]}\n"
    discard <| run ["destroy", "."]
  | _ => discard <| run ["destroy", "."]

/-- The usage lines of the test executable's environment variables. -/
def testUsage : String :=
  "
LEANPDF_VIEWER_SMOKE=DIR: scripted smoke test writing images and state into DIR, then exit
(LEANPDF_VIEWER_SMOKE_MODE=text: the selection/copy/search steps instead;
LEANPDF_VIEWER_SMOKE_MODE=nav: the outline/link/history/go-to steps;
LEANPDF_VIEWER_SMOKE_MODE=menu: the menubar steps;
LEANPDF_VIEWER_SMOKE_MODE=toolbar: the toolbar and sidebar steps;
LEANPDF_VIEWER_SMOKE_MODE=marks: the highlight and note steps;
LEANPDF_VIEWER_SMOKE_MODE=bubble: the selection bubble and Highlight pop-over steps;
LEANPDF_VIEWER_SMOKE_MODE=save / reopen / encrypted: the save flow, reopening the saved file,
saving an encrypted file).
LEANPDF_VIEWER_SMOKE_MODE=xfdf: XFDF export and import (task 9.11);
LEANPDF_VIEWER_SMOKE_MODE=files: the files-touched panel around a Save As (task 17.8);
LEANPDF_VIEWER_SMOKE_MODE=editors: Add text and Draw, save, move, delete (task 9.9);
=editors-shot: a text box, a drawing and the Draw pop-over, kept up 20 s for a screenshot;
LEANPDF_VIEWER_SMOKE_MODE=modes: the view-mode steps; =scroll: scroll the document through in
the vertical mode and write timings (a benchmark).
LEANPDF_VIEWER_SMOKE_MODE=lockdown: Tk send and hostile X resources (task 8.7).
LEANPDF_VIEWER_SMOKE_MODE=drop: files dropped on the window, and the text being typed
when another file opens (tasks 28.15, 28.16).
LEANPDF_VIEWER_SMOKE_MODE=links: the External link dialog and what its buttons do (task 28.18).
LEANPDF_SMOKE_OPENER=PROGRAM (smoke runs only): the program that gets a confirmed web address as
its one argument, in place of the web browser. This test program never starts a browser; without
the variable it opens nothing.
LEANPDF_VIEWER_SMOKE_MODE=async: rendering on worker threads, placeholders, stale results
(task 8.8).
LEANPDF_VIEWER_DRIVE=1: test hook keeping Tk's send command (SRC/TOOLS/viewer-corpus.sh drives
the viewer through it); without it other X clients cannot send Tcl to the viewer.
LEANPDF_VIEWER_SMOKE_MODE=opensettings: the document open settings steps (task 9.r8).
LEANPDF_VIEWER_PLATFORM=aqua (smoke runs only): the aqua key mapping on X11.
LEANPDF_WORKER_DEADLINE_MS=N (smoke runs only): the worker request deadline.
LEANPDF_VIEWER_SMOKE_MODE=opening: opening files through the document worker (task 29.9);
=fallback: what a file does without a worker.
LEANPDF_VIEWER_SMOKE_MODE=saving: saves and previews through the document worker, stalled ones too
(task 29.10); =saving-deaf: the same with a checking worker that reads nothing.
LEANPDF_VIEWER_SMOKE_MODE=full: a page with no room for another mark (task 29.11) and two
highlights on one text with a comment (task 29.8d).
LEANPDF_VIEWER_WORKER_EXE=FILE (smoke runs only): the worker executable, e.g. a missing one.
LEANPDF_VIEWER_TEST_FALLBACK=1 (smoke runs only): the in-process fallback of viewer-dev.
macOS: a smoke run stays in the background (never activated, windows transparent and off
screen) unless LEANPDF_SMOKE_FOREGROUND=1; LEANPDF_SMOKE_TRACE_ACTIVATION=1 logs each blocked
activation call."

/-- The test hooks from this process's environment: a smoke run under `LEANPDF_VIEWER_SMOKE=DIR`
(mode `LEANPDF_VIEWER_SMOKE_MODE`, the aqua mapping under `LEANPDF_VIEWER_PLATFORM=aqua`, the
worker deadline `LEANPDF_WORKER_DEADLINE_MS`, the in-process fallback of `viewer-dev` under
`LEANPDF_VIEWER_TEST_FALLBACK=1`). -/
def hooksOfEnv : IO Hooks := do
  let smokeDir ← IO.getEnv "LEANPDF_VIEWER_SMOKE"
  let smokeMode := (← IO.getEnv "LEANPDF_VIEWER_SMOKE_MODE").getD ""
  let smk := smokeDir.map (·, smokeMode)
  let forceAqua := smk.isSome && (← IO.getEnv "LEANPDF_VIEWER_PLATFORM") == some "aqua"
  let deadline ← if smk.isSome then
      pure ((← IO.getEnv "LEANPDF_WORKER_DEADLINE_MS").bind String.toNat?)
    else pure none
  -- Task 29.9: `viewer-test` stands in for `viewer-dev`, whose window a test cannot hide.
  let dev := smk.isSome && (← IO.getEnv "LEANPDF_VIEWER_TEST_FALLBACK") == some "1"
  return { smoke := smk, forceAqua, workerDeadlineMs := deadline, usage := testUsage,
           fallback := if dev then some Fallback.InProcess.ops else none }

/-- The shim's test options from this process's environment (task 17.6; before task 17.4a/17.6
`SRC/NATIVE/c/tk_shim.c` read them itself, so the shipped viewer did): Tk's `send` kept under
`LEANPDF_VIEWER_DRIVE=1` (the drive mode of `SRC/TOOLS/viewer-corpus.sh`); on macOS the
background mode of a smoke run (task 10.11: `LEANPDF_VIEWER_SMOKE` set and not empty, unless
`LEANPDF_SMOKE_FOREGROUND=1`) and its activation trace (`LEANPDF_SMOKE_TRACE_ACTIVATION=1`). -/
def shimOptionsOfEnv : IO Unit := do
  let keepSend := (← IO.getEnv "LEANPDF_VIEWER_DRIVE") == some "1"
  let smoke := ((← IO.getEnv "LEANPDF_VIEWER_SMOKE").getD "") != ""
  let background := smoke && (← IO.getEnv "LEANPDF_SMOKE_FOREGROUND") != some "1"
  let trace := (← IO.getEnv "LEANPDF_SMOKE_TRACE_ACTIVATION") == some "1"
  Shim.setTestOptions keepSend background trace

/-- The backend of `viewer-test` (task 17.4b): the Tk backend, whose event handler first runs
the smoke step (`smoke`, raw `IO` in the test executable) on a `smoke` event and then hands
every event to the viewer's handler (for `smoke` only its `syncMenus`). An exception of the
step goes to the status line, as the viewer's `guarded` does. A confirmed web address goes to the
stand-in opener (`standIn`) and never to a browser, in every mode. `workerExe`: another worker
executable (`LEANPDF_VIEWER_WORKER_EXE`, task 29.9: the smoke test names a missing one). -/
def backend (st : IO.Ref State) (workerExe : Option String := none) : Run.Backend :=
  let base := Run.Tk.backend
  { base with
    workerExe := match workerExe with
      | some e => pure (e : System.FilePath)
      | none => base.workerExe
    openUri := Run.Tk.openWith standIn
    setEmitHandler := fun h => base.setEmitHandler fun args => do
      if args == #["smoke"] then
        -- In the middle of a save (task 29.10): what the step wanted done there, else the event comes
        -- again later.
        if (← st.get).busy.isSome then
          match ← busyAct.modifyGet fun a => (a, none) with
          | some act => act
          | none => discard <| run ["after", "100", "::leanpdf::emit smoke"]
          return
        try smoke st
        catch e =>
          try inViewer (setStatus s!"error: {e}") catch _ => IO.eprintln s!"viewer: {e}"
      h args }

/-- **The zero-refusal check** (task 17.4b): the monitor's refusal count of the finished run,
then a forged grant — a read of a path no dialog or command line named, claimed to come from
an open dialog — must be refused (the count grows by exactly one). Printed on stderr and, under
`LEANPDF_SMOKE_REFUSALS=FILE` (set by `SRC/TOOLS/viewer-smoke.sh` and
`SRC/TOOLS/viewer-corpus.sh`), appended to `FILE` as `refusals N forged refused|ALLOWED`; under
`LEANPDF_SMOKE_TRACE=1` (a recorded run) the refused operations follow on stderr. -/
def refusalReport (ctx : Run.Ctx) (args : List String) : IO Unit := do
  let n := (← ctx.state.get).mon.refusals
  let forged : Effect.Grant := ⟨"/etc/hostname", .openDialog⟩
  let ok ← try
      discard <| ctx.run (Effect.App.perform (.readFile forged 16 .inputBytes))
      pure false
    catch _ => pure ((← ctx.state.get).mon.refusals == n + 1)
  let line := s!"refusals {n} forged {if ok then "refused" else "ALLOWED"}"
  IO.eprintln s!"viewer-test: monitor {line}"
  -- Under `LEANPDF_SMOKE_TRACE=1` the run recorded its trace: the refused operations.
  for e in (← ctx.state.get).trace do
    if e.startsWith "refuse " then IO.eprintln s!"viewer-test: {e}"
  if let some f ← IO.getEnv "LEANPDF_SMOKE_REFUSALS" then
    let mode := (← IO.getEnv "LEANPDF_VIEWER_SMOKE_MODE").getD ""
    let h ← IO.FS.Handle.mk f .append
    h.putStrLn s!"{line} mode={mode} args={args}"

/-- Entry point of `viewer-test`: a run as the stand-in opener ends at once (`actAsOpener`); else the shim's test options (`shimOptionsOfEnv`), then the viewer
program with the hooks of `hooksOfEnv`, run by the interpreter with the test backend
(`backend`) in a context the smoke steps share (`liveCtx`); at the end the zero-refusal check
(`refusalReport`), then the process exits (as the shipped viewer does, `Viewer.main`). -/
def main (args : List String) : IO UInt32 := do
  if let some code ← actAsOpener args then return code
  shimOptionsOfEnv
  let hooks ← hooksOfEnv
  if hooks.smoke.isSome then opener.set (← IO.getEnv "LEANPDF_SMOKE_OPENER")
  let st ← IO.mkRef ({} : State)
  let record := (← IO.getEnv "LEANPDF_SMOKE_TRACE") == some "1"
  let workerExe ← if hooks.smoke.isSome then IO.getEnv "LEANPDF_VIEWER_WORKER_EXE" else pure none
  let ctx ← Run.Ctx.new (backend st workerExe) { args } record
  liveCtx.set (some ctx)
  let code ← ctx.run (Viewer.program args { hooks with state := some st })
  if args.length ≤ 1 && args != ["--help"] && args != ["-h"] then refusalReport ctx args
  IO.Process.exit (if code > 255 then 1 else code.toUInt8)

end LeanPdf.Shell.App.Viewer.Smoke
