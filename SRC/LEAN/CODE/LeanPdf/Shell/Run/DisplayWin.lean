import LeanPdf.Shell.Run.FilesWin

/-!
# The Windows backend of the interpreter (tasks 30.17a, 30.17b)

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
* **Files that the system names.** Two answers name files that the monitor makes grants of (`WindowCall.mints`), and each
  is read out of the shim's reply at one place here: `chosen` reads what a file dialog gives, and `given` the files of a
  drop. A reply counts only after the shim's own record of what the user did: that the dialog that was asked for last ended
  with a choice (`State.ended`), and that files were dropped (`State.dropped`); and once. What is trusted: that Windows and the
  shim report as chosen or dropped only what the user confirmed or dropped. The program has no say in either: it asks with a
  number, and the names come from the shim.
* **Rights, names, the browser and messages without a console** are in `Run/FilesWin.lean`.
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
@[extern "lgtk_win_lean_wake"] private opaque wakeWindow : IO Unit
@[extern "lgtk_win_lean_present"] private opaque present (w h row : UInt32) (rows : @& ByteArray) : IO Unit
@[extern "lgtk_win_lean_readback"] private opaque readback (w h : UInt32) : IO ByteArray
@[extern "lgtk_win_lean_copy"] private opaque copy (units : @& ByteArray) (deadline : UInt64) : IO Bool
@[extern "lgtk_win_lean_paste"] private opaque paste (most : UInt32) : IO (Option ByteArray)
@[extern "lgtk_win_lean_files"] private opaque fileNames (serial : UInt32) : IO (Option ByteArray)
@[extern "lgtk_win_lean_dialog"] private opaque dialog (serial mode : UInt32)
  (title pattern extension : @& String) (deadline : UInt64) : IO Unit
@[extern "lgtk_win_lean_chosen"] private opaque chosenPath : IO (Option ByteArray)
@[extern "lgtk_win_lean_appearance"] private opaque appearance : IO ByteArray
@[extern "lgtk_win_lean_pointer"] private opaque setPointer (shape : UInt32) : IO Unit
@[extern "lgtk_win_lean_ime"] private opaque ime (serial x0 y0 x1 y1 : UInt32) : IO Unit
@[extern "lgtk_win_lean_publish"] private opaque publish (revision : UInt64) (rows : @& Ax.Rows) : IO Unit
@[extern "lgtk_win_lean_request"] private opaque request : IO (Option ByteArray)
@[extern "lgtk_win_lean_room"] private opaque screenRoom : IO UInt64
@[extern "lgtk_font_bytes"] private opaque linkedFont (index : UInt8) : ByteArray

/-! ## Bounds -/

/-- The longest title in bytes (`LGTK_WIN_TITLE_BYTES`). -/
def maxTitle : Nat := 4096

/-- The longest side of a window or a frame in pixels (`LGTK_WIN_SIDE`). -/
def maxSide : Nat := 16384

/-- The most bytes of a clipboard text: 64 MiB of UTF-16 (`LGTK_WIN_TEXT_BYTES`). -/
def maxText : Nat := 67108864

/-- How many shapes of the pointer the shim has: lean-gtk's `Win.Pointer.count`, which `GuiTests/GuiWin.lean` compares. -/
def shapes : Nat := 11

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

/-- Whether `size` bytes are whole rows of a picture of `w` by `h` pixels that begin at `row` and end inside it.
None is fine too: a frame without damage. -/
def fits (w h row size : Nat) : Bool :=
  0 < w && 0 < h && w ≤ maxSide && h ≤ maxSide && size % (4 * w) == 0 && row + size / (4 * w) ≤ h

#guard fits 2 3 0 24 && fits 2 3 1 16 && fits 2 3 3 0
#guard !fits 2 3 1 24 && !fits 2 3 0 23 && !fits 0 3 0 0 && !fits 2 16385 0 8

/-! ## Files that the system names -/

/-- What the module remembers. -/
structure State where
  /-- The number of the last drop on the window whose files were not asked for; 0: there is none. The shim keeps the
  files of one drop only. -/
  dropped : IO.Ref UInt32
  /-- The number and the kind (0 open, 1 save, 2 a folder) of the dialog that was asked for last. -/
  asked : IO.Ref (Option (UInt32 × UInt32))
  /-- The kind of the dialog that ended with a choice which was not fetched yet. -/
  ended : IO.Ref (Option UInt32)

/-- Nothing was dropped or asked for. -/
def State.new : IO State := return { dropped := ← IO.mkRef 0, asked := ← IO.mkRef none, ended := ← IO.mkRef none }

