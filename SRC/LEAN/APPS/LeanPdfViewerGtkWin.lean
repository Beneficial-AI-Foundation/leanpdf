import LeanPdf.Shell.Gui.HostWin
import LeanPdf.Shell.Run.DisplayWin
import LeanGtk.Tree.BundledFonts

/-!
# Root of the lean-gtk viewer for Windows, `viewer-gtk-win.exe` (task 30.17a; `SRC/DOC/gtk-shell-design.md` §2.4)

What `LeanPdfViewerGtk.lean` is for X11, with the window of lean-gtk's Win32 shim. It exists only with the
build option `gtk`. The shim makes the window's thread itself, so this `main` is the process's own, unlike on
macOS. It has no console window (`SRC/LEAN/CODE/LeanPdf/Shell/Run/FilesWin.lean` says where its messages go).
`lake build windowsGtkApp` links it, not a `lean_exe`, which would also link lean-gtk's sound shim.
-/

/-- Entry point of `viewer-gtk-win.exe`. -/
def main (args : List String) : IO UInt32 := do
  let backend ← LeanPdf.Shell.Run.DisplayWin.backend
  try
    LeanPdf.Shell.Run.run backend { args, toolkit := .leanGtk } <|
      LeanPdf.Shell.Gui.main
        (LeanGtk.Driver.bundledFonts fun f => LeanPdf.Shell.Run.DisplayWin.font f.ctorIdx.toUInt8) args
        LeanPdf.Shell.Gui.winSetup LeanPdf.Shell.Gui.winHost
  catch e =>
    -- Lean would print it, and the program has no console.
    let err ← backend.stderr
    err.putStr s!"viewer-gtk: {e}\n"
    err.flush
    return 1
