import LeanPdf.Shell.Gui.Base
import LeanPdf.Shell.App.Links
import LeanPdf.Shell.App.Select

/-!
# Selection, find, links: their part of the state and their messages (tasks 30.10b, 30.12a)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure data; `Gui/Overlay.lean` has the hooks.
Only row 30.12 edits this file and those of `Gui/Overlay/`.
-/

namespace LeanPdf.Shell.Gui.Overlay

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- The find bar. -/
inductive Find where
  /-- Open the bar. -/
  | start
  /-- The text of its field changed: the search goes along. -/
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
  /-- Select nothing: the marks took the selection, or the press was on a mark. -/
  | unselect
  /-- Copy the selection. lean-gtk writes the clipboard only with the user's activation; `none`: the
  message did not come from an event. -/
  | copy (act : Option LeanGtk.UserActivation)
  /-- The find bar. -/
  | find (f : Find)
  /-- The pointer is here, logical pixels of the window; `none`: it left the pages. Nobody sends it yet:
  moves without a button do not reach a program (need N2). -/
  | hover (position : Option LeanGtk.Point)
  /-- Ask the user whether to open this address. -/
  | openLink (address : String)
  /-- The user's answer to that question. -/
  | linkAnswer (yes : Bool)
  /-- The user's answer: copy the address. -/
  | linkCopy
  /-- The address in the question was scrolled by this many lines. -/
  | linkScroll (lines : Int)
  /-- The browser was given the address, or why not. -/
  | linkDone (address : String) (r : Except String Unit)
  /-- The timer: is it known what became of an address (`Part.handing`)? -/
  | linkTick
  /-- Close a transient of this area. -/
  | dismiss (t : Toolbar.Transient)
  /-- A timer: the selection follows the pointer, and the pages move if it is at the edge. -/
  | follow
  /-- A timer: the search goes on with the next pages. -/
  | search
  /-- Pages without their texts or links are in view: a timer waits until they rest there (`Overlay.lacks`). -/
  | look
  /-- That timer. -/
  | rested
  /-- Nobody waits for some of the texts and links that were asked for (`Overlay.spare`). -/
  | leave
  /-- The time of search `serial` is over. -/
  | searchOver (serial : Nat)

/-- A cell of a page: a glyph in reading order (`Select.Cell`). -/
structure Spot where
  /-- The page. -/
  page : Nat
  /-- The index of the cell on it. -/
  cell : Nat
  deriving DecidableEq, Repr

