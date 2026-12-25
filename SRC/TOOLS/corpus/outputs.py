#!/usr/bin/env python3
"""Record and compare the inspector's outputs (Phase 29, task 29.4c; M29 (7) "nothing lost").
Stdlib only; run as `python3 -I SRC/TOOLS/corpus/outputs.py COMMAND ...`.

  record  --inspector BIN --out M.json     hash the outputs of every input into a manifest
  compare A.json B.json                    name every difference between two manifests
  show    --a BIN --b BIN INPUT --view V [--page N] [--out DIR]
                                           run one input with both binaries and show what differs

Typical use (the raster pass takes minutes: run it in the background with a log):

  python3 -I SRC/TOOLS/corpus/outputs.py record --inspector OLD --out old.json
  python3 -I SRC/TOOLS/corpus/outputs.py record --inspector NEW --out new.json
  python3 -I SRC/TOOLS/corpus/outputs.py compare old.json new.json
  python3 -I SRC/TOOLS/corpus/outputs.py show --a OLD --b NEW \\
      corpus/arxiv-0704.0001.pdf --view raster --page 3 --out DIR

**Inputs**: the corpus files of SRC/TEST/corpus/manifest.json (`corpus/NAME.pdf`, checked by
SHA-256) and every other PDF below SRC/TEST (`golden/...`, `adversarial/...`, `fixtures-*/...`,
named relative to it). **Views**: `inspect --view V --json FILE` for `pages`, `text` and
`raster`, the last at 72 dpi with the page images written as PPM, hashed and deleted while the
run goes on. For render *times* see timing.py; this script measures nothing.

**Recorded** per input and view: how the run ended (`exit N`, `signal NAME`, `timeout`), the
summary line, stderr, and per page (1-based in every view) the hash of its output line, its
error text if any, and for `raster` the hash of its image. Also the SHA-256 of the binary and
of each input, the binary's `--version`, the machine, and the substitute fonts it finds (path
and SHA-256). Page hashes are the first 128 bits of a SHA-256. Two recordings of the same
binary on one machine are the same file, byte for byte: nothing in it depends on time or on
where the binary and the repository are.

**Left out of the hashes**, because it varies between runs or machines (nothing else is):
  * raster page lines: `ms`, `nanos` (render time);
  * raster summary: `parseMs`, `medianMs`, `maxMs`, `totalMs` (times);
  * summary lines: the value of `path` (where the repository is) -> `<FILE>`;
  * raster page lines: the folder in `file` (our temporary directory) -> `<DIR>`;
  * stderr: the paths of the input, the image folder and the binary, likewise.
The fields are cut from the raw bytes, so any other change of format shows as a difference.
All LEANPDF_* variables of the caller are dropped, so a stray LEANPDF_PAGE cannot matter.

**Timeouts** depend on the machine. A view that runs over --timeout is killed; the pages it
finished are kept. `compare` lists "timed out in one run" apart from the differences, still
compares the pages both runs finished, and says which views timed out in both.

Exit status: 0 equal (or recorded, or skipped because the corpus is not downloaded),
1 differences (also a one-sided timeout, and inputs missing or changed on one side),
2 usage or setup error. The inspector's own failures are results, never an exit status here.
"""
import argparse, concurrent.futures, difflib, fnmatch, hashlib, json, os, platform, re
import shutil, signal, struct, subprocess, sys, tempfile, threading, time, zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)  # our own fetch.py (python3 -I leaves the script dir off sys.path)
sys.dont_write_bytecode = True
import fetch  # noqa: E402

FORMAT = 1
VIEWS = ("pages", "text", "raster")
TESTS = os.path.join(fetch.ROOT, "SRC", "TEST")
PAGE_TIMES = re.compile(rb'"ms": [0-9.]+, "nanos": [0-9]+, ')
SUMMARY_TIMES = re.compile(rb', "(?:parseMs|medianMs|maxMs|totalMs)": [0-9.]+')

_running, _lock, _stop = set(), threading.Lock(), threading.Event()


class Setup(Exception):
    """A usage or setup error (exit status 2)."""


# ---- running the inspector ---------------------------------------------------------------

def short(data):
    return hashlib.sha256(data).hexdigest()[:32]


