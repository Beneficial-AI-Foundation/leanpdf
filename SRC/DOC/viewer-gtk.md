# The preview viewer on lean-gtk (`viewer-gtk`)

`viewer-gtk` is a second PDF viewer in this repository, for Linux, macOS and Windows. Its window is drawn by
[lean-gtk](https://github.com/Beneficial-AI-Foundation/lean-gtk), a GUI toolkit written in Lean 4, where the
existing viewers use Tcl/Tk ([viewer.md](viewer.md), Linux and Windows) or Swift and AppKit
([macos-design.md](macos-design.md)). The PDF core and the confined document worker are the same.

**It is a preview.** It is an additional program: the other two viewers stay as they are, keep being released, and are
the ones for work. It has not been in any release yet. Open points are listed [below](#known-open-points).

Status: 2026-12-28. The design is in [gtk-shell-design.md](gtk-shell-design.md).

## Getting it

No GitHub Release has the preview so far. From the next one on it is to be attached beside the other archives, for each
system whose preview build passed ([release.md](release.md#the-preview-bundles-lean-gtk)). Until then:

* build it (next section), or
* take the workflow artifact `LeanPDF-gtk-<target>-preview` of a pull request's run on GitHub. It is kept for 7 days.

| System | Archive | Start |
|---|---|---|
| Linux, x86_64 or aarch64 (pull requests: x86_64 only) | `LeanPDF-gtk-linux-<arch>.tar.gz` | `LeanPDF-gtk/leanpdf-gtk FILE.pdf` |
| macOS 15 or later, Apple silicon | `LeanPDF-gtk-macos-arm64.zip` | `LeanPdfGtk.app` |
| Windows 10 (version 1903) or later, x86_64 | `LeanPDF-gtk-windows-x86_64.zip` | `LeanPDF-gtk.exe` |

Each installs beside LeanPDF and does not become the program that opens PDFs. The Windows programs are not signed and the
macOS app is not notarized, so both systems warn at the first start. The README in each archive says what to do. VeriLib does not
build, certify or sign these bundles, and the inspector is not in them.

## Building and running

`lake build` does not build the viewer. It compiles only those Lean modules of lean-gtk that the specs and proofs need.

**Linux.** Needs a C compiler, and an X11 display to run: a desktop with Wayland shows it through XWayland. No Tcl/Tk.

```sh
lake build viewer-gtk worker
.lake/build/bin/viewer-gtk FILE.pdf
```

**macOS.** Needs macOS 15 or later and the Xcode command line tools.

```sh
lake build macosGtkApp        # -> SRC/NATIVE/macos/gtk/build/LeanPdfGtk.app, signed ad hoc
SRC/NATIVE/macos/gtk/build/LeanPdfGtk.app/Contents/MacOS/LeanPdfGtk FILE.pdf
```

**Windows.** Needs Python 3 and the CLANG64 environment of [MSYS2](https://www.msys2.org). `LEANPDF_CLANG64` and `LGTK_CLANG64` must
both name its folder, for example `C:/msys64/clang64`, before the first build.

```sh
lake build windowsGtkApp      # -> .lake/build/bin/viewer-gtk-win.exe and worker.exe
.lake/build/bin/viewer-gtk-win.exe FILE.pdf
```

The viewer opens documents only through the program `worker` (`worker.exe`) beside it, on macOS in the app's
`Contents/Helpers`. Without it the viewer ends with exit code 1.

`SRC/NATIVE/macos/gtk/fake.sh` and `SRC/NATIVE/windows/gtk/fake.sh` run the macOS and the Windows viewer on Linux, with a
stand-in for the system's window.

## Options and settings

`viewer-gtk [FILE.pdf]` takes at most one name, which may begin with a dash. `--help` or `-h` prints the usage text. Without a
name the window opens empty; on Linux it also opens its file chooser.

| Environment variable | Effect |
|---|---|
| `LEANPDF_VIEWER_GEOMETRY=WxH` | size of the window at the start, 200 to 10000 each. Default 1200x960; on macOS and Windows less if the screen is smaller |
| `LEANPDF_VIEWER_VIEW` | `single`, `continuous`, `facing` or `continuous-facing`: the layout for documents that do not ask for one |
| `LEANPDF_FONT_DIR` | folders with more substitute fonts for the pages, and with fonts for further scripts in the window's own text |
| `LEANPDF_SUBST_FONTS=0` | no substitute fonts for the pages |

Exit codes: 0 the window was closed, 1 the worker is missing, 2 wrong usage, 3 no display.

**The viewer stores no settings.** There is no settings file: zoom, layout, side bar, colours and pen are the defaults
again at the next start. What a document asks for when it opens (`/PageLayout`, `/OpenAction` and others) is followed as in the Tk viewer.
Light or dark bars follow the system; there is no switch for them.

## What differs from the existing viewers

[viewer-gtk-differences.md](viewer-gtk-differences.md) compares every feature with the Tk viewer and the macOS app, per system, and names the
test for each. In short, it lacks among other things:

* everywhere: a list of recent documents, cut and paste of marks, and shaping for scripts such as Arabic and Devanagari;
* Linux: input methods (Chinese, Japanese, Korean), screen readers, smooth trackpad scrolling, the desktop's own file dialog;
* macOS: the look of macOS, and shortcuts at the right edge of the menus (they are part of the titles);
* Windows: files on a network share without a drive letter, in the system's dialog and dropped on the window.

## Tests and guards

| What | Command | Where it runs |
|---|---|---|
| Pure checks, run by the compiler | `lake build GuiTests` | CI job `viewer-gtk` (Linux) |
| Scripted sessions of the real program without a window, some with the real worker and files | `lake build viewer-gtk-test worker`, then `.lake/build/bin/viewer-gtk-test` | CI on Linux, macOS, Windows |
| Cases that need a display (Xvfb, `xdotool`) | `lake build viewer-gtk viewer-gtk-times worker inspect`, then `SRC/TOOLS/gui-smoke.sh` | CI on Linux |
| The corpus, page by page, and sessions on papers | `lake build viewer-gtk-test worker inspect`, then `SRC/TOOLS/gui-corpus.sh` | CI on Linux, on a part of the corpus, reported only |
| Real windows on macOS | `SRC/NATIVE/macos/gtk/native.sh` | CI job `macos-gtk` |
| Real windows on Windows | `SRC/NATIVE/windows/gtk/window.py` | CI job `windows-gtk` |
| The bundles | `build-gtk.sh` and, on Linux and macOS, `try-gtk.sh` in `SRC/TOOLS/packaging/<system>/` | CI and `release.yml` |

Three guards look at the program itself. `SRC/TOOLS/check-hygiene.sh` checks the proofs and their axioms, applies the core's rules to the
part of the viewer without effects, and runs `SRC/LEAN/TOOLS/capscan.lean` over the viewer for each of the three systems: no Lean code outside the
interpreter performs raw input or output. `SRC/TOOLS/capability-scan.py` looks at the linked programs: no camera, microphone or network
interface used by our code, except the local socket to the display on Linux. Neither the core nor the other programs import lean-gtk.

The reach scan, also part of `check-hygiene.sh`, shows for each of the three systems that no PDF code runs on a
document in the window's process ([safety.md](safety.md#24-the-confined-document-worker-tasks-122a-122b-2972913)).

## What is proved

Six of the primary specs in [specs.csv](../../specs.csv) are about this viewer. They hold for the program's model, the Lean
program that the interpreter runs, not for the window system or the person at the keyboard. Each statement's own text says what is trusted and what is not covered.

| Statement | In one sentence | Systems |
|---|---|---|
| `display_ops_local` | Every window operation that the monitor allows is on a short list without Tcl, and a connection to a display is used only if this run opened it by a display number. | all; connections are Linux only |
| `viewer_effects_monitored` | Everything the running viewer asks of the outside is on two fixed lists and was allowed by the monitor, and the toolkit passes on only commands of the viewer. | all; that lean-gtk's loop on Linux hands over exactly these is not proved |
| `privileged_after_gesture` | The clipboard is written, and a system file panel opened, only a short time after a key press or click, and an address goes to the browser only after a yes to the question about it. | Linux: clipboard, with a condition on lean-gtk's record of events. macOS, Windows: as far as "that record has noted the gesture" |
| `chooser_grant_is_selection` | The viewer reports "the user chose this file" only for the file that its chooser shows when the user confirms, and "write over it" only after a yes. | all; what a system panel answers is trusted, and that the user dropped a file is not proved |
| `panel_scene_eq_log` | The panel "Files touched" shows the log it was given, one row for each entry. | all; that this is the monitor's log is trusted |
| `viewer_file_requests_allowed` | If the answers it gets are honest, the monitor refuses none of the viewer's requests to read, write, compare or look up a file. | all; other requests are only tested |

The proofs of the last five are in `SRC/LEAN/PROOFS/LeanPdfGtkProof/ForHumans/` and use theorems of lean-gtk. The general statements
about files, such as `fs_ops_user_justified`, hold for this viewer too. "The user chose this file" is there, for the chooser in its own
window, the viewer's own report ([safety.md](safety.md#26-capability-guarantees-camera-microphone-network-files-phase-17)).

## What is trusted

* The interpreter, which performs the allowed operations: `SRC/LEAN/CODE/LeanPdf/Shell/Run.lean` and the modules in `Shell/Run/`.
* The C under the window: lean-gtk's, and one small file of ours (`file_mode.c`, on Windows `file_win.c`).
* The systems' libraries: the display server on Linux, AppKit, Win32.
* lean-gtk's Lean code, as far as its own theorems do not cover it, and Lean's compiler and runtime.

[safety.md](safety.md#4-residual-trust-what-a-honest-attacker-model-still-includes) gives the sizes, beside those of the other
viewers. The process that draws the window is **not in a sandbox**; only the document worker is.

## Known open points

* **Speed.** The limits for drawing a frame were met in the last measurement on Linux, except at 800 % on a high-resolution screen when a selection or
  highlights cover most of the window: about 20 pictures a second there. On Windows they were met on the faster of GitHub's machines and missed on the slower, at 1920 × 1061 and an ordinary scale. On macOS pages came within their limit; frames in a nearly full-size window were within theirs in 9 of 20 sessions on GitHub's shared machines, and in all sessions on a real Mac (M5 Max; 7.3 ms at scale 1, 18.5 or less at scale 2). No real Windows PC has been measured. A
  zoom step with Ctrl held takes longer than in the Tk viewer on an ordinary display (about 42 instead of 19 ms). Figures: [viewer-baseline.md](viewer-baseline.md#the-new-viewer-beside-the-existing-ones-3021).
* **macOS.** A choice in the menu bar can be lost while pictures arrive
  ([lean-gtk #54](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/54)). Input methods were never tried. Full screen,
  dropped files and the trackpad were run only against a stand-in; [mac-checks.md](mac-checks.md) lists what needs a person at a Mac.
* **Windows.** It ran on GitHub's Windows runner, not on a PC. [windows-verification.md](windows-verification.md) has the list for a person with one.
  Once, in CI, a document opened without the place it asks for, or did not open; the cause is not known.
* **No screen reader** has been tried on any system.
* **Linux** has no native Wayland window.

What we need from lean-gtk is in [lean-gtk-requirements.md](lean-gtk-requirements.md).

## Moving lean-gtk's pin

The commit of lean-gtk stands in three files that change together:

1. `lakefile.lean`, the `require` line. Keep `libraryOnly` at `"true"`.
2. `lake-manifest.json`, with the same commit in `rev` and `inputRev` and nothing else changed.
3. `veriapps-build.toml`: version, file name and SHA-256 of the source archive, and the `tar` line that unpacks it.

Then:

1. Read [lean-gtk-requirements.md](lean-gtk-requirements.md#when-the-pin-moves) again against the new commit and run the acceptance tests it
   names. The records `Ops` that we fill may have new fields.
2. Build the specs and proofs. If a theorem of lean-gtk changed, read our statements again. A primary spec changes only with the
   maintainers' yes.
3. Run `SRC/TOOLS/check-hygiene.sh`: it compares our declarations of lean-gtk's C functions with its own.
4. Run the tests above and measure the frames again.
