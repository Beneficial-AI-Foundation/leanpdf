import LeanPdf.Shell.Gui.Side.Panels
import LeanPdf.Shell.Gui.OpenSettings

/-!
# The side bar: what it does and how it looks (tasks 30.10b, 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; the hooks of `Gui/Model.lean`. Pure. Only row
30.13 edits this file and the modules of `Gui/Side/`:

| Module | What |
|---|---|
| `Side/State.lean` | the part of the state, the messages |
| `Side/Layout.lean` | where the side bar and its rows are, scrolling |
| `Side/Thumbs.lean` | which thumbnails are asked for and kept |
| `Side/Panels.lean` | the views |

A change of `Part.layers` sends `Notice.layers`. `inset` says what the side bar takes: the canvas gets the
rest and fits its pages to it (`Gui/View.lean`).
-/

namespace LeanPdf.Shell.Gui.Side

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- What the document says about the side bar, in full screen or not. -/
def pageMode (s : State) (fullScreen : Bool) : Option Doc.OpenSettings.PageMode :=
  s.files.doc.bind fun d => (OpenSettings.plan s.opts d).modeNow fullScreen

/-- Shows a panel, or hides the side bar. -/
def Part.display (p : Part) (s : State) (panel : Option Sidebar.Panel) : Part :=
  match panel with
  | none => { p with shown := false, selected := none }
  | some panel =>
    let q := { p with shown := true, panel, selected := none }
    if panel == .thumbnails then (q.layThumbs s).seeThumb s s.canvas.page else q

/-- The longest time that the pages wait for the outline (`Opening.asks`), 50 ms. In the documents of the corpus the worker
takes 1 to 6 ms for it. After that they are asked for, and are more urgent than the outline. -/
def holdNs : Nat := 50000000

/-- **An outline would open the side bar** beside a document that opens as `mode` says. -/
def opensWithOutline (mode : Option Doc.OpenSettings.PageMode) (has : Sidebar.Content) : Bool :=
  Sidebar.onLoad mode { has with hasOutline := true } != Sidebar.onLoad mode { has with hasOutline := false }

/-- The side bar opens with the document: the canvas gets its new size first (`Opening.lays`). -/
def lay (s : State) (p : Part) : Step Part :=
  { part := { p with opening := .lays s.canvas.view }, cmds := [.after 0 (.side .unveiled)] }

/-- The document has just been opened. If only its outline can say whether the side bar opens, that is asked for before
anything else, and the pages wait. -/
def openWith (s : State) (p : Part) (mode : Option Doc.OpenSettings.PageMode) (has : Sidebar.Content) : Step Part :=
  if !s.opts.bars || s.pages.isEmpty then .same p
  else if !opensWithOutline mode has then if p.shown && !s.side.shown then lay s p else .same p
  else { part := { p with opening := .asks }, cmds := [.after holdNs (.side (.outlineLate s.gen))]
         send := [.work (.ask (.outline s.gen) 1)] }

/-- What a click on an entry of the outline does. -/
def follow (s : State) (p : Part) (e : Links.Entry) : Step Part :=
  match e.action with
  | .goto j => { part := p, send := [.canvas (.go (.jump j))] }
  | .uri u => { part := p, send := [.overlay (.openLink u)] }
  | a => .say p (Links.describe (Chrome.labelsOf s) s.pages.size a)

/-- Shows or hides a layer. -/
def toggleLayer (s : State) (row : Nat) : Step Part :=
  let p := s.side
  match p.config with
  | none => .same p
  | some cfg =>
    let now := p.layers.getD cfg.initial
    let next := Sidebar.layerToggle cfg now p.layerRows row
    if next == now then
      match p.layerRows[row]? with
      | some r => if Sidebar.layerLocked cfg r then .say p s!"layer {r.label} is locked" else .same p
      | none => .same p
    else { part := { p with layers := some next }, send := [.notice .layers] }

/-- How long after a click on an attachment a second one saves it. -/
def doubleClick : Nat := 400000000

