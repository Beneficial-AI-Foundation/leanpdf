import LeanPdf.Shell.Gui.Chrome.Panels
import LeanPdf.Shell.Gui.Edit.Layout
import LeanPdf.Shell.Gui.OpenSettings
import LeanPdf.Shell.Fonts.Missing

/-!
# Window, menus, tool bar: what they do and how they look (tasks 30.10b, 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; the hooks of `Gui/Model.lean`. Pure. Only row
30.13 edits this file, the modules of `Gui/Chrome/` and `Exec/Log.lean`:

| Module | What |
|---|---|
| `Chrome/Icons.lean`, `Look.lean` | icons, colours, widths of texts, controls, fields |
| `Chrome/Words.lean` | title, status line |
| `Chrome/Layout.lean`, `Menus.lean` | where the bars, their pieces and the menus are, and the rows |
| `Chrome/System.lean` | the same menus for the menu bar of macOS |
| `Chrome/Bars.lean`, `Panels.lean` | their views; About and the files touched |

**Presses.** lean-gtk's tap has no position, so the dispatcher sends every press here first (`press`):
one outside an open menu closes the menu, one in a field gives it the keyboard, and one over the pages goes
on to the marks and the overlay. **Keys** come here before the other areas while a menu, a panel or a field
has them (`first`), and last for the commands (`key`).
-/

namespace LeanPdf.Shell.Gui.Chrome

open LeanPdf.Shell.App

/-! ### Fields -/

/-- The field that has the keyboard, if it is still there. -/
def typing (s : State) : Option Typing :=
  s.chrome.typing.filter fun
    | .page => !s.chrome.hidden.toolbar
    | .goto => s.chrome.gotoText.isSome
    | .find => s.overlay.findOpen

/-- Typing ends: the fields lose the keyboard, the page field shows the current page again. -/
def Part.still (c : Part) : Part :=
  if c.typing.isNone then { c with ring := none }
  else { c with ring := none, typing := none, field := none, fields := c.fields + 1 }

/-- A field gets the keyboard; its caret is at the end unless it had the keyboard already. -/
def Part.write (c : Part) (f : Typing) : Part :=
  { c with typing := some f, ring := none, caret := if c.typing == some f then c.caret else .last }

/-- The caret after a key, as lean-gtk moves it (`LeanGtk/App/Route.lean`, `editKey`). -/
def caretAfter (k : LeanGtk.KeyEvent) (c : Caret) : Caret :=
  let m := k.modifiers
  match k.logical with
  | .character ch =>
    if !(m.control || m.meta) then (if c == .all then .last else c)
    else if ch.toLower == 'a' then .all
    else if ch.toLower == 'z' || ch.toLower == 'y' then .unknown
    else c
  | .left | .home | .up => .unknown
  | .right | .down => if m.shift then (if c == .last then .last else .unknown) else if c == .all then .last else c
  | .end => if m.shift && c != .last then .unknown else .last
  | .space | .backspace | .delete => if c == .all then .last else c
  | _ => c

/-- Most characters that a paste into a field brings: none of them takes a long text. -/
def mostPasted : Nat := 1000

/-- **A paste into a field**: on one line. It replaces the whole text if that is selected and goes behind it
otherwise, which is where the caret mostly is; where it is not, the status line says so (in the find bar
only until the search says what it found). -/
def paste (s : State) (f : Typing) (text : String) : Step Part :=
  let c := s.chrome
  let text := (oneLine (text.take mostPasted).toString).trimAscii.toString
  if typing s != some f || text.isEmpty then .same c
  else
    let old := match f with
      | .page => c.field.getD ""
      | .goto => c.gotoText.getD ""
      | .find => s.overlay.findText
    let new := if c.caret == .all then text else old ++ text
    let c := if c.caret == .unknown && !old.isEmpty then say s c "pasted at the end of the field" else c
    let c := { c with caret := .last }
    match f with
    | .page => .same { c with field := some new }
    | .goto => .same { c with gotoText := some new }
    | .find => { part := c, send := [.overlay (.find (.edit new))] }

/-- Goes to the page that `text` names, or says that there is none. -/
def goto (s : State) (part : Part) (text : String) : Step Part :=
  match Toolbar.parseEntry (labelsOf s) s.pages.size text with
  | some p => { part, send := [.canvas (.go (.page p))] }
  | none => .same (say s part s!"no page with label or number \"{text}\"")

