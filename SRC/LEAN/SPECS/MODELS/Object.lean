import LeanPdf.Core.Token

/-!
# Reference object grammar model (Plan.md §5.1, §10; task 1.4, moved to SPECS by task 19.3b)

The grammar of *direct* PDF objects over tokens (`Parses`, `ParsesItems`, `ParsesEntries`) and
the executable reference parser `parse` (with `parseItems`, `parseEntries`), which the
efficient parser `LeanPdf.Core.ObjParse` is proven equal to. ISO 32000-2 §7.3.

## Grammar (with nesting fuel `F`)

* G1. `int n, int g, keyword "R"` is the reference `n g R` (ISO 32000-2 §7.3.10), provided
  `1 ≤ n` and `0 ≤ g ≤ 65535`; if the three tokens are present but the range check fails it
  is an error (`badRef`). Otherwise `int n` alone is an integer, the rest left unconsumed.
* G2. `real d` → real; literal and hex strings → string; `name n` → name.
* G3. Keywords `true`, `false`, `null` → booleans / null; any other keyword is an error, as is
  `{`, `}`, `]` or `>>` where an object is expected.
* G4. `[` needs fuel `f + 1` (fuel `0` is `depthLimit`); then objects parsed with fuel `f`
  until `]`.
* G5. `<<` needs fuel `f + 1`; then (`name k`, object with fuel `f`) pairs until `>>`, in
  source order. A non-name key is an error; a key repeated in the same dictionary is an
  error (strict path rejects duplicates).
* G6. End of tokens where an object, `]` or `>>` is expected is an error.

Hence a parse with fuel `F` succeeds only on objects of `depth ≤ F` (scalars have depth 0).

## Shape

`Parses`, `ParsesItems`, `ParsesEntries` are mutually inductive relations
`fuel → input → result → rest`. The dictionary rule asks for distinct keys globally
(`(Dict.keys es).Nodup`), the most direct reading of G5.

`parse`/`parseItems`/`parseEntries` are mutually well-founded on the input length.
`parseItems`/`parseEntries` re-check that the element parse consumed input before looping
(`if _h : r.length < …`); that branch is dead (`Parses.length_lt`) and only serves
termination. `parseEntries` keeps the keys seen so far and rejects a repeat at the key,
as G5 says.
-/

namespace LeanPdf.Spec.Object

/-! ## Errors and keywords -/

/-- What went wrong while parsing an object. Spec-side errors carry no offsets (tokens have
none); task 1.8 compares only "is an error" on failures. -/
inductive Err where
  /-- `n g R` with `n < 1` or `g ∉ [0, 65535]`. -/
  | badRef
  /-- A keyword other than `true`, `false`, `null` where an object is expected. -/
  | unexpectedKeyword
  /-- `{`, `}`, `]` or `>>` where an object is expected. -/
  | unexpectedToken
  /-- `[` or `<<` with no nesting fuel left. -/
  | depthLimit
  /-- End of tokens where an object, `]` or `>>` is expected. -/
  | unexpectedEnd
  /-- A dictionary key that is not a name. -/
  | nonNameKey
  /-- A dictionary key equal to an earlier key of the same dictionary. -/
  | duplicateKey
  deriving Repr, DecidableEq, Inhabited

/-- The bytes of the keyword `R` (indirect reference, ISO 32000-2 §7.3.10). -/
def kwR : List UInt8 := [82]
/-- The bytes of the keyword `true`. -/
def kwTrue : List UInt8 := [116, 114, 117, 101]
/-- The bytes of the keyword `false`. -/
def kwFalse : List UInt8 := [102, 97, 108, 115, 101]
/-- The bytes of the keyword `null`. -/
def kwNull : List UInt8 := [110, 117, 108, 108]

/-- Whether an `(n, g)` pair is a valid reference: `1 ≤ n`, `0 ≤ g ≤ 65535`. -/
def RefOk (n g : Int) : Prop := 1 ≤ n ∧ 0 ≤ g ∧ g ≤ 65535

