#!/usr/bin/env bash
# The sanitizer build (Plan.md §7; tasks 13.11, 13.c1, 13.c2, 13.c5, 13.c7, 29.15; SRC/DOC/sanitizers.md).
#   SRC/TOOLS/sanitize.sh [--work DIR] [--jobs N] [--no-build] [--only STEP,...] [--no-viewer] [--stand-in]
#
# Two things are built from the same sources, in a workspace of their own (as SRC/TOOLS/asserts.sh does):
#   our C    SRC/NATIVE/c/worker_sandbox.c (production and probe), tk_shim.c, the macOS C API glue
#            (SRC/NATIVE/macos/leanpdf_*.c) and its C tests, with AddressSanitizer and
#            UndefinedBehaviorSanitizer; `worker`, `worker-probe`, `viewer`, `viewer-dev` and
#            `viewer-test` are linked again with these objects and the sanitizer runtime.
#   Lean's C the C that Lean generates for this package, jpeg2000 and jbig2, with the inline functions
#            of lean.h in it: UndefinedBehaviorSanitizer in trap mode (no runtime is needed; undefined
#            behaviour ends the process with SIGTRAP or SIGILL). Without `function`: Lean calls its
#            closures through casts by design.
# Steps (all, or those of --only):
#   canary    sanitize-canary.c: both sanitizers are live next to the Lean runtime, and what they do
#             not see (the Lean heap) is what we say; a shift by 40 in "generated" C traps.
#   objects   the instrumented objects carry their checks, and none can ask on stdin (29.3).
#   selftest  the confined worker with a heap overflow and with a bad shift planted after its
#             confinement: exit 86, and the report with the function's name in the log. The worker
#             with a request that hangs: its stack is in the log three times.
#   confinement  SRC/TOOLS/worker-confinement-test.sh.
#   suites    every suite of `tests`, with the sanitized worker; those that measure time last, alone.
#   fuzz      SRC/TOOLS/fuzz.sh smoke (the generated C's traps).
#   viewer    SRC/TOOLS/viewer-smoke.sh (needs Tk 9; on macOS in its background mode). On Linux
#             under Xvfb. Skipped with --no-viewer or without Tk.
#   glue      core_test, view_test, marks_test and, on macOS, select_test, over the sanitized worker.
#             On Linux libdispatch is the stand-in of SRC/NATIVE/macos/tests/linux, and LeakSanitizer
#             is on. --stand-in uses the stand-in on macOS too, to try it out.
# Every sanitized process writes its reports to DIR/logs/san/EXE.PID.log (SRC/TOOLS/sanitize-hooks.c
# says how, from inside the confinement); one report fails the run, whatever the step said.
# Exit status 0 when everything passed and nothing was reported, 1 otherwise, 2 on a usage or setup
# error. The summary goes to stdout, DIR/summary.txt and, in CI, $GITHUB_STEP_SUMMARY.
#
#   --work DIR   the workspace (default .lake/sanitize-ws); a path without spaces
#   --jobs N     compile jobs and suites side by side (default: processors, at most one per 3 GiB)
#   --no-build   keep the workspace's Lake build; the sources are copied and our C is compiled again
# Environment: LEANPDF_SANITIZE_CC (default cc): a compiler whose -fsanitize=address,undefined links.
# LEANPDF_TIME_SCALE (default here 4): the factor on the suites' and the viewer smoke's time limits.
# LEANPDF_SAN_STALL_S (default 20): after how many seconds a request's stack is logged.
#
# NOT COVERED: Lean's runtime and libraries (prebuilt), Tcl/Tk, and the Lean heap: an access outside
# a Lean object, or to a freed one, by our C is invisible to ASan (the canary shows it). The Windows
# arm of worker_sandbox.c (about 1,000 lines) and of tk_shim.c. The Swift app.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"   # SRC/TOOLS -> the repository root
work="$repo/.lake/sanitize-ws" jobs="" build=1 only="" viewer=1 standin=0
usage() { echo "usage: $0 [--work DIR] [--jobs N] [--no-build] [--only STEP,...] [--no-viewer] [--stand-in]" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --work) work="${2:?--work needs a directory}"; shift ;;
    --jobs) jobs="${2:?--jobs needs a number}"; shift ;;
    --only) only="${2:?--only needs step names}"; shift ;;
    --no-build) build=0 ;;
    --no-viewer) viewer=0 ;;
    --stand-in) standin=1 ;;
    -h|--help) sed -n '2,47p' "$0"; exit 0 ;;
    *) usage ;;
  esac
  shift
