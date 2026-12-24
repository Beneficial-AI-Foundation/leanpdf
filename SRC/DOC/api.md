# `leanpdf-core`: the library API

Plan.md §6 Phase 8: *"the core as a library is the real deliverable — e.g. as a drop-in
verified backend for a Zotero-class reference manager (annotation anchoring, text indexing:
exactly C2/C3/C6)."* The API is one module, [`SRC/LEAN/CODE/LeanPdf/Api.lean`](../LEAN/CODE/LeanPdf/Api.lean)
in the `LeanPdf.Api` namespace. It delegates to the same core functions as the viewer and
inspector. Only `openFile` uses `IO` to read up to the input cap and check for excess
before calling `openBytes`. Each function's docstring names the guarantees it inherits.

## Using it from another Lake project

Use the project's pinned toolchain `leanprover/lean4:v4.36.0`. On a clean checkout,
Lake fetches the pure Lean `jpeg2000` and `jbig2` packages at the revisions in
[`lake-manifest.json`](../../lake-manifest.json). Its Git identity needs read access
to `Beneficial-AI-Foundation/jpeg2000-lean` and `Beneficial-AI-Foundation/lean-jbig2`.

`lakefile.lean`:

```lean
require leanpdf from git
  "https://github.com/Beneficial-AI-Foundation/leanpdf.git" @ "main"   -- or a commit hash
```

(`lakefile.toml`: `[[require]] name = "leanpdf"`, `git = "…"`, `rev = "main"`.) Then
`import LeanPdf.Api`. Building your project builds only the modules `LeanPdf.Api` imports
(the core and the capped file reader in `LeanPdf.Shell.Read`). Tcl/Tk is optional.
In this repository, `lake build LeanPdfCore` builds that closure.

## Example

```lean
import LeanPdf.Api
open LeanPdf.Api

def main (args : List String) : IO Unit := do
  let some path := args.head? | IO.eprintln "usage: FILE"
  match ← openFile path with
  | .error e => IO.eprintln s!"cannot open: {e}"
  | .ok d =>
    IO.println s!"{d.pageCount} pages"
    for it in outline d do
      IO.println s!"{it.title} -> {reprStr it.target}"
    match pageText d 0 with
    | .ok t =>
      IO.println t.text
      for g in t.glyphs do                 -- glyphs with page-space boxes
        IO.println s!"{g.text} at ({g.origin.x}, {g.origin.y}) box {reprStr g.box}"
    | .error e => IO.eprintln s!"{e}"
    match renderPage d 0 (zoom := 2) with  -- 144 dpi
    | .ok img => IO.println s!"{img.w} x {img.h} RGBA, {img.data.size} bytes"
    | .error e => IO.eprintln s!"{e}"
```

A complete client is [`SRC/LEAN/EXAMPLES/Extract.lean`](../LEAN/EXAMPLES/Extract.lean):

```
$ lake exe extract SRC/TEST/golden/pages/outline.pdf
pages: 2
outline: 7 item(s)
  Chapter 1  -> page 2
    Café \ s  -> page 1
    Hi  -> page 1
  Web  -> URI http://example.com
  Missing  -> unresolved "nowhere"
  Far  -> dangling destination
    -> -
page 1 (label 1): crop box [0.000 0.000 200.000 100.000], rotation 0
  text: 0 line(s), 0 glyph(s)
$ lake exe extract --render SRC/TEST/golden/text/latin.pdf
pages: 1
...
  [72.000 717.600 156.696 729.600] First line of text.
  ...
  rendered at 72 dpi: 612 x 792 RGBA (1938816 bytes)
```

## Reference

All coordinates are exact rationals (`Rat`) in PDF page space (points, origin bottom-left,
`y` up) unless stated otherwise. Pages are 0-based.

