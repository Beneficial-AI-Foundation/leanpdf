#!/usr/bin/env bash
# Planted-violation fixtures for the axiom audit (task 18.3; Plan.md section 6 "Phase 18", #43).
# Run from anywhere:  SRC/TOOLS/fixtures/axiom-audit/run.sh [-q]
#   -q  print each audit's output only when its verdict is unexpected (used by check-hygiene.sh)
#
# Compiles the fixture modules under SRC/LEAN/TOOLS/fixtures/axiom-audit/ (they import only Init, a few seconds) into a temporary
# directory with `lean -o`, then runs the real audit (SRC/LEAN/TOOLS/axiom-audit.lean: import, walk of
# every constant of the prefix's modules, axiom collection) on them with
# `--prefix AxiomAuditFixture`, and checks each verdict and the offender it must name:
#   Clean         theorems on propext / Classical.choice / equation lemmas  -> pass
#   PlantedAxiom  `axiom planted : False` and a theorem using it            -> fail
#   Sorry         a theorem proved by `sorry` (sorryAx)                     -> fail
#   NativeDecide  `native_decide` (its auxiliary `_native…ax_` axiom)       -> fail
#   Transitive    a theorem reaching an axiom planted in a non-project
#                 module (PlantedLib.Ax) through a lemma there              -> fail
#   GtkSorry      a theorem proved by `sorry` in a file that imports LeanGtk (task 30.9; it builds the
#                 one lean-gtk module that the file needs)                  -> fail
# That no other program imports lean-gtk is a rule of hygiene.py with a fixture of its own
# (SRC/LEAN/TOOLS/hygiene-fixtures/gtk-elsewhere).
# None of these files is part of the library. Exit 0 when every case is as expected.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../../../.." && pwd)"
fxdir="$repo/SRC/LEAN/TOOLS/fixtures/axiom-audit"   # the fixture modules (task 19.2a: Lean under SRC/LEAN)
cd "$repo"
quiet=0
if [ "${1:-}" = "-q" ]; then quiet=1; fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# The entries of LEAN_PATH: on Windows `;` is between them, and Lean does not know Git Bash's `/tmp`.
sep=:
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) sep=';'; tmp="$(cygpath -m "$tmp")" ;; esac

lp="$(lake env printenv LEAN_PATH)"
export LEAN_PATH="$tmp$sep$lp"
mkdir -p "$tmp/AxiomAuditFixture" "$tmp/PlantedLib"
lean -R "$fxdir" -o "$tmp/PlantedLib/Ax.olean" "$fxdir/PlantedLib/Ax.lean"
for m in Clean PlantedAxiom Sorry NativeDecide Transitive; do
  # `sorry` warns; the warning is expected and not shown.
  lean -R "$fxdir" -o "$tmp/AxiomAuditFixture/$m.olean" "$fxdir/AxiomAuditFixture/$m.lean" >/dev/null
done

status=0
# expect NAME MODULE EXPECTED-EXIT REQUIRED-OUTPUT-SUBSTRING
expect() {
  local name="$1" mod="$2" want="$3" needle="$4" got=0
  out="$(lean --run SRC/LEAN/TOOLS/axiom-audit.lean --prefix AxiomAuditFixture \
    "${flag:---module}" "AxiomAuditFixture.$mod" 2>&1)" || got=$?
  local ok=1
  [ "$got" = "$want" ] || ok=0
  printf '%s\n' "$out" | grep -qF -- "$needle" || ok=0
  if [ "$quiet" = 0 ] || [ "$ok" = 0 ]; then printf '%s\n' "$out" | sed 's/^/    /'; fi
  if [ "$ok" = 1 ]; then
    echo "[ok] $name: exit $got as expected"
  else
    echo "[FAIL] $name: exit $got (expected $want), output must contain: $needle"
    status=1
  fi
}

flag=--root
expect "clean program passes"          Clean        0 "TALLY "
expect "program with sorry fails"      Sorry        1 "sorryAx"
expect "missing program fails"         NoSuch       2 "import failed"
flag=--module
expect "clean fixture passes"           Clean        0 "axiom-audit: OK"
expect "planted axiom fails"            PlantedAxiom 1 "VIOLATION theorem AxiomAuditFixture.PlantedAxiom.uses_planted"
expect "sorry fails"                    Sorry        1 "VIOLATION theorem AxiomAuditFixture.Sorry.unproved"
expect "native_decide fails"            NativeDecide 1 "VIOLATION theorem AxiomAuditFixture.NativeDecide.by_native"
expect "axiom planted in a dependency"  Transitive   1 "VIOLATION theorem AxiomAuditFixture.Transitive.bounded"
lake build +LeanGtk.Core.Len >/dev/null 2>&1
lean -R "$fxdir" -o "$tmp/AxiomAuditFixture/GtkSorry.olean" "$fxdir/AxiomAuditFixture/GtkSorry.lean" >/dev/null
expect "sorry beside a lean-gtk import fails" GtkSorry 1 "VIOLATION theorem AxiomAuditFixture.GtkSorry.unproved"
if [ "$status" = 0 ]; then echo "axiom-audit fixtures: all as expected"; else echo "axiom-audit fixtures: FAILED"; fi
exit $status
