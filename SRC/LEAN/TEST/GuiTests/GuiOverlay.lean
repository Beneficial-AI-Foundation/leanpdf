import GuiTests.Dispatch

/-!
# Selection, find and links in the lean-gtk viewer (task 30.12a)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure checks, run by the elaborator, and small
theorems: drags within a page, across pages, over columns and on turned pages; words and lines; copying;
texts that come late; the search; links and the question about an address. Seven pages of 612 × 792 points in
a window of 1200 × 960, with texts that the checks send as the worker does.
-/

namespace GuiTests.GuiOverlay

open LeanPdf LeanPdf.Core LeanPdf.Shell LeanPdf.Shell.Gui LeanPdf.Shell.App GuiTests.Dispatch

/-! ## Helpers -/

/-- Seven pages are open. -/
def seven : State := after start [replies [(factsSerial, said (.docFacts (facts 7)))]]

/-- The cells of lines of text: each with its left end and baseline, 6 points a character. -/
def cellsOf (lines : List (String × Int × Int)) : List Worker.Protocol.Cell :=
  lines.zipIdx.flatMap fun ((t, x, y), n) =>
    let chars := t.toList.zipIdx
    (chars.filter (·.1 != ' ')).map fun (c, i) =>
      { text := String.singleton c, line := n, box := ⟨x + 6 * i, y, x + 6 * i + 6, y + 10⟩
        sep := if i == 0 then (if n == 0 then "" else "\n") else if t.toList[i - 1]? == some ' ' then " " else "" }

/-- An answer with this text. -/
def textAnswer (lines : List (String × Int × Int)) : Answer :=
  let cells := cellsOf lines
  said (.pageIndex cells (lines.map fun _ => 0) (cells.map fun _ => false))

/-- The text of page `p` of the document. -/
def lines (p : Nat) : List (String × Int × Int) :=
  [(s!"page {p + 1} begins here", 72, 700), ("the cat and The Cat", 72, 680), ("last words", 72, 100)]

/-- All requests for texts and links are answered, until none is left. -/
def answered (links : Nat → List Worker.Protocol.ViewLink := fun _ => []) (n : Nat) (s : State) : State :=
  match n with
  | 0 => s
  | n + 1 =>
    let rs := s.work.pending.filterMap fun p => match p.want with
      | .text _ q => some (p.serial, textAnswer (lines q))
      | .links _ q => some (p.serial, said (.viewLinks (links q)))
      | _ => none
    if rs.isEmpty then s else answered links n (after s [replies rs])

/-- The point of the canvas that shows a point of a page. -/
def at' (s : State) (p : Nat) (x y : Int) : LeanGtk.Point :=
  match View.placeOf s.canvas.places p, s.canvas.boxOn s.pages p ⟨x, y, x, y⟩ with
  | some pl, some (u, v, _, _) => ⟨.ofPx (pl.x + u - s.canvas.left).floor, .ofPx (pl.y + v - s.canvas.top).floor⟩
  | _, _ => ⟨0, 0⟩

/-- A button's event at a point of the window, as lean-gtk reports it to the program. -/
def button (action : LeanGtk.PointerAction) (p : LeanGtk.Point) : Msg :=
  let e : LeanGtk.Event := { raw := .pointer { action, position := p } }
  match (LeanGtk.Activation.State.initial.observe e).2 with
  | some act => .gesture e act
  | none => .chrome (.status "no gesture")

/-- What a press at a point of the canvas sends: first the canvas, then the gesture. -/
def down (s : State) (p : LeanGtk.Point) : List Msg := [.canvas (.point p), button (.down 1) (s.onWindow p)]

/-- The release. -/
def up (s : State) (p : LeanGtk.Point) : List Msg := [button (.up 1) (s.onWindow p)]

/-- Presses at `a`, moves to `b`, releases there. -/
def drag (s : State) (a b : LeanGtk.Point) : State :=
  after s (down s a ++ [.canvas (.point b), .overlay .follow] ++ up s b)

/-- `n` clicks at a point, fast. -/
def clicks (s : State) (n : Nat) (p : LeanGtk.Point) : State :=
  after s ((List.range n).flatMap fun _ => down s p ++ up s p)

