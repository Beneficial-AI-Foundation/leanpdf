/*
 * tk_shim.c — the Tcl/Tk shim of the leanpdf viewer (trusted, hand-written, unverified;
 * task 8.2a, Plan.md §8 native app, ledger Decisions 8.1).
 *
 * Adapted from the sibling project bib-lean's `c/tk_shim.c` (same author/organisation):
 * interpreter, Tk init, script evaluation, the `emit` callback into Lean and the event loop
 * are that file's, renamed to the `leanpdf_` prefix; the photo upload
 * (`leanpdf_tk_photo_put`) is new.
 *
 * One Tcl interpreter per process, kept in a static and touched only from the thread that
 * runs Lean's `main`. The shim has no logic: it creates the interpreter, evaluates scripts,
 * forwards the Tcl command `::leanpdf::emit arg ?arg ...?` to the exported Lean function
 * `leanpdf_gui_dispatch : Array String → IO Unit`, copies an RGBA byte buffer into a Tk
 * photo image, and runs the event loop. No data is spliced into script text here: the
 * photo's pixels go through `Tk_PhotoPutBlock`, its name is looked up with
 * `Tk_FindPhoto`, and `emit` hands its argument words to Lean as separate strings.
 *
 * The belt (task 17.6): right after Tk starts, `leanpdf_tk_init` deletes the Tcl commands
 * `exec`, `socket` and `send` (the last also withdraws the application from the display's
 * registry, task 8.7). That is all it removes: the interpreter is a full one, so other routes
 * stay open to any script it runs. `open "|cmd"` starts a process, a child interpreter
 * (`interp create`) has its own `exec` and `socket`, and `open` and `file` stay because Tcl's
 * autoloader and Tk's own file dialog use them. The belt is defense in depth behind the
 * reference monitor's Tcl check (`Tcl.forbidden` in `LeanPdf/Shell/Effect.lean`), which refuses
 * any script the viewer issues that names `socket`, `open`, `exec`, `file` or `send` as a
 * literal word; neither stops a script from starting a process or opening a socket. Blocking
 * pipes and child interpreters is not done here.
 * Files dropped on the window (task 28.15, the section at the end): the shim speaks the window
 * system's protocol, keeps the names in a bounded queue and tells the program only that a drop
 * arrived (`::leanpdf::emit drop`). The interpreter takes the names (`leanpdf_tk_take_drop`).
 *
 * Tcl's and Tk's own environment variables choose script files that they run; the shim removes them
 * first (task 29.13b, `drop_tcl_variables`). It reads no other environment variable: the test-only options (keep `send`, the macOS
 * background smoke mode) are set by `viewer-test` through `leanpdf_tk_test_options`, which the
 * shipped viewer never calls (task 17.4a/17.6).
 *
 * Lean calling conventions used here (Lean 4.36):
 *   - the IO world token is erased from compiled signatures: an `IO α` extern takes only
 *     its explicit arguments (`IO Unit` with none is `f(void)`);
 *   - it returns an IO result object: `lean_io_result_mk_ok(v)` / `lean_io_result_mk_error`;
 *   - `@&` arguments are borrowed (no dec_ref); other object arguments are owned;
 *     `UInt32` arguments arrive unboxed as `uint32_t`.
 *
 * Requires Tcl/Tk 9.0.
 */
#include "leanpdf_assert.h" /* before lean.h: a failed assert aborts, never reads stdin */
#include <lean/lean.h>
#include <tcl.h>
#include <tk.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#ifndef _WIN32
#include <fcntl.h>
#include <unistd.h>
#else
#include <io.h>
#include <wchar.h>
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#endif

#if TK_MAJOR_VERSION < 9
#error "Tk 9.0 is required"
#endif

/* The exported Lean handler (`LeanPdf.Shell.App.Shim.guiDispatch`). Owns `args`
 * (an `Array String`). */
extern lean_obj_res leanpdf_gui_dispatch(lean_obj_arg args);

#ifdef __APPLE__
/* Keep Lean's `main` on the process main thread (macOS only).
 *
 * Lean 4.36's generated C `main` calls `lean_run_main`, which by default runs the Lean
 * `main` on a fresh thread with a large stack. Cocoa (Tk's Aqua backend) must run on the
 * main thread: off it, `Tk_Init` deadlocks. `lean_run_main` reads `LEAN_MAIN_USE_THREAD`;
 * "0" makes it call `main` directly. This constructor runs before `main`; it does not
 * override a value the user set. Cost: Lean's `main` gets the main-thread stack (8 MiB).
 * On X11 Tk only needs one thread to use it, so Linux keeps Lean's big stack. */
__attribute__((constructor)) static void leanpdf_keep_main_thread(void) {
  setenv("LEAN_MAIN_USE_THREAD", "0", 0);
}

#include <dlfcn.h>

/* `[[TKApplication sharedApplication] setActivationPolicy:policy]` through the Objective-C
 * runtime (looked up with dlsym: libobjc is already loaded with Tk, so no link flag is
 * needed). policy 2 = NSApplicationActivationPolicyProhibited: no Dock icon, no menu bar,
 * never the active application. Called before Tk_Init (creating NSApp as Tk's own class, which
 * Tk then reuses) and again after it, in case Tk's setup asked for the regular policy. Does
 * nothing when a symbol or the class is missing. */
static void leanpdf_prohibit_activation(void) {
  void *(*getClass)(const char *) = (void *(*)(const char *))dlsym(RTLD_DEFAULT, "objc_getClass");
  void *(*selName)(const char *) = (void *(*)(const char *))dlsym(RTLD_DEFAULT, "sel_registerName");
  void *msgSend = dlsym(RTLD_DEFAULT, "objc_msgSend");
  if (getClass == NULL || selName == NULL || msgSend == NULL) return;
  void *cls = getClass("TKApplication");
  if (cls == NULL) cls = getClass("NSApplication");
  if (cls == NULL) return;
  void *app = ((void *(*)(void *, void *))msgSend)(cls, selName("sharedApplication"));
  if (app == NULL) return;
  ((signed char (*)(void *, void *, long))msgSend)(app, selName("setActivationPolicy:"), 2L);
}

