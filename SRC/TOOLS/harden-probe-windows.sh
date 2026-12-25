#!/usr/bin/env bash
# Which hardening flags of our C can be used on Windows (task 29.25; `hardenFlags` in lakefile.lean)?
# Our C is compiled there by MSYS2 CLANG64's clang and linked by Lean's own clang and lld, with the
# libraries of the Lean toolchain. Run from the repository root in Git Bash after `lake build`:
#   SRC/TOOLS/harden-probe-windows.sh
#
#   1. programs  a small program (harden-probe-windows.c) with each set of flags, linked by `leanc`: it must
#                link, run, and end at an overflow of the kind the flags are for. Without flags (control)
#                the overflow of `fortify` must go unnoticed, else the test proves nothing.
#   2. worker    SRC/NATIVE/c/worker_sandbox.c with every set that passed, linked into a copy of
#                `worker-probe` with that program's own link line; the copy must pass every confinement
#                probe, as SRC/TOOLS/worker-confinement-test.sh asks of the real one.
#   3. image     what the linker already gives worker.exe: random addresses, no executable data (printed).
# The last lines say what to write into `hardenFlags`. Exit 0 when both sets of flags passed 1 and 2; 1
# otherwise, after the errors of the compiler and the linker. Work files: .lake/harden-probe.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

prefix="$(cygpath -m "$(lean --print-prefix | tr -d '\r')")"
cc="$(cygpath -u "${LEANPDF_CLANG64:-C:/msys64/clang64}")/bin/clang.exe"
py="$(command -v python3 || command -v python)" || { echo "harden-probe: no python" >&2; exit 1; }
bin=.lake/build/bin out=.lake/harden-probe
rsp="$bin/worker-probe.exe.rsp"; [ -f "$rsp" ] || rsp="$bin/worker-probe.rsp"
for f in "$cc" "$bin/worker-probe.exe" "$rsp"; do
  [ -e "$f" ] || { echo "harden-probe: $f is missing (run lake build first)" >&2; exit 1; }
done
rm -rf "$out"; mkdir -p "$out"
base=(--target=x86_64-w64-windows-gnu -O2 -Wall -Wextra -Wformat -Wformat-security)
stack=(-fstack-protector-strong)
fortify=(-U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2)
"$cc" --version | head -1

# run NAME PROGRAM ARG...: the exit status goes to $rc, the output to $out/NAME.txt.
run() {
  local name="$1"; shift
  rc=0; timeout 60 "$@" > "$out/$name.txt" 2>&1 < /dev/null || rc=$?
  echo "   $name: status $rc: $(tr -d '\r' < "$out/$name.txt" | head -c 200 | tr '\n' ' ')"
}
# build NAME FLAG...: the small program with those flags.
build() {
  local name="$1"; shift
  if ! "$cc" "${base[@]}" "$@" -c SRC/TOOLS/harden-probe-windows.c -o "$out/$name.o" 2> "$out/$name.err"; then
    echo "   $name: does not compile"; head -20 "$out/$name.err"; return 1
  elif ! leanc "$out/$name.o" -o "$out/$name.exe" > "$out/$name.err" 2>&1; then
    echo "   $name: does not link with Lean's libraries"; head -20 "$out/$name.err"; return 1
  fi
}

echo "== 1. programs"
good=()
if ! build plain -fno-stack-protector -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0; then echo "harden-probe: FAIL: the program does not build without any flag"; exit 1; fi
run plain-ok "$out/plain.exe" ok
[ "$rc" = 0 ] || { echo "harden-probe: FAIL: the program does not run without any flag"; exit 1; }
run plain-fortify "$out/plain.exe" fortify
control=1; grep -q SURVIVED "$out/plain-fortify.txt" || control=0
for set in stack fortify; do
  flags=("${stack[@]}"); [ "$set" = stack ] || flags=("${fortify[@]}")
  build "$set" "${flags[@]}" || continue
  run "$set-ok" "$out/$set.exe" ok
  [ "$rc" = 0 ] || { echo "   $set: the program with these flags does not run"; continue; }
  run "$set-overflow" "$out/$set.exe" "$set"
  if [ "$rc" = 0 ] || [ "$rc" = 124 ] || grep -q SURVIVED "$out/$set-overflow.txt"; then
    echo "   $set: the overflow went unnoticed: these flags do nothing here"; continue
  fi
  # A crash alone does not show that the check stopped the program: the object must call it.
  want='__stack_chk_fail'; [ "$set" = stack ] || want='__(chk_fail|memcpy_chk)'
  if ! LC_ALL=C grep -qaE "$want" "$out/$set.o"; then echo "   $set: the object does not call $want"; continue; fi
  if [ "$set" = fortify ] && [ "$control" = 0 ]; then
    echo "   fortify: the program without flags noticed the overflow too: this proves nothing"; continue
  fi
  echo "   ok: ${flags[*]}"
  good+=("$set")
