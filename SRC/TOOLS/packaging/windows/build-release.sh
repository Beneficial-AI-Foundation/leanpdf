#!/usr/bin/env bash
# Second half of the Windows release (build-release.ps1 next to this file starts it): builds,
# self-checks and packs LeanPDF-windows-x86_64.zip under MSYS2's bash, offline.
#
#   build-release.sh WORK OUT      (Windows paths with forward slashes, e.g. C:/spb C:/out)
#
# WORK holds msys64/, lean/, python/, in/ (the pinned package files and source archives) and src/
# (a copy of the repository). The layout of the archive is ledger Decisions 2026-12-15 (20.1) (d).
#
# There is no list of skipped suites here: without the document worker's confinement the suites
# `worker`, `worker-confinement`, `uri-shown` and `worker-stop` fail and so does this script. An
# unconfined build is never packed.
set -euo pipefail
[ $# -eq 2 ] || { echo "usage: $0 WORK OUT" >&2; exit 2; }
w=$1 out=$2
: "${SOURCE_DATE_EPOCH:?SOURCE_DATE_EPOCH must be set}"
export PATH="/usr/bin:$PATH"
W=$(cygpath -u "$w")
fail() { echo "build-release.sh: $*" >&2; exit 1; }
step() { echo "==> $*"; }

step "installing the pinned MSYS2 packages from their files"
# The base image's sync databases need a keyring and are not used.
rm -f /var/lib/pacman/sync/*.db*
pacman -U --noconfirm --noprogressbar "$W"/in/*.pkg.tar.zst
# `python3`, as the repository's scripts call it: the pinned Python, with LF output. (A shell
# wrapper: the embeddable Python has no python3.exe.)
mkdir -p "$W/shim"
printf '#!/bin/sh\nexec "%s/python/python.exe" "$@"\n' "$W" > "$W/shim/python3"
chmod +x "$W/shim/python3"
# CLANG64 before Lean: the Lean toolchain carries its own `clang`, without C library headers.
export PATH="$W/shim:/clang64/bin:$W/lean/bin:/usr/bin:$(cygpath -u "$SYSTEMROOT")/System32"
clang --version | head -1; lean --version; python3 --version

step "Tcl/Tk 9.0.4 (win/configure, CLANG64)"
# No build paths in __FILE__ strings and no link time in the PE headers.
mkdir -p "$W/tcl" "$W/tk"
tar -xzf "$W"/in/tcl9.*-src.tar.gz -C "$W/tcl" --strip-components=1
tar -xzf "$W"/in/tk9.*-src.tar.gz -C "$W/tk" --strip-components=1
rm -rf "$W"/tcl/pkgs/*
lf='-Wl,--no-insert-timestamp -Wl,--build-id=none'
set +e   # a subshell after `||` would ignore errors inside it
(
  set -e
  export CC="clang -ffile-prefix-map=$w=/build"
  cd "$W/tcl/win"
  ./configure --prefix="$w/tcltk" --enable-64bit --disable-zipfs
  # The shared Windows build copies the prebuilt zlib1.dll and libtommath.dll of the source
  # archive. Compile both from their sources into tcl90.dll instead, as Tcl's static build does.
  sed -i \
    -e 's/-DTCL_WITH_EXTERNAL_TOMMATH=1/-DTCL_WITH_INTERNAL_ZLIB=1/' \
    -e 's/ \${ZLIB_DLL_FILE} \${TOMMATH_DLL_FILE}//' \
    -e "s/ \$(shell \$(CYGPATH) '\${ZLIB_DIR_NATIVE}\/win64\/libz.dll.a') \$(shell \$(CYGPATH) '\${TOMMATH_DIR_NATIVE}\/win64\/libtommath.dll.a')//" \
    -e 's/^TCL_OBJS = \${GENERIC_OBJS} \${WIN_OBJS} *$/TCL_OBJS = ${GENERIC_OBJS} ${WIN_OBJS} ${ZLIB_OBJS} ${TOMMATH_OBJS}/' \
    Makefile
  grep -q 'TCL_WITH_INTERNAL_ZLIB' Makefile && grep -q '^TCL_OBJS = .*ZLIB_OBJS.*TOMMATH_OBJS' Makefile \
    || fail "Tcl's Makefile changed: cannot build zlib and libtommath from source"
  make -j4 LDFLAGS_OPTIMIZE="$lf"
  make install LDFLAGS_OPTIMIZE="$lf"
  cd "$W/tk/win"
  ./configure --prefix="$w/tcltk" --with-tcl="$w/tcl/win" --enable-64bit --disable-zipfs
  make -j4 LDFLAGS_OPTIMIZE="$lf"
  make install LDFLAGS_OPTIMIZE="$lf"
) > "$W/tcltk.log" 2>&1
rc=$?
set -e
[ "$rc" = 0 ] || { tail -60 "$W/tcltk.log"; fail "building Tcl/Tk failed"; }
# 9.0.4's win/configure leaves autoconf placeholders in the .pc files (task 20.6).
sed -i 's/@[A-Z_]*@//g' "$W/tcltk/lib/pkgconfig/tcl.pc" "$W/tcltk/lib/pkgconfig/tk.pc"

step "LeanPDF"
cd "$W/src"
# Use the three pinned Lake sources offline, as in the Linux release.
unpack_lake_source() {
  local package=$1 repo=$2 rev archive
  rev=$(python3 -I -c 'import json,sys; print(next(p["rev"] for p in json.load(open("lake-manifest.json", encoding="utf-8"))["packages"] if p["name"].strip("\u00ab\u00bb") == sys.argv[1]), end="")' "$package")
  archive="$W/in/$repo-$rev.tar.gz"
  [ -f "$archive" ] || fail "no pinned $repo $rev in $W/in"
  mkdir -p "$W/$package"
  tar -xzf "$archive" -C "$W/$package" --strip-components=1
  [ -f "$W/$package/lakefile.lean" ] || fail "the $package archive has no lakefile.lean"
}
unpack_lake_source jpeg2000 jpeg2000-lean
unpack_lake_source jbig2 lean-jbig2
unpack_lake_source lean-gtk lean-gtk
[ -f "$W/jbig2/LICENSE" ] || fail "the jbig2 archive has no LICENSE"
mkdir -p .lake
python3 -I - "$w" > .lake/package-overrides.json <<'PY'
import json, sys
# Lake looks the package up by its name with the guillemets; escapes, so that no code page matters.
packages = [{"type": "path", "name": name, "dir": sys.argv[1] + "/" + name.strip("\u00ab\u00bb"),
             "inherited": False, "scope": "", "configFile": "lakefile.lean",
             "manifestFile": "lake-manifest.json"} for name in ("jpeg2000", "jbig2", "\u00ablean-gtk\u00bb")]
json.dump({"version": "1.3.0", "packages": packages}, sys.stdout)
PY

# Set before the first `lake` call: the lakefile computes the viewer's Tk link flags when it is
# elaborated.
export PKG_CONFIG_PATH="$w/tcltk/lib/pkgconfig" LEANPDF_CLANG64="$w/msys64/clang64"
lake build
lake build viewer viewer-test tests

step "self-checks: every suite and the worker's confinement"
# SRC/TOOLS/check-hygiene.sh is not run here: its axiom audit and scan fixtures do not work on Windows
# yet. It checks the Lean sources, which are the same on every platform, and the Linux and macOS
# releases and CI run it.
clang -municode -O2 -Wall -o "$w/desktop.exe" SRC/TOOLS/packaging/windows/desktop.c -ladvapi32 -luser32
on_desktop() { "$W/desktop.exe" "$1"; }   # see desktop.c
bash_w=$(cygpath -m /usr/bin/bash.exe)
export LEANPDF_TIME_SCALE=3
on_desktop "$w/lean/bin/lake.exe exe tests"
on_desktop "$bash_w --noprofile --norc SRC/TOOLS/worker-confinement-test.sh --no-build"

step "staging"
b=.lake/build/bin d=dist/LeanPDF
SRC/TOOLS/packaging/windows/stage.sh $b "$W/tcltk" "$W/tcl" "$W/tk" dist
cp "$W/jbig2/LICENSE" "$d/LICENSE-jbig2.txt"
python3 -I SRC/TOOLS/packaging/gtk_bundle.py licences --lean "$w/lean" --core "$w/jpeg2000" "$w/jbig2" "$d/licences"
# Everything the executables import is in the archive or part of Windows.
for f in "$d"/bin/*; do
  objdump -p "$f" | sed -n 's/.*DLL Name: *//p' | tr -d '\r' | while read -r dll; do
    case "${dll,,}" in api-ms-win-*|ucrtbase.dll) continue ;; esac
    [ -e "$d/bin/$dll" ] || [ -e "$(cygpath -u "$SYSTEMROOT")/System32/$dll" ] \
      || { echo "$f imports $dll, which is neither packed nor part of Windows" >&2; exit 1; }
  done || fail "an unpacked DLL is missing"
