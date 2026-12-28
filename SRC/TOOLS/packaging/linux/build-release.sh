#!/bin/sh
# Builds, self-checks and packs the Linux release archive of LeanPDF (SRC/DOC/release.md).
#
#   SRC/TOOLS/packaging/linux/build-release.sh LEAN_PREFIX JPEG2000_SRC JBIG2_SRC LEAN_GTK_SRC TCLTK_PREFIX TCL_SRC TK_SRC OUT_ARCHIVE
#
# LEAN_PREFIX   the Lean toolchain (bin/lake, bin/lean), e.g. /opt/lean on VeriLib
# JPEG2000_SRC  unpacked jpeg2000-lean at the revision pinned in lake-manifest.json
# JBIG2_SRC     unpacked lean-jbig2 at the revision pinned in lake-manifest.json
# LEAN_GTK_SRC  unpacked lean-gtk at the revision pinned in lake-manifest.json (for specs and proofs only)
# TCLTK_PREFIX  the Tcl/Tk 9 install prefix (lib/pkgconfig/tk.pc, lib/libtcl9tk9.0.so, …)
# TCL_SRC       the unpacked Tcl source tree (for its licence and those of its parts)
# TK_SRC        the unpacked Tk source tree (for its licence and that of NanoSVG in it)
# OUT_ARCHIVE   the .tar.gz to write
#
# Run from the repository root. Lake reads the three dependencies offline from the unpacked
# sources through `.lake/package-overrides.json`, which takes precedence over the manifest.
# The archive is packed deterministically from SOURCE_DATE_EPOCH (sorted names, fixed owner,
# mtime and modes, gzip -n), so two builds of one commit give the same bytes.
set -eu

