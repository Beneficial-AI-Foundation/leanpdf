import LeanPdf.Shell.Worker.Client
import LeanPdf.Shell.App.Ops

/-!
# Document worker client as an `App` program (task 17.4b)

Plan.md §6 Phase 12 ("Restricted, stoppable document worker") and §6 "Phase 17 — Capability
theorems". The Tk viewer's client of the `worker` executable, ported from the `IO` client
`LeanPdf.Shell.Worker.Client` (which stays for the macOS FFI, `worker-probe` and the worker
tests) to the effect layer: the process is started by `Op.workerSpawn` (the interpreter fixes
the executable, an empty environment, `/` as working directory, piped stdin/stdout), frames
go out through `Op.workerSend` and come back through `Op.workerRecv`, the process is stopped
by `Op.workerKill` (which reaps it), and the dispatcher, its reading tasks, the clock and the
reply promises are `Op.fork`, `Op.poll`, `Op.await`, `Op.monoNanos`, `Op.sleep`,
`Op.newPromise` and `Op.resolve`. Behaviour, queueing, deadlines, cancellation and preemption
are exactly those of `Worker.Session` (see its section doc); the pure types (`ClientError`,
`Reply`, `Queued`, `SessionState`, `bestIndex`) are shared with it.

**A stopped worker** (task 18.9, issue #48; `Client.stopped`): when the worker's output ends or
a write to it fails, the client waits (at most `Stop.exitWaitMs`) for the exit, reads the
tail of its stderr (`Op.workerStderr`, only once it is reaped) and reports `Stop.describe`:
the kernel-reported exit status mapped to text first, then the last stderr line as untrusted
detail. The same text goes to the terminal (`Op.writeStderr`) and, through the request's
`failed (.exited …)`, to the status line and the page (quoted `Op.tcl` data words only).

Task 16.11 (issue #38): `Session.submitRegion` queues a window of a page (a tile of
`App.View.tilesFor`) as a `renderRegion` request with a render's priority, cancellation and
deadline; the viewer reserves it in its work pool as `regionOp w h` (`workBytes w h`, never
refused: `region_fits_pool`) before submitting, as it does for a page.

Task 29.10: the time of a request runs from before it is written (`Client.watch`), and writing happens
in the task that reads the answer, so a worker that stops reading ends at the deadline like one that
does not answer. A save's `saveBuild` is never interrupted for another request (`Queued.keeps`).
A new worker answers `info` before it is sent a document; one that is killed before that is replaced
(`startReady`, task 29.12c).
-/

namespace LeanPdf.Shell.Worker.ClientApp

open LeanPdf LeanPdf.Shell.Effect
open LeanPdf.Shell.Worker (ClientError Reply Queued SessionState bestIndex Abort presizeMax)

/-- A running worker: the interpreter's handle and the limits that set the frame caps. -/
structure Client where
  /-- The worker process (`Op.workerSpawn`). -/
  w : WorkerId
  /-- Frame caps (the worker uses `Limits.default`). -/
  limits : Limits

/-- Passes of a waiting loop of this file before it ends: 2⁶², as `Gui.Host.turns`; at a million passes a
second that is over 100,000 years. With a bound the loop is a finite program, so theorems can speak about
it: nothing can be proved about a `repeat` in `App` (task 30.19). -/
def loopTurns : Nat := 4611686018427387904

/-- **Start a worker** with the startup configuration `start` (its `limits` replaced by
`limits`; `stallMs`: the worker's test stall, `LEANPDF_WORKER_TEST_STALL_MS` of the test
hooks; `stallOn`: the requests it applies to, `Protocol.stallNames`, task 29.7a; empty: the
renders). -/
def spawn (limits : Limits) (start : Protocol.StartConfig) (stallMs : Nat)
    (stallOn : List String := []) : App Client := do
  let w ← App.perform (.workerSpawn { start with limits, stallMs, stallOn }.toArgs)
  return { w, limits }

/-- Whether the worker has exited (its status; reaps it). -/
def Client.exited? (c : Client) : App (Option UInt32) := App.perform (.workerPoll c.w)

/-- Kill the worker (unless it has exited) and reap it. -/
def Client.kill (c : Client) : App (Option UInt32) := App.perform (.workerKill c.w)

/-- The tail of the worker's stderr once it has been reaped (`Op.workerStderr`; empty
before). -/
def Client.stderrTail (c : Client) : App ByteArray := App.perform (.workerStderr c.w)

