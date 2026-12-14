# Response to the two reviews of commit 507d955

Two external reviews of commit `507d955` (2026-12-09):

* **Spec review** (2026-12-10) of the 31 theorems then named in `specs.csv`: spec acceptance
  score 62%: 8 accept, 1 accept with minor changes, 18 change the Lean, 3 change the written
  spec, 1 reject; 16 gaps; proposed replacement and new specs.
* **Reverse-Lamport review** (2026-12-11, lamport-proof v0.2.0) of README's 8 headline claims
  and the same 31 rows: 1 headline claim follows, 4 do not, 3 are indeterminate; all 31 rows
  follow.

This file is the disposition of every finding. It was first written on 2026-12-14 from a check
of each finding against `main` at `1f4a2eb`; ledger Phase 22 works through the open ones and
task 22.11 completes the table. The "Task" column names the ledger row.

**Scope of the response (the human, 2026-12-14): wording, plus two behaviour fixes with tests;
no new proofs.** A finding is closed in one of four ways:

* **on main**: already addressed;
* **fixed**: a code change with tests;
* **listed**: a theorem that already exists, and already states the property at the function
  the app runs, is named in the `specs.csv` row;
* **narrowed**: the written claim is reduced to what its theorem says, and the gap is added
  to `docs/safety.md`'s stated proof gaps with the statement that would close it. Those
  statements, as the reviewers wrote them, are kept in
  [review-2-statements.md](review-2-statements.md).

**What main changed since the reviewed commit.** `SafePdf/Core/`, `SafePdf/Spec/` and
`SafePdf/Api.lean` are unchanged apart from one docstring and two `Repr` instances, so **no
Lean-side finding is addressed on main**. What changed is wording (task 18.8 and the
`specs.csv` accuracy passes), the removal of bib-lean (17.10) and the guards (18.3–18.5).

**Open PR #40** (`spec-review-fixes`) answers an earlier spec review (of `d08d672`). It is
wording plus one theorem (`writeUpdate_page_kept`) and conflicts with main in `specs.csv`,
`docs/safety.md` and `docs/comparison.md`. Task 22.1 merges it into the phase branch; "#40"
below marks what arrives that way.

The "Now" column is the state on main at `1f4a2eb`; "Closes as" is how Phase 22 closes it.

## 1. Headline claims (reverse-Lamport review)

| # | Claim (README) | Verdict | Now | Closes as | Task |
|---|---|---|---|---|---|
| H1 | The core's types contain no `IO`, so it cannot touch the network, the file system or other processes | indeterminate | open. The only reason is the pinned `jpeg2000` package, called by the rasterizer. `capscan` follows references through it for capability IO, and its 47-module import closure at the pin has no `partial`, `unsafe`, `extern`, `implemented_by` or `IO` (by grep); but no guard applies the strict rules to it and no document scopes the claim | fixed (the guards cover the decoder) | 22.6, 22.8, 22.10 |
| H2 | Every core function terminates on every byte string | indeterminate | open, same reason: no guard would notice a `partial` or `implemented_by` inside `JPEG2000.*` | fixed | 22.6 |
| H3 | Exceeding an explicit limit returns `Error.limitExceeded` instead of slowing down | does not follow | open. README:32–33, Plan.md S3, safety.md:42 and `Core/Limits.lean:5` are unchanged. `q q q` under `maxOpsPerPage := 2` returns two operators, a warning and `truncated = true` (`Core/Content/Ops.lean:372`). Twelve limits answer with the error; fifteen others degrade with a warning, a skip, a clamp or a crop | narrowed (the two classes of limit) | 22.8, 22.9, 22.10 |
| H4 | Annotations are saved to a new file, or over the opened file | does not follow | **on main.** The counterexample was bib-lean's HTTP `PUT`; bib-lean was removed (17.10) and no third destination remains. Residue: Plan.md S8 and lines 42, 268–269 still name it; `Route.library` is dead code | on main; Plan.md narrowed; the dead code stays | 22.10 |
| H5 | Memory safety (no `unsafe`, no FFI in the core) | indeterminate | partly. `@[extern]` is now checked for our own modules (`hygiene.py`, `envscan`); the dependency is not scanned | fixed | 22.6 |
| H6 | A bad page never breaks another; repaired files are flagged | does not follow | Page isolation: **on main** (18.8 scoped it to faults found while a page is interpreted or rendered; opening is strict by design). Repaired flag: open — the Tk viewer never shows it (`State.title`, `showStatus`), yet README:120 says the viewer does; the macOS app shows it | fixed (the Tk viewer shows it) | 22.4 |
| H7 | Extracted text comes from the same interpreter pass that renders the page | does not follow | **on main** for README, safety.md and the `pageText` docstring (18.8). Residue: comparison.md:43, safedocs-comparison.md:44, api.md:109 ("the text the page displays"), `Api.lean:27`, Plan.md C6 | narrowed | 22.8, 22.9, 22.10 |
| H8 | Unambiguous interpretation across incremental updates | follows | nothing to do; "for a strict open" is not said in rows 9–10, README:33–34, safety.md:45 | narrowed | 22.7, 22.8 |

