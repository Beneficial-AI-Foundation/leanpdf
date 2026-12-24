import Std.Data.TreeMap
import Std.Data.TreeSet
import LeanPdf.Core.Raster.Geom
import LeanPdf.Core.Write.Annots

/-!
# User marks: highlights and notes (task 9.4; Plan.md §6 Phase 9 "User highlights in colors", "Notes", "Persistence — annotations inside the PDF", §10 `SRC/LEAN/CODE/LeanPdf/Shell/`)

The Tk-free model of the marks a reader adds to a document (unverified shell code, total,
checked by `#guard`s and small theorems). Task 9.5b turns each mark into an annotation
dictionary (`/Highlight` with `/QuadPoints`, `/Text` with `/Contents`) for
`Core.Write.Incremental.writeAnnots`; task 9.5c (`Shell.App.Save`) saves the unsaved ones into
the PDF and restores them from it.

* **Colours** (`Color`): PDF.js's highlight palette (`web/app_options.js`,
  `highlightEditorColors`): yellow `#FFFF98`, green `#53FFBC`, blue `#80EBFF`, pink
  `#FFCBE6`, red `#FF4F5F`; `Color.rgb` gives the bytes, `Color.unit` the `/C` components.
* **Marks** (`Mark`): a stable id (`Mark.id`; `/NM` is `Mark.nm` = `leanpdf-mark-ID`, the
  prefix lets 9.5c tell our marks from other annotations), the page index, the colour and the
  kind: a highlight over quads, or a note with its text anchored to quads (a selection) or to
  a page point.
* **Quads** are page-space boxes (`Geom.Box`), one per line run of a selection: the C3 glyph
  boxes of `Select.rangeBoxes`. `Mark.quadPoints` lists them in the `/QuadPoints` order that
  PDF.js and Acrobat use (upper-left, upper-right, lower-left, lower-right); `Mark.rect` is
  the `/Rect`. Everything is in page space, so marks survive zoom, rotation and page changes.
* **Notes** are drawn as a square icon in page units (as a `/Text` annotation's icon; PDF.js
  scales it with the page), placed by `Store.icons`. At a point anchor it has `noteSize` = 14
  units (`Core.Write.Annots.noteSide`, Decisions 16.1) and its upper-left corner is the point,
  clamped inside the page. The point itself is clamped when the note is made, read from a file or
  imported (`placedPoint`, task 29.8d), so that the store, the saved file and an XFDF export have
  the same point.
* **A text note's icon is at the end of its text** (D28 (4), D29): a square of side `iconSide`
  (4/5 of the height of the anchor's last box, between 8 and 14 units) on that box's upper-right
  corner, which it covers by 1 unit (`endIcon`), clamped into the page box. Where it would overlap another
  icon it moves right to the first free place, else left to the nearest one (`freeX`); only the
  first `roomNotes` = 300 notes of a page make room for each other. "Right"
  and "upper" are meant in page space, as everything here: `/Rotate` plays no part.
* **Notes move** (task 16.2; `Store.moveNote`, dragging the icon): a point note moves its
  point; a text note keeps its quads, and so its tie to a highlight (`Mark.anchoredTo`,
  `Store.moveNote_noteOn`), and only its icon moves (`Anchor.quads qs icon`; `none` is the
  default place, and a dragged icon keeps its corner, with its own `iconSide`
  (`Mark.draggedIcon`), and the others make room for it). A move is a change Save writes
  (`Kind.same` compares the point and the icon place), and one drag is one undo step
  (`History.record` with `merge` after a `seal`).
* **Icon places read back from a file** (`iconFromBox`, `iconFromPopup`, `settleIcons`): the
  file holds a box per icon, not whether it was dragged. A `/Text` icon at a default place,
  this rule's or one of an earlier build's, is not dragged; every other box of a known icon
  size is.
* **Store** (`Store`): the marks of a document in creation order (later ones on top) and the
  next id; `Store.noteOn` finds the note anchored to a highlight's quads (its comment, 9.8). Ids are never reused (`Store.add_id`, `Store.add_next`); `Store.restore` keeps
  the ids of marks read back from a file and `Store.load` builds the store of a file's marks
  (9.5c); `Store.saved` lists the marks stored in the file and `Store.base` their state
  there; `Store.unsaved` (new marks), `Store.changedSaved` (saved marks recoloured or edited)
  and `Store.deletedSaved` (saved marks deleted) are what Save still has to write, and
  `Store.dirty` says whether there is any of it (task 9.5g: saved marks are editable).
  A highlight's **comment** is the newest note anchored to exactly its quads with a
  non-empty text (`Store.commentOf`, 9.8); Save writes it into the highlight as pdf.js does
  (`/Contents` + `/Popup`, 9.5g). Of several highlights on the same quads the first one has the
  comment (task 29.8d, `Store.commentOf_unique`). Deleting a highlight deletes its comment, unless
  another highlight on the same quads is left, which then has it (`Store.removeWithComment`). Operations: add, remove, recolour, edit the
  text, find, the marks of a page, hit-testing (`Store.hitAt`: the topmost mark whose icon
  or quads contain a page point; icons are above highlights).
* **Many marks** (task 29.8a): what asks something of every mark (`load`, `restoreAll`,
  `unsaved`, `changedSaved`, `deletedSaved`, `dirty`, `isComment`, `allIcons`) builds an ordered
  index once (`firstOf`; no hash map, whose keys a file could choose to collide) instead of
  scanning the store per mark, so its time grows as `n log n`. The scanning definition of each is
  kept as `…Spec`, with the equality proved (`Store.load_eq_spec`, …). Code that asks `isSaved` or
  `isComment` of many marks takes `Store.markFacts` once.
* **Free text and ink** (task 9.9, PDF.js's "Add text" and "Draw" editors): a free-text mark
  holds its text, the page point of its box's upper-left corner, the font size (5–100, PDF.js
  default 10) and a text colour of its own (any RGB, `Rgb`); its box is
  `Core.Write.Annots.freeTextBox` (Helvetica metrics, the box Save writes as `/Rect`). An ink
  mark holds its strokes (page-space points, in drawing order), the thickness (1–20), the
  opacity in percent and a colour; its box is `Core.Write.Annots.inkBox`. The strokes of one
  drawing session form one mark, as PDF.js groups them, while the page and the pen's
  thickness, opacity and colour stay the same (`Store.inkJoins`, D28 (1)): a stroke drawn
  after a change of the pen starts a new mark. Their `Mark.color` is unused (yellow). Both are drawn as
  canvas items while unsaved, are hit-tested by their boxes (above highlights), and can be
  moved (`Store.translate`), edited (`setText`, `setRgb`, `setSize`, `setOpacity`,
  `addStroke`) and deleted.
* **Undo and redo** (task 10.7, Plan.md §6 Phase 10; `History`): snapshots of the mark array
  before each edit (create, recolour, text edit, move, delete, strokes, imports), at most
  `historyCap` = 100 steps, redo cleared by a new edit, one slider drag one step (`record`
  with `merge`). Only `Store.marks` is restored, so the saved bookkeeping of 9.5g stays and
  `Store.dirty` follows: undoing back to the file's state makes the document clean again.
  Laws: `History.undo_record` (undo after a recorded edit gives back the store),
  `redo_undo`, `undo_redo` (for every history: undo after redo restores the store exactly),
  `undo_redo_of_last`, and the bound `record_bounded` / `undo_bounded` /
  `redo_bounded`.
* **Pixels** (`multiplyRect`, `pixelRect`, `composite`): highlights are blended into the
  rendered page image with the *multiply* blend mode, as PDF.js draws them
  (`web/draw_layer_builder.css`: `mix-blend-mode: multiply`, fill opacity 1): white paper
  takes the colour, black text stays black.
-/

namespace LeanPdf.Shell.App.Marks

open LeanPdf.Core
open LeanPdf.Core.Raster.Geom (Pt Box toScreen)

/-! ## Colours -/

/-- A highlight colour of PDF.js's palette. -/
inductive Color where
  /-- Yellow `#FFFF98` (the default). -/
  | yellow
  /-- Green `#53FFBC`. -/
  | green
  /-- Blue `#80EBFF`. -/
  | blue
  /-- Pink `#FFCBE6`. -/
  | pink
  /-- Red `#FF4F5F`. -/
  | red
  deriving DecidableEq, Repr, Inhabited

/-- The palette in PDF.js's order. -/
def Color.all : List Color := [.yellow, .green, .blue, .pink, .red]

/-- Name of the colour (Tcl value of the colour menus, `emit highlight NAME`). -/
def Color.name : Color → String
  | .yellow => "yellow"
  | .green => "green"
  | .blue => "blue"
  | .pink => "pink"
  | .red => "red"

/-- Menu label of the colour. -/
def Color.label : Color → String
  | .yellow => "Yellow"
  | .green => "Green"
  | .blue => "Blue"
  | .pink => "Pink"
  | .red => "Red"

/-- Red, green and blue bytes (PDF.js `highlightEditorColors`). -/
def Color.rgb : Color → Nat × Nat × Nat
  | .yellow => (0xFF, 0xFF, 0x98)
  | .green => (0x53, 0xFF, 0xBC)
  | .blue => (0x80, 0xEB, 0xFF)
  | .pink => (0xFF, 0xCB, 0xE6)
  | .red => (0xFF, 0x4F, 0x5F)

/-- Two hexadecimal digits of a byte. -/
def hex2 (n : Nat) : String :=
  let d (k : Nat) : Char := "0123456789ABCDEF".toList.getD (k % 16) '0'
  String.ofList [d (n / 16), d n]

/-- `#RRGGBB` of the colour (Tk colour syntax). -/
def Color.hex (c : Color) : String :=
  let (r, g, b) := c.rgb
  "#" ++ hex2 r ++ hex2 g ++ hex2 b

/-- The colour as `/C` components in `[0, 1]` (task 9.5b). -/
def Color.unit (c : Color) : Rat × Rat × Rat :=
  let (r, g, b) := c.rgb
  ((r : Rat) / 255, (g : Rat) / 255, (b : Rat) / 255)

/-- The colour named `s` (`Color.name`). -/
def Color.ofName (s : String) : Option Color :=
  Color.all.find? (·.name == s)

#guard Color.all.map Color.hex == ["#FFFF98", "#53FFBC", "#80EBFF", "#FFCBE6", "#FF4F5F"]
#guard Color.all.all fun c => Color.ofName c.name == some c
#guard Color.ofName "black" == none
#guard Color.yellow.unit == (1, 1, 152 / 255)

/-! ## Marks -/

/-- What a note is attached to. -/
inductive Anchor where
  /-- The quads of a text selection (page space), and where the reader moved the note's icon
  (task 16.2): `some p` puts the icon's upper-left corner at `p`; `none` keeps the default
  place at the end of the text (`Store.icons`). The quads (and so a highlight's comment tie,
  `noteOn`) do not change when the icon moves. An explicit argument, not an optParam: a
  pattern `.quads qs` would then silently match only unmoved notes (Decisions 16.1). -/
  | quads (qs : List Box) (icon : Option Pt)
  /-- A page point. -/
  | point (p : Pt)
  deriving Repr, Inhabited

/-- An RGB colour as bytes (free text and ink, task 9.9). -/
abbrev Rgb := Nat × Nat × Nat

/-- `#RRGGBB` of an RGB colour. -/
def rgbHex (c : Rgb) : String := "#" ++ hex2 c.1 ++ hex2 c.2.1 ++ hex2 c.2.2

/-- An RGB colour as `/C` components in `[0, 1]`. -/
def rgbUnit (c : Rgb) : Rat × Rat × Rat :=
  ((c.1 : Rat) / 255, (c.2.1 : Rat) / 255, (c.2.2 : Rat) / 255)

/-- The kind of a mark. -/
inductive Kind where
  /-- A highlight over `quads` (page space, one per line run). -/
  | highlight (quads : List Box)
  /-- A note with its text and anchor. -/
  | note (text : String) (anchor : Anchor)
  /-- Free text (task 9.9): the text, the upper-left corner of its box (page space), the font
  size and the text colour. -/
  | freeText (text : String) (pos : Pt) (size : Nat) (rgb : Rgb)
  /-- Ink (task 9.9): strokes of page points, thickness, opacity (percent) and colour. -/
  | ink (strokes : List (List Pt)) (width : Nat) (opacity : Nat) (rgb : Rgb)
  deriving Repr, Inhabited

/-- A user mark. -/
structure Mark where
  /-- Stable id (unique within a document's `Store`, never reused). -/
  id : Nat
  /-- Page index (0-based). -/
  page : Nat
  /-- Colour (highlight fill, note icon). -/
  color : Color
  /-- Highlight or note. -/
  kind : Kind
  deriving Repr, Inhabited

/-- Prefix of the `/NM` name of our marks (9.5c reads marks back by it). -/
def nmPrefix : String := "leanpdf-mark-"

/-- The `/NM` (annotation name) of a mark: `leanpdf-mark-ID`. -/
def Mark.nm (m : Mark) : String := nmPrefix ++ toString m.id

/-- Historical PDF and XFDF mark prefix. Accept it on import so previously saved marks
and popup comments retain their IDs. New marks use `nmPrefix`. -/
def legacyNmPrefix : String := "safepdf-mark-"

/-- Strip the current or historical mark prefix when reading a PDF or XFDF name. -/
def nmSuffix? (s : String) : Option String :=
  if s.startsWith nmPrefix then some (s.drop nmPrefix.length).toString
  else if s.startsWith legacyNmPrefix then some (s.drop legacyNmPrefix.length).toString
  else none

/-- The id in an `/NM` name written by `Mark.nm` or an earlier release. -/
def idOfNm (s : String) : Option Nat :=
  (nmSuffix? s).bind String.toNat?

#guard idOfNm (legacyNmPrefix ++ "17") == some 17 &&
  idOfNm (legacyNmPrefix ++ "17-popup-2") == none && idOfNm legacyNmPrefix == none

/-- Whether the mark is a note. -/
def Mark.isNote (m : Mark) : Bool :=
  match m.kind with
  | .note .. => true
  | _ => false

/-- Whether the mark is a highlight. -/
def Mark.isHighlight (m : Mark) : Bool :=
  match m.kind with
  | .highlight _ => true
  | _ => false

/-- Whether the mark is free text or ink (an editor of task 9.9: moved, not anchored). -/
def Mark.isEditor (m : Mark) : Bool :=
  match m.kind with
  | .freeText .. | .ink .. => true
  | _ => false

/-- Whether the mark is free text (task 9.r5: the one kind whose saved appearance needs a
font program to be painted). -/
def Mark.isFreeText (m : Mark) : Bool :=
  match m.kind with
  | .freeText .. => true
  | _ => false

/-- The note or free text (empty for a highlight and ink). -/
def Mark.text (m : Mark) : String :=
  match m.kind with
  | .note t _ => t
  | .freeText t .. => t
  | _ => ""

/-- The quads of a mark (none for a note at a point, free text and ink). -/
def Mark.quads (m : Mark) : List Box :=
  match m.kind with
  | .highlight qs => qs
  | .note _ (.quads qs _) => qs
  | _ => []

/-- The colour the viewer draws the mark in: the palette colour, or a free text's or ink's
own colour. -/
def Mark.hex (m : Mark) : String :=
  match m.kind with
  | .freeText _ _ _ c | .ink _ _ _ c => rgbHex c
  | _ => m.color.hex

/-- A page point as a Core point. -/
def ptPair (p : Pt) : Rat × Rat := (p.x, p.y)

/-- A Core rectangle as a box. -/
def boxOfRect (r : Core.Write.Annots.Rect) : Box := ⟨r.x0, r.y0, r.x1, r.y1⟩

/-- The page-space box of free text or ink (`Core.Write.Annots.freeTextBox` / `inkBox`, the
`/Rect` Save writes); `none` for other marks and ink without points. -/
def Mark.box (m : Mark) : Option Box :=
  match m.kind with
  | .freeText t p sz _ => some (boxOfRect (Core.Write.Annots.freeTextBox p.x p.y sz t))
  | .ink ss w _ _ => (Core.Write.Annots.inkBox (ss.map (·.map ptPair)) w).map boxOfRect
  | _ => none

/-- Side of the icon of a note at a point in page units: the rounded sticky note of task
16.1(b), 14 × 14, the glyph's own box (`Core.Write.Annots.noteSide`; it was the usual 20 × 20
`/Text` icon before Phase 16). A text note's icon has the side `iconSide`, at most this. -/
def noteSize : Rat := Core.Write.Annots.noteSide

/-- Union of two boxes. -/
def union (a b : Box) : Box :=
  ⟨min a.llx b.llx, min a.lly b.lly, max a.urx b.urx, max a.ury b.ury⟩

/-- Union of a list of boxes (`none` for the empty list). -/
def unionAll : List Box → Option Box
  | [] => none
  | b :: bs => some (bs.foldl union b)

/-- Moves `v` so that the interval `[v, v + s]` lies in `[lo, hi]` when it fits (else `lo`). -/
def clampInto (lo hi s v : Rat) : Rat :=
  if hi - lo < s then lo else max lo (min v (hi - s))

/-- A number rounded to 1/1000, as Save writes `/QuadPoints`. -/
def fileNum (v : Rat) : Rat := Raster.Geom.decimalToRat (Core.Write.Annots.decRound 3 v)

/-- The largest coordinate of the icon layout, in page units (`tame`). A page has at most
14,400 units a side (ISO 32000-1 Annex C). -/
def tameMax : Rat := 10 ^ 9

/-- The largest denominator of a coordinate of the icon layout (`tame`): 18 decimals, more than
a double has. -/
def tameDen : Nat := 10 ^ 18

/-- A coordinate as the icon layout uses it: `v` itself when it is between `-tameMax` and
`tameMax` with a denominator of at most `tameDen`, as in every real file; else cut to that
range and rounded to 1/1000. A PDF number may have any number of digits, and every step of the
layout compares coordinates, so a file with coordinates of thousands of digits would otherwise
make a page of notes slow. -/
def tame (v : Rat) : Rat :=
  if v.den ≤ tameDen && decide (-tameMax ≤ v) && decide (v ≤ tameMax) then v
  else fileNum (max (-tameMax) (min tameMax v))

/-- A box with `tame` coordinates. -/
def tameBox (b : Box) : Box := ⟨tame b.llx, tame b.lly, tame b.urx, tame b.ury⟩

/-- The square of side `s` whose upper-left corner is `(x, yTop)` (`tame`), moved inside the
page box `pb` (`clampInto`). In a page box narrower or lower than `s` it starts at the box's
left or bottom edge and sticks out. -/
def iconAtSide (pb : Box) (s x yTop : Rat) : Box :=
  let x := clampInto pb.llx pb.urx s (tame x)
  let y := clampInto pb.lly pb.ury s (tame yTop - s)
  ⟨x, y, x + s, y + s⟩

/-- `iconAtSide` for the `noteSize` icon of a note at a point (and of every note in the files
of earlier builds). -/
def iconAt (pb : Box) (x yTop : Rat) : Box := iconAtSide pb noteSize x yTop

/-- Point note icon clamped to the page. Text anchors use `Store.icons`. -/
def Mark.pointIcon (pb : Box) (m : Mark) : Option Box := do
  let .note _ (.point p) := m.kind | none
  return iconAt pb p.x p.y

/-- The upper-left corner of a box. -/
def cornerOf (b : Box) : Pt := ⟨b.llx, b.ury⟩

/-- **The point of a note put at page point `p`** of a page with box `pb` (task 29.8d): the
upper-left corner of its icon where it is drawn, inside the page. A note keeps this point, not `p`:
Save writes the icon's box, so with `p` itself a note within 14 units of the right or bottom edge
had one point in the store and in an XFDF export and another one in the saved file, and importing
the export into that file added it a second time. The icon does not move (`placedPoint_icon`). -/
def placedPoint (pb : Box) (p : Pt) : Pt := cornerOf (iconAt (tameBox pb) p.x p.y)

/-- Clamping twice is clamping once. -/
theorem clampInto_idem (lo hi s v : Rat) :
    clampInto lo hi s (clampInto lo hi s v) = clampInto lo hi s v := by
  unfold clampInto
  simp only [Rat.max_def, Rat.min_def]
  grind

/-- **The icon of a placed note is the icon of the note at the point that was clicked**: placing
moves the stored point, not the icon. The hypotheses hold for every page of a real size (`tame`
changes no number of at most `tameMax` with up to 18 decimals). -/
theorem placedPoint_icon (pb : Box) (p : Pt)
    (hx : tame (placedPoint pb p).x = (placedPoint pb p).x)
    (hy : tame (placedPoint pb p).y = (placedPoint pb p).y) :
    iconAt (tameBox pb) (placedPoint pb p).x (placedPoint pb p).y =
      iconAt (tameBox pb) p.x p.y := by
  simp only [iconAt, iconAtSide, hx, hy]
  simp only [placedPoint, cornerOf, iconAt, iconAtSide, Rat.add_sub_cancel, clampInto_idem]

/-- Placing a placed note changes nothing (as `placedPoint_icon`). -/
theorem placedPoint_idem (pb : Box) (p : Pt)
    (hx : tame (placedPoint pb p).x = (placedPoint pb p).x)
    (hy : tame (placedPoint pb p).y = (placedPoint pb p).y) :
    placedPoint pb (placedPoint pb p) = placedPoint pb p := by
  exact congrArg cornerOf (placedPoint_icon pb p hx hy)

/-- A note at a point with its point placed (`placedPoint`); every other mark unchanged. For marks
that come from a file: made by another program or for another page size, or exported as XFDF by a
build that kept the point that was clicked. -/
def Mark.placed (pb : Box) (m : Mark) : Mark :=
  match m.kind with
  | .note t (.point p) => { m with kind := .note t (.point (placedPoint pb p)) }
  | _ => m

-- In the page a point stays; near the right and bottom edge, and outside, it moves inside.
#guard [((300, 400), (300, 400)), ((605, 400), (598, 400)), ((300, 3), (300, 14)),
    ((612, 0), (598, 14)), ((-3, 800), (0, 792)), ((598, 14), (598, 14))].all
  fun (((x, y), (x', y')) : (Rat × Rat) × (Rat × Rat)) =>
    placedPoint ⟨0, 0, 612, 792⟩ ⟨x, y⟩ == ⟨x', y'⟩ &&
      iconAt ⟨0, 0, 612, 792⟩ x' y' == iconAt ⟨0, 0, 612, 792⟩ x y

