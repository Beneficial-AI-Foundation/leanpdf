#!/usr/bin/env bash
# Unpacks the macOS preview bundle as a user would, and uses it (task 30.23). With LeanPdf.app as the third argument it
# puts both apps into one folder and lets both show the same file at the same time. Opens windows and takes the focus.
#
#   SRC/TOOLS/packaging/macos/try-gtk.sh ARCHIVE OUT_DIR [LeanPdf.app]
#
# For each app: the signature holds in that folder; Launch Services starts it, as the Finder does; it has a window; the
# title names the file; the document worker that it started is the one in its own bundle. Then all of this holds for
# both at once, one ends and the other stays, and the file is unchanged. macOS may keep titles and pictures of the
# screen to itself: such lines begin with "note:" and decide nothing.
# OUT_DIR gets a picture of each window. Needs the Xcode command line tools and python3. Nothing is deleted.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../../../.."
[ $# -eq 2 ] || [ $# -eq 3 ] || { echo "usage: $0 ARCHIVE OUT_DIR [LeanPdf.app]" >&2; exit 2; }
[ "$(uname -s)" = Darwin ] || { echo "$0: macOS only" >&2; exit 1; }
archive=$1
mkdir -p "$2"
out=$(cd "$2" && pwd)
other=${3:-}
work=$(mktemp -d "${TMPDIR:-/tmp}/try-gtk.XXXXXX")
work=$(cd "$work" && pwd -P)
apps="$work/My Applications"
file="$work/two pages.pdf"
pids=""
trap 'for p in $pids; do kill "$p" 2>/dev/null || true; done' EXIT
ok() { echo "ok      $*"; }
fail() { echo "FAILED  $*" >&2; exit 1; }

swiftc -swift-version 5 -O SRC/NATIVE/macos/gtk/window.swift -o "$work/window"
python3 -I SRC/TOOLS/viewer-smoke-pdf.py "$file"
before=$(shasum -a 256 "$file")

mkdir "$apps" "$work/unpacked"
ditto -x -k "$archive" "$work/unpacked"
ditto "$work/unpacked/LeanPDF-gtk/LeanPdfGtk.app" "$apps/LeanPdfGtk.app"
names=LeanPdfGtk
if [ -n "$other" ]; then
  ditto "$other" "$apps/LeanPdf.app"
  names="LeanPdf LeanPdfGtk"
fi
idents=""
for n in $names; do
  codesign --verify --deep --strict "$apps/$n.app" || fail "the signature of $n.app"
  ident=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$apps/$n.app/Contents/Info.plist")
  case " $idents " in *" $ident "*) fail "two apps with the identifier $ident" ;; esac
  idents="$idents $ident"
  ok "$n.app: signature, identifier $ident"
done

program() { ps -ww -o comm= -p "$1" 2>/dev/null || true; }

# start NAME: starts the app with the file; sets pid.
start() {
  local p
  pid=""
  open -n "$apps/$1.app" --args "$file" || fail "Launch Services refuses $1.app"
  for _ in $(seq 100); do
    for p in $(pgrep -x "$1" || true); do
      case "$(program "$p")" in *"/My Applications/$1.app/Contents/MacOS/$1") pid=$p ;; esac
    done
    [ -z "$pid" ] || break
    sleep 0.1
  done
  [ -n "$pid" ] || fail "no process of $1.app within 10 s"
  pids="$pids $pid"
}

# shows NAME PID: a window, the file's name in its title, and the bundle's own worker.
shows() {
  local seen title="" worker="" p
  seen=$("$work/window" wait "$2" 40) || fail "$1 has no window"
  for _ in $(seq 200); do
    title=$("$work/window" title "$2" 2>/dev/null) || title=""
    for p in $(pgrep -P "$2" || true); do
      case "$(program "$p")" in *"/My Applications/$1.app/Contents/Helpers/worker") worker=$p ;; esac
    done
    case "$title" in *"two pages.pdf"*) [ -z "$worker" ] || break ;; esac
    sleep 0.1
  done
  [ -n "$worker" ] || fail "$1 runs no worker of its own bundle; its children: $(pgrep -P "$2" | tr '\n' ' ')"
  case "$title" in
    *"two pages.pdf"*) ok "$1: window $seen, title \"$title\", its own worker $worker" ;;
    "") ok "$1: window $seen, its own worker $worker"; echo "note: macOS does not tell the title of $1" ;;
    *) fail "the title of $1 is \"$title\"" ;;
  esac
  sleep 1
  screencapture -x -o -l "${seen%% *}" "$out/bundle-$1.png" 2>&1 | sed 's/^/note: screencapture: /' || true
}

# ends NAME PID: asked to quit, as by the Dock.
ends() {
  "$work/window" quit "$2" || fail "$1 cannot be asked to quit"
  for _ in $(seq 200); do
    kill -0 "$2" 2>/dev/null || { ok "$1 ended"; return; }
    sleep 0.1
  done
  fail "$1 still runs 20 s after it was asked to quit"
}

if [ -n "$other" ]; then
  start LeanPdf; old=$pid
  shows LeanPdf "$old"
fi
start LeanPdfGtk; new=$pid
shows LeanPdfGtk "$new"
if [ -n "$other" ]; then
  shows LeanPdf "$old"
  kill -0 "$new" 2>/dev/null || fail "LeanPdfGtk is gone"
  ok "both apps show the same file at the same time"
  ends LeanPdfGtk "$new"
  shows LeanPdf "$old"
  ends LeanPdf "$old"
else
  ends LeanPdfGtk "$new"
fi
[ "$(shasum -a 256 "$file")" = "$before" ] || fail "the file has changed"
ok "the file is unchanged"
echo "apps: $apps; pictures: $out"
