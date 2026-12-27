import LeanPdf.Shell.Gui.Edit.Tools
import LeanPdf.Shell.Gui.Chrome.Look
import LeanGtk.Widgets.TextEditor

/-!
# Marks: what lies over the pages (task 30.12b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The note editor, the text box, the bubble with its
colour picker, and the pop-overs of the tools. Their places come from `Edit/Layout.lean`, their inner measures
and colours from the Tk viewer (`App/Bubble.lean`, `Viewer.drawBubble`, `drawPopover`, `drawEdPop`).

The editor with the keyboard is always the first node, so that its path does not change (`noteFieldId`,
`boxFieldId`).
-/

namespace LeanPdf.Shell.Gui.Edit

open LeanPdf.Shell.App
open LeanGtk hiding Box
open Chrome (Box)
open Look

/-! ### Pieces -/

/-- The colour of what is chosen. -/
def accent : Rgba := .ofRgb 0x6b 0x45 0xd3
/-- The edge of a colour field. -/
def swatchLine : Rgba := .ofRgb 0xb7 0xb7 0xc1

/-- The shapes of a part of the window in its own logical pixels, `(0, 0)` its corner. -/
structure Pen where
  /-- The corner, device pixels. -/
  x : Rat
  /-- See `x`. -/
  y : Rat
  /-- Device pixels per logical pixel. -/
  k : Rat

/-- A pen for the rectangle `r`. -/
def Pen.of (r : Rect) (k : Rat) : Pen := ⟨r.x0.toRat, r.y0.toRat, k⟩

/-- A rectangle. -/
def Pen.rect (p : Pen) (x0 y0 x1 y1 : Rat) : Rect :=
  ⟨.ofRat (p.x + x0 * p.k), .ofRat (p.y + y0 * p.k), .ofRat (p.x + x1 * p.k), .ofRat (p.y + y1 * p.k)⟩

/-- A box with round corners, filled, with an edge one pixel wide. -/
def Pen.box (p : Pen) (x0 y0 x1 y1 radius : Rat) (fill edge : Rgba) : List DisplayList :=
  let r := p.rect x0 y0 x1 y1
  [.roundedRect r (.ofRat (radius * p.k)) (.solid fill), .border r (.ofRat (radius * p.k)) (.ofRat p.k) (.solid edge)]

/-- A disc: a square with corners as round as they can be. -/
def Pen.disc (p : Pen) (x y d : Rat) (fill : Rgba) (edge : Option (Rgba × Rat) := none) : List DisplayList :=
  let r := p.rect (x - d / 2) (y - d / 2) (x + d / 2) (y + d / 2)
  let round : Len := .ofRat (d * p.k / 2)
  .roundedRect r round (.solid fill) ::
    (edge.map fun (c, w) => DisplayList.border r round (.ofRat (w * p.k)) (.solid c)).toList

