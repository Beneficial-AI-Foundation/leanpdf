import LeanPdf.Shell.Gui.Canvas

/-!
# The commands (task 30.10b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. The menus, the tool bar and the keys share the
command table of `App/Menu.lean`; this file says for each command which message it is. Total: a new
command does not compile without its line here. Pure.
-/

namespace LeanPdf.Shell.Gui

open LeanPdf.Shell.App

/-- What decides whether a command can run (`Menu.Cmd.enabled`). -/
def State.context (s : State) : Menu.Ctx :=
  let c := s.canvas
  let pages := s.pages.size
  { hasDoc := pages > 0, page := c.page, pages
    hasSel := s.overlay.sel.isSome
    hasOutline := (s.side.outline.map (!·.isEmpty)).getD false
    hasMark := s.edit.selected.isSome
    canBack := !c.history.back.isEmpty, canForward := !c.history.fwd.isEmpty
    dirty := s.edit.marks.dirty
    canUndo := !s.edit.history.past.isEmpty, canRedo := !s.edit.history.future.isEmpty
    onFirst := View.prevPage c.spread c.page == c.page
    onLast := View.nextPage c.spread pages c.page == c.page }

/-- **Whether a command can run now**, in the menus and by its key: `Menu.Cmd.enabled`, and Close also while a file
is being opened, which it ends. -/
def State.can (s : State) (c : Menu.Cmd) : Bool := c.enabled s.context || c == .close && s.files.opening.isSome

/-- Whether a command that comes from anywhere is carried out: if it can run; and Save also when no mark is unsaved
yet, because a note or text that is being typed becomes one first (`Edit.Msg.storeOpen`), and otherwise the user
is told that there is nothing to save; and Copy without a selection, which says why nothing is copied, as in the
Tk viewer. -/
def State.hears (s : State) (c : Menu.Cmd) : Bool :=
  s.can c || s.context.hasDoc && (c == .save || c == .copy)

/-- **The message of a command.** -/
def route (act : Option LeanGtk.UserActivation) : Menu.Cmd → Msg
  | .openFile => .files .openDocument
  | .save => .files .save
  | .saveAs => .files .saveAs
  | .importXfdf => .files .importXfdf
  | .exportXfdf => .files .exportXfdf
  | .close => .files .close
  | .quit => .files .quit
  | .undo => .edit .undo
  | .redo => .edit .redo
  | .copy => .overlay (.copy act)
  | .selectAll => .overlay .selectAll
  | .find => .overlay (.find .start)
  | .highlight => .edit (.highlight none)
  | .addNote => .edit (.note none)
  | .deleteMark => .edit .deleteMark
  | .hlTool => .edit .highlightTool
  | .showAll => .edit .showAll
  | .outline => .side .toggle
  | .zoomIn => .canvas (.zoom .larger)
  | .zoomOut => .canvas (.zoom .smaller)
  | .actualSize => .canvas (.zoom (.choose .actual))
  | .fitPage => .canvas (.zoom (.choose .pageFit))
  | .fitWidth => .canvas (.zoom (.choose .pageWidth))
  | .rotateCw => .canvas (.rotate true)
  | .rotateCcw => .canvas (.rotate false)
  | .scrollPage => .canvas (.scrollMode .page)
  | .scrollVertical => .canvas (.scrollMode .vertical)
  | .spreadNone => .canvas (.spread .none)
  | .spreadOdd => .canvas (.spread .odd)
  | .spreadEven => .canvas (.spread .even)
  | .prevPage => .canvas (.go .prev)
  | .nextPage => .canvas (.go .next)
  | .firstPage => .canvas (.go .first)
  | .lastPage => .canvas (.go .last)
  | .gotoPage => .chrome (.goto (.edit ""))
  | .back => .canvas (.go .back)
  | .forward => .canvas (.go .forward)
  | .about => .chrome (.about true)

/-- The name of a key in the command table, which has the names of X11. -/
def symbol : LeanGtk.LogicalKey → String
  | .character '+' => "plus"
  | .character '-' => "minus"
  | .character '=' => "equal"
  | .character '[' => "bracketleft"
  | .character ']' => "bracketright"
  | .character c => String.singleton c.toLower
  | .delete => "Delete"
  | .left => "Left"
  | .right => "Right"
  | .up => "Up"
  | .down => "Down"
  | .home => "Home"
  | .end => "End"
  | .pageUp => "Prior"
  | .pageDown => "Next"
  | .function n => s!"F{n}"
  | _ => ""

