/*
 * leanpdf_assert.h — a failed `assert` ends the process; it never asks (Phase 29, task 29.3;
 * brought over from the old branch's tasks 13.62 and 13.65).
 *
 * `lean.h` defines `assert` only when nothing defined it before (`#ifndef assert`), as a call
 * to the Lean runtime's `lean_notify_assert`. That function prints "LEAN ASSERTION VIOLATION",
 * then "(C)ontinue, (A)bort/exit, (S)top/trap" and reads the answer from **stdin**: `C`
 * continues past the violated assertion. In the worker stdin is the request pipe, which
 * carries the document's bytes, so the answer would come from them.
 *
 * Including this header **before** `<lean/lean.h>` (or passing it with `-include`) makes
 * `assert` this file's macro instead: on failure it writes the same first lines
 * ("LEAN ASSERTION VIOLATION", file, line, condition) to descriptor 2 and calls abort().
 * Nothing is read. With `NDEBUG` (Lake's release flags for the C that Lean generates)
 * `assert` expands to nothing, as before; our C is compiled without it and keeps its checks.
 *
 * Included first by every C file of `SRC/NATIVE/c` and `SRC/NATIVE/macos`. Lake does not
 * trace included headers, so `lakefile.lean` adds this file to the C targets' trace
 * (`ourCTrace`). `SRC/TOOLS/assert-abort-test.sh` checks that no object of ours references
 * `lean_notify_assert` and that an assertion failing with `C` bytes waiting on stdin aborts
 * with the bytes unread.
 *
 * Header-only (static functions per translation unit) so that it needs no extra object in any
 * link. Plain C; no Lean types.
 */
#ifndef LEANPDF_ASSERT_H
#define LEANPDF_ASSERT_H

#ifdef assert
#undef assert
#endif

#ifdef NDEBUG
#define assert(expr) ((void)0)
#else
/* The unbuffered write to a descriptor. Lean's bundled clang ships no C library headers (it
 * compiles worker_sandbox.c on Windows when there is no CLANG64 environment), so without the
 * header the function is declared by hand; abort is the compiler's builtin everywhere. The
 * Windows C runtime (UCRT) calls it `_write`, with `unsigned int` for the count. */
#if defined(_WIN32)
#if defined(__has_include)
#if __has_include(<io.h>)
#include <io.h>
#define LEANPDF_ASSERT_HAVE_WRITE 1
#endif
#endif
#ifndef LEANPDF_ASSERT_HAVE_WRITE
extern int _write(int fd, const void *buf, unsigned int n);
#endif
#define LEANPDF_ASSERT_WRITE(s, n) ((long)_write(2, (s), (unsigned int)(n)))
#else
#if defined(__has_include)
#if __has_include(<unistd.h>)
#include <unistd.h>
#define LEANPDF_ASSERT_HAVE_WRITE 1
#endif
#endif
#ifndef LEANPDF_ASSERT_HAVE_WRITE
extern long write(int fd, const void *buf, __SIZE_TYPE__ n);
#endif
#define LEANPDF_ASSERT_WRITE(s, n) ((long)write(2, (s), (n)))
#endif

/* Write a NUL-terminated string to descriptor 2 (write(2) is allowed in the confined worker;
 * no stdio lock, no allocation). */
static inline void leanpdf_assert_say(const char *s) {
  __SIZE_TYPE__ n = 0;
  while (s[n] != 0) n++;
  while (n > 0) {
    long w = LEANPDF_ASSERT_WRITE(s, n);
    if (w <= 0) return;
    s += w;
    n -= (__SIZE_TYPE__)w;
  }
}

/* The failure path: the message, then abort() (SIGABRT; the worker's handler leaves its own
 * line and re-raises, or on Windows exits with status 134). noinline + cold keep it out of
 * the hot paths. */
__attribute__((noreturn, noinline, cold, unused)) static void
leanpdf_assert_fail(const char *file, int line, const char *cond) {
  char num[24];
  int i = (int)sizeof num - 1;
  unsigned v = line < 0 ? 0u : (unsigned)line;
  num[i] = 0;
  do { num[--i] = (char)('0' + v % 10u); v /= 10u; } while (v != 0 && i > 0);
  leanpdf_assert_say("LEAN ASSERTION VIOLATION\nFile: ");
  leanpdf_assert_say(file);
  leanpdf_assert_say("\nLine: ");
  leanpdf_assert_say(num + i);
  leanpdf_assert_say("\n");
  leanpdf_assert_say(cond);
  leanpdf_assert_say("\nnon-interactive abort (leanpdf_assert.h)\n");
  __builtin_abort();
}

#define assert(expr) \
  ((__builtin_expect(!!(expr), 1)) ? (void)0 : leanpdf_assert_fail(__FILE__, __LINE__, #expr))
#endif

#endif /* LEANPDF_ASSERT_H */
