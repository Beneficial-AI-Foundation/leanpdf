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

## The walking skeleton (30.9)

`viewer-gtk`, the first viewer on lean-gtk, against the gates of D30 (9) and beside the Tk viewer. **Every gate is
met.** Measured 2026-12-27 on the sandbox described above, under Xvfb, one measurement at a time, no build beside them;
load average 0.4 to 5.5 (the machine is shared). All numbers of this section come from one build:

| Program | SHA-256 |
|---|---|
| `viewer-gtk` | `1d44a04268bd971ba83ef8692eb4f39a0c06a0f1e008dd38202edd8a6a40626f` |
| `viewer-gtk-times` | `9fdf73f02ee9b15b74c76098e71109878235ee43d7eb334e5ebbfac932c705a5` |

### How

`viewer-gtk-times` (`SRC/LEAN/TEST/GuiTests/FrameTimes.lean`, a test executable) runs the program of `viewer-gtk`
unchanged, but wraps the display functions below the effect layer and notes when each call begins and ends.
`xdotool` sends the wheel notches.

* **Frame time**: from the wake-up of the turn that draws the frame (the end of the last wait that blocked, or
  the end of the frame before) until the socket took the last byte of its pixels, or of its request to copy the
  shared block. **Outside it**: the X server's own copy, and the wait for `stepNs` (next point).
* **Input to frame**: from the read of the first notch the frame shows until the same end. The viewer draws a scroll at
  most every 8 ms (`Gui.stepNs`) and adds up the notches between. That wait is **inside** this figure.
* **Pages there** / **pages asked**: frames with every wanted page rendered / frames during which a render was open.
* **Scale 2** is a window of 1920 × 1080 points at scale 2, so 3840 × 2160 pixels. `viewer-gtk-times`
  sets it (`--scale=2`); `viewer-gtk` itself follows the screen since 30.29.

In the tables a / b / c are separate runs. Times are in ms.

### The gates

| Gate | Measured | Limit |
|---|---|---|
| Frame time p95, scale 1, worst of 6 runs | 4.7 | 16.7 |
| Frame time p95, scale 2, worst of 6 runs | 13.0 (the other five at most 7.1) | 33 |
| Page display p95, 81 files | 219 | 500 |
| Longest event | 2,056 (one page) | 5,000 |
| Peak memory, viewer, largest seen | 504 MiB (scale 2, fast wheel) | 1 GiB |
| Monitor refusals | 0 in every run | 0 |

"Worst" is over both kinds of frame, pages there and pages asked.

### Frames while scrolling

Notches 17 ms apart, 1,200 a run on 15 pages ("there") and 2,300 a run through 100 pages ("asked").

| Run | Frames of the kind | Median | p95 | Longest |
|---|---|---|---|---|
| Scale 1, pages there | 1,111 / 1,111 / 1,111 | 1.5 / 1.6 / 2.4 | 3.7 / 2.8 / 4.2 | 9.1 / 9.9 / 8.2 |
| Scale 1, pages asked | 765 / 707 / 755 | 2.1 / 1.8 / 2.0 | 3.3 / 2.9 / 3.1 | 8.0 / 9.2 / 9.9 |
| Scale 2, pages there | 1,109 / 1,108 / 1,110 | 6.3 / 6.3 / 6.3 | 6.8 / 6.8 / 6.9 | 17.0 / 16.9 / 17.3 |
| Scale 2, pages asked | 1,080 / 1,023 / 1,022 | 5.9 / 5.6 / 5.6 | 13.0 / 7.0 / 7.1 | 23.3 / 17.2 / 17.5 |

At scale 1 the three "asked" runs have 2,227 such frames together, but fewer than 1,000 each. The server reported its
copy 0.2 to 0.4 ms (scale 1) and 1.0 ms (scale 2) after the end of the frame (medians). In each run one frame, the first, went through the
socket; all others through shared memory.

