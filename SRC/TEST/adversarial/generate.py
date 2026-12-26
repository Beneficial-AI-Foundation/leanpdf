#!/usr/bin/env python3
"""Generate the adversarial seed PDFs (Bogk & Schoepl style malicious structure) and the
long-structure files of task 13.5.

Stdlib only, deterministic (no timestamps, no randomness; compression by the encoder
`zdeflate` below, so the bytes do not depend on the zlib version).
Usage (from anywhere):
    python3 -I SRC/TEST/adversarial/generate.py           # write the PDFs
    python3 -I SRC/TEST/adversarial/generate.py --check   # regenerate in memory, compare, verify
                                                       # offsets, object-stream members and
                                                       # the SHA-256 table MANIFEST

WARNING: the generated files are designed to hang or crash naive PDF readers.
Do not open them in a viewer.
"""
import hashlib
import heapq
import os
import re
import struct
import sys
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
HEADER = b"%PDF-1.7\n%\xe2\xe3\xcf\xd3\n"
DEEP = 100_000


def stream_obj(n, dict_inner, data, length=None):
    ln = str(len(data)) if length is None else length
    return (b"%d 0 obj\n<< %s /Length %s >>\nstream\n" % (n, dict_inner.encode(), ln.encode())
            + data + b"\nendstream\nendobj\n")


def plain_obj(n, body):
    return b"%d 0 obj\n%s\nendobj\n" % (n, body.encode() if isinstance(body, str) else body)


class Pdf:
    def __init__(self):
        self.buf = bytearray(HEADER)
        self.offs = {}

    def add(self, n, raw):
        self.offs[n] = len(self.buf)
        self.buf += raw

    def xref_table(self, size, prev=None):
        """Classic xref + trailer covering objects 0..size-1 (missing = free).
        Returns (xref_offset, position_of_prev_digits_or_None)."""
        off = len(self.buf)
        self.buf += b"xref\n0 %d\n" % size
        for i in range(size):
            if i == 0 or i not in self.offs:
                self.buf += b"0000000000 65535 f \n"
            else:
                self.buf += b"%010d 00000 n \n" % self.offs[i]
        self.buf += b"trailer\n<< /Size %d /Root 1 0 R" % size
        pos = None
        if prev is not None:
            self.buf += b" /Prev "
            pos = len(self.buf)
            self.buf += b"%010d" % prev
        self.buf += b" >>\n"
        return off, pos

    def xref_stream(self, num, size, types, root=1, prev=None, flate=False):
        """Xref stream object `num`, W [1 4 2], uncompressed (no /Filter) unless `flate`
        (then /FlateDecode through the deterministic `zdeflate`).
        types: {objnum: (1, offset, 0) | (2, container, index)}; the stream itself is added.
        `prev`: a `/Prev` written as 10 digits (patchable); its position is kept in
        `self.prev_pos`."""
        off = len(self.buf)
        types = dict(types)
        types[num] = (1, off, 0)
        data = b"".join(struct.pack(">BIH", *((0, 0, 65535) if i == 0 or i not in types
                                               else types[i])) for i in range(size))
        d = "/Type /XRef /Size %d /W [1 4 2] /Root %d 0 R" % (size, root)
        self.prev_pos = None
        if prev is not None:
            self.prev_pos = off + len(b"%d 0 obj\n<< " % num) + len(d) + len(" /Prev ")
            d += " /Prev %010d" % prev
        if flate:
            d += " /Filter /FlateDecode"
            data = zdeflate(data)
        self.add(num, stream_obj(num, d, data))
        return off

    def patch(self, pos, value):
        self.buf[pos:pos + 10] = b"%010d" % value

    def finish(self, startxref):
        self.buf += b"startxref\n%d\n%%%%EOF\n" % startxref
        return bytes(self.buf)


