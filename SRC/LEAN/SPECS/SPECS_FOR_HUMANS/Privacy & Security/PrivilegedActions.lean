import MODELS.Systems

/-!
# Privacy & Security: what the lean-gtk viewer does only after a gesture of the user

Primary spec (task 30.19; Decision D30 (4) in progress.md, `SRC/DOC/gtk-shell-design.md` §9.3; the VeriApps
Guide's Appendix C.3.1). It composes lean-gtk's `window_runtime_authority` (X11), `host_authority` (macOS, Windows),
`activation_gate` and `activation_trace` for this viewer.
-/

namespace LeanPdfSpec

open LeanPdf.Shell.Effect LeanPdf.Shell.Gui
open LeanGtk (Runtime.Mode Windows.Machine)

/-- The ledger of a window has noted the gesture of `token`, and it is not older than lean-gtk allows. -/
def FreshGesture (lim : LeanGtk.Limits) (ledger : LeanGtk.Activation.State) (token : LeanGtk.UserActivation) : Prop :=
  ∃ time, ledger.Recorded token time ∧ time ≤ ledger.now ∧ ledger.now ≤ time + lim.activationWindow

/-- Every protected action that a step of lean-gtk's X11 runtime accepts, given out at once or kept for the clipboard, is
a command with this same action and the token of a fresh gesture in the same window. `before` is the state before the step
and `judging` the one after its input came in, by which the step judges. A request for the
clipboard that waited already before the step is not judged again. -/
def ActsAfterGesture (p : LeanGtk.Program State Msg Fx Reply) {lim : LeanGtk.Limits}
    (before judging : Windows.Machine State Msg Fx Reply lim)
    (result : Windows.Machine State Msg Fx Reply lim × LeanGtk.Windows.Output Msg Fx) : Prop :=
  ∀ x, x ∈ result.2.records.toList ∨ before.clipboard = none ∧ x ∈ result.1.clipboard.toList →
    ∀ token action, x.2.request = .privileged token action →
      x.2.command = .guarded token action ∧
      ∃ window, judging.judge p x.1 = some window ∧ FreshGesture lim window.activation token ∧
        ∀ history : List (LeanGtk.Activation.Action Msg Fx),
          window.activation = LeanGtk.Activation.replay lim history →
          ∃ time, LeanGtk.Activation.Issued lim history token time ∧
            window.activation.now ≤ time + lim.activationWindow

/--PRIMARY SPEC
This is about the additional viewer built on the lean-gtk window toolkit, on Linux (X11), macOS and Windows. lean-gtk
protects some actions: writing to the clipboard, and also notifications, the system's dialogs, dragging out of the
window and its own way to open an address. On Linux the viewer uses only the first. On macOS and Windows it uses the first
and, of the system's dialogs, the panels to open and to save a file.
(1) On Linux, in every step of the toolkit's runtime: a protected action that is accepted is the viewer's own
command, or the copy or cut that a text field of lean-gtk does itself when the user presses the key for it. Either way it
carries the token of a gesture, a key press or a click, which the ledger of that window has noted a
short time ago. If that ledger is the result of the window's history of events, then this token was
given out for a real event of the history.
(2) The same on macOS and Windows, for the viewer as it runs there, up to "the ledger has noted". So a panel is asked for
only a short time after a gesture: at most 5 seconds, with the limits that the viewer runs with.
(3) On all three, a web address goes to the browser only when the user says yes to the question about exactly this address
while it is open, and only an address that the viewer accepts. This way has NO check of the time or of a token by lean-gtk;
that the monitor allows each yes only once is another theorem (`web_address_confirmed`).
(4) The viewer never asks for one of the other protected actions: on Linux for nothing but the clipboard, on macOS and
Windows besides only for a panel to open or to save one file, never for one that chooses a folder.
NOT covered: reading the clipboard, which lean-gtk does not protect. Its text fields read it when the user presses the key
for paste.
Trusted, or not proved: that a text field asks for a copy or cut only at that key, and only for the text selected in it
(lean-gtk proves it, `field_keys_same`, `field_copy_once`, `field_cut_once`); that the ledger is the result of the window's history (lean-gtk proves it for single steps
but not for a whole run, so it is a condition in (1) and left out in (2)); that lean-gtk sends the message of
a button only when the user clicks it, or presses Return or Space while the keyboard is on it, or on macOS and Windows when an
assistive program such as VoiceOver or Narrator presses it, and tells of a choice in the menu bar of macOS as a gesture only
when a key or the mouse made it; that the viewer for each system starts with the setup for it; the system's window code, and
that the keys and clicks that it reports are the user's: another program can play them where the system lets it. A click on a
menu item that opens later still uses the token of the first press, within the same short time. A panel that
is open may stay open for any time.
(primary-spec)
-/
def privileged_after_gesture : Prop :=
  (∀ (opts : Options) (first : Files.First) (lim : LeanGtk.Limits) (mode : Runtime.Mode Msg)
    (m : Windows.Machine State Msg Fx Reply lim),
    let p := System.linux.program opts first
    ActsAfterGesture p m m (LeanGtk.Windows.resume p m mode) ∧
    ∀ input result, LeanGtk.Windows.step p m input mode = .ok result →
      ∃ admitted, LeanGtk.Windows.Admitted m admitted ∧ ActsAfterGesture p m admitted result) ∧
  (LeanGtk.Limits.default.activationWindow = 5 * 1000000000 ∧
    ∀ system : System, system ≠ .linux →
    ∀ (opts : Options) (first : Files.First) (lim : LeanGtk.Limits) (mode : Runtime.Mode Msg)
    (s : LeanGtk.Runtime.State State Msg lim) input commands,
    let p := system.program opts first
    ∀ r ∈ (LeanGtk.Runtime.stepWith mode p s input commands).2.records,
    ∀ token action, r.request = .privileged token action →
      r.command = .guarded token action ∧
      FreshGesture lim (LeanGtk.Host.drain (LeanGtk.Runtime.receiveInput p s input).state).state.route.activation
        token) ∧
  (∀ s m address, LeanGtk.Cmd.app (.link (.openUri address)) ∈ (update m s).2 →
    m = .overlay (.linkAnswer true) ∧ s.overlay.asked = some address ∧
      LeanPdf.Shell.App.Links.openable address = true) ∧
  SystemNamesFiles ∧ ∀ s m token action, LeanGtk.Cmd.guarded token action ∈ (update m s).2 →
    (∃ text, action = .clipboardWrite text) ∨
      s.opts.systemFiles = true ∧ ∃ panel, action = .openDialog panel ∧ panel.mode ≠ .directory

end LeanPdfSpec
