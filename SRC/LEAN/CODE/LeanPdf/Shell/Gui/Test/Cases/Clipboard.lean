import LeanPdf.Shell.Gui.Test.Cases.Files
import LeanPdf.Shell.Gui.Test.Cases.Select

/-!
# Cases: copy, cut and paste in the text fields (task 30.40)

Test-only, never shipped. lean-gtk's fields do this themselves, with Control and C, X, V (`Spec/Security/FieldClipboard.lean`,
`FieldPaste.lean` there); these cases are about what the viewer has to add or to leave alone: its own shortcuts on the
same keys, the texts that it takes from the fields, and their limits. The other program is `Drive.lends`; a real one is
in `gui.text.clipboard` of `SRC/TOOLS/gui-smoke.sh`.

The viewer has no field for a password (`SRC/DOC/viewer-gtk-differences.md` §1.11), so there is no case for one.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.App

/-- Presses Ctrl+X and says what is on the clipboard then. -/
def Drive.cut (d : Drive) : Test String := do
  d.copied.set #[]
  d.ctrl 'x'
  d.clip

/-- Gives the keyboard to the page field, which is empty then. -/
def Drive.pageField (d : Drive) : Test Unit := do
  d.clickBox (← need "the page field" (Chrome.pieceBox (← d.state) (· == .field)))

/-- What the three fields of the bars have: how each gets the keyboard, and its text. -/
def barFields (d : Drive) : List (String × Test Unit × IO String) := [
  ("the find bar", d.ctrl 'f', return (← d.state).overlay.findText),
  ("the go-to bar", d.ctrl 'g', return ((← d.state).chrome.gotoText).getD "closed"),
  ("the page field", d.pageField, return ((← d.state).chrome.field).getD "closed")]

/-- **The fields of the bars**: at the caret, once, over a selection; cut; undo; one line; a long text. -/
def barsClipboardCase : Test Unit := onPages 5 fun d => do
  for (name, enter, text) in barFields d do
    enter; d.write "alpha beta"
    same s!"{name}: copy without a selection" (← d.copy) "nothing"
    same s!"{name}: cut without a selection" (← d.cut, ← text) ("nothing", "alpha beta")
    d.ctrl 'a'
    same s!"{name}: copy" (← d.copy, ← text) ("alpha beta", "alpha beta")
    same s!"{name}: cut" (← d.cut, ← text) ("alpha beta", "")
    d.ctrl 'v'
    same s!"{name}: paste" (← text) "alpha beta"
    d.key .home; d.ctrl 'v'
    same s!"{name}: paste at the caret, once" (← text) "alpha betaalpha beta"
    d.write "x"
    same s!"{name}: the caret is behind it" (← text) "alpha betaxalpha beta"
    -- A part of the text, chosen with the keys.
    d.key .end
    for _ in [:4] do d.key .left { shift := true }
    same s!"{name}: a part" (← d.copy) "beta"
    d.lends "gamma"; d.ctrl 'v'
    same s!"{name}: paste over a selection" (← text) "alpha betaxalpha gamma"
    d.ctrl 'z'
    same s!"{name}: one undo takes the paste back" (← text) "alpha betaxalpha beta"
    -- What another program gives.
    d.ctrl 'a'; d.lends "two\nlines\r\nand\ta tab"; d.ctrl 'v'
    same s!"{name}: one line" (← text) "two lines and a tab"
    d.ctrl 'a'; d.lends (String.ofList (List.replicate 100000 'w')); d.ctrl 'v'
    same s!"{name}: a long text is cut" (← text).length Chrome.mostTyped
    d.write "z"
    same s!"{name}: nothing more goes in" (← text).length Chrome.mostTyped
    d.key .backspace; d.write "z"
    same s!"{name}: but in place of something" ((← text).length, (← text).endsWith "wz") (Chrome.mostTyped, true)
    d.calm; d.snap "long"
    d.key .escape
  -- The text is used as if it were typed.
  d.pageField; d.lends "3\n"; d.ctrl 'v'; d.key .enter; d.calm
  same "the page that was pasted" (← d.state).canvas.page 2
  d.ctrl 'g'; d.lends " 5 "; d.ctrl 'v'; d.key .enter; d.calm
  same "the page pasted into the go-to bar" (← d.state).canvas.page 4
  d.ctrl 'g'; d.lends (String.ofList (List.replicate 5000 '9')); d.ctrl 'v'
  d.tells "only the first 1000 characters are kept"
  d.key .enter; d.calm
  same "a text that names no page" (← d.state).canvas.page 4
  d.begins "no page with label or number"

/-- **Whose Ctrl+C it is**: the field's while it has the keyboard, else the pages'. Edit > Copy is about the pages. -/
def whoseCopyCase : Test Unit := prose.onWorker fun d => do
  d.over 0 fox "quick brown"
  d.ctrl 'f'
  same "in the empty find bar nothing is copied" (← d.copy) "nothing"
  d.write "lazy"; d.calm
  -- The press closes the bar, and the page moves up: so a click before the drag.
  d.clickIn 0 (boxIn dog "today")
  d.over 0 fox "quick brown"
  same "a press on the page takes the keyboard back" (← d.copy) "quick brown"
  d.pageField; d.write "12"; d.ctrl 'a'
  same "the page field" (← d.copy) "12"
  same "the selection on the page stays" (← d.chosen) "quick brown"
  d.copied.set #[]
  d.menu 1 "Copy"
  same "Edit > Copy" (← d.clip) "quick brown"
  d.key .escape
  d.over 0 fox "fox"
  d.ctrl 'v'
  same "a paste over the pages does nothing" ((← d.chosen), Chrome.typing (← d.state) |>.isNone) ("fox", true)
  same "and cut copies nothing" (← d.cut) "nothing"

