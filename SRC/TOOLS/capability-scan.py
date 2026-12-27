#!/usr/bin/env python3
"""Capability scan of the built binaries and the macOS plists (task 17.7, Plan.md §6 Phase 17).

The Phase 17 theorems (`no_camera`, `no_microphone`, `no_network`, ...) cover the Lean
programs through the reference monitor. They say nothing about code the monitor never sees:
C shims, the Swift/AppKit shell, the Lean runtime as linked, and the OS-facing bundle
metadata. This script is the enforced (CI) complement for those layers. It fails (exit 1)
when a built binary or a macOS plist/entitlements file shows a camera, microphone or network
capability that *our* code uses, and it prints a SKIP line and exits 0 when a binary or a
tool is missing. For what `--require` names, everything that cannot be looked at is a failure:
no program, no tool, no link command, no toolchain, a table or a disassembly with nothing in it.

Usage (from anywhere; Python standard library only):

    python3 -I SRC/TOOLS/capability-scan.py                 # scan what is built, plists always
    python3 -I SRC/TOOLS/capability-scan.py --require viewer --require worker   # CI, Linux
    python3 -I SRC/TOOLS/capability-scan.py --require worker --require app      # CI, macOS
    python3 -I SRC/TOOLS/capability-scan.py --require viewer-gtk   # built with -Kgtk=true
    python3 -I SRC/TOOLS/capability-scan.py --require viewer-gtk-win --require worker   # CI, Windows
    python3 -I SRC/TOOLS/capability-scan.py --require viewer --require worker --dll-dir DIR     # CI, Windows, Tk
    python3 -I SRC/TOOLS/capability-scan.py --table ...     # with all libraries, imports and who calls what
    python3 -I SRC/TOOLS/capability-scan.py --self-test     # planted violations must be caught
    python3 -I SRC/TOOLS/capability-scan.py --self-test --need pe   # ... in real files of this kind, or fail

What is scanned
---------------
* Linux: `.lake/build/bin/viewer` (Tk shell) and `.lake/build/bin/worker` (ELF), when built.
* Linux, when built (option `gtk`): `.lake/build/bin/viewer-gtk`, the lean-gtk viewer; see below.
* macOS: `.lake/build/bin/worker`, and `SRC/NATIVE/macos/build/LeanPdf.app` (every Mach-O file under
  `Contents`), when built.
* Windows: `.lake/build/bin/viewer.exe`, `viewer-gtk-win.exe` and `worker.exe`, when built; see below.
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

6. Loading of libraries (task 30.24; every ELF file, and LeanPdfGtk.app): no object of ours refers to `dlopen`,
   `dlsym` and the like (`LOADER`), and every call of them is in the toolchain's runtime, as in 1 and 2.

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

Its libraries (task 30.24):

* Linux: it links the C library's parts and nothing else (`BUNDLE.LINUX_LIBS`), and no library of X, fonts,
  drawing or sound is named among its bytes (`LINUX_GUI_NAMES`).
* macOS: each program of LeanPdfGtk.app links only what `MACOS_GTK_LIBS` lists for it, however it is linked
  (weak, lazy, upward, re-exported), so no library in the bundle and none for sound or capture. What the system's
  libraries pass on is read from the text files of the SDK, all the way down, because on a Mac they are not files.
  AppKit brings CoreServices, and that brings CFNetwork, to every program with a window (`MACOS_PASSED_ON`): that one
  way passes if the program uses none of the names that CFNetwork exports.
  What AppKit itself *uses* is not our program's doing and is not looked at.

The programs for Windows (tasks 30.17a, 30.24)
----------------------------------------------
A PE file (`worker.exe`, `viewer-gtk-win.exe`, the Tk viewer `viewer.exe`) gets the same checks with `llvm-nm` and
`llvm-objdump`, found in `$LEANPDF_CLANG64/bin` or on the path; its import tables are read here (`BUNDLE.pe`), because
`llvm-objdump -p` leaves out the late ones. What is different there:

* An imported function appears as `__imp_name` and, where it is called without `dllimport`, through a small
  function `name` of the import library that only jumps there. Such a jump is not a call of our own.
* Our own C in `viewer-gtk-win.exe` is `file_win.o` (task 30.17b: names, rights and the replacing of files,
  and `ShellExecuteExW` with a web address; 30.17c: messages, and `CreateProcessA` for Lean's runtime). No socket call in it passes.
* No exception for a transport: lean-gtk's window on Windows needs no socket. An object of lean-gtk that refers
  to one passes only when the linker dropped it, and none of its sound shim (`lgtk_wasapi*`) may be in the
  binary.
* More is looked for than on the other systems (`PE_POWERS`): starting a program, loading a library, making a COM
  object, the registry, reaching into other programs (their memory, keys, windows), the kernel's own interface.
  Our objects may do so only as `PE_SITES` lists, each entry with its reason, and an entry whose call is gone fails;
  the objects there that load a DLL may name only those of `PE_LOADS`. In the program every call must be in such an
  object or in the toolchain's libraries, and every such import must have a user.
* **What the runtime can do is not refused**: each Lean program has libuv's sockets, `CreateProcessW` and registry
  reads, Lean's `CreateProcessA`, the memory allocator's `LoadLibraryA` and CaDiCaL's `_popen` in it. Lean code of
  ours that starts a process calls Lean's runtime, which this scan does not see as a finding; capscan.lean does.
* The programs may link the parts of Windows in `BUNDLE.WINDOWS_DLLS` only. The Tk viewer comes with Tcl's and Tk's
  DLLs, which must be in `--dll-dir`. They are judged for sound, capture and the web only. They can open sockets, start
  programs and load libraries: that is printed (INFO), and they are trusted (SRC/DOC/safety.md).
* The socket library `ws2_32.dll` is linked by every Lean program (libuv), so its presence says nothing; the
  call sites do. The DLLs of WinHTTP, WinINet, sound and Media Foundation may neither be linked, late or not, nor named
  among the bytes (for `LoadLibrary`), nor may the class id with which COM hands out sound devices.

The plist check fails on the usage descriptions `NSCameraUsageDescription`,
`NSMicrophoneUsageDescription`, `NSLocalNetworkUsageDescription`, `NSBonjourServices`, and
on the entitlements `com.apple.security.device.camera`, `.device.audio-input`,
`.device.microphone`, `.network.client`, `.network.server` (unless explicitly false).

Limits (stated, not hidden): a function that is looked up by name (`GetProcAddress` in a listed object) is seen only as
the DLL's name; the starting of programs is looked for on Windows only; the object-level check sees what an object references, not
what is reachable (stricter); a C shim could issue a raw `syscall(SYS_socket, ...)` with no
symbol (the worker's seccomp filter forbids it at run time; the viewer's C shim is
reviewed); on Linux, device capture through `open("/dev/video0")` is a file open, which the
reference monitor's file theorems cover for Lean code. The programs for macOS cannot be built on
Linux; the Mach-O paths are exercised there only through `--self-test`, with synthetic tool output and small programs
that LLVM's linker makes, and for real in the CI jobs `macos` and `macos-gtk`.
"""

from __future__ import annotations

import argparse
import importlib.util
import os
import plistlib
import re
import shlex
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True  # no __pycache__ beside gtk_bundle.py


def _gtk_bundle():
    """`SRC/TOOLS/packaging/gtk_bundle.py`: its readers of programs (`pe`, `macho`) and its lists of what the
    systems bring (`LINUX_LIBS`, `WINDOWS_DLLS`)."""
    path = Path(__file__).resolve().parent / "packaging" / "gtk_bundle.py"
    spec = importlib.util.spec_from_file_location("gtk_bundle", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


BUNDLE = _gtk_bundle()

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
    r"|URLOpen\w*Stream\w*|(snd)?PlaySound[AW]|waveOut[A-Z]\w+|waveIn[A-Z]\w+|midiIn[A-Z]\w+|mciSend\w+|capCreateCaptureWindow\w*"
    r"|DirectSoundCapture\w+|ActivateAudioInterfaceAsync|MF(CreateDeviceSource\w*|EnumDeviceSources\w*|Startup)"
    r"|CLSID_MMDeviceEnumerator|IID_IAudioCaptureClient)$")
WINDOWS_DLLS = ["winhttp", "wininet", "urlmon", "winmm", "mmdevapi", "audioses", "avrt", "dsound", "avicap32",
                "msvfw32", "mfplat", "mfreadwrite", "mf", "mfcore", "dnsapi", "webservices", "websocket",
                "libcurl"]
MM_DEVICE_ENUMERATOR = bytes.fromhex("9503debc2fe57c468e3dc4579291692e")  # {BCDE0395-E52F-467C-8E3D-...}

