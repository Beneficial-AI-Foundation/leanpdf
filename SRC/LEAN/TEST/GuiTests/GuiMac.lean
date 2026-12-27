import GuiTests.GuiFiles
import LeanPdf.Shell.Gui.HostMac

/-!
# What the viewer does differently on macOS (task 30.16b)

Pure checks, run by the elaborator: the panels of the system in place of the chooser, files from outside, the menus for
the system's menu bar, full screen, a pinch, names for VoiceOver. They say nothing about AppKit or the shim;
`SRC/NATIVE/macos/gtk/fake.sh` runs the whole program with a stand-in for them.
-/

namespace GuiTests.GuiMac

open LeanPdf.Shell LeanPdf.Shell.Gui LeanPdf.Shell.App
open GuiTests.Dispatch GuiTests.GuiFiles

/-- A press of a key as lean-gtk tells it with its action: the `n`-th action of the run. -/
def acted (n : Nat) (key : LeanGtk.LogicalKey) (m : LeanGtk.Modifiers := {}) : List Msg :=
  let e : LeanGtk.Event := { raw := .key { physical := 0, logical := key, down := true, modifiers := m } }
  let s := (List.range n).foldl (fun s _ => (LeanGtk.Activation.State.observe s e).1) LeanGtk.Activation.State.initial
  ((s.observe e).2.map (.gesture e)).toList

/-- ⌘ and a letter, the `n`-th action. -/
def key (n : Nat) (c : Char) : List Msg := acted n (.character c) { «meta» := true }

/-- The world on a Mac. -/
def mac (w : World) : World :=
  { w with s := { w.s with opts := { w.s.opts with platform := .aqua, systemFiles := true, systemMenu := true } } }

/-- The panel that is open, if the job waits for one. -/
def panel (w : World) : Option Nat := w.s.files.job.bind fun j => match j.stage with | .panel n _ => some n | _ => none

/-! ## Panels -/

-- ⌘O asks for a panel. No chooser is in the window, and nothing else waits.
def opening : World := (mac clean).play (key 0 'o')
#guard (panel opening).isSome && opening.s.files.chooser.isNone && opening.s.action.isNone && !opening.s.files.modal
-- Its answer opens the file; an answer to another panel changes nothing.
def chosen (w : World) (path : String) (save : Bool) : World :=
  w.play [.files (.panel ((panel w).getD 0) (.chosen path save))]
#guard (opening.play [.files (.panel 99 (.chosen "/tmp/b.pdf" false))]).s.files.job.isSome
#guard (opening.play [.files (.panel ((panel opening).getD 0) .cancelled)]).says == "open cancelled"
-- No panel: the chooser in the window. So too without an action, and with one that is too old.
#guard (opening.play [.files (.panel ((panel opening).getD 0) .failed)]).s.files.chooser.isSome
#guard ((mac clean).play [cmd .openFile]).s.files.chooser.isSome
#guard (((mac clean).run 1 (acted 0 .tab)).play [.actionOver 1, .actionOver 2, .actionOver 0, cmd .openFile]).s.files.chooser.isSome
-- On other systems nothing of this.
#guard (panel (clean.play [cmd .openFile])).isNone && (clean.play (acted 0 .tab)).s.action.isNone

-- **Marks that are not saved are asked about first**, and the panel comes with the answer.
def unsaved : World := (mac marked).play (key 0 'o')
#guard (panel unsaved).isNone && !unsaved.asks.isEmpty
#guard (panel (unsaved.play (acted 1 .tab ++ [answer .no]))).isSome

-- A key long after the request says that there is no panel; one at once does not.
#guard (panel (opening.play (acted 1 .tab))).isSome
#guard (panel (opening.play (.files (.panelLate ((panel opening).getD 0)) :: acted 1 .tab))).isNone

-- Save As: a file that is there is replaced only after our own question.
def saving : World := (mac marked).play (acted 0 (.character 'S') { «meta» := true, shift := true })
#guard (panel saving).isSome
#guard (chosen saving "/tmp/b.pdf" true).asks.startsWith "Replace this file?" && (chosen saving "/tmp/b.pdf" true).writes.isEmpty

