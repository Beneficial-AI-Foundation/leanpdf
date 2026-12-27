/*
 * worker_sandbox.c — confinement of the leanpdf document worker (trusted, hand-written,
 * unverified; task 12.2b, Plan.md §6 Phase 12 "Restricted, stoppable document worker").
 *
 * Linked only into the `worker` executable (and, compiled a second time with
 * -DLEANPDF_WORKER_PROBE, into the test-only `worker-probe` executable); see `lakefile.lean`.
 * The Lean side is `LeanPdf.Shell.Worker.Sandbox`; the design is in `SRC/DOC/safety.md` §2.4.
 *
 *   leanpdf_worker_env_count : IO UInt32   — number of entries in `environ`
 *   leanpdf_worker_confine   : IO String   — drop privileges for good, or fail (IO error);
 *                                            returns a one-line description of the mechanism
 *   leanpdf_worker_fence     : UInt64 → UInt32 → IO String — task 12.3: the worker's memory
 *                                            ceiling (bytes) and per-request CPU time (s),
 *                                            outside Lean's cost model; called before confine
 *   leanpdf_worker_arm_cpu   : IO Unit      — re-arm the CPU fence before a request
 *   leanpdf_probe_tcp, leanpdf_probe_listen,
 *   leanpdf_probe_prlimit,
 *   leanpdf_probe_open_process,
 *   leanpdf_probe_weaken                   — test-only, compiled only with
 *                                            -DLEANPDF_WORKER_PROBE (`worker-probe`)
 *
 * macOS: `sandbox_init` with the SBPL profile below: `(deny default)` and nothing allowed
 *   at all. Read/write on already-open descriptors
 *   (stdin/stdout/stderr) is not a sandbox operation, so the request loop keeps working;
 *   every file open, network operation, process spawn and IPC lookup is refused.
 *   `sandbox_init` is deprecated but still works (Chromium's macOS sandbox uses the same SPI).
 * Linux: `PR_SET_NO_NEW_PRIVS`, then a seccomp-bpf allowlist installed on every thread
 *   (`SECCOMP_FILTER_FLAG_TSYNC`; the Lean runtime already runs threads). Unlisted syscalls
 *   fail with EPERM; a foreign architecture or an x32 syscall kills the process. Before
 *   the filter: RLIMIT_CORE 0, PR_SET_DUMPABLE 0, and SIGXCPU/SIGABRT handlers that leave
 *   one line on stderr (task 12.c1). Written on macOS; exercised only by Linux CI.
 * Windows (task 20.4): a two-stage worker, AppContainer + job object, verified by the
 *   confined stage; see the Windows arm below.
 * Elsewhere, or when the Linux headers (or, on Windows, the SDK headers) are missing:
 *   confinement fails, so the worker refuses to serve.
 *
 * Lean calling conventions (Lean 4.36): the IO world token is erased, so an `IO α` extern
 * with no explicit arguments is `f(void)`; results are IO result objects; `UInt32`
 * arguments and results are unboxed `uint32_t` inside the IO result (boxed with
 * `lean_box_uint32`).
 */
#if defined(__linux__) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE
#endif
#include "leanpdf_assert.h" /* before lean.h: a failed assert aborts, never reads stdin */
#include <lean/lean.h>

/* ------------------------------------------------------------------------------------ */
#if defined(_WIN32) && defined(LEANPDF_WIN_SDK)
/* Windows (task 20.4; ledger Decisions 2026-12-15 (20.1) (a), (f), (h)): a two-stage worker.
 *
 * Compiled with the MSYS2 CLANG64 environment's clang and its MinGW-w64 headers (UCRT, as
 * Lean's own Windows toolchain), selected by the lakefile, which then defines LEANPDF_WIN_SDK:
 * Lean's Windows sysroot has no Windows SDK or C library headers (ledger Gotchas 20.2, 20.6),
 * and the structures used here (STARTUPINFOEXW, SECURITY_CAPABILITIES,
 * JOBOBJECT_EXTENDED_LIMIT_INFORMATION, PROCESS_MEMORY_COUNTERS_EX, TOKEN_PRIVILEGES, …) are
 * not worth declaring by hand. Lean's clang/lld still links the object.
 *
 * A Windows process cannot put itself into an AppContainer, so `leanpdf_worker_confine` has two
 * arms, chosen by `TokenIsAppContainer` of the process's own token:
 *
 * Stage 1 (not in an AppContainer: the process the client spawned). It never reads stdin and
 *   never returns to Lean. It creates a job object (kill on job close, one active process, die
 *   on unhandled exception, a per-process commit limit when a memory fence was asked for, and
 *   every UI restriction), creates (or finds) the AppContainer profile `LeanPDF.Worker`
 *   (`CreateAppContainerProfile`; without a profile CreateProcessW fails, measured) and its
 *   SID, and starts its own
 *   executable again with its own command line (`GetCommandLineW`), an empty environment block,
 *   no console (`DETACHED_PROCESS`), suspended, with the attributes SECURITY_CAPABILITIES (that
 *   SID, zero capabilities), HANDLE_LIST (exactly the standard handles), JOB_LIST (the job),
 *   CHILD_PROCESS_POLICY = restricted and the mitigation PROHIBIT_DYNAMIC_CODE (left out only
 *   under x64 emulation on an ARM64 machine, `sp_x64_on_arm64`: the emulator translates x64
 *   code at run time and the mitigation kills the process with 0xC0000604; ledger Decisions
 *   2026-12-15 (21.5b)). It resumes the
 *   child, waits for it and ends with its exit status (`ExitProcess`). Only stage 1 holds the
 *   job handle (not inheritable): when the client kills stage 1, the kernel kills stage 2. Any
 *   failure is an IO error, so the worker exits 4.
 * Stage 2 (in an AppContainer). It checks its confinement: an AppContainer token whose SID is
 *   `LeanPDF.Worker`'s, zero capabilities, a member of a job whose limits (queried with
 *   `QueryInformationJobObject(NULL, …)`) include kill on close, one active process, die on
 *   unhandled exception, the commit limit (when fenced) and every UI restriction, and dynamic
 *   code prohibited (`GetProcessMitigationPolicy`) unless x64 is emulated on ARM64. Then it
 *   removes every privilege from its token. Any failed check is an IO error (exit 4). Stage 2
 *   never starts another process: it has no job handle, the job admits one process and the
 *   child-process policy forbids it.
 *
 * Fences (`leanpdf_worker_fence`, before `confine` in both stages). In stage 1 it only records
 *   the values and stage 1's own commit (`PrivateUsage`), from which stage 1 sets the job's
 *   commit limit: commit at fence time + 2 · mem_bytes (relative, like the Linux RLIMIT_DATA
 *   backstop), plus LEANPDF_EMULATION_COMMIT_MARGIN under x64 emulation on ARM64. It starts no thread in stage 1, so nothing can end stage 1 while it waits. In
 *   stage 2 it starts one watchdog thread that, every 10 ms, reads `PrivateUsage`
 *   (`GetProcessMemoryInfo`) and ends the process with status 6 above mem_bytes, and reads the
 *   process's CPU time (`GetProcessTimes`, user + kernel) and ends it with status 7 when the
 *   current request has used more than cpu_s seconds; `leanpdf_worker_arm_cpu` re-arms that
 *   per request. The job's commit limit is the kernel backstop of the memory fence (an
 *   allocation above it fails).
 *
 * Abort (Decisions 20.1 (h)): the UCRT's abort() exits with status 3, which is the worker's
 *   "non-empty environment" status. A constructor of this object (so in `worker` and
 *   `worker-probe` only) turns off abort's message box and error report and installs a SIGABRT
 *   handler that writes one line and ends the process with status 134 (128 + SIGABRT, as on
 *   POSIX). It also turns off the critical-error and GP-fault dialogs (`SetErrorMode`).
 */
#define WIN32_LEAN_AND_MEAN
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#ifdef LEANPDF_WORKER_PROBE
#include <winsock2.h>
#include <ws2tcpip.h>
#endif
#include <windows.h>
#include <psapi.h>
#include <sddl.h>
#include <shlobj.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <userenv.h>

/* The AppContainer name of the worker (its profile is created on first use; its SID is
 * derived from it). */
#define LEANPDF_APPCONTAINER L"LeanPDF.Worker"
#define LEANPDF_APPCONTAINER_A "LeanPDF.Worker"

/* The job's limit flags that stage 2 requires (plus JOB_OBJECT_LIMIT_PROCESS_MEMORY when a
 * memory fence was asked for). */
#define LEANPDF_JOB_FLAGS (JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE | JOB_OBJECT_LIMIT_ACTIVE_PROCESS | \
                           JOB_OBJECT_LIMIT_DIE_ON_UNHANDLED_EXCEPTION)

static lean_obj_res leanpdf_io_fail(const char *msg) {
  return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(msg)));
}

/* A small fixed-size text buffer (no <stdio.h> formatting: plain appends). */
typedef struct {
  char b[2048];
  size_t n;
} sp_buf;

static void sp_s(sp_buf *s, const char *t) {
  while (*t != 0 && s->n + 1 < sizeof s->b) s->b[s->n++] = *t++;
  s->b[s->n] = 0;
}

static void sp_u(sp_buf *s, unsigned long long v) {
  char t[24];
  int i = 23;
  t[i] = 0;
  do {
    t[--i] = (char)('0' + v % 10);
    v /= 10;
  } while (v != 0);
  sp_s(s, t + i);
}

static void sp_mib(sp_buf *s, unsigned long long bytes) {
  sp_u(s, bytes >> 20);
  sp_s(s, " MiB");
}

/* "<what> failed: error N (<system message>)". */
static void sp_err(sp_buf *s, const char *what, DWORD e) {
  sp_s(s, what);
  sp_s(s, " failed: error ");
  sp_u(s, e);
  char m[256];
  DWORD k = FormatMessageA(FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS, NULL, e,
                           0, m, sizeof m, NULL);
  while (k > 0 && (m[k - 1] == '\r' || m[k - 1] == '\n' || m[k - 1] == ' ' || m[k - 1] == '.'))
    k--;
  if (k > 0) {
    m[k] = 0;
    sp_s(s, " (");
    sp_s(s, m);
    sp_s(s, ")");
  }
}

static lean_obj_res sp_fail_buf(const sp_buf *s) { return leanpdf_io_fail(s->b); }

static lean_obj_res sp_fail_last(const char *prefix, const char *what) {
  DWORD e = GetLastError();
  sp_buf s = {{0}, 0};
  sp_s(&s, prefix);
  sp_err(&s, what, e);
  return sp_fail_buf(&s);
}

/* One line on stderr (also from the watchdog and the abort handler: WriteFile only). */
static void leanpdf_say(const char *m) {
  HANDLE h = GetStdHandle(STD_ERROR_HANDLE);
  if (h == NULL || h == INVALID_HANDLE_VALUE) return;
  DWORD len = 0;
  while (m[len] != 0) len++;
  DWORD w = 0;
  WriteFile(h, m, len, &w, NULL);
}

/* End the process now with `code` (no atexit handlers, no DLL detach). */
static void sp_die(UINT code) {
  TerminateProcess(GetCurrentProcess(), code);
  _exit((int)code);
}

/* --- abort (Decisions 20.1 (h)) -------------------------------------------------------- */

static void leanpdf_on_abort(int sig) {
  (void)sig;
  leanpdf_say("leanpdf worker: SIGABRT: the runtime aborted\n");
  sp_die(134);
}

__attribute__((constructor)) static void leanpdf_win_startup(void) {
  _set_abort_behavior(0, _WRITE_ABORT_MSG | _CALL_REPORTFAULT);
  signal(SIGABRT, leanpdf_on_abort);
  SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
}

/* --- environment ----------------------------------------------------------------------- */

static int sp_in_appcontainer(void);

