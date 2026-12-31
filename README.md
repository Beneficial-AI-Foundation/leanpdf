<p align="center"><img src="SRC/DOC/branding/icon-256.png" alt="LeanPDF logo" width="200"></p>

# LeanPDF

**A PDF viewer and annotator in Lean 4, with a formally verified core.**

**LeanPDF** is the name of the app and this project. The repository and Lake package use
`leanpdf`, and the Lean modules use the prefix `LeanPdf`.
LeanPDF is a fork of SafePDF (`safe-pdf`) at commit `5818a78`.

LeanPDF reads PDF and XFDF annotations saved under the previous name, including their
mark and popup comment IDs. New annotations use the `leanpdf-mark-` prefix. Update scripts
to use `LEANPDF_*` environment variables. The previous prefix is no longer read.

Formally verified work on PDF has so far covered parsers only, usually for restricted subsets.
LeanPDF goes further: parsing, cross-reference resolution, decompression, image decoding, the
content-stream interpreter, fonts, text extraction and rasterization form a **pure, total
core with explicit limits** and machine-checked properties, and so does the annotation writer
that saves highlights and notes into the PDF. Not every part has a correctness theorem: the image
decoders and the rasterizer are tested ([below](#what-verified-means-here)). A thin, unverified shell
(window, scrolling, clipboard) drives it.

```
bytes → Except Error Document            -- parse (untrusted input)
Document → PageIndex → DisplayList       -- interpret content streams
DisplayList → Bitmap                     -- rasterize
Document → PageIndex → PositionedText    -- text extraction with glyph positions
```

The core's types contain no `IO`, so its code has no way to touch the network, the file system or
other processes (the Lean compiler and runtime are trusted). The hygiene guard applies the same rules
to the code the core reaches in both pinned pure Lean decoders, `jpeg2000` and `jbig2`. See
[the design](SRC/DOC/Plan.md) and [progress, decisions and known gaps](progress.md).

## What is verified, at a glance

The **50 primary specs** in [specs.csv](specs.csv) cover Privacy & Security (25), Stability (5) and
Correctness (20). Six of them are only about the [additional viewer on lean-gtk](#preview-a-second-viewer-on-lean-gtk), which is a
preview and in no release yet. Each row names the Lean statement and explains where the guarantee applies. The diagram groups related results by the component they describe.

```mermaid
flowchart TB
  subgraph OUT["Outside Lean: not covered"]
    direction LR
    USER["User"]
    UI["Window toolkit<br/>Tk/Tcl on Linux and Windows,<br/>Swift app on macOS"]
    OS["Operating system,<br/>kernel, disk, hardware"]
  end

  subgraph INTERP["Trusted interpreter: not covered, reviewed by hand"]
    RUN["Performs each operation<br/>the Lean shell asks for"]
  end

  subgraph SHELL["Lean shell: effects are values"]
    direction LR
    NOCAP["No operation carries a network,<br/>camera or microphone label"]
    GRANT["File reads and writes need a grant,<br/>no delete operation (proved in the model)"]
  end

  subgraph WORKER["Document worker: separate process"]
    direction LR
    WLOOP["Main loop issues only stdio,<br/>clock, sleep, own CPU limit, exit"]
    CONF["Kernel confinement<br/>(seccomp, seatbelt, AppContainer): tested"]
  end

  subgraph CORE["Verified core: pure Lean, no IO"]
    direction LR
    PARSE["Lexer, object parser under its conditions<br/>and operator kernel match reference models"]
    BOUND["Counted work and output bounds<br/>Cycle checks in unbudgeted readers"]
    REV["Newest entry wins in strict,<br/>unbudgeted revision lookup"]
    SAVE["Core writers append updates<br/>Original bytes stay a prefix"]
    DEC["Decoders in pure Lean: decoded size<br/>capped, JPEG pixel count capped"]
  end

  USER -->|"clicks, keys, chosen file"| UI
  UI -->|"requests"| RUN
  RUN -->|"operations"| OS
  RUN -.->|"runs"| SHELL
  SHELL -->|"open, page, text and save requests"| WORKER
  SHELL -->|"page geometry"| CORE
  WORKER -->|"calls"| CORE
  CORE -->|"documents, text, display lists, bitmaps, updates"| WORKER
  WORKER -->|"document facts, pixels, text index, links, updates"| SHELL
  SHELL -->|"replies"| RUN
  RUN -->|"pixels, text"| UI
  UI -->|"page on screen"| USER
  UI -.->|"macOS app: C API"| SHELL

  classDef proved fill:#d4f4dd,stroke:#2e7d32,color:#000;
  classDef construction fill:#d6e6fb,stroke:#1565c0,color:#000;
  classDef notcovered fill:#e6e6e6,stroke:#616161,color:#000;
  class PARSE,BOUND,REV,SAVE,DEC,GRANT,WLOOP proved;
  class NOCAP construction;
  class USER,UI,OS,RUN,CONF notcovered;
```

Green = **proved** (a Lean theorem about a specific function or model), blue = **true by construction**
(the arrangement of the code rules it out), grey = **not covered** (code outside Lean, the
operating system and the hardware; confinement of the worker is tested, not proved).

* **Proved:** the core's parsing, bounds, revision and saving promises, the worker loop's
  operation list, and which files the Lean programs may touch (in the model of their operations).
* **True by construction:** no network, camera or microphone operation exists in the Lean
  programs' list of operations, and the core's types contain no `IO`.
* **Not covered:** the interpreter that performs the operations (audited, not proved), the
  window toolkit and Swift app, the operating system and the hardware.

The table is generated from the `/--PRIMARY SPEC` docstrings in `SRC/LEAN/SPECS/SPECS_FOR_HUMANS/` by
`SRC/TOOLS/specs_csv.py` and checked in CI; it is never edited by hand (see
[SRC/DOC/specs-csv.md](SRC/DOC/specs-csv.md)).

The Lean is split into three libraries as the VeriApps Guide asks: the code (`SRC/LEAN/CODE`), the
specs (`SRC/LEAN/SPECS`, importing only the code) and the proofs (`SRC/LEAN/PROOFS`), and the
programs are built from the code alone. The split is applied where reasonable: the many small
facts proved right next to the code they describe (construction lemmas, equation lemmas and
`#guard` checks, including some theorems the specs rest on) stay in the code files, because
moving them would mean exposing private definitions. The specs themselves, and the proof of each
spec under its own name, are in the separate libraries.

## What "verified" means here

The full list, with what is proven and what is only tested, is in [Plan.md §4](SRC/DOC/Plan.md#4-the-properties-what-verified-means-here).
In short:

* **Security (proven):** **totality** — every core function terminates on every byte string,
  including xref cycles, self-referencing `/Length`, cyclic page trees and recursive XObjects;
  **bounded resources**, per operation — twelve explicit limits (input size, decoded bytes per
  stream and per operation, image pixels, object nesting, object count, revisions, filters per
  stream, and four font-program limits) answer an excess with `Error.limitExceeded`, and the
  others degrade instead (a warning, a skipped operator, a clamp or a crop); two work allowances
  stop a page that needs too much drawing or image decoding, and the viewers show it as drawn partly; the
  proved bounds are on returned bytes, model steps and budget debits, not on a whole operation's memory or
  time, and that an excess gives the error rather than a truncated result is tested (the
  decompression-bomb suite), not proved; time is measured, and bounded in the viewers by a 20-second
  deadline ([SRC/DOC/safety.md §2.2](SRC/DOC/safety.md));
  unambiguous interpretation across incremental updates, for a strict open (one winning entry
  per object number, proved for the reader without the decode budget).
* **Security by construction.** The argument for memory safety rests on Lean's type
  system and the core's source rules (no `unsafe`, no FFI, no `partial`, no panics or `!`
  indexing). There is no end-to-end memory safety theorem. The hygiene guard also
  checks the code the core reaches in both pinned decoders and finds no `IO` in the core's types.
  Errors are values and the viewers flag repaired files. A fault found while a page is interpreted or rendered (a
  malformed content stream, say) fails that page only, but opening is strict: a malformed
  object that the open or the page-tree walk reads (a page-tree node, a page dictionary, its
  `/Resources`) fails the whole file, by design.
* **Capabilities (proven):** the viewer, worker and inspector are written over an effect
  type checked by a reference monitor, so files are read and written only under a grant
  (open/save dialog, a file dropped on the window, a file that macOS hands to the lean-gtk preview because
  the user opened it with the app, a confirmation, command line, or the inspector's
  output variables), there is no delete operation, and the Files touched panel lists every file
  operation issued. The Tk viewer hands a web address to the browser only after the dialog that
  shows exactly that address was answered *Open in Browser* (`http` and `https` only); the macOS app
  asks the same way, which is tested, not proved. Camera,
  microphone and network are excluded by design, not by proof: the fixed list of operations
  has none labelled as one (a marker theorem over hand-written labels), the interpreter
  behind the operations is reviewed by hand, and CI keeps raw IO out of everything but the
  interpreter and checks that our code in the built binaries and the macOS plists makes no
  camera, microphone or network reference ([SRC/DOC/safety.md §2.6](SRC/DOC/safety.md)).
* **Scope of these proofs:** the theorems are about Lean code. The capability theorems are
  stated over the operations (`Op`) the Lean programs issue; the interpreter that performs
  each `Op` (`LeanPdf.Shell.Run` and its backends) is audited, not proven, and Tcl/Tk, the C
  shims, Swift/AppKit, the OS, and the Lean compiler and runtime are trusted. The macOS app's
  own file access is Swift code, not covered by a proof: its Files Touched log is kept by
  that code and checked by tests ([SRC/DOC/safety.md §2.6, §4](SRC/DOC/safety.md)).
* **Correctness (proven):** coordinate round-trips, text ↔ glyph-position correspondence;
  the lexer, the object parser (when the rest of the buffer tokenizes, which binary stream data
  later in a file usually prevents) and the content-stream interpreter's operator kernel (not
  the page runner around it) each ≡ an executable spec;
  text extraction is its own interpreter run over the page content (annotations off), and
  its glyphs are exactly those of that run's display items (`pageText_glyphs`, a provenance
  theorem: invisible text is kept, and the viewer flags it); rendering is a separate run,
  which the theorem does not cover. The viewers' search and copy run with annotations on, and
  marked content with `/ActualText` is indexed as its replacement text (by MuPDF-compatible
  design); both are outside the theorem. The annotation writer's output is a
  conservative incremental update (the original bytes stay a prefix; the theorems are about
  the writer `writeUpdate`, not about the Save handler that calls it); repair agrees with the
  strict parser under explicit hypotheses (a successful strict parse always wins; C4 as first
  sketched is false, see `SRC/LEAN/PROOFS/LeanPdfProof/Spec/RepairAgree.lean`).
* **Tested, not proven:** rendering faithfulness (pixel comparison against MuPDF: 2,435 of
  2,450 corpus pages within threshold), font rasterization quality, float-level behaviour of
  the rasterizer, and the cryptographic primitives (against published test vectors).

Every theorem in the three project libraries depends only on `propext`, `Classical.choice` and
`Quot.sound`. The hygiene guard (`SRC/TOOLS/check-hygiene.sh`, every commit) checks this with the
axiom audit (`SRC/LEAN/TOOLS/axiom-audit.lean`), which recomputes the axioms of every declaration of
every project module from its proof terms (18,131 theorems on 2026-12-24), so a
new theorem is covered without any edit; it cannot see code swapped in at run time
(`@[implemented_by]`, `@[extern]`), which the scans below look for. The guard checks the core's
coding rules with two scans: a source scan (regexes over text, comments and strings
blanked) and an environment scan of the built core modules (`SRC/LEAN/TOOLS/envscan.lean`), which sees
what macros expand to — `partial`, `unsafe`, `@[implemented_by]`, `@[extern]`, axioms (incl.
`sorry`/`admit`/`native_decide`), direct calls to `panic`, `dbg_trace` and `!` operations.
The environment scan applies the strict rules to the code that strict modules reach in
`jpeg2000` and `jbig2`. It reports the number of dependency constants and modules reached
on each run. The capability scan treats both packages like project code outside the
interpreter. Any `@[extern]` counts as a capability and initialisers count as entry
points. Planted fixtures check both scans. The checks follow code references and
do not establish decoder correctness.
A third scan, the reach scan, checks that the release GUI programs run no PDF code on a document
([SRC/DOC/safety.md §2.4](SRC/DOC/safety.md)).
The scans do not see code run at elaboration time, options such as `debug.skipKernelTC` emitted by a
macro, or panics inside project or toolchain functions outside the strict modules that the core
calls. See [the safety account, §2.2](SRC/DOC/safety.md) for the limits.

### Deliberately left out

JavaScript, interactive forms (AcroForm/XFA), launch actions and links to other files,
embedded-file execution, multimedia and 3D, and network access: the viewer opens no network
connection (the bib-lean integration was removed on 2026-12-10 as out of scope). A web address
you choose to open goes to your web browser, another program, which makes the connection.
Annotations are saved as an incremental update, never by rewriting the file: to a new file,
or over the opened file after the user confirms (a temporary file, then an atomic rename). The original bytes stay a prefix,
so deleting a note leaves the bytes of its earlier revision in the file. Its text may still
be recoverable. The Tk viewer warns about this after you save the deletion.

## Status

The original roadmap through milestone M12 is complete and merged. The
[progress ledger](progress.md) also tracks subsequent work and review findings.

* **Core (Phases 0–7):** lexer and object model, cross-reference tables and incremental
  updates, filters, document structure, encryption, the content-stream interpreter, fonts and
  text extraction, and the rasterizer, with the strict/repair parser pair and the proofs above.
* **Images.** The viewer decodes JPEG, CCITT fax, JPEG 2000 and JBIG2 in Lean.
  It supports embedded JBIG2 image XObjects, stencils, explicit masks and soft masks,
  including streams that share `/JBIG2Globals`. The [confined worker comparison](SRC/DOC/jbig2-pages.md)
  checks 157 required JBIG2 placements at 72 dpi and five negative controls.
  Inline JBIG2 images remain unsupported. See [image limits and fallback behaviour](SRC/DOC/api.md#limits-and-costs).
  All 45 [JPEG 2000 image and mask comparisons](SRC/DOC/jpx-pages.md#confined-worker-results)
  in the pinned corpus pass.
* **Encrypted documents.** The viewers, inspector and ordinary open calls use the empty
  user password. The [explicit user-password API](SRC/DOC/api.md#reference) supports
  strict Standard V4/R4 AESV2 opens. The corpus client uses that path for
  [one encrypted stencil](SRC/TEST/differential/jbig2/encrypted.md).
* **Viewers (Phases 8–11):**
  * **macOS:** a native app, **LeanPDF** (Swift/AppKit, macOS 15 or later), on top of the
    verified core through a C API.
  * **Linux (and macOS):** a Tcl/Tk viewer.
  * **What they do:** opening a PDF from the file dialog or by dropping it on the window,
    viewing, selection and search, links (an external address is shown first and opens in the
    web browser only when you confirm it), outline, thumbnails, attachments (saved, never
    opened), layers, highlights, notes, free text and ink, saving marks into the PDF as an
    incremental update, and XFDF import/export.
* **Hardening (Phase 12),** from an independent security review:
  * every file read is capped, and a strict mode makes no repair attempts;
  * pages are rendered in a separate worker process, confined by the OS (seatbelt on macOS,
    seccomp on Linux, an AppContainer on Windows); the GUI can kill and restart it, and when it stops
    the viewer shows why;
  * memory is budgeted per user operation;
  * every encrypted save gets fresh random IVs;
  * the viewer shows when a file was repaired or encrypted, and flags text that is hidden on
    the page;
  * CI re-checks the proofs with a second implementation of Lean's kernel (lean4lean, which is
    derived from the first) and runs a native macOS job.
* **Hardening II (Phase 29):**
  * both viewers open, draw, search and save PDFs in the worker only. Without a worker, or with one
    that cannot confine itself, they open nothing. A stalled open or save ends at a deadline. XFDF files
    are still parsed in the GUI process, which is not sandboxed;
  * a page and a tile have a work allowance for drawing, and a page's images one for decoding; the image
    decoders have limits of their own;
  * the compiled code is tested for running time (a scaling suite, hostile files with time budgets, nine
    fuzz targets with long inputs), on a build with the runtime's bounds assertions on, and our C under
    sanitizers. These are tests, not proofs, and they do not cover everything
    ([SRC/DOC/safety.md](SRC/DOC/safety.md), "Known limits").
* **Measured on the 81-file corpus** (November 2026, before the speed-ups of Phase 29): every page of
  every file displays, 0 render errors. Drawing alone, at 72 dpi on one Mac, now takes about half as long in
  the median as at the start of Phase 29 ([SRC/DOC/raster.md](SRC/DOC/raster.md)).
  * Tk viewer: median 73 ms per page.
  * macOS app: median 103 ms, 95th percentile 401 ms; peak memory 308 MiB.

Known gaps:

* `Separation`, `DeviceN` and `Lab` colours are approximated.
* VoiceOver can't read the page content in the macOS app (only its controls).
* A legitimate page that is very heavy (a detailed map, hundreds of large photos) may be drawn only partly;
  the viewer says so. The corpus has no maps or CAD drawings.
* A macOS app you build yourself is ad-hoc signed, not notarised.
* The external security review is deferred.

The remaining items of the plan are in [Plan.md §6, "Tier 2 / later"](SRC/DOC/Plan.md).

## Download

The first release and VeriApps listing under the LeanPDF name are pending.
To try this revision now, follow the [build instructions](#build-test-run) below.

The Linux release (x86_64) is built and signed by VeriLib ([SRC/DOC/release.md](SRC/DOC/release.md)).
The same recipe builds the native macOS app (Apple silicon, macOS 15 or later); no release has
included it yet.
On arm64 Linux (e.g. a Linux VM on Apple silicon), until the `linux-aarch64` archive ships, the
x86_64 download runs under Rosetta: there the inspector is fully functional, but the viewer opens
no document, because the document worker refuses to run without its sandbox (Rosetta
rejects its seccomp filter) — the safe choice.

Windows (x86_64): `LeanPDF-windows-x86_64.zip` (the viewer, the confined document worker, the
inspector and a bundled Tcl/Tk 9.0.4) and the `windows-x86_64` inspector archive are built by
`release.yml` on GitHub's Windows runner, which also runs every test suite, the worker
confinement probes and a viewer smoke test through the confined worker. The pre-rename Windows build was also
verified on one Windows machine (Phase 21, [SRC/DOC/windows-verification.md](SRC/DOC/windows-verification.md)):
Windows 11 Pro Insider Preview build 26300, **ARM64**, in a QEMU virtual machine with UAC off,
where the x86_64 build runs under emulation. There every test suite passed (at commit
`78a6133`), the viewer was checked by hand, the worker was seen inside its AppContainer and job,
and the zip, downloaded and unpacked as a user would, ran from Explorer (all on 2026-12-15; the
record names the commit of each check). Native x86_64 Windows is covered by GitHub's CI
runners only. The zip is **not signed**: SmartScreen may warn when it is first started, and a
PC with Smart App Control turned on may block it. Only x86_64 is built: on Windows on
ARM the x86_64 build runs under emulation, and there the document worker runs **with one
protection fewer**: it may create executable code at run time, because the emulator needs to.
The viewer warns about this at startup. The rest of the confinement holds (measured on Windows 11
ARM64). How the worker is confined on Windows, and what that does not cover:
[SRC/DOC/safety.md](SRC/DOC/safety.md#windows-confinement).

### Preview: a second viewer on lean-gtk

This repository also has a **preview** of a second viewer, for Linux, macOS and Windows. Its window is drawn by
[lean-gtk](https://github.com/Beneficial-AI-Foundation/lean-gtk), a toolkit written in Lean, instead of Tcl/Tk or AppKit. The core and
the confined worker are the same. It installs beside LeanPDF and replaces nothing: use the viewers above for work. No release has it yet. To
try it, build it (Linux with X11 or XWayland; no Tcl/Tk needed):

```sh
lake build viewer-gtk worker
.lake/build/bin/viewer-gtk FILE.pdf
```

[SRC/DOC/viewer-gtk.md](SRC/DOC/viewer-gtk.md) has the steps for macOS and Windows, what is proved about it, and what it lacks.

## Requirements

* [elan](https://github.com/leanprover/elan) installs the toolchain pinned in `lean-toolchain`
  (`leanprover/lean4:v4.36.0`). Lake fetches two pure Lean decoders and the
  GUI toolkit lean-gtk at the revisions in [`lake-manifest.json`](lake-manifest.json). A clean checkout needs read access to
  [jpeg2000-lean](https://github.com/Beneficial-AI-Foundation/jpeg2000-lean) and
  [lean-jbig2](https://github.com/Beneficial-AI-Foundation/lean-jbig2);
  [lean-gtk](https://github.com/Beneficial-AI-Foundation/lean-gtk) is public. `lake build` compiles those Lean
  modules of lean-gtk that the specs and proofs about the additional viewer need, and none of its C.
* Every Linux or macOS build needs a C compiler (`cc`) for the document worker.
  Install `build-essential` on Debian or Ubuntu, `gcc` and `make` on Arch Linux, or
  the Xcode command line tools on macOS (`xcode-select --install`). The native macOS
  app also needs macOS 15 or later, Swift 6 and the macOS 26 SDK.
* For the Tk viewer, install **Tcl/Tk 9.0** development files and `pkg-config`
  **before the first Lake build**. On macOS run `brew install pkg-config tcl-tk`.
  On Linux, use your distribution's development package if
  `pkg-config --atleast-version=9.0 tk` or `pkg-config --atleast-version=9.0 tk9.0`
  succeeds. Otherwise follow the Linux instructions below.
* **Linux viewer fonts.** If a page lists an unembedded font without an available substitute,
  the viewer warns “Some text on this page may not be drawn.” For standard fonts such as
  Helvetica, install `fonts-urw-base35` or `fonts-texgyre` on Debian or Ubuntu, or set
  `LEANPDF_FONT_DIR` to a directory containing the substitute fonts. Restart the viewer.
  For a Type 0 font, ask for a PDF with the font embedded.
* On Windows: [MSYS2](https://www.msys2.org) with the CLANG64 packages (clang, make, pkgconf,
  zlib), for the worker's C file (without it the worker builds as a stub that always refuses
  to serve) and for building Tcl/Tk 9.0.4 and the Tk viewer
  ([SRC/DOC/viewer.md](SRC/DOC/viewer.md)).
* Python 3 (standard library only) for the corpus and differential scripts.
  To regenerate the [JBIG2 comparisons](SRC/DOC/jbig2-pages.md), you also need
  qpdf, MuPDF and Node.js with `pdfjs-dist` and `@napi-rs/canvas`.

### Linux source build

On Ubuntu 24.04, install the build tools and headers below. The last three packages
let you test the viewer without a desktop and can be omitted for normal use.

<!-- linux-source-packages -->
```sh
sudo apt-get install -y --no-install-recommends ca-certificates git curl build-essential python3 pkg-config libx11-dev libxft-dev zlib1g-dev xvfb xauth x11-utils
```

On Arch Linux, install `git curl gcc make python pkgconf libx11 libxft zlib`.
The build script needs Python 3.11 or newer. From the repository root, build the
same Tcl/Tk 9.0.4 as the Linux release in a private directory without spaces.

```sh
SRC/TOOLS/build-tcltk.sh "$HOME/.local/leanpdf-tk"
export PKG_CONFIG_PATH="$HOME/.local/leanpdf-tk/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
```

## Build, test, run

If you installed or moved Tk after running Lake, run `lake -R build viewer worker`
once to refresh the cached link flags. Keep `PKG_CONFIG_PATH` set for subsequent
builds, including `lake exe viewer`, which rebuilds as needed. To run the built
viewer directly, use `.lake/build/bin/viewer FILE.pdf`. On Linux it finds the
private libraries without `LD_LIBRARY_PATH`. Keep the installation in place.

```sh
lake build                          # library, inspector, example client
lake build tests fuzz && lake exe tests
SRC/TOOLS/check-hygiene.sh            # proof hygiene and axiom audit

lake exe inspect FILE.pdf           # inspector CLI (lake exe inspect --help)
lake exe extract FILE.pdf [PAGE]    # example client of the library API (text)
lake exe extract --render FILE.pdf [PAGE]

lake build macosApp                 # macOS: the native app -> SRC/NATIVE/macos/build/LeanPdf.app
open SRC/NATIVE/macos/build/LeanPdf.app        # or, with a file: open -a "$PWD/SRC/NATIVE/macos/build/LeanPdf.app" FILE.pdf
                                    # (open -a needs an absolute path to the .app)

lake build viewer worker            # Tk viewer (Linux or macOS; needs Tk)
lake exe viewer FILE.pdf

lake build app                      # the platform's viewer: macosApp on macOS, Tk elsewhere
```

None of the viewer targets is a default target: `lake build` and the tests never compile Tk or
Swift.

The inspector prints views of a file (summary, objects, xref, revisions, repair, streams,
pages, outline, ops, svg, text, raster; `--list-views`), with `--json` for machine-readable
output. The Tk viewer is described in [SRC/DOC/viewer.md](SRC/DOC/viewer.md); the macOS app,
its C API and its tests in [SRC/NATIVE/macos/README.md](SRC/NATIVE/macos/README.md), its design in
[SRC/DOC/macos-design.md](SRC/DOC/macos-design.md).

## Using the core as a library

`LeanPdf.Api` is a small facade over the verified core, pure except for `Api.openFile` (`IO`:
a capped file read, then `openBytes`): open a file or bytes, pages, text with glyph positions,
page rendering to RGBA, outline, links and annotations. From
another Lake project on the same toolchain:

```lean
require leanpdf from git
  "https://github.com/Beneficial-AI-Foundation/leanpdf.git" @ "main"
```

then `import LeanPdf.Api`. See [SRC/DOC/api.md](SRC/DOC/api.md) for the reference, guarantees and
limits.

## Repository layout

| Path | Contents |
|---|---|
| `SRC/LEAN/CODE/LeanPdf/Core/` | The verified core: pure, no `IO`, no `partial`, no `unsafe`, no `sorry` |
| `SRC/LEAN/SPECS/` | What is promised (library `LeanPdfSpec`, imports only the code): the primary specs in `SPECS_FOR_HUMANS/<Category>/<Topic>.lean`, secondary specs in `SECONDARY_SPECS/`, and in `MODELS/` the reference definitions the statements need |
| `SRC/LEAN/PROOFS/LeanPdfProof/` | The proofs (library `LeanPdfProof`; the code never imports it): `ForHumans/` proves each spec under its own name, `Spec/` holds the denotational specifications and the theorems behind them. `SRC/LEAN/PROOFS/LeanPdfGtkProof/`, in the same library, has the proofs about the viewer on lean-gtk |
| `SRC/LEAN/CODE/LeanPdf/Repair.lean` | The total, bounded repair path runs only if strict parsing fails. A strict success takes precedence. |
| `SRC/LEAN/CODE/LeanPdf/Api.lean` | The library API (`leanpdf-core`) |
| `SRC/LEAN/CODE/LeanPdf/Quarantine/` | JPEG and CCITT fax decoders and adapters for the pinned `jpeg2000` and `jbig2` packages |
| `SRC/LEAN/CODE/LeanPdf/Shell/` | Unverified shell: inspector CLI, the Tk viewer, the preview viewer on lean-gtk (`Gui/`), the sandboxed document worker, the C API exports |
| `SRC/LEAN/APPS/` | The executables' root modules (`main` only), outside the `LeanPdf` library so that VeriLib's probe-lean accepts the layout |
| `SRC/NATIVE/macos/` | The native macOS app (Swift), its C API headers and C tests; `gtk/` builds the preview for macOS |
| `SRC/NATIVE/windows/` | Scripts and stand-ins to try the preview on Windows |
| `SRC/NATIVE/c/` | Small C shims (Tk, worker sandbox, files of the preview viewer) |
| `SRC/LEAN/TEST/Tests/` | Unit and property suites, the fuzz driver |
| `SRC/LEAN/TOOLS/` | The Lean guards (axiom audit, environment and capability scans), benchmarks, their fixtures |
| `SRC/LEAN/EXAMPLES/` | Example client of the library API |
| `SRC/TEST/` | Test data: golden files, adversarial inputs, differential tooling; `corpus/manifest.json`, the manifest of the evaluation corpus (the PDFs themselves are downloaded, not committed) |
| `SRC/TOOLS/` | Guards, benchmarks, corpus tooling, viewer smoke tests (Tk and macOS), release packaging |
| `SRC/DOC/` | The design document (`Plan.md`), API, viewer, safety account, comparisons, proof patterns, deviations from the spec; branding assets |
| `.github/` | CI and release workflows, `CONTRIBUTING.md` |

## Further reading

* [SRC/DOC/Plan.md](SRC/DOC/Plan.md) — vision, architecture, properties, roadmap
* [SRC/DOC/safety.md](SRC/DOC/safety.md) — threat model and what the proofs do and do not cover
* [SRC/DOC/viewer.md](SRC/DOC/viewer.md), [SRC/NATIVE/macos/README.md](SRC/NATIVE/macos/README.md), [SRC/DOC/macos-design.md](SRC/DOC/macos-design.md) — the viewers; [SRC/DOC/viewer-gtk.md](SRC/DOC/viewer-gtk.md) — the preview on lean-gtk
* [SRC/DOC/comparison.md](SRC/DOC/comparison.md), [SRC/DOC/safedocs-comparison.md](SRC/DOC/safedocs-comparison.md) — comparison with other projects
* [SRC/DOC/release.md](SRC/DOC/release.md) — Linux releases built, certified and signed by VeriLib
* [SRC/DOC/proof-patterns.md](SRC/DOC/proof-patterns.md) — reusable proof techniques
* [SRC/DOC/deviations-from-spec.md](SRC/DOC/deviations-from-spec.md) — where the implementation knowingly differs from ISO 32000

## License

MIT — see [LICENSE](LICENSE). Copyright (c) 2026 Beneficial AI Foundation.
[Release archives](SRC/DOC/release.md) also include the JBIG2 decoder’s MIT licence
as `LICENSE-jbig2.txt`, and in the folder `licences/` the licences of what is linked into the
programs, among it GMP under the GNU LGPL version 3 (`licences/SOURCES.txt` lists them).
