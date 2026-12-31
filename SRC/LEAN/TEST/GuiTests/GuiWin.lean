import GuiTests.GuiMac
import LeanPdf.Shell.Gui.HostWin
import LeanPdf.Shell.Run.DisplayWin

/-!
# What the viewer does differently on Windows (task 30.17b)

Pure checks, run by the elaborator, on every system: paths with a drive or a share, names that Windows cannot have, the
dialogs of the system, dropped files, the keys of three keyboards, and what happens when Windows does not say the full name of a file. And that a name that
the interpreter makes a grant of (`Run/DisplayWin.lean`) is the one that lean-gtk hands to the program. They say nothing about
Windows; `SRC/NATIVE/windows/gtk/fake.sh` runs the whole program with a stand-in for it.
-/

namespace GuiTests.GuiWin

open LeanPdf.Shell LeanPdf.Shell.Gui LeanPdf.Shell.App
open LeanPdf.Shell.Gui.Test (Disk)
open GuiTests.Dispatch GuiTests.GuiEdit GuiTests.GuiFiles
open GuiTests.GuiMac (acted panel chosen)

/-- Two folders on a drive and one on a share. `C:/docs/a.pdf` is open. -/
def disk : Disk :=
  { files := [("C:/docs/a.pdf", .empty), ("C:/docs/b.pdf", "B".toUTF8), ("//srv/pub/c.pdf", "C".toUTF8)]
    folders := ["C:/", "C:/docs", "C:/docs/sub", "//srv/pub", "//srv/pub/x"], home := "C:/docs", windows := true }

/-- A state with this document open, on Windows; `system`: with its dialogs. -/
def on (s : State) (system : Bool) (path : String := "C:/docs/a.pdf") : World :=
  { s := { s with opts := { s.opts with windows := true, systemFiles := system }, files := { s.files with grant := some ⟨path, .cli⟩ } }
    disk }

/-! ## The chooser in the window -/

/-- The chooser for Save As. -/
def saveAs : World := (on lit false).play [cmd .saveAs]
#guard saveAs.s.files.chooser.any fun c => c.known && c.folder == "C:/docs" && c.name == "a-annotated.pdf" &&
  c.rows == #[("sub", true), ("a.pdf", false), ("b.pdf", false)]

/-- The folder that the chooser shows after `n` times Up. -/
def up (w : World) (n : Nat) : Option String := (w.play (.replicate n (.files (.chooser .parent)))).s.files.chooser.map (·.folder)
-- Up ends at the drive, and at a share. A file there has one `/` before its name.
#guard up saveAs 1 == some "C:/" && up saveAs 2 == some "C:/" && up saveAs 9 == some "C:/"
#guard (saveAs.play (.files (.chooser .parent) :: named "new.pdf")).writes == ["write C:/new.pdf"]
#guard (saveAs.play [.files (.chooser .parent), .files (.chooser (.pick 0))]).s.files.chooser.any (·.folder == "C:/docs")
/-- The chooser when a document on a share is open. -/
def onShare : World := (on lit false "//srv/pub/c.pdf").play [cmd .saveAs]
#guard up onShare 0 == some "//srv/pub" && up onShare 3 == some "//srv/pub"
#guard (onShare.play (named "new")).writes == ["write //srv/pub/new.pdf"]

-- A name that would lead to another file, a stream or a device is refused, and nothing is written.
#guard ["sub\\x.pdf", "..\\x.pdf", "C:x.pdf", "C:\\x.pdf", "b.pdf:s.pdf", "NUL", "con.pdf", "x?.pdf"].all fun n =>
  let w := saveAs.play (named n)
  w.writes.isEmpty && w.s.files.chooser.any fun c => c.folder == "C:/docs" && !c.problem.isEmpty
-- `.pdf` is added to a name that ends with a dot or a space, so it ends with neither.
#guard (saveAs.play (named "x.")).writes == ["write C:/docs/x..pdf"]
-- Elsewhere these are names.
#guard ((marked.play [cmd .saveAs]).play (named "b.pdf:s\\x.pdf")).writes == ["write /tmp/b.pdf:s\\x.pdf"]

