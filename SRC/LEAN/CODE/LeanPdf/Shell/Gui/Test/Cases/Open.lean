import LeanPdf.Shell.Gui.Test.Answers
import LeanPdf.Shell.Gui.Test.System

/-!
# Cases: opening a file, the worker, the start and the end (task 30.15)

Test-only, never shipped. Most of these run with the real worker, or with a stand-in for it that
sleeps, dies or refuses (`Test/System.lean`). What only the program itself can show (its exit codes, its messages on the
terminal, a missing display) is in `SRC/TOOLS/gui-smoke.sh`.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App

/-- A file, its pages, its end. -/
def basicCase : Test Unit := do
  onFile (← (squares 2).save "two.pdf") fun d => do
    d.showsPage 0
    d.reads "page 1/2"
    same "title" (← d.title) "two.pdf - page 1/2 - LeanPDF"
    d.key .end; d.calm
    d.showsPage 1
    same "title" (← d.title) "two.pdf - page 2/2 - LeanPDF"

/-- Names that a shell, Tcl or a markup would read in another way. -/
def oddNameCase : Test Unit := do
  -- Windows has no file with one of `"<>` in its name.
  let quoted := if System.Platform.isWindows then "it's 'quoted' & (b).pdf" else "it's \"quoted\" & <b>.pdf"
  for name in ["a [exit] $x {b}.pdf", quoted, "-- %s ü 文.pdf"] do
    onFile (← (squares 1).save name) fun d => do
      d.showsPage 0
      same "title" (← d.title) s!"{name} - page 1/1 - LeanPDF"
      d.menu 4 "Files touched..."
      let (_, log) ← d.monitor
      check "the log has the name" (log.any (·.path.endsWith name))

/-- The texts of the window as one, for what must not be in it. -/
def Drive.everything (d : Drive) : IO String := return " ".intercalate (((← d.status) :: (← d.title) :: (← d.shown)))

/-- Checks that nothing in the window is written for programmers. -/
def Drive.plainWords (d : Drive) : Test Unit := do
  let text ← d.everything
  for part in ["LeanPdf.", "LimitKind", "limitExceeded", "Except", "some "] do
    check s!"no \"{part}\" in: {text}" ((text.splitOn part).length == 1)

/-- Files that cannot be opened. -/
def badCase : Test Unit := do
  let dir := (← read).dir
  for (what, file) in [("missing", dir / "missing.pdf"), ("a folder", dir)] do
    match ← live file with
    | .error code => fault s!"{what}: no window, exit code {code}"
    | .ok d =>
      d.elapse 40
      check s!"{what}: the reason is in the window: {← d.status}" (((← d.status).splitOn "could not be read").length == 2)
      same s!"{what}: title" (← d.title) "LeanPDF"
      d.finish
  for (name, bytes) in [("text.pdf", "This is not a PDF.\n".toUTF8), ("empty.pdf", ByteArray.empty),
      ("cut.pdf", (squares 2).bytes.extract 0 300), ("noise.pdf", ⟨(Array.range 5000).map fun i => (i * i / 7).toUInt8⟩)] do
    let file := dir / name
    IO.FS.writeBinFile file bytes
    onFile file fun d => do
      let s ← d.state
      if s.files.failed then
        check s!"{name}: the reason is in the window: {← d.status}" (((← d.status).splitOn "could not be opened").length == 2)
        d.plainWords
        same s!"{name}: title" (← d.title) "LeanPDF"
      else check s!"{name}: it is opened or refused" s.files.doc.isSome
      -- The window is alive.
      d.menu 4 "About LeanPDF"
      d.reads "Version "

