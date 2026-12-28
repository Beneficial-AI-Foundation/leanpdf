# LeanPDF guarantees, side by side

How LeanPDF's guarantees (Plan.md §4: S1–S8 security, C1–C6 correctness) compare with the
other formal-methods work on PDF and with the deployed defenses that share our threat model
(reading a hostile PDF safely). Status date for LeanPDF: 2026-12-24; which phases met their recorded
exit criteria is in [safety.md](safety.md) and progress.md, a mix of machine-checked proofs and
measurements. The columns on other projects are from November 2026 and were not checked again. Revised
2026-11-30: the rows on features (annotations are saved) and compromise containment (the
confined worker, Phase 12). Revised 2026-12-14 (ledger Phase 22): claims reduced to what the
theorems state (resource limits, unambiguity, text provenance). Revised 2026-12-24 (ledger
Phase 29): resource bounds, containment and trusted base. Since 2026-12-28 the rows on containment and the trusted
base also name the preview viewer on lean-gtk ([viewer-gtk.md](viewer-gtk.md)), which is in no release yet.

Legend: **proven** = machine-checked proof; **by construction** = follows from the
architecture or language, no separate proof artifact; **enforced** = a CI check fails when it does not
hold; **tested** / **measured** = empirical evidence (fuzzing, differential testing, timing,
red-teaming); **—** = not provided / out of scope, as far as we know.

## Table 1 — formal-methods work on PDF