# What else is looked for in a program for Windows. `POSIX` functions that the C runtime has too are with their
# Windows names. Lean code of ours that starts a process calls the runtime (`lean_io_process_spawn`): that is
# judged by capscan.lean, not here.
PE_POWERS = [
    ("starts programs", re.compile(
        r"^(CreateProcess\w*|ShellExecute\w*|WinExec|LoadModule|RtlCreateUserProcess|CreateService[AW]|StartService[AW]"
        r"|_?w?system|_?w?popen|_?w?(exec|spawn)[lv]p?e?)$")),
    ("loads libraries", re.compile(
        r"^(LoadLibrary(Ex)?[AW]|LoadPackagedLibrary|GetProcAddress\w*|__delayLoadHelper2?|dlopen|dlsym|lean_dynlib_\w+)$")),
    ("makes COM objects", re.compile(
        r"^(CoCreateInstance\w*|CoGetClassObject\w*|CoGetObject|RoActivateInstance|RoGetActivationFactory)$")),
    ("uses the registry", re.compile(r"^(Reg[A-Z]\w*|SHReg\w+|SHOpenRegStream2?[AW]"
        r"|SH(Get|Set|Copy|Enum|Query|QueryInfo|Delete|DeleteEmpty)(Value|Key)(Ex)?[AW])$")),
    ("reaches into other programs", re.compile(
        r"^(OpenProcess|OpenThread|(Read|Write)ProcessMemory|VirtualAllocEx|CreateRemoteThread\w*|DebugActiveProcess"
        r"|SetWindowsHook(Ex)?[AW]?|SetWinEventHook|GetAsyncKeyState|RegisterRawInputDevices|SendInput|keybd_event"
        r"|mouse_event|PrintWindow)$")),
    ("calls the kernel's own interface", re.compile(r"^(Nt|Zw|Ldr)[A-Z]\w*$")),
]
# The places of ours that may: (package, C object) -> function -> reason. An entry whose call is gone fails, so that
# the list does not outlive its reasons. It holds for the whole object, because which function of a file
# a static one ends up in is the compiler's choice.
PE_SITES = {
    ("leanpdf", "worker_sandbox.o"): {
        "CreateProcessW": "the worker starts itself again, confined: a process of Windows cannot confine itself"},
    ("leanpdf", "tk_shim.o"): {
        "ShellExecuteW": "opens a web address that the user confirmed, in the browser"},
    ("leanpdf", "file_win.o"): {
        "ShellExecuteExW": "opens a web address that the user confirmed, in the browser",
        "CreateProcessA": "stands before kernel32's, so that Lean's runtime starts the worker without a console window",
        "GetProcAddress": "that function of kernel32"},
    ("lean-gtk", "lgtk_win.o"): {
        "LoadLibraryExW": "parts of Windows, from System32 only (PE_LOADS)",
        "GetProcAddress": "their functions",
        "CoCreateInstance": "the file dialogs of Windows",
        "RegGetValueW": "reads whether the user wants dark windows, and the accent colour"},
    ("lean-gtk", "lgtk_uia.o"): {
        "LoadLibraryExW": "the interface for screen readers, from System32 only (PE_LOADS)",
        "GetProcAddress": "its functions"},
}
# The only DLLs that those of them which load one may name.
PE_LOADS = {("leanpdf", "file_win.o"): {"kernel32.dll"},
            ("lean-gtk", "lgtk_win.o"): {"imm32.dll", "dwmapi.dll", "shcore.dll"},
            ("lean-gtk", "lgtk_uia.o"): {"UIAutomationCore.dll", "oleaut32.dll"}}
# Parts of Windows that Tcl and Tk use, besides `BUNDLE.WINDOWS_DLLS`, which is all that our programs may link.
TOOLKIT_DLLS = re.compile(r"(?:comdlg32|imm32|comctl32|oleaut32|netapi32)\.dll|winspool\.drv", re.I)

# Loading of libraries, on Linux and in the lean-gtk viewer for macOS.
LOADER = re.compile(r"^(dlopen|dlmopen|dlsym|dlvsym|NSAddImage|CFBundle(Create|Load|Get(Function|Data))\w*|lean_dynlib_\w+)$")

# The lean-gtk viewer for Linux speaks to the display itself: no library of X, fonts, drawing or sound may be linked
# (nothing but `BUNDLE.LINUX_LIBS` may) or named among the bytes.
LINUX_GUI_NAMES = re.compile(
    rb"lib(?:X[A-Za-z0-9]*|xcb|xkb|wayland|fontconfig|freetype|harfbuzz|pango|cairo|gtk|gdk|glib|EGL|GL|vulkan"
    rb"|asound|pulse|pipewire|jack|sndfile|openal|SDL)[A-Za-z0-9_+.-]*\.so")

# The lean-gtk viewer for macOS: all that its two programs may link (SRC/NATIVE/macos/gtk/build.sh).
MACOS_GTK_LIBS = {
    "LeanPdfGtk": {"libSystem", "libc++", "libobjc", "AppKit", "QuartzCore", "CoreGraphics", "Foundation",
                   "CoreFoundation", "IOSurface"},
    "worker": {"libSystem", "libc++"}}
MACOS_LIB_NAME = re.compile(r"/System/Library/Frameworks/(\w+)\.framework/(?:Versions/\w+/)?\1"
                            r"|/usr/lib/(lib[\w+]+)(?:\.\w+)?\.dylib")
# Sound and capture beyond `MACOS_LIBS`, as frameworks or as the libraries that carry them for Swift.
MACOS_MEDIA = re.compile(
    r"/(CoreMIDI|MediaToolbox|MediaPlayer|VideoToolbox|OpenAL|PHASE|SoundAnalysis|ShazamKit|ImageCaptureCore|QTKit"
    r"|AudioVideoBridging|ReplayKit|AVFAudio|SpeechRecognition)\.framework/"
    r"|/libswift(AVF|AVKit|CoreAudio|CoreMedia|CoreMIDI|Network|Speech|WebKit)\w*\.dylib")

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
        self.faults: list[str] = []
        self.quiet = quiet

    def ok(self, msg: str) -> None:
        if not self.quiet:
            print(f"OK    {msg}")

    def skip(self, msg: str) -> None:
        if not self.quiet:
            print(f"SKIP  {msg}")

    def info(self, msg: str) -> None:
        if not self.quiet:
            print(f"INFO  {msg}")

    def fail(self, msg: str) -> None:
        self.failed += 1
        self.faults.append(msg)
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


# `callq *0x1750(%rip)  # 0x1423ab068 <__imp_socket>`, or a load of the address into a register.
PE_IMPORT = re.compile(r"<__imp_([^<>+]+)>\s*$")


PE_ADDRESS = re.compile(r"#\s*0x([0-9a-fA-F]+)\b")


def parse_disasm_pe(lines, slots: dict[int, str] | None = None) -> dict[str, set[str]]:
    """The lines of `llvm-objdump -d` of a PE file as {function: {enclosing function}}, `__imp_` left out.
    The import library's own jump to a function (`<socket>: jmpq *...<__imp_socket>`) does not count.
    `slots`: where the import tables keep the address of each function (`BUNDLE.pe`). The name that llvm-objdump
    prints for such a place can be any other symbol there (`fthunk` with GNU's import libraries)."""
    refs: dict[str, set[str]] = {}
    fn = "?"
    for line in lines:
        m = DIS_HEADER.match(line)
        if m:
            fn = m.group(1)
            continue
        at = PE_ADDRESS.search(line) if slots else None
        m = PE_IMPORT.search(line) or DIS_REF[0].search(line)
        name = (slots or {}).get(int(at[1], 16)) if at else None
        name = name or (m.group(1).removeprefix("__imp_") if m else None)
        if name and name != fn:
            refs.setdefault(name, set()).add(fn)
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

def object_findings(nm_undef: list[tuple[str, str, str]], macho: bool,
                    loads: bool = False) -> list[tuple[str, str, str]]:
    """(member, symbol, capability) for every forbidden undefined symbol. `loads`: `LOADER` too."""
    out = []
    for member, typ, name in nm_undef:
        if typ and typ not in ("U", "u", "w", "v"):
            continue
        n = norm(name, macho)
        cap = classify(n) or ("loads libraries" if loads and LOADER.match(n) else None)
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
                      sites: dict[str, set[str]] | None = None, loads: bool = False) -> list[str]:
    """Messages for network references from functions that are not the toolchain's, and
    for forbidden imports with no attributable direct reference that the toolchain's
    libraries do not reference either (`tc_undef`: their undefined symbols). libuv takes
    `getpeername`/`getsockname` by address (a GOT entry, no call instruction), so such an
    import is explained by the runtime; our objects' own address-taking is caught by the
    object-level check, and a Swift call is a direct `bl` to the stub, attributed above.
    `sites`: functions of our objects that may make the calls listed for them (`GTK_SITES`).
    `loads`: the functions of `LOADER` are judged in the same way."""
    msgs = []
    for target, callers in sorted(refs.items()):
        load = loads and LOADER.match(target)
        if not (load or BSD.match(target) or LEANNET.search(target)):
            continue
        bad = sorted(c for c in callers if (c in ours or c not in toolchain)
                     and target not in (sites or {}).get(c, ()))
        if bad:
            shown = ", ".join(bad[:4]) + (f" (+{len(bad) - 4} more)" if len(bad) > 4 else "")
            msgs.append(f"{target} is referenced by our code: {shown}")
    for imp in sorted(imports):
        if (BSD.match(imp) or loads and LOADER.match(imp)) and imp not in refs and imp not in (tc_undef or set()):
            msgs.append(f"{imp} is imported but no direct reference attributes it to the runtime")
    return msgs


def pe_capability(name: str) -> str | None:
    """`classify` for a symbol of a Windows object or program, `__imp_` left out."""
    if WINMEDIA.match(name):
        return "camera, sound or web API"
    if WINAPI.match(name):
        return "network: Windows socket API"
    return classify(name)


