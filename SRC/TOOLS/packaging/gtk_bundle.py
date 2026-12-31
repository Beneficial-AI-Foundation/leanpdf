#!/usr/bin/env python3
"""The preview bundles with the lean-gtk viewer (task 30.22): licences, README, and the check of an archive.
For the present bundles (Tk, macOS app, inspector; task 30.53) only the licences and `check-texts`.
Standard library only; `readelf` for the Linux archive.

    python3 -I SRC/TOOLS/packaging/gtk_bundle.py licences --lean PREFIX [--core JPEG2000 JBIG2] OUT_DIR
        copies the licence files (LICENCES below) into the new folder OUT_DIR, with a list of where each is from
        --core JPEG2000 JBIG2: for a bundle without lean-gtk; the folders of the two decoders. A build at VeriLib runs
        this: a text that Lean's folder does not have is then a warning and a line in SOURCES.txt, not a failure
    python3 -I SRC/TOOLS/packaging/gtk_bundle.py readme TEMPLATE OUT [ELF...]
        fills in the commit and, from the programs, the CPU and the oldest glibc
    python3 -I SRC/TOOLS/packaging/gtk_bundle.py dlls EXE...
        prints the DLLs that the programs import and that are not part of Windows; exit 1 if there are any
    python3 -I SRC/TOOLS/packaging/gtk_bundle.py check ARCHIVE [--same OTHER]
        the check of a finished archive; its file name says for which system. --same: a second build, equal byte
        for byte. It reads all three kinds on every system, but the Linux one needs `readelf`
    python3 -I SRC/TOOLS/packaging/gtk_bundle.py check-texts ARCHIVE
        the licence texts of a present bundle, on every system; its file name says which bundle it is
    python3 -I SRC/TOOLS/packaging/gtk_bundle.py self-test
        planted faults must be found; the Linux archives of it need a Linux with `cc` and `readelf`

What `check` wants: exactly the files of `expected`, each once, with modes 755 or 644, one time, and no links;
nothing of Tcl or Tk by file name, linked library or name in a program; only libraries that the system brings; no
search path for libraries in any program; for Linux the glibc version that the README names; for Windows a viewer
without a console; for macOS a signature in both programs, macOS 15.0, and an identifier other than LeanPdf.app's.
"""
import argparse, hashlib, io, json, plistlib, re, shutil, struct, subprocess, sys, tarfile, tempfile, zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
TOP = "LeanPDF-gtk"
HERE = ROOT / "SRC/TOOLS/packaging/licences"   # texts from upstream; ORIGINS.json there: URL, version, SHA-256

# Name in the bundle; what it is for; the package (None: Lean's own release; HERE: ours) and the file there.
# Which program contains what, and how that was found out: SRC/DOC/release.md, "Licences of what is linked".
LICENCES = [
    ("lean-gtk.txt", "lean-gtk, the GUI toolkit", "lean-gtk", "LICENSE"),
    ("font-Inter.txt", "the Inter fonts, linked into the viewer", "lean-gtk", "assets/fonts/Inter-OFL.txt"),
    ("font-JetBrainsMono.txt", "the JetBrains Mono font, linked into the viewer", "lean-gtk",
     "assets/fonts/JetBrainsMono-OFL.txt"),
    ("icons-Lucide-Feather.txt", "lean-gtk's icons", "lean-gtk", "assets/icons/LICENSE"),
    ("unicode-data.txt", "lean-gtk's tables of Unicode", "lean-gtk", "assets/unicode/LICENSE"),
    ("x11-keysyms.txt", "lean-gtk's table of X11 keys", "lean-gtk", "assets/x11/LICENSE"),
    ("libX11-compose.txt", "lean-gtk's table of Compose keys", "lean-gtk", "assets/compose/COPYING"),
    ("jpeg2000.txt", "the JPEG 2000 decoder", "jpeg2000", "LICENSE"),
    ("jbig2.txt", "the JBIG2 decoder", "jbig2", "LICENSE"),
    ("lean.txt", "Lean: its library and runtime", None, "LICENSE"),
    ("lean-third-party.txt", "what Lean's release bundles; of it GMP, the C++ library with its unwinder, CaDiCaL and "
     "the start code of the C library can be in these programs", None, "LICENSES"),
    ("mimalloc.txt", "mimalloc, in Lean's runtime", HERE, "mimalloc.txt"),
    ("libuv.txt", "libuv, in Lean's runtime", HERE, "libuv.txt"),
    ("libuv-extra.txt", "libuv: its older parts, and a list of the two parts below", HERE, "libuv-extra.txt"),
    ("libuv-inet.txt", "libuv: src/inet.c", HERE, "libuv-inet.txt"),
    ("libuv-tree.txt", "libuv: include/uv/tree.h", HERE, "libuv-tree.txt"),
    ("gmp.txt", "GMP, in Lean's runtime: its notice (the LGPL it names is in lean-third-party.txt)", HERE, "gmp.txt"),
    ("gpl-3.txt", "the GNU GPL version 3, which the LGPL version 3 is written on top of", HERE, "gpl-3.txt"),
    ("mingw-w64-runtime.txt", "the C runtime parts of MinGW-w64; in the Windows programs only", HERE,
     "mingw-w64-runtime.txt"),
    ("adobe-glyph-list.txt", "the Adobe Glyph List: names of characters", HERE, "adobe-glyph-list.txt"),
    ("adobe-core14-afm.txt", "the widths of the 14 standard fonts, which are those of Adobe's AFM files", HERE,
     "adobe-core14-afm.txt"),
    ("fonttools.txt", "the tables of predefined names and encodings of CFF fonts, made from fontTools'", HERE,
     "fonttools.txt"),
    ("lcdf-typetools.txt", "271 names of characters in TeX fonts, from the project's texglyphlist.txt", HERE,
     "lcdf-typetools.txt"),
    ("gpl-2.txt", "the GNU GPL version 2, which lcdf-typetools.txt names", HERE, "gpl-2.txt"),
]
# The end of SOURCES.txt.
NOTES = """
GMP: each program of this bundle contains the GNU MP library, version 6.3.0. The library and its use are
covered by the GNU Lesser General Public License, version 3 (in lean-third-party.txt; with gpl-3.txt).

texglyphlist.txt of lcdf-typetools has no licence notice of its own; lcdf-typetools.txt is what the project's
README says about its source code.
"""
LICENCE_FILES = [n for n, *_ in LICENCES] + ["SOURCES.txt"]
CORE_FILES = [n for n, _, package, _ in LICENCES if package != "lean-gtk"] + ["SOURCES.txt"]

