#!/usr/bin/env python3
"""Capability scan of the built binaries and the macOS plists (task 17.7, Plan.md §6 Phase 17).

The Phase 17 theorems (`no_camera`, `no_microphone`, `no_network`, ...) cover the Lean
programs through the reference monitor. They say nothing about code the monitor never sees:
C shims, the Swift/AppKit shell, the Lean runtime as linked, and the OS-facing bundle
metadata. This script is the enforced (CI) complement for those layers. It fails (exit 1)
when a built binary or a macOS plist/entitlements file shows a camera, microphone or network
capability that *our* code uses, and it prints a SKIP line and exits 0 when a binary or a
tool is missing (unless `--require` names it).

Usage (from anywhere; Python standard library only):

    python3 -I SRC/TOOLS/capability-scan.py                 # scan what is built, plists always
    python3 -I SRC/TOOLS/capability-scan.py --require viewer --require worker   # CI, Linux
    python3 -I SRC/TOOLS/capability-scan.py --require worker --require app      # CI, macOS
    python3 -I SRC/TOOLS/capability-scan.py --require viewer-gtk   # built with -Kgtk=true
    python3 -I SRC/TOOLS/capability-scan.py --require viewer-gtk-win --require worker   # CI, Windows
    python3 -I SRC/TOOLS/capability-scan.py --self-test     # planted violations must be caught

What is scanned
---------------
* Linux: `.lake/build/bin/viewer` (Tk shell) and `.lake/build/bin/worker` (ELF), when built.
* Linux, when built (option `gtk`): `.lake/build/bin/viewer-gtk`, the lean-gtk viewer; see below.
* macOS: `.lake/build/bin/worker`, and `SRC/NATIVE/macos/build/LeanPdf.app` (every Mach-O file under
  `Contents/MacOS`, `Contents/Helpers`, `Contents/Frameworks`), when built.
* Windows: `.lake/build/bin/viewer-gtk-win.exe` and `worker.exe`, when built; see below.
* Always: every `*.plist` and `*.entitlements` under `SRC/NATIVE/macos/` (not `SRC/NATIVE/macos/build/`), plus the
  built bundle's `Contents/Info.plist` and, where `codesign` exists, the app's signed
  entitlements.

Why not just grep the final binary for `socket`
-----------------------------------------------
Lean links its runtime statically: `libleanrt.a`, `libuv.a`, `libStd.a`, `libInit.a`. Every
Lean executable therefore contains the runtime's TCP/UDP/DNS bindings (`lean_uv_tcp_*`,
`lean_uv_udp_*`, `lean_uv_dns_*`, measured: 45 such functions in both `viewer` and `worker`,
2026-12-10) and imports `socket`, `connect`, `bind`, `listen`, `accept4`, `socketpair` from
libc for libuv. Their mere presence says nothing about whether our code can reach them; a
check on presence would fail every Lean binary. The check is therefore about *references
from our code*, established in two independent ways:

1. Object level (exact; needs Lake's link inputs). Lake writes the link command of every
   executable to `.lake/build/bin/<exe>.rsp`; the object files it names (`*.c.o.export`
   compiled from our Lean modules and imports from `jpeg2000` and `jbig2`, and our C shims
   `SRC/NATIVE/c/tk_shim.o` / `SRC/NATIVE/c/worker_sandbox.o`) are exactly the code we contribute; the toolchain
   enters only as `-l` libraries. For the macOS app the same role is played by
   `.lake/build/lib/libleanpdfffi.a` (the C API's Lean closure) and
   `SRC/NATIVE/macos/build/leanpdf_{core,view,marks,select}.o`. The *undefined* symbols of each of
   these objects (`nm -u`) are what that object calls or takes the address of. Any match
   of the forbidden list below fails, naming object and symbol.
2. Call-site level (works on the final binary alone, which is what the Swift app needs,
   since `swiftc` keeps no object files). The binary is disassembled (`objdump -d`;
   `otool -tV` on macOS); every direct call or branch to a forbidden network function
   (the libc socket API, `lean_uv_tcp_*` and friends, Lean's
   `Std.Net`/`Std.Async.TCP|UDP|DNS`/`Std.Internal.UV.TCP|UDP|DNS` functions) is attributed
   to its enclosing function. The site is accepted only when that function is *defined by
   the Lean toolchain's static libraries* (`<lean prefix>/lib/lean/*.a`, `<prefix>/lib/*.a`:
   provenance, not name guessing) and not by one of our objects. A call from anything else
   (our Lean code, whose symbols carry the `lp_<package>_` prefix, our C, Swift functions
   `$s...`, ObjC methods) fails. A forbidden libc import with no direct call anywhere
   fails too ("unattributed") unless the toolchain's libraries themselves reference it:
   libuv takes `getpeername` by address (a GOT entry, no call instruction); address-taking
   by our objects is what check 1 sees. Calls made inside *dynamically linked* toolkit libraries (libtcl,
   libtk, libX11's socket to the X server, AppKit) are not in our binary and are not
   attributed to us: those are trusted toolkits (SRC/DOC/safety.md §4); the Tcl level is
   guarded by `tclStream_safe` (17.6).

On top of that, for every scanned binary:

3. Linked libraries: ELF `DT_NEEDED` (`readelf -d`) and Mach-O load commands (`otool -L`)
   must name no capture, audio, network or web library/framework (AVFoundation, AVFAudio,
   CoreMedia, CoreMediaIO, CoreAudio, AudioToolbox, AudioUnit, ScreenCaptureKit, Network,
   CFNetwork, NetworkExtension, WebKit; libcurl, libasound, libpulse, libpipewire, libv4l2,
   libgstreamer, libwebkit, libsoup, libresolv, ... see LINUX_LIBS / MACOS_LIBS).
4. API symbols anywhere in the binary's symbol tables (`nm`, `nm -D`): capture and
   high-level network APIs that no runtime uses, so any occurrence is ours: AVCapture*,
   AVAudioRecorder, AVAudioEngine/AVAudioInputNode, `requestAccessForMediaType`, CoreAudio
   input (`AudioDeviceCreateIOProcID`, `AudioComponentFindNext`, `AudioUnit*`, the HAL
   output unit name), `CMIO*`, `URLSession`/`NSURLSession`/`NSURLConnection`,
   Network.framework (`nw_*`, `NWConnection`/`NWListener`/...), `CFSocket*`/`CFHost*`/
   `CFStreamCreatePairWithSocket*`, `WKWebView`.
5. Raw strings: the same distinctive class/selector/function names as bytes in the file,
   which catches dynamic lookups (`NSClassFromString("AVCaptureDevice")`, ObjC selector
   tables, `dlsym`) that leave no symbol.

The lean-gtk viewer (task 30.8, ledger Decision D30 (2))
--------------------------------------------------------
`viewer-gtk` speaks the X11 protocol itself, so one of our objects has to open a socket: lean-gtk's
transport `lgtk_posix.o`. `GTK_SITES` lists the functions of lean-gtk's C objects that may call the
socket API, each with the calls it may make; everything else is judged as in the other binaries:

* `lgtk_connect` (`socket`, `connect`) and `lgtk_pair` (`socketpair`) in `lgtk_posix.o`. The first knows
  no address family but `AF_UNIX`, and `Run/Display.lean` gives it the path of a local display.
  On macOS both also call `setsockopt`, for `SO_NOSIGPIPE` on the descriptor that they just made.
* `lgtk_shm_send` (`sendmsg`) in `lgtk_shm.o`: it hands the descriptor of a block of shared memory to
  the display server over the socket that is already open. It opens nothing. D30 (2) speaks of one
  transport object; this one call is the exception.
* Lake links every C object of lean-gtk, its Wayland transport included (`lgtk_wl*.o`: `socket`,
  `connect`, `sendmsg`, `recvmsg`). The linker drops what nothing refers to. Such an object passes only
  when none of its functions is in the binary.
* Our own C there is `file_mode.o` (task 30.14b: `stat`, `chmod`, `access`). It has no entry in
  `GTK_SITES`, so any socket call in it is refused.

The programs for Windows (task 30.17a)
--------------------------------------
A PE file (`worker.exe`, `viewer-gtk-win.exe`) gets the same checks with `llvm-nm` and `llvm-objdump`, found
in `$LEANPDF_CLANG64/bin` or on the path. What is different there:

* An imported function appears as `__imp_name` and, where it is called without `dllimport`, through a small
  function `name` of the import library that only jumps there. Such a jump is not a call of our own.
* Our own C in `viewer-gtk-win.exe` is `file_win.o` (task 30.17b: names, rights and the replacing of files,
  and `ShellExecuteExW` with a web address; 30.17c: messages, and `CreateProcessA` for Lean's runtime). No socket call in it passes.
* No exception for a transport: lean-gtk's window on Windows needs no socket. An object of lean-gtk that refers
  to one passes only when the linker dropped it, and none of its sound shim (`lgtk_wasapi*`) may be in the
  binary.
* The socket library `ws2_32.dll` is linked by every Lean program (libuv), so its presence says nothing; the
  call sites do. The DLLs of WinHTTP, WinINet, sound and Media Foundation may neither be linked nor named
  among the bytes (for `LoadLibrary`), nor may the class id with which COM hands out sound devices.

The plist check fails on the usage descriptions `NSCameraUsageDescription`,
`NSMicrophoneUsageDescription`, `NSLocalNetworkUsageDescription`, `NSBonjourServices`, and
on the entitlements `com.apple.security.device.camera`, `.device.audio-input`,
`.device.microphone`, `.network.client`, `.network.server` (unless explicitly false).

Limits (stated, not hidden): the object-level check sees what an object references, not
what is reachable (stricter); a C shim could issue a raw `syscall(SYS_socket, ...)` with no
symbol (the worker's seccomp filter forbids it at run time; the viewer's C shim is
reviewed); on Linux, device capture through `open("/dev/video0")` is a file open, which the
reference monitor's file theorems cover for Lean code. macOS cannot be built on the Linux
development machine; the Mach-O paths are exercised there only through `--self-test` with
synthetic tool output, and for real in the `macos` CI job.
"""

