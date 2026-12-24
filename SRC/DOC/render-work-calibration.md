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
  compositing of transparency layers. Images are decoded by the preparation, under an allowance of
  their own since task 29.21: see "Image work".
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

## Image work (task 29.21)

Decoding images has an allowance of its own, `Limits.maxImageWork` = 2^31 units for all images of one
page: image objects, their masks, inline images, the images in forms, pattern cells, soft masks and
Type 3 glyphs. Measured on 2026-12-24 on an 18-core arm64 Mac at load 3 to 7, processor time.

**Unit.** About 10 ns on that Mac. Each decoder's charge was fitted so that no input we could build costs
much more than 10 ns a unit; ordinary images cost 6 to 9.

| what is charged | units |
|---|---|
| one image | 3,000, and 130 for each entry of its sample tables (33,280 for an 8-bit gray image) |
| conversion of a pixel of `n` components | 1 + `n`; a mask 2 for each of its samples, 3 for each grid pixel |
| output pixel | 2 |
| JPEG: a block in a scan | 16; a coefficient the data can hold 8; in refinement scans 3 a bit and 1 a zero stepped over |
| JPEG: output sample at the decoded scale | 4 |
| fax: a code | 20; a row 16 and 2 a byte |
| JPEG 2000: a sample in a pass | 1; a sample 16 to 46; a code-block 500; a packet 200; pairs of code-blocks in a precinct 1/20 |
| JBIG2: a pixel of a region | 1, or 12 with adaptive pixels of its own; codes and symbols as in `Quarantine/JBIG2.lean` |

**Why not the decode budget or the render steps.** Decoded bytes do not follow the time: an image of 2^28
pixels takes 3.4 s raw (256 MB), 3.5 to 34 s as JBIG2 and 4 to 77 s as fax (32 MB each), 0.6 to 18 s as
JPEG (256 MB). The steps of a page at 72 dpi (62 million) are less than one ordinary 600 dpi scan needs to be
decoded, and would refuse a scan at a small zoom that draws at a large one.

### Corpus

| dpi | pages with images | max | p99 | p95 | headroom | over |
|---|---:|---:|---:|---:|---:|---:|
| 72 | 597 of 2,450 | 175,067,832 | 64,513,529 | 10,665,601 | **12.27x** | 0 |
| 144 | 597 | 308,489,190 | 93,769,596 | 12,265,040 | 6.96x | 0 |
| 288 (400 %) | 597 | 452,266,283 | 108,403,305 | 14,436,406 | 4.75x | 0 |
| 576 (800 %) | 597 | 464,973,873 | 113,745,937 | 15,763,563 | 4.62x | 0 |

The heaviest pages: arxiv-2005.14165 p7 at 72 dpi, arxiv-2112.10752 p32 at 144, arxiv-2501.12948 p16 at 288
and 576. The render steps are those of the tables above, with the same maxima: 0 pages and 0 of the 85,750
and 324,250 tiles are over.

The tiles of a page share its preparation, so their image work is the page's at that zoom.

### Ordinary images the corpus does not have

Synthetic pictures through `cjpeg`, `opj_compress` and `tiffcp`; one image on a Letter page. Share of the
allowance, and preparation time.

| image | 72 dpi | 576 dpi (800 %) |
|---|---|---|
| A3 colour at 600 dpi (9920 x 7016), JPEG quality 75, 10 MB | 15 %, 2.0 s | 66 %, 9.0 s |
| the same, quality 92, 18 MB | 23 %, 3.2 s | 75 %, 10.5 s |
| the same, progressive | 33 %, 6.3 s | 85 %, 14.0 s |
| the same, JPEG 2000 5/3, 17 MB | 25 %, 3.2 s | 76 %, 10.1 s |
| the same, JPEG 2000 9/7, 9 MB | 39 %, 7.8 s | drawn one resolution coarser: 39 %, 7.8 s (before: 29 s) |
| US Letter text at 600 dpi, Group 4 fax | 4 %, 0.7 s | 7 % |
| 200 photos of 2 megapixels, JPEG | 95 %, 13.9 s | |
| 20 photos of 12 megapixels, JPEG | 66 %, 9.8 s | |
| 200 photos of 12 megapixels, JPEG | **stops after 30** (15.6 s; all of them take about 100 s) | |

The strips of a scan add up to the scan. Two such A3 scans on one page at 800 % would stop, and so
would a photo page of more than about 210 small pictures of 2 megapixels: all of them already took
longer than the viewers' 20 s before.

### Hostile images

Before and after, page at 72 dpi. "Stops" is `limitExceeded .renderWork`; the tile is (1, 10) at 800 %
and costs its page's preparation once, then at most the numbers in the last column.

