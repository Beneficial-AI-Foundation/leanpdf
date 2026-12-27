import LeanPdf.Shell.Gui.Files.Save
import LeanPdf.Shell.Gui.Chrome.Panels

/-!
# Files: how the questions and the chooser look (task 30.14a)

Phase 30, Decision D30, and D28 (8); `SRC/DOC/gtk-shell-design.md` §5 and §8. Pure. Both are cards in the middle
of the window over a shade (`Chrome.card`). **The buttons have their place at the bottom of the card**, whatever
the text above them is; a text that does not fit is cut, and the names of files in it are short and in quotation
marks (`called`).

Return presses the button with the blue ring. A question opens with the ring on Cancel, because a Return that is
still on its way when the question comes must not write or lose anything. In the Tk viewer it is on the first
button (Save, Overwrite, Save As…).
-/

namespace LeanPdf.Shell.Gui.Files

open LeanPdf.Shell.App
open LeanGtk (Group)

/-! ### The words of a question -/

/-- A button of a question: its key in the window, its title, what it means. -/
structure Button where
  /-- The key. -/
  key : String
  /-- The title. -/
  title : String
  /-- The answer. -/
  choice : Choice

/-- A button by its name in `App/Save.lean`. -/
def buttonOf (name title : String) : Button :=
  let choice : Choice := match name with
    | "save" | "overwrite" | "replace" => .yes
    | "dontsave" => .no
    | "saveas" => .saveAs
    | _ => .cancel
  { key := s!"files {name}", title, choice }

/-- The heading, the text and the buttons of a question. -/
def questionWords (s : State) : Question → String × String × List Button
  | .unsaved next =>
    let g := s.files.grant.getD ⟨"", .cli⟩
    ("Unsaved marks", Save.unsavedQuestion (called g.path) next.text s.edit.marks.pending false false
      (s.files.owned g).isNone, (Save.unsavedButtons (s.opts.platform == .aqua)).map fun b => buttonOf b.1 b.2)
  | .overwrite g false =>
    ("Save", Save.overwriteQuestion (called g.path) s.edit.marks.pending,
      (Save.overwriteButtons (s.opts.platform == .aqua)).map fun b => buttonOf b.1 b.2)
  | .overwrite g true =>
    ("Save As", Save.openedOverwriteQuestion (called g.path),
      [buttonOf "overwrite" "Overwrite", buttonOf "cancel" "Cancel"])
  | .replace g =>
    ("Replace this file?", Save.replaceQuestion (called g.path) ++ s!"\n\nIt is in the folder {folderOf g.path}",
      [buttonOf "replace" "Replace", buttonOf "cancel" "Cancel"])
  | .changed g d =>
    ("File changed on disk", Save.changedQuestion (called g.path) d,
      (Save.changedButtons (s.opts.platform == .aqua)).map fun b => buttonOf b.1 b.2)

/-- The index of Cancel. -/
def safe (buttons : List Button) : Nat := (buttons.findIdx? (·.choice == .cancel)).getD 0

/-- The button with the keyboard: Cancel, and from there `Part.focus` steps of Tab. -/
def focused (f : Part) (buttons : List Button) : Nat := (safe buttons + f.focus) % max 1 buttons.length

/-- What Return means. -/
def Part.pressed (f : Part) (buttons : List Button) : Choice := ((buttons[focused f buttons]?).map (·.choice)).getD .cancel

/-! ### Lines -/

/-- One step of `wrap`: a word goes into the last line if it fits there, else into a new one; a word that is wider
than a line is cut into pieces. The last line is the first of the list. -/
def addWord (room : Int) (lines : List String) (w : String) : List String :=
  let l := lines.headD ""
  let ls := lines.tail
  let joined := if l.isEmpty then w else l ++ " " ++ w
  if Look.width joined ≤ room then joined :: ls
  else
    let start := if l.isEmpty then ls else l :: ls
    let (piece, done) := w.toList.foldl (init := ("", start)) fun (piece, done) c =>
      if Look.width (piece.push c) ≤ room || piece.isEmpty then (piece.push c, done) else (String.singleton c, piece :: done)
    piece :: done

/-- A text in lines of at most `room` pixels. -/
def wrap (room : Int) (text : String) : List String :=
  (text.splitOn "\n").flatMap fun line => ((line.splitOn " ").foldl (addWord room) [""]).reverse

#guard wrap 100 "one two three four five six\n\nseven" == ["one two three", "four five six", "", "seven"] ||
  (wrap 100 "one two three four five six\n\nseven").all (Look.width · ≤ 100)
#guard String.join (wrap 60 ("".pushn 'a' 100)) == "".pushn 'a' 100

