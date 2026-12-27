#!/usr/bin/env bash
# The lean-gtk viewer for macOS without AppKit (task 30.16a): the same Lean program, the same bridge in C, and
# fake_appkit.c in the place of lean-gtk's AppKit shim. Runs on Linux and on macOS, without a display; it says
# nothing about AppKit. From anywhere; needs a build with the option gtk (`lake -R -Kgtk=true build`):
#
#   SRC/NATIVE/macos/gtk/fake.sh [FILE.pdf]
#
# It links LeanPdfGtk (the program of the bundle) and LeanPdfGtkSmoke (GuiTests/MacSmoke.lean) in the layout of
# the bundle under .lake/build/gtk-mac-fake/, runs the smoke on the file, then the program itself, which the
# fake asks to close after two seconds. Exit status 0 if both end with 0.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../../../.." && pwd)"   # SRC/NATIVE/macos/gtk -> the repository root
cd "$repo"
file="${1:-SRC/TEST/golden/text/latin.pdf}"
toolkit="$repo/.lake/packages/lean-gtk"
out="$repo/.lake/build/gtk-mac-fake"
contents="$out/LeanPdfGtk.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Helpers"

lake build macosGtkLib +LeanPdfViewerGtkMac:c +GuiTests.MacSmoke:c worker >"$out/lake.log" 2>&1 || {
  tail -n 40 "$out/lake.log" >&2
  echo "fake.sh: lake build failed (is the option gtk on? lake -R -Kgtk=true build)" >&2
  exit 1
}
cc=(cc -std=c11 -O2 -Wall -Wextra -Werror -D_DEFAULT_SOURCE -D_DARWIN_C_SOURCE
  -isystem "$(lean --print-prefix)/include" -I"$toolkit/c/macos" -I"$toolkit/scripts/macos-fixtures")
"${cc[@]}" -c "$toolkit/c/macos/lgtk_appkit_lean.c" -o "$out/bridge.o"
"${cc[@]}" -c "$here/fake_appkit.c" -o "$out/fake.o"
link() {
  lake env leanc -O2 -Dmain=lgtk_appkit_client_main -c "$1" -o "$out/$2.o"
  lake env leanc "$out/$2.o" "$out/bridge.o" "$out/fake.o" .lake/build/lib/libleanpdfgtkmac.a -o "$contents/MacOS/$2"
}
link .lake/build/ir/LeanPdfViewerGtkMac.c LeanPdfGtk
link .lake/build/ir/GuiTests/MacSmoke.c LeanPdfGtkSmoke
cp .lake/build/bin/worker "$contents/Helpers/worker"

status=0
echo "== LeanPdfGtkSmoke $file"
"$contents/MacOS/LeanPdfGtkSmoke" "$out/smoke" "$file" || { echo "fake.sh: the smoke ended with $?" >&2; status=1; }
echo "== LeanPdfGtk $file, asked to close after 2 s"
FAKE_CLOSE_MS=2000 "$contents/MacOS/LeanPdfGtk" "$file" || { echo "fake.sh: the viewer ended with $?" >&2; status=1; }
exit "$status"
