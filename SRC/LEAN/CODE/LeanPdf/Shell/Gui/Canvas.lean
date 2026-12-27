import LeanPdf.Shell.Gui.Update

/-!
# How the state looks (task 30.9)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §2.3. Pure. The canvas is one custom view that
fills the window. Its display list has a fixed shape, on which the speed of scrolling depends:
lean-gtk's `Graphics/Fast/PageShift.lean` moves the old picture and draws only the exposed strip when
two frames differ by a vertical shift of the same list of clipped, transformed images. Therefore

* a page without an image is a **1 × 1 white image** stretched over its place, not a rectangle;
* the list holds whole blocks of pages (`block`), not just those in view, so it rarely changes while
  the document scrolls;
* the canvas is the only view in the window, and the grey around the pages is the window's background.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf.Shell.App LeanGtk

/-- The colour around the pages, as in the Tk viewer's light theme. -/
def background : Rgba := .ofRgb 0xf0 0xf0 0xf4

/-- The paper of a page that has no image yet. -/
def sheet : Image := ⟨1, 1, ⟨#[255, 255, 255, 255]⟩, rfl⟩

/-- The display list holds the pages in blocks of this many. -/
def block : Nat := 32

/-- One page whose top left corner is at `(x, y)` of the canvas. -/
def paper (image : Option Image) (x y : Int) (w h : Nat) : DisplayList :=
  let frame : IRect := ⟨x, y, x + w, y + h⟩
  .clip (.rect frame) <| match image with
    | some i => .transform ⟨1, 0, 0, 1, x, y⟩ (.image i .nearest)
    | none => .transform ⟨w, 0, 0, h, x, y⟩ (.image sheet .nearest)

/-- The pages of all blocks that reach into the view. -/
def State.draw (s : State) (frame : IRect) : DisplayList :=
  let pages := View.visiblePages s.places s.top (s.top + s.view.2)
  let lo := (pages.head?.getD 0) / block * block
  let hi := ((pages.getLast?.getD 0) / block + 1) * block
  .container <| (s.places.extract lo hi).toList.map fun p =>
    paper (s.images[p.page]?.join) (frame.x0 + p.x - s.left) (frame.y0 + p.y - s.top) p.w p.h

/-- The canvas. As the only view of the window it fills it; beside other views it must be given its
size as `minimum`, because a custom view takes no more than that from a stack. -/
def canvas (s : State) (minimum : Size := ⟨.ofPx 1, .ofPx 1⟩) : View Msg :=
  .emit {
    kind := .custom "PageCanvas"
    props := {
      minimum, clipped := true,
      accessibilityLabel := some "Pages", accessibilityRole := some .image,
      draw := some fun frame _ _ => s.draw frame }
    handlers := { onAdjust := some fun
      | .wheel d => some (.wheel d)
      | _ => none } }

/-- The window's title: the document and the last failure. -/
def title (s : State) : String :=
  let name := if s.opts.name.isEmpty then "LeanPDF" else s!"{s.opts.name} - LeanPDF"
  let text := match s.error with
    | some e => s!"{name} ({e})"
    | none => name
  -- lean-gtk refuses a title with a NUL character
  String.ofList (text.toList.map fun c => if c.toNat < 32 then ' ' else c)

/-- **The program**: the state at the start, `update`, the window, and the events it listens to. -/
def program (opts : Options) : Program State Msg Fx Replies where
  init :=
    let s := State.initial opts
    let (t, timer) := s.watch
    (t, s.await factsSerial ++ timer)
  update := update
  scene s := { Window (title s) (canvas s) with
    options := { initial := some ⟨.ofPx s.opts.size.1, .ofPx s.opts.size.2⟩, minimum := some ⟨200, 200⟩ } }
  subscriptions _ := [.rawKeys .key, .windowEvents .window]
  onEffect _ r := some (.answers r)

end LeanPdf.Shell.Gui
