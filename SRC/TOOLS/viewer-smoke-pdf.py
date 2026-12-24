"""Write a small two-page PDF for the viewer smoke test (task 8.2a).

    python3 -I SRC/TOOLS/viewer-smoke-pdf.py OUT.pdf
    python3 -I SRC/TOOLS/viewer-smoke-pdf.py --slow N OUT.pdf
    python3 -I SRC/TOOLS/viewer-smoke-pdf.py --stopped OUT.pdf

Page 1 (US Letter) has a dark blue filled rectangle and a red stroked frame; page 2 (A5,
landscape via /Rotate 90) has a green disc-like polygon. Only vector paths: no fonts, so the
output does not depend on font support. Standard library only; the xref offsets are exact.

`--slow N` (task 8.8, non-blocking rendering): page 1 instead strokes up to 300 round-capped
Bezier curves at pseudo-random places (the same file on every run) and, for every curve of N
past those, builds 330 curves it does not paint, which takes the renderer long; page 2 stays
the light one. Until task 29.4a all N curves were stroked; 3000 of them need more than the
render-work allowance of the ported task 13.4b (128 steps a pixel), so the page would now stop
early instead of being slow. Unpainted paths cost decoding time and no drawing steps. The
content is Flate-compressed (N = 3000: 20 MB decoded, 54 KB in the file).

`--stopped` (task 29.6, drawings that spend their render work allowance): two Letter pages, each
ending with a red square at its top. Page 1 is filled 1400 times (a fill costs about
a step a pixel): the page stops at every zoom (128 steps a pixel), and so does every full 512-pixel
tile (2^28 steps, 1024 fills). Page 2 has a green rectangle and 1200 fills of the
left half of its top 64 points only: some 50 steps a pixel for the whole page, which is complete, but at 800 % the tiles inside the strip stop while the others are complete.
"""

import sys
import zlib

PAINTED = 300      # curves stroked by --slow, well inside the render-work allowance
UNPAINTED = 330    # unpainted curves for each further one


def slow_page(n: int) -> bytes:
    """min(N, PAINTED) stroked round-capped curves at pseudo-random places (a linear
    congruential generator, so the output is deterministic), then UNPAINTED curves ended with
    `n` for each further one."""
    out = [b"1 J 1 j 3 w\n"]
    x = 12345

    def rnd(k: int) -> int:
        nonlocal x
        x = (x * 1103515245 + 12345) % 2147483648
        return x % k

    for i in range(min(n, PAINTED)):
        out.append(b"%d %d %d RG %d %d m %d %d %d %d %d %d c S\n" % (
            i % 2, (i // 2) % 2, (i // 4) % 2,
            rnd(600), rnd(780), rnd(600), rnd(780), rnd(600), rnd(780), rnd(600), rnd(780)))
    out.append(b"1 2 m 3 4 5 6 7 8 c n\n" * (UNPAINTED * max(0, n - PAINTED)))
    return b"".join(out)


def stopped_pages() -> "tuple[bytes, bytes]":
    """The contents of the two pages of --stopped."""
    red = b"1 0 0 rg 40 742 30 30 re f\n"
    page1 = b"0.8 0.9 1 rg\n" + b"0 0 612 792 re f\n" * 1400 + red
    page2 = (b"0 0.6 0.2 rg 100 100 400 500 re f\n0.8 0.9 1 rg\n"
             + b"0 728 306 64 re f\n" * 1200 + red)
    return page1, page2


def build(slow: int = 0, stopped: bool = False) -> bytes:
    page1 = b"0.1 0.2 0.6 rg 72 400 468 300 re f\n1 0 0 RG 6 w 40 40 532 712 re S\n"
    filt1 = b""
    if slow > 0:
        page1 = zlib.compress(slow_page(slow), 9)
        filt1 = b" /Filter /FlateDecode"
    page2 = (b"0 0.6 0.2 rg 210 300 m 300 390 l 390 300 l 300 210 l h f\n"
             b"0 0 0 RG 2 w 50 50 m 370 545 l S\n")
    if stopped:
        page1, page2 = stopped_pages()
    box2 = b"[0 0 612 792]" if stopped else b"[0 0 420 595] /Rotate 90"
    objs = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R 5 0 R] /Count 2 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << >> >>",
        b"<< /Length %d%s >>\nstream\n" % (len(page1), filt1) + page1 + b"\nendstream",
        b"<< /Type /Page /Parent 2 0 R /MediaBox %s /Contents 6 0 R /Resources << >> >>" % box2,
        b"<< /Length %d >>\nstream\n" % len(page2) + page2 + b"endstream",
    ]
    out = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = []
    for i, body in enumerate(objs, start=1):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
    for off in offsets:
        out += b"%010d 00000 n \n" % off
    out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, xref)
    return bytes(out)


def main() -> int:
    args = sys.argv[1:]
    slow = 0
    stopped = False
    if len(args) == 2 and args[0] == "--stopped":
        stopped = True
        args = args[1:]
    elif len(args) == 3 and args[0] == "--slow" and args[1].isdigit():
        slow = int(args[1])
        args = args[2:]
    if len(args) != 1:
        print(__doc__, file=sys.stderr)
        return 2
    with open(args[0], "wb") as f:
        f.write(build(slow, stopped))
    return 0


if __name__ == "__main__":
    sys.exit(main())