def expected(system):
    """The files of an archive below its top folder: path -> executable?"""
    files = {"README.txt": False, "LICENSE": False, **{f"licences/{n}": False for n in LICENCE_FILES}}
    if system == "linux":
        files |= {"leanpdf-gtk": True, "install-desktop.sh": True, "leanpdf-gtk.desktop": False,
                  "leanpdf-gtk.png": False, "bin/viewer-gtk": True, "bin/worker": True}
    elif system == "windows":
        files |= {"LeanPDF-gtk.exe": True, "worker.exe": True}
    else:
        files |= {f"LeanPdfGtk.app/Contents/{n}": x for n, x in {
            "Info.plist": False, "PkgInfo": False, "MacOS/LeanPdfGtk": True, "Helpers/worker": True,
            "Resources/LeanPdfGtk.icns": False, "_CodeSignature/CodeResources": False}.items()}
    return files

PROGRAMS = {"linux": ["bin/viewer-gtk", "bin/worker"], "windows": ["LeanPDF-gtk.exe", "worker.exe"],
            "macos": ["LeanPdfGtk.app/Contents/MacOS/LeanPdfGtk", "LeanPdfGtk.app/Contents/Helpers/worker"]}
ARCHIVE = re.compile(r"LeanPDF-gtk-(?:(linux)-(x86_64|aarch64)\.tar\.gz|(windows)-(x86_64)\.zip|(macos)-(arm64)\.zip)")

# ---- The present bundles. Name of the archive; the folder of LICENSE in it; the README; the texts beside LICENSE.
TCL_TEXTS = ["LICENSE-tcl.txt", "LICENSE-tk.txt", "LICENSE-libtommath.txt", "LICENSE-nanosvg.txt",
             "LICENSE-tkimggif.txt", "LICENSE-public-suffix-list.txt"]
PRESENT = [(re.compile(name), folder, readme, ["LICENSE", "LICENSE-jbig2.txt", *more]) for name, folder, readme, more in [
    (r"LeanPDF-linux-(?:x86_64|aarch64)\.tar\.gz", "LeanPDF", "README.txt", TCL_TEXTS + ["LICENSE-tclunixfcmd.txt"]),
    (r"LeanPDF-windows-x86_64\.zip", "LeanPDF", "README.txt", TCL_TEXTS + ["LICENSE-zlib.txt"]),
    (r"LeanPDF-macos-arm64\.zip", "LeanPdf.app/Contents/Resources", None, []),
    (r"(LeanPDF-inspect-.+)\.tar\.gz", None, "README.md", [])]]   # None: the archive's own name
# Words that a text must have, so that another file or a cut one is noticed. Those that the build cuts out of a source
# file have words from the beginning to the end of the notice, so that a changed source is noticed.
WORDS = {"LICENSE-libtommath.txt": [b"LibTom"], "LICENSE-zlib.txt": [b"Jean-loup Gailly"],
         "LICENSE-nanosvg.txt": [b"Copyright (c) 2013-14 Mikko Mononen", b"Permission is granted to anyone",
                                 b"3. This notice may not be removed", b"(C) 2002-2004 Maxim Shemanarev", b" */"],
         "LICENSE-tkimggif.txt": [b"Copyright 1990, David Koblas.", b"Permission to use, copy, modify, and distribute",
                                  b"notice appear in supporting documentation.",
                                  b"without express or implied warranty.", b" */"],
         "LICENSE-tclunixfcmd.txt": [b"The Regents of the University of California. All rights reserved.",
                                     b"2. Redistributions in binary form must reproduce", b"3. Neither the name",
                                     b"THIS SOFTWARE IS PROVIDED BY THE REGENTS", b"ADVISED OF THE POSSIBILITY", b" */"],
         "LICENSE-public-suffix-list.txt": [b"subject to the terms of the Mozilla Public", b"License, v. 2.0.",
                                            b"https://mozilla.org/MPL/2.0/."],
         "licences/lean.txt": [b"Apache License"],
         "licences/lean-third-party.txt": [b"GNU LESSER GENERAL PUBLIC LICENSE"],
         "licences/SOURCES.txt": [b"GNU MP library"]}

# ---- Tcl and Tk. In a program: the names of the libraries and of their C functions. The words TCL_LIBRARY,
# TK_LIBRARY and /tcl9.0 are not among them: Shell/Run/Opener.lean, which takes these variables out of the
# environment of the browser it starts, is in every viewer. Nor is our Lean module Shell/App/Tcl.lean.
TK_FILE = re.compile(r"(^|/)(lib)?(tcl|tk)[^/]*$|\.tcl$", re.I)
TK_BYTES = re.compile(rb"lib(?:tcl|tk)\d|libtcl9tk|\b(?:tcl|tcl9tk|tk)\d+t?\.dll|\b(?:tclsh|wish)\d"
                      rb"|(?<![A-Za-z0-9_])_?(?:Tcl|Tk)_[A-Z][A-Za-z]{2,}|tclStubsPtr|(?:Tcl|Tk)\.framework")

