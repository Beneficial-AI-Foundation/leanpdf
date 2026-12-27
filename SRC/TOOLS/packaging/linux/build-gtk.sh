#!/usr/bin/env bash
# Builds, checks and packs the Linux preview bundle with the lean-gtk viewer, LeanPDF-gtk-linux-<arch>.tar.gz (task
# 30.22; SRC/DOC/release.md). It stands beside the release archive of build-release.sh and shares nothing with it.
#
#   SOURCE_DATE_EPOCH=$(git log -1 --format=%ct) SRC/TOOLS/packaging/linux/build-gtk.sh [--no-build] OUT_DIR
#
# Needs the Lean toolchain, cc, python3, readelf and GNU tar; the first build fetches the packages of
# lake-manifest.json. --no-build packs what is built. Afterwards Lake has the option gtk on, until `lake -R build`.
# linux/try-gtk.sh then starts the packed viewer.
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)
cd "$root"
python=python3
. SRC/TOOLS/packaging/gtk-common.sh
[ "$(uname -s)" = Linux ] || fail "Linux only"
gtk_begin "LeanPDF-gtk-linux-$(uname -m).tar.gz" "$@"
here=SRC/TOOLS/packaging/linux
bin=.lake/build/bin

if [ "$build" = 1 ]; then
  step "build"
  gtk_lake viewer-gtk worker worker-probe
fi

step "the worker's confinement"   # an unconfined worker is never packed
SRC/TOOLS/worker-confinement-test.sh --no-build

step "stage and pack"
mkdir "$stage/bin"
install -m 755 "$bin/viewer-gtk" "$bin/worker" "$stage/bin/"
install -m 755 "$here/leanpdf-gtk" "$stage/leanpdf-gtk"
install -m 755 "$here/install-desktop-gtk.sh" "$stage/install-desktop.sh"
install -m 644 "$here/leanpdf-gtk.desktop" "$stage/leanpdf-gtk.desktop"
install -m 644 SRC/DOC/branding/icon-512.png "$stage/leanpdf-gtk.png"
gtk_texts "$here/README-gtk.txt" "$bin/viewer-gtk" "$bin/worker"
# As build-release.sh packs.
(cd "$work" && tar --sort=name --mtime="@$SOURCE_DATE_EPOCH" --owner=0 --group=0 --numeric-owner \
  --mode=a+rX,u+w,go-w --pax-option=exthdr.name=%d/PaxHeaders/%f,delete=atime,delete=ctime \
  -cf - LeanPDF-gtk) | gzip -n -9 > "$archive"

step "check"
gtk_check
