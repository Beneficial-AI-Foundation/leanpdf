import LeanPdf.Shell.Gui.Chrome.Words

/-!
# Where the bars and their controls are (task 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. All in logical pixels of the window's
content (`Chrome.Box`). The bars from top to bottom: the identity line, the menu bar, the tool bar, the
go-to bar and the find bar; then the canvas; then the warning about fonts and the status line.
-/

namespace LeanPdf.Shell.Gui.Chrome

open LeanPdf.Shell.App

/-- The height of the strip that lean-gtk draws over a window in full screen
(`LeanGtk/Widgets/WindowChrome.lean`, `inset`). -/
def strip (s : State) : Int := if s.chrome.fullScreen then 32 else 0

/-- Size of the window's content. -/
def inner (s : State) : Int × Int :=
  (((s.window.1 : Rat) / s.opts.scale.factor).floor,
    ((s.window.2 : Rat) / s.opts.scale.factor).floor - strip s)

/-- A bar. -/
inductive Band where
  /-- Who shows which file. -/
  | identity
  /-- The menu bar. -/
  | menubar
  /-- The tool bar. -/
  | toolbar
  /-- The go-to bar. -/
  | goto
  /-- The find bar. -/
  | find
  /-- The warning about fonts. -/
  | fonts
  /-- The status line. -/
  | status
  deriving DecidableEq, Repr

/-- Its height. -/
def Band.height : Band → Int
  | .identity => 24
  | .menubar => 28
  | .toolbar => 41
  | .goto | .find => 37
  | .fonts => 25
  | .status => 25

/-- The bars above the canvas, from the top. -/
def above (s : State) : List Band :=
  let c := s.chrome
  if !s.opts.bars then [] else
  (if showsIdentity s then [.identity] else []) ++ (if c.hidden.menubar || s.opts.systemMenu then [] else [.menubar]) ++
    (if c.hidden.toolbar then [] else [.toolbar]) ++ (if c.gotoText.isSome then [.goto] else []) ++
    (if s.overlay.findOpen then [.find] else [])

/-- The bars below the canvas, from the top. -/
def below (s : State) : List Band :=
  if !s.opts.bars then [] else (if (fontNote s).isEmpty then [] else [.fonts]) ++ [.status]

/-- The height of some bars. -/
def heightOf (bands : List Band) : Int := bands.foldl (fun h b => h + b.height) 0

/-- Where a bar is, if it is shown. -/
def bandBox (s : State) (b : Band) : Option Box :=
  let (w, h) := inner s
  let find (bands : List Band) (top : Int) : Option Box :=
    if bands.contains b then some ⟨0, top + heightOf (bands.takeWhile (· != b)), w, b.height⟩ else none
  (find (above s) 0).orElse fun _ => find (below s) (h - heightOf (below s))

