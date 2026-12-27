import LeanPdf.Shell.Gui.Main
import LeanPdf.Shell.Run.Display
import LeanGtk.Tree.BundledFonts

/-!
# Root of the lean-gtk `viewer-gtk` executable (task 30.9; `SRC/DOC/gtk-shell-design.md` §2.4)

Outside the `LeanPdf` library for the reason in `SRC/LEAN/APPS/LeanPdfInspect.lean`. It exists only
with the build option `gtk`. `main` runs the viewer's `App` program through the interpreter
(`Run.run`) with the display backend; the monitor knows the command line, so the file named there is
the only path the program may read, and it knows the toolkit, so no Tk operation is allowed. The
toolkit's fonts are linked in and passed to the program as a value.
-/

/-- Entry point of the `viewer-gtk` executable. -/
def main (args : List String) : IO UInt32 := do
  LeanPdf.Shell.Run.run (← LeanPdf.Shell.Run.Display.backend) { args, toolkit := .leanGtk } <|
    LeanPdf.Shell.Gui.main
      (LeanGtk.Driver.bundledFonts fun f => LeanPdf.Shell.Run.Display.font f.ctorIdx.toUInt8) args
