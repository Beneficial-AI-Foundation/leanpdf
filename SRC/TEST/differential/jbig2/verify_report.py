#!/usr/bin/env python3
"""Check the full JBIG2 comparison offline, independently of pages.py.

From the LeanPDF root, run
    python3 -I SRC/TEST/differential/jbig2/verify_report.py

To repeat the pixel measurements, build the LeanPDF worker at the revision
recorded in SRC/DOC/jbig2-pages.md, fetch the pinned decoder's pdf_jbig2 and
serenity groups, and use the renderer versions below.
    dir=SRC/TEST/differential/jbig2
    python3 -I "$dir/pages.py" --decoder "$DECODER" --pdfjs-dist "$DIST" --report fresh.json
    python3 -I "$dir/verify_report.py" fresh.json
    cmp "$dir/report.json" fresh.json

DIST points to pdfjs-dist. The saved report normalizes Node warning PIDs.
The offline check validates inventory coverage, RGB hash relationships and
scores from recorded differing-pixel counts. Recomputing those counts with
a tolerance of 32 per channel requires the render run. Only cmp checks every byte.
"""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import sys


HERE = Path(__file__).resolve().parent
INVENTORY = "c9d90fb19f0419f8195362924a12ad5d34f8fec17c91d57aa53e1d2a71a4ebfe"
PDFJS = "PDF.js 6.5.438, Node v22.23.5, canvas 1.2.1"
BMP = "331e14f1e4650c288e95e7b3a2fdbf5d5c44a099e361a4041ca69c6eff494c1c"
RGB = "f5cc3043814d4928522a01d7ba2a37e2eaa4a34b87c88296b7d974e59bab1bfb"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique(pairs):
    result = dict(pairs)
    require(len(result) == len(pairs), "duplicate JSON key")
    return result


def check_stats(stats, w, h, reject):
    require("error" not in stats and stats["placeholder"] is False and stats["blank"] is reject,
            "failed render, placeholder or wrong blank flag")
    digest = stats["sha256"]
    require(re.fullmatch("[a-f0-9]{64}", digest), "invalid RGB digest")
    if reject:
        require(stats["flat_rgb"] == [255, 255, 255] and
                digest == hashlib.sha256(b"\xff" * (3 * w * h)).hexdigest(),
                "negative must render all white")
    else:
        require(stats["flat_rgb"] is None, "unexpected solid image")
    return digest


def check_reference(ref, path, view, rows):
    engine = ref["engine"]
    bitmap = re.fullmatch(r"pdf_jbig2/pdf\.js/test/pdfs/(bitmap-[^/]+|issue20439|"
                          r"issue17871_(top|bottom)_right)\.pdf", path) is not None
    require(("bitmap" in ref) == bitmap, "wrong bitmap suite")
    reason = ref.get("fallback_reason")
    decode_error = re.search(r"jbig2dec (error|fatal)|failed to decode|cannot decode|"
                             r"padding truncated image|read error|ignoring image|"
                             r"error (loading|decoding) image", ref["mutool_messages"], re.I)
    if engine == "MuPDF":
        require(not decode_error and reason is None and "pdfjs" not in ref,
                "invalid MuPDF reference")
    else:
        require(engine == "PDF.js" and reason in (
            "MuPDF reported image decoding failure", "MuPDF differs from pinned bitmap.bmp",
            f"blank or placeholder reference for object {rows[0]['object']}") and
            bool(decode_error) == (reason == "MuPDF reported image decoding failure") and
            (bitmap or reason != "MuPDF differs from pinned bitmap.bmp"), "invalid fallback")
        js = ref["pdfjs"]
        require(js["version"] == PDFJS and js["warnings"] == [] and "error" not in js and
                [js["width"], js["height"]] == view, "invalid PDF.js render")
        paints = Counter((p["op"], p.get("decodedWidth", p["width"]),
                          p.get("decodedHeight", p["height"])) for p in js["paints"])
        for row in rows:
            op = "paintImageMaskXObject" if row["role"] == "stencil" else "paintImageXObject"
            key = op, *row["native"]
            paints[key] -= 1
            require(paints[key] >= 0, "missing PDF.js paint")
    if bitmap:
        evidence = ref["bitmap"]
        require(evidence["path"] == "serenity/Tests/LibGfx/test-inputs/bmp/bitmap.bmp" and
                evidence["sha256"] == BMP and evidence["rgb_sha256"] == ref["sha256"] == RGB and
                evidence[engine] == {"exact": True, "rgb_sha256": RGB}, "wrong BMP reference")
        if reason == "MuPDF differs from pinned bitmap.bmp":
            failed = evidence["MuPDF"]
            require(failed["exact"] is False and failed["rgb_sha256"] != RGB and
                    re.fullmatch("[a-f0-9]{64}", failed["rgb_sha256"]), "missing BMP mismatch")
    return engine


