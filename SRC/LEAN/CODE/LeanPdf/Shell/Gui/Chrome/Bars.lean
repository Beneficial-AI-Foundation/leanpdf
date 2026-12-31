import LeanPdf.Shell.Gui.Chrome.Menus
import LeanGtk.View.Primitives

/-!
# The bars and menus as lean-gtk draws them (task 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. Each bar is one `Look.area`: a picture of
all that does not react, controls, and labels over them. The places are those of `Chrome/Layout.lean`
and `Chrome/Menus.lean`.
-/

namespace LeanPdf.Shell.Gui.Chrome

open LeanPdf.Shell.App
open LeanGtk (Group DisplayList)
open Look

/-- The words of the identity line, drawn by this program and never by the document. -/
def identityText (s : State) : String := Viewer.identityLine (pathOf s)

/-- The picture behind the bars `bands`, which fill the box `b`: their colours and lines, separators, frames
of the boxes of the tool bar. -/
def backdrop (s : State) (bands : List Band) (b : Box) : LeanGtk.View Gui.Msg :=
  let boxes := bands.filterMap fun band => (bandBox s band).map (band, ·)
  let pieces := if bands.contains .toolbar then tools s else []
  picture b b fun px _ =>
    (boxes.flatMap fun (band, r) => match band with
      | .identity => [filled (px r) s.colours.strip]
      | .menubar => [filled (px r) s.colours.bar]
      | .fonts => [filled (px r) s.colours.warning]
      | .status => [filled (px r) s.colours.bar, filled (px ⟨r.x, r.y, r.w, 1⟩) s.colours.line]
      | _ => [filled (px r) s.colours.bar, filled (px ⟨r.x, r.y + r.h - 1, r.w, 1⟩) s.colours.line]) ++
    pieces.filterMap fun
      | (.sep, r) => some (filled (px ⟨r.x + 4, r.y + 6, 1, 20⟩) s.colours.sep)
      | _ => none

/-- The line under the character `i` of a text that begins at `x` in the row `r`. -/
def underlineOf (r : Box) (x : Int) (title : String) (i : Nat) : Option Box := do
  let c ← title.toList[i]?
  return ⟨x + Look.width (title.take i).toString, r.y + r.h / 2 + 7, Look.width (toString c), 1⟩

/-- The headings of the menus. A tap opens the menu; while one is open the pointer opens the next. -/
def menubarView (s : State) (b : Box) : LeanGtk.View Gui.Msg := Group do
  for (i, m, r) in headings s do
    control s b r s!"menu {i}" m.label (some (.chrome (.popup (.menu i)))) s.colours.bar (role := .menuItem) fun face d k =>
      ((face.fill s.colours (s.chrome.popup == some (.menu i))).toList.map fun c =>
        DisplayList.roundedRect d (.ofRat (4 * k)) (.solid c))
    label s b r m.label s.colours.text .center
  if underlines s (.menu 0) then
    picture b b fun px _ => (headings s).filterMap fun (_, m, r) =>
      (underlineOf r (r.x + (r.w - Look.width m.label) / 2) m.label m.underline).map fun q => filled (px q) s.colours.text

/-- What a tool or command of the tool bar sends. -/
def buttonTap (s : State) (t : Toolbar.Button) : Option Gui.Msg :=
  if !t.enabled s.context then none
  else match t.act with
    | .cmd c => some (.command c)
    | .tool t => some (.edit (.tool t))
    | .more => some (.chrome (.popup .more))

/-- Whether a button of the tool bar is on. -/
def buttonOn (s : State) (t : Toolbar.Button) : Bool :=
  match t.act with
  | .cmd c => checked s c
  | .tool t => s.pages.size > 0 && Toolbar.pressed s.edit.ui t
  | .more => s.chrome.popup == some .more

/-- The current page in the page field. While the user types, the empty field shows it too. -/
def pageText (s : State) : String := Toolbar.entryText (labelsOf s) s.canvas.page

