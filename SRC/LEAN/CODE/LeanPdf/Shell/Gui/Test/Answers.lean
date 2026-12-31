import LeanPdf.Shell.Gui.Test.Drive
import LeanPdf.Shell.Gui.Test.Paper

/-!
# Answers of a worker, written by hand (task 30.15)

Test-only, never shipped. What the cases without a worker give the viewer (`scripted`): the facts of a
document, pages in one colour each (`colour`), an outline. A case changes what it is about and leaves the
rest to `plain`.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.Worker.Protocol

/-- The facts of a document of `n` Letter pages, with labels `1, 2, …`. -/
def facts (n : Nat) : DocFacts :=
  { repaired := false, encrypted := false
    pages := (List.range n).map fun i => ⟨⟨0, 0, 612, 792⟩, 0, toString (i + 1), 0⟩
    openSettings := {}, layers := none, attachments := ⟨[], [], 0, false⟩, protection := {}, saved := []
    store := {} }

/-- An answer of the worker. -/
def said (r : Response) : Option Answer := some (.response r 0)

/-- A picture of `w × h` pixels in one colour. -/
def plate (w h : Nat) (c : Nat × Nat × Nat) (complete : Bool := true) : Option Answer := Id.run do
  let mut b := ByteArray.emptyWithCapacity (4 * w * h)
  for _ in [: w * h] do
    b := (((b.push c.1.toUInt8).push c.2.1.toUInt8).push c.2.2.toUInt8).push 255
  return said (.image w h b complete)

/-- **A worker that does what it should**, for a document with these facts and this outline: page `p` is a
plate in the colour `paint p`. -/
def painted (paint : Nat → Nat × Nat × Nat) (f : DocFacts) (outline : List OutlineItem := []) : Request → Option Answer
  | .docFacts => said (.docFacts f)
  | .render p zoom turn _ =>
    let (w, h) := Canvas.pageSize zoom .r0 (((f.pages[p]?).map (·.crop)).getD ⟨0, 0, 612, 792⟩)
    let turned := (turn + ((f.pages[p]?).map (·.rotation)).getD 0) % 2 == 1
    if turned then plate h w (paint p) else plate w h (paint p)
  | .renderRegion p _ _ _ _ _ w h => plate w h (paint p)
  | .outline => said (.outline outline)
  | .pageInfo _ => said (.pageInfo "" 612 792 0 { faces := [], type0 := false })
  | .pageIndex .. => said (.pageIndex [] [] [])
  | .viewLinks _ => said (.viewLinks [])
  | _ => said (.error .pageFailed "not in this test")

/-- The same with the colours of `colour`. -/
def plain (f : DocFacts) (outline : List OutlineItem := []) : Request → Option Answer := painted colour f outline

/-- Runs a case on `n` pages of a worker that does what it should. -/
def onPages (n : Nat) (act : Drive → Test Unit) (opts : Options := {}) : Test Unit :=
  scripted (plain (facts n)) (fun d _ => do d.calm; act d) opts

/-! ## Looking at pages -/

/-- Writes a document into the folder of the case. -/
def Paper.save (p : Paper) (name : String) : Test System.FilePath := do
  let file := (← read).dir / name
  IO.FS.writeBinFile file p.bytes
  return file

/-- The middle of the canvas, device pixels. -/
def Drive.middle (d : Drive) : IO (Int × Int) := do
  let c ← d.canvas
  return (c.x + c.w / 2, c.y + c.h / 2)

/-- The size of page `p` in the layout. -/
def sizeOf' (s : State) (p : Nat) : Nat × Nat := ((App.View.placeOf s.canvas.places p).map fun q => (q.w, q.h)).getD (0, 0)

/-- The point of a page that is shown at a point of the canvas (device pixels). -/
def under (s : State) (x y : Nat) : Option (Nat × Raster.Geom.Pt) :=
  (s.canvas.anchor s.pages x y).map fun a => (a.page, a.pt)

/-- Where page `p` is in the window, device pixels: also the part that is not in view. `none`: it is not in the
layout. -/
def Drive.pageBox (d : Drive) (p : Nat) : IO (Option Chrome.Box) := do
  let s ← d.state
  let c ← d.canvas
  return (App.View.placeOf s.canvas.places p).map fun q =>
    ⟨c.x + q.x - s.canvas.left, c.y + q.y - s.canvas.top, q.w, q.h⟩

/-- The part of a box that lies in another one. -/
def cut (a b : Chrome.Box) : Chrome.Box :=
  let (x, y) := (max a.x b.x, max a.y b.y)
  ⟨x, y, max 0 (min (a.x + a.w) (b.x + b.w) - x), max 0 (min (a.y + a.h) (b.y + b.h) - y)⟩

/-- Checks that page `p`, a plate of `plain`, is drawn where the layout says and nowhere else: its colour fills
its box as far as it is in view, and the pixels around it are not the page's. -/
def Drive.drawn (d : Drive) (p : Nat) : Test Unit := do
  let view ← d.canvas
  let box ← need s!"page {p + 1} in the layout" (← d.pageBox p)
  let seen := cut box view
  if seen.w == 0 || seen.h == 0 then fault s!"page {p + 1} is not in view"
  else
    let n ← d.count seen (· == colour p)
    unless n == (seen.w * seen.h).toNat do fault s!"page {p + 1}: {n} of {seen.w * seen.h} pixels have its colour"
    let around := cut ⟨box.x - 2, box.y - 2, box.w + 4, box.h + 4⟩ view
    let m ← d.count around (· == colour p)
    unless m == n do fault s!"page {p + 1} is drawn over its edge"

/-- Checks that the square of page `p` is in the middle of the canvas. -/
def Drive.showsPage (d : Drive) (p : Nat) : Test Unit := do
  let (x, y) ← d.middle
  same s!"the colour in the middle, page {p + 1}" (← d.pixel x y) (colour p)

/-- Checks the current page. Without a document the page is 1 too: then the status line says why. -/
def Drive.isOn (d : Drive) (what : String) (p : Nat) : Test Unit := do
  if (← d.state).pages.isEmpty then fault s!"{what}: no document is open: {← d.status}"
  same s!"{what}: page" ((← d.state).canvas.page + 1) (p + 1)

end LeanPdf.Shell.Gui.Test
