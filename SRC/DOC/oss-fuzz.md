# OSS-Fuzz onboarding plan

Task 12.6 (Plan.md §6 Phase 12, "Independent verification"; `SRC/DOC/safety.md` §5 item 10).
Status: **plan only.** Nothing here has been submitted to OSS-Fuzz or run under libFuzzer;
the blockers below have to be cleared first.

## Why fuzz a verified core at all

The core's theorems say every entry point is total and bounded (S1–S3), so a fuzzer cannot
find a crash *in the proofs' model*. What it can find lies outside that model:

* **Codegen and runtime**: the Lean → C compiler, `lean.h` inlines, the runtime's allocator
  and reference counting, `ByteArray`/`Array` bounds checks on the compiled path, stack
  depth of non-tail recursion on hostile nesting (the proofs bound *fuel*, not native stack).
* **Resource behaviour**: inputs that stay within `Limits` but are slow or memory-hungry in
  compiled code (the timeout and RSS limits of ClusterFuzz report these).
* **The C shim**: `SRC/NATIVE/macos/leanpdf_core.c` (task 11.1) marshals pointers, sizes and strings by
  hand; that code has no proofs at all.
* **Spec misreadings are out of scope** for a fuzzer: it checks robustness, not that we
  parse what Acrobat parses (that is the differential suites' job).

The in-tree campaign (`SRC/LEAN/TEST/Tests/Fuzz/`, `SRC/TOOLS/fuzz.sh`; table below) already drives the
parser, the content interpreter, the decoders, the font parsers, the repair path, XFDF import, the
worker protocol and the writer deterministically in CI; OSS-Fuzz adds coverage guidance, scale
(continuous, many cores), sanitizers on the C side, and triage.

## In-tree targets (tasks 0.6, 13.6, 13.7, 29.16)

`SRC/TOOLS/fuzz.sh` runs every target registered in `SRC/LEAN/TEST/Tests/Fuzz/Main.lean`, each in a process of
its own, in two profiles: **smoke** (short inputs, 2,000 iterations per target, 500 for `content` and
`writer`, seed 20260101) and **long** (each target's long inputs, about 4 MiB, seed 20260128, 240 s for
`parser` and 45 s for every other target). `--jobs N` runs N targets side by side. Seeds come from
`SRC/TEST/golden` and `SRC/TEST/adversarial` and the directories named below.

Every call has a **linear budget**: a fixed part (1,000 ms; `content` and `filters` 4,000 ms) plus a rate
per KiB of the case's size. The clock is processor time, and a machine slower than 1.5 times the one
the shares below were measured on gets proportionally more, by a reference computation (module doc of
`Main.lean`). A call over its budget, one abandoned after twice its budget, a property violation, or
growth past the memory ceiling is a failure (exit code 3). A failure prints the arguments that repeat its
one case (`--iteration`). Findings are in [`SRC/TEST/fuzz-findings/`](../TEST/fuzz-findings/README.md).

| Target | Entry points | Property (besides the budget) | Budget (µs/KiB) | Largest share of a budget | Memory: growth / ceiling (MiB) |
|---|---|---|---|---:|---:|
| `parser` | `parse`; `parseObjectAt` at 0, at a random offset, with depth 8; `parseIndirectAt`; `lexAll`; `Content.runBytes` | — | 1,500 / 1,000 ×5 / 1,500 | 16 % | 330 / 1,024 |
| `content` | `interpBytes`; `runBytes` (no document); `runBytes` and `Text.extractPage` on a host page | — | 1,500 ×3 / 6,000 | 18 % | 469 / 2,048 |
| `filters` | Flate (strict, lenient), LZW, ASCIIHex, ASCII85, RunLength, predictors, chains; CCITT, DCT, JPX | an unmutated encoding decodes to the encoded data | 3,000 ×7 / 6,000 ×4 | 15 % | 684 / 3,072 |
| `fonts` | TrueType with every outline; CFF; Type 1; CMap | — | 1,000 / 2,000 / 2,000 / 3,000 | 6 % | 819 / 3,072 |
| `repair` | `Repair.repair`; `Open.repairOpen`; `Api.openBytes` | a repaired entry points at its own object header | 3,000 ×3 | 3 % | 256 / 1,024 |
| `worker` | `decodeBody`, `decodeFrame`, `decodeStream` of responses; `decodeBody` of requests | a decoded message is valid, and its encoding decodes to it | 1,000 ×4 | 36 % | 188 / 1,024 |
| `writer` | `writeMarks`; `Save.build`, three times | the output extends the original, reopens strictly, and every mark reads back | 20,000 / 40,000 | 28 % | 671 / 2,048 |
| `xfdf` | the XML reader; `readXfdf`; import, export, import | importing an export adds nothing | 1,000 / 3,000 / 6,000 | 21 % | 232 / 1,024 |

The size of a case is that of its input, except `filters` (input plus encoded data) and `writer` (host
document plus 64 bytes per mark, 16 per point, and the texts). Extra seed directories: `filters`
`SRC/TEST/fixtures-type3`, `SRC/TEST/images`; `fonts` `SRC/TEST/fonts`, `SRC/TEST/fixtures-subst`; `repair` and
`writer` `SRC/TEST/fixtures-write`; `xfdf` `SRC/TEST/xfdf`; `parser` `SRC/TEST/corpus` when present; `worker`
none.

Recorded runs (task 29.16, 2026-12-24, MacBook M5 Max, 4 side by side, load 5 to 9 from other work), no
failure. The time limit ends a target of the long profile, so its iterations and hashes depend on the
speed of the machine; those of the smoke profile do not.

RUNS
## What to fuzz

All targets take one byte buffer, so libFuzzer's `LLVMFuzzerTestOneInput(data, size)` maps
onto them directly. In order of value:

| Target | Entry point | Notes |
|---|---|---|
| `fuzz_open` | `LeanPdf.Api.openBytes` (strict, then with repair) | xref, object streams, encryption dictionaries, repair scan |
| `fuzz_render` | `openBytes` + `Api.renderPage` on page 0 at zoom 1/4 | content streams, fonts, images, shading; the slowest, largest surface |
| `fuzz_text` | `openBytes` + `Api.pageText` on the first pages | text layout, ToUnicode / CMap chains |
| `fuzz_lex` | `Core.Lex.lexAll`, `parseObjectAt` | cheap, high exec/s; finds runtime issues fast |
| `fuzz_filters` | the `SRC/LEAN/CODE/LeanPdf/Core/Filter/` decoders (Flate, LZW, ASCII hex/85, RunLength, predictors) and the `Quarantine/` image decoders (CCITT, DCT) on raw bytes, with a 1-byte selector prefix | structure-free, very high exec/s |
| `fuzz_xfdf` | the XFDF parser (`LeanPdf.Shell.App.Xfdf.parse`) | the only non-PDF input format |
| `fuzz_capi` | `leanpdf_open_bytes` + `leanpdf_render` through `SRC/NATIVE/macos/leanpdf_core.h` | exercises the hand-written C marshalling under ASan/UBSan |

Seeds: `SRC/TEST/adversarial/*.pdf`, `SRC/TEST/golden/**/*.pdf`, the generated fixtures under
`SRC/TEST/fixtures-*`, and (not redistributed; fetched by the build script from the manifest,
hash-verified) a few small files of the pinned corpus subset (`SRC/TOOLS/corpus/pinned.txt`).
A PDF dictionary (`/Type`, `/Filter`, `obj`, `endobj`, `stream`, `xref`, `trailer`, `startxref`,
operators `BT ET Tf Tj TJ cm re f S Do`, …) as `fuzz_*.dict` helps libFuzzer a lot.

## Harness shape

Two ways to get a libFuzzer binary; plan for (A), keep (B) as the fallback.

**(A) Lean `@[export]` + a C harness (preferred).** A new module `SRC/LEAN/CODE/LeanPdf/Shell/FuzzEntry.lean`
exports one function per target, e.g.

```lean
@[export leanpdf_fuzz_open] def fuzzOpen (b : ByteArray) : UInt32 := …  -- 0 = ran, result discarded
```

and `fuzz/fuzz_open.c` initialises the runtime once (as `leanpdf_init` does: `lean_initialize_runtime_module`,
the module initialiser of the closure, `lean_io_mark_end_initialization`), then per input
copies `data` into a `lean_alloc_sarray`, calls the export and `lean_dec`s the result.
The Lake side mirrors `target macosFfi` (task 11.1): a static library of the
`FuzzEntry` closure, linked by the OSS-Fuzz build with `$LIB_FUZZING_ENGINE`.

`fuzz_capi` needs a bytes-based open in the C API, which does not exist yet:
`leanpdf_open` takes a path. Add `leanpdf_open_bytes(const uint8_t *data, size_t len,
char **error)` over `Api.openBytes` (a small change to `SRC/LEAN/CODE/LeanPdf/Shell/Ffi.lean` and
`SRC/NATIVE/macos/leanpdf_core.{h,c}`; useful for embedders anyway). Until then, `fuzz_capi` writes the
input to a temp file, which works but is slower.

**(B) Pure-Lean driver.** Keep `SRC/LEAN/TEST/Tests/Fuzz/Main.lean` and run it under OSS-Fuzz as a
"blackbox" fuzzer. No coverage guidance; only worth it if (A) stalls.

## Build script outline (`projects/leanpdf/build.sh`)

```bash
#!/bin/bash -eu
# Toolchain: elan pinned by commit (same as .github/workflows/ci.yml), then lean-toolchain.
curl -sSfL "https://raw.githubusercontent.com/leanprover/elan/$ELAN_REF/elan-init.sh" -o /tmp/elan-init.sh
echo "$ELAN_INIT_SHA256  /tmp/elan-init.sh" | sha256sum -c -
sh /tmp/elan-init.sh -y --default-toolchain none
export PATH="$HOME/.elan/bin:$PATH"
cd "$SRC/leanpdf"
elan toolchain install "$(cat lean-toolchain)"

# Lean -> C for the fuzz entry closure (lake's own clang compiles Lean's C output).
lake build fuzzEntry                      # -> .lake/build/lib/libleanpdffuzz.a
prefix="$(lean --print-prefix)"

# The harnesses with OSS-Fuzz's compiler and flags (sanitizers, coverage).
for t in open render text lex filters xfdf; do
  $CC $CFLAGS -I "$prefix/include" -c "fuzz/fuzz_$t.c" -o "$WORK/fuzz_$t.o"
  $CXX $CXXFLAGS "$WORK/fuzz_$t.o" .lake/build/lib/libleanpdffuzz.a \
    -L "$prefix/lib/lean" -lInit -lStd -lleanrt -lleancpp -lgmp -luv -lpthread -ldl \
    $LIB_FUZZING_ENGINE -o "$OUT/fuzz_$t"
  zip -j "$OUT/fuzz_${t}_seed_corpus.zip" SRC/TEST/adversarial/*.pdf
  cp fuzz/pdf.dict "$OUT/fuzz_$t.dict"
done
```

The Dockerfile starts `FROM gcr.io/oss-fuzz-base/base-builder`, `git clone`s the repo and
installs `curl`, `zip`. No network access at fuzz time.

## `project.yaml` draft

```yaml
homepage: "https://github.com/Beneficial-AI-Foundation/leanpdf"
language: c          # the harnesses; the Lean code arrives as generated C
primary_contact: "<maintainer e-mail, to be chosen by the maintainers>"
main_repo: "https://github.com/Beneficial-AI-Foundation/leanpdf"
fuzzing_engines:
  - libfuzzer
  - afl
sanitizers:
  - address
  - undefined
  # memory: needs every linked library MSan-instrumented, incl. libleanrt / libgmp / libuv;
  # leave out until the Lean runtime is rebuilt with -fsanitize=memory (blocker 3).
architectures:
  - x86_64
```

OSS-Fuzz accepts projects with a significant user base or critical role; a pre-release
viewer may be declined. The same harnesses then run under **ClusterFuzzLite** in our own CI
(GitHub Action `google/clusterfuzzlite`, same `build.sh` / Dockerfile), which needs no
acceptance and is the realistic first step.

## Blockers and open questions

1. **Lean runtime in the base-builder image.** Lean's release tarball ships its own `clang`
   and links Lean code against bundled `libc++`/glibc stubs (see `lakefile.lean` on Linux
   sysroots). The harness must instead be linked by OSS-Fuzz's clang with
   `$LIB_FUZZING_ENGINE`. Untested: whether `libleanrt.a`, `libInit.a`, `libStd.a` from the
   release link cleanly with the base image's clang/libc++, or whether Lean has to be built
   from source inside the image (slow: ~30 min, but cacheable).
2. **Coverage instrumentation of Lean code.** `lake` compiles the generated C with its own
   clang and flags; for coverage guidance the generated C (`.lake/build/ir/**/*.c`) must be
   compiled with `$CC $CFLAGS` (which carry `-fsanitize=fuzzer-no-link` and the sanitizer).
   Plan: take the `.c` files from `.lake/build/ir` after `lake build`, compile them in
   `build.sh` ourselves. Without that, libFuzzer only sees the harness, i.e. blackbox.
3. **Sanitizers.** ASan/UBSan should work on generated C plus a rebuilt runtime; with the
   prebuilt `libleanrt.a` only the harness and our objects are instrumented. MSan needs the
   whole runtime and `gmp`/`uv` instrumented: out of scope at first.
4. **Runtime initialisation cost.** Module initialisers of the whole closure run once per
   process (they build `Limits`, font tables, CMaps…); measure it. Fork mode / persistent
   mode keep it out of the per-input cost.
5. **Lean panics and `IO` errors.** The core has no `panic!`, but the runtime aborts on
   out-of-memory and on stack overflow; ClusterFuzz will (correctly) report those. Decide
   per class whether it is a bug (unbounded native recursion: yes) or an accepted limit.
6. **Timeouts vs `Limits`.** ClusterFuzz's default 25 s per input is far above our budgets,
   but `fuzz_render` at default limits can legitimately take seconds; pass a reduced
   `Limits` record in the fuzz entries (smaller decode budget, page size cap) so slow-unit
   reports mean real problems.
7. **Threading.** The C API requires `leanpdf_thread_enter` off the main thread; libFuzzer
   calls the harness on the main thread, so no change is needed, but `-fork=N` / AFL
   persistent mode must be checked once.

## Steps

1. Add `leanpdf_open_bytes` to the C API and `SRC/LEAN/CODE/LeanPdf/Shell/FuzzEntry.lean` with one export
   per target; a `fuzzEntry` Lake target modelled on `macosFfi`.
2. Write `fuzz/fuzz_*.c` and `fuzz/pdf.dict`; run them locally with clang `-fsanitize=fuzzer,address`.
3. ClusterFuzzLite in CI (a short PR-time run plus a nightly batch), via a `.clusterfuzzlite/`
   directory with the Dockerfile and `build.sh` above. (CI workflow changes go through a patch
   under `docs/`, since pushes cannot touch `.github/workflows/`.)
4. Once stable, file the OSS-Fuzz project (`projects/leanpdf/` with `project.yaml`,
   `Dockerfile`, `build.sh`).
