import LeanPdf.Shell.Gui.Msg
import LeanPdf.Shell.Worker.ClientApp

/-!
# Carrying out `Fx.work` (tasks 30.9, 30.10b, 30.14)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §7 and §8. The requests of the pure program go to
the confined worker (`Worker.ClientApp`, as in the Tk viewer). Everything here only queues or looks, so
the window never waits. Only row 30.14 edits this file; it adds the second session, for the preview.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf.Shell.Effect

/-- A request that the worker has not answered yet, or whose answer was not collected. -/
structure Open where
  /-- The program's number. -/
  serial : Nat
  /-- The session's number. -/
  id : Nat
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

/-- Queues a request of the program at the worker. -/
def Session.submit (s : Session) (serial : Nat) (req : Worker.Protocol.Request) (prio : Nat) :
    App Unit := do
  let (id, reply) ← s.worker.submit (← App.getRef s.document) req prio
  App.modifyRef s.requests (· ++ [{ serial, id, reply }])

/-- Names the document that later requests are about. -/
def Session.setDocument (s : Session) (doc : Option (Nat × ByteArray)) : App Unit := do
  if let some (serial, _) := doc then App.setRef s.document serial
  s.worker.setDoc (doc.map fun (serial, bytes) => (serial, bytes, true))

/-- **Carries out an effect for the worker.** The preview's session is not built: a request for it is
answered as failed, so that the area that waits for it is not left waiting. -/
def Session.work (s : Session) (f : WorkFx) : App (Option Reply) := do
  match f with
  | .ask serial .document req prio => s.submit serial req prio; return none
  | .ask serial .preview .. =>
    return some (.work [(serial, .response (.error .pageFailed
      (notBuiltText "drawing edited saved marks" "30.14")) 0)])
  | .setDoc .preview _ => return some (.notBuilt "drawing edited saved marks" "30.14")
  | .cancel serial =>
    for r in ← App.getRef s.requests do
      if r.serial == serial then s.worker.cancel r.id
    App.modifyRef s.requests (·.filter (·.serial != serial))
    return none
  | .raise serial prio =>
    for r in ← App.getRef s.requests do
      if r.serial == serial then s.worker.raise r.id prio
    return none
  | .collect => return some (.work (← s.collect fun _ => true))
  | .setDoc .document doc => s.setDocument doc; return none

/-- The task route: a task for `Work.Msg.waiting serial` ends when that request is answered, or when it
is no longer open. -/
def Session.check (s : Session) : Msg → App (Option Msg)
  | .work (.waiting serial) => do
    if !(← App.getRef s.requests).any (·.serial == serial) then return some (.work (.answers []))
    match ← s.collect (· == serial) with
    | [] => return none
    | replies => return some (.work (.answers replies))
  | m => return some m

end LeanPdf.Shell.Gui
