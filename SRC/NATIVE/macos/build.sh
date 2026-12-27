#!/usr/bin/env bash
# Builds the native macOS shell (task 11.3b; SRC/DOC/macos-design.md §3 decision 6, no Xcode
# project):
#   SRC/NATIVE/macos/build/leanpdf-mac       the app binary (unbundled; with SRC/NATIVE/macos/build/worker beside it)
#   SRC/NATIVE/macos/build/LeanPdf.app       the bundle: Contents/MacOS/LeanPdf, Contents/Helpers/worker,
#                                 Contents/Resources/LeanPdf.icns, Info.plist; ad-hoc signed
#   SRC/NATIVE/macos/build/test/             the test build (task 18.7, #44): the same layout (leanpdf-mac,
#                                 worker, LeanPdf.app), compiled from every App/*.swift with
#                                 -D LEANPDF_TEST_MODES, so it also carries the headless self-test
#                                 (SelfTest*.swift, SRC/NATIVE/macos/selftest.sh) and the scripted session
#                                 (SmokeSession.swift, SRC/TOOLS/macos-smoke.sh, macos-corpus.sh).
#                                 Never shipped. The shipped binary and bundle above carry
#                                 neither: their sources leave those files out, and step 3b fails
#                                 the build if a test-mode name is found in them
#   SRC/NATIVE/macos/build/core_test         the C API v2 test program (SRC/NATIVE/macos/tests/run.sh runs it)
#   SRC/NATIVE/macos/build.sh                (run from anywhere; uses the repository's Lake project;
#                                 `lake build macosApp` runs it too)
# Needs: the Lean toolchain (elan), the Xcode command line tools (clang, swiftc, iconutil,
# codesign; macOS SDK). No other dependency. Never launches the app.
#
# Swift sees the C API through SRC/NATIVE/macos/module.modulemap (module LeanPdfC: the four headers).
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../../.." && pwd)"   # SRC/NATIVE/macos -> the repository root
out="$here/build"
mkdir -p "$out"
# shellcheck source=tests/cflags.sh
. "$here/tests/cflags.sh"   # harden (task 29.3)

if [ "$(uname)" != Darwin ]; then
  echo "SRC/NATIVE/macos/build.sh: macOS only" >&2
  exit 1
fi

# 1. The Lean side: LeanPdf.Shell.Ffi and its import closure as one static library, and the
#    confined document worker (not built by macosFfi). `lake build macosApp` (lakefile.lean)
#    builds both itself and then runs this script with LEANPDF_MACOS_LAKE_DONE=1, so that no
#    `lake build` runs inside a running one.
if [ "${LEANPDF_MACOS_LAKE_DONE:-0}" != 1 ]; then
  (cd "$repo" && lake build macosFfi worker)
fi
ffi="$repo/.lake/build/lib/libleanpdfffi.a"
worker="$repo/.lake/build/bin/worker"
prefix="$(cd "$repo" && lean --print-prefix)"
leanlibs=(-L "$prefix/lib/lean" -L "$prefix/lib"
  -lleancpp -lInit -lStd -lleanrt -lcadical -lc++ -lgmp -luv)

# 2. The C API shims with the system clang (it has the macOS SDK), at the app's deployment
#    target: macOS 15 (task 11.6a, the human's decision; the Lean toolchain's libgmp.a and
#    libuv.a are built for 15.0, so nothing older can be promised).
min=15.0
cflags=(-O2 -Wall -Wextra "${harden[@]}" -I "$prefix/include" -I "$here")
for m in core view marks select; do
  clang "${cflags[@]}" -mmacosx-version-min="$min" -c "$here/leanpdf_$m.c" -o "$out/leanpdf_$m.o"
done

