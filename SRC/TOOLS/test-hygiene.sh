#!/usr/bin/env bash
# Planted-violation fixtures for the hygiene guard (task 18.5, issue #43; Plan.md section 6
# "Phase 18"). Run from anywhere; needs `lake` and the pinned toolchain. The `reach*` cases also need
# the modules they import, which this script builds first (`lake build`, Lean code only, no Tk).
#   SRC/TOOLS/test-hygiene.sh [-q] [CASE...]
#   -q  print a case's scan output only when its verdict is unexpected (used by check-hygiene.sh)
# HYGIENE_JOBS=N runs N cases at a time (default 4; on Windows 1: with 3 at a time and 8 GB of memory, Lean could
# not read its own modules).
#
# PlantedDep plays the decoder dependency reached by a strict module (22.6).
# Each directory SRC/LEAN/TOOLS/hygiene-fixtures/<case>/ is a small Lean tree laid out like SRC/LEAN
# (task 19.2a: CODE/LeanPdf/Core/..., often with a non-strict CODE/LeanPdf/Shell/Macros.lean whose
# macros hide the forbidden words; PROOFS/LeanPdfProof/..., SPECS/LeanPdfSpec/...) and a file EXPECT:
# the kind on line 1, then the lines the scan must print (each as a substring of its output).
#   env     the tree's modules are compiled (`lean -o`, they import only Init and each other), then
#           the environment scan alone (SRC/LEAN/TOOLS/envscan.lean on the tree's strict modules, found by
#           `hygiene.py modules`) must fail, printing every expected line. The source scan's
#           verdict on the same tree is shown for information ("source scan misses it" is the gap
#           the environment scan closes).
#   source  the source scan alone (hygiene.py scan --root TREE, which includes the import-direction
#           check) must fail, printing every line
#   pass    both scans must succeed, printing every line
#   reach MODULE [ARGS]       the reach scan (envscan.lean --reach, task 29.13) of the program with the
#           root module MODULE must fail, printing every line. MODULE is the case's own
#           APPS/MODULE.lean, compiled against the project's modules, or a root of SRC/LEAN/APPS
#           (viewer-dev and viewer-test must be flagged). ARGS go to the scan (`--allow MODULE`).
#   reach-pass MODULE [ARGS]  the same scan must succeed, printing every line
# The fixtures live in SRC/LEAN/TOOLS, outside the directories the guard scans (CODE, SPECS, PROOFS,
# TEST, APPS), so they never enter a library, its strict-module set or the normal scan.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"   # SRC/TOOLS -> the repository root
fx="$repo/SRC/LEAN/TOOLS/hygiene-fixtures"
quiet=0
if [ "${1:-}" = "-q" ]; then quiet=1; shift; fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# The entries of LEAN_PATH: on Windows `;` is between them, and Lean does not know Git Bash's `/tmp`.
sep=:
jobs=4
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) sep=';'; jobs=1; tmp="$(cygpath -m "$tmp")" ;; esac

