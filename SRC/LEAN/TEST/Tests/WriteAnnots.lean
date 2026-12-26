import LeanPdf
import LeanPdf.Core.Write.Annots
import Tests.RasterSubst
import LeanPdf.Shell.App.Save
import LeanPdf.Shell.App.Xfdf
import LeanPdf.Shell.Worker.Serve
-- task 13.42: the cap theorems (built here until `LeanPdf.lean` imports the module)
import LeanPdfProof.Spec.WriteCap

/-!
# Annotation dictionaries for user marks (task 9.5b)

Plan.md §4 S8/C7, §6 Phase 9 "Persistence — annotations inside the PDF". Fixture:
`SRC/TEST/fixtures-write/annots/text.pdf` (`generate.py`): two pages of black Helvetica text,
page 2 with an existing `/Square`.

Marks (`Core.Write.Annots.Mark`) — a yellow highlight over the first line, a pink highlight
with a non-ASCII comment (pdf.js "highlight with comment": `/Contents` + `/Popup`), a green
note at a point with a non-ASCII text, and on page 2 a note anchored to a selection and a
half-transparent blue highlight — go through `Annots.build` and
`Write.Incremental.writeAnnots` (`Annots.writeMarks`); then:

* the result reopens **strictly** (`Open.openFile`, not repaired) and through `Api`;
* `Api.pageAnnotations` reads back `/NM`, `/Subtype`, `/QuadPoints` (rounded to 1/1000 as
  written), `/Contents` (incl. UTF-16 with surrogate pairs); the raw dictionaries carry `/C`,
  `/P` (the page), `/F 4`, `/M`; `/Popup` ↔ `/Parent` link highlight and popup; `/AP /N` is a
  form XObject stream (`/BBox`, highlight resources with `/BM /Multiply`); the old `/Square`
  of page 2 stays first in `/Annots`;
* **rendering** with our rasterizer (`Api.renderPage`, zoom 2) and with `mutool draw -r 144`
  (skipped when `mutool` is missing): inside the highlight quad the paper turns the
  highlight colour and the text pixels that were dark stay dark (multiply); the note icon
  shows its fill colour;
* `qpdf --check` exits 0 (skipped when `qpdf` is missing);
* refusals: a page index out of range, a highlight without quads.

Encrypted documents (task 9.5f, `runEncrypted`): the same marks are written into the fixture
encrypted with RC4-40, RC4-128, AES-128, AES-256 and AES-256 with an xref stream
(`SRC/TEST/fixtures-write/encrypted/`, made by qpdf); the result passes every read-back and
render check above (our rasterizer and `mutool`), `qpdf --check`, keeps the file key, has no
mark string or appearance-stream content in the clear, and takes a second update.

Edits of saved marks (task 9.5g, writer rule W11, `runEdits`), on the plain fixture and on
the encrypted ones: after the first write, one update (`Annots.writeEdits`) recolours
highlight 1 and gives it a comment (a **new** popup object), recolours highlight 2 and
changes its comment (its popup **superseded**), edits note 3's text, **removes** highlight 5
(page 2) and adds a note 7. Checked: the earlier file is a byte prefix; strict reopen with
one more revision; page 1's `/Annots` is the old list in order (superseded references in
place) followed by note 7 and the new popup `leanpdf-mark-1-popup-8` (rule A11), page 2's has
no highlight 5; the superseded objects keep their numbers and carry the new `/C`,
`/Contents`, `/M` and the old `/CreationDate`; the new popup's `/Parent` is highlight 1;
our render shows highlight 1 green and page 2 without the blue; `mutool` shows it green;
`qpdf --check`; no plaintext in an encrypted update. A third update on top drops highlight
2's comment: its popup reference leaves `/Annots`, `/Contents` and `/Popup` leave the
dictionary.