| Function | Result |
|---|---|
| `openBytes (bytes) (o : OpenOptions := {})` | `Except Error Document`. `OpenOptions`: `limits` (default `Limits.default`), `allowRepair` (default `true`; `false` = strict mode). |
| `openBytesUser bytes password limits` | `Except Error Document`. Strict open with a supplied user password of 1–32 printable ASCII bytes. Requires Standard V4/R4 with a 128-bit key and AESV2 defaults for streams and strings. Rejects unencrypted files and owner-only credentials. Never repairs or retries. |
| `openFile (path) (o := {})` | `IO (Except Error Document)`: rejects a file larger than `limits.maxInputBytes`, before reading it when its size says so, else after at most one byte more. The only `IO` in the API. |
| `Document.pageCount`, `.repaired`, `.encrypted`, `.version` | document facts |
| `pageInfo d i` | `PageInfo`: `label` (`/PageLabels`, else the page number), `mediaBox`, `cropBox`, `rotation` (`/Rotate`), displayed `size` in points. The labels come from an index of the document; the core's `Core.Doc.Nav.pageLabel` builds the whole label table at every call, so do not label many pages with it |
| `pageText d i (o := {})` | `PageText`: `text` (reading order), `lines` (`TextLine`: text, box, glyphs left to right), `glyphs` (content order: Unicode `text`, baseline `origin`, `box`, `fontSize`, `dir`, `visible`, provenance `item`/`seq`), `core` (the core result). `TextOptions`: `withAnnots` (default `true`: include annotation appearance text, as the viewer), `layout` (reading-order parameters), `oc` (optional content state, default `none` = the document's default configuration). |
| `renderPage d i zoom (rot := .r0) (oc := none)` | `Image` = `{ w, h, data }`, `4·w·h` RGBA bytes, row-major from the top, white background. `zoom` = pixels per point (1 = 72 dpi); `rot` is added to `/Rotate`. Content hidden by optional content is not painted (`oc`: see `ocState`). A page over a work allowance is the error `limitExceeded .renderWork` (see "Limits and costs"). |
| `renderPagePartial d i zoom (rot := .r0) (oc := none)` | `PartialRender` = `{ image, complete }`. As `renderPage`, but a page over a work allowance is an answer, not an error: `image` holds what was painted until then, the rest is white, and `complete` is `false`. The viewers draw pages this way and say "page drawn partly". |
| `optionalContent d`, `ocState d` | optional content (ISO 32000-2 §8.11): `Option Config` (groups with names, the `/D` configuration: `/Order`, `/RBGroups`, `/Locked`, …; `none` without `/OCProperties`) and the default visibility `State` (the set of groups that are OFF). Change a state with `State.set` or `Config.setGroup` (radio buttons, locked groups) and pass it as `oc` to `renderPage` and `pageText` to show or hide layers. Without `/OCProperties` nothing is hidden. |
| `toScreen info zoom rot p`, `toPage info zoom rot q` | page point ↔ image pixel coordinates (origin top-left, `y` down) for an image rendered with the same `zoom` and `rot` |
| `outline d` | `List OutlineItem`: `title`, `depth`, `target`, `count`, preorder |
| `pageLinks d i` | `List Link`: `rect`, `target` |
| `pageAnnotations d i` | `List Annotation`: `subtype`, `rect`, `contents`, `name` (`/NM`), `author` (`/T`), `flags`, `quadPoints`, `ref` (object number, a stable anchor key), `target` |
| `textString bytes` | decode a PDF text string (UTF-16BE / UTF-8 with BOM, else PDFDocEncoding) |

`openBytes` and `openFile` use the empty user password, as do the viewers and
inspector. To opt in to user authentication, pass the original PDF and
password as separate `ByteArray` values to `openBytesUser`. Supply bytes in
the range 0x20–0x7E with no terminator. The function returns `Error.pdf` for
a failed open. It uses the same input and decoded-byte limits and retains
the derived key in the session. The [worker example](../TEST/differential/jbig2/encrypted.md)
reads a published test password from standard input. Its separate `openDocUser`
request uses this API inside the confined worker. A failed authenticated open
clears any previously open document and returns a generic failure.

`Target`: `none`, `page index fit`, `danglingDest fit` (a destination whose page is not in the
document), `unresolved name`, `uri uri` (the `/URI` string's bytes, one character per byte
— a URI is an ASCII string, not a text string, so it is not decoded; the viewers show it
through `Links.uriText`, which percent-encodes every byte outside printable ASCII, so links
and outline items show the same address), `action kind` (other actions: never executed or
followed). `Error`: `pdf e` (a core `LeanPdf.Error`: malformed, limit exceeded,
unsupported, reference cycle, encryption), `repairRefused e` (strict mode: the strict path
failed with the non-final error `e`; the repair path was not run), `pageOutOfRange i n`,
`badZoom z`; `Error.message` / `toString` give English text.

**Anchoring recipe (C2).** Store an annotation or a selection in page space. To draw it on a
rendered image use `toScreen info zoom rot`; to turn a click on the image into page space use
`toPage info zoom rot`. The two are exact inverses for every positive zoom and every rotation
(theorems below), and `toScreen` is `Core.Raster.Geom.viewMatrix` (`toScreen_eq`, true by
definition), the matrix `renderDocPage` builds its image with (read from its code, not a
theorem), so anchors survive any zoom or rotation change without drift.

**Indexing recipe (C3/C6).** `pageText` returns the page's extracted text with a box per
glyph; index `t.text` or `t.lines`, keep `(page, glyph index)` or the glyph boxes for hit
highlighting. What is proved: with `withAnnots := false`, `t.glyphs` are exactly the glyphs of
the display items of extraction's own interpreter run (`pageText_glyphs`), a run separate from
rendering, so this is provenance, not agreement with the rendered pixels (invisible text is
kept). Two things are outside that theorem. The default is `withAnnots := true`, as the viewers'
search and copy use it: annotation appearance text is added. And `t.text` and `t.lines` are laid
out from the glyphs *as shown*: marked content with `/ActualText` is indexed as its replacement
text, by MuPDF-compatible design (`t.glyphs` stays the plain extraction; without `/ActualText`
the two agree). No theorem ties `t.text` to `t.glyphs`, and none says that every glyph is
extracted ([safety.md](safety.md) §5, proof gap 13).

## Guarantees

Each is a theorem checked by Lean (axioms: `propext`, `Classical.choice`, `Quot.sound` only),
stated over the API's own types or re-exported from the core, except where the row says otherwise:

| Property (Plan.md §4) | Theorem |
|---|---|
| S2/S3: every function is total; the core's counted work is bounded by `Limits` | no single theorem. Totality: Lean's termination checker, and a CI scan that finds no `partial` and no `IO` but in `openFile`. S3: the core's proved bounds on returned bytes, model steps and budget debits. They do not bound a whole call's memory or time, and a library caller has no deadline (see "Limits and costs") |
| S7: a document opened in strict mode carries a repaired flag of false (that its result is the strict path's is stated one level below, `Core.Open.openFileBLogged_false`) | `LeanPdf.Api.openBytes_strict` |
| A successful `openBytesUser` retains the encrypted input and the supplied limits, with no repair and at most the initial opening budget remaining | `LeanPdf.Api.openBytesUser_ok` |
| C2: `toPage ∘ toScreen = id`, `toScreen ∘ toPage = id` (zoom > 0, every rotation) | `LeanPdf.Api.toPage_toScreen`, `LeanPdf.Api.toScreen_toPage` |
| C2: `toScreen` is `Geom.viewMatrix` (by definition; that the renderer uses it is not a theorem) | `LeanPdf.Api.toScreen_eq` |
| C6: glyph provenance within extraction's own run (page content, `withAnnots := false`; not agreement with the render) | `LeanPdf.Api.pageText_glyphs` (`t.core.glyphs` = the extraction of the display items in `t.core.items`) |
| C3: glyph ↔ display-list provenance | `LeanPdf.Api.glyph_provenance` (`Core.Text.extract_from_items`) |
| C3: code bytes neither dropped nor invented | `LeanPdf.Api.glyph_codes` (`Core.Text.runGlyphs_codes`) |
| API glyphs are the core glyphs, one to one | `LeanPdf.Api.pageText_glyphs_ofCore` |
| Rendered buffer shape `4·w·h`, for a complete and for a stopped page (the width and height themselves are not pinned by a theorem) | `LeanPdf.Api.renderPage_size`, `LeanPdf.Api.renderPagePartial_size` |
| Outline walk bounded: at most `objectCount` items (does not by itself say that no entry is repeated; the walk's visited check, which cuts repeats, is code) | `LeanPdf.Api.outline_bounded` (`Core.Doc.Nav.outline_items_le`) |

**Not proved** (tested): the reading order and line grouping of `pageText` (a heuristic
matched against MuPDF), glyph box heights (0.2 em below to 0.8 em above the baseline, as the
viewer's selection), pixel accuracy of `renderPage` (compared with MuPDF in CI),
`textString`, annotation and link listing (lenient, rule N1).

## Limits and costs

* `Limits` has three classes of limit ([safety.md §2.2](safety.md), "The classes of limit").
  Twelve answer an excess with `Error.pdf (.limitExceeded kind)` from the function that checks
  them: `maxInputBytes`, `maxDecodedStreamBytes`, `maxDecodedTotalBytes`, `maxImagePixels`,
  `maxObjectDepth`, `maxObjects`, `maxRevisions`, `maxFilters`, `maxFontGlyphs`,
  `maxCFFGlyphs`, `maxFontSubrs`, `maxFontDicts`. Where the caller can go on without the
  result, it does: an image over a limit becomes a placeholder or is skipped, and a font
  program over a font limit is ignored. The work allowances stop a page (next item). The others never fail a call; they degrade:
  `maxOpsPerPage` cuts the page's operators with a warning, `maxXObjectDepth`,
  `maxFormsPerPage` and `maxGStateDepth` skip with a warning, the glyph and font fuels reject
  glyphs, the segment caps flatten more coarsely, `coordLimit` clamps, `maxDashSteps` strokes
  solid, `maxPageSide` crops, and `maxMarkedDepth` and the optional-content limits stop
  following deeper structure. The proved bounds are on returned bytes, model steps and budget
  debits, not on a call's memory or time; that an excess gives the error and never a truncated
  result is tested (the bomb suite), not proved.
* **Work allowances of a page.** Drawing may take `max renderStepFloor (renderStepFactor · W · H)`
  counted steps for a page of `W × H` pixels (`renderStepFactor` 128, `renderStepFloor` 2²⁰). Decoding and
  converting the images of a page, all together, may take `maxImageWork` = 2³¹ units; a unit is about 10 ns on
  the Mac it was fitted on. When either is spent the page stops there: `renderPage` answers
  `limitExceeded .renderWork`, `renderPagePartial` the part that was painted. The error's sentence is
  the same in both cases. Proved: a page returned as
  complete counted at most its steps, and the images of a page are charged at most `maxImageWork`. Not
  proved: how much time that is. Inside both allowances a hostile page took up to about 24 s for its images
  on that Mac ([render-work-calibration.md](render-work-calibration.md)). A legitimate page that is
  very heavy (a map, a drawing, hundreds of large photos) can be stopped too; raise the fields for it.
* `maxCachedObjStmBytes` (64 MiB) caps the decoded object streams a `Document` keeps. A file with `N` object
  streams gives each `maxDecodedTotalBytes / N`; an object in one that needs more cannot be read by the
  page functions.
* Numbers and keywords in the file are at most 255 bytes, names 255 bytes once their escapes are decoded.
  These are constants, not `Limits` fields; a longer one is a `malformed` error.
* A cyclic xref `/Prev` chain is rejected by `openBytes` with `cycle` or, when the decode
  budget runs out first, with `limitExceeded .decodedTotalBytes`, which is final (no repair).
  This is proved only for the open without the decode budget (`Core.Open.openFile_cycle`) and
  tested for `openBytes`; for the budgeted open it is proved only that a reported cycle ends the open.
  Lowering `maxRevisions` or `maxDecodedStreamBytes` far enough can
  still send a cyclic file to the repair path.
* Every per-page call (`pageText`, `renderPage`, …) starts from a **fresh** decoded-bytes
  budget (`Limits.maxDecodedTotalBytes`), so calls are independent. Page results are not cached —
  cache them yourself if you call twice; the `Document` caches only page labels and decoded object streams.
* `renderPage` crops an image side above `Limits.maxPageSide` (16384) pixels; at that size an
  image is up to 1 GiB. Choose the zoom from `PageInfo.size`.
* `renderPage` decodes JPEG, CCITT fax and JPEG 2000 image streams. The JPEG 2000 path
  handles image XObjects, inline images and soft masks under the operation's decoded-byte
  and image-area limits. A malformed or unsupported JPEG 2000 image can produce a gray
  placeholder. [JPEG 2000 coverage and limitations](jpx-pages.md#confined-worker-results)
* `renderPage` supports `/JBIG2Decode` as the final filter on image XObjects, including
  stencils, explicit masks and soft masks. It resolves indirect filter parameters and
  applies byte filters separately to the image and any shared `/JBIG2Globals` stream.
  Each embedded image must have one bit per sample and one component. The decoder
  rejects standalone JBIG2 file headers and requires a single page matching the PDF
  width and height. For unknown-height pages the last stripe determines the height.
  The adapter checks these dimensions before decoding the page bitmap, and gives each image a work
  allowance of its own (2²⁹ + 12 units a pixel). It retries
  segment validation only for a reference to an expired segment. During that retry,
  a region operator may override a fixed page default. An operator mismatch alone
  cannot trigger this retry. See the [compatibility policy](deviations-from-spec.md#d-004-jbig2-segment-references).
  The renderer applies `/Decode` once to the one-bit samples. With default DeviceGray
  settings, zero is black and one is white. A stencil paints sample zero by default.
  Inline images with this codec use the gray placeholder.
* The decoded-byte budget covers the byte-filter outputs, packed JBIG2 rows and final
  RGBA pixmap. The image-area limit applies before downsampling. The renderer skips
  a malformed JBIG2 image XObject and ignores a malformed subsidiary mask. A JBIG2
  mask that exceeds a decoding limit causes the renderer to skip the parent image.
* Opaque JBIG2 downscales use aligned block averages followed by fractional
  pixel overlap along each axis. Stencils, colour keys and external masks keep
  the alpha-aware compositor. See the [historical sampling experiments](../TEST/differential/jbig2/sampling.md)
  and [LeanPDF source-page comparison](jbig2-pages.md).
* The viewers and default open calls cannot open documents that require a non-empty
  user password. See `openBytesUser` for the explicit path and its restrictions.
  Other limitations include OpenType (`OTTO`) font programs, approximate Separation
  and DeviceN colours and incomplete optional-content visibility. Unsupported page
  content can produce a placeholder or substitute font. Scripts and actions never run.
* Pure functions run in the caller's thread; Lean values are immutable, so a `Document` can
  be shared between tasks (`Task.spawn`) freely.

## Stability

`LeanPdf.Api` is the stable surface: names, argument order and result fields listed above
change only with a version bump and a note here. Additions (new fields with defaults, new
functions, new `Target`/`Error` constructors) may happen in minor versions — match with a
wildcard case. Everything under `LeanPdf.Core.*` (reachable through `Document.doc` and
`PageText.core`) is internal and may change at any time; the theorems above are restated
over the API so that client proofs do not depend on core names.
