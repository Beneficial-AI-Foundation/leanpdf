#!/usr/bin/env python3
"""Proof-hygiene scanner (Plan.md section 3 rule 3).  Standard library only; run with `python3 -I`.

  hygiene.py scan [--root DIR]      grep sources for forbidden constructs, ignoring comments/strings,
                                    and check the import direction (below)
  hygiene.py axioms                 read `#print axioms` output on stdin, fail on non-standard axioms
  hygiene.py modules [--root DIR]   print the strict modules (dotted names) for SRC/LEAN/TOOLS/envscan.lean

DIR is the Lean tree (default `SRC/LEAN`, task 19.2a): the libraries' source directories CODE/
(`LeanPdf.*`), SPECS/ (`LeanPdfSpec.*`), PROOFS/ (`LeanPdfProof.*`), and TEST/, APPS/.
Strict files (CODE/LeanPdf/Core/, CODE/LeanPdf/Quarantine/, CODE/LeanPdf/Repair.lean,
CODE/LeanPdf/Api.lean, CODE/LeanPdf/Shell/Worker/Protocol.lean (pure: the GUI decodes the worker's
untrusted answers with it; task 29.13), CODE/LeanPdf/Shell/Gui/ without Host.lean, Main.lean, Exec/
and Test/ (the pure program of the lean-gtk viewer; task 30.10b), all of SPECS/ and PROOFS/) forbid: partial, unsafe, panic!, any `ident!` call (get!, head!, back!, getElem!, ...), `xs[i]!` indexing, and sorry.
Everything under CODE/, SPECS/, PROOFS/, TEST/ and APPS/ forbids sorry.
Task 18.5 (issue #43) adds source rules for strict files: `extern`, `implemented_by`, `axiom`
declarations, `native_decide`, `decide +native`, `ofReduceBool`, `admit`, a bare `panic`,
`dbg_trace`/`dbgTrace*`, `skipKernelTC` (also forbidden anywhere in those five directories).

Import direction (task 19.2a; the Guide's Appendix C.1, G2): no file under CODE/ imports a module of SPECS/
or PROOFS/, and no file under SPECS/ one of PROOFS/ (`LeanPdfProof`, `LeanPdfGtkProof`). No file of
SPECS_FOR_HUMANS/ imports another one there: SPEC/Challenge has a copy of each, and a copy that imported
another's original would declare its names a second time (task 30.27).

lean-gtk stays out of every other program (ledger Decision D30 (11)): under CODE/, APPS/, EXAMPLES/ and
TEST/Tests/ only `LeanPdf.Shell.Gui` and the roots `LeanPdfViewerGtk*` import a `LeanGtk` module, directly or
through any other module (a spec or a proof about that viewer, say). So `viewer`, `worker`, `inspect`, `tests`,
`fuzz` and the C API have none of it. capscan.lean checks the same on the built modules of the first three.

This scan reads source text with comments and strings blanked, so it cannot see what a macro
expands to (a macro defined in a non-strict module can emit `partial def`), nor `xs[i]!` inside
an `s!"{...}"` interpolation.  The built environment of the strict modules is checked by
SRC/LEAN/TOOLS/envscan.lean, which sees elaborated constants; SRC/TOOLS/test-hygiene.sh runs the
planted fixtures under SRC/LEAN/TOOLS/hygiene-fixtures/ (one per closed gap, plus the auditor's
evasion file and a planted back-import).
"""
import os
import re
import sys
from functools import lru_cache

ALLOWED_AXIOMS = {"propext", "Classical.choice", "Quot.sound"}