def check_page(page, doc, rows):
    view = rows[0]["view"]
    reject = rows[0]["expect"] == "reject"
    worker, ref = page["worker"], page["reference"]
    require("error" not in page and page["sha256"] == doc["sha256"] and
            worker["pages"] == doc["pages"] and worker["view"] == page["view"] == view,
            "source, page count or view mismatch")
    check_stats(worker, *view, reject)
    if reject:
        require(ref == {}, "unexpected negative reference")
        engine = None
    else:
        check_stats(ref, *view, False)
        engine = check_reference(ref, doc["path"], view, rows)

    # Preserve trace order and multiplicity, even for equal-sized images on one page.
    require(len(page["placements"]) == len(rows), "wrong placement count")
    for got, expected in zip(page["placements"], rows):
        actual = {k: v for k, v in got.items() if k not in ("worker", "reference", "metric", "status")}
        require(actual == expected, "placement differs from trace")
        x, y, right, bottom = expected["rect"]
        w, h = right - x, bottom - y
        ours = check_stats(got["worker"], w, h, reject)
        if [w, h] == view:
            require(ours == worker["sha256"], "full worker crop digest mismatch")
        if reject:
            require(got["status"] == "rejected" and "metric" not in got and "reference" not in got,
                    "wrong negative outcome")
            continue
        theirs = check_stats(got["reference"], w, h, False)
        if [w, h] == view:
            require(theirs == ref["sha256"], "full reference crop digest mismatch")
        metric = got["metric"]
        diff = metric["diff"]
        require(type(diff) is int and 0 <= diff and 100 * diff <= w * h,
                "invalid count or more than 1% different")
        require(got["status"] == "within" and (ours != theirs or diff == 0) and
                metric == dict(w=w, h=h, identical=ours == theirs, diff=diff,
                               pct=100.0 * diff / (w*h), size_note=None, size_mismatch=False),
                "inconsistent crop metric or result")
    return engine


def verify(report):
    data = (HERE / "inventory.json").read_bytes()
    require(hashlib.sha256(data).hexdigest() == report["inventory_sha256"] == INVENTORY,
            "inventory digest changed")
    inventory = json.loads(data)
    require(report["full_pass"] is True and report["match"] is None and "error" not in report and
            report["dpi"] == inventory["dpi"] == 72 and report["channel_tolerance"] == 32 and
            report["max_percent"] == 1.0 and report["inventory_counts"] == inventory["counts"] and
            report["mutool"] == inventory["versions"]["mutool"] == "mutool version 1.25.1",
            "invalid report header, versions or tolerance")
    expected, exclusions = {}, []
    for doc in inventory["files"]:
        objects = {obj["object"]: obj for obj in doc["objects"]}
        exclusions.extend(dict(path=doc["path"], object=obj) for obj in objects.values()
                          if obj["expect"] in ("unsupported", "unused"))
        for item in doc["placements"]:
            obj = objects[item["object"]]
            key = doc["path"], item["page"]
            expected.setdefault(key, (doc, []))[1].append(
                dict(item, native=[obj["width"], obj["height"]]))
    require(report["excluded"] == exclusions and len(exclusions) == 2, "wrong exclusions")
    results, engines = Counter(), Counter()
    for page in report["pages"]:
        key = page["path"], page["page"]
        require(key in expected, "unexpected or duplicate page")
        doc, rows = expected.pop(key)
        try:
            engine = check_page(page, doc, rows)
        except (ValueError, KeyError, TypeError, IndexError) as exc:
            raise ValueError(f"{key}: {exc}") from exc
        if engine:
            engines[engine] += 1
        results.update(row["status"] for row in page["placements"])
    require(not expected and len(report["pages"]) == 161, "missing page")
    require(dict(results) == report["results"] == {"within": 157, "rejected": 5} and
            dict(engines) == report["references"] == {"MuPDF": 129, "PDF.js": 27},
            "wrong result or reference counts")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", nargs="?", type=Path, default=HERE / "report.json")
    args = parser.parse_args()
    try:
        verify(json.loads(args.report.read_bytes(), object_pairs_hook=unique))
    except (ValueError, KeyError, TypeError, IndexError, OSError) as exc:
        sys.exit(f"Invalid JBIG2 report: {exc}")
    print("Verified 161 pages, 157 placements within tolerance, 5 rejections, 2 exclusions.")


if __name__ == "__main__":
    main()
