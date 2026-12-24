import LeanPdf.Shell.Worker.Wire
import LeanPdf.Shell.App.Budget
import LeanPdf.Shell.Worker.Stop

/-!
# Document worker client (task 12.2a)

Plan.md §6 Phase 12, "Restricted, stoppable document worker". Unverified shell code (`IO`):
start the `worker` executable (`LeanPdf.Shell.Worker.Main`), exchange frames with it
(`LeanPdf.Shell.Worker.Protocol`), and stop it.

* **Spawn** (`spawn`): `IO.Process.spawn` with piped stdin/stdout/stderr (stderr read only
  once the worker is reaped, task 18.9: `Client.stderrTail?`, `Client.stopped`), an
  **empty environment** (`inheritEnv := false`) and `/` as working directory, so the worker
  sees neither the user's environment (12.2b adds the sandbox) nor a meaningful relative path.
* **Request** (`request`): frame the request (`Protocol.frameRequest`: valid and within
  `Protocol.requestCap`, else `notEncodable` without sending), write it and read one
  response frame (cap `Protocol.responseCap`: a longer header is refused before its payload
  is read), both on a dedicated task. With a timeout, the caller polls the task every millisecond;
  when the deadline passes the worker is **killed** (which closes its stdout, so the reading
  task ends) and `timeout` is returned. A killed or crashed worker gives `exited`; the client
  must spawn a new one.
* **Kill** (`kill`): `IO.Process.Child.kill` (SIGKILL on Linux and macOS, measured exit 137;
  `TerminateProcess` on Windows, exit 1; task 20.5) and reap. Waiting on the reading task after a kill keeps the
  rule that no dedicated task outlives the call (the Lean runtime joins them at exit).

Since task 17.4b (Plan.md §6 "Phase 17 — Capability theorems") the Tk viewer uses the same
client as an `App` program (`LeanPdf.Shell.Worker.ClientApp`, over `Op.worker*`); this `IO`
form stays for the macOS FFI (`Ffi.V2`), `worker-probe` and the worker tests, none of which is
a scanned executable. Its pure types (`ClientError`, `Reply`, `Queued`, `SessionState`,
`bestIndex`) are shared.
-/

namespace LeanPdf.Shell.Worker

open LeanPdf

/-- The stdio configuration of a worker process. Stderr is piped (task 18.9) and read only
after the worker has been reaped (`Client.stderrTail?`). -/
abbrev workerStdio : IO.Process.StdioConfig :=
  { stdin := .piped, stdout := .piped, stderr := .piped }

/-- A running worker. -/
structure Client where
  /-- The process. -/
  child : IO.Process.Child workerStdio
  /-- The limits that set the frame caps (the worker uses `Limits.default`). -/
  limits : Limits
  /-- The exit status once the process has been reaped (a reaped child must not be waited on
  or signalled again: `waitpid` fails with `ECHILD`, and its process id may be reused). -/
  status : IO.Ref (Option UInt32)
  /-- The tail of its stderr once read (`Client.stderrTail?`, task 18.9). -/
  stderrTail : IO.Ref (Option ByteArray)

/-- Why a request got no response. -/
inductive ClientError where
  /-- The request is not encodable (a number out of range) or above `requestCap`. -/
  | notEncodable
  /-- No response within the timeout: the worker was killed. -/
  | timeout
  /-- The worker is gone (its stdout ended, or writing to it failed). -/
  | exited (detail : String)
  /-- The response frame is above `responseCap` (its payload was not read). -/
  | tooLong (len : Nat)
  /-- The response frame does not decode. -/
  | badFrame (e : Protocol.DecodeError)
  deriving Repr

/-- What went wrong with a request, in words (task 19.7: no constructor names). -/
def ClientError.text : ClientError → String
  | .notEncodable => "the request does not fit the protocol"
  | .timeout => "no answer in time"
  | .exited d => s!"the document worker stopped: {d}"
  | .tooLong n => s!"the document worker's answer of {n} bytes is above the cap"
  | .badFrame _ => "the document worker's answer does not decode"

instance : ToString ClientError := ⟨ClientError.text⟩

