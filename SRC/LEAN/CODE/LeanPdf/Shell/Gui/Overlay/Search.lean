import LeanPdf.Shell.Gui.Overlay.Text

/-!
# The overlay: finding text (task 30.12a)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The order of the pages, the next hit, the wrap
and the words are those of the Tk viewer (`Viewer.nextHit`, `Viewer.find`), all from `App/Select.lean`:
`searchStep`, `searchPages`, `hitStatus`. Upper and lower case are the same, as there (`Select.normQuery`).

The Tk viewer waits in a loop until a page's text is there. A program cannot wait: `advance` goes on from
what is there whenever a text arrives, and has `ahead` pages under way. One search asks for at most as many
pages, and lasts at most as long, as `Budget.ceilings` say; then it says so, and the next one goes on.
New here: the search goes along while the user types, from the page where he began.
-/

namespace LeanPdf.Shell.Gui.Overlay

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- How many hits each page has, as far as known. -/
def Part.numbers (o : Part) (n : Nat) : Array (Option Nat) :=
  (Array.range n).map fun p => (o.counts[p]?.join).map (·.count)

/-- The query as it is shown. -/
def Part.quoted (o : Part) : String := s!"\"{String.ofList o.query.toList}\""

/-- The search is over, with this to say. -/
def ended (o : Part) (note : String) : Step Part := .say { o with search := none, findNote := note } note

/-- What a search says that has used up its allowance. The pages whose text was there already count too. -/
def stopped (o : Part) : Step Part :=
  let read := (o.counts.filter (·.isSome)).size
  ended o s!"{o.quoted}: not found in the {read} pages searched so far (this search's work allowance is used \
    up); search again to go on"

/-- The box of hit `k` on page `p`, page space. -/
def Part.hitBox (o : Part) (p k : Nat) : Option Raster.Geom.Box :=
  match o.text p with
  | some (.ok ix) => do
    let (a, b) ← (ix.hits o.query)[k]?
    let first :: rest := Select.rangeBoxes ix.cells a b | none
    return rest.foldl Select.Box.union first
  | _ => none

/-- The next pages to ask for, as many as may be under way: page `p` first, then in the order of the
search. -/
def Search.reach (f : Search) (o : Part) (n p : Nat) : Search :=
  let open' := (f.asked.filter fun q => (o.text q).isNone).length
  let next := (p :: Select.searchPages n f.origin f.forward).filter fun q =>
    (o.text q).isNone && !f.asked.contains q
  (next.eraseDups.take (ahead - open')).foldl (init := f) fun f q =>
    match f.allow.spend 0 with
    | some allow => { f with allow, asked := q :: f.asked }
    | none => f

/-- Most pages that a search looks at in one turn; then the window gets a turn. -/
def looks : Nat := 16

/-- **The search goes on**: to the next hit, or until a text is missing. -/
def advance (s : State) : Nat → Part → Step Part
  | 0, o => { part := o, cmds := [.after 0 (.overlay .search)] }
  | turns + 1, o => match o.search with
    | none => .same o
    | some f =>
      let n := s.pages.size
      match Select.searchStep (o.numbers n) f.origin f.cur f.forward with
      | .need p =>
        if (o.text p).isSome then
          let t := o.look p
          -- A page that has been looked at has its number, unless there is no query.
          if (t.counts[p]?.join).isSome then advance s turns t else .same { o with search := none }
        else
          let f := f.reach o n p
          if f.asked.contains p then .same { o with search := some f } else stopped o
      | .hit p k c wrapped =>
        let note := Select.hitStatus (String.ofList o.query.toList) (o.numbers n) p k c wrapped
        let r := ended { o with hit := some (p, k), findFrom := if f.typed then o.findFrom else p } note
        { r with send := ((o.hitBox p k).map fun b => .canvas (.reveal p b)).toList ++ r.send }
      | .none => ended { o with hit := none } s!"{o.quoted}: not found"

/-- Begins a search from page `origin`. -/
def seek (s : State) (o : Part) (origin : Nat) (cur : Option Nat) (forward : Bool)
    (typed : Bool := false) : Step Part :=
  let serial := o.searches
  let r := advance s looks { o with
    findNote := "", searches := serial + 1
    search := some { serial, forward, typed, origin, cur, allow := .start Budget.ceilings 0 } }
  if r.part.search.isNone then r
  else { r with cmds := .after (Budget.ceilings.searchMs * 1000000) (.overlay (.searchOver serial)) :: r.cmds }

/-- Without a query nothing is marked. -/
def Part.unsought (o : Part) : Part :=
  { o with query := #[], hit := none, findNote := "", counts := #[], search := none }

/-- The query is that of the field from now on. -/
def Part.asks (o : Part) : Part :=
  let q := Select.normQuery o.findText
  if q == o.query then o else { o.unsought with query := q }

/-- The next or the previous hit, from the current page, as in the Tk viewer. -/
def seekNext (s : State) (o : Part) (forward : Bool) : Step Part :=
  let o := o.asks
  if s.pages.isEmpty then .same o
  else if o.query.isEmpty then .say o "search: empty query"
  else
    let page := s.canvas.page
    seek s o page (o.hit.bind fun (p, k) => if p == page then some k else none) forward

/-- A message of the find bar. -/
def find (s : State) (o : Part) : Find → Step Part
  | .start =>
    if s.pages.isEmpty then .same o
    else { part := { o with findOpen := true, findFrom := if o.findOpen then o.findFrom else s.canvas.page }
           send := [.opening .find, .chrome (.typeIn .find)] }
  | .edit text =>
    let t := { o with findText := Chrome.kept text }.asks
    let r : Step Part := if t.query.isEmpty || s.pages.isEmpty then .same t
      else if t.query == o.query then .same t
      else seek s t t.findFrom none true (typed := true)
    { r with send := ((Chrome.cutNote text).toList.map fun note => .chrome (.status note)) ++ r.send }
  | .next => seekNext s o true
  | .prev => seekNext s o false
  | .stop => .same { o.unsought with findOpen := false }

/-- The time of search `serial` is over. -/
def overdue (o : Part) (serial : Nat) : Step Part :=
  match o.search with
  | some f => if f.serial == serial then stopped o else .same o
  | none => .same o

end LeanPdf.Shell.Gui.Overlay
