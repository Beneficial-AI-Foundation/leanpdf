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
