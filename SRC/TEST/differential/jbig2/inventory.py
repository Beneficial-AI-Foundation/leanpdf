#!/usr/bin/env python3
"""Audit source-PDF JBIG2 objects and paint calls for the two pinned corpora.

Run with python3 -I and --decoder /path/to/lean-jbig2. Set --host-files if the
LeanPDF cache is elsewhere. By default regenerate and compare against inventory.json.
--write replaces it only after the cross-checks pass. No downloads or PDF outputs.

The Do recognizer is specific to these pinned pages. Check every image event
against the original PDF's MuPDF trace, including non-JBIG2 fills and clipping
masks. The trace alone cannot identify PDF objects. Page numbers start at 1.
Transform [a,b,c,d,e,f] maps the unit square to (ax+cy+e,bx+dy+f) in MuPDF's
top-left 72 dpi view. rect is its outward-rounded bounding box clipped to the
view, with exclusive upper bounds. It does not assert visibility after clipping
or overpainting. Trace events can survive decoder errors, so they establish
placement, not pixel correctness. Keep JBIG2 diagnostics alongside the calls.
media_box and cropbox are in PDF coordinates before rotation.
"""
import argparse
import base64
from collections import Counter
import hashlib
import json
import math
from pathlib import Path
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
import zlib

HERE = Path(__file__).resolve().parent
HOST = HERE.parents[1] / "corpus"
OUTPUT = HERE / "inventory.json"
# Decoder scripts/diff-pdf-streams.py KNOWN_PDF plus the PDF dimension check.
NEGATIVE = {
    "pdf_jbig2/artifex-tests/pdf/Jbig2_042_13.pdf": "draft arithmetic aggregate coding",
    "pdf_jbig2/artifex-tests/pdf/Jbig2_042_14.pdf": "draft Huffman aggregate coding",
    "pdf_jbig2/pdf.js/test/pdfs/jbig2_file_header.pdf": "standalone file header",
    "pdf_jbig2/pdfium/testing/resources/bug_674771.pdf": "400x400 dictionary, 3562x851 page",
    "pdf_jbig2/pdfium/testing/resources/pixel/bug_867501.pdf": "truncated by Length",
}
CHAIN = "pdf_jbig2/pdfium/testing/resources/bug_552046.pdf"
UNUSED = ("pdf_jbig2/pdf.js/test/pdfs/issue12963.pdf", 103)


def require(ok, message):
    if not ok:
        raise ValueError(message)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def run(args):
    return subprocess.run(args, capture_output=True, timeout=60, check=False)


def number(ref):
    require(re.fullmatch(r"[0-9]+ 0 R", ref), f"unexpected reference {ref}")
    return int(ref.split()[0])


def array(x):
    return x if isinstance(x, list) else [x]


def check_payload(data, expected):
    require(len(data) == expected["size"] and sha(data) == expected["sha256"],
            "length or SHA-256 mismatch for " + expected.get("path", expected.get("id", "")))


def payload(stream, filters, expected):
    data = base64.b64decode(stream["data"], validate=True)
    for filt in filters:
        if filt == "/ASCIIHexDecode":
            data = bytes.fromhex(data.split(b">")[0].decode("ascii"))
        elif filt == "/FlateDecode":
            data = zlib.decompress(data)
        else:
            raise ValueError(f"unexpected preceding filter {filt}")
    check_payload(data, expected)


