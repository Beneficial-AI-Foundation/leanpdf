#!/usr/bin/env python3
"""Drops files on the running viewer as Explorer does (task 28.16): posts a real WM_DROPFILES to its
window, through ctypes (standard library only). Windows; used by SRC/TOOLS/viewer-smoke-windows.sh.

  python3 -I SRC/TOOLS/wm-dropfiles.py SEEN PATTERN FILE...

The target is the one visible window of Tk's toplevel class whose title ends in "LeanPDF". `\\uXXXX`
in a FILE stands for that character, so that a shell need not pass it. Then waits until the text of
the file SEEN, which the viewer rewrites all the time (`Viewer.Smoke.smokeDrop`), matches the regular
expression PATTERN. Exit 1 when it does not within 20 s, 2 when no message could be posted.
"""
import ctypes as C
import re
import sys
import time
from ctypes import wintypes as W

WM_DROPFILES = 0x0233
GMEM_MOVEABLE_ZEROINIT = 0x0042


class DropFiles(C.Structure):
    """DROPFILES of shlobj_core.h; the names follow it, each ended by a NUL, one more at the end."""
    _fields_ = [("pFiles", W.DWORD), ("pt", W.POINT), ("fNC", W.BOOL), ("fWide", W.BOOL)]


def main() -> int:
    seen, pattern = sys.argv[1], re.compile(sys.argv[2])
    files = [re.sub(r"\\u([0-9a-fA-F]{4})", lambda m: chr(int(m[1], 16)), f).replace("/", "\\")
             for f in sys.argv[3:]]
    user, kernel = C.WinDLL("user32", use_last_error=True), C.WinDLL("kernel32", use_last_error=True)
    callback = C.WINFUNCTYPE(W.BOOL, W.HWND, W.LPARAM)
    user.EnumWindows.argtypes = [callback, W.LPARAM]
    user.IsWindowVisible.argtypes = [W.HWND]
    for f in (user.GetClassNameW, user.GetWindowTextW):
        f.argtypes = [W.HWND, W.LPWSTR, C.c_int]
    user.PostMessageW.argtypes = [W.HWND, W.UINT, W.WPARAM, W.LPARAM]
    kernel.GlobalAlloc.restype, kernel.GlobalAlloc.argtypes = W.HGLOBAL, [W.UINT, C.c_size_t]
    kernel.GlobalLock.restype, kernel.GlobalLock.argtypes = C.c_void_p, [W.HGLOBAL]
    kernel.GlobalUnlock.argtypes = [W.HGLOBAL]

    found = []

    def look(hwnd, _):
        name, title = C.create_unicode_buffer(256), C.create_unicode_buffer(1024)
        user.GetClassNameW(hwnd, name, 256)
        user.GetWindowTextW(hwnd, title, 1024)
        if user.IsWindowVisible(hwnd) and name.value == "TkTopLevel" and title.value.endswith("LeanPDF"):
            found.append(hwnd)
        return True

    user.EnumWindows(callback(look), 0)
    if len(found) != 1:
        print(f"{len(found)} viewer windows")
        return 2
    names = ("\0".join(files) + "\0\0").encode("utf-16-le")
    head = DropFiles(pFiles=C.sizeof(DropFiles), fWide=1)
    block = kernel.GlobalAlloc(GMEM_MOVEABLE_ZEROINIT, C.sizeof(head) + len(names))
    at = kernel.GlobalLock(block) if block else None
    if not at:
        print("no memory")
        return 2
    C.memmove(at, C.byref(head), C.sizeof(head))
    C.memmove(at + C.sizeof(head), names, len(names))
    kernel.GlobalUnlock(block)
    if not user.PostMessageW(found[0], WM_DROPFILES, block, 0):
        print(f"PostMessageW failed: {C.get_last_error()}")
        return 2
    # The memory block stays this process's until the viewer has read it: wait here.
    text = ""
    for _ in range(200):
        try:
            with open(seen, encoding="utf-8") as f:
                text = f.read()
        except OSError:  # being replaced
            pass
        if pattern.search(text):
            return 0
        time.sleep(0.1)
    print(f"the viewer shows {ascii(text)}, want {ascii(pattern.pattern)}")
    return 1


if __name__ == "__main__":
    sys.exit(main())
