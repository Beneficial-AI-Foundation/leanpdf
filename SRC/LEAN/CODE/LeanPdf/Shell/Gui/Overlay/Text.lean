import LeanPdf.Shell.Gui.Model
import LeanPdf.Shell.Gui.Canvas.Layout

/-!
# The overlay: text and links from the worker (task 30.12a)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The answers become what the Tk viewer makes
of them (`Viewer.indexOfReply`, `Viewer.linkOfWire`; that file needs Tk, so they are written again here).
Strings of the document are made harmless here and nowhere later: an address and the name of an action are
printable ASCII (`plain_ascii`), other names go through `Links.unsafeChar`.

`settle` is the end of every change: it says which texts and links are needed and not there.
-/

namespace LeanPdf.Shell.Gui.Overlay

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-! ### What the worker sends -/

/-- Whether all characters are printable ASCII from `lo` on. -/
def isPlain (lo : Nat) (u : String) : Bool := u.toList.all fun c => lo ≤ c.toNat && c.toNat ≤ 0x7E

/-- A string that must be printable ASCII (from `lo` on: 0x21 for an address, 0x20 for a name), as
`Viewer.asciiOr`: kept if it is, else encoded again, so that a broken worker cannot put control or
direction characters into the window. -/
def plain (lo : Nat) (u : String) : String :=
  if isPlain lo u then u else Links.uriText u.toUTF8.toList

/-- **What is shown of an address is printable ASCII**, whatever the document or the worker says. -/
theorem plain_ascii {lo : Nat} (h : lo ≤ 0x21) (u : String) :
    ∀ c ∈ (plain lo u).toList, lo ≤ c.toNat ∧ c.toNat ≤ 0x7E := by
  unfold plain
  split
  · rename_i ok
    simpa [isPlain] using ok
  · intro c hc
    have := Links.uriText_ascii _ c hc
    omega

/-- A name of the document for one line, as `Viewer.safeText`. -/
def safe (s : String) : String :=
  String.ofList ((s.toList.take Links.maxTitle).map fun c => if Links.unsafeChar c then ' ' else c)

/-- A link of the worker in a document of `n` pages, as `Viewer.linkOfWire`. -/
def linkOf (n : Nat) (l : Worker.Protocol.ViewLink) : Links.Link :=
  { box := l.box
    action := match l.action with
      | .goto page left top => if page < n then .goto ⟨page, left, top⟩ else .badPage
      | .uri u => .uri (plain 0x21 u)
      | .badPage => .badPage
      | .unresolved name => .unresolved (safe name)
      | .other kind => .other (plain 0x20 kind)
      | .none => .none }

/-- The text index in an answer, as `Viewer.indexOfReply`; `none`: the request was cancelled. -/
def indexOf (a : Answer) : Option (Except String Select.PageIndex) :=
  match a.get fun | .pageIndex cells dirs hidden => some (cells, dirs, hidden) | _ => none with
  | .error (some why) => some (.error why)
  | .error none => none
  | .ok (cells, dirs, hidden) =>
    if hidden.length != cells.length then some (.error "the worker sent a malformed text index")
    else some (.ok (.ofCells (cells.map fun c => { text := c.text, sep := c.sep, box := c.box, line := c.line }).toArray
      dirs.toArray hidden.toArray))

/-- The links in an answer; a page whose links could not be read has none. `none`: cancelled. -/
def linksOf (n : Nat) (a : Answer) : Option (Array Links.Link) :=
  match a.get fun | .viewLinks ls => some ls | _ => none with
  | .error none => none
  | .error (some _) => some #[]
  | .ok ls => some (ls.map (linkOf n)).toArray

/-! ### Rectangles -/

/-- A box of a page in 1/1024 of a point. It covers the box, and is less than that larger. -/
def quadOf (b : Raster.Geom.Box) : Quad :=
  ⟨(b.llx * 1024).floor, (b.lly * 1024).floor, (b.urx * 1024).ceil, (b.ury * 1024).ceil⟩

/-- The hits of `query` in a text index. -/
def foundIn (ix : Select.PageIndex) (query : Array Char) : Found :=
  let hits := ix.hits query
  { count := hits.size
    quads := .mk fun _ => hits.map fun (a, b) => ((Select.rangeBoxes ix.cells a b).map quadOf).toArray }

/-- Looks for the query on page `p`, if its text is there and it has not been looked at. -/
def Part.look (o : Part) (p : Nat) : Part :=
  if o.query.isEmpty || (o.counts[p]?.join).isSome then o
  else match o.text p with
    | none => o
    | some t =>
      let found := match t with
        | .ok ix => foundIn ix o.query
        | .error _ => { count := 0, quads := .pure #[] }
      let counts := if o.counts.size == o.texts.size then o.counts else Array.replicate o.texts.size none
      { o with counts := counts.setIfInBounds p (some found) }

/-- The bands of the selection, kept for the ranges that have not changed. -/
def Part.drawn (o : Part) : Part :=
  { o with bands := o.ranges.map fun r =>
      match o.bands.find? (·.1 == r) with
      | some b => b
      | none =>
        let (p, a, b) := r
        (r, match o.text p with
          | some (.ok ix) => .mk fun _ => ((ix.bands a b).map quadOf).toArray
          | _ => .pure #[]) }

/-! ### What is needed -/

/-- The pages whose picture is there: they are in view, or can be without another request of the canvas. -/
def pictured (s : State) : List Nat :=
  (List.range s.canvas.images.size).filter fun p => (s.canvas.images[p]?.join).isSome || s.canvas.inView.contains p

/-- Most requests for texts at a time that one purpose makes. -/
def ahead : Nat := 8

/-- The pages whose text is needed, the most urgent first, with priorities. 1 at least: a request of
priority 0 may stop one that runs. -/
def Part.needs (o : Part) (s : State) : List (Nat × Nat) :=
  let missing (ps : List Nat) := ps.filter fun p => (o.text p).isNone && p < s.pages.size
  let pressed := match o.press with
    | some d => [d.start.page, d.stop.page]
    | none => []
  let selected := match o.sel with
    | some sel => (missing sel.pages).take ahead
    | none => []
  let searched := match o.search with
    | some f => f.asked
    | none => []
  (missing pressed ++ selected ++ missing searched).map (·, 1) ++
    if o.query.isEmpty then [] else (missing (pictured s)).map (·, 2)

/-- **The end of every change**: looks for the query on the pages that can be in view, and asks for the
texts and links that are needed. -/
def settle (s : State) (r : Step Part) : Step Part :=
  let o := r.part
  let o := if o.query.isEmpty then o else (pictured s).foldl Part.look o
  let ask (w : Want) (prio : Nat) : Option Gui.Msg :=
    if s.work.pending.any fun p => p.want == w && p.prio ≤ prio then none else some (.work (.ask w prio))
  let texts := ((o.needs s).eraseDups).filterMap fun (p, prio) => ask (.text s.gen p) prio
  let links := match o.click with
    | some c => if (o.links[c.page]?.join).isNone then (ask (.links s.gen c.page) 1).toList else []
    | none => []
  { r with part := o, send := r.send ++ texts ++ links }

end LeanPdf.Shell.Gui.Overlay
