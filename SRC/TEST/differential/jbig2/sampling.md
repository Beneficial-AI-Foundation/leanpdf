# Why JBIG2 downsampling changed at 72 dpi

This note records the [SafePDF experiment][experiment] behind LeanPDF's
JBIG2 filter. **All measurements below belong to SafePDF.** See the
[LeanPDF source-PDF comparison](../../../DOC/jbig2-pages.md) for the full
run on this repository's worker.

At [SafePDF `71d154e`][baseline], the confined worker passed 110 of 157
required placements. Of the 44 pixel mismatches, 42 involved downscaling.
The other two were native-size PDF.js bitmap examples. Two blank images
and one password failure were separate. The experiment kept the source
PDFs, the page view, the reference crops and the metric fixed to isolate
the effect of downsampling.

## Which inventory the measurements used

| Inventory | SHA-256 |
| --- | --- |
| [SafePDF at `71d154e`][old-inventory] | `7ca73636af70c1c7b43f3c195246d703b439a9bf811b1f5f272219363e93bbc6` |
| [LeanPDF](inventory.json) | `c9d90fb19f0419f8195362924a12ad5d34f8fec17c91d57aa53e1d2a71a4ebfe` |

The 81 host records now use `"corpus": "leanpdf"` in place of
`"corpus": "safe-pdf"`. The 153 decoder records, source hashes, placements
and crop coordinates are unchanged. Both inventories use 72 dpi.

## Separating sample decoding from placement

The original comparison used MuPDF 1.25.1 and the
[SafePDF bounded-repair client][old-client]. The worker rendered the original
documents. For an independent input to the model, `mutool show -b PDF OBJECT`
produced packed samples from each image. Unpack the high bit first, skip
padding at each row end and map 0 to black and 1 to white. The single
Black colorant in `jbig2_baddevicen` reverses this mapping through its tint
function. Use the placement's rotation and crop.

The [original box filter][old-filter] in `addRow` and `boxGrid` assigns
each source pixel to just one destination pixel. For source length S,
output length T and output index j, it averages the interval from
floor(jS/T) inclusive to floor((j+1)S/T) exclusive. It rounds the final
two-dimensional average to nearest, ties up. Applying this calculation
to MuPDF's samples reproduced the SafePDF worker's RGB crop hashes
**exactly for 35 of the 42 placements**, including all 23 valid 042 files
and both amb files. This accounts for those differences without requiring
a different JBIG2 decode. It cannot establish equality of every decoded bit.

A repeat of the original worker run on 042_02, amb_1 and cardinal page 1
gave the same crop hashes. These SHA-256 prefixes identify the controls.
Native digests include packed row padding. Crop digests use RGB after
checking opacity and removing alpha.

| Source | Native bytes | SafePDF baseline crop | MuPDF crop |
| --- | --- | --- | --- |
| 042_01 | 41011deceac3 | 6fb3fcc0cd51 | 24967a26e37f |
| 042_02–12 and 042_15–25 | 41011deceac3 | 6f009c908534 | ed2c3cfc4caa |
| amb_1 and amb_2 | 1398c25250a2 | 5c80cd5b7fec | 0b5655e028a6 |
| cardinal, page 1 | f3940c8c1f79 | f5b125f5b52a | ff6826e212e4 |

## Model and measured differences

First average aligned R by R source blocks, rounding down. Clip incomplete
right and bottom blocks and divide by their actual area. R is two raised
to `Image.l2Factor` for the original device extent, at most 64. The
resulting grid has dimensions ceil(width/R) by ceil(height/R). Integrate
exact pixel overlap horizontally and then vertically. For each axis round
to nearest, ties up. For reduced length S and target T, the weight of
sample i in output j is

~~~text
max(0, min((i+1)T, (j+1)S) − max(iT, jS)).
~~~

The weights sum to S. In amb, 800 columns reduce to 612. The original
first column uses source column 0 alone. The model uses 612 parts of
column 0 and 188 of column 1. Cardinal also needs the initial block
reduction. Direct overlap from full resolution leaves 10,277 differences,
an initial factor of 2 leaves 7,398, and factor 4 leaves zero. For 042_02
direct overlap leaves 5,369 differences and factor 2 leaves zero.

The table counts pixels outside the symmetric 3 × 3 neighborhood tolerance
of 32/255 per channel in [pixels.py](../pixels.py). The limit is 1% per
placement. Zero counts can still include small RGB differences. Both
columns use the same 72 dpi MuPDF page crops. The model column gives
predictions made from the independent samples. Grouped counts are per
placement. All rows use page 1 unless indicated.

| Source | Crop | R | SafePDF baseline | Model |
| --- | ---: | ---: | ---: | ---: |
| Jbig2_042_01 | 512 × 792 | 2 | 9,979 | 0 |
| Jbig2_042_02–12 and 15–25 | 612 × 792 | 2 | 11,454 | 0 |
| Jbig2_amb_1 and 2 | 612 × 792 | 1 | 56,534 | 0 |
| perf_codecs_jbig2 | 612 × 792 | 4 | 7,754 | 0 |
| cardinal, pages 1–4, and linn | 612 × 792 or rotated | 4 | 11,898 | 0 |
| OCRmyPDF jbig2 | 612 × 792 | 4 | 11,907 | 0 |
| jbig2_baddevicen | 612 × 792 | 4 | 11,867 | 1 |
| pikepdf jbig2 | 240 × 365 | 4 | 1,329 | 0 |
| JBIG2Image | 207 × 173 | 2 | 746 | 2 |
| issue12963, pages 2, 3, 4, 5, 7 | 596 × 842 | 4 | 6,838 / 7,712 / 6,062 / 6,219 / 5,898 | 516 / 516 / 516 / 516 / 518 |
| rotated_skew | 612 × 792 | 4 | 7,207 | 3,811 |
| skew | 612 × 792 | 4 | 8,190 | 4,006 |

