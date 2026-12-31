import LeanPdf.Shell.Gui.Msg
import LeanPdf.Shell.Gui.Exec.Files
import LeanPdf.Shell.Worker.ClientApp

/-!
# Carrying out `Fx.work` (tasks 30.9, 30.10b, 30.14)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §7 and §8. The requests of the pure program go to
the confined worker (`Worker.ClientApp`, as in the Tk viewer). Everything here only queues or looks, so
the window never waits, but for the outline of the first document, at most 10 ms (`Session.withOutline`). Only rows 30.12 and 30.14 edit this file.

**The preview** (`Source.preview`: the document with the edits of marks that are in the file) has a session of its
own, as in the Tk viewer, so that text and links go on coming from the document without its being parsed
again. It is started with the first preview; its worker process only with the first request.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf.Shell.Effect

/-- A request that the worker has not answered yet, or whose answer was not collected. -/
structure Open where
  /-- The program's number. -/
  serial : Nat
  /-- The session's number. -/
  id : Nat
  /-- The session. -/
  source : Source := .document
  /-- The answer. -/
  reply : Task Answer

/-- What the effects need. -/
structure Session where
  /-- The worker session. -/
  worker : Worker.ClientApp.Session
  /-- The open requests. -/
  requests : IO.Ref (List Open)
  /-- The number of the document that requests are about. -/
  document : IO.Ref Nat
  /-- The session of the preview, once there was one, and the number of the preview. -/
  preview : IO.Ref (Option (Worker.ClientApp.Session × Nat))
  /-- The effect `WorkFx.watch` that waits for its answer. There is one at a time (`Work.Part.watching`). -/
  watch : IO.Ref (Option LeanGtk.EffectId)
  /-- What is under way with files and links (`Exec/Files.lean`). -/
  desk : Exec.Desk

/-- Takes the finished requests for which `want` holds. Never waits. -/
def Session.collect (s : Session) (want : Nat → Bool) : App (List (Nat × Answer)) := do
  let mut done : List (Nat × Answer) := []
  let mut rest : List Open := []
  for r in ← App.getRef s.requests do
    if want r.serial && (← App.hasFinished r.reply) then
      done := (r.serial, ← App.wait r.reply) :: done
    else rest := r :: rest
  unless done.isEmpty do App.setRef s.requests rest.reverse
  return done.reverse

/-- The session of a source, and the number of its document. -/
def Session.of (s : Session) : Source → App (Option (Worker.ClientApp.Session × Nat))
  | .document => return some (s.worker, ← App.getRef s.document)
  | .preview => App.getRef s.preview

/-- Queues a request of the program at the worker. Without a preview a request for it has no worker: it is
cancelled at once, so that the area that waits for it is not left waiting. -/
def Session.submit (s : Session) (serial : Nat) (req : Worker.Protocol.Request) (prio : Nat)
    (source : Source := .document) : App (Option Reply) := do
  match ← s.of source with
  | none => return some (.work [(serial, .cancelled)])
  | some (worker, doc) =>
    let (id, reply) ← worker.submit doc req prio
    App.modifyRef s.requests (· ++ [{ serial, id, source, reply }])
    return none

/-- How long the window waits for the outline of the first document, ms. The worker takes 1 to 6 ms for those of the corpus. -/
def outlineMs : Nat := 10

/-- **The outline of the first document comes with its facts**: when `done` has these, the outline is asked for and, if it is
there within `outlineMs`, put in front of them. So the program draws the document once, with its side bar. A longer one comes
later, like any answer. Only the first document is waited for, and the window shows nothing yet that could be used. -/
def Session.withOutline (s : Session) (done : List (Nat × Answer)) : App (List (Nat × Answer)) := do
  let opened := done.any fun (serial, a) =>
    serial == factsSerial && (a.get fun | .docFacts d => some d | _ => none) matches .ok _
  unless opened do return done
  if (← s.submit outlineSerial .outline 0).isSome then return done
  for _ in [0:outlineMs] do
    App.sleep 1
    let early ← s.collect (· == outlineSerial)
    unless early.isEmpty do return early ++ done
  return done