/* Task 10.16: Tk itself undoes the policy above. Traced in background smoke runs: during
 * Tk_Init, Tk calls `[NSApp setActivationPolicy:Regular]` and then
 * `[NSApp activateIgnoringOtherApps:YES]` (so for ~0.2 s the viewer was a Foreground app that
 * had asked to be activated: `lsappinfo` showed its type Foreground in that window, and the
 * viewer became the front app about a second after launch in some cases), and every smoke
 * `sendKey`/`sendEvent` (`focus -force`) calls `activateIgnoringOtherApps:YES` again (about
 * 1,900 calls per full smoke run). Besides, `wm attributes . -fullscreen 1` (case 1s) put the
 * hidden window into native full screen (`toggleFullScreen:`, a new Space) whenever the
 * screen was unlocked. So in background smoke mode the shim overrides, before Tk_Init runs,
 * on Tk's NSApplication subclass `setActivationPolicy:` (every policy becomes Prohibited) and
 * the activation methods `activateIgnoringOtherApps:`, `activate` and `unhide:` (no-ops), and
 * on NSWindow `toggleFullScreen:` (a no-op: full screen never happens, as without a window
 * manager). With the trace option (`viewer-test` under LEANPDF_SMOKE_TRACE_ACTIVATION=1) each
 * blocked call is logged to stderr with a millisecond timestamp. Normal launches never reach
 * this code. */
static signed char (*leanpdf_orig_set_policy)(void *, void *, long) = NULL;
static int leanpdf_trace_activation = 0;

static void leanpdf_trace(const char *what, long arg) {
  if (!leanpdf_trace_activation) return;
  struct timespec ts;
  clock_gettime(CLOCK_REALTIME, &ts);
  fprintf(stderr, "leanpdf-shim: %lld blocked %s (%ld)\n",
          (long long)ts.tv_sec * 1000 + ts.tv_nsec / 1000000, what, arg);
}
static signed char leanpdf_set_policy(void *self, void *cmd, long policy) {
  leanpdf_trace("setActivationPolicy:", policy);
  return leanpdf_orig_set_policy != NULL ? leanpdf_orig_set_policy(self, cmd, 2L) : 1;
}
static void leanpdf_no_activate_bool(void *self, void *cmd, signed char flag) {
  (void)self; (void)cmd;
  leanpdf_trace("activateIgnoringOtherApps:", flag);
}
static void leanpdf_no_activate(void *self, void *cmd) {
  (void)self; (void)cmd;
  leanpdf_trace("activate", 0);
}
static void leanpdf_no_unhide(void *self, void *cmd, void *sender) {
  (void)self; (void)cmd; (void)sender;
  leanpdf_trace("unhide:", 0);
}
static void leanpdf_no_fullscreen(void *self, void *cmd, void *sender) {
  (void)self; (void)cmd; (void)sender;
  leanpdf_trace("toggleFullScreen:", 0);
}

static void leanpdf_block_activation(void) {
  void *(*getClass)(const char *) = (void *(*)(const char *))dlsym(RTLD_DEFAULT, "objc_getClass");
  void *(*selName)(const char *) = (void *(*)(const char *))dlsym(RTLD_DEFAULT, "sel_registerName");
  void *(*getMethod)(void *, void *) =
    (void *(*)(void *, void *))dlsym(RTLD_DEFAULT, "class_getInstanceMethod");
  void *(*getImp)(void *) = (void *(*)(void *))dlsym(RTLD_DEFAULT, "method_getImplementation");
  void *(*replace)(void *, void *, void *, const char *) =
    (void *(*)(void *, void *, void *, const char *))dlsym(RTLD_DEFAULT, "class_replaceMethod");
  if (getClass == NULL || selName == NULL || getMethod == NULL || getImp == NULL ||
      replace == NULL) return;
  void *cls = getClass("TKApplication");
  if (cls == NULL) cls = getClass("NSApplication");
  if (cls == NULL) return;
  void *setSel = selName("setActivationPolicy:");
  void *m = getMethod(cls, setSel);
  if (m == NULL) return;
  leanpdf_orig_set_policy = (signed char (*)(void *, void *, long))getImp(m);
  replace(cls, setSel, (void *)leanpdf_set_policy, "c@:q");
  replace(cls, selName("activateIgnoringOtherApps:"), (void *)leanpdf_no_activate_bool, "v@:c");
  replace(cls, selName("activate"), (void *)leanpdf_no_activate, "v@:");
  replace(cls, selName("unhide:"), (void *)leanpdf_no_unhide, "v@:@");
  void *fsSel = selName("toggleFullScreen:");
  void *win = getClass("NSWindow");
  if (win != NULL) replace(win, fsSel, (void *)leanpdf_no_fullscreen, "v@:@");
  void *tkWin = getClass("TKWindow");
  if (tkWin != NULL) replace(tkWin, fsSel, (void *)leanpdf_no_fullscreen, "v@:@");
}
#endif

static Tcl_Interp *interp = NULL;
static int quit_requested = 0;

static void drop_init(void); /* the drop section, below */

/* Programs the viewer starts (the worker, the opener of a web address) get none of the descriptors
 * open now: on macOS one pipe of the toolkit would otherwise reach them (seen in 28.18). Lean opens
 * the worker's pipes later and marks them itself. On Windows handles are not passed on by default. */
static void keep_descriptors(void) {
#ifndef _WIN32
  for (int fd = 3; fd < 256; fd++) {
    int flags = fcntl(fd, F_GETFD);
    if (flags != -1) fcntl(fd, F_SETFD, flags | FD_CLOEXEC);
  }
#endif
}