/-- **Why the worker stopped** (`Worker.Client.stopped` on the effect layer): for `exited d`,
wait at most `Stop.exitWaitMs` for the exit (then kill), and give `exited` with
`Stop.describe` (the mapped exit status, then the last stderr line as untrusted detail),
printing the same text on the terminal; every other error as it is. -/
def Client.stopped (c : Client) : ClientError → App ClientError
  | .exited d => do
    let deadline := (← App.monoMsNow) + Stop.exitWaitMs
    let mut st0 ← c.exited?
    for _ in [0:loopTurns] do
      if st0.isSome || (← App.monoMsNow) ≥ deadline then break
      App.sleep 1
      st0 ← c.exited?
    let st ← if st0.isSome then pure st0 else c.kill
    let tail ← if st.isSome then c.stderrTail else pure ByteArray.empty
    let text := Stop.describe st tail d
    App.tryCatch (App.eprintln s!"LeanPDF viewer: the document worker stopped: {text}") fun _ => pure ()
    return .exited text
  | e => return e

/-- Read exactly `n` bytes of the worker's output (fewer only at its end); `presize`: one
buffer allocated at once. -/
def Client.recv (c : Client) (n : Nat) (presize : Bool) : App ByteArray :=
  App.perform (.workerRecv c.w n presize)

/-- `Worker.readFrameSized` over `Op.workerRecv`: payloads up to `presizeMax` read into one
buffer, longer ones grown with the data. -/
def Client.readFrame (c : Client) (cap : Nat) : App Incoming := do
  let hdr ← c.recv 4 false
  if hdr.size == 0 then return .eof
  match Protocol.readHeader hdr 0 with
  | none => return .truncated hdr.size
  | some len =>
    if cap < len then return .tooLong len
    let body ← c.recv len (len ≤ presizeMax)
    if body.size < len then return .truncated (4 + body.size)
    return .frame body

/-- Read one response frame. -/
def Client.readResponse (c : Client) : App (Except ClientError Protocol.Response) := do
  match ← c.readFrame (Protocol.responseCap c.limits) with
  | .eof => return .error (.exited "end of output")
  | .truncated n => return .error (.exited s!"end of output inside a frame ({n} bytes)")
  | .tooLong len => return .error (.tooLong len)
  | .frame payload =>
    match Protocol.decodeBody Protocol.response payload with
    | .ok r => return .ok r
    | .error e => return .error (.badFrame e)

/-- Send raw bytes. -/
def Client.sendRaw (c : Client) (bytes : ByteArray) : App (Except ClientError Unit) :=
  App.tryCatch (do App.perform (.workerSend c.w bytes); return .ok ())
    fun e => return .error (.exited (toString e))

/-- Sends the framed request `f` and reads the answer. It blocks on both pipes, so the callers run it
in a task (`Client.watch`). -/
def Client.ask (c : Client) (f : ByteArray) : App (Except ClientError Protocol.Response) := do
  match ← c.sendRaw f with
  | .error e => return .error e
  | .ok () => c.readResponse

/-- **Waits for the task `ask` of a request**: at most `ms` milliseconds, and only as long as `giveUp`
gives no reason to stop; then the worker is killed, which ends the task. The time runs from before the
request is written (task 29.10), so a worker that stops reading is stopped at the deadline too, not
only one that does not answer. -/
def Client.watch (c : Client) (ask : Task (Except IO.Error (Except ClientError Protocol.Response)))
    (ms : Nat) (giveUp : App (Option ClientError) := pure none) :
    App (Except ClientError Protocol.Response) := do
  let deadline := (← App.monoMsNow) + ms
  let mut stop : Option ClientError := none
  for _ in [0:loopTurns] do
    if ← App.hasFinished ask then break
    if (← App.monoMsNow) ≥ deadline then
      stop := some .timeout
      break
    stop ← giveUp
    if stop.isSome then break
    App.sleep 1
  if let some e := stop then
    discard c.kill
    discard <| App.wait ask
    return .error e
  match ← App.wait ask with
  | .ok r => return r
  | .error e => return .error (.exited (toString e))

/-- Send a request and read its response within `ms` milliseconds (else, or when `giveUp` says so, the
worker is killed). -/
def Client.request (c : Client) (req : Protocol.Request) (ms : Nat)
    (giveUp : App (Option ClientError) := pure none) :
    App (Except ClientError Protocol.Response) := do
  match Protocol.frameRequest c.limits req with
  | none => return .error .notEncodable
  | some f => c.watch (← App.asTask (c.ask f) (dedicated := true)) ms giveUp

