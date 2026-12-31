import LeanPdf.Shell.Run
import LeanPdf.Shell.Run.Date
import LeanPdf.Shell.Run.FileMode
import LeanPdf.Shell.Run.Opener
import LeanPdf.Shell.App.Drop

/-!
# The macOS backend of the interpreter (tasks 30.16a, 30.16b)

Phase 30, Decision D30 (2) of the ledger; `SRC/DOC/gtk-shell-design.md` §2, §4.1 and Appendix A.

An interpreter module (`LeanPdf.Shell.Run.*`, where the capability scan allows raw IO): the fields of
`Run.Backend` for the lean-gtk viewer on macOS. `Run/Display.lean` is the same for X11. The C under it is
lean-gtk's AppKit shim, `c/macos/lgtk_appkit.m`, behind its bridge `c/macos/lgtk_appkit_lean.c`. Both are
compiled by `SRC/NATIVE/macos/gtk/build.sh`, not by Lake. The sound shim is not linked.

* **Own `@[extern]`s, no import of lean-gtk**, for the reasons in `Run/Display.lean`.
  `SRC/LEAN/TOOLS/capscan.lean` compares each type with the declaration in lean-gtk's `Driver.Mac`. It counts
  a type of the project by the last part of its name, so the two abbreviations `Rows` have lean-gtk's name.
  The module builds everywhere; only the script links it.
* **One window.** The shim has one, and says so by an error when a second one is asked for.
* **Bounds.** The bridge checks the sizes of the window, the frames, the title and the replies again. This
  module refuses before that what would be cut or read wrongly on the way to C.
* **Files that the system names.** Three answers name files that the monitor makes grants of
  (`WindowCall.mints`), and each is read out of the shim's reply at one place here:
  `chosen` reads what a file panel of macOS gives when it is polled, `given` the files of a drop on the
  window, and `handed` the files that the user opened with the app. What is trusted: that AppKit and the shim report
  as chosen only what the user confirmed in the panel, as dropped only what the user dropped, and as opened only what
  the user, or a program of the user, asked macOS to open with this app. The program has no say in any of them: it
  asks with a number, and the names come from the shim.
* **Dropped or opened.** The shim tells files from the Finder or the Dock by the same kind of record as a drop, with
  another mark. This module notes the number of the last record of each kind (`State.dropped`, `State.opened`), and
  `macFiles` gives paths for these numbers only, once, and says which kind they are. For another number the reply
  goes to lean-gtk, and no path goes to the monitor.
* **The clock** is the shim's (`macNow`), because the shim compares the deadlines of clipboard writes with
  it.
* **The worker** stands beside the program, or in `Contents/Helpers` when the program is in an app bundle.
-/

namespace LeanPdf.Shell.Run.DisplayMac

open LeanPdf.Shell.Effect

/-- The groups of the menu bar with their rows: title, tag, enabled. -/
abbrev Service.Rows := Array (String × Array (String × UInt32 × Bool))

/-- The accessibility tree in preorder: the fixed fields, the name, the value. -/
abbrev Ax.Rows := Array (ByteArray × String × String)

@[extern "lgtk_mac_lean_now"] private opaque now : IO Nat
@[extern "lgtk_mac_lean_transfer"] private opaque transfer (op : UInt32) (serial expiry : UInt64)
  (data : @& ByteArray) (cap : UInt32) : IO ByteArray
@[extern "lgtk_mac_lean_open"] private opaque openWindow (w h : UInt32) (title : @& String)
  (about : Bool) : IO Unit
@[extern "lgtk_mac_lean_close"] private opaque closeWindow : IO Unit
@[extern "lgtk_mac_lean_configure"] private opaque configure (title : @& String)
  (minW minH maxW maxH : UInt32) : IO Unit
@[extern "lgtk_mac_lean_next"] private opaque next (ms : UInt32) : IO (Option ByteArray)
@[extern "lgtk_mac_lean_wake"] private opaque wakeWindow : IO Unit
@[extern "lgtk_mac_lean_present"] private opaque present (w h : UInt32) (pixels : @& ByteArray) : IO Unit
@[extern "lgtk_mac_lean_readback"] private opaque readback (w h budget : UInt32) : IO ByteArray
@[extern "lgtk_mac_lean_surface_busy"] private opaque surfacesInUse : IO UInt32
@[extern "lgtk_mac_lean_surface_create"] private opaque createSurface (slot w h : UInt32) : IO UInt32
@[extern "lgtk_mac_lean_surface_write"] private opaque writeSurface (slot row : UInt32)
  (rows : @& ByteArray) : IO UInt32
