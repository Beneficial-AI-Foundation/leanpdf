import Tests.Fuzz.Common
import LeanPdf.Shell.App.Save
import LeanPdf.Shell.App.Xfdf

/-!
# Fuzz target `xfdf`: XFDF import and export (Plan.md §6 Phase 9, §7; tasks 9.5d, 9.11, 13.7, 29.8b)

| entry | call |
|---|---|
| `parse` | `Shell.App.Xfdf.parse` (the XML reader: entities, character references, CDATA, comments, processing instructions, a refused DOCTYPE) |
| `readXfdf` | the reader, the annotation walk and the settled icons (1000 Letter pages) |
| `import-export` | `readXfdf`, `importItems` into an empty store, `toXfdf` of that store, `readXfdf` of the export, `importItems` of it into the same store |

**Properties** of `import-export`:

* the items of a file are all present after its import: importing them again adds nothing;
* the export of what was imported reads back, and importing it into the store it came from adds
  nothing and changes nothing. The store is taken as Save and the export write it
  (`Save.normalize`: a comment has its highlight's colour). Any addition is a violation, notes
  outside the page and at its edge included (finding F1, fixed by task 29.8b; since 29.8d the import
  puts them where their icons are drawn);
* the point of every imported note is where its icon is drawn (`Marks.placedPoint`), so that it is
  also the point a saved file gives;
* the comment of every highlight is the same note after export and import, also into a store in which the
  notes get other ids (task 29.11a);
* the text is not longer than `exportEstimate`, which the viewers reserve for it;
* on stores of at most `specMarks` marks, import and export give what their definitions by scans
  give (`importItemsSpec`, `toXfdfSpec`; the equalities are proved, this runs the compiled code).

**Known** (`--findings` lifts the filter): I1, a dragged icon that lies where the layout puts an
unmoved one. A file has the icon's box, not whether it was dragged, so such a note reads back as
unmoved (or, of two notes that trade places, the other one does), which `Marks.settleIcons`
documents; importing the export into its own store then adds the note a second time. It needs a
dragged icon on the page; without one an addition is always a violation.

Inputs: the files of `SRC/TEST/xfdf`, the regression cases (`regressions`, F1), and generated XFDF
documents (random highlights, notes with point or quad anchors, free text, ink, popups, unknown
elements, entities and character references, CDATA, comments; half of the boxes come from a small
set, so that notes meet highlights, icons meet each other and items repeat), mutated, or random
bytes. With `--long`, the recipes below up to
`--long-bytes` (many annotations, deep or unclosed nesting, long attribute values, long text of
entity references, many attributes) and repeated slices of seeds.
-/

namespace LeanPdf.Fuzz.Xfdf

open LeanPdf LeanPdf.Fuzz
open LeanPdf.Shell.App
open LeanPdf.Shell.App.Xfdf (Item)
open LeanPdf.Shell.App.Marks (Store)

/-- Limits of the XFDF target (the reader's defaults). -/
def xlim : Xfdf.Limits := {}

/-- Pages of the imagined document. -/
def pages : Nat := 1000

/-- Their page box. -/
def box (_ : Nat) : Option LeanPdf.Core.Raster.Geom.Box := some ⟨0, 0, 612, 792⟩

/-! ## Regression cases -/

/-- One XFDF file with the annotations `body`. -/
def xfdfOf (body : String) : ByteArray :=
  ("<xfdf xmlns=\"http://ns.adobe.com/xfdf/\"><annots>" ++ body ++ "</annots></xfdf>").toUTF8

/-- Inputs of recorded findings, each of which failed once. F1: a note whose icon box is not
inside the page (right of it; within 14 units of the right edge, of the bottom edge, of both; left
of and above it) came back from its export as another note. X1 and X2, found by task 29.8b: a
dragged icon outside the page came back as another note, and a comment of two highlights twice. -/
def regressions : Array ByteArray :=
  let f1 := #["700,100,720,120", "598.5,386,612.5,400", "300,-1,314,13", "605,-4,619,10",
    "-71.5, 12 ,63.25,25.25", "10,790,24,804"].map fun r =>
    xfdfOf s!"<text page=\"0\" rect=\"{r}\" color=\"#FFFF98\" name=\"leanpdf-mark-1\"><contents>F1</contents></text>"
  -- X1: a selection note's icon box that sticks out of the page. X2: two highlights on the same
  -- quads with one comment.
  let co := "coords=\"100,710,108,710,100,700,108,700\""
  f1 ++ #[xfdfOf s!"<text page=\"0\" rect=\"610,709,618,717\" {co}><contents>X1</contents></text>",
    xfdfOf (s!"<highlight page=\"0\" {co} name=\"leanpdf-mark-1\"/>" ++
      s!"<highlight page=\"0\" {co} color=\"#53FFBC\" name=\"leanpdf-mark-2\"><contents>X2</contents></highlight>")]

