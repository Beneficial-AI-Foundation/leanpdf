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

## In-tree targets (tasks 0.6, 13.6, 13.7, 29.16, 29.22)

`SRC/TOOLS/fuzz.sh` runs every target registered in `SRC/LEAN/TEST/Tests/Fuzz/Main.lean`, each in a process of
its own, in two profiles: **smoke** (short inputs, 2,000 iterations per target, 1,000 for `images`, 500 for
`content` and `writer`, seed 20260101) and **long** (each target's long inputs, about 4 MiB, seed 20260128, 240 s for
`parser` and 45 s for every other target). `--jobs N` runs N targets side by side. Seeds come from
`SRC/TEST/golden` and `SRC/TEST/adversarial` and the directories named below.

Every call has a **linear budget**: a fixed part (1,000 ms; `content` and `filters` 4,000 ms; `images` 5,000 ms) plus a rate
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
| `images` | a page with one JPEG, fax, JPEG 2000 or JBIG2 image: `renderPagePartial` twice; the prepared page and its tiles; the decoder alone, with its whole work allowance and with less | two renders are equal; a complete page equals its tiles; a refused image stops the page; the page is charged what the decoder took, and a decoder never reports more units than it was given; the samples have the image's size and do not depend on the allowance | 2,000 ×2 / 3,000 | 55 % | 549 / 1,100 |
| `repair` | `Repair.repair`; `Open.repairOpen`; `Api.openBytes` | a repaired entry points at its own object header | 3,000 ×3 | 3 % | 256 / 1,024 |
| `worker` | `decodeBody`, `decodeFrame`, `decodeStream` of responses; `decodeBody` of requests | a decoded message is valid, and its encoding decodes to it | 1,000 ×4 | 36 % | 188 / 1,024 |
| `writer` | `writeMarks`; `Save.build`, three times | the output extends the original, reopens strictly, and every mark reads back | 20,000 / 40,000 | 28 % | 671 / 2,048 |
| `xfdf` | the XML reader; `readXfdf`; import, export, import | importing an export adds nothing | 1,000 / 3,000 / 6,000 | 21 % | 232 / 1,024 |

The size of a case is that of its input, except `filters` (input plus encoded data), `images` (the
file, and a byte for each four declared pixels) and `writer` (host
document plus 64 bytes per mark, 16 per point, and the texts). Extra seed directories: `filters`
`SRC/TEST/fixtures-type3`, `SRC/TEST/images`; `images` the same two; `fonts` `SRC/TEST/fonts`, `SRC/TEST/fixtures-subst`; `repair` and
`writer` `SRC/TEST/fixtures-write`; `xfdf` `SRC/TEST/xfdf`; `parser` `SRC/TEST/corpus` when present; `worker`
none.

Recorded runs (task 29.16, 2026-12-24, MacBook M5 Max, 4 side by side, load 5 to 9 from other work), no
failure. The time limit ends a target of the long profile, so its iterations and hashes depend on the
speed of the machine; those of the smoke profile do not.

| Profile | Target | Iterations | Seed | Time | Bytes | Input hash | Known |
|---|---|---:|---|---:|---:|---|---:|
| smoke | `parser` | 2,000 | 20260101 | 6.9 s | 78.3 MB | `e8ce5c1005c6d503` | 0 |
| smoke | `content` | 500 | 20260101 | 2.4 s | 4.9 MB | `42c4d17651af12df` | 0 |
| smoke | `filters` | 2,000 | 20260101 | 1.2 s | 4.8 MB | `6ea86513a4e66eb4` | 0 |
| smoke | `fonts` | 2,000 | 20260101 | 0.2 s | 2.6 MB | `86154d773e64cef5` | 0 |
| smoke | `repair` | 2,000 | 20260101 | 5.1 s | 44.2 MB | `f9bad3ff746aca01` | 0 |
| smoke | `worker` | 2,000 | 20260101 | 0.2 s | 0.4 MB | `465feb86a4bac416` | 0 |
| smoke | `writer` | 500 | 20260101 | 64.9 s | 20.0 MB | `dccbd319938ee0c1` | 0 |
| smoke | `xfdf` | 2,000 | 20260101 | 0.2 s | 2.1 MB | `6bd66a1061a2b627` | 0 |
| long | `parser` | 1,561 | 20260128 | 240.2 s | 2,069.5 MB | `de7e063b88d1d6f9` | 0 |
| long | `content` | 57 | 20260128 | 46.8 s | 103.7 MB | `72f4610556d9581c` | 0 |
| long | `filters` | 855 | 20260128 | 45.1 s | 660.5 MB | `5f6055f0c478098c` | 0 |
| long | `fonts` | 455 | 20260128 | 45.3 s | 802.8 MB | `2138c4c973823cd2` | 0 |
| long | `repair` | 214 | 20260128 | 45.2 s | 396.4 MB | `2ddba666ce05ae3f` | 0 |
| long | `worker` | 205 | 20260128 | 45.3 s | 238.0 MB | `1c4f6d57cb941029` | 0 |
| long | `writer` | 19 | 20260128 | 51.8 s | 1.0 MB | `e082b1617460832a` | 0 |
| long | `xfdf` | 557 | 20260128 | 45.1 s | 964.6 MB | `5d8723e879b55b2f` | 0 |

