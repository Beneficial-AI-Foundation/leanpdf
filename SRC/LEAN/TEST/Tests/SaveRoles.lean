import LeanPdf
import LeanPdf.Shell.App.Save

/-!
# Save refuses to supersede what is not a note (task 22.2, finding G6)

Plan.md §4 S8/C7, §6 Phase 22. Fixtures: `SRC/TEST/adversarial/save/` (`generate.py`), one-page
files whose page `/Annots` (or a highlight's `/Popup`) points at an object that is not one of
our annotations but carries what Save's read-back looks for (`/NM (leanpdf-mark-1)`, a mark
subtype, geometry):

* `annots-catalog.pdf`, `annots-pages.pdf`: the catalog / the page tree root, with their
  `/Type` — **not offered as a mark** (`Save.entryOf` takes a dictionary only when `/Type` is
  absent or `/Annot`);
* `annots-catalog-untyped.pdf`, `annots-info.pdf`: the catalog without `/Type`, the document
  information dictionary — offered, but **the save of an edit is refused** (`supOk` refuses an
  object number the trailer names);
* `annots-pages-untyped.pdf`: the page tree root without `/Type` — offered, the save of an
  edit is refused (superseding it would change the page tree: the strict reopen and the page
  list comparison of `Save.build` stop it);
* `popup-not-popup.pdf`: a highlight of ours whose `/Popup` is the page's font dictionary —
  the save of an edited comment succeeds with a **fresh** popup, the font untouched
  (`entryOf` uses a `/Popup` reference only when its target is a `/Subtype /Popup`
  dictionary).