/-! ## Generated documents -/

/-- A random coordinate. -/
def coord (g : Rng) : String × Rng :=
  let (k, g) := g.below 6
  match k with
  | 0 => let (n, g) := g.below 800; (toString n, g)
  | 1 => let (n, g) := g.below 800; let (f, g) := g.below 100000; (s!"{n}.{f}", g)
  | 2 => let (n, g) := g.below 100; (s!"-{n}.5", g)
  | 3 => ("1e3", g)
  | 4 => (" 12 ", g)
  | _ => let (n, g) := g.below 612; (s!"{n}.25", g)

/-- `n` coordinates joined by `sep`. -/
def coords (g : Rng) (n : Nat) (sep : String := ",") : String × Rng :=
  let (xs, g) := (List.range n).foldl (init := ([], g)) fun (acc, g) _ =>
    let (x, g) := coord g; (x :: acc, g)
  (sep.intercalate xs, g)

/-- The boxes of a small set: neighbours in a line of text and a line below. -/
def commonBoxes : Array (Nat × Nat) := #[(100, 700), (108, 700), (116, 700), (590, 700), (100, 5)]

/-- `n` boxes as `coords` numbers (8 each): random numbers, or boxes of `commonBoxes`. -/
def quads (g : Rng) (n : Nat) : String × Rng :=
  let (common, g) := g.oneIn 2
  if !common then coords g (8 * n)
  else
    let (xs, g) := (List.range n).foldl (init := ([], g)) fun (acc, g) _ =>
      let ((x, y), g) := g.pick commonBoxes (0, 0)
      (s!"{x},{y + 10},{x + 8},{y + 10},{x},{y},{x + 8},{y}" :: acc, g)
    (",".intercalate xs, g)

/-- A `rect`: random numbers, or an icon-sized box at or near a box of `commonBoxes`. -/
def rect (g : Rng) : String × Rng :=
  let (common, g) := g.oneIn 2
  if !common then coords g 4
  else
    let ((x, y), g) := g.pick commonBoxes (0, 0)
    let (dx, g) := g.pick #[0, 7, 8, 494] 0
    let (side, g) := g.pick #[8, 14, 20] 8
    (s!"{x + dx},{y + 9},{x + dx + side},{y + 9 + side}", g)

/-- A random text run with markup characters. -/
def text (g : Rng) : String × Rng :=
  let (bad, g) := g.oneIn 20
  if bad then g.pick #["&unknown;", "&#0;", "&#xD800;", "<", "]]>", "&"] ""
  else g.pick #["hello", "a &amp; b &lt;c&gt; &quot;d&quot; &apos;e&apos;", "&#x1F600; &#65;",
    "<![CDATA[x < y & z]]>", "line\r\nnext\rlast", "ü✓ 漢字", "<!-- c -->t",
    "<b>rich</b> <i>text</i>", ""] ""

