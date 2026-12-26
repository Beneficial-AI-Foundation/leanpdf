import Std.Data.HashSet
import Tests.Fuzz.Common
import Std.Data.TreeSet
import LeanPdf.Shell.App.Save
import LeanPdf.Shell.Worker.Serve

/-!
# Fuzz target `writer`: random marks on random goldens (Plan.md §4 S8/C7, §6 Phase 9, §7; tasks 13.7, 29.8b)

The run-time counterpart of C7 (an incremental update appends to the original bytes and the
result reopens strictly with the marks in it), checked on random marks written into random
host documents. Hosts: the seed PDFs (`SRC/TEST/golden`, `SRC/TEST/fixtures-write` including its
encrypted fixtures, `SRC/TEST/adversarial`) that open **strictly** and have a page.

* `writeMarks` — `Core.Write.Annots.writeMarks` with random Core marks (highlights, some with a
  comment, its note's id and a popup box; notes, free text, ink; quads and points inside, across and
  far outside the page; empty, long and non-ASCII texts; odd dates and authors; sometimes a page
  out of range) and a random IV seed. **Property** when it returns bytes: (1) the output is the
  original followed by an update (`out.extract 0 n = bytes`, longer); (2) it reopens strictly
  (`Api.openBytes` with `allowRepair := false`, and `Core.Open.openFile` reports it not repaired);
  (3) every mark reads back: `Api.pageAnnotations` of its page lists an annotation with its `/NM`
  and its `/Subtype`. A refusal is fine (an invalid mark, a page out of range, a page over the
  annotation cap), except the writer's own self-check failure (`internal writer error`), which is a
  violation of C7.
* `save` — `Shell.App.Save.build`, what the viewers' Save writes, with a random store (all five
  colours; highlights with comments, notes at points and on selections, unmoved and dragged, near
  each other so that their icons make room; free text; ink), then two more saves of the written
  file: one of the store read back, unchanged, and one after random edits of it (recolour, new
  text, moves, removals, new strokes, new marks), so that supersessions and removals (`writeEdits`)
  run too; some texts have two notes. **Property**: each save that writes satisfies (1) and (2), and `Save.checkOutput`
  accepts the file once more: the same page list, every mark of the store as it was, and each note
  icon at the `/Rect` of the layout (`Store.allIcons`: the icon rules D26, D28, D29); the store read
  back (`Save.readStore`) has no unsaved change, and saving it writes nothing (checked for stores
  without a dragged icon: one dropped on a default place reads back as unmoved, which
  `Marks.settleIcons` documents, and may then be laid out elsewhere). A save refused with one
  of `build`'s own check failures (prefix, strict reopen, page list, read-back) is a violation, except on the hosts
  of `SRC/TEST/adversarial/save`, whose planted objects must be refused; other refusals (a certified document, a page out of range, a page over the annotation cap) are fine.
  A save is refused for the annotation cap exactly when the viewers' check of an edit
  (`Save.Room.problems` with the document facts, tasks 29.11, 29.11a) says so, with the same page and
  number. The highlight that has a comment and that comment are the same in the store read back
  (task 29.11a).
* Between two saves another program may change the file (`gOther`, one case in two; task 29.11a): it adds
  annotations to a page, up to the readers' cap or a little over it, takes popups of ours out of the
  page's list, or gives highlights a popup without a comment.

The size a budget scales with is the host document plus the marks (64 bytes per mark, 16 per
point, plus their texts; the Core marks for `writeMarks`, the shell marks for `save`): writing
and the strict re-parse are linear in both. With `--long`, `10^3 ..` marks, or marks with long
texts or many points, up to `--long-bytes` (`--recipe` `many-marks`, `many-points`, `long-texts`
picks one shape). The marks of a save are **not** capped (the old target stopped at 200, finding F4):
half of the long cases stay within `Annot.maxAnnots / 2` marks, so that most of them are written, and
the others may pass the readers' cap.

