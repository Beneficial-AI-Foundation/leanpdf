LeanPDF for Windows (x86_64)
============================

A PDF viewer and annotator whose parsing, decoding, text extraction and rendering core is
written and proved in Lean 4. Highlights and notes are saved into the PDF as an incremental
update: the original bytes stay unchanged at the start of the file.
Source: https://github.com/Beneficial-AI-Foundation/leanpdf

Run
  bin\viewer.exe FILE.pdf    the viewer (bundled Tcl/Tk 9)
  bin\inspect.exe FILE.pdf   the command-line inspector (run it without arguments for its usage)
Keep the folder together: the viewer needs the files next to it and in lib\.

Contents
  bin\viewer.exe    the viewer
  bin\worker.exe    the document worker: the viewer starts it per document; it receives document
                    bytes only and refuses to serve (exit 4) unless it is confined
  bin\inspect.exe   the inspector
  bin\*.dll, lib\   Tcl/Tk 9.0.4, built from source
  LICENSE            LeanPDF (MIT)
  LICENSE-jbig2.txt  JBIG2 decoder (MIT)
  LICENSE-tcl.txt    Tcl
  LICENSE-tk.txt     Tk
  LICENSE-libtommath.txt, LICENSE-zlib.txt, LICENSE-nanosvg.txt, LICENSE-tkimggif.txt
                     parts of Tcl and Tk
  LICENSE-public-suffix-list.txt
                     a list that comes with Tcl's cookie package and that LeanPDF
                     does not use (Mozilla Public License 2.0):
                     lib\tcl9.0\cookiejar0.2\public_suffix_list.dat.gz
  licences\          the image decoders, Lean, and what Lean links in, among it
                     GMP under the GNU LGPL version 3;
                     licences\SOURCES.txt says which is for what

How the worker is confined on Windows
  It runs in an AppContainer without capabilities, inside a job object: no network, no access to
  your files, no new processes, a memory limit. Two things are weaker than on Linux and macOS:
  Windows may let it read some of Windows' own files (C:\Windows, Program Files), and Windows has
  no filter for system calls.
  On Windows on ARM this x86_64 build runs under emulation, and the worker has one protection
  fewer there: it may create executable code at run time. The viewer says so when it starts.
  Opening a document creates an AppContainer profile named LeanPDF.Worker in your user account
  (a registry entry and the folder %LOCALAPPDATA%\Packages\leanpdf.worker). It stays there.
  Details: SRC/DOC/safety.md in the source.

Requirements
  Windows 10 or later, x86_64. The programs are not signed with a Windows certificate, so
  SmartScreen may warn. PDFs that use the standard 14 fonts without embedding them need
  substitute fonts: LeanPDF looks for Arial, Times New Roman, Courier New and Symbol in
  C:\Windows\Fonts (there is none for ZapfDingbats). When it has no substitute for
  Helvetica, Times or Courier, the status line says which text is not drawn.
