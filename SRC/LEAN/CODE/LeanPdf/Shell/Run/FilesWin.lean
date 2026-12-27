import LeanPdf.Shell.Run
import LeanPdf.Shell.Run.Opener
import LeanPdf.Shell.App.Paths

/-!
# Files and the browser on Windows, without the Tk shim (task 30.17b)

Phase 30, Decision D30 (2) of the ledger; `SRC/DOC/gtk-shell-design.md` §4.3. An interpreter module (`LeanPdf.Shell.Run.*`,
where the capability scan allows raw IO): what the lean-gtk viewer on Windows (`Run/DisplayWin.lean`) has in the place of
`Run/FileMode.lean` and of the opener of the other systems. The C is `SRC/NATIVE/c/file_win.c`, an object of the lean-gtk
viewer's programs only; its head says what each call does.

* **`realPath` throws when Windows cannot say the name.** Lean's own gives back the name it was given, for example while
  another program writes the file, and two names of one file would then look like two files. The caller must know the
  difference (`Gui/Exec/Files.lean`, `look`): the open document may not be written over by an export.
* **`replace`** leaves both files as they were when it fails, and says why in plain words.
* **The home folder** is `USERPROFILE`. `HOME` is no name that Windows gives; a program of MSYS2 may have set it to a path
  that only its own programs know.
-/

namespace LeanPdf.Shell.Run.FilesWin

open LeanPdf.Shell.App

@[extern "leanpdf_win_real_path"] private opaque finalPath (path : @& String) : IO (Except UInt32 String)
@[extern "leanpdf_win_writable"] private opaque mayWrite (path : @& String) : IO Bool
@[extern "leanpdf_win_replace"] private opaque move (tmp target : @& String) : IO UInt32
@[extern "leanpdf_win_copy_rights"] private opaque copyRights (target tmp : @& String) : IO UInt32
@[extern "leanpdf_win_shell_open"] private opaque shellOpen (address : @& String) : IO UInt32

/-- The path that Windows gives, `\\?\C:\a.pdf` or `\\?\UNC\server\share\a.pdf`, as the viewer keeps it. `none`: it is on
a volume that has neither a letter nor a share. -/
def plainName (name : String) : Option String :=
  let path := match name.dropPrefix? "\\\\?\\UNC\\", name.dropPrefix? "\\\\?\\" with
    | some rest, _ => "\\\\" ++ rest.toString
    | none, some rest => rest.toString
    | none, none => name
  let path := Paths.slashes true path
  if Paths.isAbsolute true path then some path else none

#guard plainName "\\\\?\\C:\\docs\\a.pdf" == some "C:/docs/a.pdf" && plainName "\\\\?\\C:\\" == some "C:/" &&
  plainName "\\\\?\\UNC\\server\\share\\a.pdf" == some "//server/share/a.pdf" && plainName "C:\\a" == some "C:/a" &&
  plainName "\\\\?\\Volume{1-2}\\a.pdf" == none && plainName "" == none

/-- Whether the error says that there is nothing at the path: no such file, folder or drive, or a name that
nothing can have. A server that does not answer says nothing of the kind. -/
def isMissing (code : UInt32) : Bool := [2, 3, 15, 123, 161].contains code

/-- The full name of what is at the path, links followed. -/
def realPath (path : String) : IO String := do
  match ← finalPath path with
  | .ok name => match plainName name with
    | some name => return name
    | none => throw (.userError s!"the full name of {path} is not on a drive or a share")
  | .error code =>
    throw (if isMissing code then .noFileOrDirectory path code "there is no such file"
      else .userError s!"Windows does not say the full name of {path} (error {code})")

/-- Whether this process may write the file, or make files in the folder. False for a path that is not there. A file that
another program uses now is writable: whether it lets go of it is seen when it is written. -/
def writable (path : String) : IO Bool := mayWrite path

/-- Why Windows did not put the new file in the place of the old one. -/
def replaceReason (code : UInt32) : Option String :=
  match code.toNat with
  | 0 => none
  | 32 | 33 | 1224 => some "it is open in another program"
  -- Windows says the same when a program has the file open and when it is protected.
  | 5 => some "it is open in another program, or Windows protects it"
  | 19 => some "the disk is write-protected"
  | 39 | 112 => some "the disk is full"
  | 53 | 59 | 64 | 67 => some "the network does not answer"
  | n => some s!"Windows reported error {n}"

#guard replaceReason 0 == none && replaceReason 32 == some "it is open in another program" && (replaceReason 5).isSome

/-- Puts the finished temporary file in the place of `target`. After an error both are as they were. -/
def replace (tmp target : System.FilePath) : IO Unit := do
  if let some why := replaceReason (← move tmp.toString target.toString) then
    throw (.userError s!"{why}; the file was not changed")

/-- Gives `tmp` the access list and the marks "hidden" and "system" of `target`, if that is there. A failure ends the
atomic write: its temporary file goes. -/
def copyMode (target : String) (tmp : System.FilePath) : IO Unit := do
  if !(← System.FilePath.pathExists target) then return
  let code ← copyRights target tmp.toString
  if code != 0 then
    throw (.userError s!"the rights of the file could not be copied (error {code}); the file was not changed")

/-- The home folder from the value of `USERPROFILE`: only a full path. -/
def homeOf (profile : Option String) : Option String :=
  (profile.filter (Paths.isAbsolute true)).map (Paths.slashes true)

#guard homeOf (some "C:\\Users\\Ann") == some "C:/Users/Ann" && homeOf (some "\\\\s\\home\\ann") == some "//s/home/ann" &&
  homeOf (some "/home/ann") == none && homeOf (some "") == none && homeOf none == none

/-- Hands an address to the program that Windows has for its scheme, the browser: `ShellExecuteExW`, with no command line
and no shell. -/
def openAddress (address : String) : IO (Except String Unit) := do
  match Opener.windowsReason (← shellOpen address) with
  | none => return .ok ()
  | some why => return .error why

/-- **`base` with the files and the browser of Windows.** -/
def backend (base : Backend) : Backend :=
  { base with
    realPath, replace, writable, copyMode
    home := return homeOf (← IO.getEnv "USERPROFILE")
    openUri := Opener.openWith openAddress }

end LeanPdf.Shell.Run.FilesWin