@[extern "lgtk_mac_lean_surface_show"] private opaque showSurface (slot : UInt32) : IO UInt32
@[extern "lgtk_mac_lean_surface_clear"] private opaque clearSurfaces : IO Unit
@[extern "lgtk_mac_lean_service"] private opaque service (revision : UInt64) (rows : @& Service.Rows) :
  IO Unit
@[extern "lgtk_mac_lean_ax"] private opaque publish (revision : UInt64) (rows : @& Ax.Rows) : IO Unit
@[extern "lgtk_mac_lean_drag_answer"] private opaque answerDrag (takes : Bool) : IO Unit
@[extern "lgtk_mac_lean_fullscreen"] private opaque askFullScreen (on : Bool) : IO Bool
@[extern "lgtk_mac_lean_ime"] private opaque tellEditor (editor x0 y0 x1 y1 : UInt32) : IO Unit
@[extern "lgtk_mac_lean_pointer"] private opaque setPointer (shape : UInt32) : IO Unit
@[extern "lgtk_mac_lean_room"] private opaque screenRoom : IO UInt64
@[extern "lgtk_font_bytes"] private opaque linkedFont (index : UInt8) : ByteArray

/-! ## Bounds -/

/-- The longest title in bytes (`LGTK_MAC_TITLE_BYTES`). -/
def maxTitle : Nat := 4096

/-- The longest side of a window or a frame in pixels (`LGTK_MAC_SIDE`). -/
def maxSide : Nat := 16384

/-- The most bytes of one transfer of the clipboard: 16 MiB (`LGTK_TRANSFER_CAP`). -/
def maxReply : Nat := 16777216

/-- The error of a refused argument. -/
def refused (what : String) : IO.Error := .userError s!"window: {what}"

/-- Whether a text can go to C, where a zero byte would end it. -/
def plain (s : String) : Bool := !s.contains (Char.ofNat 0)

#guard plain "a.pdf - LeanPDF" && plain "" && !plain "a\x00b"

/-- Refuses a title that the shim would not take whole. -/
def checkTitle (title : String) : IO Unit := do
  if title.utf8ByteSize > maxTitle then
    throw (refused s!"a title of {title.utf8ByteSize} bytes, more than {maxTitle}")
  unless plain title do throw (refused "a title with a zero character")

/-- Refuses a picture whose size does not fit its sides. -/
def checkFrame (w h : UInt32) (size : Nat) : IO Unit := do
  if w == 0 || h == 0 || w.toNat > maxSide || h.toNat > maxSide then
    throw (refused s!"a picture of {w} by {h} pixels, not between 1 and {maxSide} on each side")
  if size != 4 * w.toNat * h.toNat then
    throw (refused s!"a picture of {w} by {h} pixels in {size} bytes")

/-! ## The operations -/

/-- What the module remembers. -/
structure State where
  /-- The number of the last drop on the window whose files were not asked for; 0: there is none. The shim keeps the
  files of one drop only, so one number is enough. -/
  dropped : IO.Ref UInt32
  /-- The same for files that were opened with the app: the shim tells of the next ones when the names of these were
  fetched. -/
  opened : IO.Ref UInt32

/-- The 32-bit number at `i`, the low byte first; 0 beyond the end. -/
def word (b : ByteArray) (i : Nat) : Nat :=
  let byte (k : Nat) : Nat := ((b[i + k]?).getD 0).toNat
  byte 0 + 256 * (byte 1 + 256 * (byte 2 + 256 * byte 3))

/-- The number of the files that a record tells of: tag 20 (`LGTK_MAC_FILES`) with this mark. -/
def filesOf (mark : Nat) (record : ByteArray) : Option UInt32 :=
  if record.size == 128 && word record 0 == 20 && word record 12 == mark then some (word record 4).toUInt32 else none

/-- The number of a drop, if the record tells one: the mark 1. -/
def dropOf : ByteArray → Option UInt32 := filesOf 1

/-- The number of files that were opened with the app, in the Finder or the Dock: the mark 2. -/
def openedOf : ByteArray → Option UInt32 := filesOf 2

/-- The text of a reply of the shim (`lgtk_mac_reply`: 32 bytes, then the text) with this magic number and the
status 2, "here it is". -/
def replyText (magic : Nat) (reply : ByteArray) : Option String :=
  if word reply 0 == magic && word reply 8 == 2 && 32 ≤ reply.size && word reply 12 == reply.size - 32 then
    String.fromUTF8? (reply.extract 32 reply.size)
  else none

