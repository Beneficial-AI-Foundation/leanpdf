#!/usr/bin/env python3
"""Compare pinned JBIG2 placements in the production worker at inventory.json's 72 dpi view.

python3 -I SRC/TEST/differential/jbig2/pages.py --decoder DIR --pdfjs-dist DIR --report FILE
Build worker first. --client replaces the Lean invocation. Keep its five arguments
for ordinary documents. For issue3371.pdf also forward --user-password-stdin
as argument six and pipe stdin through to the client (see encrypted.md).
--match SUBSTRING selects diagnostic runs which cannot certify full coverage.

A successful negative is an opaque white page. Each of the five negative PDFs
has just the invalid image paint on white. A process failure never counts as
rejection. PDF.js is a fallback for an unusable MuPDF reference only, selected
without looking at the worker result. For the Serenity bitmap suite also fetch
the decoder corpus's serenity group. Require the selected renderer to reproduce
the pinned BMP exactly before scoring the worker. Keep the raw diagnostics.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
INVENTORY = HERE / "inventory.json"
CLIENT = ROOT / "SRC/LEAN/TOOLS/corpus/Jbig2WorkerPage.lean"
SPEC = importlib.util.spec_from_file_location("pixels", HERE.parent / "pixels.py")
pixels = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(pixels)
COUNTS = {"paint": 157, "reject": 5}
ENCRYPTED_PATH = "pdf_jbig2/pdf.js/test/pdfs/issue3371.pdf"
ENCRYPTED_SHA256 = "0c3fb45d9b61ea762b4b3298c8c47e5375e83d151d356d87d740bcb85d953473"
FAILURES = (ValueError, OSError, subprocess.SubprocessError, pixels.Bad)


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def placements(inventory):
    """Keep every invocation including repeated use of one image."""
    require(inventory["dpi"] == 72, "inventory scale changed")
    groups = {}
    counts = Counter()
    for doc in inventory["files"]:
        by_page = defaultdict(list)
        objects = {o["object"]: o for o in doc["objects"]}
        for p in doc["placements"]:
            require(doc["corpus"] == "pdf_jbig2", "new host placement needs source mapping")
            require(1 <= p["page"] <= doc["pages"], "page outside document")
            require(objects[p["object"]]["expect"] == p["expect"], "paint expectation changed")
            w, h = p["view"]
            x, y, r, b = p["rect"]
            require(0 <= x < r <= w and 0 <= y < b <= h, "invalid inventory crop")
            obj = objects[p["object"]]
            by_page[p["page"]].append(dict(p, native=[obj["width"], obj["height"]]))
            counts[p["expect"]] += 1
        for page, rows in by_page.items():
            key = doc["path"], page
            require(key not in groups, "duplicate source page")
            require(all((r["view"], r["expect"]) == (rows[0]["view"], rows[0]["expect"])
                        for r in rows), "inconsistent view or mixed negative page")
            groups[key] = doc, rows
    require(counts == inventory["counts"]["placements"] == COUNTS, "placement inventory changed")
    return groups


def check_password(doc, password):
    """Only the original, pinned fixture can opt into authenticated open."""
    encrypted = doc["path"] == ENCRYPTED_PATH
    require(doc["password_required"] == encrypted and isinstance(password, str)
            and bool(password) == encrypted, "source password mismatch")
    if encrypted:
        require(doc["sha256"] == ENCRYPTED_SHA256, "encrypted fixture digest mismatch")
        require(re.fullmatch(r"[a-zA-Z0-9]{8}", password), "unexpected fixture password format")


def redact(text, password):
    return text.replace(password, "[redacted]") if password else text


def run(cmd, *, password="", feed=False):
    if feed:
        result = subprocess.run(cmd, cwd=ROOT, capture_output=True, timeout=210,
                                input=password.encode("ascii"))
        result.stdout = result.stdout.decode("utf-8", errors="replace")
        result.stderr = result.stderr.decode("utf-8", errors="replace")
    else:
        result = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, errors="replace",
                                timeout=210)
    # Remove the fixture value before storing diagnostics or truncating an error.
    result.stderr = redact(result.stderr, password)
    result.stdout = redact(result.stdout, password)
    require(result.returncode == 0,
            f"{Path(cmd[0]).name} exit {result.returncode}: {result.stderr[-3000:]}")
    return result


def checked_image(image, view):
    require([image.w, image.h] == view, f"unexpected view {image.w}x{image.h}, expected {view}")
    return image


def from_rgba(data, w, h):
    require(w > 0 and h > 0 and len(data) == w*h*4, "invalid RGBA size")
    require(data[3::4] == b"\xff" * (w*h), "nonopaque worker pixels")
    rgb = bytearray(w*h*3)
    for c in range(3):
        rgb[c::3] = data[c::4]
    return pixels.Image(w, h, rgb)


def worker(args, pdf, tmp, page, count, view, log, *, password=""):
    out = tmp / "worker.rgba"
    client = [args.client] if args.client else ["lake", "env", "lean", "--run", CLIENT]
    # The native client starts the worker in a different working directory.
    # Wrappers may map their own paths inside a container.
    executable = args.worker if args.client else str(Path(args.worker).absolute())
    cmd = [*client, executable, pdf, str(page), "1", out]
    if password:
        p = run([*cmd, "--user-password-stdin"], password=password, feed=True)
    else:
        p = run(cmd)
    log["stderr"] = p.stderr.strip()
    pages, w, h = map(int, p.stdout.split())
    log.update(pages=pages, view=[w, h])
    require(pages == count, f"worker page count {pages}, inventory {count}")
    return checked_image(from_rgba(out.read_bytes(), w, h), view)


def crop(im, rect):
    x, y, r, b = rect
    if rect == [0, 0, im.w, im.h]:
        return im
    return pixels.Image(r-x, b-y, b"".join(im.row(i)[3*x:3*r] for i in range(y, b)))


def stats(im):
    data = im.rgb
    flat = data[:3] * (im.w * im.h) == data
    return dict(sha256=sha(data), flat_rgb=list(data[:3]) if flat else None,
                blank=data == b"\xff"*len(data), placeholder=data == b"\x80"*len(data))


def valid_reference(im, rows):
    for row in rows:
        s = stats(crop(im, row["rect"]))
        require(not (s["blank"] or s["placeholder"]),
                f"blank or placeholder reference for object {row['object']}")
    return im


def ppm(path, view):
    data = path.read_bytes()
    require(data.startswith(b"P6"), "expected RGB P6")
    _, offset = pixels._pnm_tokens(data, 3)
    require(len(data) == offset + 3*view[0]*view[1], "incorrect reference payload length")
    return checked_image(pixels.read_pnm(data), view)


def check_mutool(stderr):
    # MuPDF often returns success after replacing a failed image with zeroes.
    require(not re.search(r"jbig2dec (?:error|fatal)|failed to decode|cannot decode|"
                          r"padding truncated image|read error|ignoring image|"
                          r"error (?:loading|decoding) image", stderr, re.I),
            "MuPDF reported image decoding failure")


def check_paints(info, rows):
    """Require each expected image, including the decoded extent of the mask in issue391."""
    paints = info.get("paints")
    require(isinstance(paints, list) and all(isinstance(p, dict) for p in paints),
            "missing PDF.js paint metadata")
    available = Counter((p.get("op"), p.get("decodedWidth", p.get("width")),
                         p.get("decodedHeight", p.get("height"))) for p in paints)
    for row in rows:
        op = "paintImageMaskXObject" if row["role"] == "stencil" else "paintImageXObject"
        key = op, *row["native"]
        require(available[key] > 0, f"missing PDF.js paint {key}")
        available[key] -= 1


# lean-jbig2 docs/deviations-from-spec.md §2 and corpus/manifest.json.
# These PDFs show SerenityOS's bitmap.bmp at native size. Other 399x400
# pages do not qualify by dimensions alone.
BMP_PATH = "serenity/Tests/LibGfx/test-inputs/bmp/bitmap.bmp"
BMP_SHA256 = "331e14f1e4650c288e95e7b3a2fdbf5d5c44a099e361a4041ca69c6eff494c1c"


def bitmap_suite(path):
    return re.fullmatch(r"pdf_jbig2/pdf[.]js/test/pdfs/(?:bitmap-[^/]+|issue20439|"
                        r"issue17871_(?:top|bottom)_right)[.]pdf", path) is not None


def bitmap_rgb(data):
    """Expand only this pinned BMP. Bottom-up DWORD-aligned rows, palette 0 white, 1 black."""
    require(sha(data) == BMP_SHA256, "bitmap.bmp digest mismatch")
    table = [bytes(0 if value & (128 >> bit) else 255 for bit in range(8) for _ in range(3))
             for value in range(256)]
    # 399 pixels occupy 50 bytes. Discard the last bit and two padding bytes per row.
    return b"".join(b"".join(table[v] for v in data[pos:pos+50])[:399*3]
                    for pos in range(62 + 399*52, 61, -52))


# SRC/DOC/deviations-from-spec.md D-005 explains the independent reference check.
def native_oracle(decoder, rows, log):
    row = rows[0]
    require(len(rows) == 1 and row["page"] == 1 and row["role"] == "image" and
            row["native"] == row["view"] == [399, 400] and row["rect"] == [0, 0, 399, 400] and
            row["transform"] == [399, 0, 0, 400, 0, 0], "expected a native bitmap placement")
    rgb = bitmap_rgb((decoder / "corpus/files" / BMP_PATH).read_bytes())
    log["bitmap"] = dict(path=BMP_PATH, sha256=BMP_SHA256, rgb_sha256=sha(rgb))
    return rgb


def verify_renderer(im, engine, oracle, log):
    if oracle is not None:
        log["bitmap"][engine] = dict(rgb_sha256=sha(im.rgb), exact=im.rgb == oracle)
        require(im.rgb == oracle, f"{engine} differs from pinned bitmap.bmp")


def reference(args, pdf, page, rows, password, tmp, log, *, oracle=None):
    view = rows[0]["view"]
    out = tmp / "mupdf.ppm"
    try:
        p = run(["mutool", "draw", "-F", "pnm", "-c", "rgb", "-r", "72",
                 "-p", password, "-o", out, pdf, str(page)], password=password)
        log["mutool_messages"] = p.stderr.replace(str(pdf), pdf.name).strip()
        check_mutool(p.stderr)
        im = valid_reference(ppm(out, view), rows)
        verify_renderer(im, "MuPDF", oracle, log)
        log["engine"] = "MuPDF"
        return im
    except FAILURES as e:
        # A MuPDF timeout may include the entire reference command.
        log["fallback_reason"] = redact(str(e), password)
    require(args.pdfjs_dist, "no PDF.js distribution supplied for fallback")
    out = tmp / "pdfjs.ppm"
    env = dict(os.environ, PDFJS_PASSWORD=password)
    p = subprocess.run(["node", HERE / "pdfjs-page.mjs", args.pdfjs_dist, pdf, str(page),
                        "1", out], cwd=ROOT, env=env, capture_output=True, text=True,
                       errors="replace", timeout=210)
    p.stderr = redact(p.stderr, password)
    log["pdfjs_stderr"] = re.sub(r"^\(node:[0-9]+\)", "(node:PID)", p.stderr.strip(), flags=re.MULTILINE)
    require(p.returncode == 0, f"PDF.js exit {p.returncode}: {p.stderr[-1500:]}")
    info = json.loads(redact(p.stdout, password))
    log["pdfjs"] = info
    require(isinstance(info, dict) and info.get("version") and
            [info.get("width"), info.get("height")] == view, "invalid PDF.js metadata")
    require(info.get("warnings") == [], "PDF.js reported warnings")
    check_paints(info, rows)
    im = valid_reference(ppm(out, view), rows)
    verify_renderer(im, "PDF.js", oracle, log)
    log["engine"] = "PDF.js"
    return im


def compare(ours, ref, row):
    a = crop(ours, row["rect"])
    detail = dict(worker=stats(a))
    if row["expect"] == "reject":
        return dict(detail, status="rejected" if stats(ours)["blank"] else "negative painted")
    b = crop(ref, row["rect"])
    detail["reference"] = stats(b)
    metric = pixels.compare_images(a, b)
    if detail["worker"]["placeholder"]:
        status = "placeholder"
    elif detail["worker"]["blank"]:
        status = "blank"
    elif metric["pct"] > pixels.TAU or metric["size_mismatch"]:
        status = "mismatch"
    else:
        status = "within"
    return dict(detail, status=status, metric=metric)


def check_page(args, doc, rows, password):
    page, view = rows[0]["page"], rows[0]["view"]
    result = dict(path=doc["path"], sha256=doc["sha256"], page=page, view=view,
                  worker={}, reference={}, placements=[dict(r, status="error") for r in rows])
    pdf = args.decoder / "corpus/files" / doc["path"]
    try:
        require(sha(pdf.read_bytes()) == doc["sha256"], "source digest mismatch")
        check_password(doc, password)
        with tempfile.TemporaryDirectory(dir=args.temp_dir) as d:
            tmp = Path(d)
            ref = None
            if rows[0]["expect"] == "paint":
                try:
                    oracle = None
                    if bitmap_suite(doc["path"]):
                        oracle = native_oracle(args.decoder, rows, result["reference"])
                    ref = reference(args, pdf, page, rows, password, tmp, result["reference"],
                                    oracle=oracle)
                    result["reference"].update(stats(ref))
                except FAILURES as e:
                    result["reference"]["error"] = str(e)
            try:
                ours = worker(args, pdf, tmp, page, doc["pages"], view, result["worker"],
                              password=password)
                result["worker"].update(stats(ours))
            except FAILURES as e:
                result["worker"]["error"] = str(e)
                return result
            for row in result["placements"]:
                if "error" in result["reference"]:
                    row["worker"] = stats(crop(ours, row["rect"]))
                    row["status"] = "reference unavailable"
                else:
                    row.update(compare(ours, ref, row))
    except FAILURES as e:
        result["error"] = str(e)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--decoder", type=Path, default=ROOT / ".lake/packages/jbig2")
    parser.add_argument("--worker", default=str(ROOT / ".lake/build/bin/worker"))
    parser.add_argument("--client", type=Path)
    parser.add_argument("--pdfjs-dist", type=Path)
    parser.add_argument("--temp-dir", type=Path)
    parser.add_argument("--report", required=True, type=Path)
    parser.add_argument("--match", help="only paths containing this substring (diagnostic)")
    args = parser.parse_args()
    for key in ("decoder", "client", "pdfjs_dist", "temp_dir"):
        if getattr(args, key):
            setattr(args, key, getattr(args, key).resolve())
    inv = json.loads(INVENTORY.read_text())
    groups = placements(inv)
    manifest = json.loads((args.decoder / "corpus/manifest.json").read_text())
    passwords = {f["path"]: f.get("pdf_password", "")
                 for f in manifest["groups"]["pdf_jbig2"]["files"]}
    v = run(["mutool", "-v"])
    report = dict(inventory_sha256=sha(INVENTORY.read_bytes()), dpi=72,
                  mutool=(v.stdout+v.stderr).strip(), channel_tolerance=pixels.TOL,
                  max_percent=pixels.TAU, match=args.match, inventory_counts=inv["counts"],
                  excluded=[dict(path=f["path"], object=o) for f in inv["files"]
                            for o in f["objects"] if o["expect"] in ("unused", "unsupported")],
                  pages=[])
    counts = Counter()
    for (path, page), (doc, rows) in groups.items():
        if args.match and args.match not in path:
            continue
        record = check_page(args, doc, rows, passwords.get(path, ""))
        report["pages"].append(record)
        for row in record["placements"]:
            counts[row["status"]] += 1
            if row["status"] not in ("rejected", "within") or args.match:
                reason = record.get("error") or record["worker"].get("error") or \
                    record["reference"].get("error") or row.get("metric", {}).get("pct", "")
                print(path, page, row["object"], row["status"], reason, flush=True)
    require(counts, "no matching placements")
    report["results"] = dict(counts)
    report["references"] = dict(Counter(r["reference"].get("engine", "unavailable")
                                        for r in report["pages"]
                                        if r["placements"][0]["expect"] == "paint"))
    report["full_pass"] = not args.match and counts == {
        "within": COUNTS["paint"], "rejected": COUNTS["reject"]}
    args.report.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    print(f"{len(report['pages'])} pages, {dict(counts)}, full_pass={report['full_pass']}")
    return int(any(k not in ("within", "rejected") for k in counts))


if __name__ == "__main__":
    sys.exit(main())