/-- The texts that a turn writes to the clipboard. -/
def copied (cmds : List Cmd) : List String := cmds.filterMap fun
  | .clipboardWrite _ t => some t
  | _ => none

/-- Control and C as a key with its activation. -/
def ctrlC : Msg := (gesture (.character 'c') { control := true }).getD (.chrome (.status "no gesture"))

/-! ## Selecting -/

/-- From "begins" to "cat" on the first page. -/
def dragged : State := answered (n := 9) (s := drag seven (at' seven 0 (72 + 45) 705) (at' seven 0 (72 + 39) 685))

-- The text was not there during the drag: the selection comes with it, and the user is told.
#guard dragged.overlay.selected == "begins here\nthe cat" && dragged.overlay.press.isNone &&
  dragged.chrome.status == "page 1: selected 19 characters (Ctrl+C copies)"
-- With the text there, it is the same.
#guard (drag dragged (at' seven 0 (72 + 45) 705) (at' seven 0 (72 + 39) 685)).overlay.sel == dragged.overlay.sel
-- Backwards too.
#guard (drag dragged (at' seven 0 (72 + 39) 685) (at' seven 0 (72 + 45) 705)).overlay.sel == dragged.overlay.sel
-- Copy takes the text of the selection, with the activation of the key.
#guard
  let (s, cmds) := update ctrlC dragged
  copied cmds == ["begins here\nthe cat"] && s.chrome.status == "copied 19 characters"
