# LeanPDF — the safety account

What LeanPDF does for safety, how that compares with other projects attacking the same
problem, and what would raise the degree of safety further. Status date: 2026-11-23 —
milestones **M0–M8 met their recorded exit criteria** — a mix of machine-checked proofs and
measurements (see [progress.md](../../progress.md) for which is which); M9's remaining clause
(Acrobat/Okular validation) is unchecked.
Companion documents: [comparison.md](comparison.md) (the full side-by-side tables against
other projects) and [safedocs-comparison.md](safedocs-comparison.md) (the SafeDocs/DaeDaLus
deep dive). Revised 2026-11-23 to incorporate corrections from an independent security
review of commit `1c7927a`. Revised 2026-12-14 (ledger Phase 22) after the spec review and the
reverse-Lamport review of commit `507d955`: every claim is reduced to what its theorem says, and
each gap is listed under "Close the stated proof gaps" (§5) with the statement that would close
it ([review-2-statements.md](review-2-statements.md)). Phase 19 updated the evidence for the
[43 primary specs](../../specs.csv) and the three-library layout on 2026-12-15.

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
execution, no multimedia/3D, no network access ([Plan.md](Plan.md) §1). Most historical
PDF exploit chains need one of these; here there is nothing to exploit.
The bib-lean integration (a loopback HTTP client) was removed on 2026-12-10 (task 17.10, out of
scope): the viewer opens no network connection. A web address the user confirms goes to the web
browser, another program, which connects itself (§2.6).

### 2.2 Prove the rest

The core in `SRC/LEAN/CODE/LeanPdf/Core/` is pure Lean 4. Its rules forbid `IO`, `partial`,
`unsafe`, panics and `sorry`. Each theorem below applies to the function named in the
evidence column. Where the viewers call a different function, §5 lists the missing proofs.

