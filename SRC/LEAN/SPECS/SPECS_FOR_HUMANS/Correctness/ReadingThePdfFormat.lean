import SafePdf.Core.Lex
import SafePdf.Core.ObjParse
import SafePdf.Core.Print
import SafePdf.Core.Content.Interp
import SafePdf.Core.Open
import SafePdf.Repair
import MODELS.Lex
import MODELS.Object
import MODELS.ObjectStream
import MODELS.Content
import MODELS.RepairAgree

/-!
# Primary specs: Correctness — reading the PDF format

Plan.md §10 (the SPECS library) and the VeriApps Guide's Appendix C.3.1 (each primary spec is a
`def … : Prop` directly after its `PRIMARY SPEC` docstring, which is the one user-facing
description); task 19.3b. Every statement is the statement of an existing theorem, proved in
`SafePdfProof.ForHumans.Correctness.ReadingThePdfFormat` under the same name in the namespace
`SafePdf.Proofs`. The reference definitions the statements mention (the reference lexer and
object grammar, positioned token streams, the drawing-instruction rules, the repair
conditions) live in `MODELS.*`.

Order (C.3.5): opening a whole file, then one drawing instruction, then one object, then the
basic pieces of the file.
-/

namespace SafePdfSpec

open SafePdf

/--PRIMARY SPEC
When a file opens normally, SafePDF's fallback reader for damaged files (repair) also opens it, marks it as repaired, keeps the same index of objects and the same document root, and gives exactly the same content for every object in it, provided the file is not encrypted, keeps no objects packed inside other objects (object streams), has no more objects than the viewer's limit, and its index of where each object starts (the cross-reference table) lists every object exactly where a fresh scan of the file finds its latest copy, with no deleted entries other than the customary first one; without these conditions the two readers can differ, and a test file shows this. This is proved for the Lean engine's readers without a decoding budget: the viewer and the API run budgeted versions, which are proved to give the same results only when the budget is about 9 TiB at the default limits, far more than the 1 GiB each operation actually gets, so for the app as it runs this agreement is not covered yet.
(primary-spec)
-/
def repair_agrees_with_strict : Prop :=
  ∀ {limits : Limits} {bytes : ByteArray} {d : Core.Open.OpenDoc},
    Core.Open.strictOpen limits bytes = .ok d → SafePdf.Spec.RepairAgree.Hyp limits bytes d →
    ∃ d', Core.Open.repairOpen limits bytes = .ok d' ∧ d'.repaired = true ∧ d'.bytes = d.bytes ∧
      d'.xref.entries = d.xref.entries ∧ d'.trailer.root? = d.trailer.root? ∧
      ∀ num gen, d'.getObject limits num gen = d.getObject limits num gen

/--PRIMARY SPEC
For every single drawing instruction in a page's content, the Lean engine's new drawing state and the items it adds to the page's list of things to draw are exactly what SafePDF's written rule for that instruction says: a known instruction whose inputs are malformed or that does not apply at that moment (for example a line with no starting point) changes nothing, and an unknown instruction adds only an "unsupported" marker. The rules are SafePDF's own model of the PDF drawing instructions, not the full ISO standard; the pixels finally drawn and the engine's warning counts are separate matters not covered here.
(primary-spec)
-/
def step_iff_exec : Prop :=
  ∀ (cfg : Core.Content.Config) (m : Core.Content.Machine) (op : Core.Content.Op)
    (m' : Core.Content.Machine) (is : List Core.Content.DisplayItem),
    SafePdf.Spec.Content.Step cfg m op m' is ↔
      (Core.Content.Interp.exec cfg m op).1 = m' ∧ (Core.Content.Interp.exec cfg m op).2.1 = is

/--PRIMARY SPEC
If SafePDF writes out a PDF object (a number, string, name, list or dictionary) and the Lean engine's reader reads the written bytes back, it gets the same object, provided the object is in SafePDF's standard form (decimal numbers without needless trailing zeros, no zero bytes in names, no key repeated within a dictionary), its references to other objects use valid numbers (object number at least 1, generation at most 65535), and its lists and dictionaries are nested no deeper than the configured limit. Objects not in this standard form can come back changed, and the statement does not say that the reader used up all of the written bytes.
(primary-spec)
-/
def parseObject_print : Prop :=
  ∀ (limits : Limits) (o : PdfObject), o.Canonical → Core.Print.RefsInRange o →
    o.depth ≤ limits.maxObjectDepth →
    ∃ r, Core.ObjParse.parseObject limits (Core.Print.print o) 0 = .ok (o, r)

/--PRIMARY SPEC
When the rest of a file from some point on can be split into PDF's basic pieces (numbers, names, strings, brackets and keywords), the Lean engine's fast reader for one PDF object (a number, string, name, list or dictionary) succeeds with an object exactly when SafePDF's simple reference reader accepts the same pieces with the same object, and both stop at the same place. Both readers get the same limit on how deeply lists and dictionaries may be nested; the reference reader is SafePDF's own model of the PDF object syntax, not the ISO standard itself, and input whose remainder cannot be split into pieces is not covered.
(primary-spec)
-/
def parseObj_ok_iff : Prop :=
  ∀ {fuel : Nat} {bytes : ByteArray} {pos : Nat} {ps : List (Token × Nat)},
    SafePdf.Spec.ObjEquiv.LexFrom bytes pos ps → ∀ {o : PdfObject} {r : Nat},
    Core.ObjParse.parseObj fuel bytes pos = .ok (o, r) ↔
      ∃ pre rs, ps = pre ++ rs ∧
        SafePdf.Spec.Object.parse fuel (ps.map Prod.fst) = .ok (o, rs.map Prod.fst) ∧
        r = SafePdf.Spec.ObjEquiv.endAfter pos pre

/--PRIMARY SPEC
At every position in every input, the fast PDF reader and a simple reference reader agree on the next token, where it ends, whether the input has ended or which error occurred and where. The viewer reads one token at a time with Core.Lex.next. The reference, Spec.Lex.next, is SafePDF's own description of PDF tokens. The result for reading a whole file from its first byte (lexAll_eq) follows from this theorem.
(primary-spec)
-/
def next_eq : Prop :=
  ∀ (bytes : ByteArray) (pos : Nat),
    Core.Lex.next bytes pos =
      match SafePdf.Spec.Lex.next (bytes.data.toList.drop pos) with
      | .ok none => .ok none
      | .ok (some (t, rest)) => .ok (some (t, bytes.size - rest.length))
      | .error e => .error { e with offset := e.offset + pos }

end SafePdfSpec
