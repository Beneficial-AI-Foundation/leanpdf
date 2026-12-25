#!/usr/bin/env bash
# Fuzz campaigns (Plan.md §6 Phase 0; tasks 0.6, 13.6, 13.7, 29.4b, 29.7a, 29.8b, 29.16, 29.22): build the
# `fuzz` executable and run a deterministic campaign over every registered target (table in
# SRC/LEAN/TEST/Tests/Fuzz/Main.lean): `parser` (parse, parseObjectAt, parseIndirectAt, lexAll, runBytes),
# `content` (interpreter and runner on generated operator streams), `filters` (stream decoders),
# `fonts` (TrueType, CFF, Type 1, CMap), `images` (a page with one JPEG, fax, JPEG 2000 or JBIG2
# image, whole and in tiles, and its decoder alone), `repair`, `worker` (the worker protocol's decoders),
# `writer` (random marks written into the seed PDFs and saved, read back) and `xfdf` (XFDF import,
# export and import again).
#
# Usage: SRC/TOOLS/fuzz.sh [smoke|long] [--jobs N] [--logs DIR] [fuzzer arguments...]
#   smoke  (default) short inputs (max 4096 bytes, seed files whole): 2,000 iterations per
#          target, 1,000 for `images`, 500 for `content` and `writer` (the slow ones): the CI smoke step.
#   long   tasks 13.6/13.7: the repetition mutator and each target's long inputs (a unit
#          repeated or a structure grown 10^3 .. 9*10^6 times, inputs up to 4 MiB), every call
#          held to its linear budget, bounded run time per target: 240 s for `parser`
#          (`FUZZ_LONG_SECONDS` overrides) and 45 s for each other target
#          (`FUZZ_LONG_TARGET_SECONDS`), after which no new iteration of that target starts (the
#          last one may take up to a minute). About 9 minutes in all, 4 with `--jobs 4`.
#   --jobs N    targets run side by side (default 1). Budgets are processor time, so this is safe.
#   --logs DIR  keep each target's output in DIR/fuzz-PROFILE-TARGET.log
# Each target is a process of its own: one that fails, or passes its memory ceiling, does not stop the
# others, and the memory figures are its own.
#
# A call over its budget, an abandoned call or a property violation prints `fuzz: FAIL ...` and a
# `fuzz: replay with: ...` line that repeats that one case; the lines are printed again at the end and
# the exit code is 3 (1: the fuzzer itself failed; 2: bad arguments). The seed is printed with every
# target. Extra arguments are passed to the fuzzer and override the profile's defaults (later flags
# win), e.g. `SRC/TOOLS/fuzz.sh --target fonts --iters 100000` or
# `SRC/TOOLS/fuzz.sh long --target filters --seed 7`. Each target reads its own seed directories
# (SRC/TEST/golden, SRC/TEST/adversarial, and per target SRC/TEST/fonts, SRC/TEST/fixtures-*,
# SRC/TEST/images, SRC/TEST/xfdf; the parser also SRC/TEST/corpus when present).
set -euo pipefail
cd "$(dirname "$0")/../.."
profile=smoke jobs=1 logs=""
case "${1:-}" in
  smoke|long) profile=$1; shift ;;
esac
targets=() extra=()
while [ $# -gt 0 ]; do
  case "$1" in
    --jobs) jobs="${2:?--jobs needs a number}"; shift ;;
    --logs) logs="${2:?--logs needs a directory}"; shift ;;
    --target) targets+=("${2:?--target needs a name}"); shift ;;
    *) extra+=("$1") ;;
  esac
  shift
done
case "$jobs" in ''|*[!0-9]*|0) echo "fuzz.sh: --jobs needs a number above 0" >&2; exit 2 ;; esac

lake build fuzz
fuzz=.lake/build/bin/fuzz
[ -x "$fuzz" ] || fuzz=.lake/build/bin/fuzz.exe
if [ "${#targets[@]}" = 0 ] || [ "${targets[*]}" = all ]; then
  # The names are on the usage text's last line: "...; targets: a, b, c".
  # Asking for it is a usage error to the fuzzer: exit code 2.
  names="$({ "$fuzz" --help 2>&1 || true; } | sed -n 's/.*; targets: //p' | tr -d ',\r')"
  read -r -a targets <<< "$names"
  [ "${#targets[@]}" -gt 0 ] || { echo "fuzz.sh: the fuzzer names no targets" >&2; exit 1; }
fi
case "$profile" in
  smoke) args=(--iters 2000 --iters-for content 500 --iters-for images 1000 --iters-for writer 500 --seed 20260101
               --max-len 4096) ;;
  long)  args=(--long --iters 100000 --seed 20260128 --max-len 4096
               --time-limit "${FUZZ_LONG_TARGET_SECONDS:-45}"
               --time-limit-for parser "${FUZZ_LONG_SECONDS:-240}") ;;
esac

dir="$logs"
if [ -z "$dir" ]; then
  dir="$(mktemp -d "${TMPDIR:-/tmp}/leanpdf-fuzz.XXXXXX")"
  trap 'rm -rf "$dir"' EXIT
fi
mkdir -p "$dir"
# One target: its output goes to its log and then, whole, to stdout; its exit code to a file.
export FUZZ_BIN="$fuzz" FUZZ_DIR="$dir" FUZZ_PROFILE="$profile"
t0=$SECONDS
printf '%s\n' "${targets[@]}" | xargs -P "$jobs" -I '{}' bash -c '
  t="$1"; shift
  log="$FUZZ_DIR/fuzz-$FUZZ_PROFILE-$t.log"
  code=0
  "$FUZZ_BIN" "$@" --target "$t" > "$log" 2>&1 || code=$?
  echo "$code" > "$log.exit"
  cat "$log"' fuzz-target '{}' "${args[@]}" ${extra[@]+"${extra[@]}"}

worst=0 bad=0
for t in "${targets[@]}"; do
  log="$dir/fuzz-$profile-$t.log"
  code="$(cat "$log.exit" 2>/dev/null || echo 1)"
  rm -f "$log.exit"
  [ "$code" != 0 ] || continue
  bad=$((bad + 1))
  [ "$worst" = 3 ] || worst="$code"
  echo "fuzz.sh: FAIL: $profile $t: exit $code"
  # Without such a line (a signal, a crash without a message) the end of the log says the most.
  grep -aE 'fuzz: (FAIL|replay with|CRASH)|ASSERTION VIOLATION' "$log" | cut -c1-600 | head -40 \
    || tail -n 15 "$log" | cut -c1-600
done
if [ "${#targets[@]}" -gt 1 ]; then
  echo "fuzz.sh: $profile: ${#targets[@]} targets, $bad failed, $((SECONDS - t0)) s ($jobs side by side)"
fi
exit "$worst"