| Property | Status today | Key evidence |
|---|---|---|
| S1 memory safety | holds (argued, not a theorem) | an argument from Lean's type system and the core's source rules (no `unsafe`, no FFI, no `partial`, no panics or `!` indexing), checked by the CI hygiene guard; axiom audit (`propext`/`Classical.choice`/`Quot.sound` only). The environment scan applies the same rules to code reached by strict modules in `jpeg2000` and `jbig2` |
| S2 totality on **any** input | **proven** | Lean checks termination of each definition. For the unbudgeted revision reader `loadChain`, the primary spec `loadChain_reads_bounded` replaces the old termination marker. Its counted copy returns the same result, parses at most `min(bytes.size, maxRevisions)` sections and lists distinct revision offsets on success. The M2 tests rejected xref `/Prev` cycles, cyclic `/Length`, self-containing object streams and `/Kids` cycles in < 0.01 ms. The cycle theorems (`loadChain_cycle_rejected`, `openDoc_cycle_error`, `walk_shared_error`) concern the unbudgeted readers. Tests exercise the viewer's budgeted readers (§5, proof gap 5). Since task 22.3, exhausting the total decode budget before detecting a cycle ends the open without repair. Lowering the revision or per-stream limit can still trigger repair (§5, proof gap 10). |
| S3 resource bounds | **proven** for what the theorems count, per operation; rejection of excess **tested** | Two classes of limit (table below): twelve limits make the function that checks them return `Error.limitExceeded`; the others degrade with a warning, a skip, a clamp or a crop. The proved bounds are on returned bytes, model steps and budget debits: decode output (`decodeStreamB_size_le` for the budgeted decoder the viewer uses, `decodeStream_size_le` for the plain one), the Flate pass's steps (`flateDecodeW_steps_le`, about a counted copy of the decoder: it counts the Flate pass only, not the predictor pass after it, and does not show that the real decoder does no work the copy leaves uncounted, §5 proof gap 18), the chain reader's section parses (`loadChainCounted_calls_le`), a decode budget per operation (1 GiB by default) threaded through the open, the sum of the decoded content streams of one page under a fresh budget (`page_contents_within_budget`), operators per page (cut at the cap). They do not bound the memory or time of a whole operation. That an input over a limit gives the error and never a truncated result is **tested**, not proved: the `bombs` suite rejects 74 decompression-bomb cases with `limitExceeded` (M3; §5 proof gap 9). Each per-page API call starts a **fresh** budget, so repeated calls (concurrent renders, thumbnails) multiply it; since 12.3 the viewer's work in flight is reserved in one pool and a search shares one allowance, and the worker has OS memory/CPU fences; since 12.3b the live Tk photos have their own pool, Save and XFDF export reserve their output, a whole-page image is capped at 10 Mpx (since 16.12 larger pages are drawn as tiles of the visible band) and each worker request has one decode budget (§5 item 0c) |
| S4 no ambient authority | holds | the core's type contains no `IO` — compiler-checked |
| S5 unverified-code isolation | holds (no FFI image decoders) | All image decoders use pure Lean. `Quarantine/` contains the JPEG and CCITT fax decoders and the `JPX` and `JBIG2` adapters for the two pinned packages. The environment scan checks reachable code (§2.2). It cannot prove decoder correctness. Pages render in the confined worker (§2.4), while the GUI parses the file itself and is unsandboxed. |
| S6 unambiguity | **proven**, for a strict open and for lookups | one winner per object id across incremental updates, newest-revision-wins (`Spec.Unambiguous`, `resolveEntry_eq_some_iff`) — the *ambiguity* half of shadow attacks: it settles which revision we display; signatures and other viewers' precedence rules are out of scope. Proven for the reference lookup over the strict chain reader without the decode budget, not for the budgeted reader the viewer runs (§5, proof gap 5), not for a repaired file, and not at `Api.openBytes` (§5, proof gap 10). That the merged section holds every object number of every revision (merge completeness) is not proved (§5, proof gap 11) |
| S7 local, visible failure | holds, scoped | structured `Error` values; `repaired` flag; a fault found while a page is interpreted or rendered (e.g. a malformed content stream) fails that page only, but a strict parse failure in an object the open or the page-tree walk reads (a page-tree node, a page dictionary, its `/Resources`, `/MediaBox`, `/CropBox`, `/Rotate`) fails the whole file by design — e.g. a repeated key in page 2's resource dictionary (issue #45) |
| S8 never modify in place | holds | explicit save emits `bytes ++ update` to a new file (or atomic temp+rename after the user confirms); the original bytes are a prefix. The `library` route of `Save.route` is left over from bib-lean: no caller passes it since task 17.10, and it stays for the C API's numbering (`FfiMarks.route`) |
| C2/C3/C6 text & geometry | **proven**, scoped | coordinate round-trips, glyph provenance; C6 (`pageText_glyphs`, stated for page content with annotations off) ties extracted glyphs to the display items of extraction's own interpreter run; rendering is a separate run, which the theorem does not cover — a *provenance* theorem: invisible text (`Tr 3`, OCR layers) is kept by default (`includeInvisible`), so search and copy can surface text not visible on the page. The viewers' search and copy run with annotations on and over the text laid out from the glyphs as shown, where marked content with `/ActualText` is replaced by its text (by MuPDF-compatible design); both are outside the theorem (§5, proof gap 13) |
| C5 spec ↔ implementation | **proven**, the object parser under a condition | lexer (`next_eq`: every input, every position), object parser (`parseObj_ok_iff`, round-trip `parseObject_print`), interpreter kernel (`step_iff_exec`) each proven ≡ their denotational spec. The interpreter theorem is about the operator kernel, not the page runner around it (§5 proof gap 7). The object parser's equivalence needs the whole rest of the buffer to tokenize, so it does not cover an object in a file with binary stream data after it (§5 proof gap 6) |
| C7 conservative writes | **proven** for the core writers | `save_appends_only` covers the add-only writer `writeAnnots` used in tests. `save_edits_appends_only` covers `writeUpdate`, which the viewers call through `Save.build` and `writeEdits`. Both leave the original bytes as a prefix, including the bytes of deleted notes (§4). A rewritten page is the page at the edited index and preserves every dictionary entry except `/Annots` (`writeUpdate_page_kept`). For untouched objects, `save_edits_preserve_untouched_objects` uses `c7Value'` and assumes the unbudgeted open reproduces the original file state. The viewer checks the result by reopening before writing. The proof does not extend to `Save.build` (§5, proof gap 12). |
| Raster faithfulness | tested, not proven (by design) | pixel differential vs MuPDF: 2,435/2,450 corpus pages within threshold (99.39%, M7) |

