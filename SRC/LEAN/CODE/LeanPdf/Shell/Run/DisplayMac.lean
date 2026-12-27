import LeanPdf.Shell.Run
import LeanPdf.Shell.Run.FileMode
import LeanPdf.Shell.Run.Opener

/-!
# The macOS backend of the interpreter (task 30.16a)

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
* **The clipboard, and nothing else that brings a file.** Of `macTransfer` only 1 (read the clipboard), 2
  (write it) and 7 (revoke) reach the shim. The file panels (3 to 6) and the names of dropped or opened
  files (8) are refused with the words "not built yet" until task 30.16b, so no call of this module mints a
  grant (`WindowCall.mints`).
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

/-- The error of a call that this program does not have yet. -/
def notBuilt (what row : String) : IO.Error :=
  .userError s!"window: {what}: not built yet in this version (task {row})"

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

/-- What `macTransfer` does with a code. -/
inductive Transfer where
  /-- The shim carries it out. -/
  | shim
  /-- It is not built yet: what it is, for the message. -/
  | later (what : String)
  /-- There is no such code. -/
  | unknown
  deriving DecidableEq, Repr

/-- The codes of `WindowCall.macTransfer`, and 8, the files that were dropped or opened. -/
def Transfer.of : UInt32 → Transfer
  | 1 | 2 | 7 => .shim
  | 3 => .later "the panel that opens a file"
  | 4 => .later "the panel that saves a file"
  | 5 => .later "the panel that chooses a folder"
  | 6 => .later "the answer of a file panel"
  | 8 => .later "dropped or opened files"
  | _ => .unknown

#guard ([0, 1, 2, 3, 4, 5, 6, 7, 8, 9].filter fun op => Transfer.of op == .shim) == [1, 2, 7]

/-- `WindowCall.macTransfer`. Its answer names no file, so it brings no grant. -/
def clipboard (op : UInt32) (serial expiry : UInt64) (data : ByteArray) (cap : UInt32) :
    IO NativeChoice := do
  match Transfer.of op with
  | .shim =>
    if data.size > maxReply || cap.toNat > maxReply then
      throw (refused s!"a clipboard transfer of more than {maxReply} bytes")
    return { reply := ← transfer op serial expiry data cap, path := none, save := false }
  | .later what => throw (notBuilt what "30.16b")
  | .unknown => throw (refused s!"no transfer has the code {op}")

/-- **The calls of the window** (`Op.window`): those of macOS on the shim. This program has none of
Windows. -/
def window : (c : WindowCall) → IO c.Result
  | .macNow => now
  | .macOpen w h title => do
    checkTitle title
    -- No message for About: the shim shows the system's own panel (task 30.16b).
    openWindow w h title false
  | .macConfigure title minW minH maxW maxH => do
    checkTitle title
    configure title minW minH maxW maxH
  | .macClose => closeWindow
  | .macNext ms => next ms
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
  | .macTransfer op serial expiry data cap => clipboard op serial expiry data cap
  | .winNow | .winOpen .. | .winConfigure .. | .winClose | .winNext _ | .winPresent .. | .winReadback ..
  | .winCopy .. | .winPaste _ | .winFiles _ | .winDialog .. | .winChosen | .winAppearance | .winIme ..
  | .winPublish .. | .winRequest => throw (unavailable "a window of Windows")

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
def backend (base : Backend := .default) : Backend :=
  { base with
    window, workerExe := return workerIn (← IO.appDir)
    openUri := Opener.openWith Opener.systemOpener
    writable := FileMode.writable, copyMode := FileMode.copyMode }

/-- The bytes of a font linked into the program, as `Display.font`: by its place in lean-gtk's list
(`FontAsset`), empty beyond its end. -/
def font (index : UInt8) : ByteArray := linkedFont index

end LeanPdf.Shell.Run.DisplayMac