/-- Every fourth file of `SRC/TEST/adversarial`, from file `part`: opened or refused in plain words, its first
page drawn or not, and the window goes on. -/
def hostileCase (part : Nat) : Test Unit := do
  let files := (← System.FilePath.readDir "SRC/TEST/adversarial").map (·.path)
  let files := (files.filter (·.extension == some "pdf")).qsort (·.toString < ·.toString)
  check s!"there are files: {files.size}" (50 < files.size)
  for (file, i) in files.toList.zipIdx do
    if i % 4 != part then continue
    try
      onFile file fun d => do
        d.plainWords
        let s ← d.state
        if s.files.doc.isNone then
          check s!"{file.fileName}: the reason is in the window" (!s.chrome.status.isEmpty)
        d.key .end; d.calm
        d.menu 4 "About LeanPDF"; d.reads "Version "
    catch e => fault s!"{file}: {e}"

/-- A page over a limit. -/
def limitCase : Test Unit := do
  onFile "SRC/TEST/adversarial/bombs/flate-1g.pdf" fun d => do
    d.plainWords
    let s ← d.state
    check s!"the window says that something is missing: {← d.status}"
      (s.files.failed || s.canvas.failed.contains 0 || s.canvas.unfinished.contains 0 || !s.chrome.status.isEmpty)

/-- Opens a file `/tmp/NAME` of a made-up disk with `File > Open...`. -/
def Drive.opensNext (d : Drive) (name : String) : Test Unit := do
  d.disk.set (some { files := [("/tmp/" ++ name, (squares 1).bytes)] })
  d.ctrl 'o'; d.write name; d.key .enter

/-- Another document in the same window. -/
def transitionsCase : Test Unit := do
  let first := { facts 9 with openSettings := {
    title := some "The first one".toUTF8.toList, prefs := { displayDocTitle := true } } }
  scripted (plain first [{ title := "Only in the first", depth := 0, target := .page 4 .fit, count := none }]) fun d w => do
    d.calm
    d.press "Only in the first"; d.calm
    d.key (.character 'r'); d.key (.character '+') { shift := true }; d.calm
    d.ctrl 'g'
    d.isOn "in the first" 4
    -- The worker keeps the second one waiting: nothing of the first may look like the second.
    w.answer.set fun _ => none
    d.key .escape
    d.opensNext "second.pdf"
    d.elapse 100
    same "while it opens" (← d.title) "second.pdf - LeanPDF"
    check "no page of the first is left" (← d.state).pages.isEmpty
    let (x, y) ← d.middle
    check "nor in the window" ((← d.pixel x y) != colour 4)
    w.answer.set (plain (facts 2)); d.calm
    let s ← d.state
    same "title" (← d.title) "second.pdf - page 1/2 - LeanPDF"
    same "rotation" (View.rotDeg s.canvas.rot) 0
    check "the zoom is the automatic one" (s.canvas.choice == .auto)
    check "no history" (!s.context.canBack && !s.context.canForward)
    check "no outline" !(← d.says "Only in the first")
    d.showsPage 0
    -- A document that cannot be opened leaves an empty window that says so.
    w.answer.set fun | .docFacts => said (.error .openFailed "it is broken") | _ => none
    d.opensNext "third.pdf"; d.calm
    check s!"the reason: {← d.status}" ((← d.status).startsWith "/tmp/third.pdf could not be opened: ")
    check "no page of the second is left" (← d.state).pages.isEmpty
    -- And the next one opens.
    w.answer.set (plain (facts 3))
    d.opensNext "fourth.pdf"; d.calm
    d.showsPage 0
    -- Of two that are opened quickly the later one is shown.
    w.answer.set fun _ => none
    d.opensNext "fifth.pdf"; d.elapse 50
    d.opensNext "sixth.pdf"; d.elapse 50
    w.answer.set (plain (facts 4)); d.calm
    same "the later one" (← d.title) "sixth.pdf - page 1/4 - LeanPDF"

