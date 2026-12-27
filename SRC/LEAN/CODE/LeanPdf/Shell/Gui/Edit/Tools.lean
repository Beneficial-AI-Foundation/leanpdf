import LeanPdf.Shell.Gui.Edit.Change

/-!
# Marks: the tools and their pop-overs (task 30.12b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. Which tool is on, its settings, and what a press
in a pop-over does are decided by `App/Bubble.lean` and `App/Toolbar`, as in the Tk viewer.
-/

namespace LeanPdf.Shell.Gui.Edit

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- Without the open text box and the drawing that strokes join: another tool begins. -/
def settled (s : State) (e : Part) : Step Part :=
  let r := commitBox s e
  { r with part := { r.part with ink := none } }

/-- Turns a tool on or off with `f`, and tells the user. -/
def turn (s : State) (e : Part) (f : Bubble.Ui → Bubble.Ui) (told : Bubble.Ui → String) : Step Part :=
  if s.pages.isEmpty then .same e
  else andThen (settled s e) fun e => let ui := f e.ui; .say { e with ui } (told ui)

/-- A button of the tool bar. -/
def tool (s : State) (e : Part) (t : Toolbar.Tool) : Step Part :=
  if s.pages.isEmpty then .same e
  else match t with
    | .select => turn s e Toolbar.selectTool fun _ => selectToolText
    | .highlight =>
      if (e.ui.toolClick s.overlay.sel.isSome).2 then highlight s e none
      else turn s e (fun u => (u.toolClick false).1) (highlightToolText ·.tool)
    | .comment => andThen (settled s e) (addNote s · none)
    | .text => turn s e (·.selectEditor .text) (editorText ·.editor)
    | .draw => turn s e (·.selectEditor .draw) (editorText ·.editor)
    | t => .say e s!"{t.tip}: not available yet ({t.task})"

/-- "Show all": hides or shows the highlights. A hidden one cannot stay selected. -/
def showAll (e : Part) : Step Part :=
  let on := !e.ui.showAll
  let hidden := !on && (selectedMark e).any (·.isHighlight)
  .say { e with ui := { e.ui with showAll := on }, selected := if hidden then none else e.selected }
    (if on then "highlights shown" else "highlights hidden (Show all is off)")

/-- A press in the pop-over of the Highlight tool, or a drag that began there. -/
def highlightPop (e : Part) (x y : Int) (drag : Bool) : Step Part :=
  let slide (e : Part) : Step Part :=
    let ui := e.ui.setThickness (Bubble.Popover.thicknessAt x)
    if drag && ui.thickness == e.ui.thickness then .same e
    else .say { e with ui } s!"thickness {ui.thickness} (used by free highlights)"
  if drag then (match e.drag with | some .thickness => slide e | _ => .same e)
  else
    let e := { e with drag := some .done }
    match Bubble.Popover.hit x y with
    | some (.color c) =>
      let e := { e with colour := c }
      match (selectedMark e).filter (·.isHighlight) with
      | some m => telling (put e (e.marks.recolor m.id c)) s!"highlight recoloured: {c.name}"
      | none => .say e s!"highlight colour: {c.name}"
    | some .slider => slide { e with drag := some .thickness }
    | some .toggle => showAll e
    | none => .same e

/-- The slider of row `row` of the other pop-over, and its value (`Viewer.edSlider`). -/
def sliderOf (u : Bubble.Ui) (row : Nat) : Bubble.Slider × Nat :=
  match u.editor, row with
  | .draw, 2 => (Bubble.EdPop.opacity, u.inkOpacity)
  | .draw, _ => (Bubble.EdPop.thickness, u.inkThick)
  | _, _ => (Bubble.EdPop.fontSize, u.ftSize)

/-- Changes the selected added text, as the settings of the Add text tool do; `merge`: a slider is drawn. -/
def restyle (e : Part) (f : Marks.Store → Nat → Marks.Store) (merge : Bool) : Step Part :=
  match (selectedMark e).filter (·.isFreeText) with
  | some m => put e (f e.marks m.id) merge
  | none => .same e

/-- Moves a slider of the pop-over of Add text and Draw. The pen changes no drawing that is there. -/
def slideTo (e : Part) (row : Nat) (x : Int) : Step Part :=
  let (slider, old) := sliderOf e.ui row
  let v := slider.valueAt x
  if v == old then .same e
  else match e.ui.editor, row with
    | .draw, 2 => .say { e with ui := { e.ui with inkOpacity := v } } s!"opacity {v}%"
    | .draw, _ => .say { e with ui := { e.ui with inkThick := v } } s!"thickness {v}"
    | _, _ =>
      let e := { e with ui := { e.ui with ftSize := v }, box := e.box.map ({ · with size := v }) }
      telling (restyle e (·.setSize · v) true) s!"font size {v}"

/-- A press in that pop-over, or a drag that began there. The press took the keyboard from an open text box: it
gets it back, so that typing goes on. -/
def editorPop (e : Part) (x y : Int) (drag : Bool) : Step Part :=
  let r := popped e x y drag
  if !drag && e.box.isSome then { r with cmds := r.cmds ++ [.focus boxFieldId] } else r
where
  /-- What the press or the drag changes. -/
  popped (e : Part) (x y : Int) (drag : Bool) : Step Part :=
  if drag then (match e.drag with | some (.slider row) => slideTo e row x | _ => .same e)
  else
    let e := { e with drag := some .done }
    match Bubble.EdPop.hit e.ui.editor x y with
    | some (.color i) => match Bubble.EdPop.palette[i]? with
      | none => .same e
      | some c =>
        let text := s!"colour {Marks.rgbHex c}"
        if e.ui.editor == .draw then .say { e with ui := { e.ui with inkColor := c } } text
        else
          let e := { e with ui := { e.ui with ftColor := c }, box := e.box.map ({ · with rgb := c }) }
          telling (restyle e (·.setRgb · c) false) text
    | some (.slider row) => slideTo { e with drag := some (.slider row), history := e.history.seal } row x
    | none => .same e

end LeanPdf.Shell.Gui.Edit