# ---- What the systems bring.
LINUX_LIBS = re.compile(r"(libc\.so\.6|ld-linux-[a-z0-9-]+\.so\.\d|libpthread\.so\.0|libdl\.so\.2|librt\.so\.1|libm\.so\.6)")
LINUX_LOADER = {"x86_64": "/lib64/ld-linux-x86-64.so.2", "aarch64": "/lib/ld-linux-aarch64.so.1"}
LINUX_CPU = {"x86_64": 62, "aarch64": 183}
# As the job `windows-gtk` of .github/workflows/windows.yml has it. A folder System32 is no measure: a build
# machine has more there than a user has.
WINDOWS_DLLS = re.compile(r"api-ms-win-crt-[a-z0-9-]+\.dll|(?:kernel32|user32|gdi32|shell32|ole32|advapi32|bcrypt|crypt32|"
                          r"ws2_32|iphlpapi|userenv|dbghelp|psapi|icu|ucrtbase|ntdll)\.dll", re.I)
MAC_LIBS = re.compile(r"/usr/lib/|/System/Library/")

class Bad(Exception):
    """A file that cannot be read as what it should be."""

# ---- Programs of the three systems.
def readelf(data, *flags):
    with tempfile.NamedTemporaryFile() as f:
        f.write(data); f.flush()
        return subprocess.run(["readelf", "-W", *flags, f.name], check=True, capture_output=True,
                              text=True, env={"LC_ALL": "C", "PATH": "/usr/bin:/bin:/usr/local/bin"}).stdout

def elf(data):
    """cpu number, libraries, search paths, loader, highest glibc version."""
    if data[:6] != b"\x7fELF\x02\x01":
        raise Bad("not a 64-bit ELF program")
    dyn = readelf(data, "-d")
    loader = re.search(r"interpreter: ([^\]]+)\]", readelf(data, "-l"))
    vers = {tuple(map(int, v.split("."))) for v in re.findall(r"GLIBC_(\d+(?:\.\d+)+)", readelf(data, "-V"))}
    return {"cpu": struct.unpack_from("<H", data, 18)[0], "libs": re.findall(r"\(NEEDED\).*\[(.*)\]", dyn),
            "paths": re.findall(r"\((?:RPATH|RUNPATH)\).*\[(.*)\]", dyn),
            "loader": loader and loader[1], "glibc": ".".join(map(str, max(vers, default=(0,))))}

def pe(data):
    """cpu number, subsystem, DLLs of the import table and of the table of late imports; `imports`: the same with
    each DLL's functions (`#5`: by number), as (DLL, late?, names); `slots`: the address at which a running program finds each function -> its name."""
    def text(at):
        return data[at:data.index(b"\0", at)].decode("ascii")
    try:
        head, = struct.unpack_from("<I", data, 0x3C)
        if data[:2] != b"MZ" or data[head:head + 4] != b"PE\0\0":
            raise Bad("not a program for Windows")
        cpu, sections = struct.unpack_from("<HH", data, head + 4)
        size, = struct.unpack_from("<H", data, head + 20)
        opt = head + 24
        if struct.unpack_from("<H", data, opt)[0] != 0x20B:
            raise Bad("not a 64-bit program")
        table = [struct.unpack_from("<IIII", data, opt + size + 40 * i + 8) for i in range(sections)]
        def at(rva):
            for vsize, base, rsize, raw in table:
                if base <= rva < base + max(vsize, rsize):
                    return raw + rva - base
            raise Bad(f"address {rva:#x} is in no section")
        dirs, = struct.unpack_from("<I", data, opt + 108)
        def functions(rva):
            out, pos = [], at(rva) if rva else None
            while pos is not None and (v := struct.unpack_from("<Q", data, pos)[0]):
                out.append(f"#{v & 0xFFFF}" if v >> 63 else text(at(v & 0x7FFFFFFF) + 2)); pos += 8
            return out
        image, = struct.unpack_from("<Q", data, opt + 24)
        dlls, imports, slots = [], [], {}
        # Of each table: the size of an entry; in it the name, the list of functions, and the places for their addresses,
        # which hold the list too when the first is 0.
        for index, step, name, names, places in [(1, 20, 12, 0, 16), (13, 32, 4, 16, 12)]:
            rva = struct.unpack_from("<I", data, opt + 112 + 8 * index)[0] if index < dirs else 0
            pos = at(rva) if rva else None
            while pos is not None and (n := struct.unpack_from("<I", data, pos + name)[0]):
                if index == 13 and not struct.unpack_from("<I", data, pos)[0] & 1:
                    raise Bad("late imports in the old form, with addresses")
                dlls.append(text(at(n)))
                place, = struct.unpack_from("<I", data, pos + places)
                found = functions(struct.unpack_from("<I", data, pos + names)[0] or place)
                imports.append((dlls[-1], index == 13, found)); pos += step
                slots |= {image + place + 8 * i: f for i, f in enumerate(found)}
        return {"cpu": cpu, "subsystem": struct.unpack_from("<H", data, opt + 68)[0], "libs": dlls,
                "imports": imports, "slots": slots}
    except (struct.error, ValueError, IndexError) as e:
        raise Bad(f"damaged program for Windows: {e}") from e

# Mach-O load commands that name a library.
MACHO_LIBRARY = {0xC: "", 0x18: "weak", 0x1F: "re-exported", 0x20: "lazy", 0x23: "upward"}

