#!/usr/bin/env python3
"""Port the old hardening branch onto main's layout and names (Phase 29, task 29.2, D31 (2)).

The branch `phase-13-hardening-ii` (tip 6aa3399) was cut before Phase 19 moved every file under
SRC/ and Phase 23 renamed SafePDF to LeanPDF.  This tool maps its paths, rewrites its names, and
merges its files three ways: base = the merge base d08d672, theirs = the old tip (both mapped and
renamed), ours = the file in the working tree.  Main at the start of the phase is 6e7d043.

    python3 -I SRC/TOOLS/port13.py check
        Every file of the merge base must land on a file of main, and the path map must agree
        with the renames git records.  Exit 0 when only the two logo provenance files miss.

    python3 -I SRC/TOOLS/port13.py report [--check]
        Regenerate SRC/DOC/hardening-port.md (it depends on the three commits only).  The table
        between the `port13:account` markers is kept.  --check compares and writes nothing.

    python3 -I SRC/TOOLS/port13.py merge [--dry-run] [--force] [--diff3] PATH...
        Write the three-way result, or the new file.  PATH is an old path, its new path, or a
        directory of either.  A file with uncommitted changes is refused unless --force.
        Exit 0: all clean.  1: conflicts, or files that need a decision.  2: refused or bad use.

    python3 -I SRC/TOOLS/port13.py account [--strict] [--list] [PATH...]
        The state of every hunk of the old branch in the working tree.  --strict exits 1 while a
        hunk is open.  --list (implied by PATH) prints each hunk with its id.
    python3 -I SRC/TOOLS/port13.py account --record --row 29.4 [PATH...]
        Write the hunks detected as taken now into the table, so later edits cannot reopen them.
    python3 -I SRC/TOOLS/port13.py account --set STATE --row 29.4 [--reason TEXT] PATH[#ID,ID]...
        Record a decision: taken, resolved, superseded, dropped, or open.  `open` with a reason
        says why a hunk is still undecided; it goes on counting as open.  Without a reason, `open`
        removes the entry.

--root DIR works on another checkout.  The rules are explained in SRC/DOC/hardening-port.md.
Standard library only; needs git, and the three commits in the repository.
"""
import argparse
import hashlib
import os
import re
import stat
import subprocess
import sys
import tempfile
from collections import Counter, defaultdict, namedtuple
from pathlib import Path

BASE, OLD, MAIN = "d08d672", "6aa3399", "6e7d043"
DOC = "SRC/DOC/hardening-port.md"
BEGIN, END = "<!-- port13:account:begin -->", "<!-- port13:account:end -->"
STATES = ("taken", "resolved", "superseded", "dropped")
LOGO = {"assets/branding/safe-pdf-logo-v1.png", "assets/branding/safe-pdf-logo-v1.prompt.txt"}
# The totals of the plan (progress.md, Phase 29, "The conflict surface").
PLAN = [("changed paths", 283), ("new", 117), ("both created", 9), ("branch only", 48),
        ("both changed", 108), ("both changed, no overlap", 47), ("both changed, overlap", 61),
        ("overlapping hunks", 239), ("hunks in both-changed files", 1396)]


class PortError(Exception):
    """A refusal; the message is shown as it is and the exit code is 2."""


# --- the path map (Phases 19 and 23) ---------------------------------------------------------

CODE, PROOFS = "SRC/LEAN/CODE/LeanPdf", "SRC/LEAN/PROOFS/LeanPdfProof"
PREFIXES = [  # first match wins; `Tests/` and `scripts/` split on the extension, see map_path
    ("SafePdf/Spec/", PROOFS + "/Spec/"),
    ("SafePdf/", CODE + "/"),
    ("apps/", "SRC/LEAN/APPS/"),
    ("examples/", "SRC/LEAN/EXAMPLES/"),
    ("c/", "SRC/NATIVE/c/"),
    ("macos/", "SRC/NATIVE/macos/"),
    ("docs/", "SRC/DOC/"),
    ("assets/", "SRC/DOC/assets/"),
    ("packaging/", "SRC/TOOLS/packaging/"),
    ("corpus/", "SRC/TEST/corpus/"),
    ("Tests/Fuzz/findings/", "SRC/TEST/fuzz-findings/"),  # the place row 29.16 names
]
FILES = {"SafePdf.lean": "SRC/LEAN/CODE/LeanPdf.lean", "Plan.md": "SRC/DOC/Plan.md",
         "CONTRIBUTING.md": ".github/CONTRIBUTING.md"}
FIXTURE = re.compile(r"scripts/hygiene-fixtures/([^/]+)/(.+)")


def rename(path):
    """The names of Phase 23 in one path."""
    for old, new in (("SafePdf", "LeanPdf"), ("safepdf", "leanpdf"), ("safe-pdf", "leanpdf")):
        path = path.replace(old, new)
    return path


def map_path(path):
    """The place on main of a path of the old layout.  Paths without a rule stay."""
    if path in FILES:
        return FILES[path]
    m = FIXTURE.fullmatch(path)
    if m:  # each fixture is a small SRC/LEAN tree next to its EXPECT file
        rest = m.group(2)
        for old, new in (("SafePdf/Spec/", "PROOFS/LeanPdfProof/Spec/"),
                         ("SafePdf/", "CODE/LeanPdf/"), ("Tests/", "TEST/Tests/")):
            if rest.startswith(old):
                rest = new + rest[len(old):]
                break
        return rename(f"SRC/LEAN/TOOLS/hygiene-fixtures/{m.group(1)}/{rest}")
    lean = path.endswith(".lean") or path.startswith("scripts/hygiene-fixtures")
    if path.startswith("Tests/") and lean:
        return rename("SRC/LEAN/TEST/" + path)
    if path.startswith("scripts/"):
        return rename(("SRC/LEAN/TOOLS/" if lean else "SRC/TOOLS/") + path[len("scripts/"):])
    for old, new in PREFIXES:
        if path.startswith(old):
            return rename(new + path[len(old):])
    if path.startswith("Tests/"):
        return rename("SRC/TEST/" + path[len("Tests/"):])
    return path


# --- the name rewrites (Phase 23, and the imports of Phase 19) -------------------------------

BINARY_EXT = (".pdf", ".png", ".icns", ".ico", ".cff", ".pfb", ".t1", ".ref", ".jpg", ".jp2")
RECORDED_EXT = (".ours", ".ours.jsonl")
HISTORY = {"progress.md", "docs/progress-archive.md", "docs/plan-archive.md",
           "docs/spec-review-log.md"} | LOGO  # records that keep the old names on main too
KEEP = re.compile(  # never rewritten inside a rewritten file
    rb'(safe-pdf (?:9\.5f|12\.4) IV'                           # the IV domain strings
    rb'|legacyNmPrefix[^\n]*?"safepdf-mark-"'                  # the historical mark prefix
    rb'|safe-pdf/blob/[0-9a-f]{40})')                          # links into the archived repository