def basic_objs(p, pages_kids="[3 0 R]", extra_catalog="", content=b"BT /F1 24 Tf 72 700 Td (Hello) Tj ET",
               page_extra="", resources="<< /Font << /F1 5 0 R >> >>", content_obj=None):
    p.add(1, plain_obj(1, "<< /Type /Catalog /Pages 2 0 R %s>>" % extra_catalog))
    p.add(2, plain_obj(2, "<< /Type /Pages /Kids %s /Count 1 >>" % pages_kids))
    p.add(3, plain_obj(3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R "
                          "/Resources %s %s>>" % (resources, page_extra)))
    p.add(4, content_obj if content_obj is not None else stream_obj(4, "", content))
    p.add(5, plain_obj(5, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"))


def minimal_valid():
    p = Pdf()
    basic_objs(p)
    x, _ = p.xref_table(6)
    return p.finish(x)


def xref_prev_cycle():
    # Section B (earlier) /Prev -> A; section A (last, startxref) /Prev -> B.
    p = Pdf()
    basic_objs(p)
    b, bpos = p.xref_table(6, prev=0)
    # incremental update between the two sections
    p.add(5, plain_obj(5, "<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>"))
    a, apos = p.xref_table(6, prev=b)
    p.patch(bpos, a)
    return p.finish(a)


def xref_prev_self():
    p = Pdf()
    basic_objs(p)
    # Prev must equal this section's own offset, known before writing it.
    off = len(p.buf)
    x, pos = p.xref_table(6, prev=off)
    assert x == off
    return p.finish(x)


def xrefstm_prev_self():
    # Task 22.3 (G2): an xref stream whose /Prev is its own offset. Its decode is charged to
    # the document budget, so under a small `maxDecodedTotalBytes` the strict path stops with
    # `limitExceeded .decodedTotalBytes` before it meets the revisit; that error is final, so
    # the file must not open through repair (which would find every object).
    p = Pdf()
    basic_objs(p)
    types = {i: (1, p.offs[i], 0) for i in (1, 2, 3, 4, 5)}
    off = len(p.buf)
    x = p.xref_stream(6, 7, types, prev=off)
    assert x == off
    return p.finish(x)


def xrefstm_prev_cycle():
    # Task 22.3 (G2): two xref-stream revisions whose /Prev point at each other (stream 6,
    # the older, /Prev -> stream 7; stream 7, at startxref, /Prev -> stream 6), with an
    # incremental update of object 5 between them. A budget between the two decodes stops
    # the strict path at the second stream, before the revisit.
    p = Pdf()
    basic_objs(p)
    types = {i: (1, p.offs[i], 0) for i in (1, 2, 3, 4, 5)}
    b = p.xref_stream(6, 8, types, prev=0)
    bpos = p.prev_pos
    p.add(5, plain_obj(5, "<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>"))
    types = {i: (1, p.offs[i], 0) for i in (1, 2, 3, 4, 5, 6)}
    a = p.xref_stream(7, 8, types, prev=b)
    p.patch(bpos, a)
    return p.finish(a)


def length_self_ref():
    p = Pdf()
    basic_objs(p, content_obj=stream_obj(4, "", b"BT /F1 24 Tf 72 700 Td (Hello) Tj ET", length="4 0 R"))
    x, _ = p.xref_table(6)
    return p.finish(x)


def length_mutual():
    # Stream A (obj 4): /Length 6 0 R.  Obj 6 lives in ObjStm 5, whose own /Length is 4 0 R
    # (stream A's length).  Resolving A's length needs ObjStm 5, whose decoding needs A's length.
    p = Pdf()
    p.add(1, plain_obj(1, "<< /Type /Catalog /Pages 2 0 R >>"))
    p.add(2, plain_obj(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"))
    p.add(3, plain_obj(3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R "
                          "/Resources << >> >>"))
    p.add(4, stream_obj(4, "", b"0 0 m 10 10 l S", length="6 0 R"))
    hdr = b"6 0 "
    p.add(5, stream_obj(5, "/Type /ObjStm /N 1 /First %d" % len(hdr), hdr + b"15", length="4 0 R"))
    types = {i: (1, p.offs[i], 0) for i in (1, 2, 3, 4, 5)}
    types[6] = (2, 5, 0)
    x = p.xref_stream(7, 8, types)
    return p.finish(x)


def pages_kids_cycle():
    p = Pdf()
    basic_objs(p, pages_kids="[3 0 R 2 0 R]")  # second kid is the root /Pages node itself
    x, _ = p.xref_table(6)
    return p.finish(x)


def xobject_recursive():
    p = Pdf()
    form = stream_obj(6, "/Type /XObject /Subtype /Form /BBox [0 0 100 100] "
                         "/Resources << /XObject << /Fm1 6 0 R >> >>", b"/Fm1 Do")
    basic_objs(p, content=b"/Fm1 Do", resources="<< /XObject << /Fm1 6 0 R >> >>")
    p.add(6, form)
    x, _ = p.xref_table(7)
    return p.finish(x)


def xobject_mutual():
    # Fm1 (6) draws Fm2 (7), which draws Fm1: mutual recursion through two forms.
    p = Pdf()
    basic_objs(p, content=b"/Fm1 Do", resources="<< /XObject << /Fm1 6 0 R >> >>")
    p.add(6, stream_obj(6, "/Type /XObject /Subtype /Form /BBox [0 0 100 100] "
                           "/Resources << /XObject << /Fm2 7 0 R >> >>", b"0 0 10 10 re f /Fm2 Do"))
    p.add(7, stream_obj(7, "/Type /XObject /Subtype /Form /BBox [0 0 100 100] "
                           "/Resources << /XObject << /Fm1 6 0 R >> >>", b"5 5 10 10 re f /Fm1 Do"))
    x, _ = p.xref_table(8)
    return p.finish(x)


FANOUT_DEPTH = 8
FANOUT_WIDTH = 16


def xobject_fanout():
    # "Billion laughs" through forms: form k (k = 0..7, objects 6..13) invokes form k+1
    # FANOUT_WIDTH times; the last form fills a rectangle. No cycle and only 8 levels (below
    # the nesting fuel), but 16^8 ≈ 4.3e9 form expansions: only a global operator budget
    # (Limits.maxOpsPerPage) stops it.
    p = Pdf()
    basic_objs(p, content=b"/F0 Do", resources="<< /XObject << /F0 6 0 R >> >>")
    for k in range(FANOUT_DEPTH):
        n = 6 + k
        if k + 1 < FANOUT_DEPTH:
            data = b" ".join([b"/F Do"] * FANOUT_WIDTH)
            res = "/Resources << /XObject << /F %d 0 R >> >>" % (n + 1)
        else:
            data = b"0 0 1 1 re f"
            res = ""
        p.add(n, stream_obj(n, "/Type /XObject /Subtype /Form /BBox [0 0 1 1] %s" % res, data))
    x, _ = p.xref_table(6 + FANOUT_DEPTH)
    return p.finish(x)


def objstm_self_container():
    # Xref stream says object 5 is object 0 of object stream 5 (itself).
    # Object 5 is referenced by the page (/Rotate 5 0 R) so a resolver must follow it.
    p = Pdf()
    p.add(1, plain_obj(1, "<< /Type /Catalog /Pages 2 0 R >>"))
    p.add(2, plain_obj(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"))
    p.add(3, plain_obj(3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Rotate 5 0 R "
                          "/Resources << >> >>"))
    types = {i: (1, p.offs[i], 0) for i in (1, 2, 3)}
    types[5] = (2, 5, 0)
    x = p.xref_stream(4, 6, types)
    return p.finish(x)


def deep_nesting():
    p = Pdf()
    deep = b"[" * DEEP + b"]" * DEEP
    p.add(1, plain_obj(1, "<< /Type /Catalog /Pages 2 0 R /Deep 6 0 R >>"))
    p.add(2, plain_obj(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"))
    p.add(3, plain_obj(3, "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << >> >>"))
    p.add(6, plain_obj(6, deep))
    x, _ = p.xref_table(7)
    return p.finish(x)


def objstm(n, members, count=None):
    """Uncompressed object stream `n` holding `members` [(num, direct object)]; `count`
    overrides /N (default: the number of members)."""
    pairs, body = [], b""
    for num, obj in members:
        pairs.append(b"%d %d" % (num, len(body)))
        body += obj.encode() + b"\n"
    hdr = b" ".join(pairs) + b"\n"
    cnt = len(members) if count is None else count
    return stream_obj(n, "/Type /ObjStm /N %d /First %d" % (cnt, len(hdr)), hdr + body)


PAGES2 = "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"
PAGE3 = "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << >> >>"


def repair_only(*objs):
    """A catalog (object 1, classic) and `objs` [(num, raw)], with NO cross-reference data
    and no trailer: only the repair path (task 12.7e, rule R6) can open it."""
    p = Pdf()
    p.add(1, plain_obj(1, "<< /Type /Catalog /Pages 2 0 R >>"))
    for n, raw in objs:
        p.add(n, raw)
    p.buf += b"%%EOF\n"
    return bytes(p.buf)


def objstm_n_overflow():
    # /N claims 1000 members but the header holds 2 pairs: the strict header check rejects
    # the container, R6 adds nothing (objects 2 and 3 stay undefined).
    return repair_only((4, objstm(4, [(2, PAGES2), (3, PAGE3)], count=1000)))


def objstm_dup_claim():
    # Containers 4 and 6 both list object 3 (different page sizes); the newest (6) wins.
    page_b = "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] /Resources << >> >>"
    return repair_only((4, objstm(4, [(2, PAGES2), (3, PAGE3)])),
                       (6, objstm(6, [(3, page_b)])))


def objstm_nested():
    # Container 4 lists object 6, which is itself a (classic) container, and object 5, an
    # object-stream dictionary that exists only inside 4 (a compressed "container"), and
    # holds the full text of a third container (object 7) inside a string member. R6 keeps 6
    # in use with its own members (3), gives 5 a compressed entry, never reads 5 or 7 as
    # containers, and 7 is no scan hit (the scan jumps over container 4).
    inner7 = objstm(7, [(2, "<< /Type /Pages /Kids [] /Count 0 >>")]).decode("latin-1")
    return repair_only(
        (4, objstm(4, [(6, "<< >>"), (5, "<< /Type /ObjStm /N 1 /First 4 >>"), (2, PAGES2),
                       (8, "(" + inner7.replace("(", "").replace(")", "") + ")")])),
        (6, objstm(6, [(3, PAGE3)])))


def objstm_huge_n():
    # /N at limits.maxObjects (8388607) with a 2-pair header: the header parse stops at the
    # end of the header data; /N above it: limitExceeded before any decode. Neither adds.
    return repair_only((4, objstm(4, [(2, PAGES2), (3, PAGE3)], count=8388607)),
                       (6, objstm(6, [(9, "1")], count=99999999)))


# ---------------------------------------------------------------------------------------------
# Long-structure files (task 13.5; Plan.md section 6 Phase 13, M13 part 1). Each one is a long
# but otherwise well-formed structure: a 1M-segment path, 100k-key dictionaries, 2,000 stacked
# clips, many full-page fills, and one file per super-linear probe of the scaling suite
# (SRC/LEAN/TEST/Tests/Scaling.lean). SRC/LEAN/TEST/Tests/Adversarial.lean (`longFiles`) records the outcome and a time
# budget per stage for each.
#
# Compression goes through `zdeflate`, a small DEFLATE encoder (RFC 1951 dynamic-Huffman block,
# greedy LZ77) written here, so the bytes do not depend on the zlib Python links against (the
# bombs corpus does depend on it). The stdlib zlib is used only to check the encoder's output
# (`zlib.decompress` round trip) and for the Adler-32 checksum.
# ---------------------------------------------------------------------------------------------

_LEN_BASE = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99,
             115, 131, 163, 195, 227, 258]
_LEN_EXTRA = [0] * 8 + [1] * 4 + [2] * 4 + [3] * 4 + [4] * 4 + [5] * 4 + [0]
_DIST_BASE = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025,
              1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
_DIST_EXTRA = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11,
               12, 12, 13, 13]
_CL_ORDER = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]


def _len_code(ln):
    """(symbol 257..285, extra value, extra bits) of match length `ln` (3..258)."""
    if ln == 258:
        return 285, 0, 0
    c = 0
    while c + 1 < 28 and _LEN_BASE[c + 1] <= ln:
        c += 1
    return 257 + c, ln - _LEN_BASE[c], _LEN_EXTRA[c]


def _dist_code(d):
    """(code 0..29, extra value, extra bits) of distance `d` (1..32768)."""
    c = 0
    while c + 1 < 30 and _DIST_BASE[c + 1] <= d:
        c += 1
    return c, d - _DIST_BASE[c], _DIST_EXTRA[c]


_LENS = [None] * 3 + [_len_code(ln) for ln in range(3, 259)]


def _huff_lengths(freq, limit):
    """Code lengths of a Huffman code for `freq` with no length above `limit` (frequencies are
    halved until the code fits); deterministic: ties broken by creation order. At least two
    symbols must have a nonzero frequency."""
    f = list(freq)
    while True:
        heap = [(x, i, (i,)) for i, x in enumerate(f) if x > 0]
        heapq.heapify(heap)
        lens = [0] * len(f)
        uid = len(f)
        while len(heap) > 1:
            a = heapq.heappop(heap)
            b = heapq.heappop(heap)
            for s in a[2] + b[2]:
                lens[s] += 1
            heapq.heappush(heap, (a[0] + b[0], uid, a[2] + b[2]))
            uid += 1
        if max(lens) <= limit:
            return lens
        f = [max(1, x // 2) if x > 0 else 0 for x in f]


def _canon(lens):
    """Canonical Huffman codes (RFC 1951 section 3.2.2) for `lens`, bit-reversed for an
    LSB-first writer: [(code, bits)]."""
    mx = max(lens)
    bl_count = [0] * (mx + 1)
    for ln in lens:
        if ln:
            bl_count[ln] += 1
    code, nxt = 0, [0] * (mx + 2)
    for b in range(1, mx + 1):
        code = (code + bl_count[b - 1]) << 1
        nxt[b] = code
    out = []
    for ln in lens:
        if ln:
            out.append((_rev(nxt[ln], ln), ln))
            nxt[ln] += 1
        else:
            out.append((0, 0))
    return out


def _rev(v, k):
    """The `k` low bits of `v` in reverse order (Huffman codes are sent MSB first)."""
    r = 0
    for _ in range(k):
        r = (r << 1) | (v & 1)
        v >>= 1
    return r


class _Bits:
    """LSB-first bit writer."""
    def __init__(self):
        self.out = bytearray()
        self.acc = 0
        self.n = 0

    def put(self, v, k):
        self.acc |= v << self.n
        self.n += k
        if self.n >= 64:
            while self.n >= 8:
                self.out.append(self.acc & 255)
                self.acc >>= 8
                self.n -= 8

    def done(self):
        while self.n > 0:
            self.out.append(self.acc & 255)
            self.acc >>= 8
            self.n -= 8
        return bytes(self.out)


def _mlen(data, i, j, m):
    """Length of the common prefix (at most `m`) of data[i:] and data[j:]."""
    if data[i:i + m] == data[j:j + m]:
        return m
    lo, hi = 0, m
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if data[i:i + mid] == data[j:j + mid]:
            lo = mid
        else:
            hi = mid
    return lo


def _lz77(data, hints):
    """Greedy LZ77 tokens of `data`: a byte (literal) or (length, distance), over the last
    occurrence of each 4-byte string and the distances in `hints`."""
    toks = []
    n = len(data)
    last = {}
    i = 0
    while i < n:
        bl, bd = 0, 0
        if i + 4 <= n:
            k4 = data[i:i + 4]
            m = min(258, n - i)
            j = last.get(k4)
            cands = list(hints)
            if j is not None:
                cands.append(i - j)
            for d in cands:
                if 0 < d <= i and d <= 32768 and data[i - d:i - d + 4] == k4:
                    ln = _mlen(data, i, i - d, m)
                    if ln > bl:
                        bl, bd = ln, d
            last[k4] = i
        if bl >= 4:
            toks.append((bl, bd))
            if bl < 32:
                for q in range(i + 1, min(i + bl, n - 3)):
                    last[data[q:q + 4]] = q
            i += bl
        else:
            toks.append(data[i])
            i += 1
    return toks


def _cl_runs(lens):
    """Run-length coding of a code-length sequence: [(symbol 0..18, extra value, extra bits)]."""
    out = []
    i = 0
    while i < len(lens):
        v = lens[i]
        r = 1
        while i + r < len(lens) and lens[i + r] == v:
            r += 1
        i += r
        if v == 0:
            while r >= 11:
                k = min(r, 138)
                out.append((18, k - 11, 7))
                r -= k
            if r >= 3:
                out.append((17, r - 3, 3))
                r = 0
            out.extend([(0, 0, 0)] * r)
        else:
            out.append((v, 0, 0))
            r -= 1
            while r >= 3:
                k = min(r, 6)
                out.append((16, k - 3, 2))
                r -= k
            out.extend([(v, 0, 0)] * r)
    return out


_zcache = {}


def zdeflate(data, hints=(), toks=None):
    """zlib stream (RFC 1950) of `data`: one dynamic-Huffman DEFLATE block (RFC 1951) over
    greedy LZ77 tokens (`_lz77`; `hints` are extra match distances, e.g. the period of a
    repeated pattern), or over the given tokens `toks` (which must spell `data`).
    Deterministic and independent of the zlib library; checked by a round trip through
    `zlib.decompress`."""
    key = (hashlib.sha256(data).digest(), tuple(hints))
    if key in _zcache:
        return _zcache[key]
    if toks is None:
        toks = _lz77(data, hints)
    lf, df = [0] * 286, [0] * 30
    lf[256] = 1
    lf[0] = max(lf[0], 1)          # at least two literal/length codes
    df[0] = df[1] = 1              # at least two distance codes (a complete code)
    for t in toks:
        if isinstance(t, int):
            lf[t] += 1
        else:
            lf[_LENS[t[0]][0]] += 1
            df[_dist_code(t[1])[0]] += 1
    ll, dl = _huff_lengths(lf, 15), _huff_lengths(df, 15)
    nlit = max(257, max(i for i, x in enumerate(ll) if x) + 1)
    ndist = max(1, max(i for i, x in enumerate(dl) if x) + 1)
    runs = _cl_runs(ll[:nlit] + dl[:ndist])
    cf = [0] * 19
    for s, _, _ in runs:
        cf[s] += 1
    if sum(1 for x in cf if x) < 2:
        cf[0 if cf[0] == 0 else 1] += 1
    cl = _huff_lengths(cf, 7)
    ncl = max(4, max(k + 1 for k, s in enumerate(_CL_ORDER) if cl[s]))
    lc, dc, cc = _canon(ll), _canon(dl), _canon(cl)
    bw = _Bits()
    bw.put(1, 1)   # BFINAL
    bw.put(2, 2)   # BTYPE 10: dynamic Huffman
    bw.put(nlit - 257, 5)
    bw.put(ndist - 1, 5)
    bw.put(ncl - 4, 4)
    for k in range(ncl):
        bw.put(cl[_CL_ORDER[k]], 3)
    for s, v, b in runs:
        bw.put(*cc[s])
        if b:
            bw.put(v, b)
    dcache = {}
    for t in toks:
        if isinstance(t, int):
            bw.put(*lc[t])
        else:
            s, v, b = _LENS[t[0]]
            bw.put(*lc[s])
            if b:
                bw.put(v, b)
            if t[1] not in dcache:
                dcache[t[1]] = _dist_code(t[1])
            c, v, b = dcache[t[1]]
            bw.put(*dc[c])
            if b:
                bw.put(v, b)
    bw.put(*lc[256])
    out = b"\x78\x01" + bw.done() + struct.pack(">I", zlib.adler32(data))
    assert zlib.decompress(out) == data, "zdeflate round trip failed"
    _zcache[key] = out
    return out


def zstream(n, dict_inner, data, hints=()):
    """Stream object `n` with /Filter /FlateDecode over `data`."""
    return stream_obj(n, (dict_inner + " /Filter /FlateDecode").strip(), zdeflate(data, hints))


def objstm_z(n, members):
    """Flate object stream `n` holding `members` [(num, direct object text)]."""
    pairs, parts, size = [], [], 0
    for num, obj in members:
        pairs.append(b"%d %d" % (num, size))
        b = (obj if isinstance(obj, bytes) else obj.encode()) + b"\n"
        parts.append(b)
        size += len(b)
    hdr = b" ".join(pairs) + b"\n"
    return zstream(n, "/Type /ObjStm /N %d /First %d" % (len(members), len(hdr)),
                   hdr + b"".join(parts))


OBJSTM_CHUNK = 1000


def xs_doc(plain, packed, chunk=OBJSTM_CHUNK):
    """A PDF 1.5-style file: `plain` [(num, raw object bytes)] as classic objects, `packed`
    [(num, body text)] in Flate object streams of at most `chunk` members each (numbered after
    every other object), then a Flate cross-reference stream (the last object). Root is 1."""
    p = Pdf()
    types = {}
    for num, raw in plain:
        p.add(num, raw)
        types[num] = (1, p.offs[num], 0)
    nxt = max([num for num, _ in plain] + [num for num, _ in packed]) + 1
    for c in range(0, len(packed), chunk):
        part = packed[c:c + chunk]
        cn = nxt
        nxt += 1
        p.add(cn, objstm_z(cn, part))
        types[cn] = (1, p.offs[cn], 0)
        for k, (num, _) in enumerate(part):
            types[num] = (2, cn, k)
    x = p.xref_stream(nxt, nxt + 1, types, flate=True)
    return p.finish(x)


LETTER = "[0 0 612 792]"
HELV = "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
HELLO = b"BT /F1 24 Tf 72 700 Td (Hello) Tj ET\n"


def page_doc(content, resources="<< /Font << /F1 5 0 R >> >>", catalog_extra="", page_extra="",
             extra=(), box=LETTER, hints=(), chunk=OBJSTM_CHUNK):
    """One Letter page: catalog 1, pages 2, page 3 and font 5 packed in an object stream,
    the content 4 a Flate stream, then `extra` [(num, body text)] packed too (object streams
    of at most `chunk` members)."""
    packed = [(1, "<< /Type /Catalog /Pages 2 0 R %s>>" % catalog_extra),
              (2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
              (3, "<< /Type /Page /Parent 2 0 R /MediaBox %s /Contents 4 0 R /Resources %s %s>>"
               % (box, resources, page_extra)),
              (5, HELV)] + list(extra)
    return xs_doc([(4, zstream(4, "", content, hints))], packed, chunk=chunk)


def keys(n):
    """`n` distinct name keys `/K0` .. with the value 0 (text)."""
    return "".join("/K%d 0 " % i for i in range(n))


LONG_PATH_SEGMENTS = 1_000_000
LONG_PATH_PERIOD = 1000


def long_path():
    # One path of 1,000,000 `l` segments (a 1,000-point zig-zag over the page, repeated)
    # closed by one fill: the path builder (13.1) and the fill's edge table.
    period = b"".join(b"%d %d l\n" % (6 + (j * 37) % 600, 6 + (j * 53) % 780)
                      for j in range(LONG_PATH_PERIOD))
    content = (b"0 0 1 rg\n6 6 m\n" + period * (LONG_PATH_SEGMENTS // LONG_PATH_PERIOD) + b"f\n")
    return page_doc(content, resources="<< >>", hints=(len(period),))


LONG_STROKE_SEGMENTS = 1_000_000


def long_stroke(n=LONG_STROKE_SEGMENTS):
    # The zig-zag of `long_path` (n `l` segments, a whole number of 1,000-point periods)
    # stroked once with the default 1-unit line (13.46): the fill of the stroke outline is
    # charged to the render work allowance, so the render ends in `limitExceeded .renderWork`
    # without rasterizing the outline.
    period = b"".join(b"%d %d l\n" % (6 + (j * 37) % 600, 6 + (j * 53) % 780)
                      for j in range(LONG_PATH_PERIOD))
    content = (b"0 0 1 RG\n6 6 m\n" + period * (n // LONG_PATH_PERIOD) + b"S\n")
    return page_doc(content, resources="<< >>", hints=(len(period),))


def zigzag(n=LONG_STROKE_SEGMENTS):
    """The zig-zag of `long_path` as one stroked subpath of n `l` segments, and its period."""
    period = b"".join(b"%d %d l\n" % (6 + (j * 37) % 600, 6 + (j * 53) % 780)
                      for j in range(LONG_PATH_PERIOD))
    return b"6 6 m\n" + period * (n // LONG_PATH_PERIOD) + b"S\n", period


SHADING_PATTERN = ("<< /PatternType 2 /Shading << /ShadingType 2 /ColorSpace /DeviceRGB "
                   "/Coords [0 0 612 0] /Function << /FunctionType 2 /Domain [0 1] /C0 [1 0 0] "
                   "/C1 [0 0 1] /N 1 >> >> >>")


def pattern_stroke(tiling):
    # The long-stroke zig-zag stroked with a pattern colour `/Pattern CS /P0 SCN` (13.56: the
    # pattern stroker streams the outline as the solid one): a shading pattern (axial, packed
    # in the object stream) or a coloured tiling pattern (a plain stream object 6).
    path, period = zigzag()
    content = b"/Pattern CS /P0 SCN\n" + path
    packed = [(1, "<< /Type /Catalog /Pages 2 0 R >>"),
              (2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
              (3, "<< /Type /Page /Parent 2 0 R /MediaBox %s /Contents 4 0 R "
                  "/Resources << /Pattern << /P0 6 0 R >> >> >>" % LETTER)]
    plain = [(4, zstream(4, "", content, (len(period),)))]
    if tiling:
        plain.append((6, stream_obj(6, "/PatternType 1 /PaintType 1 /TilingType 1 "
                                       "/BBox [0 0 10 10] /XStep 10 /YStep 10 /Resources << >>",
                                    b"1 0 0 rg 0 0 5 5 re f\n")))
    else:
        packed.append((6, SHADING_PATTERN))
    return xs_doc(plain, packed)


def long_stroke_shading():
    return pattern_stroke(False)


def long_stroke_tiling():
    return pattern_stroke(True)


def dashed_stroke(dash):
    # The long-stroke zig-zag stroked with the dash pattern `dash` (13.58: dashed strokes are
    # streamed; `Limits.maxDashSteps` = 100,000 bounds the dash walk, above it the path is
    # stroked solid).
    path, period = zigzag()
    return page_doc(b"0 0 1 RG\n" + dash + b" 0 d\n" + path, resources="<< >>",
                    hints=(len(period),))


def long_stroke_dashed():
    # `[2000 1000] 0 d`: the subpath is about 1.38e8 units long, so its dash estimate
    # (2 * (floor(len / 3000) + 2) + 2 = 92,224) is within the 100,000 dash steps and the walk
    # runs (about 46,000 dashes of ~14 segments each).
    return dashed_stroke(b"[2000 1000]")


def long_stroke_dashed_solid():
    # `[3 2] 0 d`: the estimate is far above the dash budget, so the path is stroked solid
    # after the estimate pass.
    return dashed_stroke(b"[3 2]")

LONG_TEXT_GLYPHS = 32_000


def long_stroked_text(n=LONG_TEXT_GLYPHS):
    # One `1 Tr` text run of n glyphs `A` of SRC/TEST/fonts/tiny.ttf (embedded /FontFile2), 700 pt
    # with Tc -420 (zero advance: every glyph on one spot), stroked (13.51): the fill of the
    # stroke outline is charged to the render work allowance, and the outline is built against
    # what is left of it (13.54), so the render ends in `limitExceeded .renderWork` without
    # building or rasterizing the whole outline.
    with open(os.path.join(HERE, "..", "fonts", "tiny.ttf"), "rb") as f:
        ttf = f.read()
    content = b"BT /F1 700 Tf -420 Tc 1 Tr 2 w 0 0 1 RG 100 100 Td (" + b"A" * n + b") Tj ET\n"
    packed = [(1, "<< /Type /Catalog /Pages 2 0 R >>"),
              (2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
              (3, "<< /Type /Page /Parent 2 0 R /MediaBox %s /Contents 4 0 R "
                  "/Resources << /Font << /F1 5 0 R >> >> >>" % LETTER),
              (5, "<< /Type /Font /Subtype /TrueType /BaseFont /LeanPdfTiny /FirstChar 65"
                  " /LastChar 65 /Widths [600] /Encoding /WinAnsiEncoding /FontDescriptor 6 0 R >>"),
              (6, "<< /Type /FontDescriptor /FontName /LeanPdfTiny /Flags 32 /FontFile2 7 0 R >>")]
    return xs_doc([(4, zstream(4, "", content, (1,))),
                   (7, zstream(7, "/Length1 %d" % len(ttf), ttf))], packed)


WIDE_KEYS = 100_000


def wide_dict():
    # The catalog (packed in an object stream) has 100,000 distinct keys (13.2).
    return page_doc(HELLO, catalog_extra=keys(WIDE_KEYS))


def wide_inline_dict():
    # An inline image whose dictionary has 100,000 distinct keys (13.2, the inline path).
    content = (HELLO + b"q 100 0 0 100 72 500 cm BI /W 1 /H 1 /BPC 8 /CS /G "
               + keys(WIDE_KEYS).encode() + b"ID \x80 EI Q\n")
    return page_doc(content)


CLIP_STACK = 2000


def clip_stack():
    # 2,000 nested clips (quadrilaterals, each a little different) under one `q`, then one
    # full-page fill: the clip-mask work (13.4c) runs into the render work allowance (13.4b).
    clips = b"".join(b"%d %d m %d %d l %d %d l %d %d l h W n\n"
                     % (i % 50, i % 37, 612 - i % 43, i % 29, 612 - i % 31, 792 - i % 47,
                        i % 41, 792 - i % 53) for i in range(CLIP_STACK))
    return page_doc(b"q\n" + clips + b"0 0 1 rg 0 0 612 792 re f\nQ\n", resources="<< >>")


FULL_FILLS = 10_000


def full_fills():
    # 10,000 full-page fills in changing colours: each one costs a page of pixel work, so the
    # render work allowance (13.4b) stops the render.
    fills = b"".join(b"%d %d %d rg 0 0 612 792 re f\n" % (i % 2, i // 2 % 2, i // 4 % 2)
                     for i in range(FULL_FILLS))
    return page_doc(fills, resources="<< >>", hints=(len(fills) // FULL_FILLS * 8,))


PAGE_KIDS = 30_000


def page_tree_kids():
    # A root /Pages node with 30,000 kids, all pages packed in object streams of 1,000 members
    # (13.22; 13.5 used streams of 100, the size qpdf uses, while every page fetch on the text
    # and render paths decoded its whole container: fixed by 13.37, restored by 13.38).
    kids = " ".join("%d 0 R" % (3 + i) for i in range(PAGE_KIDS))
    packed = [(1, "<< /Type /Catalog /Pages 2 0 R >>"),
              (2, "<< /Type /Pages /MediaBox [0 0 10 10] /Count %d /Kids [%s] >>" % (PAGE_KIDS, kids))]
    packed += [(3 + i, "<< /Type /Page /Parent 2 0 R >>") for i in range(PAGE_KIDS)]
    return xs_doc([], packed)


OBJSTM_PAGES = 7500


def objstm_pages():
    # 7,500 pages, the catalog and the page tree all in one object stream (13.37: every page
    # fetch on the text and render paths decoded the whole container, 34 s for a pass).
    kids = " ".join("%d 0 R" % (3 + i) for i in range(OBJSTM_PAGES))
    packed = [(1, "<< /Type /Catalog /Pages 2 0 R >>"),
              (2, "<< /Type /Pages /MediaBox [0 0 10 10] /Count %d /Kids [%s] >>"
               % (OBJSTM_PAGES, kids))]
    packed += [(3 + i, "<< /Type /Page /Parent 2 0 R >>") for i in range(OBJSTM_PAGES)]
    return xs_doc([], packed, chunk=len(packed))


REVISIONS = 4000


def many_revisions():
    # 4,000 incremental updates (the default limit Limits.maxRevisions is 4,096): revision i
    # rewrites object 6 (referenced from the catalog) and adds object 7 + i (13.23, 13.30: the
    # merged list grows by one object per revision). Only the last revision has `startxref`
    # (the chain is walked from there through /Prev), which keeps the file small.
    p = Pdf()
    basic_objs(p, content=HELLO, extra_catalog="/Rev 6 0 R ")
    p.add(6, plain_obj(6, "0"))
    prev, _ = p.xref_table(7)
    for i in range(REVISIONS):
        o6 = len(p.buf)
        p.buf += plain_obj(6, "%d" % (i + 1))
        num = 7 + i
        on = len(p.buf)
        p.buf += plain_obj(num, "%d" % i)
        x = len(p.buf)
        p.buf += (b"xref\n6 2\n%010d 00000 n \n%010d 00000 n \n" % (o6, on)
                  if num == 7 else
                  b"xref\n6 1\n%010d 00000 n \n%d 1\n%010d 00000 n \n" % (o6, num, on))
        p.buf += b"trailer\n<< /Size %d /Root 1 0 R /Prev %d >>\n" % (num + 1, prev)
        prev = x
    return p.finish(prev)


LOOKUPS = 30_000
XOBJECT_LOOKUPS = LOOKUPS   # below the form-expansion cap Limits.maxFormsPerPage = 100,000


def grid(i):
    """A position on the Letter page for item `i`."""
    return 20 + (i * 7) % 570, 20 + (i * 13 // 7) % 750


def lookups_font(n=None, indirect=False):
    # 30,000 `Tf` lookups into a 30,000-entry /Font dictionary, all naming the same font
    # (13.24, 13.31); `indirect`: the /Font dictionary is an object of its own
    # (/Resources << /Font 6 0 R >>).
    n = LOOKUPS if n is None else n
    body = "".join("/R%d 10 Tf (a) Tj " % i for i in range(n)).encode()
    fonts = "<< %s>>" % "".join("/R%d 5 0 R " % i for i in range(n))
    if indirect:
        return page_doc(b"BT 0 400 Td " + body + b"ET\n", resources="<< /Font 6 0 R >>",
                        extra=[(6, fonts)])
    return page_doc(b"BT 0 400 Td " + body + b"ET\n", resources="<< /Font %s >>" % fonts)


FONT_INDIRECT_LOOKUPS = LOOKUPS


def lookups_font_indirect():
    # As lookups-font.pdf with an indirect /Font dictionary (13.31's indirect categories). 13.5
    # cut it to 1,000 lookups while it was quadratic (30,000 ran over 6 minutes); linear since
    # 13.33's per-frame category cache, restored to 30,000 by 13.38.
    return lookups_font(FONT_INDIRECT_LOOKUPS, indirect=True)


def lookups_xobject():
    # 30,000 `Do` lookups into a 30,000-entry /XObject dictionary, all the same tiny form.
    body = "".join("/R%d Do " % i for i in range(XOBJECT_LOOKUPS)).encode()
    res = "<< /XObject << %s>> >>" % "".join("/R%d 6 0 R " % i for i in range(XOBJECT_LOOKUPS))
    packed = [(1, "<< /Type /Catalog /Pages 2 0 R >>"),
              (2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
              (3, "<< /Type /Page /Parent 2 0 R /MediaBox %s /Contents 4 0 R /Resources %s >>"
               % (LETTER, res))]
    form = stream_obj(6, "/Type /XObject /Subtype /Form /BBox [0 0 1 1]", b"0 0 1 1 re f")
    return xs_doc([(4, zstream(4, "", body)), (6, form)], packed)


def lookups_extgstate():
    # 30,000 `gs` lookups into a 30,000-entry /ExtGState dictionary, each followed by a
    # small fill (all at one place, which keeps the file small).
    body = "".join("/R%d gs 50 50 5 5 re f\n" % i for i in range(LOOKUPS)).encode()
    res = "<< /ExtGState << %s>> >>" % "".join("/R%d << /ca 0.5 >> " % i
                                                for i in range(LOOKUPS))
    return page_doc(body, resources=res)


def lookups_colorspace():
    # 30,000 `cs` lookups into a 30,000-entry /ColorSpace dictionary (CalGray), each followed
    # by a small fill (all at one place).
    body = "".join("/R%d cs 0.5 sc 50 50 5 5 re f\n" % i for i in range(LOOKUPS)).encode()
    res = "<< /ColorSpace << %s>> >>" % "".join(
        "/R%d [/CalGray << /WhitePoint [0.95 1 1.09] >>] " % i for i in range(LOOKUPS))
    return page_doc(body, resources=res)


DISTINCT_FONTS = 30_000


def distinct_fonts():
    # 30,000 distinct font objects (all Helvetica), each selected once (13.31: the font table;
    # 10,000 in 13.5, restored by 13.38).
    body = "".join("/R%d 10 Tf (a) Tj " % i for i in range(DISTINCT_FONTS)).encode()
    res = "<< /Font << %s>> >>" % "".join("/R%d %d 0 R " % (i, 6 + i) for i in range(DISTINCT_FONTS))
    return page_doc(b"BT 0 400 Td " + body + b"ET\n", resources=res,
                    extra=[(6 + i, HELV) for i in range(DISTINCT_FONTS)])


DEST_NAMES = 30_000
DEST_LINKS = 4096     # the annotations a page is read for (Core.Annot.maxAnnots); 1,000 in 13.5
TREE_NAMES = 30_000   # 10,000 in 13.5
TREE_LINKS = 4096     # 1,000 in 13.5
OBJSTM_LINKS = 5000   # above the 4,096 annotations a page is read for (Core.Annot.maxAnnots)


def links(n, dest):
    """`n` link annotations (objects 6 ..) with destination `dest(i)`, and the /Annots entry."""
    objs = [(6 + i, "<< /Type /Annot /Subtype /Link /Rect [72 72 82 82] /Border [0 0 0] /Dest %s >>"
             % dest(i)) for i in range(n)]
    annots = "/Annots [%s]" % " ".join("%d 0 R" % (6 + i) for i in range(n))
    return objs, annots


def dests_names():
    # 4,096 links to named destinations in a 30,000-entry catalog /Dests dictionary (13.24).
    objs, annots = links(DEST_LINKS, lambda i: "/N%d" % (i * (DEST_NAMES // DEST_LINKS)))
    dests = "/Dests << %s>>" % "".join("/N%d [3 0 R /Fit] " % i
                                       for i in range(DEST_NAMES))
    return page_doc(HELLO, catalog_extra=dests, page_extra=annots, extra=objs)


def dests_name_tree():
    # 4,096 links to string-named destinations in a flat 30,000-entry /Names /Dests name
    # tree (13.31: one tree walk per lookup before).
    n0 = 6 + TREE_LINKS
    objs, annots = links(TREE_LINKS, lambda i: "(N%06d)" % (i * (TREE_NAMES // TREE_LINKS)))
    tree = "<< /Names [%s] >>" % " ".join("(N%06d) [3 0 R /Fit]" % i
                                          for i in range(TREE_NAMES))
    return page_doc(HELLO, catalog_extra="/Names << /Dests %d 0 R >>" % n0, page_extra=annots,
                    extra=objs + [(n0, tree)])


def objstm_annots():
    # 5,000 link annotations, with the catalog, page tree, page and font, all in one object
    # stream, fetched one by one (13.25; 13.37: one container decode per fetch on the text
    # and render paths made this quadratic).
    objs, annots = links(OBJSTM_LINKS, lambda i: "[3 0 R /Fit]")
    return page_doc(HELLO, page_extra=annots, extra=objs, chunk=OBJSTM_LINKS + 4)


CACHE_CONTAINERS = 64
CACHE_SMALL = 1_000_000
CACHE_LARGE = 3 << 20


def objstm_padded(n, members, size):
    """Flate object stream `n` holding `members` [(num, direct object text)], padded with
    spaces to `size` decoded bytes."""
    pairs, parts, off = [], [], 0
    for num, obj in members:
        pairs.append(b"%d %d" % (num, off))
        parts.append(obj.encode() + b"\n")
        off += len(parts[-1])
    hdr = b" ".join(pairs) + b"\n"
    data = hdr + b"".join(parts)
    data += b" " * (size - len(data))
    return zstream(n, "/Type /ObjStm /N %d /First %d" % (len(members), len(hdr)), data, (1,))


def objstm_cache():
    # 64 pages, each with its font dictionary in its own object stream (13.43: the
    # document-lifetime container cache `Doc.objs`, which text and render fetch the fonts
    # through, held every decoded container). The pages are plain objects, so opening decodes
    # no container. With the default 64 MiB cap (`Limits.maxCachedObjStmBytes`) each
    # container's share is 1 MiB: the 32 odd ones (1,000,000 decoded bytes) are kept, the 32
    # even ones (3 MiB) are over their share and kept only in a call's window (13.53). 132 MB decoded
    # in all from 145 KB. Every page draws "Hi" (a shared content stream, plain object 3).
    n = CACHE_CONTAINERS
    p = Pdf()
    types = {}
    kids = " ".join("%d 0 R" % (4 + i) for i in range(n))
    p.add(1, plain_obj(1, "<< /Type /Catalog /Pages 2 0 R >>"))
    p.add(2, plain_obj(2, "<< /Type /Pages /MediaBox [0 0 20 20] /Count %d /Kids [%s] >>"
                       % (n, kids)))
    p.add(3, stream_obj(3, "", b"BT /F1 8 Tf 2 6 Td (Hi) Tj ET"))
    for i in range(n):
        p.add(4 + i, plain_obj(4 + i, "<< /Type /Page /Parent 2 0 R /Contents 3 0 R "
                               "/Resources << /Font << /F1 %d 0 R >> >> >>" % (4 + n + i)))
    for k in range(1, 4 + n):
        types[k] = (1, p.offs[k], 0)
    for i in range(n):
        font, cn = 4 + n + i, 4 + 2 * n + i
        size = CACHE_LARGE if i % 2 == 0 else CACHE_SMALL
        p.add(cn, objstm_padded(cn, [(font, HELV)], size))
        types[cn] = (1, p.offs[cn], 0)
        types[font] = (2, cn, 0)
    x = p.xref_stream(4 + 3 * n, 5 + 3 * n, types, flate=True)
    return p.finish(x)


REDECODE_CONTAINERS = 2
REDECODE_SIZE = 40 << 20
REDECODE_LINKS = 4097   # the 4,096 a page is read for (Core.Annot.maxAnnots) and one more, so
                        # that the writer fuzzer counts a save past the cap as finding F5


def objstm_redecode():
    # 4,097 link annotations split over two object streams of 40 MiB decoded each (13.53):
    # with the default 64 MiB cap (`Limits.maxCachedObjStmBytes`) each container's share of the
    # document's container cache is 32 MiB, so neither is kept, and the annotations alternate
    # between the two containers (annotation i in container i mod 2), so a one-container
    # window would not help either. Before 13.53 every annotation fetch decoded its whole
    # container again (4,096 x 40 MiB). Catalog, page tree, page, content and font are plain
    # objects, so opening decodes no container.
    n = REDECODE_LINKS
    p = Pdf()
    types = {}
    annots = " ".join("%d 0 R" % (6 + i) for i in range(n))
    p.add(1, plain_obj(1, "<< /Type /Catalog /Pages 2 0 R >>"))
    p.add(2, plain_obj(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"))
    p.add(3, plain_obj(3, "<< /Type /Page /Parent 2 0 R /MediaBox %s /Contents 4 0 R "
                       "/Resources << /Font << /F1 5 0 R >> >> /Annots [%s] >>" % (LETTER, annots)))
    p.add(4, stream_obj(4, "", HELLO))
    p.add(5, plain_obj(5, HELV))
    for k in range(1, 6):
        types[k] = (1, p.offs[k], 0)
    c0 = 6 + n
    for c in range(REDECODE_CONTAINERS):
        cn = c0 + c
        members = [(6 + i, "<< /Type /Annot /Subtype /Link /Rect [72 72 82 82] /Border [0 0 0] "
                    "/Dest [3 0 R /Fit] >>") for i in range(c, n, REDECODE_CONTAINERS)]
        p.add(cn, objstm_padded(cn, members, REDECODE_SIZE))
        types[cn] = (1, p.offs[cn], 0)
        for k, (num, _) in enumerate(members):
            types[num] = (2, cn, k)
    nx = c0 + REDECODE_CONTAINERS
    x = p.xref_stream(nx, nx + 1, types, flate=True)
    return p.finish(x)


OVERSHARE_CONTAINERS = 8
OVERSHARE_SIZE = 130 << 20
OVERSHARE_FONTS = 64
OVERSHARE_LINKS = 4097  # past Core.Annot.maxAnnots, as objstm-redecode.pdf (writer fuzzer F5)


def run_tokens(prefix, size):
    """DEFLATE tokens of `prefix` followed by spaces up to `size` bytes: the prefix as
    literals, one space, then matches at distance 1 (no LZ77 search over the padding)."""
    toks = list(prefix)
    left = size - len(prefix)
    if left > 0:
        toks.append(32)
        left -= 1
    while left >= 258:
        toks.append((258, 1))
        left -= 258
    if left >= 3:
        toks.append((left, 1))
    else:
        toks.extend([32] * left)
    return toks


def objstm_double(n, members, size):
    """Object stream `n` holding `members` [(num, direct object text)], padded with spaces to
    `size` decoded bytes, encoded twice with /FlateDecode (`/Filter [/FlateDecode
    /FlateDecode]`): 130 MiB of padding is about 130 KB after one pass, under 1 KB after two."""
    pairs, parts, off = [], [], 0
    for num, obj in members:
        pairs.append(b"%d %d" % (num, off))
        parts.append(obj.encode() + b"\n")
        off += len(parts[-1])
    hdr = b" ".join(pairs) + b"\n"
    prefix = hdr + b"".join(parts)
    data = prefix + b" " * (size - len(prefix))
    inner = zdeflate(data, toks=run_tokens(prefix, size))
    return stream_obj(n, "/Type /ObjStm /N %d /First %d /Filter [/FlateDecode /FlateDecode]"
                      % (len(members), len(hdr)), zdeflate(inner))


def objstm_overshare():
    # Eight object streams of 130 MiB decoded each (13.57): together over the call's decode
    # budget (`Limits.maxDecodedTotalBytes`, 1 GiB), so each is over its 128 MiB share of a
    # call window (13.53) and was decoded again at every fetch. Container k holds font k and
    # link annotation k. The page uses 64 font names (font k mod 8) and lists 4,097 annotation
    # references (annotation i mod 8), so text, render, links and annotation listing fetch
    # from every container many times. Since 13.57 a viewer-path decode of a container is
    # capped at its share (`Doc.shareLimits`, 96 MiB here), so each container is decoded once
    # per document and its members fail with `limitExceeded`. Catalog, page tree, page and
    # content are plain objects, so opening decodes no container. 16 distinct members in all,
    # so that the writer's plain fetch of every object (`Write.Incremental.firstNew`) stays at
    # 16 decodes.
    n = OVERSHARE_CONTAINERS
    font0, annot0, c0 = 5, 5 + n, 5 + 2 * n
    p = Pdf()
    types = {}
    fonts = " ".join("/F%d %d 0 R" % (k, font0 + k % n) for k in range(OVERSHARE_FONTS))
    annots = " ".join("%d 0 R" % (annot0 + i % n) for i in range(OVERSHARE_LINKS))
    content = b"".join(b"BT /F%d 10 Tf %d %d Td (F%d) Tj ET\n"
                       % (k, 72 + 60 * (k % 8), 700 - 40 * (k // 8), k)
                       for k in range(OVERSHARE_FONTS))
    p.add(1, plain_obj(1, "<< /Type /Catalog /Pages 2 0 R >>"))
    p.add(2, plain_obj(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"))
    p.add(3, plain_obj(3, "<< /Type /Page /Parent 2 0 R /MediaBox %s /Contents 4 0 R "
                       "/Resources << /Font << %s >> >> /Annots [%s] >>" % (LETTER, fonts, annots)))
    p.add(4, stream_obj(4, "", content))
    for k in range(1, 5):
        types[k] = (1, p.offs[k], 0)
    for c in range(n):
        cn = c0 + c
        members = [(font0 + c, HELV),
                   (annot0 + c, "<< /Type /Annot /Subtype /Link /Rect [%d 72 %d 82] "
                    "/Border [0 0 0] /Dest [3 0 R /Fit] >>" % (72 + 20 * c, 82 + 20 * c))]
        p.add(cn, objstm_double(cn, members, OVERSHARE_SIZE))
        types[cn] = (1, p.offs[cn], 0)
        for k, (num, _) in enumerate(members):
            types[num] = (2, cn, k)
    nx = c0 + n
    x = p.xref_stream(nx, nx + 1, types, flate=True)
    return p.finish(x)


LONG_NUMBER_DIGITS = 300          # a token of 302 bytes, over the 255-byte cap
LONG_NUMBER_HUGE_DIGITS = 4_000_000


def long_number(n, kind):
    # One number token `0.777...7` of n fraction digits (13.61: number tokens are at most
    # `maxNumberLen` = 255 bytes; before, the lexer built the mantissa digit by digit, quadratic
    # in n): `box`, the last /CropBox entry of the only page (the object parser); `content`, the
    # first operand of an `m` in the page's content stream (the content lexer). Classic objects
    # and xref table, so the bytes on disk are the bytes lexed.
    num = b"0." + b"7" * n
    content = (b"q 1 0 0 1 0 0 cm " + (num if kind == "content" else b"10")
               + b" 10 m 100 100 l S Q\n")
    p = Pdf()
    p.add(1, plain_obj(1, "<< /Type /Catalog /Pages 2 0 R >>"))
    p.add(2, plain_obj(2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"))
    p.add(3, plain_obj(3, b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /CropBox [0 0 612 "
                          + (num if kind == "box" else b"792") + b"] /Contents 4 0 R >>"))
    p.add(4, stream_obj(4, "", content))
    x, _ = p.xref_table(5)
    return p.finish(x)


def long_number_box():
    return long_number(LONG_NUMBER_DIGITS, "box")


def long_number_content():
    return long_number(LONG_NUMBER_DIGITS, "content")


def long_number_huge():
    return long_number(LONG_NUMBER_HUGE_DIGITS, "content")


OUTLINE_ITEMS = 30_000


def flat_outline():
    # An outline of 30,000 sibling items (13.26), packed in object streams.
    n = OUTLINE_ITEMS
    items = [(6, "<< /Type /Outlines /First 7 0 R /Last %d 0 R /Count %d >>" % (n + 6, n))]
    for i in range(n):
        prev = "/Prev %d 0 R " % (i + 6) if i > 0 else ""
        nxt = "/Next %d 0 R " % (i + 8) if i + 1 < n else ""
        items.append((7 + i, "<< /Title (Item) /Parent 6 0 R %s%s/Dest [3 0 R /Fit] >>"
                      % (prev, nxt)))
    return page_doc(HELLO, catalog_extra="/Outlines 6 0 R", extra=items)


BRACKETS = 1_000_000


def unclosed_brackets():
    # Two pages: one content stream of 1,000,000 unclosed `[`, one of 1,000,000 unclosed `<<`,
    # each after a line of text (13.29).
    packed = [(1, "<< /Type /Catalog /Pages 2 0 R >>"),
              (2, "<< /Type /Pages /Kids [3 0 R 7 0 R] /Count 2 >>"),
              (3, "<< /Type /Page /Parent 2 0 R /MediaBox %s /Contents 4 0 R "
                  "/Resources << /Font << /F1 5 0 R >> >> >>" % LETTER),
              (5, HELV),
              (7, "<< /Type /Page /Parent 2 0 R /MediaBox %s /Contents 6 0 R "
                  "/Resources << /Font << /F1 5 0 R >> >> >>" % LETTER)]
    return xs_doc([(4, zstream(4, "", HELLO + b"[ " * BRACKETS, (2,))),
                   (6, zstream(6, "", HELLO + b"<< " * BRACKETS, (3,)))], packed)


def jpeg_seg(marker, body):
    return b"\xff%c%s%s" % (marker, struct.pack(">H", len(body) + 2), body)


def jpeg_repeated(side, scans, data, interval=0):
    """A baseline 4:4:4 JPEG of `side` x `side` pixels whose first component is coded by `scans`
    scans of entropy-coded bytes `data`, the other two once each without data. One DC code `0`
    (difference 0) and one AC code `0` (end of block): a block takes two zero bits."""
    comps = b"".join(b"%c\x11\x00" % c for c in (1, 2, 3))
    out = (b"\xff\xd8" + jpeg_seg(0xDB, b"\x00" + b"\x01" * 64)
           + jpeg_seg(0xC0, b"\x08" + struct.pack(">HH", side, side) + b"\x03" + comps)
           + jpeg_seg(0xC4, b"\x00\x01" + b"\x00" * 16) + jpeg_seg(0xC4, b"\x10\x01" + b"\x00" * 16))
    if interval:
        out += jpeg_seg(0xDD, struct.pack(">H", interval))
    sos = lambda c: jpeg_seg(0xDA, b"\x01%c\x00\x00\x3f\x00" % c)
    return out + (sos(1) + data) * scans + sos(2) + sos(3) + b"\xff\xd9"


def jpeg_page(side, jpeg, period, space="DeviceRGB"):
    """One Letter page that draws `jpeg` (`side` x `side`) over the whole page. The image
    is Flate over DCT; `period` is the length of its repeated part."""
    packed = [(1, "<< /Type /Catalog /Pages 2 0 R >>"),
              (2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
              (3, "<< /Type /Page /Parent 2 0 R /MediaBox %s /Contents 4 0 R "
                  "/Resources << /XObject << /Im 5 0 R >> >> >>" % LETTER)]
    image = stream_obj(5, "/Type /XObject /Subtype /Image /Width %d /Height %d /BitsPerComponent 8 "
                          "/ColorSpace /%s /Filter [/FlateDecode /DCTDecode]" % (side, side, space),
                       zdeflate(jpeg, (1, period)))
    return xs_doc([(4, zstream(4, "", b"q 612 0 0 792 0 0 cm /Im Do Q\n")), (5, image)], packed)


JPEG_SCAN_SIDE = 4096
JPEG_SCANS = 256


def jpeg_repeated_scans(scans=JPEG_SCANS):
    # 256 complete scans of the first component, 64 KiB of zero bits each (262,144 blocks): a
    # decoder that decodes each one makes 256 passes over the plane (29.18).
    data = b"\x00" * (JPEG_SCAN_SIDE * JPEG_SCAN_SIDE // 256)
    return jpeg_page(JPEG_SCAN_SIDE, jpeg_repeated(JPEG_SCAN_SIDE, scans, data), len(data) + 10)


JPEG_EMPTY_SIDE = 16384
JPEG_EMPTY_SCANS = 1000


def jpeg_empty_scans(scans=JPEG_EMPTY_SCANS):
    # An image of the largest declared size (2^28 pixels, `Limits.maxImagePixels`), a restart
    # interval of one MCU, 1,000 scans of the first component of 10 bytes each and no data: a
    # decoder that walks the MCUs after the data ends visits 4,194,304 of them per scan (29.18).
    return jpeg_page(JPEG_EMPTY_SIDE, jpeg_repeated(JPEG_EMPTY_SIDE, scans, b"", 1), 10)


def jpeg_gray(side, progressive, body):
    """A gray JPEG of `side` x `side` pixels: quantisation steps 1, one DC code `0` (difference
    0), AC codes of five bits (EOB0, 0x01, EOB1 ... EOB14, ZRL in this order), then `body`."""
    ac = b"\x10" + b"\0\0\0\0\x11" + b"\0" * 11 + bytes([0, 1] + [r * 16 for r in range(1, 16)])
    return (b"\xff\xd8" + jpeg_seg(0xDB, b"\x00" + b"\x01" * 64)
            + jpeg_seg(0xC2 if progressive else 0xC0,
                       b"\x08" + struct.pack(">HH", side, side) + b"\x01\x01\x11\x00")
            + jpeg_seg(0xC4, b"\x00\x01" + b"\x00" * 16) + jpeg_seg(0xC4, ac) + body + b"\xff\xd9")


def jpeg_scan(ss, se, ahal):
    return jpeg_seg(0xDA, bytes([1, 1, 0, ss, se, ahal]))


JPEG_TABLES = 100000


def jpeg_tables(count=JPEG_TABLES):
    # 100,000 `DHT` segments of 21 bytes: a decoder that builds the 65,536-entry lookup table of
    # each spends 0.1 ms on every one (29.18a).
    dht = jpeg_seg(0xC4, b"\x00\x01" + b"\x00" * 16)
    return jpeg_page(8, jpeg_gray(8, False, dht * count + jpeg_scan(0, 63, 0) + b"\0"), len(dht),
                     "DeviceGray")


JPEG_PROGRESSIVE_SCANS = 256


def jpeg_empty_progressive(scans=JPEG_PROGRESSIVE_SCANS):
    # The largest declared size, a restart interval of one MCU and as many scans as are decoded
    # (`maxScans`), all without data: a decoder that walks the MCUs after the data ends visits
    # 4,194,304 of them per scan (29.18a).
    body = jpeg_seg(0xDD, b"\x00\x01") + jpeg_scan(0, 0, 0) * scans
    return jpeg_page(JPEG_EMPTY_SIDE, jpeg_gray(JPEG_EMPTY_SIDE, True, body), 10, "DeviceGray")


JPEG_EOB_SIDE = 4096
JPEG_EOB_SCANS = 48


def jpeg_eob_runs(scans=JPEG_EOB_SCANS):
    # Refinement scans of 4096 x 4096 pixels whose data is end-of-band runs: 16 of 16,384 blocks
    # each (code 15 = EOB14, 14 more bits), 38 bytes a scan. Every coefficient is zero, so there is
    # no correction bit to read; a decoder that looks at the 63 coefficients of each of the
    # 262,144 blocks spends 0.5 us on a block (29.18a).
    bits = ("01111" + "0" * 14) * (JPEG_EOB_SIDE * JPEG_EOB_SIDE // 64 // 16384)
    data = int(bits, 2).to_bytes(len(bits) // 8, "big")
    scan = jpeg_scan(1, 63, 0x10) + data
    return jpeg_page(JPEG_EOB_SIDE, jpeg_gray(JPEG_EOB_SIDE, True, jpeg_scan(0, 0, 0) + scan * scans),
                     len(scan), "DeviceGray")


def codec_page(w, h, codec, data, period, extra):
    """One Letter page that draws an image of `w` x `h` pixels over the whole page. The image is
    Flate over `codec`; `period` is the length of its repeated part."""
    packed = [(1, "<< /Type /Catalog /Pages 2 0 R >>"),
              (2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
              (3, "<< /Type /Page /Parent 2 0 R /MediaBox %s /Contents 4 0 R "
                  "/Resources << /XObject << /Im 5 0 R >> >> >>" % LETTER)]
    image = stream_obj(5, "/Type /XObject /Subtype /Image /Width %d /Height %d %s "
                          "/Filter [/FlateDecode /%s]" % (w, h, extra, codec),
                       zdeflate(data, (1, period)))
    return xs_doc([(4, zstream(4, "", b"q 612 0 0 792 0 0 cm /Im Do Q\n")), (5, image)], packed)


def j2k(w, h, tile, comps, levels, wavelet, guard, exponent, body):
    """A JPEG 2000 codestream with one tile-part, for tile 0. `comps`: (dx, dy) of each eight-bit
    component; `wavelet` 0 is 9/7, 1 is 5/3; every sub-band has the same `exponent`."""
    seg = lambda m, b: b"\xff%c%s%s" % (m, struct.pack(">H", len(b) + 2), b)
    steps = b"".join(struct.pack(">H", exponent << 11 | 2047) if wavelet == 0
                     else bytes([exponent << 3]) for _ in range(3 * levels + 1))
    return (b"\xff\x4f"
            + seg(0x51, struct.pack(">HIIIIIIIIH", 0, w, h, 0, 0, tile, tile, 0, 0, len(comps))
                  + b"".join(bytes([7, dx, dy]) for dx, dy in comps))
            + seg(0x52, struct.pack(">BBHBBBBBB", 0, 0, 1, 0, levels, 4, 4, 0, wavelet))
            + seg(0x5C, bytes([guard << 5 | (2 if wavelet == 0 else 0)]) + steps)
            + seg(0x90, struct.pack(">HIBB", 0, len(body) + 14, 0, 1)) + b"\xff\x93" + body
            + b"\xff\xd9")


def j2k_packet(bands, passes):
    """A packet in which each 64 x 64 code-block of the `bands` (their sizes in code-blocks) has
    `passes` coding passes (37 to 126) and one byte of data."""
    bits, blocks = [], 0
    bits.append("1")
    for bw, bh in bands:
        depth = 0
        while (bw - 1) >> depth or (bh - 1) >> depth:
            depth += 1
        seen = set()
        for y in range(bh):
            for x in range(bw):
                blocks += 1
                # Both tag trees hold only zeros: a one for each node met for the first time.
                fresh = 0
                for k in range(depth, -1, -1):
                    if (k, x >> k, y >> k) not in seen:
                        seen.add((k, x >> k, y >> k))
                        fresh += 1
                bits.append("1" * (2 * fresh) + "1" * 9 + format(passes - 37, "07b") + "0"
                            + format(1, "0%db" % (3 + passes.bit_length() - 1)))
    out, acc, n, room = bytearray(), 0, 0, 8
    for b in "".join(bits):
        acc, n = acc * 2 + int(b), n + 1
        if n == room:
            out.append(acc)
            acc, n, room = 0, 0, 7 if acc == 255 else 8
    if n:
        out.append(acc << (room - n))
    if out[-1] == 255:
        out.append(0)
    return bytes(out) + b"\x01" * blocks


JPX_SIDE = 8192


def jpx_exact():
    # 2^26 samples, the most that `maxDecodedStreamBytes` allows, 9/7 wavelet. One code-block of
    # 64 x 64 samples has one coding pass whose value (seven guard bits) leaves 32 bits, so the
    # whole component is decoded again in unbounded integers: about 3.5 us a sample (29.19). The
    # colour key keeps the image at full resolution.
    body = bytes([0b11100010, 0x12, 0x34]) + b"\0" * 7
    return codec_page(JPX_SIDE, JPX_SIDE, "JPXDecode",
                      j2k(JPX_SIDE, JPX_SIDE, JPX_SIDE, [(1, 1)], 7, 0, 7, 0, body), 1,
                      "/ColorSpace /DeviceGray /Mask [0 0]")


def jpx_passes():
    # The same size, 5/3 wavelet, 82 coding passes in each of the 16,384 code-blocks: 5.5 * 10^9
    # sample visits from 76 KB (29.19). An eight-bit image needs fewer than 32 passes a sample.
    grids = [[(1, 1)]] + [[(1 << k, 1 << k)] * 3 for k in range(7)]
    body = b"".join(j2k_packet(g, 82) for g in grids)
    return codec_page(JPX_SIDE, JPX_SIDE, "JPXDecode",
                      j2k(JPX_SIDE, JPX_SIDE, JPX_SIDE, [(1, 1)], 7, 1, 1, 28, body), 16,
                      "/ColorSpace /DeviceGray /Mask [0 0]")


def jpx_tiles():
    # 4,096 tiles of 256 components with 33 resolutions each, all but one tile without data: the
    # header alone took a microsecond for each of the 34.6 million (29.19).
    comps = [(1, 1)] + [(255, 255)] * 255
    return codec_page(512, 512, "JPXDecode",
                      j2k(512, 512, 8, comps, 32, 1, 1, 8, b"\0" * (256 * 33)), 3,
                      "/ColorSpace /DeviceGray")


def jb2_segment(number, kind, payload):
    return (struct.pack(">IBBB", number, kind, 0, 1) + struct.pack(">I", len(payload)) + payload)


def jb2_page(w, h):
    return jb2_segment(1, 48, struct.pack(">IIIIBH", w, h, 0, 0, 0, 0))


JBIG2_REGIONS = 1000


def jbig2_regions(count=JBIG2_REGIONS):
    # An image of 64 x 64 pixels, 1,000 generic regions of 2^28 pixels each, 39 bytes a segment:
    # the decoder bounds a region by the page limit, not by the page, and does not add them up
    # (29.20). 2.6 s each.
    at = bytes([3, 0xFF, 0xFD, 0xFF, 2, 0xFE, 0xFE, 0xFE])
    region = struct.pack(">IIIIBB", 16384, 16384, 0, 0, 0, 0) + at + b"\0\0"
    return codec_page(64, 64, "JBIG2Decode",
                      jb2_page(64, 64) + b"".join(jb2_segment(2 + k, 38, region)
                                                  for k in range(count)), 39,
                      "/ColorSpace /DeviceGray /BitsPerComponent 1")


def images_page(images, extra=(), resources="", content=None):
    """One Letter page: a blue square, then `images` ((dictionary, data, period) each), each drawn in
    one square unit, then a red square. `extra`: further packed objects from 40 on."""
    names = " ".join("/I%d %d 0 R" % (k, 10 + k) for k in range(len(images)))
    if content is None:
        content = (b"0 0 1 rg 10 700 50 50 re f\n"
                   + b"".join(b"q 1 0 0 1 %d 100 cm /I%d Do Q\n" % (100 + 2 * k, k)
                              for k in range(len(images)))
                   + b"1 0 0 rg 10 10 50 50 re f\n")
    packed = [(1, "<< /Type /Catalog /Pages 2 0 R >>"),
              (2, "<< /Type /Pages /Kids [3 0 R] /Count 1 >>"),
              (3, "<< /Type /Page /Parent 2 0 R /MediaBox %s /Contents 4 0 R "
                  "/Resources << /XObject << %s >> %s >> >>" % (LETTER, names, resources))]
    streams = [(4, zstream(4, "", content))]
    for k, (d, data, period) in enumerate(images):
        streams.append((10 + k, stream_obj(10 + k, "/Type /XObject /Subtype /Image " + d,
                                           zdeflate(data, (1, period)))))
    return xs_doc(streams + [e for e in extra if isinstance(e[1], bytes)],
                  packed + [e for e in extra if not isinstance(e[1], bytes)])


IMAGE_SIDE = 16384


def images_maximal():
    # Five images of 2^28 pixels, one for each filter, each drawn in one pixel: 7 s to 80 s for a
    # hostile one alone, and nothing counted them (29.21). The first three (JBIG2, raw bits, white fax
    # rows) fit the page's image work; the page stops at the JPEG: 63 coefficients of two bits in
    # each of its 4,194,304 blocks.
    n = IMAGE_SIDE
    size = "/Width %d /Height %d " % (n, n)
    bits = size + "/ColorSpace /DeviceGray /BitsPerComponent 1 "
    at = bytes([3, 0xFF, 0xFD, 0xFF, 2, 0xFE, 0xFE, 0xFE])
    region = struct.pack(">IIIIBB", n, n, 0, 0, 0, 0) + at + b"\0\0"
    ac = b"\x10\x01" + b"\0" * 15 + b"\x01"
    block = int(("0" + "01" * 63) * 8, 2).to_bytes(127, "big")
    jpeg = (b"\xff\xd8" + jpeg_seg(0xDB, b"\0" + b"\1" * 64)
            + jpeg_seg(0xC0, b"\x08" + struct.pack(">HH", n, n) + b"\x01\x01\x11\x00")
            + jpeg_seg(0xC4, b"\0\1" + b"\0" * 16) + jpeg_seg(0xC4, ac)
            + jpeg_seg(0xDA, b"\x01\x01\x00\x00\x3f\x00") + block * (n * n // 512) + b"\xff\xd9")
    return images_page([
        (bits + "/Filter [/FlateDecode /JBIG2Decode]",
         jb2_page(n, n) + jb2_segment(2, 38, region), 1),
        (bits + "/Filter /FlateDecode", b"\0" * (n * n // 8), 1),
        (bits + "/Filter [/FlateDecode /CCITTFaxDecode] /DecodeParms [null << /K -1 /Columns %d >>]" % n,
         b"\xff" * (n // 8), 1),
        (size + "/ColorSpace /DeviceGray /BitsPerComponent 8 /Filter [/FlateDecode /DCTDecode]",
         jpeg, 127),
        ("/Width 512 /Height 512 /ColorSpace /DeviceGray /Filter [/FlateDecode /JPXDecode]",
         j2k(512, 512, 512, [(1, 1)], 0, 1, 1, 8, b"\0"), 1)])


def image_tiling():
    # One fill with a tiling pattern whose cell is larger than the page and holds four images of
    # 8192 x 8192 samples: 42 instances, each rendered twice, read 67 million samples an image, and the
    # page could stop only after the item (29.21).
    pattern = zstream(40, "/Type /Pattern /PatternType 1 /PaintType 1 /TilingType 1 "
                          "/BBox [0 0 1100 1100] /XStep 500 /YStep 500 "
                          "/Resources << /XObject << /I0 10 0 R >> >>",
                      b"q 1100 0 0 1100 0 0 cm /I0 Do Q\n" * 4)
    return images_page([("/Width 8192 /Height 8192 /ColorSpace /DeviceGray /BitsPerComponent 8 "
                         "/Filter /FlateDecode", b"\0" * (1 << 26), 1)],
                       extra=[(40, pattern)], resources="/Pattern << /P 40 0 R >>",
                       content=b"/Pattern cs /P scn 0 0 612 792 re f\n")


JPEG_ZERO_SCANS = 31


def jpeg_zero_runs(scans=JPEG_ZERO_SCANS):
    # Refinement scans of 16384 x 16384 pixels in which each block is four codes of one bit, runs of 16
    # zeros: a decoder steps over 63 coefficients for half a byte, 2.7 s a scan (29.18a, 29.21).
    ac = b"\x10\x01" + b"\0" * 15 + b"\xf0"
    n = JPEG_EMPTY_SIDE
    out = (b"\xff\xd8" + jpeg_seg(0xDB, b"\0" + b"\1" * 64)
           + jpeg_seg(0xC2, b"\x08" + struct.pack(">HH", n, n) + b"\x01\x01\x11\x00")
           + jpeg_seg(0xC4, b"\0\1" + b"\0" * 16) + jpeg_seg(0xC4, ac) + jpeg_scan(0, 0, 0))
    scan = jpeg_scan(1, 63, 0x10) + b"\0" * (n * n // 128)
    return jpeg_page(n, out + scan * scans + b"\xff\xd9", len(scan), "DeviceGray")


def jpx_blocks():
    # 2048 x 2048 samples in code-blocks of 4 x 4, 40 coding passes and one byte each: the decoder
    # copies the list of a band's 65,536 code-blocks when it changes one, 34 s for this file and
    # quadratic in their number (29.21).
    n = 2048
    seg = lambda m, b: b"\xff%c%s%s" % (m, struct.pack(">H", len(b) + 2), b)
    grids = [[(256, 256)], [(256, 256)] * 3]
    body = b"".join(j2k_packet(g, 40) for g in grids)
    data = (b"\xff\x4f" + seg(0x51, struct.pack(">HIIIIIIIIH", 0, n, n, 0, 0, n, n, 0, 0, 1)
                              + bytes([7, 1, 1]))
            + seg(0x52, struct.pack(">BBHBBBBBB", 0, 0, 1, 0, 1, 0, 0, 0, 1))
            + seg(0x5C, bytes([1 << 5]) + bytes([8 << 3]) * 4)
            + seg(0x90, struct.pack(">HIBB", 0, 0, 0, 1)) + b"\xff\x93" + body + b"\xff\xd9")
    return codec_page(n, n, "JPXDecode", data, 16, "/ColorSpace /DeviceGray")


def jpx_tint():
    # 512 x 512 samples of two inks whose tint function is twenty sines: 0.8 ms a pixel in exact
    # arithmetic, 3 to 4 minutes (29.21).
    fn = stream_obj(40, "/FunctionType 4 /Domain [0 1 0 1] /Range [0 1 0 1 0 1]",
                    b"{pop " + b"360 mul sin " * 20 + b"dup dup}")
    return images_page([("/Width 512 /Height 512 /ColorSpace [/DeviceN [/A /B] /DeviceRGB 40 0 R] "
                         "/Filter [/FlateDecode /JPXDecode]",
                         j2k(512, 512, 512, [(1, 1)] * 2, 0, 1, 1, 8, b"\0\0"), 1)],
                       extra=[(40, fn)],
                       content=b"q 612 0 0 792 0 0 cm /I0 Do Q\n")


# The images of task 29.22: what the decoders' files above leave out. Every JBIG2 image is 64 x 64.

JB2_BITS = "/ColorSpace /DeviceGray /BitsPerComponent 1 /Filter [/FlateDecode /JBIG2Decode]"


def jb2_referring(number, kind, payload, refs=()):
    """A JBIG2 segment of page 1 that refers to `refs` and keeps everything (T.88 7.2.4, 7.2.5)."""
    n = len(refs)
    head = (bytes([n << 5 | 31]) if n <= 4
            else struct.pack(">I", 7 << 29 | n) + b"\xff" * ((n + 8) // 8))
    width = 1 if number <= 256 else 2 if number <= 65536 else 4
    return (struct.pack(">IB", number, kind) + head
            + b"".join(r.to_bytes(width, "big") for r in refs) + b"\x01"
            + struct.pack(">I", len(payload)) + payload)


def bits_of(s):
    s += "0" * (-len(s) % 8)
    return int(s, 2).to_bytes(len(s) // 8, "big")


def jb2_number(v):
    """`v` in the standard Huffman table B.1."""
    if v < 16:
        return "0" + format(v, "04b")
    if v < 272:
        return "10" + format(v - 16, "08b")
    if v < 65808:
        return "110" + format(v - 272, "016b")
    return "111" + format(v - 65808, "032b")


def jb2_symbol(number):
    """A Huffman symbol dictionary with one white symbol of one pixel."""
    return jb2_referring(number, 0, struct.pack(">HII", 1, 1, 1)
                         + bits_of("0" + "10" + "111111" + jb2_number(1)) + b"\xff"
                         + bits_of(jb2_number(0) + jb2_number(1)))


def jb2_pass_on(number, refs, count):
    """A dictionary without symbols of its own that exports the `count` symbols of `refs`."""
    return jb2_referring(number, 0, struct.pack(">HII", 1, count, 0)
                         + bits_of(jb2_number(0) + jb2_number(count)), refs)


def jb2_doubling(times):
    """A page, a symbol (segment 2), and `times` dictionaries that each name the one before twice:
    segment `2 + times` exports `2 ** times` symbols."""
    return (jb2_page(64, 64) + jb2_symbol(2)
            + b"".join(jb2_pass_on(3 + k, [2 + k] * 2, 2 << k) for k in range(times)))


JBIG2_DOUBLINGS = 18
JBIG2_PASSED_ON = 900


def jbig2_symbol_chain(count=JBIG2_PASSED_ON):
    # 18 dictionaries double one symbol to 2^18, the most a dictionary may export; 900 more pass them
    # all on. Each keeps 2 MiB of references, which the decoder's limit on retained bytes counts as a
    # byte a symbol: 2.1 GB from 4 KB with 1,100 of them (29.22).
    top = 2 + JBIG2_DOUBLINGS
    data = jb2_doubling(JBIG2_DOUBLINGS) + b"".join(
        jb2_pass_on(top + 1 + k, [top], 1 << JBIG2_DOUBLINGS) for k in range(count))
    return codec_page(64, 64, "JBIG2Decode", data, 28, "/ColorSpace /DeviceGray /BitsPerComponent 1")


def jbig2_symbol_cycle():
    # A dictionary that refers to itself, and two that refer to each other: a segment may only refer
    # to earlier ones (T.88 7.2.5), so a decoder that follows references needs no visited set.
    size = "/Width 64 /Height 64 " + JB2_BITS
    page = jb2_page(64, 64)
    return images_page([(size, page + jb2_pass_on(2, [2], 1), 1),
                        (size, page + jb2_pass_on(2, [3], 1) + jb2_pass_on(3, [2], 1), 1)])


JBIG2_SEGMENTS = 100000


def jbig2_segments(count=JBIG2_SEGMENTS):
    # 100,000 empty dictionaries that are all kept. Our adapter held the decoder's state across a step,
    # so the table of kept results was copied for each of them: 10 s, and 42 s for twice as many (29.22).
    empty = struct.pack(">HII", 1, 0, 0) + bits_of(jb2_number(0))
    return codec_page(64, 64, "JBIG2Decode", jb2_page(64, 64) + b"".join(
        jb2_referring(2 + k, 0, empty) for k in range(count)), 22,
                      "/ColorSpace /DeviceGray /BitsPerComponent 1")


JBIG2_TABLES = 110000


def jbig2_tables(count=JBIG2_TABLES):
    # 110,000 code tables of one line whose code has 12 bits: 23 bytes a segment, and a lookup table
    # of 4,096 entries that is kept and that no limit of the decoder counts: 4.7 GB (29.22).
    table = b"\x36" + struct.pack(">II", 0, 1) + b"\xc0\x12\x00"
    return codec_page(64, 64, "JBIG2Decode", jb2_page(64, 64) + b"".join(
        jb2_referring(2 + k, 53, table) for k in range(count)), 23,
                      "/ColorSpace /DeviceGray /BitsPerComponent 1")


JBIG2_STARTS = 170000


def jbig2_starts(count=JBIG2_STARTS):
    # What JBIG2 segments and values cost before the first pixel (29.22a), three images:
    # 170,000 arithmetic regions of one pixel, each with 65,536 fresh contexts (30 us); one Huffman
    # dictionary of 40,000 symbols without width but 65,536 rows high (125 us each, from one bit); a text
    # region over 131,072 symbols whose code lengths are written in a code of 15 bits, longer than the
    # decoder's lookup table (37 us each).
    size = "/Width 64 /Height 64 " + JB2_BITS
    page = jb2_page(64, 64)
    at = bytes([3, 0xFF, 0xFD, 0xFF, 2, 0xFE, 0xFE, 0xFE])
    region = struct.pack(">IIIIBB", 1, 1, 0, 0, 0, 0) + at + b"\0\0"
    n, rows = 40000, 65536
    flat = (struct.pack(">HII", 1, n, n)
            + bits_of("11111" + format(rows - 76, "032b") + "0" * n + "111111" + jb2_number(0))
            + bits_of(jb2_number(0) + jb2_number(n)))
    m = 1 << 17
    # One class of `m` symbols of one pixel, in one MMR bitmap of a white row.
    many = (struct.pack(">HII", 1, m, m)
            + bits_of("0" + "10" + "0" * (m - 1) + "111111" + jb2_number(1)) + b"\x80"
            + bits_of(jb2_number(0) + jb2_number(m)))
    # Run codes 0 (one bit) and 17 (15 bits); every symbol has the length 17.
    lengths = "".join({0: "0001", 17: "1111"}.get(k, "0000") for k in range(35)) + ("1" + "0" * 14) * m
    text = (struct.pack(">IIIIBHHI", 1, 1, 0, 0, 0, 0x11, 0, 1) + bits_of(lengths)
            + bits_of("0" * 28 + "01"))
    return images_page([
        (size, page + b"".join(jb2_segment(2 + k, 38, region) for k in range(count)), 39),
        (size, page + jb2_referring(2, 0, flat), 1),
        (size, page + jb2_referring(2, 0, many) + jb2_referring(3, 6, text, [2]), 15)])


def jbig2_count_overflow():
    # The class of CVE-2021-30860: sizes that segments declare, added or multiplied in 32 bits, wrap to
    # a small number, and the buffer of that size is too small. Written from the public description of
    # the class; there is nothing here but the declared numbers. Four images: a text region whose
    # referred dictionaries hold 16,385 * 2^18 = 2^32 + 2^18 symbols; the same with 4,096 references,
    # the most our decoder reads (2^30 symbols), so that it comes to the sum; a dictionary with
    # one symbol passed on and 2^32 - 1 new ones; a region of 65536 x 65536 pixels.
    size = "/Width 64 /Height 64 " + JB2_BITS
    top = 2 + JBIG2_DOUBLINGS
    region = struct.pack(">IIIIB", 64, 64, 0, 0, 0)
    text = region + struct.pack(">HHI", 0x11, 0, 1) + b"\0" * 32
    at = bytes([3, 0xFF, 0xFD, 0xFF, 2, 0xFE, 0xFE, 0xFE])
    many = jb2_doubling(JBIG2_DOUBLINGS)
    return images_page([
        (size, many + jb2_referring(top + 1, 6, text, [top] * 16385), 1),
        (size, many + jb2_referring(top + 1, 6, text, [top] * 4096), 1),
        (size, jb2_page(64, 64) + jb2_symbol(2)
         + jb2_referring(3, 0, struct.pack(">HII", 1, 0xFFFFFFFF, 0xFFFFFFFF) + b"\0" * 32, [2]), 1),
        (size, jb2_page(64, 64) + jb2_segment(
            2, 38, struct.pack(">IIIIBB", 65536, 65536, 0, 0, 0, 0) + at + b"\0\0"), 1)])


JPX_TILE_PARTS = 255


def jpx_tile_parts(parts=JPX_TILE_PARTS):
    # 256 tiles in 255 tile-parts each, the most there can be, in turns: the first parts of all
    # tiles, then the second ones. Only the last part of a tile has a packet.
    seg = lambda m, b: b"\xff%c%s%s" % (m, struct.pack(">H", len(b) + 2), b)
    head = (b"\xff\x4f" + seg(0x51, struct.pack(">HIIIIIIIIH", 0, 256, 256, 0, 0, 16, 16, 0, 0, 1)
                              + bytes([7, 1, 1]))
            + seg(0x52, struct.pack(">BBHBBBBBB", 0, 0, 1, 0, 0, 4, 4, 0, 1))
            + seg(0x5C, bytes([1 << 5, 8 << 3])))
    body = b"".join(seg(0x90, struct.pack(">HIBB", t, 14 + len(b), p, parts)) + b"\xff\x93" + b
                    for p in range(parts) for b in [b"\0" if p == parts - 1 else b""]
                    for t in range(256))
    return codec_page(256, 256, "JPXDecode", head + body + b"\xff\xd9", 14, "/ColorSpace /DeviceGray")


def images_truncated():
    # One image for each decoder, its data cut in the middle: inside the scan of a JPEG, a row of a
    # fax, a packet of a JPEG 2000 and a region of a JBIG2 image.
    n = 4096
    jpeg = jpeg_gray(n, False, jpeg_scan(0, 63, 0) + b"\0" * (n * n // 256))
    fax = b"\xaa" * (1 << 16)
    grids = [[(1, 1)]] + [[(1 << k, 1 << k)] * 3 for k in range(3)]
    jpx = j2k(512, 512, 512, [(1, 1)], 3, 1, 1, 28, b"".join(j2k_packet(g, 40) for g in grids))
    at = bytes([3, 0xFF, 0xFD, 0xFF, 2, 0xFE, 0xFE, 0xFE])
    jbig2 = jb2_page(n, n) + jb2_segment(
        2, 38, struct.pack(">IIIIBB", n, n, 0, 0, 0, 0) + at + b"\x55" * 4096)
    size = "/Width %d /Height %d /ColorSpace /DeviceGray " % (n, n)
    half = lambda data: data[:len(data) // 2]
    return images_page([
        (size + "/BitsPerComponent 8 /Filter [/FlateDecode /DCTDecode]", half(jpeg), 1),
        (size + "/BitsPerComponent 1 /Filter [/FlateDecode /CCITTFaxDecode] "
                "/DecodeParms [null << /K -1 /Columns %d >>]" % n, half(fax), 1),
        ("/Width 512 /Height 512 /ColorSpace /DeviceGray /Filter [/FlateDecode /JPXDecode]",
         half(jpx), 1),
        (size + "/BitsPerComponent 1 /Filter [/FlateDecode /JBIG2Decode]", half(jbig2), 1)],
                       content=b"".join(b"q 100 0 0 100 %d 100 cm /I%d Do Q\n" % (10 + 120 * k, k)
                                        for k in range(4)))


# Files with no cross-reference data (repair path only): `--check` verifies that instead.
REPAIR_ONLY = {"objstm-n-overflow.pdf", "objstm-dup-claim.pdf", "objstm-nested.pdf",
               "objstm-huge-n.pdf"}


FILES = {
    "minimal-valid.pdf": minimal_valid,
    "xref-prev-cycle.pdf": xref_prev_cycle,
    "xref-prev-self.pdf": xref_prev_self,
    "xrefstm-prev-self.pdf": xrefstm_prev_self,
    "xrefstm-prev-cycle.pdf": xrefstm_prev_cycle,
    "length-self-ref.pdf": length_self_ref,
    "length-mutual.pdf": length_mutual,
    "pages-kids-cycle.pdf": pages_kids_cycle,
    "xobject-recursive.pdf": xobject_recursive,
    "xobject-mutual.pdf": xobject_mutual,
    "xobject-fanout.pdf": xobject_fanout,
    "objstm-self-container.pdf": objstm_self_container,
    "deep-nesting.pdf": deep_nesting,
    "objstm-n-overflow.pdf": objstm_n_overflow,
    "objstm-dup-claim.pdf": objstm_dup_claim,
    "objstm-nested.pdf": objstm_nested,
    "objstm-huge-n.pdf": objstm_huge_n,
}

# The long-structure files (task 13.5), checked like the others plus: every type-2 xref entry
# names a member of a Flate object stream, every Flate stream round-trips, and the SHA-256 in
# MANIFEST.
LONG_FILES = {
    "long-path.pdf": long_path,
    "long-stroke.pdf": long_stroke,
    "long-stroke-shading.pdf": long_stroke_shading,
    "long-stroke-tiling.pdf": long_stroke_tiling,
    "long-stroke-dashed.pdf": long_stroke_dashed,
    "long-stroke-dashed-solid.pdf": long_stroke_dashed_solid,
    "long-stroked-text.pdf": long_stroked_text,
    "wide-dict.pdf": wide_dict,
    "wide-inline-dict.pdf": wide_inline_dict,
    "clip-stack.pdf": clip_stack,
    "full-fills.pdf": full_fills,
    "page-tree-kids.pdf": page_tree_kids,
    "objstm-pages.pdf": objstm_pages,
    "many-revisions.pdf": many_revisions,
    "lookups-font.pdf": lookups_font,
    "lookups-font-indirect.pdf": lookups_font_indirect,
    "lookups-xobject.pdf": lookups_xobject,
    "lookups-extgstate.pdf": lookups_extgstate,
    "lookups-colorspace.pdf": lookups_colorspace,
    "distinct-fonts.pdf": distinct_fonts,
    "dests-names.pdf": dests_names,
    "dests-name-tree.pdf": dests_name_tree,
    "objstm-annots.pdf": objstm_annots,
    "objstm-cache.pdf": objstm_cache,
    "objstm-redecode.pdf": objstm_redecode,
    "objstm-overshare.pdf": objstm_overshare,
    "flat-outline.pdf": flat_outline,
    "unclosed-brackets.pdf": unclosed_brackets,
    "long-number-box.pdf": long_number_box,
    "long-number-content.pdf": long_number_content,
    "long-number-huge.pdf": long_number_huge,
    "jpeg-repeated-scans.pdf": jpeg_repeated_scans,
    "jpeg-empty-scans.pdf": jpeg_empty_scans,
    "jpeg-tables.pdf": jpeg_tables,
    "jpeg-empty-progressive.pdf": jpeg_empty_progressive,
    "jpeg-eob-runs.pdf": jpeg_eob_runs,
    "jpx-exact.pdf": jpx_exact,
    "jpx-passes.pdf": jpx_passes,
    "jpx-tiles.pdf": jpx_tiles,
    "jbig2-regions.pdf": jbig2_regions,
    "images-maximal.pdf": images_maximal,
    "image-tiling.pdf": image_tiling,
    "jpeg-zero-runs.pdf": jpeg_zero_runs,
    "jpx-blocks.pdf": jpx_blocks,
    "jpx-tint.pdf": jpx_tint,
    "jbig2-symbol-chain.pdf": jbig2_symbol_chain,
    "jbig2-symbol-cycle.pdf": jbig2_symbol_cycle,
    "jbig2-segments.pdf": jbig2_segments,
    "jbig2-tables.pdf": jbig2_tables,
    "jbig2-count-overflow.pdf": jbig2_count_overflow,
    "jbig2-starts.pdf": jbig2_starts,
    "jpx-tile-parts.pdf": jpx_tile_parts,
    "images-truncated.pdf": images_truncated,
}
FILES.update(LONG_FILES)

# `sha256  size  name` of every generated file (as the bombs corpus' MANIFEST). `--check`
# compares each file with the generator output and with this table; after a deliberate change,
# regenerate and paste the table the generator prints.
MANIFEST = """
778468f298d016180793a9c35f5e4a388a574187d067cd13bb9d7a9d9e5cce0c  28391  clip-stack.pdf
8c23d3dfbf834ad6114209146baaf3177d245235eb1b37ccfb99aa57176f76f7  200443  deep-nesting.pdf
794bf8fc58c5b1e3a003167305a853a13d75e4f5f74c4608c813ae0de72ece6b  135852  dests-name-tree.pdf
f916fef48ad6f0bd7473d8f025d3774c915eb6eb4c74437009317add22cce8d1  142395  dests-names.pdf
266b24619ba01840c1606002dfbbce2d64c9f3bf1affd8837f916d3bc8b5f08d  440810  distinct-fonts.pdf
ef5f4cace487b6400ff6dc27be6c3dc5d0407c2cab9345925543fe2012f892c6  426538  flat-outline.pdf
e7c184941a0dd9325b50c3a7a6c306ed75ad916ce73df6ed28855dcbf68d08ec  1614  full-fills.pdf
3cbeba8907df99518040e64d02c3075ec9272ac927bdc247947e97b01d2d897f  66088  image-tiling.pdf
0c575a705d8c85ee661415eab5ddbbe78bd127f7522a701befb7366f5ac11c65  260217  images-maximal.pdf
58ed0d9188c6d6a9755627e5ca24739f9314e85888c1b9b76339e9ae009d2aaf  1770  images-truncated.pdf
af198d2844732eb29194b72efbc438098f652656e66d347661f597a8d1b17787  2080  jbig2-count-overflow.pdf
af40befad3383a1acbb1624d0d472fad89d41f61623c12fd3c7fc787b1d9d2b1  3368  jbig2-regions.pdf
984d1d30ede0678c5f4b47dd0259cd72795e57375265c5268da9e6387afd126a  300897  jbig2-segments.pdf
045bb7c8a3ed625b38584447c985caf5ce93c0b07835104af03f7e50511194dc  554868  jbig2-starts.pdf
386a05e63efd3d3af2f2c439a636951bb65e184fe3d35658786e9e7d98b1e895  3232  jbig2-symbol-chain.pdf
ca5db58ca512900723b44844e4e65bea6b38b0e93ddca88fe57df7df0bd8b2eb  1072  jbig2-symbol-cycle.pdf
59b9884092c582daa6e07553b967afb2803f223db6a80415ad9e34430afed38e  330898  jbig2-tables.pdf
465c5db6acbec8cf8a5daae72afa636a7b677de1dd35f0a4bfc30781447abbd4  860  jpeg-empty-progressive.pdf
549e64246cc420f7c7000ea9a7a2b23d3e9d1e04ec28181da14cc58b873ac7e3  850  jpeg-empty-scans.pdf
bd86e1cd77de2eadfc15cadb1cecb183607d93eb00bb293a28dd09aeea5b2722  879  jpeg-eob-runs.pdf
269e27d996f1206a57f419ceb7a6c2bdc0bf04a66aaa587e6bc17d885efc0217  18597  jpeg-repeated-scans.pdf
e2495ab142d5ca242b70f6320470476a37d9cc2e9c65c5d5cf8857e6cb0bf450  6182  jpeg-tables.pdf
c93509fd8d8255c9824b4567d8faab2a879b4b0cbbe6c9b4499a2e668d13e396  64056  jpeg-zero-runs.pdf
d74c9ee3b2e93aecaefc03ac327c5fc3f6e112ea94f3771a3058d217d97a4908  17640  jpx-blocks.pdf
839cf13a4e60a887c5f81937ae7e56ac5993af1612aec43199b6ea6af274f307  811  jpx-exact.pdf
0b91faf9b17574f566110156e512d4ad0937fc80683cb0ea8bb319a080623424  4365  jpx-passes.pdf
288595416c34964d5df30211364317e2d1dcfc148ba6decdb96e7ef2ce2ad54e  148699  jpx-tile-parts.pdf
4013e15e727090b917b3f0d3216257ff1581e6e733b89e862faee0af266ee594  818  jpx-tiles.pdf
ac2ae6aff1209062d593c81e8464ca32e00bedef6054c9a1e46f8ce562f26eb4  1203  jpx-tint.pdf
7afdbcaaa51d3a803ef7cb7b6e1ed64bd67a2da001b7fc14cca2b1b191589320  550  length-mutual.pdf
842b85a6b99e09eb976766fb1858841e1eb4eb2d89d1dc7488d00e09029a9465  590  length-self-ref.pdf
bb6c2fccf3e0da67bb478bf3212d5c35ed812bc620789025e94b8c58491b3923  783  long-number-box.pdf
c6f2a20b6fa71e601c3b0702322a7f010106d71054a1dcddae22faf0def6d578  785  long-number-content.pdf
39dff7b16a06d2e6684246712d2c43341e7b0f247b630d7d58e22a3159b57c29  4000493  long-number-huge.pdf
68cf4debd248b76b3123a9b1a24615b540764aed779c7b390833332c1a077a6d  71284  long-path.pdf
2555c09270ef7ef559bdf79fc5e5deedbd8dbcc6bcf3375ff7c58bb9c3415622  71298  long-stroke-dashed-solid.pdf
d37d8bfd3fc6426548e3a2f438c372ffb69081c0cc424ce10d032f03e5bc1eed  71302  long-stroke-dashed.pdf
9b399ef6dcccd714fb13dd9c15843cc4f8d826cecda2c26d5bd8d1aee21d4d6c  71377  long-stroke-shading.pdf
35817bdfe528bf16cc1e64c193aa467e57c6500fed2e3464f8571cef0d095112  71463  long-stroke-tiling.pdf
8a1830b0c01a285c9def4c1a458ee1925ee813b218c1ee70eac82667a70e225c  71284  long-stroke.pdf
2e8e0c72dd302c64c8129b4711ceb0d60a3d41758f59baeec2ceb5fb5f232a66  1232  long-stroked-text.pdf
46012538664dbe371e0e2cd637a5f4374361b8634c8832741230854d57a691cf  155221  lookups-colorspace.pdf
6c459ce94ae7997f7a512b889dea8119789b00f2548c56714b2f617b692b659b  160130  lookups-extgstate.pdf
7a0c9f39af671babf24276ed31b19ac2d298bb2a118b6abea9910dc1ad459c64  156757  lookups-font-indirect.pdf
01526796bee98a2a07149e508e707a9956dd29e67769134a3408b6d6ff036bd0  156762  lookups-font.pdf
523ee84c2b47660fc35e78de8fb1f7015050bb2cb05b41076cf542a371d9847b  149026  lookups-xobject.pdf
18ed504b49dc7a8fb8b09ed223e4a05f3b2971b828eb9e91ca6d8d0401653633  590380  many-revisions.pdf
051e33086b33287a6f147b65dd61f99f1f269ec90bce4a6ba9bdafd4de4c4d84  587  minimal-valid.pdf
482efa3404cded4eee3b38619c8f8eec1e0288d011bb0c242851f690a118fa25  55092  objstm-annots.pdf
3368d8010ad8d858887f937848cd2ff3c7e99d4b20eb715a33907aa00837c8ed  148630  objstm-cache.pdf
31e51495eb527f5fac624fe9fbce925887260bcf2ba67d555bca5bb83280ff55  428  objstm-dup-claim.pdf
71dfbad2cc405915967dfd64b25c7ff512a10cbeb81865f50adeb255f9fd608f  369  objstm-huge-n.pdf
ea84aea344b6d346689ca3c216df24ae9ce99c5758be800964ebb38b99e204c9  276  objstm-n-overflow.pdf
d3c8f9ffc428f7a205fdb080c67645f15dad5832d7bf8a1ef65a4f5a45d54c7a  527  objstm-nested.pdf
b6e80ab4b1b9b5042c5b60f0eddd6ed364d3bfd26dcc11ccc48651b0f68ddd44  39756  objstm-overshare.pdf
db63fb1905e2170f4ff65fec7b8c0514031507f36cc87090edd53309ac5d22c6  75510  objstm-pages.pdf
6c990982dc46a5a6f3fefc6d79912dffb6f98470ca481066463d5dba11914cc9  153354  objstm-redecode.pdf
91dcdb06dec2ad7dd9841f2b59ddb33902f483fcbe89b63b253dcc7f3b3a41ea  378  objstm-self-container.pdf
276a8e2e1b8f8c2c396c8091e7b5ac2b1ba06ad2d47871f68608019dda72af96  295086  page-tree-kids.pdf
b02a01238508b0ca2d7277a31c4c2477704e8862c0da649773f4284c5659fb4c  593  pages-kids-cycle.pdf
70a82f1b796763ab8012693101aa73a776416107f1ac85f31db6732b1f7f85d1  5616  unclosed-brackets.pdf
badcbbe21bbbf974e4ede990919b0a609b7e46d14a2085c0ac40d9b336e8a465  235141  wide-dict.pdf
f4e9075eab6a69fc32c6d3f63fe9ebb214b1bbe69a17fd884f366e1c0b8ed571  235072  wide-inline-dict.pdf
db743975e7ee3e664f585427e4f204ea78ccc9c40527aa2a55c3511b3802cb1b  2463  xobject-fanout.pdf
9e7655834aec1df44870447e29b9ff88939703bd8bb121e42593f8d1609e4ced  931  xobject-mutual.pdf
ac430ca58cb2bfc7ea54a7e1e19cadb1cc3db855cd9d12314aa31da811a74e8b  730  xobject-recursive.pdf
c6f505f6e2493f84a8362a807bca0c4a69a5418c503b801820cd604aece08f59  852  xref-prev-cycle.pdf
73a838d997a4ab5b79a137e03b719b68b92c6ac659460f6f3f5e99ecec829cae  604  xref-prev-self.pdf
3cc6fbd7b531563b1f3737fda790446747b328ca70e832ba4136987f50228637  824  xrefstm-prev-cycle.pdf
8a542dd4e3b9e0566ad2c3ac1319d6baa20b4ecf22da4cd6e6fda73fcaf417f8  583  xrefstm-prev-self.pdf
"""


def generate():
    for name, fn in FILES.items():
        data = fn()
        path = os.path.join(HERE, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as f:
            f.write(data)
        print("wrote %-28s %7d bytes" % (name, len(data)))
    lines = manifest_lines()
    if lines != MANIFEST.split("\n")[1:-1]:
        print("MANIFEST in generate.py is out of date; replace it with:")
        print("\n".join(lines))


def check_one(name, data):
    """Verify startxref and every in-use xref offset (following /Prev with a visited set)."""
    errs = []
    m = list(re.finditer(rb"startxref\n(\d+)\n%%EOF\n$", data))
    if not m:
        return ["no trailing startxref"]
    off = int(m[0].group(1))
    seen = set()
    sections = 0
    while off is not None and off not in seen:
        seen.add(off)
        sections += 1
        prev = None
        if data[off:off + 5] == b"xref\n":
            if not re.compile(rb"xref\n\d+ \d+\n").match(data, off):
                errs.append("bad xref header at %d" % off)
                break
            pos = off + 5
            # one or more subsections `start count` (the incremental updates of
            # many-revisions.pdf list only the objects they change)
            while True:
                mm = re.compile(rb"(\d+) (\d+)\n").match(data, pos)
                if not mm:
                    break
                start, size = int(mm.group(1)), int(mm.group(2))
                pos = mm.end()
                for i in range(start, start + size):
                    line = data[pos:pos + 20]
                    pos += 20
                    if len(line) != 20 or line[-2:] != b" \n":
                        errs.append("entry %d malformed" % i)
                        continue
                    o, g, t = int(line[:10]), int(line[11:16]), line[17:18]
                    if t == b"n" and not data[o:].startswith(b"%d %d obj\n" % (i, g)):
                        errs.append("entry %d offset %d does not point at '%d %d obj'"
                                    % (i, o, i, g))
            tm = re.compile(rb"trailer\n<<(.*?)>>\n", re.S).match(data, pos)
            if not tm:
                errs.append("no trailer after xref at %d" % off)
                break
            pm = re.search(rb"/Prev (\d+)", tm.group(1))
            prev = int(pm.group(1)) if pm else None
        else:
            hm = re.compile(rb"(\d+) 0 obj\n<< (.*?) >>\nstream\n", re.S).match(data, off)
            if not hm or b"/Type /XRef" not in hm.group(2):
                errs.append("startxref/Prev %d points at neither 'xref' nor an xref stream" % off)
                break
            d = hm.group(2)
            size = int(re.search(rb"/Size (\d+)", d).group(1))
            w = [int(x) for x in re.search(rb"/W \[(\d+) (\d+) (\d+)\]", d).groups()]
            ln = int(re.search(rb"/Length (\d+)", d).group(1))
            body = data[hm.end():hm.end() + ln]
            if data[hm.end() + ln:hm.end() + ln + 10] != b"\nendstream":
                errs.append("xref stream /Length wrong")
            if b"/Filter /FlateDecode" in d:
                body = zlib.decompress(body)
            rl = sum(w)
            if rl * size != len(body):
                errs.append("xref stream length %d != %d entries * %d" % (len(body), size, rl))
            rows = [struct.unpack(">BIH", body[i * rl:(i + 1) * rl]) for i in range(size)]
            members = {}
            for i, (t, a, b) in enumerate(rows):
                if t == 1 and not data[a:].startswith(b"%d %d obj\n" % (i, b)):
                    errs.append("entry %d offset %d does not point at '%d %d obj'" % (i, a, i, b))
                if t == 2 and name in LONG_FILES:
                    if a not in members:
                        members[a] = objstm_members(data, rows, a)
                    if members[a] is None or b >= len(members[a]) or members[a][b] != i:
                        errs.append("type-2 entry %d is not member %d of object stream %d"
                                    % (i, b, a))
                elif t == 2 and name != "objstm-self-container.pdf" and name != "length-mutual.pdf":
                    errs.append("unexpected type-2 entry %d" % i)
            pm = re.search(rb"/Prev (\d+)", d)
            prev = int(pm.group(1)) if pm else None
        off = prev
    if off is not None and off in seen:
        # Expected for the cyclic files; stopped by the visited set.
        pass
    return errs


def objstm_members(data, rows, n):
    """Object numbers listed in the header of object stream `n` (a type-1 entry of `rows`), or
    None when it is not a well-formed (optionally Flate) object stream."""
    if n >= len(rows) or rows[n][0] != 1:
        return None
    hm = re.compile(rb"%d 0 obj\n<< (.*?) >>\nstream\n" % n, re.S).match(data, rows[n][1])
    if not hm or b"/Type /ObjStm" not in hm.group(1):
        return None
    d = hm.group(1)
    cnt = int(re.search(rb"/N (\d+)", d).group(1))
    first = int(re.search(rb"/First (\d+)", d).group(1))
    ln = int(re.search(rb"/Length (\d+)", d).group(1))
    body = data[hm.end():hm.end() + ln]
    if b"/Filter /FlateDecode" in d:
        body = zlib.decompress(body)
    elif b"/Filter [/FlateDecode /FlateDecode]" in d:
        # only the header is needed: inflate the inner layer up to `first` bytes
        body = zlib.decompressobj().decompress(zlib.decompress(body), first)
    nums = [int(x) for x in body[:first].split()]
    if len(nums) != 2 * cnt:
        return None
    return nums[0::2]


def manifest_lines():
    """The MANIFEST table for the current generator output."""
    return ["%s  %d  %s" % (hashlib.sha256(d).hexdigest(), len(d), n)
            for n, d in sorted((n, fn()) for n, fn in FILES.items())]


def check():
    bad = 0
    for name in FILES:
        path = os.path.join(HERE, name)
        with open(path, "rb") as f:
            data = f.read()
        if data != FILES[name]():
            print("FAIL %s: file differs from generator output" % name)
            bad += 1
            continue
        if name in REPAIR_ONLY:
            errs = [] if (b"startxref" not in data and b"xref\n" not in data
                          and b"trailer" not in data) else ["has cross-reference data"]
        else:
            errs = check_one(name, data)
        if errs:
            bad += 1
            print("FAIL %s: %s" % (name, "; ".join(errs)))
        else:
            print("ok   %s" % name)
    recorded = MANIFEST.split("\n")[1:-1]
    for line in manifest_lines():
        if line not in recorded:
            bad += 1
            print("FAIL MANIFEST: no line %s" % line)
    names = set(line.split("  ")[2] for line in recorded)
    for name in sorted(names - set(FILES)):
        bad += 1
        print("FAIL MANIFEST: %s is not generated" % name)
    on_disk = set(n for n in os.listdir(HERE) if n.endswith(".pdf"))
    for name in sorted(on_disk - set(FILES)):
        bad += 1
        print("FAIL unexpected file %s (not generated)" % name)
    return 1 if bad else 0


if __name__ == "__main__":
    if "--check" in sys.argv[1:]:
        sys.exit(check())
    generate()
