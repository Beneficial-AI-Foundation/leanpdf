/*
 * assert-abort-probe.c — test-only (Phase 29, task 29.3; from the old branch's task 13.62):
 * a failing assert, for SRC/TOOLS/assert-abort-test.sh. Never part of a release build.
 *
 * Two forms:
 *   default                       for a copy of the production `worker` linked with
 *                                 -Wl,--wrap=leanpdf_worker_confine (Linux): after the real
 *                                 confinement succeeded, and before the worker reads its
 *                                 first request, a `lean.h` inline function fails its assert;
 *   -DLEANPDF_ASSERT_STANDALONE   a program of its own whose main fails an assert (every
 *                                 platform).
 * Each is compiled twice:
 *   as it is                      with leanpdf_assert.h before lean.h, as our C files: must
 *                                 abort without reading stdin;
 *   -DLEANPDF_PLAIN_LEAN_ASSERT   lean.h's own assert (the runtime's lean_notify_assert): the
 *                                 control, which reads a `C` from stdin and continues.
 * If execution gets past the assert, the probe says "CONTINUED" on stderr.
 */
#ifndef LEANPDF_PLAIN_LEAN_ASSERT
#include "../NATIVE/c/leanpdf_assert.h"
#endif
#include <lean/lean.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Volatile, so that the compiler cannot decide the check. */
volatile size_t leanpdf_assert_probe_index = 1;

#ifdef LEANPDF_ASSERT_STANDALONE

int main(void) {
#ifdef _WIN32
  /* As the constructor in worker_sandbox.c: abort() without a message box or error report. */
  _set_abort_behavior(0, _WRITE_ABORT_MSG | _CALL_REPORTFAULT);
#endif
  assert(leanpdf_assert_probe_index < 1);
  fputs("assert-abort-probe: CONTINUED past a failed assertion\n", stderr);
  return 0;
}

#else
#include <unistd.h>

lean_obj_res __real_leanpdf_worker_confine(void);
volatile void *leanpdf_assert_probe_sink;

static void probe_say(const char *s) {
  ssize_t w = write(2, s, strlen(s));
  (void)w;
}

lean_obj_res __wrap_leanpdf_worker_confine(void) {
  lean_obj_res r = __real_leanpdf_worker_confine();
  if (!lean_io_result_is_ok(r)) return r;
  probe_say("assert-abort-probe: confined; failing an assert now\n");
  lean_object *a = lean_mk_empty_array();
  /* assert(i < lean_array_size(o)) in lean.h. Past the assert (the control only) the slot one
   * past the end is read from the allocator's block but never dereferenced. */
  leanpdf_assert_probe_sink = (void *)lean_array_get_core(a, leanpdf_assert_probe_index);
  probe_say("assert-abort-probe: CONTINUED past a failed assertion\n");
  lean_dec(a);
  return r;
}
#endif
