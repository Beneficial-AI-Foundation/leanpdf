#!/usr/bin/env bash
# Sampling profiler for one of our native binaries (tasks 13.17, 29.17). Takes N stack samples of
# the threads that are running and writes them as text. Aggregate with
#   python3 -I SRC/TOOLS/profile_agg.py OUT
#
# Usage: SRC/TOOLS/profile.sh [-n SAMPLES] [-d DEPTH] [-o OUT] [-i INTERVAL_S] [-r] -- CMD [ARGS...]
#        SRC/TOOLS/profile.sh [-n SAMPLES] [-d DEPTH] [-o OUT] [-i INTERVAL_S] -p PID     (Linux)
#   -n  samples (default 500)            -d  frames per stack (default 12 on Linux, 64 on macOS)
#   -o  output file (default profile.<pid>.txt)
#   -i  pause between samples in seconds (default 0 on Linux, 0.005 on macOS)
#   -r  run CMD again until there are N samples (at most 200 runs), for a CMD that ends too soon
# Without -r, a CMD that ends early gives fewer samples; the last line on stderr says how many.
# Exit 0 when there are N samples, 1 when there are fewer, 2 when the profiler cannot run.
#
# Linux: gdb attaches for each sample (`sudo apt-get install -y gdb`; a development tool only, not a
# project dependency). `perf` does not run in every sandbox. Lean runs `main` on a thread of its own,
# so a sample holds the stacks of all threads.
# macOS: `sample`, `lldb` and Instruments ask for permission and are not used. This script compiles
# the small library below into a temporary folder and has the loader put it into CMD: a thread of
# CMD's own process then reads the stacks of the running threads, which needs no permission. It works
# only for binaries without the hardened runtime, such as those `lake build` makes, not for the
# signed app, and not with -p.
set -uo pipefail

usage() { sed -n 2,14p "$0"; exit 2; }

n=500; depth=""; out=""; interval=""; pid=""; rep=""
while getopts "n:d:o:i:p:r" o; do
  case $o in
    n) n=$OPTARG;; d) depth=$OPTARG;; o) out=$OPTARG;; i) interval=$OPTARG;;
    p) pid=$OPTARG;; r) rep=1;; *) usage;;
  esac
done
shift $((OPTIND - 1))
[ "${1:-}" = "--" ] && shift
[ -n "$pid" ] || [ $# -gt 0 ] || usage
case "$n" in ''|*[!0-9]*) usage;; esac
[ -n "$out" ] || out="profile.$$.txt"
: >"$out" || exit 2
max_runs=1; [ -z "$rep" ] || max_runs=200
count() { grep -c '^=== SAMPLE' "$out" || true; }

if [ "$(uname -s)" = Darwin ]; then
  [ -z "$pid" ] || { echo "profile.sh: -p needs gdb and works on Linux only" >&2; exit 2; }
  command -v cc >/dev/null || { echo "profile.sh: no C compiler" >&2; exit 2; }
  tmp=$(mktemp -d) || exit 2
  trap 'rm -f "$tmp/sampler.c" "$tmp/sampler.dylib"; rmdir "$tmp"' EXIT
  cat >"$tmp/sampler.c" <<'C'
#include <dlfcn.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define MAX 256
#define STRIP(p) ((uintptr_t)(p) & 0x7fffffffffffULL) /* pointer authentication bits */
static int want, depth, pause_us;
static const char *path;

/* Read two words without faulting on a bad frame pointer. */
static int two(uintptr_t a, uintptr_t v[2]) {
  mach_vm_size_t got = 0;
  return mach_vm_read_overwrite(mach_task_self(), a, 16, (mach_vm_address_t)v, &got) == 0 && got == 16;
}

/* The stack of thread t, innermost first. *lr: whether entry 1 is the link register, which may be
   stale (the aggregator drops it when it lies in the innermost function itself). Runs while t is
   suspended, perhaps inside malloc: nothing here allocates or takes a lock. */
static int stack(thread_t t, uintptr_t *pc, int *lr) {
  int k = 0;
  uintptr_t fp, v[2];
  *lr = 0;
#if defined(__arm64__)
  arm_thread_state64_t s;
  mach_msg_type_number_t c = ARM_THREAD_STATE64_COUNT;
  if (thread_get_state(t, ARM_THREAD_STATE64, (thread_state_t)&s, &c)) return 0;
  pc[k++] = STRIP(arm_thread_state64_get_pc(s));
  fp = STRIP(arm_thread_state64_get_fp(s));
  uintptr_t link = STRIP(arm_thread_state64_get_lr(s));
  if (link && !(two(fp, v) && STRIP(v[1]) == link)) { pc[k++] = link; *lr = 1; }
#else
  x86_thread_state64_t s;
  mach_msg_type_number_t c = x86_THREAD_STATE64_COUNT;
  if (thread_get_state(t, x86_THREAD_STATE64, (thread_state_t)&s, &c)) return 0;
  pc[k++] = s.__rip;
  fp = s.__rbp;
#endif
  while (k < depth && fp && (fp & 7) == 0 && two(fp, v) && v[1]) {
    pc[k++] = STRIP(v[1]);
    if (STRIP(v[0]) <= fp) break;
    fp = STRIP(v[0]);
  }
  return k;
}

