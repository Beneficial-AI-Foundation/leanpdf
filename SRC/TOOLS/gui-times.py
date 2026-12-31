#!/usr/bin/env python3
"""The lean-gtk viewer measured by its own test program, on Linux, macOS and Windows (task 30.21; the numbers are in
SRC/DOC/viewer-baseline.md). Standard library only.

  python3 -I SRC/TOOLS/gui-times.py --pages  [OPTIONS] PROGRAM FILE.pdf...
  python3 -I SRC/TOOLS/gui-times.py --scroll [OPTIONS] PROGRAM FILE.pdf...
      [--size WxH] [--runs N] [--limit S] [--out DIR] [--json OUT] [--summary OUT]

PROGRAM is LeanPdfGtkSmoke (SRC/NATIVE/macos/gtk/build/test/), viewer-gtk-win-smoke.exe, or for --pages on Linux
viewer-gtk-test (with a DISPLAY). It runs the viewer unchanged, with its real host, monitor and worker, in a real window, and writes a
log (SRC/LEAN/TEST/GuiTests/WindowTimes.lean says what is in it):

  --pages   every page of every file with Go > Next page, as SRC/TOOLS/gui-corpus.sh on Linux and in the same words:
            "asked for to there" is from the request for the picture of a page to its answer in the program, "Next page" from
            the command to the complete view, "open" from the start of the measuring program to the first complete view.
            --size is 1600x1000 if not given.
  --scroll  1200 notches of the wheel, 17 ms apart, 15 down and 15 up, over the first pages. "Frame" is from the wake-up of
            the program to the return of the call that gave the picture to the system, "input to frame" from the notch.
            --size is 1920x1080 if not given.

The memory is read from outside every 50 ms: the peak that the system keeps for a process, of the program and of its largest child,
and the sum of the peaks. On macOS it is the physical footprint, as macos-corpus.sh gives it for LeanPdf.app; on Windows the peak
working set and on Linux the peak resident set, as viewer-timing.py gives them. The sizes of the window are those that the system
gave, which may be smaller.

Exit status: 1 if a run did not end by itself with 0, lost a page, had a refusal of the monitor or a turn over 5 s; else 0. The gates
of D30 (9) are printed with "yes" or "NO" and change nothing: a hosted machine is shared.
"""
import argparse
import ctypes as C
import importlib.util
import json
import os
import platform
import statistics
import subprocess
import sys
import tempfile
import time


def pct(xs, q=.95):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(q * len(xs)))]


def cell(xs, form="%.1f"):
    return " / ".join(form % v for v in (statistics.median(xs), pct(xs), max(xs))) if xs else "none"


class Mac:
    """Peaks and children by libproc, without a permission: they are processes of the same user."""

    def __init__(self):
        self.lib = C.CDLL("/usr/lib/libproc.dylib", use_errno=True)

    def children(self, pid):
        out = subprocess.run(["pgrep", "-P", str(pid)], capture_output=True, text=True).stdout.split()
        return [(int(p), "") for p in out]

    def peak(self, pid):
        # struct rusage_info_v4: 16 bytes of a UUID, then 64-bit numbers; the 29th is ri_lifetime_max_phys_footprint.
        buf = (C.c_uint64 * 64)()
        if self.lib.proc_pid_rusage(C.c_int(pid), C.c_int(4), C.byref(buf)) != 0:
            return 0.0
        return buf[2 + 28] / 1048576


def meter():
    if sys.platform == "darwin":
        return Mac()
    spec = importlib.util.spec_from_file_location(
        "timing", os.path.join(os.path.dirname(os.path.abspath(__file__)), "viewer-timing.py"))
    timing = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(timing)
    if sys.platform == "win32":
        return timing.Windows(1600, 1000)
    return object.__new__(timing.X11)  # only what reads /proc


