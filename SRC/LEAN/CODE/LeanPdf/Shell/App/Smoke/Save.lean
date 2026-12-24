import LeanPdf.Shell.App.Smoke.Basic

/-!
# Viewer smoke drivers: the save, reopen, edit, encrypted-save and XFDF steps (task 17.4a)

Plan.md §6 "Phase 17 — Capability theorems" (ledger Decisions 17.1 §8): the scripted smoke
steps of `SRC/TOOLS/viewer-smoke.sh`, moved out of `LeanPdf.Shell.App.Viewer` so that the shipped
`viewer` contains no test driver. Only the test executable `viewer-test`
(`SRC/LEAN/APPS/LeanPdfViewerTest.lean`, `LeanPdf.Shell.App.Smoke.Main`) imports these modules; the
dispatcher of the steps is `LeanPdf.Shell.App.Viewer.Smoke.smoke`.
-/

namespace LeanPdf.Shell.App.Viewer.Smoke

open LeanPdf.Shell
open LeanPdf.Core.Doc (Doc)
open LeanPdf.Core.Raster (Clip.Image)
open LeanPdf.Core.Raster.Geom (Pt Box rotAdd toPage toScreen)

/-- Shared helpers of the save smoke steps (task 9.5c). -/
structure SaveKit where
  /-- `R G B` of the shown page image at a page point. -/
  px : Pt → IO String
  /-- Press and release button 1 at a window position. -/
  clickAt : String × String → IO Unit
  /-- The `-state` of a menubar command's entry. -/
  menuState : Menu.Cmd → IO String
  /-- The window title starts with `* ` (unsaved marks). -/
  star : IO Bool
  /-- Size of a file (0 when missing). -/
  size : String → IO Nat
  /-- The last question asked (`::leanpdf::lastAsk`). -/
  lastAsk : IO String
  /-- The status line. -/
  status : IO String

/-- The helpers of `SaveKit`. -/
def saveKit (st : IO.Ref State) : SaveKit where
  px p := do
    let s ← st.get
    let some bx := shownBox s | return "<no page>"
    let q := toScreen s.shownZoom s.shownRot bx p
    try run [photoOf s.page, "get", toString q.x.floor, toString q.y.floor]
    catch _ => pure "<outside>"
  clickAt pos := do
    sendEvent ".c" "<ButtonPress-1>" ["-x", pos.1, "-y", pos.2]
    sendEvent ".c" "<ButtonRelease-1>" ["-x", pos.1, "-y", pos.2]
  menuState c := do
    let some (m, i) := Menu.locate c | return "?"
    run [m, "entrycget", toString i, "-state"]
  star := return (← run ["wm", "title", "."]).startsWith "* "
  size p := do
    try return (← (p : System.FilePath).metadata).byteSize.toNat catch _ => return 0
  lastAsk := run ["set", "::leanpdf::lastAsk"]
  status := run [".status", "cget", "-text"]

/-- Adds a note at page point `(x, y)` of the shown page through the context menu, with
`text` (typed in edit mode, Save, then Escape closes the editor). -/
def smokeNoteAt (st : IO.Ref State) (x y : Rat) (text : String) : IO Unit := do
  let some npos ← boxWindowPos st ⟨x, y, x, y⟩ | return
  sendEvent ".c" "<ButtonPress-3>" ["-x", npos.1, "-y", npos.2]
  discard <| run [Menu.popPath, "invoke", Menu.Cmd.addNote.label]
  discard <| run ["update", "idletasks"]
  discard <| run [".note.t", "insert", "end", text]
  discard <| run [".note.b.save", "invoke"]
  -- Task 16.4: Save shows the note in view mode; Escape there closes the editor.
  discard <| run ["::leanpdf::noteEv", "escape"]

/-- The note text of the save smoke steps (Tcl metacharacters and non-ASCII). -/
def smokeNoteText : String := "Saved note [exit 7] $HOME {x\" ü ✓"

/-- Our marks in the PDF file `path`, read back through the strict parser: (count, distinct
ids), or the error. -/
def fileMarks (path : String) : IO String := do
  try
    let bytes ← IO.FS.readBinFile path
    match LeanPdf.Api.openBytes bytes { allowRepair := false } with
    | .ok d =>
      let ms := Save.readMarks d.doc limits
      return s!"{ms.length} {(ms.map (·.id)).eraseDups.length}"
    | .error e => return s!"error {e.message}"
  catch e => return s!"error {e}"

