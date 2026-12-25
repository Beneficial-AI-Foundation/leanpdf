import Tests.Fuzz.Common
import LeanPdf.Core.Raster.Region

/-!
# Fuzz target `images`: the image decoders behind a page (Plan.md §3, §7; task 29.22)

Every case is a PDF file with one page that draws one image, coded with `/DCTDecode`,
`/CCITTFaxDecode`, `/JPXDecode` or `/JBIG2Decode`, so a decoder is reached as a document reaches it:
through the image dictionary (`/ColorSpace`, `/Decode`, `/DecodeParms`, `/JBIG2Globals`, `/SMask`,
`/Mask`, `/ImageMask`), sometimes under `/FlateDecode`, as an XObject or (not JBIG2, which PDF forbids
there) as an inline image, at a random place, size and rotation.

| entry | call | property |
|---|---|---|
| `page` | `Api.openBytes`, `Api.renderPagePartial`, twice | the two renders have the same bytes, `4 · w · h` of them |
| `tile` | `Region.prepareDocPage`, the whole page and every tile of it | a complete page equals its tiles byte for byte (suite `region-render`); a refused image stops the page; the page was charged at least what its image's decoder took |
| `decoder` | the decoder alone on the same data, with the whole allowance, then with less | the units reported are at most those given; the samples have the size of the image; with fewer units it gives the same samples or an error |

Data: the JPEG files of `SRC/TEST/images`, the image streams of the seed PDFs (their byte filters
undone), and generated streams of each format (`genJpeg`, `genFax`, `genJpx`, `genJbig2`). Half of the
cases are changed, most of these by structure (`mutateParts`): the data is cut into its marker segments,
tile-parts or segments, and a part is dropped, repeated, moved, cut short or taken from another image, or
a number in its head (a length, a count, a size, a reference) is set to a boundary value.

With `--long`, `recipes` grow one structure `10^3 .. 9·10^6` times.

Budget: a page may spend `lim.maxImageWork` units (2²⁶, about 0.7 s) on its image whatever the file's
size, which the fixed part covers; the rest is linear in the size of the file and of the image it
declares (`Case.work`: the file, and a byte for each four declared pixels, at most `lim.maxImagePixels`).
The fixed part gives the heaviest call found four times its time, as the budgets of `Tests.Adversarial`
do: `jbig2-refine` with 700,000 bytes takes 2,960 ms in `decoder`, which decodes several times (M5 Max,
alone). At 5 s that was 2.4 times, and CI went over it on `5fa954c`: 9,547 ms with four targets side by
side, on a machine whose reference computation gave no more than 1.5 times (`Main.machineFactor`).
A decoder that does work nobody charged leaves the budget; one that keeps what nobody counts passes the
memory ceiling.
-/

namespace LeanPdf.Fuzz.Images

open LeanPdf LeanPdf.Fuzz LeanPdf.Core LeanPdf.Core.Raster

/-- Limits of the target: small enough that a hostile image spends its whole allowance in under a
second. -/
def lim : Limits :=
  { maxImagePixels := 1 <<< 22, maxDecodedStreamBytes := 16 <<< 20, maxDecodedTotalBytes := 256 <<< 20
    maxImageWork := 1 <<< 26 }

/-! ## Bytes -/

/-- `v` in `n` bytes, most significant first (modulo `256 ^ n`). -/
def be (n v : Nat) : ByteArray :=
  ⟨((List.range n).reverse.map fun i => (v >>> (8 * i)).toUInt8).toArray⟩

/-- Bytes from numbers. -/
def bs (l : List Nat) : ByteArray := ⟨(l.map Nat.toUInt8).toArray⟩

/-- Concatenation. -/
def cat (l : List ByteArray) : ByteArray := l.foldl (· ++ ·) .empty

/-- The byte at `i`, zero past the end. -/
def at_ (b : ByteArray) (i : Nat) : Nat := (b[i]?.getD 0).toNat

/-- The big-endian number of `n` bytes at `i`. -/
def num (b : ByteArray) (i n : Nat) : Nat := (List.range n).foldl (fun a k => a * 256 + at_ b (i + k)) 0

/-- A string of `0` and `1` as bytes, padded with zeros. -/
def bits (s : String) : ByteArray := Id.run do
  let mut out := ByteArray.empty
  let mut acc := 0
  let mut n := 0
  for c in s.toList do
    acc := 2 * acc + (if c == '1' then 1 else 0)
    n := n + 1
    if n == 8 then
      out := out.push acc.toUInt8
      acc := 0
      n := 0
  return if n == 0 then out else out.push (acc <<< (8 - n)).toUInt8

/-- `v` in `n` binary digits. -/
def bin (n v : Nat) : String :=
  String.ofList ((List.range n).reverse.map fun i => if v.testBit i then '1' else '0')

/-! ## An image and its page -/

/-- The four codecs. -/
inductive Codec where
  /-- `/DCTDecode`. -/
  | dct
  /-- `/CCITTFaxDecode`. -/
  | ccitt
  /-- `/JPXDecode`. -/
  | jpx
  /-- `/JBIG2Decode`. -/
  | jbig2
  deriving BEq, Repr, Inhabited

/-- The filter's name. -/
def Codec.filter : Codec → String
  | .dct => "DCTDecode"
  | .ccitt => "CCITTFaxDecode"
  | .jpx => "JPXDecode"
  | .jbig2 => "JBIG2Decode"

/-- An image as its dictionary declares it. -/
structure Img where
  /-- The codec. -/
  codec : Codec
  /-- `/Width`. -/
  w : Nat
  /-- `/Height`. -/
  h : Nat
  /-- Colour components: 1, 3 or 4. -/
  nc : Nat := 1
  /-- Coded data. -/
  data : ByteArray
  /-- The segments of `/JBIG2Globals`. -/
  globals : Option ByteArray := none
  /-- `/DecodeParms` of a fax. -/
  fax : Quarantine.CCITT.Params := {}
  /-- How it was made. -/
  desc : String
  deriving Inhabited

/-- `/DecodeParms` of the codec. -/
def Img.parms (i : Img) : String :=
  match i.codec with
  | .ccitt => s!"<< /K {i.fax.k} /Columns {i.fax.columns} /EndOfLine {i.fax.endOfLine} \
      /EncodedByteAlign {i.fax.byteAlign} /EndOfBlock {i.fax.endOfBlock} /BlackIs1 {i.fax.blackIs1} >>"
  | .jbig2 => if i.globals.isSome then "<< /JBIG2Globals 6 0 R >>" else "null"
  | _ => "null"

/-- The bits of a sample. -/
def Img.bpc (i : Img) : Nat := if i.codec == .ccitt || i.codec == .jbig2 then 1 else 8