def pe_power(name: str) -> str | None:
    """What a function of Windows can do beyond the network and sound (`PE_POWERS`), or None."""
    return next((what for what, rx in PE_POWERS if rx.match(name)), None)


def pe_place(path: Path) -> tuple[str, str] | None:
    """The key of a C object in `PE_SITES`: who built it, and its name."""
    if is_gtk_object(path):
        return "lean-gtk", path.name
    return ("leanpdf", path.name) if path.parts[-4:-1] == (".lake", "build", "c") else None


def pe_table_findings(tables: list[tuple[str, bool, list[str]]]) -> list[str]:
    """The faults of the import tables (`BUNDLE.pe`): DLLs for sound, capture or the web, and what cannot be read."""
    out = [] if tables else ["no imported DLL found"]
    for dll, late, names in tables:
        if dll.lower().removesuffix(".dll") in WINDOWS_DLLS:
            out.append(f"links {dll}{' (late)' if late else ''} (capture/network library)")
        if not names:
            out.append(f"no function found for {dll}: the import table was not understood")
        out += [f"imports from {dll} by number ({n}), which says nothing about the function"
                for n in names if n.startswith("#")]
    return out


def pe_loaded_findings(data: bytes, want: set[str]) -> list[str]:
    """The DLLs named in an object that loads libraries, against its entry in `PE_LOADS`. The end of the text before
    it can look like one more letter of a name in UTF-16."""
    found = {m.decode() for m in re.findall(rb"[\w.-]+\.dll", data, re.I)} | {
        m.decode("utf-16-le") for m in re.findall(rb"(?:[\w.-]\0)+\.\0[dD]\0[lL]\0[lL]\0", data)}
    return [f"names {n}" for n in sorted(found) if n not in want and n[1:] not in want] + [
        f"does not name {n}" for n in sorted(want) if not found & {n} and not any(f[1:] == n for f in found)]


def pe_callsite_findings(refs: dict[str, set[str]], toolchain: set[str], ours: set[str],
                         owners: dict[str, list[set[str]]] | None = None) -> list[str]:
    """Messages for references to a capability from functions that are not the toolchain's. `owners`: for each function
    of our C objects what the objects that define it may call (`PE_SITES`)."""
    msgs = []
    for target, callers in sorted(refs.items()):
        if pe_capability(target):
            bad = sorted(c for c in callers if c in ours or c not in toolchain)
        elif pe_power(target):
            may = {c for c, lists in (owners or {}).items() if all(target in one for one in lists)}
            bad = sorted(c for c in callers if c not in may and (c in ours or c not in toolchain))
        else:
            bad = []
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
                  sites: dict[str, set[str]] | None = None, loads: bool = False) -> set[str]:
    """Object-level check; returns the symbols our objects define (for attribution).
    For the lean-gtk viewer only: `in_binary`, the symbols of the binary, turns on the rules for
    lean-gtk's C objects, and `sites` receives the functions that may make socket calls."""
    defined: set[str] = set()
    owners: dict[str, int] = {}
    missing = [o for o in objs if not o.exists()]
    if not objs:
        rep.fail(f"{label}: the link command names no object")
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
        bad = object_findings(undef, macho, loads)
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
               "capture or network symbol" + (", and none loads a library" if loads else "") +
               ("" if in_binary is None else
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
             gtk: bool = False, dll_dir: Path | None = None, table: bool = False) -> None:
    """The checks of a program for Windows. `gtk`: the lean-gtk viewer. `dll_dir`: where the DLLs are that come
    with the program (only the Tk viewer has any). `table`: print the imports and who uses what is looked for."""
    nm, objdump = pe_tool("llvm-nm"), pe_tool("llvm-objdump")
    if nm is None or objdump is None:
        rep.fail(f"{label}: llvm-nm or llvm-objdump not found (LEANPDF_CLANG64, PATH)")
        return
    if not rep.quiet:
        print(f"--    {label}: {path}")
    before = rep.failed
    try:
        syms = pe_symbols(nm, path)
        in_binary = {n for t, n in syms if t != "U"}
        if len(in_binary) < 2:
            rep.fail(f"{label}: no symbol table (stripped?), nothing can be attributed")
            return
        # 1. object level
        ours: set[str] = set()
        owners: dict[str, list[set[str]]] = {}  # function -> what each object that defines it may call
        listed: set[str] = set()                # what the linked objects of ours may call
        if not objs:
            rep.fail(f"{label}: no Lake link command (.rsp) for the object-level check")
        for o in objs or []:
            if not o.exists():
                rep.fail(f"{label}: link input missing: {o} (stale build?)")
                continue
            osyms = pe_symbols(nm, o)
            defined = {n for t, n in osyms if t not in ("U", "w", "v")}
            ours |= defined
            if gtk and is_gtk_object(o) and not {n for t, n in osyms if t in "TDBR"} & in_binary:
                continue  # the linker dropped it
            # An `__imp_` name of our own stands before the function of Windows: that counts as a use of it.
            used = {n for t, n in osyms if t in ("U", "w", "v")} | {
                n.removeprefix("__imp_") for n in defined if n.startswith("__imp_")}
            place = pe_place(o)
            may = set(PE_SITES.get(place, ()))
            listed |= may
            for n in defined:
                owners.setdefault(n, []).append(may)
            for n in sorted(used):
                cap = pe_capability(n) or (pe_power(n) if n not in may else None)
                if cap:
                    rep.fail(f"{label}: object {o} references {n} ({cap})")
            for n in sorted(may - used):
                rep.fail(f"{label}: object {o} no longer references {n}: take it out of PE_SITES")
            if place in PE_LOADS:
                for m in pe_loaded_findings(o.read_bytes(), PE_LOADS[place]):
                    rep.fail(f"{label}: object {o} loads libraries and {m}")
        if rep.failed == before:
            rep.ok(f"{label}: {len(objs or [])} object(s)/archive(s) of our code reference no capture or "
                   "network symbol, and of what else is looked for (PE_SITES) " +
                   (", ".join(sorted(listed)) or "nothing"))
        # 3. DLLs, late ones too, and their functions
        try:
            prog = BUNDLE.pe(path.read_bytes())
            tables = prog["imports"]
        except BUNDLE.Bad as e:
            rep.fail(f"{label}: {e}")
            return
        bad = pe_table_findings(tables)
        beside = [d for d, _l, _n in tables if not BUNDLE.WINDOWS_DLLS.fullmatch(d)
                  and d.lower().removesuffix(".dll") not in WINDOWS_DLLS]
        if dll_dir is None:
            bad += [f"links {d}, which is not among the parts of Windows that it may use" for d in beside]
        for b in bad:
            rep.fail(f"{label}: {b}")
        if not bad:
            rep.ok(f"{label}: {len(tables)} DLLs, none for sound, capture or the web; " +
                   (f"not part of Windows: {', '.join(beside)}" if beside else "all are part of Windows"))
        # 4. symbols
        imported = {n for _d, _l, names in tables for n in names}
        names = {n.removeprefix("__imp_") for n in in_binary} | imported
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
        libs = [] if prefix is None else (sorted((prefix / "lib" / "lean").glob("*.a")) +
                                          sorted((prefix / "lib").glob("*.a")))
        if not libs:
            rep.fail(f"{label}: the Lean toolchain's libraries were not found under {prefix}")
            return
        # The start code (crt2.o, crtbegin.o, ...) is the toolchain's too.
        tc = [s for a in libs + sorted((prefix / "lib").glob("crt*.o")) if not a.name.endswith(".dll.a")
              for s in pe_symbols(nm, a)]
        toolchain = {n for t, n in tc if t not in ("U", "w", "v")}
        tc_undef = {n for t, n in tc if t in ("U", "w", "v")}
        with subprocess.Popen([objdump, "-d", "--no-show-raw-insn", str(path)], stdout=subprocess.PIPE,
                              text=True, errors="replace") as p:
            refs = parse_disasm_pe((line.rstrip("\r\n") for line in p.stdout), prog["slots"])
        if p.returncode != 0:
            raise ToolError(f"llvm-objdump -d: exit {p.returncode}")
        msgs = pe_callsite_findings(refs, toolchain, ours, owners)
        # What is imported must have a user: a call, or an object that takes the address.
        msgs += [f"{n} is imported, and neither the runtime nor a listed object of ours refers to it"
                 for n in sorted(imported) if (pe_capability(n) or pe_power(n)) and n not in refs
                 and n not in tc_undef and n not in listed]
        for m in msgs:
            rep.fail(f"{label}: {m}")
        n = sum(len(v) for k, v in refs.items() if pe_capability(k))
        if n == 0:
            rep.fail(f"{label}: not one call of libuv's sockets was found: the disassembly was not understood")
        elif not msgs:
            rep.ok(f"{label}: all {n} functions with a network call are in the Lean toolchain's runtime; what else is "
                   "looked for is called there or in our listed objects")
        if table and not rep.quiet:
            for dll, late, dnames in tables:
                print(f"      {dll}{' (late)' if late else ''}: {' '.join(sorted(dnames))}")
            for what, k in sorted((pe_capability(k) or pe_power(k) or "", k) for k in imported | set(refs)):
                if what:
                    who = refs.get(k, set())
                    own = sorted(who & ours)
                    print(f"      {what}: {k}: " + (f"{len(who - ours)} function(s) of the runtime" if who else
                          "no call found") + (f" ({', '.join(sorted(who - ours)[:3])})" if who - ours else "") +
                          (f", ours: {', '.join(own)}" if own else ""))
        if dll_dir is not None:
            check_toolkit(rep, label, beside, dll_dir, table)
    except (ToolError, OSError) as e:
        rep.fail(f"{label}: {e}")


