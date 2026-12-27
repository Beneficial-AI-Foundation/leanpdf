#!/usr/bin/env bash
# Unpacks the Linux preview bundle as a user would, and uses it on an X server of its own (task 30.22).
#
#   SRC/TOOLS/packaging/linux/try-gtk.sh ARCHIVE [OUT_DIR]
#
# The folder has a space, a letter outside ASCII and a % in its name. Checked are: the worker's confinement; the
# launcher with the little that a desktop gives a program (DISPLAY, HOME, PATH); a document opened and drawn, by a
# worker from the bundle that is under seccomp; Ctrl+Q; the installer, and its menu entry started by GLib.
# Needs Xvfb, xdotool, xwd and python3; without desktop-file-validate or gio their steps are NOT RUN. OUT_DIR
# (default: the work folder) gets page.xwd and, with ImageMagick, page.png. GTK_DISPLAY is the display number
# (default 175). Nothing is deleted.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../../.."
[ $# -ge 1 ] || { echo "usage: $0 ARCHIVE [OUT_DIR]" >&2; exit 2; }
archive=$1
work=$(mktemp -d "${TMPDIR:-/tmp}/try-gtk.XXXXXX")
out=${2:-$work}
mkdir -p "$out" "$work/home"
there="$work/LeanPDF é 100%"
mkdir "$there"
tar -xzf "$archive" -C "$there"
b="$there/LeanPDF-gtk"
export DISPLAY=:${GTK_DISPLAY:-175}
pids=()
trap 'for p in "${pids[@]}"; do kill "$p" 2>/dev/null || true; done' EXIT
ok() { echo "ok      $*"; }
fail() { echo "FAILED  $*" >&2; exit 1; }
skip() { echo "NOT RUN $*"; }
for p in Xvfb xdotool xwd python3; do command -v "$p" >/dev/null || fail "$p is missing"; done
desktop=(env -i "DISPLAY=$DISPLAY" "HOME=$work/home" PATH=/usr/bin:/bin)

line=$(cd / && env -i "$b/bin/worker" </dev/null 2>&1) || fail "the worker: $line"
case "$line" in *"confined (Linux seccomp"*) ok "$line" ;; *) fail "the worker says: $line" ;; esac

Xvfb "$DISPLAY" -screen 0 1400x1000x24 -nolisten tcp >"$work/xvfb.log" 2>&1 &
pids+=($!)
for _ in $(seq 50); do xdotool getdisplaygeometry >/dev/null 2>&1 && break; sleep 0.1; done
python3 -I SRC/TOOLS/viewer-smoke-pdf.py "$work/zwei Blätter.pdf"

# shown: waits for a window with the document's title, and says its number.
shown() {
  local w
  for _ in $(seq 150); do
    w=$(xdotool search --onlyvisible --name '^zwei Blätter.pdf - page 1/2 - LeanPDF$' 2>/dev/null | head -n1) || true
    if [ -n "$w" ]; then echo "$w"; return; fi
    sleep 0.1
  done
  return 1
}

"${desktop[@]}" "$b/leanpdf-gtk" "$work/zwei Blätter.pdf" >"$work/viewer.log" 2>&1 &
viewer=$!
pids+=("$viewer")
window=$(shown) || { cat "$work/viewer.log" >&2; fail "no window with the document"; }
ok "window: $(xdotool getwindowname "$window")"
sleep 1

worker=""
for p in $(pgrep -P "$viewer"); do
  if [ "$(tr '\0' '\n' <"/proc/$p/cmdline" | head -n1)" = "$b/bin/worker" ]; then worker=$p; fi
done
[ -n "$worker" ] || fail "no worker of the bundle runs under the viewer"
grep -q '^Seccomp:[[:space:]]*2$' "/proc/$worker/status" || fail "the viewer's worker has no seccomp filter"
ok "the viewer's worker is the one of the bundle, under seccomp"

xwd -silent -root -out "$out/page.xwd"
if command -v convert >/dev/null; then convert "xwd:$out/page.xwd" "$out/page.png"; fi
python3 -I - "$out/page.xwd" <<'PY' || fail "the page is not drawn (see $out/page.xwd)"
import collections, struct, sys
data = open(sys.argv[1], "rb").read()
h = struct.unpack(">25I", data[:100])
width, height, line, start = h[4], h[5], h[12], h[0] + 12 * h[19]
assert h[11] == 32
order = "<" if h[7] == 0 else ">"
seen = collections.Counter()
for y in range(0, height, 4):
    row = struct.unpack_from(f"{order}{width}I", data, start + y * line)
    seen.update(p & 0xFFFFFF for p in row[::4])
total = sum(seen.values())
print(f"ok      {len(seen)} colours; white {100 * seen[0xFFFFFF] // total} %")
# A sheet of white paper with something on it, in a window with bars.
sys.exit(not (seen[0xFFFFFF] > total // 10 and len(seen) > 20))
PY

xdotool windowfocus "$window" key ctrl+q
code=0; wait "$viewer" || code=$?
[ "$code" = 0 ] || { cat "$work/viewer.log" >&2; fail "exit code $code after Ctrl+Q"; }
[ ! -s "$work/viewer.log" ] || { cat "$work/viewer.log" >&2; fail "messages on the terminal"; }
ok "Ctrl+Q ends it with exit code 0 and no message"

data="$work/menu data"
XDG_DATA_HOME=$data "$b/install-desktop.sh" >/dev/null
entry=$data/applications/leanpdf-gtk.desktop
grep -Fxq "Exec=/bin/sh \"${b//%/%%}/leanpdf-gtk\" %f" "$entry" || fail "the entry: $(grep Exec "$entry")"
[ "$(cd "$data" && find . ! -type d | sort | tr '\n' ' ')" = \
  "./applications/leanpdf-gtk.desktop ./icons/hicolor/512x512/apps/leanpdf-gtk.png " ] || fail "the installer wrote other files"
ok "the installer writes the menu entry and the icon, and nothing else"
if command -v desktop-file-validate >/dev/null; then
  desktop-file-validate "$b/leanpdf-gtk.desktop" "$entry"
  ok "desktop-file-validate"
else
  skip "desktop-file-validate: not installed"
fi
if command -v gio >/dev/null; then
  "${desktop[@]}" gio launch "$entry" "$work/zwei Blätter.pdf" >"$work/gio.log" 2>&1 &
  pids+=($!)
  window=$(shown) || { cat "$work/gio.log" >&2; fail "the menu entry opens no window"; }
  ok "the menu entry, started by GLib, opens the document"
  xdotool windowfocus "$window" key ctrl+q
  for _ in $(seq 50); do xdotool getwindowname "$window" >/dev/null 2>&1 || break; sleep 0.1; done
  if xdotool getwindowname "$window" >/dev/null 2>&1; then fail "the window stays after Ctrl+Q"; fi
else
  skip "the start by GLib: gio is not installed"
fi
echo "unpacked: $b; pictures: $out"