def macho(data):
    """cpu number, libraries, how each is linked, search paths, oldest macOS, signed?"""
    try:
        magic, cpu, _, _, count = struct.unpack_from("<IIIII", data)
        if magic != 0xFEEDFACF:
            raise Bad("not a 64-bit Mach-O program for one CPU")
        out, pos = {"cpu": cpu, "libs": [], "how": [], "paths": [], "minos": None, "signed": False}, 32
        for _ in range(count):
            cmd, size = struct.unpack_from("<II", data, pos)
            kind = cmd & 0x7FFFFFFF
            if kind in MACHO_LIBRARY or kind == 0x1C:   # the last: LC_RPATH
                name = data[pos + struct.unpack_from("<I", data, pos + 8)[0]:pos + size].split(b"\0")[0].decode()
                out["paths" if kind == 0x1C else "libs"].append(name)
                if kind != 0x1C:
                    out["how"].append(MACHO_LIBRARY[kind])
            elif kind == 0x32:
                v, = struct.unpack_from("<I", data, pos + 12)
                out["minos"] = f"{v >> 16}.{v >> 8 & 255}"
            elif kind == 0x1D:
                out["signed"] = True
            pos += size
        return out
    except struct.error as e:
        raise Bad(f"damaged Mach-O program: {e}") from e

# ---- The archive.
def entries(path):
    """(name without a slash at the end, 'dir'|'file'|other, mode, time, owner, bytes)."""
    if path.name.endswith(".zip"):
        with zipfile.ZipFile(path) as z:
            for i in z.infolist():
                mode = i.external_attr >> 16
                kind = {0o040000: "dir", 0o100000: "file", 0o120000: "link"}.get(mode & 0o170000, "unknown")
                if i.is_dir() != (kind == "dir"):
                    kind = "unknown"
                yield i.filename.removesuffix("/"), kind, mode & 0o7777, i.date_time, 0, z.read(i)
    else:
        with tarfile.open(path, "r:gz") as t:
            for i in t:
                kind = "dir" if i.isdir() else "file" if i.isreg() else "link" if i.issym() or i.islnk() else "unknown"
                yield (i.name, kind, i.mode, i.mtime, i.uid or i.gid,
                       t.extractfile(i).read() if kind == "file" else b"")

def check_programs(system, cpu, files):
    readme = files.get("README.txt", b"").decode("utf-8", "replace")
    versions = []
    for name in PROGRAMS[system]:
        if name not in files:
            continue
        data = files[name]
        try:
            p = {"linux": elf, "windows": pe, "macos": macho}[system](data)
        except Bad as e:
            yield f"{name}: {e}"
            continue
        known = {"linux": LINUX_LIBS.fullmatch, "windows": WINDOWS_DLLS.fullmatch, "macos": MAC_LIBS.match}[system]
        if not p["libs"]:
            yield f"{name}: no linked library found; the reader is wrong"
        for lib in p["libs"]:
            if not known(lib):
                yield f"{name}: needs {lib}, which the system does not bring"
        if p.get("paths"):
            yield f"{name}: search path for libraries: {' '.join(p['paths'])}"
        if p["cpu"] != {"linux": LINUX_CPU.get(cpu), "windows": 0x8664, "macos": 0x0100000C}[system]:
            yield f"{name}: not for {cpu}"
        if system == "linux":
            versions.append(p["glibc"])
            if p["loader"] != LINUX_LOADER[cpu]:
                yield f"{name}: loader {p['loader']}"
        elif system == "windows" and p["subsystem"] != 2 and name == PROGRAMS[system][0]:
            yield f"{name}: a program with a console window"
        elif system == "macos":
            if not p["signed"]:
                yield f"{name}: not signed"
            if p["minos"] != "15.0":
                yield f"{name}: for macOS {p['minos']}, not 15.0"
    if system == "linux" and versions:
        high = max(versions, key=lambda v: tuple(map(int, v.split("."))))
        if f"glibc {high} or later" not in readme:
            yield f"README.txt does not say: glibc {high} or later"

def check(path):
    """The faults of an archive, as texts."""
    m = ARCHIVE.fullmatch(path.name)
    if not m:
        yield f"unknown name {path.name}"
        return
    system, cpu = (g for g in m.groups() if g)
    want = expected(system)
    folders = {str(p) for f in want for p in Path(f).parents if str(p) != "."}
    files, times, seen = {}, set(), set()
    for full, kind, mode, time, owner, data in entries(path):
        times.add(time)
        if full in seen:
            yield f"{full}: twice in the archive"
        seen.add(full)
        if owner:
            yield f"{full}: owner {owner}"
        name = full.removeprefix(TOP + "/")
        if kind not in ("dir", "file"):
            yield f"{full}: a link or a special file"
        elif kind == "dir":
            if full != TOP and (name == full or name not in folders):
                yield f"{full}: folder not expected"
        elif name == full or name not in want:
            yield f"{full}: file not expected"
        else:
            files[name] = data
            if not data:
                yield f"{full}: empty"
        if kind != "link" and mode != (0o755 if kind == "dir" or want.get(name) else 0o644):
            yield f"{full}: mode {mode:o}"
        if TK_FILE.search(name):
            yield f"{full}: a file of Tcl or Tk"
        if name in PROGRAMS[system] and (hit := TK_BYTES.search(data)):
            yield f"{full}: names {hit[0].decode()} (Tcl or Tk)"
    for name in sorted(want.keys() - files.keys()):
        yield f"{name}: missing"
    if len(times) > 1:
        yield f"{len(times)} different times"
    if re.search(rb"@[A-Z]+@", files.get("README.txt", b"")):
        yield "README.txt: a place that was not filled in"
    yield from check_programs(system, cpu, files)
    if system == "linux" and "leanpdf-gtk.desktop" in files:
        if re.search(rb"^MimeType", files["leanpdf-gtk.desktop"], re.M):
            yield "leanpdf-gtk.desktop: takes a file type"
    if system == "macos" and "LeanPdfGtk.app/Contents/Info.plist" in files:
        try:
            ident = plistlib.loads(files["LeanPdfGtk.app/Contents/Info.plist"]).get("CFBundleIdentifier")
        except Exception as e:   # plistlib raises errors of several kinds
            yield f"Info.plist: {e}"
            return
        other = plistlib.loads((ROOT / "SRC/NATIVE/macos/Info.plist").read_bytes())["CFBundleIdentifier"]
        if not ident or ident == other:
            yield f"Info.plist: identifier {ident}, that of LeanPdf.app is {other}"