STRICT_RULES = [
    ("partial", re.compile(r"\bpartial\b")),
    ("unsafe", re.compile(r"\bunsafe\b")),
    ("panic!", re.compile(r"\bpanic!")),
    # `s!`/`m!`/`f!` are string-interpolation macros (`s!"…"`), not partial calls.
    ("`!` call (get!/head!/...)",
     re.compile(r"(?<![\w'.])(?![smf]!)[\w.']*[A-Za-z_][\w']*!(?!=)")),
    ("`[i]!` indexing", re.compile(r"[\]\)]!(?!=)")),
    ("sorry", re.compile(r"\bsorry\b")),
    ("@[extern]", re.compile(r"\bextern\b")),
    ("implemented_by", re.compile(r"\bimplemented_by\b")),
    ("axiom declaration", re.compile(r"(?<![\w.'#])axiom\b")),
    ("native_decide", re.compile(r"\bnative_decide\b")),
    ("decide +native", re.compile(r"\bdecide\s*\+\s*native\b")),
    ("ofReduceBool", re.compile(r"\bofReduceBool\b")),
    ("admit", re.compile(r"(?<![\w.'])admit(?![\w'])")),  # the tactic, not `T.admit`
    ("panic", re.compile(r"(?<![\w.'])panic(?![\w'!])")),
    ("dbg_trace", re.compile(r"\bdbg(_trace|Trace\w*)\b")),
]
ANY_RULES = [
    ("sorry", re.compile(r"\bsorry\b")),
    ("debug.skipKernelTC", re.compile(r"\bskipKernelTC\b")),
]
STRICT_RULES.append(("debug.skipKernelTC", re.compile(r"\bskipKernelTC\b")))

# The default Lean tree, relative to the repository root (task 19.2a).
DEFAULT_ROOT = os.path.join("SRC", "LEAN")

# Strict directories and files: (source directory, path inside it), relative to the Lean tree; the
# module name is the path inside the source directory (shared with envscan.lean via `modules`).
STRICT_TARGETS = (("CODE", "LeanPdf/Core"), ("CODE", "LeanPdf/Repair.lean"),
                  ("CODE", "LeanPdf/Api.lean"), ("CODE", "LeanPdf/Quarantine"),
                  ("CODE", "LeanPdf/Shell/Worker/Protocol.lean"),
                  ("CODE", "LeanPdf/Shell/Gui"),
                  ("SPECS", ""), ("PROOFS", ""))

# What under a strict directory is not strict: the side of the lean-gtk viewer that has effects, and its
# test driver, which is never shipped (task 30.15).
NOT_STRICT = (("CODE", "LeanPdf/Shell/Gui/Host.lean"), ("CODE", "LeanPdf/Shell/Gui/Main.lean"),
              ("CODE", "LeanPdf/Shell/Gui/Exec"), ("CODE", "LeanPdf/Shell/Gui/Test"))

# Source directories where everything forbids sorry / skipKernelTC.
ANY_DIRS = ("CODE", "SPECS", "PROOFS", "TEST", "APPS")

# Import direction: source directory -> module-name roots its files may not import.
PROOF_ROOTS = ("LeanPdfProof", "LeanPdfGtkProof")
FORBIDDEN_IMPORTS = {"CODE": ("LeanPdfSpec", "SPECS_FOR_HUMANS", "SECONDARY_SPECS", "MODELS") + PROOF_ROOTS,
                     "SPECS": PROOF_ROOTS}

# Where a module that needs lean-gtk is an error, and the modules there that may need it (task 30.27).
TOOLKIT_FREE = (("CODE", ""), ("APPS", ""), ("EXAMPLES", ""), ("TEST", "Tests"))
TOOLKIT_USERS = re.compile(r"LeanPdf\.Shell\.Gui(\.|$)|LeanPdfViewerGtk[A-Za-z]*$")


def blank(ch):
    return "\n" if ch == "\n" else " "


def strip_code(src):
    """Replace comments and string/char literals by spaces, preserving newlines."""
    out = []
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        two = src[i:i + 2]
        if two == "--":
            while i < n and src[i] != "\n":
                out.append(" ")
                i += 1
        elif two == "/-":
            depth = 0
            while i < n:
                if src[i:i + 2] == "/-":
                    depth += 1
                    out.append("  ")
                    i += 2
                elif src[i:i + 2] == "-/":
                    depth -= 1
                    out.append("  ")
                    i += 2
                    if depth == 0:
                        break
                else:
                    out.append(blank(src[i]))
                    i += 1
        elif c == "r" and (i == 0 or not (src[i - 1].isalnum() or src[i - 1] in "_'")) \
                and re.match(r'r#*"', src[i:]):
            m = re.match(r'r(#*)"', src[i:])
            close = '"' + m.group(1)
            j = src.find(close, i + m.end())
            j = n if j < 0 else j + len(close)
            out.extend(blank(ch) for ch in src[i:j])
            i = j
        elif c == '"':
            j = i + 1
            while j < n and src[j] != '"':
                j += 2 if src[j] == "\\" else 1
            j = min(j + 1, n)
            out.extend(blank(ch) for ch in src[i:j])
            i = j
        elif c == "'" and (i == 0 or not (src[i - 1].isalnum() or src[i - 1] in "_'")):
            m = re.match(r"'(\\(x[0-9a-fA-F]{2}|u\{[0-9a-fA-F]+\}|.)|[^\\'\n])'", src[i:])
            if m:
                out.append(" " * m.end())
                i += m.end()
            else:
                out.append(c)
                i += 1
        else:
            out.append(c)
            i += 1
    return "".join(out)