/-! ## Files from outside -/

/-- The commands of one message. -/
def cmdsOf (w : World) (m : Msg) : List Cmd := (update m w.s).2

/-- Whether the monitor is told of a drop by the program. -/
def tells (cs : List Cmd) : Bool := cs.any fun | .app (.chooser (.answer (.dropped _))) => true | _ => false

-- The grant of a drop comes with its names on a Mac, and from the program elsewhere.
#guard tells (cmdsOf clean (.files (.dropped ["/tmp/b.pdf"]))) && !tells (cmdsOf (mac clean) (.files (.dropped ["/tmp/b.pdf"])))
/-- Files are opened with the viewer in the Finder: one message for each, then the timer of the last one. The timers of the
others come too, and count for nothing. -/
def outside (w : World) (ps : List String) : World :=
  w.play (ps.map (fun p => .files (.openedOutside p)) ++ (List.range ps.length).map fun n => .files (.handedOver (n + 1)))

/-- The open file, by its name and the way of its grant. -/
def shown (w : World) : Option Effect.Grant := w.s.files.grant

-- Nothing happens before all have come. Then the file is read through the grant that macOS gave with its name, and the program
-- itself tells the monitor nothing.
#guard ((mac clean).play [.files (.openedOutside "/tmp/b.pdf")]).s.files.handed == ["/tmp/b.pdf"] &&
  ((mac clean).play [.files (.openedOutside "/tmp/b.pdf")]).disk.log == clean.disk.log
#guard shown (outside (mac clean) ["/tmp/b.pdf"]) == some ⟨"/tmp/b.pdf", .handed⟩ && (outside (mac clean) ["/tmp/b.pdf"]).s.files.handed.isEmpty
#guard !tells (cmdsOf ((mac clean).play [.files (.openedOutside "/tmp/b.pdf")]) (.files (.handedOver 1)))
-- Of several one opens: the first PDF by its name; without one the first that is no folder.
def three : World := outside (mac clean) ["/tmp/notes.txt", "/tmp/b.pdf", "/tmp/papers"]
#guard shown three == some ⟨"/tmp/b.pdf", .handed⟩ && three.says == "opened b.pdf; 2 other files ignored"
#guard shown (outside (mac clean) ["/tmp/papers", "/tmp/notes.txt"]) == some ⟨"/tmp/notes.txt", .handed⟩
-- What does not open closes nothing.
#guard (outside (mac clean) ["/tmp/papers"]).says == "cannot open papers: it is a folder" &&
  (outside (mac clean) ["/tmp/a.pdf"]).says == "a.pdf is already open" &&
  shown (outside (mac clean) ["/tmp/papers"]) == shown clean
#guard ((outside (mac clean) ["/tmp/gone.pdf"]).says).startsWith "/tmp/gone.pdf could not be read" &&
  shown (outside (mac clean) ["/tmp/gone.pdf"]) == shown clean
-- Marks that are not saved are asked about, and each answer does what it does for a dropped file.
def early : World := outside (mac marked) ["/tmp/b.pdf"]
#guard early.asks.startsWith "Unsaved marks" && shown early == shown marked
#guard shown (early.play [answer .cancel]) == shown marked && (early.play [answer .cancel]).marks.length == 1
#guard shown (early.play [answer .no]) == some ⟨"/tmp/b.pdf", .handed⟩ && (early.play [answer .no]).writes.isEmpty
#guard shown (early.play [answer .yes]) == some ⟨"/tmp/b.pdf", .handed⟩ && (early.play [answer .yes]).writes == ["write /tmp/a.pdf"]
-- A question, a panel or a save goes first; the file is forgotten and the user is told.
def wait : String := "cannot open “b.pdf” while a dialog is open"
#guard (outside early ["/tmp/b.pdf"]).says == wait && (outside early ["/tmp/b.pdf"]).s.files.modal &&
  (outside early ["/tmp/b.pdf"]).s.files.handed.isEmpty
