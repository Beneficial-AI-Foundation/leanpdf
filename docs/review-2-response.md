# Response to the two reviews of commit 507d955

Two external reviews of commit `507d955` (2026-12-09):

* **Spec review** (2026-12-10) of the 31 theorems then named in `specs.csv`: spec acceptance
  score 62%: 8 accept, 1 accept with minor changes, 18 change the Lean, 3 change the written
  spec, 1 reject; 15 gaps; proposed replacement and new specs.
* **Reverse-Lamport review** (2026-12-11, lamport-proof v0.2.0) of README's 8 headline claims
  and the same 31 rows: 1 headline claim follows, 4 do not, 3 are indeterminate; all 31 rows
  follow.

This file is the disposition of every finding. It was first written on 2026-12-14 from a check
of each finding against `main` at `1f4a2eb`; ledger Phase 22 works through the open ones and
task 22.30 completes the table. The "Task" column names the ledger row.

**What main changed since the reviewed commit.** `SafePdf/Core/`, `SafePdf/Spec/` and
`SafePdf/Api.lean` are unchanged apart from one docstring and two `Repr` instances, so **no
Lean-side finding is addressed on main**. What changed is wording (task 18.8 and the
`specs.csv` accuracy passes), the removal of bib-lean (17.10) and the guards (18.3–18.5).
The reviewers' own proofs are not in this repository: each "proved" below is to be proved
again from the statement the review gives.

**Open PR #40** (`spec-review-fixes`) answers an earlier spec review (of `d08d672`). It is
wording plus one theorem (`writeUpdate_page_kept`) and conflicts with main in `specs.csv`,
`docs/safety.md` and `docs/comparison.md`. Task 22.1 merges it into the phase branch; "#40"
below marks what arrives that way.

Status: **on main** (already addressed) · **#40** (addressed on PR #40's branch) ·
**open** · **gap** (no Lean was drafted by the reviewers; 22.30 records it as a stated proof
gap and narrows the written claim).

## 1. Headline claims (reverse-Lamport review)

| # | Claim (README) | Verdict | On main at 1f4a2eb | Task |
|---|---|---|---|---|
| H1 | The core's types contain no `IO`, so it cannot touch the network, the file system or other processes | indeterminate | **open.** The only reason is the pinned `jpeg2000` package, called by the rasterizer. `capscan` follows references through it for capability IO, and its 47-module import closure at the pin has no `partial`, `unsafe`, `extern`, `implemented_by` or `IO`; but no guard applies the strict rules to it and no document scopes the claim | 22.26, 22.27, 22.29 |
| H2 | Every core function terminates on every byte string | indeterminate | **open**, same reason: no guard would notice a `partial` or `implemented_by` inside `JPEG2000.*` | 22.26 |
| H3 | Exceeding an explicit limit returns `Error.limitExceeded` instead of slowing down | does not follow | **open.** README:32–33, Plan.md S3, safety.md:42 and `Core/Limits.lean:5` are unchanged. `q q q` under `maxOpsPerPage := 2` returns two operators, a warning and `truncated = true` (`Core/Content/Ops.lean:372`). Twelve limits answer with the error; fifteen others degrade with a warning, a skip, a clamp or a crop | 22.8, 22.27, 22.28, 22.29 |
| H4 | Annotations are saved to a new file, or over the opened file | does not follow | **on main.** The counterexample was bib-lean's HTTP `PUT`; bib-lean was removed (17.10) and no third destination remains. Residue: Plan.md S8 and lines 42, 268–269 still name it; dead `Route.library` | 22.3, 22.29 |
| H5 | Memory safety (no `unsafe`, no FFI in the core) | indeterminate | **partly.** `@[extern]` is now checked for our own modules (`hygiene.py`, `envscan`); the dependency is not scanned | 22.26 |
| H6 | A bad page never breaks another; repaired files are flagged | does not follow | Page isolation: **on main** (18.8 scoped it to faults found while a page is interpreted or rendered; opening is strict by design). Repaired flag: **open**: the Tk viewer never shows it (`State.title`, `showStatus`), yet README:120 says the viewer does; the macOS app shows it | 22.24 |
| H7 | Extracted text comes from the same interpreter pass that renders the page | does not follow | **on main** for README, safety.md and the `pageText` docstring (18.8). Residue: comparison.md:43, safedocs-comparison.md:44, api.md:109 ("the text the page displays"), `Api.lean:27`, Plan.md C6 | 22.27, 22.28, 22.29 |
| H8 | Unambiguous interpretation across incremental updates | follows | nothing to do; "for a strict open" is not said in rows 9–10, README:33–34, safety.md:45 | 22.27 |

## 2. Spec review: verdicts

Row numbers are `specs.csv` on main. The 8 accepted rows (`loadChain_cycle_rejected`,
`uriText_ascii`, `decode_pixels`, `parseObj_ok_iff`, `glyph_provenance`, `glyph_codes`,
`findAll_sound`, `History.undo_redo`) need no change to their Lean.

