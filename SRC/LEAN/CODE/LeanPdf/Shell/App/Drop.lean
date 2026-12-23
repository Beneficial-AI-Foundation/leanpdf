import LeanPdf.Core.Lex
import LeanPdf.Shell.App.Links

/-!
# Dropped files: from what the window system reports to the file that opens (issue #21)

No Plan.md section (an issue response, ledger Phase 28, Decision D28 (3)). The pure, Tk-free part
of drop to open in the Tk viewer. The shim (`SRC/NATIVE/c/tk_shim.c`) keeps the entries of the
last drop as bytes, each with its kind; the interpreter (`Run.Tk.takeDrop`) turns an entry into a
path here and mints the read-only grant. The viewer never sees an entry that gives no path. Then
`choose` says which of the files opens, or why none does (task 28.16).

* Kind 1, a **path** (Windows, aqua): as it is, if it is valid UTF-8 without a NUL byte.
* Kind 2, a line of a **`text/uri-list`** (X11; RFC 2483): only `file://` with an empty host or
  `localhost` and an absolute path (RFC 8089), percent escapes decoded. Refused: any other scheme
  or host, a broken escape, a NUL byte, a raw `?` or `#` (a query or a fragment: a file manager
  escapes them in a name), and a name that is not UTF-8.

**Which file opens** (`choose`, the rules of D28 (3), the same as `FileDrop.choose` of the macOS
app, with the same words): the first file whose name ends in `.pdf`, in any case, and that is no
folder. The file that is open already is not opened again; any other drop is refused, and the
status names its first file. Only names are looked at, never the content.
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

/-! ## Which file opens -/

/-- The most files of one drop that are looked up on disk to find one that is no folder. -/
def maxLookups : Nat := 100

/-- What the viewer does with the files of a drop. -/
inductive Choice (α : Type) where
  /-- The drop gave no file. -/
  | nothing
  /-- This file opens; `ignored` others were dropped with it. -/
  | take (file : α) (ignored : Nat)
  /-- Nothing opens; the status message says why. -/
  | refuse (why : String)
  deriving DecidableEq, Repr

/-- Whether a file name ends in `.pdf`, in any case. -/
def hasPdfName (name : String) : Bool := name.toLower.endsWith ".pdf"

/-- A path without the separators at its end (a folder may be dropped as `/a/b/`), so that it has a
last component; a path of separators only stays as it is. -/
def noEndSeparator (path : String) : String :=
  let l := path.toList.reverse.dropWhile (System.FilePath.pathSeparators.contains ·)
  if l.isEmpty then path else String.ofList l.reverse

/-- A file's name as a status message shows it: controls, bidi overrides and line separators become
spaces, and at most `Links.maxTitle` characters are shown. -/
def shownName (name : String) : String :=
  String.ofList ((name.toList.take Links.maxTitle).map fun c =>
    if Links.unsafeChar c || c.toNat == 0x2028 || c.toNat == 0x2029 then ' ' else c)

/-- `2 other files ignored`. -/
def ignoredText (n : Nat) : String :=
  if n == 1 then "1 other file ignored" else s!"{n} other files ignored"

/-- The status after a file named `name` opened and `ignored` others did not. -/
def openedText (name : String) (ignored : Nat) : String :=
  s!"opened {shownName name}; {ignoredText ignored}"

/-- The status after a drop that gave no file: nothing in it is a file on this computer, or it was
over a bound of the shim, which then keeps none of it. -/
def nothingText : String :=
  "nothing could be opened: no files on this computer were dropped, or too many at once"

/-- The status after a drop while a dialog of the viewer is up. -/
def busyText : String := "cannot open a dropped file while a dialog is open"

/-- **Which file of a drop opens**: the first one whose name ends in `.pdf` and that is no folder
(at most `maxLookups` are looked up), unless it is the open file. `name` gives a file's name,
`isFolder` and `isOpen` ask about a file; the function is generic in how they ask (the viewer asks
through its capability monitor, the checks below use the identity monad). -/
def choose.{u} {m : Type → Type u} [Monad m] {α : Type} (name : α → String)
    (isFolder isOpen : α → m Bool) (files : List α) : m (Choice α) := do
  let first :: rest := files | return .nothing
  let ignored := rest.length
  let others := if ignored == 0 then "" else s!"; {ignoredText ignored}"
  let candidates := (files.filter fun f => hasPdfName (name f)).take maxLookups
  match ← candidates.findM? fun f => return !(← isFolder f) with
  | some f =>
    if ← isOpen f then return .refuse s!"{shownName (name f)} is already open{others}"
    return .take f ignored
  | none =>
    let why := if ← isFolder first then "it is a folder" else "not a PDF file"
    return .refuse s!"cannot open {shownName (name first)}: {why}{others}"

/-- `choose` on names (for the checks below): a name with a `/` at its end is a folder, and
`open.pdf` is the open file. -/
private def pick (files : List String) : Choice String :=
  Id.run (choose noEndSeparator (fun f => pure (f.endsWith "/")) (fun f => pure (f == "open.pdf"))
    files)

#guard pick [] == .nothing
#guard pick ["a.pdf"] == .take "a.pdf" 0
#guard pick ["a.PdF"] == .take "a.PdF" 0
#guard pick ["a.txt"] == .refuse "cannot open a.txt: not a PDF file"
#guard pick ["a.pdf.txt"] == .refuse "cannot open a.pdf.txt: not a PDF file"
#guard pick ["pdf"] == .refuse "cannot open pdf: not a PDF file"
#guard pick ["d/"] == .refuse "cannot open d: it is a folder"
#guard pick ["d.pdf/"] == .refuse "cannot open d.pdf: it is a folder"
#guard pick ["d.pdf/", "a.txt", "b.pdf", "c.pdf"] == .take "b.pdf" 3
#guard pick ["a.txt", "b.pdf"] == .take "b.pdf" 1
#guard pick ["a.txt", "d.pdf/"] == .refuse "cannot open a.txt: not a PDF file; 1 other file ignored"
#guard pick ["d/", "a.txt", "b"] == .refuse "cannot open d: it is a folder; 2 other files ignored"
#guard pick ["open.pdf"] == .refuse "open.pdf is already open"
#guard pick ["open.pdf", "b.pdf"] == .refuse "open.pdf is already open; 1 other file ignored"
#guard pick ["b.pdf", "open.pdf"] == .take "b.pdf" 1
-- The bound on the questions about folders: the file after 100 folders is not looked at, and the
-- refusal asks once more, about the first file.
#guard pick (List.replicate 99 "d.pdf/" ++ ["b.pdf"]) == .take "b.pdf" 99
#guard pick (List.replicate 100 "d.pdf/" ++ ["b.pdf"]) ==
  .refuse "cannot open d.pdf: it is a folder; 100 other files ignored"
#guard (Id.run ((choose (m := StateM Nat) id (fun _ => do modify (· + 1); return true)
  (fun _ => pure false) (List.replicate 500 "d.pdf")).run 0)).2 == maxLookups + 1
-- Names in a status: no control, no bidi override, bounded.
#guard pick ["a\u202eb\nc\u2028.txt"] == .refuse "cannot open a b c .txt: not a PDF file"
#guard (shownName ("".pushn 'x' 1000)).length == Links.maxTitle
#guard openedText "a\tb.pdf" 1 == "opened a b.pdf; 1 other file ignored"
#guard openedText "b.pdf" 2 == "opened b.pdf; 2 other files ignored"
#guard noEndSeparator "/a/b//" == "/a/b" && noEndSeparator "/" == "/" && noEndSeparator "" == ""

end LeanPdf.Shell.App.Drop
