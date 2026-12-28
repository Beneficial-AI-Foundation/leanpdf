#!/usr/bin/env bash
# The lean-gtk viewer for macOS without AppKit (tasks 30.16a, 30.16b): the same Lean program, the same bridge in C, and
# fake_appkit.c in the place of lean-gtk's AppKit shim. Runs on Linux and on macOS, without a display; it says
# nothing about AppKit. From anywhere; it builds what it needs:
#
#   SRC/NATIVE/macos/gtk/fake.sh [FILE.pdf]
#
# It links LeanPdfGtk (the program of the bundle) and LeanPdfGtkSmoke (GuiTests/MacSmoke.lean) in the layout of
# the bundle under .lake/build/gtk-mac-fake/, runs the smoke on the file, then the program itself with what a user
# does (FAKE_PLAY in fake_appkit.c): a panel, a drop, files from the Finder, menus, full screen, a pinch. Each must bring
# the title or the call that belongs to it. Exit status 0 if all end with 0 and nothing is missing.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../../../.." && pwd)"   # SRC/NATIVE/macos/gtk -> the repository root
cd "$repo"
file="${1:-SRC/TEST/golden/text/latin.pdf}"
toolkit="$repo/.lake/packages/lean-gtk"
out="$repo/.lake/build/gtk-mac-fake"
contents="$out/LeanPdfGtk.app/Contents"
mkdir -p "$contents/MacOS" "$contents/Helpers"

lake build macosGtkLib +LeanPdfViewerGtkMac:c +GuiTests.MacSmoke:c +GuiTests.WindowTimes:c \
  +LeanPdf.Shell.Gui.Test.Corpus:c worker >"$out/lake.log" 2>&1 || {
  tail -n 40 "$out/lake.log" >&2
  echo "fake.sh: lake build failed" >&2
  exit 1
}
cc=(cc -std=c11 -O2 -Wall -Wextra -Werror -D_DEFAULT_SOURCE -D_DARWIN_C_SOURCE
  -isystem "$(lean --print-prefix)/include" -I"$toolkit/c/macos" -I"$toolkit/scripts/macos-fixtures")
"${cc[@]}" -c "$toolkit/c/macos/lgtk_appkit_lean.c" -o "$out/bridge.o"
"${cc[@]}" -c "$here/fake_appkit.c" -o "$out/fake.o"
for m in GuiTests/WindowTimes LeanPdf/Shell/Gui/Test/Corpus; do
  lake env leanc -O2 -c ".lake/build/ir/$m.c" -o "$out/$(basename "$m").o"
done
link() {
  local c="$1" name="$2"
  shift 2
  lake env leanc -O2 -Dmain=lgtk_appkit_client_main -c "$c" -o "$out/$name.o"
  lake env leanc "$out/$name.o" "$@" "$out/bridge.o" "$out/fake.o" .lake/build/lib/libleanpdfgtkmac.a -o "$contents/MacOS/$name"
}
link .lake/build/ir/LeanPdfViewerGtkMac.c LeanPdfGtk
link .lake/build/ir/GuiTests/MacSmoke.c LeanPdfGtkSmoke "$out/WindowTimes.o" "$out/Corpus.o"
cp .lake/build/bin/worker "$contents/Helpers/worker"

status=0
echo "== LeanPdfGtkSmoke $file"
FAKE_WATCH="% (" "$contents/MacOS/LeanPdfGtkSmoke" "$out/smoke" "$file" || { echo "fake.sh: the smoke ended with $?" >&2; status=1; }

