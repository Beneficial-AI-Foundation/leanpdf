import LeanPdf.Shell.Effect
import LeanPdf.Shell.Effect.AllOps
import LeanPdf.Shell.Run
import LeanPdf.Shell.App.Menu
import LeanPdf.Shell.Views.Common

/-!
# The effect layer (task 17.3)

Plan.md §6 "Phase 17 — Capability theorems"; ledger Decisions "2026-12-10 (17.1)" §3–§5.

Small `App` programs run twice: through the interpreter `Run` (with a test backend: dialogs
answer fixed paths, Tcl answers the empty string, stdout goes to a buffer) recording its
trace, and through the model run `Effect.simulate` (a reachable configuration of
`App.Reach`, `simulate_reach`) with an oracle giving the same answers. The traces (as
`Event.label`s), the files-touched logs and the refusal counts must be equal, and the
monitor must allow and refuse what the policy says:

* **viewer-like**: open dialog → read; a write into the opened file is refused until a
  choice dialog confirms it; `realPath` of a granted file and a query of its folder are
  allowed, a query of `/etc` and a read through a forged grant are refused; a `tcl` command
  whose data says "open cancelled" passes, `file writable …` and `after 10 {exec ls}` are
  refused; a save dialog's answer with the dialog's extension added is writable; the font
  read passes before the event handler is installed and is refused after.
* **inspector-like**: command-line grants (only for paths on the command line), files
  directly inside an output folder writable (also when named by `Cli.childGrant`, the
  inspector's own join), `out/../x` and `out/a/b` refused, stdout.
* **a dropped file** (task 28.14): `Op.takeDrop` with no file waiting mints nothing (a read
  claiming a `drop` grant is refused); a dropped file's grant can be read, but not written until
  a choice dialog confirms it; a grant for the same path claimed to come from an open dialog, and
  a `drop` grant for another path, are refused; the file log has the dropped file's read. A
  backend without drops answers none.
* **a web address** (task 28.17): `Op.openUri` is refused without a confirmation (`Op.askUri`
  answered `openInBrowser`), after a confirmation of another text (also one that differs only in
  case), after Cancel and after Copy, a second time after one confirmation, after a failed opening,
  and for every text that is not `Links.openable`, even when the dialog confirmed it; the opener is
  called once for each allowed opening, with exactly the confirmed text, and never for a refused
  one. The default backend opens nothing and gives the reason. No test starts a program.
* **interpreter only**: references, `fork`/`await`, a 100 000-step loop (constant native
  stack), nested handlers, passive operations without recording.
* **files touched** (task 17.8): `Op.filesTouched` returns the interpreter's monitor log as it
  is at that point (recording or not), leaves it unchanged, and the viewer panel's rows
  (`Menu.panelRows`) have one row per entry.
* **the two window toolkits** (task 30.7a): the configuration of the Tk viewer, the worker and the
  inspector refuses every operation of the lean-gtk viewer's window and the read of `DISPLAY`; the
  lean-gtk configuration refuses every Tk operation. Under the latter a connection must have been
  opened in this run, a chooser may start at the home folder or a granted file's folder only,
  connecting ends the startup phase, and a chooser gives no permission to read a file.
* **files and addresses of the lean-gtk viewer** (task 30.7b): a folder is listed only for an open
  chooser that knows it; an answer of the viewer's window gives a permission only if it was on offer (a
  file the open chooser listed, a file granted before, exactly the address that is opened then), and
  one chooser gives one; the X authority file is read before the connection only; native panels and
  drops grant what the interpreter returned. Each of these is refused under the other configurations.
-/

namespace LeanPdf.Tests.Effect

open LeanPdf LeanPdf.Shell LeanPdf.Shell.Effect

/-- Reports a failed check; 1 on failure. -/
def check (what : String) (ok : Bool) : IO Nat := do
  if ok then return 0
  IO.println s!"  FAIL effect: {what}"
  return 1

/-- One operation. -/
abbrev perf {α : Type} (o : Op α) : App α := App.perform o

/-- The choice dialog of an overwrite. -/
def overwriteSpec : ChoiceSpec :=
  { title := "Save", msg := "Save into the opened file?", dflt := "overwrite",
    buttons := [("overwrite", "Overwrite"), ("cancel", "Cancel")], grantKey := "overwrite" }

/-- Runs `p`, catching its error into the result list. -/
def attempt (what : String) (p : App Unit) : App (List String) :=
  App.tryCatch (do p; pure [s!"{what} ok"]) fun _ => pure [s!"{what} refused"]

/-- **The viewer-like program.** -/
def viewerProg : App (List String) := do
  let some g ← perf (.askOpen { title := "Open PDF" }) | return ["cancelled"]
  let mut out : List String := []
  match ← perf (.readFile g 1000 .inputBytes) with
  | .ok b => out := out ++ [s!"read {b.size}"]
  | .error _ => out := out ++ ["read error"]
  out := out ++ (← attempt "write-unconfirmed" (perf (.writeFileAtomic g "x".toUTF8 false false)))
  let key ← perf (.askChoice overwriteSpec (some g))
  if key == "overwrite" then
    out := out ++ (← attempt "write-confirmed"
      (perf (.writeFileAtomic ⟨g.path, .confirmed⟩ "new".toUTF8 true true)))
  let real : String ← perf (.query .realPath g.path)
  let w : Bool ← perf (.query .writable (parentOf real))
  out := out ++ [s!"folder writable {w}"]
  out := out ++ (← attempt "query-etc" (discard <| perf (.query .pathExists "/etc")))
  out := out ++ (← attempt "forged-read"
    (discard <| perf (.readFile ⟨"/etc/hostname", .cli⟩ 100 .inputBytes)))
  out := out ++ (← attempt "tcl-data"
    (discard <| perf (.tcl [".status", "configure", "-text", "open cancelled"])))
  out := out ++ (← attempt "tcl-file" (discard <| perf (.tcl ["file", "writable", g.path])))
  out := out ++ (← attempt "tcl-after-exec" (discard <| perf (.tclScript "after 10 {exec ls}")))
  match ← perf (.askSave { title := "Save As", ext := some "pdf" }) with
  | some sg =>
    out := out ++ (← attempt "save-as"
      (perf (.writeFile ⟨withExt sg.path "pdf", .saveDialog⟩ "saved".toUTF8)))
  | none => out := out ++ ["save cancelled"]
  out := out ++ (← attempt "fonts-startup" (discard <| perf (.startupFonts { noSubst := true })))
  perf (.uiSetHandler fun _ => pure ())
  out := out ++ (← attempt "fonts-late" (discard <| perf (.startupFonts { noSubst := true })))
  return out

/-- What `viewerProg` must answer. -/
def viewerExpected : List String :=
  ["read 8", "write-unconfirmed refused", "write-confirmed ok", "folder writable true",
   "query-etc refused", "forged-read refused", "tcl-data ok", "tcl-file refused",
   "tcl-after-exec refused", "save-as ok", "fonts-startup ok", "fonts-late refused"]

/-- **The inspector-like program** (`input`, output folder `outDir`). -/
def inspectorProg (input outDir : String) : App (List String) := do
  let mut out : List String := []
  let g ← perf (.cliGrant input false)
  match ← perf (.readFile g 1000 .inputBytes) with
  | .ok b => out := out ++ [s!"read {b.size}"]
  | .error _ => out := out ++ ["read error"]
  let d ← perf (.cliGrant outDir true)
  perf (.createDirAll d)
  out := out ++ (← attempt "child" (perf (.writeFile ⟨outDir ++ "/page-1.svg", .cliOutput⟩
    "<svg/>".toUTF8)))
  out := out ++ (← attempt "child-grant" (perf (.writeFile (Cli.childGrant d "page-2.svg")
    "<svg/>".toUTF8)))
  out := out ++ (← attempt "dotdot" (perf (.writeFile ⟨outDir ++ "/../evil", .cliOutput⟩
    "x".toUTF8)))
  out := out ++ (← attempt "nested" (perf (.writeFile ⟨outDir ++ "/a/b", .cliOutput⟩
    "x".toUTF8)))
  out := out ++ (← attempt "input-write" (perf (.writeFile g "x".toUTF8)))
  out := out ++ (← attempt "foreign" (discard <| perf (.cliGrant "/etc/hostname" false)))
  perf (.writeStdout "hello\n".toUTF8 true)
  return out

