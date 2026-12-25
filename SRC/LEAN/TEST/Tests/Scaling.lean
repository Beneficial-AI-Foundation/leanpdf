import Std.Internal.UV.System
import LeanPdf
import LeanPdf.Core.Write.Annots
import LeanPdf.Shell.App.Save
import LeanPdf.Shell.App.Select
import LeanPdf.Shell.Run
import LeanPdf.Shell.App.Menu
import LeanPdf.Shell.App.Xfdf
import LeanPdf.Shell.Worker.Protocol
import LeanPdf.Shell.Views.Objects
import LeanPdf.Shell.Views.Pages
import LeanPdf.Shell.Views.Raster
import LeanPdf.Shell.Views.Text
import LeanPdf.Shell.Ffi.Sidebar
import LeanPdf.Shell.FfiMarks
import LeanPdf.Shell.FfiView
import LeanPdf.Shell.Fonts.Missing
import LeanPdf.Shell.Worker.Serve
import Tests.Adversarial
import Tests.DCT
import Tests.JBIG2
import Tests.JPX

/-!
# Scaling suite (tasks 13.3 and 29.4b; Plan.md §7)

Every probe builds an input in memory at `n` and at `2n`, times one public entry point
(`Api.openBytes`, `Api.pageText`, `Api.pageLinks`, `Api.outline`, `Api.renderPage`,
`Core.Write.Annots.writeMarks` = `Incremental.writeAnnots`, `Save.build`, the search over a
page index, the worker protocol decoder) and fails when `t(2n) > 3 × t(n)`.
A linear entry point gives about 2×, a quadratic one 4×, so 3× separates them.
Input construction is not timed. Each probe's result is also checked (`ok`: the entry point
accepted the input and gave the expected shape), so a probe that quietly hits a `Limits`
bound and returns `limitExceeded` at both sizes fails instead of passing on a flat time.

## Noise handling (machine load varies, other builds run in parallel)

* **Processor time.** On Linux a run is timed by the processor time of the thread that runs it
  (`Adversarial.threadCpuNs`), on macOS by that of the process (`getrusage`, in milliseconds; the
  suites run one after the other), so waiting for a processor is not counted (task 29.16; macOS used
  the wall clock before, and a probe failed once on a busy Mac). Every entry point under test runs on
  the calling thread. On Linux the clock moves in steps of about 4 ms (the scheduler's tick), small
  against the 30 ms floor. With wall-clock times the suite failed on linear probes
  on a machine with load 41 on 8 processors (task 29.4b).
  On Windows `getrusage` moves in steps of 15.6 ms, too coarse for the floor (a linear probe gave 31 and
  94 ms, ratio 3.03, in CI on a51270f), so there the monotonic clock is read.
* **Minimum of three.** A timing is the minimum of three runs of the entry point (the
  minimum, not the mean: load only ever adds time).
* **Calibration.** The probe starts at its `n0` and doubles `n` (up to `maxN`) until one run
  takes at least `floorMs` = 30 ms, so a fast machine measures larger inputs and the
  timer's resolution and scheduler jitter stay small against `t(n)`. Calibration runs are
  discarded.
* **More rounds.** When the ratio exceeds 3 (or the absolute bound is exceeded), both sizes are
  measured again (three more runs each), up to `maxRounds` = 4 rounds in all, and the minimum over
  all runs is used. Only a probe that fails every round fails; a super-linear one does, because
  its two minima keep their ratio.
* **Floor.** If `t(n)` is still under 30 ms at `maxN` (the input is capped by a `Limits`
  bound), the comparison uses `max t(n) 30 ms`; the row is marked `(below floor)`.
* **Known probes.** `known := "13.x"` turns a failure into a printed `WARN` naming the
  ledger row; a known probe that passes prints a `NOTE` to remove the tag. A known probe
  never counts as a failure. M29 needs no tagged probe.
* **Absolute bound.** `capNs` also bounds the minimum itself, for one probe whose defect was a
  large constant per item (`save-long-text`), multiplied by `LEANPDF_TIME_SCALE`.

The table has one row per probe: entry point, `n`, `t(n)`, `t(2n)`, the ratio and the status.
Excluded from `SRC/TOOLS/compiled-vs-interpreted.sh` (its figures are timings, like those of `adversarial`).

## Probes of the old suite

Task 29.4b ported the suite (task numbers `13.x` are the old branch's, whose version is
`6aa3399:Tests/Scaling.lean`). The probes of shell code came back with their fixes: `save-marks`,
`store-load` and `marks-page` with task 29.8a, which adds `marks-list`, `settle-icons`,
`settle-icons-pages`, `save-edits-pages`, `build-edits-pages`, `save-edits-page` and `read-store`;
`xfdf-export` and `xfdf-import` with task 29.8b, one probe per kind of mark, with
`xfdf-duplicates` and `xfdf-read`.

## Found by task 29.4b, fixed by 29.4d

`n` hex strings that are never closed (`unclosed-hex`): `Lex.hexEnd`, the capacity hint of a hex
string, looked for a `>` up to the end of the input, for each one again.
-/

namespace LeanPdf.Tests.Scaling

open LeanPdf LeanPdf.Core
open LeanPdf.Tests.Adversarial (threadCpuNs)

/-! ## Timing harness -/

/-- Smallest `t(n)` (milliseconds) a measurement should have. -/
def floorMs : Nat := 30

/-- `t(2n) > ratioMax × t(n)` fails (quadratic gives 4). -/
def ratioMax : Nat := 3

/-- One probe. -/
structure Probe where
  /-- Name of the probe. -/
  name : String
  /-- The public entry point under test. -/
  entry : String
  /-- Starting `n` of the calibration. -/
  n0 : Nat
  /-- Largest `n` the calibration reaches (a bound of `Limits` or the generator). -/
  maxN : Nat
  /-- Builds the input for `n` (untimed) and returns the timed action: whether the entry
  point accepted the input as expected, and a checksum of its result. -/
  setup : Nat → IO (IO (Bool × Nat))
  /-- Ledger row of a known super-linear probe. -/
  known : Option String := none
  /-- Most nanoseconds the minimum at size `n` may take (times `LEANPDF_TIME_SCALE`), for a
  cost the ratio cannot see: a large constant per item. -/
  capNs : Nat → Option Nat := fun _ => none

/-- Hides `input` from the compiler until the timed action runs, so the work cannot be
floated out of the timed region. -/
def prep {α : Type} (input : α) (run : α → Bool × Nat) : IO (IO (Bool × Nat)) := do
  let r ← IO.mkRef input
  return do
    let x ← r.get
    pure (run x)

/-- Most rounds of three runs a probe gets before it fails. -/
def maxRounds : Nat := 4

/-- The clock of the suite in nanoseconds: processor time, on Windows the monotonic clock (see the
module doc). -/
def clockNs : IO Nat := do
  if System.Platform.isWindows then return ← IO.monoNanosNow
  match ← threadCpuNs with
  | some t => return t
  | none =>
    let u ← Std.Internal.UV.System.getrusage
    return (u.userTime + u.systemTime).toNat * 1000000

/-- Nanoseconds (`clockNs`) of one run; the result is demanded before the clock is read again. -/
def timeOnce (act : IO (Bool × Nat)) : IO (Nat × Bool) := do
  let t0 ← clockNs
  let (ok, v) ← act
  if v == 0xFFFFFFFFFFFFFFF then IO.println "?"
  let t1 ← clockNs
  return (t1 - t0, ok)

/-- Minimum of `k` runs, and whether every run was `ok`. -/
def minOf (act : IO (Bool × Nat)) (k : Nat) : IO (Nat × Bool) := do
  let mut best := 0
  let mut all := true
  for i in [0:k] do
    let (t, ok) ← timeOnce act
    best := if i == 0 then t else min best t
    all := all && ok
  return (best, all)

/-- Milliseconds with one decimal. -/
def ms (ns : Nat) : String :=
  let t := ns / 100000
  s!"{t / 10}.{t % 10}"

/-- A ratio with two decimals. -/
def ratioS (a b : Nat) : String :=
  let r := a * 100 / max b 1
  s!"{r / 100}.{if r % 100 < 10 then "0" else ""}{r % 100}"

/-- One measured probe. -/
structure Row where
  /-- The size. -/
  n : Nat
  /-- `t(n)` in ns. -/
  t1 : Nat
  /-- `t(2n)` in ns. -/
  t2 : Nat
  /-- Both inputs accepted. -/
  ok : Bool

/-- Verdict of a pair of timings. -/
def pass (t1 t2 : Nat) : Bool := t2 ≤ ratioMax * max t1 (floorMs * 1000000)

/-- Whether minimum `t` at size `n` exceeds the probe's absolute bound, times `scale`. -/
def Probe.over (p : Probe) (scale n t : Nat) : Bool := (p.capNs n).any fun c => t > c * scale

/-- Calibrates `n`, then measures `n` and `2n` until the pair passes, at most `maxRounds`
times. -/
def measure (p : Probe) (scale : Nat) : IO Row := do
  let mut n := p.n0
  let mut act ← p.setup n
  repeat
    let (t, _) ← minOf act 1
    if t ≥ floorMs * 1250000 || n * 2 > p.maxN then break
    n := n * 2
    act ← p.setup n
  let act2 ← p.setup (2 * n)
  let (a, oka) ← minOf act 3
  let (b, okb) ← minOf act2 3
  let mut r : Row := ⟨n, a, b, oka && okb⟩
  for _ in [1:maxRounds] do
    if pass r.t1 r.t2 && !p.over scale n r.t1 && !p.over scale (2 * n) r.t2 then break
    let (a, oka) ← minOf act 3
    let (b, okb) ← minOf act2 3
    r := ⟨n, min r.t1 a, min r.t2 b, r.ok && oka && okb⟩
  return r

/-- Runs one probe, prints its row; 1 on failure. -/
def runProbe (p : Probe) : IO Nat := do
  let scale ← Adversarial.timeScale
  let r ← measure p scale
  let below := r.t1 < floorMs * 1000000
  let okT := pass r.t1 r.t2
  let okC := !p.over scale r.n r.t1 && !p.over scale (2 * r.n) r.t2
  let status :=
    if !r.ok then "FAIL (entry point refused the input or returned an unexpected shape)"
    else if !okC then s!"FAIL over the absolute bound ({ms ((p.capNs r.n).getD 0 * scale)} ms at n, {ms ((p.capNs (2 * r.n)).getD 0 * scale)} ms at 2n)"
    else if okT then (if below then "ok (below floor)" else "ok")
    else match p.known with
      | some k => s!"WARN known {k}: super-linear"
      | none => "FAIL super-linear"
  let note := match p.known with
    | some k => if r.ok && okT then s!"  NOTE: known {k} probe is within {ratioMax}x at this n (check `n` and 2n series before removing the tag)" else ""
    | none => ""
  IO.println s!"  {p.name} [{p.entry}] n={r.n} t(n)={ms r.t1} ms t(2n)={ms r.t2} ms ratio={ratioS r.t2 r.t1} {status}{note}"
  (← IO.getStdout).flush
  if !r.ok || !okC then return 1
  if okT then return 0
  return if p.known.isSome then 0 else 1

/-! ## Building inputs -/

/-- `f 0 ++ f 1 ++ … ++ f (n-1)`. -/
def gen (n : Nat) (f : Nat → String) : String := Id.run do
  let mut s := ""
  for i in [0:n] do
    s := s ++ f i
  return s

/-- Zero-padded decimal. -/
def pad (w n : Nat) : String :=
  let s := toString n
  String.ofList (List.replicate (w - s.length) '0') ++ s

/-- `N 0 obj … endobj` for object `k`. -/
def objBytes (k : Nat) (body : ByteArray) : ByteArray :=
  s!"{k} 0 obj\n".toUTF8 ++ body ++ "\nendobj\n".toUTF8

/-- A stream object body. -/
def streamBody (dictExtra : String) (data : ByteArray) : ByteArray :=
  s!"<< {dictExtra} /Length {data.size} >>\nstream\n".toUTF8 ++ data ++ "\nendstream".toUTF8

/-- A PDF whose objects `1 …` are `bodies`, with a classic xref table; also the offset of
the `xref` keyword. Root is object 1. -/
def mkPdfX (bodies : Array ByteArray) : ByteArray × Nat := Id.run do
  let mut out := "%PDF-1.7\n".toUTF8
  let mut offs : Array Nat := #[]
  for b in bodies do
    offs := offs.push out.size
    out := out ++ objBytes offs.size b
  let xr := out.size
  let mut x := s!"xref\n0 {bodies.size + 1}\n0000000000 65535 f \n"
  for o in offs do
    x := x ++ s!"{pad 10 o} 00000 n \n"
  x := x ++ s!"trailer\n<< /Size {bodies.size + 1} /Root 1 0 R >>\nstartxref\n{xr}\n%%EOF\n"
  return (out ++ x.toUTF8, xr)

/-- `mkPdfX` without the offset. -/
def mkPdf (bodies : Array ByteArray) : ByteArray := (mkPdfX bodies).1

/-- Big-endian bytes of `v` in `w` bytes. -/
def be (w v : Nat) : ByteArray := Id.run do
  let mut b := ByteArray.empty
  for i in [0:w] do
    b := b.push (UInt8.ofNat ((v >>> (8 * (w - 1 - i))) % 256))
  return b

/-- A PDF with an xref **stream**: `plain` objects `1 …`, then (when `packed` is not empty)
an object stream holding the `packed` bodies, then the xref stream. Root is object 1. -/
def mkPdfXS (plain packed : Array ByteArray) : ByteArray := Id.run do
  let p := plain.size
  let c := packed.size
  let osNum := p + 1
  let firstPacked := p + 2
  let xrNum := if c == 0 then p + 1 else p + c + 2
  let mut offs : Array Nat := #[]
  let mut out := "%PDF-1.7\n".toUTF8
  for b in plain do
    offs := offs.push out.size
    out := out ++ objBytes offs.size b
  let mut ent := be 1 0 ++ be 4 0 ++ be 4 65535
  for o in offs do
    ent := ent ++ be 1 1 ++ be 4 o ++ be 4 0
  if c > 0 then
    let mut hdr := ""
    let mut body := ByteArray.empty
    for i in [0:c] do
      hdr := hdr ++ s!"{firstPacked + i} {body.size} "
      body := body ++ packed[i]?.getD ByteArray.empty ++ " ".toUTF8
    let h := hdr.toUTF8
    ent := ent ++ be 1 1 ++ be 4 out.size ++ be 4 0
    out := out ++ objBytes osNum (streamBody s!"/Type /ObjStm /N {c} /First {h.size}" (h ++ body))
    for i in [0:c] do
      ent := ent ++ be 1 2 ++ be 4 osNum ++ be 4 i
  ent := ent ++ be 1 1 ++ be 4 out.size ++ be 4 0
  let xr := out.size
  out := out ++ objBytes xrNum
    (streamBody s!"/Type /XRef /Size {xrNum + 1} /W [1 4 4] /Root 1 0 R" ent)
  return out ++ s!"startxref\n{xr}\n%%EOF\n".toUTF8

/-- Box of a page wide enough for `n` glyphs in one line. -/
def wideBox : String := "[0 0 100000000 100]"

/-- Box of a page for painting probes. -/
def smallBox : String := "[0 0 200 200]"

/-- The standard one-page document: Helvetica is object 5, `extra` objects follow from 6. -/
def page1 (box content : String) (resources : String := "/Font << /F1 5 0 R >>")
    (catalogExtra : String := "") (pageExtra : String := "") (extra : Array ByteArray := #[]) :
    ByteArray :=
  mkPdf (#[
    s!"<< /Type /Catalog /Pages 2 0 R {catalogExtra} >>".toUTF8,
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>".toUTF8,
    s!"<< /Type /Page /Parent 2 0 R /MediaBox {box} /Contents 4 0 R /Resources << {resources} >> {pageExtra} >>".toUTF8,
    streamBody "" content.toUTF8,
    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>".toUTF8] ++ extra)

/-! ## Probe constructors -/

/-- Opens the bytes with `lim` and reads the page count. -/
def openP (name : String) (n0 maxN : Nat) (mk : Nat → ByteArray) (pages : Nat → Nat := fun _ => 1)
    (lim : Limits := {}) (repaired : Bool := false) (known : Option String := none) : Probe where
  name := name
  entry := "Api.openBytes"
  n0 := n0
  maxN := maxN
  known := known
  setup n := prep (mk n) fun bytes =>
    match Api.openBytes bytes { limits := lim } with
    | .ok d => (d.pageCount == pages n && d.repaired == repaired, d.pageCount + 1)
    | .error _ => (false, 0)

/-- Opens the document once (untimed) and times `act` on it. -/
def onDoc (name entry : String) (n0 maxN : Nat) (mk : Nat → ByteArray)
    (act : Nat → Api.Document → Bool × Nat) (lim : Limits := {}) (known : Option String := none) :
    Probe where
  name := name
  entry := entry
  n0 := n0
  maxN := maxN
  known := known
  setup n := match Api.openBytes (mk n) { limits := lim } with
    | .ok d => prep d (act n)
    | .error _ => pure (pure (false, 0))

/-- Page text: `expect n` glyphs. -/
def textP (name : String) (n0 maxN : Nat) (mk : Nat → ByteArray) (expect : Nat → Nat := id)
    (known : Option String := none) : Probe :=
  onDoc name "Api.pageText" n0 maxN mk (known := known) fun n d =>
    match Api.pageText d 0 with
    | .ok t => (t.glyphs.size == expect n, t.glyphs.size + t.lines.size + 1)
    | .error _ => (false, 0)

/-- Rendering at zoom 1. -/
def renderP (name : String) (n0 maxN : Nat) (mk : Nat → ByteArray) (known : Option String := none)
    -- Render probes measure the renderer's scaling, not the render work allowance (13.4b; that
    -- has its own tests and adversarial files), so the allowance is raised by default: as the
    -- renderer got faster (13.19) the calibration grew `rect-fills` past the default allowance
    -- and `Api.renderPage` correctly answered `limitExceeded .renderWork`.
    (lim : Limits := { renderStepFactor := 1000000 }) : Probe :=
  onDoc name "Api.renderPage" n0 maxN mk (known := known) (lim := lim) fun _ d =>
    match Api.renderPage d 0 1 with
    | .ok img => (img.data.size == 4 * img.w * img.h, img.data.size + 1)
    | .error _ => (false, 0)

/-- Content of a text page: `BT /F1 10 Tf 0 50 Td …body… ET`. -/
def textPage (body : String) (resources : String := "/Font << /F1 5 0 R >>")
    (extra : Array ByteArray := #[]) : ByteArray :=
  page1 wideBox s!"BT /F1 10 Tf 0 50 Td {body} ET" resources (extra := extra)

/-- Content of a painting page. -/
def paintPage (body : String) (resources : String := "") (extra : Array ByteArray := #[]) :
    ByteArray :=
  page1 smallBox body resources (extra := extra)

/-- Grid position of item `i` inside the 200 × 200 page. -/
def gx (i : Nat) : Nat := (i * 7) % 190
/-- Grid position of item `i` inside the 200 × 200 page. -/
def gy (i : Nat) : Nat := (i * 13 / 7) % 190

/-! ## Probes that were linear when measured (2026-11-25) and the wave-1 fixes -/

/-- A catalog with `n` keys and a page tree of `n` kids. -/
def kidsDoc (n : Nat) : ByteArray :=
  mkPdf (#[
    "<< /Type /Catalog /Pages 2 0 R >>".toUTF8,
    s!"<< /Type /Pages /Kids [{gen n fun i => s!"{i + 3} 0 R "}] /Count {n} >>".toUTF8] ++
    (Array.range n).map fun _ =>
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 10 10] >>".toUTF8)

/-- The base document plus `n` incremental revisions rewriting the font object. -/
def revisionsDoc (n : Nat) : ByteArray := Id.run do
  let (base, xr) := mkPdfX #[
    "<< /Type /Catalog /Pages 2 0 R >>".toUTF8,
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>".toUTF8,
    "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 10 10] >>".toUTF8]
  let mut out := base
  let mut prev := xr
  for i in [0:n] do
    let off := out.size
    out := out ++ objBytes 3 s!"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 10 10] /R {i} >>".toUTF8
    let xo := out.size
    out := out ++ s!"xref\n3 1\n{pad 10 off} 00000 n \ntrailer\n<< /Size 4 /Root 1 0 R /Prev {prev} >>\nstartxref\n{xo}\n%%EOF\n".toUTF8
    prev := xo
  return out

/-- The base document plus `n` incremental revisions each adding a new object: revision `i`
adds object `4 + i` with `/Size 5 + i` (task 13.30). Every section lists a new object number,
so a merge that folds each revision into the growing merged list costs `O(n²)` (the case that
exposed the right fold of `mergeTwo` in `mergeChain`, 13.23); `revisionsDoc` rewrites one
object, so its merged list stays at four entries. -/
def revisionsNewDoc (n : Nat) : ByteArray := Id.run do
  let (base, xr) := mkPdfX #[
    "<< /Type /Catalog /Pages 2 0 R >>".toUTF8,
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>".toUTF8,
    "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 10 10] >>".toUTF8]
  let mut out := base
  let mut prev := xr
  for i in [0:n] do
    let off := out.size
    out := out ++ objBytes (4 + i) s!"<< /R {i} >>".toUTF8
    let xo := out.size
    out := out ++ s!"xref\n{4 + i} 1\n{pad 10 off} 00000 n \ntrailer\n<< /Size {5 + i} /Root 1 0 R /Prev {prev} >>\nstartxref\n{xo}\n%%EOF\n".toUTF8
    prev := xo
  return out

/-- The probes measured linear before 13.3 and the two wave-1 fixes (13.1, 13.2). -/
def baseline : List Probe := [
  openP "objects" 2000 1000000 (fun n =>
    page1 smallBox "" (extra := (Array.range n).map fun i => s!"<< /N {i} >>".toUTF8)),
  openP "page-tree-kids" 500 100000 kidsDoc (pages := id),
  textP "tj-ops" 1000 1000000 (fun n => textPage (gen n fun _ => "(a) Tj ")),
  textP "tj-array" 1000 1000000 (fun n => textPage s!"[{gen n fun _ => "(a) -1 "}] TJ"),
  textP "long-string" 1000 4000000 (fun n => textPage s!"({String.ofList (List.replicate n 'a')}) Tj"),
  textP "bdc-emc" 1000 1000000 (fun n => textPage (gen n fun _ => "/Span <</MCID 0>> BDC (a) Tj EMC ")),
  openP "revisions" 100 100000 revisionsDoc (lim := { maxRevisions := 1000000 }),
  openP "revisions-new-objects" 100 100000 revisionsNewDoc (lim := { maxRevisions := 1000000 }),
  onDoc "link-annots" "Api.pageLinks" 256 2048
    (fun n => page1 smallBox "" (pageExtra := s!"/Annots [{gen n fun i => s!"{i + 6} 0 R "}]")
      (extra := (Array.range n).map fun _ =>
        "<< /Type /Annot /Subtype /Link /Rect [0 0 10 10] /Dest [3 0 R /Fit] >>".toUTF8))
    (fun n d => match Api.pageLinks d 0 with
      | .ok ls => (ls.length == n, ls.length + 1)
      | .error _ => (false, 0)),
  renderP "small-paths" 500 1000000 (fun n =>
    paintPage (gen n fun i => s!"{gx i} {gy i} m {gx i + 3} {gy i} l {gx i} {gy i + 3} l f ")),
  renderP "rect-fills" 500 1000000 (fun n =>
    paintPage (gen n fun i => s!"{gx i} {gy i} 5 5 re f ")),
  renderP "strokes" 500 1000000 (fun n =>
    paintPage (gen n fun i => s!"{gx i} {gy i} m {gx i + 5} {gy i + 5} l S ")),
  renderP "bezier-strokes" 500 1000000 (fun n =>
    paintPage (gen n fun i => s!"{gx i} {gy i} m {gx i + 2} {gy i + 5} {gx i + 5} {gy i + 5} {gx i + 6} {gy i} c S ")),
  -- 13.4b: these two probes exceed the render work allowance at the larger sizes (that is what
  -- the allowance is for: `Api.renderPage` then answers `limitExceeded .renderWork` in bounded
  -- time); the allowance is raised here so that the probes still measure the scaling of the
  -- renderer itself.
  renderP "clipped-fills" 500 1000000 (fun n =>
    paintPage (gen n fun i => s!"q {gx i} {gy i} 10 10 re W n 0 0 200 200 re f Q "))
    (lim := { renderStepFactor := 1000000 }),
  renderP "stacked-clips" 200 1000000 (fun n =>
    paintPage (s!"q " ++ gen n (fun i => s!"{i % 50} 0 200 200 re W n ") ++ "0 0 200 200 re f Q"))
    (lim := { renderStepFactor := 1000000 }),
  -- 13.1: one path of n segments (quadratic before wave 1)
  renderP "one-path-segments" 500 60000 (fun n =>
    paintPage (s!"0 0 m " ++ gen n (fun i => s!"{gx i} {gy i} l ") ++ "S")),
  -- 13.2: a dictionary of n keys (quadratic before wave 1)
  openP "dict-keys" 1000 1000000 (fun n =>
    page1 smallBox "" (catalogExtra := gen n fun i => s!"/K{i} {i} ")),
  textP "inline-dict-keys" 1000 1000000 (fun n =>
    page1 wideBox s!"BT /F1 10 Tf 0 50 Td (a) Tj ET q BI /W 1 /H 1 /BPC 8 /CS /G {gen n fun i => s!"/K{i} {i} "} ID \x00 EI Q")
    (expect := fun _ => 1) ]

/-! ## Probes added by 13.3 (`not yet probed`) -/

/-- Resources of `n` entries in category `cat`, entry `i` being `entry i`. -/
def resDict (cat : String) (n : Nat) (entry : Nat → String) : String :=
  s!"/{cat} << {gen n fun i => s!"/R{i} {entry i} "}>>"

/-- `n` distinct objects `Helvetica`, numbered from 6. -/
def fontObjs (n : Nat) : Array ByteArray :=
  (Array.range n).map fun _ => "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>".toUTF8

/-- Unused objects `<< /N i >>`. -/
def unusedBodies (n : Nat) : Array ByteArray :=
  (Array.range n).map fun i => s!"<< /N {i} >>".toUTF8

/-- The three objects every one-page xref-stream document starts with. -/
def head3 (pageExtra : String := "") : Array ByteArray := #[
  "<< /Type /Catalog /Pages 2 0 R >>".toUTF8,
  "<< /Type /Pages /Kids [3 0 R] /Count 1 >>".toUTF8,
  s!"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 10 10] {pageExtra} >>".toUTF8]

