import LeanPdf.Shell.App.Marks
import LeanPdf.Shell.App.Note
import LeanPdf.Shell.SameBytes
import LeanPdf.Shell.Views.Common
import LeanPdf.Core.Write.Annots
import LeanPdf.Core.Doc.Nav
import LeanPdf.Api
import LeanPdf.Shell.Read
import Std.Time.DateTime.Timestamp
import LeanPdf.Shell.App.Ops

/-!
# Saving marks into the PDF (task 9.5c; Plan.md §4 S8/C7, §6 Phase 9 "Persistence — annotations inside the PDF", §6 Phase 16 "Notes UX", §10 `SRC/LEAN/CODE/LeanPdf/Shell/`)

The Tk-free save flow of the viewer (unverified shell code; the pure parts are checked by
`#guard`s). The viewer (`Viewer.save`) asks the questions; this module converts, writes,
checks and stores.

* **Conversion** (`toCore`): a `Marks.Mark` becomes a `Core.Write.Annots.Mark` — quads
  (`Quad.ofBox` of each page-space box), `/Rect` (a note's icon box `Store.icons` inside the
  page's CropBox, as the viewer draws it; a highlight's is the union of its quads, computed by
  the writer), `/C` (`Color.unit`), opacity 1, `/Contents` (a note's text), the id (`/NM` =
  `leanpdf-mark-ID`) and the date. A highlight's comment (the note anchored to its quads with
  a text, `Marks.Store.commentOf`, task 9.8) is written **into the highlight** as pdf.js does:
  `/Contents` + a `/Popup` annotation (rule A3 of 9.5b) whose `/NM`
  `leanpdf-mark-ID-popup-CID` carries the comment note's id (rule A11, task 9.5g). Other
  notes are `/Text` annotations with `/QuadPoints` for their anchor (rule A2). Files saved by
  older builds (9.5c: the comment as a separate `/Text`) are still read; their comment note is
  moved into the highlight on the next save (its `/Text` reference removed). Of several
  highlights on the same quads the first one gets the comment and the others none (task 29.8d,
  `Marks.Store.commentOf_unique`; until then each got it and the check of the written file
  failed). When the first one is deleted, the next save writes the comment into the one after it.