def bounded(data):
    """Text for the manifest: whole when short, else its beginning, size and hash."""
    text = data.decode("utf-8", "backslashreplace")
    if len(text) <= 1500:
        return text
    return "%s... [%d bytes, %s]" % (text[:500], len(data), short(data))


def kill(p):
    try:
        os.killpg(p.pid, signal.SIGKILL)  # the group: a wrapper script's children too
    except (ProcessLookupError, PermissionError):
        pass


def clean_env(**extra):
    env = {k: v for k, v in os.environ.items() if not k.startswith("LEANPDF_")}
    env.update(extra)
    return env


def json_path(path):
    return json.dumps(path, ensure_ascii=False).encode("utf-8", "surrogateescape")


def normalize(line, path, folder, summary):
    """`line` without what varies between runs and machines (see the module docstring)."""
    if summary:
        line = line.replace(b'"path": ' + json_path(path), b'"path": "<FILE>"', 1)
        return SUMMARY_TIMES.sub(b"", line)
    if folder:
        line = PAGE_TIMES.sub(b"", line, count=1)
        line = line.replace(b'"file": ' + json_path(folder)[:-1], b'"file": "<DIR>', 1)
    return line


def run_view(binary, path, view, dpi, timeout, tmp, page=None, keep=None):
    """Run one view of one file and return its manifest record. `keep`, a dict, receives the
    normalized page lines (`keep[n]`); the page images then stay in `tmp`."""
    folder = tempfile.mkdtemp(prefix="pages-", dir=tmp) if view == "raster" else None
    env = clean_env()
    if folder:
        env.update(LEANPDF_DPI=str(dpi), LEANPDF_RASTER_DIR=folder)
    if page is not None:
        env["LEANPDF_PAGE"] = str(page)
    rec = {"status": None, "summary": None, "pages": [], "errors": {}}
    other, seen, timed_out = [], set(), threading.Event()

    def expire(p):
        timed_out.set()
        kill(p)

    with tempfile.TemporaryFile(dir=tmp) as err:
        try:
            p = subprocess.Popen([binary, "--view", view, "--json", path], env=env, cwd=tmp,
                                 stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=err,
                                 start_new_session=True)
        except OSError as e:
            raise Setup("cannot run %s: %s" % (binary, e))
        with _lock:
            _running.add(p)
        if _stop.is_set():
            kill(p)
        timer = threading.Timer(timeout, expire, [p])
        timer.start()
        try:
            for line in p.stdout:
                complete = line.endswith(b"\n")
                line = line.rstrip(b"\n")
                try:
                    j = json.loads(line) if complete else None
                except ValueError:
                    j = None
                n = None
                if isinstance(j, dict):
                    n = j["index"] + 1 if isinstance(j.get("index"), int) else j.get("page")
                if isinstance(j, dict) and "summary" in j and rec["summary"] is None:
                    rec["summary"] = bounded(normalize(line, path, folder, True))
                elif isinstance(n, int) and n not in seen:
                    seen.add(n)
                    line = normalize(line, path, folder, False)
                    entry = [n, short(line)]
                    if folder:
                        entry.append(take_image(os.path.join(folder, "page-%d.ppm" % n),
                                                keep is None))
                    rec["pages"].append(entry)
                    if j.get("error") is not None:
                        rec["errors"][str(n)] = bounded(str(j["error"]).encode(
                            "utf-8", "surrogatepass"))
                    if keep is not None:
                        keep[n] = line
                elif complete or not timed_out.is_set():
                    other.append(line)
            p.wait()
        finally:
            timer.cancel()
            kill(p)
            p.stdout.close()
            p.wait()
            with _lock:
                _running.discard(p)
        err.seek(0)
        stderr = err.read()
    if timed_out.is_set():
        rec["status"] = "timeout"
    elif p.returncode < 0:
        try:
            rec["status"] = "signal " + signal.Signals(-p.returncode).name
        except ValueError:
            rec["status"] = "signal %d" % -p.returncode
    else:
        rec["status"] = "exit %d" % p.returncode
    if stderr:
        for what, name in ((folder, b"<DIR>"), (path, b"<FILE>"), (binary, b"<INSPECT>")):
            if what:
                stderr = stderr.replace(os.fsencode(what), name)
        rec["stderr"] = bounded(stderr)
    if other:  # lines that are not one page or the summary, e.g. cut off by a crash
        rec["other"] = bounded(b"\n".join(other))
    if folder and keep is None:
        shutil.rmtree(folder, ignore_errors=True)
    elif folder:
        keep["folder"] = folder
    rec["pages"].sort()
    return rec


