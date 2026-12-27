import LeanPdf.Shell.Gui.Base
import LeanPdf.Shell.App.Links
import LeanPdf.Shell.App.Select

/-!
# Selection, find, links: their part of the state and their messages (tasks 30.10b, 30.12)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure data; `Gui/Overlay.lean` has the hooks.
Only row 30.12 edits this file.
-/

namespace LeanPdf.Shell.Gui.Overlay

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- The find bar. -/
inductive Find where
  /-- Open the bar. -/
  | start
  /-- The text of its field changed. -/
  | edit (text : String)
  /-- Go to the next hit. -/
  | next
  /-- Go to the previous hit. -/
  | prev
  /-- Close the bar and forget the query. -/
  | stop
  deriving DecidableEq, Repr

/-- The messages of the overlay. -/
inductive Msg where
  /-- Select all text of the current page. -/
  | selectAll
  /-- Copy the selection. lean-gtk writes the clipboard only with the user's activation; `none`: the
  message did not come from an event. -/
  | copy (act : Option LeanGtk.UserActivation)
  /-- The find bar. -/
  | find (f : Find)
  /-- The pointer is here, logical pixels of the window; `none`: it left the pages. -/
  | hover (position : Option LeanGtk.Point)
  /-- Ask the user whether to open this address. -/
  | openLink (address : String)
  /-- The user's answer to that question. -/
  | linkAnswer (yes : Bool)
  /-- The browser was given the address, or why not. -/
  | linkDone (address : String) (r : Except String Unit)
  /-- Close a transient of this area. -/
  | dismiss (t : Toolbar.Transient)

/-- **The overlay's part of the state.** -/
structure Part where
  /-- The text index of every page (`none`: not asked for yet), or why there is none. -/
  texts : Array (Option (Except String Select.PageIndex)) := #[]
  /-- The links of every page (`none`: not asked for yet). -/
  links : Array (Option (Array Links.Link)) := #[]
  /-- The selection: page, first and last cell in reading order. -/
  sel : Option (Nat × Nat × Nat) := none
  /-- Where the press was that a selection starts from. -/
  press : Option PagePoint := none
  /-- The find bar is open. -/
  findOpen : Bool := false
  /-- The text in its field. -/
  findText : String := ""
  /-- The query that is shown (`Select.normQuery`; empty: none). -/
  query : Array Char := #[]
  /-- The current hit: page and index among the hits of that page. -/
  hit : Option (Nat × Nat) := none
  /-- What the last search found, in words. -/
  findNote : String := ""
  /-- Hits per page counted so far, for the document generation and the query beside them. -/
  counts : Option (Nat × Array Char × Array (Option Nat)) := none
  /-- The link under the pointer: page and index on that page. -/
  hover : Option (Nat × Nat) := none
  /-- The last position of the pointer over the pages, logical pixels of the window. -/
  pointer : Option LeanGtk.Point := none
  /-- The address the user is asked about. -/
  asked : Option String := none

end LeanPdf.Shell.Gui.Overlay
