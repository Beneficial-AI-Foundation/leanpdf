#!/usr/bin/env python3
"""Counted render work per page and per tile over the corpus (tasks 13.4a, 29.5). Stdlib only;
run as `python3 -I SRC/TOOLS/corpus/render-work.py`. Results: SRC/DOC/render-work-calibration.md.

Compiles SRC/LEAN/TOOLS/corpus/RenderWork.lean (it needs a finished `lake build`, whose object
files it links) into a scratch directory, runs the binary once per PDF and prints the maximum,
p99, p95 and median of the counted steps, the steps per pixel, the heaviest pages or tiles, and
how many of them would pass the allowance of `Limits`; then the same for the image work of the
pages (`Limits.maxImageWork`, task 29.21). Steps and units are deterministic; times are only
printed for --hostile, and depend on the load.

  --corpus DIR      directory of PDFs (default <repo>/SRC/TEST/corpus/files; a worktree passes
                    the main checkout's)
  --dpi D           default 72 (288 is 400 %, 576 is 800 %)
  --tiles SIDE      cut every page into the viewers' grid of SIDE-pixel tiles (512) and measure
                    each tile
  --tile C,R        with --tiles: only the tile in column C, row R
  --page K          only page K of every file
  --top N           heaviest pages or tiles to list (default 5)
  --jobs J          files in parallel (default 2)
  --file-timeout S  per-file timeout (default 3600)
  --files GLOB      only files matching GLOB (fnmatch; repeatable)
  --check           page mode: also compare the image with `renderDocPage`'s
  --build-dir DIR   where the binary goes (default a fresh temp directory)
  --json OUT        write the rows to OUT
  --hostile DIR     instead of the corpus: write the hostile inputs into DIR (outside the repo)
                    and run them under the shipped allowance, with times, as a page or (--tiles)
                    as tiles
Skips cleanly (exit 0) when the build outputs or the corpus are missing. Exit 1 when a corpus page
or tile is over the allowance, or a file fails to run.
"""
import argparse, concurrent.futures, fnmatch, json, math, os, re, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
SRC = os.path.join(ROOT, "SRC", "LEAN", "TOOLS", "corpus", "RenderWork.lean")
LIMITS = os.path.join(ROOT, "SRC", "LEAN", "CODE", "LeanPdf", "Core", "Limits.lean")
FONT = os.path.join(ROOT, "SRC", "TEST", "fonts", "tiny.ttf")


def run(cmd):
    return subprocess.run(cmd, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)


def build(bdir):
    """Compile RenderWork.lean to C, archive the already built library objects, link. Returns the
    binary path or None."""
    objs = []
    lake = os.path.join(ROOT, ".lake")
    pkgs = os.path.join(lake, "packages")
    bases = [(os.path.join(lake, "build", "ir"), "LeanPdf")]
    for p in sorted(os.listdir(pkgs)) if os.path.isdir(pkgs) else []:
        bases.append((os.path.join(pkgs, p, ".lake", "build", "ir"), ""))
    for base, sub in bases:
        for d, _, fs in os.walk(os.path.join(base, sub)):
            objs += [os.path.join(d, f) for f in fs if f.endswith(".c.o.export")]
    if not objs:
        print("render-work: no object files under .lake/build/ir (run `lake build`); skipping")
        return None
    c = os.path.join(bdir, "RenderWork.c")
    r = run(["lake", "env", "lean", "-c", c, SRC])
    if r.returncode:
        raise SystemExit("render-work: RenderWork.lean does not compile\n" + r.stdout)
    lib = os.path.join(bdir, "libobjs.a")
    if os.path.exists(lib):
        os.unlink(lib)
    r = run(["ar", "rcs", lib] + sorted(objs))
    if r.returncode:
        raise SystemExit("render-work: ar failed\n" + r.stdout)
    exe = os.path.join(bdir, "render-work")
    r = run(["lake", "env", "leanc", "-O3", "-o", exe, c, lib])
    if r.returncode:
        raise SystemExit("render-work: link failed\n" + r.stdout)
    return exe


