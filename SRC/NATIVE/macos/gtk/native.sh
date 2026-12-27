#!/usr/bin/env bash
# The lean-gtk viewer for macOS in a real window (tasks 30.16a, 30.16b, 30.34). Needs SRC/NATIVE/macos/gtk/build.sh, and a
# session with a window server: it opens windows and takes the focus. From anywhere:
#
#   SRC/NATIVE/macos/gtk/native.sh links             the bundle: libraries, oldest system, signature
#   SRC/NATIVE/macos/gtk/native.sh smoke FILE [OUT]  the test program plays its own input (it writes over the
#                                                    clipboard)
#   SRC/NATIVE/macos/gtk/native.sh app FILE [OUT]    the shipped program: a window, a picture of it, wheel
#                                                    events from outside, quit, exit code 0
#   SRC/NATIVE/macos/gtk/native.sh open FILE [OUT]   the bundle through Launch Services, as the Finder starts it;
#                                                    then a second file by `open -a` while it runs, and the bundle
#                                                    started by `open -a` with the file. Each must open, and the app
#                                                    that opens PDFs by double click must be the one from before
#
# OUT gets logs and pictures (default SRC/NATIVE/macos/gtk/build/native). Exit status 0 if the case passed.
# Lines with "note:" are reported and decide nothing: macOS may refuse pictures of the screen and events.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
app="$here/build/LeanPdfGtk.app"
bin="$app/Contents/MacOS/LeanPdfGtk"
[ "$(uname)" = Darwin ] || { echo "native.sh: macOS only" >&2; exit 1; }
[ -x "$bin" ] || { echo "native.sh: $app is not built (SRC/NATIVE/macos/gtk/build.sh)" >&2; exit 1; }
mode="${1:-}"
file="${2:-}"
out="${3:-$here/build/native}"
mkdir -p "$out"

if [ "$mode" != links ]; then
  [ -f "$file" ] || { echo "native.sh: no file '$file'; see the head of this script" >&2; exit 2; }
  file="$(cd "$(dirname "$file")" && pwd)/$(basename "$file")"
fi

# alive PID SECONDS: waits until the process ends; fails if it is still there then.
alive() {
  local i=0
  while kill -0 "$1" 2>/dev/null; do
    [ "$i" -lt $(($2 * 10)) ] || return 1
    sleep 0.1
    i=$((i + 1))
  done
}
tool() {
  swiftc -swift-version 5 -O "$here/window.swift" -o "$here/build/test/window" || exit 1
}
window() { "$here/build/test/window" "$@"; }
picture() {   # picture NAME WINDOW: of the window, and of the screen
  screencapture -x -o -l "$2" "$out/$1.png" 2>&1 | sed 's/^/note: screencapture: /'
  screencapture -x "$out/$1-screen.png" 2>&1 | sed 's/^/note: screencapture: /'
  [ -s "$out/$1.png" ] && echo "note: picture $1.png" || echo "note: no picture of the window"
}

case "$mode" in
links)
  status=0
  for b in "$bin" "$app/Contents/Helpers/worker"; do
    otool -L "$b"
    # Sound, capture, the web, another toolkit. Only what macOS brings may be linked at all.
    if otool -L "$b" | tail -n +2 | grep -E -i \
      'AudioToolbox|AudioUnit|CoreAudio|AVF|CoreMedia|ScreenCaptureKit|WebKit|Network\.framework|CFNetwork|/Tk|/Tcl|libtk|libtcl'; then
      echo "FAILED  $(basename "$b") links a library that it must not" >&2
      status=1
    fi
    if otool -L "$b" | tail -n +2 | grep -v -E '^[[:space:]]+(/System/Library/|/usr/lib/)'; then
      echo "FAILED  $(basename "$b") links a library that is not part of macOS" >&2
      status=1
    fi
  done
  for b in "$bin" "$app/Contents/Helpers/worker"; do
    minos="$(vtool -show-build "$b" | awk '$1 == "minos" { print $2 }')"
    echo "oldest macOS of $(basename "$b"): $minos"
    [ "$minos" = 15.0 ] || { echo "FAILED  oldest macOS of $(basename "$b") $minos, not 15.0" >&2; status=1; }
  done
  codesign -v --strict --verbose=2 "$app" || status=1
  codesign -v --verbose=2 "$app/Contents/Helpers/worker" || status=1
  plutil -p "$app/Contents/Info.plist"
  exit "$status"
  ;;
smoke)
  "$here/build/test/LeanPdfGtkSmoke" "$out/smoke" "$file" 2>&1 | tee "$out/smoke.txt"
  code="${PIPESTATUS[0]}"
  echo "exit code $code"
  exit "$code"
  ;;