/-- One random annotation element. -/
def annot (g : Rng) : String × Rng :=
  let (kind, g) := g.below 8
  let (page, g) := g.pick #["0", "1", "999", "1000", "-1", "x", " 2 "] "0"
  let (color, g) := g.pick #["#FFFF00", "#53FFBC", "#ff0000", "#12345", "red", ""] "#FFFF00"
  let (id, g) := g.below 40
  let (rect, g) := rect g
  let (nmA, g) := g.pick #[s!" name=\"leanpdf-mark-{id}\"", s!" name=\"other-{id}\"", "",
    s!" name=\"leanpdf-mark-{id}-popup-{id + 1}\""] ""
  let common := s!"page=\"{page}\" rect=\"{rect}\" color=\"{color}\"{nmA} flags=\"print\""
  let (t, g) := text g
  match kind with
  | 0 | 1 =>
    let (q, g) := g.below 3
    let (cs, g) := quads g (q + 1)
    let (withC, g) := g.oneIn 2
    let body := if withC then s!"<contents>{t}</contents><popup page=\"{page}\" rect=\"{rect}\"{nmA} open=\"no\"/>" else ""
    (s!"<highlight {common} coords=\"{cs}\">{body}</highlight>\n", g)
  | 2 =>
    let (q, g) := g.below 2
    let (cs, g) := quads g q
    let ca := if q == 0 then "" else s!" coords=\"{cs}\""
    (s!"<text {common} icon=\"Comment\"{ca}><contents>{t}</contents></text>\n", g)
  | 3 =>
    let (sz, g) := g.pick #["10", "72", "0", "1000"] "10"
    (s!"<freetext {common}><contents>{t}</contents><defaultappearance>/Helv {sz} Tf 0.1 0.2 0.3 rg</defaultappearance></freetext>\n", g)
  | 4 =>
    let (n, g) := g.below 3
    let (strokes, g) := (List.range (n + 1)).foldl (init := ([], g)) fun (acc, g) _ =>
      let (k, g) := g.below 6
      let (pts, g) := coords g (2 * (k + 1))
      (pts :: acc, g)
    let (w, g) := g.pick #["1", "6", "0", "100"] "1"
    (s!"<ink {common} width=\"{w}\" opacity=\"0.5\"><inklist>" ++
      String.join (strokes.map fun s => s!"<gesture>{s.replace "," ";"}</gesture>") ++ "</inklist></ink>\n", g)
  | 5 => (s!"<square {common}/>\n", g)
  | 6 => (s!"<popup {common} open=\"yes\"/>\n", g)
  | _ => (s!"<x:highlight xmlns:x=\"http://ns.adobe.com/xfdf/\" {common} coords=\"1,2,3,4,5,6,7,8\"/>\n", g)

/-- A random XFDF document of `n` annotations. -/
def doc (g : Rng) (n : Nat) : String × Rng :=
  let (decl, g) := g.pick #["<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n", "", "\uFEFF<?xml version=\"1.0\"?>",
    "<?xml version=\"1.0\"?>", "", "<!-- head -->", "", "<!DOCTYPE xfdf [<!ENTITY e \"x\">]>"] ""
  let (body, g) := (List.range n).foldl (init := ("", g)) fun (acc, g) _ =>
    let (a, g) := annot g; (acc ++ a, g)
  (decl ++ "<xfdf xmlns=\"http://ns.adobe.com/xfdf/\" xml:space=\"preserve\">\n<f href=\"a.pdf\"/>\n<ids original=\"1\" modified=\"2\"/>\n<annots>\n" ++
    body ++ "</annots>\n</xfdf>\n", g)

