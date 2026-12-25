#!/usr/bin/env python3
"""Time budgets of the adversarial files in the inspector (task 29.30; M29 (1)). Stdlib only:

  python3 -I SRC/TOOLS/inspect-budgets.py              check every file in every view
  python3 -I SRC/TOOLS/inspect-budgets.py --self-test  show that the check can fail
  python3 -I SRC/TOOLS/inspect-budgets.py --record     measure again and rewrite the budgets

Every PDF below SRC/TEST/adversarial (with `bombs/`, `encrypted/` and `save/`) goes through every
view that `inspect --list-views` names, as `inspect --view VIEW FILE` with the output thrown away.
A run passes when it ends by itself with exit code 0 or 1 (1: the file, a page tree or a page was
refused or stopped, as many of these files should be) within its budget.

**Budgets** are in SRC/TOOLS/inspect-budgets.txt, one cell `measured/budget` in seconds for each
file and view. The rule is that of `Tests/Adversarial.lean`: budget = max(2 s, 4 x the minimum of
three runs, rounded up to a second); the 2 s are the floor for start-up noise. They are multiplied
by LEANPDF_TIME_SCALE (a whole number, 1 unless set). A file or a view without a budget is a
failure, and so is a budget whose file or view does not exist. `note FILE VIEW: TEXT` lines give the
reason of a budget that needs one; --record keeps them and all lines that start with `#`.

**Clock**: the processor time of the process (`wait4`), so that waiting for a processor is not
counted. A run that also uses up its wall-clock limit, twice its budget and 10 s, is stopped.

**Order**: --jobs runs side by side (default: one per processor), the slowest first. A run over its
budget or stopped at its limit is repeated alone, after all others, and only that repetition counts.
A signal or another exit code counts at once.

**Not seen**: whether the output is right (Tests/, SRC/TOOLS/corpus/outputs.py), the --json forms,
views with a page or folder chosen through the environment (LEANPDF_* variables are dropped, so
`svg` draws page 1), memory (only printed), and a slowdown that stays within the budget.
The fonts matter: `raster` uses the substitute fonts it finds on the machine.

Exit status: 0 all within budget, 1 a failure, 2 usage or setup error (also on Windows, which has no
`wait4`).
"""
import argparse, concurrent.futures, math, os, re, shutil, signal, subprocess, sys, tempfile, time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FILES = os.path.join(ROOT, "SRC", "TEST", "adversarial")
TABLE = os.path.join(ROOT, "SRC", "TOOLS", "inspect-budgets.txt")
INSPECT = os.path.join(ROOT, ".lake", "build", "bin", "inspect")
FLOOR, FACTOR, SLACK = 2, 4, 10  # seconds, times the measured time, seconds of wall clock
CELL = re.compile(r"(\d+\.\d\d)/(\d+)\Z")


class Setup(Exception):
    """The check cannot run, or the table cannot be read."""


def time_scale():
    s = os.environ.get("LEANPDF_TIME_SCALE", "1")
    if not re.fullmatch(r"[1-9][0-9]*", s):
        raise Setup(f"LEANPDF_TIME_SCALE must be a whole number above 0, not {s!r}")
    return int(s)


def read_table(path):
    """(comments, notes {(file, view): text}, budgets {(file, view): (measured, budget)})."""
    comments, notes, cells, views = [], {}, {}, None
    try:
        with open(path, encoding="utf-8") as f:
            lines = f.read().splitlines()
    except FileNotFoundError:
        raise Setup(f"no table {path}")
    for i, line in enumerate(lines, 1):
        words = line.split()
        if line.startswith("#"):
            comments.append(line)
        elif not words:
            continue
        elif words[0] == "note":
            m = re.fullmatch(r"note (\S+) (\S+): (.+)", line)
            if not m or (m[1], m[2]) in notes:
                raise Setup(f"{path}:{i}: expected `note FILE VIEW: TEXT`, one for a budget")
            notes[m[1], m[2]] = m[3]
        elif views is None:
            views = words[1:]
            if words[0] != "file" or len(set(views)) != len(views):
                raise Setup(f"{path}:{i}: expected `file VIEW ...`, each view once")
        else:
            if len(words) != len(views) + 1:
                raise Setup(f"{path}:{i}: {len(words) - 1} cells for {len(views)} views")
            for v, w in zip(views, words[1:]):
                m = CELL.match(w)
                if not m or (words[0], v) in cells:
                    raise Setup(f"{path}:{i}: {words[0]} {v}: not one cell `measured/budget`: {w!r}")
                cells[words[0], v] = (float(m[1]), int(m[2]))
    return comments, notes, cells


