#!/usr/bin/env python3
"""A PDF whose outline titles, page labels, attachments and title are in many scripts (task 30.18).

    python3 -I SRC/TEST/text/make.py OUT.pdf [--display-title]

The texts are the lines of scripts.tsv beside this file: one page, one outline entry and one attachment for
each. The page itself says in Helvetica which script it is. Only the texts that a viewer draws itself are in
those scripts, so no font of the document can help. With --display-title the document asks for its own title
in the window's title. Standard library only.
"""
import sys
from pathlib import Path


def rows():
    text = (Path(__file__).resolve().parent / "scripts.tsv").read_text(encoding="utf-8")
    return [line.split("\t") for line in text.splitlines() if line and not line.startswith("#")]


def text(s):
    """A text string: UTF-16BE with its mark, in hexadecimal."""
    return "<FEFF" + s.encode("utf-16-be").hex().upper() + ">"


def build(display_title):
    rs = rows()
    n = len(rs)
    # 1 catalog, 2 pages, 3 outline, 4 font, 5 info, then five objects for each row.
    page = lambda i: 6 + 5 * i
    objects = [
        "<< /Type /Catalog /Pages 2 0 R /Outlines 3 0 R /PageMode /UseOutlines /PageLabels << /Nums ["
        + " ".join(f"{i} << /S /D /P {text(r[3])} >>" for i, r in enumerate(rs)) + "] >>"
        + " /Names << /EmbeddedFiles << /Names ["
        + " ".join(f"({i:02}) {page(i) + 3} 0 R" for i in range(n)) + "] >> >>"
        + (" /ViewerPreferences << /DisplayDocTitle true >>" if display_title else "") + " >>",
        f"<< /Type /Pages /Count {n} /Kids [" + " ".join(f"{page(i)} 0 R" for i in range(n)) + "] >>",
        f"<< /Type /Outlines /First {page(0) + 2} 0 R /Last {page(n - 1) + 2} 0 R /Count {n} >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        "<< /Title " + text(" · ".join(r[2] for r in rs[1:9])) + " >>",
    ]
    for i, (key, name, title, _, attachment) in enumerate(rs):
        p = page(i)
        content = f"BT /F 24 Tf 60 700 Td ({i + 1}: {name}) Tj ET"
        around = (f" /Prev {page(i - 1) + 2} 0 R" if i else "") + (f" /Next {page(i + 1) + 2} 0 R" if i + 1 < n else "")
        objects += [
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents {p + 1} 0 R"
            " /Resources << /Font << /F 4 0 R >> >> >>",
            f"<< /Length {len(content)} >>\nstream\n{content}\nendstream",
            f"<< /Parent 3 0 R /Title {text(title)} /Dest [{p} 0 R /Fit]{around} >>",
            f"<< /Type /Filespec /F ({key}.txt) /UF {text(attachment)} /EF << /F {p + 4} 0 R >> >>",
            f"<< /Type /EmbeddedFile /Length {len(key)} >>\nstream\n{key}\nendstream",
        ]
    out = b"%PDF-1.7\n"
    offsets = []
    for i, o in enumerate(objects):
        offsets.append(len(out))
        out += f"{i + 1} 0 obj\n{o}\nendobj\n".encode("ascii")
    start = len(out)
    table = "".join(f"{o:010} 00000 n \n" for o in offsets)
    return out + (f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n{table}"
                  f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R /Info 5 0 R >>\n"
                  f"startxref\n{start}\n%%EOF\n").encode("ascii")


if __name__ == "__main__":
    files = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(files) != 1:
        sys.exit(__doc__)
    Path(files[0]).write_bytes(build("--display-title" in sys.argv))
