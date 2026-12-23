# Render work allowance: calibration (task 29.5)

How much counted work the pages of the corpus need, as whole pages and as deep-zoom tiles, and what
that says about the allowance of `Limits` (`renderStepFactor`, `renderStepFloor`) and of a window
(`Core.Raster.Region.windowAllowance`). Measured on 2026-12-23 on the tree of Phase 29 after 29.4a,
with `SRC/TOOLS/corpus/render-work.py`. This replaces the numbers of the old hardening branch
(tasks 13.4a, 13.46).

* **Steps** are `RState.steps`: rows and edges walked by the filler, clip levels, stroke outline
  fills, glyph masks, compositing, images, shadings, tiling cells, Type 3 glyphs. The count is
  deterministic. **Not counted**: the preparation of a page (its decoding has the decode budget and
  the operator limits), the item bounds, the stroke geometry tables, sorting of crossings, and the
  compositing of transparency layers.
* **Corpus**: `SRC/TEST/corpus/files`, 81 files (74 arXiv papers, 6 NTSB reports, 1 USCIS form),
  2,450 pages, 0 render errors. Papers and reports, no maps, CAD drawings or posters.
* The measuring runs have no limit, so the numbers are what a page or tile needs, not where it
  stopped. `--check`: the measured image equals `Glyph.renderDocPage`'s on 2,450 of 2,450 pages.
* Times are wall-clock on a shared machine (8 cores, load 15 to 40 unless stated) and only show the
  order of magnitude.

## Whole pages

Allowance `max 2^20 (128 · W · H)`; Letter at 72 dpi gets 62,042,112 steps.

| dpi | max | p99 | p95 | median | steps per pixel: max | median | headroom | over |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 72 | 29,083,614 | 3,679,895 | 2,179,041 | 916,214 | 60.00 | 1.87 | **2.13x** | 0 of 2,450 |
| 144 | 55,843,693 | 11,778,874 | 6,726,428 | 1,890,538 | 28.80 | 0.97 | **4.44x** | 0 of 2,450 |

Headroom is the smallest ratio of allowance to steps over the pages. The five heaviest pages:

| 72 dpi | steps | 144 dpi | steps |
|---|---:|---|---:|
| arxiv-2307.09288 p25 | 29,083,614 | arxiv-2307.09288 p25 | 55,843,693 |
| arxiv-2210.00002 p31 | 20,749,446 | arxiv-1706.03762 p15 | 40,452,890 |
| arxiv-1303.5076 p23 | 18,814,086 | arxiv-2210.00002 p31 | 37,525,104 |
| arxiv-2210.00002 p36 | 18,758,162 | arxiv-0812.0001 p9 | 36,798,634 |
| arxiv-1303.5076 p22 | 18,717,968 | arxiv-2210.00002 p36 | 36,618,351 |

The default of 128 steps per page pixel with a floor of 2^20 stays: the headroom is the old
branch's (2.13x and 4.44x).

## Tiles

Every page is prepared once and cut into the viewers' grid of 512-pixel tiles; 800 % is the
viewers' largest zoom.

| zoom | tiles | max | p99 | p95 | median | steps per pixel: max |
|---|---:|---:|---:|---:|---:|---:|
| 400 % | 85,750 | 75,115,848 | 2,849,084 | 1,089,798 | 181,760 | 286.54 |
| 800 % | 324,250 | 105,054,589 | 4,724,228 | 1,126,866 | 126,503 | 400.75 |

The heaviest tiles at 800 %: arxiv-2307.09288 p25 (7,2) with 105,054,589 and (6,3) with 77,504,785,
arxiv-2210.00002 p31 (6,6) with 58,270,376, arxiv-1706.03762 p15 (5,4) with 52,434,586. The largest
window `renderRegion` accepts (2^20 pixels) needs more: 1024-pixel tiles at 800 %, over the five
files with the heaviest pages (7,700 tiles), have a maximum of 225,070,077 (arxiv-2307.09288 p25).

A page's work is not spread evenly. That page averages 60 steps per pixel at 72 dpi, while one tile
of it needs 401 per pixel at 800 %: the tile lies under a stack of strokes, and zooming in keeps the
stack. So the work of a tile follows neither its own pixels nor the page's.

### Candidates

Over the allowance / smallest headroom, for 512-pixel tiles at 400 % and 800 % and for 1024-pixel
tiles at 800 % (the five files):

| allowance of a window | 400 % | 800 % | 1024 px, 800 % | a hostile tile at 800 % may spend |
|---|---|---|---|---|
| by its pixels, `max 2^20 (128 · w · h)` | **1** / 0.45x | **20** (10 pages) / 0.32x | **1** / 0.60x | 2^25 |
| the page's at 72 dpi | **1** / 0.83x | **2** / 0.59x | **10** / 0.28x | 6.2 · 10^7 |
| the larger of these two | **1** / 0.83x | **2** / 0.59x | **1** / 0.60x | 6.2 · 10^7 |
| 2^27 for every window | 0 / 1.79x | 0 / 1.28x | **1** / 0.60x | 2^27 |
| **2^28 for every window** | 0 / 3.57x | 0 / 2.56x | 0 / 1.19x | 2^28 |
| the page's at the zoom (29.4a) | 0 / 13.2x | 0 / 37.8x | 0 / 17.6x | 4.0 · 10^9 (Letter) |

