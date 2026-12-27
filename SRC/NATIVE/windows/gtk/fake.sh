#!/usr/bin/env bash
# The lean-gtk viewer for Windows without Win32 (tasks 30.17a, 30.17b): the same Lean program, the same bridge in C,
# and fake_win.c in the place of lean-gtk's Win32 shim and of our file_win.c. Runs on Linux, without a display; it says
# nothing about Windows: Lean's own IO, for example, reads `\` in a path there only. From anywhere; needs a build with the option gtk (`lake -R -Kgtk=true build`):
#
#   SRC/NATIVE/windows/gtk/fake.sh [FILE.pdf]
#
# It links viewer-gtk-win (the program that ships) and viewer-gtk-win-smoke (GuiTests/WinSmoke.lean) under
# .lake/build/gtk-win-fake/, and runs them in a folder there that has a folder `C:` with copies of the file, so that
# C:/docs/a.pdf is a file: the smoke, with dialogs that save the file under a new name and open another one; then the
# program itself: with the file, a screen reader and a file dropped later; and without a file. The fake asks each to
# close after three seconds. Exit status 0 if all end with 0, the saved file is the old one with an update, and the
# dropped file is shown.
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
"${cc[@]}" -Wno-unused-parameter -c "$here/fake_win.c" -o "$out/fake.o"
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
drive="$(mktemp -d "$out/run.XXXXXX")"
mkdir -p "$drive/C:/docs"
cp "$file" "$drive/C:/docs/a.pdf"
cp "$file" "$drive/C:/docs/ü b.pdf"
cd "$drive"
try "viewer-gtk-win-smoke, with dialogs" env FAKE_DIALOG='C:\docs\new.pdf|C:\docs\ü b.pdf' \
  "$out/viewer-gtk-win-smoke" "$out/smoke" C:/docs/a.pdf new.pdf 'ü b.pdf'
size="$(stat -c %s 'C:/docs/a.pdf')"
if cmp -n "$size" C:/docs/a.pdf C:/docs/new.pdf && [ "$(stat -c %s C:/docs/new.pdf)" -gt "$size" ] &&
  [ "$(ls C:/docs | wc -l)" = 3 ]; then
  echo "new.pdf is a.pdf with an update, and nothing else was written"
else
  echo "fake.sh: C:/docs/new.pdf is not a.pdf with an update, or there are other files: $(ls C:/docs)" >&2
  status=1
fi
try "viewer-gtk-win a.pdf, with a screen reader and a dropped file, asked to close after 3 s" \
  env FAKE_CLOSE_MS=3000 FAKE_READER=1 FAKE_DROP='C:\docs\ü b.pdf' FAKE_PICTURE="$out/file.ppm" \
  "$out/viewer-gtk-win" C:/docs/a.pdf 2>&1 | tee drop.log
grep -q 'title "ü b.pdf - page 1/' drop.log || { echo "fake.sh: the dropped file is not shown" >&2; status=1; }
grep -q 'closed after .* 0 faults' drop.log || { echo "fake.sh: that run did not end well" >&2; status=1; }
# The colour of the background of the status line, in the middle of the lowest row but one of a picture.
shade() { python3 -I -c 'import sys
d = open(sys.argv[1], "rb").read(); _, size, _, p = d.split(b"\n", 3); w, h = map(int, size.split())
i = 3 * ((h - 2) * w + w // 2); print(p[i:i + 3].hex())' "$1"; }
look() {
  try "viewer-gtk-win a.pdf, settings $1, then ${2:-the same}" env FAKE_CLOSE_MS=3000 FAKE_LOOK="$1" ${2:+FAKE_LOOK_LATER="$2"} \
    FAKE_PICTURE="$out/look.ppm" "$out/viewer-gtk-win" C:/docs/a.pdf
  [ "$(shade "$out/look.ppm")" = "$3" ] && echo "the bars have the colour $3" ||
    { echo "fake.sh: the bars have the colour $(shade "$out/look.ppm"), not $3" >&2; status=1; }
}
look light "" f9f9fa
look dark "" 2b2a33
look light dark 2b2a33
look contrast light f9f9fa
try "viewer-gtk-win without a file, asked to close after 3 s" \
  env FAKE_CLOSE_MS=3000 FAKE_PICTURE="$out/none.ppm" "$out/viewer-gtk-win"
exit "$status"
