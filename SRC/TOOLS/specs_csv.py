#!/usr/bin/env python3
"""Generate specs.csv from the primary specs in SPECS_FOR_HUMANS.

Run as `python3 -I SRC/TOOLS/specs_csv.py [--gtk] [--output FILE | --check | --selftest]`.
Standard library only.  See SRC/DOC/specs-csv.md for the rules.
"""
import argparse
import csv
import difflib
import io
import re
import subprocess
import sys
from pathlib import Path

SRC = Path(__file__).resolve().parents[1]
REPO_CSV = SRC.parent / "specs.csv"
TREE = Path("LEAN") / "SPECS" / "SPECS_FOR_HUMANS"
# The specs about the lean-gtk viewer, which only a build with -Kgtk=true has (task 30.19). They are never
# in specs.csv; `--gtk` lists them.
GTK_TREE = Path("LEAN") / "SPECS" / "GTK_SPECS_FOR_HUMANS"
HEADER = ["Folder", "Topic", "Spec description", "Lean spec name"]
REQUIRED = ["Privacy & Security", "Stability", "Correctness"]
FIXTURES = SRC / "TEST" / "specs_csv"

PRIMARY = "/--PRIMARY SPEC"
DEF_RE = re.compile(r"^(?:(?:private|protected|noncomputable)\s+)*def\s+(\S+)")
PROP_RE = re.compile(r":\s*Prop\s*$")
NS_RE = re.compile(r"^namespace\s+(\S+)\s*$")
SECTION_RE = re.compile(r"^section(?:\s+(\S+))?\s*$")
END_RE = re.compile(r"^end(?:\s+(\S+))?\s*$")


MARKER = "(primary-spec)"


class SpecError(Exception):
    """A refusal; the message is already in `file:line: message` form."""


def parse_file(path, shown):
    """Return the list of (description, qualified name) in source order."""
    lines = path.read_text(encoding="utf-8").split("\n")
    stack = []  # (kind, name or None); kind is "namespace" or "section"
    specs = []
    i = 0

    def err(n, msg):
        raise SpecError(f"{shown}:{n + 1}: {msg}")

    while i < len(lines):
        line = lines[i]
        text = line.strip()
        m = NS_RE.match(text)
        if m:
            stack.append(("namespace", m.group(1)))
        else:
            m = SECTION_RE.match(text)
            if m:
                stack.append(("section", m.group(1)))
            else:
                m = END_RE.match(text)
                if m and stack:
                    stack.pop()
        if text.startswith("/--"):
            start = i
            primary = line.rstrip() == PRIMARY
            body = []
            first = line.rstrip()[3:] if not primary else ""
            cur = first
            while True:
                if "-/" in cur:
                    body.append(cur.split("-/", 1)[0])
                    break
                body.append(cur)
                i += 1
                if i >= len(lines):
                    if primary:
                        err(start, "unterminated /--PRIMARY SPEC docstring (no closing -/)")
                    return specs
                cur = lines[i]
            if primary:
                desc = " ".join(" ".join(body).split())
                # probe-lean's primary-spec marker (ledger Decisions 19.3) is for the tool, not
                # the reader: drop a trailing "(primary-spec)" from the description.
                if desc.endswith(MARKER):
                    desc = desc[: -len(MARKER)].rstrip()
                if not desc:
                    err(start, "empty /--PRIMARY SPEC docstring")
                j = i + 1
                while j < len(lines) and (not lines[j].strip() or lines[j].strip().startswith("@[")):
                    j += 1
                dm = DEF_RE.match(lines[j].strip()) if j < len(lines) else None
                if not dm:
                    err(start, "/--PRIMARY SPEC is not followed by a `def`")
                header = []
                k = j
                while k < len(lines):
                    h = lines[k]
                    if ":=" in h or re.search(r"\bwhere\b", h):
                        header.append(re.split(r":=|\bwhere\b", h)[0])
                        break
                    header.append(h)
                    k += 1
                else:
                    err(j, f"`def {dm.group(1)}` has no `:=`")
                if not PROP_RE.search(" ".join(header).strip()):
                    err(j, f"`def {dm.group(1)}` is not of type `Prop`")
                ns = [n for kind, n in stack if kind == "namespace"]
                name = ".".join(ns + [dm.group(1)])
                specs.append((desc, name, j))
                i = j
        i += 1
    return specs