Free text and ink (task 9.9, rules A12–A15, `runEditors`), on the plain fixture and on every
encrypted one: page 2 gets a red free text with a non-WinAnsi character ("Text Box ✓", size
20), an opaque blue drawing (a three-point stroke and a one-point stroke, width 6) and a green
drawing at opacity 0.4. Checked: the original is a prefix; strict reopen not repaired; the raw
dictionaries (`/Subtype`, `/Contents` in UTF-16, `/DA`, `/Rect` = the Core layout, `/InkList`
one array per stroke with two numbers per point, `/BS /W`, `/C`, `/CA` only below 1, `/F 4`)
and appearance streams (Helvetica `/Helv` resource, the ✓ drawn as `\267`, round caps, `/R0
gs`); the shell's read-back (`Shell.App.Save.readMarks`) gives the same free text (text,
position, size, colour) and drawings (strokes, width, opacity, colour); our render (with the
system's substitute fonts; skipped without them) and `mutool draw` show red text pixels in
the text box, the blue stroke and the half-transparent green; `qpdf --check`; nothing of the
new strings in the clear when encrypted. Then one update moves and re-words the free text
(superseded under its own number, W11) and removes the green drawing: read back moved and
re-worded, the green gone, the blue kept; `qpdf --check`.

Moved notes (task 16.2, `runMoves`, Plan.md §6 Phase 16): the shell's store (a highlight with
its comment, a point note, a note on a selection, an unmoved note) goes through `Save.build`
and the strict reader (`Save.readMarks`) three times — unmoved, moved, moved back — checking
the icon places read back, the `/Text` and popup `/Rect`s, the comment tie, that only moved
marks are rewritten, and that a file in the older form (20-unit icons, popup at the
highlight's rect) reads back unmoved, its selection notes moving to the end of their text on
the next save. The note appearance's `/BBox` is `[0 0 14 14]` (task 16.1(b)).

Icon sizes and earlier files (task 28.7b, D28 (4)): `runSides` saves icons of 8, 9.067 and 14
units and checks `/Rect`, `/BBox`, `/Matrix`, the painted pixels (ours; `mutool draw`: the place only) and
the same icons dragged after reopening; `runEarlier` reads files with the default places of
the Phase 16 and D26 builds and with dragged 14-unit icons.

Dangling references (task 13.44, `runFresh`): new objects are numbered from
`Write.Incremental.firstNew`, above every object number the original defines or refers to.
`SRC/TEST/golden/pages/tree.pdf` (`/Size 11`, a dangling page-tree kid `99 0 R`) takes 45 and 60
highlights (`writeMarks`; 45 was the first count whose new objects reached 99) and a save of
45 highlights through `Shell.App.Save.build`; synthetic hosts refer to undefined objects 500
(page tree) and 700 (catalog), with 250 highlights, and 900 (a content stream's dictionary).
Checked: `firstNew`, the prefix, strict reopen not repaired, the dangling numbers still
`null`, the page count, the marks read back (`Api.pageAnnotations`, `Save.readMarks`).

The readers' cap (task 13.42, rule A16, fuzz finding F5, `runCap`): a synthetic host whose
page holds `Annot.maxAnnots - 1` annotations (references to one `/Square`) accepts one
highlight (`writeMarks`: the result reopens strictly, `Api.pageAnnotations` lists 4,096
annotations, the mark among them, `Save.readMarks` reads it) and refuses the next on the
written file (`Error.limitExceeded .objects`), as it refuses two highlights, or one highlight
with a comment (two dictionaries), on the host; `capProblem` names the page and the count;
an edit set that removes the mark and adds another stays at the cap and is written
(`writeEdits`), one that adds two is refused. `Shell.App.Save.build` accepts a store of one
highlight on the host and refuses two with `capText` (the viewers' check of an edit,
`Save.Room.check`, is compared with it in `runOverCap` and in suite `worker`, `foreignCap`).

Two highlights on one text with a comment (task 29.8d, `runShared`; finding W1): the save, which used
to refuse its own file, writes the comment once, into the first highlight; reopened, the first is
deleted, the comment stays and the next save writes it into the second, in its colour; undo, a second
highlight on a text saved with its comment, and files in which both highlights have a comment.

Notes at the page edge (task 29.8d, `runEdge`): a note that is exported, saved, reopened and imported
from that export comes back once, as does one from an export of an earlier build.

A page that another program changed after our save (task 29.11a, `runOverCap`): it added annotations
up to and over the cap, gave a highlight a popup without a comment, took a popup out of `/Annots`, made
it a direct object, or replied to a note (`/IRT`). For each edit the viewers' check says exactly what the
save does, with the same number; an edit that only moves a comment, types into an empty one or empties
one is saved and the page gains no entry. Where the page must gain one, both refuse.

Which of several notes on one text is the comment (task 29.11a, `runKept`): the same one after saves,
after XFDF, and in files whose loose note is written after the highlight.

Environment: `LEANPDF_WRITEANNOTS_CORPUS=FILE` also writes a highlight over the first text
line of page 1 of `FILE` plus a note, and checks reopen, read-back and our render (and prints
the time of `Write.Incremental.firstNew` and of the whole `writeMarks`, task 13.44);
`LEANPDF_WRITE_OUT=DIR` keeps the written files (`DIR/annots-*.pdf`).
-/

namespace LeanPdf.Tests.WriteAnnots

open LeanPdf LeanPdf.Core
open LeanPdf.Core.Write.Annots
open LeanPdf.Tests.RasterSubst (Rgb parsePpm)

/-- Fixture. -/
def fixture : System.FilePath := "SRC" / "TEST" / "fixtures-write" / "annots" / "text.pdf"

/-- Report a failed check. -/
def check (what : String) (ok : Bool) (detail : String := "") : IO Nat := do
  if ok then return 0
  IO.println s!"  FAIL write-annots: {what} {detail}"
  return 1

/-- The date every test mark carries. -/
def date : String := "D:20261120120000Z"

/-- Pink comment (non-ASCII, a surrogate pair). -/
def comment : String := "Grüße – très bien 😀"

/-- Note text (non-ASCII). -/
def noteText : String := "Ünïcödé note\nsecond line"

/-- The marks of the fixture. -/
def marks : List Mark :=
  [ { page := 0, kind := .highlight, quads := [Quad.ofBox 38 114 210 136],
      rect := ⟨0, 0, 0, 0⟩, color := (1, 1, 152 / 255), id := 1, date := date },
    { page := 0, kind := .highlight, quads := [Quad.ofBox 38 56 (100 + 1 / 3) 72],
      rect := ⟨0, 0, 0, 0⟩, color := (1, 203 / 255, 230 / 255), id := 2, date := date,
      contents := comment, author := "Reader" },
    { page := 0, kind := .note, quads := [], rect := ⟨250, 160, 270, 180⟩,
      color := (83 / 255, 1, 188 / 255), id := 3, date := date, contents := noteText },
    { page := 1, kind := .note, quads := [Quad.ofBox 28 146 130 166],
      rect := ⟨132, 146, 152, 166⟩, color := (1, 1, 152 / 255), id := 4, date := date,
      contents := "anchored" },
    { page := 1, kind := .highlight, quads := [Quad.ofBox 28 146 130 166],
      rect := ⟨0, 0, 0, 0⟩, color := (128 / 255, 235 / 255, 1), opacity := 1 / 2, id := 5,
      date } ]

/-- The value a number reads back as after rounding to 1/1000. -/
def r3 (q : Rat) : Rat := Raster.Geom.decimalToRat (decRound 3 q)

/-- A raw annotation dictionary of the result, by `/NM`. -/
def rawByNm (doc : Doc.Doc) (lim : Limits) (page : Nat) (n : String) : Option Dict :=
  match doc.pages[page]? with
  | none => none
  | some p =>
    match Write.Incremental.annotsOf doc.file lim p.num p.gen with
    | .ok xs => xs.findSome? fun a => match a with
      | .ref k g => match doc.file.getObject lim k g with
        | .ok (.obj (.dict d)) =>
          if Dict.get? d kNM == some (.string (textBytes n).toByteArray) then some d else none
        | _ => none
      | _ => none
    | .error _ => none

/-- The stream behind `/AP /N`. -/
def apStream (doc : Doc.Doc) (lim : Limits) (d : Dict) : Option Stream :=
  match Dict.get? d kAP with
  | some (.dict ap) => match Dict.get? ap (nm "N") with
    | some (.ref k g) => match doc.file.getObject lim k g with
      | .ok (.stream s) => some s
      | _ => none
    | _ => none
  | _ => none

/-- Whether `pat` occurs in `bs`. -/
def contains (bs pat : List UInt8) : Bool :=
  (List.range (bs.length + 1)).any fun i => (bs.drop i).take pat.length == pat

/-- Pixel statistics inside the page box `[x0, x1] × [y0, y1]` (page space, inset by
`inset` pixels) of a page `ph` points high at `z` pixels per point: (pixels, pixels close to
`rgb`, dark pixels, pixels that are near white). -/
def stats (m : Rgb) (z : Nat) (ph x0 y0 x1 y1 : Nat) (rgb : Nat × Nat × Nat) (inset := 2) :
    Nat × Nat × Nat × Nat := Id.run do
  let mut n := 0
  let mut col := 0
  let mut dark := 0
  let mut white := 0
  for y in [z * (ph - y1) + inset : z * (ph - y0) - inset] do
    for x in [z * x0 + inset : z * x1 - inset] do
      let r := m.at x y 0
      let g := m.at x y 1
      let b := m.at x y 2
      n := n + 1
      let near (a e : Nat) : Bool := a + 14 ≥ e && a ≤ e + 14
      if near r rgb.1 && near g rgb.2.1 && near b rgb.2.2 then col := col + 1
      if r < 90 && g < 90 && b < 90 then dark := dark + 1
      if r > 240 && g > 240 && b > 240 then white := white + 1
  return (n, col, dark, white)

/-- Our render of page `i` as RGB at zoom 2. -/
def ours (bytes : ByteArray) (i : Nat) : Option Rgb :=
  match Api.openBytes bytes with
  | .ok d => match Api.renderPage d i 2 with
    | .ok img => some (Rgb.ofImage img)
    | .error _ => none
  | .error _ => none

/-- `mutool draw -r 144` of page `i + 1` as a PPM, if `mutool` runs. -/
def mutool (pdf : System.FilePath) (i : Nat) : IO (Option Rgb) := do
  try
    let (h, tmp) ← IO.FS.createTempFile
    h.flush
    let out ← IO.Process.output
      { cmd := "mutool", args := #["draw", "-q", "-r", "144", "-c", "rgb", "-F", "pnm", "-o",
          tmp.toString, pdf.toString, toString (i + 1)] }
    let b ← IO.FS.readBinFile tmp
    IO.FS.removeFile tmp
    if out.exitCode != 0 then return none
    return parsePpm b
  catch _ => return none

/-- `qpdf --check` exit code, if `qpdf` runs. -/
def qpdfCheck (pdf : System.FilePath) : IO (Option UInt32) := do
  try
    -- A missing command does not throw: the spawned child exits 255. Probe `--version` first
    -- so a machine without qpdf (the CI `build` job) skips instead of failing.
    let probe ← IO.Process.output { cmd := "qpdf", args := #["--version"] }
    if probe.exitCode != 0 then return none
    let out ← IO.Process.output { cmd := "qpdf", args := #["--check", pdf.toString] }
    return some out.exitCode
  catch _ => return none

/-- The highlight / multiply checks on one rendering `after` (and the original `before`).
Returns the failures. -/
def renderChecks (who : String) (before after : Rgb) : IO Nat := do
  let mut f := 0
  -- mark 1: yellow quad over "Highlight me please" (38..210 × 114..136)
  let (n, yel, dark, white) := stats after 2 200 38 114 210 136 (255, 255, 152)
  let (_, _, dark0, _) := stats before 2 200 38 114 210 136 (255, 255, 152)
  f := f + (← check s!"{who}: highlight colour fills the quad" (yel * 2 ≥ n)
    s!"{yel}/{n} yellow")
  f := f + (← check s!"{who}: no white paper left in the quad" (white * 50 ≤ n)
    s!"{white}/{n} white")
  f := f + (← check s!"{who}: text under the highlight stays dark (multiply)"
    (dark0 > 0 && dark * 10 ≥ dark0 * 8) s!"dark {dark0} → {dark}")
  -- mark 3: green note icon (250..270 × 160..180)
  let (n3, green, _, _) := stats after 2 200 250 160 270 180 (83, 255, 188) 4
  f := f + (← check s!"{who}: note icon shows its colour" (green * 4 ≥ n3)
    s!"{green}/{n3} green")
  -- outside the marks nothing changed (a blank strip at the bottom)
  let (n0, _, _, w0) := stats after 2 200 0 0 300 30 (0, 0, 0) 0
  f := f + (← check s!"{who}: blank paper elsewhere" (w0 == n0) s!"{w0}/{n0}")
  return f

/-- Read-back checks of the fixture result. -/
def readBack (out : ByteArray) : IO Nat := do
  let lim := Limits.default
  let mut f := 0
  match Open.openFile lim out with
  | .error _ => return (← check "strict reopen" false)
  | .ok od => f := f + (← check "strict reopen not repaired" (!od.repaired))
  match Api.openBytes out with
  | .error e => return f + (← check "Api.openBytes" false e.message)
  | .ok d =>
    match Api.pageAnnotations d 0, Api.pageAnnotations d 1 with
    | .ok a0, .ok a1 =>
      let names (as : List Api.Annotation) := as.filterMap (·.name)
      f := f + (← check "page 1 names"
        (names a0 == ["leanpdf-mark-1", "leanpdf-mark-2", "leanpdf-mark-2-popup",
          "leanpdf-mark-3"]) (toString (names a0)))
      f := f + (← check "page 2: old /Square first, then the marks"
        ((a1.map (·.subtype)) == ["Square", "Text", "Highlight"] &&
          names a1 == ["leanpdf-mark-4", "leanpdf-mark-5"]) (toString (a1.map (·.subtype))))
      let byName (as : List Api.Annotation) (n : String) := as.find? (·.name == some n)
      match byName a0 "leanpdf-mark-1", byName a0 "leanpdf-mark-2", byName a0 "leanpdf-mark-3" with
      | some h1, some h2, some n3 =>
        f := f + (← check "highlight subtype/flags" (h1.subtype == "Highlight" && h1.flags == 4))
        f := f + (← check "highlight /QuadPoints round trip"
          (h1.quadPoints == [38, 136, 210, 136, 38, 114, 210, 114]) (toString h1.quadPoints))
        f := f + (← check "quad rounded to 1/1000"
          (h2.quadPoints == [38, 72, r3 (100 + 1 / 3), 72, 38, 56, r3 (100 + 1 / 3), 56]))
        f := f + (← check "highlight /Rect = union of quads"
          (h1.rect == ⟨38, 114, 210, 136⟩) (reprStr h1.rect))
        f := f + (← check "comment (UTF-16) round trip" (h2.contents == some comment)
          (reprStr h2.contents))
        f := f + (← check "author" (h2.author == some "Reader"))
        f := f + (← check "highlight without comment has no /Contents" (h1.contents == none))
        f := f + (← check "note subtype + contents" (n3.subtype == "Text" &&
          n3.contents == some noteText) (reprStr n3.contents))
        f := f + (← check "note /Rect" (n3.rect == ⟨250, 160, 270, 180⟩))
      | _, _, _ => f := f + (← check "page 1 marks found" false)
      -- raw dictionaries
      let doc := d.doc
      let pageRef (i : Nat) : Option PdfObject := doc.pages[i]?.map fun p => .ref p.num p.gen
      match rawByNm doc lim 0 "leanpdf-mark-1", rawByNm doc lim 0 "leanpdf-mark-2",
          rawByNm doc lim 0 "leanpdf-mark-2-popup", rawByNm doc lim 0 "leanpdf-mark-3",
          rawByNm doc lim 1 "leanpdf-mark-5" with
      | some h1, some h2, some pp, some n3, some h5 =>
        f := f + (← check "/C of the highlight"
          (Dict.get? h1 kC == some (colorObj (1, 1, 152 / 255))))
        f := f + (← check "/C value" (Dict.get? h1 kC ==
          some (.array [.real ⟨1, 0⟩, .real ⟨1, 0⟩, .real ⟨5961, 4⟩])))
        f := f + (← check "/P is the page" (Dict.get? h1 (nm "P") == pageRef 0 &&
          Dict.get? n3 (nm "P") == pageRef 0 && Dict.get? h5 (nm "P") == pageRef 1))
        f := f + (← check "/M is the caller's date" (Dict.get? h1 (nm "M") ==
          some (.string date.toUTF8)))
        f := f + (← check "no /CA at full opacity" (Dict.get? h1 (nm "CA") == none))
        f := f + (← check "/CA at half opacity"
          (Dict.get? h5 (nm "CA") == some (.real ⟨5, 1⟩)))
        f := f + (← check "/Name /Comment, /Open false on the note"
          (Dict.get? n3 (nm "Name") == some (.name (nm "Comment")) &&
            Dict.get? n3 (nm "Open") == some (.bool false)))
        -- popup linking (pdf.js "highlight with comment")
        let popupRef := Dict.get? h2 (nm "Popup")
        let parentRef := Dict.get? pp (nm "Parent")
        let linked := match popupRef, parentRef with
          | some (.ref pn _), some (.ref hn _) =>
            (match doc.file.getObject lim pn 0, doc.file.getObject lim hn 0 with
              | .ok (.obj (.dict p')), .ok (.obj (.dict h')) => p' == pp && h' == h2
              | _, _ => false)
          | _, _ => false
        f := f + (← check "/Popup ↔ /Parent link" linked)
        f := f + (← check "popup subtype /Open false" (Dict.get? pp kSubtype ==
          some (.name (nm "Popup")) && Dict.get? pp (nm "Open") == some (.bool false)))
        -- appearance streams
        match apStream doc lim h1, apStream doc lim n3 with
        | some s1, some s3 =>
          f := f + (← check "highlight AP is a form with /BBox = /Rect"
            (Dict.get? s1.dict kSubtype == some (.name (nm "Form")) &&
              Dict.get? s1.dict (nm "BBox") == Dict.get? h1 kRect))
          f := f + (← check "highlight AP resources: /BM /Multiply"
            (contains (Print.printObj (.dict s1.dict)) (ascii "/BM /Multiply")))
          f := f + (← check "highlight AP content fills the quad"
            (contains s1.data.toList (ascii "38. 136. m")))
          f := f + (← check "note AP is a form with /BBox [0 0 14 14]"
            (Dict.get? s3.dict (nm "BBox") == some (.array [.int 0, .int 0, .int 14, .int 14])))
        | _, _ => f := f + (← check "appearance streams resolve" false)
      | _, _, _, _, _ => f := f + (← check "raw annotation dictionaries" false)
    | _, _ => f := f + (← check "pageAnnotations" false)
    return f

/-- Write `out` to a temporary file (or `LEANPDF_WRITE_OUT/name`); returns the path and
whether it is temporary. -/
def place (name : String) (out : ByteArray) : IO (System.FilePath × Bool) := do
  match ← IO.getEnv "LEANPDF_WRITE_OUT" with
  | some d =>
    IO.FS.createDirAll d
    let p := System.FilePath.mk d / name
    IO.FS.writeBinFile p out
    return (p, false)
  | none =>
    let (h, tmp) ← IO.FS.createTempFile
    h.flush
    IO.FS.writeBinFile tmp out
    return (tmp, true)

/-- External checks on a written file: `qpdf --check`, and `mutool draw` render checks
against the original (`orig`). -/
def external (name : String) (orig : System.FilePath) (out : ByteArray)
    (renderCheck : Bool) : IO Nat := do
  let (path, tmp) ← place name out
  let mut f := 0
  match ← qpdfCheck path with
  | some code => f := f + (← check s!"{name}: qpdf --check" (code == 0) s!"exit {code}")
  | none => IO.println "  write-annots: qpdf not found, skipped"
  if renderCheck then
    match ← mutool orig 0, ← mutool path 0 with
    | some b, some a => f := f + (← renderChecks "mutool" b a)
    | _, _ => IO.println "  write-annots: mutool not found, render check skipped"
  if tmp then IO.FS.removeFile path
  return f

/-- The corpus end-to-end run on `FILE`: a highlight over the first text line of page 1
and a note beside it. -/
def corpus (file : String) : IO Nat := do
  let bytes ← IO.FS.readBinFile file
  match Api.openBytes bytes with
  | .error e => check s!"corpus {file}: open" false e.message
  | .ok d =>
    match Api.pageText d 0 with
    | .error _ => check s!"corpus {file}: text" false
    | .ok pt =>
      match pt.lines.toList.find? (fun l => l.text.length ≥ 10) with
      | none => check s!"corpus {file}: a text line" false
      | some ln =>
        let b := ln.box
        let ms : List Mark :=
          [ { page := 0, kind := .highlight, quads := [Quad.ofBox b.llx b.lly b.urx b.ury],
              rect := ⟨0, 0, 0, 0⟩, color := (1, 1, 152 / 255), id := 1, date := date,
              contents := "corpus comment ✓" },
            { page := 0, kind := .note, quads := [Quad.ofBox b.llx b.lly b.urx b.ury],
              rect := ⟨b.urx, b.ury - 20, b.urx + 20, b.ury⟩, color := (83 / 255, 1, 188 / 255),
              id := 2, date := date, contents := "note ✓" } ]
        -- task 13.44: the cost of the first-new-number scan next to the whole write
        let t0 ← IO.monoNanosNow
        let fn ← IO.lazyPure fun _ => Write.Incremental.firstNew d.doc
        let t1 ← IO.monoNanosNow
        let res ← IO.lazyPure fun _ => writeMarks Limits.default d.doc ms
        let t2 ← IO.monoNanosNow
        IO.println s!"  corpus {file}: /Size {d.doc.file.trailer.size}, firstNew {fn} \
          ({d.doc.file.xref.entries.length} entries) in {(t1 - t0) / 1000000} ms; \
          writeMarks in {(t2 - t1) / 1000000} ms"
        match res with
        | .error e => check s!"corpus {file}: writeMarks" false (Api.Error.message (.pdf e))
        | .ok out =>
          let mut f := 0
          match Api.openBytes out with
          | .error e => f := f + (← check s!"corpus {file}: reopen" false e.message)
          | .ok d' =>
            match Api.pageAnnotations d' 0 with
            | .ok as =>
              let mine := as.filter fun a => (a.name.getD "").startsWith nmPrefix
              f := f + (← check s!"corpus {file}: marks read back"
                ((mine.map (·.name.getD "")) ==
                  ["leanpdf-mark-1", "leanpdf-mark-1-popup", "leanpdf-mark-2"] &&
                  (mine.find? (·.subtype == "Text")).bind (·.contents) == some "note ✓"))
            | .error _ => f := f + (← check s!"corpus {file}: annotations" false)
            match ours bytes 0, ours out 0 with
            | some img0, some img =>
              -- multiply by the highlight colour (1, 1, 152/255): pixels whose red and green
              -- stay and whose blue drops to 152/255 of the original. Compared with the
              -- original render, anywhere on the page, so it holds on coloured paper, under
              -- /Rotate and with any CropBox origin (task 9.5f: NTSB headers, AAR0501).
              let mut yel := 0
              if img0.w == img.w && img0.h == img.h then
                for y in [0:img.h] do
                  for x in [0:img.w] do
                    let b0 := img0.at x y 2
                    let near (a e : Nat) : Bool := a + 8 ≥ e && a ≤ e + 8
                    if b0 > 60 && near (img.at x y 0) (img0.at x y 0) &&
                        near (img.at x y 1) (img0.at x y 1) &&
                        near (img.at x y 2) (b0 * 152 / 255) then
                      yel := yel + 1
              f := f + (← check s!"corpus {file}: highlight visible in our render" (yel > 10)
                s!"{yel} multiplied pixels")
            | _, _ => f := f + (← check s!"corpus {file}: render" false)
          f := f + (← external "annots-corpus.pdf" file out false)
          IO.println s!"  write-annots corpus {file}: {if f == 0 then "ok" else "FAIL"}"
          return f

/-- The `/Annots` reference and dictionary of our annotation named `n` on page `page`. -/
def refByNm (doc : Doc.Doc) (lim : Limits) (page : Nat) (n : String) :
    Option ((Nat × Nat) × Dict) :=
  match doc.pages[page]? with
  | none => none
  | some p =>
    match Write.Incremental.annotsOf doc.file lim p.num p.gen with
    | .ok xs => xs.findSome? fun a => match a with
      | .ref k g => match doc.file.getObject lim k g with
        | .ok (.obj (.dict d)) =>
          if Dict.get? d kNM == some (.string (textBytes n).toByteArray) then some ((k, g), d) else none
        | _ => none
      | _ => none
    | .error _ => none

/-- Our annotation names on page `i` of `out`, in `/Annots` order. -/
def namesOn (out : ByteArray) (i : Nat) : List String :=
  match Api.openBytes out with
  | .ok d => match Api.pageAnnotations d i with
    | .ok as => as.filterMap (·.name)
    | .error _ => []
  | .error _ => []

/-- The date of the edit updates. -/
def date2 : String := "D:20261121090000Z"

/-- **Edits of saved marks** (task 9.5g; see the module doc) on the written file `out1` of
`marks` into `orig` (`ctx` names the run; `enc`: the document is encrypted). -/
def runEdits (ctx : String) (orig : System.FilePath) (out1 : ByteArray) (enc : Bool) :
    IO Nat := do
  let lim := Limits.default
  let mut f := 0
  let .ok d1 := Api.openBytes out1 | return (← check s!"{ctx}: reopen" false)
  let get (n : String) (pg : Nat) := refByNm d1.doc lim pg n
  let (some (r1, _), some (r2, h2), some (r3, n3), some (r5, _), some (rp2, _)) :=
      (get "leanpdf-mark-1" 0, get "leanpdf-mark-2" 0, get "leanpdf-mark-3" 0,
        get "leanpdf-mark-5" 1, get "leanpdf-mark-2-popup" 0)
    | return (← check s!"{ctx}: first write's annotations" false)
  let created := match Dict.get? n3 (nm "CreationDate") with
    | some (.string bs) => String.fromUTF8? bs |>.getD ""
    | _ => ""
  let find (i : Nat) : Mark := (marks.find? (·.id == i)).getD default
  let green : Rat × Rat × Rat := (83 / 255, 1, 188 / 255)
  let m1 := { (find 1) with color := green, contents := "now commented ✓" }
  let m1 := { m1 with commentId := some 8, date := date2, created := date }
  let m2 := { (find 2) with color := (128 / 255, 235 / 255, 1), contents := "changed comment" }
  let m2 := { m2 with date := date2, created := date }
  let m3 := { (find 3) with contents := "edited note", date := date2, created }
  let m7 : Mark := { page := 0, kind := .note, quads := [], rect := ⟨10, 10, 30, 30⟩,
                     color := (1, 79 / 255, 95 / 255), id := 7, date := date2,
                     contents := "added with the edits" }
  let es : EditSet :=
    { adds := [m7],
      sups := [⟨m1, r1, none⟩, ⟨m2, r2, some rp2⟩, ⟨m3, r3, none⟩],
      removes := removeMark 1 r5 none }
  let .ok out2 := writeEdits lim d1.doc es
    | return (← check s!"{ctx}: writeEdits" false)
  f := f + (← check s!"{ctx}: first revision is a prefix" (out2.extract 0 out1.size == out1))
  if enc then
    f := f + (← check s!"{ctx}: no plaintext /NM in the edit update"
      (!contains (out2.extract out1.size out2.size).toList (ascii "leanpdf-mark")))
  match Open.openFile lim out1, Open.openFile lim out2 with
  | .ok o1, .ok o2 =>
    f := f + (← check s!"{ctx}: strict reopen, one more revision"
      (!o2.repaired && o2.revisions == o1.revisions + 1))
  | _, _ => f := f + (← check s!"{ctx}: strict reopen of the edit update" false)
  f := f + (← check s!"{ctx}: page 1 annotations after the edits"
    (namesOn out2 0 == ["leanpdf-mark-1", "leanpdf-mark-2", "leanpdf-mark-2-popup",
      "leanpdf-mark-3", "leanpdf-mark-7", "leanpdf-mark-1-popup-8"])
    (toString (namesOn out2 0)))
  f := f + (← check s!"{ctx}: highlight 5 removed from page 2"
    (namesOn out2 1 == ["leanpdf-mark-4"]) (toString (namesOn out2 1)))
  let .ok d2 := Api.openBytes out2 | return f + (← check s!"{ctx}: Api reopen" false)
  let get2 (n : String) (pg : Nat) := refByNm d2.doc lim pg n
  match get2 "leanpdf-mark-1" 0, get2 "leanpdf-mark-2" 0, get2 "leanpdf-mark-3" 0,
      get2 "leanpdf-mark-1-popup-8" 0, get2 "leanpdf-mark-2-popup" 0 with
  | some (q1, e1), some (q2, e2), some (q3, e3), some (qp1, p1), some (qp2, p2) =>
    f := f + (← check s!"{ctx}: superseded objects keep their numbers"
      (q1 == r1 && q2 == r2 && q3 == r3 && qp2 == rp2))
    f := f + (← check s!"{ctx}: new colour" (Dict.get? e1 kC == some (colorObj green)))
    f := f + (← check s!"{ctx}: comments"
      (Dict.get? e1 kContents == some (.string (textBytes "now commented ✓").toByteArray) &&
       Dict.get? e2 kContents == some (.string (textBytes "changed comment").toByteArray) &&
       Dict.get? e3 kContents == some (.string (textBytes "edited note").toByteArray)))
    f := f + (← check s!"{ctx}: /Popup and /Parent link the new popup"
      (Dict.get? e1 (nm "Popup") == some (.ref qp1.1 qp1.2) &&
       Dict.get? p1 (nm "Parent") == some (.ref r1.1 r1.2) &&
       Dict.get? p2 (nm "Parent") == some (.ref r2.1 r2.2) &&
       Dict.get? e2 (nm "Popup") == some (.ref rp2.1 rp2.2)))
    f := f + (← check s!"{ctx}: /M new, /CreationDate kept"
      (Dict.get? e3 (nm "M") == some (asciiStr date2) &&
       Dict.get? e3 (nm "CreationDate") == some (asciiStr created) && !created.isEmpty &&
       Dict.get? h2 (nm "M") == some (asciiStr date)))
  | _, _, _, _, _ => f := f + (← check s!"{ctx}: edited annotations" false)
  -- renders: highlight 1 green (ours, mutool), page 2 without the blue highlight
  match ours out2 0 with
  | some a =>
    let (n, g, _, _) := stats a 2 200 38 114 210 136 (83, 255, 188)
    f := f + (← check s!"{ctx}: ours: recoloured highlight" (g * 2 ≥ n) s!"{g}/{n} green")
  | none => f := f + (← check s!"{ctx}: our render" false)
  match ours out2 1 with
  | some a =>
    let (n, blue, _, _) := stats a 2 200 28 146 130 166 (192, 245, 255)
    f := f + (← check s!"{ctx}: ours: removed highlight gone" (blue == 0) s!"{blue}/{n}")
  | none => f := f + (← check s!"{ctx}: our render page 2" false)
  let (path, tmp) ← place s!"annots-edit-{ctx}.pdf" out2
  match ← mutool path 0 with
  | some a =>
    let (n, g, _, _) := stats a 2 200 38 114 210 136 (83, 255, 188)
    f := f + (← check s!"{ctx}: mutool: recoloured highlight" (g * 2 ≥ n) s!"{g}/{n} green")
  | none => IO.println "  write-annots: mutool not found, edit render check skipped"
  if tmp then IO.FS.removeFile path
  f := f + (← external s!"annots-edit-{ctx}.pdf" orig out2 false)
  -- a third update: highlight 2 loses its comment (popup removed)
  let m2' := { m2 with contents := "", date := date2 }
  match writeEdits lim d2.doc { sups := [⟨m2', r2, some rp2⟩] } with
  | .error _ => f := f + (← check s!"{ctx}: third update" false)
  | .ok out3 =>
    f := f + (← check s!"{ctx}: third update: prefix" (out3.extract 0 out2.size == out2))
    f := f + (← check s!"{ctx}: third update: popup reference removed"
      (namesOn out3 0 == ["leanpdf-mark-1", "leanpdf-mark-2", "leanpdf-mark-3",
        "leanpdf-mark-7", "leanpdf-mark-1-popup-8"]) (toString (namesOn out3 0)))
    match Api.openBytes out3 with
    | .ok d3 =>
      match refByNm d3.doc lim 0 "leanpdf-mark-2" with
      | some (_, e) => f := f + (← check s!"{ctx}: third update: no /Contents, no /Popup"
          ((Dict.get? e kContents).isNone && (Dict.get? e (nm "Popup")).isNone))
      | none => f := f + (← check s!"{ctx}: third update: highlight 2" false)
    | .error _ => f := f + (← check s!"{ctx}: third update reopen" false)
    f := f + (← external s!"annots-edit3-{ctx}.pdf" orig out3 false)
  -- refusals: removing a reference that is not on the page; superseding a page object
  let isErr (r : Except Error ByteArray) : Bool := match r with
    | .error _ => true
    | .ok _ => false
  f := f + (← check s!"{ctx}: refuse removing an annotation of another page"
    (isErr (writeEdits lim d1.doc { removes := [(0, r5.1, r5.2)] })))
  match d1.doc.pages[0]? with
  | some pg => f := f + (← check s!"{ctx}: refuse superseding a page object"
      (isErr (Write.Incremental.writeUpdate lim d1.doc [] [(pg.num, pg.gen, [])])))
  | none => pure ()
  f := f + (← check s!"{ctx}: refuse superseding twice"
    (isErr (Write.Incremental.writeUpdate lim d1.doc []
      [(r1.1, r1.2, [(nm "A", PdfObject.int 1)]), (r1.1, r1.2, [(nm "A", PdfObject.int 2)])])))
  return f

/-! ## Free text and ink (task 9.9) -/

/-- The free text of `edMarks` (a non-WinAnsi character). -/
def ftText : String := "Text Box ✓"

/-- Free text and ink on page 2 (task 9.9). -/
def edMarks : List Mark :=
  [ { page := 1, kind := .freeText, quads := [], rect := ⟨40, 110, 40, 110⟩,
      color := (215 / 255, 0, 34 / 255), id := 11, date, contents := ftText, fontSize := 20 },
    { page := 1, kind := .ink, quads := [], rect := ⟨0, 0, 0, 0⟩,
      color := (0, 96 / 255, 223 / 255), id := 12, date,
      strokes := [[(150, 40), (170, 95), (190, 50)], [(130, 60)]], lineWidth := 6 },
    { page := 1, kind := .ink, quads := [], rect := ⟨0, 0, 0, 0⟩,
      color := (5 / 255, 139 / 255, 0), opacity := 2 / 5, id := 13, date,
      strokes := [[(30, 40), (110, 40)]], lineWidth := 3 } ]

/-- Our render of page `i` at zoom 2 with the system's substitute fonts (`none` without the
Helvetica substitute or when the page does not render). -/
def oursSubst (bytes : ByteArray) (i : Nat) : IO (Option Rgb) := do
  let files ← LeanPdf.Shell.Fonts.findFiles
  if !files.any (·.1 == Font.Std14.helvetica) then return none
  let subst ← LeanPdf.Shell.Fonts.loadSubstFonts {}
  match Api.openBytes bytes with
  | .ok d => match d.doc.pages[i]? with
    | some p => match (Raster.Glyph.renderDocPage d.limits d.doc p 2 .r0
          (Filter.Budget.init d.limits) (subst := subst)).1 with
      | .ok img => return some (Rgb.ofImage img)
      | .error _ => return none
    | none => return none
  | .error _ => return none

/-- Render checks of page 2 with the free text and ink: red text in the box, the blue stroke
(around the middle of its first segment), the half-transparent green line. -/
def edRenderChecks (who : String) (m : Rgb) (text : Bool) : IO Nat := do
  let mut f := 0
  if text then
    let (n, red, _, _) := stats m 2 200 42 80 130 108 (215, 0, 34) 0
    f := f + (← check s!"{who}: red free text in its box" (red * 20 ≥ n && red > 30)
      s!"{red}/{n} red")
  let (n2, blue, _, _) := stats m 2 200 158 66 162 70 (0, 96, 223) 0
  f := f + (← check s!"{who}: blue ink stroke" (blue * 2 ≥ n2) s!"{blue}/{n2} blue")
  let (n3, green, _, _) := stats m 2 200 60 39 80 41 (155, 208, 153) 0
  f := f + (← check s!"{who}: half-transparent green ink" (green * 2 ≥ n3) s!"{green}/{n3}")
  let (n4, _, _, w4) := stats m 2 200 60 110 100 140 (0, 0, 0) 0
  f := f + (← check s!"{who}: paper above the text box stays white" (w4 == n4) s!"{w4}/{n4}")
  return f

/-- **Free text and ink** (task 9.9; see the module doc) written into `orig` (`ctx` names the
run; `enc`: the document is encrypted). -/
def runEditors (ctx : String) (orig : System.FilePath) (enc : Bool) : IO Nat := do
  let lim := Limits.default
  let bytes ← IO.FS.readBinFile orig
  let .ok d := Api.openBytes bytes | check s!"{ctx}: open" false
  let mut f := 0
  let .ok out := writeMarks lim d.doc edMarks | check s!"{ctx}: writeMarks" false
  f := f + (← check s!"{ctx}: original is a prefix" (out.extract 0 bytes.size == bytes))
  if enc then
    let upd := (out.extract bytes.size out.size).toList
    f := f + (← check s!"{ctx}: no plaintext appearance in the update"
      (!contains upd (ascii "150. 40. m") && !contains upd (ascii "/Helv 20. Tf")))
  match Open.openFile lim out with
  | .ok od => f := f + (← check s!"{ctx}: strict reopen not repaired" (!od.repaired))
  | .error _ => f := f + (← check s!"{ctx}: strict reopen" false)
  let .ok d2 := Api.openBytes out | check s!"{ctx}: reopen" false
  let doc := d2.doc
  let some ft := edMarks[0]? | check s!"{ctx}: marks" false
  let some k1 := edMarks[1]? | check s!"{ctx}: marks" false
  match rawByNm doc lim 1 "leanpdf-mark-11", rawByNm doc lim 1 "leanpdf-mark-12",
      rawByNm doc lim 1 "leanpdf-mark-13" with
  | some t, some i1, some i2 =>
    f := f + (← check s!"{ctx}: free text dictionary" (Dict.get? t kSubtype ==
      some (.name (nm "FreeText")) && Dict.get? t kContents == some (.string (textBytes ftText).toByteArray) &&
      Dict.get? t kDA == some (.string (daBytes ft).toByteArray) &&
      Dict.get? t kRect == some (rectObj ft.annotRect) && Dict.get? t (nm "F") == some (.int 4) &&
      Dict.get? t kC == none))
    f := f + (← check s!"{ctx}: /DA text" (daBytes ft == ascii "/Helv 20. Tf 0.8431 0. 0.1333 rg"))
    f := f + (← check s!"{ctx}: ink dictionary" (Dict.get? i1 kSubtype == some (.name (nm "Ink")) &&
      Dict.get? i1 kInkList == some (.array (inkListObj k1.strokes)) &&
      Dict.get? i1 (nm "BS") == some (.dict [(nm "W", .real ⟨6, 0⟩)]) &&
      Dict.get? i1 (nm "CA") == none && Dict.get? i2 (nm "CA") == some (.real ⟨4, 1⟩)))
    f := f + (← check s!"{ctx}: /InkList 1:1" (match Dict.get? i1 kInkList with
      | some (.array [.array a, .array b]) => a.length == 6 && b.length == 2
      | _ => false))
    match apStream doc lim t, apStream doc lim i1, apStream doc lim i2 with
    | some at', some a1, some a2 =>
      f := f + (← check s!"{ctx}: free-text appearance" (contains
        (Print.printObj (.dict at'.dict)) (ascii "/BaseFont /Helvetica") &&
        contains at'.data.toList (ascii "(Text Box \\267) Tj")))
      f := f + (← check s!"{ctx}: ink appearance" (contains a1.data.toList (ascii "1 J\n1 j\n") &&
        contains a1.data.toList (ascii "150. 40. m\n170. 95. l\n190. 50. l\nS\n") &&
        contains a1.data.toList (ascii "130. 60. m\n130. 60. l\nS\n") &&
        contains a2.data.toList (ascii "/R0 gs")))
    | _, _, _ => f := f + (← check s!"{ctx}: appearance streams resolve" false)
  | _, _, _ => f := f + (← check s!"{ctx}: free text / ink dictionaries" false)
  -- the shell's read-back
  let got := LeanPdf.Shell.App.Save.readMarks doc lim
  let kindOf (id : Nat) : Option LeanPdf.Shell.App.Marks.Kind := (got.find? (·.id == id)).map (·.kind)
  f := f + (← check s!"{ctx}: read back free text" ((kindOf 11).any (·.same
    (.freeText ftText ⟨40, 110⟩ 20 (215, 0, 34)))) (reprStr (kindOf 11)))
  f := f + (← check s!"{ctx}: read back ink" ((kindOf 12).any (·.same
    (.ink [[⟨150, 40⟩, ⟨170, 95⟩, ⟨190, 50⟩], [⟨130, 60⟩]] 6 100 (0, 96, 223))) &&
    (kindOf 13).any (·.same (.ink [[⟨30, 40⟩, ⟨110, 40⟩]] 3 40 (5, 139, 0)))) (reprStr (kindOf 12)))
  -- renders
  match ← oursSubst out 1 with
  | some m => f := f + (← edRenderChecks s!"{ctx} ours" m true)
  | none =>
    IO.println "  write-annots: no Helvetica substitute, our free-text render check skipped"
    match ours out 1 with
    | some m => f := f + (← edRenderChecks s!"{ctx} ours" m false)
    | none => f := f + (← check s!"{ctx}: our render" false)
  let (path, tmp) ← place s!"annots-editors-{ctx}.pdf" out
  match ← qpdfCheck path with
  | some code => f := f + (← check s!"{ctx}: qpdf --check" (code == 0) s!"exit {code}")
  | none => IO.println "  write-annots: qpdf not found, skipped"
  match ← mutool path 1 with
  | some m => f := f + (← edRenderChecks s!"{ctx} mutool" m true)
  | none => IO.println "  write-annots: mutool not found, editor render check skipped"
  if tmp then IO.FS.removeFile path
  -- an update: the free text moved and re-worded (superseded), the green drawing removed
  match refByNm doc lim 1 "leanpdf-mark-11", refByNm doc lim 1 "leanpdf-mark-13" with
  | some (r11, _), some (r13, _) =>
    let moved : Mark := { ft with rect := ⟨40, 140, 40, 140⟩, contents := "Moved", date := date2,
                                  created := date }
    match writeEdits lim doc { sups := [⟨moved, r11, none⟩], removes := [(1, r13.1, r13.2)] } with
    | .error e => f := f + (← check s!"{ctx}: edit update" false (Api.Error.message (.pdf e)))
    | .ok out2 =>
      f := f + (← check s!"{ctx}: edit: first file is a prefix" (out2.extract 0 out.size == out))
      match Api.openBytes out2 with
      | .error e => f := f + (← check s!"{ctx}: edit reopen" false e.message)
      | .ok d3 =>
        let got2 := LeanPdf.Shell.App.Save.readMarks d3.doc lim
        f := f + (← check s!"{ctx}: edit read back" (got2.length == 2 &&
          (got2.find? (·.id == 11)).any (·.kind.same (.freeText "Moved" ⟨40, 140⟩ 20 (215, 0, 34))) &&
          (got2.find? (·.id == 12)).isSome && (got2.find? (·.id == 13)).isNone)
          (reprStr (got2.map (·.id))))
        f := f + (← check s!"{ctx}: edit keeps the object number" ((refByNm d3.doc lim 1
          "leanpdf-mark-11").any (·.1 == r11)))
        let (p2, tmp2) ← place s!"annots-editors-edit-{ctx}.pdf" out2
        match ← qpdfCheck p2 with
        | some code => f := f + (← check s!"{ctx}: edit qpdf --check" (code == 0) s!"exit {code}")
        | none => pure ()
        if tmp2 then IO.FS.removeFile p2
  | _, _ => f := f + (← check s!"{ctx}: references of the free text / ink" false)
  return f

/-- The store of the moved-notes run (task 16.2): highlight 1 with its comment 2 on page 1, a
point note 3, and on page 2 a note 4 on a selection and an unmoved note 5. -/
def moveStore (_ : Unit) : Shell.App.Marks.Store :=
  let s : Shell.App.Marks.Store := {}
  let (s, _) := (s.addHighlight 0 .yellow [⟨38, 114, 210, 136⟩]).getD (s, 0)
  let (s, _) := s.addNote 0 .yellow "the comment" (.quads [⟨38, 114, 210, 136⟩] none)
  let (s, _) := s.addNote 0 .green "at a point" (.point ⟨250, 180⟩)
  let (s, _) := s.addNote 1 .blue "on a selection" (.quads [⟨28, 146, 130, 166⟩] none)
  let (s, _) := s.addNote 1 .pink "unmoved" (.quads [⟨28, 120, 100, 130⟩] none)
  s

/-- The icon box of mark `id` among `ms` on page box `pb`, as the page layout places it
(`Store.icons`; a moved icon at its place). -/
def iconOf (pb : Raster.Geom.Box) (ms : List Shell.App.Marks.Mark) (id : Nat) :
    Option Raster.Geom.Box :=
  (ms.find? (·.id == id)).bind fun m => ((Shell.App.Marks.Store.load ms).icons pb m.page).get? id

/-- Whether mark `id` among `ms` has a moved icon. -/
def movedOf (ms : List Shell.App.Marks.Mark) (id : Nat) : Bool :=
  (ms.find? (·.id == id)).any (·.iconMoved)

/-- **Moved notes through Save and the strict reader** (task 16.2, Decisions 16.1(a)): the
store of `moveStore` saved into the fixture (`Save.build`), reopened and read back
(`Save.readMarks`, `Store.load`): nothing moved and nothing to rewrite; then the comment, the
point note and the selection note moved (`Store.moveNote`) and saved: only those are written
(the unmoved note is not), the `/Text` `/Rect` and the popup's `/Rect` are the new icon boxes,
the read-back gives the same places and the comment its highlight; then both quad icons moved
back: they read back unmoved and the popup's `/Rect` is the highlight's again. Also a file in
the form older builds wrote (20-unit `/Text` `/Rect` on the default corner, the popup at the
highlight's rect) reads back unmoved and is not rewritten. -/
def runMoves : IO Nat := do
  let lim := Limits.default
  let bytes ← IO.FS.readBinFile fixture
  let .ok d := Api.openBytes bytes | check "moves: open" false
  let mut f := 0
  let some pb0 := Shell.App.Save.pageBox d.doc 0 | check "moves: page box" false
  let some pb1 := Shell.App.Save.pageBox d.doc 1 | check "moves: page box" false
  let .ok (out1, got1, _) := Shell.App.Save.build lim d.doc (moveStore ()) date ByteArray.empty
    | check "moves: first save" false
  f := f + (← check "moves: first save reads back unmoved" (got1.length == 5 &&
    [2, 3, 4, 5].all (!movedOf got1 ·)) (reprStr (got1.map (·.kind))))
  let .ok d1 := Api.openBytes out1 | check "moves: reopen 1" false
  let s1 := Shell.App.Marks.Store.load (Shell.App.Save.readMarks d1.doc lim)
  let plan1 := Shell.App.Save.edits d1.doc (Shell.App.Save.scan d1.doc lim) s1 date2
  f := f + (← check "moves: nothing to rewrite after reopen" (!s1.dirty &&
    (match plan1 with | .ok p => p.isEmpty | .error _ => false)))
  -- move the comment, the point note and the selection note
  -- (the quad notes start at the end of their text, D29)
  f := f + (← check "moves: unmoved icons at the end of their text"
    (iconOf pb0 got1 2 == some ⟨209, 135, 223, 149⟩ &&
      iconOf pb1 got1 4 == some ⟨129, 165, 143, 179⟩ &&
      iconOf pb1 got1 5 == some ⟨99, 129, 107, 137⟩))
  let s2 := ((s1.moveNote pb0 2 61 (-53)).moveNote pb0 3 (1 / 3) (25 / 2)).moveNote pb1 4 (-19) 17
  f := f + (← check "moves: moved saved notes are changes" (s2.dirty &&
    s2.changedSaved.map (·.id) == [2, 3, 4]) (reprStr (s2.changedSaved.map (·.id))))
  let .ok (out2, got2, n2) := Shell.App.Save.build lim d1.doc s2 date2 ByteArray.empty
    | check "moves: second save" false (match Shell.App.Save.build lim d1.doc s2 date2 ByteArray.empty with
        | .error e => e | .ok _ => "")
  f := f + (← check "moves: second save is an update of the first" (out2.extract 0 out1.size == out1))
  f := f + (← check "moves: only the moved marks are written (highlight 1 with comment 2, 3, 4)"
    (n2 == 4) s!"{n2}")
  let close (a b : Option Raster.Geom.Box) : Bool :=
    Shell.App.Save.close ((a.map Shell.App.Save.boxNums).getD [])
      ((b.map Shell.App.Save.boxNums).getD [1])
  f := f + (← check "moves: read back at the new places"
    (close (iconOf pb0 got2 2) (some ⟨270, 82, 284, 96⟩) &&
     close (iconOf pb0 got2 3) (some ⟨250 + 1 / 3, 178.5, 264 + 1 / 3, 192.5⟩) &&
     close (iconOf pb1 got2 4) (some ⟨110, 182, 124, 196⟩) &&
     movedOf got2 2 && movedOf got2 4 && !movedOf got2 5)
    (reprStr (got2.map (·.kind))))
  let .ok d2 := Api.openBytes out2 | check "moves: reopen 2" false
  let s2r := Shell.App.Marks.Store.load (Shell.App.Save.readMarks d2.doc lim)
  f := f + (← check "moves: the moved comment is still the highlight's"
    (((s2r.find? 1).bind s2r.commentOf).map (·.id) == some 2))
  let rectIs (page : Nat) (n : String) (b : Raster.Geom.Box) : Bool :=
    (rawByNm d2.doc lim page n).any fun dd =>
      Dict.get? dd kRect == some (rectObj (Shell.App.Save.rectOfBox b))
  f := f + (← check "moves: /Text /Rect and popup /Rect are the icon boxes"
    (rectIs 1 "leanpdf-mark-4" ⟨110, 182, 124, 196⟩ &&
     rectIs 0 "leanpdf-mark-1-popup-2" ⟨270, 82, 284, 96⟩))
  f := f + (← check "moves: nothing to rewrite after the second reopen"
    (match Shell.App.Save.edits d2.doc (Shell.App.Save.scan d2.doc lim) s2r date2 with
     | .ok p => p.isEmpty && !s2r.dirty
     | .error _ => false))
  -- move both quad icons back to their default places
  let s3 := (s2r.moveNote pb0 2 (-61) 53).moveNote pb1 4 19 (-17)
  f := f + (← check "moves: moved back in the model" (!movedOf s3.marks.toList 2 &&
    !movedOf s3.marks.toList 4 && s3.dirty))
  match Shell.App.Save.build lim d2.doc s3 date2 ByteArray.empty with
  | .error e => f := f + (← check "moves: third save" false e)
  | .ok (out3, got3, _) =>
    f := f + (← check "moves: moved back reads back unmoved"
      (!movedOf got3 2 && !movedOf got3 4 &&
        close (iconOf pb1 got3 4) (some ⟨129, 165, 143, 179⟩)))
    match Api.openBytes out3 with
    | .error e => f := f + (← check "moves: reopen 3" false e.message)
    | .ok d3 =>
      let hlRect := (rawByNm d3.doc lim 0 "leanpdf-mark-1").bind (Dict.get? · kRect)
      f := f + (← check "moves: the popup is at the highlight's rect again" (hlRect.isSome &&
        ((rawByNm d3.doc lim 0 "leanpdf-mark-1-popup-2").bind (Dict.get? · kRect)) == hlRect))
  -- the form older builds wrote: a 20-unit icon on the pre-D26 corner, the popup at the
  -- highlight's rect
  let old : List Mark :=
    [ { page := 0, kind := .highlight, quads := [Quad.ofBox 38 114 210 136], rect := ⟨0, 0, 0, 0⟩,
        color := (1, 1, 152 / 255), id := 1, date, contents := "old comment", commentId := some 2 },
      { page := 1, kind := .note, quads := [Quad.ofBox 28 120 100 130],
        rect := ⟨100, 110, 120, 130⟩, color := (1, 1, 152 / 255), id := 3, date,
        contents := "old note" },
      { page := 1, kind := .note, quads := [Quad.ofBox 200 180 290 196],
        rect := ⟨280, 176, 300, 196⟩, color := (1, 1, 152 / 255), id := 4, date,
        contents := "old note at the edge" } ]
  match writeMarks lim d.doc old with
  | .error e => f := f + (← check "moves: old form write" false (Api.Error.message (.pdf e)))
  | .ok outO =>
    match Api.openBytes outO with
    | .error e => f := f + (← check "moves: old form reopen" false e.message)
    | .ok dO =>
      let gotO := Shell.App.Save.readMarks dO.doc lim
      let sO := Shell.App.Marks.Store.load gotO
      f := f + (← check "moves: an older file reads back unmoved"
        (gotO.length == 4 && !movedOf gotO 2 && !movedOf gotO 3 &&
          ((sO.find? 1).bind sO.commentOf).map (·.id) == some 2) (reprStr (gotO.map (·.kind))))
      -- an older 20-unit icon is never a dragged place, also when clamped at the page edge
      f := f + (← check "moves: an older edge icon reads back unmoved" (!movedOf gotO 4))
      -- D26(c), D28 (4): the first save moves the older selection notes (3, 4) to the end of
      -- their text; the highlight with its unmoved comment is left as it is
      f := f + (← check "moves: an older file migrates its selection notes to the end of their text"
        (match Shell.App.Save.edits dO.doc (Shell.App.Save.scan dO.doc lim) sO date2 with
         | .ok p => p.written == [3, 4] && p.gone.isEmpty
         | .error _ => false))
  return f

/-- Pixels of `after` that differ from `before` inside and outside the page box
`[x0, x1] × [y0, y1]` grown by one pixel, at 2 pixels per point on a page `ph` points high. -/
def changedPixels (before after : Rgb) (ph x0 y0 x1 y1 : Nat) : Nat × Nat := Id.run do
  let mut inside := 0
  let mut outside := 0
  for y in [0:after.h] do
    for x in [0:after.w] do
      if (List.range 3).any fun c => before.at x y c != after.at x y c then
        if 2 * x0 ≤ x + 1 && x ≤ 2 * x1 && 2 * (ph - y1) ≤ y + 1 && y ≤ 2 * (ph - y0) then
          inside := inside + 1
        else outside := outside + 1
  return (inside, outside)

/-- **Icons of other sides than the glyph's 14 units** (task 28.7b, D28 (4)): notes on lines 10,
34/3 and 20 units high are saved with `/Rect`s of side 8, 136/15 (rounded outwards to 1/1000)
and 14, all with the glyph's `/BBox [0 0 14 14]` and the identity `/Matrix`, which §12.5.5 maps
onto the `/Rect`; we paint a page with the 8-unit icon alone inside that `/Rect` only, and
`mutool` paints it from the `/Rect`'s upper-left corner. Then two notes at the same end of text, the first dragged away: the file reads
back with the first dragged, the second not, both at their places, and nothing to rewrite. -/
def runSides : IO Nat := do
  let lim := Limits.default
  let bytes ← IO.FS.readBinFile fixture
  let .ok d := Api.openBytes bytes | check "sides: open" false
  let mut f := 0
  let some pb1 := Shell.App.Save.pageBox d.doc 1 | check "sides: page box" false
  let add (s : Shell.App.Marks.Store) (t : String) (b : Raster.Geom.Box) :=
    (s.addNote 1 .green t (.quads [b] none)).1
  let one := add {} "eight" ⟨28, 40, 100, 50⟩
  let three := add (add one "nine" ⟨28, 20, 100, 20 + 34 / 3⟩) "fourteen" ⟨28, 60, 100, 80⟩
  let .ok (out, got, _) := Shell.App.Save.build lim d.doc three date ByteArray.empty
    | check "sides: save" false
  f := f + (← check "sides: read back unmoved" (got.length == 3 && got.all (!·.iconMoved)))
  let .ok d1 := Api.openBytes out | check "sides: reopen" false
  for (n, r) in [("leanpdf-mark-1", (⟨99, 49, 107, 57⟩ : Raster.Geom.Box)),
      ("leanpdf-mark-2", ⟨99, 30333 / 1000, 108067 / 1000, 39400 / 1000⟩),
      ("leanpdf-mark-3", ⟨99, 79, 113, 93⟩)] do
    let some nd := rawByNm d1.doc lim 1 n | f := f + (← check s!"sides: {n}" false)
    f := f + (← check s!"sides: /Rect of {n}"
      (Dict.get? nd kRect == some (rectObj (Shell.App.Save.rectOfBox r)))
      (reprStr (Dict.get? nd kRect)))
    f := f + (← check s!"sides: /BBox and /Matrix of {n}"
      ((apStream d1.doc lim nd).any fun s =>
        Dict.get? s.dict (nm "BBox") == some (.array [.int 0, .int 0, .int 14, .int 14]) &&
          Dict.get? s.dict (nm "Matrix") == some identity))
  -- painted inside the 8-unit /Rect only
  let .ok (outOne, _, _) := Shell.App.Save.build lim d.doc one date ByteArray.empty
    | check "sides: save one" false
  match ours bytes 1, ours outOne 1 with
  | some b, some a =>
    let (i, o) := changedPixels b a 200 99 49 107 57
    let (n, green, _, _) := stats a 2 200 99 49 107 57 (83, 255, 188) 0
    f := f + (← check "sides: the 8-unit icon is painted in its /Rect only"
      (o == 0 && i * 4 ≥ n * 3) s!"{i} pixels inside of {n}, {o} outside")
    f := f + (← check "sides: in its colour" (green * 6 ≥ n) s!"{green}/{n}")
  | _, _ => f := f + (← check "sides: our render" false)
  -- MuPDF (1.28.6) does not scale a `/Text` appearance to `/Rect`, whatever the `/Matrix`: it
  -- draws the 14-unit glyph at the `/Rect`'s upper-left corner. So only that place is checked.
  let (path, tmp) ← place "annots-sides.pdf" outOne
  match ← mutool fixture 1, ← mutool path 1 with
  | some b, some a =>
    let (i, o) := changedPixels b a 200 99 43 113 57
    f := f + (← check "sides, mutool: the icon is painted from its /Rect's upper-left corner"
      (o == 0 && i > 0) s!"{i} pixels inside, {o} outside")
  | _, _ => pure ()
  if tmp then IO.FS.removeFile path
  -- two notes at the same end of text, the first dragged away
  let two := (add (add {} "first" ⟨28, 40, 100, 50⟩) "second" ⟨28, 40, 100, 50⟩).moveNote pb1 1 60 40
  let .ok (outT, _, _) := Shell.App.Save.build lim d.doc two date ByteArray.empty
    | check "sides: save two" false
  let .ok dT := Api.openBytes outT | check "sides: reopen two" false
  let back := Shell.App.Save.readStore dT.doc lim
  f := f + (← check "sides: the first dragged, the second not, both in place"
    (movedOf back.marks.toList 1 && !movedOf back.marks.toList 2 && !back.dirty &&
      [back.icons pb1 1, back.screenIcons pb1 1].all fun ic =>
        ic.get? 1 == some ⟨159, 89, 167, 97⟩ && ic.get? 2 == some ⟨99, 49, 107, 57⟩)
    (reprStr (back.marks.map (·.kind))))
  f := f + (← check "sides: nothing to rewrite"
    (match Shell.App.Save.edits dT.doc (Shell.App.Save.scan dT.doc lim) back date2 with
     | .ok p => p.isEmpty
     | .error _ => false))
  return f

/-- **Files of earlier builds with 14-unit icons** (task 28.7b): two notes at the end of one
10-unit line of page 2, saved at (a) the Phase 16 place right of the quad, (b) D26's margin
places, (c) the same with the first note dragged away, and (d) one Phase 16 note with one
dragged. Only the dragged ones read back as dragged; until the next save every icon is drawn and
hit at its `/Rect`; the next save (which checks itself, `Save.sameMark`) puts the unmoved ones
at the end of their text and the dragged ones, with their own side, at the same corner; the
file then reads back the same and has nothing to rewrite. -/
def runEarlier : IO Nat := do
  let lim := Limits.default
  let bytes ← IO.FS.readBinFile fixture
  let .ok d := Api.openBytes bytes | check "earlier: open" false
  let mut f := 0
  let some pb1 := Shell.App.Save.pageBox d.doc 1 | check "earlier: page box" false
  let first : Raster.Geom.Box := ⟨99, 129, 107, 137⟩
  let cases : List (String × Raster.Geom.Box × Raster.Geom.Box × List Nat ×
      Raster.Geom.Box × Raster.Geom.Box) :=
    [("Phase 16", ⟨100, 116, 114, 130⟩, ⟨100, 116, 114, 130⟩, [], first, ⟨107, 129, 115, 137⟩),
     ("D26", ⟨282, 116, 296, 130⟩, ⟨282, 102, 296, 116⟩, [], first, ⟨107, 129, 115, 137⟩),
     ("D26, first dragged", ⟨150, 50, 164, 64⟩, ⟨282, 116, 296, 130⟩, [1],
       ⟨150, 56, 158, 64⟩, first),
     ("Phase 16, second dragged", ⟨100, 116, 114, 130⟩, ⟨150, 50, 164, 64⟩, [2],
       first, ⟨150, 56, 158, 64⟩)]
  for (name, r1, r2, dragged, n1, n2) in cases do
    let note (id : Nat) (r : Raster.Geom.Box) : Mark :=
      { page := 1, kind := .note, quads := [Quad.ofBox 28 120 100 130],
        rect := Shell.App.Save.rectOfBox r, color := (1, 1, 152 / 255), id, date,
        contents := s!"note {id}" }
    let .ok old := writeMarks lim d.doc [note 1 r1, note 2 r2]
      | f := f + (← check s!"earlier, {name}: write" false)
    let .ok dO := Api.openBytes old | f := f + (← check s!"earlier, {name}: reopen" false)
    let s := Shell.App.Save.readStore dO.doc lim
    let draggedOf (s : Shell.App.Marks.Store) := (s.marks.toList.filter (·.iconMoved)).map (·.id)
    f := f + (← check s!"earlier, {name}: the dragged icons" (draggedOf s == dragged && !s.dirty)
      (reprStr (s.marks.map (·.kind))))
    let screen := s.screenIcons pb1 1
    f := f + (← check s!"earlier, {name}: drawn and hit at /Rect"
      (screen.get? 1 == some r1 && screen.get? 2 == some r2 &&
        (s.hitAt pb1 1 ⟨r2.urx - 1, r2.lly + 1⟩) == some 2))
    match Shell.App.Save.build lim dO.doc s date2 ByteArray.empty with
    | .error e => f := f + (← check s!"earlier, {name}: next save" false e)
    | .ok (out, _, n) =>
      let .ok dN := Api.openBytes out | f := f + (← check s!"earlier, {name}: reopen 2" false)
      let s' := Shell.App.Save.readStore dN.doc lim
      f := f + (← check s!"earlier, {name}: places after the next save"
        (n == 2 && draggedOf s' == dragged && s'.savedRects.get? 1 == some n1 &&
          s'.savedRects.get? 2 == some n2) (reprStr (s'.savedRects.toList.map (·.2))))
      f := f + (← check s!"earlier, {name}: then nothing to rewrite"
        (match Shell.App.Save.edits dN.doc (Shell.App.Save.scan dN.doc lim) s' date2 with
         | .ok p => p.isEmpty
         | .error _ => false))
  return f

/-- Encrypted variants of the fixture (task 9.5f; `SRC/TEST/fixtures-write/encrypted/`,
`generate.py`): RC4-40, RC4-128, AES-128, AES-256, and AES-256 with an xref stream. -/
def encFixtures : List String :=
  ["rc4-40.pdf", "rc4-128.pdf", "aes-128.pdf", "aes-256.pdf", "aes-256-objstm.pdf"]

/-- One encrypted fixture (task 9.5f): the fixture's marks are written with `writeMarks`; the
result reopens strictly with the same file key, reads back exactly as the unencrypted
fixture (`readBack`: `/Contents` incl. UTF-16, appearance streams, …), renders the
highlight (ours and `mutool`), passes `qpdf --check`; the update holds none of the new
strings or appearance-stream data in the clear; a second update on top works. -/
def runEncrypted (name : String) : IO Nat := do
  let lim := Limits.default
  let path : System.FilePath := "SRC" / "TEST" / "fixtures-write" / "encrypted" / name
  let bytes ← IO.FS.readBinFile path
  let ctx := s!"encrypted {name}"
  match Api.openBytes bytes with
  | .error e => check s!"{ctx}: open" false e.message
  | .ok d =>
    let mut f := 0
    f := f + (← check s!"{ctx}: original is encrypted" d.doc.file.crypt.isSome)
    match writeMarks lim d.doc marks with
    | .error e => return f + (← check s!"{ctx}: writeMarks" false (Api.Error.message (.pdf e)))
    | .ok out =>
      f := f + (← check s!"{ctx}: original is a prefix" (out.extract 0 bytes.size == bytes))
      let upd := (out.extract bytes.size out.size).toList
      f := f + (← check s!"{ctx}: no plaintext /NM in the update"
        (!contains upd (ascii "leanpdf-mark")))
      f := f + (← check s!"{ctx}: no plaintext /M date in the update"
        (!contains upd (ascii "D:2026")))
      f := f + (← check s!"{ctx}: no plaintext appearance stream in the update"
        (!contains upd (ascii "38. 136. m")))
      f := f + (← check s!"{ctx}: /Encrypt kept in the new trailer"
        (contains upd (ascii "/Encrypt")))
      match Open.openFile lim out with
      | .ok od => f := f + (← check s!"{ctx}: same file key after reopen"
          (match od.crypt, d.doc.file.crypt with
            | some a, some b => a.fileKey.data == b.fileKey.data
            | _, _ => false))
      | .error _ => f := f + (← check s!"{ctx}: strict reopen" false)
      let rb ← readBack out
      if rb > 0 then IO.println s!"  ({ctx}: {rb} read-back failure(s) above)"
      f := f + rb
      match ours bytes 0, ours out 0 with
      | some b, some a => f := f + (← renderChecks s!"{ctx} ours" b a)
      | _, _ => f := f + (← check s!"{ctx}: our render" false)
      f := f + (← external s!"annots-enc-{name}" path out true)
      f := f + (← runEdits s!"enc-{name}" path out true)
      f := f + (← runEditors s!"enc-{name}" path true)
      match Api.openBytes out with
      | .ok d2 =>
        let more : List Mark :=
          [{ page := 1, kind := .note, quads := [], rect := ⟨10, 10, 30, 30⟩,
             color := (1, 79 / 255, 95 / 255), id := 6, date := date,
             contents := "zweite Sicherung ✓" }]
        match writeMarks lim d2.doc more with
        | .ok out2 =>
          match Api.openBytes out2 with
          | .ok d3 => match Api.pageAnnotations d3 1 with
            | .ok as => f := f + (← check s!"{ctx}: second update read back"
                ((as.filterMap (·.name)) == ["leanpdf-mark-4", "leanpdf-mark-5",
                  "leanpdf-mark-6"] &&
                  (as.find? (·.name == some "leanpdf-mark-6")).bind (·.contents) ==
                    some "zweite Sicherung ✓") (toString (as.filterMap (·.name))))
            | .error _ => f := f + (← check s!"{ctx}: second update annotations" false)
          | .error e => f := f + (← check s!"{ctx}: second update reopen" false e.message)
          f := f + (← external s!"annots-enc2-{name}" path out2 false)
        | .error e =>
          f := f + (← check s!"{ctx}: second update" false (Api.Error.message (.pdf e)))
      | .error e => f := f + (← check s!"{ctx}: reopen for second update" false e.message)
      return f

-- #11: write the old standalone selection note, without its matching highlight.
-- The first save must move even an unedited note (to the end of its text, D29). The second must be a no-op.
open LeanPdf.Shell.App in
private def legacySelection (doc : Doc.Doc) : IO Nat := do
  let lim := Limits.default
  let .ok old := writeMarks lim doc (marks.filter (·.id == 4))
    | return ← check "legacy selection fixture" false
  let .ok before := Api.openBytes old | return ← check "legacy selection reopen" false
  let some pb := Save.pageBox before.doc 1 | return ← check "legacy page" false
  let store := Save.readStore before.doc lim
  let mut f ← check "legacy selection hit at stored /Rect"
    (store.hitAt pb 1 ⟨142, 156⟩ == some 4 && !store.dirty)
  let .ok (saved, _, count) := Save.build lim before.doc store date2 ByteArray.empty
    | return f + (← check "legacy selection resave" false)
  let .ok after := Api.openBytes saved | return f + (← check "selection reopen" false)
  let moved := Save.readStore after.doc lim
  f := f + (← check "selection /Rect migrated to the end of its text" (count == 1 &&
    -- 1 unit into the upper-right corner of the quad ⟨28, 146, 130, 166⟩, 14 units (4/5 of 20 is more);
    -- (148, 165) was on the 20-unit icon only
    moved.savedRects.get? 4 == some ⟨129, 165, 143, 179⟩ &&
    moved.hitAt pb 1 ⟨136, 172⟩ == some 4 && store.hitAt pb 1 ⟨148, 165⟩ == some 4 &&
    moved.hitAt pb 1 ⟨148, 165⟩ == none))
  let .ok (again, _, n) := Save.build lim after.doc moved date2 ByteArray.empty
    | return f + (← check "migrated selection resave" false)
  return f + (← check "migrated selection unchanged" (n == 0 && again == saved))

/-! ## Dangling references and the first new number (task 13.44) -/

/-- Zero-padded ten-digit offset of a classic xref row. -/
def pad10 (n : Nat) : String :=
  let s := toString n
  String.ofList (List.replicate (10 - s.length) '0') ++ s

/-- A classic one-revision PDF with objects `1 …` (`objs`), `/Root 1 0 R`. -/
def mkPdf (objs : List String) : ByteArray := Id.run do
  let mut out := "%PDF-1.7\n"
  let mut offs : Array Nat := #[]
  for (o, i) in objs.zip (List.range objs.length) do
    offs := offs.push out.utf8ByteSize
    out := out ++ s!"{i + 1} 0 obj\n{o}\nendobj\n"
  let x := out.utf8ByteSize
  out := out ++ s!"xref\n0 {objs.length + 1}\n0000000000 65535 f\r\n"
  for off in offs do
    out := out ++ s!"{pad10 off} 00000 n\r\n"
  out := out ++ s!"trailer\n<< /Size {objs.length + 1} /Root 1 0 R >>\nstartxref\n{x}\n%%EOF\n"
  return out.toUTF8

/-- `n` highlights on page `page`, ids from 1, each a 40 × 10 box in a grid. -/
def manyHighlights (page n : Nat) : List Mark :=
  (List.range n).map fun i =>
    let x : Rat := 20 + 45 * (i % 10 : Nat)
    let y : Rat := 20 + 15 * (i / 10 : Nat)
    { page, kind := .highlight, quads := [Quad.ofBox x y (x + 40) (y + 10)],
      rect := ⟨0, 0, 0, 0⟩, color := (1, 1, 0), id := i + 1, date := date }

/-- One host with dangling references (task 13.44): `firstNew` is `want`; `writeMarks` of
`n` highlights on page 0 succeeds, the result reopens strictly (not repaired) with the dangling
numbers `dangling` still undefined (`null`), its page count is the original's, and the `n`
marks read back by name and through `Save.readMarks`. -/
def freshHost (ctx : String) (bytes : ByteArray) (want n : Nat) (dangling : List Nat) :
    IO Nat := do
  let lim := Limits.default
  match Api.openBytes bytes { limits := lim, allowRepair := false } with
  | .error e => check s!"{ctx}: strict open" false e.message
  | .ok d =>
    let mut f := 0
    let fn := Write.Incremental.firstNew d.doc
    f := f + (← check s!"{ctx}: firstNew" (fn == want) s!"{fn} (/Size {d.doc.file.trailer.size})")
    match writeMarks lim d.doc (manyHighlights 0 n) with
    | .error e =>
      return f + (← check s!"{ctx}: writeMarks of {n} highlights" false
        (Api.Error.message (.pdf e)))
    | .ok out =>
      f := f + (← check s!"{ctx}: original is a prefix" (out.extract 0 bytes.size == bytes))
      match Open.openFile lim out with
      | .error e => f := f + (← check s!"{ctx}: strict reopen" false (Api.Error.message (.pdf e)))
      | .ok od =>
        f := f + (← check s!"{ctx}: reopen not repaired" (!od.repaired))
        f := f + (← check s!"{ctx}: dangling references stay undefined"
          (dangling.all fun k => match od.getObject lim k 0 with
            | .ok (.obj .null) => true
            | _ => false))
        f := f + (← check s!"{ctx}: new /Size above every new number"
          (od.trailer.size ≥ want + 2 * n))
      match Api.openBytes out { limits := lim, allowRepair := false } with
      | .error e => f := f + (← check s!"{ctx}: Api reopen" false e.message)
      | .ok d2 =>
        f := f + (← check s!"{ctx}: page count kept" (d2.pageCount == d.pageCount)
          s!"{d2.pageCount} vs {d.pageCount}")
        match Api.pageAnnotations d2 0 with
        | .ok as =>
          let ours := as.filterMap (·.name) |>.filter (·.startsWith nmPrefix)
          f := f + (← check s!"{ctx}: {n} marks read back" (ours.length == n)
            s!"{ours.length}")
        | .error e => f := f + (← check s!"{ctx}: pageAnnotations" false e.message)
        f := f + (← check s!"{ctx}: Save.readMarks gives the {n} marks"
          ((Shell.App.Save.readMarks d2.doc lim).length == n))
      return f

/-- `tree.pdf` through the viewer's save flow (`Save.build`, which reopens strictly and reads
the marks back): 45 highlights on page 0, the number whose new objects reached the dangling
kid `99 0 R` before task 13.44. -/
def treeSave : IO Nat := do
  let lim := Limits.default
  let bytes ← IO.FS.readBinFile ("SRC" / "TEST" / "golden" / "pages" / "tree.pdf")
  match Api.openBytes bytes with
  | .error e => check "tree.pdf save: open" false e.message
  | .ok d =>
    let s := (List.range 45).foldl (init := ({} : Shell.App.Marks.Store)) fun s i =>
      let x : Rat := 20 + 45 * (i % 10 : Nat)
      let y : Rat := 20 + 15 * (i / 10 : Nat)
      match s.addHighlight 0 .yellow [⟨x, y, x + 40, y + 10⟩] with
      | some (s', _) => s'
      | none => s
    match Shell.App.Save.build lim d.doc s "D:20261205120000Z" .empty with
    | .error e => check "tree.pdf: Save.build of 45 highlights" false e
    | .ok (out, got, _) =>
      let ok := match Open.openFile lim out with
        | .ok od => !od.repaired
        | .error _ => false
      return (← check "tree.pdf: Save.build result reopens strictly" ok) +
        (← check "tree.pdf: Save.build reads the 45 highlights back" (got.length == 45)
          s!"{got.length}")

/-- **Task 13.44**: new object numbers start above every number the original defines or
refers to. `tree.pdf` (`/Size 11`, a dangling page-tree kid `99 0 R`) takes 45 and 60
highlights (`writeMarks`) and a 45-highlight save (`Save.build`); synthetic hosts with
dangling references to high numbers — in the page tree (`500 0 R`) and the catalog
(`700 0 R`), 250 highlights (whose 500 new objects would cover 500 when numbered from
`/Size`); and in a content stream's dictionary (`900 0 R`). -/
def runFresh : IO Nat := do
  let tree ← IO.FS.readBinFile ("SRC" / "TEST" / "golden" / "pages" / "tree.pdf")
  let mut f := 0
  f := f + (← freshHost "tree.pdf, 45" tree 100 45 [99])
  f := f + (← freshHost "tree.pdf, 60" tree 100 60 [99])
  f := f + (← treeSave)
  let page := "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] >>"
  let high := mkPdf ["<< /Type /Catalog /Pages 2 0 R /Extra 700 0 R >>",
    "<< /Type /Pages /Kids [3 0 R 500 0 R] /Count 2 >>", page]
  f := f + (← freshHost "dangling 500/700" high 701 250 [500, 700])
  let inStream := mkPdf ["<< /Type /Catalog /Pages 2 0 R >>",
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
    "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R >>",
    "<< /Length 7 /X 900 0 R >>\nstream\n0 0 m S\nendstream"]
  f := f + (← freshHost "dangling 900 in a stream dictionary" inStream 901 3 [900])
  return f

/-! ## The readers' annotation cap (task 13.42) -/

/-- A one-page host whose page holds `n` annotations: `n` references to one `/Square`. -/
def capHost (n : Nat) : ByteArray :=
  let refs := " ".intercalate (List.replicate n "4 0 R")
  mkPdf ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
    s!"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Annots [{refs}] >>",
    "<< /Type /Annot /Subtype /Square /Rect [10 10 20 20] >>"]

/-- Whether a write was refused by the cap (`Error.limitExceeded .objects`, rule A16). -/
def capRefused (r : Except Error ByteArray) : Bool :=
  match r with
  | .error (.limitExceeded .objects) => true
  | _ => false

/-- **Task 13.42**: a page at `Annot.maxAnnots - 1` accepts one mark and refuses the next —
the writer (`writeMarks`, `writeEdits`, `capProblem`) and the viewer's save (`Save.build`). -/
def runCap : IO Nat := do
  let lim := Limits.default
  let cap := Annot.maxAnnots
  let bytes := capHost (cap - 1)
  let mut f := 0
  match Api.openBytes bytes { limits := lim, allowRepair := false } with
  | .error e => return (← check "cap host: strict open" false e.message)
  | .ok d =>
    let hs := manyHighlights 0 2
    let (h1, h2) := (hs.headD default, hs.getLastD default)
    let withComment := { h1 with contents := "a comment" }
    f := f + (← check "cap: the host page holds cap - 1 annotations"
      (match Api.pageAnnotations d 0 with
       | .ok as => as.length == cap - 1
       | .error _ => false))
    f := f + (← check "cap: two highlights on the host are refused"
      (capRefused (writeMarks lim d.doc [h1, h2])))
    f := f + (← check "cap: a highlight with a comment (two dictionaries) is refused"
      (capRefused (writeMarks lim d.doc [withComment])))
    f := f + (← check "cap: capProblem names page index 0 and the count cap + 1"
      (match build d.doc [h1, h2] with
       | .ok (ms, _) =>
         capProblem lim d.doc (ms.map Write.Incremental.PageEdit.ofMarks) == some (0, cap + 1)
       | .error _ => false))
    match writeMarks lim d.doc [h1] with
    | .error e =>
      f := f + (← check "cap: one highlight at cap - 1 is written" false
        (Api.Error.message (.pdf e)))
    | .ok out =>
      f := f + (← check "cap: one highlight at cap - 1: original is a prefix"
        (out.extract 0 bytes.size == bytes))
      match Api.openBytes out { limits := lim, allowRepair := false } with
      | .error e => f := f + (← check "cap: strict reopen" false e.message)
      | .ok d2 =>
        f := f + (← check "cap: the mark reads back among cap annotations"
          (match Api.pageAnnotations d2 0 with
           | .ok as => as.length == cap && (as.filterMap (·.name)).contains (nmOf h1.id)
           | .error _ => false))
        f := f + (← check "cap: Save.readMarks reads the mark"
          ((Shell.App.Save.readMarks d2.doc lim).length == 1))
        f := f + (← check "cap: the next highlight on the written file is refused"
          (capRefused (writeMarks lim d2.doc [{ h2 with id := 3 }])))
        match refByNm d2.doc lim 0 (nmOf h1.id) with
        | none => f := f + (← check "cap: the mark's reference" false)
        | some (ref, _) =>
          let swap : EditSet := { adds := [{ h2 with id := 3 }], removes := removeMark 0 ref none }
          let more : EditSet := { swap with adds := [{ h2 with id := 3 }, { h2 with id := 4 }] }
          f := f + (← check "cap: remove one, add one at the cap is written (writeEdits)"
            (match writeEdits lim d2.doc swap with
             | .ok out2 => match Api.openBytes out2 { limits := lim, allowRepair := false } with
               | .ok d3 => match Api.pageAnnotations d3 0 with
                 | .ok as => as.length == cap && (as.filterMap (·.name)).contains (nmOf 3) &&
                     !(as.filterMap (·.name)).contains (nmOf h1.id)
                 | .error _ => false
               | .error _ => false
             | .error _ => false))
          f := f + (← check "cap: remove one, add two is refused (writeEdits)"
            (capRefused (writeEdits lim d2.doc more)))
          f := f + (← check "cap: editCapProblem of the refused edit set"
            (editCapProblem lim d2.doc more == some (0, cap + 1)))
    -- the viewer's save flow
    let store (n : Nat) : Shell.App.Marks.Store :=
      (List.range n).foldl (init := {}) fun s (i : Nat) =>
        match s.addHighlight 0 .yellow [⟨20 + 45 * (i : Rat), 20, 60 + 45 * (i : Rat), 30⟩] with
        | some (s', _) => s'
        | none => s
    f := f + (← check "cap: Save.build of one highlight at cap - 1"
      (match Shell.App.Save.build lim d.doc (store 1) date .empty with
       | .ok (_, got, k) => got.length == 1 && k == 1
       | .error _ => false))
    match Shell.App.Save.build lim d.doc (store 2) date .empty with
    | .ok _ => f := f + (← check "cap: Save.build of two highlights is refused" false)
    | .error e =>
      f := f + (← check "cap: Save.build of two highlights is refused with capText"
        (e == capText 0 (cap + 1)) e)
    return f

/-- **Two highlights on one text, and a comment** (task 29.8d; see the module doc). -/
def runShared : IO Nat := do
  let lim := Limits.default
  let bytes ← IO.FS.readBinFile fixture
  let .ok d := Api.openBytes bytes | check "shared: open" false
  let mut f := 0
  let q : List Raster.Geom.Box := [⟨38, 114, 210, 136⟩]
  let save (d : Api.Document) (s : Shell.App.Marks.Store) :
      Except String (Api.Document × Shell.App.Marks.Store) := do
    let (out, _, _) ← Shell.App.Save.build lim d.doc s date .empty
    match Api.openBytes out { allowRepair := false } with
    | .ok d' => return (d', Shell.App.Save.readStore d'.doc lim)
    | .error e => throw e.message
  -- The marks: id, colour, text, and the ids of the highlights that have a comment.
  let seen (s : Shell.App.Marks.Store) : List (Nat × String × String) :=
    s.marks.toList.map fun m => (m.id, m.color.name, m.text)
  let owners (s : Shell.App.Marks.Store) : List (Nat × Nat) := s.marks.toList.filterMap fun m =>
    (s.commentOf m).map fun c => (m.id, c.id)
  let popups (d : Api.Document) : List String := [1, 2, 4].flatMap fun h =>
    [3, 5].map (s!"leanpdf-mark-{h}-popup-{·}") |>.filter fun n => (rawByNm d.doc lim 0 n).isSome
  let clean (d : Api.Document) (s : Shell.App.Marks.Store) : Bool := !s.dirty &&
    (match Shell.App.Save.edits d.doc (Shell.App.Save.scan d.doc lim) s date2 with
      | .ok p => p.isEmpty
      | .error _ => false)
  let one := (({} : Shell.App.Marks.Store).add 0 .yellow (.highlight q)).1
  let both := (one.add 0 .green (.highlight q)).1
  let s := (both.addNote 0 .yellow "shared" (.quads q none)).1
  let all := [(1, "yellow", ""), (2, "green", ""), (3, "yellow", "shared")]
  f := f + (← check "shared: the first highlight has the comment" (owners s == [(1, 3)] && seen s == all))
  match save d s with
  | .error e => f := f + (← check "shared: save" false e)
  | .ok (d1, s1) =>
    let ms := s1.marks.toList
    f := f + (← check "shared: reads back once, the first one's comment"
      (ms.length == 3 && all.all (seen s1).contains && owners s1 == [(1, 3)] &&
        popups d1 == ["leanpdf-mark-1-popup-3"] && clean d1 s1) (reprStr (seen s1)))
    -- The first highlight goes: the comment is the second one's, also in the preview and the file.
    let s2 := s1.removeWithComment 1
    let left := [(2, "green", ""), (3, "green", "shared")]
    f := f + (← check "shared: the comment stays with the second highlight"
      (owners s2 == [(2, 3)] && left.all (seen s2).contains && s2.marks.size == 2 &&
        s2.deletedSaved == [1]))
    match Shell.App.Save.preview lim d1.doc s2 date2 with
    | .ok (some p) => f := f + (← check "shared: the preview has the comment in the second highlight"
        ((rawByNm p lim 0 "leanpdf-mark-2-popup-3").isSome && (rawByNm p lim 0 "leanpdf-mark-1").isNone))
    | .ok none => f := f + (← check "shared: there is a preview" false)
    | .error e => f := f + (← check "shared: preview" false e)
    match save d1 s2 with
    | .error e => f := f + (← check "shared: save without the first highlight" false e)
    | .ok (d2, s3) =>
      f := f + (← check "shared: the comment reads back in the second highlight"
        (seen s3 == left && owners s3 == [(2, 3)] && popups d2 == ["leanpdf-mark-2-popup-3"] &&
          clean d2 s3) (reprStr (seen s3)))
      f := f + (← check "shared: the comment goes with the last highlight"
        ((s3.removeWithComment 2).marks.isEmpty))
    -- Undo of the deletion: as in the file.
    let h := (Shell.App.Marks.History.start s1.marks).record s2.marks
    f := f + (← check "shared: undo gives the comment back to the first"
      (match h.undo s2 with | some (_, u) => owners u == [(1, 3)] && clean d1 u | none => false))
    -- The second highlight goes: the comment stays where it is.
    match save d1 (s1.removeWithComment 2) with
    | .error e => f := f + (← check "shared: save without the second highlight" false e)
    | .ok (d2, s3) => f := f + (← check "shared: without the second highlight"
        (seen s3 == [(1, "yellow", ""), (3, "yellow", "shared")] && clean d2 s3) (reprStr (seen s3)))
  -- A file saved with one highlight and its comment, as earlier builds write it; then a second
  -- highlight on the same text.
  match save d (one.addNote 0 .yellow "shared" (.quads q none)).1 with
  | .error e => f := f + (← check "shared: earlier file" false e)
  | .ok (d1, s1) =>
    match save d1 (s1.add 0 .green (.highlight q)).1 with
    | .error e => f := f + (← check "shared: a second highlight on a saved one" false e)
    | .ok (d2, s2) => f := f + (← check "shared: the saved highlight keeps its comment"
        (owners s2 == [(1, 2)] && s2.marks.size == 3 && clean d2 s2) (reprStr (seen s2)))
  -- Files in which both highlights have a comment, their own (`some 5`) or the same one: no text is
  -- lost, and an edit can be saved.
  for (what, cid, text) in [("two comments", 5, "other"), ("one comment twice", 3, "shared")] do
    let hl (id cid : Nat) (text : String) : Mark :=
      { page := 0, kind := .highlight, quads := [Quad.ofBox 38 114 210 136], rect := ⟨0, 0, 0, 0⟩,
        color := (1, 1, 152 / 255), id, date, contents := text, commentId := some cid }
    match writeMarks lim d.doc [hl 1 3 "shared", hl 2 cid text] with
    | .error e => f := f + (← check s!"shared: {what}: write" false (Api.Error.message (.pdf e)))
    | .ok out =>
      let .ok d1 := Api.openBytes out | f := f + (← check s!"shared: {what}: open" false); continue
      let s1 := Shell.App.Save.readStore d1.doc lim
      match save d1 (s1.recolor 2 .red) with
      | .error e => f := f + (← check s!"shared: {what}: save" false e)
      | .ok (d2, s2) =>
        f := f + (← check s!"shared: {what}: both texts are still there"
          (["shared", text].all fun t => s2.marks.any (·.text == t)) (reprStr (seen s2)))
        -- It is the one that the file has in the first highlight, before and after (task 29.11a).
        f := f + (← check s!"shared: {what}: the first highlight has its own comment"
          (owners s1 == [(1, 3)] && owners s2 == [(1, 3)] && !s2.dirty) (reprStr (owners s1, owners s2)))
        match save d2 (s2.recolor 2 .blue) with
        | .error e => f := f + (← check s!"shared: {what}: second save" false e)
        | .ok (_, s3) => f := f + (← check s!"shared: {what}: both texts after a second save"
            (s3.marks.size == s2.marks.size && owners s3 == [(1, 3)] &&
              (["shared", text].all fun t => s3.marks.any (·.text == t))))
  return f

/-! ### Pages that another program changed (task 29.11a) -/

/-- The quads of the marks of `runOverCap` and `runKept`. -/
def textQuads : List Raster.Geom.Box := [⟨38, 114, 210, 136⟩]

/-- Saves `s` into `d` and reads the file back. -/
def saveInto (d : Api.Document) (s : Shell.App.Marks.Store) :
    Except String (Api.Document × Shell.App.Marks.Store) := do
  let (out, _, _) ← Shell.App.Save.build Limits.default d.doc s date .empty
  match Api.openBytes out { allowRepair := false } with
  | .ok d' => return (d', Shell.App.Save.readStore d'.doc Limits.default)
  | .error e => throw e.message

/-- What another program does to `d`: annotations added to and removed from page 0, objects written
anew. -/
def otherProgram (d : Api.Document) (add : List Dict) (remove : List (Nat × Nat) := [])
    (objects : List Write.Incremental.Supersede := []) : Except String Api.Document := do
  let out ← (Write.Incremental.writeUpdate Limits.default d.doc
    (if add.isEmpty && remove.isEmpty then [] else [⟨0, remove, add⟩]) objects).mapError
      fun e => Api.Error.message (.pdf e)
  (Api.openBytes out { allowRepair := false }).mapError (·.message)

/-- An annotation dictionary of another program. -/
def otherAnnot (subtype : String) (rest : Dict := []) : Dict :=
  [(nm "Type", .name (nm "Annot")), (nm "Subtype", .name (nm subtype)),
    (nm "Rect", .array [.int 300, .int 1, .int 400, .int 90])] ++ rest

/-- Our entry with mark id `id` in the file. -/
def entryIn (d : Api.Document) (id : Nat) : Except String Shell.App.Save.Entry :=
  match (Shell.App.Save.scan d.doc Limits.default).find? (·.mark.id == id) with
  | some e => .ok e
  | none => .error s!"no mark {id} in the file"

/-- A dictionary object of the file. -/
def dictAt (d : Api.Document) (r : Nat × Nat) : Except String Dict :=
  match d.doc.getObjectC Limits.default r.1 r.2 with
  | .ok (.obj (.dict x)) => .ok x
  | _ => .error s!"object {r.1} is no dictionary"

/-- The highlights that have a comment, with its id. -/
def commentOwners (s : Shell.App.Marks.Store) : List (Nat × Nat) :=
  s.marks.toList.filterMap fun m => (s.commentOf m).map fun c => (m.id, c.id)

/-- **Pages over the cap and popups of other programs** (task 29.11a; see the module doc). -/
def runOverCap : IO Nat := do
  let bytes ← IO.FS.readBinFile fixture
  let .ok d := Api.openBytes bytes | check "over the cap: open" false
  let mut f := 0
  let q := textQuads
  let cap := Annot.maxAnnots
  let one := (({} : Shell.App.Marks.Store).add 0 .yellow (.highlight q)).1
  let two := (one.add 0 .green (.highlight q)).1
  let note (s : Shell.App.Marks.Store) (t : String) := (s.addNote 0 .yellow t (.quads q none)).1
  let more (s : Shell.App.Marks.Store) (k : Nat) := (List.range k).foldl
    (fun s (i : Nat) => (s.add 0 .red (.highlight [⟨10 + i, 10, 11 + i, 11⟩])).1) s
  let squares (k : Nat) := List.replicate k (otherAnnot "Square")
  -- Up to `n` annotations on page 0.
  let fill (n : Nat) (d : Api.Document) : Except String Api.Document :=
    otherProgram d (squares (n - (pageList Limits.default d.doc 0).elim 0 List.length))
  let saved (s : Shell.App.Marks.Store) : Except String Api.Document := (saveInto d s).map (·.1)
  -- A popup, listed, for the highlight 1, whose dictionary gets the reference.
  let givePopup (d : Api.Document) : Except String Api.Document := do
    let some r := (← entryIn d 1).ref | throw "no reference"
    let p := Write.Incremental.firstNew d.doc
    otherProgram d [otherAnnot "Popup" [(nm "Parent", .ref r.1 r.2)]] []
      [(r.1, r.2, Write.Incremental.setKey (← dictAt d r) (nm "Popup") (.ref p 0))]
  -- The popup of highlight 1 out of the page's list.
  let unlist (d : Api.Document) : Except String Api.Document := do
    let some p := (← entryIn d 1).popup | throw "no popup"
    otherProgram d [] [p]
  -- The popup of highlight 1 as a direct object, and out of the list.
  let direct (d : Api.Document) : Except String Api.Document := do
    let e ← entryIn d 1
    let (some r, some p) := (e.ref, e.popup) | throw "no references"
    otherProgram d [] [p]
      [(r.1, r.2, Write.Incremental.setKey (← dictAt d r) (nm "Popup") (.dict (← dictAt d p)))]
  -- A reply to note 2.
  let reply (d : Api.Document) : Except String Api.Document := do
    let some r := (← entryIn d 2).ref | throw "no reference"
    otherProgram d [otherAnnot "Text" [(nm "IRT", .ref r.1 r.2), (nm "NM", .string "reply".toUTF8)]]
  -- (name, the file, the edit, the page's number of annotations after the save, or its refusal, the
  -- comments after it)
  let cases : List (String × Except String Api.Document × (Shell.App.Marks.Store → Shell.App.Marks.Store) ×
      Nat × Bool × List (Nat × Nat)) := [
    ("the first of two highlights is deleted", saved (note two "c") >>= fill (cap + 9),
      (·.removeWithComment 1), cap + 8, true, [(2, 3)]),
    ("the second of two highlights is deleted", saved (note two "c") >>= fill (cap + 9),
      (·.removeWithComment 2), cap + 8, true, [(1, 3)]),
    ("a saved empty comment is typed into", saved (note one "") >>= fill (cap + 9),
      (·.setText 2 "typed"), cap + 9, true, [(1, 2)]),
    ("the same with a reply of another program", saved (note one "") >>= reply >>= fill (cap + 9),
      (·.setText 2 "typed"), cap + 9, true, [(1, 2)]),
    ("a comment is emptied", saved (note one "c") >>= fill (cap + 9), (·.setText 2 ""), cap + 9, true, []),
    ("a comment is emptied beside an older note", saved (note (note one "older") "c") >>= fill (cap + 9),
      (·.setText 3 ""), cap + 9, false, []),
    ("a comment is deleted beside an older note", saved (note (note one "older") "c") >>= fill (cap + 9),
      (·.removeWithComment 3), cap + 8, true, [(1, 2)]),
    ("a mark is added", saved (note one "c") >>= fill (cap + 9), (more · 1), cap + 10, false, []),
    ("a highlight and its comment are deleted, five marks added at the cap", saved (note one "c") >>=
      fill cap, fun s => more (s.removeWithComment 1) 2, cap, true, []),
    ("and three are too many", saved (note one "c") >>= fill cap,
      fun s => more (s.removeWithComment 1) 3, cap + 1, false, []),
    -- a popup of another program without a comment
    ("a foreign popup is counted: one mark", saved one >>= givePopup >>= fill (cap - 1), (more · 1), cap,
      true, []),
    ("a foreign popup is counted: two marks", saved one >>= givePopup >>= fill (cap - 1), (more · 2),
      cap + 1, false, []),
    ("a comment takes the foreign popup", saved one >>= givePopup >>= fill cap, (note · "c"), cap, true,
      [(1, 2)]),
    ("a recoloured highlight drops the foreign popup", saved one >>= givePopup >>= fill cap,
      fun s => more (s.recolor 1 .blue) 1, cap, true, []),
    -- a popup that is not listed
    ("an unlisted popup is not counted: one mark", saved (note one "c") >>= unlist >>= fill (cap - 1),
      (more · 1), cap, true, [(1, 2)]),
    ("an unlisted popup is not counted: two marks", saved (note one "c") >>= unlist >>= fill (cap - 1),
      (more · 2), cap + 1, false, []),
    ("a highlight with an unlisted popup is deleted", saved (note one "c") >>= unlist,
      (·.removeWithComment 1), 0, true, []),
    ("a comment with an unlisted popup is deleted", saved (note one "c") >>= unlist,
      (·.removeWithComment 2), 1, true, []),
    ("a comment with an unlisted popup is changed", saved (note one "c") >>= unlist >>= fill (cap + 9),
      (·.setText 2 "new"), cap + 9, true, [(1, 2)]),
    ("a comment with an unlisted popup is emptied", saved (note one "c") >>= unlist >>= fill (cap + 9),
      (·.setText 2 ""), cap + 10, false, []),
    ("the comment of a deleted highlight, with an unlisted popup", saved (note two "c") >>= unlist >>=
      fill (cap + 9), (·.removeWithComment 1), cap + 8, true, [(2, 3)]),
    -- no popup object to use
    ("the comment of a deleted highlight, with a direct popup", saved (note two "c") >>= direct >>=
      fill (cap + 9), (·.removeWithComment 1), cap + 9, false, [])]
  for (name, file, edit, count, fits, comments) in cases do
    let what := s!"over the cap: {name}"
    let .ok d1 := file
      | f := f + (← check what false (match file with | .error e => e | .ok _ => "")); continue
    let facts := Shell.Worker.Serve.factsOf d1
    let s0 := facts.store.toStore
    let s := edit s0
    -- The facts' count: with the marks of the file unchanged it is the page's own.
    f := f + (← check s!"{what}: the facts' count of the others"
      (facts.othersOn 0 + facts.oursOn 0 == ((facts.pages[0]?).elim 0 (·.annots)) &&
        facts.oursOn 0 == ((Shell.App.Save.scan d1.doc Limits.default).map fun e =>
          e.listed + if e.comment.isEmpty then 0 else e.popupListed).sum) s!"{facts.oursOn 0}")
    let refusal := (Shell.Worker.Serve.roomOf facts).check s0 s
    match saveInto d1 s with
    | .error e =>
      f := f + (← check s!"{what}: the save is refused with the count of the check" (!fits &&
        e == capText 0 count && refusal == some s!"page 1 would hold {count} annotations, more than \
          the 4096 a PDF reader here looks at") s!"{e}; {refusal}")
    | .ok (d2, s2) =>
      let n := (pageList Limits.default d2.doc 0).elim 0 List.length
      f := f + (← check s!"{what}: it is saved, as the check said" (fits && refusal.isNone && n == count &&
        s2.marks.size == s.marks.size && s.marks.all (fun m => s2.marks.any fun x =>
          x.id == m.id && x.text == m.text) && commentOwners s2 == comments && !s2.dirty)
        s!"{n} {refusal} {commentOwners s2} {repr (s2.marks.map (·.id))}")
      -- Another program's annotations stay as they were.
      if name == "the same with a reply of another program" then
        f := f + (← check s!"{what}: the reply stays"
          (rawByNm d2.doc Limits.default 0 "reply" == rawByNm d1.doc Limits.default 0 "reply" &&
            (rawByNm d2.doc Limits.default 0 "reply").isSome))
  return f

/-- **Which note is the comment** (task 29.11a; see the module doc). -/
def runKept : IO Nat := do
  let bytes ← IO.FS.readBinFile fixture
  let .ok d := Api.openBytes bytes | check "kept: open" false
  let mut f := 0
  let q := textQuads
  let one := (({} : Shell.App.Marks.Store).add 0 .yellow (.highlight q)).1
  let note (s : Shell.App.Marks.Store) (t : String) := (s.addNote 0 .yellow t (.quads q none)).1
  let both := note (note one "older") "newer"
  let three := note both "newest"
  let texts (s : Shell.App.Marks.Store) := s.marks.toList.filterMap fun m =>
    (s.commentOf m).map (·.text)
  -- Through saves, each with a change of the highlight.
  for (name, s, want) in [("two notes", both, "newer"), ("three notes", three, "newest")] do
    let r : Except String Unit := do
      let mut (d1, s1) ← saveInto d s
      for c in [Shell.App.Marks.Color.red, .blue, .green] do
        if texts s1 != [want] || s1.marks.size != s.marks.size then
          throw s!"{repr (texts s1)} of {s1.marks.size}"
        (d1, s1) ← saveInto d1 (s1.recolor 1 c)
      -- The comment goes: the next newest is it, also after a save.
      let some c := s1.commentOf (s1.marks[0]?.getD default) | throw "no comment"
      let s2 := s1.removeWithComment c.id
      let (_, s3) ← saveInto d1 s2
      if texts s2 != texts s3 || (texts s3).length != 1 then
        throw s!"after a deletion: {repr (texts s2)}, {repr (texts s3)}"
    f := f + (← check s!"kept: {name} through saves" r.toOption.isSome
      (match r with | .error e => e | .ok _ => ""))
  -- A file whose comment has a lower or a higher id than the loose note written after it, as earlier
  -- builds left them.
  for (cid, nid) in [(2, 3), (3, 2)] do
    let hl : Mark := { page := 0, kind := .highlight, quads := [Quad.ofBox 38 114 210 136],
                       rect := ⟨0, 0, 0, 0⟩, color := (1, 1, 152 / 255), id := 1, date,
                       contents := "inside", commentId := some cid }
    let loose : Mark := { hl with
      kind := .note, rect := ⟨220, 122, 234, 136⟩, contents := "loose", id := nid, commentId := none }
    let r : Except String (List String) := do
      let out ← (writeMarks Limits.default d.doc [hl, loose]).mapError fun e => Api.Error.message (.pdf e)
      let d1 ← (Api.openBytes out).mapError (·.message)
      let s1 := Shell.App.Save.readStore d1.doc Limits.default
      let (_, s2) ← saveInto d1 (s1.recolor 1 .red)
      return texts s1 ++ texts s2
    f := f + (← check s!"kept: an earlier file, ids {cid} and {nid}"
      (r.toOption == some ["inside", "inside"]) (match r with | .error e => e | .ok x => reprStr x))
  -- Through XFDF: into an empty store, into one that has used the ids, and again into the same store.
  let box := Shell.App.Save.pageBox d.doc
  let imported (t s : Shell.App.Marks.Store) : Except String (Shell.App.Marks.Store × Nat) := do
    let rep ← (Shell.App.Xfdf.readXfdf {} (Shell.App.Xfdf.toXfdf s box "").toUTF8 (boxes := box)).mapError
      (·.message)
    let (s', ids, _) := Shell.App.Xfdf.importItems t rep.items
    return (s', ids.length)
  let used := ((({} : Shell.App.Marks.Store).add 0 .yellow (.ink [[⟨1, 1⟩]] 1 100 (0, 0, 0))).1.add 0
    .yellow (.ink [[⟨2, 1⟩]] 1 100 (0, 0, 0))).1
  -- The order of the ids and the order of the notes differ.
  let turned : Shell.App.Marks.Store := {
    marks := #[⟨1, 0, .yellow, .highlight q⟩, ⟨3, 0, .yellow, .note "older" (.quads q none)⟩,
      ⟨2, 0, .yellow, .note "newer" (.quads q none)⟩]
    nextId := 4 }
  for (name, s) in [("in the order of the ids", both), ("against the order of the ids", turned)] do
    for (into, t) in [("an empty store", ({} : Shell.App.Marks.Store)), ("a store with marks", used)] do
      let r := imported t s
      f := f + (← check s!"kept: XFDF into {into}, notes {name}"
        (match r with
          | .ok (s', k) => k == 3 && texts s' == ["newer"] &&
            (match imported s' s with | .ok (s'', k) => k == 0 && s''.marks == s'.marks | _ => false) &&
            (match saveInto d s' with | .ok (_, s2) => texts s2 == ["newer"] | _ => false)
          | .error _ => false)
        (match r with | .ok (s', _) => reprStr (texts s') | .error e => e))
    -- The older note deleted and imported again: the comment stays.
    let old := (s.marks.find? (·.text == "older")).elim 0 (·.id)
    f := f + (← check s!"kept: the older note imported again, notes {name}"
      (match imported (s.remove old) s with
        | .ok (s', k) => k == 1 && texts s' == ["newer"]
        | .error _ => false))
  return f

/-- **Notes at the page edge** (task 29.8d; see the module doc). -/
def runEdge : IO Nat := do
  let lim := Limits.default
  let bytes ← IO.FS.readBinFile fixture
  let .ok d := Api.openBytes bytes | check "edge: open" false
  let mut f := 0
  let box := Shell.App.Save.pageBox d.doc
  let some pb := box 0 | check "edge: page box" false
  let clicks : List Raster.Geom.Pt := [⟨298, 100⟩, ⟨150, 5⟩, ⟨300, 0⟩, ⟨280.123, 13.9⟩, ⟨50, 150⟩]
  -- `placed`: the store as the viewers make it; else with the points that were clicked, as the export
  -- of a build before 29.8d has them.
  for placed in [true, false] do
    let what := if placed then "a new note" else "an earlier export"
    let s : Shell.App.Marks.Store := clicks.foldl (fun s p => (s.addNote 0 .blue "edge"
      (.point (if placed then Shell.App.Marks.placedPoint pb p else p))).1) {}
    let xml := (Shell.App.Xfdf.toXfdf s box "").toUTF8
    let .ok rep := Shell.App.Xfdf.readXfdf {} xml (boxes := box)
      | f := f + (← check s!"edge: {what}: import" false); continue
    let imported := (Shell.App.Xfdf.importItems {} rep.items).1
    for (how, st) in [("made", s), ("imported", imported)] do
      -- The icon is where the clicked point puts it.
      f := f + (← check s!"edge: {what}, {how}: the icons are where they were"
        (clicks.zipIdx.all fun (p, i) => ((st.screenIcons pb 0).get? (i + 1)) ==
          some (Shell.App.Marks.iconAt pb p.x p.y)))
      match Shell.App.Save.build lim d.doc st date .empty with
      | .error e => f := f + (← check s!"edge: {what}, {how}: save" false e)
      | .ok (out, _, _) =>
        let .ok d1 := Api.openBytes out | f := f + (← check s!"edge: {what}: reopen" false); continue
        let s1 := Shell.App.Save.readStore d1.doc lim
        let (_, ids, dups) := Shell.App.Xfdf.importItems s1 rep.items
        f := f + (← check s!"edge: {what}, {how}: importing the export into the saved file adds nothing"
          (ids.isEmpty && dups == clicks.length) s!"added {ids}")
        if placed || how == "imported" then
          f := f + (← check s!"edge: {what}, {how}: store, file and export have the same points"
            ((Shell.App.Xfdf.toXfdf s1 box "") == Shell.App.Xfdf.toXfdf st box ""))
  return f

/-- **Suite entry point.** -/
def run : IO Nat := do
  let lim := Limits.default
  let bytes ← IO.FS.readBinFile fixture
  let mut f := 0
  match Api.openBytes bytes with
  | .error e => return (← check "open fixture" false e.message)
  | .ok d =>
    f := f + (← legacySelection d.doc)
    -- build: shapes and numbering
    match build d.doc marks with
    | .error _ => f := f + (← check "build" false)
    | .ok (ms, aux) =>
      f := f + (← check "build: pages in first-occurrence order" (ms.map (·.1) == [0, 1]))
      f := f + (← check "build: one appearance stream per mark" (aux.length == marks.length))
      f := f + (← check "build: dictionaries per page (popup for the comment)"
        (ms.map (·.2.length) == [4, 2]))
    -- refusals
    let isErr (r : Except Error ByteArray) : Bool := match r with
      | .error _ => true
      | .ok _ => false
    f := f + (← check "refuse page out of range" (isErr (writeMarks lim d.doc
      [{ page := 9, kind := .note, quads := [], rect := ⟨0, 0, 20, 20⟩, color := (1, 1, 0),
         id := 9, date := date }])))
    f := f + (← check "refuse highlight without quads" (isErr (writeMarks lim d.doc
      [{ page := 0, kind := .highlight, quads := [], rect := ⟨0, 0, 20, 20⟩,
         color := (1, 1, 0), id := 9, date := date }])))
    let ink0 : Mark :=
      { page := 0, kind := .ink, quads := [], rect := ⟨0, 0, 0, 0⟩, color := (0, 0, 0), id := 9,
        date := date }
    f := f + (← check "refuse ink without strokes / with an empty stroke"
      (isErr (writeMarks lim d.doc [ink0]) &&
       isErr (writeMarks lim d.doc [{ ink0 with strokes := [[(1, 1)], []] }])))
    match writeMarks lim d.doc marks with
    | .error e => f := f + (← check "writeMarks" false (Api.Error.message (.pdf e)))
    | .ok out =>
      f := f + (← check "original is a prefix" (out.extract 0 bytes.size == bytes))
      f := f + (← readBack out)
      match ours bytes 0, ours out 0 with
      | some b, some a => f := f + (← renderChecks "ours" b a)
      | _, _ => f := f + (← check "our render" false)
      -- page 2: half-transparent blue over the anchored note's line
      match ours out 1 with
      | some a =>
        let (n, blue, _, _) := stats a 2 200 28 146 130 166 (192, 245, 255)
        f := f + (← check "ours: half-transparent highlight" (blue * 3 ≥ n) s!"{blue}/{n}")
      | none => f := f + (← check "our render page 2" false)
      f := f + (← external "annots-text.pdf" fixture out true)
      f := f + (← runEdits "plain" fixture out false)
      f := f + (← runEditors "plain" fixture false)
      f := f + (← runMoves)
      f := f + (← runSides)
      f := f + (← runEarlier)
      -- a second update on top of the first
      match Api.openBytes out with
      | .ok d2 =>
        let more : List Mark :=
          [{ page := 0, kind := .note, quads := [], rect := ⟨10, 10, 30, 30⟩,
             color := (1, 79 / 255, 95 / 255), id := 6, date := date,
             contents := "second save" }]
        match writeMarks lim d2.doc more with
        | .ok out2 =>
          match Api.openBytes out2 with
          | .ok d3 => match Api.pageAnnotations d3 0 with
            | .ok as => f := f + (← check "second update keeps the first marks"
                ((as.filterMap (·.name)).length == 5))
            | .error _ => f := f + (← check "second update annotations" false)
          | .error e => f := f + (← check "second update reopen" false e.message)
        | .error e => f := f + (← check "second update" false (Api.Error.message (.pdf e)))
      | .error e => f := f + (← check "reopen for second update" false e.message)
  for name in encFixtures do
    f := f + (← runEncrypted name)
  f := f + (← runFresh)
  f := f + (← runCap)
  f := f + (← runShared)
  f := f + (← runEdge)
  f := f + (← runOverCap)
  f := f + (← runKept)
  match ← IO.getEnv "LEANPDF_WRITEANNOTS_CORPUS" with
  | some file => f := f + (← corpus file)
  | none => pure ()
  return f

end LeanPdf.Tests.WriteAnnots
