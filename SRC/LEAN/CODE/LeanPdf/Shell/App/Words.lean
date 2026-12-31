import LeanPdf.Shell.App.Menu.Commands
import LeanPdf.Shell.App.View
import LeanPdf.Shell.App.Links
import LeanPdf.Shell.Worker.Client

/-!
# The viewer's words (task 30.13; moved from `App/Viewer.lean`; Plan.md §8, §10)

What both viewers, Tk and lean-gtk, say in the same words: the notes of the status line and the title, the
identity line of full screen (task 12.5), the warning under x64 emulation (task 21.5b), and the names and targets that the document worker sends, made
safe to show. Pure and free of Tk. The names are in the namespace of the Tk viewer, where they come from.
-/

namespace LeanPdf.Shell.App.Viewer

open LeanPdf.Shell

/-- Last path component of a file name (for the window title). -/
def baseName (path : String) : String :=
  (System.FilePath.mk path).fileName.getD path

/-- The open file's flags as words (task 22.4, the macOS title bar's *Repaired* and
*Encrypted*): `[]`, `["repaired"]`, `["encrypted"]` or both, in that order. -/
def flagsOf (repaired encrypted : Bool) : List String :=
  (if repaired then ["repaired"] else []) ++ (if encrypted then ["encrypted"] else [])

/-- The flags in the window title (task 22.4): ` (repaired)`, ` (encrypted)`,
` (repaired, encrypted)`, or nothing for a plain file. -/
def flagTextOf (repaired encrypted : Bool) : String :=
  match flagsOf repaired encrypted with
  | [] => ""
  | fs => s!" ({", ".intercalate fs})"

/-- The flags in the status line (task 22.4), as `showStatus` appends them before the open
notes and the zero-page message carries them: what each flag means, as the macOS title bar's
tooltips say it. -/
def flagNoteOf (repaired encrypted : Bool) : String :=
  (if repaired then
    "; repaired (the file is damaged: it was opened by the repair path and may not show as \
    its author intended)" else "") ++
  (if encrypted then "; encrypted (opened with the empty user password)" else "")

/-- What the status line adds for the view mode (nothing in the default view, vertical
scrolling without spreads, task 9.r1). -/
def modeNoteOf (scroll : View.ScrollMode) (spread : View.SpreadMode) (rtl : Bool) : String :=
  let sc := match scroll with
    | .page => "page scrolling"
    | .vertical => ""
  let sp := match spread with
    | .none => ""
    | .odd => "odd spreads"
    | .even => "even spreads"
  let sp := if rtl && spread != .none then s!"{sp}, right to left" else sp
  match sc, sp with
  | "", "" => ""
  | a, "" => s!"; {a}"
  | "", b => s!"; {b}"
  | a, b => s!"; {a}, {b}"

/-- What went wrong with a worker request, as text. -/
def failText : Worker.ClientError → String
  | .notEncodable => "the request does not fit the protocol"
  | .timeout => "no answer in time"
  | .exited d => d
  | .tooLong n => s!"its answer of {n} bytes is above the cap"
  | .badFrame _ => "its answer does not decode"

/-- What the status line and the canvas say of a page or tile drawn partly (tasks 13.4d, 29.6). -/
def partialText : String := "page drawn partly: render work limit reached"

/-- A file name or path as shown in the identity line: controls and bidi overrides
(`Links.unsafeChar`, which could reorder or hide the surrounding text) become spaces. -/
def identityClean (t : String) : String :=
  t.map fun c => if Links.unsafeChar c then ' ' else c