/* Tcl and Tk run script files that environment variables choose (task 29.13b; tried with Tcl 9.1, the
 * code of 9.0.4 is the same): `init.tcl` in TCL_LIBRARY, `tk.tcl` in TK_LIBRARY, `tclIndex` and
 * `pkgIndex.tcl` in the folders of TCLLIBPATH, `msgcat-*.tm` in those of TCL9_0_TM_PATH, TCL9.0_TM_PATH
 * and the like. The first ones run before the belt below, with `exec`. No setting of the viewer
 * needs such a variable, so every one whose name starts with TCL or TK_ is removed before Tcl reads
 * the environment, in this process and so for the programs it starts.
 *
 * The Linux archive has its script libraries in `lib` beside `bin`, and its launcher names them in
 * TCL_LIBRARY and TK_LIBRARY. The shim finds that folder from the program's own path and sets the
 * two itself, to the launcher's values: Tcl would find `lib` by itself, but only after the folder
 * it was built for, and `Run.Tk.openerEnv` recognises the archive by them. Without such a folder (a
 * build from source) Tcl uses the one it was built for.
 *
 * On Windows the same (task 29.13c; read in the sources of Tcl/Tk 9.0.4). Tcl looks for `init.tcl` in
 * TCL_LIBRARY, then in `lib` beside the folder of its DLL (`tclDefaultLibrary`, tclWinInit.c), and not
 * in the folder it was built for. Tk looks for `tk.tcl` in TK_LIBRARY, then in a zip archive named as
 * its DLL in the `lib` and `bin` folders Tcl was built for (auto.tcl), and only then beside the program.
 * (Its Windows build does not define `scriptdir,runtime`, so a plain script there is not found.) For the
 * packaged viewer these are C:/spb/tcltk/lib and bin, folders that any user of the PC may be able to
 * make. */
#ifdef _WIN32
static void set_library(const wchar_t *variable, const wchar_t *root, const wchar_t *folder,
                        const wchar_t *script) {
  wchar_t dir[4096], file[4200];
  size_t n = wcslen(root), f = wcslen(folder), k = wcslen(script);
  if (n + f >= 4096 || n + f + k >= 4200) return;
  wmemcpy(dir, root, n);
  wmemcpy(dir + n, folder, f + 1);
  wmemcpy(file, dir, n + f);
  wmemcpy(file + n + f, script, k + 1);
  if (_waccess(file, 4) != 0) return; /* 4: may be read */
  for (wchar_t *p = dir; *p != 0; p++)
    if (*p == L'\\') *p = L'/'; /* as Tcl writes paths */
  (void)_wputenv_s(variable, dir);
}

static void drop_tcl_variables(const char *exe) {
  (void)exe; /* asked from Windows below, in UTF-16 */
  if (_wenviron == NULL) (void)_wgetenv(L"PATH"); /* fills _wenviron in a program with `main` */
  for (int i = 0; _wenviron != NULL && _wenviron[i] != NULL;) {
    const wchar_t *entry = _wenviron[i];
    const wchar_t *eq = wcschr(entry, L'=');
    wchar_t name[257];
    size_t n = eq == NULL ? 0 : (size_t)(eq - entry);
    if (n > 0 && n < 256 && (_wcsnicmp(entry, L"TCL", 3) == 0 || _wcsnicmp(entry, L"TK_", 3) == 0)) {
      wmemcpy(name, entry, n + 1); /* `NAME=` removes NAME; the later entries move */
      name[n + 1] = 0;
      int removed = _wputenv(name) == 0;
      name[n] = 0;
      if (removed && _wgetenv(name) == NULL) {
        i = 0;
        continue;
      }
    }
    i++;
  }
  /* ROOT\bin\viewer.exe: the folder ROOT */
  wchar_t root[4096];
  DWORD len = GetModuleFileNameW(NULL, root, 4096);
  if (len == 0 || len >= 4096) return;
  for (int up = 0; up < 2; up++) {
    wchar_t *slash = wcsrchr(root, L'\\');
    if (slash == NULL) return;
    *slash = 0;
  }
  set_library(L"TCL_LIBRARY", root, L"\\lib\\tcl" TCL_VERSION, L"\\init.tcl");
  set_library(L"TK_LIBRARY", root, L"\\lib\\tk" TK_VERSION, L"\\tk.tcl");
}
#else
extern char **environ;

static void set_library(const char *variable, const char *root, size_t rootLen, const char *folder,
                        const char *script) {
  char dir[4096], file[4200];
  int n = snprintf(dir, sizeof dir, "%.*s/lib/%s", (int)rootLen, root, folder);
  if (n < 0 || (size_t)n >= sizeof dir) return;
  snprintf(file, sizeof file, "%s/%s", dir, script);
  if (access(file, R_OK) == 0) setenv(variable, dir, 1);
}

static void drop_tcl_variables(const char *exe) {
  for (int i = 0; environ != NULL && environ[i] != NULL;) {
    const char *entry = environ[i];
    const char *eq = strchr(entry, '=');
    if (eq != NULL && (strncmp(entry, "TCL", 3) == 0 || strncmp(entry, "TK_", 3) == 0)) {
      char *name = strndup(entry, (size_t)(eq - entry));
      int removed = name != NULL && unsetenv(name) == 0 && getenv(name) == NULL;
      free(name);
      if (removed) { /* the later entries have moved */
        i = 0;
        continue;
      }
    }
    i++;
  }
  /* ROOT/bin/viewer: the folder ROOT */
  const char *slash = strrchr(exe, '/');
  if (slash == NULL || exe[0] != '/') return;
  do { slash--; } while (slash > exe && *slash != '/');
  if (slash <= exe) return;
  set_library("TCL_LIBRARY", exe, (size_t)(slash - exe), "tcl" TCL_VERSION, "init.tcl");
  set_library("TK_LIBRARY", exe, (size_t)(slash - exe), "tk" TK_VERSION, "tk.tcl");
}
#endif

static lean_obj_res io_ok_unit(void) { return lean_io_result_mk_ok(lean_box(0)); }

