import LeanPdf.Shell.Gui.Model
import LeanPdf.Shell.Gui.Chrome.Icons
import LeanPdf.Shell.Gui.Chrome.Colours
import LeanPdf.Shell.Gui.Chrome.Widths
import LeanPdf.Shell.App.Words
import LeanGtk.Widgets.TextField
import LeanGtk.View.Builder
import LeanGtk.View.Modifiers
import LeanGtk.View.Offset
import LeanGtk.View.Environment

/-!
# How the bars and panels are drawn (task 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The colours are in `Chrome/Colours.lean`, in a light and
a dark set; `State.colours` is the one that is shown. Everything has a fixed place: a bar or a panel is one `area`, and what is in it is
given its `Box` in the coordinates of the window's content. So the places of menus, tooltips and presses
are known without lean-gtk's layout, and no part of the window depends on another one's text.

**A control is a drawn node, not lean-gtk's button** (`control`): a button has square corners and turns
white with a blue edge under the pointer, and after a click it keeps the keyboard focus, so that Space,
which scrolls, would press it again. Tab goes round the bars by `Chrome.stops`, and `control` draws the ring.
-/

namespace LeanPdf.Shell.Gui.Look

open LeanGtk hiding Box
open Chrome

/-! ### Colours -/

/-- The colours of the window now. -/
def _root_.LeanPdf.Shell.Gui.State.colours (s : State) : Colours := .of s.chrome.dark

/-- Paper of the document, which is white in both modes: a thumbnail that is not there yet, the box in which a text for
the page is typed. -/
def sheet : Rgba := .ofRgb 0xff 0xff 0xff

/-! ### Text -/

/-- The size of the small font (`Font.caption`), in which the window is written. -/
def size : Nat := 13

/-- The width of a text in the small font, logical pixels, rounded up. -/
def width (s : String) : Int := ((s.foldl (fun n c => n + Widths.advance c) 0) * size + 999) / 1000

/-- One step of `wrap`: a word goes into the last line if it fits there, else into a new one; a word that is wider
than a line is cut into pieces. The last line is the first of the list. -/
def addWord (room : Int) (lines : List String) (w : String) : List String :=
  let l := lines.headD ""
  let ls := lines.tail
  let joined := if l.isEmpty then w else l ++ " " ++ w
  if width joined ≤ room then joined :: ls
  else
    let start := if l.isEmpty then ls else l :: ls
    let (piece, done) := w.toList.foldl (init := ("", start)) fun (piece, done) c =>
      if width (piece.push c) ≤ room || piece.isEmpty then (piece.push c, done) else (String.singleton c, piece :: done)
    piece :: done

/-- A text in lines of at most `room` pixels. -/
def wrap (room : Int) (text : String) : List String :=
  (text.splitOn "\n").flatMap fun line => ((line.splitOn " ").foldl (addWord room) [""]).reverse

#guard wrap 100 "one two three four five six\n\nseven" == ["one two three", "four five six", "", "seven"] ||
  (wrap 100 "one two three four five six\n\nseven").all (width · ≤ 100)
#guard String.join (wrap 60 ("".pushn 'a' 100)) == "".pushn 'a' 100

/-- The text, cut with `…` to `room` pixels. -/
def fit (room : Int) (s : String) : String :=
  -- No character is narrower than 3 pixels, but for marks: a long text need not be read to its end.
  let head := (s.take (room.toNat / 3 + 1)).toString
  if head.length == s.length && width s ≤ room then s
  else
    let room := (max 0 (room - 12)).toNat * 1000 / size
    let rec cut : List Char → Nat → List Char
      | [], _ => []
      | c :: cs, used => if used + Widths.advance c ≤ room then c :: cut cs (used + Widths.advance c) else []
    String.ofList (cut head.toList 0) ++ "…"

