# LeanPDF — the safety account

What LeanPDF does for safety, how that compares with other projects attacking the same
problem, and what would raise the degree of safety further. Status date: 2026-12-24. The exit
criteria of Phases 0–12, 17–22, 24, 25, 27 and 28 are ticked in
[progress.md](../../progress.md), on a mix of machine-checked proofs and measurements (it says
which is which). Phases 16, 23, 26, 29 and 30 are not ticked yet.
Companion documents: [comparison.md](comparison.md) (the full side-by-side tables against
other projects) and [safedocs-comparison.md](safedocs-comparison.md) (the SafeDocs/DaeDaLus
deep dive). Revised 2026-11-23 to incorporate corrections from an independent security
review of commit `1c7927a`. Revised 2026-12-14 (ledger Phase 22) after the spec review and the
reverse-Lamport review of commit `507d955`: every claim is reduced to what its theorem says, and
each gap is listed under "Close the stated proof gaps" (§5) with the statement that would close
it ([review-2-statements.md](review-2-statements.md)). Phase 19 updated the evidence for the
45 primary specs of that day and the three-library layout on 2026-12-15 (since 2026-12-27
[specs.csv](../../specs.csv) has 50: six are about the additional viewer on lean-gtk). Revised
2026-12-24 (task 29.26) for Phase 29: the work allowances, the decoders' limits, both viewers
opening and saving through the worker, and which claims are proven, enforced, measured or
contained. Revised 2026-12-28 (task 30.25) for Phase 30: what holds for the additional viewer on lean-gtk
([viewer-gtk.md](viewer-gtk.md)), a preview that is in no release yet.

**The builds.** Where this document says "the viewers" or "both viewers" it means the two that are released:

| Build | Systems | Window | Effects go through the reference monitor (§2.6) |
|---|---|---|---|
| Tk viewer, `viewer` | Linux, Windows (macOS from source) | Tcl/Tk behind our C shim | yes |
| macOS app, `LeanPdf.app` | macOS | Swift and AppKit, calling the core through a C API | **no**: Swift code, checked by scans and tests |
| Preview, `viewer-gtk` | Linux (X11), macOS, Windows | lean-gtk, written in Lean, over small C shims | yes |

All three use the same core (§2.2) and the same confined worker (§2.4).

Words used below. **Proven**: a Lean theorem states it, under the hypotheses named.
**Enforced**: a check in CI fails when it does not hold. **Measured** or **tested**: seen on the
inputs that were run, nothing more. **Contained**: a mechanism outside Lean (a process boundary, a
deadline, a memory fence) limits the damage when it fails.

## 1. The threat

A PDF reader executes a complex, attacker-chosen program: tokenizers, a cross-reference
graph, compression filters, font interpreters, a graphics language. Historical exploits
cover every layer: FORCEDENTRY entered iMessage through a JBIG2 decoder, Duqu through a
TrueType font parser, countless CVEs through Flate/JPEG/XFA parsing in C engines; crafted
xref cycles hang mainstream readers (Bogk & Schöpl 2014); decompression bombs exhaust
memory; shadow attacks exploit ambiguous incremental updates; JavaScript and launch actions
turn documents into droppers. The defender's problem is not one bug but a *class* of them.

## 2. What LeanPDF does

### 2.1 Remove the attack surface that cannot be made safe

No JavaScript, no AcroForm/XFA forms, no launch actions or `GoToR`, no embedded-file
execution, no multimedia/3D, no network access ([Plan.md](Plan.md) §1). Many historical
PDF exploit chains need one of these; that code does not exist here. The viewers link Tcl/Tk or
AppKit, which contain scripting and networking code of their own (§2.6).
The bib-lean integration (a loopback HTTP client) was removed on 2026-12-10 (task 17.10, out of
scope): the viewer opens no network connection. A web address the user confirms goes to the web
browser, another program, which connects itself (§2.6).

### 2.2 Prove the rest

The core in `SRC/LEAN/CODE/LeanPdf/Core/` is pure Lean 4. Its rules forbid `IO`, `partial`,
`unsafe`, panics and `sorry`. Each theorem below applies to the function named in the
evidence column. Where the viewers call a different function, §5 lists the missing proofs.

| Property | Status today | Key evidence |
|---|---|---|
| S1 memory safety | argued, not a theorem; the premises are **enforced** | an argument from Lean's type system and the core's rules (no `unsafe`, no FFI, no `partial`, no panics or `!` indexing), checked by the CI hygiene guard; axiom audit (`propext`/`Classical.choice`/`Quot.sound` only). The environment scan applies the same rules to code reached by strict modules in `jpeg2000` and `jbig2`. The compiler and the runtime are trusted ("What stands behind S1", below) |
| S2 totality on **any** input | **proven** | Lean checks termination of each definition. For the unbudgeted revision reader `loadChain`, the primary spec `loadChain_reads_bounded` replaces the old termination marker. Its counted copy returns the same result, parses at most `min(bytes.size, maxRevisions)` sections and lists distinct revision offsets on success. Totality says nothing about how long a call takes; that is S3. The M2 tests rejected xref `/Prev` cycles, cyclic `/Length`, self-containing object streams and `/Kids` cycles in < 0.01 ms. The cycle theorems (`loadChain_cycle_rejected`, `openDoc_cycle_error`, `walk_shared_error`) concern the unbudgeted readers. Tests exercise the viewer's budgeted readers (§5, proof gap 5). Since task 22.3, exhausting the total decode budget before detecting a cycle ends the open without repair. Lowering the revision or per-stream limit can still trigger repair (§5, proof gap 10). |
| S3 resource bounds | **proven** for what the theorems count, per operation; rejection of excess **tested**; time and memory **measured**, and **contained** in the viewers | Three classes of limit (tables below): twelve limits make the function that checks them return `Error.limitExceeded`; the two work allowances stop a page or tile, which is kept and marked incomplete; the others degrade with a warning, a skip, a clamp or a crop. The proved bounds are on returned bytes, model steps and budget debits: decode output (`decodeStreamB_size_le` for the budgeted decoder the viewer uses, `decodeStream_size_le` for the plain one), the Flate pass's steps (`flateDecodeW_steps_le`, about a counted copy of the decoder: it counts the Flate pass only, not the predictor pass after it, and does not show that the real decoder does no work the copy leaves uncounted, §5 proof gap 18), the chain reader's section parses (`loadChainCounted_calls_le`), a decode budget per operation (1 GiB by default) threaded through the open, the sum of the decoded content streams of one page under a fresh budget (`page_contents_within_budget`), operators per page (cut at the cap), the counted steps of a page or tile (`renderPageR_steps`, `renderRegion_steps`) and the charges for a page's images (`loadImages_work`). They do not bound the memory or time of a whole operation. That an input over a limit gives the error and never a truncated result is **tested**, not proved: the `bombs` suite checks 36 bomb streams and files (a few are controls that must decode) on every run under a 1 MiB limit, and under the default limits only when `LEANPDF_BOMBS_DEFAULT=1` is set (§5 proof gap 9). Each per-page API call starts a **fresh** budget, so repeated calls (concurrent renders, thumbnails) multiply it; since 12.3 the viewer's work in flight is reserved in one pool and a search shares one allowance, and the worker has OS memory/CPU fences; since 12.3b the live Tk photos have their own pool, Save and XFDF export reserve their output, a whole-page image is capped at 10 Mpx (since 16.12 larger pages are drawn as tiles of the visible band) and each worker request has one decode budget (§5 item 0c) |
| S4 no ambient authority | holds; **enforced** | the core's types contain no `IO`: the environment scan rejects `IO` and `ST` in the type and body of every strict constant, with one listed exception, `Api.openFile` |
| S5 unverified-code isolation | holds (no FFI image decoders) | All image decoders use pure Lean. `Quarantine/` contains the JPEG and CCITT fax decoders and the `JPX` and `JBIG2` adapters for the two pinned packages. The environment scan checks reachable code (§2.2). It cannot prove decoder correctness. Both viewers open, render, search and save PDFs in the confined worker (§2.4). The reach scan **enforces** that no release GUI code runs PDF code on a document, with the exceptions listed there. The GUI process is not sandboxed. |
| S6 unambiguity | **proven**, for a strict open and for lookups | one winner per object id across incremental updates, newest-revision-wins (`Spec.Unambiguous`, `resolveEntry_eq_some_iff`) — the *ambiguity* half of shadow attacks: it settles which revision we display; signatures and other viewers' precedence rules are out of scope. Proven for the reference lookup over the strict chain reader without the decode budget, not for the budgeted reader the viewer runs (§5, proof gap 5), not for a repaired file, and not at `Api.openBytes` (§5, proof gap 10). That the merged section holds every object number of every revision (merge completeness) is not proved (§5, proof gap 11) |
| S7 local, visible failure | holds, scoped | structured `Error` values; `repaired` flag; a fault found while a page is interpreted or rendered (e.g. a malformed content stream) fails that page only, but a strict parse failure in an object the open or the page-tree walk reads (a page-tree node, a page dictionary, its `/Resources`, `/MediaBox`, `/CropBox`, `/Rotate`) fails the whole file by design — e.g. a repeated key in page 2's resource dictionary (issue #45) |
| S8 never modify in place | holds | explicit save emits `bytes ++ update` to a new file (or atomic temp+rename after the user confirms); the original bytes are a prefix. The `library` route of `Save.route` is left over from bib-lean: no caller passes it since task 17.10, and it stays for the C API's numbering (`FfiMarks.route`) |
| C2/C3/C6 text & geometry | **proven**, scoped | coordinate round-trips, glyph provenance; C6 (`pageText_glyphs`, stated for page content with annotations off) ties extracted glyphs to the display items of extraction's own interpreter run; rendering is a separate run, which the theorem does not cover — a *provenance* theorem: invisible text (`Tr 3`, OCR layers) is kept by default (`includeInvisible`), so search and copy can surface text not visible on the page. The viewers' search and copy run with annotations on and over the text laid out from the glyphs as shown, where marked content with `/ActualText` is replaced by its text (by MuPDF-compatible design); both are outside the theorem (§5, proof gap 13) |
| C5 spec ↔ implementation | **proven**, the object parser under a condition | lexer (`next_eq`: every input, every position), object parser (`parseObj_ok_iff`, round-trip `parseObject_print`), interpreter kernel (`step_iff_exec`) each proven ≡ their denotational spec. The interpreter theorem is about the operator kernel, not the page runner around it (§5 proof gap 7). The object parser's equivalence needs the whole rest of the buffer to tokenize, so it does not cover an object in a file with binary stream data after it (§5 proof gap 6) |
| C7 conservative writes | **proven** for the core writers | `save_appends_only` covers the add-only writer `writeAnnots` used in tests. `save_edits_appends_only` covers `writeUpdate`, which a save calls through `Save.buildPlan` and `writeEdits`. Both leave the original bytes as a prefix, including the bytes of deleted notes (§4). A rewritten page is the page at the edited index and preserves every dictionary entry except `/Annots` (`writeUpdate_page_kept`). For untouched objects, `save_edits_preserve_untouched_objects` uses `c7Value'` and assumes the unbudgeted open reproduces the original file state. A fresh worker checks the result by reopening it before the viewer writes. The viewer appends the worker's update to the bytes it read itself, so the prefix does not depend on the worker. The proof does not extend to `Save.build` (§5, proof gap 12). |
| Raster faithfulness | tested, not proven (by design) | pixel differential vs MuPDF: 2,435/2,450 corpus pages within threshold (99.39%, M7) |