done

step "the viewer, on the staged layout"
smoke=dist/smoke
mkdir -p $smoke/out; cp -R "$d/bin" "$d/lib" $smoke/; cp $b/viewer-test.exe $smoke/bin/
# The viewer renders page 1 through its confined worker.
python3 -I SRC/TOOLS/viewer-smoke-pdf.py $smoke/two.pdf
LEANPDF_VIEWER_VIEW=single LEANPDF_VIEWER_SMOKE="$w/src/$smoke/out" \
  on_desktop "$w/src/$smoke/bin/viewer-test.exe $w/src/$smoke/two.pdf"
cat $smoke/out/state.txt
grep -q '^title: two.pdf - page [12]/2 - LeanPDF' $smoke/out/state.txt || fail "the viewer did not open the document"
grep -q '^status: .*rendered in ' $smoke/out/state.txt || fail "the viewer did not render a page"
! grep -q 'in this process' $smoke/out/state.txt || fail "the viewer did not use its confined worker"
# The scripted keys (next page, zoom, rotation) need a desktop that can give a window the focus.
if "$W/desktop.exe"; then
  SMOKE_WORKER=1 SRC/TOOLS/viewer-smoke-windows.sh "$PWD/$smoke/bin"
else
  echo "NOT RUN: SRC/TOOLS/viewer-smoke-windows.sh (keys, zoom, rotation): this session has no desktop"
fi

step "packing"
python3 -I SRC/TOOLS/packaging/pack_zip.py "$d" "$out/LeanPDF-windows-x86_64.zip"
# Reported only: at VeriLib a missing text must not stop a release. release.yml runs the same check and stops.
python3 -I SRC/TOOLS/packaging/gtk_bundle.py check-texts "$out/LeanPDF-windows-x86_64.zip" \
  || echo "WARNING: licence texts, see above" >&2