/-- Names the document that later requests are about. -/
def Session.setDocument (s : Session) (doc : Option (Nat × ByteArray)) : App Unit := do
  if let some (serial, _) := doc then App.setRef s.document serial
  s.worker.setDoc (doc.map fun (serial, bytes) => (serial, bytes, true))

/-- Names the preview that later requests are about, or drops it. -/
def Session.setPreview (s : Session) (doc : Option (Nat × ByteArray)) : App Unit := do
  match ← App.getRef s.preview, doc with
  | none, none => return
  | some (worker, serial), none =>
    worker.setDoc none
    App.setRef s.preview (some (worker, serial))
  | old, some (serial, bytes) =>
    let worker ← match old with
      | some (worker, _) => pure worker
      | none => Worker.ClientApp.Session.start s.worker.cfg
    App.setRef s.preview (some (worker, serial))
    worker.setDoc (some (serial, bytes, true))

/-- Does something with the session of an open request. -/
def Session.withOpen (s : Session) (serial : Nat) (f : Worker.ClientApp.Session → Nat → App Unit) : App Unit := do
  for r in ← App.getRef s.requests do
    if r.serial == serial then
      if let some (worker, _) ← s.of r.source then f worker r.id

/-- Why a worker stopped that was replaced since the last call, as in the Tk viewer (`Viewer.showStatus`). -/
def Session.lastStop (s : Session) : App (Option String) := do
  if let some why ← s.worker.takeLastStop then return some why
  match ← App.getRef s.preview with
  | some (worker, _) => worker.takeLastStop
  | none => return none

/-- The answer to `WorkFx.watch`; `none`: there is nothing yet. Waits only in `Session.withOutline`. -/
def Session.news (s : Session) : App (Option Reply) := do
  let why ← s.lastStop
  let replies ← s.withOutline (← s.collect fun _ => true)
  if why.isNone && replies.isEmpty then return none
  return some (.news (why.map Shell.App.Save.oneLine) replies)

/-- **Carries out an effect for the worker.** -/
def Session.work (s : Session) (f : WorkFx) : App (Option Reply) := do
  match f with
  | .ask serial source req prio => s.submit serial req prio source
  | .cancel serial =>
    s.withOpen serial (·.cancel ·)
    App.modifyRef s.requests (·.filter (·.serial != serial))
    return none
  | .raise serial prio => s.withOpen serial (·.raise · prio); return none
  | .collect =>
    if let some why ← s.lastStop then return some (.stopped (Shell.App.Save.oneLine why))
    return some (.work (← s.withOutline (← s.collect fun _ => true)))
  | .watch => s.news
  | .setDoc .document doc => s.setDocument doc; return none
  | .setDoc .preview doc => s.setPreview doc; return none

/-- Notes that `WorkFx.watch` waits for its answer under this number. The question whether one is there came before, and an
answer in between rings after it: that ends the next wait of the window, and `Session.arrived` is asked. -/
def Session.park (s : Session) (id : LeanGtk.EffectId) : App Unit := App.setRef s.watch (some id)

/-- The late answer to `WorkFx.watch`, once. Waits only in `Session.withOutline`. -/
def Session.arrived (s : Session) : App (Option (LeanGtk.EffectId × Option Reply)) := do
  let some id ← App.getRef s.watch | return none
  let some news ← s.news | return none
  App.setRef s.watch none
  return some (id, some news)

/-- Stops the workers. -/
def Session.shutdown (s : Session) : App Unit := do
  if let some (worker, _) ← App.getRef s.preview then worker.shutdown
  s.worker.shutdown

/-- The task route: a task for `Work.Msg.waiting serial` ends when that request is answered, or when it
is no longer open. -/
def Session.check (s : Session) : Msg → App (Option Msg)
  | .work (.waiting serial) => do
    -- The request for the first outline is sent when the facts are there.
    let first := if serial == outlineSerial then factsSerial else serial
    if !(← App.getRef s.requests).any (fun r => r.serial == serial || r.serial == first) then return some (.work (.answers []))
    match ← s.withOutline (← s.collect (· == serial)) with
    | [] => return none
    | replies => return some (.work (.answers replies))
  | m => return some m

end LeanPdf.Shell.Gui