/-! ### Menus -/

/-- Closes the open menu and the tooltip. -/
def Part.shut (c : Part) : Part := { c with popup := none, row := none, menuAt := none, tip := false }

/-- Opens a menu. -/
def Part.pop (c : Part) (p : Popup) : Part := { c.shut.still with popup := some p, menuAt := c.menuAt }

/-- Chooses a row of the open menu. -/
def choose (s : State) (row : Nat) : Step Part :=
  let c := s.chrome
  match c.popup.bind fun p => (rows s p)[row]? with
  | none => .same c
  | some r =>
    if !r.live then .same c
    else match s.files.busy with
      | some what =>
        if r.send.all (·.whileBusy == .handle) then { part := c.shut, send := r.send }
        else .same (say s c.shut (busyText what))
      | none => { part := c.shut, send := r.send }

/-! ### Presses -/

/-- A point of the window in the coordinates of its content. -/
def pointOf (s : State) (p : LeanGtk.Point) : Int × Int :=
  (p.x.toRat.floor, p.y.toRat.floor - strip s)

/-- Whether a point lies over the pages: on the canvas, which ends at the window's right edge. -/
def overPages (s : State) (p : LeanGtk.Point) : Bool :=
  let (x, y) := ((s.opts.scale.edge p.x), (s.opts.scale.edge p.y))
  let top : Int := (taken s).1
  let left : Int := s.window.1 - s.canvas.view.1
  left ≤ x && x < s.window.1 && top ≤ y && y < top + s.canvas.view.2

/-- The field at a point. -/
def fieldAt (s : State) (x y : Int) : Option Typing :=
  let inside (b : Option Box) : Bool := b.any (·.has x y)
  if inside (pieceBox s (· == .field)) && !s.pages.isEmpty then some .page
  else if inside ((bandBox s .goto).map fun b => (gotoBoxes b).2.1) then some .goto
  else if inside ((bandBox s .find).map fun b => (findBoxes b).2.1) then some .find
  else none

/-- What a press hits, for the rule that closes the transients. -/
def placeAt (s : State) (p : LeanGtk.Point) : Place :=
  let (x, y) := pointOf s p
  let tool := (tools s).findSome? fun
    | (.button b, r) => match b.act with
      | .tool t => if r.has x y then some t else none
      | _ => none
    | _ => none
  -- The panels of the marks lie over the bars.
  match (Edit.placeAt s x y).orElse fun _ => tool.map .tool with
  | some place => place
  | none =>
    if (bandBox s .goto).any (·.has x y) then .goto
    else if (bandBox s .find).any (·.has x y) then .find
    else if overPages s p then .pages
    else .elsewhere

/-- Whether a panel of this area is over the window. -/
def Part.panel (c : Part) : Bool := c.about || c.warning || c.files.isSome

