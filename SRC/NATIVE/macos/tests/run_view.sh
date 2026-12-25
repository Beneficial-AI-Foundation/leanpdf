#!/usr/bin/env bash
# Builds and runs the view/chrome C API test (task 11.3a2): SRC/NATIVE/macos/tests/view_test.c against
# SRC/NATIVE/macos/leanpdf_view.c, SRC/NATIVE/macos/leanpdf_core.c (for leanpdf_init) and libleanpdfffi.a.
#   SRC/NATIVE/macos/tests/run_view.sh        (run from anywhere; macOS only; no GUI)
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mac="$(dirname "$here")"
repo="$(cd "$mac/../../.." && pwd)"   # SRC/NATIVE/macos -> the repository root
out="$mac/build/tests"
mkdir -p "$out"

if [ "$(uname)" != Darwin ]; then
  echo "run_view.sh: macOS only" >&2
  exit 1
fi

(cd "$repo" && lake build macosFfi)
ffi="$repo/.lake/build/lib/libleanpdfffi.a"
prefix="$(cd "$repo" && lean --print-prefix)"

# shellcheck source=cflags.sh
. "$here/cflags.sh"   # harden (task 29.3)
cflags=(-O2 -Wall -Wextra -Werror "${harden[@]}" -I "$prefix/include" -I "$mac")
clang "${cflags[@]}" -c "$mac/leanpdf_core.c" -o "$out/leanpdf_core.o"
clang "${cflags[@]}" -c "$mac/leanpdf_view.c" -o "$out/leanpdf_view.o"
clang "${cflags[@]}" -c "$here/view_test.c" -o "$out/view_test.o"
clang -o "$out/view_test" "$out/view_test.o" "$out/leanpdf_view.o" "$out/leanpdf_core.o" "$ffi" \
  -L "$prefix/lib/lean" -L "$prefix/lib" \
  -lleancpp -lInit -lStd -lleanrt -lcadical -lc++ -lgmp -luv \
  -Wl,-dead_strip
"$out/view_test"