/-- Long-input recipes. -/
def recipes : Array Recipe :=
  #[{ name := "highlights", pre := "<xfdf><annots>",
      a := "<highlight page=\"0\" rect=\"1,2,3,4\" color=\"#FFFF00\" name=\"leanpdf-mark-",
      b := "\" coords=\"1,4,3,4,1,2,3,2\"/>\n", post := "</annots></xfdf>", numbered := true },
    { name := "notes", pre := "<xfdf><annots>", a := "<text page=\"0\" rect=\"1,2,21,22\" color=\"#FFFF00\"><contents>n",
      b := "</contents></text>\n", post := "</annots></xfdf>", numbered := true },
    { name := "nest-open", pre := "<xfdf>", a := "<a>", post := "" },
    { name := "nest-closed", pre := "<xfdf>", a := "<a></a>", post := "</xfdf>" },
    { name := "coords-long", pre := "<xfdf><annots><highlight page=\"0\" rect=\"1,2,3,4\" coords=\"",
      a := "1,4,3,4,1,2,3,2,", post := "1\"/></annots></xfdf>" },
    { name := "entities", pre := "<xfdf><annots><text page=\"0\" rect=\"1,2,3,4\"><contents>",
      a := "&amp;&#x41;", post := "</contents></text></annots></xfdf>" },
    { name := "attrs", pre := "<xfdf><annots><text page=\"0\" ", a := "a", b := "=\"1\" ",
      post := "/></annots></xfdf>", numbered := true },
    { name := "comments", pre := "<xfdf>", a := "<!-- c -->", post := "</xfdf>" },
    { name := "cdata", pre := "<xfdf><annots><text page=\"0\" rect=\"1,2,3,4\"><contents>",
      a := "<![CDATA[x]]>", post := "</contents></text></annots></xfdf>" },
    { name := "gesture", pre := "<xfdf><annots><ink page=\"0\" rect=\"1,2,3,4\" width=\"2\"><inklist><gesture>",
      a := "1,2;3,4;", post := "5,6</gesture></inklist></ink></annots></xfdf>" },
    { name := "unclosed-tag", pre := "<xfdf ", a := "a=\"b\" ", post := "" },
    { name := "pi", pre := "", a := "<?p x?>", post := "<xfdf/>" }]

/-- Built-in seeds. -/
def builtinSeeds : Array ByteArray :=
  #["<xfdf/>".toUTF8, "<?xml version=\"1.0\"?><xfdf><annots></annots></xfdf>".toUTF8]

/-! ## Entry points -/

/-- Stores of at most this many marks are also imported and exported by the definitions by scans. -/
def specMarks : Nat := 64

/-- Whether `a`, added by importing the export of `s`, is a note of `s` with only the question
answered differently whether its icon was dragged, on a page with a dragged icon (I1, see the module
doc). -/
def iconUnclear (s : Store) (a : Marks.Mark) : Bool :=
  let icon (m : Marks.Mark) : Option Bool := match m.kind with
    | .note _ (.quads _ i) => some i.isSome
    | _ => none
  s.marks.any (fun m => m.page == a.page && m.iconMoved) &&
    s.marks.any fun m => m.page == a.page && m.color == a.color && m.text == a.text &&
      m.quads == a.quads && (icon m).isSome && (icon a).isSome && icon m != icon a

/-- The text of the comment on each text that has one. -/
def comments (s : Store) : List (List Int × String) :=
  let ix := s.commentIndex
  (Std.TreeMap.ofList (s.marks.toList.filterMap fun m => (ix.commentOf m).bind fun c =>
    c.textKey?.map (·, c.text))).toList

/-- The first property that does not hold for the items `items` of a file (see the module doc), and
whether it is the known I1. -/
def cycleProblem (items : List Item) : Option (String × Bool) :=
  let imported := Xfdf.importItems {} items
  let s0 := imported.1
  let small := items.length ≤ specMarks
  let date := "D:20261204000000Z"
  let again := Xfdf.importItems s0 items
  let spec := Xfdf.importItemsSpec {} items
  let text (r : Store × List Nat × Nat) : String := s!"{reprStr r.1.marks} {r.1.nextId} {r.2}"
  let unplaced := s0.marks.find? fun m => !(m.placed ((box m.page).getD Xfdf.letter)).same m
  if let some m := unplaced then some (s!"a note is not where its icon is: {reprStr m}", false)
  else if !again.2.1.isEmpty || again.2.2 != items.length then
    some (s!"importing the same items again adds {again.2.1.length}", false)
  else if small && text imported != text spec then some ("importItems differs from importItemsSpec", false)
  else
    let s : Store := { s0 with marks := (Save.normalize s0).toArray }
    let xml := Xfdf.toXfdf s box date
    if xml.utf8ByteSize > Xfdf.exportEstimate s then
      some (s!"the export has {xml.utf8ByteSize} bytes, more than the estimate {Xfdf.exportEstimate s}", false)
    else if small && xml != Xfdf.toXfdfSpec s box date then some ("toXfdf differs from toXfdfSpec", false)
    else match Xfdf.readXfdf { xlim with maxBytes := 2 ^ 40, maxNodes := 2 ^ 40 } xml.toUTF8 (some pages) box with
      | .error e => some (s!"the export of {s.marks.size} imported marks does not read back: {e.message}", false)
      | .ok rep2 =>
        let (s2, ids2, _) := Xfdf.importItems s rep2.items
        let added := s2.marks.toList.filter fun m => ids2.contains m.id
        -- Into a store that has used the ids of the file (task 29.11a).
        let (s3, _, _) := Xfdf.importItems { nextId := s.nextId + 1 } rep2.items
        if comments s3 != comments s || comments s2 != comments s then
          some ("a highlight has another comment after the export and import", false)
        else if ids2.isEmpty && s2.marks.size == s.marks.size then none
        else some (s!"re-importing the export of {s.marks.size} marks adds {ids2.length}: \
          {reprStr (added.take 2)}", ids2.length ≤ specMarks && added.all (iconUnclear s))