/-- **What a key means on Windows.** While Control is held, Windows gives no text for `+`, `-` and the number pad, and
lean-gtk then tells only the virtual-key code (`Backend/Win/Keymap.lean`, `logical`). Windows defines two of these codes by
the sign on the key, whatever the layout: 0xBB for `+` (with `=` on the same key in many layouts) and 0xBD for `-`. 0x6B,
0x6D and 0x60 are `+`, `-` and 0 of the number pad; its 0 is Insert when NumLock is off. The codes do not say whether Shift
is held for the sign, so it does not count, as for the signs of `pressed`. On the other systems these numbers mean something
else, so nothing is changed there. Not known: a `-` on a key for digits (French), which arrives as the digit. -/
def meant (windows : Bool) (e : LeanGtk.KeyEvent) : LeanGtk.KeyEvent :=
  match windows && e.modifiers.control, e.logical with
  | true, .other code => match code.toNat with
    | 0xBB | 0x6B => { e with logical := .character '+' }
    | 0xBD | 0x6D => { e with logical := .character '-' }
    | 0x60 => { e with logical := .character '0' }
    | _ => e
  | _, _ => e

/-- Whether the event is this key of the table. Shift counts for letters and named keys, not for signs:
`+` needs it on most keyboards. -/
def pressed (p : Menu.Platform) (e : LeanGtk.KeyEvent) (k : Menu.Key) : Bool :=
  let m := e.modifiers
  let primary := if p == .aqua then m.meta else m.control
  let other := if p == .aqua then m.control else m.meta
  let sign := match e.logical with
    | .character c => !c.isAlpha
    | _ => false
  symbol e.logical != "" && symbol e.logical == String.ofList (if k.sym.length == 1 then
      k.sym.toList.map Char.toLower else k.sym.toList) &&
    primary == k.primary && other == k.ctrl && m.alt == k.alt && (sign || m.shift == k.shift)

/-- **The command of a key**, if it is one. -/
def commandOf (p : Menu.Platform) (e : LeanGtk.KeyEvent) : Option Menu.Cmd :=
  Menu.Cmd.all.find? fun c =>
    let keys := c.key.toList ++ (if p == .aqua then c.macKeys else c.primaryKeys)
    keys.any (pressed p e)

/-! ### Checks -/

/-- A press. -/
private def press (k : LeanGtk.LogicalKey) (m : LeanGtk.Modifiers := {}) : LeanGtk.KeyEvent :=
  { physical := 0, logical := k, down := true, modifiers := m }

#guard commandOf .other (press (.character 'q') { control := true }) == some .quit
#guard commandOf .other (press (.character 'S') { control := true, shift := true }) == some .saveAs
#guard commandOf .other (press (.character 's') { control := true }) == some .save
#guard commandOf .other (press (.character '+') { shift := true }) == some .zoomIn
#guard commandOf .other (press (.character 'r')) == some .rotateCw &&
  commandOf .other (press (.character 'R') { shift := true }) == some .rotateCcw
#guard commandOf .aqua (press (.character 'q') { «meta» := true }) == some .quit
#guard commandOf .other (press (.character 'x')) == none && commandOf .other (press .escape) == none

#guard commandOf .other (meant true (press (.other 0xBB) { control := true })) == some .zoomIn &&
  commandOf .other (meant false (press (.other 0xBB) { control := true })) == none && meant true (press (.other 0xBB)) == press (.other 0xBB)

/-- The event of a key of the table. -/
private def eventOf (k : Menu.Key) : Option LeanGtk.KeyEvent :=
  let named : List LeanGtk.LogicalKey := [.delete, .left, .right, .up, .down, .home, .end, .pageUp,
    .pageDown, .function 9, .character '+', .character '-', .character '=']
  let logical := (named.find? (symbol · == k.sym)).orElse fun _ => match k.sym.toList with
    | [c] => some (.character (if k.shift then c.toUpper else c))
    | _ => none
  logical.map (press · { control := k.primary, shift := k.shift, alt := k.alt })

-- Every accelerator of the menus leads to its command.
#guard Menu.Cmd.all.all fun c => c.key.all fun k => (eventOf k).any (commandOf .other · == some c)

end LeanPdf.Shell.Gui
