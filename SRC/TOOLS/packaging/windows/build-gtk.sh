#!/usr/bin/env bash
# Builds, checks and packs the Windows preview bundle with the lean-gtk viewer, LeanPDF-gtk-windows-x86_64.zip (task
# 30.22; SRC/DOC/release.md). It stands beside the release archive of build-release.ps1 and shares nothing with it.
# Run in Git Bash, as the job `windows-gtk` of .github/workflows/windows.yml is set up:
#
#   SOURCE_DATE_EPOCH=$(git log -1 --format=%ct) SRC/TOOLS/packaging/windows/build-gtk.sh [--no-build] OUT_DIR
#
# Needs the Lean toolchain, python3 and MSYS2's CLANG64 environment, named by LEANPDF_CLANG64 and LGTK_CLANG64
# (the same folder). --no-build packs what is built. Afterwards Lake has the option gtk on, until `lake -R build`.
#
# The DLLs are read from the import tables of both programs. All of them are parts of Windows today, so
# none is packed. If a change brings another one, the script names it and stops: the DLL then needs a line here, one in
# `expected` of gtk_bundle.py, and its licence.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)
cd "$root"
python=python3
. SRC/TOOLS/packaging/gtk-common.sh
[ "${OS:-}" = Windows_NT ] || fail "Windows only"
gtk_begin LeanPDF-gtk-windows-x86_64.zip "$@"
bin=.lake/build/bin

if [ "$build" = 1 ]; then
  step "build"
  [ -n "${LEANPDF_CLANG64:-}" ] && [ "$LEANPDF_CLANG64" = "${LGTK_CLANG64:-}" ] \
    || fail "LEANPDF_CLANG64 and LGTK_CLANG64 must name the same CLANG64 folder"
  gtk_lake windowsGtkApp worker-probe
fi

step "the worker's confinement"   # an unconfined worker is never packed
SRC/TOOLS/worker-confinement-test.sh --no-build

step "stage and pack"
cp "$bin/viewer-gtk-win.exe" "$stage/LeanPDF-gtk.exe"
cp "$bin/worker.exe" "$stage/worker.exe"
"$python" -I SRC/TOOLS/packaging/gtk_bundle.py dlls "$stage/LeanPDF-gtk.exe" "$stage/worker.exe" \
  || fail "these DLLs are not part of Windows"
gtk_texts SRC/TOOLS/packaging/windows/README-gtk.txt
"$python" -I SRC/TOOLS/packaging/pack_zip.py "$stage" "$archive"

step "check"
gtk_check
there="$work/unpacked é 100%"
mkdir "$there"
"$python" -I -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$archive" "$there"
# It starts with the DLLs of Windows alone. That it finds its worker and shows a page there, window.py tests in CI.
PATH=/c/Windows/System32 "$there/LeanPDF-gtk/LeanPDF-gtk.exe" --help | grep -F 'usage: viewer-gtk' || fail "the packed viewer does not start"
echo "unpacked: $there/LeanPDF-gtk"