/-- What a document asks for on opening, from a real file. -/
def settingsCase : Test Unit := do
  let n := freeObject 5
  let p : Paper := { squares 5 with
    catalog := s!"/PageLayout /TwoColumnLeft /PageMode /UseThumbs /OpenAction [{pageObject 2} 0 R /Fit] \
      /ViewerPreferences << /DisplayDocTitle true /Direction /R2L >>"
    objects := ["<< /Title (A title of its own) >>"], trailer := s!"/Info {n} 0 R" }
  onFile (← p.save "settings.pdf") fun d => do
    let s ← d.state
    check "two columns" (s.canvas.mode == .vertical && s.canvas.spread == .odd)
    check "right to left" s.canvas.rtl
    check "the thumbnails" (Side.visible s && s.side.panel == .thumbnails)
    d.isOn "the page of the open action" 2
    same "the title" (← d.title) "A title of its own - page 3/5 - LeanPDF"
    let a ← need "page 3" (← d.pageBox 2)
    let b ← need "page 4" (← d.pageBox 3)
    check "page 3 is right of page 4" (b.x + b.w ≤ a.x)
  let single : Paper := { squares 3 with catalog := "/PageLayout /SinglePage /OpenAction [99 0 R /Fit] /PageMode /Nonsense" }
  onFile (← single.save "single.pdf") fun d => do
    check "single page" ((← d.state).canvas.mode == .page)
    d.isOn "an action without a page" 0
    d.showsPage 0

/-- A worker that never answers. -/
def stallCase : Test Unit := do
  let file ← (squares 1).save "one.pdf"
  match ← live file (backend := ← standIn "sleeper" .sleeps) with
  | .error code => fault s!"exit code {code}"
  | .ok d =>
    try
      let start ← IO.monoMsNow
      d.elapse 200
      d.reads "opening "
      d.menu 4 "About LeanPDF"
      d.reads "Version "
      d.press "Close"
      check "it is still opening" (← d.state).files.opening.isSome
      d.until' "the open ends" (·.files.opening.isNone) 40
      let ms := (← IO.monoMsNow) - start
      check s!"at the worker's deadline of 20 s: {ms} ms" (15000 < ms && ms < 30000)
      check s!"the reason: {← d.status}" (((← d.status).splitOn "could not be opened").length == 2)
      d.plainWords
      d.ctrl 'q'
      same "it quits" (← d.ended.get) (some 0)
    catch e => fault (toString e)
    d.finish

/-- No worker, or one that refuses to run. -/
def noWorkerCase : Test Unit := do
  let file ← (squares 1).save "one.pdf"
  let missing := (← read).dir / "no-such-worker"
  match ← live file (backend := { workerExe := pure missing }) with
  | .error code => same "without a worker: exit code" code 1
  | .ok d => fault "without a worker a window was opened"; d.finish
  match ← live file (backend := ← standIn "refusing" (.refuses 4)) with
  | .error code => same "a worker that refuses: exit code" code 1
  | .ok d =>
    try
      d.calm
      let status ← d.status
      check s!"the window says why: {status}" ((status.splitOn "could not confine itself").length == 2)
      check "nothing is opened" (← d.state).pages.isEmpty
      d.plainWords
      same "it was started once" (← IO.FS.lines (← countFile "refusing")).size 1
    catch e => fault (toString e)
    d.finish

/-- A worker that is killed before its first answer: replaced after a signal, at most twice. Windows has no signals, so there
(`Client.killedBySignal`) nothing is started again and the window says how it ended. -/
def startsCase : Test Unit := do
  let file ← (squares 2).save "two.pdf"
  match ← live file (backend := ← standIn "dying" .dies) with
  | .error code => fault s!"exit code {code}"
  | .ok d =>
    try
      d.calm
      if ← byRole then
        check s!"the window says why: {← d.status}" (((← d.status).splitOn "(exit 1)").length == 2)
        check "nothing is opened" (← d.state).pages.isEmpty
        d.plainWords
        same "it was started once" (← IO.FS.lines (← countFile "dying")).size 1
      else
      d.showsPage 0
      same "the third one is used" (← IO.FS.lines (← countFile "dying")).size 3
    catch e => fault (toString e)
    d.finish

/-- **Waits until the worker has nothing to do and gets nothing more by itself.** `Drive.calm` is not enough: the texts
and links of the pages in view are asked for 150 ms after the pages rest (`Overlay.rested`), which may be after it. -/
def Drive.idle (d : Drive) : Test Unit :=
  d.until' "the worker has nothing to do" fun s => quiet s && s.overlay.looking.isNone && !Overlay.lacks s

