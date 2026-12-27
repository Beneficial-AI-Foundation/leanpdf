import GuiTests.GuiEdit

/-!
# The shape of the pointer (task 30.36)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure checks, run by the elaborator. Seven pages as in
`GuiTests/GuiOverlay.lean`. That lean-gtk asks for the shape after every step is proved there
(`LeanGtk/Spec/Correctness/PointerShape.lean`); the cases `gui.tool.cursors` look at the window.
-/

namespace GuiTests.GuiShape

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.Gui LeanPdf.Shell.App
open GuiTests.Dispatch GuiTests.GuiOverlay GuiTests.GuiEdit

/-- Every name that the table of the Tk viewer has is known here; only the default has no shape. -/
theorem shapes_known (m : Toolbar.Mode) (h : Toolbar.Hit) :
    (shapeOf (Toolbar.cursorFor m h)).isNone = (Toolbar.cursorFor m h == "") := by
  cases m <;> cases h <;> rfl

/-- Nothing is missing of the pictures: they are not the subject here. -/
def ready (s : State) : State := { s with canvas := { s.canvas with failed := List.range 7 } }

/-- The pages rest in view: the end of `Overlay.restNs`, and the answers. -/
def rest (s : State) (links : Nat → List Worker.Protocol.ViewLink := fun _ => []) : State :=
  answered (links := links) (s := after (ready s) [.overlay .rested]) (n := 9)

/-- A link over the word "cat". -/
def links (p : Nat) : List Worker.Protocol.ViewLink := if p == 0 then [⟨⟨96, 680, 114, 690⟩, .goto 3 none none⟩] else []

/-- The marks: a highlight and two notes. -/
def marks : List Marks.Mark := [
  { id := 0, page := 0, color := .yellow, kind := .highlight [⟨72, 400, 96, 410⟩] },
  { id := 1, page := 0, color := .yellow, kind := .note "a note" (.point ⟨300, 500⟩) },
  { id := 2, page := 0, color := .yellow, kind := .note "about" (.quads [⟨72, 700, 96, 710⟩] none) }]

/-- With texts, links and marks. -/
def page : State := rest (with' marks) links

/-- The shape at a point of page 1. -/
def shape (s : State) (x y : Int) : Option LeanGtk.PointerShape := s.shapeAt (at' s 0 x y)

-- Text, a link over text, marks, and nothing.
#guard shape page 130 705 == some .text && shape page 104 685 == some .pointer && shape page 80 405 == some .pointer &&
  shape page 80 705 == some .pointer && shape page 300 300 == none && shape page 116 685 == none
-- The other tools: Add text writes over a link too, Draw draws everywhere.
#guard
  let s := after page [.edit (.tool .text)]
  shape s 104 685 == some .text && shape s 300 300 == some .text && shape s 80 405 == some .pointer
#guard
  let s := after page [.edit (.tool .draw)]
  [(104, 685), (300, 300), (80, 405)].all fun (x, y) => shape s x y == some .crosshair
-- A quick answer is the slow one, at every fourth point, with highlights and without.
#guard
  [page, after page [.edit .showAll]].all fun s =>
    (List.range 40).all fun i => (List.range 160).all fun j =>
      let p : PagePoint := ⟨0, ⟨(60 + 2 * i : Nat), (380 + 2 * j : Nat)⟩⟩
      Edit.marked s.edit p == (Edit.markAt s s.edit p).isSome &&
        s.hitAt p == Toolbar.hitOf (Edit.markAt s s.edit p).isSome (Links.linkAt ((s.overlay.links[0]?.join).getD #[]) p.pt).isSome
          ((s.overlay.cells 0).any fun c => Links.Box.contains c.box p.pt)
-- Without documents and beside the pages, on the scrollbar: the arrow.
#guard (start.shapeAt ⟨.ofPx 300, .ofPx 300⟩).isNone
#guard (page.shapeAt ⟨.ofPx (page.canvas.port.1 + 5), .ofPx 100⟩).isNone && (page.shapeAt ⟨.ofPx (-1), .ofPx 100⟩).isNone

-- Pages in view that rest: their texts and links are asked for once, and not while the pages move.
#guard
  let s := with'
  let s := after s [.overlay .look]
  let wants (s : State) : Nat := (s.asked.filter fun (w, _) => match w with | .text .. | .links .. => true | _ => false).length
  let ready := ready s
  s.overlay.looking.isSome && wants s == 0 && wants (after ready [.overlay .rested]) == 2 * ready.canvas.inView.length &&
    wants (after ready [.canvas (.scroll 0 50), .canvas .step, .overlay .rested]) == 0

end GuiTests.GuiShape
