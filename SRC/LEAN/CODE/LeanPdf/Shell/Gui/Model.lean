import LeanPdf.Shell.Gui.Msg

/-!
# The state of the lean-gtk viewer (task 30.10b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8, which has the account of every field of the Tk
viewer's state. Pure: the whole viewer is one value.

## The contract of an area

The viewer has seven areas: **canvas** (row 30.11), **overlay** and **edit** (30.12), **chrome** and
**side** (30.13), **files** and **work** (30.14). For an area `A`:

* `Gui/A/State.lean` declares its part of the state, `A.Part`, and its messages, `A.Msg`. It imports
  only `Gui/Base.lean`, `Gui/Fx.lean` and pure modules of `App/`.
* `Gui/A.lean` has the hooks, listed below. It imports this file, **never another area's `Gui/B.lean`**.
* `Gui/Exec/` carries out the effects (`Work`, `Files`: 30.14; `Links`: 30.12; `Log`: 30.13).

A row edits only the files of its areas. This file, `Msg.lean`, `Update.lean`, `Command.lean` and
`View.lean` already call every hook with every message, so filling a hook in needs no edit there.

The hooks (`Step` is the result of all that change something):

| Hook | Called |
|---|---|
| `update : A.Msg → State → Step Part` | for a message of the area |
| `notice : Notice → State → Step Part` | for news to all areas |
| `answer : Want → Answer → State → Step Part` | when the worker answered what the area asked for |
| `key : KeyEvent → Option UserActivation → State → Option (Step Part)` | for a key; `none`: not mine |
| `pointer`, as `key` (edit, overlay) | for the pointer over the pages |
| `opened : Part → List Transient` (edit, overlay, chrome) | which transients are open |
| `subscriptions : State → List (Sub Msg)` | after every message |
| parts of the view | see `Gui/View.lean` |

**An area reads the whole state and changes only its own part**: the type of `Step` allows no more. To
change something elsewhere it sends a message (`Step.send`), which the dispatcher handles in the same
turn, right after the step and before anything else. So who changes what can be read off the messages.

**What does not work yet** answers with `Step.notBuilt`, which the user sees; no message ends in silence.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf.Shell.App

/-- **The state of the viewer.** `opts`, `size`, `window`, `gen` and `clicks` are changed only by the dispatcher. -/
structure State where
  /-- The options of this run. -/
  opts : Options
  /-- Size of the window as lean-gtk has told it, logical pixels. -/
  size : LeanGtk.Size
  /-- The same in device pixels, at the present scale. -/
  window : Nat × Nat
  /-- The generation of what the worker makes: goes up with every document, change of the layers and
  preview (`Notice.voids`). A `Want` carries it. -/
  gen : Nat := 0
  /-- The pages on screen. -/
  canvas : Canvas.Part
  /-- Selection, find, links. -/
  overlay : Overlay.Part := {}
  /-- The marks. -/
  edit : Edit.Part := {}
  /-- The window around the pages. -/
  chrome : Chrome.Part := {}
  /-- The side bar. -/
  side : Side.Part := {}
  /-- The document and its file. -/
  files : Files.Part := {}
  /-- The last press of a button. Changed only by the dispatcher. -/
  clicks : Clicks := {}
  /-- The last action of the user that may open a panel of the system (`Options.systemFiles`); forgotten when it is used or
  too old (`actionTime`). Changed only by the dispatcher. -/
  action : Option LeanGtk.UserActivation := none
  /-- The requests to the worker. -/
  work : Work.Part := {}

/-- How long an action of the user may open a panel, ns: a second less than lean-gtk allows
(`Limits.activationWindow`), because it refuses an older one without a word. -/
def actionTime : Nat := 4000000000

/-- The pages of the open document. -/
def State.pages (s : State) : Array PageGeom := (s.files.doc.map (·.pages)).getD #[]

/-- **What a step of an area gives**: its own part, commands to lean-gtk, and messages to other areas,
handled in this order right after the step. -/
structure Step (π : Type) where
  /-- The area's part after the step. -/
  part : π
  /-- Commands to lean-gtk. -/
  cmds : List Cmd := []
  /-- Messages to other areas. -/
  send : List Msg := []

/-- Nothing changes. -/
def Step.same {π : Type} (part : π) : Step π := { part }

/-- Tells the user something. -/
def Step.say {π : Type} (part : π) (text : String) : Step π :=
  { part, send := [.chrome (.status text)] }

/-- **What does not work yet**: `what` was asked for, and task `row` builds it. The user sees it. -/
def Step.notBuilt {π : Type} (part : π) (what row : String) : Step π := .say part (notBuiltText what row)

/-- The requests under way, as their wants and priorities. -/
def State.asked (s : State) : List (Want × Nat) := s.work.pending.map fun p => (p.want, p.prio)

end LeanPdf.Shell.Gui