from __future__ import annotations

import argparse
import os
import plistlib
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

# ---------------------------------------------------------------------------------------
# Forbidden names (matched against symbol names with the Mach-O leading `_` and any ELF
# `@VERSION` suffix removed).

CAPTURE = re.compile(
    r"AVCapture|AVAudioRecorder|AVAudioEngine|AVAudioInputNode|AVAudioSession"
    r"|requestAccessForMediaType|AUAudioUnit|kAudioUnitSubType_HALOutput"
    r"|^AudioDeviceCreateIOProcID|^AudioDeviceAddIOProc|^AudioDeviceStart"
    r"|^AudioComponentFindNext|^AudioComponentInstanceNew|^AudioUnit[A-Z]"
    r"|^AudioOutputUnitStart|^AudioQueueNewInput|^CMIO|^SCStream|SCShareableContent"
    r"|^CGDisplayStream")

NETAPI = re.compile(
    r"URLSession|NSURLConnection|NSURLDownload|NSNetService|getStreamsToHost"
    r"|NWConnection|NWListener|NWBrowser|NWPathMonitor|NWEndpoint|^nw_[a-z]"
    r"|^CFSocket|^CFStreamCreatePairWithSocket|^CFHost|^CFNetwork|^CFHTTPMessage"
    r"|WKWebView|^OBJC_CLASS_\$_WebView$|^curl_easy|^curl_multi")

BSD = re.compile(
    r"^(socket|socketpair|connect|connectx|bind|listen|accept|accept4|shutdown"
    r"|getaddrinfo|getnameinfo|gethostbyname2?(_r)?|gethostbyaddr(_r)?|getservbyname(_r)?"
    r"|res_n?(query|search|send|init)|__res_\w+"
    r"|sendto|recvfrom|sendmsg|recvmsg|sendmmsg|recvmmsg"
    r"|setsockopt|getsockopt|getpeername|getsockname)$")

# Lean's network bindings: the runtime externs, the Std modules' functions (`l_Std_...`,
# also inside our specialisations `lp_<pkg>_..._Std_Net_...`) and the module initialisers
# our modules call when they import a network module or an umbrella that contains one.
LEANNET = re.compile(
    r"^lean_uv_(tcp|udp|dns|interface)_"
    r"|Std_(Net|Async_(TCP|UDP|DNS)|Internal_UV_(TCP|UDP|DNS)"
    r"|Internal_IO_Async_(TCP|UDP|DNS)|Internal_Async_(TCP|UDP|DNS))(_|$)"
    r"|^initialize_Std(_Async|_Internal_UV|_Internal_Async|_Net)?$")

# Byte strings whose presence in a binary means our code names the API (dynamic lookups
# included). Distinctive names only: never `socket`, which the Tcl guard lists as data.
RAW_STRINGS = [b"AVCaptureDevice", b"AVCaptureSession", b"AVAudioRecorder",
               b"AVAudioEngine", b"requestAccessForMediaType", b"AudioDeviceCreateIOProcID",
               b"AudioComponentFindNext", b"CMIOObject", b"NSURLSession",
               b"NSURLConnection", b"NWConnection", b"nw_connection_create",
               b"CFSocketCreate", b"CFStreamCreatePairWithSocket", b"WKWebView"]

LINUX_LIBS = re.compile(
    r"^lib(curl|ssl|crypto|gnutls|nss3|soup|webkit|javascriptcoregtk|resolv|asound|pulse"
    r"|pipewire|jack|portaudio|v4l|gstreamer|avdevice|avformat|SDL|openal|camera|spa"
    r"|zmq|microhttpd|websockets)")

MACOS_LIBS = re.compile(
    r"/(AVFoundation|AVFAudio|AVKit|AVRouting|CoreMedia|CoreMediaIO|CoreAudio|CoreAudioKit"
    r"|AudioToolbox|AudioUnit|ScreenCaptureKit|Speech|Network|CFNetwork|NetworkExtension"
    r"|MultipeerConnectivity|WebKit)\.framework/|/libcurl[.\d]*\.dylib|/libresolv[.\d]*\.dylib")

# Windows: functions beyond the socket names of `BSD`, DLLs, and what may not stand among the bytes.
WINAPI = re.compile(
    r"^(WSA[A-Z]\w+|closesocket|ioctlsocket|GetAddrInfo(Ex)?[AW]|GetNameInfoW|AcceptEx|TransmitFile|ConnectEx"
    r"|Dns(Query|ServiceBrowse|ServiceRegister)\w*)$")
WINMEDIA = re.compile(
    r"^(WinHttp[A-Z]\w+|Internet(Open|Connect|ReadFile|WriteFile)\w*|Http(Open|Send)Request\w*|URLDownload\w+"
    r"|URLOpen\w*Stream\w*|waveIn[A-Z]\w+|midiIn[A-Z]\w+|mciSend\w+|capCreateCaptureWindow\w*"
    r"|DirectSoundCapture\w+|ActivateAudioInterfaceAsync|MF(CreateDeviceSource\w*|EnumDeviceSources\w*|Startup)"
    r"|CLSID_MMDeviceEnumerator|IID_IAudioCaptureClient)$")
WINDOWS_DLLS = ["winhttp", "wininet", "urlmon", "winmm", "mmdevapi", "audioses", "avrt", "dsound", "avicap32",
                "msvfw32", "mfplat", "mfreadwrite", "mf", "mfcore", "dnsapi", "webservices", "websocket",
                "libcurl"]
MM_DEVICE_ENUMERATOR = bytes.fromhex("9503debc2fe57c468e3dc4579291692e")  # {BCDE0395-E52F-467C-8E3D-...}

# The lean-gtk viewer only: C object of lean-gtk -> function -> the socket calls it may make.
GTK_SITES = {"lgtk_posix.o": {"lgtk_connect": {"socket", "connect"}, "lgtk_pair": {"socketpair"}},
             "lgtk_shm.o": {"lgtk_shm_send": {"sendmsg"}}}
if sys.platform == "darwin":  # SO_NOSIGPIPE on the same descriptors; Linux has a flag for it
    for _calls in GTK_SITES["lgtk_posix.o"].values():
        _calls.add("setsockopt")

PLIST_KEYS = {"NSCameraUsageDescription": "camera", "NSMicrophoneUsageDescription": "microphone",
              "NSLocalNetworkUsageDescription": "network", "NSBonjourServices": "network"}
ENTITLEMENTS = {"com.apple.security.device.camera": "camera",
                "com.apple.security.device.audio-input": "microphone",
                "com.apple.security.device.microphone": "microphone",
                "com.apple.security.network.client": "network",
                "com.apple.security.network.server": "network"}


def classify(name: str, *, lean: bool = True, bsd: bool = True) -> str | None:
    """The capability a (normalised) symbol name stands for, or None."""
    if CAPTURE.search(name):
        return "camera/microphone API"
    if NETAPI.search(name):
        return "network API"
    if bsd and BSD.match(name):
        return "network: libc socket API"
    if lean and LEANNET.search(name):
        return "network: Lean TCP/UDP/DNS binding"
    return None


def norm(name: str, macho: bool) -> str:
    """Drop an ELF symbol version (`socket@GLIBC_2.17`, `@plt`) and the Mach-O `_` prefix."""
    name = name.split("@", 1)[0]
    if macho and name.startswith("_"):
        name = name[1:]
    return name


# ---------------------------------------------------------------------------------------
# Reporting

