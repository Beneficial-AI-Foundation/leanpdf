# The existing viewers, measured before `viewer-gtk`

Ledger rows 30.5 (Linux) and 30.5a (macOS and Windows). Row 30.21 puts the new viewer's numbers beside
these. The comparison is reported and is not a gate, because nothing is replaced; the gates are those of
D30 (9) in [progress.md](../../progress.md).

## Linux: the Tk viewer

Measured 2026-12-26 at commit `b616ef42`, on the development sandbox: aarch64 virtual machine, 8 cores,
16 GB, Tcl/Tk 9.0.1, Xvfb without a graphics card. The load average was 2 to 5 during the runs. Compare only with numbers
taken on the same machine, one viewer after the other.

### The corpus

`SRC/TOOLS/viewer-corpus.sh --no-build`: 81 files, 2,450 pages, window 1600 × 1000, continuous view. It takes
about 5 minutes. The definitions are in [viewer-corpus.md](viewer-corpus.md).

| | Measured | Threshold |
|---|---|---|
| Files opened, pages displayed | 81 of 81, 2,450 of 2,450 | all |
| Time to display a page: median / p95 / longest | 61.7 / 203.3 / 1,621 ms | p95 ≤ 500 ms |
| Pages over 500 ms | 34 | |
| Wait after Next page: median / p95 / longest | 1.3 / 30.8 / 150 ms | |
| Open: median / longest | 79 / 222 ms | |
| Events over 5 s, crashes, timeouts | 0, 0, 0 | 0 |
| Peak memory of the viewer: median / largest file | 156 / 240 MiB | ≤ 1 GiB |
| Monitor refusals | 0 in 84 runs | 0 |
| Sessions on three papers | 3 of 3 | all |

These runs use `viewer-test`, driven through Tk, so the new viewer needs a driver of its own (30.15).

### Start and scrolling, seen from outside

`python3 -I SRC/TOOLS/viewer-timing.py --runs 5 .lake/build/bin/viewer FILE`: the released `viewer`, 1920 × 1080,
continuous view, scale 1. The script reads the screen and sends wheel notches, and needs nothing from the program,
so it measures `viewer-gtk` in the same way. The head of the script says what each number means.

| | `arxiv-1706.03762` (15 pages) | `arxiv-2303.08774` (100 pages) |
|---|---|---|
| Start of the process to the finished first screen: median (min to max) | 164 ms (161 to 172) | 173 ms (172 to 175) |
| Wheel notch to the first changed pixel: median / p95 / longest | 0.9 / 1.2 / 2.4 ms | 1.0 / 1.4 / 3.1 ms |
| Wheel notch to the last change: median / p95 / longest | 1.0 / 1.2 / 2.5 ms | 1.0 / 1.4 / 3.2 ms |
| Peak memory: viewer, its worker | 105, 56 MiB | 106, 48 MiB |

300 notches per file. Tk moves the canvas at once and does not animate; lean-gtk animates, so its last change comes later
by design. The time between frames, which D30 (9) limits, is measured in 30.9 inside the new program: Tk has no
frames to compare with.

### Zoom, search and thumbnails at once

`SRC/TOOLS/interleave.sh --no-build`, on `arxiv-1706.03762`: passes. Largest worker 127 MiB; decoded page data 60.2 of
192 MiB; page pictures 172.6 of 352 MiB; the viewer 311 MiB at its peak, 242 MiB at 600 % and 800 %; 24 deep zoom steps, 504 tiles.

### Scale 2

The Tk viewer was not measured at scale 2. The gate of D30 (9) at that scale is for the new viewer alone.

## macOS and Windows: how they are measured

The workflow [viewer-timing.yml](../../.github/workflows/viewer-timing.yml) (row 30.5a) builds and measures both on hosted
runners. It is started by hand (Actions, "Viewer timings", Run workflow) once it is on `main`; before that, a push that
changes the workflow, `viewer-timing.py` or `macos-corpus.sh` starts it. Each job shows a table in its
summary and keeps every number as JSON in the artifact `viewer-timing-macos` or `viewer-timing-windows` for 90 days.
Hosted machines differ from run to run: compare only numbers of the same job. So 30.21 adds `viewer-gtk` to
these jobs.

The corpus here is the pinned subset, 16 files ([pinned.txt](../TOOLS/corpus/pinned.txt)). When a site refuses the
runner, fewer files are measured and the job gives a warning.

The two platforms are measured by different methods, so their numbers must not be set beside each other:

* **macOS**: `SRC/TOOLS/macos-corpus.sh`, with the definitions of [macos-smoke.md](macos-smoke.md). The app's test build
  measures itself in headless sessions, 1600 × 1000, continuous view. Time to display runs from a page's request to its delivery, without
  the drawing on a screen. The job fails when a threshold of M8 fails, except the one for p95.
* **Windows**: `SRC/TOOLS/viewer-timing.py`, the script of the Linux table above, on the released `viewer.exe`. It reads the
  pixels inside the program's window on the runner's desktop and sends real key and wheel input. The job fails when a file could
  not be measured; it has no threshold for the times.

