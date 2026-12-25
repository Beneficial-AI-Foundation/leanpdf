#!/usr/bin/env bash
# A failed assertion must end the process, never read its answer from stdin (Phase 29, task
# 29.3; from the old branch's tasks 13.62 and 13.65). Run from anywhere:
#   SRC/TOOLS/assert-abort-test.sh [--no-build] [--require OBJECT]...
#
# The Lean runtime's lean_notify_assert (what lean.h's own `assert` calls when NDEBUG is off)
# prints "(C)ontinue, (A)bort/exit, (S)top/trap" and reads the answer from stdin; in the worker
# stdin is the request pipe. SRC/NATIVE/c/leanpdf_assert.h replaces that `assert` with a
# non-interactive abort. Checked here:
#   1. scan        no object file of ours contains the name lean_notify_assert: every object
#                  under .lake/build and .lake/packages/*/.lake/build (our C, the C Lean
#                  generates for our modules and the decoders') and SRC/NATIVE/macos/build. The
#                  executables themselves always define it (the Lean runtime does), so the
#                  objects are the place to look. --require fails the scan when the named
#                  object (e.g. tk_shim.o) is not among them.
#   2. glue        Linux: the macOS glue (SRC/NATIVE/macos/leanpdf_*.c) compiled here against a
#                  stand-in for libdispatch, and scanned. On macOS step 1 sees the real objects.
#   3. abort       every platform: a small program that includes leanpdf_assert.h and fails an
#                  assert, with 64 `C` bytes on stdin, must abort with all 64 unread.
#      control     the same program with lean.h's assert must continue. If it does not, the
#                  test would prove nothing, so that is a failure.
#   4. worker      Linux only (-Wl,--wrap, seccomp): the same two runs in a copy of the
#                  production `worker`, the assert failing right after the real confinement and
#                  before the first read; it must die of SIGABRT.
# Exit status 0 when every check passed, 1 otherwise, 2 on a usage or setup error. Work files
# and logs: .lake/assert-abort. C compiler: $CC, else cc; on Windows (Git Bash) the clang of the
# MSYS2 CLANG64 environment $LEANPDF_CLANG64, as in lakefile.lean.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"   # SRC/TOOLS -> the repository root
cd "$repo"

build=1
require=()
while [ $# -gt 0 ]; do
  case "$1" in
    --no-build) build=0 ;;
    --require) shift; require+=("${1:?--require needs an object name}") ;;
    *) echo "usage: $0 [--no-build] [--require OBJECT]..." >&2; exit 2 ;;
  esac
  shift
done
[ "$build" = 0 ] || lake build worker worker-probe

os="$(uname -s)"
exe=""
prefix="$(lean --print-prefix | tr -d '\r')"
cc=("${CC:-cc}")
cflags=(-O2 -Wall -Wextra)
case "$os" in
  MINGW*|MSYS*|CYGWIN*)
    os=Windows; exe=.exe
    repo="$(cygpath -m "$repo")"; prefix="$(cygpath -m "$prefix")"
    cc=("$(cygpath -u "${LEANPDF_CLANG64:-C:/msys64/clang64}")/bin/clang.exe" --target=x86_64-w64-windows-gnu)
    ;;
  *) cflags+=(-fPIC -fstack-protector-strong -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2) ;;
esac
cflags+=(-Wformat -Wformat-security -I "$prefix/include")

out=.lake/assert-abort   # relative: the same path for Git Bash and for Windows programs
rm -rf "$out"
mkdir -p "$out"
failed=()

# has_notify FILE: the object names the runtime's interactive handler. A search for the name
# in the file works for ELF, Mach-O and COFF without nm; step 3 checks that it finds it.
has_notify() { LC_ALL=C grep -qaF lean_notify_assert "$1"; }