**Regression cases** (`regressions`), drawn in one case of forty: F4, 1,000 marks on one page
(`Save.build` was cubic in them: 22 to 39 s); F5, a page that would hold, or holds already, more
annotations than the readers look at (`Annot.maxAnnots`): the mark did not read back. Such a write
must be refused, and one that is not is a violation.

W1 (two highlights on the same quads and a comment: Save wrote the comment into both and its own check
refused the file), found by task 29.8b and fixed by 29.8d, was a known finding with a filter; the
generator still makes such stores (`gStore`), and no refusal by a check of Save is accepted.

That the indexed definitions behind Save (`normalize`, `edits`, `marksOf`, `verify`, the store
queries, `Store.load`) equal their definitions by scans is proved (task 29.8a), so the old target's
comparisons of them are not here.
-/

namespace LeanPdf.Fuzz.Writer

open LeanPdf LeanPdf.Fuzz LeanPdf.Core
open LeanPdf.Core.Raster.Geom (Pt Box)
open LeanPdf.Shell LeanPdf.Shell.App
open LeanPdf.Shell.App.Marks (Mark Color Store Kind Anchor)

/-- Limits of the writer target (the defaults). -/
def lim : Limits := Limits.default

/-- A host: its bytes and the opened document. -/
structure Host where
  /-- File name. -/
  file : String
  /-- Original bytes. -/
  bytes : ByteArray
  /-- The document (opened strictly). -/
  doc : Doc.Doc
  /-- What the viewers know of the annotation lists of its pages. -/
  room : Thunk Save.Room
  /-- A file of `SRC/TEST/adversarial/save`: an object of the page tree or the catalog is planted as
  one of our annotations, so a save that is refused by the check after it is right (22.2). -/
  planted : Bool

/-- The hosts among the seed files. -/
def hostsOf (files : Array (System.FilePath × ByteArray)) : Array Host :=
  files.filterMap fun (p, b) =>
    if !looksPdf b then none else
    match Api.openBytes b { allowRepair := false } with
    | .ok d => if d.doc.pages.size > 0 then some
        ⟨p.fileName.getD "?", b, d.doc, .mk fun _ => Worker.Serve.roomOf (Worker.Serve.factsOf d), (p.parent.bind (·.fileName)) == some "save"⟩ else none
    | .error _ => none

/-! ## Random values -/

/-- A random coordinate: inside a Letter page mostly, sometimes far outside or fractional. -/
def gCoord (g : Rng) : Rat × Rng :=
  let (k, g) := g.below 8
  match k with
  | 0 => let (n, g) := g.below 1000000000; ((n : Rat) * 1000, g)
  | 1 => let (n, g) := g.below 100000; (-(n : Rat), g)
  | 2 => let (n, g) := g.below 1000000; ((n : Rat) / 7919, g)
  | _ => let (n, g) := g.below 800; ((n : Rat), g)

/-- A random box; one in three is a word of a line of text: with `oneLine` always the same line, so
that icons meet and boxes repeat, else any line. -/
def gBox (g : Rng) (oneLine : Bool := true) : Box × Rng :=
  let (line, g) := g.oneIn 3
  if line then
    let (k, g) := g.below 12
    let x : Rat := ((100 + 9 * k : Nat) : Rat)
    let (l, g) := g.below 700000
    let y : Rat := if oneLine then 700 else 20 + (l : Rat) / 1000
    (⟨x, y, x + 8, y + 10⟩, g)
  else
  let (a, g) := gCoord g; let (b, g) := gCoord g; let (w, g) := g.below 200; let (h, g) := g.below 40
  (⟨a, b, a + w, b + h⟩, g)

/-- A random point. -/
def gPt (g : Rng) : Pt × Rng := let (x, g) := gCoord g; let (y, g) := gCoord g; (⟨x, y⟩, g)