def take_image(path, delete):
    """The hash of a page image (None when the page has none)."""
    try:
        with open(path, "rb") as f:
            digest = short(f.read())
    except FileNotFoundError:
        return None
    if delete:
        os.unlink(path)
    return digest


def executable(path):
    path = os.path.abspath(path)
    if not (os.path.isfile(path) and os.access(path, os.X_OK)):
        raise Setup("no executable %s" % path)
    return path


def version_of(binary):
    try:
        p = subprocess.run([binary, "--version"], env=clean_env(), stdin=subprocess.DEVNULL,
                           capture_output=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired) as e:
        raise Setup("%s --version: %s" % (binary, e))
    if p.returncode != 0:
        raise Setup("%s --version: exit status %d" % (binary, p.returncode))
    return p.stdout.decode("utf-8", "replace").strip()


def fonts_of(binary, tmp):
    """The substitute fonts the binary reports. It prints them before it reads any input, so
    a file that does not exist is enough."""
    p = subprocess.run([binary, "--view", "raster", os.path.join(tmp, "none.pdf")], cwd=tmp,
                       env=clean_env(LEANPDF_SUBST_FONTS="report"), stdin=subprocess.DEVNULL,
                       capture_output=True, timeout=60)
    fonts = {}
    for line in p.stderr.decode("utf-8", "replace").splitlines():
        m = re.match(r"subst: (\S+) <- (.*)$", line)
        if m:
            found = re.match(r"(.*?) #\d+", m.group(2))
            digest = ""
            if found and os.path.isfile(found.group(1)):
                digest = " sha256 " + fetch.sha256_of(found.group(1))
            fonts[m.group(1)] = m.group(2) + digest
    return fonts


# ---- record --------------------------------------------------------------------------------

def find_inputs(args):
    """{id: path} of the inputs, or None when the corpus is not downloaded."""
    inputs = {}
    if not args.no_corpus:
        entries = {fetch.safe_name(e["id"]): e for e in fetch.load()["entries"]}
        missing = [n for n in entries if not os.path.isfile(os.path.join(args.corpus, n))]
        if len(missing) == len(entries):
            return None
        if missing:
            raise Setup("%d of %d corpus files are missing, e.g. %s (run fetch.py)"
                        % (len(missing), len(entries), missing[0]))
        for n, e in entries.items():
            path = os.path.join(args.corpus, n)
            if selected("corpus/" + n, args.files):
                if fetch.sha256_of(path) != e["sha256"]:
                    raise Setup("%s does not match manifest.json (run fetch.py)" % path)
                inputs["corpus/" + n] = path
    for folder, dirs, names in os.walk(args.tests):
        if folder == args.tests and "corpus" in dirs:
            dirs.remove("corpus")
        for n in names:
            path = os.path.join(folder, n)
            ident = os.path.relpath(path, args.tests).replace(os.sep, "/")
            if n.lower().endswith(".pdf") and selected(ident, args.files):
                inputs[ident] = path
    return inputs


def selected(ident, globs):
    return not globs or any(fnmatch.fnmatchcase(ident, g) for g in globs)


