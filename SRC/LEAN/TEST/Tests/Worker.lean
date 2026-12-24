import LeanPdf.Api
import LeanPdf.Shell.Worker.Client
import LeanPdf.Shell.Worker.Serve
import LeanPdf.Shell.Worker.ExeName
import Tests.OptionalContent
import Tests.Attachments
import Tests.OpenSettings
import LeanPdf.Shell.Views.Pages

/-!
# Document worker, end to end (tasks 12.2a, 12.2d)

Plan.md §6 Phase 12, "Restricted, stoppable document worker". Spawns the real `worker`
executable (`.lake/build/bin/worker`, a default build target) through
`LeanPdf.Shell.Worker.Client` and checks:

* **End to end**: open `SRC/TEST/golden/text/latin.pdf` from its bytes; page count; page info;
  render page 1 and compare with the in-process render (`Core.Raster.Glyph.renderDocPage`
  with the same substitute fonts, `Worker.workerFonts`) **byte for byte**; the text of page 1
  equals the in-process `Core.Text.extractDocPage` (and the glyph count, and
  `Api.pageText` with annotations); outline and links of `SRC/TEST/golden/pages/outline.pdf`
  equal `Api.outline`; strict mode refuses a file that needs repair; requests before any
  open get `noDocument`; a bad page index and a bad rotation get `pageFailed`.
* **Authenticated opens** (JBIG2 integration §9). Synthetic AESV2 PDFs exercise
  the strict user request, ordinary empty-password behavior, authenticated text
  and rendering, document isolation after failed opens, and the input limit
  inside the frame cap.
* **JPX stencil polarity**: the worker opens three PDFs in strict mode. JP2 image
  XObjects, inline JP2 images and their unfiltered control must paint the same six bands.
* **JPX DeviceN tints**: an XObject and an inline image use the same indirect tint
  function and must both paint white and red.
* **Malformed frames** (tag 0, unknown tag, truncated field, trailing byte, zero
  denominator): each gets an `error .malformed` response and the worker keeps serving.
* **Oversized message**: a header above `requestCap` gets `error .tooLong` before any payload
  byte is sent, and the worker exits; a request above the cap is refused by the client
  without sending (`notEncodable`).
* **Kill mid-render**: a render at zoom 8 with a 20 ms timeout is killed (`timeout`), the
  process is gone, and a fresh worker opens and renders the next file.
* **Overhead**: page 1 at zoom 1 rendered 5 times in-process and through the worker (the
  worker's time includes the frame copy and pipe transfer); printed, not asserted.
* **Task 12.2d, the viewer's text and links**: for every page (at most 6) of eight golden files
  and of the optional-content fixture under three layers states, the worker's `pageIndex`
  answer equals the viewer's in-process index (`Select.PageIndex.ofText` of
  `Annot.extractDocPageAnnots`) cell for cell — text, separator, box, line, line directions,
  hidden flags — and the index the viewer rebuilds from it has the same text (byte for byte)
  and search text; `viewLinks` equals `Links.pageLinks`. Layered renders equal the in-process
  render under the same state, and differ between states; hidden text follows the state.
* **Startup flags**: `--no-subst` renders as in process without substitute fonts; a font search
  naming missing directories renders as the default; `--limits` reaches the worker; an unknown
  flag ends the worker with status 5.
* **Task 12.3, resource fences** (`--mem-limit-mib=`, `--cpu-limit-s=`, `Op.selfFence`): a
  worker with a 64 MiB ceiling asked for a ~124 MB render is ended (the watchdog: status 6;
  on Linux possibly an allocation failure under the rlimit backstop) instead of answering, while one with the
  viewer's ceiling renders the same page; a worker with a 1 s CPU fence that busy-loops 4 s
  before a render (`--test-spin-ms`) is ended by `SIGXCPU` before the loop ends (on Windows,
  task 20.4: the watchdogs, status 6 and status 7 exactly), while four
  requests of 0.6 s each (2.4 s in all) are answered: the fence is per request. Task 12.c1:
  the 64 MiB case (and on Windows the CPU case), and every fence check that fails, is run once more with the worker's
  stderr piped (`diagnose`) and its lines printed (`worker stderr: …`): the fences installed
  and the step that ended it.
* **Task 16.11, region requests** (`regionsPure` on the worker's pure handler `Serve.answer`,
  `regionsWorker` through the process): tiles (inner, origin, clipped corner, a 2²⁰-pixel
  window, rotated, under two layers states) equal the crop of the whole render of the same
  request byte for byte, on text and vector pages (latin.pdf, unicode.pdf, the
  optional-content fixture: no images, shadings or tiling patterns, whose tile edges task 16.9b
  makes exact); three tiles of one page prepare once (`State.prepares`), another key prepares
  again; a window past the page (right, below), a too-large window (1025 × 1024, 2048²), a
  bad page, zoom or rotation are `pageFailed` and prepare nothing; after `openDoc` of another
  document the cache is gone and a region is the new document's crop; `Request.region?`
  refuses an empty or too-large window; a full region answer fits `responseCap`.
* **Tasks 13.4d, 29.6, pages and tiles drawn partly** (`partialPure` on `Serve.answer`,
  `partialWorker` through the process): a page of 1400 full-page fills spends the render work
  allowance of the page and of a 512 × 512 window; both are answered with the pixels painted so far
  (equal to the in-process `renderDocPagePartial` and `renderWindowR`, without what the page draws
  last) and `complete = false`; a small window of the same page, a normal page and its tiles, and
  the same page and window under a larger allowance are `complete = true`; a tiny allowance (passed
  with `--limits`) stops a page of three fills that is complete under the default one; the
  prepared page is cached as before; the flag round-trips through the framing, and a corrupted flag byte, a cut frame and an oversized frame are refused.
* **Task 29.7a, document facts and attachments** (`factsAttachments`, `factsUser`, `stallNames`): on
  every golden and adversarial file and on fixtures with attachments, open settings, layers,
  labels, foreign annotations and saved marks, the worker's `docFacts` answer equals the shells'
  own in-process calls field for field and converts back to the core values, the first pages' font
  needs in `pageInfo` equal `Fonts.Missing.pageNeeds`, and a file that does not open gets the
  sentence the shells show; every kind of fact is non-empty in some case. `attachment i` equals
  `Attachments.decode` byte for byte, or its error text. Malformed facts and attachment frames are
  `malformed` and the worker keeps serving; the client refuses a facts frame above the cap, a cut
  one and a corrupted one; an answer above the cap is `responseTooLarge`. `LEANPDF_FACTS_CORPUS=DIR` adds the PDFs of a folder. After `openDocUser` the
  facts are the authenticated document's. The stall hook stalls exactly the requests it names.
-/

namespace LeanPdf.Tests.Worker

open LeanPdf LeanPdf.Core
open LeanPdf.Shell.Worker
open LeanPdf.Shell.Worker.Protocol (Request Response ErrorKind)

/-- Reports a failed check; 1 on failure. -/
def check (what : String) (ok : Bool) : IO Nat := do
  if ok then return 0
  IO.println s!"  FAIL worker: {what}"
  return 1

/-- The worker executable (absolute: the worker runs with `/` as working directory). -/
def workerExe : IO (Option System.FilePath) := do
  let p : System.FilePath := ".lake/build/bin" / LeanPdf.Shell.Worker.workerFileName
  if ← p.pathExists then return some (← IO.FS.realPath p) else return none

/-- A short description of a response, for failure messages. -/
def describe : Except ClientError Response → String
  | .error e => s!"client error {e}"
  | .ok (.error k m) => s!"error {reprStr k}: {m}"
  | .ok (.docInfo n r e) => s!"docInfo {n} {r} {e}"
  | .ok (.image w h d c) => s!"image {w}x{h} ({d.size} bytes, complete {c})"
  | .ok (.text s gs) => s!"text {s.length} chars, {gs.length} glyphs"
  | .ok _ => "other response"

