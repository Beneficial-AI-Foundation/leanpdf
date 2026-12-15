"""Writes nonascii-uri.pdf (task 22.5): one page with two URI links and an outline of two URI
items, the same two addresses in each -- https://x.org/caf + byte 0xE9 (Latin-1) and + bytes
0xC3 0xA9 (UTF-8). Usage: python3 -I gen.py OUT.pdf (standard library only; deterministic)."""
import sys
u1 = b"https://x.org/caf\xe9".hex().upper()
u2 = b"https://x.org/caf\xc3\xa9".hex().upper()
content = b"BT /F1 10 Tf 20 50 Td (Links) Tj ET"
objs = [
 b"<< /Type /Catalog /Pages 2 0 R /Outlines 6 0 R >>",
 b"<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [0 0 200 100] >>",
 b"<< /Type /Page /Parent 2 0 R /Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R /Annots [9 0 R 10 0 R] >>",
 b"<< /Length %d >>\nstream\n" % len(content) + content + b"\nendstream",
 b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
 b"<< /Type /Outlines /First 7 0 R /Last 8 0 R /Count 2 >>",
 b"<< /Title (Latin-1 address) /Parent 6 0 R /Next 8 0 R /A << /S /URI /URI <" + u1.encode() + b"> >> >>",
 b"<< /Title (UTF-8 address) /Parent 6 0 R /Prev 7 0 R /A << /S /URI /URI <" + u2.encode() + b"> >> >>",
 b"<< /Type /Annot /Subtype /Link /Rect [10 10 90 40] /Border [0 0 0] /A << /S /URI /URI <" + u1.encode() + b"> >> >>",
 b"<< /Type /Annot /Subtype /Link /Rect [110 10 190 40] /Border [0 0 0] /A << /S /URI /URI <" + u2.encode() + b"> >> >>",
]
out = bytearray(b"%PDF-1.7\n")
offs = []
for i, o in enumerate(objs, 1):
    offs.append(len(out))
    out += b"%d 0 obj\n" % i + o + b"\nendobj\n"
x = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
for o in offs:
    out += b"%010d 00000 n \n" % o
out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
open(sys.argv[1], "wb").write(out)