| | **LeanPDF** (Lean 4) | **Bogk & Schöpl 2014** (Coq) | **Li et al. 2021** (ACL2) | **Caradoc** (ANSSI, OCaml) | **SafeDocs / DaeDaLus** (Galois) |
|---|---|---|---|---|---|
| Scope | Full read path: parse → document → interpret → rasterize → positioned text; viewer shell | Subset parser only | Reference parser + semantic validator (proof of concept) | Strict/relaxed parser, formal grammar for a restricted syntax, object type checker | Declarative format spec → generated parsers; PDF reference implementation + Arlington object model |
| Memory safety (S1) | By construction, relying on Lean's type system. CI audits axioms and forbids `unsafe`, `partial`, `panic!` and `!`-indexing in `Core/` and in code the core reaches in `jpeg2000` and `jbig2`. The compiler and runtime are trusted; an assertions build and, for our C, sanitizers exercise them | By construction (Coq) | By construction (ACL2/Lisp) | By construction (OCaml) | By construction: generated "safe-by-construction" parsers (C++/Haskell) |
| Termination on **any** input (S2) | **Proven**, incl. xref `/Prev` cycles (`loadChain_reads_bounded` bounds section parses and rules out duplicate offsets on success), cyclic `/Length`, self-containing object streams, `/Kids` cycles — all rejected via `Error.cycle` in < 0.01 ms. The cycle-rejection theorems are stated for the readers without the decode budget; the viewer's budgeted twins make the same checks, tested but not proven (safety.md §5, proof gap 5) | **Proven** for their subset (the result that showed xref cycles hang real readers) | Proven (ACL2 admits only terminating functions) | — (engineered, not proven) | — (language has formal semantics, but termination of the PDF driver's xref walk is hand-written Haskell, not proven) |
| Resource bounds (S3) | **Proven** for what the theorems count (returned bytes, model steps, budget debits; not a whole operation's memory or time): decode bounds (`decodeStreamB_size_le`, and `decodeStream_size_le` for the decoder without a budget), per-operation decode budget (`page_contents_within_budget` for one page’s content streams), Flate work bound (of a counted copy of the decoder), ops/page bound, counted steps of a completely drawn page or tile (`renderPageR_steps`, `renderRegion_steps`), charges for a page's images (`loadImages_work`). Twelve limits answer an excess with `limitExceeded`; two work allowances stop a page, which is shown as drawn partly; the others degrade with a warning, a skip, a clamp or a crop (safety.md §2.2). That an excess is an error and never a truncation is **tested** (the decompression-bomb suite). Time and memory are **measured** (scaling suite, hostile files, fuzzing with linear budgets), and in the viewers contained by the worker's deadline and fences | — | — | — | — |
| No ambient authority (S4) | Core has no `IO` in its type; checked by compiler | n/a (parser study) | n/a | n/a (CLI validator) | n/a (parser library) |
| Unambiguity (S6) | **Proven** for a strict open: one winner per object id across incremental updates, newest-revision-wins (`Spec.Unambiguous`, prefix-stability), for the chain reader without the decode budget (safety.md §5, proof gaps 5, 10 and 11) | — | Validator checks semantics, no unambiguity theorem | Restricted grammar reduces ambiguity (paper argument) | Core program goal — deterministic parsing is a language design property, not a machine-checked theorem about PDF |
| Malformed files (S7, C4) | Strict path first; repair path proven total + bounded; strict *precedence* proven (a successful strict open wins) — full C4 equivalence is open: a golden fixture (`repair-diff.pdf`) shows an independent repair scan diverging on a strict-valid file; result flagged `repaired` | Rejects | Rejects | Strict + relaxed pair (the architecture we adopted), no proofs | Strictness profiles in the driver |
| Spec conformance (C5) | **Proven**: impl ≡ denotational spec for lexer (`LexEquiv`), objects (`ObjEquiv`, round-trip `parseObject_print`; only when the rest of the buffer tokenizes, so not for an object with binary stream data after it, safety.md §5 proof gap 6), interpreter kernel (`step_iff_exec`, `steps_iff_runOps`; the page runner around the kernel is not covered, safety.md §5 proof gap 7) | Spec is the implementation | Spec is the implementation (reference-level) | — | By construction: parser generated from the spec; the *generator* is trusted, not verified |
| Rendering + text (C2, C3, C6) | C2 coordinate round-trips proven (`toPage_toScreen`); C3 glyph provenance/positions proven (`glyph_provenance`); C6 glyph provenance from extraction's own interpreter run (`pageText_glyphs`, stated with annotations off; invisible OCR text kept by default — provenance, not visibility; the viewers' search and copy run with annotations on and index `/ActualText` replacement text, outside the theorem); raster faithfulness **tested** vs MuPDF (by design) | — | — | — | — |
| Device and network capabilities | **Proven** for the shipped Lean executables: every file read and write is justified by an open/save dialog, a file dropped on the window, a confirmation, the command line or the inspector's output variables, startup fonts aside; complete files-touched list of issued operations (`fs_ops_user_justified`, `filesTouched_eq_fsOps`; safety.md §2.6); the Tk viewer hands a web address to the browser, another program, only after the user confirmed it (`web_address_confirmed_tk`). In the additional viewer on lean-gtk, not released yet, "the user chose this file" is on Linux that viewer's own report, and nothing proves it for a dropped file; "the user confirmed this address" is its own report on every system; the programs that exist today keep their guarantees. Camera, microphone and network are excluded **by design, not by proof**: no operation in the fixed list `Op` is labelled as one (`no_network`, a marker over hand-written labels), the interpreter behind the operations is reviewed by hand, and CI scans our code in the built binaries. The Swift/Tcl layers are CI-scanned | — | — | — | — |
| Scripting/forms surface | Excluded by design (no JS, no AcroForm/XFA, no launch actions) | n/a | n/a | Detects/reports | n/a |
| Encryption | RC4-40/128, AES-128/256 open and decrypt (M4, tested against gov't corpus) | — | — | Partial (detects) | In the driver |
| Evidence | Machine-checked proofs (axioms: `propext`/`Classical.choice`/`Quot.sound` only) + fuzzing + differential vs qpdf/MuPDF/pdftotext + adversarial suite + corpus dashboard | Coq proofs | ACL2 proofs | Formal grammar on paper, corpus testing | Formal language semantics + red team: the only PDF parser found **free of defects** in SafeDocs red-teaming |
| Trusted base | Lean kernel + Lean→C compiler and runtime + limits config + our C + the OS sandbox of the worker; shell, Tk and AppKit (in the preview viewer lean-gtk and its C) outside the core | Coq kernel + extraction | ACL2 | OCaml toolchain | DaeDaLus compiler + host toolchain (C++/Haskell) |

## Table 2 — deployed readers and isolation defenses

| | **LeanPDF** | **pdf.js** (Mozilla) | **MuPDF / pdfium / Poppler** | **Dangerzone** (FPF) |
|---|---|---|---|---|
| Approach | Prove the core correct and total | Memory-safe language (JS/WASM) inside the browser sandbox | Native C/C++ engines, hardened by fuzzing; pdfium sandboxed in Chrome | Don't trust the parser at all: convert to pixels inside a disposable sandbox, rebuild a clean file |
| Memory safety | By construction in Lean, premises enforced in CI; not a theorem | Inherited from the JS runtime | — (decades of parser CVEs; mitigated by OSS-Fuzz + process sandbox) | Inherited from containment |
| Termination / DoS | Proven total. The unbudgeted readers reject detected cycles. Tests cover the budgeted path and its repair exceptions (safety.md §5, proof gap 10) | — (ad hoc; hangs historically possible — the 2014 cyclic-xref file class) | — (ad hoc limits) | Bounded by sandbox timeouts |
| Resource bounds | Proven bounds on decoded output and counted work; twelve limits answer with a structured `limitExceeded`, two work allowances stop a page, the others degrade (warning, skip, clamp, crop); excess-is-an-error tested, not proved; time measured, and bounded in the viewers by a 20 s deadline | Ad hoc | Ad hoc | Sandbox quotas |
| Compromise containment | Core: no IO by type. All PDF processing of the viewers (open, draw, text, save) runs in a separate worker confined by the OS (macOS seatbelt, Linux seccomp, Windows AppContainer) with an empty environment, killed on deadline or memory/CPU limits (safety.md §2.4). A CI scan of the Lean code shows that the release GUI code runs no PDF code on a document; it does not cover the preview viewer on lean-gtk, which uses the same worker. The GUI process itself (Tk, AppKit or lean-gtk, file and clipboard access, XFDF files) is not sandboxed, nor is the inspector | Browser origin sandbox | OS process sandbox (Chrome) or none (library use) | **The** guarantee: compromise stays in the container/VM; trusts kernel/container runtime |
| Fidelity & text | Extraction and rendering are separate runs of one interpreter; C6 proves glyph provenance within the extraction run (annotations off), not agreement with the render; invisible OCR text kept by default; positions proven (C3) | Text layer is a separate pass from rendering (poisoning mismatch possible) | High fidelity, no guarantees | Lossy: pixels only; text restored by OCR ≠ original text |
| Scripting/forms | Excluded by design | AcroForm JS executed (sandboxed interpreter) — surface present | Optional JS engines (V8/mujs) — surface present | Stripped by reconstruction |
| Features | Viewing plus annotations (highlights, notes, free text, ink) saved as an incremental update; academic/office corpus (target); no JS/forms/multimedia | Full-featured | Full-featured, fastest | Read-only output |
| Evidence | Proofs + tests (above) | Massive deployment, fuzzing | Massive deployment, OSS-Fuzz | Audits of the sandbox |

## Methodology relatives (no table column — different formats)

* **EverParse / EverCBOR** (F\*, Microsoft): the strongest verified-parser guarantees in
  production (memory safety, functional correctness, non-malleability; deployed in Hyper-V).
  Our C5 spec/impl discipline follows their pattern; they never faced PDF's cross-reference
  graphs, filters or rendering.
* **Narcissus** (Coq) and **RecordFlux** (SPARK): correct-by-construction encoder/decoder
  derivation for simpler binary formats.
* **Verified parser generators** — CompCert's validated LR(1) frontend, CoStar (verified
  ALL(\*)): grammar-level guarantees; PDF is not context-free, which is why our termination
  arguments (§5.2) are bespoke measures, not grammar theorems.