/-- A random text of about `n` characters. -/
def gText (g : Rng) (n : Nat) : String × Rng :=
  let (k, g) := g.below 6
  let unit := match k with
    | 0 => "a"
    | 1 => "ü✓ "
    | 2 => "(paren) \\back\\ "
    | 3 => "😀漢"
    | 4 => "line\n"
    | _ => "\u0000\u0007\r"
  let (m, g) := g.below (n + 1)
  (String.join (List.replicate (m / max 1 unit.length) unit), g)

/-- `n` random elements. -/
def gList {α : Type} (f : Rng → α × Rng) (g : Rng) (n : Nat) : List α × Rng :=
  let (xs, g) := (List.range n).foldl (init := ([], g)) fun (acc, g) _ =>
    let (x, g) := f g; (x :: acc, g)
  (xs.reverse, g)

/-- A random RGB. -/
def gRgb (g : Rng) : Marks.Rgb × Rng :=
  let (r, g) := g.below 256; let (gg, g) := g.below 256; let (b, g) := g.below 256; ((r, gg, b), g)

/-- A random shell mark kind; `pts` points and `txt` characters at most. -/
def gKind (g : Rng) (pts txt : Nat) (oneLine : Bool := true) : Kind × Rng :=
  let (k, g) := g.below 5
  match k with
  | 0 | 1 => let (n, g) := g.below (pts + 1); let (qs, g) := gList (gBox · oneLine) g (max 1 n); (.highlight qs, g)
  | 2 =>
    let (t, g) := gText g txt
    let (a, g) := g.oneIn 2
    if a then let (p, g) := gPt g; (.note t (.point p), g)
    else
      let (n, g) := g.below (pts + 1); let (qs, g) := gList (gBox · oneLine) g (max 1 n)
      let (dragged, g) := g.oneIn 3
      let (p, g) := gPt g
      (.note t (.quads qs (if dragged then some p else none)), g)
  | 3 =>
    let (t, g) := gText g txt; let (p, g) := gPt g; let (s, g) := g.pick #[1, 10, 72, 500] 10
    let (c, g) := gRgb g
    (.freeText t p s c, g)
  | _ =>
    let (n, g) := g.below 3
    let (ss, g) := gList (fun g => let (m, g) := g.below (pts + 1); gList gPt g (max 1 m)) g (n + 1)
    let (w, g) := g.pick #[1, 6, 20, 2] 1
    let (o, g) := g.pick #[100, 40, 0, 1] 100
    let (c, g) := gRgb g
    (.ink ss w o c, g)

/-- The measure of a shell mark (64 bytes plus 16 per point plus its text). -/
def markSize (m : Mark) : Nat :=
  64 + match m.kind with
    | .highlight qs => 16 * qs.length
    | .note t (.quads qs _) => 16 * qs.length + t.utf8ByteSize
    | .note t _ => t.utf8ByteSize
    | .freeText t .. => t.utf8ByteSize
    | .ink ss .. => 16 * (ss.map List.length).sum

/-- The measure of a Core mark (64 bytes plus 16 per point plus its texts). -/
def coreSize (m : Write.Annots.Mark) : Nat :=
  64 + 16 * (m.quads.length + (m.strokes.map List.length).sum) + m.contents.utf8ByteSize +
    m.author.utf8ByteSize + m.date.utf8ByteSize

