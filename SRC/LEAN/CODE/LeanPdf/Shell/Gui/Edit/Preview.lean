import LeanPdf.Shell.Gui.Edit.Words
import LeanPdf.Shell.Gui.Chrome.Words
import LeanPdf.Api

/-!
# Marks: showing the edits of marks that are in the file (task 30.12b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8; Plan.md §6 Phase 9 (task 9.5g). Pure. The renderer draws
the marks that the file has. If one of them is changed or deleted, the document worker makes the document with
these edits (`Request.preview`), and a second session draws the pages from it (`Source.preview`); text and links
go on coming from the first. When no such edit is left the pages come from the document again.
-/

namespace LeanPdf.Shell.Gui.Edit

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- The date in the preview's annotations, which nobody sees: no operation of `Shell/Effect.lean` gives the
date without Tk (`FileFx.date`), and the pages do not show it. -/
def previewDate : String := Save.pdfDate 0

/-- The previews that are asked for. -/
def previewWants (s : State) : List Want := s.work.pending.filterMap fun p => match p.want with
  | .preview .. => some p.want
  | _ => none

/-- The pages are drawn from something else now. The generation changes with it, and the status line would drop
what it says (`Chrome.stand`), such as "note deleted"; so it is said again. -/
def drawnAnew (s : State) : List Gui.Msg :=
  let c := s.chrome
  .notice .preview :: if c.statusFor == Chrome.stand s && !c.status.isEmpty then [.chrome (.status c.status)] else []

/-- **Asks for the preview that the marks need**, unless it is shown or asked for already; a request for an older
one is dropped. Without edited saved marks the pages are drawn from the document again. -/
def seekPreview (s : State) (e : Part) : Step Part :=
  let need := edited e.marks
  let drops := (previewWants s).map fun w => Gui.Msg.work (.drop w)
  if need.none then
    let e' := { e with asked := none, shown := {}, preview := none }
    if e.preview.isNone then { part := e', send := drops }
    else { part := e', send := drops ++ .work (.document .preview none) :: drawnAnew s }
  else if e.asked.any (·.same need) || e.asked.isNone && e.preview.isSome && e.shown.same need then .same e
  else
    { part := { e with asked := some need }
      send := drops ++ [.work (.ask (.preview s.gen (.preview (.ofStore e.marks) previewDate)) 0)] }

/-- The worker's answer: the document's bytes with the update after them. What cannot be shown is said, and the
pages stay as they are. An answer of another generation or without a document changes nothing. -/
def takePreview (s : State) (e : Part) (gen : Nat) (a : Answer) : Step Part :=
  match s.files.doc, e.asked with
  | some doc, some need =>
    if gen != s.gen then .same e
    else
      let e := { e with asked := none }
      match a.get fun | .preview u => some u | _ => none with
      | .error none => .same e
      | .error (some why) => .say e (previewRefusal why)
      | .ok none =>
        if e.preview.isNone then .same e
        else { part := { e with preview := none, shown := {} }
               send := .work (.document .preview none) :: drawnAnew s }
      | .ok (some update) =>
        -- The worker takes no larger document.
        if doc.bytes.size + update.size > ({} : Limits).maxInputBytes then
          .say e (previewRefusal (Api.pdfOpenMessage (.limitExceeded .inputBytes)))
        else
          let bytes := doc.bytes ++ update
          let serial := e.previews + 1
          { part := { e with previews := serial, preview := some { serial, bytes }, shown := need }
            send := .work (.document .preview (some (serial, bytes))) :: drawnAnew s }
  | _, _ => .same e

end LeanPdf.Shell.Gui.Edit