-- Without the activation, or without a selection, the user is told why nothing was copied.
#guard
  let (s, cmds) := update (.overlay (.copy none)) dragged
  let (t, cmds') := update (.overlay (.copy none)) seven
  cmds.isEmpty && cmds'.isEmpty && s.chrome.status == "copying needs a key or a button" &&
    t.chrome.status.startsWith "nothing selected"
-- Ctrl+C too says why, but not without a document.
#guard (after seven [ctrlC]).chrome.status.startsWith "nothing selected" &&
  !(after seven [.command .close, ctrlC]).chrome.status.startsWith "nothing selected"
-- A click clears the selection; so does Escape.
#guard (clicks dragged 1 (at' seven 0 300 400)).overlay.sel == none &&
  (after dragged [press .escape]).overlay.sel == none
-- A press on the scrollbar neither clears a selection nor starts one.
#guard
  let bar : LeanGtk.Point := ⟨1193, 700⟩
  let s := after dragged (down dragged bar)
  s.overlay.sel == dragged.overlay.sel && s.overlay.press.isNone && s.canvas.held != some .pages
-- The other buttons leave it alone.
#guard (after dragged [button (.down 3) ⟨600, 400⟩]).overlay.sel == dragged.overlay.sel

-- Two clicks take the word, three the line; the next one begins again.
#guard
  let p := at' seven 0 (72 + 27) 685
  let of' (n : Nat) := (clicks dragged n p).overlay.selected
  of' 1 == "" && of' 2 == "cat" && of' 3 == "the cat and The Cat" && of' 4 == ""
-- A slow second click is a click.
#guard
  let p := at' seven 0 (72 + 27) 685
  let s := clicks dragged 1 p
  (clicks (after s [.pauseOver s.clicks.serial]) 1 p).overlay.selected == "" &&
    -- The timer of an earlier press does not break a double click.
    (clicks (after s [.pauseOver (s.clicks.serial - 1)]) 1 p).overlay.selected == "cat"
-- A drag after two clicks goes on by whole words.
#guard
  let a := at' seven 0 (72 + 27) 685
  let b := at' seven 0 (72 + 75) 685
  (after dragged (down seven a ++ up seven a ++ down seven a ++ [.canvas (.point b), .overlay .follow] ++
    up seven b)).overlay.selected == "cat and The"

/-- From the last line of the first page to the first line of the second: both in view. -/
def across : State :=
  let s := after seven [.canvas (.scroll 0 700), .canvas .step]
  answered (n := 9) (s := drag s (at' s 0 (72 + 33) 105) (at' s 1 (72 + 27) 705))

-- A selection goes over the edge of a page. The Tk viewer's ends there.
#guard across.overlay.selected == "words\n\npage" && across.overlay.ranges == [(0, 34, 38), (1, 0, 3)] &&
  across.chrome.status == "pages 1 to 2: selected 11 characters (Ctrl+C copies)"
-- Pages between are taken whole, and Copy waits for their text.
#guard
  let far : Overlay.Part := { across.overlay with sel := some ⟨⟨0, 4⟩, ⟨6, 3⟩⟩ }
  let s : State := { across with overlay := far }
  let (t, cmds) := update ctrlC s
  let u := answered (n := 9) (s := t)
  copied cmds == [] && t.chrome.status == "the page text is being read" &&
    (t.asked.filter fun (w, _) => match w with | .text .. => true | _ => false).length == 5 &&
    u.overlay.ranges.map (·.1) == List.range 7 &&
    (copied (update ctrlC u).2).map (·.length) == [u.overlay.selected.length] &&
    (u.overlay.bands.map fun (r, _) => r.1) == List.range 7

-- With the pointer below the canvas the pages move, and a timer goes on while the button is held.
#guard
  let a := at' seven 0 80 705
  let s := after dragged (down seven a ++ [.canvas (.point ⟨600, 1100⟩)])
  let t := after s [.canvas .step, .overlay .follow]
  let u := after t (up t ⟨600, 1100⟩ ++ [.canvas .step])
  0 < s.canvas.top && s.canvas.top < t.canvas.top && s.overlay.following &&
    !(after u [.overlay .follow]).overlay.following &&
    (after u [.overlay .follow, .canvas .step]).canvas.top == u.canvas.top
-- If the release is lost with the focus of the window, the drag ends with the next step.
#guard
  let a := at' seven 0 80 705
  let s := after dragged (down seven a ++ [.canvas (.point (at' seven 0 80 685)), .canvas .blurred, .overlay .follow])
  s.overlay.press.isNone && s.overlay.selected == "age 1 begins here\nth"

-- Select All takes the current page, now or when its text comes.
#guard
  let s := update (.command .selectAll) seven |>.1
  let t := answered (n := 9) (s := s)
  s.overlay.sel == none && s.chrome.status == "page 1: the text is being read" &&
    t.overlay.selected == "page 1 begins here\nthe cat and The Cat\nlast words" && t.overlay.all == none
-- A page without text says so.
#guard
  let s := (update (.command .selectAll) seven).1
  let serial := (s.work.pending.getLast?.map (·.serial)).getD 0
  let t := after s [replies [(serial, textAnswer [])]]
  let u := after s [replies [(serial, said (.error .pageFailed "broken"))]]
  t.overlay.sel == none && t.chrome.status == "page 1: no text" && u.chrome.status == "page 1: no text: broken"

-- Text that the page does not paint is selected and copied, and the user is told how much of it.
#guard
  let s := after seven [.work (.ask (.text seven.gen 0) 1)]
  let cells := cellsOf [("seen", 72, 700), ("ghost", 72, 680)]
  let t := after s [replies [((s.work.pending.getLast?.map (·.serial)).getD 0,
    said (.pageIndex cells [0, 0] ((List.range 9).map (4 ≤ ·))))], .command .selectAll]
  let (u, cmds) := update ctrlC t
  copied cmds == ["seen\nghost"] && u.chrome.status == Select.copyStatus 10 5

/-- Two columns: the reading order goes down the first one, whatever the order from left to right. -/
def columns : List (String × Int × Int) :=
  [("one", 72, 700), ("two", 72, 680), ("three", 320, 700), ("four", 320, 680)]

/-- The first page has two columns. -/
def twoColumns : State :=
  let s := after seven [.work (.ask (.text seven.gen 0) 1)]
  after s [replies [((s.work.pending.getLast?.map (·.serial)).getD 0, textAnswer columns)]]

-- A drag from the first column to the top of the second takes the rest of the first, not the line across.
#guard
  let s := drag twoColumns (at' seven 0 74 705) (at' seven 0 (320 + 27) 705)
  s.overlay.selected == "one\ntwo\nthree"

-- On a page that is turned, by the user or by the document, the same glyphs are selected, and the bands
-- are turned with them.
#guard
  let turned := after dragged [.canvas (.rotate true), .canvas (.go .first)]
  let own : State := match dragged.files.doc with
    | none => dragged
    | some d => after { dragged with files := { dragged.files with
        doc := some { d with pages := d.pages.map ({ · with rotate := .r270 }) } } } [.canvas (.resized (1200, 961))]
  [turned, own].all fun s =>
    let t := drag s (at' s 0 (72 + 45) 705) (at' s 0 (72 + 39) 685)
    let size (r : LeanGtk.IRect) := (r.x1 - r.x0, r.y1 - r.y0)
    t.overlay.sel == dragged.overlay.sel &&
      match t.overlay.bands, t.pages[0]?, t.canvas.zooms[0]? with
      | [(_, quads)], some g, some z =>
        let m := Raster.Geom.viewMatrix z (t.canvas.turn g) g.box
        quads.get.size == 2 && quads.get.all fun q =>
          let (w, h) := size ((Overlay.Placed.of m 5 7).rect true q)
          w < h
      | _, _, _ => false

-- The whole numbers of a frame are those of `Canvas.Part.boxOn`: outwards they are its floor and ceiling.
#guard [(Doc.Rotation.r0, 0), (.r90, 1), (.r180, 2), (.r270, 3)].all fun (r, n) =>
  let s : State := { seven with canvas := { seven.canvas with rot := r } }
  let b : Raster.Geom.Box := ⟨100 + n, 200, 133, 211⟩
  match s.canvas.boxOn s.pages 0 b, s.pages[0]?, s.canvas.zooms[0]? with
  | some (x0, y0, x1, y1), some g, some z =>
    let m := Raster.Geom.viewMatrix z (s.canvas.turn g) g.box
    (Overlay.Placed.of m 11 (-13)).rect true (Overlay.quadOf b) ==
        ⟨x0.floor + 11, y0.floor - 13, x1.ceil + 11, y1.ceil - 13⟩ &&
      (Overlay.Placed.of m 11 (-13)).rect false (Overlay.quadOf b) ==
        ⟨(x0 + 1 / 2).floor + 11, (y0 + 1 / 2).floor - 13, (x1 + 1 / 2).floor + 11, (y1 + 1 / 2).floor - 13⟩
  | _, _, _ => false

-- Something is drawn for a selection, and nothing without one.
#guard (Overlay.layer dragged 0 ⟨0, 0, 800, 1000⟩).length == 2 && (Overlay.layer seven 0 ⟨0, 0, 800, 1000⟩).isEmpty

/-- **Copy takes the text of the selection that is shown**: nothing else reaches the clipboard. -/
theorem copy_selected (s : State) (o : Overlay.Part) (act : Option LeanGtk.UserActivation) :
    ∀ c ∈ (Overlay.copy s o act).cmds, ∃ a, c = .clipboardWrite a o.selected := by
  intro c hc
  unfold Overlay.copy at hc
  split at hc
  · simp [Step.say] at hc
  · split at hc
    · simp [Step.say] at hc
    · split at hc
      · simp [Step.say] at hc
      · dsimp only at hc
        split at hc
        · simp [Step.say] at hc
        · simp at hc
          exact ⟨_, hc⟩

/-- **And that is the text of `Select.rangeText`** for the cells of a selection on one page. -/
theorem selected_one_page {o : Overlay.Part} {ix : Select.PageIndex} {p a b : Nat}
    (text : o.text p = some (.ok ix)) (some' : ix.cells.size ≠ 0) (sel : o.sel = some ⟨⟨p, a⟩, ⟨p, b⟩⟩) :
    o.selected = Select.rangeText ix.cells a b := by
  have cells : o.cells p = ix.cells := by simp [Overlay.Part.cells, text]
  have none' : ix.cells ≠ #[] := fun h => some' (by simp [h])
  have ranges : o.ranges = [(p, a, b)] := by
    simp [Overlay.Part.ranges, sel, Overlay.Selection.pages, cells, none']
  simp [Overlay.Part.selected, ranges, cells]

/-- **An answer for another document or other layers changes nothing.** -/
theorem stale_answer (a : Answer) (s : State) (gen p : Nat) (old : gen ≠ s.gen) :
    Overlay.answer (.text gen p) a s = .same s.overlay ∧ Overlay.answer (.links gen p) a s = .same s.overlay := by
  simp [Overlay.answer, old]

/-! ## With the window's bars -/

-- The canvas does not begin at the corner of the window, and a drag still selects what is under it.
#guard
  let s := after (State.initial {} first) [replies [(factsSerial, said (.docFacts (facts 7)))]]
  let t := answered (n := 9) (s := drag s (at' s 0 (72 + 45) 705) (at' s 0 (72 + 39) 685))
  s.corner.y != 0 && s.onWindow (s.onCanvas ⟨7, 9⟩) == ⟨7, 9⟩ && s.onCanvas s.corner == ⟨0, 0⟩ &&
    t.overlay.selected == "begins here\nthe cat" &&
    -- A press on a bar leaves it; a release there ends a drag that began on the pages.
    (after t [button (.down 1) ⟨600, 5⟩, button (.up 1) ⟨600, 5⟩]).overlay.sel == t.overlay.sel &&
    (after t (down t (at' s 0 80 705) ++ [.canvas (.point ⟨300, -40⟩), button (.up 1) ⟨300, 5⟩])).overlay.press.isNone

/-! ## Finding -/

/-- The find bar is open, and `q` was typed into it. -/
def seeking (q : String) (s : State := seven) : State :=
  answered (n := 9) (s := after s [.command .find, .overlay (.find (.edit q))])

/-- The hit, and what is said about it. -/
def hitOf (s : State) : Option (Nat × Nat) × String := (s.overlay.hit, s.overlay.findNote)

-- The search goes along with the typing. The case does not count.
#guard hitOf (seeking "cat") == (some (0, 0), "\"cat\": hit 1/2 on page 1, 2+ in the document (1 of 7 pages searched)")
  || hitOf (seeking "cat") == (some (0, 0), "\"cat\": hit 1/2 on page 1, 1 of 14 in the document")
#guard (seeking "The CAT").overlay.hit == some (0, 0)
#guard (hitOf (seeking "page 4")).1 == some (3, 0) && (seeking "page 4").canvas.page == 3
-- A longer query is searched for from where the user began, not from the hit of the shorter one.
#guard
  let s := answered (n := 9) (s := after (seeking "page 4") [.overlay (.find (.edit "page"))])
  s.overlay.hit == some (0, 0) && s.canvas.page == 0
-- Next goes on, over the pages, and around; Previous comes back.
#guard
  let next (s : State) := answered (n := 9) (s := after s [.overlay (.find .next)])
  let s := next (seeking "cat")
  let t := next s
  let last := seeking "page 7"
  let around := next last
  s.overlay.hit == some (0, 1) && t.overlay.hit == some (1, 0) &&
    (answered (n := 9) (s := after t [.overlay (.find .prev)])).overlay.hit == some (0, 1) &&
    last.overlay.hit == some (6, 0) && around.overlay.hit == some (6, 0) &&
    around.overlay.findNote.endsWith "(wrapped)"
-- Every hit in view is marked, the current one in orange.
#guard
  let s := seeking "cat"
  (s.overlay.counts[0]?.join.map (·.quads.get.size)) == some 2 && (Overlay.layer s 0 ⟨0, 0, 800, 1000⟩).length == 2
-- F3 is Next, also without the bar's field.
#guard (answered (n := 9) (s := after (seeking "cat") [press (.function 3)])).overlay.hit == some (0, 1)
-- What is nowhere is said after all pages.
#guard
  let s := seeking "dog"
  hitOf s == (none, "\"dog\": not found") && s.overlay.search.isNone && s.chrome.status == s.overlay.findNote &&
    (s.overlay.numbers 7).all (· == some 0)
-- At most `ahead` texts are under way, and the page that is needed first is among them.
#guard
  let many := after start [replies [(factsSerial, said (.docFacts (facts 600)))]]
  let s := after many [.command .find, .overlay (.find (.edit "dog"))]
  let texts := s.asked.filterMap fun (w, _) => match w with | .text _ p => some p | _ => none
  texts.length == Overlay.ahead && texts.contains 0 &&
    -- The search ends after the pages of its allowance, and the next one goes on behind them.
    let end' := answered (n := 100) (s := s)
    let more := answered (n := 100) (s := after end' [.overlay (.find .next)])
    end'.overlay.findNote == "\"dog\": not found in the 400 pages searched so far (this search's work \
      allowance is used up); search again to go on" && more.overlay.findNote == "\"dog\": not found"
-- So does the time; the timer of an earlier search does nothing.
#guard
  let s := after seven [.command .find, .overlay (.find (.edit "dog"))]
  let f := (s.overlay.search.map (·.serial)).getD 9
  (after s [.overlay (.searchOver f)]).overlay.search.isNone &&
    (after s [.overlay (.searchOver (f + 1))]).overlay.search.isSome
-- Closing the bar forgets the query and the marks; the text of the field stays for the next time.
#guard
  let s := after (seeking "cat") [.overlay (.find .stop)]
  s.overlay.query.isEmpty && s.overlay.hit == none && !s.overlay.findOpen && s.overlay.findText == "cat" &&
    (Overlay.layer s 0 ⟨0, 0, 800, 1000⟩).isEmpty
-- F3 without the bar: Escape takes the marks away.
#guard
  let s := answered (n := 9) (s := after (seeking "cat") [.overlay (.find .stop), press (.function 3)])
  s.overlay.hit == some (0, 0) && (after s [press .escape]).overlay.query.isEmpty
#guard (after seven [.overlay (.find .next)]).chrome.status == "search: empty query"

/-! ## Links -/

/-- The first page has a link to the fifth page, one to an address, one that starts a program, and one to
an address that is no web address. -/
def someLinks (p : Nat) : List Worker.Protocol.ViewLink :=
  if p != 0 then [] else
    [⟨⟨100, 500, 200, 520⟩, .goto 4 none none⟩, ⟨⟨100, 450, 200, 470⟩, .uri "https://example.org/a?b=c"⟩,
     ⟨⟨100, 400, 200, 420⟩, .other "Launch"⟩, ⟨⟨100, 350, 200, 370⟩, .uri "javascript:\u202Eok()"⟩]

/-- A click at a point of the first page; the worker answers. -/
def follow (y : Int) : State := answered someLinks 9 (clicks seven 1 (at' seven 0 150 y))

-- A link inside the document jumps, and Back returns.
#guard
  let s := follow 510
  s.canvas.page == 4 && (after s [.command .back]).canvas.page == 0 && s.overlay.asked == none
-- An address is only shown. Return and Escape cancel; nothing else reaches the window behind.
#guard
  let s := follow 460
  s.overlay.asked == some "https://example.org/a?b=c" && (Overlay.dialog s).isSome &&
    [LeanGtk.LogicalKey.enter, .escape].all fun k =>
      let t := after s [press k]
      t.overlay.asked == none && t.overlay.answered == none && t.canvas.top == s.canvas.top &&
        t.chrome.status == "external link not followed: https://example.org/a?b=c"
#guard (after (follow 460) [press (.character 'r'), press .pageDown]).canvas.top == seven.canvas.top
-- Tab and Shift+Tab go round the buttons and nowhere else, and give each lean-gtk's own focus; the question opens on
-- Cancel. An address that cannot be opened has two buttons.
#guard
  let tabs (s : State) (n : Nat) (m : LeanGtk.Modifiers := {}) : List String := (List.range n).map fun i =>
    let t := after s (List.replicate i (press .tab m))
    (t.overlay.asked.map t.overlay.askedButton).getD ""
  tabs (follow 460) 4 == ["link cancel", "link open", "link copy", "link cancel"] &&
    tabs (follow 460) 4 { shift := true } == ["link cancel", "link copy", "link open", "link cancel"] &&
    tabs (follow 360) 3 == ["link cancel", "link copy", "link cancel"]
/-- The buttons that a message gives the keyboard. -/
def focusOf (m : Msg) (s : State) : List LeanGtk.NodeId :=
  (update m s).2.filterMap fun | .focus id => some id | _ => none
#guard
  let s := follow 460
  let (t, _) := update (press .tab) s
  focusOf (press .tab) s == [t.overlay.linkButtonId "link open"] && t.overlay.linkButtonId "link open" != s.overlay.linkButtonId "link open"
-- A key itself never opens the address: if the button has lost the focus, Return and Space give it back.
#guard
  let s := after (follow 460) [press .tab]
  [LeanGtk.LogicalKey.enter, .space].all fun k =>
    effects (update (press k) s).2 == [] && (after s [press k]).overlay.asked.isSome &&
      focusOf (press k) s == [s.overlay.linkButtonId "link open"]
#guard (after (follow 460) [press .space]).chrome.status == "external link not followed: https://example.org/a?b=c"
-- Copy takes the address with the activation of the release that follows the tap.
#guard
  let s := after (follow 460) [.overlay .linkCopy]
  let (t, cmds) := update (button (.up 1) ⟨5, 5⟩) s
  copied cmds == ["https://example.org/a?b=c"] && t.overlay.answered.isNone && t.overlay.asked == none
-- Control and C in the question copy the address, not the selection.
#guard copied (update ctrlC (follow 460)).2 == ["https://example.org/a?b=c"]
-- One yes opens the address once; the timer looks for what became of it until that is known.
#guard
  let (s, cmds) := update (.overlay (.linkAnswer true)) (follow 460)
  let (t, more) := update (.overlay .linkTick) s
  let done := after t [.reply (.link "https://example.org/a?b=c" (.ok ()))]
  effects cmds == ["opening https://example.org/a?b=c"] && s.overlay.asked == none &&
    effects (update (.overlay (.linkAnswer true)) s).2 == [] && effects more == ["collecting answers"] &&
    done.chrome.status == "opened in the browser: https://example.org/a?b=c" && (update (.overlay .linkTick) done).2.isEmpty
-- What starts a program is only described.
#guard (follow 410).chrome.status == "link action /Launch (not followed)" && (follow 410).overlay.asked == none
-- An address is encoded before it is shown, and one that is no web address is not opened, whatever is sent.
#guard
  let s := follow 360
  let (t, cmds) := update (.overlay (.linkAnswer true)) s
  s.overlay.asked == some "javascript:%E2%80%AEok()" && effects cmds == [] &&
    t.chrome.status.startsWith "this address can't be opened from here"
-- A drag over a link selects; it does not follow the link.
#guard
  let s := answered someLinks 9 (drag seven (at' seven 0 120 510) (at' seven 0 190 510))
  s.canvas.page == 0 && s.overlay.asked == none
-- The press closes the find bar, so that the canvas moves up under the pointer: still a click.
#guard
  let s := after (State.initial {} first) [replies [(factsSerial, said (.docFacts (facts 7)))], .command .find]
  let p := s.onWindow (at' s 0 150 510)
  let t := answered someLinks 9 (after s [.canvas (.point (s.onCanvas p)), button (.down 1) p, button (.up 1) p])
  s.overlay.findOpen && !t.overlay.findOpen && t.corner != s.corner && t.canvas.page == 4 && t.overlay.sel == none
-- A click beside all links does nothing.
#guard (follow 300).chrome.status == "" && (follow 300).canvas.page == 0
-- A long address is scrolled, within its lines.
#guard
  let long := "https://example.org/" ++ "".pushn 'a' 2000
  let s := after seven [.overlay (.openLink long), .overlay (.linkScroll 5)]
  s.overlay.asked == some long && s.overlay.askedTop == 5 && (Overlay.addressLines long).length == 34 &&
    (after s [press .end]).overlay.askedTop == 34 - Overlay.addressFits && (after s [press .home]).overlay.askedTop == 0

/-! ## Another document -/

-- What belongs to the document goes with it, a search that runs too.
#guard
  let s := after (seeking "cat" dragged) [.command .close]
  s.overlay.sel == none && s.overlay.texts.isEmpty && s.overlay.query.isEmpty && !s.overlay.findOpen
-- Other layers: the texts are asked for again, and the search with them.
#guard
  let s := after (after seven [.command .find, .overlay (.find (.edit "page 4"))]) [.notice .layers]
  s.gen == seven.gen + 1 && s.overlay.texts.all (·.isNone) && s.overlay.search.isSome &&
    (answered (n := 9) (s := s)).overlay.hit == some (3, 0)

end GuiTests.GuiOverlay
