import LeanPdf.Shell.Gui.Files.State
import LeanPdf.Shell.App.Xfdf
import LeanPdf.Shell.App.Drop
import LeanPdf.Shell.App.Paths

/-!
# Files: the chooser's state (task 30.14a)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §5 and §8. Pure. The chooser is drawn in the window; it
knows a folder only from the answers of the host (`ChooserReply.listed`), and a name that it gives back is one
component: the shown folder and that name are the file (`child`).
-/

namespace LeanPdf.Shell.Gui.Files

open LeanPdf.Shell.App

/-- The file `name` in the folder `dir`. -/
def child (dir name : String) : String := if dir.endsWith "/" then dir ++ name else dir ++ "/" ++ name

#guard child "/" "a" == "/a" && child "/tmp" "a" == "/tmp/a"

/-- The first name in the key of the chooser's node. -/
def chooserKey : String := "files chooser"

/-- The path to the chooser's field in the window, for the keyboard; a check in `GuiTests/GuiFiles.lean` finds it
there. -/
def nameFieldId (f : Part) : LeanGtk.NodeId :=
  let path := LeanGtk.IdPath.root.child 0 |>.child 0 (some (LeanGtk.Storable.encode chooserKey))
    |>.child 0 |>.child 0 (some (LeanGtk.Storable.encode "chooser name"))
    |>.child 0 (some (LeanGtk.Storable.encode ("chooser name", f.turns)))
  { path, kind := .textField }

/-- The folder of a path. -/
def folderOf (path : String) : String := Effect.parentOf path

/-- Most rows of the list; of more it says so. -/
def mostRows : Nat := 5000

/-- Whether a file ends in `.ext`, in any case. -/
def hasExt (ext name : String) : Bool := ext.isEmpty || name.toLower.endsWith ("." ++ ext.toLower)

/-- **The rows of the list**: folders first, then the files of the type, by name; hidden ones only with all
files. -/
def rowsOf (ext : String) (all : Bool) (entries : List (String × Bool)) : Array (String × Bool) :=
  let shown := entries.filter fun (name, folder) =>
    all || !name.startsWith "." && (folder || hasExt ext name)
  let low := (shown.map fun e => (e.1.toLower, e)).mergeSort fun a b =>
    if a.2.2 != b.2.2 then a.2.2 else a.1 < b.1 || a.1 == b.1 && a.2.1 ≤ b.2.1
  ((low.map (·.2)).take mostRows).toArray

#guard rowsOf "pdf" false [("b.PDF", false), ("z", true), (".x", true), ("a.txt", false), ("A.pdf", false), ("c", true)] ==
  #[("c", true), ("z", true), ("A.pdf", false), ("b.PDF", false)]
#guard rowsOf "pdf" true [("a.txt", false), (".x", true)] == #[(".x", true), ("a.txt", false)]

/-- What the chooser says when there are more rows than it shows. -/
def manyText : String := s!"this folder has more files than fit here; the first {mostRows} are shown"

/-- Rows of the list on screen. -/
def rowsFit : Nat := 12

/-- The top so that row `row` is on screen. -/
def topFor (top row : Nat) : Nat := if row < top then row else if top + rowsFit ≤ row then row + 1 - rowsFit else top

/-- The chooser with the rows made anew. -/
def Chooser.relist (c : Chooser) : Chooser :=
  let rows := rowsOf c.ext c.all c.entries
  { c with rows, top := 0, row := none
           problem := if c.problem.isEmpty && mostRows ≤ rows.size then manyText else c.problem }

/-- The answer of the host: a folder, or why it cannot be listed. -/
def Chooser.listed (c : Chooser) (folder : String) (r : Except String (List (String × Bool))) : Chooser :=
  match r with
  | .ok entries => { c with folder, entries, problem := "", reading := false, known := true }.relist
  | .error e => { c with folder, entries := [], problem := s!"this folder cannot be shown: {oneLine e}"
                         reading := false, known := false }.relist

/-- The last folder could not be read. -/
def Chooser.failed (c : Chooser) : Bool := !c.reading && !c.known

/-- The host is asked for another folder: what is shown stays until its list is there. -/
def Chooser.asking (c : Chooser) : Chooser := { c with reading := true, waited := 0 }

/-- After so many looks for the answer (`pollMs`, 15 ms) the chooser says that it waits; before that the words would
only flicker. -/
def slow : Nat := 10

/-- What the chooser says while a folder with very many files, or on a slow disk, is read. -/
def readingText : String := "reading the folder..."

/-- A row is chosen: a file gives its name. -/
def Chooser.choose (c : Chooser) (row : Nat) : Chooser :=
  match c.rows[row]? with
  | none => c
  | some (name, folder) =>
    { c with row := some row, top := topFor c.top row, problem := ""
             name := if folder then c.name else name }

