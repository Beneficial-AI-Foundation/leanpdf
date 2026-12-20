# JBIG2 rendering in the confined LeanPDF worker

At 72 dpi the confined LeanPDF worker rendered **157 of 157 required placements**
within the existing image tolerance. Of these, 102 matched the reference RGB
bytes exactly. The largest difference was 0.82648% of the crop in `skew.pdf`
(limit 1%). No required crop was blank or a solid gray placeholder. All five
negative controls produced opaque white pages.

The [report](../TEST/differential/jbig2/report.json) covers the original
PDFs rendered by the [worker at `987b2cd`](https://github.com/Beneficial-AI-Foundation/leanpdf/tree/987b2cd8ac8835ecd76c5dc4de33ead307200fb8).
A second run used the worker from an independent Linux AArch64 package
build with the two pinned Lean dependencies unpacked from release archives.
Both worker binaries matched byte for byte. The two reports also matched
after the runner normalized Node warning process IDs to `(node:PID)`.
The [runner and offline checks](https://github.com/Beneficial-AI-Foundation/leanpdf/tree/a5dc496223cbf89578e50a5337c5a8de30401878/SRC/TEST/differential/jbig2)
are available at `a5dc496`. The worker source is unchanged there.

| Artifact | SHA-256 |
| --- | --- |
| Linux AArch64 worker used for these runs | `be7e9b6dee0d2e6eb8f8fd4ccc4543202a34d4568fd16f377ae7d91518f73d93` |
| Inventory | `c9d90fb19f0419f8195362924a12ad5d34f8fec17c91d57aa53e1d2a71a4ebfe` |
| Report | `16f327a12a667e97377bcd99ffb450d4f74eb9898bb17fb5a84e37caf123b889` |

For this local package test, SourceForge returned HTTP 403 for Tcl.
The build used verified Debian Tcl 9.0.4 source and the pinned Tk 9.0.4.
The [release inputs](../../veriapps-build.toml) remain unchanged.

## Coverage and controls

The [inventory](../TEST/differential/jbig2/inventory.json) covers the 81 main
[LeanPDF corpus](corpus.md) PDFs (2,450 pages, no JBIG2 image objects) and
153 lean-jbig2 source PDFs (163 pages, 161 JBIG2 image objects).
[The audit](../TEST/differential/jbig2/inventory.py) checks source hashes,
qpdf objects, image filters, globals and page content against MuPDF trace
events. Its page-content recognizer is specific to the pinned inputs.

| Expected outcome | Objects | Placements | Pages compared |
|---|---:|---:|---:|
| Paint | 154 | 157 | 156 |
| Reject | 5 | 5 | 5 |

The positive set includes 154 image paints, two stencils and one explicit
`/Mask`. Repeated uses count separately. Two objects have no scored placement.

* In `issue12963.pdf`, page 1 paints Flate image 114. JBIG2 object 103 is
  unused. The comparisons include the JBIG2 images on pages 2–8.
* In `bug_552046.pdf`, page 1 invokes `/XBad` (object 5). Its malformed
  filter chain applies `/DCTDecode` after `/JBIG2Decode`. The chain is
  unsupported and has no image trace event. In a separate run on the original
  file, the worker refused the document at byte 226 for a missing `/Length`.
  This document error earns no rejection credit.

Each negative has just the invalid image on white. The worker must successfully
render the whole page white, including the placement. A failed open, timeout
or render error fails the check. The controls cover a standalone file header
(`jbig2_file_header.pdf`), truncation by `/Length` (`bug_867501.pdf`), a 400×400
dictionary for a 3562×851 bitmap (`bug_674771.pdf`), and draft arithmetic and
Huffman aggregate coding (`Jbig2_042_13.pdf` and `Jbig2_042_14.pdf`).

## How the comparison works

[pages.py](../TEST/differential/jbig2/pages.py) sends each original PDF via
the [worker client](../LEAN/TOOLS/corpus/Jbig2WorkerPage.lean) with default
budgets and layers, no font substitution and no extra rotation. Ordinary
opens allow bounded repair. Only the pinned encrypted `issue3371.pdf` uses
[explicit strict user authentication](../TEST/differential/jbig2/encrypted.md)
(Standard V4 R4 AESV2). The client receives the public fixture password from
the decoder manifest on stdin and requires one encrypted, unrepaired page.
Its stencil differed from MuPDF at 87 of 596×842 pixels (0.01734%).

The runner chooses the reference before rendering with LeanPDF. MuPDF supplied
129 positive pages. PDF.js supplied 27 after MuPDF reported decode errors
(21), produced blank or placeholder crops (3), or disagreed with the pinned
SerenityOS bitmap (3). PDF.js must report the expected decoded image paints
and dimensions with no renderer warnings. In all 99 native bitmap cases the
chosen reference had to reproduce `bitmap.bmp` exactly. The worker also matched
all 99 exactly. The [compatibility notes](deviations-from-spec.md#d-004-jbig2-segment-references)
explain the narrowly scoped retry for expired segment references and the
bitmap reference checks. The [sampling experiment](../TEST/differential/jbig2/sampling.md)
describes the choice of filter for opaque downscales.

The runner checks page count, view size and opacity. It compares the composed
RGB pixels in each placement's outward-rounded bounding box, clipped to the
top-left-origin view. The [pixel metric](../TEST/differential/pixels.py)
counts a pixel if any channel falls outside the opposite crop's 3×3
neighborhood range by more than 32, in either direction. At most 1% may
differ **per crop**. These checks measure the final page at this view.
Clipping and overpainting can hide samples. This gives no guarantee of
bit-identical decoded streams, other scales or arbitrary PDF support.

## Reproduce from the LeanPDF root

The offline check requires only Python 3. It verifies inventory coverage,
exclusions, versions, hash relationships and scores from recorded counts.

```sh
dir=SRC/TEST/differential/jbig2
python3 -I "$dir/verify_report.py"
python3 -I -B "$dir/test_pages.py"
```

For a fresh measurement use Linux with seccomp-BPF, a C build toolchain,
Git, elan (Lean 4.36.0), Python 3, qpdf 12.2.0, MuPDF 1.25.1 (`mutool draw`
with trace and PNM), Node 22.23.5 and npm. Lake needs read access to both
[pinned dependencies](../../lake-manifest.json). The lean-jbig2 revision is
`4466c7ed6c5733e8acb8e3923ba396736793ca6c`. Keep the original corpus bytes
if an upstream URL changes. Only use the public fixture credentials with
these scripts since qpdf and mutool receive passwords on their command lines.

```sh
set -e
dir=SRC/TEST/differential/jbig2
lake build worker LeanPdf.Shell.Worker.Client LeanPdf.Shell.App.Budget
decoder=.lake/packages/jbig2
python3 -I SRC/TOOLS/corpus/fetch.py
python3 -I "$decoder/scripts/fetch-corpus.py" --group pdf_jbig2 --group serenity
python3 -I "$dir/inventory.py" --decoder "$decoder"
tools=$(mktemp -d)
npm install --prefix "$tools" --ignore-scripts --save-exact pdfjs-dist@6.5.438 @napi-rs/canvas@1.2.1
python3 -I "$dir/pages.py" --decoder "$decoder" \
  --pdfjs-dist "$tools/node_modules/pdfjs-dist" --report "$tools/fresh.json"
python3 -I "$dir/verify_report.py" "$tools/fresh.json"
cmp "$dir/report.json" "$tools/fresh.json"
```

The inventory command compares against the checked-in audit and accepts
`--host-files DIR` for an existing LeanPDF cache. A skipped audit (exit 77)
or a focused `pages.py --match` run cannot establish coverage. The final
`cmp` also compares diagnostic text, which can vary by build or environment.

To test a package, add `--worker "$BUNDLE/bin/worker"` to the `pages.py`
command with `BUNDLE` set to the extracted Linux package directory. Use
the same references and compare the complete report again.
