import LeanPdf.Shell.Gui.Chrome.Icons
import LeanGtk.Tree.ToLayout
import LeanGtk.Tree.Fast.Spans
import LeanGtk.Text.BidiPaint
import Std.Data.HashMap

/-!
# Texts and icons as finished pictures (task 30.13)

Phase 30, Decision D30 (9). Pure. For every frame lean-gtk makes the whole window anew: it shapes every
text, strokes every path and works out its bounds again, whether it changed or not
(`LeanGtk/App/Snapshot.lean`, `buildWith`; `LeanGtk/Tree/ToLayout.lean`, `shapeText`). The tool bar alone
took 10 ms of a frame at scale 2, more than the page. So a text or an icon is drawn once, by lean-gtk's own
functions, and kept as an image (`Still`); a frame then only copies pixels.

The images are part of the state (`Chrome.Part.stills`), found by all that they depend on: so none can be
out of date. A view asks with `Look.still`; after every turn `Gui/Stills.lean` draws what the window asks
for and does not have.
-/

namespace LeanPdf.Shell.Gui.Chrome

open LeanGtk

/-- What a picture shows. -/
inductive Still.Kind where
  /-- An icon, 32 × 32 logical pixels. -/
  | icon
  /-- A line of text in the small font. -/
  | small
  /-- A line of text in the font of headings. -/
  | heading
  /-- A line of text in the font with equal widths. -/
  | mono
  deriving DecidableEq, Repr, Hashable

/-- **A picture that stays the same**: all it depends on, but for the window's scale and fonts. -/
structure Still where
  /-- What it shows. -/
  kind : Still.Kind
  /-- Its colour, 0xRRGGBB. -/
  colour : Nat
  /-- The text, or the icon's name. -/
  what : String
  deriving DecidableEq, Repr, Hashable

/-- The semantic font of lean-gtk. -/
def Still.Kind.font : Still.Kind → LeanGtk.Font
  | .heading => .headline
  | .mono => .monospaced
  | _ => .caption

/-- The colour as one number. -/
def packed (c : Rgba) : Nat := c.r.toNat * 65536 + c.g.toNat * 256 + c.b.toNat

/-- The opaque colour of a number. -/
def unpacked (n : Nat) : Rgba :=
  .ofRgb (UInt8.ofNat (n / 65536)) (UInt8.ofNat (n / 256)) (UInt8.ofNat n)

/-- Empty device pixels left and right of a text, for letters that reach over their place. -/
def Still.margin : Nat := 2

