import Lake

open System Lake DSL

/-!
# leanpdf build configuration

This file was `lakefile.toml` until task 8.2a. A TOML configuration cannot compile C
(custom `target`s and `extern_lib` exist only in the Lean DSL) and cannot ask `pkg-config`
for flags, so the Tcl/Tk shim of the native viewer (`SRC/NATIVE/c/tk_shim.c`, ledger Decisions 8.1)
forced the switch. Every setting of the TOML file is preserved below: package name and
version, the default targets `LeanPdf` and `inspect`, `autoImplicit = false`,
`relaxedAutoImplicit = false`, lib `Tests` with every module under `Tests` (now
`SRC/LEAN/TEST/Tests/`), and the
executables `inspect`, `tests`, `fuzz`.

**Tk stays out of the default build.** The shim is *not* an `extern_lib`: Lake links every
`extern_lib` of a package into every executable, so `inspect`, `tests` and `fuzz` would need
Tcl/Tk to link. Instead the shim is a custom `target tkShim` (an object file) attached only to
the viewer executables through their `moreLinkObjs`. Lake probes for link flags when it
loads the configuration. A missing Tk is only an error when building the shim.

The pattern (pkg-config helper, macOS Homebrew keg paths, Linux system library directories
behind Lean's sysroot) is copied from the sibling project bib-lean's `lakefile.lean` (same
author/organisation), reduced to Tcl/Tk.
-/

/-- Windows only (task 20.6; ledger Decisions 2026-12-15 (20.1) (c)): the MSYS2 **CLANG64**
environment the viewer's Tcl/Tk is built in, e.g. `C:/msys64/clang64`. Taken from the
environment variable `LEANPDF_CLANG64` (a Windows path, forward slashes allowed), else
`C:/msys64/clang64` when that directory exists; `none` off Windows or when neither is there.

CLANG64 because its C runtime and compiler match Lean's Windows toolchain: `lean.exe` imports
`ucrtbase.dll` (UCRT, not `msvcrt.dll`) and ships `libc++.dll`, i.e. it was built with MSYS2's
clang/UCRT environment. The viewer build takes two programs from it: `bin/pkg-config.exe`
(`pkgConfig`, which reads the built Tcl/Tk's `tk.pc` through `PKG_CONFIG_PATH`) and
`bin/clang.exe` (`tkShim`). Lean's own clang cannot compile the shim: its Windows sysroot has
no C library or Windows SDK headers, and its reduced clang resource directory lacks headers
the MinGW C library headers include (`mm_malloc.h`), so the shim needs the environment's
compiler with its own headers. The object is linked by Lean's clang/lld like every other. -/
def winClang64 : IO (Option FilePath) := do
  unless Platform.isWindows do return none
  if let some d ← IO.getEnv "LEANPDF_CLANG64" then
    unless d.isEmpty do return some d
  let d : FilePath := "C:/msys64/clang64"
  return if ← d.isDir then some d else none

/-- Runs `pkg-config` with `args` and splits its output into words. `none` when
`pkg-config` or the package is missing (with the error text when `loud`). On macOS,
Homebrew's keg directories for `tcl-tk` are appended to `PKG_CONFIG_PATH` in case the
formula is not linked into `/opt/homebrew/lib/pkgconfig`. On Windows the program is the
CLANG64 environment's `bin/pkg-config.exe` (`winClang64`) when there is one, so neither a
`pkg-config` elsewhere on `PATH` nor `PATH` itself matters; `PKG_CONFIG_PATH` must name the
built Tcl/Tk's `lib/pkgconfig` (a Windows path). -/
def pkgConfig (args : Array String) (loud : Bool := false) : IO (Option (Array String)) := do
  let cmd := match ← winClang64 with
    | some env => (env / "bin" / "pkg-config.exe").toString
    | none => "pkg-config"
  let kegs := #["/opt/homebrew/opt/tcl-tk/lib/pkgconfig", "/usr/local/opt/tcl-tk/lib/pkgconfig"]
  let old := (← IO.getEnv "PKG_CONFIG_PATH").getD ""
  let path := if System.Platform.isOSX then
      ":".intercalate ((if old.isEmpty then #[] else #[old]) ++ kegs).toList
    else old
  try
    let out ← IO.Process.output
      { cmd, args, env := #[("PKG_CONFIG_PATH", some path)] }
    if out.exitCode != 0 then
      if loud then IO.eprintln s!"pkg-config {" ".intercalate args.toList} failed: {out.stderr}"
      return none
    return some <| (out.stdout.split Char.isWhitespace).toArray.filterMap fun w =>
      if w.isEmpty then none else some w.toString
  catch e =>
    if loud then IO.eprintln s!"could not run pkg-config: {e}"
    return none

/-- Some distributions suffix the pkg-config name. Skip an older unsuffixed Tk. -/
def tkPackage : IO (Option String) := do
  for name in #["tk", "tk9.0"] do
    if (← pkgConfig #["--atleast-version=9.0", name]).isSome then return some name
  return none

/-- Existing system library directories in compiler search order, without private Tk paths. -/
def systemLibDirs : IO (Array String) := do
  let mut cands : Array String := #[]
  try
    let out ← IO.Process.output { cmd := "cc", args := #["-print-search-dirs"] }
    for line in out.stdout.splitOn "\n" do
      if line.startsWith "libraries: =" then
        cands := cands ++ ((line.drop "libraries: =".length).toString.splitOn ":").toArray
  catch _ => pure ()
  let mut dirs : Array String := #[]
  for d in cands do
    if d.isEmpty then continue
    unless ← System.FilePath.isDir d do continue
    let r := (← IO.FS.realPath d).toString
    unless dirs.contains r do dirs := dirs.push r
  return dirs

/--
Link flags of the viewer's Tcl/Tk (`pkg-config --libs tk`), computed once when the lakefile
is elaborated (re-run with `lake -R` if Tk moves). Empty, silently, when Tk is missing:
only the `viewer` executable uses them.

On Windows (task 20.6) the flags are `tk.pc`'s as they are: `-L<prefix>/lib` and the import
libraries of the Tcl/Tk 9.0.4 built under MSYS2 CLANG64 from the pinned sources
(`.github/workflows/windows.yml`, job `windows-viewer`), which Lean's clang/lld links
directly. Set `PKG_CONFIG_PATH` to `<prefix>/lib/pkgconfig` (and `LEANPDF_CLANG64` unless
MSYS2 is in `C:/msys64`) before the first `lake` call. At run time the Tcl/Tk DLLs must be next
to the executable or on `PATH`.

On Linux Lean links with its bundled `clang` + `ld.lld` and `--sysroot <toolchain>`, whose
`lib/glibc` holds old glibc link stubs; the system library directories are not searched, so
`-ltk…` would fail with "unable to find library". The system directories are therefore added
as `-Wl,-L<dir>` (searched **after** the toolchain's own directories, so `-lc`, `-lm`, … keep
resolving to Lean's copies) and `--allow-shlib-undefined` lets the system Tk reference newer
glibc symbol versions, resolved by the system glibc at run time. (bib-lean docs/SPIKES.md.)

Beside Tk, the shim itself calls Xlib on Linux (`-lX11`; Tk needs it anyway) and
`DragQueryFileW` on Windows (`-lshell32`, in Lean's sysroot) for files dropped on the window
(task 28.15).
-/
def currentTkLinkArgs : IO (Array String) := do
  let some name ← tkPackage | return #[]
  let some libs ← pkgConfig #["--libs", name] | return #[]
  if Platform.isOSX then
    return libs
  if Platform.isWindows then
    return libs.push "-lshell32"
  let libs := libs.map fun a => if a.startsWith "-L" && a.length > 2 then s!"-Wl,{a}" else a
  let dirs ← systemLibDirs
  let mut args := libs.push "-lX11"
  if let some (dir : String) := ((← pkgConfig #["--variable=libdir", name]).getD #[])[0]? then
    if ← FilePath.isDir dir then
      let path := (← IO.FS.realPath dir).toString
      unless dirs.contains path do
        unless args.contains s!"-Wl,-L{path}" do args := args.push s!"-Wl,-L{path}"
        if (← IO.getEnv "LEANPDF_NO_TK_RPATH") != some "1" then
          args := args.push s!"-Wl,-rpath,{path}"
  return args ++ dirs.map (s!"-Wl,-L{·}") ++ #["-Wl,--allow-shlib-undefined"]

/-- Capture the flags at configuration time for both executables and the stale-config check. -/
def tkLinkArgs : Array String := run_io currentTkLinkArgs

/-- The package version, read from the app's one version line `Menu.appVersion`
(`SRC/LEAN/CODE/LeanPdf/Shell/App/Menu/Commands.lean`, task 19.8): the About boxes show that constant, so
the version is written once. A change there reaches Lake when this file is next reconfigured
(`lake build -R`); nothing at run time reads the package version. -/
def appVersion : StdVer :=
  let src := include_str "SRC/LEAN/CODE/LeanPdf/Shell/App/Menu/Commands.lean"
  let rest := (src.splitOn "def appVersion : String := \"").getD 1 ""
  match StdVer.parse (rest.takeWhile (· != '"')).toString with
  | .ok v => v
  | .error _ => v!"0.0.0"

/-- Assertions build (task 29.14): with `-Kasserts=1` this package's generated C is compiled
without `NDEBUG` (Lake's `-O3 -DNDEBUG` comes first, so `-UNDEBUG` wins) and with
`SRC/NATIVE/c/leanpdf_assert_generated.h` force-included. The asserts in the inline functions of
`lean.h` are then live, among them `assert(i < size)` behind every proof-carrying read `a[i]'h`; the
header adds them to the proof-carrying writes and to `FloatArray` (task 29.14a); and a failed one
aborts without reading stdin. Without the option this is empty: the normal build's
flags and traces do not change.

**Never pass the option in the normal checkout.** Lake keeps the `-K` options of the last
configuration and later calls without them reuse them, until the next `lake -R`. Only
`SRC/TOOLS/asserts.sh` uses it, in a workspace of its own, where it also gives the flags to
`jpeg2000` and `jbig2` (this file cannot set a dependency's flags). -/
def assertsLeancArgs : Array String :=
  if get_config? asserts == some "1" then
    #["-UNDEBUG", "-DLEANPDF_GENERATED_C", "-include",
      (__dir__ / "SRC" / "NATIVE" / "c" / "leanpdf_assert_generated.h").toString]
  else #[]

package «leanpdf» where
  version := appVersion
  leanOptions := #[⟨`autoImplicit, false⟩, ⟨`relaxedAutoImplicit, false⟩]
  -- macOS: compile Lean's C output for the app's minimum, macOS 15 (decided 2026-11-24, task
  -- 11.6a), so `libleanpdfffi.a` links into `LeanPdf.app` without "built for newer macOS"
  -- warnings; no effect elsewhere.
  moreLeancArgs :=
    (if System.Platform.isOSX then #["-mmacosx-version-min=15.0"] else #[]) ++ assertsLeancArgs
  -- The same when a program is linked, or Lake marks it as made for macOS 99.0, unless the caller has set
  -- MACOSX_DEPLOYMENT_TARGET as `packaging/macos/build-release.sh` does (found by the check of the bundles, 30.23).
  moreLinkArgs := if System.Platform.isOSX then #["-mmacosx-version-min=15.0"] else #[]

require jpeg2000 from git
  "https://github.com/Beneficial-AI-Foundation/jpeg2000-lean.git" @
  "666bc41e3260dcef32dc6b936a65f91e14e9c16c"
  with NameMap.empty.insert `libraryOnly "true"

require jbig2 from git
  "https://github.com/Beneficial-AI-Foundation/lean-jbig2.git" @
  "39235238dc2881b75badc955aabc01d11b353d8d"
  with NameMap.empty.insert `libraryOnly "true"

/-! ## lean-gtk, only with `-Kgtk=true` (task 30.6; ledger Decision D30 (11))

The GUI toolkit of the second viewer. The pin is a commit on lean-gtk's main. It stays out of the
ordinary build and of the release recipe until task 30.27 removes the option (ledger Decision
2026-12-27). `libraryOnly` keeps lean-gtk's own `Tests.*`
modules out, so `tests` and `fuzz` build with the option on too.

* Build with it: `lake -R -Kgtk=true build …`. Back to normal: `lake -R build`. Lake keeps the
  options of the last `-R`, so switch back before the ordinary gate.
* `lake-manifest.json` lists lean-gtk either way; `lake update` must be run with the option,
  otherwise it drops the entry.
* Everything that imports `LeanGtk.*` is declared under the same option. No default target,
  `tests` or `fuzz` may reach it. Task 30.27 removes the option. -/

meta if get_config? gtk == some "true" then
require «lean-gtk» from git
  "https://github.com/Beneficial-AI-Foundation/lean-gtk.git" @
  "1a8751e4cffc647aa598a126f527b686dc17e112"
  with NameMap.empty.insert `libraryOnly "true"

/-- The program (VeriApps Guide Appendix C.1 `CODE`, task 19.2a): the verified core and the
unverified shell modules it umbrella-imports (`SRC/LEAN/CODE/LeanPdf.lean`). It imports neither
`LeanPdfSpec` nor `LeanPdfProof` (checked by `SRC/TOOLS/check-hygiene.sh`). `LeanPdfApp`,
`LeanPdfCore` and `LeanPdfFfi` share its source directory: Lake gives a library every module under
its root name, so all `LeanPdf.*` modules must be found in one folder. -/
@[default_target] lean_lib LeanPdf where
  srcDir := "SRC/LEAN/CODE"

/-- What is promised about the program (Appendix C.1 `SPECS`): imports `LeanPdf.*` only. Its
modules are named by folder (Decisions 19.3): `SPECS_FOR_HUMANS.«Category».Topic` (primary specs,
read by `SRC/TOOLS/specs_csv.py`), `SECONDARY_SPECS.Topic` and `MODELS.Name` (the reference
definitions a statement needs), plus the umbrella `LeanPdfSpec`. -/
@[default_target] lean_lib LeanPdfSpec where
  srcDir := "SRC/LEAN/SPECS"
  globs := #[.one `LeanPdfSpec, .submodules `SPECS_FOR_HUMANS, .submodules `SECONDARY_SPECS,
    .submodules `MODELS]

/-- The proofs (Appendix C.1 `PROOFS`): `LeanPdfProof.Spec.*`, the former `LeanPdf/Spec/` files
(namespaces `LeanPdf.Spec…` unchanged). Imports `LeanPdf.*` and `LeanPdfSpec.*`. -/
@[default_target] lean_lib LeanPdfProof where
  srcDir := "SRC/LEAN/PROOFS"

/-- The pure, Tk-free part of the viewer shell: Tcl scripts as data and the proofs that
quoting is injection-free. A default target so that `SRC/LEAN/TOOLS/axioms.lean` can audit its
theorems after a plain `lake build`. -/
@[default_target] lean_lib LeanPdfApp where
  srcDir := "SRC/LEAN/CODE"
  roots := #[`LeanPdf.Shell.App.Tcl, `LeanPdf.Shell.App.TclLemmas, `LeanPdf.Shell.App.View, `LeanPdf.Shell.App.Select, `LeanPdf.Shell.App.Links, `LeanPdf.Shell.App.Drop, `LeanPdf.Shell.App.Menu, `LeanPdf.Shell.App.Icons, `LeanPdf.Shell.App.Toolbar, `LeanPdf.Shell.App.Sidebar, `LeanPdf.Shell.App.Marks, `LeanPdf.Shell.App.Bubble, `LeanPdf.Shell.App.Save, `LeanPdf.Shell.App.Xfdf, `LeanPdf.Shell.App.Budget, `LeanPdf.Shell.Effect, `LeanPdf.Shell.Run, `LeanPdf.Shell.App.Note, `LeanPdf.Shell.Worker.ClientApp]

/-- `leanpdf-core` (task 8.4, Plan.md §6 Phase 8): the public library API `LeanPdf.Api` and
the verified core it imports, without the shell (inspector, viewer). A separate target so
that `lake build LeanPdfCore` builds exactly what a client needs; clients import
`LeanPdf.Api` (`SRC/DOC/api.md`). -/
@[default_target] lean_lib LeanPdfCore where
  srcDir := "SRC/LEAN/CODE"
  roots := #[`LeanPdf.Api]

/-- Example client of the library API: `lake exe extract [--render] FILE [PAGE]`
(`SRC/LEAN/EXAMPLES/Extract.lean`, `SRC/DOC/api.md`). -/
lean_exe extract where
  srcDir := "SRC/LEAN/EXAMPLES"
  root := `Extract

/-- Test suites: every module under `SRC/LEAN/TEST/Tests/` (TOML `globs = ["Tests.+"]`). Test data
is in `SRC/TEST/` (task 19.2b); the suites read it cwd-relative. -/
lean_lib Tests where
  srcDir := "SRC/LEAN/TEST"
  globs := #[.submodules `Tests]

/-- The inspector CLI. -/
lean_exe inspect where
  srcDir := "SRC/LEAN/APPS"
  root := `LeanPdfInspect

/-! ## C compiler of the `buildO` targets (task 20.2; ledger Decisions 2026-12-15 (20.1) (f))

Linux and macOS compile `SRC/NATIVE/c/*.c` with the system `cc` and `-fPIC`, unchanged. On
Windows there is no guaranteed `cc`: the targets use Lean's bundled clang (`getLeanCc`) with
the flags Lean itself compiles C with (`LeanInstall.ccFlags`: its sysroot, `-nostdinc` and
include directories; weak, since they hold machine paths), and no `-fPIC`, which means nothing
for PE/COFF. -/

/-- The compiler of the C targets: `cc`, or Lean's bundled clang on Windows. -/
def nativeCc : FetchM FilePath := do
  if Platform.isWindows then return ← getLeanCc
  let available ← try
    let out ← IO.Process.output { cmd := "cc", args := #["--version"] }
    pure (out.exitCode == 0)
  catch _ => pure false
  unless available do
    error "A C compiler (cc) is required. See Requirements in README.md."
  return "cc"

/-- Extra weak (untraced) flags of the C targets: Lean's own C flags on Windows (without
`-fPIC`), none elsewhere. -/
def nativeWeakArgs : FetchM (Array String) := do
  if Platform.isWindows then
    return (← getLeanInstall).ccFlags.filter (· != "-fPIC")
  else return #[]

/-- `-fPIC` off Windows, nothing on Windows. -/
def nativePic : Array String := if Platform.isWindows then #[] else #["-fPIC"]

/-- Hardening flags of our C (task 29.3): stack canaries, `_FORTIFY_SOURCE=2` (needs `-O1` or
more; `-U` first because some compilers predefine it) and format-string warnings. On Windows too
since 29.25: `SRC/TOOLS/harden-probe-windows.sh` showed in CI (d744e5f) that what Lean's clang/lld
links has `__stack_chk_fail` and the checked functions, and that both stop a program.
`SRC/NATIVE/macos/tests/cflags.sh` holds the same list. -/
def hardenFlags : Array String :=
  #["-fstack-protector-strong", "-U_FORTIFY_SOURCE", "-D_FORTIFY_SOURCE=2", "-Wformat",
    "-Wformat-security"]

/-- Extra trace of our C objects (task 29.3): Lean's trace plus `SRC/NATIVE/c/leanpdf_assert.h`,
which every `SRC/NATIVE/c/*.c` includes before `lean.h`; `buildO` traces only the source file. -/
def ourCTrace (pkg : Package) : JobM BuildTrace := do
  let header := pkg.dir / "SRC" / "NATIVE" / "c" / "leanpdf_assert.h"
  return (← getLeanTrace).mix (← computeTrace (TextFilePath.mk header))

/-! ## The programs of the lean-gtk viewer (option `gtk`, see above) -/

/-- Windows only: the import libraries of lean-gtk's Win32 shim (its lakefile's `moreLinkArgs`, which Lake does
not hand on to a package that uses it). Nothing elsewhere. -/
def windowsGtkLinkArgs : Array String :=
  if Platform.isWindows then #["-lgdi32", "-luser32", "-lshell32", "-lole32", "-ladvapi32"] else #[]

-- The indentation counts: `do` takes every following command at the same column.
meta if get_config? gtk == some "true" then do
  /-- `SRC/NATIVE/c/file_mode.c` (task 30.14b): copies the rights of a file and asks whether a path may be
  written. An object of the lean-gtk viewer's programs alone, like `tkShim` of `viewer`: an `extern_lib`
  would be linked into every executable. -/
  target fileMode pkg : FilePath := do
    let src ← inputTextFile <| pkg.dir / "SRC" / "NATIVE" / "c" / "file_mode.c"
    buildO (pkg.buildDir / "c" / "file_mode.o") src
      (#["-I", (← getLeanIncludeDir).toString] ++ (← nativeWeakArgs))
      (nativePic ++ #["-O2", "-Wall", "-Wextra"] ++ hardenFlags) (← nativeCc) (ourCTrace pkg)

  /-- `SRC/NATIVE/c/file_win.c` (task 30.17b): what `fileMode` is elsewhere, and more, for Windows. Like `workerSandbox`
  it needs the Windows headers, so the clang of MSYS2's CLANG64 compiles it (`winClang64`); without one, and on other
  systems, every function of it is an error. -/
  target fileWin pkg : FilePath := do
    let src ← inputTextFile <| pkg.dir / "SRC" / "NATIVE" / "c" / "file_win.c"
    let oFile := pkg.buildDir / "c" / "file_win.o"
    if let some env ← winClang64 then
      let weak := #["--target=x86_64-w64-windows-gnu", "-I", (← getLeanIncludeDir).toString]
      return ← buildO oFile src weak (#["-O2", "-Wall", "-Wextra", "-DLEANPDF_WIN_SDK"] ++ hardenFlags)
        (env / "bin" / "clang.exe") (ourCTrace pkg)
    buildO oFile src (#["-I", (← getLeanIncludeDir).toString] ++ (← nativeWeakArgs))
      (nativePic ++ #["-O2", "-Wall", "-Wextra"] ++ hardenFlags) (← nativeCc) (ourCTrace pkg)

  /-- The lean-gtk viewer (tasks 30.8, 30.9; `SRC/DOC/gtk-shell-design.md` §2.4): the display side of its
  interpreter and the program. The modules that import `LeanGtk` are named in
  `SRC/LEAN/TOOLS/axiom-audit.lean` (`gtkModules`): a new one is added there. -/
  lean_lib LeanPdfGtk where
    srcDir := "SRC/LEAN/CODE"
    roots := #[`LeanPdf.Shell.Run.Display, `LeanPdf.Shell.Gui.Main,
      `LeanPdf.Shell.Run.DisplayMac, `LeanPdf.Shell.Gui.HostMac,
      `LeanPdf.Shell.Run.DisplayWin, `LeanPdf.Shell.Gui.HostWin]

  /-- The published statements about the lean-gtk viewer (task 30.19; `SRC/DOC/gtk-shell-design.md` §2.4): a folder of
  its own, because `LeanPdfSpec` builds all of `SPECS_FOR_HUMANS` and must not reach lean-gtk. -/
  lean_lib LeanPdfGtkSpec where
    srcDir := "SRC/LEAN/SPECS"
    roots := #[`LeanPdfGtkSpec]
    globs := #[.one `LeanPdfGtkSpec, .submodules `GTK_SPECS_FOR_HUMANS]

  /-- Their proofs. -/
  lean_lib LeanPdfGtkProof where
    srcDir := "SRC/LEAN/PROOFS"
    globs := #[.andSubmodules `LeanPdfGtkProof]

  /-- The root module of the lean-gtk viewer for macOS (task 30.16a), without an executable: AppKit owns the
  process's `main`, so `SRC/NATIVE/macos/gtk/build.sh` links it (`macosGtkApp`). -/
  lean_lib LeanPdfGtkMac where
    srcDir := "SRC/LEAN/APPS"
    roots := #[`LeanPdfViewerGtkMac]

  /-- The root module of the lean-gtk viewer for Windows (task 30.17a); `windowsGtkApp` links it. -/
  lean_lib LeanPdfGtkWin where
    srcDir := "SRC/LEAN/APPS"
    roots := #[`LeanPdfViewerGtkWin]

  /-- The lean-gtk viewer's executable (task 30.9; Linux with X11). It needs `worker` beside it. On Windows it
  has no display: see `windowsGtkApp`. -/
  lean_exe «viewer-gtk» where
    srcDir := "SRC/LEAN/APPS"
    root := `LeanPdfViewerGtk
    moreLinkObjs := #[fileMode]

  /-- Test-only (task 30.8): the display operations through `Run.run` against a real X server
  (`SRC/LEAN/TEST/GuiTests/DisplayProbe.lean`). lean-gtk's C objects come with the import of any
  `LeanGtk` module. Never shipped. -/
  lean_exe «display-probe» where
    srcDir := "SRC/LEAN/TEST"
    root := `GuiTests.DisplayProbe
    moreLinkObjs := #[fileMode]

  /-- Test-only (task 30.9): the program of `viewer-gtk` under an interpreter that writes down when it
  read input and when it sent pixels (`SRC/LEAN/TEST/GuiTests/FrameTimes.lean`). Never shipped. -/
  lean_exe «viewer-gtk-times» where
    srcDir := "SRC/LEAN/TEST"
    root := `GuiTests.FrameTimes
    moreLinkObjs := #[fileMode]

  /-- Test-only (task 30.15): scripted sessions of the lean-gtk viewer without a display
  (`SRC/LEAN/CODE/LeanPdf/Shell/Gui/Test/`). It needs `worker` beside it. Never shipped. -/
  lean_exe «viewer-gtk-test» where
    srcDir := "SRC/LEAN/APPS"
    root := `LeanPdfViewerGtkTest
    moreLinkObjs := #[fileMode, fileWin]
    moreLinkArgs := windowsGtkLinkArgs

  /-- Test-only (task 30.10b): the pure checks of the lean-gtk viewer and the roots of the two programs
  above. Building it runs the checks. Every module under `SRC/LEAN/TEST/GuiTests/` belongs to it, so a
  new one needs no line here. -/
  lean_lib GuiTests where
    srcDir := "SRC/LEAN/TEST"
    globs := #[.submodules `GuiTests]

/-- The worker's confinement object `oFile` from `SRC/NATIVE/c/worker_sandbox.c`, with the extra
traced flags `defs`. Linux and macOS: the system `cc` with `-fPIC`, unchanged.

Windows (task 20.4; ledger Decisions 2026-12-15 (20.1) (a), (f)): the confinement (two-stage
worker, AppContainer + job object) needs the Windows SDK and C library headers, which Lean's
sysroot lacks, so the object is compiled with the MSYS2 CLANG64 environment's `clang.exe`
(`winClang64`, as `tkShim`; its MinGW-w64 headers and UCRT match Lean's toolchain) with
`-DLEANPDF_WIN_SDK` (traced, so a change of compiler rebuilds the object). Without a CLANG64
environment it falls back to Lean's clang and the file's stub arm: that worker refuses to serve
(exit 4), so a Windows `lake build` still needs only the Lean toolchain. Lean's clang/lld links
the object either way (`workerWinLinkArgs`). -/
def buildWorkerSandbox (pkg : Package) (oFile : FilePath) (defs : Array String) :
    FetchM (Job FilePath) := do
  let src ← inputTextFile <| pkg.dir / "SRC" / "NATIVE" / "c" / "worker_sandbox.c"
  if Platform.isWindows then
    if let some env ← winClang64 then
      let weak := #["--target=x86_64-w64-windows-gnu", "-I", (← getLeanIncludeDir).toString]
      return ← buildO oFile src weak (#["-O2", "-Wall", "-Wextra", "-DLEANPDF_WIN_SDK"] ++ hardenFlags ++ defs)
        (env / "bin" / "clang.exe") (ourCTrace pkg)
  buildO oFile src (#["-I", (← getLeanIncludeDir).toString] ++ (← nativeWeakArgs))
    (nativePic ++ #["-O2", "-Wall", "-Wextra"] ++ hardenFlags ++ defs) (← nativeCc) (ourCTrace pkg)

/-- `SRC/NATIVE/c/worker_sandbox.c` (task 12.2b): the worker's confinement (macOS seatbelt, Linux
seccomp, Windows AppContainer + job object). Plain C with Lean's include directory; no
pkg-config. Attached only to `worker` (like `tkShim` to `viewer`: an `extern_lib` would be
linked into every executable). -/
target workerSandbox pkg : FilePath := do
  buildWorkerSandbox pkg (pkg.buildDir / "c" / "worker_sandbox.o") #[]

/-- The same file compiled with `-DLEANPDF_WORKER_PROBE` (adds the TCP probe), for the
test-only `worker-probe` executable. -/
target workerSandboxProbe pkg : FilePath := do
  buildWorkerSandbox pkg (pkg.buildDir / "c" / "worker_sandbox_probe.o") #["-DLEANPDF_WORKER_PROBE"]

/-- Windows only (task 20.4): the import libraries of the confinement object, from Lean's
sysroot: `advapi32` (tokens, SIDs, privileges), `shell32` and `ole32` (the LocalAppData folder) and `userenv` (the AppContainer profile and SID; linked
rather than resolved at run time: `userenv.dll` is a System32 DLL, found without `PATH`).
`worker-probe` adds `ws2_32` (its TCP probes). Nothing elsewhere. -/
def workerWinLinkArgs (probe : Bool) : Array String :=
  if Platform.isWindows then
    #["-ladvapi32", "-luserenv", "-lshell32", "-lole32"] ++ (if probe then #["-lws2_32"] else #[])
  else #[]

/-- The document worker (tasks 12.2a, 12.2b): confines itself, then serves a document received
as bytes over stdin/stdout. -/
lean_exe worker where
  srcDir := "SRC/LEAN/APPS"
  root := `LeanPdfWorker
  moreLinkObjs := #[workerSandbox]
  moreLinkArgs := workerWinLinkArgs false

/-- Test-only (task 12.2b): the worker's startup and confinement followed by probes that must
fail (open a file, connect to 127.0.0.1, read the parent's environment, spawn a process).
Built by the default target `executables` so that the `worker-confinement` suite always finds
it after `lake build`;
`SRC/TOOLS/worker-confinement-test.sh` runs it verbosely. Never shipped: it is not the
`worker` the client starts. -/
lean_exe «worker-probe» where
  srcDir := "SRC/LEAN/APPS"
  root := `LeanPdfWorkerProbe
  moreLinkObjs := #[workerSandboxProbe]
  moreLinkArgs := workerWinLinkArgs true

/-- The default executables, built by a plain `lake build`: `extract`, `inspect`, `worker` and
`worker-probe`. They are not default targets themselves because probe-lean (VeriLib's
atomizer) imports every default target into one Lean environment, and each executable root
declares `main`; probe-lean skips a default target that is neither a library nor an executable,
so it analyses the libraries. -/
@[default_target] target executables pkg : Unit := do
  let names := #[`extract, `inspect, `worker, `«worker-probe»]
  let jobs ← names.mapM fun n => do
    let some exe := pkg.findLeanExe? n | error s!"executables: no lean_exe {n}"
    exe.fetch
  return Job.mixArray jobs

/-- Test-only (task 20.5): the portable fake worker of the `worker-stop` suite
(`SRC/LEAN/TEST/Tests/FakeWorker.lean`), which stands in for `worker` on every platform,
Windows included. Built through `tests`' `needs`, so `lake build tests` builds it; not a
default target, not in `executables`, never shipped. -/
lean_exe «worker-fake» where
  srcDir := "SRC/LEAN/TEST"
  root := `Tests.FakeWorker

/-- The test runner. Needs `worker-fake` (the `worker-stop` suite runs it). -/
lean_exe tests where
  srcDir := "SRC/LEAN/TEST"
  root := `Tests.Main
  needs := #[«worker-fake»]

/-- The fuzz driver. -/
lean_exe fuzz where
  srcDir := "SRC/LEAN/TEST"
  root := `Tests.Fuzz.Main

/-- Self-test of the assertions build (tasks 29.14, 29.14a): an out-of-range access with a forged
proof, which must abort under `-Kasserts=1` (`SRC/TOOLS/asserts.sh`). Not a default target, never shipped. -/
lean_exe «assert-rig» where
  srcDir := "SRC/LEAN/TEST"
  root := `Tests.AssertRig

/-! ## Native viewer (task 8.2a; not a default target) -/

/-- `SRC/NATIVE/c/tk_shim.c` compiled with the system C compiler, Lean's include directory and
`pkg-config --cflags tk` (asked when this target builds, so a Tk-less machine only fails
here). The flags are weak (not traced): they hold machine-specific include paths.

On Windows (task 20.6) the compiler is the MSYS2 CLANG64 environment's `clang.exe`
(`winClang64`, which says why not Lean's), with its own C library headers, an explicit
`--target=x86_64-w64-windows-gnu` (the triple of Lean's toolchain), Lean's include directory
and `tk.pc`'s flags; not Lean's `ccFlags` (their `-nostdinc` and sysroot would hide those
headers again). -/
target tkShim pkg : FilePath := do
  let src ← inputTextFile <| pkg.dir / "SRC" / "NATIVE" / "c" / "tk_shim.c"
  let oFile := pkg.buildDir / "c" / "tk_shim.o"
  let missing := "tk_shim: Tk 9.0 is required. Install pkg-config and Tcl/Tk development files. \
    Linux: SRC/TOOLS/build-tcltk.sh PREFIX and set PKG_CONFIG_PATH as printed. \
    macOS: brew install tcl-tk. Windows: build Tcl/Tk under MSYS2 CLANG64 and set \
    PKG_CONFIG_PATH as in windows-viewer in .github/workflows/windows.yml."
  let some name ← tkPackage | error missing
  let some cflags ← pkgConfig #["--cflags", name] | error missing
  let flags ← currentTkLinkArgs
  if flags.isEmpty then error missing
  if flags != tkLinkArgs then
    error "tk_shim: Tk link flags changed since Lake was configured. Run lake -R build viewer worker"
  if Platform.isWindows then
    let some env ← winClang64
      | error "tk_shim: no MSYS2 CLANG64 environment (set LEANPDF_CLANG64, e.g. C:/msys64/clang64)"
    let weak := #["--target=x86_64-w64-windows-gnu", "-I", (← getLeanIncludeDir).toString] ++
      cflags
    buildO oFile src weak (#["-O2", "-Wall", "-Wextra"] ++ hardenFlags)
      (env / "bin" / "clang.exe") (ourCTrace pkg)
  else
    let weak := #["-I", (← getLeanIncludeDir).toString] ++ (← nativeWeakArgs) ++ cflags
    buildO oFile src weak (nativePic ++ #["-O2", "-Wall", "-Wextra"] ++ hardenFlags)
      (← nativeCc) (ourCTrace pkg)

/-- Windows only: the icon and name of `viewer.exe` (`SRC/NATIVE/windows/viewer.rc`, with
`SRC/DOC/branding/leanpdf.ico`) as a COFF object, compiled by the MSYS2 CLANG64 environment's
`windres.exe` (llvm-windres, `winClang64`) and linked into the viewer by Lean's clang/lld. The
taskbar, Start menu and Explorer show an executable's icon resource; `wm iconphoto` only sets
the icon of the window. Both files are traced. -/
target viewerResources pkg : FilePath := do
  let rc := pkg.dir / "SRC" / "NATIVE" / "windows" / "viewer.rc"
  let icoDir := pkg.dir / "SRC" / "DOC" / "branding"
  let oFile := pkg.buildDir / "c" / "viewer_res.o"
  let some env ← winClang64
    | error "viewerResources: no MSYS2 CLANG64 environment (set LEANPDF_CLANG64, e.g. C:/msys64/clang64)"
  let src := (← inputTextFile rc).mix (← inputBinFile (icoDir / "leanpdf.ico"))
  buildFileAfterDep oFile src fun _ => do
    createParentDirs oFile
    proc { cmd := (env / "bin" / "windres.exe").toString
           args := #["--input", rc.toString, "--include-dir", icoDir.toString,
                     "--output-format", "coff", "--output", oFile.toString] }

/-- The native viewer (Tcl/Tk shell; `SRC/DOC/viewer.md`). Links the Tk shim and Tk itself, and
on Windows its icon (`viewerResources`). -/
lean_exe viewer where
  srcDir := "SRC/LEAN/APPS"
  root := `LeanPdfViewer
  moreLinkObjs := if Platform.isWindows then #[tkShim, viewerResources] else #[tkShim]
  moreLinkArgs := tkLinkArgs

/-- The development build of the viewer (task 29.9): the `viewer` that may also work without the
document worker, in its own process (`Fallback.InProcess.ops`; `LEANPDF_VIEWER_WORKER=0`, or no
worker executable). Not a default target and never shipped (`SRC/DOC/viewer.md`). -/
lean_exe «viewer-dev» where
  srcDir := "SRC/LEAN/APPS"
  root := `LeanPdfViewerDev
  moreLinkObjs := #[tkShim]
  moreLinkArgs := tkLinkArgs

/-- The viewer's test executable (task 17.4a): the `viewer` plus its smoke drivers and the
corpus driver's Tk `send` (`LeanPdf.Shell.App.Smoke.*`). Used by `SRC/TOOLS/viewer-smoke.sh` and
`SRC/TOOLS/viewer-corpus.sh`; never shipped (`SRC/DOC/viewer.md`). -/
lean_exe «viewer-test» where
  srcDir := "SRC/LEAN/APPS"
  root := `LeanPdfViewerTest
  moreLinkObjs := #[tkShim]
  moreLinkArgs := tkLinkArgs

/-! ## macOS AppKit spike (task 11.1; not a default target) -/

/-- The modules of the C API (`SRC/NATIVE/macos/README.md`): the first C ABI over the core
(`LeanPdf.Shell.Ffi`, task 11.1), the view/chrome logic (`LeanPdf.Shell.FfiView`, task 11.3a2),
the marks/save/XFDF exports (`LeanPdf.Shell.FfiMarks`, task 11.3a3) and the selection and
search exports (`LeanPdf.Shell.FfiSelect`, task 11.3a4). -/
def ffiModules : Array Lean.Name :=
  #[`LeanPdf.Shell.Ffi, `LeanPdf.Shell.FfiView, `LeanPdf.Shell.FfiMarks, `LeanPdf.Shell.FfiSelect]

/-- The C API's modules (`ffiModules`). Not a default
target: `lake build macosFfi` builds it. -/
lean_lib LeanPdfFfi where
  srcDir := "SRC/LEAN/CODE"
  roots := ffiModules

/-- `libleanpdfffi.a`: the object files of the `ffiModules` and of every module they import
(the closure Lake would link into an executable, without duplicates), for `SRC/NATIVE/macos/build.sh` to
link with Lean's runtime libraries. -/
target macosFfi pkg : FilePath := do
  let mut infos := #[]
  for n in ffiModules do
    let some mod ← findModule? n | error s!"module {n} not found"
    infos := infos.push (← mod.linkInfoNoExport.fetch)
  (Job.collectArray infos).bindM fun is => do
    let objs := is.foldl (fun acc i => i.objs.foldl
      (fun a o => if a.contains o then a else a.push o) acc) #[]
    buildStaticLib (pkg.staticLibDir / "libleanpdfffi.a") (objs.map pure)

/-! ## Platform viewer selection (task 11.4; not default targets)

`lake build macosApp` builds the native macOS shell (`SRC/NATIVE/macos/build/LeanPdf.app`, Swift/AppKit,
`SRC/DOC/macos-design.md` §3 decision 6) and fails with a clear message off macOS.
`lake build app` is the platform viewer: `macosApp` on macOS, the Tk `viewer` (plus the
`worker` it starts) elsewhere. The Tk `viewer` stays buildable on macOS by name
(`lake build viewer worker`). None of these is a default target: `lake build`,
`lake build tests fuzz` and `lake exe tests` compile neither Tk nor Swift. -/

/-- The native macOS app bundle `SRC/NATIVE/macos/build/LeanPdf.app`. Lake builds `macosFfi` and `worker`,
then runs `SRC/NATIVE/macos/build.sh` with `LEANPDF_MACOS_LAKE_DONE=1` (the script then skips its own
`lake build` step, so no `lake build` runs inside this one). `SRC/NATIVE/macos/build.sh` stays the single
source of the clang/swiftc flags; it also writes `SRC/NATIVE/macos/build/leanpdf-mac`,
`SRC/NATIVE/macos/build/leanpdf_core.o` and `SRC/NATIVE/macos/build/core_test`. Not traced: the script runs on every
`lake build macosApp`. Off macOS this target fails before building anything. -/
target macosApp pkg : FilePath := do
  unless Platform.isOSX do
    error "macosApp: the native shell (Swift/AppKit) builds on macOS only; \
      elsewhere use `lake build viewer worker` (Tcl/Tk) or `lake build app`"
  let ffi ← macosFfi.fetch
  let wrk ← worker.fetch
  (ffi.mix wrk).mapM fun _ => do
    let buildSh := pkg.dir / "SRC" / "NATIVE" / "macos" / "build.sh"
    proc { cmd := "bash", args := #[buildSh.toString], cwd := pkg.dir,
           env := #[("LEANPDF_MACOS_LAKE_DONE", some "1")] }
    return pkg.dir / "SRC" / "NATIVE" / "macos" / "build" / "LeanPdf.app"

/-! The lean-gtk viewer's bundle; the other targets of lean-gtk are declared above. The indentation counts. -/

meta if get_config? gtk == some "true" then do
  /-- `libleanpdfgtkmac.a`: what the viewer for macOS and its test program are linked with, but for the two
  programs' own modules and the AppKit shim (task 30.16a). Made like `macosFfi`: the object files of these
  modules and of all that they import, C included. It builds on every system. The linker takes of it only what
  is used: lean-gtk's sound, X11 and Wayland parts stay out. -/
  target macosGtkLib pkg : FilePath := do
    let mut infos := #[]
    for n in [`LeanPdf.Shell.Gui.HostMac, `LeanPdf.Shell.Run.DisplayMac, `LeanPdf.Shell.Views.Raster,
        `LeanGtk.Tree.BundledFonts] do
      let some mod ← findModule? n | error s!"module {n} not found"
      infos := infos.push (← mod.linkInfoNoExport.fetch)
    let mode ← fileMode.fetch
    ((Job.collectArray infos).zipWith (·, ·) mode).bindM fun (is, mode) => do
      let objs := (is.foldl (fun acc i => i.objs.foldl
        (fun a o => if a.contains o then a else a.push o) acc) #[]).push mode
      -- The list of the inputs, for `SRC/TOOLS/capability-scan.py`, as Lake writes one for an executable.
      createParentDirs (pkg.staticLibDir / "libleanpdfgtkmac.rsp")
      IO.FS.writeFile (pkg.staticLibDir / "libleanpdfgtkmac.rsp")
        (objs.foldl (fun t o => t ++ s!"\"{o}\"\n") "")
      buildStaticLib (pkg.staticLibDir / "libleanpdfgtkmac.a") (objs.map pure)

  /-- **The lean-gtk viewer for macOS** (task 30.16a): `SRC/NATIVE/macos/gtk/build/LeanPdfGtk.app`. Lake builds
  the library, the two programs' modules and the worker, then runs `SRC/NATIVE/macos/gtk/build.sh`, which
  compiles the AppKit shim and makes the bundle. As `macosApp`: not traced, and an error off macOS. -/
  target macosGtkApp pkg : FilePath := do
    unless Platform.isOSX do
      error "macosGtkApp: the AppKit shim builds on macOS only; elsewhere use `lake build viewer-gtk worker`, \
        and SRC/NATIVE/macos/gtk/fake.sh to try the program without AppKit"
    let some root ← findModule? `LeanPdfViewerGtkMac | error "module LeanPdfViewerGtkMac not found"
    let some smoke ← findModule? `GuiTests.MacSmoke | error "module GuiTests.MacSmoke not found"
    let lib ← macosGtkLib.fetch
    let rest := (← worker.fetch).mix ((← root.c.fetch).mix (← smoke.c.fetch))
    (lib.mix rest).mapM fun _ => do
      let buildSh := pkg.dir / "SRC" / "NATIVE" / "macos" / "gtk" / "build.sh"
      proc { cmd := "bash", args := #[buildSh.toString], cwd := pkg.dir,
             env := #[("LEANPDF_MACOS_LAKE_DONE", some "1")] }
      return pkg.dir / "SRC" / "NATIVE" / "macos" / "gtk" / "build" / "LeanPdfGtk.app"

  /-- `libleanpdfgtkwin.a`: `macosGtkLib` for Windows (task 30.17a), with `fileWin` for `fileMode`. It builds on every
  system. **Linking from an archive keeps the sound shim out**: the linker takes only what is used, while Lake
  hands every C object of lean-gtk to the linker of a `lean_exe`. -/
  target windowsGtkLib pkg : FilePath := do
    let mut infos := #[]
    for n in [`LeanPdf.Shell.Gui.HostWin, `LeanPdf.Shell.Run.DisplayWin, `LeanPdf.Shell.Views.Raster,
        `LeanGtk.Tree.BundledFonts] do
      let some mod ← findModule? n | error s!"module {n} not found"
      infos := infos.push (← mod.linkInfoNoExport.fetch)
    let own ← fileWin.fetch
    ((Job.collectArray infos).zipWith (·, ·) own).bindM fun (is, own) => do
      let objs := (is.foldl (fun acc i => i.objs.foldl
        (fun a o => if a.contains o then a else a.push o) acc) #[]).push own
      -- The list of the inputs, for `SRC/TOOLS/capability-scan.py`, as Lake writes one for an executable.
      createParentDirs (pkg.staticLibDir / "libleanpdfgtkwin.rsp")
      IO.FS.writeFile (pkg.staticLibDir / "libleanpdfgtkwin.rsp")
        (objs.foldl (fun t o => t ++ s!"\"{o.toString.replace "\\" "\\\\"}\"\n") "")
      buildStaticLib (pkg.staticLibDir / "libleanpdfgtkwin.a") (objs.map pure)

  /-- The icon and name of `viewer-gtk-win.exe`: `viewer.rc` as for `viewer.exe`, with the other file name.
  lean-gtk gives the window the icon with the number 1. -/
  target viewerGtkResources pkg : FilePath := do
    let rc := pkg.dir / "SRC" / "NATIVE" / "windows" / "viewer.rc"
    let icoDir := pkg.dir / "SRC" / "DOC" / "branding"
    let oFile := pkg.buildDir / "c" / "viewer_gtk_res.o"
    let some env ← winClang64
      | error "viewerGtkResources: no MSYS2 CLANG64 environment (set LEANPDF_CLANG64, e.g. C:/msys64/clang64)"
    let src := (← inputTextFile rc).mix (← inputBinFile (icoDir / "leanpdf.ico"))
    buildFileAfterDep oFile src fun _ => do
      createParentDirs oFile
      proc { cmd := (env / "bin" / "windres.exe").toString
             args := #["--input", rc.toString, "--include-dir", icoDir.toString, "--define", "LEANPDF_GTK",
                       "--output-format", "coff", "--output", oFile.toString] }

  /-- **The lean-gtk viewer for Windows** (task 30.17a): `viewer-gtk-win.exe`, with `worker.exe` beside it, and
  its test program `viewer-gtk-win-smoke.exe` (`GuiTests.WinSmoke`, never shipped). The flags are those that
  Lake gives a `lean_exe` on Windows. An error off Windows, and without a CLANG64 environment for lean-gtk
  too, because the window would refuse to open. -/
  target windowsGtkApp pkg : FilePath := do
    unless Platform.isWindows do
      error "windowsGtkApp: the Win32 shim builds on Windows only; elsewhere use `lake build viewer-gtk worker`, \
        and SRC/NATIVE/windows/gtk/fake.sh to try the program without Win32"
    let clang := FilePath.mk ((← IO.getEnv "LGTK_CLANG64").getD "C:/msys64/clang64") / "bin" / "clang.exe"
    unless ← clang.pathExists do
      error s!"windowsGtkApp: lean-gtk needs the MSYS2 CLANG64 environment, and there is no {clang}; \
        set LGTK_CLANG64 to the same folder as LEANPDF_CLANG64, and build lean-gtk's objects again"
    let some root ← findModule? `LeanPdfViewerGtkWin | error "module LeanPdfViewerGtkWin not found"
    let some smoke ← findModule? `GuiTests.WinSmoke | error "module GuiTests.WinSmoke not found"
    let lib ← windowsGtkLib.fetch
    let res ← viewerGtkResources.fetch
    let args := #["-Wl,--whole-archive", "-lleanmanifest", "-Wl,--no-whole-archive"] ++ windowsGtkLinkArgs
    let bin := pkg.buildDir / "bin"
    -- No console window opens with the viewer. The entry point stays that of a console program, whose `main` Lean writes.
    -- The test program keeps its console.
    let app ← buildLeanExe (bin / "viewer-gtk-win.exe") #[← root.oNoExport.fetch, lib, res] #[] #[]
      (args ++ #["-Wl,--subsystem,windows", "-Wl,-e,mainCRTStartup"])
    let test ← buildLeanExe (bin / "viewer-gtk-win-smoke.exe") #[← smoke.oNoExport.fetch, lib, res] #[] #[] args
    return (app.add test).add (← worker.fetch)

/-- The platform viewer: on macOS the native app (`macosApp`; its output is the bundle's path),
elsewhere the Tk `viewer` executable together with the `worker` it starts (output: the viewer's
path; `lake build viewer` alone does not build `worker`). -/
target app : FilePath := do
  if Platform.isOSX then
    macosApp.fetch
  else
    return (← viewer.fetch).add (← worker.fetch)
