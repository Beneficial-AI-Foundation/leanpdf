import LeanPdf.Shell.App.Smoke.Drop

/-!
# Viewer smoke driver: external links (task 28.18; issue #26)

No Plan.md section (an issue response, ledger Phase 28, Decision D28 (8)). Mode `links` of the test
executable (`LEANPDF_VIEWER_SMOKE_MODE=links`), run by `SRC/TOOLS/viewer-smoke.sh` and
`SRC/TOOLS/viewer-smoke-windows.sh`: clicks on links and on an outline item of a document made here,
the External link dialog, and what each way of leaving it does.

**No run opens a real address.** `viewer-test` replaces the opener of the shipped backend by
`standIn`, which starts the program named by `LEANPDF_SMOKE_OPENER`, or nothing. The stand-in adds
one line per call to `opened.txt` in the smoke folder: the number of its arguments and the first one.

Every check writes one line to `links.txt`: `ok NAME`, or `FAIL NAME: DETAIL`; `done` ends the file.
-/

namespace LeanPdf.Shell.App.Viewer.Smoke

open LeanPdf.Shell

/-- The program that stands in for the web browser; `none`: nothing is opened. Set from
`LEANPDF_SMOKE_OPENER` at the start of a smoke run. -/
initialize opener : IO.Ref (Option String) ← IO.mkRef none

/-- Hands `address` to the stand-in `opener`, through the function that starts `xdg-open` and `open`
in the shipped viewer. It waits up to 20 s, for slow machines; for an address with `opener-hangs`
only as long as the shipped viewer does. -/
def standIn (address : String) : IO (Except String Unit) := do
  match ← opener.get with
  | some prog =>
    let slow := (address.splitOn "opener-hangs").length > 1
    Run.Tk.runOpener prog #[address] (waitMs := if slow then Run.Tk.openerWaitMs else 20000)
  | none => return .error "the test program opens nothing without a stand-in"

/-- `viewer-test` as its own stand-in opener, for Windows, where a script cannot be started as a
program: called in a smoke run's environment with a web address as its one argument, it adds the
line to `opened.txt` and gives the exit code (3 for an address with `opener-fails`). -/
def actAsOpener (args : List String) : IO (Option UInt32) := do
  let [address] := args | return none
  if !Links.openable address then return none
  let some dir ← IO.getEnv "LEANPDF_VIEWER_SMOKE" | return none
  IO.FS.withFile ((dir : System.FilePath) / "opened.txt") .append fun h =>
    h.putStr s!"1 {address}\n"
  return some (if (address.splitOn "opener-fails").length > 1 then 3 else 0)

/-- A one-page PDF with one link per address, from the top down, and an outline item to the last. -/
def linksPdf (addresses : List String) : String := Id.run do
  let str (s : String) : String := "(" ++ String.ofList (s.toList.flatMap fun c =>
    if c == '(' || c == ')' || c == '\\' then ['\\', c] else [c]) ++ ")"
  let action (a : String) : String := s!"/A << /S /URI /URI {str a} >>"
  let refs := " ".intercalate ((List.range addresses.length).map fun i => s!"{i + 6} 0 R")
  let objs := [
    "<< /Type /Catalog /Pages 2 0 R /Outlines 4 0 R /PageMode /UseOutlines >>",
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
    s!"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Annots [{refs}] >>",
    "<< /Type /Outlines /First 5 0 R /Last 5 0 R /Count 1 >>",
    s!"<< /Title (Web page) /Parent 4 0 R {action (addresses.getLastD "")} >>"] ++
    (addresses.zipIdx.map fun (a, i) =>
      s!"<< /Type /Annot /Subtype /Link /Rect [72 {700 - 60 * i} 372 {740 - 60 * i}] {action a} >>")
  let mut out := "%PDF-1.7\n"
  let mut xref := s!"xref\n0 {objs.length + 1}\n0000000000 65535 f \n"
  for (o, i) in objs.zipIdx do
    let place := toString out.utf8ByteSize
    xref := xref ++ "".pushn '0' (10 - place.length) ++ place ++ " 00000 n \n"
    out := out ++ s!"{i + 1} 0 obj\n{o}\nendobj\n"
  let start := out.utf8ByteSize
  return out ++ xref ++
    s!"trailer\n<< /Size {objs.length + 1} /Root 1 0 R >>\nstartxref\n{start}\n%%EOF\n"