/-- What `inspectorProg` must answer. -/
def inspectorExpected : List String :=
  ["read 8", "child ok", "child-grant ok", "dotdot refused", "nested refused", "input-write refused",
   "foreign refused"]

/-- The bytes of the test document. -/
def docBytes (_ : Unit) : ByteArray := "%PDF-1.4".toUTF8

/-- **The program that takes a dropped file** (task 28.14). -/
def dropProg (dropPath otherPath : String) : App (List String) := do
  let mut out : List String := []
  let read (g : Grant) : App Unit := discard <| perf (.readFile g 1000 .inputBytes)
  let write (g : Grant) : App Unit := perf (.writeFileAtomic g "x".toUTF8 false false)
  out := out ++ (← attempt "read-before-drop" (read ⟨dropPath, .drop⟩))
  let some g ← perf .takeDrop | return out ++ ["no drop"]
  out := out ++ [s!"writable {g.writable}"]
  out := out ++ (← attempt "read" (read g))
  out := out ++ (← attempt "query" (discard <| perf (.query .pathExists g.path)))
  out := out ++ (← attempt "write" (write g))
  out := out ++ (← attempt "read-as-dialog" (read ⟨g.path, .openDialog⟩))
  out := out ++ (← attempt "write-as-confirmed" (write ⟨g.path, .confirmed⟩))
  out := out ++ (← attempt "read-other" (read ⟨otherPath, .drop⟩))
  out := out ++ (← attempt "confirm" (discard <| perf (.askChoice overwriteSpec (some g))))
  out := out ++ (← attempt "write-confirmed" (write ⟨g.path, .confirmed⟩))
  return out

/-- What `dropProg` must answer when a file was dropped. -/
def dropExpected : List String :=
  ["read-before-drop refused", "writable false", "read ok", "query ok", "write refused",
   "read-as-dialog refused", "write-as-confirmed refused", "read-other refused", "confirm ok",
   "write-confirmed ok"]

/-- The model's oracle: the answers the test backend and the file system give. `uriAnswer` and
`uriOpened` answer the external-link dialog and the opener. -/
def oracle (openPath savePath real : String) (dropPath : Option String := none)
    (uriAnswer : String → UriAnswer := fun _ => .cancel)
    (uriOpened : String → Except String Unit := fun _ => .ok ()) : Oracle where
  answer := fun {β} (o : Op β) => match o with
    | .askOpen _ => .ok (some ⟨openPath, .openDialog⟩)
    | .askSave _ => .ok (some ⟨savePath, .saveDialog⟩)
    | .takeDrop => .ok (dropPath.map fun p => ⟨p, .drop⟩)
    | .askChoice spec _ => .ok spec.grantKey
    | .askUri address => .ok (uriAnswer address)
    | .openUri address => .ok (uriOpened address)
    | .readFile .. => .ok (.ok (docBytes ()))
    | .writeFile .. | .writeFileAtomic .. | .createDirAll _ => .ok ()
    | .query .realPath _ => .ok real
    | .query .writable _ | .query .pathExists _ | .query .isDir _ => .ok true
    | .tcl _ | .tclScript _ => .ok ""
    | .startupFonts _ => .ok []
    | .uiSetHandler _ => .ok ()
    | .cliGrant p out => .ok ⟨p, if out then .cliOutput else .cli⟩
    | .writeStdout .. => .ok ()
    | _ => .error (IO.userError "oracle: no answer")

/-- The test backend: fixed dialog answers, `dropPath` as the dropped file (empty: none), Tcl
answers the empty string, stdout to `buf`. -/
def backend (openPath savePath : String) (buf : IO.Ref IO.FS.Stream.Buffer)
    (dropPath : String := "") : Run.Backend :=
  { takeDrop := pure dropPath, askOpen := fun _ => pure openPath, askSave := fun _ => pure savePath,
    askChoice := fun spec => pure spec.grantKey, tclEval := fun _ => pure "",
    setEmitHandler := fun _ => pure (), stdout := pure (IO.FS.Stream.ofBuffer buf) }

/-- Runs `p` through the interpreter (recording) and through the model; compares. -/
def compare (name : String) (cfg : MonitorConfig) (b : Run.Backend) (o : Oracle)
    (p : App (List String)) (expected : List String) : IO Nat := do
  let ctx ← Run.Ctx.new b cfg (record := true)
  let res ← ctx.run p
  let st ← ctx.state.get
  let (m, tr, t) := simulate o 10000 (Monitor.init cfg) [] (.run p .done)
  let finished := match t with
    | .run (.pure _) .done => true
    | _ => false
  let labels := tr.map Event.label
  let mut f := 0
  f := f + (← check s!"{name}: result {res}" (res == expected))
  f := f + (← check s!"{name}: model run finished" finished)
  if st.trace.toList != labels then
    IO.println s!"  run:   {st.trace.toList}\n  model: {labels}"
  f := f + (← check s!"{name}: traces equal" (st.trace.toList == labels))
  f := f + (← check s!"{name}: logs equal" (st.mon.log == m.log))
  f := f + (← check s!"{name}: log is the file projection" (m.log == tr.flatMap Event.files))
  f := f + (← check s!"{name}: refusals equal ({st.mon.refusals})"
    (st.mon.refusals == m.refusals && m.refusals == (tr.map Event.refusals).sum))
  return f

/-- The viewer-like comparison. -/
def viewerChecks (dir : System.FilePath) : IO Nat := do
  let openPath := (dir / "doc.pdf").toString
  IO.FS.writeBinFile openPath (docBytes ())
  let real := (← IO.FS.realPath openPath).toString
  let savePath := (dir / "saved").toString
  let buf ← IO.mkRef {}
  let mut f ← compare "viewer" {} (backend openPath savePath buf) (oracle openPath savePath real)
    viewerProg viewerExpected
  f := f + (← check "viewer: confirmed write landed"
    ((← IO.FS.readBinFile openPath).data == "new".toUTF8.data))
  f := f + (← check "viewer: save-as wrote NAME.pdf"
    ((← IO.FS.readBinFile (savePath ++ ".pdf")).data == "saved".toUTF8.data))
  return f