/-- A message of the area. -/
def update (m : Msg) (s : State) : Step Part :=
  let p := s.side
  let has := content s
  match m with
  | .toggle =>
    if !Sidebar.toggleVisible (!s.pages.isEmpty) then .same p
    else settle s (.same { p.display s (Sidebar.afterToggle p.shown p.panel has) with touched := true })
  | .restore mode => settle s (.same (p.display s (Sidebar.onLoad (some mode) has)))
  | .turned =>
    if s.pages.isEmpty then .same p
    else
      let p := if visible s && p.panel == .thumbnails then (p.layThumbs s).seeThumb s s.canvas.page else p
      let ask : List Gui.Msg := if p.outline.isNone && !s.asked.any (·.1 == .outline s.gen) then
        [.work (.ask (.outline s.gen) 1)] else []
      settle s { part := p, send := ask }
  | .panel panel =>
    if panel.available has then settle s (.same (p.display s (some panel))) else .same p
  | .drag dx done =>
    let start := p.grabbed.getD (box s).w
    settle s (.same { p with width := fitWidth s (start + dx), grabbed := if done then none else some start })
  | .scroll dy => settle s (.same (p.scrollTo s (p.top s + dy)))
  | .outline row => match (p.outline.getD #[])[row]? with
    | some e => follow s { p with outlineAt := some row } e
    | none => .same p
  | .outlineRow row =>
    let outlineOpen := Sidebar.toggle p.outlineRows p.outlineOpen row
    .same { p with outlineOpen, outlineSeen := (Sidebar.visibleRows p.outlineRows outlineOpen).toArray }
  | .layer row => toggleLayer s row
  | .layerRow row =>
    let layerOpen := Sidebar.toggle p.layerTree p.layerOpen row
    .same { p with layerOpen, layerSeen := (Sidebar.visibleRows p.layerTree layerOpen).toArray }
  | .thumb page =>
    settle s { part := { p with selected := some page }
               send := if page == s.canvas.page then [] else [.canvas (.go (.page page))] }
  | .thumbKey k => match p.selected with
    | none => .same p
    | some cur => match k with
      | .enter => { part := p, send := if cur == s.canvas.page then [] else [.canvas (.go (.page cur))] }
      | k =>
        let next := Sidebar.thumbStep s.pages.size cur (k == .down)
        settle s (.same ({ p with selected := some next }.seeThumb s next))
  | .thumbBlur => .same { p with selected := none }
  | .attachmentSave row => { part := { p with fileAt := some row }, send := [.files (.saveAttachment row)] }
  | .attachmentSize row => match p.files[row]? with
    | some a =>
      if (Doc.Attachments.listedSize a).isSome || a.stream.isNone || ((p.probes[row]?).join).isSome then .same p
      else { part := p, send := [.work (.ask (.attachmentSize s.gen row) 1)] }
    | none => .same p
  | .attachment row => match p.files[row]? with
    | none => .same p
    | some a =>
      if p.fileClick.2 == some row then
        { part := { p with fileClick := (p.fileClick.1, none) }, send := [.side (.attachmentSave row)] }
      else
        let click := p.fileClick.1 + 1
        { part := { p with fileAt := some row, fileClick := (click, some row) }
          cmds := [.after doubleClick (.side (.single click))]
          send := [.chrome (.status (Attach.selectedText a (p.probes[row]?).join)), .side (.attachmentSize row)] }
  | .attachmentIcon row => match p.files[row]? with
    | none => .same p
    | some a =>
      let q := { p.display s (some .attachments) with fileAt := some row, touched := true }
      let q := q.see { s with side := q } (rowHeight * row) (rowHeight * (row + 1))
      settle s { part := q
                 send := [.chrome (.status (Attach.selectedText a (p.probes[row]?).join)), .side (.attachmentSize row)] }
  | .outlineLate gen =>
    if p.opening == .asks && gen == s.gen then { part := { p with opening := .done }, send := [.canvas .settle] } else .same p
  | .unveiled => { part := { p with opening := .done }, send := [.canvas .settle] }
  | .single click => .same (if p.fileClick.1 == click then { p with fileClick := (click, none) } else p)

/-- Fills the panels that come with the facts of the document. After a save the layers stay as they
were. -/
def load (s : State) (old : Part) : Part :=
  match s.files.doc with
  | none => { width := old.width }
  | some d =>
    let config := d.facts.layers.map (·.toConfig)
    let layerRows := (config.map Sidebar.layerRows).getD []
    let entries := Sidebar.layerEntries layerRows
    let layerTree := Sidebar.rows entries
    let layerOpen := Sidebar.initialOpen entries
    let files := (d.facts.attachments.entries.map Viewer.cleanAttachment).toArray
    { old with
      config, layerRows, layerTree, layerOpen, layerSeen := (Sidebar.visibleRows layerTree layerOpen).toArray
      files, probes := files.map fun _ => none }

/-- With the entries of the outline. -/
def Part.withOutline (p : Part) (es : Array Links.Entry) : Part :=
  let outlineRows := Sidebar.rows es.toList
  let outlineOpen := Sidebar.initialOpen es.toList
  { p with outline := some es, outlineRows, outlineOpen
           outlineSeen := (Sidebar.visibleRows outlineRows outlineOpen).toArray }

/-- **The outline is there.** It opens the side bar, unless that is open or the user has closed it. -/
def outlined (s : State) (a : Answer) : Step Part :=
  let opens := s.side.opening == .asks
  let p := { s.side with opening := .done }
  match Viewer.outlineOfReply a with
  | none => .same p
  | some (.error note) => .say { p with outline := some #[] } note
  | some (.ok es) =>
    let q := p.withOutline es
    if q.shown || q.touched || s.chrome.fullScreen then .same q
    else
      let q := q.display s (Sidebar.onLoad (pageMode s s.chrome.fullScreen) (content { s with side := q }))
      if opens && q.shown then lay s q else .same q

/-- The document has just been opened, and its outline came with it. -/
def openOutlined (s : State) (p : Part) (a : Answer) : Step Part :=
  match Viewer.outlineOfReply a with
  | none => .same p
  | some (.error note) => .say { p with outline := some #[] } note
  | some (.ok es) =>
    let q := p.withOutline es
    let q := q.display s (Sidebar.onLoad (pageMode s true) (content { s with side := q }))
    if s.opts.bars && q.shown && !s.side.shown then lay s q else .same q

/-- News: what belongs to the document goes with it, and another one says which panel it opens with. -/
def notice (n : Notice) (s : State) : Step Part :=
  let p := s.side
  match n with
  | .opened keepView =>
    let known := (s.files.doc.bind fun d => d.facts.layers.map (·.toConfig.initial.known)).getD []
    let old : Part := if keepView then
        { shown := p.shown, panel := p.panel, width := p.width, touched := true, tops := p.tops
          layers := p.layers.filter (·.known == known) }
      else { panel := p.panel, width := p.width }
    let q := load s old
    if keepView then .same q
    -- The chrome hears the news after this area; a document that asks for full screen gets it.
    else
      let has := content { s with side := q }
      let q := q.display s (Sidebar.onLoad (pageMode s true) has)
      match p.early with
      | some (gen, a) => if gen == s.gen then openOutlined s q a else openWith s q (pageMode s true) has
      | none => openWith s q (pageMode s true) has
  -- An outline that was asked for before its document was open has the generation that begins now.
  | .closed => { part := { width := p.width }, send := [.work (.drop (.outline s.gen))] }
  | .layers | .preview | .scaled => settle s (.same { p with thumbs := [], thumbFailed := [] })
  | .delivered => settle s (.same p)
  | .marks | .escaped => .same p

/-- An answer: a thumbnail, the outline, the size of an attachment. -/
def answer (w : Want) (a : Answer) (s : State) : Step Part :=
  let p := s.side
  match w with
  | .outline gen =>
    -- The pages are asked for with `Notice.delivered`, which follows.
    if gen == s.gen then outlined s a else .same { p with early := some (gen, a) }
  | .thumbnail k =>
    if k != thumbKey s k.page then .same p
    else
      match a.get fun | .image w h rgba _ => some (w, h, rgba) | _ => none with
      | .ok (w, h, rgba) =>
        if size : rgba.size = 4 * w * h then .same { p with thumbs := (k.page, ⟨w, h, rgba, size⟩) :: p.thumbs }
        else .same { p with thumbFailed := k.page :: p.thumbFailed }
      | .error (some _) => .same { p with thumbFailed := k.page :: p.thumbFailed }
      | .error none => .same p
  | .attachmentSize _ row =>
    let probe : Option Attach.Probe := match a.get fun | .attachment b => some b.size | _ => none with
      | .ok n => some (if n ≤ Attach.probeLimit then .decoded n else .large)
      | .error (some why) => some (.failed why)
      | .error none => none
    .same { p with probes := p.probes.setIfInBounds row probe }
  | _ => .same p

/-- The keys of the thumbnails, while one is selected. -/
def key (k : LeanGtk.KeyEvent) (_ : Option LeanGtk.UserActivation) (s : State) : Option (Step Part) :=
  let p := s.side
  if !visible s || p.panel != .thumbnails || p.selected.isNone || k.modifiers.control || k.modifiers.alt ||
      k.modifiers.meta then none
  else match k.logical with
    | .up => some (update (.thumbKey .up) s)
    | .down => some (update (.thumbKey .down) s)
    | .enter | .space => some (update (.thumbKey .enter) s)
    | .escape => some (update .thumbBlur s)
    | _ => none

/-- What the area listens to. -/
def subscriptions (_ : State) : List (LeanGtk.Sub Gui.Msg) := []

/-- The width that the area takes from the window on the left, device pixels. -/
def inset (s : State) : Nat :=
  if visible s then (s.opts.scale.edge (.ofPx (box s).w)).toNat else 0

/-- The panel. -/
def panel (s : State) : Option (LeanGtk.View Gui.Msg) :=
  if visible s && s.side.opening == .done then some (sideView s) else none

end LeanPdf.Shell.Gui.Side
