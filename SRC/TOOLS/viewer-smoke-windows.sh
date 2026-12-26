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
# Tk's Windows backend): `viewer-test` in smoke mode (LEANPDF_VIEWER_SMOKE=DIR) on the
# generated two-page PDF; page 1 must have ink, a key event must reach page 2 (from the
# prefetch cache), page 2 (/Rotate 90) must be landscape, zoom in/out must scale the image and
# the ink, rotation must swap the sides. Then case 28.16: the checks of files dropped on the window
# (LEANPDF_VIEWER_SMOKE_MODE=drop), and real WM_DROPFILES messages posted by another process
# (SRC/TOOLS/wm-dropfiles.py), and case 28.18: the External link dialog, with a stand-in for the
# browser (LEANPDF_VIEWER_SMOKE_MODE=links), and with SMOKE_WORKER=1 case 29.9 (below). The rest of viewer-smoke.sh needs X11 tools (xdotool, xwininfo, send)
# and stays Linux/macOS only.
#
# Without SMOKE_WORKER, documents open and render in the viewer process: LEANPDF_VIEWER_WORKER=0 and
# LEANPDF_VIEWER_TEST_FALLBACK=1, which gives `viewer-test` the in-process operations of `viewer-dev`
# (task 29.9; the released viewer opens nothing without a worker). With SMOKE_WORKER=1, the viewer
# uses the worker.exe next to it, and the run fails if a page was rendered in the viewer's process
# or the document worker stopped (task 20.7b). Then also case 29.9: a document that stalls while it
# opens (LEANPDF_VIEWER_SMOKE_MODE=opening).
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
if [ "${SMOKE_WORKER:-0}" = 1 ]; then unset LEANPDF_VIEWER_WORKER; [ -x "$bin/worker.exe" ] || { echo "viewer-smoke-windows: $bin/worker.exe not found" >&2; exit 1; }; else export LEANPDF_VIEWER_WORKER=0 LEANPDF_VIEWER_TEST_FALLBACK=1; fi
rc=0
LEANPDF_VIEWER_VIEW=single LEANPDF_VIEWER_SMOKE="$wwork/out" \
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
grep -q '^title: two.pdf - page 2/2 - LeanPDF$' "$work/state.txt" \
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

# Case 28.16: files dropped on the window. The viewer writes a line `ok NAME` or `FAIL NAME: DETAIL`
# for each of its own checks into drop.txt, leaves the file `up`, and goes on until the file `dragged`
# exists; meanwhile it rewrites `seen` (COUNT|FILE|STATUS), which wm-dropfiles.py reads.
mkdir -p "$work/drop"
"$py" -I "$here/viewer-smoke-pdf.py" "$wwork/drop/doc.pdf"
"$py" -I -c 'import shutil, sys; d = sys.argv[1]; shutil.copy(d + "/doc.pdf", d + "/x \u00e9\u4e2d.PDF")' "$wwork/drop"
printf 'text' > "$work/drop/none.txt"
LEANPDF_VIEWER_VIEW=single LEANPDF_VIEWER_SMOKE="$wwork/drop" LEANPDF_VIEWER_SMOKE_MODE=drop \
  timeout 240 "$viewer" "$wwork/drop/doc.pdf" > "$work/drop-stdout.txt" 2> "$work/drop-stderr.txt" &
drop_pid=$!
for _ in $(seq 1200); do
  if [ -e "$work/drop/up" ] || ! kill -0 "$drop_pid" 2>/dev/null; then break; fi
  sleep 0.1
done
# dropfiles WHAT PATTERN FILE...: one drop; the arguments reach Python as they are.
dropfiles() {
  local what="$1"; shift
  if MSYS2_ARG_CONV_EXCL='*' "$py" -I "$(cygpath -m "$here/wm-dropfiles.py")" "$wwork/drop/seen" "$@"; then
    echo "ok $what"
  else
    echo "FAIL: WM_DROPFILES: $what" >&2; fail=1
  fi
}
if [ -e "$work/drop/up" ]; then
  dropfiles "several files: the PDF opens" \
    '^[0-9]+\|x \u00e9\u4e2d\.PDF\|.*; opened x \u00e9\u4e2d\.PDF; 2 other files ignored\s*$' \
    "$wwork/drop/none.txt" "$wwork/drop/x \\u00e9\\u4e2d.PDF" "$wwork/drop/doc.pdf"
  dropfiles "a text file: refused" \
    '^[0-9]+\|x \u00e9\u4e2d\.PDF\|cannot open none\.txt: not a PDF file\s*$' "$wwork/drop/none.txt"
  dropfiles "one PDF opens" '^[0-9]+\|doc\.pdf\|.*doc\.pdf: ' "$wwork/drop/doc.pdf"
else
  echo "FAIL: the drop run did not reach the drags" >&2; fail=1
fi
: > "$work/drop/dragged"
rc=0; wait "$drop_pid" || rc=$?
echo "=== drop run: viewer-test exit code: $rc"
cat "$work/drop-stdout.txt" "$work/drop-stderr.txt"
if [ "$rc" -ne 0 ]; then echo "FAIL: the drop run exited with $rc" >&2; fail=1; fi
if grep -h 'Tcl error' "$work/drop-stdout.txt" "$work/drop-stderr.txt"; then
  echo "FAIL: the drop run printed Tcl errors" >&2; fail=1
fi
grep -q 'monitor refusals 0 forged refused' "$work/drop-stderr.txt" \
  || { echo "FAIL: the drop run's monitor refused something" >&2; fail=1; }