/-- A store of `n` random marks on `pages` pages (a page out of range in about one case in eight). -/
def gStore (g : Rng) (s : Store) (n pages pts txt : Nat) : Store × Rng :=
  (List.range n).foldl (init := (s, g)) fun (s, g) _ =>
    let (p, g) := g.below pages
    let (bad, g) := g.oneIn (8 * n)  -- about one case in eight has a page out of range
    let (c, g) := g.pick Color.all.toArray .yellow
    let (k, g) := gKind g pts txt (n ≤ 8)
    -- the viewer adds free text and ink in `.yellow` (their colour is the RGB of the kind)
    let c := match k with | .freeText .. | .ink .. => .yellow | _ => c
    let page := if bad then pages else p
    let s := (s.add page c k).1
    -- in one store of twenty or so a highlight is there twice (W1 of 29.8b)
    let (twice, g) := g.oneIn (20 * n)
    let s := if twice then match k with
        | .highlight _ => (s.add page .green k).1
        | _ => s
      else s
    -- one highlight in three gets a comment, sometimes with a dragged icon
    match k with
    | .highlight qs =>
      let (commented, g) := g.oneIn 3
      let (t, g) := gText g txt
      let (dragged, g) := g.oneIn 3
      let (dx, g) := g.below 60
      if !commented then (s, g) else
        -- (the corner is set here: `Store.moveNote` lays the page out for each call)
        let icon := qs.getLast?.bind fun b =>
          if dragged then some (Marks.cornerOf (Marks.iconAtSide Save.letterBox 8 (b.urx + dx) (b.ury + 7)))
          else none
        -- one text in three has another note, made before the comment or after it (29.11a)
        let (other, g) := g.below 6
        let note (s : Store) := (s.addNote page c s!"other {n}" (.quads qs none)).1
        let s := if other == 0 then note s else s
        let s := (s.addNote page c t (.quads qs icon)).1
        (if other == 1 then note s else s, g)
    | _ => (s, g)

/-- Random edits of a read-back store (supersessions and removals, task 9.5g), of at most 128 marks:
each edit goes through the whole store. -/
def gEdits (g : Rng) (s : Store) (pages : Nat) : Store × Rng :=
  let every := s.marks.size / 128 + 1
  let some_ := s.marks.toList.zipIdx.filterMap fun (m, i) => if i % every == 0 then some m else none
  some_.foldl (init := (s, g)) fun (s, g) m =>
    let (k, g) := g.below 8
    match k with
    | 0 =>
      -- the viewer recolours highlights and notes from the palette, editors by RGB
      let (c, g) := g.pick Color.all.toArray .red
      (if m.isEditor then s else s.recolor m.id c, g)
    | 1 => let (t, g) := gText g 20; (s.setText m.id t, g)
    | 2 => (s.remove m.id, g)
    | 3 =>
      let (dx, g) := g.below 50
      ((s.translate m.id (dx : Rat) 3).moveNote Save.letterBox m.id (dx : Rat) 3, g)
    | 4 => let (st, g) := gList gPt g 3; (s.addStroke m.id st, g)
    | 5 => let (r, g) := gRgb g; (s.setRgb m.id r, g)
    | 6 => gStore g s 1 pages 2 10
    | _ => (s, g)

/-- Core marks from a shell store, as `Save.toCore` would build them, plus random extras. -/
def gCoreMarks (g : Rng) (n pages pts txt : Nat) : List Write.Annots.Mark × Rng :=
  let (ms, g) := (List.range n).foldl (init := ([], g)) fun (acc, g) i =>
    let (p, g) := g.below pages
    let (bad, g) := g.oneIn (8 * n)  -- about one case in eight has a page out of range
    let (k, g) := g.below 4
    let (qs, g) := gList (fun g => let (b, g) := gBox g
      (Write.Annots.Quad.ofBox b.llx b.lly b.urx b.ury, g)) g (if k == 0 then 1 + i % (pts + 1) else i % 2)
    let (r, g) := gBox g
    let (t, g) := gText g txt
    let (a, g) := gText g 8
    let (date, g) := g.pick #["D:20261204120000Z", "", "D:x)(\\", "D:2026"] ""
    let (op, g) := g.pick #[1, 1 / 2, 0] (1 : Rat)
    let (ss, g) := gList (fun g => let (m, g) := g.below (pts + 1)
      gList (fun g => let (p, g) := gPt g; ((p.x, p.y), g)) g (max 1 m)) g (if k == 3 then 1 else 0)
    let kind := match k with
      | 0 => Write.Annots.Kind.highlight
      | 1 => .note
      | 2 => .freeText
      | _ => .ink
    let (popup, g) := g.oneIn 3
    let m : Write.Annots.Mark :=
      { page := if bad then pages else p, kind, quads := qs, rect := ⟨r.llx, r.lly, r.urx, r.ury⟩,
        color := (1 / 2, 1, 0), opacity := op, contents := t, id := i + 1, date,
        author := a, strokes := ss,
        commentId := if k == 0 && popup then some (n + i + 1) else none,
        popupRect := if k == 0 && popup then some ⟨r.llx, r.lly, r.llx + 8, r.lly + 8⟩ else none, fontSize := 12, lineWidth := 2 }
    (m :: acc, g)
  (ms.reverse, g)