/-- **The file that the user chose in a panel of macOS**: its path, and whether the panel was the one for saving. This
is where the choice becomes a grant (`WindowCall.mints`). A folder panel gives none, nor does a reply that says
"cancelled", or that the panel is still open. -/
def chosen (reply : ByteArray) : Option (String × Bool) := do
  let path ← replyText 0x314e504c reply
  if !path.startsWith "/" || !plain path then none
  else match word reply 4 with
    | 1 => some (path, false)
    | 2 => some (path, true)
    | _ => none

/-- **The files of a drop**: the paths of the file URLs in the shim's reply, one in each line. This is where a drop
becomes grants. -/
def given (reply : ByteArray) : List String :=
  match replyText 0x3146504c reply with
  | none => []
  | some text => (text.splitOn "\n").filterMap fun line => App.Drop.uriPath? line.toUTF8

/-- **The files that the user opened with the app**, read from the same kind of reply. lean-gtk refuses them all if one of
them is no file of this computer, and tells the program of none, so none becomes a grant then. (It also refuses a few names
that are read here, such as one with a line break. Their grants serve nobody: the program never learns the names.) -/
def handed (reply : ByteArray) : List String :=
  match replyText 0x3146504c reply with
  | none => []
  | some text =>
    (((text.splitOn "\n").filter (!·.isEmpty)).mapM fun line => App.Drop.uriPath? line.toUTF8).getD []

/-- A reply for the checks below. -/
private def sample (magic operation status : Nat) (text : String) : ByteArray :=
  let low (n : Nat) : List UInt8 := [n.toUInt8, (n / 256).toUInt8, (n / 65536).toUInt8, (n / 16777216).toUInt8]
  ⟨([magic, operation, status, text.utf8ByteSize, 7, 0, 0, 0].flatMap low).toArray⟩ ++ text.toUTF8

#guard chosen (sample 0x314e504c 1 2 "/a/b.pdf") == some ("/a/b.pdf", false) &&
  chosen (sample 0x314e504c 2 2 "/a/ü.pdf") == some ("/a/ü.pdf", true)
#guard [sample 0x314e504c 3 2 "/a", sample 0x314e504c 1 3 "", sample 0x314e504c 1 4 "/a", sample 0x314e504c 1 2 "a",
  sample 0x3146504c 1 2 "/a", (sample 0x314e504c 1 2 "/a").push 0, .empty].all (chosen · == none)
#guard given (sample 0x3146504c 1 2 "file:///a%20b.pdf\nfile:///c.pdf\n") == ["/a b.pdf", "/c.pdf"] &&
  given (sample 0x3146504c 1 4 "") == [] && given (sample 0x314e504c 1 2 "file:///c.pdf\n") == []
#guard handed (sample 0x3146504c 1 2 "file:///Pr%C3%BCfung%20%E8%A9%A6%E9%A8%93.pdf\nfile:///100%25.pdf\n") ==
    ["/Prüfung 試験.pdf", "/100%.pdf"] &&
  handed (sample 0x3146504c 1 2 "file:///a.pdf\nhttp://b/c.pdf\n") == [] && handed (sample 0x3146504c 1 4 "") == []

/-- `WindowCall.macTransfer`: the clipboard and the panels. Only a poll (6) can name a file. -/
def transferred (op : UInt32) (serial expiry : UInt64) (data : ByteArray) (cap : UInt32) :
    IO NativeChoice := do
  unless 1 ≤ op && op ≤ 7 do throw (refused s!"no transfer has the code {op}")
  if data.size > maxReply || cap.toNat > maxReply then
    throw (refused s!"a transfer of more than {maxReply} bytes")
  let reply ← transfer op serial expiry data cap
  let file := if op == 6 then chosen reply else none
  return { reply, path := file.map (·.1), save := file.any (·.2) }

/-- `WindowCall.macFiles`: the shim's reply, and the paths if it is about the drop, or the files opened with the app, that
were told last. -/
def State.files (s : State) (serial cap : UInt32) : IO NativeDrop := do
  if cap.toNat > maxReply then throw (refused s!"a list of files of more than {maxReply} bytes")
  let dropped := serial != 0 && (← s.dropped.get) == serial
  if dropped then s.dropped.set 0
  let opened := serial != 0 && !dropped && (← s.opened.get) == serial
  if opened then s.opened.set 0
  let reply ← transfer 8 serial.toUInt64 0 .empty cap
  return { reply, paths := if dropped then given reply else [], opened := if opened then handed reply else [] }

