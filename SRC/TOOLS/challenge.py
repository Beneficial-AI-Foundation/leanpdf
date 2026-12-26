#!/usr/bin/env python3
"""Keep SPEC/ (the Challenge) equal to the primary specs in SPECS_FOR_HUMANS.

Run as `python3 -I SRC/TOOLS/challenge.py [--check | --write | --selftest]`.  Standard library only.

VeriLib certifies the app against SPEC/Challenge.lean: each primary spec as a theorem with `sorry`,
which Lean's Comparator holds against the proved theorem `LeanPdf.Proofs.<name>`.  So SPEC/ repeats the
specs, and all of it follows from SRC/LEAN/SPECS/SPECS_FOR_HUMANS (task 29.28):

  SPEC/Challenge.lean                               one import for each topic, in the order of specs.csv
  SPEC/Challenge/<Category>/<Topic>.lean            the claims: for each primary spec the text of
                                                    specs.csv as docstring and
                                                    `theorem <name> : LeanPdfSpec.<name> := sorry`
  SPEC/Challenge/Definitions/SPECS_FOR_HUMANS/<Category>/<Topic>.lean
                                                    the spec file, byte for byte

In folder names `&` becomes `and` and a space `_`.  --check (the default) builds these files in memory
and compares: a file that differs, is missing or does not belong there fails.  --write writes them; it
deletes nothing and names the files that do not belong.

Not seen: the modules that the copies import (MODELS.*, LeanPdf.*) are the project's own and are not
copied; whether a claim elaborates and has a proof is for Lean and the Comparator.
"""
import argparse
import csv
import difflib
import io
import shutil
import sys
import tempfile
from pathlib import Path

SRC = Path(__file__).resolve().parents[1]
sys.dont_write_bytecode = True
sys.path.insert(0, str(SRC / "TOOLS"))  # -I leaves the script's folder out
import specs_csv  # noqa: E402

FIXTURES = SRC / "TEST" / "challenge"
SPEC_NS, PROOF_NS = "LeanPdfSpec.", "LeanPdf.Proofs"


def topics(src, required):
    """(category, topic, [(description, qualified name)]) in the order of specs.csv."""
    out = []
    for cat, topic, desc, name in list(csv.reader(io.StringIO(specs_csv.generate(src, required))))[1:]:
        if cat:
            category = cat
        elif topic:
            out.append((category, topic, []))
        else:
            out[-1][2].append((desc, name))
    return out


def expected(src, required):
    """The files of SPEC/: path relative to it -> bytes."""
    files, imports = {}, []
    for cat, topic, specs in topics(src, required):
        folder = cat.replace("&", "and").replace(" ", "_")
        copy = f"Definitions/SPECS_FOR_HUMANS/{folder}/{topic}"
        files[f"Challenge/{copy}.lean"] = (src / specs_csv.TREE / cat / f"{topic}.lean").read_bytes()
        text = f"import Challenge.{copy.replace('/', '.')}\n\nnamespace {PROOF_NS}\n\n"
        for desc, name in specs:
            if not name.startswith(SPEC_NS):
                raise specs_csv.SpecError(f"{cat}/{topic}.lean: `{name}` is not in namespace LeanPdfSpec")
            text += f"/-- {desc} -/\ntheorem {name[len(SPEC_NS):]} : {name} := sorry\n\n"
        files[f"Challenge/{folder}/{topic}.lean"] = (text + f"end {PROOF_NS}\n").encode()
        imports.append(f"import Challenge.{folder}.{topic}\n")
    files["Challenge.lean"] = "".join(imports).encode()
    return files


def present(spec):
    """The files under `spec`, without hidden ones (.DS_Store)."""
    return {p.relative_to(spec).as_posix(): p.read_bytes()
            for p in spec.rglob("*") if p.is_file() and not p.name.startswith(".")}


def compare(want, have):
    """(problems, diffs): a line for each file that is wrong, and the differences."""
    problems, diffs = [], []
    for path in sorted(want.keys() | have.keys()):
        if path not in have:
            problems.append(f"SPEC/{path}: missing")
        elif path not in want:
            problems.append(f"SPEC/{path}: no primary spec stands behind this file")
        elif want[path] != have[path]:
            problems.append(f"SPEC/{path}: differs from the specs")
            old, new = (d.decode("utf-8", "replace").splitlines(True) for d in (have[path], want[path]))
            diffs += difflib.unified_diff(old, new, f"SPEC/{path}", "from the specs")
    return problems, diffs


def selftest():
    """Each case under SRC/TEST/challenge is `base` with the case's files laid over it and those of its
    remove.txt taken away; the problems found must be exactly the lines of expected.txt."""
    ok = bad = 0
    required = ["Privacy & Security", "Correctness"]
    for case in sorted(p for p in FIXTURES.iterdir() if p.is_dir()):
        with tempfile.TemporaryDirectory() as tmp:
            tree = Path(tmp) / "tree"
            shutil.copytree(FIXTURES / "base", tree)
            if case.name != "base":
                shutil.copytree(case, tree, dirs_exist_ok=True)
            gone = case / "remove.txt"
            for path in gone.read_text(encoding="utf-8").splitlines() if gone.exists() else []:
                (tree / path).unlink()
            got = compare(expected(tree / "SRC", required), present(tree / "SPEC"))[0]
        want = (case / "expected.txt").read_text(encoding="utf-8").splitlines()
        if got == want and (case.name == "base") == (not want):
            ok += 1
        else:
            bad += 1
            print(f"FAIL {case.name}: got {got}", file=sys.stderr)
    print(f"challenge selftest: {ok} passed, {bad} failed")
    return 1 if bad or not ok else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--root", type=Path, default=SRC.parent, help="the repository (default: this one)")
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--check", action="store_true", help="fail if SPEC/ differs (the default)")
    g.add_argument("--write", action="store_true", help="write SPEC/ from the specs")
    g.add_argument("--selftest", action="store_true", help="run the fixtures")
    a = ap.parse_args()
    if a.selftest:
        return selftest()
    root = a.root.resolve()
    try:
        want = expected(root / "SRC", specs_csv.REQUIRED)
    except specs_csv.SpecError as e:
        print(e, file=sys.stderr)
        return 1
    if a.write:
        for path, data in want.items():
            target = root / "SPEC" / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
    problems, diffs = compare(want, present(root / "SPEC"))
    sys.stderr.writelines(d if d.endswith("\n") else d + "\n" for d in diffs)
    for p in problems:
        print(p, file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
