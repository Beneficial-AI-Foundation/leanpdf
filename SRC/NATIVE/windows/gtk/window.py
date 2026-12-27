#!/usr/bin/env python3
"""Starts the lean-gtk viewer for Windows as a user does and looks at its window from outside (task 30.17a;
Windows only, standard library only).

  python -I SRC/NATIVE/windows/gtk/window.py PROGRAM.exe FILE.pdf OUT-DIR

1. With the file: within 60 s there is a visible window of the class `LeanGtkWindow` that belongs to the
   program and whose title names the file and its page. What the screen shows at its place is written to
   OUT-DIR/desktop.png and may not be of one colour. The window has an icon. WM_CLOSE, which is what the close
   button sends, ends the program with exit code 0 within 15 s.
2. Without a file: the same, with the title `LeanPDF`, and OUT-DIR/empty.png.
3. With two files: the usage text and exit code 2. No window.
4. A copy of the program without worker.exe beside it: exit code 1. No window.

Exit code 0 if all of it holds. A program that does not end is killed. It sends no key and moves no pointer.
"""
import ctypes as C
import re
import shutil
import struct
import subprocess
import sys
import time
import zlib
from ctypes import wintypes as W
from pathlib import Path

WM_CLOSE, SRCCOPY, GCLP_HICON = 0x0010, 0x00CC0020, -14


class Info(C.Structure):
    """BITMAPINFOHEADER; no colour table is needed with 32 bits."""
    _fields_ = [("size", W.DWORD), ("width", W.LONG), ("height", W.LONG), ("planes", W.WORD), ("bits", W.WORD),
                ("compression", W.DWORD), ("image", W.DWORD), ("x", W.LONG), ("y", W.LONG),
                ("used", W.DWORD), ("important", W.DWORD)]


class Desktop:
    """The few calls of user32 and gdi32 that are needed, with their types: handles are 64 bits wide."""

    def __init__(self):
        self.user = user = C.WinDLL("user32", use_last_error=True)
        self.gdi = gdi = C.WinDLL("gdi32", use_last_error=True)
        self.callback = C.WINFUNCTYPE(W.BOOL, W.HWND, W.LPARAM)

        def declare(f, result, *args):
            f.restype, f.argtypes = result, args

        declare(user.SetProcessDpiAwarenessContext, W.BOOL, C.c_void_p)
        declare(user.EnumWindows, W.BOOL, self.callback, W.LPARAM)
        declare(user.IsWindowVisible, W.BOOL, W.HWND)
        declare(user.GetWindowThreadProcessId, W.DWORD, W.HWND, C.POINTER(W.DWORD))
        declare(user.GetClassNameW, C.c_int, W.HWND, W.LPWSTR, C.c_int)
        declare(user.GetWindowTextW, C.c_int, W.HWND, W.LPWSTR, C.c_int)
        declare(user.GetClassLongPtrW, C.c_size_t, W.HWND, C.c_int)
        declare(user.GetWindowRect, W.BOOL, W.HWND, C.POINTER(W.RECT))
        declare(user.PostMessageW, W.BOOL, W.HWND, W.UINT, W.WPARAM, W.LPARAM)
        declare(user.GetDC, W.HDC, W.HWND)
        declare(user.ReleaseDC, C.c_int, W.HWND, W.HDC)
        declare(gdi.CreateCompatibleDC, W.HDC, W.HDC)
        declare(gdi.CreateDIBSection, W.HBITMAP, W.HDC, C.POINTER(Info), W.UINT, C.POINTER(C.c_void_p),
                W.HANDLE, W.DWORD)
        declare(gdi.SelectObject, W.HGDIOBJ, W.HDC, W.HGDIOBJ)
        declare(gdi.BitBlt, W.BOOL, W.HDC, C.c_int, C.c_int, C.c_int, C.c_int, W.HDC, C.c_int, C.c_int, W.DWORD)
        declare(gdi.DeleteObject, W.BOOL, W.HGDIOBJ)
        declare(gdi.DeleteDC, W.BOOL, W.HDC)
        # Per monitor, version 2: else Windows gives this script scaled coordinates.
        user.SetProcessDpiAwarenessContext(C.c_void_p(-4))

    def window(self, pid):
        """The program's visible window and its title."""
        found = []

        def look(hwnd, _):
            owner = W.DWORD()
            self.user.GetWindowThreadProcessId(hwnd, C.byref(owner))
            name, title = C.create_unicode_buffer(256), C.create_unicode_buffer(4200)
            self.user.GetClassNameW(hwnd, name, 256)
            if owner.value == pid and name.value == "LeanGtkWindow" and self.user.IsWindowVisible(hwnd):
                self.user.GetWindowTextW(hwnd, title, 4200)
                found.append((hwnd, title.value))
            return True

        self.user.EnumWindows(self.callback(look), 0)
        return found[0] if found else (None, None)

    def picture(self, hwnd, path):
        """Writes what the screen shows at the window's place; the size and the number of colours."""
        r = W.RECT()
        if not self.user.GetWindowRect(hwnd, C.byref(r)):
            raise C.WinError(C.get_last_error())
        w, h = r.right - r.left, r.bottom - r.top
        info = Info(C.sizeof(Info), w, -h, 1, 32, 0, 0, 0, 0, 0, 0)
        bits = C.c_void_p()
        screen = self.user.GetDC(None)
        memory = self.gdi.CreateCompatibleDC(screen)
        bitmap = self.gdi.CreateDIBSection(memory, C.byref(info), 0, C.byref(bits), None, 0)
        try:
            if not bitmap:
                raise C.WinError(C.get_last_error())
            before = self.gdi.SelectObject(memory, bitmap)
            done = self.gdi.BitBlt(memory, 0, 0, w, h, screen, r.left, r.top, SRCCOPY)
            error = C.get_last_error()
            data = C.string_at(bits, 4 * w * h)
            self.gdi.SelectObject(memory, before)
            if not done:
                raise C.WinError(error)
        finally:
            if bitmap:
                self.gdi.DeleteObject(bitmap)
            self.gdi.DeleteDC(memory)
            self.user.ReleaseDC(None, screen)
        rgb = bytearray(3 * w * h)
        rgb[0::3], rgb[1::3], rgb[2::3] = data[2::4], data[1::4], data[0::4]
        path.write_bytes(png(w, h, bytes(rgb)))
        return w, h, len(set(zip(rgb[0::3], rgb[1::3], rgb[2::3])))


