import LeanPdf.Shell.App.Tcl
import LeanPdf.Shell.Effect
import LeanPdf.Shell.App.Menu.Commands

/-!
# The Tcl/Tk side of the viewer commands (task 9.1; Plan.md §6 Phase 9 "Menu bar", §8 native app, §10 `SRC/LEAN/CODE/LeanPdf/Shell/`)

The commands themselves (labels, keys, enabled rules, the menubar) are in `App/Menu/Commands.lean`
(task 30.10a), in the same namespace. Here is what only Tk needs (unverified shell code, total and
checked by `#guard`s): the constant Tcl script that runs each command (`::leanpdf::emit …` back into
Lean, or a constant UI proc), the key bindings, the About text and the files-touched window.

* **The version** (`appVersion`): `lakefile.lean` and `SRC/NATIVE/macos/build.sh` read it from the text
  of this file.
* **Platform keys** (task 9.r3, `platformScript`): on macOS every Ctrl
  binding gets its Command twin and the labels read `Command-S` (drawn ⌘S); on X11/Windows
  nothing changes. Task 10.9 (macOS key conventions, after Preview and the HIG): the Command
  keys of a command are its own list (`Cmd.macKeys`), so a few differ from the Ctrl key —
  ⌥⌘G Go to page (⌘G / ⇧⌘G are Find next / previous, `Action`), ⌘[ / ⌘] Back / Forward,
  ⌘↑ / ⌘↓ first / last page, ⌃⌘S Sidebar, ⌃⌘H Highlight, ⌘R / ⌘L rotate, ⌘9 fit page — and
  ⌘. cancels the viewer's dialogs (`::leanpdf::cancelBind`). `keyTable` lists every key of
  the main window per platform, checked for conflicts by `#guard`s.
* **Context menu** (right button): Copy, Select All on Page, Find…, then the mark entries
  `popupMarks` — Highlight (colour cascade), Add note… (at the clicked point, `Cmd.popScript`),
  Delete mark (task 9.4).

Scripts are constants (no data in script text, `SRC/DOC/viewer.md`): they are passed to Tk as
one `Tcl.quote`d word of `-command` and evaluated by Tk when the entry is invoked.

