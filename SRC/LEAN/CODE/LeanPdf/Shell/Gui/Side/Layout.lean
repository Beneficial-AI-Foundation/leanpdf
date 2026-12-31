import LeanPdf.Shell.Gui.Chrome.Layout

/-!
# Where the side bar and what is in it are (task 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. Logical pixels; boxes are in the
coordinates of the window's content, as those of the bars (`Chrome/Layout.lean`).
-/

namespace LeanPdf.Shell.Gui.Side

open LeanPdf LeanPdf.Shell.App
open Chrome (Box)

/-- What the document has for the side bar. -/
def content (s : State) : Sidebar.Content :=
  { hasOutline := s.side.outline.any (!·.isEmpty)
    hasAttachments := !s.side.files.isEmpty
    hasLayers := !s.side.layerRows.isEmpty }

/-- Whether the side bar is in the window. -/
def visible (s : State) : Bool := s.opts.bars && s.side.shown && !s.pages.isEmpty

/-- The width of the divider. -/
def divider : Int := 6

/-- A width that leaves room for the switcher and for the pages. -/
def fitWidth (s : State) (w : Int) : Int :=
  let (width, _) := Chrome.inner s
  max 150 (min w (min 640 (width - 160)))

/-- The side bar with its divider. -/
def box (s : State) : Box :=
  let (_, h) := Chrome.inner s
  let top := Chrome.heightOf (Chrome.above s)
  ⟨0, top, fitWidth s s.side.width, max 0 (h - top - Chrome.heightOf (Chrome.below s))⟩

/-- The height of the switcher and of the heading below it. -/
def head : Int := 66

/-- The part that scrolls. -/
def listBox (s : State) : Box :=
  let b := box s
  ⟨b.x, b.y + head, b.w - divider, max 0 (b.h - head)⟩

/-- The height of a row of text. -/
def rowHeight : Int := 24

/-- The height of all that a panel holds. -/
def Part.extent (p : Part) : Sidebar.Panel → Int
  | .thumbnails => p.height
  | .outline => rowHeight * p.outlineSeen.size
  | .attachments => rowHeight * p.files.size
  | .layers => rowHeight * p.layerSeen.size

/-- The scroll position nearest to `y`. -/
def clampTop (s : State) (p : Part) (y : Int) : Int :=
  max 0 (min y (p.extent p.panel - (listBox s).h))

/-- The scroll position of the panel that is shown. -/
def Part.top (p : Part) (s : State) : Int := clampTop s p ((p.tops.lookup p.panel).getD 0)

/-- Scrolls the panel that is shown. -/
def Part.scrollTo (p : Part) (s : State) (y : Int) : Part :=
  { p with tops := (p.panel, clampTop s p y) :: p.tops.filter (·.1 != p.panel) }

/-- Scrolls no further than needed so that `lo … hi` is in view, with a small margin. -/
def Part.see (p : Part) (s : State) (lo hi : Int) : Part :=
  let top := p.top s
  let h := (listBox s).h
  if lo - 8 < top then p.scrollTo s (lo - 8)
  else if top + h < hi + 8 then p.scrollTo s (min (hi + 8 - h) (lo - 8))
  else p

/-- The rows of text in view: the first, and how many. -/
def Part.rowsIn (p : Part) (s : State) : Nat × Nat :=
  ((p.top s / rowHeight).toNat, ((listBox s).h / rowHeight).toNat + 2)

/-- The place of row `i` of those that a panel shows. -/
def rowBox (s : State) (i : Nat) : Box :=
  let b := listBox s
  ⟨b.x, b.y + rowHeight * i - s.side.top s, b.w, rowHeight⟩

/-- The place of a thumbnail, without its label. -/
def slotBox (s : State) (t : Sidebar.ThumbSlot) : Box :=
  let b := listBox s
  ⟨b.x + (b.w - t.w) / 2, b.y + t.y - s.side.top s, t.w, t.h⟩

/-- The buttons of the switcher with their places. -/
def switches (s : State) : List (Sidebar.PanelInfo × Box) :=
  let b := box s
  (Sidebar.buttons (content s)).zipIdx.map fun (p, i) => (p, ⟨b.x + 6 + 34 * i, b.y + 4, 32, 32⟩)

end LeanPdf.Shell.Gui.Side
