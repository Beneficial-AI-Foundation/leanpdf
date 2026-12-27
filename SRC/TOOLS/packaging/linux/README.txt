LeanPDF for Linux
=================

A PDF viewer and annotator whose parsing, decoding, text extraction and rendering core is
written and proved in Lean 4. Highlights and notes are saved into the PDF as an incremental
update: the original bytes stay unchanged at the start of the file.
Source: https://github.com/Beneficial-AI-Foundation/leanpdf

Run
  ./leanpdf FILE.pdf        the viewer (bundled Tcl/Tk 9; needs an X11 or XWayland display)
  bin/inspect FILE.pdf       the command-line inspector (no display needed; run it
                             without arguments for its usage)

Application menu (optional)
  Keep the extracted LeanPDF folder in a permanent location. From that folder run
  ./install-desktop.sh as your normal user. This adds LeanPDF to your application
  menu and to the PDF "Open With" list. Run it again if you move the folder.

  To remove the menu entry and icon, delete these files under $XDG_DATA_HOME
  (normally ~/.local/share):
    applications/leanpdf.desktop
    icons/hicolor/512x512/apps/leanpdf.png

Contents
  leanpdf       launcher: sets the bundled Tcl/Tk paths and starts bin/viewer
  leanpdf.desktop, leanpdf.png, install-desktop.sh
                menu entry, square 512 x 512 icon and per-user installer
  bin/viewer     the viewer
  bin/worker     the document worker: the viewer starts it per document, confined by a
                 seccomp allowlist with an empty environment; it receives document bytes only
  bin/inspect    the inspector
  lib/           Tcl/Tk 9.0.4 shared libraries and scripts
  LICENSE            LeanPDF (MIT)
  LICENSE-jbig2.txt  JBIG2 decoder (MIT)
  LICENSE-tcl.txt    Tcl
  LICENSE-tk.txt     Tk
  LICENSE-libtommath.txt, LICENSE-nanosvg.txt, LICENSE-tkimggif.txt,
  LICENSE-tclunixfcmd.txt
                     parts of Tcl and Tk
  LICENSE-public-suffix-list.txt
                     a list that comes with Tcl's cookie package and that LeanPDF
                     does not use (Mozilla Public License 2.0):
                     lib/tcl9.0/cookiejar0.2/public_suffix_list.dat.gz
  licences/          the image decoders, Lean, and what Lean links in, among it
                     GMP under the GNU LGPL version 3;
                     licences/SOURCES.txt says which is for what

Requirements
  glibc, libX11 and libXft (present on any desktop Linux).

Missing fonts
  If a page lists an unembedded font without an available substitute, the viewer warns
  "Some text on this page may not be drawn." The warning stays above the status line
  even when Find reports a match. For standard fonts like Helvetica, install URW Base 35
  (Debian/Ubuntu package fonts-urw-base35) or TeX Gyre (fonts-texgyre), or set
  LEANPDF_FONT_DIR to the folder containing the substitute fonts. Restart the viewer.
  For a Type 0 font, ask for a copy of the PDF with the font embedded.

Checking this download
  Only the x86_64 archive is published. VeriLib built it twice from the commit named on
  its certificate, got the same bytes both times, and signed its checksum. The app's page
  on VeriApps (https://veriapps.org/apps/leanpdf) lists the commands to check the
  signature and the checksum, and to rebuild the archive yourself. An aarch64 archive made
  by the project's GitHub workflow is not published, not signed and was built only once.