| Theorem (row) | Verdict | On main | What closes it | Task |
|---|---|---|---|---|
| `mergeChain_keys_nodup` (10) | reject | open | replace by merge completeness `mergeChain_keys_iff` | 22.13 |
| `resolveEntry_winner_unique` (9) | change Lean | partly: the row now names `resolveEntry_eq_some_iff` (an iff, so an invented entry no longer survives) and discloses the 9 TiB bridge | `openBytes_lookup_newest` on `Api.openBytes` | 22.10, 22.14 |
| `c7` (22) | change Lean | partly: the "reopens" wording is narrowed; **#40** adds the page-at-index conjunct | `save_c7` at `Save.build` | 22.4 |
| `openBytes_strict_no_repair` (13) | change Lean | open | strict open = an open written with the strict path only | 22.13 |
| `toScreen_eq` (56) | change Lean | open; **#40** says the renderer link is not a theorem | `toScreen_renderer` | 22.20 |
| `Pool.used_le_ceiling` (40) | change Lean | open; **#40** discloses it | ceiling kept from the viewer's initial pools | 22.23 |
| `loadChain_terminates` (4) | change Lean | partly: the row calls the theorem a marker; `envscan` now checks the escape hatches by rule | conjoin `loadChainCounted_calls_le` | 22.13 |
| `openDoc_cycle_error` (6) | change Lean | open; the row lacks even the bridge sentence | `openBytes_cycle_error` on `ofSession` and `Api.openBytes` | 22.11, 22.14 |
| `walk_shared_error` (7) | change Lean | open; docstring still claims "one parent listing it twice" (**#40** fixes the docstring) | `walk_shared_error_app` on `walkB` | 22.11, 22.14 |
| `step_iff_exec` (46) | change Lean | open; **#40** narrows the wording | `stepR_exec` for every operator but the ten the runner handles itself | 22.17 |
| `writeAnnots_value` (23) | change Lean | open; **#40** replaces the row by `c7Value'` | `save_value` at `Save.build`; its "opened cleanly" proviso for viewer-opened documents | 22.4, 22.15 |
| `c7Update` (24) | change Lean | open; **#40** adds the index conjunct and `writeUpdate_page_kept` | `save_c7` | 22.4 |
| `pageText_glyphs` (49) | change Lean | partly: the `pageText` docstring is fixed; the theorem's own docstring and api.md:109 still overclaim | `pageTextCore_glyphs`, `pageText_glyphs_page` | 22.21, 22.28 |
| `decodeStream_size_le` (36) | change Lean | open; **#40** names `decodeStreamB_size_le` in the row | one statement for both decoders | 22.16 |
| `flateDecodeW_steps_le` (37) | change Lean | open; **#40** names the bridge lemmas | bridge conjoined with the bound | 22.16 |
| `lexAll_eq` (43) | change Lean | open; **#40** lists `Spec.LexEquiv.next_eq` | the row names `next_eq` | 22.1 |
| `Api.renderPage_size` (57) | change Lean | open | `renderDocPage_size` | 22.20 |
| `Api.toPage_toScreen`, `Api.toScreen_toPage` (54, 55) | change Lean | open | conjoin `Geom.toPage_toScreen`, `Geom.toScreen_toPage` | 22.16 |
| `RepairAgree.c4` (47) | change written | **on main**: the row states the conditions and the budget bridges; safety.md gap 1 is fixed | — | — |
| `outline_bounded` (39) | change written | partly: the row says "free entries included"; `Api.lean:569`, `Api.lean:30` and api.md:131 still say "cycle-safe" | wording; `outline_items_nodup` | 22.19, 22.28 |
| `parseObject_print` (45) | change written | partly: the row is done; the docstring and safety.md:49 are fixed by **#40** | `parseObject_print_end` | 22.18 |
| `openBytes_strict` (12) | minor | open: docstring "was not repaired", api.md:123 | conjoin the strict path's document | 22.13, 22.28 |

## 3. Spec review: gaps

| # | Gap | On main | What closes it | Task |
|---|---|---|---|---|
| G1 | **Budgeted twins are unbridged at default limits** (rated most damaging): every bridge needs 2.25 GiB to 9 TiB of budget against the 1 GiB default | open; rows 5, 9 and 47 disclose it | per-filter limit monotonicity, then `budgeted_twins_sound` | 22.5–22.11 |
| G2 | **A cyclic `/Prev` chain opens through repair** under a small caller-set budget (behaviour, present on main: a limit error is not final, `Core/Open.lean:1687`) | open | make the budget error final; `openBytes_cycle_final` | 22.12 |
| G3 | The text users search and copy is not tied to the page text; `/ActualText` replaces it | open; no user-facing document mentions `/ActualText` | `pageText_text_of_glyphs`, `pageText_glyphs_annots`, `normChars_chars`, `mem_findAll`; disclosure. The cells-to-glyphs tie through the layout heuristic: **gap** | 22.21, 22.22, 22.27 |
| G4 | Nothing forces the app to work (open, save, decode liveness) | open | **gap** (needs well-formedness predicates and a reference inflate) | 22.30 |
| G5 | Decision flags no spec reaches: Save's `confirmed` and disk-changed check; `safepdf_marks_create` has no strict option | partly: `fs_ops_user_justified` (Phase 17) covers the Tk write grants | `route_overwrite_silent`; a strict option on the marks API | 22.3, 22.4 |
| G6 | A save keeps the page tree; a crafted `/Annots` entry can make an edit supersede the catalog or any other dictionary (**confirmed by reading**: `markOf` and `supOk` test neither `/Type /Annot` nor membership; only `Save.build`'s strict reopen stops the catalog case, nothing stops `/Info`, `/AcroForm`, a resources dictionary) | open | the writer supersedes only listed annotations; `save_keeps_pages` | 22.2 |
| G7 | One meaning per file beyond lookups | open | `mergeChain_keys_iff`, `openBytes_section` | 22.13 |
| G8 | Excess is an error, never a truncation | open; every over-limit branch does return the error | `decodeStream_limit_mono` and its budgeted twin | 22.5–22.8 |
| G9 | The object reader on real files | open; **#40** records it as a proof gap | `parseObj_of_prefix`, `parseObject_print_end` | 22.18 |
| G10 | The content runner's own work (`gs`, `Do`, `Tf`, colour spaces, `BDC`) | open | `nums_spec`; rules for the ten operators: **gap** (need rule design) | 22.17, 22.30 |
| G11 | Page orientation | open; `Geom.toScreen_corner_*` exist, unlisted | `toScreen_corners` | 22.20 |
| G12 | The shown link address is the address | open | `uriText_printable_id` | 22.22 |
| G13 | Search and extraction completeness | open | `mem_findAll`, `extract_complete` | 22.21, 22.22 |
| G14 | Outline items repeat | open | `outline_items_nodup` | 22.19 |
| G15 | Undo and redo at the handler | partly: `History.redo_undo` exists, unlisted | list it; a law on `FfiMarks.undoRedo`. `Viewer.undoRedo` (an `App Unit`): **gap** | 22.23, 22.30 |
| G16 | The Flate work bound cannot see the real decoder | open | **gap**: the row says so (22.16). Defining the decoder as the counted one's first component is rejected for speed (ledger Decisions) | 22.30 |

## 4. Other findings

| # | Finding | On main | Task |
|---|---|---|---|
| D1 | safety.md drift: `:41` (`Error.cycle` pinned only for the unbudgeted readers), `:49` (round trip cited as the parser equivalence), `:356–360` (item 0a stale: capped read and true strict mode exist), `:371` (512 MiB, the code says 192); api.md:106, :125 (renderer link) | safety.md's C4 gap item is fixed on main; **#40** fixes `:41`, `:49` and api.md; the other two are open | 22.1, 22.27 |
| D2 | Outline and link URIs with the same non-ASCII bytes are shown differently (confirmed: `%E9` in a link, `%C3%A9` in the worker's outline, `%E9` in the in-process outline) | open | 22.25 |
| D3 | With annotations on, a page font skipped past `maxFormFonts` may make re-extraction differ | plausible, not shown; no theorem claims the equality; it fixes how `pageText_glyphs_annots` is stated | 22.21 |
| D4 | The viewer's second pool (`photoPool`) was not judged | same type, so the invariant holds; ceiling preservation unstated for `admitPhoto` | 22.23 |
| D5 | Certification scope: four rows and `Save.build` sit in lib `SafePdfApp`, outside `veriapps-build.toml`'s `modules = ["SafePdf"]` | open; a question for the human (ledger Blocked) | 22.30 |
| D6 | `uriText_ascii` (row 15) reads as a promise about what the viewers show | open | 22.30 |
| D7 | S5 row of safety.md says "even JPEG is pure Lean in `Quarantine/`, held to core hygiene rules", which is not true of the JPEG 2000 decoder's body; README:190 calls `SafePdf.Api` pure although `Api.openFile` is `IO` | open | 22.27 |
| N1 | Reverse-Lamport row notes still open: rows 6–7 lack the bridge sentence; `findAll_sound` (52) says the viewer hands it the page text, it hands a normalised copy; `Pool.used_le_ceiling` (40) says "the viewer's" but is the Tk viewer's; `parseObj_ok_iff` (44) does not name `parse_eq_ok_iff`; row 47 omits that the public open also checks the page tree; README:91 "a deleted note's text remains recoverable" is wider than row 24 | open | 22.30 |
| N2 | Reverse-Lamport row notes already carried by main's rows: 4 (step counter), 9 (winner as premise), 22 ("opens again"), 36 (image codecs), 39 (free entries), 45 (canonical form), 47 (conditions); the leaf theorems that were only source-checked are covered by the axiom audit by rule (18.3) | on main | — |
