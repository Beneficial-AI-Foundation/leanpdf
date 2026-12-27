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

All three platforms use the same two decoder archives. Each `<rev>` is the
corresponding package's commit in [`lake-manifest.json`](../../lake-manifest.json).
The shared `[[source]]` entries in [`veriapps-build.toml`](../../veriapps-build.toml)
give the filenames and SHA-256 digests.

| Lake package | Repository | GitHub source archive saved as |
|---|---|---|
| `jpeg2000` | [jpeg2000-lean](https://github.com/Beneficial-AI-Foundation/jpeg2000-lean) | `jpeg2000-lean-<rev>.tar.gz` |
| `jbig2` | [lean-jbig2](https://github.com/Beneficial-AI-Foundation/lean-jbig2) | `lean-jbig2-<rev>.tar.gz` |

Before invoking Lake, each release script writes two path entries in
`.lake/package-overrides.json`. These take precedence over the manifest's Git
entries, so Lake uses the unpacked sources offline. The scripts copy the JBIG2
package's MIT licence from `LICENSE` to `LICENSE-jbig2.txt`.

On Linux the recipe also builds Tcl and Tk 9.0.4 from pinned sources. It runs
[`build-release.sh`](../TOOLS/packaging/linux/build-release.sh) in four steps.

1. The script uses the decoder sources unpacked from `/deps/jpeg2000/` and `/deps/jbig2/` into
   `/build/jpeg2000/` and `/build/jbig2/` respectively.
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
`SRC/NATIVE/macos/`. Its document worker lives in `Contents/Helpers/worker`. The two
licences in `Contents/Resources/` are `LICENSE` (LeanPDF) and `LICENSE-jbig2.txt` (JBIG2).
It needs macOS 15 or later on Apple silicon. The Tk viewer and the inspector are not in it.

macOS has no container, so VeriLib runs `[platform.macos-arm64]` of the recipe on a Mac with the
Xcode command line tools and elan's Lean, twice, and compares the two archives.
[`SRC/TOOLS/packaging/macos/build-release.sh`](../TOOLS/packaging/macos/build-release.sh):

1. unpacks both decoder archives from `/deps` into `.lake/jpeg2000` and `.lake/jbig2`,
   then writes the Lake overrides,
2. builds the default targets, the tests and the app (`SRC/NATIVE/macos/build.sh`);
3. runs `lake exe tests`, `SRC/TOOLS/check-hygiene.sh`, the C API suites
   (`SRC/NATIVE/macos/tests/run_all.sh`) and the capability scan of the bundle;
4. adds both licences, signs the bundle ad hoc with the hardened runtime on (Apple requires it for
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
them, the Tcl/Tk scripts in `lib/`, [`README.txt`](../TOOLS/packaging/windows/README.txt) and four
licences (`LICENSE`, `LICENSE-jbig2.txt`, `LICENSE-tcl.txt` and `LICENSE-tk.txt`).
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
3. unpacks both decoders from the work folder's `in/` directory, writes the Lake overrides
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

1. it fetches the recipe's `[[source]]` archives (jpeg2000-lean and lean-jbig2 from GitHub, Tcl/Tk 9.0.4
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
The same workflow also attaches the inspector with `LICENSE` and `LICENSE-jbig2.txt`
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
and the parts whose licence text the sources do not bring.

```bash
SOURCE_DATE_EPOCH=$(git log -1 --format=%ct) SRC/TOOLS/packaging/linux/build-gtk.sh OUT_DIR
```

Each script builds with lean-gtk switched on (one line of [`gtk-common.sh`](../TOOLS/packaging/gtk-common.sh)), runs the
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

Lake keeps the option afterwards; `lake -R build` switches it off. Two runs in one checkout gave the same Linux archive
(2026-12-27, the second one without compiling again); a build from nothing on two machines was not compared.

## One-time setup

1. **VeriLib.** The repository must be registered on the VeriLib instance; note its
   repository id. Ask VeriLib to pin what the recipe needs if it is not pinned yet:
   - the Lean toolchain `leanprover/lean4:v4.36.0` (must match `lean-toolchain`);
   - both [decoder archives](#the-recipe), fetched from
     `https://github.com/Beneficial-AI-Foundation/<repository>/archive/<rev>.tar.gz`.
     **When either revision changes**, update `lakefile.lean` and `lake-manifest.json`.
     Keep `libraryOnly` set to `"true"` for both packages. Update the matching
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

In particular, these 16 of the 45 primary specs in [specs.csv](../../specs.csv)
depend on shell theorems.

| Module under `LeanPdf.Shell` | Names in the specification library |
|---|---|
| `App.Links` | `uriText_ascii` |
| `App.Select` | `findAll_sound` |
| `App.Marks` | `undo_redo`, `redo_undo` |
| `Effect` | `no_network`, `no_camera`, `no_microphone`, `fs_ops_user_justified`, `cliGrant_named`, `fs_ops_covered`, `filesTouched_eq_fsOps`, `tclStream_safe`, `web_address_confirmed`, `web_address_confirmed_tk`, `display_ops_local` |
| `Worker.Serve` | `worker_ops_stdio_only` |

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
