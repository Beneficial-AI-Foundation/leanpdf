import LeanPdf.Core.Limits
import LeanPdf.Core.Object
import LeanPdf.Core.Doc.Nav
import LeanPdf.Core.Raster.Geom
import LeanPdf.Core.Doc.OptionalContent
import LeanPdf.Core.Doc.OpenSettings
import LeanPdf.Core.Doc.Attachments
import LeanPdf.Core.Crypt
import LeanPdf.Core.Font.Std14
import LeanPdf.Shell.App.Marks

/-!
# Document worker protocol (task 12.2a; Plan.md §6 Phase 12 "Restricted, stoppable document worker")

The wire format between the viewer (client) and the document worker
(`LeanPdf.Shell.Worker.Main`, a separate process that receives the document **bytes**, never a
path, and answers over stdin/stdout). Pure, `IO`-free and Tk-free, so that the client side
(the GUI, task 12.2c) and the worker share one definition, and the theorems below hold for
both directions.

**Frames.** Every message is one frame: a 4-byte big-endian payload length, then the payload.
The payload is the message: one tag byte, then its fields. Fields are encoded by small
`Codec`s: LEB128 numbers (at most `maxNatBytes` = 20 bytes, so numbers below `2^140`; numbers
that come from the text of a PDF at most `maxWideBytes` = 256 bytes, below `2^1792`, more than any
number token of 255 bytes), zigzag integers, rationals as numerator and denominator,
length-prefixed byte strings and UTF-8 strings, Booleans as 0/1, options and tagged unions with a tag byte, lists with a count.

**Caps** come from `Limits`: a request payload is at most `requestCap` (`maxInputBytes` + 64,
including the fields of either open request), a response payload at most `responseCap` (a
`maxPageSide`² RGBA image plus 1 MiB). A header above the cap is an error before any payload
byte is read (`decodeFrame_tooLong`); a list count above the bytes left is rejected before any
item is decoded; a number longer than its bound (20 or 256 bytes) is rejected. Every decoder is total and
structurally bounded by the frame: malformed input gives a `DecodeError`, never a crash.

**Theorems** (standard axioms only):
* `Codec.rt` (every codec), `decodeBody_rt`, `request_roundtrip`, `response_roundtrip`:
  `decode (encode m) = .ok m` for every valid message (numbers in range);
* `decodeFrame_at`, `decodeFrame_encodeFrame`, `request_frame_roundtrip`,
  `response_frame_roundtrip`: framed round trip (within the cap), at any position of a buffer;
* `decodeStream_encodeFrames`, `request_stream`, `response_stream`: a stream of encoded
  messages decodes back to the list;
* `decodeFrame_prefix`, `request_prefix`, `response_prefix`: a strict prefix of a frame is
  `incomplete`, never a complete message;
* `decodeFrame_tooLong`, `decodeFrame_next_le`, `frame_bounded`: bounded message sizes;
* task 12.2d: the requests `render` (now with a layers state), `pageIndex` (the viewer's
  selection/search index: cells with text, separator, page-space box and line; line
  directions; hidden flags) and `viewLinks` (the viewer's links, `Action`), and their
  responses, are covered by the same round-trip and framing theorems (their codecs carry
  `rt`); the startup configuration (`StartConfig`, command-line flags) carries the limits as
  hexadecimal `limitsC` bytes: `hexDec_hexEnc`, `limitsOfHex_limitsHex` (round trip).
* task 16.11 (issue #38): the request `renderRegion` (tag 12; tag 11 is `openDocUser`: page, zoom, rotation, layers
  state, then the window `x y w h` in page-image pixels), answered by `image`; the same
  theorems cover it (`renderRegion_roundtrip` at the new tag). `responseCap` grows to hold a
  `maxRegionPixels` window whatever `Limits.maxPageSide` is (`region_le_responseCap`), and
  `Request.region?` refuses an empty window or one above `maxRegionPixels` before sending
  (`Request.region?_pixels`); the worker refuses the same, and windows past the page.
* tasks 13.4d, 29.6: the `image` response carries a `complete` flag (`false`: the render work
  allowance was spent and the bytes are a page or tile drawn partly). It is one more `bool`
  field of the same codec, so every theorem above covers it (`image_roundtrip`,
  `image_frame_roundtrip`); `region_answer_size` counts the whole encoded answer to a region
  request, tag, numbers and flag included, against `responseCap`, and `region_answer_roundtrip`
  concludes that every such answer, complete or not, crosses the pipe as sent.
* task 29.7a (from 13.13a, 13.59): the requests `docFacts` (tag 13) and `attachment i` (tag 14; tag
  numbers: ledger D31 (4)), answered by `docFacts` (tag 11: `DocFacts`, what the shells read from
  the document when they open it) and `attachment` (tag 12: the decoded bytes); and the pages' font
  needs in `pageInfo`. Round trip, framing, cut frames: `docFacts_request_roundtrip`,
  `attachment_request_roundtrip`, `facts_request_frame_roundtrip`, `facts_request_stream`,
  `docFacts_roundtrip`, `docFacts_frame_roundtrip`, `docFacts_prefix`, `attachment_roundtrip`,
  `attachment_frame_roundtrip`, `attachment_prefix`, `facts_stream`. Sizes: both requests always fit
  `requestCap`; `attachment_fits` (bytes within `Limits.maxDecodedStreamBytes` make a valid answer
  within `responseCap`; `default_attachments_fit`), `pageFacts_annots_size_le`,
  `frameResponse_fits`, `frameRequest_fits` (a message within its cap is sent as it is). The wire
  forms come back to the core values: `OpenFacts.toSettings_ofSettings`,
  `LayersFacts.toConfig_ofConfig`, `StoreFacts.toStore_ofStore`.
  **Facts have no size bound of their own.** They grow with the file: about 15 bytes a page, and
  every saved mark three times (the scan's entry, the store's mark, its saved copy). The default cap
  is 1 GiB + 1 MiB, so only a file with several hundred MiB of ink strokes or note texts of ours can
  pass it. Such an answer, or one with a number above `2^1792`, is not cut: `frameResponse` sends the
  error `responseTooLarge` with a sentence instead, and the client refuses the open with it.
  **A compromised worker** chooses every byte of an answer. Two checks keep the client's own
  arithmetic and recursion bounded: a decimal's scale is at most `maxDecimalScale` (the client
  computes `10 ^ scale`), and a flattened `/Order` has at most `maxOrderItems` items (the client
  rebuilds the tree by recursion).
  **No protocol version:** the worker is built with the GUI from one tree and found next to it;
  mixed builds are not supported.
* task 29.7b (from 13.13b): a save in the worker. The requests `saveBuild store date ivSeed` (tag
  15), `strictCheck bytes store plan` (tag 16; for a fresh worker, it needs no open document) and
  `preview store date` (tag 17), answered by `saveUpdate update plan` (tag 13: only the bytes after
  the original ones), `checked marks` (tag 14) and `preview update?` (tag 15). `PlanFacts` is what
  the check has to know of the plan and of the original document: the ids written and deleted, the
  rectangles the notes' icons were planned at, and the original's page list. The client only passes
  it on. Round trip, framing, cut frames: `saveBuild_request_roundtrip`,
  `strictCheck_request_roundtrip`, `preview_request_roundtrip`, their `_frame_roundtrip`s and
  `_prefix`es, `save_request_stream`, `saveUpdate_roundtrip`, `checked_roundtrip`,
  `preview_roundtrip`, their `_frame_roundtrip`s and `_prefix`es, `save_stream`. Sizes:
  `saveBuild_size`, `strictCheck_size`, `saveBuild_fits`, `strictCheck_fits`, `saveUpdate_fits`,
  `preview_fits`.
  **A save near the input cap.** `strictCheck` carries the output and the marks in one frame of at
  most `requestCap` = `maxInputBytes + 64` bytes, so an output within the input cap can be too large
  together with its marks. Such a request is not sent (`frameRequest_none_iff`) and the client has a
  sentence for it (`Request.refusalText`). Neither viewer can reach this with the default limits:
  both refuse a save whose expected output is above their 192 MiB work pool, and such an output
  leaves 832 MiB for the marks and the plan (`Client.pool_strictCheck_fits`).

The proofs track one invariant, `At bs p e` (the bytes `e` occur in `bs` at `p`); every
combinator (`pair`, `iso`, `sigma`, `list`, …) carries its round trip, so a message type's
round trip is the combinator's field.
-/

namespace LeanPdf.Shell.Worker.Protocol

open LeanPdf LeanPdf.Core

/-- Why a byte string does not decode. -/
inductive DecodeError where
  /-- The input ends inside a field starting at `pos`. -/
  | truncated (pos : Nat)
  /-- Unknown tag `tag` before position `pos`. -/
  | badTag (pos : Nat) (tag : Nat)
  /-- An out-of-range value at `pos` (over-long number, zero denominator, bad UTF-8, a list
  count above the bytes left, a Boolean other than 0/1). -/
  | badValue (pos : Nat)
  /-- A frame header announces `len` bytes, above the cap `cap`. -/
  | tooLong (len cap : Nat)
  /-- The message ends at `pos`, before the end of its frame. -/
  | trailing (pos : Nat)
  deriving Repr, DecidableEq, Inhabited

/-- A decoder: bytes and a start position to a value and the position after it. -/
abbrev Dec (α : Type) := ByteArray → Nat → Except DecodeError (α × Nat)

/-- `e` occurs in `bs` at position `p` (the invariant of every round-trip proof). -/
def At (bs : ByteArray) (p : Nat) (e : ByteArray) : Prop :=
  p ≤ bs.size ∧ ∃ r, bs.data.toList.drop p = e.data.toList ++ r

/-- A byte array's size is its byte list's length. -/
theorem size_eq_length (b : ByteArray) : b.size = b.data.toList.length := by
  simp [ByteArray.size_data]

/-- Splitting an occurrence of `a ++ b`. -/
theorem At.append {bs : ByteArray} {p : Nat} {a b : ByteArray} (h : At bs p (a ++ b)) :
    At bs p a ∧ At bs (p + a.size) b := by
  obtain ⟨hp, r, hr⟩ := h
  have hp' := hp
  rw [size_eq_length bs] at hp'
  simp only [ByteArray.data_append, Array.toList_append, List.append_assoc] at hr
  have hl := congrArg List.length hr
  simp only [List.length_drop, List.length_append] at hl
  refine ⟨⟨hp, _, hr⟩, ⟨?_, r, ?_⟩⟩
  · rw [size_eq_length bs, size_eq_length a]; omega
  · rw [← List.drop_drop, hr, size_eq_length, List.drop_left]

