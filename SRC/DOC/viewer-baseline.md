# The existing viewers, measured before `viewer-gtk`

Ledger rows 30.5 (Linux) and 30.5a (macOS and Windows). The new viewer's numbers are beside theirs in
[the last section](#the-new-viewer-beside-the-existing-ones-3021) (row 30.21). The comparison is reported and is not a gate, because nothing is replaced; the gates are those of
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

The Tk viewer was not measured at scale 2 then; 30.21 did it. The gate of D30 (9) at that scale is for the new viewer alone.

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
runners, and since 30.21 `viewer-gtk` in the same jobs. It is started by hand (Actions, "Viewer timings", Run workflow) once it is on `main`; before that, a push that
changes the workflow, `viewer-timing.py`, `macos-corpus.sh`, `gui-times.py` or `timing-table.py` starts it. Each job shows a table in its
summary and keeps every number as JSON in the artifact `viewer-timing-macos` or `viewer-timing-windows` for 90 days.
Hosted machines differ from run to run: compare only numbers of the same job.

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

## The new viewer beside the existing ones (30.21)

Rows 30.5 and 30.21. The comparison is reported; the gates are those of D30 (9). Numbers of different machines must not be set beside each other.

### What the user will notice

Rows 30.55 to 30.57 repaired three of these points; the figures after that are in "After the repairs" below.

* **On Linux the first page is there in half the time** (75 to 95 instead of 155 to 170 ms). In a paper with an outline the side bar
  opens later and moves the page once more, in one of the two papers later than the old viewer is finished (289 instead of 187 ms). *Since 30.56 the side bar is there first and nothing moves: finished after 102 ms.*
* **Zooming with the keyboard feels slower**: a step shows after about 93 ms instead of 18 at scale 1, and after 145 instead of 100 at
  scale 2. The zoom buttons of the tool bar do not have this delay. *Since 30.57: about 42 and 60 ms, still slower than the old viewer.*
* **Scrolling is smooth in both.** The new viewer answers a notch 6 ms later at scale 1 and 11 ms later at scale 2, less than one picture
  of a 60 Hz screen. At 800 % on a high-resolution screen it draws about 30 pictures a second.
* **It needs less memory after zooming and on large documents** (216 to 235 instead of 350 MiB in the mixed session), and about 100 MiB more
  on a high-resolution screen without zooming.
* **Rarely, pages come late for a while**: if the text of one page takes long to read and the reader goes on, every following page takes
  a quarter of a second more until that text is done (one of 81 files). *Repaired in 30.55.*

### Linux

**All gates are met but one: at 800 % and scale 2 the p95 of a frame is 34 ms instead of 33 (median of five runs).** (Met since the pin `e85bc076`: 27.9, last section.)

Measured 2026-12-28 at commit `062f6ad6` with lean-gtk `e7e51ab5`: aarch64 virtual machine, 8 cores, 16 GB, Xvfb without a graphics card. The two
programs ran in turn. Another project was built on the machine at times: a run began only when other processes had used less than
0.4 of a core for 20 s, and was thrown away and repeated when they used more than that on average or 2 cores at once. The first round of the
table seen from outside is from before this rule (load about 1); the second was disturbed and repeated under it. "a (b to c)" is the median of all values and the lowest and highest median of the rounds.

**Seen from outside**, `SRC/TOOLS/viewer-timing.py`, 1920 × 1080 points, continuous view, three rounds of 5 starts with 60 notches each, and three
rounds of 24 zoom steps (Control with + and −). Times in ms.

| Scale 1 | `viewer`, `1706` | `viewer-gtk`, `1706` | `viewer`, `2303` | `viewer-gtk`, `2303` |
|---|---|---|---|---|
| Start to the finished first screen | 187 (186 to 191) | **289** (288 to 293) | 193 (187 to 194) | 198 (186 to 200) |
| Notch to first change: median; p95 | 2.8 (2.6 to 2.8); 4.2 | **8.5** (8.3 to 8.8); 17.0 | 2.3 (1.2 to 2.9); 4.0 | **8.3** (8.2 to 8.7); 17.4 |
| Zoom step to first change: median; p95 | 19.5 (18.0 to 20.3); 75.5 | **92.6** (92.6 to 95.4); 116 | 18.2 (18.0 to 19.3); 83.6 | **94.0** (93.1 to 98.1); 119 |
| Zoom step to last change: median; p95 | 20.1; 75.8 | **109**; 133 | 18.7; 84.0 | **113**; 138 |
| Peak memory, scrolling: viewer, worker, sum | 105, 58, 163 | 108, 56, 162 | 105, 49, 154 | 123, 49, 172 |
| Peak memory, zooming: viewer, worker, sum | 185, 71, 255 | 147, 72, 218 | 201, 75, 276 | 162, 75, 238 |

| Scale 2 (3840 × 2160 pixels) | `viewer`, `1706` | `viewer-gtk`, `1706` | `viewer`, `2303` | `viewer-gtk`, `2303` |
|---|---|---|---|---|
| Start to the finished first screen | 251 (247 to 253) | **422** (418 to 427) | 259 (257 to 259) | 328 (324 to 331) |
| Notch to first change: median; p95 | 8.8 (8.7 to 9.1); 14.9 | **19.6** (19.2 to 19.7); 35.5 | 8.8 (8.6 to 8.9); 14.4 | **19.5** (18.7 to 19.9); 37.0 |
| Zoom step to first change: median; p95 | 98.6 (97.2 to 99.7); 125 | 143 (139 to 144); 179 | 105 (105 to 105); 133 | 147 (146 to 147); 190 |
| Zoom step to last change: median; p95 | 101; 148 | **165**; 320 | 107; 183 | **171**; 348 |
| Peak memory, scrolling: viewer, worker, sum | 253, 88, 341 | 360, 85, 445 | 256, 88, 344 | 361, 84, 445 |
| Peak memory, zooming: viewer, worker, sum | 383, 135, 516 | 389, 120, 508 | 408, 128, 537 | 383, 124, 506 |

Bold: more than 1.5 times the existing viewer. "Finished" is the last change anywhere in the window. The first page is there earlier: at scale 1 after 74 to
93 ms in `viewer-gtk` and 153 to 171 in `viewer`, the window itself after 30 and 88 (three starts each, not under the rule above). The
Tk viewer keeps the pictures of zooms it has shown: its first steps take 54 to 86 ms, the ones back 7 to 30.

**The corpus**, 81 files (all that the manifest names; none of the 16 pinned ones is missing), 2,450 pages, 1600 × 1000, continuous, each viewer twice, one
file at a time: `viewer-corpus.sh`, `gui-corpus.sh --jobs 1 --no-again`. The two numbers are the two passes.

| | `viewer` | `viewer-gtk` | Threshold |
|---|---|---|---|
| Files opened, pages displayed | 81, 2,450 | 81, 2,450 | all: **met** |
| Time to display a page: median | 48 / 48 ms | 40 / 40 ms | |
| Time to display a page: p95 | 183 / 183 ms | 239 / 241 ms | ≤ 500 ms: **met** |
| Time to display a page: longest | 1,471 / 1,471 ms | 1,569 / 1,561 ms | |
| Pages over 500 ms / over 5 s | 13, 14 / 0 | 13, 14 / 0 | none over 5 s: **met** |
| Peak memory of the viewer: median, largest file | 155, 245 MiB | 97, 220 MiB | ≤ 1 GiB: **met** |
| Peak memory of the worker, largest file | not taken | 266 MiB | ≤ 1 GiB: **met** |
| Monitor refusals, crashes | 0, 0 | 0, 0 | 0: **met** |
| Sessions on three papers | 3 of 3 | 3 of 3 | all: **met** |

"Next page" is not comparable: the Tk driver goes on when the page is there, the other one when its neighbours are drawn too (1.3 and 48 ms).

**The frames of the whole window**, `viewer-gtk-times`, 1920 × 1080 points, tool bar, status line and side bar with the outline, 600 notches 17 ms apart, 15
down and 15 up, on `1706` ("pages asked": 1,150 notches down through `2303`), five runs each. No monitor refusals. Times in ms, one number for each run.

| Run | Scale | Median | p95 | Longest | p95 of input to frame | Peak memory: viewer, worker (MiB) | Gate for p95 |
|---|---|---|---|---|---|---|---|
| Page fit | 1 | 5.7 / 5.7 / 5.6 / 5.8 / 5.6 | 9.4 / 9.4 / 9.3 / 9.4 / 9.8 | 27 | 9.4 / 9.3 / 9.2 / 9.4 / 9.7 | 101, 54 | 16.7: **met** |
| Page fit | 2 | 14.4 / 14.4 / 13.9 / 13.8 / 14.0 | 22.9 / 23.2 / 22.8 / 22.6 / 23.1 | 44 | 26.7 / 26.7 / 26.6 / 25.1 / 26.5 | 306, 84 | 33: **met** |
| Page fit, pages asked | 1 | 5.4 / 5.4 / 5.4 / 5.4 / 5.4 | 10.9 / 10.8 / 12.0 / 10.7 / 10.7 | 54 | 10.8 / 10.7 / 11.7 / 10.7 / 10.7 | 176, 71 | 16.7: **met** |
| Page fit, pages asked | 2 | 15.6 / 15.8 / 16.2 / 15.6 / 16.0 | 27.2 / 26.6 / 27.3 / 26.6 / 27.8 | 63 | 30.3 / 30.2 / 30.9 / 30.2 / 30.7 | 367, 103 | 33: **met** |
| A whole page selected | 1 | 6.5 / 6.5 / 6.6 / 6.5 / 6.6 | 9.6 / 10.1 / 10.0 / 10.0 / 10.0 | 29 | 9.6 / 10.0 / 10.0 / 10.0 / 10.0 | 113, 54 | 16.7: **met** |
| A whole page selected | 2 | 16.7 / 16.9 / 16.9 / 16.7 / 17.1 | 26.3 / 25.6 / 25.7 / 25.4 / 26.5 | 48 | 30.1 / 29.8 / 29.8 / 29.6 / 29.9 | 306, 83 | 33: **met** |
| 100 highlights and 30 notes a page | 1 | 7.9 / 7.9 / 7.8 / 8.0 / 7.9 | 11.2 / 11.1 / 11.2 / 11.3 / 11.3 | 31 | 11.2 / 11.1 / 11.2 / 11.3 / 11.2 | 111, 55 | 16.7: **met** |
| 100 highlights and 30 notes a page | 2 | 20.3 / 20.7 / 20.8 / 21.0 / 20.9 | 29.0 / 29.3 / 30.7 / 29.3 / 30.0 | 56 | 33.1 / 33.8 / 34.9 / 33.5 / 34.2 | 349, 83 | 33: **met** |
| Thumbnails open | 1 | 4.8 / 5.5 / 5.6 / 5.5 / 5.2 | 10.3 / 9.8 / 10.2 / 10.1 / 9.5 | 28 | 10.3 / 9.8 / 10.2 / 10.0 / 9.5 | 105, 54 | 16.7: **met** |
| Thumbnails open | 2 | 14.2 / 14.1 / 13.7 / 14.2 / 14.6 | 24.6 / 24.8 / 24.3 / 24.6 / 25.2 | 43 | 28.5 / 28.7 / 28.3 / 28.7 / 29.7 | 306, 84 | 33: **met** |
| 800 %, tiles | 1 | 8.2 / 8.2 / 7.9 / 8.0 / 8.4 | 11.4 / 11.5 / 9.5 / 9.7 / 11.3 | 30 | 14.1 / 14.2 / 13.1 / 13.1 / 13.5 | 236, 165 | 16.7: **met** |
| 800 %, tiles | 2 | 31.6 / 32.9 / 30.9 / 30.8 / 32.0 | 34.0 / 39.6 / 33.1 / 32.7 / 36.0 | 60 | 33.3 / 38.9 / 32.6 / 32.1 / 35.3 | 508, 161 | 33: **missed** in 4 of 5 |

Selection and marks at 800 % and scale 2 were over the gate before (34.2 and 64.2, sections above); measured again in the last section: they still are.

**A mixed session**, the scenario of `interleave.sh` with real keys and pointer (`SRC/TOOLS/viewer-memory.py --interleave`), `1706`, three runs each: zoom, search,
thumbnails and page changes that overlap, then 600 and 800 %.

| Peak memory in MiB | `viewer` | `viewer-gtk` | Ceiling |
|---|---|---|---|
| Viewer | 350 / 351 / 350 | 216 / 235 / 231 | 1024 |
| Worker | 167 / 167 / 167 | 158 / 157 / 157 | 512 |
| Both at one moment | 518 / 519 / 518 | 373 / 392 / 388 | |

`interleave.sh` itself, which also looks into the Tk viewer's pools, passes as before (tiles 504, page pictures 172.6 of 352 MiB). It has no counterpart for the new viewer.

**A long session**, the wheel for 10 minutes over `www.ntsb.gov-AAR0701` (173 pages), 1920 × 1080, `viewer-memory.py --scroll 10`:

| MiB | `viewer` | `viewer-gtk` |
|---|---|---|
| Viewer, minute 1; minute 10 (six readings each, lowest to highest) | 249 to 280; 247 to 277 | 79 to 80; 75 to 103 |
| Viewer, at rest at the end | 243 | 75 |
| Peak: viewer, worker, both at one moment | 325, 59, 376 | 189, 58, 243 |

**Neither grows.** The document asks to be shown page by page, so the wheel turned pages, through the whole report and back about 15 times, one run
each. Other work ran on the machine in that time, which changes times and hardly memory.

**At rest** the new viewer woke 8 times in the last 5 s of 12 idle ones (row 30.28 counted 8 to 9). A picture was drawn 1 to 36 ms after its answer, few in each run.

### Where the time goes

| What | Cause | Whose |
|---|---|---|
| **Zoom with Control held**, 93 instead of 18 ms | While Control is down, the pages are covered with a grid of about 2,000 invisible views, because lean-gtk does not tell a view where the pointer is when the wheel turns (`cells`, `Gui/Canvas/Draw.lean`; need N1). Pressing Control costs a frame of 14 to 20 ms in which nothing changes; a step with it held 28 ms, the same step from the tool bar 2.4 ms. `perf`: 90 % of the time is lean-gtk comparing, measuring and placing the tree | lean-gtk: N1. Ours is done (30.57): few blocks, cells only under the pointer |
| **Start of a paper with an outline**, 289 instead of 187 ms | The outline is asked for with the priority of the neighbour pages and after them (`Gui/Side.lean:75`), so the side bar opens only when these are drawn, and the page moves. In `2303` these are drawn sooner | ours, done (30.56) |
| **A notch**, 8.5 instead of 2.8 ms | Every frame paints the whole window: `Surface.clampTo` 22 % (44 at 800 % and scale 2), `SolidRow.loop` 8 (17), `PixelFormat.Fast.loop` 7 (9), `memcpy` 7 (6). `clampTo` is called for each colour of each pixel, also of opaque ones. The path that only moves the old picture (`PageShift.lean`) needs the pages to be alone in the window. Tk moves the canvas | lean-gtk: `Graphics/Surface.lean`, `Graphics/Fast/SolidRow.lean`, `Graphics/Fast/PageShift.lean` |
| **800 % at scale 2**, p95 33 to 40 ms | The same; the page fills the whole canvas there. 30.11 measured 26.4 to 26.5 with the same shares in `perf`; why it is more now was not found | lean-gtk |
| **p95 of the corpus**, 241 instead of 183 ms | One file, `arxiv-1303.5076`; without it 177 and 171. When the pages rest, their text is asked for (`rested`, `Gui/Overlay/Text.lean:174`), and nothing drops that request when the reader goes on. The text of page 3 takes long; each new page waits the 250 ms after which a worker may be stopped (`preemptMs`, `Worker/Client.lean:471`), the worker is killed, a new one started, and the request queued again (`Client.lean:641`): over 30 workers in one pass | ours, done (30.55) |
| **Memory at scale 2**, 360 instead of 253 MiB | Not taken apart. Two shared blocks of the size of the window are 63 MiB of it | open |

### After the repairs (30.55 to 30.57)

2026-12-28, the same machine, tools and rule for a quiet machine; before (commit `45d9a612`) and after in turn, three rounds, the corpus two passes. Times in ms.
The zoom at scale 2, the frames with Control held and the corpus were measured with a build that lacked only the last change of 30.56, which concerns the
opening of a document; zoom at scale 1 was measured again after it, with the same result.

**Seen from outside**

| | `1706`, before | `1706`, after | `2303`, before | `2303`, after |
|---|---|---|---|---|
| Start to the finished first screen, scale 1 | 289 (284 to 289) | **102** (101 to 103) | 195 (194 to 197) | **116** (116 to 119) |
| Start to the finished first screen, scale 2 | 418 (417 to 422) | **227** (222 to 231) | 327 (324 to 331) | **235** (233 to 238) |
| First page readable, scale 1 (nine starts) | 97 (74 to 102) | 99 (75 to 102) | 112 (81 to 117) | 113 (81 to 116) |
| Zoom step to first change, scale 1: median; p95 | 91.4; 116 | **41.7**; 49 | 97.7; 120 | **45.1**; 54 |
| Zoom step to last change, scale 1: median; p95 | 109; 133 | 80.2; 100 | 115; 139 | 87.3; 107 |
| Zoom step to first change, scale 2: median; p95 | 145; 178 | **59.0**; 71 | 148; 184 | **63.1**; 78 |
| Zoom step to last change, scale 2: median; p95 | 165; 319 | 119; 208 | 172; 346 | 125; 238 |
| Notch to first change, scale 1; scale 2 | 9.0; 19.9 | 9.0; 19.9 | 8.6; 20.0 | 8.6; 20.1 |

**Frames with Control held** (`viewer-gtk-times`, `1706`, median and longest of three runs)

| | Scale 1, before | Scale 1, after | Scale 2, before | Scale 2, after |
|---|---|---|---|---|
| Control pressed | 17 to 23; 28 | no frame | 34 to 36; 44 | no frame |
| Zoom step with + | 18; 69 | 7; 31 | 44; 112 | 17 to 19; 59 |
| Zoom step with the wheel | 18; 44 | 7; 24 | 37 to 39; 69 | 17; 53 |
| For comparison, a step without Control | 8; 29 | 7; 27 | 18 to 19; 64 | 14; 56 |

**The corpus** (`viewer-gtk`, 81 files, 2,450 pages, all displayed, no refusals; the two passes)

| | Before | After |
|---|---|---|
| Time to display a page: median | 40 / 40 | 39 / 39 |
| p95 | 238 / 240 | **189 / 188** |
| p95 without `arxiv-1303.5076` | 175 / 180 | 180 / 174 |
| Longest | 1,548 / 1,564 | 1,569 / 1,556 |
| Pages over 250 ms | 114 / 115 | 72 / 72 |
| Worker processes | 127 / 127 | 84 / 84 |
| `arxiv-1303.5076` alone, three rounds: worker processes | 47 / 47 / 47 | 4 / 4 / 4 |
| … median | 322 / 323 / 324 | 83 / 83 / 89 |
| … p95 | 862 / 857 / 885 | 857 / 868 / 860 |
| … pages over 250 ms, of 69 | 51 | 9 |

The p95 of that one file does not change: its slowest pages take that long to draw. What is gone is the wait of all the others.

**The gates** still hold (page fit, side bar open, three runs, no refusals): p95 of a frame 8.7 / 8.8 / 8.8 at scale 1 and 20.0 / 19.9 / 20.0 at scale 2; with pages
asked 10.1 / 10.2 / 10.1 and 23.7 / 23.9 / 23.8.

**What was done.** 30.55: the text of a page is given up when the page is left, unless a search, a selection or a copy needs it (`leave`, `Gui/Overlay/Text.lean`).
30.56: the first document's outline is asked for as soon as its facts are there, and both are given to the program together if it takes at most 10 ms (the
worker takes 1 to 6); if not, the pages wait up to 50 ms more (`Session.withOutline`, `Side.openWith`). Asked for before the facts it would have held up a document
whose outline is slow, and a worker that hangs would have cost two deadlines. Asked for by the program after the facts it cost a frame, and the first page came
14 ms later. 30.57: the pages are covered with few large blocks, and only the block under the pointer has cells, 32 points wide
(`Gui/Canvas/Draw.lean`); what precision that costs is in `viewer-gtk-differences.md`.