# 3. The Swift app (Swift 6 language mode, strict concurrency), linked by swiftc against the
#    shims, the Lean library and Lean's runtime: Lake's executable link line minus the
#    libraries the core's closure does not use (Lean, Lake, LeanExport, ssl).
#    Objects marked for a newer macOS than $min make the linker warn once per object: since
#    the minimum is 15.0 the toolchain's libgmp.a / libuv.a (15.0) no longer do; the C that
#    Lake compiles for libleanpdfffi.a carries the build machine's macOS (Lake passes no
#    deployment target). Those warnings are counted, not repeated (the full text stays in
#    build/swift-link.log); any other diagnostic is shown.
# 3a. Two builds from one source tree (task 18.7, the Tk precedent `viewer` / `viewer-test`):
#     the shipped app leaves out the test-only sources (SelfTest*.swift, SmokeSession.swift) and
#     its main.swift has no test-mode branch (`#if LEANPDF_TEST_MODES`); the test build compiles
#     every source with that flag. Same flags otherwise, so the self-test and the smoke run the
#     shipped app's code.
app_src=(); test_only=()
for f in "$here"/App/*.swift; do
  case "$(basename "$f")" in
    SelfTest*.swift|SmokeSession.swift) test_only+=("$f") ;;
    *) app_src+=("$f") ;;
  esac
done
if [ "${#test_only[@]}" = 0 ]; then
  echo "SRC/NATIVE/macos/build.sh: no test-only sources found (SelfTest*.swift, SmokeSession.swift)" >&2
  exit 1
fi
mkdir -p "$out/test"

# swift_link BINARY LOG SWIFTC-ARGS...: one swiftc compile + link of the app (see 3. above).
swift_link() {
  local bin="$1" log="$2"
  shift 2
  if ! swiftc -swift-version 6 -O -target "$(uname -m)-apple-macos$min" -module-name LeanPdfApp \
    -I "$here" "$@" \
    "$out/leanpdf_core.o" "$out/leanpdf_view.o" "$out/leanpdf_marks.o" "$out/leanpdf_select.o" \
    "$ffi" "${leanlibs[@]}" \
    -framework AppKit -framework CoreGraphics -framework UniformTypeIdentifiers \
    -Xlinker -dead_strip \
    -o "$bin" 2>"$log"; then
    cat "$log" >&2
    exit 1
  fi
  local newer="than being linked ($min)" n
  grep -v -F "$newer" "$log" >&2 || true
  n="$(grep -c -F "$newer" "$log" || true)"
  if [ "$n" != 0 ]; then
    echo "SRC/NATIVE/macos/build.sh: note: $n linked objects are built for a newer macOS than $min (Lake's C objects carry the build machine's version; see $log)" >&2
  fi
}
swift_link "$out/leanpdf-mac" "$out/swift-link.log" "${app_src[@]}"
cp "$worker" "$out/worker"
swift_link "$out/test/leanpdf-mac" "$out/test/swift-link.log" -D LEANPDF_TEST_MODES \
  "${app_src[@]}" "${test_only[@]}"
cp "$worker" "$out/test/worker"

# 3b. The shipped binary carries no test mode: none of the test-only types (their names are in
#     the symbol table and the Swift type metadata) and none of the test modes' environment
#     variable names (string literals). The test binary must show them, so a scan that sees
#     nothing (e.g. stripped names) fails instead of passing vacuously.
test_names='LEANPDF_MACOS_SELFTEST|LEANPDF_MACOS_SESSION|LEANPDF_SESSION_IN|SmokeSession|SelfTest|ScriptedDialogs'
# names_scan BINARY OUT: the binary's symbols and printable strings into OUT (a file, no pipe:
# `grep -q` on a pipe could cut it short under pipefail).
names_scan() {
  { nm "$1" 2>/dev/null || true; strings -a "$1"; } > "$2"
}
check_shipped() {
  names_scan "$1" "$out/names-scan.txt"
  if grep -E -q "$test_names" "$out/names-scan.txt"; then
    echo "SRC/NATIVE/macos/build.sh: the shipped binary $1 carries test-mode names:" >&2
    grep -E "$test_names" "$out/names-scan.txt" | sort -u | head -n 20 >&2
    exit 1
  fi
}
check_shipped "$out/leanpdf-mac"
names_scan "$out/test/leanpdf-mac" "$out/test/names-scan.txt"
for n in LEANPDF_MACOS_SELFTEST LEANPDF_MACOS_SESSION SelfTest SmokeSession; do
  if ! grep -F -q "$n" "$out/test/names-scan.txt"; then
    echo "SRC/NATIVE/macos/build.sh: the scan finds no '$n' in the test binary $out/test/leanpdf-mac: it cannot vouch for the shipped one" >&2
    exit 1
  fi
done

# 3b'. Opening an address in the browser (task 28.19): the app's sources have one call that opens
#      anything through macOS, in LinkController.swift (WebOpener.open, after the user's answer), and
#      the test build is compiled without it, so no test can open a real address.
# opener_uses: of `FILE:LINE:TEXT` lines on stdin, those outside whole-line comments that use
# NSWorkspace or Launch Services, except two uses that open nothing.
opener_uses() {
  grep -E 'NSWorkspace|LSOpen' | grep -v -E '^[^:]*:[0-9]+: *//' \
    | sed -e 's/NSWorkspace\.shared\.accessibilityDisplayShouldReduceMotion//' \
          -e 's/NSWorkspace\.OpenConfiguration()//' \
    | grep -E 'NSWorkspace|LSOpen' || true
}
# one_opener: whether stdin has exactly the one allowed use.
one_opener() {
  local uses
  uses="$(opener_uses)"
  [ "$(printf '%s\n' "$uses" | grep -c .)" = 1 ] || return 1
  [[ "$uses" =~ ^LinkController\.swift:[0-9]+:\ *NSWorkspace\.shared\.open\( ]]
}
sources="$(cd "$here/App" && grep -n '' *.swift)"
if ! printf '%s\n' "$sources" | one_opener; then
  echo "SRC/NATIVE/macos/build.sh: the app may open something through macOS in one place only, WebOpener.open in LinkController.swift; found:" >&2
  printf '%s\n' "$sources" | opener_uses >&2
  exit 1
fi
# The check must see a planted second use.
for planted in 'X.swift:1:    NSWorkspace.shared.open(url)' 'X.swift:1:let w = NSWorkspace.shared' \
               'X.swift:1:LSOpenCFURLRef(url, nil)'; do
  if printf '%s\n%s\n' "$sources" "$planted" | one_opener; then
    echo "SRC/NATIVE/macos/build.sh: the check of the one opening call misses: $planted" >&2
    exit 1
  fi
done
# The call's selector: in the shipped binary (else this check sees nothing), not in the test binary.
open_selector='openURL:configuration:completionHandler:'
if ! grep -F -q "$open_selector" "$out/names-scan.txt"; then
  echo "SRC/NATIVE/macos/build.sh: no '$open_selector' in the shipped binary: this check cannot vouch for the test one" >&2
  exit 1
fi
if grep -F -q "$open_selector" "$out/test/names-scan.txt"; then
  echo "SRC/NATIVE/macos/build.sh: the test binary can open an address ('$open_selector')" >&2
  exit 1
fi

# 3c. The C API v2 test program (task 11.3a1; run it with SRC/NATIVE/macos/tests/run.sh): plain C over
#     the same library, no AppKit (built as before 11.3b: no deployment target).
clang -O2 -Wall -Wextra "${harden[@]}" -I "$prefix/include" -c "$here/leanpdf_core.c" -o "$out/core_test_core.o"
clang -O2 -Wall -Wextra "${harden[@]}" -I "$prefix/include" -c "$here/tests/core_test.c" -o "$out/core_test.o"
clang -o "$out/core_test" "$out/core_test.o" "$out/core_test_core.o" "$ffi" "${leanlibs[@]}" \
  -Wl,-dead_strip

# 4. The bundles (for Finder/Dock; never opened by scripts): LeanPdf.app from the shipped
#    binary, test/LeanPdf.app (same Info.plist, icon, worker and signing) from the test binary.
# 4a. The icon from SRC/DOC/branding (iconutil wants icon_WxH[@2x].png; 1024 px is absent, so the
#     512@2x slot is left out).
iconset="$out/LeanPdf.iconset"
rm -rf "$iconset"
mkdir -p "$iconset"
brand="$repo/SRC/DOC/branding"
cp "$brand/icon-16.png" "$iconset/icon_16x16.png"
cp "$brand/icon-32.png" "$iconset/icon_16x16@2x.png"
cp "$brand/icon-32.png" "$iconset/icon_32x32.png"
cp "$brand/icon-64.png" "$iconset/icon_32x32@2x.png"
cp "$brand/icon-128.png" "$iconset/icon_128x128.png"
cp "$brand/icon-256.png" "$iconset/icon_128x128@2x.png"
cp "$brand/icon-256.png" "$iconset/icon_256x256.png"
cp "$brand/icon-512.png" "$iconset/icon_256x256@2x.png"
cp "$brand/icon-512.png" "$iconset/icon_512x512.png"
iconutil -c icns "$iconset" -o "$out/LeanPdf.icns"

# 4b. make_bundle BINARY BUNDLE: the bundle around BINARY, signed ad hoc (distribution signing
#     and notarisation are deferred, design §3.5): the helper first, then the bundle. The
#     bundle's version keys come from Menu/Commands.lean's appVersion, the one place the version is
#     written (the About panel shows all of it): CFBundleShortVersionString and CFBundleVersion
#     take its MAJOR.MINOR.PATCH, Apple's format, so a suffix such as -poc.6 is left out there.
app_version=$(sed -n 's/^def appVersion : String := "\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)\(-[^"]*\)\{0,1\}"$/\1/p' \
  "$repo/SRC/LEAN/CODE/LeanPdf/Shell/App/Menu/Commands.lean")
[ -n "$app_version" ] || { echo "build.sh: no MAJOR.MINOR.PATCH appVersion in Menu/Commands.lean" >&2; exit 1; }
make_bundle() {
  local bin="$1" app="$2"
  rm -rf "$app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
  cp "$bin" "$app/Contents/MacOS/LeanPdf"
  cp "$worker" "$app/Contents/Helpers/worker"
  cp "$here/Info.plist" "$app/Contents/Info.plist"
  plutil -replace CFBundleShortVersionString -string "$app_version" "$app/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "$app_version" "$app/Contents/Info.plist"
  printf 'APPL????' > "$app/Contents/PkgInfo"
  cp "$out/LeanPdf.icns" "$app/Contents/Resources/LeanPdf.icns"
  codesign --force --sign - "$app/Contents/Helpers/worker"
  codesign --force --sign - "$app"
  plutil -lint "$app/Contents/Info.plist" >/dev/null
}
app="$out/LeanPdf.app"
make_bundle "$out/leanpdf-mac" "$app"
make_bundle "$out/test/leanpdf-mac" "$out/test/LeanPdf.app"
check_shipped "$app/Contents/MacOS/LeanPdf"

echo "built $out/leanpdf-mac, $app and $out/core_test (shipped: no test mode, checked); the test build in $out/test"