app)
  tool
  "$bin" "$file" >"$out/app.txt" 2>&1 &
  pid=$!
  status=0
  if seen="$(window wait "$pid" 40)"; then
    echo "ok      window $seen"
    sleep 3
    picture app "${seen%% *}"
    window scroll "$pid" && echo "note: wheel events sent; compare app.png and app-scrolled.png"
    sleep 1
    picture app-scrolled "${seen%% *}"
  else
    echo "FAILED  no window within 40 s" >&2
    status=1
  fi
  window quit "$pid" || status=1
  if alive "$pid" 20; then
    wait "$pid"
    code=$?
    echo "exit code $code"
    [ "$code" = 0 ] || status=1
  else
    echo "FAILED  still running 20 s after it was asked to quit" >&2
    sample "$pid" 2 -file "$out/app-sample.txt" >/dev/null 2>&1
    kill "$pid"
    status=1
  fi
  sed 's/^/output: /' "$out/app.txt"
  exit "$status"
  ;;
open)
  tool
  status=0
  # shows TEXT WHAT: the title of the window of $pid begins with TEXT within 20 s. If macOS tells no title, a picture has to do.
  shows() {
    local title="" told=""
    for _ in $(seq 1 100); do
      if title="$(window title "$pid" 2>/dev/null)"; then
        told=1
        case "$title" in "$1"*) echo "ok      $2: title \"$title\""; return ;; esac
      fi
      sleep 0.2
    done
    if [ -n "$told" ]; then echo "FAILED  $2: the title is \"$title\", not \"$1\"" >&2; status=1
    else echo "note: $2: macOS does not tell the title; see the picture"; fi
  }
  # started BEFORE: sets pid to the process that is not in BEFORE; empty if there is none within 10 s.
  started() {
    local p
    pid=""
    for _ in $(seq 1 100); do
      for p in $(pgrep -x LeanPdfGtk); do
        case "$1" in *" $p "*) ;; *) pid="$p" ;; esac
      done
      [ -z "$pid" ] || return 0
      sleep 0.1
    done
    return 1
  }
  running() { echo " $(pgrep -x LeanPdfGtk | tr '\n' ' ')"; }
  ended() {
    window quit "$pid" || status=1
    if alive "$pid" 20; then echo "ok      ended"; else
      echo "FAILED  still running 20 s after it was asked to quit" >&2
      kill "$pid"
      status=1
    fi
  }
  first="$(basename "$file")"
  second="$out/a second file.pdf"
  cp "$file" "$second"
  # The app that opens PDFs by double click must be the same before and after.
  opener() {
    swift -e 'import AppKit; import UniformTypeIdentifiers
      print(NSWorkspace.shared.urlForApplication(toOpen: UTType.pdf)?.path ?? "none")' 2>/dev/null || echo unknown
  }
  usual="$(opener)"

  before="$(running)"
  open -n "$app" --args "$file" || { echo "FAILED  Launch Services refuses the bundle" >&2; exit 1; }
  started "$before" || { echo "FAILED  no process within 10 s" >&2; exit 1; }
  if seen="$(window wait "$pid" 40)"; then
    echo "ok      window $seen"
    shows "$first" "started with an argument"
    picture open "${seen%% *}"
    # A second file while it runs: it goes to this process, and opens in its window.
    now="$(running)"
    if open -a "$app" "$second"; then
      shows "a second file.pdf" "a second file by open -a while it runs"
      kill -0 "$pid" 2>/dev/null || { echo "FAILED  ended by a second file from outside" >&2; status=1; }
      [ "$(running)" = "$now" ] || echo "note: open -a has started another process"
      picture open-second "${seen%% *}"
    else
      echo "FAILED  Launch Services does not give the second file to the bundle" >&2
      status=1
    fi
  else
    echo "FAILED  no window within 40 s" >&2
    status=1
  fi
  ended
  # Started with a file from outside, without an argument.
  before="$(running)"
  if open -a "$app" "$file"; then
    if started "$before" && seen="$(window wait "$pid" 40)"; then
      echo "ok      window $seen, started with a file from outside"
      shows "$first" "started by open -a with a file"
      picture open-start "${seen%% *}"
      ended
    else
      echo "FAILED  no window when started with a file from outside" >&2
      status=1
    fi
  else
    echo "FAILED  Launch Services does not start the bundle with a file" >&2
    status=1
  fi
  after="$(opener)"
  echo "note: PDFs are opened by $after"
  case "$usual" in
    *LeanPdfGtk.app*) echo "note: it was this app before the test already" ;;
    *) case "$after" in *LeanPdfGtk.app*) echo "FAILED  the app has become the one that opens PDFs" >&2; status=1 ;; esac ;;
  esac
  exit "$status"
  ;;
*)
  sed -n '2,19p' "$0"
  exit 2
  ;;
esac
