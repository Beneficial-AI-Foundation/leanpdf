/-!
# Paths of files on Windows and elsewhere (task 30.17b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §4.3. Pure. The lean-gtk viewer keeps every path as text with `/`
between the parts: `/home/a.pdf`, on Windows `C:/docs/a.pdf` or `//server/share/a.pdf`. lean-gtk gives the names of dropped
and chosen files in this form, and Windows takes it. Whether the rules of Windows hold is an argument, so the checks below
hold for both on every system.

A path with a drive but no `/` behind it (`C:a.pdf`), or with `/` but no drive (`/a.pdf`), depends on the current folder of a
drive: on Windows neither is absolute here. Nor are the names of devices, `//?/…` and `//./…`.
-/

namespace LeanPdf.Shell.App.Paths

/-- The path with `/` between its parts. Elsewhere than on Windows a `\` is a part of a name and stays. -/
def slashes (windows : Bool) (p : String) : String := if windows then p.map fun c => if c == '\\' then '/' else c else p

/-- The root that an absolute path begins with, and its other parts: `/`, `C:/` or `//server/share/`. -/
def split (windows : Bool) (p : String) : Option (String × List String) :=
  let parts (cs : List Char) : List String := ((String.ofList cs).splitOn "/").filter (!·.isEmpty)
  match windows, (slashes windows p).toList with
  | false, '/' :: rest => some ("/", parts rest)
  | true, d :: ':' :: '/' :: rest => if d.isAlpha then some (String.ofList [d, ':', '/'], parts rest) else none
  | true, '/' :: '/' :: c :: rest => match c == '/', (String.ofList (c :: rest)).splitOn "/" with
    | false, server :: share :: more =>
      if share.isEmpty || server == "." || server == "?" then none else some (s!"//{server}/{share}/", more.filter (!·.isEmpty))
    | _, _ => none
  | _, _ => none

/-- Whether the path names the same file whatever the current folder is. -/
def isAbsolute (windows : Bool) (p : String) : Bool := (split windows p).isSome

#guard isAbsolute false "/a" && isAbsolute false "/" && !isAbsolute false "a" && !isAbsolute false "C:/a" && !isAbsolute false ""
#guard ["C:/", "c:\\a.pdf", "C:/a\\b", "//server/share", "\\\\server\\share\\a.pdf"].all (isAbsolute true ·)
#guard ["", "a.pdf", "/a.pdf", "\\a.pdf", "C:", "C:a.pdf", "1:/a", "//server", "//server/", "///a/b", "\\\\?\\C:\\a.pdf",
  "\\\\.\\pipe\\a", "//./NUL"].all (!isAbsolute true ·)

/-- Whether the path is absolute and has the form in which the viewer keeps it. -/
def isPlain (windows : Bool) (p : String) : Bool := isAbsolute windows p && slashes windows p == p

#guard isPlain true "C:/a" && !isPlain true "C:\\a" && isPlain false "/a\\b"

/-- Whether the path is absolute, has the form in which the viewer keeps it, and names each folder on the way once: no
doubled `/`, none at the end, no `.` and no `..`. Only of such a path is `up` the folder above, also in the text. -/
def isTidy (windows : Bool) (p : String) : Bool :=
  match split windows p with
  | none => false
  | some (root, parts) =>
    -- A share may be named without the `/`.
    (p == root ++ "/".intercalate parts || (parts.isEmpty && root.startsWith "//" && p ++ "/" == root)) &&
      parts.all fun n => n != "." && n != ".."

#guard ["/", "/a", "/a/b.pdf", "/a\\b", "/.a/..b"].all (isTidy false ·)
#guard ["", "a", "//a", "/a//b", "/a/", "/a/./b", "/a/../b", "/..", "C:/a"].all (!isTidy false ·)
#guard ["C:/", "C:/a/b", "//s/t", "//s/t/a"].all (isTidy true ·)
#guard ["C:\\a", "C:/a//b", "C:/a/", "C:/a/../b", "//s/t//a", "\\\\s\\t", "/a"].all (!isTidy true ·)

