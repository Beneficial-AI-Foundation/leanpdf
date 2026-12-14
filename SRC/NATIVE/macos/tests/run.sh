#!/usr/bin/env bash
# Builds and runs the C API v2 test (task 11.3a1): SRC/NATIVE/macos/tests/core_test.c over the real
# confined worker, on the goldens under SRC/TEST/golden/. Headless (no window, no AppKit).
#   SRC/NATIVE/macos/tests/run.sh
# With SAFEPDF_MACOS_PREBUILT=1 (run_all.sh --no-build; CI, right after its own
# SRC/NATIVE/macos/build.sh step) it uses the existing SRC/NATIVE/macos/build/core_test instead of running
# SRC/NATIVE/macos/build.sh again, and fails if it is missing.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
macos="$(dirname "$here")"
repo="$(cd "$macos/../../.." && pwd)"   # SRC/NATIVE/macos -> the repository root

if [ "$(uname)" != Darwin ]; then
  echo "SRC/NATIVE/macos/tests/run.sh: macOS only" >&2
  exit 1
fi

if [ "${SAFEPDF_MACOS_PREBUILT:-0}" = 1 ]; then
  if [ ! -x "$macos/build/core_test" ]; then
    echo "SRC/NATIVE/macos/tests/run.sh: SAFEPDF_MACOS_PREBUILT=1 but SRC/NATIVE/macos/build/core_test is missing (run SRC/NATIVE/macos/build.sh)" >&2
    exit 1
  fi
else
  "$macos/build.sh"
fi
# `lake build macosFfi` does not build the worker executable: build it explicitly.
(cd "$repo" && lake build worker)
"$macos/build/core_test" "$repo/.lake/build/bin/worker" "$repo/SRC/TEST/golden"
