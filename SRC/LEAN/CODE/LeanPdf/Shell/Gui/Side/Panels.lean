import LeanPdf.Shell.Gui.Side.Thumbs
import LeanPdf.Shell.Gui.Chrome.Words

/-!
# The side bar as lean-gtk draws it (task 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. Only the rows in view are in the window,
so a long outline costs no more than a short one. Colours and forms are those of the Tk viewer.
-/

namespace LeanPdf.Shell.Gui.Side

open LeanPdf LeanPdf.Shell.App
open LeanGtk (Group DisplayList Rgba)
open Chrome (Box Still)
open Look

/-- The background of a row. -/
private def rowFace (c : Colours) (chosen : Bool) (face : Face) (r : LeanGtk.Rect) : List DisplayList :=
  if chosen then [filled r c.rowOn]
  else if face == .hover || face == .press then [filled r c.rowHover] else []

/-- A row with a text: all of it can be clicked; the tooltip has the whole text if it is cut. -/
private def textRow (s : State) (b r at' : Box) (key text : String) (tap : Gui.Msg) (chosen : Bool)
    (colour : Rgba := s.colours.ink) (tip : String := "") : LeanGtk.View Gui.Msg := Group do
  let tip := if !tip.isEmpty then tip else if fit at'.w text == text then "" else text
  control s b r key text (some tap) s.colours.bar (tip := tip) (role := .listItem) fun face d _ => rowFace s.colours chosen face d
  label s b at' text colour

/-- The triangle of a row that has rows inside. `chosen`: the row is. -/
private def triangle (s : State) (b r : Box) (indent : Int) (key : String) (isOpen : Bool)
    (tap : Gui.Msg) (chosen : Bool := false) : LeanGtk.View Gui.Msg := Group do
  let at' : Box := ⟨r.x + indent - 4, r.y, 20, r.h⟩
  control s b at' key (if isOpen then "Close" else "Open") (some tap) (if chosen then s.colours.rowOn else s.colours.bar) fun _ _ _ => []
  iconAt s b at' (if isOpen then "open" else "closed") s.colours.dim

/-- The outline. -/
def outlineView (s : State) (b : Box) : LeanGtk.View Gui.Msg := Group do
  let p := s.side
  let (first, count) := p.rowsIn s
  for i in List.range' first count do
    if let some row := p.outlineSeen[i]? then
      if let some e := (p.outline.getD #[])[row]? then
        let r := rowBox s i
        let indent : Int := Sidebar.indentPx e.depth
        let at' : Box := ⟨r.x + indent + 18, r.y, r.w - indent - 26, r.h⟩
        textRow s b r at' s!"outline {row}" e.title (.side (.outline row)) (p.outlineAt == some row)
          (if e.action == .none then s.colours.dim else s.colours.ink)
        if p.outlineSeen[i + 1]?.any fun next => next == row + 1 && (p.outline.getD #[])[next]?.any
            (e.depth < ·.depth) then
          triangle s b r indent s!"outline open {row}" true (.side (.outlineRow row)) (p.outlineAt == some row)
        else if (p.outline.getD #[])[row + 1]?.any (e.depth < ·.depth) then
          triangle s b r indent s!"outline open {row}" false (.side (.outlineRow row)) (p.outlineAt == some row)

/-- The layers: a box to check for each. -/
def layersView (s : State) (b : Box) : LeanGtk.View Gui.Msg := Group do
  let p := s.side
  if let some cfg := p.config then
    let now := p.layers.getD cfg.initial
    let (first, count) := p.rowsIn s
    for i in List.range' first count do
      if let some row := p.layerSeen[i]? then
        if let some e := p.layerRows[row]? then
          let r := rowBox s i
          let indent : Int := Sidebar.indentPx e.depth
          let checked := Sidebar.layerChecked now e
          let locked := Sidebar.layerLocked cfg e
          let x := r.x + indent + (if checked.isSome then 40 else 18)
          textRow s b r ⟨x, r.y, r.x + r.w - 8 - x, r.h⟩ s!"layer {row}" e.label
            (.side (if checked.isSome then .layer row else .layerRow row)) false
            (if locked then s.colours.locked else if checked.isNone then s.colours.dim else s.colours.ink)
          if let some on := checked then
            let q : Box := ⟨r.x + indent + 19, r.y + 5, 14, 14⟩
            picture b q fun px k => [.roundedRect (px q) (.ofRat (2 * k)) (.solid s.colours.paper),
              .border (px q) (.ofRat (2 * k)) (.ofRat k) (.solid (if locked then s.colours.inkOff else s.colours.edge))]
            if on then iconAt s b q "check" (if locked then s.colours.locked else s.colours.ink)
          if ((p.layerTree[row]?).map (·.hasKids)).getD false then
            triangle s b r indent s!"layer open {row}" (p.layerOpen.getD row false) (.side (.layerRow row))

/-- The attachments: name, size, and a button that saves. -/
def filesView (s : State) (b : Box) : LeanGtk.View Gui.Msg := Group do
  let p := s.side
  let (first, count) := p.rowsIn s
  for i in List.range' first count do
    if let some a := p.files[i]? then
      let r := rowBox s i
      let probe := (p.probes[i]?).join
      let size := Attach.sizeColumn a probe
      let w := Look.width size + 4
      textRow s b r ⟨r.x + 34, r.y, r.w - 34 - w - 44, r.h⟩ s!"attachment {i}" a.name
        (.side (.attachment i)) (p.fileAt == some i) (tip := Attach.tooltip a probe)
      iconAt s b ⟨r.x + 4, r.y, 28, r.h⟩ "file" s.colours.dim
      label s b ⟨r.x + r.w - 38 - w, r.y, w, r.h⟩ size s.colours.dim .trailing
      let save : Box := ⟨r.x + r.w - 34, r.y, 28, r.h⟩
      control s b save s!"attachment save {i}" "Save attachment as..." (some (.side (.attachmentSave i)))
        (if p.fileAt == some i then s.colours.rowOn else s.colours.bar) (tip := "Save attachment as...") fun face d k =>
          (face.fill s.colours false).toList.map fun c => .roundedRect d (.ofRat (4 * k)) (.solid c)
      iconAt s b save "save" s.colours.ink

/-- The thumbnails, with the labels of their pages. -/
def thumbsView (s : State) (b : Box) : LeanGtk.View Gui.Msg := Group do
  let p := s.side
  let top := (p.top s).toNat
  let list := listBox s
  for page in Sidebar.thumbsIn p.slots top (top + list.h.toNat) do
    if let some t := p.slots[page]? then
      let q := slotBox s t
      let around : Box := ⟨q.x - 6, q.y - 6, q.w + 12, q.h + 12 + Sidebar.thumbLabelH⟩
      let image := p.thumbs.lookup page
      let current := s.canvas.page == page
      let marked := p.selected == some page
      control s b around s!"thumb {page}" (Links.pageText (Chrome.labelsOf s) page s.pages.size)
          (some (.side (.thumb page))) s.colours.bar (role := .listItem) fun face d k =>
        let px (n : Int) : LeanGtk.Len := .ofRat (n * k)
        let sheet : LeanGtk.Rect := ⟨d.x0 + px 6, d.y0 + px 6, d.x0 + px (6 + q.w), d.y0 + px (6 + q.h)⟩
        let one := px 1
        (if current then [.roundedRect d (px 5) (.solid s.colours.press)]
          else if face == .rest then [] else [.roundedRect d (px 5) (.solid s.colours.rowHover)]) ++
        (if marked then [.border d (px 5) (px 2) (.solid s.colours.focus)] else []) ++
        [filled ⟨sheet.x0 - one, sheet.y0 - one, sheet.x1 + one, sheet.y1 + one⟩ s.colours.pageEdge,
         match image with
          | none => filled sheet Look.sheet
          | some i => .clip (.rect ⟨sheet.x0.toRat.floor, sheet.y0.toRat.floor, sheet.x1.toRat.floor,
              sheet.y1.toRat.floor⟩)
              (.transform ⟨1, 0, 0, 1, sheet.x0.toRat.floor, sheet.y0.toRat.floor⟩ (.image i .nearest))]
      label s b ⟨list.x + 4, q.y + q.h + 4, list.w - 8, 18⟩
        (Toolbar.entryText (Chrome.labelsOf s) page) s.colours.dim .center

/-- **The side bar**: switcher, heading, the panel that is shown, and the divider. -/
def sideView (s : State) : LeanGtk.View Gui.Msg :=
  let p := s.side
  let b := box s
  let list := listBox s
  let extent := p.extent p.panel
  let top := p.top s
  let sash : Box := ⟨b.x + b.w - divider, b.y, divider, b.h⟩
  area b do
    picture b b fun px _ =>
      [filled (px b) s.colours.bar, filled (px ⟨b.x, b.y + 39, b.w - divider, 1⟩) s.colours.line,
       filled (px ⟨sash.x + divider - 1, b.y, 1, b.h⟩) s.colours.line]
    for (info, r) in switches s do
      iconButton s b r s!"panel {info.key}" info.icon info.tip (some (.side (.panel info.panel)))
        (p.panel == info.panel)
    label s b ⟨b.x + 12, b.y + 42, list.w - 24, 22⟩ p.panel.info.title s.colours.dim
    let rows : LeanGtk.View Gui.Msg := area list do
      picture list list fun px _ => [filled (px list) s.colours.bar]
      match p.panel with
      | .thumbnails => thumbsView s list
      | .outline => outlineView s list
      | .attachments => filesView s list
      | .layers => layersView s list
      if list.h < extent then
        let h := max 24 (list.h * list.h / extent)
        let y := (list.h - h) * top / (extent - list.h)
        let thumb : Box := ⟨list.x + list.w - 5, list.y + y, 4, h⟩
        picture list thumb fun px k => [.roundedRect (px thumb) (.ofRat (2 * k)) (.solid s.colours.sideThumb)]
    place b list <| (rows.id (p.panel.info.key, s.canvas.clicks)).mapNodes fun n =>
      { n with handlers := { n.handlers with onAdjust := some fun
        | .wheel d => some (.side (.scroll (d.y.units / 64)))
        | _ => none } }
    place b sash <| .emit {
      kind := .custom "Divider"
      props := {
        minimum := ⟨len sash.w, len sash.h⟩, accessibilityLabel := some "Width of the side bar"
        pointer := some fun _ => some .horizontal
        -- Without a function to draw, a custom node has no size and is never hit.
        draw := some fun _ _ _ => .container [] }
      handlers := { drag := some {
        changed := fun d => .side (.drag d.x.toRat.floor false)
        ended := some fun d => .side (.drag d.x.toRat.floor true), minimumDistance := .ofPx 1 } } }

end LeanPdf.Shell.Gui.Side
