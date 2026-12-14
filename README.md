<p align="center"><img src="docs/branding/safe-pdf.png" alt="safe-pdf logo" width="200"></p>

# safe-pdf

**A PDF viewer and annotator in Lean 4, with a formally verified core.**

Formally verified work on PDF has so far covered parsers only, usually for restricted subsets.
safe-pdf goes further: parsing, cross-reference resolution, decompression, image decoding, the
content-stream interpreter, fonts, text extraction and rasterization form a **pure, total,
resource-bounded core** with machine-checked properties, and so does the annotation writer
that saves highlights and notes into the PDF. A thin, unverified shell (window, scrolling,
clipboard) drives it.

```
bytes → Except Error Document            -- parse (untrusted input)
Document → PageIndex → DisplayList       -- interpret content streams
DisplayList → Bitmap                     -- rasterize
Document → PageIndex → PositionedText    -- text extraction with glyph positions
```

The core's types contain no `IO`, so it cannot touch the network, the file system or other
processes; the code of the one dependency, the pinned pure Lean JPEG 2000 decoder, that the core
reaches is held to the same rules by the hygiene guard (below). The design is in [Plan.md](Plan.md); progress, decisions and known gaps are in
[progress.md](progress.md).

## What "verified" means here

The full list, with what is proven and what is only tested, is in [Plan.md §4](Plan.md#4-the-properties-what-verified-means-here).
In short:

* **Security (proven):** **totality** — every core function terminates on every byte string,
  including xref cycles, self-referencing `/Length`, cyclic page trees and recursive XObjects;
  **bounded resources**, per operation — twelve explicit limits (input size, decoded bytes per
  stream and per document, image pixels, object nesting, object count, revisions, filters per
  stream, and four font-program limits) answer an excess with `Error.limitExceeded`, and the
  others degrade instead (a warning, a skipped operator, a clamp or a crop); the proved bounds
  are on returned bytes, model steps and budget debits, not on a whole operation's memory or
  time, and that an excess gives the error rather than a truncated result is tested (the
  decompression-bomb suite), not proved ([docs/safety.md §2.2](docs/safety.md));
  unambiguous interpretation across incremental updates, for a strict open (one winning entry
  per object number, proved for the reader without the decode budget).
* **Security (by construction, not a theorem):** memory safety is argued from Lean's type
  system and the core's source rules (no `unsafe`, no FFI, no `partial`, no panics or `!`
  indexing), which the hygiene guard below checks, for the pinned decoder's reachable code
  too; no ambient authority — the core's types
  contain no `IO`, which the compiler checks; local, visible failure — errors are values and
  repaired files are flagged. A fault found while a page is interpreted or rendered (a
  malformed content stream, say) fails that page only, but opening is strict: a malformed
  object that the open or the page-tree walk reads (a page-tree node, a page dictionary, its
  `/Resources`) fails the whole file, by design.
* **Capabilities (proven):** the viewer, worker and inspector are written over an effect
  type checked by a reference monitor, so files are read and written only under a grant
  (open/save dialog, command line, or the inspector's output variables), there is no delete
  operation, and the Files touched panel lists every file operation issued. Camera,
  microphone and network are excluded by design, not by proof: the fixed list of operations
  has none labelled as one (a marker theorem over hand-written labels), the interpreter
  behind the operations is reviewed by hand, and CI keeps raw IO out of everything but the
  interpreter and checks that our code in the built binaries and the macOS plists makes no
  camera, microphone or network reference ([docs/safety.md §2.6](docs/safety.md)).
* **Scope of these proofs:** the theorems are about Lean code. The capability theorems are
  stated over the operations (`Op`) the Lean programs issue; the interpreter that performs
  each `Op` (`SafePdf.Shell.Run` and its backends) is audited, not proven, and Tcl/Tk, the C
  shims, Swift/AppKit, the OS, and the Lean compiler and runtime are trusted. The macOS app's
  own file access is Swift code, not covered by a proof: its Files Touched log is kept by
  that code and checked by tests ([docs/safety.md §2.6, §4](docs/safety.md)).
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
  sketched is false, see `SafePdf/Spec/RepairAgree.lean`).
* **Tested, not proven:** rendering faithfulness (pixel comparison against MuPDF: 2,435 of
  2,450 corpus pages within threshold), font rasterization quality, float-level behaviour of
  the rasterizer, and the cryptographic primitives (against published test vectors).