/-- `true` iff the response is an error of kind `k`. -/
def isErr (k : ErrorKind) : Except ClientError Response → Bool
  | .ok (.error k' _) => k' == k
  | _ => false

/-- `true` iff the response is `docInfo` with `n` pages. -/
def isDoc (n : Nat) : Except ClientError Response → Bool
  | .ok (.docInfo n' _ _) => n' == n
  | _ => false

/-- Milliseconds since an arbitrary origin. -/
def nowMs : IO Nat := IO.monoMsNow

/-- A PDF that opens only through the repair path (no xref table). -/
def needsRepair : ByteArray :=
  ("%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n" ++
    "2 0 obj\n<< /Type /Pages /Kids [] /Count 0 >>\nendobj\ntrailer\n<< /Root 1 0 R >>\n%%EOF\n").toUTF8

private def checkImageBands (c : Client) (fixture : String) (bands : Array ByteArray) : IO Nat := do
  let bytes ← IO.FS.readBinFile s!"SRC/TEST/golden/jpx/{fixture}.pdf"
  let opened ← c.request (.openDoc bytes false)
  unless isDoc 1 opened do return ← check s!"{fixture} open ({describe opened})" false
  let rendered ← c.request (.render 0 1 0 none)
  let .ok (.image width 8 pixels true) := rendered
    | return ← check s!"{fixture} render ({describe rendered})" false
  let mut row := ByteArray.empty
  for colour in bands do
    for _ in [0:8] do row := row ++ colour
  let mut expected := ByteArray.empty
  for _ in [0:8] do expected := expected ++ row
  check s!"{fixture} expected eight-pixel colour bands" (width == bands.size * 8 && pixels == expected)

private def encryptedFixture (name : String) : IO ByteArray :=
  IO.FS.readBinFile s!"SRC/TEST/adversarial/encrypted/{name}.pdf"

private def strictEncrypted : Except ClientError Response → Bool
  | .ok (.docInfo 1 false true) => true
  | _ => false

private def authenticatedOpens (c : Client) (plain : ByteArray) : IO Nat := do
  let mut f := 0
  let bytes ← encryptedFixture "userpw-aesv2"
  let empty ← encryptedFixture "aesv2"
  let password := "secret".toUTF8
  -- Both files have identical visible content. Compare in the same worker
  -- so font substitution is identical on every platform.
  f := f + (← check "ordinary empty-password AESV2 open"
    (strictEncrypted (← c.request (.openDoc empty false))))
  let control ← c.request (.render 0 1 0 none)
  let openUser := Request.openDocUser bytes password
  f := f + (← check "strict user AESV2 open" (strictEncrypted (← c.request openUser)))
  f := f + (← check "authenticated info" (strictEncrypted (← c.request .info)))
  match ← c.request (.text 0 false) with
  | .ok (.text text glyphs) =>
    f := f + (← check "authenticated page text"
      (text.contains "Hello, encrypted world" && !glyphs.isEmpty))
  | _ => f := f + (← check "authenticated text request" false)
  match control, ← c.request (.render 0 1 0 none) with
  | .ok (.image 612 792 expected true), .ok (.image 612 792 pixels true) =>
    f := f + (← check "authenticated render equals empty-password control"
      (pixels.size == 4 * 612 * 792 && pixels == expected))
  | _, _ => f := f + (← check "authenticated render and control dimensions" false)
  -- An ordinary open never reuses the password of a previous request.
  for repair in [false, true] do
    f := f + (← check s!"ordinary encrypted open refused (repair={repair})"
      (isErr .openFailed (← c.request (.openDoc bytes repair))))
    f := f + (← check "failed ordinary open clears authenticated page"
      (isErr .noDocument (← c.request .info)))
  let short ← encryptedFixture "userpw-aesv2-1"
  let long ← encryptedFixture "userpw-aesv2-32"
  let maxPw := "0123456789abcdef0123456789abcdef".toUTF8
  f := f + (← check "one-byte user password"
    (strictEncrypted (← c.request (.openDocUser short "a".toUTF8))))
  f := f + (← check "32-byte user password"
    (strictEncrypted (← c.request (.openDocUser long maxPw))))
  let rc4 ← encryptedFixture "userpw-rc4-128"
  let aes3 ← encryptedFixture "userpw-aesv3"
  let refusals : List (String × ByteArray × ByteArray) := [
    ("wrong user", bytes, "wrong".toUTF8), ("owner only", bytes, "owner".toUTF8),
    ("missing", empty, ByteArray.empty), ("nonprintable", bytes, password.push 10),
    ("33 bytes with valid prefix", long, maxPw.push 65),
    ("unsupported RC4", rc4, password), ("unsupported AESV3", aes3, password),
    ("unencrypted", plain, password), ("repair required", needsRepair, password)]
  for (label, pdf, pw) in refusals do
    -- Start each rejection with a live document. Never log the password
    -- or a worker message that might have echoed it.
    f := f + (← check s!"{label} setup" (strictEncrypted (← c.request openUser)))
    let result ← c.request (.openDocUser pdf pw)
    f := f + (← check s!"{label} generic refusal" (match result with
      | .ok (.error .openFailed "authenticated open failed") => true
      | _ => false))
    f := f + (← check s!"{label} clears document" (isErr .noDocument (← c.request .info)))
    f := f + (← check s!"{label} blocks stale page"
      (isErr .noDocument (← c.request (.render 0 1 0 none))))
  -- The extra newline is valid PDF whitespace. Its sole effect in the
  -- capped worker below should be to exceed the document byte limit.
  f := f + (← check "authenticated open after refusals"
    (strictEncrypted (← c.request (.openDocUser (bytes.push 10) password))))
  return f

private def authenticatedCap (exe : System.FilePath) : IO Nat := do
  let bytes ← encryptedFixture "userpw-aesv2"
  let password := "secret".toUTF8
  let c ← spawn exe { maxInputBytes := bytes.size } #[] { noSubst := true }
  try
    let mut f := 0
    f := f + (← check "authenticated PDF exactly at input cap"
      (strictEncrypted (← c.request (.openDocUser bytes password))))
    let tooLarge := bytes ++ ByteArray.mk (Array.replicate 65 0)
    f := f + (← check "client rejects authenticated frame above cap"
      (match ← c.request (.openDocUser tooLarge password) with
        | .error .notEncodable => true
        | _ => false))
    f := f + (← check "unsent frame preserves document" (strictEncrypted (← c.request .info)))
    f := f + (← check "worker rejects PDF one byte above input cap within frame cap"
      (isErr .openFailed (← c.request (.openDocUser (bytes.push 10) password))))
    f := f + (← check "input refusal clears document" (isErr .noDocument (← c.request .info)))
    return f
  finally
    c.close

/-- End-to-end checks against the in-process API. -/
def endToEnd (exe : System.FilePath) : IO Nat := do
  let mut f := 0
  let bytes ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  let limits := Limits.default
  let c ← spawn exe
  -- Before any open.
  f := f + (← check "info before open is noDocument" (isErr .noDocument (← c.request .info)))
  -- Open from bytes.
  let some d := (Api.openBytes bytes).toOption | check "latin.pdf opens in process" false
  let r ← c.request (.openDoc bytes true)
  f := f + (← check s!"openDoc → docInfo {d.pageCount} ({describe r})" (isDoc d.pageCount r))
  f := f + (← check "info → docInfo" (isDoc d.pageCount (← c.request .info)))
  -- Page info.
  match ← c.request (.pageInfo 0), Api.pageInfo d 0 with
  | .ok (.pageInfo lbl w h rot _), .ok pi =>
    f := f + (← check "pageInfo matches Api.pageInfo"
      (lbl == pi.label && w == pi.size.1 && h == pi.size.2 && rot == rotationToNat pi.rotation))
  | r, _ => f := f + (← check s!"pageInfo ({describe r})" false)
  -- Render page 1, byte for byte against the in-process render.
  let subst ← workerFonts limits
  let some page := d.doc.pages[0]? | check "page 0 exists" false
  let local_ := (Raster.Glyph.renderDocPage limits d.doc page (3 / 2) .r0
    (Filter.Budget.init limits) (subst := subst)).1
  match ← c.request (.render 0 (3 / 2) 0 none), local_ with
  | .ok (.image w h data true), .ok img =>
    f := f + (← check s!"render size {w}x{h} vs {img.w}x{img.h}" (w == img.w && h == img.h))
    f := f + (← check "render bytes equal the in-process render" (data == img.data))
    -- Without substitute fonts (e.g. CI without fonts-urw-base35 in the worker's font
    -- directories) the page's non-embedded text paints nothing on both paths.
    if subst.faces.isEmpty then
      IO.println "  worker: no substitute fonts found; ink check skipped (renders still byte-equal)"
    else
      f := f + (← check "render has ink" (data.toList.any (· < 128)))
  | r, _ => f := f + (← check s!"render ({describe r})" false)
  -- Rotated render too.
  let localR := (Raster.Glyph.renderDocPage limits d.doc page 1 .r90
    (Filter.Budget.init limits) (subst := subst)).1
  match ← c.request (.render 0 1 1 none), localR with
  | .ok (.image w h data true), .ok img =>
    f := f + (← check "rotated render equals the in-process render"
      (w == img.w && h == img.h && data == img.data))
  | r, _ => f := f + (← check s!"rotated render ({describe r})" false)
  -- Text of page 1 against Core.Text.extractDocPage.
  let localT := (Text.extractDocPage limits d.doc page (Filter.Budget.init limits)).1
  match ← c.request (.text 0 false), localT with
  | .ok (.text s gs), .ok pt =>
    f := f + (← check s!"text equals extractDocPage ({s.length} chars)" (s == pt.text && !s.isEmpty))
    f := f + (← check "glyph count equals extractDocPage" (gs.length == pt.glyphs.length))
    let firstOk := match gs.head?, (Api.pageText d 0 { withAnnots := false }).toOption with
      | some g, some t => t.glyphs[0]?.map (fun a => a.origin == g.origin && a.box == g.box &&
          a.text == g.text) == some true
      | _, _ => false
    f := f + (← check "first glyph equals Api.pageText's" firstOk)
  | r, _ => f := f + (← check s!"text ({describe r})" false)
  match ← c.request (.text 0 true), Api.pageText d 0 with
  | .ok (.text s _), .ok t => f := f + (← check "text with annotations equals Api.pageText" (s == t.text))
  | r, _ => f := f + (← check s!"text with annotations ({describe r})" false)
  -- Bad page, bad rotation, bad zoom.
  f := f + (← check "page out of range is pageFailed" (isErr .pageFailed (← c.request (.render 99 1 0 none))))
  f := f + (← check "rotation 4 is pageFailed" (isErr .pageFailed (← c.request (.render 0 1 4 none))))
  f := f + (← check "zoom 0 is pageFailed" (isErr .pageFailed (← c.request (.render 0 0 0 none))))
  f := f + (← check "zoom -1 is pageFailed" (isErr .pageFailed (← c.request (.render 0 (-1) 0 none))))
  -- Outline and links of another document, in the same worker.
  let ob ← IO.FS.readBinFile "SRC/TEST/golden/pages/outline.pdf"
  let some od := (Api.openBytes ob).toOption | check "outline.pdf opens in process" false
  f := f + (← check "second openDoc replaces the document" (isDoc od.pageCount (← c.request (.openDoc ob true))))
  match ← c.request .outline with
  | .ok (.outline items) =>
    let expect := Api.outline od
    f := f + (← check s!"outline has {expect.length} items" (items.length == expect.length && !items.isEmpty))
    f := f + (← check "outline titles and depths equal Api.outline"
      (items.map (fun i => (i.title, i.depth)) == expect.map (fun i => (i.title, i.depth))))
    f := f + (← check "outline targets equal Api.outline"
      (items.map (·.target) == expect.map (fun i => Serve.target i.target)))
  | r => f := f + (← check s!"outline ({describe r})" false)
  match ← c.request (.links 0), Api.pageLinks od 0 with
  | .ok (.links ls), .ok expect =>
    f := f + (← check "links equal Api.pageLinks"
      (ls == expect.map fun l => { rect := l.rect, target := Serve.target l.target }))
  | r, _ => f := f + (← check s!"links ({describe r})" false)
  let black := ByteArray.mk #[0, 0, 0, 255]
  let white := ByteArray.mk #[255, 255, 255, 255]
  let red := ByteArray.mk #[255, 0, 0, 255]
  for fixture in ["plain-polarity", "polarity", "inline-polarity"] do
    f := f + (← checkImageBands c fixture #[black, white, red, white, white, red])
  f := f + (← checkImageBands c "named-tints" #[white, red, white, red])
  f := f + (← authenticatedOpens c bytes)
  -- Strict mode.
  f := f + (← check "strict open of a damaged file is openFailed"
    (isErr .openFailed (← c.request (.openDoc needsRepair false))))
  f := f + (← check "after a failed open there is no document" (isErr .noDocument (← c.request .info)))
  match ← c.request (.openDoc needsRepair true) with
  | .ok (.docInfo 0 true _) => pure ()
  | r => f := f + (← check s!"lenient open of a damaged file is repaired ({describe r})" false)
  -- Quit.
  match ← c.request .quit (some 5000) with
  | .ok .bye => pure ()
  | r => f := f + (← check s!"quit → bye ({describe r})" false)
  let code ← c.waitExit
  f := f + (← check s!"worker exits 0 after quit (got {code})" (code == some 0))
  return f

/-- Malformed and oversized frames. -/
def malformed (exe : System.FilePath) : IO Nat := do
  let mut f := 0
  let c ← spawn exe
  let payloads : List (String × ByteArray) :=
    [("tag 0", ⟨#[0]⟩), ("unknown tag", ⟨#[200]⟩), ("a region request without fields", ⟨#[12]⟩),
     ("truncated user field", ⟨#[11, 1, 37, 2, 65]⟩), ("truncated field", ⟨#[3]⟩),
     ("trailing byte", ⟨#[2, 0]⟩), ("zero denominator", ⟨#[4, 0, 2, 0]⟩),
     ("empty payload", .empty), ("over-long number", ⟨#[3] ++ (List.replicate 30 (0x80 : UInt8)).toArray⟩)]
  for (what, p) in payloads do
    discard <| c.sendRaw (Protocol.header p.size ++ p)
    let r ← c.awaitResponse (some 5000)
    f := f + (← check s!"{what} → malformed ({describe r})" (isErr .malformed r))
  -- Still serving.
  f := f + (← check "still serving after malformed frames" (isErr .noDocument (← c.request .info (some 5000))))
  -- A request above the cap is refused by the client, nothing sent.
  let tiny : Limits := { maxInputBytes := 10 }
  let c' : Client := { c with limits := tiny }
  match ← c'.request (.openDoc (ByteArray.mk (Array.replicate 100 0)) true) with
  | .error .notEncodable => pure ()
  | r => f := f + (← check s!"client refuses a request above requestCap ({describe r})" false)
  f := f + (← check "still serving after a refused request" (isErr .noDocument (← c.request .info (some 5000))))
  -- An oversized header: tooLong, then the worker exits (status 2).
  discard <| c.sendRaw (Protocol.header (2 ^ 32 - 1))
  let r ← c.awaitResponse (some 5000)
  f := f + (← check s!"oversized header → tooLong ({describe r})" (isErr .tooLong r))
  let code ← c.waitExit
  f := f + (← check s!"worker exits 2 after an oversized header (got {code})" (code == some 2))
  -- The protocol's own cap check, without a process.
  f := f + (← check "requestCap fits a 4-byte header" (Protocol.requestCap {} < 2 ^ 32))
  return f

/-- Kill mid-render, then a fresh worker works. -/
def killAndRestart (exe : System.FilePath) : IO Nat := do
  let mut f := 0
  let bytes ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  let c ← spawn exe
  f := f + (← check "open before kill" (isDoc 1 (← c.request (.openDoc bytes true) (some 10000))))
  let t0 ← nowMs
  let r ← c.request (.render 0 8 0 none) (some 20)
  let t1 ← nowMs
  f := f + (← check s!"render at zoom 8 times out after 20 ms ({describe r})"
    (match r with | .error .timeout => true | _ => false))
  f := f + (← check s!"timeout returns promptly ({t1 - t0} ms)" (t1 - t0 < 2000))
  let st ← c.exited?
  f := f + (← check s!"killed worker is gone ({st})" st.isSome)
  -- The next file, in a fresh worker.
  let ob ← IO.FS.readBinFile "SRC/TEST/golden/pages/outline.pdf"
  let c2 ← spawn exe
  match ← c2.request (.openDoc ob true) (some 10000) with
  | .ok (.docInfo n _ _) =>
    f := f + (← check "a fresh worker opens the next file" (n > 0))
    match ← c2.request (.render 0 1 0 none) (some 10000) with
    | .ok (.image w h d true) => f := f + (← check "a fresh worker renders" (d.size == 4 * w * h && w > 0))
    | r => f := f + (← check s!"fresh render ({describe r})" false)
  | r => f := f + (← check s!"fresh open ({describe r})" false)
  c2.close
  return f

/-- Rendering overhead of the worker against in-process rendering (printed). -/
def overhead (exe : System.FilePath) : IO Nat := do
  let bytes ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  let limits := Limits.default
  let some d := (Api.openBytes bytes).toOption | check "overhead: open" false
  let some page := d.doc.pages[0]? | check "overhead: page" false
  let subst ← workerFonts limits
  let n := 5
  let t0 ← IO.monoNanosNow
  let mut sz := 0
  for _ in [0:n] do
    match (Raster.Glyph.renderDocPage limits d.doc page 1 .r0 (Filter.Budget.init limits)
        (subst := subst)).1 with
    | .ok img => sz := sz + img.data.size
    | .error _ => pure ()
  let t1 ← IO.monoNanosNow
  let s0 ← IO.monoNanosNow
  let c ← spawn exe
  discard <| c.request (.openDoc bytes true)
  let s1 ← IO.monoNanosNow
  let mut wsz := 0
  for _ in [0:n] do
    match ← c.request (.render 0 1 0 none) with
    | .ok (.image _ _ data _) => wsz := wsz + data.size
    | _ => pure ()
  let t2 ← IO.monoNanosNow
  c.close
  let ms (a b : Nat) : String := s!"{(b - a) / 100000 / 10}.{(b - a) / 100000 % 10}"
  IO.println s!"  worker overhead: {n} renders of page 1 at zoom 1 ({sz / n} bytes each): \
    in-process {ms t0 t1} ms, worker {ms s1 t2} ms; spawn + open {ms s0 s1} ms"
  check "overhead: same image sizes" (sz == wsz)

/-! ## Task 12.2d: the viewer's text index, links, layered renders, startup flags -/

/-- The viewer's in-process text index of a page (`App.Viewer.pageIndex` without a worker):
`Select.PageIndex.ofText` of `Annot.extractDocPageAnnots` under `oc`. -/
def localIndex (limits : Limits) (d : Api.Document) (page : Doc.Page)
    (oc : Option Doc.OptionalContent.State) : Except String Shell.App.Select.PageIndex :=
  match (Annot.extractDocPageAnnots limits d.doc page (Filter.Budget.init limits) (oc := oc)).1 with
  | .ok pt => .ok (Shell.App.Select.PageIndex.ofText pt)
  | .error e => .error (Shell.renderError e)

/-- Whether the worker's `pageIndex` answer is the in-process index, field for field, and the
index rebuilt from it (as the viewer does) has the same text and normalised search text. -/
def sameIndex (ix : Shell.App.Select.PageIndex) (cs : List Protocol.Cell) (ds : List Nat)
    (hs : List Bool) : Bool :=
  let cells := (cs.map fun c =>
    ({ text := c.text, sep := c.sep, box := c.box, line := c.line } : Shell.App.Select.Cell)).toArray
  ix.cells.toList.map (fun c => (c.text, c.sep, c.box, c.line)) ==
      cs.map (fun c => (c.text, c.sep, c.box, c.line)) &&
    ix.lineDirs.toList == ds && ix.hidden.toList == hs &&
    (Shell.App.Select.fullText cells).toUTF8 == (Shell.App.Select.fullText ix.cells).toUTF8 &&
    Shell.App.Select.normChars cells == ix.hay

/-- The text index and the links of every page (at most 6) of `bytes` through the worker `c`
against the in-process ones, under `oc`. Returns failures and the number of non-empty
indexes. -/
def compareDoc (c : Client) (name : String) (bytes : ByteArray)
    (oc : Option Doc.OptionalContent.State := none) : IO (Nat × Nat) := do
  let limits := Limits.default
  let some d := (Api.openBytes bytes).toOption
    | return (← check s!"{name} opens in process" false, 0)
  let mut f := 0
  let mut nonEmpty := 0
  f := f + (← check s!"{name}: openDoc" (isDoc d.pageCount (← c.request (.openDoc bytes true))))
  for i in [0:min d.pageCount 6] do
    let some page := d.doc.pages[i]? | continue
    match ← c.request (.pageIndex i oc), localIndex limits d page oc with
    | .ok (.pageIndex cs ds hs), .ok ix =>
      if !cs.isEmpty then nonEmpty := nonEmpty + 1
      f := f + (← check s!"{name} p{i + 1}: text index equals the in-process index \
        ({cs.length} cells)" (sameIndex ix cs ds hs))
    | .ok (.error _ m), .error m' =>
      f := f + (← check s!"{name} p{i + 1}: same text error ({m} / {m'})" (m == m'))
    | r, _ => f := f + (← check s!"{name} p{i + 1}: pageIndex ({describe r})" false)
    let expect := (Shell.App.Links.pageLinks d.doc limits i).toList.map fun l =>
      ({ box := l.box, action := Serve.action l.action } : Protocol.ViewLink)
    match ← c.request (.viewLinks i) with
    | .ok (.viewLinks ls) =>
      f := f + (← check s!"{name} p{i + 1}: links equal Links.pageLinks ({ls.length})" (ls == expect))
    | r => f := f + (← check s!"{name} p{i + 1}: viewLinks ({describe r})" false)
  return (f, nonEmpty)

/-- Text index and links on golden files, a layered page (render and text under three layers
states), and the timings of a text request. -/
def textLinksLayers (exe : System.FilePath) : IO Nat := do
  let mut f := 0
  let limits := Limits.default
  let c ← spawn exe
  let files := ["SRC/TEST/golden/text/latin.pdf", "SRC/TEST/golden/text/offpage.pdf",
    "SRC/TEST/golden/text/lineseps.pdf", "SRC/TEST/golden/text/actualtext.pdf",
    "SRC/TEST/golden/text/unicode.pdf", "SRC/TEST/golden/pages/outline.pdf",
    "SRC/TEST/golden/pages/tree.pdf", "SRC/TEST/golden/svg/shapes.pdf"]
  let mut nonEmpty := 0
  let mut links := 0
  for file in files do
    let bytes ← IO.FS.readBinFile file
    let (g, n) ← compareDoc c file bytes
    f := f + g
    nonEmpty := nonEmpty + n
    if let some d := (Api.openBytes bytes).toOption then
      links := links + (List.range (min d.pageCount 6)).foldl
        (fun a i => a + (Shell.App.Links.pageLinks d.doc limits i).size) 0
  f := f + (← check s!"some golden pages have text ({nonEmpty})" (nonEmpty ≥ 5))
  f := f + (← check s!"some golden pages have links ({links})" (links ≥ 1))
  -- The layers fixture of the optional-content suite, under the document's default (group 6
  -- OFF), every group ON and group 5 OFF.
  let ocBytes := OptionalContent.fixture
    "<< /OCGs [5 0 R 6 0 R] /D << /Name (Default) /OFF [6 0 R] >> >>"
  let allOn : Doc.OptionalContent.State := { known := [(5, 0), (6, 0)], off := [] }
  let fiveOff : Doc.OptionalContent.State := { known := [(5, 0), (6, 0)], off := [(5, 0)] }
  let states : List (Option Doc.OptionalContent.State) := [none, some allOn, some fiveOff]
  for oc in states do
    let (g, _) ← compareDoc c s!"layers {reprStr oc}" ocBytes oc
    f := f + g
  let some od := (Api.openBytes ocBytes).toOption
    | return f + (← check "layers fixture opens" false)
  let some page := od.doc.pages[0]? | return f + (← check "layers page" false)
  discard <| c.request (.openDoc ocBytes true)
  let subst ← workerFonts limits
  let mut imgs : List ByteArray := []
  for oc in states do
    let here := (Raster.Glyph.renderDocPage limits od.doc page 1 .r0 (Filter.Budget.init limits)
      (subst := subst) (oc := oc)).1
    match ← c.request (.render 0 1 0 oc), here with
    | .ok (.image w h data true), .ok img =>
      f := f + (← check s!"layered render {reprStr oc} equals the in-process render"
        (w == img.w && h == img.h && data == img.data))
      imgs := imgs ++ [data]
    | r, _ => f := f + (← check s!"layered render {reprStr oc} ({describe r})" false)
  f := f + (← check "the layers states render differently"
    (match imgs with | [a, b, c'] => a != b && b != c' | _ => false))
  -- Hidden text follows the layers state.
  let has (cs : List Protocol.Cell) : Bool :=
    ((String.join (cs.map (·.text))).splitOn "HIDDENTEXT").length > 1
  match ← c.request (.pageIndex 0 none), ← c.request (.pageIndex 0 (some allOn)) with
  | .ok (.pageIndex a _ _), .ok (.pageIndex b _ _) =>
    f := f + (← check "text hidden by the default layers state is not in the index, \
      and is with every group ON" (!has a && has b))
  | _, _ => f := f + (← check "layers text requests" false)
  -- A page out of range.
  f := f + (← check "pageIndex of a page out of range is pageFailed"
    (isErr .pageFailed (← c.request (.pageIndex 99 none))))
  f := f + (← check "viewLinks of a page out of range is pageFailed"
    (isErr .pageFailed (← c.request (.viewLinks 99))))
  -- Timing: the text index of latin.pdf page 1, in process and through the worker.
  let bytes ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  let some d := (Api.openBytes bytes).toOption | return f
  let some p0 := d.doc.pages[0]? | return f
  discard <| c.request (.openDoc bytes true)
  let n := 5
  let t0 ← IO.monoNanosNow
  let mut k := 0
  for _ in [0:n] do
    match localIndex limits d p0 none with
    | .ok ix => k := k + ix.cells.size
    | .error _ => pure ()
  let t1 ← IO.monoNanosNow
  for _ in [0:n] do
    match ← c.request (.pageIndex 0 none) with
    | .ok (.pageIndex cs _ _) => k := k + cs.length
    | _ => pure ()
  let t2 ← IO.monoNanosNow
  let ms (a b : Nat) : String := s!"{(b - a) / 100000 / 10}.{(b - a) / 100000 % 10}"
  IO.println s!"  worker text index: {n} × latin.pdf page 1 ({k / (2 * n)} cells): \
    in-process {ms t0 t1} ms, worker {ms t1 t2} ms"
  c.close
  return f

/-- Startup flags: `--no-subst` renders as in process without substitute fonts; a font search
naming missing directories renders as the default; `--limits` reaches the worker; an unknown
flag ends the worker (status 5) before it reads anything. -/
def startupFlags (exe : System.FilePath) : IO Nat := do
  let mut f := 0
  let limits := Limits.default
  let bytes ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  let some d := (Api.openBytes bytes).toOption | return (← check "latin opens" false)
  let some page := d.doc.pages[0]? | return (← check "latin page" false)
  let renderWith (subst : Raster.Subst.SubstFonts) :=
    (Raster.Glyph.renderDocPage limits d.doc page 1 .r0 (Filter.Budget.init limits)
      (subst := subst)).1
  let subst ← workerFonts limits
  let noFaces ← workerFaces { noSubst := true }
  f := f + (← check "workerFaces with noSubst is empty" noFaces.isEmpty)
  let cases : List (String × Protocol.StartConfig × Raster.Subst.SubstFonts) :=
    [("--no-subst", { noSubst := true }, {}),
     ("--home/--font-dir of missing directories",
       { home := some "/nonexistent-leanpdf-home", fontDirs := ["/nonexistent-leanpdf-fonts"] },
       subst)]
  for (what, start, sf) in cases do
    let c ← spawn exe limits #[] start
    discard <| c.request (.openDoc bytes true) (some 10000)
    match ← c.request (.render 0 1 0 none) (some 20000), renderWith sf with
    | .ok (.image w h data true), .ok img =>
      f := f + (← check s!"worker started with {what} renders as in process"
        (w == img.w && h == img.h && data == img.data))
      if what == "--no-subst" && !subst.faces.isEmpty then
        match renderWith subst with
        | .ok img2 => f := f + (← check "--no-subst changes the render (substitutes found here)"
            (img2.data != data))
        | .error _ => pure ()
    | r, _ => f := f + (← check s!"render with {what} ({describe r})" false)
    c.close
  -- A changed limit reaches the worker: a page side cap of 10 pixels bounds a zoom-1 render
  -- of the 612 × 792 page.
  let c ← spawn exe { maxPageSide := 10 }
  discard <| c.request (.openDoc bytes true) (some 10000)
  let r ← c.request (.render 0 1 0 none) (some 20000)
  f := f + (← check s!"--limits reaches the worker ({describe r})"
    (match r with | .ok (.image w h _ _) => w ≤ 10 && h ≤ 10 | .ok (.error ..) => true | _ => false))
  c.close
  -- An unknown flag.
  let child ← IO.Process.spawn
    { toStdioConfig := workerStdio, cmd := exe.toString, args := #["--bogus"], cwd := some "/",
      env := #[], inheritEnv := false }
  let cb : Client := { child, limits, status := ← IO.mkRef none, stderrTail := ← IO.mkRef none }
  let code ← cb.waitExit
  f := f + (← check s!"an unknown flag ends the worker with status 5 (got {code})" (code == some 5))
  return f

/-- Read a stream to its end, discarding the bytes (a render's pixels are not UTF-8). -/
def drain (s : IO.FS.Handle) : IO Unit := do
  repeat
    if (← s.read 65536).isEmpty then break

/-- Task 12.c1 diagnostics for a failed fence check: run the worker again with `start`, send
`reqs` and close its stdin, with **stderr piped** (the client discards it), wait up to
`timeoutMs` (then kill), and print its exit status and every stderr line: its confinement and
fences, or the one line of the step that failed (startup, watchdog, `SIGXCPU`, `SIGABRT`). -/
def diagnose (exe : System.FilePath) (start : Protocol.StartConfig) (reqs : List Request)
    (timeoutMs : Nat := 30000) : IO Unit := do
  let child ← IO.Process.spawn
    { stdin := .piped, stdout := .piped, stderr := .piped, cmd := exe.toString,
      args := start.toArgs, cwd := some "/", env := #[], inheritEnv := false }
  let err ← IO.asTask child.stderr.readToEnd .dedicated
  let out ← IO.asTask (drain child.stdout) .dedicated
  let (stdin, child) ← child.takeStdin
  for r in reqs do
    if let some f := Protocol.frameRequest {} r then
      try stdin.write f; stdin.flush catch _ => pure ()
  let deadline := (← nowMs) + timeoutMs
  let mut code := none
  repeat
    if let some s ← (try child.tryWait catch _ => pure none) then
      code := some s
      break
    if (← nowMs) ≥ deadline then
      try child.kill catch _ => pure ()
      code := ← (try some <$> child.wait catch _ => pure none)
      break
    IO.sleep 5
  discard <| IO.wait out
  let err := match ← IO.wait err with | .ok s => s | .error e => s!"(stderr: {e})"
  IO.println s!"    diagnose {start.toArgs.toList.drop 1}: exit {code}"
  for l in err.splitOn "\n" do
    if !l.isEmpty then IO.println s!"    worker stderr: {l}"

/-- Task 12.3: the worker's memory and CPU fences (see the module doc). -/
def fences (exe : System.FilePath) : IO Nat := do
  let mut f := 0
  let bytes ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  -- Memory: page 1 (612 × 792) at zoom 8 is 4896 × 6336 pixels, 124 MB of RGBA.
  let small : Protocol.StartConfig := { noSubst := true, memLimitMiB := 64 }
  let c ← spawn exe (start := small)
  let r0 ← c.request (.openDoc bytes true) (some 10000)
  f := f + (← check s!"a 64 MiB worker opens latin.pdf ({describe r0})" (isDoc 1 r0))
  let r ← c.request (.render 0 8 0 none) (some 20000)
  let code ← c.waitExit 5000
  IO.println s!"  worker fences: 64 MiB worker asked for a 124 MB render: {describe r}, exit {code}"
  -- Task 12.c1: always shown (fast: the worker ends at once) — its stderr names the fences
  -- installed and the mechanism that ended it.
  diagnose exe small [.openDoc bytes true, .render 0 8 0 none]
  f := f + (← check s!"the memory ceiling ends the worker instead of answering ({describe r})"
    (match r with | .error (.exited _) => true | _ => false))
  f := f + (← check s!"the ended worker exited with a failure status ({code})"
    (match code with | some k => k != 0 | none => false))
  -- Task 20.4: on Windows the watchdog's status is the only way the fence ends the worker
  -- (the job's commit limit is its backstop and must not be reached first).
  if System.Platform.isWindows then
    f := f + (← check s!"Windows: the memory watchdog ended the worker with status 6 ({code})"
      (code == some 6))
  let big : Protocol.StartConfig := { noSubst := true, memLimitMiB := 2048 }
  let c ← spawn exe (start := big)
  discard <| c.request (.openDoc bytes true) (some 10000)
  let r ← c.request (.render 0 8 0 none) (some 60000)
  let k ← check s!"a 2048 MiB worker renders the same page ({describe r})"
    (match r with | .ok (.image w h _ _) => w == 4896 && h == 6336 | _ => false)
  c.close
  if k > 0 then diagnose exe big [.openDoc bytes true, .render 0 8 0 none, .quit] 60000
  f := f + k
  -- CPU: one request spinning 4 s under a 1 s fence.
  let spin4 : Protocol.StartConfig := { noSubst := true, cpuLimitS := 1, spinMs := 4000 }
  let c ← spawn exe (start := spin4)
  discard <| c.request (.openDoc bytes true) (some 10000)
  let t0 ← nowMs
  let r ← c.request (.render 0 1 0 none) (some 20000)
  let t1 ← nowMs
  let code ← c.waitExit 5000
  IO.println s!"  worker fences: 1 s CPU fence, 4 s spin: {describe r} after {t1 - t0} ms, exit {code}"
  let k ← check s!"the CPU fence ends a 4 s request ({describe r}, {t1 - t0} ms)"
    (match r with | .error (.exited _) => t1 - t0 < 3900 | _ => false)
  let k := k + (← check s!"ended by SIGXCPU or with a failure status ({code})"
    (match code with | some k => k != 0 | none => false))
  -- Task 20.4: on Windows the CPU watchdog ends the worker with status 7 (Decisions 20.1 (a)).
  let k := k + (← if System.Platform.isWindows then
      check s!"Windows: the CPU watchdog ended the worker with status 7 ({code})" (code == some 7)
    else pure 0)
  if k > 0 || System.Platform.isWindows then
    diagnose exe spin4 [.openDoc bytes true, .render 0 1 0 none, .quit] 20000
  f := f + k
  -- Per request: four 0.6 s requests under the same 1 s fence are all answered.
  let spin06 : Protocol.StartConfig := { noSubst := true, cpuLimitS := 1, spinMs := 600 }
  let c ← spawn exe (start := spin06)
  discard <| c.request (.openDoc bytes true) (some 10000)
  let mut answered := 0
  for _ in [0:4] do
    match ← c.request (.render 0 1 0 none) (some 20000) with
    | .ok (.image ..) => answered := answered + 1
    | _ => pure ()
  let k ← check s!"the CPU fence is re-armed per request ({answered}/4 answered)" (answered == 4)
  c.close
  if k > 0 then
    diagnose exe spin06 ([.openDoc bytes true] ++ List.replicate 4 (.render 0 1 0 none) ++ [.quit])
  f := f + k
  return f

/-! ## Task 16.11: region requests -/

/-- The window `(x, y, w, h)` of a `W`-pixel-wide RGBA image `data` (rows from the top). -/
def crop (W : Nat) (data : ByteArray) (x y w h : Nat) : ByteArray := Id.run do
  let mut out := ByteArray.emptyWithCapacity (4 * w * h)
  for j in [0:h] do
    let a := 4 * ((y + j) * W + x)
    out := out ++ data.extract a (a + 4 * w)
  return out

/-- Whether `r` is the complete `w × h` image equal to the window `(x, y, w, h)` of the whole render
`(W, data)`. -/
def isCrop (W : Nat) (data : ByteArray) (x y w h : Nat) : Response → Bool
  | .image w' h' d true => w' == w && h' == h && d == crop W data x y w h
  | _ => false

/-- A short description of a response (pure). -/
def describeR (r : Response) : String := describe (.ok r)

/-- **Region requests answered by `Serve.answer`** (in process: the worker's own pure handler,
so the prepared-page cache and its counter `State.prepares` are visible): tiles equal the crop
of the whole render of the same request; two tiles of one key prepare once, another key
prepares again; refused windows (past the page, too large, empty) prepare nothing; `openDoc`
drops the cache; a layers state reaches the preparation. Content: text and vector pages only
(latin.pdf, unicode.pdf, the optional-content fixture), where tiles are byte-equal to the crop
also before task 16.9b's tile-exact images, shadings and tilings. -/
def regionsPure : IO Nat := do
  let mut f := 0
  let limits := Limits.default
  let subst ← workerFonts limits
  let latin ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  let st : Serve.State := { subst }
  -- No document: a region is `noDocument`.
  let (st, r) := Serve.answer st (.renderRegion 0 1 0 none 0 0 8 8) limits
  f := f + (← check s!"region before open is noDocument ({describeR r})"
    (match r with | .error .noDocument _ => true | _ => false))
  let (st, _) := Serve.answer st (.openDoc latin true) limits
  -- The whole page at zoom 2 (1224 × 1584 for Letter).
  let (st, whole) := Serve.answer st (.render 0 2 0 none) limits
  let .image W H full true := whole | return f + (← check s!"latin whole render ({describeR whole})" false)
  f := f + (← check s!"whole render is {W}x{H}" (W ≥ 1000 && H ≥ 1000))
  -- Two tiles of the view: equal to the crop, one preparation.
  let (st, t1) := Serve.answer st (.renderRegion 0 2 0 none 512 512 512 512) limits
  f := f + (← check s!"tile (512, 512) equals the crop ({describeR t1})" (isCrop W full 512 512 512 512 t1))
  let (st, t2) := Serve.answer st (.renderRegion 0 2 0 none 0 0 512 512) limits
  f := f + (← check s!"tile (0, 0) equals the crop ({describeR t2})" (isCrop W full 0 0 512 512 t2))
  let (st, t3) := Serve.answer st (.renderRegion 0 2 0 none 1024 1536 (W - 1024) (H - 1536)) limits
  f := f + (← check s!"the clipped corner tile equals the crop ({describeR t3})"
    (isCrop W full 1024 1536 (W - 1024) (H - 1536) t3))
  let ink : Response → Bool
    | .image _ _ d true => d.toList.any (· < 128)
    | _ => false
  if !subst.faces.isEmpty then
    f := f + (← check "some tile is not blank" (ink t1 || ink t2 || ink t3))
  f := f + (← check s!"three tiles of one page prepare once ({st.prepares})" (st.prepares == 1))
  f := f + (← check "the cache holds the key" (st.prepared.map (·.key) == some ⟨0, 2, 0, none⟩))
  -- Refused windows: past the page, too large, empty; no preparation, the cache kept.
  let (st, r) := Serve.answer st (.renderRegion 0 2 0 none (W - 10) 0 20 20) limits
  f := f + (← check s!"a window past the page's right edge is refused ({describeR r})"
    (match r with | .error .pageFailed m => (m.splitOn "outside").length > 1 | _ => false))
  let (st, r) := Serve.answer st (.renderRegion 0 2 0 none 0 H 1 1) limits
  f := f + (← check s!"a window below the page is refused ({describeR r})"
    (match r with | .error .pageFailed _ => true | _ => false))
  let (st, r) := Serve.answer st (.renderRegion 0 2 0 none 0 0 1025 1024) limits
  f := f + (← check s!"a window of 1025 × 1024 pixels is refused ({describeR r})"
    (match r with | .error .pageFailed _ => true | _ => false))
  let (st, r) := Serve.answer st (.renderRegion 0 2 0 none 0 0 1024 1024) limits
  f := f + (← check s!"a window of 2²⁰ pixels is answered ({describeR r})" (isCrop W full 0 0 1024 1024 r))
  f := f + (← check s!"refused windows prepare nothing ({st.prepares})" (st.prepares == 1))
  let (st, r) := Serve.answer st (.renderRegion 7 2 0 none 0 0 8 8) limits
  f := f + (← check s!"a page out of range is pageFailed ({describeR r})"
    (match r with | .error .pageFailed _ => true | _ => false))
  let (st, r) := Serve.answer st (.renderRegion 0 0 0 none 0 0 8 8) limits
  f := f + (← check s!"zoom 0 is pageFailed ({describeR r})"
    (match r with | .error .pageFailed _ => true | _ => false))
  let (st, r) := Serve.answer st (.renderRegion 0 2 4 none 0 0 8 8) limits
  f := f + (← check s!"rotation 4 is pageFailed ({describeR r})"
    (match r with | .error .pageFailed _ => true | _ => false))
  -- Another key (rotation): prepares again, equals the crop of the rotated render.
  let (st, wholeR) := Serve.answer st (.render 0 2 1 none) limits
  let .image WR _ fullR true := wholeR | return f + (← check "rotated whole render" false)
  let (st, r) := Serve.answer st (.renderRegion 0 2 1 none 600 300 512 400) limits
  f := f + (← check s!"a rotated tile equals the crop ({describeR r})" (isCrop WR fullR 600 300 512 400 r))
  f := f + (← check s!"another key prepares again ({st.prepares})" (st.prepares == 2))
  -- `openDoc` of another document drops the cache: the same key now renders svg/shapes.pdf
  -- (vector paths only: it paints the same with or without substitute fonts, so it differs
  -- from latin.pdf even on CI, where latin.pdf's non-embedded text paints nothing).
  let ob ← IO.FS.readBinFile "SRC/TEST/golden/svg/shapes.pdf"
  let (st, _) := Serve.answer st (.openDoc ob true) limits
  f := f + (← check "openDoc drops the prepared page" st.prepared.isNone)
  let (st, wholeO) := Serve.answer st (.render 0 2 1 none) limits
  let .image WO _ fullO true := wholeO | return f + (← check "shapes.pdf whole render" false)
  let (st, r) := Serve.answer st (.renderRegion 0 2 1 none 0 0 1024 1024) limits
  f := f + (← check s!"after openDoc the tile is the new document's crop ({describeR r})"
    (isCrop WO fullO 0 0 1024 1024 r))
  f := f + (← check "… and not the previous document's" (!isCrop WR fullR 0 0 1024 1024 r))
  f := f + (← check "… and it has ink (so it cannot match a blank page)"
    (match r with | .image _ _ d true => d.toList.any (· < 128) | _ => false))
  f := f + (← check s!"after openDoc the page is prepared again ({st.prepares})" (st.prepares == 3))
  -- A layers state reaches the preparation: each state's tile is its own render's crop.
  let ocBytes := OptionalContent.fixture
    "<< /OCGs [5 0 R 6 0 R] /D << /Name (Default) /OFF [6 0 R] >> >>"
  let allOn : Doc.OptionalContent.State := { known := [(5, 0), (6, 0)], off := [] }
  let (st, _) := Serve.answer st (.openDoc ocBytes true) limits
  let mut st := st
  let mut tiles : List ByteArray := []
  for oc in [none, some allOn] do
    let (st1, wholeL) := Serve.answer st (.render 0 1 0 oc) limits
    let .image WL HL fullL true := wholeL | return f + (← check "layered whole render" false)
    let (st2, r) := Serve.answer st1 (.renderRegion 0 1 0 oc 0 0 WL HL) limits
    st := st2
    f := f + (← check s!"the layered window {reprStr oc} equals its render ({describeR r})"
      (isCrop WL fullL 0 0 WL HL r))
    if let .image _ _ d true := r then tiles := tiles ++ [d]
  f := f + (← check "the layers states give different windows"
    (match tiles with | [a, b] => a != b | _ => false))
  -- The cache invariant holds along the way (a sanity check of the theorem's premise).
  f := f + (← check "the cache entry is the open document's key" (st.prepared.map (·.key.oc) == some (some allOn)))
  return f

/-- **Region requests through the worker process**: the same tiles as `regionsPure` equal the
crop of the worker's own whole render; refused windows get `error .pageFailed` and the worker
keeps serving; after `openDoc` of another document a region is that document's; the clients
refuse an empty or too-large window without sending (`Request.region?`); a region answer fits
the response cap. -/
def regionsWorker (exe : System.FilePath) : IO Nat := do
  let mut f := 0
  let c ← spawn exe
  let latin ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  discard <| c.request (.openDoc latin true)
  let whole ← c.request (.render 0 2 0 none)
  let .ok (.image W H full true) := whole
    | c.close; return f + (← check s!"worker whole render ({describe whole})" false)
  for (x, y, w, h) in [(512, 512, 512, 512), (0, 0, 512, 512), (1024, 1536, W - 1024, H - 1536),
      (0, 0, 1024, 1024)] do
    let r ← c.request (.renderRegion 0 2 0 none x y w h)
    f := f + (← check s!"worker tile ({x}, {y}, {w}, {h}) equals the crop ({describe r})"
      (match r with | .ok r => isCrop W full x y w h r | .error _ => false))
  f := f + (← check "worker: a window past the page is pageFailed"
    (isErr .pageFailed (← c.request (.renderRegion 0 2 0 none W 0 1 1))))
  f := f + (← check "worker: a window too large is pageFailed"
    (isErr .pageFailed (← c.request (.renderRegion 0 2 0 none 0 0 2048 2048))))
  -- Still serving after the refusals.
  let r ← c.request (.renderRegion 0 2 0 none 100 100 64 64)
  f := f + (← check s!"worker serves after refusals ({describe r})"
    (match r with | .ok r => isCrop W full 100 100 64 64 r | .error _ => false))
  -- Another document: its crop, not the cached page's (svg/shapes.pdf: paths only, so it
  -- differs from latin.pdf with or without substitute fonts).
  let ob ← IO.FS.readBinFile "SRC/TEST/golden/svg/shapes.pdf"
  discard <| c.request (.openDoc ob true)
  let wholeO ← c.request (.render 0 2 0 none)
  let .ok (.image WO HO fullO true) := wholeO
    | c.close; return f + (← check s!"worker shapes.pdf render ({describe wholeO})" false)
  -- The bottom-left 1024² window: shapes.pdf draws near the bottom of its page.
  let y0 := HO - 1024
  let r ← c.request (.renderRegion 0 2 0 none 0 y0 1024 1024)
  f := f + (← check s!"worker: after openDoc a region is the new document's crop ({describe r})"
    (match r with
     | .ok r => isCrop WO fullO 0 y0 1024 1024 r && !isCrop W full 0 y0 1024 1024 r
     | .error _ => false))
  f := f + (← check "worker: that region has ink (so it cannot match a blank page)"
    (match r with | .ok (.image _ _ d true) => d.toList.any (· < 128) | _ => false))
  -- The clients refuse what the protocol bounds.
  f := f + (← check "Request.region? refuses 2048 × 2048 and an empty window"
    ((Request.region? 0 2 0 none 0 0 2048 2048).isNone && (Request.region? 0 2 0 none 0 0 0 9).isNone))
  -- Through a session (`Session.submitRegion`, the macOS FFI's client): answered as the crop,
  -- a too-large window refused without queueing, a queued region cancelled.
  let ses ← Session.start { exe }
  ses.setDoc (some (1, latin, true))
  match ← ses.submitRegion 1 0 2 0 none 512 512 512 512 0 with
  | some (_, t) =>
    match t.get with
    | .response r _ =>
      f := f + (← check s!"session region equals the crop ({describe (.ok r)})" (isCrop W full 512 512 512 512 r))
    | _ => f := f + (← check "session region answered" false)
  | none => f := f + (← check "session region queued" false)
  f := f + (← check "session: a too-large region is not queued"
    (← ses.submitRegion 1 0 2 0 none 0 0 1025 1024 0).isNone)
  -- Two regions queued behind a render; the second is cancelled while queued.
  let (_, tr) ← ses.submit 1 (.render 0 2 0 none) 0
  let some (_, ta) ← ses.submitRegion 1 0 2 0 none 0 0 64 64 1
    | f := f + (← check "session region a" false); ses.shutdown; c.close; return f
  let some (ib, tb) ← ses.submitRegion 1 0 2 0 none 64 0 64 64 1
    | f := f + (← check "session region b" false); ses.shutdown; c.close; return f
  ses.cancel ib
  let ok (r : Reply) : Bool := match r with | .response (.image ..) _ => true | _ => false
  f := f + (← check "session: the render and the first region answered" (ok tr.get && ok ta.get))
  f := f + (← check "session: the cancelled region is cancelled"
    (match tb.get with | .cancelled => true | _ => false))
  ses.shutdown
  -- A full region answer fits the response cap.
  f := f + (← check "a 2²⁰-pixel region answer frames within the response cap"
    ((Protocol.response.enc (.image 1024 1024 (ByteArray.mk (Array.replicate (4 * 1048576) 0)) false)).size ≤
      Protocol.responseCap Limits.default))
  c.close
  return f

/-! ## Tasks 13.4d and 29.6: pages and tiles drawn partly -/

/-- A one-page Letter PDF whose content paints `n` full-page red rectangles and then a blue one,
60 points a side, in the lower left corner. A full-page fill costs about one counted step a pixel:
128 of them spend a page's default render work allowance, 1024 that of a 512 × 512 window. -/
def manyFills (n : Nat) : ByteArray :=
  let content := String.join (List.replicate n "1 0 0 rg 0 0 612 792 re f\n") ++
    "0 0 1 rg 20 20 60 60 re f\n"
  let objs : List String :=
    ["<< /Type /Catalog /Pages 2 0 R >>",
     "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
     "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R >>",
     s!"<< /Length {content.utf8ByteSize} >>\nstream\n{content}endstream"]
  let (body, offs) := objs.zipIdx.foldl (fun (acc : String × List Nat) (o, i) =>
    (acc.1 ++ s!"{i + 1} 0 obj\n{o}\nendobj\n", acc.2 ++ [acc.1.utf8ByteSize])) ("%PDF-1.4\n", [])
  let xref := String.join (offs.map fun o =>
    let t := toString o
    "".pushn '0' (10 - t.length) ++ t ++ " 00000 n \n")
  (body ++ s!"xref\n0 {objs.length + 1}\n0000000000 65535 f \n{xref}" ++
    s!"trailer\n<< /Size {objs.length + 1} /Root 1 0 R >>\nstartxref\n{body.utf8ByteSize}\n%%EOF\n").toUTF8

/-- The colour of pixel `(x, y)` of a `w`-pixel-wide RGBA image. -/
def rgbAt (w : Nat) (d : ByteArray) (x y : Nat) : List UInt8 :=
  (d.extract (4 * (y * w + x)) (4 * (y * w + x) + 3)).toList

/-- Checks that `r` is the `pr.image` stopped by its allowance: the same pixels, `complete = false`,
red at `(x, y)`, where the finished drawing is blue. -/
def checkStopped (what : String) (pr : Raster.Glyph.PageRender) (x y : Nat) (r : Response) :
    IO Nat := do
  let mut f ← check s!"{what}: stopped in process" pr.exceeded
  match r with
  | .image w h data complete =>
    f := f + (← check s!"{what}: complete = false" (!complete))
    f := f + (← check s!"{what}: the pixels equal the in-process partial render"
      (w == pr.image.w && h == pr.image.h && data == pr.image.data && data.size == 4 * w * h))
    f := f + (← check s!"{what}: the first fills are painted, the last is not"
      (rgbAt w data x y == [255, 0, 0]))
  | _ => f := f + (← check s!"{what}: an image ({describeR r})" false)
  return f

/-- Whether `r` is a complete image, blue at `(x, y)`. -/
def isFinished (x y : Nat) : Response → Bool
  | .image w _ d true => rgbAt w d x y == [0, 0, 255]
  | _ => false

/-- **Stopped and complete pages and tiles answered by `Serve.answer`** (tasks 13.4d, 29.6). -/
def partialPure : IO Nat := do
  let mut f := 0
  let limits := Limits.default
  let subst ← workerFonts limits
  let fills := manyFills 1400
  let some d := (Api.openBytes fills).toOption | return (← check "many-fill page opens" false)
  let some page := d.doc.pages[0]? | return (← check "many-fill page exists" false)
  let budget := Filter.Budget.init limits
  let some pr := (Raster.Glyph.renderDocPagePartial limits d.doc page 1 .r0 budget
    (subst := subst)).1.toOption | return (← check "many-fill page renders" false)
  let some pp := (Raster.Region.prepareDocPage limits d.doc page 1 .r0 budget
    (subst := subst)).1.toOption | return (← check "many-fill page is prepared" false)
  -- The lower left tile's window; the blue square covers page pixels 20-80 × 712-772.
  let win := Raster.Region.renderWindowR pp 0 280 512 512
  let (st, _) := Serve.answer { subst } (.openDoc fills false) limits
  let (st, r) := Serve.answer st (.render 0 1 0 none) limits
  f := f + (← checkStopped "stopped page" pr 50 742 r)
  let (st, r) := Serve.answer st (.renderRegion 0 1 0 none 0 280 512 512) limits
  f := f + (← checkStopped "stopped tile" win 50 462 r)
  let (st, r') := Serve.answer st (.renderRegion 0 1 0 none 0 280 512 512) limits
  f := f + (← check "stopped tile: asked again it is the same, from the same preparation"
    (r' == r && st.prepares == 1))
  let (st, r) := Serve.answer st (.renderRegion 0 1 0 none 0 720 72 72) limits
  f := f + (← check "a small window of the stopped page is complete"
    (isFinished 50 22 r && st.prepares == 1))
  -- A refused window stays an error.
  f := f + (← check "a window past the stopped page is an error"
    (isErr .pageFailed (.ok (Serve.answer st (.renderRegion 0 1 0 none 200 280 512 512) limits).2)))
  -- A larger allowance finishes both.
  let more := { limits with renderStepFactor := 4000 }
  let (st, _) := Serve.answer { subst } (.openDoc fills false) more
  f := f + (← check "a larger allowance completes the page"
    (isFinished 50 742 (Serve.answer st (.render 0 1 0 none) more).2))
  f := f + (← check "a larger allowance completes the tile"
    (isFinished 50 462 (Serve.answer st (.renderRegion 0 1 0 none 0 280 512 512) more).2))
  -- Framing: the flag survives; a corrupted flag byte, a cut frame and a frame above the cap are
  -- refused.
  let cap := Protocol.responseCap limits
  for complete in [true, false] do
    let m : Response := .image 1 1 ⟨#[1, 2, 3, 4]⟩ complete
    f := f + (← check s!"image frame round trip (complete = {complete})"
      (match Protocol.decodeFrame Protocol.response cap (Protocol.encodeFrame Protocol.response m) 0 with
       | .ok m' _ => m' == m
       | _ => false))
  let enc := Protocol.response.enc (.image 1 1 ⟨#[1, 2, 3, 4]⟩ false)
  f := f + (← check "a corrupted completeness byte is refused"
    (match Protocol.decodeBody Protocol.response ((enc.extract 0 (enc.size - 1)).push 2) with
     | .error _ => true | .ok _ => false))
  let frame := Protocol.encodeFrame Protocol.response (.image 1 1 ⟨#[1, 2, 3, 4]⟩ false)
  f := f + (← check "a frame cut before the flag byte is incomplete"
    (match Protocol.decodeFrame Protocol.response cap (frame.extract 0 (frame.size - 1)) 0 with
     | .incomplete => true | _ => false))
  f := f + (← check "an image frame above the cap is refused"
    (match Protocol.decodeFrame Protocol.response 4 frame 0 with | .error _ => true | _ => false))
  return f

/-- **Stopped and complete pages and tiles through the worker process** (tasks 13.4d, 29.6): the
flag crosses the pipe, a stopped drawing is no error (the worker serves on), and the allowance is
the `Limits`' that `--limits` hands over. -/
def partialWorker (exe : System.FilePath) : IO Nat := do
  let mut f := 0
  let limits := Limits.default
  let tile : Request := .renderRegion 0 1 0 none 0 280 512 512
  let isImage (complete : Bool) (w h : Nat) : Except ClientError Response → Bool
    | .ok (.image w' h' d c) => w' == w && h' == h && d.size == 4 * w * h && c == complete
    | _ => false
  let c ← spawn exe limits
  let r ← c.request (.openDoc (manyFills 1400) false) (some 10000)
  f := f + (← check s!"many-fill page opens in the worker ({describe r})" (isDoc 1 r))
  let r ← c.request (.render 0 1 0 none) (some 60000)
  f := f + (← check s!"worker: a stopped page ({describe r})" (isImage false 612 792 r))
  let r ← c.request tile (some 60000)
  f := f + (← check s!"worker: a stopped tile ({describe r})" (isImage false 512 512 r))
  let r ← c.request (.renderRegion 0 1 0 none 0 720 72 72) (some 60000)
  f := f + (← check s!"worker: a complete tile of the same page ({describe r})" (isImage true 72 72 r))
  f := f + (← check "the worker serves after stopped drawings" (isDoc 1 (← c.request .info (some 5000))))
  let latin ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  discard <| c.request (.openDoc latin true) (some 10000)
  let r ← c.request (.render 0 1 0 none) (some 60000)
  f := f + (← check s!"worker: a normal page is complete ({describe r})" (isImage true 612 792 r))
  let r ← c.request tile (some 60000)
  f := f + (← check s!"worker: a normal tile is complete ({describe r})" (isImage true 512 512 r))
  -- Three fills, which need no font: on a machine without substitute fonts `latin.pdf` paints
  -- no text and stops at no allowance.
  let few := manyFills 3
  discard <| c.request (.openDoc few false) (some 10000)
  let r ← c.request (.render 0 1 0 none) (some 60000)
  f := f + (← check s!"worker: a page of three fills is complete ({describe r})"
    (isImage true 612 792 r))
  let r ← c.request tile (some 60000)
  f := f + (← check s!"worker: a tile of three fills is complete ({describe r})"
    (isImage true 512 512 r))
  c.close
  let c ← spawn exe { limits with renderStepFactor := 0, renderStepFloor := 1 }
  discard <| c.request (.openDoc few false) (some 10000)
  let r ← c.request (.render 0 1 0 none) (some 60000)
  f := f + (← check s!"worker: a tiny allowance stops the page of three fills ({describe r})"
    (isImage false 612 792 r))
  let r ← c.request tile (some 60000)
  f := f + (← check s!"worker: a tiny allowance stops its tile ({describe r})" (isImage false 512 512 r))
  c.close
  return f

/-! ## Task 29.7a: document facts and attachments -/

/-- A PDF of three pages with page labels, CropBoxes with an origin away from 0 and the four
rotations, and an open action. -/
def labelledPdf : ByteArray :=
  Tests.Attachments.mkPdf
    [Tests.Attachments.T "<< /Type /Catalog /Pages 2 0 R /PageLabels << /Nums [0 << /S /r >> 2 << /S /A /P (App-) /St 3 >>] >> /PageLayout /TwoColumnRight /OpenAction [4 0 R /FitH 500] >>",
     Tests.Attachments.T "<< /Type /Pages /Kids [3 0 R 4 0 R 5 0 R] /Count 3 /MediaBox [0 0 612 792] /Rotate 90 >>",
     Tests.Attachments.T "<< /Type /Page /Parent 2 0 R /CropBox [10.5 -20 300.25 400] >>",
     Tests.Attachments.T "<< /Type /Page /Parent 2 0 R /Rotate 180 /MediaBox [-100 -50 500 700] >>",
     Tests.Attachments.T "<< /Type /Page /Parent 2 0 R /Rotate 270 /CropBox [0 0 1000 50] >>"]

/-- A PDF of `n` pages whose labels carry a prefix of `k` bytes (the label reader keeps 500 of
them: an answer of about `n · min k 500` bytes). -/
def longLabelsPdf (n k : Nat) : ByteArray :=
  let kids := String.intercalate " " ((List.range n).map fun i => s!"{i + 3} 0 R")
  Tests.Attachments.mkPdf
    ([Tests.Attachments.T s!"<< /Type /Catalog /Pages 2 0 R /PageLabels << /Nums [0 << /S /D /P ({String.ofList (List.replicate k 'p')}) >>] >> >>",
      Tests.Attachments.T s!"<< /Type /Pages /Kids [{kids}] /Count {n} /MediaBox [0 0 612 792] >>"] ++
     (List.range n).map fun _ => Tests.Attachments.T "<< /Type /Page /Parent 2 0 R >>")

/-- `bytes` with our marks saved into it by `Save.build` (highlight with a comment, a text
note with a dragged icon, a point note, free text, ink), or `none`. -/
def withSavedMarks (bytes : ByteArray) : Option ByteArray := do
  let limits := Limits.default
  let d ← (Api.openBytes bytes).toOption
  let s : Shell.App.Marks.Store := {}
  let (s, _) ← s.addHighlight 0 .green [⟨72, 700, 200, 712⟩]
  let (s, _) := s.addNote 0 .yellow "a comment, grüße" (.quads [⟨72, 700, 200, 712⟩] none)
  let (s, _) := s.addNote 0 .pink "dragged" (.quads [⟨72, 600, 200, 612⟩] (some ⟨400, 650⟩))
  let (s, _) := s.addNote 0 .blue "a note" (.point ⟨300, 500⟩)
  let (s, _) := s.add 0 .yellow (.freeText "free text" ⟨100, 400⟩ 14 (255, 0, 0))
  let (s, _) := s.add 0 .yellow (.ink [[⟨10, 10⟩, ⟨50, 80⟩, ⟨90, 20⟩]] 3 60 (0, 0, 255))
  let (out, _, _) ← (Shell.App.Save.build limits d.doc s "D:20261204120000Z" .empty).toOption
  return out

/-- Task 13.59: a host of two pages: page 1 holds `n` annotations of another program (distinct
`/Square` objects, a direct `/Annots` array), page 2 three references through an indirect
`/Annots` array. -/
def foreignHost (n : Nat) : ByteArray :=
  let refs := " ".intercalate ((List.range n).map fun i => s!"{i + 7} 0 R")
  Tests.Attachments.mkPdf
    ([Tests.Attachments.T "<< /Type /Catalog /Pages 2 0 R >>",
      Tests.Attachments.T "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /MediaBox [0 0 612 792] >>",
      Tests.Attachments.T s!"<< /Type /Page /Parent 2 0 R /Annots [{refs}] >>",
      Tests.Attachments.T "<< /Type /Page /Parent 2 0 R /Annots 5 0 R >>",
      Tests.Attachments.T "[6 0 R 6 0 R 6 0 R]",
      Tests.Attachments.T "<< /Type /Annot /Subtype /Square /Rect [300 300 320 320] >>"] ++
     (List.range n).map fun i =>
       Tests.Attachments.T s!"<< /Type /Annot /Subtype /Square /Rect [{i % 500} 10 {i % 500 + 5} 15] /NM (other-{i}) >>")

/-- `bytes` with a highlight and its comment of ours saved on page 1 by `Save.build` (two
`/Annots` elements: the highlight and its popup), or `none`. -/
def withSavedComment (bytes : ByteArray) : Option ByteArray := do
  let d ← (Api.openBytes bytes).toOption
  let s : Shell.App.Marks.Store := {}
  let (s, _) ← s.addHighlight 0 .green [⟨72, 700, 200, 712⟩]
  let (s, _) := s.addNote 0 .yellow "ours" (.quads [⟨72, 700, 200, 712⟩] none)
  let (out, _, _) ← (Shell.App.Save.build Limits.default d.doc s "D:20261205120000Z" .empty).toOption
  return out

/-- The facts in process, with the shells' calls one by one (not through `Serve.factsOf`): what
the worker's answer must equal field for field. `d` may be the document with a call window
(`Api.Document.withWindow`, equal to the document by `withWindow_eq`). -/
def localFacts (limits : Limits) (d : Api.Document) : Protocol.DocFacts :=
  let doc := d.doc
  let labels := Shell.App.Links.labels doc limits
  { repaired := d.repaired, encrypted := d.encrypted
    pages := (List.range doc.pages.size).filterMap fun i => doc.pages[i]?.map fun p =>
      ⟨Raster.Geom.Box.ofRect p.cropBox, rotationToNat p.rotate, labels[i]?.getD "",
        (Write.Annots.editCount limits doc { index := i }).getD 0⟩
    openSettings := .ofSettings (Doc.OpenSettings.read doc limits)
    layers := ((Doc.OptionalContent.read (Content.Run.resolve (Text.docSource limits doc)) limits
      (Filter.Budget.init limits) doc.catalog).1).map .ofConfig
    attachments := Doc.Attachments.list doc limits
    protection := Serve.protectionOf (Shell.App.Save.protection doc limits)
    saved := (Shell.App.Save.scan doc limits).map Serve.savedOf
    store := .ofStore (Shell.App.Save.readStore doc limits) }

/-- Field-by-field comparison of the worker's facts `w` with the in-process facts `l` of `d`;
returns failures. Also checks that the wire forms convert back to the core values the shells use
(open settings, layers configuration, scan entries, protection, store) and that the pages agree
with `Api.pageInfo` (CropBox, displayed size, rotation), which the macOS shell reads. -/
def compareFacts (name : String) (limits : Limits) (d : Api.Document) (l w : Protocol.DocFacts) :
    IO Nat := do
  let mut f := 0
  f := f + (← check s!"{name}: facts list {d.pageCount} pages ({w.pages.length})"
    (w.pages.length == d.pageCount))
  f := f + (← check s!"{name}: repaired and encrypted flags equal in-process"
    (w.repaired == l.repaired && w.encrypted == l.encrypted))
  f := f + (← check s!"{name}: page facts (CropBox, /Rotate, label, /Annots count) equal in-process"
    (w.pages == l.pages))
  let api := (List.range (min d.pageCount 50)).all fun i =>
    match Api.pageInfo d i, d.page i, w.pages[i]? with
    | .ok pi, .ok p, some pf =>
      pf.rotation == rotationToNat pi.rotation && pf.crop == pi.cropBox &&
        some pf.crop == Shell.App.Save.pageBox d.doc i &&
        Raster.Geom.screenSize 1 p.rotate pf.crop == pi.size && w.othersOn i ≤ pf.annots
    | _, _, _ => false
  f := f + (← check s!"{name}: page facts agree with Api.pageInfo and Save.pageBox" api)
  f := f + (← check s!"{name}: open settings equal in-process" (w.openSettings == l.openSettings))
  let os := Doc.OpenSettings.read d.doc limits
  f := f + (← check s!"{name}: open settings convert back"
    (Protocol.OpenFacts.ofSettings (w.openSettings.toSettings d.doc.pages.size) == l.openSettings &&
      ((w.openSettings.toSettings d.doc.pages.size).dest.map (·.page)) == os.dest.map (·.page)))
  f := f + (← check s!"{name}: layers configuration equal in-process" (w.layers == l.layers))
  f := f + (← check s!"{name}: layers configuration converts back"
    ((w.layers.map fun x => Protocol.LayersFacts.ofConfig x.toConfig) == l.layers &&
      (w.layers.map fun x => x.toConfig.initial) ==
        (Serve.layersOf limits d.doc).map (·.initial)))
  f := f + (← check s!"{name}: attachments list equal in-process ({w.attachments.entries.length})"
    (w.attachments == l.attachments))
  f := f + (← check s!"{name}: protection equal in-process" (w.protection == l.protection))
  let pr := Shell.App.Save.protection d.doc limits
  f := f + (← check s!"{name}: protection converts back (refusal, notes)"
    (Shell.App.Save.refusal (Serve.toProtection w.protection) == Shell.App.Save.refusal pr &&
      Shell.App.Save.notes (Serve.toProtection w.protection) == Shell.App.Save.notes pr))
  f := f + (← check s!"{name}: saved-marks scan equal in-process ({w.saved.length})"
    (w.saved == l.saved))
  let es := Shell.App.Save.scan d.doc limits
  f := f + (← check s!"{name}: scan entries convert back"
    (Shell.App.Save.marksOf (w.saved.map Serve.entryOfSaved) == Shell.App.Save.marksOf es))
  f := f + (← check s!"{name}: marks store equal in-process ({w.store.marks.length})"
    (w.store == l.store))
  let s := Shell.App.Save.readStore d.doc limits
  let s' := w.store.toStore
  f := f + (← check s!"{name}: the store converts back"
    (s'.marks == s.marks && s'.nextId == s.nextId && s'.saved == s.saved && s'.base == s.base &&
      s'.savedRects.toList == s.savedRects.toList))
  return f

/-- The sentence the Tk viewer shows for `bytes` when they do not open (`openFile`'s calls). -/
def tkOpenError (bytes : ByteArray) : Option String :=
  match Shell.Views.Pages.docOf Limits.default (parseWith Limits.default bytes) with
  | .error e => some (Api.pdfOpenMessage e)
  | .ok _ => none

/-- Opens `bytes` in process and in the worker `c` and compares the facts (`compareFacts`) and, on
the first pages, the font needs behind the Tk viewer's warning; for a file that does not open, the
worker's message with the sentence both shells show. Returns failures, the encoded answer's size
and the in-process facts. -/
def factsCase (c : Client) (name : String) (bytes : ByteArray) (limits : Limits := Limits.default) :
    IO (Nat × Nat × Option Protocol.DocFacts) := do
  let r0 ← c.request (.openDoc bytes true) (some 60000)
  match Api.openBytes bytes { limits }, r0 with
  | .error e, .ok (.error .openFailed m) =>
    let f ← check s!"{name}: the open message is the shells' ({m})"
      (m == e.openMessage && some m == tkOpenError bytes)
    let g ← check s!"{name}: no facts after a failed open"
      (isErr .noDocument (← c.request .docFacts (some 60000)))
    return (f + g, 0, none)
  | .error _, r => return (← check s!"{name} does not open in process ({describe r})" false, 0, none)
  | .ok d, r0 =>
    -- the shells' calls on `objstm-redecode.pdf` take minutes without a window
    let d := d.withWindow
    unless isDoc d.pageCount r0 do
      return (← check s!"{name}: openDoc ({describe r0})" false, 0, none)
    let t0 ← nowMs
    let r ← c.request .docFacts (some 60000)
    let t1 ← nowMs
    let .ok (.docFacts w) := r | return (← check s!"{name}: docFacts ({describe r})" false, 0, none)
    let l := localFacts limits d
    let mut f ← compareFacts name limits d l w
    for i in [0:min d.pageCount 3] do
      let some p := d.doc.pages[i]? | continue
      let here := Shell.Fonts.Missing.pageNeeds limits d.doc p
      match ← c.request (.pageInfo i) (some 60000) with
      | .ok (.pageInfo _ _ _ _ fs) =>
        let there := Serve.toNeeds fs
        f := f + (← check s!"{name} p{i + 1}: font needs equal in-process"
          (there.faces == here.faces && there.type0 == here.type0 &&
            Shell.Fonts.Missing.warning true there == Shell.Fonts.Missing.warning true here))
      | r => f := f + (← check s!"{name} p{i + 1}: pageInfo ({describe r})" false)
    let size := (Protocol.response.enc (.docFacts w)).size
    if t1 - t0 ≥ 100 || size ≥ 100000 then
      IO.println s!"  worker facts: {name}: {w.pages.length} pages, {size} bytes, {t1 - t0} ms"
    return (f, size, some l)

/-- Every PDF below `dir`, at most `depth` folders deep, in a fixed order, without the
decompression bombs (suite `bombs`). -/
def pdfsBelow (dir : System.FilePath) : Nat → IO (Array System.FilePath)
  | 0 => return #[]
  | depth + 1 => do
    let mut out := #[]
    for e in ← dir.readDir do
      if ← e.path.isDir then
        if e.fileName != "bombs" then out := out ++ (← pdfsBelow e.path depth)
      else if e.path.extension == some "pdf" then out := out.push e.path
    return out.qsort (·.toString < ·.toString)

/-- Task 29.7a: the facts and attachment requests against the in-process results, on every golden
file and every adversarial file (the long-structure files among them: 30,000 pages in one answer),
on fixtures of the attachments, open-settings and layers suites, and on a file with saved marks;
attachments byte for byte; malformed and oversized frames; an answer above the cap is an error and
the worker keeps serving. -/
def factsAttachments (exe : System.FilePath) : IO Nat := do
  let mut f := 0
  let limits := Limits.default
  let c ← spawn exe limits
  f := f + (← check "docFacts before open is noDocument" (isErr .noDocument (← c.request .docFacts)))
  f := f + (← check "attachment before open is noDocument"
    (isErr .noDocument (← c.request (.attachment 0))))
  let latin ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  let some saved := withSavedMarks latin | return (← check "Save.build writes marks into latin.pdf" false)
  let some ours := withSavedComment (foreignHost 4088)
    | return (← check "Save.build writes a commented highlight into the host" false)
  let ocProps := "<< /OCGs [5 0 R 6 0 R] /D << /Name (Default) /OFF [6 0 R] " ++
    "/Order [5 0 R [(Sub) 6 0 R] [6 0 R [5 0 R]]] /RBGroups [[5 0 R 6 0 R]] /Locked [5 0 R] >> >>"
  let mut cases : List (String × ByteArray) :=
    [("latin.pdf with saved marks", saved), ("labelled pages", labelledPdf),
     ("attachments fixture", Tests.Attachments.treePdf),
     ("attachments (odd)", Tests.Attachments.oddPdf),
     ("open settings fixture", Tests.OpenSettings.fixture
       "/PageLayout /TwoPageRight /PageMode /UseOC /OpenAction [5 0 R /XYZ 72 700 1.5] /ViewerPreferences << /HideToolbar true /Direction /R2L /NonFullScreenPageMode /UseThumbs >> /PageLabels 99"),
     ("open settings with issues, certified", Tests.OpenSettings.fixture
       "/PageLayout /Diagonal /OpenAction << /S /Launch /F (x) >> /Perms << /DocMDP << /Type /Sig /Reference [<< /TransformMethod /DocMDP /TransformParams << /P 1 >> >>] >> >> /AcroForm << /SigFlags 3 >>"),
     ("layers fixture", Tests.OptionalContent.fixture ocProps),
     ("4,090 foreign annotations", foreignHost 4090),
     ("foreign annotations with ours saved", ours),
     ("a file that needs repair", needsRepair), ("not a PDF", "hello".toUTF8), ("empty", .empty)]
  for file in (← pdfsBelow "SRC/TEST/golden" 4) ++ (← pdfsBelow "SRC/TEST/adversarial" 3) do
    cases := cases ++ [(file.toString, ← IO.FS.readBinFile file)]
  -- Real files, on request: a folder of PDFs (read only).
  if let some dir ← IO.getEnv "LEANPDF_FACTS_CORPUS" then
    for file in ← pdfsBelow dir 1 do
      cases := cases ++ [(file.toString, ← IO.FS.readBinFile file)]
  let mut nonEmpty : List String := []
  let mut opened := 0
  let mut refused := 0
  for (name, bytes) in cases do
    let (g, size, l?) ← factsCase c name bytes
    f := f + g
    if (name.splitOn "page-tree-kids.pdf").length > 1 then
      f := f + (← check s!"the 30,000-page tree's facts fit one answer ({size} bytes)"
        (size > 0 && size ≤ Protocol.responseCap limits &&
          (l?.map (·.pages.length)) == some 30000))
    -- Which kinds of facts the cases exercise (so that no field is compared only empty).
    let some l := l? | refused := refused + 1; continue
    opened := opened + 1
    let kinds : List (String × Bool) :=
      [("repaired", l.repaired), ("encrypted", l.encrypted), ("layers", l.layers.isSome),
       ("attachments", !l.attachments.entries.isEmpty), ("icons", !l.attachments.icons.isEmpty),
       ("saved", !l.saved.isEmpty), ("popups", l.saved.any (·.popup.isSome)),
       ("note rects", !l.store.savedRects.isEmpty),
       ("dragged icons", l.store.marks.any (·.iconMoved)),
       ("dest", l.openSettings.dest.isSome), ("issues", !l.openSettings.issues.isEmpty),
       ("encryption methods", l.protection.methods.isSome), ("signed", l.protection.sig != .unsigned),
       ("rotation", l.pages.any (·.rotation != 0)), ("origin", l.pages.any (·.crop.llx != 0)),
       ("labels", l.pages.any fun p => !p.label.isEmpty && p.label.toNat?.isNone),
       ("annots", l.pages.any (·.annots > 0)),
       ("annots over the cap", l.pages.any (·.annots > Annot.maxAnnots)),
       ("others beside ours", !l.saved.isEmpty &&
         (List.range l.pages.length).any fun i => l.othersOn i > 0)]
    nonEmpty := (kinds.filter (·.2)).map (·.1) ++ nonEmpty
    if name == "foreign annotations with ours saved" then
      f := f + (← check "others = the page's count − our highlight and its popup"
        (l.pages[0]?.map (·.annots) == some 4090 && l.othersOn 0 == 4088 && l.othersOn 1 == 3))
  IO.println s!"  worker facts: {cases.length} files, {opened} opened, {refused} refused"
  for k in ["repaired", "encrypted", "layers", "attachments", "icons", "saved", "popups",
      "note rects", "dragged icons", "dest", "issues", "encryption methods", "signed", "rotation",
      "origin", "labels", "annots", "annots over the cap", "others beside ours"] do
    f := f + (← check s!"some case has non-empty {k}" (nonEmpty.contains k))
  f := f + (← check s!"most files open ({opened}), some are refused ({refused})"
    (opened ≥ 60 && refused ≥ 5))
  -- Attachments, byte for byte against `Attachments.decode`, and out of range.
  let tree := Tests.Attachments.treePdf
  let some td := (Api.openBytes tree).toOption | return (← check "attachments fixture opens" false)
  discard <| c.request (.openDoc tree true)
  let entries := (Doc.Attachments.list td.doc limits).entries
  let mut decoded := 0
  for i in [0:entries.length + 1] do
    let r ← c.request (.attachment i)
    match entries[i]?, r with
    | some a, .ok (.attachment b) =>
      match Doc.Attachments.decode td.doc limits a with
      | .ok b' =>
        decoded := decoded + 1
        f := f + (← check s!"attachment {i} ({a.name}): bytes equal Attachments.decode ({b.size})"
          (b == b' && b.size ≤ limits.maxDecodedStreamBytes))
      | .error e => f := f + (← check s!"attachment {i}: worker decoded, in process {Shell.renderError e}" false)
    | some a, .ok (.error .pageFailed m) =>
      match Doc.Attachments.decode td.doc limits a with
      | .error e => f := f + (← check s!"attachment {i} ({a.name}): same error ({m})" (m == Shell.renderError e))
      | .ok _ => f := f + (← check s!"attachment {i}: in process decoded, worker {m}" false)
    | none, .ok (.error .pageFailed m) =>
      f := f + (← check s!"attachment {i} out of range: {m}"
        (m == s!"no attachment {i} (the document lists {entries.length})"))
    | _, r => f := f + (← check s!"attachment {i} ({describe r})" false)
  f := f + (← check s!"some attachments decode ({decoded})" (decoded ≥ 2))
  f := f + (← check "an attachment index of 2^100 is pageFailed"
    (isErr .pageFailed (← c.request (.attachment (2 ^ 100)))))
  -- Malformed facts and attachment frames: refused, the worker keeps serving.
  let payloads : List (String × ByteArray) :=
    [("docFacts with a trailing byte", ⟨#[13, 0]⟩), ("attachment without its index", ⟨#[14]⟩),
     ("attachment with an over-long index", ⟨#[14] ++ (List.replicate 25 (0x80 : UInt8)).toArray⟩),
     ("attachment index then a trailing byte", ⟨#[14, 1, 0]⟩), ("tag 15", ⟨#[15]⟩)]
  for (what, p) in payloads do
    discard <| c.sendRaw (Protocol.header p.size ++ p)
    let r ← c.awaitResponse (some 5000)
    f := f + (← check s!"{what} → malformed ({describe r})" (isErr .malformed r))
  match ← c.request .docFacts (some 30000) with
  | .ok (.docFacts w) => f := f + (← check "still serving facts after malformed frames"
      (w.attachments.entries.length == entries.length))
  | r => f := f + (← check s!"facts after malformed frames ({describe r})" false)
  c.close
  -- The client side: a facts frame above the cap, a cut facts frame, a corrupted facts answer.
  let some sd := (Api.openBytes saved).toOption | return (← check "saved file opens" false)
  let facts : Response := .docFacts (localFacts limits sd)
  let frame := Protocol.encodeFrame Protocol.response facts
  f := f + (← check "a facts frame above the cap is refused (tooLong)"
    (match Protocol.decodeFrame Protocol.response 64 frame 0 with
     | .error (.tooLong _ 64) => true | _ => false))
  f := f + (← check "a cut facts frame is incomplete"
    (match Protocol.decodeFrame Protocol.response (Protocol.responseCap limits)
        (frame.extract 0 (frame.size - 1)) 0 with | .incomplete => true | _ => false))
  f := f + (← check "a facts frame decodes back to the facts"
    (match Protocol.decodeFrame Protocol.response (Protocol.responseCap limits) frame 0 with
     | .ok m _ => m == facts | _ => false))
  let body := Protocol.response.enc facts
  f := f + (← check "a facts answer with a trailing byte is refused"
    (match Protocol.decodeBody Protocol.response (body.push 0) with | .error _ => true | .ok _ => false))
  f := f + (← check "a facts answer cut by one byte is refused"
    (match Protocol.decodeBody Protocol.response (body.extract 0 (body.size - 1)) with
     | .error _ => true | .ok _ => false))
  -- A worker whose answer would exceed its cap (`maxPageSide` 0: 5 MiB) answers an error, not a
  -- crash, and keeps serving.
  let small : Limits := { limits with maxPageSide := 0 }
  let n := 12000
  let c ← spawn exe small
  let r ← c.request (.openDoc (longLabelsPdf n 1000) true) (some 30000)
  f := f + (← check s!"long-label document opens ({describe r})" (isDoc n r))
  match ← c.request .docFacts (some 30000) with
  | .ok (.error .responseTooLarge m) =>
    f := f + (← check s!"facts above the response cap are refused with a sentence ({m})"
      ((m.splitOn "exceeds the cap").length == 2))
  | r => f := f + (← check s!"facts above the response cap ({describe r})" false)
  f := f + (← check "the worker serves after a facts answer above the cap"
    (isDoc n (← c.request .info (some 5000))))
  discard <| c.request (.openDoc latin true) (some 10000)
  match ← c.request .docFacts (some 10000) with
  | .ok (.docFacts w) => f := f + (← check "a smaller document's facts still fit" (w.pages.length == 1))
  | r => f := f + (← check s!"smaller facts ({describe r})" false)
  c.close
  return f

/-- Task 29.7a: the facts of a document opened with a user password (`openDocUser`) are those of
`Api.openBytesUser`, and a failed one leaves no facts of the document before it. -/
def factsUser (exe : System.FilePath) : IO Nat := do
  let mut f := 0
  let limits := Limits.default
  let bytes ← encryptedFixture "userpw-aesv2"
  let password := "secret".toUTF8
  let some d := (Api.openBytesUser bytes password limits).toOption
    | return (← check "userpw-aesv2 opens in process with its password" false)
  let c ← spawn exe limits
  discard <| c.request (.openDoc labelledPdf true) (some 10000)
  f := f + (← check "openDocUser" (strictEncrypted (← c.request (.openDocUser bytes password))))
  match ← c.request .docFacts (some 10000) with
  | .ok (.docFacts w) =>
    f := f + (← compareFacts "userpw-aesv2" limits d (localFacts limits d) w)
    f := f + (← check "the authenticated document is encrypted, one page"
      (w.encrypted && !w.repaired && w.pages.length == 1 && w.protection.methods.isSome))
  | r => f := f + (← check s!"docFacts after openDocUser ({describe r})" false)
  discard <| c.request (.openDocUser bytes "wrong".toUTF8)
  f := f + (← check "no facts after a refused password"
    (isErr .noDocument (← c.request .docFacts (some 10000))))
  c.close
  return f

/-- Task 29.7a: the stall hook. `LEANPDF_WORKER_TEST_STALL_ON=NAMES` stalls exactly the named
requests; without it the renders stall and the open and the facts do not; a name the worker does
not know ends it with status 5. -/
def stallNames (exe : System.FilePath) : IO Nat := do
  let mut f := 0
  let latin ← IO.FS.readBinFile "SRC/TEST/golden/text/latin.pdf"
  let timedOut : Except ClientError Response → Bool
    | .error .timeout => true
    | _ => false
  let reqs : List (String × Request) := [("openDoc", .openDoc latin true), ("docFacts", .docFacts),
    ("render", .render 0 1 0 none), ("renderRegion", .renderRegion 0 1 0 none 0 0 64 64)]
  for (on, stalled) in [(none, ["render", "renderRegion"]), (some "openDoc", ["openDoc"]),
      (some "docFacts", ["docFacts"]), (some "render", ["render"]),
      (some "docFacts,renderRegion", ["docFacts", "renderRegion"])] do
    let env := #[("LEANPDF_WORKER_TEST_STALL_MS", some "60000"),
      ("LEANPDF_WORKER_TEST_STALL_ON", on)]
    for (name, req) in reqs do
      let c ← spawn exe {} env { noSubst := true }
      -- a stalled open is its own case; every other request needs the document first
      if name != "openDoc" && !stalled.contains "openDoc" then
        f := f + (← check s!"stall on {on}: the open is not stalled"
          (isDoc 1 (← c.request (.openDoc latin true) (some 20000))))
      let expect := stalled.contains name
      let r ← c.request req (some (if expect then 400 else 20000))
      f := f + (← check s!"stall on {on}: {name} {if expect then "stalls" else "is answered"} \
        ({describe r})" (timedOut r == expect))
      c.close
  let c ← spawn exe {} #[("LEANPDF_WORKER_TEST_STALL_ON", some "opendoc")]
  let code ← c.waitExit
  f := f + (← check s!"an unknown stall name ends the worker with status 5 (got {code})"
    (code == some 5))
  return f

/-- Run the suite. -/
def run : IO Nat := do
  let some exe ← workerExe
    | check "worker executable at .lake/build/bin/worker (run `lake build worker`)" false
  let mut f := 0
  f := f + (← endToEnd exe)
  f := f + (← authenticatedCap exe)
  f := f + (← malformed exe)
  f := f + (← killAndRestart exe)
  f := f + (← overhead exe)
  f := f + (← textLinksLayers exe)
  f := f + (← startupFlags exe)
  f := f + (← fences exe)
  f := f + (← regionsPure)
  f := f + (← regionsWorker exe)
  f := f + (← partialPure)
  f := f + (← partialWorker exe)
  f := f + (← factsAttachments exe)
  f := f + (← factsUser exe)
  f := f + (← stallNames exe)
  return f

end LeanPdf.Tests.Worker