/-- Tolerance of a read-back icon place (task 16.2): the writers round coordinates to 1/1000
(`Save.tol` is the same). -/
def placeTol : Rat := 1 / 500

/-- Whether two numbers agree within `placeTol`. -/
def nearRat (a b : Rat) : Bool := a - b ≤ placeTol && b - a ≤ placeTol

/-- Whether two points agree within `placeTol` in both coordinates. -/
def nearPt (p q : Pt) : Bool := nearRat p.x q.x && nearRat p.y q.y

/-! ### The end-of-text rule (D28 (4), D29) -/

/-- A box with its coordinates rounded to 1/1000, as Save writes `/QuadPoints`. -/
def fileBox (b : Box) : Box := ⟨fileNum b.llx, fileNum b.lly, fileNum b.urx, fileNum b.ury⟩

/-- The *end box* of an anchor: its last box in reading order. `Select.rangeBoxes` lists the
boxes in reading order (in a selection over two columns the last one is not the lowest), and
the file keeps that order, so it is the last of the list. The quads of another tool's file
are taken in the order the file lists them. The box is taken as the file stores it
(`fileBox`), so a note has the same icon before a save and after reopening; otherwise the
rounding of the sides would add up along a row of icons. `none` for an anchor without
boxes. -/
def endBox (qs : List Box) : Option Box := qs.getLast?.map (fileBox ∘ tameBox)

/-- The side of the icon of a text note with end box `b`, in page units: 4/5 of the box's
height, at least 8 and at most 14. -/
def iconSide (b : Box) : Rat := min 14 (max 8 (4 / 5 * (b.ury - b.lly)))

/-- The default place of the icon of a text note with end box `b`, before other icons are
looked at: on the upper-right corner of `b` (D29). The icon's lower-left corner is 1 unit left of
and 1 unit below that corner, so the icon touches the box and leaves its text and the text after
it readable; it can cover the end of the line above. Clamped into the page box `pb`. -/
def endIcon (pb b : Box) : Box :=
  let s := iconSide b
  iconAtSide pb s (b.urx - 1) (b.ury - 1 + s)

/-- The default place of note `m`'s icon (`endIcon` of its end box); `none` for a note at a
point, an anchor without boxes and every other mark. -/
def Mark.defaultIcon (pb : Box) (m : Mark) : Option Box := do
  let .note _ (.quads qs _) := m.kind | none
  return endIcon pb (← endBox qs)

/-- The icon box of a text note whose icon the reader dragged (task 16.2): at its moved
corner, with the side its own end box gives, clamped into the page. `none` for every other
mark, including an unmoved text note (its place comes from the page layout, `Store.icons`). -/
def Mark.draggedIcon (pb : Box) (m : Mark) : Option Box := do
  let .note _ (.quads qs (some p)) := m.kind | none
  let b ← endBox qs
  return iconAtSide pb (iconSide b) p.x p.y

/-- Whether two boxes overlap by more than `tol` in both directions (common edges do not
count). -/
def Box.overlaps (a b : Box) (tol : Rat := 0) : Bool :=
  decide (a.llx + tol < b.urx) && decide (b.llx + tol < a.urx) &&
    decide (a.lly + tol < b.ury) && decide (b.lly + tol < a.ury)

/-- The left edge for an icon that wants the box `b` when the boxes `taken` are occupied: `b`'s
own when it is free there, else the first free one to the right that keeps the icon in the
page box `pb`, else the nearest free one to the left. The height never changes. When the
whole row is full the icon stays at `b` and overlaps. One pass over the row's boxes, sorted
by their near edge, finds each candidate: a box passed without contact cannot be met later.
An overlap of up to `placeTol` does not count: icons that touch overlap by that much once
their boxes have been rounded in a file, and must not push each other away then. -/
def freeX (pb : Box) (taken : List Box) (b : Box) : Rat :=
  let s := b.urx - b.llx
  let lo := b.lly + placeTol
  let hi := b.ury - placeTol
  let row := taken.filter fun t => decide (t.lly < hi) && decide (lo < t.ury)
  -- An icon at `x`: with its left and right edge drawn in by the tolerance.
  let span (x : Rat) : Rat × Rat × Rat := (x, x + placeTol, x + s - placeTol)
  let hit (i : Rat × Rat × Rat) (t : Box) : Bool :=
    decide (i.2.1 < t.urx) && decide (t.llx < i.2.2)
  let right := ((row.mergeSort (fun t u => t.llx ≤ u.llx)).foldl
    (fun i t => if hit i t then span t.urx else i) (span b.llx)).1
  if pb.llx ≤ right ∧ right + s ≤ pb.urx then right
  else
    let left := ((row.mergeSort (fun t u => u.urx ≤ t.urx)).foldl
      (fun i t => if hit i t then span (t.llx - s) else i) (span b.llx)).1
    if pb.llx ≤ left ∧ left + s ≤ pb.urx then left else b.llx

/-- The box `b` moved sideways to the free place `freeX` gives. -/
def freeBox (pb : Box) (taken : List Box) (b : Box) : Box :=
  let x := freeX pb taken b
  ⟨x, b.lly, x + (b.urx - b.llx), b.ury⟩

/-- The side of a text note's icon lies between 8 and 14 units. -/
theorem iconSide_bounds (b : Box) : 8 ≤ iconSide b ∧ iconSide b ≤ 14 := by
  unfold iconSide
  rw [Rat.max_def, Rat.min_def]
  constructor <;> split <;> split <;> grind

/-- **The clamped icon is inside the page box** when the page box is large enough for it. -/
theorem iconAtSide_inside (pb : Box) (s x yTop : Rat) (hw : s ≤ pb.urx - pb.llx)
    (hh : s ≤ pb.ury - pb.lly) :
    pb.llx ≤ (iconAtSide pb s x yTop).llx ∧ pb.lly ≤ (iconAtSide pb s x yTop).lly ∧
    (iconAtSide pb s x yTop).urx ≤ pb.urx ∧ (iconAtSide pb s x yTop).ury ≤ pb.ury := by
  have clamp (lo hi v : Rat) (h : s ≤ hi - lo) :
      lo ≤ clampInto lo hi s v ∧ clampInto lo hi s v + s ≤ hi := by
    unfold clampInto
    rw [Rat.max_def, Rat.min_def]
    split <;> (try split) <;> (try split) <;> grind
  have hx := clamp pb.llx pb.urx (tame x) hw
  have hy := clamp pb.lly pb.ury (tame yTop - s) hh
  exact ⟨hx.1, hy.1, hx.2, hy.2⟩

/-- **Making room keeps an icon inside the page box**, whatever is occupied. -/
theorem freeBox_inside (pb : Box) (taken : List Box) (b : Box)
    (h : pb.llx ≤ b.llx ∧ pb.lly ≤ b.lly ∧ b.urx ≤ pb.urx ∧ b.ury ≤ pb.ury) :
    pb.llx ≤ (freeBox pb taken b).llx ∧ pb.lly ≤ (freeBox pb taken b).lly ∧
    (freeBox pb taken b).urx ≤ pb.urx ∧ (freeBox pb taken b).ury ≤ pb.ury := by
  have hx : pb.llx ≤ freeX pb taken b ∧ freeX pb taken b + (b.urx - b.llx) ≤ pb.urx := by
    unfold freeX
    dsimp only
    split
    · assumption
    · split
      · assumption
      · grind
  exact ⟨hx.1, h.2.1, hx.2, h.2.2.2⟩

/-- Note icons by mark id, shared by painting, hit tests and serialization. -/
abbrev Icons := Std.TreeMap Nat Box

/-- Places the icons `wants` (a key and the default box of each) one after the other: each at
its default box, or at the nearest free place of its row (`freeBox`) when that overlaps a box
of `taken` or an icon placed before it. Added to `icons`. -/
def placeIcons (pb : Box) (icons : Icons) (taken : List Box) (wants : List (Nat × Box)) :
    Icons :=
  (wants.foldl (fun (icons, taken) (key, b) =>
    let b := freeBox pb taken b
    (icons.insert key b, taken.insert b)) (icons, taken)).1

/-- **How many notes of a page take part in making room**: the first `roomNotes` in the order
of their ids, of every kind (unmoved, dragged, at a point). A later note's icon is at its given
place or at its default one (`endIcon`), whatever it overlaps, and no other icon avoids it.

The reason is the time a crafted file can take: the work is quadratic in the notes that take
part, a page may have 4096 annotations and an XFDF file 10,000 marks, and the layout runs again
for every hit test and every step of a drag. Measured (compiled, Apple silicon), 300 notes in
one row take about 50 ms, and about 160 ms when a file gives them coordinates of 17 decimals.
A page read by people does not come near 300 notes; a line has room for 76 icons.

The rank by id, not by what a note's icon does, makes the choice the same when a file is saved
and when it is read back (`settleIcons`), whichever icons were dragged. -/
def roomNotes : Nat := 300

/-! ### Icon places read back from a file -/

/-- The icon corner of a note on the quads `qs` before Phase 26 (D26): right of the first
quad's upper-right corner, clamped into page box `pb`. Files saved before D26 put a text
note's `/Rect` there; read back it is the default place (`iconFromBox`). -/
def legacyCorner (pb : Box) (qs : List Box) : Option Pt :=
  qs.head?.map fun q => cornerOf (iconAt pb q.urx q.ury)

/-- Whether box `r` is a square of side `s` (within `placeTol`). -/
def squareOf (r : Box) (s : Rat) : Bool := nearRat (r.urx - r.llx) s && nearRat (r.ury - r.lly) s

/-- Whether box `r` has a size our writers give the icon of a note on the quads `qs`: the
note's own `iconSide`, or the `noteSize` every icon had from Phase 16 to D28. -/
def knownSize (qs : List Box) (r : Box) : Bool :=
  squareOf r noteSize || (endBox qs).any fun b => squareOf r (iconSide b)

/-- **The icon place of a note on the quads `qs`** read back from the box `r` its icon was
saved at (a `/Text` note's `/Rect`, XFDF's `rect`; task 16.2, Decisions 16.1(a)) on page box
`pb`, before `settleIcons`. `none`, the default place, for a box that is no icon of ours by
its size (`knownSize`: a 20-unit icon of a build before Phase 16, wherever it is, or another
tool's icon) and for a 14-unit box at the place right of the first quad (`legacyCorner`, an
unmoved note of a Phase 16 build before D26). Any other box gives its corner: a dragged icon,
or an unmoved one at D26's margin place or at the end of its text, which `settleIcons` then
recognises. When the note's own side is 14, an icon dragged exactly onto `legacyCorner`
cannot be told from an unmoved one of Phase 16; it counts as unmoved. -/
def iconFromBox (pb : Box) (qs : List Box) (r : Box) : Option Pt :=
  let legacy := squareOf r noteSize && (legacyCorner pb qs).any (nearPt (cornerOf r))
  if qs.isEmpty || !knownSize qs r || legacy then none else some (cornerOf r)

/-- **The icon place of a highlight's comment** read back from its popup's box `popup` (the
PDF's popup `/Rect`, XFDF's `<popup rect>`; task 16.2), `hl` the highlight's own box: only a
popup box of a known icon size (`knownSize`) is a moved icon, as Save and XFDF export write
it. The highlight's own box (an unmoved comment, and every file before Phase 16) and the
larger popup windows other tools place, often in the page margin (Acrobat: 180 × 120 right of
the page), give `none` (the default place). Our writers have only ever given a **dragged**
comment's popup an icon-sized box, so its place is certain, on a default place too. -/
def iconFromPopup (qs : List Box) (popup : Box) (hl : Option Box) : Option Pt :=
  let isHl := hl.any fun h => nearPt (cornerOf popup) (cornerOf h) &&
    nearPt ⟨popup.urx, popup.lly⟩ ⟨h.urx, h.lly⟩
  if qs.isEmpty || !knownSize qs popup || isHl then none else some (cornerOf popup)

/-- Whether note `m` has an icon moved away from its default place (a quad-anchored note
whose icon the reader dragged, task 16.2; the shells then draw a dashed leader line from the
icon to the first quad). -/
def Mark.iconMoved (m : Mark) : Bool :=
  match m.kind with
  | .note _ (.quads (_ :: _) (some _)) => true
  | _ => false

/-- The `/QuadPoints` of a mark: per quad `x1 y1 x2 y2 x3 y3 x4 y4` = upper-left,
upper-right, lower-left, lower-right (the order PDF.js and Acrobat write and read). -/
def Mark.quadPoints (m : Mark) : List Rat :=
  m.quads.flatMap fun b => [b.llx, b.ury, b.urx, b.ury, b.llx, b.lly, b.urx, b.lly]

/-- The `/Rect` of the annotation (task 9.5b): the union of the quads, and for a note its
icon box (from the page layout). -/
def Mark.rect (icons : Icons) (m : Mark) : Option Box :=
  match m.kind with
  | .highlight qs => unionAll qs
  | .note _ _ => icons.get? m.id
  | _ => m.box

/-! ## Store -/

