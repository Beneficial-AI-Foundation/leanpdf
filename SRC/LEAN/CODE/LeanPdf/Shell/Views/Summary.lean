import LeanPdf.Shell.Views.Common

/-!
# `summary` view (default)

Path, size, header offset and version, parse result and parse time, and how the document
opened (task 2.11): `open: strict|repaired|failed`, xref revisions, object (entry) count,
root reference, encryption. The text form keeps the exact phrase `<N> bytes` on the `size:`
line: the differential runner (task 0.7) extracts it.
-/

namespace LeanPdf.Shell.Views.Summary

open LeanPdf.Shell

/-- `major.minor` of a header version. -/
def renderVersion : Option (Nat × Nat) → String
  | some (major, minor) => s!"{major}.{minor}"
  | none => "unknown"

/-- How the document opened: `strict`, `repaired` or `failed`. -/
def openMode (r : Except Error Document) : String :=
  match r with
  | .ok d => if d.repaired then "repaired" else "strict"
  | .error _ => "failed"

/-- The `header:` line. When the parse failed, the file's own `%PDF-x.y` header is still shown
(`Parse.findHeader`, as the parser looks for it): a file that is damaged after its header does
not say `not found`. A file that was not read (larger than `Limits.maxInputBytes`) was not
checked. -/
def headerLine (i : Input) : String :=
  match i.result with
  | .ok d => s!"header:     offset {d.headerOffset}, version {renderVersion d.version}"
  | .error _ =>
    if i.bytes.isEmpty && i.size > 0 then "header:     not checked (the file was not read)"
    else match Parse.findHeader i.bytes with
      | some off =>
        let v := Parse.readVersion i.bytes (off + Parse.headerMagic.length)
        s!"header:     offset {off}, version {renderVersion v}"
      | none => "header:     not found"

/-- An input of `size` bytes, `bytes` read, whose parse failed with `e` (for the checks). -/
private def failedInput (bytes : ByteArray) (size : Nat) (e : Error) : Input :=
  { path := "a.pdf", size, bytes, result := .error e, parseNanos := 0 }

#guard headerLine (failedInput "%PDF-1.4\n".toUTF8 9 (.cycle 0 "xref /Prev cycle")) ==
  "header:     offset 0, version 1.4"
#guard headerLine (failedInput "hello".toUTF8 5 (.malformed 0 "missing %PDF header")) ==
  "header:     not found"
#guard headerLine (failedInput ByteArray.empty 1073741825 (.limitExceeded .inputBytes)) ==
  "header:     not checked (the file was not read)"

/-- Text form of the summary. -/
def text (i : Input) : List String :=
  let header := headerLine i
  let parse :=
    match i.result with
    | .ok _ => "parse:      ok"
    | .error e => s!"parse:      error: {renderError e}"
  [ s!"file:       {i.path}"
  , s!"size:       {i.size} bytes"
  , header
  , parse
  , s!"open:       {openMode i.result}" ]
  ++ (match i.result with
      | .ok d =>
        [ s!"revisions:  {d.revisions}"
        , s!"objects:    {d.objectCount}"
        , s!"root:       {d.root.1} {d.root.2} R"
        , s!"encrypted:  {d.encrypted}" ]
      | .error _ => [])
  ++ [ s!"parse time: {formatMs i.parseNanos} ms" ]

/-- Single-line JSON form of the summary. -/
def json (i : Input) : String :=
  let (revs, objs, root, enc) : String × String × String × String :=
    match i.result with
    | .ok d => (toString d.revisions, toString d.objectCount,
        jsonString s!"{d.root.1} {d.root.2} R", toString d.encrypted)
    | .error _ => ("null", "null", "null", "null")
  let (ok, off, ver, err) : String × String × String × String :=
    match i.result with
    | .ok d =>
      let ver := match d.version with
        | some (major, minor) => jsonString s!"{major}.{minor}"
        | none => "null"
      ("true", toString d.headerOffset, ver, "null")
    | .error e => ("false", "null", "null", jsonString (technicalError e))
  jsonObject
    [ ("path", jsonString i.path), ("bytes", toString i.size), ("ok", ok),
      ("headerOffset", off), ("version", ver), ("error", err),
      ("open", jsonString (openMode i.result)), ("revisions", revs), ("objects", objs),
      ("root", root), ("encrypted", enc),
      ("parseMs", formatMs i.parseNanos) ]

/-- The `summary` view. -/
def view : View where
  name := "summary"
  description := "path, size, header, parse result, open mode (strict/repaired), revisions, objects, root, parse time (default)"
  run cfg i := do
    if cfg.json then Cli.println (json i)
    else (text i).forM Cli.println
    pure true

end LeanPdf.Shell.Views.Summary
