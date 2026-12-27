import LeanPdf.Shell.Gui.Test.Answers

/-!
# Pages with text for the cases about selecting, finding, links and marks (task 30.15a)

Test-only, never shipped. A `Booklet` says what is written where. It is both a file for the real worker
(`Booklet.paper`, in Courier at 10 points, whose characters are 6 points wide) and the answers of a scripted
one (`Booklet.answer`), so a case finds a word in the same place in both: `spot`, `over`, `sweep`. The pages are
white, with black squares where a case wants to see what a colour does to ink.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App LeanPdf.Shell.Worker.Protocol
open Raster.Geom (Box)

/-- A line of text, its left end and its baseline, points. -/
abbrev Line := String × Int × Int

/-- The colour of paper. -/
def white : Nat × Nat × Nat := (255, 255, 255)

/-- A page. -/
structure Leaf where
  /-- The text. -/
  lines : List Line
  /-- Black rectangles: left, bottom, width, height. -/
  ink : List (Int × Int × Int × Int) := []
  /-- Its links. -/
  links : List ViewLink := []
  /-- More of its content, for the file. -/
  content : String := ""
  /-- More entries of its dictionary, for the file. -/
  extra : String := ""
  /-- Its rotation, quarter turns. -/
  turn : Nat := 0

/-- A document. -/
structure Booklet where
  /-- The pages. -/
  leaves : List Leaf
  /-- The marks it already has (scripted only). -/
  store : StoreFacts := {}
  /-- More objects of the file. -/
  objects : List String := []
  /-- More entries of the font resources of every page. -/
  fonts : String := ""

/-- The cells of lines, as the worker sends them. -/
def cellsOf (lines : List Line) : List Cell :=
  lines.zipIdx.flatMap fun ((t, x, y), n) =>
    let chars := t.toList
    (chars.zipIdx.filter (·.1 != ' ')).map fun (c, i) =>
      { text := String.singleton c, line := n, box := ⟨x + 6 * i, y - 2, x + 6 * i + 6, y + 8⟩
        sep := if i == 0 then (if n == 0 then "" else "\n") else if chars[i - 1]? == some ' ' then " " else "" }

/-- The answer with this text. -/
def textAnswer (lines : List Line) : Option Answer :=
  let cells := cellsOf lines
  said (.pageIndex cells (lines.map fun _ => 0) (cells.map fun _ => false))

/-- The facts of the document. -/
def Booklet.facts (b : Booklet) : DocFacts :=
  let f := Test.facts b.leaves.length
  { f with store := b.store, pages := (f.pages.zip b.leaves).map fun (p, l) => { p with rotation := l.turn } }

/-- **A worker that has this document open.** -/
def Booklet.answer (b : Booklet) : Request → Option Answer
  | .pageIndex p _ => textAnswer ((b.leaves[p]?.map (·.lines)).getD [])
  | .viewLinks p => said (.viewLinks ((b.leaves[p]?.map (·.links)).getD []))
  | r => painted (fun _ => white) b.facts [] r

/-- A text as a string of PDF. -/
def pdfText (t : String) : String :=
  "(" ++ String.join (t.toList.map fun c => if c == '(' || c == ')' || c == '\\' then s!"\\{c}" else c.toString) ++ ")"

/-- **The same document as a file.** -/
def Booklet.paper (b : Booklet) : Paper :=
  let font := freeObject b.leaves.length
  { sheets := b.leaves.map fun l => {
      content := String.join (l.ink.map fun (x, y, w, h) => s!"0 g {x} {y} {w} {h} re f\n") ++
        String.join (l.lines.map fun (t, x, y) => s!"BT /F1 10 Tf {x} {y} Td {pdfText t} Tj ET\n") ++ l.content
      extra := s!"/Resources << /Font << /F1 {font} 0 R {b.fonts} >> >> {if l.turn == 0 then "" else s!"/Rotate {90 * l.turn}"} {l.extra}" }
    objects := "<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding >>" :: b.objects }

/-- Runs a case on the document with the real worker, in a file of the case. -/
def Booklet.onWorker (b : Booklet) (act : Drive → Test Unit) (name : String := "words.pdf") : Test Unit := do
  onFile (← b.paper.save name) act

/-- Runs a case on the document with scripted answers. -/
def Booklet.onScript (b : Booklet) (act : Drive → Script → Test Unit) (opts : Options := {}) : Test Unit :=
  scripted b.answer (fun d s => do d.calm; act d s) opts

/-! ## Where a word is -/

/-- The box of the first place where a line says `word`, page space. -/
def boxIn (l : Line) (word : String) : Box :=
  let (t, x, y) := l
  let c : Int := ((t.splitOn word).headD "").length
  ⟨x + 6 * c, y - 2, x + 6 * (c + word.length), y + 8⟩