**The two classes of limit** (`SRC/LEAN/CODE/LeanPdf/Core/Limits.lean`; S3 above). Twelve limits make the
function that checks them return `Error.limitExceeded` with the kind in brackets. What happens
next depends on the caller: an open fails, a page whose content is over a limit fails that page,
an image over a limit is drawn as a placeholder or skipped, and a font program over a font limit
is ignored (the font dictionary's own information is used).

| Limit (default) | Over the limit |
|---|---|
| `maxInputBytes` (1 GiB) | the open fails (`inputBytes`); `Api.openFile` reads at most one byte more |
| `maxDecodedStreamBytes` (256 MiB) | the decoder fails (`decodedStreamBytes`); not final for the open |
| `maxDecodedTotalBytes` (1 GiB) | the operation's decode budget fails (`decodedTotalBytes`); since task 22.3 a final error for the open (no repair) |
| `maxImagePixels` (2²⁸) | the image decoder fails (`imagePixels`) |
| `maxObjectDepth` (256) | the object parser fails (`objectDepth`) |
| `maxObjects` (8,388,607) | the cross-reference or object-stream reader fails (`objects`) |
| `maxRevisions` (4096) | the chain reader fails (`revisions`); not final: the repair path runs |
| `maxFilters` (8) | the stream decoder fails (`filters`) |
| `maxFontGlyphs` (4096, Type 1), `maxCFFGlyphs` (65,535, CFF) | the font parser fails (`fontGlyphs`) |
| `maxFontSubrs` (32,768) | the font parser fails (`fontSubrs`) |
| `maxFontDicts` (256) | the CFF parser fails (`fontDicts`) |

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

Three more fields (`clipCacheSize`, `maxFormCacheEntries`, `maxFormCacheBytes`) size caches and
never change a result. `LimitKind` also has `xobjectDepth` and `opsPerPage`, which no function
returns.

**How the core's rules are checked** (`SRC/TOOLS/check-hygiene.sh`, issue #43, task 18.5).
Under `SRC/LEAN`, the strict rules cover `CODE/LeanPdf/{Core,Quarantine}`,
`CODE/LeanPdf/{Repair,Api}.lean`, all of `SPECS` and all of `PROOFS`.

* *Axiom audit* (`SRC/LEAN/TOOLS/axiom-audit.lean`, issue #43, task 18.3) checks the project
  modules under `LeanPdf`, `LeanPdfSpec`, `LeanPdfProof`, `MODELS`, `SPECS_FOR_HUMANS`
  and `SECONDARY_SPECS`, loading each executable root in its own environment. At Phase 19
  integration it checked 12,789 theorems and 38,949 declarations in total against
  `propext`, `Classical.choice` and `Quot.sound`, recomputing each declaration's axioms from its
  proof terms. The audited theorem count is compared with the environment's own; planted
  fixtures (`SRC/LEAN/TOOLS/fixtures/axiom-audit/`, run by `SRC/TOOLS/fixtures/axiom-audit/run.sh`: an `axiom`, `sorry`, `native_decide`, an axiom in a
  dependency) must fail. `SRC/LEAN/TOOLS/axioms.lean` remains as pins for the named theorems. It cannot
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
  evasion file rebuilt — fail it; a clean fixture passes. The two `deriving Repr` instances of
  nested inductives that were `partial` were replaced by hand-written structural instances (task
  18.11), so the scan's list of allowed `partial` constants is empty (an entry that is no longer
  `partial` fails).
* *The pinned decoders* (task 22.6). The environment scan applies the strict rules to
  every constant that strict modules reach through code in `jpeg2000` and `jbig2`.
  It rejects `partial`, `unsafe`, `@[extern]`, `@[implemented_by]`, panics and `IO`,
  and admits only the three standard axioms. The `envscan: dependency closure` line
  reports reached constants and modules for the current imports. The dependency
  exception list is empty.
  The environment scan counts a module as a dependency if it lies outside the six project
  prefixes above and the toolchain's library. The capability scan
  (`SRC/LEAN/TOOLS/capscan.lean`, §2.6) treats both packages like project code
  outside the interpreter. Any `@[extern]` counts as a capability, whatever its type.
  Initialisers and users of `unsafeIO` count as entry points. Tests plant violations
  in a fixture dependency. The environment scan rejects a `partial` definition and a
  pure-typed `@[extern]`. The capability scan rejects a pure-typed `@[extern]` and an
  initialiser that accesses the file system. These scans inspect elaborated constants
  reached through code. They leave out dependencies mentioned only in types or proofs.
  The toolchain and compiler remain trusted. Neither scan establishes what either
  decoder computes.
* *What neither scan checks:* code that runs at **elaboration time** and leaves no constant
  (`#eval`, `run_cmd`, a custom elaborator or macro from a non-strict module); options a macro
  emits that change checking without a trace — `set_option debug.skipKernelTC` adds
  declarations the kernel never checked (the backstop is CI's `SRC/TOOLS/lean4lean-check.sh`,
  which re-type-checks every declaration of `LeanPdf.*` with a second kernel); calls made
  indirectly — the run-time rules apply to **direct** references only, so a strict definition
  calling a non-strict project function, or a library function, that panics or traces passes
  (only axioms are followed transitively); constants outside the strict modules (the
  shell), which only the axiom audit and the capability scan cover; and constants of the pinned
  decoders that the strict modules do not reach through code.

### 2.3 Architecture that keeps the proofs meaningful

* **Typed boundaries**: once xref resolution produces an object, downstream layers receive
  Lean structures, never raw byte offsets — parsing bugs cannot be re-triggered.
* **Every recursion is measured**: `/Prev` chains, object streams, page tree, form
  XObjects, Type 3 glyphs, patterns, CMap chains — visited sets or proven fuel (§5.2).
* **Repair is quarantined**: the lenient path (proven total and bounded) runs only when the
  strict parser fails, and its output must pass the same strict validation, flagged
  `repaired := true`.
* **The shell is thin and outside the TCB for document data**: Tk UI code makes no parsing
  decisions; its Tk-free logic modules carry `#guard`s and theorems (e.g. the proven
  injection-free `Tcl.quote`, so no document data is ever spliced into script text; an
  external address is displayed as proven-printable ASCII and goes to the web browser only after
  the user confirms it, §2.6). Every constant
  Tcl script and command the viewer defines passes the reference monitor's Tcl check (no
  `socket`, `open`, `exec`, `file` or `send` as a Tcl word: `#guard`s in `Menu`/`Viewer`,
  task 17.6), and as a belt the Tk shim deletes `exec`, `socket` and `send` right after Tk
  starts. `open` and `file` stay, because Tk's own file dialog uses them.
