import LeanPdf.Shell.Gui.Chrome.Menus
import LeanGtk.App.MenuCommands

/-!
# The menus in the menu bar of macOS (task 30.16b)

Phase 30, Decision D30; `SRC/DOC/gtk-shell-design.md` §8. Pure. The rows are those of the menus in the window
(`Chrome.rows`), so both have the same commands, the same marks and the same rules for what can be used now. The bar in the
window goes (`Chrome.above`), also its room, whatever a document says about hiding it: the system's bar is not the
window's.

lean-gtk's native menus have rows with a title and nothing else: no key equivalent, no check mark, no line between groups
and no submenu (`LeanGtk/App/MenuCommands.lean`, `Command`; `c/macos/lgtk_appkit.m`). So the title says what is on
and which key does the same, and the groups have no lines. The keys come to the window as they always did.

About and Quit are in the application menu of the system, with Hide, Hide Others and Show All, and not here.
-/

namespace LeanPdf.Shell.Gui.Chrome

open LeanPdf.Shell.App
open LeanGtk (MenuCommands.Command MenuCommands.Table)

/-- The row for full screen, which only a Mac has: at the end of the menu View. -/
def fullScreenRow (s : State) : Row :=
  { title := if s.chrome.fullScreen then "Exit Full Screen" else "Enter Full Screen", keys := "⌃⌘F"
    send := [.chrome .toggleFullScreen] }

/-- Whether a row is in the application menu instead. -/
def inAppMenu (r : Row) : Bool :=
  r.send.any fun | .command .about _ | .command .quit _ => true | _ => false

/-- The rows of a menu of the system's bar, without lines. -/
def systemRows (s : State) (i : Nat) (m : Menu.Menu) : List Row :=
  (rows s (.menu i)).filter (fun r => !r.sep && !inAppMenu r) ++ (if m.label == "View" then [fullScreenRow s] else [])

/-- A shortcut of the command table with the signs that a Mac has for the modifier keys, in the order of the system's
menus: `Command-Shift-S` becomes `⇧⌘S`. -/
def signs (keys : String) : String :=
  let names := [("Control-", "⌃"), ("Option-", "⌥"), ("Shift-", "⇧"), ("Command-", "⌘")]
  let step (acc : String × List String) (_ : Nat) : String × List String :=
    match names.find? fun n => acc.1.startsWith n.1 with
    | some (name, sign) => ((acc.1.drop name.length).toString, sign :: acc.2)
    | none => acc
  let (key, found) := (List.range names.length).foldl step (keys, [])
  String.join ((names.map (·.2)).filter found.contains) ++ key

#guard signs "Command-Shift-S" == "⇧⌘S" && signs "Command--" == "⌘-" && signs "Control-Command-S" == "⌃⌘S" &&
  signs "PageDown" == "PageDown" && signs "Command-Option-G" == "⌥⌘G" && signs "" == ""

/-- The title of a row in the system's menu. -/
def Row.systemTitle (r : Row) : String :=
  (if r.checked then "✓ " else "") ++ r.title ++ (if r.keys.isEmpty then "" else "   " ++ signs r.keys)

/-- **Whether the menus can be used**: not while a question, the chooser or a panel of the system waits for the user. -/
def menusLive (s : State) : Bool := !s.files.modal && !s.files.panel && s.overlay.asked.isNone

/-- A row as a command of lean-gtk. A command of ours gets the user's action, which a panel for files and Copy need. -/
def systemCommand (s : State) (group : String) (i : Nat) (r : Row) : MenuCommands.Command State Gui.Msg :=
  { group, key := toString i, title := r.systemTitle
    -- A row without a message is not enabled, and sends nothing.
    message := match r.send.head? with
      | some (.command c _) => .command c none
      | some m => m
      | none => .chrome .dismissPanel
    enabled := fun _ => r.live && menusLive s
    activated := match r.send.head? with
      | some (.command c _) => some fun act => .command c (some act)
      | _ => none }

/-- **The table for the menu bar of the system.** A row is known by its place in its menu. -/
def systemMenus (s : State) : MenuCommands.Table Gui.Msg :=
  LeanGtk.MenuCommands.build s <| Menu.menubar.zipIdx.flatMap fun (m, i) =>
    (systemRows s i m).zipIdx.map fun (r, k) => systemCommand s m.label k r

end LeanPdf.Shell.Gui.Chrome