/* Test-only options (task 17.6), set by `leanpdf_tk_test_options` before `leanpdf_tk_init`:
 * keep Tk's `send` (the corpus driver's drive mode), and on macOS the background smoke mode
 * (task 10.11: the run never activates the application or shows a window over the user's
 * work) with its activation trace. All off in the shipped viewer. */
static int keep_send = 0;
#ifdef __APPLE__
static int smoke_background = 0; /* read only on macOS (clang warns when set but unused) */
#endif

/* leanpdf_tk_test_options (keepSend background traceActivation : Bool) : IO Unit
 * Test executable only (`Shim.setTestOptions`). `background` and `traceActivation` matter only
 * on macOS. */
LEAN_EXPORT lean_obj_res leanpdf_tk_test_options(uint8_t keepSend, uint8_t background,
                                                 uint8_t traceActivation) {
  keep_send = keepSend != 0;
#ifdef __APPLE__
  smoke_background = background != 0;
  leanpdf_trace_activation = traceActivation != 0;
#else
  (void)background;
  (void)traceActivation;
#endif
  return io_ok_unit();
}


static lean_obj_res io_error(const char *msg) {
  return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(msg)));
}

/* Copies a Tcl string into a Lean string. Tcl's internal strings are UTF-8 except that
 * NUL is encoded as the overlong pair C0 80; the copy turns every C0 80 back into a NUL
 * byte. lean_mk_string_from_bytes replaces any remaining invalid sequence, so the result
 * is always a valid Lean string. */
static lean_obj_res tcl_to_lean(const char *s, Tcl_Size len) {
  if (memchr(s, 0xC0, (size_t)len) == NULL)
    return lean_mk_string_from_bytes(s, (size_t)len);
  char *buf = malloc((size_t)len + 1);
  if (buf == NULL) return lean_mk_string_from_bytes(s, (size_t)len);
  size_t n = 0;
  for (Tcl_Size i = 0; i < len; i++) {
    if ((unsigned char)s[i] == 0xC0 && i + 1 < len && (unsigned char)s[i + 1] == 0x80) {
      buf[n++] = 0;
      i++;
    } else {
      buf[n++] = s[i];
    }
  }
  lean_obj_res r = lean_mk_string_from_bytes(buf, n);
  free(buf);
  return r;
}

/* Copies the interpreter's current result into a Lean string (`tcl_to_lean`). */
static lean_obj_res interp_result(void) {
  Tcl_Size len = 0;
  const char *s = Tcl_GetStringFromObj(Tcl_GetObjResult(interp), &len);
  return tcl_to_lean(s, len);
}

/* leanpdf_tk_init (argv0 : @& String) : IO Unit
 * Creates the interpreter and loads Tcl's and Tk's init scripts (this creates the main
 * window "."), then deletes `exec`, `socket` and (unless kept for a test) `send`. Idempotent. */
LEAN_EXPORT lean_obj_res leanpdf_tk_init(b_lean_obj_arg argv0) {
  if (interp != NULL) return io_ok_unit();
  drop_tcl_variables(lean_string_cstr(argv0)); /* before Tcl's first look at the environment */
  Tcl_FindExecutable(lean_string_cstr(argv0));
  interp = Tcl_CreateInterp();
  if (interp == NULL) return io_error("Tcl_CreateInterp failed");
#ifdef __APPLE__
  int background = smoke_background;
  if (background) {
    leanpdf_block_activation();
    leanpdf_prohibit_activation();
  }
#endif
  if (Tcl_Init(interp) != TCL_OK || Tk_Init(interp) != TCL_OK) {
    lean_object *msg = interp_result();
    Tcl_DeleteInterp(interp);
    interp = NULL;
    return lean_io_result_mk_error(lean_mk_io_user_error(msg));
  }
  /* The belt (task 17.6). Deleting a command that does not exist (Tk on Windows has no
   * `send`) does nothing. Tk's delete callback of `send` withdraws the application from the
   * display's interpreter registry (`winfo interps`), so a `send` to it fails with "no
   * application named ...". */
  Tcl_DeleteCommand(interp, "::exec");
  Tcl_DeleteCommand(interp, "::socket");
  if (!keep_send) Tcl_DeleteCommand(interp, "::send");
#ifdef __APPLE__
  if (background) {
    leanpdf_prohibit_activation();
    /* Keep every toplevel invisible and off the screen: "." now, later ones when mapped.
     * Constant script, no data spliced in. */
    Tcl_EvalEx(interp,
      "wm attributes . -alpha 0.0\n"
      "wm geometry . +-30000+-30000\n"
      "bind all <Map> {+if {[winfo toplevel %W] eq {%W}} {catch {wm attributes %W -alpha 0.0}}}\n",
      -1, TCL_EVAL_GLOBAL);
    Tcl_ResetResult(interp);
  }
#endif
  drop_init();
  keep_descriptors();
  return io_ok_unit();
}

/* leanpdf_tcl_eval (script : @& String) : IO (UInt32 × String)
 * Evaluates `script` at global level; returns the Tcl status code (TCL_OK = 0,
 * TCL_ERROR = 1, ...) and the interpreter result. */
LEAN_EXPORT lean_obj_res leanpdf_tcl_eval(b_lean_obj_arg script) {
  if (interp == NULL) return io_error("leanpdf_tcl_eval: Tk not initialised");
  int status = Tcl_EvalEx(interp, lean_string_cstr(script),
                          (Tcl_Size)(lean_string_size(script) - 1), TCL_EVAL_GLOBAL);
  lean_object *pair = lean_alloc_ctor(0, 2, 0);
  lean_ctor_set(pair, 0, lean_box_uint32((uint32_t)status));
  lean_ctor_set(pair, 1, interp_result());
  return lean_io_result_mk_ok(pair);
}

/* The Tcl command `::leanpdf::emit arg ?arg ...?`: hands its arguments to Lean as an
 * `Array String` (each word as Tcl passed it: no list parsing on either side). A Lean
 * exception becomes a Tcl error (reported by Tk's background-error handler). */
