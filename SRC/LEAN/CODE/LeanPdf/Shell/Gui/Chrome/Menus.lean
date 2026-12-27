import LeanPdf.Shell.Gui.Chrome.Layout

/-!
# The menus (task 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. Which rows a menu has, and where it is
drawn. The entries come from the command table (`Menu.menubar`, `Toolbar.overflow`, `Menu.popupMarks`), as
those of the Tk viewer; `GuiTests/GuiChrome.lean` checks that they are the same.

The menus are flat until lean-gtk has submenus (need G6d): the five highlight colours, a submenu in Tk, are
five rows. What is on has a check mark, which is drawn: the font that lean-gtk carries has no `✓`.
-/

namespace LeanPdf.Shell.Gui.Chrome

open LeanPdf.Shell.App

/-- A row of a menu. -/
structure Row where
  /-- What it says. -/
  title : String := ""
  /-- The shortcut. -/
  keys : String := ""
  /-- It is on. -/
  checked : Bool := false
  /-- What choosing it sends; empty: it cannot be used now. -/
  send : List Gui.Msg := []
  /-- It is a line between groups. -/
  sep : Bool := false
  /-- Which character of the title chooses it while the menu is open; it is underlined. -/
  underline : Option Nat := none

/-- Whether the row can be chosen. -/
def Row.live (r : Row) : Bool := !r.send.isEmpty

/-- The letter that chooses the row. -/
def Row.letter (r : Row) : Option Char := (r.underline.bind (r.title.toList[·]?)).map (·.toLower)

/-- Whether menus have underlined letters: not on a Mac. Like Tk's, only those of the menu bar have them. -/
def underlines (s : State) : Popup → Bool
  | .menu _ => s.opts.platform != .aqua
  | _ => false

/-- Whether a command that turns something on or chooses a mode has its check mark. -/
def checked (s : State) : Menu.Cmd → Bool
  | .outline => s.side.shown
  | .hlTool => s.edit.ui.tool
  | .showAll => s.edit.ui.showAll
  | .scrollPage => s.canvas.mode == .page
  | .scrollVertical => s.canvas.mode == .vertical
  | .spreadNone => s.canvas.spread == .none
  | .spreadOdd => s.canvas.spread == .odd
  | .spreadEven => s.canvas.spread == .even
  | _ => false

/-- The row of a command. -/
def rowOf (s : State) (c : Menu.Cmd) : Row :=
  { title := c.label, keys := c.accelOn s.opts.platform, checked := checked s c, underline := some c.underline
    send := if c.enabled s.context then [.command c s.chrome.act] else [] }

/-- The rows of the highlight colours. -/
def colourRows (s : State) (title : String) : List Row :=
  Marks.Color.all.map fun c =>
    { title := s!"{title}: {c.label}", checked := s.edit.colour == c
      send := if s.pages.size > 0 then [.edit (.highlight (some c))] else [] }

/-- The rows of an entry of the command table. -/
def rowsOf (s : State) (colours : String) : Menu.Entry → List Row
  | .cmd c | .check c _ => [rowOf s c]
  | .sep => [{ sep := true }]
  | .colors _ => colourRows s colours

/-- The context menu of the pages: Copy, Select All on Page and Find, the entries of the marks, and those
of the Tk viewer's setup script. -/
def contextEntries : List Menu.Entry :=
  [.cmd .copy, .cmd .selectAll, .cmd .find] ++ Menu.popupMarks ++
    [.sep, .cmd .outline, .cmd .back, .cmd .forward, .cmd .gotoPage]