/-- A worker that is killed, and one that hangs, are replaced. -/
def restartCase : Test Unit := do
  onFile (← (squares 30).save "thirty.pdf") fun d => do
    d.idle
    d.showsPage 0
    let (w, n) ← d.worker
    killed w
    d.key .end; d.calm
    d.showsPage 29
    let (_, m) ← d.worker
    check s!"another worker: {n}, then {m}" (n < m)
    check s!"it is said: {← d.status}" ((← d.status).startsWith "the previous document worker stopped: ")
    -- One that stands still is stopped at the deadline, and the page says so; until then the window is
    -- alive. The next picture comes from a new worker. The page must be what this worker is asked for next: from
    -- a less urgent request it would be taken away much earlier (`hurryCase`).
    d.idle
    let (w, _) ← d.worker
    standsStill w
    d.key .home; d.elapse 100
    d.menu 4 "About LeanPDF"; d.reads "Version "; d.key .escape
    d.calm
    check s!"the page says why it is missing: {← d.status}"
      ((← d.status).startsWith "page 1: cannot render: " && (← d.state).canvas.failed.contains 0)
    d.key (.character '+') { shift := true }; d.calm
    d.showsPage 0
    check "a third worker" (m < (← d.worker).2)

/-- **A page in view does not wait for a worker that hangs on something less urgent**: that one is replaced after
250 ms (`Worker.ClientApp.Config.preemptMs`), not at the deadline, and the page is drawn. -/
def hurryCase : Test Unit := do
  onFile (← (squares 30).save "thirty.pdf") fun d => do
    d.idle
    let (w, n) ← d.worker
    standsStill w
    -- The next page is there already; the one after it is asked for in advance.
    d.menu 2 "Page Scrolling"
    d.menu 3 "Next page"
    d.elapse 40
    let s ← d.state
    check "a page out of view is asked for, none in view" (!s.work.pending.isEmpty && s.work.pending.all (0 < ·.prio))
    same "no other worker yet" (← d.worker).2 n
    let start ← IO.monoMsNow
    d.key .end; d.calm
    let ms := (← IO.monoMsNow) - start
    d.showsPage 29
    check s!"long before the deadline: {ms} ms" (ms < 10000)
    check "nothing is missing" (← d.state).canvas.failed.isEmpty
    check "by another worker" (n < (← d.worker).2)

/-- What a page contains whose drawing takes long: half a million letters that are not painted, in the font `F`. -/
def slowContent (i : Nat) : String :=
  let line := s!"({"".pushn 'a' 200}) Tj T*\n"
  s!"{square i}BT /F 1 Tf 3 Tr 1 TL 20 780 Td {String.join (List.replicate 2500 line)}ET\n"

/-- **A page whose text takes long costs one worker when the reader leaves it, not one for each page after it.** The
worker stops a request for a more urgent one after 250 ms (`Worker.ClientApp.Config.preemptMs`), so the reader stays
longer than that on each page. -/
def slowTextCase : Test Unit := do
  let extra := s!"/Resources << /Font << /F {freeObject 8} 0 R >> >>"
  let p : Paper := { sheets := { content := slowContent 0, extra } :: (List.range 7).map fun i => { content := square (i + 1) }
                     objects := ["<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>"] }
  -- Not `onFile`: that waits for the text, if it is asked for in time.
  match ← live (← p.save "slow-text.pdf") fun o => { o with mode := (.page, .none) } with
  | .error code => fault s!"exit code {code}"
  | .ok d =>
    try
      let waits (s : State) : Bool := s.work.pending.any (·.want == .text s.gen 0)
      let stays : Test Unit := do
        let start ← IO.monoMsNow
        while (← IO.monoMsNow) - start < 350 do d.elapse 5
      d.until' "the text of the first page is asked for" waits
      stays
      if !waits (← d.state) then fault "the text of the first page is not slow enough for this case"
      let (_, before) ← d.worker
      for i in [1:7] do
        d.menu 3 "Next page"
        d.until' s!"page {i + 1} is there" fun s => s.canvas.page == i && s.canvas.sharp
        d.showsPage i
        stays
      let (_, after) ← d.worker
      check s!"{after - before} more workers for 6 pages" (after ≤ before + 1)
    catch e => fault (toString e)
    d.finish