static int emit_cmd(void *cd, Tcl_Interp *ip, int objc, Tcl_Obj *const objv[]) {
  (void)cd;
  if (objc < 2) {
    Tcl_WrongNumArgs(ip, 1, objv, "arg ?arg ...?");
    return TCL_ERROR;
  }
  size_t n = (size_t)objc - 1;
  lean_object *arr = lean_alloc_array(n, n);
  for (size_t i = 0; i < n; i++) {
    Tcl_Size len = 0;
    const char *s = Tcl_GetStringFromObj(objv[i + 1], &len);
    lean_array_set_core(arr, i, tcl_to_lean(s, len));
  }
  lean_object *r = leanpdf_gui_dispatch(arr);
  int ok = lean_io_result_is_ok(r);
  if (!ok) lean_io_result_show_error(r); /* prints "uncaught exception: ..." */
  lean_dec_ref(r);
  if (!ok) {
    Tcl_SetObjResult(ip, Tcl_NewStringObj("leanpdf::emit: Lean handler failed", -1));
    return TCL_ERROR;
  }
  return TCL_OK;
}

/* leanpdf_tk_register_emit : IO Unit — defines the Tcl command `::leanpdf::emit`. */
LEAN_EXPORT lean_obj_res leanpdf_tk_register_emit(void) {
  if (interp == NULL) return io_error("leanpdf_tk_register_emit: Tk not initialised");
  if (Tcl_Eval(interp, "namespace eval ::leanpdf {}") != TCL_OK)
    return io_error("leanpdf_tk_register_emit: cannot create namespace ::leanpdf");
  Tcl_CreateObjCommand(interp, "::leanpdf::emit", emit_cmd, NULL, NULL);
  return io_ok_unit();
}

/* leanpdf_tk_photo_put (name : @& String) (w h : UInt32) (rgba : @& ByteArray) : IO Unit
 * Resizes the existing photo image `name` to w×h and copies `rgba` (rows top to bottom,
 * 4 bytes per pixel R, G, B, A, no padding) into it, replacing its pixels. Fails when the
 * image does not exist, the buffer is shorter than 4·w·h bytes, or Tk runs out of memory. */
LEAN_EXPORT lean_obj_res leanpdf_tk_photo_put(b_lean_obj_arg name, uint32_t w, uint32_t h,
                                              b_lean_obj_arg rgba) {
  if (interp == NULL) return io_error("leanpdf_tk_photo_put: Tk not initialised");
  if (w == 0 || h == 0 || w > 65535 || h > 65535)
    return io_error("leanpdf_tk_photo_put: image size out of range");
  size_t need = (size_t)w * (size_t)h * 4;
  if (lean_sarray_size(rgba) < need)
    return io_error("leanpdf_tk_photo_put: pixel buffer too short");
  Tk_PhotoHandle ph = Tk_FindPhoto(interp, lean_string_cstr(name));
  if (ph == NULL) return io_error("leanpdf_tk_photo_put: no such photo image");
  Tk_PhotoBlank(ph);
  if (Tk_PhotoSetSize(interp, ph, (int)w, (int)h) != TCL_OK)
    return io_error("leanpdf_tk_photo_put: cannot resize photo");
  Tk_PhotoImageBlock block;
  block.pixelPtr = (unsigned char *)lean_sarray_cptr(rgba);
  block.width = (int)w;
  block.height = (int)h;
  block.pitch = (int)w * 4;
  block.pixelSize = 4;
  block.offset[0] = 0;
  block.offset[1] = 1;
  block.offset[2] = 2;
  block.offset[3] = 3;
  if (Tk_PhotoPutBlock(interp, ph, &block, 0, 0, (int)w, (int)h, TK_PHOTO_COMPOSITE_SET) !=
      TCL_OK)
    return io_error("leanpdf_tk_photo_put: Tk_PhotoPutBlock failed");
  return io_ok_unit();
}

/* leanpdf_tk_mainloop : IO Unit — processes events until the main window is destroyed or
 * leanpdf_tk_quit is called. */
LEAN_EXPORT lean_obj_res leanpdf_tk_mainloop(void) {
  if (interp == NULL) return io_error("leanpdf_tk_mainloop: Tk not initialised");
  quit_requested = 0;
  while (!quit_requested && Tk_GetNumMainWindows() > 0) Tcl_DoOneEvent(0);
  return io_ok_unit();
}

/* leanpdf_tk_quit : IO Unit — makes leanpdf_tk_mainloop return after the current event. */
LEAN_EXPORT lean_obj_res leanpdf_tk_quit(void) {
  quit_requested = 1;
  return io_ok_unit();
}

/* leanpdf_tk_x64_on_arm64 : IO Bool — whether this process is x64 code emulated on an ARM64
 * machine (Windows on ARM; ledger Decisions 2026-12-15 (21.5b)). The worker is the same x64
 * build on the same machine, so it then runs without the dynamic-code mitigation, and the
 * viewer warns (`Viewer.emulationWarning`). The check is the worker's `sp_x64_on_arm64`:
 * `IsWow64Process2` reports the native machine (ARM64) but process machine UNKNOWN for
 * emulated x64, so the process's machine comes from `GetProcessInformation
 * (ProcessMachineTypeInfo)`. False off Windows and when Windows cannot tell. */
#ifdef _WIN32
LEAN_EXPORT lean_obj_res leanpdf_tk_x64_on_arm64(void) {
  USHORT pm = 0, nm = 0;
  int on = 0;
  if (IsWow64Process2(GetCurrentProcess(), &pm, &nm) && nm == IMAGE_FILE_MACHINE_ARM64) {
    PROCESS_MACHINE_INFORMATION pmi;
    ZeroMemory(&pmi, sizeof pmi);
    if (GetProcessInformation(GetCurrentProcess(), ProcessMachineTypeInfo, &pmi, sizeof pmi))
      on = pmi.ProcessMachine == IMAGE_FILE_MACHINE_AMD64;
  }
  return lean_io_result_mk_ok(lean_box(on ? 1 : 0));
}
#else
LEAN_EXPORT lean_obj_res leanpdf_tk_x64_on_arm64(void) {
  return lean_io_result_mk_ok(lean_box(0));
}
#endif