/-- **The calls of the window** (`Op.window`): those of macOS on the shim. This program has none of
Windows. -/
def State.window (s : State) : (c : WindowCall) → IO c.Result
  | .macNow => now
  | .macOpen w h title => do
    checkTitle title
    -- About in the application menu is a message to the program, which shows its own.
    openWindow w h title true
  | .macConfigure title minW minH maxW maxH => do
    checkTitle title
    configure title minW minH maxW maxH
  | .macClose => closeWindow
  | .macNext ms => do
    let record ← next ms
    if let some serial := record.bind dropOf then s.dropped.set serial
    if let some serial := record.bind openedOf then s.opened.set serial
    return record
  | .macPresent w h pixels => do
    checkFrame w h pixels.size
    present w h pixels
  | .macReadback w h budget => do
    checkFrame w h (4 * w.toNat * h.toNat)
    readback w h budget
  | .macSurfacesInUse => surfacesInUse
  | .macSurfaceCreate slot w h => createSurface slot w h
  | .macSurfaceWrite slot row rows => writeSurface slot row rows
  | .macSurfaceShow slot => showSurface slot
  | .macSurfacesClear => clearSurfaces
  | .macService revision rows => do
    unless rows.all fun g => plain g.1 && g.2.all (plain ·.1) do
      throw (refused "a menu text with a zero character")
    service revision rows
  | .macAccessibility revision rows => do
    unless rows.all fun r => plain r.2.1 && plain r.2.2 do
      throw (refused "an accessibility text with a zero character")
    publish revision rows
  | .macTransfer op serial expiry data cap => transferred op serial expiry data cap
  | .macFiles serial cap => s.files serial cap
  | .macDragAnswer takes => answerDrag takes
  | .macFullScreen on => askFullScreen on
  | .macPointer shape => setPointer shape
  | .macRoom => screenRoom
  | .macIme editor x0 y0 x1 y1 => tellEditor editor x0 y0 x1 y1
  | .winNow | .winOpen .. | .winConfigure .. | .winClose | .winNext _ | .winPresent .. | .winReadback ..
  | .winCopy .. | .winPaste _ | .winFiles _ | .winDialog .. | .winChosen | .winAppearance | .winPointer _ | .winIme ..
  | .winPublish .. | .winRequest | .winRoom => throw (unavailable "a window of Windows")

/-! ## The program's folder -/

/-- Where the worker stands for a program in the folder `dir`: in an app bundle in `Contents/Helpers`, as in
`LeanPdf.app`, else beside it. -/
def workerIn (dir : System.FilePath) : System.FilePath :=
  match dir.fileName, dir.parent with
  | some "MacOS", some contents =>
    if contents.fileName == some "Contents" then contents / "Helpers" / Worker.workerFileName
    else dir / Worker.workerFileName
  | _, _ => dir / Worker.workerFileName

-- Not on Windows, where this module is only compiled and `/` joins paths with another sign.
#guard
  let name := Worker.workerFileName
  System.Platform.isWindows || workerIn "/A/LeanPdfGtk.app/Contents/MacOS" == ("/A/LeanPdfGtk.app/Contents/Helpers" / name : System.FilePath) &&
    workerIn "/A/MacOS" == ("/A/MacOS" / name : System.FilePath) && workerIn "/A/bin" == ("/A/bin" / name : System.FilePath)

/-- **The macOS backend**: `base` with the window's calls, the place of the worker, and what `Run/Display.lean`
has for files and links (task 30.14b): `Run/FileMode.lean` and `Run/Opener.lean`. -/
def backend (base : Backend := .default) : IO Backend := do
  let s : State := { dropped := ← IO.mkRef 0, opened := ← IO.mkRef 0 }
  return { base with
    window := s.window, ring := wakeWindow, workerExe := return workerIn (← IO.appDir)
    openUri := Opener.openWith Opener.systemOpener
    writable := FileMode.writable, copyMode := FileMode.copyMode, currentDate := Date.current }

/-- The bytes of a font linked into the program, as `Display.font`: by its place in lean-gtk's list
(`FontAsset`), empty beyond its end. -/
def font (index : UInt8) : ByteArray := linkedFont index

end LeanPdf.Shell.Run.DisplayMac