def record(args):
    binary = executable(args.inspector)
    args.corpus, args.tests = os.path.abspath(args.corpus), os.path.abspath(args.tests)
    if args.jobs < 1 or args.timeout <= 0 or not 1 <= args.dpi <= 2400:
        raise Setup("--jobs, --timeout and --dpi (at most 2400) must be positive")
    if not os.path.isdir(os.path.dirname(os.path.abspath(args.out))):
        raise Setup("no directory for %s" % args.out)
    inputs = find_inputs(args)
    if inputs is None:
        print("outputs: the corpus is not downloaded (%s; run fetch.py, or give --no-corpus); "
              "skipping, nothing recorded" % args.corpus)
        return 0
    if not inputs:
        raise Setup("no input selected")
    digest = fetch.sha256_of(binary)
    start, done, results = time.monotonic(), 0, {}
    with tempfile.TemporaryDirectory(prefix="leanpdf-outputs-", dir=args.tmp) as tmp:
        tmp = os.path.realpath(tmp)
        manifest = {
            "format": FORMAT,
            "inspector": {"sha256": digest, "version": version_of(binary)},
            "machine": "%s %s" % (platform.system(), platform.machine()),
            "settings": {"dpi": args.dpi, "timeout": args.timeout, "views": list(VIEWS)},
            "fonts": fonts_of(binary, tmp)}
        if not manifest["fonts"]:
            print("outputs: warning: the binary reports no substitute fonts", file=sys.stderr)

        def one(ident):
            t0, path = time.monotonic(), inputs[ident]
            views = {v: run_view(binary, path, v, args.dpi, args.timeout, tmp) for v in VIEWS}
            return ({"sha256": fetch.sha256_of(path), "views": views}, time.monotonic() - t0)

        pool = concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs)
        try:
            futures = {pool.submit(one, i): i for i in sorted(inputs)}
            for f in concurrent.futures.as_completed(futures):
                ident = futures[f]
                results[ident], seconds = f.result()
                done += 1
                views = results[ident]["views"]
                bad = ["%s %s" % (v, r["status"]) for v, r in views.items()
                       if r["status"] != "exit 0"]
                print("[%3d/%d] %6.1f s  %s: %d pages%s" % (
                    done, len(inputs), seconds, ident, len(views["pages"]["pages"]),
                    "  (" + ", ".join(bad) + ")" if bad else ""), file=sys.stderr, flush=True)
        finally:
            _stop.set()
            pool.shutdown(wait=False, cancel_futures=True)
            with _lock:
                for p in _running:
                    kill(p)
            pool.shutdown(wait=True)
    if fetch.sha256_of(binary) != digest:
        raise Setup("the binary changed during the run; nothing recorded")
    manifest["inputs"] = {i: results[i] for i in sorted(results)}
    write_manifest(manifest, args.out)
    print("%s  %s" % (manifest["inspector"]["version"], digest))
    print("%d inputs (%d corpus), %.0f s, %d jobs -> %s (%d bytes)" % (
        len(results), sum(i.startswith("corpus/") for i in results), time.monotonic() - start,
        args.jobs, args.out, os.path.getsize(args.out)))
    print_counts(manifest)
    return 0


def write_manifest(manifest, out):
    """One line per input and view, so that a text diff of two manifests is readable too."""
    def dump(x):
        return json.dumps(x, ensure_ascii=True, separators=(",", ":"))
    head = [" %s:%s" % (dump(k), dump(v)) for k, v in manifest.items() if k != "inputs"]
    body = []
    for ident, r in manifest["inputs"].items():
        views = ",\n".join("   %s:%s" % (dump(v), dump(x)) for v, x in r["views"].items())
        body.append('  %s:{"sha256":%s,"views":{\n%s}}' % (dump(ident), dump(r["sha256"]), views))
    with open(out + ".tmp", "w") as f:
        f.write("{\n" + ",\n".join(head) + ',\n "inputs":{\n' + ",\n".join(body) + "}}\n")
    os.replace(out + ".tmp", out)


def print_counts(manifest):
    for v in manifest["settings"]["views"]:
        recs = [r["views"][v] for r in manifest["inputs"].values()]
        status = {}
        for r in recs:
            status[r["status"]] = status.get(r["status"], 0) + 1
        line = "  %-6s %5d pages, %d with an error; runs: %s" % (
            v, sum(len(r["pages"]) for r in recs), sum(len(r["errors"]) for r in recs),
            ", ".join("%s: %d" % kv for kv in sorted(status.items())))
        if v == "raster":
            line += "; page images: %d" % sum(p[2] is not None for r in recs for p in r["pages"])
        print(line)


# ---- compare -------------------------------------------------------------------------------

def ranges(ns):
    """`1-3, 7` for [1, 2, 3, 7]."""
    out = []
    for n in sorted(ns):
        if out and out[-1][1] == n - 1:
            out[-1][1] = n
        else:
            out.append([n, n])
    return ", ".join(str(a) if a == b else "%d-%d" % (a, b) for a, b in out)


def quote(x):
    return "none" if x is None else json.dumps(x, ensure_ascii=False)


