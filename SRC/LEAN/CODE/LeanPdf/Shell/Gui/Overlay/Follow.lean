import LeanPdf.Shell.Gui.Overlay.Text
import LeanPdf.Shell.Gui.Chrome.Panels

/-!
# The overlay: links, and the question before the browser (task 30.12a)

Phase 30, Decision D30, and D28 (8) for the words of the question; `SRC/DOC/gtk-shell-design.md` §8. Pure.
What a click does is `Viewer.activate`: a link inside the document jumps, so that Back leads home; an
address is shown whole, and the user says what happens to it; anything else is only described.

**The address is the author's text.** It reaches this file as printable ASCII (`plain_ascii`), and the
question shows all of it: its lines together are the address (`addressLines_join`). `answered` sends the only
`LinkFx.openUri`, after the user's yes; that is what the monitor is told as the user's answer (`Exec/Answer.lean`).
-/

namespace LeanPdf.Shell.Gui.Overlay

open LeanPdf LeanPdf.Core LeanPdf.Shell.App

/-- Asks about an address. -/
def ask (o : Part) (address : String) : Step Part :=
  .same { o with asked := some (plain 0x21 address), askedTop := 0, press := none, click := none }

/-- **The click in place that waited for the links of its page**, if they are there: it goes to the
topmost link under it. -/
def clicked (s : State) (o : Part) : Step Part :=
  match o.click with
  | none => .same o
  | some c => match o.links[c.page]?.join with
    | none => .same o
    | some links =>
      let o := { o with click := none }
      match Links.linkAt links c.pt with
      | none => .same o
      | some (_, l) => match l.action with
        | .goto j => { part := o, send := [.canvas (.go (.jump j))] }
        | .uri u => ask o u
        | a => .say o (Links.describe ((s.files.doc.map (·.labels)).getD #[]) s.pages.size a)

/-! ### The question -/

/-- Characters of a line of the address. -/
def addressLine : Nat := 60

/-- Most lines of the address that are shown at once. -/
def addressFits : Nat := 12

/-- The address in lines. -/
def addressLines (u : String) : List String := (Chrome.cutRow (addressLine - 1) u.toList).map String.ofList

/-- **The lines of the question are the address**, from its first character to the last. -/
theorem addressLines_join (u : String) : ((addressLines u).map String.toList).flatten = u.toList := by
  have : (String.toList ∘ String.ofList) = id := by funext l; simp
  simp [addressLines, this, Chrome.cutRow_join]

/-- The words above the address, those of the Tk viewer. -/
def questionText (web : Bool) : List String :=
  if web then
    ["This link leads out of the document, to the web address below. The author of the",
     "document chose the address, so check it first. Open in Browser hands it to your web",
     "browser, another program, which connects to the internet."]
  else
    ["This link leads out of the document, to the address below. The author of the",
     "document chose the address. It can't be opened from here: LeanPDF opens only",
     "addresses that start with http:// or https:// and have no quotation mark or",
     "backslash. You can copy it."]

/-- The address was scrolled. -/
def scrolled (o : Part) (lines : Int) : Part :=
  let most := ((o.asked.map addressLines).getD []).length - addressFits
  { o with askedTop := min most (o.askedTop + lines).toNat }

/-- **The question about an address**, over the whole window. -/
def question (s : State) (u : String) : LeanGtk.View Gui.Msg :=
  let web := Links.openable u
  let words := questionText web
  let lines := addressLines u
  let long := addressFits < lines.length
  let shown := max 2 (min addressFits lines.length)
  let words := if long then words ++ ["",
    s!"The address has {u.length} characters and does not fit here: scroll down to read all of it."] else words
  let top : Int := 52 + 18 * words.length
  let field : Int := 20 * shown + 10
  Chrome.card s 640 (top + field + 58) fun b => LeanGtk.Group do
    let (width, height) := Chrome.inner s
    let whole : Chrome.Box := ⟨0, 0, width, height⟩
    let list : Chrome.Box := ⟨b.x + 20, b.y + top, b.w - 40, field⟩
    Look.label s whole ⟨b.x + 20, b.y + 12, b.w - 40, 28⟩ "External link" Look.text .leading .heading
    for (t, i) in words.zipIdx do
      Look.label s whole ⟨b.x + 20, b.y + 44 + 18 * i, b.w - 40, 18⟩ t Look.text
    Look.place whole list <| .emit {
      kind := .custom "Address", key := some (LeanGtk.Storable.encode s.canvas.clicks)
      props := {
        minimum := ⟨Look.len list.w, Look.len list.h⟩
        accessibilityLabel := some u, accessibilityRole := some .staticText
        draw := some fun frame scale _ =>
          let k := scale.factor
          let total : Rat := max lines.length 1
          let at' (n : Nat) : LeanGtk.Len := .ofRat (frame.y0 + frame.height * (min 1 (n / total)))
          .container (.border ⟨.ofPx frame.x0, .ofPx frame.y0, .ofPx frame.x1, .ofPx frame.y1⟩ 0 (.ofRat k)
              (.solid Look.edge) ::
            if !long then [] else [.roundedRect ⟨.ofRat (frame.x1 - 7 * k), at' s.overlay.askedTop,
              .ofRat (frame.x1 - 2 * k), at' (s.overlay.askedTop + shown)⟩ (.ofRat (2 * k)) (.solid Look.edge)]) }
      handlers := { onAdjust := some fun
        | .wheel d => some (.overlay (.linkScroll (d.y.units / (16 * 64))))
        | _ => none } }
    for (t, i) in ((lines.drop s.overlay.askedTop).take shown).zipIdx do
      Look.label s whole ⟨list.x + 8, list.y + 5 + 20 * i, list.w - 18, 20⟩ t Look.text .leading .mono
    let button (right w : Int) (key title : String) (m : Msg) : LeanGtk.View Gui.Msg :=
      Look.textButton s whole ⟨b.x + b.w - right, b.y + b.h - 42, w, 28⟩ key title (some (.overlay m))
    button 90 70 "link cancel" "Cancel" (.linkAnswer false)
    button 214 116 "link copy" "Copy Address" .linkCopy
    if web then button 350 128 "link open" "Open in Browser" (.linkAnswer true)

/-- The timer that looks for what became of an address. -/
def linkWatch : Cmd := .after (pollMs * 1000000) (.overlay .linkTick)

/-- The user's answer. The event it came with is still to come, and does nothing else then
(`Part.answered`). -/
def answered (o : Part) (yes : Bool) : Step Part :=
  match o.asked with
  | none => .same o
  | some u =>
    let o := { o with asked := none, answered := some none }
    if !yes then .say o s!"external link not followed: {statusUri u}"
    else if Links.openable u then
      { part := { o with handing := o.handing + 1 }
        cmds := .app (.link (.openUri u)) :: if o.handing == 0 then [linkWatch] else [] }
    else .say o s!"this address can't be opened from here: {statusUri u}"

/-- Copies the address. -/
def copyAddress (o : Part) (u : String) (act : LeanGtk.UserActivation) : Step Part :=
  { Step.say { o with asked := none, answered := none }
      s!"copied the link address to the clipboard (not opened): {statusUri u}" with
    cmds := [.clipboardWrite act u] }

/-- The keys while the question is open. As in the Tk viewer, Return cancels. -/
def questionKey (o : Part) (u : String) (k : LeanGtk.KeyEvent) (act : Option LeanGtk.UserActivation) : Step Part :=
  let primary := k.modifiers.control || k.modifiers.meta
  match k.logical, act with
  | .enter, _ | .escape, _ => { answered o false with part := { o with asked := none } }
  | .down, _ => .same (scrolled o 1)
  | .up, _ => .same (scrolled o (-1))
  | .pageDown, _ => .same (scrolled o addressFits)
  | .pageUp, _ => .same (scrolled o (-addressFits))
  | .home, _ => .same (scrolled o (-o.askedTop))
  | .end, _ => .same (scrolled o (addressLines u).length)
  | .character c, some act => if primary && c.toLower == 'c' then copyAddress o u act else .same o
  | _, _ => .same o

end LeanPdf.Shell.Gui.Overlay
