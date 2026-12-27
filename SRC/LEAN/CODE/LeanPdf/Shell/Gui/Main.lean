import LeanPdf.Shell.Gui.Host
import LeanPdf.Shell.Gui.Canvas
import LeanPdf.Shell.Worker.ClientApp
import LeanPdf.Shell.Fonts
import LeanPdf.Api

/-!
# The lean-gtk viewer: start, worker session, effects (task 30.9)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §2.3. The walking skeleton: `viewer-gtk FILE`
shows the document in a continuous column, scrolls and zooms. The file is read here, through the grant
of the command line, and parsed and rendered only by the confined worker, as in the Tk viewer
(`Worker.ClientApp`).

The window is opened after the worker has been started and asked for the document facts, so nothing
waits for a parser. Answers arrive by the route of `Options.route`: a timer looks for them, or a task
of the toolkit is held until they are there.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.Effect LeanPdf.Shell.App
open LeanPdf.Shell.Worker (Reply)

/-- How the program is run. `viewer-gtk` uses the defaults; the measuring program of
`SRC/LEAN/TEST/GuiTests/` varies them. -/
structure Setup where
  /-- Device pixels per logical pixel. -/
  scale : LeanGtk.Scale := .one
  /-- How the worker's answers arrive. -/
  route : Route := .timer
  /-- Hand the pixels to the server in shared memory. -/
  sharedMemory : Bool := true

/-- The limits of the worker, as in the Tk viewer. -/
def limits : Limits := {}

/-- A request that the worker has not answered yet, or whose answer was not collected. -/
structure Open where
  /-- The program's number. -/
  serial : Nat
  /-- The session's number. -/
  id : Nat
  /-- The answer. -/
  reply : Task Reply

/-- What the effects need. -/
structure Session where
  /-- The worker session. -/
  worker : Worker.ClientApp.Session
  /-- The open requests. -/
  requests : IO.Ref (List Open)

/-- The document number of the session: the skeleton opens one document. -/
def docId : Nat := 1

/-- The pages in the worker's facts (a rotation outside 0 to 3 counts as 0, as in the Tk viewer). -/
def geometry (facts : Worker.Protocol.DocFacts) : Array PageGeom :=
  (facts.pages.map fun p =>
    ({ box := p.crop, rotate := (Worker.rotationOfNat? p.rotation).getD .r0 } : PageGeom)).toArray

/-- The answer to the program. The renderer's pages are opaque (`Core.Raster.Clip`), so their bytes are
lean-gtk's premultiplied ones and need no conversion. -/
def answer : Reply → Answer
  | .response (.docFacts facts) _ => .pages (geometry facts)
  | .response (.image w h rgba complete) _ =>
    if size : rgba.size = 4 * w * h then .image ⟨w, h, rgba, size⟩ complete
    else .failed "the worker sent an image of a wrong size"
  | .response (.error _ message) _ => .failed message
  | .response _ _ => .failed "the worker sent another answer"
  | .failed e => .failed (toString e)
  | .cancelled => .cancelled

/-- Takes the finished requests for which `want` holds. Never waits. -/
def Session.collect (s : Session) (want : Nat → Bool) : App Replies := do
  let mut done : Replies := []
  let mut rest : List Open := []
  for r in ← App.getRef s.requests do
    if want r.serial && (← App.hasFinished r.reply) then
      done := (r.serial, answer (← App.wait r.reply)) :: done
    else rest := r :: rest
  unless done.isEmpty do App.setRef s.requests rest.reverse
  return done.reverse

/-- Queues a request of the program at the worker. -/
def Session.submit (s : Session) (serial : Nat) (req : Worker.Protocol.Request) (prio : Nat) :
    App Unit := do
  let (id, reply) ← s.worker.submit docId req prio
  App.modifyRef s.requests (· ++ [{ serial, id, reply }])

/-- **Carries out an effect**; it only queues or looks, so the window never waits. -/
def Session.effect (s : Session) : Fx → App (Option Replies)
  | .render serial page zoom prio => do
    s.submit serial (.render page zoom 0 none) prio
    return none
  | .cancel serial => do
    for r in ← App.getRef s.requests do
      if r.serial == serial then s.worker.cancel r.id
    App.modifyRef s.requests (·.filter (·.serial != serial))
    return none
  | .raise serial => do
    for r in ← App.getRef s.requests do
      if r.serial == serial then s.worker.raise r.id 0
    return none
  | .poll => some <$> s.collect fun _ => true

/-- The task route: a task for `Msg.waiting serial` ends when that request is answered, or when it is
no longer open. -/
def Session.check (s : Session) : Msg → App (Option Msg)
  | .waiting serial => do
    if !(← App.getRef s.requests).any (·.serial == serial) then return some (.answers [])
    match ← s.collect (· == serial) with
    | [] => return none
    | replies => return some (.answers replies)
  | m => return some m