def check_texts(path):
    """The faults in the licence texts of a present bundle, as texts. Its other files are not looked at."""
    for pattern, folder, readme, texts in PRESENT:
        if m := pattern.fullmatch(path.name):
            break
    else:
        yield f"unknown name {path.name}"
        return
    top = folder or m[1]
    want = texts + [f"licences/{n}" for n in CORE_FILES] + ([readme] if readme else [])
    files = {}
    for full, kind, mode, _, _, data in entries(path):
        name = full.removeprefix(top + "/")
        if name == full or kind == "dir":
            continue
        if name in want:
            if name in files:
                yield f"{full}: twice in the archive"
            if kind != "file" or not mode & 0o004:
                yield f"{full}: not a file that everyone may read"
            files[name] = data
        elif name.startswith("licences/"):
            yield f"{full}: file not expected"
    for name in want:
        if name not in files:
            yield f"{top}/{name}: missing"
        elif not files[name].strip():
            yield f"{top}/{name}: empty"
        else:
            for words in WORDS.get(name, []):
                if words not in files[name]:
                    yield f"{top}/{name}: does not say {words.decode()}"
    for name, _, package, file in LICENCES:
        if package == HERE and files.get(f"licences/{name}", b"") not in (b"", (HERE / file).read_bytes()):
            yield f"{top}/licences/{name}: not our text"
    if readme and not (b"licences" in files.get(readme, b"") and b"GMP" in files.get(readme, b"")):
        yield f"{top}/{readme}: does not name the folder licences and GMP"

# ---- For the build scripts.
def put(path, text):
    path.write_bytes(text.replace(b"\r\n", b"\n"))

def own_texts(folder):
    """The faults of the folder HERE: a text missing, changed, or without a line in LICENCES or ORIGINS.json."""
    origins = json.loads((folder / "ORIGINS.json").read_text(encoding="utf-8"))
    listed = {file for _, _, package, file in LICENCES if package == HERE}
    there = {f.name for f in folder.iterdir()} - {"ORIGINS.json"}
    for name in sorted(listed | there | origins.keys()):
        if name not in there:
            yield f"{name}: missing"
        elif name not in listed:
            yield f"{name}: not in LICENCES"
        elif name not in origins:
            yield f"{name}: no origin"
        elif hashlib.sha256((folder / name).read_bytes()).hexdigest() != origins[name]["sha256"]:
            yield f"{name}: not the text of its origin"

def licences(lean, out, core=()):
    faults = list(own_texts(HERE))
    if faults:
        sys.exit("gtk_bundle.py: " + "; ".join(faults))
    origins = json.loads((HERE / "ORIGINS.json").read_text(encoding="utf-8"))
    packages = {p["name"].strip("«»"): p["rev"] for p in json.loads((ROOT / "lake-manifest.json").read_text(encoding="utf-8"))["packages"]}
    # `core`: the folders of jpeg2000 and jbig2, for a bundle whose programs contain nothing of lean-gtk. Its source is
    # there in every build (task 30.27), for the specs and proofs, and is neither read nor named here.
    folders = dict(zip(("jpeg2000", "jbig2"), map(Path, core)))
    assets = ROOT / ".lake/packages/lean-gtk/assets"
    known = {file for _, _, package, file in LICENCES if package == "lean-gtk"}
    # A new folder of lean-gtk's assets, or a new licence in one, must get its line above.
    for d in () if core else sorted(assets.iterdir()):
        if d.is_dir() and not any(f.startswith(f"assets/{d.name}/") for f in known):
            sys.exit(f"gtk_bundle.py: no licence is listed for lean-gtk's assets/{d.name}")
    for f in () if core else sorted(assets.rglob("*")):
        if re.search(r"licen[cs]e|copying|notice|ofl", f.name, re.I) and f"assets/{f.relative_to(assets).as_posix()}" not in known:
            sys.exit(f"gtk_bundle.py: lean-gtk has a licence that is not listed: {f}")
    release = (ROOT / "lean-toolchain").read_text().strip()
    out.mkdir(parents=True)
    lines = ["The licences of what is linked into the programs of this bundle, and the file that each is a copy of.",
             "LeanPDF's own licence is the file LICENSE beside this folder.", ""]
    for name, what, package, file in LICENCES:
        if core and package == "lean-gtk":
            continue
        folder = Path(lean) if package is None else HERE if package == HERE else \
            folders.get(package, ROOT / ".lake/packages" / package)
        source = folder / file
        if core and package is None and not source.is_file():
            # How complete VeriLib's copy of Lean is, is not known; a release must not stop for it (30.53).
            print(f"WARNING: gtk_bundle.py: no {source}: {name} is left out", file=sys.stderr)
            lines += [name, f"    {what}", f"    NOT IN THIS BUNDLE: the Lean of this build had no {file}; it is in the"
                      f" release {release}"]
            continue
        text = source.read_bytes()
        if not text.strip():
            sys.exit(f"gtk_bundle.py: {source} is empty")
        put(out / name, text)
        if package == HERE:
            o = origins[name]
            place = [o["url"], o.get("member"), "lines" in o and f"lines {o['lines']}"]
            origin = ", ".join(x for x in place if x) + f" (version {o['version']})"
        else:
            origin = f"{release}, {file}" if package is None else f"{package} at {packages[package][:12]}, {file}"
        lines += [name, f"    {what}", f"    from {origin}"]
    put(out / "SOURCES.txt", ("\n".join(lines) + "\n" + NOTES).encode())

