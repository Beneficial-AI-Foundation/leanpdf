import SafePdf.Core.Filter.Flate

/-!
# Model: the counted Flate decoder (Plan.md §3 S3, §5.2, §10; Guide Appendix C.1)

The step-counting twins of the Flate (zlib/DEFLATE) decoder in `SafePdf.Core.Filter.Flate`,
moved verbatim from `SafePdfProof.Spec.FlateWork` (task 19.3c, Decisions 19.3): the Stability
spec `SafePdfSpec.flateDecodeW_steps_le` is stated about `flateDecodeW`, so the definitions it
needs live in SPECS. Each twin returns `(result, steps)`; its first component is the real
decoder (`SafePdf.Spec.FlateWork.flateDecodeW_fst` and the other `…W_fst` theorems, in
PROOFS), and the cost model (what one step is) is described in that file's module doc.
Namespace `SafePdf.Spec.FlateWork` is kept, so every full name is unchanged.
-/

set_option autoImplicit false

namespace SafePdf.Spec.FlateWork

open SafePdf SafePdf.Core.Filter.Flate

/-- Counted twin of `decodeGo`: one step per bit read. -/
def decodeGoW (input : ByteArray) (h : Huffman) :
    Nat → Nat → Nat → Nat → Nat → Nat → Except Error (Nat × Nat) × Nat
  | 0, _, _, _, _, p => (.error (.malformed (p / 8) "flate: invalid Huffman code"), 0)
  | fuel + 1, len, code, first, index, p =>
    match bitAt input p with
    | none => (.error (truncated p), 1)
    | some b =>
      let code := code ||| b
      let count := h.counts[len]?.getD 0
      if code < first + count then
        match h.symbols[index + (code - first)]? with
        | some s => (.ok (s, p + 1), 1)
        | none => (.error (.malformed (p / 8) "flate: internal: Huffman table"), 1)
      else
        let r := decodeGoW input h fuel (len + 1) (code * 2) ((first + count) * 2)
          (index + count) (p + 1)
        (r.1, r.2 + 1)

/-- Counted twin of `decodeSym`. It counts the bits of the code as if decoded bit by bit
(`decodeGoW`); the real `decodeSym` replaces up to 9 of those bit steps by one table probe
(and on a fallback does one probe more than counted), so the count is a model of its work
within a constant factor (task 3.11). -/
@[inline] def decodeSymW (input : ByteArray) (h : Huffman) (pos : Nat) :
    Except Error (Nat × Nat) × Nat :=
  decodeGoW input h 15 1 0 0 0 pos

set_option maxRecDepth 4000 in
/-- Counted twin of `codes`: one step per iteration, plus the bit steps of the two symbol
decodes, one step per `readBits`, and `len` steps per back-reference copy. -/
def codesW (input : ByteArray) (limit : Nat) (lit dist : Huffman) (out : Out limit)
    (pos : Nat) : Except Error (Out limit × Nat) × Nat :=
  let q1 := decodeSymW input lit pos
  match q1.1 with
  | .error e => (.error e, 1 + q1.2)
  | .ok (sym, p1) =>
    if sym < 256 then
      if h : out.1.size < limit then
        let r := codesW input limit lit dist
          ⟨out.1.push sym.toUInt8, by simp [ByteArray.size_push]; omega⟩ p1
        (r.1, 1 + q1.2 + r.2)
      else (.error limitErr, 1 + q1.2)
    else if sym == 256 then (.ok (out, p1), 1 + q1.2)
    else if 29 ≤ sym - 257 then
      (.error (.malformed (pos / 8) "flate: invalid length symbol"), 1 + q1.2)
    else
      match readBits input p1 (lenExtra[sym - 257]?.getD 0) with
      | .error e => (.error e, 2 + q1.2)
      | .ok (le, p2) =>
        let len := lenBase[sym - 257]?.getD 0 + le
        let q3 := decodeSymW input dist p2
        match q3.1 with
        | .error e => (.error e, 2 + q1.2 + q3.2)
        | .ok (ds, p3) =>
          if 30 ≤ ds then
            (.error (.malformed (p2 / 8) "flate: invalid distance symbol"), 2 + q1.2 + q3.2)
          else
            match readBits input p3 (distExtra[ds]?.getD 0) with
            | .error e => (.error e, 3 + q1.2 + q3.2)
            | .ok (de, p4) =>
              let d := distBase[ds]?.getD 0 + de
              if hd : 0 < d ∧ d ≤ out.1.size then
                if hl : 0 < len ∧ out.1.size + len ≤ limit then
                  let r := codesW input limit lit dist
                    ⟨copyBack d hd.1 len out.1 hd.2, by rw [copyBack_size]; omega⟩ p4
                  (r.1, 3 + q1.2 + q3.2 + len + r.2)
                else (.error limitErr, 3 + q1.2 + q3.2)
              else
                (.error (.malformed (p3 / 8) "flate: invalid distance too far back"),
                  3 + q1.2 + q3.2)
termination_by limit - out.1.size
decreasing_by
  all_goals simp only [ByteArray.size_push, copyBack_size]
  all_goals omega

