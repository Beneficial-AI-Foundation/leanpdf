import LeanPdf.Shell.Gui.Base
import LeanPdf.Shell.Gui.Fx

/-!
# Requests to the worker: their part of the state and their messages (tasks 30.10b, 30.14)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §7 and §8. Pure data; `Gui/Work.lean` has the
hooks. Only row 30.14 edits this file, except that a row that needs another kind of answer adds a
constructor to `Want`, its line in `Want.gen` and `Want.request`, and its line in `Gui.answer`.

An area never sees a serial number. It says what it wants (`Want`) and how urgently; this area numbers
the request, sees to it that the answer is fetched, and gives the answer to the area that wants it (`Gui.answer`). An answer
whose number is not open any more is dropped here, so no area can receive one.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- **What an area wants from the worker.** The same want is asked for only once at a time. `gen` is
`State.gen` of the moment: a want of another generation is dropped. -/
inductive Want where
  /-- The facts of document `serial` (`Files.Part.serial`). For the files. -/
  | facts (serial : Nat)
  /-- A page image. For the canvas. -/
  | page (k : View.Key)
  /-- A tile of a large page. For the canvas. -/
  | tile (k : View.Key) (t : View.Tile)
  /-- A thumbnail. For the side bar. -/
  | thumbnail (k : View.Key)
  /-- The outline. For the side bar. -/
  | outline (gen : Nat)
  /-- The bytes of an attachment, for its size only. For the side bar. -/
  | attachmentSize (gen row : Nat)
  /-- The text index of a page. For the overlay. -/
  | text (gen page : Nat)
  /-- The links of a page. For the overlay. -/
  | links (gen page : Nat)
  /-- What the fonts of a page miss. For the chrome. -/
  | fonts (gen page : Nat)
  /-- The bytes of an attachment, to save them. For the files. -/
  | attachment (gen row : Nat)
  /-- A step of a save (`saveBuild`, `strictCheck`). For the files. -/
  | save (req : Worker.Protocol.Request)
  /-- The preview of edited saved marks. For the marks. -/
  | preview (gen : Nat) (req : Worker.Protocol.Request)
  deriving DecidableEq

/-- The generation a want belongs to; `none`: it does not depend on it. -/
def Want.gen : Want → Option Nat
  | .page k | .tile k _ | .thumbnail k => some k.gen
  | .outline g | .attachmentSize g _ | .text g _ | .links g _ | .fonts g _ | .attachment g _
  | .preview g _ => some g
  | .facts _ | .save _ => none

/-- The request for a want, with the layers `oc` that are shown. -/
def Want.request (oc : Option Doc.OptionalContent.State) : Want → Worker.Protocol.Request
  | .facts _ => .docFacts
  | .page k | .thumbnail k => .render k.page k.zoom (Worker.rotationToNat k.rot) oc
  | .tile k t => .renderRegion k.page k.zoom (Worker.rotationToNat k.rot) oc t.x t.y t.w t.h
  | .outline _ => .outline
  | .attachmentSize _ row | .attachment _ row => .attachment row
  | .text _ p => .pageIndex p oc
  | .links _ p => .viewLinks p
  | .fonts _ p => .pageInfo p
  | .save req | .preview _ req => req

/-- Whether the want is drawn from the preview's bytes while there is a preview. -/
def Want.drawn : Want → Bool
  | .page _ | .tile .. | .thumbnail _ => true
  | _ => false

/-- The number of the request for the facts of the first document (`State.initial`). -/
def factsSerial : Nat := 0

/-- The number of the request for its outline. The session sends it as soon as the facts are there and gives both answers
together, so the document is laid out and drawn once, with its side bar (`Session.withOutline`, task 30.56). -/
def outlineSerial : Nat := 1

namespace Work

/-- The messages about requests. -/
inductive Msg where
  /-- An area wants this; 0 is the most urgent. If it is asked for already, only a more urgent `prio`
  changes something. -/
  | ask (w : Want) (prio : Nat)
  /-- An area does not want this any more. -/
  | drop (w : Want)
  /-- The document that later requests are about: its number and bytes. -/
  | document (source : Source) (doc : Option (Nat × ByteArray))
  /-- The timer of `Route.timer` or `Route.late`. -/
  | tick
  /-- Answers of the worker, and why it was replaced; `WorkFx.watch` is over (`Route.late`). -/
  | news (stopped : Option String) (replies : List (Nat × Answer))
  /-- Request `serial` has no answer yet: only held by a task of `Route.task`, never delivered. -/
  | waiting (serial : Nat)
  /-- Answers of the worker. -/
  | answers (replies : List (Nat × Answer))
  /-- A worker was found dead and replaced; why it stopped. -/
  | stopped (why : String)

/-- A request without an answer. -/
structure Pending where
  /-- Its number. -/
  serial : Nat
  /-- What is wanted. -/
  want : Want
  /-- How urgent it is. -/
  prio : Nat
  /-- Its reservation in `Part.pool`. -/
  ticket : Option Budget.Ticket := none

/-- **The part of the state that belongs to the requests.** -/
structure Part where
  /-- Requests without an answer, oldest first. -/
  pending : List Pending := []
  /-- The next number. -/
  next : Nat := 0
  /-- A timer of `Route.timer` or `Route.late` runs. -/
  ticking : Bool := false
  /-- `WorkFx.watch` is under way (`Route.late`). -/
  watching : Bool := false
  /-- The memory reserved for the answers under way. -/
  pool : Budget.Pool := Budget.Pool.empty Budget.ceilings.poolBytes
  /-- Why the last worker stopped, or another note about the worker; empty: nothing to say. -/
  note : String := ""

end Work

end LeanPdf.Shell.Gui
