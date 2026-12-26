import LeanPdf.Shell.Worker.Serve
import LeanPdf.Core.Raster.Region
import LeanPdf.Core.Annot
import LeanPdf.Core.Doc.Attachments

/-!
# The viewer's in-process fallback (task 29.9; from tasks 13.14a and 13.16)

Plan.md §6 Phase 12 ("Restricted, stoppable document worker"); ledger Decision D31 and P0 (a) of
Phase 29. The confined document worker reads every document the Tk viewer opens. Release builds
have no in-process fallback: without a worker the viewer refuses the open and says why, as the
macOS app does.

* `Ops`: what the viewer can do in its own process when it is allowed to: open (with the facts of
  the document), outline, page render, window render, page text, links, the fonts a page needs, an
  attachment's bytes, the bytes of a save and the preview of edited saved marks (task 29.10). The
  viewer calls these only through the record it is given, never by name.
* `InProcess.ops`: the only record of them.

The record reaches the viewer in its hooks (`Viewer.Hooks.fallback`). Only the development
executable `viewer-dev` (`SRC/LEAN/APPS/LeanPdfViewerDev.lean`) passes it, and `viewer-test` when
its smoke test asks for the same (`LEANPDF_VIEWER_TEST_FALLBACK=1`). The release `viewer` passes
empty hooks, so no variable or argument can switch it to in-process work, and its `main` does not
refer to `InProcess`. Allowing the fallback in releases would be one argument in
`SRC/LEAN/APPS/LeanPdfViewer.lean`.
-/

namespace LeanPdf.Shell.App.Fallback

open LeanPdf

/-- **The in-process document operations** of the Tk viewer's fallback: pure functions on this
process's parse (`Viewer.State.parsed`, made by `openDoc`). The viewer evaluates them. -/
structure Ops where
  /-- Opens `bytes` (the repair path allowed, as the worker's `openDoc` from the viewer): the parsed
  document and its facts (the worker's own `Serve.factsOf`), or the sentence to show. -/
  openDoc : Limits → ByteArray → Except String (Core.Doc.Doc × Worker.Protocol.DocFacts)
  /-- The outline entries (`Links.outlineEntries`). -/
  outline : Limits → Core.Doc.Doc → Array Links.Entry
  /-- Renders page `p` at a zoom and user rotation with a fresh budget, the substitute fonts and a
  layers state (`Glyph.renderDocPagePartial`, the worker's call). -/
  render : Limits → Core.Doc.Doc → Nat → Rat → Core.Doc.Rotation → Core.Raster.Subst.SubstFonts →
    Option Core.Doc.OptionalContent.State → Except Error Core.Raster.Glyph.PageRender
  /-- Renders the window `(x, y, w, h)` of page `p` (`Region.prepareDocPage`, then
  `renderRegionPartial`). -/
  region : Limits → Core.Doc.Doc → Nat → Rat → Core.Doc.Rotation → Core.Raster.Subst.SubstFonts →
    Option Core.Doc.OptionalContent.State → Nat → Nat → Nat → Nat →
    Except Error Core.Raster.Glyph.PageRender
  /-- The text index of page `p` under a layers state (`Annot.extractDocPageAnnots`). -/
  pageText : Limits → Core.Doc.Doc → Nat → Option Core.Doc.OptionalContent.State →
    Except String Select.PageIndex
  /-- The links of page `p` (`Links.pageLinks`). -/
  links : Limits → Core.Doc.Doc → Nat → Array Links.Link
  /-- The fonts page `p` needs from outside the file (`Fonts.Missing.pageNeeds`). -/
  fonts : Limits → Core.Doc.Doc → Nat → Fonts.Missing.Needs
  /-- The decoded bytes of an attachment (`Core.Doc.Attachments.decode`), or the error text. -/
  attachment : Limits → Core.Doc.Doc → Core.Doc.Attachments.Attachment → Except String ByteArray
  /-- A save's checked output, the marks read back and the number written or deleted (`Save.build`),
  with the date and the IV seed. -/
  build : Limits → Core.Doc.Doc → Marks.Store → String → ByteArray →
    Except String (ByteArray × List Marks.Mark × Nat)
  /-- The document with the changes of saved marks (`Save.preview`; `none`: there are none). -/
  preview : Limits → Core.Doc.Doc → Marks.Store → String → Except String (Option Core.Doc.Doc)

namespace InProcess

/-- The page render of the fallback (as the worker's `render`). -/
def render (limits : Limits) (doc : Core.Doc.Doc) (p : Nat) (zoom : Rat) (rot : Core.Doc.Rotation)
    (subst : Core.Raster.Subst.SubstFonts) (oc : Option Core.Doc.OptionalContent.State) :
    Except Error Core.Raster.Glyph.PageRender :=
  match doc.pages[p]? with
  | some page =>
    (Core.Raster.Glyph.renderDocPagePartial limits doc page zoom rot
      (Core.Filter.Budget.init limits) (subst := subst) (oc := oc)).1
  | none => .error (.malformed 0 "page index out of range")

/-- The window render of the fallback (as the worker's `renderRegion`). -/
def region (limits : Limits) (doc : Core.Doc.Doc) (p : Nat) (zoom : Rat) (rot : Core.Doc.Rotation)
    (subst : Core.Raster.Subst.SubstFonts) (oc : Option Core.Doc.OptionalContent.State)
    (x y w h : Nat) : Except Error Core.Raster.Glyph.PageRender :=
  match doc.pages[p]? with
  | some page =>
    match (Core.Raster.Region.prepareDocPage limits doc page zoom rot
        (Core.Filter.Budget.init limits) (subst := subst) (oc := oc)).1 with
    | .ok pp => Core.Raster.Region.renderRegionPartial pp x y w h
    | .error e => .error e
  | none => .error (.malformed 0 "page index out of range")

/-- The text index of page `p` (as the worker's `pageIndex`). -/
def pageText (limits : Limits) (doc : Core.Doc.Doc) (p : Nat)
    (oc : Option Core.Doc.OptionalContent.State) : Except String Select.PageIndex :=
  match doc.pages[p]? with
  | none => .error "page index out of range"
  | some page =>
    match (Core.Annot.extractDocPageAnnots limits doc page (Core.Filter.Budget.init limits)
        (oc := oc)).1 with
    | .ok pt => .ok (Select.PageIndex.ofText pt)
    | .error e => .error (renderError e)

/-- The fonts page `p` needs from outside the file (as the worker's `pageInfo`). -/
def fonts (limits : Limits) (doc : Core.Doc.Doc) (p : Nat) : Fonts.Missing.Needs :=
  match doc.pages[p]? with
  | some page => Fonts.Missing.pageNeeds limits doc page
  | none => {}

/-- The open of the fallback (as the worker's `openDoc`, then its `docFacts`). -/
def openDoc (limits : Limits) (bytes : ByteArray) :
    Except String (Core.Doc.Doc × Worker.Protocol.DocFacts) :=
  match Api.openBytes bytes { limits } with
  | .ok d => .ok (d.doc, Worker.Serve.factsOf d)
  | .error e => .error e.openMessage

/-- **The record of the in-process operations.** -/
def ops : Ops where
  openDoc := openDoc
  outline := fun limits doc => (Links.outlineEntries doc limits).toArray
  render := render
  region := region
  pageText := pageText
  links := fun limits doc p => Links.pageLinks doc limits p
  fonts := fonts
  attachment := fun limits doc a => (Core.Doc.Attachments.decode doc limits a).mapError renderError
  build := Save.build
  preview := Save.preview

end InProcess

end LeanPdf.Shell.App.Fallback
