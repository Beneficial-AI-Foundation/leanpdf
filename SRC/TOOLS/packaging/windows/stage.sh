#!/usr/bin/env bash
# Stages the folder LeanPDF/ for the Windows zip (ledger Decisions 2026-12-15 (20.1) (d)).
#   SRC/TOOLS/packaging/windows/stage.sh BIN_DIR TCLTK_PREFIX TCL_SRC TK_SRC OUT_DIR
# BIN_DIR       viewer.exe, worker.exe and inspect.exe (.lake/build/bin)
# TCLTK_PREFIX  the Tcl/Tk 9 install prefix (bin/*.dll, lib/tcl9.0, lib/tk9.0)
# TCL_SRC       the unpacked Tcl source tree (for its licence and those of its parts)
# TK_SRC        the unpacked Tk source tree (for its licence and that of NanoSVG in it)
# OUT_DIR       receives the folder LeanPDF/ (an old one is replaced)
# Run from the repository root (it copies LICENSE and the Windows README.txt from there).
set -euo pipefail
[ $# -eq 5 ] || { echo "usage: $0 BIN_DIR TCLTK_PREFIX TCL_SRC TK_SRC OUT_DIR" >&2; exit 2; }
b=$1 t=$2 tclsrc=$3 tksrc=$4 out=$5
d="$out/LeanPDF"
rm -rf "$d"
mkdir -p "$d/bin" "$d/lib"
cp "$b/viewer.exe" "$b/worker.exe" "$b/inspect.exe" "$d/bin/"
cp "$t"/bin/*.dll "$d/bin/"
cp -R "$t/lib/tcl9.0" "$t/lib/tk9.0" "$d/lib/"
if [ -d "$t/lib/tcl9" ]; then cp -R "$t/lib/tcl9" "$d/lib/"; fi
cp SRC/TOOLS/packaging/windows/README.txt LICENSE "$d/"
cp "$tclsrc/license.terms" "$d/LICENSE-tcl.txt"
cp "$tksrc/license.terms" "$d/LICENSE-tk.txt"
# Parts of Tcl and Tk with terms of their own, as in linux/build-release.sh; zlib is in tcl90.dll or beside it.
cp "$tclsrc/libtommath/LICENSE" "$d/LICENSE-libtommath.txt"
cp "$tclsrc/compat/zlib/LICENSE" "$d/LICENSE-zlib.txt"
sed -n '1,/\*\//p' "$tksrc/generic/nanosvg.h" > "$d/LICENSE-nanosvg.txt"
sed -n '1,/\*\//p' "$tksrc/generic/tkImgGIF.c" > "$d/LICENSE-tkimggif.txt"
gzip -dc "$tclsrc/library/cookiejar/public_suffix_list.dat.gz" | sed -n '1,/^$/p' > "$d/LICENSE-public-suffix-list.txt"
echo "staged $d"
