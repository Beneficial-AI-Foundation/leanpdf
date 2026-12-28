# Design note: the lean-gtk viewer shell

Ledger task 30.2, Phase 30 of [progress.md](../../progress.md), Decision D30. Written 2026-12-26.

This note fixes how `viewer-gtk` is built around [lean-gtk](https://github.com/Beneficial-AI-Foundation/lean-gtk).
It is for the agents of rows 30.6–30.20. lean-gtk was read at commit `55d37cb` and
the code of Appendices A to C elaborated again at the pin of 30.6, `28c5ac5`, which adds one field to the
macOS record (`configure`); line numbers are those of `55d37cb`. Paths starting with
`LeanGtk/` or `c/macos/` are in that repository. What the viewer needs from lean-gtk (G1–G10) is in
[lean-gtk-requirements.md](lean-gtk-requirements.md).

**Elaborated** means: Lean 4.36 accepted the text in a scratch directory, against the built modules of
this repository and of lean-gtk at the pin. **Proved** means the same for a proof with only `propext`,
`Classical.choice` and `Quot.sound`. Statements about the viewer's program were proved for a small stub
of it, not for the viewer, which does not exist yet. Nothing here has opened a real window.

## 1. What this note decides, and what it found

1. **`App` cannot be the monad of lean-gtk's host records.** They want `m : Type → Type`; ours is
   `App : Type → Type 1`. A small carrier monad in `Type` fills the records and is translated, one
   request to one `Op`, into `App` (§3). Elaborated for all three hosts. lean-gtk does not have to change.
2. **On Linux the dialogs are drawn by the program that the monitor watches.** Today a trusted interpreter
   returns the answer of a dialog. Now the program itself says what the user chose. The monitor can check
   that the answer was on offer, not that a person gave it (§5).
3. **Four published statements are affected, not three.** `fs_ops_user_justified` and `fs_ops_covered`
   gain parts, `web_address_confirmed` changes too (D30 (3) says it stays), and `filesTouched_eq_fsOps`
   needs no change (§10). For the executables that exist today nothing changes.
4. **Two of the five new statements cannot be said in full as D30 (4) words them**: opening a link "only
   after a genuine key or pointer event", and the step from lean-gtk's runtime to our effect handler on
   X11. A third, the files panel, stops at the log the interpreter returned (§9).

## 2. Modules

### 2.1 lean-gtk modules we import

| Where | Modules |
|---|---|
| `Shell/Gui/Host.lean` | `LeanGtk.Backend.X11.Host`, `LeanGtk.Backend.Mac.Loop`, `LeanGtk.Backend.Win.Loop` |
| `Shell/Gui/` model, update, views | `LeanGtk.App.Program`, `.Cmd`, `.Sub`, `.Fs`, and the widgets used: `LeanGtk.Widgets.Canvas`, `.PixelView`, `.TileCache`, `.TiledCanvas`, `.ContentOverlay`, `.FileChooser`, `.Lazy`, `.Toolbar`, `.Sheet`, `.SecureField`, `.TextField`, `.TextEditor`, `.Scrollbar`, `.SplitView`, `.Menu`, `.MenuBar`, `.Tooltip` |
| `Shell/Run/Display*.lean` | `LeanGtk.Driver.Assets`, `LeanGtk.Driver.Fonts` (bundled fonts); `LeanGtk.Driver.Posix`, `.Shm`, `.Display` on Linux |
| `Shell/Gui/Test/` | `LeanGtk.Backend.Headless` |
| proofs only | `LeanGtk.Proofs.Privacy.Footprint`, `.MultiFootprint`, `.WinServices`; `LeanGtk.Proofs.Security.Activation`, `.Grants`; `LeanGtk.Proofs.Correctness.WindowRuntime` |

### 2.2 lean-gtk modules we never import

* The umbrella `LeanGtk`. It imports the sound drivers (`LeanGtk.lean:730-733`).
* Any audio module, `LeanGtk.Driver.Run`, `.Mac`, `.Win`, `.Worker` (lean-gtk's own `IO` drivers).
* `LeanGtk.App.PdfShell` (an example) and `LeanGtk.App.Embed` (§9.2).
* Outside `Shell/Run/`: every `LeanGtk.Driver.*` module.

The macOS and Windows externs (`lgtk_mac_lean_*`, `lgtk_win_lean_*`) are `private` in `Driver/Mac.lean`
and `Driver/Win.lean`. `Run/DisplayMac.lean` and `Run/DisplayWin.lean` declare their own `@[extern]`s on
the same C symbols (D30 (2)).

**Fonts.** `FontAsset.bytes` is an extern, so `Shell/Gui/` must not reach it. The root module takes the
fonts from `Shell/Run/Display*.lean` (`bundledFonts FontAsset.bytes`) and passes them to `Gui.main` as a
value. The font directory of 30.18 goes through our `Op.startupFonts`.

### 2.3 Our modules

| Module | Content | Row |
|---|---|---|
| `Shell/Gui/Host.lean` | the carrier monad and the three fillings (§3, §4) | 30.9 |
| `Shell/Gui/Main.lean` | start-up, worker session, effect handler, call of the host | 30.9 |
| `Shell/Gui/Model.lean`, `Msg.lean`, `Fx.lean`, `Update.lean` | state, messages, effects, dispatcher (§8) | 30.10 |
| `Shell/Gui/Canvas.lean` | page canvas | 30.11 |
| `Shell/Gui/Overlay.lean`, `Edit.lean` | selection, find, links; marks | 30.12 |
| `Shell/Gui/Chrome.lean`, `Side.lean` | window, menus, toolbar; sidebar, files panel | 30.13 |
| `Shell/Gui/OpenSettings.lean` | what a document asks for on opening, for the canvas, the chrome and the side bar | 30.38 |
| `Shell/Gui/Files.lean`, `Work.lean` | chooser, save machine; worker requests | 30.14 |
| `Shell/Gui/Test/` | scripted sessions | 30.15 |
| `Shell/Run/Display.lean`, `DisplayMac.lean`, `DisplayWin.lean` | the interpreter's side | 30.8, 30.16, 30.17 |

`Model`, `Msg`, `Fx`, `Update` and the views are pure and join the strict set of `check-hygiene.sh`.

### 2.4 Which targets need lean-gtk

lean-gtk is an ordinary dependency (30.27; until then it stood behind a build option). `lake build` builds its modules that
the specs and proofs need, and none of its C. One rule of D30 (11) stays: `viewer`, `worker`, `inspect`, `tests`
and `fuzz` reach no `LeanGtk.*` constant and import no `LeanGtk` module. `SRC/TOOLS/hygiene.py` checks it.

| Declared as | Contains | Default |
|---|---|---|
| lib `LeanPdf` | `Shell/Effect.lean`, `Effect/Live.lean`, `Effect/AllOps.lean`, `Shell/Run.lean`; the neutral `App/Menu/Commands.lean`, `App/Toolbar/Model.lean`, `App/Sidebar/Model.lean`: all free of `LeanGtk` | those that are imported |
| lib `LeanPdfSpec` | the specs about the viewer in `SRC/LEAN/SPECS/SPECS_FOR_HUMANS/Privacy & Security/`; what they share in `MODELS/Systems.lean`, `MODELS/UserAnswers.lean` | yes |
| lib `LeanPdfProof` | their proofs, `SRC/LEAN/PROOFS/LeanPdfGtkProof/` with the umbrella `LeanPdfGtkProof.lean` | yes |
| lib `LeanPdfGtk` | roots `LeanPdf.Shell.Gui.Main` and the `Shell/Run/Display*` modules | no |
| libs `LeanPdfGtkMac`, `LeanPdfGtkWin` | the roots of the programs for macOS and Windows, which differ from `viewer-gtk`'s | no |
| executables `viewer-gtk`, `viewer-gtk-test` | roots `LeanPdfViewerGtk`, `LeanPdfViewerGtkTest` in `SRC/LEAN/APPS` | no |
| lib `GuiTests` | `SRC/LEAN/TEST/GuiTests/`; the lib `Tests` takes every `Tests.*` module, so not there | no |

## 3. The carrier monad

**The obstacle.** `App` holds operations that quantify over types (`newRef`, `fork`, `bind`), so it lives
in `Type 1`. Lean rejects `XHost.Ops App`, `Mac.Loop.Ops App` and `Win.Loop.Ops App`:

```
App has type Type → Type 1 ... but is expected to have type Type → Type
```

The type classes were never the problem. `Monad App`, `MonadFinally App` and `MonadExceptOf IO.Error App`
exist already (`Shell/Effect.lean:476-484`).

**The solution.** The host asks only a fixed list of things. `Req ε` lists them, `Req.Answer` gives the
type of each answer, and `Tree` is the program over them. No constructor quantifies over a type, so
`Tree` is in `Type`. `Host` adds errors and the state that lean-gtk's cleanup needs.

* `Req.perform` maps each request to **one** `Op`. Application effects go to our handler.
* `Host.toApp` turns the whole run into one `App` program. The monitor sees every step.
* State lies under errors (`ExceptT` over `StateT`), so the cleanup sees the last saved state after a failure.
* `XHost.Ops.drive` is a loop without end. A tree is finite in depth, so `drive` counts down from 2⁶²
  turns and then reports an error. At a million turns a second that is over 100,000 years.

Checked: all three run functions elaborate and use the three standard axioms only. With a scripted
interpreter the unmodified X11 host issued `connect, write, wait, read, close`: it closed its connection
after a failed read. Two million turns of `drive` took 2 s in Lean's interpreter and did not overflow the stack.

**Not chosen.** (B) Ask lean-gtk for `m : Type → Type u`. Easy for macOS and Windows; on X11 the record
returns `Memory m φ` inside `m`, so it is a real change there. (C) Write our own loop over
`Loop.State.plan`. Easy for macOS and Windows; on X11 it repeats `turn`, `carry` and `exchange`, which are
private. (C) would close the gap of §9.2, so it stays the fallback.

The full module is in Appendix A.

## 4. The host records, field by field

`ask r` issues request `r`. All rows are elaborated (Appendix A).

### 4.1 X11: `LeanGtk.Driver.XHost.Ops` (`LeanGtk/Backend/X11/Host.lean`)

We call `XHost.connect … .ordinary .display`. `.display` means no second connection.

| Field | Filled with |
|---|---|
| `checked` | the value, or a thrown `IO.Error` with the text of lean-gtk's error |
| `attempt` | `tryCatch`; an `IO.Error` becomes `LeanGtk.Error.protocol` |
| `defaultDisplay` | `Op.getEnv .display`; empty if unset |
| `credentials n _` | `Op.startupAuthority n`; the path argument is ignored, the interpreter finds the file |
| `startupFonts _` | the fonts passed to `runX11` |
| `display n use` | `Op.displayConnect n`, then `use`, and in every case `Op.displayClose` |
| `clock` | `Op.monoNanos` |
| `entropy` | 16 bytes of `Op.randomBytes` (never called with `.display`) |
| `read`, `write` | `Op.displayRead`, `Op.displayWrite` |
| `poll`, `wait` | `Op.displayWait`, in nanoseconds |
| `close` | `Op.displayClose` |
| `checkedWrite`, `pair`, `waitPair`, `peer` | an error: they serve only the second connection |
| `jobs` | §4.4 |
| `get`, `save` | the state of the carrier |
| `drive` | §3 |
| `reserve` | `Op.displayReserve`, `.displayFill`, `.displayAttach` |

Consequences of `.display`: no input method (IBus) and no portals, so no system dialogs on Linux.

### 4.2 macOS: `LeanGtk.Mac.Loop.Ops` (`LeanGtk/Backend/Mac/Loop.lean:348`)

One call of `Mac.Loop.perform` is one turn; our `native` repeats it. Every request is `Op.window` with
the call named here.

| Field | `WindowCall` |
|---|---|
| `now`, `openWindow`, `configure`, `closeWindow`, `next`, `present`, `readback` | `macNow`, `macOpen`, `macConfigure`, `macClose`, `macNext`, `macPresent`, `macReadback` |
| `jobs` | §4.4 |
| `Mac.Surfaces.Ops`: `inUse`, `create`, `write`, `assign`, `clear` | `macSurfacesInUse`, `macSurfaceCreate`, `macSurfaceWrite`, `macSurfaceShow`, `macSurfacesClear` |
| service argument of `perform` | `Mac.Service.send` over `macService` (menu bar, appearance) |
| transfer argument | `Mac.Service.transfer` over `macTransfer` (clipboard and panels) |
| accessibility argument | `macAccessibility` |

`macTransfer` codes: 1 read clipboard, 2 write it, 3 open panel, 4 save panel, 5 folder panel, 6 poll a
panel, 7 revoke. A poll that ends returns the path. The interpreter must decode it as lean-gtk does
(plain UTF-8, `Mac/Panels.lean:65`) and remember by serial number whether the panel was for saving. The
record has no field for a file drop.

### 4.3 Windows: `LeanGtk.Win.Loop.Ops` (`LeanGtk/Backend/Win/Loop.lean:784`)

| Field | `WindowCall` |
|---|---|
| `now`, `openWindow`, `configure`, `closeWindow`, `next`, `present`, `readback` | `winNow`, `winOpen`, `winConfigure`, `winClose`, `winNext`, `winPresent`, `winReadback` |
| `copy`, `paste` | `winCopy`, `winPaste` |
| `files` | `winFiles`: raw names for lean-gtk, decoded paths for the monitor |
| `dialog`, `chosen` | `winDialog`, `winChosen`: raw reply and decoded path |
| `appearance`, `ime`, `publish`, `request` | `winAppearance`, `winIme`, `winPublish`, `winRequest` |
| `jobs` | §4.4 |

The interpreter decodes with `Win.Dialog.selection` and `Win.Drop.files` (both public), so the path in the
grant is the path lean-gtk gives the program, with `/` as separator.

As built (30.17a, 30.17b; `Gui/HostWin.lean`, `Run/DisplayWin.lean`, `Run/FilesWin.lean`), this differs:

* The interpreter does not import `LeanGtk`, so it decodes the names itself (`DisplayWin.chosen`, `given`).
  `GuiTests/GuiWin.lean` checks on examples that a name which lean-gtk takes gets a grant of the same name.
* The names become grants only after the shim's record of the user's action, once: the end of the dialog that was asked
  for last, or a drop. The state for this is in `DisplayWin.State`.
* `winDialog` also has lean-gtk's pattern and extension.
* **Paths have `/` inside the viewer**: `C:/docs/a.pdf`, `//server/share/a.pdf`. `Shell/App/Paths.lean` has the rules, for
  both kinds of system and with the system as an argument (`Options.windows`), and `isChildOn` in `Effect.lean` that
  of the monitor. A name with `\`, `:` or another forbidden character, a name of a device, and a dot or a space at the end
  are refused in the chooser's field and repaired in the name that is proposed for an attachment.
* **Whether two names are one file.** `Backend.realPath` throws on Windows when the system does not say the full name.
  `Target.sure` is then false, and Save As, an export and an attachment do not replace a file that is there. Save
  itself is not concerned: it writes the opened document.
* `Backend.replace` and `Backend.home` are new; the other systems keep what they had.
* `pointer` (the shape of the pointer) is a field of `Ops` that this table lacked: `winPointer` (30.17c). `DisplayWin`
  refuses a number that is no shape, and a shape that cannot be shown does not end the run.
* **No console** (30.17c). The program is linked for the subsystem "windows". `FilesWin.speaking` shows its texts: on the
  console of the program that started it, or in a message box. Lean's runtime starts the worker without the flag
  `CREATE_NO_WINDOW`, so Windows would open a console window for it; `file_win.c` adds the flag.
* The question about x64 emulation (`x64Emulated`) is asked only if `Setup.asksEmulation`, which is `winSetup` alone.
* `appearance` is asked since 30.44, as on macOS: before the first frame, and a record comes with each change. The program
  gets it as `Chrome.Msg.dark`.
* `winRoom` (30.49) is no field of `Ops`: as `macRoom` on macOS, the start asks for it before the window opens
  (`Gui/Main.lean`, `startSize`). lean-gtk's shim gives the largest content beside the task bar and has the frame taken off.
* **Keys with Ctrl** (30.49). Windows gives no text for `+`, `-` and the number pad while Ctrl is held, so lean-gtk's event has
  only the virtual-key code (`.other`). `meant` in `Gui/Command.lean` reads five of these codes, with `Options.windows` only,
  before the key goes to the fields and the commands. `GuiTests/GuiWin.lean` has the keys of three layouts through lean-gtk's
  decoder.

### 4.4 `Jobs.Ops`, the same everywhere

| Field | Filled with |
|---|---|
| `effect e` | our handler `Fx → App (Option Reply)`. It must return at once |
| `launch`, `check`, `cancel` | keep the job, run it at the next check, nothing |

The viewer issues no `Cmd.task`: a job would run inside the window loop. Heavy work is in the worker.

## 5. The effect layer

`Shell/Effect.lean` does not import `LeanGtk`. The text of all additions is in Appendix B. A copy of the
whole file with them compiles, and every existing theorem is still proved.

### 5.1 New state

* `MonitorConfig.toolkit : Toolkit := .tk`. The default keeps every existing call `{ args }` as it is.
  Only `viewer-gtk` sets `.leanGtk`.
* `Monitor` gains `homes`, `displays` (open connections) and `chooser` (the open file chooser: folders
  known, folders listed, files seen).
* `EnvKey.display` (`DISPLAY`), `FileKind.list`, `FileKind.authority`, capability `display`.

### 5.2 The gate

`Policy.check` first asks whether the operation fits the toolkit, then applies the rule (`Policy.rule`,
the old text plus the rules below).

| Toolkit | Operations refused |
|---|---|
| `tk` (Tk viewer, inspector, worker) | every new operation, and `getEnv .display` |
| `leanGtk` | `uiInit`, `tcl`, `tclScript`, `photoPut`, `uiSetHandler`, `uiMainLoop`, `uiQuit`, `askOpen`, `askSave`, `takeDrop`, `askChoice`, `askUri` |

`uiInit`, `photoPut`, `uiMainLoop` and `uiQuit` therefore leave `Op.passive`: `passive_transparent` speaks
about every monitor state. The Tk viewer then passes the monitor once more per picture.

### 5.3 New operations

| `Op` | Capability | Rule | Logged | Grants |
|---|---|---|---|---|
| `startupAuthority n` | `fsRead` | only during start-up | `authority`, with the path read | |
| `listDir path` | `fsMeta` | a chooser is open and knows this folder or one below it | `list` | |
| `chooserBegin save start` | `ui` | `start` is the home folder or a name an allowed operation returned | | |
| `chooserEnd` | `ui` | none | | |
| `windowAnswer (.opened p)` | `ui` | an open chooser listed the file `p` | | `p`, `openDialog` |
| `windowAnswer (.saved p)` | `ui` | a save chooser listed the folder of `p` | | `p`, `saveDialog` |
| `windowAnswer (.dropped p)` | `ui` | a display is connected, `p` starts with `/` | | `p`, `drop` |
| `windowAnswer (.overwrite g)` | `ui` | `g` was granted before | | `g.path`, `confirmed` |
| `windowAnswer (.link a)` | `ui` | `Links.openable a` | | one opening of `a` |
| `displayConnect n` | `display` | `n` is a `Nat`: no host can be named | | |
| `displayRead`, `displayWrite`, `displayWait`, `displayClose`, `displayAttach` | `display` | the connection was opened earlier in this run | | |
| `displayReserve`, `displayFill` | `display` | none | | |
| `window c` | `display` | none; `WindowCall` is a closed list | | panel or drop result |
| `currentDate` (30.47) | `date` | none | | |

* `currentDate` gives the seconds since 1970 in UTC, for `/M` and `/CreationDate` of the marks that are saved and
  for `date` of the marks that are exported. It has a
  capability of its own: `clock` is what the document worker has too, and says nothing about the day. The Tk viewer, the worker and
  the inspector are refused it (`Op.fits`); the Tk viewer asks Tcl. It is not `Op.passive`, so the monitor always sees it.

* `displayConnect`, `macOpen` and `winOpen` end the start-up phase. So nothing read from a display can
  influence the font read or the authority read.
* `.opened` and `.saved` close the chooser: one chooser gives at most one grant.
* `childPath` equals lean-gtk's `FileChooser.child` by `rfl`.
* If `HOME` is unset, no chooser can start until a file is open.

### 5.4 What changes in trust

On Linux the chooser, the overwrite question and the link question are drawn by the viewer. On macOS and
Windows the file panels stay native; the two questions do not, because the shims have no native alert.

| | Tk viewer | `viewer-gtk` |
|---|---|---|
| Who says "the user chose `p`" | the interpreter (trusted) | the program |
| What the monitor knows | nothing more | `p` was listed while a chooser was open |
| What proves that the user chose it | nothing (trusted) | `chooser_grant_is_selection`, for this program |
| A dropped file on Linux | the interpreter | the program, from display bytes; the monitor cannot check it |
| A file opened with the app on macOS (30.34) | not on macOS | the interpreter, from the shim's record of the event (`NativeDrop.opened`, source `handed`, only to be read) |

**Rejected: keep `askOpen` and let the interpreter take the answer back from the program.** No statement
would change, but its meaning would, silently. **Rejected: dialogs owned by the interpreter.** The shims
cannot show an alert, and folder listing would happen outside the monitor.

### 5.5 Other files that must follow in 30.7

| File | Why |
|---|---|
| `Shell/Effect/Live.lean` | the efficient monitor; `Live.check_eq` and `Live.mon_after` must hold for the new state |
| `Shell/Effect/AllOps.lean` | `reach_allOps` for programs that fork (§9.2) |
| `Shell/Run.lean` | `runPrim` matches every `Op`; the new ones go to `Backend` fields that throw "unavailable" |
| `Shell/App/Menu.lean` | `kindName` matches every `FileKind`; `panelSummary` counts the new kinds |
| `SRC/LEAN/TEST/Tests/Effect.lean` | cases for the gate and each new rule |

`Live.lean` was not tried in the scratch.

## 6. Threads

**macOS.** AppKit needs the main thread. lean-gtk's `c/macos/lgtk_appkit.m` owns `main` (line 784),
starts AppKit, and then one second thread with 64 MiB of stack for Lean (lines 764-767). The Lean root is
compiled with `-Dmain=lgtk_appkit_client_main`. Shim calls refuse to run on the main thread.

* Our `main` and `Run.run` run on that second thread. No code changes for this.
* `LEAN_MAIN_USE_THREAD=0` belongs to the Tk viewer: a constructor in `SRC/NATIVE/c/tk_shim.c:74-85` sets
  it. `viewer-gtk` does not link that file and must not set the variable.
* The program ends by returning from `main`, not by `Op.exit`: `exit` from the second thread, while
  AppKit runs, is untested.
* lean-gtk's `scripts/macos-lean.sh` always links the sound shim and AudioToolbox. 30.16 needs its own recipe.
* As built (30.16a): `SRC/NATIVE/macos/gtk/build.sh` is that recipe. The program does end by `App.exit`, from the
  second thread, because the viewer must not wait for a request that is still running (`Gui/Main.lean`, `main`).
  Only the CI job `macos-gtk` shows whether AppKit accepts that.

**Linux.** One thread runs the host. **Windows.** The shim gives the window its own thread; Lean's main
thread is the client. So `main` is an ordinary one, and the program ends by `App.exit` as elsewhere (30.17a;
run on Linux with a stand-in for the shim, `SRC/NATIVE/windows/gtk/fake.sh`). The program has a name and a
target of its own, `viewer-gtk-win.exe` and `windowsGtkApp`: Lake hands every C object of lean-gtk, sound
included, to the linker of a `lean_exe`, and only linking from an archive leaves the sound shim out.
**Everywhere** the worker session runs in tasks started with `Op.fork`, as today.

## 7. The route of a worker answer (G3)

The handler of an effect must not wait, because the window would stand still. Since lean-gtk #40 it may answer
`.later`, and the loop asks for late answers (`Jobs.Ops.arrived`) when its wait has ended. Built in 30.28:

1. `update` issues `Cmd.app (Fx.work (.ask ..))`. The handler queues the request at the worker's session, notes its
   promise under a number and returns `none`.
2. While requests are open, one effect `WorkFx.watch` is under way (`Work.Part.watching`). It is `WorkFx.collect`
   with a late answer: what is there is answered at once (`Reply.news`). If nothing is, the host notes the `EffectId`
   (`Handlers.park`) and answers `.later`.
3. The dispatcher task of the session resolves the promise: with an answer, or because the deadline or the 250 ms of a more
   urgent request are over. **After `Op.resolve` the interpreter rings** (`Run.Backend.ring`), which ends the present or the
   next wait of the window.
4. The loop asks `Session.arrived`, which takes all answers that are there and gives them under the noted id. If requests are
   left, step 2 begins again. (A first version only knocked and let `update` collect. At scale 2 that lost the gain while
   scrolling, because a frame could come between the two.)
5. A timer collects too, every `slowMs` = 250 ms while requests are open. So a ring that is lost costs time, not a page. After
   the last answer it fires once more.

| | What ends the wait | Why no ring is lost between two waits |
|---|---|---|
| X11 | `Run/Display.lean`: a pair of sockets in the process, whose one end is the second descriptor of `lgtk_wait`. Told as `DisplayReady.interrupted`, which `Host.lean` hands on as `XHost.Bell` | the byte stays in the socket until a wait takes it |
| macOS | `lgtk_mac_wake` | `lgtkRung` (`c/macos/lgtk_appkit.m` 102 to 107) is looked at before the wait (116) and cleared only when a wait ends without a record (134) |
| Windows | `lgtk_win_wake` | `g.rung` (`c/win/lgtk_win.c` 1239 to 1246) is looked at before the wait and cleared only when a wait ends for it (1226 to 1229). Without a window the ring is dropped; the loop hands out effects only after the window is open |

* **Monitor.** No new operation. `Op.resolve` and `Op.displayWait` or `Op.window` are the same, and in the model every result of
  a wait was possible before. No statement changed. Every effect still goes through `Session.effect`, which
  `chooser_grant_is_selection` (5) speaks about.
* **The descriptors** of the pair are never closed, so a late ring cannot meet a number that was given to another file. The worker
  does not get them (`SOCK_CLOEXEC`). A full pair refuses the byte without blocking; then enough rings are waiting.
* **Not better:** `Op.resolve` also wakes the idle dispatcher, so a request to an idle worker costs one extra pass of the loop.
  The session looks at its worker every 1 ms while a request runs (`Session.serve`), in a thread of its own. The note why a
  worker was replaced comes with the next answer or the slow timer, not within 15 ms. Files and links keep their timers.
* **Other routes:** `Route.timer` (15 ms, until 30.28) and `Route.task` remain for `viewer-gtk-times`. The figures are in
  `viewer-baseline.md`, "The worker's answer".

## 8. Messages, effects, state (built in 30.10b)

`Viewer.handle` (`App/Viewer.lean:8443`) matches 72 different event names, not 65, and keeps 160 fields of
state. In the new viewer one type `Msg`, one type `Fx` and one value `State` replace them.

### 8.1 The frame

**Seven areas.** Canvas (30.11), Overlay and Edit (30.12), Chrome and Side (30.13), Files and Work (30.14).
An area `A` has its part of the state and its messages in `Gui/A/State.lean` and its hooks in `Gui/A.lean`.
`Gui/Model.lean` states the contract. An area reads the whole state, and the type of its steps lets it
change only its own part; it reaches others by messages (`Step.send`), handled in the same turn.
So the four rows edit disjoint files.

| File | Content | Edited by |
|---|---|---|
| `Base.lean`, `Msg.lean`, `Model.lean` | options, the open document; the shared messages; the state, the contract | nobody; a new `Notice` is one line |
| `Update.lean`, `Command.lean`, `View.lean` | the dispatcher and the program; the menu commands; how the views fit together | nobody |
| `Fx.lean` | the effects and their answers, one type for each group | a row edits only its group's type |
| `Exec/Work.lean`, `Exec/Files.lean` | carrying out `Fx.work`, `Fx.file`, `Fx.chooser` | 30.14 |
| `Exec/Links.lean`, `Exec/Log.lean` | carrying out `Fx.link`, `Fx.log` | 30.12, 30.13 |

**`Msg`** has one constructor for each area (`canvas`, `overlay`, `edit`, `chrome`, `side`, `files`, `work`)
and the shared ones: `gesture`, `held`, `key`, `pointer`, `dragged`, `pauseOver`, `window`, `command`, `pressed`, `opening`, `escape`, `notice` (news to all
areas), `answer` (of the worker, to the area that wants it) and `reply` (to an effect).

**Requests to the worker.** An area says what it wants and how urgently (`Work.Msg.ask`, `Work.Msg.drop`; the type `Want`).
Only Work knows serial numbers. An answer with a number that is not open is dropped there
(`late_answer_dropped`), and a request of an older `State.gen` is cancelled.

**Keys and buttons** come from `Sub.activated`, so a command from a key carries the activation that the clipboard
needs; `Sub.rawKeys` adds the repeats of a held key. Presses arrive for the whole window, without a count of clicks: the
dispatcher counts them, with a timer of 500 ms (`Clicks.next`). Moves arrive only while the primary button is held since a press
on the canvas (`onAdjust .point`, N2, N10); they become `dragged`, then `pointer`. lean-gtk sends the message of a view before
that of `Sub.activated` for the same event. So when `pointer` comes, `canvas.held` says whether the press was on the
pages, and a tap that needs an activation waits for the event that follows it (`overlay.answered`).

**A selection may cover pages**: `Overlay.Part.ranges` gives the cells on each page, and bands, copied text and
later the marks (30.12b) are made of it alone.

**A click must not leave the focus on the canvas.** lean-gtk focuses a clicked node that takes the wheel and draws
a ring over it; then its fast path for scrolling (`PageShift`) is off, and at scale 2 the p95 of the frame time was
48 ms instead of 7 (30.9 has this too; its measurements never clicked). A program can neither refuse nor drop the
focus, so `canvas .released` gives the node a new key (`Canvas.Part.clicks`). While the button is down the ring is
there, and after Tab as well. What selection and hits cost: `viewer-baseline.md`, 30.12a.

**Marks.** What a mark means stays in `App/Marks.lean`, `App/Note.lean` and `App/Bubble.lean`; `Gui/Edit/` places and
draws. For each page with marks `Edit.Part.sheets` keeps a `Sheet`: the images of icons, texts, strokes and dashed
lines, and the page's pixels under the highlights multiplied by their colours. A step makes a sheet anew only when the marks
of its page, or the page's size, have changed. A stroke under way is kept in tiles (`Trail`). When marks of the
file are changed, the area asks for `Want.preview`; the worker's second session then draws the pages from the
file with the changes, `State.gen` goes up by one, and nothing is saved.

**A node that only takes the pointer needs `draw`.** Without it a `.custom` node of lean-gtk has size 0 and never gets a tap
(`LeanGtk/Tree/ToLayout.lean:338`). The keyboard goes to a field with `Cmd.focus` and its path in the window; `GuiTests/GuiEdit.lean`
checks the two paths.

**`Fx`**: `work` (ask, cancel, raise, collect, setDoc), `file` (read, compare, write, probe, prepare: the date and random
bytes, check; with a `Grant` or paths, and collect for the answer; the date is `Op.currentDate`), `chooser` (start, list, stop, answer), `link` (openUri, collect), `log` (filesTouched).
`Reply` has one constructor for each group and `notBuilt`, which the user sees. Copying is `Cmd.clipboardWrite` with
the activation of the event. All three hosts decline `Cmd.openURI` (`X11/Host.lean:195`, `Mac/Loop.lean:174`,
`Win/Loop.lean:285`), so links go through `Fx.link`.

**Files (30.14a).** One `Files.Job` is under way at most: what for (`Purpose`), what it waits for (`Stage`), its target, whether
that is `allowed`, and what comes after it (`next`). An answer that no stage waits for changes nothing. Saving into the
opened file goes `preparing`, `building` (the worker), `checking` (a fresh worker), `probing`, `comparing`, the question,
`granting`, `comparing` again, `writing`; then the file is opened again from the bytes written, and `next` follows.
`GuiTests/GuiFiles.lean` proves, for every state of the program: while marks are not saved only Don't Save lets the
document go (`lets_go_only_if_allowed`, `lost_only_by_no`), and `FileFx.write` goes only to a path that the user said yes to or
newly named (`writes_only_allowed`). Both are about the area of the files, not about the host.

**Where this differs from the first proposal**

| Proposal | Built | Why |
|---|---|---|
| One constructor for each kind of message (`go`, `view`, `field`, …) | One for each area, with the kinds inside | A row can add a message without editing a shared file |
| No message for menu commands | `command` with `Menu.Cmd` | Menus, tool bar and keys share the table; `route` is total, so no command is forgotten |
| `question` and `chooser` beside `file` | In `files`; the question about a link in `overlay` | They belong to the area that asks |
| `workTick`, `work (r : Reply)` | `work .tick`; `reply`, then `answer` with the `Want` | The area gets its answer with what it asked for, not with a number |
| `Fx` flat; `listDir`, `query` | Grouped by who carries it out; `query` became `compare` and `probe` | Each group has its own file; the pure side gets the arguments of `Save.targetProblem` and `Save.DiskState` |
| No `raise` | `work (.raise ..)` | The skeleton needed it: a page that comes into view |

**The accounts** (8.2, 8.3) are checked against the source by `python3 -I SRC/LEAN/TEST/GuiTests/account.py`: every event name of
`handle` and every field of `structure State` has exactly one row, every row names one, and every message and field
named here is declared. It cannot judge the reasons. `opts` is `Gui.Options`, `doc` is `Gui.Opened` in `files.doc`, `State` is `Gui.State`.

**An effect that fails** (30.20). Files, listings, saves, requests and the browser run in tasks, whose errors come back as
answers. What a handler does in the thread of the window can fail too, above all the user's answer, which the monitor can
refuse. The error went to the loop and ended the viewer with code 3. Now `Session.effect` catches it: the reason goes to the
terminal, and the program gets `Fx.failed`, which ends the job without a grant. The monitor counts the refusal as before. Errors
of the display itself still end the run; nobody can then be asked about marks that are not saved.

### 8.2 The 72 events

| Event | Message, or why there is none |
|---|---|
| `next` | `canvas (.go .next)` |
| `prev` | `canvas (.go .prev)` |
| `prevEnd` | `canvas (.go .prevEnd)` |
| `first` | `canvas (.go .first)` |
| `last` | `canvas (.go .last)` |
| `back` | `canvas (.go .back)` |
| `forward` | `canvas (.go .forward)` |
| `viewChanged` | not needed: Tk reported a scroll of its canvas; here the canvas itself changes `canvas.top` |
| `renderMore` | not needed: every change of the canvas ends in `Canvas.settle`, which asks for what is missing |
| `prefetch` | not needed: `Canvas.settle` also asks for the page before and the page after |
| `poll` | `work .tick` |
| `openPoll` | `work .tick`; the answers then go to their areas |
| `viewMode` | `canvas (.scrollMode m)`, `canvas (.spread m)` |
| `zoom` | `canvas (.zoom (.larger p))`, `canvas (.zoom (.smaller p))`, `canvas (.zoom (.choose c))` |
| `rotate` | `canvas (.rotate b)` |
| `wheel` | `canvas (.wheel d)`; with Control `canvas (.zoom (.larger p))` (need N1) |
| `resize` | `window` with the size of the window; the dispatcher then sends `canvas (.resized v)` |
| `openFile` | `files .openDocument` |
| `drop` | `files (.dropped ps)` |
| `close` | `files .close` |
| `save` | `files .save` |
| `saveAs` | `files .saveAs` |
| `importXfdf` | `files .importXfdf` |
| `exportXfdf` | `files .exportXfdf` |
| `quit` | `files .quit` |
| `smoke` | not needed: tests drive the pure program (30.15) |
| `press` | `pointer` with the action `down` |
| `drag` | `pointer` with the action `move` |
| `release` | `pointer` with the action `up` |
| `word` | `pointer` with two clicks |
| `selectall` | `overlay .selectAll` |
| `copy` | `overlay (.copy act)` |
| `find` | `overlay (.find .next)`, `overlay (.find .prev)`, `overlay (.find .stop)`; the text: `overlay (.find (.edit t))` |
| `hover` | `overlay (.hover p)` |
| `outlineToggle` | `side .toggle` |
| `panel` | `side (.panel p)` |
| `outline` | `side (.outline k)` |
| `olToggle` | `side (.outlineRow k)` |
| `layer` | `side (.layer k)` |
| `lyToggle` | `side (.layerRow k)` |
| `thView` | `side (.scroll dy)` |
| `thClick` | `side (.thumb i)` |
| `thKey` | `side (.thumbKey k)` |
| `thBlur` | `side .thumbBlur` |
| `attSave` | `side (.attachmentSave k)`; Side then sends `files (.saveAttachment k)` (30.13) |
| `attProbe` | `side (.attachmentSize k)` |
| `attSelect` | `side (.attachment k)` |
| `pageEntry` | `chrome (.page .commit)`; the typing before: `chrome (.page (.edit t))` |
| `pageRevert` | `chrome (.page .revert)` |
| `goto` | `chrome (.goto .commit)`; the bar opens with `chrome (.goto (.edit t))` |
| `popup` | `chrome (.contextMenu p)` |
| `filesTouched` | `chrome .filesTouched` |
| `tool` | `edit (.tool t)` |
| `highlight` | `edit (.highlight c)` |
| `hlTool` | `edit .highlightTool` |
| `showAll` | `edit .showAll` |
| `note` | `edit (.note p)` |
| `noteEv` | `edit (.noteEvent e)`; the text of the field: `edit (.noteText t)` |
| `noteDeleteKey` | `edit .deleteNote` |
| `markDelete` | `edit .deleteMark` |
| `deleteKey` | `key`, which `Edit.key` turns into one of the two before |
| `backspace` | `key`: `Edit.key` if a note or mark is selected, else a page up of the canvas |
| `undo` | `edit .undo` |
| `redo` | `edit .redo` |
| `popClick` | `edit (.highlightPop x y false)` |
| `popDrag` | `edit (.highlightPop x y true)` |
| `edClick` | `edit (.editorPop x y false)` |
| `edDrag` | `edit (.editorPop x y true)` |
| `ftCommit` | `edit .commitBox`; the typing before: `edit (.boxText t)` |
| `escape` | `escape` |
| `clickAway` | `pressed` |
| `opening` | `opening` |

### 8.3 The fields of the state

| Field | Field, or why there is none |
|---|---|
| `path` `grant` | `files.grant`; the path is in the grant |
| `doc` | `files.doc` |
| `parsed` `view` `inproc` | not needed: they belong to rendering in the viewer's own process; here only the worker parses |
| `preview` `previewSerial` | `edit.preview` |
| `previewAsk` | `work.pending` (`Want.preview`); its number: `edit.previews` |
| `previewWorker` `previewSrc` | not needed in the state: `Exec/Work.lean` holds the sessions; the second one, for the preview, opens with its first request |
| `busy` | `files.busy` |
| `gen` | `State.gen` |
| `page` | derived: `Canvas.Part.page`, the page in the middle or the one the viewer went to (`canvas.own`) |
| `canvasW` `canvasH` | `canvas.view` |
| `zoomSel` | `canvas.choice` |
| `rot` | `canvas.rot` |
| `scaling` | `opts.scale` |
| `cache` `photos` | `canvas.images`: the pages near the view at the present zoom, bounded by `Part.reach` |
| `partialKeys` | `canvas.unfinished` |
| `partialSaid` | not needed: the message is sent once, with the image |
| `subst` | not needed: only the worker reads substitute fonts |
| `fontWarnings` | `chrome.fontNotes` |
| `shown` `shownZoom` `shownRot` | derived: from `canvas.zooms` and `canvas.rot`; what is on screen is always the state |
| `imgX` `imgY` | `canvas.places` |
| `pending` | not needed: the places are known in the same turn, so a jump scrolls at once |
| `regionW` `regionH` | `canvas.region` |
| `texts` | `overlay.texts` |
| `sel` | `overlay.sel` |
| `pressPt` `pressPage` | `overlay.press`, `overlay.click` |
| `query` | `overlay.query` |
| `hit` | `overlay.hit` |
| `findNote` | `overlay.findNote` |
| `counts` `countsKey` | `overlay.counts` |
| `stipple` | not needed: X11 stipples; lean-gtk draws translucent colours everywhere |
| `smokeDir` `smokeMode` `smokeStep` | not needed: tests drive the pure program (30.15) |
| `labels` | `doc.labels` |
| `outline` | `side.outline` |
| `outlineShown` | `side.shown` |
| `panel` | `side.panel` |
| `panelButtons` `toggleShown` `menuStates` `titleShown` | not needed: what was last given to Tk; the view is computed from the state |
| `thSlots` `thHeight` | `side.slots`, `side.height` |
| `thKey` | `side.laidOut` |
| `thHave` | `side.thumbs` |
| `thJobs` `jobs` `tileJobs` `textJobs` `linkJobs` `fontJobs` `attJobs` `outlineAsk` | `work.pending`, one list with the `Want` of each |
| `thMarked` | derived: the current page of the canvas |
| `thSel` | `side.selected` |
| `thRendered` `thOpenNs` `thFirstNs` | not needed: measurements of the Tk smoke runs |
| `links` | `overlay.links` |
| `hover` | `overlay.hover` |
| `savedStatus` | not needed: the status line shows the link while `overlay.hover` is set, then `chrome.status` again |
| `pointer` | `overlay.pointer` |
| `history` | `canvas.history` |
| `wheel` | `canvas.wheel`; the paced scroll: `canvas.pacing`, `canvas.owed` |
| `olRows` `olOpen` | `side.outlineRows`, `side.outlineOpen` |
| `attList` `attIcons` | `doc.facts`, its attachments |
| `attStatus` | `side.probes` |
| `ocCfg` | `doc.facts`, its layers |
| `oc` | `side.layers` |
| `lyRows` `lyTree` `lyOpen` | `side.layerRows`, `side.layerTree`, `side.layerOpen` |
| `marks` | `edit.marks` |
| `markSel` | `edit.selected` |
| `markHist` | `edit.history` |
| `hlColor` | `edit.colour` |
| `scroll` | `canvas.mode` |
| `spread` | `canvas.spread` |
| `defaultView` | `opts.mode` |
| `rtl` | `canvas.rtl` |
| `fullScreen` | `chrome.fullScreen` |
| `afterFullScreen` | `chrome.afterFullScreen` |
| `docTitle` | `chrome.docTitle` |
| `repaired` `encrypted` | `doc.facts` |
| `hidden` | `chrome.hidden` |
| `openNote` | `chrome.openNote` |
| `slots` `layoutKey` | `canvas.places`, `canvas.zooms`; the layout is computed again when something it depends on changes |
| `renderQueued` `pollQueued` `openPollQueued` | `work.watching`, and `work.ticking`: one timer |
| `pool` | `work.pool` |
| `budgetWait` | `work.pending`: a request that waits has no ticket yet (30.14) |
| `poolPeak` `budgetWaits` `budgetDegraded` `budgetRefused` `budgetUnreserved` `searchStops` | not needed: counters for the Tk smoke runs |
| `photoPool` `photoTix` `photoPeak` `photoEvicted` `photoRefused` `photoDeferred` | not needed: they count the memory of Tk's photos; images here are values in `canvas.images` |
| `syncWaitMs` `openWaitMs` | not needed: no message waits |
| `staleDropped` `cancelledRenders` | not needed: counters for the Tk smoke runs |
| `ownTop` | `canvas.own` |
| `renders` `renderNs` `workerRenders` `workerNs` `workerTexts` `workerLinks` | not needed: measurements; `viewer-gtk-times` takes them from outside |
| `ui` | `edit.ui` |
| `bubble` | derived: `Edit.bubbleAt`, from the selection and the selected mark |
| `pickerAt` | `edit.ui.picker`; its place is derived: `Edit.pickerAt` |
| `bubblePress` `popSlide` `edSlide` `inkStroke` `moveFrom` | `edit.drag`: only one of them can be under way |
| `ownGrants` | `files.own` |
| `openFailed` | `files.failed` |
| `ftEdit` | `edit.box` |
| `inkSession` | `edit.ink` |
| `noteMode` | `edit.note` |
| `keepNote` | not needed: a click elsewhere is `Note.Event.clickAway` (`Edit.clickAway`) |
| `worker` `workerSrc` | not needed in the state: `Exec/Work.lean` holds the session and the number of its document |
| `workerNote` `workerStopNote` | `work.note` |
| `opening` | `files.opening` |
| `openSaid` | `chrome.status`; nothing overwrites it when the pages are laid out again |
| `srcSerial` | `files.serial` |
| `tiles` `tileWant` | `canvas.tiles` |
| `tileT0` | later: 30.11 adds a time to `canvas.tiles` if the status line keeps the words "tiles in N ms" |
| `tilesPut` `tileRenders` `tileNs` `tilesCancelled` | not needed: measurements of the Tk smoke runs |

New, because Tk's widgets held them: `overlay.findText`, `edit.noteText`, `chrome.field`, `chrome.gotoText`, `files.chooser`,
`files.question` and the like.

## 9. The new statements

The texts are in Appendix C. `LeanGtk.Proofs.x : LeanGtk.Spec.x` was checked at the pin for each theorem
named here.

| Statement | Composes | Status |
|---|---|---|
| `display_ops_local` | nothing from lean-gtk | elaborated, proved in general |
| `viewer_effects_monitored` | `window_runtime_footprint` (X11), `host_footprint` (macOS, Windows) | elaborated, proved for the stub; one link missing |
| `privileged_after_gesture`, clipboard | `window_runtime_authority` (X11), `host_authority` (macOS, Windows), `activation_gate`, `activation_trace` | elaborated, proved for the stub; "genuine event" on X11 needs a hypothesis, on macOS and Windows the text stops at "recorded" |
| `privileged_after_gesture`, links | none exists | not elaborated, because no lean-gtk theorem speaks about it; replaced by `link_after_confirmation` |
| `chooser_grant_is_selection` | `chooser_grant`, `chooser_path` | elaborated, proved for the stub |
| `panel_scene_eq_log` | none | elaborated, proved for the stub; stops at the returned log |
| `viewer_file_requests_allowed` (30.20, §9.6) | none | proved, if the answers are honest |

**One pattern for three systems (30.17c).** `SRC/LEAN/SPECS/MODELS/Systems.lean` has `System`: Linux, macOS and
Windows, each with its setup, its host and the program as its window gets it. The statements quantify over it. Where Linux has
a runtime of its own (`Windows.step`) there is a part for Linux and one for the other two (`Runtime.stepWith`).

### 9.1 `display_ops_local`

As D30 says. In addition, an operation on a connection uses one that `displayConnect n` returned earlier.
It follows from the monitor alone, so it holds for every program under the lean-gtk configuration.
"Local" is a matter of type: no operation takes a host name. That the interpreter turns `n` into the
local socket is trusted.

### 9.2 `viewer_effects_monitored`

Three parts: every event of the viewer is a host operation or one the handler may use, and each issued
one passed `Policy.check`; every application effect in an X11 turn is a command of the program; the same
for macOS and Windows.

**Differences from D30.**

* `embedded_effects` does not fit. It is about `App.Embed`, which no driver runs.
* **Missing link.** No theorem says that the X11 loop hands `jobs.effect` exactly the effects of the turn.
  `turn` and `carry` are private, so we cannot prove it from outside. lean-gtk lists it as missing
  under C-1 (`docs/property-map.md:293`). To ask of lean-gtk: a theorem about `XHost.run`, or public
  `turn` and `carry`.

The worker session uses `Op.fork`, which today's `App.reach_allOps` excludes. The version for 30.7
replaces "starts no task" by "each started task satisfies the same predicate":

```lean
def OpPred.Closed (P : OpPred) : Prop :=
  ∀ (β : Type) (o : Op β), P β o → (∀ t ∈ o.spawned, t.AllOps P) ∧ o.handlers = []
```

Elaborated, and `App.reach_allOps` is proved with it. The real viewer's predicate must allow `fork` only
for such programs (`Inside` in Appendix C).

### 9.3 `privileged_after_gesture`

**Clipboard.** Every clipboard write that reaches the host is a guarded command, with a
token the window's ledger recorded within the activation window: the program's own, or, since lean-gtk's #52 (30.54), the
copy or cut of a text field, which goes through the same check (`field_copy_gate`). A paste into a field is a read, which has no
check of a token; only the key in the field asks for it (`field_paste_private`). To get from "recorded" to "a genuine key
or pointer event", `activation_trace` needs the ledger to be `Activation.replay` of the window's history.
lean-gtk states this for neither runtime over a whole run (`docs/property-map.md:68`); it has the step for
one input of the single-window runtime (`host_activation`). So the X11 text carries it as a hypothesis, and the
macOS and Windows text stops at "recorded" (30.17c looked again: lean-gtk has no such theorem for its Win32 loop
either). On X11 the write is only bytes on the display connection, so
it is not visible as an `Op`. For Windows, `win_clipboard_asked` and `win_dialog_asked` reach the shim call, but only for one step
of the loop.

**Links: cannot be stated as D30 says.** `Cmd.openURI` is the command with the gesture check, and all
three hosts decline it. Our route, `Cmd.app`, has no check (`commands_closed`). What holds:

* the monitor: an address is opened only after the program reported its confirmation, once each;
* the program: `openLink a` is issued only for the confirm message while the question for `a` is shown
  (`link_after_confirmation`).

To ask of lean-gtk: an application effect that needs a `UserActivation`. A weaker help today: the confirm
message can carry a `UserActivation`, whose constructor is private, so only the runtime can have made it.

### 9.4 `chooser_grant_is_selection`

As D30 says, for the in-window chooser: the message is the confirmation of the current name, the path is
`s.candidate` of the chooser on screen, and it is the shown folder plus that name. On macOS and Windows
the paths come from native panels; there `Win.Dialog` has `win_dialog_asked` and `win_dialog_grant`.

### 9.5 `panel_scene_eq_log`

The scene contains `Menu.panelRows` of the log in the model, and that log is the one the last
`filesTouched` reply brought. **It cannot say that this is the monitor's log.** In the model of `App.Reach`
the value returned by any operation, `filesTouched` included, is arbitrary: the interpreter is trusted
for it. The Tk panel has the same limit. Closing it means changing `Step` in `Shell/Effect.lean`, on
which every reachability theorem rests; not proposed here.

### 9.6 `viewer_file_requests_allowed`

Not in Appendix C; task 30.20. That the monitor never refuses the viewer is false over `App.Reach`, where every answer is
arbitrary: `cliGrant` may return another grant than the monitor gave. The spec assumes honest answers (`HonestAnswer`: a grant
in a message is one that was given) and says that reads, writes, compares and lookups then name only grants given before, with
the right mode. It has three parts, because nothing proves that lean-gtk's loop hands over exactly the commands of the
program: the start; every command of `update` in every state that can be reached; and what carries out a command, for any
answer of the system and with anything else in between. The proof is in `Policy*.lean`: `Held` is the invariant of the files'
part of the state, `Good` goes through a program with what the monitor has given so far. The listings and choices of the
chooser, web addresses and the display are not covered and are only asserted by tests.

## 10. Changes to existing statements (the human's yes: 2026-12-27)

Carried out by 30.7b with exactly these texts; "present" below means before it.
`web_address_confirmed_tk` is a primary spec of its own.

For the Tk viewer, the inspector and the worker nothing changes: their configuration refuses every new
operation, so the new cases cannot occur (`other_toolkit_never_issued`, proved in the scratch).

### 10.1 `fs_ops_user_justified`: changes

Present text:

```lean
def fs_ops_user_justified : Prop :=
  ∀ {α : Type} (mc : MonitorConfig) (p : App α) (c : Config),
    App.Reach mc p c → ∀ (pre post : List Event) (e : Event),
    c.trace = pre ++ e :: post →
    (∀ g, e.readTarget = some g → ∃ e' ∈ pre, UserMint e' g) ∧
    (∀ g, e.writeTarget = some g →
      (∃ e' ∈ pre, UserMint e' g ∧ g.writable = true) ∨
      (∃ d, ∃ e' ∈ pre, UserMint e' d ∧ d.source = .cliOutput ∧
        isChildPath d.path g.path = true)) ∧
    (∀ path, e.metaTarget = some path → ∃ e' ∈ pre, path ∈ e'.metaNames) ∧
    (e.isFontRead = true → ∀ e' ∈ pre, e'.endsStartup = false) ∧
    (∀ t, e.confirmTarget = some t → ∃ e' ∈ pre, UserMint e' t)
```

Proposed: the same five parts, then two more.

```lean
    (∀ t, e.confirmTarget = some t → ∃ e' ∈ pre, UserMint e' t) ∧
    (∀ path, e.listTarget = some path → ∃ save start, ChooserShows pre save start path) ∧
    (e.isAuthorityRead = true → ∀ e' ∈ pre, e'.endsStartup = false)
```

The text also depends on `UserMint`, the list of events that give a permission. It gains two cases:

```lean
  | native (c : WindowCall) (r : c.Result) (g : Grant) :
      g ∈ c.mints r → UserMint (.ret (.window c) r) g
  | inWindow (a : WindowAnswer) (g : Grant) :
      g ∈ a.mints → UserMint (.issue (.windowAnswer a)) g
```

**For a reader.** Folders are listed only for an open file chooser, and the X authority file is read only
during start-up. In the new viewer a permission can also rest on the viewer's own report that the user
chose a file in a dialog the viewer drew; that this report is true is a separate theorem about that
program (`chooser_grant_is_selection`), and for a dropped file on Linux it is not proved.

### 10.2 `fs_ops_covered`: changes

Present text:

```lean
def fs_ops_covered : Prop :=
  ∀ {α : Type} (o : Op α),
    (o.cap = .fsRead ∨ o.cap = .fsWrite ∨ o.cap = .fsMeta) →
    (Event.issue o).readTarget.isSome ∨ (Event.issue o).writeTarget.isSome ∨
      (Event.issue o).metaTarget.isSome ∨ (Event.issue o).isFontRead
```

Proposed conclusion:

```lean
    (Event.issue o).readTarget.isSome ∨ (Event.issue o).writeTarget.isSome ∨
      (Event.issue o).metaTarget.isSome ∨ (Event.issue o).isFontRead ∨
      (Event.issue o).listTarget.isSome ∨ (Event.issue o).isAuthorityRead
```

**For a reader.** The complete list of kinds of file access gets two more entries: listing a folder for
the file chooser, and reading the X authority file at start-up.

### 10.3 `filesTouched_eq_fsOps`: no change

`c.mon.log = c.trace.flatMap Event.files` stays word for word. The log gains two kinds of entries, so
only the docstring needs a line.

### 10.4 `web_address_confirmed`: changes (not foreseen in D30)

D30 (3) says `OpeningLinks` stays. Its first part names the operation of the Tk dialog, which the new
viewer cannot use.

Present first part, then proposed:

```lean
    Event.ret (Op.askUri address) .openInBrowser ∈ pre ∧ …

    (Event.ret (Op.askUri address) .openInBrowser ∈ pre ∨
      Event.issue (Op.windowAnswer (.link address)) ∈ pre) ∧ …
```

The other parts stay. **For a reader.** In the new viewer the confirmation is the viewer's own report that
the user agreed in its window, not the answer of a dialog outside the program. The present text stays
true word for word for the existing executables (`web_address_confirmed_tk`, proved in the scratch) and
can be kept as a second statement with the hypothesis `mc.toolkit = .tk`.

### 10.5 What 30.7 can do before the yes

| Before | After |
|---|---|
| capability `display`; `Toolkit` and the gate; `EnvKey.display` | `listDir`, `startupAuthority`, the two `FileKind`s |
| the display operations; `window` with calls that give no grant | `windowAnswer` |
| `chooserBegin`, `chooserEnd` and the chooser state | the grants of `macTransfer`, `winChosen`, `winFiles` |
| `display_ops_local`; `reach_allOps` for programs that fork | the changed statements |

The left column leaves the four texts and `UserMint` as they are. It is enough for a window that shows a
file named on the command line, on a display that asks for no cookie.

## 11. Open points

| Point | Who |
|---|---|
| Yes or no to §10.1, §10.2 and §10.4 | the human |
| Links: accept `link_after_confirmation`, or wait for an activation-checked effect in lean-gtk | the human |
| A separate folder for specs that name `LeanGtk` (§2.4) | the human, with 30.19's file list |
| Theorem from the runtime's effects to `jobs.effect`, and that a ledger is a replay of the input | lean-gtk |
| Speed of the carrier with real frames: not measured | 30.9 |

## Appendix A. `Shell/Gui/Host.lean`

Elaborated as printed, with `Effect30` standing for the extended `Shell/Effect.lean`.

```lean
import Effect30
import LeanGtk.Backend.X11.Host
import LeanGtk.Backend.Mac.Loop
import LeanGtk.Backend.Win.Loop
import LeanGtk.Driver.Fonts
namespace LeanPdf.Shell.Gui.Host
open LeanPdf.Shell.Effect30
open LeanGtk (Program Result LayoutFonts FontDirectory Instant Duration)

/-- One request of a lean-gtk host. -/
inductive Req (ε : Type) : Type where
  | mono | random (n : Nat) | defaultDisplay | authority (n : Nat)
  | connect (n : Nat) | read (d : DisplayId) (most : Nat)
  | write (d : DisplayId) (b : ByteArray) (off : Nat)
  | wait (d : DisplayId) (w : Bool) (ns : Option Nat) | close (d : DisplayId)
  | reserve (n : Nat) | fill (m : ShmId) (off : Nat) (b : ByteArray)
  | attach (d : DisplayId) (m : ShmId) (b : ByteArray)
  | window (c : WindowCall)
  | effect (e : ε)

abbrev Req.Answer {ε : Type} (ρ : Type) : Req ε → Type
  | .mono => Nat | .random _ => ByteArray | .defaultDisplay => Option String
  | .authority _ => Authority | .connect _ => DisplayId | .read .. => Option ByteArray
  | .write .. => Nat | .wait .. => DisplayReady | .close _ => Unit | .reserve _ => ShmId
  | .fill .. => Unit | .attach .. => Nat | .window c => c.Result | .effect _ => Option ρ

/-- A program tree over `Req`, in `Type` because no constructor quantifies over a type. -/
inductive Tree (ε ρ α : Type) : Type where
  | pure (a : α)
  | ask (r : Req ε) (k : Except IO.Error (r.Answer ρ) → Tree ε ρ α)

variable {ε ρ : Type}
def Tree.bind {α β : Type} : Tree ε ρ α → (α → Tree ε ρ β) → Tree ε ρ β
  | .pure a, f => f a
  | .ask r k, f => .ask r fun x => (k x).bind f
instance : Monad (Tree ε ρ) where pure := .pure; bind := .bind
instance : MonadFinally (Tree ε ρ) where
  tryFinally' x f := do let a ← x; let b ← f (some a); return (a, b)

/-- The host monad: errors and the task registry `S` over the tree. -/
abbrev Host (ε ρ S : Type) := ExceptT IO.Error (StateT S (Tree ε ρ))
example (S : Type) : Monad (Host ε ρ S) := inferInstance
example (S : Type) : MonadFinally (Host ε ρ S) := inferInstance
example (S : Type) : MonadExceptOf IO.Error (Host ε ρ S) := inferInstance
#check (Host : Type → Type → Type → Type → Type)

/-- The one operation of the monitor that a request stands for; an effect goes to `h`. -/
def Req.perform (h : ε → App (Option ρ)) : (r : Req ε) → App (r.Answer ρ)
  | .mono => .op .monoNanos | .random n => .op (.randomBytes n)
  | .defaultDisplay => .op (.getEnv .display) | .authority n => .op (.startupAuthority n)
  | .connect n => .op (.displayConnect n) | .read d n => .op (.displayRead d n)
  | .write d b o => .op (.displayWrite d b o) | .wait d w ns => .op (.displayWait d w ns)
  | .close d => .op (.displayClose d) | .reserve n => .op (.displayReserve n)
  | .fill m o b => .op (.displayFill m o b) | .attach d m b => .op (.displayAttach d m b)
  | .window c => .op (.window c) | .effect e => h e

def Tree.toApp (h : ε → App (Option ρ)) {α : Type} : Tree ε ρ α → App α
  | .pure a => .pure a
  | .ask r k => .bind (.tryCatch (.bind (r.perform h) fun x => .pure (.ok x)) fun e => .pure (.error e))
      fun x => (k x).toApp h

def Host.toApp {S : Type} (h : ε → App (Option ρ)) (s : S) {α : Type} (x : Host ε ρ S α) : App α :=
  .bind ((x.run.run s).toApp h) fun r => match r.1 with
    | .ok a => .pure a
    | .error e => .throw e

variable {S : Type}
def ask (r : Req ε) : Host ε ρ S (r.Answer ρ) :=
  fun s => Tree.ask r fun x => .pure (x, s)
def checked {α : Type} : Result α → Host ε ρ S α
  | .ok a => pure a
  | .error e => throw (.userError (toString e))

/-- Turns of a host loop before it gives up: 2⁶². -/
def turns : Nat := 4611686018427387904
def drive {α β : Type} (step : α → Host ε ρ S (Sum β α)) : Nat → α → Host ε ρ S β
  | 0, _ => throw (.userError "the window loop reached its turn limit")
  | n + 1, a => do
    match ← step a with
    | .inl b => return b
    | .inr a => drive step n a

def ready (r : DisplayReady) : LeanGtk.Driver.Posix.Ready :=
  ⟨r.readable, r.writable, r.hangup, r.error, r.interrupted⟩

def jobs {μ : Type} : LeanGtk.Backend.Jobs.Ops (Host ε ρ S) μ ε ρ (Unit → μ) where
  effect e := ask (.effect e)
  launch job := pure job
  check job := return some (job ())
  cancel _ := pure ()

abbrev Reg (μ ρ : Type) := LeanGtk.Driver.XHost.Registry μ ρ (Unit → μ)

open LeanGtk.Driver in
def x11 {μ : Type} (fonts : LayoutFonts .default) :
    XHost.Ops (Host ε ρ (Reg μ ρ)) DisplayId μ ε ρ (Unit → μ) where
  checked := checked
  attempt x := tryCatch (Except.ok <$> x) fun e => return .error (.protocol "display" (toString e))
  defaultDisplay := return (← ask .defaultDisplay).getD ""
  credentials n _ := do let a ← ask (.authority n); return (a.name, a.data)
  startupFonts _ := return fonts
  display n use := do
    let d ← ask (.connect n)
    tryFinally (use d) (ask (.close d))
  clock := ask .mono
  entropy := return (← ask (.random 16)).extract 0 16
  read d n := ask (.read d n)
  write d b o := ask (.write d b o)
  checkedWrite _ _ _ _ := throw (.userError "no second connection")
  poll d w ms := return ready (← ask (.wait d w (ms.map (· * 1000000))))
  pair _ _ _ _ _ := throw (.userError "no second connection")
  wait d w ns := return ready (← ask (.wait d w ns))
  waitPair _ _ _ _ _ := throw (.userError "no second connection")
  close d := ask (.close d)
  peer _ use := use (.error (.unsupported "a second connection"))
  jobs := jobs
  get := getThe (Reg μ ρ)
  save := set
  drive a step := drive step turns a
  reserve := some fun n => do
    let m ← ask (.reserve n)
    return { fill := fun o b => ask (.fill m o b), attach := fun d b => ask (.attach d m b) }

def mac {μ : Type} : LeanGtk.Mac.Loop.Ops (Host ε ρ S) μ ε ρ (Unit → μ) where
  now := ask (.window .macNow)
  openWindow w h t := ask (.window (.macOpen w h t))
  configure s := ask (.window (.macConfigure s.title s.least.1 s.least.2 s.most.1 s.most.2))
  closeWindow := ask (.window .macClose)
  next ms := ask (.window (.macNext ms))
  present w h p := ask (.window (.macPresent w h p))
  readback w h b := ask (.window (.macReadback w h b))
  jobs := jobs

def macSurfaces : LeanGtk.Mac.Surfaces.Ops (Host ε ρ S) where
  inUse := ask (.window .macSurfacesInUse)
  create s w h := ask (.window (.macSurfaceCreate s w h))
  write s r b := ask (.window (.macSurfaceWrite s r b))
  assign s := ask (.window (.macSurfaceShow s))
  clear := ask (.window .macSurfacesClear)

def macTransfer : LeanGtk.Mac.Service.TransferCall → UInt32 → Host ε ρ S ByteArray :=
  LeanGtk.Mac.Service.transfer (m := Host ε ρ S) fun op n t b cap =>
    NativeChoice.reply <$> ask (.window (.macTransfer op n t b cap))

def num (x : Int) : UInt32 := (Int32.ofInt x).toUInt32
def win {μ : Type} : LeanGtk.Win.Loop.Ops (Host ε ρ S) μ ε ρ (Unit → μ) where
  now := ask (.window .winNow)
  openWindow w h t := ask (.window (.winOpen w h t))
  configure s := ask (.window (.winConfigure s.title s.least.1 s.least.2 s.most.1 s.most.2 s.full))
  closeWindow := ask (.window .winClose)
  next ns := ask (.window (.winNext ns))
  present w h r b := ask (.window (.winPresent w h r b))
  readback w h := ask (.window (.winReadback w h))
  copy u t := ask (.window (.winCopy u t))
  paste n := ask (.window (.winPaste n))
  files n := return (← ask (.window (.winFiles n)) : Option NativeDrop).map (·.reply)
  dialog n d t := ask (.window (.winDialog n (LeanGtk.Win.Dialog.mode d.mode) d.title t))
  chosen := return (← ask (.window .winChosen) : Option NativeChoice).map (·.reply)
  appearance := ask (.window .winAppearance)
  ime a := ask (.window (.winIme a.serial (num a.caret.x0) (num a.caret.y0) (num a.caret.x1) (num a.caret.y1)))
  publish n rows := ask (.window (.winPublish n rows))
  request := ask (.window .winRequest)
  jobs := jobs

variable {σ μ : Type}
/-- Linux: the whole host as one `App` program. -/
def runX11 (fonts : LayoutFonts .default) (h : ε → App (Option ρ)) (p : Program σ μ ε ρ)
    (cfg : LeanGtk.Driver.Config) : App LeanGtk.Driver.Stats :=
  Host.toApp h ({} : Reg μ ρ) do
    tryFinally (LeanGtk.Driver.XHost.connect (x11 fonts) p cfg .ordinary .display)
      (do (← getThe (Reg μ ρ)).cleanup (x11 (ε := ε) fonts).jobs)

/-- The loop of the two native shims: the last completed state is kept in `S` for the cleanup. -/
def native {A B : Type} (a : A) (step : A → Host ε ρ A (Result (Sum B A))) (cleanup : A → Host ε ρ A Unit)
    (h : ε → App (Option ρ)) : App B :=
  Host.toApp h a do
    tryFinally (drive (fun s => do
      match ← checked (← step s) with
      | .inl b => return .inl b
      | .inr s => set s; return .inr s) turns a) (do cleanup (← getThe A))

def runMac (h : ε → App (Option ρ)) (s : LeanGtk.Mac.Loop.State σ μ ε ρ (Unit → μ) .default) :
    App LeanGtk.Mac.Loop.Stats :=
  native s (fun s => LeanGtk.Mac.Loop.perform mac s
      (some (LeanGtk.Mac.Service.send fun n rows => ask (.window (.macService n rows))))
      (some macTransfer) (some fun n rows => ask (.window (.macAccessibility n rows))) (some macSurfaces))
    (LeanGtk.Mac.Loop.cleanup mac) h

def runWin (h : ε → App (Option ρ)) (s : LeanGtk.Win.Loop.State σ μ ε ρ (Unit → μ) .default) :
    App LeanGtk.Win.Loop.Stats :=
  native s (LeanGtk.Win.Loop.perform win) (LeanGtk.Win.Loop.cleanup win) h
end LeanPdf.Shell.Gui.Host
```

## Appendix B. Additions to `Shell/Effect.lean`

Types:

```lean
/-- Which window toolkit an executable has. `tk` is also the value of the programs without a
window (the worker, the inspector). -/
inductive Toolkit where
  /-- Tcl/Tk, or no window. -/
  | tk
  /-- lean-gtk. -/
  | leanGtk
  deriving DecidableEq, Repr

/-- An open connection to the local display server (an index into the interpreter's table). -/
structure DisplayId where
  /-- The index. -/
  id : Nat
  deriving DecidableEq, Repr

/-- A block of memory shared with the display server. -/
structure ShmId where
  /-- The index. -/
  id : Nat
  deriving DecidableEq, Repr

/-- What a wait on a display connection found. All false: the time is over. -/
structure DisplayReady where
  readable : Bool
  writable : Bool
  hangup : Bool
  error : Bool
  interrupted : Bool
  deriving DecidableEq, Repr

/-- The X credentials: the file read, if any, and the name and data of the cookie. -/
structure Authority where
  path : Option String
  name : ByteArray
  data : ByteArray

/-- One entry of a listed folder. -/
structure DirEntry where
  name : String
  isDir : Bool
  deriving DecidableEq, Repr

/-- A path that a native panel returned: the raw reply for lean-gtk, and the path that the
interpreter read out of it. -/
structure NativeChoice where
  reply : ByteArray
  path : Option String
  save : Bool

/-- The names of a native file drop, raw and decoded. -/
structure NativeDrop where
  reply : ByteArray
  paths : List String

/-- `name` in the folder `dir`, as lean-gtk's `FileChooser.child`. -/
def childPath (dir name : String) : String :=
  dir ++ (if dir.endsWith "/" then "" else "/") ++ name

/-- Whether `p` is `q` or a folder above it, compared as text. -/
def isAbove (p q : String) : Bool := p == q || p == "/" || q.startsWith (p ++ "/")

/-- The file chooser that the viewer draws in its own window. -/
structure Chooser where
  /-- A save dialog. -/
  save : Bool
  /-- The first folder and the folders seen in listings. -/
  folders : List String
  /-- The folders listed. -/
  listed : List String := []
  /-- The files seen in listings. -/
  files : List String := []
  deriving Repr

/-- A chooser may list a folder it knows, or one above it. -/
def Chooser.mayList (c : Chooser) (p : String) : Bool := c.folders.any (isAbove p)

/-- The answer of the user to a question that the viewer drew in its own window. -/
inductive WindowAnswer where
  /-- The file confirmed in the open chooser. -/
  | opened (path : String)
  /-- The file confirmed in the save chooser. -/
  | saved (path : String)
  /-- A file dropped on the window (X11: the name comes from the display connection). -/
  | dropped (path : String)
  /-- Writing into this file is confirmed. -/
  | overwrite (target : Grant)
  /-- Opening this web address is confirmed. -/
  | link (address : String)
  deriving DecidableEq, Repr

/-- The grants of an answer. -/
def WindowAnswer.mints : WindowAnswer → List Grant
  | .opened p => [⟨p, .openDialog⟩]
  | .saved p => [⟨p, .saveDialog⟩]
  | .dropped p => [⟨p, .drop⟩]
  | .overwrite t => [⟨t.path, .confirmed⟩]
  | .link _ => []

/-- For traces. -/
def WindowAnswer.label : WindowAnswer → String
  | .opened p => s!"opened {p}"
  | .saved p => s!"saved {p}"
  | .dropped p => s!"dropped {p}"
  | .overwrite t => s!"overwrite {t.path}"
  | .link a => s!"link {a}"

/-- The calls of lean-gtk's macOS and Windows window shims, one constructor per function. -/
inductive WindowCall where
  | macNow
  | macOpen (w h : UInt32) (title : String)
  | macConfigure (title : String) (minW minH maxW maxH : UInt32)
  | macClose
  | macNext (ms : UInt32)
  | macPresent (w h : UInt32) (pixels : ByteArray)
  | macReadback (w h budget : UInt32)
  | macSurfacesInUse
  | macSurfaceCreate (slot w h : UInt32)
  | macSurfaceWrite (slot row : UInt32) (rows : ByteArray)
  | macSurfaceShow (slot : UInt32)
  | macSurfacesClear
  | macService (revision : UInt64) (rows : Array (String × Array (String × UInt32 × Bool)))
  | macAccessibility (revision : UInt64) (rows : Array (ByteArray × String × String))
  | macTransfer (op : UInt32) (serial expiry : UInt64) (data : ByteArray) (cap : UInt32)
  | winNow
  | winOpen (w h : UInt32) (title : String)
  | winConfigure (title : String) (minW minH maxW maxH : UInt32) (full : Bool)
  | winClose
  | winNext (ns : UInt64)
  | winPresent (w h row : UInt32) (rows : ByteArray)
  | winReadback (w h : UInt32)
  | winCopy (units : ByteArray) (deadline : UInt64)
  | winPaste (most : Nat)
  | winFiles (serial : UInt32)
  | winDialog (serial mode : UInt32) (title : String) (deadline : UInt64)
  | winChosen
  | winAppearance
  | winIme (serial x0 y0 x1 y1 : UInt32)
  | winPublish (revision : UInt64) (rows : Array (ByteArray × String × String))
  | winRequest

/-- The answer type of a window call. -/
def WindowCall.Result : WindowCall → Type
  | .macNow | .winNow => Nat
  | .macOpen .. | .macConfigure .. | .macClose | .macPresent .. | .macSurfacesClear | .macService .. | .macAccessibility ..
  | .winOpen .. | .winConfigure .. | .winClose | .winPresent .. | .winDialog .. | .winIme ..
  | .winPublish .. => Unit
  | .macNext _ | .winNext _ | .winPaste _ | .winRequest => Option ByteArray
  | .macReadback .. | .winReadback .. | .winAppearance => ByteArray
  | .macSurfacesInUse | .macSurfaceCreate .. | .macSurfaceWrite .. | .macSurfaceShow _ => UInt32
  | .winCopy .. => Bool
  | .macTransfer .. => NativeChoice
  | .winChosen => Option NativeChoice
  | .winFiles _ => Option NativeDrop

/-- The grant of a native panel's answer. -/
def NativeChoice.mints (c : NativeChoice) : List Grant :=
  c.path.toList.map (⟨·, if c.save then .saveDialog else .openDialog⟩)

/-- The grants of a native panel (on macOS code 6, the poll of a panel) or a native file drop: what
the interpreter returned. -/
def WindowCall.mints : (c : WindowCall) → c.Result → List Grant
  | .macTransfer op .. => fun r => if op = 6 then NativeChoice.mints r else []
  | .winChosen => fun r => match r with
    | some c => c.mints
    | none => []
  | .winFiles _ => fun r => match r with
    | some d => d.paths.map (⟨·, .drop⟩)
    | none => []
  | _ => fun _ => []
```

Constructors of `Op`:

```lean
  /-- The X credentials for local display `n`; only during startup. -/
  | startupAuthority (n : Nat) : Op Authority
  /-- The entries of a folder that the open file chooser may show; `none`: it cannot be read. -/
  | listDir (path : String) : Op (Option (List DirEntry))
  /-- The viewer shows a file chooser in its own window, starting at `start`. -/
  | chooserBegin (save : Bool) (start : String) : Op Unit
  /-- The chooser is gone. -/
  | chooserEnd : Op Unit
  /-- The program states what the user answered in the viewer's own window. -/
  | windowAnswer (a : WindowAnswer) : Op Unit
  /-- Connect to the local display server number `n`. No operation can name a host. -/
  | displayConnect (n : Nat) : Op DisplayId
  /-- Read at most `most` bytes; `none`: try again, empty: the server is gone. -/
  | displayRead (d : DisplayId) (most : Nat) : Op (Option ByteArray)
  /-- Write from `offset` on; the number of bytes taken. -/
  | displayWrite (d : DisplayId) (bytes : ByteArray) (offset : Nat) : Op Nat
  /-- Wait at most `ns` nanoseconds (`none`: no limit). -/
  | displayWait (d : DisplayId) (writable : Bool) (ns : Option Nat) : Op DisplayReady
  /-- Close the connection. -/
  | displayClose (d : DisplayId) : Op Unit
  /-- A block of shared memory. -/
  | displayReserve (size : Nat) : Op ShmId
  /-- Copy bytes into a block. -/
  | displayFill (m : ShmId) (offset : Nat) (bytes : ByteArray) : Op Unit
  /-- Send a packet with the block's descriptor. -/
  | displayAttach (d : DisplayId) (m : ShmId) (packet : ByteArray) : Op Nat
  /-- A call of the macOS or Windows window shim. -/
  | window (c : WindowCall) : Op c.Result
```

What events do to the monitor:

```lean
/-- The home folder an event reads from the environment. -/
def Op.retHome : {α : Type} → Op α → α → List String
  | _, .getEnv .home => fun r => r.toList
  | _, _ => fun _ => []

/-- See `Op.retHome`. -/
def Event.homes : Event → List String
  | .ret o r => o.retHome r
  | _ => []

/-- The display connection an event opens. -/
def Op.retDisplay : {α : Type} → Op α → α → List DisplayId
  | _, .displayConnect _ => fun d => [d]
  | _, _ => fun _ => []

/-- See `Op.retDisplay`. -/
def Event.displays : Event → List DisplayId
  | .ret o r => o.retDisplay r
  | _ => []

/-- What a listing adds to the chooser. -/
def Op.retListed : {α : Type} → Op α → α → Chooser → Chooser
  | _, .listDir p => fun r c => match r with
    | none => c
    | some es => { c with
        listed := c.listed ++ [p]
        folders := c.folders ++ (es.filter (·.isDir)).map (childPath p ·.name)
        files := c.files ++ (es.filter (!·.isDir)).map (childPath p ·.name) }
  | _, _ => fun _ c => c

/-- What an issued operation does to the chooser. -/
def Op.chooserIssue {α : Type} (c : Option Chooser) : Op α → Option Chooser
  | .chooserBegin save start => some { save, folders := [start] }
  | .chooserEnd | .windowAnswer (.opened _) | .windowAnswer (.saved _) => none
  | _ => c

/-- The chooser after an event. -/
def Event.chooserAfter (c : Option Chooser) : Event → Option Chooser
  | .issue o => o.chooserIssue c
  | .ret o r => c.map (o.retListed r)
  | _ => c
```

The gate, the check of answers and the new rules:

```lean
/-- The toolkit an operation belongs to; `none`: any program. -/
def Op.toolkit? {α : Type} : Op α → Option Toolkit
  | .uiInit | .tcl _ | .tclScript _ | .photoPut .. | .uiSetHandler _ | .uiMainLoop | .uiQuit
  | .askOpen _ | .askSave _ | .takeDrop | .askChoice .. | .askUri _ => some .tk
  | .getEnv k => if k == .display then some .leanGtk else none
  | .startupAuthority _ | .listDir _ | .chooserBegin .. | .chooserEnd
  | .windowAnswer _ | .displayConnect _ | .displayRead .. | .displayWrite .. | .displayWait ..
  | .displayClose _ | .displayReserve _ | .displayFill .. | .displayAttach .. | .window _ =>
    some .leanGtk
  | _ => none

/-- Whether a program with toolkit `t` may ask for `o` at all. -/
def Op.fits {α : Type} (o : Op α) (t : Toolkit) : Bool :=
  match o.toolkit? with
  | some k => k == t
  | none => true

/-- Whether the chooser, the grants and the address allow this answer. -/
def Monitor.mayAnswer (s : Monitor) : WindowAnswer → Bool
  | .opened p => s.chooser.any fun c => !c.save && c.files.contains p
  | .saved p => s.chooser.any fun c => c.save && c.listed.any fun d =>
      isChildPath (if d.endsWith "/" then (d.dropEnd 1).toString else d) p
  | .dropped p => !s.displays.isEmpty && p.startsWith "/"
  | .overwrite t => s.grants.contains t
  | .link a => App.Links.openable a

-- new cases of `Policy.rule`, before the last one
  | _, .startupAuthority _ => .need s.startup "X authority read after startup"
  | _, .chooserBegin _ start =>
    .need (s.metaPaths.contains start || s.homes.contains start) s!"chooser at {start}: not a known folder"
  | _, .listDir p => .need (s.chooser.any (·.mayList p)) s!"listing of {p}: no chooser shows it"
  | _, .windowAnswer a => .need (s.mayAnswer a) s!"answer {a.label}: not offered"
  | _, .displayRead d _ | _, .displayWrite d .. | _, .displayWait d .. | _, .displayClose d
  | _, .displayAttach d .. => .need (s.displays.contains d) "not a display connection"

def Policy.check (s : Monitor) {α : Type} (o : Op α) : Decision :=
  if o.fits s.cfg.toolkit then Policy.rule s o
  else .refuse "not an operation of this program's window toolkit"
```

Definitions used by the statements of §10:

```lean
/-- The folder an issued listing names. -/
def Event.listTarget : Event → Option String
  | .issue (.listDir p) => some p
  | _ => none

/-- Whether the event issues the read of the X authority file. -/
def Event.isAuthorityRead : Event → Bool
  | .issue (.startupAuthority _) => true
  | _ => false

/-- Whether the event opens or closes a file chooser in the viewer's window. -/
def Event.turnsChooser : Event → Bool
  | .issue (.chooserBegin ..) | .issue .chooserEnd | .issue (.windowAnswer (.opened _))
  | .issue (.windowAnswer (.saved _)) => true
  | _ => false

/-- `k` is the first folder of a chooser, or a folder that a listing in `mid` showed. -/
def FolderShown (start : String) (mid : List Event) (k : String) : Prop :=
  k = start ∨ ∃ q es x, Event.ret (.listDir q) (some es) ∈ mid ∧ x ∈ es ∧ x.isDir = true ∧
    k = childPath q x.name

/-- After `pre` a file chooser is open in the viewer's window: `chooserBegin save start`
was issued and no chooser was opened or closed since. `path` is a folder it knows, or one above. -/
def ChooserShows (pre : List Event) (save : Bool) (start path : String) : Prop :=
  ∃ before mid, pre = before ++ .issue (.chooserBegin save start) :: mid ∧
    (∀ e' ∈ mid, e'.turnsChooser = false) ∧ ∃ k, FolderShown start mid k ∧ isAbove path k = true
```

Proof hints. `chooser_from_trace` (the monitor's chooser comes from the trace since `chooserBegin`) goes
by induction on the reversed trace. Match `.getEnv k` and test `k` inside the case: a pattern
`.getEnv .display` beside a catch-all makes `simp` fail with "failed to solve overlap assumption".

## Appendix C. The new statements

`Msg`, `Fx`, `update`, `program` are those of `Shell/Gui/`; `Model` has the fields `chooser`, `link` and
`log`. Each `def` is the body of a primary spec.

```lean
/-- The operations of the window of the lean-gtk viewer. -/
def Op.isDisplayOp {α : Type} : Op α → Bool
  | .displayConnect _ | .displayRead .. | .displayWrite .. | .displayWait .. | .displayClose _
  | .displayReserve _ | .displayFill .. | .displayAttach .. | .window _
  | .chooserBegin .. | .chooserEnd | .windowAnswer _ => true
  | _ => false
/-- The connection an operation uses. -/
def Op.usesDisplay {α : Type} : Op α → Option DisplayId
  | .displayRead d _ | .displayWrite d .. | .displayWait d .. | .displayClose d
  | .displayAttach d .. => some d
  | _ => none

def Spec.display_ops_local : Prop :=
  ∀ {α β : Type} (mc : MonitorConfig) (p : App α) (c : Config), mc.toolkit = .leanGtk →
    App.Reach mc p c → ∀ (pre post : List Event) (o : Op β), c.trace = pre ++ .issue o :: post →
    (o.cap = .ui ∨ o.cap = .display → o.isDisplayOp = true) ∧
    ∀ d, o.usesDisplay = some d → ∃ n : Nat, Event.ret (.displayConnect n) d ∈ pre

/-- Operations a request of the lean-gtk host stands for. -/
def HostOp : OpPred := fun _ o => match o with
  | .getEnv k => k = .display
  | .monoNanos | .randomBytes _ | .startupAuthority _ | .displayConnect _
  | .displayRead .. | .displayWrite .. | .displayWait .. | .displayClose _ | .displayReserve _
  | .displayFill .. | .displayAttach .. | .window _ => True
  | _ => False

/-- `o` belongs to a set of operations that satisfy `Q` and that is closed under starting tasks:
the program of a task it starts consists of such operations again. No Tk handler. -/
def Inside (Q : OpPred) : OpPred := fun β o => ∃ R : OpPred,
  (∀ γ (o' : Op γ), R γ o' → Q γ o' ∧ o'.handlers = [] ∧ ∀ t ∈ o'.spawned, t.AllOps R) ∧ R β o

/-- Every operation the lean-gtk host and the effect handler issue. -/
def ViewerOp (allowed : OpPred) : OpPred := fun β o => HostOp β o ∨ allowed β o

def Spec.viewer_effects_monitored (viewer : App Unit) (allowed : OpPred) : Prop :=
  (∀ (mc : MonitorConfig) (c : Config), App.Reach mc viewer c →
    (∀ e ∈ c.trace, e.OpSat (ViewerOp allowed)) ∧
    ∀ {β : Type} (pre post : List Effect30.Event) (o : Op β), c.trace = pre ++ .issue o :: post →
      Policy.check (pre.foldl Monitor.after (Monitor.init mc)) o = .allow) ∧
  (∀ (lim : LeanGtk.Limits) (mode : Runtime.Mode Msg) (m : Windows.Machine Model Msg Fx Reply lim) input next out,
    Windows.step program m input mode = .ok (next, out) → ∀ x ∈ out.effects,
      (x.1, Cmd.app x.2.2) ∈ m.waiting ∨
      Cmd.app x.2.2 ∈ (Windows.folded mode program m.state.model out.processed).commands) ∧
  (∀ (lim : LeanGtk.Limits) (mode : Runtime.Mode Msg) (s : Runtime.State Model Msg lim) input commands,
    let o := (Runtime.stepWith mode program s input commands).2
    o.effects = (o.records.filterMap fun r => Commands.effect? r.request).toArray)

def Spec.privileged_after_gesture_x11 : Prop :=
  ∀ (lim : LeanGtk.Limits) (mode : Runtime.Mode Msg) (m : Windows.Machine Model Msg Fx Reply lim) input next out,
    Windows.step program m input mode = .ok (next, out) → m.clipboard = none →
    ∀ x, x ∈ out.records.toList ∨ x ∈ next.clipboard.toList →
    ∀ token text, x.2.request = .privileged token (.clipboardWrite text) →
      x.2.command = .clipboardWrite token text ∧
      ∃ t route, Windows.Admitted m t ∧ t.judge program x.1 = some route ∧
        (∃ time, route.activation.Recorded token time ∧ time ≤ route.activation.now ∧
          route.activation.now ≤ time + lim.activationWindow) ∧
        ∀ history : List (Activation.Action Msg Fx),
          route.activation = Activation.replay lim history →
          ∃ time, Activation.Issued lim history token time ∧
            route.activation.now ≤ time + lim.activationWindow

def Spec.privileged_after_gesture_native : Prop :=
  ∀ (lim : LeanGtk.Limits) (mode : Runtime.Mode Msg) (s : Runtime.State Model Msg lim) input commands,
    let ledger := (Host.drain (Runtime.receiveInput program s input).state).state.route.activation
    ∀ r ∈ (Runtime.stepWith mode program s input commands).2.records,
    ∀ token text, r.request = .privileged token (.clipboardWrite text) →
      r.command = .clipboardWrite token text ∧
      ∃ time, ledger.Recorded token time ∧ time ≤ ledger.now ∧ ledger.now ≤ time + lim.activationWindow

/-- The part about links that can be stated. -/
def Spec.link_after_confirmation : Prop :=
  ∀ (msg : Msg) (m : Model) (address : String),
    Cmd.app (.openLink address) ∈ (update msg m).2 → msg = .linkConfirm ∧ m.link = some address

def Spec.chooser_grant_is_selection : Prop :=
  ∀ (msg : Msg) (m : Model) (a : WindowAnswer) (path : String), a = .opened path ∨ a = .saved path →
    Cmd.app (.answer a) ∈ (update msg m).2 →
    ∃ s entries, m.chooser = some s ∧ msg = .chooser (.user s.ticket (.confirm s.name)) ∧
      s.candidate = some path ∧ s.listing = .ready entries ∧
      (s.ticket.dialog.mode ≠ .directory → path = childPath s.ticket.directory s.name) ∧
      (a = .saved path ↔ s.ticket.dialog.mode = .saveFile)

def Spec.panel_scene_eq_log : Prop :=
  ∀ (m : Model), program.scene m = Window "LeanPDF" (filesView (App.Menu.panelRows m.log)) ∧
    ∀ log, (update (.filesTouched log) m).1.log = log
```
