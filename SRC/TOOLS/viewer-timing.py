#!/usr/bin/env python3
"""Times a viewer from outside, with no help from the program (tasks 30.5, 30.5a, 30.9, 30.21), so the
Tk viewer and `viewer-gtk` are measured by one method, on X11 and on Windows. Standard library only;
X11 also needs Xvfb, libX11 and libXtst.

  python3 -I SRC/TOOLS/viewer-timing.py [--size WxH] [--runs N] [--steps N] [--pages N] [--zooms N]
      [--scale S] [--geometry WxH] [--quiet-start S] [--quiet-page S] [--limit S] [--json OUT] [--summary OUT] PROGRAM FILE.pdf...

For every file it starts the program N times (--runs) in the continuous view and reads the screen as pixels:

  first page   from starting the process until the picture that then stays for --quiet-start seconds
               (page drawn, thumbnails and status line included). This is the time to open.
  page pass    (--pages N, default none) up to N presses of Page Down, from the top. In the continuous
               view that key moves nine tenths of the window, not one page; no key goes to exactly the
               next page. Per press: the time until the first changed pixel (the view moved) and until
               the last change (everything now in view is drawn) of the page area, which is the middle half
               of the window's width and the middle three fifths of its height. The next press follows
               --quiet-page seconds after the last change. The pass ends after 3 presses without a change (end
               of the document); presses after the last change are not counted.
  scroll       (--steps N) one wheel notch is sent; the time until the first changed pixel and until the
               last change of that notch, sampled about every 2 ms (X11) in a strip of 48 columns through the page.
               The next notch follows 60 ms after the last change. After a page pass the view goes back
               to the top with Page Up first, and the pages near it may still be in the program's cache.
  zoom         (--zooms N, default none) before the wheel: N presses of Control with + (four), then with - (four), and
               so on. Per press the time until the first and until the last change of the page area, as in the page
               pass: a viewer may show the old picture larger first, and the sharp one when it is drawn.
  memory       peak resident memory (Windows: peak working set) of the program and of its largest
               child, at the end; and the sum of the peaks of the program and all its children, which is
               at least what they had together at any moment

--scale S (X11 only): the screen says that it has 96 * S dots an inch, in all the ways that the two viewers look for it.
--size stays in pixels. A program that takes its window size in points needs --geometry (`viewer-gtk`: --size 3840x2160
--scale 2 --geometry 1920x1080).

Included: the drawing by the X server or by the Windows compositor, and up to two readings of the screen
(their length is measured and printed). Not included: the monitor. A page the program had drawn
ahead counts as displayed at once, so these are not the render times of `viewer-corpus.sh`. A pause longer than the
quiet time ends the wait too early: a change found just before the next press is counted as `late`, and
with late changes the last-change times are too short (raise --quiet-page). A viewer that animates its
scrolling has a late last change by design: compare the first change, and give both.

At rest. X11: the program is alone on an Xvfb of this script, and the pointer is not part of the picture.
Windows: only the inside of the program's own window is read, so the taskbar and its clock do not
count; the pointer is not in the picture either. The window is kept above others, and a window of
another program over the page area (a notification) is an error, as is losing the keyboard.
--size is cut to what fits on the desktop there; the size measured is printed.

Every wait has a limit, and each run ends after --limit seconds. A program that ends by itself, shows no
window or never comes to rest is an error of that file; the other files are still measured. Exit 0
when all files were measured, 1 when not. --json writes one object with every number, rewritten after
each file; --summary appends a Markdown table. The script cannot tell a page from an error message:
look at the title (Windows) and at the number of presses that changed something.
"""
import argparse
import ctypes as C
import json
import os
import platform
import select
import statistics
import subprocess
import sys
import time

now = time.perf_counter  # time.monotonic has steps of 16 ms on Windows before Python 3.13


class Failed(Exception):
    """This file cannot be measured."""


class XImage(C.Structure):
    _fields_ = [("width", C.c_int), ("height", C.c_int), ("xoffset", C.c_int), ("format", C.c_int),
                ("data", C.POINTER(C.c_char)), ("byte_order", C.c_int), ("bitmap_unit", C.c_int),
                ("bitmap_bit_order", C.c_int), ("bitmap_pad", C.c_int), ("depth", C.c_int),
                ("bytes_per_line", C.c_int)]


