import LeanPdf.Shell.Gui.Base
import LeanPdf.Core.Doc.OpenSettings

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
  /-- The last message; empty: none. Until the status line exists (30.13) the title shows it. -/
  status : String := ""
  /-- What the page field holds while the user types; `none`: it shows the current page. -/
  field : Option String := none
  /-- The text of the open go-to bar. -/
  gotoText : Option String := none
  /-- Where the context menu is open. -/
  menuAt : Option LeanGtk.Point := none
  /-- The files touched, while their panel is open. -/
  files : Option (List Effect.FileEntry) := none
  /-- The About window is open. -/
  about : Bool := false
  /-- The window is in full screen. -/
  fullScreen : Bool := false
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

end LeanPdf.Shell.Gui.Chrome
