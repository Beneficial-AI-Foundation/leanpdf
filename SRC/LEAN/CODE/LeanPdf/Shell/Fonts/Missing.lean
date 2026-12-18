import LeanPdf.Shell.Fonts.Search

/-!
# Missing font warning (ledger D25, Plan.md §6 Phase 7 substitution rules)

The worker's search index contains no font keys. Inspect only resource dictionaries,
without interpreting content or loading embedded programs. A resource may be unused,
so report a possibility. Only fixed names from the viewer appear in the warning.
-/

namespace LeanPdf.Shell.Fonts.Missing

open LeanPdf LeanPdf.Core LeanPdf.Core.Content
open LeanPdf.Core.Font (Std14)
open LeanPdf.Core.Raster

/-- Distinct substitutes requested by simple fonts, plus any unembedded composite font. -/
structure Needs where
  faces : List Std14 := []
  type0 : Bool := false

private def addFont (resolve : PdfObject → PdfObject) (needs : Needs) (obj : PdfObject) : Needs :=
  match resolve obj with
  | .dict fd =>
    if Text.nameStr? (Font.getR resolve fd "Subtype") == some "Type0" then
      -- Glyph.buildSource loads the first descendant's program and never substitutes.
      let embedded : Option Bool := do
        let .array (child :: _) ← Font.getR resolve fd "DescendantFonts" | none
        let .dict cid := resolve child | none
        return Subst.embedded (← Font.fontDescriptor? resolve cid)
      { needs with type0 := needs.type0 || !embedded.getD false }
    else
      match Subst.chooseFor resolve fd with
      | none => needs
      | some c => if needs.faces.contains c.face then needs
                  else { needs with faces := needs.faces ++ [c.face] }
  | _ => needs

private structure Scan where
  needs : Needs := {}
  keys : List Text.FontKey := []
  forms : List Nat := []

-- Follow Text.scanFonts breadth first so the first visit has the most depth left.
private def scan (src : Source Filter.Budget) (b : Filter.Budget) :
    Nat → List (Nat × Nat × Dict) → Scan → Needs
  | 0, _, acc | _, [], acc => acc.needs
  | fuel + 1, (depth, owner, res) :: rest, acc =>
    let entries := (Text.resFonts src b owner res).1
    let acc := entries.foldl (fun a (key, _, obj) =>
      if a.keys.length ≥ Text.maxFonts || a.keys.contains key then a
      else { a with keys := key :: a.keys,
                    needs := addFont (fun o => (Run.resolve src b o).1) a.needs obj }) acc
    let kids := if depth == 0 then [] else (Text.formChildren src b res).1
    let (todo, forms) := kids.foldl (fun (todo, seen) (n, d) =>
      if seen.contains n || seen.length ≥ Text.maxFormFonts then (todo, seen)
      else (todo ++ [(depth - 1, n, d)], n :: seen)) (rest, acc.forms)
    scan src b fuel todo { acc with forms }

/-- Substitution needs of a page and its Form XObjects, with the renderer's font caps. -/
def pageNeeds (limits : Limits) (doc : Doc.Doc) (page : Doc.Page) : Needs :=
  scan (Text.docSource limits doc) (Filter.Budget.init limits) (Text.maxFormFonts + 1)
    [(limits.maxXObjectDepth, 0, page.resources.getD [])] {}

/-- Keep only unavailable programs. A Type 0 font always needs its embedded program. -/
def Needs.missing (needs : Needs) (subst : Subst.SubstFonts) : Needs :=
  { needs with faces := needs.faces.filter fun f => (subst.get? f).isNone }

private def names (faces : List Std14) : String :=
  match faces.map stdName with
  | [] => ""
  | [a] => a
  | [a, b] => a ++ " and " ++ b
  | xs => ", ".intercalate xs.dropLast ++ " and " ++ xs.getLast?.getD ""

/-- A separate warning for the current page. Empty means the label can be hidden. -/
def warning (linux : Bool) (missing : Needs) : String :=
  if missing.faces.isEmpty && !missing.type0 then "" else
  let simple := if missing.faces.isEmpty then "" else
    let fix := if linux then "Install fonts-urw-base35 or fonts-texgyre, or set LEANPDF_FONT_DIR."
               else "Set LEANPDF_FONT_DIR."
    s!" The file does not embed {names missing.faces} and no substitute is available. {fix}"
  let cid := if missing.type0 then
    " A Type 0 font has no substitute. Ask for a copy with the font embedded." else ""
  "Some text on this page may not be drawn." ++ simple ++ cid

private def composite (desc : Dict) : PdfObject :=
  .dict [(Name.ofString "Subtype", .name (Name.ofString "Type0")),
    (Name.ofString "DescendantFonts", .array [
      .dict [(Name.ofString "FontDescriptor", .dict desc)]])]

#guard (addFont id {} (composite [])).type0
#guard !(addFont id {} (composite [(Name.ofString "FontFile2", .ref 3 0)])).type0
#guard (addFont id {} (.dict [(Name.ofString "BaseFont", .name (Name.ofString "Helvetica"))])).faces
  == [.helvetica]

#guard warning true {} == ""
#guard (warning true ⟨[.helvetica], false⟩).startsWith "Some text on this page may not be drawn."
#guard (warning true ⟨[.helvetica], false⟩).contains "Helvetica"
#guard (warning true ⟨[.helvetica, .courier], false⟩).contains "Helvetica and Courier"
#guard (warning true ⟨[.helvetica, .courier, .timesRoman], false⟩).contains
  "Helvetica, Courier and Times-Roman"
#guard (warning true ⟨[.helvetica], false⟩).contains "fonts-urw-base35 or fonts-texgyre"
#guard !(warning false ⟨[.helvetica], false⟩).contains "fonts-"
#guard (warning false ⟨[.helvetica], false⟩).contains "LEANPDF_FONT_DIR"
#guard !(warning true { type0 := true }).contains "fonts-"

end LeanPdf.Shell.Fonts.Missing
