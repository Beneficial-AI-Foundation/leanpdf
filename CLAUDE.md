# LeanPDF — instructions for Claude

A formally verified, read-only PDF viewer in Lean 4. The design document is
[Plan.md](SRC/DOC/Plan.md); progress, tasks, gotchas and decisions live in [progress.md](progress.md)
(the ledger, maintained by `/next-wave`).

## Commands

| What | Command |
|---|---|
| Build (library + inspector) | `lake build` |
| Build test and fuzz executables | `lake build tests fuzz` |
| Tests | `lake exe tests` |
| Fuzz smoke run | `lake exe fuzz` (arguments defined by task 0.6; see `SRC/TOOLS/fuzz.sh` once it exists) |
| Build the viewer on lean-gtk and its tests | `lake build viewer-gtk viewer-gtk-test GuiTests worker` (no default targets; the lean-gtk modules that specs and proofs need are part of `lake build`) |
| Sessions of the viewer on lean-gtk | `.lake/build/bin/viewer-gtk-test` (no display; `--list`, `--jobs=N`, names); with a display: `SRC/TOOLS/gui-smoke.sh` |
| Guard: proof hygiene | `SRC/TOOLS/check-hygiene.sh` (after `lake build`; its head says what it builds itself) |
| Single-file check | `lake env lean <path/to/File.lean>` (e.g. `lake env lean SRC/LEAN/CODE/LeanPdf/Core/Lex.lean`, `lake env lean SRC/LEAN/PROOFS/LeanPdfProof/Spec/Lex.lean`) |

The gate for every commit is: `lake build && lake build tests fuzz && lake exe tests`, plus
every guard listed above that exists.

The single-file check compiles one file against the **already built** `.olean`s of its
imports. It does not write to `.lake/`, so it is safe to run in the shared checkout while
nothing else builds. It can only import modules that are already built in the main
checkout; a new file importing another new, unbuilt file must say so in its report instead.

## Concurrent builds

**Concurrent builds in one checkout are NOT safe.** Only the orchestrator runs `lake build`,
`lake exe …` or any executable in the main checkout. A subagent in the shared checkout uses
only the single-file check. A subagent in its own git worktree may build and test freely
there. A fresh worktree resolves the pinned decoders and lean-gtk from the Lake manifest.

**Lean MCP server (`lean-lsp`, configured in `.mcp.json`).** It runs `lake serve` in the main
checkout and can build on demand. Use its read-only tools (`lean_goal`,
`lean_diagnostic_messages`, `lean_hover_info`, `lean_multi_attempt`, `lean_run_code`, search
tools) only while no `lake build` runs in the main checkout, and never call `lean_build` there;
builds stay with the orchestrator. In a worktree the server's `LEAN_PROJECT_PATH` still points
at the main checkout, so worktree subagents keep using `lake build` / `lake env lean` locally.

**Every agent working on Lean code uses the Lean MCP tools as its primary proof loop** (load
them with ToolSearch `lean_` when they are deferred). Required working pattern:

* **Shared checkout (`new` tasks):** develop proofs interactively with `lean_goal` (goal state
  at a line), `lean_diagnostic_messages` (errors for your file), `lean_multi_attempt` (try
  several tactics at one position before editing) and `lean_hover_info`, instead of repeated
  whole-file `lake env lean` runs. Use `lake env lean <file>` once at the end as the final
  check, and quote it in the report.
