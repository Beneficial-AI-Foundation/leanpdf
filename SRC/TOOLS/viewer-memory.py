#!/usr/bin/env python3
"""The memory of a viewer in two sessions seen from outside, the same for `viewer` and `viewer-gtk` (task 30.21; the numbers
are in SRC/DOC/viewer-baseline.md). Linux with Xvfb and xdotool; standard library only.

  python3 -I SRC/TOOLS/viewer-memory.py --interleave [--json OUT] [--picture DIR] PROGRAM [ARG...] FILE.pdf
  python3 -I SRC/TOOLS/viewer-memory.py --scroll MINUTES [--json OUT] [--picture DIR] PROGRAM [ARG...] FILE.pdf

--interleave is the scenario of SRC/TOOLS/interleave.sh with the keys and the pointer of a user, 1280 x 1024: the thumbnails are
opened; 8 rounds of 4 steps of zoom in, a search for a frequent word and for one that is nowhere, the wheel over the thumbnails, two
pages forward and 4 steps of zoom out, 250 ms after each, so that they overlap; then 600 % and 800 %, each scrolled through
with 12 steps of 400 ms. interleave.sh also looks inside the Tk viewer (pools, reservations, tiles); that cannot be seen from outside.
The ceilings of App/Budget.lean are checked: 1024 MiB for the viewer, 512 for its worker.

--scroll turns the wheel for so many minutes, a notch every 17 ms, 1150 down and 1150 up, 1920 x 1080, and then waits ten
seconds. The memory of every ten seconds is written down: whether it grows is the question.

Memory: the resident set (VmRSS) and its peak (VmHWM) of the program and of its children, every 0.2 s; "together" is the largest
sum at one moment. At the end the window is closed with Ctrl+Q, and the program must end with 0. Exit status 1 if not, or
if a ceiling is passed.
"""
import argparse
import json
import os
import subprocess
import sys
import threading
import time


def status(pid, *keys):
    out = dict.fromkeys(keys, 0)
    try:
        with open("/proc/%d/status" % pid) as f:
            for line in f:
                k = line.split(":")[0]
                if k in out:
                    out[k] = int(line.split()[1]) / 1024
    except OSError:
        pass
    return [out[k] for k in keys]


def children(pid):
    try:
        with open("/proc/%d/task/%d/children" % (pid, pid)) as f:
            first = f.read().split()
        for t in os.listdir("/proc/%d/task" % pid):
            with open("/proc/%d/task/%s/children" % (pid, t)) as f:
                first += f.read().split()
        return sorted({int(c) for c in first})
    except OSError:
        return []


class Watch(threading.Thread):
    def __init__(self, pid):
        super().__init__(daemon=True)
        self.pid, self.begin, self.samples, self.peaks, self.together = pid, time.monotonic(), [], {}, 0

    def run(self):
        while os.path.exists("/proc/%d" % self.pid):
            now, sums = [], 0
            for p in [self.pid] + children(self.pid):
                rss, peak = status(p, "VmRSS", "VmHWM")
                self.peaks[p] = max(self.peaks.get(p, 0), peak)
                sums += rss
                now.append(rss)
            self.together = max(self.together, sums)
            self.samples.append([round(time.monotonic() - self.begin, 1), now[0], max(now[1:], default=0)])
            time.sleep(0.2)


