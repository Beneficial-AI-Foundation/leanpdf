#!/usr/bin/env bash
# Builds, checks and packs the macOS preview bundle with the lean-gtk viewer, LeanPDF-gtk-macos-arm64.zip (task 30.22;
# SRC/DOC/release.md). It stands beside the release archive of build-release.sh and shares nothing with it.
#
#   SOURCE_DATE_EPOCH=$(git log -1 --format=%ct) SRC/TOOLS/packaging/macos/build-gtk.sh [--no-build] OUT_DIR
#
# The zip holds LeanPdfGtk.app exactly as SRC/NATIVE/macos/gtk/build.sh makes and signs it (ad hoc), with the README
# and the licences beside it. build-release.sh puts its licences inside the app and signs again, because VeriLib
# signs one .app and nothing beside it; nobody signs this one. pack_zip.py keeps such a signature: it is in the
# programs and in Contents/_CodeSignature, not in extended attributes, which a zip of pack_zip.py does not have. The
# script unpacks the finished zip and compares.
#
# Needs what SRC/NATIVE/macos/gtk/build.sh needs, and python3. --no-build packs what is built. Afterwards Lake has
# the option gtk on, until `lake -R build`.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd -P)
cd "$root"
python=python3
. SRC/TOOLS/packaging/gtk-common.sh
[ "$(uname -s)/$(uname -m)" = Darwin/arm64 ] || fail "macOS on Apple silicon only"
gtk_begin LeanPDF-gtk-macos-arm64.zip "$@"
app=SRC/NATIVE/macos/gtk/build/LeanPdfGtk.app

if [ "$build" = 1 ]; then
  step "build"
  export ZERO_AR_DATE=1
  gtk_lake macosGtkApp worker-probe
fi

step "the worker's confinement"   # an unconfined worker is never packed
SRC/TOOLS/worker-confinement-test.sh --no-build

step "stage and pack"
cp -R "$app" "$stage/LeanPdfGtk.app"
gtk_texts SRC/TOOLS/packaging/macos/README-gtk.txt
"$python" -I SRC/TOOLS/packaging/pack_zip.py "$stage" "$archive"

step "check"
gtk_check
# As a user unpacks it: the signature holds, and it is still the one of build.sh.
seal() { codesign -dvvv "$1" 2>&1 | grep '^CDHash='; }
there="$work/unpacked é 100%"
mkdir "$there"
ditto -x -k "$archive" "$there"
got="$there/LeanPDF-gtk/LeanPdfGtk.app"
codesign --verify --deep --strict --verbose=2 "$got"
for f in "" /Contents/Helpers/worker; do
  [ "$(seal "$got$f")" = "$(seal "$app$f")" ] || fail "the zip changed the signature of LeanPdfGtk.app$f"
done
# The packed worker refuses an environment (exit 3) and confines itself without one.
worker=$got/Contents/Helpers/worker
rc=0; (cd / && env -i X=1 "$worker" </dev/null >/dev/null 2>&1) || rc=$?
[ "$rc" = 3 ] || fail "the packed worker with an environment: exit $rc, expected 3"
(cd / && env -i "$worker" </dev/null) || fail "the packed worker did not confine itself"
echo "unpacked: $got"