/-- **Notes and added texts**: with their lines, and Return, undo and Control and Return still work after a paste. -/
def marksClipboardCase : Test Unit := do
  board.onScript fun d _ => do
    d.whole
    d.over 0 words "words"
    d.noteOn 0 words "words"; d.write "one"
    same "copy without a selection, though a text of the page was selected" (← d.copy) "nothing"
    d.lends " two\nthree"; d.ctrl 'v'
    same "the lines stay" (← d.editor) "edit: one two\nthree"
    d.key .enter { control := true }; d.write "four"
    same "Control and Return at the end of a paste" (← d.editor) "edit: one two\nthree\nfour"
    d.ctrl 'a'
    same "copy" (← d.copy) "one two\nthree\nfour"
    same "cut" (← d.cut, ← d.editor) ("one two\nthree\nfour", "edit: ")
    d.ctrl 'z'
    same "one undo" (← d.editor) "edit: one two\nthree\nfour"
    d.ctrl 'x'; d.ctrl 'v'; d.key .enter
    same "Return saves what was pasted" (← d.editor) "view: one two\nthree\nfour"
    same "the mark" ((← d.marks).map (·.text)) ["one two\nthree\nfour"]
    d.press "Edit"; d.ctrl 'v'; d.key .escape
    same "Escape leaves the note as it was" (← d.editor) "view: one two\nthree\nfour"
  -- A long text: whole, or not at all. What was there stays, and typing goes on.
  board.onScript fun d _ => do
    d.whole
    let long := String.join (List.replicate 500 "twenty characters..\n")
    d.noteOn 0 words "words"; d.lends long; d.ctrl 'v'
    same "a long note" (← d.editor).length (long.length + 6)
    d.write "x"; d.lends (long ++ long); d.ctrl 'v'
    same "the text before" (← d.editor) s!"edit: {long}x"
    d.tells "nothing was added: a text can have at most 20000 characters"
    d.write "y"; d.key .enter
    same "saved" ((← d.marks).map (·.text)) [long ++ "xy"]
  let box (d : Drive) : IO String := return ((← d.state).edit.box.map (·.text)).getD "closed"
  board.onScript fun d _ => do
    d.whole
    d.press "Add text"; d.clickIn 0 (around 200 450)
    d.lends "ab\ncd"; d.ctrl 'v'
    same "a text on the page" (← box d) "ab\ncd"
    d.key .left { shift := true }
    same "a part of it" (← d.copy) "d"
    same "cut" (← d.cut, ← box d) ("d", "ab\nc")
    d.ctrl 'v'; d.ctrl 'v'
    same "twice" (← box d) "ab\ncdd"
    d.lends (String.ofList (List.replicate 20001 'w')); d.ctrl 'v'
    same "too long for it" (← box d) "ab\ncdd"
    d.tells "nothing was added: a text can have at most 20000 characters"
    d.key .escape
    same "the mark" ((← d.marks).map (·.text)) ["ab\ncdd"]

/-- **The name in the chooser**: one line; a paste confirms nothing, and a path is no name. -/
def chooserClipboardCase : Test Unit := onPages 2 fun d => do
  d.onDisk fun k => k.put "/tmp/papers/c.pdf" "C".toUTF8
  d.ctrl 'o'; d.calm
  d.lends "b.pdf\n"; d.ctrl 'a'; d.ctrl 'v'; d.calm
  same "the name" (← d.chooser).name "b.pdf "
  same "nothing was opened" (← d.theDisk).log []
  d.key .backspace; d.ctrl 'a'
  same "copy" (← d.copy) "b.pdf"
  d.lends "/tmp/papers/c.pdf"; d.ctrl 'v'; d.key .enter; d.calm
  check "a path does not open the file" ((← d.theDisk).log.isEmpty)
  d.ctrl 'a'; d.lends (String.ofList (List.replicate 100000 'n')); d.ctrl 'v'
  same "a long name is cut" (← d.chooser).name.length 1000
  d.ctrl 'a'; d.lends "b.pdf"; d.ctrl 'v'; d.key .enter; d.calm
  same "a name that was pasted and confirmed" (← d.theDisk).log ["grant /tmp/b.pdf", "read /tmp/b.pdf"]

/-- The cases of this file. -/
def clipboardCases : List Case := [
  { name := "gui.text.clipboard/bars", what := "copy, cut and paste in the find bar, the go-to bar and the page field", run := barsClipboardCase },
  { name := "gui.text.clipboard/whose", needs := .worker, what := "Ctrl+C in a field and over the pages; Edit > Copy", run := whoseCopyCase },
  { name := "gui.text.clipboard/marks", what := "copy, cut and paste in notes and added texts", run := marksClipboardCase },
  { name := "gui.text.clipboard/chooser", what := "a paste into the name of the chooser", run := chooserClipboardCase }]

end LeanPdf.Shell.Gui.Test