* **Worktree (`wt` tasks):** the server sees the main checkout, not your worktree, so build and
  check with `lake` locally; still use the MCP *search* tools and `lean_run_code` (scratch
  snippets against the main checkout's modules) to find lemmas and test tactics.
* **Finding lemmas (everyone):** before proving a helper, search for it — `lean_local_search`
  (project and core), `lean_loogle` (by type shape), `lean_leansearch` / `lean_leanfinder`
  (natural language), `lean_hammer_premise` (premises for the current goal). There is no Mathlib: a hit that lives only in Mathlib is not
  usable.
* If the `lean_*` tools are missing in a session, say so in the report and fall back to
  `lake env lean`; do not stop.

Setup per machine: `.mcp.json` names the macOS path (`/opt/homebrew/bin/uvx`). Elsewhere,
override it once in local scope, e.g. in the Linux sandbox
`claude mcp add --scope local lean-lsp -e LEAN_PROJECT_PATH=$PWD -- /usr/bin/uvx lean-lsp-mcp`
(run in the main checkout; local scope wins over the project entry). MCP servers load at
session start, so start Claude Code from the main checkout after adding it.

## Shared registries (subagents never edit these; report the lines to add)

* `SRC/LEAN/CODE/LeanPdf.lean` — umbrella imports of every module under `SRC/LEAN/CODE/LeanPdf/`
  (except `Shell/`). It never imports `LeanPdfSpec`/`LeanPdfProof`.
* `SRC/LEAN/PROOFS/LeanPdfProof.lean` — umbrella imports of every module under
  `SRC/LEAN/PROOFS/LeanPdfProof/`.
* `SRC/LEAN/SPECS/LeanPdfSpec.lean` and `SRC/LEAN/PROOFS/LeanPdfProof.lean` also import every spec
  module (`SPECS_FOR_HUMANS.«Category».Topic`, `SECONDARY_SPECS.*`, `MODELS.*`) and every
  `LeanPdfProof.ForHumans.*` proof module.
* `SRC/LEAN/TEST/Tests/Main.lean` — the `suites` list of test suites.
* `lakefile.lean` — targets and options (was `lakefile.toml` until 8.2a). Every module under `SRC/LEAN/TEST/Tests/` belongs to lib `Tests` via ``globs := #[.submodules `Tests]``, so new test modules need no lakefile line. The `viewer` exe (Tk) is not a default target; see `SRC/DOC/viewer.md`.
* `progress.md` — the ledger (orchestrator only).

## Layout (Plan.md §10; the VeriApps Guide's Appendix C.1, ledger Decisions 19.1a/b)

Every `.lean` file is under `SRC/LEAN` (task 19.2a). Three Lake libraries with one-way imports
(checked by `SRC/TOOLS/check-hygiene.sh`): **CODE** (`lean_lib LeanPdf`, modules `LeanPdf.*`)
imports neither of the others; **SPECS** (`lean_lib LeanPdfSpec`, `LeanPdfSpec.*`) imports only
CODE; **PROOFS** (`lean_lib LeanPdfProof`, `LeanPdfProof.*` and, about the viewer on lean-gtk,
`LeanPdfGtkProof.*`) imports CODE and SPECS. Only `LeanPdf.Shell.Gui*`, the roots `LeanPdfViewerGtk*`, the
specs and proofs about that viewer and `GuiTests` may import a `LeanGtk` module. All three
are default targets; the executables are built from CODE (+ `SRC/LEAN/APPS`) alone.

* `SRC/LEAN/CODE/LeanPdf/Core/` — verified core: pure, no `IO`, no `partial`, no `unsafe`, no `panic!`,
  no `!` indexing (`get!`, `xs[i]!`), no `sorry`.
* `SRC/LEAN/CODE/LeanPdf/Repair.lean` — lenient path; same rules (proven total and bounded).
* `SRC/LEAN/CODE/LeanPdf/Quarantine/` — pure Lean JPEG and CCITT fax decoders and
  adapters for the pinned JPEG 2000 and JBIG2 packages. The core's rules apply here.
* `SRC/LEAN/CODE/LeanPdf/Shell/` — unverified shell and inspector; `IO` allowed, but still no `sorry`.
  `LeanPdfApp`, `LeanPdfCore` and `LeanPdfFfi` are further libraries over the same folder.
* `SRC/LEAN/SPECS/` — what is promised: `SPECS_FOR_HUMANS/<Category>/`, `SECONDARY_SPECS/`,
  `MODELS/` (ledger Decisions 19.3: modules named by folder, each primary spec
  `def LeanPdfSpec.<name> : Prop` after a `/--PRIMARY SPEC` docstring carrying the word
  `primary-spec`, proved as `LeanPdf.Proofs.<name>` in `SRC/LEAN/PROOFS/LeanPdfProof/ForHumans/`;
  `specs.csv` is generated: `python3 -I SRC/TOOLS/specs_csv.py --output specs.csv`); same rules as `Core/`.
* `SRC/LEAN/PROOFS/LeanPdfProof/Spec/` — denotational specs and theorems (modules
  `LeanPdfProof.Spec.*`, namespaces still `LeanPdf.Spec…`); same rules as `Core/`.
* `SRC/LEAN/APPS/` — the executables' root modules: only `main`, calling into `SRC/LEAN/CODE/LeanPdf/Shell/`. A root
  inside CODE would be both a module of `lean_lib LeanPdf` and an executable root, and every
  root declares `main`, so the executables are built by the default target `executables`, not
  listed as default targets: probe-lean (VeriLib) imports every default target into one
  environment and rejects both layouts. Check with probe-lean (`probe-lean extract .`).
* `SRC/LEAN/TEST/Tests/` — the Lean test suites and the fuzz driver (`Fuzz/`), lib `Tests`.
* `SRC/LEAN/TOOLS/` — the Lean guards (`axioms.lean`, `axiom-audit.lean`, `envscan.lean`,
  `capscan.lean`), benches, `interp-suites.lean`, `lexdiff.lean` and the guards' Lean fixtures.
* `SRC/LEAN/EXAMPLES/` — the API example client (`lake exe extract`).
* `SRC/TEST/` — test data and the non-Lean runners (task 19.2b): `golden/`, `adversarial/`,
  `differential/` (Python comparators), `fixtures-*`, `fonts/`, `images/`, `xfdf/`.
  `SRC/TEST/corpus/` holds the downloaded PDFs (`files/`, git-ignored) and the tracked
  `manifest.json`. The suites read the data cwd-relative (run them from the repository root).
* `SRC/TOOLS/` — guards, benchmarks, corpus tooling, smoke scripts (non-Lean; e.g.
  `SRC/TOOLS/check-hygiene.sh`, `SRC/TOOLS/viewer-smoke.sh`), and `packaging/` (Linux, macOS
  and Windows releases).
* `SRC/NATIVE/` — native code: `c/` (the Tk shim, the worker sandbox), `macos/` (the Swift app,
  its C API headers, C tests and build scripts).
* `SRC/DOC/` — `Plan.md` (the design document), `proof-patterns.md`, `deviations-from-spec.md`,
  `corpus.md` and the other docs; `assets/` (branding).
* The root holds only configuration (`lakefile.lean`, `lake-manifest.json`, `lean-toolchain`,
  `veriapps-build.toml`, `.github/` incl. `CONTRIBUTING.md`, `.gitignore`, `.mcp.json`), the
  generated `specs.csv`, `LICENSE`, `README.md`, and the agent control files `CLAUDE.md`,
  `progress.md` (G1).

## Conventions

* Toolchain `leanprover/lean4:v4.36.0`. Lake pins two pure Lean decoders, `jpeg2000`
  and `jbig2`, and the GUI toolkit `lean-gtk`. Keep `libraryOnly` set to `"true"` on all three so their test targets do
  not claim the project's `Tests.*` modules. Adding a dependency needs a ledger
  Decisions entry. `autoImplicit = false`.
* Every recursive structure in the format carries a fuel/measure argument or a visited set,
  justified by a proof (Plan.md §3 rule 2, §5.2). Prefer structural recursion or
  `termination_by` with an explicit measure; never `partial def`.
* Errors are values of `LeanPdf.Error` (`SRC/LEAN/CODE/LeanPdf/Core/Error.lean`); limits come from
  `LeanPdf.Limits` (`SRC/LEAN/CODE/LeanPdf/Core/Limits.lean`). Exceeding a limit returns
  `Error.limitExceeded`, never slows down unboundedly.
* Spec first: for each layer write the denotational spec in `LeanPdfProof/Spec/`, the efficient
  implementation in `Core/`, then the equivalence theorem (Plan.md §5.1).
* Top-level theorems must depend only on `propext`, `Classical.choice`, `Quot.sound`
  (`#print axioms`); list them in `SRC/LEAN/TOOLS/axioms.lean` once task 0.3 lands.
* A requirement or theorem that cannot be met as stated is never weakened silently: record
  the obstacle in the ledger and split the task.
* Every public `def`/`structure`/`theorem` gets a docstring; each file starts with a `/-! -/`
  module doc citing the Plan.md section it implements.
* Tests: unit/property suites in `SRC/LEAN/TEST/Tests/*.lean` registered in
  `SRC/LEAN/TEST/Tests/Main.lean`; golden
  files under `SRC/TEST/golden/`; adversarial inputs under `SRC/TEST/adversarial/`.
* Python scripts (corpus, differential) use only the standard library, run with
  `python3 -I`, and skip cleanly when an external tool (`qpdf`, `mutool`, `pdftotext`) is
  missing. Downloaded files go into `SRC/TEST/corpus/files/` and are verified by SHA-256.
* Reusable lessons go into the ledger's Gotchas; design changes into its Decisions (and into
  Plan.md only with the human's agreement).

## Attribution

Commits end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>` (or the line the
session gives); PR bodies end with
`🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