done

echo "== 2. worker: confinement probes with ${good[*]:-no} flags"
worker=0 flags=()
for set in ${good[@]+"${good[@]}"}; do
  if [ "$set" = stack ]; then flags+=("${stack[@]}"); else flags+=("${fortify[@]}"); fi
done
if [ "${#good[@]}" -gt 0 ]; then
  # The flags of buildWorkerSandbox in lakefile.lean.
  if ! "$cc" "${base[@]}" "${flags[@]}" -DLEANPDF_WIN_SDK -DLEANPDF_WORKER_PROBE -I "$prefix/include" \
      -c SRC/NATIVE/c/worker_sandbox.c -o "$out/worker_sandbox_probe.o" 2> "$out/worker.err"; then
    echo "   worker_sandbox.c does not compile"; head -20 "$out/worker.err"
  else
    cat "$out/worker.err"
    "$py" -I -c '
import re, sys
rsp, new, to = sys.argv[1:]
text, n = re.subn(r"\"[^\"\n]*worker_sandbox_probe\.o\"", lambda _: "\"%s\"" % new, open(rsp, encoding="utf-8").read())
open(to, "w", encoding="utf-8", newline="\n").write(text)
print("   the object replaced in the link line: %d" % n)
sys.exit(n != 1)' "$rsp" "$out/worker_sandbox_probe.o" "$out/worker-probe.rsp"
    if ! leanc -o "$out/worker-probe.exe" "@$out/worker-probe.rsp" > "$out/worker.err" 2>&1; then
      echo "   the worker does not link"; head -20 "$out/worker.err"
    else
      code=0
      LEANPDF_PROBE_TOKEN="probe-token-$$" timeout 300 "$out/worker-probe.exe" --parent \
        "$(cygpath -m "$PWD")/SRC/TEST/golden/text/latin.pdf" > "$out/worker.txt" 2>&1 || code=$?
      if [ "$code" = 0 ]; then worker=1; echo "   ok: $(tail -n 1 "$out/worker.txt")"
      else echo "   the hardened worker fails its probes: exit $code"; tail -n 40 "$out/worker.txt"; fi
    fi
  fi
fi

echo "== 3. image"
"$py" -I -c '
import struct, sys
for path in sys.argv[1:]:
    d = open(path, "rb").read()
    pe = struct.unpack_from("<I", d, 0x3C)[0]
    bits = struct.unpack_from("<H", d, pe + 24 + 70)[0]
    names = {0x20: "high-entropy addresses", 0x40: "random addresses", 0x100: "no executable data", 0x4000: "control flow guard"}
    print("   %s: 0x%04x: %s" % (path, bits, ", ".join("%s %s" % (v, "yes" if bits & k else "NO") for k, v in names.items())))
' "$bin/worker.exe" "$bin/worker-probe.exe" || echo "   not read"

if [ "${#good[@]}" = 2 ] && [ "$worker" = 1 ]; then
  echo "harden-probe: PASS: hardenFlags may hold on Windows what it holds elsewhere: ${flags[*]}"
elif [ "$worker" = 1 ]; then
  echo "harden-probe: FAIL: only these can be used on Windows: ${flags[*]}"; exit 1
else
  echo "harden-probe: FAIL: leave hardenFlags without these flags on Windows"; exit 1
fi
