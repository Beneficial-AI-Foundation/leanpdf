#!/usr/bin/env bash
# Builds and runs the C test of the marks/save/XFDF API (task 11.3a3, SRC/NATIVE/macos/leanpdf_marks.h):
#   SRC/NATIVE/macos/tests/run_marks.sh        (run from anywhere; uses the repository's Lake project)
# Needs the Lean toolchain (elan) and the system clang. Never launches a GUI. The saved file is
# opened with the project's inspector; when `qpdf` is
# installed, the saved file is also checked with `qpdf --check` (skipped otherwise).
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
macos="$(dirname "$here")"
repo="$(cd "$macos/../../.." && pwd)"   # SRC/NATIVE/macos -> the repository root
out="$macos/build/marks-test"
mkdir -p "$out"

(cd "$repo" && lake build macosFfi worker)
ffi="$repo/.lake/build/lib/libleanpdfffi.a"
prefix="$(cd "$repo" && lean --print-prefix)"

# shellcheck source=cflags.sh
. "$here/cflags.sh"   # harden (task 29.3)
cflags=(-O2 -Wall -Wextra "${harden[@]}" -I "$prefix/include")
clang "${cflags[@]}" -c "$macos/leanpdf_core.c" -o "$out/leanpdf_core.o"
clang "${cflags[@]}" -c "$macos/leanpdf_marks.c" -o "$out/leanpdf_marks.o"
clang "${cflags[@]}" -c "$here/marks_test.c" -o "$out/marks_test.o"
# Link line of SRC/NATIVE/macos/build.sh, without AppKit.
clang -o "$out/marks_test" "$out/marks_test.o" "$out/leanpdf_marks.o" "$out/leanpdf_core.o" "$ffi" \
  -L "$prefix/lib/lean" -L "$prefix/lib" \
  -lleancpp -lInit -lStd -lleanrt -lcadical -lc++ -lgmp -luv \
  -Wl,-dead_strip

golden="$repo/SRC/TEST/golden/text"
"$out/marks_test" "$golden/latin.pdf" "$golden/enc-aes-128.pdf" "$golden/enc-rc4-128.pdf" "$out" \
  "$repo/.lake/build/bin/worker"

# The saved file opens in the project's own inspector (strict and lenient paths, exit 0).
(cd "$repo" && lake build inspect >/dev/null)
"$repo/.lake/build/bin/inspect" "$out/saved.pdf" >"$out/saved.inspect.txt"
echo "run_marks.sh: inspect saved.pdf: ok ($(head -n 1 "$out/saved.inspect.txt"))"

if command -v qpdf >/dev/null 2>&1; then
  qpdf --check "$out/saved.pdf"
else
  echo "run_marks.sh: qpdf not installed; skipping qpdf --check"
fi
echo "run_marks.sh: ok"