class Report:
    """Collects OK / SKIP / FAIL lines; `failed` decides the exit code."""

    def __init__(self, quiet: bool = False) -> None:
        self.failed = 0
        self.quiet = quiet

    def ok(self, msg: str) -> None:
        if not self.quiet:
            print(f"OK    {msg}")

    def skip(self, msg: str) -> None:
        if not self.quiet:
            print(f"SKIP  {msg}")

    def fail(self, msg: str) -> None:
        self.failed += 1
        if not self.quiet:
            print(f"FAIL  {msg}")


class ToolError(Exception):
    """An external tool exists but failed: the scan cannot vouch for the file."""


def run(cmd: list[str], cwd: Path | None = None) -> str:
    try:
        p = subprocess.run(cmd, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           text=True, errors="replace")
    except OSError as e:
        raise ToolError(f"{cmd[0]}: {e}") from e
    if p.returncode != 0:
        raise ToolError(f"{' '.join(cmd[:3])} ...: exit {p.returncode}: {p.stderr.strip()[:300]}")
    return p.stdout


def file_kind(path: Path) -> str | None:
    """'elf', 'macho', 'pe', 'ar' or None, from the magic bytes."""
    try:
        with open(path, "rb") as f:
            head = f.read(8)
    except OSError:
        return None
    if head.startswith(b"\x7fELF"):
        return "elf"
    if head[:4] in (b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xfe\xed\xfa\xcf",
                    b"\xfe\xed\xfa\xce", b"\xca\xfe\xba\xbe", b"\xbe\xba\xfe\xca"):
        return "macho"
    if head.startswith(b"!<arch>\n"):
        return "ar"
    if head.startswith(b"MZ"):
        return "pe"
    return None


# ---------------------------------------------------------------------------------------
# Parsers of tool output (pure; the self-test feeds them synthetic text)

NM_LINE = re.compile(r"^\s*(?:[0-9a-fA-F]{8,16}\s+)?([A-Za-z?-])\s+(\S.*)$")


def parse_nm(text: str) -> list[tuple[str, str, str]]:
    """`nm` output (GNU, llvm or Apple) as (member, type, name); member is the last header
    line (`file.o:` / `lib.a(file.o):`), '' when there is none; type '' when nm printed
    names only (Apple `nm -u`)."""
    out: list[tuple[str, str, str]] = []
    member = ""
    for line in text.splitlines():
        if not line.strip():
            continue
        m = NM_LINE.match(line)
        if m:
            out.append((member, m.group(1), m.group(2).strip()))
        elif line.rstrip().endswith(":") and not line[:1].isspace():
            member = line.rstrip()[:-1]
        else:
            out.append((member, "", line.strip()))
    return out


def parse_needed(text: str) -> list[str]:
    """`readelf -d` output: the DT_NEEDED sonames."""
    return re.findall(r"\(NEEDED\)\s+Shared library: \[([^\]]+)\]", text)


def parse_otool_l(text: str) -> list[str]:
    """`otool -L` output: the load-command paths (first line is the file itself)."""
    return [ln.strip().split(" (", 1)[0] for ln in text.splitlines()
            if ln[:1] in ("\t", " ") and ln.strip()]


def parse_dlls(text: str) -> list[str]:
    """`llvm-objdump -p` output of a PE file: the DLLs it imports from."""
    return re.findall(r"^\s*DLL Name:\s*(\S+)", text, re.M)


# `callq *0x1750(%rip)  # 0x1423ab068 <__imp_socket>`, or a load of the address into a register.
PE_IMPORT = re.compile(r"<__imp_([^<>+]+)>\s*$")


def parse_disasm_pe(lines) -> dict[str, set[str]]:
    """The lines of `llvm-objdump -d` of a PE file as {function: {enclosing function}}, `__imp_` left out.
    The import library's own jump to a function (`<socket>: jmpq *...<__imp_socket>`) does not count."""
    refs: dict[str, set[str]] = {}
    fn = "?"
    for line in lines:
        m = DIS_HEADER.match(line)
        if m:
            fn = m.group(1)
            continue
        m = PE_IMPORT.search(line) or DIS_REF[0].search(line)
        if m and m.group(1) != fn:
            refs.setdefault(m.group(1).removeprefix("__imp_"), set()).add(fn)
    return refs


DIS_HEADER = re.compile(r"^[0-9a-fA-F]+ <(.+)>:\s*$")          # objdump: `0000 <fn>:`
OTOOL_HEADER = re.compile(r"^([^\s(][^\t]*):\s*$")             # otool -tV: `_fn:`
# Only branches and calls to a symbol's start count: an `adrp`/`lea` operand is printed as
# the nearest preceding symbol plus an offset, which names an unrelated function.
DIS_REF = [re.compile(r"\s(?:bl|b|b\.\w+|cbn?z|tbn?z|call\w*|jmp\w*|j[a-z]{1,3})\s+(?:0x)?[0-9a-fA-F]+"
                      r"\s+<([^<>+]+)>\s*$"),                   # `bl 1234 <socket@plt>`
           re.compile(r"symbol stub for:\s*(\S+)"),             # otool / objdump --macho
           re.compile(r"^\s*[0-9a-fA-F]+\s+(?:bl|b|blr|br|call\w*|jmp\w*)\s+([_A-Za-z$][\w$.]*)\s*$")]


def parse_disasm(text: str, macho: bool) -> dict[str, set[str]]:
    """Disassembly (objdump -d, objdump --macho -d, otool -tV) as
    {referenced symbol (normalised): {enclosing function (normalised)}}."""
    refs: dict[str, set[str]] = {}
    fn = "?"
    for line in text.splitlines():
        m = DIS_HEADER.match(line)
        if m:
            fn = norm(m.group(1), macho)
            continue
        if not line[:1].isspace() and not re.match(r"^[0-9a-fA-F]+\s", line):
            m = OTOOL_HEADER.match(line)
            if m:
                fn = norm(m.group(1), macho)
                continue
        for rx in DIS_REF:
            m = rx.search(line)
            if m:
                refs.setdefault(norm(m.group(1), macho), set()).add(fn)
                break
    return refs


def parse_rsp(text: str, root: Path) -> list[Path]:
    """Lake's `<exe>.rsp` link command: the object files and project archives it names."""
    objs = []
    for tok in shlex.split(text):
        if tok.startswith("-"):
            continue
        if re.search(r"\.o(\.export|\.noexport)?$|\.a$", tok):
            p = Path(tok)
            p = p if p.is_absolute() else root / p
            objs.append(p)
    return objs


# ---------------------------------------------------------------------------------------
# Checks (pure parts)

def object_findings(nm_undef: list[tuple[str, str, str]], macho: bool) -> list[tuple[str, str, str]]:
    """(member, symbol, capability) for every forbidden undefined symbol."""
    out = []
    for member, typ, name in nm_undef:
        if typ and typ not in ("U", "u", "w", "v"):
            continue
        n = norm(name, macho)
        cap = classify(n)
        if cap:
            out.append((member, n, cap))
    return out


def is_gtk_object(path: Path) -> bool:
    """A C object that lean-gtk's own package built."""
    return path.parts[-5:-1] == ("lean-gtk", ".lake", "build", "c")


def gtk_object_findings(name: str, defined: set[str], found: list[tuple[str, str, str]],
                        in_binary: set[str]) -> list[tuple[str, str, str]]:
    """What is left of the findings of lean-gtk's C object `name` in the lean-gtk viewer: a listed
    object may refer to its listed calls, another one to nothing unless the linker dropped it
    (`defined`: its global functions, `in_binary`: the symbols of the binary)."""
    if name in GTK_SITES:
        may = set().union(*GTK_SITES[name].values())
        return [f for f in found if f[1] not in may]
    dropped = bool(in_binary) and bool(defined) and not (defined & in_binary)
    return [] if dropped else found


def callsite_findings(refs: dict[str, set[str]], imports: set[str], toolchain: set[str],
                      ours: set[str], tc_undef: set[str] | None = None,
                      sites: dict[str, set[str]] | None = None) -> list[str]:
    """Messages for network references from functions that are not the toolchain's, and
    for forbidden imports with no attributable direct reference that the toolchain's
    libraries do not reference either (`tc_undef`: their undefined symbols). libuv takes
    `getpeername`/`getsockname` by address (a GOT entry, no call instruction), so such an
    import is explained by the runtime; our objects' own address-taking is caught by the
    object-level check, and a Swift call is a direct `bl` to the stub, attributed above.
    `sites`: functions of our objects that may make the calls listed for them (`GTK_SITES`)."""
    msgs = []
    for target, callers in sorted(refs.items()):
        if not (BSD.match(target) or LEANNET.search(target)):
            continue
        bad = sorted(c for c in callers if (c in ours or c not in toolchain)
                     and target not in (sites or {}).get(c, ()))
        if bad:
            shown = ", ".join(bad[:4]) + (f" (+{len(bad) - 4} more)" if len(bad) > 4 else "")
            msgs.append(f"{target} is referenced by our code: {shown}")
    for imp in sorted(imports):
        if BSD.match(imp) and imp not in refs and imp not in (tc_undef or set()):
            msgs.append(f"{imp} is imported but no direct reference attributes it to the runtime")
    return msgs