**The classes of limit** (`SRC/LEAN/CODE/LeanPdf/Core/Limits.lean`; S3 above). Twelve limits make the
function that checks them return `Error.limitExceeded` with the kind in brackets. What happens
next depends on the caller: an open fails, a page whose content is over a limit fails that page,
an image over a limit is drawn as a placeholder or skipped, and a font program over a font limit
is ignored (the font dictionary's own information is used).

| Limit (default) | Over the limit |
|---|---|
| `maxInputBytes` (1 GiB) | the open fails (`inputBytes`); `Api.openFile` reads at most one byte more |
| `maxDecodedStreamBytes` (256 MiB) | the decoder fails (`decodedStreamBytes`); not final for the open |
| `maxDecodedTotalBytes` (1 GiB) | the operation's decode budget fails (`decodedTotalBytes`); since task 22.3 a final error for the open (no repair). It also fixes the share of each object stream (below) |
| `maxImagePixels` (2²⁸) | the image decoder fails (`imagePixels`) |
| `maxObjectDepth` (256) | the object parser fails (`objectDepth`) |
| `maxObjects` (8,388,607) | the cross-reference or object-stream reader fails (`objects`) |
| `maxRevisions` (4096) | the chain reader fails (`revisions`); not final: the repair path runs |
| `maxFilters` (8) | the stream decoder fails (`filters`) |
| `maxFontGlyphs` (4096, Type 1), `maxCFFGlyphs` (65,535, CFF) | the font parser fails (`fontGlyphs`) |
| `maxFontSubrs` (32,768) | the font parser fails (`fontSubrs`) |
| `maxFontDicts` (256) | the CFF parser fails (`fontDicts`) |

Two **work allowances** (tasks 13.4b, 29.5, 29.21) stop the drawing of a page or tile. What was
painted is kept and marked incomplete (`renderPagePartial`, `complete = false`); the viewers show it
with a note, and `Api.renderPage` answers `limitExceeded .renderWork` instead:

| Limit (default) | What it bounds |
|---|---|
| `renderStepFactor` (128), `renderStepFloor` (2²⁰) | the counted drawing steps: `max 2²⁰ (128 · W · H)` for a page of `W × H` pixels; one fixed 2²⁸ for every tile (`Region.windowAllowance`) |
| `maxImageWork` (2³¹ units) | what all images of one page together are charged for decoding and conversion. A unit is about 10 ns on the Mac it was fitted on; that is measured, not proven |

The other limits never produce an error; they degrade:

| Limit (default) | Over the limit |
|---|---|
| `maxOpsPerPage` (10⁷) | the operator list is cut at the cap, with a warning and `truncated = true`; annotation appearances share what is left |
| `maxXObjectDepth` (32) | nesting deeper than this (forms, Type 3 glyphs, patterns, soft masks) is not entered; a skipped form `Do` counts a warning |
| `maxFormsPerPage` (100,000) | further form `Do`s are skipped with a warning |
| `maxGStateDepth` (256) | `q` is skipped with a warning (the stack's `push` returns `gstateDepth`, which the interpreter turns into the skip) |
| `maxRepairFailures` (256) | the repair scan stops parsing objects and only records their headers |
| `glyphFuel` (20,000), `fontFuel` (2²⁵) | the glyph (or every remaining CFF glyph) is rejected, its advance unknown; the font is kept |
| `curveSegCap` (512), `arcSegCap` (64) | a curve or pen outline is flattened more coarsely |
| `coordLimit` (2³⁰ subpixels) | device coordinates are clamped |
| `maxDashSteps` (100,000) | the path is stroked solid |
| `maxPageSide` (16384 px) | the rendered page is cropped to its top-left `maxPageSide × maxPageSide` pixels |
| `maxMarkedDepth` (256) | deeper marked content is only counted, and its `/ActualText` ignored |
| `maxOCGroups` (4096), `maxOCDepth` (32) | further optional content groups are ignored (their content stays visible); exhausted fuel means visible |

Four more fields (`clipCacheSize`, `maxFormCacheEntries`, `maxFormCacheBytes` and
`maxCachedObjStmBytes`, 64 MiB) size caches and are meant never to change a result. One use of the
last does: it is also the decode budget of the repair scan's object streams (`Repair.r6Budget`), so a
file that needs more is repaired without the members of the rest. An object stream too large for its
share of both the document's cache and a call's window is decoded twice by the first fetch from it
(`Doc.containerDec`). `LimitKind` also has `xobjectDepth`
and `opsPerPage`, which no function returns.

**Bounds that are not `Limits` fields.** They are constants of the format or of a decoder, so a caller
cannot change them:

| Bound | Over it |
|---|---|
| A number or keyword token of 255 bytes, a name of 255 bytes after its `#xx` escapes are decoded (`maxNumberLen`, `maxKeywordLen`, `maxNameLen`) | a lexer error, in the reference lexer too. Strings have no cap of their own |
| The share of one object stream: `maxDecodedTotalBytes / N` for a file with `N` of them; three quarters of the share is output, a 512th of it members (`Doc.shareLimits`) | the objects in it cannot be fetched in navigation, text, drawing and annotations; the writer still reads them |
| 4,096 annotations a page (`Annot.maxAnnots`) | readers look at the first 4,096; a save or an edit that would add one more is refused |
| One tile of 2²⁰ pixels (`Region.maxRegionPixels`) | the request is refused |
| All images of a page together 2²⁶ pixels after downscaling (`maxPageImagePixels`) | an image is decoded smaller, then drawn as a placeholder |
| JPEG: at most four sequential scans (`decodePlanes_scans`), 256 progressive ones (`maxScans`) and 2²⁷ blocks visited by them (`decodePlanes_visits`) | repeated sequential scans are not decoded; the progressive cases are `unsupported` |
| JPEG 2000: 2³¹ + 256 per file byte sample-passes (`passBase`, `passPerByte`), 2²⁶ units in unbounded integers (`exactWork`), 2²³ for the tile grid (`geometryWork`) | the image is refused |
| JBIG2: 2²⁹ + 12 units a pixel for one image (`JBIG2.imageWork`) | the image is refused |

A refused image is drawn as a placeholder, unless what stopped it is the page's `maxImageWork`; then
the page stops.

**How the core's rules are checked** (`SRC/TOOLS/check-hygiene.sh`, issue #43, task 18.5).
Under `SRC/LEAN`, the strict rules cover `CODE/LeanPdf/{Core,Quarantine}`,
`CODE/LeanPdf/{Repair,Api}.lean`, the worker protocol `CODE/LeanPdf/Shell/Worker/Protocol.lean`
(the GUI decodes with it what a compromised worker may send), all of `SPECS` and all of `PROOFS`.
The figures below are the guard's own output on 2026-12-24 (commit `0817635`).

* *Axiom audit* (`SRC/LEAN/TOOLS/axiom-audit.lean`, issue #43, task 18.3) checks the project
  modules under `LeanPdf`, `LeanPdfSpec`, `LeanPdfProof`, `MODELS`, `SPECS_FOR_HUMANS`
  and `SECONDARY_SPECS`, loading each executable root in its own environment. It checked 18,131 theorems and
  50,071 declarations in total against
  `propext`, `Classical.choice` and `Quot.sound`, recomputing each declaration's axioms from its
  proof terms. The audited theorem count is compared with the environment's own; planted
  fixtures (`SRC/LEAN/TOOLS/fixtures/axiom-audit/`, run by `SRC/TOOLS/fixtures/axiom-audit/run.sh`: an `axiom`, `sorry`, `native_decide`, an axiom in a
  dependency) must fail. `SRC/LEAN/TOOLS/axioms.lean` remains as pins for 2,072 named theorems. The audit cannot
  see code swapped in at run time (`@[implemented_by]`, `@[extern]`); the scans below do.
* *Source scan* (`SRC/TOOLS/hygiene.py scan`): regexes over the text with comments and strings
  blanked — `partial`, `unsafe`, `panic`/`panic!`, `ident!` and `xs[i]!`, `sorry`, `admit`,
  `axiom`, `@[extern]`, `implemented_by`, `native_decide`/`ofReduceBool`, `dbg_trace`,
  `debug.skipKernelTC`. It reads text only: a macro (defined in a non-strict module) that expands
  to any of these, or `xs[0]!` inside `s!"{…}"`, passes it.
* *Environment scan* (`SRC/LEAN/TOOLS/envscan.lean`): imports the built strict modules and checks every
  constant they define after elaboration, so macro output is seen. It rejects `partial` (an
  opaque constant with an `_unsafe_rec` twin), `unsafe` constants (a hand-made `f._unsafe_rec`
  included), `@[implemented_by]`, `@[extern]`, `axiom` declarations (incl. the one
  `native_decide` generates), any dependency on an axiom outside the three (followed
  transitively: `sorryAx` from `sorry`/`admit`, a user axiom), `IO`/`ST` in types or bodies
  (except `Api.openFile`), and direct references to `panic*`, the `dbg*` trace functions and any
  constant whose name ends in `!` (`getElem!`, `get!`, `head!`, …). Planted fixtures
  (`SRC/TOOLS/test-hygiene.sh`, `SRC/LEAN/TOOLS/hygiene-fixtures/`) — one per trick, plus the auditor's
  evasion file rebuilt — fail it; a clean fixture passes. It covers 152 modules with 19,358
  definitions and 14,702 theorems. The two `deriving Repr` instances of
  nested inductives that were `partial` were replaced by hand-written structural instances (task
  18.11), so the scan's list of allowed `partial` constants is empty (an entry that is no longer
  `partial` fails).
* *The pinned packages* (tasks 22.6, 30.27). The environment scan applies the strict rules to
  every constant that strict modules reach through code in `jpeg2000`, `jbig2` and `lean-gtk`.
  It rejects `partial`, `unsafe`, `@[extern]`, `@[implemented_by]`, panics and `IO`,
  and admits only the three standard axioms. The `envscan: dependency closure` line
  reports reached constants and modules for the current imports. The dependency
  exception list is empty.
  The environment scan counts a module as a dependency if it lies outside the project's
  prefixes (`projectPrefixes` in the scan) and the toolchain's library. The capability scan
  (`SRC/LEAN/TOOLS/capscan.lean`, §2.6) treats the packages like project code
  outside the interpreter. Any `@[extern]` counts as a capability, whatever its type.
  Initialisers and users of `unsafeIO` count as entry points. Tests plant violations
  in a fixture dependency. The environment scan rejects a `partial` definition and a
  pure-typed `@[extern]`. The capability scan rejects a pure-typed `@[extern]` and an
  initialiser that accesses the file system. These scans inspect elaborated constants
  reached through code. They leave out dependencies mentioned only in types or proofs.
  The toolchain and compiler remain trusted. Neither scan establishes what either
  decoder computes.
* *Replaced code.* Where a definition has a faster twin with a theorem `@[csimp] f = g`, the
  compiled program runs `g`. The dependency closure, the capability scan and the reach scan (§2.4)
  follow these replacements (task 29.13a). An `f` that a theorem counts steps of is therefore not
  always the code that runs (§5 proof gap 18).
* *What neither scan checks:* code that runs at **elaboration time** and leaves no constant
  (`#eval`, `run_cmd`, a custom elaborator or macro from a non-strict module); options a macro
  emits that change checking without a trace — `set_option debug.skipKernelTC` adds
  declarations the kernel never checked (the backstop is CI's `SRC/TOOLS/lean4lean-check.sh`,
  which re-type-checks the declarations of `LeanPdf.*`, `LeanPdfProof.*` and `LeanPdfGtkProof.*` with a second kernel); calls made
  indirectly — the run-time rules apply to **direct** references only, so a strict definition
  calling a non-strict project function, or a library function, that panics or traces passes
  (only axioms are followed transitively); constants outside the strict modules (the
  shell), which only the axiom audit, the capability scan and the reach scan cover; and constants of the
  pinned decoders that the strict modules do not reach through code.

**What stands behind S1.** Lean code outside `unsafe` cannot forge a pointer or free memory itself. An
access `a[i]` in the strict modules carries a proof that `i` is in range, and the compiled code then reads
without a check: the proof stands in for it. So S1 rests on the premises that the scans enforce, and on the
Lean compiler and runtime, which are trusted. Three things are worth knowing about that trust.

* *`withPtrEq`.* The clip cache compares two clip lists with Lean core's `withPtrEq`
  (`clipEq` in `Core/Raster/Clip.lean`, task 13.4c). Logically it is `decide (a = b)`
  (`clipEq_eq`). At run time it compares pointers first, through an `@[implemented_by]` inside Lean
  core. The scans do not report it, because they trust the toolchain's code. A search of the strict
  modules for such primitives finds no other use. Plain `decide` would be the alternative, slower because
  it walks the cells that two clips share; that choice is still open (ledger, Blocked 2026-12-23).
* *The assertions build* (`SRC/TOOLS/asserts.sh`, tasks 29.14 and 29.14a). Release builds compile
  out the runtime's bounds assertions. This build keeps them in the C generated for this package and
  both decoders and adds the ones `lean.h` lacks for writes. The suites, the fuzzer, the hostile files
  and a part of the corpus run on it. On macOS and in CI on Linux and
  Windows no assertion failed (Windows: first on `f488e5e`). Not covered: Lean's prebuilt runtime and libraries,
  accesses made through a closure, and string reads at a proved position.
* *Our C* (the Tk shim, the worker's confinement, the macOS C API) runs under AddressSanitizer and
  UndefinedBehaviorSanitizer on Linux and macOS ([sanitizers.md](sanitizers.md)). They do not see
  Lean's heap. It is built with stack canaries and `_FORTIFY_SOURCE=2` (on Windows since 2026-12-24,
  where the CI job `windows` passes with them). A failed assertion in it ends the process and does not read stdin, which
  in the worker is the pipe with the document's bytes (`leanpdf_assert.h`).

**S3: what is proven, measured and contained.**

* *Proven*, relative to `Limits`: the bounds named in the table. For drawing, a page or tile that is
  **returned as complete** counted at most its allowance, whatever it draws (`renderPageR_steps`,
  `renderRegion_steps`). One that was **stopped** counted at most the allowance plus one inner unit;
  that is proved only for a drawing list of plain paths and images (`windowItems_steps_le`,
  `renderItemsCountedAt_steps_le_limit`; the unit is a hypothesis, at least the cost of the largest
  single path, clip or image). Shadings are painted to their end; patterns and Type 3 glyphs stop inside
  the item, which is tested. For images, the charges of a page add up to at most `maxImageWork`
  (`loadImages_work`, `loadInlineFrom_work`), and the fax, JPEG 2000 and JBIG2 decoders never report
  more than they were given (`decode_le` of each). Not proven: that a charge covers the work done.
  JPEG in particular is charged from its header and the size of its data, before it is decoded. The
  JPEG 2000 and JBIG2 limits change no pixel: an image they let through is the one the pinned decoder returns (`native_eq`,
  `decodeStructure_eq`). Bytes held: the cache of decoded object streams (`Doc.objs_held_le`), the
  same with one call's window (`Doc.withWindow_held_le`), a stroke's outline
  (`strokeDPathC_held_le`).
* *Measured.* A counted step can still copy an array or build a large number, so time and memory are
  tested on the compiled code. The **scaling suite** (`SRC/LEAN/TEST/Tests/Scaling.lean`, 146 probes)
  times accumulating structures at `n` and `2n` and fails when the second takes over three times as
  long; it cannot see a constant factor, nor a structure without a probe. **One super-linear case is known and open**:
  a lookup in a name tree passes over every leaf before its own, so a tree of very many small leaves costs links ×
  leaves (16,384 links and leaves of one name, 5.6 MB: 39 s). The viewers end it at the worker's deadline; the
  inspector and the API do not. The long and hostile files of
  `SRC/TEST/adversarial/` have time budgets, per stage in the library and per view in the inspector (`SRC/TOOLS/inspect-budgets.py`, in CI on Linux). The **fuzzer** holds every call on inputs up to 4 MiB to a budget linear in the input
  ([oss-fuzz.md](oss-fuzz.md)). No page of the 2,450-page corpus reaches either allowance; the heaviest
  page has 2.13 times the room it needs at 72 dpi. The corpus holds papers and reports, no maps or CAD
  drawings, so a legitimate heavy page may be drawn partly
  ([render-work-calibration.md](render-work-calibration.md)).
* *What a hostile file can still cost* inside the default limits, on the Mac of the calibration: up to about
  24 s for the images of one page (more on a slower machine), and up to about 10 s and 2.6 GB for one
  tile of long stroked text.
* *Contained.* In the viewers every document request runs in the worker, under a 20 s deadline, a CPU limit
  and a memory ceiling (§2.4). The library and the inspector have none of these: a caller has the theorems
  and the measurements.

### 2.3 Architecture that keeps the proofs meaningful

* **Typed boundaries**: once xref resolution produces an object, downstream layers receive
  Lean structures and object numbers, not raw byte offsets, so they do not resolve the
  cross-reference data again.
* **Every recursion has a termination measure**: `/Prev` chains, object streams, page tree, form
  XObjects, Type 3 glyphs, patterns, CMap chains — visited sets or proven fuel (§5.2).
* **Repair is quarantined**: the lenient path (proven total and bounded) runs only when the
  strict parser fails with an error that is not final, and its output must pass the strict path's
  check of the document root (`Open.validate`), flagged `repaired := true`.
* **The shell does not parse PDFs**: Tk UI code makes no parsing
  decisions (§2.4 says what the GUI processes still read); its Tk-free logic modules carry `#guard`s
  and theorems (e.g. the proven injection-free `Tcl.quote`, so no document data is ever spliced into script text; an
  external address is displayed as proven-printable ASCII and goes to the web browser only after
  the user confirms it, §2.6). Every constant
  Tcl script and command the viewer defines passes the reference monitor's Tcl check (no
  `socket`, `open`, `exec`, `file` or `send` as a Tcl word: `#guard`s in `Menu`/`Viewer`,
  task 17.6), and as a belt the Tk shim deletes `exec`, `socket` and `send` right after Tk
  starts. `open` and `file` stay, because Tk's own file dialog uses them.
* **The write path is held to the same bar**: the annotation writer is a core function with
  C7 (the theorems are about the writer `writeUpdate`, not about `Save.build`, which calls it;
  §5 proof gap 12); encrypted files are annotated with the document's own handler; a fresh worker
  strictly re-parses the result before a byte reaches disk. The writer refuses a repaired
  document (rule W1, `planUpdate`), so Save never writes into a file that opened only through
  repair. The macOS app's marks belong to the document it opened (`leanpdf_marks_create_doc`), with
  repair allowed unless the open asked for strict mode; marks on a repaired document can be edited but
  not saved.
  Since task 22.2 Save supersedes only notes: an `/Annots` entry is taken as one of ours only
  when its `/Type` is absent or `/Annot`, a highlight's `/Popup` only when it names a popup
  annotation, the writer refuses to supersede an object the newest trailer names (`/Root`,
  `/Info`, `/Encrypt`), and the strictly reopened page list must equal the original's
  (`Save.pageCheck`; suite `save-roles`). **Limit**: a crafted file can give one object without
  `/Type` two roles — a note of ours that is also, say, the catalog's `/AcroForm` dictionary —
  and an edit of the note supersedes it in its other role too. Only a scan of every reference
  in the document would see the second role; the original revision stays intact as the file's
  prefix ([viewer.md](viewer.md), "Saving marks into the PDF").

### 2.4 The confined document worker (tasks 12.2a, 12.2b, 29.7–29.13)

The `worker` executable (`SRC/LEAN/CODE/LeanPdf/Shell/Worker/`) receives a document as **bytes** over
stdin and answers over stdout: the document's facts, pages and tiles, text, outline, links, attachments,
previews, the update of a save and the check of a saved file; the client starts it
with an empty environment and `/` as working directory, and can kill it at any time. Since
12.2b it confines itself before it reads its first request (`Sandbox.prepare`,
`SRC/NATIVE/c/worker_sandbox.c`):

1. **Environment**: a non-empty environment makes it refuse to serve (exit 3). The client
   passes none (`inheritEnv := false`), so a credential in the GUI's environment does not reach
   the process that parses untrusted bytes. What it needs comes as command-line flags, among them the
   path of the home folder (`--home=`, to find the user's fonts) and the folders of
   `LEANPDF_FONT_DIR`.
2. **Fonts first**: the substitute fonts are read from the system's and the user's font
   directories and those of `LEANPDF_FONT_DIR`, every file in full, *before* confinement (measured: worker startup 7.8 → 13.0 ms median
   on an M-series Mac, i.e. ~5 ms for 14 faces plus the sandbox; the first `openDoc` no longer
   reads them). Parsing them stays lazy and pure.
3. **Sandbox**, irreversible, before any request:
   * **macOS**: `sandbox_init` with the SBPL profile `(version 1) (deny default)` — nothing
     is allowed: no file read or write (not even of the font files already read), no
     directory listing, no network, no process exec/fork, no Mach/XPC lookup, no POSIX IPC,
     no IOKit, no sysctl. Reading and writing the descriptors it already holds
     (stdin/stdout/stderr), allocating memory and starting threads are not sandbox
     operations and keep working. `sandbox_init` is deprecated API but works on macOS 26
     (Chromium's renderer sandbox uses the same mechanism).
   * **Linux** (run on Linux CI by the `worker-confinement` suite of `lake exe tests`, and by
     `SRC/TOOLS/worker-confinement-test.sh` on Linux arm64): `PR_SET_NO_NEW_PRIVS`
     and a seccomp-bpf allowlist applied to every thread (`SECCOMP_FILTER_FLAG_TSYNC`):
     read/write/readv/writev/close/lseek/fstat on existing descriptors, memory
     (mmap/munmap/mremap/mprotect/madvise/brk), threads (futex, `clone` only with
     `CLONE_THREAD`, `clone3` → ENOSYS so glibc falls back), signals to itself only,
     `prlimit64` (self only: pid argument 0, any other pid fails with EPERM — task 18.1,
     issue #41; the CPU fence re-arms through it), clocks/sleep/getrandom, exit. Everything else — `open`/`openat`/`openat2`, `socket`,
     `connect`, `execve`, `fork`, `ptrace`, `kill`, `ioctl`, `pipe` … — fails with EPERM;
     a foreign architecture or an x32 call kills the process. `newfstatat`/`statx` are
     allowed because glibc implements `fstat` with them, so a compromised worker can learn a
     path's *metadata* (existence, size, times), never its contents. Landlock and `bwrap`
     are not used: seccomp already removes every call that opens a path, and Landlock
     cannot be applied to the runtime's existing threads. Before the filter (task 12.c1) the
     worker sets `RLIMIT_CORE` to 0 and `PR_SET_DUMPABLE` to 0 — no core dump, and no
     `ptrace` attach or `/proc/<pid>/mem` read by other processes of the same user — and
     installs `SIGXCPU`/`SIGABRT` handlers that write one line to stderr and re-raise the
     signal with its default action.
   * **Resource fences** (task 12.3; Linux redone in 12.c1), installed before the sandbox:
     a **watchdog thread** reads the process's private resident memory every 10 ms and ends
     it (exit 6, one stderr line) above the ceiling — macOS `phys_footprint` (`task_info`),
     Linux resident − shared pages of `/proc/self/statm`, read through a descriptor opened
     before confinement (`lseek` + `read`; it shows the worker its own memory counters and
     nothing else). Linux adds a kernel backstop relative to the mappings at startup:
     `RLIMIT_DATA` = startup + 2 × ceiling, `RLIMIT_AS` = startup + 4 × ceiling. Absolute
     limits (12.3's `RLIMIT_DATA` = ceiling, `RLIMIT_AS` = 2 × ceiling) broke the worker on
     Linux CI: the Lean runtime's allocator (mimalloc 3, eager commit on overcommit systems)
     maps 1 GiB arenas read-write up front, so every later mapping failed (the probe child
     aborted, a 2048 MiB worker died on a 124 MB render). The watchdog measures pages
     actually used; its overshoot is what the worker can touch in 10 ms, and a compromised
     worker could stop it — the client's 20 s deadline kill does not depend on the worker.
     **Task threads on Linux** (30.51): each thread of the Lean runtime maps a stack of 1 GiB
     read-write, which counts against both limits. The worker therefore starts the threads for
     its decoders' tasks itself, at most 4 (or one per processor, if fewer), before the mappings
     are counted, and starts none later. With 4 threads and the ceiling of 2048 MiB `RLIMIT_DATA`
     is 7174 + 4096 = 11270 MiB (before: 3077 + 4096 = 7173) and `RLIMIT_AS` 7574 + 8192 = 15766 MiB
     (before: 3222 + 8192 = 11414). What the worker may map after its start is unchanged. Before,
     the fourth such thread did not fit, and the worker aborted on ordinary JPEG 2000 images.
     **CPU**: `RLIMIT_CPU`, re-armed before every request to the time used so far + the
     per-request seconds + 1; crossing it sends `SIGXCPU`. On Linux the worker is
     non-dumpable for this reason too: with a pipe `core_pattern` (apport, systemd-coredump)
     the kernel streamed the dying worker's reserved arenas to the helper and the fenced
     request "timed out" at 20 s instead of ending at ~2 s (CI run 45303741160).
   * **Diagnostics** (12.c1): a confined worker writes one stderr line naming its
     confinement and fences; a failed startup step, the watchdog, `SIGXCPU` and `SIGABRT`
     each write one line too. The client discards stderr; the probe and the `worker` suite's
     fence checks print it.
   * **Anything else** (another OS, a Linux build without the kernel headers or on an
     architecture other than x86-64/arm64): confinement fails.
4. **No unconfined fallback**: if any step fails the worker exits (3: environment, 4:
   sandbox) without reading a request. There is **no debug escape** in `worker` — no flag
   and no environment variable (the environment is empty anyway). The unconfined *control*
   mode exists only in the separate test executable `worker-probe`.

**Evidence** (`SRC/TOOLS/worker-confinement-test.sh`, suite `worker-confinement`): a probe
child started exactly as the client starts the worker is denied reading `/etc/hosts`,
re-reading a font file it read at startup, creating a file in `/tmp`, listing `/`,
connecting to a listening socket on 127.0.0.1, seeing the parent's `LEANPDF_PROBE_TOKEN`
and spawning `/bin/echo`, while a thread and a render still work; an unconfined control
child is allowed all of these, so the probes detect access. The `worker` suite renders
byte-equal to in-process rendering through the confined worker.

**What is not confined, or not yet**:
* Font files on disk are parsed after confinement but were *read* before it: a malicious
  file planted in one of these directories is still parsed — by our font code, in
  the confined process.
* The confined worker can still burn CPU and memory up to the core's limits, write
  anything to its stdout (the client caps and decodes every frame) and to stderr; the
  client's deadline kill is the bound on time.
* Descriptors inherited from the parent stay usable; the client passes only
  stdin/stdout/stderr.
* The GUI process itself (Tk, AppKit or lean-gtk, the C under it, clipboard, file writes) is not
  sandboxed in any build (item 7 below; the macOS app is signed ad hoc with no entitlements, so no App
  Sandbox either). What it still does with untrusted bytes is listed next. When the worker stops, the
  viewer shows its mapped exit reason.
* On macOS the memory ceiling is the worker's own watchdog thread and nothing else, because the kernel
  refuses the memory `rlimit`s there. A compromised worker could stop that thread.
* Running the worker inside an already sandboxed app (e.g. a future App-Sandboxed macOS
  shell) may make `sandbox_init` fail; the worker then refuses to serve (task 11.x decides).

**What the GUI processes do with a document** (Phase 29, tasks 29.9–29.13). Opening, rendering, text,
links, attachments, previews, the update of a save and its check all run in the worker, in the Tk viewer and
in the macOS app. There is no fallback in a release build: without a worker, or with one that cannot
confine itself, the viewer opens nothing and says why. Opening and saving have a 20 s deadline for each
step, after which nothing on disk has changed; tests stall the worker at these steps on Linux and macOS, and in CI
on Windows. What stays in the GUI process:

* the capped read of the file and the bytes it read, which it sends to the worker;
* decoding the worker's answers (`Protocol.lean`: strict rules, with proven round trips and frame
  bounds). The worker may be compromised, so an answer is untrusted data; sizes, page numbers and link
  strings are checked again;
* `bytes ++ update` for a save or a preview, the comparison with the file on disk, and the atomic write;
* **XFDF files**, which the user picks for import and export: both GUI processes parse them, under the
  limits of `Xfdf.Limits`, outside any sandbox;
* in the Tk viewer, the system's font files and those in `LEANPDF_FONT_DIR`, only when
  `LEANPDF_SUBST_FONTS=report` asks for the font report. A document's fonts are never read there.

*Enforced:* the **reach scan** (`envscan.lean --reach`, run by `SRC/TOOLS/check-hygiene.sh`) follows the
compiled code from the release Tk viewer's `main` and from the exports of the macOS C API, and fails on a path to
the PDF parsers, the interpreter, the renderers, the writer or an image decoder. XFDF and the font report are
its only exceptions. Two exports that only C tests call are left out; CI checks that the linked app does not
contain them. The claim is that **no PDF code runs on a document** in these processes. It is not that the
binaries hold no PDF code: constants computed when the program starts, whatever it opens, use parser
and interpreter code on fixed inputs of ours. The scan follows Lean code; Swift, C, Tcl/Tk and Lean's
runtime are outside it.

Three programs are different on purpose. `viewer-dev`, a development build that is never shipped, works in its
own process when there is no worker, and says so in its status line. `viewer-test` holds the smoke hooks.
The inspector (`inspect`) is a command-line tool that parses and renders in its own process, without a
sandbox and without a deadline.

**The preview on lean-gtk** (`viewer-gtk`, the same on Linux, macOS and Windows) uses the same worker with the same limits, the
same client for its answers and the same 20 s deadlines. It ends at the start when it has no worker, and opens nothing when the worker cannot
confine itself. Its test cases kill and stall the worker, and CI runs them on all three systems (`gui.work.*`,
`gui.open.stall`, `gui.save.stall`). What its GUI process does with untrusted bytes is the list above for the Tk viewer, with two differences:

* **Fonts.** At every start, not only for the font report, lean-gtk parses up to eight font files in the GUI process, for the window's own
  text. They come from the system's folders and from `LEANPDF_FONT_DIR`, never from a document.
* **Text of the document** in titles, outline and file names is laid out and drawn by lean-gtk, in Lean, and not by Tcl/Tk or AppKit.

*Enforced (since task 30.58):* the reach scan also starts from the `main` of this viewer on each of the three systems. Its exceptions are those of the
Tk viewer and lean-gtk itself, which imports nothing of ours; the scan goes on through it.

### Windows confinement

Phase 20 (ledger Decisions 2026-12-15 (20.1)(a) and (20.4)). Everything in this section was
built and checked on GitHub's Windows runner (Windows Server, x86_64), and verified on one
Windows machine (Phase 21, [windows-verification.md](windows-verification.md)): Windows 11 Pro
Insider Preview build 26300, **ARM64**, a QEMU virtual machine with UAC off, the x86_64 build
under emulation, on 2026-12-15. There the probes pass (commit `9194a75`), Process Explorer shows
the inner worker at Integrity AppContainer in a job limited to one active process, and a worker
killed from outside is reported with its mapped stop reason and replaced (commit `78a6133`). Native x86_64 Windows is covered
by the CI runner only. On both, the parent was an elevated administrator (the runner's user; UAC
off on the machine); the AppContainer does not depend on the parent's rights.

**Two stages, which inverts the self-confinement of Linux and macOS.** A Windows process cannot
put itself into an AppContainer after it has started, and Lean's `IO.Process.spawn` cannot pass
a token, a job object or AppContainer capabilities. So the client starts `worker.exe` exactly as
on the other platforms (pipes, empty environment), and that first process, **stage 1**, checks
the empty environment (exit 3 otherwise), never reads stdin and never touches document bytes:
it starts a second copy of itself, **stage 2**, inside the confinement below, waits for it and
passes on its exit code. Stage 2 checks its own confinement before it reads a request — that it
is in an AppContainer with zero capabilities, inside a job with the limits below — removes its
token privileges, and **exits 4 if any check fails**, the same contract as elsewhere. The
mechanism line it reports on the runner starts `Windows AppContainer LeanPDF.Worker (…,
0 capabilities, low integrity, …) + job object (1 active process, kill on close, …)`.

**The confinement.** Stage 2 runs in the AppContainer `LeanPDF.Worker` with **zero
capabilities** (low integrity), inside a job object that stage 1 alone holds: kill on close (so
killing stage 1 kills stage 2), **one active process**, die on unhandled exception, every UI
restriction (desktop, handles, clipboard, global atoms, system parameters, display settings,
exit Windows) and a commit limit. Child processes are restricted and dynamic code is
prohibited. Stage 2 receives only `LOCALAPPDATA` (AppContainer creation fails without it; the
system adds `TEMP`/`TMP`) and deletes every variable before it serves.

* **What it blocks:** the user's files (every file and registry key that does not grant
  `ALL APPLICATION PACKAGES`); the network (no network capability); starting new processes
  (`cmd.exe` is denied); opening other processes (the parent is denied); the desktop and the
  clipboard (the job's UI limits).
* **What it does not block:** files that grant `ALL APPLICATION PACKAGES` read access, such as
  `C:\Windows`, `System32` and `Program Files`, are readable from an AppContainer by design;
  the kernel's and win32k's system-call surface (Windows has no seccomp analogue); and stage 1,
  which runs unconfined but reads no document bytes.
* **Fences.** Memory: a watchdog thread in stage 2 exits with **6** when the process's private
  bytes pass the limit; the job's commit limit (stage 1's commit at start + 2 × the limit) is
  the kernel backstop behind it. CPU: a watchdog exits with **7** when a request passes its
  CPU-time limit (the job's own time limit cannot be re-armed per request from inside stage 2).
  The client's 20 s deadline, which kills the worker, stays the outer fence.
* **Footprint.** Stage 1 creates an AppContainer profile (`CreateProcessW` fails with only the
  derived SID): a per-user registry mapping and the folder
  `%LOCALAPPDATA%\Packages\leanpdf.worker`.
* **Measured oddities.** Reading an OS file (`hosts`) from stage 2 is **denied**, not only
  contained (the removed `SeChangeNotifyPrivilege` is suspected, untested). `socket()` fails with
  WSA error 10106 before any connect, so the probes do not exercise the AppContainer's own
  network isolation; the cause is unexplained.
* **Windows on ARM: weaker, and the viewer says so** (ledger Decisions 2026-12-15 (21.5b),
  the human's choice). LeanPDF ships only an x86_64 build, which Windows on ARM runs under
  emulation. Two things differ there, and only when Windows reports x64 code on an ARM64
  machine (`IsWow64Process2`'s native machine plus `GetProcessInformation
  (ProcessMachineTypeInfo)`; neither alone can tell):
  * Windows adds `PROCESSOR_ARCHITECTURE=AMD64` to every emulated process, whatever the parent
    passed (measured: a client's `ARM64` or `amd64` comes out as `AMD64`). Stage 1 does not count
    that one entry, exactly that name and value, at most once. Any other entry still makes it
    exit 3. The entry cannot carry anything from the client, because Windows overwrites it.
  * **Dynamic code is allowed in stage 2.** The emulator translates x64 code at run time, and
    with the mitigation on, stage 2 dies at once (status 0xC0000604). Everything else above holds
    under emulation, measured with the confinement probe on Windows 11 ARM64 (build 26300). The
    cost is that a memory-safety bug in the worker's native code (such as the Lean runtime) is easier
    to exploit, because injected code can be made executable. The worker stays confined as
    above.
  * **The memory backstop is 64 MiB higher.** The emulator makes stage 2 start about 16 MiB
    larger than stage 1, whose commit the job's limit is based on. Without the margin a large
    allocation reaches that limit before the watchdog sees it, and the worker dies with "out of
    memory" (exit 1), not with the memory fence's status 6. The watchdog's own limit is unchanged.
  Stage 2's mechanism line then says `dynamic code allowed (x64 emulation on an ARM64 machine)`
  and names the accepted entry. The viewer shows a warning at startup that lists what still
  holds and what is off, and keeps a note in its status line. On native x86_64 Windows stage 2
  requires the mitigation (it exits 4 without it), and the test suite fails on a GitHub x64
  runner that reports emulation.
* **Probes on a machine** (2026-12-15, commit 9194a75, Windows 11 Pro Insider build 26300, ARM64 VM,
  x64 emulation; ledger row 21.3a): `SRC/TOOLS/worker-confinement-test.sh --no-build` printed
  `worker-confinement-test: PASS` (exit 0). The pre-rename [Windows verification record](windows-verification.md)
  reports zero capabilities, low integrity, a job object and the message
  `dynamic code allowed (x64 emulation on an ARM64 machine)`.

### 2.5 Evidence beyond the proofs

Proofs show we meet *our* spec; testing ties the spec to the world (Plan.md §7): differential
testing against qpdf (71,854/71,854 objects, 2,450/2,450 pages agree), MuPDF and pdftotext
(text similarity 0.9949; 5.7 M glyph positions within tolerance), pixel diffs, continuous
fuzzing of nine targets (parser, content, filters, fonts, images, repair, XFDF, worker protocol,
writer; no panics, as the totality proofs predict), the adversarial suite (Bogk cycles,
bombs, hostile names, image decoders), the scaling suite (§2.2), a corpus dashboard where regressions
block merge, and CI that scans the core for forbidden constructs and audits axioms on every build.
The corpus figures were measured on 81 files in November 2026. During Phase 29 the corpus' page, text
and raster outputs were compared several times with those of earlier commits and were equal (ledger, Log).
All hostile inputs are generated by us, not collected from attacks.
For the unverified layers (C shims, Swift, the linked runtime, the bundle) CI runs
`SRC/TOOLS/capability-scan.py` (tasks 17.7, 30.24): our objects and call sites in the built `viewer`,
`worker`, `LeanPdf.app` and the lean-gtk viewers may reference no camera, microphone or network API (the lean-gtk
viewer's socket to the display excepted), no library or framework for capture, sound or the web may be linked, and no plist may carry a
camera/microphone usage key or a device/network entitlement. On Windows, where the Tk viewer has been scanned only since
30.24, our objects may also start programs, load libraries, make COM objects and use the registry only as a short list in
the script allows. Lean's runtime, which is in every program, can do all of this; the scan attributes it and does not refuse it.

### 2.6 Capability guarantees: camera, microphone, network, files (Phase 17)

The shipped Lean executables (`viewer`, `worker`, `inspect`) and the preview `viewer-gtk` on its three systems are written over an effect
type whose values are data. `LeanPdf.Shell.Effect` defines `Capability`, the operation
signature `Op` (one constructor per primitive the programs may perform), the deep monad
`App`, and a pure **reference monitor** `Policy.check`. Each executable's `main` is
`Run.run backend cfg program`. The interpreter `LeanPdf.Shell.Run` matches on `Op`, runs
`Policy.check` before every operation, and maps each allowed operation to one `IO`
primitive. The model semantics `App.Reach` applies the same check, so the theorems below
hold **for every `App` program**, whatever the event order or Tk callback nesting, and
therefore for ours. Each claim is labelled with the level at which it holds. A row that names no build holds for each of
these programs. The macOS app `LeanPdf.app` is not one of them: only the rows that name it speak about it.

| Claim | Level | Where |
|---|---|---|
| No operation is labelled as a camera, microphone or network operation: `Capability` has `.camera`, `.microphone` and `.network`, and the label table `Op.cap` maps no `Op` to them. This is a marker of the design, not a proof about behaviour: the labels are written by hand, and neither the monitor nor the interpreter reads them. What each operation does rests on the hand-reviewed interpreter and the two scans below; for the `tcl` and `tclScript` operations (labelled `ui`) it rests on the Tcl word check and the deletion of Tcl's `socket` | **Proven** (labels only); behaviour: reviewed + CI-enforced | `no_camera`, `no_microphone`, `no_network` (`∀ o : Op α, o.cap ≠ …`) and the trace forms `no_*_trace` |
| Every file operation in every reachable trace is justified by an earlier grant. A read needs a grant minted by the open or save dialog, a file dropped on the window (read-only), a file that macOS hands to the lean-gtk viewer because the user opened it with the app (read-only), a confirmation or a command-line grant, or is a startup-font read before startup ends. A write needs a writable grant (save dialog, overwrite confirmation, inspector output) or names a file directly inside an inspector output folder. A metadata query names a granted path, a resolved name returned earlier, or the folder of one. A command-line grant names only a command-line argument (or the part after `=` in one) or a value an earlier `getEnv` of an inspector output variable returned, and only the inspector's monitor configuration allows a writable one. A folder is listed only while a file chooser is open in the lean-gtk viewer's window, and only a folder which that chooser knows or one above; the X authority file is read only before startup ends. **In the lean-gtk viewer a grant can rest on that program's own report**, see the next row | **Proven** | `fs_ops_user_justified`, `cliGrant_named` |
| Who says "the user chose this file". In the Tk viewer the interpreter does, from the answer of Tk's dialog or the shim's drop: no program under the Tk configuration can report a choice itself. The lean-gtk viewer draws its own file chooser on Linux and its own questions everywhere, so there the program that the monitor watches reports the choice. The monitor checks that the answer was on offer: the open chooser listed this file, the save chooser listed its folder, the file to overwrite was granted before. It does not check that a person gave the answer. **For a file dropped on that viewer's window on Linux nothing proves the report**; the monitor checks only that a display is connected and the path is absolute. On macOS and Windows the interpreter reports its panels and drops, from the answers of lean-gtk's shims, and on macOS also the files opened with it in the Finder or the Dock. **For these it is trusted that macOS sends a file only when the user, or a program of the user, asks for it**: any program of the user can do so, as `open -a` does, and the viewer then opens the file as if the user had | **Proven**: that the other programs cannot report, and what the monitor checks. **Not proven**: that a report is true | `tk_no_display_op`; `Monitor.mayAnswer` in `Policy.rule`; design note [§5.4](gtk-shell-design.md) |
| There is no delete: the only file operations are read, write, create-folder, query, the startup font read and, for the lean-gtk viewer alone, the folder listing of its file chooser and the startup read of the X authority file. An atomic save's temp file is created, renamed and cleaned up inside the one write primitive | **Proven** | `fs_ops_covered` |
| The files-touched list is complete. The monitor's log equals the trace's file projection (operations are logged when issued, so failed attempts appear), and the Tk panel's rows are formatted from that log; that Tk displays them is shell code. For the panel of the lean-gtk viewer see its own table below | **Proven** (log, row formatting) | `filesTouched_eq_fsOps`, `filesTouched_log_unchanged`, `Menu.panel_eq_fsOps` |
| Tk viewer: no Tcl command the Lean side emits contains `socket`, `open`, `exec`, `file` or `send` as a word, and none uses a numeric escape to spell one. Every constant script the viewer defines passes this check by `#guard` | **Proven** (stream); `#guard` (scripts) | `tclStream_safe`, `tcl_words_checked`; `Menu.scriptPasses` |
| The worker's serve loop, for every input, issues only stdin/stdout/stderr, clock and lifecycle operations. Before confinement it reads fonts, applies its fences and confines itself | **Proven** | `worker_ops_stdio_only`, `Startup.worker_program_ops` |
| The shipped executables `viewer`, `worker` and `inspect` can start two things: our own worker binary, whose path is fixed by the interpreter and not taken as an argument, and, only for a web address the user confirmed (next row), the system's opener: `/usr/bin/open` on macOS, the first `xdg-open` in the absolute folders of `PATH` on Linux, `ShellExecuteW` on Windows. The opener gets the address as one argument, without a shell. (The macOS C API is different: `leanpdf_lean_doc_open_bytes`/`_open_file` start the worker at the path the C caller passes, or `worker` beside the running executable when it is empty, and `leanpdf_marks_lean_save_build` starts a second one from the same place to check a save; no other export may spawn, see the row on `LeanPdfFfi`) | **Proven** (no other `Op` starts a process) + interpreter | `Op.workerSpawn`, `Op.openUri`; `Run.lean`, `Run/Opener.lean` and `Run/Tk.lean` (`systemOpener`) |
| The Tk viewer hands an address to the web browser only when the External link dialog for exactly that address was answered Open in Browser earlier in the run. Each such answer allows at most one opening. The address starts with `http://` or `https://` (any case) and holds only visible ASCII characters. The answer is the model's record, not proof that a person clicked. That the dialog shows the address and that the browser gets it unchanged rests on the interpreter, the shim and Tk. What the browser does is outside the claim | **Proven** (in the model); no test opens a real browser | `web_address_confirmed_tk`, `browser_ops_covered` (only `Op.openUri` has the capability `browser`) |
| In the lean-gtk viewer the confirmation of a web address is that program's own report that the user agreed in its window, not the answer of a dialog outside the program. The rest is as in the row above: exactly this address, one opening for each confirmation, `http://` or `https://`, visible ASCII | **Proven** (in the model); that the report is true is not | `web_address_confirmed` |
| The macOS app hands an address to the browser only from its own External link dialog, for an address the core calls openable. `web_address_confirmed` and `web_address_confirmed_tk` do not cover this Swift code | **Checked, not proven**: `build.sh` fails when the sources use `NSWorkspace` or Launch Services outside the one call; the app self-test and the smoke session check every way out of the dialog, with a recorder in place of the browser | `WebOpener.open` in `SRC/NATIVE/macos/App/LinkController.swift`; `SRC/NATIVE/macos/build.sh`; `SRC/NATIVE/macos/App/SelfTestLinks.swift` |
| No Lean code reachable in the executables `viewer`, `worker` and `inspect` and in the lean-gtk viewers for Linux, macOS and Windows (from `main`, the initialisers, closed terms using `unsafe*IO`, and `@[export]`s) performs raw effectful IO outside the interpreter modules `LeanPdf.Shell.Run*`. This covers the file system, processes, environment, stdio, clock, randomness, sockets and every `@[extern]`. The interpreter's declarations of lean-gtk's C functions are compared with lean-gtk's own, none of its sound modules may be imported, and `viewer`, `worker` and `inspect` may import no module of it. The test executables and `extract` are not scanned | **CI-enforced** | `SRC/LEAN/TOOLS/capscan.lean`, run by `SRC/TOOLS/check-hygiene.sh`; the allowlist is empty; planted violations fail it |
| Every `@[export]` of the macOS C API library `LeanPdfFfi` (lakefile `ffiModules`, linked into LeanPdf.app) reaches exactly the capability classes recorded for it, counting primitives inside `Run*` too. `open_bytes`/`open_file` reach files, environment, the executable's own path and spawning (plus stdio and the clock); `save_build` files, spawning, stdio and the clock; `test_render` (tests only) the font search; `raise`, `shutdown`, `opening_cancel`, `preview` and `xfdf_export` the clock; `submit` and `submit_region` the clock and the C delivery callback; the other 147 of the 158 exports and the initialisers nothing. These exports are plain `IO` called from C: no reference monitor and no theorem covers them, and a closure stored in the document handle counts for the export that builds it | **CI-enforced** (recorded policy, not proven) | `SRC/LEAN/TOOLS/capscan.lean` (exports found by attribute; no line, an extra class or a stale line fails), `SRC/TOOLS/capscan-ffi-policy.txt`; a planted capability in an FFI-reachable module fails it |
| Our objects and call sites in the built `viewer` (Linux and Windows), `worker`, `LeanPdf.app` and the lean-gtk viewers reference no camera, microphone or network API. One exception: on Linux three named functions of lean-gtk's C open or use the local socket to the display (`lgtk_connect`, `lgtk_pair`, `lgtk_shm_send`). `viewer-gtk` on Linux links the C library only. No framework or library for capture, sound or the web is linked. The sockets of Lean's runtime are in every program (on Windows it links `WS2_32.dll` for them), and `tcl90.dll`, which comes with the Tk viewer on Windows, has its own and can start programs: the scan prints what Tcl's and Tk's DLLs can do and does not refuse it. No plist carries a camera/microphone usage key or a device/network entitlement | **CI-enforced** | `SRC/TOOLS/capability-scan.py` (§2.5) |
| Tk viewer: Tk's own `exec`, `socket` and `send` commands are deleted before any Lean-emitted Tcl runs | **Belt** (runtime) | `leanpdf_tk_init` in `SRC/NATIVE/c/tk_shim.c`; smoke case 1l |
| A compromised worker cannot open files or reach the network | **Kernel-contained**, tested by chosen probes | §2.4 (seatbelt / seccomp / AppContainer; on Linux it can still read a path's metadata) |
| The macOS app's Files Touched window lists what the Swift shell opened, saved, exported, imported and saved as an attachment. The log is a record the Swift code writes at those call sites; nothing forces a new call site to write it | **Checked by tests, not proven**: the app self-test checks the log after an open, a save, an XFDF export and an XFDF import (not attachment saves); the binary scan does not look at file access | `SRC/NATIVE/macos/App/FilesTouched.swift`, `SRC/NATIVE/macos/App/SelfTestSave.swift` |

**What Phase 30 adds, for the lean-gtk viewer only.** Six primary specs say in their first sentence that they are about it. No other build gains
anything from them. The rows above on files, addresses, processes and the log hold for it as well.

| Claim | Level, and for which system | Where |
|---|---|---|
| Every window operation that the monitor allows is on the short list of display operations, none of them Tcl, and a connection that is used was opened by its display number earlier in the run. That the number leads to a display on this computer is the interpreter's work. Nothing is said about what is sent to the display | **Proven** for every program under this configuration, all three systems (connections exist on Linux only) | `display_ops_local` |
| Everything that the running viewer issues is on two fixed lists, the toolkit's and the viewer's own, and what is carried out was allowed at that moment. In a step of the toolkit's runtime the requests passed on are commands of the viewer's own code | **Proven**, all three systems. **Not proven**: that lean-gtk's loop on Linux, private code there, hands over exactly the requests of the step | `viewer_effects_monitored` |
| The date is asked for once for each save of the PDF and written on new and changed marks, and once for each export of the marks and written on all of them, in UTC to the second. A reader of the file sees when the mark was saved or exported | **Tested** (when it is asked for and what is written); **proven**: only the lean-gtk viewer can ask | `gui.save.date`; `Op.fits`, `other_toolkit_never_issued` |
| Writing to the clipboard happens only by the viewer's command or by lean-gtk's own copy and cut in a text field, with the token of a key press or click noted a short time ago. On macOS and Windows a system file panel needs such a token too, at most 5 s old | **Proven**. Linux: that the token belongs to a real event needs the condition that lean-gtk's ledger is the result of the window's history. macOS, Windows: only up to "the ledger has noted it". **Not covered**: reading the clipboard | `privileged_after_gesture`, parts 1, 2 and 4 |
| A web address goes to the browser only when the user says yes to the open question about exactly this address. No token and no time limit is checked here | **Proven**, all three systems. That a yes is a person's is trusted | `privileged_after_gesture`, part 3; `web_address_confirmed` |
| The viewer reports "the user chose this file" only when its open chooser is confirmed, for the file it shows, and "write over this file" only after a yes to the question about it. No timer, worker answer or clipboard text leads to such a report. The only other ways to a permission are the name on the command line (to read) and a reply of the system's window code | **Proven**, all three systems. **Trusted**: that the system's panel, drop or Finder names only what the user chose. **Not covered**: who dropped a file. On Linux and Windows another program on the desktop can send a drop, and on Windows it can fill in the system's panel | `chooser_grant_is_selection` |
| The panel "Files touched" shows the log it was given, one row for each entry, in order. The log is that of the moment when the panel was opened | **Proven**, all three systems. **Trusted**: that the log it was given is the monitor's (the interpreter), and lean-gtk's layout and drawing | `panel_scene_eq_log` |
| If the answers that the viewer gets are honest, the monitor refuses none of its requests to read, write, compare or look up files | **Proven**, all three systems. That nothing else is refused (folder listing of the chooser, addresses, window operations) is **tested** | `viewer_file_requests_allowed`; `gui.policy.zero` |

On macOS this viewer's file access goes through the monitor, which `LeanPdf.app`'s does not. The system's own file panels on macOS and
Windows look into folders by themselves, outside the monitor and its log. The proofs of all but the first use theorems of
lean-gtk. CI checks our proofs with the second kernel and takes lean-gtk's theorems as given (§5, item 5).

**The label caveat holds here too.** That no operation is labelled camera, microphone or network says nothing about behaviour. In the preview it
rests on the reviewed interpreter, the C below it and the two scans.

**What stays trusted, said plainly.** Sizes are lines of source with comments, on 2026-12-28.

| | Tk viewer (Linux, Windows) | macOS app | lean-gtk viewer |
|---|---|---|---|
| Interpreter, common part: `Run.lean`, `Run/Fonts`, `Run/Opener`, `Run/Read`, `Run/Worker` | 850 | does not use it | 850 |
| Interpreter, the build's own part | `Run/Tk`: 140 | none | Linux: `Run/Display`, `FileMode`, `Date`: 430. macOS: `DisplayMac`, `FileMode`, `Date`: 330. Windows: `DisplayWin`, `FilesWin`, `Date`: 450 |
| Our native code in the window's process | `tk_shim.c`: 920 | Swift: 14,500 without its self-tests; the C in `SRC/NATIVE/macos/`: 4111 | Linux, macOS: `file_mode.c`: 80. Windows: `file_win.c`: 350 |
| The toolkit's native code | Tcl and Tk: a complete interpreter with file, process and network commands | AppKit and the Swift runtime, not counted | lean-gtk's C at the pin. Linux: 250. macOS: 2,570. Windows: 2,340 |
| The system below | X11 libraries or Win32 | macOS | Linux: the display server, over a local socket. macOS: AppKit. Windows: Win32 |
| The worker's sandbox | `worker_sandbox.c`: 1,770, in every build | the same | the same |

* The interpreter. One `match` arm per `Op` performs the primitive it names, after the
  monitor allows it. `Run/Display.lean` also reads the X authority file.
* **Tk viewer: Tcl/Tk is a trusted interpreter inside the process.** The theorems and the word check are about the words that our code sends to it, not
  about what a script computes from them or what Tcl can do. Phase 30 does not change that for this viewer.
* **macOS app: no reference monitor.** Its Swift code opens, writes and logs files itself. Phase 30 does not change that for this app either.
* lean-gtk's Lean code: layout, drawing, key handling and the loop around the program. Its own theorems cover part of it. A fault there can show
  something wrong or lose input. That it reaches the outside only through our interpreter, and so through the monitor, is enforced by `capscan.lean`.
* More on Tcl/Tk. Tk's file dialog uses Tcl's own `file`/`glob`/`open` internally, which is why
  only `exec`, `socket` and `send` are deleted. Tk 9's start-up on X11 runs `exec ps`/`xrdb`
  before the deletion.
* The C shim (`SRC/NATIVE/c/tk_shim.c`). It reads the names of files dropped on the window from the
  window system (XDND, `WM_DROPFILES`, `::tk::mac::OpenDocument`; at most 10,000 files and 4 MiB of
  names), so a grant of source `drop` is as good as this code. It calls `ShellExecuteW` on
  Windows, and on Linux and macOS it marks the descriptors that Tk has opened close-on-exec, so
  that the worker and the opener of a web address do not inherit them.
* `SRC/NATIVE/c/file_mode.c`, in the lean-gtk viewer (`viewer-gtk`) alone, which has no Tcl to ask:
  it copies the permission bits of a replaced file onto the new one (`stat`, `chmod`) and says
  whether a path may be written (`access`). It reads no file, opens nothing and has no network.
* `SRC/NATIVE/c/file_win.c`, in the lean-gtk viewer for Windows (`viewer-gtk-win.exe`) alone: the full name of a
  file, whether it may be written, putting a finished file in the place of another one (`MoveFileExW`), its access
  list, and `ShellExecuteExW` with a web address. It shows the program's messages when there is no console, and passes
  on Lean's `CreateProcessA` for the worker with the flag that no console window opens. It reads no contents of a file and has no network. The names of
  dropped files and of the files chosen in the dialogs of Windows come from lean-gtk's `c/win/lgtk_win.c`, so grants
  of these sources are as good as that code; `Run/DisplayWin.lean` takes them only after its record of the user's action.
* AppKit, Swift and the OS. The macOS app's own file access is Swift code, not covered by a
  proof: the Files Touched log records the accesses the Swift code logs at its call sites, and
  the app self-test checks it for an open, a save, an XFDF export and an XFDF import; the binary
  scan (`SRC/TOOLS/capability-scan.py`) checks for camera, microphone and network references (on Windows for some more, §2.5), not
  file access. The app is signed ad hoc without entitlements, so no App Sandbox confines it.
* The Lean runtime and compiler (§4).

**Honest exceptions, named in the statements.**
* Startup font reads: the viewer and inspector before the first event, the worker before
  confinement. The lean-gtk viewer (`viewer-gtk`) also reads up to four fonts of the system for
  the scripts of its own texts (`Shell/Fonts/Scripts.lean`); its panel lists them.
* The X authority file, read before the first connection to the display by the operation
  `Op.startupAuthority`, which only the lean-gtk viewer may use. Its files panel lists the file when it
  was read.
* What the lean-gtk viewer reports that its user chose, dropped or agreed to (the row "Who says" above).
* The worker's font read lives in the worker's own monitor, so the viewer's panel does not
  list it.
* The bytes the Swift shell hands to the C API.
* `randomBytes` reads `/dev/urandom` inside its primitive (on Windows, only the system's
  random generator).
* A data word that is exactly a forbidden Tcl word as a plain widget argument is refused
  rather than sent, and the viewer shows the refusal. Document text does not hit this in
  practice: titles and copied text go through Tcl variables, and outline titles are sent with
  a trailing line break (so an outline entry titled `open` is shown).

**Removed for these claims.**
* The bib-lean loopback client (2026-12-10), so `no_network` has no exception.
* The smoke, drive and screenshot hooks, which now live only in the test executable
  `viewer-test`. The shipped `viewer` binary contains none of their strings (smoke case
  "17.4a shipped viewer").

**Cost (17.11, measured 2026-12-10 on one machine, base `d963f97` = main vs the phase tip,
five alternating rounds).**
* Viewer time-to-display median: 16.67 ms → 16.61 ms.
* Open median: 31.4 → 30.5 ms.
* 60 inspector runs (raster + text): 865 → 871 ms. The raster outputs are byte-identical.
* `lake exe tests`: 76.2 s → 76.4 s, with three more suites.
* Peak viewer RSS: 77.8 → 82.5 MiB. The deep effect layer costs no measurable time; the
  memory difference is about 5 MiB.

## 3. How this compares

Four groups attack the "hostile PDF" problem (full tables in [comparison.md](comparison.md)):

1. **Formal PDF work** (Bogk & Schöpl, Li et al., Caradoc, SafeDocs/DaeDaLus): parsers or
   validators only; as far as we know none proves resource bounds or touches rendering or text. SafeDocs
   is the strongest: generated memory-safe parsers, and its PDF parser was the only one
   found defect-free in red-teaming. The hand-written driver code around generated parsers
   (xref walking, object streams) is where generation-based guarantees stop — and where our
   theorems live ([safedocs-comparison.md](safedocs-comparison.md)).
2. **Memory-safe implementations** (pdf.js): inherits safety from the JS runtime, but no
   totality or bounds (cyclic-xref hangs are ad hoc), and its text layer is a separate pass
   from rendering, so displayed and extracted text can diverge silently; ours is too (extraction
   and rendering are separate runs of one interpreter), and C6 proves provenance within the
   extraction run — not agreement with the render, and not visibility (§2.2).
3. **Hardened native engines** (MuPDF, pdfium, Poppler): decades of CVEs mitigated by
   fuzzing and process sandboxes; guarantees are empirical only.
4. **Containment** (Dangerzone, Chrome's pdfium sandbox): assume compromise and contain it.
   Chromium's sandbox keeps a full interactive viewer; only Dangerzone's pixel
   reconstruction is lossy — containment itself is not. Our *core* has no IO by type, but its compiled code, the runtime under it and the viewer
   process (Tk, the C shim, clipboard, saves) can have faults that no theorem here covers, which is
   why process isolation composes with our approach (§2.4, §5).

What no other project provides, as far as we know: machine-checked termination of full xref resolution,
proven bounds on decoded output (that a bomb gives an error rather than a truncated result is
tested), proven unambiguity across revisions for a strict open, text provenance
within the extraction run (C6), a repair path proven total and bounded that never overrides a strict parse
— and an *annotation writer* with machine-checked conservativity theorems (C7).

## 4. Residual trust (what a honest attacker model still includes)

* **The Lean kernel and compiler.** Theorems are checked by Lean's kernel (small, but
  trusted); the Lean→C compiler and runtime are entirely unverified — a miscompilation
  could break a "proven" property at runtime. The assertions build, the sanitizers and the
  compiled-vs-interpreted comparison exercise them (§2.2, §5); that is testing.
* **Pointer comparison in the clip cache** (`withPtrEq`, §2.2).
* **The capability interpreter** (§2.6): `LeanPdf.Shell.Run` and its backends perform each
  monitor-approved operation with one `IO` primitive. They are audited, not proven, and the
  capability theorems are about the model they implement.
* **The code in the GUI process**, per build (sizes in §2.6). None of it parses PDF bytes, but it shares the address space with everything else and
  handles pixels, texts and addresses that come from a document.
  * *Tk viewer:* `SRC/NATIVE/c/tk_shim.c` and the Tcl/Tk libraries. Tcl is a trusted interpreter in the process.
  * *macOS app:* the Swift code, the C API and AppKit. No monitor watches its file access.
  * *lean-gtk viewer (preview):* lean-gtk's Lean code and its C shim, `SRC/NATIVE/c/file_mode.c` (Windows: `file_win.c`), and on macOS AppKit, on
    Windows Win32. No Tcl and no Swift. On Linux the display server gets every picture and sends every key, and other programs on the same
    display can do much the same, as with any X11 program.
* **XFDF in the GUI process** (§2.4): a file the user imports is parsed there, by Lean code under
  `Xfdf.Limits`, without a sandbox.
* **The OS sandboxes.** The worker's confinement (§2.4) trusts the macOS seatbelt (a
  deprecated, undocumented profile language), Linux seccomp, and the Windows AppContainer and job
  object, plus `SRC/NATIVE/c/worker_sandbox.c`, which installs them; the confinement probes in CI on
  the three systems test chosen calls, not the whole kernel interface.
* **Our spec of ISO 32000.** Proofs are against our reading of a loose spec; differential
  testing and `deviations-from-spec.md` are the mitigation, not a proof.
* **Floats in the rasterizer.** The ℚ model is the proven reference; the compiled float
  path is tested (by design).
* **Crypto primitives** (RC4, AES, MD5/SHA-2): tested against published vectors, not proven.
  The pure core has no randomness: with the default empty seed it derives AES IVs
  deterministically, so identical plaintext at the same object position can repeat ciphertext
  across updates. Viewer saves pass a fresh seed from the OS (`Save.seedFor`, task 12.4; the
  macOS C API refuses an encrypted save without 64 random bytes), so their IVs differ per save;
  a library caller of the core writer that passes no seed gets the deterministic IVs.
* **Invisible text is text**: extraction keeps invisible runs (OCR layers) by default; a
  search hit can have valid provenance yet be invisible on the rendered page.
* **Deleted annotations persist**. The C7 byte prefix retains the original bytes, including
  earlier revisions. Deletion cannot be used to redact sensitive text. The byte guarantee
  says nothing about whether a deleted note can still be read or decrypted.
* **Limits configuration**: the S3 theorems are relative to `Limits`; absurd limits would
  weaken them (e.g. 256 MiB per decoded stream and a 1 GiB decode budget
  per operation by default). A caller who lowers `maxRevisions` or `maxDecodedStreamBytes` far enough can
  send a cyclic file to the repair path (§5, proof gap 10).
* **The pinned decoders.** The pure Lean packages `jpeg2000` and `jbig2` live outside
  this repository. Their revisions are in `lake-manifest.json`. The hygiene guard checks
  reachable code (§2.2, “The pinned packages”). The `Quarantine.JPX` and `Quarantine.JBIG2`
  adapters check image dimensions and charge the work (§2.2). The scans cannot establish that the
  pixels are correct. On 2026-12-24 the pinned `jpeg2000` revision is the
  head of an open pull request there.
* **Process**: one project's self-run tests; no independent red team or audit yet.

**Known limits**, in one place:

* Wall-clock time and memory are measured, not proven, and a library caller has no deadline.
* The GUI processes are not sandboxed, that of the preview on lean-gtk included. The inspector is not sandboxed either.
* The preview was run on GitHub's macOS and Windows machines, not on a person's.
* On macOS only the worker's own watchdog caps its memory.
* The sanitizers do not see Lean's heap, and there is no sanitizer run on Windows.
* Hostile inputs are generated, not collected; no external review, no OSS-Fuzz.
* The images of one hostile page can take up to about 24 s, longer than the viewers' 20 s deadline, so such a
  page may end with "took too long" instead of being drawn partly.
* What our adapters bound because the pinned decoders do not is reported to those projects and not fixed
  there yet: jpeg2000-lean issues 12 and 13, lean-jbig2 issues 13, 14 and 15 (ledger, 2026-12-24).
* On Linux a confined worker can learn whether a path exists and its size and times.
* Windows was checked by hand on one machine, in December 2026, before Phase 29; since then by CI.

## 5. Raising the degree of safety

Ordered roughly by value per effort. The first group is adopted from the independent
security review; those items protect the user even if every current theorem is correct.

### Fix the boundary gaps first (adopted from the independent review)
0a. **Capped reads and true strict mode**: `Api.openFile` stats the file and then reads it
    whole (`readBinFile`), so a growing file allocates before rejection — share the
    inspector's capped read with the API, XFDF import and the overwrite comparison; and make
    `allowRepair := false` *skip* repair work instead of rejecting a repaired result after
    parsing.
    *Status (task 12.1):* done. `Api.openFile` reads through the capped read
    (`Shell.Read.readFile`: at most `maxInputBytes + 1` bytes through a handle, so a file that
    grows while it is read is still rejected), and with `allowRepair := false` the repair path
    is skipped: the budgeted open records zero repair attempts and returns the strict path's
    result (`openFileBLogged_false`, one level below `Api.openBytes`), and a strict-mode
    document carries a repaired flag of false (`Api.openBytes_strict`). That `Api.openBytes`
    in strict mode equals the strict path is not stated at `Api.openBytes` (proof gap 10).
0b. **A stoppable, restricted document worker**: run the core plus document-derived font and
    image processing in a child process the GUI can kill; broker file, clipboard and save
    access in the GUI; keep the GUI's credentials out of the child. *Status:* the
    worker exists and confines itself (tested on macOS, Linux and Windows, §2.4). Since Phase 29 both
    viewers open, render, search and save through it, and the reach scan keeps it so; XFDF files
    are still parsed in the GUI process.
0c. **Budget a whole user operation**: reserve memory for concurrent page buffers, thumbnails
    and caches before dispatch, and carry one shared work allowance through a search, export
    or render — per-call budgets reset today, so concurrency multiplies them.
    *Status (task 12.3):* the viewer reserves every render, thumbnail and text request in one
    pool (192 MiB since task 12.3b, 512 MiB before; `Pool.used_le_ceiling`: what is reserved
    never exceeds the pool's ceiling, the structure's own invariant; that the ceiling stays
    192 MiB is proved for `release` and `makeRoom` only, proof gap 16; releases proven
    idempotent, `Pool.release_release`) before dispatch; a search
    shares one allowance (400 pages, 60 s); the worker has a memory ceiling (a private
    resident memory watchdog on macOS and Linux, plus baseline-relative `RLIMIT_DATA` /
    `RLIMIT_AS` on Linux; §2.4) and a per-request
    `RLIMIT_CPU` next to the 20 s deadline; a CI scenario checks the published RSS ceilings
    (`SRC/DOC/viewer.md`, "Budgets and ceilings").
    *Status (task 12.3b):* the live Tk photos (page photos, thumbnails) are reserved in a
    second pool (352 MiB; a page in view evicts photos of pages not in view, proven to fit
    afterwards, else is refused with a message; neighbours wait); a whole-page image is capped at
    10 Mpx, and since 16.12 a page above it is drawn as 512-pixel tiles of the visible band
    (each tile ≤ 2²⁰ px, the tiles of one view cut to the photo room: `View.viewTiles_fit`), so
    the interleave scenario's 600–800 % phase stays under the viewer's 1024 MiB at full
    resolution (Linux 2026-12-11: 308 MiB with tiles; macOS 816–931 MiB with the old capped zoom;
    2.6 GiB before 12.3b); Save and XFDF export reserve their expected
    output (original bytes plus the update) in the work pool and are refused cleanly when it
    does not fit; each worker request makes one `Filter.Budget` and threads it through
    everything it decodes (no request spans pages; the budget is deliberately not carried
    across requests, which would break the equality of worker and in-process results).
    *Status (Phase 29):* a page and a tile have a render work allowance, and the images of a page one of
    their own (§2.2). Up to three workers can run at once (the document's, a preview's, a save's check),
    each with its own ceiling.
    Still open: the open document's bytes are bounded by `maxInputBytes`, not a pool;
    the allocator's retention of freed memory is measured, not modelled.
0d. **Fresh IVs for encrypted updates**: supply OS randomness at the shell boundary and pass
    it into the pure writer; set an explicit policy for legacy RC4 writes.
    *Status (task 12.4):* done for viewer saves (`Save.seedFor`); RC4 writes carry a note.

### Close the stated proof gaps

These items are numbered on their own and cited as "proof gap N"; the other items of §5 are
cited as "item N". Each gap names the statement that would close it as it is kept in
[review-2-statements.md](review-2-statements.md) (the reviewers' statements, not proved here),
or says that none is on file.

1. **C4 conservativity** — A strict success takes precedence (`Core.Open.openFile_strict`
   and its budgeted counterpart `openFileB_strict`). The independent repair scan agrees with
   a successful strict parse under the hypotheses of `RepairAgree.repair_agrees_with_strict`.
   Among other conditions the file must be unencrypted, the scan must find the same root
   and the file must have no compressed entries. The two opens then agree on the bytes,
   section, root and every `getObject` result. Without those conditions the object maps can
   differ, as shown by `SRC/TEST/golden/xref/repair-diff.pdf`. Further theorems of the same kind, each
   with its own hypotheses on the file, cover encrypted files (`c4_enc`), files with compressed
   entries (`c4_comp_eq`) and both together (`c4_enc_comp`); `c4_bytes` states the conditions on the
   object headers found in the bytes instead of on the scan's hits. These results concern parsing.
   The public open `Api.openBytes` also walks the page tree and can still reject the result.
   A weaker sufficient set of hypotheses would cover more files.
2. **Error bounds for the rasterizer's numeric surfaces** vs the ℚ model (Plan §4 "if
   feasible") — targeted, not blanket: fill and stroke already run on integer fixed-point
   with grid-rounding lemmas, so the work is bounding the places floats actually enter
   (transforms, flattening tolerances).
3. **Crypto functional correctness** — prove RC4/AES/SHA-2 against executable specs
   (HACL*-style); they are small, pure Lean already. Alternatively adopt a verified
   implementation as differential oracle in CI.
4. **Reading-order heuristic**: keep tested (there is no spec for "reading order"), but pin
   it with property tests (monotonicity lemmas partly exist via C3).
5. **The budgeted readers at the default limits** — the cycle-rejection and
   newest-revision-wins theorems (`loadChain_cycle_rejected`, `openDoc_cycle_error`,
   `walk_shared_error`, `resolveEntry_eq_some_iff`) are stated for the readers without the
   decode budget. The worker, and so the viewers, run the budgeted twins (`loadChainB`, `ofSession`),
   which make the same checks in the same order. One half is proved for them: when `loadChainB` does
   report a cycle, the budgeted open returns that error and does not try repair
   (`openFileB_loadChain_cycle`). That it reports one is not. The section-count and distinct-offset guarantee
   `loadChain_reads_bounded` applies to `loadChain`. No theorem transfers that bound to
   `loadChainB`. The result bridge `loadChainB_eq` needs `maxRevisions · decodeAllowance`
   of budget (about 9 TiB or more), and `ofSession_eq` needs one `decodeAllowance` (at
   least 2.25 GiB) left at the end. The default is 1 GiB **per operation**. On the
   viewer's path these properties therefore rest on the code and on the
   adversarial fixtures. The same holds for the page-tree theorems: `openDoc_cycle_error` and
   `walk_shared_error` are about the unbudgeted `openDoc` and `walk`, and the bridges
   `ofSession_eq` and `walkB_sim` relate them to the budgeted walk only when one decode
   allowance of budget is left, more than the default budget holds. Closing the gap needs a
   one-way bridge (a budgeted success is the unbudgeted result), which in turn needs, for each
   byte filter, that lowering the output cap never changes a successful result. Statements on
   file: first `decodeStream_limit_mono` (per-filter limit monotonicity; its truth is not
   established), then `budgeted_twins_sound` (the reviewer suspects one conjunct may be false),
   and at the open the app runs `openBytes_cycle_error` and `walk_shared_error_app`.
6. **Object-parser equivalence at file offsets** — `parseObj_ok_iff` relates the fast object
   reader to the reference grammar only when everything from the object's start to the end
   of the buffer tokenizes (`LexFrom`). The viewer reads an object at an offset in the whole
   file, and binary stream data later in the file rarely tokenizes, so for most objects of a
   real file the theorem does not apply. In decoded object streams it applies when the
   remaining bytes tokenize. On
   the viewer's path the equivalence therefore rests on the code and on the differential
   tests. Closing the gap needs a statement that asks only for the tokens up to just past the
   object (the `n g R` lookahead included) to tokenize; the prefix-stability lemmas
   (`Spec.PrefixStable.parseObj_ext`) are a starting point. Statements on file:
   `parseObj_of_prefix`, `parseObject_print_end`.
7. **The page runner** — `step_iff_exec` relates the operator kernel (`Interp.exec`) to the
   formal rule. Pages run through `Content.Run.stepR`, which calls the kernel for 61 of the
   71 operators and handles ten itself (`Do`, `gs`, `Tf`, `CS`, `cs`, `SC`, `SCN`, `sc`,
   `scn`, `BDC`); it also expands forms, stops at the operator cap, drops items hidden by
   optional content and adds pattern information to items. No theorem ties `stepR` to the
   kernel. A first step is a bridge for the 61 operators (same `core`, `stack` and `pending`
   as `exec`); the ten, form expansion and the cap need rules of their own. Statement on file:
   `stepR_exec` (with the operator list `runnerKws`; under "`step_iff_exec` on the runner").
8. **Render size and orientation** — `renderPage_size` relates the buffer length to the
   image's own width and height; the same is proved for what the worker calls
   (`Glyph.renderDocPagePartial_size`), and for a tile also its width and height
   (`Region.renderRegionPartial_ok`). The primary spec `toScreen_corner_r0` and its description
   now list the four `Geom.toScreen_corner_*` lemmas. They fix the orientation at each
   rotation, which the coordinate round trips alone cannot establish. It remains to state
   that `renderDocPage` produces `Clip.pageSize` for the CropBox, zoom and
   rotation (the pieces exist: `Region.renderDocPage_eq_prepare`, `renderWindow_origin`,
   `renderWindow_size`), and to prove that it paints through the matrix named by `toScreen_eq`. That theorem
   holds by definition and does not mention the renderer. Statements on file include
   a `renderDocPage_size` for the expected size (not the theorem of that name in `Glyph`, which is
   about the buffer), `toScreen_renderer` and `toScreen_corners` (the API version).
9. **Limit handling** — For the twelve error limits (§2.2), the `bombs` suite exercises
   decoder cases that should return `limitExceeded` instead of truncated data. A proof of
   this behavior is missing. For the two work allowances, a render that is returned as complete is
   proved to have stayed within its steps; what a stopped one may count is proved for plain paths and
   images only, and that the image charges cover the decoders' work is measured (§2.2). It also remains to show that raising a limit preserves the
   result of a successful call. The proved S3
   bounds are on returned bytes, model steps and budget debits, not on the memory or time of a
   whole operation; fifteen limits degrade by design (§2.2, "The classes of limit").
   Statement on file: `decodeStream_limit_mono` (and a twin for `decodeStreamB`).
10. **Open theorems at `Api.openBytes`** — `openBytes_strict` proves that a strict-mode
    success has a false repair flag. Several stronger results remain open at the public
    entry point. They include newest revision wins for the
    document `Api.openBytes` returns (`openBytes_lookup_newest`; proved by the reviewer except
    for the bridge `loadChainB_sound`); strict mode equals the strict path at `Api.openBytes`
    (`openBytesStrictOnly`, `openBytes_strictOnly`, and `openBytes_strict_doc`; today
    `openFileBLogged_false` states it one level below); a cyclic `/Prev` chain is rejected by
    `Api.openBytes` with a final error (`openBytes_cycle_final`). Since task 22.3 the last one
    holds at every budget the suite `prev-cycle-budget` tries. For the unbudgeted reader it is
    proved (`Core.Open.openFile_cycle`); for the budgeted one only from the point where the chain
    reader has reported the cycle (proof gap 5). A known hole remains: lowering
    `maxRevisions` or `maxDecodedStreamBytes` far enough makes the strict path stop with a
    non-final error before the revisit, so the repair path runs (`xrefstm-prev-cycle.pdf`
    under `maxRevisions := 1` opens repaired). `/Kids` cycles at the public open: proof gap 5.
11. **Merge completeness** (one meaning per file beyond lookups) — that the merged section
    holds an object number iff some revision lists it, and that a document opened without
    repair has the merge of the file's chain as its section. The retired row
    `mergeChain_keys_nodup` held of every function into a sorted section. Statements on file:
    `mergeChain_keys_iff`, `openBytes_section`.
12. **Save** — C7 covers the core writers (`save_appends_only`, `save_edits_appends_only`,
    `save_edits_preserve_untouched_objects`, `writeUpdate_page_kept`). No theorem says what
    `Save.build` writes; it plans edits with `Save.edits` and calls `writeUpdate` through
    `writeEdits`. What is proved about it is that the two steps in the workers together are
    `Save.build`, with the same bytes and messages (`Serve.saveThrough_eq`), given a 32-byte seed
    for an encrypted document. That theorem is about the pure functions, not about the two
    processes and the pipes between them. For the limit of 4,096 annotations a page,
    `writeMarks_cap` covers the add-only writer. The object preservation theorem assumes that `Open.openFile` reproduces
    the original file state. This follows from `openFile_self` for an unbudgeted
    `Doc.openDoc` without repair. It remains unproved for the worker's budgeted
    `Api.openBytes`. The save's check compares the page list at run time
    (`Save.pageCheck`, task 22.2). Page-tree preservation remains unproved.
    The route that writes into the opened file
    without asking (`Save.route` and its `confirmed` flag) and the disk-changed check are not
    tied to a theorem. The two-roles limit of
    §2.3 stays. Statements on file: `save_c7` (with `C7U'`), `save_value`,
    `route_overwrite_silent`; none for keeping the page tree.
13. **Text** — `pageText_glyphs` is stated for `Api.pageText` with annotations off. Missing:
    the same at `Api.pageTextCore`, which the worker runs through `pageTextB`
    (`pageTextB_init` makes the two equal), and the returned display list as the runner's
    output on the page's own content (`pageTextCore_glyphs`, `pageText_glyphs_page`); text
    with annotations on, as the viewers' search and copy run it
    (`pageText_glyphs_annots`); that the page text and lines are laid out from the glyphs
    (`pageText_text_of_glyphs`, without `/ActualText` marks: with them the text is the
    replacement text, by MuPDF-compatible design); the tie from the viewers' selection cells
    to those glyphs (none on file); extraction completeness, every glyph of every run
    extracted (`extract_complete`); search completeness and normalisation: `findAll_sound`
    runs over a normalised copy of the page text and gives soundness only (`mem_findAll`,
    `normChars_chars`). With annotations on, a page font skipped past the form-font cap might
    make a second extraction differ; no theorem claims the two are equal.
14. **The shown link address** — `uriText_ascii` proves that the text `uriText` returns is
    printable ASCII; that it shows the link's own address (printable bytes unchanged, the rest
    percent-encoded) holds by the code and a `#guard`, not by theorem. Statement on file:
    `uriText_printable_id`.
15. **Outline repeats** — `outline_bounded` bounds the outline at `objectCount` items; it does
    not by itself say that no entry is repeated (the walk's visited check cuts repeats in the
    code). Statement on file: `outline_items_nodup`.
16. **The pool's fixed ceiling** — `Pool.used_le_ceiling` is a secondary spec recording the structure's own invariant
    (used ≤ ceiling) for the Tk viewer's work pool; that the ceiling stays the published one
    is stated for `release` and `makeRoom` only (`Pool.release_ceiling`,
    `Pool.makeRoom_ceiling`), not for every reachable state, nor for `admitPhoto` on the photo
    pool. Statement on file: `Pool.reach_ceiling` (with `Pool.Reach`; under "`Pool.used_le_ceiling`
    with ceiling preservation"), and a second instance for the photo pool.
17. **Undo at the handlers** — After any successful redo, `History.undo_redo` restores
    the previous store and undo/redo stacks on immediate undo. The history is sealed and
    its `last` field reflects the restored marks. This direction no longer requires an
    initial agreement hypothesis. The converse `History.redo_undo` still assumes
    `h.last = s.marks`. Neither statement covers viewer event handlers. No proposed
    handler theorem is on file.
18. **The Flate work bound on the real decoder** — `flateDecodeW_steps_le` counts the steps of
    a counted copy of the decoder; `flateDecodeW_fst` and `flateDecode_cap` tie the copy's
    result to the real decoder's, but the theorem does not show that the real decoder does no
    work the copy leaves uncounted. The compiled program also replaces two steps by faster ones that are
    proved equal in result, not in steps (`copyBack_eq_fast`, `adler32_eq_fast`). Statement on file: `flateDecode_work_le` (the bridge
    conjoined).
19. **Liveness** — every theorem above is a safety property: a core that rejected every file
    would satisfy them. Nothing proves that a well-formed file opens, that a valid save
    succeeds, or that a supported stream decodes; the corpus and differential tests are the
    evidence. The allowances of Phase 29 make this gap wider: a legitimate page that needs more than its
    allowance is drawn partly, and no theorem says that an ordinary page does not. None on file.

### Shrink the trusted computing base
5. **External proof checking in CI**: re-check the development with a second
   checker (lean4lean), so that a fault of the Lean implementation alone does not go unseen.
6. **Probe the unverified compiler**: run the test suites both interpreted and compiled and
   diff results (cheap, catches Lean→C codegen bugs in our hot paths); track verified-
   codegen work in the Lean ecosystem.
7. **Process-isolate the shell**: run the viewer under an OS sandbox profile — no network,
   read access to the opened file, write access only to the chosen save target (macOS App
   Sandbox / Landlock + seccomp on Linux). This is Dangerzone-style defense in depth *on
   top of* the proofs: it contains Tk/C-shim compromise, which the proofs do not cover.
   *Status (Phase 30):* open in every build. Two proposals for later phases follow; neither is decided.
   * **Proposal: a sandbox for the lean-gtk viewer first** (issue #44). It
     should be the smaller task there, because the process has no Tcl and no Swift in it, and every operation is a value that the monitor sees, so the
     list of what the sandbox must allow can be read off. On Linux it needs one local socket, the files the user chose, the worker and the
     browser's opener. On macOS the App Sandbox grants a file by the system's own panel, which this viewer uses. Open: starting the
     worker, whose own `sandbox_init` may fail inside a sandboxed app (§2.4), and the opener.
   * **Proposal: decide whether the lean-gtk viewer replaces the others.** It would remove Tcl/Tk (Linux, Windows) and the unmonitored Swift
     shell (macOS) from the trusted code. The input for the decision is the account of
     [what it has, has differently or lacks](viewer-gtk-differences.md), the open points in [viewer-gtk.md](viewer-gtk.md#known-open-points) and
     the [measured speed](viewer-baseline.md). Until such a decision all three builds stay, and it is a preview.
8. **Audit the C shim**: it is small by design; keep it reviewable, consider generating the
   event-dispatch tables from Lean.

### Strengthen the evidence
9. **Independent adversarial review**: an external red team or audit of core + writer + 
   shell (SafeDocs had DARPA's red team; we have only self-run suites), and a public bug
   bounty once released.
10. **Fuzzing at scale**: OSS-Fuzz onboarding. Our own fuzzer has targets for fonts, filters,
    images and the *writer* since Phase 29 (§2.5), without coverage feedback;
    add veraPDF and Arlington PDF Model cross-checks of both parsed and written files to
    catch spec misreadings our differential trio shares.
11. **Hostile corpus**: extend the adversarial suite with in-the-wild exploit samples
    (FORCEDENTRY-class JBIG2, shadow-attack suites, polyglots) — all should die on the
    excluded-feature or limit paths; document each. Task 29.22 added generated files for the four image
    decoders, one of them shaped like CVE-2021-30860; none is a real sample.

**What exists now (task 12.6).** The rig for items 5, 6 and 10 is in `SRC/TOOLS/`; its CI jobs
(`lean4lean`, `compiled-vs-interpreted`, `viewer`, and the pinned-corpus positions/pixels steps)
are in `.github/workflows/ci.yml` since 2026-11-24. Phase 29 added the jobs `asserts`, `sanitizers` and
`windows-asserts`, more steps on macOS, and the nightly workflows `nightly.yml` and `fuzz.yml`, which run
only once they are on the main branch.
* Item 5: `SRC/TOOLS/lean4lean-check.sh` fetches lean4lean at a pinned commit (its `master`
  targets our v4.36.0), SHA-256-verified, builds it from a fresh directory and re-checks every
  `LeanPdf.*` module from its `.olean`. lean4lean is derived from the C++ kernel, so this is a
  second implementation, not an independent theory. Local run (2026-11-23): all 114
  modules re-check, after raising lean4lean's fuel limits. Upstream selects modules by name
  prefix and replays the matches on parallel tasks; that mode segfaulted (macOS
  intermittently; Linux CI every time on the four parents `Core.Crypt`, `Core.Doc`,
  `Core.Xref`, `Core.Filter`, whose submodules it also matches, with the fuel-raised
  recursion deeper than a task thread's fixed stack). The script now builds a small driver
  beside lean4lean (`l4lexact`, same `Replay.replayFromImports`) that checks exactly the
  named modules on the main thread, under `ulimit -s unlimited`, one process per module, so
  each parent is checked on its own declarations. Run 2026-11-24 (macOS): all 132 modules
  pass. CI checks the built modules under `LeanPdf`, `LeanPdfSpec`, `LeanPdfProof` and `LeanPdfGtkProof` (the proofs about
  the viewer on lean-gtk), so the proof of every primary spec: 280 modules on 2026-12-27. It does not check the
  modules `MODELS.*`, `SPECS_FOR_HUMANS.*` and `SECONDARY_SPECS.*`: definitions, and a few theorems in
  `MODELS`, which the proofs import. Nor does it check the packages: the five published proofs about that
  viewer use theorems of lean-gtk, which this second kernel takes as given. A kernel rejection prints `FAIL`, a tool crash `CRASH`, a time-out `TIMEOUT` (the
  job has a time cap); all fail the job.
* Item 6: `SRC/TOOLS/compiled-vs-interpreted.sh` runs the suites compiled (`lake exe tests`) and
  in the IR interpreter (`SRC/LEAN/TOOLS/interp-suites.lean`) and diffs them suite by suite.
  Locally the 21 suites of its default set agree (~7 min interpreted); the raster property
  suites are too slow interpreted for CI so far, and `adversarial` asserts wall-clock bounds.
* Pinned corpus: `SRC/TOOLS/corpus/pinned.txt` (16 manifest ids, every producer family, ~15 MB)
  feeds the pixel and glyph-position comparators and the viewer smoke and corpus runs.
* Item 10: `SRC/DOC/oss-fuzz.md` is the onboarding plan (targets, harness, `build.sh`,
  `project.yaml` draft, blockers); nothing is fuzzed under libFuzzer yet.

### Guard the growth edges
12. **The write path is the newest surface**: keep every new annotation kind behind C7
    restatements (done so far: W9–W15 rules each re-prove it); never add an in-place write;
    keep strict-reparse-before-write mandatory.
13. **Supply chain.** Keep the toolchain and both decoder revisions pinned.
    Check the [release recipe](release.md#the-recipe) when either revision changes.
    The hygiene guard checks the decoder code that strict modules reach. The capability
    scan covers externs and initialisers (§2.2, “The pinned packages”). Adding another
    dependency needs a Decisions entry. Keep Batteries out of `Core/` proofs and check
    reproducibility and signatures before distribution.
14. **Process discipline** (already policy, worth stating): never widen the grammar without
    extending the proofs; every spec deviation recorded; limits changes need a theorem
    re-check; proof patterns documented against the bus factor.

## Sources

[Plan.md](Plan.md) §1–§5 (threat model, properties, architecture) ·
[progress.md](../../progress.md) exit criteria (theorem names, measurements) ·
[viewer-gtk.md](viewer-gtk.md) (the preview viewer) ·
[comparison.md](comparison.md) and [safedocs-comparison.md](safedocs-comparison.md)
(project-by-project tables and references: Bogk & Schöpl 2014, Li et al. 2021, Caradoc,
SafeDocs/DaeDaLus PLDI 2024, EverParse/EverCBOR, pdf.js, MuPDF/pdfium, Dangerzone).
