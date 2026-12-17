import LeanPdf.Api
import LeanPdf.Shell.Worker.Client
import LeanPdf.Shell.Worker.Serve
import LeanPdf.Shell.Worker.ExeName
import LeanPdf.Shell.App.Viewer
import LeanPdf.Shell.Ffi.Flat

/-!
# Outline and link addresses shown alike (task 22.5, review finding D2)

Plan.md §8 (links and outline: a URI is shown, never followed). The fixture
`SRC/TEST/fixtures-uri/nonascii-uri.pdf` (`gen.py`) has two URI links and two URI outline items
with the same two addresses: `https://x.org/caf` followed by byte 0xE9, and by bytes 0xC3 0xA9.
A URI is a byte string (ISO 32000-2 §12.6.4.8), shown by `Links.uriText`: printable ASCII as is,
every other byte `%XX`. Before 22.5 the worker's outline decoded the address as a text string
first (`Api.textString`) and showed byte 0xE9 as `%C3%A9`; the link and the in-process outline
showed `%E9`. This suite checks that every path shows each address alike:

* in process: `Links.pageLinks` (links) and `Links.outlineEntries` (outline);
* through the API and the protocol without a process: `Api.outline` / `Api.pageLinks` →
  `Serve.target` → the `outline` / `links` response codec round trip → the Tk viewer's
  `Viewer.entryOfItem` and the C API's `Ffi.Flat.entryOfItem` (the macOS app's outline);
* through the real worker (`.lake/build/bin/worker`): `outline` and `viewLinks` answers, shown by
  `Viewer.entryOfItem` / `Flat.entryOfItem` and `Viewer.linkOfWire`.
-/

namespace LeanPdf.Tests.UriShown

open LeanPdf LeanPdf.Core
open LeanPdf.Shell.App
open LeanPdf.Shell.Worker
open LeanPdf.Shell.Worker.Protocol (Request Response)

/-- Reports a failed check; 1 on failure. -/
def check (what : String) (ok : Bool) : IO Nat := do
  if ok then return 0
  IO.println s!"  FAIL uri-shown: {what}"
  return 1

/-- The two addresses as shown, in fixture order. -/
def expected : List Links.Action :=
  [.uri "https://x.org/caf%E9", .uri "https://x.org/caf%C3%A9"]

/-- The URI shown by an action, for failure messages. -/
def shown : Links.Action → String
  | .uri s => s
  | a => reprStr a

/-- A response through the protocol codec (`encodeFrame`, `decodeFrame`), as the pipe carries it. -/
def roundTrip (r : Response) : Option Response :=
  match Protocol.decodeFrame Protocol.response (1 <<< 24) (Protocol.encodeFrame Protocol.response r) 0 with
  | .ok m _ => some m
  | _ => none

/-- Checks one list of shown actions against `expected`. -/
def checkShown (what : String) (got : List Links.Action) : IO Nat :=
  check s!"{what} shows {got.map shown}, expected {expected.map shown}" (got == expected)

/-- Run the suite. -/
def run : IO Nat := do
  let mut f := 0
  let bytes ← IO.FS.readBinFile "SRC/TEST/fixtures-uri/nonascii-uri.pdf"
  let some d := (Api.openBytes bytes).toOption | check "nonascii-uri.pdf opens" false
  -- In process.
  f := f + (← checkShown "in-process links (Links.pageLinks)"
    ((Links.pageLinks d.doc d.limits 0).toList.map (·.action)))
  f := f + (← checkShown "in-process outline (Links.outlineEntries)"
    ((Links.outlineEntries d.doc d.limits).map (·.action)))
  -- The API keeps the bytes: one character per byte.
  let raw : List Api.Target := (Api.outline d).map (·.target)
  f := f + (← check "Api.outline carries the URI bytes one character per byte"
    (match raw with
      | [Api.Target.uri a, Api.Target.uri b] => a == Api.byteString ("https://x.org/caf".toUTF8.toList ++ [0xE9]) &&
          b == Api.byteString ("https://x.org/caf".toUTF8.toList ++ [0xC3, 0xA9])
      | _ => false))
  -- Through the protocol codec, without a process.
  let items : List Protocol.OutlineItem := (Api.outline d).map fun it =>
    { title := it.title, depth := it.depth, target := Serve.target it.target, count := it.count }
  match roundTrip (.outline items) with
  | some (.outline items') =>
    f := f + (← checkShown "Tk viewer, outline through the codec (Viewer.entryOfItem)"
      (items'.map (Shell.App.Viewer.entryOfItem · |>.action)))
    f := f + (← checkShown "C API, outline through the codec (Flat.entryOfItem)"
      (items'.map (Shell.Ffi.Flat.entryOfItem · |>.action)))
  | _ => f := f + (← check "outline response round trip" false)
  match Api.pageLinks d 0 with
  | .ok ls =>
    let wire : List Protocol.Link := ls.map fun l => { rect := l.rect, target := Serve.target l.target }
    match roundTrip (.links wire) with
    | some (.links ls') =>
      f := f + (← checkShown "Api.pageLinks through the codec (Viewer.actionOfTarget)"
        (ls'.map (Shell.App.Viewer.actionOfTarget ·.target)))
    | _ => f := f + (← check "links response round trip" false)
  | .error e => f := f + (← check s!"Api.pageLinks: {e.message}" false)
  -- Through the real worker.
  let p : System.FilePath := ".lake/build/bin" / LeanPdf.Shell.Worker.workerFileName
  unless ← p.pathExists do
    return f + (← check "worker executable at .lake/build/bin/worker (run `lake build worker`)" false)
  let c ← spawn (← IO.FS.realPath p)
  match ← c.request (.openDoc bytes true) with
  | .ok (.docInfo 1 _ _) => pure ()
  | _ => f := f + (← check "the worker opens nonascii-uri.pdf" false)
  match ← c.request .outline with
  | .ok (.outline ws) =>
    f := f + (← checkShown "Tk viewer, worker outline (Viewer.entryOfItem)"
      (ws.map (Shell.App.Viewer.entryOfItem · |>.action)))
    f := f + (← checkShown "C API, worker outline (Flat.entryOfItem)"
      (ws.map (Shell.Ffi.Flat.entryOfItem · |>.action)))
  | _ => f := f + (← check "worker outline answer" false)
  match ← c.request (.viewLinks 0) with
  | .ok (.viewLinks ls) =>
    f := f + (← checkShown "Tk viewer, worker links (Viewer.linkOfWire)"
      (ls.map (Shell.App.Viewer.linkOfWire 1 · |>.action)))
  | _ => f := f + (← check "worker viewLinks answer" false)
  c.close
  return f

end LeanPdf.Tests.UriShown
