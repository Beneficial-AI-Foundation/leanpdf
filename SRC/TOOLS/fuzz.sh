#!/usr/bin/env bash
# Fuzz campaigns (Plan.md §6 Phase 0; tasks 0.6, 13.6, 13.7, 29.4b): build the `fuzz`
# executable and run a deterministic campaign over every registered target (table in
# SRC/LEAN/TEST/Tests/Fuzz/Main.lean): `parser` (parse, parseObjectAt, parseIndirectAt, lexAll, runBytes),
# `content` (interpreter and runner on generated operator streams), `filters` (stream decoders),
# `fonts` (TrueType, CFF, Type 1, CMap), `repair`. The targets `worker` (row 29.7),
# `writer` and `xfdf` (row 29.8) come with the shell code they test.
#
# Usage: SRC/TOOLS/fuzz.sh [smoke|long] [fuzzer arguments...]
#   smoke  (default) short inputs (max 4096 bytes, seed files whole): 2,000 iterations per
#          target, 500 for `content` (the slow one): the CI smoke step.
#   long   tasks 13.6/13.7: the repetition mutator and each target's long inputs (a unit
#          repeated or a structure grown 10^3 .. 9*10^6 times, inputs up to 4 MiB), every call
#          held to its linear budget, bounded run time per target: 240 s for `parser`
#          (`FUZZ_LONG_SECONDS` overrides) and 45 s for each other target
#          (`FUZZ_LONG_TARGET_SECONDS`), after which no new iteration of that target starts (the
#          last one may take up to a minute). About 7 minutes in all.
# A call over its budget, an abandoned call or a property violation prints `fuzz: FAIL ...` and
# the exit code is 3. Extra arguments are passed to the fuzzer and override the profile's
# defaults (later flags win), e.g. `SRC/TOOLS/fuzz.sh --target fonts --iters 100000` or
# `SRC/TOOLS/fuzz.sh long --target filters --seed 7`. Each target reads its own seed directories
# (SRC/TEST/golden, SRC/TEST/adversarial, and per target SRC/TEST/fonts, SRC/TEST/fixtures-*,
# SRC/TEST/images; the parser also SRC/TEST/corpus when present).
set -euo pipefail
cd "$(dirname "$0")/../.."
profile=smoke
case "${1:-}" in
  smoke|long) profile=$1; shift ;;
esac
lake build fuzz
case "$profile" in
  smoke) exec lake exe fuzz --iters 2000 --iters-for content 500 \
           --seed 20260101 --max-len 4096 "$@" ;;
  long)  exec lake exe fuzz --long --iters 100000 --seed 20260128 --max-len 4096 \
           --time-limit "${FUZZ_LONG_TARGET_SECONDS:-45}" \
           --time-limit-for parser "${FUZZ_LONG_SECONDS:-240}" "$@" ;;
esac