instance (n g : Int) : Decidable (RefOk n g) := inferInstanceAs (Decidable (_ ∧ _))

/-! ## The grammar (relation) -/

mutual
/-- `Parses fuel ts o rest`: with nesting fuel `fuel`, the token list `ts` starts with a
direct object denoting `o`, followed by `rest`. -/
inductive Parses : Nat → List Token → PdfObject → List Token → Prop
  /-- G1: `n g R` with a valid object and generation number. -/
  | ref {fuel : Nat} {n g : Int} {rest : List Token} :
      RefOk n g →
      Parses fuel (.int n :: .int g :: .keyword kwR :: rest) (.ref n.toNat g.toNat) rest
  /-- G1: an integer not followed by `g R`. -/
  | int {fuel : Nat} {n : Int} {ts : List Token} :
      (¬ ∃ g rest, ts = .int g :: .keyword kwR :: rest) →
      Parses fuel (.int n :: ts) (.int n) ts
  /-- G2: a real. -/
  | real {fuel : Nat} {d : Decimal} {ts : List Token} :
      Parses fuel (.real d :: ts) (.real d) ts
  /-- G2: a literal string. -/
  | litString {fuel : Nat} {s : List UInt8} {ts : List Token} :
      Parses fuel (.litString s :: ts) (.string s) ts
  /-- G2: a hexadecimal string. -/
  | hexString {fuel : Nat} {s : List UInt8} {ts : List Token} :
      Parses fuel (.hexString s :: ts) (.string s) ts
  /-- G2: a name. -/
  | name {fuel : Nat} {k : Name} {ts : List Token} :
      Parses fuel (.name k :: ts) (.name k) ts
  /-- G3: `true`. -/
  | true_ {fuel : Nat} {ts : List Token} :
      Parses fuel (.keyword kwTrue :: ts) (.bool true) ts
  /-- G3: `false`. -/
  | false_ {fuel : Nat} {ts : List Token} :
      Parses fuel (.keyword kwFalse :: ts) (.bool false) ts
  /-- G3: `null`. -/
  | null {fuel : Nat} {ts : List Token} :
      Parses fuel (.keyword kwNull :: ts) .null ts
  /-- G4: an array, its items parsed with one less unit of fuel. -/
  | array {f : Nat} {ts : List Token} {items : List PdfObject} {rest : List Token} :
      ParsesItems f ts items rest →
      Parses (f + 1) (.arrayOpen :: ts) (.array items) rest
  /-- G5: a dictionary with distinct keys, its values parsed with one less unit of fuel. -/
  | dict {f : Nat} {ts : List Token} {es : List (Name × PdfObject)} {rest : List Token} :
      ParsesEntries f ts es rest → (Dict.keys es).Nodup →
      Parses (f + 1) (.dictOpen :: ts) (.dict es) rest

/-- `ParsesItems fuel ts items rest`: array items, each parsed with `fuel`, then `]`. -/
inductive ParsesItems : Nat → List Token → List PdfObject → List Token → Prop
  /-- The closing `]`. -/
  | nil {fuel : Nat} {rest : List Token} :
      ParsesItems fuel (.arrayClose :: rest) [] rest
  /-- One more item. -/
  | cons {fuel : Nat} {ts mid rest : List Token} {o : PdfObject} {os : List PdfObject} :
      Parses fuel ts o mid → ParsesItems fuel mid os rest →
      ParsesItems fuel ts (o :: os) rest

/-- `ParsesEntries fuel ts es rest`: dictionary entries `name value`, values parsed with
`fuel`, then `>>`. Key distinctness is imposed by `Parses.dict`. -/
inductive ParsesEntries : Nat → List Token → List (Name × PdfObject) → List Token → Prop
  /-- The closing `>>`. -/
  | nil {fuel : Nat} {rest : List Token} :
      ParsesEntries fuel (.dictClose :: rest) [] rest
  /-- One more entry. -/
  | cons {fuel : Nat} {k : Name} {ts mid rest : List Token} {v : PdfObject}
      {es : List (Name × PdfObject)} :
      Parses fuel ts v mid → ParsesEntries fuel mid es rest →
      ParsesEntries fuel (.name k :: ts) ((k, v) :: es) rest