/-- A box of the tool bar that opens a menu: a frame and a chevron. -/
def choiceBox (s : State) (b r : Box) (key name : String) (popup : Popup)
    (icon : Option String := none) : LeanGtk.View Gui.Msg := Group do
  let tap : Option Gui.Msg := if s.pages.isEmpty then none else some (.chrome (.popup popup))
  control s b r key name tap s.colours.bar (tip := name) fun face d k =>
    [.roundedRect d (.ofRat (4 * k)) (.solid ((face.fill s.colours (s.chrome.popup == some popup)).getD s.colours.paper)),
     .border d (.ofRat (4 * k)) (.ofRat k) (.solid s.colours.sep)]
  let colour := if tap.isSome then s.colours.ink else s.colours.inkOff
  iconAt s b ⟨r.x + r.w - 27, r.y, 32, 32⟩ "chevron" colour
  if let some name := icon then iconAt s b ⟨r.x + 1, r.y, 32, 32⟩ name colour

/-- The tool bar. -/
def toolbarView (s : State) (b : Box) : LeanGtk.View Gui.Msg := Group do
  for (p, r) in tools s do
    match p with
    | .button t =>
      let tip := s.opts.platform.keyText t.tip
      iconButton s b r t.path t.icon tip (buttonTap s t) (buttonOn s t)
    | .sep => pure ()
    | .field =>
      if s.pages.isEmpty then
        picture b ⟨r.x, r.y + 2, r.w, 28⟩ fun px k =>
          [.border (px ⟨r.x, r.y + 2, r.w, 28⟩) (.ofRat (4 * k)) (.ofRat k) (.solid s.colours.sep)]
      else
        let typing := s.chrome.field
        field s b ⟨r.x, r.y + 2, r.w, 28⟩ .page (if typing.isSome then pageText s else "Page")
          (typing.getD (pageText s)) fun t => .chrome (.page (.edit t))
    | .count t => label s b r t
    | .zoom =>
      choiceBox s b r "zoom" "Zoom" .zoom
      label s b { r with x := r.x + 10, w := r.w - 40 } s.canvas.choice.label
        (if s.pages.isEmpty then s.colours.inkOff else s.colours.ink)
    | .view =>
      let v := Toolbar.ViewChoice.ofModes s.canvas.mode s.canvas.spread
      choiceBox s b r "view" v.label .view (icon := some v.key)

/-- The go-to bar: `r` in the area `b`. -/
def gotoView (s : State) (b r : Box) : LeanGtk.View Gui.Msg := Group do
  let (l, f, go, close) := gotoBoxes r
  label s b l "Go to page (number or label):"
  field s b f .goto "Go to page" (s.chrome.gotoText.getD "") fun t => .chrome (.goto (.edit t))
  textButton s b go "goto go" "Go" (some (.chrome (.goto .commit))) (ground := s.colours.bar)
  textButton s b close "goto close" "Close" (some (.chrome (.goto .revert))) (ground := s.colours.bar)

/-- The find bar. What it finds is the overlay's part (task 30.12). -/
def findView (s : State) (b r : Box) : LeanGtk.View Gui.Msg := Group do
  let (l, f, prev, next, close, note) := findBoxes r
  label s b l "Find:"
  field s b f .find "Find" s.overlay.findText fun t => .overlay (.find (.edit t))
  textButton s b prev "find prev" "Previous" (some (.overlay (.find .prev))) (ground := s.colours.bar)
  textButton s b next "find next" "Next" (some (.overlay (.find .next))) (ground := s.colours.bar)
  textButton s b close "find close" "Close" (some (.overlay (.find .stop))) (ground := s.colours.bar)
  label s b note (oneLine s.overlay.findNote) s.colours.dim

/-- **The bars** `bands` as one area. -/
def barsView (s : State) (bands : List Band) (key : String) : Option (LeanGtk.View Gui.Msg) := do
  let first ← bands.head?
  let start ← bandBox s first
  let b : Box := { start with h := heightOf bands }
  return (area b do
    backdrop s bands b
    for band in bands do
      if let some r := bandBox s band then
        let line : Box := { r with x := r.x + 8, w := r.w - 16 }
        match band with
        | .identity => label s b line (identityText s) s.colours.stripInk
        | .menubar => menubarView s b
        | .toolbar => toolbarView s b
        | .goto => gotoView s b r
        | .find => findView s b r
        | .fonts => label s b line (fontNote s) s.colours.warningInk
        | .status => label s b line (statusText s) s.colours.dim).id key