/-- Counted twin of `stored`: one step, plus one per byte copied. -/
def storedW (input : ByteArray) (limit : Nat) (out : Out limit) (pos : Nat) :
    Except Error (Out limit × Nat) × Nat :=
  let byte := (pos + 7) / 8
  if h : byte + 4 ≤ input.size then
    let len := input[byte].toNat ||| (input[byte + 1].toNat <<< 8)
    let nlen := input[byte + 2].toNat ||| (input[byte + 3].toNat <<< 8)
    if len + nlen != 65535 then
      (.error (.malformed byte "flate: invalid stored block lengths"), 1)
    else if input.size < byte + 4 + len then (.error (truncated ((byte + 4) * 8)), 1)
    else if hl : out.1.size + len ≤ limit then
      let chunk := input.extract (byte + 4) (byte + 4 + len)
      (.ok (⟨out.1 ++ chunk, by
          simp only [ByteArray.size_append, chunk, ByteArray.size_extract]; omega⟩,
        (byte + 4 + len) * 8), 1 + len)
    else (.error limitErr, 1)
  else (.error (truncated pos), 1)

/-- Counted twin of `readLengths`: one step per iteration, the bit steps of the symbol
decode, one step per `readBits`, and `n` steps per repeat of length `n`. -/
def readLengthsW (input : ByteArray) (cl : Huffman) (total : Nat) (acc : Array Nat)
    (pos : Nat) : Except Error (Array Nat × Nat) × Nat :=
  if _hdone : total ≤ acc.size then (.ok (acc, pos), 0)
  else
    let q1 := decodeSymW input cl pos
    match q1.1 with
    | .error e => (.error e, 1 + q1.2)
    | .ok (sym, p1) =>
      if sym < 16 then
        let r := readLengthsW input cl total (acc.push sym) p1
        (r.1, 1 + q1.2 + r.2)
      else
        let r : Except Error (Nat × Nat × Nat) :=
          if sym == 16 then
            match acc.back? with
            | none => .error (.malformed (pos / 8) "flate: invalid bit length repeat")
            | some prev => (readBits input p1 2).map fun (e, p) => (prev, 3 + e, p)
          else if sym == 17 then (readBits input p1 3).map fun (e, p) => (0, 3 + e, p)
          else (readBits input p1 7).map fun (e, p) => (0, 11 + e, p)
        match r with
        | .error e => (.error e, 2 + q1.2)
        | .ok (v, n, p2) =>
          if h : 0 < n ∧ acc.size + n ≤ total then
            let r' := readLengthsW input cl total (acc ++ Array.replicate n v) p2
            (r'.1, 2 + q1.2 + n + r'.2)
          else (.error (.malformed (pos / 8) "flate: invalid bit length repeat"), 2 + q1.2)
termination_by total - acc.size
decreasing_by
  all_goals simp only [Array.size_push, Array.size_append, Array.size_replicate]
  all_goals omega

/-- Cost charged for one `build` over `n` code lengths: the `any` check, the counting fold,
`leftOver` and `offsets` (15 steps each), the symbol table and the sorting fold. A model,
not a mechanised count: `build` is straight-line code made of folds over arrays of size `n`
(at most 286 here) and loops of 15 or 16 steps. -/
def buildCost (n : Nat) : Nat := 4 * n + 64

/-- Cost charged for one 9-bit lookup table (`Flate.mkTable`): 512 entries, each at most 9 bit
steps of `decodeGoB` plus one store. A model, like `buildCost`; charged for the dynamic
literal/length and distance codes (the code-length code is built without a table). -/
def tableCost : Nat := 5120

/-- Counted twin of `readDynamic`: one step per `readBits` (three header fields, one per
code-length code length), `buildCost` per table built, and the steps of `readLengthsW`. -/
def readDynamicW (input : ByteArray) (pos : Nat) :
    Except Error (Huffman × Huffman × Nat) × Nat :=
  match readBits input pos 5 with
  | .error e => (.error e, 1)
  | .ok (hlit, p1) =>
  match readBits input p1 5 with
  | .error e => (.error e, 2)
  | .ok (hdist, p2) =>
  match readBits input p2 4 with
  | .error e => (.error e, 3)
  | .ok (hclen, p3) =>
  if 286 < hlit + 257 ∨ 30 < hdist + 1 then
    (.error (.malformed (pos / 8) "flate: too many length or distance symbols"), 3)
  else
  let c1 := 3 + (clOrder.take (hclen + 4)).length
  match readClLengths input (clOrder.take (hclen + 4)) (Array.replicate 19 0) p3 with
  | .error e => (.error e, c1)
  | .ok (cll, p4) =>
  let c2 := c1 + buildCost cll.size
  match build .codeLengths cll with
  | .error _ => (.error (.malformed (p3 / 8) "flate: invalid code lengths set"), c2)
  | .ok cl =>
  let q := readLengthsW input cl (hlit + 257 + (hdist + 1)) #[] p4
  match q.1 with
  | .error e => (.error e, c2 + q.2)
  | .ok (lens, p5) =>
  if lens[256]?.getD 0 == 0 then
    (.error (.malformed (p4 / 8) "flate: invalid code -- missing end-of-block"), c2 + q.2)
  else
  let c3 := c2 + q.2 + buildCost (lens.extract 0 (hlit + 257)).size + tableCost
  match build .litOrDist (lens.extract 0 (hlit + 257)) with
  | .error _ => (.error (.malformed (p4 / 8) "flate: invalid literal/lengths set"), c3)
  | .ok lit =>
  let c4 := c3 + buildCost (lens.extract (hlit + 257) (hlit + 257 + (hdist + 1))).size + tableCost
  match build .litOrDist (lens.extract (hlit + 257) (hlit + 257 + (hdist + 1))) with
  | .error _ => (.error (.malformed (p4 / 8) "flate: invalid distances set"), c4)
  | .ok dist => (.ok (lit, dist, p5), c4)