def generate(root, required, tree=TREE, seen=None):
    """Return the CSV text for `tree` under `root` (a SRC-like directory). `seen`: the names that are taken."""
    base = root / tree
    shown_base = root.parent
    if not base.is_dir():
        raise SpecError(f"{root.name}/{tree.as_posix()}: directory not found")
    cats = sorted(p.name for p in base.iterdir() if p.is_dir())
    for r in required:
        if r not in cats:
            raise SpecError(f"{root.name}/{tree.as_posix()}/{r}: required category folder is missing")
    order = list(required) + sorted(c for c in cats if c not in required)
    out = io.StringIO()
    w = csv.writer(out, quoting=csv.QUOTE_ALL, lineterminator="\n")
    w.writerow(HEADER)
    seen = {} if seen is None else seen
    for cat in order:
        rows = []
        for f in sorted((base / cat).glob("*.lean")):
            shown = f.relative_to(shown_base).as_posix()
            specs = parse_file(f, shown)
            if not specs:
                continue
            rows.append(["", f.stem, "", ""])
            for desc, name, line in specs:
                if name in seen:
                    raise SpecError(f"{shown}:{line + 1}: duplicate spec name `{name}` (first at {seen[name]})")
                seen[name] = f"{shown}:{line + 1}"
                rows.append(["", "", desc, name])
        if not rows:
            raise SpecError(
                f"{(base / cat).relative_to(shown_base).as_posix()}: category has no /--PRIMARY SPEC specs")
        w.writerow([cat, "", "", ""])
        w.writerows(rows)
    return out.getvalue()


def selftest():
    """Run every fixture under SRC/TEST/specs_csv; return the exit code."""
    ok = bad = 0
    for d in sorted(p for p in FIXTURES.iterdir() if p.is_dir()):
        req_file = d / "required.txt"
        required = (req_file.read_text(encoding="utf-8").splitlines()
                    if req_file.exists() else REQUIRED)
        required = [r for r in required if r]
        exp_csv, exp_err = d / "expected.csv", d / "expected-error.txt"
        try:
            got, err = generate(d / "SRC", required), None
        except SpecError as e:
            got, err = None, str(e) + "\n"
        if exp_csv.exists():
            good = got == exp_csv.read_text(encoding="utf-8")
        else:
            good = err is not None and err == exp_err.read_text(encoding="utf-8")
        if good:
            ok += 1
        else:
            bad += 1
            print(f"FAIL {d.name}: got {got if err is None else err!r}", file=sys.stderr)
    print(f"specs_csv selftest: {ok} passed, {bad} failed")
    return 0 if bad == 0 else 1


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--root", type=Path, default=SRC, help="the SRC directory (default: this repo's)")
    ap.add_argument("--require", help="comma-separated required categories (default: the Guide's three)")
    ap.add_argument("--gtk", action="store_true",
                    help="list the specs about the lean-gtk viewer (GTK_SPECS_FOR_HUMANS) instead; not with --check")
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--output", type=Path, metavar="FILE", help="write the CSV to FILE")
    g.add_argument("--check", action="store_true", help="fail if specs.csv differs")
    g.add_argument("--selftest", action="store_true", help="run the fixtures")
    ap.add_argument("--against", type=Path, default=REPO_CSV, help="file --check compares with")
    a = ap.parse_args()
    if a.gtk and a.check:
        ap.error("--gtk: there is no file to check; the list is printed or written with --output")
    if a.selftest:
        return selftest()
    required = [r for r in a.require.split(",") if r] if a.require is not None else REQUIRED
    try:
        seen = {}
        text = generate(a.root.resolve(), required, seen=seen)
        if a.gtk:  # a name may not be in both lists
            text = generate(a.root.resolve(), [], GTK_TREE, seen)
    except SpecError as e:
        print(e, file=sys.stderr)
        return 1
    if a.check:
        have = a.against.read_text(encoding="utf-8") if a.against.exists() else ""
        if have == text:
            return 0
        sys.stderr.writelines(difflib.unified_diff(
            have.splitlines(True), text.splitlines(True),
            fromfile=str(a.against), tofile="generated"))
        print("specs.csv is stale: run specs_csv.py --output specs.csv", file=sys.stderr)
        return 1
    if a.output:
        with open(a.output, "w", encoding="utf-8", newline="") as f:
            f.write(text)
    else:
        sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
