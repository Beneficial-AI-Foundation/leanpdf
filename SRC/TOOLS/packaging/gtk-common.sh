# Shared by linux/build-gtk.sh, macos/build-gtk.sh and windows/build-gtk.sh (task 30.22), which source it with
# `root` (the repository) and `python` set, from the repository's root. Nothing is ever deleted: work is done in
# a folder of `mktemp -d`, which stays, and an archive that is already there stops the script.
# shellcheck shell=bash

# The only place that switches lean-gtk on. When the option is gone (task 30.27): lake build "$@"
gtk_lake() { lake -R -Kgtk=true build "$@"; }

fail() { echo "build-gtk.sh: $*" >&2; exit 1; }
step() { echo "==> $*"; }

# gtk_begin ARCHIVE_NAME ARGS...: reads [--no-build] OUT_DIR; sets build, archive, work and stage.
gtk_begin() {
  local name=$1 out
  shift
  build=1
  if [ "${1:-}" = --no-build ]; then build=0; shift; fi
  [ $# -eq 1 ] || { echo "usage: build-gtk.sh [--no-build] OUT_DIR" >&2; exit 2; }
  : "${SOURCE_DATE_EPOCH:?SOURCE_DATE_EPOCH must be set}"
  export SOURCE_DATE_EPOCH
  mkdir -p "$1"
  out=$(cd "$1" && pwd)
  archive=$out/$name
  [ ! -e "$archive" ] || fail "$archive is already there"
  umask 022
  work=$(mktemp -d "${TMPDIR:-/tmp}/leanpdf-gtk.XXXXXX")
  stage=$work/LeanPDF-gtk
  mkdir "$stage"
  echo "work folder (stays): $work"
}

# gtk_texts README_TEMPLATE [PROGRAM...]: README, our licence and the others.
gtk_texts() {
  local template=$1
  shift
  "$python" -I SRC/TOOLS/packaging/gtk_bundle.py readme "$template" "$stage/README.txt" "$@"
  cp LICENSE "$stage/LICENSE"
  "$python" -I SRC/TOOLS/packaging/gtk_bundle.py licences --lean "$(lean --print-prefix)" "$stage/licences"
}

# gtk_check: the finished archive, and its checksum beside it.
gtk_check() {
  "$python" -I SRC/TOOLS/packaging/gtk_bundle.py check "$archive"
  (cd "$(dirname "$archive")" && if command -v sha256sum >/dev/null; then sha256sum "$(basename "$archive")"
    else shasum -a 256 "$(basename "$archive")"; fi) | tee "$archive.sha256"
}