/-- The 32-bit number at `i`, the low byte first; 0 beyond the end. -/
def word (b : ByteArray) (i : Nat) : Nat :=
  let byte (k : Nat) : Nat := ((b[i + k]?).getD 0).toNat
  byte 0 + 256 * (byte 1 + 256 * (byte 2 + 256 * byte 3))

/-- The size of an event record of the shim (`lgtk_win_event`, version 2). A record of another size tells nothing here. -/
def recordBytes : Nat := 136

/-- The number of a drop, if the record of the shim tells one (tag 16). -/
def dropOf (record : ByteArray) : Option UInt32 :=
  if record.size == recordBytes && word record 0 == 16 then some (word record 4).toUInt32 else none

/-- The number of a dialog that is over, if the record tells one (tag 17), and whether the user chose something. -/
def endOf (record : ByteArray) : Option (UInt32 × Bool) :=
  if record.size == recordBytes && word record 0 == 17 then some ((word record 4).toUInt32, word record 16 == 1) else none

/-- The characters of a text in UTF-16, the low byte first; `none` if a half of a character or of a unit is in it. Nothing is
repaired: a name that is not quite this one would be another file. -/
def utf16? (b : ByteArray) : Option (List Char) :=
  if b.size % 2 != 0 then none
  else
    let step (s : Option (List Char × Option Nat)) (i : Nat) : Option (List Char × Option Nat) := do
      let (done, high) ← s
      let u := ((b[2 * i]?).getD 0).toNat + 256 * ((b[2 * i + 1]?).getD 0).toNat
      match high with
      | some h => if 0xdc00 ≤ u && u < 0xe000 then some (.ofNat (0x10000 + (h - 0xd800) * 1024 + (u - 0xdc00)) :: done, none) else none
      | none =>
        if 0xd800 ≤ u && u < 0xdc00 then some (done, some u)
        else if 0xdc00 ≤ u && u < 0xe000 then none
        else some (.ofNat u :: done, none)
    match (List.range (b.size / 2)).foldl step (some ([], none)) with
    | some (done, none) => some done.reverse
    | _ => none

/-- A name of Windows as a path that can be granted: a file on a drive with a letter, without the name of a stream, in the
form in which the viewer keeps paths. lean-gtk takes no others (`Win/Drop.lean`, `onDrive`). -/
def fileName? (name : List Char) : Option String :=
  match name with
  | d :: ':' :: '\\' :: rest =>
    if d.isAlpha && !rest.isEmpty && !rest.any (fun c => c == ':' || c == '/' || c.toNat == 0) then
      some (App.Paths.slashes true (.ofList name))
    else none
  | _ => none

/-- **The file that the user chose in a dialog of Windows**, from the reply of the shim and the kind of the dialog; `true`:
the dialog was the one for saving. This is where the choice becomes a grant (`WindowCall.mints`). A folder dialog gives
none. -/
def chosen (mode : UInt32) (reply : ByteArray) : Option (String × Bool) := do
  let path ← fileName? (← utf16? reply)
  match mode.toNat with
    | 0 => some (path, false)
    | 1 => some (path, true)
    | _ => none

/-- **The files of a drop**: each name in the reply ends with a zero. One name that is no file on a drive, and there are
none, as for lean-gtk, which then drops all. This is where a drop becomes grants. -/
def given (reply : ByteArray) : List String :=
  match (utf16? reply).map fun cs => (String.ofList cs).splitOn "\x00" with
  | none => []
  | some parts =>
    if parts.getLast? != some "" then [] else (parts.dropLast.mapM fun p => fileName? p.toList).getD []

/-- A reply for the checks below. -/
private def units (text : String) : ByteArray :=
  ⟨(text.toList.flatMap fun c =>
    let low (n : Nat) : List UInt8 := [n.toUInt8, (n / 256).toUInt8]
    if c.toNat < 0x10000 then low c.toNat
    else low (0xd800 + (c.toNat - 0x10000) / 1024) ++ low (0xdc00 + (c.toNat - 0x10000) % 1024)).toArray⟩

#guard chosen 0 (units "C:\\a\\ü 😀.pdf") == some ("C:/a/ü 😀.pdf", false) && chosen 1 (units "d:\\b.pdf") == some ("d:/b.pdf", true)
#guard ["", "a.pdf", "C:", "C:\\", "C:a.pdf", "C:/a.pdf", "C:\\a.pdf:s", "\\\\s\\t\\a.pdf", "\\\\?\\C:\\a.pdf", "1:\\a", "C:\\a\x00"].all
  fun n => chosen 0 (units n) == none