/-- The inspector-like comparison. -/
def inspectorChecks (dir : System.FilePath) : IO Nat := do
  let input := (dir / "in.pdf").toString
  IO.FS.writeBinFile input (docBytes ())
  let outDir := (dir / "out").toString
  let buf ← IO.mkRef {}
  let cfg : MonitorConfig := { args := [input, s!"--svg-dir={outDir}"], cliOutputs := true }
  let mut f ← compare "inspector" cfg (backend "" "" buf) (oracle "" "" "")
    (inspectorProg input outDir) inspectorExpected
  f := f + (← check "inspector: child written"
    ((← IO.FS.readBinFile (outDir ++ "/page-1.svg")).data == "<svg/>".toUTF8.data))
  f := f + (← check "inspector: child written through Cli.childGrant"
    ((← IO.FS.readBinFile (outDir ++ "/page-2.svg")).data == "<svg/>".toUTF8.data))
  f := f + (← check "inspector: no evil file" !(← System.FilePath.pathExists (dir / "evil")))
  f := f + (← check "inspector: stdout"
    ((← buf.get).data.data == "hello\n".toUTF8.data))
  -- Without `cliOutputs` (the viewer's configuration) no command-line grant is writable.
  let ctx ← Run.Ctx.new Run.Backend.default { args := [outDir] }
  let r ← ctx.run (App.tryCatch (do discard <| perf (.cliGrant outDir true); pure true)
    fun _ => pure false)
  f := f + (← check "viewer config: no writable command-line grant" (!r))
  return f

/-- The checks of a dropped file (task 28.14): `dropProg` with a file waiting and without one,
run and model compared; the monitor's grants and its file log. -/
def dropChecks (dir : System.FilePath) : IO Nat := do
  let dropPath := (dir / "dropped.pdf").toString
  let otherPath := (dir / "other.pdf").toString
  IO.FS.writeBinFile dropPath (docBytes ())
  IO.FS.writeBinFile otherPath (docBytes ())
  let prog := dropProg dropPath otherPath
  let buf ← IO.mkRef {}
  let b := backend "" "" buf dropPath
  let mut f ← compare "drop" {} b (oracle "" "" "" (some dropPath)) prog dropExpected
  f := f + (← check "drop: confirmed write landed"
    ((← IO.FS.readBinFile dropPath).data == "x".toUTF8.data))
  -- The grants and the log, without recording: the drop's own grant, then the confirmation's;
  -- the refused operations leave no entry.
  let ctx ← Run.Ctx.new b {}
  discard <| ctx.run prog
  let mon := (← ctx.state.get).mon
  f := f + (← check "drop: grants minted"
    (mon.grants == [⟨dropPath, .drop⟩, ⟨dropPath, .confirmed⟩]))
  f := f + (← check "drop: file log"
    (mon.log == [⟨.read, dropPath⟩, ⟨.query, dropPath⟩, ⟨.write, dropPath⟩]))
  -- No file waiting: nothing is minted, so nothing becomes readable or queryable.
  let noDrop : List String := ["read-before-drop refused", "no drop"]
  f := f + (← compare "no drop" {} (backend "" "" buf) (oracle "" "" "") prog noDrop)
  let ctx ← Run.Ctx.new Run.Backend.default {}
  let after : App (List String) := do
    let r ← prog
    return r ++ (← attempt "read" (discard <| perf (.readFile ⟨dropPath, .drop⟩ 1000 .inputBytes)))
      ++ (← attempt "query" (discard <| perf (.query .pathExists dropPath)))
  f := f + (← check "no drop: default backend"
    ((← ctx.run after) == noDrop ++ ["read refused", "query refused"]))
  let mon := (← ctx.state.get).mon
  f := f + (← check "no drop: nothing minted"
    (mon.grants.isEmpty && mon.metaPaths.isEmpty && mon.log.isEmpty))
  return f

/-- Tries to open `address`: `opened`, the opener's reason, or `refused` by the monitor. -/
def tryOpen (what address : String) : App (List String) :=
  App.tryCatch (do
    match ← perf (.openUri address) with
    | .ok () => pure [s!"{what} opened"]
    | .error why => pure [s!"{what} failed: {why}"]) fun _ => pure [s!"{what} refused"]

/-- The address the tests confirm. -/
def webUri : String := "https://example.org/a%20b?c=d&e='f'"

/-- An address whose dialog is cancelled. -/
def cancelledUri : String := "https://example.org/cancelled"

/-- An address whose dialog is answered with Copy. -/
def copiedUri : String := "https://example.org/copied"

/-- An address that the test opener fails to open. -/
def failingUri : String := "http://example.org/failing"

/-- Texts that must never be opened, whatever the dialog answers. -/
def notOpenable : List String :=
  ["", "file:///etc/passwd", "javascript:alert(1)", "mailto:a@example.org", "http://",
    "--new-window", "https://example.org/a b", "https://example.org/long…",
    "https://example.org/\"x"]

/-- **The program that opens web addresses** (task 28.17). -/
def uriProg : App (List String) := do
  let ask (address : String) : App Unit := discard <| perf (.askUri address)
  let mut out ← tryOpen "unconfirmed" webUri
  ask webUri
  out := out ++ (← tryOpen "other text" "https://example.org/")
  out := out ++ (← tryOpen "other case" "HTTPS://example.org/a%20b?c=d&e='f'")
  out := out ++ (← tryOpen "confirmed" webUri)
  out := out ++ (← tryOpen "second time" webUri)
  ask webUri
  ask webUri
  for what in ["twice 1", "twice 2", "twice 3"] do
    out := out ++ (← tryOpen what webUri)
  ask cancelledUri
  out := out ++ (← tryOpen "cancelled" cancelledUri)
  ask copiedUri
  out := out ++ (← tryOpen "copied" copiedUri)
  ask failingUri
  out := out ++ (← tryOpen "failing" failingUri)
  out := out ++ (← tryOpen "failing again" failingUri)
  for address in notOpenable do
    ask address
    out := out ++ (← tryOpen s!"[{address}]" address)
  return out

/-- What `uriProg` must answer. -/
def uriExpected : List String :=
  ["unconfirmed refused", "other text refused", "other case refused", "confirmed opened",
   "second time refused", "twice 1 opened", "twice 2 opened", "twice 3 refused",
   "cancelled refused", "copied refused", "failing failed: no opener", "failing again refused"] ++
  notOpenable.map fun address => s!"[{address}] refused"

/-- The dialog's answers in the tests: every address is confirmed, except two. -/
def uriAnswer (address : String) : UriAnswer :=
  if address == cancelledUri then .cancel
  else if address == copiedUri then .copy
  else .openInBrowser

/-- The test opener's answers. -/
def uriOpened (address : String) : Except String Unit :=
  if address == failingUri then .error "no opener" else .ok ()

/-- The checks of web addresses (task 28.17): run and model compared, and what reached the
dialog and the (recording) opener. -/
def uriChecks : IO Nat := do
  let buf ← IO.mkRef {}
  let asked ← IO.mkRef ([] : List (String × Bool))
  let opened ← IO.mkRef ([] : List String)
  let b : Run.Backend := { backend "" "" buf with
    askUri := fun address canOpen => do
      asked.modify (· ++ [(address, canOpen)])
      return uriAnswer address
    openUri := fun address => do
      opened.modify (· ++ [address])
      return uriOpened address }
  let o := oracle "" "" "" none uriAnswer uriOpened
  let mut f ← compare "uri" {} b o uriProg uriExpected
  let reached := [webUri, webUri, webUri, failingUri]
  f := f + (← check "uri: the opener gets exactly the confirmed texts" ((← opened.get) == reached))
  f := f + (← check "uri: the dialog may offer opening only for web addresses"
    ((← asked.get) == [webUri, webUri, webUri, cancelledUri, copiedUri, failingUri].map (·, true) ++
      notOpenable.map (·, false)))
  -- The same without recording: no file is touched and no grant is minted; the confirmations
  -- left over are those that no opening may use.
  opened.set []
  let ctx ← Run.Ctx.new b {}
  f := f + (← check "uri: result without recording" ((← ctx.run uriProg) == uriExpected))
  f := f + (← check "uri: openings without recording" ((← opened.get) == reached))
  let mon := (← ctx.state.get).mon
  f := f + (← check "uri: no file and no grant" (mon.log.isEmpty && mon.grants.isEmpty))
  f := f + (← check "uri: confirmations left over" (mon.uris == notOpenable))
  -- The default opener opens nothing and says so.
  let ctx ← Run.Ctx.new { askUri := fun _ _ => pure .openInBrowser } {}
  let r ← ctx.run (do discard <| perf (.askUri webUri); tryOpen "default" webUri)
  f := f + (← check s!"uri: default opener {r}"
    (r == ["default failed: this program does not open web addresses"]))
  return f

/-- A loop of `n` steps in `App` (a `for` over a range). -/
def countLoop (n : Nat) : App Nat := do
  let r ← perf (.newRef 0)
  for _ in [0:n] do
    perf (.modifyGetRef r fun x => ((), x + 1))
  perf (.getRef r)

/-- Interpreter-only checks: references, tasks, a long loop, nested handlers. -/
def runChecks : IO Nat := do
  let mut f := 0
  let ctx ← Run.Ctx.new Run.Backend.default {}
  f := f + (← check "long loop" ((← ctx.run (countLoop 100000)) == 100000))
  let forked : App Nat := do
    let t ← perf (.fork (App.lazy fun _ => (List.range 1000).foldl (· + ·) 0) true)
    match ← perf (.await t) with
    | .ok v => pure v
    | .error _ => pure 0
  f := f + (← check "fork/await" ((← ctx.run forked) == 499500))
  let nested : App String :=
    App.tryCatch (App.tryCatch (App.throw (IO.userError "inner")) fun e =>
        App.throw (IO.userError s!"outer({e})")) fun e => pure (toString e)
  f := f + (← check "nested handlers" ((← ctx.run nested) == "outer(inner)"))
  let fin : App (List String) := do
    let r ← perf (.newRef ([] : List String))
    try
      try
        discard <| perf (.readFile ⟨"/nonexistent", .cli⟩ 1 .inputBytes)
      finally
        perf (.modifyGetRef r fun l => ((), l ++ ["finally"]))
    catch _ => perf (.modifyGetRef r fun l => ((), l ++ ["caught"]))
    perf (.getRef r)
  f := f + (← check "try/finally" ((← ctx.run fin) == ["finally", "caught"]))
  f := f + (← check "one refusal counted" ((← ctx.state.get).mon.refusals == 1))
  f := f + (← check "nothing recorded without record" ((← ctx.state.get).trace.isEmpty))
  return f

/-- `Op.filesTouched` in a run with and without recording (task 17.8): after an open dialog,
a read and a query it returns exactly the monitor's log so far (the read and the query), a
second call returns the same log, and the panel renders one row per entry. -/
def filesTouchedChecks (dir : System.FilePath) : IO Nat := do
  let openPath := (dir / "ft.pdf").toString
  IO.FS.writeBinFile openPath (docBytes ())
  let prog : App (List FileEntry × List FileEntry) := do
    let some g ← perf (.askOpen { title := "Open PDF" }) | return ([], [])
    discard <| perf (.readFile g 1000 .inputBytes)
    discard <| perf (.query .pathExists g.path)
    let a ← perf .filesTouched
    let b ← perf .filesTouched
    return (a, b)
  let mut f := 0
  for record in [false, true] do
    let buf ← IO.mkRef {}
    let ctx ← Run.Ctx.new (backend openPath "" buf) {} record
    let (a, b) ← ctx.run prog
    let log := (← ctx.state.get).mon.log
    f := f + (← check s!"filesTouched (record {record}): the log so far"
      (a == [⟨.read, openPath⟩, ⟨.query, openPath⟩]))
    f := f + (← check s!"filesTouched (record {record}): unchanged" (b == a && log == a))
    f := f + (← check s!"filesTouched (record {record}): one panel row per entry"
      ((App.Menu.panelRows a).length == a.length &&
        (App.Menu.panelRows a).all (·.endsWith openPath)))
  -- The model agrees: the call is passive and leaves the log alone.
  let o : Oracle := { answer := fun {β} (op : Op β) => match op with
    | .askOpen _ => .ok (some ⟨openPath, .openDialog⟩)
    | .readFile .. => .ok (.ok (docBytes ()))
    | .query .pathExists _ => .ok true
    | .filesTouched => .ok []
    | _ => .error (IO.userError "oracle: no answer") }
  let (m, tr, _) := simulate o 10000 (Monitor.init {}) [] (.run prog .done)
  f := f + (← check "filesTouched: model log" (m.log == [⟨.read, openPath⟩, ⟨.query, openPath⟩]
    && m.log == tr.flatMap Event.files && m.refusals == 0))
  return f

/-! ## The two window toolkits (task 30.7a) -/

/-- The configuration of the lean-gtk viewer. -/
def gtkConfig : MonitorConfig := { toolkit := .leanGtk }

/-- Every operation of Tcl/Tk, each tried once. -/
def tkOps : App (List String) := do
  let mut out : List String := []
  out := out ++ (← attempt "uiInit" (perf .uiInit))
  out := out ++ (← attempt "tcl" (discard <| perf (.tcl ["set", "x", "1"])))
  out := out ++ (← attempt "tclScript" (discard <| perf (.tclScript "set x 1")))
  out := out ++ (← attempt "photoPut" (perf (.photoPut "i" 1 1 ⟨#[0, 0, 0, 0]⟩)))
  out := out ++ (← attempt "uiSetHandler" (perf (.uiSetHandler fun _ => pure ())))
  out := out ++ (← attempt "uiMainLoop" (perf .uiMainLoop))
  out := out ++ (← attempt "uiQuit" (perf .uiQuit))
  out := out ++ (← attempt "askOpen" (discard <| perf (.askOpen { title := "Open" })))
  out := out ++ (← attempt "askSave" (discard <| perf (.askSave { title := "Save" })))
  out := out ++ (← attempt "takeDrop" (discard <| perf .takeDrop))
  out := out ++ (← attempt "askChoice" (discard <| perf (.askChoice overwriteSpec none)))
  out := out ++ (← attempt "askUri" (discard <| perf (.askUri "https://example.org/")))
  return out

/-- Every operation of the lean-gtk viewer's window, each tried once (`window` with one call of each
platform and those that open a window); `d` stands for the connection when none was opened. -/
def displayOps (home : String) (d : DisplayId) : App (List String) := do
  let mut out : List String := []
  out := out ++ (← attempt "getEnv DISPLAY" (discard <| perf (.getEnv .display)))
  discard <| perf (.getEnv .home)
  out := out ++ (← attempt "chooserBegin" (perf (.chooserBegin false home)))
  out := out ++ (← attempt "chooserEnd" (perf .chooserEnd))
  out := out ++ (← attempt "connect" (discard <| perf (.displayConnect 0)))
  out := out ++ (← attempt "read" (discard <| perf (.displayRead d 10)))
  out := out ++ (← attempt "write" (discard <| perf (.displayWrite d "x".toUTF8 0)))
  out := out ++ (← attempt "wait" (discard <| perf (.displayWait d false (some 1))))
  out := out ++ (← attempt "reserve" (discard <| perf (.displayReserve 4)))
  out := out ++ (← attempt "fill" (perf (.displayFill ⟨0⟩ 0 "x".toUTF8)))
  out := out ++ (← attempt "attach" (discard <| perf (.displayAttach d ⟨0⟩ "x".toUTF8)))
  out := out ++ (← attempt "close" (perf (.displayClose d)))
  out := out ++ (← attempt "macOpen" (perf (.window (.macOpen 1 1 "t"))))
  out := out ++ (← attempt "macConfigure" (perf (.window (.macConfigure "t" 1 1 2 2))))
  out := out ++ (← attempt "winOpen" (perf (.window (.winOpen 1 1 "t"))))
  out := out ++ (← attempt "winDialog" (perf (.window (.winDialog 1 0 "t" "*.pdf" "pdf" 0))))
  return out

/-- Every operation of task 30.7b, each tried once in an order in which the lean-gtk configuration
allows it; `folder` has the file `a.pdf`, which the command line names. -/
def answerOps (folder : String) : App (List String) := do
  let a := folder ++ "/a.pdf"
  discard <| perf (.cliGrant a false)
  let mut out : List String := []
  let list : App Unit := discard <| perf (.listDir folder)
  out := out ++ (← attempt "startupAuthority" (discard <| perf (.startupAuthority 0)))
  discard <| attempt "" (perf (.chooserBegin false folder))
  out := out ++ (← attempt "listDir" list)
  out := out ++ (← attempt "opened" (perf (.windowAnswer (.opened a))))
  discard <| attempt "" (do perf (.chooserBegin true folder); list)
  out := out ++ (← attempt "saved" (perf (.windowAnswer (.saved (folder ++ "/new.pdf")))))
  discard <| attempt "" (discard <| perf (.displayConnect 0))
  out := out ++ (← attempt "dropped" (perf (.windowAnswer (.dropped "/x.pdf"))))
  out := out ++ (← attempt "overwrite" (perf (.windowAnswer (.overwrite ⟨a, .cli⟩))))
  out := out ++ (← attempt "link" (perf (.windowAnswer (.link "https://example.org/"))))
  out := out ++ (← attempt "macTransfer"
    (discard <| perf (.window (.macTransfer 6 1 0 .empty 1000))))
  out := out ++ (← attempt "macFiles" (discard <| perf (.window (.macFiles 1 1000))))
  out := out ++ (← attempt "winChosen" (discard <| perf (.window .winChosen)))
  out := out ++ (← attempt "winFiles" (discard <| perf (.window (.winFiles 1))))
  return out

/-- The names of `answerOps`, in order. -/
def answerNames : List String :=
  ["startupAuthority", "listDir", "opened", "saved", "dropped", "overwrite", "link", "macTransfer",
   "macFiles", "winChosen", "winFiles"]

/-- The names of `tkOps`, in order. -/
def tkNames : List String :=
  ["uiInit", "tcl", "tclScript", "photoPut", "uiSetHandler", "uiMainLoop", "uiQuit", "askOpen",
   "askSave", "takeDrop", "askChoice", "askUri"]

/-- The names of `displayOps`, in order. -/
def displayNames : List String :=
  ["getEnv DISPLAY", "chooserBegin", "chooserEnd", "connect", "read", "write", "wait", "reserve",
   "fill", "attach", "close", "macOpen", "macConfigure", "winOpen", "winDialog"]

/-- The connection that the test display opens. -/
def testDisplay : DisplayId := ⟨7⟩

/-- **The rules within the lean-gtk configuration**: connections, the chooser's first folder, the end
of the startup phase, and no file through any of it. -/
def gtkRulesProg (home : String) : App (List String) := do
  let mut out : List String := []
  let fonts : App Unit := discard <| perf (.startupFonts { noSubst := true })
  let start (path : String) : App Unit := perf (.chooserBegin true path)
  out := out ++ (← attempt "read before connect" (discard <| perf (.displayRead testDisplay 10)))
  out := out ++ (← attempt "chooser before HOME" (start home))
  discard <| perf (.getEnv .home)
  out := out ++ (← attempt "chooser at HOME" (start home))
  out := out ++ (← attempt "chooser elsewhere" (start "/etc"))
  out := out ++ (← attempt "chooser below HOME" (start (home ++ "/x")))
  let g ← perf (.cliGrant "/d/a.pdf" false)
  out := out ++ (← attempt "chooser at a granted file's folder" (start (parentOf g.path)))
  out := out ++ (← attempt "fonts before connect" fonts)
  let d ← perf (.displayConnect 0)
  out := out ++ (← attempt "fonts after connect" fonts)
  out := out ++ (← attempt "read" (discard <| perf (.displayRead d 10)))
  out := out ++ (← attempt "other connection" (discard <| perf (.displayRead ⟨d.id + 1⟩ 10)))
  out := out ++ (← attempt "other connection's write"
    (discard <| perf (.displayWrite ⟨d.id + 1⟩ "x".toUTF8 0)))
  out := out ++ (← attempt "file of the chooser's folder"
    (discard <| perf (.readFile ⟨home ++ "/a.pdf", .openDialog⟩ 10 .inputBytes)))
  out := out ++ (← attempt "HOME itself" (discard <| perf (.query .isDir home)))
  return out

/-- What `gtkRulesProg` must answer. -/
def gtkRulesExpected : List String :=
  ["read before connect refused", "chooser before HOME refused", "chooser at HOME ok",
   "chooser elsewhere refused", "chooser below HOME refused",
   "chooser at a granted file's folder ok", "fonts before connect ok", "fonts after connect refused",
   "read ok", "other connection refused", "other connection's write refused",
   "file of the chooser's folder refused", "HOME itself refused"]

/-- What the native window of the tests answers: panels and drops with files of `folder`, and nothing
from the calls that only open something. -/
def testWindow (folder : String) : (c : WindowCall) → Except IO.Error c.Result
  | .macOpen .. | .macConfigure .. | .winOpen .. | .winDialog .. => .ok ()
  | .macTransfer _ serial .. => .ok ⟨"r".toUTF8, some (folder ++ "/mac.pdf"), serial == 2⟩
  | .macFiles serial _ => .ok ⟨"r".toUTF8, if serial == 1 then [folder ++ "/d1.pdf"] else [],
      if serial == 2 then [folder ++ "/d2.pdf", folder ++ "/c.pdf"] else []⟩
  | .winChosen => .ok (some ⟨"r".toUTF8, some (folder ++ "/win.pdf"), true⟩)
  | .winFiles serial =>
    .ok (if serial == 1 then some ⟨"r".toUTF8, [folder ++ "/d1.pdf", folder ++ "/d2.pdf"], []⟩ else none)
  | _ => .error (IO.userError "test window: no answer")

/-- The X credentials of the tests. -/
def testAuthority : Authority := ⟨some "/h/.Xauthority", "MIT-MAGIC-COOKIE-1".toUTF8, "0123".toUTF8⟩

/-- A backend with a display that takes everything, and native windows as `testWindow`. -/
def displayBackend (buf : IO.Ref IO.FS.Stream.Buffer) (folder : String := "/d") : Run.Backend :=
  { backend "/d/open.pdf" "/d/save.pdf" buf with
    uiInit := pure (), photoPut := fun _ _ _ _ => pure (), mainLoop := pure (), quit := pure ()
    askUri := fun _ _ => pure .cancel
    displayConnect := fun _ => pure testDisplay
    displayRead := fun _ _ => pure none
    displayWrite := fun _ bytes _ => pure bytes.size
    displayWait := fun _ _ _ => pure ⟨false, false, false, false, false⟩
    displayClose := fun _ => pure ()
    displayReserve := fun _ => pure ⟨0⟩
    displayFill := fun _ _ _ => pure ()
    displayAttach := fun _ _ packet => pure packet.size
    startupAuthority := fun _ => pure testAuthority
    openUri := fun _ => return .ok ()
    window := fun c => match testWindow folder c with
      | .ok r => pure r
      | .error e => throw e }

/-- The model's oracle for `displayBackend`; `env` answers `getEnv`, `list` the listings. -/
def displayOracle (env : EnvKey → Option String) (folder : String := "/d")
    (list : String → Option (List DirEntry) := fun _ => none) : Oracle where
  answer := fun {β} (o : Op β) => match o with
    | .getEnv k => .ok (env k)
    | .displayConnect _ => .ok testDisplay
    | .displayRead .. => .ok none
    | .displayWrite _ bytes _ => .ok bytes.size
    | .displayWait .. => .ok ⟨false, false, false, false, false⟩
    | .displayReserve _ => .ok ⟨0⟩
    | .displayAttach _ _ packet => .ok packet.size
    | .displayClose _ | .displayFill .. | .chooserBegin .. | .chooserEnd | .windowAnswer _ => .ok ()
    | .window c => testWindow folder c
    | .startupAuthority _ => .ok testAuthority
    | .listDir p => .ok (list p)
    | .uiInit | .photoPut .. | .uiMainLoop | .uiQuit => .ok ()
    | o => (oracle "/d/open.pdf" "/d/save.pdf" "").answer o

/-- The checks of the two toolkits: each configuration refuses the other's operations, the rules of
the lean-gtk one, and a backend without a display. Run and model compared. -/
def toolkitChecks : IO Nat := do
  let buf ← IO.mkRef {}
  let b := displayBackend buf
  let some home ← IO.getEnv "HOME" | check "toolkit: HOME is set" false
  let display ← IO.getEnv "DISPLAY"
  let o := displayOracle fun
    | .home => some home
    | .display => display
    | _ => none
  let all (names : List String) (answer : String) := names.map (s!"{·} {answer}")
  let mut f := 0
  -- The Tk viewer's, the worker's and the inspector's configurations.
  for (name, cfg) in [("tk", ({} : MonitorConfig)), ("inspector", { cliOutputs := true })] do
    f := f + (← compare s!"{name}: display operations" cfg b o (displayOps home testDisplay)
      (all displayNames "refused"))
  f := f + (← compare "tk: Tk operations" {} b o tkOps (all tkNames "ok"))
  -- The lean-gtk viewer's.
  f := f + (← compare "gtk: display operations" gtkConfig b o (displayOps home testDisplay)
    (all displayNames "ok"))
  f := f + (← compare "gtk: Tk operations" gtkConfig b o tkOps (all tkNames "refused"))
  f := f + (← compare "gtk: rules" { gtkConfig with args := ["/d/a.pdf"] } b o (gtkRulesProg home)
    gtkRulesExpected)
  -- What the monitor remembers, without recording.
  let ctx ← Run.Ctx.new b gtkConfig
  discard <| ctx.run (do
    discard <| perf (.getEnv .home)
    perf (.chooserBegin true home)
    discard <| perf (.displayConnect 0))
  let mon := (← ctx.state.get).mon
  f := f + (← check "gtk: monitor state" (mon.homes == [home] && mon.displays == [testDisplay] &&
    mon.chooser == some { save := true, folders := [home] } && !mon.startup))
  f := f + (← check "gtk: no grant and no file" (mon.grants.isEmpty && mon.log.isEmpty))
  discard <| ctx.run (perf .chooserEnd)
  f := f + (← check "gtk: chooser closed" ((← ctx.state.get).mon.chooser == none))
  -- An executable without a display: allowed by the monitor, but there is nothing to call.
  let ctx ← Run.Ctx.new Run.Backend.default gtkConfig
  let says (p : App Unit) : App String :=
    App.tryCatch (do p; pure "ok") fun e => pure (toString e)
  let r ← ctx.run (do
    return [← says (discard <| perf (.displayConnect 0)), ← says (perf (.window .macClose))])
  f := f + (← check s!"default backend has no display {r}"
    (r == ["a display connection is not available in this executable",
      "a native window is not available in this executable"] &&
      (← ctx.state.get).mon.refusals == 0))
  return f

/-- **`Op.resolve` rings after the promise has its value** (`Backend.ring`, task 30.28), also for a task that is made from it
as `Worker.ClientApp.Session.submit` does; and a ring that fails changes nothing. -/
def ringChecks : IO Nat := do
  let looked ← IO.mkRef (0, 0)
  let waiting ← IO.mkRef (none : Option (Task Nat))
  let backend : Run.Backend := { ring := do
    let some t ← waiting.get | throw (IO.userError "no bell")
    let there ← IO.hasFinished t
    looked.modify fun (n, m) => (n + 1, if there then m + 1 else m) }
  let ctx ← Run.Ctx.new backend gtkConfig
  let good ← ctx.run do
    let p ← perf (.newPromise (α := Nat))
    perf (.resolve p 7)
    return (← perf (.await (p.resultD 0))) == 7
  for i in [0:2000] do
    let p : IO.Promise Nat ← IO.Promise.new
    waiting.set (some (p.resultD 0))
    -- Half of them from a thread of their own, as in the viewer.
    if i % 2 == 0 then ctx.run (perf (.resolve p i))
    else discard <| IO.wait (← ctx.run (perf (.fork (perf (.resolve p i)) (dedicated := true))))
  return (← check "ring: a failing one changes nothing" good) +
    (← check s!"ring: after the value, each time: {← looked.get}" ((← looked.get) == (2000, 2000)))

/-! ## Files and addresses of the lean-gtk viewer (task 30.7b) -/

/-- **The rules for files and addresses in the lean-gtk configuration.** `top/t` has `a.pdf` (named on
the command line), `c.pdf`, `sub/b.pdf` and the files of `testWindow`. -/
def gtkFilesProg (top : String) : App (List String) := do
  let t := top ++ "/t"
  let a := t ++ "/a.pdf"
  let b := t ++ "/sub/b.pdf"
  let c := t ++ "/c.pdf"
  let mut out : List String := []
  let list (p : String) : App Unit := discard <| perf (.listDir p)
  let say (w : WindowAnswer) : App Unit := perf (.windowAnswer w)
  let read (p : String) (s : Source) : App Unit := discard <| perf (.readFile ⟨p, s⟩ 1000 .inputBytes)
  let write (p : String) (s : Source) : App Unit :=
    perf (.writeFileAtomic ⟨p, s⟩ "x".toUTF8 false false)
  discard <| perf (.cliGrant a false)
  -- An open chooser.
  out := out ++ (← attempt "list, no chooser" (list t))
  out := out ++ (← attempt "opened, no chooser" (say (.opened a)))
  perf (.chooserBegin false t)
  out := out ++ (← attempt "opened, not listed yet" (say (.opened c)))
  out := out ++ (← attempt "list elsewhere" (list "/etc"))
  out := out ++ (← attempt "list a folder not seen" (list (t ++ "/sub")))
  out := out ++ (← attempt "list a name that only begins alike" (list (top ++ "/tt")))
  out := out ++ (← attempt "list" (list t))
  out := out ++ (← attempt "list a folder seen" (list (t ++ "/sub")))
  out := out ++ (← attempt "list above" (list top))
  out := out ++ (← attempt "list what cannot be read" (list (t ++ "/sub/locked")))
  out := out ++ (← attempt "read, only listed" (read c .openDialog))
  out := out ++ (← attempt "query, only listed" (discard <| perf (.query .pathExists c)))
  out := out ++ (← attempt "opened, no such file" (say (.opened (t ++ "/none.pdf"))))
  out := out ++ (← attempt "opened, a folder" (say (.opened (t ++ "/sub"))))
  out := out ++ (← attempt "saved in an open chooser" (say (.saved c)))
  out := out ++ (← attempt "opened" (say (.opened b)))
  out := out ++ (← attempt "read" (read b .openDialog))
  out := out ++ (← attempt "write, not confirmed" (write b .confirmed))
  out := out ++ (← attempt "opened twice" (say (.opened c)))
  out := out ++ (← attempt "list after the answer" (list t))
  -- The question about overwriting.
  out := out ++ (← attempt "overwrite, no grant" (say (.overwrite ⟨c, .openDialog⟩)))
  out := out ++ (← attempt "overwrite" (say (.overwrite ⟨b, .openDialog⟩)))
  out := out ++ (← attempt "write, confirmed" (write b .confirmed))
  -- A save chooser.
  perf (.chooserBegin true t)
  out := out ++ (← attempt "saved, not listed yet" (say (.saved (t ++ "/new.pdf"))))
  list t
  out := out ++ (← attempt "opened in a save chooser" (say (.opened c)))
  out := out ++ (← attempt "saved elsewhere" (say (.saved "/etc/new.pdf")))
  out := out ++ (← attempt "saved in a folder not listed" (say (.saved (t ++ "/sub/new.pdf"))))
  out := out ++ (← attempt "saved above by dots" (say (.saved (t ++ "/.."))))
  out := out ++ (← attempt "saved" (say (.saved (t ++ "/new.pdf"))))
  out := out ++ (← attempt "write the saved file" (write (t ++ "/new.pdf") .saveDialog))
  perf (.chooserBegin false t)
  perf .chooserEnd
  out := out ++ (← attempt "list after the end" (list t))
  -- The X authority file, the display, a dropped file.
  out := out ++ (← attempt "dropped, no display" (say (.dropped c)))
  out := out ++ (← attempt "authority" (discard <| perf (.startupAuthority 0)))
  discard <| perf (.displayConnect 0)
  out := out ++ (← attempt "authority after connect" (discard <| perf (.startupAuthority 0)))
  out := out ++ (← attempt "dropped, no full path" (say (.dropped "c.pdf")))
  out := out ++ (← attempt "dropped" (say (.dropped c)))
  out := out ++ (← attempt "read the dropped file" (read c .drop))
  out := out ++ (← attempt "write the dropped file" (write c .drop))
  -- Web addresses.
  out := out ++ (← tryOpen "not confirmed" webUri)
  out := out ++ (← attempt "link, not an address" (say (.link "file:///etc/passwd")))
  out := out ++ (← attempt "link" (say (.link webUri)))
  out := out ++ (← tryOpen "another address" "https://example.org/")
  out := out ++ (← tryOpen "confirmed" webUri)
  out := out ++ (← tryOpen "second time" webUri)
  -- Native panels and drops: only what a poll (6) returned, and only as what it was.
  discard <| perf (.window (.macTransfer 3 1 0 .empty 1000))
  out := out ++ (← attempt "macOS, panel shown" (read (t ++ "/mac.pdf") .openDialog))
  discard <| perf (.window (.macTransfer 6 1 0 .empty 1000))
  out := out ++ (← attempt "macOS, opened" (read (t ++ "/mac.pdf") .openDialog))
  out := out ++ (← attempt "macOS, opened and written" (write (t ++ "/mac.pdf") .saveDialog))
  discard <| perf (.window (.macTransfer 6 2 0 .empty 1000))
  out := out ++ (← attempt "macOS, saved" (write (t ++ "/mac.pdf") .saveDialog))
  discard <| perf (.window (.macFiles 9 1000))
  out := out ++ (← attempt "macOS, files that were not dropped" (read (t ++ "/d1.pdf") .drop))
  discard <| perf (.window (.macFiles 1 1000))
  out := out ++ (← attempt "macOS, dropped" (read (t ++ "/d1.pdf") .drop))
  out := out ++ (← attempt "macOS, dropped and written" (write (t ++ "/d1.pdf") .drop))
  out := out ++ (← attempt "macOS, not handed to the viewer" (read (t ++ "/d2.pdf") .handed))
  discard <| perf (.window (.macFiles 2 1000))
  out := out ++ (← attempt "macOS, handed" (read (t ++ "/d2.pdf") .handed))
  out := out ++ (← attempt "macOS, handed beside it" (read (t ++ "/c.pdf") .handed))
  out := out ++ (← attempt "macOS, handed, not dropped" (read (t ++ "/d2.pdf") .drop))
  out := out ++ (← attempt "macOS, handed and written" (write (t ++ "/d2.pdf") .handed))
  out := out ++ (← attempt "Windows, before the answer" (write (t ++ "/win.pdf") .saveDialog))
  discard <| perf (.window .winChosen)
  out := out ++ (← attempt "Windows, saved" (write (t ++ "/win.pdf") .saveDialog))
  discard <| perf (.window (.winFiles 9))
  out := out ++ (← attempt "Windows, no drop" (read (t ++ "/d2.pdf") .drop))
  discard <| perf (.window (.winFiles 1))
  out := out ++ (← attempt "Windows, dropped" (read (t ++ "/d2.pdf") .drop))
  out := out ++ (← attempt "Windows, dropped and written" (write (t ++ "/d2.pdf") .drop))
  return out

/-- What `gtkFilesProg` must answer. -/
def gtkFilesExpected : List String :=
  ["list, no chooser refused", "opened, no chooser refused", "opened, not listed yet refused",
   "list elsewhere refused", "list a folder not seen refused",
   "list a name that only begins alike refused", "list ok", "list a folder seen ok", "list above ok",
   "list what cannot be read refused", "read, only listed refused", "query, only listed refused",
   "opened, no such file refused", "opened, a folder refused", "saved in an open chooser refused",
   "opened ok", "read ok", "write, not confirmed refused", "opened twice refused",
   "list after the answer refused", "overwrite, no grant refused", "overwrite ok",
   "write, confirmed ok", "saved, not listed yet refused", "opened in a save chooser refused",
   "saved elsewhere refused", "saved in a folder not listed refused", "saved above by dots refused",
   "saved ok", "write the saved file ok", "list after the end refused", "dropped, no display refused",
   "authority ok", "authority after connect refused", "dropped, no full path refused", "dropped ok",
   "read the dropped file ok", "write the dropped file refused", "not confirmed refused",
   "link, not an address refused", "link ok", "another address refused", "confirmed opened",
   "second time refused", "macOS, panel shown refused", "macOS, opened ok",
   "macOS, opened and written refused", "macOS, saved ok", "macOS, files that were not dropped refused",
   "macOS, dropped ok", "macOS, dropped and written refused", "macOS, not handed to the viewer refused",
   "macOS, handed ok", "macOS, handed beside it ok", "macOS, handed, not dropped refused",
   "macOS, handed and written refused", "Windows, before the answer refused",
   "Windows, saved ok", "Windows, no drop refused", "Windows, dropped ok",
   "Windows, dropped and written refused"]

/-- The same on this system. The answer `.dropped` belongs to the X11 display, where a full path begins with `/`:
on Windows, whose own drops come by `winFiles`, the path `C:/…` is refused. -/
def gtkFilesHere : List String :=
  if System.Platform.isWindows then gtkFilesExpected.map fun s =>
    if s == "dropped ok" then "dropped refused"
    else if s == "read the dropped file ok" then "read the dropped file refused" else s
  else gtkFilesExpected

/-- The checks of task 30.7b: run and model compared under the three configurations, the file log, and
the interpreter's own listing. -/
def gtkFilesChecks (dir : System.FilePath) : IO Nat := do
  let top := (dir / "gtk").toString
  let t := top ++ "/t"
  IO.FS.createDirAll (t ++ "/sub")
  IO.FS.createDirAll (top ++ "/tt")
  for name in ["a.pdf", "c.pdf", "sub/b.pdf", "mac.pdf", "d1.pdf", "d2.pdf"] do
    IO.FS.writeBinFile (t ++ "/" ++ name) (docBytes ())
  let mut f := 0
  -- The listing itself: names without the folder, folders marked, a missing folder.
  let some shown ← Run.listFolder t | check "listing: the folder can be read" false
  let sorted := (shown.map fun e => (e.name, e.isDir)).mergeSort fun a b => a.1 ≤ b.1
  f := f + (← check s!"listing {sorted}" (sorted ==
    [("a.pdf", false), ("c.pdf", false), ("d1.pdf", false), ("d2.pdf", false), ("mac.pdf", false),
     ("sub", true)]))
  f := f + (← check "listing: no such folder" ((← Run.listFolder (t ++ "/none")) == none))
  f := f + (← check "listing: a file" ((← Run.listFolder (t ++ "/a.pdf")) == none))
  let buf ← IO.mkRef {}
  let b := displayBackend buf t
  let cfg : MonitorConfig := { gtkConfig with args := [t ++ "/a.pdf"] }
  -- The files that the first run writes are there for both sides of the second one.
  let look : IO (List (String × Option (List DirEntry))) :=
    [top, t, t ++ "/sub"].mapM fun p => return (p, ← Run.listFolder p)
  let model (known : List (String × Option (List DirEntry))) : Oracle :=
    displayOracle (fun _ => none) t fun p => (known.lookup p).join
  let all (answer : String) := answerNames.map (s!"{·} {answer}")
  for (name, c) in [("tk", { args := cfg.args }), ("inspector", { args := cfg.args, cliOutputs := true })] do
    f := f + (← compare s!"{name}: files and addresses" c b (model (← look)) (answerOps t) (all "refused"))
  f := f + (← compare "gtk: files and addresses" cfg b (model (← look)) (answerOps t) (all "ok"))
  IO.FS.writeBinFile (t ++ "/new.pdf") "x".toUTF8
  IO.FS.writeBinFile (t ++ "/win.pdf") "x".toUTF8
  f := f + (← compare "gtk: file rules" cfg b (model (← look)) (gtkFilesProg top) gtkFilesHere)
  -- What the log says of a listing and of the start-up read, and that a file is granted once.
  let ctx ← Run.Ctx.new b cfg
  discard <| ctx.run (do
    discard <| perf (.startupAuthority 0)
    discard <| perf (.cliGrant (t ++ "/a.pdf") false)
    perf (.chooserBegin false t)
    discard <| perf (.listDir t)
    perf (.windowAnswer (.opened (t ++ "/c.pdf"))))
  let mon := (← ctx.state.get).mon
  f := f + (← check "gtk: the log has the listing and the authority file"
    (mon.log == [⟨.authority, "/h/.Xauthority"⟩, ⟨.list, t⟩]))
  f := f + (← check "gtk: the grants, and the chooser is closed"
    (mon.grants == [⟨t ++ "/a.pdf", .cli⟩, ⟨t ++ "/c.pdf", .openDialog⟩] && mon.chooser == none))
  -- What macOS hands to the viewer: a grant for each file of the event, and no other.
  let ctx ← Run.Ctx.new b cfg
  discard <| ctx.run (do
    discard <| perf (.window (.macFiles 1 1000))
    discard <| perf (.window (.macFiles 2 1000))
    discard <| perf (.window (.macFiles 9 1000)))
  let mon := (← ctx.state.get).mon
  f := f + (← check "gtk: the grants of files handed to the viewer" (mon.log.isEmpty && mon.grants ==
    [⟨t ++ "/d1.pdf", .drop⟩, ⟨t ++ "/d2.pdf", .handed⟩, ⟨t ++ "/c.pdf", .handed⟩]))
  -- An executable without a display has no X authority file either.
  let ctx ← Run.Ctx.new Run.Backend.default gtkConfig
  let r ← ctx.run (App.tryCatch (do discard <| perf (.startupAuthority 0); pure "ok")
    fun e => pure (toString e))
  f := f + (← check s!"default backend has no authority {r}"
    (r == "an X authority file is not available in this executable"))
  return f

/-- A state in which every answer below is on offer, for the toolkit `t`. -/
def offering (t : Toolkit) : Monitor :=
  { Monitor.init { toolkit := t } with
    grants := [⟨"/d/a.pdf", .cli⟩], displays := [testDisplay]
    chooser := some { save := false, folders := ["/d"], listed := ["/d"], files := ["/d/b.pdf"] } }

/-- The verdicts on the operations of task 30.7b in the state `s`. -/
def verdicts (s : Monitor) : List Decision :=
  [Policy.check s (.startupAuthority 0), Policy.check s (.listDir "/d")] ++
  [.opened "/d/b.pdf", .dropped "/d/c.pdf", .overwrite ⟨"/d/a.pdf", .cli⟩,
    .link "https://example.org/"].map (Policy.check s <| .windowAnswer ·) ++
  [Policy.check s (.window (.macTransfer 6 1 0 .empty 9)), Policy.check s (.window .winChosen),
   Policy.check s (.window (.winFiles 1)), Policy.check s (.window (.macFiles 1 9))]

-- The shape of the pointer is a call of the window like the others, and gives no grant.
#guard Policy.check (Monitor.init {}) (.window (.winPointer 2)) == .refuse Policy.wrongToolkit &&
  (WindowCall.winPointer 2).mints () == []

-- So is the room on the screen.
#guard Policy.check (Monitor.init {}) (.window .winRoom) == .refuse Policy.wrongToolkit &&
  Policy.check (Monitor.init gtkConfig) (.window .winRoom) == .allow && WindowCall.winRoom.mints (1 : UInt64) == []

-- So is the date (task 30.47): an operation that the monitor always sees, for the lean-gtk viewer alone, and no clock.
#guard Policy.check (Monitor.init {}) .currentDate == .refuse Policy.wrongToolkit &&
  Policy.check (Monitor.init gtkConfig) .currentDate == .allow && !Op.passive .currentDate && Op.cap .currentDate == .date

-- The Tk configuration refuses them by the toolkit, even where everything else would allow them.
#guard verdicts (offering .leanGtk) == List.replicate 10 .allow &&
  verdicts (offering .tk) == List.replicate 10 (.refuse Policy.wrongToolkit)

-- The gate on its own: the words of the refusal come from the toolkit, whatever the state.
#guard Policy.check (Monitor.init {}) (.displayConnect 0) == .refuse Policy.wrongToolkit &&
  Policy.check (Monitor.init {}) (.getEnv .display) == .refuse Policy.wrongToolkit &&
  Policy.check (Monitor.init {}) (.window .macNow) == .refuse Policy.wrongToolkit &&
  Policy.check { Monitor.init {} with displays := [testDisplay] } (.displayRead testDisplay 1) ==
    .refuse Policy.wrongToolkit
#guard Policy.check (Monitor.init gtkConfig) (.displayConnect 0) == .allow &&
  Policy.check (Monitor.init gtkConfig) (.getEnv .display) == .allow &&
  Policy.check (Monitor.init gtkConfig) (.tcl ["set", "x", "1"]) == .refuse Policy.wrongToolkit &&
  Policy.check (Monitor.init gtkConfig) .uiInit == .refuse Policy.wrongToolkit

/-- An example for `App.reach_allOps` with tasks: the clock, and tasks that only read the clock. -/
def ClockTasks : OpPred := fun _ o => match o with
  | .monoNanos => True
  | .fork p _ => p.AllOps fun _ o => match o with
    | .monoNanos => True
    | _ => False
  | _ => False

/-- `ClockTasks` is closed although it admits `fork`. -/
theorem clockTasks_closed : ClockTasks.Closed := by
  intro β o h
  cases o <;> simp_all [ClockTasks, Op.spawned, Op.handlers, Thread.AllOps, Stack.AllOps]
  refine App.AllOps.mono (fun γ o ho => ?_) _ h
  cases o <;> simp_all [ClockTasks]

/-- Every event of a program that starts such a task, the task's own included, is one of them. -/
example (mc : MonitorConfig) (c : Effect.Config)
    (hr : App.Reach mc (App.op (.fork (App.op .monoNanos) true)) c) :
    ∀ e ∈ c.trace, e.OpSat ClockTasks :=
  (App.reach_allOps clockTasks_closed (by simp [App.AllOps, ClockTasks]) hr).2.2

/-- **What a system does in its own way** (`Backend.realPath`, `replace`, `home`; task 30.17b): the operations ask the
backend. When the finished file cannot take its place, the old one stays whole and the temporary one goes. -/
def systemChecks (dir : System.FilePath) : IO Nat := do
  let dir := dir / "system"
  IO.FS.createDirAll dir
  let (file, link) := ((dir / "held.pdf").toString, (dir / "other-name.pdf").toString)
  IO.FS.writeFile file "old"
  IO.FS.writeFile link "link"
  let asked ← IO.mkRef #[]
  let backend : Run.Backend := { Run.Backend.default with
    realPath := fun p => if p == link then pure file else throw (.userError "the system does not say")
    replace := fun tmp target => do
      asked.modify (·.push (target.toString, ← IO.FS.readFile tmp))
      throw (.userError "it is open in another program")
    home := pure (some "C:/Users/Ann")
    askChoice := fun spec => pure spec.grantKey }
  let ctx ← Run.Ctx.new backend { args := [file, link] }
  let write (path : String) : App (List String) := do
    let g ← perf (.cliGrant path false)
    discard <| perf (.askChoice overwriteSpec (some g))
    attempt "write" (perf (.writeFileAtomic ⟨g.path, .confirmed⟩ "new".toUTF8 true true))
  let (writes, names, home) ← ctx.run do
    let writes ← [link, file].mapM write
    let names ← [link, file].mapM fun p => attempt "name" (discard <| perf (.query .realPath p))
    return (writes, names, ← perf (.getEnv .home))
  let mut f := 0
  f := f + (← check s!"system: the home folder {home}" (home == some "C:/Users/Ann"))
  f := f + (← check s!"system: the names {names}" (names == [["name ok"], ["name refused"]]))
  f := f + (← check s!"system: the writes {writes}, {← asked.get}"
    (writes.all (· == ["write refused"]) && (← asked.get) == #[(file, "new"), (file, "new")]))
  f := f + (← check "system: the old bytes" ((← IO.FS.readFile file) == "old" && (← IO.FS.readFile link) == "link"))
  f := f + (← check "system: no temporary file" ((← dir.readDir).size == 2))
  return f

/-- The suite. -/
def run : IO Nat := do
  let dir ← IO.FS.createTempDir
  try
    return (← viewerChecks dir) + (← inspectorChecks dir) + (← runChecks) +
      (← filesTouchedChecks dir) + (← dropChecks dir) + (← uriChecks) +
      (← toolkitChecks) + (← ringChecks) + (← gtkFilesChecks dir) + (← systemChecks dir)
  finally
    try IO.FS.removeDirAll dir catch _ => pure ()

end LeanPdf.Tests.Effect