class Document:
    def __init__(self, path, entry, host):
        self.path = path
        self.entry = entry
        self.password = entry.get("pdf_password", "")
        self.warning = False
        doc = self.query("--json-key=pages", "--decode-level=none",
                         "--json-stream-data=none" if host else "--json-stream-data=inline")
        self.pages = doc["pages"]
        self.objects = doc["qpdf"][1]
        self.streams = {key[4:]: obj["stream"] for key, obj in self.objects.items()
                        if "stream" in obj}
        self.contents = self.read_contents()

    def query(self, *flags):
        p = run(["qpdf", "--password=" + self.password, "--json=2", "--json-key=qpdf",
                 *flags, self.path])
        require(p.returncode in (0, 3), f"qpdf failed: {p.stderr[:300]!r}")
        self.warning |= p.returncode == 3
        return json.loads(p.stdout)

    def resolve(self, value):
        if isinstance(value, str) and "obj:" + value in self.objects:
            obj = self.objects["obj:" + value]
            return obj["value"] if "value" in obj else obj["stream"]["dict"]
        return value

    def read_contents(self):
        """Check decoded page and form contents for unexpected inline JBIG2."""
        refs = {x for p in self.pages for x in p["contents"]}
        refs.update(r for r, s in self.streams.items() if s["dict"].get("/Subtype") == "/Form")
        if not refs:
            return {}
        ids = ["--json-object=" + ",".join(r.split()[:2]) for r in sorted(refs)]
        decoded = self.query("--decode-level=generalized", "--json-stream-data=inline", *ids)
        result = {}
        for ref in refs:
            s = decoded["qpdf"][1]["obj:" + ref]["stream"]
            require(not s["dict"].get("/Filter"), f"undecoded contents {ref}")
            data = base64.b64decode(s["data"], validate=True)
            require(b"/JBIG2Decode" not in data, f"possible inline JBIG2 in {ref}")
            result[ref] = data
        return result

    def filters(self, d):
        return [self.resolve(f) for f in array(self.resolve(d.get("/Filter", [])))]

    def images(self):
        spec = self.entry.get("jbig2_extract", {"images": [], "skipped": []})
        expected = {i["object"]: i for i in spec["images"] + spec["skipped"]}
        require(len(expected) == len(spec["images"]) + len(spec["skipped"]), "duplicate object")
        found = {}
        for ref, stream in self.streams.items():
            d = stream["dict"]
            filters = self.filters(d)
            if "/JBIG2Decode" not in filters:
                continue
            n = number(ref)
            require(n in expected, f"new JBIG2 object {n}, update corpus audit")
            i = expected[n]
            require(d["/Subtype"] == "/Image", f"non-image object {n}")
            index = filters.index("/JBIG2Decode")
            parms = array(self.resolve(d.get("/DecodeParms")))
            dp = self.resolve(parms[index]) if index < len(parms) else None
            glob = (dp or {}).get("/JBIG2Globals")
            row = dict(object=n, generation=0, width=self.resolve(d["/Width"]),
                       height=self.resolve(d["/Height"]), image_mask=d.get("/ImageMask", False),
                       globals=number(glob) if glob else None, filters=[f[1:] for f in filters],
                       decode=self.resolve(d.get("/Decode")), expect="paint")
            for key in ("/Mask", "/SMask"):
                if key in d and d[key] != "/None":
                    row[key[1:]] = number(d[key])
            if "reason" in i:
                require(self.entry["path"] == CHAIN and n == 5 and
                        filters == ["/JBIG2Decode", "/DCTDecode"], "unexpected skipped stream")
                row.update(expect="unsupported", reason=i["reason"])
            else:
                require(index == len(filters)-1, f"trailing filters in {ref}")
                for key in ("width", "height", "image_mask", "filters", "decode"):
                    require(row[key] == i[key], f"{ref} disagrees with manifest: {key}")
                payload(stream, filters[:index], i["stream"])
                row["sha256"] = i["stream"]["sha256"]
                row["bits_per_component"] = i["bits_per_component"]
                row["colorspace"] = i["colorspace"]
                require(row["globals"] == (i["globals"] or {}).get("object"), "globals mismatch")
                if glob:
                    payload(self.streams[glob], self.filters(self.resolve(glob)), i["globals"])
                    row["globals_sha256"] = i["globals"]["sha256"]
                if self.entry["path"] in NEGATIVE:
                    row.update(expect="reject", reason=NEGATIVE[self.entry["path"]])
                elif (self.entry["path"], n) == UNUSED:
                    row.update(expect="unused", reason="page 1 paints Flate image 114 instead")
            found[n] = row
        require(found.keys() == expected.keys(), f"missing objects {expected.keys()-found.keys()}")
        return found

    def calls(self, page, number1):
        """Follow direct Do calls, distinguishing unused aliases and explicit masks."""
        require(page["pageposfrom1"] == number1, "page index mismatch")
        pdf = self.resolve(page["object"])
        resources = self.resolve(pdf["/Resources"])
        xobj = self.resolve(resources["/XObject"])
        commands = b"\n".join(self.contents[r] for r in page["contents"])
        names = re.findall(rb"(/[^/\s<>\[\]()]+)\s+Do\b", commands)
        result = []
        for raw in names:
            name = raw.decode("ascii")
            ref = xobj[name]
            d = self.resolve(ref)
            if d["/Subtype"] == "/Form":
                require(not re.search(rb"\bDo\b|\bBI\b", self.contents[ref]),
                        f"nested image in form {ref}")
                continue
            require(d["/Subtype"] == "/Image", f"unknown Do target {ref}")
            call = dict(page=number1, name=name, owner=number(ref))
            for key in ("/Mask", "/SMask"):
                if key in d and d[key] != "/None":
                    result.append(dict(call, object=number(d[key]), role=key[1:],
                                       kind="clip_image_mask"))
            stencil = d.get("/ImageMask", False)
            result.append(dict(call, object=number(ref), role="stencil" if stencil else "image",
                               kind="fill_image_mask" if stencil else "fill_image"))
        return result

    def placements(self, images):
        p = run(["mutool", "draw", "-F", "trace", "-r", "72", "-p", self.password,
                 "-o", "-", self.path])
        if self.entry["path"] == CHAIN:
            require(len(self.pages) == 1 and p.returncode == 1 and
                    b"invalid page number" in p.stderr and b"<page " not in p.stdout,
                    "review bug_552046 page tree recovery")
            calls = self.calls(self.pages[0], 1)
            require([c["object"] for c in calls] == [5], "unexpected unsupported invocation")
            return [], dict(untraced=calls, trace_error="invalid page number (missing page count)")
        require(p.returncode == 0, f"trace failed: {p.stderr[:300]!r}")
        # The document name is the local path. Parse page elements only.
        nodes = re.findall(rb"<page .*?</page>", p.stdout, re.S)
        require(len(nodes) == len(self.pages), "trace page count mismatch")
        placements = []
        for idx, (page, node) in enumerate(zip(self.pages, nodes), 1):
            xml = ET.fromstring(node)
            events = [e for e in xml.iter() if "image" in e.tag]
            calls = self.calls(page, idx)
            require(len(calls) == len(events), f"image event count mismatch on page {idx}")
            for call, event in zip(calls, events):
                n = call["object"]
                d = self.resolve(f"{n} 0 R")
                require((event.tag, int(event.get("width")), int(event.get("height"))) ==
                        (call["kind"], d["/Width"], d["/Height"]), f"trace mismatch: {call}")
                if n in images:
                    placements.append(dict(call, expect=images[n]["expect"],
                                           **geometry(self.resolve(page["object"]), xml, event)))
                elif (self.entry["path"], idx) == (UNUSED[0], 1):
                    require(n == 114 and self.filters(d) == ["/FlateDecode"],
                            "review issue12963 substitute")
                    aliases = self.resolve(self.resolve(self.resolve(page["object"])["/Resources"])
                                           ["/XObject"])
                    names = sorted(k for k, ref in aliases.items() if ref == "103 0 R")
                    require(names == ["/FXX1", "/Im0"], "review issue12963 aliases")
                    images[103].update(page_1_paint=call, unused_names=names)
        expected = {n for n, i in images.items() if i["expect"] != "unused"}
        require({r["object"] for r in placements} == expected, "unaccounted placement")
        messages = {s for s in p.stderr.decode().splitlines() if "ICC support is not available" not in s}
        # Font warnings depend on local fonts. Preserve JBIG2 and image errors
        # verbatim and flag other trace diagnostics without embedding local paths.
        diagnostics = sorted(s for s in messages if "jbig2" in s.lower() or "image" in s.lower())
        extra = {"trace_messages": diagnostics} if diagnostics else {}
        if messages.difference(diagnostics):
            extra["other_trace_messages"] = True
        return placements, extra


