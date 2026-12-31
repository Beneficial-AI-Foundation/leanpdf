#!/usr/bin/env bash
# Builds the lean-gtk viewer for macOS (task 30.16a). From anywhere:
#
#   lake build && lake build macosGtkApp      (or: SRC/NATIVE/macos/gtk/build.sh)
#
# makes in SRC/NATIVE/macos/gtk/build/:
#   LeanPdfGtk.app          Contents/MacOS/LeanPdfGtk, Contents/Helpers/worker, icon, Info.plist; signed ad hoc
#   test/LeanPdfGtkSmoke    test only: the same program playing its own input (GuiTests/MacSmoke.lean), with
#                           `worker` beside it
#   link.log                what the linker said
#
# Needs what SRC/NATIVE/macos/build.sh needs: the Lean toolchain and the Xcode command line tools. Never starts
# the app. LeanPdf.app is a different program and is not touched.
#
# lean-gtk's AppKit shim (c/macos/lgtk_appkit.m) owns the process's `main`, because AppKit must run on the first
# thread. It starts the Lean program on a second one as `lgtk_appkit_client_main`, so the C that Lean made of the
# two root modules is compiled with that name for `main`. The shim for sound is not compiled, and no sound
# framework is linked.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../../../.." && pwd)"   # SRC/NATIVE/macos/gtk -> the repository root
out="$here/build"
toolkit="$repo/.lake/packages/lean-gtk"
# shellcheck source=../tests/cflags.sh
. "$here/../tests/cflags.sh"   # harden

if [ "$(uname)" != Darwin ]; then
  echo "SRC/NATIVE/macos/gtk/build.sh: macOS only (fake.sh tries the program without AppKit)" >&2
  exit 1
fi

# 1. The Lean side. `lake build macosGtkApp` builds it and then runs this script with LEANPDF_MACOS_LAKE_DONE=1.
if [ "${LEANPDF_MACOS_LAKE_DONE:-0}" != 1 ]; then
  (cd "$repo" && lake build macosGtkLib +LeanPdfViewerGtkMac:c +GuiTests.MacSmoke:c \
    +GuiTests.WindowTimes:c +LeanPdf.Shell.Gui.Test.Corpus:c worker)
fi
lib="$repo/.lake/build/lib/libleanpdfgtkmac.a"
worker="$repo/.lake/build/bin/worker"
prefix="$(cd "$repo" && lean --print-prefix)"
leanlibs=(-L "$prefix/lib/lean" -L "$prefix/lib"
  -lleancpp -lInit -lStd -lleanrt -lcadical -lc++ -lgmp -luv)
mkdir -p "$out/obj" "$out/test"

# 2. The shim, its bridge and the two roots, for the same oldest system as LeanPdf.app.
min=15.0
cc=(xcrun --sdk macosx clang -O2 "-mmacosx-version-min=$min" -I "$toolkit/c/macos")
"${cc[@]}" -std=c11 -D_DARWIN_C_SOURCE -Wall -Wextra "${harden[@]}" -fobjc-arc -fblocks \
  -c "$toolkit/c/macos/lgtk_appkit.m" -o "$out/obj/lgtk_appkit.o"
"${cc[@]}" -std=c11 -Wall -Wextra "${harden[@]}" -isystem "$prefix/include" \
  -c "$toolkit/c/macos/lgtk_appkit_lean.c" -o "$out/obj/lgtk_appkit_lean.o"
root() {
  "${cc[@]}" -w -DNDEBUG -isystem "$prefix/include" -Dmain=lgtk_appkit_client_main -c "$1" -o "$out/obj/$2.o"
}
root "$repo/.lake/build/ir/LeanPdfViewerGtkMac.c" LeanPdfGtk
root "$repo/.lake/build/ir/GuiTests/MacSmoke.c" LeanPdfGtkSmoke
# In the test program only (task 30.21).
root "$repo/.lake/build/ir/GuiTests/WindowTimes.c" WindowTimes
root "$repo/.lake/build/ir/LeanPdf/Shell/Gui/Test/Corpus.c" Corpus