* **Moved notes** (task 16.2, Decisions 16.1(a); places by D28 (4)): a `/Text` note's
  `/Rect` is its icon box from the page layout (`Store.icons`: at the end of its text, or
  where the reader dragged it); a highlight's comment has no icon of its own in the file, so a
  moved comment's icon box is written as its **popup's `/Rect`**
  (`Core.Write.Annots.Mark.popupRect`; unmoved: the highlight's rect, as before), where
  pdf.js and Acrobat open the popup. Read back (`iconFromRect` = `Marks.iconFromBox`): a
  `/Text` note with quads gets `icon := none` when its `/Rect` has no size of ours (20-unit
  icons of builds before Phase 16, other tools' icons) or is a 14-unit icon right of its first
  quad (Phase 16); any other box gives its corner, and then `Marks.settleIcons` sets the notes
  at D26's margin place or at the end of their text back to `none`, so a file we wrote reads
  back with the same icons dragged. An unmoved icon of an earlier build is drawn at its
  `/Rect` until the next save, which moves it to the end of its text; a dragged one keeps its
  corner and gets its own side then. A comment's place comes from its popup's `/Rect`
  (`Marks.iconFromPopup`), `none` when that is the highlight's own or not an icon-sized box
  (another writer's popup window). `edits` supersedes a saved note whose `/Rect` differs from
  its layout box or a highlight whose comment's moved icon differs from the file's by more
  than `tol`; `verify` compares the `/Rect`s with the layout and a comment's moved icon box
  (`sameMark`).
* **Free text and ink** (task 9.9): free text becomes `/FreeText` (rules A12/A13: `/Contents`,
  `/DA` with the font size and colour, the box `Core.Write.Annots.freeTextBox` at its
  upper-left corner, a Helvetica appearance), ink becomes `/Ink` (rules A14/A15: `/InkList`
  one array per stroke, `/BS /W`, `/C`, `/CA` from the opacity percentage). Read back: the
  text from `/Contents`, size and colour from `/DA` (`Core.Annot.parseDA`, size and bytes
  rounded), the position from `/Rect`'s upper-left corner; the strokes from `/InkList`, the
  thickness from `/BS /W`, colour from `/C`, opacity from `/CA` (1 when absent). Moving,
  editing the text or changing size/colour supersedes the annotation (W11) like a recolour.
* **Date** (`pdfDate`): the current UTC time as `D:YYYYMMDDHHmmSSZ` (§7.9.4), from
  `Std.Time.Timestamp.now` (wall clock) and the civil-from-days conversion `civil`.
  **Author**: none — no `/T` is written, so a saved file does not carry the login name.
* **One update with additions, supersessions and removals** (`edits`, task 9.5g; writer rule
  W11, `Annots.writeEdits`): the file's own marks are scanned (`scan`: object reference,
  popup, comment, `/CreationDate` of each of our annotations) and compared with the store.
  A mark not in the file is **added**; a mark in the file whose colour, text or comment
  differs is **superseded** (its annotation re-emitted under its own object number with a new
  dictionary and appearance stream, `/CreationDate` kept); an annotation of ours whose mark
  is gone (deleted, or a comment now written into its highlight) is **removed** from its
  page's `/Annots` together with its popup. Unchanged marks are not written again. Marks
  stored as direct dictionaries in `/Annots` (not written by us) cannot be changed: Save
  refuses with a message. An object that would go is used for an annotation that comes
  (`reusePlaces`, task 29.11a), so that an edit of saved marks adds none to a page that another
  program has filled up to the readers' cap; `Room.check` tells the viewers, from the same plan, which
  edits Save would refuse all the same.
* **The same comment** (task 29.11a): of several notes on one text the last one is the comment
  (`Marks.Store.noteOn`), and the file has it in the highlight, before the others. `marksOf` puts it behind
  them (`Marks.keepLast`).
* **Preview** (`preview`): while saved marks are edited, the viewer renders the document as
  the next save would write it with only those edits (no additions — new marks are drawn
  by the viewer itself), built in memory by the same writer and reopened strictly, so a
  recoloured or deleted saved mark shows at once.
* **Check before writing** (`write`): the writer's output must start with the original bytes
  (S8; the writer guarantees it, C7, and it is checked again here), must reopen through the
  **strict** parser (`Api.openBytes` with `allowRepair := false`), and reading the marks back
  (`readMarks`) must give every mark of the store (`sameMark`: page, kind, colour, text, quads
  and icon box, so a moved icon's place, within 1/500 of a unit — the writer rounds coordinates to 1/1000; a comment
  note takes its highlight's colour), each written id exactly once, and no deleted id; and
  the reopened page list must be the original's (`pageCheck`, task 22.2). Only then is the
  file written.
* **Only notes are superseded** (task 22.2, finding G6): `entryOf` takes an `/Annots` entry
  only when its `/Type` is absent or `/Annot` (`annotTyped`) and a highlight's `/Popup` only
  when its target is a popup annotation (`isPopupDict`); the writer's `supOk` refuses object
  numbers the trailer names (`/Root`, `/Info`, `/Encrypt`); `pageCheck` refuses a changed page
  list. Limit: an untyped dictionary given a second role elsewhere (e.g. also the
  `/AcroForm` dictionary) is not recognised; only a whole-document reference scan would see it.
* **Fresh AES IVs** (task 12.4, `Core.Write.Encrypt` rule E3'): every save of an encrypted
  document takes fresh bytes from the operating system (`freshSeed`: 32 bytes of
  `/dev/urandom` followed by 32 bytes of Lean's `IO.getRandomBytes` — libuv's `uv_random`,
  `getentropy` on macOS; a source that fails is left out, and an encrypted document is not
  saved when both fail) and passes them to the pure writer as its IV seed (`build … ivSeed`,
  `buildNow`, `seedFor`). Saving the same marks twice thus gives different ciphertexts. The
  preview (never written) uses the empty seed.
* **Protection policy** (task 12.4; `protection`, `notes`, `refusal`): what Save says or does
  about the document's encryption and signatures.
  - *AES-128 / AES-256* (`/AESV2`, `/AESV3`): written with the document's own handler and
    fresh IVs; nothing to say.
  - *Legacy RC4* (`/V 1`, `/V 2`, or a `/V 4` crypt filter with `/CFM /V2`): **written, with a
    note** (`rc4Note`). An incremental update must use the document's own handler (the
    original revision is kept byte for byte and readers apply one `/Encrypt` to the whole
    file), so the alternatives are refusing or writing a decrypted copy — and a decrypted
    copy would silently drop the protection the author chose. Since only files that open
    with the empty user password are supported, RC4 here protects nothing against anyone
    holding the file; the note says so.
  - *Signed* (`/AcroForm /SigFlags` bit 1, or a signature field whose `/V` is a signature
    dictionary): **written, with a note** (`signedNote`): the signature still covers the
    original revision, which stays byte for byte at the start of the file; the annotations
    are a later revision outside it, which signature checkers list as changes after signing.
  - *Certified with no annotation changes permitted* (`/Perms /DocMDP` whose signature's
    `/Reference` has a `/DocMDP` transform with `/P` 1 or 2, default 2, ISO 32000-2
    §12.8.2.2): **refused** (`certifiedRefusal`): adding annotations would invalidate the
    certification; the marks can still be exported as XFDF. `/P 3` (annotations permitted)
    is written with the signed note.
* **Atomic write** (`writeAtomic`): the bytes go into a new temporary file in the target's
  directory (`.NAME.leanpdf-N.tmp`, `tmpName`: `NAME` cut to 100 bytes, created
  exclusively), are read back and compared, get the
  caller's preparation (the viewer copies the replaced file's permissions onto it), and the
  temporary file is then renamed over the target; on any error the temporary file is removed
  and the target is untouched. A file is never truncated in place.
* **Save overwrites the opened file** (task 9.r2, Decision 2026-11-23, Plan.md S8 amended):
  the pure decisions of the viewer's Save and close paths are here — `route` (library,
  Save As…, or overwrite with or without the first-overwrite question), `diskState` (the file
  on disk still holds the bytes we opened, else Save refuses and offers Save As…; read through
  the shared capped read by `diskStateAt`, task 12.1),
  `writeProblem` (read-only file or folder: refused before anything is written), the dialog
  texts (`overwriteQuestion`, `changedQuestion`, `unsavedQuestion`), the button orders
  (`overwriteButtons`, `unsavedButtons`, `changedButtons`: on aqua the macOS order, the
  default button rightmost and Don't Save / Save As… leftmost) and what a close does with
  the answer (`onUnsavedAnswer`, `closeGoesOn`).
* **The file dialogs** (task 9.r6): `withExt` (a chosen name gets `.pdf`/`.xfdf` unless it
  already ends so — Tk on X11 adds `-defaultextension` only to names without any dot;
  `replaceQuestion` when that names an existing file), `targetProblem` (Save As… / Export
  refuse a folder, a read-only file, an unwritable folder and — Export — the opened
  document itself), `saveDialogOptions` (no `-filetypes` on aqua: Tk 9's "Format:" pop-up
  overflows the save panel), `dialogDir` (the opened file's folder, else home), `oneLine`.
* **Save As… proposal** (`defaultTarget`): `DIR/STEM-annotated.pdf` next to the opened file;
  for a file whose stem already ends in `-annotated` the file itself.
* **Reading marks back** (`readMarks`): the annotations of every page's own `/Annots`
  (resolved one level, at most `Annot.maxAnnots` per page) whose `/NM` is
  `leanpdf-mark-ID` (`Marks.idOfNm`; our popups `leanpdf-mark-ID-popup[-CID]` and everybody
  else's annotations are left to the renderer): `/Subtype /Highlight` → a highlight over the
  boxes of its `/QuadPoints`, and when it has a non-empty `/Contents` also its comment: a note
  with that text anchored to the same quads, in the highlight's colour, with the id `CID`
  from its popup's `/NM` (a popup without one — files written by Core directly — gets a
  fresh id after every other id of the file, in scan order) and its icon place from the
  popup's `/Rect` (task 16.2); `/Subtype /Text` → a note with `/Contents`, anchored to its
  `/QuadPoints` when it has any (rule A2 of 9.5b; the icon place from `/Rect`, task 16.2),
  else to the upper-left corner of its `/Rect`, moved into the page when the icon would stick
  out of it (`Marks.placedPoint`, task 29.8d); the colour is the palette colour nearest to
  `/C` (`nearestColor`).
* **Many marks** (task 29.8a): `marksOf`, `verify`, `normalize` and `edits` take time `n log n` in
  the marks and annotations: comments, the file's entries and the marks read back are looked up in
  ordered indexes built once, and results are collected in arrays. The scanning definitions they
  replace are kept as `marksOfSpec`, `verifySpec`, `normalizeSpec` and `editsSpec`, with the
  equalities proved (`edits_eq_spec`, …).
* **A save in two halves** (task 29.7b): `build` is `buildPlan` (the update, from the open document)
  followed by `checkOutput` (every check of the result, from the result, the store, the plan and the
  original's page list), so that the document worker can do each half in its own process
  (`Worker.Serve.saveBuildOf`, `strictCheckOf`; together they are `build`: `Serve.saveThrough_eq`).
  `build_eq_spec`: the split changes no result and no message.
-/

namespace LeanPdf.Shell.App.Save

open LeanPdf.Core
open LeanPdf.Core.Raster.Geom (Pt Box)
open LeanPdf.Shell.App.Marks (Mark Color Store firstOf firstOf_get? lookup_byKey)
open LeanPdf.Shell.Effect (App Grant)

/-! ## Dates -/

/-- `(year, month, day)` of the day `days` after 1970-01-01 (proleptic Gregorian; Howard
Hinnant's `civil_from_days`). -/
def civil (days : Int) : Int × Nat × Nat :=
  let z := days + 719468
  let era := (if z ≥ 0 then z else z - 146096) / 146097
  let doe := z - era * 146097
  let yoe := (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
  let doy := doe - (365 * yoe + yoe / 4 - yoe / 100)
  let mp := (5 * doy + 2) / 153
  let d := doy - (153 * mp + 2) / 5 + 1
  let m := if mp < 10 then mp + 3 else mp - 9
  let y := yoe + era * 400 + (if m ≤ 2 then 1 else 0)
  (y, m.toNat, d.toNat)

/-- `n` with at least `w` digits (zero-padded). -/
def pad (w : Nat) (n : Nat) : String :=
  let s := toString n
  String.ofList (List.replicate (w - s.length) '0') ++ s

/-- **The PDF date** (§7.9.4) of `secs` seconds after the Unix epoch, in UTC:
`D:YYYYMMDDHHmmSSZ`. -/
def pdfDate (secs : Int) : String :=
  let days := if secs ≥ 0 then secs / 86400 else -((-secs + 86399) / 86400)
  let rem := (secs - days * 86400).toNat
  let (y, mo, d) := civil days
  s!"D:{pad 4 y.toNat}{pad 2 mo}{pad 2 d}{pad 2 (rem / 3600)}{pad 2 (rem / 60 % 60)}{pad 2 (rem % 60)}Z"

#guard pdfDate 0 == "D:19700101000000Z"
#guard pdfDate 951782400 == "D:20000229000000Z"
#guard pdfDate 1795185854 == "D:20261120144414Z"
#guard pdfDate (1795185854 + 41 * 86400 + 15 * 3600) == "D:20270101054414Z"
#guard pdfDate (-1) == "D:19691231235959Z"

/-- The current time as a PDF date (UTC). -/
def nowDate : IO String := do
  let t ← Std.Time.Timestamp.now
  return pdfDate t.toSecondsSinceUnixEpoch.val

/-! ## Marks → Core mark records -/

/-- A page-space box as a writer rectangle. -/
def rectOfBox (b : Box) : Write.Annots.Rect := ⟨b.llx, b.lly, b.urx, b.ury⟩

/-- A page-space box as a writer quad (upper-left, upper-right, lower-left, lower-right). -/
def quadOf (b : Box) : Write.Annots.Quad := Write.Annots.Quad.ofBox b.llx b.lly b.urx b.ury

/-- **The Core record of a mark** using the computed icon layout, dated `date`, without author;
`none` for a highlight without quads or a note without an icon box. A highlight's
`comment` (the comment note, `Store.commentOf`) becomes its `/Contents` and popup (rule A3,
with the note's id, rule A11). -/
def toCore (icons : Marks.Icons) (date : String) (m : Mark) (comment : Option Mark := none) :
    Option Write.Annots.Mark :=
  match m.kind with
  | .highlight qs =>
    if qs.isEmpty then none
    else some { page := m.page, kind := .highlight, quads := qs.map quadOf,
                rect := ⟨0, 0, 0, 0⟩, color := m.color.unit, id := m.id, date,
                contents := (comment.map (·.text)).getD "",
                commentId := comment.map (·.id),
                popupRect := comment.bind fun n =>
                  if n.iconMoved then (icons.get? n.id).map rectOfBox else none }
  | .note t _ =>
    (icons.get? m.id).map fun ib =>
      { page := m.page, kind := .note, quads := m.quads.map quadOf,
        rect := rectOfBox ib, color := m.color.unit, contents := t,
        id := m.id, date }
  | .freeText t p sz c =>
    some { page := m.page, kind := .freeText, quads := [], rect := ⟨p.x, p.y, p.x, p.y⟩,
           color := Marks.rgbUnit c, contents := t, fontSize := sz, id := m.id, date }
  | .ink ss w o c =>
    if ss.isEmpty || ss.any List.isEmpty then none
    else some { page := m.page, kind := .ink, quads := [], rect := ⟨0, 0, 0, 0⟩,
                color := Marks.rgbUnit c, opacity := (o : Rat) / 100,
                strokes := ss.map (·.map Marks.ptPair), lineWidth := w, id := m.id, date }

/-- The CropBox of page `i` (the box the viewer places note icons in). -/
def pageBox (doc : Doc.Doc) (i : Nat) : Option Box :=
  doc.pages[i]?.map fun p => Box.ofRect p.cropBox

/-! ## Reading marks back -/

/-- US Letter, the page box when a page has none (it always has one in a document we read). -/
def letterBox : Box := ⟨0, 0, 612, 792⟩

/-- The palette colour nearest to `/C` components `cs` (yellow when `/C` is not three
numbers). -/
def nearestColor (cs : List Rat) : Color :=
  match cs with
  | [r, g, b] =>
    let dist (c : Color) : Rat :=
      let (r', g', b') := c.unit
      (r - r') * (r - r') + (g - g') * (g - g') + (b - b') * (b - b')
    Color.all.foldl (fun best c => if dist c < dist best then c else best) .yellow
  | _ => .yellow

#guard Color.all.all fun c => let (r, g, b) := c.unit; nearestColor [r, g, b] == c
#guard nearestColor [1, 1, 5961 / 10000] == .yellow && nearestColor [1, 0, 0] == .red &&
  nearestColor [] == .yellow

/-- A number rounded to the nearest natural number (negative: 0). -/
def roundNat (q : Rat) : Nat := (q + 1 / 2).floor.toNat

/-- Colour components in `[0, 1]` as bytes (black when not three numbers). -/
def rgbOf (cs : List Rat) : Marks.Rgb :=
  let b (q : Rat) : Nat := min 255 (roundNat (q * 255))
  match cs with
  | [r, g, bl] => (b r, b g, b bl)
  | _ => (0, 0, 0)

#guard rgbOf [1, 0, 5961 / 10000] == (255, 0, 152) && rgbOf [] == (0, 0, 0)
#guard (List.range 256).all fun n => rgbOf [Raster.Geom.decimalToRat (Core.Write.Annots.decRound 4 ((n : Rat) / 255)), 0, 0] == (n, 0, 0)

/-- The points of a flat number list `x1 y1 x2 y2 …` (a trailing odd number is ignored). -/
def pointsOf : List Rat → List Pt
  | x :: y :: rest => ⟨x, y⟩ :: pointsOf rest
  | _ => []

/-- The page-space boxes of `/QuadPoints` (8 numbers per quad; the bounding box of each
quad's four points; a trailing partial quad is ignored). -/
def boxesOf : List Rat → List Box
  | x1 :: y1 :: x2 :: y2 :: x3 :: y3 :: x4 :: y4 :: rest =>
    ⟨min (min x1 x2) (min x3 x4), min (min y1 y2) (min y3 y4),
     max (max x1 x2) (max x3 x4), max (max y1 y2) (max y3 y4)⟩ :: boxesOf rest
  | _ => []

#guard boxesOf [100, 708, 166, 708, 100, 698, 166, 698, 1, 2] == [⟨100, 698, 166, 708⟩]

/-- Tolerance of the read-back comparison (the writer rounds to 1/1000). -/
def tol : Rat := 1 / 500

/-- Two lists of numbers agree within `tol`. -/
def close (a b : List Rat) : Bool :=
  a.length == b.length && (a.zip b).all fun (x, y) => x - y ≤ tol && y - x ≤ tol

/-- A box as four numbers. -/
def boxNums (b : Box) : List Rat := [b.llx, b.lly, b.urx, b.ury]

/-- **The icon place of a note on the quads `qs`** read back from the box `r` its icon was
saved at (a `/Text` note's `/Rect`; task 16.2): see `Marks.iconFromBox`. -/
def iconFromRect (pb : Box) (qs : List Box) (r : Box) : Option Pt := Marks.iconFromBox pb qs r

#guard Marks.placeTol == tol

#guard iconFromRect ⟨0, 0, 612, 792⟩ [⟨100, 686, 111, 696⟩] ⟨111, 682, 125, 696⟩ == none
-- An older file's 20-unit icon on the same corner reads back unmoved.
#guard iconFromRect ⟨0, 0, 612, 792⟩ [⟨100, 686, 111, 696⟩] ⟨111, 676, 131, 696⟩ == none
#guard iconFromRect ⟨0, 0, 612, 792⟩ [⟨100, 686, 111, 696⟩] ⟨111.001, 681.999, 125, 696.001⟩ ==
  none
#guard iconFromRect ⟨0, 0, 612, 792⟩ [⟨100, 686, 111, 696⟩] ⟨200, 300, 214, 314⟩ ==
  some ⟨200, 314⟩
-- The note's own side, 4/5 of its line: a corner everywhere, for `Marks.settleIcons`.
#guard iconFromRect ⟨0, 0, 612, 792⟩ [⟨100, 686, 111, 696⟩] ⟨112, 687, 120, 695⟩ ==
    some ⟨112, 695⟩ &&
  iconFromRect ⟨0, 0, 612, 792⟩ [⟨100, 686, 111, 6973 / 10⟩] ⟨200, 300, 20904 / 100, 30904 / 100⟩ ==
    some ⟨200, 30904 / 100⟩

/-- The text of a text-string value (empty when it is not a string). -/
def textOf (o : PdfObject) : String :=
  match o with
  | .string bs => Api.textStringOf bs
  | _ => ""

/-- The mark of one annotation dictionary `ad` on page `page`, when it is one of ours. -/
def markOf (doc : Doc.Doc) (limits : Limits) (page : Nat) (ad : Dict) : Option Mark := do
  let get := Doc.Nav.getL doc limits ad
  let nmStr ← match get "NM" with
    | .string bs => some (Api.textStringOf bs)
    | _ => none
  let id ← Marks.idOfNm nmStr
  let nums (o : PdfObject) : List Rat := match o with
    | .array xs => xs.filterMap fun x => (Doc.numOf x).map Raster.Geom.decimalToRat
    | _ => []
  let quads := boxesOf (nums (get "QuadPoints"))
  let color := nearestColor (nums (get "C"))
  match get "Subtype" with
  | .name n =>
    if n == Name.ofString "Highlight" then
      if quads.isEmpty then none else some ⟨id, page, color, .highlight quads⟩
    else if n == Name.ofString "Text" then
      let text := textOf (get "Contents")
      if quads.isEmpty then
        let r ← Doc.rectOf (get "Rect")
        let b := Box.ofRect r
        some ⟨id, page, color, .note text (.point ⟨b.llx, b.ury⟩)⟩
      else
        let icon := (Doc.rectOf (get "Rect")).bind fun r =>
          iconFromRect ((pageBox doc page).getD letterBox) quads (Box.ofRect r)
        some ⟨id, page, color, .note text (.quads quads icon)⟩
    else if n == Name.ofString "FreeText" then
      let r ← Doc.rectOf (get "Rect")
      let b := Box.ofRect r
      let da := match get "DA" with
        | .string bs => Annot.parseDA (byteList bs)
        | _ => {}
      some ⟨id, page, .yellow, .freeText (textOf (get "Contents")) ⟨b.llx, b.ury⟩
        (max 1 (roundNat da.size)) (rgbOf da.color)⟩
    else if n == Name.ofString "Ink" then
      let strokes := match get "InkList" with
        | .array xs => xs.map fun x => pointsOf (nums (Doc.Nav.res doc limits x))
        | _ => []
      if strokes.isEmpty || strokes.any List.isEmpty then none
      let w := match get "BS" with
        | .dict bs => match (Doc.numOf (Doc.Nav.getL doc limits bs "W")) with
          | some d => roundNat (Raster.Geom.decimalToRat d)
          | none => 1
        | _ => 1
      let o := match Doc.numOf (get "CA") with
        | some d => min 100 (roundNat (Raster.Geom.decimalToRat d * 100))
        | none => 100
      some ⟨id, page, .yellow, .ink strokes w o (rgbOf (nums (get "C")))⟩
    else none
  | _ => none

/-- One of our annotations in the file (task 9.5g). -/
structure Entry where
  /-- The actual rectangle of a /Text annotation (never a folded comment). -/
  noteRect : Option Box := none
  /-- The mark as read (a highlight, or a `/Text` note). -/
  mark : Mark
  /-- Its object, when `/Annots` refers to it indirectly (else it cannot be changed). -/
  ref : Option (Nat × Nat)
  /-- A highlight's `/Popup` object. -/
  popup : Option (Nat × Nat) := none
  /-- A highlight's comment text (`/Contents`, empty for none). -/
  comment : String := ""
  /-- The comment note's id from the popup's `/NM` (rule A11). -/
  commentId : Option Nat := none
  /-- Where the reader moved the comment's icon (task 16.2): from the popup's `/Rect`
  (`Marks.iconFromPopup`); `none` when the popup is at the highlight's own `/Rect` (unmoved,
  and every file written before Phase 16) or is not an icon-sized box. -/
  commentIcon : Option Pt := none
  /-- `/CreationDate`, kept when the annotation is superseded. -/
  created : String := ""
  /-- How often the page's `/Annots` lists the annotation (all of the list, not only what readers
  look at; task 29.11a). -/
  listed : Nat := 1
  /-- How often it lists the `popup`: 0 when another program took it out of the list. -/
  popupListed : Nat := 0
  /-- Whether the `popup` is listed among the elements that readers look at. -/
  popupRead : Bool := false
  deriving Inhabited

/-- The comment note of a highlight's entry `e`, with id `cid`: its text, anchored to the
highlight's quads, its icon where the popup's `/Rect` puts it (`Entry.commentIcon`), in the
highlight's colour. -/
def Entry.commentMark (e : Entry) (cid : Nat) : Mark :=
  ⟨cid, e.mark.page, e.mark.color, .note e.comment (.quads e.mark.quads e.commentIcon)⟩

/-- The comment id in a popup `/NM` `leanpdf-mark-ID-popup-CID` (rule A11). -/
def commentIdOf (id : Nat) (popupNm : String) : Option Nat :=
  do
    let suffix ← Marks.nmSuffix? popupNm
    let pre := toString id ++ "-popup-"
    if suffix.startsWith pre then (suffix.drop pre.length).toString.toNat? else none

#guard commentIdOf 4 (Marks.legacyNmPrefix ++ "4-popup-9") == some 9 &&
  commentIdOf 4 (Marks.legacyNmPrefix ++ "5-popup-9") == none

#guard commentIdOf 4 "leanpdf-mark-4-popup-9" == some 9 &&
  commentIdOf 4 "leanpdf-mark-4-popup" == none && commentIdOf 4 "leanpdf-mark-5-popup-9" == none

/-- Whether a dictionary may be an annotation (task 22.2, finding G6): its `/Type` is absent
or the name `/Annot` (ISO 32000-2 Table 166). A catalog (`/Catalog`), a page-tree node
(`/Pages`, `/Page`), a font and every other typed dictionary is not, whatever else it carries;
so is one whose `/Type` is not a direct name. -/
def annotTyped (d : Dict) : Bool :=
  match Doc.Nav.raw d "Type" with
  | none => true
  | some (.name n) => n == Name.ofString "Annot"
  | some _ => false

#guard annotTyped [] && annotTyped [(Name.ofString "Type", .name (Name.ofString "Annot"))]
#guard !annotTyped [(Name.ofString "Type", .name (Name.ofString "Catalog"))] &&
  !annotTyped [(Name.ofString "Type", .name (Name.ofString "Pages"))] &&
  !annotTyped [(Name.ofString "Type", .ref 4 0)]

/-- Whether a dictionary is a popup annotation (task 22.2): `annotTyped` and
`/Subtype /Popup` (a direct name). -/
def isPopupDict (d : Dict) : Bool :=
  annotTyped d && Doc.Nav.raw d "Subtype" == some (.name (Name.ofString "Popup"))

#guard isPopupDict [(Name.ofString "Subtype", .name (Name.ofString "Popup"))] &&
  !isPopupDict [(Name.ofString "Type", .name (Name.ofString "Font")),
    (Name.ofString "Subtype", .name (Name.ofString "Popup"))] &&
  !isPopupDict [(Name.ofString "Subtype", .name (Name.ofString "Type1"))]

/-- The entry of `/Annots` element `a` on page `page`, when it is one of ours. Only a
dictionary whose `/Type` is absent or `/Annot` (`annotTyped`) is considered, and a highlight's
`/Popup` is kept only when its target is a popup annotation (`isPopupDict`); any other target
is ignored, so an edit gives the highlight a fresh popup and never supersedes it (task 22.2,
finding G6). -/
def entryOf (doc : Doc.Doc) (limits : Limits) (page : Nat) (a : PdfObject) : Option Entry := do
  let .dict ad := Doc.Nav.res doc limits a | none
  if !annotTyped ad then none
  let m ← markOf doc limits page ad
  let ref := match a with
    | .ref n g => some (n, g)
    | _ => none
  let created := match Doc.Nav.getL doc limits ad "CreationDate" with
    | .string bs => String.fromUTF8? bs |>.getD ""
    | _ => ""
  if !m.isHighlight then
    let noteRect := if m.isNote then
      (Doc.rectOf (Doc.Nav.getL doc limits ad "Rect")).map Box.ofRect else none
    return { mark := m, noteRect, ref, created }
  let popDict : Option Dict := match Doc.Nav.raw ad "Popup" with
    | some o => match Doc.Nav.res doc limits o with
      | .dict pd => if isPopupDict pd then some pd else none
      | _ => none
    | none => none
  let popup := match Doc.Nav.raw ad "Popup", popDict with
    | some (.ref n g), some _ => some (n, g)
    | _, _ => none
  let popNm := match popDict with
    | some pd => textOf (Doc.Nav.getL doc limits pd "NM")
    | none => ""
  let rectAt (d : Dict) : Option Box := (Doc.rectOf (Doc.Nav.getL doc limits d "Rect")).map Box.ofRect
  let commentIcon := (popDict.bind rectAt).bind fun pr =>
    Marks.iconFromPopup m.quads pr (rectAt ad)
  return { mark := m, ref, popup, comment := textOf (Doc.Nav.getL doc limits ad "Contents"),
           commentId := commentIdOf m.id popNm, commentIcon, created }

/-- An object reference as a key of the ordered indexes. -/
def refKey (r : Nat × Nat) : List Nat := [r.1, r.2]

/-- The entries `es` of a page with the annotation list `xs`: how often the list has each of their
objects (task 29.11a). An annotation that is listed twice is one entry, and a popup that two
highlights name is the first one's. -/
def withListed (xs : List PdfObject) (es : List Entry) : List Entry :=
  if es.isEmpty then [] else
  let ours : Std.TreeSet (List Nat) := .ofList
    (es.flatMap fun e => (e.ref.toList ++ e.popup.toList).map refKey)
  -- For each object of ours: how often it is listed, and where first.
  let places : Std.TreeMap (List Nat) (Nat × Nat) := (xs.foldl (fun ((t, i) : Std.TreeMap (List Nat) (Nat × Nat) × Nat) x => (match x with
    | .ref n g =>
      if ours.contains [n, g] then t.alter [n, g] fun
        | some (k, j) => some (k + 1, j)
        | none => some (1, i)
      else t
    | _ => t, i + 1)) (∅, 0)).1
  let (out, _) := es.foldl (fun ((out, seen) : Array Entry × Std.TreeSet (List Nat)) e =>
    if e.ref.any (fun r => seen.contains (refKey r)) then (out, seen) else
    let seen := match e.ref with
      | some r => seen.insert (refKey r)
      | none => seen
    let e := match e.ref with
      | some r => { e with listed := ((places.get? (refKey r)).getD (0, 0)).1 }
      | none => e
    match e.popup with
    | none => (out.push e, seen)
    | some p =>
      if seen.contains (refKey p) then (out.push { e with popup := none }, seen)
      else
        let (k, j) := (places.get? (refKey p)).getD (0, 0)
        (out.push { e with popupListed := k, popupRead := k > 0 && j < Annot.maxAnnots },
          seen.insert (refKey p))) (#[], ∅)
  out.toList

/-- **Our annotations in `doc`**, page by page in `/Annots` order (see the module doc). -/
def scan (doc : Doc.Doc) (limits : Limits) : List Entry :=
  (List.range doc.pages.size).flatMap fun i =>
    match doc.pages[i]? with
    | none => []
    | some p =>
      match Doc.Nav.fetchDict doc limits p.num p.gen with
      | none => []
      | some pd =>
        match Doc.Nav.getL doc limits pd "Annots" with
        | .array xs => withListed xs ((xs.take Annot.maxAnnots).filterMap (entryOf doc limits i))
        | _ => []

/-- The comments that a file has inside its highlights, by the text they are on (`Marks.noteKey`):
their ids. -/
abbrev Won := Std.TreeMap (List Int) Nat

/-- Notes the comment `c` read from a highlight. Of several highlights on one text the first one's
counts (`Marks.Store.highlightOn`). -/
def Won.note (won : Won) (c : Mark) : Won :=
  match c.textKey? with
  | some k => won.insertIfNew k c.id
  | none => won

/-- Whether `m` is one of them. -/
def Won.has (won : Won) (m : Mark) : Bool := m.isNote && (m.textKey?.bind won.get?) == some m.id

/-- The marks of scanned entries: each highlight followed by its comment note (rule A11;
comments without an id get fresh ids after every other id, in order), behind any other note on the
same text, so that it is the comment again (`Marks.keepLast`, task 29.11a). -/
def marksOf (es : List Entry) : List Mark :=
  let top := es.foldl (fun t e => max t (max e.mark.id (e.commentId.getD 0))) 0
  let step (acc : Array Mark × Nat × Won) (e : Entry) : Array Mark × Nat × Won :=
    let (ms, next, won) := acc
    if e.mark.isNote || e.comment.isEmpty then (ms.push e.mark, next, won)
    else
      let (cid, next) := match e.commentId with
        | some c => (c, next)
        | none => (next, next + 1)
      ((ms.push e.mark).push (e.commentMark cid), next, won.note (e.commentMark cid))
  let (ms, _, won) := es.foldl step (#[], top + 1, ∅)
  Marks.keepLast won.has ms.toList

/-- `marksOf` with a list appended to for each entry. -/
def marksOfSpec (es : List Entry) : List Mark :=
  let top := es.foldl (fun t e => max t (max e.mark.id (e.commentId.getD 0))) 0
  let step (acc : List Mark × Nat × Won) (e : Entry) : List Mark × Nat × Won :=
    let (ms, next, won) := acc
    if e.mark.isNote || e.comment.isEmpty then (ms ++ [e.mark], next, won)
    else
      let (cid, next) := match e.commentId with
        | some c => (c, next)
        | none => (next, next + 1)
      (ms ++ [e.mark, e.commentMark cid], next, won.note (e.commentMark cid))
  let (ms, _, won) := es.foldl step ([], top + 1, ∅)
  Marks.keepLast won.has ms

/-- `marksOf` is its definition with lists. -/
theorem marksOf_eq_spec (es : List Entry) : marksOf es = marksOfSpec es := by
  unfold marksOf marksOfSpec
  dsimp only
  refine (congrArg (fun r : List Mark × Nat × Won => Marks.keepLast r.2.2.has r.1)
    (List.foldl_hom (fun a : Array Mark × Nat × Won => (a.1.toList, a.2)) (init := (#[], _)) ?_)).symm
  intro a e
  dsimp only
  split
  · simp
  · cases e.commentId <;> simp

/-- The `/Rect`s of the `/Text` annotations among `entries`, by mark id. -/
private def noteRects (entries : List Entry) : Marks.Icons :=
  entries.foldr (fun e rs => match e.noteRect with
    | some b => rs.insert e.mark.id b
    | none => rs) ∅

/-- The marks of scanned entries (`marksOf`) with the text-note icons that were not dragged on
their default place (`Marks.settleIcons`, task 16.2) and the notes at a point inside the page, where
their icons are (`Marks.Mark.placed`, task 29.8d). -/
private def settledMarks (doc : Doc.Doc) (entries : List Entry) : List Mark :=
  let box := fun p => (pageBox doc p).getD letterBox
  (Marks.settleIcons box (noteRects entries) (marksOf entries)).map fun m => m.placed (box m.page)

/-- **Our marks in `doc`**, page by page in `/Annots` order (see the module doc), icon places
settled (`settledMarks`). -/
def readMarks (doc : Doc.Doc) (limits : Limits) : List Mark := settledMarks doc (scan doc limits)

/-- The store of the scanned `entries` of `doc`, with the icon positions actually painted by their
stored appearances. -/
def storeOf (doc : Doc.Doc) (entries : List Entry) : Store :=
  { Store.load (settledMarks doc entries) with savedRects := noteRects entries }

/-- Load marks with the icon positions actually painted by their stored appearances. -/
def readStore (doc : Doc.Doc) (limits : Limits) : Store := storeOf doc (scan doc limits)

/-! ## Checks -/

/-- The numbers of free text or ink that the writer rounds (position; stroke points), and
those it keeps exactly (size, thickness, opacity, colour bytes). -/
def editorNums (k : Marks.Kind) : List Rat × List Nat :=
  match k with
  | .freeText _ p z (r, g, b) => ([p.x, p.y], [0, z, r, g, b])
  | .ink ss w o (r, g, b) =>
    (ss.flatMap (·.flatMap fun p => [p.x, p.y]), [1, w, o, r, g, b] ++ ss.map List.length)
  | _ => ([], [])

/-- Whether `got` (read back) is the mark `m` (including its actual /Rect): id, page, colour, kind, text,
quads and note icon box; free text and ink: position and points within `tol`, the rest
exactly. -/
def sameMark (pbOf : Nat → Box) (wantRects gotRects : Marks.Icons) (m got : Mark) : Bool :=
  m.id == got.id && m.page == got.page && m.color == got.color && m.isNote == got.isNote &&
  m.isEditor == got.isEditor &&
  m.text == got.text && close m.quadPoints got.quadPoints &&
  close ((wantRects.get? m.id).map boxNums |>.getD []) ((gotRects.get? got.id).map boxNums |>.getD []) &&
  -- A highlight's comment has no `/Rect` of its own: its moved icon (task 16.2) is checked here.
  (wantRects.contains m.id || !m.isNote ||
    close (((m.draggedIcon (pbOf m.page)).map boxNums).getD [])
      (((got.draggedIcon (pbOf got.page)).map boxNums).getD [])) &&
  close (editorNums m.kind).1 (editorNums got.kind).1 &&
  (editorNums m.kind).2 == (editorNums got.kind).2

/-- The marks read back by id: the first one with each id and how many have it. -/
def gotIndex (got : List Mark) : Std.TreeMap Nat (Mark × Nat) :=
  got.foldr (fun g t => t.insert g.id (g, ((t.get? g.id).map (·.2)).getD 0 + 1)) ∅

/-- What the index holds: the first mark with the id, and their number. -/
theorem gotIndex_get? (got : List Mark) (id : Nat) :
    (gotIndex got).get? id = match got.filter (·.id == id) with
      | [] => none
      | g :: l => some (g, l.length + 1) := by
  induction got with
  | nil => simp [gotIndex]
  | cons g got ih =>
    have h : gotIndex (g :: got) = (gotIndex got).insert g.id
      (g, (((gotIndex got).get? g.id).map (·.2)).getD 0 + 1) := rfl
    rw [h, Std.TreeMap.get?_eq_getElem?, Std.TreeMap.getElem?_insert,
      ← Std.TreeMap.get?_eq_getElem?, ih, List.filter_cons]
    by_cases hg : g.id = id
    · subst hg
      rw [ih]
      cases got.filter (·.id == g.id) <;> simp
    · have h1 : compare g.id id ≠ Ordering.eq := by rw [ne_eq, Nat.compare_eq_eq]; exact hg
      simp [h1, hg]

/-- The first problem of a read-back: `got` must contain every mark of `want` (`sameMark`),
the ones in `fresh` (the ids just written) exactly once, and none of `gone` (the ids just
deleted). `none` when all is well. -/
def verify (pbOf : Nat → Box) (wantRects gotRects : Marks.Icons) (want : List Mark)
    (fresh : List Nat) (got : List Mark)
    (gone : List Nat := []) : Option String :=
  let byId := gotIndex got
  let freshIds : Std.TreeSet Nat := .ofList fresh
  (gone.findSome? fun id =>
    if byId.contains id then some s!"deleted mark {id} is still in the written file"
    else none) <|>
  want.findSome? fun m =>
    match byId.get? m.id with
    | none => some s!"mark {m.id} is missing after the write"
    | some (g, k) =>
      if freshIds.contains m.id && k != 1 then
        some s!"mark {m.id} is in the written file {k} times"
      else if sameMark pbOf wantRects gotRects m g then none
      else some s!"mark {m.id} reads back differently"

/-- `verify` by scans of the marks read back per mark. -/
def verifySpec (pbOf : Nat → Box) (wantRects gotRects : Marks.Icons) (want : List Mark)
    (fresh : List Nat) (got : List Mark)
    (gone : List Nat := []) : Option String :=
  (gone.findSome? fun id =>
    if got.any (·.id == id) then some s!"deleted mark {id} is still in the written file"
    else none) <|>
  want.findSome? fun m =>
    let found := got.filter (·.id == m.id)
    match found with
    | [] => some s!"mark {m.id} is missing after the write"
    | g :: _ =>
      if fresh.contains m.id && found.length != 1 then
        some s!"mark {m.id} is in the written file {found.length} times"
      else if sameMark pbOf wantRects gotRects m g then none
      else some s!"mark {m.id} reads back differently"

/-- `verify` is its scanning definition. -/
theorem verify_eq_spec (pbOf : Nat → Box) (wantRects gotRects : Marks.Icons) (want : List Mark)
    (fresh : List Nat) (got : List Mark) (gone : List Nat) :
    verify pbOf wantRects gotRects want fresh got gone =
      verifySpec pbOf wantRects gotRects want fresh got gone := by
  have hc (id : Nat) : (gotIndex got).contains id = got.any (·.id == id) := by
    rw [Std.TreeMap.contains_eq_isSome_getElem?, ← Std.TreeMap.get?_eq_getElem?, gotIndex_get?,
      ← Bool.not_inj_iff, List.not_any_eq_all_not]
    cases h : got.filter (·.id == id) with
    | nil => simpa [List.filter_eq_nil_iff] using h
    | cons g l =>
      have hg : g ∈ got.filter (·.id == id) := by rw [h]; exact List.mem_cons_self
      rw [List.mem_filter] at hg
      simpa using ⟨g, hg.1, by simpa using hg.2⟩
  unfold verify verifySpec
  simp only [hc, gotIndex_get?, Std.TreeSet.contains_ofList]
  congr 1
  funext _
  congr 1
  funext m
  cases got.filter (·.id == m.id) <;> rfl

/-- The page list of a document as `pageCheck` compares it: the `(num, gen)` of each page object,
in order. -/
def pageRefs (d : Doc.Doc) : List (Nat × Nat) := d.pages.toList.map fun p => (p.num, p.gen)

/-- `pageCheck` on the page lists `orig` and `got` (`pageRefs`): what the document worker, which
does not have the original document, is given (task 29.7b). -/
def pageListCheck (orig got : List (Nat × Nat)) : Option String :=
  if got == orig then none
  else some s!"the save would change the page list ({orig.length} page(s) before, \
    {got.length} after); nothing was written"

/-- **The page-list check after the strict reopen** (task 22.2, finding G6): `none` when the
reopened document `got` has the page list of `orig` — the same `(num, gen)` in the same order —
else the problem. An update supersedes only annotation objects, so a different page list means
a superseded object had a second role in the page tree. -/
def pageCheck (orig got : Doc.Doc) : Option String := pageListCheck (pageRefs orig) (pageRefs got)

/-! ## Paths and the atomic write -/

/-- The file Save As… proposes (see the module doc). -/
def defaultTarget (path : String) : String :=
  let fp : System.FilePath := path
  let stem := fp.fileStem.getD "document"
  if stem.endsWith "-annotated" then path
  else
    let name := stem ++ "-annotated.pdf"
    match fp.parent with
    | some d => if d.toString.isEmpty then name else (d / name).toString
    | none => name

-- On Windows `FilePath` joins the parent and the new name with `\` (task 20.2).
#guard defaultTarget "/tmp/x/paper.pdf" ==
  if System.Platform.isWindows then "/tmp/x\\paper-annotated.pdf" else "/tmp/x/paper-annotated.pdf"
#guard defaultTarget "paper.PDF" == "paper-annotated.pdf"
#guard defaultTarget "a/b.c.pdf" ==
  if System.Platform.isWindows then "a\\b.c-annotated.pdf" else "a/b.c-annotated.pdf"
#guard defaultTarget "/tmp/x/paper-annotated.pdf" == "/tmp/x/paper-annotated.pdf"

/-- The name of the temporary file of a save of `base` (task 9.r6): `.BASE.leanpdf-STAMP.tmp`,
where `BASE` is cut to its first 100 UTF-8 bytes (whole characters) so that the temporary name
stays within the 255-byte file-name limit of common file systems even when the target's own
name nearly fills it (a 240-byte name used to fail with "name too long"). -/
def tmpName (base : String) (stamp : Nat) : String :=
  s!".{String.ofList (cutBytes 100 base.toList)}.leanpdf-{stamp}.tmp"
where
  /-- The longest prefix of `cs` of at most `n` UTF-8 bytes. -/
  cutBytes (n : Nat) : List Char → List Char
    | [] => []
    | c :: cs => if c.utf8Size ≤ n then c :: cutBytes (n - c.utf8Size) cs else []

#guard tmpName "a.pdf" 7 == ".a.pdf.leanpdf-7.tmp"
#guard (tmpName (String.ofList (List.replicate 250 'L') ++ ".pdf") 12345678901234).utf8ByteSize ≤ 255
#guard (tmpName (String.ofList (List.replicate 99 'x') ++ "üü") 1).startsWith
  (".".append (String.ofList (List.replicate 99 'x') ++ ".leanpdf-"))

/-- Writes `bytes` to `path` through a new temporary file in the same directory and a rename
(never truncating the target in place): the temporary file is written, closed, read back and
compared with `bytes`, then `prepare` runs on it (the viewer copies the replaced file's
permissions), then it is renamed over `path`. The temporary file is removed on failure. -/
def writeAtomic (path : String) (bytes : ByteArray)
    (prepare : System.FilePath → IO Unit := fun _ => pure ()) : IO Unit := do
  let fp : System.FilePath := path
  let dir : System.FilePath := match fp.parent with
    | some d => if d.toString.isEmpty then "." else d
    | none => "."
  let base := fp.fileName.getD "document.pdf"
  let tmp := dir / tmpName base (← IO.monoNanosNow)
  try
    IO.FS.withFile tmp .writeNew fun h => do
      h.write bytes
      h.flush
    -- Capped read-back (task 12.1): more than `bytes.size` bytes is already a mismatch.
    let back ← match ← Shell.Read.readFile tmp bytes.size .inputBytes with
      | .ok b => pure b
      | .error _ => pure ByteArray.empty
    if !sameBytes back bytes then
      throw (IO.userError s!"the temporary file {tmp} does not read back as written")
    prepare tmp
    IO.FS.rename tmp fp
  catch e =>
    try IO.FS.removeFile tmp catch _ => pure ()
    throw e

/-! ## Save overwrites the opened file (task 9.r2) -/

/-- What Save does (`route`). -/
inductive Route where
  /-- Nothing unsaved: nothing to do. -/
  | nothing
  /-- The document belongs to a library: Save to library. No caller passes `library` since
  task 17.10 removed the bib-lean reader mode; the route stays for the FFI's numbering
  (`FfiMarks.route`). -/
  | library
  /-- Opened from memory: no file to write into, Save As…. -/
  | saveAs
  /-- Write into the opened file; `ask`: first ask Overwrite / Save As… / Cancel. -/
  | overwrite (ask : Bool)
  deriving BEq, Repr

/-- **Save's route**: `dirty` (unsaved marks), `library`, `inMemory`, `confirmed` (this
session already wrote the opened file, or the user agreed to write into it in the
unsaved-changes prompt, whose text says so). -/
def route (dirty library inMemory confirmed : Bool) : Route :=
  if !dirty then .nothing
  else if library then .library
  else if inMemory then .saveAs
  else .overwrite (!confirmed)

#guard route false true true false == .nothing
#guard route true true false false == .library
#guard route true false true false == .saveAs
#guard route true false false false == .overwrite true
#guard route true false false true == .overwrite false

/-- The opened file on disk compared with the bytes the document was opened from. -/
inductive DiskState where
  /-- Still the same bytes. -/
  | same
  /-- Different bytes (another program wrote it). -/
  | changed
  /-- Gone, or unreadable. -/
  | missing
  deriving BEq, Repr

/-- **Whether the file on disk still holds the bytes we opened** (`onDisk`: its content, `none`
when it cannot be read): sizes first, then a full comparison, in place (`sameBytes`). -/
def diskState (opened : ByteArray) (onDisk : Option ByteArray) : DiskState :=
  match onDisk with
  | none => .missing
  | some d => if sameBytes d opened then .same else .changed

/-- `diskState` with the comparison of the arrays, as it was before task 29.10. -/
def diskStateSpec (opened : ByteArray) (onDisk : Option ByteArray) : DiskState :=
  match onDisk with
  | none => .missing
  | some d => if d.size == opened.size && d.data == opened.data then .same else .changed

/-- Comparing in place changes no answer. -/
theorem diskState_eq_spec (opened : ByteArray) (onDisk : Option ByteArray) :
    diskState opened onDisk = diskStateSpec opened onDisk := by
  cases onDisk with
  | none => rfl
  | some d => simp only [diskState, diskStateSpec, sameBytes_eq_data]

/-- **`same` means the same bytes**: Save goes on exactly when the file still holds what was
opened. -/
theorem diskState_same_iff (opened : ByteArray) (onDisk : Option ByteArray) :
    diskState opened onDisk = .same ↔ onDisk = some opened := by
  cases onDisk with
  | none => simp [diskState]
  | some d =>
    simp only [diskState, Option.some.injEq]
    rw [← sameBytes_iff]
    cases sameBytes d opened <;> simp

/-- **The overwrite comparison on disk** (task 12.1): `diskState` of the file `path` against
the `opened` bytes, read through the shared capped read (`Shell.Read.readFile`) with the cap
`opened.size`, so a file that grew on disk (even one that keeps growing) is read only up to
`opened.size + 1` bytes and reported `.changed`; `.missing` when it cannot be read. -/
def diskStateAt (opened : ByteArray) (path : System.FilePath) : IO DiskState := do
  try
    match ← Shell.Read.readFile path opened.size .inputBytes with
    | .ok b => return diskState opened (some b)
    | .error _ => return .changed
  catch _ => return .missing

#guard diskState "abc".toUTF8 (some "abc".toUTF8) == .same
#guard diskState "abc".toUTF8 (some "abd".toUTF8) == .changed
#guard diskState "abc".toUTF8 (some "abc\n".toUTF8) == .changed
#guard diskState "abc".toUTF8 none == .missing

/-- **Why the opened file `name` cannot be overwritten** (`fileWritable`: the file,
`dirWritable`: its folder, where the temporary file goes): `none` when it can. Checked before
anything is written (the rename would otherwise replace a read-only file). -/
def writeProblem (name : String) (fileWritable dirWritable : Bool) : Option String :=
  if !fileWritable then some s!"{name} is read-only; use Save As… to write a new file"
  else if !dirWritable then
    some s!"the folder of {name} is not writable (the new revision is written next to it \
      first); use Save As… to write elsewhere"
  else none

#guard writeProblem "a.pdf" true true == none
#guard (writeProblem "a.pdf" false true).isSome && (writeProblem "a.pdf" true false).isSome

/-- The first-overwrite question (Overwrite / Save As… / Cancel) for the opened file `name`
with `n` new or changed marks. -/
def overwriteQuestion (name : String) (n : Nat) : String :=
  s!"Save {n} new or changed mark(s) into {name}?\n\nThe marks are added to {name} itself. \
    Its present content is kept unchanged inside the file as its first revision (its bytes \
    stay at the start of the file). Save As… writes a new file instead and leaves {name} \
    as it is."

/-- The question when the opened file `name` changed on disk (`st`; Save As… / Cancel). -/
def changedQuestion (name : String) (st : DiskState) : String :=
  let what := if st == .missing then s!"{name} is no longer there (moved, deleted or unreadable)"
    else s!"{name} was changed on disk by another program since it was opened"
  s!"{what}. Saving into it would lose that change, so nothing was written.\n\nSave As… \
    writes the document as opened, with your marks, to a new file."

/-- The unsaved-changes question before `what` (closing, quitting, opening another file) with
`n` unsaved marks on `name`; `library`: Save goes to the library; `inMemory`: Save asks for a
file; `into`: Save writes into the opened file for the first time this session (the text says
so, and no second question follows). -/
def unsavedQuestion (name what : String) (n : Nat) (library inMemory into : Bool) : String :=
  let head := s!"{n} mark(s) on {name} are not saved. Save them before {what}?"
  let tail := if library then
      "Save sends the annotated file to the library (its annotation list has the marks \
      already); Don't Save leaves the library's file as it is."
    else if inMemory then "Save asks for a file; Don't Save discards them."
    else if into then
      s!"Save writes them into {name} (its present content is kept inside it as the first \
        revision); Don't Save discards them and leaves {name} untouched."
    else s!"Save writes them into {name}; Don't Save discards them and leaves {name} untouched."
  head ++ "\n\n" ++ tail

#guard (unsavedQuestion "t.pdf" "quitting" 2 false false true).startsWith
  "2 mark(s) on t.pdf are not saved. Save them before quitting?"

/-- Dialog buttons in display order, left to right (key, label): on aqua the macOS order (the
default action `dflt` rightmost, the alternative `alt` leftmost, Cancel next to the default),
elsewhere the default first and Cancel last. -/
def buttons (aqua : Bool) (dflt alt : String × String) : List (String × String) :=
  let cancel := ("cancel", "Cancel")
  if aqua then [alt, cancel, dflt] else [dflt, alt, cancel]

/-- The unsaved-changes buttons: Save / Don't Save / Cancel (aqua: Don't Save, Cancel, Save). -/
def unsavedButtons (aqua : Bool) : List (String × String) :=
  buttons aqua ("save", "Save") ("dontsave", "Don't Save")

/-- The first-overwrite buttons: Overwrite / Save As… / Cancel (aqua: Save As…, Cancel,
Overwrite). -/
def overwriteButtons (aqua : Bool) : List (String × String) :=
  buttons aqua ("overwrite", "Overwrite") ("saveas", "Save As…")

/-- The changed-on-disk buttons: Save As… / Cancel (aqua: Cancel, Save As…). -/
def changedButtons (aqua : Bool) : List (String × String) :=
  if aqua then [("cancel", "Cancel"), ("saveas", "Save As…")]
  else [("saveas", "Save As…"), ("cancel", "Cancel")]

#guard (unsavedButtons false).map (·.2) == ["Save", "Don't Save", "Cancel"]
#guard (unsavedButtons true).map (·.2) == ["Don't Save", "Cancel", "Save"]
#guard (overwriteButtons false).map (·.1) == ["overwrite", "saveas", "cancel"]
#guard (overwriteButtons true).map (·.1) == ["saveas", "cancel", "overwrite"]

/-- What closing does with the unsaved-changes answer (a key of `unsavedButtons`; anything
else, e.g. the dialog's own close button, counts as Cancel): `some true` save first,
`some false` go on without saving, `none` abort the close. -/
def onUnsavedAnswer (answer : String) : Option Bool :=
  if answer == "save" then some true
  else if answer == "dontsave" then some false
  else none

#guard onUnsavedAnswer "save" == some true && onUnsavedAnswer "dontsave" == some false &&
  onUnsavedAnswer "cancel" == none && onUnsavedAnswer "" == none

/-- Whether a close goes on: no unsaved marks (`dirty` false), Don't Save, or a Save that
succeeded (`saved`); Cancel and a failed Save abort it. -/
def closeGoesOn (dirty : Bool) (answer : Option Bool) (saved : Bool) : Bool :=
  !dirty || answer == some false || (answer == some true && saved)

#guard closeGoesOn false none false && closeGoesOn true (some false) false &&
  closeGoesOn true (some true) true && !closeGoesOn true (some true) false &&
  !closeGoesOn true none true

/-! ## The file dialogs (task 9.r6) -/

/-- **The chosen name with the file type's extension** `ext` (`pdf`, `xfdf`; task 9.r6): the
name itself when it already ends in `.ext` (any case), else `name.ext`. Tk's X11 dialog appends
`-defaultextension` only to a name without any extension, so a dotted name like
`3453483.3454032-final` (arXiv/ACM file names) came back without `.pdf`. -/
def withExt (name ext : String) : String :=
  if name.toLower.endsWith ("." ++ ext.toLower) then name else s!"{name}.{ext}"

#guard withExt "/d/3453483.3454032-final" "pdf" == "/d/3453483.3454032-final.pdf"
#guard withExt "/d/a.PDF" "pdf" == "/d/a.PDF" && withExt "a.pdf" "pdf" == "a.pdf"
#guard withExt "notes.XFDF" "xfdf" == "notes.XFDF" && withExt "notes" "xfdf" == "notes.xfdf"
#guard withExt "a.pdf" "xfdf" == "a.pdf.xfdf"

/-- **Why the chosen file `name` cannot be written** by Save As… or Export (task 9.r6;
`isDir`: it is a folder; `exists`/`fileWritable`: an existing file and whether it is
writable; `dirWritable`: its folder; `opened`: it is the opened document, which an export
must never replace): `none` when it can. A rename would replace a read-only file (9.r2
gotcha), so that is refused here as Save does for the opened file. -/
def targetProblem (name : String) (isDir «exists» fileWritable dirWritable opened : Bool) :
    Option String :=
  if isDir then some s!"{name} is a folder; choose a file name"
  else if opened then
    some s!"{name} is the opened document; annotations are exported to a separate .xfdf file"
  else if «exists» && !fileWritable then some s!"{name} is read-only; choose another name"
  else if !dirWritable then some s!"the folder of {name} is not writable; choose another folder"
  else none

#guard targetProblem "a.pdf" false true true true false == none
#guard targetProblem "a.pdf" false false false true false == none
#guard (targetProblem "a" true false false true false).isSome &&
  (targetProblem "a.pdf" false true false true false).isSome &&
  (targetProblem "a.pdf" false false false false false).isSome &&
  (targetProblem "a.pdf" false true true true true).isSome

/-- The question when adding the extension (`withExt`) named an existing file `name` that the
file dialog did not confirm. -/
def replaceQuestion (name : String) : String :=
  s!"{name} already exists. Replace it?"

/-- **The options of a save dialog** (task 9.r6) for files of type `label` with extension
`ext`, besides `-parent`/`-title`/`-initialdir`/`-initialfile`: `-defaultextension .ext`,
`-confirmoverwrite 1`, and on X11/Windows `-filetypes` (the type, then all files). **Not on
aqua**: Tk 9's `tk_getSaveFile` builds its "Format:" accessory view from `-filetypes` with a
pop-up button 340 pt wide placed at x = 50 inside a 300 pt view (`macosx/tkMacOSXDialog.c`,
`Tk_GetSaveFileObjCmd`, unchanged up to Tk 9.1), so the pop-up always runs past the panel's
right edge whatever the labels. Without `-filetypes` Tk shows no accessory view and still
restricts the panel to `ext` from `-defaultextension` (allowing other types on request). -/
def saveDialogOptions (aqua : Bool) (label ext : String) : List String :=
  let base := ["-defaultextension", s!".{ext}", "-confirmoverwrite", "1"]
  if aqua then base
  else base ++ ["-filetypes", s!"\{\{{label}} \{.{ext} .{ext.toUpper}}} \{\{All files} *}"]

#guard saveDialogOptions true "PDF files" "pdf" ==
  ["-defaultextension", ".pdf", "-confirmoverwrite", "1"]
#guard saveDialogOptions false "PDF files" "pdf" == ["-defaultextension", ".pdf",
  "-confirmoverwrite", "1", "-filetypes", "{{PDF files} {.pdf .PDF}} {{All files} *}"]
#guard !(saveDialogOptions true "XFDF" "xfdf").contains "-filetypes"

/-- **The folder a file dialog starts in** (task 9.r6): `dir` (the opened file's folder) when
`usable` (an existing, writable folder of a file on disk), else the home folder, else `.`. -/
def dialogDir (dir : String) (usable : Bool) (home : Option String) : String :=
  if usable then dir else (home.filter (!·.isEmpty)).getD "."

#guard dialogDir "/d" true (some "/h") == "/d" && dialogDir "/d" false (some "/h") == "/h"
#guard dialogDir "." false none == "." && dialogDir "." false (some "") == "."

/-- A message on one line (task 9.r6): an `IO` error's text (`…\n  file: …`) would make the
one-line status bar two lines tall and shift the page. -/
def oneLine (s : String) : String :=
  " ".intercalate ((s.splitOn "\n").map (·.trimAscii.toString) |>.filter (!·.isEmpty))

#guard oneLine "cannot write x: name too long\n  file: /a/b" ==
  "cannot write x: name too long file: /a/b"

/-! ## Saving -/

/-- What a save did. -/
structure Outcome where
  /-- The file written. -/
  path : String
  /-- Number of marks written (added or changed) or deleted in this update. -/
  marks : Nat
  /-- Bytes appended to the original (0: a plain copy, nothing new). -/
  appended : Nat
  /-- Size of the written file. -/
  size : Nat
  /-- All marks the written file holds (read back). -/
  total : Nat
  /-- What the user should know about the written file's protection (task 12.4, `notes`). -/
  notes : List String := []

/-- Whether `pre` is a prefix of `bs`. The bytes are compared in place (task 29.7b):
through arrays (`isPrefixSpec`) a save of a 100 MiB file took the document worker over its memory
ceiling of 2,048 MiB. -/
def isPrefix (pre bs : ByteArray) : Bool :=
  if h : pre.size ≤ bs.size then sameUpTo pre bs pre.size (Nat.le_refl _) h else false

/-- `isPrefix` through the arrays of the bytes, which take 8 bytes of memory per byte. -/
def isPrefixSpec (pre bs : ByteArray) : Bool :=
  pre.size ≤ bs.size && (bs.extract 0 pre.size).data == pre.data

/-- `isPrefix` is its definition with arrays. -/
theorem isPrefix_eq_spec (pre bs : ByteArray) : isPrefix pre bs = isPrefixSpec pre bs := by
  rw [Bool.eq_iff_iff]
  unfold isPrefix isPrefixSpec
  split
  · rename_i h
    rw [sameUpTo_iff]
    simp only [h, decide_true, Bool.true_and, beq_iff_eq]
    constructor
    · intro hh
      refine congrArg ByteArray.data (ByteArray.ext_getElem ?_ ?_)
      · simp [ByteArray.size_extract]; omega
      · intro i h1 h2
        rw [ByteArray.getElem_extract]
        simpa using (hh i h2).symm
    · intro e i hi
      have e' : bs.extract 0 pre.size = pre := ByteArray.ext e
      have h1 : (bs.extract 0 pre.size)[i]? = pre[i]? := by rw [e']
      have hs : i < (bs.extract 0 pre.size).size := by rw [e']; exact hi
      rw [getElem?_pos _ i hs, getElem?_pos _ i hi, ByteArray.getElem_extract] at h1
      simpa using (Option.some.inj h1).symm
  · rename_i h
    simp [h]

/-- The store as Save writes it: a comment note takes its highlight's colour (the popup
form has none of its own). -/
def normalize (store : Store) : List Mark :=
  let colors := store.commentColors
  store.marks.toList.map fun m =>
    match colors.get? [m.page, m.id] with
    | some c => { m with color := c }
    | none => m

/-- `normalize` by a scan of the highlights per mark, each with a scan for its comment. -/
def normalizeSpec (store : Store) : List Mark :=
  let hs := store.marks.toList.filter (!·.isNote)
  store.marks.toList.map fun m =>
    match hs.find? fun h => h.page == m.page && ((store.commentOf h).map (·.id)) == some m.id with
    | some h => { m with color := h.color }
    | none => m

/-- `normalize` is its scanning definition. -/
theorem normalize_eq_spec (store : Store) : normalize store = normalizeSpec store := by
  simp only [normalize, normalizeSpec, Store.commentColors_get?]
  congr 1
  funext m
  cases List.find? (fun h => h.page == m.page && ((store.commentOf h).map (·.id)) == some m.id)
    (store.marks.toList.filter (!·.isNote)) <;> rfl

/-- What one save does (task 9.5g): the Core edit set, the ids it writes (added or
superseded marks and comments) and the ids it deletes. -/
structure Plan where
  /-- Expected standalone /Text rectangles for comparison after strict reopen. -/
  rects : Marks.Icons := ∅
  /-- The Core edit set. -/
  edits : Write.Annots.EditSet := {}
  /-- Ids written. -/
  written : List Nat := []
  /-- Ids deleted. -/
  gone : List Nat := []

/-- A `Plan` being collected: arrays, so that adding to the end is cheap. -/
structure PlanAcc where
  /-- `EditSet.adds`. -/
  adds : Array Write.Annots.Mark := #[]
  /-- `EditSet.sups`. -/
  sups : Array Write.Annots.SupMark := #[]
  /-- `EditSet.removes`. -/
  removes : Array (Nat × Nat × Nat) := #[]
  /-- `Plan.written`. -/
  written : Array Nat := #[]
  /-- `Plan.gone`. -/
  gone : Array Nat := #[]

/-- The collected plan. -/
def PlanAcc.plan (rects : Marks.Icons) (a : PlanAcc) : Plan :=
  { rects, edits := { adds := a.adds.toList, sups := a.sups.toList, removes := a.removes.toList },
    written := a.written.toList, gone := a.gone.toList }

/-- A mark's id together with whether it is a note, as one number: what ties a mark of the store
to an annotation of the file. -/
def kindKey (m : Mark) : Nat := 2 * m.id + m.isNote.toNat

/-- Two keys agree when the ids and the note flags do. -/
theorem kindKey_beq (m n : Mark) :
    (kindKey m == kindKey n) = (m.id == n.id && m.isNote == n.isNote) := by
  rw [Bool.eq_iff_iff]
  simp only [kindKey, beq_iff_eq, Bool.and_eq_true]
  cases m.isNote <;> cases n.isNote <;> simp <;> omega

/-! ### The places of a page's annotations (task 29.11a)

A page that gains an entry may pass the readers' cap (rule A16), and a page that another program has
pushed over it takes no new entry at all. So an edit that only moves a comment, or turns a note into a
comment, takes the object that goes as the place of the one that comes. -/

/-- A popup of ours in the file, by page and object. -/
def placeKey (page : Nat) (r : Nat × Nat) : List Nat := [page, r.1, r.2]

/-- **The edit set `e` with the objects that go used for the annotations that come** (see above).

* A highlight in the file that gains a comment, and has no popup, gets as its popup the note that
  became this comment (its `/Text` annotation would go), else a popup of the page that would go: that
  of the highlight on the same text that was deleted, for example.
* A comment that is a note on its own again (its text was emptied) takes the place of its popup, when
  the readers look at that place and no other note is on the same text (`lone`): the order of
  the notes on one text says which is the comment.
* A popup that would go, but is not in the page's list (another program took it out), is
  left alone: the writer refuses to remove what is not there. -/
def reusePlaces (file : List Entry) (lone : Nat → Bool) (e : Write.Annots.EditSet) :
    Write.Annots.EditSet :=
  if e.sups.isEmpty && e.removes.isEmpty then e else
  let popups := firstOf (file.filterMap fun x => x.popup.map fun r => (placeKey x.mark.page r, x))
  let notes := firstOf (file.filterMap fun x =>
    if x.mark.isNote then x.ref.map fun r => (x.mark.id, (x.mark.page, r)) else none)
  let comments := firstOf (file.filterMap fun x => x.commentId.map (·, x))
  let removed : Std.TreeSet (List Nat) := .ofList (e.removes.map fun (p, r) => placeKey p r)
  let going := e.sups.filterMap (fun s => s.dropPopup.map (s.mark.page, ·)) ++
    e.removes.filter fun (p, r) => popups.contains (placeKey p r)
  let goes : Std.TreeSet (List Nat) := .ofList (going.map fun (p, r) => placeKey p r)
  -- Notes in the place of their popup.
  let place (m : Write.Annots.Mark) : Option (Nat × Nat) :=
    if m.kind != .note || !lone m.id then none else
      (comments.get? m.id).bind fun x => x.popup.filter fun r =>
        x.mark.page == m.page && x.popupRead && goes.contains (placeKey m.page r)
  let back : List Write.Annots.SupMark := e.adds.filterMap fun m => (place m).map fun r => ⟨m, r, none⟩
  let used : Std.TreeSet (List Nat) := .ofList (back.map fun s => placeKey s.mark.page s.ref)
  -- Popups for the highlights that gain a comment.
  let free : Std.TreeMap Nat (List (Nat × Nat)) := going.foldr (fun (p, r) t =>
    if used.contains (placeKey p r) then t else t.insert p (r :: t.getD p [])) ∅
  let (sups, used, _) := e.sups.foldl
    (fun ((out, used, free) : Array Write.Annots.SupMark × Std.TreeSet (List Nat) ×
        Std.TreeMap Nat (List (Nat × Nat))) s =>
      if !s.freshPopup then (out.push s, used, free) else
      let page := s.mark.page
      let own := (s.mark.commentId.bind notes.get?).filter fun (p, r) =>
        p == page && removed.contains (placeKey p r) && !used.contains (placeKey p r)
      match own, free.getD page [] with
      | some (_, r), _ => (out.push { s with popup := some r }, used.insert (placeKey page r), free)
      | none, r :: rest =>
        (out.push { s with popup := some r }, used.insert (placeKey page r), free.insert page rest)
      | none, [] => (out.push s, used, free)) (#[], used, free)
  let stays (p : Nat) (r : Nat × Nat) : Bool := used.contains (placeKey p r) ||
    (popups.get? (placeKey p r)).any (·.popupListed == 0)
  { adds := e.adds.filter fun m => (place m).isNone
    sups := back ++ sups.toList.map fun s =>
      if s.dropPopup.any (stays s.mark.page) then { s with popup := none } else s
    removes := e.removes.filter fun (p, r) => !stays p r }

/-- Whether note `id` is the only note on its text. -/
def loneNote (ms : List Mark) : Nat → Bool :=
  let count : Std.TreeMap (List Int) Nat := ms.foldl (fun t m => match m.textKey? with
    | some k => t.insert k (t.getD k 0 + 1)
    | none => t) ∅
  let lone : Std.TreeSet Nat := .ofList (ms.filterMap fun m =>
    if (m.textKey?.map (count.getD · 0)) == some 1 then some m.id else none)
  lone.contains

/-- A plan with the places used again (`reusePlaces`). -/
def Plan.settled (file : List Entry) (ms : List Mark) (p : Plan) : Plan :=
  { p with edits := reusePlaces file (loneNote ms) p.edits }

/-- **The edits that bring a file with the entries `file` to the store** (see the module doc), given
the page boxes `box` and the icon layout `icons`; `edits` is this for a document. It needs no document,
so the viewers count with it what the next save does to a page (`Room`, task 29.11a). -/
def editsAt (box : Nat → Option Box) (icons : Marks.Icons) (file : List Entry) (store : Store)
    (date : String) (adds : Bool := true) : Except String Plan := do
  let ms := store.marks.toList
  let ix := store.commentIndex
  let comments := ms.filterMap fun m => if m.isNote then none else ix.commentOf m
  let foldedIds : Std.TreeSet Nat := .ofList (comments.map (·.id))
  let byKind := firstOf (file.map fun e => (kindKey e.mark, e))
  let mut acc : PlanAcc := {}
  for m in ms do
    if m.isNote && foldedIds.contains m.id then continue
    let some _ := box m.page
      | throw s!"mark {m.id}: page {m.page + 1} is not in the document"
    let comment := if m.isNote then none else ix.commentOf m
    let some c := toCore icons date m comment
      | throw s!"mark {m.id} cannot be written (no quads or icon)"
    let cids := (comment.map (·.id)).toList
    match byKind.get? (kindKey m) with
    | none =>
      if adds then
        acc := { acc with adds := acc.adds.push c, written := acc.written.push m.id ++ cids }
    | some e =>
      let fileComment := if e.comment.isEmpty then none else some (e.commentId, e.comment)
      let wantComment := comment.map fun n => (some n.id, n.text)
      -- A moved comment icon (task 16.2) is a change (a `/Text` note's icon, moved or not,
      -- is compared through its `/Rect` against the layout, D26).
      let pb := (box m.page).getD letterBox
      let commentIconSame := match comment with
        | some n => close ((((e.commentMark n.id).draggedIcon pb).map boxNums).getD [])
            (((n.draggedIcon pb).map boxNums).getD [])
        | none => true
      let same := if m.isEditor then e.mark.kind.same m.kind
        else e.mark.color == m.color && e.mark.text == m.text &&
          (if m.isNote then close ((e.noteRect.map boxNums).getD [])
            (((icons.get? m.id).map boxNums).getD [])
           else fileComment == wantComment && commentIconSame)
      if !same then
        let some ref := e.ref
          | throw s!"mark {m.id} is stored directly in the page's /Annots and cannot be changed"
        let sm : Write.Annots.SupMark := ⟨{ c with created := e.created }, ref, e.popup⟩
        acc := { acc with sups := acc.sups.push sm, written := acc.written.push m.id ++ cids }
  -- Our annotations whose mark is gone (deleted, or a comment now in its highlight).
  let kept : Std.TreeSet Nat := .ofList
    ((ms.filter fun m => !(m.isNote && foldedIds.contains m.id)).map kindKey)
  let ids := store.idSet
  for e in file do
    if !kept.contains (kindKey e.mark) then
      let some ref := e.ref
        | throw s!"mark {e.mark.id} is stored directly in the page's /Annots and cannot be deleted"
      let gone := if ids.contains e.mark.id then #[] else #[e.mark.id]
      let goneC := match e.commentId with
        | some c => if ids.contains c then #[] else #[c]
        | none => #[]
      acc := { acc with
        removes := acc.removes ++ Write.Annots.removeMark e.mark.page ref e.popup,
        gone := acc.gone ++ gone ++ goneC }
  return (acc.plan (comments.foldl (fun rs m => rs.erase m.id) icons)).settled file ms

/-- **The edits that bring the file `doc` (its entries `file`) to the store** (see the module
doc); with `adds := false` only the changes of saved marks (the preview). -/
def edits (doc : Doc.Doc) (file : List Entry) (store : Store) (date : String)
    (adds : Bool := true) : Except String Plan :=
  -- A preview must keep old icons under the same click targets until save.
  let icons := store.allIcons (fun p => (pageBox doc p).getD ⟨0, 0, 612, 792⟩)
    (if adds then ∅ else noteRects file)
  editsAt (pageBox doc) icons file store date adds

/-- `editsAt` by scans of the store and the file per mark, with lists appended to for each edit. -/
def editsSpec (doc : Doc.Doc) (file : List Entry) (store : Store) (date : String)
    (adds : Bool := true) : Except String Plan := do
  let ms := store.marks.toList
  let comments := ms.filterMap fun m => if m.isNote then none else store.commentOf m
  let folded (n : Mark) : Bool := comments.any (·.id == n.id)
  let fileOf (m : Mark) : Option Entry :=
    file.find? fun e => e.mark.id == m.id && e.mark.isNote == m.isNote
  -- A preview must keep old icons under the same click targets until save.
  let icons := store.allIcons (fun p => (pageBox doc p).getD ⟨0, 0, 612, 792⟩)
    (if adds then ∅ else noteRects file)
  let mut plan : Plan := { rects := comments.foldl (fun rs m => rs.erase m.id) icons }
  for m in ms do
    if m.isNote && folded m then continue
    let some _ := pageBox doc m.page
      | throw s!"mark {m.id}: page {m.page + 1} is not in the document"
    let comment := if m.isNote then none else store.commentOf m
    let some c := toCore icons date m comment
      | throw s!"mark {m.id} cannot be written (no quads or icon)"
    let cids := (comment.map (·.id)).toList
    match fileOf m with
    | none =>
      if adds then
        plan := { plan with edits := { plan.edits with adds := plan.edits.adds ++ [c] },
                            written := plan.written ++ m.id :: cids }
    | some e =>
      let fileComment := if e.comment.isEmpty then none else some (e.commentId, e.comment)
      let wantComment := comment.map fun n => (some n.id, n.text)
      -- A moved comment icon (task 16.2) is a change (a `/Text` note's icon, moved or not,
      -- is compared through its `/Rect` against the layout, D26).
      let pb := (pageBox doc m.page).getD letterBox
      let commentIconSame := match comment with
        | some n => close ((((e.commentMark n.id).draggedIcon pb).map boxNums).getD [])
            (((n.draggedIcon pb).map boxNums).getD [])
        | none => true
      let same := if m.isEditor then e.mark.kind.same m.kind
        else e.mark.color == m.color && e.mark.text == m.text &&
          (if m.isNote then close ((e.noteRect.map boxNums).getD [])
            (((icons.get? m.id).map boxNums).getD [])
           else fileComment == wantComment && commentIconSame)
      if !same then
        let some ref := e.ref
          | throw s!"mark {m.id} is stored directly in the page's /Annots and cannot be changed"
        let sm : Write.Annots.SupMark := ⟨{ c with created := e.created }, ref, e.popup⟩
        plan := { plan with edits := { plan.edits with sups := plan.edits.sups ++ [sm] },
                            written := plan.written ++ m.id :: cids }
  -- Our annotations whose mark is gone (deleted, or a comment now in its highlight).
  for e in file do
    let keep := ms.any fun m => m.id == e.mark.id && m.isNote == e.mark.isNote &&
      !(m.isNote && folded m)
    if !keep then
      let some ref := e.ref
        | throw s!"mark {e.mark.id} is stored directly in the page's /Annots and cannot be deleted"
      let gone := if ms.any (·.id == e.mark.id) then [] else [e.mark.id]
      let goneC := match e.commentId with
        | some c => if ms.any (·.id == c) then [] else [c]
        | none => []
      plan := { plan with
        edits := { plan.edits with
          removes := plan.edits.removes ++ Write.Annots.removeMark e.mark.page ref e.popup },
        gone := plan.gone ++ gone ++ goneC }
  return plan.settled file ms

/-- A loop that keeps its state in another form, `φ` of which is the first loop's state. -/
private theorem forIn_acc {ε α σ τ : Type} (φ : τ → σ) (f : α → σ → Except ε (ForInStep σ))
    (g : α → τ → Except ε (ForInStep τ))
    (h : ∀ a t, f a (φ t) = (g a t).map fun
      | .yield t => .yield (φ t)
      | .done t => .done (φ t)) (l : List α) (t : τ) :
    forIn l (φ t) f = (forIn l t g).map φ := by
  induction l generalizing t with
  | nil => rfl
  | cons a l ih =>
    rw [List.forIn_cons, List.forIn_cons, h]
    rcases g a t with e | (t | t)
    · rfl
    · rfl
    · exact ih t

/-- Two loops in a row that keep their state in another form (`forIn_acc`), and what `ψ` makes of the
last state. -/
private theorem forIn_acc₂ {ε α β σ τ ρ : Type} (φ : τ → σ) (ψ : σ → ρ) {f₁ : α → σ → Except ε (ForInStep σ)}
    {g₁ : α → τ → Except ε (ForInStep τ)} {f₂ : β → σ → Except ε (ForInStep σ)}
    {g₂ : β → τ → Except ε (ForInStep τ)} (l₁ : List α) (l₂ : List β) (t : τ)
    (h₁ : ∀ a t, f₁ a (φ t) = (g₁ a t).map fun
      | .yield t => .yield (φ t)
      | .done t => .done (φ t))
    (h₂ : ∀ a t, f₂ a (φ t) = (g₂ a t).map fun
      | .yield t => .yield (φ t)
      | .done t => .done (φ t)) :
    (forIn l₁ t g₁ >>= fun a => forIn l₂ a g₂ >>= fun b => pure (ψ (φ b))) =
      (forIn l₁ (φ t) f₁ >>= fun a => forIn l₂ a f₂ >>= fun b => pure (ψ b)) := by
  rw [forIn_acc φ f₁ g₁ h₁]
  cases forIn l₁ t g₁ with
  | error => rfl
  | ok a =>
    have h : (forIn l₂ a g₂ >>= fun b => pure (ψ (φ b))) =
        (forIn l₂ (φ a) f₂ >>= fun b => pure (ψ b)) := by
      rw [forIn_acc φ f₂ g₂ h₂]
      cases forIn l₂ a g₂ <;> rfl
    exact h

/-- **`edits` is its scanning definition**, errors included. -/
theorem edits_eq_spec (doc : Doc.Doc) (file : List Entry) (store : Store) (date : String)
    (adds : Bool) : edits doc file store date adds = editsSpec doc file store date adds := by
  unfold edits editsAt editsSpec
  dsimp only
  rw [Store.commentIndex_commentOf]
  have hfold (ms : List Mark) (id : Nat) : (Std.TreeSet.ofList (ms.map (·.id))).contains id =
      ms.any (·.id == id) := by
    rw [Std.TreeSet.contains_ofList, Bool.eq_iff_iff]; simp
  have hfile (m : Mark) : (firstOf (file.map fun e => (kindKey e.mark, e))).get? (kindKey m) =
      file.find? fun e => e.mark.id == m.id && e.mark.isNote == m.isNote := by
    rw [firstOf_get?, lookup_byKey fun e : Entry => kindKey e.mark]
    simp only [kindKey_beq]
  have hids (id : Nat) : store.idSet.contains id = store.marks.toList.any (·.id == id) := hfold _ id
  simp only [hfold, hfile, hids]
  generalize store.allIcons _ _ = icons
  generalize store.marks.toList.filterMap (fun m => if m.isNote then none else store.commentOf m)
    = comments
  have hkept (e : Entry) : (Std.TreeSet.ofList ((store.marks.toList.filter fun m =>
        !(m.isNote && comments.any (·.id == m.id))).map kindKey)).contains (kindKey e.mark) =
      store.marks.toList.any fun m => m.id == e.mark.id && m.isNote == e.mark.isNote &&
        !(m.isNote && comments.any (·.id == m.id)) := by
    rw [Std.TreeSet.contains_ofList, List.contains_eq_any_beq, List.any_map, List.any_filter]
    congr 1
    funext m
    simp only [Function.comp, BEq.comm (a := kindKey e.mark), kindKey_beq]
    exact Bool.and_comm _ _
  simp only [hkept]
  refine forIn_acc₂ (PlanAcc.plan (comments.foldl (fun rs m => rs.erase m.id) icons))
    (Plan.settled file store.marks.toList) _ _ {} ?_ ?_
  · intro m t
    by_cases hm : (m.isNote && comments.any (·.id == m.id)) = true
    · simp only [hm, ↓reduceIte]; rfl
    · simp only [hm, Bool.false_eq_true, ↓reduceIte]
      cases pageBox doc m.page with
      | none => rfl
      | some pb =>
        dsimp only
        cases toCore icons date m (if m.isNote = true then none else store.commentOf m) with
        | none => rfl
        | some c =>
          dsimp only
          cases file.find? (fun e => e.mark.id == m.id && e.mark.isNote == m.isNote) with
          | none => cases adds <;> simp [PlanAcc.plan, Except.map, pure, Except.pure]
          | some e =>
            dsimp only
            generalize (!if m.isEditor = true then _ else _) = changed
            cases changed
            · rfl
            · cases e.ref with
              | none => rfl
              | some r => simp [PlanAcc.plan, Except.map, pure, Except.pure]
  · intro e t
    split
    · cases e.ref with
      | none => rfl
      | some r =>
        simp only [PlanAcc.plan, Except.map, pure, Except.pure]
        cases e.commentId <;> simp <;> (repeat' split) <;> simp
    · rfl
/-- Whether an edit set changes nothing. -/
def Plan.isEmpty (p : Plan) : Bool :=
  p.edits.adds.isEmpty && p.edits.sups.isEmpty && p.edits.removes.isEmpty

/-! ### The readers' annotation cap when marks are edited (tasks 13.42, 13.59, 29.11, 29.11a) -/

/-- **What the viewers know of the pages' annotation lists**, from the document facts
(`Worker.Serve.roomOf`): enough to tell, for any store, whether the next save would be refused by the
writer's cap (rule A16). -/
structure Room where
  /-- The number of elements of each page's `/Annots`. -/
  annots : Array Nat := #[]
  /-- The page boxes. -/
  boxes : Array Box := #[]
  /-- Our annotations in the file (`scan`). -/
  file : List Entry := []

/-- How often each annotation object of ours is listed on its page, by `placeKey`. -/
def listedPlaces (file : List Entry) : Std.TreeMap (List Nat) Nat :=
  firstOf (file.flatMap fun e =>
    (e.ref.toList.map fun r => (placeKey e.mark.page r, e.listed)) ++
      e.popup.toList.map fun r => (placeKey e.mark.page r, e.popupListed))

/-- **The pages that the next save of `s` would leave with more annotations than readers look at**,
although it adds some, with their number: the plan of the save itself (`editsAt`, the function
`Save.edits` runs), counted as the writer counts it (`Annots.EditSet.shapes`,
`Annots.editCount_listed`, `Annots.fitsCap`). The writer refuses the save with the first of them. A page that only
loses annotations is none of them, and there are none when the marks cannot be written for another
reason, which Save tells. The icon boxes do not count, so any will do. -/
def Room.problems (r : Room) (s : Store) : List (Nat × Nat) :=
  let icons : Marks.Icons := s.marks.foldl (fun t m => if m.isNote then t.insert m.id letterBox else t) ∅
  match editsAt (r.boxes[·]?) icons r.file s "" with
  | .error _ => []
  | .ok plan =>
    let listed := listedPlaces r.file
    plan.edits.shapes.filterMap fun (p, gone, added) =>
      let left := r.annots.getD p 0 - (gone.map fun x => listed.getD (placeKey p x) 0).sum
      if added == 0 || Write.Annots.fitsCap left added then none else some (p, left + added)

/-- **The check of an edit**, the same for both viewers (tasks 29.11, 29.11a): why the marks `old`
cannot become `new`, `none` when they can. The edit is refused when the next save would be refused for
the cap on a page where it was not before, or not by as much; the caller then keeps the marks it
had. Without it the reader learned only from Save that the marks cannot be written. -/
def Room.check (r : Room) (old new : Store) : Option String :=
  match r.problems new with
  | [] => none
  | ps =>
    let before : Std.TreeMap Nat Nat := .ofList (r.problems old)
    (ps.find? fun (p, n) => before.getD p 0 < n).map fun (p, n) =>
      s!"page {p + 1} would hold {n} annotations, more than the {Annot.maxAnnots} a PDF reader \
        here looks at"

/-- Why the edits of a step of the note editor cannot be made (`Room.check`), if so. Both viewers ask
this before they carry the step out, so that a refused one leaves the editor open with what was typed
(task 29.11a). -/
def Room.noteRefused (r : Room) (s : Store) (fx : List Note.Effect) : Option String :=
  if fx.any (·.target?.isSome) then
    (r.check s (Note.applyAll s fx)).map (s!"note not changed: {·}")
  else none

/-- A store of `n` highlights on page 0 (for the guards below). -/
private def capStore (n : Nat) : Store :=
  (List.range n).foldl (fun s (i : Nat) =>
    (s.add 0 .yellow (.highlight [⟨(i : Rat), 0, (i : Rat) + 1, 1⟩])).1) {}

/-- Two pages with `a` and `b` annotations, none of them ours. -/
private def capRoom (a b : Nat) : Room := { annots := #[a, b], boxes := #[letterBox, letterBox] }

-- A highlight with its comment takes two places, the comment none of its own, a free note one; an
-- empty note on the quads is no comment and takes one. A second highlight on the quads has no popup.
#guard
  let q : List Box := [⟨0, 0, 1, 1⟩]
  let s := (((capStore 1).addNote 0 .green "hi" (.quads q none)).1.addNote 0 .green
    "free" (.point ⟨5, 50⟩)).1
  let e := ((capStore 1).addNote 0 .green "" (.quads q none)).1
  let two := (s.add 0 .red (.highlight q)).1
  [s, e, two].map ((capRoom 4096 0).problems ·) == [[(0, 4099)], [(0, 4098)], [(0, 4100)]]
-- With 4,090 others six marks fit and the seventh does not; a page without an added mark is not
-- looked at.
#guard (capRoom 4090 0).check (capStore 5) (capStore 6) == none &&
  (capRoom 4090 0).check (capStore 6) (capStore 7) ==
    some "page 1 would hold 4097 annotations, more than the 4096 a PDF reader here looks at" &&
  (capRoom 5000 4095).check {} (({} : Store).add 1 .red (.highlight [⟨0, 0, 1, 1⟩])).1 == none
-- A page that does not fit already (marks of a build without the check) refuses more marks, not fewer.
#guard (capRoom 4090 0).check (capStore 9) (capStore 8) == none &&
  ((capRoom 4090 0).check (capStore 8) (capStore 9)).isSome

/-! ## Protection policy (task 12.4) -/

/-- The signature state of a document (ISO 32000-2 §12.8). -/
inductive SigState where
  /-- No signature found. -/
  | unsigned
  /-- Signed (approval signatures), not certified. -/
  | signed
  /-- Certified with `/DocMDP` permission level `p` (1: no changes, 2: form filling and
  signing, 3: also annotations; §12.8.2.2). -/
  | certified (p : Nat)
  deriving DecidableEq, Repr

/-- What Save knows about the document's protection. -/
structure Protection where
  /-- The string and stream methods (`/StrF`, `/StmF`), when encrypted. -/
  methods : Option (Crypt.Method × Crypt.Method) := none
  /-- The signature state. -/
  sig : SigState := .unsigned
  deriving Repr

/-- A value of `d` resolved one level; `null` on an error or when absent. -/
def keyOr (doc : Doc.Doc) (limits : Limits) (d : Dict) (k : String) : PdfObject :=
  match Doc.key doc.file limits d k with
  | .ok o => o
  | .error _ => .null

/-- At most this many `/AcroForm /Fields` entries are inspected for a signature value. -/
def maxSigFields : Nat := 1000

/-- Whether the document carries a signature: `/AcroForm /SigFlags` bit 1
(`SignaturesExist`), or a top-level field with `/FT /Sig` whose `/V` is a signature
dictionary (the first `maxSigFields` fields; kids are not walked). -/
def isSigned (doc : Doc.Doc) (limits : Limits) : Bool :=
  match keyOr doc limits doc.catalog "AcroForm" with
  | .dict af =>
    let flags := match keyOr doc limits af "SigFlags" with
      | .int i => i.toNat % 2 == 1
      | _ => false
    let fields := match keyOr doc limits af "Fields" with
      | .array xs => xs.take maxSigFields
      | _ => []
    flags || fields.any fun f =>
      match Doc.resolve doc.file limits f with
      | .ok (.dict fd) =>
        Dict.get? fd (Name.ofString "FT") == some (.name (Name.ofString "Sig")) &&
        (match keyOr doc limits fd "V" with
          | .dict v => Crypt.isSigDict v
          | _ => false)
      | _ => false
  | _ => false

/-- The `/DocMDP` permission level of the certification signature, if any: catalog
`/Perms /DocMDP` → signature dictionary → the first of its (at most 16) `/Reference` entries
with `/TransformMethod /DocMDP` → `/TransformParams /P` (1 or 3; 2 when absent or other,
the ISO default). A `/DocMDP` signature without such an entry counts as level 2. -/
def docMdp (doc : Doc.Doc) (limits : Limits) : Option Nat :=
  match keyOr doc limits doc.catalog "Perms" with
  | .dict perms =>
    match keyOr doc limits perms "DocMDP" with
    | .dict sig =>
      let refs := match keyOr doc limits sig "Reference" with
        | .array xs => xs.take 16
        | _ => []
      let level (r : PdfObject) : Option Nat :=
        match Doc.resolve doc.file limits r with
        | .ok (.dict rd) =>
          if Dict.get? rd (Name.ofString "TransformMethod") ==
              some (.name (Name.ofString "DocMDP")) then
            match keyOr doc limits rd "TransformParams" with
            | .dict tp =>
              match keyOr doc limits tp "P" with
              | .int 1 => some 1
              | .int 3 => some 3
              | _ => some 2
            | _ => some 2
          else none
        | _ => none
      some ((refs.findSome? level).getD 2)
    | _ => none
  | _ => none

/-- **The document's protection** (task 12.4). -/
def protection (doc : Doc.Doc) (limits : Limits) : Protection :=
  { methods := doc.file.crypt.map fun st => (st.handler.strF, st.handler.stmF)
    sig := match docMdp doc limits with
      | some p => .certified p
      | none => if isSigned doc limits then .signed else .unsigned }

/-- The note for a document encrypted with RC4 (task 12.4). -/
def rc4Note : String :=
  "this file uses the legacy RC4 encryption: the new annotations are encrypted with it, as \
  the file requires (it opens without a password, so its encryption keeps nothing \
  confidential)"

/-- The note for a signed document (task 12.4). -/
def signedNote : String :=
  "this file is digitally signed: the signature still covers the original revision, which \
  is kept byte for byte; the annotations are a later revision outside it, which signature \
  checkers list as changes made after signing"

/-- The refusal for a certified document that permits no annotation changes (task 12.4). -/
def certifiedRefusal (p : Nat) : String :=
  s!"this document is certified and its certification (/DocMDP /P {p}) permits no \
  annotation changes: saving would invalidate it. Export the marks as XFDF instead"

/-- **The refusal**, if Save must not write into a document with protection `pr`. -/
def refusal (pr : Protection) : Option String :=
  match pr.sig with
  | .certified p => if p ≤ 2 then some (certifiedRefusal p) else none
  | _ => none

/-- **The notes** Save shows after writing into a document with protection `pr`. -/
def notes (pr : Protection) : List String :=
  let isRc4 : Bool := match pr.methods with
    | some (a, b) => a == .rc4 || b == .rc4
    | none => false
  let signed := match pr.sig with
    | .unsigned => false
    | _ => true
  (if isRc4 then [rc4Note] else []) ++ (if signed then [signedNote] else [])

/-- The notes after a save into `doc` that wrote or deleted `n` marks (none when `n = 0`:
nothing was written into the file's protection). -/
def notesFor (limits : Limits) (doc : Doc.Doc) (n : Nat) : List String :=
  if n == 0 then [] else notes (protection doc limits)

/-- The notes as one status-line suffix (`""` when there are none). -/
def notesText (ns : List String) : String :=
  String.join (ns.map fun n => s!"; {n}")

#guard notes {} == []
#guard refusal {} == none
#guard notes { methods := some (.rc4, .rc4) } == [rc4Note]
#guard notes { methods := some (.aesv2, .rc4) } == [rc4Note]
#guard notes { methods := some (.aesv2, .aesv2) } == []
#guard notes { methods := some (.aesv3, .aesv3), sig := .signed } == [signedNote]
#guard refusal { sig := .signed } == none
#guard refusal { sig := .certified 1 } == some (certifiedRefusal 1)
#guard refusal { sig := .certified 2 } == some (certifiedRefusal 2)
#guard refusal { sig := .certified 3 } == none
#guard notes { sig := .certified 3 } == [signedNote]
#guard notesText [] == ""

/-- **The revision-retention text** (task 12.5) for a Save that deleted `n` saved marks: the
update is incremental — the original bytes stay a prefix of the file (C7) — so the earlier
revision, with the deleted annotations, is still inside the written file. The Tk viewer appends
it to its status line (`Viewer.retentionNote`); the C API (`Shell.FfiMarks`) returns it as a
save note. -/
def retentionText (n : Nat) : String :=
  s!"the {n} deleted mark(s) are still in the file's earlier revision (Save only appends an \
    update) and can be recovered from it"

#guard retentionText 2 == "the 2 deleted mark(s) are still in the file's earlier revision \
  (Save only appends an update) and can be recovered from it"

/-! ## Fresh IV seeds (task 12.4) -/

/-- The size of one randomness source's contribution to an IV seed, in bytes. -/
def seedSize : Nat := 32

/-- **Fresh randomness from the operating system** for the writer's AES IVs (task 12.4):
`seedSize` bytes of `/dev/urandom` followed by `seedSize` bytes of `IO.getRandomBytes`
(libuv `uv_random`: `getentropy` on macOS, `getrandom` on Linux, `RtlGenRandom` on Windows);
a source that fails or delivers fewer bytes is left out, and an error is raised when both are.
Windows has no `/dev/urandom`, so there the seed is the `seedSize` bytes of `IO.getRandomBytes`
alone (task 20.3). -/
def freshSeed : IO ByteArray := do
  let dev ← try
      some <$> IO.FS.withFile "/dev/urandom" .read fun h => h.read seedSize.toUSize
    catch _ => pure none
  let rt ← try some <$> IO.getRandomBytes seedSize.toUSize catch _ => pure none
  let parts := [dev, rt].filterMap fun o => o.filter (·.size == seedSize)
  if parts.isEmpty then
    throw (IO.userError "no randomness from the operating system")
  return parts.foldl (· ++ ·) ByteArray.empty

/-- The IV seed for saving `doc`: fresh randomness (`freshSeed`) when it is encrypted, empty
otherwise (nothing uses it); an error when an encrypted document gets no randomness. -/
def seedFor (doc : Doc.Doc) : IO (Except String ByteArray) := do
  if doc.file.crypt.isNone then return .ok ByteArray.empty
  try return .ok (← freshSeed)
  catch e => return .error s!"cannot save an encrypted document: {oneLine (toString e)}"

/-! ## The expected output size (task 12.3b) -/

/-- The text bytes and the page points a mark carries (what its annotation's size grows with). -/
def markWeight (m : Mark) : Nat × Nat :=
  match m.kind with
  | .highlight qs => (0, 4 * qs.length)
  | .note t _ => (t.utf8ByteSize, 1)
  | .freeText t _ _ _ => (t.utf8ByteSize, 1)
  | .ink ss _ _ _ => (0, ss.foldl (fun n st => n + st.length) 0)

/-- **A bound on the update one Save appends** for `store`: 64 KiB (cross-reference section,
trailer, rewritten page dictionaries' share) plus, per mark, 16 KiB (dictionary, appearance
stream, popup), 8 bytes per text byte (escaped twice: `/Contents` and the appearance) and
96 bytes per page point (quad corners, ink points: in `/QuadPoints` or `/InkList` and in the
appearance), plus 16 KiB per deleted saved mark (its page's rewritten `/Annots`). Every mark
of the store is counted, written or not. -/
def updateEstimate (store : Store) : Nat :=
  65536 + store.marks.foldl (fun n m =>
    let (t, p) := markWeight m
    n + 16384 + 8 * t + 96 * p) 0 + 16384 * store.deletedSaved.length

/-- **The expected output of a Save** (task 12.3b; the viewer reserves it in its work pool
before building, `Budget.Op.output`): the original `size` bytes plus the update
(`updateEstimate`). -/
def outputEstimateOf (size : Nat) (store : Store) : Nat := size + updateEstimate store

/-- `outputEstimateOf` for the parsed document `doc`. -/
def outputEstimate (doc : Doc.Doc) (store : Store) : Nat :=
  outputEstimateOf doc.file.bytes.size store

#guard updateEstimate {} == 65536
#guard
  let s : Store := {}
  let (s, _) := (s.addHighlight 0 .yellow [⟨100, 698, 166, 708⟩]).getD (s, 0)
  updateEstimate s == 65536 + 16384 + 96 * 4

/-- **The first half of a save** (task 29.7b): the bytes Save would write for the store's changes
(`bytes` unchanged when there are none) and the plan they were written from, **not yet checked**
beyond the original bytes being their prefix. An error message when the marks cannot be written,
the protection policy refuses (task 12.4) or a page would pass the annotation cap. `ivSeed` feeds
the AES IVs (`seedFor`). -/
def buildPlan (limits : Limits) (doc : Doc.Doc) (store : Store) (date : String)
    (ivSeed : ByteArray) : Except String (ByteArray × Plan) := do
  let plan ← edits doc (scan doc limits) store date
  let orig := doc.file.bytes
  if !plan.isEmpty then
    if let some why := refusal (protection doc limits) then throw why
    -- Writer rule A16 (task 13.42): a page past the readers' annotation cap, in its own words.
    if let some (p, n) := Write.Annots.editCapProblem limits doc plan.edits then
      throw (Write.Annots.capText p n)
  let out ← if plan.isEmpty then pure orig
    else match Write.Annots.writeEdits limits doc plan.edits ivSeed with
      | .ok b => pure b
      | .error e => throw (renderError e)
  if !isPrefix orig out then throw "internal: the original bytes are not a prefix of the result"
  return (out, plan)

/-- `checkOutput` on the reopened document `d`: the page list, then the marks read back. Not
inlined, so that the call window is made once (as `Write.Annots.capProblem`). -/
@[noinline] def checkDoc (limits : Limits) (pages : List (Nat × Nat)) (store : Store)
    (rects : Marks.Icons) (written gone : List Nat) (d : Doc.Doc) : Except String (List Mark) := do
  if let some why := pageListCheck pages (pageRefs d) then throw why
  let entries := scan d limits
  let pbOf := fun p => (pageBox d p).getD letterBox
  let got := settledMarks d entries
  match verify pbOf rects (noteRects entries) (normalize store) written got gone with
  | some msg => throw msg
  | none => return got

/-- **The second half of a save** (task 29.7b): the checks of the output `out`, which need neither
the original document nor the writer, so that a fresh document worker can make them
(`Worker.Serve.strictCheckOf`). `out` must reopen strictly, have the original's page list `pages`
(`pageRefs`), and hold the marks of `store` as the plan says (its `rects`, `written`, `gone`).
Returns the marks read back.

The marks are read through one object-stream call window, which changes no value
(`checkOutput_eq`) and keeps a file with its annotations in large object streams from being decoded
again for every annotation. -/
def checkOutput (limits : Limits) (pages : List (Nat × Nat)) (out : ByteArray) (store : Store)
    (rects : Marks.Icons) (written gone : List Nat) : Except String (List Mark) :=
  match Api.openBytes out { limits, allowRepair := false } with
  | .ok d => checkDoc limits pages store rects written gone d.doc.withWindow
  | .error e => .error s!"the result does not reopen strictly: {e.message}"

/-- The call window changes no verdict and no message. -/
theorem checkOutput_eq (limits : Limits) (pages : List (Nat × Nat)) (out : ByteArray) (store : Store)
    (rects : Marks.Icons) (written gone : List Nat) :
    checkOutput limits pages out store rects written gone =
      match Api.openBytes out { limits, allowRepair := false } with
      | .ok d => checkDoc limits pages store rects written gone d.doc
      | .error e => .error s!"the result does not reopen strictly: {e.message}" := by
  simp only [checkOutput, Doc.Doc.withWindow_eq]

/-- The bytes Save would write for the store's changes (`bytes` unchanged when there are
none), checked as described in the module doc; an error message otherwise (also the
protection policy's refusal, task 12.4). `ivSeed` feeds the AES IVs (`seedFor`). Also returns
the marks read back and the number of marks written or deleted. Since task 29.7b it is `buildPlan`
followed by `checkOutput`; `build_eq_spec`: the same results and messages as in one piece. -/
def build (limits : Limits) (doc : Doc.Doc) (store : Store) (date : String)
    (ivSeed : ByteArray) : Except String (ByteArray × List Mark × Nat) := do
  let (out, plan) ← buildPlan limits doc store date ivSeed
  let got ← checkOutput limits (pageRefs doc) out store plan.rects plan.written plan.gone
  return (out, got, plan.written.length + plan.gone.length)

/-- `build` in one piece, as it was before task 29.7b. -/
def buildSpec (limits : Limits) (doc : Doc.Doc) (store : Store) (date : String)
    (ivSeed : ByteArray) : Except String (ByteArray × List Mark × Nat) := do
  let plan ← edits doc (scan doc limits) store date
  let orig := doc.file.bytes
  if !plan.isEmpty then
    if let some why := refusal (protection doc limits) then throw why
    -- Writer rule A16 (task 13.42): a page past the readers' annotation cap, in its own words.
    if let some (p, n) := Write.Annots.editCapProblem limits doc plan.edits then
      throw (Write.Annots.capText p n)
  let out ← if plan.isEmpty then pure orig
    else match Write.Annots.writeEdits limits doc plan.edits ivSeed with
      | .ok b => pure b
      | .error e => throw (renderError e)
  if !isPrefix orig out then throw "internal: the original bytes are not a prefix of the result"
  let d ← match Api.openBytes out { limits, allowRepair := false } with
    | .ok d => pure d
    | .error e => throw s!"the result does not reopen strictly: {e.message}"
  if let some why := pageCheck doc d.doc then throw why
  let entries := scan d.doc limits
  let pbOf := fun p => (pageBox d.doc p).getD letterBox
  let got := settledMarks d.doc entries
  match verify pbOf plan.rects (noteRects entries) (normalize store) plan.written got plan.gone with
  | some msg => throw msg
  | none => return (out, got, plan.written.length + plan.gone.length)

/-- **The split changes nothing**: `build` is its definition in one piece, errors included. -/
theorem build_eq_spec (limits : Limits) (doc : Doc.Doc) (store : Store) (date : String)
    (ivSeed : ByteArray) :
    build limits doc store date ivSeed = buildSpec limits doc store date ivSeed := by
  simp only [build, buildPlan, buildSpec, checkOutput_eq, checkDoc, pageCheck, bind_assoc]
  cases edits doc (scan doc limits) store date with
  | error e => rfl
  | ok plan =>
    simp only [bind, Except.bind, pure, Except.pure, throw, throwThe, MonadExceptOf.throw]
    repeat' (first | rfl | split)
    all_goals simp_all
    all_goals subst_vars
    all_goals simp_all

/-- A save's plan depends on the marks of the store alone (not on what it knows of the file). -/
theorem edits_congr (doc : Doc.Doc) (file : List Entry) (s s' : Store) (date : String) (adds : Bool)
    (h : s.marks = s'.marks) : edits doc file s date adds = edits doc file s' date adds := by
  obtain ⟨m, n, sv, b, r⟩ := s
  obtain ⟨m', n', sv', b', r'⟩ := s'
  cases h
  rfl

/-- `normalize` depends on the marks of the store alone. -/
theorem normalize_congr (s s' : Store) (h : s.marks = s'.marks) : normalize s = normalize s' := by
  obtain ⟨m, n, sv, b, r⟩ := s
  obtain ⟨m', n', sv', b', r'⟩ := s'
  cases h
  rfl

/-- `verify` looks the wanted rectangles up by id, so two maps with the same entries give the same
verdict. -/
theorem verify_congr (pbOf : Nat → Box) (r r' gotRects : Marks.Icons) (want : List Mark)
    (fresh : List Nat) (got : List Mark) (gone : List Nat) (h : ∀ id : Nat, r[id]? = r'[id]?) :
    verify pbOf r gotRects want fresh got gone = verify pbOf r' gotRects want fresh got gone := by
  have hs : sameMark pbOf r gotRects = sameMark pbOf r' gotRects := by
    funext m g
    simp only [sameMark, Std.TreeMap.get?_eq_getElem?, Std.TreeMap.contains_eq_isSome_getElem?, h]
  simp only [verify, hs]

/-- The checks depend on the marks of the store and the entries of the rectangles alone. -/
theorem checkOutput_congr (limits : Limits) (pages : List (Nat × Nat)) (out : ByteArray)
    (s s' : Store) (r r' : Marks.Icons) (written gone : List Nat) (hs : s.marks = s'.marks)
    (hr : ∀ id : Nat, r[id]? = r'[id]?) :
    checkOutput limits pages out s r written gone = checkOutput limits pages out s' r' written gone := by
  simp only [checkOutput, checkDoc, normalize_congr s s' hs, verify_congr _ r r' _ _ _ _ _ hr]

/-- **`build` now**: with the current date (`nowDate`) and a fresh IV seed (`seedFor`). -/
def buildNow (limits : Limits) (doc : Doc.Doc) (store : Store) :
    IO (Except String (ByteArray × List Mark × Nat)) := do
  let date ← nowDate
  match ← seedFor doc with
  | .error e => return .error e
  | .ok seed => return build limits doc store date seed

/-- **The preview** (task 9.5g): `doc` with only the changes of saved marks applied (an
in-memory incremental update, reopened strictly); `none` when there are none. -/
def preview (limits : Limits) (doc : Doc.Doc) (store : Store) (date : String) :
    Except String (Option Doc.Doc) := do
  let plan ← edits doc (scan doc limits) store date (adds := false)
  if plan.isEmpty then return none
  if let some (p, n) := Write.Annots.editCapProblem limits doc plan.edits then
    throw (Write.Annots.capText p n)
  let out ← match Write.Annots.writeEdits limits doc plan.edits with
    | .ok b => pure b
    | .error e => throw (renderError e)
  match Api.openBytes out { limits, allowRepair := false } with
  | .ok d => return some d.doc
  | .error e => throw s!"the preview does not reopen strictly: {e.message}"

/-- **Save**: builds and checks the bytes for the store's changes (`buildNow`: fresh IV
seed, protection policy), then writes them to `target` atomically; the outcome carries the
policy's notes. -/
def write (limits : Limits) (doc : Doc.Doc) (store : Store) (target : String)
    (prepare : System.FilePath → IO Unit := fun _ => pure ()) :
    IO (Except String Outcome) := do
  match ← buildNow limits doc store with
  | .error e => return .error e
  | .ok (bytes, got, n) =>
    try
      writeAtomic target bytes prepare
      return .ok { path := target, marks := n,
                   appended := bytes.size - doc.file.bytes.size, size := bytes.size,
                   total := got.length,
                   notes := notesFor limits doc n }
    catch e => return .error s!"cannot write {target}: {oneLine (toString e)}"

/-! ## Save on the effect layer (tasks 17.4b, 29.10)

Plan.md §6 "Phase 17 — Capability theorems". The Tk viewer saves through the document worker
(`Viewer.buildSave`: `saveBuild` in the document's worker, `strictCheck` in a fresh one). What it does
itself is here: the file is named by a **grant** (a save dialog's answer, or the overwrite
confirmation of the opened file, `Op.askChoice`), the randomness is `Op.randomBytes`, the comparison
with the disk is `Op.readFile` of the opened file's grant and the write is `Op.writeFileAtomic`
(temporary sibling, read-back, permissions kept, rename: one primitive). The `IO` forms above stay for
the macOS FFI (`FfiMarks`) and the tests (`SRC/LEAN/TEST/Tests/CappedRead`); the viewer reaches none of
them. -/

/-- **The seed of an encrypted document's save**: the random bytes `b`, refused when they are fewer
than `seedSize` (the document worker refuses them too, `Worker.Serve.saveBuildOf_seed`). -/
def checkSeed (b : ByteArray) : Except String ByteArray :=
  if b.size < seedSize then
    .error s!"cannot save an encrypted document: the operating system gave {b.size} random bytes, \
      {seedSize} are needed"
  else .ok b

#guard (checkSeed (ByteArray.mk (Array.replicate 31 0))).toOption.isNone
#guard (checkSeed (ByteArray.mk (Array.replicate 32 0))).toOption.isSome

/-- `seedFor` on the effect layer: fresh randomness (`Op.randomBytes`, `seedSize` bytes of
each source) for an `encrypted` document, else empty. -/
def seedApp (encrypted : Bool) : App (Except String ByteArray) := do
  if !encrypted then return .ok ByteArray.empty
  App.tryCatch (do return checkSeed (← App.perform (.randomBytes seedSize)))
    fun e => return .error s!"cannot save an encrypted document: {oneLine (toString e)}"

/-- `diskStateAt` on the effect layer: the file of the grant `g` (the opened file) compared
with the `opened` bytes, read with the cap `opened.size` (`Op.readFile`); `.missing` when it
cannot be read. -/
def diskStateApp (opened : ByteArray) (g : Grant) : App DiskState :=
  App.tryCatch (do
      match ← App.perform (.readFile g opened.size .inputBytes) with
      | .ok b => return diskState opened (some b)
      | .error _ => return .changed)
    fun _ => return .missing

/-- **Atomic write** of `bytes` into the grant's file (`Op.writeFileAtomic`, the replaced
file's permissions kept; `resolve`: a symbolic link in the path is followed, so it stays one). -/
def writeAtomicApp (g : Grant) (bytes : ByteArray) (resolve : Bool := false) : App Unit :=
  App.perform (.writeFileAtomic g bytes true resolve)

/-! ## Status texts shared by the shells (task 11.3e2)

Pure texts the Tk viewer shows after a save and in Save As…, moved here from `Viewer` so the
native macOS shell shows the same words through the C API (`Shell.FfiMarks`). -/

/-- **The revision-retention suffix** (task 12.5) of a save status that deleted `n` saved
marks: `"; note: "` and `retentionText`; empty when nothing saved was deleted. -/
def retentionNote (n : Nat) : String :=
  if n == 0 then "" else "; note: " ++ retentionText n

#guard retentionNote 0 == ""

/-- **The status after a save** wrote `path`: `marks` new, changed or deleted marks (`0`: a
plain copy), `appended` bytes appended, `total` marks in the written file, the protection
`notes` (`notesFor`) and the retention suffix for `deleted` saved marks. -/
def savedStatus (path : String) (marks appended total : Nat) (notes : List String)
    (deleted : Nat) : String :=
  let what := if marks == 0 then "a copy (no changed marks)"
    else s!"{marks} new, changed or deleted mark(s) as an incremental update \
      ({appended} bytes appended)"
  s!"saved {what} to {path}; {total} marks in the file, the original bytes \
    unchanged at its start{notesText notes}{retentionNote deleted}"

#guard savedStatus "/d/a.pdf" 0 0 3 [] 0 ==
  "saved a copy (no changed marks) to /d/a.pdf; 3 marks in the file, the original bytes \
  unchanged at its start"
#guard (savedStatus "a.pdf" 2 900 2 [] 1).endsWith (retentionNote 1)

/-- The question when Save As… names the opened file `name` itself (not yet written by this
session). -/
def openedOverwriteQuestion (name : String) : String :=
  s!"Overwrite the opened file {name}? The marks are added to it; its present content is \
    kept unchanged inside it as the first revision."

#guard (openedOverwriteQuestion "a.pdf").startsWith "Overwrite the opened file a.pdf?"

end LeanPdf.Shell.App.Save
