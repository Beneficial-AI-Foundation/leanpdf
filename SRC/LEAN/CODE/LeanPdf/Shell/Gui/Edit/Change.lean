import LeanPdf.Shell.Gui.Edit.Layout
import LeanPdf.Shell.Gui.Edit.Words

/-!
# Marks: changing them (task 30.12b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. Every change of the marks goes through `put`,
which makes it a step of the history and tells everybody (`Notice.marks`); what the page has no room for is
refused before (`refused`). What a change means is decided by `App/Marks.lean` and `App/Note.lean` alone, as in
the Tk viewer.

A document that is encrypted or forbids changes is treated as in the Tk viewer: marks can be made; what the
file may become is decided when it is saved.
-/

namespace LeanPdf.Shell.Gui.Edit

open LeanPdf LeanPdf.Core LeanPdf.Shell.App
open Raster.Geom (Pt)

/-- One step after another: `next` goes on from the part that `r` leaves. -/
def andThen (r : Step Part) (next : Part → Step Part) : Step Part :=
  let t := next r.part
  { part := t.part, cmds := r.cmds ++ t.cmds, send := r.send ++ t.send }

/-- Tells the user something after a step. -/
def telling (r : Step Part) (text : String) : Step Part := { r with send := r.send ++ [.chrome (.status text)] }

/-- **New marks**: a step of the history (`merge`: the same step as the last one, for a slider that is
drawn), and news for everybody. -/
def put (e : Part) (marks : Marks.Store) (merge : Bool := false) : Step Part :=
  { part := { e with marks, history := e.history.record marks.marks merge }, send := [.notice .marks] }

/-- Why the marks cannot become `marks`: a page would hold more annotations than a reader looks at. -/
def refused (s : State) (e : Part) (marks : Marks.Store) : Option String :=
  s.files.doc.bind fun d => d.room.check e.marks marks

/-- Nothing is selected in the text any more. -/
def unselect : List Gui.Msg := [.overlay .unselect]

/-! ### The note editor -/

/-- The first name in the key of the note editor's node. -/
def noteKey : String := "note"

/-- The number of characters of a text as the reader sees them. -/
def characters (t : String) : Nat := (LeanGtk.Grapheme.clusters t).size

/-- Most characters that a note or an added text can grow to in its editor. With a longer text, which only a paste
brings, the window would stand still for seconds at each key: every change sets the whole text anew. -/
def mostWritten : Nat := 20000

/-- **Whether a change of `before` to `text` is not taken**: the text would grow beyond the limit. Then the editor
gets the text before it back. A longer one that a file has can still be read, changed and made shorter. -/
def tooLong (before text : String) : Bool := mostWritten < text.length && before.length < text.length

/-- What the user is told then. -/
def tooLongText : String := s!"nothing was added: a text can have at most {mostWritten} characters"

/-- A text and its caret in the note editor. -/
def noteFilled (s : State) (e : Part) (text : String) (caret : Nat := characters text) : Part :=
  { e with noteText := text, noteBefore := text, noteCaret := some caret, noteClicks := s.clicks.serial, noteTop := 0 }

/-- Deletes mark `id` and, with a highlight, its comment, without asking whether there is room. -/
def dropMark (e : Part) (id : Nat) : Step Part :=
  match e.marks.find? id with
  | none => .same e
  | some m =>
    let e := { e with selected := if e.selected == some id then none else e.selected }
    telling (put e (e.marks.removeWithComment id)) s!"{markName m} deleted"

/-- A new line at the caret of the note editor, which lean-gtk's editor does not make at Control and
Return. Where the caret is, the program knows only after typing (`Part.noteCaret`); else it says what the user
can do. -/
def noteNewline (s : State) (e : Part) : Step Part :=
  match e.noteCaret.filter fun _ => e.noteClicks == s.clicks.serial with
  | none => .say e "press Shift+Return to start a new line here"
  | some n =>
    let cs := (LeanGtk.Grapheme.clusters e.noteText).toList
    .same (noteFilled s e (String.join (cs.take n) ++ "\n" ++ String.join (cs.drop n)) (n + 1))