/-- A colour field; `chosen`: with a ring. -/
def Pen.swatch (p : Pen) (x y d : Rat) (c : Marks.Rgb) (chosen : Bool) : List DisplayList :=
  let ring := p.rect (x - d / 2 - 3) (y - d / 2 - 3) (x + d / 2 + 3) (y + d / 2 + 3)
  (if chosen then [.border ring (.ofRat ((d / 2 + 3) * p.k)) (.ofRat (2 * p.k)) (.solid accent)] else []) ++
    p.disc x y d (colourOf' c) (some (swatchLine, 1))
where
  /-- An opaque colour. -/
  colourOf' (c : Marks.Rgb) : Rgba := .ofRgb (.ofNat c.1) (.ofNat c.2.1) (.ofNat c.2.2)

/-- A slider at height `y` from `x0` to `x1` with its thumb at `at'`. -/
def Pen.slider (p : Pen) (x0 x1 y at' : Rat) : List DisplayList :=
  [.roundedRect (p.rect x0 (y - 1) x1 (y + 1)) (.ofRat p.k) (.solid (.ofRgb 0xc6 0xc5 0xc7)),
   .roundedRect (p.rect x0 (y - 1) at' (y + 1)) (.ofRat p.k) (.solid (.ofRgb 0xc1 0xb0 0xec))] ++
    p.box (at' - 7) (y - 7) (at' + 7) (y + 7) 3 (.ofRgb 0xc3 0xb5 0xee) (.ofRgb 0xb3 0xa3 0xe6)

/-- A part that takes the pointer, so that what is below does not get it. `point`: a press, or a drag that
began on it, at a place in its own logical pixels. -/
def body (s : State) (b at' : Box) (name : String) (draw : Pen → List DisplayList)
    (point : Option (Int → Int → Gui.Msg) := none) : LeanGtk.View Gui.Msg :=
  place b at' <| .emit {
    kind := .custom name, key := some (Storable.encode (name, s.canvas.clicks))
    props := {
      minimum := ⟨len at'.w, len at'.h⟩
      draw := some fun frame scale _ => .container (draw ⟨frame.x0, frame.y0, scale.factor⟩) }
    handlers := { onAdjust := some fun
      | .point p _ => point.map fun f => f p.x.toRat.floor p.y.toRat.floor
      | _ => none } }

/-- What scrolls with the pages, cut to the canvas without its scrollbars, `c`. -/
def overCanvas (c : Box) (content : ViewM Gui.Msg PUnit) : LeanGtk.View Gui.Msg :=
  place ⟨0, 0, c.w, c.h⟩ c (area c content)

/-! ### The note editor -/

/-- The note editor: read-only with Edit and Delete, or for typing with Save and Cancel. -/
def noteView (s : State) (b : Box) : LeanGtk.View Gui.Msg :=
  let e := s.edit
  let whole : Box := ⟨0, 0, (Chrome.inner s).1, (Chrome.inner s).2⟩
  let t := noteTextBox b
  let id := (e.note.id?).getD 0
  let editing := match e.note with | .edit _ => true | _ => false
  let paper : Rgba := if editing then .ofRgb 0xff 0xff 0xe8 else .ofRgb 0xf7 0xf7 0xee
  let button (x : Int) (key title : String) (ev : Note.Event) : LeanGtk.View Gui.Msg :=
    textButton s whole ⟨x, b.y + b.h - 38, 68, 28⟩ key title (some (.edit (.noteEvent ev)))
  let back : LeanGtk.View Gui.Msg := body s whole b "Note" fun p =>
    p.box 2 2 (b.w + 2) (b.h + 2) 6 (.ofRgb 0xe4 0xe4 0xe9) (.ofRgb 0xe4 0xe4 0xe9) ++
    p.box 0 0 b.w b.h 6 Look.paper edge ++ p.box 8 28 (b.w - 8) (b.h - 44) 2 paper line
  if editing then Group do
    back
    let caret := e.noteCaret
    if let some l := textLayout s e.noteText caret t.w t.h 14 18 then
      place whole t <| ((TextEditor.editable "Note" l (fun t => .edit (.noteText t)) (bidi := some .auto)).foreground
        Look.text).id (noteKey, id)
    label s whole ⟨b.x + 12, b.y + 5, b.w - 24, 20⟩ "Edit note" Look.text
    button (b.x + b.w - 78) "note cancel" "Cancel" (.cancelButton e.noteText)
    button (b.x + b.w - 154) "note save" "Save" (.saveButton e.noteText)
  else Group do
    back
    if let some (l, _) := shownNote s b then
      place whole t (TextEditor "Note" l (style := { showCaret := false }) |>.foreground Look.text)
    -- Over the text: a double click edits it, the wheel scrolls it.
    place whole t <| .emit {
      kind := .custom "Note text", key := some (Storable.encode ("note text", s.canvas.clicks))
      -- Without `draw` lean-gtk gives a node no size (`Tree/ToLayout.lean`, `.custom _, []`).
      props := { minimum := ⟨len t.w, len t.h⟩, draw := some fun _ _ _ => .container [] }
      handlers := { onTap := some (.edit .noteTap), onAdjust := some fun
        | .wheel d => some (.edit (.noteScroll (d.y.units / 64)))
        | _ => none } }
    label s whole ⟨b.x + 12, b.y + 5, b.w - 24, 20⟩ "Note" Look.text
    button (b.x + b.w - 78) "note edit" "Edit" .editButton
    button (b.x + 10) "note delete" "Delete" .deleteButton

/-! ### The text box -/

/-- The open text box, on the page. -/
def boxView (s : State) (t : TextBox) : LeanGtk.View Gui.Msg :=
  let c := canvasBox s
  match textBoxAt s t with
  | none => Group (pure ())
  | some (x, y, size, w, h) =>
    match textLayout s t.text none w h size (size * Core.Write.Annots.lineFactor) with
    | none => Group (pure ())
    | some l => overCanvas c do
      body s c ⟨x - 3, y - 2, w + 6, h + 4⟩ "Text box" fun p =>
        p.box 0 0 (w + 6) (h + 4) 0 Look.paper (.ofRgb 0x00 0x60 0xdf)
      place c ⟨x, y, w, h⟩ <| ((TextEditor.editable "Text" l (fun t => .edit (.boxText t)) (bidi := some .auto)).foreground
        (.ofRgb (.ofNat t.rgb.1) (.ofNat t.rgb.2.1) (.ofNat t.rgb.2.2))).id boxKey

/-! ### The bubble -/

/-- The colour of the bubble's icons. -/
def bubbleInk : Rgba := .ofRgb 0x6a 0x5b 0x92

/-- The bubble. While the picker is open the colour button has no tooltip: it would cover the first colour. -/
def bubbleView (s : State) (kind : Bubble.Kind) (r : Bubble.Rect) : LeanGtk.View Gui.Msg :=
  let c := canvasBox s
  let b := windowBox s r
  let (w, h) := (kind.width, Bubble.height)
  let colour := (selectedMark s.edit).map (·.color) |>.getD s.edit.colour
  overCanvas c do
    body s c ⟨b.x, b.y, b.w, b.h + 2⟩ "Bubble" fun p =>
      p.box 0 2 w (h + 2) (h / 2) (.ofRgb 0xe4 0xe4 0xe9) (.ofRgb 0xe4 0xe4 0xe9) ++
      p.box 0 0 w h (h / 2) paper (.ofRgb 0xd0 0xcf 0xd5) ++
      kind.dividers.map fun x => filled (p.rect (x - 1 / 2) 1 (x + 1 / 2) (h - 1)) (.ofRgb 0xe0 0xe0 0xe6)
    for (btn, x0, x1) in kind.layout do
      let at' : Box := ⟨b.x + x0.floor, b.y + Bubble.pad.floor, (x1 - x0).floor, Bubble.btnH.floor⟩
      let tap : Gui.Msg := match btn.cmd? with
        | some cmd => .command cmd none
        | none => .edit .picker
      control s c at' s!"bubble {btn.name}" btn.tip (some tap) (tip := if btn == .color && (pickerAt s (some (kind, r))).isSome then "" else btn.tip) fun face r k =>
        let p := Pen.of r k
        ((face.fill false).toList.map fun c => .roundedRect r (.ofRat (Bubble.btnH / 2 * k)) (.solid c)) ++
        if btn == .color then
          p.swatch 12 14 Bubble.swatch colour.rgb false ++
            [.stroke (((Path.empty.moveTo ⟨p.x + 53 / 2 * k, p.y + 12 * k⟩).lineTo ⟨p.x + 30 * k, p.y + 16 * k⟩).lineTo
              ⟨p.x + 67 / 2 * k, p.y + 12 * k⟩) { width := 3 / 2 * k, cap := .round, join := .round } (.solid bubbleInk)]
        else []
      if btn != .color then
        iconAt s c at' (match btn with | .highlight => "highlight" | .comment => "comment" | _ => "trash") bubbleInk

/-- The colour picker of the bubble. -/
def pickerView (s : State) (r : Bubble.Rect) : LeanGtk.View Gui.Msg :=
  let c := canvasBox s
  let b := windowBox s r
  let colour := (selectedMark s.edit).map (·.color) |>.getD s.edit.colour
  overCanvas c do
    body s c b "Picker" fun p => p.box 0 0 b.w b.h 6 paper (.ofRgb 0xd0 0xcf 0xd5)
    for (col, x, y) in Bubble.pickerSwatches r do
      let step := (Bubble.swatch + Bubble.pickerGap).floor
      let at' : Box := ⟨b.x, b.y + (y - r.y0).floor - step / 2, b.w, step⟩
      control s c at' s!"picker {col.name}" col.name (some (.edit (.highlight (some col)))) (tip := col.name)
        (checked := some (col == colour)) fun _ q k =>
          (Pen.of q k).swatch (x - r.x0) (step / 2) Bubble.swatch col.rgb (col == colour)

/-! ### The pop-overs of the tools -/

/-- The pop-over of the Highlight tool. -/
def highlightView (s : State) (b : Box) : LeanGtk.View Gui.Msg :=
  let whole : Box := ⟨0, 0, (Chrome.inner s).1, (Chrome.inner s).2⟩
  let u := s.edit.ui
  let dragging := s.edit.drag.isSome
  let (w, h) := (Bubble.Popover.width, Bubble.Popover.height)
  let pad := Bubble.Popover.padX
  let text (y : Rat) (t : String) : LeanGtk.View Gui.Msg :=
    label s whole ⟨b.x + pad.floor, b.y + y.floor - 10, b.w - 20, 20⟩ t Look.text
  Group do
    body s whole b "Highlight pop-over" (point := some fun x y => .edit (.highlightPop x y dragging)) fun p =>
      let y := Bubble.Popover.sliderY
      let t := Bubble.Popover.toggleRect
      let on := u.showAll
      let off : Rgba := .ofRgb 0x8f 0x8f 0x9d
      let knob := if on then t.x1 - 17 / 2 else t.x0 + 17 / 2
      p.box 0 0 w h 8 paper line ++
        (Marks.Color.all.zipIdx.flatMap fun (c, i) => p.swatch (Bubble.Popover.swatchX i) Bubble.Popover.swatchY
          Bubble.Popover.swatchD c.rgb (c == s.edit.colour)) ++
        p.disc (pad + 4) y 8 swatchLine ++ p.disc (w - pad - 12) y 24 swatchLine ++
        p.slider Bubble.Popover.sliderX0 Bubble.Popover.sliderX1 y (Bubble.Popover.thumbX u.thickness) ++
        [filled (p.rect pad Bubble.Popover.dividerY (w - pad) (Bubble.Popover.dividerY + 1)) line] ++
        p.box t.x0 t.y0 t.x1 t.y1 8 (if on then accent else paper) (if on then accent else off) ++
        p.disc knob ((t.y0 + t.y1) / 2) 11 (if on then paper else off)
    text Bubble.Popover.titleY "Highlight color"
    text Bubble.Popover.thickY "Thickness"
    text Bubble.Popover.toggleY "Show all"

/-- The pop-over of Add text and Draw. -/
def editorView (s : State) (b : Box) : LeanGtk.View Gui.Msg :=
  let whole : Box := ⟨0, 0, (Chrome.inner s).1, (Chrome.inner s).2⟩
  let u := s.edit.ui
  let dragging := s.edit.drag.isSome
  let labels := Bubble.EdPop.labels u.editor
  let current := if u.editor == .draw then u.inkColor else u.ftColor
  Group do
    body s whole b "Tool pop-over" (point := some fun x y => .edit (.editorPop x y dragging)) fun p =>
      p.box 0 0 b.w b.h 8 paper line ++
        (Bubble.EdPop.palette.zipIdx.flatMap fun (c, i) => p.swatch (Bubble.EdPop.swatchX i) (Bubble.EdPop.ctrlY 0)
          Bubble.EdPop.swatchD c (c == current)) ++
        ((List.range labels.length).drop 1).flatMap fun row =>
          let (slider, v) := sliderOf u row
          p.slider Bubble.EdPop.sliderX0 Bubble.EdPop.sliderX1 (Bubble.EdPop.ctrlY row) (slider.thumbX v)
    for (t, row) in labels.zipIdx do
      let at' : Box := ⟨b.x + 10, b.y + (Bubble.EdPop.labelY row).floor - 10, b.w - 20, 20⟩
      label s whole at' t Look.text
      if row != 0 then
        let v := (sliderOf u row).2
        label s whole at' (if u.editor == .draw && row == 2 then s!"{v}%" else toString v) Look.text .trailing

/-- **What the marks put over the window.** -/
def panels (s : State) : Option (LeanGtk.View Gui.Msg) :=
  let e := s.edit
  let writing : Option (LeanGtk.View Gui.Msg) := match e.box with
    | some t => some (boxView s t)
    | none => if e.note.isOpen then (noteBox s).map (noteView s) else none
  let bubble := bubbleAt s
  let parts := writing.toList ++ (bubble.map fun (k, r) => bubbleView s k r).toList ++
    ((pickerAt s bubble).map (pickerView s)).toList ++ ((highlightPopBox s).map (highlightView s)).toList ++
    ((editorPopBox s).map (editorView s)).toList
  if parts.isEmpty then none else some (Group do for v in parts do v)

end LeanPdf.Shell.Gui.Edit