### macOS and Windows

`viewer-timing.yml` measures the new viewer in the same job as the existing one, on the same machine and in turn. **On these shared machines only the
comparison of the two viewers counts, not the absolute numbers**: the first run on macOS had a load of 8 to 19 on 3 cores. What can be judged there:

* Yes: every file opens and every page comes, no turn over 5 s, no refusals, the exit code, and peak memory up to 1 GiB. The job fails when
  one of these fails, except the memory of `viewer-gtk`, which is only printed.
* Only as an indication: p95 to display ≤ 500 ms and the frame times. If they hold there, they hold on a user's machine of that kind. If they are missed, that
  shows nothing by itself: the existing app missed 500 ms there too. The tables print "yes" or "NO", and the job does not fail for it.
* The gate at 1920 × 1080 needs a window of that size. The runner's desktop may be smaller; the log says what the window got.

`LeanPdfGtkSmoke` and `viewer-gtk-win-smoke.exe` are the viewer unchanged, with its host, monitor and worker, and a meter around its window
(`GuiTests/WindowTimes.lean`, run by `SRC/TOOLS/gui-times.py`). A frame there lasts from the wake-up of the program to the return of the call that gave the picture to the
system; when it is on the screen, nobody says.

| macOS, the pinned corpus | `LeanPdf.app` | `viewer-gtk` | Threshold |
|---|---|---|---|
| Files, pages | 16, 326 of 326 pages, twice | 16, 326 of 326 pages, twice | all |
| Page asked for to there: median / p95 / longest | 170.9 / 603.3 / 2386 | 174.2 / 482.9 / 885 (one round 504, one 451) | p95 ≤ 500 ms |
| Next page to complete view: median / p95 | 150.8 / 397.9 | 207.3 / 537.9 | |
| Start of the measuring program to the first complete view (another definition for each) | 417 (median) | 706 (median) | |
| Peak footprint: app, worker, sum | 169, 109, 263 MiB | 188, 57, 345 MiB | ≤ 1 GiB |
| Frame while scrolling, `1706` and `2303`: median / p95; window | no such measurement | 7.8 / 16.1; 1024 × 643 at scale 1, all the desktop gave, so **the gate for 1920 × 1080 is not shown** | 16.7 ms at scale 1, 33 at 2 |

