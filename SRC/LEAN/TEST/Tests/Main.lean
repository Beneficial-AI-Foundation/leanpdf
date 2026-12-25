import LeanPdf
import Tests.Golden
import Tests.Adversarial
import Tests.Scaling
import Tests.XrefViews
import Tests.FlateRoundTrip
import Tests.StreamsView
import Tests.Bombs
import Tests.PagesView
import Tests.Crypt
import Tests.SvgView
import Tests.TextView
import Tests.FontIdentity
import Tests.RasterGeom
import Tests.CFFText
import Tests.RasterFill
import Tests.RasterFillSpec
import Tests.RasterClip
import Tests.RasterStroke
import Tests.RasterStrokeSpec
import Tests.TextLayout
import Tests.TextUnicode
import Tests.RasterGlyph
import Tests.RasterGlyphSpec
import Tests.RasterComposite
import Tests.RasterSubst
import Tests.RasterType3Fax
import Tests.WriteIncremental
import Tests.WriteAnnots
import Tests.RunCache
import Tests.Xfdf
import Tests.RasterDCTScale
import Tests.RasterImage
import Tests.RasterTransparency
import Tests.RasterShading
import Tests.RasterTiling
import Tests.RasterTxFast
import Tests.Annot
import Tests.DCT
import Tests.JPX
import Tests.JBIG2Sampling
import Tests.JBIG2Routing
import Tests.JBIG2
import Tests.JPXTint
import Tests.OpenSettings
import Tests.OptionalContent
import Tests.Attachments
import Tests.WriteConfidentiality
import Tests.CappedRead
import Tests.Worker
import Tests.WorkerConfinement
import Tests.WorkerStop
import Tests.Effect
import Tests.WorkerEffect
import Tests.InspectEffect
import Tests.SaveRoles
import Tests.NoteCancel
import Tests.PrevCycleBudget
import Tests.UriShown
import Tests.NoteModes
import Tests.FfiMarksNotes
import Tests.RegionRender
import Tests.DictKeys

/-!
# Test runner

Shared registry: test suites are registered in `suites` (the orchestrator adds lines).
-/

namespace LeanPdf.Tests

/-- A named test suite returning the number of failures. -/
structure Suite where
  name : String
  run : IO Nat