def check_toolkit(rep: Report, label: str, dlls: list[str], folder: Path, table: bool = False) -> None:
    """The DLLs that come with a program for Windows (Tcl, Tk and what these need). They are trusted code of others:
    what they can do is printed, not judged, but for sound, capture and the web, which are refused here too."""
    if not dlls:
        rep.fail(f"{label}: a folder of DLLs was given, and the program links none that is not part of Windows")
    todo, seen = list(dlls), set()
    while todo:
        dll = todo.pop(0)
        if dll.lower() in seen:
            continue
        seen.add(dll.lower())
        path = next((f for f in folder.glob("*") if f.name.lower() == dll.lower()), None)
        if path is None:
            rep.fail(f"{label}: {dll} is neither in {folder} nor a known part of Windows")
            continue
        data = path.read_bytes()
        try:
            tables = BUNDLE.pe(data)["imports"]
        except BUNDLE.Bad as e:
            rep.fail(f"{label}: {dll}: {e}")
            continue
        names = {n for _d, _l, ns in tables for n in ns}
        bad = pe_table_findings(tables) + [f"imports {n}" for n in sorted(names) if WINMEDIA.match(n)] + \
            pe_byte_findings(data) + [f"contains {s!r}" for s in raw_findings(data)]
        for b in bad:
            rep.fail(f"{label}: {dll}: {b}")
        todo += [d for d, _l, _n in tables
                 if not BUNDLE.WINDOWS_DLLS.fullmatch(d) and not TOOLKIT_DLLS.fullmatch(d)
                 and d.lower().removesuffix(".dll") not in WINDOWS_DLLS]
        can: dict[str, list[str]] = {}
        for n in sorted(names):
            what = "uses the network" if pe_capability(n) else pe_power(n)
            if what:
                can.setdefault(what, []).append(n)
        if not bad:
            rep.ok(f"{label}: {dll}: no sound, capture or web library")
        rep.info(f"{label}: {dll} is trusted, not judged: " + ("; ".join(
            f"{w} ({', '.join(ns)})" for w, ns in can.items()) or "nothing else that is looked for"))
        if table and not rep.quiet:
            for d, late, ns in tables:
                print(f"      {dll} <- {d}{' (late)' if late else ''}: {' '.join(sorted(ns))}")


# ---------------------------------------------------------------------------------------
# The lean-gtk viewer: libraries

def tbd_reexports(text: str) -> dict[str, list[str]]:
    """The libraries that each library of an SDK's text file (`.tbd`, version 4) passes on: {name: [names]}."""
    out: dict[str, list[str]] = {}
    for doc in re.split(r"^--- *!tapi-tbd.*$", text, flags=re.M)[1:]:
        name = re.search(r"^install-name: *['\"]?([^'\"\s]+)", doc, re.M)
        block = re.search(r"^reexported-libraries:(.*?)(?=^\S|\Z)", doc, re.M | re.S)
        if name:
            out[name[1]] = [w.strip("'\"") for ls in re.findall(r"libraries: *\[([^\]]*)\]", block[1] if block else "")
                            for w in re.split(r"[\s,]+", ls) if w]
    return out


# Apple's own libraries that pass on a library for the network: every program with AppKit gets this one. It passes only
# if the program uses nothing of what the second one exports, by the SDK's list and not by our names. There is no such
# exception for sound and capture.
MACOS_PASSED_ON = {(f"/System/Library/Frameworks/{a}.framework/Versions/A/{a}", f"/System/Library/Frameworks/{b}.framework/Versions/A/{b}")
                   for a, b in [("CoreServices", "CFNetwork")]}


def tbd_exports(text: str, lib: str) -> set[str]:
    """The names that `lib` itself exports by an SDK's text file, as they stand in a program."""
    out: set[str] = set()
    for doc in re.split(r"^--- *!tapi-tbd.*$", text, flags=re.M)[1:]:
        name = re.search(r"^install-name: *['\"]?([^'\"\s]+)", doc, re.M)
        if not name or name[1] != lib:
            continue
        for block in re.findall(r"^(?:re)?exports:(.*?)(?=^\S|\Z)", doc, re.M | re.S):
            for kind, names in re.findall(r"([\w-]+): *\[([^\]]*)\]", block):
                words = [w.strip("'\"") for w in re.split(r"[\s,]+", names) if w]
                if kind == "objc-classes":
                    out |= {f"_OBJC_{c}_$_{w}" for w in words for c in ("CLASS", "METACLASS")}
                elif kind == "objc-eh-types":
                    out |= {f"_OBJC_EHTYPE_$_{w}" for w in words}
                elif kind == "objc-ivars":
                    out |= {f"_OBJC_IVAR_$_{w}" for w in words}
                elif kind != "targets":
                    out |= set(words)
    return out


def macho_undefined(data: bytes) -> set[str]:
    """The names that a program for 64 bits takes from its libraries, from its symbol table."""
    out: set[str] = set()
    if data[:4] != b"\xcf\xfa\xed\xfe":
        return out
    pos = 32
    for _ in range(struct.unpack_from("<I", data, 16)[0]):
        cmd, size = struct.unpack_from("<II", data, pos)
        if cmd == 2:  # LC_SYMTAB
            symoff, count, stroff, _strsize = struct.unpack_from("<4I", data, pos + 8)
            for i in range(count):
                strx, kind = struct.unpack_from("<IB", data, symoff + 16 * i)
                if not kind & 0xE0 and kind & 0x0F == 1:  # external and undefined, no debugging entry
                    at = stroff + strx
                    out.add(data[at:data.index(b"\0", at)].decode(errors="replace"))
        pos += size
    return out


def macos_media(lib: str) -> bool:
    return bool(MACOS_LIBS.search(lib) or MACOS_MEDIA.search(lib))


def check_passed_on(rep: Report, label: str, data: bytes, via: str, lib: str, files: list[Path]) -> None:
    """`MACOS_PASSED_ON`: the program takes no name that `lib` exports. What cannot be read is a failure."""
    exports: set[str] = set()
    for f in files:
        if f.is_file():
            exports |= tbd_exports(f.read_text(encoding="utf-8", errors="replace"), lib)
    wanted = macho_undefined(data)
    if not exports or not wanted:
        rep.fail(f"{label}: {via} passes on {lib}, and {'its names' if not exports else 'the names in the program'} "
                 "cannot be read")
    elif used := sorted(exports & wanted):
        rep.fail(f"{label}: uses {', '.join(used[:8])} of {lib}, which {via} passes on")
    else:
        rep.ok(f"{label}: uses none of the {len(exports)} names of {lib}, which {via} passes on "
               f"({len(wanted)} names taken from libraries)")


def check_macos_gtk(rep: Report, label: str, path: Path, sdk: Path | None, table: bool = False) -> None:
    """The libraries of a program of LeanPdfGtk.app: only those of `MACOS_GTK_LIBS`, however they are linked, and none
    that passes on a library for sound or capture. The SDK's text files say what passes on what: on a Mac the
    system's libraries are not files."""
    before = rep.failed
    data = path.read_bytes()
    try:
        prog = BUNDLE.macho(data)
    except BUNDLE.Bad as e:
        rep.fail(f"{label}: {e}")
        return
    libs = list(zip(prog["libs"], prog["how"]))
    if not libs:
        rep.fail(f"{label}: no linked library found: the load commands were not understood")
    allowed = MACOS_GTK_LIBS.get(path.name)
    if allowed is None:
        rep.fail(f"{label}: a program or library that LeanPdfGtk.app should not have")
        allowed = set()
    for lib, how in libs:
        m = MACOS_LIB_NAME.fullmatch(lib)
        manner = f" ({how})" if how else ""
        if macos_media(lib):
            rep.fail(f"{label}: links {lib}{manner} (sound, capture or network library)")
        elif not m or (m[1] or m[2]) not in allowed:
            rep.fail(f"{label}: links {lib}{manner}, which is not in its list (MACOS_GTK_LIBS)")
    linked = " ".join(prog["libs"]).encode()
    for m in sorted(set(re.findall(rb"(?<![\w.])(\w+)\.framework", data))):
        if m + b".framework" not in linked and macos_media(f"/{m.decode(errors='replace')}.framework/"):
            rep.fail(f"{label}: names {m.decode()}.framework among its bytes")
    # what they pass on
    if sdk is None or not sdk.is_dir():
        rep.fail(f"{label}: no macOS SDK found (xcrun, --sdk): what the libraries pass on cannot be read")
        return
    known: dict[str, list[str]] = {}
    reached: dict[str, str] = {}
    unread = []
    todo = [(lib, "") for lib, _h in libs]
    while todo:
        lib, via = todo.pop(0)
        if lib in reached:
            continue
        reached[lib] = via
        if lib not in known:
            tbd = sdk / (lib.removesuffix(".dylib") + ".tbd").lstrip("/")
            if tbd.is_file():
                found = tbd_reexports(tbd.read_text(encoding="utf-8", errors="replace"))
                known.update(found)
                if found:  # the file may give the library its full name (libc++.tbd: libc++.1.dylib)
                    known.setdefault(lib, next(iter(found.values())))
        if lib in known:
            todo += [(x, lib) for x in known[lib]]
            for x in dict.fromkeys(known[lib]):  # each way to it, not only the first
                if (lib, x) in MACOS_PASSED_ON:
                    check_passed_on(rep, label, data, lib, x, [sdk / (y + ".tbd").lstrip("/") for y in (x, lib)])
                elif macos_media(x):
                    rep.fail(f"{label}: {lib} passes on {x} (sound, capture or network library)")
        elif via:
            unread.append(lib)
        else:
            rep.fail(f"{label}: the SDK has no readable text file for {lib}")
    if rep.failed == before:
        rep.ok(f"{label}: {len(libs)} libraries, all in its list; what they pass on ({len(reached) - len(libs)} more) "
               "is no library for sound or capture" + (f"; not in the SDK: {', '.join(unread)}" if unread else ""))
    if table and not rep.quiet:
        for lib, how in libs:
            print(f"      {lib}{f' ({how})' if how else ''}")
        for lib, via in reached.items():
            if via:
                print(f"      {via} -> {lib}")


