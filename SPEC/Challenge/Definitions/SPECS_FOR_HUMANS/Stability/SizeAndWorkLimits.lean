import LeanPdf.Core.Filter
import LeanPdf.Core.Doc
import LeanPdf.Quarantine.DCT
import LeanPdf.Api
import MODELS.FlateWork

/-!
# Stability: size and work limits (primary specs)

Plan.md §3 S3 (bounded memory and time), §10; the VeriApps Guide's Appendix C.3.1 (each
primary spec is a `def … : Prop` directly after its PRIMARY SPEC docstring, proved under
the same name in `LeanPdfProof.ForHumans.Stability.SizeAndWorkLimits`). Ledger task 19.3c,
Decisions 19.1c (STORE-4: the decode budget is per operation, not per document) and 19.3.

Each statement is exactly that of an existing theorem: `page_contents_within_budget`
(`LeanPdf.Spec.Budget`), `decodeStreamB_size_le` (`LeanPdf.Core.Filter`), `flateDecodeW_steps_le`
(`LeanPdf.Spec.FlateWork`, about the counted decoder of `MODELS.FlateWork`), `decode_pixels`
(`LeanPdf.Quarantine.DCT`) and `outline_bounded` (`LeanPdf.Api`).
-/

namespace LeanPdfSpec

open LeanPdf

/--PRIMARY SPEC
When one page's content is unpacked successfully from a fresh allowance, the pieces together come to at most that allowance: 1 GiB under the default limits. The allowance belongs to an operation, not to the document: each operation that unpacks data (such as showing a page, extracting its text or reading an attachment) starts a new one, so more than 1 GiB can be unpacked from one file over a session. The bound is on the data handed back, not on memory used while unpacking.
(primary-spec)
-/
def page_contents_within_budget : Prop :=
  ∀ {doc : Core.Doc.Doc} {limits : Limits} {page : Core.Doc.Page} {parts : List ByteArray},
    (doc.decodeContentsB limits (Core.Filter.Budget.init limits) page).1 = .ok parts →
    (parts.map ByteArray.size).sum ≤ limits.maxDecodedTotalBytes

/--PRIMARY SPEC
Each compressed block of data in a PDF that is unpacked successfully comes out no larger than the size limit, 256 MiB by default. This holds for the budgeted decoder Filter.decodeStreamB used for page content, fonts and images. The plain decoder still used in some places has the same bound (decodeStream_size_le). For JPEG, JPEG 2000, JBIG2 and CCITT fax images the result is still the compressed picture, which a separate decoder expands later. The JPEG decoder has its own image-size limit. The bound covers returned data on success. Peak and temporary memory, including memory used before an error, are outside its scope.
(primary-spec)
-/
def decodeStreamB_size_le : Prop :=
  ∀ {limits : Limits} {budget : Core.Filter.Budget} {d : Dict} {raw : ByteArray}
    {strict : Bool} {r : Core.Filter.Decoded},
    (Core.Filter.decodeStreamB limits budget d raw strict).1 = .ok r →
    r.bytes.size ≤ limits.maxDecodedStreamBytes

/--PRIMARY SPEC
Unpacking Flate-compressed data costs at most 3360 counted steps per input byte plus a fixed
amount set by the size limit, whether it succeeds, encounters damage or hits the limit. The model
charges a formula for building Huffman tables and excludes any later predictor pass. It counts
abstract steps in flateDecodeW. The theorem flateDecodeW_fst equates its result with
Filter.Flate.flateDecode, and flateDecode_cap shows that the viewer's buffer reservation does not
affect the result. Equal results do not establish that the count captures all work in the real
decoder. The compiled decoder also runs faster versions of two steps, proved equal in their results
only (copyBack_eq_fast, adler32_eq_fast). The count measures neither machine instructions nor memory
allocations nor time.
(primary-spec)
-/
def flateDecodeW_steps_le : Prop :=
  ∀ (limits : Limits) (input : ByteArray) (checkAdler : Bool),
    (Spec.FlateWork.flateDecodeW limits input checkAdler).2 ≤
      3360 * input.size + 3 * limits.maxDecodedStreamBytes + 12163

/--PRIMARY SPEC
The picture that comes out of a successful JPEG decode never has more pixels (width times height) than the image-size limit. For an image drawn much smaller than its size the viewers may ask for a reduced picture, and then this is about the reduced picture, not about the size of the image in the file. Memory used while decoding is not part of this statement.
(primary-spec)
-/
def decode_pixels : Prop :=
  ∀ {limits : Limits} {ct : Option Int} {d : ByteArray} {scale : Nat}
    {img : Quarantine.DCT.Image},
    Quarantine.DCT.decode limits ct d scale = .ok img → img.w * img.h ≤ limits.maxImagePixels

/--PRIMARY SPEC
The returned table of contents has at most as many items as the file's object index has entries,
including free entries. This bounds the result of Api.outline, which the rendering worker calls
for the viewers. If the worker gives no answer, the viewers show no outline. The bound does not
limit the work of building the list and does not rule out repeated items.
(primary-spec)
-/
def outline_bounded : Prop :=
  ∀ (d : Api.Document), (Api.outline d).length ≤ d.doc.file.objectCount

end LeanPdfSpec
