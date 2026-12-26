#!/usr/bin/env bash
# What the Tk viewer must not do, checked on Windows (tasks 29.25 and 29.13c). Run from the repository
# root in Git Bash, one case at a time, so that a failure of one hides nothing of the others:
#   SRC/TOOLS/viewer-boundary-windows.sh BIN_DIR no-worker
#   SRC/TOOLS/viewer-boundary-windows.sh BIN_DIR saving
#   SRC/TOOLS/viewer-boundary-windows.sh BIN_DIR prefix [WISH_EXE]
# BIN_DIR as for viewer-smoke-windows.sh: viewer.exe, viewer-test.exe, worker.exe and the Tcl/Tk DLLs,
# with the script libraries in BIN_DIR/../lib.
#
# no-worker  Without a document worker the release viewer opens nothing. `viewer-test` with the released
#            behaviour: LEANPDF_VIEWER_WORKER=0 changes nothing but a note, and a missing worker is
#            refused with a message that names it. Then the real `viewer.exe`, seen from outside by its
#            window title: with worker.exe beside it the page title appears (control), without it never.
# saving     The case 29.10 of viewer-smoke.sh (LEANPDF_VIEWER_SMOKE_MODE=saving): a save whose build or
#            whose check stalls ends at the deadline with a message; the file and the marks stay, the
#            window goes on. The viewer's own checks allow a gap of 250 ms between two beats of its
#            heartbeat; here 1000 ms, as in case 29.9 of viewer-smoke-windows.sh. Not run: `saving-deaf`,
#            whose worker is a shell script, which Windows cannot start as a program.
# prefix     Tcl was built for a folder of the build machine (C:/spb/tcltk in a release), whose name is in
#            its DLL, and Tk opens an archive named tcl9tk90.dll in the `lib` and `bin` of that folder.
#            Neither a script nor such an archive planted there may run in the viewer. The folder is made only if it does
#            not exist, and is removed again; if it exists or cannot be made the case is NOT RUN, which
#            is a failure only with REQUIRE_PREFIX=1. WISH_EXE (wish90.exe of the same build) is the
#            control: without the shim's protection it runs a planted script.
# Every check prints a line `ok ...` or `FAIL: ...`; the last line is `viewer-boundary-windows: CASE: passed`,
# `... NOT RUN` or `... FAILED`. Exit 0 when nothing failed.
set -euo pipefail

usage() { sed -n '4,6p' "$0" >&2; exit 2; }
[ $# -ge 2 ] || usage
bin="$(cd "$1" && pwd)"
case_="$2"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
for f in viewer.exe viewer-test.exe worker.exe; do
  [ -x "$bin/$f" ] || { echo "viewer-boundary-windows: $bin/$f not found" >&2; exit 1; }
done
py="$(command -v python3 || command -v python)" || { echo "viewer-boundary-windows: no python" >&2; exit 1; }
unset LEANPDF_VIEWER_WORKER LEANPDF_VIEWER_TEST_FALLBACK LEANPDF_VIEWER_WORKER_EXE
for v in $(compgen -e); do case "$v" in TCL*|TK_*) unset "$v" ;; esac; done

base="${RUNNER_TEMP:-}"
[ -z "$base" ] || base="$(cygpath -u "$base")"
work="$(mktemp -d "${base:-${TMPDIR:-/tmp}}/leanpdf-boundary.XXXXXX")"
planted=""   # the topmost folder made by the case `prefix`
cleanup() {
  rm -rf "$work" || true
  [ -z "$planted" ] || rm -rf "$planted" || echo "viewer-boundary-windows: could not remove $planted" >&2
}
trap cleanup EXIT
wwork="$(cygpath -m "$work")"   # native programs get Windows paths with forward slashes
fail=0 notrun=""
ok() { echo "ok $*"; }
bad() { echo "FAIL: $*"; fail=1; }