* **The monitor's Tcl check** (task 17.6; Plan.md §6 "Phase 17 — Capability theorems",
  `tclStream_safe`): `scriptPasses` and `wordsPass` apply the reference monitor itself
  (`Effect.Policy.check` on a `tclScript`/`tcl` operation) to a script or a command of literal
  words. The `#guard`s at the end check that every constant script here (`Cmd.script`,
  `Cmd.popScript`, `Action.script`, `colorScript`, `platformScript` on both platforms) and
  every menu entry command `Viewer.buildMenus` issues passes it: none names `socket`, `open`,
  `exec`, `file` or `send` as a Tcl word (so the Open command's event is `openFile`).
* **The files-touched window** (task 17.8): its constant script `filesPanelScript`; the rows are
  `panelRows`.
-/

namespace LeanPdf.Shell.App.Menu

/-- **The app's version** (task 19.8, LIN-5), the one place it is written: `lakefile.lean` reads
its package `version` from this line (`include_str`: keep the definition on one line, a
string literal after `String :=`), the About boxes of both shells show it (Tk
`::leanpdf::about`; macOS `leanpdf_view_app_version`) and `inspect --version` prints it. It is
the store's version of the next release; a release tag is `v` followed by it. Two other
version strings are not read from here: the macOS `Info.plist` keeps only `MAJOR.MINOR.PATCH`
(Apple's format), and the Linux `.deb`, which VeriLib packs, takes the release's version
(`0.1.0~poc.4` for `0.1.0-poc.4`). -/
def appVersion : String := "0.1.0-poc.8"

/-- The Tk About box's detail text (task 19.8, LIN-5): the version, then `aboutCredits`. -/
def aboutText : String := s!"Version {appVersion}\n{aboutCredits}"

/-! ## Key bindings per platform (task 9.r3)

Why macOS differs: the section "Keys per platform" of `App/Menu/Commands.lean`. -/

/-- The platform of a `tk windowingsystem` answer. -/
def Platform.ofWindowingSystem (ws : String) : Platform :=
  if ws.trimAscii.toString == "aqua" then .aqua else .other

/-- Tk modifier names that act as the primary accelerator modifier: Control everywhere,
and Command too on aqua (the Control bindings stay, so nothing a user typed before breaks). -/
def Platform.primaryMods : Platform → List String
  | .aqua => ["Control", "Command"]
  | .other => ["Control"]

/-- A one-letter keysym. -/
def isLetterSym (s : String) : Bool :=
  s.length == 1 && s.all Char.isAlpha

/-- The Tk event sequences of a key with the primary modifier (none for other keys: their
bindings do not depend on the platform). A shifted letter is bound by its upper-case keysym
(`<Control-Key-S>`, as before); its Command twin also as `<Shift-Command-Key-s>`, in case
Tk reports the unshifted keysym with Command held. Tk runs at most one binding per tag for
an event, so overlapping sequences never run a command twice. -/
def Key.sequences (p : Platform) (k : Key) : List String :=
  if !k.primary then [] else
  let alt := if k.alt then "Alt-" else ""
  p.primaryMods.flatMap fun m =>
    if k.shift && isLetterSym k.sym then
      s!"<{alt}{m}-Key-{k.sym.toUpper}>" ::
        (if m == "Command" then [s!"<Shift-{alt}{m}-Key-{k.sym}>"] else [])
    else if k.shift then [s!"<Shift-{alt}{m}-Key-{k.sym}>"]
    else [s!"<{alt}{m}-Key-{k.sym}>"]

/-- The Tk event sequences of any key with `m` as its primary modifier (`Control` for the
X11 keys, `Command` for the macOS keys) and `alt` the Tk name of its Alt key (`Alt`;
`Option` on aqua, the name Tk's own aqua bindings use). Shifted letters as in
`Key.sequences` (task 10.9; equal to it on the primary keys, `#guard`). -/
def Key.seqs (m alt : String) (k : Key) : List String :=
  let mods := (if k.ctrl then "Control-" else "") ++ (if k.alt then alt ++ "-" else "") ++
    (if k.primary then m ++ "-" else "")
  if k.shift && isLetterSym k.sym then
    s!"<{mods}Key-{k.sym.toUpper}>" ::
      (if m == "Command" && k.primary then [s!"<Shift-{mods}Key-{k.sym}>"] else [])
  else if k.shift then [s!"<Shift-{mods}Key-{k.sym}>"]
  else [s!"<{mods}Key-{k.sym}>"]

/-- The sequences of an X11 key (Control, Alt). -/
def Key.x11Seqs (k : Key) : List String := k.seqs "Control" "Alt"

/-- The sequences of a macOS key (Command, Option). -/
def Key.macSeqs (k : Key) : List String := k.seqs "Command" "Option"

/-- The constant script of the action on `.` (as the find bar's buttons). -/
def Action.script : Action → String
  | .findNext => "::leanpdf::emit find next $::leanpdf::query"
  | .findPrev => "::leanpdf::emit find prev $::leanpdf::query"

/-- The quit key, bound also on the text fields that have their own bind tags (the page
field, the find and go-to bars, the FreeText editor), so that it works while typing. -/
def quitKey : Key := primaryKey "q" "Q"

/-- Entry widgets of `Viewer.setupScript` with their own bind tags that get the quit key. -/
def quitEntries : List String := [".bar.pg.e", ".find.e", ".goto.e"]

/-- The fixed entries of the context menu (created in `Viewer.setupScript` with the X11
labels) whose accelerators follow the platform. -/
def popAccelCmds : List Cmd := [.copy, .selectAll, .find, .outline, .back, .forward, .gotoPage]

/-- The constant Tcl script that runs the command. `next`/`prev` move a whole page (the
menu's Previous page lands on the top of the page, as the toolbar button does). -/
def Cmd.script : Cmd → String
  | .openFile => "::leanpdf::emit openFile"
  | .save => "::leanpdf::emit save"
  | .saveAs => "::leanpdf::emit saveAs"
  | .importXfdf => "::leanpdf::emit importXfdf"
  | .exportXfdf => "::leanpdf::emit exportXfdf"
  | .close => "::leanpdf::emit close"
  | .quit => "::leanpdf::emit quit"
  | .undo => "::leanpdf::emit undo"
  | .redo => "::leanpdf::emit redo"
  | .copy => "::leanpdf::emit copy"
  | .selectAll => "::leanpdf::emit selectall"
  | .find => "::leanpdf::showFind"
  | .highlight => "::leanpdf::emit highlight"
  | .addNote => "::leanpdf::emit note"
  | .deleteMark => "::leanpdf::emit markDelete"
  | .hlTool => "::leanpdf::emit hlTool"
  | .showAll => "::leanpdf::emit showAll"
  | .outline => "::leanpdf::emit outlineToggle"
  | .zoomIn => "::leanpdf::emit zoom in"
  | .zoomOut => "::leanpdf::emit zoom out"
  | .actualSize => "::leanpdf::emit zoom actual"
  | .fitPage => "::leanpdf::emit zoom fitpage"
  | .fitWidth => "::leanpdf::emit zoom fitwidth"
  | .rotateCw => "::leanpdf::emit rotate cw"
  | .rotateCcw => "::leanpdf::emit rotate ccw"
  | .scrollPage => "::leanpdf::emit viewMode scroll page"
  | .scrollVertical => "::leanpdf::emit viewMode scroll vertical"
  | .spreadNone => "::leanpdf::emit viewMode spread none"
  | .spreadOdd => "::leanpdf::emit viewMode spread odd"
  | .spreadEven => "::leanpdf::emit viewMode spread even"
  | .prevPage => "::leanpdf::emit prev"
  | .nextPage => "::leanpdf::emit next"
  | .firstPage => "::leanpdf::emit first"
  | .lastPage => "::leanpdf::emit last"
  | .gotoPage => "::leanpdf::showGoto"
  | .back => "::leanpdf::emit back"
  | .forward => "::leanpdf::emit forward"
  | .about => "::leanpdf::about"

/-- Tk path of the menubar. -/
def barPath : String := ".menubar"

/-- Tcl variable holding the current highlight colour (`Marks.Color.name`), shared by the
radio entries of every colour menu. -/
def colorVar : String := "::leanpdf::hlColor"

/-- Script of a colour entry: highlight the selection in the chosen colour, or recolour the
selected mark, or just make it the current colour (`Viewer.highlight`). -/
def colorScript : String := "::leanpdf::emit highlight $::leanpdf::hlColor"

/-- The context-menu variant of a command's script: Add note… takes the point that was
right-clicked (`::leanpdf::popX`/`popY`, window coordinates set when the menu opens). -/
def Cmd.popScript : Cmd → String
  | .addNote => "::leanpdf::emit note $::leanpdf::popX $::leanpdf::popY"
  | c => c.script

/-- Tk path of the context menu. -/
def popPath : String := ".pop"

/-- Index in the context menu of the first mark entry (after Copy, Select All on Page, Find…). -/
def popFirst : Nat := 3

/-- Every key bound on the main window's tag `.` on platform `p`, as (Tk sequence, script):
the X11 keys of every command (plain and Ctrl, on both platforms: the Control bindings stay
on aqua), the actions' X11 keys and, on aqua, the macOS keys of commands and actions. The
`#guard`s below check that no sequence runs two different scripts. -/
def keyTable (p : Platform) : List (String × String) :=
  let x11 := Cmd.all.flatMap (fun c =>
      ((c.key.toList.filter (!·.primary)) ++ c.primaryKeys).flatMap fun k =>
        k.x11Seqs.map (·, c.script)) ++
    Action.all.flatMap fun a => (a.x11Keys.flatMap Key.x11Seqs).map (·, a.script)
  let mac := match p with
    | .aqua => Cmd.all.flatMap (fun c => (c.macKeys.flatMap Key.macSeqs).map (·, c.script)) ++
        Action.all.flatMap fun a => (a.macKeys.flatMap Key.macSeqs).map (·, a.script)
    | .other => []
  x11 ++ mac

/-- Whether no Tk sequence in the list is bound to two different scripts. -/
def conflictFree (t : List (String × String)) : Bool :=
  t.all fun (q, s) => t.all fun (q', s') => q != q' || s == s'

/-- The Tcl script that installs the platform's primary-modifier bindings (run once after
`Viewer.setupScript`; every word through `Tcl.quote`): for every command its `primaryKeys`
on `.`, the quit key on `quitEntries`, the context menu's accelerator labels, the proc
`::leanpdf::primaryBind W KEYSYM SCRIPT` used by widgets created later (FreeText editor,
note popup), and on aqua Command+wheel zoom and `::tk::mac::Quit` (the hook Tk calls for
the application menu's Quit item, a quit from the Dock or at logout) running File → Quit's
script. On X11/Windows the bindings repeat the Control bindings `setupScript` makes. -/
def platformScript (p : Platform) : String :=
  let bindAll (tag : String) (k : Key) (script : String) : List (List String) :=
    (k.sequences p).map fun seq => ["bind", tag, seq, script]
  let cmds := Cmd.all.flatMap fun c =>
    c.primaryKeys.flatMap fun k => k.x11Seqs.map fun q => ["bind", ".", q, c.script]
  -- macOS keys (task 10.9): the commands' and actions' Command keys on `.`, the find actions
  -- also in the find bar (own bind tags; `break` keeps the entry's class bindings out).
  let macs : List (List String) := match p with
    | .aqua =>
      (Cmd.all.flatMap fun c => (c.macKeys.flatMap Key.macSeqs).map fun q => ["bind", ".", q, c.script]) ++
      (Action.all.flatMap fun a => (a.macKeys.flatMap Key.macSeqs).flatMap fun q =>
        [["bind", ".", q, a.script], ["bind", ".find.e", q, a.script ++ "; break"]])
    | .other => []
  let quits := quitEntries.flatMap fun w => bindAll w quitKey Cmd.quit.script
  let pops := popAccelCmds.map fun c =>
    [popPath, "entryconfigure", c.label, "-accelerator", c.accelOn p]
  let aqua : List (List String) := match p with
    | .aqua =>
      [["bind", ".c", "<Command-MouseWheel>", "::leanpdf::wheelZoom %D %x %y; break"],
       ["namespace", "eval", "::tk::mac", ""],
       ["proc", "::tk::mac::Quit", "", Cmd.quit.script],
       ["proc", "tkAboutDialog", "", Cmd.about.script]]
    | .other => []
  -- About (task 10.5): Help -> About LeanPDF everywhere; on aqua also the application menu's.
  let about := ["proc", "::leanpdf::about", "",
    "tk_messageBox -parent . -icon info -type ok -title " ++ Tcl.quote s!"About {appName}" ++
      " -message " ++ Tcl.quote appName ++ " -detail " ++ Tcl.quote aboutText]
  let proc := ["proc", "::leanpdf::primaryBind", "w key script",
    "foreach m " ++ Tcl.quote (Tcl.Word.renderList (p.primaryMods.map .lit)) ++
      " { bind $w <$m-Key-$key> $script }"]
  -- ⌘. cancels a dialog on macOS (task 10.9): the viewer's own dialogs call
  -- `::leanpdf::cancelBind W SCRIPT` beside their Escape binding; a no-op elsewhere.
  let cancel := ["proc", "::leanpdf::cancelBind", "w script", match p with
    | .aqua => "bind $w <Command-Key-period> $script"
    | .other => ""]
  Tcl.Script.render (Tcl.Script.ofStrings (cmds ++ macs ++ quits ++ pops ++ aqua ++ [about, proc, cancel]))

-- The About text (task 19.8, LIN-5): version first, then the licence and both links.
#guard aboutText.startsWith s!"Version {appVersion}\n" &&
  (["Licence: MIT", s!"Source: {sourceUrl}", s!"Store: {storeUrl}"].all fun l =>
    (aboutText.splitOn "\n").contains l)
-- The version is `MAJOR.MINOR.PATCH`, optionally `-SUFFIX` (the shape of the release tags).
#guard match appVersion.splitOn "-" with
  | core :: _ => (core.splitOn ".").length == 3 && (core.splitOn ".").all fun d =>
      !d.isEmpty && d.all Char.isDigit
  | [] => false
#guard Cmd.addNote.popScript != Cmd.addNote.script && Cmd.copy.popScript == Cmd.copy.script
-- Their keys: Ctrl+Z / Ctrl+Shift+Z; on aqua also Command+Z / Command+Shift+Z (Command
-- bindings only on aqua: X11 reads Command as Meta).
#guard Cmd.undo.primaryKeys.flatMap (Key.sequences .other) == ["<Control-Key-z>"] &&
  Cmd.redo.primaryKeys.flatMap (Key.sequences .other) == ["<Control-Key-Z>"]
#guard Cmd.undo.primaryKeys.flatMap (Key.sequences .aqua) == ["<Control-Key-z>", "<Command-Key-z>"] &&
  Cmd.redo.primaryKeys.flatMap (Key.sequences .aqua) ==
    ["<Control-Key-Z>", "<Command-Key-Z>", "<Shift-Command-Key-z>"]
-- Every Control binding stays on aqua and gets a Command twin; none elsewhere.
#guard Cmd.all.all fun c => c.primaryKeys.all fun k =>
  (k.sequences .other).all (fun q => (k.sequences .aqua).contains q) &&
  (k.sequences .aqua).any (fun q => (q.splitOn "Command-").length == 2) &&
  (k.sequences .other).all (fun q => (q.splitOn "Command").length == 1)
#guard Cmd.save.primaryKeys.flatMap (Key.sequences .other) == ["<Control-Key-s>"]
#guard Cmd.save.primaryKeys.flatMap (Key.sequences .aqua) == ["<Control-Key-s>", "<Command-Key-s>"]
#guard Cmd.saveAs.primaryKeys.flatMap (Key.sequences .other) == ["<Control-Key-S>"]
#guard Cmd.saveAs.primaryKeys.flatMap (Key.sequences .aqua) ==
  ["<Control-Key-S>", "<Command-Key-S>", "<Shift-Command-Key-s>"]
#guard Cmd.zoomIn.primaryKeys.flatMap (Key.sequences .aqua) ==
  ["<Control-Key-plus>", "<Command-Key-plus>", "<Control-Key-equal>", "<Command-Key-equal>",
   "<Control-Key-KP_Add>", "<Command-Key-KP_Add>"]
#guard Cmd.back.primaryKeys.isEmpty && (Cmd.highlight.key.map (Key.sequences .aqua)) == some []
-- `Key.seqs` agrees with `Key.sequences` on the primary keys.
#guard Cmd.all.all fun c => c.primaryKeys.all fun k =>
  k.sequences .other == k.x11Seqs && k.sequences .aqua == k.x11Seqs ++ k.macSeqs
#guard Cmd.gotoPage.macKeys.flatMap Key.macSeqs == ["<Option-Command-Key-g>"] &&
  Cmd.outline.macKeys.flatMap Key.macSeqs == ["<Control-Command-Key-s>"] &&
  Cmd.back.macKeys.flatMap Key.macSeqs == ["<Command-Key-bracketleft>"] &&
  Cmd.firstPage.macKeys.flatMap Key.macSeqs == ["<Command-Key-Up>"] &&
  Action.findPrev.macKeys.flatMap Key.macSeqs == ["<Command-Key-G>", "<Shift-Command-Key-g>"]
#guard Cmd.back.key.map Key.x11Seqs == some ["<Alt-Key-Left>"] &&
  Cmd.rotateCcw.key.map Key.x11Seqs == some ["<Key-R>"] &&
  Action.findPrev.x11Keys.flatMap Key.x11Seqs == ["<Shift-Key-F3>"]
-- No key runs two different scripts, on either platform; the macOS table extends the X11 one
-- (the Control bindings stay on aqua) and only by Command sequences.
#guard conflictFree (keyTable .other) && conflictFree (keyTable .aqua)
#guard (keyTable .other).all fun e => (keyTable .aqua).contains e
#guard (keyTable .aqua).all fun e => (keyTable .other).contains e ||
  (e.1.splitOn "Command-").length == 2
#guard (keyTable .other).all fun e => (e.1.splitOn "Command").length == 1
#guard (keyTable .aqua).contains ("<Command-Key-g>", Action.findNext.script) &&
  (keyTable .aqua).contains ("<Control-Key-g>", Cmd.gotoPage.script) &&
  (keyTable .aqua).contains ("<Option-Command-Key-g>", Cmd.gotoPage.script)
-- The script binds each command's own script; aqua adds Command+wheel and the Quit hook.
#guard ((platformScript .other).splitOn "Command").length == 1
#guard ((platformScript .aqua).splitOn "bind . {<Command-Key-s>} {::leanpdf::emit save}").length == 2
#guard ((platformScript .aqua).splitOn "bind . {<Command-Key-S>} {::leanpdf::emit saveAs}").length == 2
#guard ((platformScript .aqua).splitOn "bind . {<Command-Key-q>} {::leanpdf::emit quit}").length == 2
#guard ((platformScript .aqua).splitOn "bind .find.e {<Command-Key-q>} {::leanpdf::emit quit}").length == 2
#guard ((platformScript .aqua).splitOn "proc ::tk::mac::Quit {} {::leanpdf::emit quit}").length == 2
-- Task 10.9 bindings: find next/previous on `.` and in the find bar, Go to page, ⌘. in dialogs.
#guard ((platformScript .aqua).splitOn "bind . {<Command-Key-g>} {::leanpdf::emit find next $::leanpdf::query}").length == 2
#guard ((platformScript .aqua).splitOn "bind .find.e {<Command-Key-G>} {::leanpdf::emit find prev $::leanpdf::query; break}").length == 2
#guard ((platformScript .aqua).splitOn "bind . {<Option-Command-Key-g>} ::leanpdf::showGoto").length == 2
#guard ((platformScript .aqua).splitOn "bind . {<Command-Key-bracketleft>} {::leanpdf::emit back}").length == 2
#guard ((platformScript .aqua).splitOn "proc ::leanpdf::cancelBind {w script} {bind $w <Command-Key-period> $script}").length == 2
#guard ((platformScript .other).splitOn "proc ::leanpdf::cancelBind {w script} {}").length == 2
#guard ((platformScript .aqua).splitOn (".pop entryconfigure Back -accelerator " ++ Tcl.quote "Command-[")).length == 2
#guard ((platformScript .aqua).splitOn ".pop entryconfigure Copy -accelerator Command-C").length == 2
#guard ((platformScript .other).splitOn ".pop entryconfigure Copy -accelerator Ctrl+C").length == 2
#guard ((platformScript .other).splitOn "{foreach m Control { bind $w").length == 2 &&
  ((platformScript .aqua).splitOn "{foreach m {Control Command} { bind $w").length == 2
#guard Platform.ofWindowingSystem "aqua\n" == .aqua && Platform.ofWindowingSystem "x11" == .other &&
  Platform.ofWindowingSystem "win32" == .other

/-! ## The monitor's Tcl check (task 17.6) -/

/-- Whether the reference monitor (`Effect.Policy.check`, the function `Run` applies before
every operation) lets the script `s` through as a `tclScript` operation: no word of it is
`socket`, `open`, `exec`, `file` or `send` (`Effect.Tcl.scriptTokens`), and it has no numeric
backslash escape. The Tcl check reads no monitor state, so the initial monitor stands for
every one. -/
def scriptPasses (s : String) : Bool :=
  match Effect.Policy.check (Effect.Monitor.init {}) (Effect.Op.tclScript s) with
  | .allow => true
  | .refuse _ => false

/-- Whether the reference monitor lets the command of literal words `ws` through as a `tcl`
operation (`Effect.Tcl.wordsTokens`: each word as it is, the command name's tokens, and every
word's tokens when the command evaluates a script, as `-command` and `bind` do). -/
def wordsPass (ws : List String) : Bool :=
  match Effect.Policy.check (Effect.Monitor.init {}) (Effect.Op.tcl ws) with
  | .allow => true
  | .refuse _ => false

-- The check itself: the forbidden words are refused, in a script and in a command.
#guard !scriptPasses "::leanpdf::emit open" && !scriptPasses "rename ::send {}" &&
  !scriptPasses "proc p {file} {}" && !wordsPass ["after", "idle", "::leanpdf::emit open"]
#guard wordsPass [".status", "configure", "-text", "open cancelled"]
-- Every command's script, its context-menu variant and the actions' scripts pass.
#guard Cmd.all.all fun c => scriptPasses c.script && scriptPasses c.popScript
#guard Action.all.all fun a => scriptPasses a.script
#guard scriptPasses colorScript
-- The key bindings, About and the helper procs of both platforms pass.
#guard scriptPasses (platformScript .other) && scriptPasses (platformScript .aqua)
-- The menubar entries `Viewer.buildMenus` creates pass as commands (labels, accelerators and
-- the `-command` script, tokenized deeply because of `-command`).
#guard [Platform.other, .aqua].all fun p => menubar.all fun m =>
  wordsPass [barPath, "add", "cascade", "-label", m.label, "-underline", toString m.underline,
    "-menu", m.path] &&
  m.entries.all fun
    | .cmd c | .check c _ =>
      wordsPass [m.path, "add", "command", "-label", c.label, "-accelerator", c.accelOn p,
        "-underline", toString c.underline, "-variable", (c.radio?.map (·.1)).getD "",
        "-value", (c.radio?.map (·.2)).getD "", "-command", c.script] &&
      wordsPass [popPath, "insert", "3", "command", "-label", c.label, "-accelerator",
        c.accelOn p, "-command", c.popScript]
    | .colors path => wordsPass [m.path, "add", "cascade", "-label", colorsLabel, "-menu", path]
    | .sep => true

/-! ## The files-touched window (task 17.8)

The Tk window of Help → Files touched…; its rows are `panelRows` (`App/Menu/Commands.lean`). The
rows and the summary reach Tcl as data in variables (`Viewer.setVar`), never in script text. -/

/-- The Help menu's Files touched… entry (label, script). Not a `Cmd`: the command table is
exported to the macOS app through the C API (`leanpdf_cmd`), whose shell has its own Files
Touched window (`SRC/NATIVE/macos/App/FilesTouched.swift`), so the Tk viewer appends this entry to the
Help menu after the table's entries (`Viewer.buildMenus`), where it is always enabled. -/
def filesEntry : String × String := ("Files touched...", "::leanpdf::emit filesTouched")

/-- The commands that add `filesEntry` to the Help menu, after a separator. -/
def filesEntryCmds : List (List String) :=
  [[".menubar.help", "add", "separator"],
   [".menubar.help", "add", "command", "-label", filesEntry.1, "-underline", "0", "-command",
    filesEntry.2]]

-- The entry passes the monitor's check, and its label is no command's label.
#guard filesEntryCmds.all wordsPass && scriptPasses filesEntry.2 &&
  !(Cmd.all.map Cmd.label).contains filesEntry.1

/-- Tcl variable holding the panel's rows (a Tcl list; data, set by `Viewer.setVar`). -/
def filesRowsVar : String := "::leanpdf::filesRows"

/-- Tcl variable holding the panel's summary line (data). -/
def filesSumVar : String := "::leanpdf::filesSum"

/-- **The panel's constant script**: the procedure `::leanpdf::filesPanel`, which creates the
window `.files` once (a summary label, a list with scroll bars, a Close button; Escape, ⌘. and
the close button hide it) and fills it from `filesRowsVar` and `filesSumVar` each time it is
shown, so reopening it shows the log as it is then. -/
def filesPanelScript : String := "
proc ::leanpdf::filesPanel {} {
  set w .files
  if {![winfo exists $w]} {
    toplevel $w
    wm title $w {Files touched}
    ttk::label $w.sum -anchor w -justify left
    ttk::label $w.why -anchor w -justify left -wraplength 680 -text {Every path this viewer has read, written or asked about since it started, in order, as its capability monitor logged it. Substitute fonts are read once, at startup.}
    listbox $w.l -width 100 -height 24 -activestyle none -font TkFixedFont -yscrollcommand [list $w.ys set] -xscrollcommand [list $w.xs set]
    ttk::scrollbar $w.ys -orient vertical -command [list $w.l yview]
    ttk::scrollbar $w.xs -orient horizontal -command [list $w.l xview]
    ttk::frame $w.b
    ttk::button $w.b.close -text Close -command [list wm withdraw $w]
    pack $w.b.close -side right -padx 8 -pady 6
    grid $w.why - -sticky ew -padx 8 -pady {8 2}
    grid $w.sum - -sticky ew -padx 8 -pady {2 6}
    grid $w.l $w.ys -sticky nsew
    grid $w.xs x -sticky ew
    grid $w.b - -sticky ew
    grid columnconfigure $w 0 -weight 1
    grid rowconfigure $w 2 -weight 1
    wm protocol $w WM_DELETE_WINDOW [list wm withdraw $w]
    bind $w <Escape> [list wm withdraw $w]
    ::leanpdf::cancelBind $w [list wm withdraw $w]
  }
  $w.l delete 0 end
  $w.l insert end {*}$::leanpdf::filesRows
  $w.sum configure -text $::leanpdf::filesSum
  wm deiconify $w
  raise $w
}
set ::leanpdf::filesRows {}
set ::leanpdf::filesSum {}
"

-- The panel's script passes the monitor's Tcl check.
#guard scriptPasses filesPanelScript && scriptPasses "::leanpdf::filesPanel"

end LeanPdf.Shell.App.Menu