* **The write path is held to the same bar**: the annotation writer is a core function with
  C7 (the theorems are about the writer `writeUpdate`, not about the viewers' `Save.build` that
  calls it; §5 proof gap 12); encrypted files are annotated with the document's own handler; the
  result is strictly re-parsed before a byte reaches disk. The writer refuses a repaired
  document (rule W1, `planUpdate`), so Save never writes into a file that opened only through
  repair. The macOS C marks API (`leanpdf_marks_create`) opens the bytes with repair allowed and
  takes no strict option; a store of a repaired document can be edited but not saved.
  Since task 22.2 Save supersedes only notes: an `/Annots` entry is taken as one of ours only
  when its `/Type` is absent or `/Annot`, a highlight's `/Popup` only when it names a popup
  annotation, the writer refuses to supersede an object the newest trailer names (`/Root`,
  `/Info`, `/Encrypt`), and the strictly reopened page list must equal the original's
  (`Save.pageCheck`; suite `save-roles`). **Limit**: a crafted file can give one object without
  `/Type` two roles — a note of ours that is also, say, the catalog's `/AcroForm` dictionary —
  and an edit of the note supersedes it in its other role too. Only a scan of every reference
  in the document would see the second role; the original revision stays intact as the file's
  prefix ([viewer.md](viewer.md), "Saving marks into the PDF").

### 2.4 The confined document worker (tasks 12.2a, 12.2b)

The `worker` executable (`SRC/LEAN/CODE/LeanPdf/Shell/Worker/`) receives a document as **bytes** over
stdin and answers render, text, outline and link requests over stdout; the client starts it
with an empty environment and `/` as working directory, and can kill it at any time. Since
12.2b it confines itself before it reads its first request (`Sandbox.prepare`,
`SRC/NATIVE/c/worker_sandbox.c`):

1. **Environment**: a non-empty environment makes it refuse to serve (exit 3). The client
   passes none (`inheritEnv := false`), so `$HOME` and any credential of
   the GUI never reach the process that parses untrusted bytes.
