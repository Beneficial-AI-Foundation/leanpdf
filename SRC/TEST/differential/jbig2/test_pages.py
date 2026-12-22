#!/usr/bin/env python3
"""Offline checks for pages.py. Run with python3 -I test_pages.py."""
from collections import Counter
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("jbig2_pages", Path(__file__).with_name("pages.py"))
pages = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pages)


def image(data):
    return pages.pixels.Image(len(data), 1, b"".join(bytes([v])*3 for v in data))


class Gate(unittest.TestCase):
    def setUp(self):
        self.row = dict(rect=[0, 0, 2, 1], expect="paint", object=9, view=[2, 1], page=1,
                        native=[2, 1], role="image")
        self.args = SimpleNamespace(client="wrapped", worker="worker", pdfjs_dist="dist",
                                    temp_dir=None)

    def test_inventory(self):
        inventory = json.loads(pages.INVENTORY.read_text())
        groups = pages.placements(inventory)
        self.assertEqual(len(groups), 161)
        self.assertEqual(Counter(len(rows) for _, rows in groups.values()), {1: 160, 2: 1})
        suite = [path for path, _ in groups if pages.bitmap_suite(path)]
        self.assertEqual(len(suite), 99)
        self.assertEqual(sum("/bitmap-" in path for path in suite), 96)
        self.assertFalse(pages.bitmap_suite("pdf_jbig2/other/bitmap-sample.pdf"))
        inventory["files"][0]["placements"].clear()
        with self.assertRaisesRegex(ValueError, "inventory changed"):
            pages.placements(inventory)

    def test_crop(self):
        ref = image([0, 255] + [0]*500)
        for value, expected in ((128, "placeholder"), (255, "blank"), (0, "mismatch")):
            ours = image([value, value] + [0]*500)
            self.assertEqual(pages.compare(ours, ref, self.row)["status"], expected)
        self.assertEqual(pages.compare(ref, ref, self.row)["status"], "within")
        with self.assertRaisesRegex(ValueError, "blank"):
            pages.valid_reference(image([255, 255, 0]), [self.row])

    def test_threshold(self):
        # One pixel at the maximum allowed rate. The second exceeds it.
        ref = image([0]*100)
        for values, expected in (([33], "within"), ([33, 33], "mismatch"), ([32]*100, "within")):
            got = pages.compare(image(values+[0]*(100-len(values))), ref,
                                dict(self.row, rect=[0, 0, 100, 1]))
            self.assertEqual(got["status"], expected)

    def test_rejection(self):
        row = dict(self.row, expect="reject")
        self.assertEqual(pages.compare(image([255, 255]), None, row)["status"], "rejected")
        for values in ([255, 255, 0], [128, 128], [0, 255]):
            self.assertEqual(pages.compare(image(values), None, row)["status"], "negative painted")

    def test_native_worker_path(self):
        self.args.client = None
        self.args.worker = ".lake/build/bin/worker"
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp)
            (d / "worker.rgba").write_bytes(bytes([0, 0, 0, 255, 255, 255, 255, 255]))
            with patch.object(pages, "run", return_value=SimpleNamespace(stdout="1 2 1", stderr="")) as r:
                pages.worker(self.args, "doc", d, 1, 1, [2, 1], {})
                self.assertEqual(r.call_args.args[0][-5], str(Path.cwd() / self.args.worker))

    def test_worker(self):
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp)
            data = b"\x00\x00\x00\xff\xff\xff\xff\xff"
            (d / "worker.rgba").write_bytes(data)
            with patch.object(pages, "run", return_value=SimpleNamespace(stdout="1 2 1", stderr="")) as r:
                got = pages.worker(self.args, "doc", d, 1, 1, [2, 1], {})
                self.assertEqual(got.rgb, image([0, 255]).rgb)
                r.assert_called_once_with(["wrapped", "worker", "doc", "1", "1", d / "worker.rgba"])
                with self.assertRaisesRegex(ValueError, "view"):
                    pages.worker(self.args, "doc", d, 1, 1, [1, 2], {})
                with self.assertRaisesRegex(ValueError, "page count"):
                    pages.worker(self.args, "doc", d, 1, 2, [2, 1], {})
            for bad in (data[:-1], data[:-1]+b"\0"):
                with self.assertRaises(ValueError):
                    pages.from_rgba(bad, 2, 1)

    def test_password_scope(self):
        docs = json.loads(pages.INVENTORY.read_text())["files"]
        fixture, = [doc for doc in docs if doc["password_required"]]
        token = "test1234"
        pages.check_password(fixture, token)
        for other in (dict(fixture, path="other.pdf"), dict(fixture, sha256="0"*64),
                      dict(fixture, password_required=False)):
            with self.assertRaises(ValueError):
                pages.check_password(other, token)
        for invalid in ("", None, "a"*33, "test123\n", "éest1234"):
            with self.assertRaises(ValueError):
                pages.check_password(fixture, invalid)
        for doc in docs:
            if not doc["password_required"]:
                pages.check_password(doc, "")
                with self.assertRaises(ValueError):
                    pages.check_password(doc, token)

    def test_password_transport(self):
        # The stand-in reads through EOF, with no PDF parser or worker.
        token = "test1234"
        stub = ("import sys; data=sys.stdin.buffer.read(); "
                "print(data.hex()); sys.stderr.buffer.write(data)")
        got = pages.run([sys.executable, "-I", "-c", stub], password=token, feed=True)
        self.assertEqual(got.stdout.strip(), token.encode("ascii").hex())
        self.assertNotIn(token, got.stderr)
        with tempfile.TemporaryDirectory() as tmp:
            self.args.decoder = Path(tmp)
            pdf = Path(tmp) / "corpus/files" / pages.ENCRYPTED_PATH
            pdf.parent.mkdir(parents=True)
            pdf.write_bytes(b"original")
            digest = pages.sha(pdf.read_bytes())
            doc = dict(path=pages.ENCRYPTED_PATH, sha256=digest, password_required=True, pages=1)

            def client(cmd, **kw):
                self.assertEqual(cmd, ["wrapped", "worker", pdf, "1", "1", cmd[5],
                                       "--user-password-stdin"])
                self.assertEqual(kw["input"], token.encode("ascii"))
                self.assertNotIn("env", kw)
                self.assertEqual(pdf.read_bytes(), b"original")
                cmd[5].write_bytes(bytes([0, 0, 0, 255, 255, 255, 255, 255]))
                return SimpleNamespace(stdout=b"1 2 1", stderr=kw["input"], returncode=0)

            with patch.object(pages, "ENCRYPTED_SHA256", digest), \
                    patch.object(pages, "reference", return_value=image([0, 255])), \
                    patch.object(pages.subprocess, "run", side_effect=client) as runner:
                result = pages.check_page(self.args, doc, [self.row], token)
                runner.assert_called_once()
                self.assertEqual(result["placements"][0]["status"], "within")
                self.assertNotIn(token, json.dumps(result))
                runner.reset_mock()
                runner.side_effect = None
                runner.return_value = SimpleNamespace(stdout=b"", stderr=token.encode(), returncode=1)
                failed = pages.check_page(self.args, doc, [self.row], token)
                runner.assert_called_once()  # no ordinary open retry
                self.assertEqual(failed["placements"][0]["status"], "error")
                self.assertNotIn(token, json.dumps(failed))
                runner.reset_mock()
                pdf.write_bytes(b"replacement")
                bad = pages.check_page(self.args, doc, [self.row], token)
                self.assertIn("digest", bad["error"])
                runner.assert_not_called()

    def test_reference_password_redaction(self):
        token = "test1234"
        log = {}
        failure = subprocess.TimeoutExpired(["mutool", "-p", token], 1)
        node = SimpleNamespace(returncode=1, stderr=token, stdout="")
        with patch.object(pages, "run", side_effect=failure), \
                patch.object(pages.subprocess, "run", return_value=node):
            with self.assertRaisesRegex(ValueError, "PDF.js exit") as err:
                pages.reference(self.args, Path("doc"), 1, [self.row], token, Path("."), log)
        self.assertNotIn(token, str(err.exception))
        self.assertNotIn(token, json.dumps(log))

    def test_no_credit_on_error(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.args.decoder = Path(tmp)
            root = Path(tmp) / "corpus/files"
            root.mkdir(parents=True)
            (root / "doc").write_bytes(b"doc")
            doc = dict(path="doc", sha256=pages.sha(b"doc"), password_required=False, pages=1)
            with patch.object(pages, "worker", side_effect=subprocess.TimeoutExpired("worker", 1)):
                out = pages.check_page(self.args, doc, [dict(self.row, expect="reject")], "")
                self.assertIn("error", out["worker"])
                self.assertEqual(out["placements"][0]["status"], "error")
            doc["sha256"] = "unverified"
            out = pages.check_page(self.args, doc, [self.row], "")
            self.assertIn("digest", out["error"])

    def test_paints(self):
        info = dict(paints=[dict(op="paintImageXObject", width=1, height=1,
                                 decodedWidth=2, decodedHeight=1)])
        pages.check_paints(info, [dict(self.row, role="Mask")])
        for rows in ([self.row, self.row], [dict(self.row, role="stencil")]):
            with self.assertRaisesRegex(ValueError, "missing PDF.js paint"):
                pages.check_paints(info, rows)

    def test_native_oracle(self):
        # Black at the top left and bottom right. Set all padding bits.
        data = bytearray(62) + bytearray(bytes(49) + b"\x01\xff\xff") * 400
        data[62 + 399*52] = 128
        data[62 + 49] |= 2
        with self.assertRaisesRegex(ValueError, "digest mismatch"):
            pages.bitmap_rgb(data)
        with patch.object(pages, "BMP_SHA256", pages.sha(data)):
            self.assertEqual(pages.bitmap_rgb(data),
                             bytes(3) + b"\xff" * (3*(399*400-2)) + bytes(3))
        with self.assertRaisesRegex(ValueError, "native bitmap placement"):
            pages.native_oracle(Path("."), [self.row], {})

    def test_silent_reference_mismatch(self):
        # A single changed channel, even within the worker tolerance, requires
        # a second renderer. Neither candidate may inherit the worker threshold.
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp)
            exact = image([0, 255]).rgb
            wrong = b"\x01" + exact[1:]
            header = b"P6\n2 1\n255\n"
            (d / "mupdf.ppm").write_bytes(header + wrong)
            (d / "pdfjs.ppm").write_bytes(header + exact)
            info = dict(version="test", width=2, height=1, warnings=[],
                        paints=[dict(op="paintImageXObject", width=2, height=1)])
            js = SimpleNamespace(stderr="", stdout=json.dumps(info), returncode=0)
            with patch.object(pages, "run", return_value=SimpleNamespace(stderr="")), \
                    patch.object(pages.subprocess, "run", return_value=js) as node:
                def render(log):
                    return pages.reference(self.args, Path("doc"), 1, [self.row], "", d,
                                           log, oracle=exact)

                report = {"bitmap": {}}
                self.assertEqual(render(report).rgb, exact)
                self.assertFalse(report["bitmap"]["MuPDF"]["exact"])
                self.assertTrue(report["bitmap"]["PDF.js"]["exact"])
                self.assertEqual(report["engine"], "PDF.js")
                (d / "pdfjs.ppm").write_bytes(header + wrong)
                with self.assertRaisesRegex(ValueError, "PDF.js differs"):
                    render({"bitmap": {}})
                (d / "mupdf.ppm").write_bytes(header + exact)
                node.reset_mock()
                self.assertEqual(render({"bitmap": {}}).rgb, exact)
                node.assert_not_called()

    def test_reference_selection(self):
        # A failed decoder may still return zero. Require a clean fallback.
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp)
            ppm = b"P6\n2 1\n255\n" + image([0, 255]).rgb
            (d / "mupdf.ppm").write_bytes(ppm)
            (d / "pdfjs.ppm").write_bytes(ppm)
            mu = SimpleNamespace(stderr="warning: ICC support is not available")
            info = dict(version="test", width=2, height=1, warnings=[],
                        paints=[dict(op="paintImageXObject", width=2, height=1)])
            js = SimpleNamespace(stderr="", stdout=json.dumps(info), returncode=0)
            log = {}
            with patch.object(pages, "run", return_value=mu), \
                    patch.object(pages.subprocess, "run", return_value=js) as node:
                def ref():
                    return pages.reference(self.args, Path("doc"), 1, [self.row], "", d, log)

                self.assertEqual(ref().rgb, image([0, 255]).rgb)
                node.assert_not_called()
                mu.stderr = "warning: padding truncated image"
                ref()
                self.assertEqual(log["engine"], "PDF.js")
                self.assertIn("fallback_reason", log)
                js.stdout = json.dumps(dict(info, warnings=["unknown warning"]))
                with self.assertRaisesRegex(ValueError, "warnings"):
                    ref()
            (d / "bad.ppm").write_bytes(ppm + b"x")
            with self.assertRaises(ValueError):
                pages.ppm(d / "bad.ppm", [2, 1])


if __name__ == "__main__":
    unittest.main()
