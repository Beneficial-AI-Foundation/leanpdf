import SafePdf.Api
import SafePdf.Shell.Inspect
import SafePdf.Shell.Run

/-!
# The inspector over the effect layer (task 17.4c)

Plan.md §6 "Phase 17 — Capability theorems"; ledger Decisions "2026-12-10 (17.1)" §4–§5.

Runs the inspector's program `Inspect.main` through the interpreter, recording its trace, with
the inspector's monitor configuration (the command line, `cliOutputs`) and stdout/stderr in
buffers, and checks the grant flow:

* `summary` of a fixture: exit 0, **no refusal**, the file log is exactly the two metadata
  queries and the capped read of the command-line path, each after its `cliGrant`, and the
  view's text reaches stdout;
* `raster` (a view that needs fonts): the startup font read (`startupFonts`) comes before
  `endStartup`, which comes before the first file operation; no refusal;
* a missing input: exit 2, the error on stderr, no refusal;
* a trailing view name is tested with `pathExists` on its own command-line grant;
* the monitor refuses what the inspector never does: a write through a grant it did not mint,
  a writable grant of a path that is neither on the command line nor in an output variable,
  and a font read after startup.
-/

namespace SafePdf.Tests.InspectEffect

open SafePdf SafePdf.Shell SafePdf.Shell.Effect

/-- Reports a failed check; 1 on failure. -/
def check (what : String) (ok : Bool) : IO Nat := do
  if ok then return 0
  IO.println s!"  FAIL inspect-effect: {what}"
  return 1

/-- The fixture inspected. -/
def fixture : String := "SRC/TEST/fixtures-subst/subst.pdf"

/-- Runs `Inspect.main argv` (recording) with the inspector's monitor configuration; the exit
code, the final run state, stdout and stderr. -/
def runInspect (argv : List String) : IO (UInt32 × Run.RunState × String × String) := do
  let out ← IO.mkRef {}
  let err ← IO.mkRef {}
  let backend : Run.Backend :=
    { stdout := pure (IO.FS.Stream.ofBuffer out), stderr := pure (IO.FS.Stream.ofBuffer err) }
  let ctx ← Run.Ctx.new backend { args := argv, cliOutputs := true } (record := true)
  let code ← ctx.run (Inspect.main argv)
  let text (r : IO.Ref IO.FS.Stream.Buffer) : IO String := do
    return (String.fromUTF8? (← r.get).data).getD ""
  return (code, ← ctx.state.get, ← text out, ← text err)

/-- The index of the first trace label starting with `p` (the trace length when none). -/
def firstIdx (tr : Array String) (p : String) : Nat :=
  (tr.findIdx? (·.startsWith p)).getD tr.size