def summary_change(a, b):
    """The summary fields that differ, or both lines when they are not both JSON."""
    try:
        x, y = json.loads(a)["summary"], json.loads(b)["summary"]
        keys = [k for k in list(x) + [k for k in y if k not in x] if x.get(k) != y.get(k)]
        if keys:
            return "summary: " + ", ".join("%s %s -> %s" % (
                k, quote(x.get(k)), quote(y.get(k))) for k in keys)
    except (TypeError, ValueError, KeyError, AttributeError):
        pass
    return "summary: %s -> %s" % (quote(a), quote(b))


def compare_view(a, b):
    """The differences between two records of one view, as [(page or None, what)]. When a run
    timed out, only what both runs finished is compared."""
    out, cut = [], "timeout" in (a["status"], b["status"])
    if not cut:
        if a["status"] != b["status"]:
            out.append((None, "exit status: %s -> %s" % (a["status"], b["status"])))
        if a["summary"] != b["summary"]:
            out.append((None, summary_change(a["summary"], b["summary"])))
        for key, name in (("stderr", "stderr"), ("other", "unexpected output lines")):
            if a.get(key) != b.get(key):
                out.append((None, "%s: %s -> %s" % (name, quote(a.get(key)), quote(b.get(key)))))
    pa, pb = ({p[0]: p for p in r["pages"]} for r in (a, b))
    if not cut:
        for x, y, side in ((pa, pb, "first"), (pb, pa, "second")):
            if set(x) - set(y):
                out.append((None, "pages only in the %s run: %s" % (side, ranges(set(x) - set(y)))))
    for n in sorted(set(pa) & set(pb)):
        what = []
        ea, eb = a["errors"].get(str(n)), b["errors"].get(str(n))
        if ea != eb:
            what.append("error text: %s -> %s" % (quote(ea), quote(eb)))
        elif pa[n][1] != pb[n][1]:
            what.append("output bytes")
        if pa[n][2:] != pb[n][2:]:
            what.append("pixels" if None not in pa[n][2:] + pb[n][2:] else
                        "page image only in the %s run" % ("second" if pa[n][2] is None else "first"))
        if what:
            out.append((n, "; ".join(what)))
    return out


def load_manifest(path):
    try:
        with open(path) as f:
            m = json.load(f)
    except (OSError, ValueError) as e:
        raise Setup("cannot read %s: %s" % (path, e))
    if not isinstance(m, dict) or m.get("format") != FORMAT or "inputs" not in m:
        raise Setup("%s is not a manifest of this script (format %d)" % (path, FORMAT))
    return m


def compare(args):
    a, b = load_manifest(args.a), load_manifest(args.b)
    for key in ("dpi", "views"):
        if a["settings"][key] != b["settings"][key]:
            raise Setup("not comparable: %s is %s and %s" % (
                key, a["settings"][key], b["settings"][key]))
    for name, m in (("first ", a), ("second", b)):
        print("%s  %s  %s  %d inputs" % (name, m["inspector"]["version"],
                                        m["inspector"]["sha256"], len(m["inputs"])))
    if a["machine"] != b["machine"]:
        print("WARNING: recorded on different machines: %s, %s" % (a["machine"], b["machine"]))
    faces = [f for f in sorted(set(a["fonts"]) | set(b["fonts"]))
             if a["fonts"].get(f) != b["fonts"].get(f)]
    if faces:
        print("WARNING: different substitute fonts, so pixels may differ for that reason alone:")
        for f in faces:
            print("  %s: %s -> %s" % (f, a["fonts"].get(f, "none"), b["fonts"].get(f, "none")))
    ia, ib = a["inputs"], b["inputs"]
    inputs = ["INPUT %s: missing in the %s manifest" % (i, "second" if i in ia else "first")
              for i in sorted(set(ia) ^ set(ib))]
    diffs, one_sided, both, files, pages = [], [], [], set(), set()
    for i in sorted(set(ia) & set(ib)):
        if ia[i]["sha256"] != ib[i]["sha256"]:
            inputs.append("INPUT %s: the file itself differs (outputs not compared)" % i)
            continue
        for v in a["settings"]["views"]:
            x, y = ia[i]["views"][v], ib[i]["views"][v]
            late = [r["status"] == "timeout" for r in (x, y)]
            if any(late):
                line = "%s %s: first %s after %d pages, second %s after %d pages" % (
                    i, v, x["status"], len(x["pages"]), y["status"], len(y["pages"]))
                (both if all(late) else one_sided).append(line)
            for n, what in compare_view(x, y):
                files.add(i)
                if n is not None:
                    pages.add((i, v, n))
                diffs.append("DIFF %s %s%s: %s" % (i, v, "" if n is None else " p%d" % n, what))
    for line in inputs + diffs:
        print(line)
    if one_sided:
        print("timed out in one run (depends on the machine; only the pages both runs finished "
              "were compared):")
        for line in one_sided:
            print("TIMEOUT " + line)
    if both:
        print("timed out in both runs (nothing is known about the later pages):")
        for line in both:
            print("NOTE " + line)
    if inputs or diffs or one_sided:
        print("NOT EQUAL: %d differences in %d files (%d pages), %d inputs missing or changed, "
              "%d views timed out in one run" % (len(diffs), len(files), len(pages), len(inputs),
                                                 len(one_sided)))
        return 1
    print("EQUAL: %d inputs, %s%s" % (len(ia), ", ".join("%s: %d pages" % (
        v, sum(len(r["views"][v]["pages"]) for r in ia.values())) for v in a["settings"]["views"]),
        "; %d views timed out in both" % len(both) if both else ""))
    return 0


