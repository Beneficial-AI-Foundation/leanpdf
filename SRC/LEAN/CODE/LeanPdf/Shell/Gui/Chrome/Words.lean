import LeanPdf.Shell.Gui.Chrome.Look
import LeanPdf.Shell.Gui.Command
import LeanPdf.Shell.App.Words

/-!
# What the window says: title, status line, identity line (task 30.13)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The words are those of the Tk viewer
(`Viewer.showStatus`, `State.title`, `Viewer.identityLine`), most of them from the same definitions
(`App/Words.lean`).
-/

namespace LeanPdf.Shell.Gui.Chrome

open LeanPdf.Shell.App

/-- The path of the document that is open or being opened. -/
def pathOf (s : State) : Option String :=
  ((s.files.opening.map (·.grant)).orElse fun _ => s.files.grant).map (·.path)

/-- Whether the file was repaired, and whether it is encrypted. -/
def flagsOf (s : State) : Bool × Bool :=
  (s.files.doc.map fun d => (d.facts.repaired, d.facts.encrypted)).getD (false, false)

/-- The page labels. -/
def labelsOf (s : State) : Array String := (s.files.doc.map (·.labels)).getD #[]

/-- How the view stands. A message in the status line gives way when this changes. -/
def stand (s : State) : String :=
  let c := s.canvas
  s!"{s.gen} {c.page} {c.choice.key} {View.rotDeg c.rot} {(Toolbar.ViewChoice.ofModes c.mode c.spread).key}"

/-- The part with the message `text` in the status line. -/
def say (s : State) (c : Part) (text : String) : Part :=
  { c with status := oneLine text, statusFor := stand s }

/-- Forgets a message once the view is not as it was any more: it must not come back when the view does. -/
def forget (s : State) : Part :=
  let c := s.chrome
  if c.status.isEmpty || c.statusFor == stand s then c else { c with status := "", statusFor := "" }

/-- **Whether the identity line is shown** (task 12.5): a document has the window in full screen or hides
parts of it, where it could look like another application. -/
def showsIdentity (s : State) : Bool :=
  s.files.doc.isSome && (s.chrome.fullScreen || s.chrome.hidden != {})

/-- What the user should know about the window and about this open. First how to get the window back: a long line is
cut at its end. -/
def notes (s : State) : String :=
  let c := s.chrome
  (if c.hidden == {} then "" else s!"; {Viewer.hiddenNote}") ++
    (if c.fullScreen then s!"; {Viewer.fullScreenNote}" else "") ++ c.openNote ++
    if s.opts.emulated then s!"; {Viewer.emulationNote}" else ""

/-- **The description of the current page**, as in the Tk viewer: path, page, zoom, rotation, size, what
is wrong with it, view mode, flags of the file, notes about the open. Under the identity line, which has the
path, only the file's name: the notes say how to leave, and must not be cut. -/
def describe (s : State) : String :=
  let c := s.canvas
  let n := s.pages.size
  let (repaired, encrypted) := flagsOf s
  let flags := Viewer.flagNoteOf repaired encrypted
  match pathOf s with
  | none => ""
  | some path =>
    let path := Viewer.identityClean (if showsIdentity s then Viewer.baseName path else path)
    if s.files.opening.isSome then s!"opening {path}..."
    else if s.files.doc.isNone then ""
    else if n == 0 then s!"{path}: the document has no pages{flags}"
    else
      let p := c.page
      let page := Links.pageText (labelsOf s) p n
      let tail := s!"{Viewer.modeNoteOf c.mode c.spread c.rtl}{flags}{notes s}"
      if c.failed.contains p then s!"{path}: {page}: cannot render{tail}"
      else
        let pct := match c.choice.mode with
          | some (.scale p) => p
          | _ => View.zoomPct (c.zooms[p]?.getD 1) s.opts.scaling
        let (w, h) := ((View.placeOf c.places p).map fun q => (q.w, q.h)).getD (0, 0)
        let partly := if c.unfinished.contains p then s!"; {Viewer.partialText}" else ""
        s!"{path}: {page}, {pct}% ({c.choice.statusName}), rotation {View.rotDeg c.rot}, {w}x{h} px\
          {partly}{tail}"

/-- **The status line**: what a save does, else the last message while the view stays as it was, else the
description of the page. -/
def statusText (s : State) : String :=
  match s.files.busy with
  | some what => s!"{oneLine what}..."
  | none =>
    if !s.chrome.status.isEmpty && s.chrome.statusFor == stand s then s.chrome.status
    else describe s

/-- **The window's title**, as in the Tk viewer: the file, its flags, the page, the application.
lean-gtk refuses a title with a NUL character. -/
def titleText (s : State) : String :=
  match pathOf s with
  | none => Menu.appName
  | some path =>
    let name := Viewer.baseName path
    let n := s.pages.size
    if s.files.doc.isNone || s.files.opening.isSome then oneLine s!"{name} - {Menu.appName}"
    else
      let (repaired, encrypted) := flagsOf s
      let star := if s.edit.marks.dirty then "* " else ""
      oneLine s!"{star}{s.chrome.docTitle.getD name}{Viewer.flagTextOf repaired encrypted} - \
        {Links.pageText (labelsOf s) s.canvas.page n} - {Menu.appName}"

/-- What the fonts of the current page miss, in words; empty: nothing, or not known yet. -/
def fontNote (s : State) : String := (s.chrome.fontNotes.get? s.canvas.page).getD ""

end LeanPdf.Shell.Gui.Chrome