/* The variables stage 2 removed from its environment (names, ", "-separated). */
static sp_buf leanpdf_env_removed = {{0}, 0};
static uint32_t leanpdf_env_removed_n = 0;

/* 1 when this process is x64 code emulated on an ARM64 machine, else 0 (also when Windows
 * cannot tell: then the environment check stays strict). Measured on Windows 11 ARM64 (build
 * 26300, ledger Decisions 2026-12-15 (21.5b)): `IsWow64Process2` reports the process machine
 * IMAGE_FILE_MACHINE_UNKNOWN for x64 code on ARM64 (x64 emulation is not WOW64) and the native
 * machine ARM64, so the process's own machine comes from `GetProcessInformation
 * (ProcessMachineTypeInfo)`, which reports AMD64. */
static int sp_x64_on_arm64(void) {
  USHORT pm = 0, nm = 0;
  if (!IsWow64Process2(GetCurrentProcess(), &pm, &nm)) return 0;
  if (nm != IMAGE_FILE_MACHINE_ARM64) return 0;
  PROCESS_MACHINE_INFORMATION pmi;
  ZeroMemory(&pmi, sizeof pmi);
  if (!GetProcessInformation(GetCurrentProcess(), ProcessMachineTypeInfo, &pmi, sizeof pmi))
    return 0;
  return pmi.ProcessMachine == IMAGE_FILE_MACHINE_AMD64 ? 1 : 0;
}

/* The one entry Windows adds to the environment of every emulated x64 process, also when the
 * parent passes an empty block (measured; ledger Gotchas, "x64 emulation"). */
static const wchar_t sp_emulation_entry[] = L"PROCESSOR_ARCHITECTURE=AMD64";

/* Number of entries of the process's environment block (what the spawner passed), not of the
 * C runtime's copy.
 *
 * Outside an AppContainer (stage 1, the client's child), and only when `sp_x64_on_arm64`, the
 * one entry `PROCESSOR_ARCHITECTURE=AMD64` (exactly this name and value, case-sensitive, at most
 * once) is not counted: Windows adds it to every emulated x64 process, it carries nothing from
 * the client, and the worker cannot start under emulation otherwise (ledger Decisions
 * 2026-12-15 (21.5b), option A). Any other entry, a second copy, or the same entry on a native
 * machine is counted, so the worker still exits 3.
 *
 * Stage 2 (in an AppContainer) first removes every variable it has, from the block and from
 * the C runtime's copy: its environment is not the client's but stage 1's fixed block
 * (`LOCALAPPDATA` only, which CreateProcessW requires; see `sp_stage1`) as the system adjusted
 * it for the AppContainer, and stage 1 itself ran the same check on the client's environment
 * (it must be empty) before it started stage 2. What was removed is named in stage 2's
 * mechanism line. A process outside an AppContainer (the client's child, stage 1) removes
 * nothing. */
lean_obj_res leanpdf_worker_env_count(void) {
  if (sp_in_appcontainer() == 1) {
    wchar_t *blk = GetEnvironmentStringsW();
    if (blk != NULL) {
      /* Collect the names first (the block is a snapshot). */
      wchar_t names[64][128];
      int nn = 0;
      const wchar_t *e = blk;
      while (*e != L'\0' && nn < 64) {
        /* A name may start with '=' (the per-drive current directories, "=C:=C:\"). */
        size_t k = 0;
        if (e[0] == L'=') names[nn][k++] = L'=';
        while (e[k] != L'\0' && e[k] != L'=' && k + 1 < 128) {
          names[nn][k] = e[k];
          k++;
        }
        names[nn][k] = 0;
        nn++;
        while (*e != L'\0') e++;
        e++;
      }
      FreeEnvironmentStringsW(blk);
      for (int i = 0; i < nn; i++) {
        SetEnvironmentVariableW(names[i], NULL);
        _wputenv_s(names[i], L"");
        char a[128];
        int j = 0;
        for (; names[i][j] != 0 && j < 127; j++) a[j] = names[i][j] < 128 ? (char)names[i][j] : '?';
        a[j] = 0;
        if (leanpdf_env_removed.n > 0) sp_s(&leanpdf_env_removed, ", ");
        sp_s(&leanpdf_env_removed, a);
        leanpdf_env_removed_n++;
      }
    }
  }
  int may_skip = sp_in_appcontainer() == 0 && sp_x64_on_arm64() == 1;
  uint32_t n = 0;
  wchar_t *block = GetEnvironmentStringsW();
  if (block != NULL) {
    const wchar_t *e = block;
    while (*e != L'\0' && n < UINT32_MAX) {
      const wchar_t *start = e;
      while (*e != L'\0') e++;
      e++;
      if (may_skip && wcscmp(start, sp_emulation_entry) == 0) {
        may_skip = 0; /* at most once */
        continue;
      }
      n++;
    }
    FreeEnvironmentStringsW(block);
  }
  return lean_io_result_mk_ok(lean_box_uint32(n));
}

/* --- token helpers --------------------------------------------------------------------- */

/* 1 if the process token is an AppContainer token, 0 if not, -1 (last error set) on failure. */
static int sp_in_appcontainer(void) {
  HANDLE tok;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &tok)) return -1;
  DWORD is = 0, len = 0;
  BOOL ok = GetTokenInformation(tok, TokenIsAppContainer, &is, sizeof is, &len);
  DWORD e = GetLastError();
  CloseHandle(tok);
  if (!ok) {
    SetLastError(e);
    return -1;
  }
  return is != 0 ? 1 : 0;
}

/* GetTokenInformation into a heap buffer (HeapFree it); NULL on failure (last error set). */
static void *sp_token_info(HANDLE tok, TOKEN_INFORMATION_CLASS cls) {
  DWORD len = 0;
  GetTokenInformation(tok, cls, NULL, 0, &len);
  if (len == 0) return NULL;
  void *p = HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, len);
  if (p == NULL) {
    SetLastError(ERROR_NOT_ENOUGH_MEMORY);
    return NULL;
  }
  if (!GetTokenInformation(tok, cls, p, len, &len)) {
    DWORD e = GetLastError();
    HeapFree(GetProcessHeap(), 0, p);
    SetLastError(e);
    return NULL;
  }
  return p;
}

/* --- fences ---------------------------------------------------------------------------- */

static uint64_t leanpdf_mem_ceiling = 0;   /* bytes; 0: no memory fence */
static uint32_t leanpdf_cpu_s = 0;         /* seconds per request; 0: no CPU fence */
static uint64_t leanpdf_commit_at_fence = 0;

/* Added to the job's commit limit under x64 emulation on ARM64 (ledger Decisions 2026-12-15
 * (21.5b), the human: "Raise it, emulation only"). The emulator makes stage 2 start larger than
 * stage 1, whose commit the limit is based on: measured on Windows 11 ARM64 build 26300, stage 1
 * 35 MiB and stage 2 51 MiB at start (on GitHub's native runner both 23 MiB). Without the margin a
 * large allocation reaches the backstop before the watchdog sees it, and the worker dies with
 * "out of memory" (exit 1) instead of the memory fence's status 6. 64 MiB is four times the
 * measured difference. */
#define LEANPDF_EMULATION_COMMIT_MARGIN ((uint64_t)64 << 20)
static volatile LONG64 leanpdf_cpu_base = 0; /* process CPU time (100 ns) at the last arm */
static int leanpdf_watchdog_started = 0;

/* a + k · b, saturating. */
static uint64_t leanpdf_sat_add_mul(uint64_t a, uint64_t k, uint64_t b) {
  if (b != 0 && k > (UINT64_MAX - a) / b) return UINT64_MAX;
  return a + k * b;
}

/* The process's private commit (bytes); -1 on failure. */
static int sp_commit(uint64_t *out) {
  PROCESS_MEMORY_COUNTERS_EX pmc;
  ZeroMemory(&pmc, sizeof pmc);
  pmc.cb = sizeof pmc;
  if (!GetProcessMemoryInfo(GetCurrentProcess(), (PROCESS_MEMORY_COUNTERS *)&pmc, sizeof pmc))
    return -1;
  *out = (uint64_t)pmc.PrivateUsage;
  return 0;
}

/* The process's CPU time so far (user + kernel, 100 ns units); -1 on failure. */
static int sp_cpu_time(uint64_t *out) {
  FILETIME c, x, k, u;
  if (!GetProcessTimes(GetCurrentProcess(), &c, &x, &k, &u)) return -1;
  uint64_t kk = ((uint64_t)k.dwHighDateTime << 32) | k.dwLowDateTime;
  uint64_t uu = ((uint64_t)u.dwHighDateTime << 32) | u.dwLowDateTime;
  *out = kk + uu;
  return 0;
}

static int sp_arm_cpu_now(void) {
  uint64_t t;
  if (sp_cpu_time(&t) != 0) return -1;
  InterlockedExchange64(&leanpdf_cpu_base, (LONG64)t);
  return 0;
}

static DWORD WINAPI leanpdf_watchdog(LPVOID arg) {
  (void)arg;
  for (;;) {
    if (leanpdf_mem_ceiling > 0) {
      uint64_t used = 0;
      if (sp_commit(&used) != 0) {
        leanpdf_say("leanpdf worker: memory fence: the watchdog cannot read the commit\n");
        sp_die(6);
      }
      if (used > leanpdf_mem_ceiling) {
        sp_buf s = {{0}, 0};
        sp_s(&s, "leanpdf worker: memory ceiling exceeded (");
        sp_u(&s, used >> 20);
        sp_s(&s, " MiB > ");
        sp_u(&s, leanpdf_mem_ceiling >> 20);
        sp_s(&s, " MiB)\n");
        leanpdf_say(s.b);
        sp_die(6);
      }
    }
    if (leanpdf_cpu_s > 0) {
      uint64_t now = 0;
      if (sp_cpu_time(&now) != 0) {
        leanpdf_say("leanpdf worker: cpu fence: the watchdog cannot read the CPU time\n");
        sp_die(7);
      }
      uint64_t base = (uint64_t)InterlockedCompareExchange64(&leanpdf_cpu_base, 0, 0);
      if (now > base && now - base > (uint64_t)leanpdf_cpu_s * 10000000ULL) {
        sp_buf s = {{0}, 0};
        sp_s(&s, "leanpdf worker: CPU time fence: the request used more than ");
        sp_u(&s, leanpdf_cpu_s);
        sp_s(&s, " s of CPU time\n");
        leanpdf_say(s.b);
        sp_die(7);
      }
    }
    Sleep(10);
  }
  return 0;
}

lean_obj_res leanpdf_worker_arm_cpu(void) {
  if (leanpdf_cpu_s > 0 && sp_arm_cpu_now() != 0)
    leanpdf_say("leanpdf worker: cpu fence: re-arming the CPU watchdog failed\n");
  return lean_io_result_mk_ok(lean_box(0));
}