def pdfs(root):
    found = []
    for d, _, names in os.walk(root):
        found += [os.path.relpath(os.path.join(d, n), root).replace(os.sep, "/")
                  for n in names if n.lower().endswith(".pdf")]
    if not found:
        raise Setup(f"no PDF below {root}")
    return sorted(found)


def child_env():
    return {k: v for k, v in os.environ.items() if not k.startswith("LEANPDF_")}


def list_views(inspect):
    try:
        out = subprocess.run([inspect, "--list-views"], env=child_env(), capture_output=True,
                             text=True, timeout=60)
    except OSError as e:
        raise Setup(f"cannot run {inspect}: {e.strerror} (run `lake build`)")
    views = [l.split()[0] for l in out.stdout.splitlines() if l.strip()]
    if out.returncode != 0 or not views:
        raise Setup(f"{inspect} --list-views: exit {out.returncode}, {len(views)} views")
    return views


class Run:
    """One run: exit code (negative: the signal), whether we stopped it, processor time, memory."""

    def __init__(self, inspect, root, job, limit):
        with tempfile.TemporaryFile() as err:
            p = subprocess.Popen([inspect, "--view", job[1], os.path.join(root, *job[0].split("/"))],
                                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=err,
                                 env=child_env())
            end, self.stopped, pause = time.monotonic() + limit, False, 0.001
            while True:
                pid, status, use = os.wait4(p.pid, os.WNOHANG)
                if pid:
                    break
                if time.monotonic() > end and not self.stopped:
                    self.stopped = True
                    os.kill(p.pid, signal.SIGKILL)
                time.sleep(pause)
                pause = min(pause * 1.5, 0.02)
            p.returncode = self.code = os.waitstatus_to_exitcode(status)
            self.cpu = use.ru_utime + use.ru_stime
            self.mb = use.ru_maxrss / (2 ** 20 if sys.platform == "darwin" else 2 ** 10)
            err.seek(0)
            self.err = err.read()[-200:].decode("utf-8", "replace").strip()

    def broken(self):
        """What is wrong with the way it ended, if anything."""
        if self.stopped or self.code in (0, 1):
            return None
        how = f"signal {-self.code}" if self.code < 0 else f"exit {self.code}"
        return f"ended with {how}, not with exit 0 or 1 ({self.err})"


def side_by_side(jobs, todo, run):
    with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
        return dict(zip(todo, pool.map(run, todo)))