Two limitations affect the last three rows.

* The issue12963 model paints only the scanned image. On a repeat render
  of page 2 the old image-only model differed from the worker in 655 red
  samples, confined to columns 28–209 and rows 831–837. The model column
  compares that image alone against the complete reference page.
* The skew controls use the recorded transform, inverse-map pixel centres
  and bilinearly interpolate with 12-bit weights. They approximate the
  edge with a centre test on white. This predicts 7,208 and 8,190 for the
  original filter. The table retains the ceiling target of 612 × 792.
  A separate test with floor lengths of 611 × 791 for the intermediate
  pixmap gave zero differences for both at the same page view. The
  ceiling target already met the threshold in the model and preserved
  placement geometry.

## From the model to the worker

[SafePDF `e04f211`][implementation] implemented the filter. The confined
worker passed all 42 previously failing downscales at the same tolerance.
That run recorded 156 passing placements, five expected rejections and
one open error for the [encrypted input](encrypted.md). The subsequent
[SafePDF comparison][historical-results] included explicit user
authentication and passed all 157 required placements.

LeanPDF's [`jbig2Pixmap`](../../../LEAN/CODE/LeanPdf/Core/Raster/Image.lean)
uses this reduction for opaque, unmasked JBIG2 downscales. It preserves
`fitTarget` and checks both the packed samples and the final RGBA buffer
against their budgets. Native size, stencils, colour keys and external masks
keep the existing compositor. The block size falls back to 1 if reducing
would leave fewer samples than the target on either axis.

The implementation converts the two sample colours through Decode and
the colour lookup before averaging. Each reduced pixel crosses at most
one target boundary on each axis. The filter accumulates a target-width
row and carries any vertical remainder into the next row. It never needs
a full reduced image. Work is linear in source and output areas. A block's
channel sum is at most 255 × 64² and a weighted sum is at most 255S. The
implementation uses `Nat`. The proofs `jbEmit_size` and `jbRows_size`
account for exactly four bytes per output pixel. The
[sampling tests](../../../LEAN/TEST/Tests/JBIG2Sampling.lean) exercise
partial blocks, inversion, colour, compositing and the byte cap.

## Reproducing the controls

For the historical baseline, use the [SafePDF `71d154e` checkout][baseline]
with its own built worker. For a LeanPDF diagnostic, use this checkout
with the worker and corpus prepared as in the
[LeanPDF comparison](../../../DOC/jbig2-pages.md). Run from the chosen
repository root with `DECODER` set to the pinned lean-jbig2 checkout
containing the verified source PDFs. Both Artifex controls use object 6
on page 1.

~~~sh
out=$(mktemp -d)
for name in Jbig2_042_02 Jbig2_amb_1
do
  pdf="$DECODER/corpus/files/pdf_jbig2/artifex-tests/pdf/$name.pdf"
  mutool show -b "$pdf" 6 | sha256sum
  python3 -I SRC/TEST/differential/jbig2/pages.py --decoder "$DECODER" \
    --match "$name.pdf" --report "$out/$name.json"
done
~~~

MuPDF 1.25.1 can print `syntax error: expected object number` on stderr
for these files. Check the raw samples against the SHA-256 prefixes in
the controls table. The two payload sizes are 505,224 and 120,000 bytes.

The historical baseline should fail both focused comparisons. Each JSON
report gives the worker and reference hashes. For the model, unpack the
native rows, compute the clipped block means and apply the operation
below to each row, then each column. Replicate gray into RGB and compare
with `mutool draw -r 72 -F pnm -c rgb -o OUT.ppm PDF 1` using
`pixels.compare_images`.

~~~python
def axis(values, target):
    source = len(values)
    for j in range(target):
        lo, hi = j * source, (j + 1) * source
        total = 0
        for i in range(lo // target, (hi + target - 1) // target):
            weight = min(hi, (i + 1) * target) - max(lo, i * target)
            total += values[i] * weight
        yield (total + source // 2) // source
~~~

A focused `--match` report always has `full_pass=false`. Only the full
confined-worker comparison on original source pages checks all placements,
including the ones that passed before the filter changed.

[experiment]: https://github.com/Beneficial-AI-Foundation/safe-pdf/blob/798aae58f38a7a36e7036e2ae7785af241c42880/SRC/TEST/differential/jbig2/sampling.md
[baseline]: https://github.com/Beneficial-AI-Foundation/safe-pdf/tree/71d154e8626e1c078e27429929f72420a19afb50
[old-inventory]: https://github.com/Beneficial-AI-Foundation/safe-pdf/blob/71d154e8626e1c078e27429929f72420a19afb50/SRC/TEST/differential/jbig2/inventory.json
[old-client]: https://github.com/Beneficial-AI-Foundation/safe-pdf/blob/71d154e8626e1c078e27429929f72420a19afb50/SRC/LEAN/TOOLS/corpus/Jbig2WorkerPage.lean
[old-filter]: https://github.com/Beneficial-AI-Foundation/safe-pdf/blob/71d154e8626e1c078e27429929f72420a19afb50/SRC/LEAN/CODE/SafePdf/Core/Raster/Image.lean
[implementation]: https://github.com/Beneficial-AI-Foundation/safe-pdf/commit/e04f211cca2d5032d176868f695c2ac98a683432
[historical-results]: https://github.com/Beneficial-AI-Foundation/safe-pdf/blob/798aae58f38a7a36e7036e2ae7785af241c42880/SRC/DOC/jbig2-pages.md
