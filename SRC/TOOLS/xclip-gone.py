#!/usr/bin/env python3
"""Programs that ask for the clipboard and go away, for the smoke test of the lean-gtk viewer (task 30.41):
through libX11 with ctypes (standard library only). Linux/X11.

  python3 -I SRC/TOOLS/xclip-gone.py N

N times: opens $DISPLAY, asks the owner of CLIPBOARD for UTF8_STRING and closes the display before the answer.
The owner must survive that. Exit 1 when nobody owns the clipboard, 2 without a display.
"""
import ctypes as C
import ctypes.util
import sys
import time

lib = C.CDLL(ctypes.util.find_library("X11") or "libX11.so.6")
P, U, I = C.c_void_p, C.c_ulong, C.c_int


def fn(name, res, *args):
    f = getattr(lib, name)
    f.restype, f.argtypes = res, args
    return f


OpenDisplay = fn("XOpenDisplay", P, C.c_char_p)
RootWindow = fn("XDefaultRootWindow", U, P)
InternAtom = fn("XInternAtom", U, P, C.c_char_p, I)
CreateWindow = fn("XCreateSimpleWindow", U, P, U, I, I, C.c_uint, C.c_uint, C.c_uint, U, U)
Convert = fn("XConvertSelection", I, P, U, U, U, U, U)
Owner = fn("XGetSelectionOwner", U, P, U)
Flush = fn("XFlush", I, P)
CloseDisplay = fn("XCloseDisplay", I, P)

for _ in range(int(sys.argv[1])):
    d = OpenDisplay(None)
    if not d:
        print("no display")
        sys.exit(2)
    clip = InternAtom(d, b"CLIPBOARD", 0)
    if not Owner(d, clip):
        print("nobody owns the clipboard")
        sys.exit(1)
    w = CreateWindow(d, RootWindow(d), 0, 0, 1, 1, 0, 0, 0)
    Convert(d, clip, InternAtom(d, b"UTF8_STRING", 0), InternAtom(d, b"P", 0), w, 0)
    Flush(d)
    CloseDisplay(d)
    time.sleep(0.1)
print("gone")