Smoke in all: 70 s; long in all: 240 s. A second long run on throttled cores (`taskpolicy -b`, the reference
computation 3.6 times slower) had no failure either, with the same shares of the budgets.

That the profile finds what it was made for: on the commit before phase 29 (`6e7d043`), with today's
`parser` target, the seed above fails at iteration 4 (200,000 dictionary keys, 13.2), and the recipes
`path-lines`, `path-curves` and `path-rects` (13.1) and `dict-keys`, `dict-keys-content`,
`dict-keys-indirect` and `dict-keys-file` (13.2) each fail within their first three iterations.

### The image target (task 29.22)

`images` runs with small limits (2^22 pixels and 2^26 units of image work, about 0.7 s), so that a
hostile image spends its whole allowance quickly; the fixed part of the budget covers that. Recorded
runs (2026-12-24, the same machine, load 3 to 6), no failure on the tip:

| Profile | Iterations | Seed | Time | Bytes | Input hash |
|---|---:|---|---:|---:|---|
| smoke | 1,000 | 20260101 | 15.9 s | 5.1 MB | `35ca376fc35441dc` |
| long | 103 | 20260128 | 45.5 s | 65.6 MB | `a647706fddb56db4` |

Longer runs: 36,623 short cases with the seeds 101 to 103 and 1,122 long ones with 201 and 202, 300 s each,
no failure (while the budgets were still 4,000 ms and 6,000 µs/KiB; the memory figure of the table is from
these). The seven new hostile files change the inputs of the targets that draw from
`SRC/TEST/adversarial`, so their hashes in the table above hold for the commit of 29.16; all nine targets
passed both profiles with the new files.

What writing the target and its hostile files found, all in the bounds of our JBIG2 adapter and fixed with
them (`SRC/TEST/adversarial/README.md`, the `jbig2-*` files of 29.22): time quadratic in the number of kept segments (42 s for a file of 600 KB), and
code tables and passed-on symbols that were kept and not counted (4.7 GB from 331 KB, 2.1 GB from 4 KB).
The shapes are its recipes `jbig2-segments`, `jbig2-tables` and `jbig2-doubling`; at the small limits of
the target the old code stays within budget and ceiling, so the adversarial suite, at the default limits, is
what fails on it. The target itself fails when a region is not charged, when the page is not charged for a
fax, or when a decoder returns a byte too many (tried); it did not notice a fax whose rows, but not its codes,
were free.

It also showed that a JBIG2 region with arithmetic coding cost about 30 µs before its first pixel and was
charged 11 µs. Task 29.22a charges it in full: a page of five images of 440,000 such regions stops after
19.4 s, before 51.0 s.

## What to fuzz

All targets take one byte buffer, so libFuzzer's `LLVMFuzzerTestOneInput(data, size)` maps
onto them directly. In order of value:

| Target | Entry point | Notes |
|---|---|---|
| `fuzz_open` | `LeanPdf.Api.openBytes` (strict, then with repair) | xref, object streams, encryption dictionaries, repair scan |
| `fuzz_render` | `openBytes` + `Api.renderPage` on page 0 at zoom 1/4 | content streams, fonts, images, shading; the slowest, largest surface |
| `fuzz_text` | `openBytes` + `Api.pageText` on the first pages | text layout, ToUnicode / CMap chains |
| `fuzz_lex` | `Core.Lex.lexAll`, `parseObjectAt` | cheap, high exec/s; finds runtime issues fast |
| `fuzz_filters` | the `SRC/LEAN/CODE/LeanPdf/Core/Filter/` decoders (Flate, LZW, ASCII hex/85, RunLength, predictors) and the `Quarantine/` image decoders (CCITT, DCT, JPX, JBIG2) on raw bytes, with a 1-byte selector prefix | structure-free, very high exec/s |
| `fuzz_jpx` | `Quarantine.JPX.decode` with small `Limits`; width and height from the `SIZ` marker of the input, so that the size check passes | the pinned `jpeg2000` package: marker segments, tile-parts, packet headers, both wavelets. Seeds: the streams of `SRC/TEST/golden/jpx` and of the generated `jpx-*.pdf` |
| `fuzz_jbig2` | `Quarantine.JBIG2.decode` with small `Limits`; a 2-byte length prefix splits the input into globals and page data, width and height from the page information segment | the pinned `jbig2` package: the segment graph, symbol dictionaries, text, halftone and refinement regions; the class of CVE-2021-30860. Seeds: the generated `jbig2-*.pdf` |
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
for t in open render text lex filters jpx jbig2 xfdf; do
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