done
case "$jobs" in *[!0-9]*|0) usage ;; esac
steps="canary objects selftest confinement suites fuzz viewer glue"
for s in ${only//,/ }; do
  case " $steps " in *" $s "*) ;; *) echo "sanitize: no step $s; known: $steps" >&2; exit 2 ;; esac
done
wanted() { [ -z "$only" ] || case ",$only," in *",$1,"*) ;; *) return 1 ;; esac; }
os="$(uname -s)"
case "$os" in Linux|Darwin) ;; *) echo "sanitize: Linux and macOS only" >&2; exit 2 ;; esac
cc="${LEANPDF_SANITIZE_CC:-cc}"
stall="${LEANPDF_SAN_STALL_S:-20}"
export LEANPDF_TIME_SCALE="${LEANPDF_TIME_SCALE:-4}"
t0=$SECONDS

marker=.sanitize-workspace
if [ -d "$work" ] && [ -n "$(ls -A "$work")" ] && [ ! -e "$work/$marker" ]; then
  echo "sanitize: $work exists and is not a workspace of this script" >&2; exit 2
fi
mkdir -p "$work"
work="$(cd "$work" && pwd)"
case "$work" in *" "*) echo "sanitize: the workspace path must have no spaces: $work" >&2; exit 2 ;; esac
: > "$work/$marker"
logs="$work/logs" obj="$work/san/obj" out="$work/san/bin" bin="$work/.lake/build/bin"
rm -rf "${work:?}/logs" "${work:?}/san"
mkdir -p "$logs/san" "$obj" "$out"
commit="$(git -C "$repo" rev-parse HEAD)"
[ -z "$(git -C "$repo" status --porcelain)" ] || commit="$commit with uncommitted changes"
if [ -z "$jobs" ]; then
  jobs="$(python3 -I -c 'import os