Each file is driven through two saves (`Save.build`, the function the viewer's Save runs):
every offered mark recoloured, every note's text changed and a new note added; and every
offered mark deleted. In every case the save is refused or the result reopens strictly with
the target object byte for byte as before and the page list `(num, gen)` unchanged.
`control.pdf` (our own highlight with a real popup and our own note) checks that ordinary edit
and delete of our own marks keep passing. `Save.pageCheck` (the page-list comparison) is
checked directly on two different documents.

Task 29.4a: a page whose dictionary has a key of up to `maxNameLen` (255) raw non-ASCII bytes
takes a note (`runLongNames`). The writer spells each such byte `#xx`, so the key is three times as
long in the update; the lexer's limit counts decoded bytes, or the save would fail its own strict
re-parse from 86 bytes on.
-/

namespace LeanPdf.Tests.SaveRoles

open LeanPdf LeanPdf.Core
open LeanPdf.Shell.App
open LeanPdf.Shell.App.Marks (Store Mark)

/-- Report a failed check. -/
def check (ctx what : String) (ok : Bool) (detail : String := "") : IO Nat := do
  if ok then return 0
  IO.println s!"  FAIL {ctx}: {what} {detail}"
  return 1

/-- The fixture directory. -/
def dir : System.FilePath := "SRC/TEST" / "adversarial" / "save"

/-- A fixed date. -/
def date : String := "D:20261214120000Z"

/-- The limits of the suite. -/
def lim : Limits := {}

/-- Open strictly (as `Save.build` reopens its result). -/
def openStrict (bytes : ByteArray) : Except String Doc.Doc :=
  match Api.openBytes bytes { limits := lim, allowRepair := false } with
  | .ok d => .ok d.doc
  | .error e => .error e.message

/-- Object `n g` of `doc` as printed bytes (`none` when it is not a dictionary). -/
def objBytes (doc : Doc.Doc) (n g : Nat) : Option (List UInt8) :=
  (Doc.Nav.fetchDict doc lim n g).map fun d => Print.printObj (.dict d)

/-- The page list `(num, gen)` of `doc`. -/
def pageRefs (doc : Doc.Doc) : List (Nat × Nat) := doc.pages.toList.map fun p => (p.num, p.gen)

/-- The edit drive: every mark recoloured red, every note's text changed, a new note added. -/
def editAll (s : Store) : Store :=
  let s := s.marks.foldl (fun s m => (s.recolor m.id .red).setText m.id "edited") s
  (s.addNote 0 .yellow "new note" (.point ⟨300, 500⟩)).1

/-- The delete drive: every mark removed. -/
def deleteAll (s : Store) : Store := s.marks.foldl (fun s m => s.remove m.id) s

/-- What a fixture expects. -/
inductive Expect where
  /-- The planted object is not offered as a mark. -/
  | notOffered
  /-- Offered, and the save of the edit drive is refused. -/
  | refused
  /-- The save of the edit drive succeeds (with the target untouched). -/
  | saved
  deriving BEq, Repr

/-- One drive of one fixture: refused, or the target `t` and the page list unchanged. Returns
the failures and whether the save was refused. -/
def drive (ctx : String) (doc : Doc.Doc) (store : Store) (t : Nat × Nat) :
    IO (Nat × Bool × List Mark) := do
  match Save.build lim doc store date ByteArray.empty with
  | .error _ => return (0, true, [])
  | .ok (out, got, _) =>
    match openStrict out with
    | .error e => return (← check ctx "result reopens strictly" false e, false, got)
    | .ok d2 =>
      let mut f := 0
      f := f + (← check ctx s!"target {t.1} {t.2} reads back unchanged"
        (objBytes d2 t.1 t.2 == objBytes doc t.1 t.2 && (objBytes doc t.1 t.2).isSome))
      f := f + (← check ctx "page list unchanged" (pageRefs d2 == pageRefs doc))
      return (f, false, got)

/-- One adversarial fixture `name` with target object `t` and expectation `ex`. -/
def runFixture (name : String) (t : Nat × Nat) (ex : Expect) : IO Nat := do
  let ctx := s!"save-roles {name}"
  let path := dir / name
  unless ← path.pathExists do
    return ← check ctx "fixture present" false path.toString
  let bytes ← IO.FS.readBinFile path
  let .ok doc := openStrict bytes | check ctx "opens strictly" false
  let marks := Save.readMarks doc lim
  let offered := marks.any (·.id == 1)
  let mut f := 0
  f := f + (← check ctx "offered as a mark iff expected" (offered == (ex != .notOffered))
    (reprStr (marks.map (·.id))))
  let store := Store.load marks
  let (fe, refusedE, gotE) ← drive (ctx ++ " edit") doc (editAll store) t
  f := f + fe
  f := f + (← check ctx "edit save refused iff expected" (refusedE == (ex == .refused)))
  let (fd, _, _) ← drive (ctx ++ " delete") doc (deleteAll store) t
  f := f + fd
  if ex == .saved then
    -- popup-not-popup: the edited comment reads back (in a fresh popup).
    f := f + (← check ctx "edited comment reads back"
      (gotE.any fun m => m.isNote && m.text == "edited") (reprStr (gotE.map (·.text))))
  return f

/-- The control: ordinary edit and delete of our own highlight (with popup) and note. -/
def runControl : IO Nat := do
  let ctx := "save-roles control.pdf"
  let path := dir / "control.pdf"
  unless ← path.pathExists do
    return ← check ctx "fixture present" false path.toString
  let bytes ← IO.FS.readBinFile path
  let .ok doc := openStrict bytes | check ctx "opens strictly" false
  let marks := Save.readMarks doc lim
  let mut f := 0
  f := f + (← check ctx "three marks read (highlight, its comment, a note)"
    (marks.map (·.id) == [1, 2, 3]) (reprStr (marks.map (·.id))))
  let store := Store.load marks
  -- Edit: recolour the note, change the comment.
  let edited := ((store.recolor 3 .red).setText 2 "edited comment")
  match Save.build lim doc edited date ByteArray.empty with
  | .error e => f := f + (← check ctx "edit saves" false e)
  | .ok (out, got, n) =>
    f := f + (← check ctx "edit: three marks written (highlight, comment, note)" (n == 3) s!"{n}")
    f := f + (← check ctx "edit: read back"
      ((got.find? (·.id == 3)).any (·.color == .red) &&
        (got.find? (·.id == 2)).any (·.text == "edited comment")))
    match openStrict out with
    | .error e => f := f + (← check ctx "edit: reopens" false e)
    | .ok d2 =>
      f := f + (← check ctx "edit: the popup is superseded under its own number"
        (((Doc.Nav.fetchDict d2 lim 8 0).any fun pd =>
          Dict.get? pd (Name.ofString "Subtype") == some (.name (Name.ofString "Popup")) &&
          Dict.get? pd (Name.ofString "NM") ==
            some (.string "leanpdf-mark-1-popup-2".toUTF8)) &&
        objBytes d2 8 0 != objBytes doc 8 0))
  -- Delete: the highlight with its comment.
  match Save.build lim doc (store.removeWithComment 1) date ByteArray.empty with
  | .error e => f := f + (← check ctx "delete saves" false e)
  | .ok (out, got, _) =>
    f := f + (← check ctx "delete: only the note is left" (got.map (·.id) == [3])
      (reprStr (got.map (·.id))))
    match openStrict out with
    | .error e => f := f + (← check ctx "delete: reopens" false e)
    | .ok d2 =>
      let annots := (Doc.Nav.fetchDict d2 lim 3 0).bind fun pd => Dict.get? pd (Name.ofString "Annots")
      f := f + (← check ctx "delete: /Annots holds only the note" (annots == some (.array [.ref 9 0]))
        (reprStr annots))
  return f

/-- `Save.pageCheck` (the page-list comparison after the strict reopen) on two documents. -/
def runPageCheck : IO Nat := do
  let ctx := "save-roles pageCheck"
  let a ← IO.FS.readBinFile (dir / "control.pdf")
  let b ← IO.FS.readBinFile ("SRC/TEST" / "fixtures-write" / "annots" / "text.pdf")
  match openStrict a, openStrict b with
  | .ok da, .ok db =>
    let mut f := 0
    f := f + (← check ctx "same document passes" (Save.pageCheck da da).isNone)
    f := f + (← check ctx "a different page list is refused" (Save.pageCheck da db).isSome)
    return f
  | _, _ => check ctx "fixtures open" false

/-- A one-page file whose page dictionary has the key `name` (written raw, as a name may be). -/
def longNameFile (name : List UInt8) : ByteArray :=
  let objs : List ByteArray :=
    [ "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n".toUTF8,
      "2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n".toUTF8,
      "3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /".toUTF8 ++
        name.toByteArray ++ " true >>\nendobj\n".toUTF8 ]
  let pad (n : Nat) : String :=
    let d := toString n
    String.ofList (List.replicate (10 - d.length) '0') ++ d
  let (body, offs) := objs.foldl (fun (b, os) o => (b ++ o, os ++ [b.size]))
    ("%PDF-1.7\n".toUTF8, ([] : List Nat))
  body ++ ("xref\n0 4\n0000000000 65535 f \n" ++
    String.join (offs.map fun o => pad o ++ " 00000 n \n") ++
    s!"trailer\n<< /Size 4 /Root 1 0 R >>\nstartxref\n{body.size}\n%%EOF\n").toUTF8

/-- **A note on a page with a long non-ASCII key** (task 29.4a): saved for every length the
reader accepts, the key kept; one byte more is refused when the file is opened. -/
def runLongNames : IO Nat := do
  let mut f := 0
  for n in [85, 86, 255] do
    let ctx := s!"save-roles key of {n} bytes"
    let key : List UInt8 := List.replicate n 0xE4
    match openStrict (longNameFile key) with
    | .error e => f := f + (← check ctx "opens strictly" false e)
    | .ok doc =>
      let store := ((Store.load []).addNote 0 .yellow "a note" (.point ⟨300, 500⟩)).1
      match Save.build lim doc store date ByteArray.empty with
      | .error e => f := f + (← check ctx "the note saves" false e)
      | .ok (out, got, _) =>
        f := f + (← check ctx "the note reads back" (got.map (·.text) == ["a note"]))
        match openStrict out with
        | .error e => f := f + (← check ctx "reopens strictly" false e)
        | .ok d2 =>
          f := f + (← check ctx "the page keeps its key"
            ((Doc.Nav.fetchDict d2 lim 3 0).any fun pd =>
              Dict.get? pd ⟨key⟩ == some (.bool true) && (Dict.get? pd ⟨"Annots".toUTF8.toList⟩).isSome))
  f := f + (← check "save-roles key of 256 bytes" "refused at open"
    (match openStrict (longNameFile (List.replicate 256 0xE4)) with
      | .error _ => true
      | .ok _ => false))
  return f

/-- **Suite entry point.** -/
def run : IO Nat := do
  let mut f := 0
  for (name, t, ex) in [("annots-catalog.pdf", (1, 0), Expect.notOffered),
      ("annots-pages.pdf", (2, 0), .notOffered),
      ("annots-catalog-untyped.pdf", (1, 0), .refused),
      ("annots-info.pdf", (6, 0), .refused),
      ("annots-pages-untyped.pdf", (2, 0), .refused),
      ("popup-not-popup.pdf", (5, 0), .saved)] do
    f := f + (← runFixture name t ex)
  f := f + (← runControl)
  f := f + (← runPageCheck)
  f := f + (← runLongNames)
  IO.println s!"  save-roles: 7 fixtures, 4 long keys, {f} failure(s)"
  return f

end LeanPdf.Tests.SaveRoles
