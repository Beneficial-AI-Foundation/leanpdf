import LeanPdf.Shell.Gui.HostMac

/-!
# Privacy & Security: which files the user has chosen in the lean-gtk viewer

Primary spec (task 30.19; Decision D30 (4) in progress.md, `SRC/DOC/gtk-shell-design.md` §9.4; the VeriApps
Guide's Appendix C.3.1). The chooser and the questions of this viewer are drawn in its own window, so the viewer
itself tells the capability monitor what the user has answered (`Op.windowAnswer`), and the monitor believes it. This
spec says when the viewer does so. It exists only with the build option `gtk`.
-/

namespace LeanPdfSpec

open LeanPdf.Shell.Effect LeanPdf.Shell.Gui
open LeanPdf.Shell.Gui.Files (ChooserAct chooserStop questionWords child)

/-- The answer of the user that a command of the program states to the monitor. -/
def answerIn : Cmd → Option WindowAnswer
  | .app (.chooser (.answer a)) => some a
  | .app (.link (.openUri address)) => some (.link address)
  | _ => none

/-- The message tells of the key `k`, which goes down now and does not repeat. -/
def KeyDown (m : Msg) (k : LeanGtk.KeyEvent) : Prop :=
  k.down = true ∧ k.repeat = false ∧ ((∃ e act, m = .gesture e act ∧ e.raw = .key k) ∨ ∃ act, m = .key k act)

/-- With the message `m` the user confirms the name in the chooser `c`: a click on its button; Return, while the
keyboard is on the name or on that button; or a click on the row of a file that was chosen before, as the second or a
later one of a multiple click. -/
def ConfirmsName (s : State) (c : Files.Chooser) (m : Msg) : Prop :=
  ∃ act, (m = .files (.chooser act) ∨ ∃ k, KeyDown m k ∧ k.logical = .enter ∧ act = (chooserStop s.files c).2) ∧
    (act = .confirm ∨ ∃ row name, act = .pick row ∧ c.row = some row ∧ c.rows[row]? = some (name, false) ∧
      2 ≤ s.clicks.count)

/-- The path is a file in the folder that the chooser `c` shows and whose list is there. To open: the name in the
field, which is in the list as a file. To save: that name, perhaps with the ending of the type added. -/
def ShownAs (c : Files.Chooser) (path : String) : Prop :=
  c.known = true ∧ c.reading = false ∧ ∃ name, name.contains '/' = false ∧ path = child c.folder name ∧
    (name = c.name ∧ (c.save = false → (name, false) ∈ c.entries) ∨
      c.save = true ∧ name = LeanPdf.Shell.App.Save.withExt c.name c.ext)

/-- With the message `m` the user says yes to the question: a click on the button, or Return or Space while the
keyboard is on it. -/
def SaysYes (s : State) (m : Msg) : Prop :=
  m = .files (.answered .yes) ∨ ∃ k q, KeyDown m k ∧ (k.logical = .enter ∨ k.logical = .space) ∧
    s.files.question = some q ∧ s.files.pressed (questionWords s q).2.2 = .yes

/-- The question on screen is whether to write over the file of `g`: the one that was opened, before a document with
marks that are not saved goes; or the target of a save. -/
def AsksAbout (s : State) (g : Grant) : Prop :=
  (∃ next, s.files.question = some (.unsaved next) ∧ s.files.grant = some g) ∨
  (∃ again, s.files.question = some (.overwrite g again)) ∨ s.files.question = some (.replace g)

/-- The message `m` can come to the program later because of the command: when a timer ends, a background task is
done, or the clipboard is read. -/
def BringsLater : Cmd → Msg → Prop
  | .after _ m', m => m = m'
  | .task t, m => m = t.run ()
  | .clipboardRead reply, m => ∃ text, m = reply text
  | _, _ => False

/-- Whatever state the program is in, its reaction to the message states no answer of the user. -/
def StatesNothing (m : Msg) : Prop := ∀ s, ∀ c ∈ (update m s).2, answerIn c = none

/-- A standing request of the program for messages is one of four kinds: the user's key and button presses, all keys of
the keyboard, the state of the window, its scale. Only messages of the first kind can state an answer. None is a timer. -/
def ListensOnly (sub : LeanGtk.Sub Msg) : Prop :=
  sub = .activated .gesture ∨ (∃ f, sub = .rawKeys f ∧ ∀ k, StatesNothing (f k)) ∨
    (∃ f, sub = .windowEvents f ∧ ∀ e, StatesNothing (f e)) ∨ ∃ f, sub = .scale f ∧ ∀ x, StatesNothing (f x)

/--PRIMARY SPEC
This is about the additional viewer built on the lean-gtk window toolkit, whose file chooser and questions
are drawn in its own window. The capability monitor lets a file be opened or written only after the viewer has told
it the user's answer. In every state of the program and for every message:
(1) The viewer says "the user has chosen this file" only while its chooser is open, at the moment when the user
confirms the name in it, and only for the file that the chooser shows then: the folder on screen and the name in the
field, which for opening is a file of the list. "To open" is said in a chooser for opening, "to save" in one for
saving.
(2) It says "the user agrees to write over this file" only when the user says yes to a question on screen that is about
this file.
(3) It says "this file was dropped" only for a path in a message about dropped files.
(4) No timer, background task or text from the clipboard, no answer of the document worker, of the file system or of
any other operation, no repeated key, and nothing at the start leads to such an answer, now or later.
(5) The part of the program that carries out the commands tells the monitor an answer only for a command that states
exactly this one.
Trusted: that lean-gtk sends the message of a button or row only when the user clicks it, and tells of a key only
when it is pressed; that what the program describes is what is on the screen; that its loop hands over only the
commands of the program (it keeps that code private). NOT covered: whether a message about dropped files is
true. On Linux it is made from what the display server sends, so another program on the same display can claim
that a file was dropped. Then this file can be opened, as if the user had dropped it.
(primary-spec)
-/
def chooser_grant_is_selection : Prop :=
  (∀ s m path, ∀ c ∈ (update m s).2, answerIn c = some (.opened path) ∨ answerIn c = some (.saved path) →
    ∃ chooser, s.files.chooser = some chooser ∧ ConfirmsName s chooser m ∧ ShownAs chooser path ∧
      answerIn c = some (if chooser.save then .saved path else .opened path)) ∧
  (∀ s m g, ∀ c ∈ (update m s).2, answerIn c = some (.overwrite g) → SaysYes s m ∧ AsksAbout s g) ∧
  (∀ s m path, ∀ c ∈ (update m s).2, answerIn c = some (.dropped path) →
    ∃ paths, m = .files (.dropped paths) ∧ path ∈ paths) ∧
  ((∀ s m, ∀ c ∈ (update m s).2, ∀ m', BringsLater c m' → StatesNothing m') ∧
    (∀ opts first, ∀ c ∈ (begin opts first).2, answerIn c = none ∧ ∀ m', BringsLater c m' → StatesNothing m') ∧
    (∀ reply, StatesNothing (.reply reply)) ∧
    ∀ opts first s, ∀ sub ∈ (program opts first).subscriptions s, ListensOnly sub) ∧
  ∀ (session : Session) (fx : Fx) (mc : MonitorConfig) (c : LeanPdf.Shell.Effect.Config),
    App.Reach mc (session.effect fx) c → ∀ a, Event.issue (.windowAnswer a) ∈ c.trace →
      answerIn (.app fx) = some a

end LeanPdfSpec
