import MODELS.Lex

/-!
# Denotational lexer spec (Plan.md §5.1, §6 Phase 1, task 1.2; ISO 32000-2 §7.2–7.3)

The small, obviously-correct (and slow) reference lexer of Plan.md §5.1. The efficient
tokenizer `LeanPdf.Core.Lex` (task 1.3) is proven equal to it in task 1.6. The interface is
fixed by `SRC/LEAN/CODE/LeanPdf/Core/Token.lean`:

  `Spec.Lex.next : List UInt8 → Except LexError (Option (Token × List UInt8))`

Every function here is structural recursion over `List UInt8`, except `lexAll`, which
recurses on the rest of the input and terminates because `next` consumes at least one byte
(`next_consumes`).

## Semantics

1. Whitespace (bytes 0, 9, 10, 12, 13, 32; ISO 32000-2 §7.2.3) and comments (`%` up to, not
   including, the next CR or LF or the end of input; §7.2.4) are skipped repeatedly
   (`skipWs`). End of input → `ok none`.
2. Delimiters (§7.2.3): `[ ] { }` are tokens, `<<`/`>>` open/close dictionaries, `<` starts a
   hex string, `(` a literal string, `/` a name; `)` and a lone `>` are
   `unexpectedDelimiter` errors.
3. Any other maximal run of regular bytes (`regularRun`) is a number if it starts with
   `+ - .` or a digit (`lexNumber`, §7.3.3; malformed → `badNumber`), else a keyword.
   A number run longer than `maxNumberLen` (255) bytes is a `badNumber` too (task 13.61), and so
   is a keyword run longer than `maxKeywordLen` (255) bytes (task 13.64).
4. Literal strings (§7.3.4.2): `litBody`, with balanced parentheses, escapes, octal escapes
   (mod 256), line continuations, and CR LF / CR read as LF.
5. Hex strings (§7.3.4.3): `hexBody` collects nibbles skipping whitespace; `packNibbles`
   pads an odd final nibble with 0.
6. Names (§7.3.5): `decodeName` decodes `#xx` in the regular run after `/`; a bad escape is
   `badNameEscape`, a decoded 0 byte is `nulInName`. A name of more than `maxNameLen` (255)
   decoded bytes is a `badNumber` (`nameAtLeast`; tasks 13.64 and 29.4a), unless one of those
   errors comes first.
7. Every error offset is the offset of the first byte of the offending token, relative to
   the start of the list passed to `next`.

The definitions (the reference model) live in `MODELS.Lex` (`SRC/LEAN/SPECS/MODELS`, Plan.md §10,
task 19.3b); this file keeps the lemmas and theorems about them.
-/

namespace LeanPdf.Spec.Lex

/-- `nextAt` on empty input is end of input. -/
theorem nextAt_nil (off : Nat) : nextAt off [] = .ok none := rfl

/-- **(b)** `next` returns `ok none` exactly when only whitespace and comments remain
(`skipWs l = []`), in particular on whitespace/comment-only input. -/
theorem next_eq_none_of_skipWs_nil {l : List UInt8} (h : skipWs l = []) :
    next l = .ok none := by
  simp [next, h, nextAt]

/-- **(b)** `next` on a list of whitespace bytes returns `ok none`. -/
theorem next_white {l : List UInt8} (h : l.all isWhite = true) : next l = .ok none := by
  apply next_eq_none_of_skipWs_nil
  induction l with
  | nil => rfl
  | cons b bs ih =>
    simp only [List.all_cons, Bool.and_eq_true] at h
    simp [skipWs, h.1, ih h.2]

/-- Skipping a comment body that contains no CR or LF passes over it entirely. -/
theorem skipComment_append {c : List UInt8}
    (hc : c.all (fun b => !(b == 10 || b == 13)) = true) (r : List UInt8) :
    skipComment (c ++ r) = skipComment r := by
  induction c with
  | nil => rfl
  | cons b bs ih =>
    simp only [List.all_cons, Bool.and_eq_true] at hc
    have hb : (b == 10 || b == 13) = false := by simpa using hc.1
    simp [skipComment, hb, ih hc.2]

/-- A comment `%…` ended by CR or LF is skipped together with its end-of-line byte. -/
theorem skipWs_comment {c : List UInt8}
    (hc : c.all (fun b => !(b == 10 || b == 13)) = true) {e : UInt8}
    (he : (e == 10 || e == 13) = true) (r : List UInt8) :
    skipWs (37 :: (c ++ e :: r)) = skipWs r := by
  have h37 : isWhite 37 = false := by decide
  simp [skipWs, h37, skipComment_append hc, skipComment, he]

/-- **(b)** `next` on a comment that runs to the end of input returns `ok none`. -/
theorem next_comment {c : List UInt8}
    (hc : c.all (fun b => !(b == 10 || b == 13)) = true) : next (37 :: c) = .ok none := by
  apply next_eq_none_of_skipWs_nil
  have h37 : isWhite 37 = false := by decide
  have := skipComment_append hc []
  rw [List.append_nil] at this
  simp [skipWs, h37, this, skipComment]


/-! ## Examples (evaluated with `#guard`) -/

/-- Test helper: the bytes of an ASCII string. -/
private def bs (s : String) : List UInt8 := s.toUTF8.toList

/-- Test helper: the first token and the rest as a string-free comparable value. -/
private def tok (s : String) : Option (Option (Token × List UInt8)) :=
  match next (bs s) with
  | .ok r => some r
  | .error _ => none

