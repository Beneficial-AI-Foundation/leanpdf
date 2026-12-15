import SafePdf.Api
import SafePdf.Shell.App.Select

/-!
# Correctness: text, search and copy (primary specs)

Plan.md §4 C3/C6, §10; the VeriApps Guide's Appendix C.3.1 (each primary spec is a
`def … : Prop` directly after its PRIMARY SPEC docstring, proved under the same name in
`SafePdfProof.ForHumans.Correctness.TextAndSearch`). Ledger task 19.3c, Decisions 19.3.

Each statement is exactly that of an existing theorem: `pageText_glyphs`, `glyph_provenance`,
`glyph_codes` (`SafePdf.Api`) and `findAll_sound` (`SafePdf.Shell.App.Select`).
-/

namespace SafePdfSpec

open SafePdf SafePdf.Core

/--PRIMARY SPEC
When text extraction succeeds with annotations off, the returned core glyphs are exactly those
extracted from the drawing list and fonts produced by that text run. This concerns the core glyph
list of Api.pageText. The rendering worker's pageTextB equals the underlying Api.pageTextCore with
a fresh request budget by pageTextB_init. Search and copy use a separate page index with
annotations on, outside this theorem. It does not establish agreement with a separately rendered
image or identify invisible text.
(primary-spec)
-/
def pageText_glyphs : Prop :=
  ∀ {d : Api.Document} {i : Nat} {o : Api.TextOptions} {t : Api.PageText},
    o.withAnnots = false → Api.pageText d i o = .ok t →
    t.core.glyphs = Text.extractItems t.core.fonts t.core.items.toList

/--PRIMARY SPEC
Each glyph extracted from a drawing list records the text run it came from. Extracting that run
again at the recorded position gives exactly the same glyph. This holds for Text.extractItems and
Text.runGlyphs with the same font table. It does not establish that every text run contributes
glyphs or trace a glyph back to the instruction bytes in the PDF.
(primary-spec)
-/
def glyph_provenance : Prop :=
  ∀ (fonts : Text.FontTable) (items : List Content.DisplayItem) (g : Text.Glyph),
    g ∈ Text.extractItems fonts items →
    ∃ r clip, items[g.item]? = some (.glyphRun r clip) ∧
      (Text.runGlyphs fonts g.item r)[g.seq]? = some g

/--PRIMARY SPEC
Within one piece of drawn text, the extracted character codes joined together are exactly the bytes of that text, none dropped and none added. This is per piece and about raw character codes; turning codes into readable letters, the order across pieces and visibility are separate matters.
(primary-spec)
-/
def glyph_codes : Prop :=
  ∀ (fonts : Text.FontTable) (i : Nat) (r : Content.GlyphRun),
    ((Text.runGlyphs fonts i r).map Text.Glyph.code).flatten = (Text.strParts r.parts).flatten

/--PRIMARY SPEC
Each hit returned by the search routine is a real match within the character array it receives.
The theorem covers findAll. Both viewers use a page index with annotations on, with the macOS app
calling through its foreign function interface. They search a normalized copy built by normChars,
which lowercases ASCII and Latin-1 letters, drops leading whitespace, collapses whitespace runs to
one space and tags characters with their source cells. They map hits back to cells with hitRange.
No theorem establishes that these conversions are faithful or that findAll finds every match.
(primary-spec)
-/
def findAll_sound : Prop :=
  ∀ {hay : Array (Char × Nat)} {q : Array Char} {k : Nat},
    k ∈ Shell.App.Select.findAll hay q →
    k + q.size ≤ hay.size ∧ ∀ j, j < q.size → (hay[k + j]?).map Prod.fst = q[j]?

end SafePdfSpec
