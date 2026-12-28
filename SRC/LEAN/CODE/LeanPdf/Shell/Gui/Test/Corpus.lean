import LeanPdf.Shell.Gui.Main
import LeanPdf.Shell.Run

/-!
# A run through a whole document on a real display (tasks 30.15, 30.14b)

Phase 30, Decision D30. **Test-only, never shipped.** `SRC/TOOLS/gui-corpus.sh` calls it for every file:

    viewer-gtk-test --drive=LOG [--session=TITLE|WORD] FILE.pdf

This is the viewer with its real host, interpreter, monitor and worker (`Ready.show`). Two things are
added around it, and the program between them is unchanged:

* the update function is wrapped (`driven`). When the view is complete it issues one more effect, which says
  what is shown; the answer to it is the next step, e.g. the command `Go > Next page`;
* the interpreter's wait for the display is wrapped (`watch`). It notes the longest time between two waits,
  in which the window stands still, and reads the memory of the worker.

A session (`session`) also searches for `WORD`, selects the hit with a double click, copies it, highlights it, writes
a note about it, undoes both, makes both again, **saves them into `FILE.pdf`**, says yes to the question, and opens the
file again with the chooser. So the script gives a session a copy. **The step `copy` waits for the script**: only a real key gives the program the
right to write the clipboard, so the script presses Ctrl+C, reads the clipboard in another program, and presses
Escape. The step is over when nothing is selected any more.

The effect that carries the words between the two is `Fx.link`, which no document can cause here: the
handler never opens an address (`answered`).

At the end the log is written, one record a line, its fields separated by tabs:

* `opened PAGES MS`: from the start of the program to the first complete view;
* `failed WHY`: it was not opened;
* `page P STATE MS`: page `P` (from 1) is complete, `ok`, `partly` or `error`, so long after the step to it;
* `render P MS`: from the request for the picture of page `P` to its answer in the program;
* `step NAME STATE DETAIL`: a step of a session;
* `turn MS`: the longest time without a wait; `long N`: how many were longer than 5 s;
* `memory VIEWER WORKER`: the peaks (`VmHWM`), KiB; `refused N`: by the monitor; `code N`.
-/

namespace LeanPdf.Shell.Gui.Test.Corpus

open LeanPdf.Shell LeanPdf.Shell.Effect LeanPdf.Shell.App

/-- The mark of the words between program and handler. -/
def mark : String := "drive\t"

/-- The words behind the mark. -/
def unmarked (text : String) : Option String :=
  if text.startsWith mark then some (text.drop mark.length).toString else none

/-- Whether the view is complete: the outline is there, the pages in view are drawn, and those beside them
too, as the driver of the Tk viewer waits; no search runs, and no press waits for the text of a page. -/
def complete (s : State) : Bool :=
  s.files.opening.isNone && s.files.job.isNone && s.side.outline.isSome && !s.pages.isEmpty && s.canvas.sharp && !s.canvas.pacing &&
    s.canvas.arrived.isEmpty && s.overlay.search.isNone && s.overlay.press.isNone && !s.work.pending.any fun p => match p.want with
      | .page _ | .tile .. => true
      | _ => false

/-- What a step of a session is judged by: the text of the find bar about the hit, the selected text, how many
highlights there are, the text of the last note, whether the note editor is closed, whether anything is unsaved. -/
def facts (s : State) : List String :=
  let marks := s.edit.marks.marks.toList
  let one (t : String) : String := t.map fun c => if c.isWhitespace then ' ' else c
  [if s.overlay.hit.isSome then one s.overlay.findNote else "", one s.overlay.selected,
   toString (marks.filter (·.isHighlight)).length, one ((marks.filter (·.isNote)).getLast?.map (·.text) |>.getD ""),
   toString !s.edit.note.isOpen, toString s.edit.marks.dirty]

/-- What the program tells the handler. `none`: nothing yet. -/
def news (s : State) : Option String :=
  let c := s.canvas
  if s.files.question.isSome then some "question"
  else if s.files.chooser.any (!·.reading) then some "chooser"
  else if complete s then
    let state := if c.failed.contains c.page then "error" else if c.unfinished.contains c.page then "partly" else "ok"
    some ("\t".intercalate (["view", toString c.page, state, toString s.pages.size] ++ facts s))
  else if s.files.failed then some s!"failed\t{Chrome.statusText s}"
  else if s.files.opening.isNone && s.files.doc.isSome && s.pages.isEmpty then some "failed\tno pages"
  else if s.files.opening.isNone && s.files.doc.isNone then some "closed"
  else none