**The acceptance test of G2**: 600 notches 8 ms apart over the first pages, *input to frame*, five rounds. The test wants all
pages rendered before; here three renders were still open during the first notches (55 to 59 of the 600 frames, counted in).
p95 at scale 1: 1.9 / 2.0 / 2.1 / 2.1 / 1.7; at scale 2: 5.9 / 5.2 / 5.2 / 5.2 / 5.2. Passed.

### Why a scroll has a shortest step

lean-gtk draws a frame for every change of the state. The first version changed the state with every notch. At scale 2
and with other work on the machine, the server fell behind; lean-gtk then found both of its shared blocks in use and
sent whole frames (32 MiB) through the socket (`Backend/X11/Shm.lean`), which is slower still, and the picture
came seconds late. With `stepNs` at most one step of a scroll waits. We tried 16 ms first: no lag, but input to
frame had a p95 of 18 ms at scale 1 in G2's test. With 8 ms the cases that provoke the lag give:

| Scale 2 | Frame time p95 | Input to frame: p95 | longest | Frames through the socket |
|---|---|---|---|---|
| Notches 5 ms apart, 4,600 through 100 pages | 11.4 / 12.3 / 11.1 | 16.6 / 16.8 / 16.4 | 66 / 71 / 48 | 112 of 2,944 / 120 of 2,935 / 117 of 3,008 |
| A bar above the pages (`--bar`) | 14.3 / 17.0 / 16.7 | 14.3 / 16.9 / 16.6 | 34 / 31 / 19 | 1 of 1,202, each |
| No shared memory (`--no-shm`) | 75 / 68 / 70 | 136 / 118 / 121 | 160 / 133 / 140 | all |

The lag of seconds did not come back. It was not provoked again under a full processor load with this build.

### Shared memory

Without it the gate is **missed at scale 2** (table above: about 70 ms) and met at scale 1 (p95 8.7 / 9.0 / 10.6). So at
scale 2 the viewer depends on it: on a remote display, or where MIT-SHM is refused, scrolling is slow but works. The program uses two blocks, 16 MiB at scale 1
and 63 MiB at scale 2. When the 32 blocks of our interpreter run out (tried earlier in the task, with an older build, by 52 blocks
in one session of resizing and with `--blocks=0` and `--blocks=1`), it goes on over the socket and the picture is the same.

### The worker's answer

**The answer ends the window's wait (30.28, `gtk-shell-design.md` §7), against the timer.** `viewer-gtk-times --route=late|timer`,
arxiv-2303.08774, window 1920 × 1080 logical pixels, X11 (Xvfb), alternating, three runs each, ms. "Picture": from the answer in our
hands to the server's copy of the frame that shows it, only pages in view.

| | Timer, 15 ms | Late answer |
|---|---|---|
| 40 jumps of 7 pages, scale 1. Answer to program: median | 8.0 / 8.2 / 8.3 | 0.1 / 0.1 / 0.1 |
| p95 | 17.4 / 20.1 / 17.0 | 1.5 / 1.2 / 0.2 |
| Answer to picture (n = 32): median | 9.5 / 10.2 / 12.1 | 3.2 / 4.0 / 3.3 |
| p95 | 20.0 / 21.0 / 45.1 | 4.3 / 51.4 / 44.3 |
| The same, scale 2. Answer to program: median | 9.4 / 7.0 / 9.7 | 0.2 / 0.2 / 0.2 |
| p95 | 17.8 / 17.5 / 15.7 | 0.3 / 0.8 / 1.2 |
| Answer to picture (n = 32): median | 17.0 / 14.9 / 17.3 | 7.4 / 7.6 / 7.5 |
| p95 | 24.2 / 26.5 / 24.5 | 13.0 / 12.6 / 18.4 |
| 1000 notches of the wheel, scale 1. Answer to program: median | 10.8 / 9.7 / 9.3 | 0.4 / 0.3 / 0.2 |
| p95 | 16.6 / 16.4 / 17.6 | 5.8 / 5.0 / 5.3 |
| Frames while pages are asked for: p95 | 8.2 / 8.0 / 8.2 | 6.4 / 6.0 / 6.1 |
| Wake-ups a second while pages are asked for | 307 / 300 / 323 | 262 / 272 / 267 |
| The same, scale 2. Answer to program: median | 8.4 / 11.3 / 10.4 | 7.1 / 7.4 / 8.4 |
| p95 | 18.2 / 20.2 / 20.1 | 24.3 / 14.9 / 18.8 |
| Frames while pages are asked for: p95 | 28.0 / 27.6 / 27.7 | 25.9 / 19.5 / 23.5 |
| Wake-ups a second while pages are asked for | 198 / 206 / 193 | 215 / 244 / 226 |
| Wake-ups in the last 5 s, idle | 9 / 9 / 9 | 9 / 9 / 8 |

