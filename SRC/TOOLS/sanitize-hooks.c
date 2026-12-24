/*
 * sanitize-hooks.c — linked into every executable of the sanitizer build and into nothing else
 * (SRC/TOOLS/sanitize.sh; tasks 13.11, 13.c2, 13.c7, 29.15).
 *
 * 1. Options and report file. The client starts the worker with an empty environment and drops
 *    its stderr, and the confined worker can open no file. So the options are compiled in, and a
 *    constructor opens LEANPDF_SAN_LOG_DIR/LEANPDF_SAN_EXE.PID.log before `main`.
 * 2. In the worker (LEANPDF_SAN_WORKER), worker_sandbox.c is compiled with its `confine` and
 *    `arm_cpu` renamed, and the functions here take their names:
 *    - `arm_cpu` is called when the worker has read a request and before it answers. A thread
 *      started before the confinement watches the time since then; at LEANPDF_SAN_STALL_S seconds
 *      and at two and three times that it interrupts the request thread, which writes its stack into
 *      the log. This is for 13.c7: a worker of the old branch's CI once gave no answer for 80 s
 *      after an XFDF import, and being killed it left nothing. Three stacks also tell a slow
 *      request from a stuck one. An idle worker is interrupted too; its stack ends in `read`.
 *    - `confine` plants the faults of the self-tests: LEANPDF_SAN_SELFTEST 1 (heap overflow),
 *      2 (shift), 3 (a request that hangs).
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static int san_fd = -1;

/* `used`: the link strips what nothing refers to, and the runtime finds these two by name. */
#define SAN_FOUND_BY_NAME __attribute__((used, visibility("default")))
const char *__asan_default_options(void);
SAN_FOUND_BY_NAME const char *__asan_default_options(void) {
  return "detect_leaks=0:halt_on_error=1:abort_on_error=0:exitcode=86:print_summary=1:"
         "check_initialization_order=1:"
#if defined(__APPLE__) && !defined(LEANPDF_SAN_WORKER)
         /* In a viewer CoreGraphics calls strndup(p, 128) on a block of 128 bytes without a zero, which is
          * right, and which the strict check reports. */
         "strict_string_checks=0"
#else
         "strict_string_checks=1"
#endif
#ifdef __APPLE__
         /* Lean's threads disable and free their own signal stack; macOS goes on reporting it, and
          * ASan would unmap it and die (13.c1). Names: see sanitize-helper.py. */
         ":use_sigaltstack=0:symbolize=0"
#endif
         ;
}
const char *__ubsan_default_options(void);
SAN_FOUND_BY_NAME const char *__ubsan_default_options(void) {
  return "print_stacktrace=1:halt_on_error=1:abort_on_error=0:exitcode=86"
#ifdef __APPLE__
         ":symbolize=0"
#endif
         ;
}

/* Send one runtime's reports to fd, and make it load its symbolizer and module list now. */
static void san_route(void *h, int fd) {
  void (*set)(void *) = (void (*)(void *))dlsym(h, "__sanitizer_set_report_fd");
  void (*sym)(void *, const char *, char *, size_t) =
      (void (*)(void *, const char *, char *, size_t))dlsym(h, "__sanitizer_symbolize_pc");
  if (set != NULL) set((void *)(intptr_t)fd);
  if (sym != NULL) {
    char buf[256];
    sym(__builtin_return_address(0), "%p %F %L", buf, sizeof buf);
  }
}

__attribute__((constructor)) static void san_open_report(void) {
  char p[4096];
  snprintf(p, sizeof p, "%s/%s.%ld.log", LEANPDF_SAN_LOG_DIR, LEANPDF_SAN_EXE, (long)getpid());
  int fd = open(p, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0644);
  if (fd < 0) return;
  /* Above the low descriptors, which the programs may inherit or use. */
  int hi = fcntl(fd, F_DUPFD_CLOEXEC, 20);
  if (hi >= 0) { close(fd); fd = hi; }
  san_route(RTLD_DEFAULT, fd);
  /* gcc links ASan and UBSan as two libraries, each with a report file of its own; UBSan's first
   * report closes the descriptor that ASan has, so each gets its own. clang has one library. */
  void *ub = dlopen("libubsan.so.1", RTLD_LAZY | RTLD_NOLOAD);
  if (ub != NULL) {
    int fd2 = fcntl(fd, F_DUPFD_CLOEXEC, 20);
    if (fd2 >= 0) san_route(ub, fd2);
  }
  san_fd = fd;
}