2. **Fonts first**: the substitute fonts are read from the fixed system font directories,
   every file in full, *before* confinement (measured: worker startup 7.8 → 13.0 ms median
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
  file planted in a system font directory is still parsed — by the verified font code, in
  the confined process.
* The confined worker can still burn CPU and memory up to the core's limits, write
  anything to its stdout (the client caps and decodes every frame) and to stderr; the
  client's deadline kill is the bound on time.
* Descriptors inherited from the parent stay usable; the client passes only
  stdin/stdout/stderr.
* The GUI process itself (Tk, the C shim, clipboard, saves) is not
  sandboxed (item 7 below; the macOS app is signed ad hoc with no entitlements, so no App
  Sandbox either). Since task 12.2c both viewers render in the worker. Since task 29.9 the Tk
  viewer also opens documents there and opens nothing without a worker; Save and the preview of
  edited saved marks still parse the file in its process. The macOS app still parses the file
  itself (page tree, labels, open settings, attachments, layers, Save). When the worker stops, the
  viewer shows its mapped exit reason.
* Running the worker inside an already sandboxed app (e.g. a future App-Sandboxed macOS
  shell) may make `sandbox_init` fail; the worker then refuses to serve (task 11.x decides).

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

Proofs show we meet *our* spec; testing ties the spec to the world (§7): differential
testing against qpdf (71,854/71,854 objects, 2,450/2,450 pages agree), MuPDF and pdftotext
(text similarity 0.9949; 5.7 M glyph positions within tolerance), pixel diffs, continuous
fuzzing (no panics — as the totality proofs predict), the adversarial suite (Bogk cycles,
bombs, hostile names), a corpus dashboard where regressions block merge, and CI that greps
the core for forbidden constructs and audits axioms on every build.
For the unverified layers (C shims, Swift, the linked runtime, the bundle) CI runs
`SRC/TOOLS/capability-scan.py` (task 17.7): our objects and call sites in the built `viewer`,
`worker` and `LeanPdf.app` may reference no camera, microphone or network API, no such
library or framework may be linked, and no plist may carry a camera/microphone usage key or
a device/network entitlement.

### 2.6 Capability guarantees: camera, microphone, network, files (Phase 17)

The shipped Lean executables (`viewer`, `worker`, `inspect`) are written over an effect
type whose values are data. `LeanPdf.Shell.Effect` defines `Capability`, the operation
signature `Op` (one constructor per primitive the programs may perform), the deep monad
`App`, and a pure **reference monitor** `Policy.check`. Each executable's `main` is
`Run.run backend cfg program`. The interpreter `LeanPdf.Shell.Run` matches on `Op`, runs
`Policy.check` before every operation, and maps each allowed operation to one `IO`
primitive. The model semantics `App.Reach` applies the same check, so the theorems below
hold **for every `App` program**, whatever the event order or Tk callback nesting, and
therefore for ours. Each claim is labelled with the level at which it holds.

| Claim | Level | Where |
|---|---|---|
| No operation is labelled as a camera, microphone or network operation: `Capability` has `.camera`, `.microphone` and `.network`, and the label table `Op.cap` maps no `Op` to them. This is a marker of the design, not a proof about behaviour: the labels are written by hand, and neither the monitor nor the interpreter reads them. What each operation does rests on the hand-reviewed interpreter and the two scans below; for the `tcl` and `tclScript` operations (labelled `ui`) it rests on the Tcl word check and the deletion of Tcl's `socket` | **Proven** (labels only); behaviour: reviewed + CI-enforced | `no_camera`, `no_microphone`, `no_network` (`∀ o : Op α, o.cap ≠ …`) and the trace forms `no_*_trace` |
| Every file operation in every reachable trace is justified by an earlier grant. A read needs a grant minted by the open or save dialog, a file dropped on the window (read-only), a confirmation or a command-line grant, or is a startup-font read before startup ends. A write needs a writable grant (save dialog, overwrite confirmation, inspector output) or names a file directly inside an inspector output folder. A metadata query names a granted path, a resolved name returned earlier, or the folder of one. A command-line grant names only a command-line argument (or the part after `=` in one) or a value an earlier `getEnv` of an inspector output variable returned, and only the inspector's monitor configuration allows a writable one | **Proven** | `fs_ops_user_justified`, `cliGrant_named` |
| There is no delete: the only file operations are read, write, create-folder, query and the startup font read. An atomic save's temp file is created, renamed and cleaned up inside the one write primitive | **Proven** | `fs_ops_covered` |
| The files-touched list is complete. The monitor's log equals the trace's file projection (operations are logged when issued, so failed attempts appear), and the Tk panel's rows are formatted from that log; that Tk displays them is shell code | **Proven** (log, row formatting) | `filesTouched_eq_fsOps`, `filesTouched_log_unchanged`, `Menu.panel_eq_fsOps` |
| No Tcl command the Lean side emits contains `socket`, `open`, `exec`, `file` or `send` as a word, and none uses a numeric escape to spell one. Every constant script the viewer defines passes this check by `#guard` | **Proven** (stream); `#guard` (scripts) | `tclStream_safe`, `tcl_words_checked`; `Menu.scriptPasses` |
| The worker's serve loop, for every input, issues only stdin/stdout/stderr, clock and lifecycle operations. Before confinement it reads fonts, applies its fences and confines itself | **Proven** | `worker_ops_stdio_only`, `Startup.worker_program_ops` |
| The shipped executables `viewer`, `worker` and `inspect` can start two things: our own worker binary, whose path is fixed by the interpreter and not taken as an argument, and, only for a web address the user confirmed (next row), the system's opener: `/usr/bin/open` on macOS, the first `xdg-open` in the absolute folders of `PATH` on Linux, `ShellExecuteW` on Windows. The opener gets the address as one argument, without a shell. (The macOS C API is different: `leanpdf_lean_doc_open_bytes`/`_open_file` start the worker at the path the C caller passes, or `worker` beside the running executable when it is empty; they are its only exports that may spawn, see the row on `LeanPdfFfi`) | **Proven** (no other `Op` starts a process) + interpreter | `Op.workerSpawn`, `Op.openUri`; `Run.lean`, `Run/Tk.lean` (`systemOpener`) |
| The Tk viewer hands an address to the web browser only when the External link dialog for exactly that address was answered Open in Browser earlier in the run. Each such answer allows at most one opening. The address starts with `http://` or `https://` (any case) and holds only visible ASCII characters. The answer is the model's record, not proof that a person clicked. That the dialog shows the address and that the browser gets it unchanged rests on the interpreter, the shim and Tk. What the browser does is outside the claim | **Proven** (in the model); no test opens a real browser | `web_address_confirmed`, `browser_ops_covered` (only `Op.openUri` has the capability `browser`) |
| The macOS app hands an address to the browser only from its own External link dialog, for an address the core calls openable. `web_address_confirmed` does not cover this Swift code | **Checked, not proven**: `build.sh` fails when the sources use `NSWorkspace` or Launch Services outside the one call; the app self-test and the smoke session check every way out of the dialog, with a recorder in place of the browser | `WebOpener.open` in `SRC/NATIVE/macos/App/LinkController.swift`; `SRC/NATIVE/macos/build.sh`; `SRC/NATIVE/macos/App/SelfTestLinks.swift` |
| No Lean code reachable in the executables `viewer`, `worker` and `inspect` (from `main`, the initialisers, closed terms using `unsafe*IO`, and `@[export]`s) performs raw effectful IO outside the interpreter modules `LeanPdf.Shell.Run*`. This covers the file system, processes, environment, stdio, clock, randomness, sockets and every `@[extern]`. The test executables and `extract` are not scanned | **CI-enforced** | `SRC/LEAN/TOOLS/capscan.lean`, run by `SRC/TOOLS/check-hygiene.sh`; the allowlist is empty; planted violations fail it |
| Every `@[export]` of the macOS C API library `LeanPdfFfi` (lakefile `ffiModules`, linked into LeanPdf.app) reaches exactly the capability classes recorded for it, counting primitives inside `Run*` too. Only `open_bytes`/`open_file` reach files, environment, the executable's own path and spawning (plus stderr and the clock); `test_render` (tests only) the font search; `raise`/`shutdown` the clock; `submit` the clock and the C delivery callback; three marks exports the wall clock; the other 144 exports and the initialisers nothing. These exports are plain `IO` called from C: no reference monitor and no theorem covers them, and a closure stored in the document handle counts for the export that builds it | **CI-enforced** (recorded policy, not proven) | `SRC/LEAN/TOOLS/capscan.lean` (exports found by attribute; no line, an extra class or a stale line fails), `SRC/TOOLS/capscan-ffi-policy.txt`; a planted capability in an FFI-reachable module fails it |
| Our objects and call sites in the built `viewer`, `worker` and `LeanPdf.app` reference no camera, microphone or network API. No such framework is linked. No plist carries a camera/microphone usage key or a device/network entitlement | **CI-enforced** | `SRC/TOOLS/capability-scan.py` (§2.5) |
| Tk's own `exec`, `socket` and `send` commands are deleted before any Lean-emitted Tcl runs | **Belt** (runtime) | `leanpdf_tk_init` in `SRC/NATIVE/c/tk_shim.c`; smoke case 1l |
| A compromised worker cannot open files or reach the network | **Kernel-contained** | §2.4 (seatbelt / seccomp) |
| The macOS app's Files Touched window lists what the Swift shell opened, saved, exported, imported and saved as an attachment. The log is a record the Swift code writes at those call sites; nothing forces a new call site to write it | **Checked by tests, not proven**: the app self-test checks the log after an open, a save, an XFDF export and an XFDF import (not attachment saves); the binary scan does not look at file access | `SRC/NATIVE/macos/App/FilesTouched.swift`, `SRC/NATIVE/macos/App/SelfTestSave.swift` |

**What stays trusted, said plainly.**
* The interpreter. `Run.lean` (≈415 lines) and its backends `Run/Tk.lean`,
  `Run/Worker.lean`, `Run/Read.lean` and `Run/Fonts.lean` (≈470 lines together) are the
  audited residue. One `match` arm per `Op` performs the primitive it names, after the
  monitor allows it.
* Tcl/Tk. Tk's file dialog uses Tcl's own `file`/`glob`/`open` internally, which is why
  only `exec`, `socket` and `send` are deleted. Tk 9's start-up on X11 runs `exec ps`/`xrdb`
  before the deletion.
* The C shim (`SRC/NATIVE/c/tk_shim.c`). It reads the names of files dropped on the window from the
  window system (XDND, `WM_DROPFILES`, `::tk::mac::OpenDocument`; at most 10,000 files and 4 MiB of
  names), so a grant of source `drop` is as good as this code. It calls `ShellExecuteW` on
  Windows, and on Linux and macOS it marks the descriptors that Tk has opened close-on-exec, so
  that the worker and the opener of a web address do not inherit them.
* AppKit, Swift and the OS. The macOS app's own file access is Swift code, not covered by a
  proof: the Files Touched log records the accesses the Swift code logs at its call sites, and
  the app self-test checks it for an open, a save, an XFDF export and an XFDF import; the binary
  scan (`SRC/TOOLS/capability-scan.py`) checks for camera, microphone and network references, not
  file access. The app is signed ad hoc without entitlements, so no App Sandbox confines it.
* The Lean runtime and compiler (§4).

**Honest exceptions, named in the statements.**
* Startup font reads: the viewer and inspector before the first event, the worker before
  confinement.
* The worker's font read lives in the worker's own monitor, so the viewer's panel does not
  list it.
* The bytes the Swift shell hands to the C API.
* `randomBytes` reads `/dev/urandom` inside its primitive.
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
   validators only, none proving resource bounds, none touching rendering or text. SafeDocs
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
   reconstruction is lossy — containment itself is not. Our *core* has nothing to contain
   (no IO by type), but the viewer process — Tk, the C shim, clipboard, saves —
   does, which is why process isolation composes with our approach (§5).

What no other project provides: machine-checked termination of full xref resolution,
proven bounds on decoded output (that a bomb gives an error rather than a truncated result is
tested), proven unambiguity across revisions for a strict open, text provenance
within the extraction run (C6), a repair path proven total and bounded that never overrides a strict parse
— and an *annotation writer* with machine-checked conservativity theorems (C7).

## 4. Residual trust (what a honest attacker model still includes)

* **The Lean kernel and compiler.** Theorems are checked by Lean's kernel (small, but
  trusted); the Lean→C compiler and runtime are entirely unverified — a miscompilation
  could break a "proven" property at runtime.
