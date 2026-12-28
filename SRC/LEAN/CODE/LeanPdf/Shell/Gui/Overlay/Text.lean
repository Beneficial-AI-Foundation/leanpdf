import LeanPdf.Shell.Gui.Model
import LeanPdf.Shell.Gui.Canvas.Pictures
import LeanPdf.Shell.App.Words

/-!
# The overlay: text and links from the worker (task 30.12a)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The answers become what the Tk viewer makes
of them (`Viewer.indexOfReply`, `Viewer.linkOfWire`; that file needs Tk, so they are written again here).
Strings of the document are made harmless here and nowhere later: an address and the name of an action are
printable ASCII (`plain_ascii`), other names go through `Viewer.safeText`.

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

/-- A link of the worker in a document of `n` pages, as `Viewer.linkOfWire`. -/
def linkOf (n : Nat) (l : Worker.Protocol.ViewLink) : Links.Link :=
  { box := l.box
    action := match l.action with
      | .goto page left top => if page < n then .goto ⟨page, left, top⟩ else .badPage
      | .uri u => .uri (plain 0x21 u)
      | .badPage => .badPage
      | .unresolved name => .unresolved (Viewer.safeText name)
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

/-- What the rectangle covers may contain the point `(x, y)`, given as the whole numbers around it. -/
def Quad.may (q : Quad) (x x' y y' : Int) : Bool := q.x0 ≤ x && x' ≤ q.x1 && q.y0 ≤ y && y' ≤ q.y1

/-- **Whether a point is in one of the boxes.** A page has thousands and every frame asks, so whole numbers
decide first. -/
def within (boxes : Array (Quad × Raster.Geom.Box)) (p : Raster.Geom.Pt) : Bool :=
  let (x, x', y, y') := ((p.x * 1024).floor, (p.x * 1024).ceil, (p.y * 1024).floor, (p.y * 1024).ceil)
  boxes.any fun (q, b) => q.may x x' y y' && Links.Box.contains b p

/-- The rectangle of a box may contain every point of the box. -/
theorem may_of_contains {b : Raster.Geom.Box} {p : Raster.Geom.Pt} (h : Links.Box.contains b p) :
    (quadOf b).may (p.x * 1024).floor (p.x * 1024).ceil (p.y * 1024).floor (p.y * 1024).ceil := by
  have ⟨h0, h1, h2, h3⟩ := of_decide_eq_true h
  have up {a b : Rat} (h : a ≤ b) : a * 1024 ≤ b * 1024 := Rat.mul_le_mul_of_nonneg_right h (by decide)
  have ceil_mono {a b : Rat} (h : a ≤ b) : a.ceil ≤ b.ceil := Rat.ceil_le_iff.mpr (Rat.le_trans h Rat.le_ceil)
  simp only [Quad.may, quadOf, Bool.and_eq_true]
  exact ⟨⟨⟨decide_eq_true (Rat.floor_monotone (up h0)), decide_eq_true (ceil_mono (up h1))⟩,
    decide_eq_true (Rat.floor_monotone (up h2))⟩, decide_eq_true (ceil_mono (up h3))⟩

/-- **`within` is exact**: it says what looking into each box says. -/
theorem within_eq (boxes : Array Raster.Geom.Box) (p : Raster.Geom.Pt) :
    within (boxes.map fun b => (quadOf b, b)) p = boxes.any (Links.Box.contains · p) := by
  simp only [within, Array.any_map]
  congr 1
  funext b
  cases h : Links.Box.contains b p
  · simp [h]
  · simp [h, may_of_contains h]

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

/-- The pause after which pages rest in view, 150 ms. While they scroll nothing is asked for: the answers would
be in the way of the frames. -/
def restNs : Nat := 150000000

/-- The active tool tells text and links from the rest of a page: with the others a press does the same
everywhere. -/
def tells (s : State) : Bool :=
  match Toolbar.Mode.of s.edit.ui with
  | .select | .highlight => true
  | .text | .draw => false

/-- The pages in view whose text or links are neither there nor asked for. The shape of the pointer needs them,
and that is told to no program in advance: moves without a button do not reach one (need N2). -/
def Part.lacking (o : Part) (s : State) : List Nat :=
  if !tells s then [] else s.canvas.inView.filter fun p => p < o.texts.size &&
    ((o.text p).isNone && !s.work.pending.any (·.want == .text s.gen p) ||
      (o.links[p]?.join).isNone && !s.work.pending.any (·.want == .links s.gen p))

/-- **Texts or links of the pages in view are missing** and nobody waits for the pages to rest. Asked at the end
of every turn. -/
def lacks (s : State) : Bool :=
  let o := s.overlay
  o.looking.isNone && (o.lacking s).any fun p => !(o.looked.1 == s.gen && o.looked.2.contains p)

/-- Starts the timer. -/
def look (s : State) (o : Part) : Step Part :=
  if o.looking.isSome then .same o
  else { part := { o with looking := some (s.canvas.left, s.canvas.top) }, cmds := [.after restNs (.overlay .rested)] }

/-- The timer: if the pages rest and their pictures are there, their texts and links are asked for; else it
starts again at the end of the turn. They are less urgent than any picture that will be seen soon. -/
def rested (s : State) (o : Part) : Step Part :=
  let still := o.looking == some (s.canvas.left, s.canvas.top) && s.canvas.sharp
  let o := { o with looking := none }
  let ps := o.lacking s
  if !still || ps.isEmpty then .same o
  else
    let ask (there : Bool) (w : Want) : List Gui.Msg :=
      if there || s.work.pending.any (·.want == w) then [] else [.work (.ask w 2)]
    { part := { o with looked := (s.gen, ps) }
      send := ps.flatMap fun p => ask (o.text p).isSome (.text s.gen p) ++ ask (o.links[p]?.join).isSome (.links s.gen p) }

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
  (missing (o.all.toList ++ pressed) ++ selected ++ missing searched).map (·, 1) ++
    if o.query.isEmpty then [] else (missing (pictured s)).map (·, 2)

/-- **Something still waits for the answer to this request** of priority `prio`: the pages in view, for the shape of the
pointer; a drag, a selection, a click; a search, and the hits on the pages that can be in view. The pages that a search
has read ahead (priority 1) stay wanted as long as its query is shown, because the next hit may be on them. -/
def Part.awaits (o : Part) (s : State) (w : Want) (prio : Nat) : Bool :=
  match w with
  | .text gen p => gen == s.gen && (s.canvas.inView.contains p || o.all == some p ||
      o.press.any (fun d => d.start.page == p || d.stop.page == p) ||
      o.sel.any (fun sel => sel.first.page ≤ p && p ≤ sel.last.page) ||
      o.search.any (·.asked.contains p) || !o.query.isEmpty && (prio ≤ 1 || (pictured s).contains p))
  | .links gen p => gen == s.gen && (s.canvas.inView.contains p || o.click.any (·.page == p))
  | _ => true

/-- The requests for texts and links that nobody waits for any more. The worker does one thing at a time, so a text that
takes long would hold up the pages the reader goes on to: each would end the worker, and the text would begin again. Asked
at the end of every turn. -/
def spare (s : State) : List Want :=
  (s.work.pending.filter fun p => !s.overlay.awaits s p.want p.prio).map (·.want)

/-- Drops them (task 30.55). When the page rests in view again they are asked for again. -/
def leave (s : State) (o : Part) : Step Part :=
  let gone := spare s
  let left (p : Nat) : Bool := gone.contains (.text s.gen p) || gone.contains (.links s.gen p)
  { part := { o with looked := (o.looked.1, o.looked.2.filter (!left ·)) }
    send := gone.map fun w => .work (.drop w) }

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