/-- **Start a worker** from the executable `exe` (an absolute path), always with an empty
environment (the worker refuses anything else, task 12.2b). Its configuration goes on the
command line (task 12.2d, `Protocol.StartConfig.toArgs`): `limits` and the font search of
`start` (its own `limits` field is replaced by `limits`). `env` carries test settings only:
`LEANPDF_WORKER_TEST_STALL_MS=N` becomes the worker's `--test-stall-ms=N` flag and
`LEANPDF_WORKER_TEST_STALL_ON=NAMES` (task 29.7a) its `--test-stall-on=NAMES` flag
(`LeanPdf.Shell.Worker.TestHooks`); other entries are ignored. -/
def spawn (exe : System.FilePath) (limits : Limits := {})
    (env : Array (String × Option String) := #[]) (start : Protocol.StartConfig := {}) :
    IO Client := do
  let stall := (env.findSome? fun (k, v) =>
    if k == "LEANPDF_WORKER_TEST_STALL_MS" then v.bind String.toNat? else none).getD 0
  let on := (env.findSome? fun (k, v) =>
    if k == "LEANPDF_WORKER_TEST_STALL_ON" then v else none).map (·.splitOn ",")
  let args := { start with limits, stallMs := stall, stallOn := on.getD start.stallOn }.toArgs
  let child ← IO.Process.spawn
    { toStdioConfig := workerStdio, cmd := exe.toString, args, cwd := some "/", env := #[],
      inheritEnv := false }
  return { child, limits, status := ← IO.mkRef none, stderrTail := ← IO.mkRef none }

/-- **Whether the worker has exited** (its status, if so; reaps it). Never throws. -/
def Client.exited? (c : Client) : IO (Option UInt32) := do
  if let some s ← c.status.get then return some s
  match ← (try c.child.tryWait catch _ => pure none) with
  | some s => c.status.set (some s); return some s
  | none => return none

/-- **Kill** the worker (`SIGKILL`; `TerminateProcess` on Windows) and reap it, unless it has
already exited (then it is only reaped, so a reused process id is never signalled). Returns the exit
status (`none` if it could not be reaped). Never throws. -/
def Client.kill (c : Client) : IO (Option UInt32) := do
  if let some s ← c.exited? then return some s
  try c.child.kill catch _ => pure ()
  match ← (try some <$> c.child.wait catch _ => pure none) with
  | some s => c.status.set (some s); return some s
  | none => return none

/-- **Wait for the worker to exit** for at most `timeoutMs` milliseconds, then kill it.
Returns the exit status. -/
def Client.waitExit (c : Client) (timeoutMs : Nat := 5000) : IO (Option UInt32) := do
  let deadline := (← IO.monoMsNow) + timeoutMs
  repeat
    if let some s ← c.exited? then return some s
    if (← IO.monoMsNow) ≥ deadline then break
    IO.sleep 1
  c.kill

/-- Reads `s` to its end, keeping only the last `keep` bytes (task 18.9; `Run.readTail`). -/
def readTail (s : IO.FS.Stream) (keep : Nat) : IO ByteArray := do
  let mut tail := ByteArray.empty
  repeat
    let chunk ← s.read 4096
    if chunk.isEmpty then break
    tail := tail ++ chunk
    if tail.size > keep then tail := tail.extract (tail.size - keep) tail.size
  return tail

/-- **The tail of a reaped worker's stderr** (task 18.9; the interpreter's `Op.workerStderr`):
its last `Stop.tailBytes` bytes, read once and kept; empty while the worker has not been
reaped, so this never waits on a live worker (after its exit the pipe's write end is closed
and the read ends). Never throws. -/
def Client.stderrTail? (c : Client) : IO ByteArray := do
  if let some t ← c.stderrTail.get then return t
  if (← c.status.get).isNone then return ByteArray.empty
  let t ← try readTail (IO.FS.Stream.ofHandle c.child.stderr) Stop.tailBytes
    catch _ => pure ByteArray.empty
  c.stderrTail.set (some t)
  return t

/-- **Why the worker stopped** (task 18.9, issue #48): for `exited d` (its output ended or a
write to it failed), wait at most `Stop.exitWaitMs` for the process to exit (then kill it),
and give `exited` with `Stop.describe`: the mapped exit status first, then the last line of
its stderr as untrusted detail; the text is also passed to `report` (the terminal). Every
other error is returned as it is. -/
def Client.stopped (c : Client) (report : String → IO Unit) : ClientError → IO ClientError
  | .exited d => do
    let deadline := (← IO.monoMsNow) + Stop.exitWaitMs
    let mut st0 ← c.exited?
    while st0.isNone && (← IO.monoMsNow) < deadline do
      IO.sleep 1
      st0 ← c.exited?
    let st ← if st0.isSome then pure st0 else c.kill
    let tail ← if st.isSome then c.stderrTail? else pure ByteArray.empty
    let text := Stop.describe st tail d
    try report text catch _ => pure ()
    return .exited text
  | e => return e

/-- The default `report` of a stopped worker: one line on stderr. -/
def reportStop (text : String) : IO Unit :=
  IO.eprintln s!"LeanPDF: the document worker stopped: {text}"

/-- Read exactly `n` bytes from `s`, in chunks of at most 1 MiB; fewer only at end of input.
The buffer grows with the data actually received (no up-front allocation of `n` bytes). (Was
`Worker.Stream`, deleted in task 17.4b: the viewer's client is `Worker.ClientApp` now; this
`IO` client serves the macOS FFI, `worker-probe` and the worker tests.) -/
def readExact (s : IO.FS.Stream) (n : Nat) : IO ByteArray := do
  let mut buf := ByteArray.emptyWithCapacity (min n (1 <<< 20))
  while buf.size < n do
    let chunk ← s.read (min (n - buf.size) (1 <<< 20)).toUSize
    if chunk.isEmpty then break
    buf := buf ++ chunk
  return buf