/-- The marks of one document: creation order (later marks are drawn on top) and the next
fresh id. -/
structure Store where
  /-- Marks, oldest first. -/
  marks : Array Mark := #[]
  /-- The id the next mark gets (larger than every id in `marks`). -/
  nextId : Nat := 1
  /-- Ids of the marks that are stored in the open file (read back on open or written by a
  save, task 9.5c). They are drawn by the renderer from their appearance streams (after an
  edit, from the viewer's preview of the next save, task 9.5g). -/
  saved : List Nat := []
  /-- The saved marks as they are in the file (task 9.5g: what edits are compared with). -/
  base : List Mark := []
  /-- Actual /Rect of saved /Text annotations, including legacy selection notes. -/
  savedRects : Icons := ∅
  deriving Inhabited

/-- Adds a mark of `kind` on `page` in `color`; returns the store and the new mark's id. -/
def Store.add (s : Store) (page : Nat) (color : Color) (kind : Kind) : Store × Nat :=
  ({ s with marks := s.marks.push ⟨s.nextId, page, color, kind⟩, nextId := s.nextId + 1 },
    s.nextId)

/-- The new mark gets the store's next id. -/
theorem Store.add_id (s : Store) (p : Nat) (c : Color) (k : Kind) :
    (s.add p c k).2 = s.nextId := rfl

/-- Adding a mark advances the next id, so ids are never reused. -/
theorem Store.add_next (s : Store) (p : Nat) (c : Color) (k : Kind) :
    (s.add p c k).1.nextId = s.nextId + 1 := rfl

/-- Adds a highlight over `quads`; `none` when there are no quads. -/
def Store.addHighlight (s : Store) (page : Nat) (color : Color) (quads : List Box) :
    Option (Store × Nat) :=
  if quads.isEmpty then none else some (s.add page color (.highlight quads))

/-- Adds a note with `text` at `anchor`. -/
def Store.addNote (s : Store) (page : Nat) (color : Color) (text : String) (anchor : Anchor) :
    Store × Nat :=
  s.add page color (.note text anchor)

/-- Whether page point `p` lies inside box `b` (borders included). -/
def boxHasPt (b : Box) (p : Pt) : Bool :=
  b.llx ≤ p.x && p.x ≤ b.urx && b.lly ≤ p.y && p.y ≤ b.ury

/-- Where a new note anchors (task 10.17). `sel` are the highlight boxes of the current text
selection on the page under `click` (empty: none). Without a click (Edit → Add note…, the
selection bubble's Add comment) a selection is commented on (`.quads sel`); with a click
(right-click → Add note…) the note goes at the clicked point unless the click is inside the
selection's boxes, so a note on an empty spot never becomes a comment on far-away text.
`none`: no selection and no click (the caller picks the window centre). -/
def noteAnchor (sel : List Box) (click : Option Pt) : Option Anchor :=
  match click with
  | none => if sel.isEmpty then none else some (.quads sel none)
  | some p => if sel.any (boxHasPt · p) then some (.quads sel none) else some (.point p)

private def isQuads : Option Anchor → Bool
  | some (.quads _ _) => true
  | _ => false

private def isPoint : Option Anchor → Bool
  | some (.point _) => true
  | _ => false

#guard isQuads (noteAnchor [⟨0, 0, 10, 10⟩] none)
#guard (noteAnchor [] none).isNone
#guard isQuads (noteAnchor [⟨0, 0, 10, 10⟩] (some ⟨5, 5⟩))
#guard isQuads (noteAnchor [⟨0, 0, 10, 10⟩, ⟨0, 20, 10, 30⟩] (some ⟨10, 25⟩))
#guard isPoint (noteAnchor [⟨0, 0, 10, 10⟩] (some ⟨50, 50⟩))
#guard isPoint (noteAnchor [⟨0, 0, 10, 10⟩, ⟨0, 20, 10, 30⟩] (some ⟨5, 15⟩))
#guard isPoint (noteAnchor [] (some ⟨5, 5⟩))

/-! ### Indexes (task 29.8a) -/

/-- An ordered index of a list of keys and values; the first entry of a key wins
(`firstOf_get?`). -/
def firstOf {κ β : Type} [Ord κ] (l : List (κ × β)) : Std.TreeMap κ β :=
  l.foldr (fun e t => t.insert e.1 e.2) ∅

/-- A look-up in the index is the look-up in the list. -/
theorem firstOf_get? {κ β : Type} [Ord κ] [BEq κ] [LawfulBEq κ] [Std.TransOrd κ]
    [Std.LawfulEqOrd κ] (l : List (κ × β)) (k : κ) : (firstOf l).get? k = l.lookup k := by
  induction l with
  | nil => simp [firstOf]
  | cons e l ih =>
    have h : firstOf (e :: l) = (firstOf l).insert e.1 e.2 := rfl
    rw [h, List.lookup_cons, ← ih]
    simp only [Std.TreeMap.get?_eq_getElem?, Std.TreeMap.getElem?_insert,
      Std.LawfulEqCmp.compare_eq_iff_eq]
    by_cases he : e.1 = k
    · simp [he]
    · have : (k == e.1) = false := by simpa using fun h => he h.symm
      simp [he, this]

/-- Looking up an element by its key finds the first element with that key. -/
theorem lookup_byKey {κ α : Type} [BEq κ] [LawfulBEq κ] (key : α → κ) (l : List α) (k : κ) :
    (l.map fun a => (key a, a)).lookup k = l.find? (key · == k) := by
  induction l with
  | nil => rfl
  | cons a l ih =>
    simp only [List.map_cons, List.lookup_cons, List.find?_cons, ih]
    rw [BEq.comm]

/-- Puts back a mark read from a file with its own id (task 9.5c): replaces a mark with the
same id, and keeps `nextId` above every id. -/
def Store.restore (s : Store) (m : Mark) : Store :=
  { s with marks := (s.marks.filter (·.id != m.id)).push m,
           nextId := max s.nextId (m.id + 1) }

/-- Of the marks `ms` those with no later mark of the same id, in order, and the ids of `ms`. -/
def lastById (ms : List Mark) : Std.TreeSet Nat × List Mark :=
  ms.foldr (fun m acc =>
    if acc.1.contains m.id then acc else (acc.1.insert m.id, m :: acc.2)) (∅, [])

/-- Restores the marks `ms` in one pass: the same store as `restore` for each of them in turn
(`Store.restoreAll_eq`), which filters the store per mark (task 29.8a). -/
def Store.restoreAll (s : Store) (ms : List Mark) : Store :=
  let (seen, kept) := lastById ms
  { s with marks := s.marks.filter (!seen.contains ·.id) ++ kept.toArray,
           nextId := ms.foldl (fun n m => max n (m.id + 1)) s.nextId }

/-- **Restoring all marks at once is restoring them one by one.** -/
theorem Store.restoreAll_eq (s : Store) (ms : List Mark) :
    s.restoreAll ms = ms.foldl Store.restore s := by
  induction ms generalizing s with
  | nil => cases s; simp [Store.restoreAll, lastById]
  | cons m ms ih =>
    rw [List.foldl_cons, ← ih]
    have h : lastById (m :: ms) = if (lastById ms).1.contains m.id then lastById ms
      else ((lastById ms).1.insert m.id, m :: (lastById ms).2) := rfl
    simp only [Store.restoreAll, h, Store.restore, List.foldl_cons]
    congr 1
    cases hc : (lastById ms).1.contains m.id
    · simp only [Bool.false_eq_true, ↓reduceIte, Array.filter_push, hc, Bool.not_false,
        Array.filter_filter]
      apply Array.ext'
      simp only [Std.TreeSet.contains_insert, Array.toList_append, Array.toList_filter,
        Array.toList_push, List.append_assoc, List.singleton_append]
      congr 1
      apply List.filter_congr; intro x _
      by_cases hx : m.id = x.id
      · simp [hx]
      · have h1 : (compare m.id x.id == Ordering.eq) = false := by
          rw [beq_eq_false_iff_ne, ne_eq, Nat.compare_eq_eq]; exact hx
        have h2 : (x.id != m.id) = true := by simpa using Ne.symm hx
        rw [h1, h2, Bool.false_or, Bool.and_true]
    · simp only [↓reduceIte, Array.filter_push, hc, Bool.not_true, Bool.false_eq_true,
        Array.filter_filter]
      congr 2
      funext x
      by_cases hx : x.id = m.id
      · simp [hx, hc]
      · simp [hx]

/-- Whether mark `id` is stored in the open file (task 9.5c). For many marks: `savedSet`. -/
def Store.isSaved (s : Store) (id : Nat) : Bool := s.saved.contains id

/-- The saved ids as an ordered set, for asking `isSaved` of many marks (task 29.8a). -/
def Store.savedSet (s : Store) : Std.TreeSet Nat := .ofList s.saved

/-- The set answers `isSaved`. -/
theorem Store.savedSet_contains (s : Store) (id : Nat) :
    s.savedSet.contains id = s.isSaved id := Std.TreeSet.contains_ofList

/-- The marks not yet stored in the file, oldest first (what Save writes, task 9.5c). -/
def Store.unsaved (s : Store) : List Mark :=
  let sv := s.savedSet
  (s.marks.filter (!sv.contains ·.id)).toList

/-- `Store.unsaved` by a scan of the saved ids per mark. -/
def Store.unsavedSpec (s : Store) : List Mark :=
  (s.marks.filter (!s.isSaved ·.id)).toList

/-- `unsaved` is its scanning definition. -/
theorem Store.unsaved_eq_spec (s : Store) : s.unsaved = s.unsavedSpec := by
  simp only [unsaved, unsavedSpec, savedSet_contains]

/-- The mark with id `id`. -/
def Store.find? (s : Store) (id : Nat) : Option Mark :=
  s.marks.find? (·.id == id)

/-- Whether two kinds agree in everything Save writes: a highlight's quads; a note's text,
quads, point and moved icon place (task 16.2: moving a note is a change); free text's text,
position, size and colour; ink's strokes, thickness, opacity and colour. -/
def Kind.same : Kind → Kind → Bool
  | .highlight a, .highlight b => a == b
  | .note t a, .note u b =>
    t == u && (match a, b with
      | .quads x i, .quads y j => x == y && i == j
      | .point p, .point q => p == q
      | _, _ => false)
  | .freeText t p z c, .freeText u q y d => t == u && p == q && z == y && c == d
  | .ink s w o c, .ink t v p d => s == t && w == v && o == p && c == d
  | _, _ => false

/-- Whether two marks are the same in everything Save writes (id, page, colour, kind with its
text, quads, position, strokes, sizes and colours). -/
def Mark.same (a b : Mark) : Bool :=
  a.id == b.id && a.page == b.page && a.color == b.color && a.kind.same b.kind

/-- Saved marks that differ from their state in the file (recoloured, text edited; 9.5g). -/
def Store.changedSaved (s : Store) : List Mark :=
  let sv := s.savedSet
  let base := firstOf (s.base.map fun b => (b.id, b))
  (s.marks.filter fun m => sv.contains m.id &&
    match base.get? m.id with
    | some b => !m.same b
    | none => false).toList

/-- `Store.changedSaved` by scans of the saved ids and of the file's marks per mark. -/
def Store.changedSavedSpec (s : Store) : List Mark :=
  (s.marks.filter fun m => s.isSaved m.id &&
    match s.base.find? (·.id == m.id) with
    | some b => !m.same b
    | none => false).toList

/-- `changedSaved` is its scanning definition. -/
theorem Store.changedSaved_eq_spec (s : Store) : s.changedSaved = s.changedSavedSpec := by
  simp only [changedSaved, changedSavedSpec, savedSet_contains, firstOf_get?, lookup_byKey]

/-- The ids of the store's marks as an ordered set (task 29.8a). -/
def Store.idSet (s : Store) : Std.TreeSet Nat := .ofList (s.marks.toList.map (·.id))

/-- The set tells whether `find?` finds a mark. -/
theorem Store.idSet_contains (s : Store) (id : Nat) :
    s.idSet.contains id = (s.find? id).isSome := by
  rw [Store.idSet, Std.TreeSet.contains_ofList, Store.find?, Bool.eq_iff_iff]
  simp [Array.find?_isSome]

/-- Ids of saved marks that were deleted (9.5g). -/
def Store.deletedSaved (s : Store) : List Nat :=
  let ids := s.idSet
  s.saved.filter (!ids.contains ·)

/-- `Store.deletedSaved` by a scan of the store per saved id. -/
def Store.deletedSavedSpec (s : Store) : List Nat :=
  s.saved.filter fun id => (s.find? id).isNone

/-- `deletedSaved` is its scanning definition. -/
theorem Store.deletedSaved_eq_spec (s : Store) : s.deletedSaved = s.deletedSavedSpec := by
  simp only [deletedSaved, deletedSavedSpec, idSet_contains]
  congr 1; funext id; cases s.find? id <;> rfl

/-- Whether there are unsaved changes: new marks, or saved marks changed or deleted (the
title's `*`, the prompt on close/quit/open). -/
def Store.dirty (s : Store) : Bool :=
  let sv := s.savedSet
  s.marks.any (!sv.contains ·.id) || !s.changedSaved.isEmpty || !s.deletedSaved.isEmpty

/-- `Store.dirty` from the scanning definitions. -/
def Store.dirtySpec (s : Store) : Bool :=
  s.marks.any (!s.isSaved ·.id) || !s.changedSavedSpec.isEmpty || !s.deletedSavedSpec.isEmpty

/-- `dirty` is its scanning definition. -/
theorem Store.dirty_eq_spec (s : Store) : s.dirty = s.dirtySpec := by
  simp only [dirty, dirtySpec, savedSet_contains, changedSaved_eq_spec, deletedSaved_eq_spec]

/-- The number of unsaved changes (new, changed and deleted marks). -/
def Store.pending (s : Store) : Nat :=
  s.unsaved.length + s.changedSaved.length + s.deletedSaved.length

/-- The store of the marks read back from a file (task 9.5c): each restored with its own id
(`restoreAll`, later duplicates of an id replace earlier ones), all of them saved. -/
def Store.load (ms : List Mark) : Store :=
  let s := ({} : Store).restoreAll ms
  { s with saved := (s.marks.map (·.id)).toList, base := s.marks.toList }

/-- `Store.load` by one `restore` per mark. -/
def Store.loadSpec (ms : List Mark) : Store :=
  let s := ms.foldl Store.restore {}
  { s with saved := (s.marks.map (·.id)).toList, base := s.marks.toList }

/-- `load` is its definition by `restore`. -/
theorem Store.load_eq_spec (ms : List Mark) : Store.load ms = Store.loadSpec ms := by
  simp only [load, loadSpec, restoreAll_eq]

/-- Whether `m` is a note anchored to exactly the quads `qs`, wherever its icon is (task
16.2: a moved comment keeps its tie). -/
def Mark.anchoredTo (qs : List Box) (m : Mark) : Bool :=
  match m.kind with
  | .note _ (.quads qs' _) => qs' == qs
  | _ => false

/-- The note of page `page` anchored to exactly the quads `qs` (the comment of a highlight
over `qs`, task 9.8), the newest first. -/
def Store.noteOn (s : Store) (page : Nat) (qs : List Box) : Option Nat :=
  ((s.marks.filter (·.page == page)).toList.reverse.find? (Mark.anchoredTo qs)).map (·.id)

/-- Removes the mark `id` (nothing when absent). -/
def Store.remove (s : Store) (id : Nat) : Store :=
  { s with marks := s.marks.filter (·.id != id) }

/-- Whether `m` is a highlight on page `page` over exactly the quads `qs` (for `qs` not empty). -/
def Mark.covers (page : Nat) (qs : List Box) (m : Mark) : Bool :=
  !m.isNote && m.page == page && m.quads == qs

/-- The first highlight of page `page` over exactly the quads `qs` in the order of the store, which
is the order of creation and of the file: the one that has the comment on them (task 29.8d). -/
def Store.highlightOn (s : Store) (page : Nat) (qs : List Box) : Option Nat :=
  (s.marks.toList.find? (Mark.covers page qs)).map (·.id)

/-- The comment of highlight `h` (task 9.5g): the newest note on its page anchored to exactly
its quads (`noteOn`), when its text is not empty. Save writes it into the highlight
(`/Contents` + `/Popup`, as pdf.js). A comment belongs to one highlight (`commentOf_unique`, task
29.8d): of several on the same quads the first one (`highlightOn`) has it and the others have none.
Before that each of them had it, and Save, which wrote it into each, refused its own file. -/
def Store.commentOf (s : Store) (h : Mark) : Option Mark :=
  if h.isNote || h.quads.isEmpty || s.highlightOn h.page h.quads != some h.id then none
  else
    match (s.noteOn h.page h.quads).bind s.find? with
    | some n => if n.text.isEmpty then none else some n
    | none => none

/-! #### The comments of all highlights at once (task 29.8a) -/

/-- The coordinates of a box as whole numbers: a key for the ordered indexes. -/
def boxKey (b : Box) : List Int :=
  [b.llx.num, b.llx.den, b.lly.num, b.lly.den, b.urx.num, b.urx.den, b.ury.num, b.ury.den]

/-- The key of the notes of page `page` anchored to exactly the quads `qs`. -/
def noteKey (page : Nat) (qs : List Box) : List Int := page :: qs.flatMap boxKey

/-- Different pages or quads have different keys. -/
theorem noteKey_inj {p q : Nat} {xs ys : List Box} (h : noteKey p xs = noteKey q ys) :
    p = q ∧ xs = ys := by
  simp only [noteKey, List.cons.injEq, Int.natCast_inj] at h
  refine ⟨h.1, ?_⟩
  obtain ⟨-, h⟩ := h
  induction xs generalizing ys with
  | nil => cases ys <;> simp_all [boxKey]
  | cons x xs ih =>
    cases ys with
    | nil => simp [boxKey] at h
    | cons y ys =>
      simp only [List.flatMap_cons, boxKey, List.cons_append, List.nil_append, List.cons.injEq,
        Int.natCast_inj] at h
      obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8, h⟩ := h
      rw [ih h]
      congr 1
      cases x; cases y
      simp only [Box.mk.injEq]
      exact ⟨Rat.ext h1 h2, Rat.ext h3 h4, Rat.ext h5 h6, Rat.ext h7 h8⟩

/-- `Store.commentOf` for many highlights: `Store.commentIndex` builds it in one pass. -/
structure CommentIndex where
  /-- By `noteKey`: the id of the first highlight over those quads (`Store.highlightOn`). -/
  highlights : Std.TreeMap (List Int) Nat
  /-- By `noteKey`: the id of the newest note on those quads (`Store.noteOn`). -/
  notes : Std.TreeMap (List Int) Nat
  /-- By id: the first mark with it (`Store.find?`). -/
  ids : Std.TreeMap Nat Mark

/-- The `CommentIndex` of a store. -/
def Store.commentIndex (s : Store) : CommentIndex where
  highlights := firstOf (s.marks.toList.filterMap fun m =>
    if m.isNote then none else some (noteKey m.page m.quads, m.id))
  notes := firstOf (s.marks.toList.reverse.filterMap fun m =>
    match m.kind with
    | .note _ (.quads qs _) => some (noteKey m.page qs, m.id)
    | _ => none)
  ids := firstOf (s.marks.toList.map fun m => (m.id, m))

/-- `Store.commentOf` from the index (`Store.commentIndex_commentOf`). -/
def CommentIndex.commentOf (ix : CommentIndex) (h : Mark) : Option Mark :=
  if h.isNote || h.quads.isEmpty ||
    ix.highlights.get? (noteKey h.page h.quads) != some h.id then none
  else
    match (ix.notes.get? (noteKey h.page h.quads)).bind ix.ids.get? with
    | some n => if n.text.isEmpty then none else some n
    | none => none

/-- The index by id answers `find?`. -/
theorem Store.commentIndex_find? (s : Store) (id : Nat) :
    (firstOf (s.marks.toList.map fun m => (m.id, m))).get? id = s.find? id := by
  rw [firstOf_get?, lookup_byKey, Store.find?, Array.find?_toList]

/-- The index by quads answers `noteOn`. -/
theorem Store.commentIndex_noteOn (s : Store) (page : Nat) (qs : List Box) :
    s.commentIndex.notes.get? (noteKey page qs) = s.noteOn page qs := by
  simp only [Store.commentIndex, firstOf_get?, Store.noteOn, Array.toList_filter,
    ← List.filter_reverse]
  induction s.marks.toList.reverse with
  | nil => rfl
  | cons m l ih =>
    rw [List.filterMap_cons, List.filter_cons]
    cases hk : m.kind with
    | note t a =>
      cases a with
      | quads qs' i =>
        simp only [List.lookup_cons]
        by_cases hp : m.page = page
        · by_cases hq : qs' = qs
          · subst hp hq; simp [Mark.anchoredTo, hk]
          · have : (noteKey page qs == noteKey m.page qs') = false := by
              simpa using fun h => hq (noteKey_inj h).2.symm
            rw [this, ih]
            simp [hp, Mark.anchoredTo, hk, hq]
        · have : (noteKey page qs == noteKey m.page qs') = false := by
              simpa using fun h => hp (noteKey_inj h).1.symm
          rw [this, ih]
          simp [hp]
      | point p =>
        have ha : m.anchoredTo qs = false := by simp [Mark.anchoredTo, hk]
        simp only [ih]
        cases m.page == page <;> simp [ha]
    | _ =>
      have ha : m.anchoredTo qs = false := by simp [Mark.anchoredTo, hk]
      simp only [ih]
      cases m.page == page <;> simp [ha]

/-- The index by quads answers `highlightOn`. -/
theorem Store.commentIndex_highlightOn (s : Store) (page : Nat) (qs : List Box) :
    s.commentIndex.highlights.get? (noteKey page qs) = s.highlightOn page qs := by
  simp only [Store.commentIndex, firstOf_get?, Store.highlightOn]
  induction s.marks.toList with
  | nil => rfl
  | cons m l ih =>
    rw [List.filterMap_cons, List.find?_cons]
    cases hn : m.isNote
    · simp only [Bool.false_eq_true, ↓reduceIte, List.lookup_cons]
      by_cases he : m.page = page ∧ m.quads = qs
      · obtain ⟨rfl, rfl⟩ := he; simp [Mark.covers, hn]
      · have h1 : (noteKey page qs == noteKey m.page m.quads) = false := by
          simpa using fun h => he ⟨(noteKey_inj h).1.symm, (noteKey_inj h).2.symm⟩
        have h2 : m.covers page qs = false := by
          simp only [Mark.covers, hn, Bool.not_false, Bool.true_and, Bool.and_eq_false_imp, beq_iff_eq,
            beq_eq_false_iff_ne, ne_eq]
          exact fun h1 h2 => he ⟨h1, h2⟩
        rw [h1, h2, ih]
    · have h2 : m.covers page qs = false := by simp [Mark.covers, hn]
      simp [h2, ih]

/-- **The index finds the same comments** as the scans of `Store.commentOf`. -/
theorem Store.commentIndex_commentOf (s : Store) : s.commentIndex.commentOf = s.commentOf := by
  funext h
  have hi : s.commentIndex.ids.get? = s.find? := funext (s.commentIndex_find?)
  unfold CommentIndex.commentOf Store.commentOf
  rw [commentIndex_noteOn, commentIndex_highlightOn, hi]

/-- Two marks of a list without repeated ids that have the same id are the same. -/
private theorem eq_of_id {l : List Mark} (hn : (l.map (·.id)).Nodup) {a b : Mark} (ha : a ∈ l)
    (hb : b ∈ l) (h : a.id = b.id) : a = b := by
  induction l with
  | nil => cases ha
  | cons m l ih =>
    simp only [List.map_cons, List.nodup_cons, List.mem_map, not_exists, not_and] at hn
    rcases List.mem_cons.1 ha with ha' | ha' <;> rcases List.mem_cons.1 hb with hb' | hb'
    · rw [ha', hb']
    · exact absurd (h.symm.trans (congrArg _ ha')) (hn.1 b hb')
    · exact absurd (h.trans (congrArg _ hb')) (hn.1 a ha')
    · exact ih hn.2 ha' hb'

/-- The colour a new comment on the quads of highlight `h` is made in: that of the highlight that will
have it (task 29.8d). -/
def Store.commentColor (s : Store) (h : Mark) : Color :=
  (((s.highlightOn h.page h.quads).bind s.find?).map (·.color)).getD h.color

/-- What the comment of a highlight is: a mark of the store, on the highlight's page and quads, and
the highlight is the first one there. -/
theorem Store.commentOf_some {s : Store} (hn : (s.marks.toList.map (·.id)).Nodup) {h c : Mark}
    (hc : s.commentOf h = some c) :
    c ∈ s.marks.toList ∧ c.page = h.page ∧ c.anchoredTo h.quads = true ∧
      s.highlightOn h.page h.quads = some h.id := by
  unfold Store.commentOf at hc
  split at hc
  · cases hc
  · next hcond =>
    split at hc
    · next n hb =>
      split at hc
      · cases hc
      · cases hc
        obtain ⟨i, hi, hf⟩ := Option.bind_eq_some_iff.1 hb
        obtain ⟨m, hm, rfl⟩ := Option.map_eq_some_iff.1 hi
        have h1 := List.mem_of_find?_eq_some hm
        simp only [List.mem_reverse, Array.toList_filter, List.mem_filter, beq_iff_eq] at h1
        have h2 := Array.mem_of_find?_eq_some hf
        have h3 := Array.find?_some hf
        have : c = m := eq_of_id hn (Array.mem_toList_iff.2 h2) h1.1 (by simpa using h3)
        subst this
        refine ⟨h1.1, h1.2, List.find?_some hm, ?_⟩
        simp only [Bool.or_eq_true, bne_iff_ne, ne_eq, not_or, Decidable.not_not] at hcond
        exact hcond.2
    · cases hc

/-- **A comment has one highlight** (task 29.8d): two marks with the same comment are the same mark.
So Save writes each comment once, and its check "mark N is in the written file 2 times" cannot meet
two highlights on one text. The ids of a store are distinct (`Store.add_next`, `Store.restore`). -/
theorem Store.commentOf_unique {s : Store} (hn : (s.marks.toList.map (·.id)).Nodup)
    {g h c d : Mark} (hg : s.commentOf g = some c) (hh : s.commentOf h = some d)
    (he : c.id = d.id) : g.id = h.id := by
  obtain ⟨hc, hc1, hc2, hc3⟩ := Store.commentOf_some hn hg
  obtain ⟨hd, hd1, hd2, hd3⟩ := Store.commentOf_some hn hh
  obtain rfl := eq_of_id hn hc hd he
  have hq (qs qs' : List Box) (h1 : c.anchoredTo qs = true) (h2 : c.anchoredTo qs' = true) :
      qs = qs' := by
    unfold Mark.anchoredTo at h1 h2
    split at h1
    · next hk => simp only [hk, beq_iff_eq] at h1 h2; exact h1.symm.trans h2
    · cases h1
  rw [← hc1, hq _ _ hc2 hd2, hd1] at hc3
  exact Option.some.inj (hc3.symm.trans hd3)

/-- The comment notes of the store, by page and id, each with the colour of its highlight. -/
def Store.commentColors (s : Store) : Std.TreeMap (List Nat) Color :=
  let ix := s.commentIndex
  firstOf (s.marks.toList.filterMap fun h =>
    if h.isNote then none else (ix.commentOf h).map fun c => ([h.page, c.id], h.color))

/-- What the index of comments holds, in terms of `commentOf`. -/
theorem Store.commentColors_get? (s : Store) (page id : Nat) :
    s.commentColors.get? [page, id] = ((s.marks.toList.filter (!·.isNote)).find? fun h =>
      h.page == page && ((s.commentOf h).map (·.id)) == some id).map (·.color) := by
  simp only [Store.commentColors, firstOf_get?, commentIndex_commentOf]
  induction s.marks.toList with
  | nil => rfl
  | cons h l ih =>
    rw [List.filterMap_cons, List.filter_cons]
    cases hn : h.isNote
    · cases hc : s.commentOf h with
      | none => simp [hc, ih]
      | some c =>
        by_cases he : h.page = page ∧ c.id = id
        · obtain ⟨rfl, rfl⟩ := he; simp [hc]
        · have : ([page, id] == [h.page, c.id]) = false := by
            simp only [beq_eq_false_iff_ne, ne_eq, List.cons.injEq, and_true]
            exact fun h => he ⟨h.1.symm, h.2.symm⟩
          have h2 : (h.page == page && some c.id == some id) = false := by
            simpa using he
          simp only [Bool.false_eq_true, ↓reduceIte, Option.map_some, List.lookup_cons, this,
            Bool.not_false, List.find?_cons, hc, h2, ih]
    · simp [ih]

/-- Whether note `m` is the comment of a highlight of the store (`commentOf`). For many marks:
`Store.markFacts`. -/
def Store.isComment (s : Store) (m : Mark) : Bool :=
  m.isNote && s.commentColors.contains [m.page, m.id]

/-- `Store.isComment` by a scan of the highlights, each with a scan for its comment. -/
def Store.isCommentSpec (s : Store) (m : Mark) : Bool :=
  m.isNote && s.marks.any fun h => !h.isNote && h.page == m.page &&
    ((s.commentOf h).map (·.id)) == some m.id

/-- `isComment` is its scanning definition. -/
theorem Store.isComment_eq_spec (s : Store) (m : Mark) :
    s.isComment m = s.isCommentSpec m := by
  simp only [Store.isComment, Store.isCommentSpec,
    Std.TreeMap.contains_eq_isSome_getElem?, ← Std.TreeMap.get?_eq_getElem?,
    Store.commentColors_get?]
  congr 1
  rw [Option.isSome_map, Bool.eq_iff_iff, ← Array.any_toList]
  simp only [List.find?_isSome, List.any_eq_true, List.mem_filter, Bool.and_eq_true, and_assoc]

/-- What drawing or listing marks asks of each of them, computed once for all (task 29.8a). -/
structure MarkFacts where
  /-- `Store.savedSet`. -/
  saved : Std.TreeSet Nat
  /-- `Store.commentColors`. -/
  comments : Std.TreeMap (List Nat) Color

/-- The facts of the marks of a store. -/
def Store.markFacts (s : Store) : MarkFacts := ⟨s.savedSet, s.commentColors⟩

/-- `Store.isSaved` from the facts. -/
def MarkFacts.isSaved (f : MarkFacts) (id : Nat) : Bool := f.saved.contains id

/-- `Store.isComment` from the facts. -/
def MarkFacts.isComment (f : MarkFacts) (m : Mark) : Bool :=
  m.isNote && f.comments.contains [m.page, m.id]

/-- The facts tell which marks are saved. -/
theorem Store.markFacts_isSaved (s : Store) (id : Nat) :
    s.markFacts.isSaved id = s.isSaved id := s.savedSet_contains id

/-- The facts tell which notes are comments. -/
theorem Store.markFacts_isComment (s : Store) (m : Mark) :
    s.markFacts.isComment m = s.isComment m := rfl

/-- Changes the colour of mark `id`. -/
def Store.recolor (s : Store) (id : Nat) (c : Color) : Store :=
  { s with marks := s.marks.map fun m => if m.id == id then { m with color := c } else m }

/-- Removes mark `id` and, for a highlight, its comment (`noteOn`; task 9.5g: deleting a
highlight deletes its comment note / popup). While another highlight lies on the same quads the
comment stays: it is a comment on that text, and the first highlight that is left has it
(`commentOf`, task 29.8d); when it had been the comment of the removed one, it takes the colour of the
new one, as Save writes it (`Save.normalize`). -/
def Store.removeWithComment (s : Store) (id : Nat) : Store :=
  match s.find? id with
  | some m =>
    if m.isNote || m.quads.isEmpty then s.remove id
    else
      let left := s.remove id
      match left.marks.find? (Mark.covers m.page m.quads) with
      | some h =>
        match left.commentOf h with
        | some c => if (s.commentOf m).isSome then left.recolor c.id h.color else left
        | none => left
      | none =>
        match s.noteOn m.page m.quads with
        | some n => left.remove n
        | none => left
  | none => s

-- Two highlights and a comment on one text (task 29.8d): the first has the comment, in its colour;
-- when it is deleted the second one has it; the comment goes with the last one. Undo is the store
-- before, so it gives the comment back to the first.
#guard
  let q : List Box := [⟨100, 700, 160, 710⟩]
  let s := ((({} : Store).add 0 .yellow (.highlight q)).1.add 0 .green (.highlight q)).1
  let s := (s.addNote 0 .yellow "c" (.quads q none)).1
  let owner (s : Store) := (s.marks.toList.filter fun m => (s.commentOf m).isSome).map (·.id)
  let ids (s : Store) := s.marks.toList.map (·.id)
  let color (s : Store) := (s.find? 3).map (·.color)
  let s1 := s.removeWithComment 1
  let s2 := s.removeWithComment 2
  owner s == [1] && color s == some .yellow && ids s1 == [2, 3] && owner s1 == [2] &&
    color s1 == some .green && ids s2 == [1, 3] && owner s2 == [1] &&
    ids (s1.removeWithComment 2) == [] && ids (s2.removeWithComment 1) == []

/-- What closing a note's popup without its Save button does (task 9.r12). -/
inductive Unsaved where
  /-- Keep the note as stored; the popup's edits are discarded. -/
  | keep
  /-- Save the popup's text into the note (the Save path). -/
  | save (text : String)
  /-- Remove the note (the popup's Delete path; a highlight's comment goes, the highlight stays). -/
  | delete
  deriving DecidableEq, Repr

/-- Why a note editor closed without an explicit Save (D24). -/
inductive CloseKind where
  /-- Cancel, Escape, ⌘. or the window's close button. -/
  | cancel
  /-- The user clicked elsewhere or opened another editor. -/
  | away
  deriving DecidableEq, Repr

/-- Preserve existing text on either close. Only an incidental dismissal can commit
a typed draft to a note without stored text (D24, amending 9.r12). -/
def Store.onUnsavedClose (s : Store) (id : Nat) (kind : CloseKind) (shown : String) : Unsaved :=
  match s.find? id with
  | some m =>
    if !m.isNote || !m.text.trimAscii.isEmpty then .keep
    else if kind == .cancel || shown.trimAscii.isEmpty then .delete
    else .save shown
  | none => .keep

/-- Replaces the text of note or free text `id` (other marks are left alone). -/
def Store.setText (s : Store) (id : Nat) (t : String) : Store :=
  { s with marks := s.marks.map fun m =>
      if m.id == id then
        match m.kind with
        | .note _ a => { m with kind := .note t a }
        | .freeText _ p z c => { m with kind := .freeText t p z c }
        | _ => m
      else m }

/-- Changes mark `id` with `f` on its kind. -/
def Store.mapKind (s : Store) (id : Nat) (f : Kind → Kind) : Store :=
  { s with marks := s.marks.map fun m => if m.id == id then { m with kind := f m.kind } else m }

/-- Sets the colour of free text or ink `id`. -/
def Store.setRgb (s : Store) (id : Nat) (c : Rgb) : Store :=
  s.mapKind id fun
    | .freeText t p z _ => .freeText t p z c
    | .ink ss w o _ => .ink ss w o c
    | k => k

/-- Sets the font size of free text `id`, or the thickness of ink `id`. -/
def Store.setSize (s : Store) (id : Nat) (n : Nat) : Store :=
  s.mapKind id fun
    | .freeText t p _ c => .freeText t p n c
    | .ink ss _ o c => .ink ss n o c
    | k => k

/-- Sets the opacity (percent) of ink `id`. -/
def Store.setOpacity (s : Store) (id : Nat) (o : Nat) : Store :=
  s.mapKind id fun
    | .ink ss w _ c => .ink ss w o c
    | k => k

/-- **Whether a new stroke joins mark `id`** (task 28.2, D28 (1); the one rule of both
shells): `id` is an ink mark of page `page`, not yet saved in the file, whose thickness,
opacity (percent) and colour equal the pen's `width`, `opacity` and `rgb`. Otherwise, also for
an unknown or deleted `id`, the stroke starts a new mark. `id` is the drawing session's mark;
a stroke that joins is appended with `Store.addStroke`. -/
def Store.inkJoins (s : Store) (id page width opacity : Nat) (rgb : Rgb) : Bool :=
  match s.find? id with
  | some { page := p, kind := .ink _ w o c, .. } =>
    p == page && !s.isSaved id && w == width && o == opacity && c == rgb
  | _ => false

/-- Appends a stroke to ink `id` (task 9.9). Whether a new stroke belongs to the mark is
`Store.inkJoins`. -/
def Store.addStroke (s : Store) (id : Nat) (st : List Pt) : Store :=
  s.mapKind id fun
    | .ink ss w o c => .ink (ss ++ [st]) w o c
    | k => k

/-- Moves free text or ink `id` by `(dx, dy)` page units. -/
def Store.translate (s : Store) (id : Nat) (dx dy : Rat) : Store :=
  let mv (p : Pt) : Pt := ⟨p.x + dx, p.y + dy⟩
  s.mapKind id fun
    | .freeText t p z c => .freeText t (mv p) z c
    | .ink ss w o c => .ink (ss.map (·.map mv)) w o c
    | k => k

/-- The marks of page `p`, oldest first. -/
def Store.onPage (s : Store) (p : Nat) : List Mark :=
  (s.marks.filter (·.page == p)).toList

/-- **The icon boxes of a page** (D28 (4)). The notes whose place is given come first, whatever
their age: notes at a point (`Mark.pointIcon`), dragged icons (`Mark.draggedIcon`) and the
explicit rectangles `fixed` (saved icons as the renderer draws them; none for the layout of a
new save). They stay where they are, also over each other. `fixed` gives a dragged icon its
box only while the icon is still at that box's corner, so an icon saved with another side
(14 units before D28) is drawn as saved until it is dragged. Then the other text notes in
creation order, each at its default place (`endIcon`) or the nearest free one of its row
(`freeX`). In a row without a free place an icon stays at its default place, inside the page
and over others. A note whose anchor has no boxes gets no icon.

Only the first `roomNotes` notes of the page make room for each other. The work per such note is
linear in the number of their distinct boxes (equal ones are kept once), plus sorting those of
its row; every later note costs a constant. -/
def Store.icons (s : Store) (pb : Box) (page : Nat)
    (fixed : Mark → Option Box := fun _ => none) : Icons :=
  let pb := tameBox pb
  let (first, later) :=
    (((s.onPage page).filter (·.isNote)).mergeSort (fun a b => a.id ≤ b.id)).splitAt roomNotes
  let fixed (m : Mark) : Option Box := (fixed m).map tameBox
  let given (m : Mark) : Option Box := match m.kind with
    | .note _ (.point _) => m.pointIcon pb
    | .note _ (.quads _ (some p)) =>
      match fixed m with
      | some r => if nearPt (cornerOf r) p then some r else m.draggedIcon pb
      | none => m.draggedIcon pb
    | .note _ (.quads _ none) => fixed m
    | _ => none
  let alone := later.foldl (fun (icons : Icons) m =>
    match given m <|> m.defaultIcon pb with
    | some b => icons.insert m.id b
    | none => icons) ∅
  let (icons, taken, wants) := first.foldl (fun (icons, taken, wants) m =>
    match given m with
    | some b => (icons.insert m.id b, taken.insert b, wants)
    | none => match m.defaultIcon pb with
      | some b => (icons, taken, (m.id, b) :: wants)
      | none => (icons, taken, wants)) (alone, ([] : List Box), ([] : List (Nat × Box)))
  placeIcons pb icons taken wants.reverse

/-- Screen geometry reserves the rectangles that the renderer draws from the file. -/
def Store.screenIcons (s : Store) (pb : Box) (page : Nat) : Icons :=
  s.icons pb page fun m => s.savedRects.get? m.id

/-- Compute a layout once per page of the document for bulk export. For screen display
and previews, supply the saved rectangles. Sort by stable id since reopening inserts each
comment immediately after its parent highlight, regardless of creation order. -/
def Store.allIcons (s : Store) (box : Nat → Box) (fixed : Icons := ∅) : Icons := Id.run do
  let pages := Core.Write.Annots.bucketsBy (·.page) (s.marks.toList.filter (·.isNote))
  let mut result : Icons := ∅
  for (page, notes) in pages do
    let sub : Store := { marks := notes.reverse.toArray }
    for (id, rect) in sub.icons (box page) page (fun m => fixed.get? m.id) do
      result := result.insert id rect
  return result

/-- `Store.allIcons` with the notes of a page collected in an array, which is copied for each of
them. -/
def Store.allIconsSpec (s : Store) (box : Nat → Box) (fixed : Icons := ∅) : Icons := Id.run do
  let mut pages : Std.TreeMap Nat (Array Mark) := ∅
  for m in s.marks do
    if m.isNote then pages := pages.insert m.page ((pages.getD m.page #[]).push m)
  let mut result : Icons := ∅
  for (page, notes) in pages do
    let sub : Store := { marks := notes }
    for (id, rect) in sub.icons (box page) page (fun m => fixed.get? m.id) do
      result := result.insert id rect
  return result

/-- The notes of each page, collected as `Store.allIconsSpec` does. -/
private def notePages (l : List Mark) : Std.TreeMap Nat (Array Mark) :=
  l.foldl (fun pages m =>
    if m.isNote then pages.insert m.page ((pages.getD m.page #[]).push m) else pages) ∅

/-- The pages with their notes are the same either way. -/
private theorem notePages_equiv (l : List Mark) :
    (notePages l).toList = ((Core.Write.Annots.bucketsBy (·.page) (l.filter (·.isNote))).map
      fun _ ns => ns.reverse.toArray).toList := by
  apply Std.TreeMap.Equiv.toList_eq
  apply Std.TreeMap.Equiv.of_forall_constGet?_eq
  intro p
  suffices h : ∀ (a : Std.TreeMap Nat (Array Mark)) (b : Std.TreeMap Nat (List Mark)),
      (∀ p : Nat, a[p]? = b[p]?.map fun ns => ns.reverse.toArray) →
      ∀ p : Nat, (l.foldl (fun pages m => if m.isNote then
          pages.insert m.page ((pages.getD m.page #[]).push m) else pages) a)[p]? =
        ((l.filter (·.isNote)).foldl (fun b a => b.insert a.page (a :: b.getD a.page [])) b)[p]?.map
          fun ns => ns.reverse.toArray by
    rw [Std.TreeMap.getElem?_map]
    exact h ∅ ∅ (by simp) p
  clear p
  induction l with
  | nil => intro a b h; exact h
  | cons m l ih =>
    intro a b h
    rw [List.foldl_cons, List.filter_cons]
    split
    · rw [List.foldl_cons]
      apply ih
      intro q
      simp only [Std.TreeMap.getElem?_insert, Std.TreeMap.getD_eq_getD_getElem?, h]
      split
      · cases b[m.page]? <;> simp
      · rfl
    · exact ih a b h

/-- `allIcons` is its definition with arrays. -/
theorem Store.allIcons_eq_spec (s : Store) (box : Nat → Box) (fixed : Icons) :
    s.allIcons box fixed = s.allIconsSpec box fixed := by
  have h1 : s.allIconsSpec box fixed = Id.run (do
      let mut result : Icons := ∅
      for (page, notes) in notePages s.marks.toList do
        let sub : Store := { marks := notes }
        for (id, rect) in sub.icons (box page) page (fun m => fixed.get? m.id) do
          result := result.insert id rect
      return result) := by
    have h (l : List Mark) (a : Std.TreeMap Nat (Array Mark)) :
        forIn (m := Id) l a (fun m r => if m.isNote = true then
            pure (ForInStep.yield (r.insert m.page ((r.getD m.page #[]).push m)))
          else pure (ForInStep.yield r)) =
        pure (l.foldl (fun pages m => if m.isNote then
          pages.insert m.page ((pages.getD m.page #[]).push m) else pages) a) := by
      induction l generalizing a with
      | nil => rfl
      | cons m l ih => rw [List.forIn_cons, List.foldl_cons]; split <;> simp [ih]
    unfold allIconsSpec notePages
    simp only [← Array.forIn_toList, h, pure_bind]
  rw [h1]
  unfold allIcons
  simp only [Std.TreeMap.forIn_eq_forIn_toList, notePages_equiv, Std.TreeMap.toList_map,
    List.forIn_map]

/-- Whether box `b` contains the point `p` (borders included). -/
def Box.contains (b : Box) (p : Pt) : Bool :=
  decide (b.llx ≤ p.x) && decide (p.x ≤ b.urx) && decide (b.lly ≤ p.y) && decide (p.y ≤ b.ury)

/-- The topmost mark of page `page` under the page point `pt` (page box `pb` for note icons):
note icons first (they are drawn above the highlights), then quads, later marks before
earlier ones; on the quads of a highlight with a comment (a note anchored to the same quads)
the highlight. -/
def Store.hitAt (s : Store) (pb : Box) (page : Nat) (pt : Pt) : Option Nat :=
  let ms := (s.onPage page).reverse
  let icons := s.screenIcons pb page
  let icon := ms.find? fun m =>
    (icons.get? m.id).any (Box.contains · pt) || m.box.any (Box.contains · pt)
  let quad := ms.find? fun m => m.quads.any (Box.contains · pt)
  -- On the quads of a commented highlight (a note anchored to exactly its quads, task 9.8)
  -- the highlight wins; the comment is reached through its icon.
  let quad := quad.map fun m =>
    if m.isNote then (ms.find? fun h => !h.isNote && h.quads == m.quads).getD m else m
  (icon <|> quad).map (·.id)

/-! ## The readers' annotation cap when a mark is added (tasks 13.42, 13.59, 29.11) -/

/-- **How many elements of the pages' annotation lists Save writes** for the marks of the store
(`Save.edits`, `Core.Write.Annots.writeEdits`), by page: a highlight with a comment has 2 (itself and
its popup, rule A3), its comment none of its own, every other mark 1. -/
def Store.slotsByPage (s : Store) : Std.TreeMap Nat Nat :=
  let ix := s.commentIndex
  let comments := s.commentColors
  s.marks.foldl (fun t m =>
    let k := if m.isNote then (if comments.contains [m.page, m.id] then 0 else 1)
      else if (ix.commentOf m).isSome then 2 else 1
    t.insert m.page (t.getD m.page 0 + k)) ∅

/-- The first of the `pages` that would hold more annotations than readers look at
(`Core.Write.Annots.fitsCap`, the writer's own arithmetic, rule A16), with their number: those the
store writes (`slotsByPage`) and the `others` of the file, which it does not. -/
def Store.overCap (s : Store) (others : Nat → Nat) (pages : List Nat) : Option (Nat × Nat) :=
  let t := s.slotsByPage
  pages.findSome? fun p =>
    let n := t.getD p 0
    if Core.Write.Annots.fitsCap (others p) n then none else some (p, others p + n)

/-- The pages of the marks with the ids `ids`, each once, in order. -/
def Store.pagesOf (s : Store) (ids : List Nat) : List Nat :=
  let ids : Std.TreeSet Nat := .ofList ids
  (s.marks.foldl (fun (t : Std.TreeSet Nat) m =>
    if ids.contains m.id then t.insert m.page else t) ∅).toList

/-- **The check after adding marks**, the same for both viewers (task 29.11): `s` is the store with
the added marks `ids`, `others` the annotations of the file on a page that the store does not write
(from the document facts, `Worker.Serve.Others`). `none` when every page that got a mark stays under the
readers' cap, else why the marks are not added; the caller then keeps the store it had. Without it
the reader learned only from Save that the marks cannot be written. A page whose marks are only
changed or deleted is not looked at. -/
def Store.capCheck (s : Store) (others : Nat → Nat) (ids : List Nat) : Option String :=
  (s.overCap others (s.pagesOf ids)).map fun (p, n) =>
    s!"page {p + 1} would hold {n} annotations, more than the {Core.Annot.maxAnnots} a PDF reader \
      here looks at"

/-- A store of `n` highlights on page 0 (for the guards below). -/
private def capStore (n : Nat) : Store :=
  (List.range n).foldl (fun s (i : Nat) =>
    (s.add 0 .yellow (.highlight [⟨(i : Rat), 0, (i : Rat) + 1, 1⟩])).1) {}

-- A highlight with its comment takes two places, the comment none of its own, a free note one; an
-- empty note on the quads is no comment and is written on its own.
#guard
  let s := (((capStore 1).addNote 0 .green "hi" (.quads [⟨0, 0, 1, 1⟩] none)).1.addNote 0 .green
    "free" (.point ⟨5, 50⟩)).1
  let e := ((capStore 1).addNote 0 .green "" (.quads [⟨0, 0, 1, 1⟩] none)).1
  -- a second highlight on the same quads has no popup
  let two := (s.add 0 .red (.highlight [⟨0, 0, 1, 1⟩])).1
  s.slotsByPage.toList == [(0, 3)] && e.slotsByPage.toList == [(0, 2)] &&
    two.slotsByPage.toList == [(0, 4)]
-- With 4,090 others six marks fit and the seventh does not; a page without an added mark is not
-- looked at.
#guard (capStore 6).capCheck (fun _ => 4090) [6] == none &&
  (capStore 7).capCheck (fun _ => 4090) [7] ==
    some "page 1 would hold 4097 annotations, more than the 4096 a PDF reader here looks at" &&
  (capStore 7).capCheck (fun p => if p == 0 then 5000 else 4095) [] == none &&
  ((capStore 7).add 1 .red (.highlight [⟨0, 0, 1, 1⟩])).1.capCheck
    (fun p => if p == 0 then 5000 else 4095) [8] == none
#guard ((capStore 3).add 2 .yellow (.highlight [⟨0, 0, 1, 1⟩])).1.pagesOf [4, 1, 2, 9] == [0, 2]

/-! ## Moving notes (task 16.2) -/

/-- The store with note `id`'s icon back on its default place (`icon := none` for a text
note; other marks unchanged). -/
def Store.unmoved (s : Store) (id : Nat) : Store :=
  s.mapKind id fun
    | .note t (.quads qs _) => .note t (.quads qs none)
    | k => k

/-- Where note `id`'s icon is now on page box `pb` (`screenIcons`: as drawn, so after the
clamp into the page, and a legacy saved icon at its `/Rect`) and the upper-left corner of its
default place (the one `Store.icons` gives it unmoved; `none` for a point note or a missing
id). -/
def Store.iconPlace (s : Store) (pb : Box) (id : Nat) : Option Box × Option Pt :=
  match s.find? id with
  | some m => ((s.screenIcons pb m.page).get? id,
      (((s.unmoved id).icons pb m.page).get? id).map cornerOf)
  | none => (none, none)

/-- Moves the icon of note `m` by `(dx, dy)` page units from its current box `cur` on page
box `pb` (see `Store.moveNote`): the new corner is clamped into the page, with the note's own
side (`iconAtSide`; `noteSize` for a note at a point), so the stored place is the one drawn
and saved. A text note whose icon lands on its default place `home` (within `placeTol`: a
saved icon's corner is rounded) gets `icon := none` again, so moving a note there and back
leaves it as it was. -/
def Mark.moveIcon (pb : Box) (cur : Option Box) (home : Option Pt) (dx dy : Rat) (m : Mark) :
    Mark :=
  match cur, m.kind with
  | some ib, .note t (.point _) =>
    { m with kind := .note t (.point (cornerOf (iconAt pb (ib.llx + dx) (ib.ury + dy)))) }
  | some ib, .note t (.quads qs _) =>
    let side := ((endBox qs).map iconSide).getD noteSize
    let p : Pt := cornerOf (iconAtSide pb side (ib.llx + dx) (ib.ury + dy))
    { m with kind := .note t (.quads qs (if home.any (nearPt p) then none else some p)) }
  | _, _ => m

/-- Moves note `id` by `(dx, dy)` page units (task 16.2, dragging its icon): the new upper-left
corner is the icon's current corner on page box `pb` (`iconPlace`, after the clamp into the
page — an icon stuck at the edge answers the drag at once) plus the delta. A point note moves
its point; a text note keeps its quads (and so its tie to a highlight, `noteOn`) and moves
only its icon, for which the page layout then makes room (`Store.icons`). Other marks, and a note
without an icon, are left alone. -/
def Store.moveNote (s : Store) (pb : Box) (id : Nat) (dx dy : Rat) : Store :=
  let pl := s.iconPlace pb id
  { s with marks := s.marks.map fun m => if m.id == id then m.moveIcon pb pl.1 pl.2 dx dy else m }

/-- **Moving an icon keeps what ties the note** (task 16.2): its id, page, colour, kind (a
note stays a note), quads and text. -/
theorem Mark.moveIcon_keeps (pb : Box) (cur : Option Box) (home : Option Pt) (dx dy : Rat)
    (m : Mark) :
    (m.moveIcon pb cur home dx dy).id = m.id ∧ (m.moveIcon pb cur home dx dy).page = m.page ∧
    (m.moveIcon pb cur home dx dy).color = m.color ∧
    (m.moveIcon pb cur home dx dy).isNote = m.isNote ∧
    (m.moveIcon pb cur home dx dy).quads = m.quads ∧
    (m.moveIcon pb cur home dx dy).text = m.text := by
  unfold Mark.moveIcon
  split <;> simp_all [Mark.quads, Mark.text, Mark.isNote]

/-- **Only notes move**: `moveIcon` leaves a highlight, free text or ink unchanged. -/
theorem Mark.moveIcon_not_note (pb : Box) (cur : Option Box) (home : Option Pt) (dx dy : Rat)
    (m : Mark) (h : m.isNote = false) : m.moveIcon pb cur home dx dy = m := by
  unfold Mark.moveIcon
  split <;> simp_all [Mark.isNote]

/-- `moveNote` changes no mark other than `id`, and keeps every mark's id (so the store's
order, the ids and `nextId` stay). -/
theorem Store.moveNote_ids (s : Store) (pb : Box) (id : Nat) (dx dy : Rat) :
    (s.moveNote pb id dx dy).marks.map (·.id) = s.marks.map (·.id) ∧
    (s.moveNote pb id dx dy).nextId = s.nextId := by
  refine ⟨?_, rfl⟩
  simp only [Store.moveNote, Array.map_map]
  congr 1
  funext m
  simp only [Function.comp]
  split
  · exact (Mark.moveIcon_keeps pb _ _ dx dy m).1
  · rfl

/-- **Moving a non-note is the identity**: when no mark `id` is a note, `moveNote` leaves
the store as it was. -/
theorem Store.moveNote_not_note (s : Store) (pb : Box) (id : Nat) (dx dy : Rat)
    (h : ∀ m ∈ s.marks, m.id = id → m.isNote = false) : s.moveNote pb id dx dy = s := by
  cases s with
  | mk marks nextId saved base savedRects =>
    simp only [Store.moveNote, Store.mk.injEq, and_true]
    conv => rhs; rw [← Array.map_id marks]
    apply Array.map_congr_left
    intro m hm
    split
    · next he => exact Mark.moveIcon_not_note pb _ _ dx dy m (h m hm (by simpa using he))
    · rfl

/-- **A moved comment keeps its tie** (Decisions 16.1(a)): `noteOn` (and so `commentOf`,
`isComment` and `removeWithComment`'s choice of comment) is unchanged by `moveNote`. -/
theorem Store.moveNote_noteOn (s : Store) (pb : Box) (id : Nat) (dx dy : Rat) (page : Nat)
    (qs : List Box) : (s.moveNote pb id dx dy).noteOn page qs = s.noteOn page qs := by
  let pl := s.iconPlace pb id
  have ha (m : Mark) : (m.moveIcon pb pl.1 pl.2 dx dy).anchoredTo qs = m.anchoredTo qs := by
    unfold Mark.moveIcon
    split <;> simp_all [Mark.anchoredTo]
  have hk := fun m => Mark.moveIcon_keeps pb pl.1 pl.2 dx dy m
  let f : Mark → Mark := fun m => if m.id == id then m.moveIcon pb pl.1 pl.2 dx dy else m
  have hf (m : Mark) : (f m).anchoredTo qs = m.anchoredTo qs ∧ (f m).page = m.page ∧
      (f m).id = m.id := by
    simp only [f]; split
    · exact ⟨ha m, (hk m).2.1, (hk m).1⟩
    · exact ⟨rfl, rfl, rfl⟩
  show (((s.marks.map f).filter (·.page == page)).toList.reverse.find? (Mark.anchoredTo qs)).map
      (·.id) = _
  have hp : ((·.page == page) ∘ f) = (·.page == page) := funext fun m => by
    simp [Function.comp, (hf m).2.1]
  have hq : (Mark.anchoredTo qs ∘ f) = Mark.anchoredTo qs := funext fun m => (hf m).1
  have hi : ((·.id) ∘ f) = (·.id) := funext fun m => (hf m).2.2
  simp only [Store.noteOn, Array.filter_map, hp, Array.toList_map, ← List.map_reverse,
    List.find?_map, hq, Option.map_map, hi]

/-! ## Which icons of a file were dragged

A file gives every `/Text` icon a box, but not whether the reader dragged it there. The
default place of a note depends on the other icons of its page, and so on which of *those*
were dragged. `settle` finds a choice under which the layout puts every icon exactly where the
file has it. -/

/-- One icon of a page for `settle`. -/
private structure Spot where
  /-- Key of the note. -/
  key : Nat
  /-- Its default box, before other icons are looked at. -/
  want : Box
  /-- The box the file has it at; `none` for a note known to be unmoved whose place the file
  does not have (an unmoved comment, an icon of an older build). -/
  saved : Option Box
  /-- Whether it may be unmoved (as an answer of `settle`: whether it is). `false` for notes at
  a point and icons known to be dragged. -/
  free : Bool

/-- Whether an icon at `b` is where the file has it, `a` (icons of the same side). -/
private def sits (a b : Box) : Bool := nearRat a.llx b.llx && nearRat a.ury b.ury

/-- Whether the layout with exactly the `free` icons unmoved puts each of them where the file
has it. -/
private def fits (pb : Box) (ss : List Spot) : Bool :=
  let icons := placeIcons pb ∅ (ss.filterMap fun s => if s.free then none else s.saved)
    (ss.filterMap fun s => if s.free || s.saved.isNone then some (s.key, s.want) else none)
  ss.all fun s => !s.free ||
    (match s.saved, icons.get? s.key with
      | some a, some b => sits a b
      | _, _ => false)

/-- First step of `settle`: an icon stays `free` when its saved box is the first free place
from its default one with *all other* icons of the file as obstacles, and overlaps none of
them. An icon that was never dragged passes: the icons placed after it, which the original
layout did not know yet, keep clear of it. A dragged icon passes only when it was dropped
exactly on such a place. -/
private def candidates (pb : Box) (ss : List Spot) : List Spot :=
  let boxes := ss.filterMap fun s => s.saved.map (s.key, ·)
  let all := boxes.map (·.2)
  -- `low`: the places of the icons so far that the file has no box for.
  (ss.foldl (fun (out, low) s =>
    match s.saved with
    | none => (s :: out, freeBox pb (low ++ all) s.want :: low)
    | some b =>
      if !s.free then (s :: out, low)
      else
        let others := low ++ boxes.filterMap fun (k, o) => if k == s.key then none else some o
        -- `freeBox` gives an occupied place only in a full row, where it stays at `want`.
        ({ s with free := sits b (freeBox pb others s.want) &&
            !(sits b s.want && others.any (Box.overlaps b · placeTol)) } :: out, low))
    (([] : List Spot), ([] : List Box))).1.reverse

/-- Second step of `settle`, for icons dropped exactly on a default place: goes through the
`free` icons in creation order, with the dragged ones and the earlier ones as obstacles, and
takes an icon that is not at its place for a dragged one. An icon the file has no box for (`saved = none`)
was laid out clear of every dragged icon, so a later icon that overlaps its place was
dragged. The inner loop ends when there is no such icon; each other round finds a new one. -/
private def sift (pb : Box) (ss : List Spot) : List Spot := Id.run do
  let mut taken := ss.filterMap fun s => if s.free then none else s.saved
  let mut pending := ss.filter (·.free)
  let mut dragged : List Nat := []
  for s in ss do
    match s.saved with
    | none =>
      for _ in ss do
        let b := freeBox pb taken s.want
        match pending.find? (·.saved.any (Box.overlaps b · placeTol)) with
        | none => break
        | some t =>
          taken := t.saved.toList ++ taken
          pending := pending.filter (·.key != t.key)
          dragged := t.key :: dragged
      taken := freeBox pb taken s.want :: taken
    | some b =>
      if pending.any (·.key == s.key) then
        pending := pending.filter (·.key != s.key)
        unless sits b (freeBox pb taken s.want) do dragged := s.key :: dragged
        taken := b :: taken
  return ss.map fun s => { s with free := s.free && !dragged.contains s.key }

/-- **Which icons of a page are unmoved**: the `free` ones of the answer, in the layout of page
box `pb` that places the icons `ss` in this order. Whatever is returned, that layout puts each
of them where the file has it (`fits` is checked; with no `free` icon there is nothing to
check), and the others are kept at their corners: so every icon stays where the file has it.
All unmoved is tried first. The rest takes a few passes, each quadratic in the notes, of which
`settlePage` gives at most `roomNotes`. -/
private def settle (pb : Box) (ss : List Spot) : List Spot :=
  if fits pb ss then ss
  else
    let cs := candidates pb ss
    if fits pb cs then cs
    else
      let cs := sift pb cs
      if fits pb cs then cs else ss.map ({ · with free := false })

/-- The keys of the unmoved icons among the notes `ss` of a page, all of them in the order of
their ids (`none`: a note without an icon). `settle` decides for the first `roomNotes`, as they
alone make room for each other in `Store.icons`; a later one is unmoved when the file has it at
its default place. -/
private def settlePage (pb : Box) (ss : List (Option Spot)) : List Nat :=
  let (first, later) := ss.splitAt roomNotes
  let alone := (later.filterMap id).filter fun s => s.free && s.saved.any (sits · s.want)
  ((settle pb (first.filterMap id)).filter (·.free) ++ alone).map (·.key)

/-- The page seen with "down" as "right". D26's margin layout is `freeX` on it: the first
free place downwards from the default one, else the nearest one upwards. -/
private def turned (b : Box) : Box := ⟨-b.ury, b.llx, -b.lly, b.urx⟩

/-- **Legacy: the default place in D26's margin column**, before other icons are looked at: a
14-unit icon, its right edge 4 units inside the page box, its top at the top of the first
quad. No icon is placed here any more; only files saved with it are recognised. -/
private def legacyMargin (pb : Box) (qs : List Box) : Option Box :=
  qs.head?.map fun q => iconAt pb (pb.urx - 4 - noteSize) q.ury

/-- Note `m` in D26's margin layout, for `settle` on the `turned` page. Only a `/Text` icon of
14 units (its box in the file: `rect`) in the margin column may be unmoved there. -/
private def legacySpot (pb : Box) (rect : Option Box) (key : Nat) (m : Mark) : Option Spot :=
  match m.kind with
  | .note _ (.point _) =>
    (m.pointIcon pb).map fun b => ⟨key, turned b, some (turned b), false⟩
  | .note _ (.quads qs icon) => (legacyMargin pb qs).map fun w =>
      ⟨key, turned w, icon.map fun p => turned (iconAt pb p.x p.y),
        icon.any fun p => nearRat p.x w.llx && rect.any (squareOf · noteSize)⟩
  | _ => none

/-- Note `m` in the layout of `Store.icons`, for `settle`. A comment has no `/Text` icon in the
file (`rect = none`); a corner read from its popup is always a dragged one
(`iconFromPopup`). -/
private def endSpot (pb : Box) (rect : Option Box) (key : Nat) (m : Mark) : Option Spot :=
  match m.kind with
  | .note _ (.point _) => (m.pointIcon pb).map fun b => ⟨key, b, some b, false⟩
  | _ => (m.defaultIcon pb).map fun w => ⟨key, w, m.draggedIcon pb, m.iconMoved && rect.isSome⟩

/-- Note `m` with its icon on the default place. -/
private def Mark.unpinned (m : Mark) : Mark :=
  match m.kind with
  | .note t (.quads qs _) => { m with kind := .note t (.quads qs none) }
  | _ => m

/-- **Read-back icons at a default place are unmoved** (task 16.2, D28 (4)). `iconFromBox`
gives every text note saved with an icon of ours an explicit corner; this pass sets it back to
`none` for the notes that were not dragged, page by page (`box` gives the page boxes, `rects`
the boxes of the `/Text` icons in the file, by mark id). First D26's margin places are looked
for, among 14-unit icons in the margin column only; then the places of `Store.icons`, with the
notes found before as unmoved. The other notes keep their corner. So what we saved reads back
with the same icons dragged, and an icon stays where the file has it, except a D26 margin
icon, which the next save moves to the end of its text (until then it is drawn at its
`/Rect`, `Store.savedRects`).

Two cases cannot be told apart from the file, as both give the same boxes: an icon dropped
(within `placeTol`) where the layout would put it, given all other icons, counts as unmoved;
and in a row without any free place, where icons overlap, an unmoved icon can come back as a
dragged one at the same corner when another icon of the page was dragged. An icon of side 14
dropped exactly on its D26 margin place counts as a D26 icon.

On a page with more than `roomNotes` notes, the later ones are looked at one by one
(`settlePage`). D26's layout had no such bound: a later icon that it had moved down or up its
column reads back as dragged, at the place the file has. -/
def settleIcons (box : Nat → Box) (rects : Icons) (ms : List Mark) : List Mark := Id.run do
  let ks := ms.zipIdx.map fun (m, k) => (k, m)
  let mut pages : Std.TreeMap Nat (List (Nat × Mark)) := ∅
  for (_, m) in ks do
    if m.iconMoved && rects.contains m.id then pages := pages.insert m.page []
  for (k, m) in ks do
    if let some l := pages.get? m.page then pages := pages.insert m.page ((k, m) :: l)
  let mut unmoved : Std.TreeSet Nat := ∅
  for (page, l) in pages do
    let pb := tameBox (box page)
    let notes := (l.reverse.filter (·.2.isNote)).mergeSort fun a b => a.2.id ≤ b.2.id
    let old := notes.map fun (k, m) => legacySpot pb (rects.get? m.id) k m
    if old.any (·.any (·.free)) then
      unmoved := unmoved.insertMany (settlePage (turned pb) old)
    let spots := notes.map fun (k, m) =>
      endSpot pb (rects.get? m.id) k (if unmoved.contains k then m.unpinned else m)
    unmoved := unmoved.insertMany (settlePage pb spots)
  return ks.map fun (k, m) => if unmoved.contains k then m.unpinned else m

/-! ## Undo and redo (task 10.7) -/

/-- Depth of the undo history: at most this many edits can be undone (older ones are
forgotten). Each entry is the store's mark array before an edit; the arrays share their marks,
so an entry costs one pointer per mark — 100 entries of a document with a thousand marks stay
well under a megabyte, and 100 steps is more than a reader retraces (PDF.js keeps 128). -/
def historyCap : Nat := 100

/-- Whether two marks are identical (`Mark.same`; since task 16.2 `Kind.same` compares a
note's point and icon place too, so nothing is left to add). -/
def Mark.identical (a b : Mark) : Bool := a.same b

/-- Whether two mark arrays are identical, mark by mark (`Mark.identical`). -/
def sameMarks (a b : Array Mark) : Bool :=
  a.size == b.size && (a.toList.zip b.toList).all fun (x, y) => x.identical y

/-- The undo/redo history of a document's marks (task 10.7, Plan.md §6 Phase 10): snapshots
of `Store.marks`, the newest first. Only the marks are recorded, never `Store.saved`,
`Store.base` or `Store.nextId`: an undo puts back the marks as they were and leaves the saved
bookkeeping of 9.5g alone, so `Store.dirty` compares the restored marks with the file —
undoing every edit since the open (or the last save) makes the document clean again, undoing
the deletion of a saved mark brings it back as saved and unchanged, and ids stay fresh
(`nextId` never goes back). -/
structure History where
  /-- Mark arrays before each recorded edit, the newest first (what Undo goes back to). -/
  past : List (Array Mark) := []
  /-- Mark arrays undone, the most recently undone first (what Redo goes forward to). -/
  future : List (Array Mark) := []
  /-- The marks as last recorded (the store's marks after the newest edit). -/
  last : Array Mark := #[]
  /-- The newest entry is open for merging (a slider drag in progress, `record` with
  `merge`). -/
  merging : Bool := false
  deriving Inhabited

/-- The empty history of a store whose marks are `ms` (on open). -/
def History.start (ms : Array Mark) : History := { last := ms }

/-- Records the store's marks `ms` after an edit: nothing when they are identical to `last`
(`sameMarks`); else the marks before the edit (`last`) become the newest undo step (the oldest
beyond `historyCap` is dropped) and redo is cleared (a new edit ends the redo branch). With
`merge`, while the newest step is still open (`merging`), the change joins it instead (the
steps of one slider drag are one undo step); `seal` closes it. -/
def History.record (h : History) (ms : Array Mark) (merge : Bool := false) : History :=
  if sameMarks h.last ms then h
  else if merge && h.merging && !h.past.isEmpty then { h with last := ms, future := [] }
  else { past := (h.last :: h.past).take historyCap, future := [], last := ms, merging := merge }

/-- Closes the newest step for merging (a new slider press starts a step of its own). -/
def History.seal (h : History) : History := { h with merging := false }

/-- Whether there is an edit to undo. -/
def History.canUndo (h : History) : Bool := !h.past.isEmpty

/-- Whether there is an undone edit to redo. -/
def History.canRedo (h : History) : Bool := !h.future.isEmpty

/-- Undo on store `s` (whose marks are `last`): the store with the marks before the newest
edit, the current marks moved to the redo list; `none` when there is nothing to undo. -/
def History.undo (h : History) (s : Store) : Option (History × Store) :=
  match h.past with
  | [] => none
  | b :: rest =>
    some ({ past := rest, future := s.marks :: h.future, last := b, merging := false },
      { s with marks := b })

/-- Redo on store `s` (whose marks are `last`): the store with the marks of the most recently
undone edit, the current marks moved back to the undo list; `none` when there is nothing to
redo. -/
def History.redo (h : History) (s : Store) : Option (History × Store) :=
  match h.future with
  | [] => none
  | a :: rest =>
    some ({ past := s.marks :: h.past, future := rest, last := a, merging := false },
      { s with marks := a })

/-- The history's length bound: undo and redo steps together are at most `historyCap`. -/
def History.Bounded (h : History) : Prop := h.past.length + h.future.length ≤ historyCap

/-- **Undo after an edit gives back the store before it**: from a history in step with the
store `s` (`last = s.marks`), an edit that changes only the marks (to `ms`), recorded, then
undone, yields `s` itself — saved ids, file state and next id included. -/
theorem History.undo_record (h : History) (s : Store) (ms : Array Mark)
    (hl : h.last = s.marks) (hd : sameMarks s.marks ms = false) :
    ((h.record ms).undo { s with marks := ms }).map Prod.snd = some s := by
  cases s
  simp_all [History.record, History.undo, historyCap, List.take_succ_cons]

/-- **Redo after undo gives back the history and the store** (the history only closes its
merge step): when the history is in step with `s`, undoing then redoing returns `s`. -/
theorem History.redo_undo (h h' : History) (s s' : Store) (hl : h.last = s.marks)
    (hu : h.undo s = some (h', s')) : h'.redo s' = some (h.seal, s) := by
  cases h with
  | mk past future last merging =>
    cases past with
    | nil => simp [History.undo] at hu
    | cons b rest =>
      simp only [History.undo, Option.some.injEq, Prod.mk.injEq] at hu
      obtain ⟨rfl, rfl⟩ := hu
      cases s
      simp_all [History.redo, History.seal]

/-- **Undo after redo gives back the store and the history** (task 10.7; no hypothesis, task
19.5). For every history `h` and store `s`, if a redo succeeds, undoing straight afterwards
gives back exactly `s` and exactly `h`'s undo and redo lists, with the merge step closed
(`seal`) and the history's record of the current marks (`last`) set to `s.marks` — the
history brought in step with the store. When `h` already was in step (`h.last = s.marks`, as
the viewer ensures by recording the store before every undo/redo), that is `h.seal` itself
(`History.undo_redo_of_last`). -/
theorem History.undo_redo (h h' : History) (s s' : Store)
    (hr : h.redo s = some (h', s')) :
    h'.undo s' = some ({ h.seal with last := s.marks }, s) := by
  cases h with
  | mk past future last merging =>
    cases future with
    | nil => simp [History.redo] at hr
    | cons a rest =>
      simp only [History.redo, Option.some.injEq, Prod.mk.injEq] at hr
      obtain ⟨rfl, rfl⟩ := hr
      cases s
      simp_all [History.undo, History.seal]

/-- `History.undo_redo` for a history in step with the store (`h.last = s.marks`): undo after
redo gives back `h.seal` and `s`. -/
theorem History.undo_redo_of_last (h h' : History) (s s' : Store) (hl : h.last = s.marks)
    (hr : h.redo s = some (h', s')) : h'.undo s' = some (h.seal, s) := by
  rw [History.undo_redo h h' s s' hr, ← hl]
  rfl

/-- The empty history is bounded. -/
theorem History.start_bounded (ms : Array Mark) : (History.start ms).Bounded := by
  simp [History.start, History.Bounded]

/-- **Recording keeps the history bounded** (`historyCap`). -/
theorem History.record_bounded (h : History) (ms : Array Mark) (merge : Bool)
    (hb : h.Bounded) : (h.record ms merge).Bounded := by
  unfold History.record History.Bounded at *
  split
  · exact hb
  · split
    · simp only [List.length_nil, Nat.add_zero]; omega
    · simp only [List.length_take, List.length_nil, Nat.add_zero]; omega

/-- **Undo keeps the history bounded** (one step moves from undo to redo). -/
theorem History.undo_bounded (h h' : History) (s s' : Store) (hb : h.Bounded)
    (hu : h.undo s = some (h', s')) : h'.Bounded := by
  cases h with
  | mk past future last merging =>
    cases past with
    | nil => simp [History.undo] at hu
    | cons b rest =>
      simp only [History.undo, Option.some.injEq, Prod.mk.injEq] at hu
      obtain ⟨rfl, rfl⟩ := hu
      simp only [History.Bounded, List.length_cons] at *
      omega

/-- **Redo keeps the history bounded** (one step moves from redo to undo). -/
theorem History.redo_bounded (h h' : History) (s s' : Store) (hb : h.Bounded)
    (hr : h.redo s = some (h', s')) : h'.Bounded := by
  cases h with
  | mk past future last merging =>
    cases future with
    | nil => simp [History.redo] at hr
    | cons a rest =>
      simp only [History.redo, Option.some.injEq, Prod.mk.injEq] at hr
      obtain ⟨rfl, rfl⟩ := hr
      simp only [History.Bounded, List.length_cons] at *
      omega

/-! ## Pixels -/

/-- `a · b / 255`, rounded (the multiply blend of two bytes). -/
def mul8 (a b : Nat) : UInt8 :=
  UInt8.ofNat ((a * b + 127) / 255)

/-- Byte `i` of `d` multiplied by `c` (`mul8`); `d` unchanged when `i` is out of range. -/
def mulAt (d : ByteArray) (i c : Nat) : ByteArray :=
  if h : i < d.size then d.set i (mul8 (d.get i h).toNat c) h else d

/-- Multiplies the pixels of `[x0, x1) × [y0, y1)` of an RGBA image of width `w` with the
colour `(r, g, b)` (alpha kept); columns at or beyond `w` and bytes outside the data are
skipped. -/
def multiplyRect (data : ByteArray) (w : Nat) (x0 y0 x1 y1 : Nat) (rgb : Nat × Nat × Nat) :
    ByteArray := Id.run do
  let (r, g, b) := rgb
  let mut d := data
  for y in [y0:y1] do
    for x in [x0:min x1 w] do
      let i := 4 * (y * w + x)
      d := mulAt (mulAt (mulAt d i r) (i + 1) g) (i + 2) b
  return d

/-- The pixel rectangle `(x0, y0, x1, y1)` (end exclusive, clipped to `w × h`) that a
page-space box covers on an image drawn at zoom `z`, rotation `rot` of page box `pb`
(`Geom.toScreen`, C2): the pixels whose centres lie in the box. `none` when empty. -/
def pixelRect (z : Rat) (rot : Doc.Rotation) (pb : Box) (w h : Nat) (b : Box) :
    Option (Nat × Nat × Nat × Nat) :=
  let p0 := toScreen z rot pb ⟨b.llx, b.lly⟩
  let p1 := toScreen z rot pb ⟨b.urx, b.ury⟩
  let cl (v : Rat) (n : Nat) : Nat := min n ((v + 1 / 2).floor.toNat)
  let x0 := cl (min p0.x p1.x) w
  let x1 := cl (max p0.x p1.x) w
  let y0 := cl (min p0.y p1.y) h
  let y1 := cl (max p0.y p1.y) h
  if x0 < x1 && y0 < y1 then some (x0, y0, x1, y1) else none

/-- The page image with the highlights of `ms` multiplied in (notes are canvas items, not
pixels). -/
def composite (z : Rat) (rot : Doc.Rotation) (pb : Box) (w h : Nat) (data : ByteArray)
    (ms : List Mark) : ByteArray :=
  ms.foldl (fun d m =>
    match m.kind with
    | .highlight qs => qs.foldl (fun d q =>
        match pixelRect z rot pb w h q with
        | some (x0, y0, x1, y1) => multiplyRect d w x0 y0 x1 y1 m.color.rgb
        | none => d) d
    | _ => d) data

/-- `pixelRect` on a **tile** (task 16.12): the pixel rectangle a page-space box covers on the
`w × h` window whose top-left corner is page-image pixel `(ox, oy)`, in the window's
coordinates (end exclusive, clipped to the window). For a window inside the page image it is
`pixelRect`'s rectangle on the whole image, moved by `(−ox, −oy)` and cut to the window (the
`#guard`s below), so a tile's marks land on the same pixels as on the whole page. -/
def pixelRectAt (z : Rat) (rot : Doc.Rotation) (pb : Box) (ox oy w h : Nat) (b : Box) :
    Option (Nat × Nat × Nat × Nat) :=
  let p0 := toScreen z rot pb ⟨b.llx, b.lly⟩
  let p1 := toScreen z rot pb ⟨b.urx, b.ury⟩
  let cl (v : Rat) (o n : Nat) : Nat := min n (((v + 1 / 2).floor - (o : Int)).toNat)
  let x0 := cl (min p0.x p1.x) ox w
  let x1 := cl (max p0.x p1.x) ox w
  let y0 := cl (min p0.y p1.y) oy h
  let y1 := cl (max p0.y p1.y) oy h
  if x0 < x1 && y0 < y1 then some (x0, y0, x1, y1) else none

/-- `composite` on a **tile** (task 16.12): the `w × h` window at page-image pixel `(ox, oy)`
with the highlights of `ms` multiplied in (`pixelRectAt`). On a window inside the page image
it equals the same crop of `composite` on the whole image (the `#guard` below). -/
def compositeAt (z : Rat) (rot : Doc.Rotation) (pb : Box) (ox oy w h : Nat) (data : ByteArray)
    (ms : List Mark) : ByteArray :=
  ms.foldl (fun d m =>
    match m.kind with
    | .highlight qs => qs.foldl (fun d q =>
        match pixelRectAt z rot pb ox oy w h q with
        | some (x0, y0, x1, y1) => multiplyRect d w x0 y0 x1 y1 m.color.rgb
        | none => d) d
    | _ => d) data

/-- The `w × h` window at `(ox, oy)` of an RGBA image of width `W` (for the `#guard`s). -/
def cropRgba (data : ByteArray) (W ox oy w h : Nat) : ByteArray := Id.run do
  let mut out := ByteArray.emptyWithCapacity (4 * w * h)
  for y in [oy:oy + h] do
    out := data.copySlice (4 * (y * W + ox)) out out.size (4 * w)
  return out

/-! ## Checks -/

private def pb : Box := ⟨0, 0, 612, 792⟩

private def q1 : Box := ⟨100, 698, 166, 708⟩
private def q2 : Box := ⟨100, 686, 111, 696⟩

private def sample : Store :=
  let s : Store := {}
  let (s, _) := (s.addHighlight 0 .yellow [q1, q2]).getD (s, 0)
  let (s, _) := s.addNote 0 .yellow "hello" (.point ⟨300, 400⟩)
  let (s, _) := (s.addHighlight 1 .green [q2]).getD (s, 0)
  let (s, _) := s.addNote 0 .blue "on text" (.quads [q2] none)
  s

-- #11, “Check the blue crates before loading.” Highlight “blue crates” (q1).
private def lineNotes (a b : Box) : Store :=
  let (s, _) := ({} : Store).addNote 0 .yellow "first" (.quads [a] none)
  (s.addNote 0 .yellow "second" (.quads [b] none)).1

-- The icon is on the upper-right corner of the highlighted text and covers that corner by 1 unit
-- (D29).
#guard
  let before : Box := ⟨170, 698, 202, 708⟩
  let icons := (lineNotes q1 before).icons pb 0
  match icons.get? 1, icons.get? 2 with
  | some a, some b =>
    a == ⟨165, 707, 173, 715⟩ && b == ⟨201, 707, 209, 715⟩ && !Box.overlaps a b &&
    [(q1, a), (before, b)].all (fun (t, i) => i.llx == t.urx - 1 && i.lly == t.ury - 1)
  | _, _ => false
#guard
  let icons := (lineNotes ⟨20, 782, 80, 792⟩ ⟨20, 0, 80, 10⟩).icons pb 0
  icons.get? 1 == some ⟨79, 784, 87, 792⟩ && icons.get? 2 == some ⟨79, 9, 87, 17⟩
-- A point note at the end of the text keeps its place; both text notes make room.
#guard
  let bottom : Box := ⟨20, 0, 80, 10⟩
  let (s, _) := (lineNotes bottom bottom).addNote 0 .yellow "" (.point ⟨85, 12⟩)
  let icons := s.icons pb 0
  icons.get? 3 == some ⟨85, 0, 99, 14⟩ && icons.get? 1 == some ⟨99, 9, 107, 17⟩ &&
    icons.get? 2 == some ⟨107, 9, 115, 17⟩
#guard (sample.icons pb 0).get? 2 == some ⟨300, 386, 314, 400⟩
-- A dragged text-note icon (task 16.2) stays where it was put and frees its default place:
-- the next note at the same end of text moves up into it.
#guard
  let s := (lineNotes q1 q1).moveNote pb 1 (-100) 0
  let icons := s.icons pb 0
  ((lineNotes q1 q1).icons pb 0).get? 2 == some ⟨173, 707, 181, 715⟩ &&
  icons.get? 1 == some ⟨65, 707, 73, 715⟩ && icons.get? 2 == some ⟨165, 707, 173, 715⟩
-- An icon dragged onto another's default place is an obstacle for the unmoved one.
#guard
  let before : Box := ⟨170, 698, 202, 708⟩
  let s := (lineNotes q1 before).moveNote pb 2 (-33) 0
  let icons := s.icons pb 0
  icons.get? 2 == some ⟨168, 707, 176, 715⟩ && icons.get? 1 == some ⟨176, 707, 184, 715⟩

/-! ### The end-of-text rule (D28 (4), D29) -/

/-- A store of unmoved text notes on page 0, one per anchor, with the ids 1, 2, …. -/
private def endNotes (anchors : List (List Box)) : Store :=
  anchors.foldl (fun s qs => (s.addNote 0 .yellow "n" (.quads qs none)).1) {}

/-- The boxes of `Store.icons` on page 0 of page box `pb`, by id. -/
private def endBoxes (pb : Box) (s : Store) : List Box := (s.icons pb 0).toList.map (·.2)

/-- No two of the boxes overlap and each is inside `pb`. -/
private def apartIn (pb : Box) : List Box → Bool
  | [] => true
  | b :: bs => decide (pb.llx ≤ b.llx ∧ pb.lly ≤ b.lly ∧ b.urx ≤ pb.urx ∧ b.ury ≤ pb.ury) &&
      bs.all (!Box.overlaps b ·) && apartIn pb bs

-- The side: 4/5 of the height, at least 8, at most 14, also for a flat or a tall box.
#guard [0, 5, 10, 12, 35 / 2, 20, 200].map (fun h => iconSide ⟨0, 0, 50, h⟩) ==
  [8, 8, 8, 48 / 5, 14, 14, 14]
-- #11, highlight "blue crates" (q1): on the upper-right corner of the text.
#guard endBoxes pb (endNotes [[q1]]) == [⟨165, 707, 173, 715⟩]
-- Boxes 10 to 17.5 units high: smaller than the end box, and 1 unit into its corner.
#guard (List.range 16).all fun k =>
  let h : Rat := 10 + k / 2
  let q : Box := ⟨100, 698, 166, 698 + h⟩
  match endBoxes pb (endNotes [[q]]) with
  | [b] => b.llx == q.urx - 1 && b.lly == q.ury - 1 && b.ury - b.lly < h &&
      b.urx - b.llx == b.ury - b.lly
  | _ => false
-- Several lines: at the end of the last one. The last box in reading order counts, so a
-- selection over two columns ends at the top of the second, not at the lowest line.
#guard endBoxes pb (endNotes [[q1, q2]]) == [⟨110, 695, 118, 703⟩]
#guard endBoxes pb (endNotes [[⟨50, 60, 250, 70⟩, ⟨320, 700, 400, 710⟩]]) ==
  [⟨399, 709, 407, 717⟩]
-- No boxes, no icon, dragged or not.
#guard endBoxes pb (endNotes [[]]) == [] &&
  endBoxes pb (({} : Store).addNote 0 .yellow "" (.quads [] (some ⟨9, 9⟩))).1 == []
-- Two notes that end at the same place: the later one is right of the earlier one.
#guard endBoxes pb (endNotes [[q1], [q1]]) == [⟨165, 707, 173, 715⟩, ⟨173, 707, 181, 715⟩]
-- Creation order, not the order in the array, decides who keeps the place.
#guard let s := endNotes [[q1], [q1]]
  endBoxes pb { s with marks := s.marks.reverse } == endBoxes pb s
-- A gap too narrow for the icon is passed over (5 units between the icons 1 and 2).
#guard endBoxes pb (endNotes [[q1], [⟨100, 698, 179, 708⟩], [q1]]) ==
  [⟨165, 707, 173, 715⟩, ⟨178, 707, 186, 715⟩, ⟨186, 707, 194, 715⟩]
-- An end box at each edge of the page: right, top, bottom, left.
#guard endBoxes pb (endNotes [[⟨560, 400, 612, 410⟩], [⟨50, 788, 90, 792⟩], [⟨50, 0, 90, 4⟩],
    [⟨0, 300, 0, 310⟩]]) ==
  [⟨604, 409, 612, 417⟩, ⟨89, 784, 97, 792⟩, ⟨89, 3, 97, 11⟩, ⟨0, 309, 8, 317⟩]
-- Boxes that stick out of the page: the icon is inside.
#guard apartIn pb (endBoxes pb (endNotes [[⟨600, 780, 700, 830⟩], [⟨-90, -40, -20, -10⟩]]))
-- At the right edge the later ones go to the nearest free place on the left.
#guard let e : Box := ⟨560, 400, 612, 410⟩
  endBoxes pb (endNotes [[e], [e], [e]]) ==
    [⟨604, 409, 612, 417⟩, ⟨596, 409, 604, 417⟩, ⟨588, 409, 596, 417⟩]
-- A page box whose origin is not (0, 0).
#guard let pb' : Box := ⟨-100, 50, 200, 350⟩
  let e : Box := ⟨100, 345, 198, 355⟩
  endBoxes pb' (endNotes [[e], [e], [⟨-300, 0, -200, 10⟩]]) ==
    [⟨192, 342, 200, 350⟩, ⟨184, 342, 192, 350⟩, ⟨-100, 50, -92, 58⟩]
-- A crowded line: 76 icons of 8 units fit on 612 (starting at 304 = 38 · 8), and none overlaps; with
-- one more the row is full, and that icon stays at its default place, inside the page.
#guard let bs := endBoxes pb (endNotes (List.replicate 76 [⟨200, 698, 305, 708⟩]))
  bs.length == 76 && apartIn pb bs
#guard let bs := endBoxes pb (endNotes (List.replicate 77 [⟨200, 698, 305, 708⟩]))
  apartIn pb (bs.take 76) && bs.getLast? == some ⟨304, 707, 312, 715⟩
-- Crowded lines of different heights, 12 units apart, the icons up to 14 units high.
#guard let qs := (List.range 60).map fun k =>
    let y : Rat := 700 - 12 * ((k % 4 : Nat) : Rat)
    [(⟨100, y, 300 + 40 * ((k % 7 : Nat) : Rat), y + 8 + ((k % 11 : Nat) : Rat)⟩ : Box)]
  let bs := endBoxes pb (endNotes qs)
  bs.length == 60 && apartIn pb bs
-- A page box smaller than an icon: at its lower-left corner, as `iconAt`.
#guard endBoxes ⟨10, 20, 15, 26⟩ (endNotes [[q1]]) == [⟨10, 20, 18, 28⟩]
-- Notes at a point keep 14 units and their place; a text note makes room for them.
#guard let s := (endNotes [[q1]]).addNote 0 .yellow "" (.point ⟨170, 710⟩) |>.1
  let s := s.addNote 0 .yellow "" (.point ⟨605, 5⟩) |>.1
  endBoxes pb s == [⟨184, 707, 192, 715⟩, ⟨170, 696, 184, 710⟩, ⟨598, 0, 612, 14⟩] &&
    [2, 3].all fun id => (s.icons pb 0).get? id == (s.find? id).bind (Mark.pointIcon pb)
-- A dragged icon keeps its corner, takes its side from its own end box (8, 14), is clamped
-- into the page, and is an obstacle for the unmoved ones, also for older ones.
#guard let s := endNotes [[q1]]
  let s := s.addNote 0 .yellow "" (.quads [⟨50, 100, 90, 110⟩] (some ⟨168, 714⟩)) |>.1
  let s := s.addNote 0 .yellow "" (.quads [⟨50, 100, 90, 130⟩] (some ⟨300, 500⟩)) |>.1
  let s := s.addNote 0 .yellow "" (.quads [⟨50, 100, 90, 130⟩] (some ⟨700, 900⟩)) |>.1
  endBoxes pb s == [⟨176, 707, 184, 715⟩, ⟨168, 706, 176, 714⟩, ⟨300, 486, 314, 500⟩,
    ⟨598, 778, 612, 792⟩]
-- Explicit rectangles (saved icons as drawn) are kept and avoided.
#guard let s := endNotes [[q1], [q1]]
  let fixed (m : Mark) : Option Box := if m.id == 2 then some ⟨160, 690, 180, 710⟩ else none
  ((s.icons pb 0 fixed).toList.map (·.2)) == [⟨180, 707, 188, 715⟩, ⟨160, 690, 180, 710⟩]
-- They hold for a dragged icon only while it is at their corner: an icon of 14 units saved by
-- an earlier build is drawn as saved, and after a drag with its own side.
#guard let s := (({} : Store).addNote 0 .yellow "" (.quads [q1] (some ⟨300, 500⟩))).1
  let s := { s with savedRects := (∅ : Icons).insert 1 ⟨300, 486, 314, 500⟩ }
  (s.screenIcons pb 0).get? 1 == some ⟨300, 486, 314, 500⟩ &&
    (s.icons pb 0).get? 1 == some ⟨300, 492, 308, 500⟩ &&
    ((s.moveNote pb 1 10 (-5)).screenIcons pb 0).get? 1 == some ⟨310, 487, 318, 495⟩ &&
    s.hitAt pb 0 ⟨312, 488⟩ == some 1
-- The rounding of a file does not push icons apart: an icon dropped right beside another
-- one's default place, saved with its corner rounded down, leaves that one where it is.
#guard let q : Box := ⟨100, 698, 166 + 1 / 3, 708⟩
  let s := (endNotes [[q]]).addNote 0 .yellow "" (.quads [q] (some ⟨173333 / 1000 - 1 / 1000, 715⟩)) |>.1
  (s.icons pb 0).get? 1 == some ⟨165333 / 1000, 707, 173333 / 1000, 715⟩
-- The layout is the same for the exact quads and for those of the file, however long the row.
#guard let q : Box := ⟨100, 698 + 1 / 7, 166 + 1 / 3, 709 + 13 / 30⟩
  endBoxes pb (endNotes (List.replicate 40 [q])) ==
    endBoxes pb (endNotes (List.replicate 40 [fileBox q]))
-- Only the notes of the page, and no highlight, have a box.
#guard (sample.icons pb 0).toList.map (·.1) == [2, 4] && (sample.icons pb 1).isEmpty

#guard sample.marks.map (·.id) == #[1, 2, 3, 4] && sample.nextId == 5
#guard (sample.onPage 0).map (·.id) == [1, 2, 4] && (sample.onPage 1).map (·.id) == [3]
#guard ({} : Store).addHighlight 0 .red [] |>.isNone
-- Ids are never reused: removing the newest mark and adding again gives a fresh id.
#guard ((sample.remove 4).add 0 .red (.highlight [q1])).2 == 5
#guard (sample.remove 2).marks.map (·.id) == #[1, 3, 4]
#guard (sample.remove 9).marks.size == 4
-- Recolour and edit.
#guard ((sample.recolor 1 .pink).find? 1).map (·.color) == some .pink
#guard ((sample.recolor 1 .pink).find? 3).map (·.color) == some .green
#guard ((sample.setText 2 "new [text] $x").find? 2).map (·.text) == some "new [text] $x"
#guard ((sample.setText 1 "ignored").find? 1).map (·.isNote) == some false
-- Restoring a mark keeps its id and moves `nextId` past it.
#guard let s := sample.restore ⟨40, 0, .red, .highlight [q1]⟩
  s.nextId == 41 && s.marks.size == 5 && (s.add 0 .red (.note "" (.point ⟨0, 0⟩))).2 == 41
#guard (sample.restore ⟨1, 0, .red, .highlight [q2]⟩).marks.size == 4
-- Loaded marks are saved; new ones are not; ids continue after the loaded ones.
#guard let s := Store.load [⟨7, 0, .red, .highlight [q1]⟩, ⟨3, 1, .blue, .highlight [q2]⟩]
  !s.dirty && s.nextId == 8 && s.isSaved 3 && s.isSaved 7 &&
  let (s', id) := s.add 0 .yellow (.note "x" (.point ⟨0, 0⟩))
  id == 8 && s'.dirty && (s'.unsaved.map (·.id)) == [8] && s'.isSaved 7
#guard (Store.load [⟨2, 0, .red, .highlight [q1]⟩, ⟨2, 0, .green, .highlight [q1]⟩]).marks.size == 1
#guard sample.dirty && sample.unsaved.length == 4 && !({} : Store).dirty
-- Edits of saved marks make the store dirty (9.5g); undoing them makes it clean again.
#guard let s := Store.load [⟨7, 0, .red, .highlight [q1]⟩, ⟨3, 0, .blue, .note "x" (.quads [q1] none)⟩]
  !s.dirty && (s.recolor 7 .green).dirty && !((s.recolor 7 .green).recolor 7 .red).dirty &&
  (s.setText 3 "y").dirty && (s.setText 3 "y").pending == 1 &&
  (s.remove 3).deletedSaved == [3] && (s.removeWithComment 7).marks.size == 0 &&
  (s.removeWithComment 7).pending == 2
-- The comment of a highlight: the note on its quads with a text.
#guard let s := Store.load [⟨7, 0, .red, .highlight [q1]⟩, ⟨3, 0, .blue, .note "x" (.quads [q1] none)⟩]
  ((s.find? 7).bind s.commentOf |>.map (·.id)) == some 3 &&
  ((s.find? 3).map s.isComment) == some true &&
  (((s.setText 3 "").find? 7).bind (s.setText 3 "").commentOf).isNone
-- Explicit cancellation never commits a draft, even when the editor contains text.
#guard let s := (sample.addNote 0 .yellow "" (.point ⟨1, 1⟩)).1
  s.onUnsavedClose 5 .cancel "typed" == .delete &&
  s.onUnsavedClose 5 .away "typed" == .save "typed" &&
  s.onUnsavedClose 5 .away " x\n" == .save " x\n" &&
  [CloseKind.cancel, .away].all fun kind =>
    s.onUnsavedClose 5 kind "" == .delete &&
    s.onUnsavedClose 5 kind " \n\t " == .delete &&
    (sample.setText 4 "  ").onUnsavedClose 4 kind "" == .delete &&
    sample.onUnsavedClose 2 kind "" == .keep &&
    sample.onUnsavedClose 2 kind "other" == .keep &&
    sample.onUnsavedClose 1 kind "" == .keep &&
    sample.onUnsavedClose 9 kind "" == .keep
-- An empty comment goes with `remove`, its highlight stays (the Delete path, `removeWithComment`).
#guard let s := Store.load [⟨7, 0, .red, .highlight [q1]⟩, ⟨3, 0, .blue, .note "" (.quads [q1] none)⟩]
  s.onUnsavedClose 3 .cancel "" == .delete && ((s.removeWithComment 3).marks.map (·.id)) == #[7] &&
  (s.removeWithComment 3).dirty
-- `/NM` names.
#guard ((sample.find? 3).map Mark.nm) == some "leanpdf-mark-3"
#guard idOfNm "leanpdf-mark-17" == some 17 && idOfNm "other-17" == none &&
  idOfNm "leanpdf-mark-" == none
-- Quad points: upper-left, upper-right, lower-left, lower-right.
#guard ((sample.find? 1).map Mark.quadPoints) ==
  some [100, 708, 166, 708, 100, 698, 166, 698, 100, 696, 111, 696, 100, 686, 111, 686]
#guard ((sample.find? 1).bind (Mark.rect (sample.icons pb 0))) == some ⟨100, 686, 166, 708⟩
-- Note icons: 14 × 14 at the point (task 16.1(b)), at the end of the text, kept inside the
-- page.
#guard ((sample.find? 2).bind (Mark.pointIcon pb)) == some ⟨300, 386, 314, 400⟩
#guard (sample.icons pb 0).get? 4 == some ⟨110, 695, 118, 703⟩
#guard (Mark.pointIcon pb ⟨9, 0, .yellow, .note "" (.point ⟨605, 5⟩)⟩) == some ⟨598, 0, 612, 14⟩
#guard ((sample.find? 1).bind (Mark.pointIcon pb)).isNone
-- The comment of a highlight: the note anchored to the same quads, on the same page.
#guard sample.noteOn 0 [q2] == some 4 && sample.noteOn 1 [q2] == none &&
  sample.noteOn 0 [q1, q2] == none
-- Hit-testing: icons above highlights, later marks above earlier ones, the right page only.
#guard sample.hitAt pb 0 ⟨310, 390⟩ == some 2
#guard sample.hitAt pb 0 ⟨150, 700⟩ == some 1
#guard sample.hitAt pb 0 ⟨105, 690⟩ == some 4
#guard sample.hitAt pb 0 ⟨114, 699⟩ == some 4 && sample.hitAt pb 0 ⟨119, 699⟩ == some 1 &&
  sample.hitAt pb 0 ⟨116, 697⟩ == some 4 && sample.hitAt pb 0 ⟨119, 697⟩ == none
#guard sample.hitAt pb 1 ⟨105, 690⟩ == some 3
#guard sample.hitAt pb 0 ⟨500, 100⟩ == none
-- A highlight's comment (same quads) does not hide the highlight; its icon selects it.
#guard let s := (sample.addNote 1 .green "comment" (.quads [q2] none)).1
  s.hitAt pb 1 ⟨105, 690⟩ == some 3 && s.hitAt pb 1 ⟨114, 700⟩ == some 5
-- Moving notes (task 16.2): a point note moves its point (from the icon's clamped corner), a
-- text note keeps its quads and its tie and moves only its icon; other marks stay.
private def iconIn (s : Store) (id : Nat) : Option Box :=
  (s.find? id).bind fun m => (s.screenIcons pb m.page).get? id

#guard ((sample.moveNote pb 2 10 (-5)).find? 2).map (·.kind.same (.note "hello" (.point ⟨310, 395⟩))) ==
  some true
#guard iconIn (sample.moveNote pb 2 10 (-5)) 2 == some ⟨310, 381, 324, 395⟩
#guard let s := sample.moveNote pb 4 200 30
  ((s.find? 4).map Mark.quads) == some [q2] && ((s.find? 4).map Mark.iconMoved) == some true &&
  ((s.find? 4).map (·.text)) == some "on text" &&
  iconIn s 4 == some ⟨310, 725, 318, 733⟩ && s.noteOn 0 [q2] == some 4 &&
  s.hitAt pb 0 ⟨314, 730⟩ == some 4 && s.hitAt pb 0 ⟨116, 697⟩ == none
-- Back on the default place (within the rounding of a saved corner), a text note's icon is unmoved again (`icon := none`).
#guard let s := (sample.moveNote pb 4 200 30).moveNote pb 4 (-200) (-30)
  let near := (sample.moveNote pb 4 200 30).moveNote pb 4 (-200 - 1 / 1000) (-30 + 1 / 1000)
  sameMarks near.marks sample.marks && ((s.find? 4).map Mark.iconMoved) == some false && sameMarks s.marks sample.marks
#guard legacyCorner pb [q2] == some ⟨111, 696⟩ && legacyCorner pb [] == none &&
  legacyCorner pb [⟨600, 780, 611, 791⟩] == some ⟨598, 791⟩
-- Read back (Save, XFDF). `none`, unmoved: a box of a size that is not ours (20 units: builds
-- before Phase 16, in D26's margin or right of the quad), and 14 units at the place right of the
-- quad. A corner: 14 units elsewhere, also in the margin (`settleIcons` then decides), and the
-- note's own side, 8 units here, everywhere, also right of the quad.
#guard iconFromBox pb [q1] ⟨594, 694, 608, 708⟩ == some ⟨594, 708⟩ &&
  iconFromBox pb [q1] ⟨588, 688, 608, 708⟩ == none &&
  iconFromBox pb [q1] ⟨166, 688, 186, 708⟩ == none &&
  iconFromBox pb [q1] ⟨168, 688, 188, 708⟩ == none &&
  iconFromBox pb [q1] ⟨166, 694, 180, 708⟩ == none &&
  iconFromBox pb [q1] ⟨300, 300, 314, 314⟩ == some ⟨300, 314⟩ &&
  iconFromBox pb [q1] ⟨165, 707, 173, 715⟩ == some ⟨165, 715⟩ &&
  iconFromBox pb [q1] ⟨166, 700, 174, 708⟩ == some ⟨166, 708⟩ &&
  iconFromBox pb [q1] ⟨300, 300, 311, 311⟩ == none &&
  iconFromBox pb [q1] ⟨300, 300, 308, 314⟩ == none &&
  iconFromBox pb [] ⟨300, 300, 314, 314⟩ == none
-- A side that is not a round number, with the rounding of a file: 4/5 of 11.3 and of 34/3.
#guard iconFromBox pb [⟨100, 698, 166, 7093 / 10⟩] ⟨300, 300, 30904 / 100, 30904 / 100⟩ ==
    some ⟨300, 30904 / 100⟩ &&
  iconFromBox pb [⟨100, 698, 166, 709333 / 1000⟩] ⟨300, 300, 309067 / 1000, 309067 / 1000⟩ ==
    some ⟨300, 309067 / 1000⟩
-- A comment's place from its popup's box: only an icon-sized box (14 units or the note's own
-- side) off the highlight is a moved icon; the highlight's own box and other tools' popup
-- windows are not. An icon-sized one was dragged wherever it is, also right of the quad.
#guard iconFromPopup [q1] ⟨200, 300, 214, 314⟩ (some q1) == some ⟨200, 314⟩ &&
  iconFromPopup [q1] ⟨200, 300, 208, 308⟩ (some q1) == some ⟨200, 308⟩ &&
  iconFromPopup [q1] ⟨200, 300, 211, 311⟩ (some q1) == none &&
  iconFromPopup [q1] q1 (some q1) == none &&
  iconFromPopup [⟨50, 50, 64, 64⟩] ⟨50, 50, 64, 64⟩ (some ⟨50, 50, 64, 64⟩) == none &&
  iconFromPopup [q1] ⟨612, 595, 792, 715⟩ (some q1) == none &&
  iconFromPopup [q1] ⟨166, 694, 180, 708⟩ none == some ⟨166, 708⟩ &&
  iconFromPopup [q1] ⟨166.001, 693.999, 180.001, 708.001⟩ (some q1) == some ⟨166.001, 708.001⟩

/-! ### Reading back what was saved (`settleIcons`) -/

/-- An annotation `/Rect` as the file has it: rounded outwards to 1/1000. -/
private def rectInFile (b : Box) : Box :=
  let dn (v : Rat) : Rat := Raster.Geom.decimalToRat (Core.Write.Annots.decFloor 3 v)
  let up (v : Rat) : Rat := Raster.Geom.decimalToRat (Core.Write.Annots.decCeil 3 v)
  ⟨dn b.llx, dn b.lly, up b.urx, up b.ury⟩

/-- The notes `ms` of page 0 of `pb` as read from a file that has their icons at `rects`. A
comment's icon is in the file only when it is dragged (its popup's box). -/
private def readBack (pb : Box) (s : Store) (rects : Icons) : List Mark :=
  let ms := s.marks.toList.map fun m =>
    let r := (rects.get? m.id).map rectInFile
    match m.kind with
    | .note t (.quads qs icon) =>
      let qs := qs.map fileBox
      { m with kind := .note t (.quads qs
          (if s.isComment m then icon.bind fun _ => r.bind (iconFromPopup qs · (unionAll qs))
           else r.bind (iconFromBox pb qs))) }
    | .note t (.point p) => { m with kind := .note t (.point ((r.map cornerOf).getD p)) }
    | .highlight qs => { m with kind := .highlight (qs.map fileBox) }
    | _ => m
  let texts := s.marks.toList.foldl (fun (rs : Icons) m =>
    match rects.get? m.id with
    | some r => if s.isComment m then rs else rs.insert m.id (rectInFile r)
    | none => rs) ∅
  settleIcons (fun _ => pb) texts ms

/-- The ids of the notes of `ms` with a dragged icon. -/
private def draggedIds (ms : List Mark) : List Nat := (ms.filter (·.iconMoved)).map (·.id)

/-- Whether the notes `ms` have their icons at the boxes `want` of page 0. -/
private def drawnAt (pb : Box) (ms : List Mark) (want : Icons) : Bool :=
  let got := ({ marks := ms.toArray } : Store).icons pb 0
  got.size == want.size && want.toList.all fun (id, w) => (got.get? id).any fun g =>
    nearPt (cornerOf g) (cornerOf w) && nearPt ⟨g.urx, g.lly⟩ ⟨w.urx, w.lly⟩

/-- Store `s` saved and read back: the same icons dragged, every icon at the same place. -/
private def keepsIcons (pb : Box) (s : Store) : Bool :=
  let back := readBack pb s (s.icons pb 0)
  draggedIds back == draggedIds s.marks.toList && drawnAt pb back (s.icons pb 0)

-- **Two notes on one line, the first dragged away**: the second was never dragged and reads back
-- so. (Laying out the page with every icon unmoved puts it beside the first one's place.)
#guard let s := (endNotes [[q1], [q1]]).moveNote pb 1 (-100) 40
  draggedIds s.marks.toList == [1] && keepsIcons pb s
-- Three notes, the middle one dragged: also onto the first one's place, off the line, and
-- one unit aside.
#guard [(-8, 0), (0, 200), (1, 0), (-300, 0), (400, 0)].all fun (d : Rat × Rat) =>
  let s := (endNotes [[q1], [q1], [q1]]).moveNote pb 2 d.1 d.2
  s.marks.toList.any (·.iconMoved) && drawnAt pb (readBack pb s (s.icons pb 0)) (s.icons pb 0) &&
    (d.1 == -8 || keepsIcons pb s)
-- None dragged, all dragged, the first and the last of five.
#guard keepsIcons pb (endNotes [[q1], [q1], [q1]]) &&
  keepsIcons pb (((endNotes [[q1], [q1]]).moveNote pb 1 5 50).moveNote pb 2 (-50) 9) &&
  keepsIcons pb (((endNotes (List.replicate 5 [q1])).moveNote pb 1 5 50).moveNote pb 5 (-50) 9)
-- Notes at the right page edge, where the icons go left: one of three dragged, each in turn.
#guard let e : Box := ⟨560, 400, 612, 410⟩
  keepsIcons pb (endNotes [[e], [e], [e]]) && [1, 2, 3].all fun id =>
    keepsIcons pb ((endNotes [[e], [e], [e]]).moveNote pb id (-150) 60)
-- Heights and ends that a file rounds (4/5 of 11.3, of 34/3 and of 10 + 1/7), 30 notes in a row.
#guard [(113 / 10 : Rat), 34 / 3, 71 / 7].all fun h =>
  let q : Box := ⟨100, 698 + 1 / 3, 166 + 2 / 7, 698 + 1 / 3 + h⟩
  let s := endNotes (List.replicate 30 [q])
  keepsIcons pb s && keepsIcons pb ((s.moveNote pb 1 (1 / 3) 60).moveNote pb 17 (-50) (71 / 7))
-- A side of 14, the size of the earlier builds' icons: unmoved, dragged, and dragged beside
-- the margin column.
#guard let q : Box := ⟨100, 600, 166, 620⟩
  let s := endNotes [[q], [q], [q]]
  keepsIcons pb s && keepsIcons pb (s.moveNote pb 1 50 50) && keepsIcons pb (s.moveNote pb 2 417 1)
-- A comment has no box in the file while it is unmoved, and a dragged one is dragged also
-- where the layout would put it: comment 2 of highlight 1, notes 3 and 4 at the same end.
private def withComment : Store :=
  let (s, _) := (({} : Store).addHighlight 0 .yellow [q1]).getD ({}, 0)
  let (s, _) := s.addNote 0 .yellow "comment" (.quads [q1] none)
  let q : Box := ⟨90, 698, 166, 708⟩
  ((s.addNote 0 .yellow "a" (.quads [q] none)).1.addNote 0 .yellow "b" (.quads [q] none)).1

#guard keepsIcons pb withComment && [2, 3, 4].all fun id =>
  keepsIcons pb (withComment.moveNote pb id 100 (-40))
#guard let s := withComment.mapKind 2 fun _ => .note "comment" (.quads [q1] (some ⟨165, 715⟩))
  draggedIds s.marks.toList == [2] && keepsIcons pb s
-- **What the file cannot tell**: of two notes at the same end the second is dropped on the
-- first one's default place, which then moves beside it. The boxes are those of the first note
-- dropped beside the second. One of them reads back as dragged, and both stay in place.
#guard let s := (endNotes [[q1], [q1]]).moveNote pb 2 (-8) 0
  let back := readBack pb s (s.icons pb 0)
  draggedIds s.marks.toList == [2] && draggedIds back == [1] && drawnAt pb back (s.icons pb 0)
-- A full row (77 icons of 8 units), where icons overlap: nothing dragged reads back so; with
-- one dragged away every icon stays in place.
#guard let s := endNotes (List.replicate 77 [⟨200, 698, 305, 708⟩])
  let s' := s.moveNote pb 9 0 300
  keepsIcons pb s && drawnAt pb (readBack pb s' (s'.icons pb 0)) (s'.icons pb 0)

-- **More than `roomNotes` notes.** `atCap k`: 296 notes at one point, then `k` text notes with
-- the ids 297, 298, … that end at the same place. The first four make room for each other; the
-- later ones are at the default place.
private def atCap (k : Nat) : Store :=
  (List.replicate k q1).foldl (fun s q => (s.addNote 0 .yellow "n" (.quads [q] none)).1)
    ((List.replicate (roomNotes - 4) (⟨20, 20⟩ : Pt)).foldl
      (fun s p => (s.addNote 0 .yellow "p" (.point p)).1) {})
#guard
  let icons := (atCap 6).icons pb 0
  [297, 298, 299, 300, 301, 302].map (fun id => (icons.get? id).map (·.llx)) ==
    [165, 173, 181, 189, 165, 165].map some
-- A dragged note keeps its rank (302 is not moved up into the free place), and a later one is
-- no obstacle (301 on the place of 298).
#guard
  let icons := (((atCap 6).moveNote pb 297 0 90).moveNote pb 301 8 0).icons pb 0
  [298, 299, 300, 301, 302].map (fun id => (icons.get? id).map (·.llx)) ==
    [165, 173, 181, 173, 165].map some
-- Read back just below, at and above the bound: nothing dragged, and one of the last notes.
#guard [3, 4, 5, 6].all fun k => keepsIcons pb (atCap k) &&
  [297, 296 + k].all fun id => keepsIcons pb ((atCap k).moveNote pb id 30 90)
#guard keepsIcons pb (((atCap 6).moveNote pb 300 30 90).moveNote pb 301 (-30) 90)
-- Coordinates with very many digits are cut before the layout (`tame`), other ones are kept.
#guard [0, 1 / 3, -612, 123456789 / 1000, 1 / (10 : Rat) ^ 18].all fun (v : Rat) => tame v == v
#guard let v : Rat := 10 ^ 5000
  tame v == 10 ^ 9 && tame (-v / 3) == -(10 ^ 9) && tame (1 / 3 + 1 / v) == 333 / 1000

-- **Files with D26's margin places** (14 units, the right edge 4 units inside the page). Two
-- notes on one line, the second pushed down; and the first one dragged away.
#guard let s := lineNotes q1 ⟨170, 698, 202, 708⟩
  let file (a b : Box) : Icons := ((∅ : Icons).insert 1 a).insert 2 b
  draggedIds (readBack pb s (file ⟨594, 694, 608, 708⟩ ⟨594, 680, 608, 694⟩)) == [] &&
  draggedIds (readBack pb s (file ⟨394, 694, 408, 708⟩ ⟨594, 694, 608, 708⟩)) == [1] &&
  -- the second one dragged down along the column: not at a place the layout gives
  draggedIds (readBack pb s (file ⟨594, 694, 608, 708⟩ ⟨594, 580, 608, 594⟩)) == [2] &&
  -- a dragged icon keeps its corner
  ((readBack pb s (file ⟨394, 694, 408, 708⟩ ⟨594, 694, 608, 708⟩)).head?.bind
    (Mark.draggedIcon pb)) == some ⟨394, 700, 402, 708⟩
-- Three notes, the middle one dragged; at the bottom edge the column goes up.
#guard let b : Box := ⟨20, 0, 80, 10⟩
  let file (y1 y3 : Rat) (m : Box) : Icons := (((∅ : Icons).insert 1 ⟨594, y1, 608, y1 + 14⟩).insert 2
    m).insert 3 ⟨594, y3, 608, y3 + 14⟩
  draggedIds (readBack pb (endNotes [[q1], [q1], [q1]]) (file 694 680 ⟨300, 300, 314, 314⟩)) == [2] &&
  draggedIds (readBack pb (endNotes [[b], [b], [b]]) (file 0 14 ⟨300, 300, 314, 314⟩)) == [2] &&
  draggedIds (readBack pb (endNotes [[b], [b], [b]]) (file 0 28 ⟨594, 14, 608, 28⟩)) == []
-- An icon of the note's own side, 8 units, in the margin column is a dragged one of this build.
#guard draggedIds (readBack pb (endNotes [[q1]]) ((∅ : Icons).insert 1 ⟨594, 700, 602, 708⟩)) == [1]
-- A drag past the page edge stores the clamped place (the one drawn and saved).
#guard let s := sample.moveNote pb 4 800 0
  ((s.find? 4).map (·.kind.same (.note "on text" (.quads [q2] (some ⟨604, 703⟩))))) == some true
-- An icon stuck at the page edge answers the drag at once (the clamped corner plus the delta).
#guard let s := (Store.load [⟨9, 0, .yellow, .note "" (.point ⟨605, 5⟩)⟩]).moveNote pb 9 (-10) 0
  iconIn s 9 == some ⟨588, 0, 602, 14⟩
-- Highlights, free text, ink and missing ids are left alone.
#guard sameMarks (sample.moveNote pb 1 5 5).marks sample.marks &&
  sameMarks (sample.moveNote pb 99 5 5).marks sample.marks &&
  sameMarks (sample.moveNote pb 3 5 5).marks sample.marks
-- Moving a saved note is a change (dirty); moving it back makes the store clean again.
private def savedNotes : Store :=
  Store.load [⟨7, 0, .red, .highlight [q1]⟩, ⟨3, 0, .blue, .note "x" (.quads [q1] none)⟩,
    ⟨5, 0, .yellow, .note "p" (.point ⟨300, 400⟩)⟩]

#guard let s := savedNotes
  !s.dirty && (s.moveNote pb 3 (-40) 5).dirty && (s.moveNote pb 5 5 5).dirty &&
  ((s.moveNote pb 3 (-40) 5).changedSaved.map (·.id)) == [3] &&
  (s.moveNote pb 3 (-40) 5).pending == 1 &&
  !((s.moveNote pb 3 (-40) 5).moveNote pb 3 40 (-5)).dirty &&
  !((s.moveNote pb 5 5 5).moveNote pb 5 (-5) (-5)).dirty
-- A moved comment stays its highlight's comment (`noteOn` compares quads only), and goes with
-- it (`removeWithComment`).
#guard let s := savedNotes.moveNote pb 3 (-40) (-60)
  ((s.find? 7).bind s.commentOf |>.map (·.id)) == some 3 &&
  ((s.find? 3).map s.isComment) == some true && s.noteOn 0 [q1] == some 3 &&
  ((s.removeWithComment 7).marks.map (·.id)) == #[5] &&
  (s.removeWithComment 7).deletedSaved == [7, 3] &&
  ((s.removeWithComment 3).marks.map (·.id)) == #[7, 5]
-- Free text and ink (task 9.9): boxes from the Core layout, hit above highlights, edits.
private def ed : Store :=
  let (s, _) := sample.add 0 .yellow (.freeText "Hi" ⟨100, 710⟩ 12 (255, 0, 0))
  let (s, _) := s.add 0 .yellow (.ink [[⟨400, 400⟩, ⟨420, 430⟩]] 2 100 (0, 0, 255))
  s

private def ftKind (t : String) (sz : Nat) (c : Rgb) : Kind := .freeText t ⟨100, 710⟩ sz c

#guard ((ed.find? 6).bind Mark.box) == some ⟨398, 398, 422, 432⟩
#guard ed.hitAt pb 0 ⟨105, 700⟩ == some 5 && ed.hitAt pb 0 ⟨410, 410⟩ == some 6
#guard ((ed.find? 5).map Mark.hex) == some "#FF0000" && ((ed.find? 6).map Mark.text) == some ""
#guard ((((ed.setText 5 "Bye").setRgb 5 (0, 0, 0)).setSize 5 20).find? 5).map
  (·.kind.same (ftKind "Bye" 20 (0, 0, 0))) == some true
#guard (((ed.translate 6 10 (-5)).addStroke 6 [⟨1, 1⟩]).find? 6).map (·.kind.same
  (.ink [[⟨410, 395⟩, ⟨430, 425⟩], [⟨1, 1⟩]] 2 100 (0, 0, 255))) == some true
#guard ((ed.setOpacity 6 50).find? 6).map
  (·.kind.same (.ink [[⟨400, 400⟩, ⟨420, 430⟩]] 2 50 (0, 0, 255))) == some true
-- Which stroke joins a drawing (task 28.2): equal settings join, also after a joined stroke.
#guard ed.inkJoins 6 0 2 100 (0, 0, 255)
#guard (ed.addStroke 6 [⟨1, 1⟩]).inkJoins 6 0 2 100 (0, 0, 255)
-- Another thickness, opacity or colour (each component) starts a new mark.
#guard !ed.inkJoins 6 0 3 100 (0, 0, 255)
#guard !ed.inkJoins 6 0 2 99 (0, 0, 255)
#guard !ed.inkJoins 6 0 2 100 (1, 0, 255) && !ed.inkJoins 6 0 2 100 (0, 1, 255) &&
  !ed.inkJoins 6 0 2 100 (0, 0, 254)
-- Another page, a saved mark, a mark that is not ink, an unknown and a deleted id never join.
#guard !ed.inkJoins 6 1 2 100 (0, 0, 255)
#guard let s := Store.load [⟨7, 0, .yellow, .ink [[⟨1, 1⟩]] 2 100 (0, 0, 255)⟩]
  s.isSaved 7 && !s.inkJoins 7 0 2 100 (0, 0, 255)
#guard !ed.inkJoins 5 0 12 100 (255, 0, 0) && !ed.inkJoins 1 0 2 100 (0, 0, 255)
#guard !ed.inkJoins 99 0 2 100 (0, 0, 255) && !(ed.remove 6).inkJoins 6 0 2 100 (0, 0, 255)
#guard let s := Store.load [⟨7, 0, .yellow, .freeText "x" ⟨1, 2⟩ 10 (0, 0, 0)⟩]
  !s.dirty && (s.translate 7 1 0).dirty && (s.setSize 7 11).dirty && !(s.setOpacity 7 3).dirty
-- Undo/redo (task 10.7). An edit, recorded, then undone gives back the marks; redo again.
private def applyEdit (hs : History × Store) (f : Store → Store) (merge : Bool := false) :
    History × Store :=
  let s := f hs.2
  (hs.1.record s.marks merge, s)

private def undo? (hs : History × Store) : Option (History × Store) := hs.1.undo hs.2
private def redo? (hs : History × Store) : Option (History × Store) := hs.1.redo hs.2

#guard let hs := applyEdit (History.start sample.marks, sample) (·.recolor 1 .pink)
  hs.1.canUndo && !hs.1.canRedo &&
  ((undo? hs).map fun (h, s) => sameMarks s.marks sample.marks && h.canRedo && !h.canUndo) ==
    some true &&
  (((undo? hs).bind redo?).map fun (h, s) => sameMarks s.marks hs.2.marks && h.canUndo) ==
    some true
-- Identical marks record nothing; a new edit clears redo.
#guard (History.start sample.marks |>.record sample.marks).past.isEmpty
#guard let hs := applyEdit (History.start sample.marks, sample) (·.remove 2)
  ((undo? hs).map fun u => (applyEdit u (·.setText 2 "x")).1.canRedo) == some false
-- Saved marks (9.5g): undoing an edit or a delete makes the document clean again, and the
-- deleted saved mark comes back as saved; redo makes it dirty again.
#guard let s0 := Store.load [⟨7, 0, .red, .highlight [q1]⟩, ⟨3, 0, .blue, .note "x" (.quads [q1] none)⟩]
  let hs := applyEdit (applyEdit (History.start s0.marks, s0) (·.recolor 7 .green))
    (·.removeWithComment 7)
  hs.2.dirty && hs.2.pending == 2 &&
  ((undo? hs).map fun (_, s) => s.dirty && s.deletedSaved.isEmpty && (s.find? 3).isSome) ==
    some true &&
  (((undo? hs).bind undo?).map fun (_, s) => !s.dirty && s.isSaved 7) == some true &&
  ((((undo? hs).bind undo?).bind redo?).map fun (_, s) => s.dirty) == some true
-- Ids stay fresh after undoing an addition.
#guard let hs := applyEdit (History.start sample.marks, sample) (·.add 0 .red (.highlight [q1]) |>.1)
  ((undo? hs).map fun (_, s) => (s.add 0 .red (.highlight [q1])).2) == some 6
-- One slider drag (merge steps after a seal) is one undo step; a later drag is another.
#guard let s0 : Store := (sample.add 0 .yellow (.ink [[⟨1, 1⟩, ⟨2, 2⟩]] 2 100 (0, 0, 0))).1
  let hs := (History.start s0.marks, s0)
  let hs := applyEdit hs (·.setSize 5 3) true
  let hs := applyEdit hs (·.setSize 5 4) true
  let hs := applyEdit hs (·.setSize 5 5) true
  let hs := applyEdit (hs.1.seal, hs.2) (·.setSize 5 9) true
  hs.1.past.length == 2 &&
  ((undo? hs).map fun (_, s) => (s.find? 5).map (·.kind.same (.ink [[⟨1, 1⟩, ⟨2, 2⟩]] 5 100 (0, 0, 0)))) ==
    some (some true) &&
  (((undo? hs).bind undo?).map fun (_, s) => sameMarks s.marks s0.marks) == some true
-- One note drag (task 16.2: `seal` on press, every motion step recorded with `merge`) is one
-- undo step; undoing it puts the saved note back and makes the store clean; redo moves it again.
#guard let s0 := savedNotes
  let hs := (History.start s0.marks, s0)
  let hs := applyEdit (hs.1.seal, hs.2) (·.moveNote pb 3 (-2) 1) true
  let hs := applyEdit hs (·.moveNote pb 3 (-3) (-4)) true
  let hs := applyEdit hs (·.moveNote pb 3 (-10) 10) true
  let hs := applyEdit (hs.1.seal, hs.2) (·.moveNote pb 5 (-7) 0) true
  let hs := applyEdit hs (·.moveNote pb 5 (-7) 0) true
  hs.1.past.length == 2 && hs.2.dirty &&
  iconIn hs.2 3 == some ⟨150, 714, 158, 722⟩ &&
  iconIn hs.2 5 == some ⟨286, 386, 300, 400⟩ &&
  ((undo? hs).map fun (_, s) => s.dirty && (s.find? 5).map (·.same ⟨5, 0, .yellow, .note "p" (.point ⟨300, 400⟩)⟩) == some true) ==
    some true &&
  (((undo? hs).bind undo?).map fun (h, s) => !s.dirty && !h.canUndo) == some true &&
  ((((undo? hs).bind undo?).bind redo?).map fun (_, s) =>
    s.dirty && iconIn s 3 == some ⟨150, 714, 158, 722⟩) == some true
-- A non-merge edit after a drag starts its own step.
#guard let hs := applyEdit (History.start sample.marks, sample) (·.recolor 1 .red) true
  (applyEdit hs (·.recolor 1 .blue)).1.past.length == 2
-- The depth is capped: 150 edits keep the newest 100 steps.
private def edits150 : History × Store :=
  (List.range 150).foldl (fun hs i => applyEdit hs (·.setText 2 (toString i)))
    (History.start sample.marks, sample)

#guard let hs := edits150
  hs.1.past.length == historyCap &&
  ((List.range 100).foldl (fun hs _ => hs.bind undo?) (some hs)).map
    (fun (h, s) => (!h.canUndo, h.future.length, (s.find? 2).map (·.text))) ==
    some (true, 100, some "49")
-- A point note's point counts for `sameMarks` (`Mark.same` ignores it).
#guard !sameMarks #[⟨1, 0, .yellow, .note "" (.point ⟨1, 1⟩)⟩] #[⟨1, 0, .yellow, .note "" (.point ⟨2, 1⟩)⟩]
-- Multiply: white takes the colour, black stays black, alpha is kept.
#guard mul8 255 0x98 == 0x98 && mul8 0 0xFF == 0 && mul8 128 128 == 64
#guard (multiplyRect (ByteArray.mk #[255, 255, 255, 255, 0, 0, 0, 255]) 2 0 0 2 1
  Color.green.rgb).toList == [0x53, 0xFF, 0xBC, 255, 0, 0, 0, 255]
#guard (multiplyRect (ByteArray.mk #[255, 255, 255, 255, 255, 255, 255, 255]) 2 1 0 2 1
  Color.yellow.rgb).toList == [255, 255, 255, 255, 255, 255, 0x98, 255]
-- Out-of-range rectangles are clipped.
#guard (multiplyRect (ByteArray.mk #[255, 255, 255, 255]) 1 0 0 5 5 Color.red.rgb).toList ==
  [0xFF, 0x4F, 0x5F, 255]
-- Pixel rectangles at zoom 1 (y flipped about the page box) and zoom 2, rotated 90°.
#guard pixelRect 1 .r0 pb 612 792 q1 == some (100, 84, 166, 94)
#guard pixelRect 2 .r0 pb 1224 1584 q1 == some (200, 168, 332, 188)
#guard (pixelRect 1 .r90 pb 792 612 q1).map (fun (x0, y0, x1, y1) => (x1 - x0, y1 - y0)) ==
  some (10, 66)
#guard pixelRect 1 .r0 pb 612 792 ⟨700, 0, 800, 10⟩ == none

-- Task 16.12: on a window, `pixelRectAt` is `pixelRect` moved by the window's corner.
#guard pixelRectAt 2 .r0 pb 0 0 1224 1584 q1 == pixelRect 2 .r0 pb 1224 1584 q1
#guard pixelRectAt 2 .r0 pb 256 128 64 64 q1 == some (0, 40, 64, 60)

/-- A non-uniform test image (`W × H`, RGBA), so that a multiply lands differently per pixel. -/
private def ramp (W H : Nat) : ByteArray :=
  ByteArray.mk ((Array.range (4 * W * H)).map fun i => UInt8.ofNat (if i % 4 == 3 then 255 else i % 251))

-- **Tiles composite like the whole page** (task 16.12): on a 60 × 40 page box at zoom 3/2 in
-- every rotation, the marks multiplied into each 16 × 16 tile (the last row and column
-- clipped) equal the same crop of the whole image with the marks multiplied in — a highlight
-- with a quad across tile edges, a thin one, and one partly outside the page.
#guard
  let pb : Box := ⟨0, 0, 60, 40⟩
  let m : Mark := ⟨1, 0, .yellow, .highlight [⟨5, 7, 37, 21⟩, ⟨40, 30, 41, 31⟩, ⟨50, -5, 70, 12⟩]⟩
  let m2 : Mark := ⟨2, 0, .pink, .highlight [⟨10, 10, 30, 35⟩]⟩
  [Doc.Rotation.r0, .r90, .r180, .r270].all fun rot =>
    let z : Rat := 3 / 2
    let s := Raster.Geom.screenSize z rot pb
    let W := s.1.ceil.toNat
    let H := s.2.ceil.toNat
    let whole := composite z rot pb W H (ramp W H) [m, m2]
    (List.range ((W + 15) / 16)).all fun c => (List.range ((H + 15) / 16)).all fun r =>
      let ox := 16 * c
      let oy := 16 * r
      let w := min 16 (W - ox)
      let h := min 16 (H - oy)
      compositeAt z rot pb ox oy w h (cropRgba (ramp W H) W ox oy w h) [m, m2] ==
        cropRgba whole W ox oy w h

end LeanPdf.Shell.App.Marks