The app is measured in headless sessions, the new viewer in a real window, so it draws its frames in the same time.

| Windows | `viewer.exe` | `viewer-gtk-win.exe` | Threshold |
|---|---|---|---|
| Start to the finished first screen, `1706`; `2303` | 834; 855 | 1103; 883 | |
| Zoom step to first change; to last change | 78 to 80; 110 to 112 | 159 to 175; 316 to 350 | |
| Notch to first change: median / p95 | 31.9 / 47.5 | 46.5 / 62.8 | |
| The pinned corpus: start; Page Down to last change | 912; 77.3 | 848; 95.0 | |
| Peak working set: viewer, worker, sum | 211, 84, 322 MiB | 195, 84, 323 MiB | ≤ 1 GiB |
| Page asked for to there, inside the program: median / p95 / longest | no such measurement | 259 / 706 / 1356, 325 pages in 15 files: **over 500** | p95 ≤ 500 ms |
| Frame while scrolling, `1706` and `2303`: median / p95; window | no such measurement | 18.7 / 30.2; 1920 × 1061 at scale 1: **over 16.7** | 16.7 ms at scale 1, 33 at 2 |

Both tables: run 52212577567 on `45d9a612`, 2026-12-28, before the repairs 30.55 to 30.57; the runs after it are below ("macOS and Windows again"). macOS on a virtual M1 with 3 cores, 7 GB, load 5 to 7;
Windows Server 2025 on 4 shared x86-64 cores without a graphics card. No refusal, no turn over 5 s, every exit code 0. Windows had 15 of the 16 files.