def pe_capability(name: str) -> str | None:
    """`classify` for a symbol of a Windows object or program, `__imp_` left out."""
    if WINMEDIA.match(name):
        return "camera, sound or web API"
    if WINAPI.match(name):
        return "network: Windows socket API"
    return classify(name)


def pe_callsite_findings(refs: dict[str, set[str]], toolchain: set[str], ours: set[str]) -> list[str]:
    """Messages for network references from functions that are not the toolchain's."""
    msgs = []
    for target, callers in sorted(refs.items()):
        bad = sorted(c for c in callers if c in ours or c not in toolchain) if pe_capability(target) else []
        if bad:
            msgs.append(f"{target} is referenced by our code: {', '.join(bad[:4])}")
    return msgs


def pe_byte_findings(data: bytes) -> list[str]:
    """The DLLs of `WINDOWS_DLLS` named among the bytes, in ASCII or UTF-16, and the sound devices' class id.
    The import table names DLLs too, so what is linked is found again here."""
    low = data.lower()
    out = []
    for dll in WINDOWS_DLLS:
        name = f"{dll}.dll"
        # A whole name: `mf.dll` is not to be found in `xmf.dll`.
        if re.search(rb"(?<![a-z0-9_])" + re.escape(name.encode()), low) or \
                re.search(rb"(?<![a-z0-9_]\0)" + re.escape(name.encode("utf-16-le")), low):
            out.append(f"names {name}")
    if MM_DEVICE_ENUMERATOR in data:
        out.append("holds the class id of the sound devices (MMDeviceEnumerator)")
    return out


def symbol_findings(symbols: list[tuple[str, str, str]], macho: bool) -> list[tuple[str, str]]:
    """(symbol, capability) for capture / network-API names anywhere in a final binary."""
    seen = {}
    for _member, _typ, name in symbols:
        n = norm(name, macho)
        cap = classify(n, lean=False, bsd=False)
        if cap and n not in seen:
            seen[n] = cap
    return sorted(seen.items())


def raw_findings(data: bytes) -> list[str]:
    return [s.decode() for s in RAW_STRINGS if s in data]


def lib_findings(libs: list[str], macho: bool) -> list[str]:
    rx = MACOS_LIBS if macho else LINUX_LIBS
    return [lib for lib in libs if rx.search(lib if macho else os.path.basename(lib))]


def plist_findings(obj: object) -> list[str]:
    """Forbidden usage descriptions / entitlements anywhere in a parsed plist."""
    out = []

    def walk(o: object) -> None:
        if isinstance(o, dict):
            for k, v in o.items():
                if k in PLIST_KEYS:
                    out.append(f"{k} ({PLIST_KEYS[k]})")
                if k in ENTITLEMENTS and v is not False:
                    out.append(f"{k} ({ENTITLEMENTS[k]})")
                walk(v)
        elif isinstance(o, list):
            for v in o:
                walk(v)
    walk(obj)
    return out


# ---------------------------------------------------------------------------------------
# Checks (IO)

def have(tool: str) -> bool:
    return shutil.which(tool) is not None


def nm_text(path: Path, *flags: str) -> str:
    return run(["nm", *flags, str(path)])


def check_objects(rep: Report, label: str, objs: list[Path], macho: bool,
                  in_binary: set[str] | None = None,
                  sites: dict[str, set[str]] | None = None) -> set[str]:
    """Object-level check; returns the symbols our objects define (for attribution).
    For the lean-gtk viewer only: `in_binary`, the symbols of the binary, turns on the rules for
    lean-gtk's C objects, and `sites` receives the functions that may make socket calls."""
    defined: set[str] = set()
    owners: dict[str, int] = {}
    missing = [o for o in objs if not o.exists()]
    if missing:
        rep.fail(f"{label}: {len(missing)} link input(s) missing, e.g. {missing[0]} (stale build?)")
    found = 0
    for o in objs:
        if not o.exists():
            continue
        try:
            undef = parse_nm(nm_text(o, "-u"))
            table = [(typ, norm(name, macho))
                     for _m, typ, name in parse_nm(nm_text(o, "--defined-only")) if typ]
            defined |= {n for _t, n in table}
        except ToolError as e:
            rep.fail(f"{label}: nm failed on {o}: {e}")
            continue
        bad = object_findings(undef, macho)
        if in_binary is not None:
            for _t, n in table:
                owners[n] = owners.get(n, 0) + 1
            if is_gtk_object(o):
                # Global names only: several objects have a static `failure`. What a static function
                # in the binary calls is seen at the call site.
                bad = gtk_object_findings(o.name, {n for t, n in table if t.isupper()}, bad, in_binary)
                if sites is not None:
                    sites.update(GTK_SITES.get(o.name, {}))
        for member, sym, cap in bad:
            found += 1
            where = f"{o}" + (f" [{member}]" if member and member != str(o) else "")
            rep.fail(f"{label}: object {where} references {sym} ({cap})")
    # a second function of the same name in another object must not pass for the listed one
    for n in [n for n in (sites or {}) if owners.get(n) != 1]:
        found += 1
        rep.fail(f"{label}: {n} is defined in {owners.get(n, 0)} objects")
        del sites[n]
    if not found:
        rep.ok(f"{label}: {len(objs)} object(s)/archive(s) of our code reference no "
               "capture or network symbol" + ("" if in_binary is None else
               ", but for the local transport of lean-gtk (" + ", ".join(sorted(sites or {})) + ")"))
    return defined


def toolchain_symbols(prefix: Path | None, macho: bool) -> tuple[set[str], set[str]] | None:
    """(defined, undefined) symbols of the Lean toolchain's static libraries."""
    if prefix is None:
        return None
    archives = sorted((prefix / "lib" / "lean").glob("*.a")) + sorted((prefix / "lib").glob("*.a"))
    if not archives:
        return None
    syms: set[str] = set()
    undef: set[str] = set()
    for a in archives:
        try:
            for _m, typ, name in parse_nm(nm_text(a)):
                if typ in ("U", "w", "v"):
                    undef.add(norm(name, macho))
                elif typ:
                    syms.add(norm(name, macho))
        except ToolError:
            continue
    return syms, undef


def disassemble(path: Path, macho: bool) -> str:
    if macho and have("otool"):
        return run(["otool", "-tV", str(path)])
    return run(["objdump", "-d", "--no-show-raw-insn", str(path)])


def pe_tool(name: str) -> str | None:
    """`llvm-nm`, `llvm-objdump`: from the CLANG64 environment that built the program, or from the path."""
    env = os.environ.get("LEANPDF_CLANG64")
    if env:
        for f in (Path(env) / "bin" / f"{name}.exe", Path(env) / "bin" / name):
            if f.exists():
                return str(f)
    return shutil.which(name)


def pe_symbols(nm: str, path: Path) -> list[tuple[str, str]]:
    """(type, name) of the symbols of an object, an archive or a program for Windows, `__imp_` left out of
    undefined names."""
    return [(t, n.removeprefix("__imp_") if t in ("U", "w", "v") else n)
            for _m, t, n in parse_nm(run([nm, str(path)])) if t]