/-- **The rows of a menu.** -/
def rows (s : State) : Popup → List Row
  | .menu i => match Menu.menubar[i]? with
    | none => []
    | some m => m.entries.flatMap (rowsOf s Menu.colorsLabel) ++
        (if m.entries.any (·.cmd? == some .about) then
          [{ sep := true }, { title := "Files touched...", send := [.chrome .filesTouched], underline := some 0 }] else [])
  | .more =>
    let left := (leftOut s).map fun b =>
      ({ title := b.tip
         send := match b.act with
          | .tool t => if t.enabled s.context then [.edit (.tool t)] else []
          | .cmd c => (rowOf s c).send
          | .more => [] } : Row)
    left ++ (if left.isEmpty then [] else [{ sep := true }]) ++
      Toolbar.overflow.map fun | some c => rowOf s c | none => { sep := true }
  | .zoom => Toolbar.ZoomChoice.presets.map fun z =>
      { title := z.label, checked := s.canvas.choice.selected == z.key
        send := if s.pages.size > 0 then [.canvas (.zoom (.choose z))] else [] }
  | .view => Toolbar.ViewChoice.all.map fun v =>
      let (mode, spread) := v.modes s.canvas.spread
      { title := v.label, checked := Toolbar.ViewChoice.ofModes s.canvas.mode s.canvas.spread == v
        send := if s.pages.size > 0 then [.canvas (.scrollMode mode), .canvas (.spread spread)] else [] }
  | .context => contextEntries.flatMap fun
    -- A note goes where the menu was opened.
    | .cmd .addNote => let r := rowOf s .addNote
      [if r.send.isEmpty then r else { r with send := [.edit (.note s.chrome.menuAt)] }]
    | e => rowsOf s Menu.popColorsLabel e
  | .attachment row => [{ title := "Save attachment as...", send := [.side (.attachmentSave row)] }]

/-! ### Where they are -/

/-- The height of a row. -/
def Row.height (r : Row) : Int := if r.sep then 9 else 25

/-- The rows with their places in the menu's own coordinates. -/
def rowBoxes (width : Int) (rs : List Row) : List (Nat × Row × Box) :=
  ((rs.foldl (fun (acc : Nat × Int × List (Nat × Row × Box)) r =>
    (acc.1 + 1, acc.2.1 + r.height, (acc.1, r, ⟨1, acc.2.1, width - 2, r.height⟩) :: acc.2.2))
    (0, 5, [])).2.2).reverse

/-- The size of a menu with these rows. -/
def menuSize (rs : List Row) : Int × Int :=
  let widest (f : Row → String) : Int := rs.foldl (fun n r => max n (Look.width (f r))) 0
  let keys := widest (·.keys)
  (widest (·.title) + 32 + 18 + (if keys == 0 then 0 else keys + 26),
    rs.foldl (fun h r => h + r.height) 10)

/-- What a menu hangs on. -/
def anchor (s : State) : Popup → Option Box
  | .menu i => ((headings s).find? (·.1 == i)).map (·.2.2)
  | .more => pieceBox s Piece.isMore
  | .zoom => pieceBox s (· == .zoom)
  | .view => pieceBox s (· == .view)
  | .context | .attachment _ => s.chrome.menuAt.map fun p =>
      ⟨p.x.toRat.floor, p.y.toRat.floor - strip s, 1, 1⟩

/-- **Where a menu is drawn**: below what it hangs on, moved so that it stays in the window, and not higher
than that; then it scrolls. -/
def menuBox (s : State) (p : Popup) (rs : List Row) : Option Box :=
  (anchor s p).map fun a =>
    let (w, h) := menuSize rs
    let (width, height) := inner s
    let h := min h height
    ⟨max 0 (min a.x (width - w)), max 0 (min (a.y + a.h + 1) (height - h)), w, h⟩

/-- The next row that can be chosen after `at?` (upwards: before it), starting again at the other end. -/
def nextRow (rs : List Row) (at? : Option Nat) (down : Bool) : Option Nat :=
  let n := rs.length
  let live (i : Nat) : Bool := (rs[i]?).any (·.live)
  let order := match at? with
    | none => if down then List.range n else (List.range n).reverse
    | some i => (List.range n).map fun k => if down then (i + 1 + k) % n else (i + 2 * n - 1 - k) % n
  order.find? live

end LeanPdf.Shell.Gui.Chrome