def limits():
    """The defaults of `Limits` the allowance is made of, read from the source."""
    text = open(LIMITS, encoding="utf-8").read()
    out = {}
    for name in ("renderStepFactor", "renderStepFloor", "maxImageWork"):
        m = re.search(r"^  %s : Nat := (\d+)(?: <<< (\d+))?$" % name, text, re.M)
        if not m:
            raise SystemExit("render-work: no default of %s in Limits.lean" % name)
        out[name] = int(m.group(1)) << int(m.group(2) or 0)
    return out


MAX_REGION_PIXELS = 1 << 20   # Region.maxRegionPixels


def allowance(lim, w, h, tile):
    """`Limits.renderAllowance` of a page; `Region.windowAllowance` of a tile, the same for all."""
    return max(lim["renderStepFloor"],
               lim["renderStepFactor"] * (2 * MAX_REGION_PIXELS if tile else w * h))


def run_file(exe, path, args):
    """(rows, notes) for one PDF: one row per page or per tile."""
    cmd = [exe, path, str(args.dpi)]
    cmd += ["--tiles", str(args.tiles)] if args.tiles else []
    cmd += ["--tile"] + args.tile.split(",") if args.tiles and args.tile else []
    cmd += ["--page", str(args.page)] if args.page else []
    cmd += ["--check"] if args.check else []
    cmd += ["--limits"] if args.hostile else []
    notes = []
    try:
        p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                           timeout=args.file_timeout)
        out = p.stdout
        if p.returncode:
            notes.append("exit %d %s" % (p.returncode, p.stderr.strip()[:200]))
    except subprocess.TimeoutExpired as e:
        out = e.stdout.decode() if isinstance(e.stdout, bytes) else (e.stdout or "")
        notes.append("timeout after %d s" % args.file_timeout)
    rows, name = [], os.path.basename(path)
    images = {}
    for line in out.splitlines():
        f = line.split("\t")
        if f[0] == "page":
            rows.append(dict(file=name, page=int(f[1]), w=int(f[2]), h=int(f[3]), items=int(f[4]),
                             steps=int(f[5]), over=f[6] == "1", check=f[7], ms=int(f[8])))
        elif f[0] == "tiles":
            pw, ph = int(f[2]), int(f[3])
            cols = (pw + args.tiles - 1) // args.tiles
            c0, r0 = map(int, args.tile.split(",")) if args.tile else (0, 0)
            for i, cell in enumerate(f[7].split(";") if f[7] else []):
                w, h, steps, over, ms = map(int, cell.split(","))
                rows.append(dict(file=name, page=int(f[1]), pw=pw, ph=ph, items=int(f[4]),
                                 prep=int(f[5]), col=c0 + i % cols, row=r0 + i // cols, w=w, h=h, steps=steps,
                                 over=over == 1, ms=ms))
        elif f[0] == "images":
            images[int(f[1])] = dict(prepms=int(f[2]), units=int(f[3]), refused=int(f[4]))
        elif f[0] in ("error", "#open-error"):
            notes.append(line.replace("\t", " ")[:200])
    for r in rows:
        r.update(images.get(r["page"], dict(prepms=0, units=0, refused=0)))
    return rows, notes


def pct(xs, q):
    """Nearest-rank percentile of a sorted list."""
    return xs[max(1, math.ceil(q / 100.0 * len(xs))) - 1]


def show(label, xs, fmt="%d"):
    xs = sorted(xs)
    print("%-24s" % label + "  ".join(("%s " + fmt) % (n, v) for n, v in (
        ("max", xs[-1]), ("p99", pct(xs, 99)), ("p95", pct(xs, 95)), ("median", pct(xs, 50)))))