lean_obj_res leanpdf_worker_fence(uint64_t mem_bytes, uint32_t cpu_s) {
  if (mem_bytes == 0 && cpu_s == 0)
    return lean_io_result_mk_ok(lean_mk_string("no resource fence"));
  leanpdf_mem_ceiling = mem_bytes;
  leanpdf_cpu_s = cpu_s;
  if (sp_commit(&leanpdf_commit_at_fence) != 0)
    return sp_fail_last("memory fence: ", "GetProcessMemoryInfo");
  int in_ac = sp_in_appcontainer();
  if (in_ac < 0) return sp_fail_last("fence: ", "GetTokenInformation(TokenIsAppContainer)");
  sp_buf s = {{0}, 0};
  if (in_ac == 0) {
    /* Stage 1: record only; `confine` gives the values to the job and never returns. */
    sp_s(&s, "recorded for the job (stage 1)");
    return lean_io_result_mk_ok(lean_mk_string(s.b));
  }
  /* Stage 2. */
  if (mem_bytes > 0 && leanpdf_commit_at_fence > mem_bytes) {
    sp_s(&s, "memory fence: the worker already holds ");
    sp_mib(&s, leanpdf_commit_at_fence);
    sp_s(&s, ", above its ceiling of ");
    sp_mib(&s, mem_bytes);
    return sp_fail_buf(&s);
  }
  if (cpu_s > 0 && sp_arm_cpu_now() != 0) return sp_fail_last("cpu fence: ", "GetProcessTimes");
  if (!leanpdf_watchdog_started) {
    HANDLE t = CreateThread(NULL, 64 * 1024, leanpdf_watchdog, NULL,
                            STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);
    if (t == NULL) return sp_fail_last("fences: ", "CreateThread(watchdog)");
    CloseHandle(t);
    leanpdf_watchdog_started = 1;
  }
  if (mem_bytes > 0) {
    sp_s(&s, "memory: commit (PrivateUsage) watchdog ");
    sp_mib(&s, mem_bytes);
    sp_s(&s, " / 10 ms (at start ");
    sp_mib(&s, leanpdf_commit_at_fence);
    sp_s(&s, ")");
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION li;
    ZeroMemory(&li, sizeof li);
    if (QueryInformationJobObject(NULL, JobObjectExtendedLimitInformation, &li, sizeof li, NULL) &&
        (li.BasicLimitInformation.LimitFlags & JOB_OBJECT_LIMIT_PROCESS_MEMORY) != 0) {
      uint64_t lim = (uint64_t)li.ProcessMemoryLimit;
      uint64_t margin = sp_x64_on_arm64() == 1 ? LEANPDF_EMULATION_COMMIT_MARGIN : 0;
      uint64_t twice = leanpdf_sat_add_mul(margin, 2, mem_bytes);
      sp_s(&s, "; backstop: job commit limit ");
      sp_mib(&s, lim);
      sp_s(&s, " (stage 1 at start ");
      sp_mib(&s, lim > twice ? lim - twice : 0);
      sp_s(&s, margin > 0 ? " + 2x + 64 MiB for x64 emulation)" : " + 2x)");
    } else {
      sp_s(&s, "; backstop: no job commit limit found");
    }
  }
  if (cpu_s > 0) {
    if (s.n > 0) sp_s(&s, "; ");
    sp_s(&s, "cpu: process-time watchdog ");
    sp_u(&s, cpu_s);
    sp_s(&s, " s per request / 10 ms");
  }
  return lean_io_result_mk_ok(lean_mk_string(s.b));
}

/* --- probe-only weakening (worker-probe --weaken=K) ------------------------------------ */

/* 0 in `worker`. In `worker-probe`, `--weaken=K` makes stage 1 leave one part of the
 * confinement out, so that the probe can check that the worker then refuses to serve (exit 4):
 * 1 no AppContainer, 2 one capability (internetClient), 3 no UI restrictions. */
static uint32_t leanpdf_weaken = 0;

/* --- stage 1 --------------------------------------------------------------------------- */

static lean_obj_res sp_stage1(void) {
  const char *pre = "stage 1: ";
  sp_buf s = {{0}, 0};
  HANDLE heap = GetProcessHeap();
  /* (1) The job. */
  HANDLE job = CreateJobObjectW(NULL, NULL);
  if (job == NULL) return sp_fail_last(pre, "CreateJobObjectW");
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION li;
  ZeroMemory(&li, sizeof li);
  li.BasicLimitInformation.LimitFlags = LEANPDF_JOB_FLAGS;
  li.BasicLimitInformation.ActiveProcessLimit = 1;
  if (leanpdf_mem_ceiling > 0) {
    li.BasicLimitInformation.LimitFlags |= JOB_OBJECT_LIMIT_PROCESS_MEMORY;
    uint64_t lim = leanpdf_sat_add_mul(leanpdf_commit_at_fence, 2, leanpdf_mem_ceiling);
    if (sp_x64_on_arm64() == 1) lim = leanpdf_sat_add_mul(lim, 1, LEANPDF_EMULATION_COMMIT_MARGIN);
    if (lim > (uint64_t)SIZE_MAX) lim = (uint64_t)SIZE_MAX;
    li.ProcessMemoryLimit = (SIZE_T)lim;
  }
  if (!SetInformationJobObject(job, JobObjectExtendedLimitInformation, &li, sizeof li))
    return sp_fail_last(pre, "SetInformationJobObject(extended limits)");
  if (leanpdf_weaken != 3) {
    JOBOBJECT_BASIC_UI_RESTRICTIONS ui;
    ui.UIRestrictionsClass = JOB_OBJECT_UILIMIT_ALL;
    if (!SetInformationJobObject(job, JobObjectBasicUIRestrictions, &ui, sizeof ui))
      return sp_fail_last(pre, "SetInformationJobObject(UI restrictions)");
  }
  /* (2) The AppContainer profile and SID. Measured on windows-latest (CI run 49557609747):
   * with only the derived SID and no profile, CreateProcessW fails with error 2 ("The system
   * cannot find the file specified"), so the profile is created; it is per user and persists
   * (an AppContainer mapping under HKCU and a folder %LOCALAPPDATA%\Packages\leanpdf.worker),
   * and a later start finds it (ERROR_ALREADY_EXISTS) and derives the same SID.
   * The call failed once with E_UNEXPECTED (0x8000FFFF; CI run 51550680863) while another worker
   * was starting, as a save's checking worker may in the viewer, so any other failure is tried
   * again, 6 times within about 1.3 s. If the last try fails too, stage 1 fails as before: no worker
   * runs unconfined, and stage 2 checks the container it runs in. */
  PSID sid = NULL;
  HRESULT hr = E_FAIL;
  for (int attempt = 0; attempt < 6; attempt++) {
    if (attempt > 0) Sleep((DWORD)20 << attempt); /* 40, 80, 160, 320, 640 ms */
    sid = NULL;
    hr = CreateAppContainerProfile(LEANPDF_APPCONTAINER, L"LeanPDF document worker",
                                   L"LeanPDF document worker (no capabilities)", NULL, 0, &sid);
    if (hr == HRESULT_FROM_WIN32(ERROR_ALREADY_EXISTS) || (SUCCEEDED(hr) && sid != NULL)) break;
  }
  if (hr == HRESULT_FROM_WIN32(ERROR_ALREADY_EXISTS)) {
    sid = NULL;
    hr = DeriveAppContainerSidFromAppContainerName(LEANPDF_APPCONTAINER, &sid);
    if (FAILED(hr) || sid == NULL) {
      sp_s(&s, pre);
      sp_err(&s, "DeriveAppContainerSidFromAppContainerName", (DWORD)hr);
      return sp_fail_buf(&s);
    }
  } else if (FAILED(hr) || sid == NULL) {
    sp_s(&s, pre);
    sp_err(&s, "CreateAppContainerProfile", (DWORD)hr);
    return sp_fail_buf(&s);
  }
  SID_AND_ATTRIBUTES cap;
  PSID capSid = NULL;
  SECURITY_CAPABILITIES sc;
  ZeroMemory(&sc, sizeof sc);
  sc.AppContainerSid = sid;
  if (leanpdf_weaken == 2) {
    /* internetClient (S-1-15-3-1). */
    if (!ConvertStringSidToSidW(L"S-1-15-3-1", &capSid))
      return sp_fail_last(pre, "ConvertStringSidToSidW");
    cap.Sid = capSid;
    cap.Attributes = SE_GROUP_ENABLED;
    sc.Capabilities = &cap;
    sc.CapabilityCount = 1;
  }
  /* (3) The attributes. */
  HANDLE std[3] = { GetStdHandle(STD_INPUT_HANDLE), GetStdHandle(STD_OUTPUT_HANDLE),
                    GetStdHandle(STD_ERROR_HANDLE) };
  HANDLE inherit[3];
  DWORD ninherit = 0;
  for (int i = 0; i < 3; i++) {
    HANDLE h = std[i];
    if (h == NULL || h == INVALID_HANDLE_VALUE) {
      std[i] = NULL;
      continue;
    }
    int dup = 0;
    for (DWORD j = 0; j < ninherit; j++)
      if (inherit[j] == h) dup = 1;
    if (dup) continue;
    if (!SetHandleInformation(h, HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT))
      return sp_fail_last(pre, "SetHandleInformation(standard handle, inherit)");
    inherit[ninherit++] = h;
  }
  DWORD nattr = 4 + (ninherit > 0 ? 1 : 0);
  SIZE_T asize = 0;
  InitializeProcThreadAttributeList(NULL, nattr, 0, &asize);
  LPPROC_THREAD_ATTRIBUTE_LIST al = (LPPROC_THREAD_ATTRIBUTE_LIST)HeapAlloc(heap, 0, asize);
  if (al == NULL) return leanpdf_io_fail("stage 1: out of memory (attribute list)");
  if (!InitializeProcThreadAttributeList(al, nattr, 0, &asize))
    return sp_fail_last(pre, "InitializeProcThreadAttributeList");
  if (leanpdf_weaken != 1 &&
      !UpdateProcThreadAttribute(al, 0, PROC_THREAD_ATTRIBUTE_SECURITY_CAPABILITIES, &sc, sizeof sc,
                                 NULL, NULL))
    return sp_fail_last(pre, "UpdateProcThreadAttribute(SECURITY_CAPABILITIES)");
  if (ninherit > 0 &&
      !UpdateProcThreadAttribute(al, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST, inherit,
                                 ninherit * sizeof(HANDLE), NULL, NULL))
    return sp_fail_last(pre, "UpdateProcThreadAttribute(HANDLE_LIST)");
  if (!UpdateProcThreadAttribute(al, 0, PROC_THREAD_ATTRIBUTE_JOB_LIST, &job, sizeof job, NULL,
                                 NULL))
    return sp_fail_last(pre, "UpdateProcThreadAttribute(JOB_LIST)");
  DWORD childPolicy = PROCESS_CREATION_CHILD_PROCESS_RESTRICTED;
  if (!UpdateProcThreadAttribute(al, 0, PROC_THREAD_ATTRIBUTE_CHILD_PROCESS_POLICY, &childPolicy,
                                 sizeof childPolicy, NULL, NULL))
    return sp_fail_last(pre, "UpdateProcThreadAttribute(CHILD_PROCESS_POLICY)");
  /* Prohibit dynamic code, except under x64 emulation on ARM64, where the emulator's code
   * translation needs it (Decisions 2026-12-15 (21.5b); stage 2 checks and reports which). */
  DWORD64 mitigation = PROCESS_CREATION_MITIGATION_POLICY_PROHIBIT_DYNAMIC_CODE_ALWAYS_ON;
  if (sp_x64_on_arm64() == 0 &&
      !UpdateProcThreadAttribute(al, 0, PROC_THREAD_ATTRIBUTE_MITIGATION_POLICY, &mitigation,
                                 sizeof mitigation, NULL, NULL))
    return sp_fail_last(pre, "UpdateProcThreadAttribute(MITIGATION_POLICY)");
  STARTUPINFOEXW si;
  ZeroMemory(&si, sizeof si);
  si.StartupInfo.cb = sizeof si;
  si.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
  si.StartupInfo.hStdInput = std[0];
  si.StartupInfo.hStdOutput = std[1];
  si.StartupInfo.hStdError = std[2];
  si.lpAttributeList = al;
  /* The image and the command line of this process (CreateProcessW may write to the latter). */
  DWORD cap_path = 32768;
  wchar_t *path = (wchar_t *)HeapAlloc(heap, 0, cap_path * sizeof(wchar_t));
  if (path == NULL) return leanpdf_io_fail("stage 1: out of memory (module path)");
  DWORD plen = GetModuleFileNameW(NULL, path, cap_path);
  if (plen == 0 || plen >= cap_path) return sp_fail_last(pre, "GetModuleFileNameW");
  const wchar_t *cl = GetCommandLineW();
  size_t cllen = 0;
  while (cl[cllen] != 0) cllen++;
  wchar_t *cmd = (wchar_t *)HeapAlloc(heap, 0, (cllen + 1) * sizeof(wchar_t));
  if (cmd == NULL) return leanpdf_io_fail("stage 1: out of memory (command line)");
  for (size_t i = 0; i <= cllen; i++) cmd[i] = cl[i];
  /* The environment block of stage 2: exactly `LOCALAPPDATA=<the user's local app data>`.
   * Measured on windows-latest (CI run 49564495035): CreateProcessW of an AppContainer process
   * fails with error 203 (ERROR_ENVVAR_NOT_FOUND) when the block lacks LOCALAPPDATA (an empty
   * block, a NULL block with an empty environment, a block with only USERPROFILE), and succeeds
   * with LOCALAPPDATA alone. Stage 2 removes the variables it finds before its own
   * environment check (`leanpdf_worker_env_count`), and names them in its mechanism line. */
  /* FOLDERID_LocalAppData, defined here: its definition is in libuuid, which Lean's sysroot
   * does not link (measured: undefined symbol at link time). */
  static const GUID sp_folder_lad = { 0xF1B32785, 0x6FBA, 0x4FCF,
                                      { 0x9D, 0x55, 0x7B, 0x8E, 0x7F, 0x15, 0x70, 0x91 } };
  PWSTR lad = NULL;
  hr = SHGetKnownFolderPath(&sp_folder_lad, KF_FLAG_DEFAULT, NULL, &lad);
  if (FAILED(hr) || lad == NULL) {
    sp_s(&s, pre);
    sp_err(&s, "SHGetKnownFolderPath(LocalAppData)", (DWORD)hr);
    return sp_fail_buf(&s);
  }
  /* Weakened (probe, no AppContainer): an empty block, which a process outside an
   * AppContainer accepts; that child then fails as a stage 1 itself (exit 4). */
  static wchar_t empty_env[2] = { 0, 0 };
  static const wchar_t lad_name[] = L"LOCALAPPDATA=";
  size_t ladlen = 0;
  while (lad[ladlen] != 0) ladlen++;
  size_t nlen = sizeof lad_name / sizeof lad_name[0] - 1;
  wchar_t *child_env = (wchar_t *)HeapAlloc(heap, HEAP_ZERO_MEMORY,
                                            (nlen + ladlen + 2) * sizeof(wchar_t));
  if (child_env == NULL) return leanpdf_io_fail("stage 1: out of memory (environment block)");
  for (size_t i = 0; i < nlen; i++) child_env[i] = lad_name[i];
  for (size_t i = 0; i < ladlen; i++) child_env[nlen + i] = lad[i];
  CoTaskMemFree(lad);
  PROCESS_INFORMATION pi;
  ZeroMemory(&pi, sizeof pi);
  DWORD flags = EXTENDED_STARTUPINFO_PRESENT | CREATE_SUSPENDED | CREATE_UNICODE_ENVIRONMENT |
                DETACHED_PROCESS;
  if (!CreateProcessW(path, cmd, NULL, NULL, ninherit > 0 ? TRUE : FALSE, flags,
                      leanpdf_weaken == 1 ? (void *)empty_env : (void *)child_env, NULL,
                      &si.StartupInfo, &pi))
    return sp_fail_last(pre, "CreateProcessW(stage 2)");
  DeleteProcThreadAttributeList(al);
  if (ResumeThread(pi.hThread) == (DWORD)-1) {
    lean_obj_res r = sp_fail_last(pre, "ResumeThread(stage 2)");
    TerminateProcess(pi.hProcess, 4);
    return r;
  }
  CloseHandle(pi.hThread);
  /* (4) Wait, and end with stage 2's status. The job handle stays open until this process
   * ends; closing it (also when the client kills this process) kills stage 2. */
  if (WaitForSingleObject(pi.hProcess, INFINITE) != WAIT_OBJECT_0)
    return sp_fail_last(pre, "WaitForSingleObject(stage 2)");
  DWORD code = 4;
  if (!GetExitCodeProcess(pi.hProcess, &code)) return sp_fail_last(pre, "GetExitCodeProcess");
  ExitProcess(code);
  return leanpdf_io_fail("stage 1: ExitProcess returned");
}