# ---- show ----------------------------------------------------------------------------------

def read_ppm(path):
    """(width, height, RGB bytes) of the inspector's PPM."""
    with open(path, "rb") as f:
        data = f.read()
    m = re.match(rb"P6\n(\d+) (\d+)\n255\n", data)
    if not m or len(data) - m.end() != 3 * int(m.group(1)) * int(m.group(2)):
        raise Setup("%s is not the expected PPM" % path)
    return int(m.group(1)), int(m.group(2)), data[m.end():]


def write_png(path, w, h, rgb):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(
            ">I", zlib.crc32(kind + data))
    rows = b"".join(b"\0" + rgb[3 * w * y:3 * w * (y + 1)] for y in range(h))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def show_pixels(images, out):
    (w, h, a), (w2, h2, b) = images
    if (w, h) != (w2, h2):
        print("  size: %dx%d -> %dx%d px" % (w, h, w2, h2))
    else:
        count, worst, box, mask = 0, 0, None, bytearray(b"\xff" * len(a))
        for y in range(h):
            if a[3 * w * y:3 * w * (y + 1)] == b[3 * w * y:3 * w * (y + 1)]:
                continue
            for x in range(w):
                i = 3 * (w * y + x)
                if a[i:i + 3] != b[i:i + 3]:
                    if not count:
                        print("  first at x=%d y=%d: rgb %s -> %s" % (
                            x, y, tuple(a[i:i + 3]), tuple(b[i:i + 3])))
                        box = [x, y, x, y]
                    count += 1
                    worst = max([worst] + [abs(p - q) for p, q in zip(a[i:i + 3], b[i:i + 3])])
                    box = [min(box[0], x), min(box[1], y), max(box[2], x), max(box[3], y)]
                    mask[i:i + 3] = b"\xff\0\0"
        if count:
            print("  %d of %d pixels differ, by at most %d of 255, within x %d..%d, y %d..%d "
                  "(from the top left)" % (count, w * h, worst, box[0], box[2], box[1], box[3]))
        if out and count:
            write_png(os.path.join(out, "diff.png"), w, h, bytes(mask))
    if out:
        write_png(os.path.join(out, "a.png"), w, h, a)
        write_png(os.path.join(out, "b.png"), w2, h2, b)
        print("  images: a.png, b.png and, if pixels differ, diff.png (red) in %s" % out)


def show_line(a, b):
    """The fields that differ between two page lines; a unified diff for the text."""
    x, y = json.loads(a), json.loads(b)
    for k in list(x) + [k for k in y if k not in x]:
        if x.get(k) == y.get(k):
            continue
        if k == "text":
            print("  text:")
            for line in difflib.unified_diff(x.get(k, "").split("\n"), y.get(k, "").split("\n"),
                                             "a", "b", lineterm="", n=1):
                print("    " + ascii(line)[1:-1])
        else:
            print("  %s: %s -> %s" % (k, quote(x.get(k)), quote(y.get(k))))
    if x == y and a != b:
        print("  same JSON values, written differently:\n  %r\n  %r" % (a[:2000], b[:2000]))