/-- Registered test suites. -/
def suites : List Suite :=
  [ { name := "smoke", run := do
        let l := LeanPdf.Limits.default
        return if l.maxXObjectDepth == 32 then 0 else 1 },
    { name := "golden", run := LeanPdf.Tests.Golden.run },
    { name := "adversarial", run := LeanPdf.Tests.Adversarial.run },
    { name := "scaling", run := LeanPdf.Tests.Scaling.run },
    { name := "xref-views", run := LeanPdf.Tests.XrefViews.run },
    { name := "flate-roundtrip", run := LeanPdf.Tests.FlateRoundTrip.run },
    { name := "streams-view", run := LeanPdf.Tests.StreamsView.run },
    { name := "bombs", run := LeanPdf.Tests.Bombs.run },
    { name := "pages-view", run := LeanPdf.Tests.PagesView.run },
    { name := "crypt", run := LeanPdf.Tests.Crypt.run },
    { name := "svg-view", run := LeanPdf.Tests.SvgView.run },
    { name := "text-view", run := LeanPdf.Tests.TextView.run },
    { name := "font-identity", run := LeanPdf.Tests.FontIdentity.run },
    { name := "raster-geom", run := LeanPdf.Tests.RasterGeom.run },
    { name := "cff-text", run := LeanPdf.Tests.CFFText.run },
    { name := "raster-fill", run := LeanPdf.Tests.RasterFill.run },
    { name := "raster-fill-spec", run := LeanPdf.Tests.RasterFillSpec.run },
    { name := "raster-clip", run := LeanPdf.Tests.RasterClip.run },
    { name := "raster-stroke", run := LeanPdf.Tests.RasterStroke.run },
    { name := "raster-stroke-spec", run := LeanPdf.Tests.RasterStrokeSpec.run },
    { name := "text-layout", run := LeanPdf.Tests.TextLayout.run },
    { name := "text-unicode", run := LeanPdf.Tests.TextUnicode.run },
    { name := "raster-glyph", run := LeanPdf.Tests.RasterGlyph.run },
    { name := "raster-glyph-spec", run := LeanPdf.Tests.RasterGlyphSpec.run },
    { name := "raster-composite", run := LeanPdf.Tests.RasterComposite.run },
    { name := "raster-subst", run := LeanPdf.Tests.RasterSubst.run },
    { name := "raster-type3-fax", run := LeanPdf.Tests.RasterType3Fax.run },
    { name := "write-incremental", run := LeanPdf.Tests.WriteIncremental.run },
    { name := "write-annots", run := LeanPdf.Tests.WriteAnnots.run },
    { name := "run-cache", run := LeanPdf.Tests.RunCache.run },
    { name := "xfdf", run := LeanPdf.Tests.Xfdf.run },
    { name := "raster-dct-scale", run := LeanPdf.Tests.RasterDCTScale.run },
    { name := "raster-image", run := LeanPdf.Tests.RasterImage.run },
    { name := "raster-transparency", run := LeanPdf.Tests.RasterTransparency.run },
    { name := "raster-shading", run := LeanPdf.Tests.RasterShading.run },
    { name := "raster-tiling", run := LeanPdf.Tests.RasterTiling.run },
    { name := "raster-tx-fast", run := LeanPdf.Tests.RasterTxFast.run },
    { name := "annot", run := LeanPdf.Tests.Annot.run },
    { name := "dct", run := LeanPdf.Tests.DCT.run },
    { name := "jpx", run := LeanPdf.Tests.JPX.run },
    { name := "jbig2-sampling", run := LeanPdf.Tests.JBIG2Sampling.run },
    { name := "jbig2-routing", run := LeanPdf.Tests.JBIG2Routing.run },
    { name := "jbig2", run := LeanPdf.Tests.JBIG2.run },
    { name := "jpx-tint", run := LeanPdf.Tests.JPXTint.run },
    { name := "open-settings", run := LeanPdf.Tests.OpenSettings.run },
    { name := "optional-content", run := LeanPdf.Tests.OptionalContent.run },
    { name := "attachments", run := LeanPdf.Tests.Attachments.run },
    { name := "write-confidentiality", run := LeanPdf.Tests.WriteConfidentiality.run },
    { name := "capped-read", run := LeanPdf.Tests.CappedRead.run },
    { name := "worker", run := LeanPdf.Tests.Worker.run },
    { name := "worker-confinement", run := LeanPdf.Tests.WorkerConfinement.run },
    { name := "effect", run := LeanPdf.Tests.Effect.run },
    { name := "worker-effect", run := LeanPdf.Tests.WorkerEffect.run },
    { name := "inspect-effect", run := LeanPdf.Tests.InspectEffect.run },
    { name := "save-roles", run := LeanPdf.Tests.SaveRoles.run },
    { name := "note-cancel", run := LeanPdf.Tests.NoteCancel.run },
    { name := "prev-cycle-budget", run := LeanPdf.Tests.PrevCycleBudget.run },
    { name := "worker-stop", run := LeanPdf.Tests.WorkerStop.run },
    { name := "uri-shown", run := LeanPdf.Tests.UriShown.run },
    { name := "note-modes", run := LeanPdf.Tests.NoteModes.run },
    { name := "ffi-marks-notes", run := LeanPdf.Tests.FfiMarksNotes.run },
    { name := "region-render", run := LeanPdf.Tests.RegionRender.run },
    { name := "dict-keys", run := LeanPdf.Tests.DictKeys.run } ]

end LeanPdf.Tests

namespace LeanPdf.Tests

/-- The environment variable naming suites not to run: comma-separated suite names (task 20.3).
The Windows CI job used it until task 20.5 made every suite pass there; no workflow sets it now,
and it stays for local use. Each skipped suite is printed by
name; an unknown name is an error, so a stale list cannot hide a renamed suite. -/
def skipEnvVar : String := "LEANPDF_TEST_SKIP"

/-- The suite names in a `LEANPDF_TEST_SKIP` value (comma-separated, blanks ignored). -/
def parseSkip (v : String) : List String :=
  (v.splitOn ",").map (·.trimAscii.toString) |>.filter (!·.isEmpty)

#guard parseSkip "" == [] && parseSkip " worker, worker-stop ,," == ["worker", "worker-stop"]

end LeanPdf.Tests

def main : IO UInt32 := do
  let skip := LeanPdf.Tests.parseSkip ((← IO.getEnv LeanPdf.Tests.skipEnvVar).getD "")
  let unknown := skip.filter fun n => !LeanPdf.Tests.suites.any (·.name == n)
  unless unknown.isEmpty do
    IO.eprintln s!"{LeanPdf.Tests.skipEnvVar}: no such suite: {", ".intercalate unknown}"
    return 1
  let mut failures := 0
  for s in LeanPdf.Tests.suites do
    if skip.contains s.name then
      IO.println s!"[SKIP] {s.name} (skipped by {LeanPdf.Tests.skipEnvVar})"
      continue
    let f ← s.run
    IO.println s!"[{if f == 0 then "PASS" else "FAIL"}] {s.name} ({f} failures)"
    failures := failures + f
  unless skip.isEmpty do
    IO.println s!"skipped {skip.length} suite(s) by {LeanPdf.Tests.skipEnvVar}: {", ".intercalate skip}"
  return if failures == 0 then 0 else 1