#ifdef LEANPDF_SAN_WORKER
#include "../NATIVE/c/leanpdf_assert.h"
#include <lean/lean.h>

lean_obj_res leanpdf_san_real_confine(void);
lean_obj_res leanpdf_san_real_arm_cpu(void);
lean_obj_res leanpdf_worker_confine(void);
lean_obj_res leanpdf_worker_arm_cpu(void);
void __sanitizer_print_stack_trace(void);

static pthread_mutex_t san_mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_t san_thread; /* the request thread */
static uint64_t san_taken;   /* when it took its last request (s); 0: none yet */
static volatile sig_atomic_t san_level;

static uint64_t san_now(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (uint64_t)ts.tv_sec + 1;
}
static void san_put(const char *s) {
  if (san_fd >= 0) { ssize_t w = write(san_fd, s, strlen(s)); (void)w; }
}
static void san_on_stall(int sig) {
  (void)sig;
  char b[160];
  snprintf(b, sizeof b, "leanpdf sanitizer build: no new request for %d s; the request thread is at:\n",
           (int)san_level * LEANPDF_SAN_STALL_S);
  san_put(b);
  __sanitizer_print_stack_trace();
  san_put("leanpdf sanitizer build: end of stack\n");
}
static void *san_watch(void *arg) {
  (void)arg;
  uint64_t seen = 0;
  int level = 0;
  for (;;) {
    struct timespec ts = { 0, 250000000 };
    nanosleep(&ts, NULL);
    pthread_mutex_lock(&san_mu);
    uint64_t t = san_taken;
    pthread_t who = san_thread;
    pthread_mutex_unlock(&san_mu);
    if (t == 0) continue;
    if (t != seen) { seen = t; level = 0; }
    if (level < 3 && san_now() - t >= (uint64_t)(level + 1) * LEANPDF_SAN_STALL_S) {
      san_level = ++level;
      pthread_kill(who, SIGUSR2);
    }
  }
  return NULL;
}

lean_obj_res leanpdf_worker_arm_cpu(void) {
  pthread_mutex_lock(&san_mu);
  san_thread = pthread_self();
  san_taken = san_now();
  pthread_mutex_unlock(&san_mu);
  return leanpdf_san_real_arm_cpu();
}

#if LEANPDF_SAN_SELFTEST == 1
__attribute__((noinline)) void leanpdf_selftest_fault(void);
__attribute__((noinline)) void leanpdf_selftest_fault(void) {
  /* A one-byte store one past the end, through a pointer that UBSan's object-size check cannot
   * follow (it would report first); not an overlong memset, which a fortified gcc build reports as
   * "unknown-crash" (13.c2). The store is volatile: gcc removes a plain one right before `free`. */
  static volatile size_t n = 16;
  char *volatile p = malloc(n);
  memset(p, 0, n);
  ((volatile char *)p)[n] = 1;
  free(p);
}
#elif LEANPDF_SAN_SELFTEST == 2
__attribute__((noinline)) void leanpdf_selftest_fault(void);
__attribute__((noinline)) void leanpdf_selftest_fault(void) {
  static volatile int by = 40, sink;
  sink = 1 << by;
  (void)sink;
}
#elif LEANPDF_SAN_SELFTEST == 3
__attribute__((noinline)) void leanpdf_selftest_fault(void);
__attribute__((noinline)) void leanpdf_selftest_fault(void) {
  lean_dec(leanpdf_worker_arm_cpu());
  time_t end = time(NULL) + 3 * LEANPDF_SAN_STALL_S + 2;
  struct timespec ts = { 0, 100000000 };
  while (time(NULL) < end) nanosleep(&ts, NULL);
}
#endif

lean_obj_res leanpdf_worker_confine(void) {
  struct sigaction sa;
  memset(&sa, 0, sizeof sa);
  sa.sa_handler = san_on_stall;
  sa.sa_flags = SA_RESTART;
  sigemptyset(&sa.sa_mask);
  pthread_t t;
  if (sigaction(SIGUSR2, &sa, NULL) != 0 || pthread_create(&t, NULL, san_watch, NULL) != 0)
    san_put("leanpdf sanitizer build: cannot watch for stalls\n");
  lean_obj_res r = leanpdf_san_real_confine();
#ifdef LEANPDF_SAN_SELFTEST
  leanpdf_selftest_fault();
#endif
  return r;
}
#endif