/-- One row up or down. -/
def Chooser.move (c : Chooser) (by' : Int) : Chooser :=
  let most : Int := c.rows.size - 1
  let next : Int := match c.row with
    | some r => r + by'
    | none => if by' < 0 then most else 0
  c.choose (max 0 (min most next)).toNat

/-- The list goes up or down on the screen. -/
def Chooser.scroll (c : Chooser) (by' : Int) : Chooser :=
  { c with top := min (c.rows.size - rowsFit) (c.top + by').toNat }

/-- Most bytes of a file name. -/
def mostName : Nat := 255

/-- Why a text cannot be the name of a file. A name has no `/`, so what is chosen lies in the folder that is
shown; and nothing that would let the name look like another one. `windows`: nor what Windows does not take for a name
(`Paths.nameProblem`): there `\`, `:` and a dot or a space at the end would lead to another file, and `NUL` to a device. -/
def nameProblem (windows : Bool) (name : String) : Option String :=
  if name.isEmpty then some "write a name, or choose a file"
  else if name.contains '/' then some "a name has no /; open folders in the list"
  else if name.any Links.unsafeChar then some "this name has characters that cannot be shown"
  else if name == "." || name == ".." then some "this is a folder; choose a file"
  else if mostName < name.utf8ByteSize then some "this name is too long"
  else Paths.nameProblem windows name

#guard ["a\\b.pdf", "..\\a.pdf", "C:a.pdf", "a.pdf:s", "NUL.pdf", "a.pdf."].all fun n =>
  nameProblem true n != none && nameProblem false n == none
#guard ["", "a/b", ".", ".."].all fun n => nameProblem true n != none && nameProblem false n != none
#guard nameProblem true "a.pdf" == none

/-- A name has no `/`. -/
theorem no_slash (windows : Bool) (name : String) (h : nameProblem windows name = none) : name.contains '/' = false := by
  unfold nameProblem at h
  repeat' split at h
  all_goals simp_all

/-- What taking the name in the field means. -/
inductive Taken where
  /-- It is a folder: go there. -/
  | folder (path : String)
  /-- It is this file. -/
  | file (path : String)
  /-- It cannot be taken. -/
  | no (why : String)
  deriving DecidableEq, Repr

/-- The file `name` in `folder`, if this can be a name. -/
def takeName (windows : Bool) (folder name : String) : Taken :=
  match nameProblem windows name with
  | some why => .no why
  | none => .file (child folder name)

/-- **What the user has confirmed**: a folder of the list, a file of the list to be read, or the name of a file to
be written, with the ending of its type (`Save.withExt`). Writing in the field takes the choice of a row back
(`Files.update`), so a chosen folder counts before the name. **Nothing is taken from a folder that was not read**: the
monitor would not know it. -/
def Chooser.taken (c : Chooser) : Taken :=
  if c.reading then .no readingText
  else if !c.known then .no "this folder cannot be shown; open another one"
  else match (c.row.bind (c.rows[·]?)).filter (·.2) with
  | some (name, _) => .folder (child c.folder name)
  | none =>
    if (c.name, true) ∈ c.entries then .folder (child c.folder c.name)
    else if c.save then takeName c.windows c.folder (if c.ext.isEmpty || c.name.isEmpty then c.name else Save.withExt c.name c.ext)
    else if (c.name, false) ∈ c.entries then takeName c.windows c.folder c.name
    else .no ((nameProblem c.windows c.name).getD "there is no file with this name here")

/-- **A file is always a child of the folder that is shown**: its name has no `/` in it. -/
theorem taken_inside (c : Chooser) (path : String) (h : c.taken = .file path) :
    ∃ name, name.contains '/' = false ∧ path = child c.folder name := by
  have plain (name : String) (h : takeName c.windows c.folder name = .file path) :
      ∃ name, name.contains '/' = false ∧ path = child c.folder name := by
    unfold takeName at h
    split at h
    · cases h
    · refine ⟨name, no_slash _ name ‹_›, (Taken.file.inj h).symm⟩
  unfold Chooser.taken at h
  repeat' split at h
  all_goals first
    | exact plain _ h
    | cases h

/-- **A file to be read is one of the list**, in the folder that is shown. -/
theorem taken_listed (c : Chooser) (path : String) (reads : c.save = false) (h : c.taken = .file path) :
    ∃ name, (name, false) ∈ c.entries ∧ path = child c.folder name := by
  unfold Chooser.taken at h
  simp only [reads, Bool.false_eq_true, ite_false] at h
  split at h
  · cases h
  split at h
  · cases h
  split at h
  · cases h
  · split at h
    · cases h
    · split at h
      · refine ⟨_, ‹_›, ?_⟩
        unfold takeName at h
        split at h
        · cases h
        · exact (Taken.file.inj h).symm
      · cases h

end LeanPdf.Shell.Gui.Files