/-- A stream object. -/
def streamObj (dict : String) (data : ByteArray) : ByteArray :=
  s!"<< {dict} /Length {data.size} >>\nstream\n".toUTF8 ++ data ++ "\nendstream".toUTF8

/-- A PDF file with the objects `1 ..`, a table of their offsets and `/Root 1 0 R`. -/
def pdfOf (objs : List ByteArray) : ByteArray := Id.run do
  let mut out := "%PDF-1.7\n".toUTF8
  let mut offs : List Nat := []
  for (o, i) in objs.zipIdx do
    offs := out.size :: offs
    out := out ++ s!"{i + 1} 0 obj\n".toUTF8 ++ o ++ "\nendobj\n".toUTF8
  let start := out.size
  let pad := fun (n : Nat) => let s := toString n; String.ofList (List.replicate (10 - s.length) '0') ++ s
  let rows := offs.reverse.map fun o => s!"{pad o} 00000 n \n"
  return out ++ (s!"xref\n0 {objs.length + 1}\n0000000000 65535 f \n" ++ String.join rows ++
    s!"trailer\n<< /Size {objs.length + 1} /Root 1 0 R >>\nstartxref\n{start}\n%%EOF\n").toUTF8

/-- One page of random size that draws the image `i` (dictionary entries, masks, place and rotation
random). -/
def pageOf (g : Rng) (i : Img) : ByteArray × String × Rng := Id.run do
  let mut g := g
  let mut inl := false
  let mut flate := false
  let mut extra := ""
  let mut mask := false
  let (r, g1) := g.oneIn 5; g := g1; inl := r && i.codec != .jbig2 && i.data.size < 65536
  let (r, g1) := g.oneIn 4; g := g1; flate := r && !inl
  let (cs, g1) := g.below 8; g := g1
  let bit := i.bpc == 1
  -- Colour: the space of the components, an indexed one, a stencil, now and then a wrong one.
  if cs == 0 && bit then
    mask := true
    extra := "/ImageMask true"
  else if cs == 1 && i.nc == 1 then
    extra := s!"/ColorSpace [/Indexed /DeviceRGB {if bit then 1 else 255} <FF0000 0000FF 00FF00>]"
  else if cs == 2 then extra := "/ColorSpace /DeviceCMYK"
  else if cs == 3 && i.codec == .jpx then extra := ""
  else extra := s!"/ColorSpace /Device{if i.nc == 1 then "Gray" else if i.nc == 3 then "RGB" else "CMYK"}"
  let (d, g1) := g.below 8; g := g1
  if d == 0 then extra := extra ++ " /Decode [1 0]"
  if d == 1 then extra := extra ++ " /Decode [0.25 0.5 1 0 0 1]"
  let (it, g1) := g.oneIn 4; g := g1
  if it then extra := extra ++ " /Interpolate true"
  let (m, g1) := g.below 8; g := g1
  let masks := !inl && !mask
  if masks && m == 0 then extra := extra ++ " /SMask 7 0 R"
  if masks && m == 1 then extra := extra ++ " /Mask 7 0 R"
  if m == 2 then extra := extra ++ " /Mask [0 1]"
  if m == 3 && i.codec == .jpx then extra := extra ++ " /SMaskInData 1"
  if !(i.codec == .jpx) then extra := extra ++ s!" /BitsPerComponent {i.bpc}"
  let filter := if flate then
      s!"/Filter [/FlateDecode /{i.codec.filter}] /DecodeParms [null {i.parms}]"
    else s!"/Filter /{i.codec.filter}" ++ (if i.parms == "null" then "" else s!" /DecodeParms {i.parms}")
  let dict := s!"/Width {i.w} /Height {i.h} {extra} {filter}"
  -- The page and the place of the image on it.
  let (pw, g1) := g.pick #[60, 150, 240] 150; g := g1
  let (ph, g1) := g.pick #[70, 130, 200] 130; g := g1
  let (pl, g1) := g.below 6; g := g1
  let cm := match pl with
    | 0 => "3 0 0 2 10.5 20.25 cm"
    | 1 => s!"{pw / 2} 20 -30 {ph / 2} 40.5 10 cm"
    | 2 => s!"-{pw} 0 0 -{ph} {pw} {ph} cm"
    | 3 => s!"{4 * pw} 0 0 {4 * ph} -{pw} -{ph} cm"
    | _ => s!"{pw} 0 0 {ph} 0 0 cm"
  let (rot, g1) := g.pick #[0, 0, 0, 90, 180, 270] 0; g := g1
  let body := if inl then "BI ".toUTF8 ++ dict.toUTF8 ++ " ID ".toUTF8 ++ i.data ++ "\nEI".toUTF8
    else "/Im Do".toUTF8
  let content := "0 0 1 rg 0 0 25 25 re f q ".toUTF8 ++ cm.toUTF8 ++ " ".toUTF8 ++ body ++ " Q".toUTF8
  let data := if flate then Filter.Deflate.zlibStored i.data else i.data
  -- The mask is a small fax or raw image, drawn over the whole image.
  let (mk, g1) := g.bytes 8; g := g1
  let maskDict := "/Type /XObject /Subtype /Image /Width 8 /Height 8 " ++ (if m == 0 then
      "/ColorSpace /DeviceGray /BitsPerComponent 1" else "/ImageMask true /BitsPerComponent 1")
  let objs := [
    "<< /Type /Catalog /Pages 2 0 R >>".toUTF8,
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>".toUTF8,
    s!"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {pw} {ph}] /Rotate {rot} /Contents 4 0 R \
      /Resources << /XObject << /Im 5 0 R >> >> >>".toUTF8,
    streamObj "" content,
    if inl then "null".toUTF8 else streamObj s!"/Type /XObject /Subtype /Image {dict}" data,
    streamObj "" (i.globals.getD .empty),
    streamObj maskDict mk]
  return (pdfOf objs, s!"{i.codec.filter} {i.w}x{i.h} {i.desc}{if inl then ", inline" else ""}", g)

/-! ## Cutting data into its parts -/

/-- Cut `b` before each position of `cuts` (increasing). -/
def cutAt (b : ByteArray) (cuts : List Nat) : Array ByteArray := Id.run do
  let mut out := #[]
  let mut last := 0
  for c in cuts do
    if last < c && c < b.size then
      out := out.push (b.extract last c)
      last := c
  return out.push (b.extract last b.size)

/-- Positions of the markers `FF xx` of `b` for which `p xx` holds, at most 4,096. -/
def markers (b : ByteArray) (p : UInt8 → Bool) : List Nat := Id.run do
  let mut out := []
  let mut n := 0
  for i in [0:b.size - 1] do
    if b[i]? == some 0xFF && (b[i + 1]?).any p && n < 4096 then
      out := i :: out
      n := n + 1
  return out.reverse

