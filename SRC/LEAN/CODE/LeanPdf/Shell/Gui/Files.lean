import LeanPdf.Shell.Gui.Model

/-!
# Files: open, close, save (tasks 30.10b, 30.14)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; the hooks of `Gui/Model.lean`. Pure. Only row
30.14 edits this file, and with it `Files/State.lean` and `Exec/Files.lean`. So far: a document whose
bytes are there is opened (the worker is asked for its facts), and closed; the rest says what is not
built.

**This area owns the document.** Every change of `Part.doc` sends `Notice.opened` or `Notice.closed`.
Nothing is written yet, and there can be no mark to lose; row 30.12 must not come into a release before
the questions of this area are built, so Close and Quit refuse while a mark is not saved.
-/

namespace LeanPdf.Shell.Gui.Files

open LeanPdf.Shell.App

/-- Forgets the document and the one that is being opened. -/
def leave (f : Part) : Step Part :=
  { part := { serial := f.serial, own := f.own }
    send := [.work (.drop (.facts f.serial)), .notice .closed] }

/-- Hands a document to the worker and asks for its facts. The open document goes first: from now on the
worker answers for the new one, and a page of the old one asked for now would come from the wrong file.
Only when the same document is opened again after a save does it stay on screen. -/
def start (f : Part) (o : Opening) : Step Part :=
  let serial := f.serial + 1
  let old := if o.after.keepView then { part := f, send := [.work (.drop (.facts f.serial))] } else leave f
  { part := { old.part with serial, opening := some o, failed := false }
    send := old.send ++
      [.work (.document .document (some (serial, o.bytes))), .work (.ask (.facts serial) 0)] }

/-- A message of the area. -/
def update (m : Msg) (s : State) : Step Part :=
  let f := s.files
  let folder := ((f.grant.bind fun g => System.FilePath.parent g.path).map (·.toString)).getD "."
  let unsaved := s.edit.marks.dirty
  match m with
  | .openDocument => { part := f, cmds := [.app (.chooser (.start false folder))] }
  | .dropped [] => .same f
  | .dropped (p :: _) => { part := f, cmds := [.app (.chooser (.answer (.dropped p)))] }
  | .close =>
    if unsaved then .notBuilt f "the question about marks that are not saved" "30.14"
    else if f.doc.isNone && f.opening.isNone then .same f
    else
      let r := leave f
      { r with send := r.send ++ [.work (.document .document none)] }
  | .quit =>
    if unsaved then .notBuilt f "the question about marks that are not saved" "30.14"
    else { part := f, cmds := [.quit] }
  | .save => .notBuilt f "saving" "30.14"
  | .saveAs => .notBuilt f "saving as another file" "30.14"
  | .importXfdf => .notBuilt f "importing marks" "30.14"
  | .exportXfdf => .notBuilt f "exporting marks" "30.14"
  | .saveAttachment _ => .notBuilt f "saving an attachment" "30.14"
  | .answered _ => .notBuilt f "a question" "30.14"
  | .chooser _ => .notBuilt f "the file chooser" "30.14"
  | .done (.read g (.ok bytes)) => start f { grant := g, bytes }
  | .done (.read g (.error e)) => .say { f with failed := true } s!"{g.path} could not be read: {e}"
  | .done _ => .notBuilt f "the answer about a file" "30.14"
  | .chooserDone _ => .notBuilt f "the file chooser" "30.14"

/-- News: nothing here depends on it. -/
def notice (_ : Notice) (s : State) : Step Part := .same s.files

/-- An answer: the facts of the document that is being opened. The facts of another one do not count. -/
def answer (w : Want) (a : Answer) (s : State) : Step Part :=
  let f := s.files
  match w with
  | .facts serial => match f.opening with
    | none => .same f
    | some o =>
      if serial != f.serial then .same f
      else match a.get fun | .docFacts d => some d | _ => none with
        | .ok facts =>
          { part := { f with opening := none, grant := some o.grant, doc := some (.ofFacts o.bytes facts) }
            send := .notice (.opened o.after.keepView) ::
              (o.after.status.toList.map fun t => .chrome (.status t)) }
        | .error why =>
          let text := why.getD "the request was given up"
          let r := leave f
          { part := { r.part with failed := true }
            send := r.send ++ [.chrome (.status s!"{o.grant.path} could not be opened: {text}")] }
  | _ => .notBuilt f "using an answer of the worker" "30.14"

/-- The keys of a question or of the chooser: asked first, before every other area. -/
def key (_ : LeanGtk.KeyEvent) (_ : Option LeanGtk.UserActivation) (_ : State) : Option (Step Part) := none

/-- What the area listens to. -/
def subscriptions (_ : State) : List (LeanGtk.Sub Gui.Msg) := []

/-- The chooser or the question, over the whole window. -/
def dialog (_ : State) : Option (LeanGtk.View Gui.Msg) := none

end LeanPdf.Shell.Gui.Files