IMPORT = re.compile(rb"(?m)^((?:public )?import )SafePdf\.Spec\b")
PROSE = re.compile(rb"(?<![\w/`\"'.\xab-])(?<!cd )safe-pdf(?=(?:'s)?[\s,;:!?)|]|\.\s|$)")
NAMES = [(b"SafePdf", b"LeanPdf"), (b"SafePDF", b"LeanPDF"), (b"SAFEPDF", b"LEANPDF"),
         (b"safe_x2dpdf", b"leanpdf"), (b"safepdf", b"leanpdf"), (b"safe-pdf", b"leanpdf")]
MENTION = re.compile(  # a path of the old layout in a text, also after `$repo/` and the like
    rb"(?:(?<![\w./$}-])|(?<=\$repo/)|(?<=\$root/)|(?<=\$ROOT/)|(?<=\$REPO/)|(?<=\$PWD/))"
    rb"(?:(?:SafePdf|Tests|scripts|docs|macos|apps|packaging|examples)/(?:[\w./*-]*[\w/*])?"
    rb"|assets/branding[\w./-]*|corpus/(?:files|manifest)[\w./-]*"
    rb"|c/(?:\*\*|(?:tk_shim|worker_sandbox|safepdf_)[\w.]*\w))")
FOREIGN = (b"bib-lean", b"package /", b"%%CreationDate")  # lines about other trees or fixed bytes
LINK = re.compile(rb"(?<=\]\()([^)\s#:]+)(?=[)#])")  # the target of a relative Markdown link
QUOTED = [(b'"Tests" / "', b'"SRC" / "TEST" / "'),  # a path built from its parts
          (b'os.path.join("Tests", ', b'os.path.join("SRC", "TEST", ')]
NEW_FORM = re.compile(rb"LeanPdf|LeanPDF|leanpdf|LEANPDF")


def is_binary(path, data):
    return path.endswith(BINARY_EXT) or b"\0" in data


def map_mention(path):
    """The new form of a path in a text: a file, a directory or a pattern, so go by its shape."""
    if re.fullmatch(r"Tests/([A-Z]\w*/?)?", path) and path != "Tests/":
        return "SRC/LEAN/TEST/" + path  # a Lean module or its folder, named without .lean
    if path == "SafePdf/Spec":
        return PROOFS + "/Spec"
    return map_path(path)


def rewrite_paths(path, data):
    """Phase 19 in the text: paths from the root, and the relative links of Markdown files."""
    # Phase 19 left the module paths in these comments as they were (`SafePdf/Shell/Ffi.lean`).
    plain = path.startswith(("macos/", "c/")) or path.endswith(".py") and path.startswith("Tests/")

    def mention(m):
        text = m.group()
        if plain and text.startswith(b"SafePdf/"):
            return text
        return map_mention(text.decode()).encode()

    def link(m):
        old = os.path.normpath(os.path.join(os.path.dirname(path), m.group().decode()))
        if old.startswith("..") or m.group().startswith(b"/"):
            return m.group()
        slash = "/" if m.group().endswith(b"/") else ""
        new = map_mention(old + slash).rstrip("/")
        return (os.path.relpath(new, os.path.dirname(map_path(path)) or ".") + slash).encode()

    out = []
    for line in data.split(b"\n"):
        if not any(x in line for x in FOREIGN):
            for old, new in QUOTED:
                line = line.replace(old, new)
            parts = LINK.split(line) if path.endswith(".md") else [line]
            for i, part in enumerate(parts):
                parts[i] = LINK.sub(link, b"](" + part + b")")[2:-1] if i % 2 else \
                    MENTION.sub(mention, part)
            line = b"".join(parts)
        out.append(line)
    return b"\n".join(out)


def rewrite(path, data):
    """The content of an old file with main's paths and names; the number of lines stays."""
    if data is None or is_binary(path, data) or path in HISTORY or path.endswith(RECORDED_EXT):
        return data
    if NEW_FORM.search(data):
        raise PortError(f"{path}: already holds the new names; a second rewrite is not safe")
    data = rewrite_paths(path, IMPORT.sub(rb"\1LeanPdfProof.Spec", data))
    parts = KEEP.split(data)
    for i in range(0, len(parts), 2):
        if path.endswith(".md"):
            parts[i] = PROSE.sub(b"LeanPDF", parts[i])
        for old, new in NAMES:
            parts[i] = parts[i].replace(old, new)
    return b"".join(parts)


# --- git ---------------------------------------------------------------------------------------

ENV = dict(os.environ, GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1",
           GIT_OPTIONAL_LOCKS="0", LC_ALL="C")
DIFF = ["-c", "core.attributesFile=" + os.devnull, "-c", "core.autocrlf=false", "diff",
        "--no-ext-diff", "--no-textconv", "--no-color", "--no-renames", "--src-prefix=a/",
        "--dst-prefix=b/", "--diff-algorithm=myers", "--indent-heuristic",
        "--inter-hunk-context=0", "-U0", "-a"]


