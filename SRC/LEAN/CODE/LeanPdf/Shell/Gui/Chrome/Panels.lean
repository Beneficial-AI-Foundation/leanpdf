import LeanPdf.Shell.Gui.Chrome.Bars

/-!
# About, a warning, and the files touched (tasks 30.13, 30.17c)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; Plan.md §6 Phase 17 (the files panel). Pure.

**From the log to the panel**: `Op.filesTouched` gives the monitor's log (`Exec/Log.lean`), the message
`Chrome.Msg.files` puts it into `Part.files` unchanged, and `fileLines` makes the text of the panel:
`Menu.panelRows` of the log, one row per entry in order, each cut into lines of the panel's width. A row
is cut, not shortened: its lines together are the row (`cutRow_join`).
-/

namespace LeanPdf.Shell.Gui.Chrome

open LeanPdf.Shell.App
open LeanGtk (Group DisplayList)
open Look

/-- A panel of this size in the middle of the window, on a shade that keeps the pointer from what is
below. -/
def card (s : State) (w h : Int) (content : Box → LeanGtk.View Gui.Msg) : LeanGtk.View Gui.Msg :=
  let (width, height) := inner s
  let whole : Box := ⟨0, 0, width, height⟩
  let b : Box := ⟨max 0 ((width - w) / 2), max 0 ((height - h) / 2), min w width, min h height⟩
  area whole do
    .emit {
      kind := .custom "Shade", key := some (LeanGtk.Storable.encode s.canvas.clicks)
      props := {
        minimum := ⟨len width, len height⟩
        draw := some fun frame _ _ =>
          filled ⟨.ofPx frame.x0, .ofPx frame.y0, .ofPx frame.x1, .ofPx frame.y1⟩ s.colours.shade }
      handlers := { onAdjust := some fun _ => none } }
    picture whole b fun px k =>
      [.roundedRect (px b) (.ofRat (6 * k)) (.solid s.colours.paper),
       .border (px b) (.ofRat (6 * k)) (.ofRat k) (.solid s.colours.edge)]
    content b

/-! ### About -/

/-- The lines of the About window under the name. -/
def aboutLines : List String := Menu.aboutText.splitOn "\n"

/-- The About window. -/
def aboutView (s : State) : LeanGtk.View Gui.Msg :=
  let w := min ((inner s).1 - 20) (aboutLines.foldl (fun n t => max n (Look.width t)) 0 + 48)
  card s w (112 + 20 * aboutLines.length) fun b => Group do
    let whole : Box := ⟨0, 0, (inner s).1, (inner s).2⟩
    label s whole ⟨b.x + 24, b.y + 18, b.w - 48, 28⟩ Menu.appName s.colours.text .leading .heading
    for (t, i) in aboutLines.zipIdx do
      label s whole ⟨b.x + 24, b.y + 52 + 20 * i, b.w - 48, 20⟩ t s.colours.text
    textButton s whole ⟨b.x + b.w - 84, b.y + b.h - 42, 64, 28⟩ "about close" "Close"
      (some (.chrome (.about false)))

/-! ### The warning about x64 emulation -/

/-- The warning at the start of an x64 program on an ARM64 machine, in the words of the Tk viewer. What does not fit into a
small window is cut, and the status line has the short form of it. -/
def warningView (s : State) : LeanGtk.View Gui.Msg :=
  let w := min ((inner s).1 - 20) 620
  let lines := wrap (w - 56) Viewer.emulationWarning
  card s w (112 + 20 * lines.length) fun b => Group do
    let whole : Box := ⟨0, 0, (inner s).1, (inner s).2⟩
    label s whole ⟨b.x + 24, b.y + 18, b.w - 48, 28⟩ Viewer.emulationTitle s.colours.text .leading .heading
    let fits := ((b.h - 108) / 20).toNat
    let shown := if lines.length ≤ fits then lines else lines.take (fits - 1) ++ ["…"]
    for (t, i) in shown.zipIdx do
      label s whole ⟨b.x + 24, b.y + 52 + 20 * i, b.w - 48, 20⟩ t s.colours.text
    textButton s whole ⟨b.x + b.w - 114, b.y + b.h - 42, 94, 28⟩ "warning close" "Continue"
      (some (.chrome .dismissPanel))

/-! ### The files touched -/