* **The capability interpreter** (§2.6): `LeanPdf.Shell.Run` and its backends perform each
  monitor-approved operation with one `IO` primitive. They are audited, not proven, and the
  capability theorems are about the model they implement.
* **The C shim and Tk.** `SRC/NATIVE/c/tk_shim.c` and the Tcl/Tk libraries are C in the shell process.
  They never parse document bytes, but they share the address space with everything else.
* **The OS sandboxes.** The worker's confinement (§2.4) trusts the macOS seatbelt (a
  deprecated, undocumented profile language) and Linux seccomp, plus the small
  `SRC/NATIVE/c/worker_sandbox.c` that installs them; the Linux filter is exercised by the confinement
  probes on Linux CI, which test chosen calls, not the whole kernel interface.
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
  weaken them (defaults are measured, e.g. 256 MiB per decoded stream and a 1 GiB decode budget
  per operation). A caller who lowers `maxRevisions` or `maxDecodedStreamBytes` far enough can
  send a cyclic file to the repair path (§5, proof gap 10).
* **The pinned decoders.** The pure Lean packages `jpeg2000` and `jbig2` live outside
  this repository. Their revisions are in `lake-manifest.json`. The hygiene guard checks
  reachable code (§2.2, “The pinned decoders”). The `Quarantine.JPX` and `Quarantine.JBIG2`
  adapters check image dimensions. The scans cannot establish that the pixels are correct.