# ------------------------------------------------------------------------------------ 1. scan
echo "== 1. scan: objects of this checkout ($os)"
dirs=(.lake/build)
for d in .lake/packages/*/.lake/build SRC/NATIVE/macos/build; do [ ! -d "$d" ] || dirs+=("$d"); done
find "${dirs[@]}" -type f \( -name '*.o' -o -name '*.o.export' -o -name '*.o.noexport' \) > "$out/objects.txt"
grep -v '/ir/' "$out/objects.txt" | sed 's/^/   our C: /' || true
nobj="$(wc -l < "$out/objects.txt" | tr -d ' ')"
tr '\n' '\0' < "$out/objects.txt" | LC_ALL=C xargs -0 grep -laF lean_notify_assert > "$out/bad.txt" || true
sed 's/^/   references lean_notify_assert: /' "$out/bad.txt"
echo "   $nobj objects, $(wc -l < "$out/bad.txt" | tr -d ' ') referencing lean_notify_assert"
[ ! -s "$out/bad.txt" ] || failed+=(scan)
for r in worker_sandbox.o ${require[@]+"${require[@]}"}; do
  grep -qF "/$r" "$out/objects.txt" || { echo "   missing: $r was not built"; failed+=("scan-missing-$r"); }
done

# ------------------------------------------------------------------------------------ 2. glue
if [ "$os" = Linux ]; then
  echo "== 2. glue: SRC/NATIVE/macos/leanpdf_*.c compiled here"
  for src in SRC/NATIVE/macos/leanpdf_*.c; do
    o="$out/$(basename "$src" .c).o"
    if ! "${cc[@]}" "${cflags[@]}" -I SRC/NATIVE/macos/tests/linux -I SRC/NATIVE/macos -c "$src" -o "$o"; then
      echo "   FAIL: $src does not compile"; failed+=(glue-build)
    elif has_notify "$o"; then
      echo "   references lean_notify_assert: $src"; failed+=(glue)
    else
      echo "   ok: $src"
    fi
  done
else
  echo "== 2. glue: skipped (Linux only; on macOS step 1 scans SRC/NATIVE/macos/build)"
fi

# ----------------------------------------------------------------------- 3. abort and control
# probe FORM VARIANT [FLAG...]: compile the probe into $out/FORM-VARIANT.o.
probe() {
  local o="$out/$1-$2.o" v="$2"
  shift 2
  "${cc[@]}" "${cflags[@]}" "$@" -c SRC/TOOLS/assert-abort-probe.c -o "$o"
  if [ "$v" = plain ] && ! has_notify "$o"; then
    echo "   FAIL: the scan does not find lean_notify_assert in $o, which uses it"; failed+=(scan-blind)
  elif [ "$v" = fixed ] && has_notify "$o"; then
    echo "   FAIL: $o references lean_notify_assert"; failed+=(probe)
  fi
}
echo "== 3. abort and control: a program with a failing assert, 64 'C' bytes on stdin"
probe alone fixed -DLEANPDF_ASSERT_STANDALONE
probe alone plain -DLEANPDF_ASSERT_STANDALONE -DLEANPDF_PLAIN_LEAN_ASSERT
for v in fixed plain; do
  leanc "$out/alone-$v.o" -o "$out/alone-$v$exe"
  # The program and then wc read the same pipe: wc counts what the program left.
  printf '%064d' 0 | tr 0 C | {
    rc=0
    if [ "$os" = Windows ]; then  # Git Bash keeps only 8 bits of a status; Python shows all 32
      rc="$(python -I -c 'import subprocess, sys
r = subprocess.run([sys.argv[1]], stdout=open(sys.argv[2], "wb"), stderr=open(sys.argv[3], "wb"))
print("0x%X" % (r.returncode & 0xFFFFFFFF))' "$out/alone-$v$exe" "$out/alone-$v.out" "$out/alone-$v.err" | tr -d '\r')"
    else
      (ulimit -c 0 2>/dev/null || true; exec "$out/alone-$v$exe") > "$out/alone-$v.out" 2> "$out/alone-$v.err" || rc=$?
    fi
    echo "$rc" > "$out/alone-$v.rc"
    wc -c | tr -d ' \r' > "$out/alone-$v.left"
  } 2>/dev/null
  rc="$(cat "$out/alone-$v.rc")"; left="$(cat "$out/alone-$v.left")"
  continued=no; ! grep -q CONTINUED "$out/alone-$v.err" || continued=yes
  line="exit $rc; $left/64 bytes left unread; continued: $continued"
  # abort(): 128 + SIGABRT; on Windows a fast-fail exception (UCRT) or status 3.
  aborted=no
  case "$os:$rc" in Windows:0x3|Windows:0xC0000409) aborted=yes ;; Windows:*) ;; *:134) aborted=yes ;; esac
  if [ "$v" = fixed ]; then
    if [ "$aborted" = yes ] && [ "$left" = 64 ] && [ "$continued" = no ] \
        && grep -q 'LEAN ASSERTION VIOLATION' "$out/alone-$v.err"; then
      echo "   ok (abort): $line"
    else
      echo "   FAIL (abort): $line"; cat "$out/alone-$v.err"; failed+=(abort)
    fi
  elif [ "$continued" = yes ] && [ "$left" -lt 64 ]; then
    echo "   ok (control, lean.h's assert): $line"
  else
    echo "   FAIL (control): $line; the test proves nothing"; cat "$out/alone-$v.err"; failed+=(control)
  fi
done

# ---------------------------------------------------------------------------------- 4. worker
if [ "$os" = Linux ]; then
  echo "== 4. worker: confined, failing assert before the first read, 64 'C' bytes on stdin"
  [ -f .lake/build/bin/worker.rsp ] || { echo "no .lake/build/bin/worker.rsp (run without --no-build)" >&2; exit 2; }
  probe worker fixed
  probe worker plain -DLEANPDF_PLAIN_LEAN_ASSERT
  for v in fixed plain; do
    # The production worker's own link line, plus the probe around leanpdf_worker_confine.
    leanc -o "$out/worker-$v" @.lake/build/bin/worker.rsp "$out/worker-$v.o" \
      -Wl,--wrap=leanpdf_worker_confine
    expect=abort; [ "$v" = fixed ] || expect=continue
    # Started as the client starts the worker: empty environment, cwd /.
    printf '   '
    python3 -I "$here/assert-stdin-check.py" --expect "$expect" --empty-env --cwd / \
      --log "$out/worker-$v.log" -- "$repo/$out/worker-$v" || failed+=("worker-$expect")
  done
else
  echo "== 4. worker: skipped (Linux only: -Wl,--wrap and the seccomp worker)"
fi

if [ "${#failed[@]}" = 0 ]; then
  echo "assert-abort-test: PASS"
else
  echo "assert-abort-test: FAIL: ${failed[*]} (files in $out)"
  exit 1
fi