/-- The import–export–import cycle (see the module doc). -/
def cycle (findings : Bool) (input : ByteArray) : Outcome :=
  match Xfdf.readXfdf xlim input (some pages) box with
  | .error _ => ⟨1, none, none⟩
  | .ok rep => match cycleProblem rep.items with
    | none => ⟨0, none, none⟩
    | some (why, unclear) =>
      if unclear && !findings then ⟨0, none, some s!"I1: {why}"⟩ else ⟨0, some why, none⟩

/-- The case of `input`. -/
def caseOf (cfg : Config) (input : ByteArray) (desc : String) : Case :=
  let run (k : Nat) : Option Outcome :=
    some <| match k with
    | 0 => match Xfdf.parse xlim input with
      | .ok _ => ⟨0, none, none⟩
      | .error _ => ⟨1, none, none⟩
    | 1 => match Xfdf.readXfdf xlim input (some pages) box with
      | .ok r => ⟨if r.count > 0 then 0 else 1, none, none⟩
      | .error _ => ⟨1, none, none⟩
    | _ => cycle cfg.findings input
  { input, work := input.size, desc, run }

/-- One case. -/
def genCase (cfg : Config) (pool : Array ByteArray) (g : Rng) : Case × Rng :=
  let (mode, g) := g.below 4
  let (old, g) := g.oneIn 50
  let (input, desc, g) : ByteArray × String × Rng :=
    if old && cfg.recipe.isNone then
      let (i, g) := g.below regressions.size
      (regressions[i]?.getD .empty, s!"regression {i}", g)
    else if cfg.long && (mode < 3 || cfg.recipe.isSome) then
      if mode == 0 && cfg.recipe.isNone then
        let (n, g) := repCount g 200 cfg.longBytes
        let (d, g) := doc g (min n 20000)
        (d.toUTF8, s!"doc x{min n 20000}", g)
      else genLongWith recipes g cfg.longBytes pool (recipeIndex recipes cfg.recipe)
        (pdfHeader := false)
    else if mode < 2 then
      let (n, g) := g.below 12
      let (d, g) := doc g n
      if mode == 0 then (d.toUTF8, s!"doc x{n}", g)
      else let (b, g) := mutate g d.toUTF8 d.toUTF8 2; (b, s!"doc x{n} mutated", g)
    else genShortBytes g cfg.maxLen pool
  (caseOf cfg input desc, g)

/-- Budgets (microseconds per KiB of input); `SRC/DOC/safety.md` §5 item 10. -/
def budgetUs : Array Nat := #[1000, 3000, 6000]

/-- The `xfdf` target. -/
def target : Target where
  name := "xfdf"
  entries := #["parse", "readXfdf", "import-export"]
  maxRssMiB := 1024
  budgetUs := budgetUs
  recipeNames := recipes.map (·.name)
  seedDirs := ["SRC/TEST/xfdf"]
  load cfg files := do
    let pool := builtinSeeds ++ regressions ++ files.map (·.2)
    IO.println s!"fuzz: [xfdf] seeds={pool.size}"
    return genCase cfg pool
  replay cfg b := some (caseOf cfg b "replay")

end LeanPdf.Fuzz.Xfdf
