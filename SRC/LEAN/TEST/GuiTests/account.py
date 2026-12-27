#!/usr/bin/env python3
"""Is anything of the Tk viewer missing in the lean-gtk viewer's account? (task 30.10b)

    python3 -I SRC/LEAN/TEST/GuiTests/account.py        (from the repository root; standard library only)

Compares `SRC/LEAN/CODE/LeanPdf/Shell/App/Viewer.lean` with the two account tables in section 8 of
`SRC/DOC/gtk-shell-design.md`, both ways:

* every event name matched by `handle` has exactly one row, and every row names an event;
* every field of `structure State` has exactly one row, and every row names a field.

And it looks at what a row promises: a message must be made of constructors that `Gui/Msg.lean` and the
area's `Gui/<Area>/State.lean` declare, a field `area.name` must be a field of that area's `Part`. A row
without a message or field must begin with "not needed", "derived" or "later" and say why. What the
script cannot see is whether the reason is right.
"""
import re
import sys

APP = "SRC/LEAN/CODE/LeanPdf/Shell/App/Viewer.lean"
GUI = "SRC/LEAN/CODE/LeanPdf/Shell/Gui/"
DOC = "SRC/DOC/gtk-shell-design.md"
AREAS = ("canvas", "overlay", "edit", "chrome", "side", "files", "work")


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def blank_comments(text):
    """Without comments; Lean's block comments nest, but not in the parts read here."""
    return re.sub(r"--[^\n]*", "", re.sub(r"/-.*?-/", "", text, flags=re.S))


def structure(text, name):
    """The fields of a structure: the lines of its body that are indented by two."""
    body = re.search(r"^structure " + re.escape(name) + r" where\n(.*?)(?=^\S)", text, re.M | re.S)
    return re.findall(r"^  ([A-Za-z_][\w']*)(?: [\w' ]*)? :", body.group(1), re.M)


def constructors(text):
    return set(re.findall(r"^\s*\| (\w+)", text, re.M))


def table(doc, title):
    """The rows under a heading: (names of the first column, text of the second)."""
    part = doc.split(title + "\n", 1)[1]
    rows = []
    for line in part.split("\n"):
        if line.startswith("#"):
            break
        if line.startswith("| `"):
            cells = [c.strip() for c in line.strip("|").split(" | ")]
            rows.append((re.findall(r"`([^`]+)`", cells[0]), " | ".join(cells[1:])))
    return rows


def compare(kind, source, rows, out):
    named = [n for names, _ in rows for n in names]
    for n in source:
        if n not in named:
            out.append("%s %s: no row" % (kind, n))
    for n in sorted(set(named)):
        if n not in source:
            out.append("%s %s: not in Viewer.lean" % (kind, n))
        if named.count(n) > 1:
            out.append("%s %s: %d rows" % (kind, n, named.count(n)))


def main():
    out = []
    viewer = blank_comments(read(APP))
    body = re.search(r"^def handle .*?(?=^def )", viewer, re.M | re.S).group(0)
    events = []
    for line in body.split("\n"):
        m = re.match(r'  \| (?:\["(\w+)"|"(\w+)" ::)', line)
        if m and (m.group(1) or m.group(2)) not in events:
            events.append(m.group(1) or m.group(2))
    fields = structure(viewer, "State")

    states = {a: blank_comments(read(GUI + a.capitalize() + "/State.lean")) for a in AREAS}
    parts = {a: set(structure(states[a], "Part")) for a in AREAS}
    shared = blank_comments(read(GUI + "Msg.lean"))
    parts["State"] = set(structure(blank_comments(read(GUI + "Model.lean")), "State"))
    parts["opts"] = set(structure(blank_comments(read(GUI + "Base.lean")), "Options"))
    parts["doc"] = set(structure(blank_comments(read(GUI + "Base.lean")), "Opened"))

    doc = read(DOC)
    event_rows = table(doc, "### 8.2 The 72 events")
    field_rows = table(doc, "### 8.3 The fields of the state")
    compare("event", events, event_rows, out)
    compare("field", fields, field_rows, out)

    reason = re.compile(r"(not needed|derived|later)\b.{15}", re.I)
    for names, text in event_rows:
        code = re.findall(r"`([^`]+)`", text)
        messages = [c for c in code if c.split()[0] in constructors(shared)]
        if not messages and not reason.match(text):
            out.append("event %s: neither a message nor a reason" % names)
        for c in messages:
            area = c.split()[0]
            known = constructors(states[area]) if area in states else constructors(shared) | {"escape"}
            for x in re.findall(r"\.(\w+)", c):
                if x not in known:
                    out.append("event %s: %s has no constructor %s" % (names, area, x))
    for names, text in field_rows:
        found = [(a, f) for a, f in re.findall(r"`(\w+)\.(\w+)[^`]*`", text) if a in parts]
        if not found and not reason.match(text):
            out.append("field %s: neither a field nor a reason" % names)
        for a, f in found:
            if f not in parts[a]:
                out.append("field %s: %s has no field %s" % (names, a, f))

    for line in out:
        print("account: " + line)
    print("account: %d events, %d fields, %d fault(s)" % (len(events), len(fields), len(out)))
    if "--list" in sys.argv:
        print(" ".join(events))
        print(" ".join(fields))
    return 1 if out or not events or not fields else 0


if __name__ == "__main__":
    sys.exit(main())