/-- How many workers `startReady` starts at most when each is killed before its first answer. -/
def maxStarts : Nat := 3

/-- Whether the worker, which gave `e` for a request, was ended by a signal (`Stop`: a status above 128;
Windows has none). Waits at most `Stop.exitWaitMs` for its status. -/
def Client.killedBySignal (c : Client) : ClientError → App Bool
  | .exited _ => do
    let deadline := (← App.monoMsNow) + Stop.exitWaitMs
    let mut st ← c.exited?
    for _ in [0:loopTurns] do
      if st.isSome || (← App.monoMsNow) ≥ deadline then break
      App.sleep 1
      st ← c.exited?
    return !System.Platform.isWindows && st.any (128 < ·)
  | _ => return false

/-- **A worker that has answered** (task 29.12c): starts one and asks it for `info`, before it is sent
any document. A worker that is killed by a signal before that answer is replaced, `again` times at
most. On macOS this happens: Tcl restarts its notifier thread in the forked child (`AtForkChild` in
`tclMacOSXNotify.c`), and the system kills a child that uses CoreFoundation before it has called
`exec`. Nothing else is tried again: not a worker that refuses to run (it could not confine itself:
an exit status), one that does not answer in `ms` milliseconds, or one stopped for `giveUp`; and what
kills a worker later, with a document, is not hidden. The last worker, and why it gave no answer. -/
def startReady (limits : Limits) (start : Protocol.StartConfig) (stallMs : Nat) (stallOn : List String)
    (ms : Nat) (giveUp : App (Option ClientError) := pure none) :
    (again : Nat := maxStarts - 1) → App (Client × Option ClientError)
  | 0 => do
    let c ← spawn limits start stallMs stallOn
    match ← c.request .info ms giveUp with
    | .ok _ => return (c, none)
    | .error e => return (c, some e)
  | again + 1 => do
    let c ← spawn limits start stallMs stallOn
    match ← c.request .info ms giveUp with
    | .ok _ => return (c, none)
    | .error e =>
      if (← giveUp).isNone && (← c.killedBySignal e) then
        discard c.kill
        startReady limits start stallMs stallOn ms giveUp again
      else return (c, some e)

/-- **The strict check of a save in a fresh worker** (task 29.7b; `Worker.strictCheckFresh` on the
effect layer): the marks read back, or a sentence for the user (`Worker.checkReply`); the file may be
written only on `.ok`. `stallMs`, `stallOn`: the test stall, as in `spawn`. -/
def strictCheckFresh (limits : Limits) (start : Protocol.StartConfig) (bytes : ByteArray)
    (store : Protocol.StoreFacts) (plan : Protocol.PlanFacts) (timeoutMs : Nat := 20000)
    (stallMs : Nat := 0) (stallOn : List String := []) :
    App (Except String (List App.Marks.Mark)) := do
  let req := Protocol.Request.strictCheck bytes store plan
  App.tryCatch (do
      let (c, dead) ← startReady limits { start with noSubst := true } stallMs stallOn timeoutMs
      let r ← match ← (match dead with
          | some e => pure (Except.error e)
          | none => c.request req timeoutMs) with
        | .ok r => pure (Except.ok r)
        | .error e => Except.error <$> c.stopped e
      discard c.kill
      return Worker.checkReply limits req r)
    fun e => return .error s!"cannot start the document worker: {e}"

/-- How a session runs its workers (`Worker.SessionConfig` without the executable, which the
interpreter fixes). -/
structure Config where
  /-- Frame caps, and the limits the worker parses and renders with (`--limits=`). -/
  limits : Limits := {}
  /-- The worker's font search (its `limits` field is ignored). -/
  start : Protocol.StartConfig := {}
  /-- A request (or the open of a spawned worker) not answered within this many ms kills the
  worker. -/
  deadlineMs : Nat := 20000
  /-- A request in flight is killed for a cancellation or a more urgent request only after it
  ran this many ms. -/
  preemptMs : Nat := 250
  /-- A `prio` 0 request preempts a `prio` 0 request in flight only when submitted this many ms
  after it. -/
  newerMs : Nat := 100

/-- A worker session (`Worker.Session` on the effect layer). -/
structure Session where
  /-- Configuration. -/
  cfg : Config
  /-- Shared state. -/
  state : IO.Ref SessionState
  /-- The running worker and its document id (dispatcher only). -/
  client : IO.Ref (Option (Client × Nat))
  /-- The test stall (ms) of the workers spawned next (test hooks only; 0 otherwise). -/
  stall : IO.Ref Nat
  /-- The requests that stall applies to (test hooks only; empty: the renders). -/
  stallOn : IO.Ref (List String)
  /-- The dispatcher task. -/
  task : IO.Ref (Option (Task (Except IO.Error Unit)))