def git(root, *args, data=None, ok=(0,)):
    r = subprocess.run(["git", "-C", str(root), *args], input=data, env=ENV,
                       stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode not in ok:
        raise PortError(f"git {args[0]} failed: {r.stderr.decode(errors='replace').strip()}")
    return r.stdout


File = namedtuple("File", "mode blob")


def tree(root, commit):
    out = {}
    for entry in git(root, "ls-tree", "-rz", "--full-tree", commit).split(b"\0"):
        if entry:
            meta, path = entry.split(b"\t", 1)
            mode, _, blob = meta.decode().split()
            out[path.decode()] = File(mode, blob)
    return out


def read_blobs(root, blobs):
    blobs = sorted(set(blobs))
    out = git(root, "cat-file", "--batch", data="".join(b + "\n" for b in blobs).encode())
    found, i = {}, 0
    for blob in blobs:
        j = out.index(b"\n", i)
        size = int(out[i:j].split()[2])
        found[blob] = out[j + 1:j + 1 + size]
        i = j + size + 2
    return found


Range = namedtuple("Range", "a an b bn")  # 0-based starts and lengths on both sides
AT = re.compile(rb"@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@")


def diff_many(pairs):
    """{key: (old bytes, new bytes)} -> {key: [Range]}, by one git call."""
    out = {key: [] for key in pairs}
    keys = [k for k, (a, b) in pairs.items() if a != b]
    if not keys:
        return out
    with tempfile.TemporaryDirectory(prefix="port13-") as tmp:
        for side in (0, 1):
            d = Path(tmp, "ab"[side])
            d.mkdir()
            for n, key in enumerate(keys):
                (d / str(n)).write_bytes(pairs[key][side])
        text = git(tmp, *DIFF, "--no-index", "a", "b", ok=(0, 1))
    here = None
    for line in text.split(b"\n"):  # content lines start with + - or \, so these are headers
        if line.startswith(b"diff --git "):
            here = out[keys[int(line.rsplit(b"/", 1)[1])]]
        elif line.startswith(b"@@ "):
            a, an, b, bn = (1 if x is None else int(x) for x in AT.match(line).groups())
            here.append(Range(a - (an > 0), an, b - (bn > 0), bn))
    return out


def lines_of(data):
    lines = data.split(b"\n")
    return lines if lines[-1] else lines[:-1]


# --- the old branch, file by file --------------------------------------------------------------

Hunk = namedtuple("Hunk", "id kind r")  # kind: text, new, deleted, binary, mode


class Change:
    """One path the old branch changed: contents are mapped and renamed; None = absent."""

    def __init__(self, path, base, old, main):
        self.path, self.new = path, map_path(path)
        self.base_mode, self.old_mode = base and base.mode, old and old.mode
        self.main_mode = main and main.mode
        self.base = self.theirs = self.main = None
        self.hunks = []
        self.overlaps = {}  # index of a hunk -> the main ranges it meets

    @property
    def binary(self):
        return any(d is not None and is_binary(self.path, d)
                   for d in (self.base, self.theirs, self.main))

    @property
    def cls(self):
        if self.base is None:
            return "new" if self.main is None else "both created"
        if self.theirs is None:
            return "deleted by the branch"
        if self.main is None:
            return "gone on main"
        return "branch only" if self.main == self.base else "both changed"


def hunk_id(path, removed, added, seen):
    """From the unmapped texts of two fixed commits, so no rule of this tool can change it."""
    h = hashlib.sha256()
    for part in (path.encode(), b"\n".join(removed), b"\n".join(added)):
        h.update(b"%d:" % len(part) + part)
    seen[h.digest()] += 1
    h.update(b"#%d" % seen[h.digest()])
    return h.hexdigest()[:10]


def load(root):
    """Every change of the old branch, sorted by old path."""
    for commit in (BASE, OLD, MAIN):
        git(root, "cat-file", "-e", commit + "^{commit}")
    base, old, main = (tree(root, c) for c in (BASE, OLD, MAIN))
    paths = sorted(p for p in set(base) | set(old) if base.get(p) != old.get(p))
    changes = [Change(p, base.get(p), old.get(p), main.get(map_path(p))) for p in paths]
    places = Counter(c.new for c in changes)
    clash = [p for p, n in places.items() if n > 1]
    if clash:
        raise PortError(f"two old paths land on {clash[0]}")
    files = [t.get(p) for c in changes for t, p in ((base, c.path), (old, c.path), (main, c.new))]
    blobs = read_blobs(root, [f.blob for f in files if f])
    raw = {}
    for i, c in enumerate(changes):
        b, o, m = (f and blobs[f.blob] for f in files[3 * i:3 * i + 3])
        raw[c.path] = (b, o)
        c.base, c.theirs, c.main = rewrite(c.path, b), rewrite(c.path, o), m
    text = {c.path: raw[c.path] for c in changes
            if None not in raw[c.path] and not c.binary}
    ranges = diff_many(text)
    seen, ids = Counter(), set()
    for c in changes:
        b, o = raw[c.path]
        if c.path in text:
            bl, ol = lines_of(b), lines_of(o)
            c.hunks = [Hunk(hunk_id(c.path, bl[r.a:r.a + r.an], ol[r.b:r.b + r.bn], seen),
                            "text", r) for r in ranges[c.path]]
        elif b != o:
            kind = "new" if b is None else "deleted" if o is None else "binary"
            c.hunks = [Hunk(hunk_id(c.path, [b or b""], [o or b""], seen), kind, None)]
        if None not in (b, o) and c.base_mode != c.old_mode:
            c.hunks.append(Hunk(hunk_id(c.path, [c.base_mode.encode()], [c.old_mode.encode()],
                                        seen), "mode", None))
        ids.update(h.id for h in c.hunks)
    if len(ids) != sum(len(c.hunks) for c in changes):
        raise PortError("two hunks have the same id; lengthen hunk_id")
    both = {c.path: (c.base, c.main) for c in changes if c.cls == "both changed" and not c.binary}
    for path, theirs in diff_many(both).items():
        c = next(x for x in changes if x.path == path)
        for i, h in enumerate(c.hunks):
            if h.kind == "text":
                hit = [m for m in theirs if meets(h.r, m)]
                if hit:
                    c.overlaps[i] = hit
    return changes


def meets(x, y):
    """Two edits of the base meet when they share a line or touch, as in `git merge-file`."""
    return x.a <= y.a + y.an and y.a <= x.a + x.an


def select(changes, args):
    """The changes an argument names: an old path, a new path, or a directory of either."""
    picked = {}
    for arg in args:
        a = os.path.normpath(arg)
        hit = [c for c in changes if a in (c.path, c.new)
               or c.path.startswith(a + "/") or c.new.startswith(a + "/")]
        if not hit:
            raise PortError(f"{arg}: the old branch changed no such path")
        picked.update((c.path, c) for c in hit)
    return [picked[p] for p in sorted(picked)]


# --- check ---------------------------------------------------------------------------------------

def recorded_renames(root, base):
    """Where git's own rename records between the merge base and main take each base path."""
    log = git(root, "log", "--topo-order", "--reverse", "--format=", "--diff-filter=R", "-M30%",
              "-l0", "--name-status", "-z", f"{BASE}..{MAIN}").split(b"\0")
    now = {p: p for p in base}
    where = defaultdict(set)
    for p in base:
        where[p].add(p)
    i = 0
    while i + 2 < len(log):
        if not re.fullmatch(rb"\n?R\d+", log[i]):
            i += 1
            continue
        src, dst = log[i + 1].decode(), log[i + 2].decode()
        for p in where.pop(src, ()):
            now[p] = dst
            where[dst].add(p)
        i += 3
    return now


def cmd_check(root, _args):
    base, main = tree(root, BASE), tree(root, MAIN)
    miss = [p for p in sorted(base) if map_path(p) not in main]
    twice = [q for q, n in Counter(map(map_path, base)).items() if n > 1]
    print(f"{len(base)} files of {BASE}: {len(base) - len(miss)} land on a file of {MAIN}, "
          f"{len(miss)} do not")
    now = recorded_renames(root, base)
    for p in miss:
        why = "expected: logo provenance" if p in LOGO else "UNEXPECTED"
        real = now[p] if now[p] in main else "no file git knows"
        print(f"  {p} -> {map_path(p)}: absent ({why}); on main it is {real}")
    for q in twice:
        print(f"  UNEXPECTED: two files land on {q}")
    agree = sum(now[p] == map_path(p) for p in base)
    differ = [p for p in sorted(base) if now[p] != map_path(p) and p not in miss]
    wrong = [p for p in differ if now[p] in main]
    print(f"git's rename records: {agree} agree, {len(wrong)} disagree, "
          f"{len(differ) - len(wrong)} end at a path main does not have")
    for p in differ:
        print(f"  {p} -> {map_path(p)}; git's records end at {now[p]}")
    good = set(miss) == LOGO and not twice and not wrong
    print("check: OK" if good else "check: FAILED")
    return 0 if good else 1


# --- merge ---------------------------------------------------------------------------------------

def merge_text(ours, base, theirs, labels, diff3=False):
    """(result, number of conflicts) of `git merge-file`, byte for byte."""
    with tempfile.TemporaryDirectory(prefix="port13-") as tmp:
        for name, data in (("ours", ours), ("base", base), ("theirs", theirs)):
            Path(tmp, name).write_bytes(data)
        cmd = ["git", "merge-file", "-p", *(["--diff3"] if diff3 else [])]
        for label in labels:
            cmd += ["-L", label]
        r = subprocess.run(cmd + ["ours", "base", "theirs"], cwd=tmp, env=ENV,
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if r.returncode > 127:
        raise PortError("git merge-file: " + r.stderr.decode(errors="replace").strip())
    marker = b"<<<<<<< " + labels[0].encode()
    # The exit code stops at 127; the markers do not.
    return r.stdout, max(r.returncode, sum(x.rstrip(b"\r") == marker
                                           for x in r.stdout.split(b"\n")))


def labels_of(c):
    return f"main: {c.new}", f"merge base {BASE}: {c.path}", f"phase13 {OLD}: {c.path}"


def is_exec(mode):
    return mode == "100755"


def write_file(target, data, executable):
    """Replace a file in one step, keeping its mode apart from the executable bit asked for."""
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.exists():
        mode = stat.S_IMODE(target.stat().st_mode)
    else:
        mask = os.umask(0)
        os.umask(mask)
        mode = 0o666 & ~mask
    if executable is not None:
        mode = (mode | (mode & 0o444) >> 2) if executable else mode & ~0o111
    fd, tmp = tempfile.mkstemp(prefix=".port13-", dir=target.parent)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.chmod(tmp, mode)
        os.replace(tmp, target)
    except BaseException:
        os.unlink(tmp)
        raise


STALE = re.compile(  # what the path rewrite cannot settle: other spellings, lookups of the root
    rb"(?<![\w-])(?<!LEAN/)(?<!TEST/)(?<!TOOLS/)(?<!NATIVE/)(?<!DOC/)"
    rb"(?:Tests|scripts|docs|macos|apps|packaging|corpus|assets|examples)/[\w.$*{-]"
    rb"|[\"'](?:Tests|scripts|docs|macos|apps|packaging|corpus|assets|examples)[\"']"
    rb"|\bdirname\b|parents\[|\$\w+/\.\.|\"\)/\.\.")


def stale_lines(c, result):
    """Lines the branch brought that may still depend on the old layout (a hint, not a proof)."""
    if c.path in HISTORY or is_binary(c.path, result):
        return []
    known = set(lines_of(c.main or b"")) | set(lines_of(c.base or b""))
    return [n for n, x in enumerate(lines_of(result), 1)
            if x not in known and STALE.search(x) and not CONFLICT.match(x)]


def plan_merge(c, ours, diff3):
    """(what happened, bytes to write or None, needs a decision)."""
    if c.theirs is None:
        if ours is None:
            return "already deleted", None, False
        same = "main's file equals the base" if ours == c.base else "main changed it"
        return f"the branch DELETED it; kept ({same}): decide by hand", None, True
    if ours is None:
        if c.base is not None:
            return "GONE on main, changed by the branch: decide by hand", None, True
        return "new file", c.theirs, False
    if ours == c.theirs:
        return "already equal to the old tip", None, False
    if c.base is not None and ours == c.base:
        return "taken whole: main's file equals the base", c.theirs, False
    if c.binary or is_binary(c.path, ours):
        return "BINARY conflict, not written: decide by hand", None, True
    result, n = merge_text(ours, c.base or b"", c.theirs, labels_of(c), diff3)
    if n:
        kind = "created on both sides, " if c.base is None else ""
        return f"{kind}{n} CONFLICT{'S' if n > 1 else ''}", result, True
    if result == ours:
        return "nothing left to merge", None, False
    return "merged clean", result, False


def cmd_merge(root, args):
    changes = select(load(root), args.paths)
    todo, refused = [], []
    for c in changes:
        target = root / c.new
        inside = target.parent.resolve().is_relative_to(root)
        if target.is_symlink() or not inside or (target.exists() and not target.is_file()):
            raise PortError(f"{c.new}: not a regular file of the checkout")
        status = git(root, "status", "--porcelain", "--ignored", "-uall", "--",
                     ":(literal)" + c.new)
        if status and not args.force:
            refused.append(c.new)
        todo.append((c, target, target.read_bytes() if target.exists() else None))
    if refused and not args.dry_run:
        for p in refused:
            print(f"{p}: uncommitted changes")
        raise PortError("refused, nothing written: commit these files or use --force")
    open_ = 0
    for c, target, ours in todo:
        what, result, decide = plan_merge(c, ours, args.diff3)
        open_ += decide
        extra = []
        want = None  # the executable bit: only what the branch itself set
        if c.theirs is not None and (c.base is None or c.base_mode != c.old_mode):
            want = is_exec(c.old_mode)
        gone = c.theirs is None or ours is None and result is None
        if want is not None and not gone and (
                ours is None and want or ours is not None
                and want != bool(target.stat().st_mode & 0o100)):
            extra.append("mode +x" if want else "mode -x")
            result = ours if result is None else result
        if result is not None:
            if b"\r\n" in result:
                extra.append("has CRLF lines")
            stale = stale_lines(c, result)
            if stale:
                shown = ", ".join(map(str, stale[:8])) + (", ..." if len(stale) > 8 else "")
                extra.append(f"{len(stale)} lines to check for old paths: {shown}")
            if not args.dry_run:
                write_file(target, result, want)
        print(f"{c.new}: {what}" + "".join(f"; {x}" for x in extra))
    print(f"merge: {len(todo)} files, {open_} need work by hand"
          + (" (dry run, nothing written)" if args.dry_run else ""))
    return 1 if open_ else 0


# --- account -----------------------------------------------------------------------------------

Entry = namedtuple("Entry", "ids state row reason")  # ids: a tuple of ids, or ("*",)


def split_doc(root):
    """(text before the table, table text, text after), or None when there is no document."""
    path = root / DOC
    if not path.exists():
        return None
    text = path.read_bytes().decode()
    if text.count(BEGIN) != 1 or text.count(END) != 1 or text.index(END) < text.index(BEGIN):
        raise PortError(f"{DOC}: needs exactly one {BEGIN} and one {END}, in this order")
    head, rest = text.split(BEGIN)
    body, tail = rest.split(END)
    return head, body, tail


TABLE_HEAD = ["| Old path | Hunks | State | Row | Reason |", "|---|---|---|---|---|"]


def read_entries(root, changes):
    """{old path or directory/**: [Entry]}, checked against the hunks that exist."""
    doc = split_doc(root)
    by_path = {c.path: c for c in changes}
    out = defaultdict(list)
    if doc is None:
        return out
    first = doc[0].count("\n") + 1
    for n, line in enumerate(doc[1].split("\n"), first):
        if not line.strip() or line in TABLE_HEAD:
            continue

        def bad(why):
            raise PortError(f"{DOC}:{n}: {why}")

        cells = [x.strip().replace("\\|", "|") for x in re.split(r"(?<!\\)\|", line.strip())]
        if len(cells) != 7 or cells[0] or cells[6]:
            bad("needs five cells: path, hunks, state, row, reason")
        path, ids, state, row, reason = cells[1:6]
        path = path.strip("`")
        ids = tuple(ids.split())
        if state not in STATES + ("open",):
            bad(f"state {state!r} is not one of {', '.join(STATES)}, open")
        if not row:
            bad("the row that decided is missing")
        if state in ("superseded", "dropped", "open") and not reason:
            bad(f"{state} needs a reason")
        if path.endswith("/**"):
            if ids != ("*",):
                bad("a directory takes * only")
            if not any(p.startswith(path[:-2]) for p in by_path):
                bad(f"the old branch changed nothing under {path[:-2]}")
        elif path not in by_path:
            bad(f"{path} is not a path the old branch changed")
        elif ids != ("*",):
            unknown = set(ids) - {h.id for h in by_path[path].hunks}
            if unknown or not ids:
                bad(f"no such hunk: {' '.join(sorted(unknown)) or '(empty)'}")
        if set(ids) & {i for e in out[path] for i in e.ids} or len(set(ids)) != len(ids):
            bad("the same hunks are recorded twice")
        out[path].append(Entry(ids, state, row, reason))
    return out


def entries_text(entries):
    lines = list(TABLE_HEAD)
    for path in sorted(entries):
        for e in sorted(entries[path], key=lambda e: (e.ids == ("*",), e.state, e.row, e.ids)):
            reason = re.sub(r"(?<!\\)\|", r"\\|", e.reason)
            lines.append(f"| `{path}` | {' '.join(e.ids)} | {e.state} | {e.row} | {reason} |")
    return "\n" + "\n".join(lines) + "\n"


def entry_for(entries, path, hid):
    """The entry that decides a hunk: its id, else the file's *, else the nearest directory's."""
    for e in entries.get(path, ()):
        if hid in e.ids:
            return e
    for e in entries.get(path, ()):
        if e.ids == ("*",):
            return e
    parts = path.split("/")[:-1]
    while parts:
        for e in entries.get("/".join(parts) + "/**", ()):
            return e
        parts.pop()
    return None


CONFLICT = re.compile(rb"^(<<<<<<< main: |\|\|\|\|\|\|\| merge base |=======\r?$|>>>>>>> phase13 )")


def ours_only(data):
    """(the file with every conflict of `merge` read as main's side, number of conflicts)."""
    out, side, n = [], None, 0
    for line in data.split(b"\n"):
        m = CONFLICT.match(line)
        key = m and m.group(1)[:1]
        if key == b"<":
            side, n = "ours", n + 1
        elif side and key == b"|":
            side = "base"
        elif side and key == b"=":
            side = "theirs"
        elif side and key == b">":
            side = None
        elif side in (None, "ours"):
            out.append(line)
    return b"\n".join(out), n


def weight(line):
    return len(re.findall(rb"\w", line))


def detect(c, h, ranges, current):
    """Whether a text hunk is in `current`: "taken", "unsure" or "open".

    `ranges` is the diff from the old tip's file to the current one.  A hunk is taken when its
    new lines are there in one piece at the place the diff aligns them, next to the old tip's
    neighbouring lines, and none of the lines it replaced is left beside them.
    """
    r = h.r
    shift, gone = 0, []
    end = r.b + r.bn
    before_ok = after_ok = True  # the neighbours in the old tip are the neighbours here too
    around = []
    for x in ranges:
        if x.an and x.a < end and x.a + x.an > r.b:
            gone.append(x)
        elif not x.an and r.b < x.a < end:
            gone.append(x)
        elif x.a <= r.b and x.a + x.an == r.b:
            before_ok = False
            around += current[x.b:x.b + x.bn]
        elif x.a == end:
            after_ok = False
            around += current[x.b:x.b + x.bn]
        if x.a + x.an <= r.b:
            shift += x.bn - x.an
    if gone:
        return "open"
    removed = {x for x in lines_of(c.base)[r.a:r.a + r.an] if x.strip()}
    if removed & set(around):
        return "open" if not r.bn else "unsure"
    if before_ok and after_ok:
        return "taken"
    heavy = [x for x in lines_of(c.theirs)[r.b:end] if weight(x) >= 8]
    if len(heavy) >= 3 or heavy and (before_ok or after_ok):
        return "taken"
    return "unsure"


def detect_all(changes, contents):
    """{hunk id: (state, note)} from the tree alone; contents: {old path: (bytes, is exec)}."""
    out, pairs, conflicts = {}, {}, {}
    for c in changes:
        now = contents[c.path][0]
        if now is not None and c.theirs is not None and not c.binary:
            clean, conflicts[c.path] = ours_only(now)
            pairs[c.path] = (c.theirs, clean)
    diffs = diff_many(pairs)
    for c in changes:
        now, executable = contents[c.path]
        current = lines_of(pairs[c.path][1]) if c.path in pairs else None
        for h in c.hunks:
            note = ""
            if h.kind == "deleted":
                state = "taken" if now is None else "open"
            elif now is None:
                state = "open"
            elif h.kind == "mode":
                state = "taken" if executable == is_exec(c.old_mode) else "open"
            elif h.kind in ("new", "binary"):
                state = "taken" if now == c.theirs else "open"
                if state == "open" and h.kind == "new":
                    state, note = "unsure", "a file is there and differs from the old tip's"
                elif h.kind == "new" and executable != is_exec(c.old_mode):
                    note = "the executable bit differs"
            else:
                state = detect(c, h, diffs[c.path], current)
                if state == "unsure":
                    note = "the new text is there; its place or the removed text is not certain"
            if state != "taken" and conflicts.get(c.path):
                note = f"{conflicts[c.path]} conflicts unresolved in the file"
            out[h.id] = (state, note)
    return out


def worktree(root, changes):
    out = {}
    for c in changes:
        p = root / c.new
        here = p.is_file()
        out[c.path] = (p.read_bytes() if here else None,
                       here and bool(p.stat().st_mode & 0o100))
    return out


def tree_states(root, changes):
    """The automatic state of every hunk, without the claims that cannot be trusted."""
    now = detect_all(changes, worktree(root, changes))
    start = detect_all(changes, {c.path: (c.main, is_exec(c.main_mode)) for c in changes})
    # A hunk that looks taken in the file it was cut from proves nothing by being found.
    blind = detect_all(changes, {c.path: (c.base, is_exec(c.base_mode)) for c in changes})
    out = {}
    for hid, (state, note) in now.items():
        if state == "taken" and blind[hid][0] == "taken":
            state, note = "unsure", "cannot be told from the merge base's own text"
        elif state == "taken" and start[hid][0] == "taken":
            note = f"already on main at {MAIN}" + (f"; {note}" if note else "")
        out[hid] = (state, note)
    return out


def account(root, changes, entries):
    """[(change, hunk, state, note)] with the recorded decisions applied."""
    auto = tree_states(root, changes)
    rows = []
    for c in changes:
        conflicts = ours_only((root / c.new).read_bytes())[1] if (root / c.new).is_file() else 0
        for h in c.hunks:
            found, note = auto[h.id]
            e = entry_for(entries, c.path, h.id)
            # A * leaves the hunks the tree shows as taken alone; an id always decides.
            if e and (h.id in e.ids or found != "taken"):
                state = e.state
                how = "left open" if state == "open" else "recorded"
                note = f"{how} by {e.row}" + (f": {e.reason}" if e.reason else "")
                if conflicts:
                    state, note = "open", f"{note}; but the file still has conflict markers"
                elif e.state == "dropped" and found == "taken":
                    note += "; NOTE: the tree has its text"
            elif found == "taken":
                state, note = "taken", "found in the tree" + (f"; {note}" if note else "")
            else:
                state = "open"
                note = f"unsure: {note}" if found == "unsure" else note
            rows.append((c, h, state, note))
    return rows


def spec_hint(root, c, h):
    """MODELS files that hold the hunk's new text in one piece (Phase 19 moved definitions)."""
    if not c.path.startswith("SafePdf/Spec/") or h.kind != "text" or not h.r.bn:
        return ""
    block = lines_of(c.theirs)[h.r.b:h.r.b + h.r.bn]
    if not any(weight(x) >= 8 for x in block):
        return ""
    needle = b"\n" + b"\n".join(block) + b"\n"
    hit = [p.relative_to(root).as_posix() for p in sorted((root / MODELS).glob("**/*.lean"))
           if needle in b"\n" + p.read_bytes()]
    return f"; its text is in {', '.join(hit)}" if hit else ""


def where(h):
    if h.kind != "text":
        return h.kind
    r = h.r
    return f"base {span(r.a, r.an)} -> old tip {span(r.b, r.bn)}"


def span(start, n):
    """1-based lines; an empty range is shown as the line it comes after."""
    if n == 0:
        return f"after {start}"
    return str(start + 1) if n == 1 else f"{start + 1}-{start + n}"


def cmd_account(root, args):
    changes = load(root)
    entries = read_entries(root, changes)
    if args.record and args.set:
        raise PortError("--record and --set are two different calls")
    if args.record or args.set:
        if not args.row or not re.fullmatch(r"[\w.]+", args.row):
            raise PortError("--row is needed, e.g. --row 29.4")
        if split_doc(root) is None:
            raise PortError(f"{DOC} does not exist: run `report` first")
        (record_taken if args.record else record_state)(root, changes, entries, args)
        head, _, tail = split_doc(root)
        text = head + BEGIN + entries_text({p: e for p, e in entries.items() if e}) + END + tail
        write_file(root / DOC, text.encode(), None)
        read_entries(root, changes)
        return 0
    rows = account(root, changes, entries)
    chosen = {c.path for c in select(changes, args.paths)} if args.paths else None
    if chosen is not None:
        rows = [x for x in rows if x[0].path in chosen]
    if args.list or args.paths:
        last = None
        for c, h, state, note in rows:
            if c is not last:
                print(f"{c.path} -> {c.new} ({c.cls})")
                last = c
            hint = spec_hint(root, c, h) if state == "open" else ""
            tail = (f" ({note}{hint})" if note else f" ({hint[2:]})" if hint else "")
            print(f"  {h.id} {state:<10} {where(h)}{tail}")
    total = Counter(state for _, _, state, _ in rows)
    unsure = sum(s == "open" and n.startswith("unsure") for _, _, s, n in rows)
    said = sum(s == "open" and n.startswith("left open") for _, _, s, n in rows)
    early = sum(f"already on main at {MAIN}" in n for _, _, _, n in rows)
    print(f"{len(rows)} hunks in {len({c.path for c, *_ in rows})} files")
    for state in STATES + ("open",):
        extra = ""
        if state == "taken" and total[state]:
            seen = sum(s == state and n.startswith("found") for _, _, s, n in rows)
            extra = (f" ({seen} found in the tree, of which {early} already on main at {MAIN}; "
                     f"{total[state] - seen} recorded)")
        elif state == "open" and (unsure or said):
            extra = "; ".join([f"{said} with a recorded reason"] * bool(said) + [
                f"{unsure} unsure: part of the evidence is there, look and record"] * bool(unsure))
            extra = f" ({extra})"
        print(f"  {state:<10} {total[state]:>5}{extra}")
    return 1 if args.strict and total["open"] else 0


def drop_ids(entries, path, ids):
    kept = [e._replace(ids=tuple(i for i in e.ids if i not in ids)) for e in entries[path]]
    entries[path] = [e for e in kept if e.ids]


def add_ids(entries, path, ids, state, row, reason):
    drop_ids(entries, path, ids)
    for i, e in enumerate(entries[path]):
        if (e.state, e.row, e.reason) == (state, row, reason) and e.ids != ("*",) != ids:
            entries[path][i] = e._replace(ids=e.ids + ids)
            return
    entries[path].append(Entry(ids, state, row, reason))


def record_taken(root, changes, entries, args):
    chosen = {c.path for c in (select(changes, args.paths) if args.paths else changes)}
    found = defaultdict(list)
    for c, h, state, note in account(root, changes, entries):
        if c.path in chosen and state == "taken" and note.startswith("found in the tree"):
            found[c.path].append(h.id)
    for path, ids in found.items():
        add_ids(entries, path, tuple(ids), "taken", args.row, "")
    print(f"recorded {sum(map(len, found.values()))} hunks of {len(found)} files as taken")


def record_state(root, changes, entries, args):
    if args.set in ("superseded", "dropped") and not args.reason:
        raise PortError(f"--set {args.set} needs --reason")
    if "\n" in args.reason:
        raise PortError("the reason is one line")
    if not args.paths:
        raise PortError("--set needs at least one PATH[#ID,ID]")
    for arg in args.paths:
        name, _, ids = arg.partition("#")
        name = os.path.normpath(name)
        exact = [c for c in changes if name in (c.path, c.new)]
        if exact:
            c = exact[0]
            path, ids = c.path, tuple(ids.split(",")) if ids else ("*",)
            unknown = set(ids) - {h.id for h in c.hunks} - {"*"}
            if unknown:
                raise PortError(f"{path}: no such hunk: {' '.join(sorted(unknown))}")
        else:
            path, ids = name + "/**", ("*",)
            if not any(c.path.startswith(name + "/") for c in changes):
                raise PortError(f"{arg}: no old path, new path or old directory of that name")
        if args.set == "open" and not args.reason.strip():
            drop_ids(entries, path, ids)
        else:
            add_ids(entries, path, ids, args.set, args.row, args.reason.strip())
        print(f"{path} {' '.join(ids)}: {args.set}")


# --- report ------------------------------------------------------------------------------------

MODELS = "SRC/LEAN/SPECS/MODELS"
AREAS = [("MODELS", MODELS + "/"), ("other SPECS", "SRC/LEAN/SPECS/"),
         ("PROOFS", "SRC/LEAN/PROOFS/"), ("CODE", "SRC/LEAN/CODE/")]


def line_homes(root):
    """{line: set of files} over main's Lean sources in the areas of AREAS."""
    files = {p: f for p, f in tree(root, MAIN).items()
             if p.endswith(".lean") and any(p.startswith(a) for _, a in AREAS)}
    blobs = read_blobs(root, [f.blob for f in files.values()])
    homes = defaultdict(set)
    for path, f in files.items():
        for line in lines_of(blobs[f.blob]):
            if line.strip():
                homes[line].add(path)
    return homes


def moved_lines(c, homes):
    """Where main has the lines the branch replaces: (Counter by area, {(area, file): n})."""
    own, base = Counter(), lines_of(c.base)
    here, files = set(lines_of(c.main)), Counter()
    for h in c.hunks:
        for line in base[h.r.a:h.r.a + h.r.an] if h.kind == "text" else ():
            if not line.strip():
                continue
            if line in here:
                own["same file"] += 1
                continue
            for area, prefix in AREAS:
                hit = sorted(p for p in homes.get(line, ()) if p.startswith(prefix))
                if hit and weight(line) >= 8:
                    own[area] += 1
                    files[area, hit[0] if len(hit) == 1 else f"{len(hit)} files"] += 1
                    break
            else:
                own["nowhere"] += 1
    return own, files


def table(head, rows):
    return ["| " + " | ".join(head) + " |", "|" + "---|" * len(head),
            *("| " + " | ".join(map(str, r)) + " |" for r in rows), ""]


def plus_minus(c):
    if c.binary:
        return "binary"
    if c.base is None:
        return f"+{len(lines_of(c.theirs))}"
    if c.theirs is None:
        return f"-{len(lines_of(c.base))}"
    rs = [h.r for h in c.hunks if h.kind == "text"]
    return f"+{sum(r.bn for r in rs)} -{sum(r.an for r in rs)}"


def measured(changes):
    n = Counter(c.cls for c in changes)
    both = [c for c in changes if c.cls == "both changed"]
    n["changed paths"] = len(changes)
    n["both changed, overlap"] = sum(bool(c.overlaps) for c in both)
    n["both changed, no overlap"] = len(both) - n["both changed, overlap"]
    n["overlapping hunks"] = sum(len(c.overlaps) for c in both)
    n["hunks in both-changed files"] = sum(len(c.hunks) for c in both)
    return n


def build_report(root):
    """The generated parts of the document: (before the table, after it)."""
    changes = load(root)
    homes = line_homes(root)
    n = measured(changes)
    hunks = sum(len(c.hunks) for c in changes)
    conflicts = {}
    for c in changes:
        if c.cls in ("both changed", "both created"):
            conflicts[c.path] = merge_text(c.main, c.base or b"", c.theirs, labels_of(c))[1]
    out = [PREAMBLE.format(base=BASE, old=OLD, main=MAIN)]
    out += ["## Totals", ""]
    out += table(["What", "Plan", "Measured", "Difference"],
                 [(name, want, n[name], f"{n[name] - want:+d}" if n[name] != want else "none")
                  for name, want in PLAN])
    out += [DIFFERENCES]
    out += [f"The branch has {hunks} hunks in all: {n['hunks in both-changed files']} in "
            "both-changed files, "
            + ", ".join(f"{sum(len(c.hunks) for c in changes if c.cls == k)} in {name} files"
                        for k, name in (("branch only", "branch-only"), ("new", "new"),
                                        ("both created", "both-created"),
                                        ("deleted by the branch", "deleted"))
                        ) + ". A new, deleted or binary file is one hunk. "
            f"Merging everything on `{MAIN}` leaves {sum(conflicts.values())} conflicts in "
            f"{sum(v > 0 for v in conflicts.values())} files.", ""]
    before = "\n".join(out) + "\n" + ACCOUNT

    out = ["", ""]
    for cls, text in CLASSES:
        rows = []
        for c in (x for x in changes if x.cls == cls):
            row = [f"`{c.path}`", f"`{c.new}`", plus_minus(c)]
            if cls in ("both changed", "branch only"):
                row.append(len(c.hunks))
            if cls == "both changed":
                row.append(len(c.overlaps) or "")
            if cls in ("both changed", "both created"):
                row.append(conflicts[c.path] or "")
            rows.append(row)
        head = ["Old path", "Path on main", "Lines"]
        head += ["Hunks"] if cls in ("both changed", "branch only") else []
        head += ["Overlapping"] if cls == "both changed" else []
        head += ["Conflicts"] if cls in ("both changed", "both created") else []
        out += [f"## {cls.capitalize()} ({n[cls]})", "", text, ""] + table(head, rows)

    out += ["## Where the replaced lines live now", "", WHERE, ""]
    names = ["same file"] + [a for a, _ in AREAS] + ["nowhere"]
    rows, detail = [], []
    for c in changes:
        if c.cls != "both changed" or c.binary or not c.path.endswith(".lean"):
            continue
        own, files = moved_lines(c, homes)
        if sum(own.values()) > own["same file"]:
            rows.append([f"`{c.path}`"] + [own[k] or "" for k in names])
            detail += [(f"`{c.path}`", area, f"`{f}`" if "/" in f else f, k)
                       for (area, f), k in sorted(files.items())]
    out += table(["Old path"] + names, rows)
    out += table(["Old path", "Area", "File on main", "Lines"], detail)

    out += ["## Overlapping hunks", "", OVERLAPS, ""]
    for c in changes:
        if c.overlaps:
            out += [f"### `{c.path}`", ""]
            out += table(["Hunk", "Merge base", "Old tip", "Main's edits: base -> main"],
                         [(f"`{c.hunks[i].id}`", span(c.hunks[i].r.a, c.hunks[i].r.an),
                           span(c.hunks[i].r.b, c.hunks[i].r.bn),
                           "; ".join(f"{span(m.a, m.an)} -> {span(m.b, m.bn)}" for m in ms))
                          for i, ms in sorted(c.overlaps.items())])
    return before, "\n".join(out).rstrip("\n") + "\n"


def cmd_report(root, args):
    doc = split_doc(root)
    entries = read_entries(root, load(root))
    before, after = build_report(root)
    text = before + BEGIN + (doc[1] if doc else entries_text(entries)) + END + after
    if args.check:
        same = doc is not None and (root / DOC).read_bytes() == text.encode()
        print(f"{DOC}: " + ("up to date" if same else "DIFFERS from what `report` writes"))
        return 0 if same else 1
    write_file(root / DOC, text.encode(), None)
    print(f"wrote {DOC}")
    return 0


PREAMBLE = """\
# Porting the old hardening branch

Generated by `SRC/TOOLS/port13.py report` (Phase 29, task 29.2; ledger decision D31 (2)). Do not
edit it, except the table under "Account", which `report` keeps as it is.

The old branch `phase-13-hardening-ii` was cut before Phase 19 moved the tree and Phase 23 renamed
it. The tool compares three commits, with paths mapped and names rewritten on the first two:

* the merge base `{base}`;
* the old tip `{old}`;
* main at the start of the phase, `{main}`. The numbers here are against this commit, so they do
  not change while the port lands. `merge` and `account` use the working tree instead.

The rewrite covers names (Phase 23), imports of `Spec` modules, and paths of the old layout in the
text, including relative Markdown links (Phase 19). It never changes the number of lines. Not
rewritten: the two IV domain strings, `legacyNmPrefix`, lines about bib-lean, and whole files that
keep the old names on main too (`progress.md`, the archived records, recorded outputs `*.ours`,
binary and PDF files). It cannot settle everything: a script that looks up the repository root by
its own depth (`dirname "$0"/..`, `parents[2]`) and paths in unusual spellings need a hand edit.
`merge` prints the numbers of such lines as a hint; the list is not complete.
"""

DIFFERENCES = """\
**The class counts agree.** The plan's four classes add up to 282. The 283rd path is
`scripts/capscan.lean`, which the branch deleted; it has its own section below.

**The two hunk counts are 18 lower than the plan's; the cause is not established.** The script of
the plan was not kept. What was tried: git's four diff algorithms, GNU `diff` and Python's
`difflib` give 1,363 to 1,386 hunks and 219 to 221 overlapping ones on these 108 files, and none
gives the plan's 1,396 or 239. The number of hunks does not depend on the rewriting: `git diff -U0`
on the unmapped commits gives the same number. The 61 files with overlaps agree only when edits
that touch count as overlapping, so that is the definition used here.
"""

ACCOUNT = """\
## Account

`python3 -I SRC/TOOLS/port13.py account` gives the state of every hunk: taken, resolved (a
conflict settled by hand), superseded, dropped, or open. With `--strict` it fails while one is open.

* **A hunk's id** is a hash of its old path and its old and new text in the two old commits, with
  a counter for equal ones. It does not depend on the rewrite rules, on main, or on line numbers.
* **Found in the tree.** A hunk counts as taken without an entry when its new text is in the
  working file in one piece, where the diff against the old tip aligns it, beside at least one of
  the old tip's neighbouring lines (or with three substantial lines of its own), and the lines it
  replaced are not left next to it. A new or binary file must be equal byte for byte. When only
  part of this holds, the hunk stays open and is marked unsure. A hunk that would pass this test
  in the merge base itself is always unsure. Text on the branch's side of a conflict marker does
  not count.
* **Limits.** "Found" says that the text is there, not that the file builds or that the hunk still
  means the same. A hunk adapted by hand, or applied in another file such as `MODELS`, is not
  found and needs an entry. For `Spec` files, `account PATH` names a `MODELS` file that has the
  text.
* **Entries** are the rows of the table below: the old path, the hunk ids (or `*` for the hunks of
  the file that are not found and have no entry of their own), the state, the task row that
  decided, and a reason. Superseded, dropped and open need a reason; an open entry only says why the
  hunk is still undecided, and the hunk goes on counting as open. A path may be `directory/**` with
  `*`. An entry with ids wins over `*`, a file over a directory. An unknown id, path or state is
  an error. An entry does not count while its file has conflict markers.

* **What the states mean here.** Taken: the text went in as it was; a
  later row may have changed lines of it. Resolved: what the hunk brought is there in another form, by the row named; the reason says where. Superseded: other work does the job,
  by the row named. Dropped: it is not there, on purpose.
* **Who recorded what.** Rows 29.4a, 29.4b, 29.4d and 29.5 recorded their hunks when they landed. The
  hunks of 29.3 and 29.6 to 29.27 were gone through afterwards, by row 29.28, against the tree of
  `0817635`, those of the documents that 29.26 wrote again against `412bcc6`: an entry names the row that did the work, not the one that wrote the entry. A name of today in
  backquotes in such a reason was searched in the tree.

When a row lands, freeze what it took, because later edits to the same lines would make the hunks
open again, and then record the rest:

    python3 -I SRC/TOOLS/port13.py account --record --row 29.4 PATH...
    python3 -I SRC/TOOLS/port13.py account --set resolved --row 29.4 PATH#ID,ID
    python3 -I SRC/TOOLS/port13.py account --set dropped --row 29.4 --reason "why" PATH

"""

CLASSES = [
    ("both changed", "Conflicts are those of `git merge-file` on main at the start of the phase."),
    ("both created", "There is no common base, so `merge` compares the two files whole."),
    ("branch only", "Main's file equals the mapped merge base, so `merge` writes the old tip's "
                    "file with main's names."),
    ("new", "Nothing is at this place on main."),
    ("deleted by the branch", "`merge` never deletes a file; it reports it for a decision."),
]

WHERE = """\
For the Lean files both sides changed: the non-blank lines of the merge base that the branch
replaces or deletes, and where main has the same line. "Nowhere" means that main changed or
removed the line, or that it is too short to look for in other files (under eight letters and
digits). Phase 19 moved the reference definitions from `Spec` to `MODELS`, so a hunk whose lines
are there has to be applied there by hand: `merge` only writes the mapped file."""

OVERLAPS = """\
A hunk overlaps when it shares a line of the merge base with an edit of main, or touches one.
`git merge-file` can still merge some of these, for example when both sides made the same change,
and it reports neighbouring ones as one conflict."""


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    sub = parser.add_subparsers(dest="mode", required=True)
    sub.add_parser("check")
    p = sub.add_parser("report")
    p.add_argument("--check", action="store_true")
    p = sub.add_parser("merge")
    p.add_argument("--dry-run", action="store_true")
    p.add_argument("--force", action="store_true")
    p.add_argument("--diff3", action="store_true", help="also show the base in conflicts")
    p.add_argument("paths", nargs="+", metavar="PATH")
    p = sub.add_parser("account")
    p.add_argument("--strict", action="store_true")
    p.add_argument("--list", action="store_true")
    p.add_argument("--record", action="store_true")
    p.add_argument("--set", choices=STATES + ("open",))
    p.add_argument("--row")
    p.add_argument("--reason", default="")
    p.add_argument("paths", nargs="*", metavar="PATH")
    args = parser.parse_args()
    root = args.root.resolve()
    try:
        return {"check": cmd_check, "report": cmd_report, "merge": cmd_merge,
                "account": cmd_account}[args.mode](root, args)
    except PortError as e:
        print(f"port13: {e}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