/-- Test helper: the error of `next`, if any. -/
private def err (s : String) : Option LexError :=
  match next (bs s) with
  | .ok _ => none
  | .error e => some e

/-- Test helper: all tokens of an input, or `none` on error. -/
private def all (s : String) : Option (List Token) :=
  match lexAll (bs s) with
  | .ok ts => some ts
  | .error _ => none

-- 1. whitespace, comments, end of input
#guard tok "" == some none
#guard tok " \t\r\n\x0c" == some none
#guard tok "% comment only" == some none
#guard tok "  % c1\r% c2\n  % c3" == some none
#guard tok "%c\n42 x" == some (some (.int 42, bs " x"))
#guard tok "\x00 true" == some (some (.keyword (bs "true"), []))
-- 2. delimiters
#guard all "[ ] { } << >>" == some [.arrayOpen, .arrayClose, .braceOpen, .braceClose, .dictOpen, .dictClose]
#guard all "<</A[1]>>" == some [.dictOpen, .name ⟨bs "A"⟩, .arrayOpen, .int 1, .arrayClose, .dictClose]
#guard err "  )" == some ⟨2, .unexpectedDelimiter⟩
#guard err "> >" == some ⟨0, .unexpectedDelimiter⟩
#guard err ">" == some ⟨0, .unexpectedDelimiter⟩
-- 3. numbers and keywords
#guard all "123 +17 -98 0 -0" == some [.int 123, .int 17, .int (-98), .int 0, .int 0]
#guard tok "-3.50" == some (some (.real ⟨-35, 1⟩, []))
#guard all "5. .5 -.002 +0.0 4.000" == some [.real ⟨5, 0⟩, .real ⟨5, 1⟩, .real ⟨-2, 3⟩, .real ⟨0, 0⟩, .real ⟨4, 0⟩]
#guard err " --5" == some ⟨1, .badNumber⟩
#guard err "+" == some ⟨0, .badNumber⟩
#guard err "." == some ⟨0, .badNumber⟩
#guard err "1.2.3" == some ⟨0, .badNumber⟩
#guard err "12abc" == some ⟨0, .badNumber⟩
#guard tok (String.ofList (List.replicate 255 '7')) ==
  some (some (.int (7 * (10 ^ 255 - 1) / 9 : Nat), []))
#guard err (String.ofList (List.replicate 256 '7')) == some ⟨0, .badNumber⟩
#guard (match lexAll (bs ("x -0." ++ String.ofList (List.replicate 252 '0') ++ "1")) with
  | .error e => e == ⟨2, .badNumber⟩
  | .ok _ => false)
#guard (match next (bs ("-0." ++ String.ofList (List.replicate 251 '0') ++ "1")) with
  | .ok (some (.real d, [])) => d == ⟨-1, 252⟩
  | _ => false)
#guard all "1 0 R obj T* '" == some [.int 1, .int 0, .keyword (bs "R"), .keyword (bs "obj"), .keyword (bs "T*"), .keyword (bs "'")]
#guard tok "true/x" == some (some (.keyword (bs "true"), bs "/x"))
-- 4. literal strings
#guard tok "(a(b)c)d" == some (some (.litString (bs "a(b)c").toByteArray, bs "d"))
#guard tok "(\\n\\r\\t\\b\\f\\(\\)\\\\)" == some (some (.litString [10, 13, 9, 8, 12, 40, 41, 92].toByteArray, []))
#guard tok "(\\101\\60\\7\\0538\\400)" == some (some (.litString [65, 48, 7, 43, 56, 0].toByteArray, []))
#guard tok "(a\\\r\nb\\\rc\\\nd\\q)" == some (some (.litString (bs "abcdq").toByteArray, []))
#guard tok "(a\r\nb\rc\nd)" == some (some (.litString (bs "a\nb\nc\nd").toByteArray, []))
#guard tok "(\\))" == some (some (.litString (bs ")").toByteArray, []))
#guard err " (abc" == some ⟨1, .unterminatedString⟩
#guard err "(a(b)" == some ⟨0, .unterminatedString⟩
#guard err "(abc\\" == some ⟨0, .unterminatedString⟩
-- 5. hex strings
#guard tok "<48 65 6C6c6F>x" == some (some (.hexString (bs "Hello").toByteArray, bs "x"))
#guard tok "<901FA>" == some (some (.hexString [0x90, 0x1F, 0xA0].toByteArray, []))
#guard tok "<>" == some (some (.hexString [].toByteArray, []))
#guard err "  <12G4>" == some ⟨2, .badHexDigit⟩
#guard err "<12 3" == some ⟨0, .unterminatedHexString⟩
#guard err "<" == some ⟨0, .unterminatedHexString⟩
-- 6. names
#guard tok "/Type/Page" == some (some (.name ⟨bs "Type"⟩, bs "/Page"))
#guard tok "/A#20B#2fc" == some (some (.name ⟨bs "A B/c"⟩, []))
#guard tok "/ x" == some (some (.name ⟨[]⟩, bs " x"))
#guard tok "/a;b%c" == some (some (.name ⟨bs "a;b"⟩, bs "%c"))
#guard err " /A#2" == some ⟨1, .badNameEscape⟩
#guard err "/A#zz" == some ⟨0, .badNameEscape⟩
#guard err "/A# 1" == some ⟨0, .badNameEscape⟩
#guard err "/A#00" == some ⟨0, .nulInName⟩
-- 7. lexAll error offsets are relative to its input
#guard (match lexAll (bs "1 2 (x") with
  | .error e => e == ⟨4, .unterminatedString⟩
  | .ok _ => false)

end LeanPdf.Spec.Lex
