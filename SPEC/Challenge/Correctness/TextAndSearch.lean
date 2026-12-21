import Challenge.Definitions.SPECS_FOR_HUMANS.Correctness.TextAndSearch

namespace LeanPdf.Proofs

/-- When text extraction succeeds with annotations off, the returned core glyphs are exactly those extracted from the drawing list and fonts produced by that text run. This concerns the core glyph list of Api.pageText. The rendering worker's pageTextB equals the underlying Api.pageTextCore with a fresh request budget by pageTextB_init. Search and copy use a separate page index with annotations on, outside this theorem. It does not establish agreement with a separately rendered image or identify invisible text. -/
theorem pageText_glyphs : LeanPdfSpec.pageText_glyphs := sorry

/-- Each glyph extracted from a drawing list records the text run it came from. Extracting that run again at the recorded position gives exactly the same glyph. This holds for Text.extractItems and Text.runGlyphs with the same font table. It does not establish that every text run contributes glyphs or trace a glyph back to the instruction bytes in the PDF. -/
theorem glyph_provenance : LeanPdfSpec.glyph_provenance := sorry

/-- Within one piece of drawn text, the extracted character codes joined together are exactly the bytes of that text, none dropped and none added. This is per piece and about raw character codes; turning codes into readable letters, the order across pieces and visibility are separate matters. -/
theorem glyph_codes : LeanPdfSpec.glyph_codes := sorry

/-- Each hit returned by the search routine is a real match within the character array it receives. The theorem covers findAll. Both viewers use a page index with annotations on, with the macOS app calling through its foreign function interface. They search a normalized copy built by normChars, which lowercases ASCII and Latin-1 letters, drops leading whitespace, collapses whitespace runs to one space and tags characters with their source cells. They map hits back to cells with hitRange. No theorem establishes that these conversions are faithful or that findAll finds every match. -/
theorem findAll_sound : LeanPdfSpec.findAll_sound := sorry

end LeanPdf.Proofs