def png(w, h, rgb):
    def chunk(kind, body):
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))
    rows = b"".join(b"\0" + rgb[3 * w * y:3 * w * (y + 1)] for y in range(h))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) +
            chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def shown(desktop, cmd, want, path):
    """Points 1 and 2: the faults."""
    faults = []
    log = path.with_suffix(".log")
    with open(log, "wb") as out:
        program = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=out, stderr=out)
        try:
            start, last, hwnd = time.monotonic(), None, None
            while time.monotonic() - start < 60 and program.poll() is None:
                hwnd, title = desktop.window(program.pid)
                if title != last:
                    print(f"  {time.monotonic() - start:5.1f} s: title {title!a}")
                    last = title
                if title is not None and want.search(title):
                    break
                time.sleep(0.1)
            else:
                faults.append(f"no window whose title matches {want.pattern!r}; exit code {program.poll()}")
            if hwnd and program.poll() is None:
                time.sleep(2)  # the page is drawn after the title is set
                w, h, colours = desktop.picture(hwnd, path)
                print(f"  {path.name}: {w} x {h}, {colours} colours")
                if colours < 8:
                    faults.append(f"the screen shows {colours} colours at the window's place")
                if not desktop.user.GetClassLongPtrW(hwnd, GCLP_HICON):
                    faults.append("the window has no icon")
                desktop.user.PostMessageW(hwnd, WM_CLOSE, 0, 0)
                closed = time.monotonic()
                try:
                    code = program.wait(15)
                    print(f"  WM_CLOSE: exit code {code} after {time.monotonic() - closed:.1f} s")
                    if code != 0:
                        faults.append(f"exit code {code} after WM_CLOSE")
                except subprocess.TimeoutExpired:
                    faults.append("still running 15 s after WM_CLOSE")
        finally:
            if program.poll() is None:
                program.kill()
                program.wait()
    text = log.read_text(encoding="utf-8", errors="replace").strip()
    if text:
        print("  it wrote: " + ascii(text[:2000]))
    return faults


def refused(cmd, want):
    """Points 3 and 4: the faults."""
    try:
        p = subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           timeout=20)
    except subprocess.TimeoutExpired:
        return ["still running after 20 s"]
    print(f"  exit code {p.returncode}: {p.stdout.decode('utf-8', 'replace').strip()[:500]!a}")
    return [] if p.returncode == want else [f"exit code {p.returncode}, not {want}"]


def main():
    if len(sys.argv) != 4 or sys.platform != "win32":
        print(__doc__)
        return 2
    program, file, out = (Path(a).resolve() for a in sys.argv[1:])
    alone = out / "alone"
    alone.mkdir(parents=True, exist_ok=True)
    shutil.copy(program, alone / program.name)
    desktop = Desktop()
    failed = 0
    for name, act in [
            ("with a file", lambda: shown(desktop, [str(program), str(file)],
                                          re.compile(re.escape(file.name) + r" - page 1/\d+ - LeanPDF$"),
                                          out / "desktop.png")),
            ("without a file", lambda: shown(desktop, [str(program)], re.compile(r"^LeanPDF$"),
                                             out / "empty.png")),
            ("two files", lambda: refused([str(program), str(file), str(file)], 2)),
            ("no worker.exe beside it", lambda: refused([str(alone / program.name), str(file)], 1))]:
        print(f"== {name}", flush=True)
        try:
            faults = act()
        except OSError as e:
            faults = [f"{e}"]
        for f in faults:
            print(f"  FAIL: {f}")
        failed += len(faults)
    print("window.py: " + (f"FAILED, {failed} fault(s)" if failed else "passed"))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