/-- **The trusted identity line** (task 12.5, Plan.md §6 Phase 12 "Honest UI for
degraded/hidden content"): which application shows which file — the file name and its path,
never anything the document says about itself (no `/Title`). -/
def identityLine (path : Option String) : String :=
  match path with
  | none => s!"{Menu.appName}: no document"
  | some p =>
    s!"{Menu.appName} is showing {identityClean (baseName p)} ({identityClean p}) - this line \
      is drawn by {Menu.appName}, never by the document"

#guard identityLine none == "LeanPDF: no document"
#guard identityLine (some "/a/b.pdf") == "LeanPDF is showing b.pdf (/a/b.pdf) - this line \
  is drawn by LeanPDF, never by the document"
#guard identityLine (some "/d/x\u202Eftp.pdf") == "LeanPDF is showing x ftp.pdf (/d/x ftp.pdf) - \
  this line is drawn by LeanPDF, never by the document"

/-- The status note while the document's preferences hide parts of the window. -/
def hiddenNote : String := "the document hides parts of the window (Escape shows them)"

/-- The status note while the document is shown in full screen. -/
def fullScreenNote : String := "full screen (Escape leaves)"

/-- The status-line note while the viewer runs under x64 emulation on ARM64 (`Op.x64Emulated`,
ledger Decisions 2026-12-15 (21.5b)). -/
def emulationNote : String :=
  "x64 emulation on ARM64: the document worker runs without its dynamic-code protection"

/-- The title of the startup warning under x64 emulation (`emulationWarning`). -/
def emulationTitle : String := "Weaker protection under x64 emulation"

/-- The startup warning under x64 emulation on ARM64 (ledger Decisions 2026-12-15 (21.5b)):
what still holds, the one protection that is off, what that costs, and the alternative. -/
def emulationWarning : String :=
  "LeanPDF is an x64 program running under emulation on an ARM64 PC.\n\n" ++
  "Still in force: the document worker that reads each PDF runs in an AppContainer with no " ++
  "capabilities and in a job object with memory and CPU limits. It cannot read or write your " ++
  "files, use the network, start programs or open other processes.\n\n" ++
  "Turned off: the worker cannot be forbidden to create executable code at run time, because " ++
  "Windows' x64 emulator needs to. A memory-safety bug in the worker's native code (its image " ++
  "decoders) would be easier to turn into running an attacker's code inside the worker. It " ++
  "would still be confined as above.\n\n" ++
  "On an x86_64 Windows PC this protection stays on. For documents you do not trust, prefer one."

/-- Display text from the worker (outline titles, names): unsafe characters
(`Links.unsafeChar`: controls, bidi overrides) as spaces, at most `Links.maxTitle` characters,
as `Links.textString` does for the titles read in this process. -/
def safeText (s : String) : String :=
  String.ofList ((s.toList.take Links.maxTitle).map fun c => if Links.unsafeChar c then ' ' else c)

/-- What activating an outline item of the worker does (as `Links.actionOf`; a URI is shown
percent-encoded by `Links.uriText` of its bytes, `Links.wireUriText`, as for a link). -/
def actionOfTarget : Worker.Protocol.Target → Links.Action
  | .none => .none
  | .page i f => let (l, t) := Links.fitPos f; .goto ⟨i, l, t⟩
  | .danglingDest _ => .badPage
  | .unresolved n => .unresolved (safeText n)
  | .uri u => .uri (Links.wireUriText u)
  | .action k => if k == "URI" then .other "URI (no address)" else .other (Links.uriText k.toUTF8.toList)

/-- An outline item of the worker as an outline entry (as `Links.outlineEntries`). -/
def entryOfItem (it : Worker.Protocol.OutlineItem) : Links.Entry :=
  { title := safeText it.title, depth := it.depth,
    isOpen := match it.count with | some c => decide (0 < c) | none => false,
    action := actionOfTarget it.target }

/-- **The outline of the worker's reply** (task 29.9): its entries, or the note `outline
unavailable: …`. The outline is never read in this process after a worker failure. `none` for a
cancelled request (another document). -/
def outlineOfReply : Worker.Reply → Option (Except String (Array Links.Entry))
  | .response (.outline items) _ => some (.ok (Links.clampDepths 0 (items.map entryOfItem)).toArray)
  | .response (.error _ m) _ => some (.error s!"outline unavailable: {m}")
  | .response _ _ =>
    some (.error "outline unavailable: the document worker answered with another message")
  | .failed .timeout => some (.error "outline unavailable: the document took too long")
  | .failed e => some (.error s!"outline unavailable: the document worker stopped: {failText e}")
  | .cancelled => none

#guard (outlineOfReply (.response (.outline []) 0)).any (·.toBool)
#guard match outlineOfReply (.failed .timeout) with
  | some (.error m) => m == "outline unavailable: the document took too long" | _ => false

/-- The names of a listed attachment made safe to show and to propose as a file name again (as
`safeText`): an honest worker's entry is already clean (`Core.Doc.Attachments.entryOf`). -/
def cleanAttachment (a : Core.Doc.Attachments.Attachment) : Core.Doc.Attachments.Attachment :=
  let clean (m : Nat) (t : String) : String := String.ofList (Core.Doc.Attachments.clean m t.toList)
  { a with name := clean Core.Doc.Attachments.maxNameChars a.name
           fileName := Core.Doc.Attachments.fileNameOf a.fileName
           desc := a.desc.map (clean Core.Doc.Attachments.maxDescChars)
           mime := a.mime.map (clean 100), created := a.created.map (clean 100)
           modified := a.modified.map (clean 100) }

#guard (cleanAttachment { name := "a\nb", fileName := "../x:y.txt" }).fileName == "x_y.txt" &&
  (cleanAttachment { name := "a\nb", fileName := "f" }).name == "a b"

end LeanPdf.Shell.App.Viewer