* macOS shows pages as fast as the app does. Next page takes longer (207 against 151 ms); the app has no window to draw in that time.
* Windows misses both limits on this machine, which was a slow one; on faster ones it meets them (next section).
* On Windows the memory of "all children" in this run is wrong for some files (979 MiB for a worker, the same to three decimals in two programs): an old process
  with the number of a parent that was gone was counted. The table leaves those out; `viewer-timing.py` now asks when a process was made.

### macOS and Windows again (30.c11)

Runs 52225873570 on `12a6b0f3` (the new pin, before 30.55 to 30.57), 52239368135 on `cbd7ca7b` (after them) and 52246591262 on `e850418b` (the same viewer
as `cbd7ca7b`), 2026-12-28. ms.

| Windows, 1920 × 1061 at scale 1 | `45d9a612` (first run) | `12a6b0f3` | `cbd7ca7b` | `e850418b` | Threshold |
|---|---|---|---|---|---|
| For the machine: `viewer.exe`, start, `1706`; `2303` | 834; 855 | 489; 499 | 482; 484 | 705; 712 | |
| Frame while scrolling, ten sessions: median / p95 | 18.7 / 30.2 | 8.4 / 12.7 | 8.3 / 12.4 (11.6 to 13.1) | 5.4 / 23.9 (22.0 to 24.4) | 16.7: met on the faster machines, **missed** on the slower |
| Page asked for to there: median / p95 / longest | 259 / 706 / 1356 | 93 / 401 / 562 | 89 / 344 / 501 | 195 / 602 / 870 | p95 ≤ 500: met on the faster machines, **missed** on the slower |
| Start to the finished first screen, `1706`; `2303` | 1103; 883 | 607; 519 | 340; 339 | 485; 501 | |
| Zoom step with Control: to first change; to last change, `1706` | 159; 316 | 95; 187 | 57; 128 | 79; 220 | |
| Peak working set: viewer, worker, sum, `1706` | 195, 84, 323 MiB | 192, 82, 317 | 185, 82, 309 | 184, 82, 309 | ≤ 1 GiB |