/-- The path to the text of the note editor in the window (`Edit/Panels.lean`), for the keyboard; a check in
`GuiTests/GuiEdit.lean` finds it there. -/
def noteFieldId (id : Nat) : LeanGtk.NodeId :=
  { path := LeanGtk.IdPath.root.child 0 |>.child 0 (some (LeanGtk.Storable.encode (noteKey, id)))
    kind := .custom "EditableTextEditor" }

/-- The key of the text box's text. -/
def boxKey : String := "text box"

/-- The path to the text of the open text box, for the keyboard. -/
def boxFieldId : LeanGtk.NodeId :=
  { path := LeanGtk.IdPath.root.child 0 |>.child 1 |>.child 0 |>.child 0 (some (LeanGtk.Storable.encode boxKey))
    kind := .custom "EditableTextEditor" }

/-- Carries out an effect of the note editor. -/
def noteEffect (s : State) (e : Part) : Note.Effect → Step Part
  | .save id t =>
    match e.marks.find? id with
    | none => .same e
    | some m => if m.text == t then .say e "note unchanged"
      else telling (put e (e.marks.setText id t)) s!"note saved ({t.length} characters)"
  | .delete id => dropMark e id
  | .reload t => .same (noteFilled s e t)
  | .newline => noteNewline s e
  | .closeWindow => .same (noteFilled s e "")
  | .openWindow _ t => .same (noteFilled s e t)
  | .raise | .view => .same e
  | .edit => match e.note.id? with
    | some id => { part := noteFilled s e e.noteText, cmds := [.focus (noteFieldId id)] }
    | none => .same e

/-- **A step of the note editor**: what `Note.step` says is done, and nothing else. If the page has no room for
it nothing happens, and the editor stays open with what was typed. -/
def noteStep (s : State) (e : Part) (ev : Note.Event) : Step Part :=
  let (mode, fx) := Note.step e.marks e.note ev
  match s.files.doc.bind (·.room.noteRefused e.marks fx) with
  | some why => .say e s!"note not changed: {why}"
  | none =>
    let r := fx.foldl (fun r x => andThen r (noteEffect s · x)) (.same { e with note := mode })
    match noteStepText e.note mode ev fx with
    | some text => telling r (s.opts.platform.keyText text)
    | none => r

/-- Opens the editor of note `id`. -/
def openNote (s : State) (e : Part) (id : Nat) : Step Part := noteStep s e (.openNote id e.noteText)

/-- **The text that Return saves.** lean-gtk's editor has already made a new line when the program hears of the
key: the text before that, if a new line at one place is the whole change. What was selected, and is gone, comes
back with it. `before` is the text after the key before this one. -/
def entered (before text : String) : String :=
  let a := before.toList
  let b := text.toList
  let head := (a.zip b).takeWhile (fun (x, y) => x == y) |>.length
  match b.drop head with
  | '\n' :: rest => if rest.isSuffixOf (a.drop head) then before else text
  -- The new line took the place of a text that begins with one.
  | [] => if head < a.length && b.getLast? == some '\n' then before else text
  | _ => text

/-- **Where the caret is after a change** of `before` to `text`, in characters as the reader sees them; `prior`:
where it was. `none`: it could be in two places, because equal characters follow each other. -/
def caretAfter (prior : Option Nat) (before text : String) : Option Nat :=
  let a := (LeanGtk.Grapheme.clusters before).toList
  let b := (LeanGtk.Grapheme.clusters text).toList
  let same (a b : List String) : Nat := (a.zip b).takeWhile (fun (x, y) => x == y) |>.length
  let head := same a b
  let tail := same a.reverse b.reverse
  if head + tail ≤ min a.length b.length then some (b.length - tail)
  else match prior with
    | none => none
    | some c =>
      if a.length ≤ b.length then some (c + (b.length - a.length))
      -- Backspace at the end; elsewhere it could have been Delete.
      else if c == a.length then some b.length
      else none