/-- A row cut into lines of `n + 1` characters. -/
def cutRow (n : Nat) (row : List Char) : List (List Char) :=
  if row.length ≤ n + 1 then [row] else row.take (n + 1) :: cutRow n (row.drop (n + 1))
termination_by row.length
decreasing_by simp only [List.length_drop]; omega

/-- **The lines of a row are the row.** -/
theorem cutRow_join (n : Nat) (row : List Char) : (cutRow n row).flatten = row := by
  fun_induction cutRow n row with
  | case1 row h => simp
  | case2 row h ih => rw [List.flatten_cons, ih, List.take_append_drop]

/-- **The text of the panel**: the rows of the log, in lines of `n + 1` characters. -/
def fileLines (n : Nat) (log : List Effect.FileEntry) : List String :=
  (Menu.panelRows log).flatMap fun row => (cutRow n row.toList).map String.ofList

/-- The explanation above the list, in the words of the Tk viewer. -/
def filesNote : List String :=
  ["Every path this viewer has read, written or asked about since it started, in order, as its",
   "capability monitor logged it. Substitute fonts are read once, at startup."]

/-- The place of the panel, the characters of a line (less one) and how many lines fit. -/
def filesShape (s : State) : Int × Int × Nat × Nat :=
  let (width, height) := inner s
  let (w, h) := (min 1000 (width - 20), min 720 (height - 20))
  -- A character of the monospaced font, 16 pixels high, is 9.6 pixels wide.
  (w, h, ((w - 48) * 10 / 96).toNat - 1, ((h - 158) / 20).toNat)

/-- The panel with the files touched. -/
def filesView (s : State) (log : List Effect.FileEntry) : LeanGtk.View Gui.Msg :=
  let (w, h, n, fits) := filesShape s
  card s w h fun b => Group do
    let whole : Box := ⟨0, 0, (inner s).1, (inner s).2⟩
    let list : Box := ⟨b.x + 20, b.y + 106, b.w - 40, 20 * fits + 4⟩
    label s whole ⟨b.x + 24, b.y + 14, b.w - 48, 28⟩ "Files touched" s.colours.text .leading .heading
    for (t, i) in filesNote.zipIdx do
      label s whole ⟨b.x + 24, b.y + 44 + 18 * i, b.w - 48, 18⟩ t s.colours.dim
    label s whole ⟨b.x + 24, b.y + 82, b.w - 48, 20⟩ (Menu.panelSummary log) s.colours.text
    let lines := fileLines n log
    place whole list <| .emit {
      -- Not the key of the card's shade: with two equal keys lean-gtk drops those of all siblings.
      kind := .custom "Files", key := some (LeanGtk.Storable.encode ("files touched", s.canvas.clicks))
      props := {
        minimum := ⟨len list.w, len list.h⟩
        accessibilityLabel := some "Files touched", accessibilityRole := some .list
        draw := some fun frame scale _ =>
          let r : LeanGtk.Rect := ⟨.ofPx frame.x0, .ofPx frame.y0, .ofPx frame.x1, .ofPx frame.y1⟩
          let k := scale.factor
          let total : Rat := max lines.length 1
          let bar : LeanGtk.Rect := ⟨.ofRat (frame.x1 - 7 * k),
            .ofRat (frame.y0 + frame.height * (s.chrome.filesTop / total)), .ofRat (frame.x1 - 2 * k),
            .ofRat (frame.y0 + frame.height * (min 1 ((s.chrome.filesTop + fits) / total)))⟩
          .container ([.border r 0 (.ofRat k) (.solid s.colours.line)] ++
            if lines.length ≤ fits then [] else [.roundedRect bar (.ofRat (2 * k)) (.solid s.colours.edge)]) }
      handlers := { onAdjust := some fun
        | .wheel d => some (.chrome (.filesScroll (d.y.units / (16 * 64))))
        | _ => none } }
    for (t, i) in ((lines.drop s.chrome.filesTop).take fits).zipIdx do
      label s whole ⟨list.x + 6, list.y + 2 + 20 * i, list.w - 14, 20⟩ t s.colours.text .leading .mono
    textButton s whole ⟨b.x + b.w - 84, b.y + b.h - 40, 64, 28⟩ "files close" "Close"
      (some (.chrome (.dismissPanel)))

end LeanPdf.Shell.Gui.Chrome