#guard width "of 15" == 30 && fit 100 "of 15" == "of 15"
#guard width "Введение: ёлка" ≤ 100 && fit 100 "Введение: ёлка" == "Введение: ёлка"
#guard fit 40 "a long name.pdf" == "a lo…" && width (fit 40 "a long name.pdf") ≤ 40

/-! ### Boxes -/

/-- Logical pixels as a length. -/
def len (n : Int) : Len := .ofPx n

/-- The box as a rectangle of lean-gtk. -/
def rect (b : Box) : Rect := ⟨len b.x, len b.y, len (b.x + b.w), len (b.y + b.h)⟩

/-- A part of the window: `b` is where it lies, `content` gets it, to place what is inside. What leaves the
box is cut off. -/
def area (b : Box) (content : ViewM Gui.Msg PUnit) : LeanGtk.View Gui.Msg :=
  ((ZStack (alignment := ⟨.leading, .top⟩) content).frame (width := some (len b.w)) (height := some (len b.h))
    (alignment := ⟨.leading, .top⟩)).clipped

/-- Moves a view to its box inside the area `b`. -/
def place (b at' : Box) (v : LeanGtk.View Gui.Msg) : LeanGtk.View Gui.Msg :=
  v.offset ⟨len (at'.x - b.x), len (at'.y - b.y)⟩

/-- A picture without a function: backgrounds, lines, icons. `draw` gets a function that takes a box to
device pixels, and the device pixels of one logical pixel. -/
def picture (b at' : Box) (draw : (Box → Rect) → Rat → List DisplayList) : LeanGtk.View Gui.Msg :=
  place b at' <| .emit {
    kind := .custom "Picture"
    props := {
      minimum := ⟨len at'.w, len at'.h⟩
      draw := some fun frame scale _ =>
        let edge (n : Int) : Len := .ofPx (scale.edge (len n))
        let x0 : Len := .ofPx frame.x0
        let y0 : Len := .ofPx frame.y0
        .container (draw (fun q => ⟨x0 + edge (q.x - at'.x), y0 + edge (q.y - at'.y),
          x0 + edge (q.x + q.w - at'.x), y0 + edge (q.y + q.h - at'.y)⟩) scale.factor) } }

/-- A filled rectangle. -/
def filled (r : Rect) (colour : Rgba) : DisplayList := .roundedRect r 0 (.solid colour)

/-- **A picture that stays the same**, placed in the box: a text or an icon. -/
def still (s : State) (b at' : Box) (t : Still) (align : HorizontalAlignment := .center) :
    LeanGtk.View Gui.Msg :=
  let image := s.chrome.stills[t]?
  place b at' <| .emit {
    kind := .custom Still.node
    props := {
      minimum := ⟨len at'.w, len at'.h⟩, text := t.what, label := t.tag
      accessibilityLabel := if t.kind == .icon then none else some t.what
      accessibilityRole := if t.kind == .icon then none else some .staticText
      draw := some fun frame _ _ => match image with
        | none => .container []
        | some i =>
          let x := match align with
            | .leading | .guide _ => frame.x0 - Still.margin
            | .center => (frame.x0 + frame.x1 - i.w) / 2
            | .trailing => frame.x1 - i.w + Still.margin
          .transform ⟨1, 0, 0, 1, x, (frame.y0 + frame.y1 - i.h) / 2⟩ (.image i .nearest) } }

/-- A line of text. In the small font it is cut to the box. What could reorder the text around it, or break the
line, becomes a space, as in the identity line. -/
def label (s : State) (b at' : Box) (text : String) (colour : Rgba := s.colours.ink)
    (align : HorizontalAlignment := .leading) (kind : Still.Kind := .small) : LeanGtk.View Gui.Msg :=
  let text := if text.any App.Links.unsafeChar then App.Viewer.identityClean text else text
  let what := if kind == .small then fit at'.w text else text
  if what.isEmpty then ⟨fun acc => (⟨⟩, acc)⟩ else still s b at' { kind, colour := packed colour, what } align

/-- An icon in the middle of a box. -/
def iconAt (s : State) (b at' : Box) (name : String) (colour : Rgba) : LeanGtk.View Gui.Msg :=
  still s b at' { kind := .icon, colour := packed colour, what := name }

/-- How a control looks now. -/
inductive Face where
  /-- As always. -/
  | rest
  /-- The pointer is on it. -/
  | hover
  /-- It is pressed. -/
  | press
  /-- It cannot be used now. -/
  | off
  deriving DecidableEq, Repr

/-- The colour behind a control of a bar; `on`: it is switched on. -/
def Face.fill (f : Face) (c : Colours) (isOn : Bool) : Option Rgba :=
  match f with
  | .press => some c.press
  | .hover => some c.hover
  | .rest => if isOn then some c.on else none
  | .off => none

/-- Part of the key of every control: a control is another node after a click and after Tab, also in a
question, so that lean-gtk's own focus, which nobody sees, does not stay on it. -/
def birth (s : State) : Nat := s.canvas.clicks + s.chrome.tabs + s.files.turns

/-- The name of a control's node; `Chrome.stops` looks for it. Its `label`, which nobody sees, is the key of the control. -/
def controlNode : String := "Control"

/-- A grid of one cell of the box's size. Its child gets this size; a frame would leave a field or a
button as small as its text. -/
def cell (b : Box) : LeanGtk.Grid :=
  { columns := #[.fixed (len b.w)], rows := #[.fixed (len b.h)], cells := #[⟨0, 0, 1, 1⟩]
    valid := by simp [GridCell.Valid], apart := by simp }

/-- **A control**: a tap sends `tap`; `none`: it cannot be used now. `key` names it in the whole window.
`draw` gets its look, its rectangle in device pixels and the device pixels of one logical pixel. `born`: only for a
control that lean-gtk's own focus is to press (`Overlay.question`), whose identity must be known in advance.

**Under the pointer a button of lean-gtk lies over it**, because only on a button a click counts however long it lasts and
wherever the pointer went before the release (`Grab.control`); on another view it is lost after 250 ms. The button stays
until the release (`Part.under`). It is not on every control, because lean-gtk paints the shape of a button whatever its
colours are, and then each frame of a scroll or a pinch took a quarter longer. A press that comes before the window shows
the button is on the node below; then the button waits for the release, and the click counts if it is short.

What lean-gtk paints is not our look. So the button is a plain one without colours, which leaves an edge under the
pointer, and our look lies over it once more, on `ground`, the colour that the control lies on. `round`: the ground has
round corners, a little less round than those of the button that it covers, for a control in the corner of a round
panel. -/
def control (s : State) (b at' : Box) (key name : String) (tap : Option Gui.Msg)
    (ground : Rgba) (draw : Face → Rect → Rat → List DisplayList) (tip : String := "")
    (role : A11y.Role := .button) (checked : Option Bool := none) (born : Nat := birth s) (round : Bool := false) :
    LeanGtk.View Gui.Msg :=
  let c := s.chrome
  let here := c.hover.any (·.key == key)
  let face : Face := if tap.isNone then .off else if here && c.held then .press else if here then .hover else .rest
  let spot : Spot := { key, clicks := born, tip, at' }
  let look (under : List DisplayList) (r : Rect) (k : Rat) : DisplayList :=
    .container (under ++ draw face r k ++
      if c.ring == some key then [.border r (.ofRat (4 * k)) (.ofRat (2 * k)) (.solid s.colours.focus)] else [])
  let rect (frame : LeanGtk.IRect) : Rect := ⟨.ofPx frame.x0, .ofPx frame.y0, .ofPx frame.x1, .ofPx frame.y1⟩
  let handlers (button : Bool) : LeanGtk.Handlers Gui.Msg :=
    { onTap := tap, onHover := some fun inside => .chrome (.hover { spot with button } inside) }
  Group do
    place b at' <| .emit {
      kind := .custom controlNode, key := some (Storable.encode (key, born)), handlers := handlers false
      props := {
        minimum := ⟨len at'.w, len at'.h⟩, disabled := tap.isNone && tip.isEmpty, label := key
        accessibilityLabel := some name, accessibilityRole := some role, checked
        draw := some fun frame scale _ => look [] (rect frame) scale.factor } }
    if tap.isSome && c.under == some key then
      -- Without motion: lean-gtk would make frames for a change of colour that nobody sees.
      place b at' <| ((View.Grid (grid := some (cell at')) <| .emit {
        kind := .button, handlers := handlers true
        props := {
          accessibilityLabel := some name, accessibilityRole := some role, checked
          buttonStyle := some .plain, background := some .transparent, foreground := some .transparent } }).environment
            .reduceMotion true).id ("under the pointer", key, born)
      place b at' <| .emit {
        kind := .custom "Face"
        props := {
          minimum := ⟨len at'.w, len at'.h⟩
          draw := some fun frame scale _ =>
            let (r, k) := (rect frame, scale.factor)
            look [if round then .roundedRect r (.ofRat (4 * k)) (.solid ground) else filled r ground] r k } }

