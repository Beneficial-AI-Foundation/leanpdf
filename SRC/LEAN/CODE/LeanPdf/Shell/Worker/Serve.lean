import LeanPdf.Api
import LeanPdf.Core.Raster.Region
import LeanPdf.Shell.Worker.Wire
import LeanPdf.Shell.Worker.TestHooks
import LeanPdf.Core.Annot
import LeanPdf.Shell.App.Select
import LeanPdf.Shell.App.Links
import LeanPdf.Shell.Views.Common
import LeanPdf.Shell.App.Save
import LeanPdf.Shell.Fonts.Missing
import LeanPdf.Shell.Effect.AllOps

/-!
# The document worker: request handling and loop (task 12.2a)

Plan.md §6 Phase 12, "Restricted, stoppable document worker": a separate process that holds
the open document and does the work on untrusted bytes (parsing, rendering, text extraction),
so that the GUI can stop it (kill) at any time and, in task 12.2b, run it in a sandbox.

* **Input is bytes, never a path.** The worker opens no document file: the client sends the
  document in a `Request.openDoc` frame (`LeanPdf.Api.openBytes`, strict mode available)
  or explicitly chooses strict user authentication with `Request.openDocUser`.
  A failed open clears the previous document and is answered with the sentence the shells show for
  a file they cannot open (`Api.Error.openMessage`, i.e. `Api.pdfOpenMessage`). The only files it reads are the substitute
  fonts in the fixed system font directories
  (`Worker.workerFaces`), read once at startup **before** the worker confines itself (task
  12.2b, `LeanPdf.Shell.Worker.Sandbox`); the loop receives them as the initial `State` and
  does no file or environment access of its own.
* **No environment needed.** Nothing reads environment variables or the working directory;
  the client starts it with an empty environment and `/` as working directory.
* **Loop.** Read a frame from stdin (`Worker.readFrame`, cap `Protocol.requestCap`), decode it
  (`Protocol.decodeBody`), answer with one frame on stdout (`Protocol.frameResponse`, cap
  `Protocol.responseCap`). A payload that does not decode gets an `error .malformed` answer
  and the loop goes on (the frame boundary is intact). A header above the cap gets an
  `error .tooLong` answer and the worker exits with status 2 (the stream cannot be
  resynchronised without reading the oversized payload). End of input or `quit` ends it.
