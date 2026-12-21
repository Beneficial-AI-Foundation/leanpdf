import LeanPdf.Core.Lex

/-!
# Positioned token streams (Plan.md §5.1, §10; task 1.8, moved to SPECS by task 19.3b)

`LexFrom bytes p ps` says that lexing `bytes` with the efficient tokenizer `Core.Lex.next` from
position `p` yields exactly the tokens of `ps`, each with the position just after it, and then
end of input; `endAfter q pre` is the end of the last token of `pre`. The object-parser
equivalence (`LeanPdfProof.Spec.ObjEquiv.parseObj_ok_iff`) is stated with them.
-/

namespace LeanPdf.Spec.ObjEquiv

open LeanPdf

/-! ## Positioned token streams -/

/-- `LexFrom bytes p ps`: lexing with `Core.Lex.next` from `p` yields exactly the tokens of `ps`,
each paired with the position just after it, and then end of input. -/
inductive LexFrom (bytes : ByteArray) : Nat → List (Token × Nat) → Prop
  /-- End of input: only whitespace and comments remain. -/
  | nil {p : Nat} : Core.Lex.next bytes p = .ok none → LexFrom bytes p []
  /-- One more token `t` ending at `q`. -/
  | cons {p q : Nat} {t : Token} {ps : List (Token × Nat)} :
      Core.Lex.next bytes p = .ok (some (t, q)) → LexFrom bytes q ps →
      LexFrom bytes p ((t, q) :: ps)

/-- The position reached from `q` after the tokens `pre`: the end of the last of them, or `q`
when `pre` is empty. -/
def endAfter : Nat → List (Token × Nat) → Nat
  | q, [] => q
  | _, (_, q') :: pre => endAfter q' pre

end LeanPdf.Spec.ObjEquiv
