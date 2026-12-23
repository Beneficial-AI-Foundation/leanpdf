import LeanPdfProof.Spec.RoundTrip
import LeanPdfProof.Spec.ObjEquiv

/-!
# Object-level round trip for the efficient parser (Plan.md §6 Phase 1, milestone M1)

The M1 headline `parse (print o) = o`, stated for the efficient `ByteArray` parser
`Core.ObjParse.parseObject` that the viewer actually runs. It composes:

* `Spec.RoundTrip.lexAll_print` and `Spec.RoundTrip.parse_printTokens` (task 1.7): the
  printed bytes lex to `printTokens o`, and the grammar spec parses those tokens back to `o`
  with nothing left over;
* `Spec.ObjEquiv.parseObj_of_spec_full` (task 1.8): when the whole input lexes and the spec
  parses all of its tokens, the efficient parser returns the same object.

Hypotheses: the object is canonical (`PdfObject.Canonical`: canonical reals, NUL-free names,
distinct dictionary keys), its references are in range (`RefsInRange`: object number ≥ 1,
generation ≤ 65535), its nesting depth is within `limits.maxObjectDepth`, and (task 13.61)
every number it prints is spelled in at most `maxNumberLen` bytes and (task 13.64) every name in
at most `maxNameLen` bytes after its `/` (`Spec.RoundTrip.NumbersFit`, decidable; the lexer
refuses longer number and name tokens, so this is the weakest hypothesis on them). The parser
produces no object outside the first three (`Spec.Object.Parses.canonical`,
`Core.ObjParse.parseObject_depth`), but it can produce one outside the fourth (found by task
29.4a), because the limits count a token as written and the printed form can be longer. The
printer writes a byte that is not safe in a name as `#xx`, so a name of 86 to 255 raw non-ASCII
bytes is read, and its printed form (258 bytes or more after the `/`) is refused. A real of 255
bytes that is written without a digit before the `.` prints with a `0` there, one byte too long.
-/

namespace LeanPdf.Spec.RoundTripCore

open LeanPdf
open LeanPdf.Core.Print

/-- The bytes of `print o` are `printObj o`. -/
theorem print_data_toList (o : PdfObject) : (print o).data.toList = printObj o := by
  simp [print]

/-- **Round trip (M1).** The efficient parser reads the printed bytes of a canonical object
whose numbers and names fit the lexer (`NumbersFit`, tasks 13.61 and 13.64) back to the same
object: `parseObject (print o) = o`. The statement fixes the object only, not the returned
position `r`. That only whitespace and comments follow `r` is part of
`Spec.ObjEquiv.parseObj_of_spec_full`, which the proof uses, but it is not stated here. -/
theorem parseObject_print (limits : Limits) (o : PdfObject) (hc : o.Canonical)
    (hr : RefsInRange o) (hd : o.depth ≤ limits.maxObjectDepth)
    (hf : Spec.RoundTrip.NumbersFit o) :
    ∃ r, Core.ObjParse.parseObject limits (print o) 0 = .ok (o, r) := by
  have hlex : Spec.Lex.lexAll (print o).data.toList = .ok (printTokens o) := by
    rw [print_data_toList]
    exact Spec.RoundTrip.lexAll_print o hc hf
  have hp := Spec.RoundTrip.parse_printTokens o limits.maxObjectDepth hc hr hd
  obtain ⟨l, _, _, h⟩ := Spec.ObjEquiv.parseObj_of_spec_full hlex hp
  exact ⟨_, h⟩

end LeanPdf.Spec.RoundTripCore