# 3. Linked as SRC/NATIVE/macos/build.sh does: Lean's runtime without the libraries that nothing here uses. The
#    linker's note for each object that Lake compiled for this machine's own macOS is only counted.
: > "$out/link.log"
link() {
  local bin="$1" name="$2" log="$out/obj/$2.log" newer="than being linked" n
  shift 2
  if ! "${cc[@]}" "$out/obj/$name.o" "$@" "$out/obj/lgtk_appkit_lean.o" "$out/obj/lgtk_appkit.o" "$lib" "${leanlibs[@]}" \
    -lobjc -framework AppKit -framework QuartzCore -framework CoreGraphics \
    -framework Foundation -framework CoreFoundation -framework IOSurface \
    -Wl,-dead_strip -o "$bin.new" 2>"$log"; then
    cat "$log" >> "$out/link.log"
    grep -v -F "$newer" "$log" >&2 || true
    echo "SRC/NATIVE/macos/gtk/build.sh: linking $name failed" >&2
    exit 1
  fi
  cat "$log" >> "$out/link.log"
  grep -v -F "$newer" "$log" >&2 || true
  n="$(grep -c -F "$newer" "$log" || true)"
  echo "linked $name ($n objects built for a newer macOS than $min, see link.log)"
  # A new file in the place of the old one: macOS keeps the signature of a file that ran.
  mv -f "$bin.new" "$bin"
}
place() { cp "$1" "$2.new"; mv -f "$2.new" "$2"; }

app="$out/LeanPdfGtk.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
link "$app/Contents/MacOS/LeanPdfGtk" LeanPdfGtk
link "$out/test/LeanPdfGtkSmoke" LeanPdfGtkSmoke "$out/obj/WindowTimes.o" "$out/obj/Corpus.o"
place "$worker" "$out/test/worker"

# 4. The test program's words are in the test program and not in the shipped one. Files, not pipes: `grep -q`
#    would cut a pipe short.
strings -a "$app/Contents/MacOS/LeanPdfGtk" > "$out/obj/shipped.txt"
strings -a "$out/test/LeanPdfGtkSmoke" > "$out/obj/test.txt"
grep -F -q "smoke: passed" "$out/obj/test.txt" ||
  { echo "SRC/NATIVE/macos/gtk/build.sh: the scan does not see the test code in the test program" >&2; exit 1; }
if grep -F -q "smoke: passed" "$out/obj/shipped.txt"; then
  echo "SRC/NATIVE/macos/gtk/build.sh: test code in the shipped program" >&2
  exit 1
fi

# 5. The bundle: icon, version and signature as in SRC/NATIVE/macos/build.sh.
iconset="$out/LeanPdfGtk.iconset"
mkdir -p "$iconset"
brand="$repo/SRC/DOC/branding"
for size in 16 32 128 256 512; do cp "$brand/icon-$size.png" "$iconset/icon_${size}x${size}.png"; done
cp "$brand/icon-32.png" "$iconset/icon_16x16@2x.png"
cp "$brand/icon-64.png" "$iconset/icon_32x32@2x.png"
cp "$brand/icon-256.png" "$iconset/icon_128x128@2x.png"
cp "$brand/icon-512.png" "$iconset/icon_256x256@2x.png"
iconutil -c icns "$iconset" -o "$app/Contents/Resources/LeanPdfGtk.icns"
version=$(sed -n 's/^def appVersion : String := "\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)\(-[^"]*\)\{0,1\}"$/\1/p' \
  "$repo/SRC/LEAN/CODE/LeanPdf/Shell/App/Menu/Commands.lean")
[ -n "$version" ] || { echo "SRC/NATIVE/macos/gtk/build.sh: no MAJOR.MINOR.PATCH appVersion" >&2; exit 1; }
cp "$here/Info.plist" "$app/Contents/Info.plist"
plutil -replace CFBundleShortVersionString -string "$version" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$version" "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist" >/dev/null
printf 'APPL????' > "$app/Contents/PkgInfo"
place "$worker" "$app/Contents/Helpers/worker"
codesign --force --sign - "$app/Contents/Helpers/worker"
codesign --force --sign - "$app"
echo "built $app and $out/test/LeanPdfGtkSmoke"
