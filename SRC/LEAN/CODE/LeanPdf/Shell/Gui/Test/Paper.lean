import Init.System.IO

/-!
# Small documents for the test sessions (task 30.15)

Test-only, never shipped. Writes PDF files with an exact cross-reference table, so that the cases with the
real worker need no other program. Page `i` has a square in a colour of its own (`colour`), by which a case
sees in the window's pixels which page is there.
-/

namespace LeanPdf.Shell.Gui.Test

/-- The colours of the squares, one for each page: red, green, blue. -/
def colours : List (Nat × Nat × Nat) :=
  [(255, 0, 0), (0, 153, 0), (0, 0, 255), (255, 153, 0), (153, 0, 204), (0, 204, 204)]

/-- The colour of page `i`. -/
def colour (i : Nat) : Nat × Nat × Nat := (colours[i % colours.length]?).getD (0, 0, 0)

/-- A page. -/
structure Sheet where
  /-- Width, points. -/
  w : Nat := 612
  /-- Height. -/
  h : Nat := 792
  /-- What it draws. -/
  content : String
  /-- More entries of its dictionary. -/
  extra : String := ""

/-- The square of page `i`: 300 points wide, in the middle of a Letter page. -/
def square (i : Nat) : String :=
  let (r, g, b) := colour i
  s!"{part r} {part g} {part b} rg 156 246 300 300 re f\n"
where
  /-- A colour's part as PDF writes it. -/
  part (n : Nat) : String := if n == 255 then "1" else s!"0.{((n * 1000 + 127) / 255)}"

/-- A document. Object 1 is the catalog, 2 the page tree, `3 + 2 i` page `i` and `4 + 2 i` its content; then
come `objects`. -/
structure Paper where
  /-- The pages. -/
  sheets : List Sheet
  /-- More entries of the catalog. -/
  catalog : String := ""
  /-- More objects. -/
  objects : List String := []
  /-- More entries of the trailer. -/
  trailer : String := ""

/-- The number of the first of `Paper.objects` in a document of `n` pages. -/
def freeObject (n : Nat) : Nat := 3 + 2 * n

/-- The object of page `i`. -/
def pageObject (i : Nat) : Nat := 3 + 2 * i

/-- A stream object. -/
def stream (dict data : String) : String := s!"<< {dict} /Length {data.utf8ByteSize} >>\nstream\n{data}\nendstream"

/-- **The file.** -/
def Paper.bytes (p : Paper) : ByteArray := Id.run do
  let n := p.sheets.length
  let kids := " ".intercalate ((List.range n).map fun i => s!"{pageObject i} 0 R")
  let pages := p.sheets.zipIdx.flatMap fun (s, i) =>
    [s!"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {s.w} {s.h}] /Contents {4 + 2 * i} 0 R {s.extra} >>",
      stream "" s.content]
  let objects := [s!"<< /Type /Catalog /Pages 2 0 R {p.catalog} >>",
    s!"<< /Type /Pages /Count {n} /Kids [{kids}] >>"] ++ pages ++ p.objects
  let mut out := "%PDF-1.7\n".toUTF8
  let mut offsets : List Nat := []
  for (o, i) in objects.zipIdx do
    offsets := out.size :: offsets
    out := out ++ s!"{i + 1} 0 obj\n{o}\nendobj\n".toUTF8
  let start := out.size
  let entry (n : Nat) : String := "".pushn '0' (10 - (toString n).length) ++ s!"{n} 00000 n \n"
  return out ++ (s!"xref\n0 {objects.length + 1}\n0000000000 65535 f \n" ++
    String.join (offsets.reverse.map entry) ++
    s!"trailer\n<< /Size {objects.length + 1} /Root 1 0 R {p.trailer} >>\nstartxref\n{start}\n%%EOF\n").toUTF8

/-- `n` pages with their squares and nothing else. -/
def squares (n : Nat) : Paper := { sheets := (List.range n).map fun i => { content := square i } }

end LeanPdf.Shell.Gui.Test