/-- **The folder above**; none above `/`, the root of a drive and a share of a server, and none for a path that is not
absolute. -/
def up (windows : Bool) (p : String) : Option String :=
  match split windows p with
  | none | some (_, []) => none
  | some (root, parts) => some <| match parts.dropLast with
    -- A share is named without the `/`, a drive only with it.
    | [] => if root.startsWith "//" then (root.dropEnd 1).toString else root
    | above => root ++ "/".intercalate above

#guard up false "/a/b" == some "/a" && up false "/a/b/" == some "/a" && up false "/a" == some "/" && up false "/" == none &&
  up false "a/b" == none && up false "/a\\b" == some "/"
#guard up true "C:/a/b" == some "C:/a" && up true "C:\\a\\b" == some "C:/a" && up true "C:/a/" == some "C:/" &&
  up true "C:/" == none && up true "C:\\" == none && up true "C:" == none
#guard up true "//s/t/a/b" == some "//s/t/a" && up true "\\\\s\\t\\a" == some "//s/t" && up true "//s/t" == none &&
  up true "//s/t/" == none && up true "//s" == none

/-- The names that Windows keeps for devices, in every folder and with every ending: `con`, `nul.pdf`. -/
def devices : List String :=
  ["CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$"] ++
    ["COM", "LPT"].flatMap fun d => "0123456789¹²³".toList.map d.push

/-- Whether Windows keeps the name for a device. -/
def isDevice (name : String) : Bool :=
  devices.contains (((name.takeWhile (· != '.')).toString.trimAsciiEnd).toString.toUpper)

#guard ["CON", "con", "Nul.pdf", "aux .txt", "COM1", "lpt9.tar.gz", "com¹", "conin$"].all isDevice
#guard ["", "console.pdf", "a.con", "COM", "COM10", "CO N", "_CON"].all (!isDevice ·)

/-- The characters, besides controls, that a name on Windows cannot have. `:` would name a second stream of a file. -/
def forbidden : List Char := ['<', '>', ':', '"', '/', '\\', '|', '?', '*']

/-- Whether Windows drops the end of the name, so that it would stand for another one. -/
def endIsLost (name : String) : Bool := name.endsWith "." || name.endsWith " "

/-- **Why Windows cannot have a file with this name**; elsewhere nothing is wrong with it. -/
def nameProblem (windows : Bool) (name : String) : Option String :=
  if !windows then none
  else if name.any fun c => forbidden.contains c || c.toNat < 32 then
    some "a name on Windows has none of these: \\ / : * ? \" < > |"
  else if endIsLost name then some "a name on Windows does not end with a dot or a space"
  else if isDevice name then some "Windows keeps this name for a device; choose another one"
  else none

#guard ["a.pdf", "ü b.pdf", ".hidden", "a.b.c", " a"].all (nameProblem true · == none)
#guard ["a.pdf:stream", "a:b", "a\\b", "C:\\a.pdf", "a?.pdf", "a\tb", "a.pdf.", "a.pdf ", "..", "NUL", "con.pdf"].all
  (nameProblem true · != none)
#guard ["a:b", "a\\b", "a.", "CON", "a "].all (nameProblem false · == none)

/-- **A name that a document proposes for a file, made fit for Windows**: other signs for those it cannot have, no dot or
space at the end, and `_` before the name of a device. -/
def fitName (windows : Bool) (name : String) : String :=
  if !windows || name.isEmpty then name
  else
    let name := name.map fun c => if forbidden.contains c || c.toNat < 32 then '_' else c
    let name := (name.dropEndWhile fun c => c == '.' || c == ' ').toString
    if name.isEmpty then "file" else if isDevice name then "_" ++ name else name

#guard fitName true "a.pdf" == "a.pdf" && fitName true "a.txt:hidden" == "a.txt_hidden" && fitName true "CON" == "_CON" &&
  fitName true "nul.txt" == "_nul.txt" && fitName true "x. ." == "x" && fitName true "..." == "file" && fitName true "" == ""
#guard ["CON", "a:b", "x.", "COM1.txt ", "\\\\s\\t", "?", "NUL ."].all fun n => nameProblem true (fitName true n) == none
#guard fitName false "CON:x." == "CON:x."

end LeanPdf.Shell.App.Paths
