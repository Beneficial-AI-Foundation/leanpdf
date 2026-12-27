import LeanPdf.Shell.Gui.Chrome.Icons
import LeanGtk.Tree.ToLayout
import LeanGtk.Tree.Fast.Spans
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

/-- **Draws a picture** at `k` device pixels per logical pixel; a text that cannot be set is an empty
one. -/
def Still.image (fonts : LayoutFonts .default) (k : Rat) (t : Still) : Image :=
  let ink := unpacked t.colour
  match t.kind with
  | .icon =>
    let side := (32 * k).ceil.toNat
    paint side side (drawIcon t.what 0 0 k ink)
  | kind =>
    let text : Result Image := do
      let leaf ← TextLeaf.ofString (fonts.face kind.font) (fonts.size kind.font) t.what
      let p := leaf.natural {}
      let glyphs ← p.paint (.solid ink) ⟨0, 0⟩
      let m : Aff := ⟨k, 0, 0, k, margin, 0⟩
      let glyphs : TextPaint := { glyphs with
        glyphs := glyphs.glyphs.map fun g => { g with placement := g.placement * m } }
      let w := (p.contentWidth.toRat * k).ceil.toNat + 2 * margin
      return paint (min w 16384) (min (p.size.h.toRat * k).ceil.toNat 512) glyphs.displayList
    match text with
    | .ok i => i
    | .error _ => paint 1 1 (.container [])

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