def records(path):
    """The log: what gui-corpus.sh reads, and the frames."""
    r = {"pages": 0, "open_ms": None, "shown": {}, "render_ms": [], "wait_ms": [], "failed": None, "turn_ms": None,
         "long": None, "refused": None, "code": None, "window": None, "frames": []}
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            t = line.rstrip("\r\n").split("\t")
            if t[0] == "opened": r["pages"], r["open_ms"] = int(t[1]), float(t[2])
            elif t[0] == "failed": r["failed"] = " ".join(t[1:])
            elif t[0] == "page": r["shown"][t[1]] = t[2]; r["wait_ms"].append(float(t[3]))
            elif t[0] == "render": r["render_ms"].append(float(t[2]))
            elif t[0] == "turn": r["turn_ms"] = float(t[1])
            elif t[0] in ("long", "refused", "code"): r[t[0]] = int(t[1])
            elif t[0] == "window": r["window"] = [int(v) for v in t[1:4]]
            elif t[0] == "frame": r["frames"].append([int(v) for v in t[1:4]])
    return r


def one(a, read, file, n):
    name = os.path.splitext(os.path.basename(file))[0]
    log = os.path.join(a.out, "%s.%s-%d.log" % (name, a.mode, n))
    open(log, "w").close()
    args = ["--drive=" + log, file] if "viewer-gtk-test" in os.path.basename(a.program) else ["--" + a.mode, log, file]
    env = dict(os.environ, LEANPDF_VIEWER_GEOMETRY=a.size, LEANPDF_VIEWER_VIEW="continuous")
    end, peaks, over = time.monotonic() + a.limit, {}, False
    with open(log + ".txt", "wb") as said:
        p = subprocess.Popen([a.program] + args, env=env, stdin=subprocess.DEVNULL, stdout=said, stderr=subprocess.STDOUT)
        kids, k = [], 0
        while p.poll() is None:
            if k % 10 == 0:
                kids = [c for c, _ in read.children(p.pid)]
            k += 1
            for q in [p.pid] + kids:
                peaks[q] = max(peaks.get(q, 0.0), read.peak(q))
            if time.monotonic() > end:
                p.kill()
                over = True
            time.sleep(0.05)
    r = records(log)
    with open(log + ".txt", encoding="utf-8", errors="replace") as f:
        r["printed"] = f.read().strip()[:400]
    others = [v for q, v in peaks.items() if q != p.pid]
    r.update(file=os.path.basename(file), exit=p.returncode, app_mib=peaks.get(p.pid, 0.0), worker_mib=max(others, default=0.0),
             sum_mib=sum(peaks.values()))
    frames = r.pop("frames")
    moved = [f for f in frames if f[2]]
    r["frame_ms"] = [(s - w) / 1e6 for w, s, _ in moved]
    r["input_ms"] = [(s - i) / 1e6 for _, s, i in moved]
    r["frames"] = len(frames)
    r["seconds"] = (moved[-1][1] - moved[0][1]) / 1e9 if len(moved) > 1 else 0.0
    bad = []
    if over: bad.append("the time was over")
    elif p.returncode or r["code"]: bad.append("exit code %s" % p.returncode)
    if r["refused"] != 0: bad.append("refusals of the monitor: %s" % r["refused"])
    if r["long"] != 0: bad.append("turns over 5 s: %s" % r["long"])
    if a.mode == "pages":
        there = sum(s in ("ok", "partly") for s in r["shown"].values())
        if r["failed"] or not r["pages"]: bad.append("not opened: %s" % r["failed"])
        elif there != r["pages"]: bad.append("%d of %d pages shown" % (there, r["pages"]))
    elif not moved: bad.append("no frame")
    r["bad"] = bad
    return r