/-- Offsets of the segments of an embedded JBIG2 stream (T.88 7.2), at most 4,096. -/
def jbig2Cuts (b : ByteArray) : List Nat := Id.run do
  let mut out := []
  let mut p := 0
  for _ in [0:4096] do
    if b.size < p + 11 then break
    out := p :: out
    let number := num b p 4
    let short := at_ b (p + 5) / 32
    let (count, head) := if short == 7 then
        let n := num b (p + 5) 4 % 2 ^ 29
        (n, 9 + (n + 8) / 8)
      else (short, 6)
    let width := if number ≤ 256 then 1 else if number ≤ 65536 then 2 else 4
    let q := p + head + count * width + (if at_ b (p + 4) / 64 % 2 == 1 then 4 else 1)
    p := q + 4 + num b q 4
  return out.reverse

/-- The parts of an image's data: marker segments, tile-parts, segments, or 16 bytes of a fax. -/
def partsOf (c : Codec) (b : ByteArray) : Array ByteArray :=
  match c with
  | .dct => cutAt b (markers b fun m => m != 0 && m != 0xFF && !(0xD0 ≤ m && m ≤ 0xD7))
  | .jpx => cutAt b (markers b fun m => m == 0x4F || (0x51 ≤ m && m ≤ 0x64) || (0x90 ≤ m && m ≤ 0x93) || m == 0xD9)
  | .jbig2 => cutAt b (jbig2Cuts b)
  | .ccitt => cutAt b ((List.range (min 4096 (b.size / 16 + 1))).map (· * 16))

/-- Put the `n`-byte number `v` at `i` (nothing past the end). -/
def putNum (b : ByteArray) (i n v : Nat) : ByteArray :=
  if b.size < i + n then b else b.extract 0 i ++ be n v ++ b.extract (i + n) b.size

/-- Boundary values for a field. -/
def boundaries : Array Nat :=
  #[0, 1, 2, 3, 7, 8, 15, 16, 31, 32, 63, 64, 127, 128, 254, 255, 256, 4095, 4096, 32767, 32768, 65535, 65536,
    2 ^ 24, 2 ^ 31 - 1, 2 ^ 31, 2 ^ 32 - 2, 2 ^ 32 - 1]

/-- Change a number of one, two or four bytes in the first 48 bytes of `b`: a boundary value, the size
of the part, or the old value plus or minus one, doubled or halved. -/
def setField (g : Rng) (b : ByteArray) : ByteArray × Rng :=
  let (n, g) := g.pick #[1, 1, 2, 4] 1
  let (i, g) := g.below (min 48 b.size)
  let (how, g) := g.below 8
  let old := num b i n
  let (v, g) := match how with
    | 0 => (old + 1, g)
    | 1 => (old + 256 ^ n - 1, g)
    | 2 => (old * 2, g)
    | 3 => (old / 2, g)
    | 4 => (b.size, g)
    | _ => g.pick boundaries 0
  (putNum b i n v, g)