@lru_cache(maxsize=None)
def code_of(f):
    """The source of the file `f` without comments and literals."""
    with open(f, encoding="utf-8", errors="replace") as fh:
        return strip_code(fh.read())


def lean_files(path):
    """The Lean files at or under `path`. One file has one name, whoever asks: Windows would join `LeanPdf/Core` and
    what is in it with another separator than `LeanPdf` and `Core`, and `strict_files` compares names."""
    path = os.path.normpath(path)
    if os.path.isfile(path):
        return [path] if path.endswith(".lean") else []
    found = []
    for d, dirs, files in os.walk(path):
        dirs[:] = sorted(x for x in dirs if x not in (".lake", ".git"))
        found += [os.path.join(d, f) for f in sorted(files) if f.endswith(".lean")]
    return found


def shown(f, root):
    """The name of the file `f` in a message: relative to `root`, with `/` on every system."""
    return os.path.relpath(f, root).replace(os.sep, "/")


def strict_files(root):
    """The strict files under `root`, as a dict file -> its source directory."""
    strict = {}
    for src, p in STRICT_TARGETS:
        t = os.path.join(root, src, p) if p else os.path.join(root, src)
        if os.path.exists(t):
            for f in lean_files(t):
                strict[f] = os.path.join(root, src)
    for src, p in NOT_STRICT:
        for f in lean_files(os.path.join(root, src, p)):
            strict.pop(f, None)
    return strict


PLAIN_COMPONENT = re.compile(r"^[A-Za-z_][A-Za-z0-9_']*$")


def module_name(f, src):
    """The dotted module name of the file `f` of the source directory `src`, a component that is not
    a plain identifier in French quotes (`SPECS_FOR_HUMANS.«Privacy & Security».X`, task 19.3a), so
    envscan.lean's `String.toName` reads it."""
    parts = os.path.relpath(f, src)[:-len(".lean")].split(os.sep)
    return ".".join(c if PLAIN_COMPONENT.match(c) else "\u00ab" + c + "\u00bb" for c in parts)


def strict_modules(root):
    """Dotted module names of the strict files under `root`."""
    return [module_name(f, src) for f, src in sorted(strict_files(root).items())]


# A module name: a component in French quotes may have spaces.
MODULE_RX = re.compile("(?:\u00ab[^\u00bb]*\u00bb|[^\\s\u00ab])+")


def imported(names):
    """The module names of an import line."""
    return MODULE_RX.findall(names)


IMPORT_RX = re.compile(r"^\s*(?:public\s+|private\s+)?(?:meta\s+)?import\s+(?:all\s+)?(.*)$")


def imports_of(f):
    """(line number, module name) of each import of the file `f`."""
    return [(ln, mod) for ln, line in enumerate(code_of(f).split("\n"), 1)
            for m in [IMPORT_RX.match(line)] if m for mod in imported(m.group(1))]


def import_violations(root):
    """Back-imports: a CODE file importing SPECS/PROOFS, or a SPECS file importing PROOFS; and a file of
    SPECS_FOR_HUMANS importing another one."""
    out = []
    for src, banned in sorted(FORBIDDEN_IMPORTS.items()):
        d = os.path.join(root, src)
        for f in lean_files(d) if os.path.exists(d) else ():
            for ln, mod in imports_of(f):
                if mod.split(".")[0] in banned:
                    out.append("%s:%d: forbidden import %s (%s may not import %s)"
                               % (shown(f, root), ln, mod, src, " or ".join(banned)))
    d = os.path.join(root, "SPECS", "SPECS_FOR_HUMANS")
    for f in lean_files(d) if os.path.exists(d) else ():
        for ln, mod in imports_of(f):
            if mod.split(".")[0] == "SPECS_FOR_HUMANS":
                out.append("%s:%d: forbidden import %s (what two specs share belongs in MODELS)"
                           % (shown(f, root), ln, mod))
    return out


