import SafePdf
import Tests.Golden
import Tests.Adversarial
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
import Tests.PrevCycleBudget
import Tests.UriShown

/-!
# Test runner

Shared registry: test suites are registered in `suites` (the orchestrator adds lines).
-/

namespace SafePdf.Tests

/-- A named test suite returning the number of failures. -/
structure Suite where
  name : String
  run : IO Nat

/-- Registered test suites. -/
def suites : List Suite :=
  [ { name := "smoke", run := do
        let l := SafePdf.Limits.default
        return if l.maxXObjectDepth == 32 then 0 else 1 },
    { name := "golden", run := SafePdf.Tests.Golden.run },
    { name := "adversarial", run := SafePdf.Tests.Adversarial.run },
    { name := "xref-views", run := SafePdf.Tests.XrefViews.run },
    { name := "flate-roundtrip", run := SafePdf.Tests.FlateRoundTrip.run },
    { name := "streams-view", run := SafePdf.Tests.StreamsView.run },
    { name := "bombs", run := SafePdf.Tests.Bombs.run },
    { name := "pages-view", run := SafePdf.Tests.PagesView.run },
    { name := "crypt", run := SafePdf.Tests.Crypt.run },
    { name := "svg-view", run := SafePdf.Tests.SvgView.run },
    { name := "text-view", run := SafePdf.Tests.TextView.run },
    { name := "font-identity", run := SafePdf.Tests.FontIdentity.run },
    { name := "raster-geom", run := SafePdf.Tests.RasterGeom.run },
    { name := "cff-text", run := SafePdf.Tests.CFFText.run },
    { name := "raster-fill", run := SafePdf.Tests.RasterFill.run },
    { name := "raster-fill-spec", run := SafePdf.Tests.RasterFillSpec.run },
    { name := "raster-clip", run := SafePdf.Tests.RasterClip.run },
    { name := "raster-stroke", run := SafePdf.Tests.RasterStroke.run },
    { name := "raster-stroke-spec", run := SafePdf.Tests.RasterStrokeSpec.run },
    { name := "text-layout", run := SafePdf.Tests.TextLayout.run },
    { name := "text-unicode", run := SafePdf.Tests.TextUnicode.run },
    { name := "raster-glyph", run := SafePdf.Tests.RasterGlyph.run },
    { name := "raster-glyph-spec", run := SafePdf.Tests.RasterGlyphSpec.run },
    { name := "raster-composite", run := SafePdf.Tests.RasterComposite.run },
    { name := "raster-subst", run := SafePdf.Tests.RasterSubst.run },
    { name := "raster-type3-fax", run := SafePdf.Tests.RasterType3Fax.run },
    { name := "write-incremental", run := SafePdf.Tests.WriteIncremental.run },
    { name := "write-annots", run := SafePdf.Tests.WriteAnnots.run },
    { name := "run-cache", run := SafePdf.Tests.RunCache.run },
    { name := "xfdf", run := SafePdf.Tests.Xfdf.run },
    { name := "raster-dct-scale", run := SafePdf.Tests.RasterDCTScale.run },
    { name := "raster-image", run := SafePdf.Tests.RasterImage.run },
    { name := "raster-transparency", run := SafePdf.Tests.RasterTransparency.run },
    { name := "raster-shading", run := SafePdf.Tests.RasterShading.run },
    { name := "raster-tiling", run := SafePdf.Tests.RasterTiling.run },
    { name := "raster-tx-fast", run := SafePdf.Tests.RasterTxFast.run },
    { name := "annot", run := SafePdf.Tests.Annot.run },
    { name := "dct", run := SafePdf.Tests.DCT.run },
    { name := "jpx", run := SafePdf.Tests.JPX.run },
    { name := "jpx-tint", run := SafePdf.Tests.JPXTint.run },
    { name := "open-settings", run := SafePdf.Tests.OpenSettings.run },
    { name := "optional-content", run := SafePdf.Tests.OptionalContent.run },
    { name := "attachments", run := SafePdf.Tests.Attachments.run },
    { name := "write-confidentiality", run := SafePdf.Tests.WriteConfidentiality.run },
    { name := "capped-read", run := SafePdf.Tests.CappedRead.run },
    { name := "worker", run := SafePdf.Tests.Worker.run },
    { name := "worker-confinement", run := SafePdf.Tests.WorkerConfinement.run },
    { name := "effect", run := SafePdf.Tests.Effect.run },
    { name := "worker-effect", run := SafePdf.Tests.WorkerEffect.run },
    { name := "inspect-effect", run := SafePdf.Tests.InspectEffect.run },
    { name := "save-roles", run := SafePdf.Tests.SaveRoles.run },
    { name := "prev-cycle-budget", run := SafePdf.Tests.PrevCycleBudget.run },
    { name := "worker-stop", run := SafePdf.Tests.WorkerStop.run },
    { name := "uri-shown", run := SafePdf.Tests.UriShown.run } ]

end SafePdf.Tests

namespace SafePdf.Tests

/-- The environment variable naming suites not to run: comma-separated suite names (task 20.3).
Set only by the Windows CI job (`.github/workflows/windows.yml`) for the suites that need the
Windows worker confinement (task 20.4); task 20.5 removes it. Each skipped suite is printed by
name; an unknown name is an error, so a stale list cannot hide a renamed suite. -/
def skipEnvVar : String := "SAFEPDF_TEST_SKIP"

/-- The suite names in a `SAFEPDF_TEST_SKIP` value (comma-separated, blanks ignored). -/
def parseSkip (v : String) : List String :=
  (v.splitOn ",").map (·.trimAscii.toString) |>.filter (!·.isEmpty)

#guard parseSkip "" == [] && parseSkip " worker, worker-stop ,," == ["worker", "worker-stop"]

end SafePdf.Tests

def main : IO UInt32 := do
  let skip := SafePdf.Tests.parseSkip ((← IO.getEnv SafePdf.Tests.skipEnvVar).getD "")
  let unknown := skip.filter fun n => !SafePdf.Tests.suites.any (·.name == n)
  unless unknown.isEmpty do
    IO.eprintln s!"{SafePdf.Tests.skipEnvVar}: no such suite: {", ".intercalate unknown}"
    return 1
  let mut failures := 0
  for s in SafePdf.Tests.suites do
    if skip.contains s.name then
      IO.println s!"[SKIP] {s.name} (skipped by {SafePdf.Tests.skipEnvVar})"
      continue
    let f ← s.run
    IO.println s!"[{if f == 0 then "PASS" else "FAIL"}] {s.name} ({f} failures)"
    failures := failures + f
  unless skip.isEmpty do
    IO.println s!"skipped {skip.length} suite(s) by {SafePdf.Tests.skipEnvVar}: {", ".intercalate skip}"
  return if failures == 0 then 0 else 1
