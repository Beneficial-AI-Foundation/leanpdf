import LeanPdf.Shell.Gui.Test.Words

/-!
# Cases: marks, notes and tools (tasks 30.12b, 30.15a)

Test-only, never shipped. What the Tk viewer does, seen from outside: `SRC/TOOLS/viewer-smoke.sh` 1h
(highlights and notes), 1i (the bubble), 1j''' (added texts and drawings, the pen), 1t and 16.4 (the note
editor), 1x (undo, Delete), 10.8 (tools), 29.11 (a full page). Marks that a file already has are made here with
the code that saves them (`App/Save.lean`): saving from the window is row 30.14.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App LeanPdf.Shell.Worker.Protocol
open Raster.Geom (Box Pt)

/-! ## Looking at marks -/

/-- The marks. -/
def Drive.marks (d : Drive) : IO (List Marks.Mark) := return (← d.state).edit.marks.marks.toList

/-- The last mark made. -/
def Drive.newest (d : Drive) : Test Marks.Mark := do need "a mark" (← d.marks).getLast?

/-- The mark that is selected. -/
def Drive.picked (d : Drive) : IO (Option Nat) := return (← d.state).edit.selected

/-- How the note editor is: `closed`, or its mode and the text in it. -/
def Drive.editor (d : Drive) : IO String := do
  let e := (← d.state).edit
  return match e.note with
    | .closed => "closed"
    | .view _ => s!"view: {e.noteText}"
    | .edit _ => s!"edit: {e.noteText}"

/-- Where the icon of a note is on its page. -/
def Drive.icon (d : Drive) (m : Marks.Mark) : Test Box := do
  let s ← d.state
  need s!"the icon of note {m.id}" ((Edit.iconsOn s s.edit m.page).get? m.id)

/-- Selects a text of a line and highlights it with the key. -/
def Drive.light (d : Drive) (p : Nat) (l : Line) (text : String) : Test Marks.Mark := do
  d.clear; d.over p l text; d.key (.character 'h'); d.clear
  d.newest

/-- A note for typing on a text of a line. -/
def Drive.noteOn (d : Drive) (p : Nat) (l : Line) (text : String) : Test Unit := do
  d.clear; d.over p l text; d.menu 1 "Add note..."

/-- Two fast clicks on the text of the note editor. -/
def Drive.noteText (d : Drive) : Test Unit := do
  let b := Edit.noteTextBox (← need "the note editor" (Edit.noteBox (← d.state)))
  d.elapse 600; d.clickBox b; d.clickBox b

/-- The kind of the bubble that is shown. -/
def Drive.bubble (d : Drive) : IO (Option Bubble.Kind) := return (Edit.bubbleAt (← d.state)).map (·.1)

/-- Clicks a point of a pop-over. -/
def Drive.pop (d : Drive) (b : Option Chrome.Box) (x y : Rat) : Test Unit := do
  let b ← need "the pop-over" b
  d.click (b.x + x.floor) (b.y + y.floor)

/-- A box of 8 points around a point. -/
def around (x y : Rat) : Box := ⟨x - 4, y - 4, x + 4, y + 4⟩

/-- Whether two points are the same but for the rounding to pixels. -/
def close (a b : Pt) (by' : Rat := 2) : Bool :=
  a.x ≤ b.x + by' && b.x ≤ a.x + by' && a.y ≤ b.y + by' && b.y ≤ a.y + by'

/-- The upper left corner of a box. -/
def cornerOf (b : Box) : Pt := ⟨b.llx, b.ury⟩

/-! ## The pages -/

/-- A line with the names of the colours. -/
def hues : Line := ("yellow green blue pink red", 72, 700)
/-- Words. -/
def words : Line := ("a second line of words", 72, 600)
/-- More. -/
def third : Line := ("the third line is here", 72, 540)
/-- The line of the second page. -/
def other : Line := ("another page with text", 72, 700)

/-- Two white pages with these lines. -/
def board : Booklet := { leaves := [{ lines := [hues, words, third] }, { lines := [other] }] }

/-! ## Highlights and notes -/

/-- Highlights in five colours, recoloured; notes on a text, at a point, on a highlight. -/
def highlightCase : Test Unit := board.onScript fun d _ => do
  d.key (.character 'h')
  same "no highlight without a selection" (← d.marks).length 0
  same "the title" (← d.title) "a.pdf - page 1/2 - LeanPDF"
  for c in Marks.Color.all do
    d.over 0 hues c.name
    d.menu 1 s!"Highlight colour: {c.label}"
    let m ← d.newest
    check s!"{c.name}: a highlight on its word" (m.color == c && m.quads == [boxIn hues c.name])
    d.tells s!"page 1: highlighted {c.name.length} characters in {c.name} (click it to select it; Delete removes it)"
    same s!"{c.name}: it is selected" (← d.picked) (some m.id)
    same s!"{c.name}: the text is not" (← d.chosen) ""
    d.clear
    d.filled c.name 0 (boxIn hues c.name) c.rgb
  same "five of them" (← d.marks).length 5
  d.filled "paper between them" 0 ⟨72 + 6 * 6 + 1, 698, 72 + 6 * 7 - 1, 708⟩ white
  same "the title says that something is not saved" (← d.title) "* a.pdf - page 1/2 - LeanPDF"
  -- The key takes the last colour.
  let m ← d.light 0 words "second"
  check "`h` highlights in the current colour" (m.color == .red)
  -- Recolouring.
  d.clickIn 0 (boxIn words "second")
  same "a click selects it" (← d.picked) (some m.id)
  d.tells "red highlight selected (Delete removes it; a colour in the Highlight menu recolours it)"
  d.menu 1 "Highlight colour: Green"
  d.tells "mark recoloured: green"
  same "no other mark" (← d.marks).length 6
  d.clear
  d.filled "recoloured" 0 (boxIn words "second") Marks.Color.green.rgb
  -- Two on one text are multiplied with each other.
  d.over 0 words "second line"; d.menu 1 "Highlight colour: Yellow"; d.clear
  let both : Nat × Nat × Nat := (0x53, 0xFF, 0xBC * 0x98 / 255)
  d.filled "both colours" 0 (boxIn words "second") both
  d.filled "one colour" 0 (boxIn words "line") Marks.Color.yellow.rgb
  -- A click on it takes the one made last.
  d.clickIn 0 (boxIn words "second")
  same "the last one" (← d.picked) (some (← d.newest).id)

/-- Over two pages, and over a drawing: ink stays black. -/
def highlightPagesCase : Test Unit := do
  let low : Line := ("at the foot", 72, 40)
  let ink := boxIn low "the"
  let book : Booklet := { leaves := [{ lines := [low], ink := [(ink.llx.floor, ink.lly.floor + 3, 18, 4)] }, { lines := [other] }] }
  book.onWorker fun d => do
    let (x, y) ← d.middle
    d.wheel x y 8; d.calm
    d.sweep 0 (boxIn low "the") 1 (boxIn other "another")
    d.key (.character 'h'); d.calm
    let ms ← d.marks
    same "a highlight for each page" (ms.map (·.page)) [0, 1]
    d.tells "pages 1 to 2: highlighted 15 characters in yellow (click it to select it; Delete removes it)"
    d.clear
    d.filled "ink under a highlight" 0 ⟨ink.llx + 2, ink.lly + 4, ink.urx - 2, ink.lly + 6⟩ (0, 0, 0)
    d.filled "paper under it" 0 ⟨ink.urx - 1 / 2, ink.lly + 1, ink.urx + 5, ink.lly + 2⟩ Marks.Color.yellow.rgb
    d.ctrl 'z'
    same "one step of Undo" (← d.marks).length 0

/-- Notes. -/
def notesCase : Test Unit := board.onScript fun d _ => do
  d.whole
  d.noteOn 0 words "words"
  same "a new note opens for typing" (← d.editor) "edit: "
  d.begins "page 1: note added (type its text; Return saves"
  d.write "first"
  d.key .enter
  same "Return saves" (← d.editor) "view: first"
  d.tells "note saved (5 characters)"
  let n ← d.newest
  check "it is on its words" (n.isNote && n.quads == [boxIn words "words"] && n.text == "first")
  -- The icon is drawn, in the colour of the note.
  let icon ← d.icon n
  d.key .escape; d.clear
  same "Escape closes it" (← d.editor) "closed"
  let r ← d.boxOf 0 icon
  let yellow ← d.count r (alike · Marks.Color.yellow.rgb)
  check s!"its icon is drawn: {yellow} of {r.w * r.h} pixels" ((r.w * r.h).toNat ≤ 4 * yellow)
  -- At a point, from the context menu.
  d.clickIn 0 (around 400 400) (button := 3)
  d.choose "Add note..."
  d.write "at a point"; d.key .enter
  let m ← d.newest
  check "a note at the point of the click" (match m.kind with
    | .note "at a point" (.point p) => close p ⟨400, 400⟩
    | _ => false)
  d.key .escape
  -- With a selection far away it is at the point all the same; in the selection it is on the words.
  d.over 0 third "third line"
  d.clickIn 0 (around 300 200) (button := 3); d.choose "Add note..."
  check "far from the selection: at the point" (← d.newest).quads.isEmpty
  d.key .escape
  d.over 0 third "third line"
  d.clickIn 0 (boxIn third "third") (button := 3); d.choose "Add note..."
  same "in the selection: on it" ((← d.newest).quads == [boxIn third "third line"]) true
  d.key .escape
  -- On a highlight: its comment, once.
  let h ← d.light 0 hues "green"
  d.clickIn 0 (boxIn hues "green")
  d.press "Add comment"
  d.write "about green"; d.key .enter
  let c ← d.newest
  check "the comment is on the highlight's words" (c.isNote && c.quads == h.quads && c.id != h.id)
  d.key .escape; d.clear
  let count := (← d.marks).length
  d.clickIn 0 (boxIn hues "green")
  same "a click on the words is one on the highlight" (← d.picked) (some h.id)
  d.press "Add comment"
  same "it opens the same comment again" (← d.editor) "view: about green"
  same "and makes none" (← d.marks).length count
  d.key .escape
  -- The toolbar's button without anything selected: in the middle of the view.
  d.clear; d.press "Add comment"
  same "in the middle" (← d.editor) "edit: "
  check "at a point" (← d.newest).quads.isEmpty

/-! ## The bubble and the Highlight tool -/

/-- The bubble after a selection and on a highlight; the tool and Show all. -/
def bubbleCase : Test Unit := board.onScript fun d _ => do
  let ui : IO Bubble.Ui := return (← d.state).edit.ui
  check "no bubble at first" (← d.bubble).isNone
  d.over 0 words "second"
  same "after a selection" ((← d.bubble) == some .float) true
  -- It is at the end of the selection, on the page.
  let (_, r) ← need "the bubble" (Edit.bubbleAt (← d.state))
  let box := Edit.windowBox (← d.state) r
  let (ex, ey) ← d.spot 0 (boxIn words "second").urx (boxIn words "second").lly
  check s!"near the end of the selection: {box.x}, {box.y}" ((box.x - ex).natAbs < 160 && (box.y - ey).natAbs < 60)
  d.press "Highlight"
  let m ← d.newest
  check "its Highlight button" (m.quads == [boxIn words "second"] && m.color == .yellow)
  same "then it is the one of a highlight" ((← d.bubble) == some .edit) true
  d.clickIn 0 (around 400 300)
  check "a click on blank paper dismisses it" ((← d.bubble).isNone && (← d.picked).isNone)
  d.clickIn 0 (boxIn words "second")
  same "a click on the highlight brings it back" ((← d.bubble) == some .edit) true
  d.key (.character '+') { shift := true }; d.calm
  same "it stays with a zoom" ((← d.bubble) == some .edit) true
  d.key (.character '0'); d.calm
  -- The colour picker.
  d.press "Highlight color"
  check "the picker opens" (← ui).picker
  d.press "blue"
  check "a colour recolours it" ((← d.newest).color == .blue)
  check "and closes the picker" !(← ui).picker
  same "the bubble stays" ((← d.bubble) == some .edit) true
  d.press "Highlight color"; d.key .escape
  check "Escape closes the picker" !(← ui).picker
  d.clear; d.clickIn 0 (boxIn words "second")
  d.press "Delete"
  same "its Delete button" (← d.marks).length 0
  check "takes the bubble away" (← d.bubble).isNone
  d.filled "white again" 0 (boxIn words "second") white
  -- The tool with its pop-over.
  d.press "Highlight"
  check "without a selection the button is the tool" ((← ui).tool && (← ui).popover)
  let bar ← need "the button" (Chrome.pieceBox (← d.state) fun | .button b => b.act == .tool .highlight | _ => false)
  let pop ← need "the pop-over" (Edit.highlightPopBox (← d.state))
  check "the pop-over is under it" (bar.y + bar.h ≤ pop.y && pop.x < bar.x + bar.w && bar.x < pop.x + pop.w)
  let on (x y : Rat) : Test Unit := do d.pop (Edit.highlightPopBox (← d.state)) x y
  let pink := (Marks.Color.all.findIdx? (· == .pink)).getD 0
  on (Bubble.Popover.swatchX pink) Bubble.Popover.swatchY
  same "a colour of the pop-over" ((← d.state).edit.colour == .pink) true
  on (Bubble.Popover.thumbX 20) Bubble.Popover.sliderY
  same "the slider" (← ui).thickness 20
  let y := pop.y + Bubble.Popover.sliderY.floor
  d.drag (pop.x + (Bubble.Popover.thumbX 20).floor) y (pop.x + 215) y
  same "drawn to its end" (← ui).thickness 24
  d.over 0 third "third"
  let p ← d.newest
  check "a selection is highlighted at once" (p.quads == [boxIn third "third"] && p.color == .pink)
  same "and is no selection any more" (← d.chosen) ""
  d.clickIn 0 (boxIn third "line") 2
  same "a double click too" ((← d.newest).quads == [boxIn third "line"]) true
  -- Show all.
  d.clear
  d.menu 1 "Show all highlights"
  d.tells "highlights hidden (Show all is off)"
  d.filled "hidden" 0 (boxIn third "third line") white
  d.press "Highlight"; check "the tool is off" !(← ui).tool
  d.clickIn 0 (boxIn third "third")
  check "a hidden highlight is not selected" (← d.picked).isNone
  d.press "Highlight"
  on ((Bubble.Popover.toggleRect.x0 + Bubble.Popover.toggleRect.x1) / 2) Bubble.Popover.toggleY
  check "the switch of the pop-over" (← ui).showAll
  d.tells "highlights shown"
  d.clear
  -- A note under a hidden highlight can be opened by its text.
  d.press "Select text"
  d.noteOn 0 third "is here"; d.write "below"; d.key .enter; d.key .escape
  discard <| d.light 0 third "is here"
  d.menu 1 "Show all highlights"
  d.clickIn 0 (boxIn third "here")
  same "the note under a hidden highlight" (← d.editor) "view: below"
  d.key .escape; d.clear
  d.menu 1 "Show all highlights"
  d.ctrl 'z'; d.ctrl 'z'; d.ctrl 'z'
  d.press "Highlight"; d.clear
  check "Escape closes the pop-over, the tool stays" (!(← ui).popover && (← ui).tool)
  d.filled "shown again" 0 (boxIn third "third") Marks.Color.pink.rgb
  d.menu 1 "Highlight tool"
  check "the menu ends the tool" !(← ui).tool
  -- A selection's bubble goes with it.
  d.over 0 words "words"
  same "the bubble of a selection" ((← d.bubble) == some .float) true
  d.key .escape
  check "Escape" (← d.bubble).isNone

/-! ## Added texts and drawings -/

/-- What a drawing is: strokes, thickness, opacity, colour. -/
def isInk (m : Marks.Mark) : Option (List (List Pt) × Nat × Nat × Marks.Rgb) := match m.kind with
  | .ink s w o c => some (s, w, o, c)
  | _ => none

/-- What an added text is: text, corner, size, colour. -/
def isText (m : Marks.Mark) : Option (String × Pt × Nat × Marks.Rgb) := match m.kind with
  | .freeText t p s c => some (t, p, s, c)
  | _ => none

/-- A colour of the pop-over of Add text and Draw. -/
def ink (i : Nat) : Marks.Rgb := (Bubble.EdPop.palette[i]?).getD (1, 2, 3)

/-- Add text: place, type, edit, move, colour, size. -/
def textCase : Test Unit := board.onScript fun d _ => do
  d.whole
  let on (x y : Rat) : Test Unit := do d.pop (Edit.editorPopBox (← d.state)) x y
  let text : Test (String × Pt × Nat × Marks.Rgb) := do need "an added text" (isText (← d.newest))
  d.press "Add text"
  check "the tool is on with its pop-over" ((← d.state).edit.ui.editor == .text && (← d.state).edit.ui.edPop)
  d.clickIn 0 (around 200 450)
  check "a click opens a box" (← d.state).edit.box.isSome
  d.write "Hello"
  d.key .enter; d.write "you"
  same "nothing is made while it is typed" (← d.marks).length 0
  d.clickIn 0 (around 400 200)
  let (t, p, size, rgb) ← text
  same "the text" t "Hello\nyou"
  check "at the click" (close p ⟨200, 450⟩)
  same "its size" size 10
  same "its colour" rgb (0, 0, 0)
  same "a click elsewhere only ends the typing" ((← d.state).edit.box.isNone, (← d.marks).length) (true, 1)
  let m ← d.newest
  let at' ← need "its box" m.box
  let r ← d.boxOf 0 at'
  let dark ← d.count r fun (r, g, b) => r < 100 && g < 100 && b < 100
  check s!"it is drawn: {dark} dark pixels" (40 < dark)
  -- The settings change the selected text.
  on (Bubble.EdPop.swatchX 1) (Bubble.EdPop.ctrlY 0)
  same "a colour" (← text).2.2.2 (ink 1)
  on (Bubble.EdPop.fontSize.thumbX 20) (Bubble.EdPop.ctrlY 1)
  let bigger := (← text).2.2.1
  check s!"a size: {bigger}" (18 ≤ bigger && bigger ≤ 22)
  -- Off; then a double click edits it, a drag moves it.
  d.press "Add text"
  check "the tool is off" ((← d.state).edit.ui.editor == .none)
  let at' ← need "its box" (← d.newest).box
  let (cx, cy) := ((at'.llx + at'.urx) / 2, (at'.lly + at'.ury) / 2)
  d.clear
  d.clickIn 0 (around cx cy)
  same "a click selects it" (← d.picked) (some m.id)
  same "with a bubble" ((← d.bubble) == some .editor) true
  d.pull 0 (cx, cy) 0 (cx + 60, cy - 40)
  let (_, q, _, _) ← text
  check s!"a drag moves it to {q.x}, {q.y}" (close q ⟨p.x + 60, p.y - 40⟩)
  d.tells "text box moved"
  d.clickIn 0 (around (cx + 60) (cy - 40)) 2
  check "a double click opens it" ((← d.state).edit.box.any (·.id == some m.id))
  d.key .end; d.write "!"
  d.key .escape
  check s!"Escape keeps what was typed: {(← text).1}" ((← text).1.length == 10 && ((← text).1.splitOn "!").length == 2)
  same "still one mark" (← d.marks).length 1
  -- Emptied, it goes; an empty new one is never made.
  d.clickIn 0 (around (cx + 60) (cy - 40)) 2
  d.ctrl 'a'; d.key .delete; d.key .escape
  same "emptied" (← d.marks).length 0
  d.press "Add text"; d.clickIn 0 (around 200 450); d.write "  "; d.key .escape
  d.tells "empty text box discarded"
  same "a blank one" (← d.marks).length 0

/-- Draw: strokes, the pen, moving, deleting. -/
def drawCase : Test Unit := board.onScript fun d _ => do
  d.whole
  let on (x y : Rat) : Test Unit := do d.pop (Edit.editorPopBox (← d.state)) x y
  let inks : IO (List (List (List Pt) × Nat × Nat × Marks.Rgb)) := return (← d.marks).filterMap isInk
  let depth : IO Nat := return (← d.state).edit.history.past.length
  d.press "Draw"
  on (Bubble.EdPop.swatchX 2) (Bubble.EdPop.ctrlY 0)
  on (Bubble.EdPop.thickness.thumbX 4) (Bubble.EdPop.ctrlY 1)
  d.tells "thickness 4"
  -- Over a text: nothing is selected, a stroke is drawn.
  d.pull 0 (100, 604) 0 (300, 604)
  d.tells "page 1: drawing with 1 stroke (Escape ends it; Delete removes it)"
  same "no text is selected" (← d.chosen) ""
  let [(s, w, o, c)] ← inks | stop "one drawing"
  same "its pen" (w, o, c) (4, 100, ink 2)
  let points := s.headD []
  check "from the press to the release" ((points.head?).any (close · ⟨100, 604⟩) && (points.getLast?).any (close · ⟨300, 604⟩))
  d.filled "it is drawn" 0 ⟨110, 603, 290, 605⟩ (ink 2)
  d.pull 0 (100, 450) 0 (100, 350)
  same "a second stroke joins it" ((← inks).map (·.1.length)) [2]
  d.tells "page 1: drawing with 2 strokes (Escape ends it; Delete removes it)"
  -- The pen changes the next stroke only, and is no step of Undo.
  let before := (← d.marks, ← depth)
  on (Bubble.EdPop.swatchX 1) (Bubble.EdPop.ctrlY 0)
  on (Bubble.EdPop.opacity.thumbX 50) (Bubble.EdPop.ctrlY 2)
  on (Bubble.EdPop.thickness.thumbX 12) (Bubble.EdPop.ctrlY 1)
  check "another pen changes no drawing" (Marks.sameMarks before.1.toArray (← d.marks).toArray)
  same "and is no step of Undo" (← depth) before.2
  d.pull 0 (200, 300) 0 (300, 300)
  same "the next stroke is a drawing of its own" ((← inks).map fun (s, _, o, c) => (s.length, o, c)) [(2, 100, ink 2), (1, 50, ink 1)]
  let half := fun (n : Nat) => (n + 255) / 2
  d.filled "half opaque" 0 ⟨215, 298, 285, 302⟩ (half (ink 1).1, half (ink 1).2.1, half (ink 1).2.2)
  -- A stroke that crosses itself is as strong there as elsewhere, while it is drawn and after.
  d.elapse 600
  let (x, y) ← d.spot 0 200 200
  let (u, v) ← d.spot 0 300 200
  let core : Box := ⟨220, 198, 280, 202⟩
  d.move x y; d.down x y; d.move u v; d.move x y; d.move u v
  d.filled "crossing itself, during the drag" 0 core (half (ink 1).1, half (ink 1).2.1, half (ink 1).2.2)
  d.up u v
  d.filled "and after it" 0 core (half (ink 1).1, half (ink 1).2.1, half (ink 1).2.2)
  same "it joined the drawing with this pen" ((← inks).map (·.1.length)) [2, 2]
  -- Escape ends the drawing: the same pen begins another.
  d.key .escape; d.key .escape
  check "Escape keeps the tool" ((← d.state).edit.ui.editor == .draw)
  d.pull 0 (400, 300) 0 (450, 300)
  same "after Escape a new drawing" ((← inks).map (·.1.length)) [2, 2, 1]
  -- Moved and deleted.
  d.press "Select text"
  d.clear
  d.pull 0 (425, 300) 0 (425, 250)
  let last := ((← inks).getLast?.map (·.1)).getD []
  check "a drag moves a drawing" ((last.headD []).head?.any (close · ⟨400, 250⟩))
  d.tells "drawing moved"
  d.press "Delete"
  same "its bubble deletes it" ((← inks).map (·.1.length)) [2, 2]
  d.ctrl 'z'; d.ctrl 'z'
  let last := ((← inks).getLast?.map (·.1)).getD []
  check "Undo brings it back, to its first place" ((last.headD []).head?.any (close · ⟨400, 300⟩))

/-! ## The note editor -/

/-- What happens to a draft on every way of closing. -/
def noteCloseCase : Test Unit := board.onScript fun d _ => do
  d.whole
  let texts : IO (List String) := return ((← d.marks).filter (·.isNote)).map (·.text)
  d.noteOn 0 words "words"; d.key .escape
  same "Escape in a new note removes it" ((← d.editor), (← texts)) ("closed", [])
  d.noteOn 0 words "words"; d.write "draft"; d.key .escape
  same "also with a text" ((← d.editor), (← texts)) ("closed", [])
  d.tells "note discarded"
  d.noteOn 0 words "words"; d.write "draft"; d.press "Cancel"
  same "Cancel as Escape" ((← d.editor), (← texts)) ("closed", [])
  d.noteOn 0 words "words"; d.write " "; d.clickIn 0 (around 400 300)
  same "a blank one goes with a click elsewhere" ((← d.editor), (← texts)) ("closed", [])
  d.tells "empty note removed"
  d.noteOn 0 words "words"; d.write "kept"; d.clickIn 0 (around 400 300)
  same "a click elsewhere keeps a draft" ((← d.editor), (← texts)) ("closed", ["kept"])
  d.tells "note saved (4 characters)"
  let first ← d.newest
  -- A click that opens another note, a menu, a tool, the find bar: elsewhere too.
  let again : Test Unit := do
    d.clear
    d.clickIn 0 (← d.icon first) 2
    d.write "+"
  again
  d.clickIn 0 (around 400 200) (button := 3); d.choose "Add note..."
  same "another note" ((← d.editor), (← texts)) ("edit: ", ["kept+", ""])
  d.clickIn 0 (← d.icon first)
  same "back to the first: the empty one goes" ((← d.editor), (← texts)) ("view: kept+", ["kept+"])
  d.key .escape
  again; d.press "Next page"
  same "a button of the tool bar" ((← d.editor), (← texts)) ("closed", ["kept++"])
  d.key .home; d.calm
  again; d.ctrl 'f'
  same "the find bar leaves it open, as in the Tk viewer" ((← d.editor), (← texts)) ("edit: kept+++", ["kept++"])
  d.clickIn 0 (around 400 300)
  same "until a click elsewhere" ((← d.editor), (← texts), (← d.state).overlay.findOpen) ("closed", ["kept+++"], false)
  d.clear
  -- The same with a text that is stored: Escape and Cancel bring it back.
  d.clickIn 0 (← d.icon first) 2
  d.write "?"; d.key .escape
  same "Escape goes back to the stored text" ((← d.editor), (← texts)) ("view: kept+++", ["kept+++"])
  d.tells "note edits discarded"
  d.key .escape
  d.clickIn 0 (← d.icon first) 2
  d.ctrl 'a'; d.key .delete
  d.clickIn 0 (around 400 300)
  same "a stored note that is emptied goes" ((← d.editor), (← texts)) ("closed", [])
  -- An empty comment goes, its highlight stays.
  let h ← d.light 0 hues "green"
  d.clickIn 0 (boxIn hues "green"); d.press "Add comment"; d.key .escape
  same "the highlight stays" ((← d.marks).map (·.id)) [h.id]
  -- The Edit menu is elsewhere: the draft is saved first, and Undo takes only its text back, then the note.
  d.noteOn 0 words "words"; d.write "gone"
  d.menu 1 "Undo"
  same "Undo in the menu" ((← d.editor), (← texts).length, (← texts).headD "?") ("closed", 1, "")
  d.menu 1 "Undo"
  same "Undo of the note itself" ((← d.editor), (← texts).length) ("closed", 0)
  -- Another document has no editor of this one.
  d.noteOn 0 words "words"; d.write "x"; d.key .enter
  d.ctrl 'z'; d.ctrl 'z'; d.ctrl 'z'
  d.ctrl 'w'; d.calm
  same "closing the document closes it" (← d.editor) "closed"

/-- The two modes, the keys, moving the icon. -/
def noteMoveCase : Test Unit := board.onScript fun d _ => do
  d.whole
  d.noteOn 0 words "words"
  for b in ["Save", "Cancel"] do check s!"for typing: {b}" (← d.control? b).isSome
  d.write "line one"; d.key .enter
  same "Return" (← d.editor) "view: line one"
  for b in ["Edit", "Delete"] do check s!"to read: {b}" (← d.control? b).isSome
  d.key .enter; d.write "xyz"
  same "nothing is typed into it" (← d.editor) "view: line one"
  d.noteText
  same "a double click on the text" (← d.editor) "edit: line one"
  d.key .enter { control := true }; d.write "two"
  same "Control and Return" (← d.editor) "edit: line one\ntwo"
  d.key .enter { shift := true }; d.write "three"
  same "Shift and Return" (← d.editor) "edit: line one\ntwo\nthree"
  d.key .escape
  same "Escape" (← d.editor) "view: line one"
  d.press "Edit"; d.write " more"; d.press "Save"
  same "Edit and Save" (← d.editor) "view: line one more"
  d.press "Edit"; d.key .enter
  d.tells "note unchanged"
  -- Return after lines that are already there, at both ends.
  d.press "Edit"; d.key .enter { shift := true }; d.key .enter { shift := true }; d.key .enter
  same "Return at the end of empty lines takes none away and adds none" (← d.editor) "view: line one more\n\n"
  d.press "Edit"; d.ctrl 'a'; d.write "new"; d.key .enter
  same "all replaced" (← d.editor) "view: new"
  d.press "Edit"; d.ctrl 'a'; d.key .enter
  same "Return with everything selected saves it as it was" (← d.editor) "view: new"
  -- The icon.
  let n ← d.newest
  d.key .escape
  let b ← d.icon n
  let (cx, cy) := ((b.llx + b.urx) / 2, (b.lly + b.ury) / 2)
  d.clickIn 0 b
  same "a click on the icon" (← d.editor) "view: new"
  d.key .escape
  d.clickIn 0 b 2
  same "a double click" (← d.editor) "edit: new"
  d.key .escape; d.key .escape
  let depth : IO Nat := return (← d.state).edit.history.past.length
  let steps ← depth
  d.elapse 600
  let (x, y) ← d.spot 0 cx cy
  d.move x y; d.down x y; d.move (x + 1) (y + 1); d.up (x + 1) (y + 1)
  same "a press that shakes is a click" ((← d.editor), (← depth)) ("view: new", steps)
  d.key .escape
  d.pull 0 (cx, cy) 0 (cx + 80, cy - 60)
  let moved ← d.icon n
  check "a drag moves the icon by as much" (close (cornerOf moved) ⟨b.llx + 80, b.ury - 60⟩)
  same "the note stays on its text, in one step" (((← d.newest).quads == n.quads), (← depth), (← d.editor)) (true, steps + 1, "closed")
  d.tells "note moved (it stays anchored to its text; the dashed line leads to it)"
  -- The line from the text to it is drawn.
  d.clear
  let q := boxIn words "words"
  let path ← d.boxOf 0 ⟨q.urx + 2, moved.ury, moved.llx, q.lly⟩
  let dashes ← d.count path (fun (r, _, b) => 150 < r && b < 120)
  check s!"the dashed line: {dashes} pixels" (20 < dashes)
  d.ctrl 'z'
  same "Undo" ((← d.icon n) == b) true
  d.ctrl 'z' ; d.key (.character 'Z') { control := true, shift := true }
  d.key (.character 'Z') { control := true, shift := true }
  same "Redo" ((← d.icon n) == moved) true
  -- It cannot leave the page.
  let (mx, my) := ((moved.llx + moved.urx) / 2, (moved.lly + moved.ury) / 2)
  d.elapse 600
  let (x, y) ← d.spot 0 mx my
  let c ← d.canvas
  d.drag x y (c.x + c.w - 2) y
  let edge ← d.icon n
  check s!"it stays on the page: {edge.urx}" (edge.urx ≤ 612 && 590 ≤ edge.urx)
  -- A comment that is moved stays the comment of its highlight.
  let h ← d.light 0 hues "green"
  d.clickIn 0 (boxIn hues "green"); d.press "Add comment"; d.write "c"; d.key .enter; d.key .escape; d.clear
  let k ← d.newest
  let i ← d.icon k
  d.pull 0 (i.llx + 4, i.lly + 4) 0 (i.llx + 100, i.lly - 30)
  d.tells "comment moved (it stays the comment of its yellow highlight; the dashed line leads to it)"
  same "it is still the highlight's" (((← d.state).edit.marks.commentOf h).map (·.id)) (some k.id)

/-- Where icons are, and that they do not lie over each other. -/
def iconsCase : Test Unit := board.onScript fun d _ => do
  d.whole
  -- At the end of the text that the note is about.
  d.noteOn 0 words "second line"; d.write "n"; d.key .enter; d.key .escape
  let n ← d.newest
  let b ← d.icon n
  let q := boxIn words "second line"
  check s!"on the upper right corner of its text: {b.llx}, {b.lly}" (close ⟨b.llx, b.lly⟩ ⟨q.urx - 1, q.ury - 1⟩ 1)
  check "small beside the text" (b.urx - b.llx ≤ 14)
  -- Words side by side, one of them twice.
  for w in ["yellow", "green", "blue", "pink", "red"] do
    d.noteOn 0 hues w; d.write w; d.key .enter; d.key .escape
  d.noteOn 0 hues "green"
  d.write "again"; d.key .enter; d.key .escape
  let _ ← d.light 0 hues "green blue"
  d.clickIn 0 (boxIn hues "green"); d.press "Add comment"; d.write "of a highlight"; d.key .enter; d.key .escape
  let notes := (← d.marks).filter (·.isNote)
  let boxes ← notes.mapM d.icon
  for (a, i) in boxes.zipIdx do for (b, j) in boxes.zipIdx do
    if i < j then check s!"the icons of notes {i} and {j}" !(Marks.Box.overlaps a b)
  -- Each opens its own note.
  d.clear
  for m in notes do
    d.clickIn 0 (← d.icon m)
    same "the icon opens its note" (← d.editor) s!"view: {m.text}"
    d.key .escape
  -- Near the edge of the page the icon stays on it.
  d.clickIn 0 (around 606 600) (button := 3); d.choose "Add note..."; d.write "edge"; d.key .enter; d.key .escape
  let e ← d.icon (← d.newest)
  check "on the page" (e.urx ≤ 612 && 0 ≤ e.lly)

/-- While a text is typed: the box and the note keep the keyboard, and closing loses nothing. -/
def typingCase : Test Unit := do
  let box (d : Drive) : IO String := return ((← d.state).edit.box.map (·.text)).getD "closed"
  board.onScript fun d _ => do
    d.whole
    d.press "Add text"; d.clickIn 0 (around 200 450)
    d.write "ab"
    -- A colour and a size are chosen while the box is open: the box takes them, and typing goes on.
    d.pop (Edit.editorPopBox (← d.state)) (Bubble.EdPop.swatchX 1) (Bubble.EdPop.ctrlY 0)
    same "the box takes the colour" ((← d.state).edit.box.map (·.rgb)) (some (ink 1))
    d.pop (Edit.editorPopBox (← d.state)) (Bubble.EdPop.fontSize.thumbX 30) (Bubble.EdPop.ctrlY 1)
    d.write "cd"
    same "typing goes on after the pop-over" (← box d) "abcd"
    -- A click in the box moves the caret; it is no click on the page.
    let (x, y, _, w, h) ← need "the box" ((← d.state).edit.box.bind (Edit.textBoxAt (← d.state)))
    d.elapse 600; d.click (x + 2) (y + h / 2)
    same "a click in the box" (← box d) "abcd"
    d.write "x"
    same "the caret is where the click was" (← box d) "xabcd"
    check "a wide box has room" (30 < w)
    -- Keys that are commands elsewhere are letters here.
    d.write "rh0"; d.key .backspace
    same "letters" (← box d) "xrhabcd"
    same "the page was not turned" (View.rotDeg (← d.state).canvas.rot) 0
    -- Undo of the text itself, not of the marks.
    d.key .escape
    same "Escape" ((← d.marks).map (·.text)) ["xrhabcd"]
  -- In the note editor Undo is about its text.
  board.onScript fun d _ => do
    d.whole
    discard <| d.light 0 hues "green"
    d.noteOn 0 words "words"; d.write "abc"; d.ctrl 'z'
    same "Ctrl+Z in a note takes no mark away" (← d.marks).length 2
    check s!"it is about the text: {← d.editor}" ((← d.editor).startsWith "edit: " && (← d.editor) != "edit: abc")
    d.key .escape
    d.ctrl 'f'; d.write "x"; d.ctrl 'z'
    same "nor in the find bar" (← d.marks).length 1
  -- Closing the document or the viewer while something is typed: it is a mark first, and marks are not lost.
  for (what, leave) in [("Ctrl+W", fun (d : Drive) => d.ctrl 'w'), ("Ctrl+Q", (·.ctrl 'q')), ("the window's button", (·.native (.window .closeRequested)))] do
    board.onScript fun d _ => do
      d.whole
      d.press "Add text"; d.clickIn 0 (around 200 450); d.write "typed"
      leave d; d.calm
      same s!"{what}: the text typed is a mark" ((← d.marks).map (·.text)) ["typed"]
      same s!"{what}: the viewer goes on" ((← d.ended.get), (← d.state).pages.size) (none, 2)
      d.reads "Unsaved marks"
      d.press "Cancel"
      same s!"{what}: after Cancel" ((← d.ended.get), (← d.marks).length) (none, 1)
    -- A note of the file, whose new text is only in the editor.
    let note : Marks.Mark := ⟨0, 0, .yellow, .note "old" (.point ⟨300, 400⟩)⟩
    let store : Marks.Store := { marks := #[note], nextId := 1, saved := [0], base := [note] }
    ({ board with store := .ofStore store } : Booklet).onScript fun d _ => do
      d.whole
      d.clickIn 0 (← d.icon note) 2; d.write "er"
      same s!"{what}: it is being typed" (← d.editor) "edit: older"
      leave d; d.calm
      same s!"{what}: the note has its new text" ((← d.marks).map (·.text)) ["older"]
      same s!"{what}: the viewer goes on" ((← d.ended.get), (← d.state).pages.size) (none, 2)

/-- Undo while a mark is dragged and while a stroke is drawn; a new line at a caret set with a click. -/
def undoInDragCase : Test Unit := board.onScript fun d _ => do
  d.whole
  d.press "Draw"; d.pull 0 (300, 200) 0 (400, 200)
  d.press "Select text"; d.clear
  let (x, y) ← d.spot 0 350 200
  d.elapse 600; d.move x y; d.down x y; d.move (x + 40) y
  d.ctrl 'z'
  d.move (x + 80) y; d.up (x + 80) y
  same "the dragged drawing is undone, and stays so" (← d.marks).length 0
  check "no drag is left" (← d.state).edit.drag.isNone
  d.key (.character 'Z') { control := true, shift := true }
  same "Redo" (← d.marks).length 1
  let first ← d.newest
  check "at its first place" (((isInk first).map (·.1.headD [])).getD [] |>.head?.any (close · ⟨300, 200⟩))
  d.press "Draw"
  let (x, y) ← d.spot 0 200 400
  d.elapse 600; d.move x y; d.down x y; d.move (x + 40) y
  d.ctrl 'z'
  d.move (x + 80) y; d.up (x + 80) y
  d.press "Select text"; d.clear
  check "Undo during a stroke leaves the marks and the steps in order" ((← d.marks).length ≤ 1)
  let n := (← d.marks).length
  d.ctrl 'z'
  check "and Undo goes on from there" ((← d.marks).length + 1 == n || n == 0)
  -- A new line at the place of a click is asked for with Shift and Return.
  d.noteOn 0 words "words"; d.write "abcd"
  d.key .home; d.key .right
  d.key .enter { control := true }
  check s!"Control and Return: a new line at the caret, or a word about it: {← d.editor}, {← d.status}"
    ((← d.editor) == "edit: a\nbcd" || ((← d.editor) == "edit: abcd" && (← d.status) == "press Shift+Return to start a new line here"))
  d.key .enter { shift := true }; d.write "x"
  same "Shift and Return" (← d.editor) "edit: a\nxbcd"

/-- Drags that begin on a mark, end outside, or are interrupted. -/
def dragCase : Test Unit := board.onScript fun d _ => do
  d.whole
  let inks : IO (List (List Pt)) := return (← d.marks).filterMap isInk |>.flatMap (·.1)
  -- Text under a highlight can be selected.
  discard <| d.light 0 words "second line of"
  d.over 0 words "line"
  same "a drag on a highlight selects text" (← d.chosen) "line"
  check "and moves nothing" ((← d.marks).map (·.quads) == [[boxIn words "second line of"]])
  d.clear
  -- A stroke that leaves the page stays on its page.
  d.press "Draw"
  let (x, y) ← d.spot 0 300 60
  let c ← d.canvas
  d.elapse 600
  d.drag x y x (c.y + c.h + 40)
  let [s] ← inks | stop "one stroke"
  check s!"the stroke is a mark of the first page" ((← d.newest).page == 0 && 1 < s.length)
  d.ctrl 'z'
  -- Escape, a deleted mark and a turn of the wheel during a drag.
  let (x, y) ← d.spot 0 300 400
  d.elapse 600; d.move x y; d.down x y; d.move (x + 30) y; d.key .escape; d.move (x + 60) y; d.up (x + 60) y
  check "after Escape in a stroke the next press is a new one" (← d.state).edit.drag.isNone
  -- As in the Tk viewer the stroke goes on; it is a drawing of its own.
  let n := (← d.marks).length
  same "the stroke is kept" ((← inks).length, n) (1, 2)
  d.pull 0 (300, 200) 0 (400, 200)
  same "it draws again, in the drawing that the stroke began" ((← inks).length, (← d.marks).length) (2, n)
  d.press "Select text"; d.clear
  d.elapse 600
  let (x, y) ← d.spot 0 350 200
  d.move x y; d.down x y; d.move (x + 40) y
  d.key .delete
  d.move (x + 80) y; d.up (x + 80) y
  same "deleted while it is dragged" (← d.marks).length (n - 1)
  check "no drag is left" (← d.state).edit.drag.isNone
  d.over 0 third "third"
  same "text can be selected after it" (← d.chosen) "third"

/-! ## Undo and Delete -/

/-- Every kind of change back and forth; the keys that delete. -/
def undoCase : Test Unit := board.onScript fun d _ => do
  d.whole
  let now : IO (Array Marks.Mark) := return (← d.state).edit.marks.marks
  let redo : Test Unit := d.key (.character 'Z') { control := true, shift := true }
  let mut seen : Array (String × Array Marks.Mark) := #[("nothing", ← now)]
  let steps : List (String × Test Unit) := [
    ("a highlight", do discard <| d.light 0 hues "green"),
    ("another", do discard <| d.light 0 words "words"),
    ("a colour", do d.clickIn 0 (boxIn hues "green"); d.menu 1 "Highlight colour: Pink"; d.clear),
    ("a comment", do d.clickIn 0 (boxIn hues "green"); d.press "Add comment"),
    ("its text", do d.write "one"; d.key .enter; d.key .escape; d.clear),
    ("a drawing", do d.press "Draw"; d.pull 0 (300, 400) 0 (400, 400)),
    ("a second stroke", do d.pull 0 (300, 380) 0 (400, 380)),
    ("moved", do d.press "Select text"; d.clear; d.pull 0 (350, 380) 0 (350, 300)),
    ("a text", do d.press "Add text"; d.clickIn 0 (around 200 200); d.write "abc"; d.key .escape; d.press "Select text"; d.clear),
    ("a highlight with its comment deleted", do d.clickIn 0 (boxIn hues "green"); d.key .delete),
    ("a drawing deleted", do d.clickIn 0 (around 350 300); d.key .backspace)]
  for (name, act) in steps do
    act
    seen := seen.push (name, ← now)
  same "the marks at the end" ((← d.marks).map fun m => (m.isHighlight, m.isFreeText)) [(true, false), (false, true)]
  for i in [1 : seen.size] do
    d.ctrl 'z'
    let (name, want) := seen[seen.size - 1 - i]?.getD ("?", #[])
    check s!"undone, back to: {name}" (Marks.sameMarks (← now) want)
  same "no star without marks" (← d.title) "a.pdf - page 1/2 - LeanPDF"
  check "Undo is off" !(← d.state).context.canUndo
  d.filled "nothing is drawn" 0 (boxIn hues "green") white
  for i in [1 : seen.size] do
    redo
    let (name, want) := seen[i]?.getD ("?", #[])
    check s!"redone: {name}" (Marks.sameMarks (← now) want)
  check "Redo is off" !(← d.state).context.canRedo
  -- A new change forgets what was undone.
  d.ctrl 'z'
  discard <| d.light 0 third "third"
  check "Redo is off after a change" !(← d.state).context.canRedo
  d.ctrl 'z'
  d.begins "undone ("
  -- Delete and Backspace in a field, in a note and in the find bar edit the text there.
  let m ← d.light 0 third "line"
  let count := (← d.marks).length
  d.clickIn 0 (boxIn third "line")
  same "selected" (← d.picked) (some m.id)
  d.ctrl 'f'; d.write "abcd"; d.key .left; d.key .backspace; d.key .delete
  same "in the find bar" ((← d.state).overlay.findText, (← d.marks).length) ("ab", count)
  d.clear; d.clear
  d.clickIn 0 (boxIn third "line"); d.press "Add comment"
  d.write "abcd"; d.key .left; d.key .backspace; d.key .delete
  same "in a note" ((← d.editor), (← d.marks).length) ("edit: ab", count + 1)
  d.key .enter
  -- In a note that is shown they delete the note, and nothing else, also when the key repeats.
  for k in [LeanGtk.LogicalKey.delete, .backspace] do
    same "the note is shown" (← d.editor) "view: ab"
    let id := (← d.newest).id
    d.keyEvent k true; for _ in [:3] do d.keyEvent k true («repeat» := true)
    d.keyEvent k false
    same "only the note goes" ((← d.marks).length, (← d.editor), (← d.marks).any (·.id == id)) (count, "closed", false)
    d.ctrl 'z'
    same "Undo" (← d.marks).length (count + 1)
    d.clickIn 0 (← d.icon (← d.newest))
  d.key .escape; d.clear
  -- Without a selected mark nothing is deleted; Backspace is then the key for the page before.
  d.key .delete; d.key .backspace
  same "nothing selected, nothing deleted" (← d.marks).length (count + 1)
  -- The bubble's delete takes the comment with the highlight.
  d.clickIn 0 (boxIn third "line"); d.press "Delete"
  same "a highlight goes with its comment" (← d.marks).length (count - 1)

/-! ## Tools -/

/-- One tool at a time. The shapes of the pointer are missing until lean-gtk has them (need G6b). -/
def toolsCase : Test Unit := do
  let link : Line := ("a link", 72, 500)
  let book : Booklet := { leaves := [{ lines := [words, link], links := [⟨boxIn link "a link", .goto 1 none none⟩] }, { lines := [other] }] }
  book.onScript fun d _ => do
    let on : IO String := do
      let u := (← d.state).edit.ui
      return s!"{u.tool} {match u.editor with | .none => "none" | .text => "text" | .draw => "draw"}"
    same "Select text at first" (← on) "false none"
    for (tool, want) in [("Highlight", "true none"), ("Draw", "false draw"), ("Add text", "false text"), ("Highlight", "true none"),
        ("Add text", "false text"), ("Draw", "false draw"), ("Draw", "false none"), ("Highlight", "true none"), ("Select text", "false none")] do
      d.press tool
      same s!"after {tool}" (← on) want
    d.press "Highlight"; d.clear; d.clear
    same "Escape does not end a tool" (← on) "true none"
    d.press "Select text"
    -- With Draw a press on a link draws; with Add text it writes; with Select text it goes there.
    d.press "Draw"; d.clickIn 0 (boxIn link "link"); d.calm
    d.isOn "Draw" 0
    same "a dot" (← d.marks).length 1
    d.ctrl 'z'
    d.press "Add text"; d.clickIn 0 (boxIn link "link"); d.calm
    d.isOn "Add text" 0
    check "a box" (← d.state).edit.box.isSome
    d.key .escape; d.press "Select text"; d.clear
    d.clickIn 0 (boxIn link "link"); d.calm
    d.isOn "Select text" 1

/-! ## A full page -/

/-- A page on which another program has made 4,090 annotations. -/
def fullCase : Test Unit := do
  let f := board.facts
  let f := { f with pages := f.pages.zipIdx.map fun (p, i) => if i == 0 then { p with annots := 4090 } else p }
  scripted (fun | .docFacts => said (.docFacts f) | r => board.answer r) fun d _ => do
    d.calm; d.whole
    discard <| d.light 0 words "second"
    discard <| d.light 0 words "second"
    d.clickIn 0 (boxIn words "second"); d.press "Add comment"; d.write "c"; d.key .enter; d.key .escape
    d.clickIn 0 (around 600 100) (button := 3); d.choose "Add note..."; d.write "n"; d.key .enter; d.key .escape
    d.press "Draw"; d.pull 0 (300, 400) 0 (400, 400); d.press "Add text"
    d.clickIn 0 (around 200 300); d.write "t"; d.key .escape; d.press "Select text"; d.clear
    same "six marks fit" (← d.marks).length 6
    let before := (← d.marks).toArray
    let past := (← d.state).edit.history.past.length
    let refused (what start : String) : Test Unit := do
      check s!"{what}: refused with a reason: {← d.status}" ((← d.status).startsWith start && ((← d.status).splitOn "4096").length == 2)
      check s!"{what}: nothing changed" (Marks.sameMarks (← d.marks).toArray before)
      same s!"{what}: no step of Undo" (← d.state).edit.history.past.length past
    d.over 0 third "third"; d.key (.character 'h'); refused "a highlight" "highlight not added: "
    d.clear
    d.over 0 third "third"; d.menu 1 "Add note..."; refused "a note" "note not added: "
    same "no editor" (← d.editor) "closed"
    d.clear
    d.press "Draw"; d.pull 0 (300, 200) 0 (400, 200); refused "a drawing" "drawing not added: "
    d.press "Add text"; d.clickIn 0 (around 300 150); refused "a text" "text not added: "
    check "no box to type in" (← d.state).edit.box.isNone
    d.press "Select text"
    -- What is there can be changed, deleted and brought back.
    d.clear; d.clickIn 0 (around 350 400); d.key .delete
    same "a mark can be deleted" (← d.marks).length 5
    discard <| d.light 0 third "third"
    same "then there is room for one" (← d.marks).length 6
    -- The other page has room.
    d.key (.end); d.calm
    discard <| d.light 1 other "page"
    same "the other page" (← d.marks).length 7

/-! ## Two pages, turned pages -/

/-- Marks in two-page view and on turned pages. -/
def spreadCase : Test Unit := do
  for turn in [0, 1] do
    let book : Booklet := { leaves := [{ lines := [words], turn }, { lines := [other], turn }] }
    book.onScript (opts := { mode := (.page, .odd) }) fun d _ => do
      d.whole
      for view in [0, 1, 2] do
        let what := s!"page turned by {90 * turn}, view by {90 * view}"
        for (p, l, w, v) in [(0, words, "second", "line"), (1, other, "page", "with")] do
          let m ← d.light p l w
          check s!"{what}, page {p + 1}: a highlight" (m.page == p && m.quads == [boxIn l w])
          d.filled s!"{what}, page {p + 1}" p (boxIn l w) Marks.Color.yellow.rgb
          d.noteOn p l v; d.write "n"; d.key .enter; d.key .escape; d.clear
          let n ← d.newest
          let b ← d.icon n
          d.clickIn p b
          same s!"{what}, page {p + 1}: its icon" (← d.editor) "view: n"
          d.key .escape
          d.pull p (b.llx + 4, b.lly + 4) p (b.llx + 104, b.lly - 96)
          check s!"{what}, page {p + 1}: dragged" (close (cornerOf (← d.icon n)) ⟨b.llx + 100, b.ury - 100⟩)
          d.press "Draw"; d.pull p (200, 300) p (300, 200)
          let ends := (((isInk (← d.newest)).map (·.1.headD [])).getD [])
          check s!"{what}, page {p + 1}: a stroke" ((← d.newest).page == p && ends.head?.any (close · ⟨200, 300⟩ 3) &&
            ends.getLast?.any (close · ⟨300, 200⟩ 3))
          d.press "Add text"; d.clickIn p (around 300 500); d.write "text"; d.key .escape
          check s!"{what}, page {p + 1}: a text" ((← d.newest).page == p && (isText (← d.newest)).any fun t => close t.2.1 ⟨300, 500⟩ 3)
          d.press "Select text"; d.clear
        for _ in [:20] do d.ctrl 'z'
        same s!"{what}: all undone" (← d.marks).length 0
        d.key (.character 'r'); d.calm

/-! ## Marks of the file -/

/-- The document of a run with its marks, saved into a file of the case. -/
def Drive.saved (d : Drive) (name : String) : Test System.FilePath := do
  let s ← d.state
  let doc ← need "a document" s.files.doc
  let open' ← match Api.openBytes doc.bytes with
    | .ok o => pure o
    | .error e => stop e.message
  match Save.build {} open'.doc s.edit.marks (Save.pdfDate 0) (ByteArray.mk (Array.replicate 64 7)) with
  | .error e => stop e
  | .ok (bytes, _, _) =>
    let file := (← read).dir / name
    IO.FS.writeBinFile file bytes
    return file

/-- Marks that the file has: shown by the renderer, changed in a preview. -/
def savedCase : Test Unit := do
  -- White words: what is seen is the marks.
  let book : Booklet := { leaves := [{ lines := [], content := String.join ([hues, words, third].map fun (t, x, y) =>
    s!"BT 1 g /F1 10 Tf {x} {y} Td {pdfText t} Tj ET\n") }, { lines := [other] }] }
  let name ← IO.mkRef (none : Option System.FilePath)
  book.onWorker fun d => do
    discard <| d.light 0 hues "green"
    d.noteOn 0 words "words"; d.write "in the file"; d.key .enter; d.key .escape; d.clear
    name.set (← d.saved "marked.pdf")
  onFile (← need "the file" (← name.get)) fun d => do
    let previewing : IO Bool := return (← d.state).edit.preview.isSome
    let green := boxIn hues "green"
    let [h, n] ← d.marks | stop "two marks in the file"
    check "a highlight and a note" (h.isHighlight && n.isNote && n.text == "in the file")
    same "nothing is unsaved" (← d.title) "marked.pdf - page 1/2 - LeanPDF"
    d.filled "the highlight of the file" 0 green Marks.Color.yellow.rgb
    -- Recoloured: the preview shows it in the new colour, not in both.
    d.clickIn 0 green
    same "it can be selected" (← d.picked) (some h.id)
    d.menu 1 "Highlight colour: Blue"; d.calm; d.elapse 200; d.calm
    d.tells "mark recoloured: blue"
    check "the pages come from a preview" (← previewing)
    d.clear
    d.filled "recoloured" 0 green Marks.Color.blue.rgb
    same "unsaved" (← d.title) "* marked.pdf - page 1/2 - LeanPDF"
    -- Hidden: a highlight of the file is in the page's picture and stays there, as in the Tk viewer.
    d.menu 1 "Show all highlights"
    d.clickIn 0 green
    check "but it is not selected" (← d.picked).isNone
    d.menu 1 "Show all highlights"; d.clear
    -- Deleted.
    d.clickIn 0 green; d.key .delete; d.calm; d.elapse 200; d.calm
    d.filled "deleted" 0 green white
    d.ctrl 'z'; d.calm; d.elapse 200; d.calm; d.clear
    d.filled "Undo" 0 green Marks.Color.blue.rgb
    d.ctrl 'z'; d.calm; d.elapse 200; d.calm; d.clear
    d.filled "Undo again: as in the file" 0 green Marks.Color.yellow.rgb
    check "no preview is needed" !(← previewing)
    same "and nothing is unsaved" (← d.title) "marked.pdf - page 1/2 - LeanPDF"
    -- Changes one after the other, faster than the previews: the last one counts.
    d.clickIn 0 green
    for c in ["Pink", "Green", "Red"] do d.menu 1 s!"Highlight colour: {c}"
    d.ctrl 'z'
    d.calm; d.elapse 200; d.calm; d.clear
    d.filled "the last of quick changes" 0 green Marks.Color.green.rgb
    d.ctrl 'z'; d.ctrl 'z'
    d.calm; d.elapse 200; d.calm; d.clear
    d.filled "back" 0 green Marks.Color.yellow.rgb
    -- The note moved: its icon goes from the old place to the new one.
    let b ← d.icon n
    let yellow (b : Box) : Test Nat := do d.count (← d.boxOf 0 b) (alike · Marks.Color.yellow.rgb 8)
    check "its icon" (10 < (← yellow b))
    d.pull 0 (b.llx + 4, b.lly + 4) 0 (b.llx + 104, b.lly - 96)
    d.calm; d.elapse 200; d.calm; d.clear
    let moved ← d.icon n
    check "moved" (close (cornerOf moved) ⟨b.llx + 100, b.ury - 100⟩)
    check "drawn at the new place" (10 < (← yellow moved))
    same "not at the old one" (← yellow b) 0
    -- Text of the document can be selected and found while the preview is shown.
    d.over 0 third "third"
    same "text" (← d.copy) "third"
    d.clear
    -- Its text.
    d.clickIn 0 moved 2; d.write "!"; d.key .enter; d.calm
    same "its text" (← d.editor) "view: in the file!"
    d.key .escape
    -- A new mark needs no preview; both are there.
    discard <| d.light 0 third "line"; d.calm; d.elapse 200; d.calm; d.clear
    d.filled "a new one beside them" 0 (boxIn third "line") Marks.Color.red.rgb
    for _ in [:3] do d.ctrl 'z'
    d.calm; d.elapse 200; d.calm; d.clear
    same "all undone" (← d.title) "marked.pdf - page 1/2 - LeanPDF"
    check "the icon is back" (10 < (← yellow b))

/-- What an encrypted document allows: marks as in any other; saving has its own rules (row 30.14). -/
def securedCase : Test Unit := do
  for name in ["aes-256", "rc4-40"] do
    onFile s!"SRC/TEST/fixtures-write/encrypted/{name}.pdf" fun d => do
      d.whole; d.key .home; d.calm
      d.ctrl 'a'; d.elapse 200; d.calm
      let text := (← d.chosen).length
      check s!"{name}: it has text" (0 < text)
      d.key (.character 'h'); d.calm
      same s!"{name}: a highlight" ((← d.marks).map (·.isHighlight)) [true]
      check s!"{name}: unsaved" ((← d.title).startsWith "* ")
      d.clear
      let b ← need "the page" ((← d.state).pages[0]?.map (·.box))
      d.press "Draw"; d.pull 0 (b.urx / 4, b.ury / 4) 0 (b.urx / 2, b.ury / 2)
      same s!"{name}: a drawing" (← d.marks).length 2
      d.ctrl 'z'; d.ctrl 'z'
      same s!"{name}: undone" (← d.marks).length 0
  -- The same in a file whose marks are in it, through the encrypted preview.
  let name ← IO.mkRef (none : Option System.FilePath)
  onFile "SRC/TEST/fixtures-write/encrypted/aes-256.pdf" fun d => do
    d.whole; d.key .home; d.calm
    let b ← need "the page" ((← d.state).pages[0]?.map (·.box))
    d.press "Draw"; d.pull 0 (b.urx / 4, b.ury / 4) 0 (b.urx / 2, b.ury / 2)
    name.set (← d.saved "marked.pdf")
  onFile (← need "the file" (← name.get)) fun d => do
    d.whole; d.key .home; d.calm
    same "the drawing is read back" ((← d.marks).map fun m => (isInk m).isSome) [true]
    let b ← need "the page" ((← d.state).pages[0]?.map (·.box))
    d.clickIn 0 (around (b.urx * 3 / 8) (b.ury * 3 / 8)); d.key .delete; d.calm; d.elapse 200; d.calm
    same "deleted" (← d.marks).length 0
    check "in a preview" (← d.state).edit.preview.isSome

/-- The cases of this file. -/
def marksCases : List Case := [
  { name := "gui.marks.highlight-note", what := "five colours, recolouring, two on one text", run := highlightCase },
  { name := "gui.marks.highlight-note/pages", needs := .worker, what := "over two pages; ink stays black", run := highlightPagesCase },
  { name := "gui.marks.highlight-note/notes", what := "notes on a text, at a point, on a highlight", run := notesCase },
  { name := "gui.marks.bubble", what := "the bubble, its colours, the Highlight tool, Show all", run := bubbleCase },
  { name := "gui.marks.text-draw", what := "an added text: typed, styled, moved, edited, emptied", run := textCase },
  { name := "gui.marks.text-draw/draw", what := "strokes, the pen, opacity, moving", run := drawCase },
  { name := "gui.note.close", what := "a draft on every way of closing", run := noteCloseCase },
  { name := "gui.note.close/typing", what := "typing keeps the keyboard; Close and Quit lose nothing", run := typingCase },
  { name := "gui.note.move", what := "reading and typing, Return, dragging the icon", run := noteMoveCase },
  { name := "gui.marks.icon-place", what := "icons at the end of the text, none over another", run := iconsCase },
  { name := "gui.marks.undo", what := "eleven changes back and forth; Delete and Backspace", run := undoCase },
  { name := "gui.marks.drag", what := "drags on a mark, off the page, interrupted", run := dragCase },
  { name := "gui.marks.drag/undo", what := "Undo during a drag; a new line at the caret", run := undoInDragCase },
  { name := "gui.tool.cursors", what := "one tool at a time, and what a press does with it", run := toolsCase },
  { name := "gui.marks.full", what := "a full page refuses a mark of every kind", run := fullCase },
  { name := "gui.marks.spread", what := "marks in two-page view, pages and views turned", run := spreadCase },
  { name := "gui.marks.saved", needs := .worker, what := "marks of the file: changed, deleted, moved in a preview", run := savedCase },
  { name := "gui.marks.secured", needs := .worker, what := "marks in encrypted documents", run := securedCase }]

end LeanPdf.Shell.Gui.Test