/* --- stage 2 --------------------------------------------------------------------------- */

static lean_obj_res sp_stage2(void) {
  const char *pre = "stage 2: ";
  sp_buf s = {{0}, 0};
  HANDLE tok;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY | TOKEN_ADJUST_PRIVILEGES, &tok))
    return sp_fail_last(pre, "OpenProcessToken");
  /* The AppContainer SID is LeanPDF.Worker's. */
  TOKEN_APPCONTAINER_INFORMATION *aci =
    (TOKEN_APPCONTAINER_INFORMATION *)sp_token_info(tok, TokenAppContainerSid);
  if (aci == NULL) return sp_fail_last(pre, "GetTokenInformation(TokenAppContainerSid)");
  PSID want = NULL;
  HRESULT hr = DeriveAppContainerSidFromAppContainerName(LEANPDF_APPCONTAINER, &want);
  if (FAILED(hr) || want == NULL) {
    sp_s(&s, pre);
    sp_err(&s, "DeriveAppContainerSidFromAppContainerName", (DWORD)hr);
    return sp_fail_buf(&s);
  }
  if (aci->TokenAppContainer == NULL || !EqualSid(aci->TokenAppContainer, want))
    return leanpdf_io_fail("stage 2: the AppContainer is not " LEANPDF_APPCONTAINER_A);
  char *sidStr = NULL;
  if (!ConvertSidToStringSidA(want, &sidStr)) sidStr = NULL;
  /* Zero capabilities. */
  TOKEN_GROUPS *caps = (TOKEN_GROUPS *)sp_token_info(tok, TokenCapabilities);
  if (caps == NULL) return sp_fail_last(pre, "GetTokenInformation(TokenCapabilities)");
  if (caps->GroupCount != 0) {
    sp_s(&s, "stage 2: the AppContainer token has ");
    sp_u(&s, caps->GroupCount);
    sp_s(&s, " capabilities, 0 required");
    return sp_fail_buf(&s);
  }
  /* Integrity level (reported). */
  const char *il = "unknown";
  TOKEN_MANDATORY_LABEL *ml = (TOKEN_MANDATORY_LABEL *)sp_token_info(tok, TokenIntegrityLevel);
  if (ml != NULL) {
    DWORD n = *GetSidSubAuthorityCount(ml->Label.Sid);
    DWORD rid = n > 0 ? *GetSidSubAuthority(ml->Label.Sid, n - 1) : 0;
    il = rid < SECURITY_MANDATORY_LOW_RID ? "untrusted"
       : rid < SECURITY_MANDATORY_MEDIUM_RID ? "low"
       : rid < SECURITY_MANDATORY_HIGH_RID ? "medium" : "high or above";
  }
  /* The job and its limits. */
  BOOL inJob = FALSE;
  if (!IsProcessInJob(GetCurrentProcess(), NULL, &inJob)) return sp_fail_last(pre, "IsProcessInJob");
  if (!inJob) return leanpdf_io_fail("stage 2: the process is not in a job");
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION li;
  ZeroMemory(&li, sizeof li);
  if (!QueryInformationJobObject(NULL, JobObjectExtendedLimitInformation, &li, sizeof li, NULL))
    return sp_fail_last(pre, "QueryInformationJobObject(extended limits)");
  DWORD need = LEANPDF_JOB_FLAGS | (leanpdf_mem_ceiling > 0 ? JOB_OBJECT_LIMIT_PROCESS_MEMORY : 0);
  DWORD have = li.BasicLimitInformation.LimitFlags;
  if ((have & need) != need) {
    sp_s(&s, "stage 2: the job's limit flags are ");
    sp_u(&s, have);
    sp_s(&s, "; all of ");
    sp_u(&s, need);
    sp_s(&s, " required");
    return sp_fail_buf(&s);
  }
  if (li.BasicLimitInformation.ActiveProcessLimit != 1)
    return leanpdf_io_fail("stage 2: the job's active-process limit is not 1");
  if (leanpdf_mem_ceiling > 0 && li.ProcessMemoryLimit == 0)
    return leanpdf_io_fail("stage 2: the job has no commit limit");
  JOBOBJECT_BASIC_UI_RESTRICTIONS ui;
  ZeroMemory(&ui, sizeof ui);
  if (!QueryInformationJobObject(NULL, JobObjectBasicUIRestrictions, &ui, sizeof ui, NULL))
    return sp_fail_last(pre, "QueryInformationJobObject(UI restrictions)");
  if ((ui.UIRestrictionsClass & JOB_OBJECT_UILIMIT_ALL) != JOB_OBJECT_UILIMIT_ALL) {
    sp_s(&s, "stage 2: the job's UI restrictions are ");
    sp_u(&s, ui.UIRestrictionsClass);
    sp_s(&s, ", all (255) required");
    return sp_fail_buf(&s);
  }
  /* Dynamic code prohibited, except under x64 emulation on ARM64 (reported either way). */
  PROCESS_MITIGATION_DYNAMIC_CODE_POLICY dcp;
  ZeroMemory(&dcp, sizeof dcp);
  if (!GetProcessMitigationPolicy(GetCurrentProcess(), ProcessDynamicCodePolicy, &dcp, sizeof dcp))
    return sp_fail_last(pre, "GetProcessMitigationPolicy(ProcessDynamicCodePolicy)");
  int emulated = sp_x64_on_arm64();
  if (!dcp.ProhibitDynamicCode && !emulated)
    return leanpdf_io_fail("stage 2: dynamic code is not prohibited");
  /* Remove every privilege. */
  TOKEN_PRIVILEGES *tp = (TOKEN_PRIVILEGES *)sp_token_info(tok, TokenPrivileges);
  if (tp == NULL) return sp_fail_last(pre, "GetTokenInformation(TokenPrivileges)");
  DWORD removed = tp->PrivilegeCount;
  sp_buf privs = {{0}, 0};
  for (DWORD i = 0; i < tp->PrivilegeCount; i++) {
    char nm[64];
    DWORD nl = sizeof nm;
    if (privs.n > 0) sp_s(&privs, " ");
    sp_s(&privs, LookupPrivilegeNameA(NULL, &tp->Privileges[i].Luid, nm, &nl) ? nm : "?");
  }
  if (removed > 0) {
    for (DWORD i = 0; i < tp->PrivilegeCount; i++)
      tp->Privileges[i].Attributes = SE_PRIVILEGE_REMOVED;
    SetLastError(ERROR_SUCCESS);
    if (!AdjustTokenPrivileges(tok, FALSE, tp, 0, NULL, NULL) || GetLastError() != ERROR_SUCCESS)
      return sp_fail_last(pre, "AdjustTokenPrivileges(remove all)");
  }
  TOKEN_PRIVILEGES *left = (TOKEN_PRIVILEGES *)sp_token_info(tok, TokenPrivileges);
  if (left == NULL) return sp_fail_last(pre, "GetTokenInformation(TokenPrivileges)");
  if (left->PrivilegeCount != 0) {
    sp_s(&s, "stage 2: ");
    sp_u(&s, left->PrivilegeCount);
    sp_s(&s, " privileges left after removal");
    return sp_fail_buf(&s);
  }
  CloseHandle(tok);
  sp_s(&s, "Windows AppContainer " LEANPDF_APPCONTAINER_A " (");
  if (sidStr != NULL) {
    sp_s(&s, sidStr);
    sp_s(&s, ", ");
  }
  sp_s(&s, "0 capabilities, ");
  sp_s(&s, il);
  sp_s(&s, " integrity, ");
  sp_u(&s, removed);
  sp_s(&s, " privileges removed");
  if (privs.n > 0) {
    sp_s(&s, ": ");
    sp_s(&s, privs.b);
  }
  sp_s(&s, ") + job object (1 active process, kill on close, die on unhandled "
           "exception, all UI restrictions");
  if (leanpdf_mem_ceiling > 0) {
    sp_s(&s, ", commit limit ");
    sp_mib(&s, (uint64_t)li.ProcessMemoryLimit);
  }
  sp_s(&s, "), child processes restricted, ");
  sp_s(&s, dcp.ProhibitDynamicCode ? "dynamic code prohibited"
                                   : "dynamic code allowed (x64 emulation on an ARM64 machine)");
  sp_s(&s, "; environment: ");
  sp_u(&s, leanpdf_env_removed_n);
  sp_s(&s, " variables set by stage 1 and the system removed (");
  sp_s(&s, leanpdf_env_removed.b);
  sp_s(&s, ")");
  if (emulated)
    sp_s(&s, "; x64 emulation on an ARM64 machine: stage 1 did not count the system-added "
             "PROCESSOR_ARCHITECTURE=AMD64");
  if (sidStr != NULL) LocalFree(sidStr);
  return lean_io_result_mk_ok(lean_mk_string(s.b));
}