def check_linux_gtk(rep: Report, label: str, path: Path, libs: list[str]) -> None:
    """The libraries of the lean-gtk viewer for Linux: the C library's own, and no other one named."""
    bad = [f"links {lib}, which is not a part of the C library" for lib in libs if not BUNDLE.LINUX_LIBS.fullmatch(lib)]
    bad += [f"names {n.decode()} among its bytes" for n in sorted(set(LINUX_GUI_NAMES.findall(path.read_bytes())))]
    for b in bad:
        rep.fail(f"{label}: {b}")
    if not bad:
        rep.ok(f"{label}: only the C library ({', '.join(libs)}); no library of X, fonts or sound is named")


def check_binary(rep: Report, label: str, path: Path, objs: list[Path] | None,
                 toolchain: tuple[set[str], set[str]] | None, extra_ours: set[str] | None = None,
                 gtk: bool = False, must: bool = False, loads: bool = False, table: bool = False) -> None:
    """The checks of an ELF or Mach-O program. `gtk`: the lean-gtk viewer. `must`: what cannot be looked at is a
    failure, not a SKIP (`--require`). `loads`: judge the loading of libraries too; so it is for every ELF file."""
    unseen = rep.fail if must else rep.skip
    kind = file_kind(path)
    if kind not in ("elf", "macho"):
        rep.fail(f"{label}: {path} is not an ELF or Mach-O executable")
        return
    macho = kind == "macho"
    on_mac = sys.platform == "darwin"
    if macho and not on_mac:
        unseen(f"{label}: Mach-O binary on a non-macOS host, not analysed")
        return
    if not macho and on_mac:
        unseen(f"{label}: ELF binary on macOS, not analysed")
        return
    tools = ["nm", "otool"] if macho else ["nm", "objdump", "readelf"]
    absent = [t for t in tools if not have(t)]
    if absent:
        unseen(f"{label}: tool(s) {', '.join(absent)} not found")
        return
    if not rep.quiet:
        print(f"--    {label}: {path}")
    loads = loads or not macho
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
            ours |= check_objects(rep, label, objs, macho, in_binary, sites, loads)
    elif objs is None:
        unseen(f"{label}: no Lake link command (.rsp) for the object-level check")
    else:
        ours |= check_objects(rep, label, objs, macho, loads=loads)
    try:
        # 3. linked libraries
        libs = (parse_otool_l(run(["otool", "-L", str(path)])) if macho
                else parse_needed(run(["readelf", "-d", str(path)])))
        bad = lib_findings(libs, macho)
        for lib in bad:
            rep.fail(f"{label}: links {lib} (capture/network library)")
        if not libs:
            rep.fail(f"{label}: no linked library found: the output of {tools[-1]} was not understood")
        elif not bad:
            rep.ok(f"{label}: {len(libs)} linked libraries, none for capture or network")
        if table and not rep.quiet:
            for lib in libs:
                print(f"      {lib}")
        if gtk and not macho:
            check_linux_gtk(rep, label, path, libs)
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
        if len(syms) < 2:
            rep.fail(f"{label}: no symbol table (stripped?), nothing can be attributed")
        elif not hits:
            rep.ok(f"{label}: {len(syms)} symbols, no capture or network API")
        # 5. raw strings
        raw = raw_findings(path.read_bytes())
        for s in raw:
            rep.fail(f"{label}: contains the string {s!r} (capture/network API name)")
        if not raw:
            rep.ok(f"{label}: no capture/network API name among its bytes")
        # 2. call sites
        if toolchain is None:
            unseen(f"{label}: Lean toolchain libraries not found, call-site attribution skipped")
            return
        imports = {norm(n, macho) for _m, t, n in parse_nm(nm_text(path, "-u") if macho
                   else nm_text(path, "-D", "-u"))}
        refs = parse_disasm(disassemble(path, macho), macho)
        msgs = callsite_findings(refs, imports, toolchain[0], ours, toolchain[1], sites, loads)
        for m in msgs:
            rep.fail(f"{label}: {m}")
        n = sum(len(v) for k, v in refs.items() if BSD.match(k) or LEANNET.search(k))
        if table and not rep.quiet:
            for k in sorted(refs):
                if BSD.match(k) or LEANNET.search(k) or loads and LOADER.match(k):
                    print(f"      {k}: called by {', '.join(sorted(refs[k])[:6])}")
        if n == 0:
            rep.fail(f"{label}: not one network call of the runtime was found: the disassembly was not understood")
        elif not msgs:
            rep.ok(f"{label}: all {n} network call sites in the binary are in the Lean "
                   "toolchain's runtime" + (f" or lean-gtk's {', '.join(sorted(sites))}" if gtk
                   else ", none in our code") + ("; so is every loading of a library" if loads else ""))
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


def macos_sdk(given: str | None) -> Path | None:
    """The macOS SDK: its text files say which libraries the system's libraries pass on."""
    if given:
        return Path(given)
    if not have("xcrun"):
        return None
    try:
        return Path(run(["xcrun", "--sdk", "macosx", "--show-sdk-path"]).strip())
    except ToolError:
        return None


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


SELFTEST_PE = {
    # what the Lean runtime stands for: libuv's sockets, Lean's process, mimalloc's LoadLibrary, libuv's registry
    "rt.c": "IMP int WSAStartup(int, void *), socket(int, int, int), CreateProcessA(void *), LoadLibraryA(void *),\n"
            "  RegCloseKey(void *);\n"
            "int rt_open(void) { return WSAStartup(2, 0) + socket(2, 1, 0); }\n"
            "int rt_rest(void) { return CreateProcessA(0) + LoadLibraryA(0) + RegCloseKey(0); }\n",
    "main.c": "int rt_open(void), rt_rest(void), ours(void);\nint start(void) { return rt_open() + rt_rest() + ours(); }\n",
    "worker_sandbox.c": "IMP int CreateProcessW(void *);\nint ours(void) { return CreateProcessW(0); }\n",
    "spawn.c": "IMP int CreateProcessW(void *);\nint ours(void) { return CreateProcessW(0); }\n",
    "registry.c": "IMP int RegSetValueExW(void *);\nint ours(void) { return RegSetValueExW(0); }\n",
    "load.c": "IMP int LoadLibraryW(void *);\nint ours(void) { return LoadLibraryW(0); }\n",
    "socket.c": "IMP int WSASocketW(int);\nint ours(void) { return WSASocketW(0); }\n",
    "address.c": "IMP int WinExec(void *, int);\nint (*volatile p)(void *, int) = WinExec;\nint ours(void) { return p != 0; }\n",
    "stand.c": "int ours(void) { return 0; }\nvoid *__imp_CreateProcessA = (void *)ours;\n",
    "sound.c": "IMP int waveInOpen(void *);\nint ours(void) { return waveInOpen(0); }\n",
    "number.c": "IMP int five(void *);\nint ours(void) { return five(0); }\n",
    "other.c": "IMP int hello(void *);\nint ours(void) { return hello(0); }\n",
    "more/worker_sandbox.c": "IMP int CreateProcessW(void *), LoadLibraryW(void *);\n"
                             "int ours(void) { return CreateProcessW(0) + LoadLibraryW(0); }\n",
    "less/worker_sandbox.c": "int ours(void) { return 0; }\n",
    "lgtk_uia.c": "IMP int LoadLibraryExW(void *, void *, int), GetProcAddress(int, void *);\n"
                  "int ours(void) { return GetProcAddress(LoadLibraryExW((void *)L\"UIAutomationCore.dll\", 0, 0)\n"
                  "  + LoadLibraryExW((void *)L\"oleaut32.dll\", 0, 0), \"f\"); }\n",
    "evil/lgtk_uia.c": "IMP int LoadLibraryExW(void *, void *, int), GetProcAddress(int, void *);\n"
                  "int ours(void) { return GetProcAddress(LoadLibraryExW((void *)L\"UIAutomationCore.dll\", 0, 0)\n"
                  "  + LoadLibraryExW((void *)L\"oleaut32.dll\", 0, 0) + LoadLibraryExW((void *)L\"planted.dll\", 0, 0), \"f\"); }\n",
    "lgtk_wasapi.c": "IMP int CoCreateInstance(void *);\nint lgtk_wasapi_open(void) { return CoCreateInstance(0); }\n",
    "wasapi.c": "int lgtk_wasapi_open(void);\nint ours(void) { return lgtk_wasapi_open(); }\n",
}