/-- One change of a list of parts; `other` holds the parts of another image. -/
def changeParts (g : Rng) (ps other : Array ByteArray) : Array ByteArray × String × Rng :=
  let (i, g) := g.below ps.size
  let (j, g) := g.below ps.size
  let p := ps[i]?.getD .empty
  let (op, g) := g.below 12
  match op with
  | 0 => (ps.eraseIdxIfInBounds i, "drop", g)
  | 1 =>
    let (n, g) := g.below 20
    (ps.extract 0 i ++ Array.replicate (n + 1) p ++ ps.extract i ps.size, "repeat", g)
  | 2 => ((ps.setIfInBounds i (ps[j]?.getD .empty)).setIfInBounds j p, "swap", g)
  | 3 =>
    let (n, g) := g.below (p.size + 1)
    (ps.setIfInBounds i (p.extract 0 n), "cut", g)
  | 4 =>
    let (n, g) := g.below (p.size + 1)
    ((ps.extract 0 i).push (p.extract 0 n), "truncate", g)
  | 5 =>
    let (k, g) := g.below other.size
    (ps.extract 0 i ++ #[other[k]?.getD .empty] ++ ps.extract i ps.size, "import", g)
  | 6 =>
    let (q, g) := mutateOnce g p (other[0]?.getD .empty)
    (ps.setIfInBounds i q, "bytes", g)
  | _ =>
    let (q, g) := setField g p
    (ps.setIfInBounds i q, "field", g)

/-- One to four changes by structure of the data (or, one time in four, of the globals) of `i`. -/
def mutateParts (g : Rng) (i other : Img) : Img × Rng := Id.run do
  let (gl, g1) := g.oneIn 4
  let mut g := g1
  let inGlobals := gl && i.globals.isSome
  let mut ps := partsOf i.codec (if inGlobals then i.globals.getD .empty else i.data)
  let os := partsOf i.codec other.data
  let mut desc := i.desc
  let (n, g1) := g.below 4; g := g1
  for _ in [0:n + 1] do
    let (qs, d, g1) := changeParts g ps os
    ps := qs
    g := g1
    desc := desc ++ " " ++ d
  let b := ps.foldl (· ++ ·) .empty
  return (if inGlobals then { i with globals := some b, desc } else { i with data := b, desc }, g)

/-! ## Generated JPEG -/

/-- A marker segment `FF tag`, length, body (JPEG and JPEG 2000). -/
def seg (tag : Nat) (body : ByteArray) : ByteArray := bs [255, tag] ++ be 2 (body.size + 2) ++ body

/-- A Huffman table with the values `vs`, all with codes of `len` bits. -/
def huff (cls id len : Nat) (vs : List Nat) : ByteArray :=
  seg 0xC4 (bs ([16 * cls + id] ++ (List.range 16).map fun k => if k + 1 == len then vs.length else 0) ++ bs vs)

/-- The scan header of the components `cs` with the band `ss .. se` and the bits `ahal`. -/
def sos (cs : List Nat) (ss se ahal : Nat) : ByteArray :=
  seg 0xDA (bs ([cs.length] ++ cs.flatMap (fun c => [c, 0]) ++ [ss, se, ahal]))

/-- The head of a JPEG frame `sof` (0xC0, 0xC1 or 0xC2) of `w` by `h` pixels, one component per sampling
factor of `hv`. The tables give each four-bit code a meaning: sizes, runs, ends of bands. -/
def jpegHead (sof w h : Nat) (hv : List Nat) (interval : Nat) : ByteArray :=
  cat [bs [255, 0xD8], seg 0xDB (bs (0 :: List.replicate 64 3)),
    seg sof (bs [8] ++ be 2 h ++ be 2 w ++ bs ([hv.length] ++
      (hv.zipIdx.flatMap fun (f, k) => [k + 1, f, 0]))),
    huff 0 0 4 [0, 1, 2, 3, 4, 5, 6, 7, 8], huff 1 0 4 [0, 1, 0x11, 2, 0x21, 0xF0, 3, 0x10, 0x20, 0x51, 4, 0x41],
    if interval == 0 then .empty else seg 0xDD (be 2 interval)]

/-- A generated JPEG: a sequential or progressive frame with one to six scans of random data. -/
def genJpeg (g : Rng) (maxLen : Nat) : Img × Rng := Id.run do
  let (sof, g) := g.pick #[0xC0, 0xC1, 0xC2, 0xC2] 0xC0
  let (w, g) := g.pick #[1, 8, 17, 64, 200, 1000, 2048] 64
  let (h, g) := g.pick #[1, 8, 15, 64, 300, 1000, 2048] 64
  let (nc, g) := g.pick #[1, 1, 3, 4] 1
  let (f, g) := g.pick #[0x11, 0x22, 0x21, 0x12, 0x41, 0x44] 0x11
  let (ri, g) := g.pick #[0, 0, 1, 7, 65535] 0
  let hv := (List.range nc).map fun k => if k == 0 then f else 0x11
  let (n, g) := g.below 6
  let mut g := g
  let mut out := jpegHead sof w h hv ri
  for k in [0:n + 1] do
    let (all, g1) := g.oneIn 2
    let (c, g2) := g1.below nc
    let (len, g3) := g2.below (maxLen / 4 + 1)
    let (d, g4) := g3.bytes len
    let (ss, g5) := g4.pick #[1, 1, 6, 63] 1
    let (al, g6) := g5.pick #[0x01, 0x10, 0x21, 0x00] 0
    g := g6
    -- A 0xFF in the data is followed by a zero, or it would be a marker.
    let d := ByteArray.mk (d.data.map fun x => if x == 255 then 254 else x)
    let first := sof == 0xC2 && k == 0
    out := out ++ (if sof != 0xC2 then sos (if all then (List.range nc).map (· + 1) else [c + 1]) 0 63 0
      else if first then sos ((List.range nc).map (· + 1)) 0 0 0 else sos [c + 1] ss 63 al) ++ d
  return ({ codec := .dct, w, h, nc, data := out ++ bs [255, 0xD9], desc := s!"generated {n + 1} scans" }, g)

/-! ## Generated fax -/

/-- Fax parameters. -/
def genFaxParams (g : Rng) (columns : Nat) : Quarantine.CCITT.Params × Rng :=
  let (k, g) := g.pick #[-1, -1, 0, 4] (-1 : Int)
  let (eol, g) := g.oneIn 4
  let (al, g) := g.oneIn 4
  let (eob, g) := g.oneIn 4
  let (b1, g) := g.oneIn 2
  ({ k, columns, endOfLine := eol, byteAlign := al, endOfBlock := !eob, blackIs1 := b1 }, g)

/-- A generated fax: white rows, short codes, or random bits. -/
def genFax (g : Rng) (maxLen : Nat) : Img × Rng :=
  let (w, g) := g.pick #[1, 8, 100, 1728, 2048] 1728
  let (h, g) := g.pick #[1, 16, 500, 2048] 500
  let (fax, g) := genFaxParams g w
  let (n, g) := g.below (maxLen + 1)
  let (kind, g) := g.below 3
  let (data, g) := match kind with
    | 0 => (repeatBytes (bs [255]) n, g)
    | 1 => let (u, g) := g.bytes 5; (repeatBytes u (n / 5), g)
    | _ => g.bytes n
  ({ codec := .ccitt, w, h, data, fax, desc := "generated" }, g)

/-! ## Generated JPEG 2000 -/

/-- The main header of a codestream (T.800 Annex A): `n` components, `levels` decompositions,
code-blocks of `2 ^ (cb + 2)` samples a side, `guard` bits. -/
def j2kHead (w h tile n levels cb wavelet guard layers : Nat) : ByteArray :=
  let bands := 3 * levels + 1
  cat [bs [255, 0x4F],
    seg 0x51 (be 2 0 ++ cat ([w, h, 0, 0, tile, tile, 0, 0].map (be 4)) ++ be 2 n ++
      bs ((List.range n).flatMap fun _ => [7, 1, 1])),
    seg 0x52 (bs [0, 0] ++ be 2 layers ++ bs [0, levels, cb, cb, 0, wavelet]),
    seg 0x5C (bs [guard * 32 + (if wavelet == 0 then 2 else 0)] ++
      cat ((List.range bands).map fun _ => if wavelet == 0 then be 2 0x47FF else bs [0x40]))]

/-- A tile-part. -/
def tilePart (tile part parts : Nat) (body : ByteArray) : ByteArray :=
  seg 0x90 (be 2 tile ++ be 4 (14 + body.size) ++ bs [part, parts]) ++ bs [255, 0x93] ++ body

/-- A generated JPEG 2000 image. A packet is empty, holds one code-block with one pass (`E2 12 34`), or
is random. -/
def genJpx (g : Rng) (maxLen : Nat) : Img × Rng := Id.run do
  let (w, g) := g.pick #[1, 5, 64, 200, 512, 1024] 64
  let (h, g) := g.pick #[1, 7, 64, 130, 512, 1024] 64
  let (nc, g) := g.pick #[1, 1, 3, 4] 1
  let (tile, g) := g.pick #[2048, 2048, 256, 100] 2048
  let (levels, g) := g.below 6
  let (cb, g) := g.pick #[4, 4, 0, 2] 4
  let (wavelet, g) := g.below 2
  let (guard, g) := g.pick #[1, 2, 7] 1
  let (layers, g) := g.pick #[1, 1, 3] 1
  let (parts, g) := g.pick #[1, 1, 2, 5] 1
  let tiles := ((w + tile - 1) / tile) * ((h + tile - 1) / tile)
  let mut g := g
  let mut out := j2kHead w h tile nc levels cb wavelet guard layers
  for t in [0:tiles] do
    let mut body := ByteArray.empty
    let (kind, g1) := g.below 3; g := g1
    if kind == 2 then
      let (n, g1) := g.below (maxLen / tiles + 1)
      let (d, g2) := g1.bytes n
      g := g2
      body := d
    else
      for _ in [0:nc * (levels + 1) * layers] do
        let (e, g1) := g.oneIn 2; g := g1
        body := body ++ (if e || kind == 0 then bs [0] else bs [0xE2, 0x12, 0x34])
    for p in [0:parts] do
      let len := body.size / parts
      out := out ++ tilePart t p parts (body.extract (p * len) (if p + 1 == parts then body.size else (p + 1) * len))
  return ({ codec := .jpx, w, h, nc, data := out ++ bs [255, 0xD9],
            desc := s!"generated {tiles} tiles {levels} levels" }, g)

/-! ## Generated JBIG2 -/

/-- A segment of type `kind` that refers to `refs` and keeps everything (T.88 7.2). -/
def jseg (number kind : Nat) (payload : ByteArray) (refs : List Nat := []) (page : Nat := 1) : ByteArray :=
  let n := refs.length
  let head := if n ≤ 4 then bs [n * 32 + 31] else be 4 (7 * 2 ^ 29 + n) ++ repeatBytes (bs [255]) ((n + 8) / 8)
  let width := if number ≤ 256 then 1 else if number ≤ 65536 then 2 else 4
  cat [be 4 number, bs [kind], head, cat (refs.map (be width)), bs [page], be 4 payload.size, payload]

/-- Page information (regions may choose their operator); the height `2^32 - 1` is unknown, with
stripes. -/
def jpage (w h : Nat) : ByteArray :=
  jseg 1 48 (be 4 w ++ be 4 h ++ be 8 0 ++ bs [64] ++ be 2 (if h == 2 ^ 32 - 1 then 0x8FFF else 0))

/-- Region information. -/
def jbox (w h x y op : Nat) : ByteArray := be 4 w ++ be 4 h ++ be 4 x ++ be 4 y ++ bs [op]

/-- The nominal adaptive pixels of generic template 0. -/
def nominal : List Nat := [3, 255, 253, 255, 2, 254, 254, 254]

/-- `v` in the standard Huffman table B.1. -/
def b1 (v : Nat) : String :=
  if v < 16 then "0" ++ bin 4 v else if v < 272 then "10" ++ bin 8 (v - 16)
  else if v < 65808 then "110" ++ bin 16 (v - 272) else "111" ++ bin 32 (v - 65808)

/-- A dictionary of one white symbol of `w` by `h` pixels, 12 to 74 a side. -/
def jsymbol (number w h page : Nat) : ByteArray :=
  jseg number 0 (cat [be 2 1, be 4 1, be 4 1,
    bits ("11110" ++ bin 6 (h - 12) ++ "11110" ++ bin 6 (w - 11) ++ "111111" ++ b1 ((h + 7) / 8)),
    repeatBytes (bs [255]) ((h + 7) / 8), bits (b1 0 ++ b1 1)]) [] page

/-- A dictionary that passes on the `count` symbols of `refs`. -/
def jpassOn (number : Nat) (refs : List Nat) (count : Nat) : ByteArray :=
  jseg number 0 (be 2 1 ++ be 4 count ++ be 4 0 ++ bits (b1 0 ++ b1 count)) refs

/-- A Huffman text region that places the one symbol of segment `dict` `n` times. -/
def jtext (number dict w h n : Nat) : ByteArray :=
  let zeros := 3 + 9 + 4 * (n - 1)
  jseg number 6 (cat [jbox w h 0 0 0, be 2 0x11, be 2 0, be 4 n, bs (1 :: List.replicate 16 0), bs [0],
    repeatBytes (bs [0]) ((zeros + 1) / 8), bs [128 >>> ((zeros + 1) % 8)]]) [dict]

/-- A code table of one line, whose code has 12 bits. -/
def jtable (number : Nat) : ByteArray := jseg number 53 (bs [0x36, 0, 0, 0, 0, 0, 0, 0, 1, 0xC0, 0x12, 0])

/-- One segment of a random kind over the page, with random coded data; `prev` are the numbers of
earlier segments, among them the dictionary 2. The page has `pw` by `ph` pixels; half of the regions
cover it, as a refinement of the page must. The number after `number` is free too. -/
def genSegment (g : Rng) (number maxLen pw ph : Nat) (prev : Array Nat) : ByteArray × Rng :=
  let (kind, g) := g.below 12
  let (w, g) := g.pick #[1, 8, 33, 64, 200, 1024] 64
  let (h, g) := g.pick #[1, 8, 33, 64, 200, 1024] 64
  let (x, g) := g.pick #[0, 0, 0, 0, 3, 3, 60, 2 ^ 32 - 1] 0
  let (all, g) := g.oneIn 2
  let (w, h, x) := if all then (pw, ph, 0) else (w, h, x)
  let (op, g) := g.below 5
  let (n, g) := g.below (maxLen / 4 + 1)
  let (d, g) := g.bytes n
  let (at', g) := g.pick #[nominal, nominal, [128, 128, 253, 255, 2, 254, 254, 254]] nominal
  let box := jbox w h x 0 op
  match kind with
  | 0 | 1 => (jseg number 38 (cat [box, bs (0 :: at'), d]), g)
  | 2 =>
    let (t, g) := g.below 3
    (jseg number 38 (cat [box, bs [2 * (t + 1) + 8, if t == 0 then 3 else 2, 255], d]), g)
  | 3 => (jseg number 38 (cat [box, bs [1], repeatBytes (bs [255]) (h / 8 + 1)]), g)
  | 4 => -- a refinement of the page, which must replace it
    (jseg number 42 (cat [jbox w h x 0 4, bs [0, 255, 255, 255, 255], d]), g)
  | 5 => -- a refinement of a region of its own
    (jseg number 36 (cat [box, bs (0 :: at'), d]) ++ jseg (number + 1) 42 (cat [box, bs [1], d]) [number], g)
  | 6 => (jtext number 2 w h (n % 50 + 1), g)
  | 7 => -- an arithmetic text region over any dictionary
    let (r, g) := g.pick prev 2
    (jseg number 6 (cat [box, be 2 0, be 4 (n % 100), d]) [r], g)
  | 8 => -- an arithmetic dictionary with random coded data
    let (k, g) := g.below 6
    (jseg number 0 (cat [be 2 0, bs nominal, be 4 (k + 1), be 4 k, d]) [2], g)
  | 9 => (jpassOn number [2, 2] 2, g)
  | 10 => -- patterns of 4 by 4 pixels
    let (k, g) := g.below 40
    (jseg number 16 (cat [bs [0, 4, 4], be 4 k, d]), g)
  | _ => -- a code table, or a halftone with its patterns
    let (k, g) := g.below 40
    if n % 4 == 0 then (jtable number, g) else
    (jseg number 16 (cat [bs [0, 4, 4], be 4 k, d]) ++ jseg (number + 1) 22 (cat [box, bs [0],
      be 4 (w / 4), be 4 (h / 4), be 8 0, be 2 1024, be 2 0, d]) [number], g)

/-- A generated JBIG2 image: a dictionary, on the page or in the globals, and up to eight segments. -/
def genJbig2 (g : Rng) (maxLen : Nat) : Img × Rng := Id.run do
  let (w, g) := g.pick #[1, 9, 64, 300, 1024] 64
  let (h, g) := g.pick #[1, 7, 64, 200, 1024] 64
  let (shared, g) := g.oneIn 2
  let (striped, g) := g.oneIn 6
  let (sw, g) := g.below 60
  let (n, g) := g.below 9
  let dict := jsymbol 2 (12 + sw) 20 (if shared then 0 else 1)
  let mut g := g
  let mut data := jpage w (if striped then 2 ^ 32 - 1 else h)
  if !shared then data := data ++ dict
  let mut prev := #[2]
  for k in [0:n] do
    let (s, g1) := genSegment g (3 + 2 * k) maxLen w h prev
    g := g1
    data := data ++ s
    prev := prev.push (3 + 2 * k)
  if striped then data := data ++ jseg (3 + 2 * n) 50 (be 4 (h - 1))
  return ({ codec := .jbig2, w, h, data, globals := if shared then some dict else none,
            desc := s!"generated {n} segments" }, g)

/-! ## Long structures -/

/-- The names of the long structures. -/
def recipes : Array String :=
  #["jpeg-scans", "jpeg-tables", "jpeg-data", "jpeg-restarts", "ccitt-white", "ccitt-noise", "ccitt-eol",
    "jpx-tile-parts", "jpx-tiles", "jpx-exact", "jpx-data", "jbig2-regions", "jbig2-segments",
    "jbig2-tables", "jbig2-doubling", "jbig2-count", "jbig2-text", "jbig2-refine", "jbig2-stripes", "slice"]

/-- `n` consecutive parts `f 0, f 1, …`. -/
def many (n : Nat) (f : Nat → ByteArray) : ByteArray := Id.run do
  let mut out := ByteArray.empty
  for k in [0:n] do out := out ++ f k
  return out

/-- The long structure `name` with `size` bytes at most. -/
def genLong (g : Rng) (name : String) (size : Nat) (seeds : Array Img) : Img × Rng :=
  let s := 2048
  let jpeg := fun (d : ByteArray) => { codec := .dct, w := s, h := s, data := d ++ bs [255, 0xD9], desc := name : Img }
  let small := fun (d : ByteArray) => { codec := .jbig2, w := 64, h := 64, data := jpage 64 64 ++ d, desc := name : Img }
  let count := fun (unit : Nat) => max 1 (size / unit)
  let doubling := fun (k : Nat) => jsymbol 2 12 12 1 ++ many k fun i => jpassOn (3 + i) [2 + i, 2 + i] (2 <<< i)
  match name with
  | "jpeg-scans" =>
    (jpeg (jpegHead 0xC2 s s [0x11] 1 ++ sos [1] 0 0 0 ++ many (count 14) fun k => sos [1] 1 63 0x10 ++ bs [k, 0, 85, k]), g)
  | "jpeg-tables" =>
    let t := huff 1 0 4 [0, 1, 0x11, 2]
    (jpeg (jpegHead 0xC0 s s [0x11] 0 ++ repeatBytes t (count t.size) ++ sos [1] 0 63 0 ++ bs [0, 0]), g)
  | "jpeg-data" =>
    let (u, g) := g.bytes 61
    let u := ByteArray.mk (u.data.map fun x => if x == 255 then 254 else x)
    let (p, g) := g.oneIn 2
    (jpeg (jpegHead (if p then 0xC2 else 0xC0) s s [0x22, 0x11, 0x11] 0 ++ (if p then sos [1, 2, 3] 0 0 0 else
      sos [1, 2, 3] 0 63 0) ++ repeatBytes u (count 61)) |> ({ · with nc := 3 }), g)
  | "jpeg-restarts" =>
    (jpeg (jpegHead 0xC0 s s [0x11] 1 ++ sos [1] 0 63 0 ++ many (count 3) fun k => bs [k % 128, 255, 0xD0 + k % 8]), g)
  | "ccitt-white" | "ccitt-noise" | "ccitt-eol" =>
    let (fax, g) := genFaxParams g s
    let (u, g) := g.bytes 13
    let u := if name == "ccitt-white" then bs [255] else if name == "ccitt-eol" then bs [0] else u
    let fax := if name == "ccitt-white" then { fax with k := -1, endOfLine := false }
      else if name == "ccitt-eol" then { fax with endOfLine := true } else fax
    ({ codec := .ccitt, w := s, h := s, fax, data := repeatBytes u (count u.size), desc := name }, g)
  | "jpx-tile-parts" =>
    let tiles := min 1024 (count (14 * 255) + 1)
    let parts := min 255 (count (14 * tiles))
    ({ codec := .jpx, w := 512, h := 512, desc := name, data := cat [j2kHead 512 512 16 1 0 4 1 1 1,
        many parts (fun p => many tiles fun t => tilePart t p parts (if p + 1 == parts then bs [0] else .empty)),
        bs [255, 0xD9]] }, g)
  | "jpx-tiles" =>
    let (side, g) := g.pick #[256, 1024, s] s
    let tiles := min ((side / 16) ^ 2) (count 17)
    ({ codec := .jpx, w := side, h := side, desc := name, data := cat [j2kHead side side 16 1 2 4 1 1 1,
        many tiles (fun t => tilePart t 0 1 (repeatBytes (bs [0]) 3)), bs [255, 0xD9]] }, g)
  | "jpx-exact" =>
    let (side, g) := g.pick #[64, 256, 512, s] s
    let (wavelet, g) := g.below 2
    let body := bs [0xE2, 0x12, 0x34] ++ repeatBytes (bs [0]) 5
    ({ codec := .jpx, w := side, h := side, desc := name,
       data := cat [j2kHead side side side 1 5 4 wavelet 7 1, tilePart 0 0 1 body, bs [255, 0xD9]] }, g)
  | "jpx-data" =>
    let (u, g) := g.bytes 97
    let (levels, g) := g.below 6
    let (wavelet, g) := g.below 2
    let (side, g) := g.pick #[64, 512, 1024, s] s
    ({ codec := .jpx, w := side, h := side, nc := 3, desc := name, data := cat [
        j2kHead side side side 3 levels 4 wavelet 2 1, tilePart 0 0 1 (repeatBytes u (count 97)), bs [255, 0xD9]] }, g)
  | "jbig2-regions" =>
    let (r, g) := g.pick #[s, 64, 1] s
    let (p, g) := g.pick #[s, 64] s
    ({ codec := .jbig2, w := p, h := p, desc := name, data := jpage p p ++
        many (count 39) fun k => jseg (2 + k) 38 (jbox r r 0 0 0 ++ bs (0 :: nominal) ++ bs [k, 0]) }, g)
  | "jbig2-segments" => (small (many (count 22) fun k => jpassOn (2 + k) [] 0), g)
  | "jbig2-tables" => (small (many (count 23) fun k => jtable (2 + k)), g)
  | "jbig2-doubling" =>
    let (d, g) := g.below 19
    (small (doubling d ++ many (count 28) fun k => jpassOn (3 + d + k) [2 + d] (1 <<< d)), g)
  | "jbig2-count" => -- the shape of `jbig2-count-overflow.pdf`: many references to a large dictionary
    let (d, g) := g.below 19
    (small (doubling d ++ jseg (3 + d) 6 (cat [jbox 64 64 0 0 0, be 2 0x11, be 2 0, be 4 1, repeatBytes (bs [0]) 32])
      (List.replicate (min 20000 (count 1)) (2 + d))), g)
  | "jbig2-text" => (small (jsymbol 2 74 74 1 ++ jtext 3 2 s s (min (1 <<< 20) (count 1 * 2))), g)
  | "jbig2-refine" =>
    (small (many (count 36) fun k => jseg (2 + k) 42 (jbox 64 64 0 0 4 ++ bs [0, 255, 255, 255, 255, k, 0])), g)
  | "jbig2-stripes" =>
    let n := min s (count 15)
    ({ codec := .jbig2, w := s, h := n, desc := name, data := jpage s (2 ^ 32 - 1) ++
        many n fun k => jseg (2 + k) 50 (be 4 k) }, g)
  | _ =>
    let (i, g) := g.pick seeds default
    let (p, g) := g.below (i.data.size + 1)
    let (l, g) := g.below 64
    let u := i.data.extract p (p + l + 1)
    ({ i with data := cat [i.data.extract 0 p, repeatBytes u (count (l + 1)), i.data.extract p i.data.size],
              desc := "slice of " ++ i.desc }, g)

/-! ## Seeds -/

/-- The frame size and component count of a JPEG, from its first `SOF` marker. -/
def jpegSize (b : ByteArray) : Option (Nat × Nat × Nat) :=
  (markers b fun m => m == 0xC0 || m == 0xC1 || m == 0xC2).head?.map fun p =>
    (num b (p + 7) 2, num b (p + 5) 2, at_ b (p + 9))

/-- The largest data of a seed; longer data is cut. -/
def maxSeed : Nat := 1 <<< 16

/-- The seed images: the JPEG files, and the image streams of the seed PDFs. -/
def seedsOf (files : Array (System.FilePath × ByteArray)) : Array Img := Id.run do
  let mut out := #[]
  for (p, b) in files do
    if p.extension == some "jpg" then
      if let some (w, h, nc) := jpegSize b then
        out := out.push { codec := .dct, w, h, nc, data := b.extract 0 maxSeed, desc := p.fileName.getD "?" }
  for (p, b) in files do
    for s in harvestStreams #[(p, b)] do
      let some codec := (match s.dict.get? (Name.ofString "Subtype"), Filter.decodeStream lim s.dict s.data with
        | some (.name n), .ok (.image c parms d) =>
          if n != Name.ofString "Image" then none else
          let codec := match c with
            | .dct => Codec.dct
            | .ccitt => .ccitt
            | .jpx => .jpx
            | .jbig2 => .jbig2
          some (codec, parms, d)
        | _, _ => none) | continue
      let int := fun (k : String) => match skey? s k with
        | some (.int i) => i.toNat
        | _ => 0
      let (c, parms, d) := codec
      out := out.push { codec := c, w := int "Width", h := int "Height", data := d.extract 0 maxSeed,
                        fax := Image.ccittParams parms, desc := p.fileName.getD "?" }
  return out

/-! ## Entry points -/

/-- The zoom of a file: of its size, so that a file alone repeats its case. -/
def zoomOf (pdf : ByteArray) : Rat := (#[1, 1 / 2, 7 / 3] : Array Rat)[pdf.size % 3]?.getD 1

/-- Open the file and render its first page. `salt` goes into a limit that nothing here reads, so that
two calls are two computations. -/
@[noinline] def renderOnce (salt : Nat) (pdf : ByteArray) : Except Error Api.PartialRender :=
  let err := fun (e : Api.Error) => match e with
    | .pdf e => e
    | e => Error.unsupported e.message
  match Api.openBytes pdf { limits := { lim with maxInputBytes := lim.maxInputBytes + salt } } with
  | .error e => .error (err e)
  | .ok d => (Api.renderPagePartial d 0 (zoomOf pdf)).mapError err

/-- `page`: two renders are equal and have their shape. -/
def runPage (pdf : ByteArray) : Outcome :=
  match renderOnce 0 pdf, renderOnce 1 pdf with
  | .ok a, .ok b =>
    let bad := if a.image.data.size != 4 * a.image.w * a.image.h then some "wrong buffer size"
      else if a.complete != b.complete || a.image.data != b.image.data then some "two renders differ"
      else none
    ⟨if a.complete then 0 else 2, bad, none⟩
  | .error e, .error _ => .of (α := Unit) (.error e)
  | _, _ => ⟨0, some "one render of two failed", none⟩

/-- Side of the tiles. -/
def tileSide : Nat := 97

/-- The first tile of the complete page `full` that differs from the same part of it. -/
def tileDiff (pp : Region.PreparedPage) (full : Clip.Image) : Option String := Id.run do
  for ty in [0:full.h / tileSide + 1] do
    for tx in [0:full.w / tileSide + 1] do
      let (x, y) := (tx * tileSide, ty * tileSide)
      let (w, h) := (min tileSide (full.w - x), min tileSide (full.h - y))
      match Region.renderRegion pp x y w h with
      | .error e => return some s!"tile ({x}, {y}): {repr e}, but the page is complete"
      | .ok t =>
        for j in [0:h] do
          let o := 4 * ((y + j) * full.w + x)
          if t.data.extract (4 * j * w) (4 * (j + 1) * w) != full.data.extract o (o + 4 * w) then
            return some s!"tile ({x}, {y}) differs from the page in its row {j}"
  return none

/-- What the decoder of `i` takes at least when the page `pdf` draws it, if it was decoded there: for
a fax and a JBIG2 image what the decoder alone takes, for a JPEG its price at the smallest scale. -/
def leastWork (i : Img) : Nat :=
  match i.codec with
  | .ccitt => match Quarantine.CCITT.decode lim i.fax i.h i.data with
    | ⟨.ok _, n⟩ => n
    | _ => 0
  | .jbig2 => match Quarantine.JBIG2.decode lim i.w i.h i.globals i.data with
    | ⟨.ok _, n⟩ => n
    | _ => 0
  | .dct => i.data.size / 4
  | .jpx => i.data.size

/-- `tile`: the properties of the prepared page. -/
def runTile (img : Option Img) (pdf : ByteArray) : Outcome :=
  match Api.openBytes pdf { limits := lim } with
  | .error _ => ⟨1, none, none⟩
  | .ok d => match d.doc.pages[0]? with
    | none => ⟨1, none, none⟩
    | some page =>
      match (Region.prepareDocPage lim d.doc page (zoomOf pdf) .r0 (Filter.Budget.init lim)).1 with
      | .error e => .of (α := Unit) (.error e)
      | .ok pp =>
        let table := pp.fonts.images
        let slots := table.xobjs.toList.map (·.2) ++ table.inlines.toList.flatMap (·.2.map (·.slot))
        let refused := slots.any (· matches .refused)
        let drawn := slots.any fun s => match s with
          | .drawn pm => pm.data != Image.placeholder.data
          | _ => false
        let r := pp.renderFullR
        let bad := if table.purse.total != lim.maxImageWork then some "the page has another allowance"
          else if refused && !r.exceeded then some "a refused image did not stop the page"
          else if let some i := img then
            if drawn && table.purse.used < leastWork i then
              some s!"the page was charged {table.purse.used} units, its image took {leastWork i}"
            else none
          else none
        let bad := bad <|> if r.exceeded then none else tileDiff pp r.image
        ⟨if r.exceeded then 2 else if slots.any (· matches .failed) then 1 else 0, bad, none⟩

/-- The decoder of `i` alone, with `left` units: its samples, and the units it took. -/
def decodeWith (i : Img) (left : Nat) : Metered ByteArray :=
  match i.codec with
  | .dct =>
    let n := Quarantine.DCT.work lim i.data
    if left < n then ⟨.error (.limitExceeded .renderWork), 0⟩
    else ⟨(Quarantine.DCT.decode lim none i.data).map (·.data), n⟩
  | .ccitt => Quarantine.CCITT.decode lim i.fax i.h i.data left
  | .jpx =>
    let r := Quarantine.JPX.decode lim i.w i.h i.data {} left
    ⟨r.result.map (·.data), r.used⟩
  | .jbig2 => Quarantine.JBIG2.decode lim i.w i.h i.globals i.data left

/-- Is `n` a possible number of sample bytes of `i`? A JPEG and a JPEG 2000 image say themselves how many
components they have. -/
def sizeOk (i : Img) (n : Nat) : Bool :=
  match i.codec with
  | .dct => n ≤ lim.maxDecodedStreamBytes
  | .ccitt => n % max 1 ((i.fax.columns + 7) / 8) == 0 && n ≤ (i.fax.columns + 7) / 8 * i.h
  | .jpx => n % (i.w * i.h) == 0
  | .jbig2 => n == (i.w + 7) / 8 * i.h

/-- `decoder`: the units and the samples of the decoder alone. -/
def runDecoder (i : Img) : Outcome :=
  let r := decodeWith i lim.maxImageWork
  let bad := if lim.maxImageWork < r.used then some s!"took {r.used} units of {lim.maxImageWork}"
    else match r.result with
      | .error _ => none
      | .ok d => if sizeOk i d.size then none else some s!"{d.size} sample bytes"
  let less := fun (left : Nat) =>
    let q := decodeWith i left
    if i.codec != .dct && left < q.used then some s!"took {q.used} units of {left}"
    else match q.result, r.result with
      | .ok a, .ok b => if a == b then none else some s!"other samples with {left} units"
      | .ok _, .error e =>
        if e matches .limitExceeded _ then none else some s!"an image with {left} units, an error with more"
      | .error _, _ => none
  ⟨classify r.result, bad <|> less (r.used / 2) <|> less r.used <|> less (r.used - 1), none⟩

/-! ## Cases -/

/-- A case from an image. -/
def caseOf (g : Rng) (i : Img) : Case × Rng :=
  let (pdf, desc, g) := pageOf g i
  ({ input := pdf, work := pdf.size + min (i.w * i.h) lim.maxImagePixels / 4, desc,
     run := fun k => match k with
       | 0 => some (runPage pdf)
       | 1 => some (runTile (some i) pdf)
       | _ => some (runDecoder i) }, g)

/-- A seed or a generated image of a random codec, and one of the same codec to splice with. -/
def genImg (g : Rng) (maxLen : Nat) (seeds : Array Img) : Img × Rng :=
  let (seed, g) := g.oneIn 3
  if seed && !seeds.isEmpty then g.pick seeds default else
  let (c, g) := g.below 4
  match c with
  | 0 => genJpeg g maxLen
  | 1 => genFax g maxLen
  | 2 => genJpx g maxLen
  | _ => genJbig2 g maxLen

/-- One case. -/
def genCase (cfg : Config) (seeds : Array Img) (g : Rng) : Case × Rng :=
  let (long, g) := g.below 4
  if cfg.long && (long != 0 || cfg.recipe.isSome) then
    let (r, g) := g.pick recipes "slice"
    let name := cfg.recipe.getD r
    let (n, g) := repCount g 1 cfg.longBytes
    let (i, g) := genLong g name n seeds
    caseOf g { i with desc := s!"{i.desc} {n}" }
  else
    let (i, g) := genImg g cfg.maxLen seeds
    let (how, g) := g.below 8
    if how < 3 then caseOf g i
    else if how == 3 then
      let (d, g) := mutate g i.data i.data 3
      caseOf g { i with data := d, desc := i.desc ++ " bytes" }
    else
      let same := seeds.filter (·.codec == i.codec)
      let (o, g) := g.pick same i
      let (i, g) := mutateParts g i o
      caseOf g i

/-- The `images` target. -/
def target : Target where
  name := "images"
  entries := #["page", "tile", "decoder"]
  maxRssMiB := 1100
  budgetUs := #[2000, 2000, 3000]
  baseMs := 10000
  recipeNames := recipes
  seedDirs := ["SRC/TEST/images", "SRC/TEST/adversarial", "SRC/TEST/golden", "SRC/TEST/fixtures-type3"]
  load cfg files := do
    let seeds := seedsOf files
    let count := fun (c : Codec) => (seeds.filter (·.codec == c)).size
    IO.println s!"fuzz: [images] seed images: DCT {count .dct}, CCITT {count .ccitt}, JPX {count .jpx}, \
      JBIG2 {count .jbig2}"
    return genCase cfg seeds
  replay _ b := if looksPdf b then some
      { input := b, work := b.size, desc := "file", run := fun k => match k with
          | 0 => some (runPage b)
          | 1 => some (runTile none b)
          | _ => none }
    else none

end LeanPdf.Fuzz.Images