GitHub gives machines of different speed, as the existing viewer shows: the first and the last run had slow ones. **So the limits hold on the faster kind and not on the
slower, and nothing here shows them for a user's PC**; that run is asked for in `windows-verification.md`. The two runs in the middle had like machines: what differs there is the repairs. `viewer.exe` takes 48 and 79 ms for a zoom step, so the first change now comes about as soon and the last one later.

| macOS | `LeanPdf.app` | `viewer-gtk`, `cbd7ca7b` | Threshold |
|---|---|---|---|
| Page asked for to there: median / p95 / longest | 178 / 615 / 2238 | 161 / 451 / 1150 (rounds 452 and 421) | p95 ≤ 500: met; before 483 and 518 |
| Next page to complete view: median / p95 | 152 / 419 | 182 / 542 | |
| Peak footprint: app, worker, sum | 169, 108, 263 MiB | 150, 60, 265 | ≤ 1 GiB |
| Frame while scrolling: median / p95; window | no such measurement | 7.5 / 16.3 (sessions 10.9 to 23.0); 1024 × 643 | see the next table |

The runner's display then got its largest mode, 1920 × 1080 (`display-mode.swift`), so the window had 1920 × 939. Run 52246591262 on `e850418b`, the job twice, on two machines:

| macOS, 1920 × 939 at scale 1 | First | Repeated | Threshold |
|---|---|---|---|
| Frame, p95 of the five sessions, `1706` | 10.0, 9.6, 9.6, 10.6, 9.6 | 18.1, 16.5, 17.3, 17.1, 18.1 | 16.7 |
| The same, `2303` | 14.6, 14.5, 14.9, 29.8, 23.8 | 19.1, 18.7, 19.4, 19.5, 18.8 | 16.7 |
| All ten: median / p95 | 7.1 / 18.9 | 10.4 / 18.5 | 16.7: **missed** in both, 9 of 20 sessions within it |
| Page asked for to there, p95, two rounds; `LeanPdf.app` beside it | 324, 315; 437 | 404, 420; 579 | 500: met |