/-- Takes the next request off the queue (`Worker.Session.next`). -/
def Session.next (s : Session) (w : IO.Promise Unit) :
    App (Option (Queued × (Nat × ByteArray × Bool))) := do
  let (dropped, pick) ← App.modifyGetRef s.state fun st =>
    let cur := st.doc.map (·.1)
    let (dead, live) := st.queue.partition fun q =>
      st.closed || st.cancelled.contains q.id || cur != some q.doc
    match (bestIndex live).bind (fun i => (live[i]?).map (i, ·)), st.doc with
    | some (i, q), some d =>
      ((dead, some (q, d)), { st with queue := live.eraseIdxIfInBounds i, cancelled := [] })
    | _, _ => ((dead, none), { st with queue := live, cancelled := [], wake := some w })
  for q in dropped do App.resolve q.promise .cancelled
  return pick

/-- Whether the request `q`, in flight for `elapsed` ms, must be stopped
(`Worker.Session.abortCheck`). -/
def Session.abortCheck (s : Session) (q : Queued) (elapsed : Nat) : App (Option Abort) := do
  let st ← App.getRef s.state
  let cur := st.doc.map (·.1)
  if st.closed || cur != some q.doc then return some .stop
  if elapsed < s.cfg.preemptMs then return none
  if st.cancelled.contains q.id then return some .cancel
  if q.keeps then return none
  let urgent (o : Queued) : Bool :=
    !st.cancelled.contains o.id && cur == some o.doc &&
      (o.prio < q.prio || (o.prio == 0 && q.prio == 0 && o.submitted ≥ q.submitted + s.cfg.newerMs))
  if st.queue.any urgent then return some .preempt
  return none

/-- Whether document `doc` is no longer the session's: another one is open, none is, or the session
closed. -/
def Session.gone (s : Session) (doc : Nat) : App Bool := do
  let st ← App.getRef s.state
  return st.closed || st.doc.map (·.1) != some doc

/-- Why `Session.openIn` gave up for another document. Nobody sees it: `Session.serve` answers
`cancelled`. -/
def superseded : ClientError := .exited "another document was opened"

/-- Drops the running worker (killed and reaped). -/
def Session.dropClient (s : Session) : App Unit := do
  if let some (c, _) ← App.getRef s.client then discard c.kill
  App.setRef s.client none

/-- `Client.request` for the `openDoc` of document `d` in the fresh worker `c`, given up at once when
the session closes or its document changes (task 29.9, from 13.14b): the worker is killed and the
error is `superseded`. So a document that takes long to open does not hold up the next one. -/
def Session.openIn (s : Session) (c : Client) (d : Nat × ByteArray × Bool) :
    App (Except ClientError Protocol.Response) :=
  c.request (.openDoc d.2.1 d.2.2) s.cfg.deadlineMs
    (return if ← s.gone d.1 then some superseded else none)

/-- The worker for document `d` (`Worker.Session.ensureClient`; the wait for the open ends when the
document changes, `Session.openIn`). -/
def Session.ensureClient (s : Session) (d : Nat × ByteArray × Bool) :
    App (Except ClientError Client) := do
  if let some (c, id) ← App.getRef s.client then
    if id == d.1 then
      if (← c.exited?).isNone then return .ok c
      -- Task 21.5c: the worker died between requests (killed while idle, or it crashed); say
      -- why (`Client.stopped`: the mapped exit status, the terminal line) before replacing it.
      match ← c.stopped (.exited "it had stopped before the next request") with
      | .exited text => App.modifyRef s.state fun st => { st with lastStop := some text }
      | _ => pure ()
    s.dropClient
  let stall ← App.getRef s.stall
  let stallOn ← App.getRef s.stallOn
  let r ← App.tryCatch (do
      let r ← startReady s.cfg.limits s.cfg.start stall stallOn s.cfg.deadlineMs
        (return if ← s.gone d.1 then some superseded else none)
      pure (Except.ok r))
    fun e => pure (Except.error s!"cannot start the document worker: {e}")
  match r with
  | .error m => return .error (.exited m)
  | .ok (c, dead) =>
    App.modifyRef s.state fun st => { st with spawns := st.spawns + 1 }
    match ← (match dead with
        | some e => pure (Except.error e)
        | none => s.openIn c d) with
    | .ok (.docInfo ..) =>
      App.setRef s.client (some (c, d.1))
      return .ok c
    | .ok (.error _ msg) =>
      discard c.kill
      return .error (.exited (Worker.openRefused msg))
    | .ok _ =>
      discard c.kill
      return .error (.exited "the document worker answered the open with another message")
    | .error e =>
      -- A worker stopped for another document has nothing to report.
      let e ← if ← s.gone d.1 then pure e else c.stopped e
      discard c.kill
      if let .timeout := e then
        App.modifyRef s.state fun st => { st with timeouts := st.timeouts + 1 }
      return .error e

