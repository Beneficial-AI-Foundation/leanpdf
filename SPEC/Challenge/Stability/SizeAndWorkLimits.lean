import Challenge.Definitions.SPECS_FOR_HUMANS.Stability.SizeAndWorkLimits

namespace SafePdf.Proofs

/-- When one page's content is unpacked successfully from a fresh allowance, the pieces together come to at most that allowance: 1 GiB under the default limits. The allowance belongs to an operation, not to the document: each operation that unpacks data (such as showing a page, extracting its text or reading an attachment) starts a new one, so more than 1 GiB can be unpacked from one file over a session. The bound is on the data handed back, not on memory used while unpacking. -/
theorem page_contents_within_budget : SafePdfSpec.page_contents_within_budget := sorry

/-- Each compressed block of data in a PDF that is unpacked successfully comes out no larger than the size limit, 256 MiB by default. This holds for the budgeted decoder Filter.decodeStreamB used for page content, fonts and images. The plain decoder still used in some places has the same bound (decodeStream_size_le). For JPEG, JPEG 2000, JBIG2 and CCITT fax images the result is still the compressed picture, which a separate decoder expands later. The JPEG decoder has its own image-size limit. The bound covers returned data on success. Peak and temporary memory, including memory used before an error, are outside its scope. -/
theorem decodeStreamB_size_le : SafePdfSpec.decodeStreamB_size_le := sorry

/-- Unpacking Flate-compressed data costs at most 3360 counted steps per input byte plus a fixed amount set by the size limit, whether it succeeds, encounters damage or hits the limit. The model charges a formula for building Huffman tables and excludes any later predictor pass. It counts abstract steps in flateDecodeW. The theorem flateDecodeW_fst equates its result with Filter.Flate.flateDecode, and flateDecode_cap shows that the viewer's buffer reservation does not affect the result. Equal results do not establish that the count captures all work in the real decoder. It measures neither machine instructions nor memory allocations nor time. -/
theorem flateDecodeW_steps_le : SafePdfSpec.flateDecodeW_steps_le := sorry

/-- A JPEG image that decodes successfully never has more pixels (width times height) than the image-size limit. Memory used while decoding is not part of this statement. -/
theorem decode_pixels : SafePdfSpec.decode_pixels := sorry

/-- The returned table of contents has at most as many items as the file's object index has entries, including free entries. This bounds the result of Api.outline, which the rendering worker calls for the viewers. When a worker reply is unavailable, the Linux viewer can call Core.Doc.Nav.outline directly. Its item list has the same bound by Nav.outline_items_le. Neither bound limits the work of building the list or rules out repeated items. -/
theorem outline_bounded : SafePdfSpec.outline_bounded := sorry

end SafePdf.Proofs