/-- What the bars take from the window, device pixels: above (lean-gtk's strip with it) and below. -/
def taken (s : State) : Nat × Nat :=
  let px (n : Int) : Nat := (s.opts.scale.edge (.ofPx n)).toNat
  (px (strip s + heightOf (above s)), px (heightOf (below s)))

/-! ### The menu bar -/

/-- The headings of the menu bar with their places. -/
def headings (s : State) : List (Nat × Menu.Menu × Box) :=
  match bandBox s .menubar with
  | none => []
  | some b =>
    let step := fun (acc : Int × List (Nat × Menu.Menu × Box)) (m : Nat × Menu.Menu) =>
      let w := Look.width m.2.label + 18
      (acc.1 + w, (m.1, m.2, ⟨acc.1, b.y + 2, w, b.h - 4⟩) :: acc.2)
    (((List.range Menu.menubar.length).zip Menu.menubar).foldl step (4, [])).2.reverse

/-! ### The tool bar -/

/-- A piece of the tool bar. -/
inductive Piece where
  /-- A button. -/
  | button (b : Toolbar.Button)
  /-- A separator. -/
  | sep
  /-- The page field. -/
  | field
  /-- "of N". -/
  | count (text : String)
  /-- The choices of the zoom. -/
  | zoom
  /-- The choices of the view mode. -/
  | view
  deriving DecidableEq, Repr

/-- What stands after the page field. -/
def countText (s : State) : String := Toolbar.ofText (labelsOf s) s.canvas.page s.pages.size

/-- The pieces of an item of `Toolbar.layout`, each with its width and the space before it. -/
def piecesOf (s : State) : Toolbar.Item → List (Piece × Int × Int)
  | .button b => if b.visible s.context then [(.button b, 32, 0)] else []
  | .sep _ => [(.sep, 9, 0)]
  | .pageField =>
    -- The width is that of the last page's text, so that nothing moves while the document scrolls.
    let widest := Toolbar.ofText (labelsOf s) (s.pages.size - 1) s.pages.size
    [(.field, 56, 6), (.count (countText s), max 24 (Look.width widest + 4), 6)]
  | .viewBox => [(.view, 56, 6)]
  | .zoomBox => [(.zoom, 150, 6)]

/-- The width of some pieces. -/
def widthOf (ps : List (Piece × Int × Int)) : Int := ps.foldl (fun n (_, w, gap) => n + w + gap) 0

/-- Drops pieces from the left until the rest is at most `room` wide; the last one, `»`, stays. -/
def shorten (room : Int) : List (Piece × Int × Int) → List (Piece × Int × Int)
  | [] => []
  | [p] => [p]
  | p :: ps => if widthOf (p :: ps) ≤ room then p :: ps else shorten room ps

/-- **The tool bar**: every piece with its place. The groups are those of `Toolbar.layout`: the first at the
left edge, the second in the middle, the third at the right edge. In a narrow window the third loses its
first buttons, which then are in the `»` menu (`leftOut`), and after that the second goes. -/
def tools (s : State) : List (Piece × Box) :=
  match bandBox s .toolbar with
  | none => []
  | some b =>
    let group (i : Nat) := (((Toolbar.layout[i]?).map (·.2)).getD []).flatMap (piecesOf s)
    let put (x : Int) (ps : List (Piece × Int × Int)) : List (Piece × Box) :=
      (ps.foldl (fun (acc : Int × List (Piece × Box)) (p, w, gap) =>
        (acc.1 + gap + w, (p, ⟨acc.1 + gap, b.y + 4, w, 32⟩) :: acc.2)) (x, [])).2.reverse
    let (left, middle) := (group 0, group 1)
    let leftEnd := 6 + widthOf left + 8
    let middle := if leftEnd + widthOf middle + 8 + 38 ≤ b.w then middle else []
    let at' := max leftEnd ((b.w - widthOf middle) / 2)
    let right := shorten (b.w - 6 - (at' + widthOf middle + 8)) (group 2)
    put 6 left ++ put at' middle ++ put (b.w - 6 - widthOf right) right

/-- The buttons that have no room in the tool bar. -/
def leftOut (s : State) : List Toolbar.Button :=
  let shown := (tools s).filterMap fun | (.button b, _) => some b.path | _ => none
  if shown.isEmpty then []
  else Toolbar.buttons.filter fun b => b.visible s.context && !shown.contains b.path

/-- Where a piece is. -/
def pieceBox (s : State) (is : Piece → Bool) : Option Box := ((tools s).find? (is ·.1)).map (·.2)

/-- Whether a piece is the button that opens the `»` menu. -/
def Piece.isMore : Piece → Bool
  | .button b => b.act == .more
  | _ => false

/-! ### The go-to bar and the find bar -/

/-- The parts of the go-to bar: label, field, Go, Close. -/
def gotoBoxes (b : Box) : Box × Box × Box × Box :=
  let label := Look.width "Go to page (number or label):" + 4
  (⟨8, b.y + 4, label, 28⟩, ⟨16 + label, b.y + 4, 130, 28⟩, ⟨152 + label, b.y + 4, 44, 28⟩,
    ⟨202 + label, b.y + 4, 56, 28⟩)

/-- The parts of the find bar: label, field, Previous, Next, Close, note. -/
def findBoxes (b : Box) : Box × Box × Box × Box × Box × Box :=
  let field := max 80 (min 260 (b.w - 290))
  let x := 48 + field
  (⟨8, b.y + 4, 34, 28⟩, ⟨42, b.y + 4, field, 28⟩, ⟨x, b.y + 4, 72, 28⟩, ⟨x + 78, b.y + 4, 48, 28⟩,
    ⟨x + 132, b.y + 4, 56, 28⟩, ⟨x + 198, b.y + 4, max 0 (b.w - x - 206), 28⟩)

end LeanPdf.Shell.Gui.Chrome