def geometry(page, xml, event):
    media = page["/MediaBox"]
    crop = page.get("/CropBox", media)
    rotate = page.get("/Rotate", 0)
    box = list(map(float, xml.get("mediabox").split()))
    require(box[:2] == [0, 0] and page.get("/UserUnit", 1) == 1, "unexpected view")
    size = [crop[2]-crop[0], crop[3]-crop[1]]
    if rotate % 180:
        size.reverse()
    require(all(abs(a-b) < .01 for a, b in zip(size, box[2:])), "page size mismatch")
    view = [math.ceil(v) for v in box[2:]]
    matrix = list(map(float, event.get("transform").split()))
    a, b, c, d, e, f = matrix
    xs, ys = [e, e+a, e+c, e+a+c], [f, f+b, f+d, f+b+d]
    rect = [max(0, math.floor(min(xs))), max(0, math.floor(min(ys))),
            min(view[0], math.ceil(max(xs))), min(view[1], math.ceil(max(ys)))]
    require(rect[0] < rect[2] and rect[1] < rect[3], "empty trace bounds")
    return dict(media_box=media, cropbox=crop, rotate=rotate, mediabox=box,
                view=view, transform=matrix, rect=rect)


def audit(root, entry, host):
    name = entry["id"] + ".pdf" if host else entry["path"]
    path = root / name
    try:
        check_payload(path.read_bytes(), entry)
        doc = Document(path, entry, host)
        images = doc.images()
        placements, extra = doc.placements(images) if images else ([], {})
        return dict(corpus="leanpdf" if host else "pdf_jbig2", path=name, sha256=entry["sha256"],
                    pages=len(doc.pages), password_required=bool(doc.password),
                    qpdf_warning=doc.warning, objects=list(images.values()), placements=placements,
                    **extra)
    except Exception as exc:
        raise ValueError(f"{name}: {exc}") from exc


