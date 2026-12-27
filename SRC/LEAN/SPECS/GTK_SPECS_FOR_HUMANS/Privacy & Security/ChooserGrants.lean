import GTK_SPECS_FOR_HUMANS.«Privacy & Security».PrivilegedActions

/-!
# Privacy & Security: which files the user has chosen in the lean-gtk viewer

Primary spec (task 30.19; Decision D30 (4) in progress.md, `SRC/DOC/gtk-shell-design.md` §9.4; the VeriApps
Guide's Appendix C.3.1). The chooser and the questions of this viewer are drawn in its own window, so the viewer
itself tells the capability monitor what the user has answered (`Op.windowAnswer`), and the monitor believes it. This
spec says when the viewer does so. On macOS and Windows the system's panels usually stand in for the chooser, and there
the monitor reads the user's choice, and the files that are dropped or, on macOS, opened with the app, out of the system's
reply (`WindowCall.mints`). It exists
only with the build option `gtk`.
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
done, the clipboard is read, or a panel of the system is over. -/
def BringsLater : Cmd → Msg → Prop
  | .after _ m', m => m = m'
  | .task t, m => m = t.run ()
  | .clipboardRead reply, m => ∃ text, m = reply text
  | .openDialog .., m => ∃ result, m = Host.panelAnswer result ∨ m = Host.winPanelAnswer result
  | _, _ => False

/-- Whatever state the program is in, its reaction to the message states no answer of the user. -/
def StatesNothing (m : Msg) : Prop := ∀ s, ∀ c ∈ (update m s).2, answerIn c = none

/-- A standing request of the program for messages is one of six kinds: the user's key and button presses, all keys of
the keyboard, the state of the window, its scale, whether it is in full screen, whether the system is light or dark.
Only messages of the first kind can state an answer. None is a timer. -/
def ListensOnly (sub : LeanGtk.Sub Msg) : Prop :=
  sub = .activated .gesture ∨ (∃ f, sub = .rawKeys f ∧ ∀ k, StatesNothing (f k)) ∨
    (∃ f, sub = .windowEvents f ∧ ∀ e, StatesNothing (f e)) ∨ (∃ f, sub = .scale f ∧ ∀ x, StatesNothing (f x)) ∨
    (∃ f, sub = .fullScreen f ∧ ∀ on, StatesNothing (f on)) ∨ ∃ f, sub = .appearance f ∧ ∀ a, StatesNothing (f a)

/-- What the system tells the viewer beside the window, which only macOS does: a row of the menu bar was chosen, or About in
the application menu, or a file was opened with the viewer in the Finder or the Dock. None of these messages states
an answer. -/
def SystemStatesNothing : Prop :=
  (∀ menus, Host.macServices.menu = some menus → ∀ s, ∀ row ∈ (menus s).rows, StatesNothing row.item.message ∧
    ∀ f, row.activated = some f → ∀ gesture, StatesNothing (f gesture)) ∧
  (∀ m, Host.macServices.about = some m → StatesNothing m) ∧
  ∀ f, Host.macServices.opened = some f → ∀ file, StatesNothing (f file)

/-- The system's reply `r` to the window call `c` names the file of the permission `g`: the file of a panel to open or to
save, or a file that was dropped on the window, or, on macOS, one that was opened with the viewer in the Finder or the Dock
(`handed`: only to be read). The first two are calls of macOS, the last two of Windows, where there may be
no answer yet, or no such drop. -/
def NamedBySystem : (c : WindowCall) → c.Result → Grant → Prop
  | .macTransfer op .., r, g => op = 6 ∧ NativeChoice.path r = some g.path ∧
      g.source = if NativeChoice.save r then .saveDialog else .openDialog
  | .macFiles .., r, g => (g.path ∈ NativeDrop.paths r ∧ g.source = .drop) ∨ (g.path ∈ NativeDrop.opened r ∧ g.source = .handed)
  | .winChosen, r, g => ∃ choice : NativeChoice, r = some choice ∧ choice.path = some g.path ∧
      g.source = if choice.save then .saveDialog else .openDialog
  | .winFiles _, r, g => ∃ drop : NativeDrop, r = some drop ∧ g.path ∈ drop.paths ∧ g.source = .drop
  | _, _, _ => False

/-- One of the three ways to the permission `g` for a file: the viewer states the user's answer; the file is named on the
command line, to be read; the system names it. -/
def GivesPermission (e : LeanPdf.Shell.Effect.Event) (g : Grant) : Prop :=
  (∃ answer, e = .issue (.windowAnswer answer) ∧ g ∈ answer.mints) ∨
  (∃ path, e = .issue (.cliGrant path false) ∧ g = ⟨path, .cli⟩) ∨
  ∃ (c : WindowCall) (r : c.Result), e = .ret (.window c) r ∧ NamedBySystem c r g

/--PRIMARY SPEC
This is about the additional viewer built on the lean-gtk window toolkit, on Linux (X11), macOS and Windows. Its file chooser
and its questions are drawn in its own window. On macOS and Windows the system's panels to open and to save stand in for this
chooser, except for attachments and when a panel gives no answer that the viewer can use: it cannot open, or on Windows the
file is on no drive with a letter. The capability monitor lets a file be opened or written only after the viewer has
told it the user's answer, or in one of the two other ways of (6). In every state of the program and for every message:
(1) The viewer says "the user has chosen this file" only while its chooser is open, at the moment when the user
confirms the name in it, and only for the file that the chooser shows then: the folder on screen and the name in the
field, which for opening is a file of the list. "To open" is said in a chooser for opening, "to save" in one for
saving.
(2) It says "the user agrees to write over this file" only when the user says yes to a question on screen that is about
this file.
(3) It says "this file was dropped" only for a path in a message about dropped files, and on macOS and Windows never.
(4) No timer, background task or text from the clipboard, no answer of the document worker, of the file system, of a panel
of the system or of any other operation, no repeated key, and nothing at the start leads to such an answer, now or later. On
macOS neither does the system's menu bar, or a file opened with the viewer in the Finder or the Dock.
(5) The part of the program that carries out the commands tells the monitor an answer only for a command that states
exactly this one.
(6) In every run on the three systems there are only two other ways to a permission for a file. One is the name on the
command line, to read this file. The other is a reply of the system's window code that names the file: the one of its
panel to open or to save, or one that was dropped on the window, or, on macOS alone and only to read it, one that macOS hands
to the viewer because the user opened it with the app. The monitor takes the name from this reply and not from
the viewer.
Trusted: that lean-gtk sends the message of a button or row only when the user clicks it, or presses Return or Space while
the keyboard is on it, or on macOS and Windows when an assistive program such as VoiceOver or Narrator presses it; that it
tells of a key only when it is pressed; that what the program describes is what is on the screen; that its loop hands over
only the commands of the program (nothing here proves it); that the system and the window code name in (6) only the file that
was confirmed in the panel, only files that were dropped on the window, and as opened with the app only files that macOS
handed to the viewer; that macOS does this only when the user, or a program of the user, asks for it; that the interpreter on Linux has no such
replies; that the viewer for each system starts with the setup for it.
NOT covered: whether it was the user who dropped a file. On Linux the display server says so and on Windows a message to
the window, and another program on the same desktop can send either. Then this file can be opened, as if the user had dropped
it. On Windows such a program can also fill in and confirm the system's panel.
(primary-spec)
-/
def chooser_grant_is_selection : Prop :=
  (∀ s m path, ∀ c ∈ (update m s).2, answerIn c = some (.opened path) ∨ answerIn c = some (.saved path) →
    ∃ chooser, s.files.chooser = some chooser ∧ ConfirmsName s chooser m ∧ ShownAs chooser path ∧
      answerIn c = some (if chooser.save then .saved path else .opened path)) ∧
  (∀ s m g, ∀ c ∈ (update m s).2, answerIn c = some (.overwrite g) → SaysYes s m ∧ AsksAbout s g) ∧
  (SystemNamesFiles ∧ ∀ s m path, ∀ c ∈ (update m s).2, answerIn c = some (.dropped path) →
    s.opts.systemFiles = false ∧ ∃ paths, m = .files (.dropped paths) ∧ path ∈ paths) ∧
  ((∀ s m, ∀ c ∈ (update m s).2, ∀ m', BringsLater c m' → StatesNothing m') ∧
    (∀ opts first, ∀ c ∈ (begin opts first).2, answerIn c = none ∧ ∀ m', BringsLater c m' → StatesNothing m') ∧
    (∀ reply, StatesNothing (.reply reply)) ∧ SystemStatesNothing ∧
    ∀ opts first s, ∀ sub ∈ (program opts first).subscriptions s, ListensOnly sub) ∧
  (∀ (session : Session) (fx : Fx) (mc : MonitorConfig) (c : LeanPdf.Shell.Effect.Config),
    App.Reach mc (session.effect fx) c → ∀ a, Event.issue (.windowAnswer a) ∈ c.trace →
      answerIn (.app fx) = some a) ∧
  ∀ (system : System) fonts args setup (mc : MonitorConfig) (c : LeanPdf.Shell.Effect.Config),
    App.Reach mc (main fonts args setup system.host) c → ∀ e ∈ c.trace, ∀ g ∈ e.mints, GivesPermission e g

end LeanPdfSpec
