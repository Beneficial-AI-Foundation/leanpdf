#!/usr/bin/env bash
# Builds and runs the C API v2 test (task 11.3a1): macos/tests/core_test.c over the real
# confined worker, on the goldens under Tests/golden/. Headless (no window, no AppKit).
#   macos/tests/run.sh
# With SAFEPDF_MACOS_PREBUILT=1 (run_all.sh --no-build; CI, right after its own
# macos/build.sh step) it uses the existing macos/build/core_test instead of running
# macos/build.sh again, and fails if it is missing.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
macos="$(dirname "$here")"
repo="$(dirname "$macos")"

if [ "$(uname)" != Darwin ]; then
  echo "macos/tests/run.sh: macOS only" >&2
  exit 1
fi

if [ "${SAFEPDF_MACOS_PREBUILT:-0}" = 1 ]; then
  if [ ! -x "$macos/build/core_test" ]; then
    echo "macos/tests/run.sh: SAFEPDF_MACOS_PREBUILT=1 but macos/build/core_test is missing (run macos/build.sh)" >&2
    exit 1
  fi
else
  "$macos/build.sh"
fi
# `lake build macosFfi` does not build the worker executable: build it explicitly.
(cd "$repo" && lake build worker)
"$macos/build/core_test" "$repo/.lake/build/bin/worker" "$repo/Tests/golden"