def where(r):
    if "col" in r:
        return "%s p%d tile (%d,%d) %dx%d of %dx%d" % (
            r["file"], r["page"], r["col"], r["row"], r["w"], r["h"], r["pw"], r["ph"])
    return "%s p%d %dx%d" % (r["file"], r["page"], r["w"], r["h"])


# ---- hostile inputs ----------------------------------------------------------------------

def pdf(content, font=None):
    """A one-page Letter file; `font`: TrueType bytes embedded as /F1 (glyph A, 600 wide)."""
    res = "/Font << /F1 5 0 R >>" if font else ""
    objs = [b"<< /Type /Catalog /Pages 2 0 R >>",
            b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            ("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R "
             "/Resources << %s >> >>" % res).encode(),
            b"<< /Length %d >>\nstream\n%s\nendstream" % (len(content), content.encode())]
    if font:
        objs += [b"<< /Type /Font /Subtype /TrueType /BaseFont /Tiny /FirstChar 65 /LastChar 65 "
                 b"/Widths [600] /Encoding /WinAnsiEncoding /FontDescriptor 6 0 R >>",
                 b"<< /Type /FontDescriptor /FontName /Tiny /Flags 32 /FontFile2 7 0 R >>",
                 b"<< /Length %d >>\nstream\n%s\nendstream" % (len(font), font)]
    out, offs = b"%PDF-1.7\n", []
    for i, o in enumerate(objs):
        offs.append(len(out))
        out += b"%d 0 obj\n%s\nendobj\n" % (i + 1, o)
    x = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
    out += b"".join(b"%010d 00000 n \n" % o for o in offs)
    return out + b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)