/-- The name that the chooser proposes for an attachment with this name. -/
def proposed (windows : Bool) (name : String) : String :=
  let w := on lit false
  let file : LeanPdf.Core.Doc.Attachments.Attachment := { name, fileName := name, specNum := none }
  let s := { w.s with opts := { w.s.opts with windows }, side := { w.s.side with files := #[file] } }
  (Files.chooserOf s (.attachment 0)).name
#guard proposed true "nul.txt" == "_nul.txt" && proposed true "a.exe:b" == "a.exe_b" && proposed true "x.txt. " == "x.txt" &&
  proposed true "x.txt" == "x.txt" && proposed false "nul.txt" == "nul.txt"

/-! ## The dialogs of the system and dropped files -/

/-- Ctrl+O asks for the dialog. -/
def opening : World := (on clean.s true).play (acted 0 (.character 'o') { control := true })
#guard Run.FilesWin.final Gui.usage && !Run.FilesWin.final "LeanPDF viewer: the document worker stopped: x"
#guard Gui.winSetup.asksEmulation && !Gui.macSetup.asksEmulation && !({} : Gui.Setup).asksEmulation
#guard Gui.winSetup.systemFiles && Gui.winSetup.windows && Gui.winSetup.takesDrops && Gui.winSetup.platform == .other
#guard (panel opening).isSome && opening.s.files.chooser.isNone && (chosen opening "C:/docs/b.pdf" false).disk.log.contains "read C:/docs/b.pdf"
-- lean-gtk gives no file on a share: the chooser in the window opens then.
#guard (opening.play [.files (.panel ((panel opening).getD 0) .failed)]).s.files.chooser.any (·.folder == "C:/docs")
/-- Ctrl+Shift+S asks for the dialog to save. -/
def saving : World := (on lit true).play (acted 0 (.character 'S') { control := true, shift := true })
#guard (panel saving).isSome && (chosen saving "C:/docs/new.pdf" true).writes == ["write C:/docs/new.pdf"]
-- A file that is there is replaced only after our own question, and the open one after its own, also under another name.
#guard (chosen saving "C:/docs/b.pdf" true).asks.startsWith "Replace this file?: “b.pdf” already exists. Replace it?\n\nIt is in the folder C:/docs"
#guard
  let w := { saving with disk := { saving.disk with links := [("C:/docs/link.pdf", "C:/docs/a.pdf")] } }
  let w := chosen w "C:/docs/link.pdf" true
  w.asks.startsWith "Save As: Overwrite the opened file “link.pdf”?" && w.writes.isEmpty

/-- The first message after files were dropped, and whether the program told the monitor of one itself. -/
def dropped (paths : List String) : String × Bool :=
  let (s, cs) := update (.files (.dropped paths)) (on clean.s true).s
  (Chrome.statusText s, cs.any fun | .app (.chooser (.answer (.dropped _))) => true | _ => false)
#guard ((on clean.s true).play [.files (.dropped ["C:/docs/b.pdf"])]).disk.log.contains "read C:/docs/b.pdf"
#guard !(dropped ["C:/docs/b.pdf"]).2 && (dropped ["b.pdf", "/docs/b.pdf"]).1 == Drop.nothingText

/-! ## Windows does not say the full name of a file -/

/-- What Save As, an export and a saved attachment do with a target when these paths cannot be named. -/
def blind (unnamed : List String) (what : Menu.Cmd) (name : String) : World :=
  ({ on lit false with disk := { disk with unnamed } }.play [cmd what]).play (named name)
-- **What is there is not replaced when it could be the open document.** A new name is fine, and so is what can be told apart.
#guard [["C:/docs/b.pdf"], ["C:/docs/a.pdf"], ["C:/docs/a.pdf", "C:/docs/b.pdf"]].all fun unnamed =>
  let w := blind unnamed .saveAs "b.pdf"
  w.writes.isEmpty && w.asks.isEmpty && w.disk.content "C:/docs/b.pdf" == some "B".toUTF8 &&
    w.says == "cannot save to b.pdf: " ++ Files.unsureText "b.pdf" && w.s.edit.marks.dirty
#guard (blind [] .saveAs "b.pdf").asks.startsWith "Replace this file?"
#guard (blind ["C:/docs/a.pdf", "C:/docs/new.pdf"] .saveAs "new.pdf").writes == ["write C:/docs/new.pdf"]
#guard
  let w := { on lit false with disk := (disk.put "C:/docs/m.xfdf" "M".toUTF8) }
  let blind := { w with disk := { w.disk with unnamed := ["C:/docs/m.xfdf"] } }
  let play (w : World) : World := (w.play [cmd .exportXfdf]).play (named "m")
  (play w).asks.startsWith "Replace this file?" && (play blind).asks.isEmpty && (play blind).writes.isEmpty &&
    (play blind).says == "cannot export to m.xfdf: " ++ Files.unsureText "m.xfdf"
-- The open document under its own path is still known, and Save goes on as ever.
#guard (blind ["C:/docs/a.pdf"] .saveAs "a.pdf").asks.startsWith "Save As: Overwrite the opened file"
#guard ({ on lit false with disk := { disk with unnamed := ["C:/docs/a.pdf"] } }.play [cmd .save, answer .yes]).writes == ["write C:/docs/a.pdf"]

/-! ## A grant names what lean-gtk names -/

/-- A text in UTF-16, the low byte first. -/
def units (text : String) : ByteArray :=
  let low (n : Nat) : List UInt8 := [n.toUInt8, (n / 256).toUInt8]
  ⟨(text.toList.flatMap fun c => if c.toNat < 0x10000 then low c.toNat
    else low (0xd800 + (c.toNat - 0x10000) / 1024) ++ low (0xdc00 + (c.toNat - 0x10000) % 1024)).toArray⟩

/-- Replies of a dialog, good and bad. -/
def replies : List ByteArray :=
  (["C:\\a.pdf", "c:\\ü b\\😀.PDF", "Z:\\x y\\a.b.pdf", "", "C:\\", "C:a.pdf", "C:/a.pdf", "C:\\a/b.pdf", "C:\\a.pdf:s.pdf",
    "\\\\s\\t\\a.pdf", "\\\\?\\C:\\a.pdf", "1:\\a.pdf", "a.pdf", "C:\\a\x00.pdf"].map units) ++
    [units "C:\\" ++ ⟨#[0, 0xd8]⟩ ++ units ".pdf", units "C:\\" ++ ⟨#[0, 0xdc]⟩ ++ units ".pdf"]

/-- What lean-gtk makes of the reply of a dialog. -/
def selected (mode : LeanGtk.DialogMode) (b : ByteArray) : Option String :=
  (LeanGtk.Win.Dialog.selection .default { id := 1, mode, types := ["pdf"] } b).toOption.map (·.path)

-- Half a unit at the end, which the bridge never gives, gets no grant either.
#guard Run.DisplayWin.chosen 0 (units "C:\\a.pdf" ++ ⟨#[1]⟩) == none
-- What lean-gtk takes has the grant of the same name, of the right kind.
#guard replies.all fun b =>
  (selected .openFile b).all (fun p => Run.DisplayWin.chosen 0 b == some (p, false)) &&
    (selected .saveFile b).all fun p => Run.DisplayWin.chosen 1 b == some (p, true)
#guard (replies.filterMap (selected .openFile)) == ["C:/a.pdf", "c:/ü b/😀.PDF", "Z:/x y/a.b.pdf"] &&
  (replies.filterMap (Run.DisplayWin.chosen 0)).length == 3

/-- The files of a drop, as the shim gives their names. -/
def drops : List ByteArray :=
  [["C:\\a.pdf"], ["C:\\a.pdf", "D:\\ü 😀%41.pdf"], ["C:\\a.pdf", "\\\\s\\t\\b.pdf"], ["C:\\a.pdf:s"], ["a.pdf"], []].map
    fun names => units (String.join (names.map (· ++ "\x00")))

/-- What the program gets of a drop (`View.lean`). -/
def handed (b : ByteArray) : Option (List String) :=
  (LeanGtk.Win.Drop.files .default b).toOption.map fun p => p.files.toList.map (·.nameOn true)
#guard drops.all fun b => (handed b).all (Run.DisplayWin.given b == ·)
#guard drops.map handed == [some ["C:/a.pdf"], some ["C:/a.pdf", "D:/ü 😀%41.pdf"], none, none, none, none]
#guard drops.map Run.DisplayWin.given == [["C:/a.pdf"], ["C:/a.pdf", "D:/ü 😀%41.pdf"], [], [], [], []]

/-- A record of the shim: tag, number, how a dialog ended. -/
def record (tag serial how : Nat) : ByteArray :=
  let low (n : Nat) : List UInt8 := [n.toUInt8, (n / 256).toUInt8, 0, 0]
  ⟨(low tag ++ low serial ++ List.replicate 8 0 ++ low how ++ List.replicate 116 0).toArray⟩

-- The records are read as lean-gtk reads them.
#guard Run.DisplayWin.dropOf (record 16 7 0) == some 7 && ((LeanGtk.Win.Drop.notice? (record 16 7 0)).toOption.join.map (·.serial)) == some 7 &&
  Run.DisplayWin.dropOf (record 17 7 1) == none
#guard [(1, .chosen), (2, .cancelled), (3, .failed)].all fun (how, outcome) =>
  (LeanGtk.Win.Dialog.notice? (record 17 7 how)).toOption.join == some (7, outcome) &&
    Run.DisplayWin.endOf (record 17 7 how) == some (7, outcome == .chosen)

-- Every shape of the pointer has a number that the interpreter passes on, and it refuses those that the shim has not.
#guard Run.DisplayWin.shapes == LeanGtk.Win.Pointer.count
#guard [LeanGtk.PointerShape.arrow, .pointer, .text, .crosshair, .move, .wait, .help, .horizontal, .vertical, .northWest, .northEast,
    .southWest, .southEast].all fun s => (LeanGtk.Win.Pointer.number s).toNat < Run.DisplayWin.shapes

-- The numbers of the kinds, as `DisplayWin.chosen` reads them.
#guard [LeanGtk.DialogMode.openFile, .saveFile, .directory].map LeanGtk.Win.Dialog.mode == [0, 1, 2]

/-! ## Keys

What Windows tells of a key is written here as read in the tables of its layouts, not seen: the place, the virtual-key code and
the text that it types. lean-gtk's own decoder makes the event of it. -/

/-- The command of a key: its virtual-key code, the text of it in 16-bit units, and the modifiers in the bits of the shim
(1 Shift, 4 Control, 16 Alt, 512 NumLock). -/
def ofKey (code : UInt32) (flags : UInt32 := 4) (text : List UInt16 := []) : Option Menu.Cmd :=
  match LeanGtk.Win.Keymap.events none { scan := 0, code, flags, down := true, units := text } with
  | (.key e :: _, _, _) => commandOf .other (meant true e)
  | _ => none

-- Control with `=` and with Shift and `=` (United States, French), with `+` (German: Windows gives the control character 29).
#guard ofKey 0xBB == some .zoomIn && ofKey 0xBB 5 == some .zoomIn && ofKey 0xBB 4 [29] == some .zoomIn
-- Control with `-` (United States, German; with Shift the first gives the control character 31).
#guard ofKey 0xBD == some .zoomOut && ofKey 0xBD 5 [31] == some .zoomOut
-- **Not on a French keyboard**, where `-` is on the key 6: it arrives as Control and 6 (a need of lean-gtk).
#guard ofKey 0x36 == none
-- Control and the key 0, on a French keyboard the key `à`. With Shift it is nothing.
#guard ofKey 0x30 == some .actualSize && ofKey 0x30 5 == none
-- The number pad, with NumLock and without: then 0 is Insert.
#guard [0, 512].all fun lock => ofKey 0x6B (4 + lock) == some .zoomIn && ofKey 0x6D (4 + lock) == some .zoomOut
#guard ofKey 0x60 (4 + 512) == some .actualSize && ofKey 0x2D == none
-- Without Control the text counts: `+`, `-` and `0`; on a French keyboard 0 needs Shift.
#guard ofKey 0xBB 1 [0x2B] == some .zoomIn && ofKey 0x36 0 [0x2D] == some .zoomOut && ofKey 0x30 0 [0x30] == some .actualSize &&
  ofKey 0x30 0 [0xE0] == none && ofKey 0x30 1 [0x30] == some .actualSize && ofKey 0x6B 512 [0x2B] == some .zoomIn
-- Letters have the code of the letter on the key, so they work on every layout with Latin letters.
#guard [('O', .openFile), ('S', .save), ('W', .close), ('Q', .quit), ('Z', .undo), ('C', .copy), ('A', .selectAll), ('F', .find),
    ('G', .gotoPage)].all fun (c, cmd) => ofKey c.toNat.toUInt32 4 [(c.toNat - 64).toUInt16] == some cmd
#guard ofKey 0x53 5 [19] == some .saveAs && ofKey 0x5A 5 [26] == some .redo
#guard ofKey 0x25 16 == some .back && ofKey 0x27 16 == some .forward && ofKey 0x78 0 == some .outline

end GuiTests.GuiWin