/-! ### The text box -/

/-- **Puts the open text box into the marks**: a new text, a changed one, or none. -/
def commitBox (s : State) (e : Part) : Step Part :=
  match e.box with
  | none => .same e
  | some t =>
    let e := { e with box := none }
    let text := String.ofList (t.text.toList.reverse.dropWhile (· == '\n')).reverse
    let blank := text.all Char.isWhitespace
    match t.id with
    | none =>
      if blank then .say e "empty text box discarded"
      else
        let (marks, id) := e.marks.add t.corner.page .yellow (.freeText text t.corner.pt t.size t.rgb)
        match refused s e marks with
        | some why => .say e s!"text not added: {why}"
        | none => telling (put { e with selected := some id } marks)
            s!"page {t.corner.page + 1}: text added ({text.length} characters; drag it to move it, double-click to edit, Delete removes it)"
    | some id =>
      if blank then
        telling (put { e with selected := e.selected.filter (· != id) } (e.marks.remove id)) "text box deleted (emptied)"
      else if (e.marks.find? id).map (·.text) == some text then .say e "text unchanged"
      else telling (put { e with selected := some id } (e.marks.setText id text)) s!"text edited ({text.length} characters)"

/-! ### Commands -/

/-- The pages of a selection, in words. -/
def pagesText (ranges : List (Nat × Nat × Nat)) : String :=
  match ranges.map (·.1 + 1) with
  | [p] => s!"page {p}"
  | ps => s!"pages {ps.headD 0} to {ps.getLastD 0}"

/-- **Highlights the selection**, a mark for each of its pages in one step of the history; without a selection
recolours the selected highlight or note, or chooses the current colour. -/
def highlight (s : State) (e : Part) (chosen : Option Marks.Color) : Step Part :=
  let o := s.overlay
  let c := chosen.getD e.colour
  let e := { e with colour := c }
  if s.pages.isEmpty then .same e
  else if o.sel.isSome then
    if !o.complete then .say e "the page text is being read"
    else
      let (marks, last) := o.ranges.foldl (fun (acc : Marks.Store × Option Nat) (p, a, b) =>
        match acc.1.addHighlight p c (Select.rangeBoxes (o.cells p) a b) with
        | some (marks, id) => (marks, some id)
        | none => acc) (e.marks, none)
      match last, refused s e marks with
      | none, _ => .say e "nothing to highlight"
      | some _, some why => .say e s!"highlight not added: {why}"
      | some id, none =>
        let count := (o.ranges.map fun (p, a, b) => (Select.rangeText (o.cells p) a b).length).sum
        let r := put { e with selected := some id } marks
        telling { r with send := unselect ++ r.send }
          s!"{pagesText o.ranges}: highlighted {count} characters in {c.name} (click it to select it; Delete removes it)"
  else match selectedMark e, chosen with
    | some m, some c =>
      if m.isEditor then
        .say e s!"highlight colour: {c.name} (a text box takes its colour from the Add text pop-over, a drawing keeps its own)"
      else telling (put e (e.marks.recolor m.id c)) s!"mark recoloured: {c.name}"
    | none, some c => .say e s!"highlight colour: {c.name} (select text, then Highlight)"
    | _, none => .say e "select text first (drag over it or double-click a word), then Highlight"