So a page is there 6 to 10 ms earlier (median). **Not better:** the p95 to the picture at scale 1 in two of three runs (the second
also had slower renders; not traced), and scrolling at scale 2, where the loop is busy with frames and input goes first. There it
also wakes a little more often. The jumps of the second round were repeated, for both routes, because a worker had been killed from outside.
With every ring lost (`--ring=lost`, one run) all 100 answers came, the latest after 249 ms. With a thread that rings without a
pause (`--ring=flood`, one run) input to frame stayed the same (median 4.6, p95 9.4); there were about 350 wake-ups a second.

**Timer or task (30.9).** Scroll through 100 pages, 184 to 186 answers a run.

| | Timer, 15 ms | Task |
|---|---|---|
| Answer to program, scale 1: median | 8.3 / 8.3 / 8.0 | 1.0 / 1.2 / 1.1 |
| p95 | 15.5 / 15.4 / 14.8 | 2.7 / 2.8 / 3.2 |
| Answer to program, scale 2: median | 9.7 / 8.1 / 9.1 | 1.5 / 1.3 / 1.8 |
| p95 | 16.1 / 15.8 / 15.9 | 6.0 / 6.7 / 6.6 |
| Wake-ups a second while a page is open, no input | about 160 | about 410 |
| Wake-ups in 5 s, idle | 7 / 7 / 7 | 7 / 7 / 7 |

Frame times are the same. `viewer-gtk` used the timer until 30.28. Idle over the corpus: 5 to 12 wake-ups in the last 5 s on each of the 81 files.
(A first pass showed hundreds; its 5 s still contained key presses and renders. The same file gave 529 one second after the
last key and 5 after eight seconds.) G3 asks for 0; the few left were not traced.

### The corpus

81 files, window 1600 × 1000, continuous, 24 presses of Page Down per file, then 7 s of rest. **Not the pass of 30.15**: 1,206
pages were asked for and shown, not all 2,450.

| | Measured |
|---|---|
| Files opened, ended with exit code 0 | 81 of 81 |
| Request to answer in the program: median / p95 / longest | 62.5 / 219 / 2,056 ms |
| Over 500 ms / over 5 s | 6 / 0 |
| Peak memory, viewer: median / largest; worker: largest | 88 / 199 MiB; 120 MiB |
| Monitor refusals | 0 |

The figure ends when the program has the image; the frame that shows it adds at most 21 ms (the longest frame of the pass).

### Beside the Tk viewer, seen from outside

`viewer-timing.py --runs 5`, 1920 × 1080, scale 1, the two programs in turn, three rounds. Not a gate.

| | `viewer` | `viewer-gtk` |
|---|---|---|
| First screen, `arxiv-1706.03762`: medians | 188 / 186 / 183 ms | 96 / 99 / 98 ms |
| First screen, `arxiv-2303.08774`: medians | 189 / 192 / 193 ms | 118 / 129 / 174 ms |
| Notch to first change, `1706`: median; p95 | 2.5 / 2.8 / 2.8; 4.2 / 4.2 / 4.2 ms | 3.7 / 4.5 / 4.2; 5.7 / 5.8 / 6.2 ms |
| Notch to first change, `2303`: median; p95 | 2.8 / 2.9 / 2.9; 4.3 / 4.1 / 4.1 ms | 4.9 / 4.5 / 3.5; 6.3 / 5.9 / 11.5 ms |
| Peak memory: viewer; worker | 105; 48 to 56 MiB | 94 to 111; 58 to 63 MiB |

