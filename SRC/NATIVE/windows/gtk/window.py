#!/usr/bin/env python3
"""Starts the lean-gtk viewer for Windows as a user does and looks at its window from outside (tasks 30.17a
to 30.17c, 30.49; Windows only, standard library only).

  python -I SRC/NATIVE/windows/gtk/window.py PROGRAM.exe FILE.pdf OUT-DIR
  python -I SRC/NATIVE/windows/gtk/window.py --dialogs SMOKE.exe FILE.pdf OUT-DIR
  python -I SRC/NATIVE/windows/gtk/window.py --keys SMOKE.exe FILE.pdf OUT-DIR

1. With the file: within 60 s there is a visible window of the class `LeanGtkWindow` that belongs to the
   program and whose title names the file and its page. What the screen shows at its place is written to
   OUT-DIR/desktop.png and may not be of one colour. The window has an icon. With its frame it lies in the part of the
   screen that the task bar leaves, and its content has 1200 by 960 units of 1/96 inch or, on a side with less room, what
   there is room for. Then a copy of the file with
   another name is dropped on it, by the message that Explorer's drop ends in (WM_DROPFILES): within 30 s the
   title names that copy, and OUT-DIR/dropped.png shows it. WM_CLOSE, which is what the close
   button sends, ends the program with exit code 0 within 15 s.
2. Without a file: the same, with the title `LeanPDF`, and OUT-DIR/empty.png.
3. With two files: the usage text through a pipe and exit code 2. No window. With `--help`: the same text and 0.
4. A copy of the program without worker.exe beside it: exit code 1 and the reason. No window.
5. The program is one without a console (the subsystem in its header is 2). Started as Explorer does, by a program without a
   console and without outputs, points 3 and 4 show a message box with the text: OUT-DIR/message-2.png and message-1.png.
   Its button ends the program with the same exit code.
6. Started from a console and without outputs, point 3 writes the text to that console and shows no box.

With --dialogs: runs viewer-gtk-win-smoke.exe with the steps that ask for the dialogs of Windows, and answers each:
types the full name of a file into its field and presses its button. The first saves the marked document as
`new.pdf`, the second opens `other file.pdf`; OUT-DIR/dialog-1.png and dialog-2.png show them. The run ends with
exit code 0, and then new.pdf is the file with something after its last byte, and no other file was made.

With --keys: runs viewer-gtk-win-smoke.exe --watch, whose title ends with the zoom, brings its window to the front (by a click
on its status line if need be) and presses real keys with SendInput: Control with +, - and 0, by the places of the keys on a
US, a German and a French keyboard, and on the number pad with NumLock on and off. After each the title must have a larger
zoom, a smaller one, 100 % or the same. The French - does nothing yet (it is on the key 6, and lean-gtk tells only that): that
is written down and is no fault, whatever it does. OUT-DIR/keys.log has what the window's code told of each key.
On your own machine: do not type meanwhile. The layouts join the list of your keyboards for that time.

Exit code 0 if all of it holds. A program that does not end is killed. Only --keys sends keys and moves the pointer.
"""
import ctypes as C
import os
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
DETACHED_PROCESS, CREATE_NEW_CONSOLE = 0x8, 0x10
WM_GETTEXT = 0x0D
WM_SETTEXT, WM_COMMAND, WM_DROPFILES, IDOK, SMTO_ABORTIFHUNG, GHND = 0x000C, 0x0111, 0x0233, 1, 2, 0x42


class Info(C.Structure):
    """BITMAPINFOHEADER; no colour table is needed with 32 bits."""
    _fields_ = [("size", W.DWORD), ("width", W.LONG), ("height", W.LONG), ("planes", W.WORD), ("bits", W.WORD),
                ("compression", W.DWORD), ("image", W.DWORD), ("x", W.LONG), ("y", W.LONG),
                ("used", W.DWORD), ("important", W.DWORD)]


