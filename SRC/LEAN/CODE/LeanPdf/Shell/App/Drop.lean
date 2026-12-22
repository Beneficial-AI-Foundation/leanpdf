import LeanPdf.Core.Lex

/-!
# Dropped files: from what the window system reports to a path (task 28.15, issue #21)

No Plan.md section (an issue response, ledger Phase 28, Decision D28 (3)). The pure, Tk-free part
of drop to open in the Tk viewer. The shim (`SRC/NATIVE/c/tk_shim.c`) keeps the entries of the
last drop as bytes, each with its kind; the interpreter (`Run.Tk.takeDrop`) turns an entry into a
path here and mints the read-only grant. The viewer never sees an entry that gives no path.

* Kind 1, a **path** (Windows, aqua): as it is, if it is valid UTF-8 without a NUL byte.
* Kind 2, a line of a **`text/uri-list`** (X11; RFC 2483): only `file://` with an empty host or
  `localhost` and an absolute path (RFC 8089), percent escapes decoded. Refused: any other scheme
  or host, a broken escape, a NUL byte, a raw `?` or `#` (a query or a fragment: a file manager
  escapes them in a name), and a name that is not UTF-8.
-/

namespace LeanPdf.Shell.App.Drop

open LeanPdf.Core.Lex (hexVal?)

/-- The most bytes of one entry that are looked at; a longer one gives no path. -/
def maxEntryBytes : Nat := 65536

/-- The most entries of one drop: `DROP_MAX_ENTRIES` of `SRC/NATIVE/c/tk_shim.c`, which refuses a
drop with more. -/
def maxEntries : Nat := 10000

/-- An ASCII capital letter as its small one, any other byte as it is. -/
def lower (b : UInt8) : UInt8 := if 65 ≤ b && b ≤ 90 then b + 32 else b

/-- The bytes of a URI path with its percent escapes decoded, appended to `acc`; `none` for a
broken escape, a NUL byte (escaped or not) and a raw `?` or `#`. -/
def decode (acc : ByteArray) : List UInt8 → Option ByteArray
  | [] => some acc
  | b :: rest =>
    if b == 37 then
      match rest with
      | h :: l :: rest' =>
        match hexVal? h, hexVal? l with
        | some h, some l =>
          let c := h * 16 + l
          if c == 0 then none else decode (acc.push c) rest'
        | _, _ => none
      | _ => none
    else if b == 0 || b == 63 || b == 35 then none
    else decode (acc.push b) rest

/-- The path of a dropped plain path (kind 1). -/
def plainPath? (bytes : ByteArray) : Option String :=
  if bytes.size == 0 || bytes.size > maxEntryBytes || bytes.toList.contains 0 then none
  else String.fromUTF8? bytes

/-- The path of one line of a `text/uri-list` (kind 2). -/
def uriPath? (bytes : ByteArray) : Option String :=
  if bytes.size > maxEntryBytes then none
  else
    let l := bytes.toList
    if (l.take 7).map lower != "file://".toUTF8.toList then none
    else
      let rest := l.drop 7
      let host := (rest.takeWhile (· != 47)).map lower
      let path := rest.dropWhile (· != 47)
      if path.isEmpty || !(host.isEmpty || host == "localhost".toUTF8.toList) then none
      else (decode ByteArray.empty path).bind String.fromUTF8?

/-- The path of an entry of the shim's queue by its kind. -/
def entryPath? (kind : UInt32) (bytes : ByteArray) : Option String :=
  if kind == 1 then plainPath? bytes
  else if kind == 2 then uriPath? bytes
  else none

/-- `uriPath?` of a text (for the checks below). -/
private def uri (s : String) : Option String := uriPath? s.toUTF8

#guard uri "file:///home/u/a.pdf" == some "/home/u/a.pdf"
#guard uri "file://localhost/a.pdf" == some "/a.pdf"
#guard uri "FILE://LocalHost/A.PDF" == some "/A.PDF"
#guard uri "file:///a%20b%23%3f%25.pdf" == some "/a b#?%.pdf"
#guard uri "file:///%C3%A9t%c3%a9.pdf" == some "/été.pdf"
#guard uri "file:///été.pdf" == some "/été.pdf"
#guard uri "file:///a+b&c.pdf" == some "/a+b&c.pdf"
#guard uri "file:////srv/a.pdf" == some "//srv/a.pdf"
#guard uri "file://other/a.pdf" == none
#guard uri "file://localhost.evil/a.pdf" == none
#guard uri "file://localhost" == none
#guard uri "file://" == none
#guard uri "file:/a.pdf" == none
#guard uri "file:a.pdf" == none
#guard uri "/a.pdf" == none
#guard uri "" == none
#guard uri "http://example.org/a.pdf" == none
#guard uri "xfile:///a.pdf" == none
#guard uri " file:///a.pdf" == none
#guard uri "file:///a%2" == none
#guard uri "file:///a%" == none
#guard uri "file:///a%zz.pdf" == none
#guard uri "file:///a%00.pdf" == none
#guard uri "file:///a.pdf?x" == none
#guard uri "file:///a.pdf#p2" == none
#guard uri "file:///%ff.pdf" == none
#guard uri ("file:///" ++ "".pushn 'a' maxEntryBytes) == none
-- Decoded once only.
#guard uri "file:///a%2541.pdf" == some "/a%41.pdf"
#guard plainPath? "C:\\Users\\u\\a b%20.pdf".toUTF8 == some "C:\\Users\\u\\a b%20.pdf"
#guard plainPath? ByteArray.empty == none
#guard plainPath? ⟨#[47, 0, 97]⟩ == none
#guard plainPath? ⟨#[47, 255]⟩ == none
#guard entryPath? 1 "file:///a".toUTF8 == some "file:///a"
#guard entryPath? 2 "file:///a".toUTF8 == some "/a"
#guard entryPath? 0 "/a".toUTF8 == none

end LeanPdf.Shell.App.Drop