/* ---------------------------------------------------------------------------------------------
 * Files dropped on the window (task 28.15, issue #21, ledger Decision D28 (3)).
 *
 * One queue holds the entries of the last drop: records `kind text NUL` in one buffer, bounded
 * in number and size. A drop over a bound is refused as a whole. A new drop replaces what is
 * left of the one before. The program hears `::leanpdf::emit drop` from a timer, after the
 * protocol's last answer, so that no dialog it opens keeps the other application waiting. */
#define DROP_MAX_ENTRIES 10000 /* `Drop.maxEntries` */
#define DROP_MAX_BYTES (4 * 1024 * 1024)
#define DROP_PATH 1
#define DROP_URI 2

static char *drop_buf = NULL;
static size_t drop_len = 0, drop_cap = 0, drop_pos = 0, drop_count = 0;
static int drop_over = 0, drop_told = 0;

static void drop_clear(void) {
  free(drop_buf);
  drop_buf = NULL;
  drop_len = drop_cap = drop_pos = drop_count = 0;
  drop_over = 0;
}

/* Adds an entry of `n` bytes, none of them NUL. */
static void drop_add(char kind, const char *s, size_t n) {
  if (n == 0 || drop_over) return;
  if (drop_count >= DROP_MAX_ENTRIES || n > DROP_MAX_BYTES || drop_len + n + 2 > DROP_MAX_BYTES) {
    drop_over = 1;
    return;
  }
  if (drop_len + n + 2 > drop_cap) {
    size_t cap = drop_cap == 0 ? 1024 : drop_cap;
    while (cap < drop_len + n + 2) cap *= 2;
    char *p = realloc(drop_buf, cap);
    if (p == NULL) {
      drop_over = 1;
      return;
    }
    drop_buf = p;
    drop_cap = cap;
  }
  drop_buf[drop_len++] = kind;
  memcpy(drop_buf + drop_len, s, n);
  drop_len += n;
  drop_buf[drop_len++] = 0;
  drop_count++;
}

/* Adds the lines of a `text/uri-list` that are not empty and no comment. */
static void drop_add_uri_list(const char *s, size_t n) {
  size_t i = 0;
  while (i < n) {
    size_t j = i;
    while (j < n && s[j] != '\r' && s[j] != '\n' && s[j] != 0) j++;
    if (s[i] != '#') drop_add(DROP_URI, s + i, j - i);
    i = j + 1;
  }
}

static void drop_tell(void *cd) {
  (void)cd;
  drop_told = 0;
  if (interp == NULL) return;
  int status = Tcl_EvalEx(interp, "::leanpdf::emit drop", -1, TCL_EVAL_GLOBAL);
  if (status != TCL_OK) Tcl_BackgroundException(interp, status);
}

/* Ends a drop: drops everything when a bound was passed, and tells the program (also then: it
 * says that nothing could be opened). Returns whether there is an entry. */
static int drop_end(void) {
  if (drop_over) drop_clear();
  if (!drop_told) {
    drop_told = 1;
    Tcl_CreateTimerHandler(0, drop_tell, NULL);
  }
  return drop_count > 0;
}

/* leanpdf_tk_take_drop : IO (UInt32 × ByteArray) — the next entry and its kind; 0 and no bytes
 * when none is left. */
LEAN_EXPORT lean_obj_res leanpdf_tk_take_drop(void) {
  uint32_t kind = 0;
  const char *s = "";
  size_t n = 0;
  if (drop_pos < drop_len) {
    kind = (uint32_t)(unsigned char)drop_buf[drop_pos];
    s = drop_buf + drop_pos + 1;
    n = strlen(s);
    drop_pos += n + 2;
  }
  lean_object *bytes = lean_alloc_sarray(1, n, n);
  memcpy(lean_sarray_cptr(bytes), s, n);
  lean_object *pair = lean_alloc_ctor(0, 2, 0);
  lean_ctor_set(pair, 0, lean_box_uint32(kind));
  lean_ctor_set(pair, 1, bytes);
  return lean_io_result_mk_ok(pair);
}

/* leanpdf_tk_test_drop (text : @& String) (uriList : Bool) : IO Unit
 * Test executable only (`Shim.testDrop`): a drop of one path or of a whole `text/uri-list`. */
LEAN_EXPORT lean_obj_res leanpdf_tk_test_drop(b_lean_obj_arg text, uint8_t uriList) {
  if (interp == NULL) return io_error("leanpdf_tk_test_drop: Tk not initialised");
  const char *s = lean_string_cstr(text);
  drop_clear();
  if (uriList)
    drop_add_uri_list(s, lean_string_size(text) - 1);
  else
    drop_add(DROP_PATH, s, strlen(s));
  drop_end();
  return io_ok_unit();
}

#if defined(__APPLE__)

/* Aqua: Tk calls `::tk::mac::OpenDocument path ...` for files opened with the application (Finder,
 * the Dock icon). The shim is that command, so no script handles the paths. */
static int drop_open_document(void *cd, Tcl_Interp *ip, int objc, Tcl_Obj *const objv[]) {
  (void)cd;
  (void)ip;
  drop_clear();
  if (objc - 1 > DROP_MAX_ENTRIES) drop_over = 1;
  for (int i = 1; i < objc && !drop_over; i++) {
    Tcl_Size len = 0;
    const char *s = Tcl_GetStringFromObj(objv[i], &len);
    drop_add(DROP_PATH, s, (size_t)len);
  }
  drop_end();
  return TCL_OK;
}

static void drop_init(void) {
  if (Tcl_Eval(interp, "namespace eval ::tk::mac {}") == TCL_OK)
    Tcl_CreateObjCommand(interp, "::tk::mac::OpenDocument", drop_open_document, NULL, NULL);
  Tcl_ResetResult(interp);
}

#elif defined(_WIN32)

