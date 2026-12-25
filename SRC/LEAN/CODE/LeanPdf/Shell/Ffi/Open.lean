import LeanPdf.Api
import LeanPdf.Shell.Read
import LeanPdf.Shell.Fonts
import LeanPdf.Shell.Worker.Client
import LeanPdf.Shell.Worker.ExeName
import LeanPdf.Shell.Worker.Serve
import LeanPdf.Shell.Views.Common

/-!
# C API v2: opening a document through the worker (task 29.12a)

Plan.md §6 Phases 11 and 12; `SRC/DOC/macos-design.md` §3 decisions 2 and 4. The document handle of
the C API and how it is made: `Shell.Ffi.V2` (whose module doc describes the whole) adds the requests
that are delivered to C, `Shell.FfiMarks` the marks, saves and previews. This part refers to no C
code, so the Lean tests can use it.

**This process parses no document**: `openBytes` starts the document's worker session and waits for
the worker's `docFacts`.

Unverified shell code (`IO`).
-/

namespace LeanPdf.Shell.Ffi.V2

open LeanPdf LeanPdf.Core
open LeanPdf.Shell.Worker (Session Reply ClientError)

/-- The limits of every document the C API opens (the Tk viewer's `Viewer.limits`). -/
def limits : Limits := Limits.default

/-- The deadline of a worker request when the caller gives none (the Tk viewer's
`workerDeadlineMs`). -/
def defaultDeadlineMs : Nat := 20000

/-- A request in flight: its C id, its worker request id (`none`: answered from the facts)
and whether the C side cancelled it. -/
structure Pending where
  /-- The C request id. -/
  cid : UInt64
  /-- The session's request id, for worker requests. -/
  sid : Option Nat
  /-- Cancelled by the C side (requests for the facts check it before they start). -/
  cancelled : Bool := false

/-- One page as the C API answers it: the facts' CropBox, rotation and label. -/
structure PageOut where
  /-- The effective CropBox (page space). -/
  crop : Raster.Geom.Box
  /-- The effective `/Rotate`. -/
  rotate : Doc.Rotation
  /-- The page label (`""`: none). -/
  label : String

/-- A page of the facts (a rotation outside 0 to 3 counts as 0, as in the Tk viewer's
`Opened.ofFacts`; an honest worker sends none). -/
def PageOut.ofFacts (p : Worker.Protocol.PageFacts) : PageOut :=
  ⟨p.crop, (Worker.rotationOfNat? p.rotation).getD .r0, p.label⟩

/-- An open document as the C side sees it: an opaque `lean_object *`. -/
structure Handle where
  /-- The bytes the document was opened from: the worker has them, Save appends its update to them,
  and the changed-on-disk check compares them. -/
  bytes : ByteArray
  /-- Whether the repair path is allowed (not strict). -/
  allowRepair : Bool
  /-- The worker session of this document (one worker process per document). -/
  session : Session
  /-- What the worker said about the document at open. -/
  facts : Worker.Protocol.DocFacts
  /-- The pages of `facts`, indexed. -/
  pages : Array PageOut
  /-- The optional content configuration of `facts`. -/
  ocCfg : Option Core.Doc.OptionalContent.Config
  /-- Requests not delivered yet. -/
  pending : IO.Ref (List Pending)
  /-- Delivery tasks not finished yet (kept referenced). -/
  tasks : IO.Ref (Array (Task (Except IO.Error Unit)))
  /-- `shutdown` was called. -/
  closed : IO.Ref Bool

/-- The deadline the document's session runs with. -/
def Handle.deadlineMs (d : Handle) : Nat := d.session.cfg.deadlineMs

/-- The session's document id (one document per session). -/
def docId : Nat := 1

/-- What went wrong with a worker request (the Tk viewer's `failText`). -/
def failText : ClientError → String
  | .notEncodable => "the request does not fit the protocol"
  | .timeout => "no answer in time"
  | .exited d => d
  | .tooLong n => s!"its answer of {n} bytes is above the cap"
  | .badFrame _ => "its answer does not decode"

/-- The error text of a request that hit the deadline (the Tk viewer's `timeoutText`). -/
def timeoutText (deadlineMs : Nat) : String :=
  let t := if deadlineMs % 1000 == 0 then s!"{deadlineMs / 1000} s" else s!"{deadlineMs} ms"
  s!"the document took too long (no answer within {t}; its worker was stopped)"

/-- **The error text of a reply that is not the awaited answer** (pure): the deadline, a stopped
worker, the worker's own message, or another message. -/
def replyText (deadlineMs : Nat) : Reply → String
  | .cancelled => "the document was closed"
  | .failed .timeout => timeoutText deadlineMs
  | .failed e => s!"the document worker stopped: {failText e}"
  | .response (.error _ msg) _ => msg
  | .response .. => "the document worker answered with another message"

/-- **Why an open failed** (pure; the Tk viewer's `openFailure`): the worker's own sentence for a
document it could not open (`Api.Error.openMessage`), else `cannot open: …`. -/
def openFailText (deadlineMs : Nat) (r : Reply) : String :=
  match r.openRefusal?, r with
  | some m, _ => m
  | none, .failed (.exited d) =>
    if d.startsWith "cannot start" then s!"cannot open: {d}"
    else s!"cannot open: {replyText deadlineMs r}"
  | none, _ => s!"cannot open: {replyText deadlineMs r}"

#guard openFailText 20000 (.failed .timeout) == "cannot open: the document took too long (no \
  answer within 20 s; its worker was stopped)"
#guard openFailText 20000 (.failed (.exited (Worker.openRefused "This file is damaged."))) ==
  "This file is damaged."
#guard openFailText 1 (.failed (.exited "killed")) == "cannot open: the document worker stopped: killed"
#guard openFailText 1 (.failed (.exited "cannot start the document worker: no")) ==
  "cannot open: cannot start the document worker: no"

/-- **Asks the document's worker** `req` and waits for the reply on the calling thread, which must not
be a GUI's main thread (task 29.12a: `saveBuild` and `preview`, `Shell.FfiMarks`). The session bounds
the wait by its deadline; `cancelled` once the document is closed. -/
def Handle.ask (d : Handle) (req : Worker.Protocol.Request) : IO Reply := do
  if ← d.closed.get then return .cancelled
  let (_, t) ← d.session.submit docId req 0
  IO.wait t

/-! ## Opening -/

/-- **An open under way** (task 29.12a), which another thread may give up. -/
structure Opening where
  /-- `openingCancel` was called. -/
  cancelled : IO.Ref Bool
  /-- The session, once it is started. -/
  session : IO.Ref (Option Session)

/-- A new `Opening`, for one call of `openFile` or `openBytes`. `_u` is ignored. -/
@[export leanpdf_lean_opening_new]
def openingNew (_u : UInt8) : IO Opening :=
  return { cancelled := ← IO.mkRef false, session := ← IO.mkRef none }

/-- **Gives an open up**: its worker is killed and the waiting `openBytes` returns `none`. Never
waits. Nothing happens to an open that has ended. -/
@[export leanpdf_lean_opening_cancel]
def openingCancel (o : Opening) : IO Unit := do
  o.cancelled.set true
  if let some s ← o.session.get then s.shutdown 0

/-- The worker's font search and resource ceilings, as the Tk viewer starts it
(`Viewer.workerStart`): `LEANPDF_SUBST_FONTS=0`, `$HOME`, `$LEANPDF_FONT_DIR`, the viewer's
memory and CPU ceilings. -/
def workerStart : IO Worker.Protocol.StartConfig := do
  let noSubst := (← IO.getEnv "LEANPDF_SUBST_FONTS") == some "0"
  let home := (← IO.getEnv "HOME").filter (!·.isEmpty)
  return { limits, noSubst, home, fontDirs := ← Fonts.userDirs,
           memLimitMiB := App.Budget.ceilings.workerMemMiB,
           cpuLimitS := App.Budget.ceilings.workerCpuS }

/-- **Opens a document from its bytes** (the GUI's capped read or the caller's buffer) in a worker of
its own (task 29.12a: no parse in this process): starts the session with the bytes (`strict`: no
repair path), asks for `docFacts` and waits for them. The worker's open and its facts may each take
the deadline. `o`: another thread may give the open up (`openingCancel`), then the result is `none`.
`worker` is the worker executable (`""`: `worker`, `worker.exe` on Windows, next to this process's
executable; a relative path is resolved against the current directory), `deadlineMs` the request
deadline (0: `defaultDeadlineMs`). Test hooks: the worker sleeps `stallMs` before each request named
in `stallOn` (`Protocol.stallNames`, comma-separated; `""`: the renders). Throws an `IO.userError`
with the English error text when the document does not open (`openFailText`) or there is no worker
executable. -/
@[export leanpdf_lean_doc_open_bytes]
def openBytes (o : Opening) (bytes : ByteArray) (worker : String) (deadlineMs : USize)
    (strict : UInt8) (stallMs : USize) (stallOn : String) : IO (Option Handle) := do
  let allowRepair := strict == 0
  let exe : System.FilePath ← if worker.isEmpty then pure ((← IO.appDir) / Worker.workerFileName)
    else pure worker
  -- The session starts the worker with `/` as working directory: a relative path would name
  -- another file there (and exec would fail), so it is made absolute here.
  let exe ← if exe.isAbsolute then pure exe else pure ((← IO.currentDir) / exe)
  if !(← exe.pathExists) then throw (IO.userError s!"no document worker at {exe}")
  let deadlineMs := if deadlineMs == 0 then defaultDeadlineMs else deadlineMs.toNat
  let session ← Session.start { exe, limits, deadlineMs, start := ← workerStart }
  if stallMs != 0 then
    session.setEnv (#[("LEANPDF_WORKER_TEST_STALL_MS", some (toString stallMs))] ++
      if stallOn.isEmpty then #[] else #[("LEANPDF_WORKER_TEST_STALL_ON", some stallOn)])
  -- First the session, then the flag; `openingCancel` does it the other way round, so one sees the
  -- other. After a shutdown the request below is `cancelled` at once.
  o.session.set (some session)
  if ← o.cancelled.get then session.shutdown 0
  session.setDoc (some (docId, bytes, allowRepair))
  let (_, t) ← session.submit docId .docFacts 0
  let reply ← IO.wait t
  if ← o.cancelled.get then
    session.shutdown
    return none
  match reply with
  | .response (.docFacts facts) _ =>
    return some { bytes, allowRepair, session, facts,
                  pages := (facts.pages.map PageOut.ofFacts).toArray
                  ocCfg := facts.layers.map (·.toConfig)
                  pending := ← IO.mkRef [], tasks := ← IO.mkRef #[], closed := ← IO.mkRef false }
  | r =>
    session.shutdown
    throw (IO.userError (openFailText deadlineMs r))

/-- **Opens the file `path`** through the capped read (`Shell.Read.readFile`, task 12.1: at
most `maxInputBytes + 1` bytes through a handle), then `openBytes`. -/
@[export leanpdf_lean_doc_open_file]
def openFile (o : Opening) (path : String) (worker : String) (deadlineMs : USize) (strict : UInt8)
    (stallMs : USize) (stallOn : String) : IO (Option Handle) := do
  let bytes ← match ← Read.readFile path limits.maxInputBytes .inputBytes with
    | .ok b => pure b
    | .error e => throw (IO.userError (Api.Error.pdf e).openMessage)
  openBytes o bytes worker deadlineMs strict stallMs stallOn

/-! ## Numbers of the C enums (here so that `Sidebar`, which `Tests` imports, needs no C symbol) -/

/-- Index of a page mode (the C enum `leanpdf_page_mode`). -/
def pageModeIdx : Core.Doc.OpenSettings.PageMode → Nat
  | .useNone => 0 | .useOutlines => 1 | .useThumbs => 2 | .fullScreen => 3 | .useOC => 4
  | .useAttachments => 5

/-- The rotation of `q` quarter turns clockwise (`none` above 3). -/
def rotOfQuarters : Nat → Option Doc.Rotation
  | 0 => some .r0 | 1 => some .r90 | 2 => some .r180 | 3 => some .r270 | _ => none

end LeanPdf.Shell.Ffi.V2
