import LeanPdf.Shell.Fonts
import LeanGtk.Tree.ToLayout

/-!
# The fonts of the window's own text (task 30.18)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §4.1, `SRC/DOC/viewer-gtk-differences.md` §1.13. The
toolkit's own fonts have Latin, Greek and Cyrillic letters. For every other script the window needs a font of
the system. It reads none of its own: it uses what the start-up read of fonts (`Op.startupFonts`) has brought,
the one read that the monitor allows without a file that the user named, and only until the first window.

lean-gtk takes TrueType fonts in a file of their own. PostScript fonts (what Ghostscript and TeX install),
CFF fonts and collections (`.ttc`) are left out here.
-/

namespace LeanPdf.Shell.Gui.Chrome

open LeanPdf LeanPdf.Shell.Effect

/-- Most fonts of the system that the window uses. -/
def mostFonts : Nat := 8

/-- **The fonts that the window can use**, in the order of the read: the plain faces, each file once. A file that
lean-gtk cannot read is no error: its letters stay boxes. -/
def usable (faces : List FontFace) : Array (LeanGtk.Face .default) :=
  let plain := faces.filter fun f => f.script || f.face == .helvetica
  (plain.take mostFonts).foldl (init := #[]) fun out f =>
    match LeanGtk.Face.parse .default f.bytes with
    | .ok face => out.push face
    | .error _ => out

/-- The toolkit's fonts with others behind them: a letter comes from the first font that has it. -/
def withFonts (fonts : LeanGtk.LayoutFonts .default) (more : Array (LeanGtk.Face .default)) :
    LeanGtk.LayoutFonts .default :=
  if more.isEmpty then fonts
  else { fonts with face := fun f => let own := fonts.face f; { own with others := own.others ++ more } }

/-- **The start-up read of fonts, for the pages and for the window**: what `Fonts.substFontsApp` does, but the
faces are kept as well. -/
def readFonts (limits : Limits) : App (Core.Raster.Subst.SubstFonts × List FontFace) := do
  let mode ← App.perform (.getEnv .substFonts)
  let home ← App.perform (.getEnv .home)
  let dirs ← App.perform (.getEnv .fontDir)
  let faces ← App.perform (.startupFonts
    { home := home.filter (!·.isEmpty), userDirs := Fonts.splitDirs dirs, noSubst := mode == some "0", scripts := true })
  let fs := (faces.filter (!·.script)).map Fonts.Found.ofFace
  if mode == some "report" then
    for l in Fonts.reportLines limits fs do
      App.perform (.writeStderr (l.push '\n').toUTF8 false)
  return (Fonts.tableOf limits fs, faces)

end LeanPdf.Shell.Gui.Chrome