/-! ## Checks -/

/-- Checks (1) and (2): the output extends the original and reopens strictly. -/
def extendsAndReopens (orig out : ByteArray) : Except String Api.Document :=
  if !(orig.size < out.size && out.extract 0 orig.size == orig) then
    .error "output is not the original followed by an update"
  else match Open.openFile lim out with
    | .ok od =>
      if od.repaired then .error "output reopens only through the repair path"
      else match Api.openBytes out { allowRepair := false } with
        | .ok d => .ok d
        | .error e => .error s!"output does not reopen strictly: {e.message}"
    | .error e => .error s!"output does not reopen: {Api.Error.message (.pdf e)}"

/-- Subtype name of a Core mark kind. -/
def subtypeOf : Write.Annots.Kind → String
  | .highlight => "Highlight"
  | .note => "Text"
  | .freeText => "FreeText"
  | .ink => "Ink"

/-- The `writeMarks` entry. -/
def runWriteMarks (h : Host) (marks : List Write.Annots.Mark) (seed : ByteArray) : Outcome :=
  match Write.Annots.writeMarks lim h.doc marks seed with
  | .error e =>
    let msg := Api.Error.message (.pdf e)
    ⟨classify (.error e : Except Error Unit),
      if (msg.splitOn "internal writer error").length > 1 then some s!"writer self-check: {msg}"
      else none, none⟩
  | .ok out =>
    match extendsAndReopens h.bytes out with
    | .error why => ⟨0, some why, none⟩
    | .ok d =>
      -- each page's annotations read once (a lookup per mark would make this check quadratic)
      let pages := (Std.TreeSet.ofList (marks.map (·.page)) : Std.TreeSet Nat).toList
      let seen : Std.HashSet (Nat × String × String) := pages.foldl (init := {}) fun acc p =>
        match Api.pageAnnotations d p with
        | .ok as => as.foldl (fun acc a => match a.name with
            | some n => acc.insert (p, n, a.subtype)
            | none => acc) acc
        | .error _ => acc
      ⟨0, (marks.find? fun m =>
          !seen.contains (m.page, Write.Annots.nmOf m.id, subtypeOf m.kind)).map fun m =>
        s!"mark {m.id} ({subtypeOf m.kind}, page {m.page}) does not read back", none⟩

/-- Messages of `Save.build`'s own checks, and of the writer about a plan it cannot carry out (a refusal
with one of these is a violation). -/
def checkFailures : List String :=
  ["internal", "does not reopen strictly", "would change the page list", "is missing after the write",
   "reads back differently", "is in the written file", "is still in the written file",
   -- the writer's refusals of a plan that Save should not make (task 29.11a)
   "a removed annotation is not on page", "an object is superseded twice"]

/-- Whether the viewers' check and the outcome of a save of `s` disagree on the annotation cap (see the
module doc). `refusal`: the message of the save, `none` when it wrote. -/
def capDisagrees (room : Save.Room) (s : Store) (refusal : Option String) : Option String :=
  let problem := (room.problems s).head?.map fun (p, n) => Write.Annots.capText p n
  match refusal, problem with
  | some msg, some why => if (msg.splitOn "annotations, more than the").length > 1 && msg != why then
      some s!"the save says: {msg}; the check: {why}" else none
  | some msg, none => if (msg.splitOn "annotations, more than the").length > 1 then
      some s!"the save is refused, the marks were not: {msg}" else none
  | none, some why => some s!"written, but the check refuses it: {why}"
  | none, none => none