[ $# -eq 8 ] || { echo "usage: $0 LEAN_PREFIX JPEG2000_SRC JBIG2_SRC LEAN_GTK_SRC TCLTK_PREFIX TCL_SRC TK_SRC OUT_ARCHIVE" >&2; exit 2; }
lean=$1 jpx=$2 jbig2=$3 leangtk=$4 tcltk=$5 tclsrc=$6 tksrc=$7 out=$8
: "${SOURCE_DATE_EPOCH:?SOURCE_DATE_EPOCH must be set}"

export PATH="$lean/bin:$PATH"
# Set before the first `lake` call: the lakefile computes the viewer's Tk link flags with
# pkg-config when it is elaborated, and Lake caches that elaboration.
# The wrapper loads the bundled libraries. Never embed the build prefix.
export LEANPDF_NO_TK_RPATH=1
export PKG_CONFIG_PATH="$tcltk/lib/pkgconfig"
pkg-config --exists tk || { echo "Tk not found under $tcltk/lib/pkgconfig" >&2; exit 1; }

# 0. Replace the three Git entries with absolute paths before the first Lake call.
[ -f "$jpx/lakefile.lean" ] || { echo "no jpeg2000 package at $jpx" >&2; exit 1; }
[ -f "$jbig2/lakefile.lean" ] || { echo "no jbig2 package at $jbig2" >&2; exit 1; }
[ -f "$leangtk/lakefile.lean" ] || { echo "no lean-gtk package at $leangtk" >&2; exit 1; }
mkdir -p .lake
python3 -I - "$jpx" "$jbig2" "$leangtk" > .lake/package-overrides.json <<'PYTHON'
import json, os, sys
# Lake looks the package up by its name with the guillemets; escapes, so that no code page matters.
packages = [
    {"type": "path", "name": name, "dir": os.path.abspath(path), "inherited": False,
     "scope": "", "configFile": "lakefile.lean", "manifestFile": "lake-manifest.json"}
    for name, path in zip(("jpeg2000", "jbig2", "\u00ablean-gtk\u00bb"), sys.argv[1:])
]
json.dump({"version": "1.3.0", "packages": packages}, sys.stdout)
PYTHON

# 1. Build: the default targets (library, inspect, worker, worker-probe), the viewer, the tests.
lake -R build
lake build viewer tests

# 2. Self-checks: every test suite, then proof hygiene (no sorry/partial/unsafe in the
#    verified directories; every audited theorem depends only on the three standard axioms).
# The adversarial suite's wall-clock bounds (2 s per call, 5 s per file) are for a developer machine;
# on a shared build machine a call took 2010 ms once, so the release build allows three times as long.
LEANPDF_TIME_SCALE=3 lake exe tests
SRC/TOOLS/check-hygiene.sh

# 3. Stage. The viewer looks for `worker` next to its own executable.
dist=dist/LeanPDF
rm -rf dist
mkdir -p "$dist/bin" "$dist/lib"
cp .lake/build/bin/viewer .lake/build/bin/worker .lake/build/bin/inspect "$dist/bin/"
for f in "$tcltk"/lib/lib*.so*; do
  [ -e "$f" ] && cp -P "$f" "$dist/lib/"
done
cp -R "$tcltk/lib/tcl9.0" "$tcltk/lib/tk9.0" "$dist/lib/"
if [ -d "$tcltk/lib/tcl9" ]; then cp -R "$tcltk/lib/tcl9" "$dist/lib/"; fi
cp SRC/TOOLS/packaging/linux/leanpdf SRC/TOOLS/packaging/linux/leanpdf.desktop \
  SRC/TOOLS/packaging/linux/install-desktop.sh "$dist/"
cp SRC/DOC/branding/icon-512.png "$dist/leanpdf.png"
cp SRC/TOOLS/packaging/linux/README.txt "$dist/README.txt"
cp LICENSE "$dist/LICENSE"
cp "$jbig2/LICENSE" "$dist/LICENSE-jbig2.txt"
cp "$tclsrc/license.terms" "$dist/LICENSE-tcl.txt"
cp "$tksrc/license.terms" "$dist/LICENSE-tk.txt"
# Parts of Tcl and Tk with terms of their own (SRC/DOC/release.md, "The present bundles").
cp "$tclsrc/libtommath/LICENSE" "$dist/LICENSE-libtommath.txt"
# Of a source file its first comment, of the list its first paragraph; `check-texts` looks whether they are the notices.
sed -n '1,/\*\//p' "$tksrc/generic/nanosvg.h" > "$dist/LICENSE-nanosvg.txt"
sed -n '1,/\*\//p' "$tksrc/generic/tkImgGIF.c" > "$dist/LICENSE-tkimggif.txt"
sed -n '1,/\*\//p' "$tclsrc/unix/tclUnixFCmd.c" > "$dist/LICENSE-tclunixfcmd.txt"
gzip -dc "$tclsrc/library/cookiejar/public_suffix_list.dat.gz" | sed -n '1,/^$/p' > "$dist/LICENSE-public-suffix-list.txt"
# What is linked into the three programs.
python3 -I SRC/TOOLS/packaging/gtk_bundle.py licences --lean "$lean" --core "$jpx" "$jbig2" "$dist/licences"
chmod 0755 "$dist/leanpdf" "$dist/install-desktop.sh" "$dist/bin/viewer" "$dist/bin/worker" "$dist/bin/inspect"

# 4. Pack deterministically.
(cd dist && tar --sort=name --mtime="@$SOURCE_DATE_EPOCH" --owner=0 --group=0 --numeric-owner \
  --mode=a+rX,u+w,go-w --pax-option=exthdr.name=%d/PaxHeaders/%f,delete=atime,delete=ctime \
  -cf - LeanPDF) | gzip -n -9 > "$out"
echo "wrote $out"
# Reported only: at VeriLib a missing text must not stop a release. release.yml runs the same check and stops.
python3 -I SRC/TOOLS/packaging/gtk_bundle.py check-texts "$out" || echo "WARNING: licence texts, see above" >&2