* **Process**: one project's self-run tests; no independent red team or audit yet.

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
    worker exists and confines itself (macOS tested; Linux run on CI; §2.4); since task 12.2c
    both viewers render in it, while the GUI still parses the file (§2.4).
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
    Still open: the open document's bytes and parse are bounded by `maxInputBytes`, not a pool;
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
   differ, as shown by `SRC/TEST/golden/xref/repair-diff.pdf`. These results concern parsing.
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
   decode budget. The viewer runs the budgeted twins (`loadChainB`, `ofSession`), which make
   the same checks in the same order. The section-count and distinct-offset guarantee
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
   image's own width and height. The primary spec `toScreen_corner_r0` and its description
   now list the four `Geom.toScreen_corner_*` lemmas. They fix the orientation at each
   rotation, which the coordinate round trips alone cannot establish. It remains to prove
   that the viewer's `renderDocPage` produces `Clip.pageSize` for the CropBox, zoom and
   rotation, and that it paints through the matrix named by `toScreen_eq`. That theorem
   holds by definition and does not mention the renderer. Statements on file include
   `renderDocPage_size`, `toScreen_renderer` and `toScreen_corners` (the API version).
9. **Limit handling** — For the twelve error limits (§2.2), the `bombs` suite exercises
   decoder cases that should return `limitExceeded` instead of truncated data. A proof of
   this behavior is missing. It also remains to show that raising a limit preserves the
   result of a successful call. The proved S3
   bounds are on returned bytes, model steps and budget debits, not on the memory or time of a
   whole operation; fifteen limits degrade by design (§2.2, "The two classes of limit").
   Statement on file: `decodeStream_limit_mono` (and a twin for `decodeStreamB`).
10. **Open theorems at `Api.openBytes`** — `openBytes_strict` proves that a strict-mode
    success has a false repair flag. Several stronger results remain open at the public
    entry point. They include newest revision wins for the
    document `Api.openBytes` returns (`openBytes_lookup_newest`; proved by the reviewer except
    for the bridge `loadChainB_sound`); strict mode equals the strict path at `Api.openBytes`
    (`openBytesStrictOnly`, `openBytes_strictOnly`, and `openBytes_strict_doc`; today
    `openFileBLogged_false` states it one level below); a cyclic `/Prev` chain is rejected by
    `Api.openBytes` with a final error (`openBytes_cycle_final`). Since task 22.3 the last one
    holds at every budget the suite `prev-cycle-budget` tries, and is proved only for the
    unbudgeted reader (`Core.Open.openFile_cycle`). A known hole remains: lowering
    `maxRevisions` or `maxDecodedStreamBytes` far enough makes the strict path stop with a
    non-final error before the revisit, so the repair path runs (`xrefstm-prev-cycle.pdf`
    under `maxRevisions := 1` opens repaired). `/Kids` cycles at the public open: proof gap 5.
