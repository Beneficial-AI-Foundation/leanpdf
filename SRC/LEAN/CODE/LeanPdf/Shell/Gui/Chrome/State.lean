import LeanPdf.Shell.Gui.Base
import LeanPdf.Core.Doc.OpenSettings
import LeanPdf.Shell.Gui.Chrome.Still
import LeanGtk.App.Activation

/-!
# Window, menus, tool bar: their part of the state and their messages (tasks 30.10b, 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure data; `Gui/Chrome.lean` has the hooks.
Only row 30.13 edits this file.
-/

namespace LeanPdf.Shell.Gui.Chrome

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- The page field of the tool bar and the go-to bar: both take a page's label or number. -/
inductive Field where
  /-- The text changed. -/
  | edit (text : String)
  /-- Go to the page that the text names. -/
  | commit
  /-- Show the current page again. -/
  | revert
  deriving DecidableEq, Repr

/-- A rectangle of the window's content, logical pixels. The content starts below the strip that lean-gtk
draws in full screen. -/
structure Box where
  /-- Left edge. -/
  x : Int
  /-- Top edge. -/
  y : Int
  /-- Width. -/
  w : Int
  /-- Height. -/
  h : Int
  deriving DecidableEq, Repr, Inhabited

/-- Whether a point lies in the box. -/
def Box.has (b : Box) (x y : Int) : Bool := b.x ≤ x && x < b.x + b.w && b.y ≤ y && y < b.y + b.h

/-- A control under the pointer (`Look.control`). -/
structure Spot where
  /-- Its name in the window. -/
  key : String
  /-- `Look.birth` when it was drawn: with every click a control becomes another node of the
  toolkit, whose "pointer has left" must not end the visit of the new one. -/
  clicks : Nat
  /-- Its tooltip; empty: none. -/
  tip : String
  /-- Where it is. -/
  at' : Box
  /-- The pointer is on the button that lies over the control (`Look.control`), not on the control's own node. lean-gtk
  says this before the press that follows, so a press belongs to this node. -/
  button : Bool := false
  deriving DecidableEq, Repr

/-- A menu that is open. Only one is open at a time. -/
inductive Popup where
  /-- Menu `index` of `Menu.menubar`. -/
  | menu (index : Nat)
  /-- The `»` menu of the tool bar. -/
  | more
  /-- The choices of the zoom box. -/
  | zoom
  /-- The choices of the view-mode box. -/
  | view
  /-- The context menu of the pages, at `Part.menuAt`. -/
  | context
  /-- The context menu of an attachment, at `Part.menuAt`. -/
  | attachment (row : Nat)
  deriving DecidableEq, Repr

/-- A text field of the bars. -/
inductive Typing where
  /-- The page field of the tool bar. -/
  | page
  /-- The field of the go-to bar. -/
  | goto
  /-- The field of the find bar. -/
  | find
  deriving DecidableEq, Repr

/-- Most characters that a field of the bars keeps: none of them takes a long text, and a paste can bring one. -/
def mostTyped : Nat := 1000

/-- **What a field keeps of its text**: the first `mostTyped` characters, on one line. The field shows this too: it
takes the text of the program if that is not its own. -/
def kept (text : String) : String := oneLine (text.take mostTyped).toString

/-- What the status line says if `kept` has cut the text. -/
def cutNote (text : String) : Option String :=
  if (kept text).utf8ByteSize < text.utf8ByteSize then some s!"only the first {mostTyped} characters are kept" else none

/-- The messages of the chrome. -/
inductive Msg where
  /-- Show this in the status line. -/
  | status (text : String)
  /-- The page field. -/
  | page (f : Field)
  /-- The go-to bar; `edit` opens it, `revert` closes it. -/
  | goto (f : Field)
  /-- Show the context menu at this point, logical pixels of the window. -/
  | contextMenu (position : LeanGtk.Point)
  /-- Go to full screen, or leave it. -/
  | toggleFullScreen
  /-- The system says that the window is in full screen now, or that it is not: after our wish, or by its green
  button. -/
  | fullScreenIs (on : Bool)
  /-- Ask for the files the viewer touched, to show them. -/
  | filesTouched
  /-- The files touched. -/
  | files (entries : List Effect.FileEntry)
  /-- Show or close the About window. -/
  | about (shown : Bool)
  /-- Leave full screen, or show what the document hid. -/
  | escapeWindow
  /-- Close a transient of this area. -/
  | dismiss (t : Toolbar.Transient)
  /-- A button of the pointer went down or up anywhere in the window. Sent by the dispatcher. -/
  | press (p : Pointer) (act : Option LeanGtk.UserActivation)
  /-- Open this menu, or close it if it is open. -/
  | popup (p : Popup)
  /-- A row of the open menu was chosen. -/
  | choose (row : Nat)
  /-- The pointer came to a control, or left it. -/
  | hover (spot : Spot) (inside : Bool)
  /-- The pointer has rested on a control: visit number `visit` (`Part.visits`). -/
  | tip (visit : Nat)
  /-- The list of files was scrolled by this many rows. -/
  | filesScroll (rows : Int)
  /-- Close the list of files, or whatever panel is open. -/
  | dismissPanel
  /-- Give the keyboard to a field of the bars. The find bar's owner sends it when it opens the bar. -/
  | typeIn (field : Typing)
  /-- Another page or document is shown than before the last message. Sent by the dispatcher. -/
  | turned
  /-- The system is dark now, or light (`Part.dark`). -/
  | dark (on : Bool)

