/-!
# The rights of a file, without Tcl (task 30.14b)

An interpreter module (`LeanPdf.Shell.Run.*`, where the capability scan allows raw IO): the fields
`Backend.writable` and `Backend.copyMode` of the lean-gtk viewer (`Run/Display.lean`), which has no
Tcl to ask as `Run/Tk.lean` does. Lean's `IO` can set a mode but not read it. The two C functions are
`SRC/NATIVE/c/file_mode.c`; that object is linked into the programs of the lean-gtk viewer only.
-/

namespace LeanPdf.Shell.Run.FileMode

@[extern "leanpdf_file_copy_mode"] private opaque copy (target tmp : @& String) : IO Unit
@[extern "leanpdf_file_writable"] private opaque mayWrite (path : @& String) : IO Bool

/-- Whether this process may write `path` (`access(2)`, as Tcl's `file writable`): a folder in which it
may make no file is not writable. False for a path that is not there. -/
def writable (path : String) : IO Bool := mayWrite path

/-- Copies the permissions of `target`, when it exists, onto `tmp`, as `Run.Tk.copyMode` does: a
symbolic link is followed, the set-user-ID, set-group-ID and sticky bits are copied, owner and group
are not. A failure aborts the atomic write (its temporary file is removed). A target whose rights
cannot be asked for counts as missing, as there. -/
def copyMode (target : String) (tmp : System.FilePath) : IO Unit := do
  if !(← System.FilePath.pathExists target) then return
  copy target tmp.toString

end LeanPdf.Shell.Run.FileMode
