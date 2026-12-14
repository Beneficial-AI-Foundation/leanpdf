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
When a page's text is extracted successfully with notes and other annotations left out, the characters handed back are exactly those obtained by reading the drawing list and font table handed back with them. Agreement with a separately drawn image of the page, and which text is marked invisible, are not part of this statement.
(primary-spec)
-/
def pageText_glyphs : Prop :=
  ∀ {d : Api.Document} {i : Nat} {o : Api.TextOptions} {t : Api.PageText},
    o.withAnnots = false → Api.pageText d i o = .ok t →
    t.core.glyphs = Text.extractItems t.core.fonts t.core.items.toList

/--PRIMARY SPEC
Every character extracted from a page's drawing list records which piece of drawn text it came from, and reading that piece again gives back the same character at the recorded position. Tracing it further back, to the bytes of the instruction in the PDF file, is not covered.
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
Every hit that Find reports is a real match: at the reported position, the text being searched holds exactly the characters searched for, within its bounds. It does not promise that every match is found. It holds for whatever text the search is given; that the viewer gives it the page's extracted text is wiring in the unverified shell, not covered.
(primary-spec)
-/
def findAll_sound : Prop :=
  ∀ {hay : Array (Char × Nat)} {q : Array Char} {k : Nat},
    k ∈ Shell.App.Select.findAll hay q →
    k + q.size ≤ hay.size ∧ ∀ j, j < q.size → (hay[k + j]?).map Prod.fst = q[j]?

end SafePdfSpec