def readme(template, out, programs):
    git = subprocess.run(["git", "-C", str(ROOT), "describe", "--always", "--dirty", "--abbrev=40", "--exclude", "*"],
                         capture_output=True, text=True)
    fill = {"COMMIT": git.stdout.strip() or "unknown"}
    if programs:
        found = [elf(Path(p).read_bytes()) for p in programs]
        fill["GLIBC"] = max((p["glibc"] for p in found), key=lambda v: tuple(map(int, v.split("."))))
        fill["CPU"] = next(n for n, c in LINUX_CPU.items() if c == found[0]["cpu"])
    text = Path(template).read_text(encoding="utf-8")
    for key, value in fill.items():
        text = text.replace(f"@{key}@", value)
    put(Path(out), text.encode())

def foreign_dlls(programs):
    return sorted({f"{Path(p).name}: {d}" for p in programs for d in pe(Path(p).read_bytes())["libs"]
                   if not WINDOWS_DLLS.fullmatch(d)})

# ---- The self-test: archives with one fault each.
def fake_pe(dlls, subsystem=2, late=(), cpu=0x8664, extra=b""):
    base, raw = 0x1000, 0x200
    first, second = 20 * (len(dlls) + 1), 32 * (len(late) + 1)
    names, body = b"", b""
    def name(d):
        nonlocal names
        rva = base + first + second + len(names)
        names += d.encode() + b"\0"
        return rva
    for d in dlls:
        body += struct.pack("<IIIII", 0, 0, 0, name(d), 0)
    body += bytes(20)
    for d in late:
        body += struct.pack("<II", 1, name(d)) + bytes(24)
    body += bytes(32) + names + extra
    dirs = [(0, 0)] * 16
    dirs[1] = (base, first)
    if late:
        dirs[13] = (base + first, second)
    opt = bytearray(112) + b"".join(struct.pack("<II", *d) for d in dirs)
    struct.pack_into("<H", opt, 0, 0x20B); struct.pack_into("<H", opt, 68, subsystem); struct.pack_into("<I", opt, 108, 16)
    head = bytearray(b"MZ".ljust(0x40, b"\0")); struct.pack_into("<I", head, 0x3C, 0x40)
    section = b".idata\0\0" + struct.pack("<IIII", len(body), base, len(body), raw) + bytes(16)
    out = bytes(head) + b"PE\0\0" + struct.pack("<HHIIIHH", cpu, 1, 0, 0, 0, len(opt), 0x22) + bytes(opt) + section
    return out.ljust(raw, b"\0") + body

def without_imports(data):
    """The same program for Windows with an empty place for its import tables."""
    out = bytearray(data)
    opt = struct.unpack_from("<I", data, 0x3C)[0] + 24
    for index in (1, 13):
        struct.pack_into("<II", out, opt + 112 + 8 * index, 0, 0)
    return bytes(out)

def fake_macho(libs, rpath=None, signed=True, minos=15, extra=b""):
    def named(cmd, head, text):
        body = head + text.encode() + b"\0"
        body += bytes(-(len(body) + 8) % 8)
        return struct.pack("<II", cmd, len(body) + 8) + body
    cmds = [named(0xC, struct.pack("<IIII", 24, 0, 0, 0), n) for n in libs]
    cmds.append(struct.pack("<IIIIII", 0x32, 24, 1, minos << 16, minos << 16, 0))
    if rpath:
        cmds.append(named(0x8000001C, struct.pack("<I", 12), rpath))
    if signed:
        cmds.append(struct.pack("<IIII", 0x1D, 16, 0, 0))
    return struct.pack("<IIIIIIII", 0xFEEDFACF, 0x0100000C, 0, 2, len(cmds), sum(map(len, cmds)), 0, 0) + b"".join(cmds) + extra

def write_archive(path, files, links=(), time=1700000000, late=None, extra=(), top=TOP):
    """files: path below the folder `top` -> (bytes, mode); extra: (full name, bytes)."""
    folders = {""} | {str(p) for f in files for p in Path(f).parents if str(p) != "."}
    if path.name.endswith(".zip"):
        with zipfile.ZipFile(path, "w") as z:
            def add(name, mode, data):
                i = zipfile.ZipInfo(name, (2023, 11, 14, 22, 13, 20))
                i.create_system, i.external_attr = 3, mode << 16
                z.writestr(i, data)
            for d in sorted(folders):
                add(f"{top}/{d}".rstrip("/") + "/", 0o040755, b"")
            for n, (data, mode) in sorted(files.items()):
                add(f"{top}/{n}", 0o100000 | mode, data)
            for n, to in links:
                add(f"{top}/{n}", 0o120755, to.encode())
            for n, data in extra:
                add(n, 0o100644, data)
        return
    with tarfile.open(path, "w:gz") as t:
        def add(name, mode, data=b"", kind=tarfile.REGTYPE, to=""):
            i = tarfile.TarInfo(name)
            i.mode, i.type, i.size, i.linkname = mode, kind, len(data), to
            i.mtime = time + (name == f"{top}/{late}")
            t.addfile(i, io.BytesIO(data))
        for d in sorted(folders):
            add(f"{top}/{d}".rstrip("/"), 0o755, kind=tarfile.DIRTYPE)
        for n, (data, mode) in sorted(files.items()):
            add(f"{top}/{n}", mode, data)
        for n, to in links:
            add(f"{top}/{n}", 0o777, kind=tarfile.SYMTYPE, to=to)
        for n, data in extra:
            add(n, 0o644, data)