lean_obj_res leanpdf_worker_confine(void) {
  int in_ac = sp_in_appcontainer();
  if (in_ac < 0) return sp_fail_last("", "GetTokenInformation(TokenIsAppContainer)");
  return in_ac == 0 ? sp_stage1() : sp_stage2();
}

#ifdef LEANPDF_WORKER_PROBE
/* --- probes (worker-probe only) -------------------------------------------------------- */

static int sp_wsa_ready = 0;

/* Measured on windows-latest (CI run 49575967922): in the confined worker (stage 2) WSAStartup
 * succeeds and socket() fails with WSAEPROVIDERFAILEDINIT (10106), so the connect and listen
 * probes are denied before any packet; the cause is not established (unconfirmed guess: the
 * provider DLLs or registry are unreachable without SeChangeNotifyPrivilege, which stage 2
 * removes, or from the AppContainer). Whether the AppContainer's network isolation would
 * stop a socket made by other means is therefore not shown by these probes. */
static int sp_wsa(sp_buf *s) {
  if (sp_wsa_ready) return 0;
  WSADATA d;
  int rc = WSAStartup(MAKEWORD(2, 2), &d);
  if (rc != 0) {
    sp_err(s, "WSAStartup", (DWORD)rc);
    return -1;
  }
  sp_wsa_ready = 1;
  return 0;
}

/* Connect to 127.0.0.1:port (non-blocking, at most 3 s). "ok: connected" or the failing call
 * and error. */
lean_obj_res leanpdf_probe_tcp(uint32_t port) {
  sp_buf s = {{0}, 0};
  if (sp_wsa(&s) != 0) return lean_io_result_mk_ok(lean_mk_string(s.b));
  SOCKET k = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if (k == INVALID_SOCKET) {
    sp_err(&s, "socket", (DWORD)WSAGetLastError());
    return lean_io_result_mk_ok(lean_mk_string(s.b));
  }
  u_long nb = 1;
  ioctlsocket(k, FIONBIO, &nb);
  struct sockaddr_in a;
  ZeroMemory(&a, sizeof a);
  a.sin_family = AF_INET;
  a.sin_port = htons((u_short)port);
  a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (connect(k, (struct sockaddr *)&a, sizeof a) != 0) {
    int e = WSAGetLastError();
    if (e != WSAEWOULDBLOCK) {
      sp_err(&s, "connect", (DWORD)e);
      closesocket(k);
      return lean_io_result_mk_ok(lean_mk_string(s.b));
    }
    fd_set w, x;
    FD_ZERO(&w);
    FD_ZERO(&x);
    FD_SET(k, &w);
    FD_SET(k, &x);
    struct timeval tv = { 3, 0 };
    int n = select(0, NULL, &w, &x, &tv);
    if (n == 0) {
      sp_s(&s, "connect: timed out after 3 s");
      closesocket(k);
      return lean_io_result_mk_ok(lean_mk_string(s.b));
    }
    if (n < 0) {
      sp_err(&s, "select", (DWORD)WSAGetLastError());
      closesocket(k);
      return lean_io_result_mk_ok(lean_mk_string(s.b));
    }
    int soerr = 0;
    int len = sizeof soerr;
    getsockopt(k, SOL_SOCKET, SO_ERROR, (char *)&soerr, &len);
    if (soerr != 0 || !FD_ISSET(k, &w)) {
      sp_err(&s, "connect", (DWORD)(soerr != 0 ? soerr : WSAECONNREFUSED));
      closesocket(k);
      return lean_io_result_mk_ok(lean_mk_string(s.b));
    }
  }
  closesocket(k);
  return lean_io_result_mk_ok(lean_mk_string("ok: connected"));
}

/* A listening TCP socket on 127.0.0.1 (ephemeral port, not inheritable, kept open until the
 * process exits). Returns the port, 0 on failure. */
lean_obj_res leanpdf_probe_listen(void) {
  sp_buf s = {{0}, 0};
  if (sp_wsa(&s) != 0) return lean_io_result_mk_ok(lean_box_uint32(0));
  SOCKET k = WSASocketW(AF_INET, SOCK_STREAM, IPPROTO_TCP, NULL, 0, WSA_FLAG_NO_HANDLE_INHERIT);
  if (k == INVALID_SOCKET) return lean_io_result_mk_ok(lean_box_uint32(0));
  struct sockaddr_in a;
  ZeroMemory(&a, sizeof a);
  a.sin_family = AF_INET;
  a.sin_port = 0;
  a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  int len = sizeof a;
  if (bind(k, (struct sockaddr *)&a, sizeof a) != 0 || listen(k, 16) != 0 ||
      getsockname(k, (struct sockaddr *)&a, &len) != 0) {
    closesocket(k);
    return lean_io_result_mk_ok(lean_box_uint32(0));
  }
  return lean_io_result_mk_ok(lean_box_uint32(ntohs(a.sin_port)));
}

lean_obj_res leanpdf_probe_prlimit(uint32_t pid) {
  (void)pid;
  return lean_io_result_mk_ok(lean_mk_string("skip: no prlimit64 on this platform"));
}

/* Open process `pid` for reading its memory and querying it (OpenProcess with
 * PROCESS_VM_READ | PROCESS_QUERY_INFORMATION). "ok: opened" or "denied: <error>". */
lean_obj_res leanpdf_probe_open_process(uint32_t pid) {
  sp_buf s = {{0}, 0};
  HANDLE h = OpenProcess(PROCESS_VM_READ | PROCESS_QUERY_INFORMATION, FALSE, (DWORD)pid);
  if (h == NULL) {
    sp_s(&s, "denied: ");
    sp_err(&s, "OpenProcess(PROCESS_VM_READ | PROCESS_QUERY_INFORMATION)", GetLastError());
    return lean_io_result_mk_ok(lean_mk_string(s.b));
  }
  CloseHandle(h);
  return lean_io_result_mk_ok(lean_mk_string("ok: opened"));
}

/* `worker-probe --weaken=K` (see `leanpdf_weaken`). true when K is known on this platform. */
lean_obj_res leanpdf_probe_weaken(uint32_t kind) {
  if (kind < 1 || kind > 3) return lean_io_result_mk_ok(lean_box(0));
  leanpdf_weaken = kind;
  return lean_io_result_mk_ok(lean_box(1));
}
#endif

/* ------------------------------------------------------------------------------------ */
#elif defined(_WIN32)
/* Windows without the SDK headers (task 20.2; the object compiled with Lean's own clang, whose
 * sysroot has no Windows SDK or C library headers: ledger Gotchas 20.2, 20.6): this arm only
 * makes the file compile and link; the exported symbols are the same. The lakefile compiles
 * the real Windows arm above with the MSYS2 CLANG64 clang (`LEANPDF_CLANG64`, or
 * `C:/msys64/clang64`) when that environment exists. Here `leanpdf_worker_confine` fails, so the
 * worker refuses to serve (exit 4), as on any platform without a sandbox; the fences fail when
 * a fence is asked for; the probes are not available. */
#include <stddef.h>
#include <stdint.h>

/* Lean's Windows sysroot has only clang's freestanding headers and a two-function
 * <windows.h> stub: no <wchar.h>, <stdio.h> or <processenv.h> (checked in lean-4.36.0-windows.zip
 * and CI run 49540431031). The two kernel32 functions used here are declared by hand, as in
 * the Windows SDK (`LPWCH`, `BOOL`, `WINAPI`); kernel32 is linked by default. */
__declspec(dllimport) wchar_t *__stdcall GetEnvironmentStringsW(void);
__declspec(dllimport) int __stdcall FreeEnvironmentStringsW(wchar_t *penv);

#define LEANPDF_WIN_TODO "not available in this build (the worker object was compiled without " \
  "the Windows SDK headers: build with MSYS2 CLANG64, LEANPDF_CLANG64)"

static lean_obj_res leanpdf_io_fail(const char *msg) {
  return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(msg)));
}

/* Number of environment entries, read from the process's environment block (what the
 * spawner passed), not from the C runtime's copy. */
lean_obj_res leanpdf_worker_env_count(void) {
  uint32_t n = 0;
  wchar_t *block = GetEnvironmentStringsW();
  if (block != NULL) {
    /* Entries are NUL-terminated; an empty entry ends the block (no <wchar.h>: no wcslen). */
    const wchar_t *e = block;
    while (*e != L'\0' && n < UINT32_MAX) {
      while (*e != L'\0') e++;
      e++;
      n++;
    }
    FreeEnvironmentStringsW(block);
  }
  return lean_io_result_mk_ok(lean_box_uint32(n));
}

lean_obj_res leanpdf_worker_fence(uint64_t mem_bytes, uint32_t cpu_s) {
  if (mem_bytes == 0 && cpu_s == 0)
    return lean_io_result_mk_ok(lean_mk_string("no resource fence"));
  return leanpdf_io_fail("resource fences: " LEANPDF_WIN_TODO);
}

/* No CPU fence can be installed here (the fence above fails), and re-arming "does nothing
 * without a CPU fence" (`Sandbox.armCpu`), as on POSIX with cpu_s = 0. */
lean_obj_res leanpdf_worker_arm_cpu(void) {
  return lean_io_result_mk_ok(lean_box(0));
}

lean_obj_res leanpdf_worker_confine(void) {
  return leanpdf_io_fail("worker sandbox: " LEANPDF_WIN_TODO);
}

#ifdef LEANPDF_WORKER_PROBE
lean_obj_res leanpdf_probe_tcp(uint32_t port) {
  (void)port;
  return leanpdf_io_fail("tcp probe: " LEANPDF_WIN_TODO);
}

lean_obj_res leanpdf_probe_listen(void) {
  return lean_io_result_mk_ok(lean_box_uint32(0));
}

lean_obj_res leanpdf_probe_prlimit(uint32_t pid) {
  (void)pid;
  return lean_io_result_mk_ok(lean_mk_string("skip: no prlimit64 on this platform"));
}

lean_obj_res leanpdf_probe_open_process(uint32_t pid) {
  (void)pid;
  return lean_io_result_mk_ok(lean_mk_string("skip: " LEANPDF_WIN_TODO));
}

lean_obj_res leanpdf_probe_weaken(uint32_t kind) {
  (void)kind;
  return lean_io_result_mk_ok(lean_box(0));
}
#endif

/* ------------------------------------------------------------------------------------ */
#else /* POSIX: macOS, Linux, and the failing fallback below */

#include <errno.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/resource.h>
#include <time.h>
#include <unistd.h>

extern char **environ;

static lean_obj_res leanpdf_io_fail(const char *msg) {
  return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(msg)));
}

/* Number of environment entries. The client starts the worker with an empty environment;
 * the worker refuses to serve with a non-empty one (`Sandbox.prepare`). */