/-- `n` unused objects described by an xref stream (no object stream). -/
def xrefStmDoc (n : Nat) : ByteArray := mkPdfXS (head3 ++ unusedBodies n) #[]

/-- `n` unused objects inside an object stream. -/
def objStmDoc (n : Nat) : ByteArray := mkPdfXS head3 (unusedBodies n)

/-- `n` link annotations inside an object stream, each fetched by `pageLinks`. -/
def objStmLinksDoc (n : Nat) : ByteArray :=
  mkPdfXS (head3 (s!"/Annots [{gen n fun i => s!"{i + 5} 0 R "}]"))
    ((Array.range n).map fun _ =>
      "<< /Type /Annot /Subtype /Link /Rect [0 0 10 10] /Dest [3 0 R /Fit] >>".toUTF8)

/-- The outline of `n` flat items. -/
def outlineDoc (n : Nat) : ByteArray :=
  page1 smallBox "" (catalogExtra := "/Outlines 6 0 R") (extra :=
    #[s!"<< /Type /Outlines /First 7 0 R /Last {n + 6} 0 R /Count {n} >>".toUTF8] ++
    (Array.range n).map fun i =>
      s!"<< /Title (Item {i}) /Parent 6 0 R {if i > 0 then s!"/Prev {i + 6} 0 R " else ""}{if i + 1 < n then s!"/Next {i + 8} 0 R " else ""}/Dest [3 0 R /Fit] >>".toUTF8)

/-- A broken file (no xref, no trailer) of `n` objects, to run the repair scan. -/
def repairDoc (n : Nat) : ByteArray := Id.run do
  let mut s := "%PDF-1.7\n"
  s := s ++ "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n"
  s := s ++ "2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n"
  s := s ++ "3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 10 10] >>\nendobj\n"
  for i in [0:n] do
    s := s ++ s!"{i + 4} 0 obj\n<< /N {i} >>\nendobj\n"
  return s.toUTF8

/-- `n` highlight marks on page 0 for the writer. -/
def marksOf (n : Nat) : List Write.Annots.Mark :=
  (List.range n).map fun i =>
    let x : Rat := gx i
    let y : Rat := gy i
    { page := 0, kind := .highlight, quads := [Write.Annots.Quad.ofBox x y (x + 10) (y + 10)],
      rect := ⟨x, y, x + 10, y + 10⟩, color := (1, 1, 0), id := i + 1,
      date := "D:20260101000000Z" }

/-- The text of a page of `n` glyphs "abab…" (untimed). -/
def abPage (n : Nat) : Except Api.Error Text.PageText := do
  let doc := textPage s!"({String.ofList ((List.range n).map fun i => if i % 2 == 0 then 'a' else 'b')}) Tj"
  let d ← Api.openBytes doc
  Api.pageTextCore d 0

/-- The cells of the reading order of a page of `n` glyphs (the first half of
`PageIndex.ofText`). -/
def searchCellsP (known : Option String := none) : Probe where
  name := "search-cells"
  entry := "Select.cellsOf + cellsHidden"
  n0 := 1000
  maxN := 2000000
  known := known
  setup n := match abPage n with
    | .error _ => pure (pure (false, 0))
    | .ok pt => prep pt fun pt =>
        let cs := Shell.App.Select.cellsOf {} pt.lines
        let hs := Shell.App.Select.cellsHidden {} pt.lines
        (cs.size == n && hs.size == n, cs.size + hs.size + 1)

open LeanPdf.Shell.App.Select in
/-- `n` synthetic cells "a", "b", … (untimed). -/
def synthCells (n : Nat) : Array Cell :=
  (Array.range n).map fun i => { text := if i % 2 == 0 then "a" else "b", sep := "", box := default, line := 0 }

open LeanPdf.Shell.App.Select in
/-- The normalised search text of `n` cells (the second half of `PageIndex.ofText`; task 13.27,
fixed on this branch by 29.4d). -/
def searchNormP : Probe where
  name := "search-normalize"
  entry := "Select.normChars"
  n0 := 1000
  maxN := 4000000
  setup n := prep (synthCells n) fun cs =>
    let hay := normChars cs
    (hay.size == n, hay.size + 1)

