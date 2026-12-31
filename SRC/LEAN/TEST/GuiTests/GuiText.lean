import LeanPdf.Shell.Gui.Update

/-!
# The window's own text and typing (task 30.18)

Phase 30, Decision D30; `SRC/DOC/viewer-gtk-differences.md` §1.13. Pure checks, run by the elaborator:

    lake build GuiTests

They cover: texts are cut where they have to be, in every script; what could reorder a text is not drawn; whose
the keys of the clipboard are; Alt and the letters of the menus. What the pictures show is checked by the cases `gui.text.…` and
`gui.keys.tab` of `viewer-gtk-test`.
-/

namespace GuiTests.GuiText

open LeanPdf.Shell LeanPdf.Shell.Gui LeanPdf.Shell.App
open Chrome (Typing kept cutNote mostTyped)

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

/-! ## The clipboard in the fields

lean-gtk's fields copy, cut and paste; what comes of it is in the cases `gui.text.clipboard/…`. -/

/-- The find bar is open with the text `ab`. -/
def finding : State := after opened [ctrl 'f', .overlay (.find (.edit "ab"))]

#guard finding.overlay.findText == "ab" && Chrome.typing finding == some .find
-- The program hears of the keys too, and must do nothing: else a paste would come twice, and a copy from the pages
-- would take the place of the one from the field.
#guard ['c', 'x', 'v'].all fun c =>
  let (t, cmds) := update (ctrl c) finding
  cmds.isEmpty && t.overlay.findText == "ab" && t.chrome.status == finding.chrome.status
-- From the pages Ctrl+V asks for nothing.
#guard (update (ctrl 'v') opened).2.isEmpty
-- What a field keeps of a long text, and of one with control characters.
#guard
  let long := String.ofList (List.replicate 5000 'w')
  let find := after finding [.overlay (.find (.edit long))]
  let goto' := after opened [ctrl 'g', .chrome (.goto (.edit long))]
  let page := after opened [.chrome (.page (.edit long))]
  find.overlay.findText.length == mostTyped && goto'.chrome.gotoText.map (·.length) == some mostTyped &&
    page.chrome.field.map (·.length) == some mostTyped &&
    [goto', page].all (·.chrome.status == "only the first 1000 characters are kept")
#guard kept "a\tb" == "a b" && (cutNote (String.ofList (List.replicate 1000 'é'))).isNone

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
