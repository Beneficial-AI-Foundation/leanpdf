#!/usr/bin/env python3
"""Two viewers side by side, from the JSON files of several rounds (task 30.21). Standard library only.

  python3 -I SRC/TOOLS/timing-table.py [--name FILE-PREFIX=NAME]... JSON...

Reads what viewer-timing.py, gui-times.py --pages and macos-corpus.sh write with --json. Each file is a round of one program; the
rounds of a program are put together. A cell has the median, the 95th percentile and the longest of all values, and in
brackets the lowest and the highest median of a round, if there are several: a difference between the programs that is
smaller than that says nothing. Memory is the largest of all runs, MiB, of the program, its largest child, and the sum of the peaks.
--name gives the program of the files whose name begins so, for macos-corpus.sh, which writes none.
Files that were not measured in every round of every program are left out, and named.
"""
import json
import os
import statistics
import sys


def pct(xs, q=.95):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(q * len(xs)))]


def read(path, names):
    """Program, and for each file its values."""
    with open(path, encoding="utf-8") as f:
        d = json.load(f)
    base, out = os.path.basename(path), {}
    program = d.get("program") or next((n for p, n in names if base.startswith(p)), base)
    for r in d["files"]:
        if r.get("error") or r.get("bad") or r.get("opened") is False:
            continue
        if "first_page_ms" in r:
            v = {"start to the finished first screen": r["first_page_ms"]}
            for k, what in (("pages", "Page Down"), ("zoom", "zoom step"), ("scroll", "wheel notch")):
                for i, end in enumerate(("first", "last")):
                    v["%s to the %s change" % (what, end)] = [t[i] for t in r.get(k, {}).get("ms", [])]
            m = [r["peak_mib"], r["child_peak_mib"], r.get("sum_peak_mib") or [0]]
        elif "ttd_ms" in r:
            v = {"page asked for to there": r["ttd_ms"], "Next page to complete view": r["wait_ms"], "open (not comparable)": [r["open_ms"]]}
            v = {k: [t for t in ts if t >= 0] for k, ts in v.items()}
            a, w = r.get("peak_app_bytes", 0) / 1048576, r.get("peak_worker_bytes", 0) / 1048576
            m = [[a], [w], [a + w]]
        else:
            v = {"page asked for to there": r["render_ms"], "Next page to complete view": r["wait_ms"], "open (not comparable)": [r["open_ms"]]}
            m = [[r["app_mib"]], [r["worker_mib"]], [r["sum_mib"]]]
        name = r["file"][:-4] if r["file"].lower().endswith(".pdf") else r["file"]  # LeanPdf.app leaves .pdf out, and names hold dots
        if name in out:
            old, om = out[name]
            v, m = {k: old[k] + v[k] for k in v}, [a + b for a, b in zip(om, m)]
        out[name] = v, m
    return program, out


def main():
    names, paths, args = [], [], sys.argv[1:]
    while args:
        a = args.pop(0)
        if a == "--name" and args and "=" in args[0]:
            names.append(tuple(args.pop(0).split("=", 1)))
        elif a.startswith("-"):
            sys.exit(__doc__)
        else:
            paths.append(a)
    if not paths:
        sys.exit(__doc__)
    rounds = {}
    for p in paths:
        program, files = read(p, names)
        rounds.setdefault(program, []).append(files)
    every = [set(r) for rs in rounds.values() for r in rs]
    both = sorted(set.intersection(*every))
    left = sorted(set.union(*every) - set(both))
    programs = list(rounds)
    print("%d files in every round%s; rounds: %s\n" % (len(both), "" if not left else " (left out: %s)" % ", ".join(left),
                                                      ", ".join("%s %d" % (p, len(rounds[p])) for p in programs)))
    print("| ms: median / p95 / longest (medians of the rounds) | " + " | ".join("`%s`" % p for p in programs) + " |")
    print("|" + "---|" * (len(programs) + 1))
    if not both:
        return 1
    parts = [(f, [f]) for f in both] if len(both) <= 3 else [("all files", both)]
    for title, files in parts:
        kinds = list(dict.fromkeys(k for p in programs for k in rounds[p][0][files[0]][0]))
        for kind in kinds:
            cells = []
            for p in programs:
                each = [[t for f in files for t in r[f][0].get(kind, [])] for r in rounds[p]]
                each = [e for e in each if e]
                xs = [t for e in each for t in e]
                if not xs:
                    cells.append("")
                    continue
                meds = [statistics.median(e) for e in each]
                cells.append("%.1f / %.1f / %.0f%s" % (statistics.median(xs), pct(xs), max(xs),
                                                      " (%.1f to %.1f)" % (min(meds), max(meds)) if len(meds) > 1 else ""))
            if any(cells):
                print("| %s: %s | %s |" % (title, kind, " | ".join(cells)))
        mem = [", ".join("%.0f" % max(x for r in rounds[p] for f in files for x in r[f][1][i]) for i in range(3)) for p in programs]
        print("| %s: memory, program, worker, sum | %s |" % (title, " | ".join(mem)))
    return 0


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