/-- The largest response payload read into a buffer allocated at once (task 12.3b): an honest
page image at the viewer's pixel cap (`Budget.Ceilings.pagePixels`, 4 bytes per pixel) plus
1 MiB. A longer frame (up to the cap) grows with the data actually received (`readExact`), so
a worker announcing a long frame without sending it never makes the viewer allocate more. -/
def presizeMax : Nat := 4 * App.Budget.ceilings.pagePixels + (1 <<< 20)

/-- Read exactly `n` bytes from `s` into one buffer of capacity `n` (in chunks of at most
1 MiB; fewer only at end of input). Growing a buffer by appending (`readExact`) briefly holds
the old and the doubled one, up to three times the frame; this holds it once. -/
def readExactSized (s : IO.FS.Stream) (n : Nat) : IO ByteArray := do
  let mut buf := ByteArray.emptyWithCapacity n
  while buf.size < n do
    let chunk ← s.read (min (n - buf.size) (1 <<< 20)).toUSize
    if chunk.isEmpty then break
    buf := buf ++ chunk
  return buf

/-- `readFrame` with payloads up to `presizeMax` read by `readExactSized` (task 12.3b). -/
def readFrameSized (s : IO.FS.Stream) (cap : Nat) : IO Incoming := do
  let hdr ← readExact s 4
  if hdr.size == 0 then return .eof
  match Protocol.readHeader hdr 0 with
  | none => return .truncated hdr.size
  | some len =>
    if cap < len then return .tooLong len
    let body ← if len ≤ presizeMax then readExactSized s len else readExact s len
    if body.size < len then return .truncated (4 + body.size)
    return .frame body

/-- Read one response frame. -/
def Client.readResponse (c : Client) : IO (Except ClientError Protocol.Response) := do
  let s := IO.FS.Stream.ofHandle c.child.stdout
  match ← readFrameSized s (Protocol.responseCap c.limits) with
  | .eof => return .error (.exited "end of output")
  | .truncated n => return .error (.exited s!"end of output inside a frame ({n} bytes)")
  | .tooLong len => return .error (.tooLong len)
  | .frame payload =>
    match Protocol.decodeBody Protocol.response payload with
    | .ok r => return .ok r
    | .error e => return .error (.badFrame e)

/-- Send raw bytes (tests: malformed and oversized frames). -/
def Client.sendRaw (c : Client) (bytes : ByteArray) : IO (Except ClientError Unit) := do
  try
    c.child.stdin.write bytes
    c.child.stdin.flush
    return .ok ()
  catch e => return .error (.exited (toString e))

/-- Sends the frame `f`, then reads one response (blocks for both). -/
def Client.exchange (c : Client) (f : ByteArray) : IO (Except ClientError Protocol.Response) := do
  match ← c.sendRaw f with
  | .error e => return .error e
  | .ok () => c.readResponse

/-- **Runs `act` for at most `ms` milliseconds**, on a task of its own, so that the deadline also
covers the writing of a large request to a worker that does not read it (task 29.12a). The worker is
killed, which ends `act`, when the time is up (`timeout`) or when `stop` gives a reason. -/
def Client.within (c : Client) (ms : Nat) (act : IO (Except ClientError Protocol.Response))
    (stop : IO (Option ClientError) := pure none) : IO (Except ClientError Protocol.Response) := do
  let deadline := (← IO.monoMsNow) + ms
  let task ← IO.asTask act .dedicated
  let mut why : Option ClientError := none
  repeat
    if ← IO.hasFinished task then break
    why ← if (← IO.monoMsNow) ≥ deadline then pure (some .timeout) else stop
    if why.isSome then break
    IO.sleep 1
  if let some e := why then
    discard c.kill
    discard <| IO.wait task
    return .error e
  match ← IO.wait task with
  | .ok r => return r
  | .error e => return .error (.exited (toString e))

/-- Wait for a response, killing the worker after `timeoutMs` milliseconds (`none`: wait). -/
def Client.awaitResponse (c : Client) (timeoutMs : Option Nat) :
    IO (Except ClientError Protocol.Response) :=
  match timeoutMs with
  | none => c.readResponse
  | some ms => c.within ms c.readResponse

/-- **Send a request and read its response**, with an optional timeout in milliseconds, counted from
before the request is written, after which the worker is killed. -/
def Client.request (c : Client) (req : Protocol.Request) (timeoutMs : Option Nat := none) :
    IO (Except ClientError Protocol.Response) := do
  match Protocol.frameRequest c.limits req with
  | none => return .error .notEncodable
  | some f =>
    match timeoutMs with
    | none => c.exchange f
    | some ms => c.within ms (c.exchange f)

