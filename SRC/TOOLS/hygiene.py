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

Import direction (task 19.2a; the Guide's Appendix C.1, G2): no file under CODE/ imports a
`LeanPdfSpec` or `LeanPdfProof` module, and no file under SPECS/ imports a `LeanPdfProof` module. The same
holds for the specs and proofs about the lean-gtk viewer (`LeanPdfGtkSpec`, `GTK_SPECS_FOR_HUMANS`,
`LeanPdfGtkProof`; task 30.19), and no other file of SPECS/ or PROOFS/ imports those.

Modules that import `LeanGtk`, directly or through each other, exist only in a build with
`-Kgtk=true`. `scan` reads their sources in every build. `modules` leaves them out without the option
and says so on stderr; the option is found as in check-hygiene.sh, by `lean-gtk` in lake's LEAN_PATH.

This scan reads source text with comments and strings blanked, so it cannot see what a macro
expands to (a macro defined in a non-strict module can emit `partial def`), nor `xs[i]!` inside
an `s!"{...}"` interpolation.  The built environment of the strict modules is checked by
SRC/LEAN/TOOLS/envscan.lean, which sees elaborated constants; SRC/TOOLS/test-hygiene.sh runs the
planted fixtures under SRC/LEAN/TOOLS/hygiene-fixtures/ (one per closed gap, plus the auditor's
evasion file and a planted back-import).
"""
import os
import re
import subprocess
import sys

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
FORBIDDEN_IMPORTS = {"CODE": ("LeanPdfSpec", "LeanPdfProof", "LeanPdfGtkSpec", "GTK_SPECS_FOR_HUMANS",
                              "LeanPdfGtkProof"),
                     "SPECS": ("LeanPdfProof", "LeanPdfGtkProof")}

# The specs and proofs about the lean-gtk viewer exist only with the build option `gtk` (task 30.19):
# nothing else under SPECS/ or PROOFS/ may need them.
GTK_ROOTS = ("LeanPdfGtkSpec", "GTK_SPECS_FOR_HUMANS", "LeanPdfGtkProof")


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


def lean_files(path):
    if os.path.isfile(path):
        return [path] if path.endswith(".lean") else []
    found = []
    for d, dirs, files in os.walk(path):
        dirs[:] = sorted(x for x in dirs if x not in (".lake", ".git"))
        found += [os.path.join(d, f) for f in sorted(files) if f.endswith(".lean")]
    return found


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


def gtk_modules(root):
    """The modules under CODE/, SPECS/ and PROOFS/ that import `LeanGtk`, directly or through each other."""
    imports = {}
    for src in (os.path.join(root, d) for d in ("CODE", "SPECS", "PROOFS")):
        for f in lean_files(src) if os.path.isdir(src) else ():
            with open(f, encoding="utf-8", errors="replace") as fh:
                lines = strip_code(fh.read()).split("\n")
            imports[module_name(f, src)] = {m for line in lines for x in [IMPORT_RX.match(line)] if x
                                            for m in imported(x.group(1))}
    need, todo = set(), True
    while todo:
        todo = {m for m, xs in imports.items() if m not in need
                and any(x == "LeanGtk" or x.startswith("LeanGtk.") or x in need for x in xs)}
        need |= todo
    return need


def gtk_option():
    """Is the build configured with `-Kgtk=true`? The same test as in check-hygiene.sh."""
    path = subprocess.run(["lake", "env", "printenv", "LEAN_PATH"], check=True,
                          stdout=subprocess.PIPE, universal_newlines=True).stdout
    return any("lean-gtk" in d.split("/") for d in path.strip().split(":"))


# A module name: a component in French quotes may have spaces.
MODULE_RX = re.compile("(?:\u00ab[^\u00bb]*\u00bb|[^\\s\u00ab])+")


def imported(names):
    """The module names of an import line."""
    return MODULE_RX.findall(names)


IMPORT_RX = re.compile(r"^\s*(?:public\s+|private\s+)?(?:meta\s+)?import\s+(?:all\s+)?(.*)$")


def import_violations(root):
    """Back-imports: a CODE file importing SPECS/PROOFS, or a SPECS file importing PROOFS."""
    out = []
    for src, banned in sorted(FORBIDDEN_IMPORTS.items()):
        d = os.path.join(root, src)
        if not os.path.exists(d):
            continue
        for f in lean_files(d):
            with open(f, encoding="utf-8", errors="replace") as fh:
                code = strip_code(fh.read())
            for ln, line in enumerate(code.split("\n"), 1):
                m = IMPORT_RX.match(line)
                if not m:
                    continue
                for mod in imported(m.group(1)):
                    head = mod.split(".")[0]
                    if head in banned:
                        out.append("%s:%d: forbidden import %s (%s may not import %s)"
                                   % (os.path.relpath(f, root), ln, mod, src, " or ".join(banned)))
    for src in ("SPECS", "PROOFS"):
        d = os.path.join(root, src)
        for f in lean_files(d) if os.path.isdir(d) else ():
            if module_name(f, d).split(".")[0] in GTK_ROOTS:
                continue
            with open(f, encoding="utf-8", errors="replace") as fh:
                code = strip_code(fh.read())
            for ln, line in enumerate(code.split("\n"), 1):
                m = IMPORT_RX.match(line)
                for mod in imported(m.group(1)) if m else ():
                    if mod.split(".")[0] in GTK_ROOTS:
                        out.append("%s:%d: forbidden import %s (only the lean-gtk viewer's own specs and proofs may "
                                   "import it)" % (os.path.relpath(f, root), ln, mod))
    return out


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
        with open(f, encoding="utf-8", errors="replace") as fh:
            code = strip_code(fh.read())
        for ln, line in enumerate(code.split("\n"), 1):
            for name, rx in rules:
                if rx.search(line):
                    violations.append("%s:%d: forbidden %s" % (os.path.relpath(f, root), ln, name))
    return violations + import_violations(root)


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
        print("hygiene: import direction OK (CODE imports no LeanPdfSpec/LeanPdfProof, "
              "SPECS no LeanPdfProof)")
        return 0
    if len(argv) >= 2 and argv[1] == "modules":
        root = argv[argv.index("--root") + 1] if "--root" in argv else DEFAULT_ROOT
        mods = strict_modules(root)
        gtk = set(mods) & gtk_modules(root)
        if gtk and not gtk_option():
            print("hygiene: %d strict modules of the lean-gtk viewer not scanned: they need a build "
                  "with -Kgtk=true (their sources are checked)" % len(gtk), file=sys.stderr)
            mods = [m for m in mods if m not in gtk]
        for m in mods:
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