/-- The suite. -/
def run : IO Nat := do
  let mut f := 0
  -- summary
  let (code, st, out, _) ← runInspect ["--view", "summary", fixture]
  f := f + (← check "summary: exit 0" (code == 0))
  f := f + (← check s!"summary: no refusal ({st.mon.refusals})" (st.mon.refusals == 0))
  f := f + (← check s!"summary: file log {reprStr st.mon.log}"
    (st.mon.log == [⟨.query, fixture⟩, ⟨.query, fixture⟩, ⟨.read, fixture⟩]))
  f := f + (← check "summary: cliGrant before the first query"
    (firstIdx st.trace s!"issue cliGrant {fixture} false" < firstIdx st.trace "issue query"))
  f := f + (← check "summary: stdout" (out.startsWith s!"file:       {fixture}\nsize:       "))
  f := f + (← check "summary: no font read" (firstIdx st.trace "issue startupFonts" == st.trace.size))
  -- raster: fonts at startup
  let (code, st, out, _) ← runInspect [fixture, "raster"]
  f := f + (← check "raster: exit 0" (code == 0))
  f := f + (← check s!"raster: no refusal ({st.mon.refusals})" (st.mon.refusals == 0))
  let iFonts := firstIdx st.trace "issue startupFonts"
  let iEnd := firstIdx st.trace "issue endStartup"
  let iRead := firstIdx st.trace "issue readFile"
  f := f + (← check s!"raster: fonts {iFonts} < endStartup {iEnd} < read {iRead}"
    (iFonts < iEnd && iEnd < iRead && iRead < st.trace.size))
  f := f + (← check "raster: trailing view tested on its own grant"
    (firstIdx st.trace "issue cliGrant raster false" < firstIdx st.trace "issue query pathExists raster"))
  f := f + (← check "raster: stdout" ((out.splitOn "total:").length == 2))
  -- a missing input
  let (code, st, _, err) ← runInspect ["/nonexistent/x.pdf"]
  f := f + (← check "missing: exit 2" (code == 2))
  f := f + (← check "missing: no refusal" (st.mon.refusals == 0))
  f := f + (← check "missing: stderr" (err.startsWith "inspect: /nonexistent/x.pdf: "))
  -- exit codes of a failing view (task 19.6, LIN-1): a page-tree cycle opens strictly (the
  -- summary is fine) but the page views cannot show the tree
  let cyc := "SRC/TEST/adversarial/pages-kids-cycle.pdf"
  let (code, _, _, _) ← runInspect [cyc, "summary"]
  f := f + (← check s!"kids-cycle summary: exit 0 (got {code})" (code == 0))
  for v in ["pages", "outline", "text", "raster", "ops", "svg"] do
    let (code, _, out, err) ← runInspect [cyc, v]
    f := f + (← check s!"kids-cycle {v}: exit 1 (got {code})" (code == 1))
    f := f + (← check s!"kids-cycle {v}: reports the error"
      (((out ++ err).splitOn "cycle").length > 1))
  let (code, _, _, _) ← runInspect ["--json", "--view", "pages", cyc]
  f := f + (← check s!"kids-cycle pages --json: exit 1 (got {code})" (code == 1))
  -- 19.m5 (LIN-1, LIN-3): the stream cycle fails at open, even for the default summary.
  -- If the decode budget runs out first, the final error explains the limit without
  -- suggesting that repair can recover this document.
  let (code, _, out, _) ← runInspect ["SRC/TEST/adversarial/xrefstm-prev-cycle.pdf"]
  f := f + (← check s!"xref stream cycle: exit 1 and a cycle error (got {code}, {out})"
    (code == 1 && out.contains "xref /Prev cycle"))
  let msg := Api.pdfOpenMessage (.limitExceeded .decodedTotalBytes)
  f := f + (← check s!"decode budget at open: {msg}"
    (msg == "This file uses compressed data that adds up to more than the 1 GiB limit."))
  -- a good file stays 0 under every page view; an unknown view stays 2
  for v in ["summary", "pages", "outline", "text", "ops", "svg", "objects", "streams"] do
    let (code, _, _, _) ← runInspect [fixture, v]
    f := f + (← check s!"good file {v}: exit 0 (got {code})" (code == 0))
  let (code, _, _, err) ← runInspect [fixture, "bogus"]
  f := f + (← check "unknown view: exit 2" (code == 2))
  f := f + (← check "unknown view: lists raster" (((err.splitOn "  raster  ").length) > 1))
  -- several files: the maximum
  let (code, _, _, _) ← runInspect ["--view", "pages", fixture, cyc]
  f := f + (← check s!"good + kids-cycle: exit 1 (got {code})" (code == 1))
  -- `--list-views` (LIN-2): one line per registered view, from the registry, `raster` included
  let (code, _, out, _) ← runInspect ["--list-views"]
  f := f + (← check "list-views: exit 0" (code == 0))
  let names := ((out.splitOn "\n").filter (· != "")).filterMap fun l =>
    (l.trimAscii.toString.splitOn " ").head?
  f := f + (← check s!"list-views: names {names} are the registry"
    (names == Inspect.views.map (·.name)))
  f := f + (← check "list-views: raster listed" (names.contains "raster"))
  -- `--version` (LIN-9): exit 0, the app's version on stdout
  let (code, _, out, _) ← runInspect ["--version"]
  f := f + (← check s!"version: exit 0 and the app's version (got {code}, {out})"
    (code == 0 && out == s!"inspect (SafePDF) {App.Menu.appVersion}\n"))
  -- refusals: what the inspector never does
  let ctx ← Run.Ctx.new Run.Backend.default { args := [fixture], cliOutputs := true }
  let refused (p : App Unit) : IO Bool :=
    ctx.run (App.tryCatch (do p; pure false) fun _ => pure true)
  f := f + (← check "forged output grant refused"
    (← refused (Cli.writeFile ⟨"/tmp/safepdf-forged", .cliOutput⟩ "x".toUTF8)))
  f := f + (← check "output grant of an unnamed path refused"
    (← refused (discard <| Cli.outputGrant "/tmp/safepdf-unnamed")))
  f := f + (← check "the input's read grant is not writable"
    (← refused (do Cli.writeFile (← App.perform (.cliGrant fixture false)) "x".toUTF8)))
  f := f + (← check "font read after startup refused"
    (← refused (do App.perform .endStartup; discard <| App.perform (.startupFonts { noSubst := true }))))
  f := f + (← check s!"refusals counted ({(← ctx.state.get).mon.refusals})"
    ((← ctx.state.get).mon.refusals == 4))
  return f

end SafePdf.Tests.InspectEffect
