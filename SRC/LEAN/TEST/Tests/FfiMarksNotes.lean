import LeanPdf.Shell.FfiMarks
import Tests.Worker
import Tests.WriteAnnots

/-!
# The C API's notes (task 16.5)

Plan.md §6 Phase 16 ("Notes UX"; exit criterion M16 (1), (3), (4)). The exports of
`LeanPdf.Shell.FfiMarks` the macOS app's note icon and note editor call, driven as the C side
(`SRC/NATIVE/macos/leanpdf_marks.c`) drives them, on the write fixture (`SRC/TEST/fixtures-write/annots/
text.pdf`, two 300 × 200 pages: not US Letter, so the page boxes matter):

* `moveNote`: a drag sealed on the press and merged is one undo step; a point note moves its
  point, a quad note only its icon (`Mark.iconMoved`, the listed leader line); a highlight is
  not moved as a note; undo puts the icon back;
* the moved notes survive `saveBuild` (through the document workers, task 29.12a) and a new store of
  the saved bytes (the C7 read-back), and the bytes are `testSave`'s, the in-process result;
* XFDF export and `xfdfImport` round-trip a moved note, and an unmoved quad note near the
  page's right edge, whose icon is clamped there, imports unmoved — the import places icons in
  the document's page boxes (without them, US Letter, it would come back moved);
* `noteEvent`: the editor's mode kept in the handle, `Note.step`'s effects in their codes, the
  mode kept across an edit and undo, an unknown event refused;
* two highlights on one text with a comment (task 29.8d, `shared`): saved through the workers; the
  comment is listed in the colour of the first highlight, and of the second one once the first is
  deleted; a point note clicked near the page's corner is listed where its icon is (`edge`);
* a full page (task 29.11, `full`): with 4,090 annotations of another program on it, six marks are
  added and every kind of seventh mark is refused with the store unchanged, a file of XFDF marks that
  do not all fit is refused as a whole, the save succeeds, and another page still takes marks;
* a page over the cap (task 29.11a, `overFull`): the first of two highlights goes and the second one has
  the comment, without a new annotation; a comment that cannot be emptied is refused by `setText` and by
  `noteEvent`, whose editor stays in edit mode;
* `noteGlyph`: the paths have one segment per `Core.Write.Annots.noteGlyph` segment.
-/

namespace LeanPdf.Tests.FfiMarksNotes

open LeanPdf LeanPdf.Core
open LeanPdf.Shell.FfiMarks

/-- Reports a failed check; 1 on failure. -/
def check (what : String) (ok : Bool) (detail : String := "") : IO Nat := do
  if ok then return 0
  IO.println s!"  FAIL ffi-marks-notes: {what} {detail}"
  return 1

/-- The fixture (two 300 × 200 pages). -/
def fixture : System.FilePath := "SRC" / "TEST" / "fixtures-write" / "annots" / "text.pdf"

/-- A fixed save / export date. -/
def date : String := "D:20261204120000Z"

/-- The mark `id` of a handle's store. -/
def markOf (h : Handle) (id : USize) : Option Shell.App.Marks.Mark := h.store.find? id.toNat

/-- The icon box of mark `id` as the page layout places it (`Store.screenIcons` in its page's
box). -/
def iconOf (h : Handle) (id : USize) : Option Raster.Geom.Box :=
  (markOf h id).bind fun m => (h.store.screenIcons (boxOf h m.page) m.page).get? id.toNat

/-- The icon box of note `m` of store `s` on page box `pb`, as the page layout places it. -/
def iconIn (s : Shell.App.Marks.Store) (pb : Raster.Geom.Box) (m : Shell.App.Marks.Mark) :
    Option Raster.Geom.Box :=
  (s.screenIcons pb m.page).get? m.id

/-- The notes of a store, oldest first. -/
def notesOf (h : Handle) : List Shell.App.Marks.Mark :=
  h.store.marks.toList.filter (·.isNote)

