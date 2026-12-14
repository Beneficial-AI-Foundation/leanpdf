#!/usr/bin/env bash
# Proof-hygiene guard (Plan.md section 3 rule 3, task 0.3). Run from the repo root.
#   scripts/check-hygiene.sh [--root DIR] [--no-axioms] [--no-envscan] [--no-capscan]
# --root DIR    scan DIR instead of the current directory (for testing the guard itself)
# --no-axioms   skip the axiom checks: the `#print axioms` pins (scripts/axioms.lean) and the
#               audit by rule (task 18.3, scripts/axiom-audit.lean: builds the .olean of every
#               SafePdf* module, audits every declaration in them, then runs the planted
#               fixtures scripts/fixtures/axiom-audit/run.sh). Always on the repository.
# --no-envscan  skip the environment scan of the strict modules (task 18.5, scripts/envscan.lean:
#               elaborated constants, so macro output is seen; it needs built .oleans), which also
#               applies the strict rules to every dependency (`jpeg2000`) constant the strict
#               modules reach along capscan's code edges (task 22.6), and its planted fixtures
#               (scripts/test-hygiene.sh). It always runs on the repository.
# --no-capscan  skip the capability scan (task 17.3b, scripts/capscan.lean): it builds the
#               .oleans of the shipped executables' root modules (SafePdfViewer, SafePdfWorker,
#               SafePdfInspect; no Tk needed, only linking `viewer` needs Tk) and the macOS C
#               API library SafePdfFfi (its exports are judged against
#               scripts/capscan-ffi-policy.txt, task 18.4), runs the scan's
#               synthetic self-test, the scan, and the planted fixtures
#               (scripts/capscan-fixtures/run.sh). Since task 22.6 dependency (`jpeg2000`) code is
#               judged too: its pure @[extern]s are primitives and its initialisers are roots. It always runs on the repository, not --root.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(dirname "$here")"
root="."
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
  if out="$(lake env lean scripts/axioms.lean 2>&1)"; then
    printf '%s\n' "$out" | python3 -I "$here/hygiene.py" axioms || status=1
  else
    printf '%s\n' "$out" >&2
    echo "axioms: scripts/axioms.lean failed to elaborate" >&2
    status=1
  fi
  # Task 18.3: every declaration of every SafePdf* module, by rule. Build all of them first
  # (`lake build` misses the executables-only modules, and a stale .olean would be audited).
  mapfile -t aamods < <(lake env lean --run scripts/axiom-audit.lean --list-modules)
  if [ "${#aamods[@]}" = 0 ]; then
    echo "axiom-audit: no modules listed (scripts/axiom-audit.lean --list-modules)" >&2
    status=1
  elif ! out="$(lake build "${aamods[@]/#/+}" 2>&1)"; then
    printf '%s\n' "$out" >&2
    echo "axiom-audit: building the SafePdf* modules failed" >&2
    status=1
  else
    lake env lean --run scripts/axiom-audit.lean || status=1
    scripts/fixtures/axiom-audit/run.sh -q || status=1
  fi
fi

if [ "$envscan" = 1 ]; then
  (
    cd "$repo"
    # shellcheck disable=SC2046  # one argument per strict module
    lake env lean --run scripts/envscan.lean $(python3 -I "$here/hygiene.py" modules) || exit 1
    scripts/test-hygiene.sh -q || exit 1
  ) || status=1
fi

if [ "$capscan" = 1 ]; then
  cd "$repo"
  # `lake build` does not build the viewer's modules (the `viewer` exe is not a default target),
  # and a stale .olean would be scanned silently, so build the three roots' .oleans here, and
  # the C API library (not a default target either; task 18.4).
  if ! out="$(lake build +SafePdfViewer +SafePdfWorker +SafePdfInspect SafePdfFfi 2>&1)"; then
    printf '%s\n' "$out" >&2
    echo "capscan: building the executables' root modules or SafePdfFfi failed" >&2
    status=1
  else
    lake env lean --run scripts/capscan.lean --selftest || status=1
    lake env lean --run scripts/capscan.lean || status=1
    scripts/capscan-fixtures/run.sh -q || status=1
  fi
fi
exit $status