/-- The highlights that have a comment, each with its comment's id. -/
def owners (s : Store) : List (Nat × Nat) :=
  let ix := s.commentIndex
  (s.marks.toList.filterMap fun m => (ix.commentOf m).map fun c => (m.id, c.id)).mergeSort
    fun a b => a.1 ≤ b.1

/-- What another program does to a file with marks of ours, on one page that has some (task 29.11a;
see the module doc). `none` when there is nothing to do it to, or the writer refuses. -/
def gOther (g : Rng) (d : Api.Document) : Option (ByteArray × Api.Document) × Rng :=
  let es := Save.scan d.doc.withWindow lim
  let (i, g) := g.below (max 1 es.length)
  let (kind, g) := g.below 4
  let (extra, g) := g.below 4
  match es[i]? with
  | none => (none, g)
  | some e =>
    let p := e.mark.page
    let name (s : String) : Name := Name.ofString s
    let annot (sub : String) (rest : Dict) : Dict := [(name "Type", .name (name "Annot")),
      (name "Subtype", .name (name sub)), (name "Rect", .array [.int 9, .int 9, .int 99, .int 90])] ++ rest
    let have_ := (Write.Annots.pageList lim d.doc p).elim 0 List.length
    let full := List.replicate (Annot.maxAnnots + extra - 1 - have_) (annot "Square" [])
    let mine := (es.filter (·.mark.page == p)).take 64
    let edit : Write.Incremental.PageEdit × List Write.Incremental.Supersede := match kind with
      | 0 => (⟨p, [], full⟩, [])
      | 1 => (⟨p, (mine.filter (·.popupListed > 0)).filterMap (·.popup), []⟩, [])
      | 2 => (⟨p, (mine.filter (·.popupListed > 0)).filterMap (·.popup), full⟩, [])
      | _ =>
        let base := Write.Incremental.firstNew d.doc
        let bare := (mine.filter fun e => e.mark.isHighlight && e.popup.isNone && e.comment.isEmpty).filterMap
          fun e => e.ref.bind fun r => match d.doc.getObjectC lim r.1 r.2 with
            | .ok (.obj (.dict x)) => some (r, x)
            | _ => none
        (⟨p, [], bare.map (fun (r, _) => annot "Popup" [(name "Parent", .ref r.1 r.2)]) ++ full⟩,
          bare.zipIdx.map fun ((r, x), k) =>
            (r.1, r.2, Write.Incremental.setKey x (name "Popup") (.ref (base + k) 0)))
    if edit.1.add.isEmpty && edit.1.remove.isEmpty then (none, g) else
    match Write.Incremental.writeUpdate lim d.doc [edit.1] edit.2 with
    | .error _ => (none, g)
    | .ok out => ((Api.openBytes out { allowRepair := false }).toOption.map fun d => (out, d), g)

/-- One save: the property, and the written document with its store. As in the document worker
(`Serve.saveBuildOf`, `factsOf`) the calls run on the document with a call window; without it
`Save.build` decodes the containers of `objstm-redecode.pdf` again for every annotation. -/
def saveOnce (orig : ByteArray) (doc : Doc.Doc) (room : Save.Room) (s : Store)
    (date : String) (seed : ByteArray) : Except String (Option (ByteArray × Api.Document × Store)) :=
  let built := Save.build lim doc.withWindow s date seed
  match capDisagrees room s (match built with | .error e => some e | .ok _ => none) with
  | some why => .error s!"the annotation cap: {why}"
  | none =>
  match built with
  | .error msg =>
    if checkFailures.any (fun f => (msg.splitOn f).length > 1) then .error s!"save refused by its check: {msg}"
    else .ok none
  | .ok (out, got, n) =>
    if n == 0 then
      if out == orig then .ok none else .error "nothing to write, but the bytes changed"
    else match extendsAndReopens orig out with
      | .error why => .error why
      | .ok d =>
        -- The checks of the read-back once more, with every mark counted as just written.
        let icons := s.allIcons fun p => (Save.pageBox doc p).getD Save.letterBox
        let facts := s.markFacts
        let noteOnly : Marks.Icons := s.marks.foldl (fun r m =>
          if facts.isComment m then r.erase m.id else r) icons
        match Save.checkOutput lim (Save.pageRefs doc) out s noteOnly (s.marks.toList.map (·.id)) [] with
        | .error why => .error s!"read-back: {why} ({got.length} marks read)"
        | .ok _ =>
          let back := Save.readStore d.doc.withWindow lim
          if owners back != owners s then .error "a highlight has another comment after the save"
          else .ok (some (out, d, back))