/-- The undo depth. -/
def depth (h : Handle) : Nat := h.hist.past.length

/-- One note-editor step: the mode numbers and the effects (code, id, text). -/
def step (h : Handle) (code : UInt8) (id : USize := 0) (text : String := "") :
    Except String (Handle × List Nat × List (Nat × Nat × String)) := do
  let (h', nums, texts) ← noteEvent h code id text
  let ns := nums.toList.map (·.toNat)
  let rec pairs : List Nat → List (Nat × Nat)
    | a :: b :: rest => (a, b) :: pairs rest
    | _ => []
  let ps := pairs (ns.drop 2)
  return (h', ns.take 2, (ps.zip texts.toList).map fun ((c, i), t) => (c, i, t))

/-- The store of the document `bytes`, opened in a document worker as the C side opens it
(`Ffi.V2.openBytes`). -/
def storeOf (bytes : ByteArray) : IO (Except String Handle) := do
  let exe := (← IO.currentDir) / ".lake" / "build" / "bin" / Shell.Worker.workerFileName
  try
    match ← Shell.Ffi.V2.openBytes (← Shell.Ffi.V2.openingNew 0) bytes exe.toString 0 0 0 "" with
    | some d => return .ok (create d)
    | none => return .error "the open was given up"
  catch e => return .error (toString e)

/-- Closes the worker of a store's document. -/
def close (h : Handle) : IO Unit := do
  if let some d := h.doc.doc then d.session.shutdown

/-- The suite (see the module doc). -/
def run : IO Nat := do
  let bytes ← IO.FS.readBinFile fixture
  match ← storeOf bytes with
  | .error e => check "create (needs `lake build worker`)" false e
  | .ok h0 =>
    let f ← try pure ((← checks h0) + (← shared h0) + (← edge h0)) finally close h0
    let f := f + (← overFull)
    match ← storeOf (Worker.foreignHost 4090) with
    | .error e => return f + (← check "create for the full page" false e)
    | .ok h0 => try return f + (← full h0) finally close h0
where
 /-- Two highlights on one text with a comment. -/
 shared (h0 : Handle) : IO Nat := do
  let mut f := 0
  let q : FloatArray := ⟨#[38, 114, 210, 136]⟩
  let .ok (h, a) := addHighlight h0 0 0 q | check "shared: first highlight" false
  let .ok (h, b) := addHighlight h 0 1 q | check "shared: second highlight" false
  let .ok (h, c) := addComment h b "shared" | check "shared: comment" false
  f := f + (← check "shared: the first highlight's comment is the same note"
    (match addComment h a "again" with | .ok (h', i) => i == c && h'.store.marks.size == 3 | _ => false))
  -- Of each listed mark: its palette colour and whether it is a comment.
  let listed (h : Handle) (id : USize) : List Float := match markOf h id with
    | some m => let ns := (markNums h ∅ [] m).toList; [ns[2]?.getD 9, ns[7]?.getD 9]
    | none => []
  f := f + (← check "shared: the comment has the first highlight's colour" (listed h c == [0, 1]))
  match ← saveBuild h ByteArray.empty date 0 with
  | .error (_, e) => f := f + (← check "shared: save" false e)
  | .ok (out, nums, _) =>
    f := f + (← check "shared: three marks written, three in the file"
      (nums.toList.take 2 == [3, 3]) (reprStr nums.toList))
    match ← storeOf out with
    | .error e => f := f + (← check "shared: reopen" false e)
    | .ok h2 =>
      let .ok (h3, _) := delete h2 a | do close h2; return ← check "shared: delete the first" false
      f := f + (← check "shared: the comment stays, in the second highlight's colour"
        (listed h2 c == [0, 1] && listed h3 c == [1, 1] && (markOf h3 a).isNone))
      match ← saveBuild h3 ByteArray.empty date 0 with
      | .error (_, e) => f := f + (← check "shared: save without the first" false e)
      | .ok (_, nums, _) => f := f + (← check "shared: two marks are left"
          ((nums.toList.drop 1).take 1 == [2]) (reprStr nums.toList))
      f := f + (← check "shared: undo" (match undoRedo h3 1 with
        | .ok (h, _) => listed h c == [0, 1] && !h.store.dirty | _ => false))
      close h2
  return f
 /-- A note clicked near the lower right corner of the 300 × 200 page. -/
 edge (h0 : Handle) : IO Nat := do
  let .ok (h, n) := addNote h0 0 0 "corner" 0 ⟨#[298, 3]⟩ | check "edge: add" false
  check "edge: the point is where the icon is"
    ((markOf h n).any (·.kind.same (.note "corner" (.point ⟨286, 14⟩))) &&
      iconOf h n == some ⟨286, 0, 300, 14⟩)
 /-- A page of 4,090 annotations of another program. -/
 full (h0 : Handle) : IO Nat := do
  let mut f := 0
  let why := "page 1 would hold 4097 annotations, more than the 4096 a PDF reader here looks at"
  let refused (what : String) (r : EditResult) : IO Nat := match r with
    | .ok _ => check s!"full: {what} is refused" false
    | .error e => check s!"full: {what} is refused in words" (e == s!"not added: {why}") e
  let q (i : Nat) : FloatArray := ⟨#[72, Float.ofNat (100 + 20 * i), 200, Float.ofNat (110 + 20 * i)]⟩
  -- Six: a highlight with its comment (2), a point note, a text box, a drawing, a highlight.
  let six : EditResult := do
    let (h, a) ← addHighlight h0 0 0 (q 0)
    let (h, _) ← addComment h a "comment"
    let (h, _) ← addNote h 0 1 "note" 0 ⟨#[300, 500]⟩
    let (h, _) ← addFreeText h 0 "text" 100 400 12 0
    let (h, _) ← addInk h 0 ⟨#[10, 10, 50, 50]⟩ 2 100 0
    addHighlight h 0 2 (q 1)
  let .ok (h, last) := six
    | check "full: six are added" false (match six with | .error e => e | _ => "")
  f := f + (← refused "a highlight" (addHighlight h 0 0 (q 2)))
  f := f + (← refused "a note" (addNote h 0 0 "n" 0 ⟨#[300, 600]⟩))
  f := f + (← refused "a comment" (addComment h last "c"))
  f := f + (← refused "a text box" (addFreeText h 0 "t" 100 300 12 0))
  f := f + (← refused "a drawing" (addInk h 0 ⟨#[10, 10]⟩ 2 100 0))
  f := f + (← check "full: page 2 takes a mark" ((addHighlight h 1 0 (q 0)).toOption.isSome))
  f := f + (← check "full: a deletion makes room" (match delete h last with
    | .ok (h, _) => (addNote h 0 0 "n" 0 ⟨#[300, 600]⟩).toOption.isSome
    | .error _ => false))
  match ← saveBuild h ByteArray.empty date 0 with
  | .error (_, e) => f := f + (← check "full: the save succeeds with six" false e)
  | .ok (_, nums, _) => f := f + (← check "full: the save succeeds with six"
      (nums.toList.take 2 == [6, 6]) (reprStr nums.toList))
  -- XFDF: the six marks fit once; nothing of a file of seven is taken; the marks already there are.
  let .ok xml ← xfdfExport h "" date 0 | check "full: export" false
  let count (r : Except String (Handle × FloatArray × Array String)) : List Float := match r with
    | .ok (_, ns, _) => ns.toList.take 2
    | .error _ => []
  f := f + (← check "full: importing six marks" (count (xfdfImport h0 xml) == [6, 0]))
  f := f + (← check "full: importing them again" (count (xfdfImport h xml) == [0, 6]))
  let .ok (h1, _) := addHighlight h0 0 3 (q 5) | check "full: one highlight" false
  f := f + (← check "full: a file that does not fit is refused as a whole"
    (match xfdfImport h1 xml with | .error e => e == s!"nothing imported: {why}" | .ok _ => false))
  return f
 /-- A page over the cap (task 29.11a; see the module doc). The files are the store's own saves, to which
 another program adds annotations. -/
 overFull : IO Nat := do
  let mut f := 0
  let bytes ← IO.FS.readBinFile fixture
  let .ok d := Api.openBytes bytes | check "over: open" false
  let q := Tests.WriteAnnots.textQuads
  let one := (({} : Shell.App.Marks.Store).add 0 .yellow (.highlight q)).1
  let note (s : Shell.App.Marks.Store) (t : String) := (s.addNote 0 .yellow t (.quads q none)).1
  let filled (s : Shell.App.Marks.Store) : Except String Handle := do
    let (d1, _) ← Tests.WriteAnnots.saveInto d s
    let d2 ← Tests.WriteAnnots.otherProgram d1
      (List.replicate Annot.maxAnnots (Tests.WriteAnnots.otherAnnot "Square"))
    return ofFacts d2.doc.file.bytes (Shell.Worker.Serve.factsOf d2)
  match filled (note (one.add 0 .green (.highlight q)).1 "c") with
  | .error e => f := f + (← check "over: two highlights" false e)
  | .ok h => f := f + (← check "over: the first highlight is deleted" (match delete h 1 with
      | .ok (h', _) => (h.doc.room.problems h'.store).isEmpty && !(h.store.marks == h'.store.marks)
      | .error _ => false))
  match filled (note (note one "older") "c") with
  | .error e => f := f + (← check "over: two notes" false e)
  | .ok h =>
    let why := s!"page 1 would hold {Annot.maxAnnots + 3} annotations, more than the 4096 a PDF reader here \
      looks at"
    f := f + (← check "over: the comment is not emptied"
      (match setText h 3 "" with | .error e => e == s!"not changed: {why}" | .ok _ => false))
    f := f + (← check "over: its text changes" (setText h 3 "new").toOption.isSome)
    let edited := do
      let (h, _, _) ← noteEvent h 0 3 ""
      noteEvent h 2 0 ""
    f := f + (← check "over: the editor stays open" (match edited with
      | .ok (h, _, _) => noteModeOf h == #[2, 3] &&
        (match noteEvent h 4 0 "" with | .error e => e == s!"note not changed: {why}" | .ok _ => false) &&
        (noteEvent h 4 0 "new").toOption.isSome
      | .error _ => false))
  return f
 /-- The checks on the fixture's store. -/
 checks (h0 : Handle) : IO Nat := do
  let mut f := 0
  let some pb0 := h0.doc.pageBox 0 | check "page box" false
  f := f + (← check "the fixture's page is not US Letter" (pb0 == ⟨0, 0, 300, 200⟩))
  -- a point note, a highlight with its comment, and a note on quads near the right edge
  let pt : FloatArray := ⟨#[50, 150]⟩
  let .ok (h, pn) := addNote h0 0 0 "point" 0 pt | check "add point note" false
  let .ok (h, hl) := addHighlight h 0 2 ⟨#[38, 114, 210, 136]⟩ | check "add highlight" false
  let .ok (h, cm) := addComment h hl "comment" | check "add comment" false
  let .ok (h, en) := addNote h 0 0 "edge" 1 ⟨#[200, 180, 290, 196]⟩ | check "add edge note" false
  f := f + (← check "the edge note's icon is clamped at the page's upper right corner (D29)"
    (iconOf h en == some ⟨287.2, 187.2, 300, 200⟩) (reprStr (iconOf h en)))
  -- one drag: seal on the press, merged steps
  let d0 := depth h
  let h := sealStep h
  let .ok (h, _) := moveNote h pn 5 (-5) 1 | check "drag step 1" false
  let .ok (h, _) := moveNote h pn 5 (-5) 1 | check "drag step 2" false
  let .ok (h, _) := moveNote h pn 5 (-5) 1 | check "drag step 3" false
  f := f + (← check "one drag is one undo step" (depth h == d0 + 1) s!"{d0} -> {depth h}")
  f := f + (← check "the point note moved by the drag"
    ((markOf h pn).map (·.kind.same (.note "point" (.point ⟨65, 135⟩))) == some true))
  let h := sealStep h
  f := f + (← check "the comment's icon is at the end of its text (D29)"
    (iconOf h cm == some ⟨209, 135, 223, 149⟩) (reprStr (iconOf h cm)))
  let .ok (h, _) := moveNote h cm 41 17 1 | check "move the comment" false
  f := f + (← check "a sealed press starts a step of its own" (depth h == d0 + 2))
  f := f + (← check "the comment's icon moved, its quads and its tie kept"
    ((markOf h cm).any (·.iconMoved) && iconOf h cm == some ⟨250, 152, 264, 166⟩ &&
      (markOf h cm).map (·.quads) == some [⟨38, 114, 210, 136⟩] &&
      (((markOf h hl).bind h.store.commentOf).map (·.id)) == some cm.toNat)
    (reprStr (iconOf h cm)))
  f := f + (← check "the moved comment's leader line"
    ((markOf h cm).bind (leaderOf (iconOf h cm)) == some (⟨210, 136⟩, ⟨250, 152⟩)))
  f := f + (← check "a highlight is not moved as a note"
    (match moveNote h hl 1 1 0 with | .error _ => true | .ok _ => false))
  f := f + (← check "a NaN offset is refused"
    (match moveNote h pn (0 / 0) 1 0 with | .error _ => true | .ok _ => false))
  -- the listing carries the moved flag and the leader line (the last 6 numbers of a mark)
  let (ids, _, _) := list h 0 0
  f := f + (← check "listed" (ids.size == 4))
  match markOf h cm with
  | none => f := f + (← check "the comment is listed" false)
  | some c =>
    let cmNums := (markNums h (h.store.screenIcons (boxOf h c.page) c.page) (h.store.changedSaved.map (·.id)) c).toList
    f := f + (← check "the comment's listed numbers end with moved and its leader"
      (cmNums.drop (cmNums.length - 6) == [1, 1, 210, 136, 250, 152])
      (reprStr (cmNums.drop (cmNums.length - 6))))
  -- undo puts the icon back; redo moves it again; the editor's mode is kept
  let .ok (hu, _) := undoRedo h 1 | check "undo" false
  f := f + (← check "undo: the comment's icon is back" (!(markOf hu cm).any (·.iconMoved)))
  let .ok (h, _) := undoRedo hu 0 | check "redo" false
  f := f + (← check "redo: moved again" ((markOf h cm).any (·.iconMoved)))
  -- save and a new store of the saved bytes: the moved places survive
  match ← saveBuild h ByteArray.empty date 0 with
  | .error (_, e) => f := f + (← check "save" false e)
  | .ok (out, _, _) =>
    f := f + (← check "save: the bytes of the in-process save"
      (match testSave h ByteArray.empty date with | .ok b => b == out | .error _ => false))
    match ← storeOf out with
    | .error e => f := f + (← check "reopen" false e)
    | .ok h2 =>
      close h2
      let ns := notesOf h2
      let pnote := ns.find? (·.text == "point")
      let cnote := ns.find? (·.text == "comment")
      let enote := ns.find? (·.text == "edge")
      f := f + (← check "reopen: the point note at its new place"
        (pnote.any (·.kind.same (.note "point" (.point ⟨65, 135⟩)))))
      f := f + (← check "reopen: the comment's icon at its new place, still the comment"
        (cnote.any (·.iconMoved) && cnote.bind (iconIn h2.store pb0) == some ⟨250, 152, 264, 166⟩ &&
          cnote.any (h2.store.isComment ·)))
      f := f + (← check "reopen: the edge note unmoved" (enote.any (!·.iconMoved)))
  -- XFDF: export, import into a fresh store of the same document
  match ← xfdfExport h "text.pdf" date 0 with
  | .error e => f := f + (← check "export" false e)
  | .ok xml =>
    match xfdfImport h0 xml with
    | .error e => f := f + (← check "import" false e)
    | .ok (hi, counts, _) =>
      f := f + (← check "import: the four marks" (counts.toList.take 1 == [4]))
      let ns := notesOf hi
      let cnote := ns.find? (·.text == "comment")
      let enote := ns.find? (·.text == "edge")
      f := f + (← check "import: the moved comment's icon at its place"
        (cnote.bind (iconIn hi.store pb0) == some ⟨250, 152, 264, 166⟩ && cnote.any (·.iconMoved)))
      f := f + (← check "import: the edge note is unmoved (the page boxes place its icon)"
        (enote.any (!·.iconMoved) && enote.bind (iconIn hi.store pb0) == some ⟨287.2, 187.2, 300, 200⟩)
        (reprStr (enote.map (·.kind))))
      -- the same file read with US Letter boxes would place the edge note's icon explicitly
      let letter := Shell.App.Xfdf.readXfdf {} xml (pages := some 2)
      f := f + (← check "without the page boxes the edge note would come back moved"
        (match letter with
         | .ok r => r.items.any fun it =>
           let m : Shell.App.Marks.Mark := ⟨0, it.page, it.color, it.kind⟩
           m.text == "edge" && m.iconMoved
         | .error _ => false))
  -- the editor's modes
  match step h 0 pn with
  | .error e => f := f + (← check "open" false e)
  | .ok (h, m, fx) =>
    f := f + (← check "open: read-only first" (m == [1, pn.toNat] &&
      fx == [(5, pn.toNat, "point"), (7, 0, "")]) (reprStr (m, fx)))
    match step h 1 with
    | .error e => f := f + (← check "double click" false e)
    | .ok (h, m, fx) =>
      f := f + (← check "double click: edit" (m == [2, pn.toNat] && fx == [(8, 0, "")]))
      -- an edit elsewhere and its undo keep the mode
      let kept := (recolor h hl 1 >>= fun (h1, _) => undoRedo h1 1).map fun (h2, _) =>
        noteModeOf h2
      f := f + (← check "the mode survives an edit and its undo"
        (match kept with | .ok a => a == #[2, pn] | .error _ => false))
      match step h 5 with
      | .error e => f := f + (← check "newline" false e)
      | .ok (h, m, fx) =>
        f := f + (← check "⌘Return: a newline" (m == [2, pn.toNat] && fx == [(3, 0, "")]))
        match step h 3 0 "point\nmore" with
        | .error e => f := f + (← check "enter" false e)
        | .ok (h, m, fx) =>
          f := f + (← check "Return saves, back to view" (m == [1, pn.toNat] &&
            fx == [(0, pn.toNat, "point\nmore"), (7, 0, "")]) (reprStr fx))
          match step h 8 0 "point\nmore" with
          | .error e => f := f + (← check "click-away" false e)
          | .ok (h, m, fx) =>
            f := f + (← check "click-away in view closes" (m == [0, 0] && fx == [(4, 0, "")])
              (reprStr fx))
            f := f + (← check "an unknown event is refused"
              (match noteEvent h 12 0 "" with | .error _ => true | .ok _ => false))
  -- the glyph's paths: one segment per glyph segment
  let (_, paths) := noteGlyph 0
  let segs (s : String) : Nat := ((s.splitOn " ").filter fun w => w ∈ ["M", "L", "C", "Z"]).length
  let g := Core.Write.Annots.noteGlyph
  f := f + (← check "the glyph's path texts have the glyph's segments"
    (paths.toList.map segs == [g.body.length, g.fold.length, 2 * g.lines.length]))
  return f

end LeanPdf.Tests.FfiMarksNotes