class X11:
    """The program alone on an Xvfb of its own, without a window manager; its window fills the screen."""

    KEYS = {"Next": 0xFF56, "Prior": 0xFF55, "+": 0x2B, "-": 0x2D}
    CONTROL, SHIFT = 0xFFE3, 0xFFE1

    def __init__(self, w, h, scale=1.0):
        self.size = (w, h)
        self.d = self.server = None
        X, T = self.X, self.T = C.CDLL("libX11.so.6"), C.CDLL("libXtst.so.6")
        X.XOpenDisplay.restype = C.c_void_p
        X.XOpenDisplay.argtypes = [C.c_char_p]
        X.XDefaultRootWindow.restype = C.c_ulong
        X.XDefaultRootWindow.argtypes = [C.c_void_p]
        X.XGetImage.restype = C.POINTER(XImage)
        X.XGetImage.argtypes = [C.c_void_p, C.c_ulong, C.c_int, C.c_int, C.c_uint, C.c_uint, C.c_ulong, C.c_int]
        X.XDestroyImage.argtypes = [C.POINTER(XImage)]
        X.XSync.argtypes = [C.c_void_p, C.c_int]
        X.XCloseDisplay.argtypes = [C.c_void_p]
        X.XKeysymToKeycode.restype = C.c_ubyte
        X.XKeysymToKeycode.argtypes = [C.c_void_p, C.c_ulong]
        T.XTestFakeMotionEvent.argtypes = [C.c_void_p, C.c_int, C.c_int, C.c_int, C.c_ulong]
        T.XTestFakeButtonEvent.argtypes = [C.c_void_p, C.c_uint, C.c_int, C.c_ulong]
        T.XTestFakeKeyEvent.argtypes = [C.c_void_p, C.c_uint, C.c_int, C.c_ulong]
        r, fd = os.pipe()
        self.server = subprocess.Popen(["Xvfb", "-displayfd", str(fd), "-screen", "0", "%dx%dx24" % (w, h),
                                        "-dpi", str(round(96 * scale)), "-nolisten", "tcp"], pass_fds=[fd], stderr=subprocess.DEVNULL)
        os.close(fd)
        number = b""  # up to the end of the line: Xvfb may write it in two parts, and ends if the pipe is closed early
        while not number.endswith(b"\n") and select.select([r], [], [], 20)[0]:
            part = os.read(r, 16)
            if not part:
                break
            number += part
        os.close(r)
        number = number.decode().strip()
        self.d = X.XOpenDisplay((":" + number).encode()) if number else None
        if not self.d:
            self.close()
            sys.exit("viewer-timing: no X server")
        self.root = X.XDefaultRootWindow(self.d)
        self.env = {"DISPLAY": ":" + number}
        if scale != 1:
            self.monitor(w, h, round(w * 25.4 / 96 / scale), round(h * 25.4 / 96 / scale))

    def monitor(self, w, h, mm_w, mm_h):
        """The screen is one monitor of this size on the desk: Xvfb has none, and lean-gtk asks for its size."""
        class Monitor(C.Structure):
            _fields_ = [("name", C.c_ulong)] + [(f, C.c_int) for f in
                "primary automatic count x y width height mm_width mm_height".split()] + [("outputs", C.c_void_p)]
        rr = C.CDLL("libXrandr.so.2")
        rr.XRRSetMonitor.argtypes = [C.c_void_p, C.c_ulong, C.POINTER(Monitor)]
        rr.XRRSetMonitor.restype = None
        rr.XRRSetScreenSize.argtypes = [C.c_void_p, C.c_ulong] + [C.c_int] * 4
        self.X.XInternAtom.argtypes = [C.c_void_p, C.c_char_p, C.c_int]
        self.X.XInternAtom.restype = C.c_ulong
        name = self.X.XInternAtom(self.d, b"viewer-timing", 0)
        rr.XRRSetMonitor(self.d, self.root, C.byref(Monitor(name, 1, 0, 0, 0, 0, w, h, mm_w, mm_h, None)))
        rr.XRRSetScreenSize(self.d, self.root, w, h, mm_w, mm_h)
        self.X.XSync(self.d, 0)

    def close(self):
        if self.d:
            self.X.XCloseDisplay(self.d)
        if self.server:
            self.server.terminate()
            self.server.wait(20)

    def before(self):
        self.blank = self.picture(0)

    def shown(self, pid):
        return self.picture(pid) != self.blank

    def picture(self, pid):
        return self.read(0, 0, *self.size)

    def prepare(self, pid, x, y):
        self.T.XTestFakeMotionEvent(self.d, -1, x, y, 0)
        self.X.XSync(self.d, 0)

    def check(self, pid, box):
        pass

    def title(self):
        return None

    def read(self, x, y, w, h):
        p = self.X.XGetImage(self.d, self.root, x, y, w, h, 0xFFFFFFFF, 2)
        if not p:
            raise Failed("XGetImage failed")
        data = C.string_at(p.contents.data, p.contents.bytes_per_line * p.contents.height)
        self.X.XDestroyImage(p)
        return data

    def wheel(self):
        self.T.XTestFakeButtonEvent(self.d, 5, 1, 0)
        self.T.XTestFakeButtonEvent(self.d, 5, 0, 0)
        self.X.XSync(self.d, 0)

    def key(self, name):
        syms = {"+": [self.CONTROL, self.SHIFT], "-": [self.CONTROL]}.get(name, []) + [self.KEYS[name]]
        codes = [self.X.XKeysymToKeycode(self.d, s) for s in syms]
        for code in codes:
            self.T.XTestFakeKeyEvent(self.d, code, 1, 0)
        for code in reversed(codes):
            self.T.XTestFakeKeyEvent(self.d, code, 0, 0)
        self.X.XSync(self.d, 0)

    def children(self, pid):
        """(pid, name) of every descendant."""
        out = []
        try:
            for t in os.listdir("/proc/%d/task" % pid):
                with open("/proc/%d/task/%s/children" % (pid, t)) as f:
                    kids = [int(c) for c in f.read().split()]
                for c in kids:
                    with open("/proc/%d/comm" % c) as f:
                        out.append((c, f.read().strip()))
                    out += self.children(c)
        except OSError:  # it ended meanwhile
            pass
        return out

    def peak(self, pid):
        try:
            with open("/proc/%d/status" % pid) as f:
                for line in f:
                    if line.startswith("VmHWM:"):
                        return int(line.split()[1]) / 1024
        except OSError:
            pass
        return 0.0