def check(inspect, root, table, jobs, scale, slack=SLACK, say=print):
    """Runs everything; the list of failures."""
    _, notes, cells = read_table(table)
    views, files = list_views(inspect), pdfs(root)
    want = {(f, v) for f in files for v in views}
    bad = []
    for name, have, need in (("file", {f for f, _ in cells}, set(files)),
                             ("view", {v for _, v in cells}, set(views))):
        bad += [f"{x}: this {name} has no budget (--record adds it)" for x in sorted(need - have)]
        bad += [f"{x}: a budget for a {name} that does not exist" for x in sorted(have - need)]
    bad += [f"{f} {v}: a note without a budget" for f, v in sorted(set(notes) - set(cells))]
    todo = sorted(want & set(cells), key=lambda j: (-cells[j][0], j))
    budget = {j: cells[j][1] * scale for j in todo}

    def run(j):
        return Run(inspect, root, j, 2 * budget[j] + slack)

    t0 = time.monotonic()
    done = side_by_side(jobs, todo, run)
    again = [j for j in todo if not done[j].broken() and (done[j].stopped or done[j].cpu > budget[j])]
    for j in again:
        r = run(j)
        say(f"  {j[0]} {j[1]}: {done[j].cpu:.2f} s side by side, {r.cpu:.2f} s alone, "
            f"budget {budget[j]} s")
        done[j] = r
    for j in todo:
        r = done[j]
        if r.broken():
            bad.append(f"{j[0]} {j[1]}: {r.broken()}")
        elif r.stopped:
            bad.append(f"{j[0]} {j[1]}: stopped at its limit of {2 * budget[j] + slack} s alone "
                       f"({r.cpu:.2f} s of processor time, budget {budget[j]} s)")
        elif r.cpu > budget[j]:
            bad.append(f"{j[0]} {j[1]}: over its budget alone: {r.cpu:.2f} s of {budget[j]} s")
    say(f"inspect-budgets: {len(files)} files, {len(views)} views, {len(cells)} budgets, "
        f"{len(todo)} runs, {len(again)} repeated alone; {time.monotonic() - t0:.0f} s, "
        f"{jobs} side by side, processor time {sum(r.cpu for r in done.values()):.0f} s, "
        f"time scale {scale}")
    if todo and all(budget.values()):
        for j in sorted(todo, key=lambda j: -done[j].cpu / budget[j])[:3]:
            say(f"  nearest: {j[0]} {j[1]}: {done[j].cpu:.2f} s of {budget[j]} s "
                f"({100 * done[j].cpu / budget[j]:.0f} %)")
        j = max(todo, key=lambda j: done[j].mb)
        say(f"  largest memory: {j[0]} {j[1]}: {done[j].mb:.0f} MB")
    return bad


def record(inspect, root, table, jobs):
    """Measures everything three times side by side, then three times alone what could come over the
    floor, and writes the table."""
    comments, notes, _ = read_table(table) if os.path.exists(table) else ([], {}, {})
    views, files = list_views(inspect), pdfs(root)
    todo = [(f, v) for f in files for v in views]
    best = {}

    def measure(j):
        r = Run(inspect, root, j, 900)
        if r.broken() or r.stopped:
            raise Setup(f"{j[0]} {j[1]}: " + (r.broken() or "stopped after 900 s"))
        return r.cpu

    for _ in range(3):
        for j, t in side_by_side(jobs, todo, measure).items():
            best[j] = min(t, best.get(j, t))
    alone = [j for j in todo if best[j] * FACTOR > FLOOR / 2]
    for j in alone:
        best[j] = min(measure(j) for _ in range(3))
    width = max(map(len, files)) + 2
    rows = [["file"] + views]
    for f in files:
        rows.append([f] + ["%.2f/%d" % (best[f, v], max(FLOOR, math.ceil(FACTOR * best[f, v])))
                           for v in views])
    with open(table, "w", encoding="utf-8") as o:
        o.write("".join(l + "\n" for l in comments))
        o.write("".join(f"note {f} {v}: {t}\n" for (f, v), t in notes.items()) + "\n")
        for r in rows:
            o.write((r[0].ljust(width) + "".join(c.ljust(11) for c in r[1:])).rstrip() + "\n")
    print(f"inspect-budgets: recorded {len(todo)} budgets, {len(alone)} measured alone")


# A stand-in for the inspector: its one view does what the name of the file says.
FAKE = """#!/bin/sh
[ "$1" = --list-views ] && { echo "summary  the only view"; exit 0; }
case "$3" in
  *crash.pdf) kill -SEGV $$ ;;
  *usage.pdf) exit 2 ;;
  *hang.pdf) exec sleep 60 ;;
  *once.pdf) [ -e "$3.seen" ] && exit 0; : > "$3.seen"; exec sleep 60 ;;
  *refused.pdf) exit 1 ;;
esac
"""