/-- **Adds a note and opens it for typing**: with a position at the point there, or to the selection if the
point is in it; without one to the selection, else as the comment of the selected highlight (or opens that),
else in the middle of the view. -/
def addNote (s : State) (e : Part) (position : Option LeanGtk.Point) : Step Part :=
  let o := s.overlay
  if s.pages.isEmpty then .same e
  else
    let click := position.bind (pageAt s)
    -- The part of the selection on the page of the click, else on its last page.
    let range := match click.bind fun c => o.ranges.find? (·.1 == c.page) with
      | some r => some r
      | none => o.ranges.getLast?
    let boxes := (range.map fun (p, a, b) => Select.rangeBoxes (o.cells p) a b).getD []
    let on := (range.map (·.1)).getD s.canvas.page
    let mark := if position.isSome then none else (selectedMark e).filter fun m => !m.isNote && !m.quads.isEmpty
    let anchored : Option (Marks.Anchor × Nat × Marks.Color) := match click with
      | some c => (Marks.noteAnchor (if c.page == on then boxes else []) (some c.pt)).map (·, c.page, .yellow)
      | none => match (if position.isSome then none else Marks.noteAnchor boxes none) with
        | some a => some (a, on, .yellow)
        | none => mark.map fun m => (.quads m.quads none, m.page, e.marks.commentColor m)
    let there := if anchored.isSome && boxes.isEmpty then mark.bind fun m => (e.marks.noteOn m.page m.quads).map (·, m) else none
    match there with
    | some (id, m) =>
      andThen (.say e s!"page {m.page + 1}: comment of the {m.color.name} highlight") (openNote s · id)
    | none =>
      let middle : LeanGtk.Point := ⟨s.opts.logical (s.canvas.port.1 / 2), s.opts.logical (s.canvas.port.2 / 2)⟩
      match anchored.orElse fun _ => (Overlay.pointAt s middle).map fun p => (.point p.pt, p.page, .yellow) with
      | none => .same e
      | some (anchor, page, colour) =>
        let anchor := match anchor with
          | .point p => .point (Marks.placedPoint (pageBox s page) p)
          | a => a
        let (marks, id) := e.marks.addNote page colour "" anchor
        match refused s e marks with
        | some why => .say e s!"note not added: {why}"
        | none =>
          let r := put { e with selected := some id } marks
          let r := andThen { r with send := unselect ++ r.send } (openNote s · id)
          -- If a draft was saved because this note opened, the user is told that.
          if r.part.note.id? != some id || (Note.step marks e.note (.openNote id e.noteText)).2.any
            (fun | .save .. => true | _ => false) then r
          else telling r (s.opts.platform.keyText s!"page {page + 1}: note added (type its text; {noteHelp})")

/-- Deletes the selected mark; the note editor closes if its note goes with it. -/
def deleteMark (s : State) (e : Part) : Step Part :=
  match e.selected with
  | none => if s.pages.isEmpty then .same e else .say e "no mark selected (click a highlight or note)"
  | some id =>
    match refused s e (e.marks.removeWithComment id) with
    | some why => .say e s!"mark not deleted: {why}"
    | none => andThen (dropMark e id) (noteStep s · .changed)

/-- **Undo and Redo**: an open text box is put into the marks first. The selected mark stays selected if it is
still there. -/
def undoRedo (s : State) (e : Part) (undo : Bool) : Step Part :=
  if s.pages.isEmpty then .same e
  else andThen (commitBox s e) fun e =>
    let h := e.history.record e.marks.marks
    match if undo then h.undo e.marks else h.redo e.marks with
    | none => .say { e with history := h } (if undo then "nothing to undo" else "nothing to redo")
    | some (h, marks) =>
      let e := { e with marks, history := h, selected := e.selected.filter fun id => (marks.find? id).isSome
                        ink := none, drag := none }
      let r := andThen { part := e, send := [.notice .marks] } (noteStep s · .changed)
      telling r (s.opts.platform.keyText (if undo then
          s!"undone ({h.past.length} more to undo, {h.future.length} to redo with Ctrl+Shift+Z)"
        else s!"redone ({h.future.length} more to redo, {h.past.length} to undo with Ctrl+Z)"))

end LeanPdf.Shell.Gui.Edit
