#!/usr/bin/env bash
# Builds and runs the selection/search C API test (task 11.3a4): SRC/NATIVE/macos/tests/select_test.c
# against SRC/NATIVE/macos/leanpdf_select.c, SRC/NATIVE/macos/leanpdf_core.c and libleanpdfffi.a, over the real
# confined worker on SRC/TEST/golden/text/latin.pdf.
#   SRC/NATIVE/macos/tests/run_select.sh        (run from anywhere; macOS only; no GUI)
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
mac="$(dirname "$here")"
repo="$(cd "$mac/../../.." && pwd)"   # SRC/NATIVE/macos -> the repository root
out="$mac/build/select-test"
mkdir -p "$out"

if [ "$(uname)" != Darwin ]; then
  echo "run_select.sh: macOS only" >&2
  exit 1
fi

# `lake build macosFfi` does not build the worker executable: build it explicitly.
(cd "$repo" && lake build macosFfi worker)
ffi="$repo/.lake/build/lib/libleanpdfffi.a"
prefix="$(cd "$repo" && lean --print-prefix)"

# shellcheck source=cflags.sh
. "$here/cflags.sh"   # harden (task 29.3)
cflags=(-O2 -Wall -Wextra -Werror "${harden[@]}" -I "$prefix/include" -I "$mac")
clang "${cflags[@]}" -c "$mac/leanpdf_core.c" -o "$out/leanpdf_core.o"
clang "${cflags[@]}" -c "$mac/leanpdf_select.c" -o "$out/leanpdf_select.o"
clang "${cflags[@]}" -c "$here/select_test.c" -o "$out/select_test.o"
clang -o "$out/select_test" "$out/select_test.o" "$out/leanpdf_select.o" "$out/leanpdf_core.o" "$ffi" \
  -L "$prefix/lib/lean" -L "$prefix/lib" \
  -lleancpp -lInit -lStd -lleanrt -lcadical -lc++ -lgmp -luv \
  -Wl,-dead_strip
"$out/select_test" "$repo/.lake/build/bin/worker" "$repo/SRC/TEST/golden"
