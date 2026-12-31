import LeanPdf.Shell.Fonts.Search

/-!
# Fonts for the scripts of the window's own text (task 30.18)

Plan.md §6 "Phase 17 — Capability theorems"; `SRC/DOC/viewer-gtk-differences.md` §1.13. Pure. The lean-gtk
viewer draws outline titles and file names itself, and the toolkit's own fonts have Latin, Greek and Cyrillic
only. These are the files looked for, for each group of scripts: the first that can be read is taken. Only
TrueType files with one font: lean-gtk reads neither collections (`.ttc`) nor CFF. The files are read by
`Op.startupFonts`, so only during the start, and each is in the list of the files touched.
-/

namespace LeanPdf.Shell.Fonts

/-- The files for each group of scripts, relative to the root (or to `C:/Windows/Fonts`). -/
def scriptFiles : List (List String) := [
  -- Hebrew and Arabic
  ["usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", "usr/share/fonts/dejavu-sans-fonts/DejaVuSans.ttf",
   "usr/share/fonts/TTF/DejaVuSans.ttf", "usr/share/fonts/dejavu/DejaVuSans.ttf",
   "System/Library/Fonts/Supplemental/Arial Unicode.ttf", "arial.ttf"],
  -- Chinese and Japanese
  ["usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf",
   "usr/share/fonts/google-droid-sans-fonts/DroidSansFallbackFull.ttf",
   "usr/share/fonts/droid/DroidSansFallbackFull.ttf", "simhei.ttf"],
  -- Korean
  -- (lean-gtk refuses `NanumGothic.ttf` for its table of names)
  ["usr/share/fonts/truetype/nanum/NanumSquareR.ttf", "usr/share/fonts/truetype/nanum/NanumGothicCoding.ttf",
   "malgun.ttf"],
  -- Devanagari
  ["usr/share/fonts/truetype/lohit-devanagari/Lohit-Devanagari.ttf",
   "usr/share/fonts/truetype/noto/NotoSansDevanagari-Regular.ttf",
   "usr/share/fonts/lohit-devanagari-fonts/Lohit-Devanagari.ttf", "Nirmala.ttf"]]

/-- The candidates of a group: each file by its name in the user's own directories, then at its place. -/
def scriptCandidates (c : SearchConfig) (files : List String) : List System.FilePath :=
  let base (f : String) : String := ((f.splitOn "/").getLast?).getD f
  (c.userDirs.flatMap fun d => files.map fun f => System.FilePath.mk d / base f) ++
    files.filterMap fun f =>
      if f.contains '/' then some (c.at f)
      else if System.Platform.isWindows then some (System.FilePath.mk "C:/Windows/Fonts" / f) else none

end LeanPdf.Shell.Fonts
