import LeanPdf.Shell.Gui.Canvas.Layout
import LeanGtk.Layout.Scroll

/-!
# The canvas: its scrollbars (task 30.11)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The bars are part of the canvas's own
picture. lean-gtk's `Scrollbar` is vertical only and a widget of its own, and its `ScrollView` keeps the
position to itself. The geometry is lean-gtk's `Scroll.Bar`, whose theorems hold as they stand: the thumb
lies in the trough (`position_bounds`) and no drag leaves the document (`offsetAt_bounds`).

The vertical bar's strip is always there, so that a fit does not depend on the number of pages; the
horizontal one only if a page is too wide. A document can hide both (`Part.bare`).

A press on the thumb holds it; one beside it scrolls by nine tenths of a view towards the pointer. The
toolkit reports the pointer while the button is held, also outside the window
(`Adjustment.point`).
-/

namespace LeanPdf.Shell.Gui.Canvas

open LeanGtk (Len Point IRect)

/-- The bar of an axis: its trough is as long as the view of the pages. -/
def Part.bar (c : Part) (a : Axis) : LeanGtk.Scroll.Bar :=
  let (content, view) := match a with
    | .x => (c.region.1, c.port.1)
    | .y => (c.region.2, c.port.2)
  { axis := ⟨.ofPx content, .ofPx view⟩, track := .ofPx view, minThumb := .ofPx (2 * c.strip : Nat) }

/-- The scroll position of an axis. -/
def Part.offset (c : Part) : Axis → Nat
  | .x => c.left
  | .y => c.top

/-- The bar of the axis is shown. -/
def Part.hasBar (c : Part) : Axis → Bool
  | .x => !c.bare && !c.places.isEmpty && c.port.2 < c.view.2
  | .y => !c.bare && !c.places.isEmpty

/-- A point of the canvas in device pixels. -/
def device (o : Options) (p : Point) : Int × Int := (o.scale.edge p.x, o.scale.edge p.y)

/-- The bar at a point of the canvas (device pixels). -/
def Part.barAt (c : Part) (x y : Int) : Option Axis :=
  if c.hasBar .y && c.port.1 ≤ x && y < c.port.2 then some .y
  else if c.hasBar .x && c.port.2 ≤ y && x < c.port.1 then some .x
  else none

/-- **Whether a point of the canvas shows pages**, not a scrollbar or the corner between them: a press
elsewhere is not one on the pages (row 30.12). -/
def Part.onPages (c : Part) (o : Options) (p : Point) : Bool :=
  let (x, y) := device o p
  0 ≤ x && x < c.port.1 && 0 ≤ y && y < c.port.2

/-- What a press does. -/
inductive Press where
  /-- Holds the thumb. -/
  | grab (axis : Axis) (grip : Len)
  /-- Scrolls by a view, forward or back. -/
  | turn (axis : Axis) (forward : Bool)
  /-- Nothing on the bars. -/
  | pages

/-- What a press at a point (device pixels) does. -/
def Part.press (c : Part) (x y : Int) : Press :=
  match c.barAt x y with
  | none => .pages
  | some a =>
    let at' : Len := .ofPx (if a == .x then x else y)
    let start := (c.bar a).position (.ofPx (c.offset a))
    if at' < start then .turn a false
    else if at' < start + (c.bar a).thumb then .grab a (at' - start)
    else .turn a true

/-- The scroll position for a thumb held at `grip` while the pointer is at `at'` along the bar. -/
def Part.dragged (c : Part) (a : Axis) (grip : Len) (at' : Int) : Nat :=
  (((c.bar a).offsetAt (.ofPx at' - grip)).units / 64).toNat

/-- **A drag stays in the document.** -/
theorem Part.dragged_le (c : Part) (a : Axis) (grip : Len) (at' : Int) :
    c.dragged a grip at' ≤ (match a with | .x => c.region.1 - c.port.1 | .y => c.region.2 - c.port.2) := by
  have h := ((c.bar a).offsetAt_bounds (.ofPx at' - grip)).2
  have e (m n : Nat) : (LeanGtk.Scroll.Axis.maxOffset ⟨.ofPx m, .ofPx n⟩).units ≤ 64 * (m - n : Nat) := by
    unfold LeanGtk.Scroll.Axis.maxOffset
    have : (max (0 : Len) (.ofPx m - .ofPx n)).units = max 0 ((m : Int) * 64 - n * 64) := by
      change (if (0 : Len).units ≤ (Len.ofPx m - Len.ofPx n).units then _ else _ : Len).units = _
      change (if (0 : Int) ≤ (m : Int) * 64 - n * 64 then Len.ofPx m - Len.ofPx n else 0 : Len).units = _
      split
      · change (m : Int) * 64 - n * 64 = _; omega
      · change (0 : Int) = _; omega
    dsimp only
    rw [this]
    omega
  rw [Len.le_iff] at h
  unfold Part.dragged
  cases a
  · have := e c.region.1 c.port.1
    simp only [Part.bar] at h ⊢
    omega
  · have := e c.region.2 c.port.2
    simp only [Part.bar] at h ⊢
    omega

/-- The trough and the thumb of a bar on the screen, for the canvas's frame. -/
def Part.barRects (c : Part) (a : Axis) (frame : IRect) : IRect × IRect :=
  let b := c.bar a
  let start := (b.position (.ofPx (c.offset a))).units / 64
  let stop := ((b.position (.ofPx (c.offset a)) + b.thumb).units + 63) / 64
  let gap : Int := (c.strip / 5 : Nat)
  match a with
  | .y =>
    let x := frame.x0 + c.port.1
    (⟨x, frame.y0, x + c.strip, frame.y0 + c.port.2⟩,
      ⟨x + gap, frame.y0 + start, x + c.strip - gap, frame.y0 + stop⟩)
  | .x =>
    let y := frame.y0 + c.port.2
    (⟨frame.x0, y, frame.x0 + c.port.1, y + c.strip⟩,
      ⟨frame.x0 + start, y + gap, frame.x0 + stop, y + c.strip - gap⟩)

end LeanPdf.Shell.Gui.Canvas
