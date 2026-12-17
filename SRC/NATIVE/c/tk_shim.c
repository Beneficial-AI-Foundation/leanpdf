/*
 * tk_shim.c — the Tcl/Tk shim of the safe-pdf viewer (trusted, hand-written, unverified;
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
 * The shim reads no environment variable: the test-only options (keep `send`, the macOS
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
 * Builds against Tcl/Tk 9.0 (Debian, Homebrew) and 8.6 (Ubuntu's `tk-dev`).
 */
#include <lean/lean.h>
#include <tcl.h>
#include <tk.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#ifndef TCL_SIZE_MAX /* Tcl 8.6 has no Tcl_Size; lengths are int there */
typedef int Tcl_Size;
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
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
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