* **Yardsticks** — CompCert, seL4, CakeML set the scale for "verified system" claims and the
  TCB framing (trust a proof kernel, not a hypervisor). **HACL\* / Project Everest** verified
  crypto is a pointed contrast: our RC4/AES/SHA are *tested against vectors, not proven*
  (Plan.md §8 open question).

## What no other project provides, as far as we know (the gap LeanPDF fills)

1. Machine-checked **termination of xref resolution on arbitrary input** — full model
   (classic tables, xref streams, object streams, hybrids, incremental updates), not a subset.
2. **Proven resource bounds** through the filter stack: decoded output is bounded by theorem;
   that a decompression bomb gives an error rather than a truncated result is tested.
3. **Proven unambiguity** across incremental updates for a strict open (anti shadow-attack
   property), for the reader without the decode budget.
4. **Proven text provenance** (C6) — extracted glyphs are exactly the display items of
   extraction's own interpreter run (annotations off; rendering is a separate run) (visibility is separate: invisible OCR text is kept by
   default).
5. A **proven-total, bounded repair path** that never overrides a successful strict parse
   (full conservativity, C4, remains open).

## Honest gaps (ours)

* Raster pixel faithfulness and font quality are **tested** (differential vs MuPDF), not
  proven — deliberate (Plan.md §4 "Tested, not proven").