* The first three refuse tiles that draw today.
* The page's allowance at the zoom bounds nothing useful: a tile of `clip-stack` at 800 % ran to its
  end with 2,116,112,896 steps in 72 s, and one of `long-stroked-text` was killed by the system for
  its memory (load 87).
* One allowance *shared* by the tiles of a page would make the answer for a tile depend on which
  tiles were asked for before it. A window is a function of the page and the window, and the
  worker's cache relies on that (`Serve.answer_cache_transparent`), so this was not measured
  further.

**Chosen: every window gets `max renderStepFloor (2 · renderStepFactor · 2^20)` steps, 2^28 =
268,435,456 by default**, whatever its size, the page and the zoom. That is about what a Letter page
gets at 144 dpi (248,168,448). The whole-page window keeps the page's allowance.

What it costs: a page may now have a tile that stops although the page as a whole, at the same zoom,
would be within *its* allowance. In the corpus none does, up to 800 %. Beyond the viewers' range
(on a display with two pixels per point, 800 % is 1,152 dpi) the heaviest page was measured alone:
at 1,152 dpi all 500 tiles, at most 158,857,990 steps (1.69x); at 2,304 and 4,608 dpi only four
tiles each around the heaviest spot, at most 192,760,471 (1.39x) and **296,122,925 (over)**. That
last tile took 25 s, more than the viewers' 20 s deadline.

## Hostile inputs

`render-work.py --hostile DIR` writes and runs them under the default allowance: 4,000 stacked
clips, 4,000 full-page fills, one stroke of 600,000 segments, one run of 64,000 stroked glyphs on one
spot. The tile is (4,6) at 800 %. All eight stop (`limitExceeded .renderWork`). Processor time and
peak memory of the whole process, preparation included (load 18):

| input | page, 72 dpi: steps | time | memory | tile, 800 %: steps | time | memory |
|---|---:|---:|---:|---:|---:|---:|
| clip-stack | 62,498,304 | 1.4 s | 41 MB | 268,679,168 | 5.6 s | 35 MB |
| full-fills | 62,498,304 | 0.3 s | 27 MB | 268,679,168 | 1.3 s | 26 MB |
| long-stroke | 62,042,113 | 0.7 s | 151 MB | 268,435,457 | 1.1 s | 239 MB |
| long-stroked-text | 62,042,113 | 1.2 s | 255 MB | 268,435,457 | 9.8 s | **2,605 MB** |

* The steps pass the allowance by at most one inner unit, as proved for path items.
* The outline of a stroke is held while it is counted, so its memory follows the allowance.
  2.6 GB is over the worker's ceiling (`Budget.workerMemMiB`, 2,048 MiB), so in a viewer such a tile
  may end at that fence instead of at the allowance. Not run through the worker.
* A stroke just under the allowance can cost more time than one over it, which is refused before its
  rows are walked: 200,000 segments are 112,218,072 steps on that tile and took 9.0 s of processor
  time. The crossings of a row are sorted, which the count leaves out.

Suite `raster-clip` runs four smaller ones as a page and as a tile, with an eighth of the allowance.

## What is proved

`SRC/LEAN/PROOFS/LeanPdfProof/Spec/RegionWork.lean`:

* `renderRegion_steps`: a window that `renderRegion` returns counted at most `windowAllowance`
  steps, for every item kind; `renderPageR_steps`: the same for a complete page.
* `windowPaths_steps_le`: a stopped window counted at most `windowAllowance` plus one inner unit,
  for path items only. Images, shadings, patterns and Type 3 glyphs are covered by the stop between
  items, as on a page (task 29.21 looks at images).

## Not measured

The USGS map sheet SIM 3292 (6,454,099 operators, 36.5 s and 1.9 GB at 72 dpi with main's `inspect`
0.1.0-poc.8 according to the ledger) could not be fetched on 2026-12-23: the network policy of the
sandbox asks for an approval for `pubs.usgs.gov`. Whether it draws, stops at the allowance or
reaches the deadline is open. Once the host is allowed, put the file in a directory of its own and
run

    python3 -I SRC/TOOLS/corpus/render-work.py --corpus DIR --dpi 72

## Reproducing

    lake build
    python3 -I SRC/TOOLS/corpus/render-work.py --dpi 72 --check --jobs 3
    python3 -I SRC/TOOLS/corpus/render-work.py --dpi 144 --jobs 3
    python3 -I SRC/TOOLS/corpus/render-work.py --dpi 288 --tiles 512 --jobs 3
    python3 -I SRC/TOOLS/corpus/render-work.py --dpi 576 --tiles 512 --jobs 3
    python3 -I SRC/TOOLS/corpus/render-work.py --hostile DIR --dpi 72
    python3 -I SRC/TOOLS/corpus/render-work.py --hostile DIR --dpi 576 --tiles 512 --tile 4,6

The corpus runs exit with 1 when a page or tile is over its allowance. The four took about 50
minutes together at the load above. The tool compiles `SRC/LEAN/TOOLS/corpus/RenderWork.lean`
against the built objects; no lakefile target is needed.
