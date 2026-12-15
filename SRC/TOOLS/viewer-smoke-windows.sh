#!/usr/bin/env bash
# Windows smoke test of the Tk viewer (task 20.6; Phase 20, ledger row 20.6). Run from the
# repository root in Git Bash:
#   SRC/TOOLS/viewer-smoke-windows.sh BIN_DIR
#
# BIN_DIR holds `viewer.exe`, `viewer-test.exe` and the Tcl/Tk DLLs next to them, with the
# Tcl/Tk script libraries in BIN_DIR/../lib/{tcl9.0,tk9.0} (the layout of ledger Decisions
# 2026-12-15 (20.1) (d); Tcl looks for its library relative to its DLL, `<dll dir>/../lib`).
#
# Runs cases 1 and 1a of SRC/TOOLS/viewer-smoke.sh on the runner's own desktop (no X server:
# Tk's Windows backend): `viewer-test` in smoke mode (SAFEPDF_VIEWER_SMOKE=DIR) on the
# generated two-page PDF; page 1 must have ink, a key event must reach page 2 (from the
# prefetch cache), page 2 (/Rotate 90) must be landscape, zoom in/out must scale the image and
# the ink, rotation must swap the sides. The rest of viewer-smoke.sh needs X11 tools (xdotool,
# xwininfo, send) and stays Linux/macOS only.
#
# Without SMOKE_WORKER, pages render in the viewer process (SAFEPDF_VIEWER_WORKER=0). With
# SMOKE_WORKER=1, the viewer uses the worker.exe next to it, and the run fails if a page was
# rendered in the viewer's process or the document worker stopped (task 20.7b).
# Exit 0 when every check passes.
set -euo pipefail