/-- Counted twin of the body of one `blocks` iteration (after the 3-bit header). -/
def blockBodyW (input : ByteArray) (limit : Nat) (out : Out limit) (pos p1 btype : Nat) :
    Except Error (Out limit × Nat) × Nat :=
  if btype == 0 then storedW input limit out p1
  else if btype == 1 then codesW input limit fixedLit fixedDist out p1
  else if btype == 2 then
    let q := readDynamicW input p1
    match q.1 with
    | .error e => (.error e, q.2)
    | .ok (lit, dist, p2) =>
      let c := codesW input limit lit dist out p2
      (c.1, q.2 + c.2)
  else (.error (.malformed (pos / 8) "flate: invalid block type"), 0)

/-- Counted twin of `blocks`: two steps per block (iteration and header read) plus the steps
of the block body. The fixed codes `fixedLit`/`fixedDist` are global constants, built once,
and cost nothing per block. -/
def blocksW (input : ByteArray) (limit : Nat) (out : Out limit) (pos : Nat) :
    Except Error (Out limit × Nat) × Nat :=
  match readBits input pos 3 with
  | .error e => (.error e, 1)
  | .ok (hdr, p1) =>
    let final := hdr &&& 1
    let r := blockBodyW input limit out pos p1 (hdr >>> 1)
    match r.1 with
    | .error e => (.error e, 2 + r.2)
    | .ok (out', p') =>
      if final == 1 then (.ok (out', p'), 2 + r.2)
      else if _h : pos < p' ∧ p' ≤ input.size * 8 then
        let q := blocksW input limit out' p'
        (q.1, 2 + r.2 + q.2)
      else (.error (.malformed (pos / 8) "flate: internal: no progress"), 2 + r.2)
termination_by input.size * 8 - pos

/-- Counted twin of `inflateAt`. -/
def inflateAtW (limit : Nat) (input : ByteArray) (pos : Nat) :
    Except Error (Out limit × Nat) × Nat :=
  blocksW input limit ⟨ByteArray.empty, by simp [ByteArray.size_empty]⟩ pos

/-- Counted twin of `zlibDecodeOut`: one step for the header, the steps of `inflateAtW`, and
one step per output byte for the Adler-32 check when it runs. -/
def zlibDecodeOutW (limit : Nat) (input : ByteArray) (checkAdler : Bool) :
    Except Error (Out limit) × Nat :=
  if h : 2 ≤ input.size then
    let cmf := input[0].toNat
    let flg := input[1].toNat
    if cmf &&& 15 != 8 then (.error (.malformed 0 "zlib: unknown compression method"), 1)
    else if 7 < cmf >>> 4 then (.error (.malformed 0 "zlib: invalid window size"), 1)
    else if (cmf * 256 + flg) % 31 != 0 then
      (.error (.malformed 1 "zlib: incorrect header check"), 1)
    else if flg &&& 32 != 0 then (.error (.unsupported "zlib: preset dictionary (FDICT)"), 1)
    else
      let q := inflateAtW limit input 16
      match q.1 with
      | .error e => (.error e, 1 + q.2)
      | .ok (out, p) =>
        if !checkAdler then (.ok out, 1 + q.2)
        else
          let i := (p + 7) / 8
          if hi : i + 4 ≤ input.size then
            let stored := (input[i].toNat <<< 24) ||| (input[i + 1].toNat <<< 16) |||
              (input[i + 2].toNat <<< 8) ||| input[i + 3].toNat
            if stored == adler32 out.1 then (.ok out, 1 + q.2 + out.1.size)
            else (.error (.malformed i "zlib: incorrect data check"), 1 + q.2 + out.1.size)
          else (.error (.malformed i "zlib: missing Adler-32 trailer"), 1 + q.2)
  else (.error (.malformed 0 "zlib: truncated header"), 1)

/-- Counted twin of `flateDecode`. -/
def flateDecodeW (limits : Limits) (input : ByteArray) (checkAdler : Bool := true) :
    Except Error ByteArray × Nat :=
  let q := zlibDecodeOutW limits.maxDecodedStreamBytes input checkAdler
  (q.1.map (·.1), q.2)

end SafePdf.Spec.FlateWork