/* Windows: Explorer posts WM_DROPFILES to a window that called DragAcceptFiles. That is Tk's
 * wrapper window, the frame around "."; its window procedure is replaced by one that takes this
 * message and passes on every other. Tk makes a new wrapper when the window's style changes, so
 * each map and configure event looks whether it is still the same. */
#include <shellapi.h>
#include "tkPlatDecls.h"

static HWND drop_hwnd = NULL;
static WNDPROC drop_next_proc = NULL;

static void drop_files(HDROP h) {
  drop_clear();
  UINT n = DragQueryFileW(h, 0xFFFFFFFF, NULL, 0);
  if (n > DROP_MAX_ENTRIES) drop_over = 1;
  for (UINT i = 0; i < n && !drop_over; i++) {
    UINT len = DragQueryFileW(h, i, NULL, 0);
    if (len == 0 || len > 65535) continue;
    WCHAR *w = malloc(((size_t)len + 1) * sizeof(WCHAR));
    char *u = malloc((size_t)len * 3 + 1);
    if (w != NULL && u != NULL && DragQueryFileW(h, i, w, len + 1) == len) {
      int m = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, w, (int)len, u, (int)len * 3,
                                  NULL, NULL);
      if (m > 0) drop_add(DROP_PATH, u, (size_t)m);
    }
    free(w);
    free(u);
  }
  DragFinish(h);
  drop_end();
}

static LRESULT CALLBACK drop_window_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  WNDPROC next = drop_next_proc;
  if (msg == WM_DROPFILES) {
    drop_files((HDROP)wp);
    return 0;
  }
  if (msg == WM_NCDESTROY) {
    SetWindowLongPtrW(hwnd, GWLP_WNDPROC, (LONG_PTR)next);
    if (hwnd == drop_hwnd) drop_hwnd = NULL;
  }
  return CallWindowProcW(next, hwnd, msg, wp, lp);
}

static void drop_window_event(void *cd, XEvent *ev) {
  (void)cd;
  if (ev->type != MapNotify && ev->type != ConfigureNotify) return;
  Tk_Window win = Tk_MainWindow(interp);
  if (win == NULL || Tk_WindowId(win) == None) return;
  HWND top = GetAncestor(Tk_GetHWND(Tk_WindowId(win)), GA_ROOT);
  if (top == NULL || top == drop_hwnd) return;
  WNDPROC old = (WNDPROC)GetWindowLongPtrW(top, GWLP_WNDPROC);
  if (old == NULL || old == drop_window_proc) return;
  drop_next_proc = old; /* the same procedure for every wrapper: Tk's window class */
  drop_hwnd = top;
  SetWindowLongPtrW(top, GWLP_WNDPROC, (LONG_PTR)drop_window_proc);
  DragAcceptFiles(top, TRUE);
}

static void drop_init(void) {
  Tk_Window win = Tk_MainWindow(interp);
  if (win != NULL) Tk_CreateEventHandler(win, StructureNotifyMask, drop_window_event, NULL);
}

#else

/* X11: the target side of the XDND protocol, version 5
 * (https://www.freedesktop.org/wiki/Specifications/XDND/). The source looks for the property
 * `XdndAware` on the window the window manager handles: Tk's wrapper, the parent of ".". The
 * messages are client messages to that window; the names come as the selection `XdndSelection`
 * converted to `text/uri-list` into a property of the same window. A drag without that type is
 * answered "not accepted". Every request that names the source's window runs under an error
 * handler that ignores its errors: the source may be gone, and Tk's own handler would end the
 * viewer. */
#include <X11/Xlib.h>
#include <X11/Xatom.h>

enum { XA_AWARE, XA_ENTER, XA_POSITION, XA_STATUS, XA_LEAVE, XA_DROP, XA_FINISHED, XA_SELECTION,
       XA_COPY, XA_TYPES, XA_URIS, XA_DATA, XA_COUNT };
static char *drop_atom_names[XA_COUNT] = {
  "XdndAware", "XdndEnter", "XdndPosition", "XdndStatus", "XdndLeave", "XdndDrop",
  "XdndFinished", "XdndSelection", "XdndActionCopy", "XdndTypeList", "text/uri-list",
  "LEANPDF_DROP" };
static Atom drop_atom[XA_COUNT];
static Display *drop_display = NULL;
static Window drop_window = None; /* the wrapper that has XdndAware */
static Window drop_source = None; /* the source of the drag over it */
static int drop_accept = 0, drop_waiting = 0;

/* Sends the source a message of ours: this window, then `flags` and `action`. */
static void drop_send(Atom type, long flags, Atom action, int action_at) {
  XEvent e;
  memset(&e, 0, sizeof e);
  e.xclient.type = ClientMessage;
  e.xclient.display = drop_display;
  e.xclient.window = drop_source;
  e.xclient.message_type = type;
  e.xclient.format = 32;
  e.xclient.data.l[0] = (long)drop_window;
  e.xclient.data.l[1] = flags;
  e.xclient.data.l[action_at] = (long)action;
  Tk_ErrorHandler h = Tk_CreateErrorHandler(drop_display, -1, -1, -1, NULL, NULL);
  XSendEvent(drop_display, drop_source, False, NoEventMask, &e);
  Tk_DeleteErrorHandler(h);
  XFlush(drop_display);
}

/* XdndFinished, and the drag is over. */
static void drop_finish(int ok) {
  drop_send(drop_atom[XA_FINISHED], ok ? 1 : 0, ok ? drop_atom[XA_COPY] : None, 2);
  drop_source = None;
  drop_accept = drop_waiting = 0;
}

/* Whether the source's property XdndTypeList (used for more than three types) has the URI list. */
static int drop_types_have_uris(void) {
  Atom type = None;
  int format = 0, found = 0;
  unsigned long n = 0, after = 0;
  unsigned char *data = NULL;
  Tk_ErrorHandler h = Tk_CreateErrorHandler(drop_display, -1, -1, -1, NULL, NULL);
  if (XGetWindowProperty(drop_display, drop_source, drop_atom[XA_TYPES], 0, 1024, False, XA_ATOM,
                         &type, &format, &n, &after, &data) == Success &&
      type == XA_ATOM && format == 32 && data != NULL)
    for (unsigned long i = 0; i < n; i++)
      if (((Atom *)data)[i] == drop_atom[XA_URIS]) found = 1;
  if (data != NULL) XFree(data);
  Tk_DeleteErrorHandler(h);
  return found;
}

