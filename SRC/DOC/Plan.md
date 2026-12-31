# LeanPDF — Project Plan

**A formally verified PDF viewer, written in Lean 4.**

No formally verified PDF reader exists today. The verified work in this space covers parsers
only, usually for restricted subsets: a 2014 Coq parser with a termination proof
([Bogk & Schöpl](https://ieeexplore.ieee.org/document/6957304/)), a 2021 ACL2 proof-of-concept
parser ([Li et al.](https://ieeexplore.ieee.org/document/9474323/)), and DARPA SafeDocs tooling
([DaeDaLus](https://www.galois.com/project/daedalus), Parsley) that generates memory-safe but
unproven parsers. Nobody has verified xref resolution end-to-end, text extraction, or any part
of rendering. That is the gap this project fills.

---

## 1. Vision and scope

### What we build

A PDF viewer and annotator whose core is a pure, total, resource-bounded Lean program. It
never rewrites a file: the only write is an explicit save of the user's annotations, appended
as an incremental update that keeps the original bytes as a prefix (S8, C7; annotations since
Phase 9, wording revised 2026-11-30 with the human's agreement):

```
bytes → Except Error Document            -- parse (untrusted input)
Document → PageIndex → DisplayList       -- interpret content streams
DisplayList → Bitmap                     -- rasterize
Document → PageIndex → PositionedText    -- text extraction with glyph positions
```

A thin, unverified shell (window, scrolling, clipboard) drives the core. The core has no `IO`
in its type, so it provably cannot touch the network, filesystem, or other processes.

### What we deliberately leave out

These are features in the negative — most historical PDF exploits lived here:

- JavaScript
- Interactive forms (AcroForm / XFA)
- Launch actions, GoToR (links to other files), embedded file execution
- Multimedia, 3D content
- Network access (none: the optional loopback connection to a local bib-lean server, built in
  Phase 10 as shell code, was removed in task 17.10; amended 2026-12-14)
- Rewriting or editing the file's existing bytes (saves only append, S8)

### Target corpus

Academic and office PDFs: LaTeX output (pdfTeX, LuaTeX, XeTeX), Word/LibreOffice exports,
publisher PDFs (Elsevier, Springer, ACM, IEEE), matplotlib/R figures, scanned papers.
Success is measured against a real corpus (see §7), not against the spec alone.

---

## 2. Prior art and what we take from each

| Project | What it did | What we take |
|---|---|---|
| [Bogk & Schöpl 2014 (Coq)](https://ieee-security.org/TC/SPW2014/papers/5103a198.PDF) | Subset parser, termination proof via decreasing input length; showed xref cycles hang every real reader | The problem statement: **totality of xref resolution is the crown jewel**. Their crafted-file DoS becomes our regression test |
| [Li et al. 2021 (ACL2)](https://conferences.computer.org/sp/pdfs/spw/2021/893400a142.pdf) | Verified reference parser + semantic validator | The pattern: executable reference spec first, efficient implementation proven equivalent later |
| [DARPA SafeDocs](https://www.darpa.mil/research/programs/safe-documents) / [DaeDaLus](https://www.galois.com/project/daedalus) | Reduced PDF to an unambiguous, verification-friendly subset; generated parser survived red-teaming with zero defects | The strategy: **subset first, widen later**. Their format description is a starting point for our spec |
| [Caradoc (ANSSI, OCaml)](https://github.com/ANSSI-FR/caradoc) | Strict + relaxed parser pair, formal grammar for restricted syntax, object type checker | The two-parser architecture: strict path proven, repair path quarantined (§5.4) |
| EverParse / [EverCBOR](https://www.microsoft.com/en-us/research/wp-content/uploads/2025/10/evercbor.pdf) (F*) | Parsers proven memory-safe, functionally correct, non-malleable — but for CBOR, not PDF | The methodology: denotational spec → parser ⇄ serializer round-trip proofs |

---

## 3. Architecture

```
┌────────────────────────────────────────────────────────────┐
│ Shell (unverified, thin)                                   │
│   window, scrolling, selection UI, clipboard, file open    │
└───────────────┬────────────────────────────────────────────┘
                │ pure function calls, structured values only
┌───────────────▼────────────────────────────────────────────┐
│ Verified core (pure Lean, no IO)                           │
│                                                            │
│  Layer 1  Lexer / object parser        (total, proven)     │
│  Layer 2  Xref + trailer + revisions   (termination proof) │
│  Layer 3  Filters: Flate, A85, AHx…    (bounded output)    │
│  Layer 4  Document structure            (acyclic page tree)│
│  Layer 5  Content-stream interpreter    (bounded state)    │
│  Layer 6  Fonts + text extraction       (position mapping) │
│  Layer 7  Rasterizer                    (tested, not proven)│
└───────────────┬────────────────────────────────────────────┘
                │ sandboxed, no capabilities
┌───────────────▼────────────────────────────────────────────┐
│ Quarantine zone (FFI, separate process, if used at all)    │
│   DCT (JPEG), JPEG 2000, JBIG2 decoding                    │
└────────────────────────────────────────────────────────────┘
```

Design rules:

1. **Values crossing layer boundaries are well-typed Lean structures**, never raw byte offsets.
   Once Layer 2 resolves an object, downstream layers cannot re-trigger parsing bugs.
2. **Every recursive structure in the format carries a fuel/measure argument** justified by a
   proof, or an explicit visited set: `/Prev` chains, object-stream indirection, page tree,
   form XObjects, Type 3 glyphs, pattern recursion, CMap `usecmap` chains.
3. **No `panic!`, no `!` indexing, no `partial def` in the core.** CI greps for these
   (`partial`, `unsafe`, `panic!`, `Array.get!`, `sorry`) and fails the build.
4. **FFI code never parses.** If we use a C decoder for JPEG, it receives length-checked
   buffers, runs in a subprocess with no file/network access, and its output is re-validated
   (dimensions, size) before entering the core. JBIG2 via FFI is how FORCEDENTRY happened —
   so JBIG2 ships late, written in Lean, or not at all.

---

## 4. The properties (what "verified" means here)

### Security properties — proven

What each word means (rule of the hardening phase, agreed 2026-11-25): a property is **proven** for what a
theorem states and **enforced** for what CI checks on every build. What the binary does beyond the
model (wall-clock time, the Lean→C toolchain, the process the code runs in) is **measured** or
**contained** by the OS. [safety.md](safety.md) §2.2 says which, with the figures.

| # | Property | Statement sketch |
|---|---|---|
| S1 | Memory safety | An argument from Lean's safe fragment, not a theorem: an indexed access in the strict modules carries a proof that its index is in range, and the proof replaces the run-time check. The premises are **enforced** on the built environment of the strict modules: axioms only `propext`, `Classical.choice`, `Quot.sound`; no `unsafe`, `partial`, `@[extern]` or `@[implemented_by]` beyond compiler-generated ones; no FFI in the core. The code the core reaches in its two pinned pure Lean decoders, JPEG 2000 and JBIG2, is held to the same rules (task 22.6). The Lean→C compiler and runtime are trusted, and **exercised** by an assertions build (runtime array asserts on) and a compiled-vs-interpreted comparison; the hand-written C runs under sanitizers on Linux and macOS (amended 2026-12-24, Phase 29) |
| S2 | Totality / termination | Every core function is `def` (not `partial`), accepted by the termination checker, on **every** byte string — including xref cycles, self-referencing `/Length`, cyclic page trees, recursive XObjects. The code of the one dependency the core reaches, the pinned pure Lean JPEG 2000 decoder, is held to the same rules by the hygiene guard's environment and capability scans (amended 2026-12-14, Phase 22, task 22.6) |
| S3 | Bounded resources | For explicit limits L (decompressed bytes, image area, stack depths, object count, ops/page, drawing and image work per page): **proven** are bounds on returned bytes, model steps and budget debits, each for the function its theorem names. Wall-clock time and memory of the compiled code are outside the model: **measured** by a scaling suite (time at 2n at most 3× the time at n for every accumulating structure probed), adversarial files with time budgets and long-input fuzzing under linear budgets, and **contained** in the viewers by the worker's deadline and memory/CPU fences. There are three classes of limit (amended 2026-12-14, Phase 22, and 2026-12-24, Phase 29; tables in `SRC/DOC/safety.md` §2.2): twelve limits make the function that checks them return a structured `Error.limitExceeded` (what follows depends on the caller: the open or the page fails, an image becomes a placeholder, a font program is ignored); the work allowances stop a page, which is kept and marked incomplete; the others degrade by design with a warning, a skip, a clamp or a crop. That excess is an error and never a truncation is tested, not proved |
| S4 | No ambient authority | The core's type contains no `IO`. Checked by the compiler, enforced by code review on the boundary module. The code of the one dependency the core reaches, the pinned pure Lean JPEG 2000 decoder, is held to the same rules by the hygiene guard's environment and capability scans (amended 2026-12-14, Phase 22, task 22.6) |
| S5 | Isolation of unverified code | There is no FFI decoder: every decoder is pure Lean. The viewers' document work (open, render, text, links, save, previews) runs in a separate worker process, confined by the OS sandbox (no file contents, network or new processes; empty environment) and killed at a deadline. A scan of the built environment (**enforced**) shows that the release GUI programs of both shells run no PDF parser, interpreter, rasterizer or writer on a document, beyond recorded exceptions; they still parse XFDF files. The GUI process itself is not sandboxed. The confinement is tested, not proven; the worker protocol's codec has proven round trips and frame bounds (amended 2026-12-24, Phase 29) |
| S6 | Unambiguous interpretation | Each (file, object id) resolves to at most one object, even across incremental updates; parse is deterministic: `parse bytes = parse bytes` trivially, but also *version-stable* via the executable spec |
| S7 | Local, visible failure | A malformed object/page yields `Error`, never an exception; a fault found while page n is interpreted or rendered does not affect page m, but a strict parse failure in an object the open or the page-tree walk reads (a page dictionary, its `/Resources`) fails the whole file; repaired files are flagged `.repaired := true` |
| S8 | Integrity & privacy | The core never modifies a file in place (S4); on an explicit save the annotation writer emits `bytes ++ update`, the original bytes a prefix (C7), to a new file or over the opened file after the user confirms (temporary file + atomic rename; amended 2026-11-23 by the human; bib-lean's `PUT` route was removed with bib-lean in task 17.10, amended 2026-12-14); permission flags treated as advisory; no network in the core, and since task 17.10 none in the shell either |

### Correctness properties — proven

| # | Property | Statement sketch |
|---|---|---|
| C1 | Determinism | Core is pure ⇒ free |
| C2 | Coordinate round-trips | `toScreen zoom rot ∘ toPage zoom rot = id` for all zoom > 0, rot ∈ {0,90,180,270} (over ℚ; the float version tested, with proven error bound if feasible) |
| C3 | Text ↔ position | Every extracted char maps to a glyph bbox; selection is monotone in extraction order; highlight → text span → rectangles round-trips |
| C4 | Repair conservativity | On files accepted by the strict parser, repair path ≡ strict path |
| C5 | Spec conformance | Efficient parser ≡ executable denotational spec (the EverParse pattern) |
| C6 | Text provenance | Every extracted glyph comes from a display item of text extraction's own interpreter run over the same page content (anti text-poisoning). This is provenance within extraction's run, stated with annotations off: rendering is a separate run and the theorem does not tie the two together, and invisible text (`Tr 3`) is kept (amended 2026-12-14, Phase 22; was "derived from the *same* interpreter pass") |
| C7 | Incremental update is conservative | `writeAnnots doc marks = bytes ++ update` (ISO 32000-2 §7.5.6: new objects, updated page dictionaries, a cross-reference section with `/Prev`); the strict parser on `bytes ++ update` yields every original object unchanged and, as the pages' annotations, exactly `marks` (`annotationsOf (parse (writeAnnots doc marks)) = marks`); the update is checked by the same parser, there is no writer-side spec. The theorems are about the core writers `writeAnnots` and `writeUpdate`; the viewers' Save reaches `writeUpdate` through `Save.build`, and no theorem is stated at `Save.build` (amended 2026-12-14, Phase 22) |

### Tested, not proven

- Rendering faithfulness: differential testing against pdf.js, MuPDF, pdfium (pixel-diff with
  perceptual threshold).
- Font rasterization quality.
- Float-level numeric behavior of the rasterizer (the ℚ model is the proven reference).

---

## 5. Specification strategy

### 5.1 Spec-first, two implementations

For each layer:

1. Write a **denotational spec**: a small, obviously-correct (possibly slow) Lean function or
   inductive relation. E.g. `ObjSpec : List Token → PdfObject → Prop`.
2. Write the **efficient implementation** (tail-recursive over `ByteArray`, no backtracking).
3. Prove `impl bytes = specInterp bytes` (C5).

Proofs about the *spec* (unambiguity, round-trip) then transfer to the implementation.

### 5.2 Termination measures (the hard, novel part)

- **Xref/`/Prev` chains**: measure = strictly decreasing set of unvisited file offsets
  (`Finset ℕ` bounded by file length). A revisited offset is an error, not a loop.
- **Indirect `/Length`**: resolve through a resolution function with fuel = number of objects;
  a `/Length` that transitively needs its own stream is an error.
- **Page tree**: depth bounded by node count; visited-set on node ids; `/Kids` cycles rejected.
- **XObject / Type 3 / pattern recursion**: nesting fuel (spec-permitted limit, e.g. 32),
  carried in the graphics state, decremented at each `Do` of a form.
- **Object streams**: an object inside an object stream may not itself be the stream's
  container — rank argument on (generation of container, offset).

Bogk & Schöpl's crafted DoS file and mutations of it become permanent regression tests.

### 5.3 Subset-first roadmap (SafeDocs strategy)

Start with a strict subset grammar (roughly Caradoc-strict ∪ what pdfTeX emits), get the
full proof stack working end-to-end, then widen feature by feature. Never widen the grammar
without extending the proofs.

### 5.4 The repair path

Real corpora force a lenient mode (broken xref ⇒ scan for `N 0 obj`). Architecture:

```
bytes → strictParse  ──ok──────────────────────▶ Document (verified path)
          │fail
          ▼
       repair (total, proven terminating) → normalized objects → strictValidate → Document{repaired:=true}
```

The repair module is *proven total and bounded* (S2, S3) but not proven "correct" (there is no
spec for garbage); its output must pass the same strict validation. C4 guarantees it never
changes the meaning of a valid file.

---

## 6. Phased roadmap

Feature tiers from the product side: **Tier 0** = most papers won't display without it,
**Tier 1** = usable reader, **Tier 2** = long tail.

Phases 0–8 are **complete** — milestones M0–M8 ticked, with the evidence recorded in
[progress.md](../../progress.md) and the full phase descriptions archived in
[SRC/DOC/plan-archive.md](plan-archive.md).

| Phase | Delivered | Milestone |
|---|---|---|
| 0 | Lake project, CI + proof-hygiene guard, corpus + fuzzing harness, inspector skeleton | M0 |
| 1 | Lexer + object model: spec/impl equivalence, round-trip `parse (print o) = o` | M1 |
| 2 | Xref, trailer, revisions ★: termination + unambiguity proofs, repair path | M2 |
| 3 | Filters in Lean with proven output/work bounds; decompression-bomb suite | M3 |
| 4 | Document structure (acyclic page tree), navigation, encryption | M4 |
| 5 | Content interpreter ≡ spec, typed DisplayList, SVG export | M5 |
| 6 | Fonts (TrueType/CFF/Type 1/CID) + text extraction (C3/C6), 0.9949 vs MuPDF | M6 |
| 7 | Rasterizer (fills, strokes, images, transparency), 99.4% pixel parity, median 64 ms | M7 |
| 8 | Tk viewer shell, annotation display (`/AP`), library API `leanpdf-core` | M8 |

### Phase 9 — GUI enhancements (viewer UX + user annotations)
Shell work (`Shell/App/`, unverified; Tk-free logic modules with `#guard`s and theorems, as
established in 8.2). The verified core is untouched.
- **Look and feel: imitate PDF.js**, the viewer built into Firefox (Mozilla, Apache-2.0;
  its `web/` sources — `viewer.html`, `viewer.css`, `toolbar.js`, `pdf_sidebar.js`,
  `annotation_editor_layer` — are the reference for layout, spacing, icons and behaviour;
  we re-create the look in Tk, no code or icon files are copied unless their licence and
  attribution are recorded in Decisions). Concretely:
  - *Sidebar*: the document outline opens in a left sidebar **only when the document has
    an outline** (open on load in that case); the sidebar toggle button (far left of the
    toolbar) is hidden when there is none. Nested entries collapse with disclosure
    triangles; clicking an entry jumps.
  - *Toolbar, left*: sidebar toggle, then small ∧ / ∨ previous/next-page arrow buttons
    next to an editable page-number box and the label "of N" — typing a number and Enter
    jumps there; an invalid entry reverts to the current page.
  - *Toolbar, centre*: zoom out (−), zoom in (+) and a zoom drop-down (Automatic Zoom,
    Actual Size, Page Fit, Page Width, 50 %–400 %) showing the current choice.
  - *Toolbar, right*: annotation tools — Highlight (pop-over: colour swatches yellow,
    green, blue, pink, red; thickness slider for free highlights; "Show all" toggle),
    Add comment/note, Add text, Draw (ink), Add image (stamp) — then Print and Save, and a
    `»` overflow menu (first/last page, rotate, scroll and spread modes, document
    properties). Save writes the annotations into the PDF as an **incremental update** to a new
    revision of the file (C7; the original bytes are never modified in place, S8); Print and
    image stamps may land after M9 (recorded in the ledger).
  - *Selection bubble*: selecting text pops a small floating toolbar next to the
    selection — highlight (colour swatch with a drop-down to change colour), comment,
    and delete when an existing highlight is selected — as PDF.js does.
- **Menu bar** (File / Edit / View / Go): a native Tk menubar duplicating the toolbar
  commands (View → Outline, Go → Back / Forward; the keys F9 and Alt+Left/Right stay).
  (Amended 2026-11-20: the outline toggle stays on the toolbar as PDF.js's sidebar button,
  shown only when an outline exists.)
- **Wheel scrolling across pages**: the mouse wheel (macOS trackpad deltas included)
  continues into the next / previous page as the keys already do, instead of stopping at
  the page edge.
- **View modes** (View menu): single page (today's mode), continuous vertical scroll, two
  pages side by side, and continuous facing pages; paging in the facing modes moves two by
  two. Page cache and prefetch extend to the visible neighbours.
- **User highlights in colors**: select text, then highlight it in a chosen color (Edit
  menu or right click); the highlight quads come from the C3 glyph boxes of the selection.
- **Notes**: a text note anchored to a selection or a page point, shown as a marker on the
  page, edited in a small popup.
- **Right-click menu** grows *Highlight* (color submenu) and *Add note…* next to
  Copy / Select all / Find.
- **Persistence — annotations inside the PDF** (decided 2026-11-20; replaces the XFDF
  sidecar as the primary store): user highlights and notes are written as annotation
  objects (`/Subtype /Highlight` with `/QuadPoints` from the C3 glyph boxes, `/Text` notes
  with `/Contents`, `/C` colour, `/M` date, a generated appearance stream so viewers that
  do not synthesise one still draw them) and appended to the file as an **incremental
  update** (ISO 32000-2 §7.5.6: the new objects, the page dictionaries with their `/Annots`
  extended, a cross-reference section and trailer with `/Prev`). The original bytes are a
  prefix of the result and are never modified in place (S8); the writer is a core function
  with the conservativity theorem C7, and the result is validated by opening it with our
  own strict parser before it is written out. Standalone use writes `FILE-annotated.pdf`
  (or overwrites on request, after the validation). (The bib-lean reader mode, which sent it
  through bib-lean's `PUT` route, was removed in task 17.10.) Other
  viewers (pdf.js, Acrobat, Okular) therefore find the highlights. XFDF (ISO 19444-1)
  remains as an import/export option, no longer the store.
- **M9**: a paper reads end-to-end with the wheel in every view mode; a highlight and a
  note survive close/reopen inside the PDF (C7 proved; the annotated file opens in
  Acrobat/Okular/pdf.js with the highlights visible, and in our strict parser unchanged);
  side-by-side screenshots of the same paper in our viewer and in Firefox's PDF.js show the
  same toolbar layout (sidebar only with an outline, page box with arrows, centred zoom,
  tools on the right) and the same selection bubble.

### Phase 10 — Viewer polish

(The bib-lean reader mode that used to be this phase was descoped on 2026-11-23 at the
human's request: the integration will be implemented on the bib-lean side, with LeanPDF
consumed there as a library / external reader. The `--biblean` code already built here
(ledger tasks 10.1–10.4, archived) stays in the tree until bib-lean's replacement lands.)

- **Viewer polish (this phase's content)**:
  - The running app presents as **LeanPDF** (window title, about); the executable stays
    `viewer` for now.
  - Every transient dismisses on **Escape** and on clicking elsewhere: the tool pop-overs
    (today they never close), highlight/note popups, the find and go-to bars.
  - **Backspace/Delete** removes the selected highlight or note; **undo/redo**
    (Ctrl/Cmd+Z, Ctrl/Cmd+Shift+Z) over mark create/edit/move/delete.
  - An explicit **select-text tool** (the default) in the toolbar; the cursor telegraphs
    the action: I-beam over text, crosshair in draw mode, hand over links.
  - **macOS key conventions**: Cmd variants of every shortcut (Cmd+O/F/C/G/A/W/Z…), bound
    by platform; Ctrl stays on Linux.
  - **Aqua highlight rendering**: translucent fills via an overlay image (Tk Aqua has no
    stipples; outline-only highlights read as dated).
  - **Text selection covers the whole selected text** (added 2026-11-23 at the human's
    request): the selection is a continuous light-blue fill behind all the selected text, as
    in PDF.js and Preview, not small boxes or outlines around glyph runs. Each line's fill
    spans the full line height (no gaps between consecutive lines of a paragraph); interior
    lines of a multi-line selection fill from the line's start to its end; the first line
    fills from the selection start to the line end and the last from the line start to the
    selection end. The ink stays readable through the fill. Copy and search keep working on
    the same glyph ranges; only the drawn shape changes.
- **M10**: the polish list above lands, smoke-tested — Escape dismissal everywhere,
  delete/undo on marks, the select tool with its cursors, Cmd keys on macOS, translucent
  Aqua highlights, the whole-text light-blue selection, and the LeanPDF title.

### Phase 11 — Native macOS shell (Tk stays on Linux)

The Tk look is the ceiling on macOS (§8: the shell is unverified and replaceable; the core
as a library is the deliverable). On macOS the viewer becomes a **native AppKit shell**
over the `leanpdf-core` C API; Linux keeps the Tk shell. Chosen at build time; one shared
Tk-free logic layer (View, Select, Links, Marks, Save) serves both shells.
- Spike first (11.1, **done**): a minimal Cocoa window (open, render, scroll, zoom) over
  the C API; the human's feel check passed ("scrolling, pinch and sharpness feel pretty
  good").
- **The port brief** (the human, 2026-11-24): *same design as the Linux version, but it
  should feel new — updated, modern design and seamless use.* The detailed plan is
  [SRC/DOC/macos-design.md](macos-design.md): the Tk/PDF.js layout and every behaviour
  rule kept; re-expressed in current AppKit (unified toolbar with SF Symbols and the
  macOS 26 glass treatment, sidebar material, native momentum + live pinch magnification
  with a cross-fade to the sharp re-render, dark mode, accent-coloured selection, sheets
  and popovers, a proper `LeanPdf.app` bundle) — glass APIs runtime-gated, minimum
  macOS 14.
- **Architecture (11.2, decided)**: the shared Lean logic is exported through the C API as
  pure functions and flat C structs — anything with a theorem or `#guard` stays in Lean, so
  the proofs keep applying; the shell itself is Swift and owns only widgets and events.
  Rendering, text index, links and outline go through the **confined document worker**
  (Phase 12's 12.2a–d) with priorities, cancellation and deadline kill: the native shell is
  sandboxed and stall-free from day one, retiring the spike's in-process render path.
- Full shell (11.3a–e): C API v2, app scaffold, viewing parity, text/navigation parity,
  marks + save parity — then platform build selection + CI (11.4), an accessibility-driven
  scripted session mirroring the Tk smoke (11.5), and a feel pass with the human (11.6).
- **M11**: the macOS app passes the M8/M9 corpus and session checks natively (Cmd keys,
  momentum scroll, Retina, dark mode); the Linux Tk build stays green and unchanged; the
  human's feel checklist (SRC/DOC/macos-design.md §5) comes back good.

### Phase 12 — Hardening (from the independent security review)

The review's lesson ([SRC/DOC/safety.md](safety.md) §5): these items protect the user
even if every current theorem is correct.
- **Capped reads + true strict mode**: share the inspector's capped read with
  `Api.openFile`, XFDF import and the overwrite comparison; `allowRepair := false` skips
  repair work instead of rejecting a repaired result after parsing.
- **Restricted, stoppable document worker**: the core plus document-derived font/image
  processing in a child process the GUI can kill; the GUI brokers file, clipboard and save
  access; no credential enters the child. Async rendering lands
  with it (no UI stalls — page turns block up to ~3 s today).
- **One budget per user operation**: memory reserved for concurrent page buffers,
  thumbnails and caches before dispatch; a shared work allowance through a search, export
  or render; worker ceilings and deadlines enforced outside Lean's cost model.
- **Writer confidentiality**: fresh AES IVs from OS randomness passed into the pure
  writer; an explicit policy for legacy RC4 writes and signed inputs; cryptography review.
- **Honest UI for degraded/hidden content**: trusted file identity visible in document
  full screen; invisible-text provenance in exports; revision-retention notice on
  annotation delete.
- **Independent verification**: lean4lean proof re-check in CI, compiled-vs-interpreted
  differential, viewer/pixel/position CI on a pinned corpus, OSS-Fuzz, external review /
  red team.
- **Proof gaps**: C4 with explicit hypotheses (the `repair-diff.pdf` fixture shows strict
  and repair diverging on a strict-valid file); targeted numeric error bounds for the
  raster float surfaces (fill/stroke are already integer fixed-point).
- **M12**: the review's priority-1/2/3 acceptance criteria hold — a growing input reads
  only through the cap; a strict-only open records zero repair attempts; a platform test
  shows the worker cannot open unrelated files, reach the network or see the token, and
  killing a stalled worker leaves the GUI able to open the next file; an interleaved
  zoom/search/thumbnail CI scenario stays within published memory ceilings.

### Phase 16 — Notes UX (issue #32)

(Added 2026-12-04 at the human's request, from issue #32. **Built independently of
Phase 13**: the branch is cut from `main`, not stacked on `phase-13-hardening-ii` (PR #25),
and nothing here waits for or repeats Phase 13 work; where both phases touch the same shell
files (`Viewer.lean`, `Xfdf.lean`), whichever merges second resolves the overlap.)

Notes — the `/Text` annotations a reader adds (Phase 9) — get the interactions readers
expect:

- **Move with the mouse**: dragging a note's icon moves the note; the move survives save
  and reopen (the C7 read-back), undo/redo covers it, XFDF round-trips it. The model
  decision — what a drag does to a quad-anchored note, and to a highlight's comment, whose
  tie to its highlight is "anchored to exactly its quads" — is recorded in Decisions first.
- **A lighter icon**: a smaller rounded design replacing the bulky speech bubble, drawn
  from the same geometry by the Tk viewer and the macOS app; a file we saved still shows a
  standard note icon in other readers.
- **Read-only and edit modes**: a note opens read-only; double-click enters edit; Enter
  saves and returns to read-only; Ctrl+Enter (⌘Enter on macOS) inserts a newline. The mode
  machine is Tk-free Lean with `#guard`s, shared by both shells; the close semantics of
  9.r12 keep holding.

- **Deep zoom (issue #38, added 2026-12-10)**: at 400–800 % a page is no longer limited to
  the 10 Mpx whole-page image: the visible part is rendered in tiles at full resolution
  (core region render, a worker region request, tile geometry shared by both shells),
  within the viewer's 1024 MiB and the worker's 512 MiB ceilings; design in the ledger's
  Decisions (16.8).

- **M16**: both shells show all four (the notes features and deep zoom); the mode logic and the move have their guards and
  theorems; the save/reopen, XFDF and external-viewer checks pass (ledger Phase 16).

### Phase 17 — Capability theorems (the shell's effects are Lean values)

(Added 2026-12-10 at the human's request; queues behind Phase 14 — signature verification,
planned and in flight on PR #35, as Phase 13 is on PR #25 and the notes work on PR #34;
this section is on main independently of those so it lands whatever their order. The
user-facing capability guarantees — no camera use, no microphone use, no network,
filesystem reads, writes and deletes only at the user's explicit request, and a complete
list of the files touched — stated and **proven as Lean theorems**, not only enforced by
the sandbox and CI.)

The method is the one this project already uses everywhere else: make the program a Lean
value, then prove things about it. The shell is re-typed over a capability-indexed effect
monad — a deep embedding `App` over an `Op` signature with one constructor per *allowed*
capability (file read/write, Tcl eval, worker IPC, clock, randomness) — so the event loop
is data and the policies are theorems about its traces:

- **Absence theorems**: a `Capability` enum that *includes* `.camera`, `.microphone` and
  `.network`, and theorems `no_camera` / `no_microphone` / `no_network` that no `Op` maps
  to them — absence as a statement, not a pun.
- **`fs_ops_user_justified`**: by induction over the event loop, every file read in any
  reachable trace comes from an open dialog's return or the startup-font list; every write
  from the save machine's dialog-authorized target; no delete occurs in any trace. The
  honest exceptions (startup fonts, the worker's pre-confinement font read) appear in the
  statement, not outside it.
- **`worker_ops_stdio_only`**: the worker's Lean code is a value over stdin/stdout alone.
- **`tclStream_safe`**: extending the escaping lemmas, no Tcl command the Lean side emits
  invokes `socket`, `open`, `exec`, `file` or `send` — the embedded interpreter's own
  commands are unreachable from our stream.
- **The files-touched panel**: both shells show the trace's file operations; the list is
  complete by construction, because CI fails any build where raw file IO exists outside
  the one interpreter module.

What stays trusted, said plainly: one interpreter file (`App.run`, each case one `IO`
primitive, a page to audit), with Phase 13's scan machinery (the environment scan and the
reach guard, PR #25) enforcing on every build that raw effectful `IO` appears nowhere
else; Tcl/Tk, AppKit and the OS (binary symbol scans for capture/network symbols, no
camera/microphone usage descriptions in the plists); and the worker's seatbelt/seccomp
confinement as the belt under the proofs.

- **M17**: the named theorems exist and are axiom-clean; the scans fail on planted
  violations; both shells show the files-touched panel; behaviour and speed unchanged
  (the Phase 13 baseline); `SRC/DOC/safety.md` states each claim at its honest level
  (proven / CI-enforced / kernel-contained) with the theorem names (ledger Phase 17).

### Phase 18 — Audit response (issues #41–#45, #48–#49)

(Added 2026-12-14 at the human's request: close the external audit's issues #41–#45, filed
against the Phase 17 merge `d08d672` and re-verified on main. The audit found one sandbox
gap, two guard-coverage gaps, and a set of claims written stronger than the code. Extended
the same day with the human's Linux-test issues #48–#49: the worker's stop reason is lost,
and there is no linux-aarch64 build, so under Rosetta the viewer rightly refuses to render.)

- **The sandbox fix** (#41): the Linux seccomp filter allows `prlimit64` without a PID
  check, so a confined worker can lower another same-uid process's limits; restrict it to
  the calling process (`args[0] == 0`, as the worker's own calls already pass), prove it
  with a foreign-PID probe on Linux CI, and list the call in safety.md's allowlist.
- **Guard extensions** (#43): the axiom audit covers every theorem under `LeanPdf` by
  rule instead of a hand-kept list; capscan gains the `LeanPdfFfi` exports (the macOS
  app's Lean entry does raw IO and spawns the worker, unscanned today) under a recorded
  effect policy; the hygiene guard gains fixtures from the auditor's macro-evasion file,
  closing what the built environment can catch and stating what no scan can.
- **The build split** (#44): the shipped LeanPdf.app carries smoke/self-test modes that
  copy and remove files the Files Touched log does not record; move them to a separate
  test target, as the Tk viewer did with `viewer-test`.
- **The wording truth-ups** (#42, #44, #45): the Tk shim comment, the App Sandbox claims
  (the app is signed without entitlements — nothing is sandboxed), README's
  sandboxed-worker / bad-page / same-pass / proven-scope / memory-safety lines, the stale
  safety.md items, and specs.csv rows 5/9/47 naming the function they cover and the
  budgeted bridges' hypotheses.
- **The worker's stop reason reaches the user** (#48): both shells lead with the worker's
  kernel-reported exit code mapped to status text, append a bounded stderr tail as
  untrusted detail through the escaped status path only, and print the same line to the
  terminal; a fake-worker test shows it.
- **A linux-aarch64 release** (#49): an arm64 matrix entry with the same checks (the
  x86_64 build under Rosetta cannot install the seccomp filter, so the worker rightly
  refuses to serve — exit 4 stays); until it ships, README and the release page carry one
  honest line about the Rosetta limitation.
- Out of scope, per the issues' own conditional clauses: blocking Tcl's `open` pipe form
  and child interpreters, adopting the App Sandbox, and dropping TSYNC for Rosetta — all
  the human's to schedule.
- **M18**: the filter restriction holds on Linux CI; every audited claim reads as what
  the code does; the extended guards fail on planted violations; the shipped app carries
  no test mode; the worker's stop reason is shown and the arm64 release builds green;
  the suites stay green; the phase PR's merge closes #41–#45, #48 and #49
  (ledger Phase 18).

### Phase 19 — Store review response + the Guide's layout

(Added 2026-12-14 at the human's request: the repo-side findings of the VeriApps store
review of 2026-12-13/14 — which confirmed the core claims: 31/31 specs on the standard
axioms, append-only saves verified externally, every hostile file refused — plus adopting
the store Guide's repository layout, VAL-3. The review's Linux emulation findings were
already closed by Phase 18; its store-page and certificate findings are the human's with
the store: regenerate the verify page from the release record, and tag and re-certify from
main, retiring the `veriapps/standard-layout` branch.)

- **The Guide's layout** (AppReview.pdf Appendix C, in hand): everything maintained under
  `SRC`, Lean under `SRC/LEAN/{CODE,SPECS,PROOFS}` as **three Lake libraries with one-way
  imports** — CODE imports neither of the others, SPECS imports only CODE, and the
  executables build from CODE alone, so the shipped app contains no proof code (G2, G3);
  C and Swift under `SRC/NATIVE`, tools under `SRC/TOOLS`. Each primary spec is a
  `def … : Prop` directly after a `/--PRIMARY SPEC` docstring in
  `SPECS_FOR_HUMANS/<Category>/<Topic>.lean`, its proof in PROOFS under the same name;
  secondary specs are separate and never appear in `specs.csv`; categories exactly
  Privacy & Security, Stability, Correctness, in that order; `specs.csv` is generated by
  `SRC/TOOLS/specs_csv.py` (four columns, header first) with `--check` in CI and the
  tests; the README gains the Guide's what-is-verified figure. Module names stay
  `LeanPdf.*` via Lake's `srcDir` (the Guide's own lakefile does this), so imports and
  proofs are untouched; the move runs last, alone in its wave, independent of the open
  phase PRs (the human, 2026-12-14) — the rename conflicts are those PRs' to resolve when
  they rebase.
- **Spec content**: the vacuous `loadChain_terminates` replaced as the lead Security spec
  by a contentful bound (each xref offset visited at most once); the per-document budget
  becomes a primary spec or leaves the proved list; `undo_redo`'s hypothesis stated or
  proven away; `c4`/`c7`/`c7Update` renamed to say what they promise.
- **The viewer and inspector fixes**: `inspect` exits non-zero when a view fails and lists
  `raster`; limit errors in plain sentences, never internal Lean names; a file that cannot
  open visibly fails instead of looking open; About-box version/licence/links; Select all
  labelled for what it does; a document-wide search count; one product name everywhere.
- **M19**: the Guide lines the review graded as not met are met, `probe-lean` accepts the
  tree and everything stays green across the move; the lead Security spec has content;
  the LIN findings are fixed; one name (ledger Phase 19).

### Phase 22 — Review response II (spec review and reverse-Lamport review)

(Added 2026-12-14 at the human's request; scope set by the human the same day: wording, plus
two behaviour fixes with tests; no new proofs.) Two external reviews of commit `507d955`: a
spec review of the 31 `specs.csv` theorems (acceptance score 62%: most theorems stop below
the functions the open, render, text and save paths run) and a reverse-Lamport review of
README's 8 headline claims (1 of 8 follows as written). The initial check of every finding against
main at `1f4a2eb` is [SRC/DOC/review-2-response.md](review-2-response.md): the core, the specs and the
API had not changed since the reviewed commit, so the Lean-side findings were still open. Main
had already fixed the bad-page and same-pass wording and removed bib-lean.

- **Every `specs.csv` row says which function its theorem is about.** Where a theorem that
  already exists states the property at the function the app runs, the row names it (the
  lexer at every position, the budgeted decode bound, the viewers' round trips, the corner
  lemmas that fix orientation, the counted bound on the chain reader, the strict open).
  Where none exists, the row says which function the app runs instead and that no theorem
  reaches it. The one rejected row is retired.
- **Two behaviour fixes, with adversarial fixtures and no theorem**: a cyclic `/Prev` chain
  no longer opens through repair when the decode budget runs out first; no save replaces
  an object the trailer names or changes the page list (a crafted `/Annots` entry can
  today make an edit replace another dictionary).
- **The Tk viewer shows "repaired" and "encrypted"**, as the macOS app does and as README
  says; outline and link addresses are shown alike.
- **The guards cover the pinned JPEG 2000 decoder**, the one reason three headline claims
  (no `IO`, termination, memory safety) were indeterminate.
- **Claims match theorems**: the two classes of limit (twelve answer with
  `Error.limitExceeded`, the others degrade with a warning, a skip or a crop), text
  provenance instead of "same pass", `/ActualText` disclosed, §4 of this document brought
  in line (ledger 22.10, with the human's agreement recorded in Decisions).
- **Stated proof gaps, not attempted**: every proof the reviews propose — the budgeted
  twins at the default limits (rated most damaging), the save theorems at `Save.build`,
  the open theorems at `Api.openBytes`, the page runner, render size and orientation at
  the viewers' renderer, text and search, the pool's fixed ceiling, limit monotonicity,
  liveness. `SRC/DOC/safety.md` lists each with what closing it needs; the reviewers'
  statements are kept in [SRC/DOC/review-2-statements.md](review-2-statements.md).
- **M22**: every finding in the response table is closed as on main, fixed, listed or
  narrowed, with its evidence; both behaviour fixes are in; the Tk viewer shows the repair
  flag; the guards cover the decoder; no listed claim is wider than its theorem; the gate,
  the guards and CI are green (ledger Phase 22).

### Phase 20 — Windows port, part 1 (no Windows machine needed)

(Added 2026-12-14 at the human's request.) Bring LeanPDF — inspector, confined worker, Tk
viewer — to `windows-x86_64`, with every step done from a Linux checkout: Windows execution
happens only on GitHub's `windows-latest` runners, driven by pushes and watched runs.

- A `windows` CI job: the pinned toolchain, `lake build`, tests and the fuzz smoke green;
  a `.gitattributes` keeps goldens byte-stable on CRLF checkouts.
- Windows worker confinement: the **spawner** applies it at process creation (restricted
  token or AppContainer plus a job object carrying the memory/CPU fences), and the worker
  **verifies** its confinement and keeps refusing to serve unconfined (exit 4) — the
  inverse of the Linux/macOS self-confinement, decided and recorded first (ledger 20.1).
  Confinement probes run on the Windows runner.
- Stop reasons without POSIX signals (exit codes and NTSTATUS crash values); the Tk viewer
  against the same pinned Tcl/Tk 9.0.4 sources; `windows-x86_64` release artifacts (the
  inspector archive and a full `LeanPDF-windows-x86_64.zip` bundle job).
- Honest docs: built and CI-checked, not yet verified on a Windows machine (that is
  Phase 21); unsigned, so SmartScreen warns; what the confinement covers and what not.
- **M20**: the Windows CI job green on every suite; the confinement probes pass on the
  runner; a release dry run builds the Windows artifacts; the existing platforms stay
  green (ledger Phase 20).

### Phase 21 — Windows port, part 2 (on the Windows machine; gated)

Machine-gated: the ledger phase's preflight must see Windows (`uname -s` →
`MINGW*`/`MSYS*`/`CYGWIN*`, or `%OS%` = `Windows_NT`) before any task of it is selected;
on Linux or macOS the loop finishes Phase 20, records one Blocked line and ends. On the
machine: the full local gate, interactive viewer verification over the pinned corpus
subset, local confinement and stop-reason verification, the fresh-unzip user experience
(SmartScreen recorded; code signing put to the human), the fixes that fall out, and the
docs flip from "CI-checked" to "verified", naming machine, OS build and commit.

- **M21**: ledger Phase 21.

### Phase 23 — Complete rename to LeanPDF

(Added 2026-12-17 at the human's request; the history was ported to
`github.com/Beneficial-AI-Foundation/leanpdf` the same day, and this phase lives there.)
Everything — product, repository, identifiers, store listing — says **LeanPDF**; nothing
semantic changes.

- One naming scheme, decided first (ledger 23.1): product LeanPDF; Lean libraries
  `LeanPdf`/`LeanPdfSpec`/`LeanPdfProof`; C symbols `leanpdf_*`; C API constants and env
  vars `LEANPDF_*`; Tcl `::leanpdf::`; package `leanpdf`; archives `LeanPDF-<target>`;
  bundle `LeanPdf.app` (`org.baif.leanpdf`). Executables stay `viewer`/`worker`/`inspect`.
- Sequential tasks: the atomic Lean namespace + tree rename with the guard ecosystem and
  the regenerated `specs.csv`; the C/FFI symbols with the Swift callers and the capscan
  policy; Tcl + env vars; brand + packaging; self-URLs + package identity; docs truth-up.
- Living text renames; historical records (review records, old certificates, git history,
  old tags) keep the old name with a header note.
- Proceed with LeanPDF under the project team's decision in ledger 23.1. The fork
  starts at `5818a78` and leaves the open PRs in the original repository untouched.
  The team handles any archival of the original repository. The release and
  re-certification carry the whole rename in **one** certification event with
  a store history entry describing the rename.
- **M23**: gate and guards green under the new names (planted fixtures still fail);
  probe-lean sees the three `LeanPdf*` libraries and 42 primary specs; zero living
  old-name references; a release dry run green with `LeanPDF-*` artifacts; original repository
  archived; one new certificate (ledger Phase 23).

### Phase 29 — Hardening II, brought to main (supersedes Phase 13)

(Planned 2026-12-22 at the human's request: carry over what still makes sense of the hardening
branch `phase-13-hardening-ii`, PR #29, drop the rest, finish what it left open and harden what
main has gained since. Decision D31 of the ledger holds the design; where the human gave no
answer to its P0, the defaults apply and can still be vetoed.)

**What it replaces: Phase 13, "the binary matches the claims"** (2026-11-25, done on its own branch
by 2026-12-05, never merged; text shortened). A check of the S1 and S3 arguments against the
compiled binary had found that the proofs hold and the binary does more than they say. The figures
are from November 2026, on another machine:

- a path of `n` segments cost `n²` (100,000 `l` operators: 7.1 s from a 1.4 KB file), and so did a
  dictionary of `n` keys (40,000 keys: 15 s);
- one operator is one unit of `maxOpsPerPage` whatever it costs, so a page inside the default limits
  could take hours; the worker's deadline stops a render, but nothing stopped the library, the
  inspector, or the parse that both GUI processes ran themselves on open and on save;
- the hygiene guard read source text and a hand-kept list of theorems, not the built environment;
- fuzzing stopped at inputs of 4,096 bytes and at the parser, and release builds compile out the
  runtime's bounds assertions.

Its rule stays (§4): a property is *proven* for what a theorem states and *enforced* for what CI
checks on every build; what the binary does beyond the model is measured or contained, and the
documents say which. Its work, in short: linear path building and key checks, a work allowance for
each page render, a scaling suite, hostile files with time budgets and long-input fuzzing; a guard
that scans the built environment; an assertions build, and sanitizers on our C; opening and saving
through the confined worker, with a scan that shows it; cheap speed-ups that change no theorem; the
statements brought in line.

**Why not a merge.** Main had moved every file (Phase 19), renamed the project (Phase 23) and gained
Windows, JBIG2, deep zoom and the notes work. So the phase starts from main, and
`SRC/TOOLS/port13.py` merges the old changes three ways with paths and names mapped, and keeps an
account of every hunk ([hardening-port.md](hardening-port.md)). Where both sides meet, main's
behaviour wins and the hardening is layered on it.

**Scope** (ledger rows 29.1–29.29):

- **The port.** The core with its proofs and tests; the worker protocol's requests for document
  facts, attachments, save, strict check and preview; both viewers opening and saving through the
  worker, without an in-process fallback in release builds; the reach scan; the assertions build,
  the sanitizers and the profiling scripts.
- **What the old branch left open**, among it marks that were lost when they were added while
  another document opened, image work, which its allowance did not count, and Windows, for which it
  claimed nothing.
- **What main needs since.** Bounds on the work of the JPEG, JPEG 2000 and JBIG2 decoders and on all
  images of a page; an allowance for tiles; fuzzing and hostile files for the image decoders;
  scaling probes for newer code; the claims checked in CI on Linux, macOS and Windows.
- **The statements**: §4 (S1, S3, S5) and §7 here, [safety.md](safety.md), the comparison tables,
  `api.md`, the README and the primary specs that changed.
- **Not in it**: a sandbox for the GUI processes, the external review, OSS-Fuzz, code signing and
  reproducible builds, functional correctness of the crypto, pixel correctness of the pinned
  decoders, a sanitizer run on Windows, a proof about wall-clock time, and Phase 14 (signature
  verification, on its own branch, PR #31).

The exit criterion as the ledger states it (Phase 29, which also records what of it has been
checked; `6aa3399` is the old branch's tip, and paths are shortened as there):

- **M29**: (1) time — the scaling suite passes on every probe (time at 2n ≤ 3 × time at n), with the
  probes of 29.23 for code main added after the branch point; every adversarial file (the old 46 and
  those of 29.18–29.22) finishes or ends in `limitExceeded` within its recorded budget in the
  library and in the inspector; the long fuzz profile reports no case over its linear budget on any
  target; (2) premises — main's environment and capability scans pass as today,
  `Shell/Worker/Protocol.lean` is in the strict set, and every fixture fails the guard on its
  planted violation; (3) toolchain — tests, fuzz, adversarial files and the pinned corpus pass on
  the assertions build (Linux, Windows); the sanitizer runs pass (Linux; the macOS step); no object
  of ours on any of the three platforms references `lean_notify_assert`, and a confined worker with
  a failing assert dies with its input unread; (4) boundary — the reach scan shows that the release
  GUI roots of both shells reach no parser, interpreter, rasterizer, writer or image decoder beyond
  the exceptions recorded in Decisions; a stalled open and a stalled save end at the deadline with a
  message, the window stays responsive and the next file opens, on Tk (Linux, Windows) and in the
  macOS app; (5) speed — corpus page time median and p95 at 72 dpi no worse than main at the phase's
  start, both built and run alternately on one machine; `check-codegen.sh` passes; (6) decoders —
  each of the four image decoders and the page as a whole have a stated bound on image work, and the
  named inputs of 29.18–29.21 end within their budgets; (7) nothing lost — every suite, smoke case,
  self-test and CI job that passes on main at the phase's start still passes; the corpus `pages`,
  `text` and `raster` outputs equal main's except where a Decision of this phase says otherwise,
  each difference listed; (8) statements — `SRC/DOC/safety.md`, the comparison tables, `api.md`,
  Plan.md §4 and §7, the README and every changed primary spec say what (1)–(6) establish, per
  platform, and `specs.csv` is regenerated; (9) account — the port tool's report shows every hunk of
  `6aa3399` as taken, resolved, superseded or dropped, each of the last two with its reason.

### Phase 30 — A second viewer on lean-gtk, beside the ones we have

(Planned 2026-12-23 at the human's request; Decision D30 of the ledger holds the design, and
[gtk-shell-design.md](gtk-shell-design.md) the details.)

- **What it adds**: `viewer-gtk`, an additional viewer for Linux, macOS and Windows whose window is drawn
  by lean-gtk, a GUI toolkit in Lean 4. It is a preview. The Tk viewer and the macOS app stay as they are and
  keep being released; whether the new one replaces them is a decision for a later phase, with the
  [account of differences](viewer-gtk-differences.md) as its input.
- **Why**: Phase 17 proved policies for the operations of any program, but Tcl/Tk is a trusted interpreter
  inside the viewer's process, and the macOS app has no reference monitor. In the new viewer every operation of the window
  goes through the monitor on all three systems, and there is no Tcl or Swift. For the existing builds both
  remarks stay true.
- **The statements**: `display_ops_local`, `viewer_effects_monitored`, `privileged_after_gesture`,
  `chooser_grant_is_selection`, `panel_scene_eq_log` and `viewer_file_requests_allowed`, all about the new viewer
  only. What each covers per system, and what stays trusted: [safety.md](safety.md) §2.6 and §4.
- **The dependency**: lean-gtk is pinned by commit. The core and the released programs import none of it.
- **Not in it**: any change to the existing viewers, a sandbox for the GUI process, native Wayland, a store release of
  the new viewer.
- **§8 stays as it is**: the open question "GUI toolkit for the shell", and the ledger's Decision 8.1 (Tcl/Tk 9) for the Tk viewer.
  A second shell now exists beside it.
- **M30**, in short; the ledger has the full text: the new viewer builds and runs on the three systems and nothing else
  changed; its statements are proved with the standard axioms; the guards scan it; every feature it is said to have passes a
  test, and every other one is listed; it keeps the speed limits, measured beside the existing viewers; its bundles are built
  for a release; the documents give each claim per build. Not ticked yet (ledger Phase 30).

### Tier 2 / later
CCITT fax + JBIG2 (in Lean), JPEG 2000, Type 3 fonts, Separation/DeviceN, blend modes,
optional content groups, tagged-PDF reading order, accessibility export.

---

## 7. Testing and evaluation (alongside the proofs)

Proofs show we meet *our* spec; testing shows our spec matches the *world*.

1. **Differential testing** — every phase gains a comparator: objects vs `qpdf --json`,
   pages/boxes vs `mutool info`, text vs `pdftotext`/pdfium, pixels vs MuPDF. Disagreements
   triaged: our bug / their bug / spec ambiguity (document each).
2. **Fuzzing** — fuzzing of `parse` and per-layer entry points (interpreter, filters, fonts, images,
   repair, XFDF, the worker protocol, the writer). The core's rules leave no place for a panic in its
   own code; the fuzzer checks the unproven glue and the proof assumptions (and finds
   resource-limit miscalibrations). It includes **long inputs** (up to 4 MiB) under a time budget linear
   in the input size: a call over it is a failure, so super-linear behaviour that the proofs do not
   see can be found.
3. **Adversarial suite** — Bogk DoS file + mutations, decompression bombs, shadow-attack
   samples, polyglots, xref cycles, deep nesting. All must fail *fast and cleanly*.
4. **Corpus tracking** — dashboard per milestone: % opens, % text-accurate, % pixel-accurate,
   median parse/render time. Regressions block merge.
5. **Proof hygiene** — CI: zero `sorry`, `#print axioms` on top-level theorems shows only
   `propext/Classical.choice/Quot.sound`, no `partial`/`unsafe`/`panic!` in `Core/`; a scan
   of the *built* environment of the strict modules checks the same on every definition
   (derived ones included), and the guard is tested against planted violations.
6. **Scaling suite** — accumulating structures (objects, page-tree kids, revisions, operators, path
   segments, dictionary keys, resource lookups, marks, …) are timed at `n` and `2n`; more than three
   times as long at `2n` fails the build. Wall-clock time is not in the S3 theorems, so this is
   where it is checked, for the structures that have a probe.
7. **Assertions build and sanitizers** — tests, fuzzing, the adversarial files and a pinned
   corpus also run on a build with the runtime's bounds assertions on (the release build
   compiles them out), and the C around the core (Tk shim, worker sandbox, macOS C API) is
   built and tested under AddressSanitizer and UndefinedBehaviorSanitizer on Linux and macOS: they
   exercise the compiler and runtime that the proofs trust.

---

## 8. Key design decisions (made) and open questions

**Decided (rationale above):**
- Lean 4 end-to-end for the trusted path; FFI only in the quarantine zone for DCT/JPX.
- Spec-first with equivalence proofs (EverParse pattern), not verified-combinator-only.
- Strict/repair two-parser architecture (Caradoc pattern) with conservativity proof.
- One DisplayList feeding both raster and text (makes C6 structural).
- Rational-arithmetic geometric model as proof reference; float implementation tested.
- The viewer shell is a **native desktop app**, not a webapp: Lean compiles to native code
  via C, so the verified core links directly into any toolkit with a C FFI. A web shell would
  need either server-side parsing (reintroducing the network boundary the threat model
  avoids) or an immature Lean→WASM target. Browser-rendered SVG dumps remain fine as a
  *development* inspector view — the core never runs in a browser.
- **Annotations live inside the PDF, by incremental update** (2026-11-20): user highlights
  and notes are written as standard annotation objects appended to the file (ISO 32000-2
  §7.5.6), never in place, with the conservativity theorem C7 and a re-parse by our own
  strict parser before anything is written. Reason: other viewers must find them; a
  sidecar only we read would make the annotations ours alone. XFDF stays as interchange.
- **bib-lean integration: this repository is a Lake dependency of bib-lean, pinned by
  commit and built from source; the viewer is launched through bib-lean's reader
  contract** (2026-11-20): `viewer --biblean` speaks the contract over loopback HTTP with
  the token on file descriptor 3; `viewer` stays a non-default target so a dependent's
  plain `lake build` never needs Tk; the Lean and Batteries pins must stay in step with
  bib-lean's (Phase 10). **Descoped 2026-11-23 at the human's request: the integration
  moves to the bib-lean side; Phase 10 here is viewer polish only. The `--biblean` code
  stays as-built until bib-lean's replacement lands.**

**Open — revisit at the marked milestone:**
- *Inflate performance in Lean* (M3): if proven-Lean inflate is too slow on big scanned PDFs,
  options: optimize (ByteArray, tail calls), or C zlib in quarantine with Lean re-validation
  — keeping the Lean one as the differential oracle.
- *Rasterizer performance* (M7): compiled Lean should manage; fallback is coarser
  tiling/caching in the shell, never moving raster logic out of the core.
- *How much crypto to trust* (M4): AES from vetted C (sandboxed) vs Lean implementation.
- *GUI toolkit for the shell* (M8): native app decided (above); the toolkit itself is still
  open — GTK, Qt, Tauri, SDL all work via C FFI; the shell is unverified and replaceable.
- *Proof-effort budget*: which C-properties get full mechanization vs property-based testing
  first with proofs retrofitted (C3 is the likeliest to stage this way).

## 9. Risks

| Risk | Impact | Mitigation |
|---|---|---|
| Spec ambiguity (ISO 32000 is loose) | Proofs against a wrong spec | Differential testing (§7.1); adopt SafeDocs/PDF-Association clarifications; document every deviation |
| Font complexity explodes Phase 6 | Schedule | Tier the formats (TrueType → CFF → Type 1 → CID); substitution fallback keeps corpus numbers moving |
| Termination proofs harder than expected | Core novelty at risk | Fuel + visited-set patterns are standard; worst case: explicit fuel with proven-sufficient bounds (weaker but sound) |
| Lean performance | Unusable viewer | Compiled Lean + ByteArray discipline; profile from M1; quarantine-zone escape hatch for image codecs only |
| Proof maintenance cost as grammar widens | Velocity | §5.3: never widen without proofs; spec/impl separation localizes breakage |
| One-person bus factor on proofs | Continuity | Proof patterns documented in-repo (`SRC/DOC/proof-patterns.md`) from Phase 1 |

## 10. Repository layout

The VeriApps Guide's Appendix C.1 layout (Phase 19, tasks 19.2a/19.2b; ledger Decisions 19.1a/b):
every `.lean` file is under `SRC/LEAN`, everything else maintained is under `SRC` by kind, and
the root holds only configuration.

```
leanpdf/
  lakefile.lean  lake-manifest.json  lean-toolchain  veriapps-build.toml  specs.csv
  README.md  LICENSE  CLAUDE.md  progress.md  .github/ (workflows, CONTRIBUTING.md)
  SRC/
    LEAN/
      CODE/                    -- lib LeanPdf: the program
        LeanPdf.lean           -- umbrella (never imports SPECS or PROOFS)
        LeanPdf/
          Core/                -- verified: no IO, no partial, no unsafe
            Lex.lean           -- Phase 1
            Object.lean
            Xref.lean          -- Phase 2
            Filter/            -- Phase 3 (Flate, A85, ...)
            Doc.lean           -- Phase 4 (catalog, page tree)
            Crypt.lean
            Content/           -- Phase 5 (interpreter, DisplayList)
            Font/              -- Phase 6
            Text.lean
            Raster/            -- Phase 7
            Limits.lean        -- the resource-limit record (S3)
          Repair.lean          -- lenient path (total, conservative)
          Quarantine/          -- FFI decoders + revalidation proofs
          Shell/               -- unverified native viewer + inspector (MVP track)
      SPECS/                   -- lib LeanPdfSpec: what is promised (imports CODE only)
      PROOFS/                  -- lib LeanPdfProof: denotational specs + the theorems
        LeanPdfProof/Spec/
      APPS/                    -- the executables' root modules
      TEST/Tests/              -- lib Tests: the suites, the fuzz driver
      TOOLS/                   -- the Lean guards, benches, their fixtures
      EXAMPLES/                -- the API example client
    TEST/                      -- golden/  adversarial/  differential/  fixtures  corpus/
    TOOLS/                     -- guards, corpus tooling, smoke scripts, packaging/
    NATIVE/                    -- c/ (Tk shim, worker sandbox)  macos/ (Swift app, C API)
    DOC/                       -- Plan.md (this file)  proof-patterns.md  deviations-from-spec.md
                               -- corpus.md  ...  assets/
```

## 11. Immediate next steps

1. Phase 11 port (11.3a–11.6): the native macOS shell per
   [SRC/DOC/macos-design.md](macos-design.md); the Linux Tk build stays green.
2. Phase 12 remainder: the open C4 follow-ups (12.7g, 12.7h); the external review (12.9)
   is deferred by the human.
3. Phase 16 (notes UX, issue #32), on its own branch from `main`: the design decisions
   (16.1: moving a quad-anchored note, the icon, the editor modes) go to Decisions first.
4. Phase 17 (capability theorems, §6) runs now, from main, independent of PRs #25/#34/#35
   (the human, 2026-12-10). Its design decisions (17.1) are in the ledger's Decisions. It
   brings its own capability scan instead of waiting for Phase 13's environment scan, and
   bib-lean is removed so that `no_network` is unconditional.
4. Phase 18 (audit response, §6) is done and on main: the external audit's issues #41–#45
   and the Linux-test issues #48–#49 are closed; the Tcl pipe/`interp` hardening, the App
   Sandbox and a TSYNC-free filter for Rosetta stay the human's to schedule.
5. Phase 19 (store review response + the Guide's layout, §6) merged into main (PR #50,
   2026-12-15) with the tree move: everything maintained lives under `SRC/`. The
   store-page and certificate findings are the human's with the store; the next release is
   tagged on main and re-certified.
6. Phase 22 (review response II, §6) incorporated PR #40 and merged into main through
   PR #54. Phase 19 tasks 19.m1–19.m6 bring those fixes into the new layout and check
   both milestones together before PR #50 returns to review.
7. Phases 20–21 (Windows port, §6) are done: M20 and M21 ticked 2026-12-15, merged through
   PRs #53/#57/#58. Windows x86_64 ships with the confined worker (AppContainer + job
   object), verified on a Windows machine.
8. Phase 23 (complete rename to LeanPDF, §6) is the loop's scope (`Loop scope: phases
   23–23`), on the `leanpdf` repository. One certification event covers the entire rename.