#guard (outside opening ["/tmp/b.pdf"]).says == wait && panel (outside opening ["/tmp/b.pdf"]) == panel opening
#guard (outside { mac clean with s := { (mac clean).s with files := { (mac clean).s.files with busy := some "saving to a.pdf" } } }
  ["/tmp/b.pdf"]).s.chrome.status == busyText "saving to a.pdf"
-- The chooser for a document gives way, as at the start without a file; the one for a name to save does not.
def choosing : World := (mac clean).play [cmd .openFile]
#guard choosing.s.files.chooser.isSome && shown (outside choosing ["/tmp/b.pdf"]) == some ⟨"/tmp/b.pdf", .handed⟩ &&
  (outside choosing ["/tmp/b.pdf"]).s.files.chooser.isNone
#guard (outside ((mac marked).play [cmd .saveAs]) ["/tmp/b.pdf"]).says == wait

/-! ## Menus -/

/-- The titles of the menu bar's rows that can be used. -/
def rows (w : World) : List String := ((Chrome.systemMenus w.s).rows.filter (·.item.enabled)).map (·.item.title)

#guard (rows (mac clean)).contains "Open...   ⌘O" && (rows (mac clean)).contains "✓ Vertical Scrolling"
#guard !(rows (mac clean)).any fun t => t.startsWith "Quit" || t.startsWith "About"
#guard !(rows (mac clean)).contains "Save   ⌘S" && (rows (mac marked)).contains "Save   ⌘S"
-- Nothing can be chosen while a question or a panel is open.
#guard (rows unsaved).isEmpty && (rows opening).isEmpty
-- The bar is not in the window, whatever a document says.
#guard !(Chrome.above (mac clean).s).contains .menubar && (Chrome.above clean.s).contains .menubar

/-! ## Full screen -/

/-- Full screen, and whether the side bar was told to change. -/
def fills (w : World) (ms : List Msg) : Bool × Bool :=
  let w := w.play ms
  (w.s.chrome.fullScreen, w.s.side.shown)

#guard fills (mac clean) [.chrome .toggleFullScreen] == (true, clean.s.side.shown)
#guard fills (mac clean) [.chrome (.fullScreenIs true), .escape] == (false, clean.s.side.shown)
#guard ((mac clean).play (acted 0 (.character 'f') { «meta» := true, control := true })).s.chrome.fullScreen
#guard (rows ((mac clean).play [.chrome .toggleFullScreen])).any (·.startsWith "Exit Full Screen")

/-! ## Pinch -/

/-- One event of a pinch. -/
def pinch (phase : LeanGtk.MagnifyPhase) (change : Int := 0) : Msg := .canvas (.pinch { phase, position := ⟨100, 100⟩, change })

-- Less than one percent counts too: ten times 0.46 % are more than 4 %. And there is an end.
def fixed : World := (mac clean).play [.canvas (.zoom (.choose (.pct 100)))]
#guard (fixed.play (pinch .began :: List.replicate 10 (pinch .changed 300) ++ [pinch .ended])).s.canvas.choice == .pct 104
#guard (fixed.play (pinch .began :: List.replicate 10 (pinch .changed 65536))).s.canvas.choice == .pct 799
#guard (fixed.play (pinch .began :: List.replicate 10 (pinch .changed (-32768)))).s.canvas.choice == .pct 25
#guard (fixed.play [pinch .began, pinch .ended]).s.canvas.pinching.isNone

/-! ## Names for VoiceOver -/

/-- A node with a name in it, two levels deep. -/
def named' : LeanGtk.Node Msg :=
  { kind := .group, children := #[{ kind := .group, props := { accessibilityLabel := some "a\x00b", text := "\x00" } }] }

#guard ((Host.plainNames named').children[0]?).any fun n => n.props.accessibilityLabel == some "a b" && n.props.text == " "

end GuiTests.GuiMac