def check_pe(rep: Report, label: str, path: Path, objs: list[Path] | None, prefix: Path | None,
             gtk: bool = False) -> None:
    """The checks of a program for Windows. `gtk`: the lean-gtk viewer."""
    nm, objdump = pe_tool("llvm-nm"), pe_tool("llvm-objdump")
    if nm is None or objdump is None:
        rep.fail(f"{label}: llvm-nm or llvm-objdump not found (LEANPDF_CLANG64, PATH)")
        return
    if not rep.quiet:
        print(f"--    {label}: {path}")
    before = rep.failed
    try:
        table = pe_symbols(nm, path)
        in_binary = {n for t, n in table if t != "U"}
        if len(in_binary) < 2:
            rep.fail(f"{label}: no symbol table (stripped?), nothing can be attributed")
            return
        # 1. object level
        ours: set[str] = set()
        if not objs:
            rep.fail(f"{label}: no Lake link command (.rsp) for the object-level check")
        for o in objs or []:
            if not o.exists():
                rep.fail(f"{label}: link input missing: {o} (stale build?)")
                continue
            syms = pe_symbols(nm, o)
            defined = {n for t, n in syms if t not in ("U", "w", "v")}
            ours |= defined
            found = [(str(o), n, cap) for t, n in syms if t in ("U", "w", "v")
                     for cap in [pe_capability(n)] if cap]
            if gtk and is_gtk_object(o) and not {n for t, n in syms if t in "TDBR"} & in_binary:
                found = []
            for _o, n, cap in found:
                rep.fail(f"{label}: object {o} references {n} ({cap})")
        if rep.failed == before:
            rep.ok(f"{label}: {len(objs or [])} object(s)/archive(s) of our code reference no capture or "
                   "network symbol")
        # 3. DLLs
        dlls = parse_dlls(run([objdump, "-p", str(path)]))
        bad = [d for d in dlls if d.lower().removesuffix(".dll") in WINDOWS_DLLS]
        for d in bad:
            rep.fail(f"{label}: links {d} (capture/network library)")
        if not dlls:
            rep.fail(f"{label}: no imported DLL found: the output of llvm-objdump -p was not understood")
        elif not bad:
            rep.ok(f"{label}: {len(dlls)} DLLs, none for sound, capture or the web")
        # 4. symbols
        names = {n.removeprefix("__imp_") for n in in_binary}
        hits = sorted(n for n in names if WINMEDIA.match(n) or n.startswith("lgtk_wasapi"))
        for n in hits:
            rep.fail(f"{label}: symbol {n} (camera, sound or web API)")
        if not hits:
            rep.ok(f"{label}: {len(names)} symbols, no capture, sound or web API")
        # 5. bytes
        data = path.read_bytes()
        raw = pe_byte_findings(data) + [f"contains {s!r}" for s in raw_findings(data)]
        for r in raw:
            rep.fail(f"{label}: {r}")
        if not raw:
            rep.ok(f"{label}: no capture, sound or web library named among its bytes")
        # 2. call sites
        archives = [] if prefix is None else (sorted((prefix / "lib" / "lean").glob("*.a")) +
                                              sorted((prefix / "lib").glob("*.a")))
        if not archives:
            rep.fail(f"{label}: the Lean toolchain's libraries were not found under {prefix}")
            return
        toolchain = {n for a in archives if not a.name.endswith(".dll.a")
                     for t, n in pe_symbols(nm, a) if t not in ("U", "w", "v")}
        with subprocess.Popen([objdump, "-d", "--no-show-raw-insn", str(path)], stdout=subprocess.PIPE,
                              text=True, errors="replace") as p:
            refs = parse_disasm_pe(line.rstrip("\r\n") for line in p.stdout)
        if p.returncode != 0:
            raise ToolError(f"llvm-objdump -d: exit {p.returncode}")
        msgs = pe_callsite_findings(refs, toolchain, ours)
        for m in msgs:
            rep.fail(f"{label}: {m}")
        n = sum(len(v) for k, v in refs.items() if pe_capability(k))
        if n == 0:
            rep.fail(f"{label}: not one call of libuv's sockets was found: the disassembly was not understood")
        elif not msgs:
            rep.ok(f"{label}: all {n} functions with a network call are in the Lean toolchain's runtime")
    except (ToolError, OSError) as e:
        rep.fail(f"{label}: {e}")


def check_binary(rep: Report, label: str, path: Path, objs: list[Path] | None,
                 toolchain: tuple[set[str], set[str]] | None, extra_ours: set[str] | None = None,
                 gtk: bool = False) -> None:
    kind = file_kind(path)
    if kind not in ("elf", "macho"):
        rep.fail(f"{label}: {path} is not an ELF or Mach-O executable")
        return
    macho = kind == "macho"
    on_mac = sys.platform == "darwin"
    if macho and not on_mac:
        rep.skip(f"{label}: Mach-O binary on a non-macOS host, not analysed")
        return
    if not macho and on_mac:
        rep.skip(f"{label}: ELF binary on macOS, not analysed")
        return
    tools = ["nm", "otool"] if macho else ["nm", "objdump", "readelf"]
    absent = [t for t in tools if not have(t)]
    if absent:
        rep.skip(f"{label}: tool(s) {', '.join(absent)} not found")
        return
    if not rep.quiet:
        print(f"--    {label}: {path}")
    ours = set(extra_ours or ())
    sites: dict[str, set[str]] = {}
    # 1. object level
    if gtk:
        # The link command is how lean-gtk's transport is known: without it there is no exception.
        try:
            in_binary = {norm(n, macho) for _m, t, n in parse_nm(nm_text(path)) if t not in ("", "U")}
        except ToolError as e:
            rep.fail(f"{label}: {e}")
            return
        if objs is None:
            rep.fail(f"{label}: no Lake link command (.rsp), lean-gtk's transport cannot be told apart")
        else:
            ours |= check_objects(rep, label, objs, macho, in_binary, sites)
    elif objs is None:
        rep.skip(f"{label}: no Lake link command (.rsp) for the object-level check")
    else:
        ours |= check_objects(rep, label, objs, macho)
    try:
        # 3. linked libraries
        libs = (parse_otool_l(run(["otool", "-L", str(path)])) if macho
                else parse_needed(run(["readelf", "-d", str(path)])))
        bad = lib_findings(libs, macho)
        for lib in bad:
            rep.fail(f"{label}: links {lib} (capture/network library)")
        if not bad:
            rep.ok(f"{label}: {len(libs)} linked libraries, none for capture or network")
        # 4. API symbols
        syms = parse_nm(nm_text(path))
        if not macho:
            try:
                syms += parse_nm(nm_text(path, "-D"))
            except ToolError:
                pass
        hits = symbol_findings(syms, macho)
        for sym, cap in hits:
            rep.fail(f"{label}: symbol {sym} ({cap})")
        if not hits:
            rep.ok(f"{label}: {len(syms)} symbols, no capture or network API")
        # 5. raw strings
        raw = raw_findings(path.read_bytes())
        for s in raw:
            rep.fail(f"{label}: contains the string {s!r} (capture/network API name)")
        if not raw:
            rep.ok(f"{label}: no capture/network API name among its bytes")
        # 2. call sites
        if toolchain is None:
            rep.skip(f"{label}: Lean toolchain libraries not found, call-site attribution skipped")
            return
        imports = {norm(n, macho) for _m, t, n in parse_nm(nm_text(path, "-u") if macho
                   else nm_text(path, "-D", "-u"))}
        refs = parse_disasm(disassemble(path, macho), macho)
        msgs = callsite_findings(refs, imports, toolchain[0], ours, toolchain[1], sites)
        for m in msgs:
            rep.fail(f"{label}: {m}")
        if not msgs:
            n = sum(len(v) for k, v in refs.items() if BSD.match(k) or LEANNET.search(k))
            rep.ok(f"{label}: all {n} network call sites in the binary are in the Lean "
                   "toolchain's runtime" + (f" or lean-gtk's {', '.join(sorted(sites))}" if gtk
                   else ", none in our code"))
    except ToolError as e:
        rep.fail(f"{label}: {e}")
    except OSError as e:
        rep.fail(f"{label}: {e}")


def check_plist_file(rep: Report, path: Path, label: str | None = None) -> None:
    label = label or str(path)
    try:
        with open(path, "rb") as f:
            obj = plistlib.load(f)
    except (OSError, plistlib.InvalidFileException, ValueError) as e:
        rep.fail(f"plist {label}: cannot parse ({e})")
        return
    bad = plist_findings(obj)
    for b in bad:
        rep.fail(f"plist {label}: {b}")
    if not bad:
        rep.ok(f"plist {label}: no camera/microphone/network usage key or entitlement")


def check_plists(rep: Report, root: Path, app: Path | None) -> None:
    mac = root / "SRC" / "NATIVE" / "macos"
    files = sorted(p for p in mac.rglob("*") if p.suffix in (".plist", ".entitlements")
                   and "build" not in p.relative_to(mac).parts) if mac.is_dir() else []
    if not files:
        rep.skip(f"no plist or entitlements file under {mac}")
    for p in files:
        check_plist_file(rep, p, str(p.relative_to(root)))
    if app is None:
        return
    info = app / "Contents" / "Info.plist"
    if info.exists():
        check_plist_file(rep, info)
    if have("codesign"):
        try:
            xml = run(["codesign", "-d", "--entitlements", ":-", str(app)])
        except ToolError as e:
            rep.fail(f"entitlements of {app}: {e}")
            return
        if xml.strip():
            try:
                bad = plist_findings(plistlib.loads(xml.encode()))
            except (plistlib.InvalidFileException, ValueError) as e:
                rep.fail(f"entitlements of {app}: cannot parse ({e})")
                return
            for b in bad:
                rep.fail(f"entitlements of {app}: {b}")
            if not bad:
                rep.ok(f"entitlements of {app}: none for camera, microphone or network")
        else:
            rep.ok(f"entitlements of {app}: none")
    else:
        rep.skip("codesign not found, signed entitlements not read")