def unmatched(faults: list[str], want: tuple[str, ...]) -> str:
    """'' if each text of `want` is in a fault of its own and there is no other fault; else what is left over."""
    rest = list(faults)
    for w in want:
        hit = next((f for f in rest if w in f), None)
        if hit is not None:
            rest.remove(hit)
        else:
            rest.append(f"(not found: {w})")
    return "; ".join(rest)


def pe_compiler() -> list[str] | None:
    """A compiler for Windows programs whose linker is LLVM's: CLANG64's, or the system's clang with MinGW's libraries."""
    tool = pe_tool("clang") if os.environ.get("LEANPDF_CLANG64") else shutil.which("clang")
    if tool is None or pe_tool("llvm-nm") is None or pe_tool("llvm-dlltool") is None:
        return None
    return [tool, "--target=x86_64-w64-windows-gnu" if os.environ.get("LEANPDF_CLANG64") else "--target=x86_64-w64-mingw32",
            "-fuse-ld=lld"]


def self_test_pe(d: Path, cc: list[str], expect) -> None:
    """The whole check of a program for Windows, on small real programs, compiled in `d`."""
    for name, src in SELFTEST_PE.items():
        (d / name).parent.mkdir(parents=True, exist_ok=True)
        (d / name).write_text("#define IMP __declspec(dllimport)\n" + src)
        run([*cc, "-w", "-O1", "-fno-builtin", "-c", "-o", str(d / name[:-2]) + ".o", str(d / name)])
    prefix = d / "toolchain"
    (prefix / "lib" / "lean").mkdir(parents=True)
    run([pe_tool("llvm-ar") or "ar", "rcs", str(prefix / "lib" / "lean" / "libleanrt.a"), str(d / "rt.o")])
    for dll, line in (("winmm", "waveInOpen"), ("other", "five @5 NONAME"), ("tcl90", "hello")):
        (d / f"{dll}.def").write_text(f"LIBRARY {dll}.dll\nEXPORTS\n{line}\n")
        run([pe_tool("llvm-dlltool") or "", "-m", "i386:x86-64", "-d", str(d / f"{dll}.def"), "-l", str(d / f"{dll}.a")])
    count = 0

    def scan(*parts: str, flags: tuple[str, ...] = (), gtk: bool = False, dll_dir: Path | None = None,
             lib: Path | None = prefix, listed: bool = True, change=None) -> list[str]:
        """The faults of the program made of main.c and `parts`: 'ours/x.o' stands where Lake puts our C objects,
        'gtk/x.o' where it puts lean-gtk's."""
        nonlocal count
        count += 1
        top = d / f"case{count}"
        objs = []
        library = top / "libgtk.a"  # the linker takes of a library only the objects that are used
        for p in ("main.o", *parts):
            place, _, src = p.partition(":")
            to = {"ours": top / ".lake" / "build" / "c",
                  "gtk": top / "lean-gtk" / ".lake" / "build" / "c"}.get(place, top)
            to.mkdir(parents=True, exist_ok=True)
            shutil.copy(d / (src or p), to / Path(src or p).name)
            objs.append(to / Path(src or p).name)
        exe = top / "program.exe"
        inner = [str(o) for o in objs if is_gtk_object(o)]
        run([pe_tool("llvm-ar") or "ar", "rcs", str(library), *inner])
        run([*cc, "-nostdlib", "-Wl,-e,start", "-Wl,--gc-sections", *flags, "-o", str(exe), *(str(o) for o in objs if str(o) not in inner), str(library),
             str(prefix / "lib" / "lean" / "libleanrt.a"), *(str(d / f"{n}.a") for n in ("winmm", "other", "tcl90")),
             "-lole32", "-ladvapi32", "-lws2_32", "-ldelayimp", "-lmingwex", "-lmingw32", "-lmsvcrt", "-lkernel32"])
        if change:
            exe.write_bytes(change(exe.read_bytes()))
        rep = Report(quiet=True)
        check_pe(rep, "p", exe, objs if listed else None, lib, gtk=gtk, dll_dir=dll_dir)
        return rep.faults

    def case(what: str, faults: list[str], *want: str) -> None:
        rest = unmatched(faults, want)
        expect(f"pe, real: {what}", not rest, rest)

    ws = "ours:worker_sandbox.o"
    case("the runtime's sockets, process, library and registry pass, and the worker's second start", scan(ws))
    case("CreateProcessW in another object (object and call site)", scan("spawn.o"),
         "spawn.o references CreateProcessW (starts programs)", "CreateProcessW is referenced by our code: ours")
    case("a registry write", scan("registry.o"), "RegSetValueExW (uses the registry)", "RegSetValueExW is referenced")
    case("LoadLibraryW", scan("load.o"), "LoadLibraryW (loads libraries)", "LoadLibraryW is referenced")
    case("a socket", scan("socket.o"), "WSASocketW (network", "WSASocketW is referenced")
    case("the address of WinExec, never called", scan("address.o"), "WinExec (starts programs)",
         "WinExec is imported, and neither")
    case("a name of ours in the place of CreateProcessA", scan("stand.o"), "stand.o references CreateProcessA")
    case("a call that a listed object may not make", scan("ours:more/worker_sandbox.o"),
         "worker_sandbox.o references LoadLibraryW", "LoadLibraryW is referenced")
    case("a listed call that is gone", scan("ours:less/worker_sandbox.o"), "no longer references CreateProcessW")
    case("winmm.dll", scan("sound.o"), "sound.o references waveInOpen", "links winmm.dll (capture", "symbol waveInOpen",
         "names winmm.dll", "waveInOpen is referenced")
    late = scan("sound.o", flags=("-Wl,--delayload=winmm.dll",))
    expect("pe, real: winmm.dll as a late import", any("links winmm.dll (late)" in f for f in late), str(late))
    case("an import by number", scan("number.o"), "from other.dll by number (#5)", "links other.dll, which is not")
    case("the loader of lean-gtk's screen reader object passes", scan("gtk:lgtk_uia.o", gtk=True))
    case("the same object names another DLL", scan("gtk:evil/lgtk_uia.o", gtk=True), "names planted.dll")
    case("lean-gtk's sound shim, dropped by the linker, passes", scan(ws, "gtk:lgtk_wasapi.o", gtk=True))
    case("the sound shim in the program", scan("wasapi.o", "gtk:lgtk_wasapi.o", gtk=True),
         "lgtk_wasapi.o references CoCreateInstance", "symbol lgtk_wasapi_open", "CoCreateInstance is referenced")
    case("a stripped program", scan(ws, flags=("-Wl,-s",)), "no symbol table")
    case("no link command", scan(ws, listed=False), "no Lake link command", "CreateProcessW is referenced")
    case("no toolchain", scan(ws, lib=d / "nowhere"), "toolchain's libraries were not found")
    case("a program without its import table", scan(ws, change=lambda b: BUNDLE.without_imports(b)),
         "no imported DLL found")
    # the DLLs that come with the Tk viewer
    dlls = d / "dlls"
    dlls.mkdir()
    case("a DLL that Windows does not have", scan("other.o"), "links tcl90.dll, which is not")
    case("the same, and it is not in its folder", scan("other.o", dll_dir=dlls), "tcl90.dll is neither in")
    run([*cc, "-nostdlib", "-shared", "-Wl,-e,ours", "-o", str(dlls / "tcl90.dll"), str(d / "socket.o"), "-lws2_32"])
    case("Tcl's DLL with a socket is told, not refused", scan("other.o", dll_dir=dlls))
    run([*cc, "-nostdlib", "-shared", "-Wl,-e,ours", "-o", str(dlls / "tcl90.dll"), str(d / "sound.o"), str(d / "winmm.a")])
    case("Tcl's DLL with sound", scan("other.o", dll_dir=dlls), "tcl90.dll: links winmm.dll", "tcl90.dll: imports waveInOpen",
         "tcl90.dll: names winmm.dll")
    case("a folder of DLLs for a program that has none", scan(ws, dll_dir=dlls), "links none that is not part of Windows")
    env = {k: os.environ.get(k) for k in ("PATH", "LEANPDF_CLANG64")}
    os.environ.update(PATH=str(d / "nowhere"), LEANPDF_CLANG64="")
    try:
        rep = Report(quiet=True)
        check_pe(rep, "p", d / "case1" / "program.exe", [], prefix)
    finally:
        for k, v in env.items():
            if v is None:
                del os.environ[k]
            else:
                os.environ[k] = v
    case("no tool to read with", rep.faults, "llvm-nm or llvm-objdump not found")


SELFTEST_SDK = {  # library -> what it passes on
    "/usr/lib/libSystem.B.dylib": ["/usr/lib/system/libsystem_c.dylib"],
    "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit":
        ["/System/Library/PrivateFrameworks/UIFoundation.framework/Versions/A/UIFoundation"],
    "/System/Library/Frameworks/AudioToolbox.framework/Versions/A/AudioToolbox": [],
    "/System/Library/Frameworks/AVFoundation.framework/Versions/A/AVFoundation": []}


