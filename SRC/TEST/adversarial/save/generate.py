#!/usr/bin/env python3
"""Generate the Save role fixtures (task 22.2, finding G6 of docs/review-2-response.md).

Each file is a valid one-page PDF whose page `/Annots` (or a highlight's `/Popup`) points at
an object that is not one of our annotations but carries what Save's read-back looks for
(`/NM (leanpdf-mark-1)`, a mark subtype, geometry). Driven through an edit and a save by the
`save-roles` suite (`SRC/LEAN/TEST/Tests/SaveRoles.lean`): the planted object must not be offered as a mark
or the save must be refused, and the target object must read back unchanged.

Stdlib only, deterministic (no timestamps, no randomness).
Usage (from anywhere):
    python3 -I SRC/TEST/adversarial/save/generate.py           # write the PDFs
    python3 -I SRC/TEST/adversarial/save/generate.py --check   # verify they match
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
HEADER = b"%PDF-1.7\n%\xe2\xe3\xcf\xd3\n"

# What Save's read-back looks for in a note of ours.
MARK = "/NM (leanpdf-mark-1) /Subtype /Text /Rect [100 700 120 720] /Contents (planted) /C [1 1 0]"
CONTENT = b"BT /F1 12 Tf 72 720 Td (Hello) Tj ET"
HIGHLIGHT = ("/Type /Annot /Subtype /Highlight /NM (leanpdf-mark-1) /Rect [72 715 110 732] "
             "/QuadPoints [72 732 110 732 72 715 110 715] /C [1 1 0] /Contents (comment)")


def build(objs):
    """A classic one-section PDF of `objs` (object number -> body bytes), /Root 1, /Info 6."""
    buf = bytearray(HEADER)
    offs = {}
    for n in sorted(objs):
        offs[n] = len(buf)
        buf += b"%d 0 obj\n" % n + objs[n] + b"\nendobj\n"
    size = max(objs) + 1
    xref = len(buf)
    buf += b"xref\n0 %d\n" % size
    for i in range(size):
        if i in offs:
            buf += b"%010d 00000 n \n" % offs[i]
        else:
            buf += b"0000000000 65535 f \n"
    buf += b"trailer\n<< /Size %d /Root 1 0 R /Info 6 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (size, xref)
    return bytes(buf)


def base(annots, catalog=None, pages=None, info=None):
    """The common objects: 1 catalog, 2 page tree root, 3 page, 4 contents, 5 font, 6 info."""
    return {
        1: (catalog or "<< /Type /Catalog /Pages 2 0 R >>").encode(),
        2: (pages or "<< /Type /Pages /Kids [3 0 R] /Count 1 >>").encode(),
        3: ("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
            "/Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R /Annots [%s] >>"
            % annots).encode(),
        4: b"<< /Length %d >>\nstream\n" % len(CONTENT) + CONTENT + b"\nendstream",
        5: b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        6: (info or "<< /Title (Planted) /Producer (generate.py) >>").encode(),
    }


def fixtures():
    out = {}
    # /Annots aimed at the catalog, with and without its /Type.
    out["annots-catalog.pdf"] = base("1 0 R", catalog="<< /Type /Catalog /Pages 2 0 R %s >>" % MARK)
    out["annots-catalog-untyped.pdf"] = base("1 0 R", catalog="<< /Pages 2 0 R %s >>" % MARK)
    # /Annots aimed at the page tree root, with and without its /Type.
    out["annots-pages.pdf"] = base(
        "2 0 R", pages="<< /Type /Pages /Kids [3 0 R] /Count 1 %s >>" % MARK)
    out["annots-pages-untyped.pdf"] = base("2 0 R", pages="<< /Kids [3 0 R] /Count 1 %s >>" % MARK)
    # /Annots aimed at the document information dictionary (no /Type, as usual).
    out["annots-info.pdf"] = base("6 0 R", info="<< /Title (Planted) %s >>" % MARK)
    # A highlight of ours whose /Popup is the page's font dictionary.
    objs = base("7 0 R")
    objs[7] = ("<< %s /Popup 5 0 R >>" % HIGHLIGHT).encode()
    out["popup-not-popup.pdf"] = objs
    # Control: our own highlight with a real popup, and our own note.
    objs = base("7 0 R 8 0 R 9 0 R")
    objs[7] = ("<< %s /Popup 8 0 R >>" % HIGHLIGHT).encode()
    objs[8] = (b"<< /Type /Annot /Subtype /Popup /Rect [110 715 290 832] /Parent 7 0 R "
               b"/NM (leanpdf-mark-1-popup-2) /Open false >>")
    objs[9] = (b"<< /Type /Annot /Subtype /Text /NM (leanpdf-mark-3) /Rect [300 700 320 720] "
               b"/Contents (note) /C [1 1 0] >>")
    out["control.pdf"] = objs
    return {name: build(objs) for name, objs in out.items()}


def main():
    check = "--check" in sys.argv[1:]
    bad = 0
    for name, data in sorted(fixtures().items()):
        path = os.path.join(HERE, name)
        if check:
            try:
                with open(path, "rb") as f:
                    same = f.read() == data
            except OSError:
                same = False
            if not same:
                print("MISMATCH", name)
                bad += 1
        else:
            with open(path, "wb") as f:
                f.write(data)
            print("wrote", name, len(data), "bytes")
    if check:
        print("save fixtures:", "OK" if bad == 0 else "%d mismatch(es)" % bad)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