def lean_prefix(root: Path, given: str | None) -> Path | None:
    if given:
        return Path(given)
    for lean in (shutil.which("lean"), str(Path.home() / ".elan" / "bin" / "lean")):
        if lean and os.access(lean, os.X_OK):
            try:
                return Path(run([lean, "--print-prefix"], cwd=root).strip())
            except ToolError:
                continue
    return None


# ---------------------------------------------------------------------------------------
# Self-test: planted violations must be caught, clean inputs must pass

SELFTEST_C = {
    "bad.c": "#include <sys/socket.h>\n"
             "extern void *OBJC_CLASS_$_AVCaptureDevice;\n"
             "int planted(void) { void *p = OBJC_CLASS_$_AVCaptureDevice;\n"
             "  return socket(AF_INET, SOCK_STREAM, 0) + connect(0, 0, 0) + (p != 0); }\n",
    "leannet.c": "extern void *lean_uv_tcp_connect(void *, void *);\n"
                 "extern void *initialize_Std_Async_TCP(void *);\n"
                 "void *planted_lean(void *a) { initialize_Std_Async_TCP(a);\n"
                 "  return lean_uv_tcp_connect(a, a); }\n",
    "clean.c": "extern void *lean_uv_timer_mk(void *);\n"
               "extern void *initialize_Std_Async_Timer(void *);\n"
               "extern void *l_Std_Async_sleep(void *);\n"
               "void *harmless(void *a) { initialize_Std_Async_Timer(a); l_Std_Async_sleep(a);\n"
               "  return lean_uv_timer_mk(a); }\n",
    "rt.c": "#include <sys/socket.h>\nint rt_open(void) { return socket(AF_UNIX, SOCK_STREAM, 0); }\n",
    "main_ok.c": "int rt_open(void);\nint main(void) { return rt_open() < 0; }\n",
    "main_bad.c": "#include <sys/socket.h>\nint rt_open(void);\n"
                  "int main(void) { return rt_open() + socket(AF_INET, SOCK_DGRAM, 0) < 0; }\n",
    "lgtk_posix.c": "#include <sys/socket.h>\n"
                    "int lgtk_connect(void) { return socket(AF_UNIX, SOCK_STREAM, 0) + connect(0, 0, 0); }\n"
                    "int lgtk_pair(void) { return socketpair(0, 0, 0, 0); }\n",
    "lgtk_shm.c": "#include <sys/socket.h>\n"
                  "int lgtk_shm_send(void) { return (int)sendmsg(0, 0, 0); }\n",
    "lgtk_wl.c": "#include <sys/socket.h>\n"
                 "int lgtk_wl_open(void) { return socket(AF_UNIX, SOCK_STREAM, 0); }\n",
    "gtk_ok.c": "int lgtk_connect(void), lgtk_shm_send(void);\n"
                "int main(void) { return lgtk_connect() + lgtk_shm_send(); }\n",
    "gtk_own.c": "#include <sys/socket.h>\nint lgtk_connect(void), lgtk_shm_send(void);\n"
                 "int main(void) { return lgtk_connect() + lgtk_shm_send() + connect(0, 0, 0); }\n",
    "gtk_dup.c": "#include <sys/socket.h>\nint lgtk_connect(void);\n"
                 "static __attribute__((noinline)) int lgtk_shm_send(void) { return (int)sendmsg(0, 0, 0); }\n"
                 "int main(void) { return lgtk_connect() + lgtk_shm_send(); }\n",
    "gtk_wl.c": "int lgtk_connect(void), lgtk_wl_open(void);\n"
                "int main(void) { return lgtk_connect() + lgtk_wl_open(); }\n",
    "extra/lgtk_posix.c": "#include <sys/socket.h>\n"
                 "int lgtk_connect(void) { return socket(AF_UNIX, SOCK_STREAM, 0); }\n"
                 "int lgtk_pair(void) { return socketpair(0, 0, 0, 0); }\n"
                 "int lgtk_listen(void) { return bind(0, 0, 0); }\n",
    "site/lgtk_shm.c": "#include <sys/socket.h>\n"
                 "int lgtk_shm_send(void) { return 0; }\n"
                 "int lgtk_other(void) { return (int)sendmsg(0, 0, 0); }\n",
    "gtk_site.c": "int lgtk_connect(void), lgtk_shm_send(void), lgtk_other(void);\n"
                  "int main(void) { return lgtk_connect() + lgtk_shm_send() + lgtk_other(); }\n",
    "str.c": "const char *sel = \"requestAccessForMediaType:\";\n"
             "int main(void) { return sel[0] == 0; }\n",
}

MACHO_IMPORTS_BAD = """\
                 U _OBJC_CLASS_$_AVCaptureDevice
                 U _OBJC_CLASS_$_NSURLSession
                 U _AudioComponentFindNext
                 U _nw_connection_create
                 U _objc_msgSend
"""
MACHO_IMPORTS_CLEAN = """\
                 U _OBJC_CLASS_$_NSWindow
                 U _CGContextDrawImage
                 U _objc_msgSend
                 U _socket
"""
OTOOL_L_BAD = """/x/LeanPdf.app/Contents/MacOS/LeanPdf:
\t/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit (compatibility version 45.0.0, current version 2487.0.0)
\t/System/Library/Frameworks/AVFoundation.framework/Versions/A/AVFoundation (compatibility version 1.0.0, current version 2.0.0)
\t/System/Library/Frameworks/Network.framework/Versions/A/Network (compatibility version 1.0.0, current version 1.0.0)
\t/usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1345.0.0)
"""
OTOOL_L_CLEAN = """/x/LeanPdf.app/Contents/MacOS/LeanPdf:
\t/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit (compatibility version 45.0.0, current version 2487.0.0)
\t/System/Library/Frameworks/CoreGraphics.framework/Versions/A/CoreGraphics (compatibility version 64.0.0, current version 1.0.0)
\t/System/Library/Frameworks/UniformTypeIdentifiers.framework/Versions/A/UniformTypeIdentifiers (compatibility version 1.0.0, current version 1.0.0)
\t/usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1345.0.0)
"""
OTOOL_TV = """/x/LeanPdf.app/Contents/MacOS/LeanPdf:
(__TEXT,__text) section
_uv__tcp_connect:
0000000100001000\tstp\tx29, x30, [sp, #-0x10]!
0000000100001004\tbl\t0x100009000 ; symbol stub for: _connect
0000000100001008\tbl\t0x100009010 ; symbol stub for: _socket
_lean_uv_tcp_connect_boxed:
0000000100001100\tbl\t_lean_uv_tcp_connect
{SWIFT}:
0000000100002000\tbl\t0x100009020 ; symbol stub for: _objc_msgSend
{EXTRA}
"""


def self_test_gtk(d: Path, cc: str, runtime: set[str], expect) -> None:
    """The rules for the lean-gtk viewer on small programs (compiled in `d`): the whole check of a
    binary, with the objects where Lake puts lean-gtk's. `runtime`: the symbols of a 'toolchain'."""
    def scan(main: str, posix: str = "", shm: str = "", gtk: bool = True, rsp: bool = True) -> Report:
        c = d / f"{main}-{posix or 'plain'}-{shm or 'plain'}" / "lean-gtk" / ".lake" / "build" / "c"
        c.mkdir(parents=True, exist_ok=True)
        objs = [d / f"{main}.o"]
        for src in (d / posix / "lgtk_posix.o", d / shm / "lgtk_shm.o", d / "lgtk_wl.o"):
            shutil.copy(src, c / src.name)
            objs.append(c / src.name)
        path = d / f"{main}.bin"
        run([cc, "-Wl,--gc-sections", "-o", str(path), *map(str, objs)])
        # The program's start code calls nothing that is looked for.
        rep = Report(quiet=True)
        check_binary(rep, main, path, objs if rsp else None, (runtime, set()), gtk=gtk)
        return rep

    expect("gtk: socket calls in lean-gtk's transport pass, an unused Wayland object too",
           scan("gtk_ok").failed == 0)
    expect("gtk: the same program is refused as any other binary", scan("gtk_ok", gtk=False).failed > 0)
    expect("gtk: no exception without the link command", scan("gtk_ok", rsp=False).failed > 0)
    expect("gtk: connect in another object caught (object and call site)",
           scan("gtk_own").failed == 2)
    expect("gtk: a second function under a listed name caught (object, name and call site)",
           scan("gtk_dup").failed == 3)
    expect("gtk: a Wayland transport that is in the binary caught (object and call site)",
           scan("gtk_wl").failed == 2)
    expect("gtk: bind in the transport object caught", scan("gtk_ok", posix="extra").failed == 2)
    expect("gtk: sendmsg in an unlisted function of a listed object caught",
           scan("gtk_site", shm="site").failed == 1)