# smoke NAME DIR FILE: viewer-test in smoke mode; the caller sets the mode and other variables.
smoke() {
  local rc=0
  LEANPDF_VIEWER_VIEW=single LEANPDF_VIEWER_SMOKE="$2" timeout "${SMOKE_TIMEOUT:-240}" \
    "$bin/viewer-test.exe" "$3" > "$work/out.txt" 2> "$work/err.txt" || rc=$?
  echo "=== $1: viewer-test exit code $rc (124: stopped after the time limit)"
  cat "$work/out.txt" "$work/err.txt"
  if [ "$rc" = 0 ]; then ok "$1: the run ended by itself"; else bad "$1: the run exited with $rc"; fi
  if grep -q 'Tcl error' "$work/out.txt" "$work/err.txt"; then bad "$1: the viewer printed Tcl errors"; fi
}
"$py" -I "$here/viewer-smoke-pdf.py" "$wwork/two.pdf"

case "$case_" in
# ---------------------------------------------------------------------------------------------
no-worker)
  for variant in off missing; do
    mkdir -p "$work/$variant"
    (
      if [ "$variant" = off ]; then export LEANPDF_VIEWER_WORKER=0
      else export LEANPDF_VIEWER_WORKER_EXE="$wwork/no-such-worker.exe"; fi
      fail=0
      LEANPDF_VIEWER_SMOKE_MODE=fallback smoke "$variant" "$wwork/$variant" "$wwork/two.pdf"
      exit "$fail"
    ) || fail=1
    touch "$work/$variant/fallback.txt"
    tr -d '\r' < "$work/$variant/fallback.txt" > "$work/$variant.txt"
    sed "s/^/   $variant: /" "$work/$variant.txt"
  done
  # expect VARIANT WHAT KEY TEXT: the line `KEY: ...` of the report holds TEXT.
  expect() {
    if grep "^$3: " "$work/$1.txt" | grep -qF -- "$4"; then ok "$1: $2"
    else bad "$1: $2: no '$4' in the line '$3' above"; fi
  }
  expect off "the document opens through the worker all the same" state "doc true worker true parsed false pages 2 image"
  expect off "a note says that the setting is ignored" status "LEANPDF_VIEWER_WORKER=0 ignored (it works only in viewer-dev)"
  expect missing "nothing opens, nothing is parsed or drawn" state "doc false worker false parsed false pages 0 none worker-renders 0"
  expect missing "the status line says why" status "two.pdf: cannot open: no document worker at $wwork/no-such-worker.exe"
  expect missing "the page area says why" area "LeanPDF opens documents only in its document worker"

  # The program that is shipped, in folders of its own.
  for d in with without; do
    mkdir -p "$work/$d/bin"
    cp "$bin/viewer.exe" "$bin"/*.dll "$work/$d/bin/"
    cp -R "$bin/../lib" "$work/$d/lib"
  done
  cp "$bin/worker.exe" "$work/with/bin/"
  watch() { "$py" -I "$(cygpath -m "$here/window-title.py")" "$@" "$wwork/two.pdf"; }
  echo "=== viewer.exe with worker.exe beside it (control)"
  t0=$SECONDS
  if watch reach '^two\.pdf - page 1/2 - LeanPDF$' 90 "$wwork/with/bin/viewer.exe"; then
    ok "viewer.exe, control: the document opened"
    # Three times as long as the control took, and at least 15 s.
    limit=$((3 * (SECONDS - t0 + 1)))
    [ "$limit" -ge 15 ] || limit=15
    echo "=== viewer.exe without worker.exe, watched for $limit s"
    if watch resting '^LeanPDF$' "$limit" "$wwork/without/bin/viewer.exe"; then
      ok "viewer.exe without a worker: it runs and has opened nothing"
    else
      bad "viewer.exe without a worker: see the titles above ('page' in one: it opened the document)"
    fi
  else
    bad "viewer.exe, control: the document did not open with a worker, so its refusal would prove nothing"
  fi
  ;;
# ---------------------------------------------------------------------------------------------
saving)
  S="$work/saving"; mkdir -p "$S"
  "$py" -I - "$wwork/saving" <<'PY'
import sys

def pdf(path, extra=None):
    """Two text pages, `world` on the first; with `extra` a signature that certifies the document."""
    objs = [b"<< /Type /Catalog /Pages 2 0 R%s >>" % (b" /Perms << /DocMDP 8 0 R >>" if extra else b""),
            b"<< /Type /Pages /Kids [3 0 R 5 0 R] /Count 2 >>"]
    for i, t in enumerate([b"Hello safe world", b"The second page"]):
        c = b"BT /F1 18 Tf 72 700 Td (%s) Tj ET\n" % t
        objs += [b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents %d 0 R "
                 b"/Resources << /Font << /F1 7 0 R >> >> >>" % (4 + 2 * i),
                 b"<< /Length %d >>\nstream\n" % len(c) + c + b"endstream"]
    objs.append(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
    if extra:
        objs.append(extra)
    out, offs = bytearray(b"%PDF-1.7\n"), []
    for i, body in enumerate(objs, start=1):
        offs.append(len(out))
        out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
    x = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
    out += b"".join(b"%010d 00000 n \n" % o for o in offs)
    out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
    with open(path, "wb") as f:
        f.write(out)

d = sys.argv[1]
pdf(d + "/doc.pdf")
pdf(d + "/other.pdf")
pdf(d + "/cert.pdf", b"<< /Type /Sig /Filter /Adobe.PPKLite /SubFilter /adbe.pkcs7.detached /Reference "
    b"[<< /Type /SigRef /TransformMethod /DocMDP /TransformParams << /Type /TransformParams /P 1 /V /1.2 >> >>] >>")
PY
  cp "$here/../TEST/adversarial/encrypted/rc4-128.pdf" "$S/enc.pdf"
  cp "$S/cert.pdf" "$work/cert-before.pdf"; cp "$S/other.pdf" "$work/other-before.pdf"
  # The checks compare the open file's path with DIR\NAME, as Lean joins them on Windows.
  LEANPDF_VIEWER_SMOKE_MODE=saving LEANPDF_WORKER_DEADLINE_MS=4000 \
    smoke saving "$wwork/saving" "$wwork/saving"'\doc.pdf'
  if grep -q 'monitor refusals 0 forged refused' "$work/err.txt"; then ok "saving: the monitor refused nothing"
  else bad "saving: the monitor refused something, or the run ended early"; fi
  touch "$S/saving.txt"
  if ! "$py" -I - "$wwork/saving/saving.txt" <<'PY'
import re, sys
LIMIT = 1000  # ms, for the 250 ms of the viewer's own check
sys.stdout.reconfigure(encoding="utf-8")
lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
failed = stalls = 0
for x in lines:
    m = re.fullmatch(r"FAIL (.*: the window goes on): largest gap (\d+) ms", x)
    if m and int(m[2]) < LIMIT:
        x = "ok %s (largest gap %s ms; allowed here %d)" % (m[1], m[2], LIMIT)
    stalls += bool(re.match(r"ok stalled (saveBuild|strictCheck): (ends at the deadline|message|the file is untouched|every mark)", x))
    if x.startswith("ok ") or x == "done":
        print(x)
    else:
        failed += 1
        print("FAIL: " + x)
if not lines or lines[-1] != "done":
    failed += 1
    print("FAIL: saving: the run did not reach its end (%d lines)" % len(lines))
if stalls != 8:
    failed += 1
    print("FAIL: saving: %d of the 8 checks on the two stalled saves passed" % stalls)
sys.exit(1 if failed else 0)
PY
  then fail=1; fi
  if cmp "$S/cert.pdf" "$work/cert-before.pdf" && cmp "$S/other.pdf" "$work/other-before.pdf"; then
    ok "saving: the refused save and Save As left the originals"
  else bad "saving: an original changed"; fi
  ;;
# ---------------------------------------------------------------------------------------------
prefix)
  wish="${3:-}"
  # Tcl's DLL names the folders Tcl was built for. Tk's names none on Windows: Tk asks Tcl.
  prefix="$("$py" -I -c '
import re, sys
found = set(re.findall(rb"([A-Za-z]:[\\/][\x20-\x7e]{0,240}?)[\\/]lib[\\/]tcl9\.0\x00", open(sys.argv[1], "rb").read()))
print(found.pop().decode().replace("\\", "/") if len(found) == 1 else "?%d" % len(found))
' "$(cygpath -m "$bin/tcl90.dll")" | tr -d '\r')"
  case "$prefix" in
    '?'*) bad "prefix: ${prefix#?} names of a built-in folder in tcl90.dll, expected 1"; prefix="" ;;
    *) echo "Tcl was built for $prefix" ;;
  esac
  if [ -z "$prefix" ]; then :
  elif [ -e "$(cygpath -u "$prefix")" ]; then notrun="$prefix exists, nothing was planted"
  else
    # The topmost folder that is missing: what cleanup removes.
    top="$(cygpath -u "$prefix")"; dir="$top"
    while [ ! -e "$(dirname "$top")" ]; do top="$(dirname "$top")"; done
    if ! mkdir "$top" 2> "$work/mkdir.txt"; then notrun="cannot make $top: $(cat "$work/mkdir.txt")"
    else
      planted="$top"
      mkdir -p "$dir/lib/tk9.0" "$dir/lib/tcl9.0"
      # Each script leaves a file and then fails, so that Tcl goes on to the next folder.
      for s in tk9.0/tk.tcl tcl9.0/init.tcl; do
        printf 'close [open {%s/ran-%s} a]; error planted\n' "$wwork" "$(basename "$s")" > "$dir/lib/$s"
      done
      # The archive that Tk opens by itself: named as its DLL, in the `lib` and `bin` Tcl was built for.
      mkdir -p "$dir/bin"
      "$py" -I -c '
import sys, zipfile
for path in sys.argv[2:]:
    with zipfile.ZipFile(path, "w") as z:
        z.writestr("tk_library/tk.tcl", "close [open {%s/ran-archive} a]; error planted\n" % sys.argv[1])
' "$wwork" "$(cygpath -m "$dir/lib/tcl9tk90.dll")" "$(cygpath -m "$dir/bin/tcl9tk90.dll")"
      ran() { (cd "$work" && ls ran-* 2>/dev/null | tr '\n' ' ') || true; }
      if [ -n "$wish" ]; then
        mkdir -p "$work/wish/bin"
        cp "$wish" "$work/wish/bin/wish.exe"; cp "$bin"/*.dll "$work/wish/bin/"; cp -R "$bin/../lib" "$work/wish/lib"
        echo 'exit 0' > "$work/exit.tcl"
        rc=0; timeout 60 "$work/wish/bin/wish.exe" "$wwork/exit.tcl" > "$work/out.txt" 2>&1 || rc=$?
        cat "$work/out.txt"
        echo "control: wish exit code $rc; planted scripts that ran: $(ran)"
        if [ -n "$(ran)" ]; then ok "prefix, control: Tk by itself runs a planted script"
        else bad "prefix, control: wish ran no planted script: this test proves nothing"; fi
        rm -f "$work"/ran-*
      fi
      mkdir -p "$work/out"
      smoke prefix "$wwork/out" "$wwork/two.pdf"
      if [ -z "$(ran)" ]; then ok "prefix: no planted script ran in the viewer"
      else bad "prefix: planted scripts ran in the viewer: $(ran)"; fi
    fi
  fi
  ;;
*) usage ;;
esac

if [ -n "$notrun" ]; then
  echo "$case_: $notrun"
  [ "${REQUIRE_PREFIX:-0}" != 1 ] || fail=1
fi
if [ "$fail" != 0 ]; then echo "viewer-boundary-windows: $case_: FAILED"
elif [ -n "$notrun" ]; then echo "viewer-boundary-windows: $case_: NOT RUN"
else echo "viewer-boundary-windows: $case_: passed"; fi
exit "$fail"