# try NAME PLAY FILE-OR-EMPTY TEXT...: runs the viewer with these steps. Each text must be in its output, in this order;
# one that begins with ! must not be there at all.
try() {
  local name="$1" play="$2" shown="$3" log="$out/$1.log" from=1 text line
  local -a args=()
  shift 3
  [ -z "$shown" ] || args=("$shown")
  echo "== LeanPdfGtk, $name: $play"
  FAKE_PLAY="$play" FAKE_CLOSE_MS="${FAKE_CLOSE_MS:-6000}" "$contents/MacOS/LeanPdfGtk" ${args[@]+"${args[@]}"} \
    >"$log" 2>&1 || { echo "FAILED  the viewer ended with $?"; status=1; }
  for text in "$@"; do
    if [ "${text#!}" != "$text" ]; then
      if grep -qF -- "${text#!}" "$log"; then echo "FAILED  there is: ${text#!}"; status=1; else echo "ok      no: ${text#!}"; fi
      continue
    fi
    line="$(tail -n "+$from" "$log" | grep -nF -- "$text" | sed -n '1s/:.*//p' || true)"
    if [ -n "$line" ]; then from=$((from + line)); echo "ok      $text"
    else echo "FAILED  missing: $text"; status=1; sed 's/^/    /' "$log"; fi
  done
}
a="$(cd "$(dirname "$file")" && pwd)/$(basename "$file")"
b="$out/a second file.pdf"
c="$out/saved.pdf"
cp "$a" "$b"
an="$(basename "$a")"
bn="$(basename "$b")"
title='fake window: title "'
try start wait "$a" ", About is told" "$title$an" "menus with" "names for VoiceOver" "closed after" "!refused"
try panel "panel $b|key o|panel|menu Open" "$a" "$title$an" 'panel to open "Open PDF", type "pdf"' "$title$bn" \
  "plays menu" 'panel to open "Open PDF"' "closed after"
try panel-first "panel $b|menu Open" "" 'panel to open "Open PDF"' "$title$bn"
FAKE_WATCH="save cancelled" try cancel "panel|menu Save As" "$a" 'panel to save "Save As", type "pdf"' 'name "save cancelled'
# Every run writes the file anew. The file of the run before is there, and is replaced only after our own question.
: >"$c"
FAKE_WATCH="Replace" try replace "panel $c|menu Save As" "$a" 'panel to save' 'name "Replace this file?"'
[ -s "$c" ] && { echo "FAILED  a file was replaced without our question"; status=1; } || echo "ok      nothing was replaced"
n="$out/new-$$.pdf"
try save "panel $n|menu Save As" "$a" 'panel to save' "$title$(basename "$n")"
[ -s "$n" ] && echo "ok      $(basename "$n") was written" || { echo "FAILED  nothing was written"; status=1; }
try drop "drop $b" "$a" "$title$an" "the place takes files" "$title$bn"
# Files opened with the app: while it runs, and as what it is started with, without an argument. The last run takes its
# mark back, or the viewer would ask before it closes.
u="$out/ünïcode 100% (2).pdf"
cp "$a" "$u"
un="$(basename "$u")"
: >"$out/notes.txt"
try opened "opened $b" "$a" "$title$an" "plays opened" "$title$bn"
try opened-start "start $b" "" "started with" "$title$bn" "closed after"
try opened-name "start $u|opened $b|opened $u" "" "started with" "$title$un" "plays opened" "$title$bn" "plays opened" "$title$un"
FAKE_WATCH="ignored" try opened-two "opened $out/notes.txt;$out;$u" "$a" "$title$an" "$title$un" "; 2 other files ignored"
FAKE_WATCH="folder" try opened-folder "opened $out" "$a" "$title$an" 'it is a folder' "closed after"
FAKE_WATCH="could not be read" try opened-missing "opened $out/gone.pdf" "$a" "$title$an" 'gone.pdf could not be read' "!${title}gone"
FAKE_WATCH="dialog is open" try opened-panel "think|key o|opened $b|panel" "$a" "$title$an" "panel to open" \
  'name "cannot open “a second file.pdf” while a dialog is open' "!$title$bn"
FAKE_WATCH="Unsaved marks" try opened-marks "key a|menu Highlight|opened $b|escape|key z" "$a" "$title* $an" "plays opened" \
  'name "Unsaved marks' "!$title$bn"
try full "menu Enter Full Screen|green|green|menu Exit Full Screen" "$a" "full screen on" "plays green" "plays green" "full screen off"
FAKE_WATCH="%" try zoom "pinch 32768|menu Zoom in" "$a" "plays pinch" 'name "187%"' "plays menu" 'name "200%"'
FAKE_LOOK=dark try dark "wait" "$a" "the appearance is asked for" "$title$an" "the lowest row is 2b2a33" "closed after"
try change "dark|light|dark" "$a" "the appearance is asked for" "plays dark" "plays light" "plays dark" "the lowest row is 2b2a33"
try light "dark|light" "$a" "plays dark" "plays light" "the lowest row is f9f9fa"
FAKE_WATCH="Close" try about "about" "$a" "plays about" 'name "Close"'
exit "$status"
