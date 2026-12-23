import LeanPdf.Core.Print

/-!
# Model: objects whose printed numbers and names fit the lexer

Plan.md §10 (specification library), §5.1, §6 Phase 1 (M1, the printer round trip); ISO 32000-2
§7.3; the VeriApps Guide's Appendix C.1 (SPECS holds "any definitions needed only to state
them"). The token-length condition of the round trip `parseObject (print o) = o` (tasks 13.61
and 13.64): the readers refuse a number or keyword token longer than 255 bytes and a name of more
than 255 decoded bytes (`maxNumberLen`, `maxKeywordLen`, `maxNameLen`), so an object with a longer number or name does
not read back. Written for `LeanPdfProof.Spec.RoundTrip` and moved here by task 29.4a, keeping its
namespace (`LeanPdf.Spec.RoundTrip`), because a spec cannot import a proof module: the primary
spec `parseObject_print` needs it.
-/

namespace LeanPdf.Spec.RoundTrip

open LeanPdf
open LeanPdf.Core.Print

/-- A token whose printed spelling the lexer accepts as a whole (task 13.61): a number token is
spelled in at most `maxNumberLen` bytes (longer number runs are a `badNumber`), and (task 13.64)
a name token has at most `maxNameLen` bytes (longer names are a `badNumber`), whatever its
spelling: the lexer counts a `#xx` escape as one byte (task 29.4a); every other token qualifies. -/
def fitTok : Token → Bool
  | .int i => decide ((tokBytes (.int i)).length ≤ maxNumberLen)
  | .real d => decide ((tokBytes (.real d)).length ≤ maxNumberLen)
  | .name n => decide (n.bytes.length ≤ maxNameLen)
  | _ => true

/-- **The round trip's token-length hypothesis** (task 13.61): every number the printer writes for
`o` (integers, reals, and both numbers of each reference) is spelled in at most `maxNumberLen`
bytes, and (task 13.64) every name in it (dictionary keys included) has at most
`maxNameLen` bytes, however it is escaped. Decidable (`numbersFit`). It
is exactly what the lexer needs: a printed number or name token that is longer is a
`badNumber` (`Spec.Lex.lexNumber`, `Spec.Lex.nextAt`), so no weaker hypothesis on the numbers
and names gives the round trip. The name is kept from task 13.61 so that the statements using
it are unchanged in text. -/
def NumbersFit (o : PdfObject) : Prop := (printTokens o).all fitTok = true

/-- `NumbersFit` as a Boolean. -/
def numbersFit (o : PdfObject) : Bool := (printTokens o).all fitTok

instance (o : PdfObject) : Decidable (NumbersFit o) :=
  inferInstanceAs (Decidable ((printTokens o).all fitTok = true))

end LeanPdf.Spec.RoundTrip
