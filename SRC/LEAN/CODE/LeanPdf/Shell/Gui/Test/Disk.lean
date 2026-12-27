import LeanPdf.Shell.Gui.Fx
import LeanPdf.Shell.App.Paths

/-!
# A made-up host for files (task 30.14a)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. **Test-only, never shipped.** Pure: a few files and
folders in a value, and what `Exec/Files.lean` answers to `FileFx` and `ChooserFx`, at once instead of later. The checks of `SRC/LEAN/TEST/GuiTests/GuiFiles.lean` and the cases of
`Cases/Files.lean` play the viewer against it; so they say nothing about a real disk.
-/

namespace LeanPdf.Shell.Gui.Test

open LeanPdf.Shell.Effect (Grant)
open LeanPdf.Shell.App

/-- **Files, folders, and what happened to them.** -/
structure Disk where
  /-- The files. -/
  files : List (String × ByteArray) := []
  /-- The folders. -/
  folders : List String := ["/", "/tmp"]
  /-- Files and folders that cannot be written. -/
  locked : List String := []
  /-- Symbolic links: a path and what it stands for. -/
  links : List (String × String) := []
  /-- The home folder. -/
  home : String := "/tmp"
  /-- Why the strict check fails; empty: it passes. -/
  bad : String := ""
  /-- Why a write fails; empty: it does not. -/
  full : String := ""
  /-- The effects so far, the last at the end: `write /tmp/a.pdf`. -/
  log : List String := []
  /-- Paths that the system cannot name (`Target.sure`). -/
  unnamed : List String := []
  /-- Paths are those of Windows. -/
  windows : Bool := false

namespace Disk

/-- The path without links. On Windows `\\` and `/` both stand between the parts of a path, and the system names the
same file for both; here the name is then the one that the disk has. -/
def real (d : Disk) (path : String) (windows : Bool := System.Platform.isWindows) : String :=
  let path := (d.links.lookup path).getD path
  let plain (p : String) := p.map fun c => if c == '\\' then '/' else c
  if windows then ((d.files.map (·.1) ++ d.folders).find? (plain · == plain path)).getD path else path

#guard ({ files := [("C:\\a\\b.pdf", .empty)] } : Disk).real "C:\\a/b.pdf" true == "C:\\a\\b.pdf"
#guard ({ files := [("/a\\b.pdf", .empty)] } : Disk).real "/a/b.pdf" false == "/a/b.pdf"

/-- What is in a file. -/
def content (d : Disk) (path : String) : Option ByteArray := d.files.lookup (d.real path)

/-- Changes a file, as the viewer or as another program does. -/
def put (d : Disk) (path : String) (bytes : ByteArray) : Disk :=
  let path := d.real path
  { d with files := (path, bytes) :: d.files.filter (·.1 != path) }

/-- What is directly in a folder. -/
def list (d : Disk) (folder : String) : List (String × Bool) :=
  let inside (p : String) : Option String :=
    if (if d.windows then Paths.up true p == some folder else p != "/" && Effect.parentOf p == folder) then (System.FilePath.mk p).fileName else none
  d.folders.filterMap (fun p => (inside p).map (·, true)) ++
    d.files.filterMap (fun p => (inside p.1).map (·, false))

/-- What stands at a path. -/
def target (d : Disk) (path : String) : Target :=
  let p := d.real path
  let isDir := d.folders.contains p
  { isDir, present := isDir || (d.files.lookup p).isSome, fileWritable := !d.locked.contains p
    dirWritable := !d.locked.contains (Effect.parentOf path), realDirWritable := !d.locked.contains (Effect.parentOf p), real := p, sure := !d.unnamed.contains path }

/-- Why a write is stopped by what stands there. -/
def stops (d : Disk) (path : String) : Before → Option String
  | .asked => none
  | .nothing => if (d.target path).present then some madeMeanwhileText else none
  | .opened old => if Save.diskState old (d.content path) == .same then none else some changedMeanwhileText

/-- The answer to an operation on a file. -/
def file (d : Disk) : FileFx → Option Reply × Disk
  | .collect => (none, d)
  | .read g cap => (some (.file (.read g (match d.content g.path with
      | some b => if b.size ≤ cap then .ok b else .error "too large"
      | none => .error "no such file"))), { d with log := d.log ++ [s!"read {g.path}"] })
  | .compare opened g => (some (.file (.compared g (Save.diskState opened (d.content g.path)))), d)
  | .write g bytes before => match d.stops g.path before with
    | some why => (some (.file (.wrote g (.error why))), d)
    | none =>
      let d := { d with log := d.log ++ [s!"write {g.path}"] }
      if !d.full.isEmpty then (some (.file (.wrote g (.error d.full))), d)
      else
        let d := if before matches .opened _ then d else { d with links := d.links.filter (·.1 != g.path) }
        (some (.file (.wrote g (.ok ()))), d.put g.path bytes)
  | .probe paths => (some (.file (.probed (paths.map fun p => (p, d.target p)))), d)
  | .prepare encrypted dated => (some (.file (.prepared (.ok (if dated then "D:20260102030405Z" else "", if encrypted then ⟨.replicate 64 7⟩ else .empty)))), d)
  | .check _ store _ => (some (.file (.checked (if d.bad.isEmpty then .ok store.marks.length else .error d.bad))), d)

/-- The folder that is listed, as the chooser hears of it. -/
def listed (d : Disk) (number : Nat) (folder : String) : Reply :=
  .chooser (.listed number folder (if d.folders.contains folder then .ok (d.list folder) else .error "no such folder"))

/-- The answer to an operation of the chooser. -/
def chooser (d : Disk) : ChooserFx → Option Reply × Disk
  | .start number save dir =>
    let usable := dir.any fun p => d.folders.contains p && (!save || !d.locked.contains p)
    (some (d.listed number (Save.dialogDir (dir.getD ".") usable (some d.home))), d)
  | .list number path => (some (d.listed number path), d)
  | .stop => (none, d)
  | .answer a =>
    (a.mints.head?.map fun g => .chooser (.granted a g), { d with log := d.log ++ a.mints.map fun g => s!"grant {g.path}" })

/-- **The answer to an effect**, if it is about files. -/
def answer (d : Disk) : Fx → Option (Option Reply × Disk)
  | .file f => some (d.file f)
  | .chooser f => some (d.chooser f)
  | _ => none

end Disk

end LeanPdf.Shell.Gui.Test