def self_test():
    failed = 0
    with tempfile.TemporaryDirectory() as tmp:
        d = Path(tmp)
        def case(what, archive, files, want, by=check, **how):
            nonlocal failed
            write_archive(d / archive, files, **how)
            found = list(by(d / archive))
            good = not found if want is None else len(found) >= 1 and any(want in f for f in found)
            failed += not good
            print(("ok      " if good else "FAILED  ") + f"{archive.split('-')[2].split('.')[0]}: {what}: " +
                  ("; ".join(found) or "no fault"))
        def tree(system, programs):
            out = {n: (b"text of " + n.encode(), 0o755 if x else 0o644) for n, x in expected(system).items()}
            return out | {n: (data, 0o755) for n, data in zip(PROGRAMS[system], programs)}

        texts = {f.name: f.read_bytes() for f in HERE.iterdir()}
        def folder(what, files, want):
            nonlocal failed
            one = Path(tempfile.mkdtemp(dir=d))
            for n, data in files.items():
                (one / n).write_bytes(data)
            found = list(own_texts(one))
            good = found == ([want] if want else [])
            failed += not good
            print(("ok      " if good else "FAILED  ") + f"licences: {what}: " + ("; ".join(found) or "no fault"))
        folder("as they should be", texts, None)
        folder("a text less", {n: t for n, t in texts.items() if n != "libuv.txt"}, "libuv.txt: missing")
        folder("a word changed", texts | {"gmp.txt": texts["gmp.txt"].replace(b"either", b"neither", 1)},
               "gmp.txt: not the text of its origin")
        folder("a text more", texts | {"other.txt": b"x"}, "other.txt: not in LICENCES")

        # The present bundles: each as it should be, and with each of its texts missing.
        for a in ["LeanPDF-linux-aarch64.tar.gz", "LeanPDF-windows-x86_64.zip", "LeanPDF-macos-arm64.zip",
                  "LeanPDF-inspect-v1-linux-x86_64.tar.gz"]:
            _, top, readme, names = next(p for p in PRESENT if p[0].fullmatch(a))
            top = top or a.removesuffix(".tar.gz")
            good = {n: (b"\n".join(WORDS.get(n, [b"text"])), 0o644) for n in names + [f"licences/{n}" for n in CORE_FILES]}
            good |= {f"licences/{n}": (texts[n], 0o644) for n in CORE_FILES if n in texts}
            if readme:
                good[readme] = (b"licences/ has the texts, among them those of GMP", 0o644)
            def present(what, files, want, **how):
                case(f"{what} ({a})", a, files, want, by=check_texts, top=top, **how)
            present("as it should be", good, None)
            for n in good:
                present(f"without {n}", {m: f for m, f in good.items() if m != n}, f"{top}/{n}: missing")
            for n in sorted(good.keys() & WORDS.keys()):
                for words in WORDS[n]:
                    present(f"{n} without {words.decode()}", good | {n: (good[n][0].replace(words, b"x"), 0o644)},
                            f"{n}: does not say {words.decode()}")
            present("an empty text", good | {"LICENSE-jbig2.txt": (b"\n", 0o644)}, "empty")
            present("another text", good | {"licences/gmp.txt": (b"text", 0o644)}, "not our text")
            present("the wrong file", good | {"licences/lean.txt": (b"text", 0o644)}, "does not say Apache")
            present("a text of lean-gtk", good | {"licences/lean-gtk.txt": (b"text", 0o644)}, "file not expected")
            present("a link", {n: f for n, f in good.items() if n != "LICENSE"}, "not a file",
                    links=[("LICENSE", "/etc/passwd")])
            if readme:
                present("a README without GMP", good | {readme: (b"licences/", 0o644)}, "GMP")

        # `licences --core` with a Lean that has no LICENSES, as may be at VeriLib: a warning, and the check sees it.
        lean = d / "lean"
        lean.mkdir()
        (lean / "LICENSE").write_bytes(b"Apache License")
        licences(lean, d / "core", (lean, lean))
        made = {f.name for f in (d / "core").iterdir()}
        good = made == set(CORE_FILES) - {"lean-third-party.txt"} \
            and b"NOT IN THIS BUNDLE" in (d / "core/SOURCES.txt").read_bytes()
        failed += not good
        print(("ok      " if good else "FAILED  ") + "licences: --core without Lean's LICENSES: the others are there")

        a, dlls = "LeanPDF-gtk-windows-x86_64.zip", ["KERNEL32.dll", "api-ms-win-crt-heap-l1-1-0.dll"]
        good = tree("windows", [fake_pe(dlls), fake_pe(dlls, 3)])
        def viewer(data):
            return good | {"LeanPDF-gtk.exe": (data, 0o755)}
        case("as it should be", a, good, None)
        case("a DLL that Windows does not have", a, viewer(fake_pe(dlls + ["libc++.dll"])), "libc++.dll")
        case("the same among the late imports", a, viewer(fake_pe(dlls, late=["tk90.dll"])), "needs tk90.dll")
        case("a console window", a, viewer(fake_pe(dlls, 3)), "console")
        case("another CPU", a, viewer(fake_pe(dlls, cpu=0xAA64)), "not for x86_64")
        case("not a program", a, viewer(b"MZ"), "damaged")
        case("a DLL packed", a, good | {"tcl90.dll": (b"x", 0o755)}, "a file of Tcl or Tk")
        case("a licence text less", a, {n: f for n, f in good.items() if n != "licences/mimalloc.txt"},
             "licences/mimalloc.txt: missing")
        case("a link", a, good, "link", links=[("README", "README.txt")])
        case("a file outside", a, good, "not expected", extra=[("../x", b"x")])
        case("a function of Tk", a, viewer(fake_pe(dlls, extra=b"\0Tk_MainEx\0")), "Tk_MainEx")

        a, own = "LeanPDF-gtk-macos-arm64.zip", ["/usr/lib/libSystem.B.dylib"]
        good = tree("macos", [fake_macho(own), fake_macho(own)])
        plist = "LeanPdfGtk.app/Contents/Info.plist"
        def ident(name):
            return {plist: (plistlib.dumps({"CFBundleIdentifier": name}), 0o644)}
        good |= ident("org.baif.leanpdf.gtk")
        def viewer(data):
            return good | {PROGRAMS["macos"][0]: (data, 0o755)}
        case("as it should be", a, good, None)
        case("the identifier of the other app", a, good | ident("org.baif.leanpdf"), "that of LeanPdf.app")
        case("a library of Homebrew", a, viewer(fake_macho(own + ["/opt/homebrew/lib/libgmp.dylib"])), "homebrew")
        case("a search path", a, viewer(fake_macho(own, "/Users/me/lib")), "/Users/me/lib")
        case("no signature", a, viewer(fake_macho(own, signed=False)), "not signed")
        case("a newer macOS", a, viewer(fake_macho(own, minos=26)), "macOS 26.0")
        case("the signature's list is missing", a,
             {n: f for n, f in good.items() if "CodeResources" not in n}, "missing")

        if not (sys.platform == "linux" and shutil.which("cc") and shutil.which("readelf")):
            print("NOT RUN linux: needs Linux, cc and readelf")
            return failed
        import platform
        cpu = platform.machine()
        a = f"LeanPDF-gtk-linux-{cpu}.tar.gz"
        (d / "x.c").write_text("int x(void) { return 1; }")
        (d / "m.c").write_text('int x(void); const char *volatile s = TEXT; int main(void) { return s[0] == 1; }')
        def cc(*args):
            subprocess.run(["cc", *args], check=True, cwd=d)
        cc("-shared", "-Wl,-soname,libX11.so.6", "-o", "libX11.so.6", "x.c")
        def program(*flags, text="LeanPDF"):
            cc("-o", "m", f'-DTEXT="{text}"', "m.c", *flags)
            return (d / "m").read_bytes()
        plain = program()
        good = tree("linux", [plain, plain])
        good["README.txt"] = (f"Needs glibc {elf(plain)['glibc']} or later.".encode(), 0o644)
        def viewer(data):
            return good | {"bin/viewer-gtk": (data, 0o755)}
        case("as it should be", a, good, None)
        case("a library of X", a, viewer(program("-Wl,--no-as-needed", "./libX11.so.6")), "libX11.so.6")
        case("a search path", a, viewer(program("-Wl,-rpath,/home/me/lib")), "/home/me/lib")
        case("the name of Tcl's library", a, viewer(program(text="libtcl9.0.so")), "libtcl9")
        case("another glibc in the README", a, good | {"README.txt": (b"Needs glibc 2.1 or later.", 0o644)}, "glibc")
        case("another CPU", a.replace(cpu, "x86_64" if cpu != "x86_64" else "aarch64"), good, "not for")
        case("a file more", a, good | {"bin/viewer": (b"x", 0o755)}, "bin/viewer: file not expected")
        case("a file less", a, {n: f for n, f in good.items() if n != "licences/lean.txt"}, "licences/lean.txt: missing")
        case("a file that everyone may write", a, good | {"LICENSE": (b"x", 0o666)}, "mode 666")
        case("a program that runs as its owner", a, viewer(plain) | {"bin/worker": (plain, 0o4755)}, "mode 4755")
        case("a link out of the folder", a, good, "link", links=[("lib", "/usr/lib")])
        case("two times", a, good, "different times", late="LICENSE")
        case("a file twice", a, good, "twice", extra=[(f"{TOP}/LICENSE", b"x")])
        case("a file type in the menu entry", a,
             good | {"leanpdf-gtk.desktop": (b"[Desktop Entry]\nMimeType=application/pdf;\n", 0o644)}, "file type")
        case("a README with a gap", a, good | {"README.txt": (good["README.txt"][0] + b" @COMMIT@", 0o644)}, "filled in")
    return failed