cases=("$@")
if [ ${#cases[@]} -eq 0 ]; then
  for d in "$fx"/*/; do cases+=("$(basename "$d")"); done
fi

# The modules that the reach cases import, or scan.
if printf '%s\n' "${cases[@]}" | grep -q '^reach'; then
  if ! (cd "$repo" && lake build LeanPdf LeanPdfFfi +LeanPdfViewerDev +LeanPdfViewerTest) >"$tmp/build.log" 2>&1; then
    cat "$tmp/build.log"
    echo "test-hygiene: building the modules of the reach cases failed" >&2
    exit 1
  fi
fi

lp="$(cd "$repo" && lake env printenv LEAN_PATH)"

# Compile every module of tree `$1` into lib `$2`: planted dependencies, then CODE Shell modules, then
# the rest of CODE, then SPECS, then PROOFS, then APPS. Module names are relative to each source
# directory.
compile_tree() {
  local root="$1" lib="$2" sd rel
  while IFS=' ' read -r sd rel; do
    mkdir -p "$lib/$(dirname "$rel")"
    LEAN_PATH="$lib$sep$lp" lean -R "$root/$sd" -o "$lib/${rel%.lean}.olean" "$root/$sd/$rel" \
      >"$lib.log" 2>&1 || { cat "$lib.log"; return 1; }
  done < <(cd "$root" && {
      [ -d PlantedDep ] && find PlantedDep -name '*.lean' | sort | sed 's|^|. |'
      [ -d CODE ] && (cd CODE && find LeanPdf -path 'LeanPdf/Shell/*' -name '*.lean' | sort | sed 's|^|CODE |')
      [ -d CODE ] && (cd CODE && find LeanPdf -name '*.lean' -not -path 'LeanPdf/Shell/*' | sort | sed 's|^|CODE |')
      for sd in SPECS PROOFS APPS; do
        [ -d "$sd" ] && (cd "$sd" && find . -name '*.lean' | sed 's|^\./||' | sort | sed "s|^|$sd |")
      done; true; })
}

# all_present OUTPUT EXPECT-FILE: every expected line (2..) occurs in OUTPUT
all_present() {
  local out="$1" want missing=""
  while IFS= read -r want; do
    [ -z "$want" ] && continue
    grep -qF -- "$want" <<<"$out" || missing="$missing [$want]"
  done < <(tail -n +2 "$2")
  printf '%s' "$missing"
}

# run_case CASE: its report on stdout; exit code 0 when the verdict is the expected one. Runs in a
# background shell of its own, with its own folder for the compiled modules.
run_case() {
  local c="$1" d="$fx/$1" lib="$tmp/$1.lib" first kind rest note="" src_out src_rc out rc mods missing ok
  if [ ! -f "$d/EXPECT" ]; then echo "[FAIL] $c: no EXPECT file"; return 1; fi
  first="$(sed -n 1p "$d/EXPECT")"
  kind="${first%% *}"
  rest="${first#"$kind"}"
  mkdir -p "$lib"
  case "$kind" in
    env|pass|reach|reach-pass)
      if ! compile_tree "$d" "$lib"; then echo "[FAIL] $c: fixture does not compile"; return 1; fi ;;
  esac
  case "$kind" in
    env|pass|source)
      src_out="$(python3 -I "$here/hygiene.py" scan --root "$d" 2>&1)"; src_rc=$? ;;
  esac
  case "$kind" in
    env|pass)
      mods="$(python3 -I "$here/hygiene.py" modules --root "$d")"
      # shellcheck disable=SC2086  # one argument per module name
      out="$(cd "$repo" && ENVSCAN_LIB="$lib" lake env lean --run SRC/LEAN/TOOLS/envscan.lean $mods 2>&1)"; rc=$?
      if [ "$kind" = pass ]; then out="$out"$'\n'"$src_out"; [ $src_rc -ne 0 ] && rc=1; fi
      if [ "$kind" = env ]; then
        if [ $src_rc -eq 0 ]; then note=" (source scan misses it)"; else note=" (source scan also catches it)"; fi
      fi
      ;;
    source) out="$src_out"; rc=$src_rc ;;
    reach|reach-pass)
      # shellcheck disable=SC2086  # the module, then the scan's arguments
      set -- $rest
      out="$(cd "$repo" && ENVSCAN_LIB="$lib" lake env lean --run SRC/LEAN/TOOLS/envscan.lean \
        --reach --exe "$c=$1" "${@:2}" 2>&1)"; rc=$?
      ;;
    *) echo "[FAIL] $c: unknown kind '$kind'"; return 1 ;;
  esac
  missing="$(all_present "$out" "$d/EXPECT")"
  # Exit code 1 is a violation; 2 (nothing scanned) or a crash is not what a fixture expects.
  case "$kind" in
    pass|reach-pass) ok=$([ $rc -eq 0 ] && [ -z "$missing" ] && echo 1 || echo 0) ;;
    *) ok=$([ $rc -eq 1 ] && [ -z "$missing" ] && echo 1 || echo 0) ;;
  esac
  if [ "$quiet" = 0 ] || [ "$ok" = 0 ]; then printf '%s\n' "$out" | sed 's/^/    /'; fi
  if [ "$ok" = 1 ]; then echo "[ok] $c: $kind, exit $rc as expected$note"; return 0; fi
  echo "[FAIL] $c: $kind, exit $rc; missing:${missing:- none}"
  return 1
}

pass=0
fail=0
jobs="${HYGIENE_JOBS:-$jobs}"
i=0
while [ $i -lt ${#cases[@]} ]; do
  batch=("${cases[@]:$i:$jobs}")
  pids=()
  for c in "${batch[@]}"; do
    run_case "$c" >"$tmp/$c.out" 2>&1 &
    pids+=($!)
  done
  k=0
  for c in "${batch[@]}"; do
    if wait "${pids[$k]}"; then pass=$((pass + 1)); else fail=$((fail + 1)); fi
    cat "$tmp/$c.out"
    k=$((k + 1))
  done
  i=$((i + jobs))
done

echo "hygiene fixtures: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