end

/-! ## The executable spec -/

/-- G1: an integer `n` followed by `ts`: a reference if `ts` starts with `g R`, else the
integer itself. -/
def parseIntOrRef (n : Int) : List Token → Except Err (PdfObject × List Token)
  | .int g :: .keyword kw :: rest =>
    if kw = kwR then
      if RefOk n g then .ok (.ref n.toNat g.toNat, rest) else .error .badRef
    else .ok (.int n, .int g :: .keyword kw :: rest)
  | ts => .ok (.int n, ts)

/-- G3: the object a keyword denotes, if any. -/
def keywordObj (kw : List UInt8) : Option PdfObject :=
  if kw = kwTrue then some (.bool true)
  else if kw = kwFalse then some (.bool false)
  else if kw = kwNull then some .null
  else none

mutual
/-- Parse one direct object from the front of `ts` with nesting fuel `fuel`, returning the
object and the remaining tokens. -/
def parse (fuel : Nat) (ts : List Token) : Except Err (PdfObject × List Token) :=
  match ts with
  | [] => .error .unexpectedEnd
  | .int n :: rest => parseIntOrRef n rest
  | .real d :: rest => .ok (.real d, rest)
  | .litString s :: rest => .ok (.string s, rest)
  | .hexString s :: rest => .ok (.string s, rest)
  | .name k :: rest => .ok (.name k, rest)
  | .keyword kw :: rest =>
    match keywordObj kw with
    | some o => .ok (o, rest)
    | none => .error .unexpectedKeyword
  | .arrayOpen :: rest =>
    match fuel with
    | 0 => .error .depthLimit
    | f + 1 =>
      match parseItems f rest with
      | .ok (items, r) => .ok (.array items, r)
      | .error e => .error e
  | .dictOpen :: rest =>
    match fuel with
    | 0 => .error .depthLimit
    | f + 1 =>
      match parseEntries f [] rest with
      | .ok (es, r) => .ok (.dict es, r)
      | .error e => .error e
  | .arrayClose :: _ => .error .unexpectedToken
  | .dictClose :: _ => .error .unexpectedToken
  | .braceOpen :: _ => .error .unexpectedToken
  | .braceClose :: _ => .error .unexpectedToken
termination_by (ts.length, 0)

/-- Parse array items with fuel `fuel` up to and including the closing `]`. -/
def parseItems (fuel : Nat) (ts : List Token) : Except Err (List PdfObject × List Token) :=
  match ts with
  | [] => .error .unexpectedEnd
  | .arrayClose :: rest => .ok ([], rest)
  | t :: rest =>
    match parse fuel (t :: rest) with
    | .error e => .error e
    | .ok (o, r) =>
      if _h : r.length < rest.length + 1 then
        match parseItems fuel r with
        | .ok (os, r') => .ok (o :: os, r')
        | .error e => .error e
      else .error .unexpectedToken
termination_by (ts.length, 1)

/-- Parse dictionary entries with fuel `fuel` up to and including the closing `>>`;
`seen` holds the keys already read in this dictionary. -/
def parseEntries (fuel : Nat) (seen : List Name) (ts : List Token) :
    Except Err (List (Name × PdfObject) × List Token) :=
  match ts with
  | [] => .error .unexpectedEnd
  | .dictClose :: rest => .ok ([], rest)
  | .name k :: rest =>
    if k ∈ seen then .error .duplicateKey
    else
      match parse fuel rest with
      | .error e => .error e
      | .ok (v, r) =>
        if _h : r.length < rest.length then
          match parseEntries fuel (k :: seen) r with
          | .ok (es, r') => .ok ((k, v) :: es, r')
          | .error e => .error e
        else .error .unexpectedToken
  | _ :: _ => .error .nonNameKey
termination_by (ts.length, 1)
end

end LeanPdf.Spec.Object