def toolkit_violations(root):
    """Imports by which a module that is to be free of lean-gtk gets it. On every way from such a module to
    `LeanGtk` there is a last one that is to be free; its import is reported."""
    files = {}
    for src in ("CODE", "SPECS", "PROOFS", "TEST", "APPS", "EXAMPLES"):
        d = os.path.join(root, src)
        for f in lean_files(d) if os.path.isdir(d) else ():
            files[module_name(f, d)] = f
    imports = {m: imports_of(f) for m, f in files.items()}
    need, todo = set(), True

    def toolkit(m):
        return m == "LeanGtk" or m.startswith("LeanGtk.") or m in need

    while todo:
        todo = {m for m, xs in imports.items() if m not in need and any(toolkit(x) for _, x in xs)}
        need |= todo
    free = set()
    for src, p in TOOLKIT_FREE:
        d = os.path.join(root, src)
        free |= {m for m in (module_name(f, d) for f in lean_files(os.path.join(d, p)))
                 if not TOOLKIT_USERS.match(m)}
    return ["%s:%d: forbidden import %s (it brings lean-gtk into a program that is not the lean-gtk viewer)"
            % (shown(files[m], root), ln, x)
            for m in sorted(free & need) for ln, x in imports[m] if toolkit(x) and x not in free]


def scan(root):
    strict = strict_files(root)
    anyfiles = set()
    for t in ANY_DIRS:
        p = os.path.join(root, t)
        if os.path.exists(p):
            anyfiles.update(lean_files(p))
    violations = []
    for f in sorted(set(strict) | anyfiles):
        rules = STRICT_RULES if f in strict else ANY_RULES
        for ln, line in enumerate(code_of(f).split("\n"), 1):
            for name, rx in rules:
                if rx.search(line):
                    violations.append("%s:%d: forbidden %s" % (shown(f, root), ln, name))
    return violations + import_violations(root) + toolkit_violations(root)


def check_axioms(text):
    bad = []
    seen = 0
    # Each message: 'Name' depends on axioms: [a, b]  |  'Name' does not depend on any axioms
    for m in re.finditer(r"'([^']+)' (does not depend on any axioms|depends on axioms: \[([^\]]*)\])", text):
        seen += 1
        if m.group(3) is not None:
            axs = [a.strip() for a in m.group(3).replace("\n", " ").split(",") if a.strip()]
            extra = [a for a in axs if a not in ALLOWED_AXIOMS]
            if extra:
                bad.append("%s depends on disallowed axiom(s): %s" % (m.group(1), ", ".join(extra)))
    return seen, bad


def main(argv):
    # A pipe on Windows has the code page of the system and ends lines with CR LF: the shell would read other names.
    sys.stdin.reconfigure(encoding="utf-8")
    sys.stdout.reconfigure(encoding="utf-8", newline="\n")
    if len(argv) >= 2 and argv[1] == "scan":
        root = DEFAULT_ROOT
        if "--root" in argv:
            root = argv[argv.index("--root") + 1]
        v = scan(root)
        for line in v:
            print(line)
        if v:
            print("hygiene: %d violation(s)" % len(v), file=sys.stderr)
            return 1
        print("hygiene: source scan OK")
        print("hygiene: import direction OK (CODE imports no specs and no proofs, SPECS no proofs)")
        print("hygiene: no program but the lean-gtk viewer imports a LeanGtk module")
        return 0
    if len(argv) >= 2 and argv[1] == "modules":
        root = argv[argv.index("--root") + 1] if "--root" in argv else DEFAULT_ROOT
        for m in strict_modules(root):
            print(m)
        return 0
    if len(argv) >= 2 and argv[1] == "axioms":
        seen, bad = check_axioms(sys.stdin.read())
        for b in bad:
            print("axioms: " + b)
        if bad:
            return 1
        if seen == 0:
            print("axioms: no `#print axioms` results found in Lean output", file=sys.stderr)
            return 1
        print("hygiene: axioms OK (%d checked)" % seen)
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