/-- Why the previous worker stopped, if the session replaced a dead one since the last call
(`SessionState.lastStop`, task 21.5c); clears it. -/
def Session.takeLastStop (s : Session) : App (Option String) :=
  App.modifyGetRef s.state fun st => (st.lastStop, { st with lastStop := none })

/-- Answers `q` for document `d` (`Worker.Session.serve`). -/
def Session.serve (s : Session) (q : Queued) (d : Nat × ByteArray × Bool) : App Unit := do
  match ← s.ensureClient d with
  | .error e =>
    -- Task 29.9: an open given up for another document answers nothing, as `Session.next`.
    App.resolve q.promise (if ← s.gone q.doc then .cancelled else .failed e)
  | .ok c =>
    match Protocol.frameRequest c.limits q.req with
    | none => App.resolve q.promise (.failed .notEncodable)
    | some f =>
      let t0 ← App.monoNanosNow
      let task ← App.asTask (c.ask f) (dedicated := true)
      let start ← App.monoMsNow
      let mut abort : Option Abort := none
      let mut timedOut := false
      for _ in [0:loopTurns] do
        if ← App.hasFinished task then break
        let el := (← App.monoMsNow) - start
        if el ≥ s.cfg.deadlineMs then
          timedOut := true
          break
        if let some a ← s.abortCheck q el then
          abort := some a
          break
        App.sleep 1
      if timedOut || abort.isSome then
        s.dropClient
        discard <| App.wait task
        if timedOut then
          App.modifyRef s.state fun st => { st with timeouts := st.timeouts + 1 }
          App.resolve q.promise (.failed .timeout)
        else
          App.modifyRef s.state fun st => { st with kills := st.kills + 1 }
          match abort with
          | some .preempt =>
            App.modifyRef s.state fun st =>
              { st with queue := st.queue.push { q with prio := max 1 q.prio } }
          | _ => App.resolve q.promise .cancelled
      else
        let ns := (← App.monoNanosNow) - t0
        match ← App.wait task with
        | .ok (.ok r) => App.resolve q.promise (.response r ns)
        | .ok (.error e) =>
          let e ← c.stopped e
          s.dropClient
          App.resolve q.promise (.failed e)
        | .error e =>
          s.dropClient
          App.resolve q.promise (.failed (.exited (toString e)))

/-- The dispatcher loop (a dedicated task per session, started by `Session.start`). -/
def Session.run (s : Session) : App Unit := do
  for _ in [0:loopTurns] do
    let w ← App.newPromise
    match ← s.next w with
    | some (q, d) =>
      App.tryCatch (s.serve q d) fun e => do
        s.dropClient
        App.resolve q.promise (.failed (.exited s!"client error: {e}"))
    | none =>
      let st ← App.getRef s.state
      if let some (_, id) ← App.getRef s.client then
        if st.closed || st.doc.map (·.1) != some id then s.dropClient
      if st.closed then break
      discard <| App.wait w.result?

/-- **Starts a session** (no worker yet: the first request spawns it). -/
def Session.start (cfg : Config) : App Session := do
  let s : Session := { cfg, state := ← App.mkRef {}, client := ← App.mkRef none,
                       stall := ← App.mkRef 0, stallOn := ← App.mkRef [], task := ← App.mkRef none }
  let t ← App.asTask s.run (dedicated := true)
  App.setRef s.task (some t)
  return s

/-- Wakes the dispatcher if it is idle. -/
def Session.wakeUp (w : Option (IO.Promise Unit)) : App Unit := do
  if let some p := w then App.resolve p ()

