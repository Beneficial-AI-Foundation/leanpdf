# Contributing to LeanPDF

Thanks for your interest in contributing. LeanPDF is a formally verified, read-only
PDF viewer and inspector written in Lean 4: parsing, cross-reference resolution,
decompression, the content-stream interpreter, fonts, text extraction and
rasterization form a pure, total, resource-bounded core with machine-checked
properties, driven by a thin unverified shell (the inspector CLI, the Tcl/Tk viewer,
the native macOS app and a preview of a viewer on lean-gtk). This guide covers how to build it, the standards we hold
code to, and how to send a change. It follows the shared contribution standard used
across the [Beneficial AI Foundation](https://github.com/Beneficial-AI-Foundation)
Lean projects.

## Prerequisites

Install [`elan`](https://github.com/leanprover/elan), the Lean toolchain manager.
It reads `lean-toolchain` and fetches the exact Lean/Lake version this project
uses, so you don't install Lean by hand:

```sh
curl https://elan.lean-lang.org/elan-init.sh -sSf | sh
```

Lake fetches two pure Lean decoders, `jpeg2000` and `jbig2`, and the GUI toolkit
`lean-gtk` at the revisions in [`lake-manifest.json`](../lake-manifest.json). A clean checkout needs read access to
`Beneficial-AI-Foundation/jpeg2000-lean` and `Beneficial-AI-Foundation/lean-jbig2`.
The project uses neither Mathlib nor Batteries. The corpus and differential scripts
use the Python 3 standard library. Regenerating the JBIG2 inventory requires qpdf
and MuPDF. Replaying all the pixel comparisons also needs Node.js with
`pdfjs-dist` and `@napi-rs/canvas`.

Every Linux or macOS build needs a C compiler.
For the optional Tk viewer, install Tcl/Tk 9.0 before the first build following the
[README requirements](../README.md#requirements). Use `SRC/TOOLS/build-tcltk.sh` on Linux
or `brew install pkg-config tcl-tk` on macOS. If you install Tk later, refresh Lake's
configuration with `lake -R build viewer worker`. The native macOS app needs macOS 15
or later and the Xcode command line tools. The preview viewer on lean-gtk needs no Tcl/Tk;
[viewer-gtk.md](../SRC/DOC/viewer-gtk.md#building-and-running) says what it needs per system.
No viewer is a default target.

## Building

```sh
lake build                          # the library, the inspector and the example client
lake exe inspect FILE.pdf           # the inspector CLI (lake exe inspect --help)
lake exe extract FILE.pdf [PAGE]    # example client of the library API

lake build viewer worker            # Tk viewer (Linux or macOS; needs Tk)
lake build viewer-gtk worker        # the preview viewer on lean-gtk (Linux with X11; no Tk)
lake build macosApp                 # macOS: the native app -> SRC/NATIVE/macos/build/LeanPdf.app
```

`lake build` and the tests never compile Tk or Swift.

## Testing

```sh
lake build tests fuzz && lake exe tests   # the unit and property suites
SRC/TOOLS/check-hygiene.sh                   # proof hygiene and the axiom audit
SRC/TOOLS/fuzz.sh                            # fuzz smoke test
```

After a change to the lean-gtk viewer (`SRC/LEAN/CODE/LeanPdf/Shell/Gui/`) or to what it shares
with the Tk viewer (`Shell/App/`, `Shell/Worker/`), run its tests too:

```sh
lake build GuiTests viewer-gtk-test worker   # GuiTests: checks that the build itself runs
.lake/build/bin/viewer-gtk-test              # scripted sessions, without a display
```

Continuous integration runs the build, the test suites, the hygiene guard, a fuzz
smoke test, the native macOS job, the lean-gtk viewer on Linux, macOS and Windows, an independent kernel re-check (lean4lean) and
differential comparisons against qpdf/MuPDF/poppler on every push and pull request
(see `.github/workflows/ci.yml` and `windows.yml`). Please make sure the build, the tests and
`SRC/TOOLS/check-hygiene.sh` pass locally before opening a PR.

## Proof discipline

Correctness and safety come from machine-checked proofs, so the verified core
(`SRC/LEAN/CODE/LeanPdf/Core/`, `SRC/LEAN/PROOFS/LeanPdfProof/Spec/`, `SRC/LEAN/CODE/LeanPdf/Api.lean`) must stay free of escape
hatches. `SRC/TOOLS/check-hygiene.sh` enforces this and the build fails on a hit:

- **No `sorry`, `partial`, `unsafe`, `panic!` or `!`-indexing (`get!`, `xs[i]!`)** in
  the core. Recursion uses `termination_by` with an explicit measure, never
  `partial def`. The unverified shell may use `IO`, but still no `sorry`.
- The axiom audit (`SRC/LEAN/TOOLS/axioms.lean`, via `#print axioms`) pins the top-level
  theorems to `propext`, `Classical.choice` and `Quot.sound` — which rules out
  `native_decide` (`Lean.ofReduceBool`). A change that makes a theorem depend on
  anything else fails the guard.

See `CLAUDE.md` for the full house rules and [SRC/DOC/safety.md](../SRC/DOC/safety.md) for the
safety account and its limits.

## Submitting a change

1. **Branch** off `main` (or fork the repository).
2. Keep each pull request focused, and add or update a spec/theorem or test for
   behaviour you change.
3. Make sure `lake build`, `lake exe tests` and `SRC/TOOLS/check-hygiene.sh` pass, and
   that CI is green.
4. Write a clear PR description: what changed, why, and how you verified it.
5. By contributing, you agree your contribution is licensed under this repository's
   license (MIT; see `LICENSE`), and you certify the
   [Developer Certificate of Origin](https://developercertificate.org/) — add a
   `Signed-off-by: Your Name <you@example.com>` line to your commits (`git commit -s`).

## Reporting issues

Open a GitHub issue with a clear title, what you expected, what happened, and the
smallest PDF that reproduces it. Since LeanPDF parses untrusted input, please report
security-relevant findings privately to **support@beneficialaifoundation.org**
instead of a public issue.

## Code of conduct

Be respectful and constructive. Harassment or abuse is not tolerated. Maintainers may
remove comments, commits or contributions that don't meet this standard.