lean_obj_res leanpdf_worker_env_count(void) {
  uint32_t n = 0;
  if (environ != NULL)
    for (char **e = environ; *e != NULL && n < UINT32_MAX; e++) n++;
  return lean_io_result_mk_ok(lean_box_uint32(n));
}

/* ------------------------------------------------------------------------------------ */
/* Resource fences (task 12.3, fixed for Linux in 12.c1; SRC/DOC/safety.md §2.4 and §5 item 0c,
 * SRC/DOC/viewer.md "Budgets and ceilings").
 *
 * Lean's cost model (fuel, `Limits`, `Filter.Budget`) bounds the work of each call, but not
 * the real memory and time of the process: transient copies, allocator overhead, a bound that
 * is large in practice. These fences sit outside it:
 *
 * Memory (`mem_bytes` > 0): a watchdog thread reads the process's own private resident memory
 *   every 10 ms and ends the process (_exit(6), one line on stderr) above mem_bytes. The
 *   overshoot is what the worker can allocate and touch in 10 ms. It is a fence against
 *   runaway inputs, not against a compromised worker, which could stop the thread; the
 *   client's deadline kill (20 s) does not depend on the worker.
 *   macOS: the task's phys_footprint (task_info TASK_VM_INFO, allowed under the seatbelt
 *     profile). setrlimit(RLIMIT_AS / RLIMIT_DATA) fails with EINVAL for every finite value
 *     (measured on macOS 26.6; the kernel enforces neither), and the jetsam limit
 *     (memorystatus_control) is refused to an unprivileged process; RLIMIT_AS is still tried
 *     first.
 *   Linux: resident − shared pages of /proc/self/statm, read through a descriptor opened
 *     before confinement (lseek + read are in the seccomp allowlist; the descriptor shows the
 *     worker its own memory counters and nothing else). Kernel backstop: RLIMIT_DATA =
 *     the private writable mappings at fence time + 2 · mem_bytes and RLIMIT_AS = the address
 *     space at fence time + 4 · mem_bytes, soft = hard. They are relative to the baseline
 *     because the Lean runtime's allocator (mimalloc 3, `arena_eager_commit` on overcommit
 *     systems) reserves 1 GiB arenas as committed read-write mappings: a fresh worker
 *     already maps more than a small absolute ceiling, and absolute limits (12.3: DATA =
 *     mem_bytes, AS = 2 · mem_bytes) made every later mapping fail (CI run 45303741160: the
 *     confined probe aborted, a 2048 MiB worker died on a 124 MB render). Reserved but
 *     untouched arena pages are not resident, so the watchdog measures what is used.
 *   Linux, task threads (task 30.51): every thread that the Lean runtime starts has a stack of
 *     1 GiB, mapped read-write, so it counts in full against both limits although it is hardly
 *     touched. The runtime starts them when tasks are spawned, one per processor at most. The 2x
 *     of a 2048 MiB ceiling has room for three; the fourth got ENOMEM, the runtime threw "failed
 *     to create thread" and the worker aborted, on every JPEG 2000 image with some coded data.
 *     So all task threads are started here, at most LEANPDF_TASK_THREADS of them, before the
 *     mappings are counted. They are part of the baseline, and none is started later:
 *       RLIMIT_DATA before: arena 1 GiB + 2 stacks (main, event loop)          + 2 x 2048 MiB
 *                           = 3077 + 4096 = 7173 MiB
 *       RLIMIT_DATA now:    arena 1 GiB + 2 stacks + 4 stacks of task threads  + 2 x 2048 MiB
 *                           = 7174 + 4096 = 11270 MiB
 *       RLIMIT_AS before 3222 + 4 x 2048 = 11414 MiB, now 7574 + 4 x 2048 = 15766 MiB
 *     What the worker may map after the start is as before (2x and 4x), and no longer has to hold
 *     stacks. The number stays exact because nothing in the worker spawns a dedicated task, and
 *     no task waits for another one (a pool thread that waits makes the runtime start one more):
 *     the decoders' tasks are leaves, only the request thread waits. The watchdog's own thread
 *     (8 MiB of stack) comes after the count, as before.
 * CPU (`cpu_s` > 0): RLIMIT_CPU. The soft limit is re-armed before every request
 *   (`leanpdf_worker_arm_cpu`) to the CPU time used so far + cpu_s + 1, so a long-lived
 *   worker is not ended by the CPU time of earlier requests; crossing it sends SIGXCPU, whose
 *   default action ends the process. The hard limit is left as it is (the worker has no
 *   privilege to raise it; a compromised worker could raise its own soft limit up to it,
 *   like it could ignore SIGXCPU: again the client's deadline is the fence for that case).
 *   SIGXCPU and SIGABRT dump core by default; on Linux `confine` makes the worker
 *   non-dumpable with RLIMIT_CORE = 0, because a pipe `core_pattern` (apport,
 *   systemd-coredump) otherwise streams gigabytes of reserved arena to the helper and the
 *   dying worker lingers past the client's deadline (CI run 45303741160: the 1 s CPU fence
 *   "timed out" at 20 s and the client's SIGKILL ended the dump).
 */

static uint32_t leanpdf_cpu_s = 0;
static uint64_t leanpdf_mem_ceiling = 0;

/* CPU time of the process so far, in whole seconds (rounded down). */
static uint64_t leanpdf_cpu_used_s(void) {
  struct timespec ts;
  if (clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &ts) != 0) return 0;
  return (uint64_t)ts.tv_sec;
}

/* One line on stderr (also from a signal handler or the watchdog: write(2) only). */
static void leanpdf_say(const char *m) {
  ssize_t w = write(2, m, strlen(m));
  (void)w;
}

#if defined(__linux__)
/* a + k · b, saturating at UINT64_MAX (= RLIM_INFINITY on Linux). */
static uint64_t leanpdf_sat_add_mul(uint64_t a, uint64_t k, uint64_t b) {
  if (b != 0 && k > (UINT64_MAX - a) / b) return UINT64_MAX;
  return a + k * b;
}

#include <fcntl.h>
#include <sys/syscall.h>
/* setrlimit through prlimit64 (the seccomp allowlist has prlimit64, not setrlimit). */
static int leanpdf_set_rlimit(int res, const struct rlimit *r) {
  return (int)syscall(__NR_prlimit64, 0, res, r, NULL);
}
static int leanpdf_get_rlimit(int res, struct rlimit *r) {
  return (int)syscall(__NR_prlimit64, 0, res, NULL, r);
}
#else
static int leanpdf_set_rlimit(int res, const struct rlimit *r) { return setrlimit(res, r); }
static int leanpdf_get_rlimit(int res, struct rlimit *r) { return getrlimit(res, r); }
#endif

static int leanpdf_arm_cpu_now(void) {
  if (leanpdf_cpu_s == 0) return 0;
  struct rlimit cur;
  if (leanpdf_get_rlimit(RLIMIT_CPU, &cur) != 0) return -1;
  rlim_t soft = (rlim_t)(leanpdf_cpu_used_s() + leanpdf_cpu_s + 1);
  if (cur.rlim_max != RLIM_INFINITY && soft > cur.rlim_max) soft = cur.rlim_max;
  struct rlimit r = { soft, cur.rlim_max };
  return leanpdf_set_rlimit(RLIMIT_CPU, &r);
}

lean_obj_res leanpdf_worker_arm_cpu(void) {
  if (leanpdf_arm_cpu_now() != 0) {
    /* Not fatal by itself (the client's deadline still holds), but visible. */
    char buf[160];
    snprintf(buf, sizeof buf, "leanpdf worker: cpu fence: re-arming RLIMIT_CPU failed: %s\n",
             strerror(errno));
    leanpdf_say(buf);
  }
  return lean_io_result_mk_ok(lean_box(0));
}

/* The process's private resident memory in bytes (0: ok, -1: cannot be read). */
#if defined(__APPLE__)
#include <mach/mach.h>
#define LEANPDF_HAS_WATCHDOG 1
static int leanpdf_footprint(uint64_t *out) {
  task_vm_info_data_t info;
  mach_msg_type_number_t cnt = TASK_VM_INFO_COUNT;
  if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &cnt) != KERN_SUCCESS)
    return -1;
  *out = info.phys_footprint;
  return 0;
}
#elif defined(__linux__)
#define LEANPDF_HAS_WATCHDOG 1
static int leanpdf_statm_fd = -1;
static uint64_t leanpdf_page_size = 4096;

/* The first six fields of /proc/self/statm (pages): size resident shared text lib data. */
static int leanpdf_statm(uint64_t f[6]) {
  char b[256];
  if (leanpdf_statm_fd < 0 || lseek(leanpdf_statm_fd, 0, SEEK_SET) != 0) return -1;
  ssize_t k = read(leanpdf_statm_fd, b, sizeof b - 1);
  if (k <= 0) return -1;
  b[k] = 0;
  size_t i = 0;
  for (int nf = 0; nf < 6; nf++) {
    while (b[i] == ' ') i++;
    if (b[i] < '0' || b[i] > '9') return -1;
    uint64_t v = 0;
    while (b[i] >= '0' && b[i] <= '9') {
      if (v > (UINT64_MAX - 9) / 10) return -1;
      v = v * 10 + (uint64_t)(b[i] - '0');
      i++;
    }
    f[nf] = v;
  }
  return 0;
}

static int leanpdf_footprint(uint64_t *out) {
  uint64_t f[6];
  if (leanpdf_statm(f) != 0) return -1;
  uint64_t priv = f[1] > f[2] ? f[1] - f[2] : 0;
  *out = leanpdf_sat_add_mul(0, priv, leanpdf_page_size);
  return 0;
}
#endif

#ifdef LEANPDF_HAS_WATCHDOG
static void *leanpdf_watchdog(void *arg) {
  (void)arg;
  for (;;) {
    uint64_t used = 0;
    if (leanpdf_footprint(&used) != 0) {
      leanpdf_say("leanpdf worker: memory fence: the watchdog cannot read the footprint\n");
      _exit(6);
    }
    if (used > leanpdf_mem_ceiling) {
      char buf[160];
      snprintf(buf, sizeof buf,
               "leanpdf worker: memory ceiling exceeded (%llu MiB > %llu MiB)\n",
               (unsigned long long)(used >> 20), (unsigned long long)(leanpdf_mem_ceiling >> 20));
      leanpdf_say(buf);
      _exit(6);
    }
    struct timespec ts = { 0, 10 * 1000 * 1000 };
    nanosleep(&ts, NULL);
  }
  return NULL;
}

static int leanpdf_start_watchdog(void) {
  pthread_attr_t a;
  pthread_t t;
  if (pthread_attr_init(&a) != 0) return -1;
  int rc = pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED);
  if (rc == 0) rc = pthread_create(&t, &a, leanpdf_watchdog, NULL);
  pthread_attr_destroy(&a);
  return rc;
}
#endif

#if defined(__linux__)
/* The processors as the runtime counts them (not in lean.h). */
extern uint32_t lean_internal_get_hardware_concurrency(lean_obj_arg unit);

/* The most threads for `Task.spawn` in the worker ("Task threads" above). */
#define LEANPDF_TASK_THREADS 4u

static pthread_mutex_t leanpdf_start_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t leanpdf_start_all = PTHREAD_COND_INITIALIZER;
static unsigned leanpdf_start_missing = 0;

/* A task that ends only when all tasks of its kind run, so that each has a thread of its own. */
static lean_obj_res leanpdf_start_task(lean_obj_arg unit) {
  lean_dec(unit);
  pthread_mutex_lock(&leanpdf_start_lock);
  if (--leanpdf_start_missing == 0) pthread_cond_broadcast(&leanpdf_start_all);
  while (leanpdf_start_missing != 0) pthread_cond_wait(&leanpdf_start_all, &leanpdf_start_lock);
  pthread_mutex_unlock(&leanpdf_start_lock);
  return lean_box(0);
}

