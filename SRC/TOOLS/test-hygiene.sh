#!/usr/bin/env bash
# Planted-violation fixtures for the hygiene guard (task 18.5, issue #43; Plan.md section 6
# "Phase 18"). Run from anywhere; needs `lake` and the pinned toolchain (not the project built).
#   SRC/TOOLS/test-hygiene.sh [-q] [CASE...]
#   -q  print a case's scan output only when its verdict is unexpected (used by check-hygiene.sh)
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

cases=("$@")
if [ ${#cases[@]} -eq 0 ]; then
  for d in "$fx"/*/; do cases+=("$(basename "$d")"); done
fi

lp="$(cd "$repo" && lake env printenv LEAN_PATH)"
pass=0
fail=0

# Compile every module of tree `$1` into lib `$2`: planted dependencies, then CODE Shell modules, then
# the rest of CODE, then SPECS, then PROOFS. Module names are relative to each source directory.
compile_tree() {
  local root="$1" lib="$2" sd rel
  while IFS=' ' read -r sd rel; do
    mkdir -p "$lib/$(dirname "$rel")"
    LEAN_PATH="$lib:$lp" lean -R "$root/$sd" -o "$lib/${rel%.lean}.olean" "$root/$sd/$rel" \
      >"$tmp/compile.log" 2>&1 || { cat "$tmp/compile.log"; return 1; }
  done < <(cd "$root" && {
      [ -d PlantedDep ] && find PlantedDep -name '*.lean' | sort | sed 's|^|. |'
      [ -d CODE ] && (cd CODE && find LeanPdf -path 'LeanPdf/Shell/*' -name '*.lean' | sort | sed 's|^|CODE |')
      [ -d CODE ] && (cd CODE && find LeanPdf -name '*.lean' -not -path 'LeanPdf/Shell/*' | sort | sed 's|^|CODE |')
      for sd in SPECS PROOFS; do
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

for c in "${cases[@]}"; do
  d="$fx/$c"
  if [ ! -f "$d/EXPECT" ]; then echo "[FAIL] $c: no EXPECT file"; fail=$((fail + 1)); continue; fi
  kind="$(sed -n 1p "$d/EXPECT")"
  note=""
  src_out="$(python3 -I "$here/hygiene.py" scan --root "$d" 2>&1)"; src_rc=$?
  case "$kind" in
    env|pass)
      rm -rf "$tmp/lib"; mkdir -p "$tmp/lib"
      if ! compile_tree "$d" "$tmp/lib"; then echo "[FAIL] $c: fixture does not compile"; fail=$((fail + 1)); continue; fi
      mods="$(python3 -I "$here/hygiene.py" modules --root "$d")"
      # shellcheck disable=SC2086  # one argument per module name
      env_out="$(cd "$repo" && ENVSCAN_LIB="$tmp/lib" lake env lean --run SRC/LEAN/TOOLS/envscan.lean $mods 2>&1)"; rc=$?
      out="$env_out"
      if [ "$kind" = pass ]; then out="$env_out"$'\n'"$src_out"; [ $src_rc -ne 0 ] && rc=1; fi
      if [ "$kind" = env ]; then
        if [ $src_rc -eq 0 ]; then note=" (source scan misses it)"; else note=" (source scan also catches it)"; fi
      fi
      ;;
    source) out="$src_out"; rc=$src_rc ;;
    *) echo "[FAIL] $c: unknown kind '$kind'"; fail=$((fail + 1)); continue ;;
  esac
  missing="$(all_present "$out" "$d/EXPECT")"
  if [ "$kind" = pass ]; then ok=$([ $rc -eq 0 ] && [ -z "$missing" ] && echo 1 || echo 0)
  else ok=$([ $rc -ne 0 ] && [ -z "$missing" ] && echo 1 || echo 0); fi
  if [ "$quiet" = 0 ] || [ "$ok" = 0 ]; then printf '%s\n' "$out" | sed 's/^/    /'; fi
  if [ "$ok" = 1 ]; then
    pass=$((pass + 1)); echo "[ok] $c: $kind, exit $rc as expected$note"
  else
    fail=$((fail + 1)); echo "[FAIL] $c: $kind, exit $rc; missing:${missing:- none}"
  fi
done

echo "hygiene fixtures: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