## 2. Spec review: verdicts

Row numbers are `specs.csv` on main. The 8 accepted rows (`loadChain_cycle_rejected`,
`uriText_ascii`, `decode_pixels`, `parseObj_ok_iff`, `glyph_provenance`, `glyph_codes`,
`findAll_sound`, `History.undo_redo`) need no change to their Lean. All row work is task
22.7 unless the last column names another.

| Theorem (row) | Verdict | Now | Closes as: what the row will say | Also |
|---|---|---|---|---|
| `mergeChain_keys_nodup` (10) | reject | open | **retired**: it holds of every function into a sorted section; merge completeness becomes a stated gap | 22.8 |
| `resolveEntry_winner_unique` (9) | change Lean | partly: the row now names `resolveEntry_eq_some_iff` (an iff, so an invented entry no longer survives) and discloses the 9 TiB bridge | narrowed: adds "for a strict open"; no theorem at `Api.openBytes` | 22.8 |
| `c7` (22) | change Lean | partly: the "reopens" wording is narrowed; **#40** adds the page-at-index conjunct and says it is the add-only writer | narrowed: about `writeAnnots`, which only tests call; Save runs `Save.build` → `writeEdits` → `writeUpdate` | 22.1 |
| `openBytes_strict_no_repair` (13) | change Lean | open | **listed**: `openFileBLogged_false` (with repair off the budgeted open's result is the strict path's, and zero attempts), one level below `Api.openBytes`; the row drops "strong evidence" | — |
| `toScreen_eq` (56) | change Lean | open; **#40** says the renderer link is not a theorem | narrowed: it unfolds a definition; the renderer's use of the matrix is read from its code | 22.1, 22.9 |
| `Pool.used_le_ceiling` (40) | change Lean | open; **#40** discloses it | narrowed: the Tk viewer's ledger; the structure's own invariant; a fixed ceiling is stated for `release` and `makeRoom` only | 22.1 |
| `loadChain_terminates` (4) | change Lean | partly: the row calls the theorem a marker; `envscan` now checks the escape hatches by rule | **listed**: `loadChainCounted_fst` and `loadChainCounted_calls_le` (the reader is its counted twin; at most `min(bytes.size, maxRevisions)` section parses) in place of the marker | — |
| `openDoc_cycle_error` (6) | change Lean | open; the row lacks even the bridge sentence | narrowed: about the unbudgeted `openDoc`; the bridge `ofSession_eq` needs one decode allowance of budget left, more than the default budget holds | 22.8 |
| `walk_shared_error` (7) | change Lean | open; the docstring still claims "one parent listing it twice" (**#40** fixes the docstring) | narrowed: about the unbudgeted `walk`; the bridge `walkB_sim` has the same budget hypothesis | 22.1, 22.8 |
| `step_iff_exec` (46) | change Lean | open; **#40** narrows the wording | narrowed: the operator kernel `Interp.exec`; the page runner handles `Do gs Tf CS cs SC SCN sc scn BDC` itself and no theorem ties it to the kernel | 22.1, 22.8 |
| `writeAnnots_value` (23) | change Lean | open; **#40** replaces the row by `c7Value'` (the writer Save calls, no `EncKept`) | **listed** via #40 (`c7Value'`), and narrowed: its "opened cleanly" proviso is proved only for the unbudgeted open | 22.1 |
| `c7Update` (24) | change Lean | open; **#40** adds the index conjunct and `writeUpdate_page_kept` | narrowed: about `writeUpdate`, the writer Save calls through `writeEdits`; no theorem at `Save.build` | 22.1, 22.8 |
| `pageText_glyphs` (49) | change Lean | partly: the `pageText` docstring is fixed; the theorem's own docstring and api.md:109 still overclaim | narrowed: annotations off, on `Api.pageText`; the worker runs `pageTextB`, equal to `Api.pageTextCore` by `pageTextB_init`; search and copy run with annotations on, outside the theorem | 22.8, 22.9 |
| `decodeStream_size_le` (36) | change Lean | open; **#40** names `decodeStreamB_size_le` in the row | **listed** via #40: `decodeStreamB_size_le` | 22.1 |
| `flateDecodeW_steps_le` (37) | change Lean | open; **#40** names the bridge lemmas | **listed** via #40 (`flateDecodeW_fst`, `flateDecode_cap`), plus "does not show that the real decoder does no work the copy leaves uncounted" | 22.1 |
| `lexAll_eq` (43) | change Lean | open; **#40** lists `Spec.LexEquiv.next_eq` | **listed** via #40: `next_eq`, the lexer at every position | 22.1 |
| `Api.renderPage_size` (57) | change Lean | open; **#40** says an empty image would satisfy it | narrowed: the viewers call `Glyph.renderDocPage`; `Glyph.renderPage_size` is about the core renderer that, by reading the code, both end in | 22.1 |
| `Api.toPage_toScreen`, `Api.toScreen_toPage` (54, 55) | change Lean | open | **listed**: `Geom.toPage_toScreen`, `Geom.toScreen_toPage`, the functions the viewers call | — |
| `RepairAgree.c4` (47) | change written | **on main**: the row states the conditions and the budget bridges; safety.md gap 1 is fixed | on main; adds that the public open also checks the page tree | — |
| `outline_bounded` (39) | change written | partly: the row says "free entries included"; `Api.lean:569`, `Api.lean:30` and api.md:131 still say "cycle-safe" | narrowed: "does not by itself say that no entry is repeated" | 22.8, 22.9 |
| `parseObject_print` (45) | change written | partly: the row is done; the docstring and safety.md:49 are fixed by **#40** | on main and #40 | 22.1 |
| `openBytes_strict` (12) | minor | open: docstring "was not repaired", api.md:123 | narrowed: "carries a repaired flag of false" | 22.8, 22.9 |

## 3. Spec review: gaps

| # | Gap | Now | Closes as | Task |
|---|---|---|---|---|
| G1 | **Budgeted twins are unbridged at default limits** (rated most damaging): every bridge needs 2.25 GiB to 9 TiB of budget against the 1 GiB default | open; rows 5, 9 and 47 disclose it | narrowed: rows 6 and 7 gain the sentence; a stated proof gap (per-filter limit monotonicity, then `budgeted_twins_sound`) | 22.7, 22.8 |
| G2 | **A cyclic `/Prev` chain opens through repair** under a small caller-set budget (behaviour, read on main: a limit error is not final, `Core/Open.lean:1687`) | open | **fixed**, with fixtures; `openBytes_cycle_final` stays a stated gap | 22.3 |
| G3 | The text users search and copy is not tied to the page text; `/ActualText` replaces it | open; no user-facing document mentions `/ActualText` | narrowed: `/ActualText` and "annotations on" disclosed; a stated gap | 22.8 |
| G4 | Nothing forces the app to work (open, save, decode liveness) | open | narrowed: a stated gap | 22.8 |
| G5 | Decision flags no spec reaches: Save's `confirmed` and disk-changed check; `safepdf_marks_create` has no strict option | partly: `fs_ops_user_justified` (Phase 17) covers the Tk write grants | narrowed: the documents say the marks API opens with repair allowed and that Save refuses a repaired document | 22.8 |
| G6 | A save keeps the page tree; a crafted `/Annots` entry can make an edit supersede another dictionary (**read on main**: `markOf` and `supOk` test neither `/Type` nor what else names the object; only `Save.build`'s strict reopen stops the catalog case, nothing stops `/Info` or a `/Popup` target) | open | **fixed**, with fixtures, and its limit stated (one object can be given two roles); `save_keeps_pages` stays a stated gap | 22.2 |
| G7 | One meaning per file beyond lookups | open | narrowed: a stated gap (`mergeChain_keys_iff`, `openBytes_section`) | 22.8 |
| G8 | Excess is an error, never a truncation | open; every over-limit branch does return the error | narrowed: "tested, not proved"; a stated gap (`decodeStream_limit_mono`) | 22.8 |
| G9 | The object reader on real files | open; **#40** records it as a proof gap | narrowed (#40) | 22.1 |
| G10 | The content runner's own work (`gs`, `Do`, `Tf`, colour spaces, `BDC`) | open; **#40** records it as a proof gap | narrowed (#40) | 22.1 |
| G11 | Page orientation | open; `Geom.toScreen_corner_r0`…`r270` exist, unlisted | **listed**: a new row for the four corner lemmas | 22.7 |
| G12 | The shown link address is the address | open; true by code and a `#guard`, not by theorem | narrowed: a stated gap; viewer.md says "by the code, not a theorem" | 22.8 |
| G13 | Search and extraction completeness | open | narrowed: rows 50–52 say soundness only; a stated gap | 22.7, 22.8 |
| G14 | Outline items repeat | open | narrowed: a stated gap; "cycle-safe" removed | 22.8, 22.9 |
| G15 | Undo and redo at the handler | partly: `History.redo_undo` exists, unlisted | **listed** (`History.redo_undo`); the handler law is a stated gap | 22.7, 22.8 |
| G16 | The Flate work bound cannot see the real decoder | open | narrowed: the row says so; a stated gap | 22.7, 22.8 |

## 4. Other findings

| # | Finding | Now | Closes as | Task |
|---|---|---|---|---|
| D1 | safety.md drift: `:41` (`Error.cycle` pinned only for the unbudgeted readers), `:49` (round trip cited as the parser equivalence), item 0a under "Fix the boundary gaps first" (stale: the capped read and the true strict mode exist), `:371` (512 MiB, the code says 192); api.md:106, :125 (renderer link) | safety.md's C4 gap item is fixed on main; **#40** fixes `:41`, `:49` and api.md; the other two are open | narrowed | 22.1, 22.8 |
| D2 | Outline and link URIs with the same non-ASCII bytes are shown differently (read on main: `%E9` in a link, `%C3%A9` in the worker's outline, `%E9` in the in-process outline) | open | **fixed** | 22.5 |
| D3 | With annotations on, a page font skipped past `maxFormFonts` may make re-extraction differ | plausible, not shown; no theorem claims the equality | nothing to change; noted with the text gap | 22.8 |
| D4 | The viewer's second pool (`photoPool`) was not judged | same type, so the invariant holds; ceiling preservation is unstated for `admitPhoto` | narrowed with row 40 | 22.7 |
| D5 | Certification scope: four rows sit in lib `SafePdfApp`, outside `veriapps-build.toml`'s `modules = ["SafePdf"]` | open; a question for the human (ledger Blocked) | as answered | 22.11 |
| D6 | `uriText_ascii` (row 15) reads as a promise about what the viewers show | open | narrowed: "in the text `uriText` returns" | 22.7 |
| D7 | The S5 row of safety.md says "even JPEG is pure Lean in `Quarantine/`, held to core hygiene rules", which is not true of the JPEG 2000 decoder's body; README:190 calls `SafePdf.Api` pure although `Api.openFile` is `IO` | open | narrowed | 22.8 |
| N1 | Reverse-Lamport row notes still open: rows 6–7 lack the bridge sentence; `findAll_sound` (52) says the viewer hands it the page text, it hands a normalised copy; `Pool.used_le_ceiling` (40) says "the viewer's" but is the Tk viewer's; `parseObj_ok_iff` (44) does not name `parse_eq_ok_iff`; row 47 omits that the public open also checks the page tree; README:91 "a deleted note's text remains recoverable" is wider than row 24 | open | narrowed | 22.7, 22.8 |
| N2 | Reverse-Lamport row notes already carried by main's rows: 4 (step counter), 9 (winner as premise), 22 ("opens again"), 36 (image codecs), 39 (free entries), 45 (canonical form), 47 (conditions); the leaf theorems that were only source-checked are covered by the axiom audit by rule (18.3) | **on main** | — | — |