def self_test(root: Path) -> int:
    rep = Report()
    passed = 0
    failures = []

    def expect(name: str, cond: bool, detail: str = "") -> None:
        nonlocal passed
        if cond:
            passed += 1
            print(f"PASS  {name}")
        else:
            failures.append(name)
            print(f"MISS  {name} {detail}")

    # Mach-O, synthetic tool output (the app cannot be built on Linux)
    bad = object_findings(parse_nm(MACHO_IMPORTS_BAD), macho=True)
    expect("macho: AVCaptureDevice/NSURLSession/AudioComponentFindNext/nw_* imports caught",
           {s for _m, s, _c in bad} >= {"OBJC_CLASS_$_AVCaptureDevice", "OBJC_CLASS_$_NSURLSession",
                                        "AudioComponentFindNext", "nw_connection_create"}, str(bad))
    hits = symbol_findings(parse_nm(MACHO_IMPORTS_CLEAN), macho=True)
    expect("macho: AppKit/CoreGraphics imports pass the API-symbol check", hits == [], str(hits))
    expect("macho: AVFoundation and Network frameworks caught",
           len(lib_findings(parse_otool_l(OTOOL_L_BAD), True)) == 2)
    expect("macho: AppKit/CoreGraphics/UTI/libSystem pass",
           lib_findings(parse_otool_l(OTOOL_L_CLEAN), True) == [])
    tc = {"uv__tcp_connect", "lean_uv_tcp_connect_boxed"}
    imports = {"socket", "connect", "objc_msgSend"}
    clean = OTOOL_TV.replace("{SWIFT}", "_$s7LeanPdf8AppDelegateC4openyyF").replace("{EXTRA}", "")
    msgs = callsite_findings(parse_disasm(clean, True), imports, tc, set())
    expect("macho: socket/connect/lean_uv_tcp called only from the runtime pass", msgs == [], str(msgs))
    planted = OTOOL_TV.replace("{SWIFT}", "_$s7LeanPdf8AppDelegateC4openyyF").replace(
        "{EXTRA}", "0000000100002004\tbl\t0x100009010 ; symbol stub for: _socket")
    msgs = callsite_findings(parse_disasm(planted, True), imports, tc, set())
    expect("macho: socket called from a Swift function caught",
           any("AppDelegate" in m and m.startswith("socket") for m in msgs), str(msgs))
    msgs = callsite_findings(parse_disasm(clean, True), imports | {"getaddrinfo"}, tc, set())
    expect("macho: unattributed getaddrinfo import caught",
           any(m.startswith("getaddrinfo") for m in msgs), str(msgs))
    msgs = callsite_findings(parse_disasm(clean, True), imports | {"getpeername"}, tc, set(),
                             {"getpeername"})
    expect("macho: getpeername taken by address inside the runtime passes", msgs == [], str(msgs))
    dis = ("0000000000001000 <lp_pkg_Foo_bar>:\n"
           "    1004:\tadrp\tx8, 2000 <lean_uv_tcp_new+0x10>\n"
           "    1008:\tbl\t3000 <lean_uv_tcp_connect>\n")
    expect("elf: adrp page operands ignored, bl attributed",
           parse_disasm(dis, False) == {"lean_uv_tcp_connect": {"lp_pkg_Foo_bar"}})
    expect("raw strings: requestAccessForMediaType caught",
           raw_findings(b"\0requestAccessForMediaType:\0") == ["requestAccessForMediaType"])
    expect("objdump --macho style header and stub reference parsed",
           parse_disasm("_main:\n0000000100000f50\tbl\t0x100000f80 ; symbol stub for: _socket\n",
                        True) == {"socket": {"main"}})

    # Windows, synthetic tool output
    pe = ("0000000140c5af00 <uv_socketpair>:\n"
          "140c5af55:     \tcallq\t*0x175010d(%rip)        # 0x1423ab068 <__imp_socket>\n"
          "0000000140d00000 <connect>:\n"
          "140d00000:     \tjmpq\t*0x17501(%rip)          # 0x1423ab070 <__imp_connect>\n"
          "0000000140d00100 <uv__tcp_connect>:\n"
          "140d00104:     \tcallq\t0x140d00000 <connect>\n")
    runtime = {"uv_socketpair", "uv__tcp_connect"}
    refs = parse_disasm_pe(pe.splitlines())
    expect("pe: imports and jumps of import libraries attributed",
           refs == {"socket": {"uv_socketpair"}, "connect": {"uv__tcp_connect"}}, str(refs))
    expect("pe: socket calls of libuv pass", pe_callsite_findings(refs, runtime, set()) == [])
    planted = pe + ("0000000140e00000 <lp_leanpdf_planted>:\n"
                    "140e00004:     \tcallq\t0x140d00000 <connect>\n"
                    "140e00008:     \tmovq\t0x1(%rip), %rax          # 0x1423ab068 <__imp_WSASocketW>\n")
    msgs = pe_callsite_findings(parse_disasm_pe(planted.splitlines()), runtime, {"lp_leanpdf_planted"})
    expect("pe: connect and the address of WSASocketW in our function caught", len(msgs) == 2, str(msgs))
    expect("pe: sockets, WinHTTP, waveIn and Lean's TCP are capabilities, a window and a pipe are none",
           all(map(pe_capability, ("WSAStartup", "socket", "WinHttpOpen", "waveInOpen", "lean_uv_tcp_new",
                                   "MFEnumDeviceSources"))) and
           not any(map(pe_capability, ("CreateWindowExW", "CreatePipe", "CoCreateInstance", "SetClipboardData"))))
    dlls = parse_dlls("  Name: x\n    DLL Name: WINHTTP.dll\n    DLL Name: KERNEL32.dll\n")
    expect("pe: the imported DLLs are read", dlls == ["WINHTTP.dll", "KERNEL32.dll"], str(dlls))
    data = b"\0" + "winmm.dll".encode("utf-16-le") + b"\0MF.dll\0xmfplat.dll\0" + MM_DEVICE_ENUMERATOR
    expect("pe: a DLL named in UTF-16 or ASCII and the sound devices' class id caught",
           len(pe_byte_findings(data)) == 3 and pe_byte_findings(b"ws2_32.dll\0ole32.dll") == [],
           str(pe_byte_findings(data)))

    # plists
    with tempfile.TemporaryDirectory() as td:
        d = Path(td)
        (d / "cam.plist").write_bytes(plistlib.dumps(
            {"CFBundleName": "X", "NSCameraUsageDescription": "planted"}))
        (d / "net.entitlements").write_bytes(plistlib.dumps(
            {"com.apple.security.app-sandbox": True, "com.apple.security.network.client": True,
             "com.apple.security.device.audio-input": True}))
        (d / "ok.entitlements").write_bytes(plistlib.dumps(
            {"com.apple.security.app-sandbox": True,
             "com.apple.security.files.user-selected.read-write": True,
             "com.apple.security.network.client": False}))
        sub = Report(quiet=True)
        check_plist_file(sub, d / "cam.plist")
        expect("plist: NSCameraUsageDescription caught", sub.failed == 1)
        sub = Report(quiet=True)
        check_plist_file(sub, d / "net.entitlements")
        expect("entitlements: network.client and device.audio-input caught", sub.failed == 2)
        sub = Report(quiet=True)
        check_plist_file(sub, d / "ok.entitlements")
        expect("entitlements: sandbox + user-selected files (network.client false) pass",
               sub.failed == 0)
        real = root / "SRC" / "NATIVE" / "macos" / "Info.plist"
        if real.exists():
            sub = Report(quiet=True)
            check_plist_file(sub, real)
            expect("plist: SRC/NATIVE/macos/Info.plist passes", sub.failed == 0)

        # ELF / native objects, compiled here
        cc = next((c for c in ("cc", "clang", "gcc") if have(c)), None)
        if cc is None or not have("nm"):
            print("SKIP  compiled cases: no C compiler or nm")
        else:
            for name, src in SELFTEST_C.items():
                (d / name).parent.mkdir(exist_ok=True)
                (d / name).write_text(src)
            try:
                for name in SELFTEST_C:
                    run([cc, "-c", "-O1", "-o", str(d / (name[:-2] + ".o")), str(d / name)])
                macho = sys.platform == "darwin"
                f = object_findings(parse_nm(nm_text(d / "bad.o", "-u")), macho)
                expect("object: socket/connect/AVCaptureDevice in a C object caught",
                       {s for _m, s, _c in f} >= {"socket", "connect", "OBJC_CLASS_$_AVCaptureDevice"},
                       str(f))
                f = object_findings(parse_nm(nm_text(d / "leannet.o", "-u")), macho)
                expect("object: lean_uv_tcp_connect and the Std.Async.TCP import caught",
                       {s for _m, s, _c in f} == {"lean_uv_tcp_connect", "initialize_Std_Async_TCP"},
                       str(f))
                f = object_findings(parse_nm(nm_text(d / "clean.o", "-u")), macho)
                expect("object: timer/sleep (Std.Async.Timer) not mistaken for network", f == [], str(f))
                run(["ar", "rcs", str(d / "libfakert.a"), str(d / "rt.o")])
                tcs = {norm(n, macho) for _m, t, n in parse_nm(nm_text(d / "libfakert.a",
                                                                       "--defined-only")) if t}
                for exe in ("main_ok", "main_bad", "str"):
                    objs = [str(d / f"{exe}.o")] + ([str(d / "libfakert.a")] if exe != "str" else [])
                    run([cc, "-o", str(d / exe), *objs])
                for exe, want in (("main_ok", 0), ("main_bad", 1)):
                    path = d / exe
                    imp_text = nm_text(path, "-u") if macho else nm_text(path, "-D", "-u")
                    imports = {norm(n, macho) for _m, _t, n in parse_nm(imp_text)}
                    refs = parse_disasm(disassemble(path, macho), macho)
                    ours = {norm(n, macho) for _m, t, n in parse_nm(
                        nm_text(d / f"{exe}.o", "--defined-only")) if t}
                    msgs = callsite_findings(refs, imports, tcs, ours)
                    if want == 0:
                        expect("binary: socket called only from the 'runtime' archive passes",
                               msgs == [], str(msgs))
                    else:
                        expect("binary: socket called from our main caught",
                               any(m.startswith("socket") and "main" in m for m in msgs), str(msgs))
                expect("binary: selector string in a linked executable caught",
                       raw_findings((d / "str").read_bytes()) == ["requestAccessForMediaType"])
                if not macho and have("objdump") and have("readelf"):
                    self_test_gtk(d, cc, tcs, expect)
                else:
                    print("SKIP  lean-gtk viewer cases: ELF only")
            except ToolError as e:
                print(f"SKIP  compiled cases: {e}")
    print(f"self-test: {passed} passed, {len(failures)} missed")
    return 1 if failures or rep.failed else 0


