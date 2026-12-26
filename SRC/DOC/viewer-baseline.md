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

## macOS and Windows: not measured yet

This machine runs neither. No CI job takes these numbers today: the `macos` job runs the app's self-tests and not
`macos-corpus.sh`, and the Windows job runs the smoke without timings. Row 30.5a adds them to CI, so that both
viewers of a platform can be measured in the same job in 30.21; hosted machines differ too much from run to run to compare
across jobs.

## Files in today's bundles

For M30 (1): the bundles of the existing viewers must keep their files when the new one is added. Paths are inside the
top folder `LeanPDF/`.

**Windows x86_64**, `LeanPDF-windows-x86_64.zip`, from a release dry run at `b616ef42` (run 52014462657), 1,031 files:
`LICENSE LICENSE-jbig2.txt LICENSE-tcl.txt LICENSE-tk.txt README.txt bin/inspect.exe bin/libtommath.dll bin/tcl90.dll
bin/tcl9tk90.dll bin/viewer.exe bin/worker.exe bin/zlib1.dll`, and the Tcl/Tk 9.0.4 library: 828 files under
`lib/tcl9.0`, 5 under `lib/tcl9`, 186 under `lib/tk9.0`.

**Linux**, `LeanPDF-linux-aarch64.tar.gz`, from the dry run of 2026-12-18 at `db11432e` (run 50353135389), 436 files:
`LICENSE LICENSE-tcl.txt LICENSE-tk.txt README.txt bin/inspect bin/viewer bin/worker install-desktop.sh leanpdf
leanpdf.desktop leanpdf.png lib/libtcl9.0.so lib/libtcl9tk9.0.so`, 232 files under `lib/tcl9.0`, 5 under `lib/tcl9`,
186 under `lib/tk9.0`. Since then `build-release.sh` also copies `LICENSE-jbig2.txt`. The job of 2026-12-26 failed when it
downloaded elan and is repeated; its list replaces this one. x86_64 is built by the same script at VeriLib.

**macOS arm64**, `LeanPdf.app`, read from `SRC/NATIVE/macos/build.sh` (no release job packs it): `Contents/Info.plist`,
`Contents/PkgInfo`, `Contents/MacOS/LeanPdf`, `Contents/Helpers/worker`, `Contents/Resources/LeanPdf.icns`, and the
files `codesign` adds.