11. **Merge completeness** (one meaning per file beyond lookups) — that the merged section
    holds an object number iff some revision lists it, and that a document opened without
    repair has the merge of the file's chain as its section. The retired row
    `mergeChain_keys_nodup` held of every function into a sorted section. Statements on file:
    `mergeChain_keys_iff`, `openBytes_section`.
12. **Save** — C7 covers the core writers (`save_appends_only`, `save_edits_appends_only`,
    `save_edits_preserve_untouched_objects`, `writeUpdate_page_kept`). No theorem covers
    `Save.build`, which plans edits with `Save.edits` and calls `writeUpdate` through
    `writeEdits`. The object preservation theorem assumes that `Open.openFile` reproduces
    the original file state. This follows from `openFile_self` for an unbudgeted
    `Doc.openDoc` without repair. It remains unproved for the viewer's budgeted
    `Api.openBytes`. The viewer checks the page list at run time
    (`Save.pageCheck`, task 22.2). Page-tree preservation remains unproved.
    The route that writes into the opened file
    without asking (`Save.route` and its `confirmed` flag) and the disk-changed check are not
    tied to a theorem; the C marks API has no strict option (§2.3). The two-roles limit of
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
    work the copy leaves uncounted. Statement on file: `flateDecode_work_le` (the bridge
    conjoined).
19. **Liveness** — every theorem above is a safety property: a core that rejected every file
    would satisfy them. Nothing proves that a well-formed file opens, that a valid save
    succeeds, or that a supported stream decodes; the corpus and differential tests are the
    evidence. None on file.

### Shrink the trusted computing base
5. **External proof checking in CI**: re-check the whole development with an independent
   checker (lean4lean) so the trusted base is the small kernel algorithm, not the Lean
   implementation.
6. **Probe the unverified compiler**: run the test suites both interpreted and compiled and
   diff results (cheap, catches Lean→C codegen bugs in our hot paths); track verified-
   codegen work in the Lean ecosystem.
7. **Process-isolate the shell**: run the viewer under an OS sandbox profile — no network,
   read access to the opened file, write access only to the chosen save target (macOS App
   Sandbox / Landlock + seccomp on Linux). This is Dangerzone-style defense in depth *on
   top of* the proofs: it contains Tk/C-shim compromise, which the proofs do not cover.
8. **Audit the C shim**: it is small by design; keep it reviewable, consider generating the
   event-dispatch tables from Lean.

### Strengthen the evidence
9. **Independent adversarial review**: an external red team or audit of core + writer + 
   shell (SafeDocs had DARPA's red team; we have only self-run suites), and a public bug
   bounty once released.
10. **Fuzzing at scale**: OSS-Fuzz onboarding; structure-aware fuzzers for fonts, filters
    and now the *writer* (fuzz marks and documents, assert C7's runtime counterpart);
    add veraPDF and Arlington PDF Model cross-checks of both parsed and written files to
    catch spec misreadings our differential trio shares.
11. **Hostile corpus**: extend the adversarial suite with in-the-wild exploit samples
    (FORCEDENTRY-class JBIG2, shadow-attack suites, polyglots) — all should die on the
    excluded-feature or limit paths; document each.

**What exists now (task 12.6).** The rig for items 5, 6 and 10 is in `SRC/TOOLS/`; its CI jobs
(`lean4lean`, `compiled-vs-interpreted`, `viewer`, and the pinned-corpus positions/pixels steps)
are in `.github/workflows/ci.yml` since 2026-11-24.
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
  pass. A kernel rejection prints `FAIL`, a tool crash `CRASH`, a time-out `TIMEOUT` (the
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
    scan covers externs and initialisers (§2.2, “The pinned decoders”). Adding another
    dependency needs a Decisions entry. Keep Batteries out of `Core/` proofs and check
    reproducibility and signatures before distribution.
14. **Process discipline** (already policy, worth stating): never widen the grammar without
    extending the proofs; every spec deviation recorded; limits changes need a theorem
    re-check; proof patterns documented against the bus factor.

## Sources

[Plan.md](Plan.md) §1–§5 (threat model, properties, architecture) ·
[progress.md](../../progress.md) exit criteria (theorem names, measurements) ·
[comparison.md](comparison.md) and [safedocs-comparison.md](safedocs-comparison.md)
(project-by-project tables and references: Bogk & Schöpl 2014, Li et al. 2021, Caradoc,
SafeDocs/DaeDaLus PLDI 2024, EverParse/EverCBOR, pdf.js, MuPDF/pdfium, Dangerzone).
