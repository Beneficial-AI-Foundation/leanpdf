import LeanPdf.Shell.Gui.Test.Answers

/-!
# Cases: the window's own text, typing, Tab (task 30.18)

Test-only, never shipped. The texts are those of `SRC/TEST/text/scripts.tsv`, read relative to the root of the
repository, as outline titles, page labels and texts to type. What a picture cannot say here, which font of
the system has which letter, is in `SRC/DOC/viewer-gtk-differences.md` §1.13 with the way it was looked at.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App
open Chrome (Still)

/-- A row of the test set. -/
structure Sample where
  /-- Its name. -/
  name : String
  /-- An outline title. -/
  title : String
  /-- What the labels of its pages begin with. -/
  label : String

/-- The test set. -/
def scriptSet : Test (List Sample) := do
  let text ← IO.FS.readFile "SRC/TEST/text/scripts.tsv"
  let rows := ((text.splitOn "\n").filter fun l => !l.isEmpty && !l.startsWith "#").map (·.splitOn "\t")
  rows.mapM fun
    | [_, name, title, label, _] => return { name, title, label }
    | row => stop s!"a row of the test set has {row.length} columns"

/-- How many pixels of a picture have ink, and the columns of the first and last of them. -/
def inkOf (i : LeanGtk.Image) : Nat × Nat × Nat := Id.run do
  let mut n := 0
  let mut first := i.w
  let mut last := 0
  for y in [: i.h] do
    for x in [: i.w] do
      if 0 < (i.bytes[4 * (y * i.w + x) + 3]?).getD 0 then
        n := n + 1; first := min first x; last := max last x
  return (n, first, last)

/-- **Every title is drawn**, as letters or boxes, and fits; a line from right to left is in reading order. -/
def scriptsCase : Test Unit := do
  let set ← scriptSet
  let f := facts set.length
  let f := { f with pages := f.pages.zipIdx.map fun (p, i) =>
    { p with label := ((set[i]?).map (·.label)).getD "" ++ "1" } }
  let outline := set.zipIdx.map fun (r, i) => { title := r.title, depth := 0, target := .page i .fit, count := none }
  scripted (plain f outline) fun d _ => do
    d.calm
    unless Side.visible (← d.state) do d.key (.function 9); d.calm
    let s ← d.state
    let fonts := (← read).fonts
    let texts ← d.shown
    for r in set do
      -- The title is shown whole or cut, and its picture has ink.
      let some text := texts.find? fun t => t == r.title || (t.endsWith "…" && r.title.startsWith (t.dropEnd 1).toString)
        | fault s!"{r.name}: the title is not in the window"; continue
      check s!"{r.name}: more than a few letters of the title" (min 8 r.title.length < text.length)
      let some (_, image) := s.chrome.stills.toList.find? (·.1.what == text) | fault s!"{r.name}: no picture"; continue
      check s!"{r.name}: the title is not an empty line" (20 < (inkOf image).1)
    let paint (what : String) : LeanGtk.Image := Still.image fonts 1 { kind := .small, colour := 0, what }
    let bytes (what : String) : List UInt8 := (paint what).bytes.toList
    -- A line that begins with a letter from right to left has the next letter at its left.
    check "right to left" (bytes "שa" == bytes "aש")
    check "left to right" (bytes "ba" != bytes "ab")
    check "nothing but boxes" (0 < (inkOf (Chrome.boxes 3 16 (LeanGtk.Rgba.ofRgb 0 0 0))).1)
    -- The label of the page in the field and in the status line.
    for (r, i) in set.zipIdx do
      d.click 5 5; d.key .escape
      d.key .home; d.ctrl 'g'; d.write (toString (i + 1)); d.key .enter; d.calm
      check s!"{r.name}: the label in the status line" (((← d.status).splitOn (r.label ++ "1")).length > 1)

/-- The widths of `Chrome/Widths.lean` are those of the toolkit's font. -/
def widthsCase : Test Unit := do
  let face := ((← read).fonts.face .caption).primary
  let mut wrong := 0
  for (first, table) in Chrome.Widths.tables do
    for (w, i) in table.zipIdx do
      let real := (face.glyphOfUnicode (first + i)).bind face.advanceOfGlyph
      let real := (real.map fun a => (a * 1000 + face.unitsPerEm / 2) / face.unitsPerEm).getD 0
      if real != w then wrong := wrong + 1
  same "widths that are not the font's" wrong 0

/-- **Every script can be typed** into the three fields, and comes back unchanged. -/
def typingTextCase : Test Unit := do
  let set ← scriptSet
  onPages 5 fun d => do
    for r in set do
      d.ctrl 'f'; d.ctrl 'a'; d.write r.title
      same s!"{r.name} in the find bar" (← d.state).overlay.findText r.title
      d.key .escape
      d.ctrl 'g'; d.write r.title
      same s!"{r.name} in the go-to bar" ((← d.state).chrome.gotoText.getD "") r.title
      d.key .escape
      d.clickBox (← need "the page field" (Chrome.pieceBox (← d.state) (· == .field)))
      d.write r.label
      same s!"{r.name} in the page field" ((← d.state).chrome.field.getD "") r.label
      d.key .escape

/-- **Tab** goes round the bars; what it reaches is marked, and only that is pressed by Enter. -/
def tabCase : Test Unit := onPages 5 fun d => do
  d.ctrl 'f'
  let n := (Chrome.stops (← d.state)).length
  check s!"fields and controls: {n}" (15 < n)
  let here : IO (Option Chrome.Typing × Option String) := return (Chrome.typing (← d.state), (← d.state).chrome.ring)
  let start ← here
  let mut seen := [start]
  for _ in [1 : n] do
    d.key .tab
    let now ← here
    check s!"a stop twice: {now.2.getD "a field"}" (!seen.contains now)
    check "either a field or a control" (now.1.isSome != now.2.isSome)
    seen := now :: seen
  d.key .tab
  check "round" ((← here) == start)
  d.write "ab"
  same "the field that Tab came back to can be written in" (← d.state).overlay.findText "ab"
  d.key .tab
  same "after the find field" (← here).2 (some "find prev")
  d.key .tab { shift := true }
  check "and back" ((← here) == start)
  d.key .escape; d.key .escape
  -- From the pages: the first stop is the File menu, and Enter opens it.
  d.key .tab
  same "from the pages" (← here).2 (some "menu 0")
  d.key .tab
  same "the next" (← here).2 (some "menu 1")
  d.key .enter
  check "Enter opens this menu and no other" ((← d.state).chrome.popup == some (.menu 1))
  d.key .escape
  d.key .tab; d.key .escape
  check "Escape ends it" (← here).2.isNone
  d.key .enter; d.key .space
  check "then Enter and Space press nothing" (← d.state).chrome.popup.isNone

/-- The cases of this file. -/
def textCases : List Case := [
  { name := "gui.text.scripts", what := "titles and labels in eleven scripts and mixtures are drawn", run := scriptsCase },
  { name := "gui.text.widths", what := "the widths of characters are those of the font", run := widthsCase },
  { name := "gui.text.typing", what := "every script can be typed into the three fields", run := typingTextCase },
  { name := "gui.keys.tab", what := "Tab goes round the bars, visibly", run := tabCase }]

end LeanPdf.Shell.Gui.Test