/-- Reads the file named on the command line (`Op.cliGrant`), or says why not. -/
def readFile (file : String) : App (Except String ByteArray) :=
  App.tryCatch (do
      let g ← App.perform (.cliGrant file false)
      let _ : Nat ← App.perform (.query .size g.path)
      let dir : Bool ← App.perform (.query .isDir g.path)
      if dir then return .error "is a directory"
      match ← App.perform (.readFile g limits.maxInputBytes .inputBytes) with
      | .ok bytes => return .ok bytes
      | .error e => return .error (Api.pdfOpenMessage e))
    fun e => return .error (toString e)

/-- Starts the worker as the Tk viewer does (`Viewer.workerStart`): the same limits and the same font
search from the environment. -/
def startWorker : App (Except String Worker.ClientApp.Session) := do
  let (exe, found) ← App.perform .workerFound
  if !found then return .error s!"no document worker at {exe}"
  let noSubst := (← App.getEnv .substFonts) == some "0"
  let home := (← App.getEnv .home).filter (!·.isEmpty)
  let fontDirs := Fonts.splitDirs (← App.getEnv .fontDir)
  .ok <$> Worker.ClientApp.Session.start {
    limits
    start := { limits, noSubst, home, fontDirs, memLimitMiB := Budget.ceilings.workerMemMiB,
               cpuLimitS := Budget.ceilings.workerCpuS } }

/-- Reads a window size `WxH`, each side 200 to 10000. -/
def parseSize (text : String) : Option (Nat × Nat) := do
  let [w, h] := text.splitOn "x" | none
  let (w, h) := (← w.toNat?, ← h.toNat?)
  if 200 ≤ w && w ≤ 10000 && 200 ≤ h && h ≤ 10000 then some (w, h) else none

/-- The window size of `LEANPDF_VIEWER_GEOMETRY`, or the Tk viewer's. -/
def startSize : App (Nat × Nat) :=
  return ((← App.getEnv .viewerGeometry).bind parseSize).getD (1200, 960)

/-- A viewer whose window is not open yet. -/
structure Ready where
  /-- The worker session, asked for the document facts. -/
  session : Session
  /-- The program's options. -/
  opts : Options
  /-- The host's configuration. -/
  config : LeanGtk.Driver.Config

/-- Reads the file, starts the worker and asks it for the document facts; or the exit code, after a
message on the terminal. -/
def start (args : List String) (setup : Setup) : App (Except UInt32 Ready) := do
  let [file] := args
    | App.eprintln "usage: viewer-gtk FILE.pdf"; return .error 2
  let bytes ← match ← readFile file with
    | .ok b => pure b
    | .error e => App.eprintln s!"viewer-gtk: this file could not be read ({e})"; return .error 1
  let worker ← match ← startWorker with
    | .ok w => pure w
    | .error e => App.eprintln s!"viewer-gtk: {e}"; return .error 1
  worker.setDoc (some (docId, bytes, true))
  let session : Session := { worker, requests := ← App.mkRef [] }
  session.submit factsSerial .docFacts 0
  let size ← startSize
  let name := (System.FilePath.fileName file).getD file
  let config : LeanGtk.Driver.Config := {
    size := ⟨.ofPx size.1, .ofPx size.2⟩, scale := some setup.scale, background,
    applicationName := "LeanPDF", windowClass := "LeanPDF", sharedMemory := setup.sharedMemory }
  return .ok { session, config, opts := { scale := setup.scale, size, route := setup.route, name } }

/-- What the loop asks of a session. -/
def Session.handlers (s : Session) : Host.Handlers Msg Fx Replies :=
  { effect := s.effect, check := s.check }

/-- Opens the window, returns when it is closed, and stops the worker. The measuring program gives its
own handlers and scene. -/
def Ready.show (r : Ready) (fonts : LeanGtk.LayoutFonts .default)
    (handlers : Host.Handlers Msg Fx Replies := r.session.handlers)
    (prog : LeanGtk.Program State Msg Fx Replies := program r.opts) : App UInt32 := do
  let result : Except IO.Error LeanGtk.Driver.Stats ← App.tryCatch
    (Except.ok <$> Host.runX11 fonts handlers prog r.config)
    fun e => return .error e
  r.session.worker.shutdown
  match result with
  | .ok stats => return stats.code
  | .error e => App.eprintln s!"viewer-gtk: {e}"; return 3

/-- **The viewer.** `fonts` are the toolkit's own fonts, linked into the executable. It ends the process
as soon as the window is closed, as the Tk viewer does: the runtime would wait for a request that is
still running. -/
def main (fonts : LeanGtk.Result (LeanGtk.LayoutFonts .default)) (args : List String)
    (setup : Setup := {}) : App UInt32 := do
  let code ← match fonts with
    | .error e => App.eprintln s!"viewer-gtk: the linked fonts: {e}"; pure 3
    | .ok fonts => match ← start args setup with
      | .ok r => r.show fonts
      | .error code => pure code
  App.exit (if code > 255 then 1 else code.toUInt8)

end LeanPdf.Shell.Gui
