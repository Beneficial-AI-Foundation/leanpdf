import SPECS_FOR_HUMANS.Correctness.TextAndSearch

/-!
# Proofs: Correctness, text, search and copy

Plan.md §10; the VeriApps Guide's Appendix C.3.1: each spec of
`SPECS_FOR_HUMANS.Correctness.TextAndSearch`
is proved here under the same name, in namespace `SafePdf.Proofs`, by the existing theorem
it restates (no re-proof). Ledger task 19.3c, Decisions 19.3.
-/

namespace SafePdf.Proofs

/-- `SafePdfSpec.pageText_glyphs` holds: it is `SafePdf.Api.pageText_glyphs`. -/
theorem pageText_glyphs : SafePdfSpec.pageText_glyphs := @SafePdf.Api.pageText_glyphs

/-- `SafePdfSpec.glyph_provenance` holds: it is `SafePdf.Api.glyph_provenance`. -/
theorem glyph_provenance : SafePdfSpec.glyph_provenance := @SafePdf.Api.glyph_provenance

/-- `SafePdfSpec.glyph_codes` holds: it is `SafePdf.Api.glyph_codes`. -/
theorem glyph_codes : SafePdfSpec.glyph_codes := @SafePdf.Api.glyph_codes

/-- `SafePdfSpec.findAll_sound` holds: it is `SafePdf.Shell.App.Select.findAll_sound`. -/
theorem findAll_sound : SafePdfSpec.findAll_sound := @SafePdf.Shell.App.Select.findAll_sound

end SafePdf.Proofs