/-- The checks (see the module's text), on a document written into the smoke folder `dir`. -/
def smokeLinksChecks (st : IO.Ref State) (dir : String)
    (check : String → Bool → String → IO Unit) (same : String → String → String → IO Unit) :
    IO Unit := do
  let file (name : String) : System.FilePath := (dir : System.FilePath) / name
  let web := "https://example.org/a%20b?x=1&y=2;z=$HOME(c)%41'd[exit_7]*|<>"
  let quoted := "http://example.org/\"-new-window"
  let backslash := "http://good.example\\@bad.example/"
  let mid := "https://example.org/" ++ "".pushn 'm' 500 ++ "/end"
  let long := "https://example.org/" ++ "".pushn 'l' 5000 ++ "/end"
  IO.FS.writeFile (file "links.pdf") (linksPdf
    [web, "file:///etc/passwd", quoted, backslash, mid, long, "javascript:x(1)", web])
  openPath st (file "links.pdf").toString
  discard <| run ["set", "::leanpdf::autoConfirm", "0"]
  let has (w : String) : IO Bool := return (← run ["winfo", "exists", w]) == "1"
  let status : IO String := run [".status", "cget", "-text"]
  let shown : IO String := run [".uri.f.t", "get", "1.0", "end - 1 chars"]
  let opened : IO (List String) := do
    if !(← (file "opened.txt").pathExists) then return []
    return ((← IO.FS.readFile (file "opened.txt")).splitOn "\n").filter (!·.isEmpty)
  let press (b : String) : IO Unit := discard <| run [s!".uri.b.{b}", "invoke"]
  let key (w k : String) : IO Unit := do
    discard <| run ["focus", "-force", w]
    discard <| run ["event", "generate", w, s!"<Key-{k}>"]
  -- Starts something that shows the dialog and runs `act` in it; `act` must answer the dialog. One
  -- left without an answer is a failure and is cancelled, so that the run goes on.
  let asked (name : String) (start act : IO Unit) : IO Unit := do
    let ran ← IO.mkRef false
    setStatus "?"
    dialogAct.set <| some { win := ".uri", act := do
      ran.set true
      try act catch e =>
        check s!"{name}: no error" false (toString e)
        try press "cancel" catch _ => pure ()
      if (← run ["set", "::leanpdf::uriAnswer"]).isEmpty then
        check s!"{name}: the dialog was answered" false "still open"
        press "cancel" }
    discard <| run ["after", "50", "::leanpdf::emit smoke"]
    start
    dialogAct.set none
    let up ← has ".uri"
    check s!"{name}: the dialog was up, and is gone" ((← ran.get) && !up) ""
  -- Each click gets a later time than the one before: two on one place would be a double click.
  let time ← IO.mkRef 0
  let click (i : Nat) : IO Unit := do
    time.modify (· + 5000)
    let at' ← time.get
    let ls ← linksOf st 0
    let some l := ls[i]? | throw (IO.userError s!"no link {i}")
    let inWindow ← showPageBox st l.box
    if !inWindow then throw (IO.userError s!"link {i} is not in the window")
    let some (x, y) ← boxWindowPos st l.box | throw (IO.userError s!"link {i} has no place")
    sendEvent ".c" "<ButtonPress-1>" ["-x", x, "-y", y, "-time", toString at']
    sendEvent ".c" "<ButtonRelease-1>" ["-x", x, "-y", y, "-time", toString (at' + 100)]
  let nothing (name : String) : IO Unit := do same s!"{name}: nothing opened" s!"{← opened}" "[]"

  -- What the dialog shows for a web address, and every way out of it that opens nothing.
  asked "Cancel" (click 0) do
    same "web address: shown exactly" (← shown) web
    same "web address: the button" (← run [".uri.b.browse", "cget", "-text"]) "Open in Browser"
    same "web address: Cancel has the focus" (← run ["focus", "-lastfor", ".uri"]) ".uri.b.cancel"
    same "web address: Cancel is the default" (← run [".uri.b.cancel", "cget", "-default"]) "active"
    let msg ← run [".uri.msg", "cget", "-text"]
    check "web address: the warning" (["author", "web browser", "another program", "internet"].all
      fun w => (msg.splitOn w).length > 1) msg
    let more ← has ".uri.more"
    check "web address: no scroll bar" (!more &&
      (← run ["winfo", "manager", ".uri.f.s"]).isEmpty) ""
    press "cancel"
  same "Cancel: status" (← status) s!"external link not followed: {web}"
  nothing "Cancel"
  let quiet (name : String) (act : IO Unit) : IO Unit := do
    asked name (click 0) act
    same s!"{name}: status" (← status) s!"external link not followed: {web}"
    nothing name
  quiet "Return" (key ".uri.b.cancel" "Return")
  quiet "Return with the focus on Open in Browser" (key ".uri.b.browse" "Return")
  -- Tk on Windows has no KP_Enter: the keypad's Enter is Return there.
  if (← run ["tk", "windowingsystem"]) != "win32" then
    quiet "keypad Enter" (key ".uri.b.cancel" "KP_Enter")
  quiet "Escape" (key ".uri.b.cancel" "Escape")
  quiet "Escape in the text" (key ".uri.f.t" "Escape")
  quiet "closing the window" (discard <| Shim.eval "eval [wm protocol .uri WM_DELETE_WINDOW]")
  asked "Copy" (click 0) (press "copy")
  same "Copy: status" (← status) s!"copied the link address to the clipboard (not opened): {web}"
  same "Copy: the clipboard" (← clipGet) web
  nothing "Copy"

  -- Addresses that cannot be opened.
  for (i, a) in [(1, "file:///etc/passwd"), (2, quoted), (3, backslash), (6, "javascript:x(1)")] do
    asked a (click i) do
      same s!"{a}: shown exactly" (← shown) a
      let button ← has ".uri.b.browse"
      check s!"{a}: no button for the browser" (!button) ""
      let msg ← run [".uri.msg", "cget", "-text"]
      check s!"{a}: says so" ((msg.splitOn "can't be opened from here").length == 2) msg
      key ".uri.b.cancel" "Return"
    let direct ← Run.Tk.openWith standIn a
    same s!"{a}: the interpreter refuses it too" (match direct with | .ok () => "opened" | .error e => e)
      "it is not a web address that may be opened"
    nothing a

  -- Long addresses.
  let visible (i : String) : IO Bool := return !(← run [".uri.f.t", "dlineinfo", i]).isEmpty
  let last := "end - 2 chars"
  asked "500 characters" (click 4) do
    same "500 characters: shown exactly" (← shown) mid
    discard <| run ["update"]
    same "500 characters: all visible" (← run [".uri.f.t", "yview"]) "0.0 1.0"
    check "500 characters: the end is visible" (← visible last) ""
    press "cancel"
  asked "5000 characters" (click 5) do
    same "5000 characters: shown exactly" (← shown) long
    discard <| run ["update"]
    let view : IO String := run [".uri.f.t", "yview"]
    let atStart ← visible "1.0"
    let atEnd ← visible last
    check "5000 characters: opens at the start" (atStart && !atEnd) (← view)
    same "5000 characters: scroll bar" (← run ["winfo", "ismapped", ".uri.f.s"]) "1"
    same "5000 characters: hint" (← run [".uri.more", "cget", "-text"])
      s!"The address has {long.length} characters and does not fit here: scroll down to read all of it."
    for _ in [0:20] do key ".uri.b.cancel" "Next"
    check "5000 characters: Page Down reaches the end" (← visible last) (← view)
    key ".uri.b.cancel" "Home"
    check "5000 characters: Home goes back" (← visible "1.0") (← view)
    key ".uri.b.cancel" "End"
    check "5000 characters: End goes to the end" (← visible last) (← view)
    press "cancel"
  let r ← status
  check "5000 characters: short in the status" (r.length < 200 && r.endsWith "l…") r
  nothing "long addresses"

  -- Without a stand-in nothing is opened.
  let prog ← opener.get
  opener.set none
  asked "no stand-in" (click 0) (press "browse")
  same "no stand-in: status" (← status)
    "cannot open the address: the test program opens nothing without a stand-in"
  nothing "no stand-in"
  opener.set prog

  -- Open in Browser: the stand-in is called once, with exactly the text.
  asked "Open" (click 0) (press "browse")
  same "Open: status" (← status) s!"opened in the browser: {web}"
  same "Open: once, one argument, the exact text" s!"{← opened}" s!"[1 {web}]"
  asked "a second click asks again" (click 0) (press "cancel")
  same "a second click asks again: nothing more opened" s!"{(← opened).length}" "1"
  asked "Open with the space bar" (click 0) (key ".uri.b.browse" "space")
  same "Open with the space bar: opened" s!"{← opened}" s!"[1 {web}, 1 {web}]"
  asked "Open a long address" (click 5) (press "browse")
  same "Open a long address: whole" ((← opened)[2]?.getD "") s!"1 {long}"
  match ← olItemPos "o0" with
  | none => check "outline item: found" false ""
  | some (x, y) =>
    asked "outline item" (sendEvent ".ol.t" "<ButtonRelease-1>" ["-x", x, "-y", y]) do
      same "outline item: shown exactly" (← shown) web
      press "browse"
    same "outline item: opened" ((← opened)[3]?.getD "") s!"1 {web}"

  -- An opener that fails, is missing, or does not end soon.
  let name := (prog.bind (System.FilePath.fileName ·)).getD "?"
  let browse (what a : String) : IO Unit := asked what (confirmUri a) (press "browse")
  browse "failing opener" "https://example.org/opener-fails"
  same "failing opener: status" (← status)
    s!"cannot open the address: {name} reported an error (exit code 3)"
  same "failing opener: called" s!"{(← opened).length}" "5"
  opener.set (some (file "no such program").toString)
  browse "missing opener" web
  same "missing opener: status" (← status) "cannot open the address: no such program was not found"
  opener.set prog
  if (← run ["tk", "windowingsystem"]) != "win32" then
    -- The stand-in sleeps 6 s for this address. Each call adds its process id to `pids`.
    let t0 ← IO.monoMsNow
    browse "slow opener" "https://example.org/opener-hangs"
    let ms := (← IO.monoMsNow) - t0
    same "slow opener: status" (← status) "opened in the browser: https://example.org/opener-hangs"
    check s!"slow opener: the viewer goes on" (ms < 5000) s!"{ms} ms"
    let pids : IO (List String) :=
      return ((← IO.FS.readFile (file "pids")).splitOn "\n").filter (!·.isEmpty)
    let told ← pumpUntil (return (← pids).length == 6)
    let pids ← pids
    check "every opener told its process" told s!"{pids}"
    let left : IO String := return (← IO.Process.output
      { cmd := "ps", args := #["-o", "pid=,stat=", "-p", ",".intercalate pids] }).stdout
    check "the slow opener still runs" (!(← left).trimAscii.isEmpty) ""
    let gone ← pumpUntil (return (← left).trimAscii.isEmpty)
    check "no zombie is left" gone (← left)
    -- `xdg-open` is looked for in absolute folders only.
    let folder := file "programs"
    IO.FS.createDirAll folder
    IO.FS.writeFile (folder / "xdg-open") ""
    same "search for xdg-open" ((← Run.Tk.findProgram (some s!".:/nowhere:{folder}") "xdg-open").getD "")
      (folder / "xdg-open").toString
    same "xdg-open is missing" ((← Run.Tk.findProgram (some "/nowhere") "xdg-open").getD "none") "none"
  same "monitor refusals" s!"{← refusals}" "0"

/-- The step of the links run (`LEANPDF_VIEWER_SMOKE_MODE=links`): all checks in one. -/
def smokeLinks (st : IO.Ref State) (dir : String) : IO Unit := do
  if ← runDialogAct then return
  if (← st.get).smokeStep != 0 then return
  st.modify ({ · with smokeStep := 1 })
  let line (l : String) : IO Unit :=
    IO.FS.withFile ((dir : System.FilePath) / "links.txt") .append fun h => h.putStrLn l
  let check (name : String) (ok : Bool) (detail : String) : IO Unit :=
    line (if ok then s!"ok {name}" else s!"FAIL {name}: {detail.replace "\n" " | "}")
  let same (name got want : String) : IO Unit := check name (got == want) s!"'{got}', want '{want}'"
  discard <| run ["update"]
  smokeLinksChecks st dir check same
  line "done"
  discard <| run ["destroy", "."]

end LeanPdf.Shell.App.Viewer.Smoke