def hostile():
    """The four inputs whose work the allowance must stop. Each covers the whole page, so that
    every tile is hit too, and is heavy enough for a tile at 800 % to pass its allowance."""
    big = ["%.2f %.2f %.2f %.2f re" % (i * 0.005, i * 0.005, 612 - i * 0.01, 792 - i * 0.01)
           for i in range(4000)]
    zig = ["0 0 m"] + ["%d %d l" % (612 if i % 2 else 0, i * 53 % 793) for i in range(1, 600000)]
    font = open(FONT, "rb").read()
    return {
        "clip-stack.pdf": pdf("0 0 1 rg\n" + "".join(b + " W n\n" for b in big) + "0 0 612 792 re f\n"),
        "full-fills.pdf": pdf("".join("%d 0 0 rg 0 0 612 792 re f\n" % (i % 2) for i in range(4000))),
        "long-stroke.pdf": pdf("1 w\n" + "\n".join(zig) + "\nS\n"),
        "long-stroked-text.pdf": pdf("BT /F1 700 Tf -420 Tc 1 Tr 2 w 0 0 1 RG 100 100 Td (%s) Tj ET\n"
                                     % ("A" * 64000), font)}


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--corpus", default=os.path.join(ROOT, "SRC", "TEST", "corpus", "files"))
    ap.add_argument("--dpi", type=int, default=72)
    ap.add_argument("--tiles", type=int, default=0)
    ap.add_argument("--tile")
    ap.add_argument("--page", type=int, default=0)
    ap.add_argument("--top", type=int, default=5)
    ap.add_argument("--jobs", type=int, default=2)
    ap.add_argument("--file-timeout", type=int, default=3600)
    ap.add_argument("--files", action="append")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--build-dir")
    ap.add_argument("--json")
    ap.add_argument("--hostile")
    args = ap.parse_args()
    if not args.hostile and not os.path.isdir(args.corpus):
        print("render-work: no corpus directory %s; skipping" % args.corpus)
        return 0
    bdir = args.build_dir or tempfile.mkdtemp(prefix="leanpdf-render-work-")
    os.makedirs(bdir, exist_ok=True)
    exe = build(bdir)
    if exe is None:
        return 0
    lim = limits()
    if args.hostile:
        os.makedirs(args.hostile, exist_ok=True)
        for name, data in hostile().items():
            path = os.path.join(args.hostile, name)
            with open(path, "wb") as fh:
                fh.write(data)
            rows, notes = run_file(exe, path, args)
            for n in notes:
                print("note: %s: %s" % (name, n))
            if rows:
                worst = max(rows, key=lambda r: r["ms"])
                print("%-22s dpi %d  %4d of %4d stopped  most steps %d  slowest %d ms  total %d ms%s" % (
                    name, args.dpi, sum(r["over"] for r in rows), len(rows),
                    max(r["steps"] for r in rows), worst["ms"], sum(r["ms"] for r in rows),
                    "  preparation %d ms" % rows[0]["prep"] if "prep" in rows[0] else ""))
        return 0
    files = sorted(f for f in os.listdir(args.corpus) if f.lower().endswith(".pdf"))
    if args.files:
        files = [f for f in files if any(fnmatch.fnmatch(f, g) for g in args.files)]
    rows, notes = [], {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.jobs)) as ex:
        futs = {ex.submit(run_file, exe, os.path.join(args.corpus, f), args): f for f in files}
        for fu in concurrent.futures.as_completed(futs):
            r, n = fu.result()
            rows += r
            if n:
                notes[futs[fu]] = n
            sys.stderr.write("%-50s %6d rows%s\n" % (futs[fu][:50], len(r), "  note" if n else ""))
    rows.sort(key=lambda r: (r["file"], r["page"], r.get("row", 0), r.get("col", 0)))
    what = "tiles of %d px" % args.tiles if args.tiles else "pages"
    print("files %d, pages %d, %s %d, dpi %d, notes %d" % (
        len(files), len({(r["file"], r["page"]) for r in rows}), what, len(rows), args.dpi, len(notes)))
    for f, n in sorted(notes.items()):
        print("note: %s: %s" % (f, "; ".join(n[:3])))
    if not rows:
        return 1 if notes else 0
    for r in rows:
        r["allow"] = allowance(lim, r["w"], r["h"], args.tiles > 0)
    show("steps", [r["steps"] for r in rows])
    show("steps per pixel", [r["steps"] / (r["w"] * r["h"]) for r in rows], "%.2f")
    tight = max(rows, key=lambda r: r["steps"] / r["allow"])
    over = [r for r in rows if r["steps"] > r["allow"]]
    print("tightest: %d of %d steps, headroom %.2fx: %s" % (
        tight["steps"], tight["allow"], tight["allow"] / max(1, tight["steps"]), where(tight)))
    print("over the allowance: %d of %d" % (len(over), len(rows)))
    # The image work of a page is spent once, by its preparation, whatever the tiles.
    pages = sorted({(r["file"], r["page"], r["units"], r["prepms"]) for r in rows}, key=lambda p: -p[2])
    big = [p for p in pages if p[2] > lim["maxImageWork"]]
    show("image work of a page", [p[2] for p in pages])
    print("pages with image work: %d of %d; headroom %.2fx; over the allowance: %d" % (
        sum(p[2] > 0 for p in pages), len(pages), lim["maxImageWork"] / max(1, pages[0][2]), len(big)))
    for p in pages[:args.top]:
        print("  %12d units  preparation %6d ms  %s p%d" % (p[2], p[3], p[0], p[1]))
    if args.check:
        print("--check: image equal on %d of %d pages" % (sum(r["check"] == "1" for r in rows), len(rows)))
    print("heaviest %d:" % args.top)
    for r in sorted(rows, key=lambda r: -r["steps"])[:args.top]:
        print("  %12d  %6.2f per px  %7d items  %s" % (
            r["steps"], r["steps"] / (r["w"] * r["h"]), r["items"], where(r)))
    if args.json:
        with open(args.json, "w") as fh:
            json.dump(dict(dpi=args.dpi, tiles=args.tiles, limits=lim, rows=rows, notes=notes), fh)
    return 1 if over or big or notes else 0


if __name__ == "__main__":
    sys.exit(main())
