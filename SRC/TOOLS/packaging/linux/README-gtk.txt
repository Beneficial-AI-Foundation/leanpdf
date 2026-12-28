LeanPDF preview for Linux (@CPU@), with the lean-gtk window
==============================================================

THIS IS A PREVIEW. It is a second viewer beside LeanPDF, not its next version: LeanPDF keeps its
window made with Tcl/Tk and is the one to use for work. Both can be on one machine, and both read
and write the same files.

LeanPDF is a PDF viewer and annotator whose parsing, decoding, text extraction and rendering core
is written and proved in Lean 4. The preview has the same core and the same document worker. Its
window is drawn by lean-gtk, a GUI toolkit written in Lean 4. No Tcl or Tk is in it.
Source: https://github.com/Beneficial-AI-Foundation/leanpdf
Built from commit @COMMIT@

Run
  ./leanpdf-gtk FILE.pdf     (without a file it asks for one)

What differs from LeanPDF, in short
  * Files are chosen in a panel inside the window.
  * Text in fields and notes: copy, cut and paste with Ctrl+C, Ctrl+X and Ctrl+V only, not from a menu.
  * No input methods (Chinese, Japanese, Korean).
  * Trackpads scroll in steps.
  * A mark saved into a PDF carries the date and time of saving, in UTC; an exported one (XFDF)
    carries none.
  * New: dark bars, if the desktop's X11 settings name a dark theme.
  * The command-line inspector is not in this bundle.
  The whole list: SRC/DOC/viewer-gtk-differences.md in the source.
  Please report what goes wrong at https://github.com/Beneficial-AI-Foundation/leanpdf/issues and
  say that it is the lean-gtk preview.

Application menu (optional)
  Keep the extracted folder in a permanent location. From it run ./install-desktop.sh as your
  normal user. This adds "LeanPDF Preview (lean-gtk)" to your application menu, beside LeanPDF if
  that is installed. It does not make the preview open PDF files by itself. Run it again if you
  move the folder.

  To remove the menu entry and icon, delete these files under $XDG_DATA_HOME
  (normally ~/.local/share):
    applications/leanpdf-gtk.desktop
    icons/hicolor/512x512/apps/leanpdf-gtk.png

Contents
  leanpdf-gtk    launcher: starts bin/viewer-gtk
  leanpdf-gtk.desktop, leanpdf-gtk.png, install-desktop.sh
                 menu entry, icon and per-user installer
  bin/viewer-gtk the viewer
  bin/worker     the document worker: the viewer starts it per document, confined by a
                 seccomp allowlist with an empty environment; it receives document bytes only
  LICENSE        LeanPDF (MIT)
  licences/      lean-gtk, its fonts, icons and tables, the image decoders, Lean,
                 and what Lean links in, among it GMP under the GNU LGPL version 3;
                 licences/SOURCES.txt says which is for what

Requirements
  Linux on @CPU@ with glibc @GLIBC@ or later, and an X11 display or XWayland (which the
  usual Wayland desktops bring). Nothing else has to be installed: the programs link only the C
  library, and the fonts of the window are inside.

Missing fonts in documents
  If a page lists an unembedded font without an available substitute, the viewer warns "Some text on
  this page may not be drawn." For standard fonts like Helvetica, install URW Base 35 (Debian/Ubuntu
  package fonts-urw-base35) or TeX Gyre (fonts-texgyre), or set LEANPDF_FONT_DIR to the folder
  with the substitute fonts. Restart the viewer.

Checking this download
  The preview is built once by the project's GitHub workflow. It is not signed, and VeriLib does
  not build or certify it.