The same program needs twice as long on one of these machines as on the other. **The limit is not shown for macOS** on these machines; a real Mac meets it (next section).

No refusal, no turn over 5 s, every exit code 0, all 326 pages on macOS (twice) and all 325 on Windows.

### A real Mac (30.c11, check D1 of `mac-checks.md`)

Measured 2026-12-28 on a MacBook Pro (Mac17,6, Apple M5 Max), macOS 27.2.1, on mains power, with its built-in display (scale 2, up to 120 Hz) and an external one of
1920 × 1080 (scale 1, 60 Hz). Commit `c62f9e9c`, and the same with the round scroll bar ("new bar": the thumb with round ends on a lighter
trough, not committed when it was measured). `gui-times.py --scroll --size 1920x1080` with `1706` and `2303`; each session is 1200 notches. ms; one p95 for each session.

| Frame while scrolling | Program | Sessions | Median / p95 / longest | p95 of each session | Threshold |
|---|---|---|---|---|---|
| 1920 × 1018 at scale 1 | `c62f9e9c` | 6 | 4.9 / 7.3 / 16.7 | 7.1, 7.4, 6.8, 7.6, 7.1, 8.0 | 16.7: met |
| | new bar | 6 | 4.8 / 7.2 / 16.0 | 6.8, 7.3, 7.2, 7.3, 6.9, 7.3 | 16.7: met |
| 3456 × 1956 at scale 2 | `c62f9e9c`, busier machine | 10 | 6.8 / 18.5 / 30.6 | 12.5 to 25.8 | 33: met |
| | `c62f9e9c` | 4 | 4.9 / 12.3 / 23.2 | 12.1, 12.5, 11.6, 12.0 | 33: met |
| | new bar | 4 | 5.2 / 14.8 / 27.8 | 11.7, 12.6, 12.6, 15.9 | 33: met |

