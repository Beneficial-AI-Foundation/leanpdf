/*
 * dispatch.h — Linux stand-in for the few libdispatch names that the C API glue
 * (SRC/NATIVE/macos/leanpdf_*.c) and its C tests use (tasks 13.11, 29.3, 29.15). Test-only:
 * SRC/TOOLS/assert-abort-test.sh compiles the glue with it and looks at the objects;
 * SRC/TOOLS/sanitize.sh runs core_test, view_test and marks_test over ../dispatch_shim.c.
 * macOS uses the real libdispatch. No blocks (`^`), so select_test is not built against it.
 */
#ifndef LEANPDF_LINUX_DISPATCH_H
#define LEANPDF_LINUX_DISPATCH_H
#include <stdint.h>

typedef struct dispatch_queue_s *dispatch_queue_t;
typedef struct dispatch_semaphore_s *dispatch_semaphore_t;
typedef void *dispatch_queue_attr_t;
typedef void (*dispatch_function_t)(void *);
typedef uint64_t dispatch_time_t;

#define DISPATCH_QUEUE_SERIAL ((dispatch_queue_attr_t)0)
#define DISPATCH_TIME_NOW ((dispatch_time_t)0)
#define DISPATCH_TIME_FOREVER (~(dispatch_time_t)0)
#ifdef __APPLE__ /* only `sanitize.sh --stand-in`, which tries the stand-in out on a Mac */
#include <sys/qos.h>
#else
#define QOS_CLASS_USER_INITIATED 0x19
#define QOS_CLASS_DEFAULT 0x15
#define QOS_CLASS_UTILITY 0x11
#endif

/* A serial queue (one job at a time, in order) on its own thread. */
dispatch_queue_t dispatch_queue_create(const char *label, dispatch_queue_attr_t attr);
/* The concurrent queue: every job on a new thread. */
dispatch_queue_t dispatch_get_global_queue(intptr_t identifier, uintptr_t flags);
void dispatch_async_f(dispatch_queue_t queue, void *context, dispatch_function_t work);
/* Reference counts are kept but objects are never freed (test processes are short-lived). */
void dispatch_retain(void *object);
void dispatch_release(void *object);
/* Serial queues only: no new job starts between the two; a running one goes on. */
void dispatch_suspend(void *object);
void dispatch_resume(void *object);

dispatch_semaphore_t dispatch_semaphore_create(intptr_t value);
intptr_t dispatch_semaphore_signal(dispatch_semaphore_t dsema);
/* 0 when the semaphore was taken, non-zero on timeout. */
intptr_t dispatch_semaphore_wait(dispatch_semaphore_t dsema, dispatch_time_t timeout);
/* CLOCK_MONOTONIC nanoseconds: `when` (DISPATCH_TIME_NOW: now) + delta. */
dispatch_time_t dispatch_time(dispatch_time_t when, int64_t delta);

#endif
