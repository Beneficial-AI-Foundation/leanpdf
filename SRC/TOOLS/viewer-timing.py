#!/usr/bin/env python3
"""Times an X11 viewer from outside, with no help from the program (tasks 30.5, 30.9, 30.21), so the
Tk viewer and `viewer-gtk` are measured by one method. Standard library, Xvfb, libX11, libXtst.

  python3 -I SRC/TOOLS/viewer-timing.py [--size WxH] [--runs N] [--steps N] PROGRAM FILE.pdf

It starts its own Xvfb and, N times, the program with the file. The screen is read as pixels:

  first page   from starting the process until the screen has reached the picture that then stays
               for one second (page drawn, thumbnails and status line included)
  scroll       one wheel notch is sent (XTest); the time until the first changed pixel and until the
               last change of that notch, sampled about every 2 ms in a strip of 48 columns through the page.
               The next notch follows 60 ms after the last change.
  memory       VmHWM of the program and of its largest child, at the end

The numbers contain the X server's drawing and up to one sampling step. A viewer that animates its
scrolling has a late last change by design: compare the first change, and give both.
"""
import argparse
import ctypes as C
import os
import statistics
import subprocess
import sys
import time


class XImage(C.Structure):
    _fields_ = [("width", C.c_int), ("height", C.c_int), ("xoffset", C.c_int), ("format", C.c_int),
                ("data", C.POINTER(C.c_char)), ("byte_order", C.c_int), ("bitmap_unit", C.c_int),
                ("bitmap_bit_order", C.c_int), ("bitmap_pad", C.c_int), ("depth", C.c_int),
                ("bytes_per_line", C.c_int)]


X = C.CDLL("libX11.so.6")
T = C.CDLL("libXtst.so.6")
X.XOpenDisplay.restype = C.c_void_p
X.XOpenDisplay.argtypes = [C.c_char_p]
X.XDefaultRootWindow.restype = C.c_ulong
X.XDefaultRootWindow.argtypes = [C.c_void_p]
X.XGetImage.restype = C.POINTER(XImage)
X.XGetImage.argtypes = [C.c_void_p, C.c_ulong, C.c_int, C.c_int, C.c_uint, C.c_uint, C.c_ulong, C.c_int]
X.XDestroyImage.argtypes = [C.POINTER(XImage)]
X.XSync.argtypes = [C.c_void_p, C.c_int]
X.XCloseDisplay.argtypes = [C.c_void_p]
T.XTestFakeMotionEvent.argtypes = [C.c_void_p, C.c_int, C.c_int, C.c_int, C.c_ulong]
T.XTestFakeButtonEvent.argtypes = [C.c_void_p, C.c_uint, C.c_int, C.c_ulong]


def shot(d, root, x, y, w, h):
    p = X.XGetImage(d, root, x, y, w, h, 0xFFFFFFFF, 2)
    if not p:
        raise RuntimeError("XGetImage failed")
    data = C.string_at(p.contents.data, p.contents.bytes_per_line * p.contents.height)
    X.XDestroyImage(p)
    return data


def children(pid):
    out = []
    for t in os.listdir("/proc/%d/task" % pid):
        with open("/proc/%d/task/%s/children" % (pid, t)) as f:
            for c in f.read().split():
                out += [int(c)] + children(int(c))
    return out


def peak(pid):
    with open("/proc/%d/status" % pid) as f:
        for line in f:
            if line.startswith("VmHWM:"):
                return int(line.split()[1]) / 1024
    return 0.0


def settle(read, quiet, limit):
    """Time of the last change once nothing changed for `quiet` seconds, and the last picture."""
    end = time.monotonic() + limit
    last, at = read(), time.monotonic()
    while time.monotonic() - at < quiet:
        if time.monotonic() > end:
            raise RuntimeError("the screen never came to rest")
        now = read()
        if now != last:
            last, at = now, time.monotonic()
        time.sleep(0.001)
    return at, last


def pct(xs, q):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(q * len(xs)))]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--size", default="1920x1080")
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--steps", type=int, default=60)
    ap.add_argument("program")
    ap.add_argument("file")
    a = ap.parse_args()
    w, h = (int(v) for v in a.size.split("x"))
    r, fd = os.pipe()
    server = subprocess.Popen(["Xvfb", "-displayfd", str(fd), "-screen", "0", "%dx%dx24" % (w, h), "-nolisten", "tcp"],
                              pass_fds=[fd], stderr=subprocess.DEVNULL)
    os.close(fd)
    name = ":" + os.read(r, 16).decode().strip()
    d = X.XOpenDisplay(name.encode())
    if not d:
        sys.exit("viewer-timing: no X server")
    root = X.XDefaultRootWindow(d)
    env = dict(os.environ, DISPLAY=name, LEANPDF_VIEWER_GEOMETRY=a.size, LEANPDF_VIEWER_VIEW="continuous")
    first, begin, done, mem, kid, dead = [], [], [], [], [], 0
    try:
        for _ in range(a.runs):
            blank = shot(d, root, 0, 0, w, h)
            t0 = time.monotonic()
            p = subprocess.Popen([a.program, a.file], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            try:
                while shot(d, root, 0, 0, w, h) == blank:
                    if p.poll() is not None or time.monotonic() - t0 > 30:
                        sys.exit("viewer-timing: no window")
                    time.sleep(0.002)
                at, _ = settle(lambda: shot(d, root, 0, 0, w, h), 1.0, 30)
                first.append((at - t0) * 1000)
                x, y = w * 5 // 8, h // 2
                T.XTestFakeMotionEvent(d, -1, x, y, 0)
                X.XSync(d, 0)
                strip = lambda: shot(d, root, x - 24, h // 5, 48, h * 3 // 5)
                _, last = settle(strip, 0.3, 10)
                for _ in range(a.steps):
                    s = time.monotonic()
                    T.XTestFakeButtonEvent(d, 5, 1, 0)
                    T.XTestFakeButtonEvent(d, 5, 0, 0)
                    X.XSync(d, 0)
                    b = None
                    while b is None and time.monotonic() - s < 1:
                        now = strip()
                        if now != last:
                            b = time.monotonic()
                    if b is None:
                        dead += 1
                        continue
                    at, last = settle(strip, 0.06, 10)
                    begin.append((b - s) * 1000)
                    done.append((max(at, b) - s) * 1000)
                mem.append(peak(p.pid))
                kid.append(max([peak(c) for c in children(p.pid)] or [0.0]))
            finally:
                p.kill()
                p.wait()
                time.sleep(0.3)
    finally:
        X.XCloseDisplay(d)
        server.terminate()
        server.wait()
    print("%s, %s, %s, %d runs" % (os.path.basename(a.program), os.path.basename(a.file), a.size, a.runs))
    print("  first page ms: median %.0f, min %.0f, max %.0f" % (statistics.median(first), min(first), max(first)))
    if begin:
        print("  scroll, %d notches (%d without a change): first change ms median %.1f, p95 %.1f, max %.1f;"
              " last change ms median %.1f, p95 %.1f, max %.1f"
              % (len(begin) + dead, dead, statistics.median(begin), pct(begin, .95), max(begin),
                 statistics.median(done), pct(done, .95), max(done)))
    else:
        print("  scroll: no notch changed the strip")
    print("  peak memory MiB: program %.0f, its largest child %.0f" % (max(mem), max(kid)))


if __name__ == "__main__":
    main()