Every theorem in the `SafePdf` modules depends only on `propext`, `Classical.choice` and
`Quot.sound`. The hygiene guard (`scripts/check-hygiene.sh`, every commit) checks this with the
axiom audit (`scripts/axiom-audit.lean`), which recomputes the axioms of every declaration of
every `SafePdf*` module from its proof terms — by rule, not from a list (12,719 theorems), so a
new theorem is covered without any edit; it cannot see code swapped in at run time
(`@[implemented_by]`, `@[extern]`), which the scans below look for. The guard checks the core's
coding rules with two scans: a source scan (regexes over text, comments and strings
blanked) and an environment scan of the built core modules (`scripts/envscan.lean`), which sees
what macros expand to — `partial`, `unsafe`, `@[implemented_by]`, `@[extern]`, axioms (incl.
`sorry`/`admit`/`native_decide`), direct calls to `panic`, `dbg_trace` and `!` operations.
The environment scan also applies the strict rules (no `partial`, `unsafe`, `@[extern]`,
`@[implemented_by]`, panics or `IO`; only the three standard axioms) to every constant of the
pinned `jpeg2000` decoder that the strict modules reach through code (2316 constants in 41 of its
47 modules at the pin). The capability scan treats the decoder's code like project code outside
the interpreter: any `@[extern]` in it counts as a capability and its initialisers count as
entry points. Planted fixtures check both. Neither scan judges decoder constants the core does
not reach through code, and neither proves anything about what the decoder computes.
The scans do not see code run at elaboration time, options such as `debug.skipKernelTC` emitted by a
macro, or panics inside project or toolchain functions outside the strict modules that the core
calls; safety.md §2.2 lists the limits.
[docs/safety.md](docs/safety.md) gives the safety account and its limits.

### Deliberately left out

JavaScript, interactive forms (AcroForm/XFA), launch actions and links to other files,
embedded-file execution, multimedia and 3D, and network access: the viewer opens no network
connection (the bib-lean integration was removed on 2026-12-10 as out of scope).
Annotations are saved as an incremental update, never by rewriting the file: to a new file,
or over the opened file after the user confirms (a temporary file, then an atomic rename). The original bytes stay a prefix,
so a note that was already in the opened file stays in its earlier revision after you delete
it, and its text can be recovered from there; the viewer says so.

## Status

All twelve phases of the roadmap are complete and merged (milestones M0–M12; per-task record
in [progress.md](progress.md)):

* **Core (Phases 0–7):** lexer and object model, cross-reference tables and incremental
  updates, filters, document structure, encryption, the content-stream interpreter, fonts and
  text extraction, and the rasterizer, with the strict/repair parser pair and the proofs above.
* **Viewers (Phases 8–11):**
  * **macOS:** a native app, **SafePDF** (Swift/AppKit, macOS 15 or later), on top of the
    verified core through a C API.
  * **Linux (and macOS):** a Tcl/Tk viewer.
  * **What they do:** viewing, selection and search, links (external addresses are shown,
    never opened), outline, thumbnails, attachments (saved, never opened), layers,
    highlights, notes, free text and ink, saving marks into the PDF as an incremental
    update, and XFDF import/export.
* **Hardening (Phase 12),** from an independent security review:
  * every file read is capped, and a strict mode makes no repair attempts;
  * pages are rendered in a separate worker process, confined by the OS (seatbelt on macOS,
    seccomp on Linux), which also serves each page's text index and links and the outline;
    the GUI can kill and restart it, and when it stops the viewer shows why (its mapped exit
    reason). The GUI process still reads and parses the file itself (page tree, page labels,
    open settings, attachments, layers, Save), and it is not sandboxed (the macOS app is
    signed ad hoc, with no entitlements). Without the worker executable, or with
    `SAFEPDF_VIEWER_WORKER=0`, the Tk viewer renders in its own process;
  * memory is budgeted per user operation;
  * every encrypted save gets fresh random IVs;
  * the viewer shows when a file was repaired or encrypted, and flags text that is hidden on
    the page;
  * CI re-checks every proof with an independent kernel (lean4lean) and runs a native macOS job.
* **Measured on the 81-file corpus:** every page of every file displays, 0 render errors.
  * Tk viewer: median 73 ms per page.
  * macOS app: median 103 ms, 95th percentile 401 ms; peak memory 308 MiB.

Known gaps:

