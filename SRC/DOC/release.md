# Releasing LeanPDF through VeriLib

**VeriLib** builds, checks and signs LeanPDF's Linux x86_64 and macOS releases. A tag
`v*` starts the workflow `.github/workflows/verilib-release.yml`, whose one job asks VeriLib to
release the tagged commit. VeriLib then:

1. re-clones exactly that commit and atomizes the Lean code (Lake, at the repository root);
2. certifies it: the proof check runs in VeriLib's probe container and is anchored on chain;
3. builds the archive from [`veriapps-build.toml`](../../veriapps-build.toml) twice, offline,
   with inputs it pinned itself, and refuses if the two archives differ;
4. signs `SHA256SUMS` and publishes the files under stable links.

Once published, the VeriApps listing will link to the files hosted by VeriLib. The recipe covers
Linux x86_64 and [Windows x86_64](#the-windows-archive) (the Tk viewer) and
[macOS on Apple silicon](#the-macos-archive) (the native app). No release has included the macOS app yet.

**Linux on arm64 (aarch64), including Linux VMs on Apple silicon.** Until a `linux-aarch64`
archive ships, such a machine can only run the x86_64 archive under Rosetta. There the
inspector is fully functional, but the viewer opens no document: Rosetta refuses the
document worker's seccomp filter, and the worker refuses to run without its sandbox (exit 4)
rather than read documents unconfined — the safe choice. Current viewers say why ("the
document worker stopped: it could not confine itself (exit 4)"). The GitHub workflow
`.github/workflows/release.yml` builds `LeanPDF-linux-aarch64.tar.gz` natively on GitHub's
arm64 runner (`ubuntu-24.04-arm`) with this recipe and its checks (see
[the arm64 archive](#the-arm64-archive-github-actions)); unlike the x86_64 archive it is not
built twice or signed by VeriLib.

## What a release contains

`LeanPDF-linux-x86_64.tar.gz`, with one top-level folder `LeanPDF/`:

| Path | What |
|---|---|
| `leanpdf` | launcher ([`SRC/TOOLS/packaging/linux/leanpdf`](../TOOLS/packaging/linux/leanpdf)): sets the bundled Tcl/Tk paths, runs `bin/viewer` |
| `leanpdf.desktop`, `leanpdf.png` | PDF viewer menu entry and the [512 × 512 application icon](branding/icon-512.png) |
| `install-desktop.sh` | Optional per-user installer. Registers the extracted launcher's absolute path and copies the icon into the hicolor theme. Run again after moving the folder. |
| `bin/viewer`, `bin/worker`, `bin/inspect` | the viewer, the confined document worker (found next to the viewer), the inspector |
| `lib/` | Tcl/Tk 9.0.4, built from source in the recipe (shared libraries and script libraries) |
| `README.txt`, `LICENSE`, `LICENSE-jbig2.txt`, `LICENSE-tcl.txt`, `LICENSE-tk.txt` | [`SRC/TOOLS/packaging/linux/README.txt`](../TOOLS/packaging/linux/README.txt) and the licenses |
| `LICENSE-libtommath.txt`, `LICENSE-nanosvg.txt`, `LICENSE-tkimggif.txt`, `LICENSE-tclunixfcmd.txt`, `LICENSE-public-suffix-list.txt`, `licences/` | parts of Tcl and Tk, and what is linked into the programs ([The present bundles](#the-present-bundles)) |

Fonts are not bundled (the URW base-35 fonts are AGPL-3.0 with a font exception; see
`SRC/LEAN/CODE/LeanPdf/Shell/Fonts.lean`): users install `fonts-urw-base35` or `fonts-texgyre` for PDFs
that use the standard 14 fonts without embedding them.

## Installation text for the VeriApps store

**Downloads**

Choose the build for your operating system and CPU.

* Linux archives contain `LeanPDF/leanpdf` for opening PDFs and
  `LeanPDF/bin/inspect` for the command-line inspector.
* The VeriApps Debian package puts `leanpdf` on your path. Run the inspector
  with `/opt/LeanPDF/bin/inspect FILE.pdf`.
* The Windows viewer ZIP includes `LeanPDF/bin/inspect.exe`.
* The macOS app contains only the viewer. Download the standalone macOS arm64
  inspector separately.
* In inspector-only downloads, open the extracted `LeanPDF-inspect-<version>-<target>`
  folder and run `inspect` (on Windows, `inspect.exe`).

**The preview with the lean-gtk window** (`LeanPDF-gtk-…`; from the next release on)

A second viewer beside LeanPDF, with the same core and worker and another window. LeanPDF is the one
for work. Both can be installed, and no preview opens PDF files by itself. What differs is in
[viewer-gtk-differences.md](viewer-gtk-differences.md).

* Linux: extract `LeanPDF-gtk-linux-<arch>.tar.gz` and run `LeanPDF-gtk/leanpdf-gtk FILE.pdf`. It needs glibc in the
  version that its README names, and X11 or XWayland; no library has to be installed. `./install-desktop.sh` adds
  "LeanPDF Preview (lean-gtk)" to the application menu; the README names the two files to delete to remove it.
* Windows 10 (version 1903) or later: extract `LeanPDF-gtk-windows-x86_64.zip` and open `LeanPDF-gtk.exe`. It is not
  signed: SmartScreen may show "Windows protected your PC", where "More info" and "Run anyway" start it.
* macOS 15 or later on Apple silicon: extract `LeanPDF-gtk-macos-arm64.zip` and open `LeanPdfGtk.app`. It is not
  notarized: macOS refuses the first start, and System Settings > Privacy & Security has "Open Anyway".

**Build from source on Linux**

Install [elan](https://github.com/leanprover/elan)
and a C compiler (`build-essential` on Debian or Ubuntu, `gcc` and `make` on Arch).
Install the [build dependencies](../../README.md#linux-source-build), then build
Tcl/Tk 9.0 before running Lake. From the repository root, run

```sh
SRC/TOOLS/build-tcltk.sh "$HOME/.local/leanpdf-tk"
export PKG_CONFIG_PATH="$HOME/.local/leanpdf-tk/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
lake build
lake build tests fuzz && lake exe tests
lake build viewer worker
.lake/build/bin/viewer FILE.pdf
.lake/build/bin/inspect FILE.pdf
```

Replace `FILE.pdf` with your PDF's path. If you already ran Lake before installing
Tk, run `lake -R build viewer worker` to refresh the configuration.

## The recipe

All three platforms use the same three source archives of Lake packages. Each `<rev>` is the
corresponding package's commit in [`lake-manifest.json`](../../lake-manifest.json).
The shared `[[source]]` entries in [`veriapps-build.toml`](../../veriapps-build.toml)
give the filenames and SHA-256 digests.

| Lake package | Repository | GitHub source archive saved as |
|---|---|---|
| `jpeg2000` | [jpeg2000-lean](https://github.com/Beneficial-AI-Foundation/jpeg2000-lean) | `jpeg2000-lean-<rev>.tar.gz` |
| `jbig2` | [lean-jbig2](https://github.com/Beneficial-AI-Foundation/lean-jbig2) | `lean-jbig2-<rev>.tar.gz` |
| `lean-gtk` | [lean-gtk](https://github.com/Beneficial-AI-Foundation/lean-gtk) | `lean-gtk-<rev>.tar.gz` |

The first two are linked into the programs. lean-gtk is there for the specs and proofs about the additional viewer: `lake build`
compiles its Lean modules that they import (no C), and nothing of it is in these bundles. Its name in Lake's manifest and in the
overrides has guillemets, `«lean-gtk»`.

Before invoking Lake, each release script writes three path entries in
`.lake/package-overrides.json`. These take precedence over the manifest's Git
entries, so Lake uses the unpacked sources offline. The scripts copy the JBIG2
package's MIT licence from `LICENSE` to `LICENSE-jbig2.txt`, and write the folder
`licences/` ([The present bundles](#the-present-bundles)).

On Linux the recipe also builds Tcl and Tk 9.0.4 from pinned sources. It runs
[`build-release.sh`](../TOOLS/packaging/linux/build-release.sh) in four steps.

1. The script uses the sources unpacked from `/deps/jpeg2000/`, `/deps/jbig2/` and `/deps/lean-gtk/` into
   `/build/jpeg2000/`, `/build/jbig2/` and `/build/lean-gtk/` respectively.
2. It builds the default targets, `viewer` and `tests` with Lake, with `PKG_CONFIG_PATH`
   pointing at the bundled Tk.
3. It runs every suite with `lake exe tests` and checks proof hygiene with
   [`SRC/TOOLS/check-hygiene.sh`](../TOOLS/check-hygiene.sh). A failure stops the release.
   The [guards](safety.md#22-prove-the-rest) reject `sorry`, `partial` and `unsafe`
   in verified code, audit theorem dependencies against the three standard axioms
   and check the code that strict modules reach in both decoder packages.
4. It stages `LeanPDF/` and packs it deterministically from `SOURCE_DATE_EPOCH` (sorted names,
   owner 0, fixed mtime and modes, `gzip -n`).

VeriLib runs the steps in a Debian 12 builder (pinned by digest) with the listed packages from
its frozen snapshot, in `/src` (the commit), as the unprivileged user `builder`, with
`TZ=UTC`, `LC_ALL=C.UTF-8`, the Lean toolchain read-only at `/opt/lean` and each `[[source]]`
in `/deps/<name>/`. Nothing else is downloaded; the recipe holds no URLs.

## The macOS archive

`LeanPDF-macos-arm64.zip` contains only `LeanPdf.app`, the native app built from
`SRC/NATIVE/macos/`. Its document worker lives in `Contents/Helpers/worker`. The licences are
in `Contents/Resources/`: `LICENSE` (LeanPDF), `LICENSE-jbig2.txt` (JBIG2) and the folder `licences/`.
It needs macOS 15 or later on Apple silicon. The Tk viewer and the inspector are not in it.

macOS has no container, so VeriLib runs `[platform.macos-arm64]` of the recipe on a Mac with the
Xcode command line tools and elan's Lean, twice, and compares the two archives.
[`SRC/TOOLS/packaging/macos/build-release.sh`](../TOOLS/packaging/macos/build-release.sh):

1. unpacks the three archives of Lake packages from `/deps` into `.lake/jpeg2000`, `.lake/jbig2` and `.lake/lean-gtk`,
   then writes the Lake overrides,
2. builds the default targets, the tests and the app (`SRC/NATIVE/macos/build.sh`);
3. runs `lake exe tests`, `SRC/TOOLS/check-hygiene.sh`, the C API suites
   (`SRC/NATIVE/macos/tests/run_all.sh`) and the capability scan of the bundle;
4. adds the licences, signs the bundle ad hoc with the hardened runtime on (Apple requires it for
   notarization), and checks that both executables target macOS 15.0 and link only libraries that
   macOS ships;
5. starts the packed worker as the app does, and runs the confinement probes under the hardened
   runtime;
6. packs the bundle with [`pack_zip.py`](../TOOLS/packaging/pack_zip.py) (sorted names, fixed times
   and modes).

VeriLib then signs the bundle (`org.baif.leanpdf`) with the Developer ID and has Apple notarize it,
so the signed download differs from the reproducible archive by its signatures. The app needs no
entitlements: the worker confines itself with `sandbox_init`, which the hardened runtime allows.

## The Windows archive

`LeanPDF-windows-x86_64.zip` (one folder `LeanPDF/`, the layout of ledger Decisions 2026-12-15 (20.1)
(d)) holds the Tk viewer, the document worker and the inspector in `bin/` with the Tcl/Tk DLLs next to
them, the Tcl/Tk scripts in `lib/`, [`README.txt`](../TOOLS/packaging/windows/README.txt) and the
licences: `LICENSE`, `LICENSE-jbig2.txt`, `LICENSE-tcl.txt`, `LICENSE-tk.txt`, those of parts of Tcl and Tk
(`LICENSE-libtommath.txt`, `LICENSE-zlib.txt`, `LICENSE-nanosvg.txt`, `LICENSE-tkimggif.txt`,
`LICENSE-public-suffix-list.txt`) and the folder `licences/`.
The programs carry no Windows code signature.

The build runs every suite and skips none, the worker's confinement included, and writes no archive if
one fails. A viewer without its confined worker cannot be shipped by mistake.

Windows has no container, so VeriLib runs `[platform.windows-x86_64]` of the recipe on a Windows
machine that has only what Windows ships, twice, and compares the two archives.
[`build-release.ps1`](../TOOLS/packaging/windows/build-release.ps1) checks every input against the
SHA-256 in the recipe and unpacks Lean, Python and MSYS2 into a fixed work folder (Tcl records its
install prefix in `tcl90.dll`). [`build-release.sh`](../TOOLS/packaging/windows/build-release.sh) then:

1. installs the pinned CLANG64 packages from their files, with no download;
2. builds Tcl/Tk 9.0.4, with zlib and libtommath compiled from Tcl's own sources instead of the prebuilt
   DLLs in its archive;
3. unpacks the decoders and lean-gtk from the work folder's `in/` directory, writes the Lake overrides
   and builds the default targets, the viewer and the tests,
4. runs `lake exe tests` and `SRC/TOOLS/worker-confinement-test.sh`, starts the viewer from the staged
   layout and requires that it renders a page through its confined worker, and checks that every
   imported DLL is packed or part of Windows;
5. packs with [`pack_zip.py`](../TOOLS/packaging/pack_zip.py) (sorted names, fixed times and modes).

Two limits of a build machine without a desktop session (a service, SSH). The worker's AppContainer
cannot open that session's window station, so the tests run on one made for them
([`desktop.c`](../TOOLS/packaging/windows/desktop.c)). And no window there can have the keyboard
focus, so the scripted keys of `SRC/TOOLS/viewer-smoke-windows.sh` run only where there is a desktop; the
build log says when they did not. `SRC/TOOLS/check-hygiene.sh` is not part of the Windows build: the
Linux and macOS builds run it on the same Lean sources.

VeriLib must pin two inputs first: `lean-4.36.0-windows.zip` and the MSYS2 package
`mingw-w64-clang-x86_64-pkgconf`.

The job `windows-bundle` of `release.yml` (below) packs a file of the same name on GitHub. It keeps the
prebuilt zlib and libtommath DLLs of Tcl's archive, so the two files are not byte-identical.

## The arm64 archive (GitHub Actions)

VeriLib has no arm64 builder, so the job `linux-bundle` of `.github/workflows/release.yml`
builds `LeanPDF-linux-aarch64.tar.gz` on GitHub's native arm64 runner (`ubuntu-24.04-arm`,
Ubuntu 24.04) from the same recipe:

1. it fetches the recipe's `[[source]]` archives (jpeg2000-lean, lean-jbig2 and lean-gtk from GitHub, Tcl/Tk 9.0.4
   from SourceForge) into a fresh directory and stops unless each matches the SHA-256 in
   `veriapps-build.toml`;
2. it builds Tcl and Tk with the recipe's configure lines and runs
   `SRC/TOOLS/packaging/linux/build-release.sh`: the same build, the same `lake exe tests` (every
   suite; `worker` and `worker-confinement` run the seccomp-confined worker on the arm64
   runner) and `SRC/TOOLS/check-hygiene.sh`, the same staging and deterministic packing;
3. it runs `SRC/TOOLS/worker-confinement-test.sh --no-build` on the built worker (every probe
   printed), lists the archive and checks that `viewer`, `worker` and `inspect` are aarch64
   executables.

Differences from the x86_64 archive: the packages come from Ubuntu 24.04, not VeriLib's
Debian 12 snapshot; the build runs once, so its reproducibility is not checked; it is not
certified or signed by VeriLib, only accompanied by a `.sha256` file on the GitHub Release.
The same workflow also attaches the inspector with `LICENSE`, `LICENSE-jbig2.txt` and `licences/`
(`LeanPDF-inspect-<version>-<target>.tar.gz`)
for each target (`linux-x86_64`, `linux-aarch64`, `macos-arm64` on `macos-15` and
`windows-x86_64`; there is no Intel macOS inspector — task 18.12). The job `windows-bundle`
builds `LeanPDF-windows-x86_64.zip` (viewer, confined worker, inspector, bundled Tcl/Tk 9.0.4;
not signed) on GitHub's Windows runner, after every test suite, the confinement probes and a
viewer smoke through the confined worker pass (task 20.7). Publishing waits for all of these builds, so a stalled
runner stops the whole release. It does not wait for the [preview bundles](#the-preview-bundles-lean-gtk). Only a tag push publishes a GitHub Release; a run
started by hand on a branch builds and checks everything and keeps the archives as workflow
artifacts.

## The preview bundles (lean-gtk)

Three more archives, with the viewer of Phase 30. They are built beside the archives above, by scripts of their own, and
change none of them. VeriLib does not build, certify or sign them, and they are not in `veriapps-build.toml`.

| Archive | Script | In the folder `LeanPDF-gtk/` |
|---|---|---|
| `LeanPDF-gtk-linux-<arch>.tar.gz` | [`linux/build-gtk.sh`](../TOOLS/packaging/linux/build-gtk.sh) | `leanpdf-gtk` (launcher), `bin/viewer-gtk`, `bin/worker`, menu entry, icon, `install-desktop.sh` |
| `LeanPDF-gtk-windows-x86_64.zip` | [`windows/build-gtk.sh`](../TOOLS/packaging/windows/build-gtk.sh) | `LeanPDF-gtk.exe`, `worker.exe`; no DLL, because both import only what Windows has |
| `LeanPDF-gtk-macos-arm64.zip` | [`macos/build-gtk.sh`](../TOOLS/packaging/macos/build-gtk.sh) | `LeanPdfGtk.app` as `SRC/NATIVE/macos/gtk/build.sh` signs it (ad hoc), identifier `org.baif.leanpdf.gtk` |

Each also has `README.txt`, `LICENSE` and `licences/`, where `SOURCES.txt` names the file that each licence is a copy of
([Licences of what is linked](#licences-of-what-is-linked)).

```bash
SOURCE_DATE_EPOCH=$(git log -1 --format=%ct) SRC/TOOLS/packaging/linux/build-gtk.sh OUT_DIR
```

Each script builds (what they share is in [`gtk-common.sh`](../TOOLS/packaging/gtk-common.sh)), runs the
confinement test of the worker, packs, and checks the finished archive with
[`gtk_bundle.py`](../TOOLS/packaging/gtk_bundle.py) `check`: exactly the expected files with safe rights and no links;
no file, library or name of Tcl or Tk; only libraries that the system brings, and no search path for others. `gtk_bundle.py
self-test` shows that planted faults are found. `check A --same B` compares two builds. The scripts do not run the test
suites: the jobs `viewer-gtk`, `macos-gtk` and `windows-gtk` do. They delete nothing, and stop if the archive exists.
[`linux/try-gtk.sh`](../TOOLS/packaging/linux/try-gtk.sh) unpacks the Linux archive and uses it on a display of its own;
[`macos/try-gtk.sh`](../TOOLS/packaging/macos/try-gtk.sh) does so with the macOS one, and with `LeanPdf.app` as its third
argument it lets both apps show the same file from one folder. For Windows, `SRC/NATIVE/windows/gtk/window.py` takes the
unpacked `LeanPDF-gtk.exe`.

**On GitHub** (task 30.23) two places build them.

* `release.yml`, on a tag or by hand on a branch: `gtk-linux` (x86_64 and aarch64), `gtk-macos` and `gtk-windows`. Each builds
  from nothing, uses the unpacked bundle, and only then uploads it, with its `.sha256`, as the workflow artifact
  `LeanPDF-gtk-<target>-preview`. The Linux job also packs twice and compares.
* `ci.yml` (`viewer-gtk`, `macos-gtk`) and `windows.yml` (`windows-gtk`), on every push to a pull request: the same archives,
  packed with `--no-build` from what the job has built, and kept for 7 days under the same artifact names. Linux is x86_64
  only here. `macos-gtk` also tries both macOS apps side by side. In a pull request the README names GitHub's merge
  commit, not the branch's.

On a tag the job `release` publishes the archives of the sections above as before. It does not wait for the preview jobs, and
none of its file patterns matches `LeanPDF-gtk-…`. Then `release-preview` adds the preview bundles that passed, and a paragraph
"Preview: a second viewer" at the end of the release text. If a preview job fails, the release stands, that bundle is
missing, and the run is red. After a repair, "Re-run failed jobs" adds it.

Two runs in one checkout gave the same Linux archive
(2026-12-27, the second one without compiling again); a build from nothing on two machines was not compared.

## Licences of what is linked

Tasks 30.52 and 30.53. The texts are chosen in `LICENCES` of [`gtk_bundle.py`](../TOOLS/packaging/gtk_bundle.py). Those that neither
Lean's release nor our packages bring are in [`packaging/licences/`](../TOOLS/packaging/licences/), unchanged copies of
upstream files or of whole lines of them. `ORIGINS.json` there has the URL, version and SHA-256 of each, and
`gtk_bundle.py` refuses a text that is missing, changed or not listed.

### What the programs contain

How it was found out, on 2026-12-27 for Lean 4.36.0:

* **Linux aarch64**: `viewer-gtk`, `worker` and `inspect` were linked again with `-Wl,-Map` (the same bytes came out), and
  the map says which members of which library are in them. `viewer` was compared by its symbols.
* **Linux x86_64**: only the versions, from the strings in the libraries of Lean's release.
* **Windows and macOS**: the versions from the libraries of Lean's releases. What is taken from them was read from the map
  of a **trial link on Linux**: the Lean modules of `worker` compiled for that system and linked with that release's
  libraries, without our C files. The programs that CI builds were not examined.

| Part | Version | Licence | In which programs | Text |
|---|---|---|---|---|
| Lean's library and runtime | 4.36.0 | Apache 2.0 | all | `lean.txt` |
| GMP | 6.3.0 | LGPL v3 or later, or GPL v2 or later | all, static (171 members in each of the three Linux programs with a map) | `lean-third-party.txt` (LGPL v3), `gmp.txt`, `gpl-3.txt` |
| mimalloc | 3.4.5 (`include/lean/mimalloc.h`; tag in Lean's `CMakeLists.txt`) | MIT | all | `mimalloc.txt` |
| libuv | 1.48.0 on Linux, 1.52.1 on macOS and Windows | MIT; `inet.c` ISC, `tree.h` BSD | all | `libuv*.txt` |
| CaDiCaL | 2.1.2 | MIT | all: Lean's runtime refers to it (`cadical.cpp`), 76 members | `lean-third-party.txt` |
| LLVM's libc++, libc++abi, libunwind | 23.1.1 by Lean's build scripts; the Windows files name clang 22.1.7 | Apache 2.0 with LLVM's exception | Linux and Windows, static; macOS uses the system's | `lean-third-party.txt` |
| LLVM's compiler-rt | as above | the same | Linux (17 members), Windows (1); none in the macOS trial | `lean-third-party.txt` |
| glibc's start code (`Scrt1.o`, `crti.o`, `crtn.o`, `libc_nonshared.a`) | not determined | LGPL v2.1 | Linux; the C library itself is the system's | `lean-third-party.txt` |
| MinGW-w64 runtime (`crt2.o`, `libmingw32`, `libmingwex`, parts of the UCRT library) | a state after v14.0.0, see below | several free ones, in one file | Windows | `mingw-w64-runtime.txt` |
| winpthreads | | | none: no member in the trial link | |
| OpenSSL | 3.6.x | | none: on the link line, but no member and no symbol | |
| JPEG 2000 and JBIG2 decoders | `lake-manifest.json` | MIT | all | `jpeg2000.txt`, `jbig2.txt` |
| lean-gtk with its fonts, icons and tables | `lake-manifest.json` | in its files | `viewer-gtk` | the first seven of `LICENCES` |
| Tcl and Tk | 9.0.4 | their own | beside `viewer`, as shared libraries | `LICENSE-tcl.txt`, `LICENSE-tk.txt` |

**MinGW-w64.** The version is not written in the libraries. Their debug information names 594 source files; five of them are
not in v14.0.0 (such as `misc/memset_explicit.c`) and 46 not in v13.0.0. The licence file was last changed in October 2025,
before v14.0.0 (March 2026), so the text of v14.0.0 is that of every later state up to 2026-12-27.

Data in our sources that comes from elsewhere:

| Data | Origin | Licence | Text |
|---|---|---|---|
| `Core/Font/GlyphList.lean`, 4281 names | Adobe Glyph List 2.0 | BSD, 3 clauses | `adobe-glyph-list.txt` |
| the same file, 271 names | lcdf-typetools, `texglyphlist.txt` 2.95 | no notice in the file; see below | `lcdf-typetools.txt`, `gpl-2.txt` |
| `Core/Font/CFF.lean`, predefined tables | generated from fontTools 4.53.1 | MIT | `fonttools.txt` |
| `Core/Font/Std14.lean`, widths | the values of Adobe's Core 14 AFM files; written down from memory, then compared | Adobe's notice | `adobe-core14-afm.txt` |

No CMap, ICC profile or font file is in `SRC/LEAN/CODE` or `SRC/NATIVE`, and the icons after PDF.js are drawn anew by the
notes in the sources. This was a search for words such as "generated from", not a comparison with other projects.

### Open question: the TeX glyph names

lcdf-typetools says in its README that its source code is under the GNU GPL "Version 2 (and only Version 2)".
`texglyphlist.txt` has no notice of its own. 271 of its entries are in all four Linux programs, and in the core that the
macOS app and the Windows programs are built from, while LeanPDF is under the MIT licence and GMP under the LGPL v3 or the GPL v2. The added texts tell where the names come
from; they do not answer whether the names may be used this way. Ways out, if a person wants one: ask the author, take the
names from another source, or leave them out (text from TeX fonts then loses characters such as `negationslash`;
`Tests/TextUnicode.lean` tests them).

### Open question: GMP under the LGPL, linked statically

This lists facts and judges nothing.

**What is linked.** GMP 6.3.0 is in every program of every bundle (table above). It comes ready-made as `lib/libgmp.a` in
Lean's release. By Lean's build files it is built from the source in nixpkgs for Linux, and is Homebrew's for macOS and
MSYS2's for Windows. MSYS2's recipe applies a patch of its own (`0001-fix-gmp-staticlib.patch`, seen in its present state).
GMP's README offers the LGPL v3 or later, or the GPL v2 or later; Lean's `LICENSES` names the LGPL v3.

**What section 4 of the LGPL v3 asks for**, from `LICENSES` of Lean 4.36.0:

```text
  4. Combined Works.

  You may convey a Combined Work under terms of your choice that,
taken together, effectively do not restrict modification of the
portions of the Library contained in the Combined Work and reverse
engineering for debugging such modifications, if you also do each of
the following:

   a) Give prominent notice with each copy of the Combined Work that
   the Library is used in it and that the Library and its use are
   covered by this License.

   b) Accompany the Combined Work with a copy of the GNU GPL and this license
   document.

   c) For a Combined Work that displays copyright notices during
   execution, include the copyright notice for the Library among
   these notices, as well as a reference directing the user to the
   copies of the GNU GPL and this license document.

   d) Do one of the following:

       0) Convey the Minimal Corresponding Source under the terms of this
       License, and the Corresponding Application Code in a form
       suitable for, and under terms that permit, the user to
       recombine or relink the Application with a modified version of
       the Linked Version to produce a modified Combined Work, in the
       manner specified by section 6 of the GNU GPL for conveying
       Corresponding Source.

       1) Use a suitable shared library mechanism for linking with the
       Library.  A suitable mechanism is one that (a) uses at run time
       a copy of the Library already present on the user's computer
       system, and (b) will operate properly with a modified version
       of the Library that is interface-compatible with the Linked
       Version.

   e) Provide Installation Information, but only if you would otherwise
   be required to provide such information under section 6 of the
   GNU GPL, and only to the extent that such information is
   necessary to install and execute a modified version of the
   Combined Work produced by recombining or relinking the
   Application with a modified version of the Linked Version. (If
   you use option 4d0, the Installation Information must accompany
   the Minimal Corresponding Source and Corresponding Application
   Code. If you use option 4d1, you must provide the Installation
   Information in the manner specified by section 6 of the GNU GPL
   for conveying Corresponding Source.)
```

"Minimal Corresponding Source" is, by section 0, the source of the Combined Work without the portions "based on the
Application", so here GMP's. "Corresponding Application Code" is "the object code and/or source code for the Application,
including any data and utility programs needed for reproducing the Combined Work from the Application".

**Where we stand.** No GitHub Release exists on 2026-12-27.

| Condition | Preview bundles (lean-gtk) | Present bundles (Tk, macOS app, inspector) |
|---|---|---|
| a) notice | `licences/SOURCES.txt`, and a line in the README. Whether that is "prominent" is open | the same; the macOS app has no README |
| b) GPL v3 and LGPL v3 | both in `licences/` | the same |
| c) copyright notices shown while running | open: the About box says "Licence: MIT" and shows no copyright line; the macOS app's `Info.plist` has one | the same |
| d0) GMP's source | **open**: neither in the bundle nor offered by us | the same |
| d0) our code, to link again | our sources, build scripts and pinned packages are public on GitHub, under the MIT licence; the preview's README names the commit | public too; the README does not name the commit |
| d1) shared library | no: static | the same |
| e) installation information | open: whether it applies. The macOS app of a release is signed and notarized by VeriLib; a changed copy needs a signature of its own | the same |

**Linking with a changed GMP works on Linux.** GMP 6.3.0 with a changed source file was built and put before the toolchain's
folder: `clang -o inspect -L<folder with the new libgmp.a> @.lake/build/bin/inspect.rsp`. The linker's map names only the new
library, and the program gave the same output for one test file, but for the times. Not tried for the other programs, nor
on macOS or Windows.

**Lean without GMP.** Lean's `CMakeLists.txt` has the option `USE_GMP` (on). With `-DUSE_GMP=OFF` Lean uses its own
arithmetic for large numbers (`src/runtime/mpn.cpp`, Copyright Microsoft), which its build calls "safest; some performance
cost". For us this would mean:

* No release of Lean 4.36.0 is built so. We would build Lean ourselves for every system, and VeriLib, which uses the released
  toolchain, would have to pin that build.
* `.olean` files record which of the two was used, and a Lean of the other kind refuses them: all is built again.
* The speed is not measured. Several of our gotchas are about time spent in GMP, so large numbers do occur in drawing.
* The proofs do not depend on GMP, but the arithmetic that compiled programs trust would be another one.

### The present bundles

Since task 30.53 (the human's yes of 2026-12-27, an exception to M30 (1)) each has a folder `licences/` beside its `LICENSE`,
with the texts above except lean-gtk's: 17 texts and `SOURCES.txt`. The files that were there before stay where they were.
`gtk_bundle.py licences --core JPEG2000 JBIG2` writes the folder; it reads nothing of lean-gtk and takes the folders of the two
decoders as arguments. The READMEs name the folder and GMP. The macOS app has no README; the inspector's is this
repository's `README.md`.

| Bundle | Written by |
|---|---|
| Linux (VeriLib, and `linux-bundle` of `release.yml`) | `linux/build-release.sh` |
| macOS app (VeriLib) | `macos/build-release.sh`, before the signature |
| Windows (VeriLib) | `windows/build-release.sh`; `stage.sh` for the parts of Tcl and Tk |
| Windows (GitHub) | job `windows-bundle` of `release.yml`; `stage.sh` as above |
| Inspector, four systems | job `build` of `release.yml` |

The Tk bundles also hold parts of Tcl and Tk 9.0.4 with terms of their own, which `license.terms` does not name. Their texts
come from the source archives that the build unpacks:

| Part | Where | Text in the sources | File in the bundle |
|---|---|---|---|
| libtommath, in Tcl's library or beside it | Linux, Windows | `libtommath/LICENSE` | `LICENSE-libtommath.txt` |
| zlib, in Tcl's DLL or beside it | Windows; on Linux it is the system's | `compat/zlib/LICENSE` | `LICENSE-zlib.txt` |
| NanoSVG, in Tk's library | Linux, Windows | `generic/nanosvg.h`, first comment | `LICENSE-nanosvg.txt` |
| the reader of GIF pictures, in Tk's library: parts of David Koblas' giftoppm | Linux, Windows | `generic/tkImgGIF.c`, first comment | `LICENSE-tkimggif.txt` |
| copying and deleting of folders, in Tcl's library: parts from NetBSD | Linux | `unix/tclUnixFCmd.c`, first comment | `LICENSE-tclunixfcmd.txt` |
| the Public Suffix List, `lib/tcl9.0/cookiejar0.2/public_suffix_list.dat.gz` | Linux, Windows | its first paragraph, which names the MPL 2.0 | `LICENSE-public-suffix-list.txt` |

LeanPDF does not use the cookie package that brings the list; it stays, so that no file is taken away.

`generic/`, `unix/`, `win/`, `library/`, Tk's `xlib/` and Tcl's `compat/` (without zlib) were searched on 2026-12-27 for other
notices, by words such as "permission", "redistribution" and "copyright". Found, and **not** added:

| Notice | Why not |
|---|---|
| Henry Spencer's regular expressions (`generic/reg*.c`, in Tcl's library) | asks only copies of the source to keep it; to be named in the documentation is a wish, "not a requirement" |
| The Open Group, Digital, Hewlett-Packard, Apollo, Sun (Tk's `xlib/X11/*.h`) | asks for "supporting documentation". **Open**: only the Windows build uses these headers, for declarations and numbers; whether a program then contains a portion of them is not judged here. `generic/ks_names.h`, names of keys on both systems, is kept in step with one of them |
| Vimix icons, CC BY-SA 4.0 (Tk's `library/icons.tcl`) | the file is in the bundle and names project and licence itself |
| Bootstrap icons, MIT (Tk's `library/demos/widget`) | as before; the text of the licence is not in Tk's sources |
| `compat/fake-rfc2553.c`, BSD | not in the Linux library, which uses the system's `getaddrinfo`; Windows does not compile it |
| `unix/tclLoadAix.c` | AIX only |
| `generic/tclDate.c`, made by GNU Bison | its special exception allows other terms |

**The check.** `gtk_bundle.py check-texts ARCHIVE` says which of these texts a finished archive lacks, and whether one is empty,
is another file, or the README does not name `licences/` and GMP. In the texts that are cut out of a source file it looks for
words from the beginning to the end of the notice, so that a changed source is noticed. It does not look at the other files.
`release.yml` stops when it finds a fault. The three scripts that VeriLib runs only report it (`WARNING: licence texts`), because a release must not fail for a
text. For the same reason `--core` goes on when Lean's folder has no `LICENSE` or `LICENSES`: it prints a warning, and
`SOURCES.txt` says that the text is not there. Look for `WARNING` in VeriLib's `build.log`.

**What VeriLib has**, as far as the recipe shows it:

* Python is there on all three systems: each script used it before, for the Lake overrides. The program also ran with
  Python 3.9 and 3.11 on Linux; macOS uses its own `/usr/bin/python3`, Windows the pinned 3.12.
* The decoders, lean-gtk and Tcl/Tk are unpacked from the pinned archives by the recipe itself. The texts need nothing of
  lean-gtk. The pinned Tcl archive could not be downloaded where this was written: that it has `libtommath/LICENSE` and
  `compat/zlib/LICENSE` was read from Tcl's tag `core-9-0-4`, whose `make dist` copies both folders whole. The job
  `linux-bundle` uses the same archive, so a trial run of `release.yml` shows it before VeriLib does.
* Lean's `LICENSE` and `LICENSES` are in the release archives for Linux, Windows and macOS. On Windows the script unpacks the
  pinned archive itself, and on macOS it takes elan's folder. On Linux VeriLib provides `/opt/lean`, and whether that is the
  whole release is not known here; hence the warning instead of a stop.

## One-time setup

1. **VeriLib.** The repository must be registered on the VeriLib instance; note its
   repository id. Ask VeriLib to pin what the recipe needs if it is not pinned yet:
   - the Lean toolchain `leanprover/lean4:v4.36.0` (must match `lean-toolchain`);
   - the three [archives of Lake packages](#the-recipe), fetched from
     `https://github.com/Beneficial-AI-Foundation/<repository>/archive/<rev>.tar.gz`.
     **When a revision changes**, update `lakefile.lean` and `lake-manifest.json`.
     Keep `libraryOnly` set to `"true"` for all three packages. Update the matching
     `[[source]]` version, filename and SHA-256 digest and the Linux `tar` step.
     Ask VeriLib to pin the new archive. The account fetching each archive needs
     read access to its repository.
   - the Tcl/Tk 9.0.4 source archives (pinned for LeanEdit; the hashes in the recipe are those);
   - the Debian 12 packages `gcc`, `make`, `pkg-config`, `python3`, `libx11-dev`, `libxft-dev`.
2. **Certifier.** The account whose key is used must be allowed to certify Lean; otherwise
   the release still builds, but without a certificate (`certificate_error`).
3. **API key.** On VeriLib, account page → API keys: a new key named
   `github-ci-leanpdf`, access ALL, with an expiry date. It is shown once.
4. **GitHub.** Store the key as a secret and the instance as variables:

   ```bash
   gh secret set VERILIB_API_KEY -R Beneficial-AI-Foundation/leanpdf
   ```

   ```bash
   gh variable set VERILIB_URL -R Beneficial-AI-Foundation/leanpdf --body https://verilib.org
   ```

   ```bash
   gh variable set VERILIB_REPO_ID -R Beneficial-AI-Foundation/leanpdf --body <id>
   ```

   (Use the dev server's URL instead of `https://verilib.org` while trying the flow.)

## Try the build before tagging

Every VeriLib release publishes `rebuild.tar.gz` (the build engine plus a recipe). Unpack one,
copy `veriapps-build.toml` into `trust/submissions/leanpdf/` with `repo` and `commit` added
under `[app]`, and run (Docker, Python 3.11+):

```bash
python3 trust/build/veriapps_build.py leanpdf
```

It runs the same two builds and the same comparison as VeriLib.

## Releasing

The first LeanPDF release and store certification are pending. After merge, use the
version from `Menu.appVersion` in `SRC/LEAN/CODE/LeanPdf/Shell/App/Menu/Commands.lean`.
Check that the corresponding tag is unused and that the VeriLib configuration points
to this repository. Tagging starts the release and certification workflows.

```bash
version=$(sed -n 's/^def appVersion : String := "\(.*\)"$/\1/p' SRC/LEAN/CODE/LeanPdf/Shell/App/Menu/Commands.lean)
test -n "$version" &&
  git tag -a "v$version" -m "LeanPDF $version" &&
  git push origin "refs/tags/v$version"
```

The version is the tag without its `v` (letters, digits, `. _ + -`). The workflow can also be
started by hand from the Actions tab; the version is then the first 12 characters of the
commit. The job turns green once VeriLib has accepted the release (about a minute); the
certificate and the build continue on VeriLib (about 10 minutes for the two builds). The status
is public:

```bash
curl -s -H 'X-Requested-With: XMLHttpRequest' "$VERILIB_URL/v2/repo/$VERILIB_REPO_ID/releases/latest" | jq '.data | {state, ready, cert: .certificate.status, build: .builds["linux-x86_64"].status, error: .builds["linux-x86_64"].error}'
```

## When something fails

| Symptom | Likely cause |
|---|---|
| CI: `VERILIB_URL, VERILIB_REPO_ID and VERILIB_API_KEY must be set` | a value from step 4 is missing (variables vs secrets) |
| CI: HTTP 401/403 | the key is wrong, expired or revoked |
| `atomize_failed` | Lake cannot build the commit: check `lakefile.lean` and `lean-toolchain` |
| build error `not in sources.toml` / `sha256 differs` | an input is not pinned on VeriLib, or the recipe's hash differs |
| build error `run 1 failed` | a step failed; `build.log` is published. No network, user `builder` |
| build error `not reproducible` | something in the archive depends on time, order or path |

## What the certificate's module list names

The `[lean]` section of [veriapps-build.toml](../../veriapps-build.toml) specifies
`modules = ["LeanPdf", "LeanPdfSpec", "LeanPdfProof"]`. These are the three library
roots in `SRC/LEAN`. The code umbrella `CODE/LeanPdf.lean` imports the core and omits
the shell. The other two roots bring in the shell modules used by the guarantees.
`SPECS/LeanPdfSpec.lean` imports their statements and `PROOFS/LeanPdfProof.lean`
imports the corresponding `LeanPdfProof.ForHumans` modules. Each proof refers to the
existing theorem in the code or proof library.

In particular, these 16 of the 50 primary specs in [specs.csv](../../specs.csv)
depend on shell theorems.

| Module under `LeanPdf.Shell` | Names in the specification library |
|---|---|
| `App.Links` | `uriText_ascii` |
| `App.Select` | `findAll_sound` |
| `App.Marks` | `undo_redo`, `redo_undo` |
| `Effect` | `no_network`, `no_camera`, `no_microphone`, `fs_ops_user_justified`, `cliGrant_named`, `fs_ops_covered`, `filesTouched_eq_fsOps`, `tclStream_safe`, `web_address_confirmed`, `web_address_confirmed_tk`, `display_ops_local` |
| `Worker.Serve` | `worker_ops_stdio_only` |

One of the 16, `display_ops_local`, is only about the additional viewer on lean-gtk, although its proof needs no theorem of lean-gtk.

Five more, new since task 30.27, are about the additional viewer on lean-gtk (`LeanPdf.Shell.Gui`), which is in none of
VeriLib's bundles, as each of them says in its first sentence: `chooser_grant_is_selection`, `viewer_file_requests_allowed`,
`panel_scene_eq_log`, `privileged_after_gesture` and `viewer_effects_monitored`. Their proofs are in
`LeanPdfGtkProof.ForHumans`. `LeanPdfProof.lean` imports them, so the three roots reach them.
Their proofs use theorems of lean-gtk.

**What a store release gains by these five, and what not.** A release made from this state has 50 rows in `specs.csv`, and its build
compiles the five proofs, so the source package has them with the rest. For that the recipe has lean-gtk as a third source archive. The
programs of the release stay the same: `viewer`, `worker` and `inspect` contain no module of lean-gtk, which
`SRC/TOOLS/check-hygiene.sh` checks. The five statements, and `display_ops_local`, are about the preview `viewer-gtk`, which VeriLib does not build,
certify or sign. **They are not claims about the released `viewer`.** What holds for its window is in the other statements, such as
`tclStream_safe` and `web_address_confirmed_tk`, and in [safety.md](safety.md#26-capability-guarantees-camera-microphone-network-files-phase-17).

The same import path reaches `App.Budget.Pool.used_le_ceiling` through the secondary
memory spec. Secondary specs stay out of the CSV. The guard pins the underlying theorems
in `SRC/LEAN/TOOLS/axioms.lean` and audits the project declarations.

**Finding D5** in the [review record](review-2-response.md) concerned a recipe naming only
`LeanPdf`. All the shell guarantees above are now reachable through the declared roots.
VeriLib does not yet read this field. The import graph describes what loading those roots
brings into Lean. It cannot establish what a published certificate includes or extend
a theorem to the shell's interpreter, the GUI or the operating system.

**What changed for the store's list with task 30.7b.** `fs_ops_user_justified` and `fs_ops_covered` gained
the folder listing and the X authority file of the additional viewer on lean-gtk, and
`web_address_confirmed` gained that viewer's own confirmation. On Linux "the user chose this file" is the new
viewer's own report, and nothing proves it for a file dropped on its window. For the programs that are
released today nothing is weaker: every new operation is refused to them (`tk_no_display_op`), and
`web_address_confirmed_tk` states for them what `web_address_confirmed` said before.

## Open points

- **Reproducibility of the Lean executables** has not been tried yet: the first trial build
  (above) answers it.
- **`worker-confinement` in the builder.** The suite installs a seccomp filter and probes that
  file, network and process access fail. It should pass in an unprivileged container; if
  VeriLib's builder forbids `seccomp(2)` itself, the suite fails the release and needs a
  builder-specific skip.
- **macOS:** the app's headless self-test (`SRC/NATIVE/macos/selftest.sh`) is not part of the
  release build: its copy and paste checks need a logged-in desktop session, which a build machine
  reached over SSH does not have. CI runs it on every commit.