What to know when reading the Windows numbers:

* The job asks for a screen of 1920 × 1080. The window is cut to what fits beside the taskbar, title and menu, and its size is in the table.
* A reading of the screen may wait for the compositor, which draws about 60 times a second. Times of a few
  milliseconds cannot be told apart then; the table gives the length of one reading.
* The continuous view has no key that goes to exactly the next page: Page Down moves nine tenths of the window. So "time to
  display" is the time from that key until the last change of the page area. It is not the time to display of the corpus
  tables, which is measured inside the program for each page.
* A press follows one second of rest, so the viewer has often drawn the next pages already. The number says what a
  reader waits for, not how long a page takes to render.
* Memory is the peak working set (Linux: peak resident set; macOS: peak physical footprint).

### macOS: the app on the pinned corpus

Measured 2026-12-26 at commit `3d32b14f`, run 52020307349, on a hosted `macos-26` runner: Apple M1 (virtual), 3 cores,
7 GB, macOS 26.7.3. The load average was 8 to 19, so these times are far above those of a Mac used by one person.

| | Measured | Threshold |
|---|---|---|
| Files opened, pages displayed | 16 of 16, 326 of 326 | all |
| Time to display a page: median / p95 / longest | 184 / 611 / 1,796 ms | p95 ≤ 500 ms: **missed on this runner** |
| Wait after Next page: median / p95 / longest | 157 / 462 / 1,799 ms | |
| Open: median / longest | 420 / 838 ms | |
| Longest block of the main thread | 283 ms | ≤ 5 s |
| Peak footprint: app, worker | 169, 108 MiB | ≤ 1 GiB |
| Sessions on three papers | 3 of 3 | all |

The missed threshold is reported as a warning there and does not fail the job; every other threshold does.

### Windows: the Tk viewer, seen from outside

Measured in the same run (52020307349, commit `3d32b14f`), on a hosted `windows-latest` runner: Windows Server 2025, x86_64,
4 processors. Screen changes come in steps of about 16 ms there, so differences below that mean nothing.

| 5 starts, 60 notches each | `arxiv-1706.03762` (15 pages) | `arxiv-2303.08774` (100 pages) |
|---|---|---|
| Window; one reading of the page area | 1900 × 942; 28.5 ms | 1900 × 942; 15.8 ms |
| Start of the process to the finished first screen: median (min to max) | 653 ms (628 to 1,302) | 658 ms (639 to 682) |
| Wheel notch to the first changed pixel: median / p95 / longest | 31 / 48 / 78 ms | 31 / 61 / 77 ms |
| Wheel notch to the last change: median / p95 / longest | 61 / 78 / 109 ms | 61 / 79 / 123 ms |
| Peak memory: viewer, its worker | 111, 64 MiB | 112, 57 MiB |

| The pinned corpus, one start and up to 30 presses of Page Down per file | |
|---|---|
| Files measured | 15 of 16 (`www.uscis.gov-g-1145` could not be downloaded there), 275 presses |
| Start of the process to the finished first screen: median / longest | 709 / 902 ms |
| Page Down to the first changed pixel: median / p95 / longest | 33 / 62 / 77 ms |
| Page Down to the last change: median / p95 / longest | 77 / 107 / 124 ms |
| Peak memory, largest file: viewer, its worker | 211, 76 MiB |

## Files in today's bundles

For M30 (1): the bundles of the existing viewers must keep their files when the new one is added. Paths are inside the
top folder `LeanPDF/`.

**Windows x86_64**, `LeanPDF-windows-x86_64.zip`, from a release dry run at `b616ef42` (run 52014462657), 1,031 files:
`LICENSE LICENSE-jbig2.txt LICENSE-tcl.txt LICENSE-tk.txt README.txt bin/inspect.exe bin/libtommath.dll bin/tcl90.dll
bin/tcl9tk90.dll bin/viewer.exe bin/worker.exe bin/zlib1.dll`, and the Tcl/Tk 9.0.4 library: 828 files under
`lib/tcl9.0`, 5 under `lib/tcl9`, 186 under `lib/tk9.0`.

**Linux**, `LeanPDF-linux-aarch64.tar.gz`, from the same run, 437 files: `LICENSE LICENSE-jbig2.txt LICENSE-tcl.txt
LICENSE-tk.txt README.txt bin/inspect bin/viewer bin/worker install-desktop.sh leanpdf leanpdf.desktop leanpdf.png
lib/libtcl9.0.so lib/libtcl9tk9.0.so`, 232 files under `lib/tcl9.0`, 5 under `lib/tcl9`, 186 under `lib/tk9.0`. x86_64 is
built by the same script at VeriLib.

**macOS arm64**, `LeanPdf.app`, read from `SRC/NATIVE/macos/build.sh` (no release job packs it): `Contents/Info.plist`,
`Contents/PkgInfo`, `Contents/MacOS/LeanPdf`, `Contents/Helpers/worker`, `Contents/Resources/LeanPdf.icns`, and the
files `codesign` adds.
