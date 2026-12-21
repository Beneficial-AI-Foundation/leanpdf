# A strict worker open for the encrypted JBIG2 fixture

The corpus client uses an explicit strict open for the one encrypted fixture.
It passes the original PDF to the confined worker. Existing callers keep the
ordinary empty-user-password behavior. The password is public test data.
This comparison harness is unsuitable for private credentials.

## Reproducing the authenticated open

Use the [LeanPDF comparison procedure](../../../DOC/jbig2-pages.md) and
add `--match issue3371` for this placement alone. Only the full run can
establish coverage. Look for `issue3371.pdf` in the [report](report.json).

The [archived SafePDF comparison](https://github.com/Beneficial-AI-Foundation/safe-pdf/blob/36592e522dc5fc21fae377f566d9e9ce0422c141/SRC/TEST/differential/jbig2/report.json)
used its worker at `1aec64d`. It opened one encrypted page without repair.
The opaque 596 × 842 render contained no blank or gray placeholder. Against
MuPDF 1.25.1, 87 of 501,832 pixels (0.01734%) differed at 72 dpi, below the
1% limit. The LeanPDF comparison renders the original file again.

## Evidence on the original file

The decoder manifest's `pdf_password` for
`pdf_jbig2/pdf.js/test/pdfs/issue3371.pdf` is eight ASCII alphanumeric bytes.
The [inventory](inventory.json) identifies the file by SHA-256
`0c3fb45d9b61ea762b4b3298c8c47e5375e83d151d356d87d740bcb85d953473`
and the manifest gives 12,323 bytes. This is the only password-bearing PDF
in the inventory.

* qpdf 12.2.0 reports PDF 1.6, Standard security handler at object 8,
  `/V 4`, `/R 4`, `/Length 128`, `/P -1028`. The default stream and string
  filters both select `/StdCF` with `/CFM /AESV2` and a 16-byte key.
  The empty password fails. The supplied password satisfies **both** the
  user and owner checks. Only user authentication is needed.
* With the supplied password, qpdf reports one page with recovery disabled.
  Its separate `--check` returns 3 with a linearization warning about an
  uncompressed object after a compressed one in a cross-reference stream.
  This warning is independent of the password failure.
* Page 1 paints object 13 as `/Im0`, a 2480 × 3507 one-bit JBIG2 stencil
  with no globals. Its full-page 72 dpi crop is `[0, 0, 596, 842]`.
  PDF.js 6.5.438 reported the stencil and five image paints without warnings
  on the authenticated original. The worker is scored independently.

To repeat the metadata check, run from the LeanPDF root with `DECODER` set to
the lean-jbig2 checkout containing the fetched PDFs. This prints neither the
password nor the encryption parameters that contain key material.

```sh
python3 -I - "$DECODER" <<'PY'
import hashlib, json, pathlib, subprocess, sys
root = pathlib.Path(sys.argv[1]) / "corpus"
files = json.loads((root / "manifest.json").read_text())["groups"]["pdf_jbig2"]["files"]
entry, = [f for f in files if f["path"] == "pdf_jbig2/pdf.js/test/pdfs/issue3371.pdf"]
pdf = root / "files" / entry["path"]
data = pdf.read_bytes()
assert len(data) == entry["size"] == 12323
assert hashlib.sha256(data).hexdigest() == entry["sha256"]
pw = entry["pdf_password"].encode("ascii")
assert len(pw) == 8 and pw.isalnum()
cmd = ["qpdf", "--password-file=-", "--suppress-recovery", "--json=2",
       "--json-key=encrypt", "--json-key=pages", pdf]
doc = json.loads(subprocess.check_output(cmd, input=pw + b"\n"))
e = doc["encrypt"]
print(len(doc["pages"]), e["userpasswordmatched"], e["ownerpasswordmatched"])
print({k: e["parameters"][k] for k in ("V", "R", "bits", "P", "streammethod", "stringmethod")})
PY
```

## Historical baseline before authenticated open

The SafePDF baseline used the original bytes in the confined Linux worker
container with an empty environment, no substitute fonts, default limits and
the 2048 MiB and 60 s fences. The worker reported confinement. The sequence
was `openDoc bytes false`, `info`, `openDoc bytes true`, `info`, `quit`.
Both opens returned `.error .openFailed` identifying the unsupported nonempty
user password. Both queries returned `.error .noDocument`. The worker returned
`.bye` and exited 0.

The strict attempt reaches encryption setup. In [Core.Open](../../../LEAN/CODE/LeanPdf/Core/Open.lean),
`strictOpenB` runs `loadChainB`, `checkSize`, then `ofChain`, where
`OpenDoc.withCrypt` calls `Crypt.setup` before root validation.
[Error.isFinal](../../../LEAN/CODE/LeanPdf/Core/Error.lean) includes encryption
errors, so `openFileBLogged` cannot retry these via repair. This historical
test exercised tag 1 only. It remains a control for the default behavior.

## Corpus client

[pages.py](pages.py) checks the original bytes against the inventory SHA-256
before starting either renderer. It also checks the exact path and digest
above, the inventory password flag and the manifest password format. A missing
or unexpected value fails the comparison. There is no retry with a different
open mode or PDF.

For ordinary files a `--client` wrapper receives the usual five arguments.
For the encrypted fixture it must forward the sixth argument and stdin to
[Jbig2WorkerPage](../../../LEAN/TOOLS/corpus/Jbig2WorkerPage.lean).

```text
CLIENT WORKER PDF PAGE DENOM RGBA [--user-password-stdin]
```

Pass exactly the eight manifest bytes followed by EOF, without a newline.
For example, a Docker wrapper needs `docker exec -i` for that invocation.
The wrapper must preserve the argument order after mapping the input and
output paths. It must keep the stdin pipe separate from the output buffer.
The Lean client bounds input by reading at most 33 bytes and accepts 1–32
printable ASCII bytes. The worker startup configuration stays unchanged.

The worker client receives the password only through stdin. The independent
reference tools still use their original interfaces, MuPDF's `-p` argument
and the PDF.js runner's `PDFJS_PASSWORD` environment variable. The harness
redacts the fixture value from captured diagnostics, including a MuPDF
timeout that quotes its command. These precautions do not hide reference
arguments or environment variables from local process inspection.

## Worker contract

[Protocol tag 11](../../../LEAN/CODE/LeanPdf/Shell/Worker/Protocol.lean)
encodes `openDocUser bytes password` as two length-prefixed byte arrays.
There is no repair flag. The existing frame cap is
`min (maxInputBytes + 64) (2^32 - 1)`. A valid request needs at most 39
bytes of overhead including the password. The worker checks the PDF size
separately. The frame bounds extraction even for malformed requests.

[Api.openBytesUser](../../../DOC/api.md#reference) checks for 1–32 printable
ASCII bytes and accepts only Standard V4/R4 with AESV2 stream and string
defaults and a 16-byte key. [Crypt.setupUser](../../../LEAN/CODE/LeanPdf/Core/Crypt.lean)
pads the password for Algorithm 2 and checks the derived key against `/U`.
The session retains the key and omits the password. Plain files, unsupported
handlers, wrong passwords and owner-only credentials fail. The strict reader
charges chain and root validation to the opening budget and passes the
remaining budget and object cache to the page walk.

Any client able to send worker frames can explicitly request tag 11. Only
the corpus harness restricts this choice to the pinned fixture. Viewers and
the inspector keep the ordinary empty-password behavior. On a failed
authenticated open, [Serve.answer](../../../LEAN/CODE/LeanPdf/Shell/Worker/Serve.lean)
clears the previous document and returns
`.error .openFailed "authenticated open failed"`. Malformed frames follow
the protocol error path. The corpus client requires `.docInfo 1 false true`
before rendering at zoom 1 with no extra rotation. The open and render
deadlines remain 60 and 120 seconds.

## Regression checks

The three synthetic V4/R4 files are independent of the original source
PDF. Each includes the empty `/Resources` dictionary used by LeanPDF for
qpdf compatibility. Each is 1,571 bytes. The SHA-256 prefixes below
identify the new files. Run
`python3 -I SRC/TEST/adversarial/encrypted/generate.py --check` to
reproduce all 18 fixtures and compare the complete bytes.

| File | User password length in bytes | SHA-256 prefix |
| --- | ---: | --- |
| `userpw-aesv2-1.pdf` | 1 | `ab3085947e70bc40` |
| `userpw-aesv2.pdf` | 6 | `3a1a86da77d5cbb5` |
| `userpw-aesv2-32.pdf` | 32 | `4e9d5e9b8989db7d` |

* `python3 -I SRC/TEST/differential/jbig2/test_pages.py` checks the pinned
  input, transport, diagnostics and absence of retries with a stand-in client.
* [Tests.Crypt](../../../LEAN/TEST/Tests/Crypt.lean) uses independently
  generated AESV2 fixtures to check user authentication, decrypted objects,
  the original input and decode caps, and the ordinary password refusals.
* [Tests.Worker](../../../LEAN/TEST/Tests/Worker.lean) checks authenticated
  text and rendering, password lengths 0, 1, 32 and 33, owner-only and wrong
  passwords, and failed-open isolation. The original tag 1 controls exercise
  both repair settings.
