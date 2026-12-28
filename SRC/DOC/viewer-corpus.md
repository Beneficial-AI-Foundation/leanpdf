# The viewer on the corpus (M8 check)

Task 8.5 (Plan.md §6 Phase 8, milestone **M8: daily-drivable viewer on the corpus**; §8 native
app). `SRC/TOOLS/viewer-corpus.sh` drives the compiled `viewer` over every PDF in
`SRC/TEST/corpus/files/` and through a scripted reading session, and turns "daily-drivable" into
measured numbers. The viewer itself is not changed for this: the driver only uses what the
running viewer already offers (its Tk interpreter, its menus, key and mouse bindings).

**The lean-gtk viewer** (`viewer-gtk`, phase 30) has its own script and its own results at the end of this
file: [The lean-gtk viewer](#the-lean-gtk-viewer-task-3015). Everything before that section is about the Tk viewer.

## Running it

    lake build viewer-test             # the viewer plus its test hooks (task 17.4a)
    SRC/TOOLS/viewer-corpus.sh [--no-build] [--json OUT] [--out DIR] [--timeout SEC] \
                             [--no-session] [--no-corpus] [--pdfjs DIR] [FILE.pdf ...]

Without files it takes `SRC/TEST/corpus/files/*.pdf` (git-ignored; see `SRC/DOC/corpus.md` to fetch it).
`--json OUT` writes every number below (per file, per page, per session step) as JSON;
`--out DIR` keeps the raw driver logs (otherwise a temporary directory is removed);
`--timeout` is the hard limit per file (default 900 s; the driver and then the viewer are
killed and the file counts as a crash). The exit status is 0 exactly when M8 holds under the
thresholds below. `--pdfjs DIR` (task 16.6) also checks each session's saved file with pdf.js:
DIR is an installed `pdfjs-dist` (`npm install pdfjs-dist@4.10.38` in a scratch directory
outside the repository; nothing here is a project dependency), `node` comes from `$NODE` or
`PATH`; without them the check is reported as skipped. Install `Xvfb`, Tk 9.0 and `python3`.
For the optional session checks, install `qpdf` and `node`. With the
[private Tk installation](../../README.md#linux-source-build),
run `export PATH="$HOME/.local/leanpdf-tk/bin:$PATH"` so the driver finds `wish9.0`.
A full run over the 81 corpus files
takes about 5 minutes on the sandbox (8 cores, one file at a time).

### How it drives the viewer

* Every file gets its **own Xvfb** (display `:140`–`:199`, the first free one; the script never
  uses `$DISPLAY`, so a stale `:99` does not matter, and never `xvfb-run`) and is killed after
  the file. The viewer runs at `LEANPDF_VIEWER_GEOMETRY=1600x1000` in the continuous view
  (`LEANPDF_VIEWER_VIEW=continuous`), Automatic Zoom (125 % on the corpus' Letter/A4 pages
  with the outline sidebar open), substitute fonts on (the default).
* The driver is a small Tcl script run by `wish` on the same display. It reaches the viewer's
  interpreter with Tk's **`send`** (the viewer registers as Tk application `tk`) and only
  evaluates what a user's input would cause: `.menubar.go invoke {Next page}`, `event generate`
  of keys and clicks, the find bar, the context menu, Ctrl+S / Ctrl+W.
* It **instruments** the viewer from the outside: `::leanpdf::emit` — the single Tcl command
  through which every Tk event reaches the Lean code — is renamed and wrapped by a procedure
  that times each event (`clock microseconds`), and execution traces on `image` and `.c` note
  which page photos (`image create photo ::leanpdf::pgN`) or render-error texts (canvas items
  tagged `perr eN`) each event created. Before task 8.8 rendering was synchronous, so the
  event time was the time-to-display and the time the window was blocked. Since 8.8 pages are
  rendered on worker threads and shown by a later `poll` event; the viewer records each page's
  time from the request of its render to its display in `::leanpdf::ttd(N)`, which the
  wrapper logs with the event, and that is the page's time-to-display; the event times now
  only say how long the window was blocked (`max event`).
* `File > Open` is answered by the driver (`tk_getOpenFile` is replaced in the viewer's
  interpreter by a procedure returning the file), so the measured open starts with an empty
  cache, exactly like opening from the menu (the file was opened once at start-up from the
  command line, which warms the OS file cache).
* **Corpus pass.** Open; then `Go > Next page` until the last page; after each step the
  driver waits (polling with `send`) until the new current page is on screen and no deferred
  render (`after … renderMore` or `after … poll`) is pending, i.e. the pages in view and one more each side are
  rendered (`View.wantedPages`). Recorded per file: whether it opened (status line without
  `cannot open`/`cannot read`, at least one page), the page count, for every page the
  **time-to-display** = the duration of the event that put the page on screen (render +
  photo upload + overlay; for page 1, the render time the status line reports, since the open
  event also parses the file), the **wait** after each Next page (from the click until the
  page is on screen; ≈ 0 when the page was already rendered as a neighbour), every event over
  5 s (**hang**: the window is frozen that long), render errors, the viewer's exit status and
  stderr (a crash = non-zero/signal exit, the viewer vanishing mid-run, or the hard timeout),
  and the **peak RSS** (`VmHWM` of `/proc/PID/status`, read every 10 pages and at the end).
* **Session** on three papers — `arxiv-2201.11903` (outline, 43 pages),
  `www.ntsb.gov-AIR2201` (encrypted, AES-256 / R6, 11 pages) and `arxiv-2303.08774` (long,
  100 pages), each on a copy in the work directory: open; click the outline entry at about a
  third of the list (`.ol.t`, `<ButtonRelease-1>` at its row; the page must change); Ctrl+F,
  a word (`arithmetic`, `airplane`, `benchmark`), Enter (F3 once if the page has several
  hits): the status must say `hit k/n on page p`; the current (orange, `#ffa500`) hit's box is
  read once the layout has settled, then the find bar is closed (since task 10.6 a press on
  the page would close it and, at Fit page, lay the page out again under the click; the box
  is kept relative to the page photo); a double click on the hit's word and Ctrl+C: the
  clipboard must contain the word. **Notes (task 16.6, Phase 16):** a drag over the second
  half of the word selects it; a right click inside the selection, `Add note...`: a note on
  those quads opens in edit (step `quad-note`: its dashed quads are drawn); a text, Return
  saves and the editor stays open read-only, Escape closes it (`quad-note-modes`); its icon is
  dragged 40 × 70 px towards the middle of the window: the icon follows, the status says
  `note moved`, one dashed leader line (`quad-note-move`). A double click on the word again
  and `h` highlights it (status `highlighted`, the photo's paper pixel under it
  `255 255 152`); a right click left of it, `Add note...`, a note text with Tcl
  metacharacters and `ü`, Save in the popup (status `note saved`, step `note`); the editor
  is read-only after Save and Escape closes it (`note-modes`); the note dragged 60 × 40 px
  (`note-move`). A click on the highlight selects it, `Edit > Add note...` adds its comment
  (`comment`), Return / Escape (`comment-modes`), its icon dragged 90 × 25 px: `comment moved`
  (it stays the highlight's comment), two leader lines (`comment-move`). The title starts
  with `* `; Ctrl+S answers the first-save question (task 9.r2) with Save As... and
  `FILE-annotated.pdf` (`::leanpdf::autoAnswer` / `autoPath`; status `saved …`); Ctrl+W (title
  back to `LeanPDF`); `File > Open` the saved file: the status must report ≥ 2 saved marks
  and, on the hit's page, the paper under the highlight is yellow again (now drawn by the
  renderer from the appearance stream, `reopen-marks`); and the moved notes are at their new
  places (`reopen-moved`): 4 saved marks; the note's fill (`255 255 152`, the renderer
  drawing the `/Text` appearance) at the new places of the point note and the quad note,
  paper where the point note was; the comment's icon (a canvas item) where it was dropped,
  within 3 px; two leader lines. Ctrl+W, Quit. The script then runs `qpdf --check` on the
  saved file, checks that the original is a byte-for-byte prefix of it (`cmp -n`) and, with
  `--pdfjs`, that pdf.js (`SRC/TOOLS/pdfjs-annots.mjs`) lists the two notes as `/Text` with
  their texts and appearances at the moved icons' places (centres within 3 units) and the
  highlight with the comment as `/Contents` and a `/Popup` whose `/Rect` is the moved icon box:
  its centre, and a side of 4/5 of the text's height, between 8 and 14 (post line `pdfjs`).

### Limits of the method

* `send` must work: Tk refuses it when the X server's access control is off (`xhost +`); the
  private Xvfb started here has it on. Since task 8.7 the viewer deletes `send` at start-up
  unless the test hook `LEANPDF_VIEWER_DRIVE=1` is set, which this script sets. Since task
  17.4a that hook exists only in the test executable `viewer-test`, which this script runs; the
  shipped `viewer` always deletes `send`.
* Times are wall-clock on a shared machine (the sandbox: 8 cores, one viewer at a time); they
  are rendering times of the verified core plus Tk's photo upload, not frame timings.
* Pages are visited front to back with Next page; scrolling with the wheel inside a page
  (task 9.2, the `scroll` smoke benchmark) is not repeated here. A page rendered as a
  neighbour is not rendered again when it becomes current, so every page is measured once.
* The session uses the context menu without its grab (it is unposted before the entry is
  invoked) and generated events; a real pointer and keyboard are not involved.

## What "daily-drivable" means here (proposed thresholds)

M8 holds when, on the whole corpus at 1600×1000 in the continuous view:

1. **Every corpus file opens** (a document with pages; no `cannot open`).
2. **Every page is displayed** (as an image, or — counted separately — as a render-error
   text; neither may be missing).
3. **No crash**: the viewer exits 0 on every file, never disappears mid-run, never needs the
   hard timeout.
4. **No hang**: no single event (render, open, search, save) blocks the window for more than
   **5 s**, and no page's time-to-display exceeds 5 s.
5. **p95 time-to-display ≤ 500 ms** over all corpus pages (median reported; the M7 target of
   a median page < 100 ms compiled is the renderer's own milestone, not this one).
6. **Memory bounded**: peak RSS ≤ **1 GiB** for every file (the page cache is capped at
   256 MiB / 64 entries, Tk holds the photos in view plus two).
7. **The session passes** on the three papers (all steps above, qpdf and prefix checks; the
   pdf.js check when `--pdfjs` is given).

## Results

Measured on commit **b5da79e** (wave 46e; `viewer` built from it unchanged), Linux sandbox
(aarch64, 8 cores, Tk 9.0, Xvfb), 2026-11-20, one full run of `SRC/TOOLS/viewer-corpus.sh`
(about 5 minutes; system load average ≈ 3–4 from other jobs during the run). An earlier run
(at a load of up to ≈ 20, before two timing fixes in the session driver) gave the same corpus
numbers within a few per cent (p95 238 ms, max 2,936 ms, peak 1,413 MiB).

### Summary

| | |
|---|---|
| files opened | **81 / 81** |
| pages displayed | **2,450 / 2,450** (0 render errors) |
| time-to-display, all pages | median **73 ms**, p95 **233 ms**, max **3,394 ms** |
| pages over 500 ms / over 1 s / over 5 s | 47 / 10 / **0** |
| wait after Next page (page usually already rendered as a neighbour) | median 1.3 ms, p95 103 ms, max 2,281 ms |
| open (parse + first page, File > Open) | median 77 ms, max 501 ms (`arxiv-2112.10752`) |
| hangs (any event > 5 s) | **0** (longest event: a 3.4 s page render) |
| crashes / non-zero exits / timeouts | **0 / 0 / 0**; nothing on stderr |
| peak RSS (VmHWM) | median 242 MiB, max **1,417 MiB** (`arxiv-2501.12948`); all others ≤ 534 MiB |
| session (3 papers) | **3 / 3 passed** (every step; qpdf --check ok; original a byte prefix) |

Thresholds: every file opens — yes; every page displayed — yes; no crash — yes; no hang —
yes; p95 ≤ 500 ms — yes (233 ms); **memory ≤ 1 GiB — no** (one file); session — yes.

**M8 does not hold yet under these thresholds, for one reason: the peak memory of
`arxiv-2501.12948`.** Everything else holds with margin. With a 2 GiB bound it would hold;
the threshold is left at 1 GiB on purpose (see *Findings*, F1).

### Findings (for follow-up tasks; nothing was changed in the viewer or the core)

* **F1 — 1.4 GiB peak on one page (memory).** `arxiv-2501.12948.pdf` page 16 holds one
  DCT image of **11881×7646** RGB (90 Mpx, 272 MB decoded). Rendering that page alone
  (`LEANPDF_PAGE=16 inspect --view raster`) peaks at **1,203 MiB RSS** at 72, 90 and 150 dpi
  alike (every other page of the file: 53–58 MiB), so the image is decoded at full resolution
  regardless of the output size and held in several full-size copies. In the viewer the
  page takes 1.0 s and VmHWM jumps from 201 MiB to 1,413 MiB while pages 11–20 are visited.
  Reproduce: `SRC/TOOLS/viewer-corpus.sh --no-session SRC/TEST/corpus/files/arxiv-2501.12948.pdf`, or
  the `inspect` command above under a peak-RSS meter. Suggested follow-up: decode (or
  subsample) to the device resolution / free intermediate buffers early; the image passes
  `Limits`, so this is a footprint issue, not a limit violation.
* **F2 — slow vector pages (not hangs).** Ten pages take over 1 s, the slowest
  `arxiv-2307.09288` p25 3.39 s, `arxiv-2210.00002` p36 2.28 s / p31 1.91 s,
  `arxiv-1303.5076` p22 1.78 s / p23 1.76 s, `arxiv-2112.10752` p32 1.31 s. The core alone
  gives the same (`LEANPDF_PAGE=25 LEANPDF_DPI=125 inspect --view raster
  SRC/TEST/corpus/files/arxiv-2307.09288.pdf` → 2.75 s; `arxiv-2210.00002` p36 2.27 s;
  `arxiv-1303.5076` p22 1.33 s), so it is renderer cost (M7 work), not the shell. Because
  rendering is synchronous, the window is frozen for that time (SRC/DOC/viewer.md, "Not done:
  rendering in a background thread"); in continuous mode this usually happens while the
  page is still a neighbour below the view, i.e. on the Next-page step before it.
  **Fixed by 8.8** (rendering on worker threads, SRC/DOC/viewer.md): on the three files, the
  longest event (the window blocked) went from 2,806 / 2,196 / 1,756 ms
  (`arxiv-2307.09288` / `arxiv-2210.00002` / `arxiv-1303.5076`, all `renderMore`) to 76 / 56 /
  116 ms (open, 1dae337 vs 8.8, same machine); every page displayed, 0 hangs, peak RSS
  506 → 536 MiB. Time-to-display (now from the render's request to its display, so it
  includes waiting behind other renders and the 15 ms poll) is about the same: median 100 →
  110 ms, p95 474 → 520 ms, max 2.8 → 3.5 s (up to four renders share the cores, so a single
  slow page takes a little longer). The 3-paper session passes 3/3 with it.
* **F3 — Tk `send` is enabled in the viewer (defence in depth).** The viewer's interpreter
  registers as Tk application `tk`, and any X client of the same display that Tk's `send`
  access check admits can evaluate arbitrary Tcl in it (`exec` included) — this script relies
  on exactly that. A PDF cannot reach it, so it is outside the threat model of the core, but a
  shell meant to be safe could `rename send {}` in `Viewer.setupScript` unless a test hook asks for it; this script would then need such a
  hook (e.g. keep `send` only when `LEANPDF_VIEWER_DRIVE=1`). **Fixed by 8.7:** `send` is deleted
  unless `LEANPDF_VIEWER_DRIVE=1`; X resources can no longer set script-valued widget options
  either (SRC/DOC/viewer.md, "No Tcl from other X clients").
* No crash, no hang, no render error, no stderr output, no failed session step. The encrypted
  NTSB file (AES-256, R6) saves by incremental update (9.5f) and reopens with its marks.

### Session details

| paper | outline jump | search → hit | copy | save | reopen |
|---|---|---|---|---|---|
| `arxiv-2201.11903` (outline, 43 p.) | `8 Conclusions`: p1 → p9, 279 ms | `arithmetic`: hit on p9, 223 ms | `arithmetic` | 2 marks, 2,231 bytes appended | 2 saved marks, highlight drawn by the renderer |
| `www.ntsb.gov-AIR2201` (encrypted R6, 11 p.) | `Conclusion`: p1 → p8, 318 ms | `airplane`: p1 (wrapped), 255 ms | `airplanes` | 2 marks, 2,561 bytes appended | 2 saved marks, highlight drawn |
| `arxiv-2303.08774` (long, 100 p.) | `Risks & mitigations`: p1 → p11, 270 ms | `benchmark`: p14, 362 ms | `benchmarks` | 2 marks, 1,848 bytes appended | 2 saved marks, highlight drawn |

The copied word is the whole word under the double click (the search matched its prefix).
Save (Ctrl+S, including the strict re-parse of the result and reopening it) took 137, 233 and 165 ms.

### Session with moved notes (task 16.6, M16)

Run on 2026-12-05 on 760b11e plus this task's driver (`viewer` unchanged), Linux sandbox
(aarch64, Tk 9.0, Xvfb), `SRC/TOOLS/viewer-corpus.sh --no-corpus --pdfjs DIR` with pdfjs-dist
4.10.38: **3 / 3 sessions passed, every step** (qpdf --check ok, original a byte prefix, pdf.js
ok). Before this task the session failed on all three papers, after later viewer changes it had
not followed: the current hit is `#ffa500` (no longer `orange`), a press on the page closes the
find bar (10.6) and, at Fit page, lays the page out again under the double click, the first
save asks Overwrite / Save As… / Cancel (9.r2; the driver waited on the modal dialog until the
timeout), and the empty window's title is the app name (now `LeanPDF`). The driver now follows them; CI's
`viewer` job then ran it with `continue-on-error`, so the breakage was not visible there (since
task 27.c2 a following CI step requires all three sessions to pass).

| paper | notes moved (px) | saved | reopened | pdf.js (page units) |
|---|---|---|---|---|
| `arxiv-2201.11903` (p9, Fit page) | quad −40, 70; point −60, 40; comment −90, 25 | 4 marks, 3,640 bytes appended | 4 saved marks; note fills at the new places, paper at the old one; comment icon where dropped; 2 leader lines | Text `[350.3 81.3 364.3 95.3]`, Text `[256.9 102.9 270.9 116.9]`, Highlight `/Contents` + Popup `[306.5 120.8 320.5 134.8]` |
| `www.ntsb.gov-AIR2201` (p1, 125 %) | quad 40, −70; point 60, −40; comment 90, −25 | 4 marks, 4,304 bytes appended | the same | Text `[221.6 353.5 235.6 367.5]`, Text `[165.5 330.0 179.5 344.0]`, Popup `[255.7 327.5 269.7 341.5]` |
| `arxiv-2303.08774` (p14, Fit page) | quad 40, −70; point 60, −40; comment 90, −25 | 4 marks, 3,258 bytes appended | the same | Text `[303.4 338.6 317.4 352.6]`, Text `[235.8 307.2 249.8 321.2]`, Popup `[347.2 299.1 361.2 313.1]` |

Every note editor was read-only after its save and closed by Escape. Rendering page 9 of the
saved `arxiv-2201.11903` with pdf.js (`SRC/TOOLS/pdfjs-annots.mjs … OUT.png 9`), MuPDF
(`mutool draw -r 72`) and poppler (`pdftoppm -r 72`), the pixel at each moved `/Text` icon's
fill is `255 255 152` in all three and the old place of the point note is paper
(`255 255 255`). `mutool show` of the saved objects: both notes `/Subtype /Text /Name /Comment`
with `/AP`, the note on text keeps its `/QuadPoints` (on the word) while its `/Rect` lies about
50 units below them; the highlight carries `/Contents` and `/Popup`, whose `/Rect` is the 14 × 14 moved icon
box (icons on text had that size then; now their side is 8 to 14).

**Sample for the human's check** (M16 (2), Acrobat / Okular): `SRC/TEST/fixtures-write/annots/
moved-notes.pdf`, the same session on `SRC/TEST/golden/text/latin.pdf` (search `paragraph`; the
outline step fails there, the file has none): a note on half of "paragraph" whose icon sits
below-right of the word, the word highlighted with a comment whose icon (its `/Popup /Rect`)
sits right of the word, and a point note "A moved note: drag me back" below the word's left half;
qpdf --check ok, pdf.js lists all three at those places.

### Per file

Time-to-display per page as defined above; open = File > Open (parse + first page).

| file | pages | open ms | median ms | p95 ms | max ms | peak RSS MiB |
|---|--:|--:|--:|--:|--:|--:|
| arxiv-0704.0001 | 37 | 118 | 118 | 182 | 225 | 341 |
| arxiv-0712.3572 | 14 | 81 | 98 | 103 | 163 | 226 |
| arxiv-0801.0001 | 10 | 58 | 50 | 67 | 67 | 181 |
| arxiv-0805.0004 | 21 | 86 | 119 | 359 | 426 | 258 |
| arxiv-0812.0001 | 11 | 114 | 106 | 216 | 216 | 208 |
| arxiv-0903.0001 | 20 | 27 | 48 | 57 | 59 | 232 |
| arxiv-0905.0002 | 45 | 64 | 76 | 86 | 90 | 374 |
| arxiv-1003.0001 | 14 | 111 | 121 | 214 | 294 | 202 |
| arxiv-1008.0003 | 13 | 90 | 115 | 137 | 245 | 205 |
| arxiv-1101.00001 | 12 | 105 | 115 | 216 | 313 | 206 |
| arxiv-1105.2345 | 10 | 55 | 91 | 136 | 136 | 180 |
| arxiv-1207.7214 | 38 | 56 | 95 | 112 | 117 | 347 |
| arxiv-1207.7235 | 42 | 42 | 63 | 80 | 106 | 376 |
| arxiv-1212.00001 | 11 | 60 | 48 | 66 | 66 | 184 |
| arxiv-1301.3781 | 12 | 57 | 61 | 68 | 70 | 184 |
| arxiv-1303.5076 | 69 | 160 | 129 | 1108 | 1776 | 458 |
| arxiv-1406.2661 | 9 | 66 | 70 | 148 | 148 | 175 |
| arxiv-1409.0003 | 30 | 27 | 79 | 87 | 88 | 304 |
| arxiv-1409.0473 | 15 | 70 | 68 | 86 | 150 | 202 |
| arxiv-1409.1556 | 14 | 77 | 74 | 83 | 94 | 196 |
| arxiv-1412.6980 | 15 | 85 | 83 | 145 | 189 | 216 |
| arxiv-1502.03167 | 11 | 84 | 90 | 104 | 104 | 182 |
| arxiv-1503.02531 | 9 | 69 | 72 | 82 | 82 | 173 |
| arxiv-1505.00001 | 4 | 134 | 117 | 166 | 166 | 166 |
| arxiv-1512.03385 | 12 | 87 | 95 | 106 | 135 | 193 |
| arxiv-1602.03837 | 16 | 95 | 98 | 133 | 197 | 216 |
| arxiv-1603.04467 | 19 | 89 | 84 | 128 | 156 | 248 |
| arxiv-1706.00001 | 10 | 115 | 113 | 158 | 158 | 183 |
| arxiv-1706.03762 | 15 | 59 | 64 | 375 | 417 | 235 |
| arxiv-1711.05101 | 19 | 75 | 85 | 347 | 371 | 296 |
| arxiv-1807.06209 | 73 | 146 | 133 | 421 | 825 | 500 |
| arxiv-1808.00001 | 20 | 123 | 110 | 175 | 221 | 241 |
| arxiv-1810.04805 | 16 | 75 | 79 | 150 | 192 | 231 |
| arxiv-1904.00001 | 20 | 64 | 68 | 87 | 87 | 232 |
| arxiv-1912.01703 | 12 | 50 | 67 | 77 | 98 | 189 |
| arxiv-2005.14165 | 75 | 53 | 77 | 506 | 987 | 470 |
| arxiv-2006.00001 | 11 | 85 | 116 | 310 | 310 | 194 |
| arxiv-2006.11239 | 25 | 117 | 102 | 860 | 875 | 397 |
| arxiv-2010.11929 | 22 | 71 | 79 | 240 | 596 | 270 |
| arxiv-2106.09685 | 26 | 88 | 72 | 195 | 492 | 355 |
| arxiv-2111.00001 | 13 | 113 | 135 | 238 | 290 | 239 |
| arxiv-2112.10752 | 45 | 501 | 239 | 778 | 1309 | 534 |
| arxiv-2201.11903 | 43 | 80 | 61 | 87 | 115 | 365 |
| arxiv-2203.02155 | 68 | 63 | 66 | 105 | 335 | 448 |
| arxiv-2209.00001 | 19 | 84 | 75 | 87 | 160 | 249 |
| arxiv-2210.00002 | 48 | 56 | 48 | 1293 | 2279 | 440 |
| arxiv-2302.13971 | 27 | 80 | 65 | 139 | 426 | 278 |
| arxiv-2303.08774 | 100 | 68 | 66 | 118 | 413 | 443 |
| arxiv-2304.00001 | 5 | 108 | 102 | 161 | 161 | 164 |
| arxiv-2307.09288 | 77 | 62 | 97 | 451 | 3394 | 509 |
| arxiv-2308.00001 | 17 | 49 | 58 | 68 | 69 | 214 |
| arxiv-2401.00001 | 16 | 70 | 93 | 280 | 559 | 345 |
| arxiv-2402.00003 | 5 | 110 | 132 | 196 | 196 | 156 |
| arxiv-2405.00001 | 6 | 108 | 98 | 133 | 133 | 170 |
| arxiv-2412.19437 | 53 | 139 | 65 | 543 | 569 | 408 |
| arxiv-2501.12948 | 86 | 69 | 65 | 280 | 1037 | 1417 |
| arxiv-2504.00001 | 8 | 91 | 90 | 102 | 102 | 173 |
| arxiv-2507.00001 | 25 | 82 | 80 | 87 | 89 | 263 |
| arxiv-2508.00001 | 3 | 58 | 52 | 52 | 52 | 136 |
| arxiv-2511.00001 | 52 | 28 | 59 | 72 | 85 | 386 |
| arxiv-2512.00001 | 4 | 137 | 127 | 134 | 134 | 179 |
| arxiv-2601.00001 | 44 | 57 | 74 | 248 | 399 | 390 |
| arxiv-2602.00001 | 21 | 65 | 70 | 83 | 86 | 247 |
| arxiv-2603.00001 | 29 | 63 | 53 | 68 | 69 | 286 |
| arxiv-astro-ph_0603449 | 91 | 51 | 50 | 65 | 69 | 383 |
| arxiv-astro-ph_9805201 | 72 | 70 | 55 | 81 | 85 | 417 |
| arxiv-astro-ph_9812133 | 33 | 76 | 68 | 128 | 130 | 310 |
| arxiv-cond-mat_0410550 | 5 | 90 | 102 | 234 | 234 | 172 |
| arxiv-cs_0410012 | 8 | 114 | 132 | 291 | 291 | 171 |
| arxiv-gr-qc_0507012 | 12 | 30 | 37 | 44 | 47 | 191 |
| arxiv-hep-th_9711200 | 22 | 38 | 54 | 63 | 65 | 242 |
| arxiv-math_0211159 | 39 | 47 | 55 | 65 | 68 | 338 |
| arxiv-math_0303109 | 22 | 65 | 76 | 84 | 85 | 243 |
| arxiv-quant-ph_9508027 | 28 | 39 | 68 | 75 | 84 | 276 |
| www.ntsb.gov-AAR0501 | 120 | 153 | 58 | 95 | 558 | 511 |
| www.ntsb.gov-AAR0701 | 173 | 221 | 61 | 111 | 256 | 454 |
| www.ntsb.gov-AAR1201 | 74 | 94 | 55 | 89 | 145 | 396 |
| www.ntsb.gov-AIR2201 | 11 | 197 | 86 | 171 | 171 | 182 |
| www.ntsb.gov-MIR2301 | 12 | 317 | 114 | 158 | 292 | 193 |
| www.ntsb.gov-RAR0801 | 36 | 74 | 77 | 103 | 107 | 328 |
| www.uscis.gov-g-1145 | 1 | 105 | 98 | 98 | 98 | 117 |

## The lean-gtk viewer (task 30.15)

`SRC/TOOLS/gui-corpus.sh` is the same check for `viewer-gtk`: the same files, window size and thresholds.

    lake build viewer-gtk-test worker inspect
    SRC/TOOLS/gui-corpus.sh [--jobs N] [--json OUT] [--out DIR] [--corpus DIR] [--timeout SEC] \
                          [--no-session] [--no-corpus] [--no-again] [FILE.pdf ...]

### How it drives the viewer

* `viewer-gtk-test --drive=LOG FILE` is the viewer with its real host, monitor and worker, on an X server
  of its own (Xvfb). Around the unchanged program the driver adds one thing: when the view is complete it
  gives the next command (`Go > Next page`, or the next step of a session). See `SRC/LEAN/CODE/LeanPdf/Shell/Gui/Test/Corpus.lean`.
* The view is complete when the pages in view and one on each side are drawn, as for the Tk viewer.
* **Asked for to there** is the time from the request for the picture of a page to its answer in the program:
  the Tk figure "time-to-display" without the painting of the window, which takes one more frame.
* **Open** is from the start of the program to the first complete view, with the start of the worker and the
  neighbour pages. The Tk figure is `File > Open` in a running viewer, so the two are not comparable.
* **Turn** is the longest time between two waits of the event loop, in which the window stands still. One
  over 5 s is a hang.
* Memory is the peak (`VmHWM`) of the viewer and of its worker, separately.
* Four files run at a time. Every file with a page over 300 ms is then measured again alone, and those
  numbers count.

### Results

2026-12-27, Linux sandbox (aarch64, 8 cores, Xvfb), `--jobs 4`, 2 min 51 s; another agent was working on the
machine (load 2 to 4). 22 files were measured again alone.

| | |
|---|---|
| files opened | **81 / 81** |
| pages displayed | **2,450 / 2,450**, none with an error, none drawn partly |
| asked for to there, all pages | median **50 ms**, p95 **192 ms**, max **1,567 ms** (`arxiv-1303.5076`, p. 23) |
| pages over 500 ms / over 1 s / over 5 s | 13 / 5 / **0** |
| Next page to complete view | median 57 ms, p95 207 ms, max 1,578 ms |
| start to first complete view | median 189 ms, max 535 ms |
| hangs | **0**; longest turn of the window 50 ms |
| crashes, other exit codes, refusals of the monitor | **0 / 0 / 0** |
| peak memory | viewer **222 MiB** (`arxiv-2112.10752`), worker **272 MiB** (`arxiv-1303.5076`) |
| sessions | **3 / 3**, with the steps below |

All thresholds hold. **No file that the Tk viewer shows is missing here**: it also shows 81 files and 2,450
pages. The slow pages are the ones known from the Tk viewer (vector drawings, F2 above).

**The sessions** (extended by task 30.15a) go over the same three papers and words as those of the Tk viewer: open, an
entry of the outline (the page changes), Back, search, a double click on the hit, copy, search and select again,
highlight, a note about the word (with a highlight selected it is its comment), Undo until nothing is unsaved, the last
page, zoom in, close, quit. 3 / 3 pass.

* **Copy** needs a real key: lean-gtk writes the clipboard only then. The script presses Ctrl+C with `xdotool`, a
  Tcl program reads the clipboard, and its text must be what the viewer says is selected and contain the word. All
  other steps are given to the program as the messages that its menus, keys and clicks send. The note typed with
  real keys is `gui.marks.highlight-note` of `SRC/TOOLS/gui-smoke.sh`.
* Not checked here, but in the Tk sessions: a note on half of the hit, one at a point, and dragging the icons.
  `viewer-gtk-test` has them on small documents (`gui.marks.highlight-note/notes`, `gui.note.move`).
* Saving and opening the saved copy again are steps too since 30.14. `inspect` reads the saved file: the old bytes are its
  beginning, it opens by the strict path, and it has both marks.

The whole run was repeated with these sessions on the same day (nothing else ran, load about 1.3): 81 / 81 files, 2,450 /
2,450 pages, median 46 ms, p95 185 ms, max 1,546 ms, no hang, crash or refusal; all thresholds hold. The tables show the
first run.

On 2026-12-28 both viewers went over the same 81 files in turn, twice each, one file at a time (task 30.21). The new viewer
had a median of 40 ms and a p95 of 239 and 241 ms; all thresholds hold for both. The comparison is in
[viewer-baseline.md](viewer-baseline.md#the-new-viewer-beside-the-existing-ones-3021).

### Per file

| file | pages | open ms | median ms | p95 ms | max ms | viewer MiB | worker MiB |
|---|--:|--:|--:|--:|--:|--:|--:|
| arxiv-0704.0001 | 37 | 286 | 75 | 193 | 217 | 92 | 62 |
| arxiv-0712.3572 | 14 | 202 | 58 | 156 | 156 | 86 | 46 |
| arxiv-0801.0001 | 10 | 169 | 33 | 108 | 108 | 92 | 39 |
| arxiv-0805.0004 | 21 | 305 | 67 | 310 | 376 | 92 | 71 |
| arxiv-0812.0001 | 11 | 173 | 71 | 185 | 185 | 104 | 60 |
| arxiv-0903.0001 | 20 | 115 | 41 | 42 | 73 | 87 | 44 |
| arxiv-0905.0002 | 45 | 175 | 56 | 61 | 138 | 89 | 38 |
| arxiv-1003.0001 | 14 | 178 | 101 | 284 | 284 | 91 | 59 |
| arxiv-1008.0003 | 13 | 239 | 73 | 252 | 252 | 89 | 48 |
| arxiv-1101.00001 | 12 | 189 | 81 | 282 | 282 | 101 | 70 |
| arxiv-1105.2345 | 10 | 183 | 96 | 139 | 139 | 98 | 59 |
| arxiv-1207.7214 | 38 | 190 | 61 | 75 | 124 | 86 | 44 |
| arxiv-1207.7235 | 42 | 138 | 42 | 59 | 93 | 88 | 55 |
| arxiv-1212.00001 | 11 | 125 | 41 | 88 | 88 | 90 | 61 |
| arxiv-1301.3781 | 12 | 155 | 42 | 106 | 106 | 90 | 42 |
| arxiv-1303.5076 | 69 | 453 | 82 | 876 | 1567 | 124 | 272 |
| arxiv-1406.2661 | 9 | 144 | 57 | 122 | 122 | 93 | 58 |
| arxiv-1409.0003 | 30 | 88 | 58 | 71 | 73 | 101 | 55 |
| arxiv-1409.0473 | 15 | 207 | 45 | 136 | 136 | 90 | 47 |
| arxiv-1409.1556 | 14 | 168 | 58 | 108 | 108 | 98 | 45 |
| arxiv-1412.6980 | 15 | 188 | 57 | 154 | 154 | 87 | 47 |
| arxiv-1502.03167 | 11 | 176 | 58 | 120 | 120 | 109 | 54 |
| arxiv-1503.02531 | 9 | 158 | 42 | 104 | 104 | 95 | 45 |
| arxiv-1505.00001 | 4 | 287 | 104 | 258 | 258 | 84 | 65 |
| arxiv-1512.03385 | 12 | 216 | 60 | 170 | 170 | 91 | 46 |
| arxiv-1602.03837 | 16 | 257 | 59 | 227 | 227 | 91 | 63 |
| arxiv-1603.04467 | 19 | 193 | 60 | 125 | 125 | 92 | 54 |
| arxiv-1706.00001 | 10 | 280 | 74 | 240 | 240 | 82 | 46 |
| arxiv-1706.03762 | 15 | 298 | 51 | 246 | 246 | 95 | 58 |
| arxiv-1711.05101 | 19 | 210 | 61 | 289 | 289 | 94 | 62 |
| arxiv-1807.06209 | 73 | 261 | 81 | 212 | 517 | 108 | 185 |
| arxiv-1808.00001 | 20 | 242 | 92 | 184 | 211 | 88 | 51 |
| arxiv-1810.04805 | 16 | 269 | 58 | 207 | 207 | 87 | 44 |
| arxiv-1904.00001 | 20 | 185 | 46 | 88 | 137 | 90 | 40 |
| arxiv-1912.01703 | 12 | 173 | 50 | 118 | 118 | 87 | 48 |
| arxiv-2005.14165 | 75 | 486 | 46 | 389 | 702 | 103 | 168 |
| arxiv-2006.00001 | 11 | 416 | 64 | 374 | 374 | 84 | 62 |
| arxiv-2006.11239 | 25 | 323 | 106 | 271 | 276 | 112 | 80 |
| arxiv-2010.11929 | 22 | 211 | 68 | 166 | 541 | 99 | 65 |
| arxiv-2106.09685 | 26 | 189 | 47 | 138 | 370 | 90 | 116 |
| arxiv-2111.00001 | 13 | 220 | 97 | 282 | 282 | 99 | 71 |
| arxiv-2112.10752 | 45 | 535 | 226 | 483 | 741 | 222 | 121 |
| arxiv-2201.11903 | 43 | 218 | 43 | 79 | 152 | 88 | 45 |
| arxiv-2203.02155 | 68 | 262 | 45 | 76 | 246 | 92 | 77 |
| arxiv-2209.00001 | 19 | 180 | 60 | 170 | 170 | 98 | 63 |
| arxiv-2210.00002 | 48 | 125 | 31 | 873 | 1452 | 110 | 147 |
| arxiv-2302.13971 | 27 | 380 | 36 | 94 | 348 | 90 | 49 |
| arxiv-2303.08774 | 100 | 165 | 43 | 95 | 228 | 101 | 62 |
| arxiv-2304.00001 | 5 | 209 | 124 | 169 | 169 | 89 | 61 |
| arxiv-2307.09288 | 77 | 280 | 64 | 336 | 1298 | 122 | 113 |
| arxiv-2308.00001 | 17 | 153 | 42 | 106 | 106 | 91 | 41 |
| arxiv-2401.00001 | 16 | 193 | 75 | 378 | 378 | 91 | 84 |
| arxiv-2402.00003 | 5 | 297 | 108 | 248 | 248 | 83 | 45 |
| arxiv-2405.00001 | 6 | 190 | 83 | 123 | 123 | 96 | 67 |
| arxiv-2412.19437 | 53 | 158 | 46 | 452 | 460 | 90 | 74 |
| arxiv-2501.12948 | 86 | 143 | 44 | 112 | 398 | 95 | 68 |
| arxiv-2504.00001 | 8 | 207 | 65 | 155 | 155 | 93 | 43 |
| arxiv-2507.00001 | 25 | 200 | 59 | 106 | 154 | 86 | 40 |
| arxiv-2508.00001 | 3 | 144 | 73 | 106 | 106 | 82 | 13 |
| arxiv-2511.00001 | 52 | 101 | 42 | 59 | 60 | 90 | 40 |
| arxiv-2512.00001 | 4 | 249 | 120 | 202 | 202 | 88 | 67 |
| arxiv-2601.00001 | 44 | 130 | 61 | 208 | 242 | 104 | 75 |
| arxiv-2602.00001 | 21 | 214 | 58 | 102 | 136 | 86 | 42 |
| arxiv-2603.00001 | 29 | 163 | 41 | 72 | 104 | 90 | 43 |
| arxiv-astro-ph_0603449 | 91 | 132 | 41 | 58 | 88 | 106 | 69 |
| arxiv-astro-ph_9805201 | 72 | 124 | 41 | 62 | 90 | 118 | 64 |
| arxiv-astro-ph_9812133 | 33 | 167 | 57 | 119 | 170 | 93 | 57 |
| arxiv-cond-mat_0410550 | 5 | 158 | 80 | 179 | 179 | 88 | 61 |
| arxiv-cs_0410012 | 8 | 203 | 112 | 250 | 250 | 89 | 63 |
| arxiv-gr-qc_0507012 | 12 | 90 | 26 | 55 | 55 | 97 | 45 |
| arxiv-hep-th_9711200 | 22 | 109 | 41 | 44 | 73 | 100 | 46 |
| arxiv-math_0211159 | 39 | 113 | 42 | 49 | 75 | 101 | 55 |
| arxiv-math_0303109 | 22 | 191 | 57 | 92 | 140 | 94 | 39 |
| arxiv-quant-ph_9508027 | 28 | 107 | 43 | 49 | 72 | 96 | 46 |
| www.ntsb.gov-AAR0501 | 120 | 129 | 41 | 64 | 471 | 102 | 74 |
| www.ntsb.gov-AAR0701 | 173 | 180 | 44 | 94 | 229 | 106 | 62 |
| www.ntsb.gov-AAR1201 | 74 | 142 | 44 | 75 | 147 | 107 | 64 |
| www.ntsb.gov-AIR2201 | 11 | 259 | 57 | 206 | 206 | 99 | 51 |
| www.ntsb.gov-MIR2301 | 12 | 465 | 81 | 406 | 406 | 92 | 58 |
| www.ntsb.gov-RAR0801 | 36 | 106 | 57 | 79 | 80 | 90 | 55 |
| www.uscis.gov-g-1145 | 1 | 113 | 71 | 71 | 71 | 77 | 12 |
