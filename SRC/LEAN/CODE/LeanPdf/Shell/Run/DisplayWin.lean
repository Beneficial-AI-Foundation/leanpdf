import LeanPdf.Shell.Run

/-!
# The Windows backend of the interpreter (task 30.17a)

Phase 30, Decision D30 (2) of the ledger; `SRC/DOC/gtk-shell-design.md` §2, §4.3 and Appendix A.

An interpreter module (`LeanPdf.Shell.Run.*`, where the capability scan allows raw IO): the fields of
`Run.Backend` for the lean-gtk viewer on Windows, as `Run/Display.lean` is for X11 and `Run/DisplayMac.lean`
for macOS. The C under it is lean-gtk's Win32 shim, `c/win/lgtk_win.c`, with `lgtk_uia.c` for screen readers,
behind the bridge `c/win/lgtk_win_lean.c`. Lake compiles them with the clang of MSYS2's CLANG64
(`LGTK_CLANG64`); without it they are refusals. The sound shim is not linked (`windowsGtkLib` in
`lakefile.lean`).

* **Own `@[extern]`s, no import of lean-gtk**, for the reasons in `Run/Display.lean`.
  `SRC/LEAN/TOOLS/capscan.lean` compares each type with the declaration in lean-gtk's `Driver.Win`.
* **One window**, on a thread that the shim makes. The caller is the only client.
* **Bounds.** Title, sides, frames and clipboard texts are checked here before a size is cut to 32 bits or a
  text ends at a zero byte in C. The shim checks them again.
* **Nothing here names a file.** The file dialogs and the names of dropped files are refused with the words
  "not built yet" until task 30.17b, so no call of this module mints a grant (`WindowCall.mints`). So are the
  rights of a file (`writable`, `copyMode`; `SRC/NATIVE/c/file_mode.c` is POSIX) and the browser (`openUri`).
  Saving asks for the rights first, so nothing is saved before that task.
* **The clock** is the shim's (`winNow`), because the shim compares the deadlines of clipboard writes with it.
* **The worker** stands beside the program, as `Backend.default` has it.
-/

namespace LeanPdf.Shell.Run.DisplayWin

open LeanPdf.Shell.Effect

/-- The accessibility tree in preorder: the fixed fields, the name, the value. The name is lean-gtk's, see
`Run/DisplayMac.lean`. -/
abbrev Ax.Rows := Array (ByteArray × String × String)

@[extern "lgtk_win_lean_now"] private opaque now : IO Nat
@[extern "lgtk_win_lean_open"] private opaque openWindow (w h : UInt32) (title : @& String) : IO Unit
@[extern "lgtk_win_lean_configure"] private opaque configure (title : @& String)
  (minW minH maxW maxH : UInt32) (full : Bool) : IO Unit
@[extern "lgtk_win_lean_close"] private opaque closeWindow : IO Unit
@[extern "lgtk_win_lean_next"] private opaque next (ns : UInt64) : IO (Option ByteArray)
@[extern "lgtk_win_lean_present"] private opaque present (w h row : UInt32) (rows : @& ByteArray) : IO Unit
@[extern "lgtk_win_lean_readback"] private opaque readback (w h : UInt32) : IO ByteArray
@[extern "lgtk_win_lean_copy"] private opaque copy (units : @& ByteArray) (deadline : UInt64) : IO Bool
@[extern "lgtk_win_lean_paste"] private opaque paste (most : UInt32) : IO (Option ByteArray)
@[extern "lgtk_win_lean_appearance"] private opaque appearance : IO ByteArray
@[extern "lgtk_win_lean_ime"] private opaque ime (serial x0 y0 x1 y1 : UInt32) : IO Unit
@[extern "lgtk_win_lean_publish"] private opaque publish (revision : UInt64) (rows : @& Ax.Rows) : IO Unit
@[extern "lgtk_win_lean_request"] private opaque request : IO (Option ByteArray)
@[extern "lgtk_font_bytes"] private opaque linkedFont (index : UInt8) : ByteArray

/-! ## Bounds -/

/-- The longest title in bytes (`LGTK_WIN_TITLE_BYTES`). -/
def maxTitle : Nat := 4096

/-- The longest side of a window or a frame in pixels (`LGTK_WIN_SIDE`). -/
def maxSide : Nat := 16384

/-- The most bytes of a clipboard text: 64 MiB of UTF-16 (`LGTK_WIN_TEXT_BYTES`). -/
def maxText : Nat := 67108864