def inventory(decoder, host_files):
    manifest = json.loads((decoder/"corpus/manifest.json").read_text())
    sources = [f for f in manifest["groups"]["pdf_jbig2"]["files"] if "pdf-source" in f["roles"]]
    host = json.loads((HOST/"manifest.json").read_text())["entries"]
    require(len({f["path"] for f in sources}) == len(sources) == 153, "review decoder pins")
    require(len({f["id"] for f in host}) == len(host) == 81, "review host pins")
    files = [audit(decoder/"corpus/files", f, False) for f in sources]
    files.extend(audit(host_files, f, True) for f in host)
    require(sum(i["pages"] for i in files if i["corpus"] == "pdf_jbig2") == 163,
            "review decoder page count")
    require(sum(i["pages"] for i in files if i["corpus"] == "leanpdf") == 2450,
            "review LeanPDF page count")
    objects = Counter(i["expect"] for f in files for i in f["objects"])
    calls = Counter(r["expect"] for f in files for r in f["placements"])
    require(objects == dict(paint=154, reject=5, unused=1, unsupported=1),
            f"review object totals {objects}")
    require(calls == dict(paint=157, reject=5), f"review page totals {calls}")
    counts = dict(decoder_files=len(sources), host_files=len(host), objects=objects,
                  placements=calls, untraced=sum(len(f.get("untraced", [])) for f in files))
    versions = dict(qpdf=run(["qpdf", "--version"]).stdout.decode().splitlines()[0],
                    mutool=run(["mutool", "-v"]).stderr.decode().strip())
    return dict(versions=versions, dpi=72, counts=counts, files=files)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--decoder", type=Path, required=True, help="lean-jbig2 checkout with corpus")
    ap.add_argument("--host-files", type=Path, default=HOST/"files")
    ap.add_argument("--write", action="store_true")
    args = ap.parse_args()
    for exe in ("qpdf", "mutool"):
        if not shutil.which(exe):
            print(f"SKIP: {exe} is required to audit the PDF inventory", file=sys.stderr)
            return 77
    doc = inventory(args.decoder, args.host_files)
    print(json.dumps(doc["counts"], sort_keys=True))
    if args.write:
        # Keep one line per PDF so a placement change gives a local diff.
        files = doc.pop("files")
        header = json.dumps(doc, sort_keys=True, indent=1)[:-2]
        rows = ",\n".join("  " + json.dumps(f, sort_keys=True) for f in files)
        OUTPUT.write_text(header + ',\n "files": [\n' + rows + '\n ]\n}\n')
    else:
        require(json.loads(OUTPUT.read_text()) == doc, "inventory differs, review before --write")
    return 0


if __name__ == "__main__":
    sys.exit(main())
