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
plate in the colour of `p`. -/
def plain (f : DocFacts) (outline : List OutlineItem := []) : Request → Option Answer
  | .docFacts => said (.docFacts f)
  | .render p zoom turn _ =>
    let (w, h) := Canvas.pageSize zoom .r0 (((f.pages[p]?).map (·.crop)).getD ⟨0, 0, 612, 792⟩)
    let turned := (turn + ((f.pages[p]?).map (·.rotation)).getD 0) % 2 == 1
    if turned then plate h w (colour p) else plate w h (colour p)
  | .renderRegion p _ _ _ _ _ w h => plate w h (colour p)
  | .outline => said (.outline outline)
  | .pageInfo _ => said (.pageInfo "" 612 792 0 { faces := [], type0 := false })
  | .pageIndex .. => said (.pageIndex [] [] [])
  | .viewLinks _ => said (.viewLinks [])
  | _ => said (.error .pageFailed "not in this test")

/-- Runs a case on `n` pages of a worker that does what it should. -/
def onPages (n : Nat) (act : Drive → Test Unit) (opts : Options := {}) : Test Unit :=
  scripted (plain (facts n)) (fun d _ => do d.calm; act d) opts

end LeanPdf.Shell.Gui.Test