/-- An occurring single byte is the byte at `p`. -/
theorem At.byte {bs : ByteArray} {p : Nat} {b : UInt8} (h : At bs p ⟨#[b]⟩) :
    ∃ hp : p < bs.size, bs[p] = b := by
  obtain ⟨_, r, hr⟩ := h
  have h1 : bs.data.toList[p]? = some b := by
    rw [← List.head?_drop, hr]; rfl
  rw [Array.getElem?_toList] at h1
  have hp : p < bs.size := by
    rw [← ByteArray.size_data]
    exact (Array.getElem?_eq_some_iff.mp h1).1
  refine ⟨hp, ?_⟩
  have : bs[p]? = some b := h1
  rw [getElem?_pos bs p hp] at this
  exact Option.some.inj this

/-- An occurrence lies inside the buffer. -/
theorem At.le {bs : ByteArray} {p : Nat} {e : ByteArray} (h : At bs p e) :
    p + e.size ≤ bs.size := by
  obtain ⟨hp, r, hr⟩ := h
  have := congrArg List.length hr
  rw [size_eq_length bs] at hp
  simp only [List.length_drop, List.length_append] at this
  rw [size_eq_length bs, size_eq_length e]
  omega

/-- Extracting an occurrence gives it back. -/
theorem At.extract {bs : ByteArray} {p : Nat} {e : ByteArray} (h : At bs p e) :
    bs.extract p (p + e.size) = e := by
  obtain ⟨_, r, hr⟩ := h
  apply ByteArray.ext
  apply Array.ext'
  rw [ByteArray.data_extract, Array.toList_extract, List.extract_eq_take_drop, hr,
    Nat.add_sub_cancel_left, size_eq_length, List.take_left]

/-- `e` occurs in `a ++ e ++ c` right after `a`. -/
theorem At.ofAppend (a e c : ByteArray) : At (a ++ e ++ c) a.size e :=
  ⟨by simp [ByteArray.size_append]; omega, c.data.toList, by
    simp only [ByteArray.data_append, Array.toList_append, List.append_assoc,
      size_eq_length]
    exact List.drop_left⟩

/-- Bytes of an occurrence, by index. -/
theorem At.getElem? {bs : ByteArray} {p : Nat} {e : ByteArray} (h : At bs p e) {i : Nat}
    (hi : i < e.size) : bs[p + i]? = e[i]? := by
  obtain ⟨_, r, hr⟩ := h
  have h1 : (bs.data.toList.drop p)[i]? = (e.data.toList ++ r)[i]? := by rw [hr]
  rw [List.getElem?_drop, List.getElem?_append_left (by rw [← size_eq_length]; exact hi),
    Array.getElem?_toList, Array.getElem?_toList] at h1
  exact h1

/-- **A codec**: an encoder, a decoder, a validity check (numbers in range) and the proof
that the decoder reads back every valid value wherever its encoding occurs. -/
structure Codec (α : Type) where
  /-- Encoder. -/
  enc : α → ByteArray
  /-- Decoder. -/
  dec : Dec α
  /-- Encodable values (numbers in the codec's range). -/
  valid : α → Bool
  /-- **Round trip**: a valid value decodes from any occurrence of its encoding. -/
  rt : ∀ x bs p, valid x = true → At bs p (enc x) → dec bs p = .ok (x, p + (enc x).size)

namespace Codec

/-- One byte. -/
def u8 : Codec UInt8 where
  enc b := ⟨#[b]⟩
  dec bs p := if h : p < bs.size then .ok (bs[p], p + 1) else .error (.truncated p)
  valid _ := true
  rt x bs p _ h := by
    obtain ⟨hp, hb⟩ := h.byte
    simp [hp, hb] <;> rfl

/-- Nothing (zero bytes). -/
def unit : Codec Unit where
  enc _ := .empty
  dec _ p := .ok ((), p)
  valid _ := true
  rt _ _ _ _ _ := by simp

/-- Two values one after the other. -/
def pair {α β : Type} (ca : Codec α) (cb : Codec β) : Codec (α × β) where
  enc x := ca.enc x.1 ++ cb.enc x.2
  dec bs p := match ca.dec bs p with
    | .error e => .error e
    | .ok (a, q) => match cb.dec bs q with
      | .error e => .error e
      | .ok (b, r) => .ok ((a, b), r)
  valid x := ca.valid x.1 && cb.valid x.2
  rt x bs p hv h := by
    obtain ⟨h1, h2⟩ := h.append
    simp only [Bool.and_eq_true] at hv
    simp only [ca.rt _ _ _ hv.1 h1, cb.rt _ _ _ hv.2 h2]
    simp [ByteArray.size_append, Nat.add_assoc]

/-- A codec through an encoding `f` and a partial inverse `g` (`none`: `badValue`). -/
def partialIso {α β : Type} (c : Codec β) (f : α → β) (g : β → Option α)
    (hg : ∀ a, g (f a) = some a) : Codec α where
  enc a := c.enc (f a)
  dec bs p := match c.dec bs p with
    | .error e => .error e
    | .ok (b, q) => match g b with
      | some a => .ok (a, q)
      | none => .error (.badValue p)
  valid a := c.valid (f a)
  rt a bs p hv h := by
    rw [c.rt _ _ _ hv h]
    simp [hg]

/-- A codec restricted to the values satisfying `p` (task 13.59): a decoded value outside is
`badValue`, and only values satisfying `p` are valid. -/
def guarded {α : Type} (c : Codec α) (p : α → Bool) : Codec α where
  enc := c.enc
  dec bs q := match c.dec bs q with
    | .error e => .error e
    | .ok (a, r) => if p a then .ok (a, r) else .error (.badValue q)
  valid a := c.valid a && p a
  rt a bs q hv h := by
    simp only [Bool.and_eq_true] at hv
    rw [c.rt _ _ _ hv.1 h]
    simp [hv.2]

/-- A codec through `f` with a left inverse `g` (`g ∘ f = id`). -/
def iso {α β : Type} (c : Codec β) (f : α → β) (g : β → α) (hg : ∀ a, g (f a) = a) : Codec α :=
  partialIso c f (fun b => some (g b)) (fun a => by simp [hg])

/-- LEB128. -/
def encNat (n : Nat) : ByteArray :=
  if n < 128 then ⟨#[n.toUInt8]⟩ else ⟨#[(n % 128 + 128).toUInt8]⟩ ++ encNat (n / 128)
termination_by n
decreasing_by omega

/-- At most this many LEB128 bytes per number of `nat` (numbers below `2^140`), so decoding one
costs at most 20 steps; `wideNat` allows `maxWideBytes`. -/
def maxNatBytes : Nat := 20

/-- Decode LEB128 with at most `fuel` bytes. -/
def decNatAux : Nat → ByteArray → Nat → Except DecodeError (Nat × Nat)
  | 0, _, p => .error (.badValue p)
  | fuel + 1, bs, p =>
    if h : p < bs.size then
      let b := bs[p]
      if b < 128 then .ok (b.toNat, p + 1)
      else match decNatAux fuel bs (p + 1) with
        | .error e => .error e
        | .ok (n, q) => .ok (b.toNat - 128 + 128 * n, q)
    else .error (.truncated p)

/-- `Nat.toUInt8` is exact below 256. -/
theorem toUInt8_toNat {n : Nat} (h : n < 256) : n.toUInt8.toNat = n := by
  simp [Nat.toUInt8, UInt8.toNat_ofNat']; omega

/-- LEB128 round trip. -/
theorem decNatAux_rt : ∀ (fuel n : Nat) (bs : ByteArray) (p : Nat), n < 2 ^ (7 * (fuel + 1)) →
    At bs p (encNat n) → decNatAux (fuel + 1) bs p = .ok (n, p + (encNat n).size)
  | fuel, n, bs, p, hn, h => by
    rw [encNat] at h ⊢
    by_cases h128 : n < 128
    · simp only [h128, ite_true] at h ⊢
      obtain ⟨hp, hb⟩ := h.byte
      have hlt : n.toUInt8 < 128 := by
        rw [UInt8.lt_iff_toNat_lt, toUInt8_toNat (by omega)]; simpa using h128
      simp [decNatAux, hp, hb, hlt, toUInt8_toNat (show n < 256 by omega)] <;> rfl
    · simp only [h128, ite_false] at h ⊢
      obtain ⟨h1, h2⟩ := h.append
      obtain ⟨hp, hb⟩ := h1.byte
      have hsz : (⟨#[(n % 128 + 128).toUInt8]⟩ : ByteArray).size = 1 := rfl
      rw [hsz] at h2
      have hlt : ¬ (n % 128 + 128).toUInt8 < 128 := by
        rw [UInt8.lt_iff_toNat_lt, toUInt8_toNat (by omega)]; simp
      cases fuel with
      | zero => simp at hn <;> omega
      | succ fuel =>
      have hn' : n / 128 < 2 ^ (7 * (fuel + 1)) := by
        have : 2 ^ (7 * (fuel + 1 + 1)) = 2 ^ (7 * (fuel + 1)) * 128 := by
          rw [show 7 * (fuel + 1 + 1) = 7 * (fuel + 1) + 7 by omega, Nat.pow_add]
        rw [this] at hn
        exact (Nat.div_lt_iff_lt_mul (by decide)).mpr hn
      have ih := decNatAux_rt fuel (n / 128) bs (p + 1) hn' h2
      rw [decNatAux]
      simp only [hp, ↓reduceDIte, hb, hlt, ite_false, ih]
      rw [toUInt8_toNat (by omega), ByteArray.size_append, hsz]
      simp only [Except.ok.injEq, Prod.mk.injEq]
      omega

/-- A natural number below `2^140`, LEB128. -/
def nat : Codec Nat where
  enc := encNat
  dec := decNatAux maxNatBytes
  valid n := decide (n < 2 ^ (7 * maxNatBytes))
  rt n bs p hv h := decNatAux_rt (maxNatBytes - 1) n bs p (by
    have : maxNatBytes - 1 + 1 = maxNatBytes := rfl
    rw [this]; simpa using hv) h

/-- At most this many LEB128 bytes for a number that comes from the text of a PDF (task 29.7a):
numbers below `2^1792`. A number token has at most 255 bytes (`Core.Lex.maxNumberLen`), so it is
below `10^255 < 2^848`, and so is the denominator of a real; the rest is room for sums of two. -/
def maxWideBytes : Nat := 256

/-- A natural number below `2^1792`, LEB128 (task 29.7a). The bytes are those of `nat`; only the
range differs, so that a document with a 50-digit coordinate opens through the worker as it does
in process. -/
def wideNat : Codec Nat where
  enc := encNat
  dec := decNatAux maxWideBytes
  valid n := decide (n.log2 < 7 * maxWideBytes)
  rt n bs p hv h := decNatAux_rt (maxWideBytes - 1) n bs p (by
    have hn : n.log2 < 7 * (maxWideBytes - 1 + 1) := of_decide_eq_true hv
    by_cases h0 : n = 0
    · rw [h0]; exact Nat.two_pow_pos _
    · exact (Nat.log2_lt h0).mp hn) h

/-- A byte string: its length, then the bytes (copied out with `extract`). -/
def bytes : Codec ByteArray where
  enc b := encNat b.size ++ b
  dec bs p := match nat.dec bs p with
    | .error e => .error e
    | .ok (n, q) => if q + n ≤ bs.size then .ok (bs.extract q (q + n), q + n)
      else .error (.truncated q)
  valid b := nat.valid b.size
  rt b bs p hv h := by
    obtain ⟨h1, h2⟩ := h.append
    have hn := nat.rt _ _ _ hv h1
    simp only [nat] at hn
    simp only [nat, hn, h2.le, ↓reduceIte]
    rw [h2.extract, ByteArray.size_append, Nat.add_assoc]

/-- No value: decoding reports the unknown tag `t`. -/
def reject (t : Nat) : Codec Empty where
  enc x := x.elim
  dec _ p := .error (.badTag p t)
  valid x := x.elim
  rt x := x.elim

/-- A tagged union: one tag byte `t`, then the payload in codec `cs t`. -/
def sigma {β : Nat → Type} (cs : (t : Nat) → Codec (β t)) : Codec ((t : Nat) × β t) where
  enc x := ⟨#[x.1.toUInt8]⟩ ++ (cs x.1).enc x.2
  dec bs p := if h : p < bs.size then
      ((cs bs[p].toNat).dec bs (p + 1)).map fun yq => (⟨bs[p].toNat, yq.1⟩, yq.2)
    else .error (.truncated p)
  valid x := decide (x.1 < 256) && (cs x.1).valid x.2
  rt x bs p hv h := by
    obtain ⟨t, y⟩ := x
    simp only [Bool.and_eq_true, decide_eq_true_eq] at hv
    obtain ⟨h1, h2⟩ := h.append
    obtain ⟨hp, hb⟩ := h1.byte
    have ht : bs[p].toNat = t := by rw [hb]; exact toUInt8_toNat hv.1
    have hsz : (⟨#[t.toUInt8]⟩ : ByteArray).size = 1 := rfl
    rw [hsz] at h2
    simp only [hp, ↓reduceDIte]
    generalize bs[p].toNat = t' at ht ⊢
    subst ht
    rw [(cs t').rt _ _ _ hv.2 h2]
    simp only [Except.map, ByteArray.size_append, hsz, Except.ok.injEq, Prod.mk.injEq, true_and]
    omega

/-- A Boolean as one byte 0/1 (other bytes: `badValue`). -/
def bool : Codec Bool :=
  partialIso u8 (fun b => if b then 1 else 0)
    (fun x => if x = 0 then some false else if x = 1 then some true else none)
    (fun b => by cases b <;> decide)

/-- Zigzag mapping of integers to naturals (0, -1, 1, -2, … ↦ 0, 1, 2, 3, …). -/
def zigzag (i : Int) : Nat := if 0 ≤ i then 2 * i.toNat else 2 * (-i).toNat - 1

/-- The inverse of `zigzag`. -/
def unzigzag (n : Nat) : Int := if n % 2 = 0 then ((n / 2 : Nat) : Int) else -(((n + 1) / 2 : Nat) : Int)

/-- `unzigzag` inverts `zigzag`. -/
theorem unzigzag_zigzag (i : Int) : unzigzag (zigzag i) = i := by
  unfold zigzag unzigzag
  split <;> split <;> omega

/-- An integer, zigzag then LEB128. -/
def int : Codec Int := iso nat zigzag unzigzag unzigzag_zigzag

/-- An integer from the text of a PDF, zigzag then LEB128 (`wideNat`). -/
def wideInt : Codec Int := iso wideNat zigzag unzigzag unzigzag_zigzag

/-- A rational as numerator and denominator (`wideInt`, `wideNat`); a zero denominator is `badValue` (the result is normalised by `mkRat`). -/
def rat : Codec Rat :=
  partialIso (pair wideInt wideNat) (fun q => (q.num, q.den))
    (fun x => if x.2 = 0 then none else some (mkRat x.1 x.2))
    (fun q => by simp [q.den_nz, Rat.mkRat_self])

/-- A string as UTF-8 bytes; invalid UTF-8 is `badValue`. -/
def string : Codec String :=
  partialIso bytes String.toUTF8 String.fromUTF8?
    (fun s => by
      have h : s.toByteArray.IsValidUTF8 := s.isValidUTF8
      simp [String.fromUTF8?, h])

/-- The payload types of `option`. -/
def OptionP (α : Type) : Nat → Type
  | 0 => Unit
  | 1 => α
  | _ => Empty

/-- The payload codecs of `option`. -/
def optionCs {α : Type} (c : Codec α) : (t : Nat) → Codec (OptionP α t)
  | 0 => unit
  | 1 => c
  | t + 2 => reject (t + 2)

/-- An optional value: tag 0 (none) or 1 then the value. -/
def option {α : Type} (c : Codec α) : Codec (Option α) :=
  iso (sigma (optionCs c))
    (fun | none => ⟨0, ()⟩ | some a => ⟨1, a⟩)
    (fun | ⟨0, _⟩ => none | ⟨1, a⟩ => some a | ⟨_ + 2, e⟩ => e.elim)
    (fun o => by cases o <;> rfl)

/-- The items of a list, one after the other (the specification of `encList`). -/
def encItems {α : Type} (c : Codec α) : List α → ByteArray
  | [] => .empty
  | x :: xs => c.enc x ++ encItems c xs

/-- The fast item encoder (`foldl`) is the specification. -/
theorem foldl_encItems {α : Type} (c : Codec α) (xs : List α) (init : ByteArray) :
    xs.foldl (fun acc x => acc ++ c.enc x) init = init ++ encItems c xs := by
  induction xs generalizing init with
  | nil => simp [encItems]
  | cons x xs ih => rw [List.foldl_cons, ih, encItems, ByteArray.append_assoc]

/-- Decode `n` items, accumulating them in reverse. -/
def decItems {α : Type} (c : Codec α) : Nat → ByteArray → Nat → List α →
    Except DecodeError (List α × Nat)
  | 0, _, p, acc => .ok (acc.reverse, p)
  | n + 1, bs, p, acc =>
    match c.dec bs p with
    | .error e => .error e
    | .ok (x, q) => decItems c n bs q (x :: acc)

/-- Items round trip. -/
theorem decItems_rt {α : Type} (c : Codec α) (bs : ByteArray) :
    ∀ (xs acc : List α) (p : Nat), xs.all c.valid = true → At bs p (encItems c xs) →
      decItems c xs.length bs p acc = .ok (acc.reverse ++ xs, p + (encItems c xs).size)
  | [], acc, p, _, _ => by simp [decItems, encItems]
  | x :: xs, acc, p, hv, h => by
    simp only [List.all_cons, Bool.and_eq_true] at hv
    rw [encItems] at h ⊢
    obtain ⟨h1, h2⟩ := h.append
    simp only [List.length_cons, decItems, c.rt _ _ _ hv.1 h1]
    rw [decItems_rt c bs xs (x :: acc) _ hv.2 h2]
    simp [ByteArray.size_append, Nat.add_assoc]

/-- Non-empty items: no more items than bytes. -/
theorem length_le_encItems {α : Type} (c : Codec α) (hne : ∀ x, 0 < (c.enc x).size) :
    ∀ xs : List α, xs.length ≤ (encItems c xs).size
  | [] => by simp
  | x :: xs => by
    have := hne x
    have := length_le_encItems c hne xs
    simp only [List.length_cons, encItems, ByteArray.size_append]
    omega

/-- A list: its length, then its items. Items must encode to at least one byte (`hne`), so
that a count larger than the bytes left is rejected before any item is decoded. -/
def list {α : Type} (c : Codec α) (hne : ∀ x, 0 < (c.enc x).size) : Codec (List α) where
  enc xs := xs.foldl (fun acc x => acc ++ c.enc x) (encNat xs.length)
  dec bs p := match nat.dec bs p with
    | .error e => .error e
    | .ok (n, q) => if n ≤ bs.size - q then decItems c n bs q [] else .error (.badValue p)
  valid xs := nat.valid xs.length && xs.all c.valid
  rt xs bs p hv h := by
    simp only [Bool.and_eq_true] at hv
    rw [foldl_encItems] at h ⊢
    obtain ⟨h1, h2⟩ := h.append
    have hn := nat.rt _ _ _ hv.1 h1
    have hle := h2.le
    have hl := length_le_encItems c hne xs
    simp only [nat] at hn
    have hc : xs.length ≤ bs.size - (p + (encNat xs.length).size) := by omega
    simp only [nat, hn, hc, ↓reduceIte]
    rw [decItems_rt c bs xs [] _ hv.2 h2]
    simp [ByteArray.size_append, Nat.add_assoc]

/-- A one-byte array has size 1. -/
@[simp] theorem size_single (b : UInt8) : (⟨#[b]⟩ : ByteArray).size = 1 := rfl

/-- Bytes encode non-empty. -/
theorem u8_ne (x : UInt8) : 0 < (u8.enc x).size := by simp [u8]

/-- Numbers encode non-empty. -/
theorem nat_ne (n : Nat) : 0 < (nat.enc n).size := by
  simp only [nat]; rw [encNat]; split
  · simp
  · simp [ByteArray.size_append]; omega

/-- Wide numbers encode non-empty (as `nat`). -/
theorem wideNat_ne (n : Nat) : 0 < (wideNat.enc n).size := nat_ne n

/-- Tagged values encode non-empty (the tag). -/
theorem sigma_ne {β : Nat → Type} (cs : (t : Nat) → Codec (β t)) (x : (t : Nat) × β t) :
    0 < ((sigma cs).enc x).size := by
  simp [sigma, ByteArray.size_append, size_single]; omega

/-- A pair is non-empty when its first component is. -/
theorem pair_ne_left {α β : Type} (ca : Codec α) (cb : Codec β) (h : ∀ x, 0 < (ca.enc x).size)
    (x : α × β) : 0 < ((pair ca cb).enc x).size := by
  have := h x.1
  simp only [pair, ByteArray.size_append]; omega

/-- `partialIso` keeps non-emptiness. -/
theorem partialIso_ne {α β : Type} (c : Codec β) (f : α → β) (g : β → Option α) (hg)
    (h : ∀ x, 0 < (c.enc x).size) (x : α) : 0 < ((partialIso c f g hg).enc x).size := h (f x)

/-- `iso` keeps non-emptiness. -/
theorem iso_ne {α β : Type} (c : Codec β) (f : α → β) (g : β → α) (hg)
    (h : ∀ x, 0 < (c.enc x).size) (x : α) : 0 < ((iso c f g hg).enc x).size := h (f x)

end Codec

/-! ## Frames -/

/-- The 4-byte big-endian length header of a frame (`len < 2^32`). -/
def header (len : Nat) : ByteArray :=
  ⟨#[(len / 16777216 % 256).toUInt8, (len / 65536 % 256).toUInt8, (len / 256 % 256).toUInt8,
    (len % 256).toUInt8]⟩

/-- The length in the 4-byte header at `p`, `none` when fewer than 4 bytes are left. -/
def readHeader (bs : ByteArray) (p : Nat) : Option Nat :=
  if h : p + 4 ≤ bs.size then
    some (bs[p].toNat * 16777216 + bs[p + 1].toNat * 65536 + bs[p + 2].toNat * 256 +
      bs[p + 3].toNat)
  else none

/-- A frame: the header, then the message. -/
def encodeFrame {α : Type} (c : Codec α) (m : α) : ByteArray :=
  let body := c.enc m
  header body.size ++ body

/-- The result of decoding one frame from a buffer. -/
inductive Frame (α : Type) where
  /-- A complete message; the next frame starts at `next`. -/
  | ok (m : α) (next : Nat)
  /-- The buffer ends inside the frame (more bytes may complete it). -/
  | incomplete
  /-- The frame is malformed or longer than the cap. -/
  | error (e : DecodeError)

/-- Decode a whole message body: the codec must consume every byte. -/
def decodeBody {α : Type} (c : Codec α) (body : ByteArray) : Except DecodeError α :=
  match c.dec body 0 with
  | .error e => .error e
  | .ok (m, q) => if q = body.size then .ok m else .error (.trailing q)

/-- Decode the frame at `p` with a payload cap of `cap` bytes. -/
def decodeFrame {α : Type} (c : Codec α) (cap : Nat) (bs : ByteArray) (p : Nat) : Frame α :=
  match readHeader bs p with
  | none => .incomplete
  | some len =>
    if cap < len then .error (.tooLong len cap)
    else if bs.size < p + 4 + len then .incomplete
    else match decodeBody c (bs.extract (p + 4) (p + 4 + len)) with
      | .ok m => .ok m (p + 4 + len)
      | .error e => .error e

/-- **Round trip**: a valid message decodes from its encoding. -/
theorem decodeBody_rt {α : Type} (c : Codec α) (m : α) (hv : c.valid m = true) :
    decodeBody c (c.enc m) = .ok m := by
  have h : At (c.enc m) 0 (c.enc m) := ⟨Nat.zero_le _, [], by simp⟩
  simp [decodeBody, c.rt _ _ _ hv h]

/-- Bytes of an occurrence, by index (with bounds). -/
theorem At.getElem {bs : ByteArray} {p : Nat} {e : ByteArray} (h : At bs p e) (i : Nat)
    (hi : i < e.size) (hb : p + i < bs.size) : bs[p + i] = e[i] := by
  have := At.getElem? h hi
  rw [getElem?_pos bs _ hb, getElem?_pos e _ hi] at this
  exact Option.some.inj this

/-- The header of a length below `2^32` reads back. -/
theorem readHeader_at {bs : ByteArray} {p len : Nat} (hl : len < 2 ^ 32)
    (h : At bs p (header len)) : readHeader bs p = some len := by
  have hle := h.le
  have hs : (header len).size = 4 := rfl
  rw [hs] at hle
  simp only [readHeader, hle, ↓reduceDIte, Option.some.injEq]
  have e0 := At.getElem h 0 (by rw [hs]; decide) (by omega)
  have e1 := At.getElem h 1 (by rw [hs]; decide) (by omega)
  have e2 := At.getElem h 2 (by rw [hs]; decide) (by omega)
  have e3 := At.getElem h 3 (by rw [hs]; decide) (by omega)
  simp only [Nat.add_zero] at e0
  rw [e0, e1, e2, e3]
  simp only [header, ByteArray.getElem_eq_getElem_data, List.getElem_toArray, List.getElem_cons_zero, List.getElem_cons_succ]
  rw [Codec.toUInt8_toNat (by omega), Codec.toUInt8_toNat (by omega), Codec.toUInt8_toNat (by omega),
    Codec.toUInt8_toNat (by omega)]
  omega

/-- A header is 4 bytes. -/
theorem size_header (len : Nat) : (header len).size = 4 := rfl

/-- **Framed round trip at any position**: a frame occurring at `p` decodes to its message, and the next frame starts right after it. -/
theorem decodeFrame_at {α : Type} (c : Codec α) {cap : Nat} {m : α} {bs : ByteArray} {p : Nat}
    (hv : c.valid m = true) (hcap : (c.enc m).size ≤ cap) (hcap32 : cap < 2 ^ 32)
    (h : At bs p (encodeFrame c m)) :
    decodeFrame c cap bs p = .ok m (p + (encodeFrame c m).size) := by
  simp only [encodeFrame] at h ⊢
  obtain ⟨h1, h2⟩ := h.append
  rw [size_header] at h2
  have hle := h2.le
  have hn : ¬ bs.size < p + 4 + (c.enc m).size := by omega
  simp only [decodeFrame, readHeader_at (Nat.lt_of_le_of_lt hcap hcap32) h1,
    Nat.not_lt.mpr hcap, ↓reduceIte, hn, h2.extract, decodeBody_rt c m hv]
  simp only [ByteArray.size_append, size_header, Nat.add_assoc]

/-- **Framed round trip**. -/
theorem decodeFrame_encodeFrame {α : Type} (c : Codec α) {cap : Nat} {m : α}
    (hv : c.valid m = true) (hcap : (c.enc m).size ≤ cap) (hcap32 : cap < 2 ^ 32) :
    decodeFrame c cap (encodeFrame c m) 0 = .ok m (encodeFrame c m).size := by
  have h : At (encodeFrame c m) 0 (encodeFrame c m) := ⟨Nat.zero_le _, [], by simp⟩
  rw [decodeFrame_at c hv hcap hcap32 h, Nat.zero_add]

/-- **Bounded**: a header above the cap is an error (the payload is neither awaited nor read). -/
theorem decodeFrame_tooLong {α : Type} (c : Codec α) {cap len : Nat} {bs : ByteArray} {p : Nat}
    (h : readHeader bs p = some len) (hl : cap < len) :
    decodeFrame c cap bs p = .error (.tooLong len cap) := by
  simp [decodeFrame, h, hl]

/-- A decoded frame ends inside the buffer and at most `4 + cap` bytes after its start. -/
theorem decodeFrame_next_le {α : Type} (c : Codec α) {cap : Nat} {bs : ByteArray} {p q : Nat}
    {m : α} (h : decodeFrame c cap bs p = .ok m q) : q ≤ p + 4 + cap ∧ q ≤ bs.size := by
  unfold decodeFrame at h
  split at h
  · cases h
  · rename_i len _
    split at h
    · cases h
    · split at h
      · cases h
      · split at h
        · cases h; omega
        · cases h

/-- Concatenated frames (specification). -/
def framesSpec {α : Type} (c : Codec α) : List α → ByteArray
  | [] => .empty
  | m :: ms => encodeFrame c m ++ framesSpec c ms

/-- Concatenated frames. -/
def encodeFrames {α : Type} (c : Codec α) (ms : List α) : ByteArray :=
  ms.foldl (fun acc m => acc ++ encodeFrame c m) .empty

/-- The fast concatenation is the specification. -/
theorem encodeFrames_eq {α : Type} (c : Codec α) (ms : List α) :
    encodeFrames c ms = framesSpec c ms := by
  suffices ∀ init, ms.foldl (fun acc m => acc ++ encodeFrame c m) init = init ++ framesSpec c ms by
    simpa [encodeFrames] using this .empty
  induction ms with
  | nil => simp [framesSpec]
  | cons m ms ih => intro init; rw [List.foldl_cons, ih, framesSpec, ByteArray.append_assoc]

/-- Decode frames from `p` to the end of `bs` (accumulating in reverse). -/
def decodeStreamAux {α : Type} (c : Codec α) (cap : Nat) (bs : ByteArray) :
    Nat → Nat → List α → Except DecodeError (List α)
  | 0, p, _ => .error (.badValue p)
  | fuel + 1, p, acc =>
    if p = bs.size then .ok acc.reverse
    else match decodeFrame c cap bs p with
      | .ok m q => if q ≤ p then .error (.badValue p) else decodeStreamAux c cap bs fuel q (m :: acc)
      | .incomplete => .error (.truncated p)
      | .error e => .error e

/-- Decode a buffer that must hold whole frames only. -/
def decodeStream {α : Type} (c : Codec α) (cap : Nat) (bs : ByteArray) : Except DecodeError (List α) :=
  decodeStreamAux c cap bs (bs.size + 1) 0 []

/-- A frame is the payload plus 4 header bytes. -/
theorem size_encodeFrame {α : Type} (c : Codec α) (m : α) :
    (encodeFrame c m).size = 4 + (c.enc m).size := by
  simp [encodeFrame, ByteArray.size_append, size_header]

/-- No more frames than bytes. -/
theorem length_le_framesSpec {α : Type} (c : Codec α) : ∀ ms : List α, ms.length ≤ (framesSpec c ms).size
  | [] => by simp
  | m :: ms => by
    have := length_le_framesSpec c ms
    simp only [List.length_cons, framesSpec, ByteArray.size_append, size_encodeFrame]
    omega

/-- Stream round trip from any position. -/
theorem decodeStreamAux_rt {α : Type} (c : Codec α) {cap : Nat} (hcap32 : cap < 2 ^ 32)
    (bs : ByteArray) : ∀ (ms : List α) (fuel p : Nat) (acc : List α),
    (∀ m ∈ ms, c.valid m = true ∧ (c.enc m).size ≤ cap) → At bs p (framesSpec c ms) →
    p + (framesSpec c ms).size = bs.size → ms.length < fuel →
    decodeStreamAux c cap bs fuel p acc = .ok (acc.reverse ++ ms)
  | [], fuel + 1, p, acc, _, _, he, _ => by
    simp only [framesSpec] at he
    simp [decodeStreamAux, show p = bs.size by simpa using he]
  | m :: ms, fuel + 1, p, acc, hv, h, he, hf => by
    simp only [framesSpec] at h he
    obtain ⟨h1, h2⟩ := h.append
    have hm := hv m (List.mem_cons_self ..)
    have hsz := size_encodeFrame c m
    rw [ByteArray.size_append] at he
    have hne : ¬ p = bs.size := by omega
    have hq : ¬ p + (encodeFrame c m).size ≤ p := by omega
    simp only [decodeStreamAux, hne, ↓reduceIte, decodeFrame_at c hm.1 hm.2 hcap32 h1, hq]
    rw [decodeStreamAux_rt c hcap32 bs ms fuel _ (m :: acc)
      (fun x hx => hv x (List.mem_cons_of_mem _ hx)) h2 (by omega) (by simp at hf; omega)]
    simp
  | _ :: _, 0, _, _, _, _, _, hf => by simp at hf

/-- **Framing**: a stream of encoded frames decodes back to the list of messages. -/
theorem decodeStream_encodeFrames {α : Type} (c : Codec α) {cap : Nat} (hcap32 : cap < 2 ^ 32)
    (ms : List α) (hv : ∀ m ∈ ms, c.valid m = true ∧ (c.enc m).size ≤ cap) :
    decodeStream c cap (encodeFrames c ms) = .ok ms := by
  rw [encodeFrames_eq]
  have h : At (framesSpec c ms) 0 (framesSpec c ms) := ⟨Nat.zero_le _, [], by simp⟩
  have := length_le_framesSpec c ms
  unfold decodeStream
  simpa using decodeStreamAux_rt c hcap32 _ ms _ 0 [] hv h (by simp) (by omega)

/-- The header depends only on its own 4 bytes. -/
theorem readHeader_extract {bs : ByteArray} {k : Nat} (hk : 4 ≤ k) (hks : k ≤ bs.size) :
    readHeader (bs.extract 0 k) 0 = readHeader bs 0 := by
  have hs : (bs.extract 0 k).size = k := by simp [ByteArray.size_extract]; omega
  simp only [readHeader, hs, Nat.zero_add, show 4 ≤ k from hk, show 4 ≤ bs.size by omega,
    ↓reduceDIte, ByteArray.getElem_extract]

/-- **No early message**: every strict prefix of a frame (within the cap) is `incomplete`, never a decoded message. -/
theorem decodeFrame_prefix {α : Type} (c : Codec α) {cap : Nat} {m : α} {k : Nat}
    (hcap : (c.enc m).size ≤ cap) (hcap32 : cap < 2 ^ 32) (hk : k < (encodeFrame c m).size) :
    decodeFrame c cap ((encodeFrame c m).extract 0 k) 0 = .incomplete := by
  have hs : ((encodeFrame c m).extract 0 k).size = k := by
    simp [ByteArray.size_extract]; omega
  have hsz := size_encodeFrame c m
  by_cases h4 : 4 ≤ k
  · have hh : At (encodeFrame c m) 0 (header (c.enc m).size) :=
      (show At (encodeFrame c m) 0 (encodeFrame c m) from ⟨Nat.zero_le _, [], by simp⟩).append.1
    have hr := readHeader_at (Nat.lt_of_le_of_lt hcap hcap32) hh
    simp only [decodeFrame, readHeader_extract h4 (Nat.le_of_lt hk), hr, Nat.not_lt.mpr hcap,
      ↓reduceIte, hs]
    split
    · rfl
    · omega
  · simp [decodeFrame, readHeader, hs, show ¬ 4 ≤ k from h4]


/-! ## Size caps (from `Limits`) -/

/-- The largest payload a 4-byte header can describe. -/
def frameMax : Nat := 2 ^ 32 - 1

/-- The worker allows 64 bytes beyond `Limits.maxInputBytes`, up to `frameMax`.
Within the 32-bit frame limit `openDocUser` needs at most 39 extra bytes for
the tag, two lengths and a printable password of at most 32 bytes. -/
def requestCap (l : Limits) : Nat := min (l.maxInputBytes + 64) frameMax

/-- **Most pixels of one `renderRegion` window** (task 16.11): 2²⁰, four 512 × 512 tiles —
the core's `Core.Raster.Region.maxRegionPixels` (equal by `Serve.maxRegionPixels_eq`; the
protocol module does not import the rasterizer). A larger window is refused by the worker
before any preparation, and by the clients before sending (`Request.region?`). -/
def maxRegionPixels : Nat := 1048576

/-- **Response cap**: the largest response payload the client accepts — an RGBA page image
of `Limits.maxPageSide` pixels square, or a region of `maxRegionPixels` pixels when that is
larger (task 16.11: a region answer fits whatever the side cap), plus 1 MiB, at most
`frameMax`. -/
def responseCap (l : Limits) : Nat :=
  min (4 * max (l.maxPageSide * l.maxPageSide) maxRegionPixels + (1 <<< 20)) frameMax

/-- Both caps fit the 4-byte header. -/
theorem requestCap_lt (l : Limits) : requestCap l < 2 ^ 32 := by
  unfold requestCap frameMax; omega

/-- Both caps fit the 4-byte header. -/
theorem responseCap_lt (l : Limits) : responseCap l < 2 ^ 32 := by
  unfold responseCap frameMax; omega

/-- **The pixels of a region answer always fit** (task 16.11): for every `Limits`, the response cap
holds the RGBA bytes of a `maxRegionPixels` window with 1 MiB to spare for the other fields (the
tag, the numbers and the completeness flag). That those need less, so that the whole encoded
answer fits, is `region_answer_size`. -/
theorem region_le_responseCap (l : Limits) {w h : Nat} (hp : w * h ≤ maxRegionPixels) :
    4 * (w * h) + (1 <<< 20) ≤ responseCap l := by
  have hm : maxRegionPixels ≤ max (l.maxPageSide * l.maxPageSide) maxRegionPixels :=
    Nat.le_max_right _ _
  unfold responseCap frameMax
  simp only [maxRegionPixels] at hp hm ⊢
  omega

/-! ## Message payload types -/

open Codec

/-- `Raster.Geom.Pt` as two rationals. -/
def pt : Codec Raster.Geom.Pt :=
  iso (pair rat rat) (fun p => (p.x, p.y)) (fun x => ⟨x.1, x.2⟩) (fun _ => rfl)

/-- `Raster.Geom.Box` as four rationals. -/
def box : Codec Raster.Geom.Box :=
  iso (pair rat (pair rat (pair rat rat))) (fun b => (b.llx, b.lly, b.urx, b.ury))
    (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2⟩) (fun _ => rfl)

/-- The largest `Decimal` scale (digits after the point) the protocol carries. The client computes
`10 ^ scale` on decoded decimals (`Doc.numLe` in the `rect` decoder, `Decimal.toRat`), and the
runtime aborts the process on a power with an exponent above `2^24` ("Nat.pow exponent is too
big"), so an answer with a scale near `2^140` would stop the GUI (task 13.59, found by the `worker`
fuzz target). The old bound of 65,536 still let an answer of a few MiB hold the client for hours,
one large power per rectangle. A number token has at most 255 bytes, so a document's decimals have
at most 254 digits after the point and none is refused. -/
def maxDecimalScale : Nat := 255

/-- `Decimal` as its mantissa and scale; a scale above `maxDecimalScale` is `badValue`. -/
def decimal : Codec Decimal :=
  guarded (iso (pair wideInt nat) (fun d => (d.mantissa, d.scale)) (fun x => ⟨x.1, x.2⟩)
    (fun _ => rfl)) (fun d => decide (d.scale ≤ maxDecimalScale))

/-- An optional `Decimal` (a fit argument). -/
abbrev ODec := Option Decimal

/-- The payload of each `Fit` tag. -/
def FitP : Nat → Type
  | 0 => ODec × ODec × ODec
  | 1 => Unit
  | 2 => ODec
  | 3 => ODec
  | 4 => ODec × ODec × ODec × ODec
  | 5 => Unit
  | 6 => ODec
  | 7 => ODec
  | 8 => ByteArray
  | _ => Empty

/-- The payload codec of each `Fit` tag. -/
def fitCs : (t : Nat) → Codec (FitP t)
  | 0 => pair (option decimal) (pair (option decimal) (option decimal))
  | 1 => unit
  | 2 => option decimal
  | 3 => option decimal
  | 4 => pair (option decimal) (pair (option decimal) (pair (option decimal) (option decimal)))
  | 5 => unit
  | 6 => option decimal
  | 7 => option decimal
  | 8 => bytes
  | t + 9 => reject (t + 9)

/-- A fit specification (`Core.Doc.Nav.Fit`) as a tagged payload. -/
def Fit.toSig : Doc.Nav.Fit → (t : Nat) × FitP t
  | .xyz l t z => ⟨0, (l, t, z)⟩
  | .fit => ⟨1, ()⟩
  | .fitH t => ⟨2, t⟩
  | .fitV l => ⟨3, l⟩
  | .fitR l b r t => ⟨4, (l, b, r, t)⟩
  | .fitB => ⟨5, ()⟩
  | .fitBH t => ⟨6, t⟩
  | .fitBV l => ⟨7, l⟩
  | .unknown n => ⟨8, ⟨n.toArray⟩⟩

/-- The inverse of `Fit.toSig`. -/
def Fit.ofSig : (t : Nat) × FitP t → Doc.Nav.Fit
  | ⟨0, (l, t, z)⟩ => .xyz l t z
  | ⟨1, _⟩ => .fit
  | ⟨2, t⟩ => .fitH t
  | ⟨3, l⟩ => .fitV l
  | ⟨4, (l, b, r, t)⟩ => .fitR l b r t
  | ⟨5, _⟩ => .fitB
  | ⟨6, t⟩ => .fitBH t
  | ⟨7, l⟩ => .fitBV l
  | ⟨8, n⟩ => .unknown n.data.toList
  | ⟨_ + 9, e⟩ => e.elim

/-- `Core.Doc.Nav.Fit`. -/
def fit : Codec Doc.Nav.Fit :=
  iso (sigma fitCs) Fit.toSig Fit.ofSig (fun f => by cases f <;> rfl)

/-- Where an outline item or a link leads (`LeanPdf.Api.Target`). -/
inductive Target where
  /-- Nothing. -/
  | none
  /-- A page of the document (0-based) with its fit specification. -/
  | page (index : Nat) (fitSpec : Doc.Nav.Fit)
  /-- An explicit destination whose page is not in the document. -/
  | danglingDest (fitSpec : Doc.Nav.Fit)
  /-- A named destination that was not found. -/
  | unresolved (name : String)
  /-- A URI action (never followed): its bytes one character per byte, as
  `LeanPdf.Api.Target.uri` (`Api.byteString`); the viewers show it as `Links.wireUriText`. -/
  | uri (uri : String)
  /-- Another action, by its `/S` name (never run). -/
  | action (kind : String)
  deriving DecidableEq, Repr, Inhabited

/-- The payload of each `Target` tag. -/
def TargetP : Nat → Type
  | 0 => Unit
  | 1 => Nat × Doc.Nav.Fit
  | 2 => Doc.Nav.Fit
  | 3 => String
  | 4 => String
  | 5 => String
  | _ => Empty

/-- The payload codec of each `Target` tag. -/
def targetCs : (t : Nat) → Codec (TargetP t)
  | 0 => unit
  | 1 => pair nat fit
  | 2 => fit
  | 3 => string
  | 4 => string
  | 5 => string
  | t + 6 => reject (t + 6)

/-- `Target` as a tagged payload. -/
def Target.toSig : Target → (t : Nat) × TargetP t
  | .none => ⟨0, ()⟩
  | .page i f => ⟨1, (i, f)⟩
  | .danglingDest f => ⟨2, f⟩
  | .unresolved n => ⟨3, n⟩
  | .uri u => ⟨4, u⟩
  | .action k => ⟨5, k⟩

/-- The inverse of `Target.toSig`. -/
def Target.ofSig : (t : Nat) × TargetP t → Target
  | ⟨0, _⟩ => .none
  | ⟨1, (i, f)⟩ => .page i f
  | ⟨2, f⟩ => .danglingDest f
  | ⟨3, n⟩ => .unresolved n
  | ⟨4, u⟩ => .uri u
  | ⟨5, k⟩ => .action k
  | ⟨_ + 6, e⟩ => e.elim

/-- `Target`. -/
def target : Codec Target :=
  iso (sigma targetCs) Target.toSig Target.ofSig (fun x => by cases x <;> rfl)

/-- One extracted glyph (`LeanPdf.Api.Glyph`). -/
structure Glyph where
  /-- Unicode text. -/
  text : String
  /-- Origin on the baseline, page space. -/
  origin : Raster.Geom.Pt
  /-- Page-space box. -/
  box : Raster.Geom.Box
  /-- Page-space font size. -/
  fontSize : Rat
  /-- Baseline direction in quarter turns. -/
  dir : Nat
  /-- Whether the glyph paints. -/
  visible : Bool
  /-- Provenance: display-list item. -/
  item : Nat
  /-- Provenance: index within the run. -/
  seq : Nat
  deriving DecidableEq, Repr, Inhabited

/-- `Glyph`. -/
def glyph : Codec Glyph :=
  iso (pair string (pair pt (pair box (pair rat (pair nat (pair bool (pair nat nat)))))))
    (fun g => (g.text, g.origin, g.box, g.fontSize, g.dir, g.visible, g.item, g.seq))
    (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2.1, x.2.2.2.2.1, x.2.2.2.2.2.1, x.2.2.2.2.2.2.1,
      x.2.2.2.2.2.2.2⟩)
    (fun _ => rfl)

/-- One outline item (`LeanPdf.Api.OutlineItem`). -/
structure OutlineItem where
  /-- Title, decoded. -/
  title : String
  /-- Nesting depth. -/
  depth : Nat
  /-- Where it leads. -/
  target : Target
  /-- `/Count`. -/
  count : Option Int
  deriving DecidableEq, Repr, Inhabited

/-- `OutlineItem`. -/
def outlineItem : Codec OutlineItem :=
  iso (pair string (pair nat (pair target (option int))))
    (fun o => (o.title, o.depth, o.target, o.count)) (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2⟩)
    (fun _ => rfl)

/-- A link of a page (`LeanPdf.Api.Link`). -/
structure Link where
  /-- `/Rect`, page space. -/
  rect : Raster.Geom.Box
  /-- Where it leads. -/
  target : Target
  deriving DecidableEq, Repr, Inhabited

/-- `Link`. -/
def link : Codec Link :=
  iso (pair box target) (fun l => (l.rect, l.target)) (fun x => ⟨x.1, x.2⟩) (fun _ => rfl)

theorem bytes_ne (b : ByteArray) : 0 < (bytes.enc b).size := by
  have := nat_ne b.size
  simp only [bytes, ByteArray.size_append]; simp only [nat] at this; omega

theorem string_ne (s : String) : 0 < (string.enc s).size := bytes_ne _

theorem rat_ne (q : Rat) : 0 < (rat.enc q).size :=
  partialIso_ne _ _ _ _ (pair_ne_left _ _ (iso_ne _ _ _ _ wideNat_ne)) q

theorem glyph_ne (g : Glyph) : 0 < (glyph.enc g).size :=
  iso_ne _ _ _ _ (pair_ne_left _ _ string_ne) g

theorem outlineItem_ne (o : OutlineItem) : 0 < (outlineItem.enc o).size :=
  iso_ne _ _ _ _ (pair_ne_left _ _ string_ne) o

theorem link_ne (l : Link) : 0 < (link.enc l).size :=
  iso_ne _ _ _ _ (pair_ne_left _ _ (iso_ne _ _ _ _ (pair_ne_left _ _ rat_ne))) l

/-! ## Task 12.2d: selection index, viewer links, layers state, limits -/

/-- One cell of a page's selection and search index (`App.Select.Cell`, task 12.2d): a glyph's
text in reading order, the separator the layout puts before it, its page-space box and the
index of its line. -/
structure Cell where
  /-- The glyph's text (`""` for an overprinted duplicate). -/
  text : String
  /-- The separator before it (`""`, a space or a line break). -/
  sep : String
  /-- Page-space box (`Select.glyphBox`). -/
  box : Raster.Geom.Box
  /-- Index of its line. -/
  line : Nat
  deriving DecidableEq, Repr, Inhabited

/-- `Cell`. -/
def cell : Codec Cell :=
  iso (pair string (pair string (pair box nat))) (fun c => (c.text, c.sep, c.box, c.line))
    (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2⟩) (fun _ => rfl)

/-- Cells encode non-empty. -/
theorem cell_ne (c : Cell) : 0 < (cell.enc c).size :=
  iso_ne _ _ _ _ (pair_ne_left _ _ string_ne) c

/-- Booleans encode non-empty. -/
theorem bool_ne (b : Bool) : 0 < (bool.enc b).size := partialIso_ne _ _ _ _ u8_ne b

/-- What activating a link does, as the viewer sees it (`App.Links.Action`, task 12.2d). -/
inductive Action where
  /-- Jump to page `page` (0-based), optionally to a page-space left edge and top edge. -/
  | goto (page : Nat) (left top : Option Rat)
  /-- A `/URI` action with its address as shown (percent-encoded). -/
  | uri (s : String)
  /-- A destination whose page is not in the document. -/
  | badPage
  /-- A named destination that was not found. -/
  | unresolved (name : String)
  /-- Another action type (never followed). -/
  | other (kind : String)
  /-- No destination or action. -/
  | none
  deriving DecidableEq, Repr, Inhabited

/-- The payload of each `Action` tag. -/
def ActionP : Nat → Type
  | 0 => Nat × Option Rat × Option Rat
  | 1 => String
  | 2 => Unit
  | 3 => String
  | 4 => String
  | 5 => Unit
  | _ => Empty

/-- The payload codec of each `Action` tag. -/
def actionCs : (t : Nat) → Codec (ActionP t)
  | 0 => pair nat (pair (option rat) (option rat))
  | 1 => string
  | 2 => unit
  | 3 => string
  | 4 => string
  | 5 => unit
  | t + 6 => reject (t + 6)

/-- `Action` as a tagged payload. -/
def Action.toSig : Action → (t : Nat) × ActionP t
  | .goto p l t => ⟨0, (p, l, t)⟩
  | .uri s => ⟨1, s⟩
  | .badPage => ⟨2, ()⟩
  | .unresolved n => ⟨3, n⟩
  | .other k => ⟨4, k⟩
  | .none => ⟨5, ()⟩

/-- The inverse of `Action.toSig`. -/
def Action.ofSig : (t : Nat) × ActionP t → Action
  | ⟨0, (p, l, t)⟩ => .goto p l t
  | ⟨1, s⟩ => .uri s
  | ⟨2, _⟩ => .badPage
  | ⟨3, n⟩ => .unresolved n
  | ⟨4, k⟩ => .other k
  | ⟨5, _⟩ => .none
  | ⟨_ + 6, e⟩ => e.elim

/-- `Action`. -/
def action : Codec Action :=
  iso (sigma actionCs) Action.toSig Action.ofSig (fun x => by cases x <;> rfl)

/-- A link of a page as the viewer reads it (`App.Links.Link`, task 12.2d). -/
structure ViewLink where
  /-- `/Rect`, normalized, page space. -/
  box : Raster.Geom.Box
  /-- What clicking it does. -/
  action : Action
  deriving DecidableEq, Repr, Inhabited

/-- `ViewLink`. -/
def viewLink : Codec ViewLink :=
  iso (pair box action) (fun l => (l.box, l.action)) (fun x => ⟨x.1, x.2⟩) (fun _ => rfl)

/-- Viewer links encode non-empty. -/
theorem viewLink_ne (l : ViewLink) : 0 < (viewLink.enc l).size :=
  iso_ne _ _ _ _ (pair_ne_left _ _ (iso_ne _ _ _ _ (pair_ne_left _ _ rat_ne))) l

/-- An optional content group key (object number, generation). -/
def ocKey : Codec (Nat × Nat) := pair wideNat wideNat

/-- Keys encode non-empty. -/
theorem ocKey_ne (k : Nat × Nat) : 0 < (ocKey.enc k).size := pair_ne_left _ _ wideNat_ne k

/-- **A layers state** (`Core.Doc.OptionalContent.State`, task 12.2d): the known groups and the
groups that are OFF. -/
def ocState : Codec Doc.OptionalContent.State :=
  iso (pair (list ocKey ocKey_ne) (list ocKey ocKey_ne)) (fun s => (s.known, s.off))
    (fun x => ⟨x.1, x.2⟩) (fun _ => rfl)

/-- The fields of `Limits`, in declaration order. -/
def Limits.toList (l : Limits) : List Nat :=
  [l.maxInputBytes, l.maxDecodedStreamBytes, l.maxDecodedTotalBytes, l.maxImagePixels,
   l.maxObjectDepth, l.maxObjects, l.maxXObjectDepth, l.maxGStateDepth, l.maxOpsPerPage,
   l.maxRevisions, l.maxRepairFailures, l.maxFilters, l.maxFontGlyphs, l.maxFontSubrs,
   l.glyphFuel, l.maxFormsPerPage, l.maxCFFGlyphs, l.fontFuel, l.maxFontDicts, l.curveSegCap,
   l.coordLimit, l.maxDashSteps, l.arcSegCap, l.maxPageSide, l.clipCacheSize, l.maxMarkedDepth,
   l.maxFormCacheEntries, l.maxFormCacheBytes, l.maxOCGroups, l.maxOCDepth, l.renderStepFactor,
   l.renderStepFloor, l.maxCachedObjStmBytes, l.maxImageWork]

/-- `Limits` from its fields (`none` unless there are exactly 34). -/
def Limits.ofList? : List Nat → Option Limits
  | a1 :: a2 :: a3 :: a4 :: a5 :: a6 :: a7 :: a8 :: a9 :: a10 :: a11 :: a12 :: a13 :: a14 ::
    a15 :: a16 :: a17 :: a18 :: a19 :: a20 :: a21 :: a22 :: a23 :: a24 :: a25 :: a26 :: a27 ::
    a28 :: a29 :: a30 :: a31 :: a32 :: a33 :: a34 :: [] =>
    some ⟨a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15, a16, a17, a18, a19,
      a20, a21, a22, a23, a24, a25, a26, a27, a28, a29, a30, a31, a32, a33, a34⟩
  | _ => none

/-- **`Limits`** (task 12.2d: the viewer's limits, passed to the worker at startup). -/
def limitsC : Codec Limits :=
  partialIso (list nat nat_ne) Limits.toList Limits.ofList? (fun _ => rfl)

/-! ### Startup arguments (task 12.2d)

The worker reads no environment, and it reads its fonts **before** it confines itself, so its
configuration arrives as command-line flags, parsed before `Sandbox.prepare`:
`--limits=HEX` (the `limitsC` encoding in lower-case hexadecimal), `--no-subst` (no
substitute fonts), `--home=DIR` (search `DIR/Library/Fonts`, as the viewer does for `$HOME`),
`--font-dir=DIR` (repeatable; the viewer's `$LEANPDF_FONT_DIR` entries, in order) and the
test hooks `--test-stall-ms=N` and `--test-stall-on=NAMES`. Task 12.3 adds the worker's resource ceilings
`--mem-limit-mib=N` and `--cpu-limit-s=N` (applied before confinement, `Sandbox.fence`) and
the test hook `--test-spin-ms=N`. -/

/-- A hexadecimal digit (lower case) of `n < 16`. -/
def hexDigit (n : Nat) : Char := if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

/-- The value of a lower-case hexadecimal digit. -/
def hexVal? (c : Char) : Option Nat :=
  if 48 ≤ c.toNat ∧ c.toNat ≤ 57 then some (c.toNat - 48)
  else if 97 ≤ c.toNat ∧ c.toNat ≤ 102 then some (c.toNat - 87) else none

/-- Bytes as hexadecimal digits, two per byte. -/
def hexEnc : List UInt8 → List Char
  | [] => []
  | b :: bs => hexDigit (b.toNat / 16) :: hexDigit (b.toNat % 16) :: hexEnc bs

/-- Hexadecimal digits as bytes (`none`: odd length or a non-digit). -/
def hexDec : List Char → Option (List UInt8)
  | [] => some []
  | [_] => none
  | h :: l :: rest =>
    match hexVal? h, hexVal? l, hexDec rest with
    | some a, some b, some r => some ((a * 16 + b).toUInt8 :: r)
    | _, _, _ => none

/-- Every digit reads back. -/
theorem hexVal_hexDigit : ∀ n : Fin 16, hexVal? (hexDigit n.val) = some n.val := by decide

/-- **Hexadecimal round trip**. -/
theorem hexDec_hexEnc : ∀ bs : List UInt8, hexDec (hexEnc bs) = some bs
  | [] => rfl
  | b :: bs => by
    have h1 := hexVal_hexDigit ⟨b.toNat / 16, by have := b.toNat_lt; omega⟩
    have h2 := hexVal_hexDigit ⟨b.toNat % 16, by omega⟩
    simp only at h1 h2
    simp only [hexEnc, hexDec, h1, h2, hexDec_hexEnc bs]
    have : b.toNat / 16 * 16 + b.toNat % 16 = b.toNat := by omega
    rw [this]
    simp

/-- The `--limits=` value of `l`. -/
def limitsHex (l : Limits) : String := String.ofList (hexEnc (limitsC.enc l).data.toList)

/-- The limits of a `--limits=` value. -/
def limitsOfHex? (s : String) : Option Limits :=
  (hexDec s.toList).bind fun bs => (decodeBody limitsC ⟨bs.toArray⟩).toOption

/-- **Limits round trip** (startup argument): the worker reads back exactly the limits the
client passed (numbers below `2^140`). -/
theorem limitsOfHex_limitsHex (l : Limits) (hv : limitsC.valid l = true) :
    limitsOfHex? (limitsHex l) = some l := by
  simp only [limitsOfHex?, limitsHex, String.toList_ofList, hexDec_hexEnc, Option.bind_some,
    Array.toArray_toList]
  rw [decodeBody_rt limitsC l hv]
  rfl

/-- The worker's startup configuration (task 12.2d). -/
structure StartConfig where
  /-- Limits for parsing, rendering and the frame caps. -/
  limits : Limits := {}
  /-- No substitute fonts (the viewer's `LEANPDF_SUBST_FONTS=0`). -/
  noSubst : Bool := false
  /-- The home directory whose `Library/Fonts` is searched (the viewer's `$HOME`). -/
  home : Option String := none
  /-- Extra font directories (the viewer's `$LEANPDF_FONT_DIR`), in order. -/
  fontDirs : List String := []
  /-- Test hook: sleep before each render (ms, capped by the worker). -/
  stallMs : Nat := 0
  /-- Task 12.3: the worker's memory ceiling in MiB (`0`: none), enforced by the operating
  system or a watchdog outside Lean's cost model (`Sandbox.fence`). -/
  memLimitMiB : Nat := 0
  /-- Task 12.3: the CPU time one request may use, in seconds (`0`: none), enforced with
  `RLIMIT_CPU`, re-armed before every request (`Sandbox.fence`). -/
  cpuLimitS : Nat := 0
  /-- Task 12.3, test hook: busy-loop this many ms before each render (capped by the worker),
  to exercise the CPU fence. -/
  spinMs : Nat := 0
  /-- Test hook (tasks 13.14a, 29.7a): the requests the stall applies to, by name (`stallNames`);
  empty: `render` and `renderRegion`. -/
  stallOn : List String := []
  deriving Inhabited

/-- The request names `--test-stall-on=` takes (`TestHooks.reqName`). `openDoc` stands for both
opens. -/
def stallNames : List String :=
  ["openDoc", "docFacts", "saveBuild", "strictCheck", "preview", "render", "renderRegion"]

/-- The command-line flags of a configuration. -/
def StartConfig.toArgs (c : StartConfig) : Array String :=
  #[s!"--limits={limitsHex c.limits}"] ++ (if c.noSubst then #["--no-subst"] else #[]) ++
    (c.home.map (fun h => #[s!"--home={h}"])).getD #[] ++
    (c.fontDirs.map (s!"--font-dir={·}")).toArray ++
    (if c.stallMs > 0 then #[s!"--test-stall-ms={c.stallMs}"] else #[]) ++
    (if c.memLimitMiB > 0 then #[s!"--mem-limit-mib={c.memLimitMiB}"] else #[]) ++
    (if c.cpuLimitS > 0 then #[s!"--cpu-limit-s={c.cpuLimitS}"] else #[]) ++
    (if c.spinMs > 0 then #[s!"--test-spin-ms={c.spinMs}"] else #[]) ++
    (if c.stallOn.isEmpty then #[] else #[s!"--test-stall-on={",".intercalate c.stallOn}"])

/-- One flag applied to a configuration (`.error`: an argument the worker does not
understand). -/
def StartConfig.applyArg (c : StartConfig) (a : String) : Except String StartConfig :=
  if a == "--no-subst" then .ok { c with noSubst := true }
  else if let some v := a.dropPrefix? "--limits=" then
    match limitsOfHex? v.toString with
    | some l => .ok { c with limits := l }
    | none => .error "bad --limits value"
  else if let some v := a.dropPrefix? "--home=" then .ok { c with home := some v.toString }
  else if let some v := a.dropPrefix? "--font-dir=" then
    .ok { c with fontDirs := c.fontDirs ++ [v.toString] }
  else if let some v := a.dropPrefix? "--test-stall-ms=" then
    match v.toString.toNat? with
    | some n => .ok { c with stallMs := n }
    | none => .error "bad --test-stall-ms value"
  else if let some v := a.dropPrefix? "--mem-limit-mib=" then
    match v.toString.toNat? with
    | some n => .ok { c with memLimitMiB := n }
    | none => .error "bad --mem-limit-mib value"
  else if let some v := a.dropPrefix? "--cpu-limit-s=" then
    match v.toString.toNat? with
    | some n => .ok { c with cpuLimitS := n }
    | none => .error "bad --cpu-limit-s value"
  else if let some v := a.dropPrefix? "--test-spin-ms=" then
    match v.toString.toNat? with
    | some n => .ok { c with spinMs := n }
    | none => .error "bad --test-spin-ms value"
  else if let some v := a.dropPrefix? "--test-stall-on=" then
    let names := v.toString.splitOn ","
    if names.all stallNames.contains then .ok { c with stallOn := names }
    else .error "bad --test-stall-on value"
  else .error s!"unknown argument: {a}"

/-- Parse the worker's flags (`.error`: the first argument it does not understand). -/
def StartConfig.ofArgs (args : List String) : Except String StartConfig :=
  args.foldlM StartConfig.applyArg {}

#guard match StartConfig.ofArgs ["--mem-limit-mib=2048", "--cpu-limit-s=60", "--test-spin-ms=5"] with
  | .ok c => c.memLimitMiB == 2048 && c.cpuLimitS == 60 && c.spinMs == 5
  | .error _ => false
#guard match StartConfig.ofArgs ({ memLimitMiB := 7, cpuLimitS := 3 } : StartConfig).toArgs.toList with
  | .ok c => c.memLimitMiB == 7 && c.cpuLimitS == 3 && c.spinMs == 0
  | .error _ => false
#guard (StartConfig.ofArgs ["--mem-limit-mib=x"]).toOption.isNone
#guard (StartConfig.ofArgs ({ stallOn := stallNames } : StartConfig).toArgs.toList).toOption.map
  (·.stallOn) == some stallNames
#guard ["", "render,", "opendoc", "text"].all fun s =>
  (StartConfig.ofArgs ["--test-stall-on=" ++ s]).toOption.isNone

/-! ## Task 29.7a: document facts and attachments (from 13.13a and 13.59)

What the shells read from the document when they open it (`docFacts`). The list was made from
the open paths of `App.Viewer.openFile`/`openWith`, `Ffi.V2.openBytes` and `FfiMarks.create`:
whether the file was repaired and whether it is encrypted; per page the effective CropBox as the
layout uses it (`Box.ofRect page.cropBox`), the effective `/Rotate`, the label
(`App.Links.labels`) and the number of `/Annots` elements; the open settings
(`Core.Doc.OpenSettings.read`); the layers configuration (`Core.Doc.OptionalContent.read`); the
attachments list (`Core.Doc.Attachments.list`); the protection state Save checks
(`App.Save.protection`); the saved-marks scan (`App.Save.scan`) and the marks store
(`App.Save.readStore`). The outline has its own request, a file that does not open gets its
sentence (`Api.Error.openMessage`) from the open request, and the fonts a page needs come with
`pageInfo`, page by page.

Where a core type has decidable equality its values travel as they are. The others need a wire
form: `Settings n` and `Dest n` carry a `Fin n` page (`OpenFacts`, `DestFacts`: the page as a
number; `OpenFacts.toSettings_ofSettings`); the layers `/Order` is a nested inductive
(`OrderItem`: a preorder list with the number of children of each node, behind a root header;
`unflatten_flatten`); `Group` has no decidable equality (`GroupFacts`;
`LayersFacts.toConfig_ofConfig`); and a marks store keeps the `/Rect`s of the saved notes in a tree
map (`StoreFacts`: the pairs in order; `StoreFacts.toStore_ofStore`). `Attachments.Listing` (with
`Doc.Rect`) and `Marks.Mark` travel as they are; their decidable equality is derived here (the core
and shell types declare none). -/

/-! ### Shared codecs -/

/-- Raw bytes kept as a list (PDF strings in the core). -/
def rawBytes : Codec (List UInt8) :=
  iso bytes (fun l => ⟨l.toArray⟩) (fun b => b.data.toList) (fun _ => by simp)

/-- Lists encode non-empty (their count). -/
theorem list_ne {α : Type} (c : Codec α) (h : ∀ x, 0 < (c.enc x).size) (xs : List α) :
    0 < ((list c h).enc xs).size := by
  have := nat_ne xs.length
  simp only [nat] at this
  simp only [list]
  rw [foldl_encItems, ByteArray.size_append]
  omega

/-- Options encode non-empty (their tag). -/
theorem option_ne {α : Type} (c : Codec α) (x : Option α) : 0 < ((option c).enc x).size :=
  iso_ne _ _ _ _ (sigma_ne _) x

/-- Points encode non-empty. -/
theorem pt_ne (p : Raster.Geom.Pt) : 0 < (pt.enc p).size := iso_ne _ _ _ _ (pair_ne_left _ _ rat_ne) p

/-- Boxes encode non-empty. -/
theorem box_ne (b : Raster.Geom.Box) : 0 < (box.enc b).size :=
  iso_ne _ _ _ _ (pair_ne_left _ _ rat_ne) b

/-- An object reference: number and generation, as the file writes them. -/
def natPair : Codec (Nat × Nat) := pair wideNat wideNat

/-- An enumeration as its index: `toNat` and a partial inverse `ofNat?`. -/
def enum {α : Type} (toNat : α → Nat) (ofNat? : Nat → Option α)
    (h : ∀ a, ofNat? (toNat a) = some a) : Codec α :=
  partialIso nat toNat ofNat? h

/-- Enumerations encode non-empty. -/
theorem enum_ne {α : Type} (toNat : α → Nat) (ofNat? : Nat → Option α) (h) (x : α) :
    0 < ((enum toNat ofNat? h).enc x).size := partialIso_ne _ _ _ _ nat_ne x

/-! ### Fonts a page needs -/

/-- The index of a standard font. -/
def std14ToNat : Font.Std14 → Nat
  | .helvetica => 0 | .helveticaBold => 1 | .helveticaOblique => 2 | .helveticaBoldOblique => 3
  | .timesRoman => 4 | .timesBold => 5 | .timesItalic => 6 | .timesBoldItalic => 7
  | .courier => 8 | .courierBold => 9 | .courierOblique => 10 | .courierBoldOblique => 11
  | .symbol => 12 | .zapfDingbats => 13

/-- The standard font of an index. -/
def std14OfNat? : Nat → Option Font.Std14
  | 0 => some .helvetica | 1 => some .helveticaBold | 2 => some .helveticaOblique
  | 3 => some .helveticaBoldOblique | 4 => some .timesRoman | 5 => some .timesBold
  | 6 => some .timesItalic | 7 => some .timesBoldItalic | 8 => some .courier
  | 9 => some .courierBold | 10 => some .courierOblique | 11 => some .courierBoldOblique
  | 12 => some .symbol | 13 => some .zapfDingbats | _ => none

/-- A standard font. -/
def std14 : Codec Font.Std14 := enum std14ToNat std14OfNat? (fun k => by cases k <;> rfl)

/-- **What a page's text needs from fonts outside the file** (`Shell.Fonts.Missing.Needs`, D25): the
standard faces its fonts are substituted by, and whether a composite font has no program. The
client drops the faces it has (`Needs.missing`) and words the warning. -/
structure FontNeeds where
  /-- The standard faces, without duplicates. -/
  faces : List Font.Std14 := []
  /-- A Type 0 font without its program. -/
  type0 : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- `FontNeeds`. -/
def fontNeeds : Codec FontNeeds :=
  iso (pair (list std14 (enum_ne _ _ _)) bool) (fun f => (f.faces, f.type0)) (fun x => ⟨x.1, x.2⟩)
    (fun _ => rfl)

/-! ### Pages -/

/-- **One page's facts**: the effective CropBox as the shells lay it out
(`Raster.Geom.Box.ofRect page.cropBox`, origin included: what `Api.pageInfo`, the renderer, the
Tk layout `Viewer.viewParamsAt` and the macOS `Ffi.V2.pageGeom` use), the effective `/Rotate` in
quarter turns, the page label (`App.Links.labels`) and, since task 13.59, the number of elements
of the page's `/Annots` list as the writer counts it (rule A16, `Serve.annotsCount`). -/
structure PageFacts where
  /-- The effective CropBox, page space. -/
  crop : Raster.Geom.Box
  /-- `/Rotate` in quarter turns (0–3). -/
  rotation : Nat
  /-- The page label as text (`App.Links.labels`). -/
  label : String
  /-- Task 13.59: the elements of the page's `/Annots` list, all of them (not only the first
  `Annot.maxAnnots` the readers look at), as the writer's cap check counts the original list
  (`Core.Write.Annots.editCount` of an edit that adds and removes nothing; 0 when the page or its
  list cannot be read, where the writer refuses on its own). -/
  annots : Nat
  deriving DecidableEq, Repr, Inhabited

/-- `PageFacts` (task 13.59: the `/Annots` count is a fourth number after the label). -/
def pageFacts : Codec PageFacts :=
  iso (pair box (pair nat (pair string nat))) (fun p => (p.crop, p.rotation, p.label, p.annots))
    (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2⟩) (fun _ => rfl)

/-- Page facts encode non-empty. -/
theorem pageFacts_ne (p : PageFacts) : 0 < (pageFacts.enc p).size :=
  iso_ne _ _ _ _ (pair_ne_left _ _ box_ne) p

/-- **Round trip of one page's facts** (task 13.59): page facts with numbers in range decode
back, `/Annots` count included, from any occurrence of their encoding. -/
theorem pageFacts_rt (p : PageFacts) (bs : ByteArray) (q : Nat) (hv : pageFacts.valid p = true)
    (h : At bs q (pageFacts.enc p)) :
    pageFacts.dec bs q = .ok (p, q + (pageFacts.enc p).size) :=
  pageFacts.rt p bs q hv h

/-- The encoding of one page's facts is its four fields one after the other (task 13.59: the
`/Annots` count adds exactly its own LEB128 number). -/
theorem pageFacts_size (p : PageFacts) :
    (pageFacts.enc p).size = (box.enc p.crop).size + (nat.enc p.rotation).size +
      (string.enc p.label).size + (nat.enc p.annots).size := by
  have h : pageFacts.enc p =
      box.enc p.crop ++ (nat.enc p.rotation ++ (string.enc p.label ++ nat.enc p.annots)) := rfl
  rw [h]
  simp only [ByteArray.size_append]
  omega

/-- Page facts are valid exactly when their box, rotation, label and `/Annots` count are (task
13.59: the count is one more number below `2^140`). -/
theorem pageFacts_valid (p : PageFacts) :
    pageFacts.valid p = (box.valid p.crop && nat.valid p.rotation && string.valid p.label &&
      nat.valid p.annots) := by
  have h : pageFacts.valid p =
      (box.valid p.crop && (nat.valid p.rotation && (string.valid p.label &&
        nat.valid p.annots))) := rfl
  rw [h]
  simp only [Bool.and_assoc]

/-! ### Open settings -/

section OpenSettingsCodecs
open Doc.OpenSettings (PageLayout PageMode Direction Prefs Issue Settings)

/-- The index of a page layout. -/
def layoutToNat : PageLayout → Nat
  | .singlePage => 0 | .oneColumn => 1 | .twoColumnLeft => 2 | .twoColumnRight => 3
  | .twoPageLeft => 4 | .twoPageRight => 5

/-- The page layout of an index. -/
def layoutOfNat? : Nat → Option PageLayout
  | 0 => some .singlePage | 1 => some .oneColumn | 2 => some .twoColumnLeft
  | 3 => some .twoColumnRight | 4 => some .twoPageLeft | 5 => some .twoPageRight | _ => none

/-- `/PageLayout`. -/
def pageLayout : Codec PageLayout := enum layoutToNat layoutOfNat? (fun k => by cases k <;> rfl)

/-- The index of a page mode. -/
def modeToNat : PageMode → Nat
  | .useNone => 0 | .useOutlines => 1 | .useThumbs => 2 | .fullScreen => 3 | .useOC => 4
  | .useAttachments => 5

/-- The page mode of an index. -/
def modeOfNat? : Nat → Option PageMode
  | 0 => some .useNone | 1 => some .useOutlines | 2 => some .useThumbs | 3 => some .fullScreen
  | 4 => some .useOC | 5 => some .useAttachments | _ => none

/-- `/PageMode`. -/
def pageMode : Codec PageMode := enum modeToNat modeOfNat? (fun k => by cases k <;> rfl)

/-- `/Direction` (0: left to right, 1: right to left). -/
def direction : Codec Direction :=
  enum (fun | .l2r => 0 | .r2l => 1) (fun | 0 => some .l2r | 1 => some .r2l | _ => none)
    (fun k => by cases k <;> rfl)

/-- `/ViewerPreferences`. -/
def prefs : Codec Prefs :=
  iso (pair bool (pair bool (pair bool (pair bool (pair bool (pair bool (pair pageMode direction)))))))
    (fun p => (p.hideToolbar, p.hideMenubar, p.hideWindowUI, p.fitWindow, p.centerWindow,
      p.displayDocTitle, p.nonFullScreen, p.direction))
    (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2.1, x.2.2.2.2.1, x.2.2.2.2.2.1, x.2.2.2.2.2.2.1,
      x.2.2.2.2.2.2.2⟩)
    (fun _ => rfl)

/-- The payload of each `Issue` tag. -/
def IssueP : Nat → Type
  | 0 => String
  | 1 => List UInt8
  | 2 => List UInt8
  | 3 => Unit
  | 4 => Unit
  | _ => Empty

/-- The payload codec of each `Issue` tag. -/
def issueCs : (t : Nat) → Codec (IssueP t)
  | 0 => string
  | 1 => rawBytes
  | 2 => rawBytes
  | 3 => unit
  | 4 => unit
  | t + 5 => reject (t + 5)

/-- `Issue` as a tagged payload. -/
def Issue.toSig : Issue → (t : Nat) × IssueP t
  | .badValue k => ⟨0, k⟩
  | .actionIgnored k => ⟨1, k⟩
  | .destUnresolved n => ⟨2, n⟩
  | .destNotInDocument => ⟨3, ()⟩
  | .titleTooLong => ⟨4, ()⟩

/-- The inverse of `Issue.toSig`. -/
def Issue.ofSig : (t : Nat) × IssueP t → Issue
  | ⟨0, k⟩ => .badValue k
  | ⟨1, k⟩ => .actionIgnored k
  | ⟨2, n⟩ => .destUnresolved n
  | ⟨3, _⟩ => .destNotInDocument
  | ⟨4, _⟩ => .titleTooLong
  | ⟨_ + 5, e⟩ => e.elim

/-- An open-settings issue (what was not honoured). -/
def issue : Codec Issue := iso (sigma issueCs) Issue.toSig Issue.ofSig (fun x => by cases x <;> rfl)

/-- Issues encode non-empty. -/
theorem issue_ne (i : Issue) : 0 < (issue.enc i).size := iso_ne _ _ _ _ (sigma_ne _) i

end OpenSettingsCodecs

/-- The payload of each `PageRef` tag. -/
def PageRefP : Nat → Type
  | 0 => Nat × Nat
  | 1 => Int
  | 2 => Unit
  | _ => Empty

/-- The payload codec of each `PageRef` tag. -/
def pageRefCs : (t : Nat) → Codec (PageRefP t)
  | 0 => natPair
  | 1 => wideInt
  | 2 => unit
  | t + 3 => reject (t + 3)

/-- A destination's page designator as written (`Core.Doc.Nav.PageRef`). -/
def pageRef : Codec Doc.Nav.PageRef :=
  iso (sigma pageRefCs)
    (fun | .ref n g => ⟨0, (n, g)⟩ | .index i => ⟨1, i⟩ | .other => ⟨2, ()⟩)
    (fun | ⟨0, (n, g)⟩ => .ref n g | ⟨1, i⟩ => .index i | ⟨2, _⟩ => .other | ⟨_ + 3, e⟩ => e.elim)
    (fun x => by cases x <;> rfl)

/-- **An open destination** on the wire (`Core.Doc.Nav.Dest n` with its page as a number). -/
structure DestFacts where
  /-- The named destination it was reached through. -/
  name : Option (List UInt8)
  /-- The page designator as written. -/
  target : Doc.Nav.PageRef
  /-- The resolved page index. -/
  page : Option Nat
  /-- The fit specification. -/
  fitSpec : Doc.Nav.Fit
  deriving DecidableEq, Repr

/-- `DestFacts`. -/
def destFacts : Codec DestFacts :=
  iso (pair (option rawBytes) (pair pageRef (pair (option nat) fit)))
    (fun d => (d.name, d.target, d.page, d.fitSpec)) (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2⟩)
    (fun _ => rfl)

/-- The wire form of a destination. -/
def DestFacts.ofDest {n : Nat} (d : Doc.Nav.Dest n) : DestFacts :=
  ⟨d.name, d.target, d.page.map (·.val), d.fit⟩

/-- A page number as a page of an `n`-page document. -/
def finOf? (n p : Nat) : Option (Fin n) := if h : p < n then some ⟨p, h⟩ else none

/-- The destination of a wire form in an `n`-page document (a page outside it is `none`). -/
def DestFacts.toDest (n : Nat) (d : DestFacts) : Doc.Nav.Dest n :=
  ⟨d.name, d.target, d.page.bind (finOf? n), d.fitSpec⟩

/-- A destination comes back from its wire form. -/
theorem DestFacts.toDest_ofDest {n : Nat} (d : Doc.Nav.Dest n) : (ofDest d).toDest n = d := by
  obtain ⟨nm, t, p, f⟩ := d
  cases p with
  | none => rfl
  | some i => simp [ofDest, toDest, finOf?, i.isLt]

/-- **The open settings** on the wire (`Core.Doc.OpenSettings.Settings n`, task 13.13a). -/
structure OpenFacts where
  /-- `/PageLayout`, if valid. -/
  layout : Option Doc.OpenSettings.PageLayout := none
  /-- `/PageMode`, if valid. -/
  mode : Option Doc.OpenSettings.PageMode := none
  /-- The open destination. -/
  dest : Option DestFacts := none
  /-- `/ViewerPreferences`. -/
  prefs : Doc.OpenSettings.Prefs := {}
  /-- `/Title` of `/Info`, raw bytes. -/
  title : Option (List UInt8) := none
  /-- What could not be honoured. -/
  issues : List Doc.OpenSettings.Issue := []
  deriving DecidableEq, Repr

/-- `OpenFacts`. -/
def openFacts : Codec OpenFacts :=
  iso (pair (option pageLayout) (pair (option pageMode) (pair (option destFacts) (pair prefs
      (pair (option rawBytes) (list issue issue_ne))))))
    (fun o => (o.layout, o.mode, o.dest, o.prefs, o.title, o.issues))
    (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2.1, x.2.2.2.2.1, x.2.2.2.2.2⟩) (fun _ => rfl)

/-- The wire form of open settings. -/
def OpenFacts.ofSettings {n : Nat} (s : Doc.OpenSettings.Settings n) : OpenFacts :=
  ⟨s.layout, s.mode, s.dest.map DestFacts.ofDest, s.prefs, s.title, s.issues⟩

/-- The open settings of a wire form, for an `n`-page document. -/
def OpenFacts.toSettings (n : Nat) (o : OpenFacts) : Doc.OpenSettings.Settings n :=
  ⟨o.layout, o.mode, o.dest.map (·.toDest n), o.prefs, o.title, o.issues⟩

/-- **Open settings come back from their wire form.** -/
theorem OpenFacts.toSettings_ofSettings {n : Nat} (s : Doc.OpenSettings.Settings n) :
    (ofSettings s).toSettings n = s := by
  obtain ⟨l, m, d, p, t, i⟩ := s
  cases d with
  | none => rfl
  | some d => simp [ofSettings, toSettings, DestFacts.toDest_ofDest]

/-! ### Layers configuration -/

/-- **One optional content group** on the wire (`Core.Doc.OptionalContent.Group`). -/
structure GroupFacts where
  /-- Its reference. -/
  key : Nat × Nat
  /-- Its `/Name`, raw bytes. -/
  name : List UInt8
  /-- It starts OFF by `/Usage /View /ViewState`. -/
  viewOff : Bool
  deriving DecidableEq, Repr, Inhabited

/-- `GroupFacts`. -/
def groupFacts : Codec GroupFacts :=
  iso (pair natPair (pair rawBytes bool)) (fun g => (g.key, g.name, g.viewOff))
    (fun x => ⟨x.1, x.2.1, x.2.2⟩) (fun _ => rfl)

/-- Groups encode non-empty. -/
theorem groupFacts_ne (g : GroupFacts) : 0 < (groupFacts.enc g).size :=
  iso_ne _ _ _ _ (pair_ne_left _ _ (pair_ne_left _ _ wideNat_ne)) g

/-- **One `/Order` entry, flattened** (preorder): a group, or a node with its label and the
number of entries directly inside it (which follow it). -/
inductive OrderItem where
  /-- A group. -/
  | group (k : Nat × Nat)
  /-- A nested list with its label and its number of children. -/
  | node (label : Option (List UInt8)) (kids : Nat)
  deriving DecidableEq, Repr, Inhabited

/-- The payload of each `OrderItem` tag. -/
def OrderItemP : Nat → Type
  | 0 => Nat × Nat
  | 1 => Option (List UInt8) × Nat
  | _ => Empty

/-- The payload codec of each `OrderItem` tag. -/
def orderItemCs : (t : Nat) → Codec (OrderItemP t)
  | 0 => natPair
  | 1 => pair (option rawBytes) nat
  | t + 2 => reject (t + 2)

/-- `OrderItem`. -/
def orderItem : Codec OrderItem :=
  iso (sigma orderItemCs)
    (fun | .group k => ⟨0, k⟩ | .node l n => ⟨1, (l, n)⟩)
    (fun | ⟨0, k⟩ => .group k | ⟨1, (l, n)⟩ => .node l n | ⟨_ + 2, e⟩ => e.elim)
    (fun x => by cases x <;> rfl)

/-- Order items encode non-empty. -/
theorem orderItem_ne (o : OrderItem) : 0 < (orderItem.enc o).size :=
  iso_ne _ _ _ _ (sigma_ne _) o

section OrderFlat
open Doc.OptionalContent (Order)

mutual
/-- The preorder items of one entry. -/
def flatOne : Order → List OrderItem
  | .group k => [.group k]
  | .node l ks => .node l ks.length :: flatList ks
/-- The preorder items of a list of entries. -/
def flatList : List Order → List OrderItem
  | [] => []
  | o :: os => flatOne o ++ flatList os
end

end OrderFlat

/-- Read `n` entries from preorder items (fuel `f`); returns the entries and the items left. -/
def parseN : Nat → Nat → List OrderItem →
    Option (List Doc.OptionalContent.Order × List OrderItem)
  | 0, _, _ => none
  | _ + 1, 0, xs => some ([], xs)
  | _ + 1, _ + 1, [] => none
  | f + 1, n + 1, .group k :: xs =>
    match parseN f n xs with
    | some (os, r) => some (.group k :: os, r)
    | none => none
  | f + 1, n + 1, .node l m :: xs =>
    match parseN f m xs with
    | none => none
    | some (kids, r) =>
      match parseN f n r with
      | some (os, r') => some (.node l kids :: os, r')
      | none => none

section OrderParse
open Doc.OptionalContent (Order)

mutual
/-- Parsing the items of an entry followed by those of a list gives them back. -/
theorem parseN_flatOne : ∀ (o : Order) (os : List Order) (rest : List OrderItem) (f : Nat),
    (flatOne o ++ flatList os).length < f →
    parseN f (os.length + 1) (flatOne o ++ flatList os ++ rest) = some (o :: os, rest)
  | .group k, os, rest, f + 1, h => by
    simp only [flatOne, List.cons_append, List.nil_append, List.length_cons] at h ⊢
    simp only [parseN, parseN_flatList os rest f (by omega)]
  | .node l ks, os, rest, f + 1, h => by
    simp only [flatOne, List.length_cons, List.cons_append, List.length_append] at h ⊢
    simp only [List.append_assoc]
    simp only [parseN, parseN_flatList ks (flatList os ++ rest) f (by omega),
      parseN_flatList os rest f (by omega)]
  | _, _, _, 0, h => by simp at h
termination_by o os => sizeOf o + sizeOf os
decreasing_by all_goals simp_wf <;> omega

/-- Parsing the items of a list of entries gives them back. -/
theorem parseN_flatList : ∀ (os : List Order) (rest : List OrderItem) (f : Nat),
    (flatList os).length < f → parseN f os.length (flatList os ++ rest) = some (os, rest)
  | [], rest, f + 1, _ => by simp [flatList, parseN]
  | o :: os, rest, f, h => by
    simp only [flatList] at h ⊢
    exact parseN_flatOne o os rest f h
  | [], _, 0, h => by simp at h
termination_by os => sizeOf os
decreasing_by all_goals simp_wf <;> omega
end

end OrderParse

/-- `/Order` flattened, behind a root header carrying the number of top-level entries. -/
def flatten (os : List Doc.OptionalContent.Order) : List OrderItem :=
  .node none os.length :: flatList os

/-- `/Order` of its flattened form (`[]` when malformed). -/
def unflatten : List OrderItem → List Doc.OptionalContent.Order
  | .node _ n :: rest =>
    match parseN (rest.length + 1) n rest with
    | some (os, []) => os
    | _ => []
  | _ => []

/-- **`/Order` comes back from its flattened form.** -/
theorem unflatten_flatten (os : List Doc.OptionalContent.Order) : unflatten (flatten os) = os := by
  have h := parseN_flatList os [] ((flatList os).length + 1) (by omega)
  simp only [List.append_nil] at h
  simp only [flatten, unflatten, h]

/-- **The layers configuration** on the wire (`Core.Doc.OptionalContent.Config`, task 13.13a):
the fields in order, `/Order` flattened (`flatten`). -/
structure LayersFacts where
  /-- The groups (`/OCGs`). -/
  groups : List GroupFacts
  /-- `/D /Name`. -/
  name : List UInt8
  /-- `/D /BaseState`. -/
  baseState : Doc.OptionalContent.BaseState
  /-- `/D /ON`. -/
  onList : List (Nat × Nat)
  /-- `/D /OFF`. -/
  offList : List (Nat × Nat)
  /-- `/D /Order`, flattened. -/
  order : List OrderItem
  /-- `/D /RBGroups`. -/
  rbGroups : List (List (Nat × Nat))
  /-- `/D /Locked`. -/
  locked : List (Nat × Nat)
  deriving DecidableEq, Repr, Inhabited

/-- The most items a flattened `/Order` may have (task 29.7a). `Core.Doc.OptionalContent.read`
visits at most `Limits.maxOCGroups` = 4,096 elements, so a document's list has at most 4,097 items
under the default limits. `parseN` and the layers panel recurse over the items on the client's
stack: without the check a compromised worker could end the GUI with a long list. -/
def maxOrderItems : Nat := 8192

/-- A flattened `/Order` of at most `maxOrderItems` items. -/
def orderItems : Codec (List OrderItem) :=
  guarded (list orderItem orderItem_ne) (fun xs => decide (xs.length ≤ maxOrderItems))

/-- A `/BaseState`. -/
def baseState : Codec Doc.OptionalContent.BaseState :=
  enum (fun | .on => 0 | .off => 1 | .unchanged => 2)
    (fun | 0 => some .on | 1 => some .off | 2 => some .unchanged | _ => none)
    (fun k => by cases k <;> rfl)

/-- A list of group keys. -/
def keys : Codec (List (Nat × Nat)) := list ocKey ocKey_ne

/-- `LayersFacts`. -/
def layersFacts : Codec LayersFacts :=
  iso (pair (list groupFacts groupFacts_ne) (pair rawBytes (pair baseState (pair keys (pair keys
      (pair orderItems (pair (list keys (list_ne _ _)) keys)))))))
    (fun c => (c.groups, c.name, c.baseState, c.onList, c.offList, c.order, c.rbGroups, c.locked))
    (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2.1, x.2.2.2.2.1, x.2.2.2.2.2.1, x.2.2.2.2.2.2.1,
      x.2.2.2.2.2.2.2⟩)
    (fun _ => rfl)

/-- The wire form of a layers configuration. -/
def LayersFacts.ofConfig (c : Doc.OptionalContent.Config) : LayersFacts :=
  ⟨c.groups.map fun g => ⟨g.key, g.name, g.viewOff⟩, c.name, c.baseState, c.onList, c.offList,
    flatten c.order, c.rbGroups, c.locked⟩

/-- The layers configuration of a wire form. -/
def LayersFacts.toConfig (l : LayersFacts) : Doc.OptionalContent.Config :=
  ⟨l.groups.map fun g => ⟨g.key, g.name, g.viewOff⟩, l.name, l.baseState, l.onList, l.offList,
    unflatten l.order, l.rbGroups, l.locked⟩

/-- **A layers configuration comes back from its wire form.** -/
theorem LayersFacts.toConfig_ofConfig (c : Doc.OptionalContent.Config) :
    (ofConfig c).toConfig = c := by
  obtain ⟨gs, nm, bs, on, off, ord, rb, lk⟩ := c
  simp only [ofConfig, toConfig, List.map_map, unflatten_flatten]
  congr 1
  conv => rhs; rw [← List.map_id gs]
  apply List.map_congr_left
  intro g _
  rfl

/-! ### Attachments -/

deriving instance DecidableEq for Doc.Rect
deriving instance DecidableEq for Doc.Attachments.Attachment
deriving instance DecidableEq for Doc.Attachments.Icon
deriving instance DecidableEq for Doc.Attachments.Listing

/-- An exact rectangle (`Doc.Rect`): four decimals; corners out of order are `badValue`. -/
def rect : Codec Doc.Rect :=
  partialIso (pair decimal (pair decimal (pair decimal decimal)))
    (fun r => (r.llx, r.lly, r.urx, r.ury))
    (fun x => if hx : Doc.numLe x.1 x.2.2.1 = true then
        if hy : Doc.numLe x.2.1 x.2.2.2 = true then some ⟨x.1, x.2.1, x.2.2.1, x.2.2.2, hx, hy⟩
        else none
      else none)
    (fun r => by simp [r.hx, r.hy])

/-- Why an attachment has no stream. -/
def problem : Codec Doc.Attachments.Problem :=
  enum (fun | .notEmbedded => 0 | .badEF => 1 | .notAStream => 2)
    (fun | 0 => some .notEmbedded | 1 => some .badEF | 2 => some .notAStream | _ => none)
    (fun k => by cases k <;> rfl)

/-- One listed attachment (`Core.Doc.Attachments.Attachment`, every field). -/
def attachmentEntry : Codec Doc.Attachments.Attachment :=
  iso (pair string (pair string (pair (option string) (pair (option wideNat) (pair (option wideNat)
      (pair (option nat) (pair bool (pair (option string) (pair (option string)
      (pair (option string) (pair (option nat) (pair bool (pair (option wideNat)
      (pair (option natPair) (option problem)))))))))))))))
    (fun a => (a.name, a.fileName, a.desc, a.size, a.dl, a.stored, a.filtered, a.mime, a.created,
      a.modified, a.page, a.inTree, a.specNum, a.stream, a.problem))
    (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2.1, x.2.2.2.2.1, x.2.2.2.2.2.1, x.2.2.2.2.2.2.1,
      x.2.2.2.2.2.2.2.1, x.2.2.2.2.2.2.2.2.1, x.2.2.2.2.2.2.2.2.2.1, x.2.2.2.2.2.2.2.2.2.2.1,
      x.2.2.2.2.2.2.2.2.2.2.2.1, x.2.2.2.2.2.2.2.2.2.2.2.2.1, x.2.2.2.2.2.2.2.2.2.2.2.2.2.1,
      x.2.2.2.2.2.2.2.2.2.2.2.2.2.2⟩)
    (fun _ => rfl)

/-- Attachments encode non-empty. -/
theorem attachmentEntry_ne (a : Doc.Attachments.Attachment) : 0 < (attachmentEntry.enc a).size :=
  iso_ne _ _ _ _ (pair_ne_left _ _ string_ne) a

/-- A file attachment annotation's icon. -/
def icon : Codec Doc.Attachments.Icon :=
  iso (pair nat (pair rect nat)) (fun i => (i.page, i.rect, i.entry))
    (fun x => ⟨x.1, x.2.1, x.2.2⟩) (fun _ => rfl)

/-- Icons encode non-empty. -/
theorem icon_ne (i : Doc.Attachments.Icon) : 0 < (icon.enc i).size :=
  iso_ne _ _ _ _ (pair_ne_left _ _ nat_ne) i

/-- **The attachments list** (`Core.Doc.Attachments.Listing`, as it is). -/
def listing : Codec Doc.Attachments.Listing :=
  iso (pair (list attachmentEntry attachmentEntry_ne) (pair (list icon icon_ne) (pair nat bool)))
    (fun l => (l.entries, l.icons, l.warnings, l.truncated))
    (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2⟩) (fun _ => rfl)

/-! ### Protection -/

/-- The signature state Save checks (`App.Save.SigState`). -/
inductive SigFacts where
  /-- No signature. -/
  | unsigned
  /-- Signed, not certified. -/
  | signed
  /-- Certified with `/DocMDP` permission level `p`. -/
  | certified (p : Nat)
  deriving DecidableEq, Repr, Inhabited

/-- The payload of each `SigFacts` tag. -/
def SigP : Nat → Type
  | 0 => Unit
  | 1 => Unit
  | 2 => Nat
  | _ => Empty

/-- The payload codec of each `SigFacts` tag. -/
def sigCs : (t : Nat) → Codec (SigP t)
  | 0 => unit
  | 1 => unit
  | 2 => nat
  | t + 3 => reject (t + 3)

/-- `SigFacts`. -/
def sigFacts : Codec SigFacts :=
  iso (sigma sigCs)
    (fun | .unsigned => ⟨0, ()⟩ | .signed => ⟨1, ()⟩ | .certified p => ⟨2, p⟩)
    (fun | ⟨0, _⟩ => .unsigned | ⟨1, _⟩ => .signed | ⟨2, p⟩ => .certified p | ⟨_ + 3, e⟩ => e.elim)
    (fun x => by cases x <;> rfl)

/-- An encryption method. -/
def cryptMethod : Codec Crypt.Method :=
  enum (fun | .identity => 0 | .rc4 => 1 | .aesv2 => 2 | .aesv3 => 3)
    (fun | 0 => some .identity | 1 => some .rc4 | 2 => some .aesv2 | 3 => some .aesv3 | _ => none)
    (fun k => by cases k <;> rfl)

/-- **The protection state** Save checks (`App.Save.Protection`): the string and stream
encryption methods when the document is encrypted, and the signature state. -/
structure ProtectionFacts where
  /-- `/StrF` and `/StmF` methods, when encrypted. -/
  methods : Option (Crypt.Method × Crypt.Method) := none
  /-- The signature state. -/
  sig : SigFacts := .unsigned
  deriving DecidableEq, Repr, Inhabited

/-- `ProtectionFacts`. -/
def protectionFacts : Codec ProtectionFacts :=
  iso (pair (option (pair cryptMethod cryptMethod)) sigFacts) (fun p => (p.methods, p.sig))
    (fun x => ⟨x.1, x.2⟩) (fun _ => rfl)

/-! ### Saved marks -/

deriving instance DecidableEq for App.Marks.Anchor
deriving instance DecidableEq for App.Marks.Kind
deriving instance DecidableEq for App.Marks.Mark

/-- A highlight colour. -/
def color : Codec App.Marks.Color :=
  enum (fun | .yellow => 0 | .green => 1 | .blue => 2 | .pink => 3 | .red => 4)
    (fun | 0 => some .yellow | 1 => some .green | 2 => some .blue | 3 => some .pink
         | 4 => some .red | _ => none)
    (fun k => by cases k <;> rfl)

/-- The payload of each anchor tag. -/
def AnchorP : Nat → Type
  | 0 => List Raster.Geom.Box × Option Raster.Geom.Pt
  | 1 => Raster.Geom.Pt
  | _ => Empty

/-- The payload codec of each anchor tag. -/
def anchorCs : (t : Nat) → Codec (AnchorP t)
  | 0 => pair (list box box_ne) (option pt)
  | 1 => pt
  | t + 2 => reject (t + 2)

/-- A note's anchor; a text anchor with the place its icon was dragged to, if any. -/
def anchor : Codec App.Marks.Anchor :=
  iso (sigma anchorCs)
    (fun | .quads qs ic => ⟨0, (qs, ic)⟩ | .point p => ⟨1, p⟩)
    (fun | ⟨0, (qs, ic)⟩ => .quads qs ic | ⟨1, p⟩ => .point p | ⟨_ + 2, e⟩ => e.elim)
    (fun x => by cases x <;> rfl)

/-- An RGB colour as three numbers. -/
def rgb : Codec App.Marks.Rgb := pair wideNat (pair wideNat wideNat)

/-- The payload of each mark kind tag. -/
def KindP : Nat → Type
  | 0 => List Raster.Geom.Box
  | 1 => String × App.Marks.Anchor
  | 2 => String × Raster.Geom.Pt × Nat × App.Marks.Rgb
  | 3 => List (List Raster.Geom.Pt) × Nat × Nat × App.Marks.Rgb
  | _ => Empty

/-- The payload codec of each mark kind tag. -/
def kindCs : (t : Nat) → Codec (KindP t)
  | 0 => list box box_ne
  | 1 => pair string anchor
  | 2 => pair string (pair pt (pair wideNat rgb))
  | 3 => pair (list (list pt pt_ne) (list_ne _ _)) (pair wideNat (pair wideNat rgb))
  | t + 4 => reject (t + 4)

/-- A mark's kind. -/
def kind : Codec App.Marks.Kind :=
  iso (sigma kindCs)
    (fun | .highlight qs => ⟨0, qs⟩ | .note t a => ⟨1, (t, a)⟩
         | .freeText t p s c => ⟨2, (t, p, s, c)⟩ | .ink ss w o c => ⟨3, (ss, w, o, c)⟩)
    (fun | ⟨0, qs⟩ => .highlight qs | ⟨1, (t, a)⟩ => .note t a
         | ⟨2, (t, p, s, c)⟩ => .freeText t p s c | ⟨3, (ss, w, o, c)⟩ => .ink ss w o c
         | ⟨_ + 4, e⟩ => e.elim)
    (fun x => by cases x <;> rfl)

/-- **A mark** (`App.Marks.Mark`, as it is). -/
def mark : Codec App.Marks.Mark :=
  iso (pair wideNat (pair nat (pair color kind))) (fun m => (m.id, m.page, m.color, m.kind))
    (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2⟩) (fun _ => rfl)

/-- Marks encode non-empty. -/
theorem mark_ne (m : App.Marks.Mark) : 0 < (mark.enc m).size :=
  iso_ne _ _ _ _ (pair_ne_left _ _ wideNat_ne) m

/-- **One of our annotations in the file**, as the save's scan finds it (`App.Save.Entry`, every
field; `Serve.entryOfSaved_savedOf`). -/
structure SavedMark where
  /-- The `/Rect` of a `/Text` annotation. -/
  noteRect : Option Raster.Geom.Box
  /-- The mark as read. -/
  mark : App.Marks.Mark
  /-- Its object, when `/Annots` refers to it indirectly. -/
  ref : Option (Nat × Nat)
  /-- A highlight's `/Popup` object. -/
  popup : Option (Nat × Nat)
  /-- A highlight's comment text (empty for none). -/
  comment : String
  /-- The comment note's id (rule A11). -/
  commentId : Option Nat
  /-- Where the reader moved the comment's icon. -/
  commentIcon : Option Raster.Geom.Pt
  /-- `/CreationDate`. -/
  created : String
  /-- How often the page's `/Annots` lists the annotation (task 29.11a). -/
  listed : Nat
  /-- How often it lists the popup. -/
  popupListed : Nat
  /-- Whether the popup is listed among the elements that readers look at. -/
  popupRead : Bool
  deriving DecidableEq, Repr, Inhabited

/-- `SavedMark`. -/
def savedMark : Codec SavedMark :=
  iso (pair mark (pair (option box) (pair (option natPair) (pair (option natPair) (pair string
      (pair (option wideNat) (pair (option pt) (pair string (pair nat (pair nat bool))))))))))
    (fun e => (e.mark, e.noteRect, e.ref, e.popup, e.comment, e.commentId, e.commentIcon, e.created,
      e.listed, e.popupListed, e.popupRead))
    (fun x => ⟨x.2.1, x.1, x.2.2.1, x.2.2.2.1, x.2.2.2.2.1, x.2.2.2.2.2.1, x.2.2.2.2.2.2.1,
      x.2.2.2.2.2.2.2.1, x.2.2.2.2.2.2.2.2.1, x.2.2.2.2.2.2.2.2.2.1, x.2.2.2.2.2.2.2.2.2.2⟩)
    (fun _ => rfl)

/-- Saved marks encode non-empty. -/
theorem savedMark_ne (e : SavedMark) : 0 < (savedMark.enc e).size :=
  iso_ne _ _ _ _ (pair_ne_left _ _ mark_ne) e

/-- **A marks store** on the wire (`App.Marks.Store`): its fields, the `/Rect`s of the saved notes
as pairs in the order of the ids. -/
structure StoreFacts where
  /-- The marks, oldest first. -/
  marks : List App.Marks.Mark := []
  /-- The id the next mark gets. -/
  nextId : Nat := 1
  /-- Ids of the marks stored in the open file. -/
  saved : List Nat := []
  /-- The saved marks as they are in the file. -/
  base : List App.Marks.Mark := []
  /-- The `/Rect` of each saved `/Text` annotation, by mark id. -/
  savedRects : List (Nat × Raster.Geom.Box) := []
  deriving DecidableEq, Repr, Inhabited

/-- `StoreFacts`. -/
def storeFacts : Codec StoreFacts :=
  iso (pair (list mark mark_ne) (pair wideNat (pair (list wideNat wideNat_ne)
      (pair (list mark mark_ne)
        (list (pair wideNat box) (pair_ne_left _ _ wideNat_ne))))))
    (fun s => (s.marks, s.nextId, s.saved, s.base, s.savedRects))
    (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2.1, x.2.2.2.2⟩) (fun _ => rfl)

/-- The wire form of a store. -/
def StoreFacts.ofStore (s : App.Marks.Store) : StoreFacts :=
  ⟨s.marks.toList, s.nextId, s.saved, s.base, s.savedRects.toList⟩

/-- The store of a wire form. -/
def StoreFacts.toStore (s : StoreFacts) : App.Marks.Store :=
  { marks := s.marks.toArray, nextId := s.nextId, saved := s.saved, base := s.base,
    savedRects := Std.TreeMap.ofList s.savedRects }

/-- A map of rectangles has the same entries after a trip through its pairs. -/
theorem icons_ofList_toList (r : App.Marks.Icons) (id : Nat) :
    (Std.TreeMap.ofList r.toList : App.Marks.Icons)[id]? = r[id]? := by
  cases h : r[id]? with
  | some v =>
    exact Std.TreeMap.getElem?_ofList_of_mem (by simp) Std.TreeMap.distinct_keys_toList
      (Std.TreeMap.mem_toList_iff_getElem?_eq_some.mpr h)
  | none =>
    refine Std.TreeMap.getElem?_ofList_of_contains_eq_false ?_
    rw [Bool.eq_false_iff]
    intro hc
    rw [List.contains_iff_mem, List.mem_map] at hc
    obtain ⟨⟨k, v⟩, hm, rfl⟩ := hc
    rw [Std.TreeMap.mem_toList_iff_getElem?_eq_some.mp hm] at h
    cases h

/-- **A store comes back from its wire form**: the marks, the next id, the saved ids and the saved
marks are the same, and every id has the same saved `/Rect`. (The tree maps themselves may be
balanced differently.) -/
theorem StoreFacts.toStore_ofStore (s : App.Marks.Store) :
    (ofStore s).toStore.marks = s.marks ∧ (ofStore s).toStore.nextId = s.nextId ∧
      (ofStore s).toStore.saved = s.saved ∧ (ofStore s).toStore.base = s.base ∧
      ∀ id : Nat, (ofStore s).toStore.savedRects[id]? = s.savedRects[id]? := by
  exact ⟨by simp [ofStore, toStore], rfl, rfl, rfl, icons_ofList_toList s.savedRects⟩

/-! ### Task 29.7b: what the strict check needs of a save's plan -/

/-- A list of mark ids. -/
def ids : Codec (List Nat) := list wideNat wideNat_ne

/-- Rectangles by mark id. -/
def rects : Codec (List (Nat × Raster.Geom.Box)) :=
  list (pair wideNat box) (pair_ne_left _ _ wideNat_ne)

/-- **What `strictCheck` needs of a save's plan and of the original document** (task 29.7b): the
worker that built the update makes it, the client passes it on unread. -/
structure PlanFacts where
  /-- The ids written: added or changed marks and comments (`App.Save.Plan.written`). -/
  written : List Nat := []
  /-- The ids deleted (`App.Save.Plan.gone`). -/
  gone : List Nat := []
  /-- The `/Rect` each note's icon was planned at, by mark id (`App.Save.Plan.rects`). -/
  rects : List (Nat × Raster.Geom.Box) := []
  /-- The original document's page objects in order (`App.Save.pageRefs`). -/
  pages : List (Nat × Nat) := []
  deriving DecidableEq, Repr, Inhabited

/-- `PlanFacts`. -/
def planFacts : Codec PlanFacts :=
  iso (pair ids (pair ids (pair rects keys)))
    (fun p => (p.written, p.gone, p.rects, p.pages)) (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2⟩)
    (fun _ => rfl)

/-- The number of marks the save wrote or deleted, as `App.Save.build` counts them. -/
def PlanFacts.count (p : PlanFacts) : Nat := p.written.length + p.gone.length

/-! ### The answer -/

/-- **The document facts**: everything the shells read from the open document when they open it,
in one answer (see the section doc). The page count is `pages.length`. -/
structure DocFacts where
  /-- The file was opened by the repair path (`Api.Document.repaired`). -/
  repaired : Bool
  /-- The trailer has `/Encrypt` (`Api.Document.encrypted`). -/
  encrypted : Bool
  /-- Per page: CropBox, `/Rotate`, label, `/Annots` count. -/
  pages : List PageFacts
  /-- The open settings. -/
  openSettings : OpenFacts
  /-- The layers configuration (`none`: no optional content). -/
  layers : Option LayersFacts
  /-- The attachments list. -/
  attachments : Doc.Attachments.Listing
  /-- The protection state. -/
  protection : ProtectionFacts
  /-- The saved-marks scan (`App.Save.scan`). -/
  saved : List SavedMark
  /-- The marks store of the file (`App.Save.readStore`). -/
  store : StoreFacts
  deriving DecidableEq

/-- `DocFacts`. -/
def docFacts : Codec DocFacts :=
  iso (pair bool (pair bool (pair (list pageFacts pageFacts_ne) (pair openFacts
      (pair (option layersFacts) (pair listing (pair protectionFacts
      (pair (list savedMark savedMark_ne) storeFacts))))))))
    (fun f => (f.repaired, f.encrypted, f.pages, f.openSettings, f.layers, f.attachments,
      f.protection, f.saved, f.store))
    (fun x => ⟨x.1, x.2.1, x.2.2.1, x.2.2.2.1, x.2.2.2.2.1, x.2.2.2.2.2.1, x.2.2.2.2.2.2.1,
      x.2.2.2.2.2.2.2.1, x.2.2.2.2.2.2.2.2⟩)
    (fun _ => rfl)

/-! ### Task 13.59: other programs' annotations per page

The facts count, for each page, the elements of its `/Annots` and those of ours that the marks of the
file account for; the rest is `othersOn`. What a save does to a page's list depends on the edits too:
the viewers count that with the save's own plan (`App.Save.Room`, made of the same facts by
`Serve.roomOf`, task 29.11a). -/

/-- The `/Annots` elements of page `p` that the marks of the file account for (tasks 13.59, 29.11a): each
scanned entry, as often as it is listed, and the popup of a highlight **with a comment** (rule A3), as
often as it is listed. A popup that another program gave a highlight without a comment is not written by
Save, and one that is not in the list takes no place there. -/
def DocFacts.oursOn (f : DocFacts) (p : Nat) : Nat :=
  f.saved.foldl (fun n e =>
    if e.mark.page == p then n + e.listed + (if e.comment.isEmpty then 0 else e.popupListed)
    else n) 0

/-- **The annotations of page `p` that the store does not write** (task 13.59): the page's
`/Annots` count (`PageFacts.annots`, as the writer counts its original list) minus ours
(`oursOn`); 0 for a page the facts do not list. -/
def DocFacts.othersOn (f : DocFacts) (p : Nat) : Nat :=
  match f.pages[p]? with
  | some pg => pg.annots - f.oursOn p
  | none => 0

/-- Without saved marks of ours, every annotation of a page is another program's. -/
theorem DocFacts.othersOn_of_saved_nil (f : DocFacts) (h : f.saved = []) (p : Nat) :
    f.othersOn p = (f.pages[p]?.map (·.annots)).getD 0 := by
  unfold othersOn oursOn
  rw [h]
  cases f.pages[p]? <;> rfl

/-- Other programs' annotations never exceed the page's `/Annots` count. -/
theorem DocFacts.othersOn_le (f : DocFacts) (p : Nat) :
    f.othersOn p ≤ (f.pages[p]?.map (·.annots)).getD 0 := by
  unfold othersOn
  cases f.pages[p]? <;> simp

/-! ## Requests and responses -/

/-- A request from the client to the worker. The worker holds at most one open
document. All requests except the two opens and `quit` refer to it. -/
inductive Request where
  /-- Open a document from its **bytes** (never a path); `allowRepair := false` is strict
  mode (`LeanPdf.Api.OpenOptions`). Answered by `docInfo` or `error`. -/
  | openDoc (bytes : ByteArray) (allowRepair : Bool)
  /-- The open document's page count and flags. Answered by `docInfo`. -/
  | info
  /-- Page `page` (0-based): label and displayed size. Answered by `pageInfo`. -/
  | pageInfo (page : Nat)
  /-- Render page `page` at `zoom` pixels per point with an extra clockwise rotation of
  `rotation` quarter turns, under the layers state `oc` (task 12.2d; `none`: the document's
  default configuration). Answered by `image`. -/
  | render (page : Nat) (zoom : Rat) (rotation : Nat) (oc : Option Doc.OptionalContent.State)
  /-- The text and glyphs of page `page` (with annotation text when `withAnnots`). Answered by
  `text`. -/
  | text (page : Nat) (withAnnots : Bool)
  /-- The outline. Answered by `outline`. -/
  | outline
  /-- The links of page `page`. Answered by `links`. -/
  | links (page : Nat)
  /-- End the worker. Answered by `bye`. -/
  | quit
  /-- Task 12.2d: the selection and search index of page `page` (the viewer's text: page and
  annotations, CropBox and clip filtering, under the layers state `oc`). Answered by
  `pageIndex`. -/
  | pageIndex (page : Nat) (oc : Option Doc.OptionalContent.State)
  /-- Task 12.2d: the links of page `page` as the viewer reads them (`App.Links.pageLinks`).
  Answered by `viewLinks`. -/
  | viewLinks (page : Nat)
  /-- Strictly open the supplied bytes using a user password. The worker
  checks the password format and authenticates before installing a document. -/
  | openDocUser (bytes password : ByteArray)
  /-- Task 16.11 (issue #38, deep zoom): the window `(x, y, w, h)` of page `page` rendered as
  `render page zoom rotation oc` renders the whole page, in **page-image pixels** (the page's
  whole, uncropped image at that zoom and rotation, origin at its top-left corner; the
  coordinates of `App.View.tilesFor` and `Core.Raster.Region.renderRegion`). The window must
  lie inside the page image and hold at most `maxRegionPixels` pixels; otherwise the answer is
  `error .pageFailed`. Answered by `image` (`w × h`). -/
  | renderRegion (page : Nat) (zoom : Rat) (rotation : Nat) (oc : Option Doc.OptionalContent.State)
      (x y w h : Nat)
  /-- Task 29.7a: the facts of the open document that the shells read when they open it
  (`DocFacts`), however it was opened: after `openDocUser` too. No request carries a password but
  `openDocUser`. Answered by `docFacts`, or by `error .responseTooLarge`. -/
  | docFacts
  /-- Task 29.7a: the decoded bytes of entry `index` of the attachments list
  (`Core.Doc.Attachments.decode`, at most `Limits.maxDecodedStreamBytes`). Answered by
  `attachment` or `error .pageFailed`. -/
  | attachment (index : Nat)
  /-- Task 29.7b: the update that saves `store` into the open document (`App.Save.buildPlan`), dated
  `date`. `ivSeed` feeds the AES IVs: the client takes it from the operating system
  (`App.Save.freshSeed`), and for an encrypted document one shorter than `App.Save.seedSize` is
  refused. Answered by `saveUpdate`, or by `error .pageFailed` with `App.Save.build`'s message. The
  output is **not yet checked**: that is `strictCheck`'s work. -/
  | saveBuild (store : StoreFacts) (date : String) (ivSeed : ByteArray)
  /-- Task 29.7b: every check of a save's output `bytes` (the original bytes and the update) before
  it may be written: it reopens strictly, its page list is the original's, and its marks read back as
  `store` and `plan` say (`App.Save.checkOutput`). Needs no open document and changes none; meant for
  a fresh worker, which the original document has not touched. Answered by `checked`, or by
  `error .pageFailed` with `App.Save.build`'s message. -/
  | strictCheck (bytes : ByteArray) (store : StoreFacts) (plan : PlanFacts)
  /-- Task 29.7b: the open document with only the changes of saved marks in `store`
  (`App.Save.preview`). Answered by `preview`, or by `error .pageFailed` with its message. -/
  | preview (store : StoreFacts) (date : String)
  deriving DecidableEq, Inhabited

/-- The payload of each request tag (tag 0 and tags above 17 are invalid). -/
def RequestP : Nat → Type
  | 1 => ByteArray × Bool
  | 2 => Unit
  | 3 => Nat
  | 4 => Nat × Rat × Nat × Option Doc.OptionalContent.State
  | 5 => Nat × Bool
  | 6 => Unit
  | 7 => Nat
  | 8 => Unit
  | 9 => Nat × Option Doc.OptionalContent.State
  | 10 => Nat
  | 11 => ByteArray × ByteArray
  | 12 => Nat × Rat × Nat × Option Doc.OptionalContent.State × Nat × Nat × Nat × Nat
  | 13 => Unit
  | 14 => Nat
  | 15 => StoreFacts × String × ByteArray
  | 16 => ByteArray × StoreFacts × PlanFacts
  | 17 => StoreFacts × String
  | _ => Empty

/-- The payload codec of each request tag. -/
def requestCs : (t : Nat) → Codec (RequestP t)
  | 0 => reject 0
  | 1 => pair bytes bool
  | 2 => unit
  | 3 => nat
  | 4 => pair nat (pair rat (pair nat (option ocState)))
  | 5 => pair nat bool
  | 6 => unit
  | 7 => nat
  | 8 => unit
  | 9 => pair nat (option ocState)
  | 10 => nat
  | 11 => pair bytes bytes
  | 12 =>
    pair nat (pair rat (pair nat (pair (option ocState) (pair nat (pair nat (pair nat nat))))))
  | 13 => unit
  | 14 => nat
  | 15 => pair storeFacts (pair string bytes)
  | 16 => pair bytes (pair storeFacts planFacts)
  | 17 => pair storeFacts string
  | t + 18 => reject (t + 18)

/-- `Request` as a tagged payload. -/
def Request.toSig : Request → (t : Nat) × RequestP t
  | .openDoc b r => ⟨1, (b, r)⟩
  | .info => ⟨2, ()⟩
  | .pageInfo i => ⟨3, i⟩
  | .render i z r oc => ⟨4, (i, z, r, oc)⟩
  | .text i a => ⟨5, (i, a)⟩
  | .outline => ⟨6, ()⟩
  | .links i => ⟨7, i⟩
  | .quit => ⟨8, ()⟩
  | .pageIndex i oc => ⟨9, (i, oc)⟩
  | .viewLinks i => ⟨10, i⟩
  | .openDocUser b p => ⟨11, (b, p)⟩
  | .renderRegion i z r oc x y w h => ⟨12, (i, z, r, oc, x, y, w, h)⟩
  | .docFacts => ⟨13, ()⟩
  | .attachment i => ⟨14, i⟩
  | .saveBuild s d v => ⟨15, (s, d, v)⟩
  | .strictCheck b s p => ⟨16, (b, s, p)⟩
  | .preview s d => ⟨17, (s, d)⟩

/-- The inverse of `Request.toSig`. -/
def Request.ofSig : (t : Nat) × RequestP t → Request
  | ⟨0, e⟩ => e.elim
  | ⟨1, (b, r)⟩ => .openDoc b r
  | ⟨2, _⟩ => .info
  | ⟨3, i⟩ => .pageInfo i
  | ⟨4, (i, z, r, oc)⟩ => .render i z r oc
  | ⟨5, (i, a)⟩ => .text i a
  | ⟨6, _⟩ => .outline
  | ⟨7, i⟩ => .links i
  | ⟨8, _⟩ => .quit
  | ⟨9, (i, oc)⟩ => .pageIndex i oc
  | ⟨10, i⟩ => .viewLinks i
  | ⟨11, (b, p)⟩ => .openDocUser b p
  | ⟨12, (i, z, r, oc, x, y, w, h)⟩ => .renderRegion i z r oc x y w h
  | ⟨13, _⟩ => .docFacts
  | ⟨14, i⟩ => .attachment i
  | ⟨15, (s, d, v)⟩ => .saveBuild s d v
  | ⟨16, (b, s, p)⟩ => .strictCheck b s p
  | ⟨17, (s, d)⟩ => .preview s d
  | ⟨_ + 18, e⟩ => e.elim

/-- **The request codec**: one tag byte, then the fields. -/
def request : Codec Request :=
  iso (sigma requestCs) Request.toSig Request.ofSig (fun x => by cases x <;> rfl)

/-- **The request for a window** (task 16.11) of page `page` rendered at `zoom` with `rotation`
extra quarter turns under `oc`, when it can be answered: `none` for an empty window or one of
more than `maxRegionPixels` pixels (the clients refuse it without sending). Whether it lies
inside the page image is the worker's check (it needs the page box). -/
def Request.region? (page : Nat) (zoom : Rat) (rotation : Nat)
    (oc : Option Doc.OptionalContent.State) (x y w h : Nat) : Option Request :=
  if 0 < w && 0 < h && w * h ≤ maxRegionPixels then
    some (.renderRegion page zoom rotation oc x y w h)
  else none

/-- A window the clients send holds at most `maxRegionPixels` pixels. -/
theorem Request.region?_pixels {page : Nat} {zoom : Rat} {rotation : Nat}
    {oc : Option Doc.OptionalContent.State} {x y w h : Nat} {r : Request}
    (hr : Request.region? page zoom rotation oc x y w h = some r) :
    r = .renderRegion page zoom rotation oc x y w h ∧ 0 < w ∧ 0 < h ∧
      w * h ≤ maxRegionPixels := by
  unfold Request.region? at hr
  split at hr
  · rename_i hc
    simp only [Bool.and_eq_true, decide_eq_true_eq] at hc
    cases hr
    exact ⟨rfl, hc.1.1, hc.1.2, hc.2⟩
  · cases hr

/-- Error kinds carried by `Response.error`. -/
inductive ErrorKind where
  /-- The request frame did not decode (bad tag, truncated field, trailing bytes …). -/
  | malformed
  /-- The request frame's length is above `requestCap`. -/
  | tooLong
  /-- No document is open. -/
  | noDocument
  /-- The document did not open (`LeanPdf.Api.Error`). -/
  | openFailed
  /-- A per-page or per-item call failed (page out of range, bad zoom or rotation, no such
  attachment, core error), or a save, its check or a preview was refused (task 29.7b). -/
  | pageFailed
  /-- The response would exceed `responseCap` (or a field its codec's range). -/
  | responseTooLarge
  deriving DecidableEq, Repr, Inhabited

/-- The wire number of an error kind. -/
def ErrorKind.toNat : ErrorKind → Nat
  | .malformed => 1 | .tooLong => 2 | .noDocument => 3 | .openFailed => 4 | .pageFailed => 5
  | .responseTooLarge => 6

/-- The error kind of a wire number. -/
def ErrorKind.ofNat? : Nat → Option ErrorKind
  | 1 => some .malformed | 2 => some .tooLong | 3 => some .noDocument | 4 => some .openFailed
  | 5 => some .pageFailed | 6 => some .responseTooLarge | _ => none

/-- `ErrorKind`, as its wire number. -/
def errorKind : Codec ErrorKind :=
  partialIso nat ErrorKind.toNat ErrorKind.ofNat? (fun k => by cases k <;> rfl)

/-- **A response** from the worker. -/
inductive Response where
  /-- The open document: page count, opened by the repair path, encrypted. -/
  | docInfo (pages : Nat) (repaired encrypted : Bool)
  /-- A page's label and displayed size in points (CropBox, `/Rotate` applied) and its
  `/Rotate` in quarter turns. Task 29.7a: and the fonts the page needs from outside the file
  (`FontNeeds`), from which the Tk viewer makes the warning of D25 for the page it shows. -/
  | pageInfo (label : String) (width height : Rat) (rotation : Nat) (fonts : FontNeeds)
  /-- A rendered page or window: `4 · width · height` RGBA bytes, rows from the top, and whether
  it is **complete** (tasks 13.4d, 29.6). `false`: its render work allowance
  (`Limits.renderStepFactor`, `renderStepFloor`; a window's own, `Region.windowAllowance`) was
  spent, and the bytes are what was painted until then. That is an answer, not an error: the
  client shows the image with a message saying so and does not ask for it again. -/
  | image (width height : Nat) (rgba : ByteArray) (complete : Bool)
  /-- A page's text in reading order and its glyphs in content order. -/
  | text (text : String) (glyphs : List Glyph)
  /-- The outline in preorder. -/
  | outline (items : List OutlineItem)
  /-- A page's links. -/
  | links (links : List Link)
  /-- The request failed. -/
  | error (kind : ErrorKind) (message : String)
  /-- Answer to `quit`. -/
  | bye
  /-- Task 12.2d: a page's selection index — its cells in reading order, the direction of each
  line and, per cell, whether its glyph is not painted (`App.Select.PageIndex`). -/
  | pageIndex (cells : List Cell) (lineDirs : List Nat) (hidden : List Bool)
  /-- Task 12.2d: a page's links as the viewer reads them. -/
  | viewLinks (links : List ViewLink)
  /-- Task 29.7a: the document facts. -/
  | docFacts (facts : DocFacts)
  /-- Task 29.7a: an attachment's decoded bytes. -/
  | attachment (bytes : ByteArray)
  /-- Task 29.7b: a save's update (the output is the original bytes followed by it; empty: nothing
  to change) and what `strictCheck` needs to check that output. -/
  | saveUpdate (update : ByteArray) (plan : PlanFacts)
  /-- Task 29.7b: the output passed every check; the marks read back from it. -/
  | checked (marks : List App.Marks.Mark)
  /-- Task 29.7b: the preview's update (the preview document is the original bytes followed by it);
  `none`: no saved mark is changed or deleted. -/
  | preview (update : Option ByteArray)
  deriving DecidableEq, Inhabited

/-- The payload of each response tag (tag 0 and tags above 15 are invalid). -/
def ResponseP : Nat → Type
  | 1 => Nat × Bool × Bool
  | 2 => String × Rat × Rat × Nat × FontNeeds
  | 3 => Nat × Nat × ByteArray × Bool
  | 4 => String × List Glyph
  | 5 => List OutlineItem
  | 6 => List Link
  | 7 => ErrorKind × String
  | 8 => Unit
  | 9 => List Cell × List Nat × List Bool
  | 10 => List ViewLink
  | 11 => DocFacts
  | 12 => ByteArray
  | 13 => ByteArray × PlanFacts
  | 14 => List App.Marks.Mark
  | 15 => Option ByteArray
  | _ => Empty

/-- The payload codec of each response tag. -/
def responseCs : (t : Nat) → Codec (ResponseP t)
  | 0 => reject 0
  | 1 => pair nat (pair bool bool)
  | 2 => pair string (pair rat (pair rat (pair nat fontNeeds)))
  | 3 => pair nat (pair nat (pair bytes bool))
  | 4 => pair string (list glyph glyph_ne)
  | 5 => list outlineItem outlineItem_ne
  | 6 => list link link_ne
  | 7 => pair errorKind string
  | 8 => unit
  | 9 => pair (list cell cell_ne) (pair (list nat nat_ne) (list bool bool_ne))
  | 10 => list viewLink viewLink_ne
  | 11 => docFacts
  | 12 => bytes
  | 13 => pair bytes planFacts
  | 14 => list mark mark_ne
  | 15 => option bytes
  | t + 16 => reject (t + 16)

/-- `Response` as a tagged payload. -/
def Response.toSig : Response → (t : Nat) × ResponseP t
  | .docInfo n r e => ⟨1, (n, r, e)⟩
  | .pageInfo l w h r fs => ⟨2, (l, w, h, r, fs)⟩
  | .image w h d c => ⟨3, (w, h, d, c)⟩
  | .text s gs => ⟨4, (s, gs)⟩
  | .outline is => ⟨5, is⟩
  | .links ls => ⟨6, ls⟩
  | .error k m => ⟨7, (k, m)⟩
  | .bye => ⟨8, ()⟩
  | .pageIndex cs ds hs => ⟨9, (cs, ds, hs)⟩
  | .viewLinks ls => ⟨10, ls⟩
  | .docFacts f => ⟨11, f⟩
  | .attachment b => ⟨12, b⟩
  | .saveUpdate u p => ⟨13, (u, p)⟩
  | .checked ms => ⟨14, ms⟩
  | .preview u => ⟨15, u⟩

/-- The inverse of `Response.toSig`. -/
def Response.ofSig : (t : Nat) × ResponseP t → Response
  | ⟨0, e⟩ => e.elim
  | ⟨1, (n, r, e)⟩ => .docInfo n r e
  | ⟨2, (l, w, h, r, fs)⟩ => .pageInfo l w h r fs
  | ⟨3, (w, h, d, c)⟩ => .image w h d c
  | ⟨4, (s, gs)⟩ => .text s gs
  | ⟨5, is⟩ => .outline is
  | ⟨6, ls⟩ => .links ls
  | ⟨7, (k, m)⟩ => .error k m
  | ⟨8, _⟩ => .bye
  | ⟨9, (cs, ds, hs)⟩ => .pageIndex cs ds hs
  | ⟨10, ls⟩ => .viewLinks ls
  | ⟨11, f⟩ => .docFacts f
  | ⟨12, b⟩ => .attachment b
  | ⟨13, (u, p)⟩ => .saveUpdate u p
  | ⟨14, ms⟩ => .checked ms
  | ⟨15, u⟩ => .preview u
  | ⟨_ + 16, e⟩ => e.elim

/-- **The response codec**: one tag byte, then the fields. -/
def response : Codec Response :=
  iso (sigma responseCs) Response.toSig Response.ofSig (fun x => by cases x <;> rfl)

/-! ## The protocol theorems, instantiated -/

/-- **Round trip (requests)**: a request whose numbers are in range (`request.valid`) decodes
from its encoding. -/
theorem request_roundtrip (m : Request) (hv : request.valid m = true) :
    decodeBody request (request.enc m) = .ok m :=
  decodeBody_rt request m hv

/-- **Round trip of the region request** (task 16.11, tag 12): a `renderRegion` request whose
numbers are in range decodes from its encoding (`request_roundtrip` at the new tag). The request
says nothing about completeness; its answer does: `region_answer_roundtrip`. -/
theorem renderRegion_roundtrip (page : Nat) (zoom : Rat) (rotation : Nat)
    (oc : Option Doc.OptionalContent.State) (x y w h : Nat)
    (hv : request.valid (.renderRegion page zoom rotation oc x y w h) = true) :
    decodeBody request (request.enc (.renderRegion page zoom rotation oc x y w h)) =
      .ok (.renderRegion page zoom rotation oc x y w h) :=
  request_roundtrip _ hv

/-- **Round trip (responses)**. -/
theorem response_roundtrip (m : Response) (hv : response.valid m = true) :
    decodeBody response (response.enc m) = .ok m :=
  decodeBody_rt response m hv

/-- **Framed round trip (requests)**: a valid request within `requestCap` decodes from its
frame, and the next frame starts right after it. -/
theorem request_frame_roundtrip (l : Limits) (m : Request) (hv : request.valid m = true)
    (hs : (request.enc m).size ≤ requestCap l) :
    decodeFrame request (requestCap l) (encodeFrame request m) 0 =
      .ok m (encodeFrame request m).size :=
  decodeFrame_encodeFrame request hv hs (requestCap_lt l)

/-- **Framed round trip (responses)**. -/
theorem response_frame_roundtrip (l : Limits) (m : Response) (hv : response.valid m = true)
    (hs : (response.enc m).size ≤ responseCap l) :
    decodeFrame response (responseCap l) (encodeFrame response m) 0 =
      .ok m (encodeFrame response m).size :=
  decodeFrame_encodeFrame response hv hs (responseCap_lt l)

/-- **Round trip of an image with its completeness flag** (tasks 13.4d, 29.6): the flag, the size
and the pixels come back as sent, whether the page or tile is complete or drawn partly. -/
theorem image_roundtrip (w h : Nat) (d : ByteArray) (c : Bool)
    (hv : response.valid (.image w h d c) = true) :
    decodeBody response (response.enc (.image w h d c)) = .ok (.image w h d c) :=
  response_roundtrip _ hv

/-- **Framed round trip of an image with its flag** (task 13.4d), within the response cap. -/
theorem image_frame_roundtrip (l : Limits) (w h : Nat) (d : ByteArray) (c : Bool)
    (hv : response.valid (.image w h d c) = true)
    (hs : (response.enc (.image w h d c)).size ≤ responseCap l) :
    decodeFrame response (responseCap l) (encodeFrame response (.image w h d c)) 0 =
      .ok (.image w h d c) (encodeFrame response (.image w h d c)).size :=
  response_frame_roundtrip l _ hv hs

/-- A number below `2^(7k)` takes at most `k` LEB128 bytes (`k > 0`). -/
theorem encNat_size_le : ∀ (k n : Nat), n < 2 ^ (7 * (k + 1)) → (encNat n).size ≤ k + 1
  | 0, n, hn => by
    rw [encNat, ite_eq_left (by simpa using hn)]
    exact Nat.le_refl 1
  | k + 1, n, hn => by
    rw [encNat]
    split
    · show 1 ≤ k + 1 + 1
      omega
    · have hn' : n / 128 < 2 ^ (7 * (k + 1)) := by
        rw [show 7 * (k + 1 + 1) = 7 * (k + 1) + 7 by omega, Nat.pow_add] at hn
        exact (Nat.div_lt_iff_lt_mul (by decide)).mpr hn
      have ih := encNat_size_le k (n / 128) hn'
      have h1 : (⟨#[(n % 128 + 128).toUInt8]⟩ : ByteArray).size = 1 := rfl
      rw [ByteArray.size_append, h1]
      omega

/-- The sides of a window of 1 to `maxRegionPixels` pixels are at most `maxRegionPixels`. -/
private theorem region_sides {w h : Nat} (hw : 0 < w) (hh : 0 < h)
    (hp : w * h ≤ maxRegionPixels) : w ≤ maxRegionPixels ∧ h ≤ maxRegionPixels :=
  ⟨Nat.le_trans (Nat.le_mul_of_pos_right w hh) hp, Nat.le_trans (Nat.le_mul_of_pos_left h hw) hp⟩

/-- **The whole answer to a region request fits the response cap** (task 29.6): tag, size, pixels
and completeness flag of an image of 1 to `maxRegionPixels` pixels, for every `Limits`. The fields
beside the pixels take at most 14 bytes of the 1 MiB `region_le_responseCap` leaves. -/
theorem region_answer_size (l : Limits) {w h : Nat} {d : ByteArray} (c : Bool) (hw : 0 < w)
    (hh : 0 < h) (hp : w * h ≤ maxRegionPixels) (hd : d.size = 4 * (w * h)) :
    (response.enc (.image w h d c)).size ≤ 4 * (w * h) + 14 ∧
      (response.enc (.image w h d c)).size ≤ responseCap l := by
  obtain ⟨h1, h2⟩ := region_sides hw hh hp
  have hcap := region_le_responseCap l hp
  simp only [maxRegionPixels] at hp h1 h2
  have e1 := encNat_size_le 3 w (by omega)
  have e2 := encNat_size_le 3 h (by omega)
  have e3 := encNat_size_le 3 d.size (by omega)
  have e : (response.enc (.image w h d c)).size =
      1 + ((encNat w).size + ((encNat h).size + (((encNat d.size).size + d.size) + 1))) := by
    show (_ ++ (_ ++ (_ ++ ((_ ++ d) ++ _))) : ByteArray).size = _
    simp only [ByteArray.size_append]
    rfl
  have : 1 <<< 20 = 1048576 := rfl
  omega

/-- **Every answer to a region request crosses the pipe as sent** (task 29.6): an image of 1 to
`maxRegionPixels` pixels with its `4 · w · h` bytes, complete or stopped by its render work
allowance, needs no other premise (its numbers are in range, its frame within `responseCap`). -/
theorem region_answer_roundtrip (l : Limits) {w h : Nat} {d : ByteArray} (c : Bool) (hw : 0 < w)
    (hh : 0 < h) (hp : w * h ≤ maxRegionPixels) (hd : d.size = 4 * (w * h)) :
    decodeFrame response (responseCap l) (encodeFrame response (.image w h d c)) 0 =
      .ok (.image w h d c) (encodeFrame response (.image w h d c)).size := by
  refine image_frame_roundtrip l w h d c ?_ (region_answer_size l c hw hh hp hd).2
  obtain ⟨h1, h2⟩ := region_sides hw hh hp
  simp only [maxRegionPixels] at hp h1 h2
  have hb : (2 : Nat) ^ (7 * maxNatBytes) = 1393796574908163946345982392040522594123776 := by decide
  show (decide (3 < 256) && (decide (w < _) && (decide (h < _) && (decide (d.size < _) && true)))) = true
  rw [hb]
  simp only [Bool.and_eq_true, decide_eq_true_eq]
  refine ⟨by decide, ?_, ?_, ?_, trivial⟩
  · omega
  · omega
  · rw [hd]; omega

/-- **Framing (requests)**: a stream of encoded requests decodes back to the list. -/
theorem request_stream (l : Limits) (ms : List Request)
    (hv : ∀ m ∈ ms, request.valid m = true ∧ (request.enc m).size ≤ requestCap l) :
    decodeStream request (requestCap l) (encodeFrames request ms) = .ok ms :=
  decodeStream_encodeFrames request (requestCap_lt l) ms hv

/-- **Framing (responses)**. -/
theorem response_stream (l : Limits) (ms : List Response)
    (hv : ∀ m ∈ ms, response.valid m = true ∧ (response.enc m).size ≤ responseCap l) :
    decodeStream response (responseCap l) (encodeFrames response ms) = .ok ms :=
  decodeStream_encodeFrames response (responseCap_lt l) ms hv

/-- **No early message (requests)**: a strict prefix of a request frame is `incomplete`, never
a decoded message. -/
theorem request_prefix (l : Limits) (m : Request) (hs : (request.enc m).size ≤ requestCap l)
    {k : Nat} (hk : k < (encodeFrame request m).size) :
    decodeFrame request (requestCap l) ((encodeFrame request m).extract 0 k) 0 = .incomplete :=
  decodeFrame_prefix request hs (requestCap_lt l) hk

/-- **No early message (responses)**. -/
theorem response_prefix (l : Limits) (m : Response) (hs : (response.enc m).size ≤ responseCap l)
    {k : Nat} (hk : k < (encodeFrame response m).size) :
    decodeFrame response (responseCap l) ((encodeFrame response m).extract 0 k) 0 = .incomplete :=
  decodeFrame_prefix response hs (responseCap_lt l) hk

/-- **Bounded**: a decoded frame is never longer than the cap plus the header. -/
theorem frame_bounded {α : Type} (c : Codec α) {cap : Nat} {bs : ByteArray} {p q : Nat} {m : α}
    (h : decodeFrame c cap bs p = .ok m q) : q - p ≤ 4 + cap := by
  have := (decodeFrame_next_le c h).1; omega

/-! ## Helpers for the shells -/

/-- The frame of a response the worker sends: `r` itself when it is valid and within
`responseCap l`, else a `responseTooLarge` error (which always fits). -/
def frameResponse (l : Limits) (r : Response) : ByteArray :=
  let body := response.enc r
  if response.valid r && decide (body.size ≤ responseCap l) then header body.size ++ body
  else encodeFrame response (.error .responseTooLarge
    (if response.valid r then
      s!"response of {body.size} bytes exceeds the cap of {responseCap l} bytes"
    else "the answer holds a number too large for the worker protocol"))

/-- The frame of a request; `none` when it is not valid or above `requestCap l`. -/
def frameRequest (l : Limits) (r : Request) : Option ByteArray :=
  let body := request.enc r
  if request.valid r && decide (body.size ≤ requestCap l) then some (header body.size ++ body)
  else none

/-! ### Task 29.7a: document facts and attachments -/

/-- A valid number takes at most `maxNatBytes` = 20 bytes. -/
theorem nat_size_le (n : Nat) (hv : nat.valid n = true) : (nat.enc n).size ≤ 20 := by
  simp only [nat] at hv ⊢
  exact encNat_size_le 19 n (of_decide_eq_true hv)

/-- **Size cap of the `/Annots` count** (task 13.59): a valid page's count adds at most 20 bytes
to its facts (`maxNatBytes`), so the 30,000-page tree's answer grows by at most 600,000 bytes,
far below `responseCap`. -/
theorem pageFacts_annots_size_le (p : PageFacts) (hv : pageFacts.valid p = true) :
    (pageFacts.enc p).size ≤
      (box.enc p.crop).size + (nat.enc p.rotation).size + (string.enc p.label).size + 20 := by
  have hn : nat.valid p.annots = true := by
    rw [pageFacts_valid] at hv
    simp only [Bool.and_eq_true] at hv
    exact hv.2
  have := nat_size_le _ hn
  rw [pageFacts_size]
  omega

/-- Every request cap leaves room for 64 bytes. -/
theorem requestCap_ge (l : Limits) : 64 ≤ requestCap l := by
  unfold requestCap frameMax; omega

/-- The `docFacts` request is valid and one byte long. -/
theorem docFacts_request_valid : request.valid .docFacts = true ∧ (request.enc .docFacts).size = 1 :=
  ⟨rfl, rfl⟩

/-- An `attachment i` request (`i < 2^140`) is valid and at most 21 bytes long. -/
theorem attachment_request_valid (i : Nat) (hi : i < 2 ^ 140) :
    request.valid (.attachment i) = true ∧ (request.enc (.attachment i)).size ≤ 21 := by
  have hv : nat.valid i = true := by simp [nat, maxNatBytes, hi]
  have hs := nat_size_le i hv
  refine ⟨?_, ?_⟩
  · simp only [request, iso, partialIso, sigma, Request.toSig, requestCs, Bool.and_eq_true,
      decide_eq_true_eq]
    exact ⟨by decide, hv⟩
  · simp only [request, iso, partialIso, sigma, Request.toSig, requestCs, ByteArray.size_append,
      size_single]
    omega

/-- **Round trip of the `docFacts` request**. -/
theorem docFacts_request_roundtrip :
    decodeBody request (request.enc .docFacts) = .ok .docFacts :=
  request_roundtrip _ docFacts_request_valid.1

/-- **Round trip of an `attachment` request**. -/
theorem attachment_request_roundtrip (i : Nat) (hi : i < 2 ^ 140) :
    decodeBody request (request.enc (.attachment i)) = .ok (.attachment i) :=
  request_roundtrip _ (attachment_request_valid i hi).1

/-- **Framed round trip of the facts requests**: both always fit `requestCap`. -/
theorem facts_request_frame_roundtrip (l : Limits) (i : Nat) (hi : i < 2 ^ 140) :
    decodeFrame request (requestCap l) (encodeFrame request .docFacts) 0 =
      .ok .docFacts (encodeFrame request .docFacts).size ∧
    decodeFrame request (requestCap l) (encodeFrame request (.attachment i)) 0 =
      .ok (.attachment i) (encodeFrame request (.attachment i)).size := by
  have h64 := requestCap_ge l
  have ha := attachment_request_valid i hi
  exact ⟨request_frame_roundtrip l _ docFacts_request_valid.1
      (by rw [docFacts_request_valid.2]; omega),
    request_frame_roundtrip l _ ha.1 (by omega)⟩

/-- **Framing of the facts requests**: a stream of them decodes back to the list. -/
theorem facts_request_stream (l : Limits) (i : Nat) (hi : i < 2 ^ 140) :
    decodeStream request (requestCap l) (encodeFrames request [.docFacts, .attachment i]) =
      .ok [.docFacts, .attachment i] := by
  have h64 := requestCap_ge l
  have ha := attachment_request_valid i hi
  apply request_stream
  intro m hm
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hm
  rcases hm with rfl | rfl
  · exact ⟨docFacts_request_valid.1, by rw [docFacts_request_valid.2]; omega⟩
  · exact ⟨ha.1, by omega⟩

/-- **Round trip of the document facts**: a valid answer (numbers in range)
decodes to exactly the facts sent, every field. -/
theorem docFacts_roundtrip (f : DocFacts) (hv : response.valid (.docFacts f) = true) :
    decodeBody response (response.enc (.docFacts f)) = .ok (.docFacts f) :=
  response_roundtrip _ hv

/-- **Framed round trip of the document facts**, within the response cap. -/
theorem docFacts_frame_roundtrip (l : Limits) (f : DocFacts)
    (hv : response.valid (.docFacts f) = true)
    (hs : (response.enc (.docFacts f)).size ≤ responseCap l) :
    decodeFrame response (responseCap l) (encodeFrame response (.docFacts f)) 0 =
      .ok (.docFacts f) (encodeFrame response (.docFacts f)).size :=
  response_frame_roundtrip l _ hv hs

/-- **No early facts**: a strict prefix of a `docFacts` frame is incomplete. -/
theorem docFacts_prefix (l : Limits) (f : DocFacts)
    (hs : (response.enc (.docFacts f)).size ≤ responseCap l) {k : Nat}
    (hk : k < (encodeFrame response (.docFacts f)).size) :
    decodeFrame response (responseCap l) ((encodeFrame response (.docFacts f)).extract 0 k) 0 =
      .incomplete :=
  response_prefix l _ hs hk

/-- **The answer and nothing else**: what `frameResponse` sends for a valid
response within the cap is its frame (facts above the cap become a `responseTooLarge` error,
never a truncated answer). -/
theorem frameResponse_fits (l : Limits) (r : Response) (hv : response.valid r = true)
    (hs : (response.enc r).size ≤ responseCap l) :
    frameResponse l r = encodeFrame response r := by
  simp [frameResponse, hv, hs, encodeFrame]

/-- The size of an `attachment` answer: the tag, the length, the bytes. -/
theorem attachment_size (b : ByteArray) :
    (response.enc (.attachment b)).size = 1 + (encNat b.size).size + b.size := by
  simp only [response, iso, partialIso, sigma, Response.toSig, responseCs, bytes,
    ByteArray.size_append, size_single]
  omega

/-- **Attachments fit**: bytes within the attachments cap
(`Limits.maxDecodedStreamBytes`, which `Attachments.decode` never exceeds:
`Attachments.decode_size_le`) make a valid answer within `responseCap`, whenever the cap leaves
21 bytes beyond the attachments cap (`default_attachments_fit`). -/
theorem attachment_fits (l : Limits) (b : ByteArray) (hb : b.size ≤ l.maxDecodedStreamBytes)
    (hl : l.maxDecodedStreamBytes + 21 ≤ responseCap l) :
    response.valid (.attachment b) = true ∧ (response.enc (.attachment b)).size ≤ responseCap l := by
  have h32 := responseCap_lt l
  have hv : nat.valid b.size = true := by
    have h1 : b.size < 2 ^ 32 := by omega
    show decide (b.size < 2 ^ (7 * maxNatBytes)) = true
    exact decide_eq_true (Nat.lt_of_lt_of_le h1
      (Nat.pow_le_pow_right (by decide) (by decide : 32 ≤ 7 * maxNatBytes)))
  have hs := nat_size_le _ hv
  simp only [nat] at hs
  refine ⟨?_, ?_⟩
  · simp only [response, iso, partialIso, sigma, Response.toSig, responseCs, bytes,
      Bool.and_eq_true, decide_eq_true_eq]
    exact ⟨by decide, hv⟩
  · rw [attachment_size]; omega

/-- The default limits leave room for the largest attachment in a response. -/
theorem default_attachments_fit :
    Limits.default.maxDecodedStreamBytes + 21 ≤ responseCap Limits.default := by
  decide

/-- **Round trip of an attachment's bytes**. -/
theorem attachment_roundtrip (b : ByteArray) (hv : response.valid (.attachment b) = true) :
    decodeBody response (response.enc (.attachment b)) = .ok (.attachment b) :=
  response_roundtrip _ hv

/-- **Framed round trip of an attachment within the attachments cap**: no
premise on the encoding beyond `attachment_fits`'s. -/
theorem attachment_frame_roundtrip (l : Limits) (b : ByteArray)
    (hb : b.size ≤ l.maxDecodedStreamBytes) (hl : l.maxDecodedStreamBytes + 21 ≤ responseCap l) :
    decodeFrame response (responseCap l) (encodeFrame response (.attachment b)) 0 =
      .ok (.attachment b) (encodeFrame response (.attachment b)).size :=
  have h := attachment_fits l b hb hl
  response_frame_roundtrip l _ h.1 h.2

/-- **No early attachment**: a strict prefix of an attachment frame within the
attachments cap is incomplete. -/
theorem attachment_prefix (l : Limits) (b : ByteArray) (hb : b.size ≤ l.maxDecodedStreamBytes)
    (hl : l.maxDecodedStreamBytes + 21 ≤ responseCap l) {k : Nat}
    (hk : k < (encodeFrame response (.attachment b)).size) :
    decodeFrame response (responseCap l) ((encodeFrame response (.attachment b)).extract 0 k) 0 =
      .incomplete :=
  response_prefix l _ (attachment_fits l b hb hl).2 hk

/-- **Framing (responses)**: a stream of the facts answer and attachments decodes back to the
list (an instance of `response_stream`). -/
theorem facts_stream (l : Limits) (f : DocFacts) (bs : List ByteArray)
    (hv : response.valid (.docFacts f) = true)
    (hs : (response.enc (.docFacts f)).size ≤ responseCap l)
    (hb : ∀ b ∈ bs, b.size ≤ l.maxDecodedStreamBytes)
    (hl : l.maxDecodedStreamBytes + 21 ≤ responseCap l) :
    decodeStream response (responseCap l)
      (encodeFrames response (.docFacts f :: bs.map .attachment)) =
      .ok (.docFacts f :: bs.map .attachment) := by
  apply response_stream
  intro m hm
  simp only [List.mem_cons, List.mem_map] at hm
  rcases hm with rfl | ⟨b, hbm, rfl⟩
  · exact ⟨hv, hs⟩
  · exact attachment_fits l b (hb b hbm) hl

/-- **A request within the cap is sent as it is** (task 29.7a): `frameRequest` of a valid
request within `requestCap` is its frame (else `none`: the client sends nothing). -/
theorem frameRequest_fits (l : Limits) (r : Request) (hv : request.valid r = true)
    (hs : (request.enc r).size ≤ requestCap l) :
    frameRequest l r = some (encodeFrame request r) := by
  simp [frameRequest, hv, hs, encodeFrame]

/-! ### Task 29.7b: save, strict check and preview -/

/-- **When a request is not sent**: exactly when it holds a number out of range or is longer than
`requestCap`. -/
theorem frameRequest_none_iff (l : Limits) (r : Request) :
    frameRequest l r = none ↔ request.valid r = false ∨ requestCap l < (request.enc r).size := by
  simp only [frameRequest]
  cases request.valid r <;> simp

/-- **Why a request was not sent**, as a sentence for the user, for a request that `frameRequest`
refuses (`ClientError.notEncodable`). It encodes the request again, so ask only after a refusal. -/
def Request.refusalText (l : Limits) (r : Request) : String :=
  if request.valid r then
    s!"the document and its marks need {(request.enc r).size} bytes, more than the \
      {requestCap l} the document worker accepts in one message"
  else "a mark holds a number too large for the document worker"

/-- **Round trip of a `saveBuild` request**: the store, the date and the IV seed come back. -/
theorem saveBuild_request_roundtrip (s : StoreFacts) (d : String) (v : ByteArray)
    (hv : request.valid (.saveBuild s d v) = true) :
    decodeBody request (request.enc (.saveBuild s d v)) = .ok (.saveBuild s d v) :=
  request_roundtrip _ hv

/-- **Round trip of a `strictCheck` request**. -/
theorem strictCheck_request_roundtrip (b : ByteArray) (s : StoreFacts) (p : PlanFacts)
    (hv : request.valid (.strictCheck b s p) = true) :
    decodeBody request (request.enc (.strictCheck b s p)) = .ok (.strictCheck b s p) :=
  request_roundtrip _ hv

/-- **Round trip of a `preview` request**. -/
theorem preview_request_roundtrip (s : StoreFacts) (d : String)
    (hv : request.valid (.preview s d) = true) :
    decodeBody request (request.enc (.preview s d)) = .ok (.preview s d) :=
  request_roundtrip _ hv

/-- The size of a `saveBuild` request: the tag, the store, the date, the seed with its length. -/
theorem saveBuild_size (s : StoreFacts) (d : String) (v : ByteArray) :
    (request.enc (.saveBuild s d v)).size =
      1 + (storeFacts.enc s).size + (string.enc d).size + (encNat v.size).size + v.size := by
  simp only [request, iso, partialIso, sigma, Request.toSig, requestCs, pair, bytes,
    ByteArray.size_append, size_single]
  omega

/-- The size of a `strictCheck` request: the tag, the output with its length, the store, the
plan. -/
theorem strictCheck_size (b : ByteArray) (s : StoreFacts) (p : PlanFacts) :
    (request.enc (.strictCheck b s p)).size =
      1 + (encNat b.size).size + b.size + (storeFacts.enc s).size + (planFacts.enc p).size := by
  show ((⟨#[16]⟩ : ByteArray) ++ ((encNat b.size ++ b) ++ (storeFacts.enc s ++ planFacts.enc p))).size = _
  simp only [ByteArray.size_append, size_single]
  omega

/-- A byte string shorter than `2^32` has a valid length, which takes at most 5 bytes. -/
theorem bytes_len (b : ByteArray) (h : b.size < 2 ^ 32) :
    nat.valid b.size = true ∧ (encNat b.size).size ≤ 5 := by
  refine ⟨?_, encNat_size_le 4 b.size (Nat.lt_of_lt_of_le h (by decide))⟩
  show decide (b.size < 2 ^ (7 * maxNatBytes)) = true
  exact decide_eq_true (Nat.lt_of_lt_of_le h
    (Nat.pow_le_pow_right (by decide) (by decide : 32 ≤ 7 * maxNatBytes)))

/-- **When a save's marks fit one request**: a valid store with a date and a seed within
`requestCap`, 6 bytes left for the tag and the seed's length, is sent as it is. -/
theorem saveBuild_fits (l : Limits) (s : StoreFacts) (d : String) (v : ByteArray)
    (hs : storeFacts.valid s = true) (hd : string.valid d = true)
    (h : (storeFacts.enc s).size + (string.enc d).size + v.size + 6 ≤ requestCap l) :
    frameRequest l (.saveBuild s d v) = some (encodeFrame request (.saveBuild s d v)) := by
  have hv := bytes_len v (by have := requestCap_lt l; omega)
  refine frameRequest_fits l _ ?_ (by rw [saveBuild_size]; omega)
  show (decide (15 < 256) && (storeFacts.valid s && (string.valid d && nat.valid v.size))) = true
  simp [hs, hd, hv.1]

/-- **When the strict check fits one request**: an output, a valid store and a valid plan within
`requestCap` together, 6 bytes left for the tag and the output's length, are sent as they are. -/
theorem strictCheck_fits (l : Limits) (b : ByteArray) (s : StoreFacts) (p : PlanFacts)
    (hs : storeFacts.valid s = true) (hp : planFacts.valid p = true)
    (h : b.size + (storeFacts.enc s).size + (planFacts.enc p).size + 6 ≤ requestCap l) :
    frameRequest l (.strictCheck b s p) = some (encodeFrame request (.strictCheck b s p)) := by
  have hv := bytes_len b (by have := requestCap_lt l; omega)
  refine frameRequest_fits l _ ?_ (by rw [strictCheck_size]; omega)
  show (decide (16 < 256) && (nat.valid b.size && (storeFacts.valid s && planFacts.valid p))) = true
  simp [hs, hp, hv.1]

/-- **Framed round trip of a `saveBuild` request**, within `requestCap`. -/
theorem saveBuild_request_frame_roundtrip (l : Limits) (s : StoreFacts) (d : String)
    (v : ByteArray) (hv : request.valid (.saveBuild s d v) = true)
    (hs : (request.enc (.saveBuild s d v)).size ≤ requestCap l) :
    decodeFrame request (requestCap l) (encodeFrame request (.saveBuild s d v)) 0 =
      .ok (.saveBuild s d v) (encodeFrame request (.saveBuild s d v)).size :=
  request_frame_roundtrip l _ hv hs

/-- **Framed round trip of a `strictCheck` request**, within `requestCap`. -/
theorem strictCheck_request_frame_roundtrip (l : Limits) (b : ByteArray) (s : StoreFacts)
    (p : PlanFacts) (hv : request.valid (.strictCheck b s p) = true)
    (hs : (request.enc (.strictCheck b s p)).size ≤ requestCap l) :
    decodeFrame request (requestCap l) (encodeFrame request (.strictCheck b s p)) 0 =
      .ok (.strictCheck b s p) (encodeFrame request (.strictCheck b s p)).size :=
  request_frame_roundtrip l _ hv hs

/-- **Framed round trip of a `preview` request**, within `requestCap`. -/
theorem preview_request_frame_roundtrip (l : Limits) (s : StoreFacts) (d : String)
    (hv : request.valid (.preview s d) = true)
    (hs : (request.enc (.preview s d)).size ≤ requestCap l) :
    decodeFrame request (requestCap l) (encodeFrame request (.preview s d)) 0 =
      .ok (.preview s d) (encodeFrame request (.preview s d)).size :=
  request_frame_roundtrip l _ hv hs

/-- **No early `saveBuild`**: a strict prefix of its frame is incomplete. -/
theorem saveBuild_request_prefix (l : Limits) (s : StoreFacts) (d : String) (v : ByteArray)
    (hs : (request.enc (.saveBuild s d v)).size ≤ requestCap l) {k : Nat}
    (hk : k < (encodeFrame request (.saveBuild s d v)).size) :
    decodeFrame request (requestCap l) ((encodeFrame request (.saveBuild s d v)).extract 0 k) 0 =
      .incomplete :=
  request_prefix l _ hs hk

/-- **No early `strictCheck`**: a strict prefix of its frame is incomplete, so a cut output is
never checked in place of the whole one. -/
theorem strictCheck_request_prefix (l : Limits) (b : ByteArray) (s : StoreFacts) (p : PlanFacts)
    (hs : (request.enc (.strictCheck b s p)).size ≤ requestCap l) {k : Nat}
    (hk : k < (encodeFrame request (.strictCheck b s p)).size) :
    decodeFrame request (requestCap l) ((encodeFrame request (.strictCheck b s p)).extract 0 k) 0 =
      .incomplete :=
  request_prefix l _ hs hk

/-- **No early `preview` request**: a strict prefix of its frame is incomplete. -/
theorem preview_request_prefix (l : Limits) (s : StoreFacts) (d : String)
    (hs : (request.enc (.preview s d)).size ≤ requestCap l) {k : Nat}
    (hk : k < (encodeFrame request (.preview s d)).size) :
    decodeFrame request (requestCap l) ((encodeFrame request (.preview s d)).extract 0 k) 0 =
      .incomplete :=
  request_prefix l _ hs hk

/-- **Framing of the save requests**: the three one after the other decode back to the list. -/
theorem save_request_stream (l : Limits) (s : StoreFacts) (d : String) (v b : ByteArray)
    (p : PlanFacts)
    (hv : ∀ m ∈ [Request.saveBuild s d v, .strictCheck b s p, .preview s d],
      request.valid m = true ∧ (request.enc m).size ≤ requestCap l) :
    decodeStream request (requestCap l)
      (encodeFrames request [.saveBuild s d v, .strictCheck b s p, .preview s d]) =
      .ok [.saveBuild s d v, .strictCheck b s p, .preview s d] :=
  request_stream l _ hv

/-- **Round trip of a save's update** and its plan. -/
theorem saveUpdate_roundtrip (u : ByteArray) (p : PlanFacts)
    (hv : response.valid (.saveUpdate u p) = true) :
    decodeBody response (response.enc (.saveUpdate u p)) = .ok (.saveUpdate u p) :=
  response_roundtrip _ hv

/-- **Round trip of the marks a check read back**. -/
theorem checked_roundtrip (ms : List App.Marks.Mark) (hv : response.valid (.checked ms) = true) :
    decodeBody response (response.enc (.checked ms)) = .ok (.checked ms) :=
  response_roundtrip _ hv

/-- **Round trip of a preview's update**, present or not. -/
theorem preview_roundtrip (u : Option ByteArray) (hv : response.valid (.preview u) = true) :
    decodeBody response (response.enc (.preview u)) = .ok (.preview u) :=
  response_roundtrip _ hv

/-- **Updates fit**: an update of at most `Limits.maxInputBytes` bytes with a valid plan makes a
valid answer within `responseCap` whenever the plan fits what the cap leaves beyond them, 6 bytes
kept for the tag and the length (`default_saveUpdate_room`: just under 1 MiB by default). A larger
answer is not cut: `frameResponse` sends the error `responseTooLarge` with a sentence. -/
theorem saveUpdate_fits (l : Limits) (u : ByteArray) (p : PlanFacts)
    (hu : u.size ≤ l.maxInputBytes) (hp : planFacts.valid p = true)
    (hl : l.maxInputBytes + (planFacts.enc p).size + 6 ≤ responseCap l) :
    response.valid (.saveUpdate u p) = true ∧
      (response.enc (.saveUpdate u p)).size ≤ responseCap l := by
  have hv := bytes_len u (by have := responseCap_lt l; omega)
  constructor
  · show (decide (13 < 256) && (nat.valid u.size && planFacts.valid p)) = true
    simp [hp, hv.1]
  · show ((⟨#[13]⟩ : ByteArray) ++ ((encNat u.size ++ u) ++ planFacts.enc p)).size ≤ _
    simp only [ByteArray.size_append, size_single]
    omega

/-- The default limits leave 1 MiB for the plan beside an update of the largest size. -/
theorem default_saveUpdate_room :
    Limits.default.maxInputBytes + ((1 <<< 20) - 6) + 6 ≤ responseCap Limits.default := by
  decide

/-- **Previews fit**: no update, or one of at most `Limits.maxInputBytes` bytes, makes a valid
answer within `responseCap` whenever the cap leaves 7 bytes beyond them (true of the defaults,
`default_saveUpdate_room`). -/
theorem preview_fits (l : Limits) (u : Option ByteArray)
    (hu : ∀ b ∈ u, b.size ≤ l.maxInputBytes) (hl : l.maxInputBytes + 7 ≤ responseCap l) :
    response.valid (.preview u) = true ∧ (response.enc (.preview u)).size ≤ responseCap l := by
  cases u with
  | none =>
    refine ⟨rfl, ?_⟩
    have : (response.enc (.preview none)).size = 2 := rfl
    omega
  | some b =>
    have hb := hu b rfl
    have hv := bytes_len b (by have := responseCap_lt l; omega)
    constructor
    · show (decide (15 < 256) && (decide (1 < 256) && nat.valid b.size)) = true
      simp [hv.1]
    · show ((⟨#[15]⟩ : ByteArray) ++ (⟨#[1]⟩ ++ (encNat b.size ++ b))).size ≤ _
      simp only [ByteArray.size_append, size_single]
      omega

/-- **Framed round trip of a save's update**, within `responseCap`. -/
theorem saveUpdate_frame_roundtrip (l : Limits) (u : ByteArray) (p : PlanFacts)
    (hv : response.valid (.saveUpdate u p) = true)
    (hs : (response.enc (.saveUpdate u p)).size ≤ responseCap l) :
    decodeFrame response (responseCap l) (encodeFrame response (.saveUpdate u p)) 0 =
      .ok (.saveUpdate u p) (encodeFrame response (.saveUpdate u p)).size :=
  response_frame_roundtrip l _ hv hs

/-- **Framed round trip of the marks a check read back**, within `responseCap`. -/
theorem checked_frame_roundtrip (l : Limits) (ms : List App.Marks.Mark)
    (hv : response.valid (.checked ms) = true)
    (hs : (response.enc (.checked ms)).size ≤ responseCap l) :
    decodeFrame response (responseCap l) (encodeFrame response (.checked ms)) 0 =
      .ok (.checked ms) (encodeFrame response (.checked ms)).size :=
  response_frame_roundtrip l _ hv hs

/-- **Framed round trip of a preview's update**, within `responseCap`. -/
theorem preview_frame_roundtrip (l : Limits) (u : Option ByteArray)
    (hv : response.valid (.preview u) = true)
    (hs : (response.enc (.preview u)).size ≤ responseCap l) :
    decodeFrame response (responseCap l) (encodeFrame response (.preview u)) 0 =
      .ok (.preview u) (encodeFrame response (.preview u)).size :=
  response_frame_roundtrip l _ hv hs

/-- **No early update**: a strict prefix of a `saveUpdate` frame is incomplete, so a cut update is
never written. -/
theorem saveUpdate_prefix (l : Limits) (u : ByteArray) (p : PlanFacts)
    (hs : (response.enc (.saveUpdate u p)).size ≤ responseCap l) {k : Nat}
    (hk : k < (encodeFrame response (.saveUpdate u p)).size) :
    decodeFrame response (responseCap l) ((encodeFrame response (.saveUpdate u p)).extract 0 k) 0 =
      .incomplete :=
  response_prefix l _ hs hk

/-- **No early check result**: a strict prefix of a `checked` frame is incomplete. -/
theorem checked_prefix (l : Limits) (ms : List App.Marks.Mark)
    (hs : (response.enc (.checked ms)).size ≤ responseCap l) {k : Nat}
    (hk : k < (encodeFrame response (.checked ms)).size) :
    decodeFrame response (responseCap l) ((encodeFrame response (.checked ms)).extract 0 k) 0 =
      .incomplete :=
  response_prefix l _ hs hk

/-- **No early preview**: a strict prefix of a `preview` frame is incomplete. -/
theorem preview_prefix (l : Limits) (u : Option ByteArray)
    (hs : (response.enc (.preview u)).size ≤ responseCap l) {k : Nat}
    (hk : k < (encodeFrame response (.preview u)).size) :
    decodeFrame response (responseCap l) ((encodeFrame response (.preview u)).extract 0 k) 0 =
      .incomplete :=
  response_prefix l _ hs hk

/-- **Framing of the save answers**: an update, a check result and a preview one after the other
decode back to the list. -/
theorem save_stream (l : Limits) (u : ByteArray) (p : PlanFacts) (ms : List App.Marks.Mark)
    (v : Option ByteArray)
    (hv : ∀ m ∈ [Response.saveUpdate u p, .checked ms, .preview v],
      response.valid m = true ∧ (response.enc m).size ≤ responseCap l) :
    decodeStream response (responseCap l)
      (encodeFrames response [.saveUpdate u p, .checked ms, .preview v]) =
      .ok [.saveUpdate u p, .checked ms, .preview v] :=
  response_stream l _ hv

/-! ## Checks -/

/-- The error of a decode result, if any. -/
private def errOf {α : Type} : Except DecodeError α → Option DecodeError
  | .error e => some e
  | .ok _ => none

/-- `true` iff a stream decodes to exactly `ms`. -/
private def streamIs {α : Type} [DecidableEq α] (r : Except DecodeError (List α)) (ms : List α) : Bool :=
  match r with
  | .ok xs => xs == ms
  | .error _ => false

/-- Decode a whole frame buffer as one message. -/
private def roundTrip {α : Type} (c : Codec α) (cap : Nat) (m : α) : Option α :=
  match decodeFrame c cap (encodeFrame c m) 0 with
  | .ok m' _ => some m'
  | _ => none

private def sampleGlyph : Glyph :=
  { text := "fi", origin := ⟨-3/7, 1000000⟩, box := ⟨0, -1/5, 12, 8⟩, fontSize := 10, dir := 1,
    visible := false, item := 3, seq := 70000 }

private def sampleResponses : List Response :=
  [.docInfo 12 true false, .pageInfo "iv" (612) (792/7) 3 ⟨[.helvetica, .zapfDingbats], true⟩, .image 2 1 ⟨#[1, 2, 3, 4, 5, 6, 7, 8]⟩ true,
   .image 1 1 ⟨#[9, 8, 7, 6]⟩ false,
   .text "Hello\nworld" [sampleGlyph, { sampleGlyph with text := "é", visible := true }],
   .outline [⟨"Intro", 0, .page 0 .fit, some (-3)⟩,
     ⟨"Sec", 1, .page 4 (.xyz (some ⟨-125, 1⟩) none (some ⟨15, 1⟩)), none⟩,
     ⟨"Odd", 2, .danglingDest (.unknown [70, 111, 111]), some 0⟩],
   .links [⟨⟨1, 2, 3, 4⟩, .uri "https://example.org"⟩, ⟨⟨0, 0, 0, 0⟩, .action "Launch"⟩,
     ⟨⟨5, 5, 6, 6⟩, .unresolved "chap1"⟩, ⟨⟨1, 1, 2, 2⟩, .none⟩],
   .error .malformed "bad", .bye,
   .pageIndex [⟨"H", "", ⟨100, 698, 107, 708⟩, 0⟩, ⟨"i", " ", ⟨1/3, -2, 5, 7/2⟩, 1⟩] [0, 1]
     [false, true],
   .viewLinks [⟨⟨1, 2, 3, 4⟩, .goto 3 (some (-1/2)) none⟩, ⟨⟨0, 0, 1, 1⟩, .uri "https://a.b/%20"⟩,
     ⟨⟨0, 0, 1, 1⟩, .badPage⟩, ⟨⟨0, 0, 1, 1⟩, .unresolved "x"⟩, ⟨⟨0, 0, 1, 1⟩, .other "Launch"⟩,
     ⟨⟨0, 0, 1, 1⟩, .none⟩]]

private def sampleRequests : List Request :=
  [.openDoc ⟨#[37, 80, 68, 70]⟩ false, .info, .pageInfo 0, .render 2 (3/2) 1 none,
   .render 0 1 0 (some { known := [(5, 0), (6, 0)], off := [(6, 0)] }), .text 0 true,
   .outline, .links 300, .quit, .pageIndex 4 none, .pageIndex 0 (some { known := [(1, 2)] }),
   .viewLinks 7, .openDocUser ⟨#[37, 80, 68, 70]⟩ ⟨#[65]⟩,
   .renderRegion 0 8 0 none 512 1024 512 512,
   .renderRegion 3 (15 / 2) 3 (some { known := [(5, 0), (6, 0)], off := [(6, 0)] }) 0 0 1 1048576,
   .docFacts, .attachment 1023]

#guard sampleRequests.all fun m => roundTrip request (requestCap {}) m == some m
#guard sampleResponses.all fun m => roundTrip response (responseCap {}) m == some m
-- A stream of frames decodes back to the list.
#guard streamIs (decodeStream request (requestCap {}) (encodeFrames request sampleRequests)) sampleRequests
#guard streamIs (decodeStream response (responseCap {}) (encodeFrames response sampleResponses)) sampleResponses
-- Tasks 13.4d, 29.6: the completeness flag survives a round trip and is part of the message.
#guard roundTrip response (responseCap {}) (.image 1 1 ⟨#[9, 8, 7, 6]⟩ false) ==
  some (.image 1 1 ⟨#[9, 8, 7, 6]⟩ false)
#guard roundTrip response (responseCap {}) (.image 1 1 ⟨#[9, 8, 7, 6]⟩ false) !=
  some (.image 1 1 ⟨#[9, 8, 7, 6]⟩ true)
-- Every strict prefix of a frame is incomplete.
#guard let f := encodeFrame response (sampleResponses[4]?.getD .bye)
  (List.range f.size).all fun k => match decodeFrame response (responseCap {}) (f.extract 0 k) 0 with
    | .incomplete => true
    | _ => false
-- The byte codec carries all lengths. The strict open checks the password policy.
#guard [0, 1, 32, 33].all fun n =>
  let m := Request.openDocUser ⟨#[37, 80, 68, 70]⟩ ⟨Array.replicate n 65⟩
  let cap := requestCap { maxInputBytes := 4 }
  let f := encodeFrame request m
  roundTrip request cap m == some m &&
    (List.range f.size).all fun k => match decodeFrame request cap (f.extract 0 k) 0 with
      | .incomplete => true
      | _ => false
#guard (request.enc (.openDoc ⟨#[37]⟩ true)).toList == [1, 1, 37, 1]
#guard (request.enc (.openDocUser ⟨#[37]⟩ ⟨#[65]⟩)).toList == [11, 1, 37, 1, 65]
-- Malformed payloads are errors: tag 0, unknown tag 18 (17 is `preview` since task 29.7b), truncated field, trailing byte, bad UTF-8, zero denominator, an over-long number, a
-- list count above the bytes left.
#guard errOf (decodeBody request ⟨#[0]⟩) == some (.badTag 1 0)
#guard errOf (decodeBody request ⟨#[18]⟩) == some (.badTag 1 18)
#guard errOf (decodeBody response ⟨#[16]⟩) == some (.badTag 1 16)
#guard errOf (decodeBody request ⟨#[11, 1, 37, 2, 65]⟩) == some (.truncated 4)
-- Task 16.11: a region request cut after its fields' start is truncated.
#guard errOf (decodeBody request ⟨#[12, 0, 2, 1, 0]⟩) == some (.truncated 5)
#guard errOf (decodeBody request ⟨#[3]⟩) == some (.truncated 1)
#guard errOf (decodeBody request ⟨#[2, 0]⟩) == some (.trailing 1)
#guard errOf (decodeBody request ⟨#[1, 5, 1, 2]⟩) == some (.truncated 2)
#guard errOf (decodeBody response ⟨#[7, 1, 2, 0xC3, 0x28]⟩) == some (.badValue 2)
#guard errOf (decodeBody request ⟨#[4, 0, 2, 0]⟩) == some (.badValue 2)
#guard errOf (decodeBody request (⟨#[3]⟩ ++ ⟨(List.replicate 25 (0x80 : UInt8)).toArray⟩)) == some (.badValue 21)
#guard errOf (decodeBody response ⟨#[6, 100, 1]⟩) == some (.badValue 1)
#guard errOf (decodeBody request ⟨#[1, 0, 2]⟩) == some (.badValue 2)
-- An over-long frame header is an error, not a wait for more bytes.
#guard match decodeFrame request 10 (header 11 ++ ⟨#[2]⟩) 0 with
  | .error (.tooLong 11 10) => true
  | _ => false
-- Task 29.7a: document facts and attachments.
private def sampleOrder : List Doc.OptionalContent.Order :=
  [.node (some [72]) [.group (5, 0), .node none [], .node none [.group (6, 0)]], .group (5, 0)]

private def sampleStore : App.Marks.Store :=
  { marks := #[⟨2, 0, .yellow, .note "n" (.point ⟨5, 6⟩)⟩,
      ⟨5, 0, .pink, .note "q" (.quads [⟨0, 0, 1, 1⟩] none)⟩,
      ⟨6, 0, .pink, .note "dragged" (.quads [⟨0, 0, 1, 1⟩] (some ⟨-1 / 3, 40⟩))⟩,
      ⟨4, 0, .blue, .freeText "t" ⟨7, 8⟩ 12 (0, 0, 255)⟩]
    nextId := 7, saved := [2, 5], base := [⟨2, 0, .green, .note "old" (.point ⟨5, 6⟩)⟩]
    savedRects := (({} : App.Marks.Icons).insert 5 ⟨1, 2, 3, 4⟩).insert 2 ⟨5, 6, 19, 20⟩ }

private def sampleFacts : DocFacts :=
  { repaired := true, encrypted := false
    pages := [⟨⟨0, 0, 612, 792⟩, 0, "i", 4090⟩, ⟨⟨-10, 5 / 2, 300, 400⟩, 3, "A-2 ü", 0⟩]
    openSettings :=
      { layout := some .twoPageRight, mode := some .useOC,
        dest := some ⟨some [65], .ref 4 0, some 1, .xyz (some ⟨15, 1⟩) none none⟩,
        prefs := { hideToolbar := true, direction := .r2l, nonFullScreen := .useThumbs },
        title := some [0xFE, 0xFF, 0, 65],
        issues := [.badValue "PageMode", .actionIgnored [74, 83], .destUnresolved [],
          .destNotInDocument, .titleTooLong] }
    layers := some ⟨[⟨(5, 0), [76], true⟩, ⟨(6, 0), [], false⟩], [68], .unchanged, [(5, 0)], [],
      flatten sampleOrder, [[(5, 0), (6, 0)]], [(6, 0)]⟩
    attachments :=
      { entries := [{ name := "a.txt", fileName := "a.txt", size := some 3, stream := some (7, 0) },
          { name := "x", fileName := "x", page := some 2, problem := some .notEmbedded }],
        icons := [⟨0, Doc.Rect.ofCorners ⟨1, 0⟩ ⟨25, 1⟩ ⟨-3, 0⟩ ⟨4, 0⟩, 0⟩], warnings := 2,
        truncated := true }
    protection := { methods := some (.rc4, .aesv2), sig := .certified 2 }
    saved := [⟨none, ⟨1, 0, .green, .highlight [⟨1, 2, 3, 4⟩]⟩, some (9, 0), some (10, 0), "c",
        some 2, some ⟨7 / 2, 9⟩, "D:20261204", 1, 1, true⟩,
      ⟨some ⟨5, 6, 19, 20⟩, ⟨3, 1, .red, .ink [[⟨0, 0⟩, ⟨1 / 3, 2⟩], []] 2 50 (1, 2, 3)⟩, none,
        none, "", none, none, "", 1, 0, false⟩]
    store := .ofStore sampleStore }

#guard roundTrip response (responseCap {}) (.docFacts sampleFacts) == some (.docFacts sampleFacts)
#guard roundTrip response (responseCap {}) (.docFacts { sampleFacts with layers := none }) ==
  some (.docFacts { sampleFacts with layers := none })
#guard roundTrip response (responseCap {}) (.attachment ⟨#[0, 1, 255]⟩) ==
  some (.attachment ⟨#[0, 1, 255]⟩)
-- A store comes back with its dragged icon and the saved notes' `/Rect`s.
#guard (StoreFacts.ofStore sampleStore).toStore.savedRects.toList ==
  [(2, ⟨5, 6, 19, 20⟩), (5, ⟨1, 2, 3, 4⟩)] &&
  (StoreFacts.ofStore sampleStore).toStore.marks == sampleStore.marks
-- Task 13.59: the `/Annots` count travels with each page (any count below 2^140); the others on
-- a page are the count minus our scanned entries and their popups (page 0: one highlight with a
-- popup), never below 0, and 0 off the document.
#guard let f := { sampleFacts with pages := [⟨⟨0, 0, 1, 1⟩, 1, "", 2 ^ 100⟩] }
  roundTrip response (responseCap {}) (.docFacts f) == some (.docFacts f)
#guard sampleFacts.oursOn 0 == 2 && sampleFacts.oursOn 1 == 1 && sampleFacts.oursOn 2 == 0
#guard sampleFacts.othersOn 0 == 4088 && sampleFacts.othersOn 1 == 0 && sampleFacts.othersOn 2 == 0
-- Task 29.11a: a popup counts as ours when its highlight has a comment, and as often as it is listed.
#guard
  let f (comment : String) (popupListed : Nat) : DocFacts :=
    let saved := sampleFacts.saved.map fun e => { e with comment, popupListed }
    { sampleFacts with saved }
  (f "c" 0).othersOn 0 == 4089 && (f "" 1).othersOn 0 == 4089 && (f "c" 2).othersOn 0 == 4087
-- A facts answer cut before the last page's count is refused.
#guard let b := response.enc (.docFacts { sampleFacts with pages := [⟨⟨0, 0, 1, 1⟩, 1, "x", 3⟩] })
  (decodeBody response (b.extract 0 (b.size - 1))).toOption.isNone
-- `/Order` comes back from its flattened form (also checked by `unflatten_flatten`).
#guard flatten (unflatten (flatten sampleOrder)) == flatten sampleOrder
#guard flatten sampleOrder ==
  [.node none 2, .node (some [72]) 3, .group (5, 0), .node none 0, .node none 1, .group (6, 0),
   .group (5, 0)]
-- A malformed flattened form gives no entries (a count above the items, items left over).
#guard (unflatten [.node none 2, .group (1, 0)]).length == 0
#guard (unflatten [.node none 0, .group (1, 0)]).length == 0
#guard (unflatten [.group (1, 0)]).length == 0
-- A list above `maxOrderItems` is refused before the client rebuilds the tree.
#guard orderItems.valid (List.replicate maxOrderItems (.group (1, 0))) &&
  !orderItems.valid (List.replicate (maxOrderItems + 1) (.group (1, 0))) &&
  errOf (decodeBody orderItems ((list orderItem orderItem_ne).enc
    (List.replicate (maxOrderItems + 1) (.group (1, 0))))) == some (.badValue 0)
-- Numbers from the text of a PDF: 255 digits fit, a scale of 254 too.
#guard rat.valid (1 / (10 ^ 254 : Nat)) && rat.valid (-(10 ^ 255 : Nat)) &&
  decimal.valid ⟨-(10 ^ 255 : Nat), 254⟩ && !rat.valid ((1 <<< 1792 : Nat) : Rat)
#guard let q : Rat := 1 / (10 ^ 254 : Nat)
  (decodeBody rat (rat.enc q)).toOption == some q
-- Task 13.59: a decimal scale above `maxDecimalScale` is refused before any power is computed
-- (a rectangle's corner with scale 2^30 used to abort the process in `Doc.numLe`).
#guard errOf (decodeBody rect ((pair (pair wideInt nat) (pair decimal (pair decimal decimal))).enc
  ((1, 2 ^ 30), ⟨0, 0⟩, ⟨1, 0⟩, ⟨1, 0⟩))) == some (.badValue 0)
#guard !decimal.valid ⟨1, maxDecimalScale + 1⟩ && decimal.valid ⟨1, maxDecimalScale⟩
#guard (decodeBody decimal (decimal.enc ⟨-7, maxDecimalScale⟩)).toOption == some ⟨-7, maxDecimalScale⟩
-- A rectangle with its corners out of order is refused; a tag beyond the last is refused.
#guard errOf (decodeBody rect ((pair decimal (pair decimal (pair decimal decimal))).enc
  (⟨2, 0⟩, ⟨0, 0⟩, ⟨1, 0⟩, ⟨1, 0⟩))) == some (.badValue 0)
#guard errOf (decodeBody request ⟨#[14]⟩) == some (.truncated 1)
#guard errOf (decodeBody request ⟨#[13, 0]⟩) == some (.trailing 1)
-- Every strict prefix of a facts frame is incomplete; the facts stream decodes back.
#guard let f := encodeFrame response (.docFacts sampleFacts)
  (List.range f.size).all fun k => match decodeFrame response (responseCap {}) (f.extract 0 k) 0 with
    | .incomplete => true
    | _ => false
#guard streamIs (decodeStream response (responseCap {})
  (encodeFrames response [.docFacts sampleFacts, .attachment ⟨#[7]⟩, .attachment .empty]))
  [.docFacts sampleFacts, .attachment ⟨#[7]⟩, .attachment .empty]
-- A facts answer above the cap is replaced by a `responseTooLarge` error.
#guard match decodeFrame response (responseCap {}) (frameResponse { maxPageSide := 0 }
    (.docFacts { sampleFacts with pages := [⟨⟨0, 0, 612, 792⟩, 0, "".pushn 'p' (6 <<< 20), 7⟩] })) 0 with
  | .ok (.error .responseTooLarge _) _ => true
  | _ => false
-- So is one with a number the protocol cannot carry, with a sentence that says so.
#guard match decodeFrame response (responseCap {}) (frameResponse {}
    (.docFacts { sampleFacts with pages := [⟨⟨0, 0, (1 <<< 1792 : Nat), 1⟩, 0, "", 0⟩] })) 0 with
  | .ok (.error .responseTooLarge m) _ => m == "the answer holds a number too large for the worker protocol"
  | _ => false
-- Task 29.7b: save, strict check and preview.
private def samplePlan : PlanFacts :=
  { written := [2, 5, 300000], gone := [9], rects := [(2, ⟨5, 6, 19, 20⟩), (5, ⟨-1 / 3, 2, 3, 4⟩)],
    pages := [(3, 0), (70000, 2)] }

private def sampleSaveRequests : List Request :=
  [.saveBuild (.ofStore sampleStore) "D:20261224120000Z" ⟨#[0, 1, 255]⟩, .saveBuild {} "" .empty,
   .strictCheck ⟨#[37, 80, 68, 70]⟩ (.ofStore sampleStore) samplePlan, .strictCheck .empty {} {},
   .preview (.ofStore sampleStore) "D:20261224120000Z", .preview {} ""]

private def sampleSaveResponses : List Response :=
  [.saveUpdate ⟨#[10, 37, 37]⟩ samplePlan, .saveUpdate .empty {}, .checked sampleStore.marks.toList,
   .checked [], .preview none, .preview (some ⟨#[1, 2, 3]⟩), .preview (some .empty)]

#guard sampleSaveRequests.all fun m => roundTrip request (requestCap {}) m == some m
#guard sampleSaveResponses.all fun m => roundTrip response (responseCap {}) m == some m
#guard streamIs (decodeStream request (requestCap {}) (encodeFrames request sampleSaveRequests))
  sampleSaveRequests
#guard streamIs (decodeStream response (responseCap {}) (encodeFrames response sampleSaveResponses))
  sampleSaveResponses
-- Every strict prefix is incomplete.
#guard sampleSaveRequests.all fun m =>
  let f := encodeFrame request m
  (List.range f.size).all fun k => match decodeFrame request (requestCap {}) (f.extract 0 k) 0 with
    | .incomplete => true
    | _ => false
-- No preview is another message than an empty one; a plan's page list and rectangles travel.
#guard roundTrip response (responseCap {}) (.preview none) != some (.preview (some .empty))
#guard roundTrip response (responseCap {}) (.saveUpdate .empty samplePlan) !=
  some (.saveUpdate .empty { samplePlan with pages := [(70000, 2), (3, 0)] })
-- A mark count above the bytes left, a cut seed, a trailing byte, an option tag 2 are refused.
#guard errOf (decodeBody request ⟨#[15, 100]⟩) == some (.badValue 1)
#guard errOf (decodeBody request ((request.enc (.saveBuild {} "" ⟨#[1, 2]⟩)).extract 0 9)) ==
  some (.truncated 8)
#guard errOf (decodeBody request ((request.enc (.preview {} "")).push 0)) == some (.trailing 7)
#guard errOf (decodeBody response ⟨#[15, 2]⟩) == some (.badTag 2 2)
-- Near the input cap: an output of exactly the cap goes out with an empty store and plan; with marks
-- beyond the 64 bytes it is not sent, and there is a sentence for the user.
#guard let l : Limits := { maxInputBytes := 1000 }
  let out := ByteArray.mk (Array.replicate 1000 65)
  (frameRequest l (.strictCheck out {} {})).isSome &&
    (frameRequest l (.strictCheck out (.ofStore sampleStore) samplePlan)).isNone &&
    (Request.refusalText l (.strictCheck out (.ofStore sampleStore) samplePlan)).startsWith
      "the document and its marks need 1"
#guard Request.refusalText {} (.preview { nextId := 1 <<< 1792 } "") ==
  "a mark holds a number too large for the document worker"
-- Startup arguments: the default limits and a changed one round-trip through `--limits=`;
-- flags parse back; unknown flags and bad values are refused.
#guard (limitsOfHex? (limitsHex {})).map (·.maxPageSide) == some 16384
#guard (limitsOfHex? (limitsHex { maxPageSide := 77, maxOCDepth := 3 })).map
  (fun l => (l.maxPageSide, l.maxOCDepth, l.maxInputBytes)) == some (77, 3, 1 <<< 30)
#guard (limitsOfHex? "zz").isNone && (limitsOfHex? "0").isNone && (limitsOfHex? "").isNone
private def sampleStart : StartConfig :=
  { noSubst := true, home := some "/Users/a b", fontDirs := ["/x", "/y=z"], stallMs := 5,
    limits := { maxPageSide := 9 } }

#guard match StartConfig.ofArgs sampleStart.toArgs.toList with
  | .ok c => c.noSubst && c.home == some "/Users/a b" && c.fontDirs == ["/x", "/y=z"] &&
      c.stallMs == 5 && c.limits.maxPageSide == 9
  | .error _ => false
#guard match StartConfig.ofArgs [] with
  | .ok c => !c.noSubst && c.home.isNone && c.fontDirs.isEmpty && c.stallMs == 0
  | .error _ => false
#guard (match StartConfig.ofArgs ["--evil"] with | .error _ => true | .ok _ => false)
#guard (match StartConfig.ofArgs ["--limits=abc"] with | .error _ => true | .ok _ => false)
-- Out-of-range numbers are not valid (so the worker never sends them).
#guard !request.valid (.pageInfo (2 ^ 140)) && request.valid (.pageInfo (2 ^ 140 - 1))
#guard (frameRequest {} (.pageInfo (2 ^ 140))).isNone
-- Task 16.11: a 512² tile and a 2²⁰-pixel window are requests; an empty or a larger window is
-- not; a full region answer frames within the cap, also under a small side cap.
#guard (Request.region? 0 8 0 none 0 0 512 512).isSome &&
  (Request.region? 0 8 0 none 0 0 1024 1024).isSome &&
  (Request.region? 0 8 0 none 0 0 1025 1024).isNone && (Request.region? 0 8 0 none 0 0 0 5).isNone
#guard (response.enc (.image 1024 1024 (ByteArray.mk (Array.replicate (4 * 1048576) 255)) false)).size ≤
  responseCap { maxPageSide := 100 }

end LeanPdf.Shell.Worker.Protocol