# Win32 layouts with types of fixed size, so that their sizes are the same (and checked below) on every
# 64-bit system: DWORD, LONG and BOOL have 32 bits; SIZE_T, ULONG_PTR and handles have 64.
class POINT(C.Structure):
    _fields_ = [("x", C.c_int32), ("y", C.c_int32)]


class RECT(C.Structure):
    _fields_ = [("left", C.c_int32), ("top", C.c_int32), ("right", C.c_int32), ("bottom", C.c_int32)]


class MOUSEINPUT(C.Structure):
    _fields_ = [("dx", C.c_int32), ("dy", C.c_int32), ("mouseData", C.c_uint32), ("dwFlags", C.c_uint32),
                ("time", C.c_uint32), ("dwExtraInfo", C.c_size_t)]


class KEYBDINPUT(C.Structure):
    _fields_ = [("wVk", C.c_uint16), ("wScan", C.c_uint16), ("dwFlags", C.c_uint32), ("time", C.c_uint32),
                ("dwExtraInfo", C.c_size_t)]


class INPUTUNION(C.Union):
    _fields_ = [("mi", MOUSEINPUT), ("ki", KEYBDINPUT)]


class INPUT(C.Structure):
    _fields_ = [("type", C.c_uint32), ("u", INPUTUNION)]


class BITMAPINFO(C.Structure):  # BITMAPINFOHEADER (40 bytes) and one colour
    _fields_ = [("biSize", C.c_uint32), ("biWidth", C.c_int32), ("biHeight", C.c_int32), ("biPlanes", C.c_uint16),
                ("biBitCount", C.c_uint16), ("biCompression", C.c_uint32), ("biSizeImage", C.c_uint32),
                ("biXPelsPerMeter", C.c_int32), ("biYPelsPerMeter", C.c_int32), ("biClrUsed", C.c_uint32),
                ("biClrImportant", C.c_uint32), ("bmiColors", C.c_uint32)]


class PROCESSENTRY32W(C.Structure):
    _fields_ = [("dwSize", C.c_uint32), ("cntUsage", C.c_uint32), ("th32ProcessID", C.c_uint32),
                ("th32DefaultHeapID", C.c_size_t), ("th32ModuleID", C.c_uint32), ("cntThreads", C.c_uint32),
                ("th32ParentProcessID", C.c_uint32), ("pcPriClassBase", C.c_int32), ("dwFlags", C.c_uint32),
                ("szExeFile", C.c_uint16 * 260)]


class PROCESS_MEMORY_COUNTERS(C.Structure):
    _fields_ = [("cb", C.c_uint32), ("PageFaultCount", C.c_uint32), ("PeakWorkingSetSize", C.c_size_t),
                ("WorkingSetSize", C.c_size_t), ("QuotaPeakPagedPoolUsage", C.c_size_t),
                ("QuotaPagedPoolUsage", C.c_size_t), ("QuotaPeakNonPagedPoolUsage", C.c_size_t),
                ("QuotaNonPagedPoolUsage", C.c_size_t), ("PagefileUsage", C.c_size_t),
                ("PeakPagefileUsage", C.c_size_t)]


if C.sizeof(C.c_void_p) == 8:
    for _t, _n in ((INPUT, 40), (BITMAPINFO, 44), (PROCESSENTRY32W, 568), (PROCESS_MEMORY_COUNTERS, 72)):
        if C.sizeof(_t) != _n:
            sys.exit("viewer-timing: %s has %d bytes, not %d" % (_t.__name__, C.sizeof(_t), _n))


