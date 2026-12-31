# Windows verification on a machine (Phase 21)

> **Phase 23 name history.** This record uses the original names SafePDF, `safe-pdf` and `SafePdf*` for today’s LeanPDF, `leanpdf` and `LeanPdf*`.
> Its environment variables `SAFEPDF_*` are today’s `LEANPDF_*` (for example `LEANPDF_TIME_SCALE=3 lake exe tests`);
> LeanPDF no longer reads the old prefix.

What was checked by hand on a Windows machine, as opposed to GitHub's Windows runner (ledger
Phase 21, milestone M21). The machine: Windows 11 Pro Insider Preview, build 26300 (26H2),
**ARM64**, a QEMU virtual machine, 4 cores, 8 GB RAM. The x86_64 build runs there under x64
emulation. The viewer was the staged build in `C:\safepdf-tools\stage\bin`. It was built on
2026-12-15 from branch `phase-20-windows-port` at `a010dc4`, plus the uncommitted 21.5b change
(the worker under x64 emulation, ledger Decisions 2026-12-15 (21.5b)).

## Interactive viewer check (row 21.2b), 2026-12-15

The human ran the check on 2026-12-15 and reported, in their words: "I ran the manual tests and
everything looks good". The lines below carry that one summary; no defect was reported for any
of them. The report did not name the files used or whether pages rendered in the viewer's own
process (`SAFEPDF_VIEWER_WORKER=0`) or through the confined worker, which started on this machine
the same day (row 21.5b). The one file the human named earlier,
`Frege - The Thought a Logical Inquiry.pdf` (a JSTOR scan), showed gray placeholders for its page
scans in that SafePDF build. It predated [LeanPDF's JBIG2 support](jbig2-pages.md).
This file is outside the [pinned comparison inventory](../TEST/differential/jbig2/inventory.json).
This record does not establish how the current viewer renders it.

| Check | How | Result (ok / defect) | Notes |
|---|---|---|---|
| Open a file | Ctrl+O, or the path on the command line | ok | the human's summary |
| Scroll through it | wheel, scroll bar | ok | the human's summary |
| Zoom in, out and fit | toolbar and keys | ok | the human's summary |
| Select text and copy it into Notepad | drag, Ctrl+C, paste | ok | the human's summary |
| Search a word | Ctrl+F | ok | the human's summary |
| Outline panel | click an entry | ok | the human's summary |
| A link (its address is shown, never opened) | click a link | ok | the human's summary |
| Thumbnails | sidebar | ok | the human's summary |
| Highlight | annotation tool | ok | the human's summary |
| Note | annotation tool | ok | the human's summary |
| Free text | annotation tool | ok | the human's summary |
| Ink | annotation tool | ok | the human's summary |
| Save to a new file and reopen it | Save As, then open | ok | the human's summary |
| XFDF export and import | menu | ok | the human's summary |
| Display scale 100 % | Settings, Display, Scale | ok | the human's summary |
| Display scale 150 % | Settings, Display, Scale | ok | the human's summary |
| Keyboard: Ctrl+O, Ctrl+S, Ctrl+F, Ctrl+plus, Ctrl+minus, F9, Page Down | keys | ok | the human's summary |

## The gate on the machine (rows 21.1b, 21.1c, 21.5a, 21.5c)

* The full test run passes on the machine: at `78a6133` (2026-12-15, branch
  `phase-21-windows-machine`, wave 106) `lake build`, `lake build tests fuzz` and
  `SAFEPDF_TIME_SCALE=3 lake exe tests` gave **54 PASS, 0 FAIL, 0 SKIP** (261 s), no suite
  skipped; the confined worker runs there under x64 emulation. The fuzz smoke passed at
  `2f2368a` (`iters=2000 … slow-inputs=0`).
* The hygiene guard: its source scan, import-direction and `specs.csv` parts pass
  (`--no-axioms --no-envscan --no-capscan`, exit 0). Its axiom, envscan and capscan parts do not
  run on Windows (their fixture scripts join search paths with the POSIX `:`; row 21.1c); they
  run in CI on Linux and macOS.

## Confinement on the machine (rows 21.3a, 21.3b), 2026-12-15

* The probes pass (`SRC/TOOLS/worker-confinement-test.sh --no-build`, at `9194a75`):
  `confinement: Windows AppContainer SafePDF.Worker (… 0 capabilities, low integrity …) + job
  object (1 active process, kill on close, …), child processes restricted, dynamic code allowed
  (x64 emulation on an ARM64 machine)`, then `worker-confinement-test: PASS`.
* Seen from outside, by the human with Process Explorer, on the viewer staged from `78a6133`
  and before it: the inner `worker.exe` under `viewer.exe` runs at Integrity **AppContainer**,
  and its Job tab shows the limit **Active Processes = 1**.
* A worker killed with `taskkill /F` while idle: the first viewer replaced it on the next request
  without saying why (a defect, fixed by row 21.5c). With the 21.5c viewer (`78a6133`) the kill
  was reported, on the terminal and in the status line ("the previous document worker stopped:
  …"), as "it was stopped by the viewer or another program, or its input ended inside a request
  (exit 1)", and a new worker drew the pages at once.

## The release zip from a user's seat (rows 21.4a, 21.4b), 2026-12-15

* From a shell: the zip of release run 49611335004 matched its recorded SHA-256, and its
  `inspect.exe` parsed a test file (exit 0).
* As a user: the zip of release run 49633144814 (a branch dispatch at `5f3fd26`, nothing
  published) was downloaded in the browser and unpacked with Explorer. The unpacked `viewer.exe`
  carried the internet mark (`Zone.Identifier` ZoneId=3) and is unsigned; a double-click started
  it with **no dialog at all**. On this machine Smart App Control is in evaluation mode (it
  watches, it does not block), and SmartScreen has no machine policy. The "Weaker protection
  under x64 emulation" warning appeared, and a page was drawn.
* Code signing: the human decided "no signing for now" (ledger Decisions 2026-12-15 (21.4b)).

## Defects found and fixed (rows 21.5a–21.5c)

* 21.5a: the `worker-stop` suite's cleanup could fail on a just-killed executable that Windows
  still held, which ended the test run; it retries now.
* 21.5b: under x64 emulation the worker did not start (Windows adds `PROCESSOR_ARCHITECTURE` to
  its environment, and the emulator needs dynamic code). It runs now, with dynamic code allowed
  only under emulation and a startup warning (ledger Decisions 2026-12-15 (21.5b)).
* 21.5c: a worker that died between requests was replaced without its stop reason; the reason is
  shown now.

## Phase 29: what CI checks on Windows, what was only read, what a person must check

Written on 2026-12-24 on a Mac. First CI run of the new steps, on commit `d744e5f` (ledger, Log 2026-12-24):
`no-worker` and `saving` passed, and so did the probe of the hardening flags. `prefix` and `windows-asserts` failed there
and again on `27f66a1`. Both checks were corrected after that (`052f86a`). `prefix` passed on `66ed4a6`, `windows-asserts` on
`f488e5e` and again on `d1d16a0`.

| Claim | Checked on GitHub's Windows runner (x86_64) by |
|---|---|
| The worker is confined | `windows`: suite `worker-confinement`, `SRC/TOOLS/worker-confinement-test.sh` |
| No failed assertion asks on stdin | `windows`, `windows-viewer`: `SRC/TOOLS/assert-abort-test.sh` |
| No assertion fails in the suites, the fuzz smoke, the hostile files and the pinned corpus | `windows-asserts`: `SRC/TOOLS/asserts.sh --smoke`; with the long fuzz profile each night (`nightly.yml`) |
| A stalled open ends at its deadline and the next file opens | `windows-viewer`: `SMOKE_WORKER=1 viewer-smoke-windows.sh`, case 29.9 |
| A stalled save ends at its deadline; the file and the marks stay | `windows-viewer`: `viewer-boundary-windows.sh BIN saving` |
| Without a worker the released viewer opens nothing | `windows-viewer`: `viewer-boundary-windows.sh BIN no-worker` |
| Scripts in the folder Tcl was built for do not run | `windows-viewer`: `viewer-boundary-windows.sh BIN prefix` (its control, `wish90.exe` without the shim, runs the script in the planted archive) |

Not covered on Windows: the sanitizers (`sanitizers.md`), a checking worker that reads nothing (the case
`saving-deaf`; its worker is a shell script), and the abort of the confined worker (tested on Linux).

**Time budgets.** The suites' wall-clock budgets were set on Linux. In the CI logs of 2026-12-24,
the 73 calls of the adversarial suite that take 50 ms or more took 0.95 times as long on
`windows-latest` as on `ubuntu-latest` in the median and 1.83 times at most, so `LEANPDF_TIME_SCALE` is 2
there, and 3 on the assertions build, whose code is up to 22 % slower. The scaling suite compares a
time with another one on the same machine and needs no factor.

**Hardening flags of our C.** `hardenFlags` in `lakefile.lean` (stack canaries, `_FORTIFY_SOURCE=2`, two
format warnings) is the same on every platform. The last step of the job `windows`,
`SRC/TOOLS/harden-probe-windows.sh`, builds a program and a copy of the worker with these flags, links them
with Lean's libraries and tries them; it passed on `d744e5f`, and the flags were switched on for Windows after that. The job `windows`
passed with them on `27f66a1`.

### x64 emulation on an ARM64 PC (read in the source; run by hand in Phase 21)

`worker_sandbox.c` leaves out the ban on dynamic code only when Windows reports an x64 process on an ARM64
machine (`sp_x64_on_arm64`), and stage 2 accepts a missing ban only then. Everything else is required as on
x86_64: AppContainer, no capabilities, the job object, no privileges. So the worker counts as confined and serves;
its mechanism line says "dynamic code allowed (x64 emulation on an ARM64 machine)", and the viewer warns at the
start and in the status line. If Windows does not report the emulation, stage 1 sees the variable
that Windows adds and refuses (exit 3): the viewer opens nothing.

### A build without the Windows SDK headers (read in the source)

Without a CLANG64 environment the lakefile compiles the stub arm of `worker_sandbox.c`. Its
`leanpdf_worker_confine` always fails, so the worker ends with exit 4 before it reads a request, and
the viewer has no other way to open a file. Expected in the window: "cannot open: the document worker stopped: it could not
confine itself (exit 4)", with the worker's last line, which names the reason ("compiled without
the Windows SDK headers: build with MSYS2 CLANG64, LEANPDF_CLANG64"). On an ARM64 PC this stub does not know
the emulation and ends with exit 3 and a text about an inherited environment instead: still a refusal, but a
misleading reason. The viewer itself needs CLANG64 for its Tk shim, so only a worker built on another
machine, or before CLANG64 was removed, can be in this state. A release never is: its build fails without a confined worker.

### Where Tcl and Tk look for their script libraries (task 29.13c)

Read in the sources of Tcl/Tk 9.0.4 (`tclWinInit.c`, `tclInterp.c`, `library/auto.tcl`; the archives with
the SHA-256 of `veriapps-build.toml`).

* `init.tcl`: the variable `TCL_LIBRARY`; a zip archive inside the program or the Tcl DLL; `lib\tcl9.0` beside
  the folder of the DLL; then places relative to the program. The folder Tcl was built for is not among them on Windows.
* `tk.tcl`: the variable `TK_LIBRARY`; a zip archive named as the Tk DLL (`tcl9tk90.dll`) in the `lib` and `bin` of
  **the folder Tcl was built for**; and only then the places beside Tcl's library and the program. In a
  release that folder is `C:\spb\tcltk`. By default any user of a PC may make a folder in `C:\`, and a
  script in such an archive could have run in another user's viewer. A plain `tk.tcl` there is not found: Tk's
  Windows build records no script folder (its DLL names none; an earlier version of this text said otherwise). CI on `66ed4a6` showed both on Windows:
  of the planted files, `wish90.exe` ran the archive's script and not the plain one.

The viewer removes both variables and sets them to the `lib` folder of its own archive before Tcl starts,
so its own scripts come first. What is left: with `TK_LIBRARY` set Tk still opens a zip archive at the second
place, if somebody planted one, but runs nothing from it.

### For a person with a Windows PC

1. Native x86_64 (Phase 21 ran under emulation): unpack the release zip, open a PDF, save a highlight, open the file again.
2. Move `bin\worker.exe` away and open a PDF: "cannot open: no document worker at …" and no page. Put it back.
3. ARM64: the start warning about x64 emulation appears, a PDF opens, and `SRC/TOOLS/worker-confinement-test.sh --no-build`
   prints "dynamic code allowed (x64 emulation on an ARM64 machine)" and `PASS`.
4. As a user without administrator rights: make a zip archive that holds `tk_library\tk.tcl` with the line
   `close [open {C:/Users/Public/planted.txt} w]; error planted`, put it at `C:\spb\tcltk\lib\tcl9tk90.dll`, start the viewer of the release zip as another user, and check that
   `C:\Users\Public\planted.txt` does not appear. Remove `C:\spb` afterwards.

## Phase 30: the lean-gtk viewer (rows 30.17b, 30.17c, 30.49)

The development machine has no Windows. There the program for Windows ran with a stand-in for Win32
(`SRC/NATIVE/windows/gtk/fake.sh`), and `file_win.c` was compiled and linked against the headers and libraries of
MinGW, not run. The CI job `windows-gtk` runs the rest:

| Step of the job | What it shows on Windows |
|---|---|
| "the shipped program, seen from outside, and closed" (`window.py`) | the window with a file named by a full path with `\`; a second file dropped on it with a real `WM_DROPFILES` is shown (`dropped.png`) |
| the same step | the program has no console window, and none opens for the worker; the usage text and "no document worker" come through a pipe with the exit codes 2, 0 (`--help`) and 1, in a message box at a start without a console (`message-2.png`, `message-1.png`), and on the console of the program that started it |
| the smoke program (`viewer-gtk-win-smoke.exe`) | the pointer gets the I-beam over text and the arrow beside it; a move to a display with twice the scale and back gives new pictures. The move is played to the program, not made by Windows |
| the step with `window.py` | the window lies in the part of the screen that the task bar leaves, and its content has the size that fits (30.49) |
| "real keys zoom" (`window.py --keys`, 30.49) | real keys by `SendInput`: Ctrl with `+`, `-` and `0` on a US, a German and a French keyboard and on the number pad, with NumLock on and off; the zoom is read from the title of the test program (`keys.log`: what the window's code told of each key). Ctrl and `-` of the French keyboard is written down and not judged |
| "the dialogs of Windows save a file and open one" (`window.py --dialogs`) | the program's Ctrl+Shift+S and Ctrl+O bring the real dialogs (`dialog-1.png`, `dialog-2.png`), the script answers them, the file is saved under the new name as an update, the other one is opened |
| "Scripted sessions without a window": `gui.save.reopen/disk` | a save keeps an access list that differs from the folder's |
| `gui.save.targets/disk` | a read-only file, a folder that is closed to the user, a file changed meanwhile |
| `gui.save.targets/held` | another program has the file open: its full name is known, nothing is changed, the user is told, and later it is saved |
| `gui.save.stall/disk`, `gui.open.stall`, `gui.work.*` | a worker that is ended, stands still or refuses |

### For a person with a Windows PC, `viewer-gtk-win.exe`

What no machine of ours shows. Each point says what has to happen; note what does not. W10 needs a PC with an ARM processor.

**W0. Speed**, the point that matters most: GitHub's slower machines miss the limits and its faster ones meet them. Build the test program and fetch the corpus as the job
`windows` of `.github/workflows/viewer-timing.yml` does, close other programs, then run its two `gui-times.py` lines (`--pages`; `--scroll --runs 5`). Wanted: p95 of a frame
≤ 16.7 ms at 1920 × 1080 and 100 %, p95 of a page asked for ≤ 500 ms. Write down the processor and the graphics card.

* **W1. Scale.** At 100 % and at 150 % (Settings > Display): text and pages are sharp, the bars keep their proportions, and the
  window fits on the display at the start, with its lower edge above the task bar. Also with the task bar at another side, and
  with a second display of another scale on which the program is started: the size is chosen for the main display.
* **W2. Two displays** with different scales: drag the window over and back. The pages are sharp again after a moment, the
  same place stays in view, and the window does not grow or shrink by itself. Also with the lid closed and opened.
* **W3. Wheel and trackpad.** Both scroll; Ctrl with the wheel and a pinch zoom about the pointer; two fingers sideways move a
  page that is wider than the window.
* **W4. Ctrl with `+`, `-` and `0`**, also on the number pad, on the keyboard that you have, and from the search field. On a
  French keyboard `-` beside the letters is expected not to work. Try a layout that CI does not have (Swiss, Spanish).
* **W5. Clipboard.** Copy a text with `é` from a document into Notepad; paste `é` and an emoji from Notepad into the search field.
* **W6. Input methods.** Japanese or Chinese into the search field and into a note: the candidates stand at the caret. Dead keys
  (`´` then `e`), and Windows+`.` for an emoji.
* **W7. Narrator** (Ctrl+Windows+Enter): the menus, the toolbar and the question at closing are read, Tab goes round, and
  Narrator+Enter presses the button.
* **W8. Closing** without marks: at once. With marks that are not saved: the question comes, for the cross, Alt+F4 and the
  taskbar. Cancel keeps the window and the marks.
* **W9. The start from Explorer**: double-click on the program, and a PDF dropped on its icon. No black window opens, not even for
  a moment, also when a document is opened. A copy without `worker.exe` shows a message box. In a command prompt
  `viewer-gtk-win.exe --help` prints the text there; press Enter for a new prompt.
* **W10. x64 on ARM.** The program shows the warning at each start and the note in the status line.

And the files:

1. Drop one file and then three from Explorer; drop a file from a network share: nothing happens and nothing is said.
2. Open a file, open it in Word or a PDF program too, mark text and save: the message says that it is open elsewhere.
3. File > Open on a file of a share (`\\server\share`): the chooser in the window opens. Save As on a share that was
   opened from the command line.
4. Save over a file in a folder that OneDrive synchronises, and over one on a USB stick (FAT, no access lists).
5. Click a link to the web, confirm: the browser opens. With no browser for the scheme the status line says so.
6. Save a file that was downloaded: its mark of the web (`Get-Item -Stream Zone.Identifier`) is gone afterwards.
7. Answer Yes in the dialog of Windows when it asks to replace a file: the viewer asks once more.
8. Dark mode (Settings, Personalisation, Colours, "Choose your mode"). Start in the dark: only the first frame has light
   bars; write down if that flash is seen. Change the mode with a text in the find bar, a menu and a question open: bars,
   panels, fields, the colour around the pages and the title bar follow; the pages stay white; text and place stay.
9. A contrast theme (Settings, Accessibility, Contrast themes), a dark one and "Desert", which is light: our bars become
   dark and light, in our own colours. The title bar may stay as in the ordinary mode. Everything can be read.
10. Text size 150 % (Settings, Accessibility): the texts of the window keep their size, and none is cut off.
