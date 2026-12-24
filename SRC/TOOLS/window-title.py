#!/usr/bin/env python3
"""Starts a Windows program and reads the title of its Tk window from outside (task 29.25; Windows
only, standard library only). Used by SRC/TOOLS/viewer-boundary-windows.sh on the real `viewer.exe`,
which has no test hooks.

  python3 -I SRC/TOOLS/window-title.py reach   REGEX SECONDS PROGRAM [ARG...]
  python3 -I SRC/TOOLS/window-title.py resting REGEX SECONDS PROGRAM [ARG...]

`reach`: exit 0 as soon as a title matches REGEX, 1 when none does within SECONDS. `resting`: watches
for SECONDS after the window appeared; exit 0 when the program still runs and its last title matches
REGEX, else 1. The program is ended either way. Every title seen is printed with its time.
"""
import ctypes as C
import re
import subprocess
import sys
import time
from ctypes import wintypes as W


def main() -> int:
    mode, want, limit, cmd = sys.argv[1], re.compile(sys.argv[2]), float(sys.argv[3]), sys.argv[4:]
    if mode not in ("reach", "resting") or not cmd:
        print(__doc__)
        return 2
    user = C.WinDLL("user32", use_last_error=True)
    callback = C.WINFUNCTYPE(W.BOOL, W.HWND, W.LPARAM)
    user.EnumWindows.argtypes = [callback, W.LPARAM]
    user.IsWindowVisible.argtypes = [W.HWND]
    user.GetWindowThreadProcessId.argtypes = [W.HWND, C.POINTER(W.DWORD)]
    for f in (user.GetClassNameW, user.GetWindowTextW):
        f.argtypes = [W.HWND, W.LPWSTR, C.c_int]

    def title_of(pid):
        found = []

        def look(hwnd, _):
            owner = W.DWORD()
            user.GetWindowThreadProcessId(hwnd, C.byref(owner))
            name, title = C.create_unicode_buffer(256), C.create_unicode_buffer(1024)
            user.GetClassNameW(hwnd, name, 256)
            user.GetWindowTextW(hwnd, title, 1024)
            if owner.value == pid and name.value == "TkTopLevel" and user.IsWindowVisible(hwnd):
                found.append(title.value)
            return True

        user.EnumWindows(callback(look), 0)
        return found[0] if found else None

    program = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL)
    start, shown, last, code = time.monotonic(), None, None, None
    try:
        while True:
            now = time.monotonic() - start
            title = title_of(program.pid)
            if title is not None:
                shown = now if shown is None else shown
                if title != last:
                    print("  %5.1f s: title %s" % (now, ascii(title)))
                last = title
                if mode == "reach" and want.search(title):
                    return 0
            code = program.poll()
            if code is not None:
                print("  %5.1f s: the program ended by itself: exit code 0x%X" % (now, code & 0xFFFFFFFF))
                return 1
            if mode == "resting" and shown is not None and now - shown >= limit:
                if want.search(last):
                    return 0
                print("  the last title does not match %s" % ascii(want.pattern))
                return 1
            if now >= limit + (60 if mode == "resting" else 0):
                print("  after %.0f s: %s" % (now, "no title matched " + ascii(want.pattern)
                                              if shown is not None else "no window appeared"))
                return 1
            time.sleep(0.05)
    finally:
        if program.poll() is None:
            program.kill()
            program.wait()


if __name__ == "__main__":
    sys.exit(main())