| The pinned corpus, 16 files | `LeanPdf.app` | `viewer-gtk`, `c62f9e9c`, 3200 × 1956 at scale 2 | Threshold |
|---|---|---|---|
| Pages | 326 of 326 | 326 of 326 | all |
| Page asked for to there: median / p95 / longest | 64 / 218 / 682 | 62 / 210 / 613 | p95 ≤ 500: met |
| Next page to complete view: median / p95 | 59 / 147 | 85 / 268 | |
| Peak footprint: app, worker | 176, 110 MiB | 361, 137 MiB (391 for the program while scrolling) | ≤ 1 GiB: met |

What to know when reading them:

* **The machine was not quiet.** A Docker sandbox took nearly eight cores (median) during the ten sessions at scale 2. During the corpus runs it was mostly idle, with
  peaks of seven cores, and at the ends of the other runs it took between almost none and eight. The old and the new bar ran in turn; the slowest session of the new one (15.9) was the last, with the sandbox at eight cores
  when it ended. Whether the new bar costs anything at scale 2 is therefore not settled; at scale 1 it does not.
* 1018 points is the height that the external display leaves below the title bar. At scale 2 the window is as large as the built-in display allows.
* The viewer opens on the display that is active. For these sessions a small library outside the repository, loaded into the measuring program only, moved the window to
  the display named; it does nothing after that. The corpus run had no such help.
* The two programs' page times are not strictly comparable: the app is measured without a window, as above.
* No refusal, no turn over 5 s, every exit code 0.

### Lag on a Mac: 120 inputs a second

The check above plays notches one after the other. A trackpad does not wait: 1200 inputs in 10 s, `1706`, 3456 × 1956 at scale 2, the same Mac, 2026-12-28.
`before` is `c62f9e9c` with the round bar; `after` has the changes below. A rate under 120 means that the picture is still behind when the hand has stopped.

| Input | Before: inputs handled a second, frame median / p95 | After |
|---|---|---|
| Selecting at 300 % | 25; 19.5 / 26.1 ms | 120; 2.9 / 7.5 ms |
| Scrolling at 300 % | 27; 8.4 / 34.4 ms, and 1.9 more frames for each input | 46; 19.3 / 21.7 ms |
| Scrolling, whole page in view | 43; 16.3 / 28.9 ms | 79; 12.2 / 13.1 ms |
| Pinch (nothing changed here) | 31; 31.6 / 50.3 ms | 41; 25.4 / 28.3 ms |

The machine was less busy after than before: the pinch shows by how much, about a quarter. One session each.

* **Selecting** looked for the nearest character with exact fractions, for each character of the page. Whole numbers now rule out nearly all of them
  (`Select.nearestFast`, equal to `nearest` by proof), and each movement costs one frame instead of two. `LeanPdf.app` uses the same function: 19 to 28 ms of processor time a
  movement before, 3 to 5 after (pages 1 and 2).
* **Scrolling** kept a pause that only the X server needs, and each of its two timers drew a frame (`Options.pauses`, off on macOS).
* **Scrolling `LeanPdf.app` in a long document** decoded the places of all pages twice for each step, with big numbers (`FfiView.getI64Fast`, equal to `getI64` by proof). A made
  file of 1500 pages, 120 steps a second: 12 % of the main thread's turns took over 16.7 ms, now none in the same run; it was busy for 64 % of the time, now 17 %. In a paper of 100 pages no
  turn was late before either, so if scrolling lags in a file of that size the cause is another one.
* **What was left was in lean-gtk**: it drew a frame for each input that waits ([59](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/59)), also when nothing changed ([60](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/60)), and a moved
  page cost about 20 ms at scale 2 ([61](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/61)). With the pin `ec6d5ed7`, which has all three, every scene ends
  with its input. Pictures a second, frame median / p95: scrolling at 300 % 102, 8.9 / 11.7 ms; whole page 119, 6.6 / 8.3; pinch 60, 16.5 / 19.6; selecting 5.6 / 8.0, and
  two inputs in three change no pixel. With the Draw tool nothing is merged, so that a stroke keeps every place (`HostMac.macMerges`).