/-- A double click near the left edge of a box of page `p`: what the canvas and the dispatcher send for it
(`Update.handle`). -/
def doubleClick (p : Nat) (b : LeanPdf.Core.Raster.Geom.Box) (s : State) : List Msg :=
  let place : Option LeanGtk.Point := do
    let at' ← View.placeOf s.canvas.places p
    let (x0, y0, x1, y1) ← s.canvas.boxOn s.pages p ⟨b.llx, b.lly, b.urx, b.ury⟩
    let px (v : Rat) : LeanGtk.Len := .ofRat (v / s.opts.scale.factor)
    return ⟨px (at'.x - s.canvas.left + min x0 x1 + 6), px (at'.y - s.canvas.top + (y0 + y1) / 2)⟩
  match place with
  | none => []
  | some c =>
    let p (a : LeanGtk.PointerAction) : Pointer := { action := a, position := s.onWindow c, onCanvas := c, clicks := 2 }
    [.canvas (.point c), .chrome (.press (p (.down 1)) none), .chrome (.press (p (.up 1)) none), .canvas .released]

/-- Closes the find bar, as the driver of the Tk viewer: a press would do it and move the pages. Then a double click
on what was the hit. -/
def selectHit (s : State) : List (State → List Msg) :=
  let o := s.overlay
  match o.hit.bind fun (p, k) => (o.hitBox p k).map (p, ·) with
  | some (p, b) => [fun _ => [.overlay (.dismiss .find)], doubleClick p b]
  | none => []