`viewer-gtk` has no menus, sidebar or marks yet, so its start will grow.

### Where the time goes

`perf` on the measuring program at scale 2, pages there; share of samples:

| | Plain | With `--bar` |
|---|---|---|
| `LeanGtk.PixelFormat.Fast.loop` (pixels into the server's order) | 37 % | 12 % |
| `memcpy` | 31 % | 12 % |
| `LeanGtk.Surface.clampTo` | 14 % | 47 % |
| `LeanGtk.SolidRow.loop` | 5 % | 18 % |

About 90 % of the samples lie under lean-gtk's `Runtime.publishWindow`; our update, view and monitor are in the rest.
Plain scrolling takes lean-gtk's `scrollPresent`, which moves the old pixels and paints the new strip. **It needs the page
view to be the only content of the window**, and lists that differ only by a vertical shift. One bar beside it is enough to
lose it (`incrementalPresent`, the whole view is painted again): the median goes from 6 to 14 ms at scale 2, and from 2 to 5 ms at
scale 1. That is still under the gate, but 30.11 and 30.13, which add bars, start from there.

## The page canvas with scrollbars and tiles (30.11)

Measured 2026-12-27 as in "How" above: `viewer-gtk-times`, window of 1920 × 1080 points, one click on the page first, notches
17 ms apart, nothing else running, `arxiv-1706.03762` ("asked": `arxiv-2303.08774`). Times in ms, a / b / c are separate runs.

| Run | Frame time, pages there: median | p95 | Input to frame: p95 | Peak memory, viewer; worker (MiB) |
|---|---|---|---|---|
| Scale 1 | 5.5 / 5.4 / 4.4 | 5.9 / 6.0 / 5.7 | 5.8 / 5.9 / 5.6 | 99; 60 |
| Scale 2 | 12.9 / 13.2 / 13.1 | 13.8 / 13.7 / 13.6 | 14.0 / 13.9 / 13.9 | 301; 92 |
| Scale 1, pages asked, one run | 3.8 | 4.9 | 4.9 | 111; 73 |
| Scale 2, pages asked, one run | 12.9 | 13.3 | 17.0 | 296; 111 |
| Scale 1, 800 %, tiles | 7.1 / 7.1 / 7.1 | 8.1 / 7.9 / 8.0 | 11.1 / 11.0 / 10.7 | 221; 129 |
| Scale 2, 800 %, tiles | 24.7 / 24.8 / 24.8 | 26.1 / 26.1 / 26.6 | 31.3 / 31.4 / 31.0 | 423; 163 |

The gates hold (16.7, 33, 1 GiB), no monitor refusals. At 800 % and scale 2 there are about 30 frames a second, and the frames
that show new tiles take up to 48 (p95 of the frames without input).

**The scrollbars are always drawn, and every frame is painted whole.** The candidates:

| | Scale 1, p95 | Scale 2, p95 |
|---|---|---|
| Bars always there (chosen) | 5.7 to 6.0 | 13.6 to 13.8 |
| Bars only while scrolling pauses: a scroll is then the one without bars ("Frames while scrolling") | 2.8 to 4.2 | 6.8 to 6.9 |

The second candidate was not built: its figures are those of the canvas without bars, and leave out the whole frame at each end of a
scroll. It would lose its advantage as soon as the tool bar and the side bar (30.13) are in the window, because
`PageShift` needs the pages to be the only content, and a bar that vanishes cannot be taken hold of while the pages move.

Two things made the difference at 800 %. The pause of a scroll (`Gui.stepNs`, now 4 ms) begins when the frame has been
painted, not when it is begun: before, input to frame had a p95 of 101 and 4.5 GB went through the socket. And
tiles that arrive during a scroll wait for its next step, and nothing is painted under a tile: before, 43.

Where the time goes at scale 2 and 800 % (`perf`): 47 % `LeanGtk.Surface.clampTo`, 20 % `LeanGtk.SolidRow.loop`, 12 %
`PixelFormat.Fast.loop`, 11 % `memcpy`. `clampTo` is a call for each colour of each pixel, also of opaque ones
(`Graphics/Fast/SolidRow.lean:78`, `Graphics/Surface.lean:355`, without `@[inline]`).

## Selection and hits over the pages (30.12a)

Measured 2026-12-27 as in the section before, but with the window's bars (30.13) and its side bar with the outline: a whole
page selected (Ctrl+A), and "the" found with every hit marked. Times in ms, a / b / c are separate runs. No monitor refusals.

| Run | Frame time, pages there: median | p95 |
|---|---|---|
| Scale 1: nothing marked | 5.1 / 5.1 / 5.1 | 8.8 / 8.9 / 8.8 |
| Scale 1: page selected | 5.5 / 5.5 / 5.5 | 9.5 / 9.3 / 9.7 |
| Scale 1: hits marked | 5.3 / 5.4 / 5.3 | 9.9 / 9.7 / 9.6 |
| Scale 2: nothing marked | 11.7 / 11.9 / 11.9 | 20.0 / 19.9 / 19.8 |
| Scale 2: page selected | 13.2 / 13.3 / 13.3 | 22.3 / 21.9 / 22.3 |
| Scale 2: hits marked | 11.9 / 11.9 / 11.9 | 21.2 / 21.8 / 21.3 |
| Scale 1, 800 %, tiles, one run: nothing, selected, hits | 6.7, 6.8, 6.9 | 7.9, 9.0, 8.0 |
| Scale 2, 800 %, tiles, one run: nothing, selected, hits | 21.3, 21.4, 24.9 | 26.0, 34.2, 28.0 |

The gates (16.7, 33) hold at the usual zoom. At 800 % and scale 2 a page that is all selected is just over 33, at 34.2.
The slowest frame with a page selected took 49 (scale 1) and 74 (scale 2). While a selection is dragged over
two pages (`arxiv-1706.03762`, `arxiv-1512.03385`), the frames had a p95 of 15 at scale 1, and of 30 and 33 at scale 2, with single frames of up to 114, one run each.

**How they are drawn.** The candidates, measured first on the bare canvas with made-up rectangles, 60 bands or 400 hits on every
page, one short run each, p95:

| | Scale 1 | Scale 2 |
|---|---|---|
| Nothing | 5.7 | 13.8 |
| 60 bands, each a filled rectangle (`.fill`; chosen for the selection) | 7.1 | 21.1 |
| 60 bands, each a translucent image of one pixel, stretched | 6.6 | 23.8 |
| 60 bands, each cut out of an opaque image of the page (the least that bands coloured in advance could cost) | 7.3 | 20.1 |
| 400 hits, each a translucent image of one pixel, stretched (chosen for the hits) | 8.6 | 21.8 |
| 400 hits, each a filled rectangle | 10.2 | 27.3 |

At 800 % the made-up bands as filled rectangles had 12.4 and 55.8, against 8.3 and 29.9 with nothing (other work was running, load
about 2); the bands as images were not measured there. The real bands cost less (34 in the table above). Images coloured in advance would gain about a
millisecond at scale 2 and nothing at scale 1, and need a second image of every page, so they were not built. The boxes of bands and hits are
computed once (`Thunk`s in `Overlay.Part`), and each frame only places them, in whole numbers.

## Marks over the pages (30.12b)

Measured 2026-12-27 as in the section before, with `viewer-gtk-times --marks`: 100 highlights and 30 notes on each of the
first ten pages, over almost all of the text. Times in ms, a / b / c are separate runs. No monitor refusals.

| Run | Frame time, pages there: median | p95 |
|---|---|---|
| Scale 1: no marks, one run | 5.1 | 8.6 |
| Scale 1: marks | 7.6 / 7.5 / 7.7 | 10.9 / 10.7 / 10.9 |
| Scale 2: no marks, two runs | 12.2 / 12.1 | 20.4 / 20.3 |
| Scale 2: marks | 17.0 / 17.0 / 17.0 | 24.8 / 24.9 / 25.3 |
| Scale 2: marks and an open note | 21.2 / 21.6 / 21.6 | 31.8 / 32.9 / 32.4 |
| Scale 1, 800 %, tiles, one run: marks | 10.1 | 18.3 |
| Scale 2, 800 %, tiles, one run: marks | 54.5 | 64.2 |

The gates (16.7, 33) hold at the usual zoom; with a note open at scale 2 just so. **At 800 % they do not hold** with these marks,
because highlights then cover nearly the whole window, and each of their pixels is painted twice: the page, and the coloured copy over it.

**One long stroke** of 3000 points, a point every 8 ms, over the same marks: the frames had a p95 of 3.6 at scale 1 and 7.6 at
scale 2, and the end of the stroke is no slower than its begin. One frame when the button is released, in which the whole
stroke is painted anew, took 115 and 263. A stroke of 500 points: p95 4.3 at scale 1.

**How they are drawn** (`Gui/Edit/Sheet.lean`). lean-gtk cannot multiply, so the page's pixels under a highlight are multiplied once and drawn as
opaque images. Icons, texts, strokes and dashed lines are images too. A frame only places them. A stroke under way is kept in tiles of
64 pixels: each new point paints the tiles it touches. Before that every point painted the whole stroke, and with 3000 points the program
did not keep up with the pointer.

Where the time goes at scale 2 (`perf`): 36 % `LeanGtk.Surface.clampTo`, 14 % `LeanGtk.SolidRow.loop`, 10 %
`PixelFormat.Fast.loop`, 10 % `memcpy`, as without marks. An open note costs about 5 ms more a frame: its text is set
anew for each.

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
files `codesign` adds. The release script adds `Contents/Resources/LICENSE` and `Contents/Resources/LICENSE-jbig2.txt`.

### With the licence texts of 30.53

The human agreed on 2026-12-27 to this exception to M30 (1). Files are only added; of the old ones the README has a new text.

| Bundle | Before | After | Added |
|---|---|---|---|
| Linux | 437 | 460 | `licences/` (18), `LICENSE-libtommath.txt`, `LICENSE-nanosvg.txt`, `LICENSE-tkimggif.txt`, `LICENSE-public-suffix-list.txt`, `LICENSE-tclunixfcmd.txt` |
| Windows, by GitHub | 1,031 | 1,054 | the same without `LICENSE-tclunixfcmd.txt`, and `LICENSE-zlib.txt` |
| macOS app, before `codesign` | 7 | 25 | `Contents/Resources/licences/` (18) |
| Inspector | 4 | 22 | `licences/` (18). Before: the program, `README.md`, `LICENSE`, `LICENSE-jbig2.txt` |

`licences/` has `SOURCES.txt adobe-core14-afm.txt adobe-glyph-list.txt fonttools.txt gmp.txt gpl-2.txt gpl-3.txt jbig2.txt
jpeg2000.txt lcdf-typetools.txt lean-third-party.txt lean.txt libuv-extra.txt libuv-inet.txt libuv-tree.txt libuv.txt
mimalloc.txt mingw-w64-runtime.txt`.

Measured on 2026-12-27 by packing the files of the old archives again with the changed steps of the scripts, on Linux; the
macOS app was a stand-in. The Windows archive of VeriLib has no `zlib1.dll` and no `libtommath.dll` (both are in
`tcl90.dll`), and otherwise the same list by its script; it was not seen.

## The whole window: bars, side bar and canvas together (30.11 with 30.13)

Measured 2026-12-27 on the merged tree, as in the section before (one click first, notches 17 ms apart, nothing else running),
with menu bar, tool bar, status line and the side bar that the document opens. Times in ms; a / b are separate runs.

| Run | Frame time, pages there: median | p95 | Input to frame: p95 | Peak memory of the viewer (MiB) |
|---|---|---|---|---|
| Scale 1, page fit | 5.0 | 8.6 | 8.5 | 103 |
| Scale 2, page fit | 12.7 | 21.0 | 24.6 | 299 |
| Scale 2, 800 %, tiles | 21.8 / 21.8 | 26.4 / 26.5 | 27.6 / 27.9 | 329 / 342 |

The gates hold (16.7 at scale 1, 33 at scale 2), no monitor refusals.
