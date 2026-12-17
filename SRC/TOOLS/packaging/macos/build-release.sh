#!/bin/bash
# Builds, self-checks and packs the macOS (Apple silicon) release of LeanPDF: the native app
# (SRC/NATIVE/macos, Swift/AppKit over the Lean core), offline and reproducible (SRC/DOC/release.md).
#
#   SRC/TOOLS/packaging/macos/build-release.sh DEPS_DIR OUT_DIR
#
# DEPS_DIR  holds the pinned source of the one Lake dependency, jpeg2000-lean-<rev>.tar.gz (the same
#           pin as the Linux release); Lake uses it through .lake/package-overrides.json, no cloning
# OUT_DIR   receives LeanPDF-macos-arm64.zip
#
# The archive holds exactly one thing, LeanPdf.app, with the licence in Contents/Resources: VeriLib
# signs it with the Developer ID and notarizes it, and its signing step takes one .app and nothing
# beside it. The bundle leaves this script signed ad hoc.
# Environment: LEAN_TOOLCHAIN (default: elan's copy of the pinned toolchain), SOURCE_DATE_EPOCH.
set -euo pipefail
fail() { echo "build-release.sh: $*" >&2; exit 1; }
[ $# -eq 2 ] || { echo "usage: $0 DEPS_DIR OUT_DIR" >&2; exit 2; }
[ "$(uname -s)/$(uname -m)" = Darwin/arm64 ] || fail "macOS on Apple silicon required"
root=$(cd "$(dirname "$0")/../../../.." && pwd -P)
deps=$(cd "$1" && pwd -P)
mkdir -p "$2"; out=$(cd "$2" && pwd -P)
: "${SOURCE_DATE_EPOCH:?SOURCE_DATE_EPOCH must be set}"
export SOURCE_DATE_EPOCH

version=$(sed -e 's/.*:v//' "$root/lean-toolchain" | tr -d '[:space:]')
lean=${LEAN_TOOLCHAIN:-$HOME/.elan/toolchains/leanprover--lean4---v$version}
"$lean/bin/lean" --version | grep -q "version $version," || fail "$lean is not Lean $version"

# A fixed environment: nothing from the user, the locale or Homebrew leaks in.
# macOS 15.0 is the app's LSMinimumSystemVersion and what Lean's libgmp.a / libuv.a are built for.
export TZ=UTC LC_ALL=C LANG=C PYTHONDONTWRITEBYTECODE=1 ZERO_AR_DATE=1
# The system directories come first: the Lean toolchain carries its own `clang`, which has no macOS
# SDK headers, and build.sh needs Apple's.
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:$lean/bin"
export MACOSX_DEPLOYMENT_TARGET=15.0
unset CFLAGS CPPFLAGS LDFLAGS CC CXX SDKROOT
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
cd "$root"

# 0. The Lake dependency from the pinned source, not the network (as in the Linux script).
rev=$(/usr/bin/python3 -I -c 'import json,sys; print([p["rev"] for p in json.load(open(sys.argv[1]))["packages"] if p["name"] == "jpeg2000"][0])' lake-manifest.json)
jpx="$deps/jpeg2000-lean-$rev.tar.gz"
[ -f "$jpx" ] || fail "no pinned jpeg2000-lean $rev in $deps"
mkdir -p .lake/jpeg2000
tar -xzf "$jpx" -C .lake/jpeg2000 --strip-components=1
[ -f .lake/jpeg2000/lakefile.lean ] || fail "the jpeg2000 archive has no lakefile.lean"
printf '{"version": "1.3.0",\n "packages": [{"type": "path", "name": "jpeg2000", "dir": "%s", "inherited": false, "scope": "", "configFile": "lakefile.lean", "manifestFile": "lake-manifest.json"}]}\n' \
  "$root/.lake/jpeg2000" > .lake/package-overrides.json

# 1. Build: the default targets (library, proofs, inspect, worker, worker-probe), the tests, the app.
lake build
lake build tests
SRC/NATIVE/macos/build.sh

# 2. Self-checks: every Lean suite (LEANPDF_TIME_SCALE=3 as in the Linux release), proof hygiene,
#    the C API suites the Swift app calls through, and the capability scan of the shipped bundle.
LEANPDF_TIME_SCALE=3 lake exe tests
SRC/TOOLS/check-hygiene.sh
SRC/NATIVE/macos/tests/run_all.sh --no-build
/usr/bin/python3 -I SRC/TOOLS/capability-scan.py --require worker --require app

# 3. Stage: the shipped bundle plus the licence, signed ad hoc again because its contents changed.
#    The hardened runtime is on in both executables, as Apple requires for notarization: the checks
#    below then test the app under it, and the Developer ID signature keeps the flag.
app="$work/LeanPdf.app"
cp -R SRC/NATIVE/macos/build/LeanPdf.app "$app"
cp LICENSE "$app/Contents/Resources/LICENSE"
codesign --force --options runtime --sign - "$app/Contents/Helpers/worker"
codesign --force --options runtime --sign - "$app"
codesign --verify --deep --strict "$app"
for m in "$app/Contents/MacOS/LeanPdf" "$app/Contents/Helpers/worker"; do
  otool -l "$m" | grep -A3 LC_BUILD_VERSION | grep -q 'minos 15.0' || fail "$m does not target macOS 15.0"
  if otool -L "$m" | tail -n +2 | grep -v -E '^[[:space:]]+(/usr/lib/|/System/Library/)'; then
    fail "$m links a library that is not part of macOS"
  fi
done

# 4. The packed worker still confines itself under the hardened runtime: it refuses a non-empty
#    environment (exit 3), serves nothing and exits 0 when started as the app starts it, and the
#    probe, signed the same way, is denied files, network and processes.
worker="$app/Contents/Helpers/worker"
rc=0; (cd / && env -i X=1 "$worker" </dev/null >/dev/null 2>&1) || rc=$?
[ "$rc" = 3 ] || fail "the packed worker with a non-empty environment: exit $rc, expected 3"
(cd / && env -i "$worker" </dev/null) || fail "the packed worker did not confine itself"
cp .lake/build/bin/worker-probe "$work/worker-probe"
codesign --force --options runtime --sign - "$work/worker-probe"
LEANPDF_PROBE_TOKEN="probe-$$" "$work/worker-probe" --parent "$root/SRC/TEST/golden/text/latin.pdf" \
  || fail "the confinement probes failed under the hardened runtime"

# 5. Pack deterministically.
/usr/bin/python3 -I SRC/TOOLS/packaging/pack_zip.py "$app" "$out/LeanPDF-macos-arm64.zip"
shasum -a 256 "$out/LeanPDF-macos-arm64.zip"