/-- The messages for a step, except `select`: what the menu, a key or a click sends. -/
def messages (s : State) (step : String) : List Msg :=
  match step.splitOn "\t" with
  | ["next"] => [.command .nextPage]
  | ["back"] => [.command .back]
  | ["last"] => [.command .lastPage]
  | ["zoom"] => [.command .zoomIn]
  | ["close"] => [.command .close]
  | ["outline", title] =>
    match (s.side.outline.getD #[]).findIdx? fun e => (e.title.splitOn title).length > 1 with
    | some row => [.side (.outline row)]
    | none => [.chrome (.status s!"no entry {title}")]
  | ["search", word] => [.command .find, .overlay (.find (.edit word))]
  | ["copy"] => []
  | ["highlight"] => [.command .highlight]
  | ["note", text] => [.command .addNote, .edit (.noteText text), .edit (.noteEvent (.enter text)), .edit (.noteEvent (.escape text))]
  | ["undo"] => List.replicate 5 (.command .undo)
  | ["save"] => [.command .save]
  | ["yes"] => [.files (.answered .yes)]
  | ["reopen"] => [.command .openFile]
  | ["take"] => [.files (.chooser (.edit (Viewer.baseName ((s.files.grant.map (·.path)).getD "")))), .files (.chooser .confirm)]
  | _ => [.command .quit]

/-- **The program, driven**: an answer of the handler is the next step, and a view that has become complete is
reported. -/
def driven (p : LeanGtk.Program State Msg Fx Reply) : LeanGtk.Program State Msg Fx Reply :=
  let report (s : State) : List Cmd := (news s).toList.map fun text => .app (.link (.openUri (mark ++ text)))
  { p with update := fun m s =>
      let step := match m with
        | .reply (.link text _) => unmarked text
        | _ => none
      let (t, cmds) := match step with
        | none => p.update m s
        | some step =>
          let acts : List (State → List Msg) := if step == "select" then selectHit s else [(messages · step)]
          acts.foldl (init := (s, [])) fun (r : State × List Cmd) (act : State → List Msg) =>
            (act r.1).foldl (init := r) fun (t, cmds) m => let (u, more) := p.update m t; (u, cmds ++ more)
      -- The end of the step `copy`.
      let released := s.overlay.sel.isSome && t.overlay.sel.isNone
      (t, cmds ++ if step.isSome || released || (news s).isNone then report t else []) }

/-- What the handler remembers. -/
structure Trace where
  /-- The records so far, the last first. -/
  lines : List String := []
  /-- When the last step was given, ns. -/
  since : Nat
  /-- The view that the last step leads to, in a run through all pages. -/
  expected : Nat := 0
  /-- The steps of a session that are left, with their names. -/
  steps : List (String × String) := []
  /-- The step that is being done. -/
  doing : Option String := none
  /-- The page before the last step. -/
  page : Nat := 0
  /-- The requests for pages: number, page, when. -/
  asked : List (Nat × Nat × Nat) := []
  /-- The program was told to end. -/
  over : Bool := false

/-- Milliseconds with one digit. -/
def ms (ns : Nat) : String := s!"{ns / 1000000}.{ns / 100000 % 10}"

/-- The text of the note of a session. -/
def noteText (word : String) : String := s!"Note on {word}"

/-- The steps of a session on `TITLE|WORD`. -/
def session (about : String) : List (String × String) :=
  let (title, word) := match about.splitOn "|" with
    | [title, word] => (title, word)
    | _ => (about, "the")
  [("outline", s!"outline\t{title}"), ("back", "back"), ("search", s!"search\t{word}"), ("select", "select"), ("copy", "copy"),
   ("search-again", s!"search\t{word}"), ("select-again", "select"), ("highlight", "highlight"),
   ("note", s!"note\t{noteText word}"), ("undo", "undo"),
   ("search-more", s!"search\t{word}"), ("select-more", "select"), ("mark", "highlight"), ("note-more", s!"note\t{noteText word}"),
   ("save", "save"), ("reopen", "reopen"), ("last", "last"), ("zoom", "zoom"), ("close", "close")]

/-- Whether a step has done what it should, by the facts after it. -/
def judged (name : String) (fromPage page pages : Nat) : List String → Bool
  | [hit, selected, highlights, note, closed, unsaved] =>
    match name with
    | "outline" => page != fromPage
    | "back" => page == 0
    | "last" => page + 1 == pages
    | "search" | "search-again" | "search-more" => !hit.isEmpty
    | "select" | "select-again" | "select-more" => !selected.isEmpty
    | "copy" => selected.isEmpty
    | "highlight" | "mark" => highlights == "1" && selected.isEmpty && unsaved == "true"
    | "note" | "note-more" => note.startsWith (noteText "") && closed == "true"
    -- The marks are those of the file.
    | "save" | "reopen" => highlights == "1" && note.startsWith (noteText "") && unsaved == "false"
    | "undo" => highlights == "0" && note.isEmpty && unsaved == "false"
    | "zoom" => true
    | _ => false
  | _ => false

/-- What follows from a report: the new trace, and the next step. -/
def next (t : Trace) (isSession : Bool) (now : Nat) (text : String) : Trace × Option String :=
  let give (t : Trace) (step : String) : Trace × Option String := ({ t with since := now, over := step == "quit" }, some step)
  let time := ms (now - t.since)
  if t.over then (t, none)
  else match text.splitOn "\t" with
  -- In the middle of a step.
  | ["question"] => (t, some "yes")
  | ["chooser"] => (t, some "take")
  | "view" :: page :: state :: pages :: facts =>
    let (p, n) := (page.toNat?.getD 0, pages.toNat?.getD 0)
    if isSession then
      -- The script has not copied yet.
      if t.doing == some "copy" && !(facts.getD 1 "").isEmpty then (t, none) else
      let t := match t.doing with
        | none => { t with lines := s!"opened\t{n}\t{time}" :: t.lines }
        | some name =>
          let good := state == "ok" && judged name t.page p n facts
          let detail := match name with
            | "search" | "search-again" | "search-more" => s!", {facts.getD 0 ""}"
            | "select" | "select-again" | "select-more" => s!", \"{facts.getD 1 ""}\""
            | "note" | "note-more" | "save" | "reopen" => s!", \"{facts.getD 3 ""}\""
            | _ => ""
          { t with lines := s!"step\t{name}\t{if good then "ok" else "FAIL"}\tpage {t.page + 1} to {p + 1}, {state}, {time} ms{detail}" :: t.lines }
      match t.steps with
      | (name, step) :: steps => give { t with steps, doing := some name, page := p } step
      | [] => give t "quit"
    else if p != t.expected then (t, none)
    else
      let lines := (if p == 0 then [s!"opened\t{n}\t{time}"] else []) ++ [s!"page\t{p + 1}\t{state}\t{time}"]
      let t := { t with lines := lines.reverse ++ t.lines, expected := p + 1 }
      give t (if p + 1 < n then "next" else "quit")
  | ["closed"] =>
    let line := s!"step\t{t.doing.getD "?"}\t{if t.doing == some "close" then "ok" else "FAIL"}\tthe window is empty, {time} ms"
    give { t with lines := line :: t.lines } "quit"
  | _ => give { t with lines := s!"{text}" :: t.lines } "quit"

/-- The handlers of the viewer with the steps. -/
def answered (s : Session) (trace : IO.Ref Trace) (isSession : Bool) : Host.Handlers Msg Fx Reply :=
  let got (r : List (Nat × Answer)) : App Unit := do
    let now ← App.monoNanosNow
    App.modifyRef trace fun t =>
      let (done, asked) := t.asked.partition fun (serial, _, _) => r.any (·.1 == serial)
      { t with asked, lines := done.map (fun (_, p, start) => s!"render\t{p + 1}\t{ms (now - start)}") ++ t.lines }
  { s.handlers with
    effect := fun
      | .link (.openUri text) => do
        let now ← App.monoNanosNow
        let (t, step) := next (← App.getRef trace) isSession now ((unmarked text).getD text)
        App.setRef trace t
        return step.map fun step => .link (mark ++ step) (.ok ())
      | e => do
        match e with
        | .work (.ask serial _ (.render p ..) _) =>
          let now ← App.monoNanosNow
          App.modifyRef trace fun t => { t with asked := (serial, p, now) :: t.asked }
        | .work (.cancel serial) =>
          App.modifyRef trace fun t => { t with asked := t.asked.filter (·.1 != serial) }
        | _ => pure ()
        let reply ← s.effect e
        if let some r := reply then got r.answers
        return reply
    arrived := do
      let late ← s.arrived
      if let some (_, some r) := late then got r.answers
      return late }

/-- What the wrapped interpreter has seen. -/
structure Watch where
  /-- When the last wait ended, ns; 0: none yet. -/
  woke : Nat := 0
  /-- The longest time between two waits. -/
  longest : Nat := 0
  /-- How many were longer than 5 s. -/
  long : Nat := 0
  /-- When the worker's memory was read last. -/
  looked : Nat := 0
  /-- The peak of a worker, KiB. -/
  worker : Nat := 0

/-- The peak of a process, KiB (`VmHWM`); 0 if it is gone. -/
def peak (process : String) : IO Nat := do
  try
    let text ← IO.FS.readFile s!"/proc/{process}/status"
    let line := (text.splitOn "\n").find? (·.startsWith "VmHWM:")
    return (line.bind fun l => (l.splitOn " ").findSome? (·.toNat?)).getD 0
  catch _ => return 0

/-- The interpreter `base`, watched. -/
def watch (base : Run.Backend) (seen : IO.Ref Watch) (ctx : IO.Ref (Option Run.Ctx)) : Run.Backend :=
  { base with displayWait := fun d w ns => do
      let now ← IO.monoNanosNow
      let s ← seen.get
      if s.woke != 0 then
        let turn := now - s.woke
        seen.modify fun s => { s with longest := max s.longest turn, long := s.long + if 5000000000 < turn then 1 else 0 }
      if s.looked + 200000000 < now then
        if let some c ← ctx.get then
          if let some w := (← c.workers.get).back? then
            let kib ← peak (toString w.child.pid)
            seen.modify fun s => { s with looked := now, worker := max s.worker kib }
      let r ← base.displayWait d w ns
      let woke ← IO.monoNanosNow
      seen.modify ({ · with woke })
      return r }

/-- The last lines of a log. The memory is in KiB, the time in ns. -/
def ending (longest long viewer worker refused : Nat) (code : UInt32) : List String :=
  [s!"turn\t{ms longest}", s!"long\t{long}", s!"memory\t{viewer}\t{worker}", s!"refused\t{refused}", s!"code\t{code}"]

/-- **Runs the viewer on `file` on the display** of `base` and writes the log. (`GuiTests/WindowTimes.lean` does the same in the
windows of macOS and Windows, and must not import the X11 display.) -/
def run (base : Run.Backend) (fonts : LeanGtk.LayoutFonts .default) (file : String) (log : System.FilePath) (title : Option String) :
    IO UInt32 := do
  let seen ← IO.mkRef {}
  let self ← IO.mkRef none
  let ctx ← Run.Ctx.new (watch base seen self) { args := [file], toolkit := .leanGtk }
  self.set (some ctx)
  let trace ← IO.mkRef { since := ← IO.monoNanosNow, steps := (title.map session).getD [] }
  let code ← ctx.run do
    match ← start [file] {} with
    | .error code => return code
    | .ok r =>
      r.show fonts (answered r.session trace title.isSome) (driven (program { r.opts with fonts := some fonts } r.first))
  let s ← seen.get
  let refused := (← ctx.state.get).live.mon.refusals
  let lines := (← trace.get).lines.reverse ++ ending s.longest s.long (← peak "self") s.worker refused code
  IO.FS.writeFile log ("\n".intercalate lines ++ "\n")
  return code

end LeanPdf.Shell.Gui.Test.Corpus