#guard chosen 2 (units "C:\\a") == none && chosen 0 ((units "C:\\a").push 0) == none &&
  chosen 0 (units "C:\\a" ++ ⟨#[0, 0xd8]⟩) == none && chosen 0 (units "C:\\a" ++ ⟨#[0, 0xdc]⟩) == none
#guard given (units "C:\\a b.pdf\x00D:\\c.pdf\x00") == ["C:/a b.pdf", "D:/c.pdf"] && given .empty == [] &&
  given (units "C:\\a.pdf") == [] && given (units "C:\\a.pdf\x00\\\\s\\t\\b.pdf\x00") == []

/-- Notes what a record of the shim says about drops and dialogs. -/
def State.note (s : State) (record : ByteArray) : IO Unit := do
  if let some serial := dropOf record then s.dropped.set serial
  if let some (serial, choice) := endOf record then
    let asked ← s.asked.get
    s.asked.set none
    s.ended.set (match asked with
      | some (n, mode) => if choice && n == serial then some mode else none
      | none => none)

/-- `WindowCall.winDialog`: a dialog is asked for. What an earlier one chose counts no more. -/
def State.ask (s : State) (serial mode : UInt32) (title pattern extension : String) (deadline : UInt64) : IO Unit := do
  checkTitle title
  unless plain pattern && plain extension && pattern.utf8ByteSize ≤ maxTitle && extension.utf8ByteSize ≤ maxTitle do
    throw (refused "the types of a dialog")
  if mode > 2 then throw (refused s!"no dialog is of the kind {mode}")
  s.ended.set none
  s.asked.set none
  dialog serial mode title pattern extension deadline
  s.asked.set (some (serial, mode))

/-- `WindowCall.winChosen`: the shim's reply, and the path if the dialog that was asked for ended with a choice. -/
def State.choice (s : State) : IO (Option NativeChoice) := do
  let ended ← s.ended.get
  s.ended.set none
  let some reply ← chosenPath | return none
  let file := ended.bind (chosen · reply)
  return some { reply, path := file.map (·.1), save := file.any (·.2) }

/-- `WindowCall.winFiles`: the shim's reply, and the paths if it is about the drop that was told last. -/
def State.files (s : State) (serial : UInt32) : IO (Option NativeDrop) := do
  let dropped := serial != 0 && (← s.dropped.get) == serial
  if dropped then s.dropped.set 0
  let some reply ← fileNames serial | return none
  return some { reply, paths := if dropped then given reply else [] }

/-- **The calls of the window** (`Op.window`): those of Windows on the shim. This program has none of
macOS. -/
def State.window (s : State) : (c : WindowCall) → IO c.Result
  | .winNow => now
  | .winOpen w h title => do
    checkTitle title
    openWindow w h title
  | .winConfigure title minW minH maxW maxH full => do
    checkTitle title
    configure title minW minH maxW maxH full
  | .winClose => closeWindow
  | .winNext ns => do
    let record ← next ns
    if let some r := record then s.note r
    return record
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
  | .winFiles serial => s.files serial
  | .winDialog serial mode title pattern extension deadline => s.ask serial mode title pattern extension deadline
  | .winChosen => s.choice
  | .winAppearance => appearance
  | .winPointer shape => do
    unless shape.toNat < shapes do throw (refused s!"no shape of the pointer has the number {shape}")
    setPointer shape
  | .winIme serial x0 y0 x1 y1 => ime serial x0 y0 x1 y1
  | .winPublish revision rows => do
    unless rows.all fun r => plain r.2.1 && plain r.2.2 do
      throw (refused "an accessibility text with a zero character")
    publish revision rows
  | .winRequest => request
  | .winRoom => screenRoom
  | .macNow | .macOpen .. | .macConfigure .. | .macClose | .macNext _ | .macPresent .. | .macReadback ..
  | .macSurfacesInUse | .macSurfaceCreate .. | .macSurfaceWrite .. | .macSurfaceShow _ | .macSurfacesClear
  | .macService .. | .macAccessibility .. | .macTransfer .. | .macFiles .. | .macDragAnswer _
  | .macFullScreen _ | .macPointer _ | .macRoom | .macIme .. => throw (unavailable "a window of macOS")

/-- **The Windows backend**: `base` with the window's calls, the files and the browser of Windows, and messages that need no
console. -/
def backend (base : Backend := .default) : IO Backend := do
  let s ← State.new
  FilesWin.speaking { FilesWin.backend base with window := s.window, ring := wakeWindow }

/-- The bytes of a font linked into the program, as `Display.font`: by its place in lean-gtk's list
(`FontAsset`), empty beyond its end. -/
def font (index : UInt8) : ByteArray := linkedFont index

end LeanPdf.Shell.Run.DisplayWin