/-- Draws commands on a transparent image, with lean-gtk's painter. -/
def paint (w h : Nat) (d : DisplayList) : Image :=
  let all : IRect := ⟨0, 0, w, h⟩
  let node : PaintNode :=
    { id := { path := IdPath.root, kind := .image }, frame := all, clips := true, extent := all, own := [d]
      opacity := 255, children := #[] }
  Spans.renderFresh ⟨node, none⟩ (.ofRect all) w h Rgba.transparent

/-- Whether a character may belong to a script that is written from right to left: Hebrew, Arabic, Syriac and
their neighbours, the presentation forms, and the planes with old scripts. -/
def rightToLeft (c : Char) : Bool :=
  let n := c.toNat
  (0x590 ≤ n && n < 0x900) || (0xfb1d ≤ n && n < 0xfe00) || (0xfe70 ≤ n && n < 0xff00) ||
    (0x10800 ≤ n && n < 0x11000) || (0x1e800 ≤ n && n < 0x1f000)

/-- A line of text and its width. A text with letters from right to left is set in the order in which it is
read (Unicode's rules, `LeanGtk/Text/BidiLayout.lean`); its first letter with a direction decides for the line.
lean-gtk joins no Arabic letters and builds no Indic syllables: each letter has its plain form. -/
def Still.line (fonts : Fallback .default) (size : Len) (text : String) (ink : Paint) :
    Result (TextPaint × Size) := do
  if !text.any rightToLeft then
    let p := (← TextLeaf.ofString fonts size text).natural {}
    return (← p.paint ink ⟨0, 0⟩, ⟨p.contentWidth, p.size.h⟩)
  else
    let buffer := (← TextBuffer.ofString .default text).select 0 0
    let b ← BidiLayout.make fonts buffer ⟨.ofPx 65536, .ofPx 512⟩ size
    -- A line from right to left stands at the right end of the wide box: back to the left.
    let x := ((b.rows[0]?).map (·.source.x)).getD 0
    return (← b.paintMirrored ink (b.scroll - ⟨x, 0⟩), ⟨b.source.contentWidth, b.source.metrics.height⟩)

/-- What stands for a text that no font can set: one box for each character, `h` high. -/
def boxes (count h : Nat) (ink : Rgba) : Image :=
  let n := min count 200
  let w := max 3 (h / 2)
  paint (n * w + 2 * Still.margin) h (.container ((List.range n).map fun (i : Nat) =>
    .border ⟨.ofPx (Still.margin + i * w + 1), .ofPx (h / 6), .ofPx (Still.margin + (i + 1) * w), .ofPx (h - h / 6)⟩
      0 (.ofPx 1) (.solid ink)))

/-- **Draws a picture** at `k` device pixels per logical pixel. A character that no font has is a box. A text
that cannot be set at all is tried again with the toolkit's own font alone, in case a font of the system is
broken, and then it is a row of boxes: never an empty line. -/
def Still.image (fonts : LayoutFonts .default) (k : Rat) (t : Still) : Image :=
  let ink := unpacked t.colour
  match t.kind with
  | .icon =>
    let side := (32 * k).ceil.toNat
    paint side side (drawIcon t.what 0 0 k ink)
  | kind =>
    let size := fonts.size kind.font
    let text (face : Fallback .default) : Result Image := do
      let (glyphs, box) ← line face size t.what (.solid ink)
      let m : Aff := ⟨k, 0, 0, k, margin, 0⟩
      let glyphs : TextPaint := { glyphs with
        glyphs := glyphs.glyphs.map fun g => { g with placement := g.placement * m } }
      let w := (box.w.toRat * k).ceil.toNat + 2 * margin
      return paint (min w 16384) (min (box.h.toRat * k).ceil.toNat 512) glyphs.displayList
    let face := fonts.face kind.font
    -- With other fonts behind it a line is as high as the highest of them, so they are used only if needed.
    let alone := t.what.toList.all fun c => (face.primary.glyphOfUnicode c.toNat).isSome
    let first : Fallback .default := if alone then { primary := face.primary } else face
    match text first with
    | .ok i => i
    | .error _ => match text { primary := face.primary } with
      | .ok i => i
      | .error _ => boxes t.what.length (size.toRat * k * 5 / 4).ceil.toNat ink

/-- The name of the nodes that show a picture; `Gui/Stills.lean` looks for it in the window. -/
def Still.node : String := "Still"

/-- What a node says it shows, beside the text itself. -/
def Still.tag (t : Still) : String :=
  (match t.kind with | .icon => "i" | .small => "s" | .heading => "h" | .mono => "m") ++ toString t.colour

/-- Reads what a node shows. -/
def Still.ofTag (tag what : String) : Option Still := do
  let c :: digits := tag.toList | none
  let kind ← match c with
    | 'i' => some .icon | 's' => some .small | 'h' => some .heading | 'm' => some .mono | _ => none
  return { kind, colour := ← (String.ofList digits).toNat?, what }

-- The tag gives back the picture, for each kind.
#guard ([.icon, .small, .heading, .mono] : List Still.Kind).all fun kind =>
  let t : Still := { kind, colour := 0x3b3b44, what := "a b" }
  Still.ofTag t.tag t.what == some t

/-- The pictures drawn so far. -/
abbrev Stills := Std.HashMap Still Image

end LeanPdf.Shell.Gui.Chrome
