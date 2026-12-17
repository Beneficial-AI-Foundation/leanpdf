import SPECS_FOR_HUMANS.Correctness.TextAndSearch

/-!
# Proofs: Correctness, text, search and copy

Plan.md §10; the VeriApps Guide's Appendix C.3.1: each spec of
`SPECS_FOR_HUMANS.Correctness.TextAndSearch`
is proved here under the same name, in namespace `LeanPdf.Proofs`, by the existing theorem
it restates (no re-proof). Ledger task 19.3c, Decisions 19.3.
-/

namespace LeanPdf.Proofs

/-- `LeanPdfSpec.pageText_glyphs` holds: it is `LeanPdf.Api.pageText_glyphs`. -/
theorem pageText_glyphs : LeanPdfSpec.pageText_glyphs := @LeanPdf.Api.pageText_glyphs

/-- `LeanPdfSpec.glyph_provenance` holds: it is `LeanPdf.Api.glyph_provenance`. -/
theorem glyph_provenance : LeanPdfSpec.glyph_provenance := @LeanPdf.Api.glyph_provenance

/-- `LeanPdfSpec.glyph_codes` holds: it is `LeanPdf.Api.glyph_codes`. -/
theorem glyph_codes : LeanPdfSpec.glyph_codes := @LeanPdf.Api.glyph_codes

/-- `LeanPdfSpec.findAll_sound` holds: it is `LeanPdf.Shell.App.Select.findAll_sound`. -/
theorem findAll_sound : LeanPdfSpec.findAll_sound := @LeanPdf.Shell.App.Select.findAll_sound

end LeanPdf.Proofs
