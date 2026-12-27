#!/usr/bin/env bash
# The lean-gtk viewer for Windows without Win32 (task 30.17a): the same Lean program, the same bridge in C, and
# fake_win.c in the place of lean-gtk's Win32 shim. Runs on Linux, without a display; it says nothing about
# Windows. From anywhere; needs a build with the option gtk (`lake -R -Kgtk=true build`):
#
#   SRC/NATIVE/windows/gtk/fake.sh [FILE.pdf]
#
# It links viewer-gtk-win (the program that ships) and viewer-gtk-win-smoke (GuiTests/WinSmoke.lean) under
# .lake/build/gtk-win-fake/, runs the smoke on the file, then the program itself: with the file, a screen
# reader and a dropped file; and without a file. The fake asks each to close after two seconds. Exit status 0
# if all end with 0.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../../../.." && pwd)"   # SRC/NATIVE/windows/gtk -> the repository root
cd "$repo"
file="${1:-SRC/TEST/golden/text/latin.pdf}"
toolkit="$repo/.lake/packages/lean-gtk"
out="$repo/.lake/build/gtk-win-fake"
mkdir -p "$out"

lake build windowsGtkLib +LeanPdfViewerGtkWin:c +GuiTests.WinSmoke:c worker >"$out/lake.log" 2>&1 || {
  tail -n 40 "$out/lake.log" >&2
  echo "fake.sh: lake build failed (is the option gtk on? lake -R -Kgtk=true build)" >&2
  exit 1
}
cc=(cc -std=c11 -O2 -Wall -Wextra -Werror -D_DEFAULT_SOURCE
  -isystem "$(lean --print-prefix)/include" -I"$toolkit/c/win")
"${cc[@]}" -DLGTK_WIN_NATIVE -c "$toolkit/c/win/lgtk_win_lean.c" -o "$out/bridge.o"
"${cc[@]}" -c "$here/fake_win.c" -o "$out/fake.o"
link() {
  lake env leanc -O2 -c "$1" -o "$out/$2.o"
  # The bridge comes before the archive, which has its refusals for systems without Win32.
  lake env leanc "$out/$2.o" "$out/bridge.o" "$out/fake.o" .lake/build/lib/libleanpdfgtkwin.a -o "$out/$2"
}
link .lake/build/ir/LeanPdfViewerGtkWin.c viewer-gtk-win
link .lake/build/ir/GuiTests/WinSmoke.c viewer-gtk-win-smoke
cp .lake/build/bin/worker "$out/worker"

status=0
try() {
  echo "== $1"
  shift
  "$@" || { echo "fake.sh: it ended with $?" >&2; status=1; }
}
try "viewer-gtk-win-smoke $file" "$out/viewer-gtk-win-smoke" "$out/smoke" "$file"
try "viewer-gtk-win $file, with a screen reader and a dropped file, asked to close after 2 s" \
  env FAKE_CLOSE_MS=2000 FAKE_READER=1 FAKE_DROP=1 FAKE_PICTURE="$out/file.ppm" "$out/viewer-gtk-win" "$file"
try "viewer-gtk-win without a file, asked to close after 2 s" \
  env FAKE_CLOSE_MS=2000 FAKE_PICTURE="$out/none.ppm" "$out/viewer-gtk-win"
exit "$status"