* JBIG2 images render as placeholder boxes. The viewer decodes JPEG, CCITT fax and JPEG 2000
  in Lean. All 45 painted JPEG 2000 image and mask comparisons in the pinned corpus pass. [JPEG 2000 corpus results](docs/jpx-pages.md#confined-worker-results)
* `Separation`, `DeviceN` and `Lab` colours are approximated.
* VoiceOver can't read the page content in the macOS app (only its controls).
* The macOS app is ad-hoc signed, not notarised.
* The external security review is deferred.

The remaining items of the plan are in [Plan.md §6, "Tier 2 / later"](Plan.md).

## Download

The Linux release (x86_64) is built and signed by VeriLib ([docs/release.md](docs/release.md)).
On arm64 Linux (e.g. a Linux VM on Apple silicon), until the `linux-aarch64` archive ships, the
x86_64 download runs under Rosetta: there the inspector is fully functional, but the viewer will
not render pages, because the document worker refuses to run without its sandbox (Rosetta
rejects its seccomp filter) — the safe choice.

## Requirements

* [elan](https://github.com/leanprover/elan); the toolchain is pinned in `lean-toolchain`
  (`leanprover/lean4:v4.36.0`). Lake fetches the one dependency, the pure Lean JPEG 2000
  decoder [`jpeg2000-lean`](https://github.com/Beneficial-AI-Foundation/jpeg2000-lean), at the
  revision in `lake-manifest.json`.
* For the macOS app only: macOS 15 or later with the Xcode command line tools (Swift 6, the
  macOS 26 SDK to build).
* For the Tk viewer only: Tcl/Tk development files (Debian/Ubuntu `tk-dev`, Tk 8.6 or 9.0;
  macOS `brew install tcl-tk`).
* Python 3 (standard library only) for the corpus and differential scripts.

## Build, test, run

```sh
lake build                          # library, inspector, example client
lake build tests fuzz && lake exe tests
scripts/check-hygiene.sh            # proof hygiene and axiom audit

lake exe inspect FILE.pdf           # inspector CLI (lake exe inspect --help)
lake exe extract FILE.pdf [PAGE]    # example client of the library API (text)
lake exe extract --render FILE.pdf [PAGE]

lake build macosApp                 # macOS: the native app -> macos/build/SafePdf.app
open macos/build/SafePdf.app        # or, with a file: open -a "$PWD/macos/build/SafePdf.app" FILE.pdf
                                    # (open -a needs an absolute path to the .app)

lake build viewer worker            # Tk viewer (Linux or macOS; needs Tk)
lake exe viewer FILE.pdf

lake build app                      # the platform's viewer: macosApp on macOS, Tk elsewhere
```

None of the viewer targets is a default target: `lake build` and the tests never compile Tk or
Swift.

The inspector prints views of a file (summary, objects, xref, revisions, repair, streams,
pages, outline, ops, svg, text, raster; `--list-views`), with `--json` for machine-readable
output. The Tk viewer is described in [docs/viewer.md](docs/viewer.md); the macOS app,
its C API and its tests in [macos/README.md](macos/README.md), its design in
[docs/macos-design.md](docs/macos-design.md).

## Using the core as a library

`SafePdf.Api` is a small facade over the verified core, pure except for `Api.openFile` (`IO`:
a capped file read, then `openBytes`): open a file or bytes, pages, text with glyph positions,
page rendering to RGBA, outline, links and annotations. From
another Lake project on the same toolchain:

```lean
require «safe-pdf» from git
  "https://github.com/Beneficial-AI-Foundation/safe-pdf.git" @ "main"
```

then `import SafePdf.Api`. See [docs/api.md](docs/api.md) for the reference, guarantees and
limits.

## Repository layout

| Path | Contents |
|---|---|
| `SafePdf/Core/` | The verified core: pure, no `IO`, no `partial`, no `unsafe`, no `sorry` |
| `SafePdf/Spec/` | Denotational specifications and the theorems |
| `SafePdf/Repair.lean` | The lenient path for damaged files (total, bounded; runs only when the strict path fails, and never overrides a strict success) |
| `SafePdf/Api.lean` | The library API (`safe-pdf-core`) |
| `SafePdf/Quarantine/` | Image decoders (JPEG, CCITT fax; JPEG 2000 through the pinned `jpeg2000` dependency) whose output is re-validated |
| `SafePdf/Shell/` | Unverified shell: inspector CLI, the Tk viewer, the sandboxed document worker, the C API exports |
| `apps/` | The executables' root modules (`main` only), outside the `SafePdf` library so that VeriLib's probe-lean accepts the layout |
| `macos/` | The native macOS app (Swift), its C API headers and C tests |
| `c/` | Small C shims (Tk, worker sandbox) |
| `Tests/` | Unit and property suites, golden files, fuzzing, adversarial inputs |
| `scripts/` | Guards, benchmarks, corpus and differential tooling, viewer smoke tests (Tk and macOS) |
| `docs/` | API, viewer, safety account, comparisons, proof patterns, deviations from the spec |
| `corpus/` | Manifest of the evaluation corpus (the PDFs themselves are downloaded, not committed) |

## Further reading

* [Plan.md](Plan.md) — vision, architecture, properties, roadmap
* [docs/safety.md](docs/safety.md) — threat model and what the proofs do and do not cover
* [docs/viewer.md](docs/viewer.md), [macos/README.md](macos/README.md), [docs/macos-design.md](docs/macos-design.md) — the viewers
* [docs/comparison.md](docs/comparison.md), [docs/safedocs-comparison.md](docs/safedocs-comparison.md) — comparison with other projects
* [docs/release.md](docs/release.md) — Linux releases built, certified and signed by VeriLib
* [docs/proof-patterns.md](docs/proof-patterns.md) — reusable proof techniques
* [docs/deviations-from-spec.md](docs/deviations-from-spec.md) — where the implementation knowingly differs from ISO 32000

## License

MIT — see [LICENSE](LICENSE). Copyright (c) 2026 Beneficial AI Foundation.