/-- Ask the worker to quit and reap it (killing it if it does not answer within
`timeoutMs`). -/
def Client.close (c : Client) (timeoutMs : Nat := 5000) : IO Unit := do
  match ← c.request .quit (some timeoutMs) with
  | .ok _ => discard (c.waitExit timeoutMs)
  | .error _ => discard c.kill

/-! ## The strict check of a save, in a fresh worker (task 29.7b)

A save through the worker has three steps (`Serve.saveThrough_eq`: together they are
`App.Save.build`). The document's session answers `saveBuild` with an update and a plan; the client
appends the update to the original bytes; `strictCheckFresh` has a new worker, which never saw the
original document, make every check of the result. Only then may the client write it. -/

/-- What the answer to the `strictCheck` request `req` means for the user: the marks read back, or
why the file must not be written. A failed check's message is passed on **unchanged**
(`checkReply_error`). -/
def checkReply (l : Limits) (req : Protocol.Request) :
    Except ClientError Protocol.Response → Except String (List App.Marks.Mark)
  | .ok (.checked ms) => .ok ms
  | .ok (.error _ m) => .error m
  | .ok _ => .error "the document worker answered the check of the saved file with another message"
  | .error .notEncodable => .error (req.refusalText l)
  | .error .timeout => .error "checking the saved file took too long"
  | .error e => .error e.text

/-- The message of a failed check reaches the user as the worker wrote it. -/
theorem checkReply_error (l : Limits) (req : Protocol.Request) (k : Protocol.ErrorKind)
    (m : String) : checkReply l req (.ok (.error k m)) = .error m := rfl

/-- **A file passes only when a worker said so**: marks come from a `checked` answer and from
nothing else (no timeout, crash, unreadable or unexpected answer). -/
theorem checkReply_ok {l : Limits} {req : Protocol.Request}
    {r : Except ClientError Protocol.Response} {ms : List App.Marks.Mark}
    (h : checkReply l req r = .ok ms) : r = .ok (.checked ms) := by
  unfold checkReply at h
  split at h <;> cases h
  rfl

/-- **A strict check from either viewer always fits its request**: an output within the viewers' work
pool (both refuse a save whose expected output, `App.Save.outputEstimate`, is larger, before building
it) leaves 832 MiB for the marks and the plan under the default limits. -/
theorem pool_strictCheck_fits (b : ByteArray) (s : Protocol.StoreFacts) (p : Protocol.PlanFacts)
    (hs : Protocol.storeFacts.valid s = true) (hp : Protocol.planFacts.valid p = true)
    (hb : b.size ≤ App.Budget.ceilings.poolBytes)
    (hm : (Protocol.storeFacts.enc s).size + (Protocol.planFacts.enc p).size ≤ 832 * 1048576) :
    Protocol.frameRequest Limits.default (.strictCheck b s p) =
      some (Protocol.encodeFrame Protocol.request (.strictCheck b s p)) := by
  have h1 : App.Budget.ceilings.poolBytes = 201326592 := rfl
  have h2 : Protocol.requestCap Limits.default = 1073741888 := by decide
  exact Protocol.strictCheck_fits _ b s p hs hp (by omega)