/-- What the document asked to hide. -/
structure Hidden where
  /-- The tool bar. -/
  toolbar : Bool := false
  /-- The menu bar. -/
  menubar : Bool := false
  /-- The scroll bars. -/
  scrollbars : Bool := false
  deriving DecidableEq, Repr

/-- **The chrome's part of the state.** -/
structure Part where
  /-- The last message; empty: none. The status line shows it while the view stays as it was. -/
  status : String := ""
  /-- How the view was when `status` was set: page, zoom, rotation, view mode (`Chrome.stand`). -/
  statusFor : String := ""
  /-- What the page field holds while the user types; `none`: it shows the current page. -/
  field : Option String := none
  /-- The field that has the keyboard: keys are text for it, not commands. lean-gtk does not say which node
  has the focus (need N5), so this follows the presses. -/
  typing : Option Typing := none
  /-- Counts the ends of typing in a field. It is part of the fields' keys: lean-gtk has no way to take the
  focus from a node, but a node with another key does not have it (need N5). -/
  fields : Nat := 0
  /-- The control of the bars that Tab has reached, by its key (`Look.control`). -/
  ring : Option String := none
  /-- Counts the presses of Tab. It is part of the controls' keys, as `fields` is of the fields': lean-gtk moves
  a focus of its own with Tab, does not say where to, and would let Enter press what has it (need N5). -/
  tabs : Nat := 0
  /-- The text of the open go-to bar. -/
  gotoText : Option String := none
  /-- Where the context menu is open. -/
  menuAt : Option LeanGtk.Point := none
  /-- The open menu. -/
  popup : Option Popup := none
  /-- The row of the open menu that the keys have reached. -/
  row : Option Nat := none
  /-- The control under the pointer. -/
  hover : Option Spot := none
  /-- The pointer is held down on it. -/
  held : Bool := false
  /-- The control that a button of lean-gtk lies over (`Look.control`): the one under the pointer. From a press to the
  release it stays if the press was on the button, and there is none if the press was on the control's own node. -/
  under : Option String := none
  /-- The primary button of the pointer is down, wherever: from the press to the release (`Part.grab`). -/
  grabbed : Bool := false
  /-- Counts the visits of the pointer to controls. -/
  visits : Nat := 0
  /-- The tooltip of `hover` is shown. -/
  tip : Bool := false
  /-- The activation of the last press: lean-gtk gives none with a tap (need N10), and Copy in a menu
  needs one. -/
  act : Option LeanGtk.UserActivation := none
  /-- The first row of the list of files that is shown. -/
  filesTop : Nat := 0
  /-- The files touched, while their panel is open. -/
  files : Option (List Effect.FileEntry) := none
  /-- The About window is open. -/
  about : Bool := false
  /-- The warning about x64 emulation is open: from the start until the user closes it. -/
  warning : Bool := false
  /-- The window is in full screen. -/
  fullScreen : Bool := false
  /-- The document asked for that: the side bar becomes what it wants when full screen ends. -/
  fullScreenAsked : Bool := false
  /-- The page mode for when it leaves full screen. -/
  afterFullScreen : Doc.OpenSettings.PageMode := .useNone
  /-- What the document asked to hide. -/
  hidden : Hidden := {}
  /-- The document's own title, if it asks for it in the title bar. -/
  docTitle : Option String := none
  /-- What the user should know about this open: settings that were not honoured, files of a drop that
  were ignored. -/
  openNote : String := ""
  /-- What the fonts of a page miss, in words; empty: nothing. -/
  fontNotes : Std.TreeMap Nat String := {}
  /-- The window is drawn in the dark colours (`State.colours`), because the system is dark. Without a word from the
  system it is light. The pages stay as the document says. -/
  dark : Bool := false
  /-- The pictures of texts and icons drawn so far (`Chrome/Still.lean`). -/
  stills : Stills := {}

end LeanPdf.Shell.Gui.Chrome
