#!/usr/bin/env bash
# Proof-hygiene guard (Plan.md section 3 rule 3, task 0.3). Run from the repo root.
#   SRC/TOOLS/check-hygiene.sh [--root DIR] [--no-axioms] [--no-envscan] [--no-capscan]
#   SRC/TOOLS/check-hygiene.sh --reach-only [--binary GROUP=FILE]...
# Needs: Lean, python3 and a finished `lake build`. It needs no Tk, no display and no C compiler.
# What a plain `lake build` leaves out it builds itself, always the .oleans alone and never a program: the
# modules that only the programs import (the lean-gtk viewer's among them), the programs' root modules,
# LeanPdfFfi (the axiom pins need a module of it), those modules of lean-gtk that hold its foreign
# functions, and what the fixtures import.
# Its biggest process takes about 4.5 GB (Linux arm64, 2026-12-27).
# --root DIR    source-scan the Lean tree DIR instead of SRC/LEAN (for testing the guard itself).
#               The source scan includes the import-direction guard (task 19.2a, the Guide's
#               Appendix C.1 / G2): no file under SRC/LEAN/CODE imports a module of the specs or proofs,
#               none under SRC/LEAN/SPECS one of the proofs, and no file of SPECS_FOR_HUMANS another one
#               there. And the rule on lean-gtk (task 30.27): no program but the lean-gtk viewer, and no
#               library code outside LeanPdf.Shell.Gui, imports a LeanGtk module, directly or not. The
#               planted fixtures are SRC/LEAN/TOOLS/hygiene-fixtures/back-import and gtk-elsewhere, run by
#               SRC/TOOLS/test-hygiene.sh.
# --no-axioms   skip the axiom checks: the `#print axioms` pins (SRC/LEAN/TOOLS/axioms.lean) and the
#               audit by rule (task 18.3, SRC/LEAN/TOOLS/axiom-audit.lean: builds the .olean of every
#               LeanPdf*/LeanPdfSpec*/LeanPdfProof* module, audits every declaration in them,
#               then runs the planted fixtures SRC/TOOLS/fixtures/axiom-audit/run.sh). Always on the
#               repository.
# Task 22.6 also checks every dependency constant reached along capscan code edges from strict modules.
# --no-envscan  skip the environment scan of the strict modules (task 18.5, SRC/LEAN/TOOLS/envscan.lean:
#               elaborated constants, so macro output is seen; it needs built .oleans) and its
#               planted fixtures (SRC/TOOLS/test-hygiene.sh). It always runs on the repository.
#               Includes the reach scan (task 29.13, `envscan.lean --reach`): the release Tk viewer and
#               the macOS C API reach no PDF parser, interpreter, renderer, writer or image decoder, and nor
#               do the three preview viewers on lean-gtk (task 30.58). It
#               builds the .oleans of LeanPdfViewer, LeanPdfFfi and the previews' roots (Lean code only: no Tk, no macOS).
# --reach-only  the reach scan and nothing else; with --binary only of the released programs.
# --binary GROUP=FILE  the reach scan also checks a linked program (GROUP: viewer or macos-ffi) by its
#               symbol table, e.g. macos-ffi=SRC/NATIVE/macos/build/leanpdf-mac after build.sh.
# Capscan includes dependency code, treating pure @[extern]s as primitives and initialisers as roots.
# It follows @[csimp] and @[implemented_by] and compares the compiled code with its walk (task 29.13a).
# --no-capscan  skip the capability scan (task 17.3b, SRC/LEAN/TOOLS/capscan.lean): it builds the
#               .oleans of the shipped executables' root modules (LeanPdfViewer, LeanPdfWorker,
#               LeanPdfInspect; no Tk needed, only linking `viewer` needs Tk) and the macOS C
#               API library LeanPdfFfi (its exports are judged against
#               SRC/TOOLS/capscan-ffi-policy.txt, task 18.4), runs the scan's
#               synthetic self-test, the scan, and the planted fixtures
#               (SRC/TOOLS/capscan-fixtures/run.sh). It always runs on the repository, not --root.
#               The lean-gtk viewers for Linux, macOS and Windows (tasks 30.8, 30.16a, 30.17a) are roots
#               too, on every system, and the interpreter's foreign functions are compared with lean-gtk's.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"   # SRC/TOOLS -> the repository root
root="SRC/LEAN"
axioms=1
envscan=1
capscan=1
reachonly=0
binaries=()
while [ $# -gt 0 ]; do
  case "$1" in
    --root) root="${2:?--root needs a directory}"; shift 2 ;;
    --no-axioms) axioms=0; shift ;;
    --no-envscan) envscan=0; shift ;;
    --no-capscan) capscan=0; shift ;;
    --reach-only) reachonly=1; shift ;;
    --binary) binaries+=(--binary "${2:?--binary needs GROUP=FILE}"); shift 2 ;;
    *) echo "usage: $0 [--root DIR] [--no-axioms] [--no-envscan] [--no-capscan] | --reach-only [--binary GROUP=FILE]..." >&2; exit 2 ;;
  esac