touch "$work/drop/drop.txt"
tr -d '\r' < "$work/drop/drop.txt" > "$work/drop.txt"
cat "$work/drop.txt"
if grep -vE '^(ok .*|done)$' "$work/drop.txt" >&2; then echo "FAIL: dropped files" >&2; fail=1; fi
[ "$(tail -n 1 "$work/drop.txt")" = done ] || { echo "FAIL: the drop run did not reach its end" >&2; fail=1; }

# Case 28.18: external links. The program opens no real address: `viewer-test` starts only the
# stand-in LEANPDF_SMOKE_OPENER names, here itself, which adds the address to opened.txt. So
# ShellExecuteW is compiled and linked here but not called.
mkdir -p "$work/links"
"$py" -I "$here/viewer-smoke-pdf.py" "$wwork/links/doc.pdf"
rc=0
LEANPDF_SMOKE_OPENER="$(cygpath -m "$viewer")" LEANPDF_VIEWER_VIEW=single \
  LEANPDF_VIEWER_SMOKE="$wwork/links" LEANPDF_VIEWER_SMOKE_MODE=links \
  timeout 240 "$viewer" "$wwork/links/doc.pdf" > "$work/links-stdout.txt" 2> "$work/links-stderr.txt" || rc=$?
echo "=== links run: viewer-test exit code: $rc"
cat "$work/links-stdout.txt" "$work/links-stderr.txt"
if [ "$rc" -ne 0 ]; then echo "FAIL: the links run exited with $rc" >&2; fail=1; fi
if grep -h 'Tcl error' "$work/links-stdout.txt" "$work/links-stderr.txt"; then
  echo "FAIL: the links run printed Tcl errors" >&2; fail=1
fi
grep -q 'monitor refusals 0 forged refused' "$work/links-stderr.txt" \
  || { echo "FAIL: the links run's monitor refused something" >&2; fail=1; }
touch "$work/links/links.txt"
tr -d '\r' < "$work/links/links.txt" > "$work/links.txt"
cat "$work/links.txt"
if grep -vE '^(ok .*|done)$' "$work/links.txt" >&2; then echo "FAIL: external links" >&2; fail=1; fi
[ "$(tail -n 1 "$work/links.txt")" = done ] || { echo "FAIL: the links run did not reach its end" >&2; fail=1; }

# Case 29.9: opening through the document worker. A stalled open ends at the deadline (4 s) with a
# message while the window goes on (a 10 ms heartbeat; 1 s is allowed here, 250 ms in
# viewer-smoke.sh), and the next file opens, at once when the other one still stalls.
cases="1, 1a, 28.16 and 28.18"
if [ "${SMOKE_WORKER:-0}" = 1 ]; then
  cases="1, 1a, 28.16, 28.18 and 29.9"
  mkdir -p "$work/opening"
  for f in stall next att a b; do cp "$work/two.pdf" "$work/opening/$f.pdf"; done
  printf 'this is not a PDF\n' > "$work/opening/garbage.pdf"
  cp "$here/../TEST/adversarial/wide-dict.pdf" "$work/opening/wide.pdf"
  cp "$here/../TEST/adversarial/long-path.pdf" "$work/opening/long.pdf"
  rc=0
  LEANPDF_WORKER_DEADLINE_MS=4000 LEANPDF_VIEWER_VIEW=single LEANPDF_VIEWER_SMOKE="$wwork/opening" \
    LEANPDF_VIEWER_SMOKE_MODE=opening timeout 240 "$viewer" "$wwork/two.pdf" \
    > "$work/opening-stdout.txt" 2> "$work/opening-stderr.txt" || rc=$?
  echo "=== opening run: viewer-test exit code: $rc"
  cat "$work/opening-stdout.txt" "$work/opening-stderr.txt"
  if [ "$rc" -ne 0 ]; then echo "FAIL: the opening run exited with $rc" >&2; fail=1; fi
  if grep -h 'Tcl error' "$work/opening-stdout.txt" "$work/opening-stderr.txt"; then
    echo "FAIL: the opening run printed Tcl errors" >&2; fail=1
  fi
  touch "$work/opening/opening.txt"
  tr -d '\r' < "$work/opening/opening.txt" > "$work/opening.txt"
  cat "$work/opening.txt"
  "$py" -I -c '
import re, sys
v = dict(l.split(": ", 1) for l in open(sys.argv[1], encoding="utf-8").read().splitlines() if ": " in l)
errs = []
def need(cond, msg):
    if not cond: errs.append(msg)
def num(k, rx):
    m = re.search(rx, v.get(k, ""))
    return int(m.group(1)) if m else -1
if "error" in v: errs.append("smoke step failed: %s" % v["error"])
for p in ["stall", "facts"]:
    need(v.get(p, "").startswith("doc false ") and num(p, r"elapsed-ms (\d+)") >= 4000, "%s: %r" % (p, v.get(p)))
    need("cannot open: the document took too long" in v.get(p + "-status", ""), "%s: %r" % (p, v.get(p + "-status")))
for p in ["next", "b", "wide", "long"]:
    need(re.match(r"doc true pages [1-9]\d* image ", v.get(p, "")), "%s: %r" % (p, v.get(p)))
for p in ["stall", "facts", "next", "b", "wide", "long"]:
    need(0 <= num(p, r"max-gap-ms (\d+)") < 1000 and "parsed false" in v.get(p, ""), "%s: %r" % (p, v.get(p)))
need(num("b", r"timeouts (\d+)") == 2, "b waited for a: %r" % v.get("b"))
for e in errs: print("FAIL: opening: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$(cygpath -m "$work/opening.txt")" || fail=1
  [ "$(tail -n 1 "$work/opening.txt")" = done ] || { echo "FAIL: the opening run did not reach its end" >&2; fail=1; }
fi

if [ "$fail" = 0 ]; then echo "viewer-smoke-windows: cases $cases passed"; else echo "viewer-smoke-windows: FAILED" >&2; fi
exit "$fail"