/-- **A selection**: all cells from `first` to `last`, both included, in the order of the pages. It may
cover several pages (the Tk viewer's cannot). -/
structure Selection where
  /-- The first cell. -/
  first : Spot
  /-- The last cell. -/
  last : Spot
  deriving DecidableEq, Repr

/-- What a drag selects as a whole: one click, two, three. -/
inductive Grain where
  /-- Single glyphs. -/
  | glyph
  /-- Words (`Select.wordAt`). -/
  | word
  /-- Lines (`Select.lineAt`). -/
  | line
  deriving DecidableEq, Repr

/-- A press on the pages and what followed. It stays after the release until the text it needs is there. -/
structure Drag where
  /-- What it selects as a whole. -/
  grain : Grain
  /-- Where it was pressed. -/
  start : PagePoint
  /-- Where the pointer is on the pages, the nearest point of them. -/
  stop : PagePoint
  /-- Where it was pressed, logical pixels of the window: a press closes the find bar, and the canvas moves
  under a pointer that stands still. -/
  origin : LeanGtk.Point
  /-- Where the pointer is, logical pixels of the canvas, also outside of it. -/
  pointer : LeanGtk.Point
  /-- It selects: a press that has not moved yet is only a click. -/
  selects : Bool
  /-- The button is held. -/
  held : Bool := true

/-- A rectangle of a page: left, bottom, right, top in 1/1024 of a point. Whole numbers, because a page can
have hundreds of them and each frame places them on the screen (`Overlay/Draw.lean`). -/
structure Quad where
  /-- Left. -/
  x0 : Int
  /-- Bottom. -/
  y0 : Int
  /-- Right. -/
  x1 : Int
  /-- Top. -/
  y1 : Int
  deriving DecidableEq, Repr

/-- The hits of the query on a page. -/
structure Found where
  /-- How many. -/
  count : Nat
  /-- The rectangles of each hit, computed when they are first drawn. -/
  quads : Thunk (Array (Array Quad))

/-- A search that runs. -/
structure Search where
  /-- Which one, for its timer. -/
  serial : Nat
  /-- To the next hit, or to the previous one. -/
  forward : Bool
  /-- It goes along with the typing: a longer query begins where this one did, not at its hit. -/
  typed : Bool
  /-- The page it starts from. -/
  origin : Nat
  /-- The current hit on that page, if there is one. -/
  cur : Option Nat
  /-- The pages it may still ask for (`Budget.Allowance`). The time is a timer (`Msg.searchOver`). -/
  allow : Budget.Allowance
  /-- The pages it has asked for. -/
  asked : List Nat := []

/-- **The overlay's part of the state.** -/
structure Part where
  /-- The text index of every page (`none`: not there), or why there is none. -/
  texts : Array (Option (Except String Select.PageIndex)) := #[]
  /-- The boxes of the cells in `texts`, for the shape of the pointer, which every frame asks for. Made when it
  is first over the page. -/
  glyphs : Array (Thunk (Array (Quad × Raster.Geom.Box))) := #[]
  /-- The links of every page (`none`: not there). -/
  links : Array (Option (Array Links.Link)) := #[]
  /-- The selection. -/
  sel : Option Selection := none
  /-- The rectangles of the selection for each page and range of its cells, computed when they are first
  drawn. -/
  bands : List ((Nat × Nat × Nat) × Thunk (Array Quad)) := []
  /-- The press that a selection starts from. -/
  press : Option Drag := none
  /-- All text of this page is to be selected as soon as it is there. -/
  all : Option Nat := none
  /-- A timer runs that will send `Msg.follow`. -/
  following : Bool := false
  /-- The pointer has moved since the selection last followed it. -/
  moved : Bool := false
  /-- A click in place that waits for the links of its page. -/
  click : Option PagePoint := none
  /-- A timer runs that will send `Msg.rested`: where the view was when it began. -/
  looking : Option (Nat × Nat) := none
  /-- The pages, and their generation, whose texts and links were asked for when they last rested in view. Not
  again: if there is no answer, there would be none the next time. -/
  looked : Nat × List Nat := (0, [])
  /-- The find bar is open. -/
  findOpen : Bool := false
  /-- The text in its field. -/
  findText : String := ""
  /-- The query that is shown (`Select.normQuery`; empty: none). -/
  query : Array Char := #[]
  /-- The page from which a changed query is searched for. -/
  findFrom : Nat := 0
  /-- The current hit: page and index among the hits of that page. -/
  hit : Option (Nat × Nat) := none
  /-- What the last search found, in words. -/
  findNote : String := ""
  /-- The hits of the query on the pages looked at so far. -/
  counts : Array (Option Found) := #[]
  /-- The search that runs. -/
  search : Option Search := none
  /-- The number of the next search. -/
  searches : Nat := 0
  /-- The link under the pointer: page and index on that page. -/
  hover : Option (Nat × Nat) := none
  /-- The last position of the pointer over the pages, logical pixels of the window. -/
  pointer : Option LeanGtk.Point := none
  /-- The address the user is asked about. -/
  asked : Option String := none
  /-- The first line of the address that is shown, if it is long. -/
  askedTop : Nat := 0
  /-- The button of the question that has the keyboard: steps of Tab from Cancel. -/
  askedFocus : Nat := 0
  /-- How often a question opened or Tab moved the keyboard in it. -/
  askedTurns : Nat := 0
  /-- The question has just been answered by an event that is still to come as a key or a release of the
  button, which does nothing else. If the answer was to copy, the address: only that event brings the
  activation that the clipboard needs. -/
  answered : Option (Option String) := none
  /-- Addresses that are on their way to the browser: while there are any a timer looks for what became of them. -/
  handing : Nat := 0

/-- The text index of page `p`, if it is there. -/
def Part.text (o : Part) (p : Nat) : Option (Except String Select.PageIndex) := o.texts[p]?.join

/-- The cells of page `p`; none if its text is not there. -/
def Part.cells (o : Part) (p : Nat) : Array Select.Cell :=
  match o.text p with
  | some (.ok ix) => ix.cells
  | _ => #[]

/-- The pages of a selection. -/
def Selection.pages (s : Selection) : List Nat :=
  (List.range (s.last.page + 1 - s.first.page)).map (s.first.page + ·)

/-- **What is selected on each page**: the page and its first and last cell. The bands, the copied text and
the marks (30.12b) are made of this alone. Pages without text are left out. -/
def Part.ranges (o : Part) : List (Nat × Nat × Nat) :=
  match o.sel with
  | none => []
  | some s => s.pages.filterMap fun p =>
    let n := (o.cells p).size
    if n == 0 then none
    else some (p, if p == s.first.page then s.first.cell else 0, if p == s.last.page then s.last.cell else n - 1)

/-- The text of all pages of the selection is there. -/
def Part.complete (o : Part) : Bool := o.sel.all fun s => s.pages.all fun p => (o.text p).isSome

/-- **The text that Copy takes**: `Select.rangeText` of each page, with an empty line between pages. -/
def Part.selected (o : Part) : String :=
  "\n\n".intercalate (o.ranges.map fun (p, a, b) => Select.rangeText (o.cells p) a b)

/-- How many of these characters the pages do not show (`Select.PageIndex.hiddenChars`). -/
def Part.unseen (o : Part) : Nat :=
  (o.ranges.map fun (p, a, b) => match o.text p with
    | some (.ok ix) => ix.hiddenChars a b
    | _ => 0).sum

end LeanPdf.Shell.Gui.Overlay