/* Reads the converted selection into the queue; whether there is an entry. */
static int drop_read(void) {
  Atom type = None;
  int format = 0;
  unsigned long n = 0, after = 0;
  unsigned char *data = NULL;
  drop_clear();
  if (XGetWindowProperty(drop_display, drop_window, drop_atom[XA_DATA], 0, DROP_MAX_BYTES / 4,
                         False, AnyPropertyType, &type, &format, &n, &after, &data) == Success &&
      data != NULL) {
    /* A list over the bound, or one sent in pieces (type INCR, format 32), is refused. */
    if (after != 0)
      drop_over = 1;
    else if (format == 8)
      drop_add_uri_list((const char *)data, n);
  }
  if (data != NULL) XFree(data);
  XDeleteProperty(drop_display, drop_window, drop_atom[XA_DATA]);
  return drop_end();
}

/* Sees every X event before Tk does; 1 when it was one of the protocol's. */
static int drop_x_event(void *cd, XEvent *ev) {
  (void)cd;
  if (drop_window == None) return 0;
  if (ev->type == SelectionNotify) {
    if (ev->xselection.requestor != drop_window ||
        ev->xselection.selection != drop_atom[XA_SELECTION]) return 0;
    if (drop_waiting) drop_finish(ev->xselection.property != None && drop_read());
    return 1;
  }
  if (ev->type != ClientMessage || ev->xclient.window != drop_window ||
      ev->xclient.format != 32) return 0;
  Atom t = ev->xclient.message_type;
  const long *l = ev->xclient.data.l;
  if (t == drop_atom[XA_ENTER]) {
    drop_source = (Window)l[0];
    drop_waiting = 0;
    drop_accept = 0;
    if (((l[1] >> 24) & 0xFF) >= 3 && drop_source != None) {
      for (int i = 2; i < 5; i++)
        if ((Atom)l[i] == drop_atom[XA_URIS]) drop_accept = 1;
      if (!drop_accept && (l[1] & 1)) drop_accept = drop_types_have_uris();
    }
    return 1;
  }
  if (t != drop_atom[XA_POSITION] && t != drop_atom[XA_LEAVE] && t != drop_atom[XA_DROP]) return 0;
  if (drop_source == None || (Window)l[0] != drop_source || drop_waiting) return 1;
  if (t == drop_atom[XA_POSITION]) {
    drop_send(drop_atom[XA_STATUS], drop_accept, drop_accept ? drop_atom[XA_COPY] : None, 4);
  } else if (t == drop_atom[XA_LEAVE]) {
    drop_source = None;
    drop_accept = 0;
  } else if (!drop_accept) {
    drop_finish(0);
  } else {
    drop_waiting = 1;
    XConvertSelection(drop_display, drop_atom[XA_SELECTION], drop_atom[XA_URIS],
                      drop_atom[XA_DATA], drop_window, (Time)((unsigned long)l[2] & 0xFFFFFFFFUL));
    XFlush(drop_display);
  }
  return 1;
}

/* "." was mapped: its wrapper exists. */
static void drop_window_event(void *cd, XEvent *ev) {
  (void)cd;
  if (ev->type != MapNotify) return;
  Tk_Window win = Tk_MainWindow(interp);
  if (win == NULL || Tk_WindowId(win) == None) return;
  Window root = None, parent = None, *children = NULL;
  unsigned int n = 0;
  if (!XQueryTree(drop_display, Tk_WindowId(win), &root, &parent, &children, &n)) return;
  if (children != NULL) XFree(children);
  if (parent == None || parent == root || parent == drop_window) return;
  Atom version = 5;
  XChangeProperty(drop_display, parent, drop_atom[XA_AWARE], XA_ATOM, 32, PropModeReplace,
                  (unsigned char *)&version, 1);
  drop_window = parent;
}

static void drop_init(void) {
  Tk_Window win = Tk_MainWindow(interp);
  if (win == NULL) return;
  drop_display = Tk_Display(win);
  if (!XInternAtoms(drop_display, drop_atom_names, XA_COUNT, False, drop_atom)) return;
  Tk_CreateGenericHandler(drop_x_event, NULL);
  Tk_CreateEventHandler(win, StructureNotifyMask, drop_window_event, NULL);
}

#endif

/* ---- Opening a web address (task 28.18) ------------------------------------------------ */

/* leanpdf_tk_shell_open (address : @& String) : IO UInt32
 * Windows only: gives the address as it is (UTF-16) to the program registered for its scheme;
 * no command line is built here. Returns ShellExecuteW's result: above 32 is success. The caller
 * (`Run.Tk.openUri`) has checked that it is a web address without quotes or backslashes. On Linux
 * and macOS the interpreter starts xdg-open or open itself. */
LEAN_EXPORT lean_obj_res leanpdf_tk_shell_open(b_lean_obj_arg address) {
#ifdef _WIN32
  const char *s = lean_string_cstr(address);
  int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, NULL, 0);
  WCHAR *w = n > 0 ? malloc((size_t)n * sizeof(WCHAR)) : NULL;
  if (w == NULL) return io_error("the address could not be converted");
  if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s, -1, w, n) != n) {
    free(w);
    return io_error("the address could not be converted");
  }
  INT_PTR r = (INT_PTR)ShellExecuteW(NULL, L"open", w, NULL, NULL, SW_SHOWNORMAL);
  free(w);
  return lean_io_result_mk_ok(lean_box_uint32(r > 32 ? 33 : (uint32_t)r));
#else
  (void)address;
  return io_error("ShellExecuteW exists only on Windows");
#endif
}