def x(*args):
    subprocess.run(["xdotool", *map(str, args)], check=True, stdout=subprocess.DEVNULL)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--interleave", action="store_true")
    ap.add_argument("--scroll", type=float)
    ap.add_argument("--json")
    ap.add_argument("--picture")
    ap.add_argument("command", nargs=argparse.REMAINDER)
    a = ap.parse_args()
    if a.interleave == (a.scroll is not None) or len(a.command) < 2:
        ap.error("--interleave or --scroll MINUTES, a program and a file")
    w, h = (1280, 1024) if a.interleave else (1920, 1080)
    name = os.path.basename(a.command[0])
    r, fd = os.pipe()
    server = subprocess.Popen(["Xvfb", "-displayfd", str(fd), "-screen", "0", "%dx%dx24" % (w, h), "-nolisten", "tcp"],
                              pass_fds=[fd], stderr=subprocess.DEVNULL)
    os.close(fd)
    with os.fdopen(r) as f:
        os.environ["DISPLAY"] = ":" + f.readline().strip()
    env = dict(os.environ, LEANPDF_VIEWER_GEOMETRY="%dx%d" % (w, h), LEANPDF_VIEWER_VIEW="continuous")

    def picture(what):
        if a.picture:
            os.makedirs(a.picture, exist_ok=True)
            subprocess.run(["xwd", "-root", "-silent", "-out", os.path.join(a.picture, "%s-%s.xwd" % (name, what))])

    bad, code = [], None
    p = subprocess.Popen(a.command, env=env, stdin=subprocess.DEVNULL)
    try:
        watch = Watch(p.pid)
        watch.start()
        time.sleep(2)
        if a.interleave:
            # The button of the thumbnails is the first below the tool bar, in both viewers.
            x("mousemove", 22, 88 if name.startswith("viewer-gtk") else 94, "click", 1)
            time.sleep(1)
            picture("thumbnails")
            page, side = (800, 600), (120, 600)
            x("mousemove", *page)
            for n in range(8):
                for _ in range(4):
                    x("key", "ctrl+plus"); time.sleep(.25)
                for word in ("the", "zqxjkvw"):
                    x("key", "ctrl+f"); x("key", "ctrl+a"); x("type", "--delay", 5, word); x("key", "Return"); time.sleep(.25)
                if n == 0:
                    picture("search")
                x("key", "Escape")
                x("mousemove", *side, "click", "--repeat", 5, "--delay", 10, 5, "mousemove", *page); time.sleep(.25)
                for _ in range(2):
                    x("key", "Next"); time.sleep(.25)
                for _ in range(4):
                    x("key", "ctrl+minus"); time.sleep(.25)
            x("key", "Home"); time.sleep(1)
            for what in ("600", "800"):
                if what == "600":
                    # To the top of the steps, and one back: 600 %.
                    for _ in range(14): x("key", "ctrl+plus")
                    x("key", "ctrl+minus")
                else:
                    x("key", "ctrl+plus")
                time.sleep(.6)
                for _ in range(12):
                    x("key", "Next"); time.sleep(.4)
                time.sleep(1)
                picture(what)
                for _ in range(12): x("key", "Prior")
            time.sleep(2)
        else:
            x("mousemove", 1200, 540)
            end, down = time.monotonic() + 60 * a.scroll, True
            while time.monotonic() < end:
                x("click", "--repeat", 1150, "--delay", 17, 5 if down else 4)
                down = not down
            time.sleep(10)
        picture("end")
        x("key", "ctrl+q")
        try:
            code = p.wait(20)
        except subprocess.TimeoutExpired:
            bad.append("still there 20 s after Ctrl+Q")
    finally:
        if p.poll() is None:
            p.kill()
        p.wait()
        watch.join(5)
        server.terminate()
        server.wait(20)
    if code: bad.append("exit code %d" % code)
    mine = watch.peaks[p.pid]
    worker = max((v for q, v in watch.peaks.items() if q != p.pid), default=0)
    if mine > 1024: bad.append("the viewer is over 1024 MiB")
    if worker > 512: bad.append("a worker is over 512 MiB")
    print("%s: peak MiB: viewer %.0f, worker %.0f, together at one moment %.0f; %d worker processes"
          % (name, mine, worker, watch.together, len(watch.peaks) - 1))
    if not a.interleave:
        s = watch.samples
        every = [s[min(range(len(s)), key=lambda i: abs(s[i][0] - t))] for t in range(10, int(s[-1][0]) + 1, 10)]
        for i in range(0, len(every), 6):
            print("  minute %2d: viewer %s; worker %s" % (i // 6 + 1, " ".join("%.0f" % e[1] for e in every[i:i + 6]),
                                                        " ".join("%.0f" % e[2] for e in every[i:i + 6])))
    print("viewer-memory: " + ("; ".join(bad) or "ok"), flush=True)
    if a.json:
        with open(a.json, "w", encoding="utf-8") as f:
            json.dump({"program": name, "command": a.command[1:], "viewer_mib": mine, "worker_mib": worker, "together_mib": watch.together,
                       "bad": bad, "samples": watch.samples}, f)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