/-- Smoke steps of the save flow (`LEANPDF_VIEWER_SMOKE_MODE=save`, tasks 9.5c, 9.r2) on a copy
of the text PDF of `smokeText` (substitute fonts off): nothing unsaved at first; a highlight on
`world` and a note at (300, 400) make the title start with `* ` and enable Save; Quit, Ctrl+W
and the window's close button (its `WM_DELETE_WINDOW` script) answered Cancel keep everything
(the unsaved-changes prompt asked each time); Ctrl+S asks before the first overwrite —
answered Cancel nothing is written, answered Overwrite the marks are written **into the opened
file** (its original bytes a prefix of the result), which is reopened (2 saved marks, title
without `*`, Save disabled), the highlight now drawn by the renderer from its appearance
stream (pixels yellow, no canvas note icon) and the note text restored (a copy of the file
goes to `first.pdf`); a second Ctrl+S has nothing to save (size unchanged); the saved
highlight can be selected; a new highlight on `safe` + Ctrl+S appends to the same file
without a question (3 marks, distinct ids, read back strictly); File → Save As… (`autoPath`)
writes `saveas.pdf` and opens it; with a new note, Ctrl+S on a read-only `saveas.pdf` is
refused (status, file unchanged), and on a `saveas.pdf` changed on disk (bytes appended
behind the viewer's back) refused with the changed-on-disk question (answered Cancel: file
unchanged, the note still unsaved); then Ctrl+W answered Don't Save closes without saving
and leaves `saveas.pdf` byte for byte as it was. Results in `save.txt`. -/
def smokeSave (st : IO.Ref State) (dir : String) : IO Unit := do
  let file (name : String) : String := ((dir : System.FilePath) / name).toString
  let k := saveKit st
  let mut out : Array String := #[]
  discard <| run ["update"]
  let .ok ix ← pageIndex st 0 | throw (IO.userError "no text index")
  let boxOf (q : String) : Option Box := do
    let (a, b) ← (ix.hits (Select.normQuery q))[0]?
    (Select.rangeBoxes ix.cells a b).head?
  let (some world, some safe) := (boxOf "world", boxOf "safe") |
    throw (IO.userError "words not found")
  let worldC : Pt := ⟨(world.llx + world.urx) / 2, (world.lly + world.ury) / 2⟩
  out := out.push s!"world-box: {num world.llx} {num world.lly} {num world.urx} {num world.ury}"
  let orig := (← st.get).path.getD ""
  let origBytes ← IO.FS.readBinFile orig
  out := out.push s!"dirty0: {(← st.get).marks.dirty} {← k.star} {← k.menuState .save} {← run ["::leanpdf::btnState", ".bar.save"]}"
  -- 1. A highlight and a note.
  let some wpos ← boxWindowPos st world | throw (IO.userError "world not shown")
  for _ in [0:2] do k.clickAt wpos
  sendEvent ".bar.highlight" "<ButtonPress-1>" ["-x", "16", "-y", "16"]
  sendEvent ".bar.highlight" "<ButtonRelease-1>" ["-x", "16", "-y", "16"]
  smokeNoteAt st 300 400 smokeNoteText
  out := out.push s!"dirty1: {(← st.get).marks.dirty} {← k.star} {← k.menuState .save} {← run ["::leanpdf::btnState", ".bar.save"]} {(← st.get).marks.marks.size}"
  -- 2. Quit, Close and the window's close button answered Cancel.
  discard <| run ["set", "::leanpdf::autoAnswer", "cancel"]
  discard <| run [".menubar.file", "invoke", Menu.Cmd.quit.label]
  discard <| run ["update"]
  out := out.push s!"quit-cancel: {← run ["winfo", "exists", "."]} {(← st.get).marks.dirty} {(← k.lastAsk).startsWith "2 mark(s) on text.pdf are not saved"}"
  discard <| run ["set", "::leanpdf::lastAsk", ""]
  sendEvent ".c" "<Control-Key-w>"
  out := out.push s!"close-cancel: {(← st.get).doc.isSome} {(← k.lastAsk).startsWith "2 mark(s)"}"
  let wmDelete ← run ["wm", "protocol", ".", "WM_DELETE_WINDOW"]
  out := out.push s!"wm-delete: {wmDelete}"
  discard <| run ["set", "::leanpdf::lastAsk", ""]
  discard <| Run.Tk.eval wmDelete
  discard <| run ["update"]
  out := out.push s!"wm-close-cancel: {← run ["winfo", "exists", "."]} {(← st.get).doc.isSome} {(← st.get).marks.dirty} {(← k.lastAsk).startsWith "2 mark(s) on text.pdf are not saved. Save them before quitting?"}"
  -- 3. Ctrl+S: the first overwrite asks; Cancel writes nothing, Overwrite writes into the
  -- opened file and reopens it.
  discard <| run ["set", "::leanpdf::lastAsk", ""]
  sendEvent ".c" "<Control-Key-s>"
  out := out.push s!"overwrite-cancel: {(← IO.FS.readBinFile orig).data == origBytes.data} {(← st.get).marks.dirty} {(← k.lastAsk).startsWith "Save 2 new or changed mark(s) into text.pdf?"} {((← k.lastAsk).splitOn "first revision").length == 2}"
  discard <| run ["set", "::leanpdf::autoAnswer", "overwrite"]
  sendEvent ".c" "<Control-Key-s>"
  let s1 ← st.get
  let bytes1 ← IO.FS.readBinFile orig
  out := out.push s!"saved-path: {s1.path == some orig} {decide (bytes1.size > origBytes.size)} {Save.isPrefix origBytes bytes1}"
  out := out.push s!"after-save: {s1.marks.marks.size} {s1.marks.saved.length} {s1.marks.dirty} {← k.star} {← k.menuState .save}"
  out := out.push s!"world-after-save: {← k.px worldC}"
  out := out.push s!"note-after-save: {(s1.marks.marks.toList.find? (·.isNote)).map (·.text) == some smokeNoteText} {← tagCount "note"}"
  out := out.push s!"status-after-save: {← k.status}"
  IO.FS.writeBinFile (file "first.pdf") bytes1
  -- 4. Nothing new: nothing written.
  let size1 ← k.size orig
  sendEvent ".c" "<Control-Key-s>"
  out := out.push s!"save-nothing: {(← k.status).startsWith "no unsaved marks"} {size1 == (← k.size orig)}"
  -- 5. The saved highlight can be selected (its edits are `smokeEdit`'s, task 9.5g).
  k.clickAt wpos
  out := out.push s!"saved-selected: {(← st.get).markSel.isSome}"
  sendKey "Escape"
  -- 6. A new highlight, saved into the same file (no question, no duplicates). Any question
  -- would get the answer `unexpected` (= Cancel) and show in lastAsk.
  let some spos ← boxWindowPos st safe | throw (IO.userError "safe not shown")
  for _ in [0:2] do k.clickAt spos
  discard <| run [".menubar.edit", "invoke", Menu.Cmd.highlight.label]
  out := out.push s!"dirty2: {(← st.get).marks.dirty} {← k.star}"
  discard <| run ["set", "::leanpdf::autoAnswer", "unexpected"]
  discard <| run ["set", "::leanpdf::lastAsk", ""]
  sendEvent ".c" "<Control-Key-s>"
  let s2 ← st.get
  out := out.push s!"second-save: {s2.path == some orig} {s2.marks.marks.size} {s2.marks.dirty} {(← k.lastAsk).isEmpty}"
  out := out.push s!"file-marks: {← fileMarks orig}"
  -- 7. Save As (no new marks: a copy).
  discard <| run ["set", "::leanpdf::autoPath", file "saveas.pdf"]
  discard <| run [".menubar.file", "invoke", Menu.Cmd.saveAs.label]
  discard <| run ["set", "::leanpdf::autoPath", ""]
  out := out.push s!"save-as: {(← st.get).path == some (file "saveas.pdf")} {(← k.size (file "saveas.pdf")) == (← k.size orig)} {(← st.get).marks.marks.size} {(← st.get).marks.dirty}"
  -- 8. A new note; Ctrl+S on a read-only file is refused.
  let sa := file "saveas.pdf"
  let saBytes ← IO.FS.readBinFile sa
  smokeNoteAt st 400 200 "discard me"
  out := out.push s!"dirty3: {(← st.get).marks.dirty} {← k.star}"
  let mode ← Run.Tk.cmd ["file", "attributes", sa, "-permissions"]
  discard <| Run.Tk.cmd ["file", "attributes", sa, "-permissions", "0444"]
  discard <| run ["set", "::leanpdf::lastAsk", ""]
  sendEvent ".c" "<Control-Key-s>"
  out := out.push s!"read-only: {(← k.status).startsWith "cannot save: saveas.pdf is read-only"} {(← IO.FS.readBinFile sa).data == saBytes.data} {(← st.get).marks.dirty} {(← k.lastAsk).isEmpty}"
  discard <| Run.Tk.cmd ["file", "attributes", sa, "-permissions", mode]
  -- 9. Changed on disk behind the viewer's back: refused, Save As… offered (Cancel).
  let tampered := saBytes ++ "% changed by another program\n".toUTF8
  IO.FS.writeBinFile sa tampered
  discard <| run ["set", "::leanpdf::autoAnswer", "cancel"]
  sendEvent ".c" "<Control-Key-s>"
  out := out.push s!"changed-on-disk: {(← k.lastAsk).startsWith "saveas.pdf was changed on disk"} {(← IO.FS.readBinFile sa).data == tampered.data} {(← st.get).marks.dirty} {(← k.status).startsWith "not saved: saveas.pdf changed on disk"}"
  IO.FS.writeBinFile sa saBytes
  -- 10. Close answered Don't Save: closed, the file untouched.
  discard <| run ["set", "::leanpdf::autoAnswer", "dontsave"]
  sendEvent ".c" "<Control-Key-w>"
  out := out.push s!"close-discard: {(← st.get).doc.isNone} {(← k.lastAsk).startsWith "1 mark(s) on saveas.pdf"} {← fileMarks sa} {(← IO.FS.readBinFile sa).data == saBytes.data}"
  IO.FS.writeFile (file "save.txt") ("\n".intercalate out.toList ++ "\n")
  discard <| run ["destroy", "."]

/-- Smoke steps of reopening a saved file (`LEANPDF_VIEWER_SMOKE_MODE=reopen`, task 9.5c) on
the `text.pdf` that `smokeSave` overwrote: its 3 marks are restored (saved, title without
`*`), the highlight pixels are yellow (renderer), the note has no canvas icon but a click on
its place opens its popup with the saved text; after a new highlight (select all) Save As onto
the opened file answered No writes nothing, Yes appends; a further note, Quit answered Cancel
keeps the window (the unsaved-changes prompt asked, `quit-ask`), and Quit answered Save saves
into the same file (no further question: this session wrote it) and quits (task 9.r2: the
save on quit is the prompt's answer, never silent). Results in `reopen.txt` (written before
the quit). -/
def smokeReopen (st : IO.Ref State) (dir : String) : IO Unit := do
  let file (name : String) : String := ((dir : System.FilePath) / name).toString
  let k := saveKit st
  let mut out : Array String := #[]
  discard <| run ["update"]
  let .ok ix ← pageIndex st 0 | throw (IO.userError "no text index")
  let some world := ((ix.hits (Select.normQuery "world"))[0]?).bind fun (a, b) =>
      (Select.rangeBoxes ix.cells a b).head? | throw (IO.userError "world not found")
  let worldC : Pt := ⟨(world.llx + world.urx) / 2, (world.lly + world.ury) / 2⟩
  let s0 ← st.get
  out := out.push s!"restored: {s0.marks.marks.size} {s0.marks.saved.length} {s0.marks.dirty} {← k.star} {(← k.status).endsWith "3 saved marks restored from the file"}"
  out := out.push s!"world-px: {← k.px worldC}"
  let note := s0.marks.marks.toList.find? (·.isNote)
  out := out.push s!"note-text: {(note.map (·.text)) == some smokeNoteText} {← tagCount "note"}"
  -- A click on the note's place (drawn by the renderer) opens its popup.
  if let some m := note then
    if let some bx := shownBox s0 then
      if let some ib := (s0.marks.screenIcons bx m.page).get? m.id then
        if let some pos ← boxWindowPos st ib then k.clickAt pos
  discard <| run ["update", "idletasks"]
  let shown ← try run [".note.t", "get", "1.0", "end - 1 chars"] catch _ => pure "<none>"
  out := out.push s!"note-popup: {← run ["winfo", "exists", ".note"]} {shown == smokeNoteText}"
  discard <| run ["destroy", ".note"]
  -- A new highlight; Save As onto the opened file: No, then Yes.
  discard <| run [".menubar.edit", "invoke", Menu.Cmd.selectAll.label]
  discard <| run [".menubar.edit", "invoke", Menu.Cmd.highlight.label]
  let path := (← st.get).path.getD ""
  let size0 ← k.size path
  out := out.push s!"dirty1: {(← st.get).marks.dirty} {← k.star}"
  discard <| run ["set", "::leanpdf::autoPath", path]
  discard <| run ["set", "::leanpdf::autoAnswer", "no"]
  discard <| run [".menubar.file", "invoke", Menu.Cmd.saveAs.label]
  out := out.push s!"overwrite-no: {size0 == (← k.size path)} {(← k.lastAsk).startsWith "Overwrite the opened file text.pdf?"} {(← st.get).marks.dirty}"
  discard <| run ["set", "::leanpdf::autoAnswer", "yes"]
  discard <| run [".menubar.file", "invoke", Menu.Cmd.saveAs.label]
  discard <| run ["set", "::leanpdf::autoPath", ""]
  out := out.push s!"overwrite-yes: {decide ((← k.size path) > size0)} {(← st.get).marks.dirty} {(← st.get).marks.marks.size} {← fileMarks path}"
  -- One more note; Quit answered Cancel keeps the window, Save saves (no further question:
  -- this session wrote the file) and quits.
  smokeNoteAt st 100 100 "before quit"
  out := out.push s!"dirty2: {(← st.get).marks.dirty} {← k.star}"
  discard <| run ["set", "::leanpdf::autoAnswer", "cancel"]
  discard <| run [".menubar.file", "invoke", Menu.Cmd.quit.label]
  discard <| run ["update"]
  out := out.push s!"quit-ask: {← run ["winfo", "exists", "."]} {(← st.get).marks.dirty} {(← k.lastAsk).startsWith "1 mark(s) on text.pdf are not saved. Save them before quitting?"}"
  IO.FS.writeFile (file "reopen.txt") ("\n".intercalate out.toList ++ "\n")
  discard <| run ["set", "::leanpdf::autoAnswer", "save"]
  discard <| run [".menubar.file", "invoke", Menu.Cmd.quit.label]

/-! ### Note icons at the end of their text (task 28.8, Decision D28 (4))

The steps run on `icons.pdf` (made by case 1j' of `SRC/TOOLS/viewer-smoke.sh`), whose lines of
18, 12 and 9 points give text boxes of 18, 12 and 9 units: icons of 14 units (the upper limit),
9.6 units (4/5 of the height) and 8 units (the lower limit). The expected places are computed
here from the page's text boxes, not with the model's `iconSide` and `endIcon`. -/

/-- Whether two page coordinates agree within the rounding of a saved file (`Marks.placeTol`). -/
private def sameNum (a b : Rat) : Bool := Marks.nearRat a b

/-- Whether two boxes agree within `Marks.placeTol`. -/
private def sameBox (a b : Box) : Bool :=
  sameNum a.llx b.llx && sameNum a.lly b.lly && sameNum a.urx b.urx && sameNum a.ury b.ury

/-- A box as `[llx lly urx ury]`, for the failure texts. -/
private def showBox (b : Box) : String := s!"[{num b.llx} {num b.lly} {num b.urx} {num b.ury}]"

/-- D28 (4) for one icon `ib` and the box `e` of the text's end: the side is 4/5 of the height,
between 8 and 14, and smaller than the height; the icon's lower-left corner is 1 unit inside the
text's upper-right corner (D29). The list of what is wrong. -/
private def endFaults (e ib : Box) : List String :=
  let h := e.ury - e.lly
  let side := max 8 (min 14 (h * 4 / 5))
  (if sameNum (ib.urx - ib.llx) side && sameNum (ib.ury - ib.lly) side then []
    else [s!"side {num (ib.urx - ib.llx)} x {num (ib.ury - ib.lly)}, not {num side}"]) ++
  (if ib.ury - ib.lly < h then [] else [s!"not smaller than the text ({num h})"]) ++
  (if sameNum ib.llx (e.urx - 1) then [] else [s!"{num (ib.llx - e.urx)} units from the text"]) ++
  (if sameNum ib.lly (e.ury - 1) then [] else [s!"{num (ib.lly - e.ury)} units above the text"])

/-- The boxes of the shown page's text from the first hit of `a` to the first hit of `b`. -/
private def textBoxes (ix : Select.PageIndex) (a b : String) : List Box :=
  match (ix.hits (Select.normQuery a))[0]?, (ix.hits (Select.normQuery b))[0]? with
  | some (i, _), some (_, j) => Select.rangeBoxes ix.cells i j
  | _, _ => []

/-- Clicks page point `p` of the shown page (scrolled into view; 2 s of event time after the
previous click, `clock`) and tells whether that selected note `id` and opened its popup with
the text `txt`; closes the popup. -/
private def clickOpens (st : IO.Ref State) (clock : IO.Ref Nat) (p : Pt) (id : Nat)
    (txt : String) : IO Bool := do
  let b : Box := ⟨p.x, p.y, p.x, p.y⟩
  st.modify ({ · with markSel := none })
  unless ← showPageBox st b do return false
  let some pos ← boxWindowPos st b | return false
  clock.modify (· + 2000)
  let t := toString (← clock.get)
  sendEvent ".c" "<ButtonPress-1>" ["-x", pos.1, "-y", pos.2, "-time", t]
  sendEvent ".c" "<ButtonRelease-1>" ["-x", pos.1, "-y", pos.2, "-time", t]
  discard <| run ["update"]
  let body ← try run [".note.t", "get", "1.0", "end - 1 chars"] catch _ => pure "<none>"
  let selected := (← st.get).markSel
  discard <| run ["::leanpdf::noteEv", "escape"]
  discard <| run ["destroy", ".note"]
  discard <| run ["update"]
  return selected == some id && body == txt

/-- Whether the page image (the renderer) shows a yellow note icon in the box `b` and nowhere
around it: at least a third of a 12 × 12 grid inside is the note's fill, and no point 2 units
outside the edges is. -/
private def iconPainted (k : SaveKit) (b : Box) : IO Bool := do
  let yellow (p : Pt) : IO Bool := do
    match ((← k.px p).splitOn " ").filterMap String.toNat? with
    | [r, g, b] => return r > 200 && g > 200 && b < 200
    | _ => return false
  let mut inside := 0
  let mut outside := 0
  for i in [0:12] do
    let x := b.llx + (b.urx - b.llx) * (2 * i + 1) / 24
    let y := b.lly + (b.ury - b.lly) * (2 * i + 1) / 24
    for j in [0:12] do
      if ← yellow ⟨x, b.lly + (b.ury - b.lly) * (2 * j + 1) / 24⟩ then inside := inside + 1
    for p in [(⟨x, b.lly - 2⟩ : Pt), ⟨x, b.ury + 2⟩, ⟨b.llx - 2, y⟩, ⟨b.urx + 2, y⟩] do
      if ← yellow p then outside := outside + 1
  return decide (inside ≥ 48) && outside == 0

/-- **Note icons at the end of their text** (task 28.8, exit item 4 of Phase 28): highlights with
a comment (whose icons the viewer draws, saved or not) on `icons.pdf`, looked at in 100 % and
125 %, before Save As and after reopening the saved file. One line per property, `ok` or what
is wrong in which view:
* `icon-end`: the place and the side of the icons on 18, 12 and 9 point text (`endFaults`);
* `icon-lines`: an anchor of three lines has its icon at the end of the last one;
* `icon-pair`: of two notes that end at the same place the first has the default place and the
  second the free place right of it; no two icons of the page overlap, each is inside the page;
* `icon-items`: the Tk items of each icon lie at its box (3 pixels of tolerance), the dashed
  lines around the notes' texts are all below the icons, and there is no leader line;
* `icon-click`: a click on each icon opens its own note;
* `icon-reopened`: the saved file is open, with every mark saved and no icon dragged. -/
private def noteIcons (st : IO.Ref State) (clock : IO.Ref Nat) (file : String → String) :
    IO (Array String) := do
  openPath st (file "icons.pdf")
  let .ok ix ← pageIndex st 0 | return #["icon-end: no text index"]
  -- The notes: text, first and last word of the anchor.
  let specs := [("Large", "hello", "hello"), ("Small", "print", "print"),
    ("Tiny", "tiny", "words"), ("Lines", "starts", "ends"), ("Pair one", "three", "three"),
    ("Pair two", "after", "three")]
  let mut store := (← st.get).marks
  let mut notes : List (String × Nat × List Box) := []
  for (txt, a, b) in specs do
    let qs := textBoxes ix a b
    if qs.isEmpty then return #[s!"icon-end: no text {a} ... {b}"]
    let (s, _) := store.add 0 .yellow (.highlight qs)
    let (s, id) := s.addNote 0 .yellow txt (.quads qs none)
    store := s
    notes := notes ++ [(txt, id, qs)]
  let marks := store
  st.modify ({ · with marks })
  marksChanged st
  repaint st
  let names := ["icon-end", "icon-lines", "icon-pair", "icon-items", "icon-click"]
  let faults ← IO.mkRef ([] : List (String × String))
  let bad (name what : String) : IO Unit := faults.modify (· ++ [(name, what)])
  let look (view : String) (pct : Nat) : IO Unit := do
    let view := s!"{view} {pct} %"
    discard <| run [".zoommenu", "invoke", s!"{pct}%"]
    st.modify ({ · with markSel := none })
    settle st
    let s ← st.get
    let some pb := shownBox s | for n in names do bad n s!"{view}: no page"
    let z := View.zoomPct s.shownZoom s.scaling
    if z > pct + 1 || pct > z + 1 then for n in names do bad n s!"{view}: zoom {z}"
    let icons := s.marks.screenIcons pb 0
    let placed := notes.filterMap fun (txt, id, qs) => do
      return (txt, id, qs, ← qs.getLast?, ← icons.get? id)
    if placed.length != notes.length then
      for n in names do bad n s!"{view}: {placed.length} icons for {notes.length} notes"
    for (txt, _, qs, e, ib) in placed do
      if txt == "Lines" then
        for f in endFaults e ib do bad "icon-lines" s!"{view}: {f}"
        unless qs.length == 3 && qs.head?.any (ib.ury < ·.lly) do
          bad "icon-lines" s!"{view}: {showBox ib} is not below the first of {qs.length} lines"
      else if txt != "Pair two" then
        for f in endFaults e ib do
          bad (if txt == "Pair one" then "icon-pair" else "icon-end") s!"{view}: {txt}: {f}"
    let boxOf (txt : String) : Option Box :=
      (placed.find? (·.1 == txt)).map fun (_, _, _, _, ib) => ib
    if let (some p, some q) := (boxOf "Pair one", boxOf "Pair two") then
      unless sameBox q ⟨p.urx, p.lly, p.urx + (p.urx - p.llx), p.ury⟩ do
        bad "icon-pair" s!"{view}: {showBox q} is not right of {showBox p}"
    for (txt, id, _, _, ib) in placed do
      unless pb.llx ≤ ib.llx && pb.lly ≤ ib.lly && ib.urx ≤ pb.urx && ib.ury ≤ pb.ury do
        bad "icon-pair" s!"{view}: {txt} {showBox ib} leaves the page"
      for (txt', id', _, _, ib') in placed do
        if id < id' && Marks.Box.overlaps ib ib' Marks.placeTol then
          bad "icon-pair" s!"{view}: {txt} overlaps {txt'}"
      -- The Tk items of the icon, without the dashed anchor of the same mark.
      let (x0, y0, x1, y1) := canvasRect s pb ib
      let items ← run [".c", "bbox", s!"m{id}&&note"]
      let ok := match (items.splitOn " ").filterMap String.toInt? with
        | [a, b, c, d] => (a - x0.floor).natAbs ≤ 3 && (b - y0.floor).natAbs ≤ 3 &&
            (c - x1.ceil).natAbs ≤ 3 && (d - y1.ceil).natAbs ≤ 3
        | _ => false
      unless ok do
        bad "icon-items" s!"{view}: {txt}: items [{items}], box {num x0} {num y0} {num x1} {num y1}"
    -- (`find` lists the items from the lowest to the topmost)
    let itemsOf (tag : String) : IO (List String) :=
      return ((← run [".c", "find", "withtag", tag]).splitOn " ").filter (!·.isEmpty)
    let iconItems ← itemsOf "note"
    unless ((← itemsOf "mark").dropWhile (!iconItems.contains ·)).all iconItems.contains do
      bad "icon-items" s!"{view}: the dashed lines of a note cross an icon"
    unless (← tagCount "leader") == 0 do bad "icon-items" s!"{view}: a leader line"
    for (txt, id, _, _, ib) in placed do
      unless ← clickOpens st clock ⟨(ib.llx + ib.urx) / 2, (ib.lly + ib.ury) / 2⟩ id txt do
        bad "icon-click" s!"{view}: {txt} did not open"
  look "unsaved" 100
  look "unsaved" 125
  let target := file "icons-saved.pdf"
  withAutoPath target do discard <| run [".menubar.file", "invoke", Menu.Cmd.saveAs.label]
  openPath st target
  let s ← st.get
  let reopened := s.path == some target && !s.marks.dirty &&
    notes.all fun (txt, id, _) => s.marks.isSaved id &&
      (s.marks.find? id).any fun m => m.text == txt && !m.iconMoved && s.marks.isComment m
  look "reopened" 100
  look "reopened" 125
  let all ← faults.get
  let line (n : String) : String :=
    let fs := (all.filter (·.1 == n)).map (·.2)
    s!"{n}: {if fs.isEmpty then "ok" else "; ".intercalate fs}"
  return (names.map line).toArray.push s!"icon-reopened: {if reopened then "ok" else "not as saved"}"

/-- **Note icons of earlier files** (task 28.8, exit item 4 of Phase 28): a note on the word
`print` (12 units high) of `icons.pdf`, saved with the icon of a build before D26 (20 units,
right of the text), at D26's margin place (14 units, the right edge 4 units inside the page)
and dragged to (400, 500) (14 units). Two lines per file, `ok` or what is wrong:
* `icon-KIND-open`: on opening, the icon is the saved rectangle: in the layout, painted there by
  the renderer (no canvas icon), hit near two opposite corners; only the third is dragged;
* `icon-KIND-saved`: after another mark, Save As and a reopen, the first two are at the end of
  their text and not dragged; the third has its corner, its own side and its leader line. -/
private def earlyIcons (st : IO.Ref State) (clock : IO.Ref Nat) (file : String → String) :
    IO (Array String) := do
  let k := saveKit st
  openPath st (file "icons.pdf")
  let .ok ix ← pageIndex st 0 | return #["icon-early: no text index"]
  let s ← st.get
  let (some doc, some pb) := (← smokeDoc st, shownBox s) | return #["icon-early: no page"]
  let some q := (textBoxes ix "print" "print").head? | return #["icon-early: no text"]
  let id := 100
  let mut out := #[]
  let kinds : List (String × Box × Bool) :=
    [("before-d26", ⟨q.urx, q.ury - 20, q.urx + 20, q.ury⟩, false),
     ("margin", ⟨pb.urx - 18, q.ury - 14, pb.urx - 4, q.ury⟩, false),
     ("dragged", ⟨400, 486, 414, 500⟩, true)]
  for (kind, old, dragged) in kinds do
    -- What is wrong with the shown icon, wanted at `want` (`fault`: the place itself).
    let look (want : Box) (fault : Option Box → List String) : IO (List String) := do
      settle st
      let s ← st.get
      let ib := (s.marks.screenIcons pb 0).get? id
      let mut fs := fault ib
      unless (s.marks.find? id).map (·.iconMoved) == some dragged do
        fs := fs ++ [s!"dragged is not {dragged}"]
      unless (← tagCount "leader") == (if dragged then 1 else 0) do fs := fs ++ ["leader lines"]
      unless (← tagCount s!"m{id}&&note") == 0 do fs := fs ++ ["a canvas icon"]
      unless ← iconPainted k want do fs := fs ++ [s!"not painted at {showBox want}"]
      for p in [(⟨want.llx + 1, want.ury - 1⟩ : Pt), ⟨want.urx - 1, want.lly + 1⟩] do
        unless ← clickOpens st clock p id kind do
          fs := fs ++ [s!"no note at {num p.x} {num p.y}"]
      return fs
    let line (what : String) (fs : List String) : String :=
      s!"icon-{kind}-{what}: {if fs.isEmpty then "ok" else "; ".intercalate fs}"
    let some mark := Save.toCore ((∅ : Marks.Icons).insert id old) "D:20261218000000Z"
      ⟨id, 0, .yellow, .note kind (.quads [q] none)⟩ | return out.push s!"icon-{kind}-open: no mark"
    let .ok bytes := LeanPdf.Core.Write.Annots.writeMarks limits doc [mark]
      | return out.push s!"icon-{kind}-open: not written"
    IO.FS.writeBinFile (file s!"icons-{kind}.pdf") bytes
    openPath st (file s!"icons-{kind}.pdf")
    let place (want : Box) (ib : Option Box) : List String :=
      if ib.any (sameBox want) then [] else [s!"at {(ib.map showBox).getD "no place"}"]
    out := out.push (line "open" (← look old (place old)))
    let (marks, _) := (← st.get).marks.add 0 .green (.highlight (textBoxes ix "tiny" "words"))
    st.modify ({ · with marks })
    marksChanged st
    let target := file s!"icons-{kind}-saved.pdf"
    withAutoPath target do discard <| run [".menubar.file", "invoke", Menu.Cmd.saveAs.label]
    openPath st target
    let s ← st.get
    let some r := s.marks.savedRects.get? id
      | out := out.push s!"icon-{kind}-saved: no saved icon"; continue
    let side := (q.ury - q.lly) * 4 / 5
    let faults (ib : Option Box) : List String :=
      (if s.path == some target && !s.marks.dirty then [] else ["not saved"]) ++ place r ib ++
      (if dragged then place ⟨old.llx, old.ury - side, old.llx + side, old.ury⟩ ib
       else endFaults q r)
    out := out.push (line "saved" (← look r faults))
  return out

/-- Smoke steps of editing saved marks (`LEANPDF_VIEWER_SMOKE_MODE=edit`, task 9.5g) on the
`text-annotated.pdf` left by `smokeReopen` (5 saved marks: highlights on `world`, `safe` and
the whole page, two notes). A click on `world` selects the whole-page highlight (the newest),
Delete removes it; a click on `world` then selects its highlight, which is recoloured green
(the pages are rendered from the preview at once: the pixels turn green) and gets a comment
(the edit bubble's Comment); the `safe` highlight is deleted (white again); the first note's
text is edited. Ctrl+S (the opened file: answered Overwrite) writes one update and reopens: 4 marks,
nothing unsaved, the comment restored with its id and the highlight's colour, the note text
and the colours as edited, each id once in the file. Then a second round on top: the world
highlight back to blue and its comment deleted, Ctrl+S, reopened: 3 marks. Then, on
`icons.pdf`, the place of note icons (`noteIcons`, `earlyIcons`, task 28.8). Results in
`edit.txt` (world/safe boxes for the external `mutool` check). -/
def smokeEdit (st : IO.Ref State) (dir : String) : IO Unit := do
  let file (name : String) : String := ((dir : System.FilePath) / name).toString
  let k := saveKit st
  let mut out : Array String := #[]
  discard <| run ["update"]
  let .ok ix ← pageIndex st 0 | throw (IO.userError "no text index")
  let boxOf (q : String) : Option Box := do
    let (a, b) ← (ix.hits (Select.normQuery q))[0]?
    (Select.rangeBoxes ix.cells a b).head?
  let (some world, some safe) := (boxOf "world", boxOf "safe") |
    throw (IO.userError "words not found")
  let ctr (b : Box) : Pt := ⟨(b.llx + b.urx) / 2, (b.lly + b.ury) / 2⟩
  -- Tinted (coloured) pixels among 7 × 3 points inside a box: 0 without a highlight.
  let tinted (b : Box) : IO Nat := do
    let mut n := 0
    for i in [1:8] do
      for j in [1:4] do
        let q : Pt := ⟨b.llx + (b.urx - b.llx) * i / 8, b.lly + (b.ury - b.lly) * j / 4⟩
        let cs := ((← k.px q).splitOn " ").filterMap String.toNat?
        if cs.length == 3 && (cs.foldl max 0) - (cs.foldl min 255) > 40 then n := n + 1
    return n
  out := out.push s!"world-box: {num world.llx} {num world.lly} {num world.urx} {num world.ury}"
  out := out.push s!"safe-box: {num safe.llx} {num safe.lly} {num safe.urx} {num safe.ury}"
  let path := (← st.get).path.getD ""
  let s0 ← st.get
  out := out.push s!"restored: {s0.marks.marks.size} {s0.marks.dirty} {← k.star}"
  let some wpos ← boxWindowPos st world | throw (IO.userError "world not shown")
  let some spos ← boxWindowPos st safe | throw (IO.userError "safe not shown")
  -- 1. The whole-page highlight (newest, on top) is deleted.
  k.clickAt wpos
  let selAll := (← st.get).markSel
  sendKey "Delete"
  out := out.push s!"del-all: {(← st.get).marks.marks.size} {(← st.get).marks.dirty} {← k.star} {(← st.get).view.isSome} {(selAll.bind (← st.get).marks.find?).isNone}"
  -- 2. The world highlight: recoloured green, then a comment.
  discard <| run ["after", "600"]
  k.clickAt wpos
  let wid := (← st.get).markSel.getD 0
  discard <| run [".menubar.edit.hl", "invoke", Marks.Color.green.label]
  out := out.push s!"recolour: {((← st.get).marks.find? wid).map (·.color.name)} {← k.px (ctr world)}"
  -- Task 29.9: while the preview is shown (by its own worker) the document's worker, the same one,
  -- answers for text and links.
  let spawns (ses : Option Worker.ClientApp.Session) : IO Nat := do
    let some ses := ses | return 0
    return (← ses.state.get).spawns
  let sv ← st.get
  let mainBefore ← spawns sv.worker
  st.modify fun s => { s with texts := s.texts.map fun _ => none, links := s.links.map fun _ => none }
  let ixv ← pageIndex st 0
  discard <| linksOf st 0
  let sv' ← st.get
  out := out.push s!"preview-text: {sv.view.isSome} \
    {match ixv with | .ok i => decide (i.cells.size == ix.cells.size) | .error _ => false} \
    {sv'.workerTexts - sv.workerTexts} {sv'.workerLinks - sv.workerLinks} \
    {decide ((← spawns sv'.worker) == mainBefore)} {decide ((← spawns sv'.previewWorker) > 0)}"
  addNote st none
  discard <| run ["update", "idletasks"]
  discard <| run [".note.t", "insert", "end", "Comment ✓ [x]"]
  discard <| run [".note.b.save", "invoke"]
  discard <| run ["destroy", ".note"]
  let cid := ((← st.get).marks.find? wid).bind (← st.get).marks.commentOf |>.map (·.id)
  out := out.push s!"comment: {cid.isSome} {← tagCount "note"}"
  -- 3. The safe highlight is deleted.
  discard <| run ["after", "600"]
  k.clickAt spos
  let sid := (← st.get).markSel
  sendKey "Delete"
  out := out.push s!"del-safe: {sid.isSome} {decide ((← tinted safe) = 0)}"
  -- 4. The first note's text is edited.
  let sN ← st.get
  let note := sN.marks.marks.toList.find? fun m => m.isNote && !sN.marks.isComment m
  if let some n := note then noteSave st (toString n.id) "Edited note"
  let s1 ← st.get
  out := out.push s!"pending: {s1.marks.pending} {s1.marks.dirty} {← k.star}"
  -- 5. Save into the opened file (Overwrite), reopened.
  discard <| run ["set", "::leanpdf::autoAnswer", "overwrite"]
  sendEvent ".c" "<Control-Key-s>"
  let s2 ← st.get
  let m2 := s2.marks.marks.toList
  out := out.push s!"saved: {s2.path == some path} {m2.length} {s2.marks.dirty} {← k.star} {s2.view.isNone}"
  out := out.push s!"after-world: {((s2.marks.find? wid).map (·.color.name))} {← k.px (ctr world)}"
  out := out.push s!"after-safe: {(sid.bind s2.marks.find?).isNone} {decide ((← tinted safe) = 0)}"
  out := out.push s!"after-comment: {(cid.bind s2.marks.find?).map (·.text) == some "Comment ✓ [x]"} {((s2.marks.find? wid).bind s2.marks.commentOf).map (·.id) == cid} {decide ((← tagCount "note") > 0)}"
  out := out.push s!"after-note: {(note.bind fun n => s2.marks.find? n.id).map (·.text) == some "Edited note"}"
  out := out.push s!"file-marks1: {← fileMarks path}"
  IO.FS.writeBinFile (file "edit1.pdf") (← IO.FS.readBinFile path)
  -- 6. A third revision: back to blue, the comment deleted.
  discard <| run ["after", "600"]
  k.clickAt wpos
  discard <| run [".menubar.edit.hl", "invoke", Marks.Color.blue.label]
  if let some c := cid then deleteMark st c
  sendEvent ".c" "<Control-Key-s>"
  let s3 ← st.get
  out := out.push s!"third: {s3.marks.marks.size} {s3.marks.dirty} {((s3.marks.find? wid).map (·.color.name))} {(cid.bind s3.marks.find?).isNone} {← k.px (ctr world)}"
  out := out.push s!"file-marks2: {← fileMarks path}"
  -- 7. Note icons at the end of their text, and those of earlier files (task 28.8).
  let clock ← IO.mkRef ((← IO.monoMsNow) % 1000000000)
  for steps in [noteIcons, earlyIcons] do
    out := out ++ (← try steps st clock file catch e => pure #[s!"icon-error: {e}"])
  IO.FS.writeFile (file "edit.txt") ("\n".intercalate out.toList ++ "\n")
  discard <| run ["destroy", "."]

/-- Smoke step of saving an encrypted document (`LEANPDF_VIEWER_SMOKE_MODE=encrypted`, task
9.5c): a note at (100, 100), then Ctrl+S (answered Overwrite, should it ask). Until task 9.5f
the writer refuses encrypted files before any question (task 9.r2): the status line shows its
error, nothing is written and the mark stays unsaved; afterwards the opened file is written and
the mark saved. Either way the viewer keeps running. Results in `encrypted.txt`. -/
def smokeEncrypted (st : IO.Ref State) (dir : String) : IO Unit := do
  let file (name : String) : String := ((dir : System.FilePath) / name).toString
  let k := saveKit st
  discard <| run ["update"]
  let orig := (← st.get).path.getD ""
  let target := orig
  let size0 ← k.size orig
  smokeNoteAt st 100 100 "encrypted"
  let before := (← st.get).marks.dirty
  discard <| run ["set", "::leanpdf::autoAnswer", "overwrite"]
  discard <| run ["set", "::leanpdf::lastAsk", ""]
  sendEvent ".c" "<Control-Key-s>"
  let s ← st.get
  let written := (← k.size orig) != size0
  let status ← k.status
  let outcome :=
    if !written && s.marks.dirty && status.startsWith "cannot save to" then "refused"
    else if written && !s.marks.dirty && s.path == some target then "saved"
    else "inconsistent"
  IO.FS.writeFile (file "encrypted.txt")
    s!"dirty-before: {before}\noutcome: {outcome}\nalive: {← run ["winfo", "exists", "."]}\nasked: {!(← k.lastAsk).isEmpty}\nstatus: {status}\n"
  discard <| run ["destroy", "."]

/-- Smoke steps of XFDF import/export (`LEANPDF_VIEWER_SMOKE_MODE=xfdf`, task 9.11) on a copy
of the text PDF of `smokeText` (substitute fonts off, page 1 white): a yellow highlight on
`world` with a comment (the edit bubble's Comment) and a note at (300, 400) with
`smokeNoteText`; File → Export annotations… (`autoPath`) writes `marks.xfdf` (the comment as
`<contents>` inside the `<highlight>`); every mark is deleted (the `world` pixels white
again); `importXfdf` of `marks.xfdf` brings the three marks back (pixels yellow, the comment
still the highlight's, the note text equal, all unsaved) and the status line counts them;
importing it again adds nothing; the hostile samples copied into `DIR` (`billion-laughs.xfdf`,
`xxe.xfdf`, `undeclared-entity.xfdf`), a missing file and a non-XFDF file each show an error
and change nothing; Acrobat's sample imports 3 marks and skips 2. Results in `xfdf.txt`. -/
def smokeXfdf (st : IO.Ref State) (dir : String) : IO Unit := do
  let file (name : String) : String := ((dir : System.FilePath) / name).toString
  let k := saveKit st
  let mut out : Array String := #[]
  discard <| run ["update"]
  let .ok ix ← pageIndex st 0 | throw (IO.userError "no text index")
  let some world := ((ix.hits (Select.normQuery "world"))[0]?).bind fun (a, b) =>
      (Select.rangeBoxes ix.cells a b).head? | throw (IO.userError "world not found")
  let worldC : Pt := ⟨(world.llx + world.urx) / 2, (world.lly + world.ury) / 2⟩
  let some wpos ← boxWindowPos st world | throw (IO.userError "world not shown")
  -- A summary of the store: marks, notes, the world highlight's comment text, the plain
  -- note's text equal to `smokeNoteText`, unsaved.
  let summary : IO String := do
    let s ← st.get
    let ms := s.marks.marks.toList
    let hl := ms.find? (!·.isNote)
    let comment := (hl.bind s.marks.commentOf).map (·.text)
    let note := ms.find? fun m => m.isNote && !s.marks.isComment m
    let okC := comment == some "Comment ✓ <&>"
    let okN := (note.map (·.text)) == some smokeNoteText
    return s!"{ms.length} {(ms.filter (·.isNote)).length} {okC} {okN} {s.marks.dirty}"
  -- 1. Highlight, comment, note.
  for _ in [0:2] do k.clickAt wpos
  discard <| run [".menubar.edit", "invoke", Menu.Cmd.highlight.label]
  sendKey "Escape"
  discard <| run ["after", "600"]
  k.clickAt wpos
  addNote st none
  discard <| run ["update", "idletasks"]
  discard <| run [".note.t", "insert", "end", "Comment ✓ <&>"]
  discard <| run [".note.b.save", "invoke"]
  discard <| run ["destroy", ".note"]
  sendKey "Escape"
  smokeNoteAt st 300 400 smokeNoteText
  discard <| run ["destroy", ".note"]
  out := out.push s!"marks: {← summary}"
  out := out.push s!"world-px: {← k.px worldC}"
  -- 2. Export through the File menu (the dialog answered by `autoPath`).
  out := out.push s!"menu-states: {← k.menuState .importXfdf} {← k.menuState .exportXfdf}"
  discard <| run ["set", "::leanpdf::autoPath", file "marks.xfdf"]
  discard <| run [".menubar.file", "invoke", Menu.Cmd.exportXfdf.label]
  discard <| run ["set", "::leanpdf::autoPath", ""]
  out := out.push s!"export-status: {← k.status}"
  out := out.push s!"export-default: {baseName (xfdfTarget ((← st.get).path.getD ""))}"
  -- 3. Every mark removed.
  for m in (← st.get).marks.marks.toList do deleteMark st m.id
  out := out.push s!"removed: {(← st.get).marks.marks.size} {← k.px worldC}"
  -- 4. Import: the marks are back.
  importPath st (file "marks.xfdf")
  out := out.push s!"import-status: {← k.status}"
  out := out.push s!"imported: {← summary}"
  out := out.push s!"imported-px: {← k.px worldC} {← k.star}"
  -- 5. Again: nothing new.
  importPath st (file "marks.xfdf")
  out := out.push s!"reimport-status: {← k.status}"
  out := out.push s!"reimported: {← summary}"
  -- 6. Hostile and broken files: an error, nothing changed.
  for name in ["billion-laughs.xfdf", "xxe.xfdf", "undeclared-entity.xfdf", "missing.xfdf",
      "not-xfdf.xfdf"] do
    let before ← summary
    importPath st (file name)
    let refused := (← k.status).startsWith s!"cannot import {name}: "
    let same := before == (← summary)
    out := out.push s!"hostile {name}: {refused} {same} {← run ["winfo", "exists", "."]}"
    out := out.push s!"hostile-status {name}: {← k.status}"
  -- 7. Another tool's export (Acrobat style): 3 marks, 2 skipped.
  importPath st (file "acrobat.xfdf")
  out := out.push s!"acrobat-status: {← k.status}"
  out := out.push s!"acrobat: {(← st.get).marks.marks.size}"
  IO.FS.writeFile (file "xfdf.txt") ("\n".intercalate out.toList ++ "\n")
  discard <| run ["destroy", "."]

/-- The name of the copy the files-touched smoke saves: Tcl metacharacters and words the
monitor refuses as Tcl commands, so the panel shows such a path without a refusal. -/
def smokeFilesCopy : String := "open file [exec] $x.pdf"

/-- Smoke steps of the files-touched panel (`LEANPDF_VIEWER_SMOKE_MODE=files`, task 17.8) on a
PDF named on the command line, substitute fonts on: Help → Files touched… opens `.files`, whose
summary and rows are written (`sum1`, `row1`); Close hides it; File → Save As… (`autoPath`)
writes the copy `smokeFilesCopy`, which the viewer then opens; reopening the panel shows the
log as it is then (`sum2`, `row2`). The rows shown equal `Menu.panelRows` of the monitor's log
(`Op.filesTouched`), and reading the log does not change it. Results in `files.txt`. -/
def smokeFiles (st : IO.Ref State) (dir : String) : IO Unit := do
  let file (name : String) : String := ((dir : System.FilePath) / name).toString
  let mut out : Array String := #[]
  discard <| run ["update"]
  let rows : IO (List String) := do
    let n := (← run [".files.l", "size"]).toNat?.getD 0
    (List.range n).mapM fun i => run [".files.l", "get", toString i]
  let open_ : IO Unit := do
    discard <| run [".menubar.help", "invoke", Menu.filesEntry.1]
    discard <| run ["update", "idletasks"]
  out := out.push s!"opened: {(← st.get).path.getD ""}"
  -- 1. The panel after the start: the startup fonts and the opened file.
  open_
  out := out.push s!"state1: {← run ["wm", "state", ".files"]}"
  out := out.push s!"sum1: {← run [".files.sum", "cget", "-text"]}"
  for r in ← rows do out := out.push s!"row1: {r}"
  -- 2. Close hides it; Save As writes the copy (and opens it).
  discard <| run [".files.b.close", "invoke"]
  out := out.push s!"closed: {← run ["wm", "state", ".files"]}"
  let copy := file smokeFilesCopy
  withAutoPath copy do
    discard <| run [".menubar.file", "invoke", Menu.Cmd.saveAs.label]
  out := out.push s!"copy: {copy}"
  out := out.push s!"save-as: {(← st.get).path == some copy} {← (copy : System.FilePath).pathExists}"
  -- 3. Reopened: the log as it is now.
  open_
  out := out.push s!"state2: {← run ["wm", "state", ".files"]}"
  out := out.push s!"sum2: {← run [".files.sum", "cget", "-text"]}"
  let shown ← rows
  for r in shown do out := out.push s!"row2: {r}"
  -- 4. The rows are the monitor's log, and reading it changed nothing.
  let log ← inViewer (Effect.App.perform .filesTouched)
  out := out.push s!"rows-eq-log: {shown == Menu.panelRows log} {shown.length} {log.length}"
  out := out.push s!"log-unchanged: {(← inViewer (Effect.App.perform .filesTouched)) == log}"
  out := out.push s!"refusals: {← refusals}"
  IO.FS.writeFile (file "files.txt") ("\n".intercalate out.toList ++ "\n")
  discard <| run ["destroy", "."]

end LeanPdf.Shell.App.Viewer.Smoke