[ $# -eq 1 ] || { echo "usage: $0 BIN_DIR" >&2; exit 2; }
bin="$(cd "$1" && pwd)"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
viewer="$bin/viewer-test.exe"
[ -x "$viewer" ] || { echo "viewer-smoke-windows: $viewer not found" >&2; exit 1; }
py="$(command -v python3 || command -v python)" || { echo "viewer-smoke-windows: no python" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# Native programs get Windows paths (forward slashes).
wwork="$(cygpath -m "$work")"

"$py" -I "$here/viewer-smoke-pdf.py" "$wwork/two.pdf"
mkdir -p "$work/out"
if [ "${SMOKE_WORKER:-0}" = 1 ]; then unset SAFEPDF_VIEWER_WORKER; [ -x "$bin/worker.exe" ] || { echo "viewer-smoke-windows: $bin/worker.exe not found" >&2; exit 1; }; else export SAFEPDF_VIEWER_WORKER=0; fi
rc=0
SAFEPDF_VIEWER_VIEW=single SAFEPDF_VIEWER_SMOKE="$wwork/out" \
  timeout "${SMOKE_TIMEOUT:-180}" "$viewer" "$wwork/two.pdf" > "$work/stdout.txt" 2> "$work/stderr.txt" || rc=$?
echo "=== viewer-test exit code: $rc"
echo "=== stdout"; cat "$work/stdout.txt"
echo "=== stderr"; cat "$work/stderr.txt"
echo "=== outputs"; ls -la "$work/out"
fail=0
if [ "$rc" -ne 0 ]; then echo "FAIL: viewer-test exited with $rc" >&2; fail=1; fi
if grep -h 'Tcl error' "$work/stdout.txt" "$work/stderr.txt"; then
  echo "FAIL: the viewer printed Tcl errors" >&2; fail=1
fi
[ -f "$work/out/state.txt" ] || { echo "FAIL: no state.txt: the smoke steps did not run" >&2; exit 1; }
tr -d '\r' < "$work/out/state.txt" > "$work/state.txt"
cat "$work/state.txt"
if [ "${SMOKE_WORKER:-0}" = 1 ]; then if grep -q 'in this process' "$work/state.txt"; then echo "FAIL: a page was rendered in the viewer's process" >&2; fail=1; fi; if grep -h 'document worker stopped' "$work/state.txt" "$work/stderr.txt"; then echo "FAIL: the document worker stopped" >&2; fail=1; fi; fi

# ppm_stats FILE: prints "W H NONWHITE" for a binary PPM (P6, maxval 255).
ppm_stats() {
  "$py" -I -c '
import sys
d = open(sys.argv[1], "rb").read()
parts, i = [], 0
while len(parts) < 4:
    while d[i:i+1].isspace(): i += 1
    if d[i:i+1] == b"#":
        while d[i:i+1] not in (b"\n", b""): i += 1
        continue
    j = i
    while not d[j:j+1].isspace(): j += 1
    parts.append(d[i:j]); i = j
i += 1
assert parts[0] == b"P6" and parts[3] == b"255", parts
w, h = int(parts[1]), int(parts[2])
px = d[i:i + 3 * w * h]
assert len(px) == 3 * w * h, "short pixel data"
nonwhite = sum(1 for k in range(0, len(px), 3) if px[k:k+3] != b"\xff\xff\xff")
print(w, h, nonwhite)
' "$(cygpath -m "$1")" | tr -d '\r'
}
# within LO HI NUM DEN: LO <= NUM/DEN <= HI
within() { "$py" -I -c 'import sys; lo, hi, n, d = map(float, sys.argv[1:]); sys.exit(0 if d > 0 and lo <= n / d <= hi else 1)' "$@"; }

# Case 1: the two-page PDF.
read -r w1 h1 n1 < <(ppm_stats "$work/out/page-1.ppm")
read -r w2 h2 n2 < <(ppm_stats "$work/out/page-2.ppm")
echo "page 1: ${w1}x${h1}, $n1 non-white pixels"
echo "page 2: ${w2}x${h2}, $n2 non-white pixels"
if [ "$n1" -lt $((w1 * h1 / 10)) ]; then echo "FAIL: page 1 is (nearly) blank" >&2; fail=1; fi
if [ "$n2" -lt 100 ]; then echo "FAIL: page 2 is (nearly) blank" >&2; fail=1; fi
if [ "$w2" -le "$h2" ]; then echo "FAIL: page 2 (/Rotate 90) is not landscape" >&2; fail=1; fi
grep -q '^page: 2/2$' "$work/state.txt" || { echo "FAIL: Next key did not reach page 2" >&2; fail=1; }
grep -q '^title: two.pdf - page 2/2 - SafePDF$' "$work/state.txt" \
  || { echo "FAIL: unexpected window title" >&2; fail=1; }
grep -q '^status: .*from cache' "$work/state.txt" \
  || { echo "FAIL: page 2 was not prefetched into the cache" >&2; fail=1; }

# Case 1a: zoom and rotation.
read -r wa ha na < <(ppm_stats "$work/out/zoom-100.ppm")
read -r wi hi ni < <(ppm_stats "$work/out/zoom-in.ppm")
read -r wo ho no < <(ppm_stats "$work/out/zoom-out.ppm")
read -r wr hr nr < <(ppm_stats "$work/out/rot.ppm")
echo "100%: ${wa}x${ha} ($na); in: ${wi}x${hi} ($ni); out: ${wo}x${ho} ($no); rotated: ${wr}x${hr} ($nr)"
within 1.22 1.28 "$wi" "$wa" || { echo "FAIL: zoom in is not 125%" >&2; fail=1; }
within 0.72 0.78 "$wo" "$wa" || { echo "FAIL: zoom out is not 75%" >&2; fail=1; }
within 1.45 1.68 "$ni" "$na" || { echo "FAIL: ink does not grow with zoom in" >&2; fail=1; }
within 0.50 0.62 "$no" "$na" || { echo "FAIL: ink does not shrink with zoom out" >&2; fail=1; }
if [ "$wr" != "$ho" ] || [ "$hr" != "$wo" ]; then echo "FAIL: rotation did not swap the sides" >&2; fail=1; fi
within 0.95 1.05 "$nr" "$no" || { echo "FAIL: rotated page has different ink" >&2; fail=1; }

if [ "$fail" = 0 ]; then echo "viewer-smoke-windows: cases 1 and 1a passed"; else echo "viewer-smoke-windows: FAILED" >&2; fi
exit "$fail"
