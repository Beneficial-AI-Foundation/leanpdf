import LeanPdf.Shell.Gui.Chrome.State
import LeanPdf.Shell.App.Words

/-!
# How a document asks to be opened (task 30.38)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. `plan` turns what the document worker read from
the file (`Core.Doc.OpenSettings`, in `docFacts`) into what the window does, by the rules of the Tk viewer
(`Viewer.applyOpenSettings`; the table is in `SRC/DOC/viewer.md`, "Document open settings"). Each area takes its
fields when a document opens: the canvas the arrangement, zoom and place, the chrome what is hidden, full screen,
title and notes, the side bar its panel.

* **Every open begins anew**: nothing of the document before is left. After a save the same document comes back
  with `Notice.opened true`, and nobody asks for the plan: the view stays the user's.
* **The user's choice** of a view for the start (`Options.mode`) holds for a document that names no layout.
  The size of the window is always the user's: a program of lean-gtk cannot change it (need N6), so `/FitWindow`
  and `/CenterWindow` are only noted.
* **An `/OpenAction` is a place in this document or nothing** (`plan_jump_page`, `plan_no_dest`): the core makes a
  destination only of a destination or a GoTo action; a script or a web address is an `Issue`, which is a text.
-/

namespace LeanPdf.Shell.Gui.OpenSettings

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- What the window does for a document that opens. -/
structure Plan where
  /-- The arrangement of the pages. -/
  view : View.ScrollMode × View.SpreadMode
  /-- Spreads run from right to left. -/
  rtl : Bool
  /-- The zoom. -/
  zoom : Toolbar.ZoomChoice
  /-- The place to show; `none`: the beginning. -/
  jump : Option Links.Jump
  /-- What the document says about the side bar and full screen. -/
  mode : Option Doc.OpenSettings.PageMode
  /-- The same for when it has left full screen. -/
  after : Doc.OpenSettings.PageMode
  /-- What it hides. -/
  hidden : Chrome.Hidden
  /-- Its title, if it wants it in the title bar and has one. -/
  title : Option String
  /-- What was not honoured. -/
  notes : List String

/-- The document asks for full screen. -/
def Plan.fullScreen (p : Plan) : Bool := p.mode == some .fullScreen

/-- The page mode that holds now, in full screen or not: an outline can come after the user has left it. -/
def Plan.modeNow (p : Plan) (fullScreen : Bool) : Option Doc.OpenSettings.PageMode :=
  if p.fullScreen && !fullScreen then some p.after else p.mode

/-- The notes as they stand in the status line. -/
def Plan.note (p : Plan) : String := String.join (p.notes.map ("; " ++ ·))

/-- What is said of the settings for the window's size and place. In full screen they mean nothing, and the Tk
viewer does not look at them either. -/
def windowNotes (p : Doc.OpenSettings.Prefs) (fullScreen : Bool) : List String :=
  if fullScreen then []
  else (if p.fitWindow then ["/FitWindow ignored (the window keeps its size)"] else []) ++
    (if p.centerWindow then ["/CenterWindow ignored (the window keeps its place)"] else [])

/-- **What the document asks for**, in a window with these options. -/
def plan (o : Options) (d : Opened) : Plan :=
  let s := d.facts.openSettings.toSettings d.pages.size
  let p := s.prefs
  let place := s.dest.bind fun e => (Links.jumpOf e).map (e, ·)
  { view := (s.layout.map View.modesOf).getD o.mode
    rtl := p.direction == .r2l
    zoom := (place.map fun e => Toolbar.zoomChoiceOf (Doc.OpenSettings.zoomOf e.1.fit) .auto).getD .auto
    jump := place.map (·.2)
    mode := s.mode, after := p.nonFullScreen
    hidden := { toolbar := p.hideToolbar, menubar := p.hideMenubar, scrollbars := p.hideWindowUI }
    title := if p.displayDocTitle then (s.title.map Links.textString).filter (·.any (· != ' ')) else none
    notes := s.issues.map (·.message) ++ windowNotes p (s.mode == some .fullScreen) }

/-- **The place is on a page of the document**, whatever the worker says. -/
theorem plan_jump_page (o : Options) (d : Opened) (j : Links.Jump) (h : (plan o d).jump = some j) :
    j.page < d.pages.size := by
  simp only [plan, Option.map_eq_some_iff, Option.bind_eq_some_iff] at h
  obtain ⟨_, ⟨e, _, k, hk, rfl⟩, rfl⟩ := h
  simp only [Links.jumpOf, Option.map_eq_some_iff] at hk
  obtain ⟨p, _, rfl⟩ := hk
  exact p.isLt

/-- **Without a destination** (no action, or one that is a script, a web address or damaged) the document opens at
its beginning with the automatic zoom. -/
theorem plan_no_dest (o : Options) (d : Opened) (h : d.facts.openSettings.dest = none) :
    (plan o d).jump = none ∧ (plan o d).zoom = .auto := by
  simp [plan, Worker.Protocol.OpenFacts.toSettings, h]

/-- **The user's view for the start** holds if the document names no layout. -/
theorem plan_view_default (o : Options) (d : Opened) (h : d.facts.openSettings.layout = none) :
    (plan o d).view = o.mode := by
  simp [plan, Worker.Protocol.OpenFacts.toSettings, h]

end LeanPdf.Shell.Gui.OpenSettings
