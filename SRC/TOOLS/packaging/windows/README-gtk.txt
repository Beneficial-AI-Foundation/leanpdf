LeanPDF preview for Windows (x86_64), with the lean-gtk window
==============================================================

THIS IS A PREVIEW. It is a second viewer beside LeanPDF, not its next version: LeanPDF keeps its
window made with Tcl/Tk and is the one to use for work. Both can be on one PC, and both read and
write the same files.

LeanPDF is a PDF viewer and annotator whose parsing, decoding, text extraction and rendering core
is written and proved in Lean 4. The preview has the same core and the same document worker. Its
window is drawn by lean-gtk, a GUI toolkit written in Lean 4. No Tcl or Tk is in it.
Source: https://github.com/Beneficial-AI-Foundation/leanpdf
Built from commit @COMMIT@

Run
  Extract the whole folder, then open LeanPDF-gtk.exe, or drop a PDF on its icon. In a command prompt:
    LeanPDF-gtk.exe FILE.pdf
  Keep worker.exe beside it: without it the viewer shows a message and ends.

  The programs have no Windows signature. After a download Windows (SmartScreen) may show "Windows
  protected your PC" and an unknown publisher. "More info" and then "Run anyway" starts the program;
  do this only if you trust this download. Where Smart App Control or a rule of your organisation
  is on, Windows may refuse without that choice.

What differs from LeanPDF, in short
  * No console window opens with the viewer.
  * Text in fields and notes: copy, cut and paste with Ctrl+C, Ctrl+X and Ctrl+V only, not from a menu.
  * Files on a network share without a drive letter cannot be chosen in the dialog of Windows; a
    panel in the window opens for them. Dropped on the window they are ignored.
  * Ctrl and - beside the letters of a French keyboard does not zoom; the number pad does.
  * A mark saved into a PDF carries the date and time of saving, in UTC; an exported one (XFDF)
    carries none.
  * New: dark bars when Windows is dark.
  * The command-line inspector is not in this bundle.
  The whole list: SRC/DOC/viewer-gtk-differences.md in the source.
  Please report what goes wrong at https://github.com/Beneficial-AI-Foundation/leanpdf/issues and
  say that it is the lean-gtk preview.

Contents
  LeanPDF-gtk.exe the viewer
  worker.exe      the document worker: the viewer starts it per document; it receives document
                  bytes only and refuses to serve (exit 4) unless it is confined
  LICENSE         LeanPDF (MIT)
  licences\       lean-gtk, its fonts, icons and tables, the image decoders, Lean,
                  and what Lean links in, among it GMP under the GNU LGPL version 3;
                  licences\SOURCES.txt says which is for what
  There are no DLLs: the programs use only those of Windows.

How the worker is confined
  As in LeanPDF for Windows: in an AppContainer without capabilities, inside a job object. Opening a
  document creates the AppContainer profile LeanPDF.Worker in your user account (a registry entry and
  the folder %LOCALAPPDATA%\Packages\leanpdf.worker), which both viewers use. It stays there. On
  Windows on ARM the worker has one protection fewer, and the viewer says so when it starts.
  Details: SRC/DOC/safety.md in the source.

Requirements
  Windows 10 (version 1903) or later, x86_64. Nothing has to be installed, and nothing is: the
  preview registers no file type. To remove it, delete the folder.
  PDFs that use the standard 14 fonts without embedding them are shown with Arial, Times New Roman,
  Courier New and Symbol from C:\Windows\Fonts.

Checking this download
  The preview is built once by the project's GitHub workflow. VeriLib does not build or certify it.