`LeanPdfGtkSmoke --feel SCENE LOG FILE` measures it (`GuiTests/MacSmoke.lean`), with `fit`, `scroll`, `diagonal`, `pinch`, `select` or `selected`.

### How to repeat it

The two programs in turn, one at a time, on a quiet machine:

```
python3 -I SRC/TOOLS/viewer-timing.py --runs 5 --steps 60 --json a-1.json PROGRAM FILE...
python3 -I SRC/TOOLS/viewer-timing.py --runs 1 --steps 0 --zooms 24 --json b-1.json PROGRAM FILE...
python3 -I SRC/TOOLS/timing-table.py a-*.json      # and b-*.json by themselves
python3 -I SRC/TOOLS/viewer-memory.py --interleave PROGRAM FILE
python3 -I SRC/TOOLS/viewer-memory.py --scroll 10 PROGRAM FILE
```

For scale 2: `--size 3840x2160 --scale 2` and `--geometry 3840x2160` for `viewer`, which counts in pixels, or `--geometry 1920x1080` for `viewer-gtk`, which
counts in points. `Xvfb -dpi` alone leaves `viewer-gtk` at scale 1, because lean-gtk takes the scale from the monitor's size in millimetres. `--scale` sets both.

## The pin `e85bc076` (30.54, 2026-12-28)

`viewer-gtk-times` before the pin moved and after it, in turn, five runs each, Linux in the sandbox, Xvfb, 1920 × 1080 points, `1706`, tool bar, status line
and side bar with the outline; one click on the page, then 600 notches 17 ms apart, 15 down and 15 up. "New" also has the change of 30.40
to the text fields. Before each run other programs used under 0.4 cores for a second; nine runs that began otherwise were repeated.
Milliseconds, one number for each run; no monitor refusals.

| Zoom | Scale | Pin | Median | p95 | Median of the p95 | Longest | Gate |
|---|---|---|---|---|---|---|---|
| Page fit | 1 | old | 5.7 / 5.6 / 5.6 / 5.6 / 5.5 | 9.4 / 9.3 / 9.3 / 9.6 / 10.7 | 9.4 | 30 | 16.7: met |
| Page fit | 1 | new | 5.2 / 5.1 / 5.1 / 4.9 / 5.2 | 8.8 / 8.7 / 8.6 / 8.3 / 8.7 | 8.7 | 30 | 16.7: met |
| Page fit | 2 | old | 14.3 / 13.8 / 13.8 / 15.0 / 13.9 | 22.9 / 22.7 / 22.4 / 24.3 / 22.3 | 22.7 | 64 | 33: met |
| Page fit | 2 | new | 12.1 / 12.0 / 12.1 / 12.0 / 12.0 | 20.6 / 20.0 / 20.3 / 20.5 / 20.2 | 20.3 | 54 | 33: met |
| 800 % | 1 | old | 8.0 / 7.9 / 7.9 / 7.9 / 7.9 | 9.8 / 9.7 / 9.7 / 9.5 / 9.5 | 9.7 | 42 | 16.7: met |
| 800 % | 1 | new | 6.8 / 6.7 / 6.8 / 6.8 / 6.8 | 7.9 / 8.0 / 8.6 / 14.1 / 9.4 | 8.6 | 34 | 16.7: met |
| 800 % | 2 | old | 31.0 / 31.3 / 31.6 / 31.3 / 30.9 | 33.0 / 33.8 / 37.7 / 33.7 / 32.8 | 33.7 | 69 | 33: missed |
| 800 % | 2 | new | 26.0 / 26.3 / 26.2 / 26.6 / 26.0 | 27.8 / 28.6 / 27.9 / 28.3 / 27.8 | 27.9 | 58 | 33: **met** in 5 of 5 |

**A page all selected, and marks, at 800 % and scale 2** (commit `cbd7ca7b`, the same way, tool bar, status line and side bar shown, three runs each; ms):

| What is shown | Median | p95 | Longest | Gate 33 |
|---|---|---|---|---|
| The whole page selected | 41.2 / 41.4 / 41.4 | 44.4 / 44.6 / 44.9 | 78 | **missed** |
| 100 highlights and 30 notes on the page | 47.3 / 52.5 / 49.4 | 56.8 / 58.2 / 58.1 | 68 | **missed** |

So the gate holds for scrolling a document at every zoom measured, but not when a selection or highlights cover most of the window at 800 % on a screen of
scale 2: about 20 to 24 pictures a second there. The pixels under them are painted twice (needs N12 and N14 of `lean-gtk-requirements.md`). At page fit both
are within it (tables above). The longest "input to frame" of these runs, about 3 s, is no delay: a press of + at the
largest zoom draws nothing, and its time runs until the first notch.

A letter typed into a note of 20,000 characters, the most a note can grow to, takes
0.7 s of processor time in a real window.