/-- The request for the image of page `p` is under way. -/
def pageWaits (p : Nat) (s : State) : Bool :=
  s.work.pending.any fun q => match q.want with | .page k => k.page == p | _ => false

/-- **A slow page that is asked for in advance costs no worker when the reader turns back**, and is drawn once: the
reader goes to and fro before it, and stays longer than the 250 ms after which a worker may be stopped. -/
def slowAheadCase : Test Unit := do
  let extra := s!"/Resources << /Font << /F {freeObject 5} 0 R >> >>"
  let p : Paper := { sheets := (List.range 5).map fun i => if i == 2 then { content := slowContent i, extra } else { content := square i }
                     objects := ["<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>"] }
  match ← live (← p.save "slow-page.pdf") fun o => { o with mode := (.page, .none) } with
  | .error code => fault s!"exit code {code}"
  | .ok d =>
    try
      let stays : Test Unit := do
        let start ← IO.monoMsNow
        while (← IO.monoMsNow) - start < 350 do d.elapse 5
      d.until' "the first pages are there" fun s => s.canvas.pictured 0 && s.canvas.pictured 1
      let (_, before) ← d.worker
      for i in [:5] do
        d.menu 3 "Next page"
        stays
        if i == 0 && !pageWaits 2 (← d.state) then fault "the third page is not slow enough for this case"
        d.menu 3 "Previous page"
        stays
      let (_, after) ← d.worker
      check s!"{after - before} more workers for a page that nobody has seen" (after == before)
      d.menu 3 "Next page"; d.menu 3 "Next page"
      d.until' "the third page is there" fun s => s.canvas.page == 2 && s.canvas.sharp
      d.showsPage 2
      same "still the same worker" (← d.worker).2 before
    catch e => fault (toString e)
    d.finish