# ---------------------------------------------------------------------------------------

def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0],
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--root", default=str(Path(__file__).resolve().parents[2]),
                    help="repository root (default: this script's parent directory)")
    ap.add_argument("--viewer", help="Tk viewer binary (default .lake/build/bin/viewer)")
    ap.add_argument("--viewer-gtk", help="lean-gtk viewer binary, Lake's .rsp file beside it "
                    "(default .lake/build/bin/viewer-gtk)")
    ap.add_argument("--viewer-gtk-win", help="lean-gtk viewer for Windows, Lake's .rsp file beside it "
                    "(default .lake/build/bin/viewer-gtk-win.exe)")
    ap.add_argument("--worker", help="worker binary (default .lake/build/bin/worker)")
    ap.add_argument("--app", help="LeanPdf.app or LeanPdfGtk.app bundle (default SRC/NATIVE/macos/build/LeanPdf.app)")
    ap.add_argument("--lean-prefix", help="Lean toolchain prefix (default: lean --print-prefix)")
    ap.add_argument("--require", action="append", default=[],
                    choices=["viewer", "worker", "app", "viewer-gtk", "viewer-gtk-win"],
                    help="fail instead of skipping when this target is missing (repeatable)")
    ap.add_argument("--self-test", action="store_true",
                    help="show that planted violations are caught and clean inputs pass")
    args = ap.parse_args()
    root = Path(args.root).resolve()
    if args.self_test:
        return self_test(root)

    rep = Report()
    bindir = root / ".lake" / "build" / "bin"
    prefix = lean_prefix(root, args.lean_prefix)
    tc_cache: dict[bool, tuple[set[str], set[str]] | None] = {}

    def toolchain(macho: bool) -> tuple[set[str], set[str]] | None:
        if macho not in tc_cache and have("nm"):
            tc_cache[macho] = toolchain_symbols(prefix, macho)
        return tc_cache.get(macho)

    def rsp_objs(exe: str) -> list[Path] | None:
        rsp = bindir / f"{exe}.rsp"
        return parse_rsp(rsp.read_text(), root) if rsp.exists() else None

    def beside(path: Path) -> list[Path] | None:
        """The link inputs of a program, from Lake's `.rsp` file beside it."""
        rsp = path.with_name(path.name + ".rsp")
        return parse_rsp(rsp.read_text(encoding="utf-8"), root) if rsp.exists() else None

    for exe in ("viewer", "worker"):
        path = Path(getattr(args, exe)) if getattr(args, exe) else bindir / exe
        if exe == "worker" and file_kind(path if path.exists() else path.with_suffix(".exe")) == "pe":
            path = path if path.exists() else path.with_suffix(".exe")
            check_pe(rep, exe, path, beside(path), prefix)
            continue
        if not path.exists():
            (rep.fail if exe in args.require else rep.skip)(f"{exe}: {path} not built")
            continue
        check_binary(rep, exe, path, rsp_objs(exe), toolchain(file_kind(path) == "macho"))

    # The lean-gtk viewer exists only in a build with the option `gtk` (task 30.8).
    path = Path(args.viewer_gtk) if args.viewer_gtk else bindir / "viewer-gtk"
    if not path.exists():
        (rep.fail if "viewer-gtk" in args.require else rep.skip)(
            f"viewer-gtk: {path} not built (option gtk)")
    else:
        rsp = path.with_name(path.name + ".rsp")
        check_binary(rep, "viewer-gtk", path, parse_rsp(rsp.read_text(), root) if rsp.exists() else None,
                     toolchain(file_kind(path) == "macho"), gtk=True)

    # The same for Windows (task 30.17a): its library stands in the link command as one archive, whose own
    # `.rsp` file names the objects.
    path = Path(args.viewer_gtk_win) if args.viewer_gtk_win else bindir / "viewer-gtk-win.exe"
    if not path.exists():
        (rep.fail if "viewer-gtk-win" in args.require else rep.skip)(
            f"viewer-gtk-win: {path} not built (option gtk, Windows)")
    else:
        objs = beside(path)
        lib = root / ".lake" / "build" / "lib" / "libleanpdfgtkwin.rsp"
        if objs is None or not lib.exists():
            rep.fail(f"viewer-gtk-win: the link commands {path.name}.rsp and {lib} are not both there")
        else:
            objs = [o for o in objs if o.name != "libleanpdfgtkwin.a"] + parse_rsp(
                lib.read_text(encoding="utf-8"), root)
            check_pe(rep, "viewer-gtk-win", path, [o for o in objs if o.suffix != ".a"], prefix, gtk=True)

    app = Path(args.app) if args.app else root / "SRC" / "NATIVE" / "macos" / "build" / "LeanPdf.app"
    if not app.is_dir():
        (rep.fail if "app" in args.require else rep.skip)(f"app: {app} not built")
        app_found = None
    else:
        app_found = app
        bins = sorted(p for sub in ("MacOS", "Helpers", "Frameworks")
                      for p in (app / "Contents" / sub).rglob("*")
                      if p.is_file() and not p.is_symlink() and file_kind(p) == "macho")
        if not bins:
            rep.fail(f"app: no Mach-O binary under {app}/Contents")
        mbuild = root / "SRC" / "NATIVE" / "macos" / "build"
        app_objs = [root / ".lake" / "build" / "lib" / "libleanpdfffi.a"] + [
            mbuild / f"leanpdf_{m}.o" for m in ("core", "view", "marks", "select")]
        # The lean-gtk viewer's bundle (task 30.16a): what its library was made of, and the script's objects.
        gtk_app = app.name == "LeanPdfGtk.app"
        gtk_rsp = root / ".lake" / "build" / "lib" / "libleanpdfgtkmac.rsp"
        gtk_objs = (parse_rsp(gtk_rsp.read_text(), root) + [
            mbuild.parent / "gtk" / "build" / "obj" / f"{m}.o"
            for m in ("LeanPdfGtk", "lgtk_appkit", "lgtk_appkit_lean")]) if gtk_rsp.exists() else None
        for b in bins:
            rel = str(b.relative_to(app))
            if b.parent.name == "MacOS" and gtk_app:
                objs = gtk_objs
            elif b.parent.name == "MacOS":
                objs = app_objs
            elif b.name == "worker":
                objs = rsp_objs("worker")
            else:
                objs = None
            check_binary(rep, f"app {rel}", b, objs, toolchain(True),
                         gtk=gtk_app and b.parent.name == "MacOS")

    check_plists(rep, root, app_found)
    print(f"capability-scan: {'FAILED, ' + str(rep.failed) + ' finding(s)' if rep.failed else 'clean'}")
    return 1 if rep.failed else 0


if __name__ == "__main__":
    sys.exit(main())