/-- A round button with an icon on a bar, 32 pixels wide, as in the Tk viewer. -/
def iconButton (s : State) (b at' : Box) (key iconName tip : String) (tap : Option Gui.Msg)
    (isOn : Bool := false) : LeanGtk.View Gui.Msg := Group do
  control s b at' key tip tap s.colours.bar (tip := tip) (checked := if isOn then some true else none) fun face r k =>
    (face.fill s.colours isOn).toList.map fun c =>
      .roundedRect (r.inset (.uniform (.ofRat k))) (.ofRat (15 * k)) (.solid c)
  iconAt s b at' iconName (if tap.isSome then s.colours.ink else s.colours.inkOff)

/-- A button with a frame and a text in it, on a panel, or on what has the colour `ground`. -/
def textButton (s : State) (b at' : Box) (key title : String) (tap : Option Gui.Msg) (born : Nat := birth s)
    (ground : Rgba := s.colours.paper) : LeanGtk.View Gui.Msg := Group do
  control s b at' key title tap ground (born := born) fun face r k =>
    [.roundedRect r (.ofRat (4 * k)) (.solid ((face.fill s.colours false).getD s.colours.paper)),
     .border r (.ofRat (4 * k)) (.ofRat k) (.solid s.colours.edge)]
  label s b at' title (if tap.isSome then s.colours.ink else s.colours.inkOff) .center

/-- The name of a field in its key. -/
def fieldName : Typing → String
  | .page => "page"
  | .goto => "goto"
  | .find => "find"

/-- A text field. `name` is also what it shows while it is empty. With `Part.fields` in its key it loses the
focus when typing ends. -/
def field (s : State) (b at' : Box) (which : Typing) (name value : String) (change : String → Gui.Msg) :
    LeanGtk.View Gui.Msg :=
  let input := ((TextField.singleLine name ⟨value, change⟩).font .caption |>.foreground s.colours.text).id
    (fieldName which, s.chrome.fields)
  place b at' <| (Grid input (some (cell at'))).id (fieldName which)

/-- The key of the area with the bars above the canvas. -/
def topKey : String := "top"

/-- The identity of a field for `LeanGtk.Cmd.focus`: the way to it from the root of the window through
`Gui/View.lean` (the first child of the first child), `Chrome.barsView` and `field`. A check in
`GuiTests/GuiChrome.lean` finds it in the window. -/
def fieldId (c : Chrome.Part) (which : Typing) : NodeId :=
  let path := IdPath.root.child 0 |>.child 0 |>.child 0 (some (Storable.encode topKey)) |>.child 0
    |>.child 0 (some (Storable.encode (fieldName which)))
    |>.child 0 (some (Storable.encode (fieldName which, c.fields)))
  { path, kind := .textField }

end LeanPdf.Shell.Gui.Look