open LeanPdf.Shell.App.Select in
/-- The hits of two queries ("ab", "a") in a page index of `n` characters "abab…". -/
def searchHitsP (known : Option String := none) : Probe where
  name := "search-hits"
  entry := "Select.PageIndex.hits"
  n0 := 1000
  maxN := 4000000
  known := known
  setup n :=
    let hay : Array (Char × Nat) := (Array.range n).map fun i => (if i % 2 == 0 then 'a' else 'b', i)
    prep ({ cells := #[], hay, lineDirs := #[] } : PageIndex) fun ix =>
      let h1 := ix.hits (normQuery "ab")
      let h2 := ix.hits (normQuery "a")
      (h1.size == n / 2 && h2.size == (n + 1) / 2, h1.size + h2.size + 1)

/-- A list of `n` numbers through the worker protocol's list codec. -/
def workerP : Probe where
  name := "worker-list-decode"
  entry := "Protocol.decodeBody (Codec.list nat)"
  n0 := 1000
  maxN := 4000000
  setup n :=
    let c := Shell.Worker.Protocol.Codec.list Shell.Worker.Protocol.Codec.nat
      Shell.Worker.Protocol.Codec.nat_ne
    let xs := (List.range n).map fun i => i * 1000
    prep (c.enc xs) fun b =>
      match Shell.Worker.Protocol.decodeBody c b with
      | .ok ys => (ys.length == n, ys.length + 1)
      | .error _ => (false, 0)

/-- The probes of this task. -/
def newProbes : List Probe := [
  textP "font-lookups" 200 100000 (fun n =>
    textPage (gen n fun i => s!"/R{i} 10 Tf (a) Tj ") (resources := resDict "Font" n fun _ => "5 0 R"))
    (expect := id),
  renderP "xobject-lookups" 200 100000 (fun n =>
    paintPage (gen n fun i => s!"/R{i} Do ")
      (resources := resDict "XObject" n fun _ => "6 0 R")
      (extra := #[streamBody "/Type /XObject /Subtype /Form /BBox [0 0 1 1]" "0 0 1 1 re f".toUTF8])),
  renderP "extgstate-lookups" 200 100000 (fun n =>
    paintPage (gen n fun i => s!"/R{i} gs 0 0 5 5 re f ")
      (resources := resDict "ExtGState" n fun _ => "<< /CA 0.5 >>")),
  renderP "colorspace-lookups" 200 100000 (fun n =>
    paintPage (gen n fun i => s!"/R{i} cs 0.5 sc 0 0 5 5 re f ")
      (resources := resDict "ColorSpace" n fun _ => "[/CalGray << /WhitePoint [0.95 1 1.09] >>]")),
  textP "distinct-fonts" 100 20000 (fun n =>
    textPage (gen n fun i => s!"/R{i} 10 Tf (a) Tj ")
      (resources := resDict "Font" n fun i => s!"{i + 6} 0 R") (extra := fontObjs n))
    (expect := id),
  openP "objstm-members" 200 1000000 objStmDoc,
  onDoc "objstm-fetch" "Api.pageLinks" 256 2048 objStmLinksDoc fun n d =>
    match Api.pageLinks d 0 with
    | .ok ls => (ls.length == n, ls.length + 1)
    | .error _ => (false, 0),
  openP "xref-stream-entries" 500 2000000 xrefStmDoc,
  onDoc "outline-items" "Api.outline" 500 100000 outlineDoc fun n d =>
    let o := Api.outline d
    (o.length == n, o.length + 1),
  onDoc "dests-names" "Api.pageLinks" 256 2048
    (fun n => page1 smallBox "" (pageExtra := s!"/Annots [{gen n fun i => s!"{i + 6} 0 R "}]")
      (catalogExtra := s!"/Dests << {gen n fun i => s!"/N{i} [3 0 R /Fit] "}>>")
      (extra := (Array.range n).map fun i =>
        s!"<< /Type /Annot /Subtype /Link /Rect [0 0 10 10] /Dest /N{i} >>".toUTF8))
    (fun n d => match Api.pageLinks d 0 with
      | .ok ls => (ls.length == n, ls.length + 1)
      | .error _ => (false, 0)),
  -- 13.31: n links to string-named destinations of a flat `/Names /Dests` tree (one
  -- lookup each; `Nav.pageLinks` shares one name-tree node cache between them)
  onDoc "dests-name-tree" "Nav.pageLinks" 256 65536
    (fun n => page1 smallBox "" (pageExtra := s!"/Annots [{gen n fun i => s!"{i + 7} 0 R "}]")
      (catalogExtra := "/Names << /Dests 6 0 R >>")
      (extra := #[s!"<< /Names [{gen n fun i => s!"(N{i}) [3 0 R /Fit] "}] >>".toUTF8] ++
        (Array.range n).map fun i =>
          s!"<< /Type /Annot /Subtype /Link /Rect [0 0 10 10] /Dest (N{i}) >>".toUTF8))
    (fun n d =>
      if h : 0 < d.doc.pages.size then
        let ls := Doc.Nav.pageLinks d.doc d.limits ⟨0, h⟩
        let found := ls.filter fun l => match l.target with
          | .dest _ => true
          | _ => false
        (ls.length == n && found.length == n, ls.length + found.length + 1)
      else (false, 0)),
  searchCellsP, searchNormP, searchHitsP,
  renderP "inline-images" 200 100000 (fun n =>
    paintPage (gen n fun i => s!"q 5 0 0 5 {gx i} {gy i} cm BI /W 1 /H 1 /BPC 8 /CS /G ID \x00 EI Q ")),
  renderP "path-under-full-q-stack" 500 60000 (fun n =>
    paintPage (gen 255 (fun _ => "q ") ++ "0 0 m " ++ gen n (fun i => s!"{gx i} {gy i} l ") ++ "f")),
  onDoc "write-marks" "Annots.writeMarks" 32 4096 (fun _ => page1 smallBox "")
    (fun n d => match Write.Annots.writeMarks d.limits d.doc (marksOf n) with
      | .ok b => (b.size > 0, b.size)
      | .error _ => (false, 0)),
  openP "repair-scan" 1000 1000000 repairDoc (repaired := true),
  workerP ]

/-! ## Probes added by 13.33 -/

/-- `n` link annotations (objects `7 …`) on one page, link `i` naming string destination
`(N{i})` of a flat `/Names /Dests` tree (object 6) of `n` entries. -/
def nameTreeLinksDoc (n : Nat) : ByteArray :=
  page1 smallBox "" (pageExtra := s!"/Annots [{gen n fun i => s!"{i + 7} 0 R "}]")
    (catalogExtra := "/Names << /Dests 6 0 R >>")
    (extra := #[s!"<< /Names [{gen n fun i => s!"(N{i}) [3 0 R /Fit] "}] >>".toUTF8] ++
      (Array.range n).map fun i =>
        s!"<< /Type /Annot /Subtype /Link /Rect [0 0 10 10] /Dest (N{i}) >>".toUTF8)

/-- A flat outline of `n` items (objects `8 …`, outline root 7), item `i` naming string
destination `(N{i})` of a flat `/Names /Dests` tree (object 6) of `n` entries. -/
def nameTreeOutlineDoc (n : Nat) : ByteArray :=
  page1 smallBox "" (catalogExtra := "/Names << /Dests 6 0 R >> /Outlines 7 0 R") (extra :=
    #[s!"<< /Names [{gen n fun i => s!"(N{i}) [3 0 R /Fit] "}] >>".toUTF8,
      s!"<< /Type /Outlines /First 8 0 R /Last {n + 7} 0 R /Count {n} >>".toUTF8] ++
    (Array.range n).map fun i =>
      s!"<< /Title (Item {i}) /Parent 7 0 R {if i + 1 < n then s!"/Next {i + 9} 0 R " else ""}/Dest (N{i}) >>".toUTF8)

/-- `n` pages and `n` page-label ranges: range `i` starts at page `i` with prefix `p{i}-`, so
page `i` is labelled `p{i}-1`. -/
def labelsDoc (n : Nat) : ByteArray :=
  mkPdf (#[
    s!"<< /Type /Catalog /Pages 2 0 R /PageLabels << /Nums [{gen n fun i => s!"{i} << /S /D /P (p{i}-) >> "}] >> >>".toUTF8,
    s!"<< /Type /Pages /Kids [{gen n fun i => s!"{i + 3} 0 R "}] /Count {n} >>".toUTF8] ++
    (Array.range n).map fun _ =>
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 10 10] >>".toUTF8)

/-- Whether every link of page 0 leads to a page. -/
def allDests (ls : List Api.Link) : Bool :=
  ls.all fun l => match l.target with
    | .page _ _ => true
    | _ => false

/-- The probes of task 13.33: the remaining per-call lookups. -/
def probes1333 : List Probe := [
  -- (e) n links to string-named destinations of a flat name tree, through the public API
  -- (`Api.pageAnnotations` shares one name-tree node cache between the page's annotations)
  onDoc "api-links-name-tree" "Api.pageLinks" 256 2048 nameTreeLinksDoc fun n d =>
    match Api.pageLinks d 0 with
    | .ok ls => (ls.length == n && allDests ls, ls.length + 1)
    | .error _ => (false, 0),
  -- (e) a flat outline of n items naming string destinations of a flat name tree
  onDoc "outline-name-tree" "Api.outline" 256 65536 nameTreeOutlineDoc fun n d =>
    let o := Api.outline d
    let found := o.filter fun it => match it.target with
      | .page _ _ => true
      | _ => false
    (o.length == n && found.length == n, o.length + found.length + 1),
  -- (f) the label of every page of n pages with n label ranges (`pageInfo` per page; the
  -- document's label index walks the tree once and finds every range in one sweep)
  onDoc "page-labels" "Api.pageInfo (every page)" 256 65536 labelsDoc fun n d =>
    let ls := (List.range n).filterMap fun i => match Api.pageInfo d i with
      | .ok inf => some inf.label
      | .error _ => none
    (ls.length == n && ls.getLast? == some s!"p{n - 1}-1",
      ls.foldl (fun a l => a + l.length) 1),
  -- (b) a category dictionary given by reference (`/Font 6 0 R`, `/ExtGState 6 0 R`): one
  -- lookup per operator into a dictionary of n entries
  textP "font-lookups-indirect" 200 100000 (fun n =>
    textPage (gen n fun i => s!"/R{i} 10 Tf (a) Tj ") (resources := "/Font 6 0 R")
      (extra := #[s!"<< {gen n fun i => s!"/R{i} 5 0 R "}>>".toUTF8]))
    (expect := id),
  renderP "extgstate-lookups-indirect" 200 100000 (fun n =>
    paintPage (gen n fun i => s!"/R{i} gs 0 0 5 5 re f ") (resources := "/ExtGState 6 0 R")
      (extra := #[s!"<< {gen n fun i => s!"/R{i} << /CA 0.5 >> "}>>".toUTF8])) ]

/-! ## Probe added by 13.39 -/

/-- `v` as 8 hex digits. -/
def hex8 (v : Nat) : String :=
  let s := String.ofList (Nat.toDigits 16 (v % 4294967296))
  String.ofList (List.replicate (8 - s.length) '0') ++ s

/-- A ToUnicode CMap of `n` entries over 4-byte codes: entry `i` covers code `4i` (every fourth
entry a `bfchar`, the others a two-code `bfrange`), and `n` codes, one in each entry in a
scattered order. -/
def cmapOf (n : Nat) : ByteArray × List UInt8 :=
  let body := gen n fun i =>
    if i % 4 == 0 then s!"1 beginbfchar <{hex8 (4 * i)}> <0041> endbfchar\n"
    else s!"1 beginbfrange <{hex8 (4 * i)}> <{hex8 (4 * i + 1)}> <0042> endbfrange\n"
  let cm := "1 begincodespacerange <00000000> <FFFFFFFF> endcodespacerange\n" ++ body
  let codes := (List.range n).flatMap fun j => (be 4 (4 * (j * 7919 % n))).toList
  (cm.toUTF8, codes)

/-- The probe of task 13.39 (fuzz findings F2, F3): a ToUnicode CMap of `n` entries parsed
(`CMap.parse`, which was quadratic in the entries) and `n` codes decoded with it
(`CMap.decode`, which scanned every `bfrange` per code). `n` codes of 4 bytes are also `n`
codespace tests. Every code must be mapped. -/
def cmapEntriesP : Probe where
  name := "cmap-entries"
  entry := "CMap.parse + CMap.decode"
  n0 := 1000
  maxN := 65536
  setup n :=
    let (bytes, codes) := cmapOf n
    prep (bytes, codes) fun (bytes, codes) =>
      let m := Font.CMap.parse bytes
      let d := m.decode codes
      let mapped := d.foldl (fun k (_, t) => if t.isSome then k + 1 else k) 0
      (d.length == n && mapped == n && !m.truncated, mapped + m.ranges.length + 1)

/-! ## Probe added by 13.47 -/

/-- The probe of task 13.47 (fuzz finding F6): `n` unterminated literal strings `(` through every
lexer caller that resumes after a lexer error. Each one used to be scanned to the end of the
input: `CMap.tokenize` (resumes one byte later; the F6 shape ` stream(UNI_PA` and `n` nested `(`
closed by one `)`), `Content.Ops.tokenize` (a failed inline image dictionary resumes after `EI`:
a key, and an array value, that start an unterminated string) and the `objects` view's header
scan (`Objects.discover`, which skips one byte). -/
def unterminatedP : Probe where
  name := "unterminated-literals"
  entry := "CMap.tokenize, Ops.tokenize, Objects.discover"
  n0 := 1000
  maxN := 1000000
  setup n :=
    let f6 := ("begincmap 1 beginbfchar" ++ gen n fun _ => " stream(UNI_PA").toUTF8
    let nested := ("begincmap " ++ gen n (fun _ => "(") ++ ")").toUTF8
    let bi := (gen n fun i => if i % 2 == 0 then "BI ( EI\n" else "BI /K [ ( EI\n").toUTF8
    let opens := (gen n fun _ => "(").toUTF8
    prep (f6, nested, bi, opens) fun (f6, nested, bi, opens) =>
      let t1 := (Font.CMap.tokenize f6).length
      let t2 := (Font.CMap.tokenize nested).length
      let r := Content.Ops.tokenize {} bi
      let d := (Shell.Views.Objects.discover {} opens).size
      (t1 == 2 * n + 3 && t2 == 2 && r.ops.size == 0 && r.warnings == n && d == 0,
        t1 + t2 + r.warnings + d + 1)

/-- The probe of task 29.4d (found by the long fuzz profile of 29.4b): `n` hex strings `<` that are
never closed, through the same three callers. -/
def unclosedHexP : Probe where
  name := "unclosed-hex"
  entry := "CMap.tokenize, Ops.tokenize, Objects.discover"
  n0 := 1000
  maxN := 1000000
  setup n :=
    let opens := (gen n fun _ => "< ").toUTF8
    let cmap := ("begincmap " ++ gen n fun _ => "< ").toUTF8
    prep (cmap, opens) fun (cmap, opens) =>
      let t := (Font.CMap.tokenize cmap).length
      let r := Content.Ops.tokenize {} opens
      let d := (Shell.Views.Objects.discover {} opens).size
      (t == 1 && r.ops.size == 0 && r.warnings > 0 && d == 0, t + r.warnings + d + 1)

/-! ## Probes added by 13.48 -/

/-- The first probe of task 13.48: one `bfchar` block mapping the same code `n` times (the last
copy to a different text), parsed (`CMap.parse`, whose `Array.qsort` table build was quadratic
in equal keys) and the code decoded. The last copy must win, in a one-entry table. -/
def cmapDuplicatesP : Probe where
  name := "cmap-duplicates"
  entry := "CMap.parse + CMap.decode"
  n0 := 1000
  maxN := 65536
  setup n :=
    let body := s!"{n} beginbfchar\n" ++ gen (n - 1) (fun _ => "<0041> <0042>\n") ++
      "<0041> <0043>\nendbfchar\n"
    prep body.toUTF8 fun bytes =>
      let m := Font.CMap.parse bytes
      let d := m.decode [0, 0x41]
      (d == [([0, 0x41], some "C")] && m.table.size == 1 && m.chars.length == n && !m.truncated,
        m.chars.length + m.table.size)

/-- The second probe of task 13.48 (found by 13.47, the fuzz recipe `sections`): `n` identical
one-entry `bfchar` sections after a ToUnicode preamble, parsed and the whole input decoded with
the result, as the `fonts`/`cmap` fuzz entry point does. -/
def cmapSectionsP : Probe where
  name := "cmap-sections"
  entry := "CMap.parse + CMap.decode"
  n0 := 1000
  maxN := 65536
  setup n :=
    let pre := "/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n\
      /CMapType 2 def\n1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange\n"
    let post := "endcmap\nCMapName currentdict /CMap defineresource pop\nend\nend\n"
    let bytes := (pre ++ gen n (fun _ => "1 beginbfchar <01> <41> endbfchar\n") ++ post).toUTF8
    prep bytes fun bytes =>
      let m := Font.CMap.parse bytes
      let d := m.decode bytes.toList
      (m.lookup [1] == some "A" && m.table.size == 1 && m.chars.length == n && !m.truncated &&
        d.length * 2 ≥ bytes.size, d.length + m.chars.length)

/-! ## Probes added by 13.52

Memory (not timed here; measured with `/usr/bin/time -v` on a scratch driver): the literal-end
table of 13.47 held one `Nat` per input byte in a growing `Array`, and the first unterminated
string, lexed with `next` before the table is armed, built the decoded list of every byte to the
end of the input. 64 MiB of `(` through `CMap.tokenize` (and through `Objects.discover`) peaked
at 3.2 GB resident. Task 13.52 packs the table into 32-bit words in a `ByteArray` allocated once
(`Lex.rd32`/`Lex.wr32`) and answers that first string with an allocation-free scan
(`Lex.nextU`): 341 MB (input 64 MiB + table 256 MiB); at the 256 MiB stream limit the table is
1 GiB. -/

/-- The first probe of task 13.52: malformed numbers. A run of `n` `+` ended by `5` (the run's
last suffix `+5` is a number) and a run `1.2.3.3…` of `2n + 3` bytes (only its suffix `3.3` is a
number) through `CMap.tokenize` and the `objects` view's header scan, which resumed one byte after
each `badNumber` and so re-read the rest of the run once per byte. The CMap tokenizer charges one
token per skipped position, so `3 × 2n` stays below `maxTokens`. -/
def badRunsP : Probe where
  name := "bad-number-runs"
  entry := "CMap.tokenize, Objects.discover"
  n0 := 1000
  maxN := 131072
  setup n :=
    let b := ("begincmap " ++ gen n (fun _ => "+") ++ "5 1.2" ++ gen n (fun _ => ".3") ++
      " endcmap").toUTF8
    prep b fun b =>
      let t := Font.CMap.tokenize b
      let d := (Shell.Views.Objects.discover {} b).size
      (t.length == 4 && t[1]? == some (.int 5) && d == 0, t.length + d + 1)

/-- The second probe of task 13.52: `n` failed object headers `1 0 obj (` through the `objects`
view. Each failed parse scanned the unterminated string to the end of the input (twice: the parse
and the resume check); once armed, the scan parses with the literal-end table. -/
def failedHeadersP : Probe where
  name := "failed-headers"
  entry := "Objects.discover"
  n0 := 1000
  maxN := 1000000
  setup n :=
    prep (gen n fun _ => "1 0 obj (").toUTF8 fun b =>
      let d := Shell.Views.Objects.discover {} b
      let errs := d.foldl (fun k f => match f.outcome with | .err _ => k + 1 | .ok _ => k) 0
      (d.size == n && errs == n, d.size + errs)

/-! ## Notes and probes added by 13.56

Memory (not timed here; peak resident set from `/usr/bin/time -v` on compiled binaries, never
through `lake env`, which reports Lake's own memory):

* **Unterminated literal string on the ordinary parser path.** `ObjParse.parseObject` and
  `Content.Ops.tokenize` on `(` followed by 256 MiB without `)`: 6.58 GB before (the lexer's
  `next` built the decoded list of every byte to the end of the input, about 25 bytes of heap per
  input byte), 277 MB after (the input itself plus the runtime): the `@[csimp]` lemmas
  `Lex.next_eq_nextU` / `Lex.tokenAt_eq_tokenAtU` make every compiled caller run the
  allocation-free scan of 13.52. `Api.openBytes` on a file whose only object is such a string,
  64 MiB: 1.67 GB before, 80 MB after.
* **One huge subpath stroked** (`SRC/TEST/adversarial/long-stroke.pdf`, 1,000,000 `l` segments, one
  `S`; `inspect raster`): 478 MB / 0.71 s before (the subpath was flattened and given all its
  chords before its first edge was charged), 218 MB / 0.52 s after, the same as the fill of that
  path (`long-path.pdf`, 218 MB): `Stroke.streamS` strokes each chord as the path is walked
  (`Stroke.strokeDPathC_eq_strokeDPathS`). Dashed paths still collect their chords first (they
  need the dash estimate of every subpath).
* **The same path stroked with a shading or a tiling pattern**: 750 MB / 1.0 s before (the whole
  outline was built before its fill was measured), 219 MB / 0.52 s after: `Shading.renderPatternStroke`
  and `Tiling.renderTilingStroke` build the outline against the room (`Clip.strokeFillR`).

The probes below check that both strokes stay linear in time. -/

/-- An axial shading pattern (object 6 of `page1`). -/
def axialPattern : ByteArray :=
  ("<< /PatternType 2 /Shading << /ShadingType 2 /ColorSpace /DeviceRGB /Coords [0 0 200 0] " ++
    "/Function << /FunctionType 2 /Domain [0 1] /C0 [1 0 0] /C1 [0 0 1] /N 1 >> >> >>").toUTF8

/-- The probes of task 13.56: one subpath of `n` segments stroked once, with a colour and with a
shading pattern (streamed chord by chord, the outline built against the room). -/
def probes1356 : List Probe := [
  renderP "long-subpath-stroke" 500 1000000 (fun n =>
    paintPage ("0 0 1 RG 5 5 m " ++ gen n (fun i => s!"{gx i} {gy i} l ") ++ "S")),
  renderP "pattern-stroke" 500 1000000 (fun n =>
    paintPage ("/Pattern CS /P0 SCN 5 5 m " ++ gen n (fun i => s!"{gx i} {gy i} l ") ++ "S")
      "/Pattern << /P0 6 0 R >>" (extra := #[axialPattern]))]

/-! ## Probe added by 13.35

A tiling pattern cell whose `/XObject` category is given by reference (`/XObject 7 0 R`, a
dictionary of `n` entries): the cell runs `n` `Do` operators, one lookup each. Cells,
Type 3 charprocs and annotation appearances now run in frames built by `Frame.mkC`, so the
category is resolved and indexed once per cell instead of once per lookup. -/

/-- The tiling pattern of `patternCellP` (object 6 of `page1`): a 10 × 10 cell drawing
`/R{i} Do` for every `i < n`, its `/XObject` category the dictionary object 7. -/
def xobjCellPattern (n : Nat) : ByteArray :=
  streamBody ("/PatternType 1 /PaintType 1 /TilingType 1 /BBox [0 0 10 10] /XStep 10 " ++
      "/YStep 10 /Resources << /XObject 7 0 R >>")
    (gen n fun i => s!"/R{i} Do ").toUTF8

/-- `n` lookups into an indirect `/XObject` category from inside a tiling pattern cell. -/
def patternCellP : Probe :=
  renderP "pattern-cell-xobject-indirect" 200 50000 fun n =>
    paintPage "/Pattern cs /P0 scn 0 0 200 200 re f" "/Pattern << /P0 6 0 R >>"
      (extra := #[xobjCellPattern n, s!"<< {gen n fun i => s!"/R{i} 8 0 R "}>>".toUTF8,
        streamBody "/Type /XObject /Subtype /Form /BBox [0 0 1 1]" "0 0 1 1 re f".toUTF8])

/-! ## Probe added by 13.61

One number token of `n` digits (`0.777…7`). Before task 13.61 the lexer built its mantissa digit
by digit (`O(n²)`: `inspect pages` 3.6 s at 100k digits, 66 s at 400k); now a number run longer
than `maxNumberLen` bytes is a `badNumber` after at most `maxNumberLen + 1` bytes of it
(`Lex.tokenOfF`), and a caller that resumes after the error jumps over the run's too-long
suffixes at once (`Lex.badEnd`). -/

/-- The probe of task 13.61: an `n`-digit number in a page's `/CropBox` (`Api.openBytes`
refuses the document with the lexer error; the `objects` view's scan reports the one failed
object), as a content stream operand (`Ops.tokenize`: one warning, the three operators kept) and
in a CMap program (`CMap.tokenize`: the run's last `maxNumberLen` digits are a number; one token
of fuel is charged per skipped position, so `2n` stays below `CMap.maxTokens`). -/
def longNumberP : Probe where
  name := "long-number"
  entry := "Api.openBytes, Objects.discover, Ops.tokenize, CMap.tokenize"
  n0 := 20000
  maxN := 400000
  setup n :=
    let num := "0." ++ String.ofList (List.replicate n '7')
    let doc := page1 "[0 0 612 792]" "q 10 10 m Q" (pageExtra := s!"/CropBox [0 0 612 {num}]")
    let content := s!"q {num} 10 m Q".toUTF8
    let cmap := s!"begincmap {num} endcmap".toUTF8
    let tail := String.ofList (List.replicate maxNumberLen '7')
    prep (doc, content, cmap) fun (doc, content, cmap) =>
      let refused := match Api.openBytes doc {} with
        | .error (.pdf (.malformed _ _)) => true
        | _ => false
      let ds := Shell.Views.Objects.discover {} doc
      let errs := ds.foldl (fun k f => match f.outcome with | .err _ => k + 1 | .ok _ => k) 0
      let r := Content.Ops.tokenize {} content
      let t := Font.CMap.tokenize cmap
      (refused && ds.size == 5 && errs == 1 && r.ops.size == 3 && r.warnings == 1 &&
          t.length == 3 && t[1]? == some (.int tail.toNat!),
        ds.size + errs + r.ops.size + t.length)

/-! ## Probe added by 13.58

**A long dashed stroke.** A dashed path used to be flattened whole and given every chord before
its first edge was charged (the dash budget needs every subpath's length estimate). Memory (peak
resident set of `inspect FILE raster`, binaries run directly) on the `long-stroke.pdf` zig-zag
(1,000,000 `l` segments) with a dash: `[2000 1000] 0 d` (dash walk, estimate 92,224 steps)
459 MB / 1.03 s before, 219 MB / 1.39 s after; `[3 2] 0 d` (estimate above `maxDashSteps`, stroked
solid) 478 MB / 0.92 s before, 219 MB / 0.90 s after. `Stroke.strokeDPathS` (run for
`strokeDPathC` by its `@[csimp]` lemma) sums the estimates in a first pass without storing chords
(`lenScan`) and walks the dashes chord by chord (`streamD`); the price is computing each chord's
geometry three times. The probe checks that the streamed dash walk stays linear: one subpath of
`n` segments (about 15.4 units each) dashed `[600 200]`, so its estimate (about `n / 26` steps,
77,000 at `n` = 2,000,000) stays within `maxDashSteps` and the walk runs at every size. -/

/-- The probe of task 13.58: one subpath of `n` segments stroked dashed (streamed dash walk). -/
def probes1358 : List Probe := [
  renderP "long-dashed-stroke" 500 1000000 (fun n =>
    paintPage ("0 0 1 RG [600 200] 0 d 5 5 m " ++ gen n (fun i => s!"{gx i} {gy i} l ") ++ "S"))]

/-! ## Probe added by 13.60

**The writer on pages in an object stream.** The writer's planning fetched each page through the
file's plain fetch (`OpenDoc.getObject`), which decodes the page's object stream at every call:
`writeMarks` with 16,000 marks over the 7,500 pages of `SRC/TEST/adversarial/objstm-pages.pdf`
took 34 s (one container decode per page). The probe: `n` pages, the page tree and all pages
in one object stream (the catalog, object 1, is a plain object; the page tree is object 3,
pages `4 … n + 3`), one highlight on each page, so `writeMarks` plans `n` pages. -/

/-- `n` pages in one object stream (catalog plain, page tree and pages packed). -/
def objStmPagesDoc (n : Nat) : ByteArray :=
  mkPdfXS #["<< /Type /Catalog /Pages 3 0 R >>".toUTF8]
    (#[s!"<< /Type /Pages /MediaBox [0 0 200 200] /Count {n} /Kids [{gen n fun i => s!"{i + 4} 0 R "}] >>".toUTF8] ++
      (Array.range n).map fun _ => "<< /Type /Page /Parent 3 0 R >>".toUTF8)

/-- One highlight on each of the pages `0 … n - 1`. -/
def marksPerPage (n : Nat) : List Write.Annots.Mark :=
  (List.range n).map fun i =>
    { page := i, kind := .highlight, quads := [Write.Annots.Quad.ofBox 10 10 20 20],
      rect := ⟨10, 10, 20, 20⟩, color := (1, 1, 0), id := i + 1, date := "D:20260101000000Z" }

/-- The probe of task 13.60: `writeMarks` with one mark on each of `n` pages held in one object
stream. -/
def writeMarksObjStmP : Probe :=
  onDoc "write-marks-objstm" "Annots.writeMarks" 256 65536 objStmPagesDoc fun n d =>
    if d.doc.pages.size == n then
      match Write.Annots.writeMarks d.limits d.doc (marksPerPage n) with
      | .ok b => (b.size > 0, b.size)
      | .error _ => (false, 0)
    else (false, 0)

/-! ## Probe added by 13.64

One keyword and one name of `n` bytes. Before task 13.64 the lexer built a `List UInt8` of the
whole run (about 24 bytes of heap per input byte; peak resident set of `inspect FILE pages` on a
64 MiB keyword or name in a page dictionary 1.67 GB). Now a keyword longer than `maxKeywordLen`
or a name whose run is longer than `maxNameLen` bytes is a `badNumber` after at most 256 bytes of
it (`Lex.tokenOfF`, `Lex.regularFor`), and a caller that resumes after the error jumps over the
run's too-long suffixes at once (`Lex.badEnd`). -/

/-- The probe of task 13.64: an `n`-byte name and an `n`-byte keyword in a page dictionary
(`Api.openBytes` refuses the document with the lexer error; the `objects` view's scan reports the
one failed object), as content stream tokens (`Ops.tokenize`: one warning each, the three
operators kept) and in a CMap program (`CMap.tokenize`: the run's last `maxKeywordLen` bytes are
a keyword; one token of fuel is charged per skipped position, so `2n` stays below
`CMap.maxTokens`). -/
def longTokensP : Probe where
  name := "long-keyword-name"
  entry := "Api.openBytes, Objects.discover, Ops.tokenize, CMap.tokenize"
  n0 := 20000
  maxN := 400000
  setup n :=
    let kw := String.ofList (List.replicate n 'k')
    let doc := page1 "[0 0 612 792]" "q 10 10 m Q" (pageExtra := s!"/X /{kw} /Y {kw}")
    let content := s!"q /{kw} {kw} 10 10 m Q".toUTF8
    let cmap := s!"begincmap {kw} endcmap".toUTF8
    let tail := String.ofList (List.replicate maxKeywordLen 'k')
    prep (doc, content, cmap) fun (doc, content, cmap) =>
      let refused := match Api.openBytes doc {} with
        | .error (.pdf (.malformed _ _)) => true
        | _ => false
      let ds := Shell.Views.Objects.discover {} doc
      let errs := ds.foldl (fun k f => match f.outcome with | .err _ => k + 1 | .ok _ => k) 0
      let r := Content.Ops.tokenize {} content
      let t := Font.CMap.tokenize cmap
      (refused && ds.size == 5 && errs == 1 && r.ops.size == 3 && r.warnings == 2 &&
          t.length == 3 && t[1]? == some (.keyword tail.toUTF8.toList),
        ds.size + errs + r.ops.size + t.length)

/-! ## Probe added by 13.66

**Save with one mark on each of `n` pages.** The save path's edit build (`Annots.buildEditsAt`,
`editPages`) filtered the added marks, the superseded marks and the removals once per changed
page (pages × marks, reachable through an XFDF import with many marks), and the cap check's
`editCount` read an indirect `/Annots` array through the file's plain fetch, which decoded the
page's object stream once per page. `Save.build` with one highlight on each of 4,000 pages held,
with their empty `/Annots` arrays, in one object stream: 14.3 s before, 0.46 s after. The probe:
`n` pages and their indirect `/Annots` arrays in one object stream (catalog plain, object 1;
page tree object 3; pages `4 … n + 3`; arrays `n + 4 … 2n + 3`), a store with one highlight on
each page, `Save.build`. -/

/-- `n` pages and their indirect, empty `/Annots` arrays in one object stream. -/
def objStmAnnotsDoc (n : Nat) : ByteArray :=
  mkPdfXS #["<< /Type /Catalog /Pages 3 0 R >>".toUTF8]
    (#[s!"<< /Type /Pages /MediaBox [0 0 200 200] /Count {n} /Kids [{gen n fun i => s!"{i + 4} 0 R "}] >>".toUTF8] ++
      ((Array.range n).map fun i => s!"<< /Type /Page /Parent 3 0 R /Annots {n + 4 + i} 0 R >>".toUTF8) ++
      ((Array.range n).map fun _ => "[]".toUTF8))

open LeanPdf.Shell.App in
/-- A store with one highlight on each of the pages `0 … n - 1`. -/
def pageStoreOf (n : Nat) : Marks.Store := Id.run do
  let mut s : Marks.Store := {}
  for i in [0:n] do
    s := (s.add i .yellow (.highlight [⟨10, 10, 20, 20⟩])).1
  return s

open LeanPdf.Shell.App in
/-- The probe of task 13.66: `Save.build` with one highlight on each of `n` pages whose
dictionaries and `/Annots` arrays are in one object stream. -/
def saveMarksPagesP : Probe :=
  onDoc "save-marks-pages" "Save.build" 256 65536 objStmAnnotsDoc fun n d =>
    if d.doc.pages.size == n then
      match Save.build d.limits d.doc (pageStoreOf n) "D:20260101000000Z" ByteArray.empty with
      | .ok (out, got, k) => (got.length == n && k == n && out.size > d.doc.file.bytes.size, out.size)
      | .error _ => (false, 0)
    else (false, 0)

/-! ## Probe added by 13.c4 -/

/-- A one-page document whose content stream's `/Length` is a reference to the stream object
itself (as `SRC/TEST/adversarial/length-self-ref.pdf`, the host of the 13.c4 fuzz case; it opens
strictly, only the content stream fails). -/
def lengthSelfRefDoc : ByteArray :=
  mkPdf #[
    "<< /Type /Catalog /Pages 2 0 R >>".toUTF8,
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>".toUTF8,
    ("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R " ++
      "/Resources << /Font << /F1 5 0 R >> >> >>").toUTF8,
    "<< /Length 4 0 R >>\nstream\nBT /F1 24 Tf 72 700 Td (Hello) Tj ET\nendstream".toUTF8,
    "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>".toUTF8]

/-- The unit of the long free text: one Latin-1 letter, two characters outside Windows-1252
(one outside the BMP) and a space. -/
def longTextUnit : String := "ü✓漢😀 "

/-- Most nanoseconds `Save.build` may spend per character of the long free text (on top of
the ratio test). Task 13.c4: every character outside Latin-1 searched the Adobe Glyph List up
to 32 times (`Annot.win1252Spec`), about 110 µs per such character, so a 426,666-character
text took 50–80 s; with the table (`Annot.win1252`) a character costs about 5 µs. The ratio
test cannot see a linear constant, hence this bound (`Probe.capNs`, on the minimum of the runs,
so that one run disturbed by load does not fail it; the old suite held every run to it). -/
def longTextNsPerChar : Nat := 30000

open LeanPdf.Shell.App in
/-- The probe of task 13.c4: `Save.build` of one free-text mark of `n` units `longTextUnit`
on the `/Length` self-reference host, at most `longTextNsPerChar` per character. -/
def saveLongTextP : Probe where
  name := "save-long-text"
  entry := "Save.build"
  n0 := 256
  maxN := 262144
  capNs n := some (longTextNsPerChar * (n * longTextUnit.length))
  setup n := match Api.openBytes lengthSelfRefDoc {} with
    | .error _ => pure (pure (false, 0))
    | .ok d =>
      let text := String.join (List.replicate n longTextUnit)
      let s := (({} : Marks.Store).add 0 .yellow (.freeText text ⟨72, 700⟩ 12 (0, 0, 255))).1
      prep (d, s) fun (d, s) =>
        match Save.build d.limits d.doc s "D:20260101000000Z" ByteArray.empty with
        | .ok (out, got, k) =>
          (got.length == 1 && k == 1 && out.size > d.doc.file.bytes.size + text.utf8ByteSize, out.size)
        | .error _ => (false, 0)

/-! ## Probe added by 13.67b

**Long strings.** A string token used to be decoded into a `List UInt8` (24 bytes of heap per
decoded byte, plus the reversed accumulator), so one large string in a page dictionary made the
whole document cost 25 bytes per byte. Strings are now `ByteArray`s (`Token.litString`,
`Token.hexString`, `PdfObject.string`), decoded by `Lex.tokenOfS` into an array pre-sized from an
allocation-free scan (`Lex.litEnd`, `Lex.hexEnd`). Memory (peak resident set of `inspect FILE
VIEW`, binaries run directly) for a 64 MiB string in a page dictionary: literal `(lll…)`
1,670,048 KB (`pages`) / 1,670,944 KB (`text`) / 1,670,960 KB (`raster`) before, about 205 MB
after; hex `<444…>` (32 MiB decoded) 884,496 / 885,040 / 890,192 KB before, about 205 MB after;
the same file without the string costs about 203 MB (the input and the runtime). A string shown
in a content stream still goes through the list-based `TextPart.str` (follow-up 13.67c).

The probe: a literal string of `n` bytes and a hex string of `n` digits in a page dictionary
(`Api.openBytes` accepts the document; `ObjParse.parseObject` on the dictionary gives payloads
of `n` and `n / 2` bytes) and as `Tj` operands in a content stream (`Ops.tokenize`: two text
operators, no warning). -/

/-- The probe of task 13.67b: an `n`-byte literal string and an `n`-digit hex string in a page
dictionary and in a content stream. -/
def longStringP : Probe where
  name := "long-string-payload"
  entry := "Api.openBytes, ObjParse.parseObject, Ops.tokenize"
  n0 := 100000
  maxN := 8000000
  setup n :=
    let lit := "(" ++ String.ofList (List.replicate n 'l') ++ ")"
    let hex := "<" ++ String.ofList (List.replicate n '4') ++ ">"
    let dict := s!"<< /X {lit} /Y {hex} >>".toUTF8
    let doc := page1 "[0 0 612 792]" "q 10 10 m Q" (pageExtra := s!"/X {lit} /Y {hex}")
    let content := s!"BT /F1 12 Tf {lit} Tj {hex} Tj ET".toUTF8
    prep (doc, dict, content) fun (doc, dict, content) =>
      let opened := match Api.openBytes doc {} with
        | .ok d => d.pageCount == 1
        | .error _ => false
      let sizes := match ObjParse.parseObject {} dict 0 with
        | .ok (.dict [(_, .string a), (_, .string b)], _) => (a.size, b.size)
        | _ => (0, 0)
      let r := Content.Ops.tokenize {} content
      (opened && sizes == (n, n / 2) && r.ops.size == 5 && r.warnings == 0,
        sizes.1 + sizes.2 + r.ops.size)

/-! ## Probe added by 13.67c

**Shown strings.** 13.67b left the strings a content stream shows as lists: `Interp.lastString?`
and `textPart?` turned the payload into a `List UInt8` for `TextPart.str` even when no font was
set and nothing was shown, so a 64 MiB literal string in a content stream cost 1,726,800 KB
(`text`) / 1,740,768 KB (`raster`), hex (32 MiB decoded) 906,272 / 919,904 KB. `TextPart.str`
now carries the packed payload; `Text.advanceFn` sums one- and two-byte code advances by index
(`advanceFn_eq_impl`), `SplitKind.codesOf` builds the codes from the array
(`codesOf_eq_impl`), `Api.textStringOf` decodes from the array onto one `String`
(`textStringOf_eq_impl`), the printer spells a string in one pass (`tokBytes_eq_fast`), and the
`objects` view renders strings from the payload (text form: strings over 65,536 bytes show a
256-byte prefix and their length; the JSON form is written piece by piece). Peak resident
set after: 270,480 / 273,552 KB (literal), 238,224 / 240,784 KB (hex); the same file with a
64 MiB comment instead of the string costs 204,944 KB, so the string now adds its payload only.
The `objects` view of a 64 MiB literal string in a page dictionary: 204,960 KB (text and
JSON).

The probe: a page whose content stream shows an `n`-byte literal string without a font
(`Api.pageText`: no glyph), `advanceFn` of the string with a one-byte font (`n` codes of
Times-Roman `l`, 278/1000 each), `Api.textStringOf` of it (`n` characters), the printer
(`2n + 2` bytes) and the `objects` view's JSON value (`2n + 4` characters). -/

/-- The probe of task 13.67c: an `n`-byte string shown in a content stream, advanced, decoded,
printed and rendered. -/
def shownStringP : Probe where
  name := "long-string-shown"
  entry := "Api.pageText, Text.advanceFn, Api.textStringOf, Print.printObj, Objects.jsonValue"
  n0 := 100000
  maxN := 8000000
  setup n :=
    let lit := "(" ++ String.ofList (List.replicate n 'l') ++ ")"
    let doc := page1 "[0 0 612 792]" s!"BT 72 720 Td {lit} Tj ET" (resources := "")
    let bytes := (String.ofList (List.replicate n 'l')).toUTF8
    let ts : Content.TextState :=
      { font := some { name := Name.ofString "F1", size := Content.Fixed.ofInt 1 } }
    prep (doc, bytes) fun (doc, bytes) =>
      let glyphs := match Api.openBytes doc {} with
        | .ok d => match Api.pageText d 0 with
          | .ok t => some t.glyphs.size
          | .error _ => none
        | .error _ => none
      let adv := Text.advanceFn (Text.KeyTable.ofList []) ts bytes
      let txt := Api.textStringOf bytes
      let printed := Print.printObj (.string bytes)
      let json := LeanPdf.Shell.Views.Objects.jsonValue (.string bytes)
      (glyphs == some 0 && adv.raw > 0 && txt.length == n &&
          printed.length == 2 * n + 2 && json.length == 2 * n + 4,
        txt.length + printed.length + json.length + adv.raw.toNat % 1000)

/-! ## Probe added by 13.69

**`/ActualText` and CMap splitting.** 13.67c left two readers of a string payload as a byte
list: the `/ActualText` of marked content (`Interp.actualTextOf`, the `actualTextBegin` item,
and text extraction's `actualChars`, a recursion per UTF-16 unit) and the splitting of a shown
string by a CMap (`CMap.codes` of the byte list, in `Text.advanceFn` and
`SplitKind.codesOf`). The item now carries the payload, text extraction decodes it through a
cursor one character per glyph (`Text.shownItems_eq_impl`), and a CMap splits the array
(`Font.CMap.CMap.codesOf_eq_impl`, `Text.advCMap_eq`). A 64 MiB literal `/ActualText`: `ops`
1,822,304 KB before, `text` 4,939,824 KB and 21.6 s before; a 64 MiB UTF-16BE `/ActualText` aborted
`text` with a stack overflow (see `SRC/DOC/string-payloads.md`, "Done in 13.69", for the figures
after).

The probe: a page with an `n`-byte literal `/ActualText` and an `n`-byte UTF-16BE hex
`/ActualText` in `BDC` property lists and no glyph (`Api.pageText`), the codes of an `n`-byte
string under a two-byte embedded CMap (`SplitKind.codesOf`, `n/2` codes) and its advance
(`Text.advanceFn`, no codes built). -/

/-- The probe of task 13.69: long `/ActualText` payloads and a long string split by a CMap. -/
def actualTextCMapP : Probe where
  name := "actualtext-cmap-payload"
  entry := "Api.pageText, Text.SplitKind.codesOf, Text.advanceFn"
  n0 := 100000
  maxN := 8000000
  setup n :=
    let lit := "(" ++ String.ofList (List.replicate n 'l') ++ ")"
    let hex := "<FEFF" ++ String.join (List.replicate (n / 2) "0041") ++ ">"
    let doc := page1 "[0 0 612 792]"
      s!"/Span << /ActualText {lit} >> BDC EMC /Span << /ActualText {hex} >> BDC EMC"
      (resources := "")
    let bytes := (String.ofList (List.replicate n 'l')).toUTF8
    let m := Font.CMap.parse "1 begincodespacerange <0000> <FFFF> endcodespacerange".toUTF8
    let f : Content.FontRef := { name := Name.ofString "F1", size := Content.Fixed.ofInt 1 }
    let fi : Text.FontInfo :=
      { Text.FontInfo.unknown with split := .cmap m, width := fun _ => Content.Fixed.one }
    let fonts := Text.KeyTable.ofList [(Text.fontKey f, fi)]
    let ts : Content.TextState := { font := some f }
    prep (doc, bytes) fun (doc, bytes) =>
      let glyphs := match Api.openBytes doc {} with
        | .ok d => match Api.pageText d 0 with
          | .ok t => some (t.glyphs.size + t.core.shown.length)
          | .error _ => none
        | .error _ => none
      let codes := (Text.SplitKind.cmap m).codesOf bytes
      let adv := Text.advanceFn fonts ts bytes
      (glyphs == some 0 && codes.length == n / 2 && adv.raw > 0,
        codes.length + adv.raw.toNat % 1000)


/-! ## Probe added by 29.18

**Repeated JPEG scans.** A sequential frame of `m` MCUs whose first component is coded by `k` scans
without data, with a restart interval: every scan walked all `m` MCUs, so ten bytes of data cost a
pass over the image (0.13 s for 16384 × 16384 pixels). The probe grows both (`n` scans, `n` MCUs),
so that work is `n²` and shows in the ratio; now each scan after the first is stepped over. -/

/-- The probe of task 29.18: `n` scans without data of one component of a JPEG with `n` MCUs. -/
def jpegScansP : Probe where
  name := "jpeg-repeated-scans"
  entry := "Quarantine.DCT.decode"
  n0 := 1024
  maxN := 262144
  setup n :=
    prep (DCT.emptyScans 512 (n / 64 * 8) n 1) fun b =>
      match Quarantine.DCT.decode {} none b with
      | .ok img => (img.w == 512 && img.h == n / 64 * 8 && img.nc == 3, img.data.size)
      | .error _ => (false, 0)

/-! ## Probe added by 29.18a

**Progressive JPEG scans without data.** The same for a progressive frame: each scan walked every
MCU after its data had ended (15 ns each, 35 with a restart interval of one MCU as here). The probe
grows both, `n / 1024` scans (256 = `maxScans` at `2n`) of `n` blocks; now a scan stops after one
row. The other two inputs of that task were linear before it too, only slower, so they have time
budgets instead of a probe: `jpeg-tables.pdf` and `jpeg-eob-runs.pdf`
(`Tests/Adversarial.lean`) and `runProgScans` (`Tests/DCT.lean`). -/

/-- The probe of task 29.18a: `n / 1024` progressive scans without data over `n` blocks. -/
def jpegProgScansP : Probe where
  name := "jpeg-empty-progressive-scans"
  entry := "Quarantine.DCT.decode"
  n0 := 131072
  maxN := 131072
  setup n :=
    prep (DCT.emptyProgScans 2048 (n / 256 * 8) (n / 1024) 1) fun b =>
      match Quarantine.DCT.decode {} none b 3 with
      | .ok img => (img.w == 256 && img.h == n / 256 && img.nc == 1, img.data.size)
      | .error _ => (false, 0)

/-! ## Probes added by 29.19 and 29.20

**JPEG 2000 bookkeeping.** `n` tiles of `n` components with 33 resolutions: parsing the header took
about a microsecond for each resolution of each component of each tile, 14 s for 512 tiles of 512
components in a file of 17 KB. Now such a grid is refused after the main header
(`Quarantine.JPX.geometryLimits`), so the probe is below the floor.

**JBIG2 regions.** `n` regions of `n · 2^22` pixels on a page of 64 x 64: nothing added the
regions up. Now the image has one allowance (`Quarantine.JBIG2.imageWork`), which holds the regions
at `n = 8` and stops half way at `2n`. White MMR rows are the cheapest pixels (under a
nanosecond), so that the probe stays short. The other inputs of the two tasks were linear before,
only slower, so they have time budgets (`jpx-*.pdf`, `jbig2-regions.pdf`: `Tests/Adversarial.lean`). -/

/-- The probe of task 29.19: `n` tiles of `n` components with 32 decomposition levels. -/
def jpxTilesP : Probe where
  name := "jpx-tiles"
  entry := "Quarantine.JPX.decode"
  n0 := 512
  maxN := 512
  setup n :=
    prep (JPX.tileGrid n 1 n 32) fun b =>
      match (Quarantine.JPX.decode {} (8 * n) 8 b { renderSpace := some .device }).result with
      | .error (.limitExceeded .decodedStreamBytes) => (true, b.size)
      | _ => (false, 0)

/-- The probe of task 29.20: `n` regions of `n · 2^22` pixels. -/
def jbig2RegionsP : Probe where
  name := "jbig2-regions"
  entry := "Quarantine.JBIG2.decode"
  n0 := 8
  maxN := 8
  setup n :=
    prep (JBIG2.whiteRegions n 16384 (256 * n)) fun b =>
      match (Quarantine.JBIG2.decode {} 64 64 none b).result with
      | .ok rows => (n == 8, rows.size)
      | .error (.limitExceeded .decodedStreamBytes) => (n == 16, b.size)
      | .error _ => (false, 0)

/-! ## Probe added by 29.21

**Images of a page.** `n` image objects drawn once each: the table of a page's images was a list that
was searched for every image object, every use and every extent, 10 ns a step: 40,000 images took
29 s, about 13 s of it their colour tables. The probe uses stencil masks, whose tables have two
entries, so that the search is what it measures. -/

/-- The probe of task 29.21: `n` image objects loaded, then looked up. -/
def imageTableP : Probe where
  name := "page-images"
  entry := "Raster.Image.imageExtents, loadImages, ImageTable.slot"
  n0 := 8000
  maxN := 32000
  setup n :=
    let nm := fun (t : String) => Name.ofString t
    let d : Dict := [(nm "Subtype", .name (nm "Image")), (nm "Width", .int 1), (nm "Height", .int 1),
      (nm "ImageMask", .bool true)]
    let src : Content.Source Unit :=
      ⟨fun s _ _ => (.ok (.stream ⟨d, ByteArray.mk #[0]⟩), s), fun s _ st => (.ok st.data, s)⟩
    let fill : Content.FillStyle := { color := .gray Content.Comp.zero, alpha := Content.Comp.one }
    let items : Content.DisplayList := (Array.range n).map fun k =>
      .image (.xobject (nm "I") (k + 1) 0) Content.Matrix.identity fill []
    prep items fun items =>
      let exts := Raster.Image.imageExtents 4 Raster.Geom.Aff.id items #[]
      let t := (Raster.Image.loadImages {} src () [] items exts).1
      let drawn := items.foldl (fun k it => match it with
        | .image s _ _ _ => if (t.pixmap s).isSome then k + 1 else k
        | _ => k) 0
      (exts.length == n && drawn == n, t.pixels)

/-! ## Probes added by 29.8a

**Marks.** Opening, drawing and saving a file with many marks looked each mark up by a scan of the
store, some of them inside a scan of the highlights (13.40, 13.45, 13.55 of the old branch, fixed
again for this store with its icon layout). `Viewer.drawMarks` cannot be imported by a test, so
`marks-page` times what it asks of every mark (`Marks.Store.markFacts`).

Before, at 1,000 and 2,000 marks: `save-marks` 2.3 s and 23 s, `marks-page` 0.7 s and 6.6 s; now
0.15 s and 0.29 s, 6 ms and 8 ms. -/

open LeanPdf.Shell.App in
/-- `n` marks, `per` to a page, with the ids `i + 1` and distinct boxes on each page: in groups of
four a highlight, its comment (a note on the same quads), a note at a point and free text. -/
def pageMarksOf (per n : Nat) : List Marks.Mark := (List.range n).map fun i =>
  let k := i % per
  let x : Rat := ((k / 4 % 50 * 12 : Nat) : Rat)
  let y : Rat := ((k / 200 * 12 : Nat) : Rat)
  let b : Raster.Geom.Box := ⟨x, y, x + 10, y + 10⟩
  let page := i / per
  match i % 4 with
  | 0 => ⟨i + 1, page, .yellow, .highlight [b]⟩
  | 1 => ⟨i + 1, page, .yellow, .note s!"comment {i}" (.quads [b] none)⟩
  | 2 => ⟨i + 1, page, .blue, .note s!"note {i}" (.point ⟨x, y⟩)⟩
  | _ => ⟨i + 1, page, .yellow, .freeText s!"text {i}" ⟨x, y⟩ 10 (0, 0, 255)⟩

open LeanPdf.Shell.App in
/-- `Save.build` of `n` new marks on one page (13.40: the edit plan, the writer, the strict
reopen, the read-back and its check). A group of four marks is four annotations, one of them the
popup, so `2n` stays within `Annot.maxAnnots`. -/
def saveMarksP : Probe :=
  onDoc "save-marks" "Save.build" 32 2048 (fun _ => page1 "[0 0 612 792]" "") fun n d =>
    let s : Marks.Store := { marks := (pageMarksOf n n).toArray, nextId := n + 1 }
    match Save.build d.limits d.doc s "D:20260101000000Z" ByteArray.empty with
    | .ok (out, got, k) => (got.length == n && k == n && out.size > d.doc.file.bytes.size, out.size)
    | .error _ => (false, 0)

open LeanPdf.Shell.App in
/-- `n` saved marks loaded (13.45: `Store.load`), all of them recoloured as one undoable edit, the
bookkeeping the viewer reads after it (`pending`, `dirty`), and the undo back to the file's
state. -/
def storeLoadP : Probe where
  name := "store-load"
  entry := "Store.load, pending, dirty, History.undo"
  n0 := 500
  maxN := 262144
  setup n :=
    let ms := pageMarksOf 64 n
    let red := (ms.map fun m => { m with color := Marks.Color.red }).toArray
    prep (ms, red) fun (ms, red) =>
      let s0 := Marks.Store.load ms
      let s1 := { s0 with marks := red }
      let h := (Marks.History.start s0.marks).record s1.marks
      match h.undo s1 with
      | some (_, s2) =>
        (s0.marks.size == n && s0.nextId == n + 1 && s1.pending == n && s1.dirty && !s2.dirty &&
          s2.pending == 0, s1.pending + s1.nextId)
      | none => (false, 0)

open LeanPdf.Shell.App in
/-- A store of `n` marks on page 0: the first half saved, every third of those recoloured. -/
def halfSaved (n : Nat) : Marks.Store :=
  let ms := pageMarksOf n n
  { Marks.Store.load (ms.take (n / 2)) with
    nextId := n + 1
    marks := (ms.map fun (m : Marks.Mark) =>
      if m.id ≤ n / 2 && m.id % 3 == 0 then { m with color := Marks.Color.red } else m).toArray }

open LeanPdf.Shell.App in
/-- A page of `n` marks drawn (13.55), as `Viewer.drawMarks` asks it: the icon layout and, for
every mark of the page, whether it is saved and whether it is a comment. -/
def marksPageP : Probe where
  name := "marks-page"
  entry := "Store.screenIcons, Store.markFacts (Viewer.drawMarks)"
  n0 := 500
  maxN := 262144
  setup n := prep (halfSaved n) fun s =>
    let icons := s.screenIcons ⟨0, 0, 612, 792⟩ 0
    let f := s.markFacts
    let (sv, cm, ic) := (s.onPage 0).foldl (fun (a, b, c) m =>
      (a + (if f.isSaved m.id then 1 else 0), b + (if f.isComment m then 1 else 0),
        c + (if icons.contains m.id then 1 else 0))) (0, 0, 0)
    (sv == n / 2 && cm == n / 4 && ic == n / 2, sv + cm + ic)

/-- The same page listed for the macOS app (`FfiMarks.list`): the seventh number of a mark is its
state (0 new, 1 saved, 2 changed), the eighth whether it is a comment. -/
def marksListP : Probe :=
  onDoc "marks-list" "FfiMarks.list" 500 131072 (fun _ => page1 "[0 0 612 792]" "") fun n d =>
    let s := halfSaved n
    let h : Shell.FfiMarks.Handle := { doc := { boxes := (Shell.App.Save.pageBox d.doc 0).toArray }, store := s, hist := .start s.marks }
    let (ids, nums, texts) := Shell.FfiMarks.list h 0 0
    (ids.size == n && texts.size == n && nums.size > 20 * n && nums.toList[7]? == some 0 &&
      nums.toList[6]? == some 1, nums.size)

open LeanPdf.Shell.App in
/-- `n` unmoved text notes, `per n` to a page, read back from a file and settled
(`Marks.settleIcons`). At most `roomNotes` notes of a page make room for each other, so the
probe starts above that. -/
def settleP (name : String) (per : Nat → Nat) : Probe where
  name := name
  entry := "Marks.settleIcons"
  n0 := 1024
  maxN := 262144
  setup n :=
    let pb : Raster.Geom.Box := ⟨0, 0, 612, 792⟩
    let ms : List Marks.Mark := (List.range n).map fun i =>
      let k := i % per n
      let x : Rat := ((k % 25 * 20 : Nat) : Rat)
      let y : Rat := ((k / 25 % 60 * 12 : Nat) : Rat)
      ⟨i + 1, i / per n, .yellow, .note "n" (.quads [⟨x, y, x + 10, y + 10⟩] none)⟩
    let icons := ({ marks := ms.toArray } : Marks.Store).allIcons fun _ => pb
    let read := ms.map fun m => match m.kind with
      | .note t (.quads qs _) => { m with kind := .note t (.quads qs
          ((icons.get? m.id).map Marks.cornerOf)) }
      | _ => m
    prep (icons, read) fun (icons, read) =>
      let got := Marks.settleIcons (fun _ => pb) icons read
      (got.length == n && got.all (!·.iconMoved) && read.all (·.iconMoved), got.length)

open LeanPdf.Shell.App in
/-- `n` pages with six marks each in the file, of which one save changes two, deletes two and keeps
two, and adds one more to every page. -/
def saveEditsPagesP : Probe where
  name := "save-edits-pages"
  entry := "Save.build"
  n0 := 64
  maxN := 16384
  setup n := do
    let hl (id page : Nat) (c : Marks.Color) (k : Nat) : Marks.Mark :=
      ⟨id, page, c, .highlight [⟨10, 20 * k, 90, 20 * k + 10⟩]⟩
    let old := (List.range (6 * n)).map fun i => hl (i + 1) (i / 6) .yellow (i % 6)
    let r := do
      let d ← (Api.openBytes (kidsDoc n)).toOption
      let s : Marks.Store := { marks := old.toArray, nextId := 6 * n + 1 }
      let (out, _, _) ← (Save.build d.limits d.doc s "D:20260101000000Z" ByteArray.empty).toOption
      let d ← (Api.openBytes out).toOption
      let s := Save.readStore d.doc d.limits
      let kept := s.marks.toList.filterMap fun (m : Marks.Mark) => match m.id % 6 with
        | 0 | 1 => none
        | 2 | 3 => some { m with color := Marks.Color.red }
        | _ => some m
      let new := (List.range n).map fun p => hl (6 * n + 1 + p) p .green 7
      some (d, { s with marks := (kept ++ new).toArray, nextId := 7 * n + 1 })
    match r with
    | none => pure (pure (false, 0))
    | some r => prep r fun (d, s) =>
      match Save.build d.limits d.doc s "D:20260102000000Z" ByteArray.empty with
      | .ok (out, got, k) => (got.length == 5 * n && k == 5 * n, out.size)
      | .error _ => (false, 0)

/-- The writer's edit build alone, on `n` pages with two added marks, one superseded highlight that
gains a popup and one removal each (13.66: `editPages` and `buildEditsAt` filtered the added marks,
the superseded ones and the removals once per changed page; in `Save.build` opening the result
hides that). -/
def buildEditsP : Probe :=
  onDoc "build-edits-pages" "Annots.buildEdits" 4096 65536 kidsDoc fun n d =>
    let hl (p id : Nat) (contents : String) : Write.Annots.Mark :=
      { page := p, kind := .highlight, quads := [Write.Annots.Quad.ofBox 1 1 9 4],
        rect := ⟨0, 0, 0, 0⟩, color := (1, 1, 0), id, date := "D:20260101000000Z", contents }
    let ps := List.range n
    let e : Write.Annots.EditSet := {
      adds := ps.flatMap fun p => [hl p (3 * p + 1) "", hl p (3 * p + 2) ""]
      sups := ps.map fun p => { mark := hl p (3 * p + 3) "c", ref := (n + 3 + p, 0) }
      removes := ps.map fun p => (p, 2 * n + 3 + p, 0) }
    match Write.Annots.buildEdits d.doc e with
    | .ok (pes, sups, aux) =>
      (pes.length == n && sups.length == n && aux.length == 3 * n, pes.length + aux.length)
    | .error _ => (false, 0)

open LeanPdf.Shell.App in
/-- One page with `n` saved marks, a save that deletes half of them and recolours the others. The
page's old `/Annots` hold the removed references. -/
def saveEditsPageP : Probe where
  name := "save-edits-page"
  entry := "Save.build"
  n0 := 256
  maxN := 2048
  setup n := do
    let hl (i : Nat) : Marks.Mark :=
      ⟨i + 1, 0, .yellow, .highlight [⟨10, i, 90, i + 1⟩]⟩
    let r := do
      let d ← (Api.openBytes (page1 "[0 0 612 792]" "")).toOption
      let s : Marks.Store := { marks := (Array.range n).map hl, nextId := n + 1 }
      let (out, _, _) ← (Save.build d.limits d.doc s "D:20260101000000Z" ByteArray.empty).toOption
      let d ← (Api.openBytes out).toOption
      let s := Save.readStore d.doc d.limits
      let even := s.marks.filter fun (m : Marks.Mark) => m.id % 2 == 0
      some (d, { s with marks := even.map fun (m : Marks.Mark) =>
        { m with color := Marks.Color.red } })
    match r with
    | none => pure (pure (false, 0))
    | some r => prep r fun (d, s) =>
      match Save.build d.limits d.doc s "D:20260102000000Z" ByteArray.empty with
      | .ok (out, got, k) => (got.length == n / 2 && k == n, out.size)
      | .error _ => (false, 0)

/-- `n` commented highlights of ours, 64 to a page, every annotation, popup and page dictionary in
one object stream. -/
def objStmMarksDoc (n : Nat) : ByteArray :=
  let pages := (n + 63) / 64
  let hl (i : Nat) : Nat := 4 + pages + 2 * i
  let quad (i : Nat) : String := let y := 10 * (i % 64); s!"10 {y + 8} 90 {y + 8} 10 {y} 90 {y}"
  let rect (i : Nat) : String := let y := 10 * (i % 64); s!"10 {y} 90 {y + 8}"
  mkPdfXS #["<< /Type /Catalog /Pages 3 0 R >>".toUTF8]
    (#[s!"<< /Type /Pages /MediaBox [0 0 612 792] /Count {pages} /Kids [{gen pages fun p => s!"{p + 4} 0 R "}] >>".toUTF8] ++
      ((Array.range pages).map fun p =>
        s!"<< /Type /Page /Parent 3 0 R /Annots [{gen (min 64 (n - 64 * p)) fun k => s!"{hl (64 * p + k)} 0 R "}] >>".toUTF8) ++
      (Array.range n).flatMap fun i => #[
        s!"<< /Type /Annot /Subtype /Highlight /Rect [{rect i}] /QuadPoints [{quad i}] /C [1 1 0.6] /NM (leanpdf-mark-{2 * i + 1}) /Contents (c{i}) /Popup {hl i + 1} 0 R >>".toUTF8,
        s!"<< /Type /Annot /Subtype /Popup /Rect [{rect i}] /Parent {hl i} 0 R /NM (leanpdf-mark-{2 * i + 1}-popup-{2 * i + 2}) >>".toUTF8])

open LeanPdf.Shell.App in
/-- Opening a file with `n` commented highlights (`Save.readStore`: the scan of the pages'
annotations, the marks, the settled icons and the store). -/
def readStoreP : Probe :=
  onDoc "read-store" "Save.readStore" 8192 65536 objStmMarksDoc fun n d =>
    let s := Save.readStore d.doc d.limits
    (s.marks.size == 2 * n && s.nextId == 2 * n + 1 && !s.dirty, s.marks.size)

/-- The probes of task 29.8a. -/
def probes298a : List Probe := [saveMarksP, storeLoadP, marksPageP, marksListP,
  settleP "settle-icons" id, settleP "settle-icons-pages" fun _ => 128, saveEditsPagesP,
  buildEditsP, saveEditsPageP, readStoreP]

/-! ## Probes added by 29.8b

**XFDF.** The import compared every item with every mark of the store, and the export looked every
highlight's comment up by a scan of the store and every note up in the list of comments (13.28 of
the old branch, fixed again for this model). -/

open LeanPdf.Shell.App in
/-- The shapes of the XFDF probes: mark `i` (id `i + 1`) of a store with 64 marks to a page. Notes
are half at a point and half on a selection of their own; comments are highlights with a note on
the same quads; `mixed` is `pageMarksOf` with every eighth mark an ink drawing. -/
def xfdfMarks (shape : String) (n : Nat) : List Marks.Mark := (List.range n).map fun i =>
  let k := i % 64
  let x : Rat := ((k % 8 * 40 : Nat) : Rat)
  let y : Rat := ((k / 8 * 20 + 20 : Nat) : Rat) + 1 / 8
  let b (k : Nat) : Raster.Geom.Box :=
    let x : Rat := ((k % 8 * 40 : Nat) : Rat)
    let y : Rat := ((k / 8 * 20 + 20 : Nat) : Rat)
    ⟨x, y, x + 30, y + 10⟩
  let ink : Marks.Kind := .ink [[⟨x, y⟩, ⟨x + 5, y + 5⟩, ⟨x + 9, y⟩]] 2 60 (0, 0, 255)
  let hl : Marks.Kind := .highlight [b k]
  let kind : Marks.Kind := match shape with
    | "highlights" => hl
    | "notes" => if i % 2 == 0 then .note "a note" (.point ⟨x, y⟩)
        else .note "on a selection" (.quads [b k] none)
    | "comments" => if i % 2 == 0 then hl else .note s!"comment {i}" (.quads [b (k - 1)] none)
    | "ink" => ink
    | _ => match i % 8 with
      | 0 | 4 => hl
      | 1 | 5 => .note s!"comment {i}" (.quads [b (k - 1)] none)
      | 2 | 6 => .note s!"note {i}" (.point ⟨x, y⟩)
      | 3 => ink
      | _ => .freeText s!"text {i}" ⟨x, y⟩ 10 (0, 0, 255)
  ⟨i + 1, i / 64, .yellow, kind⟩

/-- The page box of the XFDF probes. -/
def xfdfBox (_ : Nat) : Option Raster.Geom.Box := some ⟨0, 0, 612, 792⟩

open LeanPdf.Shell.App in
/-- A store of `n` marks exported (`Xfdf.toXfdf`). A comment has no element of its own. The probe
starts at 16,000 marks: below, writing the numbers hides the look-ups. -/
def xfdfExportP (shape : String) : Probe where
  name := s!"xfdf-export-{shape}"
  entry := "Xfdf.toXfdf"
  n0 := 16000
  maxN := 131072
  setup n := prep ({ marks := (xfdfMarks shape n).toArray, nextId := n + 1 } : Marks.Store) fun s =>
    let xml := Xfdf.toXfdf s xfdfBox "D:20260101000000Z" (some "paper.pdf")
    (100 * n < xml.utf8ByteSize && xml.utf8ByteSize ≤ Xfdf.exportEstimate s, xml.utf8ByteSize)

open LeanPdf.Shell.App in
/-- The items of `n` marks, as `readXfdf` gives them; without names when `fresh`. -/
def xfdfItems (shape : String) (n : Nat) (fresh : Bool := false) : List Xfdf.Item :=
  (xfdfMarks shape n).map fun m =>
    { name := if fresh then none else some m.nm, page := m.page, color := m.color, kind := m.kind }

open LeanPdf.Shell.App in
/-- `n` items, all new, put into an empty store (`Xfdf.importItems`): with our names (ids kept), or
without (`fresh`). -/
def xfdfImportP (shape : String) (fresh : Bool := false) : Probe where
  name := s!"xfdf-import-{shape}{if fresh then "-unnamed" else ""}"
  entry := "Xfdf.importItems"
  n0 := 500
  maxN := 131072
  setup n := prep (xfdfItems shape n fresh) fun items =>
    let (s, ids, dups) := Xfdf.importItems {} items
    (s.marks.size == n && ids.length == n && dups == 0 && s.nextId == n + 1, s.nextId)

open LeanPdf.Shell.App in
/-- `n` items the store has already, the points off by the rounding of an export. -/
def xfdfDuplicatesP (shape : String) : Probe where
  name := s!"xfdf-duplicates-{shape}"
  entry := "Xfdf.importItems"
  n0 := 500
  maxN := 131072
  setup n :=
    let off (p : Raster.Geom.Pt) : Raster.Geom.Pt := ⟨p.x - 1 / 1000000, p.y + 1 / 1000000⟩
    let items := (xfdfItems shape n).map fun it => match it.kind with
      | .note t (.point p) => { it with kind := .note t (.point (off p)) }
      | _ => it
    let s : Marks.Store := { marks := (xfdfMarks shape n).toArray, nextId := n + 1 }
    prep (s, items) fun (s, items) =>
      let (s, ids, dups) := Xfdf.importItems s items
      (s.marks.size == n && ids.isEmpty && dups == n, dups)

open LeanPdf.Shell.App in
/-- An exported file of `n` marks read (`Xfdf.readXfdf`: XML, items, settled icons), with the
limits lifted. -/
def xfdfReadP : Probe where
  name := "xfdf-read-mixed"
  entry := "Xfdf.readXfdf"
  n0 := 500
  maxN := 65536
  setup n :=
    let s : Marks.Store := { marks := (xfdfMarks "mixed" n).toArray, nextId := n + 1 }
    let lim : Xfdf.Limits := { maxBytes := 2 ^ 40, maxNodes := 2 ^ 40, maxMarks := 2 ^ 40 }
    prep (Xfdf.toXfdf s xfdfBox "").toUTF8 fun b =>
      match Xfdf.readXfdf lim b (boxes := xfdfBox) with
      | .ok r => (r.count == n && r.skippedCount == 0 && r.items.length == n, r.count)
      | .error _ => (false, 0)

/-- The probes of task 29.8b. -/
def probes298b : List Probe :=
  let shapes := ["highlights", "notes", "comments", "ink", "mixed"]
  shapes.map xfdfExportP ++ shapes.map (xfdfImportP ·) ++ [xfdfImportP "mixed" true] ++
    shapes.map xfdfDuplicatesP ++ [xfdfReadP]

/-! ## Probes added by 29.8c

**The writer's plan of an edit.** `supOk` walked all pages for each superseded object, and
`planEditPage`, `PagePlan.kept` and the cap check compared the old annotations of a page with the
removed ones pair by pair. The old annotations are not bounded by the readers' cap: another program
may have written any number of them. -/

/-- `n` pages with one annotation each: the objects `n + 3` to `2 n + 2`. -/
def annotPagesDoc (n : Nat) : ByteArray :=
  mkPdf (#[
    "<< /Type /Catalog /Pages 2 0 R >>".toUTF8,
    s!"<< /Type /Pages /Kids [{gen n fun i => s!"{i + 3} 0 R "}] /Count {n} >>".toUTF8] ++
    ((Array.range n).map fun i =>
      s!"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 10 10] /Annots [{n + 3 + i} 0 R] >>".toUTF8) ++
    (Array.range n).map fun _ => "<< /Type /Annot /Subtype /Square /Rect [0 0 1 1] >>".toUTF8)

/-- The plan of a save that recolours one annotation on each of `n` pages (no page changes). -/
def supersedePagesP : Probe :=
  onDoc "supersede-pages" "Incremental.planUpdate" 2048 65536 annotPagesDoc fun n d =>
    match Write.Incremental.planUpdate d.limits d.doc []
        ((List.range n).map fun i => (n + 3 + i, 0, [])) with
    | .ok p => (p.sups.length == n, p.newSize)
    | .error _ => (false, 0)

/-- One page with `2 n` annotations. -/
def annotsPageDoc (n : Nat) : ByteArray :=
  mkPdf (#[
    "<< /Type /Catalog /Pages 2 0 R >>".toUTF8,
    "<< /Type /Pages /Kids [3 0 R] /Count 1 >>".toUTF8,
    s!"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 10 10] /Annots [{gen (2 * n) fun i => s!"{i + 4} 0 R "}] >>".toUTF8] ++
    (Array.range (2 * n)).map fun _ => "<< /Type /Annot /Subtype /Square /Rect [0 0 1 1] >>".toUTF8)

/-- The plan of a save that removes every other one of the `2 n` annotations of a page, with the cap
check of the same edit when it adds one (it is refused when `n + 1` is over the cap). -/
def removeAnnotsP : Probe :=
  onDoc "remove-annots-page" "Incremental.planUpdate" 1024 65536 annotsPageDoc fun n d =>
    let gone := (List.range n).map fun i => (2 * i + 4, 0)
    let cap := Write.Annots.capProblem d.limits d.doc [⟨0, gone, [[]]⟩]
    match Write.Incremental.planUpdate d.limits d.doc [⟨0, gone, []⟩] [] with
    | .ok p => (cap == (if n + 1 ≤ Annot.maxAnnots then none else some (0, n + 1)) &&
        p.pages.all (·.kept.length == n), (p.pages.map (·.newDict.length)).sum)
    | .error _ => (false, 0)

open LeanPdf.Shell.App in
/-- The viewers' check of an edit (task 29.11a, `Save.Room.check`): a file with `n` commented highlights,
64 to a page, of which every second one is deleted and which gets one more on each page. -/
def capCheckP : Probe :=
  onDoc "cap-check" "Save.Room.check" 2048 65536 objStmMarksDoc fun n d =>
    let file := Save.scan d.doc d.limits
    let pages := d.doc.pages.size
    let room : Save.Room := { annots := Array.replicate pages 128, boxes := Array.replicate pages ⟨0, 0, 612, 792⟩, file }
    let old := Marks.Store.load (Save.marksOf file)
    let left := old.marks.filter fun m => m.id % 4 == 1 || m.id % 4 == 2
    let new := (List.range pages).foldl (fun s p => (s.add p .red (.highlight [⟨1, 1, 2, 2⟩])).1)
      { old with marks := left }
    ((room.check old new).isNone && (room.problems new).isEmpty &&
      ({ room with annots := Array.replicate pages 5000 }.problems new).length == pages,
      left.size + n)

/-- The probes of task 29.8c, and the one of 29.11a. -/
def probes298c : List Probe := [supersedePagesP, removeAnnotsP, capCheckP]

/-! ## Probes added by 29.23

**What main gained after the old branch's fork, and what phase 29 added**: the document facts, the
outline, links, text index, tiles, save and preview as the worker answers them, their frames, and what
the client makes of an answer; the layers; the sidebar; notes; images of a page; the open with a user
password. `Viewer.lean` needs Tk and cannot be imported: the probes call the functions that it and the
macOS app share.

Not probed, because a fixed cap keeps the whole cost under the floor: `Budget.Pool` (tickets),
`History` (100 steps). Memory is measured by hand, not tested (ledger, row 29.23).

Found and fixed with them, each with the old definition kept as `…Spec` and proved equal:
`Links.labels` (32,000 pages with a label range each: 5 s, now 40 ms), `Select.selBands`, the layers
(`OptionalContent`, `Sidebar.layerRows`), and the wire of the macOS sidebar (`numsA`). An outline nested
deeper than `Links.maxOutlineDepth` is shown at that depth. Some passed the ratio at the sizes a probe
reaches from a small start: the quadratic part must dominate, so they start at 8,000. Fixed by task
29.23a: `drop-files`, with `session-lookups` and `folder-writes` added there. `text-render` draws no outlines, since the library's render has no
substitute fonts. -/

open LeanPdf.Shell.Worker (Protocol.Response Protocol.Request)

/-- A response as the client gets it: framed by the worker, decoded by the client. -/
def overWire (r : Protocol.Response) : Option Protocol.Response :=
  match Shell.Worker.Protocol.decodeFrame Shell.Worker.Protocol.response
      (Shell.Worker.Protocol.responseCap {}) (Shell.Worker.Protocol.frameResponse {} r) 0 with
  | .ok m _ => some m
  | _ => none

/-- A request as the worker gets it. -/
def requestOverWire (r : Protocol.Request) : Option Protocol.Request := do
  let f ← Shell.Worker.Protocol.frameRequest {} r
  match Shell.Worker.Protocol.decodeFrame Shell.Worker.Protocol.request
      (Shell.Worker.Protocol.requestCap {}) f 0 with
  | .ok m _ => some m
  | _ => none

/-- The worker's answer to `req` on the open document `d`. -/
def ask (d : Api.Document) (req : Protocol.Request) : Protocol.Response :=
  (Shell.Worker.Serve.answer { doc := some d } req).2

/-- A probe of the worker's side of `req`: the answer and its frame. -/
def answerP (name : String) (n0 maxN : Nat) (mk : Nat → ByteArray) (req : Protocol.Request)
    (ok : Nat → Protocol.Response → Bool) : Probe :=
  onDoc name "Serve.answer, frameResponse" n0 maxN mk fun n d =>
    let r := ask d req
    let f := Shell.Worker.Protocol.frameResponse {} r
    (ok n r && f.size > 4, f.size)

/-- A probe of the client's side of `req`: the worker's frame (made untimed) decoded, and `act` on
the answer. -/
def clientP (name entry : String) (n0 maxN : Nat) (mk : Nat → ByteArray) (req : Protocol.Request)
    (act : Nat → Protocol.Response → Bool × Nat) : Probe where
  name := name
  entry := "decodeFrame, " ++ entry
  n0 := n0
  maxN := maxN
  setup n := match Api.openBytes (mk n) {} with
    | .error _ => pure (pure (false, 0))
    | .ok d => prep (Shell.Worker.Protocol.frameResponse {} (ask d req)) fun f =>
      match Shell.Worker.Protocol.decodeFrame Shell.Worker.Protocol.response
          (Shell.Worker.Protocol.responseCap {}) f 0 with
      | .ok r _ => act n r
      | _ => (false, 0)

/-- `n` attachments in the name tree and `n` annotations that name them, 64 to a page. The list keeps
the first `Attachments.maxAttachments` = 1,024. -/
def attachmentsDoc (n : Nat) : ByteArray :=
  let pages := (n + 63) / 64
  let spec (i : Nat) : Nat := 4 + pages + 2 * i
  mkPdf (#[
    "<< /Type /Catalog /Pages 2 0 R /Names << /EmbeddedFiles 3 0 R >> >>".toUTF8,
    s!"<< /Type /Pages /MediaBox [0 0 612 792] /Kids [{gen pages fun p => s!"{p + 4} 0 R "}] /Count {pages} >>".toUTF8,
    s!"<< /Names [{gen n fun i => s!"({pad 6 i}) {spec i} 0 R "}] >>".toUTF8] ++
    ((Array.range pages).map fun p =>
      s!"<< /Type /Page /Parent 2 0 R /Annots [{gen (min 64 (n - 64 * p)) fun k => s!"{spec (64 * p + k) + 1} 0 R "}] >>".toUTF8) ++
    (Array.range n).flatMap fun i => #[
      s!"<< /Type /Filespec /F (f{i}.txt) >>".toUTF8,
      s!"<< /Type /Annot /Subtype /FileAttachment /Rect [10 40 30 60] /FS {spec i} 0 R >>".toUTF8])

/-- `n` layers, every second one off, all in one radio button group, each listed in `/Order` and
drawn on once on the one page, which also opens content that belongs to all of them 32 times. The
document's groups are cut at `Limits.maxOCGroups` = 4,096. -/
def layersDoc (n : Nat) : ByteArray :=
  let refs (k : Nat) := gen n fun i => if i % k == 0 then s!"{i + 6} 0 R " else ""
  page1 smallBox (gen n (fun i => s!"/OC /R{i} BDC {gx i} {gy i} 5 5 re f EMC ") ++
      gen 32 fun _ => "/OC /All BDC EMC ")
    s!"/Properties << {gen n fun i => s!"/R{i} {i + 6} 0 R "}/All << /Type /OCMD /OCGs [{refs 1}] >> >>"
    (catalogExtra := s!"/OCProperties << /OCGs [{refs 1}] /D << /Order [{refs 1}] /OFF [{refs 2}] /ON [{refs 3}] /Locked [{refs 5}] /RBGroups [[{refs 1}]] >> >>")
    (extra := (Array.range n).map fun i => s!"<< /Type /OCG /Name (Layer {i}) >>".toUTF8)

/-- An outline of `n` items, each the only child of the one before. -/
def nestedOutlineDoc (n : Nat) : ByteArray :=
  page1 smallBox "" (catalogExtra := "/Outlines 6 0 R") (extra :=
    #[s!"<< /Type /Outlines /First 7 0 R /Last 7 0 R /Count {n} >>".toUTF8] ++
    (Array.range n).map fun i =>
      let kid := if i + 1 < n then s!"/First {i + 8} 0 R /Last {i + 8} 0 R /Count 1 " else ""
      s!"<< /Title (Item {i}) /Parent {i + 6} 0 R {kid}/Dest [3 0 R /Fit] >>".toUTF8)

/-- `n` glyphs, `per` to a line. The lines start high up, so that the products of coordinates do not
fit a machine word at any `n`: else the step from one word to two looks like growth. -/
def linesDoc (per n : Nat) : ByteArray :=
  let line := String.ofList (List.replicate per 'a')
  let rows := (n + per - 1) / per
  let y := 1000000
  page1 s!"[0 {y} 1000 {y + 12 * rows + 40}]"
    s!"BT /F1 10 Tf 12 TL 20 {y + 12 * rows + 10} Td {gen rows fun _ => s!"({line}) Tj T* "} ET"

/-- `n` links, each to a web address. -/
def uriLinksDoc (n : Nat) : ByteArray :=
  page1 smallBox "" (pageExtra := s!"/Annots [{gen n fun i => s!"{i + 6} 0 R "}]")
    (extra := (Array.range n).map fun i =>
      s!"<< /Type /Annot /Subtype /Link /Rect [0 0 10 10] /A << /S /URI /URI (https://example.org/{i}) >> >>".toUTF8)

/-- `n` notes of ours at points, 64 to a page. -/
def pointNotesDoc (n : Nat) : ByteArray :=
  let pages := (n + 63) / 64
  mkPdf (#[
    "<< /Type /Catalog /Pages 2 0 R >>".toUTF8,
    s!"<< /Type /Pages /MediaBox [0 0 612 792] /Kids [{gen pages fun p => s!"{p + 3} 0 R "}] /Count {pages} >>".toUTF8] ++
    ((Array.range pages).map fun p =>
      s!"<< /Type /Page /Parent 2 0 R /Annots [{gen (min 64 (n - 64 * p)) fun k => s!"{3 + pages + 64 * p + k} 0 R "}] >>".toUTF8) ++
    (Array.range n).map fun i =>
      let x := i % 8 * 90
      let y := i % 64 / 8 * 110
      s!"<< /Type /Annot /Subtype /Text /Rect [{x} {y} {x + 14} {y + 14}] /C [1 1 0.6] /NM (leanpdf-mark-{i + 1}) /Contents (note {i}) >>".toUTF8)

/-- What the shells make of the facts at open: the marks, room and page boxes (`FfiMarks.ofFacts`, as
`Opened.ofFacts` of the Tk viewer) and the panels. -/
def rebuild (f : Shell.Worker.Protocol.DocFacts) : Shell.FfiMarks.Handle × Nat :=
  let h := Shell.FfiMarks.ofFacts .empty f
  let panels := (Shell.Ffi.Flat.labels (f.pages.map (·.label)).toArray).size +
    (Shell.Ffi.Flat.attachments f.attachments).size +
    (Shell.Ffi.Flat.layers (f.layers.map (·.toConfig))).size
  (h, h.store.marks.size + h.doc.boxes.size + panels)

/-- The document facts of `mk n`, made by the worker and rebuilt by the client; `cap` is where a list
of the facts ends, and `c0` where the client's probe starts: the worker makes its input untimed, so
smaller sizes would cost the suite time for nothing. -/
def factsP (name : String) (n0 maxN : Nat) (mk : Nat → ByteArray)
    (ok : Nat → Shell.Worker.Protocol.DocFacts → Bool) (cap : Nat := maxN) (c0 : Nat := min n0 cap) :
    List Probe := [
  answerP s!"facts-{name}" n0 maxN mk .docFacts fun n r => match r with
    | .docFacts f => ok n f
    | _ => false,
  clientP s!"facts-{name}-client" "FfiMarks.ofFacts, Flat" c0 cap mk .docFacts fun n r => match r with
    | .docFacts f => let (h, k) := rebuild f; (ok n f && h.doc.boxes.size == f.pages.length, k)
    | _ => (false, 0)]

/-- What the shells make of an outline: its rows, which are open and which shown. -/
def outlineClient (n : Nat) (items : List Shell.Worker.Protocol.OutlineItem) : Bool × Nat :=
  let es := Shell.App.Links.clampDepths 0 (items.map Shell.Ffi.Flat.entryOfItem)
  let rows := Shell.App.Sidebar.rows es
  let shown := Shell.App.Sidebar.visibleRows rows (Shell.App.Sidebar.initialOpen es)
  let flat := Shell.Ffi.Flat.outline items
  let tree := Shell.Ffi.SidebarApi.tree (es.foldl
    (fun b e => Shell.Ffi.Flat.putU64 (Shell.Ffi.Flat.putU64 b e.depth) (if e.isOpen then 1 else 0))
    (Shell.Ffi.Flat.putU64 .empty es.length))
  (rows.length == n && shown.length == n && tree.size == 24 * n, flat.size + tree.size)

/-- An outline, in the worker and in the client. -/
def outlineP (name : String) (mk : Nat → ByteArray) : List Probe := [
  answerP s!"outline-{name}" 500 65536 mk .outline fun n r => match r with
    | .outline l => l.length == n
    | _ => false,
  clientP s!"outline-{name}-client" "Sidebar.rows, visibleRows, tree" 16000 64000 mk .outline fun n r =>
    match r with
    | .outline l => outlineClient n l
    | _ => (false, 0)]

/-- A page's text index, in the worker and in the client, which then selects the whole page. -/
def indexP (name : String) (per : Nat) : List Probe := [
  answerP s!"text-index-{name}" 1000 262144 (linesDoc per) (.pageIndex 0 none) fun n r => match r with
    | .pageIndex cs _ hs => cs.length == n && hs.length == n
    | _ => false,
  clientP s!"text-index-{name}-client" "PageIndex.ofCells, bands, Flat.pageIndex" 16000 256000
      (linesDoc per) (.pageIndex 0 none) fun n r => match r with
    | .pageIndex cs ds hs =>
      let ix := Shell.App.Select.PageIndex.ofCells (cs.map fun c =>
        ({ text := c.text, sep := c.sep, box := c.box, line := c.line } : Shell.App.Select.Cell)).toArray
        ds.toArray hs.toArray
      let bands := ix.bands 0 (n - 1)
      (ix.cells.size == n && bands.length == n / per,
        (Shell.App.Select.rangeText ix.cells 0 (n - 1)).length + (Shell.Ffi.Flat.pageIndex cs ds hs).size)
    | _ => (false, 0)]

/-- `n` tiles of one page, asked for one after the other: the page is prepared once. Its content
does not grow; the count of preparations is what a page prepared again for each tile fails. -/
def tilesP : Probe :=
  onDoc "tiles" "Serve.answer renderRegion" 32 4096 (fun _ => paintPage (gen 2000 fun i =>
      s!"{gx i} {gy i} 3 3 re f ")) fun n d =>
    let (st, k) := (List.range n).foldl (fun (st, k) i =>
      match Shell.Worker.Serve.answer st
          (.renderRegion 0 4 0 none (i % 12 * 64) (i / 12 % 12 * 64) 64 64) with
      | (st, .image 64 64 _ true) => (st, k + 1)
      | (st, _) => (st, k)) (({ doc := some d } : Shell.Worker.Serve.State), 0)
    (k == n && st.prepares == 1, k)

/-- `n` layers shown: the panel, a click that turns one ON and so all others of its radio button group
OFF, every row's checkbox, the state to the shell and back. -/
def layersPanelP : Probe :=
  onDoc "layers-panel" "Sidebar.layerRows, layerToggle, Flat.layers" 2048 2048 layersDoc fun n d =>
    match Shell.Worker.Serve.layersOf d.limits d.doc with
    | none => (false, 0)
    | some c =>
      let rs := Shell.App.Sidebar.layerRows c
      let st := Shell.App.Sidebar.layerToggle c c.initial rs 2
      let flags := Shell.App.Sidebar.LayerFlags.of c st
      let on := rs.foldl (fun k r =>
        if flags.checked r == some true && !flags.locked r then k + 1 else k) 0
      (rs.length == n && on == 1 && Shell.Ffi.Flat.decodeState (Shell.Ffi.Flat.encodeState st) == some st,
        on + (Shell.Ffi.Flat.layers (some c)).size)

/-- The fonts that a page with `n` fonts needs from outside the file, none of them drawn with. At
most `Text.maxFonts` = 1,024 are looked at. -/
def fontNeedsP : Probe :=
  onDoc "font-needs" "Missing.pageNeeds, warning" 512 32768 (fun n => page1 smallBox ""
      (resDict "Font" n fun i => s!"{i + 6} 0 R") (extra := (Array.range n).map fun i =>
        s!"<< /Type /Font /Subtype /{if i % 2 == 0 then "Type1" else "Type0"} /BaseFont /F{i} >>".toUTF8))
    fun _ d => match d.doc.pages[0]? with
      | none => (false, 0)
      | some p =>
        let m := (Shell.Fonts.Missing.pageNeeds d.limits d.doc.withWindow p).missing {}
        (m.type0 && !m.faces.isEmpty, (Shell.Fonts.Missing.warning false m).length)

/-- The document `userpw-aesv2.pdf` with `n` pages added by an update, opened with its password. -/
def userOpenP : Probe where
  name := "user-password-open"
  entry := "Api.openBytesUser"
  n0 := 500
  maxN := 65536
  setup n := do
    let base ← IO.FS.readBinFile ("SRC" / "TEST" / "adversarial" / "encrypted" / "userpw-aesv2.pdf")
    let mut out := base ++ "\n".toUTF8
    let mut x := s!"xref\n2 1\n{pad 10 out.size} 00000 n \n12 {n}\n"
    out := out ++ objBytes 2
      s!"<< /Type /Pages /MediaBox [0 0 10 10] /Kids [{gen n fun i => s!"{i + 12} 0 R "}] /Count {n} >>".toUTF8
    for i in [0:n] do
      x := x ++ s!"{pad 10 out.size} 00000 n \n"
      out := out ++ objBytes (12 + i) "<< /Type /Page /Parent 2 0 R >>".toUTF8
    let enc := "/Root 1 0 R /Encrypt 9 0 R /ID [<3e1d2d94884b18aace434027ffb72a31> <94c8739ac0c3c48bde96911132c5be31>]"
    let bytes := out ++ (x ++ s!"trailer\n<< /Size {12 + n} {enc} /Prev 1269 >>\nstartxref\n{out.size}\n%%EOF\n").toUTF8
    prep bytes fun b => match Api.openBytesUser b "secret".toUTF8 {} with
      | .ok d => (d.pageCount == n && d.encrypted, d.pageCount)
      | .error _ => (false, 0)

/-- `n` image objects of 8 x 8 pixels drawn once each on a black page; the last one shows. -/
def imagesP (name dict : String) (data : ByteArray) : Probe :=
  onDoc name "Api.renderPage" 100 16384 (fun n => paintPage
      ("0 g 0 0 200 200 re f " ++ gen n fun i => s!"q 8 0 0 8 {gx i} {gy i} cm /R{i} Do Q ")
      (resDict "XObject" n fun i => s!"{i + 6} 0 R") (extra := (Array.range n).map fun _ =>
        streamBody s!"/Type /XObject /Subtype /Image {dict}" data)) (lim := { renderStepFactor := 1000000 })
    fun n d => match Api.renderPage d 0 1 with
      | .ok img =>
        let p := 4 * ((200 - gy (n - 1) - 4) * img.w + gx (n - 1) + 4)
        ((img.data[p]?.getD 0) > 100, img.data.size)
      | .error _ => (false, 0)

open LeanPdf.Shell.App in
/-- One page of `n` text notes and point notes, and the last one dragged, pressed and read. -/
def dragNoteP : Probe where
  name := "drag-note"
  entry := "Store.moveNote, screenIcons, hitAt"
  n0 := 500
  maxN := 131072
  setup n := prep ({ marks := (pageMarksOf n n).toArray, nextId := n + 1 } : Marks.Store) fun s =>
    let pb : Raster.Geom.Box := ⟨0, 0, 612, 792⟩
    let id := if n % 4 == 0 then n - 1 else 3
    let s := s.moveNote pb id 5 (-7)
    let icons := s.screenIcons pb 0
    match icons.get? id with
    | some b => (icons.size == n / 2 && (s.hitAt pb 0 ⟨b.llx + 1, b.lly + 1⟩).isSome, icons.size)
    | none => (false, 0)

open LeanPdf.Shell.App in
/-- Edits of a file with `n` saved marks on 64-mark pages, each through the exports of the macOS app
(with the check for room and the undo history): a highlight, a comment on it, its note opened,
cancelled and deleted by the note editor's steps, a colour, a deletion, undo and redo. -/
def editMarksP : Probe where
  name := "edit-marks"
  entry := "FfiMarks edits, noteEvent, undoRedo, state"
  n0 := 500
  maxN := 65536
  setup n :=
    let pages := (n + 63) / 64
    let box : Raster.Geom.Box := ⟨0, 0, 612, 792⟩
    let store := Marks.Store.load (pageMarksOf 64 n)
    let h : Shell.FfiMarks.Handle := {
      doc := { boxes := Array.replicate pages box
               room := { annots := Array.replicate pages 64, boxes := Array.replicate pages box } }
      store, hist := .start store.marks }
    prep h fun h =>
      let r := do
        let (h, id) ← Shell.FfiMarks.addHighlight h 0 1 ⟨#[300, 700, 350, 710]⟩
        let (h, c) ← Shell.FfiMarks.addComment h id ""
        let (h, _, _) ← Shell.FfiMarks.noteEvent h 1 c ""
        let (h, _, _) ← Shell.FfiMarks.noteEvent h 6 0 ""
        let (h, _) ← Shell.FfiMarks.delete h c
        let (h, p) ← Shell.FfiMarks.addNote h 0 1 "edge" 0 ⟨#[5000, 5000]⟩
        let (h, _) ← Shell.FfiMarks.setText h p "text"
        let (h, _) ← Shell.FfiMarks.recolor h id 2
        let (h, _) ← Shell.FfiMarks.delete h 1
        let (h, _) ← Shell.FfiMarks.undoRedo h 1
        let (h, _) ← Shell.FfiMarks.undoRedo h 0
        pure h
      match r with
      | .ok h => (h.store.marks.size ≥ n && (Shell.FfiMarks.state h).size == 12, h.store.marks.size)
      | .error _ => (false, 0)

open LeanPdf.Shell.App in
/-- `n` notes at points read from a file, each point put where its icon is (`Marks.placedPoint`). -/
def readNotesP : Probe :=
  onDoc "read-store-points" "Save.readStore" 2048 65536 pointNotesDoc fun n d =>
    let s := Save.readStore d.doc d.limits
    (s.marks.size == n && s.nextId == n + 1 && !s.dirty, s.marks.size)

/-- The page a save probe with `n` marks opens. -/
def savePagesDoc (n : Nat) : ByteArray := kidsDoc ((n + 63) / 64)

open LeanPdf.Shell.App in
/-- The frames of a save with `n` marks and no work in the worker: the request with the store, the
update's plan, the check's request and its answer. -/
def saveFramesP : Probe where
  name := "save-frames"
  entry := "Protocol saveBuild, saveUpdate, strictCheck, checked"
  n0 := 500
  maxN := 65536
  setup n :=
    let ms := pageMarksOf 64 n
    let s := Shell.Worker.Protocol.StoreFacts.ofStore (Marks.Store.load ms)
    let ids := ms.map (·.id)
    let plan : Shell.Worker.Protocol.PlanFacts := {
      written := ids, gone := ids, rects := ids.map (·, ⟨0, 0, 14, 14⟩), pages := ids.map (·, 0) }
    prep (ms, s, plan) fun (ms, s, plan) =>
      let r := do
        let .saveBuild s _ _ ← requestOverWire (.saveBuild s "D:20260101000000Z" .empty) | none
        let .saveUpdate _ plan ← overWire (.saveUpdate .empty plan) | none
        let .strictCheck _ s plan ← requestOverWire (.strictCheck .empty (.ofStore s.toStore) plan) | none
        let .checked got ← overWire (.checked ms) | none
        some (s.marks.length + got.length + plan.pages.length)
      (r == some (3 * n), r.getD 0)

open LeanPdf.Shell.App in
/-- The two answers of a save with `n` marks, 64 to a page (`saveBuild` on the open document, then
`strictCheck` of the output). -/
def saveAnswersP : Probe :=
  onDoc "save-answers" "Serve.answer saveBuild, strictCheck" 128 16384 savePagesDoc fun n d =>
    let s := Shell.Worker.Protocol.StoreFacts.ofStore
      ({ marks := (pageMarksOf 64 n).toArray, nextId := n + 1 } : Marks.Store)
    match ask d (.saveBuild s "D:20260101000000Z" .empty) with
    | .saveUpdate u plan => match ask d (.strictCheck (d.doc.file.bytes ++ u) s plan) with
      | .checked got => (got.length == n && plan.count == n, u.size)
      | _ => (false, 0)
    | _ => (false, 0)

open LeanPdf.Shell.App in
/-- The preview of a file with `n` commented highlights, every one recoloured. -/
def previewP : Probe :=
  onDoc "preview-marks" "Serve.answer preview" 256 16384 objStmMarksDoc fun n d =>
    let s := Save.readStore d.doc d.limits
    let s := { s with marks := s.marks.map fun (m : Marks.Mark) => { m with color := .red } }
    match ask d (.preview (.ofStore s) "D:20260101000000Z") with
    | .preview (some u) => (s.marks.size == 2 * n && u.size > 50 * n, u.size)
    | _ => (false, 0)

open LeanPdf.Shell.App in
/-- A drawing of `n` strokes saved, read back and checked. -/
def saveInkP : Probe :=
  onDoc "save-ink" "Save.build" 256 16384 (fun _ => page1 "[0 0 612 792]" "") fun n d =>
    let strokes : List (List Raster.Geom.Pt) := (List.range n).map fun i =>
      let x : Rat := ((i % 100 * 6 : Nat) : Rat)
      let y : Rat := ((i / 100 % 100 * 7 : Nat) : Rat)
      [⟨x, y⟩, ⟨x + 3, y + 5⟩, ⟨x + 5, y⟩]
    let s := (({} : Marks.Store).add 0 .yellow (.ink strokes 2 60 (0, 0, 255))).1
    match Save.build d.limits d.doc s "D:20260101000000Z" ByteArray.empty with
    | .ok (out, got, k) => (got.length == 1 && k == 1, out.size)
    | .error _ => (false, 0)

open LeanPdf.Shell.App in
/-- A page with `n` marks of ours drawn from their appearance streams. -/
def renderMarksP : Probe where
  name := "render-marks"
  entry := "Api.renderPage (annotations)"
  n0 := 128
  maxN := 2048
  setup n :=
    let r := do
      let d ← (Api.openBytes (page1 "[0 0 612 792]" "")).toOption
      let s : Marks.Store := { marks := (pageMarksOf n n).toArray, nextId := n + 1 }
      let (out, _, _) ← (Save.build d.limits d.doc s "D:20260101000000Z" ByteArray.empty).toOption
      (Api.openBytes out { limits := { renderStepFactor := 1000000 } }).toOption
    match r with
    | none => pure (pure (false, 0))
    | some d => prep d fun d => match Api.renderPage d 0 1 with
      | .ok img => (img.data.data.any (· < 200), img.data.size)
      | .error _ => (false, 0)

open LeanPdf.Shell.App in
/-- The window of `n` pages: their places (also as the macOS app asks), those in view, the thumbnails
and a label looked up. -/
def pagesLayoutP : Probe where
  name := "pages-layout"
  entry := "FfiView.layoutW, View.wantedPages, Ffi.Sidebar thumbnails"
  n0 := 1000
  maxN := 262144
  setup n :=
    let sizes : Array (Nat × Nat) := (Array.range n).map fun i => (600 + i % 7, 800 + i % 5)
    let flat := sizes.foldl (fun b s => Shell.Ffi.Flat.putU64 (Shell.Ffi.Flat.putU64 b s.1) s.2)
      (Shell.Ffi.Flat.putU64 .empty n)
    let band := Shell.Ffi.Flat.putU64 (Shell.Ffi.Flat.putU64 flat (400 * n)) (400 * n + 900)
    -- One spread per row, 100 % at scaling 1, a canvas of 1400 x 900; then each page's box and rotation.
    let page : List Int := [0, 1, 0, 1, 612, 1, 792, 1, 0]
    let pages := (List.range n).foldl (fun b _ => page.foldl Shell.FfiView.putI64 b)
      (Shell.FfiView.enc [1, 1, 0, 4, 100, 1, 1, 1400, 900, 0, 0])
    prep (sizes, flat, band, pages, (Array.range n).map fun i => s!"p{i}")
        fun (sizes, flat, band, pages, labels) =>
      let (ps, _, h) := View.layoutRows sizes (View.spreads .odd n) 1400 900 false
      let seen := View.wantedPages ps (h / 2) (h / 2 + 900)
      let tops := Shell.Ffi.SidebarApi.thumbLayoutW flat
      let want := Shell.Ffi.SidebarApi.thumbsWanted band
      let places := Shell.FfiView.layoutW pages
      (ps.size == n && places.size == 8 * (5 + Shell.FfiView.placeInts * n) && !seen.isEmpty && tops.size == 8 * (n + 2) && want.size > 8 &&
        Links.gotoPage labels s!"P{n - 1}" == some (n - 1), h + seen.length)

/-! ### The capability monitor in a long session (task 29.23a)

Each probe runs an `App` program through the interpreter (`Run.lean`), so that the monitor is timed as
the viewer uses it; no file is touched. -/

open LeanPdf.Shell.Effect (App Grant MonitorConfig)

/-- The time of a program in a fresh interpreter: `prog` gives whether its answers were right and a
checksum; `refusals` is how many operations the monitor must have refused. -/
def monitorP (name entry : String) (cfg : MonitorConfig) (refusals : Nat → Nat)
    (backend : Nat → IO Shell.Run.Backend) (prog : Nat → App (Bool × Nat)) : Probe where
  name := name
  entry := entry
  n0 := 2500
  maxN := 160000
  setup n := return do
    let ctx ← Shell.Run.Ctx.new (← backend n) cfg
    let (ok, v) ← ctx.run (prog n)
    return (ok && (← ctx.state.get).mon.refusals == refusals n, v)

/-- The name of file `i`. -/
def sessionFile (i : Nat) : String := s!"/home/user/papers/file{i}.pdf"

/-- A backend whose drops and open dialogs answer with `sessionFile 0`, `sessionFile 1`, … up to `n`
files; every path is writable and every choice dialog is answered "no". -/
def sessionBackend (n : Nat) : IO Shell.Run.Backend := do
  let next ← IO.mkRef 0
  let take : IO String := do
    let i ← next.modifyGet fun i => (i, i + 1)
    return if i < n then sessionFile i else ""
  return { takeDrop := take, askOpen := fun _ => take, askChoice := fun _ => pure "no"
           writable := fun _ => pure true }

/-- Whether the monitor refused `p`. -/
def refused {α : Type} (p : App α) : App Bool :=
  App.tryCatch (do discard <| p; pure false) fun _ => pure true

/-- `n` files dropped on the window at once: all are taken, then the last is looked up. (The shim
takes at most `Drop.maxEntries` = 10,000 a drop; a session may have many drops.) -/
def dropP : Probe :=
  monitorP "drop-files" "Run.run takeDrop" {} (fun _ => 0) sessionBackend fun n => do
    let mut files : Array Grant := #[]
    for _ in [0:n + 1] do
      let some g ← App.perform .takeDrop | break
      files := files.push g
    let ok ← App.perform (.query .writable (sessionFile (n - 1)))
    return (ok && files.size == n, files.size)

/-- A session that opens `n` files one after the other. For each the grant is looked up (`askChoice`),
its path and its folder (`query`), and the monitor refuses to write to it, to read it through a grant
it did not mint, and to query a path it does not know. At the end the files-touched panel is made. -/
def sessionP : Probe :=
  monitorP "session-lookups" "Run.run askOpen, query, askChoice" {} (fun n => 3 * n) sessionBackend
    fun n => do
      let mut good := 0
      for i in [0:n] do
        let some g ← App.perform (.askOpen { title := "Open" }) | break
        let q ← App.perform (.query .writable g.path)
        let d ← App.perform (.query .writable (Shell.Effect.parentOf g.path))
        let a ← App.perform (.askChoice
          { title := "Save", msg := "", dflt := "no", buttons := [], grantKey := "yes" } (some g))
        let w ← refused (App.perform (.writeFile g ByteArray.empty))
        let r ← refused (App.perform (.readFile { g with source := .drop } 1 .inputBytes))
        let o ← refused (App.perform (.query .writable s!"/other/{i}"))
        if q && d && a == "no" && w && r && o then good := good + 1
      let rows := Shell.App.Menu.panelRows (← App.perform .filesTouched)
      return (good == n && rows.length == 2 * n, rows.length)

/-- `n` writes of the inspector directly inside its output folder. The folder does not exist, so each
passes the monitor and then fails; one outside it is refused. -/
def folderWritesP : Probe :=
  let dir := "/nonexistent-leanpdf/out"
  monitorP "folder-writes" "Run.run writeFile" { args := [dir], cliOutputs := true } (fun _ => 1)
    (fun _ => pure Shell.Run.Backend.default) fun n => do
      let g ← App.perform (.cliGrant dir true)
      let mut failed := 0
      for i in [0:n] do
        if ← refused (App.perform (.writeFile { g with path := s!"{dir}/page-{i}.svg" } ByteArray.empty)) then
          failed := failed + 1
      let out ← refused (App.perform (.writeFile { g with path := s!"{dir}/a/b.svg" } ByteArray.empty))
      let log ← App.perform .filesTouched
      return (failed == n && out && log.length == n, log.length)

/-- The probes of task 29.23. -/
def probes2923 : List Probe :=
  factsP "pages" 8000 32000 labelsDoc (fun n f => f.pages.length == n &&
    (f.pages.getLast?.map (·.label)) == some s!"p{n - 1}-1") (c0 := 32000) ++
  factsP "attachments" 2048 16384 attachmentsDoc (fun n f =>
    f.attachments.entries.length == min n 1024 && f.attachments.icons.length == min n 1024) (cap := 512) ++
  factsP "layers" 2048 2048 layersDoc (fun n f =>
    (f.layers.map fun l => (l.groups.length, l.offList.length)) == some (n, (n + 1) / 2)) ++
  factsP "marks" 1024 32768 objStmMarksDoc (fun n f => f.saved.length == n &&
    f.store.marks.length == 2 * n) (c0 := 8192) ++
  outlineP "flat" outlineDoc ++ outlineP "nested" nestedOutlineDoc ++
  indexP "lines" 50 ++ indexP "short-lines" 1 ++ [
  answerP "view-links" 256 2048 uriLinksDoc (.viewLinks 0) fun n r => match r with
    | .viewLinks l => l.length == n
    | _ => false,
  -- 29.29: links to names of a flat name tree (one walk of the tree per link took 28 s at 8,192), and
  -- links in an object stream that the document's cache does not hold (decoded once per link)
  answerP "view-links-named" 1024 8192 nameTreeLinksDoc (.viewLinks 0) fun n r => match r with
    | .viewLinks l => l.length == n && l.all fun x => match x.action with
      | .goto .. => true
      | _ => false
    | _ => false,
  onDoc "view-links-objstm" "Serve.answer" 256 8192 objStmLinksDoc
    (lim := { maxCachedObjStmBytes := 0 }) fun n d => match ask d (.viewLinks 0) with
      | .viewLinks l => (l.length == n, l.length)
      | _ => (false, 0),
  clientP "view-links-client" "Flat.links" 256 2048 uriLinksDoc (.viewLinks 0) fun n r => match r with
    | .viewLinks l => (l.length == n, (Shell.Ffi.Flat.links l).size)
    | _ => (false, 0),
  tilesP, layersPanelP,
  onDoc "layers-page" "Api.renderPage" 2048 2048 layersDoc (lim := { renderStepFactor := 1000000 })
    fun _ d => match Api.renderPage d 0 1 with
      | .ok img => (img.data.data.any (· < 100), img.data.size)
      | .error _ => (false, 0),
  onDoc "text-render" "Api.renderPage" 1000 262144 (fun n => page1 smallBox
      s!"BT /F1 5 Tf {gen (n / 50) fun i => s!"1 0 0 1 5 {gy i + 5} Tm ({String.ofList (List.replicate 50 'a')}) Tj "} ET")
    (lim := { renderStepFactor := 1000000 }) fun _ d => match Api.renderPage d 0 1 with
      | .ok img => (img.data.size == 4 * img.w * img.h, img.data.size)
      | .error _ => (false, 0),
  fontNeedsP, userOpenP,
  imagesP "images-raw" "/Width 8 /Height 8 /ColorSpace /DeviceGray /BitsPerComponent 8"
    ⟨Array.replicate 64 200⟩,
  imagesP "images-jbig2" "/Width 64 /Height 64 /ColorSpace /DeviceGray /BitsPerComponent 1 /Filter /JBIG2Decode"
    (JBIG2.whiteRegions 1 64 64),
  imagesP "images-jpx" "/Width 8 /Height 8 /ColorSpace /DeviceGray /BitsPerComponent 8 /Filter /JPXDecode"
    (JPX.tileGrid 1 1 1 0),
  dragNoteP, editMarksP, readNotesP, saveFramesP, saveAnswersP, previewP, saveInkP, renderMarksP,
  pagesLayoutP, dropP, sessionP, folderWritesP]

/-! ## Probes added by 29.30: the inspector's `pages` view

The view shows the number of links of each page. It looked up where every link leads, with a new
name-tree cache for each page: with one link per page, 8,192 pages took 53 s for a tree of one leaf
and 16 s for leaves of 64 names. Two probes, because a cache shared by all pages would be enough for
the first tree, not for the second (every lookup passes over the leaves before its own). The third is
the call window: an object stream that the document's cache does not hold is decoded once for the
document, not once for each page. -/

/-- `n` pages (objects `4 …`) with one link each (objects `n + 4 …`), the link of page `i` naming
string destination `N` + `i` in seven digits of a `/Names /Dests` tree (root object 3) with leaves of
`leaf` names (objects `2 n + 4 …`); the root is the only leaf when `leaf` is 0. -/
def namedPagesDoc (leaf n : Nat) : ByteArray :=
  let nm := fun i => "N" ++ pad 7 i
  let names := fun lo hi => gen (hi - lo) fun k => s!"({nm (lo + k)}) [{lo + k + 4} 0 R /Fit] "
  let leaves := if leaf == 0 then 0 else (n + leaf - 1) / leaf
  let root := if leaf == 0 then s!"<< /Names [{names 0 n}] >>"
    else s!"<< /Kids [{gen leaves fun j => s!"{2 * n + 4 + j} 0 R "}] >>"
  mkPdf (#[
    "<< /Type /Catalog /Pages 2 0 R /Names << /Dests 3 0 R >> >>".toUTF8,
    s!"<< /Type /Pages /MediaBox {smallBox} /Kids [{gen n fun i => s!"{i + 4} 0 R "}] /Count {n} >>".toUTF8,
    root.toUTF8] ++
    ((Array.range n).map fun i =>
      s!"<< /Type /Page /Parent 2 0 R /Annots [{n + 4 + i} 0 R] >>".toUTF8) ++
    ((Array.range n).map fun i =>
      s!"<< /Type /Annot /Subtype /Link /Rect [0 0 10 10] /Dest ({nm i}) >>".toUTF8) ++
    (Array.range leaves).map fun j =>
      let hi := min n ((j + 1) * leaf)
      s!"<< /Limits [({nm (j * leaf)}) ({nm (hi - 1)})] /Names [{names (j * leaf) hi}] >>".toUTF8)

/-- `n` pages (objects `3 …`) with one link each, the links in one object stream (object `n + 3`). -/
def objStmLinkPagesDoc (n : Nat) (box : String := smallBox) : ByteArray :=
  mkPdfXS (#[
    "<< /Type /Catalog /Pages 2 0 R >>".toUTF8,
    s!"<< /Type /Pages /MediaBox {box} /Kids [{gen n fun i => s!"{i + 3} 0 R "}] /Count {n} >>".toUTF8] ++
    (Array.range n).map fun i =>
      s!"<< /Type /Page /Parent 2 0 R /Annots [{n + 4 + i} 0 R] >>".toUTF8)
    ((Array.range n).map fun _ =>
      "<< /Type /Annot /Subtype /Link /Rect [0 0 10 10] /Dest [3 0 R /Fit] >>".toUTF8)

/-- The inspector's `pages` view (its text form) of a document of `n` pages with one link each. -/
def pagesViewP (name : String) (n0 maxN : Nat) (mk : Nat → ByteArray) (lim : Limits := {}) : Probe where
  name := name
  entry := "Views.Pages.pagesText"
  n0 := n0
  maxN := maxN
  setup n := prep (LeanPdf.parseWith lim (mk n)) fun r =>
    let ls := Shell.Views.Pages.pagesText "" lim r
    let rows := ls.filter (·.endsWith "  links 1")
    (rows.length == n, ls.length)

/-- The probes of task 29.30. -/
def probes2930 : List Probe := [
  pagesViewP "view-pages-named" 1024 65536 (namedPagesDoc 0),
  pagesViewP "view-pages-leaves" 1024 65536 (namedPagesDoc 64),
  pagesViewP "view-pages-objstm" 256 65536 (objStmLinkPagesDoc ·) { maxCachedObjStmBytes := 0 }]

/-! ## Probes added by 29.31: the root of the name tree, the pages, the `text` and `raster` views

`/Names` is an indirect dictionary that holds the whole `/Dests` tree. The root of the tree was
computed again for every name, which read all names again: 8,192 outline items took 26 s. One probe for
each function that hands the cache from name to name (the outline, the worker's links, `Api.pageLinks`).
`outline-pages` is the scan of the pages for each destination. The `text` and `raster` views decoded an
object stream that the document's cache does not hold once for each page. -/

/-- `n` names in a tree that is a direct dictionary in an indirect `/Names` (object 4); `items` makes
the objects from 6 on, which lead to the names `(N0)`, `(N1)`, …; the outline root is object 6. -/
def indirectNamesDoc (n : Nat) (pageExtra : String) (items : Array ByteArray) : ByteArray :=
  mkPdf (#[
    "<< /Type /Catalog /Pages 2 0 R /Names 4 0 R /Outlines 6 0 R >>".toUTF8,
    s!"<< /Type /Pages /MediaBox {smallBox} /Kids [3 0 R] /Count 1 >>".toUTF8,
    s!"<< /Type /Page /Parent 2 0 R {pageExtra} >>".toUTF8,
    s!"<< /Dests << /Names [{gen n fun i => s!"(N{i}) [3 0 R /Fit] "}] >> >>".toUTF8,
    "null".toUTF8] ++ items)

/-- `n` links on one page to the names of `indirectNamesDoc`. -/
def indirectNamesLinksDoc (n : Nat) : ByteArray :=
  indirectNamesDoc n s!"/Annots [{gen n fun i => s!"{i + 7} 0 R "}]" (#["null".toUTF8] ++
    (Array.range n).map fun i =>
      s!"<< /Type /Annot /Subtype /Link /Rect [0 0 10 10] /Dest (N{i}) >>".toUTF8)

/-- The outline root (object `root`) and `n` flat items after it, item `i` with destination `dest i`. -/
def flatOutline (root n : Nat) (dest : Nat → String) : Array ByteArray :=
  #[s!"<< /Type /Outlines /First {root + 1} 0 R /Last {root + n} 0 R /Count {n} >>".toUTF8] ++
  (Array.range n).map fun i =>
    s!"<< /Title (Item {i}) /Parent {root} 0 R {if i + 1 < n then s!"/Next {root + i + 2} 0 R " else ""}/Dest {dest i} >>".toUTF8

/-- An outline of `n` items that lead to the names of `indirectNamesDoc`. -/
def indirectNamesOutlineDoc (n : Nat) : ByteArray :=
  indirectNamesDoc n "" (flatOutline 6 n fun i => s!"(N{i})")

/-- `n` pages (objects `3 …`) and an outline of `n` items, item `i` leading to page `i`. -/
def outlinePagesDoc (n : Nat) : ByteArray :=
  mkPdf (#[
    s!"<< /Type /Catalog /Pages 2 0 R /Outlines {n + 3} 0 R >>".toUTF8,
    s!"<< /Type /Pages /MediaBox {smallBox} /Kids [{gen n fun i => s!"{i + 3} 0 R "}] /Count {n} >>".toUTF8] ++
    ((Array.range n).map fun _ => "<< /Type /Page /Parent 2 0 R >>".toUTF8) ++
    flatOutline (n + 3) n fun i => s!"[{i + 3} 0 R /Fit]")

/-- The inspector's `outline` view (its text form) of a document whose `n` items all lead to a page. -/
def outlineViewP (name : String) (n0 maxN : Nat) (mk : Nat → ByteArray) : Probe where
  name := name
  entry := "Views.Pages.outlineText"
  n0 := n0
  maxN := maxN
  setup n := prep (LeanPdf.parseWith {} (mk n)) fun r =>
    let ls := Shell.Views.Pages.outlineText "" {} r
    let rows := ls.filter fun l => (l.splitOn "page ").length == 2 && (l.splitOn "not a page").length == 1
    (rows.length == n, ls.length)

/-- An inspector view run on a document of `n` pages, with an empty document cache for object streams;
`mark` starts the line that the view prints for each page. -/
def windowViewP (name : String) (view : Shell.View) (mark : String) (n0 maxN : Nat)
    (mk : Nat → ByteArray) : Probe where
  name := name
  entry := s!"the {view.name} view"
  n0 := n0
  maxN := maxN
  setup n := do
    let limits : Limits := { maxCachedObjStmBytes := 0 }
    let bytes := mk n
    let input : Shell.Input :=
      { path := "x.pdf", size := bytes.size, bytes, result := LeanPdf.parseWith limits bytes,
        parseNanos := 0 }
    return do
      let out ← IO.mkRef {}
      let ctx ← Shell.Run.Ctx.new { stdout := pure (IO.FS.Stream.ofBuffer out) } {}
      let ok ← ctx.run (view.run { limits } input)
      let text := (String.fromUTF8? (← out.get).data).getD ""
      let rows := (text.splitOn "\n").filter (·.startsWith mark)
      return (ok && rows.length == n, text.length)

/-- The probes of task 29.31. -/
def probes2931 : List Probe := [
  outlineViewP "view-outline-indirect" 256 65536 indirectNamesOutlineDoc,
  answerP "view-links-indirect" 256 8192 indirectNamesLinksDoc (.viewLinks 0) fun n r => match r with
    | .viewLinks l => l.length == n && l.all fun x => match x.action with
      | .goto .. => true
      | _ => false
    | _ => false,
  onDoc "api-links-indirect" "Api.pageLinks" 256 2048 indirectNamesLinksDoc fun n d =>
    match Api.pageLinks d 0 with
    | .ok ls => (ls.length == n && allDests ls, ls.length + 1)
    | .error _ => (false, 0),
  outlineViewP "outline-pages" 32768 32768 outlinePagesDoc,
  windowViewP "view-text-objstm" Shell.Views.Text.view "--- page " 1024 65536
    (objStmLinkPagesDoc · "[0 0 4 4]"),
  windowViewP "view-raster-objstm" Shell.Views.Raster.view "page " 1024 8192
    (objStmLinkPagesDoc · "[0 0 4 4]")]

/-- Every probe. -/
def probes : List Probe :=
  baseline ++ newProbes ++ probes1333 ++ [cmapEntriesP, unterminatedP, unclosedHexP,
    cmapDuplicatesP, cmapSectionsP, badRunsP, failedHeadersP] ++ probes1356 ++ [patternCellP,
    longNumberP] ++ probes1358 ++ [writeMarksObjStmP, longTokensP] ++ [saveMarksPagesP, longStringP,
    saveLongTextP, shownStringP, actualTextCMapP, jpegScansP,
    jpegProgScansP, jpxTilesP, jbig2RegionsP, imageTableP] ++ probes298a ++ probes298b ++
  probes298c ++ probes2923 ++ probes2930 ++ probes2931

/-- Runs the suite: the number of failing probes. -/
def run : IO Nat := do
  let mut f := 0
  let ofThread := (← threadCpuNs).isSome
  let clock := if System.Platform.isWindows then "monotonic clock"
    else s!"processor time of the {if ofThread then "thread" else "process"}"
  IO.println s!"  scaling: t(2n) <= {ratioMax} x t(n), min of 3 runs ({clock}), n calibrated to t(n) >= {floorMs} ms"
  for p in probes do
    f := f + (← runProbe p)
  IO.println s!"  scaling: {probes.length} probes, {f} failing, \
    {(probes.filter (·.known.isSome)).length} tagged known"
  return f

end LeanPdf.Tests.Scaling