/-! ### Drawing -/

/-- The state for the controls of the dialog: the ring is on `key`. Each turn of Tab makes all controls new nodes
(`Look.birth`), so that lean-gtk's own focus, which nobody sees, presses none of them, here or behind the dialog. -/
def ringed (s : State) (key : String) : State := { s with chrome.ring := some key }

/-- The question. -/
def questionView (s : State) (q : Question) : LeanGtk.View Gui.Msg :=
  let (title, text, buttons) := questionWords s q
  let (width, height) := Chrome.inner s
  let w := min 560 width
  let lines := wrap (w - 56) text
  let ring := ((buttons[focused s.files buttons]?).map (·.key)).getD ""
  let s := ringed s ring
  Chrome.card s w (118 + 20 * lines.length) fun b => Group do
    let whole : Chrome.Box := ⟨0, 0, width, height⟩
    Look.label s whole ⟨b.x + 24, b.y + 16, b.w - 48, 28⟩ title Look.text .leading .heading
    let fits := ((b.h - 112) / 20).toNat
    let shown := if lines.length ≤ fits then lines else lines.take (fits - 1) ++ [(lines[fits - 1]?).getD "" ++ " …"]
    for (t, i) in shown.zipIdx do
      Look.label s whole ⟨b.x + 24, b.y + 52 + 20 * i, b.w - 48, 20⟩ t Look.text
    let mut right := b.x + b.w - 20
    -- In a very narrow window they share what there is.
    let most := (b.w - 30 - 10 * buttons.length) / max 1 buttons.length
    for button in buttons.reverse do
      let bw := min most (max 76 (Look.width button.title + 28))
      Look.textButton s whole ⟨right - bw, b.y + b.h - 44, bw, 30⟩ button.key button.title
        (some (.files (.answered button.choice)))
      right := right - bw - 10

/-! ### The chooser -/

/-- The first name in the key of the chooser's node. -/
def chooserKey : String := "files chooser"

/-- The stops of Tab in the chooser: the field, and its buttons. -/
def chooserStops (c : Chooser) : List (String × ChooserAct) :=
  [("chooser name", .confirm), ("chooser accept", .confirm), ("chooser cancel", .cancel), ("chooser parent", .parent)] ++
    (if c.ext.isEmpty then [] else [("chooser all", .all)]) ++
    (if c.problem.startsWith "this folder cannot" then [("chooser retry", .retry)] else [])

/-- The stop that has the keyboard. -/
def chooserStop (f : Part) (c : Chooser) : String × ChooserAct :=
  let all := chooserStops c
  (all[f.focus % all.length]?).getD ("chooser name", .confirm)

/-- The end of a path that fits: the folder that is shown is its last name. -/
def pathEnd (room : Int) (path : String) : String :=
  if Look.width path ≤ room then path
  else
    let kept := path.toList.reverse.foldl (init := ("", true)) fun (t, more) c =>
      let next := String.singleton c ++ t
      if more && Look.width next + 12 ≤ room then (next, true) else (t, false)
    "…" ++ kept.1

#guard pathEnd 1000 "/a/b" == "/a/b" && (pathEnd 60 "/home/someone/papers").endsWith "papers" &&
  (pathEnd 60 "/home/someone/papers").startsWith "…"

/-- The path to the chooser's field in the window, for the keyboard; a check in `GuiTests/GuiFiles.lean` finds it
there. -/
def nameFieldId (f : Part) : LeanGtk.NodeId :=
  let path := LeanGtk.IdPath.root.child 0 |>.child 0 (some (LeanGtk.Storable.encode chooserKey))
    |>.child 0 |>.child 0 (some (LeanGtk.Storable.encode "chooser name"))
    |>.child 0 (some (LeanGtk.Storable.encode ("chooser name", f.turns)))
  { path, kind := .textField }

/-- A row of the list. -/
def rowView (s : State) (whole box : Chrome.Box) (c : Chooser) (i : Nat) (name : String) (folder : Bool) :
    LeanGtk.View Gui.Msg := Group do
  let chosen := c.row == some i
  Look.control s whole box s!"file {i}" (if folder then "Folder " ++ name else name)
      (some (.files (.chooser (.pick i)))) (role := .listItem) (checked := if chosen then some true else none)
    fun face r _ => ((face.fill chosen).toList.map (Look.filled r))
  -- A file has no / in its name, so none can look like a folder.
  Look.label s whole ⟨box.x + 10, box.y, box.w - 20, box.h⟩ (if folder then Viewer.identityClean name ++ "/" else name)
    (if folder then .ofRgb 0x00 0x50 0xb0 else Look.text)