def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="what", required=True)
    p = sub.add_parser("licences"); p.add_argument("--lean", required=True); p.add_argument("out", type=Path)
    p.add_argument("--core", nargs=2, default=(), metavar=("JPEG2000", "JBIG2"))
    p = sub.add_parser("readme"); p.add_argument("template"); p.add_argument("out"); p.add_argument("programs", nargs="*")
    p = sub.add_parser("dlls"); p.add_argument("programs", nargs="+")
    p = sub.add_parser("check"); p.add_argument("archive", type=Path); p.add_argument("--same", type=Path)
    p = sub.add_parser("check-texts"); p.add_argument("archive", type=Path)
    sub.add_parser("self-test")
    a = ap.parse_args()
    if a.what == "licences":
        licences(a.lean, a.out, a.core)
    elif a.what == "readme":
        readme(a.template, a.out, a.programs)
    elif a.what == "dlls":
        found = foreign_dlls(a.programs)
        print("\n".join(found), end="\n" if found else "")
        return 1 if found else 0
    elif a.what == "self-test":
        failed = self_test()
        print(f"self-test: {failed} failed" if failed else "self-test: passed")
        return 1 if failed else 0
    else:
        texts = a.what == "check-texts"
        faults = list((check_texts if texts else check)(a.archive))
        if not texts and a.same and a.archive.read_bytes() != a.same.read_bytes():
            faults.append(f"differs from {a.same}")
        for f in faults:
            print(f"FAILED  {f}")
        if not faults:
            print(f"ok      {a.archive}" + (": the licence texts" if texts else f", the same as {a.same}" if a.same else ""))
        return 1 if faults else 0

if __name__ == "__main__":
    sys.exit(main())
