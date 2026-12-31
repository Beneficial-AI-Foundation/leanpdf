LeanPDF preview for macOS (Apple silicon), with the lean-gtk window
===================================================================

THIS IS A PREVIEW. It is a second app beside LeanPDF, not its next version: LeanPdf.app keeps its
native window and is the one to use for work. Both can be in the Applications folder. They have
different names (LeanPdf.app, LeanPdfGtk.app) and identifiers (org.baif.leanpdf,
org.baif.leanpdf.gtk), and both read and write the same files.

LeanPDF is a PDF viewer and annotator whose parsing, decoding, text extraction and rendering core
is written and proved in Lean 4. The preview has the same core and the same document worker. Its
window is drawn by lean-gtk, a GUI toolkit written in Lean 4.
Source: https://github.com/Beneficial-AI-Foundation/leanpdf
Built from commit @COMMIT@

Run
  Move LeanPdfGtk.app where you like, for example to Applications, and open it.

  The first time macOS refuses: the app is not signed by a developer known to Apple and not checked
  by Apple. Close the message, open System Settings > Privacy & Security, find the line about
  LeanPdfGtk near the end and choose Open Anyway. Do this only if you trust this download.

  In the app, File > Open or a file dropped on the window opens a document. In the Finder, use Open With
  or drop a PDF on the Dock icon. The app that opens PDFs by double click stays the one from before.
  From a terminal:
    LeanPdfGtk.app/Contents/MacOS/LeanPdfGtk FILE.pdf

What differs from LeanPdf.app, in short
  * The bars and buttons are lean-gtk's, not those of macOS.
  * Text in fields and notes: copy, cut and paste with Cmd+C, Cmd+X and Cmd+V only, not from a menu.
  * No list of recent documents, no Window menu, no cut and paste of marks.
  * A mark saved into a PDF carries the date and time of saving, in UTC; an exported one (XFDF)
    carries none.
  The whole list: SRC/DOC/viewer-gtk-differences.md in the source.
  Please report what goes wrong at https://github.com/Beneficial-AI-Foundation/leanpdf/issues and
  say that it is the lean-gtk preview.

Contents
  LeanPdfGtk.app  the viewer; its document worker is in Contents/Helpers. The viewer starts the
                  worker per document, in the macOS sandbox and with an empty environment; it
                  receives document bytes only
  LICENSE         LeanPDF (MIT)
  licences/       lean-gtk, its fonts, icons and tables, the image decoders, Lean,
                  and what Lean links in, among it GMP under the GNU LGPL version 3;
                  licences/SOURCES.txt says which is for what

Requirements
  macOS 15 or later on Apple silicon.

Remove
  Move LeanPdfGtk.app to the Trash.

Checking this download
  The preview is built once by the project's GitHub workflow. It is signed ad hoc only, which names
  nobody, and VeriLib does not build or certify it.
