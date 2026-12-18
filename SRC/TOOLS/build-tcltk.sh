#!/usr/bin/env bash
# Build the same Tcl/Tk as the Linux release into a user-owned prefix (issue #15).
set -euo pipefail
die() { echo "build-tcltk: $*" >&2; exit 1; }
[[ $# == 1 && -n $1 ]] || die "usage: $0 PREFIX"

for tool in cc make pkg-config python3 curl sha256sum tar gzip; do
    command -v "$tool" >/dev/null || die "missing $tool. Install build-essential pkg-config python3 curl coreutils tar gzip (Arch: gcc make pkgconf python curl coreutils tar gzip)."
done
python3 -I -c 'import tomllib' 2>/dev/null || die "Python 3.11 or newer is required."
pkg-config --exists x11 xft zlib || die "install libx11-dev libxft-dev zlib1g-dev (Arch: libx11 libxft zlib)."

root=$(cd "$(dirname "$0")/../.." && pwd -P)
mkdir -p -- "$1"
prefix=$(cd -- "$1" && pwd -P)
[[ ! $prefix =~ [[:space:]:] ]] || die "use a prefix without whitespace or colons"
work=$(mktemp -d /tmp/leanpdf-tcltk.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT

python3 -I - "$root/veriapps-build.toml" > "$work/sources" <<'PY'
import sys, tomllib
with open(sys.argv[1], "rb") as f:
    sources = tomllib.load(f)["source"]
for name in ("tcl", "tk"):
    entry, = (s for s in sources if s["name"] == name)
    print(name, entry["version"], entry["file"], entry["sha256"])
PY

# Verify both before unpacking or executing anything.
while read -r name version file sha; do
    curl -fsSL --retry 3 -o "$work/$name.tar.gz" \
        "https://downloads.sourceforge.net/project/tcl/Tcl/$version/$file"
    echo "$sha  $work/$name.tar.gz" | sha256sum -c -
done < "$work/sources"
for name in tcl tk; do
    mkdir "$work/$name"
    tar -xzf "$work/$name.tar.gz" -C "$work/$name" --strip-components=1
done

rm -rf "$work"/tcl/pkgs/*
build() (
    cd "$work/$1/unix"
    shift
    ./configure --prefix="$prefix" --disable-zipfs "$@"
    make -j"${JOBS:-4}"
    make install
)
build tcl --without-system-libtommath
build tk --with-tcl="$prefix/lib" --enable-xft
printf 'export PKG_CONFIG_PATH=%q${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}\n' "$prefix/lib/pkgconfig"
