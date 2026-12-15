#!/usr/bin/env bash
# Stages the folder SafePDF/ for the Windows zip (ledger Decisions 2026-12-15 (20.1) (d)).
#   SRC/TOOLS/packaging/windows/stage.sh BIN_DIR TCLTK_PREFIX TCL_SRC TK_SRC OUT_DIR
# BIN_DIR       viewer.exe, worker.exe and inspect.exe (.lake/build/bin)
# TCLTK_PREFIX  the Tcl/Tk 9 install prefix (bin/*.dll, lib/tcl9.0, lib/tk9.0)
# TCL_SRC       the unpacked Tcl source tree (for its license.terms)
# TK_SRC        the unpacked Tk source tree (for its license.terms)
# OUT_DIR       receives the folder SafePDF/ (an old one is replaced)
# Run from the repository root (it copies LICENSE and the Windows README.txt from there).
set -euo pipefail
[ $# -eq 5 ] || { echo "usage: $0 BIN_DIR TCLTK_PREFIX TCL_SRC TK_SRC OUT_DIR" >&2; exit 2; }
b=$1 t=$2 tclsrc=$3 tksrc=$4 out=$5
d="$out/SafePDF"
rm -rf "$d"
mkdir -p "$d/bin" "$d/lib"
cp "$b/viewer.exe" "$b/worker.exe" "$b/inspect.exe" "$d/bin/"
cp "$t"/bin/*.dll "$d/bin/"
cp -R "$t/lib/tcl9.0" "$t/lib/tk9.0" "$d/lib/"
if [ -d "$t/lib/tcl9" ]; then cp -R "$t/lib/tcl9" "$d/lib/"; fi
cp SRC/TOOLS/packaging/windows/README.txt LICENSE "$d/"
cp "$tclsrc/license.terms" "$d/LICENSE-tcl.txt"
cp "$tksrc/license.terms" "$d/LICENSE-tk.txt"
echo "staged $d"