/-- The error of a refused argument. -/
def refused (what : String) : IO.Error := .userError s!"window: {what}"

/-- The words for what this program does not have yet. -/
def notBuiltText (what : String) : String := s!"{what}: not built yet in this version (task 30.17b)"

/-- The error of a call that this program does not have yet. -/
def notBuilt (what : String) : IO.Error := .userError (notBuiltText what)

/-- Whether a text can go to C, where a zero byte would end it. -/
def plain (s : String) : Bool := !s.contains (Char.ofNat 0)

#guard plain "a.pdf - LeanPDF" && plain "" && !plain "a\x00b"

/-- Refuses a title that the shim would not take whole. -/
def checkTitle (title : String) : IO Unit := do
  if title.utf8ByteSize > maxTitle then
    throw (refused s!"a title of {title.utf8ByteSize} bytes, more than {maxTitle}")
  unless plain title do throw (refused "a title with a zero character")

/-- Whether `size` bytes are whole rows of a picture of `w` by `h` pixels that begin at `row` and end inside it.
None is fine too: a frame without damage. -/
def fits (w h row size : Nat) : Bool :=
  0 < w && 0 < h && w ≤ maxSide && h ≤ maxSide && size % (4 * w) == 0 && row + size / (4 * w) ≤ h

#guard fits 2 3 0 24 && fits 2 3 1 16 && fits 2 3 3 0
#guard !fits 2 3 1 24 && !fits 2 3 0 23 && !fits 0 3 0 0 && !fits 2 16385 0 8

/-- **The calls of the window** (`Op.window`): those of Windows on the shim. This program has none of
macOS. -/
def window : (c : WindowCall) → IO c.Result
  | .winNow => now
  | .winOpen w h title => do
    checkTitle title
    openWindow w h title
  | .winConfigure title minW minH maxW maxH full => do
    checkTitle title
    configure title minW minH maxW maxH full
  | .winClose => closeWindow
  | .winNext ns => next ns
  | .winPresent w h row rows => do
    unless fits w.toNat h.toNat row.toNat rows.size do
      throw (refused s!"{rows.size} bytes from row {row} on are no rows of a picture of {w} by {h} pixels")
    present w h row rows
  | .winReadback w h => do
    unless fits w.toNat h.toNat 0 0 do throw (refused s!"no picture has {w} by {h} pixels")
    readback w h
  | .winCopy units deadline => do
    if units.size > maxText then throw (refused s!"a clipboard text of more than {maxText} bytes")
    copy units deadline
  | .winPaste most => do
    if most > maxText then throw (refused s!"a clipboard text of more than {maxText} bytes")
    paste most.toUInt32
  | .winFiles _ => throw (notBuilt "files dropped on the window")
  | .winDialog .. | .winChosen => throw (notBuilt "the file dialogs")
  | .winAppearance => appearance
  | .winIme serial x0 y0 x1 y1 => ime serial x0 y0 x1 y1
  | .winPublish revision rows => do
    unless rows.all fun r => plain r.2.1 && plain r.2.2 do
      throw (refused "an accessibility text with a zero character")
    publish revision rows
  | .winRequest => request
  | .macNow | .macOpen .. | .macConfigure .. | .macClose | .macNext _ | .macPresent .. | .macReadback ..
  | .macSurfacesInUse | .macSurfaceCreate .. | .macSurfaceWrite .. | .macSurfaceShow _ | .macSurfacesClear
  | .macService .. | .macAccessibility .. | .macTransfer .. | .macFiles .. | .macDragAnswer _
  | .macFullScreen _ | .macPointer _ | .macRoom | .macIme .. => throw (unavailable "a window of macOS")

/-- **The Windows backend**: `base` with the window's calls, and refusals for what task 30.17b brings. -/
def backend (base : Backend := .default) : Backend :=
  { base with
    window
    openUri := fun _ => return .error (notBuiltText "opening the browser")
    writable := fun _ => throw (notBuilt "saving (the rights of a file)")
    copyMode := fun _ _ => throw (notBuilt "saving (the rights of a file)") }

/-- The bytes of a font linked into the program, as `Display.font`: by its place in lean-gtk's list
(`FontAsset`), empty beyond its end. -/
def font (index : UInt8) : ByteArray := linkedFont index

end LeanPdf.Shell.Run.DisplayWin