mem = os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES")
print(max(1, min(os.cpu_count() or 1, mem // (3 << 30))))')"
fi

# _FORTIFY_SOURCE off: the checked string functions are not ASan's interceptors (13.c2). -U alone is
# not enough on macOS, whose headers then choose level 2. Our asserts are live, as in every build.
san=(-fsanitize=address,undefined -fno-sanitize-recover=undefined -fno-omit-frame-pointer -g -O1
  -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0)
# On macOS a report is written without names and named afterwards (sanitize-helper.py says why).
sanopts=halt_on_error=1
[ "$os" = Linux ] || sanopts=$sanopts:use_sigaltstack=0:symbolize=0
printf 'int main(void) { return 0; }\n' > "$obj/probe.c"
if ! "$cc" "${san[@]}" "$obj/probe.c" -o "$obj/probe" 2> "$obj/probe.log" || ! "$obj/probe"; then
  cat "$obj/probe.log" >&2
  echo "sanitize: $cc cannot build with -fsanitize=address,undefined (Debian, Ubuntu: gcc with libasan and libubsan)" >&2
  exit 2
fi

exes=(worker worker-probe)
have_tk=0
if [ "$viewer" = 1 ]; then
  keg=/opt/homebrew/opt/tcl-tk/lib/pkgconfig:/usr/local/opt/tcl-tk/lib/pkgconfig
  [ "$os" = Linux ] || export PKG_CONFIG_PATH="${PKG_CONFIG_PATH:+$PKG_CONFIG_PATH:}$keg"
  for tk in tk tk9.0; do
    if pkg-config --atleast-version=9.0 "$tk" 2>/dev/null; then have_tk=1; break; fi
  done
fi
if [ "$have_tk" = 1 ]; then exes+=(viewer viewer-dev viewer-test); fi

# ----------------------------------------------------------------------------------- build
# Every clang reads CCC_OVERRIDE_OPTIONS, Lean's own included; `#` keeps it from printing the edits.
# Our C gets the flags too when `cc` is a clang, but its objects are not the ones used below.
flags='# +-fsanitize=undefined +-fsanitize-trap=undefined +-fno-sanitize=function'
echo "== sanitize: copying the sources to $work"
rm -rf "${work:?}/SRC"
(cd "$repo" && git ls-files -z -co --exclude-standard \
  | while IFS= read -r -d '' f; do [ ! -e "$f" ] || printf '%s\0' "$f"; done \
  | tar --null -T - -cf -) | tar -xf - -C "$work"
if [ "$build" = 1 ]; then
  # The pinned decoders, from the normal checkout if it has them (no download); not their builds.
  for p in "$repo"/.lake/packages/*/; do
    p="$(basename "$p")"
    [ -d "$repo/.lake/packages/$p/.git" ] && [ ! -d "$work/.lake/packages/$p" ] || continue
    mkdir -p "$work/.lake/packages/$p"
    (cd "$repo/.lake/packages/$p" && tar --exclude ./.lake -cf - .) | tar -xf - -C "$work/.lake/packages/$p"
  done
  # Lake's traces do not see the variable: a workspace keeps the flags it was made with.
  if [ "$(cat "$work/.sanitize-flags" 2>/dev/null || printf '%s\n' "$flags")" != "$flags" ]; then
    echo "sanitize: $work was built with other flags; delete it, or give another --work" >&2; exit 2
  fi
  printf '%s\n' "$flags" > "$work/.sanitize-flags"
  echo "== sanitize: building ($jobs jobs; log $logs/build.log)"
  if ! (cd "$work" && CCC_OVERRIDE_OPTIONS="$flags" LAKE_ARTIFACT_CACHE=false LEAN_NUM_THREADS="$jobs" \
        lake -R build "${exes[@]}" worker-fake inspect extract tests fuzz macosFfi) > "$logs/build.log" 2>&1; then
    tail -40 "$logs/build.log"
    echo "sanitize: the build failed" >&2
    exit 1
  fi
fi
cd "$work"
prefix="$(lean --print-prefix)"
ffi="$work/.lake/build/lib/libleanpdfffi.a"
for f in "$ffi" "$bin/tests" "$bin/fuzz" "$bin/worker.rsp"; do
  [ -e "$f" ] || { echo "sanitize: $f is missing (run without --no-build)" >&2; exit 2; }
done

cflags=(-fPIC -Wall -Wextra -I "$prefix/include")
c=SRC/NATIVE/c mac=SRC/NATIVE/macos hooks=SRC/TOOLS/sanitize-hooks.c
# compile OUT SOURCE FLAGS...: one instrumented object of ours
compile() {
  local o="$1" s="$2"; shift 2
  if ! "$cc" "${san[@]}" "${cflags[@]}" "$@" -c "$s" -o "$obj/$o" 2>> "$logs/compile.log"; then
    tail -40 "$logs/compile.log" >&2; echo "sanitize: $s does not compile" >&2; exit 1
  fi
}
# link OUT ARGS...: $cc through leanc, which adds Lean's own libraries but not its sysroot
link() { local o="$1"; shift; LEAN_CC="$cc" leanc -o "$o" "$@" "${san[@]}" -L "$prefix/lib"; }
# lean_objs EXE: the objects of Lake's link line but ours, one per line
lean_objs() {
  sed -n -E 's/^"(.*\.o(\.export)?)"$/\1/p' "$bin/$1.rsp" | grep -v -E '/\.lake/build/c/[^/]+\.o$' > "$obj/$1.objs"
  [ -s "$obj/$1.objs" ] || { echo "sanitize: no objects in $1.rsp" >&2; exit 2; }
}
hooked() { # hooked OUT NAME STALL_S FLAGS...: the hooks for the executable NAME
  local o="$1" n="$2" t="$3"; shift 3
  compile "$o" "$hooks" -DLEANPDF_SAN_LOG_DIR="\"$logs/san\"" -DLEANPDF_SAN_EXE="\"$n\"" \
    -DLEANPDF_SAN_STALL_S="$t" "$@"
}
relink() { # relink EXE ARGS...: from Lake's objects and ARGS, in place of Lake's executable
  local e="$1"; shift
  lean_objs "$e"
  link "$out/$e" "@$obj/$e.objs" "$@"
  cp -f "$out/$e" "$bin/$e"
}
rename=(-Dleanpdf_worker_confine=leanpdf_san_real_confine -Dleanpdf_worker_arm_cpu=leanpdf_san_real_arm_cpu)
compile worker_sandbox.o "$c/worker_sandbox.c" "${rename[@]}"
compile worker_sandbox_probe.o "$c/worker_sandbox.c" "${rename[@]}" -DLEANPDF_WORKER_PROBE
hooked hooks_worker.o worker "$stall" -DLEANPDF_SAN_WORKER
hooked hooks_probe.o worker-probe "$stall" -DLEANPDF_SAN_WORKER
relink worker "$obj/worker_sandbox.o" "$obj/hooks_worker.o"
relink worker-probe "$obj/worker_sandbox_probe.o" "$obj/hooks_probe.o"
n=0
for k in asan ubsan stall; do
  n=$((n + 1))
  hooked "hooks_$k.o" "selftest-$k" 1 -DLEANPDF_SAN_WORKER -DLEANPDF_SAN_SELFTEST=$n
  link "$out/worker-selftest-$k" "@$obj/worker.objs" "$obj/worker_sandbox.o" "$obj/hooks_$k.o"
done
if [ "$have_tk" = 1 ]; then
  read -r -a tkc <<< "$(pkg-config --cflags "$tk")"
  read -r -a tkl <<< "$(pkg-config --libs "$tk")"
  if [ "$os" = Linux ]; then
    # The run-time path as in lakefile.lean: the Tk that was compiled against.
    tkl+=(-lX11 "-Wl,-rpath,$(pkg-config --variable=libdir "$tk")")
  fi
  compile tk_shim.o "$c/tk_shim.c" ${tkc[@]+"${tkc[@]}"}
  for e in viewer viewer-dev viewer-test; do
    hooked "hooks_$e.o" "$e" "$stall"
    relink "$e" "$obj/tk_shim.o" "$obj/hooks_$e.o" "${tkl[@]}"
  done
fi
compile canary.o SRC/TOOLS/sanitize-canary.c
link "$out/sanitize-canary" "$obj/canary.o"
gluetests=(core view marks)
stand=()
gflags=(-I "$mac")
if [ "$os" = Linux ] || [ "$standin" = 1 ]; then
  gflags+=(-I "$mac/tests/linux")
  compile dispatch_shim.o "$mac/tests/linux/dispatch_shim.c" "${gflags[@]}"
  stand=("$obj/dispatch_shim.o")
else
  gluetests+=(select)
fi
for m in core view marks select; do compile "leanpdf_$m.o" "$mac/leanpdf_$m.c" "${gflags[@]}"; done
for m in "${gluetests[@]}"; do
  compile "${m}_test.o" "$mac/tests/${m}_test.c" "${gflags[@]}"
  extra=()
  [ "$m" = core ] || extra=("$obj/leanpdf_$m.o")
  link "$out/${m}_test" "$obj/${m}_test.o" ${extra[@]+"${extra[@]}"} "$obj/leanpdf_core.o" \
    ${stand[@]+"${stand[@]}"} "$ffi"
done
t_build=$((SECONDS - t0))
echo "== sanitize: built in $t_build s with $("$cc" --version | head -n 1); time scale $LEANPDF_TIME_SCALE"

# ----------------------------------------------------------------------------------- steps
failed=() summary=()
step() { # step NAME CMD...: CMD with its output in logs/NAME.log; a failure shows the telling lines
  local name="$1" t=$SECONDS rc=0; shift
  echo "== $name"
  "$@" > "$logs/$name.log" 2>&1 < /dev/null || rc=$?
  if [ "$rc" = 0 ]; then
    summary+=("$(printf '%-12s: ok (%d s)' "$name" $((SECONDS - t)))")
  else
    summary+=("$(printf '%-12s: FAILED, exit %d (%d s)' "$name" "$rc" $((SECONDS - t)))")
    failed+=("$name")
    ! grep -qaE 'Sanitizer|runtime error:' "$logs/$name.log" \
      || python3 -I SRC/TOOLS/sanitize-helper.py symbolize "$logs/$name.log" \
      || echo "   (the names in the report could not be looked up)"
    echo "   $logs/$name.log:"
    { grep -aE 'FAIL|Sanitizer|runtime error|uncaught|VIOLATION|error:' "$logs/$name.log" | head -n 30 || true
      echo "..."; tail -n 12 "$logs/$name.log"; } | cut -c1-400 | sed 's/^/   | /'
  fi
  echo "   ${summary[${#summary[@]}-1]}"
}

canary() {
  local kv name want got rc bad=0 f
  for kv in malloc-overflow:asan malloc-uaf:asan ubsan-shift:ubsan lean-sarray-over:none \
      lean-big-over:none lean-uaf:none lean-assert:assert; do
    name="${kv%%:*}" want="${kv#*:}" f="$logs/canary-$name.txt" rc=0
    ASAN_OPTIONS=detect_leaks=0:$sanopts UBSAN_OPTIONS=print_stacktrace=1:$sanopts \
      "$out/sanitize-canary" "$name" > "$f" 2>&1 || rc=$?
    if grep -q 'ASSERTION VIOLATION' "$f"; then got=assert
    elif grep -q 'ERROR: AddressSanitizer' "$f"; then got=asan
    elif grep -q 'runtime error:' "$f"; then got=ubsan
    elif [ "$rc" = 0 ]; then got=none
    else got="exit-$rc"; fi
    echo "canary $name: expected $want, got $got (exit $rc)"
    [ "$got" = "$want" ] && continue
    if [ "$want" = none ] && [ "$got" = asan ]; then
      echo "note: the Lean heap is now visible to ASan; update SRC/DOC/sanitizers.md"
    else echo "FAIL: canary $name"; bad=1; fi
  done
  # The generated C's flags, through the same compiler and variable as Lake's build.
  printf '#include <lean/lean.h>\nint main(int c, char **v) { (void)v; volatile int s = 39; return 1 << (s + c); }\n' > "$obj/trap.c"
  CCC_OVERRIDE_OPTIONS="$flags" leanc -O3 -DNDEBUG -c "$obj/trap.c" -o "$obj/trap.o" || bad=1
  LEAN_CC="$cc" leanc -o "$out/trap" "$obj/trap.o" -L "$prefix/lib" || bad=1
  rc=0; ("$out/trap") > /dev/null 2>&1 || rc=$?
  echo "canary generated-shift: exit $rc (133 SIGTRAP or 132 SIGILL expected)"
  case "$rc" in 132|133) ;; *) echo "FAIL: canary generated-shift"; bad=1 ;; esac
  return $bad
}

objects() {
  local o bad=0
  for o in "$obj"/{worker_sandbox,worker_sandbox_probe,tk_shim,leanpdf_core,leanpdf_view,leanpdf_marks,leanpdf_select}.o; do
    [ -f "$o" ] || continue
    nm "$o" > "$obj/nm.txt"
    if ! grep -q '__asan_' "$obj/nm.txt" || ! grep -q '__ubsan_' "$obj/nm.txt"; then
      echo "FAIL: not instrumented: $o"; bad=1
    elif grep -q 'U _*lean_notify_assert$' "$obj/nm.txt"; then
      echo "FAIL: can ask on stdin: $o"; bad=1
    else echo "instrumented, no lean_notify_assert: $(basename "$o")"; fi
  done
  python3 -I SRC/TOOLS/sanitize-helper.py traps .lake || bad=1
  return $bad
}

selftest() {
  local k rc log bad=0 want n
  for k in asan ubsan stall; do
    rc=0
    # As the client starts it. No input: the worker ends by itself after its planted fault.
    (cd / && env -i "$out/worker-selftest-$k") > /dev/null 2>&1 || rc=$?
    log="$(find "$logs/san" -name "selftest-$k.*.log" | head -n 1)"
    echo "== worker-selftest-$k: exit $rc, log ${log:-none}"
    [ -z "$log" ] || { mv "$log" "$logs/selftest-$k.txt"; log="$logs/selftest-$k.txt"
      python3 -I SRC/TOOLS/sanitize-helper.py symbolize "$log"; cat "$log"; }
    n="$(grep -c 'leanpdf_selftest_fault' "${log:-/dev/null}" || true)"
    case "$k" in
      asan) want='AddressSanitizer: heap-buffer-overflow' ;;
      ubsan) want='runtime error: shift exponent' ;;
      stall) want='no new request for 3 s' ;;
    esac
    if grep -q "$want" "${log:-/dev/null}" && { { [ "$k" = stall ] && [ "$rc" = 0 ] && [ "$n" -ge 3 ]; } \
        || { [ "$k" != stall ] && [ "$rc" = 86 ] && [ "$n" -ge 1 ]; }; }; then
      echo "worker-selftest-$k: ok"
    else echo "FAIL: worker-selftest-$k: exit $rc, wanted '$want' naming leanpdf_selftest_fault ($n times)"; bad=1; fi
  done
  return $bad
}

# These measure time or run against a deadline: after the others and one at a time (as asserts.sh).
timed=" adversarial scaling raster-clip worker worker-confinement worker-stop uri-shown prev-cycle-budget "
suites() {
  local all s i bad=0 skip shards=4 names
  all="$(sed -n -E 's/.*\{ name := "([^"]+)", run :=.*/\1/p' SRC/LEAN/TEST/Tests/Main.lean)"
  [ "$jobs" -ge "$shards" ] || shards="$jobs"
  part() { # part LOG SUITE...
    local l="$1"; shift
    # In `$(...)` bash 3.2 (macOS) needs the opening parenthesis of a `case` pattern.
    skip="$(for s in $all; do case " $* " in (*" $s "*) ;; (*) echo "$s" ;; esac; done | paste -sd, -)"
    LEANPDF_TEST_SKIP="$skip" "$bin/tests" > "$l" 2>&1 || echo "FAIL: exit $? of tests, suites: $*" >> "$l"
  }
  i=0
  while [ $i -lt "$shards" ]; do
    names="$(for s in $all; do case "$timed" in (*" $s "*) ;; (*) echo "$s" ;; esac; done | awk "NR % $shards == $i" | tr '\n' ' ')"
    # shellcheck disable=SC2086
    part "$logs/suites-$i.txt" $names &
    i=$((i + 1))
  done
  wait
  # shellcheck disable=SC2086
  part "$logs/suites-timed.txt" $timed
  cat "$logs"/suites-*.txt
  for s in $all; do
    grep -qE "^\[PASS\] $s( |$)" "$logs"/suites-*.txt || { echo "FAIL: suite $s has not passed"; bad=1; }
  done
  if grep -hE '^FAIL: exit' "$logs"/suites-*.txt; then bad=1; fi
  echo "suites passed: $(cat "$logs"/suites-*.txt | grep -cE '^\[PASS\] ') of $(echo "$all" | wc -l | tr -d ' ')"
  return $bad
}

fuzz_smoke() {
  # `lake build` of fuzz.sh goes to a stand-in: it would link the workspace again.
  mkdir -p "$work/shim"
  printf '#!/bin/sh\nexit 0\n' > "$work/shim/lake"
  chmod +x "$work/shim/lake"
  PATH="$work/shim:$PATH" bash SRC/TOOLS/fuzz.sh smoke --jobs "$jobs" --logs "$logs/fuzz"
}

glue() { # glue TEST ARGS...
  local t="$1" leaks=0; shift
  if [ "$os" = Linux ]; then leaks=1; fi
  # LeakSanitizer does not scan the Lean heap, so the limbs of Lean's big numbers look lost; the
  # stand-in's queues and semaphores are never freed.
  printf 'leak:__gmp_default_allocate\nleak:dispatch_semaphore_create\nleak:dispatch_queue_create\n' > "$obj/lsan.supp"
  LSAN_OPTIONS="suppressions=$obj/lsan.supp:print_suppressions=0" UBSAN_OPTIONS=print_stacktrace=1:$sanopts \
    ASAN_OPTIONS="detect_leaks=$leaks:$sanopts:strict_string_checks=1:check_initialization_order=1" \
    "$out/${t}_test" "$@"
}

for s in $steps; do
  wanted "$s" || continue
  case "$s" in
    canary|objects|selftest|suites) step "$s" "$s" ;;
    confinement) step confinement bash SRC/TOOLS/worker-confinement-test.sh --no-build ;;
    fuzz) step fuzz fuzz_smoke ;;
    viewer)
      if [ "$have_tk" = 1 ]; then step viewer bash SRC/TOOLS/viewer-smoke.sh --no-build
      elif [ "$viewer" = 0 ]; then summary+=("viewer      : skipped (--no-viewer)")
      else summary+=("viewer      : skipped (no Tk 9)"); fi ;;
    glue)
      gold="$work/SRC/TEST/golden"
      mkdir -p "$work/san/marks-out"
      step glue-core glue core "$bin/worker" "$gold"
      step glue-view glue view
      step glue-marks glue marks "$gold/text/latin.pdf" "$gold/text/enc-aes-128.pdf" \
        "$gold/text/enc-rc4-128.pdf" "$work/san/marks-out" "$bin/worker"
      if [ "${gluetests[${#gluetests[@]}-1]}" = select ]; then
        step glue-select glue select "$bin/worker" "$gold"
      else summary+=("glue-select : skipped (needs blocks: macOS)"); fi ;;
  esac
