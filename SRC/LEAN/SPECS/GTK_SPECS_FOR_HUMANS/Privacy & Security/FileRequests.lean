import GTK_SPECS_FOR_HUMANS.«Privacy & Security».ChooserGrants

/-!
# Privacy & Security: the lean-gtk viewer asks only for files that it may use

Primary spec (task 30.20; Decision D30 (4) in progress.md, `SRC/DOC/gtk-shell-design.md` §9.6; the VeriApps
Guide's Appendix C.3.1). `viewer_effects_monitored` says that the capability monitor checks every operation. This spec is
about the other side: the viewer does not ask for a file that the monitor would refuse, so that no such refusal ends what
the user does. It needs an assumption about the answers that the program gets, `HonestAnswer`. It exists only with the
build option `gtk`.
-/

namespace LeanPdfSpec

open LeanPdf.Shell.Effect LeanPdf.Shell.Gui

/-- The permission for the file, dropped or handed to the viewer by macOS, that is opened when the document before it is dealt
with. -/
def permissionOfNext : Files.Then → List Grant
  | .dropped path _ => [⟨path, .drop⟩]
  | .handed path _ => [⟨path, .handed⟩]
  | _ => []

/-- The permissions in the document that the program starts with. -/
def permissionsOfFirst : Files.First → List Grant
  | .file o => o.grant :: o.after.next.toList.flatMap permissionOfNext
  | _ => []

/-- The permissions for files that a message carries: the file that was read, the permission for an answer of the user, the
file that a panel of the system names, a file that macOS hands to the viewer because the user opened it with the app, and,
where the system names the dropped files (`systemFiles`), these. The rest are the same as messages from one part of the program to another. -/
def permissionsIn (systemFiles : Bool) : Msg → List Grant
  | .reply (.file (.read g _)) | .files (.done (.read g _)) => [g]
  | .reply (.chooser (.granted _ g)) | .files (.chooserDone (.granted _ g)) => [g]
  | .files (.panel _ (.chosen path save)) => [Files.systemGrant path save]
  | .files (.dropped paths) => if systemFiles then paths.map (⟨·, .drop⟩) else []
  | .files (.openedOutside path) => [⟨path, .handed⟩]
  | .files (.goOn next) => permissionOfNext next
  | _ => []

/-- **An honest answer**: every permission that the message carries is one that the monitor has given before (`granted`), and
the permission for an answer of the user is the one that this answer gives. All other messages are honest, whatever they
say. -/
def HonestAnswer (granted : List Grant) (systemFiles : Bool) (m : Msg) : Prop :=
  (∀ g ∈ permissionsIn systemFiles m, g ∈ granted) ∧
    ∀ a g, m = .reply (.chooser (.granted a g)) ∨ m = .files (.chooserDone (.granted a g)) → g ∈ a.mints

/-- The permissions that the monitor gives for the answers "this file was dropped" among the commands. -/
def permissionsOfDrops (commands : List Cmd) : List Grant :=
  commands.flatMap fun c => match answerIn c with
    | some (.dropped path) => [⟨path, .drop⟩]
    | _ => []

/-- **The program can be in the state `s` when the monitor has given the permissions `granted`**: it has started, and a
number of messages came, in any order, each an honest answer when it came. The monitor may give more at any time, and it
takes none back. -/
inductive Reaches : State → List Grant → Prop
  /-- The start. -/
  | start (opts : Options) (first : Files.First) (granted : List Grant) :
    (∀ g ∈ permissionsOfFirst first, g ∈ granted) → Reaches (begin opts first).1 granted
  /-- A message. The monitor takes the answers about dropped files that the program states because of it. -/
  | message {s : State} {granted : List Grant} (m : Msg) : Reaches s granted → HonestAnswer granted s.opts.systemFiles m →
    Reaches (update m s).1 (granted ++ permissionsOfDrops (update m s).2)
  /-- The monitor gives one more. -/
  | more {s : State} {granted : List Grant} (g : Grant) : Reaches s granted → Reaches s (g :: granted)

/-- The command names only files with a permission in `granted`. To read or to compare a file: its permission. To write one:
its permission, and this one allows writing. To look at paths: each is the path of a permission. To start the chooser in a
folder: it is the folder of a file with a permission. To state that a file may be replaced: its permission. -/
def NamesOnly (granted : List Grant) : Fx → Prop
  | .file (.read g _) | .file (.compare _ g) => g ∈ granted
  | .file (.write g ..) => g ∈ granted ∧ g.writable = true
  | .file (.probe paths) => ∀ path ∈ paths, ∃ g ∈ granted, g.path = path
  | .chooser (.start _ _ (some folder)) => ∃ g ∈ granted, parentOf g.path = folder
  | .chooser (.answer (.overwrite g)) => g ∈ granted
  | _ => True

/-- Each command names only files with a permission that was given before the message, or for an answer about a dropped file
that stands before this command in the list. -/
def InOrder (granted : List Grant) (commands : List Cmd) : Prop :=
  ∀ before fx after, commands = before ++ .app fx :: after → NamesOnly (granted ++ permissionsOfDrops before) fx

/-- What can follow from the configuration `c₀` of a part of the program, while the rest of the program goes on: anything
else can happen in between, and the monitor sees it too. -/
inductive Onward (c₀ : LeanPdf.Shell.Effect.Config) : LeanPdf.Shell.Effect.Config → Prop
  /-- Nothing yet. -/
  | refl : Onward c₀ c₀
  /-- A step of this part. -/
  | step {c c' : LeanPdf.Shell.Effect.Config} : Onward c₀ c → LeanPdf.Shell.Effect.Step c c' → Onward c₀ c'
  /-- An event of the rest. -/
  | meanwhile {c : LeanPdf.Shell.Effect.Config} (e : LeanPdf.Shell.Effect.Event) : Onward c₀ c →
    Onward c₀ { c with mon := c.mon.after e }

/-- The part `p` of the program, when the monitor is `mon`. -/
def At {α : Type} (p : App α) (mon : Monitor) : LeanPdf.Shell.Effect.Config := ⟨[.run p .done], [], mon, []⟩

/-- To read or write a file, to make a folder, or to look what is at a path. -/
def AboutFiles {β : Type} : Op β → Prop
  | .readFile .. | .writeFile .. | .writeFileAtomic .. | .createDirAll _ | .query .. => True
  | _ => False

/-- The monitor has refused no operation about files. -/
def NoFileRefused (c : LeanPdf.Shell.Effect.Config) : Prop :=
  ∀ (β : Type) (o : Op β) why, .refuse o why ∈ c.trace → ¬ AboutFiles o

/-- The permission for the file on the command line, as the program gets it, is the one that the monitor gave. -/
def HonestCommandLine (c : LeanPdf.Shell.Effect.Config) : Prop :=
  ∀ path output g, .ret (.cliGrant path output) g ∈ c.trace → g ∈ (Op.cliGrant path output).issueMints

/-- The start of the viewer, and after it a reading through every permission that it hands over to the program. -/
def startAndRead (args : List String) (setup : Setup) (cap : Nat) : App Unit := do
  match ← start args setup with
  | .ok ready => for g in permissionsOfFirst ready.first do discard <| App.perform (.readFile g cap .inputBytes)
  | .error _ => return ()

/--PRIMARY SPEC
This is about the additional viewer built on the lean-gtk window toolkit, on Linux (X11), macOS and Windows. It reads a
file, writes one, compares one with what was opened, and looks at what is at a path. The capability monitor refuses each of
these if there is no permission for the file. If the answers that the viewer gets are honest (`HonestAnswer`), then:
(1) At the start the monitor refuses no operation about files, and it would not refuse to read a file through a permission
that the start hands over to the program.
(2) In every state that the program can reach, and for every message, the commands name only files with a permission that
was given before: to read, to compare and to look, any permission; to write, one that allows writing. For dropped files the
program itself states the user's answer on Linux, and this comes first.
(3) What the program sends to itself for later, by a timer, a background task or the clipboard, is honest.
(4) The part that carries out a command names no other files than the command: if the monitor has given the permissions that
the command needs, it refuses no operation about files in it, whatever the system answers and whatever else happens
meanwhile. The part that brings the document worker's answers has no operation about files that is refused either.
(5) The honest answers are those that the monitor makes possible: when it has taken an answer of the user, the permission of
this answer is given; and a file that the program may ask to read comes back with a permission that was given.
Trusted: that the answers are honest. In the viewer they come from four places. The permission for the command line is the
one that the monitor has just given, as the interpreter makes both of the same path. A file that was read and an answer of the
user come back with the permission that the command had or the monitor gave; they pass through a task or a reference in the
memory of the process, and the interpreter gives back what was put there. The path from a panel of the system, of a
dropped file on macOS and Windows, or of a file that macOS hands to the viewer because the user opened it with the app, is the one that the monitor read in the same reply of the system. A button, a key or a menu
of the viewer sends no message with a permission in it. Trusted too: that the monitor takes the answer about a dropped
file, which it does for a whole path while the display is connected, and lean-gtk gives no other paths; and that
lean-gtk's loop hands over the commands of the program, in their order, and no others.
NOT covered, only asserted by tests: that the monitor never refuses to list a folder in the chooser, to start it, or to take
the user's choice in it, or to open a web address that the user confirmed: if it refuses one of these, the job ends with a
message, and the viewer goes on; and that it never refuses an operation of the connection to the display, which would end the
viewer. Nor does this say that an operation which is allowed succeeds.
(primary-spec)
-/
def viewer_file_requests_allowed : Prop :=
  (∀ args setup (mc : MonitorConfig) cap c, Onward (At (startAndRead args setup cap) (Monitor.init mc)) c →
    HonestCommandLine c → NoFileRefused c) ∧
  ((∀ opts first granted, (∀ g ∈ permissionsOfFirst first, g ∈ granted) → InOrder granted (begin opts first).2) ∧
    ∀ s granted, Reaches s granted → ∀ m, HonestAnswer granted s.opts.systemFiles m → InOrder granted (update m s).2) ∧
  (∀ s granted, Reaches s granted → ∀ m, HonestAnswer granted s.opts.systemFiles m → ∀ c ∈ (update m s).2,
    (∀ activation request, c ≠ .openDialog activation request) → ∀ later, BringsLater c later → ∀ systemFiles,
      HonestAnswer (granted ++ permissionsOfDrops (update m s).2) systemFiles later) ∧
  (∀ (session : Session) (mc : MonitorConfig) (history : List LeanPdf.Shell.Effect.Event) c,
    let mon := history.foldl Monitor.after (Monitor.init mc)
    (∀ fx, NamesOnly mon.grants fx → Onward (At (session.effect fx) mon) c → NoFileRefused c) ∧
    (∀ m, Onward (At (session.handlers.check m) mon) c → NoFileRefused c) ∧
    (∀ id, Onward (At (session.handlers.park id) mon) c → NoFileRefused c) ∧
    (Onward (At session.handlers.arrived mon) c → NoFileRefused c)) ∧
  (∀ (mon : Monitor) a, ∀ g ∈ a.mints, ∀ systemFiles,
    HonestAnswer (mon.after (.issue (.windowAnswer a))).grants systemFiles (.reply (.chooser (.granted a g)))) ∧
  ∀ granted g cap bytes systemFiles, NamesOnly granted (.file (.read g cap)) →
    HonestAnswer granted systemFiles (.reply (.file (.read g bytes)))

end LeanPdfSpec