* **Pages and tiles drawn partly** (tasks 13.4d, 29.6). A render or region request whose render work
  allowance (`Limits.renderStepFactor`, `renderStepFloor`; a window's is `Region.windowAllowance`)
  is spent is answered with `image … (complete := false)`: the pixels painted until then,
  `4 · w · h` bytes as for any image. That is an answer, not an error; the client shows it with a
  message and does not ask again.
* **The same calls as the viewer.** Rendering is `Core.Raster.Glyph.renderDocPagePartial` with the
  substitute fonts (as `App.Viewer.renderPage` and the FFI's test-only `Shell.Ffi.V2.testRender`); text is
  `LeanPdf.Api.pageText` (with or without annotation text); page info, outline and links are
  `LeanPdf.Api.pageInfo`, `outline`, `pageLinks`. Limits are the startup configuration's
  (`Protocol.StartConfig`, flag `--limits=`; task 12.2d), `Limits.default` without the flag.
* **The viewer's text and links** (task 12.2d). `pageIndex` answers with exactly what the
  viewer's selection, copy and search index (`App.Select.PageIndex.ofText` of
  `Core.Annot.extractDocPageAnnots`: page and annotation text, glyphs outside the CropBox and
  clipped glyphs left out) holds, computed here with the same calls under the requested layers
  state; `viewLinks` answers with `App.Links.pageLinks`. Renders take a layers state too.
* **Document facts and attachments** (task 29.7a, from 13.13a and 13.59). `docFacts` answers with
  `factsOf`: what the shells read from their own parse when they open a file, computed here with
  the same calls, in one answer; it cannot fail, and an answer above `responseCap` is sent as a
  `responseTooLarge` error. `attachment i` answers with the decoded bytes of entry `i`
  (`attachmentOf`; at most `maxDecodedStreamBytes`, `attachmentOf_size`) or a `pageFailed` error
  with the shells' text. `pageInfo` also carries the page's font needs (`Fonts.Missing.pageNeeds`,
  the source of the Tk viewer's warning, D25), page by page because the scan of a page's resources
  is too much work to repeat for every page at open. The wire forms convert back
  (`entryOfSaved_savedOf`, `toProtection_protectionOf`, `toNeeds_needsOf`, and the protocol's).
* **Saving in two halves** (task 29.7b, from 13.13b). `saveBuild` answers with the update that saves
  the marks into the open document and with the plan (`saveBuildOf`, `App.Save.buildPlan`); the
  client appends the update to the bytes it holds, and a **fresh** worker makes every check of the
  result (`strictCheck`, `strictCheckOf`, `App.Save.checkOutput`) before the client may write it.
  `saveThrough_eq`: the two together are `App.Save.build`, with the same bytes, marks, verdicts and
  messages. The client supplies the date and the IV seed; the worker reads no clock and no
  randomness, and refuses to save an encrypted document with a seed shorter than
  `App.Save.seedSize` (`seedRefusal`), where `App.Save.build` would fall back to fixed IVs.
  `preview` answers with the update of `App.Save.preview` (`previewOf`): the client opens the
  original bytes followed by it in a second session. All three carry the store on the wire form
  `StoreFacts`, which loses nothing they read (`saveBuildOf_ofStore`, `strictCheckOf_ofStore`,
  `previewOf_ofStore`).
* **User passwords** (issue #25). `docFacts` describes the open document, whichever request opened
  it, so after `openDocUser` it gives the facts of the authenticated document (suite `worker`). No
  other request carries the password. What is missing is a client: the sessions send only
  `openDoc`, so neither viewer can ask for a password or pass one on. That part is left to issue
  #25; until then an encrypted file that needs a password is refused, as in process.
* **One decode budget per request** (task 12.3b). `answer` makes the request's
  `Filter.Budget` once (`requestBudget`, the full `Limits.maxDecodedTotalBytes`) and threads it
  through everything the request decodes (`answerDocB`: the render, the text, the selection
  index); no request covers more than one page, so no page gets a budget of its own beside the
  request's. The budget is not carried **across** requests (a search's pages, a session):
  that would make a page's answer depend on the requests before it, so a worker's answer would
  no longer equal the in-process call (`Api.renderPage`, `Api.pageText`, which start from a
  fresh budget; the `worker` suite checks byte equality), and the protocol would have to carry
  the remainder. Work across requests is bounded by the viewer instead: a search's shared
  allowance (`App.Budget.Allowance`, pages), the work pool (memory) and the worker's fences
  (deadline, `RLIMIT_CPU`, memory ceiling).

* **Region requests and the prepared page** (task 16.11, issue #38). `renderRegion page zoom
  rot oc x y w h` answers the window `(x, y, w, h)` of the page image (`image`, `w × h`) with
  `Core.Raster.Region`: the page is prepared once (`prepareDocPage`: display list, fonts,
  glyph sources, images at their drawn extents, shadings, tilings, Type 3 — exactly what
  `.render` loads before it paints, with the same substitute fonts and layers state, so a
  window is the crop of the whole render), then the window is painted (`renderRegionPartial`). The
  window is checked first, from the page box alone, so a refused window costs no preparation:
  more than `maxRegionPixels` pixels is `limitExceeded`, a window past the uncropped page
  image is `unsupported` (both `error .pageFailed`).
  **The cache.** The state keeps the **last prepared page** (`State.prepared`: one entry,
  key page, zoom, rotation and layers state), so the tiles of one view prepare once. A region
  request of another key drops it before anything else (and a successful preparation of the
  new key takes its place); `openDoc` drops it. Whole-page renders and the other requests
  leave it alone. `State.prepares` counts preparations (a test hook: two tiles of one page
  count one).
  **Budget.** A preparation draws on the decode budget of the request that makes it
  (`requestBudget`, as a render's); a cache hit decodes nothing, so charges nothing. Because
  each request's budget starts full, the cached page *is* what a fresh preparation would
  give: `answer_cache_transparent` proves that, under the cache invariant `CacheOk` (the
  entry equals the fresh preparation of its key on the open document, kept by every request:
  `answer_cacheOk`), every answer equals the answer with an empty cache, which for a region
  is `answerDocB` from `requestBudget` (`answer_region_fresh`) — the cache changes no reply,
  only the work.
  **Memory.** One entry, at most one `PreparedPage`: its decoded images are at most their
  drawn extents (and never above their own size), its other decodes drew on one request
  budget (`Limits.maxDecodedTotalBytes`), so it holds no more than one whole-page render of
  that page at that zoom holds while it runs; the worker's memory fence
  (`--mem-limit-mib`, `Budget.ceilings.workerMemMiB`) bounds the process as before, and the
  interleave scenario's 512 MiB worker target is measured with tiles in task 16.14.

Nothing but frames is written to stdout. The executable's `main` is in
`LeanPdf.Shell.Worker.Main`, its startup in `LeanPdf.Shell.Worker.Startup`; this module holds
the request handling and the loop, so tests can import it.

**Task 17.2 (Plan.md §6 "Phase 17 — Capability theorems").** The loop is an `App` program
(`serveStep`, `serveLoop`, `serve`) over `Op.readStdin`/`Op.writeStdout` (`Wire.stdinFrame`,
`Wire.stdoutWrite`), `Op.selfArmCpu`, the test hooks' `Op.sleep`/`Op.monoNanos`, and
`Op.exit`, run by the interpreter (`LeanPdf.Shell.Run`). `worker_ops_stdio_only` proves that
every operation it can issue, for every input, has capability `stdio`, `clock` or
`lifecycle`. The loop has a fuel argument (2⁶⁴ requests in the shipped worker, `serveFuel`)
so that it is a finite-depth value the theorem unfolds; the theorem holds for every fuel.
-/

namespace LeanPdf.Shell.Worker.Serve

open LeanPdf LeanPdf.Core
open LeanPdf.Shell.Worker LeanPdf.Shell.Effect
open LeanPdf.Shell.Worker.Protocol (Request Response ErrorKind)

/-- The key of a prepared page (task 16.11): page index, zoom, user rotation (quarter turns,
as on the wire) and layers state, the fields of a `renderRegion` request that the preparation
depends on. -/
structure RegionKey where
  /-- Page index (0-based). -/
  page : Nat
  /-- Zoom (pixels per point). -/
  zoom : Rat
  /-- Extra clockwise rotation in quarter turns. -/
  rot : Nat
  /-- Layers state (`none`: the document's default). -/
  oc : Option Doc.OptionalContent.State
  deriving DecidableEq

/-- A prepared page kept by the worker (task 16.11): its key and the preparation. -/
structure Prepared where
  /-- What it was prepared for. -/
  key : RegionKey
  /-- `Core.Raster.Region.prepareDocPage` of the key on the open document. -/
  pp : Raster.Region.PreparedPage

/-- The worker's state: the open document and the substitute fonts (loaded at startup); since
task 16.11 also the last prepared page and a count of preparations (pure loop state). -/
structure State where
  /-- The open document. -/
  doc : Option Api.Document := none
  /-- Substitute fonts for non-embedded standard-14 faces. -/
  subst : Raster.Subst.SubstFonts := {}
  /-- Task 16.11: the last prepared page (at most one; see the module doc). -/
  prepared : Option Prepared := none
  /-- Task 16.11, test hook: preparations made by region requests so far. -/
  prepares : Nat := 0
  /-- Test hook (`--test-stall-on=NAMES`, tasks 13.14a, 29.7a): the requests the stall applies to
  (`TestHooks.stalls`). Set at startup, never changed; it changes no answer. -/
  stallOn : List String := []

/-- The protocol's target of an API target. -/
def target : Api.Target → Protocol.Target
  | .none => .none
  | .page i f => .page i f
  | .danglingDest f => .danglingDest f
  | .unresolved n => .unresolved n
  | .uri u => .uri u
  | .action k => .action k

/-- The protocol's glyph of an API glyph. -/
def glyph (g : Api.Glyph) : Protocol.Glyph :=
  { text := g.text, origin := g.origin, box := g.box, fontSize := g.fontSize, dir := g.dir
    visible := g.visible, item := g.item, seq := g.seq }

/-- A failed per-page call. -/
def pageError (e : Api.Error) : Response := .error .pageFailed e.message

/-- The protocol's cell of a selection cell. -/
def cell (c : App.Select.Cell) : Protocol.Cell :=
  { text := c.text, sep := c.sep, box := c.box, line := c.line }

/-- The protocol's action of a viewer link action. -/
def action : App.Links.Action → Protocol.Action
  | .goto j => .goto j.page j.left j.top
  | .uri s => .uri s
  | .badPage => .badPage
  | .unresolved n => .unresolved n
  | .other k => .other k
  | .none => .none

/-- **The selection index of page `p`** as the viewer builds it in process (task 12.2d):
`Select.PageIndex.ofText` of `Annot.extractDocPageAnnots` with a fresh budget under `oc`. An
error is the viewer's text for it (`Shell.renderError`). -/
def pageIndexOf (limits : Limits) (doc : Doc.Doc) (page : Doc.Page)
    (oc : Option Doc.OptionalContent.State) : Except String App.Select.PageIndex :=
  match (Annot.extractDocPageAnnots limits doc page (Filter.Budget.init limits) (oc := oc)).1 with
  | .ok pt => .ok (App.Select.PageIndex.ofText pt)
  | .error e => .error (Shell.renderError e)

/-- **The request's decode budget** (task 12.3b): one per request, the full document budget. -/
def requestBudget (limits : Limits) : Filter.Budget := Filter.Budget.init limits

/-- `Api.pageTextCore` with the request's budget `b` instead of a fresh one (task 12.3b);
equal to it from `requestBudget` (`pageTextB_init`). -/
def pageTextB (d : Api.Document) (i : Nat) (o : Api.TextOptions) (b : Filter.Budget) :
    Except Api.Error Text.PageText := do
  let p ← d.page i
  let r := if o.withAnnots then (Annot.extractDocPageAnnots d.limits d.doc p b o.layout o.oc).1
    else (Text.extractDocPage d.limits d.doc p b o.layout o.oc).1
  match r with
  | .ok pt => .ok pt
  | .error e => .error (.pdf e)

/-- From the request's budget the worker's text is the API's. -/
theorem pageTextB_init (d : Api.Document) (i : Nat) (o : Api.TextOptions) :
    pageTextB d i o (requestBudget d.limits) = Api.pageTextCore d i o := rfl

/-- The selection index of page `page` with the request's budget `b` (`pageIndexOf`). -/
def pageIndexB (limits : Limits) (doc : Doc.Doc) (page : Doc.Page)
    (oc : Option Doc.OptionalContent.State) (b : Filter.Budget) :
    Except String App.Select.PageIndex :=
  match (Annot.extractDocPageAnnots limits doc page b (oc := oc)).1 with
  | .ok pt => .ok (App.Select.PageIndex.ofText pt)
  | .error e => .error (Shell.renderError e)

/-- From the request's budget the worker's index is the viewer's in-process one. -/
theorem pageIndexB_init (limits : Limits) (doc : Doc.Doc) (page : Doc.Page)
    (oc : Option Doc.OptionalContent.State) :
    pageIndexB limits doc page oc (requestBudget limits) = pageIndexOf limits doc page oc := rfl

/-! ## Region requests (task 16.11) -/

/-- `Core.Raster.Region.maxRegionPixels` is the protocol's bound. -/
theorem maxRegionPixels_eq : Protocol.maxRegionPixels = Raster.Region.maxRegionPixels := rfl

/-- **The window check** of a region request, from the page box alone (no preparation):
`renderRegionPartial`'s own check on the page's uncropped pixel box (`Region.fullPageSize`) — too
many pixels, then a window past the page image. `none`: acceptable. -/
def regionCheck (p : Doc.Page) (zoom : Rat) (r : Doc.Rotation) (x y w h : Nat) : Option Error :=
  let full := Raster.Region.fullPageSize zoom (Raster.Geom.rotAdd p.rotate r)
    (Raster.Geom.Box.ofRect p.cropBox)
  if w * h ≤ Raster.Region.maxRegionPixels then
    if x + w ≤ full.1 && y + h ≤ full.2 then none
    else some (.unsupported "region outside the page")
  else some (.limitExceeded .imagePixels)

/-- The answer for a window of a prepared page; a stopped window is an image with
`complete = false` (task 29.6). -/
def regionResponse (pp : Raster.Region.PreparedPage) (x y w h : Nat) : Response :=
  match Raster.Region.renderRegionPartial pp x y w h with
  | .ok r => .image r.image.w r.image.h r.image.data (!r.exceeded)
  | .error e => pageError (.pdf e)

/-- **A stopped window is never passed off as finished** (task 29.6): the answer for a window that
`Region.renderRegion` renders is that image marked complete; for one it refuses because its render
work allowance was spent, an image of the same window marked incomplete. -/
theorem regionResponse_complete (pp : Raster.Region.PreparedPage) (x y w h : Nat)
    (hw : pp.windowOk x y w h = true) :
    ∃ d : ByteArray, d.size = 4 * w * h ∧
      ((regionResponse pp x y w h = .image w h d true ∧
          Raster.Region.renderRegion pp x y w h = .ok ⟨w, h, d⟩) ∨
        (regionResponse pp x y w h = .image w h d false ∧
          Raster.Region.renderRegion pp x y w h = .error (.limitExceeded .renderWork))) := by
  have hp : Raster.Region.renderRegionPartial pp x y w h =
      .ok (Raster.Region.renderWindowR pp x y w h) := by
    simp only [Raster.Region.PreparedPage.windowOk, Bool.and_eq_true, decide_eq_true_eq] at hw
    simp only [Raster.Region.renderRegionPartial, hw.1.1, ↓reduceIte, hw.1.2, hw.2, decide_true,
      Bool.and_self]
  obtain ⟨-, -, -, -, hs⟩ := Raster.Region.renderRegionPartial_ok hp
  refine ⟨_, hs, ?_⟩
  rw [Raster.Region.renderRegion_eq_partial]
  simp only [regionResponse, hp]
  cases (Raster.Region.renderWindowR pp x y w h).exceeded
  · exact .inl ⟨rfl, rfl⟩
  · exact .inr ⟨rfl, rfl⟩

/-- **Answer a region request** for key `k` and window `(x, y, w, h)` on the open document `d`
with the request's decode budget `b` and the worker's prepared page `cache` (pure). Returns the
cache to keep, the response and the number of preparations made (0 or 1). A cache of another
key is dropped first; the window is checked before anything is prepared; a hit paints the
cached preparation (no decode: nothing charged to `b`); a miss prepares the page with `b`
(as `.render` does, same fonts and layers state) and keeps it when it succeeds. -/
def answerRegion (d : Api.Document) (subst : Raster.Subst.SubstFonts) (b : Filter.Budget)
    (cache : Option Prepared) (k : RegionKey) (x y w h : Nat) :
    Option Prepared × Response × Nat :=
  let cache := cache.filter (·.key == k)
  match rotationOfNat? k.rot with
  | none => (cache, .error .pageFailed s!"rotation must be 0–3 quarter turns (got {k.rot})", 0)
  | some r =>
    match d.page k.page with
    | .error e => (cache, pageError e, 0)
    | .ok p =>
      if k.zoom ≤ 0 then (cache, pageError (.badZoom k.zoom), 0)
      else
        match regionCheck p k.zoom r x y w h with
        | some e => (cache, pageError (.pdf e), 0)
        | none =>
          match cache with
          | some c => (cache, regionResponse c.pp x y w h, 0)
          | none =>
            match (Raster.Region.prepareDocPage d.limits d.doc p k.zoom r b (subst := subst)
                (oc := k.oc)).1 with
            | .ok pp => (some ⟨k, pp⟩, regionResponse pp x y w h, 1)
            | .error e => (none, pageError (.pdf e), 1)

/-! ## Task 29.7a: document facts and attachments (from 13.13a and 13.59) -/

/-- The wire form of one scanned annotation of ours (`App.Save.Entry`). -/
def savedOf (e : App.Save.Entry) : Protocol.SavedMark :=
  { noteRect := e.noteRect, mark := e.mark, ref := e.ref, popup := e.popup, comment := e.comment,
    commentId := e.commentId, commentIcon := e.commentIcon, created := e.created,
    listed := e.listed, popupListed := e.popupListed, popupRead := e.popupRead }

/-- The scan entry of its wire form. -/
def entryOfSaved (s : Protocol.SavedMark) : App.Save.Entry :=
  { noteRect := s.noteRect, mark := s.mark, ref := s.ref, popup := s.popup, comment := s.comment,
    commentId := s.commentId, commentIcon := s.commentIcon, created := s.created,
    listed := s.listed, popupListed := s.popupListed, popupRead := s.popupRead }

/-- A scan entry comes back from its wire form. -/
theorem entryOfSaved_savedOf (e : App.Save.Entry) : entryOfSaved (savedOf e) = e := by
  cases e; rfl

/-- The wire form of a signature state. -/
def sigOf : App.Save.SigState → Protocol.SigFacts
  | .unsigned => .unsigned
  | .signed => .signed
  | .certified p => .certified p

/-- The wire form of the protection state Save checks (`App.Save.Protection`). -/
def protectionOf (p : App.Save.Protection) : Protocol.ProtectionFacts := ⟨p.methods, sigOf p.sig⟩

/-- The protection state of its wire form. -/
def toProtection (p : Protocol.ProtectionFacts) : App.Save.Protection :=
  { methods := p.methods
    sig := match p.sig with
      | .unsigned => .unsigned
      | .signed => .signed
      | .certified n => .certified n }

/-- The protection state comes back from its wire form. -/
theorem toProtection_protectionOf (p : App.Save.Protection) : toProtection (protectionOf p) = p := by
  obtain ⟨m, s⟩ := p
  cases s <;> rfl

/-- The wire form of a page's font needs. -/
def needsOf (n : Fonts.Missing.Needs) : Protocol.FontNeeds := ⟨n.faces, n.type0⟩

/-- The font needs of their wire form. -/
def toNeeds (n : Protocol.FontNeeds) : Fonts.Missing.Needs := ⟨n.faces, n.type0⟩

/-- Font needs come back from their wire form. -/
theorem toNeeds_needsOf (n : Fonts.Missing.Needs) : toNeeds (needsOf n) = n := rfl

/-- **The layers configuration as the shells read it** (`Viewer.loadLayers`, `Ffi.V2`): the
optional content of the catalog through the document's object source, with a fresh budget. -/
def layersOf (limits : Limits) (doc : Doc.Doc) : Option Doc.OptionalContent.Config :=
  (Doc.OptionalContent.read (Content.Run.resolve (Text.docSource limits doc)) limits
    (Filter.Budget.init limits) doc.catalog).1

/-! ### Task 13.59: the `/Annots` count of a page as the writer counts it -/

/-- **The `/Annots` count of page `i`** (task 13.59): the number of elements of the page's
annotation list as the writer's cap check (rule A16) counts its original list —
`Core.Write.Annots.editCount` of an edit of page `i` that adds and removes nothing (the whole
list, not only the first `Annot.maxAnnots`); 0 when the page or its list cannot be read (the
writer then refuses any edit of that page on its own). -/
def annotsCount (limits : Limits) (doc : Doc.Doc) (i : Nat) : Nat :=
  (Write.Annots.editCount limits doc { index := i }).getD 0

/-- **The writer's count of a page that only gains dictionaries** is the facts' count plus the
added dictionaries (rule A16): `editCount` of an edit adding `add` to page `i` and removing
nothing is the count of the empty edit plus `add.length`. -/
theorem editCount_add (limits : Limits) (doc : Doc.Doc) (i : Nat) (add : List Dict) :
    Write.Annots.editCount limits doc { index := i, add := add } =
      (Write.Annots.editCount limits doc { index := i }).map (· + add.length) := by
  unfold Write.Annots.editCount
  simp only [Write.Incremental.refObjs, List.map_nil, List.length_nil, Nat.add_zero]
  cases doc.pages[i]? with
  | none => rfl
  | some p =>
    simp only
    generalize doc.getObjectC limits p.num p.gen = r
    rcases r with e | b
    · rfl
    · cases b <;> try rfl
      rename_i o
      cases o <;> try rfl
      rename_i pd
      simp only
      generalize Write.Incremental.annotItemsC doc limits pd = q
      cases q <;> simp

/-- **The writer refuses exactly what the facts' arithmetic refuses** (tasks 13.59, 29.11, rule
A16): on a page whose list the writer can read (`editCount` of the empty edit is `some n`, and then
`annotsCount` is `n`), an edit that adds the non-empty `add` and removes nothing is refused by
the writer's cap step (`capStep`) exactly when `Write.Annots.fitsCap n add.length` fails, with
the page index and `n + add.length`. For an edit that also removes annotations: `capStep_edit`. -/
theorem capStep_add (limits : Limits) (doc : Doc.Doc) (i n : Nat) (add : List Dict)
    (h : Write.Annots.editCount limits doc { index := i } = some n) (ha : add ≠ []) :
    annotsCount limits doc i = n ∧
      Write.Annots.capStep limits doc { index := i, add := add } =
        if Write.Annots.fitsCap n add.length then none else some (i, n + add.length) := by
  refine ⟨by simp [annotsCount, h], ?_⟩
  have he : add.isEmpty = false := by
    cases add with
    | nil => exact absurd rfl ha
    | cons _ _ => rfl
  unfold Write.Annots.capStep
  simp only [he, Bool.false_eq_true, ↓reduceIte]
  rw [editCount_add, h]
  simp only [Option.map_some, Write.Annots.fitsCap, decide_eq_true_eq]

/-- **The writer's count of any page edit, from the facts' numbers** (rule A16, task 29.11a): the facts'
count, less how often each reference that goes is listed, plus the new annotations. With
`Write.Annots.buildEditsAt_shapes` (what goes and comes on each page) it is what
`App.Save.Room.problems` computes. -/
theorem capStep_edit (limits : Limits) (doc : Doc.Doc) (pe : Write.Incremental.PageEdit)
    (old : List PdfObject) (h : Write.Annots.pageList limits doc pe.index = some old)
    (hn : pe.remove.Nodup) (ha : pe.add ≠ []) :
    annotsCount limits doc pe.index = old.length ∧
      Write.Annots.capStep limits doc pe =
        let left := old.length - (pe.remove.map (Write.Annots.listed old)).sum
        if Write.Annots.fitsCap left pe.add.length then none
        else some (pe.index, left + pe.add.length) := by
  constructor
  · rw [annotsCount, Write.Annots.editCount_listed _ _ _ List.nodup_nil]
    simp [h]
  · have he : pe.add.isEmpty = false := by
      cases hp : pe.add with
      | nil => exact absurd hp ha
      | cons _ _ => rfl
    unfold Write.Annots.capStep
    rw [Write.Annots.editCount_listed _ _ _ hn, h]
    simp only [he, Bool.false_eq_true, ↓reduceIte, Option.map_some, Write.Annots.fitsCap,
      decide_eq_true_eq]

/-- **What the viewers know of the pages' annotation lists** (`App.Save.Room`), from the facts. -/
def roomOf (f : Protocol.DocFacts) : App.Save.Room where
  annots := (f.pages.map (·.annots)).toArray
  boxes := (f.pages.map (·.crop)).toArray
  file := f.saved.map entryOfSaved

/-- The entries are those of the scan. -/
theorem roomOf_file (f : Protocol.DocFacts) (es : List App.Save.Entry)
    (h : f.saved = es.map savedOf) : (roomOf f).file = es := by
  simp [roomOf, h, Function.comp_def, entryOfSaved_savedOf]

/-- **The document facts** of the open document `d`, with exactly the calls the shells make in
process: the repaired and encrypted flags; per page `Box.ofRect page.cropBox`, `/Rotate`,
`App.Links.labels` and the `/Annots` count (`annotsCount`); `Core.Doc.OpenSettings.read`;
`layersOf`; `Core.Doc.Attachments.list`; `App.Save.protection`; `App.Save.scan` and, from the same
scan, the store of `App.Save.readStore` (`factsOf_store`). Each call makes its own budget, as in the
shells; the request budget of `answerDocB` is not used (no page is decoded). Total: there is no
failing case; an answer above `responseCap` becomes a `responseTooLarge` error in
`frameResponse`.

All calls run on the document with one object-stream call window (`Api.Document.withWindow`),
which changes no value (`factsOf_eq`). Without it a file whose annotations lie in object streams
over their share of the document's cache is decoded again for every annotation:
`SRC/TEST/adversarial/objstm-redecode.pdf` (4,097 annotations in two streams of 40 MiB) got no
answer within a minute. -/
def factsOf (d : Api.Document) : Protocol.DocFacts := factsOn d.withWindow
where
  /-- The facts of the document it is given. Not inlined, so that the windowed document is made
  once, before the call, and not again inside a closure (as `Write.Annots.capProblem`). -/
  @[noinline] factsOn (d : Api.Document) : Protocol.DocFacts :=
    let labels := App.Links.labels d.doc d.limits
    let entries := App.Save.scan d.doc d.limits
    { repaired := d.repaired
      encrypted := d.encrypted
      pages := d.doc.pages.toList.zipIdx.map fun (p, i) =>
        ⟨Raster.Geom.Box.ofRect p.cropBox, rotationToNat p.rotate, labels[i]?.getD "",
          annotsCount d.limits d.doc i⟩
      openSettings := .ofSettings (Doc.OpenSettings.read d.doc d.limits)
      layers := (layersOf d.limits d.doc).map .ofConfig
      attachments := Doc.Attachments.list d.doc d.limits
      protection := protectionOf (App.Save.protection d.doc d.limits)
      saved := entries.map savedOf
      store := .ofStore (App.Save.storeOf d.doc entries) }

/-- The call window changes no fact. -/
theorem factsOf_eq (d : Api.Document) : factsOf d = factsOf.factsOn d := by
  rw [factsOf, Api.Document.withWindow_eq]

/-- The facts' scan and store are the shells' two calls, although the marks are scanned once (task
29.7b). -/
theorem factsOf_store (d : Api.Document) :
    (factsOf d).saved = (App.Save.scan d.doc d.limits).map savedOf ∧
      (factsOf d).store = .ofStore (App.Save.readStore d.doc d.limits) := by
  rw [factsOf_eq]
  exact ⟨rfl, rfl⟩

/-- The facts list one page per page of the document. -/
theorem factsOf_pages_length (d : Api.Document) :
    (factsOf d).pages.length = d.pageCount := by
  simp [factsOf_eq, factsOf.factsOn, Api.Document.pageCount, Doc.Doc.pageCount]

/-- **The facts' `/Annots` count of each page is the writer's** (task 13.59): page `i` of the
facts carries `annotsCount d.limits d.doc i` (the call window changes nothing,
`factsOf_eq`). -/
theorem factsOf_annots (d : Api.Document) (i : Nat) (pf : Protocol.PageFacts)
    (h : (factsOf d).pages[i]? = some pf) : pf.annots = annotsCount d.limits d.doc i := by
  simp only [factsOf_eq, factsOf.factsOn, List.getElem?_map, List.getElem?_zipIdx] at h
  cases hp : d.doc.pages.toList[i]? with
  | none => simp [hp] at h
  | some p =>
    simp only [hp, Option.map_some, Option.some.injEq, Nat.zero_add] at h
    subst h
    rfl

/-- **The answer to `attachment i`**: the decoded bytes of entry `i` of the
attachments list (`Core.Doc.Attachments.decode`, as the shells' save and probe do), or a
`pageFailed` error with the shells' text. -/
def attachmentOf (limits : Limits) (doc : Doc.Doc) (i : Nat) : Response :=
  let l := Doc.Attachments.list doc limits
  match l.entries[i]? with
  | none => .error .pageFailed s!"no attachment {i} (the document lists {l.entries.length})"
  | some a =>
    match Doc.Attachments.decode doc limits a with
    | .ok b => .attachment b
    | .error e => .error .pageFailed (Shell.renderError e)

/-- **An attachment answer is within the attachments cap** (`Attachments.decode_size_le`), so it
fits the response cap (`Protocol.attachment_fits`). -/
theorem attachmentOf_size (limits : Limits) (doc : Doc.Doc) (i : Nat) (b : ByteArray)
    (h : attachmentOf limits doc i = .attachment b) : b.size ≤ limits.maxDecodedStreamBytes := by
  unfold attachmentOf at h
  simp only at h
  split at h
  · cases h
  · split at h
    · rename_i b' hd
      cases h
      exact Doc.Attachments.decode_size_le doc limits _ _ hd
    · cases h

/-! ## Task 29.7b: save, strict check and preview (from 13.13b) -/

/-- **The assembly of an output**: when `pre` is a prefix of `bs` (`App.Save.isPrefix`, checked by
`App.Save.buildPlan`), `pre` followed by the rest of `bs` is `bs`. So the original bytes followed by
the update are exactly the output the writer made. -/
theorem append_extract_of_isPrefix {pre bs : ByteArray} (h : App.Save.isPrefix pre bs = true) :
    pre ++ bs.extract pre.size bs.size = bs := by
  simp only [App.Save.isPrefix_eq_spec, App.Save.isPrefixSpec, Bool.and_eq_true, decide_eq_true_eq,
    beq_iff_eq] at h
  obtain ⟨h1, h2⟩ := h
  have he : bs.extract 0 pre.size = pre := ByteArray.ext h2
  calc pre ++ bs.extract pre.size bs.size
      = bs.extract 0 pre.size ++ bs.extract pre.size bs.size := by rw [he]
    _ = bs := by
      rw [ByteArray.extract_append_extract, Nat.zero_min, Nat.max_eq_right h1]
      exact ByteArray.extract_zero_size

/-- The wire form of a save's plan for the document `doc`. -/
def planOf (doc : Doc.Doc) (p : App.Save.Plan) : Protocol.PlanFacts :=
  { written := p.written, gone := p.gone, rects := p.rects.toList, pages := App.Save.pageRefs doc }

/-- **Is the IV seed long enough?** An encrypted document needs `App.Save.seedSize` bytes, what one
source of `App.Save.freshSeed` gives; nothing uses the seed of an unencrypted one. -/
def seedOk (doc : Doc.Doc) (ivSeed : ByteArray) : Bool :=
  doc.file.crypt.isNone || decide (App.Save.seedSize ≤ ivSeed.size)

/-- The refusal of a seed that is too short for an encrypted document. -/
def seedRefusal (ivSeed : ByteArray) : String :=
  s!"cannot save an encrypted document without at least {App.Save.seedSize} fresh random bytes \
    for its IVs (the request carries {ivSeed.size})"

/-- **The answer to `saveBuild`**: the update that `App.Save.buildPlan` appends to the open document
and the plan's wire form, or a `pageFailed` error with `App.Save.build`'s message. -/
def saveBuildOf (limits : Limits) (doc : Doc.Doc) (store : Protocol.StoreFacts) (date : String)
    (ivSeed : ByteArray) : Response :=
  if !seedOk doc ivSeed then .error .pageFailed (seedRefusal ivSeed)
  else match App.Save.buildPlan limits doc store.toStore date ivSeed with
    | .ok (out, plan) =>
      .saveUpdate (out.extract doc.file.bytes.size out.size) (planOf doc plan)
    | .error e => .error .pageFailed e

/-- **The answer to `strictCheck`**: `App.Save.checkOutput` of `bytes` against the store and the
plan; the marks read back, or a `pageFailed` error with `App.Save.build`'s message. -/
def strictCheckOf (limits : Limits) (bytes : ByteArray) (store : Protocol.StoreFacts)
    (plan : Protocol.PlanFacts) : Response :=
  match App.Save.checkOutput limits plan.pages bytes store.toStore (Std.TreeMap.ofList plan.rects)
      plan.written plan.gone with
  | .ok got => .checked got
  | .error e => .error .pageFailed e

/-- **The answer to `preview`**: the update of `App.Save.preview` (`none`: no saved mark is changed
or deleted), or a `pageFailed` error with its message. -/
def previewOf (limits : Limits) (doc : Doc.Doc) (store : Protocol.StoreFacts) (date : String) :
    Response :=
  match App.Save.preview limits doc store.toStore date with
  | .ok none => .preview none
  | .ok (some d) =>
    if App.Save.isPrefix doc.file.bytes d.file.bytes then
      .preview (some (d.file.bytes.extract doc.file.bytes.size d.file.bytes.size))
    else .error .pageFailed "internal: the original bytes are not a prefix of the preview"
  | .error e => .error .pageFailed e

/-- The marks of a store survive the wire form. -/
theorem toStore_marks (s : App.Marks.Store) : (Protocol.StoreFacts.ofStore s).toStore.marks = s.marks :=
  (Protocol.StoreFacts.toStore_ofStore s).1

/-- The update of a store sent on the wire is the update of that store. -/
theorem saveBuildOf_ofStore (limits : Limits) (doc : Doc.Doc) (s : App.Marks.Store) (date : String)
    (ivSeed : ByteArray) :
    saveBuildOf limits doc (.ofStore s) date ivSeed =
      if !seedOk doc ivSeed then .error .pageFailed (seedRefusal ivSeed)
      else match App.Save.buildPlan limits doc s date ivSeed with
        | .ok (out, plan) =>
          .saveUpdate (out.extract doc.file.bytes.size out.size) (planOf doc plan)
        | .error e => .error .pageFailed e := by
  simp only [saveBuildOf, App.Save.buildPlan,
    App.Save.edits_congr doc _ _ s date true (toStore_marks s)]

/-- The check of a plan and a store sent on the wire is the check of that plan and that store. -/
theorem strictCheckOf_ofStore (limits : Limits) (bytes : ByteArray) (s : App.Marks.Store)
    (doc : Doc.Doc) (p : App.Save.Plan) :
    strictCheckOf limits bytes (.ofStore s) (planOf doc p) =
      match App.Save.checkOutput limits (App.Save.pageRefs doc) bytes s p.rects p.written p.gone with
      | .ok got => .checked got
      | .error e => .error .pageFailed e := by
  simp only [strictCheckOf, planOf]
  rw [App.Save.checkOutput_congr limits _ bytes _ s _ p.rects _ _ (toStore_marks s)
    (Protocol.icons_ofList_toList p.rects)]

/-- The preview of a store sent on the wire is the preview of that store. -/
theorem previewOf_ofStore (limits : Limits) (doc : Doc.Doc) (s : App.Marks.Store) (date : String) :
    previewOf limits doc (.ofStore s) date =
      match App.Save.preview limits doc s date with
      | .ok none => .preview none
      | .ok (some d) =>
        if App.Save.isPrefix doc.file.bytes d.file.bytes then
          .preview (some (d.file.bytes.extract doc.file.bytes.size d.file.bytes.size))
        else .error .pageFailed "internal: the original bytes are not a prefix of the preview"
      | .error e => .error .pageFailed e := by
  simp only [previewOf, App.Save.preview,
    App.Save.edits_congr doc _ _ s date false (toStore_marks s)]

/-- What `App.Save.buildPlan` returns starts with the original bytes. -/
theorem buildPlan_isPrefix {limits : Limits} {doc : Doc.Doc} {s : App.Marks.Store} {date : String}
    {ivSeed out : ByteArray} {plan : App.Save.Plan}
    (h : App.Save.buildPlan limits doc s date ivSeed = .ok (out, plan)) :
    App.Save.isPrefix doc.file.bytes out = true := by
  simp only [App.Save.buildPlan, bind, Except.bind, pure, Except.pure, throw, throwThe,
    MonadExceptOf.throw] at h
  repeat' (split at h)
  all_goals simp_all

/-- **A save through the worker**, as a client makes it: the update from the document's worker, the
original bytes followed by it to a fresh one, and what the client then holds: the output, the marks
read back and the number of marks written or deleted, or the message for the user. -/
def saveThrough (limits : Limits) (doc : Doc.Doc) (s : App.Marks.Store) (date : String)
    (ivSeed : ByteArray) : Except String (ByteArray × List App.Marks.Mark × Nat) :=
  match saveBuildOf limits doc (.ofStore s) date ivSeed with
  | .saveUpdate u plan =>
    match strictCheckOf limits (doc.file.bytes ++ u) (.ofStore s) plan with
    | .checked got => .ok (doc.file.bytes ++ u, got, plan.count)
    | .error _ m => .error m
    | _ => .error "unexpected answer"
  | .error _ m => .error m
  | _ => .error "unexpected answer"

/-- **A save through the worker is `App.Save.build`**: the same bytes, the same marks read back, the
same count, and on a refusal the same message, for every document, store and date, whenever the IV
seed is long enough (otherwise the answer is `seedRefusal`: `saveBuildOf_seed`). -/
theorem saveThrough_eq (limits : Limits) (doc : Doc.Doc) (s : App.Marks.Store) (date : String)
    (ivSeed : ByteArray) (hs : seedOk doc ivSeed = true) :
    saveThrough limits doc s date ivSeed = App.Save.build limits doc s date ivSeed := by
  unfold saveThrough
  rw [saveBuildOf_ofStore]
  simp only [hs, Bool.not_true, Bool.false_eq_true, ↓reduceIte, App.Save.build, bind, Except.bind]
  cases hb : App.Save.buildPlan limits doc s date ivSeed with
  | error e => rfl
  | ok r =>
    obtain ⟨out, plan⟩ := r
    simp only [append_extract_of_isPrefix (buildPlan_isPrefix hb), strictCheckOf_ofStore]
    cases App.Save.checkOutput limits (App.Save.pageRefs doc) out s plan.rects plan.written
      plan.gone <;> rfl

/-- **An encrypted document is never saved with a short seed**, whatever the marks. -/
theorem saveBuildOf_seed (limits : Limits) (doc : Doc.Doc) (s : Protocol.StoreFacts) (date : String)
    (ivSeed : ByteArray) (hs : seedOk doc ivSeed = false) :
    saveBuildOf limits doc s date ivSeed = .error .pageFailed (seedRefusal ivSeed) := by
  simp [saveBuildOf, hs]

/-- **A preview through the worker is `App.Save.preview`**: when the answer is an update, the
original bytes followed by it are the bytes of `App.Save.preview`'s document. -/
theorem previewOf_update (limits : Limits) (doc : Doc.Doc) (s : App.Marks.Store) (date : String)
    (u : ByteArray) (h : previewOf limits doc (.ofStore s) date = .preview (some u)) :
    ∃ d, App.Save.preview limits doc s date = .ok (some d) ∧ doc.file.bytes ++ u = d.file.bytes := by
  rw [previewOf_ofStore] at h
  split at h
  · cases h
  · rename_i d hd
    split at h
    · rename_i hp
      cases h
      exact ⟨d, hd, append_extract_of_isPrefix hp⟩
    · cases h
  · cases h

/-- **No preview** is answered exactly when `App.Save.preview` has nothing to show. -/
theorem previewOf_none (limits : Limits) (doc : Doc.Doc) (s : App.Marks.Store) (date : String) :
    previewOf limits doc (.ofStore s) date = .preview none ↔
      App.Save.preview limits doc s date = .ok none := by
  rw [previewOf_ofStore]
  split
  · simp_all
  · split <;> simp_all
  · simp_all

/-- **Answer one request on the open document `d`** with the request's decode budget `b`
(pure; `subst` are the fonts): every decode of the request draws on `b`. -/
def answerDocB (d : Api.Document) (subst : Raster.Subst.SubstFonts) (b : Filter.Budget) :
    Request → Response
  | .info => .docInfo d.pageCount d.repaired d.encrypted
  | .pageInfo i =>
    match Api.pageInfo d i, d.page i with
    | .ok pi, .ok p => .pageInfo pi.label pi.size.1 pi.size.2 (rotationToNat pi.rotation)
        (needsOf (Fonts.Missing.pageNeeds d.limits d.doc.withWindow p))
    | .error e, _ | _, .error e => pageError e
  | .render i zoom rot oc =>
    match rotationOfNat? rot with
    | none => .error .pageFailed s!"rotation must be 0–3 quarter turns (got {rot})"
    | some r =>
      match d.page i with
      | .error e => pageError e
      | .ok p =>
        if zoom ≤ 0 then pageError (.badZoom zoom)
        else
          match (Raster.Glyph.renderDocPagePartial d.limits d.doc p zoom r b (subst := subst)
              (oc := oc)).1 with
          | .ok r => .image r.image.w r.image.h r.image.data (!r.exceeded)
          | .error e => pageError (.pdf e)
  | .text i withAnnots =>
    match (pageTextB d i { withAnnots } b).map (Api.PageText.ofCore {}) with
    | .ok t => .text t.text (t.glyphs.toList.map glyph)
    | .error e => pageError e
  | .outline => .outline ((Api.outline d).map fun it =>
      { title := it.title, depth := it.depth, target := target it.target, count := it.count })
  | .links i =>
    match Api.pageLinks d i with
    | .ok ls => .links (ls.map fun l => { rect := l.rect, target := target l.target })
    | .error e => pageError e
  | .pageIndex i oc =>
    match d.page i with
    | .error e => pageError e
    | .ok p =>
      match pageIndexB d.limits d.doc p oc b with
      | .ok ix => .pageIndex (ix.cells.toList.map cell) ix.lineDirs.toList ix.hidden.toList
      | .error m => .error .pageFailed m
  | .viewLinks i =>
    match d.page i with
    | .error e => pageError e
    | .ok _ => .viewLinks ((App.Links.pageLinks d.doc d.limits i).toList.map fun l =>
        { box := l.box, action := action l.action })
  | .renderRegion i zoom rot oc x y w h =>
    (answerRegion d subst b none ⟨i, zoom, rot, oc⟩ x y w h).2.1
  | .docFacts => .docFacts (factsOf d)
  | .attachment i => attachmentOf d.limits d.doc.withWindow i
  | .saveBuild s date seed => saveBuildOf d.limits d.doc.withWindow s date seed
  | .strictCheck b s p => strictCheckOf d.limits b s p
  | .preview s date => previewOf d.limits d.doc.withWindow s date
  | .openDoc .. | .openDocUser .. | .quit => .error .malformed "unreachable"

/-- Answer one request on the open document `d` (pure; `subst` are the fonts). Before task
12.3b; kept as the reference `answerDocB_init` compares with. -/
def answerDoc (d : Api.Document) (subst : Raster.Subst.SubstFonts) : Request → Response
  | .info => .docInfo d.pageCount d.repaired d.encrypted
  | .pageInfo i =>
    match Api.pageInfo d i, d.page i with
    | .ok pi, .ok p => .pageInfo pi.label pi.size.1 pi.size.2 (rotationToNat pi.rotation)
        (needsOf (Fonts.Missing.pageNeeds d.limits d.doc.withWindow p))
    | .error e, _ | _, .error e => pageError e
  | .render i zoom rot oc =>
    match rotationOfNat? rot with
    | none => .error .pageFailed s!"rotation must be 0–3 quarter turns (got {rot})"
    | some r =>
      match d.page i with
      | .error e => pageError e
      | .ok p =>
        if zoom ≤ 0 then pageError (.badZoom zoom)
        else
          match (Raster.Glyph.renderDocPagePartial d.limits d.doc p zoom r
              (Filter.Budget.init d.limits) (subst := subst) (oc := oc)).1 with
          | .ok r => .image r.image.w r.image.h r.image.data (!r.exceeded)
          | .error e => pageError (.pdf e)
  | .text i withAnnots =>
    match Api.pageText d i { withAnnots } with
    | .ok t => .text t.text (t.glyphs.toList.map glyph)
    | .error e => pageError e
  | .outline => .outline ((Api.outline d).map fun it =>
      { title := it.title, depth := it.depth, target := target it.target, count := it.count })
  | .links i =>
    match Api.pageLinks d i with
    | .ok ls => .links (ls.map fun l => { rect := l.rect, target := target l.target })
    | .error e => pageError e
  | .pageIndex i oc =>
    match d.page i with
    | .error e => pageError e
    | .ok p =>
      match pageIndexOf d.limits d.doc p oc with
      | .ok ix => .pageIndex (ix.cells.toList.map cell) ix.lineDirs.toList ix.hidden.toList
      | .error m => .error .pageFailed m
  | .viewLinks i =>
    match d.page i with
    | .error e => pageError e
    | .ok _ => .viewLinks ((App.Links.pageLinks d.doc d.limits i).toList.map fun l =>
        { box := l.box, action := action l.action })
  | .renderRegion i zoom rot oc x y w h =>
    (answerRegion d subst (Filter.Budget.init d.limits) none ⟨i, zoom, rot, oc⟩ x y w h).2.1
  | .docFacts => .docFacts (factsOf d)
  | .attachment i => attachmentOf d.limits d.doc.withWindow i
  | .saveBuild s date seed => saveBuildOf d.limits d.doc.withWindow s date seed
  | .strictCheck b s p => strictCheckOf d.limits b s p
  | .preview s date => previewOf d.limits d.doc.withWindow s date
  | .openDoc .. | .openDocUser .. | .quit => .error .malformed "unreachable"

/-- **Threading the request's budget changes no answer**: from `requestBudget` the worker
answers exactly as before task 12.3b (a fresh budget per call), so the `worker` suite's byte
equality with the in-process calls still holds. -/
theorem answerDocB_init (d : Api.Document) (subst : Raster.Subst.SubstFonts) (req : Request) :
    answerDocB d subst (requestBudget d.limits) req = answerDoc d subst req := by
  cases req <;> rfl

/-- Answer one request, updating the state (pure: no file, network or environment access).
Documents open under `limits` (the startup configuration's). Task 12.3b: the request's one
decode budget (`requestBudget`) is made here and threaded through it (`answerDocB`). Task
16.11: a region request goes through the prepared-page cache (`answerRegion`, with the same
request budget); `openDoc` drops the cache. Task 29.7b: `strictCheck` needs no open document and
leaves the state alone. -/
def answer (st : State) (req : Request) (limits : Limits := {}) : State × Response :=
  match req with
  | .openDoc bytes allowRepair =>
    match Api.openBytes bytes { allowRepair, limits } with
    | .error e => ({ st with doc := none, prepared := none }, .error .openFailed e.openMessage)
    | .ok d => ({ st with doc := some d, prepared := none },
        .docInfo d.pageCount d.repaired d.encrypted)
  | .openDocUser bytes password =>
    match Api.openBytesUser bytes password limits with
    | .error _ =>
      ({ st with doc := none, prepared := none }, .error .openFailed "authenticated open failed")
    | .ok d => ({ st with doc := some d, prepared := none },
        .docInfo d.pageCount d.repaired d.encrypted)
  | .quit => (st, .bye)
  | .strictCheck b s p => (st, strictCheckOf limits b s p)
  | .renderRegion i zoom rot oc x y w h =>
    match st.doc with
    | none => (st, .error .noDocument "no document is open")
    | some d =>
      let a := answerRegion d st.subst (requestBudget d.limits) st.prepared ⟨i, zoom, rot, oc⟩
        x y w h
      ({ st with prepared := a.1, prepares := st.prepares + a.2.2 }, a.2.1)
  | _ =>
    match st.doc with
    | none => (st, .error .noDocument "no document is open")
    | some d => (st, answerDocB d st.subst (requestBudget d.limits) req)

/-- Failed user authentication clears any previous document. Even a document
already loaded by an ordinary open is unavailable to a subsequent info query. -/
theorem openDocUser_error (st : State) (bytes password : ByteArray) (limits : Limits)
    {e : Api.Error} (h : Api.openBytesUser bytes password limits = .error e) :
    let result := answer st (.openDocUser bytes password) limits
    result.1.doc = none ∧
    result.2 = .error .openFailed "authenticated open failed" ∧
    (answer result.1 .info limits).2 = .error .noDocument "no document is open" := by
  simp [answer, h]

/-- **`strictCheck` depends on nothing the worker did before**: the same answer in every state, and
the state stays as it is. -/
theorem answer_strictCheck (st : State) (b : ByteArray) (s : Protocol.StoreFacts)
    (p : Protocol.PlanFacts) (limits : Limits) :
    answer st (.strictCheck b s p) limits = (st, strictCheckOf limits b s p) := rfl

/-- The answers to `saveBuild` and `preview` on the open document (the call window the worker opens
changes no value). -/
theorem answer_save (st : State) (d : Api.Document) (hd : st.doc = some d) (s : Protocol.StoreFacts)
    (date : String) (seed : ByteArray) (limits : Limits) :
    (answer st (.saveBuild s date seed) limits).2 = saveBuildOf d.limits d.doc s date seed ∧
      (answer st (.preview s date) limits).2 = previewOf d.limits d.doc s date := by
  simp only [answer, hd, answerDocB, Doc.Doc.withWindow_eq, and_self]

/-! ## The prepared-page cache changes no answer (task 16.11) -/

/-- The fresh preparation of key `k` on document `d` (from a full request budget), if it
succeeds. -/
def prepareKey (d : Api.Document) (subst : Raster.Subst.SubstFonts) (k : RegionKey) :
    Option Raster.Region.PreparedPage :=
  match rotationOfNat? k.rot, d.page k.page with
  | some r, .ok p =>
    (Raster.Region.prepareDocPage d.limits d.doc p k.zoom r (requestBudget d.limits)
      (subst := subst) (oc := k.oc)).1.toOption
  | _, _ => none

/-- **The cache invariant**: a kept preparation belongs to the open document and is exactly the
fresh preparation of its key. -/
def CacheOk (st : State) : Prop :=
  ∀ c, st.prepared = some c → ∃ d, st.doc = some d ∧ prepareKey d st.subst c.key = some c.pp

/-- The worker starts with no prepared page. -/
theorem cacheOk_init (subst : Raster.Subst.SubstFonts) : CacheOk { subst } := by
  intro c h; cases h

/-- Filtering keeps valid entries valid. -/
private theorem filter_valid {d : Api.Document} {subst : Raster.Subst.SubstFonts}
    {cache : Option Prepared} {k : RegionKey}
    (hc : ∀ c, cache = some c → prepareKey d subst c.key = some c.pp) :
    ∀ c, cache.filter (·.key == k) = some c →
      c.key = k ∧ prepareKey d subst c.key = some c.pp := by
  intro c h
  cases cache with
  | none => cases h
  | some c0 =>
    simp only [Option.filter] at h
    split at h
    · rename_i hk; cases h; exact ⟨beq_iff_eq.mp hk, hc _ rfl⟩
    · cases h

/-- A cache entry valid for `d` answers as the fresh preparation (the core of the theorems
below). -/
theorem answerRegion_cache (d : Api.Document) (subst : Raster.Subst.SubstFonts)
    (cache : Option Prepared) (k : RegionKey) (x y w h : Nat)
    (hc : ∀ c, cache = some c → prepareKey d subst c.key = some c.pp) :
    (answerRegion d subst (requestBudget d.limits) cache k x y w h).2.1 =
      (answerRegion d subst (requestBudget d.limits) none k x y w h).2.1 := by
  have hf := filter_valid (k := k) hc
  unfold answerRegion
  generalize cache.filter (·.key == k) = cf at hf
  rcases hr : rotationOfNat? k.rot with _ | r
  · rfl
  · rcases hp : d.page k.page with e | p
    · rfl
    · dsimp only
      split
      · rfl
      · split
        · rfl
        · cases cf with
          | none => rfl
          | some c =>
            obtain ⟨hk, hc'⟩ := hf c rfl
            rw [hk] at hc'
            simp only [prepareKey, hr, hp] at hc'
            dsimp only [Option.filter]
            revert hc'
            cases (Raster.Region.prepareDocPage d.limits d.doc p k.zoom r (requestBudget d.limits)
                (subst := subst) (oc := k.oc)).1 with
            | error e => intro h; cases h
            | ok pp => intro h; cases h; rfl

/-- What `answerRegion` keeps is a valid entry for `d`. -/
theorem answerRegion_keeps (d : Api.Document) (subst : Raster.Subst.SubstFonts)
    (cache : Option Prepared) (k : RegionKey) (x y w h : Nat)
    (hc : ∀ c, cache = some c → prepareKey d subst c.key = some c.pp) :
    ∀ c, (answerRegion d subst (requestBudget d.limits) cache k x y w h).1 = some c →
      prepareKey d subst c.key = some c.pp := by
  have hf := filter_valid (k := k) hc
  intro c
  unfold answerRegion
  generalize cache.filter (·.key == k) = cf at hf
  have hf' : cf = some c → prepareKey d subst c.key = some c.pp := fun h => (hf c h).2
  rcases hr : rotationOfNat? k.rot with _ | r
  · exact hf'
  · rcases hp : d.page k.page with e | p
    · exact hf'
    · dsimp only
      split
      · exact hf'
      · split
        · exact hf'
        · cases cf with
          | some c' => exact hf'
          | none =>
            dsimp only
            cases hpr : (Raster.Region.prepareDocPage d.limits d.doc p k.zoom r
                (requestBudget d.limits) (subst := subst) (oc := k.oc)).1 with
            | error e => intro h; cases h
            | ok pp =>
              intro h; cases h
              simp only [prepareKey, hr, hp, hpr, Except.toOption]

/-- The cache entries of a state with the invariant, for its open document `d`. -/
private theorem cacheOk_for {st : State} {d : Api.Document} (h : CacheOk st)
    (hd : st.doc = some d) :
    ∀ c, st.prepared = some c → prepareKey d st.subst c.key = some c.pp := by
  intro c hc
  obtain ⟨d', hd', hk⟩ := h c hc
  rw [hd] at hd'; cases hd'; exact hk

/-- **Every request keeps the cache invariant** (`openDoc` drops the entry; a region request
keeps a valid one or its own fresh preparation; the others leave the state alone). -/
theorem answer_cacheOk (st : State) (req : Request) (limits : Limits) (h : CacheOk st) :
    CacheOk (answer st req limits).1 := by
  cases req with
  | openDoc bytes allowRepair =>
    simp only [answer]
    split <;> (intro c hc; cases hc)
  | openDocUser bytes password =>
    simp only [answer]
    split <;> (intro c hc; cases hc)
  | quit => exact h
  | strictCheck => exact h
  | renderRegion i zoom rot oc x y w h' =>
    simp only [answer]
    split
    · exact h
    · rename_i d hd
      intro c hc
      exact ⟨d, hd, answerRegion_keeps d st.subst st.prepared ⟨i, zoom, rot, oc⟩ x y w h'
        (cacheOk_for h hd) c hc⟩
  | _ => simp only [answer]; split <;> exact h

/-- **The cache changes no answer**: under the invariant, every request gets the response it
would get with no prepared page kept. -/
theorem answer_cache_transparent (st : State) (req : Request) (limits : Limits) (h : CacheOk st) :
    (answer st req limits).2 = (answer { st with prepared := none } req limits).2 := by
  cases req with
  | renderRegion i zoom rot oc x y w h' =>
    simp only [answer]
    split
    · rfl
    · rename_i d hd
      exact answerRegion_cache d st.subst st.prepared ⟨i, zoom, rot, oc⟩ x y w h'
        (cacheOk_for h hd)
  | _ => simp only [answer]; try (split <;> rfl)

/-- **A region answer is the fresh one**: with no prepared page kept, the worker answers a
region request as `answerDocB` from the request's budget — the window check, then
`Region.prepareDocPage` and `Region.renderRegionPartial`. With `answer_cache_transparent`, the same
holds in every state reached from startup (`cacheOk_init`, `answer_cacheOk`). -/
theorem answer_region_fresh (st : State) (d : Api.Document) (hd : st.doc = some d)
    (i : Nat) (zoom : Rat) (rot : Nat) (oc : Option Doc.OptionalContent.State) (x y w h : Nat)
    (limits : Limits) :
    (answer { st with prepared := none } (.renderRegion i zoom rot oc x y w h) limits).2 =
      answerDocB d st.subst (requestBudget d.limits) (.renderRegion i zoom rot oc x y w h) := by
  simp only [answer, hd, answerDocB]

/-! ## The serve loop as an `App` program (task 17.2) -/

/-- What one round of the serve loop leaves: go on with a state, or stop with an exit status. -/
inductive Next where
  /-- Serve the next request with this state. -/
  | cont (st : State)
  /-- Stop with this exit status. -/
  | stop (code : UInt8)

/-- **One round of the serve loop**: read a frame (`Wire.stdinFrame`, cap
`Protocol.requestCap`), and either stop (end of input: 0, end of input inside a frame: 1, an
oversized header: answer `error .tooLong`, then 2) or answer it on stdout: a payload that does
not decode gets `error .malformed`; a decoded request first re-arms the CPU-time fence
(`Op.selfArmCpu`, task 12.3), runs the test hooks (`TestHooks.beforeRequest`), then is
answered purely (`answer`); `quit` stops with 0 after its answer. -/
def serveStep (limits : Limits) (stallMs spinMs : Nat) (st : State) : App Next :=
  App.bind (stdinFrame (Protocol.requestCap limits)) fun
  | .eof => pure (.stop 0)
  | .truncated _ => pure (.stop 1)
  | .tooLong len =>
    App.bind (stdoutWrite (Protocol.frameResponse limits (.error .tooLong
        s!"request of {len} bytes exceeds the cap of {Protocol.requestCap limits} bytes")))
      fun _ => pure (.stop 2)
  | .frame payload =>
    match Protocol.decodeBody Protocol.request payload with
    | .error e =>
      App.bind (stdoutWrite (Protocol.frameResponse limits (.error .malformed (reprStr e))))
        fun _ => pure (.cont st)
    | .ok req =>
      App.bind (App.op .selfArmCpu) fun _ =>
      App.bind (TestHooks.beforeRequest stallMs req spinMs st.stallOn) fun _ =>
      App.bind (App.lazy fun _ => answer st req limits) fun r =>
      App.bind (stdoutWrite (Protocol.frameResponse limits r.2)) fun _ =>
        match req with
        | .quit => pure (.stop 0)
        | _ => pure (.cont r.1)

/-- **The serve loop** for at most `fuel` requests, then the exit status (0 when the fuel runs
out, as at end of input). The fuel only makes the loop a finite-depth value that theorems can
unfold; the shipped worker runs `serveFuel` rounds. -/
def serveLoop (limits : Limits) (stallMs spinMs : Nat) : Nat → State → App UInt8
  | 0, _ => pure 0
  | fuel + 1, st => App.bind (serveStep limits stallMs spinMs st) fun
    | .cont st' => serveLoop limits stallMs spinMs fuel st'
    | .stop code => pure code

/-- The shipped worker's fuel: 2⁶⁴ requests (more than a worker can be sent; at one request
per nanosecond it lasts five centuries). -/
def serveFuel : Nat := 2 ^ 64

/-- **The worker after startup**: the serve loop from state `st`, then `exit` with its status.
The shipped worker runs `serve limits stallMs spinMs serveFuel { subst }`. -/
def serve (limits : Limits) (stallMs spinMs fuel : Nat) (st : State) : App Empty :=
  App.bind (serveLoop limits stallMs spinMs fuel st) fun code => App.exit code

/-! ## `worker_ops_stdio_only` -/

/-- **The operations the serve loop may issue**: one read of stdin, a write to stdout or stderr,
the monotonic clock, a sleep, exit, re-arming the CPU-time fence. -/
def Op.serveOp : {β : Type} → Op β → Bool
  | _, .readStdin _ | _, .writeStdout .. | _, .writeStderr .. | _, .monoNanos | _, .sleep _
  | _, .exit _ | _, .selfArmCpu => true
  | _, _ => false

/-- `Op.serveOp` as an operation predicate. -/
def ServeOp : OpPred := fun _ o => Op.serveOp o = true

/-- A serve-loop operation starts no thread and installs no handler. -/
theorem serveOp_closed : ServeOp.Closed := by
  intro β o h
  cases o <;> simp_all [ServeOp, Op.serveOp, Op.spawned, Op.handlers]

/-- A serve-loop operation has capability `stdio`, `clock` or `lifecycle`. -/
theorem serveOp_cap (β : Type) (o : Op β) (h : ServeOp β o) :
    o.cap ∈ [.stdio, .clock, .lifecycle] := by
  cases o <;> simp_all [ServeOp, Op.serveOp, Op.cap]

/-- The reads of `Wire.stdinExact` are serve-loop operations. -/
theorem stdinExactGo_allOps (n fuel : Nat) (buf : ByteArray) :
    App.AllOps ServeOp (stdinExactGo n fuel buf) := by
  induction fuel generalizing buf with
  | zero => exact trivial
  | succ fuel ih =>
    simp only [stdinExactGo]
    split
    · refine ⟨rfl, fun chunk => ?_⟩
      try dsimp only
      split
      · trivial
      · exact ih _
    · trivial

/-- `Wire.stdinFrame` issues only serve-loop operations. -/
theorem stdinFrame_allOps (cap : Nat) : App.AllOps ServeOp (stdinFrame cap) := by
  simp only [stdinFrame, App.AllOps]
  refine ⟨stdinExactGo_allOps _ _ _, fun hdr => ?_⟩
  split
  · trivial
  · split
    · trivial
    · split
      · trivial
      · exact ⟨stdinExactGo_allOps _ _ _, fun body => by (try dsimp only); split <;> exact trivial⟩

/-- The test hooks issue only serve-loop operations (`sleep`, `monoNanos`). -/
theorem beforeRequest_allOps (stallMs : Nat) (req : Request) (spinMs : Nat)
    (stallOn : List String) :
    App.AllOps ServeOp (TestHooks.beforeRequest stallMs req spinMs stallOn) := by
  have spinGo : ∀ d fuel, App.AllOps ServeOp (TestHooks.spinGo d fuel) := by
    intro d fuel
    induction fuel with
    | zero => exact trivial
    | succ fuel ih =>
      simp only [TestHooks.spinGo, App.AllOps]
      exact ⟨rfl, fun now => by (try dsimp only); split; exact ih; exact trivial⟩
  unfold TestHooks.beforeRequest
  refine ⟨?_, fun _ => ?_⟩
  · split
    · show Op.serveOp (Op.sleep _) = true; simp [Op.serveOp]
    · exact trivial
  · split
    · exact ⟨rfl, fun _ => spinGo _ _⟩
    · exact trivial

/-- One round issues only serve-loop operations. -/
theorem serveStep_allOps (limits : Limits) (stallMs spinMs : Nat) (st : State) :
    App.AllOps ServeOp (serveStep limits stallMs spinMs st) := by
  simp only [serveStep, App.AllOps]
  refine ⟨stdinFrame_allOps _, fun inc => ?_⟩
  cases inc with
  | eof | truncated => trivial
  | tooLong len => exact ⟨rfl, fun _ => trivial⟩
  | frame payload =>
    simp only
    split
    · exact ⟨rfl, fun _ => trivial⟩
    · refine ⟨rfl, fun _ => ⟨beforeRequest_allOps _ _ _ _, fun _ =>
        ⟨⟨trivial, fun _ => trivial⟩, fun _ => ⟨rfl, fun _ => ?_⟩⟩⟩⟩
      split <;> trivial

/-- The serve loop, for any fuel and state, issues only serve-loop operations. -/
theorem serveLoop_allOps (limits : Limits) (stallMs spinMs fuel : Nat) (st : State) :
    App.AllOps ServeOp (serveLoop limits stallMs spinMs fuel st) := by
  induction fuel generalizing st with
  | zero => exact trivial
  | succ fuel ih =>
    simp only [serveLoop, App.AllOps]
    refine ⟨serveStep_allOps _ _ _ _, fun nx => ?_⟩
    cases nx with
    | cont st' => exact ih st'
    | stop => trivial

/-- **`worker_ops_stdio_only`** (Decisions 17.1 §5): the worker after startup, `serve`, for
every startup configuration (`limits`, the test hooks' `stallMs`/`spinMs`), every fuel and
every state (the open document, the substitute fonts):
1. as a program tree, every operation node, for every result of every operation before it
   (so for every input on stdin), is a serve-loop operation (`Op.serveOp`: `readStdin`,
   `writeStdout`, `writeStderr`, `monoNanos`, `sleep`, `exit`, `selfArmCpu`);
2. in the model semantics, under any monitor configuration and for every oracle (every input),
   every event of every reachable trace is an operation with capability `stdio`, `clock` or
   `lifecycle` (no callback, no file, worker, UI, environment or randomness operation). -/
theorem worker_ops_stdio_only (limits : Limits) (stallMs spinMs fuel : Nat) (st : State) :
    App.AllOps ServeOp (serve limits stallMs spinMs fuel st) ∧
    ∀ (mc : MonitorConfig) (c : Effect.Config),
      App.Reach mc (serve limits stallMs spinMs fuel st) c →
      ∀ e ∈ c.trace, e.cap = .stdio ∨ e.cap = .clock ∨ e.cap = .lifecycle := by
  have hp : App.AllOps ServeOp (serve limits stallMs spinMs fuel st) := by
    simp only [serve, App.AllOps]
    exact ⟨serveLoop_allOps _ _ _ _ _, fun code => (App.allOps_exit code).2 rfl⟩
  refine ⟨hp, fun mc c hr e he => ?_⟩
  have := App.reach_caps serveOp_closed _ serveOp_cap hp hr e he
  simpa using this

end LeanPdf.Shell.Worker.Serve
