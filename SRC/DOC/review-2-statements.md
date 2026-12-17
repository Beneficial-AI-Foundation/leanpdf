# Lean statements proposed by the spec review of 507d955

> **Phase 23 name history.** This record uses the original names SafePDF, `safe-pdf` and `SafePdf*` for today’s LeanPDF, `leanpdf` and `LeanPdf*`.

> **Reading this historical record after Phase 19.** Paths and theorem names below
> refer to the reviewed tree. `docs/` is now `SRC/DOC/`. Under `SRC/LEAN/`, find
> `SafePdf/` in `CODE/`, the former `SafePdf/Spec/` in `PROOFS/SafePdfProof/Spec/`
> and its reference models in `SPECS/MODELS/`. Lean tests and tools moved to
> `SRC/LEAN/TEST/Tests/` and `SRC/LEAN/TOOLS/`. Other `Tests/` and `scripts/` files
> moved to `SRC/TEST/` and `SRC/TOOLS/`. The names `c4`, `c7` and `c7Update` became
> `repair_agrees_with_strict`, `save_appends_only` and `save_edits_appends_only`.
> The primary spec `loadChain_reads_bounded` replaced the `loadChain_terminates` marker.
> See the [current guarantees](../../specs.csv), [proof gaps](safety.md) and
> [certificate module list](release.md#what-the-certificates-module-list-names).

The statements the spec review (2026-12-10) proposes, kept on file. **Phase 22 proves none of
them** (the human's choice of 2026-12-14: wording, plus two behaviour fixes): each is what
would close one of the stated proof gaps in [safety.md](safety.md), and
[review-2-response.md](review-2-response.md) says which finding it answers.

* The reviewer wrote them in a scratch namespace `SafePdf.Review` against commit `507d955`;
  `Core/`, `Spec/` and `Api.lean` have not changed between that commit and main at `1f4a2eb`.
* "Proved" means the reviewer reports a proof with the three standard axioms. **The proofs are
  not in this repository.**
* Indentation was flattened by the document export: re-indent before use.
* Names ending in `'` are the reviewer's replacements for an existing theorem; the "Name"
  line gives a name without the prime.

## `save_c7` (with `C7U'`)

Name: `save_c7`.
Review status: proved. Kills the page-shift and catalog-wiped writers. It trusts the plan computation `Save.edits`.

```lean
namespace SafePdf.Review
open SafePdf.Core SafePdf.Core.Write.Incremental SafePdf.Spec.Write
open SafePdf.Spec.Unambiguous (resolveEntry)
open SafePdf.Core.Xref.Chain (loadChain)

/-- `c7Update`'s conclusion plus (a) each planned page is the page at its index, (b) the
update writes only the edited pages, the requested supersessions and new numbers, (c) each
rewritten page keeps every key but `/Annots`. -/
def C7U' (limits : Limits) (doc : Doc.Doc) (edits : Edits) (sups : List Supersede)
 (aux : List AuxStream) (ivSeed out : ByteArray) : Prop :=
 (∃ u, out = doc.file.bytes ++ u) ∧
 ∃ p revs sec' tr' off' d',
 planUpdate limits doc edits sups aux ivSeed = .ok p ∧
 loadChain limits out = .ok ((sec', tr', off') :: revs) ∧
 loadChain limits doc.file.bytes = .ok revs ∧
 tr'.prev? = some p.start ∧ Xref.findStartxref doc.file.bytes = .ok p.start ∧
 sec'.entries.map Prod.fst = p.keys ∧
 (∀ n, n ∉ p.keys → resolveEntry limits out n = resolveEntry limits doc.file.bytes n) ∧
 Open.openFile limits out = .ok d' ∧ d'.repaired = false ∧
 p.pages.map (fun pp => (pp.index, pp.removed, pp.annots.map Prod.snd)) =
 edits.map (fun e => (e.index, refObjs e.remove, e.add)) ∧
 (∀ pp ∈ p.pages,
 annotsOf doc.file limits pp.num pp.gen = .ok pp.old ∧
 (∀ r ∈ pp.removed, r ∈ pp.old) ∧
 annotsOf d' limits pp.num pp.gen =
 .ok (pp.old.filter (fun o => decide (o ∉ pp.removed)) ++ pp.refs) ∧
 (∀ a ∈ pp.annots, d'.getObject limits a.1 0 = .ok (.obj (.dict a.2)) ∧
 doc.file.trailer.size ≤ a.1) ∧
 (∃ pg, doc.pages[pp.index]? = some pg ∧ pg.num = pp.num ∧ pg.gen = pp.gen) ∧
 (∃ od nd, doc.file.getObject limits pp.num pp.gen = .ok (.obj (.dict od)) ∧
 d'.getObject limits pp.num pp.gen = .ok (.obj (.dict nd)) ∧
 ∀ k, k ≠ nameAnnots → Dict.lookup nd k = Dict.lookup od k)) ∧
 (∀ s ∈ sups,
 (∃ od, doc.file.getObject limits s.1 s.2.1 = .ok (.obj (.dict od))) ∧
 d'.getObject limits s.1 s.2.1 = .ok (.obj (.dict s.2.2))) ∧
 (∀ m ∈ p.keys,
 (∃ pp ∈ p.pages, m = pp.num) ∨ m ∈ sups.map Prod.fst ∨ doc.file.trailer.size ≤ m)

/-- **S10 and S12 at the Save entry point** (`Save.build`). -/
def save_c7 : Prop :=
 ∀ {limits : Limits} {doc : Doc.Doc} {store : Shell.App.Marks.Store} {date : String}
 {ivSeed out : ByteArray} {got : List Shell.App.Marks.Mark} {n : Nat},
 Shell.App.Save.build limits doc store date ivSeed = .ok (out, got, n) →
 (∃ d, Api.openBytes out { limits, allowRepair := false } = .ok d) ∧
 ∃ plan, Shell.App.Save.edits doc (Shell.App.Save.scan doc limits) store date = .ok plan ∧
 ((plan.isEmpty = true ∧ out = doc.file.bytes) ∨
 (plan.isEmpty = false ∧
 ∃ pes sups aux, Write.Annots.buildEdits doc plan.edits = .ok (pes, sups, aux) ∧
 writeUpdate limits doc pes sups aux ivSeed = .ok out ∧
 C7U' limits doc pes sups aux ivSeed out))
end SafePdf.Review
```

## `save_value`

Name: `save_value`.
Review status: proved, with the proviso `Open.openFile limits doc.file.bytes = .ok doc.file` left as a hypothesis.

```lean
namespace SafePdf.Review
open SafePdf.Core SafePdf.Core.Write.Incremental

/-- **S11 at the Save entry point**; `hd0` is the row's "the original file opened cleanly". -/
def save_value : Prop :=
 ∀ {limits : Limits} {doc : Doc.Doc} {store : Shell.App.Marks.Store} {date : String}
 {ivSeed out : ByteArray} {got : List Shell.App.Marks.Mark} {n : Nat},
 Shell.App.Save.build limits doc store date ivSeed = .ok (out, got, n) →
 Open.openFile limits doc.file.bytes = .ok doc.file →
 out = doc.file.bytes ∨
 ∃ pes sups aux p d', writeUpdate limits doc pes sups aux ivSeed = .ok out ∧
 planUpdate limits doc pes sups aux ivSeed = .ok p ∧
 Open.openFile limits out = .ok d' ∧ d'.crypt = doc.file.crypt ∧
 ∀ n, n ∉ p.keys → ∀ g v, doc.file.getObject limits n g = .ok v →
 d'.getObject limits n g = .ok v
end SafePdf.Review
```

## `route_overwrite_silent`

Name: `route_overwrite_silent`.
Review status: proved by case split.

```lean
namespace SafePdf.Review
open SafePdf.Shell.App.Save

/-- Save writes into the opened file without asking only when this session has the user's
agreement or already wrote that file (`confirmed`). -/
theorem route_overwrite_silent (dirty library inMemory confirmed : Bool) :
 route dirty library inMemory confirmed = .overwrite false ↔
 dirty = true ∧ library = false ∧ inMemory = false ∧ confirmed = true := by
 cases dirty <;> cases library <;> cases inMemory <;> cases confirmed <;> simp [route]
end SafePdf.Review
```

## `mergeChain_keys_iff`, `openBytes_section`

Name: as written.
Review status: both proved, no bridge needed.

```lean
namespace SafePdf.Review
open SafePdf.Core.Xref SafePdf.Core.Xref.Chain

/-- Merge completeness: a number is in the merged section iff some revision lists it. -/
def mergeChain_keys_iff : Prop :=
 ∀ (revs : List Revision) (n : Nat),
 n ∈ (mergeChain revs).entries.map Prod.fst ↔ ∃ r ∈ revs, n ∈ r.1.entries.map Prod.fst

/-- A document opened with `repaired = false` has the merge of the file's chain as its section. -/
def openBytes_section : Prop :=
 ∀ {bytes : ByteArray} {o : Api.OpenOptions} {d : Api.Document},
 Api.openBytes bytes o = .ok d → d.repaired = false →
 ∃ revs, (loadChainB o.limits (SafePdf.Core.Filter.Budget.init o.limits) bytes).1 = .ok revs ∧
 d.parsed.doc.xref = mergeChain revs
end SafePdf.Review
```

## strict open = strict-only open

Name: `openBytesStrictOnly` (definition), `openBytes_strictOnly` (theorem).
Review status: proved. Kills a strict mode that repairs and relabels, and one that repairs and then rejects.

```lean
namespace SafePdf.Review
open SafePdf.Core

/-- The strict-only session open: `strictOpenB` from the full budget (no repair code). -/
def strictSession (limits : Limits) (bytes : ByteArray) : Except SafePdf.Error Open.Session :=
 match Open.strictOpenB limits (Filter.Budget.init limits) bytes with
 | (.ok d, b, c) => .ok ⟨d, b, c⟩
 | (.error e, _, _) => .error e

/-- `openBytes` written with the strict path only; nothing here mentions the repair path. -/
def openBytesStrictOnly (bytes : ByteArray) (o : Api.OpenOptions) :
 Except Api.Error Api.Document :=
 if bytes.size > o.limits.maxInputBytes then .error (.pdf (.limitExceeded .inputBytes))
 else
 match Parse.findHeader bytes with
 | none => .error (.pdf (.malformed 0 "missing %PDF header"))
 | some off =>
 match strictSession o.limits bytes with
 | .error e => .error (if e.isFinal then .pdf e else .repairRefused e)
 | .ok s =>
 match s.doc.trailer.root? with
 | none => .error (.pdf (.malformed 0 "trailer has no /Root"))
 | some root =>
 let d : SafePdf.Document :=
 { headerOffset := off
 version := Parse.readVersion bytes (off + Parse.headerMagic.length)
 byteLength := bytes.size
 doc := s.doc
 root
 session := s
 session_doc := rfl }
 match (Doc.ofSession d.session o.limits).1 with
 | .error e => .error (.pdf e)
 | .ok doc => .ok ⟨o.limits, d, doc⟩

/-- **S08 on `Api.openBytes`**: strict mode is exactly the strict-only open, and the parse log
records zero repair attempts. -/
def openBytes_strict_no_repair' : Prop :=
 ∀ {bytes : ByteArray} {o : Api.OpenOptions}, o.allowRepair = false →
 Api.openBytes bytes o = openBytesStrictOnly bytes o ∧
 (SafePdf.parseLogged o.limits bytes o.allowRepair).2.attempts = 0
end SafePdf.Review
```

## `openBytes_strict` with the strict path's document

Name: `openBytes_strict_doc`.
Review status: proved.

```lean
namespace SafePdf.Review
open SafePdf.Core SafePdf.Core.Open

/-- **S07** with the strict path's document conjoined. -/
def openBytes_strict' : Prop :=
 ∀ {bytes : ByteArray} {o : Api.OpenOptions} {d : Api.Document},
 o.allowRepair = false → Api.openBytes bytes o = .ok d →
 d.repaired = false ∧
 (strictOpenB o.limits (Filter.Budget.init o.limits) bytes).1 = .ok d.parsed.doc
end SafePdf.Review
```

## `loadChain_terminates` with the counted bound

Name: `loadChain_calls_le`.
Review status: proved from `loadChainCounted_calls_le` (`Spec/XrefTerm.lean`).

```lean
namespace SafePdf.Review
open SafePdf.Core.Xref.Chain

/-- **S01**: the chain reader is its counted twin, which makes at most
`min bytes.size maxRevisions` section parses. -/
theorem loadChain_terminates' (limits : Limits) (bytes : ByteArray) :
 loadChain limits bytes = (loadChainCounted limits bytes).1 ∧
 (loadChainCounted limits bytes).2 ≤ bytes.size ∧
 (loadChainCounted limits bytes).2 ≤ limits.maxRevisions :=
 ⟨rfl, SafePdf.Spec.XrefTerm.loadChainCounted_calls_le limits bytes⟩
end SafePdf.Review
```

## `decodeStream_limit_mono`

Name: `decodeStream_limit_mono`, and a twin for `decodeStreamB`.
Review status: **not proved, truth not established**. Reading the decoders on main: every over-limit branch returns the limit error, so it looks true.

```lean
namespace SafePdf.Review
open SafePdf.Core.Filter

/-- A larger per-stream limit never changes a successful decode (excess is an error, never a
truncation). -/
def decodeStream_limit_mono : Prop :=
 ∀ {limits : Limits} {m : Nat} {d : Dict} {raw : ByteArray} {strict : Bool} {r : Decoded},
 limits.maxDecodedStreamBytes ≤ m → decodeStream limits d raw strict = .ok r →
 decodeStream { limits with maxDecodedStreamBytes := m } d raw strict = .ok r
end SafePdf.Review
```

## `budgeted_twins_sound`

Name: `fetchB_sound`, `loadChainB_agree`, `walkB_sound`, `ofSession_sound`, assembled as `budgeted_twins_sound`.
Review status: **not proved; the reviewer suspects one conjunct may be false** if a budget-limited `/Length` or object-stream resolution can succeed with a different body.

```lean
namespace SafePdf.Review
open SafePdf.Core SafePdf.Core.Doc SafePdf.Core.Xref SafePdf.Core.Xref.Chain
open SafePdf.Core.Open (OpenDoc Session)

/-- **Budgeted twins are sound**: whatever budget is left, a budgeted fetch (with an exact
cache), chain load or page-tree step that succeeds returns what the reference function returns. -/
def budgeted_twins_sound : Prop :=
 (∀ {d : OpenDoc} {limits : Limits} {bc : BC} {n g : Nat} {b : IndirectBody},
 Exact d limits bc → (fetchB d limits bc n g).1 = .ok b → d.getObject limits n g = .ok b) ∧
 (∀ {limits : Limits} {budget : Filter.Budget} {bytes : ByteArray} {revs : List Revision},
 (loadChainB limits budget bytes).1 = .ok revs → loadChain limits bytes = .ok revs) ∧
 (∀ {s : Session} {limits : Limits} {doc : Doc},
 (ofSession s limits).1 = .ok doc → ofOpen limits s.doc = .ok doc)
end SafePdf.Review
```

## `openBytes_cycle_final`

Name: `openBytes_cycle_final`.
Review status: **false at the reviewed commit and on main**; ledger 22.3 changes the code, after which it may hold.

```lean
namespace SafePdf.Review
open SafePdf.Core.Xref

/-- **A `/Prev` cycle is final**: a file whose chain reader reports a cycle does not open,
whatever the limits and the repair switch. False at this commit. -/
def openBytes_cycle_final : Prop :=
 ∀ {bytes : ByteArray} {o : Api.OpenOptions} {e : Error},
 Chain.loadChain o.limits bytes = .error e → e.isCycle = true →
 ∃ err, Api.openBytes bytes o = .error err
end SafePdf.Review
```

## `openBytes_lookup_newest`

Name: `openBytes_lookup_newest`.
Review status: proved except for the bridge `loadChainB_sound`.

```lean
namespace SafePdf.Review
open SafePdf.Core SafePdf.Core.Xref SafePdf.Core.Xref.Chain

/-- **S05 on the app's open**: a successful lookup in a document opened without repair returns
the entry of the newest revision that lists the number, and some revision lists it. -/
def openBytes_lookup_newest : Prop :=
 ∀ {bytes : ByteArray} {o : Api.OpenOptions} {d : Api.Document} {n : Nat} {e : XrefEntry}
 {revs : List Revision},
 Api.openBytes bytes o = .ok d → d.repaired = false →
 d.parsed.doc.lookup n = some e → loadChain o.limits bytes = .ok revs →
 ∃ i, ∃ hi : i < revs.length, (n, e) ∈ revs[i].1.entries ∧
 ∀ j, ∀ hj : j < i, n ∉ (revs[j]'(Nat.lt_trans hj hi)).1.entries.map Prod.fst
end SafePdf.Review
```

## `openBytes_cycle_error`, `walk_shared_error_app`

Name: as written.
Review status: each proved from the existing `ofOpen_cycle_error` / `walk_shared_error` except for one bridge (`ofSession_sound`, `walkB_sound`).

```lean
namespace SafePdf.Review
open SafePdf.Core SafePdf.Core.Doc SafePdf.Spec.PageTree

/-- **S03 on the open entry point**: a `/Kids` back-edge makes the page-tree step every open
path runs (`ofSession`) fail, and `Api.openBytes` fail. -/
def openBytes_cycle_error : Prop :=
 ∀ {bytes : ByteArray} {o : Api.OpenOptions} {p : SafePdf.Document}
 {rn rg pn pg : Nat} {cat : Dict} {ys : List (Nat × Nat)} {y : Nat × Nat},
 (SafePdf.parseLogged o.limits bytes o.allowRepair).1 = .ok p →
 p.doc.trailer.root? = some (rn, rg) →
 p.doc.getObject o.limits rn rg = .ok (.obj (.dict cat)) →
 Dict.get? cat (Name.ofString "Pages") = some (.ref pn pg) →
 KidPath p.doc o.limits (pn, pg) ys →
 Kid p.doc o.limits (((pn, pg) :: ys).getLast (List.cons_ne_nil _ _)) y →
 y.1 ∈ ((pn, pg) :: ys).map Prod.fst →
 (∃ e, (ofSession p.session o.limits).1 = .error e) ∧ ∃ e, Api.openBytes bytes o = .error e

/-- **S04 on the walker the app runs**: the reference walk reports the cycle, and the budgeted
walk `walkB` (which `ofSession` runs) does not succeed, whatever budget is left. -/
def walk_shared_error_app : Prop :=
 ∀ {d : Open.OpenDoc} {limits : Limits} {n g : Nat} {bc : BC}
 {anc1 anc2 : List ((Nat × Nat) × Attrs)} {x : Nat × Nat},
 Exact d limits bc → WellFormedTree d limits (n, g) →
 Descends d limits (n, g) anc1 x → Descends d limits (n, g) anc2 x → anc1 ≠ anc2 →
 Live d limits x →
 (∃ o m, walk d limits n g = .error (.cycle o m)) ∧ ∃ e, (walkB d limits n g bc).1 = .error e
end SafePdf.Review
```

## `decodeStream_size_le` for both decoders

Name: `decode_size_le`.
Review status: proved from two existing theorems.

```lean
namespace SafePdf.Review
open SafePdf.Core.Filter

/-- **S13 for both decoders the app uses**. -/
theorem decodeStream_size_le' {limits : Limits} {d : Dict} {raw : ByteArray} {strict : Bool}
 {r : Decoded} {budget : Budget} :
 (decodeStream limits d raw strict = .ok r → r.bytes.size ≤ limits.maxDecodedStreamBytes) ∧
 ((decodeStreamB limits budget d raw strict).1 = .ok r →
 r.bytes.size ≤ limits.maxDecodedStreamBytes) :=
 ⟨decodeStream_size_le, decodeStreamB_size_le⟩
end SafePdf.Review
```

## `flateDecodeW_steps_le` with the bridge conjoined

Name: `flateDecode_work_le`.
Review status: proved; the proof is given.

```lean
namespace SafePdf.Spec.FlateWork
open SafePdf.Core.Filter.Flate

/-- **S14** with the bridge to the real decoder conjoined. -/
theorem flateDecodeW_steps_le' (limits : Limits) (input : ByteArray) (checkAdler : Bool) :
 (∀ cap, (flateDecodeW limits input checkAdler).1 = flateDecode limits input checkAdler cap) ∧
 (flateDecodeW limits input checkAdler).2 ≤
 3360 * input.size + 3 * limits.maxDecodedStreamBytes + 12163 :=
 ⟨fun cap => by rw [flateDecode_cap]; exact flateDecodeW_fst limits input checkAdler, by
 have h1 := (zlibDecodeOutW_snd limits.maxDecodedStreamBytes input checkAdler).1
 have h2 := inflateAtW_steps_le limits.maxDecodedStreamBytes input 16
 simp only [flateDecodeW]
 omega⟩
end SafePdf.Spec.FlateWork
```

## round trips on the conversions the viewers call

Name: `toPage_toScreen_viewers`, `toScreen_toPage_viewers`.
Review status: proved from the existing `Api` and `Geom` theorems.

```lean
namespace SafePdf.Review
open SafePdf.Core SafePdf.Core.Raster

/-- **S27 and S28 on the conversions the viewers call** (`Geom.toScreen`/`Geom.toPage`, which
the Tk viewer and `FfiView` use), conjoined with the `Api` statements. -/
theorem toPage_toScreen' (info : Api.PageInfo) {zoom : Rat} (hz : 0 < zoom) (rot : Api.Rotation)
 (p : Api.Pt) :
 Api.toPage info zoom rot (Api.toScreen info zoom rot p) = p ∧
 ∀ (r : Doc.Rotation) (bx : Geom.Box) (q : Geom.Pt),
 Geom.toPage zoom r bx (Geom.toScreen zoom r bx q) = q :=
 ⟨Api.toPage_toScreen info hz rot p, fun r bx q => Geom.toPage_toScreen hz r bx q⟩

theorem toScreen_toPage' (info : Api.PageInfo) {zoom : Rat} (hz : 0 < zoom) (rot : Api.Rotation)
 (q : Api.Pt) :
 Api.toScreen info zoom rot (Api.toPage info zoom rot q) = q ∧
 ∀ (r : Doc.Rotation) (bx : Geom.Box) (q' : Geom.Pt),
 Geom.toScreen zoom r bx (Geom.toPage zoom r bx q') = q' :=
 ⟨Api.toScreen_toPage info hz rot q, fun r bx q' => Geom.toScreen_toPage hz r bx q'⟩
end SafePdf.Review
```

## `lexAll_eq` with `next_eq`

Name: none needed: `SafePdf.Spec.LexEquiv.next_eq` already states the lexer at every position, and the row names it (PR #40's choice).
Kept here for reference.

```lean
namespace SafePdf.Spec.LexEquiv

/-- **S18**: whole-input lexing, and the lexer the app calls (`Core.Lex.next`) at every
position. -/
theorem lexAll_eq' (bytes : ByteArray) :
 Core.Lex.lexAll bytes = Spec.Lex.lexAll bytes.data.toList ∧
 ∀ pos, Core.Lex.next bytes pos =
 match Spec.Lex.next (bytes.data.toList.drop pos) with
 | .ok none => .ok none
 | .ok (some (t, rest)) => .ok (some (t, bytes.size - rest.length))
 | .error e => .error { e with offset := e.offset + pos } :=
 ⟨lexAll_eq bytes, next_eq bytes⟩
end SafePdf.Spec.LexEquiv
```

## `step_iff_exec` on the runner

Name: `runnerKws` (definition), `stepR_exec`.
Review status: proved (not in this repository). An earlier review's bridge was judged partial in PR #40's log; this one states the items too.

```lean
namespace SafePdf.Review
open SafePdf.Core SafePdf.Core.Content SafePdf.Spec.Content SafePdf.Core.Content.Run

/-- Operators the content runner handles itself: `Do gs Tf CS cs SC SCN sc scn BDC`. -/
def runnerKws : List (List UInt8) :=
 [[68, 111], [103, 115], [84, 102], [67, 83], [99, 115], [83, 67], [83, 67, 78], [115, 99],
 [115, 99, 110], [66, 68, 67]]

/-- **S21**: the formal rule holds of `exec`, and the runner the app executes runs every other
operator through `exec`, below the per-page operator cap. -/
def step_iff_exec_runner : Prop :=
 (∀ cfg m op m' is, Step cfg m op m' is ↔
 (Interp.exec cfg m op).1 = m' ∧ (Interp.exec cfg m op).2.1 = is) ∧
 (∀ {σ ω : Type} (env : Env σ ω) inner fr (st : St σ ω) (op : Op), op.op ∉ runnerKws →
 st.ops < env.cfg.limits.maxOpsPerPage →
 ∃ m' is, Step env.cfg st.m op m' is ∧
 { (stepR env inner fr st op).m with oc := st.m.oc } = m' ∧
 ∃ s', (stepR env inner fr st op).items.toList = st.items.toList ++
 (annotAll env.src fr st.m.patFill st.m.patStroke s'
 (ocKeep st.m.oc (stepR env inner fr st op).m.oc is)).1)
end SafePdf.Review
```

## `parseObj_of_prefix`, `parseObject_print_end`

Name: as written.
Review status: both proved.

```lean
namespace SafePdf.Review
open SafePdf.Spec.ObjEquiv SafePdf.Spec.PrefixStable SafePdf.Core.Print

/-- The object reader agrees with the grammar on a prefix that lexes, whatever follows. -/
def parseObj_of_prefix : Prop :=
 ∀ {fuel : Nat} {bytes : ByteArray} {pos q : Nat} {ps : List (Token × Nat)} {o : PdfObject}
 {r : Nat}, q ≤ bytes.size → LexFrom (bytes.extract 0 q) pos ps →
 (∃ pre rs, ps = pre ++ rs ∧
 Spec.Object.parse fuel (ps.map Prod.fst) = .ok (o, rs.map Prod.fst) ∧
 r = endAfter pos pre) →
 Follow (bytes.extract 0 q) r →
 Core.ObjParse.parseObj fuel bytes pos = .ok (o, r)

/-- The printed object reads back and the reader stops at the end of the printed bytes. -/
def parseObject_print_end : Prop :=
 ∀ (limits : Limits) (o : PdfObject), o.Canonical → RefsInRange o →
 o.depth ≤ limits.maxObjectDepth →
 Core.ObjParse.parseObject limits (print o) 0 = .ok (o, (print o).size)
end SafePdf.Review
```

## `toScreen_renderer`, `renderDocPage_size`

Name: as written.
Review status: proved. PR #40's log objects that an existential display list makes a render conjunct near-vacuous; the last conjunct (every display list is painted through `viewMatrix` at `Clip.pageSize`) is the one with content.

```lean
namespace SafePdf.Review
open SafePdf.Core SafePdf.Core.Raster

/-- **S29 from the API and the worker's render**: `toScreen` of `pageInfo d i` is the view
matrix `V`; `Api.renderPage d i` and the worker's `renderDocPage` (any budget, config,
substitute fonts, layers) both return the core renderer on that page; and the core renderer
paints every display list through exactly `V`, at the page's capped screen size. -/
def toScreen_renderer : Prop :=
 ∀ {d : Api.Document} {i : Nat} {info : Api.PageInfo}, Api.pageInfo d i = .ok info →
 ∀ (zoom : Rat) (rot : Api.Rotation),
 (∀ q, Api.toScreen info zoom rot q =
 (Geom.viewMatrix zoom (Geom.rotAdd info.rotation rot) info.cropBox).apply q) ∧
 ∃ p, d.page i = .ok p ∧
 (∀ {oc : Option Doc.OptionalContent.State} {img : Api.Image},
 Api.renderPage d i zoom rot oc = .ok img →
 ∃ pf items cfg stroke, img = Glyph.renderPage p zoom rot pf items cfg stroke) ∧
 (∀ {budget : Filter.Budget} {cfg : Fill.Config} {subst : Subst.SubstFonts}
 {oc : Option Doc.OptionalContent.State} {img : Clip.Image},
 (Glyph.renderDocPage d.limits d.doc p zoom rot budget cfg subst oc).1 = .ok img →
 ∃ pf items stroke, img = Glyph.renderPage p zoom rot pf items cfg stroke) ∧
 ∀ pf items cfg stroke,
 Glyph.renderPage p zoom rot pf items cfg stroke =
 ⟨(Clip.pageSize cfg.maxPageSide zoom (Geom.rotAdd info.rotation rot) info.cropBox).1,
 (Clip.pageSize cfg.maxPageSide zoom (Geom.rotAdd info.rotation rot) info.cropBox).2,
 (Glyph.renderItems cfg
 (Geom.viewMatrix zoom (Geom.rotAdd info.rotation rot) info.cropBox)
 (Clip.pageSize cfg.maxPageSide zoom (Geom.rotAdd info.rotation rot) info.cropBox).1
 (Clip.pageSize cfg.maxPageSide zoom (Geom.rotAdd info.rotation rot) info.cropBox).2
 pf items stroke).rs.buf⟩

/-- **S30 at the render the viewers run** (the worker's and the macOS FFI's `renderDocPage`). -/
def renderDocPage_size : Prop :=
 ∀ {limits : Limits} {doc : Doc.Doc} {page : Doc.Page} {zoom : Rat} {rot : Doc.Rotation}
 {budget : Filter.Budget} {cfg : Fill.Config} {subst : Subst.SubstFonts}
 {oc : Option Doc.OptionalContent.State} {img : Clip.Image},
 (Glyph.renderDocPage limits doc page zoom rot budget cfg subst oc).1 = .ok img →
 img.data.size = 4 * img.w * img.h
end SafePdf.Review
```

## `pageTextCore_glyphs`, `pageText_glyphs_page`

Name: as written.
Review status: both proved.

```lean
namespace SafePdf.Review
open SafePdf.Core

/-- **S23 on the function the worker's text request and bib-lean run** (`Api.pageTextCore`;
the worker's `pageTextB` equals it from the request budget, `pageTextB_init`). -/
theorem pageTextCore_glyphs {d : Api.Document} {i : Nat} {o : Api.TextOptions}
 {pt : Text.PageText} (ho : o.withAnnots = false) (h : Api.pageTextCore d i o = .ok pt) :
 pt.glyphs = Text.extractItems pt.fonts pt.items.toList := by
 have h' : Api.pageText d i o = .ok (Api.PageText.ofCore o.layout pt) := by
 simp [Api.pageText, h, Except.map]
 exact Api.pageText_glyphs ho h'

/-- Optional, for the docstring's claim: the returned display list is the content runner's
output on page `i`'s own decoded content, under the fonts loaded from its resources. -/
def pageText_glyphs_page : Prop :=
 ∀ {d : Api.Document} {i : Nat} {o : Api.TextOptions} {t : Api.PageText},
 o.withAnnots = false → Api.pageText d i o = .ok t →
 ∃ p parts b ocs b', d.page i = .ok p ∧
 d.doc.decodeContentsB d.limits (Filter.Budget.init d.limits) p = (.ok parts, b) ∧
 Text.ocStateFor d.limits d.doc b o.oc = (ocs, b') ∧
 t.core.fonts = (Text.loadFonts d.limits (Text.docSource d.limits d.doc) b'
 (p.resources.getD [])).1 ∧
 t.core.items = (Content.runBytes
 (Text.textEnv d.limits (Text.docSource d.limits d.doc) t.core.fonts ocs)
 (p.resources.getD []) (Text.joinParts parts)
 (Text.loadFonts d.limits (Text.docSource d.limits d.doc) b' (p.resources.getD [])).2
 ()).items ∧
 t.core.glyphs = Text.extractItems t.core.fonts t.core.items.toList
end SafePdf.Review
```

## `pageText_text_of_glyphs`, `pageText_glyphs_annots`, `normChars_chars`, `mem_findAll`

Name: as written.
Review status: all four proved. Still missing after them: a statement tying the `pageIndex` cells to these glyphs.

```lean
namespace SafePdf.Review
open SafePdf.Core SafePdf.Shell.App.Select

/-- Without `/ActualText` marks, the page text is laid out from a sublist of the glyphs. -/
def pageText_text_of_glyphs : Prop :=
 ∀ {d : Api.Document} {i : Nat} {o : Api.TextOptions} {t : Api.PageText},
 o.withAnnots = false → Api.pageText d i o = .ok t →
 t.core.items.toList.all (fun it => !Text.isActualMark it) = true →
 t.core.shown.Sublist t.core.glyphs ∧
 ∃ o' : Text.Options, (t.core.lines, t.core.text) = Text.layout o' t.core.shown ∧
 t.text = t.core.text

/-- With annotations on: the page's own extraction, then the annotations'. -/
def pageText_glyphs_annots : Prop :=
 ∀ {d : Api.Document} {i : Nat} {o : Api.TextOptions} {t : Api.PageText},
 o.withAnnots = true → Api.pageText d i o = .ok t →
 ∃ (pt : Text.PageText) (ap : Annot.AnnotPage),
 t.core.items = pt.items ++ ap.items ∧ t.core.fonts = ap.fonts ∧
 pt.glyphs = Text.extractItems pt.fonts pt.items.toList ∧
 t.core.glyphs = pt.glyphs ++ Text.extractAux ap.fonts pt.items.size ap.items.toList

/-- The query normalisation of `normQuery`, before trimming. -/
def normStr (cs : List Char) : Array Char :=
 (cs.foldl (fun o ch => pushNorm o 0 ch) #[]).map (·.1)

/-- The search text is the normalised page text, in order. -/
def normChars_chars : Prop :=
 ∀ cs : Array Cell, (normChars cs).map (·.1) =
 normStr (cs.toList.flatMap fun c => c.sep.toList ++ c.text.toList)

/-- Hits are exactly the matches (sound and complete). -/
def mem_findAll : Prop :=
 ∀ {hay : Array (Char × Nat)} {q : Array Char} {k : Nat},
 k ∈ findAll hay q ↔ 0 < q.size ∧ k + q.size ≤ hay.size ∧
 ∀ j, j < q.size → (hay[k + j]?).map Prod.fst = q[j]?
end SafePdf.Review
```

## `Pool.used_le_ceiling` with ceiling preservation

Name: `Pool.Reach`, `Pool.reach_ceiling`; a second instance for the photo pool with an `admitPhoto` constructor.
Review status: proved.

```lean
namespace SafePdf.Review
open SafePdf.Shell.App.Budget

/-- The pools the viewer's work-pool operations reach from `Pool.empty c0`. -/
inductive Reach (c0 : Nat) : Pool → Prop
 | init : Reach c0 (Pool.empty c0)
 | admit {p : Pool} {o : Op} {t : Ticket} {q : Pool} {k : Nat} :
 Reach c0 p → p.admit ceilings o = .reserved t q k → Reach c0 q
 | release {p : Pool} (t : Ticket) : Reach c0 p → Reach c0 (p.release t)

/-- **S17**: the structure invariant, and the configured ceiling is kept by every admission
and release from the viewer's initial pool. -/
def used_le_ceiling' : Prop :=
 (∀ p : Pool, p.used ≤ p.ceiling) ∧
 ∀ p : Pool, Reach ceilings.poolBytes p →
 p.ceiling = ceilings.poolBytes ∧ p.used ≤ ceilings.poolBytes
end SafePdf.Review
```

## `nums_spec`, `outline_items_nodup`, `extract_complete`, `toScreen_corners`, `uriText_printable_id`

Name: as written.
Review status: all five proved.

```lean
namespace SafePdf.Review
open SafePdf.Core SafePdf.Core.Content SafePdf.Core.Raster.Geom

/-- An operator's `n` numeric operands are its last `n` operands. -/
def nums_spec : Prop :=
 ∀ (n : Nat) (o : List PdfObject) (xs : List Fixed),
 Interp.nums n o = some xs ↔
 ∃ pre ys, o = pre ++ ys ∧ ys.length = n ∧ ys.mapM Interp.num? = some xs

/-- No object appears twice among the outline's items. -/
def outline_items_nodup : Prop :=
 ∀ (doc : Doc.Doc) (limits : Limits), ((Doc.Nav.outline doc limits).items.map (·.num)).Nodup

/-- Every glyph of every glyph run of a display list is extracted. -/
def extract_complete : Prop :=
 ∀ (fonts : Text.FontTable) (items : List DisplayItem) (i : Nat) (r : GlyphRun) (clip : Clip)
 (g : Text.Glyph), items[i]? = some (.glyphRun r clip) → g ∈ Text.runGlyphs fonts i r →
 g ∈ Text.extractItems fonts items

/-- The CropBox corner shown at the screen origin, for a combined rotation. -/
def originCorner : Doc.Rotation → Box → Pt
 | .r0, b => ⟨b.llx, b.ury⟩
 | .r90, b => ⟨b.llx, b.lly⟩
 | .r180, b => ⟨b.urx, b.lly⟩
 | .r270, b => ⟨b.urx, b.ury⟩

/-- The opposite CropBox corner, shown at the far image corner. -/
def farCorner : Doc.Rotation → Box → Pt
 | .r0, b => ⟨b.urx, b.lly⟩
 | .r90, b => ⟨b.urx, b.ury⟩
 | .r180, b => ⟨b.llx, b.ury⟩
 | .r270, b => ⟨b.llx, b.lly⟩

/-- The CropBox fills the image: its shown top-left corner is the origin, the opposite one
the far corner. -/
def toScreen_corners : Prop :=
 ∀ (info : Api.PageInfo) (zoom : Rat) (rot : Api.Rotation),
 Api.toScreen info zoom rot (originCorner (rotAdd info.rotation rot) info.cropBox) = ⟨0, 0⟩ ∧
 Api.toScreen info zoom rot (farCorner (rotAdd info.rotation rot) info.cropBox) =
 ⟨(screenSize zoom (rotAdd info.rotation rot) info.cropBox).1,
 (screenSize zoom (rotAdd info.rotation rot) info.cropBox).2⟩

/-- A link address of printable ASCII is shown exactly as written. -/
def uriText_printable_id : Prop :=
 ∀ (bs : List UInt8), (∀ b ∈ bs, 0x21 ≤ b.toNat ∧ b.toNat ≤ 0x7E) →
 (Shell.App.Links.uriText bs).toList = bs.map fun b => Char.ofNat b.toNat
end SafePdf.Review
```