/-- **The chooser.** -/
def chooserView (s : State) (c : Chooser) : LeanGtk.View Gui.Msg :=
  let (width, height) := Chrome.inner s
  let ring := (chooserStop s.files c).1
  let turns := s.files.turns
  let s := ringed s ring
  let act (a : ChooserAct) : Option Gui.Msg := some (.files (.chooser a))
  ((Chrome.card s 640 440 fun b => Group do
    let whole : Chrome.Box := ⟨0, 0, width, height⟩
    let list : Chrome.Box := ⟨b.x + 20, b.y + 84, b.w - 40, 24 * rowsFit + 2⟩
    Look.label s whole ⟨b.x + 20, b.y + 12, b.w - 40, 28⟩ c.title Look.text .leading .heading
    Look.textButton s whole ⟨b.x + 20, b.y + 48, 52, 28⟩ "chooser parent" "Up" (act .parent)
    let folder := Viewer.identityClean c.folder
    let side : Int := if c.ext.isEmpty then 0 else 120
    Look.label s whole ⟨b.x + 82, b.y + 48, b.w - 102 - side, 28⟩ (pathEnd (b.w - 104 - side) folder) Look.text
    if !c.ext.isEmpty then
      Look.textButton s whole ⟨b.x + b.w - 130, b.y + 48, 110, 28⟩ "chooser all"
        (if c.all then s!"Only .{c.ext}" else "All files") (act .all)
    let rows : LeanGtk.View Gui.Msg := Look.area list do
      Look.place list list <| .emit {
        kind := .custom "Files"
        props := {
          minimum := ⟨Look.len list.w, Look.len list.h⟩
          accessibilityLabel := some "Files in this folder", accessibilityRole := some .list
          draw := some fun frame scale _ =>
            let k := scale.factor
            let total : Rat := max c.rows.size 1
            let at' (n : Nat) : LeanGtk.Len := .ofRat (frame.y0 + frame.height * (min 1 (n / total)))
            .container (.border ⟨.ofPx frame.x0, .ofPx frame.y0, .ofPx frame.x1, .ofPx frame.y1⟩ 0 (.ofRat k)
                (.solid Look.edge) ::
              if c.rows.size ≤ rowsFit then [] else [.roundedRect ⟨.ofRat (frame.x1 - 7 * k), at' c.top,
                .ofRat (frame.x1 - 2 * k), at' (c.top + rowsFit)⟩ (.ofRat (2 * k)) (.solid Look.edge)]) } }
      for i in List.range (min rowsFit (c.rows.size - c.top)) do
        if let some (name, folder) := c.rows[c.top + i]? then
          rowView s list ⟨list.x + 1, list.y + 1 + 24 * i, list.w - 10, 24⟩ c (c.top + i) name folder
    -- The wheel is for the list, whatever row the pointer is on.
    Look.place whole list <| (rows.id ("chooser list", s.canvas.clicks)).mapNodes fun n =>
      { n with handlers := { n.handlers with onAdjust := some fun
        | .wheel d => some (.files (.chooser (.scroll (d.y.units / (16 * 64)))))
        | _ => none } }
    let note := if !c.problem.isEmpty then c.problem else if c.rows.isEmpty then
      (if c.ext.isEmpty || c.all then "this folder is empty" else s!"no folders and no .{c.ext} files here") else ""
    if !note.isEmpty then
      Look.label s whole ⟨b.x + 20, b.y + b.h - 62, b.w - 40, 18⟩ note Look.text
    let field : Chrome.Box := ⟨b.x + 20, b.y + b.h - 42, b.w - 224, 28⟩
    let input := ((LeanGtk.TextField.singleLine "File name" ⟨c.name, fun t => Gui.Msg.files (.chooser (.edit t))⟩).font .caption
      |>.foreground Look.text).id ("chooser name", turns)
    Look.place whole field <| (LeanGtk.View.Grid input (some (Look.cell field))).id "chooser name"
    if c.problem.startsWith "this folder cannot" then
      Look.textButton s whole ⟨list.x + 10, list.y + 10, 90, 28⟩ "chooser retry" "Try again" (act .retry)
    Look.textButton s whole ⟨b.x + b.w - 190, b.y + b.h - 42, 80, 28⟩ "chooser accept" (if c.save then "Save" else "Open")
      (act .confirm)
    Look.textButton s whole ⟨b.x + b.w - 100, b.y + b.h - 42, 80, 28⟩ "chooser cancel" "Cancel" (act .cancel)).id chooserKey)

end LeanPdf.Shell.Gui.Files