def write_sdk(top: Path, libs: dict[str, list[str]]) -> Path:
    """A small SDK: text files as Apple's (version 4), good enough to link with and to read."""
    for name, passes in libs.items():
        stem = top / (name.removesuffix(".dylib") + ".tbd").lstrip("/")
        stem.parent.mkdir(parents=True, exist_ok=True)
        text = f"--- !tapi-tbd\ntbd-version: 4\ntargets: [ x86_64-macos, arm64-macos ]\ninstall-name: '{name}'\n"
        if passes:
            text += "reexported-libraries:\n  - targets: [ x86_64-macos,\n      arm64-macos ]\n    libraries: [ " + \
                ",\n      ".join(f"'{x}'" for x in passes) + " ]\n"
        text += f"exports:\n  - targets: [ x86_64-macos, arm64-macos ]\n    symbols: [ _{stem.stem.split('.')[0]}_f" \
                f"{', dyld_stub_binder' if 'libSystem' in name else ''} ]\n"
        # Apple's files hold the private libraries that they pass on.
        text += "".join(f"--- !tapi-tbd\ntbd-version: 4\ntargets: [ x86_64-macos, arm64-macos ]\ninstall-name: '{x}'\n"
                        for x in passes if x not in libs) + "...\n"
        stem.write_text(text)
        if "/Frameworks/" in name:  # as the linker looks for a framework, without the links of the real SDK
            shutil.copy(stem, stem.parents[2] / stem.name)
    return top


def self_test_macho(d: Path, expect) -> bool:
    """The libraries of LeanPdfGtk.app, on small real Mach-O programs: linked by clang on a Mac, elsewhere by
    LLVM's linker. False if there is no linker."""
    ld = next((t for t in ("ld64.lld", "ld64.lld-19", "ld64.lld-18") if have(t)), None)
    mac = sys.platform == "darwin"
    if sys.platform == "win32" or not have("clang") or not (mac or ld):
        return False
    sdk = write_sdk(d / "sdk", SELFTEST_SDK)
    (d / "m.c").write_text("extern int WANT(void);\nconst char *volatile s = TEXT;\nint main(void) { return WANT() + s[0]; }\n")
    (d / "l.c").write_text("int helper_f(void) { return 1; }\n")

    def link(name: str, *libs: str, want: str = "AppKit_f", text: str = "", dylib: bool = False) -> Path:
        out = d / f"{len(list(d.iterdir()))}" / name
        out.parent.mkdir()
        obj = out.with_suffix(".o")
        run(["clang", "--target=arm64-apple-macos15.0", f"-DWANT={want}", f'-DTEXT="{text}"', "-c", "-o", str(obj),
             str(d / ("l.c" if dylib else "m.c"))])
        # The same stubs on a Mac: the program is never started.
        cmd = (["ld"] if mac else [ld or ""]) + ["-arch", "arm64", "-platform_version", "macos", "15.0", "15.0",
                                                 "-syslibroot", str(sdk)]
        cmd += ["-dylib", "-install_name", f"@rpath/{name}"] if dylib else []
        run([*cmd, "-o", str(out), str(obj), *libs, "-lSystem.B"])
        return out

    def case(what: str, path: Path, *want: str, sdk: Path | None = sdk) -> None:
        rep = Report(quiet=True)
        check_macos_gtk(rep, "a", path, sdk)
        rest = unmatched(rep.faults, want)
        expect(f"macho, real: {what}", not rest, rest)

    fine = link("LeanPdfGtk", "-framework", "AppKit")
    case("AppKit and the C library pass", fine)
    case("AppKit is not for the worker", link("worker", "-framework", "AppKit"), "AppKit, which is not in its list")
    case("AudioToolbox", link("LeanPdfGtk", "-framework", "AppKit", "-framework", "AudioToolbox", want="AudioToolbox_f"),
         "AudioToolbox (sound")
    case("AudioToolbox, linked weakly and used by nothing",
         link("LeanPdfGtk", "-framework", "AppKit", "-weak_framework", "AudioToolbox"),
         "AudioToolbox (weak) (sound")
    helper = link("libhelper.dylib", "-reexport_framework", "AVFoundation", dylib=True)
    rep = Report(quiet=True)  # LLVM's linker writes a plain load command for AVFoundation too, Apple's does not
    check_macos_gtk(rep, "a", helper, sdk)
    expect("macho, real: a library in the bundle that passes on AVFoundation",
           all(any(w in f for f in rep.faults) for w in ("should not have", "AVFoundation (re-exported) (sound")),
           str(rep.faults))
    case("the program that links that library", link("LeanPdfGtk", "-framework", "AppKit", str(helper)),
         "@rpath/libhelper.dylib, which is not in its list", "no readable text file for @rpath/libhelper.dylib")
    case("the name of a framework among the bytes",
         link("LeanPdfGtk", "-framework", "AppKit",
              text="/System/Library/Frameworks/ScreenCaptureKit.framework/ScreenCaptureKit"), "names ScreenCaptureKit")
    deep = {**SELFTEST_SDK, "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit":
            ["/System/Library/Frameworks/Quartz.framework/Versions/A/Quartz"],
            "/System/Library/Frameworks/Quartz.framework/Versions/A/Quartz":
            ["/System/Library/Frameworks/CoreAudio.framework/Versions/A/CoreAudio"]}
    case("AppKit passes on a library that passes on CoreAudio", fine, "Quartz passes on", sdk=write_sdk(d / "deep", deep))
    alias = write_sdk(d / "alias", deep)
    (alias / "usr/lib/libSystem.B.tbd").write_text(
        (alias / "usr/lib/libSystem.B.tbd").read_text().replace("libSystem.B.dylib", "libSystem.C.dylib").replace(
            "/usr/lib/system/libsystem_c.dylib", "/System/Library/Frameworks/CoreMediaIO.framework/Versions/A/CoreMediaIO"))
    case("a text file that gives the library another name is read too", fine, "Quartz passes on",
         "libSystem.B.dylib passes on", sdk=alias)
    frameworks = "/System/Library/Frameworks/"
    services, net = (f"{frameworks}{x}.framework/Versions/A/{x}" for x in ("CoreServices", "CFNetwork"))
    web = {**SELFTEST_SDK, "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit": [services], services: [net], net: []}
    apple = write_sdk(d / "web", web)
    case("CFNetwork, which every program with AppKit gets, and nothing of it is used", fine, sdk=apple)
    # A name of it that no list of ours has; the program finds it by way of AppKit, as Apple's linker does.
    case("a function of CFNetwork is used", link("LeanPdfGtk", "-framework", "AppKit", "-undefined", "dynamic_lookup",
         want="CFNetwork_f"), "uses _CFNetwork_f of", sdk=apple)
    case("CFNetwork by another way", fine, "Quartz passes on", sdk=write_sdk(d / "web2", {**web,
         "/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit": [services, f"{frameworks}Quartz.framework/Versions/A/Quartz"],
         f"{frameworks}Quartz.framework/Versions/A/Quartz": [net]}))
    mute = write_sdk(d / "web3", web)
    for f in (mute / f"{net}.tbd".lstrip("/"), mute / f"{services}.tbd".lstrip("/")):
        f.write_text(re.sub(r"^exports:\n(?: .*\n)+", "", f.read_text(), flags=re.M))
    case("the names of CFNetwork cannot be read", fine, "its names cannot be read", sdk=mute)
    case("no SDK", fine, "no macOS SDK found", sdk=None)
    case("an SDK without the library", fine, "text file for /System/Library/Frameworks/AppKit",
         sdk=write_sdk(d / "small", {k: v for k, v in SELFTEST_SDK.items() if "AppKit" not in k}))
    cut = d / "cut" / "LeanPdfGtk"
    cut.parent.mkdir()
    cut.write_bytes(fine.read_bytes()[:200])
    case("a program that is cut off", cut, "damaged Mach-O")
    cut = d / "none" / "LeanPdfGtk"
    cut.parent.mkdir()
    cut.write_bytes(BUNDLE.fake_macho([]))
    case("no load command for a library", cut, "no linked library found")
    return True