def row(a, name, rs):
    every = lambda k: [t for r in rs for t in r[k]]
    size = next(("%d × %d, %d %%" % tuple(r["window"]) for r in rs if r["window"]), "not told")
    mem = "%.0f, %.0f, %.0f" % tuple(max(r[k] for r in rs) for k in ("app_mib", "worker_mib", "sum_mib"))
    turn = "%.0f" % max(r["turn_ms"] or 0 for r in rs)
    if a.mode == "pages":
        return "| %s | %s | %d | %s | %s | %s | %s | %s |" % (
            name, size, sum(r["pages"] for r in rs), cell([r["open_ms"] for r in rs if r["open_ms"] is not None], "%.0f"),
            cell(every("render_ms"), "%.0f"), cell(every("wait_ms"), "%.0f"), turn, mem)
    t = sum(r["seconds"] for r in rs)
    return "| %s | %s | %d | %.0f | %s | %s | %s | %s |" % (
        name, size, len(every("frame_ms")), len(every("frame_ms")) / t if t else 0, cell(every("frame_ms")), cell(every("input_ms")), turn, mem)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    how = ap.add_mutually_exclusive_group(required=True)
    how.add_argument("--pages", dest="mode", action="store_const", const="pages")
    how.add_argument("--scroll", dest="mode", action="store_const", const="scroll")
    ap.add_argument("--size")
    ap.add_argument("--runs", type=int, default=1)
    ap.add_argument("--limit", type=float, default=300)
    ap.add_argument("--out")
    ap.add_argument("--json")
    ap.add_argument("--summary")
    ap.add_argument("program")
    ap.add_argument("files", nargs="+", metavar="file")
    a = ap.parse_args()
    a.size = a.size or ("1600x1000" if a.mode == "pages" else "1920x1080")
    a.out = a.out or tempfile.mkdtemp(prefix="gui-times-")
    os.makedirs(a.out, exist_ok=True)
    a.program = os.path.abspath(a.program)
    read, runs = meter(), []
    for file in a.files:
        for n in range(1, a.runs + 1):
            if not os.path.isfile(file):
                sys.exit("gui-times: no file %s" % file)
            r = one(a, read, os.path.abspath(file), n)
            runs.append(r)
            print("gui-times: %s, run %d: %s" % (r["file"], n, "; ".join(r["bad"]) or "ok"), flush=True)
            if r["bad"] and r["printed"]:
                print("  it printed: " + r["printed"].replace("\n", "\n  "), flush=True)
            if a.json:
                with open(a.json, "w", encoding="utf-8") as f:
                    json.dump({"program": os.path.basename(a.program), "mode": a.mode, "size_asked": a.size,
                               "platform": platform.platform(), "machine": platform.machine(), "cpus": os.cpu_count(),
                               "files": runs}, f, indent=1)
    good = [r for r in runs if not r["bad"]]
    head = ("| File | Window, scale | Pages | Open | Asked for to there | Next page | Longest turn | Memory: program, worker, sum |"
            if a.mode == "pages" else
            "| File | Window, scale | Frames with input | a second | Frame | Input to frame | Longest turn | Memory: program, worker, sum |")
    lines = ["", "### `%s --%s`: %d of %d runs good" % (os.path.basename(a.program), a.mode, len(good), len(runs)), "",
             "Times in ms, median / p95 / longest; memory in MiB.", "", head, "|" + "---|" * 8]
    for name in dict.fromkeys(r["file"] for r in runs):
        mine = [r for r in runs if r["file"] == name]
        lines.append(row(a, name, mine))
        lines += ["| %s | **%s** |%s" % (name, "; ".join(r["bad"]).replace("|", "/"), " |" * 6) for r in mine if r["bad"]]
    if len({r["file"] for r in runs}) > 1:
        lines.append(row(a, "**all**", runs))
    peak = max(max(r["app_mib"], r["worker_mib"]) for r in runs)
    if a.mode == "pages":
        ts = [t for r in runs for t in r["render_ms"]]
        gates = [("p95 asked for to there at most 500 ms", pct(ts) if ts else None, 500.0)]
    else:
        ts = [t for r in runs for t in r["frame_ms"]]
        scale = max((r["window"][2] for r in runs if r["window"]), default=100)
        gates = [("p95 of a frame at most %s ms" % ("16.7" if scale < 200 else "33"), pct(ts) if ts else None, 16.7 if scale < 200 else 33.0)]
    gates.append(("largest peak at most 1024 MiB", peak if ts else None, 1024.0))
    lines += [""] + ["* %s: %s" % (what, "not measured" if v is None else "%.1f, %s" % (v, "yes" if v <= most else "NO"))
                     for what, v, most in gates]
    text = "\n".join(lines) + "\n"
    print(text)
    if a.summary:
        with open(a.summary, "a", encoding="utf-8") as f:
            f.write(text)
    return 0 if len(good) == len(runs) else 1


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")  # a Windows console has another one
    sys.exit(main())