def self_test(inspect, jobs):
    """Each fault must be reported, and nothing else; a sound table must pass."""
    small, slow = "minimal-valid.pdf", "xobject-fanout.pdf"
    views, failed = list_views(inspect), 0
    with tempfile.TemporaryDirectory() as tmp:
        real, fake, table = (os.path.join(tmp, x) for x in ("real", "fake", "table"))
        os.mkdir(real)
        os.mkdir(fake)
        for f in (small, slow):
            shutil.copyfile(os.path.join(FILES, f), os.path.join(real, f))
        stand_in = os.path.join(tmp, "stand-in")
        with open(stand_in, "w") as o:
            o.write(FAKE)
        os.chmod(stand_in, 0o755)

        def case(name, expect, binary, root, columns, rows, special=None, extra="", again=0, slack=1):
            nonlocal failed
            with open(table, "w") as o:
                o.write(extra + "file " + " ".join(columns) + "\n")
                for f in rows:
                    o.write(f + "".join(" " + (special or {}).get((f, v), "0.01/60")
                                        for v in columns) + "\n")
            said = []
            try:
                bad = check(binary, root, table, jobs, 1, slack=slack, say=said.append)
            except Setup as e:
                bad = [str(e)]
            ok = (len(bad) == len(expect) and all(e in b for e, b in zip(expect, bad))
                  and sum("s alone, budget" in s for s in said) == again)
            failed += not ok
            print(f"  {'ok  ' if ok else 'FAIL'} {name}: {'; '.join(bad) or 'passes'}")

        both = [small, slow]
        case("a sound table", [], inspect, real, views, both)
        case("a budget that is too small", [slow + " text: over its budget alone"], inspect, real,
             views, both, {(slow, "text"): "0.00/0"}, again=1,
             slack=30)  # a slow machine must reach the comparison, not the wall-clock limit
        case("a file without a budget", [slow + ": this file has no budget"], inspect, real, views,
             [small])
        case("a budget without its file", ["gone.pdf: a budget for a file"], inspect, real, views,
             both + ["gone.pdf"])
        case("a view without a budget", ["raster: this view has no budget"], inspect, real,
             [v for v in views if v != "raster"], both)
        case("a budget without its view", ["gone: a budget for a view"], inspect, real,
             views + ["gone"], both)
        case("a row with too many cells", ["cells for"], inspect, real, views, ["x.pdf 0.01/60"])
        case("a file twice", ["not one cell"], inspect, real, views, both + [small])
        case("a note without a budget", ["a note without a budget"], inspect, real, views, both,
             extra="note gone.pdf text: why\n")
        for name, expect, cell, again in (("crash", ["ended with signal 11"], "0.01/2", 0),
                                          ("usage", ["ended with exit 2"], "0.01/2", 0),
                                          ("hang", ["stopped at its limit"], "0.01/1", 1),
                                          ("refused", [], "0.01/2", 0), ("once", [], "0.01/1", 1)):
            root = os.path.join(fake, name)
            os.mkdir(root)
            open(os.path.join(root, name + ".pdf"), "w").close()
            case(f"a run of the kind `{name}`", expect, stand_in, root, ["summary"], [name + ".pdf"],
                 {(name + ".pdf", "summary"): cell}, again=again)
    print(f"inspect-budgets: self-test {'FAILED' if failed else 'passed'}")
    return failed


def main():
    a = argparse.ArgumentParser(description="Time budgets of the adversarial files in the inspector.")
    a.add_argument("--inspector", default=INSPECT, metavar="BIN")
    a.add_argument("--jobs", type=int, default=os.cpu_count() or 1, metavar="N")
    a.add_argument("--self-test", action="store_true")
    a.add_argument("--record", action="store_true")
    o = a.parse_args()
    try:
        if not hasattr(os, "wait4"):
            raise Setup("this system has no wait4 (Windows)")
        if o.jobs < 1:
            raise Setup("--jobs must be at least 1")
        if o.self_test:
            return 1 if self_test(o.inspector, o.jobs) else 0
        if o.record:
            record(o.inspector, FILES, TABLE, o.jobs)
            return 0
        bad = check(o.inspector, FILES, TABLE, o.jobs, time_scale())
    except Setup as e:
        print(f"inspect-budgets: {e}", file=sys.stderr)
        return 2
    for b in bad:
        print(f"FAIL {b}")
    print(f"inspect-budgets: {'FAIL, ' + str(len(bad)) + ' failures' if bad else 'PASS'}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
