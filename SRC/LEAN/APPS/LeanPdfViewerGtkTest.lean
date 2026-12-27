import LeanPdf.Shell.Gui.Test.Main

/-!
# Root of the `viewer-gtk-test` executable (task 30.15)

Test-only, never shipped; it exists only with the build option `gtk`. The scripted sessions of the lean-gtk
viewer (`LeanPdf.Shell.Gui.Test.Main`).
-/

/-- Entry point of `viewer-gtk-test`. It ends the process at once, as the viewer does. -/
def main (args : List String) : IO UInt32 := do
  let code ← LeanPdf.Shell.Gui.Test.main args
  (← IO.getStdout).flush
  IO.Process.exit code.toUInt8