class Windows:
    """The program on the desktop of the user who runs this; positions are relative to the inside
    (client area) of its largest top-level window."""

    KEYS = {"Next": 0x22, "Prior": 0x21, "+": 0xBB, "-": 0xBD}  # VK_NEXT, VK_PRIOR, VK_OEM_PLUS, VK_OEM_MINUS
    TOPMOST, NOSIZE, NOMOVE, NOACTIVATE, ASYNC = -1, 0x1, 0x2, 0x10, 0x4000

    def __init__(self, w, h, scale=1.0):
        H, I, U, B, P = C.c_void_p, C.c_int, C.c_uint32, C.c_int, C.POINTER
        user, gdi, kernel = (C.WinDLL(n, use_last_error=True) for n in ("user32", "gdi32", "kernel32"))
        self.user, self.gdi, self.kernel = user, gdi, kernel
        self.callback = C.WINFUNCTYPE(B, H, C.c_ssize_t)
        for lib, name, res, args in (
                (user, "SetProcessDpiAwarenessContext", B, [H]), (user, "SetProcessDPIAware", B, []),
                (user, "GetDC", H, [H]), (user, "ReleaseDC", I, [H, H]),
                (user, "EnumWindows", B, [self.callback, C.c_ssize_t]), (user, "IsWindowVisible", B, [H]),
                (user, "GetWindow", H, [H, U]), (user, "GetAncestor", H, [H, U]),
                (user, "GetWindowThreadProcessId", U, [H, P(U)]), (user, "GetClassNameW", I, [H, C.c_wchar_p, I]),
                (user, "GetWindowTextW", I, [H, C.c_wchar_p, I]), (user, "GetClientRect", B, [H, P(RECT)]),
                (user, "GetWindowRect", B, [H, P(RECT)]), (user, "ClientToScreen", B, [H, P(POINT)]),
                (user, "SetWindowPos", B, [H, H, I, I, I, I, U]), (user, "SystemParametersInfoW", B, [U, U, H, U]),
                (user, "GetForegroundWindow", H, []), (user, "SetForegroundWindow", B, [H]),
                (user, "WindowFromPoint", H, [POINT]), (user, "SetCursorPos", B, [I, I]),
                (user, "SendInput", U, [U, P(INPUT), I]),
                (gdi, "CreateCompatibleDC", H, [H]), (gdi, "DeleteDC", B, [H]),
                (gdi, "CreateDIBSection", H, [H, P(BITMAPINFO), U, P(H), H, U]),
                (gdi, "SelectObject", H, [H, H]), (gdi, "DeleteObject", B, [H]),
                (gdi, "BitBlt", B, [H, I, I, I, I, H, I, I, U]), (gdi, "GdiFlush", B, []),
                (kernel, "OpenProcess", H, [U, B, U]), (kernel, "CloseHandle", B, [H]),
                (kernel, "K32GetProcessMemoryInfo", B, [H, P(PROCESS_MEMORY_COUNTERS), U]),
                (kernel, "GetProcessTimes", B, [H] + [P(C.c_uint64)] * 4),
                (kernel, "CreateToolhelp32Snapshot", H, [U, U]),
                (kernel, "Process32FirstW", B, [H, P(PROCESSENTRY32W)]),
                (kernel, "Process32NextW", B, [H, P(PROCESSENTRY32W)])):
            f = getattr(lib, name)
            f.restype, f.argtypes = res, args
        # Per monitor (-4), or else for the system: positions and sizes are then real pixels.
        if not user.SetProcessDpiAwarenessContext(-4):
            user.SetProcessDPIAware()
        self.work = RECT()
        if not user.SystemParametersInfoW(0x30, 0, C.byref(self.work), 0):  # SPI_GETWORKAREA
            self.fail("SystemParametersInfoW")
        # Room for the frame, the title and a menu bar, which --size does not include.
        self.size = (min(w, self.work.right - self.work.left - 20), min(h, self.work.bottom - self.work.top - 90))
        self.env = {}
        self.screen = user.GetDC(None)
        self.memory = gdi.CreateCompatibleDC(self.screen)
        if not self.screen or not self.memory:
            self.fail("GetDC")
        self.bitmap, self.bits, self.shape = None, C.c_void_p(), None
        self.stock = None
        self.hwnd, self.origin = None, (0, 0)

    def fail(self, what):
        raise Failed("%s failed, error %d" % (what, C.get_last_error()))

    def close(self):
        if self.bitmap:
            self.gdi.SelectObject(self.memory, self.stock)
            self.gdi.DeleteObject(self.bitmap)
        self.gdi.DeleteDC(self.memory)
        self.user.ReleaseDC(None, self.screen)

    def grab(self, x, y, w, h):
        """The pixels of a rectangle of the screen, 4 bytes each."""
        if self.shape != (w, h):
            info = BITMAPINFO(biSize=40, biWidth=w, biHeight=-h, biPlanes=1, biBitCount=32)  # rows from the top
            bits = C.c_void_p()
            new = self.gdi.CreateDIBSection(self.memory, C.byref(info), 0, C.byref(bits), None, 0)
            if not new:
                self.fail("CreateDIBSection")
            old = self.gdi.SelectObject(self.memory, new)
            if self.bitmap:
                self.gdi.DeleteObject(self.bitmap)
            else:
                self.stock = old
            self.bitmap, self.bits, self.shape = new, bits, (w, h)
        if not self.gdi.BitBlt(self.memory, 0, 0, w, h, self.screen, x, y, 0x00CC0020):  # SRCCOPY
            self.fail("BitBlt")
        self.gdi.GdiFlush()
        return C.string_at(self.bits, w * h * 4)

    def owner(self, hwnd):
        pid = C.c_uint32()
        self.user.GetWindowThreadProcessId(hwnd, C.byref(pid))
        return pid.value

    def name(self, hwnd):
        buf = C.create_unicode_buffer(256)
        self.user.GetClassNameW(hwnd, buf, 256)
        return buf.value

    def inside(self, hwnd):
        """Position on the screen and size of the client area."""
        r, p = RECT(), POINT(0, 0)
        if not self.user.GetClientRect(hwnd, C.byref(r)) or not self.user.ClientToScreen(hwnd, C.byref(p)):
            return 0, 0, 0, 0
        return p.x, p.y, r.right, r.bottom

    def window(self, pid):
        """The largest visible top-level window of the program that has no owner, or None."""
        found = []

        def look(hwnd, _):
            if (self.user.IsWindowVisible(hwnd) and self.owner(hwnd) == pid and not self.user.GetWindow(hwnd, 4)
                    and self.name(hwnd) not in ("ConsoleWindowClass", "PseudoConsoleWindow")):
                _, _, w, h = self.inside(hwnd)
                if w >= 100 and h >= 100:
                    found.append((w * h, hwnd))
            return 1

        self.user.EnumWindows(self.callback(look), 0)
        return max(found)[1] if found else None

    def before(self):
        self.hwnd = None

    def shown(self, pid):
        self.hwnd = self.window(pid)
        if not self.hwnd:
            return False
        # Above the other windows, without waiting for the program and without giving it the keyboard.
        self.user.SetWindowPos(self.hwnd, self.TOPMOST, 0, 0, 0, 0,
                               self.NOSIZE | self.NOMOVE | self.NOACTIVATE | self.ASYNC)
        return True

    def picture(self, pid):
        """Place, size and pixels of the client area as far as it is on the desktop's work area."""
        if not self.user.IsWindowVisible(self.hwnd):  # replaced by another window
            self.shown(pid)
        x, y, w, h = self.inside(self.hwnd)
        left, top = max(x, self.work.left), max(y, self.work.top)
        right, bottom = min(x + w, self.work.right), min(y + h, self.work.bottom)
        if right <= left or bottom <= top:
            return x, y, w, h, b""
        return x, y, w, h, self.grab(left, top, right - left, bottom - top)

    def prepare(self, pid, x, y):
        """The whole window on the work area, with the keyboard, and the pointer at (x, y) in it."""
        self.hwnd = self.window(pid)
        if not self.hwnd:
            raise Failed("the window has gone")

        def fits():
            a, b, w, h = self.inside(self.hwnd)
            return (a >= self.work.left and b >= self.work.top and a + w <= self.work.right
                    and b + h <= self.work.bottom)

        if not fits():
            self.user.SetWindowPos(self.hwnd, self.TOPMOST, self.work.left, self.work.top, 0, 0,
                                   self.NOSIZE | self.NOACTIVATE | self.ASYNC)
            self.wait(fits, "the window does not fit on the desktop: %r" % (self.inside(self.hwnd),))
        a, b, w, h = self.inside(self.hwnd)
        self.origin, self.size = (a, b), (w, h)
        if self.user.GetForegroundWindow() != self.hwnd:
            self.user.SetForegroundWindow(self.hwnd)
            time.sleep(0.2)
        if self.user.GetForegroundWindow() != self.hwnd:
            # Windows may refuse that to a program in the background; a click on the title is always allowed.
            r = RECT()
            self.user.GetWindowRect(self.hwnd, C.byref(r))
            self.user.SetCursorPos((r.left + r.right) // 2, r.top + 14)
            self.send(INPUT(0, INPUTUNION(mi=MOUSEINPUT(dwFlags=0x2))), INPUT(0, INPUTUNION(mi=MOUSEINPUT(dwFlags=0x4))))
            self.wait(lambda: self.user.GetForegroundWindow() == self.hwnd, "the window does not get the keyboard")
        self.user.SetCursorPos(a + x, b + y)

    def wait(self, done, message):
        end = now() + 3
        while not done():
            if now() > end:
                raise Failed(message)
            time.sleep(0.02)

    def check(self, pid, box):
        """No other program's window over the rectangle: its middle and its corners are looked at."""
        x, y, w, h = box
        for u, v in ((w // 2, h // 2), (0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)):
            p = POINT(self.origin[0] + x + u, self.origin[1] + y + v)
            top = self.user.GetAncestor(self.user.WindowFromPoint(p), 2)  # GA_ROOT
            if self.owner(top) != pid:
                raise Failed("another window (%s) covers the page area" % self.name(top))

    def title(self):
        buf = C.create_unicode_buffer(512)
        self.user.GetWindowTextW(self.hwnd, buf, 512)
        return buf.value

    def read(self, x, y, w, h):
        return self.grab(self.origin[0] + x, self.origin[1] + y, w, h)

    def send(self, *events):
        if self.user.SendInput(len(events), (INPUT * len(events))(*events), C.sizeof(INPUT)) != len(events):
            self.fail("SendInput")

    def wheel(self):
        self.send(INPUT(0, INPUTUNION(mi=MOUSEINPUT(mouseData=-120 & 0xFFFFFFFF, dwFlags=0x800))))  # one notch down

    def key(self, name):
        if self.user.GetForegroundWindow() != self.hwnd:
            raise Failed("the window lost the keyboard")
        # 1: extended key (not the one of the number pad); 2: key up. 0x11: VK_CONTROL. No Shift: its place does not count.
        keys = [(0x11, 0), (self.KEYS[name], 0)] if name in "+-" else [(self.KEYS[name], 1)]
        self.send(*[INPUT(1, INPUTUNION(ki=KEYBDINPUT(wVk=vk, dwFlags=f))) for vk, f in keys],
                  *[INPUT(1, INPUTUNION(ki=KEYBDINPUT(wVk=vk, dwFlags=f | 2))) for vk, f in reversed(keys)])

    def born(self, pid):
        """When a process was made, 100 ns; 0 if it does not say."""
        h = self.kernel.OpenProcess(0x1000, 0, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
        if not h:
            return 0
        try:
            made, gone, kern, user = (C.c_uint64() for _ in range(4))  # FILETIME
            ok = self.kernel.GetProcessTimes(h, C.byref(made), C.byref(gone), C.byref(kern), C.byref(user))
            return made.value if ok else 0
        finally:
            self.kernel.CloseHandle(h)

    def children(self, pid):
        """(pid, name) of every descendant. Windows gives numbers again, and a process keeps the number of a parent that is
        gone: only one made after its parent is its child."""
        snap = self.kernel.CreateToolhelp32Snapshot(2, 0)  # TH32CS_SNAPPROCESS
        if not snap or snap == C.c_void_p(-1).value:
            self.fail("CreateToolhelp32Snapshot")
        every, e = [], PROCESSENTRY32W(dwSize=C.sizeof(PROCESSENTRY32W))
        try:
            more = self.kernel.Process32FirstW(snap, C.byref(e))
            while more:
                name = bytes(e.szExeFile).decode("utf-16-le", "replace").split("\0")[0]
                every.append((e.th32ProcessID, e.th32ParentProcessID, name))
                more = self.kernel.Process32NextW(snap, C.byref(e))
        finally:
            self.kernel.CloseHandle(snap)
        out, todo = [], [pid]
        while todo:
            parent = todo.pop()
            for p, q, name in every:
                if q == parent and p != pid and p not in [o[0] for o in out] and self.born(p) >= self.born(parent) > 0:
                    out.append((p, name))
                    todo.append(p)
        return out

    def peak(self, pid):
        h = self.kernel.OpenProcess(0x1000, 0, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
        if not h:
            return 0.0
        try:
            m = PROCESS_MEMORY_COUNTERS(cb=C.sizeof(PROCESS_MEMORY_COUNTERS))
            if not self.kernel.K32GetProcessMemoryInfo(h, C.byref(m), m.cb):
                return 0.0
            return m.PeakWorkingSetSize / 1048576
        finally:
            self.kernel.CloseHandle(h)


def settle(read, quiet, limit, alive):
    """Time of the last change once nothing changed for `quiet` seconds, and the last picture."""
    end = now() + limit
    last, at = read(), now()
    while now() - at < quiet:
        alive()
        if now() > end:
            raise Failed("the screen never came to rest (%.0f s)" % limit)
        new = read()
        if new != last:
            last, at = new, now()
        time.sleep(0.001)
    return at, last


def answer(read, act, last, wait, quiet, alive):
    """Does `act`; ms to the first and to the last change (None when none came within `wait`
    seconds), and the last picture."""
    s = now()
    act()
    b = None
    while b is None and now() - s < wait:
        if read() != last:
            b = now()
        alive()
    if b is None:
        return None, last
    at, last = settle(read, quiet, 10 + quiet, alive)
    return ((b - s) * 1000, (max(at, b) - s) * 1000), last


def one_run(screen, a, file, out):
    """One start of the program; adds its numbers to `out`."""
    screen.before()
    env = dict(os.environ, LEANPDF_VIEWER_GEOMETRY=a.geometry or "%dx%d" % screen.size, LEANPDF_VIEWER_VIEW="continuous", **screen.env)
    t0 = now()
    try:
        p = subprocess.Popen([a.program, file], env=env, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL)
    except OSError as e:
        raise Failed("the program does not start: %s" % e)

    def alive():
        if p.poll() is not None:
            raise Failed("the program ended by itself, exit code %d" % p.returncode)
        if now() - t0 > a.limit:
            raise Failed("the run took longer than %.0f s" % a.limit)

    try:
        while not screen.shown(p.pid):
            alive()
            if now() - t0 > 30:
                raise Failed("no window within 30 s")
            time.sleep(0.002)
        at, _ = settle(lambda: screen.picture(p.pid), a.quiet_start, 30 + a.quiet_start, alive)
        first = (at - t0) * 1000
        # On Windows the size is known now, and may be another one than asked for.
        w, h = screen.size if screen.title() is None else screen.inside(screen.hwnd)[2:]
        x, y = w * 5 // 8, h // 2
        screen.prepare(p.pid, x, y)
        out["window"] = [w, h]
        out["title"] = screen.title()
        page_box, strip_box = (w * 3 // 8, h // 5, w // 2, h * 3 // 5), (x - 24, h // 5, 48, h * 3 // 5)
        page, strip = lambda: screen.read(*page_box), lambda: screen.read(*strip_box)
        settle(page, 0.3, 10, alive)
        screen.check(p.pid, page_box)
        reads = []
        for _ in range(9):
            s = now()
            page()
            reads.append((now() - s) * 1000)
        out["reading_ms"].append(statistics.median(reads))
        out["first_page_ms"].append(first)
        if a.pages:
            _, last = settle(page, 0.3, 10, alive)
            presses, still, late = [], 0, 0
            while len(presses) < a.pages and still < 3:
                if page() != last:
                    late += 1
                    _, last = settle(page, a.quiet_page, 10 + a.quiet_page, alive)
                t, last = answer(page, lambda: screen.key("Next"), last, 2, a.quiet_page, alive)
                presses.append(t)
                still = 0 if t else still + 1
            presses = presses[:len(presses) - still]
            screen.check(p.pid, page_box)
            out["pages"]["ms"] += [t for t in presses if t]
            out["pages"]["without_change"] += presses.count(None)
            out["pages"]["late"] += late
            if a.steps or a.zooms:
                # Not Home: the Tk viewer stays where it is when the first page is already the current one.
                for _ in range(a.pages + 3):
                    t, last = answer(page, lambda: screen.key("Prior"), last, 1, 0.3, alive)
                    if not t:
                        break
        if a.zooms:
            _, last = settle(page, 0.3, 10, alive)
            for i in range(a.zooms):
                if page() != last:
                    out["zoom"]["late"] += 1
                    _, last = settle(page, a.quiet_page, 10 + a.quiet_page, alive)
                t, last = answer(page, lambda: screen.key("+" if i % 8 < 4 else "-"), last, 2, a.quiet_page, alive)
                if t:
                    out["zoom"]["ms"].append(t)
                else:
                    out["zoom"]["without_change"] += 1
            screen.check(p.pid, page_box)
        if a.steps:
            _, last = settle(strip, 0.3, 10, alive)
            for _ in range(a.steps):
                t, last = answer(strip, screen.wheel, last, 1, 0.06, alive)
                if t:
                    out["scroll"]["ms"].append(t)
                else:
                    out["scroll"]["without_change"] += 1
            screen.check(p.pid, strip_box)
        out["peak_mib"].append(screen.peak(p.pid))
        kids = [(screen.peak(c), name) for c, name in screen.children(p.pid)]
        out["child_peak_mib"].append(max(kids)[0] if kids else 0.0)
        out["child"] = max(kids)[1] if kids else None
        out["sum_peak_mib"].append(out["peak_mib"][-1] + sum(k[0] for k in kids))
        alive()
    finally:
        p.kill()
        p.wait(20)
        time.sleep(0.3)


def pct(xs, q):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(q * len(xs)))]


def times(ms):
    """Median, p95 and longest of the first and of the last changes, as text."""
    a, b = [t[0] for t in ms], [t[1] for t in ms]
    return ("first change ms median %.1f, p95 %.1f, max %.1f; last change ms median %.1f, p95 %.1f, max %.1f"
            % (statistics.median(a), pct(a, .95), max(a), statistics.median(b), pct(b, .95), max(b)))


def show(a, r):
    print("%s, %s, %s, %d runs" % (os.path.basename(a.program), r["file"],
                                  "%dx%d" % tuple(r["window"]) if r["window"] else a.size, a.runs))
    if r["error"]:
        print("  FAILED: %s" % r["error"], flush=True)
        return
    if r["title"] is not None:
        print("  title: %s" % ascii(r["title"]))
    f = r["first_page_ms"]
    print("  first page ms: median %.0f, min %.0f, max %.0f" % (statistics.median(f), min(f), max(f)))
    for name, thing, on in (("pages", "presses of Page Down", a.pages), ("zoom", "presses of Control with + or -", a.zooms),
                            ("scroll", "notches", a.steps)):
        ms, dead = r[name]["ms"], r[name]["without_change"]
        if on and ms:
            print("  %s, %d %s (%d without a change%s): %s" % (
                name, len(ms) + dead, thing, dead, ", %d late" % r[name]["late"] if "late" in r[name] else "", times(ms)))
        elif on:
            print("  %s: nothing changed the %s" % (name, "strip" if name == "scroll" else "page area"))
    print("  peak memory MiB: program %.0f, its largest child %.0f (%s), sum of the peaks %.0f" % (
        max(r["peak_mib"]), max(r["child_peak_mib"]), r["child"], max(r["sum_peak_mib"])))
    print("  one reading of the page area takes %.1f ms" % statistics.median(r["reading_ms"]), flush=True)


def table(a, results):
    """The Markdown table of --summary."""
    def cell(ms, i):
        xs = [t[i] for t in ms]
        return "%.0f / %.0f / %.0f" % (statistics.median(xs), pct(xs, .95), max(xs)) if xs else "none"

    good = [r for r in results if not r["error"]]
    lines = ["", "### `%s` seen from outside: %d of %d files measured" % (
                 os.path.basename(a.program), len(good), len(results)), "",
             "%s, %d run(s) per file. Times in ms, median / p95 / longest; memory in MiB." % (platform.platform(), a.runs),
             "", "| File | Window | First page: median (max) | Page Down, presses | to the first change | to the last change"
             " | late | Zoom, presses | to the first change | to the last change | Wheel, notches | to the first change | to the last change | Memory: program, child, sum | One reading |",
             "|" + "---|" * 15]
    for r in results:
        if r["error"]:
            lines.append("| %s | **%s** |%s" % (r["file"], r["error"].replace("|", "/"), " |" * 13))
            continue
        p, z, s = r["pages"], r["zoom"], r["scroll"]
        lines.append("| %s | %d × %d | %.0f (%.0f) | %d | %s | %s | %d | %d | %s | %s | %d | %s | %s | %.0f, %.0f, %.0f | %.1f |" % (
            r["file"], r["window"][0], r["window"][1], statistics.median(r["first_page_ms"]), max(r["first_page_ms"]),
            len(p["ms"]), cell(p["ms"], 0), cell(p["ms"], 1), p["late"], len(z["ms"]), cell(z["ms"], 0),
            cell(z["ms"], 1), len(s["ms"]), cell(s["ms"], 0), cell(s["ms"], 1),
            max(r["peak_mib"]), max(r["child_peak_mib"]), max(r["sum_peak_mib"]), statistics.median(r["reading_ms"])))
    if good:
        first = [t for r in good for t in r["first_page_ms"]]
        p, z, s = ([t for r in good for t in r[k]["ms"]] for k in ("pages", "zoom", "scroll"))
        lines.append("| **all** | | %.0f (%.0f) | %d | %s | %s | %d | %d | %s | %s | %d | %s | %s | %.0f, %.0f, %.0f | |" % (
            statistics.median(first), max(first), len(p), cell(p, 0), cell(p, 1), sum(r["pages"]["late"] for r in good),
            len(z), cell(z, 0), cell(z, 1), len(s), cell(s, 0), cell(s, 1), max(m for r in good for m in r["peak_mib"]),
            max(m for r in good for m in r["child_peak_mib"]), max(m for r in good for m in r["sum_peak_mib"])))
    return "\n".join(lines) + "\n"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--size", default="1920x1080")
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--steps", type=int, default=60)
    ap.add_argument("--pages", type=int, default=0)
    ap.add_argument("--zooms", type=int, default=0)
    ap.add_argument("--scale", type=float, default=1.0)
    ap.add_argument("--geometry", help="the size that the program is told, instead of --size")
    ap.add_argument("--quiet-start", type=float, default=1.0)
    ap.add_argument("--quiet-page", type=float, default=1.0)
    ap.add_argument("--limit", type=float, default=600)
    ap.add_argument("--json")
    ap.add_argument("--summary")
    ap.add_argument("program")
    ap.add_argument("files", nargs="+", metavar="file")
    a = ap.parse_args()
    try:
        w, h = (int(v) for v in a.size.split("x"))
    except ValueError:
        ap.error("--size is WxH")
    if a.scale != 1 and sys.platform == "win32":
        ap.error("--scale is for X11: on Windows the desktop has one")
    if not .5 <= a.scale <= 4:
        ap.error("--scale is from 0.5 to 4")
    if a.runs < 1 or min(w, h) < 200:
        ap.error("--runs is at least 1, each side of --size at least 200")
    results = []
    try:
        screen = (Windows if sys.platform == "win32" else X11)(w, h, a.scale)
    except Failed as e:
        sys.exit("viewer-timing: %s" % e)
    asked = screen.size
    try:
        for file in a.files:
            r = {"file": os.path.basename(file), "error": None, "window": None, "title": None, "first_page_ms": [],
                 "pages": {"ms": [], "without_change": 0, "late": 0}, "zoom": {"ms": [], "without_change": 0, "late": 0},
                 "scroll": {"ms": [], "without_change": 0}, "peak_mib": [], "child_peak_mib": [], "sum_peak_mib": [], "child": None, "reading_ms": []}
            results.append(r)
            path = os.path.abspath(file).replace("\\", "/") if sys.platform == "win32" else file
            try:
                if not os.path.isfile(file):
                    raise Failed("no such file")
                for _ in range(a.runs):
                    screen.size = asked
                    one_run(screen, a, path, r)
            except Failed as e:
                r["error"] = str(e)
            show(a, r)
            if a.json:
                with open(a.json, "w", encoding="utf-8") as f:
                    json.dump({"program": os.path.basename(a.program), "platform": platform.platform(),
                               "machine": platform.machine(), "cpus": os.cpu_count(), "size_asked": a.size,
                               "scale": a.scale, "geometry": a.geometry, "runs": a.runs, "pages": a.pages, "zooms": a.zooms, "steps": a.steps, "quiet_start_s": a.quiet_start,
                               "quiet_page_s": a.quiet_page, "files_asked": len(a.files), "files": results}, f, indent=1)
    finally:
        screen.close()
    if a.summary:
        with open(a.summary, "a", encoding="utf-8") as f:
            f.write(table(a, results))
    bad = sum(1 for r in results if r["error"])
    if bad:
        print("viewer-timing: %d of %d files not measured" % (bad, len(results)), file=sys.stderr)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