def show(args):
    binaries = [executable(args.a), executable(args.b)]
    if args.input.startswith("corpus/"):
        path = os.path.join(args.corpus, args.input[len("corpus/"):])
    else:
        path = os.path.join(args.tests, args.input)
    if not os.path.isfile(path):
        path = args.input
    path = os.path.abspath(path)
    if not os.path.isfile(path):
        raise Setup("no input %s" % args.input)
    if args.out:
        os.makedirs(args.out, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="leanpdf-outputs-", dir=args.tmp) as tmp:
        tmp = os.path.realpath(tmp)
        # `pages` and `text` always run whole: `text` shares one decode budget between the
        # pages, so a page alone could differ from what was recorded.
        page = args.page if args.view == "raster" else None
        keeps = [{}, {}] if args.page else [None, None]
        recs = [run_view(b, path, args.view, args.dpi, args.timeout, tmp, page, k)
                for b, k in zip(binaries, keeps)]
        for name, r in zip("ab", recs):
            print("%s: %s, %d pages, %d with an error%s" % (
                name, r["status"], len(r["pages"]), len(r["errors"]),
                "; stderr: " + quote(r["stderr"]) if "stderr" in r else ""))
        found = compare_view(*recs)
        if args.page:
            found = [(n, w) for n, w in found if n in (None, args.page)]
        for n, what in found:
            print("DIFF %s%s: %s" % (args.view, "" if n is None else " p%d" % n, what))
        if args.page:
            have = [args.page in k for k in keeps]
            if not all(have):
                print("page %d: %s" % (args.page, "in neither run" if not any(have) else
                                       "only in run %s" % "ab"[have.index(True)]))
                return 1 if any(have) or found else 2
            for name, r in zip("ab", recs):
                print("%s p%d: %s" % (name, args.page, " ".join(
                    str(x) for x in next(p for p in r["pages"] if p[0] == args.page)[1:])))
            show_line(keeps[0][args.page], keeps[1][args.page])
            if args.view == "raster":
                files = [os.path.join(k["folder"], "page-%d.ppm" % args.page) for k in keeps]
                if all(os.path.isfile(f) for f in files):
                    show_pixels([read_ppm(f) for f in files], args.out)
    late = [r["status"] == "timeout" for r in recs]
    if any(late):
        print("timed out: %s" % ", ".join(n for n, l in zip("ab", late) if l))
    if found or any(late) and not all(late):
        return 1
    print("no difference")
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="command", required=True)
    common = argparse.ArgumentParser(add_help=False)
    common.add_argument("--corpus", default=fetch.FILES, help="directory of the corpus files")
    common.add_argument("--tests", default=TESTS, help="directory of the repository's PDFs")
    common.add_argument("--dpi", type=int, default=72)
    common.add_argument("--timeout", type=float, default=600,
                        help="seconds per input and view (default 600)")
    common.add_argument("--tmp", help="parent of the temporary directory (default: the system's)")
    r = sub.add_parser("record", parents=[common], help="record the outputs of one binary")
    r.add_argument("--inspector", required=True, help="the `inspect` binary")
    r.add_argument("--out", required=True, help="the manifest to write")
    r.add_argument("--jobs", type=int, default=2, help="inputs run in parallel (default 2)")
    r.add_argument("--files", action="append", metavar="GLOB",
                   help="only inputs whose name (corpus/..., golden/...) matches; repeatable")
    r.add_argument("--no-corpus", action="store_true", help="only the repository's PDFs")
    c = sub.add_parser("compare", help="compare two manifests")
    c.add_argument("a")
    c.add_argument("b")
    s = sub.add_parser("show", parents=[common], help="run one input with two binaries")
    s.add_argument("--a", required=True, help="the first binary")
    s.add_argument("--b", required=True, help="the second binary")
    s.add_argument("input", help="name as in the manifest, or a path")
    s.add_argument("--view", required=True, choices=VIEWS)
    s.add_argument("--page", type=int, help="1-based; without it, name every difference")
    s.add_argument("--out", help="directory for the page images as PNG (raster)")
    args = ap.parse_args()
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(2))  # so that cleanup runs
    try:
        return {"record": record, "compare": compare, "show": show}[args.command](args)
    except Setup as e:
        print("outputs: %s" % e, file=sys.stderr)
        return 2
    except KeyboardInterrupt:
        print("outputs: interrupted, nothing recorded", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
