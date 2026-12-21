#!/usr/bin/env bash
# Proof-hygiene guard (Plan.md section 3 rule 3, task 0.3). Run from the repo root.
#   SRC/TOOLS/check-hygiene.sh [--root DIR] [--no-axioms] [--no-envscan] [--no-capscan]
# --root DIR    source-scan the Lean tree DIR instead of SRC/LEAN (for testing the guard itself).
#               The source scan includes the import-direction guard (task 19.2a, the Guide's
#               Appendix C.1 / G2): no file under SRC/LEAN/CODE imports a LeanPdfSpec or LeanPdfProof
#               module, none under SRC/LEAN/SPECS a LeanPdfProof module (its planted fixture is
#               SRC/LEAN/TOOLS/hygiene-fixtures/back-import, run by SRC/TOOLS/test-hygiene.sh).
# --no-axioms   skip the axiom checks: the `#print axioms` pins (SRC/LEAN/TOOLS/axioms.lean) and the
#               audit by rule (task 18.3, SRC/LEAN/TOOLS/axiom-audit.lean: builds the .olean of every
#               LeanPdf*/LeanPdfSpec*/LeanPdfProof* module, audits every declaration in them,
#               then runs the planted fixtures SRC/TOOLS/fixtures/axiom-audit/run.sh). Always on the
#               repository.
# Task 22.6 also checks every dependency constant reached along capscan code edges from strict modules.
# --no-envscan  skip the environment scan of the strict modules (task 18.5, SRC/LEAN/TOOLS/envscan.lean:
#               elaborated constants, so macro output is seen; it needs built .oleans) and its
#               planted fixtures (SRC/TOOLS/test-hygiene.sh). It always runs on the repository.
# Capscan includes dependency code, treating pure @[extern]s as primitives and initialisers as roots.
# --no-capscan  skip the capability scan (task 17.3b, SRC/LEAN/TOOLS/capscan.lean): it builds the
#               .oleans of the shipped executables' root modules (LeanPdfViewer, LeanPdfWorker,
#               LeanPdfInspect; no Tk needed, only linking `viewer` needs Tk) and the macOS C
#               API library LeanPdfFfi (its exports are judged against
#               SRC/TOOLS/capscan-ffi-policy.txt, task 18.4), runs the scan's
#               synthetic self-test, the scan, and the planted fixtures
#               (SRC/TOOLS/capscan-fixtures/run.sh). It always runs on the repository, not --root.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"   # SRC/TOOLS -> the repository root
root="SRC/LEAN"
axioms=1
envscan=1
capscan=1
while [ $# -gt 0 ]; do
  case "$1" in
    --root) root="${2:?--root needs a directory}"; shift 2 ;;
    --no-axioms) axioms=0; shift ;;
    --no-envscan) envscan=0; shift ;;
    --no-capscan) capscan=0; shift ;;
    *) echo "usage: $0 [--root DIR] [--no-axioms] [--no-envscan] [--no-capscan]" >&2; exit 2 ;;
  esac
done

status=0
python3 -I "$here/hygiene.py" scan --root "$root" || status=1

if [ "$axioms" = 1 ]; then
  cd "$repo"
  if out="$(lake env lean SRC/LEAN/TOOLS/axioms.lean 2>&1)"; then
    printf '%s\n' "$out" | python3 -I "$here/hygiene.py" axioms || status=1
  else
    printf '%s\n' "$out" >&2
    echo "axioms: SRC/LEAN/TOOLS/axioms.lean failed to elaborate" >&2
    status=1
  fi
  # Task 18.3: every declaration of every LeanPdf* module (incl. LeanPdfSpec, LeanPdfProof), by
  # rule. Build all of them first (`lake build` misses the executables-only modules, and a stale .olean would be audited).
  # (A read loop, not `mapfile`: macOS ships bash 3.2, and the macOS release runs this guard.)
  aamods=()
  while IFS= read -r m; do aamods+=("$m"); done \
    < <(lake env lean --run SRC/LEAN/TOOLS/axiom-audit.lean --list-modules)
  if [ "${#aamods[@]}" = 0 ]; then
    echo "axiom-audit: no modules listed (SRC/LEAN/TOOLS/axiom-audit.lean --list-modules)" >&2
    status=1
  elif ! out="$(lake build "${aamods[@]/#/+}" 2>&1)"; then
    printf '%s\n' "$out" >&2
    echo "axiom-audit: building the LeanPdf* modules failed" >&2
    status=1
  else
    lake env lean --run SRC/LEAN/TOOLS/axiom-audit.lean || status=1
    SRC/TOOLS/fixtures/axiom-audit/run.sh -q || status=1
  fi
fi

if [ "$envscan" = 1 ]; then
  (
    cd "$repo"
    # One argument per strict module, one module per line: a module name may contain spaces
    # (the SPECS category folder `Privacy & Security`, task 19.3a).
    strictmods=()
    while IFS= read -r m; do strictmods+=("$m"); done < <(python3 -I "$here/hygiene.py" modules)
    lake env lean --run SRC/LEAN/TOOLS/envscan.lean "${strictmods[@]}" || exit 1
    SRC/TOOLS/test-hygiene.sh -q || exit 1
  ) || status=1
fi

if [ "$capscan" = 1 ]; then
  cd "$repo"
  # `lake build` does not build the viewer's modules (the `viewer` exe is not a default target),
  # and a stale .olean would be scanned silently, so build the three roots' .oleans here, and
  # the C API library (not a default target either; task 18.4).
  if ! out="$(lake build +LeanPdfViewer +LeanPdfWorker +LeanPdfInspect LeanPdfFfi 2>&1)"; then
    printf '%s\n' "$out" >&2
    echo "capscan: building the executables' root modules or LeanPdfFfi failed" >&2
    status=1
  else
    lake env lean --run SRC/LEAN/TOOLS/capscan.lean --selftest || status=1
    lake env lean --run SRC/LEAN/TOOLS/capscan.lean || status=1
    SRC/TOOLS/capscan-fixtures/run.sh -q || status=1
  fi
fi

# specs.csv is generated from the /--PRIMARY SPEC docstrings (task 19.4b; the VeriApps Guide,
# Appendix C.1: "run the check in your tests"): the generator's fixtures, then no drift.
cd "$repo"
python3 -I SRC/TOOLS/specs_csv.py --selftest >/dev/null || { echo "specs.csv: generator selftest failed" >&2; status=1; }
if python3 -I SRC/TOOLS/specs_csv.py --check; then
  echo "hygiene: specs.csv matches the specs (SRC/LEAN/SPECS/SPECS_FOR_HUMANS)"
else
  echo "specs.csv is stale: run python3 -I SRC/TOOLS/specs_csv.py --output specs.csv" >&2
  status=1
fi
exit $status