* Crypto primitives tested against vectors, not proven.
* Reading-order heuristic for text extraction is tested, not proven (M6: text similarity 0.9949
  vs MuPDF).
* Wall-clock time and memory are measured, not proven; one hostile page can take over 20 s.
* A legitimate page over a work allowance is drawn partly; the corpus has no maps or CAD drawings.
* The viewer shell and inspector are unverified by design, and only the document worker is sandboxed.
* All testing is self-run: no samples from real attacks, no OSS-Fuzz, no external audit.
* Proofs are against *our* spec of ISO 32000; differential testing is what ties that spec to
  the world (deviations recorded in `SRC/DOC/deviations-from-spec.md`).

## Sources

* Plan.md §2 (prior-art table) and progress.md exit criteria (theorem names, measurements).
* [Galois — DaeDaLus project](https://www.galois.com/project/daedalus);
  [DaeDaLus: Safer Document Parsing (paper)](https://researchconnect.buffalo.edu/en/publications/daedalus-safer-document-parsing/)
  — generated memory-safe parsers; PDF reference implementation "the only parser … found free
  of defects" in red-teaming.
* [DARPA SafeDocs program](https://www.darpa.mil/research/programs/safe-documents);
  [DARPA formal-methods spotlight](https://www.darpa.mil/research/research-spotlights/formal-methods/examples).
* [PDF Association — SafeDocs research](https://pdfa.org/safedocs-latest-research-into-securing-pdf/)
  (Arlington PDF Model validation), [SafeDocs: DARPA does PDF](https://www.pdfa.org/safedocs-darpa-does-pdf).
* [Bogk & Schöpl 2014](https://ieee-security.org/TC/SPW2014/papers/5103a198.PDF) (Coq subset
  parser, cyclic-xref DoS); [Li et al. 2021](https://conferences.computer.org/sp/pdfs/spw/2021/893400a142.pdf)
  (ACL2 reference parser + validator); [Caradoc](https://github.com/ANSSI-FR/caradoc) (ANSSI).
* [EverCBOR / EverParse](https://www.microsoft.com/en-us/research/wp-content/uploads/2025/10/evercbor.pdf);
  [pdf.js](https://mozilla.github.io/pdf.js/); [MuPDF](https://mupdf.com);
  [pdfium](https://pdfium.googlesource.com/pdfium/); [Dangerzone](https://dangerzone.rocks).
