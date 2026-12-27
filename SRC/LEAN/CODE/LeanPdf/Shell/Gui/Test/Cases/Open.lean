import LeanPdf.Shell.Gui.Test.Answers

/-!
# Cases: opening a file, the start and the end (task 30.15)

Test-only, never shipped.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf.Shell

/-- Writes a document into the folder of the case. -/
def Paper.save (p : Paper) (name : String) : Test System.FilePath := do
  let file := (← read).dir / name
  IO.FS.writeBinFile file p.bytes
  return file

/-- The middle of the canvas, device pixels. -/
def Drive.middle (d : Drive) : IO (Int × Int) := do
  let c ← d.canvas
  return (c.x + c.w / 2, c.y + c.h / 2)

/-- Checks that the square of page `p` is in the middle of the canvas. -/
def Drive.showsPage (d : Drive) (p : Nat) : Test Unit := do
  let (x, y) ← d.middle
  same s!"the colour in the middle, page {p + 1}" (← d.pixel x y) (colour p)

/-- The cases of this file. -/
def openCases : List Case := [
  { name := "gui.open.basic", needs := .worker
    what := "a file is opened, its pages are drawn by the worker, Page Down goes on"
    run := do
      onFile (← (squares 2).save "two.pdf") fun d => do
        d.showsPage 0
        d.reads "page 1/2"
        same "title" (← d.title) "two.pdf - page 1/2 - LeanPDF"
        d.key .end
        d.calm
        d.showsPage 1
        same "title" (← d.title) "two.pdf - page 2/2 - LeanPDF" }]

end LeanPdf.Shell.Gui.Test