/-- **What is asked for in advance stays asked for while the reader is near and sees everything**: turning back does not
give it up. It is given up for a page in view that is missing. -/
def aheadCase : Test Unit := do
  let answer := plain (facts 30)
  let slow (from' : Nat) : Worker.Protocol.Request → Option Answer := fun
    | .render p z r oc => if from' ≤ p then none else answer (.render p z r oc)
    | r => answer r
  scripted (slow 2) fun d script => do
    d.calm
    let pages (rs : List Worker.Protocol.Request) : List Nat := rs.filterMap fun | .render p .. => some p | _ => none
    let awaited : Test (List Nat) := return pages ((← script.asked.get).map (·.2.1))
    let count : Test Nat := return ((pages (← script.all.get).toList).filter (· == 2)).length
    d.menu 2 "Page Scrolling"; d.menu 3 "Next page"; d.elapse 40
    let before ← count
    same "the page after the one in view is asked for" (← awaited) [2]
    for _ in [:5] do
      d.menu 3 "Previous page"; d.elapse 40
      same "the reader turns back: it is still waited for" (← awaited) [2]
      d.menu 3 "Next page"; d.elapse 40
    same "it is not asked for again" (← count) before
    script.answer.set (slow 3)
    d.elapse 100
    d.menu 3 "Next page"; d.elapse 40
    d.isOn "Next page" 2; d.showsPage 2
    same "its picture was kept" (← count) before
    -- Far away, where the page in view is missing, nobody waits for it.
    same "the next one is asked for" (← awaited) [3]
    d.key .end; d.elapse 40
    check s!"for a page in view it is given up: {← awaited}" (!(← awaited).contains 3 && (← awaited).contains 29)

/-- Late answers, answers for what nobody wants any more, a window that never waits. -/
def asyncCase : Test Unit := do
  let f := facts 40
  scripted (plain f) fun d w => do
    d.calm
    w.answer.set fun | .render .. => none | r => plain f [] r
    d.key .end; d.elapse 50
    let old ← w.asked.get
    check "the last page is asked for" (old.any fun | (_, .render 39 .., _) => true | _ => false)
    d.isOn "the window does not wait for it" 39
    let before ← w.cancelled.get
    d.key .home; d.key .pageDown; d.elapse 50
    check "what is out of view is given up" (before < (← w.cancelled.get))
    -- An answer that comes although its request was given up: nobody takes it.
    let late := old.filterMap fun (n, r, _) => (plain f [] r).map (n, ·)
    d.instead.set fun | .work .collect => some (.work late) | _ => none
    d.elapse (slowMs + 60)
    d.instead.set fun _ => none
    check "a late answer changes nothing" !((← d.state).canvas.pictured 39)
    w.answer.set (plain f); d.calm
    check "the pages in view are there" ((← d.state).canvas.inView.all (← d.state).canvas.pictured)
    -- A page that cannot be drawn says so and is not asked for again.
    w.answer.set fun
      | .render 39 .. => said (.error .pageFailed "it is broken")
      | r => plain f [] r
    d.key .end; d.calm
    d.reads "page 40: cannot render: it is broken"
    -- The texts and links of the pages in view are asked for once.
    d.elapse 500; d.calm
    let n := (← w.all.get).size
    d.elapse 500
    same "no request is repeated" (← w.all.get).size n
  -- With the real worker: the window goes on while a page takes long.
  -- A page of many steps: each fill is the whole page.
  let slow := "0.8 0.9 1 rg\n" ++ String.join (List.replicate 1200 "0 0 612 792 re f\n")
  let p : Paper := { sheets := { content := square 0 } :: { content := slow } :: (List.range 8).map fun i => { content := square (i + 2) } }
  onFile (← p.save "slow.pdf") fun d => do
    d.menu 2 "Page Scrolling"
    d.key .pageDown
    for _ in [:8] do d.menu 3 "Next page"
    d.isOn "over the slow page" (← d.state).canvas.page
    d.key .end; d.calm
    d.showsPage 9

/-- **Answers without the timer, and with it alone** (`Route.late`). An answer is in the window as soon as the worker has it,
many answers come together, and an answer whose ring is lost comes with the slow timer. The other route still works. -/
def ringCase : Test Unit := do
  let f := facts 40
  let page (d : Drive) : Test Bool := return (← d.state).canvas.pictured 39
  let ends (d : Drive) (w : Script) : Test Unit := do
    d.calm
    w.answer.set fun | .render .. => none | r => plain f [] r
    d.key .end
    d.elapse (2 * slowMs + 10)
    check "the last page has no answer yet" !(← page d)
  scripted (plain f) fun d w => do
    ends d w
    let n := (← d.state).work.pending.length
    check s!"several requests wait: {n}" (1 < n)
    w.answer.set (plain f)
    d.settle
    check "the answers are there although no time passed" (← page d)
    d.calm; d.elapse (2 * slowMs)
    let s ← d.state
    check "nothing is awaited, and no timer runs" (s.work.pending.isEmpty && !s.work.ticking && !s.work.watching)
  scripted (plain f) fun d w => do
    w.deaf.set true
    ends d w
    w.answer.set (plain f)
    d.settle
    check "without a ring nobody knows of the answer" !(← page d)
    d.elapse (slowMs + 1)
    check "but the timer finds it" (← page d)
    d.calm
  scripted (plain f) (opts := { route := .timer }) fun d w => do
    ends d w
    w.answer.set (plain f)
    d.elapse (pollMs + 1)
    check "the timer route brings it" (← page d)
    d.calm

/-- **A backend whose ring fails loses no page**, with the real worker. -/
def deafCase : Test Unit := do
  let deaf : Run.Backend := { ring := throw (IO.userError "the bell is broken") }
  onFile (← (squares 12).save "twelve.pdf") (backend := deaf) fun d => do
    d.menu 2 "Page Scrolling"; d.calm
    for p in [0:12] do
      d.showsPage p
      if p < 11 then d.menu 3 "Next page"; d.calm
    d.menu 3 "First page"; d.calm
    d.showsPage 0

/-- A session with a real paper. -/
def paperCase : Test Unit := do
  onFile ((← need "--corpus" (← read).corpus) / "arxiv-1706.03762.pdf") fun d => do
    same "pages" (← d.state).pages.size 15
    check "its outline opens the side bar" (Side.visible (← d.state))
    let ink : Test Nat := do d.count (← d.canvas) fun (r, _, _) => r < 128
    for title in ["Page Scrolling", "Odd Spreads", "Even Spreads", "Vertical Scrolling", "No Spreads"] do
      d.menu 2 title; d.calm
      let n ← ink
      check s!"{title}: the page is drawn: {n}" (2000 < n)
    d.menu 2 "Fit width"; d.calm
    for _ in [:3] do d.key (.character '+') { shift := true }
    d.calm
    check "text at a larger zoom" (2000 < (← ink))
    let before := (← d.state).canvas.page
    -- The third entry that the panel shows: `Model Architecture`.
    let row ← need "a row of the outline" (← d.state).side.outlineSeen[2]?
    let entry ← need "its entry" ((← d.state).side.outline.getD #[])[row]?
    d.press entry.title; d.calm
    let after := (← d.state).canvas.page
    check s!"{entry.title}: from page {before + 1} to {after + 1}" (before != after)
    d.key .left { alt := true }; d.calm
    d.isOn "Back" before
    d.key .end; d.calm
    d.isOn "End" 14
    check "the last page is drawn" (1000 < (← ink))

/-- The cases of this file. -/
def openCases : List Case := (List.range 4).map (fun i =>
  { name := s!"gui.open.bad/adversarial-{i + 1}", needs := .worker, what := "a quarter of SRC/TEST/adversarial"
    run := hostileCase i }) ++ [
  { name := "gui.open.basic", needs := .worker, what := "a file, its pages, its title", run := basicCase },
  { name := "gui.open.odd-name", needs := .worker, what := "names with brackets, quotes and other letters"
    run := oddNameCase },
  { name := "gui.open.bad", needs := .worker, what := "missing, a folder, not a PDF, cut off", run := badCase },
  { name := "gui.open.limit", needs := .worker, what := "a page over a limit, in plain words", run := limitCase },
  { name := "gui.open.settings", needs := .worker, what := "what the document asks for on opening", run := settingsCase },
  { name := "gui.open.transitions", what := "nothing of the old document stays", run := transitionsCase },
  { name := "gui.open.stall", needs := .worker, what := "an open that never ends, 20 s", run := stallCase },
  { name := "gui.work.async", needs := .worker, what := "late answers, given up requests, no waiting", run := asyncCase },
  { name := "gui.work.ring", what := "an answer ends the wait; a lost ring costs a quarter of a second", run := ringCase },
  { name := "gui.work.deaf", needs := .worker, what := "a ring that fails loses no page", run := deafCase },
  { name := "gui.work.none", needs := .worker, what := "no worker, or one that cannot confine itself", run := noWorkerCase },
  { name := "gui.work.restart", needs := .worker, what := "a killed and a hung worker are replaced, 20 s"
    run := restartCase },
  { name := "gui.work.hurry", needs := .worker, what := "a page does not wait for a worker that hangs on less"
    run := hurryCase },
  { name := "gui.work.hurry/text", needs := .worker, what := "a slow text costs one worker, not one for each page after it"
    run := slowTextCase },
  { name := "gui.work.hurry/ahead", needs := .worker, what := "a slow page asked for in advance costs no worker when the reader turns back"
    run := slowAheadCase },
  { name := "gui.work.ahead", what := "and stays asked for, unless a page in view is missing", run := aheadCase },
  { name := "gui.work.starts", needs := .worker, what := "a worker that dies at once is replaced twice, on Windows not", run := startsCase },
  { name := "gui.session.m9", needs := .papers, what := "a paper: layouts, zoom, outline, back", run := paperCase }]

end LeanPdf.Shell.Gui.Test