/-- The window's pixel that shows a point of page `p`, in view or not. -/
def Drive.far (d : Drive) (p : Nat) (x y : Rat) : Test (Int × Int) := do
  let s ← d.state
  let c ← d.canvas
  let pl ← need s!"page {p + 1} in the layout" (View.placeOf s.canvas.places p)
  let (u, v, _, _) ← need s!"a place on page {p + 1}" (s.canvas.boxOn s.pages p ⟨x, y, x, y⟩)
  return (c.x + (pl.x + u - s.canvas.left).floor, c.y + (pl.y + v - s.canvas.top).floor)

/-- The same; the point must be in view. -/
def Drive.spot (d : Drive) (p : Nat) (x y : Rat) : Test (Int × Int) := do
  let (u, v) ← d.far p x y
  unless (← d.canvas).has u v do stop s!"point {x}, {y} of page {p + 1} is not in view"
  return (u, v)

/-- A box of page `p` in the window, as far as whole pixels lie in it. -/
def Drive.boxOf (d : Drive) (p : Nat) (b : Box) : Test Chrome.Box := do
  let (x0, y0) ← d.far p b.llx b.lly
  let (x1, y1) ← d.far p b.urx b.ury
  let (x, y) := (min x0 x1 + 1, min y0 y1 + 1)
  return ⟨x, y, max x0 x1 - x, max y0 y1 - y⟩

/-- `n` fast clicks in the middle of a box of page `p`, long after the clicks before. -/
def Drive.clickIn (d : Drive) (p : Nat) (b : Box) (n : Nat := 1) (button : UInt8 := 1) : Test Unit := do
  d.elapse 600
  let (x, y) ← d.spot p ((b.llx + b.urx) / 2) ((b.lly + b.ury) / 2)
  for _ in [:n] do d.click x y button

/-- A drag from a point of page `p` to one of page `q`. -/
def Drive.pull (d : Drive) (p : Nat) (a : Rat × Rat) (q : Nat) (b : Rat × Rat) : Test Unit := do
  d.elapse 600
  let (x, y) ← d.spot p a.1 a.2
  let (u, v) ← d.spot q b.1 b.2
  d.drag x y u v

/-- **Selects from one box to another**: a drag from the first character of `a` to the last one of `b`. -/
def Drive.sweep (d : Drive) (p : Nat) (a : Box) (q : Nat) (b : Box) : Test Unit :=
  d.pull p (a.llx + 1, (a.lly + a.ury) / 2) q (b.urx - 1, (b.lly + b.ury) / 2)

/-- Selects a text of one line by a drag. -/
def Drive.over (d : Drive) (p : Nat) (l : Line) (text : String) : Test Unit :=
  d.sweep p (boxIn l text) p (boxIn l text)

/-- Escape: nothing is selected any more, and the bubble of the last selection is not in the way. -/
def Drive.clear (d : Drive) : Test Unit := d.key .escape

/-- Shows the whole page. -/
def Drive.whole (d : Drive) : Test Unit := do d.menu 2 "Fit page"; d.calm

/-- The text that is selected. -/
def Drive.chosen (d : Drive) : IO String := return (← d.state).overlay.selected

/-- What was copied last. -/
def Drive.clip (d : Drive) : IO String := return ((← d.copied.get).back?).getD "nothing"

/-- Copies with Ctrl+C and says what is on the clipboard then. -/
def Drive.copy (d : Drive) : Test String := do
  d.copied.set #[]
  d.ctrl 'c'
  d.clip

/-- Checks the status line. -/
def Drive.tells (d : Drive) (what : String) : Test Unit := do same "the status line" (← d.status) what

/-- Checks that the status line begins with a text. -/
def Drive.begins (d : Drive) (what : String) : Test Unit := do
  let t ← d.status
  unless t.startsWith what do fault s!"the status line: {t}, expected to begin with: {what}"

/-- Whether two colours are the same but for rounding. -/
def alike (a b : Nat × Nat × Nat) (by' : Nat := 2) : Bool :=
  let near (m n : Nat) : Bool := m ≤ n + by' && n ≤ m + by'
  near a.1 b.1 && near a.2.1 b.2.1 && near a.2.2 b.2.2

/-- Checks that a box of page `p` has this colour everywhere. -/
def Drive.filled (d : Drive) (what : String) (p : Nat) (b : Box) (c : Nat × Nat × Nat) : Test Unit := do
  let r ← d.boxOf p b
  unless cut r (← d.canvas) == r do stop s!"{what}: not all of it is in view"
  let n ← d.count r (alike c)
  let all := (r.w * r.h).toNat
  if all == 0 then fault s!"{what}: nothing to look at"
  unless n == all do fault s!"{what}: {n} of {all} pixels are {c}, the middle is {← d.pixel (r.x + r.w / 2) (r.y + r.h / 2)}"

end LeanPdf.Shell.Gui.Test