/-- **Queues** `req` for document `doc` with priority `prio` (`Worker.Session.submit`). -/
def Session.submit (s : Session) (doc : Nat) (req : Protocol.Request) (prio : Nat) :
    App (Nat × Task Reply) := do
  let p ← App.newPromise
  let now ← App.monoMsNow
  let (id, closed, wake) ← App.modifyGetRef s.state fun st =>
    let q : Queued := { id := st.nextId, doc, req, prio, submitted := now, promise := p }
    if st.closed then ((st.nextId, true, none), { st with nextId := st.nextId + 1 })
    else ((st.nextId, false, st.wake),
      { st with queue := st.queue.push q, nextId := st.nextId + 1, wake := none })
  if closed then App.resolve p .cancelled
  Session.wakeUp wake
  return (id, p.resultD .cancelled)

/-! ### Region requests (task 16.11, issue #38) -/

/-- **The pool operation of a region** of `w × h` pixels: a page image of that size, so the
viewer's work pool reserves `App.Budget.workBytes w h` (its reply frame and decoded pixels)
before the request is submitted, as for a whole page. -/
def regionOp (w h : Nat) : App.Budget.Op := .page w h

/-- **A region is never refused by the work pool**: a window the client sends
(`Protocol.Request.region?`, at most `Protocol.maxRegionPixels` = 2²⁰ pixels, 8 MiB of work)
fits the images' room of an empty pool, so it is reserved or waits for a release. -/
theorem region_fits_pool (w h : Nat) (hp : w * h ≤ Protocol.maxRegionPixels) :
    App.Budget.workBytes w h ≤ App.Budget.ceilings.poolBytes - App.Budget.ceilings.textReserve :=
  App.Budget.page_fits_pool w h (Nat.le_trans hp (by decide))

/-- **Queues a region request** (`Worker.Session.submitRegion` on the effect layer): the window
`(x, y, w, h)` of page `page` (page-image pixels, `App.View.tilesFor`'s tiles) at `zoom`,
`rot`, `oc`, for document `doc` with priority `prio` — queued, prioritised, cancelled
(`Session.cancel`), raised (`Session.raise`) and killed at the deadline exactly as a render.
`none` without queueing when the window is empty or above `Protocol.maxRegionPixels`. Reserve
`regionOp w h` in the work pool first, as for a page. -/
def Session.submitRegion (s : Session) (doc page : Nat) (zoom : Rat) (rot : Nat)
    (oc : Option Core.Doc.OptionalContent.State) (x y w h prio : Nat) :
    App (Option (Nat × Task Reply)) :=
  match Protocol.Request.region? page zoom rot oc x y w h with
  | none => pure none
  | some req => some <$> s.submit doc req prio

/-- **Cancels** request `id` (`Worker.Session.cancel`). -/
def Session.cancel (s : Session) (id : Nat) : App Unit :=
  App.modifyRef s.state fun st =>
    if st.cancelled.contains id then st else { st with cancelled := id :: st.cancelled }

/-- **Raises** queued request `id` to priority `prio` (`Worker.Session.raise`). -/
def Session.raise (s : Session) (id prio : Nat) : App Unit := do
  let now ← App.monoMsNow
  App.modifyRef s.state fun st =>
    { st with queue := st.queue.map fun q =>
        if q.id == id && prio < q.prio then { q with prio, submitted := now } else q }

/-- **Sets the open document** (`Worker.Session.setDoc`). -/
def Session.setDoc (s : Session) (doc : Option (Nat × ByteArray × Bool)) : App Unit := do
  let wake ← App.modifyGetRef s.state fun st => (st.wake, { st with doc, wake := none })
  Session.wakeUp wake

/-- Sets the test stall of the workers spawned from now on (test hooks). -/
def Session.setStall (s : Session) (ms : Nat) : App Unit := App.setRef s.stall ms

/-- Sets the requests the test stall applies to, for the workers spawned from now on (test hooks;
`Protocol.stallNames`; empty: the renders). -/
def Session.setStallOn (s : Session) (names : List String) : App Unit := App.setRef s.stallOn names

/-- **Closes** the session (`Worker.Session.shutdown`): every request dropped, the worker
killed, the dispatcher waited for at most `waitMs`. -/
def Session.shutdown (s : Session) (waitMs : Nat := 2000) : App Unit := do
  let wake ← App.modifyGetRef s.state fun st => (st.wake, { st with closed := true, wake := none })
  Session.wakeUp wake
  if let some t ← App.getRef s.task then
    let deadline := (← App.monoMsNow) + waitMs
    for _ in [0:loopTurns] do
      if (← App.hasFinished t) || (← App.monoMsNow) ≥ deadline then break
      App.sleep 2

end LeanPdf.Shell.Worker.ClientApp