/-- The `save` entry (see the module doc). -/
def runSave (h : Host) (s : Store) (g : Rng) (date : String) (seed : ByteArray) : Outcome :=
  match saveOnce h.bytes h.doc h.room.get s date seed with
  | .error why =>
    if h.planted && (why.splitOn "save refused by its check").length > 1 then ⟨1, none, none⟩
    else ⟨0, some why, none⟩
  | .ok none => ⟨1, none, none⟩
  | .ok (some (out, d2, s2)) =>
    let doc2 := d2.doc
    if s2.dirty then ⟨0, some "the store read back has unsaved changes", none⟩
    else match Save.build lim doc2.withWindow s2 date seed with
    | .error why => ⟨0, some s!"unchanged save: {why}", none⟩
    | .ok (out2, _, n) =>
      if (n != 0 || out2 != out) && !s.marks.any (·.iconMoved) then ⟨0, some s!"an unchanged save writes {n} marks", none⟩
      else
        let (other, g) := g.oneIn 2
        let (changed, g) := if other then gOther g d2 else (none, g)
        let (out, d2) := changed.getD (out, d2)
        let facts := Worker.Serve.factsOf d2
        let (s3, _) := gEdits g facts.store.toStore d2.doc.pages.size
        match saveOnce out d2.doc (Worker.Serve.roomOf facts) s3 date seed with
        | .error why => ⟨0, some s!"second save{if changed.isSome then " (changed by another program)" else ""}: {why}", none⟩
        | .ok _ => ⟨0, none, none⟩

/-- Long-input shapes (`--recipe`). -/
def shapes : Array String := #["many-marks", "many-points", "long-texts"]

/-- What a case writes: the marks of `save`, those of `writeMarks`, and whether both must be
refused. -/
structure Job where
  /-- The host. -/
  host : Host
  /-- The store `save` writes. -/
  store : Store
  /-- The marks `writeMarks` writes. -/
  core : List Write.Annots.Mark
  /-- A write that is not refused is a violation. -/
  refuse : Bool := false
  /-- How the job was made. -/
  desc : String

/-- `n` marks on page 0: highlights in columns, every fourth with its comment, every fourth a note
at a point. -/
def manyMarks (n : Nat) : Store × List Write.Annots.Mark :=
  let b (i : Nat) : Box := ⟨(i % 50 * 12 : Nat), (i / 50 * 9 : Nat), (i % 50 * 12 + 10 : Nat), (i / 50 * 9 + 8 : Nat)⟩
  let s : Store := (List.range n).foldl (fun s i => (s.add 0 .yellow (match i % 4 with
    | 1 => .note s!"comment {i}" (.quads [b (i - 1)] none)
    | 3 => .note s!"note {i}" (.point ⟨(b i).llx, (b i).lly⟩)
    | _ => .highlight [b i])).1) {}
  let core (i : Nat) : Write.Annots.Mark :=
    { page := 0, kind := .highlight, quads := [Save.quadOf (b i)], rect := ⟨0, 0, 0, 0⟩,
      color := (1, 1, 0), id := i + 1, date := "" }
  (s, (List.range n).map core)

