#!/usr/bin/env python3
"""Two jobs of SRC/TOOLS/sanitize.sh (task 29.15).

    python3 -I SRC/TOOLS/sanitize-helper.py traps LAKE_DIR
        Every object of this package, jpeg2000 and jbig2 whose C reads a field of a constructor must
        hold a trap of -fsanitize-trap=undefined: `brk #0x55NN` on arm64, `ud1l NN(%eax), %eax` on
        x86-64. An object without one was built without the flags.
    python3 -I SRC/TOOLS/sanitize-helper.py symbolize FILE...
        Names the frames `(MODULE+0xOFFSET)` of a report in place. The confined worker cannot read its
        own executable, and on macOS the sanitizer would attach `atos` to the running process, which
        waits for a permission: so the reports are written without names, and named here from the file.
"""
import re
import subprocess
import sys
from pathlib import Path

USES = re.compile(rb"\blean_ctor_get\(")
UD1 = re.compile(rb"\x67\x0f\xb9[\x40\x80]")
# brk is 0xD4200000 | imm16 << 5; with imm16 = 0x55NN its bytes are x, 0xA0-0xBF, 0x2A, 0xD4.
BRK = re.compile(rb"[\xa0-\xbf]\x2a\xd4")
FRAME = re.compile(r"^(\s*#\d+ 0x[0-9a-f]+)\s.*\((/[^()]+?)(?::(\w+))?\+0x([0-9a-f]+)\)")


def traps(lake):
    bad = 0
    for pkg, d in [("leanpdf", lake / "build/ir")] + [
            (p, lake / "packages" / p / ".lake/build/ir") for p in ("jpeg2000", "jbig2")]:
        need = live = 0
        for o in sorted(d.rglob("*.c.o*")):
            if not re.search(r"\.c\.o(\.export|\.noexport)?$", o.name):
                continue
            c = o.with_name(o.name[:o.name.rindex(".c.o") + 2])
            if not USES.search(c.read_bytes()):
                continue
            need += 1
            code = o.read_bytes()
            if UD1.search(code) or BRK.search(code):
                live += 1
            else:
                bad += 1
                if bad <= 10:
                    print(f"FAIL: no trap in {o}")
        print(f"{pkg}: traps in {live} of {need} objects that read a constructor's field")
        bad += need == 0
    return 1 if bad else 0


def name(module, arch, offset):
    if not Path(module).is_file():
        return None
    # A return address: the call is just before it.
    at = max(offset - 1, 0)
    if sys.platform == "darwin":
        if at < 0x100000000:  # an executable is linked at this address; some reports include it
            at += 0x100000000
        cmd = ["atos", "-o", module, "-arch", "arm64" if arch == "arm64e" else arch, hex(at)]
    else:
        cmd = ["addr2line", "-f", "-C", "-p", "-e", module, hex(at)]
    try:
        r = subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired):
        return None
    out = r.stdout.strip().splitlines()
    return out[0] if out and not out[0].startswith(("0x", "??")) else None


def symbolize(path):
    known = {}
    lines = []
    for line in path.read_text(errors="replace").splitlines():
        m = FRAME.match(line)
        if m and " in " not in line[:line.index("(")]:
            key = (m[2], m[3] or "", int(m[4], 16))
            if key not in known:
                known[key] = name(*key)
            if known[key]:
                line = f"{m[1]} in {known[key]} ({Path(m[2]).name}+0x{m[4]})"
        lines.append(line)
    path.write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "traps":
        sys.exit(traps(Path(sys.argv[2])))
    elif len(sys.argv) >= 3 and sys.argv[1] == "symbolize":
        for f in sys.argv[2:]:
            symbolize(Path(f))
    else:
        sys.exit(__doc__)
