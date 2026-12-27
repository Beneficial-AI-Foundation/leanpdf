import LeanPdf.Shell.Gui.Update

/-!
# The window's own text and typing (task 30.18)

Phase 30, Decision D30; `SRC/DOC/viewer-gtk-differences.md` §1.13. Pure checks, run by the elaborator:

    lake -R -Kgtk=true build GuiTests

They cover: texts are cut where they have to be, in every script; what could reorder a text is not drawn; where
a paste goes; Alt and the letters of the menus. What the pictures show is checked by the cases `gui.text.…` and
`gui.keys.tab` of `viewer-gtk-test`.
-/

namespace GuiTests.GuiText

open LeanPdf.Shell LeanPdf.Shell.Gui LeanPdf.Shell.App
open Chrome (Caret Typing)

/-! ## Helpers -/

/-- Three pages are open. -/
def opened : State :=
  let facts : Worker.Protocol.DocFacts :=
    { repaired := false, encrypted := false
      pages := (List.range 3).map fun i => ⟨⟨0, 0, 612, 792⟩, 0, toString (i + 1), 0⟩
      openSettings := {}, layers := none, attachments := ⟨[], [], 0, false⟩, protection := {}, saved := []
      store := {} }
  let s := State.initial {} { grant := ⟨"/tmp/a.pdf", .cli⟩, bytes := .empty }
  (s.work.pending.map fun p => Msg.reply (.work [(p.serial, .response (.docFacts facts) 0)])).foldl
    (fun s m => (update m s).1) s

/-- The state after messages from outside. -/
def after (s : State) (ms : List Msg) : State := ms.foldl (fun s m => (update m s).1) s

/-- A press of a key. -/
def press (k : LeanGtk.LogicalKey) (m : LeanGtk.Modifiers := {}) : Msg :=
  .key { physical := 0, logical := k, down := true, modifiers := m }

/-- A press of a key with Control. -/
def ctrl (c : Char) : Msg := press (.character c) { control := true }

/-- What the commands of a turn ask the clipboard for, answered with `text`. -/
def clipboard (text : String) (cmds : List Cmd) : List Msg :=
  cmds.filterMap fun | .clipboardRead reply => some (reply text) | _ => none

/-- Ctrl+V with `text` on the clipboard. -/
def pasted (s : State) (text : String) : State :=
  let (t, cmds) := update (ctrl 'v') s
  after t (clipboard text cmds)

/-! ## Cutting -/

-- What fits is not cut; what is cut fits with its dots.
#guard ["Łódź, Việt Nam", "Εισαγωγή", "Введение", "第一章", "한국어", "العربية", "מבוא", "हिन्दी"].all fun t =>
  Look.fit (Look.width t) t == t
#guard ["Łódź, Ærøskøbing, Việt Nam", "Εισαγωγή: ἡ ἀρχὴ τῆς Ἑλλάδος", "Введение: ёлка, Їжак", "第一章 简介与說明",
    "مقدمة في اللغة العربية", "मुद्रा परिचय क्षत्रिय"].all fun t =>
  let cut := Look.fit 90 t
  cut.endsWith "…" && Look.width cut ≤ 91 && 5 < cut.length
-- A letter with its mark as a second character is as wide as the letter.
#guard Look.width "e\u0301e\u0301" == Look.width "ee"
-- What Unicode says about direction: which texts need the slower way.
#guard ["שלום", "a العربية"].all (·.any Chrome.rightToLeft) && !"Łódź Ελλάδα 日本 हिन्दी 한국".any Chrome.rightToLeft

/-! ## Paste -/

/-- The find bar is open with the text `ab`. -/
def finding : State := after opened [ctrl 'f', .overlay (.find (.edit "ab"))]

#guard finding.overlay.findText == "ab" && Chrome.typing finding == some .find
#guard (pasted finding "cd\n").overlay.findText == "abcd"
#guard (pasted (after finding [ctrl 'a']) "cd").overlay.findText == "cd"
#guard (pasted (after finding [press .home]) "cd").overlay.findText == "abcd"
#guard (pasted finding "שלום\nдва").overlay.findText == "abשלום два"
#guard (pasted (after opened [ctrl 'g']) " 2 ").chrome.gotoText == some "2"
-- Nothing comes from an empty clipboard, and a late answer does not go into another field.
#guard (pasted finding " \n").overlay.findText == "ab"
#guard
  let (t, cmds) := update (ctrl 'v') finding
  let t := after t [press .escape, ctrl 'g']
  let t := after t (clipboard "cd" cmds)
  t.chrome.gotoText == some "" && t.overlay.findText != "abcd"
-- From the pages Ctrl+V asks for nothing.
#guard (clipboard "x" (update (ctrl 'v') opened).2).isEmpty
-- The caret as far as it is known.
#guard
  let key (k : LeanGtk.LogicalKey) (m : LeanGtk.Modifiers := {}) : LeanGtk.KeyEvent :=
    { physical := 0, logical := k, down := true, modifiers := m }
  let run (ks : List LeanGtk.KeyEvent) : Caret := ks.foldl (fun c k => Chrome.caretAfter k c) .last
  let all := key (.character 'a') { control := true }
  run [] == .last && run [key .left] == .unknown && run [key .left, key .end] == .last &&
    run [all] == .all && run [all, key (.character 'x')] == .last && run [all, key .backspace] == .last &&
    run [all, key .left] == .unknown && run [key .home, key (.character 'x')] == .unknown

/-! ## Menus -/

-- Alt with a letter opens a menu from a field too, and writes nothing.
#guard
  let t := after finding [press (.character 'v') { alt := true }]
  t.chrome.popup == some (.menu 2) && t.overlay.findText == "ab"
-- In an open menu the underlined letter chooses the row, if it can be chosen now.
#guard
  let (t, cmds) := update (press (.character 'f')) (after opened [press (.character 'e') { alt := true }])
  let t := after t (cmds.filterMap fun | .after _ m => some m | _ => none)
  t.chrome.popup.isNone && t.overlay.findOpen
#guard (after opened [press (.character 'e') { alt := true }, press (.character 'q')]).chrome.popup == some (.menu 1)
-- Every row but the colours has a letter. Two rows of a menu may share one: the first gets it, as in Tk.
#guard (List.range Menu.menubar.length).all fun i =>
  let rows := (Chrome.rows opened (.menu i)).filter fun r => !r.sep && r.underline.isSome
  let letters := rows.filterMap (·.letter)
  letters.length == rows.length

end GuiTests.GuiText
