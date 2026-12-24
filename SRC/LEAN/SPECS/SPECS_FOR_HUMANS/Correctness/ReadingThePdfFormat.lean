import LeanPdf.Core.Lex
import LeanPdf.Core.ObjParse
import LeanPdf.Core.Print
import LeanPdf.Core.Content.Interp
import LeanPdf.Core.Open
import LeanPdf.Repair
import MODELS.Lex
import MODELS.Object
import MODELS.ObjectStream
import MODELS.Content
import MODELS.RepairAgree
import MODELS.RoundTrip

/-!
# Primary specs: Correctness — reading the PDF format

Plan.md §10 (the SPECS library) and the VeriApps Guide's Appendix C.3.1 (each primary spec is a
`def … : Prop` directly after its `PRIMARY SPEC` docstring, which is the one user-facing
description); task 19.3b. Every statement is the statement of an existing theorem, proved in
`LeanPdfProof.ForHumans.Correctness.ReadingThePdfFormat` under the same name in the namespace
`LeanPdf.Proofs`. The reference definitions the statements mention (the reference lexer and
object grammar, positioned token streams, the drawing-instruction rules, the repair
conditions) live in `MODELS.*`.

Order (C.3.5): opening a whole file, then one drawing instruction, then one object, then the
basic pieces of the file.
-/

namespace LeanPdfSpec

open LeanPdf

/--PRIMARY SPEC
For a file that opens normally and meets the conditions below, repair also opens it, marks it
repaired and preserves its bytes, index entries, document root and every object lookup result. The
file must be unencrypted. The index must have the standard free entry for object zero and
otherwise match the latest scanned copy of every object, including generation and position, within
the object count limit. Repair must find an unencrypted trailer with the same root. Neither index
may contain compressed entries. Without these conditions the readers can disagree. The theorem
concerns strictOpen and repairOpen without decoding budgets. The viewers and API use strictOpenB
and repairOpenB. One decode allowance is (maxFilters + 1) × (maxDecodedStreamBytes + file size).
Both strictOpenB_eq and repairOpenB_eq require at least one allowance left after their respective
opens. The former also requires maxRevisions times that allowance at the start. At the defaults
this requires at least 9 TiB, and even one allowance exceeds the 1 GiB available per operation.
The later page-tree walk by Core.Doc.ofSession can still make Api.openBytes fail and lies outside
this proof.
(primary-spec)
-/
def repair_agrees_with_strict : Prop :=
  ∀ {limits : Limits} {bytes : ByteArray} {d : Core.Open.OpenDoc},
    Core.Open.strictOpen limits bytes = .ok d → LeanPdf.Spec.RepairAgree.Hyp limits bytes d →
    ∃ d', Core.Open.repairOpen limits bytes = .ok d' ∧ d'.repaired = true ∧ d'.bytes = d.bytes ∧
      d'.xref.entries = d.xref.entries ∧ d'.trailer.root? = d.trailer.root? ∧
      ∀ num gen, d'.getObject limits num gen = d.getObject limits num gen

/--PRIMARY SPEC
For a single drawing instruction, the inner interpreter's new state and emitted items agree
exactly with LeanPDF's rule for that instruction. Known instructions with no applicable effect are
skipped. Unknown ones emit an unsupported marker. The theorem compares Interp.exec with
Spec.Content.Step. The viewers run pages through runOps and stepR, which call the inner
interpreter for most instructions but handle Do, gs, Tf, CS, cs, SC, SCN, sc, scn and BDC
separately. The page runner expands forms, enforces an instruction limit and filters hidden
content. No theorem shows it passes the inner result through unchanged. The proof covers neither
the full ISO rendering rules nor warning counts or final pixels.
(primary-spec)
-/
def step_iff_exec : Prop :=
  ∀ (cfg : Core.Content.Config) (m : Core.Content.Machine) (op : Core.Content.Op)
    (m' : Core.Content.Machine) (is : List Core.Content.DisplayItem),
    LeanPdf.Spec.Content.Step cfg m op m' is ↔
      (Core.Content.Interp.exec cfg m op).1 = m' ∧ (Core.Content.Interp.exec cfg m op).2.1 = is

/--PRIMARY SPEC
If LeanPDF writes out a PDF object (a number, string, name, list or dictionary) and the Lean engine's reader reads the written bytes back, it gets the same object, provided the object is in LeanPDF's standard form (decimal numbers without needless trailing zeros, no zero bytes in names, no key repeated within a dictionary), its references to other objects use valid numbers (object number at least 1, generation at most 65535), its lists and dictionaries are nested no deeper than the configured limit, every number in it is written in at most 255 bytes, and every name in it, dictionary keys included, has at most 255 bytes. The reader refuses longer numbers and names. Objects not in this standard form can come back changed, and the statement does not say that the reader used up all of the written bytes.
(primary-spec)
-/
def parseObject_print : Prop :=
  ∀ (limits : Limits) (o : PdfObject), o.Canonical → Core.Print.RefsInRange o →
    o.depth ≤ limits.maxObjectDepth → LeanPdf.Spec.RoundTrip.NumbersFit o →
    ∃ r, Core.ObjParse.parseObject limits (Core.Print.print o) 0 = .ok (o, r)

/--PRIMARY SPEC
If the whole remainder of the input can be split into PDF tokens, the fast reader for one object
succeeds exactly when LeanPDF's reference reader accepts the same object, consuming the same
tokens. Both have the same nesting limit. This compares Core.ObjParse.parseObj with
Spec.Object.parse, which follows LeanPDF's own grammar by Spec.Object.parse_eq_ok_iff. At a file
offset the condition extends to the end of the file, even past the object being read. Later binary
stream data often prevents tokenization, so the theorem frequently does not apply to real files.
It can apply to plain PDF syntax inside a decoded object stream.
(primary-spec)
-/
def parseObj_ok_iff : Prop :=
  ∀ {fuel : Nat} {bytes : ByteArray} {pos : Nat} {ps : List (Token × Nat)},
    LeanPdf.Spec.ObjEquiv.LexFrom bytes pos ps → ∀ {o : PdfObject} {r : Nat},
    Core.ObjParse.parseObj fuel bytes pos = .ok (o, r) ↔
      ∃ pre rs, ps = pre ++ rs ∧
        LeanPdf.Spec.Object.parse fuel (ps.map Prod.fst) = .ok (o, rs.map Prod.fst) ∧
        r = LeanPdf.Spec.ObjEquiv.endAfter pos pre

/--PRIMARY SPEC
At every position in every input, the fast PDF reader and a simple reference reader agree on the next token, where it ends, whether the input has ended or which error occurred and where. LeanPDF reads one token at a time with Core.Lex.next, which the compiled program runs as Core.Lex.nextU, proved equal by next_eq_nextU. The reference, Spec.Lex.next, is LeanPDF's own description of PDF tokens. In both, a number or keyword longer than 255 bytes, or a name longer than 255 bytes once its escapes are decoded, is an error. The result for reading a whole file from its first byte (lexAll_eq) follows from this theorem.
(primary-spec)
-/
def next_eq : Prop :=
  ∀ (bytes : ByteArray) (pos : Nat),
    Core.Lex.next bytes pos =
      match LeanPdf.Spec.Lex.next (bytes.data.toList.drop pos) with
      | .ok none => .ok none
      | .ok (some (t, rest)) => .ok (some (t, bytes.size - rest.length))
      | .error e => .error { e with offset := e.offset + pos }

end LeanPdfSpec