/-- **The strict check in a fresh worker** (task 29.7b): starts a worker (without substitute fonts:
nothing is drawn), sends it the output `bytes` of a save with the store and the plan, and stops it
after its answer or after `timeoutMs`. The marks read back, or a sentence for the user; the file may
be written only on `.ok`. Never throws. -/
def strictCheckFresh (exe : System.FilePath) (limits : Limits) (bytes : ByteArray)
    (store : Protocol.StoreFacts) (plan : Protocol.PlanFacts)
    (start : Protocol.StartConfig := {}) (timeoutMs : Nat := 20000)
    (env : Array (String × Option String) := #[]) (report : String → IO Unit := reportStop) :
    IO (Except String (List App.Marks.Mark)) := do
  let req := Protocol.Request.strictCheck bytes store plan
  try
    let c ← spawn exe limits env { start with noSubst := true }
    let r ← match ← c.request req (some timeoutMs) with
      | .ok r => pure (Except.ok r)
      | .error e => Except.error <$> c.stopped report e
    discard c.kill
    return checkReply limits req r
  catch e => return .error s!"cannot start the document worker: {e}"

/-! ## Sessions: one worker per open document, requests queued (task 12.2c)

A `Session` serves the GUI's requests for the open document through one worker process at a
time. The GUI thread only queues requests (`submit`), cancels them (`cancel`) and changes the
document (`setDoc`); every request is answered by a promise, so the GUI polls tasks as it did
for the render threads of task 8.8 and never waits on the worker's pipes. A **dispatcher**
(one dedicated task per session, `run`) owns the `Client`:

* **Queue.** It answers one request at a time, the lowest `prio` first (the viewer: 0 the
  current page or spread and the outline, 1 other pages in view and the prefetch, 2
  thumbnails), oldest first among equals. Requests cancelled by the GUI or made for another
  document are dropped unanswered (`Reply.cancelled`) when they come up.
* **One process per document.** The worker is spawned for the document of the request
  (`setDoc` id), with the document's bytes in an `openDoc` request; a worker of another
  document is killed first. After a kill or a crash the next request spawns a fresh one and
  sends the bytes again.
* **Deadline.** A request (or the `openDoc` of a spawn) not answered within
  `SessionConfig.deadlineMs` kills the worker and gets `failed .timeout`.
* **Cancellation and preemption by kill.** The renderer is pure and cannot be interrupted, but
  the worker can be killed: a request in flight whose document changed (or the session closed)
  is killed at once; after `preemptMs`, one the GUI cancelled is killed (`cancelled`), and so is
  one that blocks a more urgent request — a lower `prio`, or a newer `prio` 0 one submitted at
  least `newerMs` later (the user moved on) — which then goes back into the queue with `prio`
  at least 1 (answered later, from scratch). A `saveBuild` or a `preview` is not killed for a more
  urgent request (`preemptible`): the user would otherwise put a save off by scrolling, again and
  again, and its deadline would start anew each time.
* **Idle.** With nothing queued it waits on a promise that `submit`, `setDoc` and `shutdown`
  resolve; a worker whose document is no longer open is killed then.

The state shared by both threads is one `IO.Ref` changed only by atomic `modifyGet`/`modify`.
-/

/-- What a request submitted to a `Session` gets back. -/
inductive Reply where
  /-- The worker's response and the time from sending the request to reading it (ns). -/
  | response (r : Protocol.Response) (ns : Nat)
  /-- No response: `timeout` (the worker was killed after the deadline), the worker exited,
  sent a bad frame or could not open the document. -/
  | failed (e : ClientError)
  /-- Cancelled or superseded before it was answered (the GUI shows nothing for it). -/
  | cancelled

instance : Nonempty Reply := ⟨.cancelled⟩

/-- What the text of a refused open begins with (`openRefused`). -/
def openRefusedPrefix : String := "the document worker could not open the document: "

/-- The text of a `ClientError.exited` for a document the worker refused to open with the message
`msg`. -/
def openRefused (msg : String) : String := openRefusedPrefix ++ msg

/-- **Why the document did not open** (task 29.7a): the worker's own sentence
(`Api.Error.openMessage`, what the shells show when their parse fails) when that is why a request
got no answer; `none` for every other reply. For the shells that open through the worker (rows
29.9, 29.12). -/
def Reply.openRefusal? : Reply → Option String
  | .failed (.exited t) => (t.dropPrefix? openRefusedPrefix).map (·.toString)
  | _ => none

#guard (Reply.failed (.exited (openRefused "This file is damaged."))).openRefusal? ==
  some "This file is damaged."
#guard (Reply.failed (.exited "killed")).openRefusal?.isNone && Reply.cancelled.openRefusal?.isNone

/-- A request waiting in a session's queue (or being answered). -/
structure Queued where
  /-- Session-wide request number (`Session.cancel`). -/
  id : Nat
  /-- The document it is for (`Session.setDoc` id). -/
  doc : Nat
  /-- The request. -/
  req : Protocol.Request
  /-- Priority, 0 most urgent. -/
  prio : Nat
  /-- When it was submitted (`IO.monoMsNow`). -/
  submitted : Nat
  /-- Resolved with the reply. -/
  promise : IO.Promise Reply

/-- **A request that is not interrupted for a more urgent one** (task 29.10): the `saveBuild` of a
save. Pages asked for while a save runs would otherwise stop it and start it again, as often as the
user scrolls. The deadline still ends it. This is the rule of the Tk viewer's session
(`ClientApp.Session.abortCheck`), where a page's text may interrupt a stalled `preview`; the `IO`
session here keeps a `preview` too (`preemptible`). -/
def Queued.keeps (q : Queued) : Bool := q.req matches .saveBuild ..

/-- The state a session's GUI side and dispatcher share. -/
structure SessionState where
  /-- The open document: id, bytes and whether the repair path is allowed (`none`: none). -/
  doc : Option (Nat × ByteArray × Bool) := none
  /-- Requests not answered yet, besides the one in flight. -/
  queue : Array Queued := #[]
  /-- Ids the GUI cancelled (cleared when the dispatcher takes the next request). -/
  cancelled : List Nat := []
  /-- The next request id. -/
  nextId : Nat := 0
  /-- Resolved to wake the idle dispatcher. -/
  wake : Option (IO.Promise Unit) := none
  /-- `shutdown` was called. -/
  closed : Bool := false
  /-- Workers spawned so far. -/
  spawns : Nat := 0
  /-- Requests that hit the deadline. -/
  timeouts : Nat := 0
  /-- Requests stopped by a kill (cancelled or preempted). -/
  kills : Nat := 0
  /-- Why the previous worker stopped, when the session found it already dead before a request
  and replaced it (task 21.5c: a worker killed while idle used to be replaced silently); taken
  once by the GUI (`ClientApp.Session.takeLastStop`). -/
  lastStop : Option String := none

/-- How a session runs its workers. -/
structure SessionConfig where
  /-- The worker executable (absolute path). -/
  exe : System.FilePath
  /-- Frame caps, and the limits the worker parses and renders with (`--limits=`). -/
  limits : Limits := {}
  /-- The worker's font search (task 12.2d; its `limits` field is ignored). -/
  start : Protocol.StartConfig := {}
  /-- A request (or the open of a spawned worker) not answered within this many ms kills the
  worker. -/
  deadlineMs : Nat := 20000
  /-- A request in flight is killed for a cancellation or a more urgent request only after it
  ran this many ms (a respawn costs about as much as a short render). -/
  preemptMs : Nat := 250
  /-- A `prio` 0 request preempts a `prio` 0 request in flight only when submitted this many ms
  after it (pages of one spread are submitted together). -/
  newerMs : Nat := 100
  /-- Where the text of a stopped worker goes (task 18.9; `Client.stopped`): stderr by
  default. -/
  report : String → IO Unit := reportStop

/-- A worker session (see the section doc). -/
structure Session where
  /-- Configuration. -/
  cfg : SessionConfig
  /-- Shared state. -/
  state : IO.Ref SessionState
  /-- The running worker and its document id (dispatcher only). -/
  client : IO.Ref (Option (Client × Nat))
  /-- Environment of the workers spawned next (test hooks only; empty otherwise). -/
  env : IO.Ref (Array (String × Option String))
  /-- The dispatcher task. -/
  task : IO.Ref (Option (Task (Except IO.Error Unit)))

/-- Index of the request to answer next: lowest `prio`, then lowest id. -/
def bestIndex (qs : Array Queued) : Option Nat := Id.run do
  let mut best : Option (Nat × Nat × Nat) := none
  let mut i := 0
  for q in qs do
    match best with
    | some (p, d, _) => if q.prio < p || (q.prio == p && q.id < d) then best := some (q.prio, q.id, i)
    | none => best := some (q.prio, q.id, i)
    i := i + 1
  return best.map (·.2.2)

/-- Takes the next request off the queue (and the document), dropping cancelled ones and those
for another document; with none left, records `w` as the wake-up promise. -/
def Session.next (s : Session) (w : IO.Promise Unit) :
    IO (Option (Queued × (Nat × ByteArray × Bool))) := do
  let (dropped, pick) ← s.state.modifyGet fun st =>
    let cur := st.doc.map (·.1)
    let (dead, live) := st.queue.partition fun q =>
      st.closed || st.cancelled.contains q.id || cur != some q.doc
    match (bestIndex live).bind (fun i => (live[i]?).map (i, ·)), st.doc with
    | some (i, q), some d =>
      ((dead, some (q, d)), { st with queue := live.eraseIdxIfInBounds i, cancelled := [] })
    | _, _ => ((dead, none), { st with queue := live, cancelled := [], wake := some w })
  for q in dropped do q.promise.resolve .cancelled
  return pick

/-- Why a request in flight is stopped. -/
inductive Abort where
  /-- Its document is no longer open, or the session closed. -/
  | stop
  /-- The GUI cancelled it. -/
  | cancel
  /-- A more urgent request waits. -/
  | preempt

/-- Whether a request in flight may be killed for a more urgent one: not a save's build or a preview
(task 29.12a), which end at their own deadline. -/
def preemptible : Protocol.Request → Bool
  | .saveBuild .. | .preview .. => false
  | _ => true

/-- Whether the request `q`, in flight for `elapsed` ms, must be stopped. -/
def Session.abortCheck (s : Session) (q : Queued) (elapsed : Nat) : IO (Option Abort) := do
  let st ← s.state.get
  let cur := st.doc.map (·.1)
  if st.closed || cur != some q.doc then return some .stop
  if elapsed < s.cfg.preemptMs then return none
  if st.cancelled.contains q.id then return some .cancel
  let urgent (o : Queued) : Bool :=
    !st.cancelled.contains o.id && cur == some o.doc &&
      (o.prio < q.prio || (o.prio == 0 && q.prio == 0 && o.submitted ≥ q.submitted + s.cfg.newerMs))
  if preemptible q.req && st.queue.any urgent then return some .preempt
  return none

/-- Whether document `doc` is no longer the session's: another one is open, none is, or the session
closed (`ClientApp.Session.gone`). -/
def Session.gone (s : Session) (doc : Nat) : IO Bool := do
  let st ← s.state.get
  return st.closed || st.doc.map (·.1) != some doc

/-- Why `Session.openIn` gave up for another document. Nobody sees it: `Session.serve` answers
`cancelled`. -/
def superseded : ClientError := .exited "another document was opened"

/-- Drops the running worker (killed and reaped). -/
def Session.dropClient (s : Session) : IO Unit := do
  if let some (c, _) ← s.client.get then discard c.kill
  s.client.set none

/-- `Client.request` for the `openDoc` of document `d` in the fresh worker `c`, given up at once when
the session closes or its document changes (task 29.12a, as `ClientApp.Session.openIn`): the worker is
killed and the error is `superseded`. So a document that takes long to open does not hold up the next
one. -/
def Session.openIn (s : Session) (c : Client) (d : Nat × ByteArray × Bool) :
    IO (Except ClientError Protocol.Response) := do
  match Protocol.frameRequest c.limits (.openDoc d.2.1 d.2.2) with
  | none => return .error .notEncodable
  | some f =>
    c.within s.cfg.deadlineMs (c.exchange f) do
      return if ← s.gone d.1 then some superseded else none

/-- The worker for document `d`: the running one when it serves `d` and is alive, else a new
one (spawned with `env`, opened with `d`'s bytes within the deadline; `Session.openIn`). -/
def Session.ensureClient (s : Session) (d : Nat × ByteArray × Bool) :
    IO (Except ClientError Client) := do
  if let some (c, id) ← s.client.get then
    if id == d.1 && (← c.exited?).isNone then return .ok c
    s.dropClient
  let env ← s.env.get
  let r ← try
      let c ← spawn s.cfg.exe s.cfg.limits env s.cfg.start
      pure (Except.ok c)
    catch e => pure (Except.error s!"cannot start the document worker: {e}")
  match r with
  | .error m => return .error (.exited m)
  | .ok c =>
    s.state.modify fun st => { st with spawns := st.spawns + 1 }
    match ← s.openIn c d with
    | .ok (.docInfo ..) =>
      s.client.set (some (c, d.1))
      return .ok c
    | .ok (.error _ msg) =>
      discard c.kill
      return .error (.exited (openRefused msg))
    | .ok _ =>
      discard c.kill
      return .error (.exited "the document worker answered the open with another message")
    | .error e =>
      -- A worker stopped for another document has nothing to report.
      let e ← if ← s.gone d.1 then pure e else c.stopped s.cfg.report e
      discard c.kill
      if let .timeout := e then s.state.modify fun st => { st with timeouts := st.timeouts + 1 }
      return .error e

/-- Answers `q` for document `d` (see the section doc: deadline, cancellation, preemption). -/
def Session.serve (s : Session) (q : Queued) (d : Nat × ByteArray × Bool) : IO Unit := do
  match ← s.ensureClient d with
  | .error e =>
    -- An open given up for another document answers nothing, as `Session.next` (task 29.12a).
    q.promise.resolve (if ← s.gone q.doc then .cancelled else .failed e)
  | .ok c =>
    match Protocol.frameRequest c.limits q.req with
    | none => q.promise.resolve (.failed .notEncodable)
    | some f =>
      let t0 ← IO.monoNanosNow
      -- The request is written on the task too: the deadline and a cancellation cover the write.
      let task ← IO.asTask (c.exchange f) .dedicated
      let start ← IO.monoMsNow
      let mut abort : Option Abort := none
      let mut timedOut := false
      repeat
        if ← IO.hasFinished task then break
        let el := (← IO.monoMsNow) - start
        if el ≥ s.cfg.deadlineMs then
          timedOut := true
          break
        if let some a ← s.abortCheck q el then
          abort := some a
          break
        IO.sleep 1
      if timedOut || abort.isSome then
        s.dropClient
        discard <| IO.wait task
        if timedOut then
          s.state.modify fun st => { st with timeouts := st.timeouts + 1 }
          q.promise.resolve (.failed .timeout)
        else
          s.state.modify fun st => { st with kills := st.kills + 1 }
          match abort with
          | some .preempt =>
            s.state.modify fun st => { st with queue := st.queue.push { q with prio := max 1 q.prio } }
          | _ => q.promise.resolve .cancelled
      else
        let ns := (← IO.monoNanosNow) - t0
        match ← IO.wait task with
        | .ok (.ok r) => q.promise.resolve (.response r ns)
        | .ok (.error e) =>
          let e ← c.stopped s.cfg.report e
          s.dropClient
          q.promise.resolve (.failed e)
        | .error e =>
          s.dropClient
          q.promise.resolve (.failed (.exited (toString e)))

/-- The dispatcher loop (a dedicated task per session, started by `Session.start`). -/
def Session.run (s : Session) : IO Unit := do
  repeat
    let w ← IO.Promise.new
    match ← s.next w with
    | some (q, d) =>
      try s.serve q d
      catch e =>
        s.dropClient
        q.promise.resolve (.failed (.exited s!"client error: {e}"))
    | none =>
      let st ← s.state.get
      if let some (_, id) ← s.client.get then
        if st.closed || st.doc.map (·.1) != some id then s.dropClient
      if st.closed then return
      discard <| IO.wait w.result?

/-- **Starts a session** (no worker yet: the first request spawns it). -/
def Session.start (cfg : SessionConfig) : IO Session := do
  let s : Session := { cfg, state := ← IO.mkRef {}, client := ← IO.mkRef none,
                       env := ← IO.mkRef #[], task := ← IO.mkRef none }
  let t ← IO.asTask s.run .dedicated
  s.task.set (some t)
  return s

/-- Wakes the dispatcher if it is idle. -/
def Session.wakeUp (w : Option (IO.Promise Unit)) : IO Unit := do
  if let some p := w then p.resolve ()

/-- **Queues** `req` for document `doc` with priority `prio`; returns its id and the task of
its reply (never blocks; `cancelled` at once after `shutdown`). -/
def Session.submit (s : Session) (doc : Nat) (req : Protocol.Request) (prio : Nat) :
    IO (Nat × Task Reply) := do
  let p ← IO.Promise.new
  let now ← IO.monoMsNow
  let (id, closed, wake) ← s.state.modifyGet fun st =>
    let q : Queued := { id := st.nextId, doc, req, prio, submitted := now, promise := p }
    if st.closed then ((st.nextId, true, none), { st with nextId := st.nextId + 1 })
    else ((st.nextId, false, st.wake),
      { st with queue := st.queue.push q, nextId := st.nextId + 1, wake := none })
  if closed then p.resolve .cancelled
  Session.wakeUp wake
  return (id, p.resultD .cancelled)

/-- **Queues a region request** (task 16.11, issue #38): the window `(x, y, w, h)` of page
`page` (page-image pixels, `App.View.tilesFor`'s tiles) rendered at `zoom` with `rot` extra
quarter turns under `oc`, for document `doc` with priority `prio` — a render in every other
respect (the same queue, priorities, cancellation, preemption and deadline; `Session.cancel`
and `Session.raise` take its id). `none` without queueing when the window is empty or above
`Protocol.maxRegionPixels` (`Protocol.Request.region?`); the worker refuses a window past the
page. The caller reserves its work as for an image, `App.Budget.workBytes w h`. -/
def Session.submitRegion (s : Session) (doc page : Nat) (zoom : Rat) (rot : Nat)
    (oc : Option Core.Doc.OptionalContent.State) (x y w h prio : Nat) :
    IO (Option (Nat × Task Reply)) :=
  match Protocol.Request.region? page zoom rot oc x y w h with
  | none => pure none
  | some req => some <$> s.submit doc req prio

/-- **Cancels** request `id`: dropped if still queued, killed after `preemptMs` if in flight. -/
def Session.cancel (s : Session) (id : Nat) : IO Unit :=
  s.state.modify fun st =>
    if st.cancelled.contains id then st else { st with cancelled := id :: st.cancelled }

/-- **Raises** queued request `id` to priority `prio` when that is more urgent, as if submitted
now (a page asked for as a neighbour becomes the current page: it may then preempt). -/
def Session.raise (s : Session) (id prio : Nat) : IO Unit := do
  let now ← IO.monoMsNow
  s.state.modify fun st =>
    { st with queue := st.queue.map fun q =>
        if q.id == id && prio < q.prio then { q with prio, submitted := now } else q }

/-- **Sets the open document** (`none`: no document): its id, bytes and whether the repair path
is allowed. Requests for the previous one are dropped; its worker is killed. -/
def Session.setDoc (s : Session) (doc : Option (Nat × ByteArray × Bool)) : IO Unit := do
  let wake ← s.state.modifyGet fun st => (st.wake, { st with doc, wake := none })
  Session.wakeUp wake

/-- Sets the environment of the workers spawned from now on (test hooks). -/
def Session.setEnv (s : Session) (env : Array (String × Option String)) : IO Unit :=
  s.env.set env

/-- **Closes** the session: every request is dropped, the worker killed, and the dispatcher
ends (waited for at most `waitMs`). -/
def Session.shutdown (s : Session) (waitMs : Nat := 2000) : IO Unit := do
  let wake ← s.state.modifyGet fun st => (st.wake, { st with closed := true, wake := none })
  Session.wakeUp wake
  if let some t ← s.task.get then
    let deadline := (← IO.monoMsNow) + waitMs
    while !(← IO.hasFinished t) && (← IO.monoMsNow) < deadline do IO.sleep 2

end LeanPdf.Shell.Worker
