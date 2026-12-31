import LeanPdf.Shell.Effect

/-!
# Privacy & Security: which files the app touches

Primary specs (Plan.md §10, Decisions 17.1; the VeriApps Guide's Appendix C.3.1): in the model of
the Lean programs' operations, every file access rests on an earlier permission and is recorded.
Each statement is exactly that of the existing theorem in `LeanPdf.Shell.Effect`, restated by
`LeanPdfProof.ForHumans.PrivacySecurity.WhichFilesTheAppTouches`.
-/

namespace LeanPdfSpec

open LeanPdf.Shell.Effect

/--PRIMARY SPEC
In the model of the Lean programs (the Tcl/Tk viewer for Linux and Windows, the additional viewer built
on the lean-gtk window toolkit, the rendering worker and the inspector), a
file is read only with a permission given earlier, by an open or save dialog, a file dropped on
the window, a file that macOS hands to the viewer because the user opened it with the app, a confirmation
or the command line (next entry), and written only with an earlier
writable permission (from a save dialog, a confirmation or an inspector output setting) or
directly inside an inspector output folder; questions about a path (does it exist, its size, its full name and so on) name only a
permitted path, a name an earlier allowed question returned, or the folder of one of those, except that the
viewers look at startup whether their own worker program is there; an
overwrite confirmation names a permitted path; and font files are read only during startup.
Folders are listed only while a file chooser is open that the lean-gtk viewer draws in its own window,
and only a folder this chooser started at or has shown, or one above; and the X authority file,
which holds the key to the display on Linux, is read only during startup.
Permissions are the model's record of where they came from, not proof that a person acted, and
folder paths are compared as text. In the lean-gtk viewer a permission can rest on that viewer's own
report that the user chose a file, or agreed to overwrite one, in a dialog the viewer drew itself. This
entry does not show that such a report is true, and for a file dropped on its window on Linux nothing
proves it. For a file that macOS hands to that viewer (a double click in the Finder, Open With, the Dock
icon, `open -a`) it is trusted that macOS does so only when the user, or a program of the user, asks for
it. The other programs cannot make such reports; their permissions come from the interpreter's
dialogs and drops and from the command line. The interpreter that turns these operations into real file
access is trusted, and the macOS app's own file access (Swift code) is not covered.
(primary-spec)
-/
def fs_ops_user_justified : Prop :=
  ∀ {α : Type} (mc : MonitorConfig) (p : App α) (c : Config),
    App.Reach mc p c → ∀ (pre post : List Event) (e : Event),
    c.trace = pre ++ e :: post →
    (∀ g, e.readTarget = some g → ∃ e' ∈ pre, UserMint e' g) ∧
    (∀ g, e.writeTarget = some g →
      (∃ e' ∈ pre, UserMint e' g ∧ g.writable = true) ∨
      (∃ d, ∃ e' ∈ pre, UserMint e' d ∧ d.source = .cliOutput ∧
        isChildPath d.path g.path = true)) ∧
    (∀ path, e.metaTarget = some path → ∃ e' ∈ pre, path ∈ e'.metaNames) ∧
    (e.isFontRead = true → ∀ e' ∈ pre, e'.endsStartup = false) ∧
    (∀ t, e.confirmTarget = some t → ∃ e' ∈ pre, UserMint e' t) ∧
    (∀ path, e.listTarget = some path → ∃ save start, ChooserShows pre save start path) ∧
    (e.isAuthorityRead = true → ∀ e' ∈ pre, e'.endsStartup = false)

/--PRIMARY SPEC
In the same model, a command-line permission can only name a path given as a command-line
argument (alone or after an equals sign, as in --out=path) or a value an earlier request returned
for one of the inspector's output environment variables, and a permission to write also needs the
program's settings to allow outputs, which only the inspector's do. Which arguments and variables
are present is up to whoever starts the program; the interpreter is trusted to report them
faithfully. (primary-spec)
-/
def cliGrant_named : Prop :=
  ∀ {α : Type} (mc : MonitorConfig) (p : App α) (c : Config),
    App.Reach mc p c → ∀ (pre post : List Event) (path : String) (out : Bool),
    c.trace = pre ++ Event.issue (Op.cliGrant path out) :: post →
    ((∃ a ∈ mc.args, a = path ∨ a.endsWith ("=" ++ path) = true) ∨
      ∃ e' ∈ pre, ∃ k, k.isOutput = true ∧ e' = .ret (.getEnv k) (some path)) ∧
    (out = true → mc.cliOutputs = true)

/--PRIMARY SPEC
Every operation the model counts as file access is a read, a write (including creating a folder),
a question about a path, the startup font read, the listing of a folder for the lean-gtk viewer's file
chooser, or that viewer's startup read of the X authority file, so the first entry of this topic covers
them all; there is no delete operation. Some operations do further file work inside their own
implementation, outside this model: a safe save writes a temporary file and renames it over the
original, and random numbers are read from the system's random device. (primary-spec)
-/
def fs_ops_covered : Prop :=
  ∀ {α : Type} (o : Op α),
    (o.cap = .fsRead ∨ o.cap = .fsWrite ∨ o.cap = .fsMeta) →
    (Event.issue o).readTarget.isSome ∨ (Event.issue o).writeTarget.isSome ∨
      (Event.issue o).metaTarget.isSome ∨ (Event.issue o).isFontRead ∨
      (Event.issue o).listTarget.isSome ∨ (Event.issue o).isAuthorityRead

/--PRIMARY SPEC
The record of files touched that a Lean program keeps lists, in order, every file read, write,
folder creation, path question and folder listing the model issues, plus the font files and the X
authority file reported at startup, with nothing added or left out but one thing: the viewers' look at startup
whether their own worker program is there is not listed. An attempt that then fails is still
listed, except for the two startup reads, which are listed as the interpreter reports them. File work inside an
operation's own implementation (such as a safe save's temporary file) is not listed separately,
and the worker keeps its own record, so its font read is not in the viewer's list. Showing the
record is the job of the unverified window code, and the macOS window keeps its own log in Swift,
checked by tests only, so neither is covered. (primary-spec)
-/
def filesTouched_eq_fsOps : Prop :=
  ∀ {α : Type} (mc : MonitorConfig) (p : App α) (c : Config),
    App.Reach mc p c → c.mon.log = c.trace.flatMap Event.files

end LeanPdfSpec
