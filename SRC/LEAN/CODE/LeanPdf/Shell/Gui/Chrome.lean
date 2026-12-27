import LeanPdf.Shell.Gui.Command

/-!
# Window, menus, tool bar: what they do and how they look (tasks 30.10b, 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; the hooks of `Gui/Model.lean`. Pure. Only row
30.13 edits this file, and with it `Chrome/State.lean` and `Exec/Log.lean`. So far: the keys of the
command table work, and the last message is shown in the window's title.

**The canvas is the only view of the window for now**: `top` and `bottom` are `none`. Any view beside it
costs lean-gtk's fast path for scrolling (gotcha of 30.9). `insets` must say what they take, in device
pixels: the canvas gets the rest (`Gui/View.lean`).
-/

namespace LeanPdf.Shell.Gui.Chrome

open LeanPdf.Shell.App

/-- Goes to the page that `text` names, or says that there is none. -/
def goto (s : State) (part : Part) (text : String) : Step Part :=
  match Links.gotoPage ((s.files.doc.map (·.labels)).getD #[]) text with
  | some p => { part, send := [.canvas (.go (.page p))] }
  | none => .say part s!"no page \"{oneLine text}\""

/-- A message of the area. -/
def update (m : Msg) (s : State) : Step Part :=
  let c := s.chrome
  match m with
  | .status text => .same { c with status := oneLine text }
  | .page (.edit text) => .same { c with field := some text }
  | .page .commit => match c.field with
    | some text => goto s { c with field := none } text
    | none => .same c
  | .page .revert => .same { c with field := none }
  | .goto (.edit _) => .notBuilt c "the go-to bar" "30.13"
  | .goto .commit => match c.gotoText with
    | some text => goto s { c with gotoText := none } text
    | none => .same c
  | .goto .revert => .same { c with gotoText := none }
  | .contextMenu _ => .notBuilt c "the context menu" "30.13"
  | .filesTouched => { part := c, cmds := [.app (.log .filesTouched)] }
  | .files entries => .same { c with files := some entries }
  | .about true => .notBuilt c "the About window" "30.13"
  | .about false => .same { c with about := false }
  | .escapeWindow =>
    if c.fullScreen then .notBuilt c "leaving full screen" "30.13" else .same { c with hidden := {} }
  | .dismiss .goto => .same { c with gotoText := none }
  | .dismiss _ => .same c

/-- News: what belongs to the document goes with it. The status stays: it may say how the open went. -/
def notice (n : Notice) (s : State) : Step Part :=
  let c := s.chrome
  match n with
  | .opened _ | .closed => .same { status := c.status, files := c.files, about := c.about }
  | _ => .same c

/-- An answer: what the fonts of a page miss. -/
def answer (_ : Want) (_ : Answer) (s : State) : Step Part :=
  .notBuilt s.chrome "the note about missing fonts" "30.13"

/-- The keys of the command table (`Gui/Command.lean`). It is asked last. -/
def key (k : LeanGtk.KeyEvent) (act : Option LeanGtk.UserActivation) (s : State) : Option (Step Part) :=
  (commandOf s.opts.platform k).map fun c => { part := s.chrome, send := [.command c act] }

/-- The transients that are open. -/
def opened (c : Part) : List Toolbar.Transient := if c.gotoText.isSome then [.goto] else []

/-- What the area listens to. -/
def subscriptions (_ : State) : List (LeanGtk.Sub Gui.Msg) := []

/-- What the area takes from the window, device pixels: above, below. -/
def insets (_ : State) : Nat × Nat := (0, 0)

/-- Menu bar, tool bar, find bar and go-to bar. -/
def top (_ : State) : Option (LeanGtk.View Gui.Msg) := none

/-- The status line. -/
def bottom (_ : State) : Option (LeanGtk.View Gui.Msg) := none

/-- The panels of this area over the window: files touched, About, the context menu. -/
def dialog (_ : State) : Option (LeanGtk.View Gui.Msg) := none

/-- The window's title: the document, and the last message. lean-gtk refuses a title with a NUL
character. -/
def title (s : State) : String :=
  let grant := (s.files.opening.map (·.grant)).orElse fun _ => s.files.grant
  let name := match grant with
    | some g => s!"{oneLine ((System.FilePath.fileName g.path).getD g.path)} - {Menu.appName}"
    | none => Menu.appName
  if s.chrome.status.isEmpty then name else s!"{name} ({oneLine s.chrome.status})"

end LeanPdf.Shell.Gui.Chrome