static void *sampler(void *arg) {
  (void)arg;
  thread_t self = mach_thread_self();
  uint32_t main_image = 0; /* an inserted library may come before the program itself */
  for (uint32_t i = 0; i < _dyld_image_count(); i++)
    if (_dyld_get_image_header(i)->filetype == MH_EXECUTE) main_image = i;
  const struct mach_header *exe = _dyld_get_image_header(main_image);
  uintptr_t slide = (uintptr_t)_dyld_get_image_vmaddr_slide(main_image), pc[MAX];
  FILE *f = fopen(path, "a");
  if (!f) return NULL;
  fprintf(f, "=== BINARY %s\n", _dyld_get_image_name(main_image));
  for (int done = 0; done < want;) {
    usleep((useconds_t)pause_us);
    thread_act_array_t ts;
    mach_msg_type_number_t nt;
    if (task_threads(mach_task_self(), &ts, &nt)) break;
    int open = 0;
    for (mach_msg_type_number_t i = 0; i < nt; i++) {
      thread_basic_info_data_t b;
      mach_msg_type_number_t c = THREAD_BASIC_INFO_COUNT;
      int k = 0, lr = 0;
      if (ts[i] != self && !thread_info(ts[i], THREAD_BASIC_INFO, (thread_info_t)&b, &c) &&
          b.run_state == TH_STATE_RUNNING && !thread_suspend(ts[i])) {
        k = stack(ts[i], pc, &lr);
        thread_resume(ts[i]);
      }
      mach_port_deallocate(mach_task_self(), ts[i]);
      if (!k) continue;
      if (!open) { fprintf(f, "=== SAMPLE %d\n", done); open = 1; }
      fprintf(f, "Thread %u\n", i);
      for (int j = 0; j < k; j++) {
        Dl_info d;
        /* a return address may be the first byte of the next function */
        uintptr_t a = j ? pc[j] - 1 : pc[j];
        const char *mark = j == 1 && lr ? "~" : "";
        if (!dladdr((void *)a, &d)) fprintf(f, "#%d %s??\n", j, mark);
        else if (d.dli_fbase == (void *)exe) fprintf(f, "#%d %s@0x%lx\n", j, mark, a - slide);
        else fprintf(f, "#%d %s%s\n", j, mark, d.dli_sname ? d.dli_sname : "??");
      }
    }
    vm_deallocate(mach_task_self(), (vm_address_t)ts, nt * sizeof *ts);
    if (open) { done++; fflush(f); }
  }
  fclose(f);
  return NULL;
}

__attribute__((constructor)) static void start(void) {
  const char *s = getenv("LEANPDF_PROFILE");
  static char p[4096];
  if (!s || sscanf(s, "%d %d %d %4095[^\n]", &want, &depth, &pause_us, p) != 4) return;
  unsetenv("LEANPDF_PROFILE"); /* not for the program's own children */
  unsetenv("DYLD_INSERT_LIBRARIES");
  if (depth < 3) depth = 3;
  if (depth > MAX) depth = MAX;
  path = p;
  pthread_t t;
  if (!pthread_create(&t, NULL, sampler, NULL)) pthread_detach(t);
}
C
  cc -O2 -Wall -dynamiclib -o "$tmp/sampler.dylib" "$tmp/sampler.c" || exit 2
  case $out in /*) abs=$out;; *) abs=$PWD/$out;; esac
  us=$(awk -v s="${interval:-0.005}" 'BEGIN { printf "%d", s * 1000000 }')
  got=0; runs=0
  while [ "$got" -lt "$n" ] && [ "$runs" -lt "$max_runs" ]; do
    LEANPDF_PROFILE="$((n - got)) ${depth:-64} $us $abs" DYLD_INSERT_LIBRARIES="$tmp/sampler.dylib" \
      "$@" >/dev/null 2>&1
    got=$(count); runs=$((runs + 1))
    [ "$got" -gt 0 ] || { echo "profile.sh: no sample taken (did CMD run?)" >&2; break; }
  done
else
  command -v gdb >/dev/null || { echo "profile.sh: gdb not installed" >&2; exit 2; }
  given=$pid; got=0; runs=0
  while [ "$got" -lt "$n" ] && [ "$runs" -lt "$max_runs" ]; do
    [ -n "$given" ] || { "$@" >/dev/null 2>&1 & pid=$!; }
    runs=$((runs + 1))
    miss=0
    while [ "$got" -lt "$n" ] && [ "$miss" -lt 20 ] && kill -0 "$pid" 2>/dev/null; do
      bt=$(gdb -p "$pid" -batch -ex "thread apply all bt ${depth:-12}" 2>/dev/null)
      case $bt in
        *"#0 "*) printf '=== SAMPLE %d\n%s\n' "$got" "$bt" >>"$out"; got=$((got + 1)); miss=0;;
        *) miss=$((miss + 1));;   # the process ended, or gdb may not attach
      esac
      [ -z "$interval" ] || sleep "$interval"
    done
    [ "$miss" -lt 20 ] || { echo "profile.sh: gdb cannot attach (ptrace_scope?)" >&2; max_runs=0; }
    if [ -n "$given" ]; then break; fi
    kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  done
fi
echo "profile.sh: $got samples -> $out" >&2
[ "$got" -ge "$n" ]