done

# The reach scan (task 29.13). The viewer's root module and the C API library are not default
# targets, and a stale .olean would be scanned silently: build them first.
reach_scan() {
  local out
  if ! out="$(lake build +LeanPdfViewer LeanPdfFfi 2>&1)"; then
    printf '%s\n' "$out" >&2
    echo "reach: building LeanPdfViewer or LeanPdfFfi failed" >&2
    return 1
  fi
  lake env lean --run SRC/LEAN/TOOLS/envscan.lean --reach ${binaries[@]+"${binaries[@]}"} || return 1
  [ ${#binaries[@]} -eq 0 ] || return 0
  # The preview viewers (task 30.58), each in a process of its own: each has a `main`.
  if ! out="$(lake build +LeanPdfViewerGtk +LeanPdfViewerGtkMac +LeanPdfViewerGtkWin 2>&1)"; then
    printf '%s\n' "$out" >&2
    echo "reach: building the lean-gtk viewers' modules failed" >&2
    return 1
  fi
  local n rc=0
  for n in viewer-gtk viewer-gtk-mac viewer-gtk-win; do
    lake env lean --run SRC/LEAN/TOOLS/envscan.lean --reach --gtk "$n" || rc=1
  done
  return $rc
}
if [ "$reachonly" = 1 ]; then
  cd "$repo"
  reach_scan
  exit
fi

status=0
python3 -I "$here/hygiene.py" scan --root "$root" || status=1

if [ "$axioms" = 1 ]; then
  cd "$repo"
  # Its imports first: no default target builds LeanPdf.Shell.Ffi.Sidebar.
  pins=()
  while IFS= read -r m; do pins+=("$m"); done < <(sed -n 's/^import /+/p' SRC/LEAN/TOOLS/axioms.lean)
  if ! out="$(lake build "${pins[@]}" 2>&1)"; then
    printf '%s\n' "$out" >&2
    echo "axioms: building the imports of SRC/LEAN/TOOLS/axioms.lean failed" >&2
    status=1
  elif out="$(lake env lean SRC/LEAN/TOOLS/axioms.lean 2>&1)"; then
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
    lake env lean --run SRC/LEAN/TOOLS/axiom-audit.lean || {
      echo "axiom-audit: FAILED, exit $? (137: killed, probably for lack of memory; run it alone)" >&2
      status=1
    }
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
    # `lake build` need not have built all of them (LeanPdf.Shell.Gui), and a stale .olean would be scanned silently.
    if ! out="$(lake build "${strictmods[@]/#/+}" 2>&1)"; then
      printf '%s\n' "$out" >&2
      echo "envscan: building the strict modules failed" >&2
      exit 1
    fi
    lake env lean --run SRC/LEAN/TOOLS/envscan.lean "${strictmods[@]}" || exit 1
    reach_scan || exit 1
    SRC/TOOLS/test-hygiene.sh -q || exit 1
  ) || status=1
fi

if [ "$capscan" = 1 ]; then
  cd "$repo"
  # `lake build` does not build the viewers' modules (their executables are not default targets),
  # and a stale .olean would be scanned silently, so build the roots' .oleans here, the C API library
  # (not a default target either; task 18.4) and lean-gtk's drivers, which no module of ours imports.
  if ! out="$(lake build +LeanPdfViewer +LeanPdfWorker +LeanPdfInspect LeanPdfFfi \
      LeanPdfGtk +LeanPdfViewerGtk +LeanPdfViewerGtkMac +LeanPdfViewerGtkWin \
      +LeanGtk.Driver.Posix +LeanGtk.Driver.Shm +LeanGtk.Driver.Assets \
      +LeanGtk.Driver.Mac +LeanGtk.Driver.Win 2>&1)"; then
    printf '%s\n' "$out" >&2
    echo "capscan: building the executables' root modules, LeanPdfFfi or lean-gtk's drivers failed" >&2
    status=1
  else
    lake env lean --run SRC/LEAN/TOOLS/capscan.lean --selftest || status=1
    lake env lean --run SRC/LEAN/TOOLS/capscan.lean ||
      { echo "capscan: FAILED, exit $? (137: killed, for example for want of memory)" >&2; status=1; }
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

# SPEC/ repeats the primary specs for VeriLib's comparison with the proofs (task 29.28; it had gone
# out of step unseen in 29.4a): the check's fixtures (SRC/TEST/challenge), then no drift.
python3 -I SRC/TOOLS/challenge.py --selftest >/dev/null || { echo "SPEC/Challenge: selftest of the check failed" >&2; status=1; }
if python3 -I SRC/TOOLS/challenge.py --check; then
  echo "hygiene: SPEC/Challenge matches the specs (SRC/LEAN/SPECS/SPECS_FOR_HUMANS)"
else
  echo "SPEC/Challenge is stale: run python3 -I SRC/TOOLS/challenge.py --write" >&2
  status=1
fi
exit $status