class Monitor(C.Structure):
    """MONITORINFO."""
    _fields_ = [("size", W.DWORD), ("all", W.RECT), ("work", W.RECT), ("flags", W.DWORD)]


class Mouse(C.Structure):
    _fields_ = [("x", W.LONG), ("y", W.LONG), ("data", W.DWORD), ("flags", W.DWORD), ("time", W.DWORD),
                ("extra", C.c_size_t)]


class Key(C.Structure):
    _fields_ = [("code", W.WORD), ("scan", W.WORD), ("flags", W.DWORD), ("time", W.DWORD), ("extra", C.c_size_t)]


class Either(C.Union):
    _fields_ = [("mouse", Mouse), ("key", Key)]


class Input(C.Structure):
    _fields_ = [("type", W.DWORD), ("of", Either)]


class Desktop:
    """The few calls of user32 and gdi32 that are needed, with their types: handles are 64 bits wide."""

    def __init__(self):
        self.user = user = C.WinDLL("user32", use_last_error=True)
        self.gdi = gdi = C.WinDLL("gdi32", use_last_error=True)
        self.kernel = kernel = C.WinDLL("kernel32", use_last_error=True)
        self.callback = C.WINFUNCTYPE(W.BOOL, W.HWND, W.LPARAM)

        def declare(f, result, *args):
            f.restype, f.argtypes = result, args

        declare(user.SetProcessDpiAwarenessContext, W.BOOL, C.c_void_p)
        declare(user.EnumWindows, W.BOOL, self.callback, W.LPARAM)
        declare(user.EnumChildWindows, W.BOOL, W.HWND, self.callback, W.LPARAM)
        declare(user.GetParent, W.HWND, W.HWND)
        declare(user.GetDlgItem, W.HWND, W.HWND, C.c_int)
        declare(user.SendMessageTimeoutW, C.c_ssize_t, W.HWND, W.UINT, W.WPARAM, W.LPCWSTR, W.UINT, W.UINT,
                C.POINTER(C.c_size_t))
        declare(kernel.GlobalAlloc, W.HGLOBAL, W.UINT, C.c_size_t)
        declare(kernel.GlobalLock, C.c_void_p, W.HGLOBAL)
        declare(kernel.GlobalUnlock, W.BOOL, W.HGLOBAL)
        declare(user.IsWindowVisible, W.BOOL, W.HWND)
        declare(user.GetWindowThreadProcessId, W.DWORD, W.HWND, C.POINTER(W.DWORD))
        declare(user.GetClassNameW, C.c_int, W.HWND, W.LPWSTR, C.c_int)
        declare(user.GetWindowTextW, C.c_int, W.HWND, W.LPWSTR, C.c_int)
        declare(user.GetClassLongPtrW, C.c_size_t, W.HWND, C.c_int)
        declare(user.GetWindowRect, W.BOOL, W.HWND, C.POINTER(W.RECT))
        declare(user.PostMessageW, W.BOOL, W.HWND, W.UINT, W.WPARAM, W.LPARAM)
        declare(user.GetDC, W.HDC, W.HWND)
        declare(user.GetClientRect, W.BOOL, W.HWND, C.POINTER(W.RECT))
        declare(user.ClientToScreen, W.BOOL, W.HWND, C.POINTER(W.POINT))
        declare(user.GetDpiForWindow, W.UINT, W.HWND)
        declare(user.MonitorFromWindow, W.HANDLE, W.HWND, W.DWORD)
        declare(user.GetMonitorInfoW, W.BOOL, W.HANDLE, C.POINTER(Monitor))
        declare(user.AdjustWindowRectExForDpi, W.BOOL, C.POINTER(W.RECT), W.DWORD, W.BOOL, W.DWORD, W.UINT)
        declare(user.SendInput, W.UINT, W.UINT, C.POINTER(Input), C.c_int)
        declare(user.SetCursorPos, W.BOOL, C.c_int, C.c_int)
        declare(user.GetForegroundWindow, W.HWND)
        declare(user.SetForegroundWindow, W.BOOL, W.HWND)
        declare(user.SetWindowPos, W.BOOL, W.HWND, W.HWND, C.c_int, C.c_int, C.c_int, C.c_int, W.UINT)
        declare(user.GetKeyboardLayout, W.HANDLE, W.DWORD)
        declare(user.GetKeyboardLayoutList, C.c_int, C.c_int, C.POINTER(W.HANDLE))
        declare(user.LoadKeyboardLayoutW, W.HANDLE, W.LPCWSTR, W.UINT)
        declare(user.UnloadKeyboardLayout, W.BOOL, W.HANDLE)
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

    def kind(self, hwnd):
        name = C.create_unicode_buffer(256)
        self.user.GetClassNameW(hwnd, name, 256)
        return name.value

    def drop(self, hwnd, files):
        """Tells the window that these files were dropped at 200, 200, as the shell does. Windows gives the
        block to the other program, which frees it."""
        block = struct.pack("<IiiII", 20, 200, 200, 0, 1) + "".join(f"{f}\0" for f in files).encode("utf-16-le") + b"\0\0"
        memory = self.kernel.GlobalAlloc(GHND, len(block))
        place = self.kernel.GlobalLock(memory) if memory else None
        if not place:
            raise C.WinError(C.get_last_error())
        C.memmove(place, block, len(block))
        self.kernel.GlobalUnlock(memory)
        if not self.user.PostMessageW(hwnd, WM_DROPFILES, memory, 0):
            raise C.WinError(C.get_last_error())

    def answer(self, dialog, path):
        """Types the path into the field for the name and presses the first button; the faults."""
        edits, all_of_it = [], []

        def look(hwnd, _):
            parent = self.kind(self.user.GetParent(hwnd))
            all_of_it.append(f"{parent}/{self.kind(hwnd)}")
            if self.kind(hwnd) == "Edit" and parent == "ComboBox" and self.user.IsWindowVisible(hwnd):
                edits.append(hwnd)
            return True

        self.user.EnumChildWindows(dialog, self.callback(look), 0)
        if len(edits) != 1:
            return [f"a dialog with {len(edits)} fields for a name: {sorted(set(all_of_it))}"]
        result = C.c_size_t()
        if not self.user.SendMessageTimeoutW(edits[0], WM_SETTEXT, 0, str(path), SMTO_ABORTIFHUNG, 5000,
                                             C.byref(result)):
            return ["the field of the dialog does not take the name"]
        self.user.PostMessageW(dialog, WM_COMMAND, IDOK, self.user.GetDlgItem(dialog, IDOK) or 0)
        return []

    def texts(self, dialog):
        """What the parts of a message box say, one after the other."""
        found = []

        def look(hwnd, _):
            text = C.create_unicode_buffer(4200)
            self.user.SendMessageTimeoutW(hwnd, WM_GETTEXT, 4200, text, 0, 2000, None)
            found.append(text.value)
            return True

        self.user.EnumChildWindows(dialog, self.callback(look), 0)
        return " | ".join(found)

    def place(self, hwnd):
        """The faults of the size and the place that the window has at the start."""
        dpi, frame, outer, inner = self.user.GetDpiForWindow(hwnd), W.RECT(), W.RECT(), W.RECT()
        m = Monitor(C.sizeof(Monitor))
        if not (dpi and self.user.GetWindowRect(hwnd, C.byref(outer)) and self.user.GetClientRect(hwnd, C.byref(inner)) and
                self.user.GetMonitorInfoW(self.user.MonitorFromWindow(hwnd, 2), C.byref(m)) and
                self.user.AdjustWindowRectExForDpi(C.byref(frame), 0xCF0000, False, 0, dpi)):
            raise C.WinError(C.get_last_error())
        work, faults = m.work, []
        print(f"  at {dpi} dots per inch: content {inner.right} x {inner.bottom}, window {outer.left},{outer.top} to "
              f"{outer.right},{outer.bottom}, free part of the screen {work.left},{work.top} to {work.right},{work.bottom}")
        if outer.left < work.left or outer.top < work.top or outer.right > work.right or outer.bottom > work.bottom:
            faults.append("the window is not inside the free part of the screen")
        for side, has, usual, room in (
                ("width", inner.right, 1200, work.right - work.left - (frame.right - frame.left)),
                ("height", inner.bottom, 960, work.bottom - work.top - (frame.bottom - frame.top))):
            want = max(200, min(usual, room * 96 // dpi)) * dpi / 96
            if abs(has - want) > 1:
                faults.append(f"the {side} of the content is {has}, not {want:.0f}; there is room for {room}")
        return faults

    def send(self, *inputs):
        if self.user.SendInput(len(inputs), (Input * len(inputs))(*inputs), C.sizeof(Input)) != len(inputs):
            raise C.WinError(C.get_last_error())

    def front(self, hwnd):
        """Brings the window to the front; whether it is there."""
        self.user.SetWindowPos(hwnd, -1, 0, 0, 0, 0, 0x1 | 0x2 | 0x10)  # above the others, so that a click arrives
        self.user.SetForegroundWindow(hwnd)
        time.sleep(0.5)
        if self.user.GetForegroundWindow() != hwnd:
            r = W.RECT()
            self.user.GetClientRect(hwnd, C.byref(r))
            p = W.POINT(r.right // 2, r.bottom - 6)
            self.user.ClientToScreen(hwnd, C.byref(p))
            self.user.SetCursorPos(p.x, p.y)
            self.send(*[Input(0, Either(mouse=Mouse(flags=f))) for f in (0x2, 0x4)])
            time.sleep(0.5)
        return self.user.GetForegroundWindow() == hwnd

    def press(self, hwnd, *keys):
        """Presses keys in this order and releases them in the other. Each is its code or 0, its place, and more flags."""
        if self.user.GetForegroundWindow() != hwnd:
            raise OSError("another window has the keyboard")
        self.send(*[Input(1, Either(key=Key(code, scan, more | up))) for up, order in ((0, keys), (2, keys[::-1]))
                    for code, scan, more in order])

    def consoles(self):
        """The console windows that are to be seen, of any program."""
        found = set()

        def look(hwnd, _):
            if self.user.IsWindowVisible(hwnd) and self.kind(hwnd) in ("ConsoleWindowClass", "CASCADIA_HOSTING_WINDOW_CLASS"):
                found.add(hwnd)
            return True

        self.user.EnumWindows(self.callback(look), 0)
        return found

    def window(self, pid, kind="LeanGtkWindow"):
        """The program's visible window and its title."""
        found = []

        def look(hwnd, _):
            owner = W.DWORD()
            self.user.GetWindowThreadProcessId(hwnd, C.byref(owner))
            name, title = C.create_unicode_buffer(256), C.create_unicode_buffer(4200)
            self.user.GetClassNameW(hwnd, name, 256)
            if owner.value == pid and name.value == kind and self.user.IsWindowVisible(hwnd):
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


def titled(desktop, program, want, seconds):
    """Waits for a title; whether it came."""
    begin = time.monotonic()
    while time.monotonic() - begin < seconds and program.poll() is None:
        _, title = desktop.window(program.pid)
        if title is not None and want.search(title):
            return True
        time.sleep(0.1)
    return False


def shown(desktop, cmd, want, path, dropped=None):
    """Points 1 and 2: the faults."""
    faults = []
    log = path.with_suffix(".log")
    before = desktop.consoles()
    with open(log, "wb") as out:
        env = {k: v for k, v in os.environ.items() if k.upper() != "LEANPDF_VIEWER_GEOMETRY"}
        program = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=out, stderr=out, env=env)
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
                faults += desktop.place(hwnd)
                time.sleep(2)  # the page is drawn after the title is set
                w, h, colours = desktop.picture(hwnd, path)
                print(f"  {path.name}: {w} x {h}, {colours} colours")
                if colours < 8:
                    faults.append(f"the screen shows {colours} colours at the window's place")
                if desktop.consoles() - before:
                    faults.append("a console window has opened, for the program or its worker")
                if not desktop.user.GetClassLongPtrW(hwnd, GCLP_HICON):
                    faults.append("the window has no icon")
                if dropped:
                    desktop.drop(hwnd, [dropped])
                    if titled(desktop, program, re.compile("^" + re.escape(dropped.name) + r" - page 1/\d+ - LeanPDF$"), 30):
                        time.sleep(2)
                        w, h, colours = desktop.picture(hwnd, path.with_name("dropped.png"))
                        print(f"  dropped.png: {w} x {h}, {colours} colours")
                        if colours < 8:
                            faults.append(f"the screen shows {colours} colours after the drop")
                    else:
                        faults.append(f"the dropped file is not shown: title {desktop.window(program.pid)[1]!a}")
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


def refused(cmd, want, text):
    """Points 3 and 4: the faults."""
    try:
        p = subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           timeout=20)
    except subprocess.TimeoutExpired:
        return ["still running after 20 s"]
    said = p.stdout.decode("utf-8", "replace")
    print(f"  exit code {p.returncode}: {said.strip()[:500]!a}")
    return ([] if p.returncode == want else [f"exit code {p.returncode}, not {want}"]) + (
        [] if text in said else [f"it did not write {text!a}"])


def subsystem(program):
    """The kind of the program: 2 with windows only, 3 with a console."""
    data = program.read_bytes()
    return struct.unpack_from("<H", data, struct.unpack_from("<I", data, 60)[0] + 24 + 68)[0]


def starter(note, cmd):
    """--start: this script again, as the program that starts the viewer without outputs. It writes the number of the
    process to a file, then its exit code, then what the console shows, if there is one."""
    kernel = C.WinDLL("kernel32", use_last_error=True)
    program = subprocess.Popen(cmd)
    note.write_text(f"{program.pid}\n")
    code = program.wait(60)
    shown = ""
    kernel.CreateFileW.restype = W.HANDLE
    kernel.CreateFileW.argtypes = [W.LPCWSTR, W.DWORD, W.DWORD, C.c_void_p, W.DWORD, W.DWORD, W.HANDLE]
    kernel.ReadConsoleOutputCharacterW.argtypes = [W.HANDLE, W.LPWSTR, W.DWORD, W.DWORD, C.POINTER(W.DWORD)]
    if kernel.GetConsoleWindow():
        console = kernel.CreateFileW("CONOUT$", 0xC0000000, 3, None, 3, 0, None)
        room, n = C.create_unicode_buffer(8001), W.DWORD()
        if kernel.ReadConsoleOutputCharacterW(console, room, 8000, 0, C.byref(n)):
            shown = " ".join(room.value.split())
    note.write_text(f"{program.pid}\n{code}\n{shown}\n", encoding="utf-8")


def started(cmd, note, flags):
    """Starts `starter` with these flags; the process and the number of the viewer's process."""
    outer = subprocess.Popen([sys.executable, "-I", __file__, "--start", str(note), *map(str, cmd)], creationflags=flags)
    begin = time.monotonic()
    while time.monotonic() - begin < 20:
        lines = note.read_text(encoding="utf-8").splitlines() if note.exists() else []
        if lines:
            return outer, int(lines[0])
        time.sleep(0.1)
    outer.kill()
    raise OSError("the program was not started")


def boxed(desktop, cmd, want, text, out):
    """Point 5: the faults."""
    note = out / f"message-{want}.txt"
    outer, pid = started(cmd, note, DETACHED_PROCESS)
    faults, begin, box = [], time.monotonic(), None
    while not box and outer.poll() is None and time.monotonic() - begin < 20:
        time.sleep(0.1)
        box, title = desktop.window(pid, "#32770")
    if not box:
        outer.kill()
        return ["no message box came"]
    time.sleep(1)
    desktop.picture(box, out / f"message-{want}.png")
    said = desktop.texts(box)
    print(f"  {title!a}: {said[:500]!a}")
    if text not in said:
        faults.append(f"the box does not say {text!a}")
    # A box with only the button OK gives it the number of Cancel.
    desktop.user.PostMessageW(box, WM_CLOSE, 0, 0)
    try:
        outer.wait(20)
    except subprocess.TimeoutExpired:
        outer.kill()
        return faults + ["still running 20 s after the box was closed"]
    code = note.read_text(encoding="utf-8").splitlines()[1]
    return faults + ([] if code == str(want) else [f"exit code {code}, not {want}"])


def in_console(cmd, want, text, out):
    """Point 6: the faults."""
    note = out / "console.txt"
    outer, _ = started(cmd, note, CREATE_NEW_CONSOLE)
    try:
        outer.wait(30)
    except subprocess.TimeoutExpired:
        outer.kill()
        return ["still running after 30 s: is there a message box?"]
    lines = note.read_text(encoding="utf-8").splitlines() + ["", ""]
    print(f"  exit code {lines[1]}, the console shows {lines[2][:500]!a}")
    return ([] if lines[1] == str(want) else [f"exit code {lines[1]}, not {want}"]) + (
        [] if text in lines[2] else [f"the console does not show {text!a}"])


def dialogs(desktop, smoke, file, out):
    """--dialogs: the faults."""
    place = out / "dialogs"
    place.mkdir(parents=True, exist_ok=True)
    document, saved, other = place / "a.pdf", place / "new.pdf", place / "other file.pdf"
    if any(place.iterdir()):
        return [f"{place} is not empty"]
    shutil.copy(file, document)
    shutil.copy(file, other)
    faults, answers, seen = [], [saved, other], None
    log = out / "dialogs.log"
    with open(log, "wb") as text:
        program = subprocess.Popen([str(smoke), str(out), str(document), saved.name, other.name],
                                   stdin=subprocess.DEVNULL, stdout=text, stderr=text)
        begin = time.monotonic()
        while program.poll() is None and time.monotonic() - begin < 240 and not faults:
            dialog, title = desktop.window(program.pid, "#32770")
            if dialog and dialog != seen:
                seen = dialog
                number = 3 - len(answers)
                time.sleep(2)  # it fills its lists
                w, h, _ = desktop.picture(dialog, out / f"dialog-{number}.png")
                print(f"  {time.monotonic() - begin:5.1f} s: dialog {number}, {title!a}, {w} x {h}")
                faults += desktop.answer(dialog, answers.pop(0)) if answers else ["one dialog too many"]
            time.sleep(0.1)
        if program.poll() is None:
            faults.append("it was stopped")
            program.kill()
        code = program.wait()
    print(ascii(log.read_text(encoding="utf-8", errors="replace")).replace("\\r", "").replace("\\n", "\n"))
    if code != 0:
        faults.append(f"exit code {code}")
    if answers:
        faults.append(f"{len(answers)} dialog(s) did not come")
    before = file.read_bytes()
    after = saved.read_bytes() if saved.exists() else b""
    if not after.startswith(before) or len(after) == len(before):
        faults.append(f"new.pdf is not the file with an update: {len(before)} bytes, now {len(after)}")
    if document.read_bytes() != before or other.read_bytes() != before:
        faults.append("another file than new.pdf was changed")
    names = sorted(p.name for p in place.iterdir())
    if names != ["a.pdf", "new.pdf", "other file.pdf"]:
        faults.append(f"the folder holds {names}")
    return faults


PLACE = 8  # KEYEVENTF_SCANCODE: the key is named by its place, and the layout says what it is.
CONTROL, SHIFT, NUMLOCK = (0, 0x1D, PLACE), (0, 0x2A, PLACE), (0x90, 0x45, 1)
LARGER, SMALLER, ACTUAL, SAME, UNKNOWN = "larger", "smaller", "100 %", "the same", "not known"
PLUS, MINUS, ZERO = (0, 0x4E, PLACE), (0, 0x4A, PLACE), (0, 0x52, PLACE)  # number pad
KEYS = [
    ("00000409", "US", [("=", [(0, 0x0D, PLACE)], LARGER), ("-", [(0, 0x0C, PLACE)], SMALLER),
                        ("Shift and =", [SHIFT, (0, 0x0D, PLACE)], LARGER), ("0", [(0, 0x0B, PLACE)], ACTUAL)]),
    ("00000407", "German", [("+", [(0, 0x1B, PLACE)], LARGER), ("-", [(0, 0x35, PLACE)], SMALLER),
                            ("+ again", [(0, 0x1B, PLACE)], LARGER), ("0", [(0, 0x0B, PLACE)], ACTUAL)]),
    ("0000040C", "French", [("=", [(0, 0x0D, PLACE)], LARGER), ("Shift and =", [SHIFT, (0, 0x0D, PLACE)], LARGER),
                            ("-, the key 6", [(0, 0x07, PLACE)], UNKNOWN), ("0, the key a grave", [(0, 0x0B, PLACE)], ACTUAL)])]
PAD = [("+", [PLUS], LARGER), ("-", [MINUS], SMALLER), ("+ again", [PLUS], LARGER)]


def keys(desktop, smoke, file, out):
    """--keys: the faults."""
    out.mkdir(parents=True, exist_ok=True)
    faults, user, log = [], desktop.user, out / "keys.log"
    zoom_of = re.compile(r" - LeanPDF - (\d+) %$")
    room = (W.HANDLE * 64)()
    before = set(room[:user.GetKeyboardLayoutList(64, room)])
    with open(log, "wb") as text:
        program = subprocess.Popen([str(smoke), "--watch", str(file)], stdin=subprocess.DEVNULL, stdout=text, stderr=text)

        def zoom():
            found = zoom_of.search(desktop.window(program.pid)[1] or "")
            return int(found.group(1)) if found else 0

        def told():
            """What the window's code told of the keys so far."""
            return [line for line in log.read_text(encoding="utf-8", errors="replace").splitlines() if line.startswith("key ")]

        def locked():
            """Whether NumLock is on, as the window sees it with the next key."""
            n = len(told())
            desktop.press(hwnd, CONTROL)
            begin = time.monotonic()
            while len(told()) == n:
                if time.monotonic() - begin > 10:
                    raise OSError("no key reaches the window")
                time.sleep(0.05)
            return bool(int(told()[-1].split()[5]) & 512)

        def lock(on):
            if locked() != on:
                desktop.press(hwnd, NUMLOCK)
                if locked() != on:
                    raise OSError("NumLock does not change")

        def check(where, name, pressed, want):
            old = zoom()
            holds = {LARGER: lambda z: z > old, SMALLER: lambda z: 0 < z < old, ACTUAL: lambda z: z == 100}.get(want)
            desktop.press(hwnd, CONTROL, *pressed)
            begin = time.monotonic()
            while time.monotonic() - begin < (10 if holds else 1.5) and not (holds and holds(zoom())):
                time.sleep(0.05)
            new = zoom()
            good = holds(new) if holds else want == UNKNOWN or new == old
            print(f"  {where}, Control and {name}: {old} % to {new} %, wanted {want}; {ascii(told()[-1])}")
            if not good:
                faults.append(f"{where}, Control and {name}: {old} % to {new} %, wanted {want}")

        locks, first, thread = None, None, 0
        try:
            begin = time.monotonic()
            while not zoom() and program.poll() is None and time.monotonic() - begin < 60:
                time.sleep(0.1)
            hwnd, title = desktop.window(program.pid)
            if not zoom():
                return [f"no window with the zoom in its title: {title!a}"]
            time.sleep(1)
            if not desktop.front(hwnd):
                return ["the window does not come to the front"]
            thread = user.GetWindowThreadProcessId(hwnd, None)
            first = user.GetKeyboardLayout(thread)
            locks = locked()
            for name, where, rows in KEYS:
                layout = user.LoadKeyboardLayoutW(name, 0x80)  # KLF_NOTELLSHELL
                user.PostMessageW(hwnd, 0x50, 0, layout or 0)  # WM_INPUTLANGCHANGEREQUEST
                begin = time.monotonic()
                while user.GetKeyboardLayout(thread) != layout and time.monotonic() - begin < 5:
                    time.sleep(0.05)
                if not layout or user.GetKeyboardLayout(thread) != layout:
                    faults.append(f"the {where} keyboard could not be chosen")
                    continue
                for row in rows:
                    check(where, *row)
            for on in (True, False):
                lock(on)
                where = f"number pad, NumLock {'on' if on else 'off'}"
                for row in PAD + [("0", [ZERO], ACTUAL if on else SAME)]:
                    check(where, *row)
            time.sleep(1)
            desktop.picture(hwnd, out / "keys.png")
            if first:
                user.PostMessageW(hwnd, 0x50, 0, first)
            lock(locks)
            locks = None
            user.PostMessageW(hwnd, WM_CLOSE, 0, 0)
            try:
                code = program.wait(15)
                if code != 0:
                    faults.append(f"exit code {code}")
            except subprocess.TimeoutExpired:
                faults.append("still running 15 s after WM_CLOSE")
        except OSError as e:
            faults.append(f"{e}")
        finally:
            if program.poll() is None:
                program.kill()
                program.wait()
            for layout in set(room[:user.GetKeyboardLayoutList(64, room)]) - before:
                user.UnloadKeyboardLayout(layout)
    print(ascii(log.read_text(encoding="utf-8", errors="replace")).replace("\\r", "").replace("\\n", "\n"))
    return faults


def main():
    modes = {"--dialogs": dialogs, "--keys": keys}
    if len(sys.argv) == 5 and sys.argv[1] in modes and sys.platform == "win32":
        faults = modes[sys.argv[1]](Desktop(), *(Path(a).resolve() for a in sys.argv[2:]))
        for f in faults:
            print(f"  FAIL: {f}")
        print("window.py: " + (f"FAILED, {len(faults)} fault(s)" if faults else "passed"))
        return 1 if faults else 0
    if len(sys.argv) > 3 and sys.argv[1] == "--start" and sys.platform == "win32":
        return starter(Path(sys.argv[2]), sys.argv[3:])
    if len(sys.argv) != 4 or sys.platform != "win32":
        print(__doc__)
        return 2
    program, file, out = (Path(a).resolve() for a in sys.argv[1:])
    alone = out / "alone"
    alone.mkdir(parents=True, exist_ok=True)
    shutil.copy(program, alone / program.name)
    # A letter that no code page of the runner shares with another one: the name goes through in UTF-16.
    dropped = out / "dropped ü 文.pdf"
    shutil.copy(file, dropped)
    usage, missing = "usage: viewer-gtk [FILE.pdf]", "viewer-gtk: no document worker at"
    desktop = Desktop()
    failed = 0
    for name, act in [
            ("with a file", lambda: shown(desktop, [str(program), str(file)],
                                          re.compile(re.escape(file.name) + r" - page 1/\d+ - LeanPDF$"),
                                          out / "desktop.png", dropped)),
            ("without a file", lambda: shown(desktop, [str(program)], re.compile(r"^LeanPDF$"),
                                             out / "empty.png")),
            ("two files", lambda: refused([str(program), str(file), str(file)], 2, usage)),
            ("--help", lambda: refused([str(program), "--help"], 0, usage)),
            ("no worker.exe beside it", lambda: refused([str(alone / program.name), str(file)], 1, missing)),
            ("the kind of the program", lambda: [] if subsystem(program) == 2 else ["it has a console window"]),
            ("two files, without a console", lambda: boxed(desktop, [program, file, file], 2, usage, out)),
            ("no worker.exe, without a console", lambda: boxed(desktop, [alone / program.name, file], 1, missing, out)),
            ("two files, in a console", lambda: in_console([program, file, file], 2, usage, out))]:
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