/-! ### Menus and tooltips -/

/-- The open menu. A click in it never reaches what is below. -/
def menuView (s : State) (p : Popup) : Option (LeanGtk.View Gui.Msg) := do
  let rs := rows s p
  let b ← menuBox s p rs
  let (w, h) := menuSize rs
  let all : Box := ⟨0, 0, w, h⟩
  let content : LeanGtk.View Gui.Msg := area all do
    -- A row that is off takes no click; without this one what is below the menu would get it.
    .emit {
      kind := .custom "Menu", key := some (LeanGtk.Storable.encode s.canvas.clicks)
      props := { minimum := ⟨len w, len h⟩, draw := some fun _ _ _ => .container [] }
      handlers := { onTap := some (.chrome (.choose rs.length)) } }
    picture all all fun px _ => (filled (px all) s.colours.paper) ::
      (rowBoxes w rs).filterMap fun (_, r, q) =>
        if r.sep then some (filled (px ⟨q.x + 8, q.y + 4, q.w - 16, 1⟩) s.colours.line) else none
    for (i, r, q) in rowBoxes w rs do
      if !r.sep then
        let lit := s.chrome.row == some i
        control s all q s!"row {i}" r.title (if r.live then some (.chrome (.choose i)) else none)
            s.colours.paper (role := .menuItem) (checked := if r.checked then some true else none) fun face d _ =>
          if lit || face == .hover || face == .press then [filled d s.colours.hover] else []
        let colour := if r.live then s.colours.text else s.colours.inkOff
        if r.checked then iconAt s all { q with w := 32 } "check" colour
        label s all { q with x := q.x + 31, w := q.w - 31 } r.title colour
        if underlines s p then
          if let some u := r.underline.bind (underlineOf q (q.x + 31) r.title) then
            picture all u fun px _ => [filled (px u) colour]
        if !r.keys.isEmpty then
          label s all { q with w := q.w - 16 } r.keys (if r.live then s.colours.dim else s.colours.inkOff) .trailing
  let shown : LeanGtk.View Gui.Msg := if h ≤ b.h then content else LeanGtk.ScrollView content
  let (width, height) := inner s
  let whole : Box := ⟨0, 0, width, height⟩
  return Group do
    place whole b (shown.frame (width := some (len b.w)) (height := some (len b.h)))
    picture whole ⟨b.x - 1, b.y - 1, b.w + 2, b.h + 2⟩ fun px k =>
      [.border (px b) 0 (.ofRat k) (.solid s.colours.edge)]

/-- The tooltip of the control under the pointer: below it, or above it at the lower edge. -/
def tipView (s : State) : Option (LeanGtk.View Gui.Msg) := do
  guard (s.chrome.tip && s.chrome.popup.isNone)
  let spot ← s.chrome.hover
  guard !spot.tip.isEmpty
  let (width, height) := inner s
  let lines := (spot.tip.splitOn "\n").map (fit (min 520 (width - 16)))
  let w := lines.foldl (fun n t => max n (Look.width t)) 0 + 14
  let h : Int := 18 * lines.length + 6
  let a := spot.at'
  let y := if a.y + a.h + 6 + h ≤ height then a.y + a.h + 6 else max 0 (a.y - h - 4)
  let b : Box := ⟨max 0 (min (a.x + 4) (width - w)), y, w, h⟩
  let whole : Box := ⟨0, 0, width, height⟩
  return Group do
    picture whole b fun px k => [filled (px b) s.colours.paper, .border (px b) 0 (.ofRat k) (.solid s.colours.edge)]
    for (t, i) in lines.zipIdx do
      label s whole ⟨b.x + 7, b.y + 3 + 18 * i, w, 18⟩ t s.colours.text

end LeanPdf.Shell.Gui.Chrome
