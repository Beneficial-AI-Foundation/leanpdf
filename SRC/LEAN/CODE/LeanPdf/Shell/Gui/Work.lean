import LeanPdf.Shell.Gui.Model

/-!
# Requests to the worker (tasks 30.10b, 30.14)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §7 and §8; the hooks of `Gui/Model.lean`. Pure.
Only row 30.14 edits this file, and with it `Work/State.lean` and `Exec/Work.lean`.

It numbers the requests, brings the answers by the route of `Options.route`, and gives each answer to the
area that wants it (`Msg.answer`). An answer whose number is not open is dropped.
-/

namespace LeanPdf.Shell.Gui.Work

/-- The command that brings the answer of request `serial`. -/
def await (s : State) (serial : Nat) : List Cmd :=
  match s.opts.route with
  | .task => [.task ⟨fun _ => .work (.waiting serial)⟩]
  | .timer | .late => []

/-- Starts the timer if answers are awaited and none runs; for `Route.late` also asks to be told when one is there. -/
def watch (s : State) (r : Step Part) : Step Part :=
  if s.opts.route == .task || r.part.pending.isEmpty then r
  else
    let late := s.opts.route == .late
    { r with
      part := { r.part with ticking := true, watching := late }
      cmds := r.cmds ++ (if late && !r.part.watching then [.app (.work .watch)] else []) ++
        (if r.part.ticking then [] else [.after ((if late then slowMs else pollMs) * 1000000) (.work .tick)]) }

/-- What the images are drawn from. -/
def source (s : State) (w : Want) : Source :=
  if w.drawn && s.edit.preview.isSome then .preview else .document

/-- Queues a request, or makes one more urgent that is under way. -/
def ask (s : State) (want : Want) (prio : Nat) : Step Part :=
  let w := s.work
  match w.pending.find? (·.want == want) with
  | some p =>
    if p.prio ≤ prio then .same w
    else { part := { w with pending := w.pending.map fun q =>
                      if q.serial == p.serial then { q with prio } else q }
           cmds := [.app (.work (.raise p.serial prio))] }
  | none =>
    let serial := w.next
    watch s {
      part := { w with next := serial + 1, pending := w.pending ++ [{ serial, want, prio }] }
      cmds := .app (.work (.ask serial (source s want) (want.request s.side.layers) prio)) :: await s serial }

/-- Drops the requests for which `gone` holds. -/
def dropAll (w : Part) (gone : Want → Bool) : Step Part :=
  { part := { w with pending := w.pending.filter (!gone ·.want) }
    cmds := (w.pending.filter (gone ·.want)).map fun p => .app (.work (.cancel p.serial)) }

/-- Gives the answers to their areas, oldest first; then says that all are given out. -/
def deliver (s : State) (replies : List (Nat × Answer)) : Step Part :=
  let w := s.work
  let known := replies.filterMap fun (serial, a) =>
    (w.pending.find? (·.serial == serial)).map fun p => Gui.Msg.answer p.want a
  watch s {
    part := { w with pending := w.pending.filter fun p => !replies.any (·.1 == p.serial) }
    send := if known.isEmpty then [] else known ++ [.notice .delivered] }

/-- What the user reads when a worker was replaced. -/
def stoppedText (why : String) : String := s!"the previous document worker stopped: {why}"

/-- A message of the area. -/
def update (m : Msg) (s : State) : Step Part :=
  let w := s.work
  match m with
  | .ask want prio => ask s want prio
  | .drop want => dropAll w (· == want)
  | .document source doc => { part := w, cmds := [.app (.work (.setDoc source doc))] }
  | .tick => { part := { w with ticking := false }, cmds := [.app (.work .collect)] }
  | .news why replies =>
    let r := deliver { s with work := { w with watching := false } } replies
    match why with
    | some why => { r with send := .chrome (.status (stoppedText why)) :: r.send }
    | none => r
  | .waiting _ => .same w
  | .answers replies => deliver s replies
  | .stopped why => watch s (.say w (stoppedText why))

/-- News: a request of another generation is not wanted any more. -/
def notice (n : Notice) (s : State) : Step Part :=
  if n.voids then dropAll s.work fun w => w.gen.any (· != s.gen) else .same s.work

/-- What the area listens to. -/
def subscriptions (_ : State) : List (LeanGtk.Sub Gui.Msg) := []

end LeanPdf.Shell.Gui.Work