/-- The regression cases of the findings F4 and F5 on the hosts at hand (see the module doc). -/
def regressions (hosts : Array Host) : Array Job :=
  let small := hosts.filter fun h => h.file == "classic.pdf" || h.file == "minimal-valid.pdf"
  let full := hosts.filter fun h => h.file == "objstm-annots.pdf"
  small.flatMap (fun h =>
    let (s, c) := manyMarks 1000
    let (s5, c5) := manyMarks (2 * Annot.maxAnnots)
    #[{ host := h, store := s, core := c, desc := "F4 " },
      { host := h, store := s5, core := c5, refuse := true, desc := "F5 " }]) ++
  full.map fun h =>
    let (s, c) := manyMarks 1
    { host := h, store := s, core := c, refuse := true, desc := "F5 full page " }

/-- One job. -/
def genJob (cfg : Config) (hosts : Array Host) (old : Array Job) (g : Rng) : Option Job × Rng :=
  let (again, g) := g.oneIn 40
  if again && !old.isEmpty && cfg.recipe.isNone then
    let (i, g) := g.below old.size
    (old[i]?, g)
  else
    let (hi, g) := g.below hosts.size
    match hosts[hi]? with
    | none => (none, g)
    | some host =>
      let pages := host.doc.pages.size
      let (n, pts, txt, g) : Nat × Nat × Nat × Rng :=
        if cfg.long then
          let (k, g) := g.below 3
          let k := (cfg.recipe.bind fun r => shapes.findIdx? (· == r)).getD k
          let (r, g) := repCount g 64 cfg.longBytes
          match k with
          | 0 => let (free, g) := g.oneIn 2      -- many marks
            (if free then r else min r (Annot.maxAnnots / 2), 2, 8, g)
          | 1 => (3, r / 4 + 1, 8, g)            -- many points
          | _ => (3, 2, min (r * 64) cfg.longBytes / 3, g)   -- long texts
        else let (n, g) := g.below 8; (n + 1, 4, 40, g)
      let (store, g) := gStore g {} n pages pts txt
      let (core, g) := gCoreMarks g n pages pts txt
      (some { host, store, core, desc := s!"points {pts} text {txt} " }, g)

/-- One case. -/
def genCase (cfg : Config) (hosts : Array Host) (old : Array Job) (g : Rng) : Case × Rng :=
  let (job?, g) := genJob cfg hosts old g
  let (seed, g) := g.bytes 64
  let (date, g) := g.pick #["D:20261204120000Z", "D:19991231235959+01'00'", ""] ""
  let (g2, g) := g.next
  match job? with
  | none => ({ input := .empty, work := 0, desc := "no host", run := fun _ => none }, g)
  | some j =>
    let storeSize := (j.store.marks.toList.map markSize).sum
    let coreMarksSize := (j.core.map coreSize).sum
    let summary := s!"{j.desc}store {j.store.marks.size} marks; core {j.core.length} marks"
    let run (k : Nat) : Option Outcome :=
      let r := if k == 0 then runWriteMarks j.host j.core seed else runSave j.host j.store ⟨g2⟩ date seed
      some (if j.refuse && r.cls == 0 && r.violation.isNone then
        { r with violation := some "written, but the page holds more annotations than readers look at" }
      else r)
    let size := j.host.bytes.size
    ({ input := j.host.bytes ++ summary.toUTF8, work := size + max storeSize coreMarksSize,
       workOf := some fun k => size + (if k == 0 then coreMarksSize else storeSize),
       desc := s!"host {j.host.file} ({size} bytes), {summary}", run }, g)

/-- Budgets (microseconds per KiB of host plus marks). -/
def budgetUs : Array Nat := #[20000, 40000]

/-- The `writer` target. -/
def target : Target where
  name := "writer"
  entries := #["writeMarks", "save"]
  maxRssMiB := 2048
  budgetUs := budgetUs
  recipeNames := shapes
  seedDirs := ["SRC/TEST/golden", "SRC/TEST/fixtures-write", "SRC/TEST/adversarial"]
  load cfg files := do
    let hosts := hostsOf files
    IO.println s!"fuzz: [writer] hosts (strictly opening PDFs with a page)={hosts.size}"
    return genCase cfg hosts (regressions hosts)

end LeanPdf.Fuzz.Writer