| input | before | after | tile, without preparation |
|---|---:|---:|---:|
| five images of 2^28 pixels, one for each filter (`images-maximal.pdf`) | 33.3 s | stops, 11.0 s | 0 ms |
| 20 inline images of 2^28 pixels | 72.9 s, and again for each tile | stops, 11.2 s | 1 ms |
| one fax image of 2^28 alternating pixels | 75.1 s | stops, 17.5 s | |
| the same picture coded by reference to the row above | 54.0 s | stops, 20.1 s | |
| tiling pattern, cell with four images (`image-tiling.pdf`) | 49.4 s | stops, 1.2 s | 0.3 s |
| pattern cell with four inline images of 2^28 pixels | over 100 s | stops, 6.1 s | 1.3 s |
| Type 3 font, 20 glyphs with images of 2^28 pixels | | stops, 11.8 s | 0.5 s |
| 20 forms, 20 soft masks with such an image | | stops, 10.8 s and 11.1 s | 20 ms |
| 40,000 image objects of one pixel | 28.0 s, quadratic | 12.7 s, linear | |
| JPEG refinement scans of zero runs, 31 scans (`jpeg-zero-runs.pdf`) | 59.1 s | stops, 0.14 s | |
| JPEG 2000 in code-blocks of 4 x 4 (`jpx-blocks.pdf`) | 40.8 s, quadratic | stops, 3 ms | |
| JPEG 2000, two inks, tint function of 20 sines (`jpx-tint.pdf`) | 212.9 s | stops, 16 ms | |
| JPEG 2000, one ink, any tint function, 2^18 pixels | 1.3 to 50 s | 12 to 210 ms, same pixels | |

### What remains

* **A page's images: up to about 24 s** of processor time on this Mac in the worst case found, 21 s at 10 ns a
  unit. Measured again by task 29.22a (M5 Max, three files side by side on a quiet machine), the worst page of
  each kind: one-pixel images of CMYK samples 24.3 s, of RGB samples 19.5 s, as JPEG 2000 19.4 s, as JPEG
  15.6 s, as JBIG2 3.0 s; one large fax image 22.0 s; JBIG2 dictionaries with aggregates 20.2 s, five JBIG2
  images of 440,000 one-pixel regions each 19.4 s, adaptive pixels 17.4 s; raw samples 12.7 s. Before that
  task the five images of tiny regions took 51.0 s and the dictionaries 29.8 s: what a JBIG2 region, row, long
  code or reference costs before its first pixel was not charged. The viewers'
  deadline is 20 s for one request: a page this hostile, or one on a slower machine, may still end at the
  deadline instead of being drawn in part. An allowance of 3 · 2^29 would leave 15 s, and would stop the 200
  photos and the progressive A3 scan at 800 % in the table above.
* Besides: the byte filters of a page, at most `maxDecodedTotalBytes` (1 GiB, about 4 s), and painting, at
  most the render steps (1.4 s a page, about 10 s a tile in the table above).
* **A tile** decodes nothing. After the page's preparation it costs its render steps only.
* A refused image costs its byte filters and the reading of its markers.
* A corrupt JBIG2 image that fails inside a dictionary or a text region is charged all it was given
  (2^29 + 12 units a pixel at most), and a corrupt JPEG 2000 image of several tiles 164 passes a sample:
  a few large ones on one page can use up the allowance for the images after them.
* JPEG 2000 images of two or more inks evaluate the tint function for each pixel (3 to 120 microseconds):
  ordinary ones stop above 1 to 10 megapixels.

## What is proved

`SRC/LEAN/PROOFS/LeanPdfProof/Spec/ImageWork.lean` (task 29.21):

* `loadImages_work`, `loadInlineFrom_work`: the images of a page are charged at most `maxImageWork` in
  all. `pay_ok`: JPEG decoding and the conversion to pixels start only when their charge fits.
* `CCITT.decode_le`, `JPX.decode_le`, `Jbig2Work.decode_le`: those three spend at most
  what they are given, counted while they decode. That a unit is 10 ns is measured, not proved, and so is
  that the count covers the work; for JPEG the charge is computed before decoding and tied to the decoder
  by no theorem.
* `windowItems_steps_le`: a stopped window counted at most `windowAllowance` plus one inner unit, now for
  paths **and images**. The theorem is about a drawing list that holds nothing but plain paths and images,
  and the unit is a hypothesis: at least the largest single path, clip or image. Shadings are still painted to their end; tiling patterns and Type 3 glyphs
  stop inside the item since 29.21 (tested, not proved).

`SRC/LEAN/PROOFS/LeanPdfProof/Spec/RegionWork.lean`:

* `renderRegion_steps`: a window that `renderRegion` returns counted at most `windowAllowance`
  steps, for every item kind; `renderPageR_steps`: the same for a complete page.
* `windowPaths_steps_le`: a stopped window counted at most `windowAllowance` plus one inner unit,
  for path items only (images: above).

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

The corpus runs exit with 1 when a page or tile is over its allowance, or a page over its image work. The four took about 50
minutes together at the load above. The tool compiles `SRC/LEAN/TOOLS/corpus/RenderWork.lean`
against the built objects; no lakefile target is needed.