/* Replaces the task manager that `main` made by one of at most LEANPDF_TASK_THREADS threads, and
 * starts them all; how many. No task exists yet: what the modules initialise runs before `main`
 * makes a manager, and the startup spawns none. */
static unsigned leanpdf_start_task_threads(void) {
  unsigned n = lean_internal_get_hardware_concurrency(lean_box(0));
  if (n == 0) n = 1;
  if (n > LEANPDF_TASK_THREADS) n = LEANPDF_TASK_THREADS;
  lean_finalize_task_manager();
  lean_init_task_manager_using(n);
  pthread_mutex_lock(&leanpdf_start_lock);
  leanpdf_start_missing = n;
  pthread_mutex_unlock(&leanpdf_start_lock);
  lean_object *t[LEANPDF_TASK_THREADS];
  for (unsigned i = 0; i < n; i++)
    t[i] = lean_task_spawn(lean_alloc_closure((void *)leanpdf_start_task, 1, 0), lean_box(0));
  for (unsigned i = 0; i < n; i++) lean_dec(lean_task_get_own(t[i]));
  return n;
}
#endif

lean_obj_res leanpdf_worker_fence(uint64_t mem_bytes, uint32_t cpu_s) {
  char buf[640];
  size_t n = 0;
  buf[0] = 0;
#if defined(__linux__)
  unsigned threads = leanpdf_start_task_threads(); /* before the mappings are counted */
#endif
  if (mem_bytes > 0) {
#if defined(__APPLE__)
    struct rlimit r = { (rlim_t)mem_bytes, (rlim_t)mem_bytes };
    int as_rc = setrlimit(RLIMIT_AS, &r);
    int as_errno = errno;
    if (as_rc == 0) {
      n += (size_t)snprintf(buf + n, sizeof buf - n, "memory: RLIMIT_AS %llu MiB",
                            (unsigned long long)(mem_bytes >> 20));
    } else {
      leanpdf_mem_ceiling = mem_bytes;
      if (leanpdf_start_watchdog() != 0)
        return leanpdf_io_fail("memory fence: cannot start the watchdog thread");
      n += (size_t)snprintf(buf + n, sizeof buf - n,
                            "memory: phys_footprint watchdog %llu MiB / 10 ms "
                            "(RLIMIT_AS refused: %s)",
                            (unsigned long long)(mem_bytes >> 20), strerror(as_errno));
    }
#elif defined(__linux__)
    long ps = sysconf(_SC_PAGESIZE);
    if (ps > 0) leanpdf_page_size = (uint64_t)ps;
    if (leanpdf_statm_fd < 0) leanpdf_statm_fd = open("/proc/self/statm", O_RDONLY | O_CLOEXEC);
    if (leanpdf_statm_fd < 0) {
      snprintf(buf, sizeof buf, "memory fence: open(/proc/self/statm) failed: %s",
               strerror(errno));
      return leanpdf_io_fail(buf);
    }
    uint64_t f[6];
    if (leanpdf_statm(f) != 0)
      return leanpdf_io_fail("memory fence: cannot read /proc/self/statm");
    uint64_t vsz = leanpdf_sat_add_mul(0, f[0], leanpdf_page_size);
    uint64_t data = leanpdf_sat_add_mul(0, f[5], leanpdf_page_size);
    uint64_t priv = leanpdf_sat_add_mul(0, f[1] > f[2] ? f[1] - f[2] : 0, leanpdf_page_size);
    uint64_t data_lim = leanpdf_sat_add_mul(data, 2, mem_bytes);
    uint64_t as_lim = leanpdf_sat_add_mul(vsz, 4, mem_bytes);
    if (priv > mem_bytes) {
      snprintf(buf, sizeof buf, "memory fence: the worker already holds %llu MiB, above its "
               "ceiling of %llu MiB", (unsigned long long)(priv >> 20),
               (unsigned long long)(mem_bytes >> 20));
      return leanpdf_io_fail(buf);
    }
    struct rlimit d = { (rlim_t)data_lim, (rlim_t)data_lim };
    struct rlimit as = { (rlim_t)as_lim, (rlim_t)as_lim };
    if (leanpdf_set_rlimit(RLIMIT_DATA, &d) != 0) {
      snprintf(buf, sizeof buf, "memory fence: setrlimit(RLIMIT_DATA, %llu MiB) failed: %s",
               (unsigned long long)(data_lim >> 20), strerror(errno));
      return leanpdf_io_fail(buf);
    }
    if (leanpdf_set_rlimit(RLIMIT_AS, &as) != 0) {
      snprintf(buf, sizeof buf, "memory fence: setrlimit(RLIMIT_AS, %llu MiB) failed: %s",
               (unsigned long long)(as_lim >> 20), strerror(errno));
      return leanpdf_io_fail(buf);
    }
    leanpdf_mem_ceiling = mem_bytes;
    int wrc = leanpdf_start_watchdog();
    if (wrc != 0) {
      snprintf(buf, sizeof buf, "memory fence: cannot start the watchdog thread: %s",
               strerror(wrc));
      return leanpdf_io_fail(buf);
    }
    n += (size_t)snprintf(buf + n, sizeof buf - n,
                          "memory: private resident watchdog %llu MiB / 10 ms (at start %llu "
                          "MiB); backstop RLIMIT_DATA %llu MiB (at start %llu MiB + 2x), "
                          "RLIMIT_AS %llu MiB (at start %llu MiB + 4x); %u task threads",
                          (unsigned long long)(mem_bytes >> 20), (unsigned long long)(priv >> 20),
                          (unsigned long long)(data_lim >> 20), (unsigned long long)(data >> 20),
                          (unsigned long long)(as_lim >> 20), (unsigned long long)(vsz >> 20),
                          threads);
#else
    return leanpdf_io_fail("memory fence: not available on this platform");
#endif
  }
  if (cpu_s > 0) {
    leanpdf_cpu_s = cpu_s;
    if (leanpdf_arm_cpu_now() != 0) {
      snprintf(buf, sizeof buf, "cpu fence: setrlimit(RLIMIT_CPU) failed: %s", strerror(errno));
      return leanpdf_io_fail(buf);
    }
    if (n > 0 && n < sizeof buf) n += (size_t)snprintf(buf + n, sizeof buf - n, "; ");
    if (n < sizeof buf)
      n += (size_t)snprintf(buf + n, sizeof buf - n, "cpu: RLIMIT_CPU %u s per request", cpu_s);
  }
  if (n == 0) snprintf(buf, sizeof buf, "no resource fence");
  return lean_io_result_mk_ok(lean_mk_string(buf));
}

/* ------------------------------------------------------------------------------------ */
#if defined(__APPLE__)

#include <sandbox.h>

/* The worker's seatbelt profile: deny everything, allow nothing. No file-read*,
 * file-write*, network*, process-exec/fork, mach-lookup, ipc-posix*, iokit-open or
 * sysctl rule exists, so all of those are denied. Nothing more is needed: the request
 * loop only reads and writes descriptors it already holds, allocates memory and starts
 * threads, none of which is a sandbox operation (measured on macOS 26, task 12.2b: an
 * earlier draft allowed `sysctl-read`; removing it changed no probe or test result). */
static const char leanpdf_worker_profile[] =
  "(version 1)\n"
  "(deny default)\n";

lean_obj_res leanpdf_worker_confine(void) {
  char *err = NULL;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
  int rc = sandbox_init(leanpdf_worker_profile, 0, &err);
#pragma clang diagnostic pop
  if (rc != 0) {
    char buf[512];
    snprintf(buf, sizeof buf, "sandbox_init failed: %s", err != NULL ? err : "(no message)");
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (err != NULL) sandbox_free_error(err);
#pragma clang diagnostic pop
    return leanpdf_io_fail(buf);
  }
  return lean_io_result_mk_ok(lean_mk_string("macOS seatbelt: (deny default), nothing allowed"));
}

/* ------------------------------------------------------------------------------------ */
#elif defined(__linux__) && defined(__has_include) && \
  __has_include(<linux/seccomp.h>) && __has_include(<linux/filter.h>) && \
  __has_include(<linux/audit.h>) && (defined(__x86_64__) || defined(__aarch64__))

#include <linux/audit.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <sched.h>
#include <stddef.h>
#include <sys/prctl.h>
#include <sys/syscall.h>

#if defined(__x86_64__)
#define LEANPDF_AUDIT_ARCH AUDIT_ARCH_X86_64
#else
#define LEANPDF_AUDIT_ARCH AUDIT_ARCH_AARCH64
#endif

#ifndef SECCOMP_RET_KILL_PROCESS
#define SECCOMP_RET_KILL_PROCESS SECCOMP_RET_KILL
#endif
#ifndef SECCOMP_FILTER_FLAG_TSYNC
#define SECCOMP_FILTER_FLAG_TSYNC 1
#endif
#ifndef CLONE_THREAD
#define CLONE_THREAD 0x00010000
#endif

#include <signal.h>

/* Task 12.c1 diagnostics: SIGXCPU (the CPU fence) and SIGABRT (an allocation or thread
 * failure inside the runtime ends in abort) leave one line on stderr, then end the process
 * with the same signal (SA_RESETHAND: the default action; the re-raised signal stays pending
 * while the handler runs and is delivered when it returns). write, rt_sigprocmask and
 * tgkill-to-self are in the allowlist. */
static void leanpdf_fatal_signal(int sig) {
  leanpdf_say(sig == SIGXCPU ? "leanpdf worker: SIGXCPU: the CPU time fence ended the request\n"
                             : "leanpdf worker: SIGABRT: the runtime aborted\n");
  raise(sig);
}

static int leanpdf_install_fatal_handlers(void) {
  struct sigaction sa;
  memset(&sa, 0, sizeof sa);
  sa.sa_handler = leanpdf_fatal_signal;
  sa.sa_flags = SA_RESETHAND;
  sigemptyset(&sa.sa_mask);
  if (sigaction(SIGXCPU, &sa, NULL) != 0) return -1;
  if (sigaction(SIGABRT, &sa, NULL) != 0) return -1;
  /* An inherited blocked SIGXCPU would switch the CPU fence off: unblock both in this
   * thread (threads started later inherit its mask). */
  sigset_t un;
  sigemptyset(&un);
  sigaddset(&un, SIGXCPU);
  sigaddset(&un, SIGABRT);
  return pthread_sigmask(SIG_UNBLOCK, &un, NULL) == 0 ? 0 : -1;
}

#define SP_LD(off) BPF_STMT(BPF_LD | BPF_W | BPF_ABS, (off))
#define SP_RET(v) BPF_STMT(BPF_RET | BPF_K, (v))
/* if A == nr then return ALLOW (2 instructions) */
#define SP_ALLOW(nr) BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, (nr), 0, 1), SP_RET(SECCOMP_RET_ALLOW)

#define SP_MAX 160

lean_obj_res leanpdf_worker_confine(void) {
  struct sock_filter f[SP_MAX];
  size_t n = 0;
#define EMIT(...) do { struct sock_filter t_[] = { __VA_ARGS__ }; \
    for (size_t i_ = 0; i_ < sizeof t_ / sizeof t_[0]; i_++) { \
      if (n >= SP_MAX) return leanpdf_io_fail("seccomp filter too long"); f[n++] = t_[i_]; } } while (0)

  /* Architecture check: anything but the native ABI is killed. */
  EMIT(SP_LD(offsetof(struct seccomp_data, arch)));
  EMIT(BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, LEANPDF_AUDIT_ARCH, 1, 0));
  EMIT(SP_RET(SECCOMP_RET_KILL_PROCESS));
  EMIT(SP_LD(offsetof(struct seccomp_data, nr)));
#if defined(__x86_64__)
  /* x32 system calls (bit 30) share the x86-64 audit arch: kill. */
  EMIT(BPF_JUMP(BPF_JMP | BPF_JGE | BPF_K, 0x40000000u, 0, 1));
  EMIT(SP_RET(SECCOMP_RET_KILL_PROCESS));