done

# --------------------------------------------------------------------------------- reports
count="$(find "$logs/san" -name '*.log' | sed -E 's|.*/||; s|\.[0-9]+\.log$||' | sort | uniq -c \
  | awk '{printf "%s%s %s", sep, $2, $1; sep=", "}')"
summary+=("processes   : ${count:-none}")
reports=0 idle=0 slow=0
for f in "$logs/san"/*.log; do
  [ -s "$f" ] || continue   # empty: the process ran clean
  python3 -I SRC/TOOLS/sanitize-helper.py symbolize "$f"
  if grep -qE 'ERROR: [A-Za-z]+Sanitizer|runtime error:|SUMMARY: ' "$f"; then
    reports=$((reports + 1))
    echo "== sanitizer report: $f"
    head -n 40 "$f" | cut -c1-300 | sed 's/^/   | /'
  # Stacks of a worker without a new request (13.c7): it waits for one, or it is still at the last.
  elif [ "$(grep -c 'no new request for' "$f")" = "$(grep -c 'lean_io_prim_handle_read' "$f")" ]; then
    idle=$((idle + 1))
  else
    slow=$((slow + 1))
    echo "== a request took more than $stall s: $f"
    head -n 30 "$f" | cut -c1-200 | sed 's/^/   | /'
  fi
done
summary+=("reports     : $reports")
summary+=("over $stall s   : $slow requests (the smoke stalls some on purpose), $idle idle workers; stacks in logs/san")
[ "$reports" = 0 ] || failed+=(reports)
{
  echo "Sanitizer build (SRC/TOOLS/sanitize.sh)"
  echo "commit      : $commit"
  echo "platform    : $os $(uname -m), $("$cc" --version | head -n 1)"
  printf '%s\n' "${summary[@]}"
  echo "not covered : Lean's runtime and heap, Tcl/Tk, the Windows arms, the Swift app"
  echo "time        : build $t_build s, all $((SECONDS - t0)) s ($jobs jobs, time scale $LEANPDF_TIME_SCALE)"
  if [ "${#failed[@]}" = 0 ]; then echo "result      : PASS"; else echo "result      : FAIL: ${failed[*]}"; fi
} > "$work/summary.txt"
echo
cat "$work/summary.txt"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  { echo '```'; cat "$work/summary.txt"; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
fi
[ "${#failed[@]}" = 0 ]