/-- **A button of the pointer went down.** An open menu takes it: in the menu, or on what opened it, the
tap that follows acts; anywhere else it only closes the menu, as with Tk. -/
def pressed (s : State) (p : Pointer) (button : UInt8) (act : Option LeanGtk.UserActivation) : Step Part :=
  let c := { s.chrome with act, tip := false, held := button == 1 }
  let (x, y) := pointOf s p.position
  match c.popup with
  | some menu =>
    let inside := (menuBox s menu (rows s menu)).any (·.has x y) || (anchor s menu).any (·.has x y)
    .same (if inside then c else c.shut)
  | none =>
    if c.panel then .same c
    else
      let place := placeAt s p.position
      let on' := (c.hover.map (·.key)).getD ""
      let blur := if s.side.selected.isSome && !on'.startsWith "thumb " then [Gui.Msg.side .thumbBlur] else []
      -- The pointer is on an attachment of the side bar: its control says which.
      let attachment := if button == 3 && on'.startsWith "attachment " then
        ((on'.splitOn " ").getLast?.bind (·.toNat?)) else none
      if let some row := attachment then
        .same { c.pop (.attachment row) with menuAt := some p.position }
      else
      let c := match fieldAt s x y with
        | some f =>
          if c.typing == some f then { c with caret := .unknown }
          else { c with typing := some f, field := if f == .page then some "" else none
                        caret := if f == .page then .last else .unknown }
        | none => c.still
      { part := c
        send := .pressed place :: blur ++ (if place == .pages then .pointer p act ::
          (if button == 3 && !s.pages.isEmpty then [.chrome (.contextMenu p.position)] else []) else []) }

/-- How long the pointer rests before the tooltip comes, as in the Tk viewer. -/
def tipDelay : Nat := 600000000

/-! ### The hooks -/

/-- The window goes to full screen or leaves it. What the document wants to see in the side bar afterwards counts only
if it was the document that asked for full screen. -/
def Part.fill (c : Part) (on : Bool) : Step Part :=
  { part := { c with fullScreen := on, fullScreenAsked := on && c.fullScreenAsked }
    send := if !on && c.fullScreen && c.fullScreenAsked then [.side (.restore c.afterFullScreen)] else [] }

/-- A message of the area. -/
def update (m : Msg) (s : State) : Step Part :=
  let c := s.chrome
  match m with
  | .status text => .same (say s c text)
  | .page (.edit text) => .same { c.write .page with field := some text }
  | .page .commit => match c.field with
    | some text => if text.isEmpty then .same c.still else goto s c.still text
    | none => .same c
  | .page .revert => .same c.still
  | .goto (.edit text) =>
    if c.gotoText.isSome then .same { c.write .goto with gotoText := some text }
    else if s.pages.isEmpty then .same c
    else { part := { c.still with gotoText := some text }
           send := [.opening .goto, .chrome (.typeIn .goto)] }
  | .goto .commit => match c.gotoText with
    | some text =>
      let r := goto s { c.still with gotoText := none } text
      -- A text that names no page stays, to be corrected.
      if r.send.isEmpty then { r with part := { r.part with gotoText := c.gotoText, typing := c.typing,
                                                            fields := c.fields } } else r
    | none => .same c
  | .goto .revert => .same { c.still with gotoText := none }
  | .typeIn f =>
    { part := c.write f, cmds := [.focus (Look.fieldId c f)] }
  | .paste f text => paste s f text
  | .contextMenu position =>
    if s.pages.isEmpty then .same c else .same { c.pop .context with menuAt := some position }
  | .filesTouched => { part := c.shut, cmds := [.app (.log .filesTouched)] }
  | .files entries => .same { c.shut.still with files := some entries, filesTop := 0, about := false }
  | .filesScroll n => match c.files with
    | none => .same c
    | some log =>
      let (_, _, width, fits) := filesShape s
      let most := (fileLines width log).length - fits
      .same { c with filesTop := min most (c.filesTop + n).toNat }
  | .dismissPanel => .same { c with files := none, about := false, warning := false }
  | .about true => .same { c.shut.still with about := true, files := none }
  | .about false => .same { c with about := false }
  | .escapeWindow =>
    if c.fullScreen then c.fill false
    else if c.hidden != {} then
      { part := say s { c with hidden := {} } "toolbar, menu bar and scroll bars shown"
        send := if c.hidden.scrollbars then [.canvas (.bars true)] else [] }
    else .same c
  | .toggleFullScreen => c.shut.fill (!c.fullScreen)
  | .fullScreenIs on => if on == c.fullScreen then .same c else c.fill on
  | .dismiss .goto => .same { (if c.typing == some .goto then c.still else c) with gotoText := none }
  | .dismiss _ => .same c
  | .press p act => match p.action with
    | .down button => pressed s p button act
    | _ => { part := { c with held := false }, send := [.pointer p act] }
  | .popup p =>
    if c.popup == some p then .same c.shut
    else if (rows s p).any (·.live) then .same (c.pop p) else .same c.shut
  | .choose row => choose s row
  | .hover spot true =>
    let c := { c with hover := some spot, visits := c.visits + 1, tip := false }
    -- With a menu of the menu bar open, the pointer opens the menu whose heading it reaches.
    let other := match c.popup with
      | some (.menu i) => (headings s).find? fun (h : Nat × Menu.Menu × Box) => h.1 != i && spot.key == s!"menu {h.1}"
      | _ => none
    match other with
    | some (j, _, _) => .same { c with popup := some (.menu j), row := none }
    | none =>
      { part := if spot.key.startsWith "row " then { c with row := none } else c
        cmds := if spot.tip.isEmpty then [] else [.after tipDelay (.chrome (.tip c.visits))] }
  | .hover spot false =>
    if c.hover.any fun h => h.key == spot.key && h.clicks == spot.clicks then
      .same { c with hover := none, tip := false }
    else .same c
  | .tip visit => .same { c with tip := c.visits == visit && c.hover.isSome && !c.held }
  | .turned =>
    if s.pages.isEmpty then .same c
    else
      let page := s.canvas.page
      let want : Want := .fonts s.gen page
      let old := s.asked.filterMap fun (a : Want × Nat) => match a.1 with
        | .fonts .. => if a.1 == want then none else some (Gui.Msg.work (.drop a.1))
        | _ => none
      { part := c
        send := old ++ if c.fontNotes.contains page then [] else [.work (.ask want 2)] }
  -- Everything else stays. The texts and icons in the other colours are drawn at the end of the turn.
  | .dark on => .same { c with dark := on }

/-- News. What belongs to the document goes with it, and another document's settings hold: what it hides,
full screen, its own title (`Gui/OpenSettings.lean`). The status stays: it may say how the open went. What the document says about
the first page, its zoom and the arrangement is the canvas's part. -/
def notice (n : Notice) (s : State) : Step Part :=
  let c := s.chrome
  let blank : Part := { status := c.status, statusFor := c.statusFor, files := c.files, about := c.about
                        warning := c.warning
                        filesTop := c.filesTop, stills := c.stills, fields := c.fields + 1, tabs := c.tabs
                        visits := c.visits, dark := c.dark
                        -- The user's own full screen stays.
                        fullScreen := c.fullScreen && !c.fullScreenAsked }
  match n with
  | .opened true => .same { c with fontNotes := {} }
  | .opened false => match s.files.doc with
    | none => .same blank
    | some d =>
      let p := OpenSettings.plan s.opts d
      .same { blank with hidden := p.hidden, fullScreen := blank.fullScreen || p.fullScreen
                         fullScreenAsked := p.fullScreen && !blank.fullScreen, afterFullScreen := p.after
                         docTitle := p.title, openNote := p.note }
  | .closed => .same blank
  -- The texts and icons are drawn anew at the end of the turn.
  | .scaled => .same { c with stills := {} }
  | _ => .same c

/-- An answer: what the fonts of a page miss. -/
def answer (w : Want) (a : Answer) (s : State) : Step Part :=
  let c := s.chrome
  match w with
  | .fonts _ page =>
    match a.get fun | .pageInfo _ _ _ _ needs => some ((Worker.Serve.toNeeds needs).missing s.opts.subst) | _ => none with
    | .ok needs =>
      let text := Fonts.Missing.warning (s.opts.platform != .aqua) needs
      .same { c with fontNotes := c.fontNotes.insert page text }
    | .error (some _) => .same { c with fontNotes := c.fontNotes.insert page "" }
    | .error none => .same c
  | _ => .same c

/-- The keys of an open menu: up and down choose a row, left and right go to the next menu of the bar,
Enter acts, an underlined letter chooses its row, Escape closes. -/
def menuKey (s : State) (p : Popup) (k : LeanGtk.KeyEvent) (act : Option LeanGtk.UserActivation) :
    Step Part :=
  let c := s.chrome
  let rs := rows s p
  let turn (by' : Nat) : Step Part := match p with
    | .menu i =>
      let next : Popup := .menu ((i + by') % Menu.menubar.length)
      .same { c with popup := some next, row := nextRow (rows s next) none true }
    | _ => .same c
  -- A shortcut of a command closes the menu and does what it says.
  if k.modifiers.control || k.modifiers.meta then
    { part := c.shut, send := ((commandOf s.opts.platform k).map fun cmd => .command cmd act).toList }
  else match k.logical with
  | .escape => .same c.shut
  | .down => .same { c with row := nextRow rs c.row true }
  | .up => .same { c with row := nextRow rs c.row false }
  | .left => turn (Menu.menubar.length - 1)
  | .right => turn 1
  | .enter | .space => match c.row with
    | some i => choose s i
    | none => .same c
  | .character ch =>
    match if underlines s p then rs.findIdx? (·.letter == some ch.toLower) else none with
    -- Not at once: after the key lean-gtk gives its letter to the field that has the focus then, and the row
    -- may open one.
    | some i => { part := { c with row := some i, act }, cmds := [.after 1000000 (.chrome (.choose i))] }
    | none => .same c
  | _ => .same c

/-- The keys of a panel. -/
def panelKey (s : State) (k : LeanGtk.KeyEvent) : Option (Step Part) :=
  let c := s.chrome
  let by' (n : Int) := some (update (.filesScroll n) s)
  let page : Int := (filesShape s).2.2.2
  match k.logical with
  | .escape | .enter => some (.same { c with files := none, about := false, warning := false })
  | .down => by' 1
  | .up => by' (-1)
  | .pageDown | .space => by' page
  | .pageUp => by' (-page)
  | .home => by' (-c.filesTop)
  | .end => by' 1000000
  | _ => if k.modifiers.control || k.modifiers.meta then none else some (.same c)

/-! ### Tab -/

/-- Where Tab stops. -/
inductive Stop where
  /-- A field. -/
  | field (f : Typing)
  /-- A control that can be used now, and what it sends. -/
  | control (key : String) (tap : Gui.Msg)

/-- The stops in a part of the window, the last first. -/
def stopsIn (n : LeanGtk.Node Gui.Msg) (found : List Stop) : List Stop :=
  let named (f : Typing) : Bool := n.key == some (LeanGtk.Storable.encode (Look.fieldName f))
  let found := match [Typing.page, .goto, .find].find? named with
    | some f => .field f :: found
    | none =>
      if n.kind == .custom Look.controlNode then
        (n.handlers.onTap.map fun tap => .control n.props.label tap :: found).getD found
      else found
  n.children.attach.foldl (fun found c => stopsIn c.val found) found
termination_by sizeOf n
decreasing_by
  have h := Array.sizeOf_lt_of_mem c.property
  cases n
  simp at h ⊢
  omega

/-- **The stops of Tab**: fields and controls of the bars above the pages, in the order in which they are drawn. -/
def stops (s : State) : List Stop :=
  (((barsView s (above s) Look.topKey).map fun v =>
    v.nodes.foldl (fun found n => stopsIn n found) []).getD []).reverse

/-- Tab and Shift+Tab: to the next or the last stop, round and round. From the pages Tab goes to the first. -/
def tab (s : State) (back : Bool) : Step Part :=
  let all := stops s
  let now := typing s
  let at? := all.findIdx? fun
    | .field f => now == some f
    | .control key _ => now.isNone && s.chrome.ring == some key
  let n := all.length
  let next : Nat := match at?, back with
    | none, false => 0
    | none, true => n - 1
    | some i, false => (i + 1) % n
    | some i, true => (i + n - 1) % n
  let c := { s.chrome.still with tabs := s.chrome.tabs + 1, tip := false }
  match (all[next]? : Option Stop) with
  | none => .same c
  | some (.control key _) => .same { c with ring := some key }
  | some (.field f) =>
    let c := { c.write f with field := if f == .page then some "" else none }
    { part := c, cmds := [.focus (Look.fieldId c f)] }

/-- Whether a key is Tab, with or without Shift. -/
def isTab (k : LeanGtk.KeyEvent) : Bool :=
  k.logical == .tab && !k.modifiers.control && !k.modifiers.alt && !k.modifiers.meta

/-- The keys of the control that Tab has reached: Enter and Space press it, Escape goes back to the pages. All
others do what they always do. -/
def ringKey (s : State) (k : LeanGtk.KeyEvent) (act : Option LeanGtk.UserActivation) : Option (Step Part) := do
  let ring ← s.chrome.ring
  let pressed : Stop → Option Gui.Msg
    | .control key tap => if key == ring then some tap else none
    | .field _ => none
  let tap ← (stops s).findSome? pressed
  if isTab k then some (tab s k.modifiers.shift)
  else match k.logical with
    | .enter | .space => some { part := { s.chrome with act }, send := [tap] }
    | .escape => some (.same { s.chrome with ring := none })
    | _ => none

/-- The keys of a field: Enter goes, Escape gives up, Ctrl+V pastes (lean-gtk's field does not), and whatever writes or moves in the text is no
command. -/
def typingKey (f : Typing) (k : LeanGtk.KeyEvent) (s : State) : Option (Step Part) :=
  let c := { s.chrome with caret := caretAfter k s.chrome.caret }
  let send (m : Gui.Msg) : Option (Step Part) := some { part := c, send := [m] }
  let primary := k.modifiers.control || k.modifiers.meta
  if isTab k then some (tab s k.modifiers.shift) else
  match f, k.logical with
  | .page, .enter => send (.chrome (.page .commit))
  | .page, .escape => send (.chrome (.page .revert))
  | .goto, .enter => send (.chrome (.goto .commit))
  | .goto, .escape => send (.chrome (.goto .revert))
  | .find, .enter => send (.overlay (.find (if k.modifiers.shift then .prev else .next)))
  | .find, .escape => some { part := c.still, send := [.overlay (.find .stop)] }
  | _, .function _ => none
  | _, .character ch =>
    -- Alt with a letter opens a menu, as from the pages; on a Mac it writes a letter.
    if k.modifiers.alt && !primary && s.opts.platform != .aqua then none
    else if primary && ch.toLower == 'v' then
      some { part := c, cmds := [.clipboardRead fun text => .chrome (.paste f text)] }
    else if primary && !['a', 'z', 'y', 'x', 'c'].contains ch.toLower then none else some (.same c)
  | _, _ => some (.same c)

/-- **The keys that belong to an open menu, a panel or a field**: asked right after the questions about
files, before every other area. -/
def first (k : LeanGtk.KeyEvent) (act : Option LeanGtk.UserActivation) (s : State) : Option (Step Part) :=
  if !s.opts.bars then none
  else match s.chrome.popup, typing s with
    | some p, _ => some (menuKey s p k act)
    | none, some f => if s.chrome.panel then panelKey s k else typingKey f k s
    | none, none => if s.chrome.panel then panelKey s k else ringKey s k act

/-- Control, ⌘ and F: the key for full screen on a Mac (`fullScreenRow`). -/
def isFullScreenKey (k : LeanGtk.KeyEvent) : Bool :=
  let m := k.modifiers
  (k.logical == .character 'f' || k.logical == .character 'F') && m.control && m.meta && !m.alt && !m.shift

/-- The keys of the command table (`Gui/Command.lean`), and those that open the menus: Alt with the
underlined letter of a heading, F10; and Tab, which goes to the bars. It is asked last. -/
def key (k : LeanGtk.KeyEvent) (act : Option LeanGtk.UserActivation) (s : State) : Option (Step Part) :=
  let c := s.chrome
  match commandOf s.opts.platform k with
  | some cmd => some { part := c, send := [.command cmd act] }
  | none =>
    if s.opts.systemMenu && isFullScreenKey k then some { part := c, send := [.chrome .toggleFullScreen] }
    else if s.opts.bars && isTab k then some (tab s k.modifiers.shift)
    else if (headings s).isEmpty || s.opts.platform == .aqua then none
    else
      let open' (i : Nat) : Option (Step Part) :=
        some (.same { c.pop (.menu i) with act, row := nextRow (rows s (.menu i)) none true })
      match k.logical with
      | .function 10 => open' 0
      | .character ch =>
        if !k.modifiers.alt || k.modifiers.control then none
        else ((headings s).find? fun (_, m, _) =>
          (m.label.toList[m.underline]?).any (·.toLower == ch.toLower)).bind (open' ·.1)
      | _ => none

/-- The transients that are open. -/
def opened (c : Part) : List Toolbar.Transient := if c.gotoText.isSome then [.goto] else []

/-- What the area listens to: whether the system is light or dark; and on a Mac the green button of the window changes
full screen too. -/
def subscriptions (s : State) : List (LeanGtk.Sub Gui.Msg) :=
  .appearance (fun a => .chrome (.dark a.dark)) ::
  if s.opts.systemMenu then [.fullScreen fun on => .chrome (.fullScreenIs on)] else []

/-- What the area takes from the window, device pixels: above, below. -/
def insets (s : State) : Nat × Nat := taken s

/-- The bars above the canvas. -/
def top (s : State) : Option (LeanGtk.View Gui.Msg) := barsView s (above s) Look.topKey

/-- The bars below the canvas. -/
def bottom (s : State) : Option (LeanGtk.View Gui.Msg) := barsView s (below s) "bottom"

/-- What this area draws over the window: the files touched, About or the warning about
emulation, the open menu, the tooltip. -/
def dialog (s : State) : Option (LeanGtk.View Gui.Msg) :=
  if !s.opts.bars then none
  else
    let c := s.chrome
    let views := (c.files.map (filesView s)).toList ++ (if c.about then [aboutView s] else []) ++
      (if c.warning then [warningView s] else []) ++
      (c.popup.bind (menuView s)).toList ++ (tipView s).toList
    if views.isEmpty then none else some (LeanGtk.Group do for v in views do v)

/-- The window's title. -/
def title (s : State) : String := titleText s

end LeanPdf.Shell.Gui.Chrome