#endif

  /* I/O on descriptors the process already holds (no call below creates a descriptor). */
  EMIT(SP_ALLOW(__NR_read));
  EMIT(SP_ALLOW(__NR_write));
  EMIT(SP_ALLOW(__NR_readv));
  EMIT(SP_ALLOW(__NR_writev));
  EMIT(SP_ALLOW(__NR_close));
  EMIT(SP_ALLOW(__NR_lseek));
  EMIT(SP_ALLOW(__NR_fstat));
  /* glibc ≥ 2.33 implements fstat as newfstatat(fd, "", AT_EMPTY_PATH): allowing it also
   * allows stat() of a path (metadata only, never contents) — recorded in SRC/DOC/safety.md. */
#ifdef __NR_newfstatat
  EMIT(SP_ALLOW(__NR_newfstatat));
#endif
#ifdef __NR_statx
  EMIT(SP_ALLOW(__NR_statx));
#endif
  /* Memory. */
  EMIT(SP_ALLOW(__NR_mmap));
  EMIT(SP_ALLOW(__NR_munmap));
  EMIT(SP_ALLOW(__NR_mremap));
  EMIT(SP_ALLOW(__NR_mprotect));
  EMIT(SP_ALLOW(__NR_madvise));
  EMIT(SP_ALLOW(__NR_brk));
  /* Threads and synchronisation (Lean's task manager). */
  EMIT(SP_ALLOW(__NR_futex));
  EMIT(SP_ALLOW(__NR_set_robust_list));
#ifdef __NR_rseq
  EMIT(SP_ALLOW(__NR_rseq));
#endif
  EMIT(SP_ALLOW(__NR_sched_yield));
  EMIT(SP_ALLOW(__NR_sched_getaffinity));
  EMIT(SP_ALLOW(__NR_gettid));
  EMIT(SP_ALLOW(__NR_getpid));
  EMIT(SP_ALLOW(__NR_rt_sigaction));
  EMIT(SP_ALLOW(__NR_rt_sigprocmask));
  EMIT(SP_ALLOW(__NR_rt_sigreturn));
  EMIT(SP_ALLOW(__NR_sigaltstack));
  /* Time and randomness. */
  EMIT(SP_ALLOW(__NR_clock_gettime));
  EMIT(SP_ALLOW(__NR_clock_getres));
  EMIT(SP_ALLOW(__NR_gettimeofday));
  EMIT(SP_ALLOW(__NR_clock_nanosleep));
  EMIT(SP_ALLOW(__NR_nanosleep));
  EMIT(SP_ALLOW(__NR_getrandom));
  /* Exit. */
  EMIT(SP_ALLOW(__NR_exit));
  EMIT(SP_ALLOW(__NR_exit_group));
  /* tgkill only to this process (abort, pthread_kill). */
  EMIT(BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_tgkill, 0, 4));
  EMIT(SP_LD(offsetof(struct seccomp_data, args[0])));
  EMIT(BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, (uint32_t)getpid(), 0, 1));
  EMIT(SP_RET(SECCOMP_RET_ALLOW));
  EMIT(SP_RET(SECCOMP_RET_ERRNO | EPERM));
  /* prlimit64 only on this process (task 18.1, issue #41): pid argument 0, both 32-bit
   * halves of args[0] checked (so the rule does not depend on byte order). The worker's own
   * calls (leanpdf_set_rlimit / leanpdf_get_rlimit, glibc's getrlimit/setrlimit) pass 0;
   * any other pid, the worker's own included, gets EPERM, so a confined worker can neither
   * read nor lower another process's limits (a lower RLIMIT_CPU would deliver SIGXCPU or
   * SIGKILL to it). */
  EMIT(BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_prlimit64, 0, 6));
  EMIT(SP_LD(offsetof(struct seccomp_data, args[0])));
  EMIT(BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, 0, 0, 3));
  EMIT(SP_LD(offsetof(struct seccomp_data, args[0]) + 4));
  EMIT(BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, 0, 0, 1));
  EMIT(SP_RET(SECCOMP_RET_ALLOW));
  EMIT(SP_RET(SECCOMP_RET_ERRNO | EPERM));
  /* clone only for threads (CLONE_THREAD set in the flags, argument 0 on both ABIs); no
   * fork. clone3 passes its flags in memory, which BPF cannot read: ENOSYS makes glibc fall
   * back to clone. */
#ifdef __NR_clone3
  EMIT(BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_clone3, 0, 1));
  EMIT(SP_RET(SECCOMP_RET_ERRNO | ENOSYS));
#endif
  EMIT(BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, __NR_clone, 0, 4));
  EMIT(SP_LD(offsetof(struct seccomp_data, args[0])));
  EMIT(BPF_JUMP(BPF_JMP | BPF_JSET | BPF_K, CLONE_THREAD, 0, 1));
  EMIT(SP_RET(SECCOMP_RET_ALLOW));
  EMIT(SP_RET(SECCOMP_RET_ERRNO | EPERM));
  /* Everything else (open/openat/openat2, socket/connect, execve/execveat, fork/vfork,
   * ptrace, kill, ioctl, pipe, mount, …): EPERM. */
  EMIT(SP_RET(SECCOMP_RET_ERRNO | EPERM));
#undef EMIT

  struct sock_fprog prog = { .len = (unsigned short)n, .filter = f };
  char buf[256];
  /* No core dumps (task 12.c1): with a pipe core_pattern the kernel streams the whole
   * worker, gigabytes of reserved allocator arena included, to the helper, and the dying
   * worker outlives the client's deadline. Non-dumpable also keeps other processes of the
   * same user from attaching to it (ptrace) or reading /proc/<pid>/mem. */
  struct rlimit nocore = { 0, 0 };
  if (leanpdf_set_rlimit(RLIMIT_CORE, &nocore) != 0) {
    snprintf(buf, sizeof buf, "setrlimit(RLIMIT_CORE, 0) failed: %s", strerror(errno));
    return leanpdf_io_fail(buf);
  }
  if (prctl(PR_SET_DUMPABLE, 0, 0, 0, 0) != 0) {
    snprintf(buf, sizeof buf, "prctl(PR_SET_DUMPABLE, 0) failed: %s", strerror(errno));
    return leanpdf_io_fail(buf);
  }
  if (leanpdf_install_fatal_handlers() != 0) {
    snprintf(buf, sizeof buf, "sigaction(SIGXCPU/SIGABRT) failed: %s", strerror(errno));
    return leanpdf_io_fail(buf);
  }
  if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0) {
    snprintf(buf, sizeof buf, "prctl(PR_SET_NO_NEW_PRIVS) failed: %s", strerror(errno));
    return leanpdf_io_fail(buf);
  }
  long rc = syscall(__NR_seccomp, SECCOMP_SET_MODE_FILTER, SECCOMP_FILTER_FLAG_TSYNC, &prog);
  if (rc != 0) {
    if (rc > 0)
      snprintf(buf, sizeof buf, "seccomp: thread %ld could not be synchronised", rc);
    else
      snprintf(buf, sizeof buf, "seccomp(SET_MODE_FILTER, TSYNC) failed: %s", strerror(errno));
    return leanpdf_io_fail(buf);
  }
  return lean_io_result_mk_ok(lean_mk_string("Linux seccomp-bpf allowlist + no_new_privs, "
                                                 "not dumpable, RLIMIT_CORE 0"));
}

/* ------------------------------------------------------------------------------------ */
#else

lean_obj_res leanpdf_worker_confine(void) {
  return leanpdf_io_fail("no worker sandbox on this platform (macOS seatbelt or Linux "
                         "seccomp with x86-64/arm64 and the kernel headers are required)");
}

#endif

/* ------------------------------------------------------------------------------------ */
#ifdef LEANPDF_WORKER_PROBE
/* Test-only (the `worker-probe` executable, never `worker`): try to open a TCP connection
 * to 127.0.0.1:port. Returns "ok: connected" or "socket: <error>" / "connect: <error>". */
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>

lean_obj_res leanpdf_probe_tcp(uint32_t port) {
  char buf[256];
  int s = socket(AF_INET, SOCK_STREAM, 0);
  if (s < 0) {
    snprintf(buf, sizeof buf, "socket: %s", strerror(errno));
    return lean_io_result_mk_ok(lean_mk_string(buf));
  }
  struct sockaddr_in a;
  memset(&a, 0, sizeof a);
  a.sin_family = AF_INET;
  a.sin_port = htons((uint16_t)port);
  a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (connect(s, (struct sockaddr *)&a, sizeof a) != 0) {
    snprintf(buf, sizeof buf, "connect: %s", strerror(errno));
    close(s);
    return lean_io_result_mk_ok(lean_mk_string(buf));
  }
  close(s);
  return lean_io_result_mk_ok(lean_mk_string("ok: connected"));
}

/* Test-only: a listening TCP socket on 127.0.0.1 (ephemeral port, close-on-exec, kept open
 * until the process exits; connections complete in the backlog without accept). Returns the
 * port, 0 on failure. */
#include <fcntl.h>
lean_obj_res leanpdf_probe_listen(void) {
  int s = socket(AF_INET, SOCK_STREAM, 0);
  if (s < 0) return lean_io_result_mk_ok(lean_box_uint32(0));
  fcntl(s, F_SETFD, FD_CLOEXEC);
  struct sockaddr_in a;
  memset(&a, 0, sizeof a);
  a.sin_family = AF_INET;
  a.sin_port = 0;
  a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  socklen_t len = sizeof a;
  if (bind(s, (struct sockaddr *)&a, sizeof a) != 0 || listen(s, 16) != 0 ||
      getsockname(s, (struct sockaddr *)&a, &len) != 0) {
    close(s);
    return lean_io_result_mk_ok(lean_box_uint32(0));
  }
  return lean_io_result_mk_ok(lean_box_uint32(ntohs(a.sin_port)));
}

/* Test-only (task 18.1, issue #41): read RLIMIT_CPU of process `pid` (0: the caller) with
 * prlimit64, new limit NULL, so the probe never changes a limit even where it is allowed.
 * The seccomp rule checks only the pid argument, so a read stands for a write. Returns
 * "ok: soft S, hard H", "denied: EPERM" / "denied: <error>", or "skip: <reason>" where
 * prlimit64 does not exist (macOS: no call reads or sets another process's limits). */
lean_obj_res leanpdf_probe_prlimit(uint32_t pid) {
  char buf[160];
#if defined(__linux__)
  struct rlimit old;
  if (syscall(__NR_prlimit64, (pid_t)pid, RLIMIT_CPU, NULL, &old) != 0) {
    int e = errno;
    snprintf(buf, sizeof buf, "denied: %s", e == EPERM ? "EPERM" : strerror(e));
  } else {
    snprintf(buf, sizeof buf, "ok: soft %llu, hard %llu", (unsigned long long)old.rlim_cur,
             (unsigned long long)old.rlim_max);
  }
#else
  (void)pid;
  snprintf(buf, sizeof buf, "skip: no prlimit64 on this platform");
#endif
  return lean_io_result_mk_ok(lean_mk_string(buf));
}

/* Test-only (task 20.4): open another process for reading its memory. Windows only (the
 * Windows arm above); here nothing is attempted. */
lean_obj_res leanpdf_probe_open_process(uint32_t pid) {
  (void)pid;
  return lean_io_result_mk_ok(lean_mk_string("skip: Windows only"));
}

/* Test-only (task 20.4): `worker-probe --weaken=K` leaves a part of the Windows confinement
 * out; no such switch exists here (false). */
lean_obj_res leanpdf_probe_weaken(uint32_t kind) {
  (void)kind;
  return lean_io_result_mk_ok(lean_box(0));
}
#endif

#endif /* _WIN32 */
