import LeanPdf.Shell.Gui.HostMac
import LeanPdf.Shell.Run.DisplayMac
import LeanGtk.Tree.BundledFonts

/-!
# Root of the lean-gtk viewer for macOS, `LeanPdfGtk.app` (task 30.16a; `SRC/DOC/gtk-shell-design.md` §2.4)

What `LeanPdfViewerGtk.lean` is for X11, with the window of lean-gtk's AppKit shim. It exists only with the
build option `gtk`, and Lake has no executable for it: the shim owns the process's `main`, which must run
AppKit on the first thread, and it starts this `main` on a second one under the name
`lgtk_appkit_client_main`. So `SRC/NATIVE/macos/gtk/build.sh` compiles the C of this module with that name and
links it (`lake build macosGtkApp`).
-/

/-- Entry point of the viewer in `LeanPdfGtk.app`. -/
def main (args : List String) : IO UInt32 := do
  LeanPdf.Shell.Run.run (← LeanPdf.Shell.Run.DisplayMac.backend) { args, toolkit := .leanGtk } <|
    LeanPdf.Shell.Gui.main
      (LeanGtk.Driver.bundledFonts fun f => LeanPdf.Shell.Run.DisplayMac.font f.ctorIdx.toUInt8) args
      LeanPdf.Shell.Gui.macSetup LeanPdf.Shell.Gui.macHost