def self_test_elf(d: Path, cc: str, expect) -> None:
    """The libraries of the lean-gtk viewer for Linux and the loading of libraries, on small real programs."""
    src = {"sock.c": "#include <sys/socket.h>\nint sock(void) { return socket(1, 1, 0); }\n",
           "rtdl.c": "#include <dlfcn.h>\nint rtdl(void) { return dlopen(\"x\", 1) != 0; }\n",
           "x11.c": "int XOpen(void) { return 1; }\n",
           "ok.c": "int sock(void), rtdl(void);\nint main(void) { return sock() + rtdl(); }\n",
           "own.c": "#include <dlfcn.h>\nint sock(void);\nint main(void) { return sock() + (dlopen(\"x\", 1) != 0); }\n",
           "x.c": "int sock(void), XOpen(void);\nint main(void) { return sock() + XOpen(); }\n",
           "names.c": "int sock(void);\nconst char *volatile n = \"libasound.so.2\";\nint main(void) { return sock() + n[0]; }\n",
           "nonet.c": "int main(void) { return 0; }\n",
           "bare.c": "void _start(void) { for (;;) ; }\nvoid second(void) { }\n"}
    for name, text in src.items():
        (d / name).write_text(text)
        run([cc, "-fPIC", "-O1", "-c", "-o", str(d / name[:-2]) + ".o", str(d / name)])
    run([cc, "-shared", "-Wl,-soname,libX11.so.6", "-o", str(d / "libX11.so.6"), str(d / "x11.o")])
    tc = ({"sock", "rtdl"}, {"socket", "dlopen"})

    def scan(name: str, *extra: str, gtk: bool = True, must: bool = True, objs: list[Path] | None = None,
             toolchain=tc) -> list[str]:
        out = d / f"{name}.bin"
        run([cc, "-o", str(out), str(d / f"{name}.o"), *extra])
        rep = Report(quiet=True)
        check_binary(rep, name, out, [d / f"{name}.o"] if objs is None else objs or None, toolchain, gtk=gtk, must=must)
        return rep.faults

    def case(what: str, faults: list[str], *want: str) -> None:
        rest = unmatched(faults, want)
        expect(f"elf, real: {what}", not rest, rest)

    s, l = str(d / "sock.o"), str(d / "rtdl.o")
    case("sockets and dlopen of the runtime pass", scan("ok", s, l))
    case("dlopen of ours (object and call site)", scan("own", s), "own.o references dlopen (loads", "dlopen is referenced")
    case("the same in the Tk viewer", scan("own", s, gtk=False), "own.o references dlopen (loads", "dlopen is referenced")
    case("a library of X", scan("x", s, str(d / "libX11.so.6")), "links libX11.so.6", "names libX11.so among")
    case("a sound library named", scan("names", s), "names libasound.so among")
    case("no network call found at all", scan("nonet"), "not one network call")
    case("no library found", scan("bare", "-nostdlib", "-static"), "no linked library found", "not one network call")
    case("no link command, required", scan("ok", s, l, gtk=False, objs=[]), "no Lake link command")
    case("no toolchain, required", scan("ok", s, l, toolchain=None), "toolchain libraries not found")
    case("no toolchain, not required", scan("ok", s, l, toolchain=None, must=False))
    path = os.environ.get("PATH", "")
    os.environ["PATH"] = str(d / "nowhere")
    try:
        for must, want in ((True, ["not found"]), (False, [])):
            rep = Report(quiet=True)
            check_binary(rep, "ok", d / "ok.bin", [], tc, must=must)
            case(f"no tool to read with, {'' if must else 'not '}required", rep.faults, *want)
    finally:
        os.environ["PATH"] = path


def self_test(root: Path, need: set[str]) -> int:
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
    data = b"\0" + "winmm.dll".encode("utf-16-le") + b"\0MF.dll\0xmfplat.dll\0" + MM_DEVICE_ENUMERATOR
    expect("pe: a DLL named in UTF-16 or ASCII and the sound devices' class id caught",
           len(pe_byte_findings(data)) == 3 and pe_byte_findings(b"ws2_32.dll\0ole32.dll") == [],
           str(pe_byte_findings(data)))

    listed = [("KERNEL32.dll", False, ["Sleep"]), ("USER32.dll", False, ["GetDC"])]
    expect("pe: a table with parts of Windows passes, an empty one, one without functions, a late one with sound do not",
           pe_table_findings(listed) == [] and len(pe_table_findings([])) == 1
           and len(pe_table_findings([("KERNEL32.dll", False, [])])) == 1
           and len(pe_table_findings(listed + [("DSOUND.dll", True, ["DirectSoundCreate"])])) == 1)
    expect("pe: starting programs, loading libraries, COM, the registry and other programs are looked for, windows are not",
           all(map(pe_power, ("CreateProcessAsUserW", "ShellExecuteExW", "_wspawnvp", "system", "_popen", "LoadLibraryExW",
                              "GetProcAddress", "lean_dynlib_load", "CoCreateInstance", "RegSetValueExW", "SHSetValueW",
                              "OpenProcess", "SetWindowsHookExW", "NtCreateUserProcess"))) and
           not any(map(pe_power, ("RegisterClassExW", "SHGetKnownFolderPath", "OpenProcessToken", "CreateWindowExW",
                                  "CoInitializeEx", "GetModuleHandleW", "ExitProcess", "lean_io_process_spawn"))))
    ran: set[str] = set()
    # a program that is asked for and is not there, or was given another name
    with tempfile.TemporaryDirectory() as td:
        for target in ("viewer", "worker", "viewer-gtk", "viewer-gtk-win", "app"):
            p = subprocess.run([sys.executable, "-I", str(Path(__file__).resolve()), "--root", td, "--require", target],
                               stdout=subprocess.PIPE, text=True)
            expect(f"required and not built: {target}", p.returncode == 1 and f"FAIL  {target}: " in p.stdout, p.stdout)
    cc = pe_compiler()
    if cc is None:
        print("SKIP  real programs for Windows: no clang, llvm-nm or llvm-dlltool")
    else:
        with tempfile.TemporaryDirectory() as td:
            try:
                self_test_pe(Path(td), cc, expect)
                ran.add("pe")
            except ToolError as e:
                print(f"SKIP  real programs for Windows: {e}")
    with tempfile.TemporaryDirectory() as td:
        try:
            if self_test_macho(Path(td), expect):
                ran.add("macho")
            else:
                print("SKIP  real programs for macOS: no clang, or no linker for them (ld64.lld)")
        except ToolError as e:
            print(f"SKIP  real programs for macOS: {e}")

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
                    (d / "elf").mkdir()
                    self_test_elf(d / "elf", cc, expect)
                    ran.add("elf")
                else:
                    print("SKIP  lean-gtk viewer cases: ELF only")
            except ToolError as e:
                print(f"SKIP  compiled cases: {e}")
    for kind in sorted(need - ran):
        failures.append(kind)
        print(f"MISS  the cases with real files of the kind {kind} did not run, and --need {kind} was given")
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
    ap.add_argument("--dll-dir", help="folder of the DLLs that come with the Tk viewer for Windows (default: the "
                    "viewer's own folder)")
    ap.add_argument("--sdk", help="macOS SDK, for LeanPdfGtk.app (default: xcrun --show-sdk-path)")
    ap.add_argument("--table", action="store_true",
                    help="print the libraries and imports, and who calls what is looked for")
    ap.add_argument("--self-test", action="store_true",
                    help="show that planted violations are caught and clean inputs pass")
    ap.add_argument("--need", action="append", default=[], choices=["elf", "pe", "macho"],
                    help="with --self-test: fail if the cases with real files of this kind cannot run (repeatable)")
    args = ap.parse_args()
    root = Path(args.root).resolve()
    if args.self_test:
        return self_test(root, set(args.need))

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
        if not path.exists() and path.with_suffix(".exe").exists():
            path = path.with_suffix(".exe")
        if file_kind(path) == "pe":
            dll_dir = (Path(args.dll_dir) if args.dll_dir else path.parent) if exe == "viewer" else None
            check_pe(rep, exe, path, beside(path), prefix, dll_dir=dll_dir, table=args.table)
            continue
        if not path.exists():
            (rep.fail if exe in args.require else rep.skip)(f"{exe}: {path} not built")
            continue
        check_binary(rep, exe, path, rsp_objs(exe), toolchain(file_kind(path) == "macho"),
                     must=exe in args.require, table=args.table)

    # The lean-gtk viewer exists only in a build with the option `gtk` (task 30.8).
    path = Path(args.viewer_gtk) if args.viewer_gtk else bindir / "viewer-gtk"
    if not path.exists():
        (rep.fail if "viewer-gtk" in args.require else rep.skip)(
            f"viewer-gtk: {path} not built (option gtk)")
    else:
        rsp = path.with_name(path.name + ".rsp")
        check_binary(rep, "viewer-gtk", path, parse_rsp(rsp.read_text(), root) if rsp.exists() else None,
                     toolchain(file_kind(path) == "macho"), gtk=True, must="viewer-gtk" in args.require,
                     table=args.table)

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
            check_pe(rep, "viewer-gtk-win", path, [o for o in objs if o.suffix != ".a"], prefix, gtk=True,
                     table=args.table)

    app = Path(args.app) if args.app else root / "SRC" / "NATIVE" / "macos" / "build" / "LeanPdf.app"
    if not app.is_dir():
        (rep.fail if "app" in args.require else rep.skip)(f"app: {app} not built")
        app_found = None
    else:
        app_found = app
        # Everywhere in the bundle: a library outside of Frameworks is loaded just as well.
        bins = sorted(p for p in (app / "Contents").rglob("*") if p.is_file() and not p.is_symlink() and file_kind(p) == "macho")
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
        sdk = macos_sdk(args.sdk) if gtk_app else None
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
            # The Swift app: a library in its bundle, if it ever has one, has no known objects.
            check_binary(rep, f"app {rel}", b, objs, toolchain(True), gtk=gtk_app and b.parent.name == "MacOS",
                         must="app" in args.require and (gtk_app or objs is not None), loads=gtk_app, table=args.table)
            if gtk_app:
                check_macos_gtk(rep, f"app {rel}", b, sdk, args.table)

    check_plists(rep, root, app_found)
    print(f"capability-scan: {'FAILED, ' + str(rep.failed) + ' finding(s)' if rep.failed else 'clean'}")
    return 1 if rep.failed else 0


if __name__ == "__main__":
    sys.exit(main())
