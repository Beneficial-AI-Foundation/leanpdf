/-!
# Structured errors (Plan.md §4 S7)

A malformed input yields an `Error` value, never an exception.
-/

namespace LeanPdf

/-- Which resource limit was exceeded (Plan.md §4 S3). People never see these names: the
message table `Api.limitFact` (task 19.7) says each in a sentence with its default value. -/
inductive LimitKind where
  | inputBytes
  | decodedStreamBytes
  | decodedTotalBytes
  | imagePixels
  | objectDepth
  | objects
  | xobjectDepth
  | gstateDepth
  | opsPerPage
  /-- Length of the xref `/Prev` chain (`Limits.maxRevisions`). -/
  | revisions
  /-- Number of filters in one stream's `/Filter` chain (`Limits.maxFilters`). -/
  | filters
  /-- Number of charstrings in one embedded font program (`Limits.maxFontGlyphs` for Type 1,
  `Limits.maxCFFGlyphs` for CFF). -/
  | fontGlyphs
  /-- Subroutine index (Type 1) or Subrs INDEX size (CFF) in one embedded font program
  (`Limits.maxFontSubrs`). -/
  | fontSubrs
  /-- Number of Font DICTs in a CID-keyed CFF font's `FDArray` (`Limits.maxFontDicts`). -/
  | fontDicts
  /-- The render work allowance of one page render (`Limits.renderStepFactor`,
  `Limits.renderStepFloor`; task 13.4b): the render stopped and the image is incomplete. -/
  | renderWork
  deriving Repr, DecidableEq, Inhabited

/-- Errors produced by the verified core. Shown to people through the message table
(`Api.pdfMessage`, `Api.pdfOpenMessage`; task 19.7). -/
inductive Error where
  /-- Malformed input at a byte offset, with a short description. -/
  | malformed (offset : Nat) (msg : String)
  /-- A resource limit was exceeded. -/
  | limitExceeded (kind : LimitKind)
  /-- A feature deliberately left out or not yet supported. -/
  | unsupported (what : String)
  /-- A reference cycle in the file's structure, found at a byte offset (Plan.md §5.2, §6
  Phase 2 M2; Bogk & Schöpl 2014): a revisited xref `/Prev` or `/XRefStm` offset, an object
  that lies in its own object stream, or a `/Length` that transitively needs its own stream.
  `what` names the cycle. Unlike `malformed`, a cycle is **final**: `Core.Open.openFile` does
  not try the repair path on it (`Core.Open.openFile_cycle`), since the cyclic file is
  exactly the attack the strict path exists to reject. -/
  | cycle (offset : Nat) (what : String)
  /-- The document is encrypted and cannot be decrypted (Plan.md §6 Phase 4, ISO 32000-2
  §7.6; task 4.6): an unsupported security handler or revision, a non-empty user password, a
  malformed or missing encryption dictionary. `what` says which. Like `cycle`, this error is
  **final**: `Core.Open.openFile` does not try the repair path on it
  (`Core.Open.openFile_setup_final`), since a repaired trailer must never open an encrypted
  file undecrypted (rule E2). Errors of decrypting individual objects (bad padding, short
  data) are `malformed`, not `encryption`. -/
  | encryption (what : String)
  deriving Repr, Inhabited

/-- Whether an error is a structural cycle (`Error.cycle`). Classifies by constructor, never
by message text. -/
def Error.isCycle : Error → Bool
  | .cycle _ _ => true
  | _ => false

/-- Whether an error is an encryption-setup error (`Error.encryption`). Classifies by
constructor, never by message text (task 4.6). -/
def Error.isEncryption : Error → Bool
  | .encryption _ => true
  | _ => false

/-- Whether an error is the document-wide decoded-bytes budget running out
(`limitExceeded .decodedTotalBytes`, `Core.Filter.totalErr`; task 22.3). Classifies by
constructor and limit kind; every other limit kind gives `false`. -/
def Error.isBudgetExhausted : Error → Bool
  | .limitExceeded .decodedTotalBytes => true
  | _ => false

/-- **Final errors**: after these the repair path is not tried (`Core.Open.openFile`,
`openFileB`, `openFileBLogged`; rules P5, E2 and P7): a structural cycle (`isCycle`), an
encryption-setup error (`isEncryption`), or the exhausted document budget
(`isBudgetExhausted`, task 22.3: the strict path stopped on it, possibly before it met a
cycle, and the repair path would start on the same exhausted budget). Every other limit kind
stays non-final: a file past `maxRevisions` or one stream past `maxDecodedStreamBytes` still
reaches the repair path. -/
def Error.isFinal (e : Error) : Bool := e.isCycle || e.isEncryption || e.isBudgetExhausted

end LeanPdf
