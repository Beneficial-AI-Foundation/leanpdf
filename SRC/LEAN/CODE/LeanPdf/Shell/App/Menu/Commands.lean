import LeanPdf.Shell.Effect

/-!
# Viewer commands, the menubar and the keys as data (tasks 9.1, 30.10a; Plan.md §6 Phase 9 "Menu bar", §8 native app, §10 `SRC/LEAN/CODE/LeanPdf/Shell/`)

The user commands of the viewer without any Tcl/Tk (unverified shell code, total and checked by
`#guard`s). The part of `App/Menu.lean` that every viewer can use: this module and all it imports
are free of `App/Tcl.lean` and `App/Shim.lean`. The namespace is still `LeanPdf.Shell.App.Menu`. One
`Cmd` per action the user can trigger from the menubar, the toolbar, the context menu or a key; each
has a label, a key per platform and an enabled rule over a small view of the viewer state (`Ctx`).
The Tcl scripts that run the commands (`Cmd.script`), the Tk event sequences and the Tk windows are
in `App/Menu.lean`. The menu paths (`.menubar.file`) and the variable names of check and radio
entries are plain strings here, names that the Tk viewer gives a meaning.

* **Menubar** (`menubar`): File (Open…, Save, Save As… — task 9.5c, Save only with unsaved
  marks —, Import annotations… / Export annotations… — XFDF, task 9.11 —, Close, Quit; Quit goes through the viewer, which asks about unsaved marks), Edit (Undo, Redo — mark edits, task 10.7 —, Copy, Select All on Page
  — the current page's text, Decisions 19.1 (e) —, Highlight
  selection, the Highlight colour cascade, Add note…, Delete mark; marks: task 9.4; the check
  entries Highlight tool and Show all highlights: task 9.8; Find…), View
  (Sidebar, zoom in/out, actual size, fit page/width, rotate, and the view modes of task 9.3 as
  two radio groups after PDF.js: Page / Vertical Scrolling, No / Odd / Even Spreads), Go (previous/next/first/last
  page, Go to page…, Back, Forward). The viewer builds the Tk menus from this list
  (`Viewer.buildMenus`) and keeps every entry's `-state` in step with `Cmd.enabled`
  (`entryStates`, applied only where it changed).
* **Toolbar** (`Toolbar.layout`, task 9.7, rebuilt after PDF.js): its buttons and its
  overflow menu reuse `Cmd` (label, script, rule) so that menubar, toolbar and keys stay one
  vocabulary.
* **Keys stay**: the accelerators shown here are the key bindings of `Viewer.setupScript`
  (Ctrl+O, Ctrl+S, Ctrl+Shift+S, Ctrl+W, Ctrl+Q, Ctrl+C, Ctrl+A, Ctrl+F, F9, `+`, `-`, `0`, `f`, `w`, `r`, `R`,
  PageUp/PageDown, Home/End, Ctrl+G, Alt+Left/Right, `h`, Delete, Ctrl+Z, Ctrl+Shift+Z); a menu accelerator is only a
  label in Tk.
* **Platform keys** (task 9.r3, `Platform`, `Key`): on macOS the labels read `Command-S` (drawn ⌘S).
  Task 10.9 (macOS key conventions, after Preview and the HIG): the Command keys of a command are its
  own list (`Cmd.macKeys`), so a few differ from the Ctrl key — ⌥⌘G Go to page (⌘G / ⇧⌘G are Find
  next / previous, `Action`), ⌘[ / ⌘] Back / Forward, ⌘↑ / ⌘↓ first / last page, ⌃⌘S Sidebar, ⌃⌘H
  Highlight, ⌘R / ⌘L rotate, ⌘9 fit page.
* **The files-touched panel** (task 17.8): the rows of Help → Files touched… (`panelRows`, one
  per entry of the capability monitor's file log), proven to be the trace's file projection
  (`panel_eq_fsOps`).

**The version** (`appVersion`, here since task 30.13): `lakefile.lean` and
`SRC/NATIVE/macos/build.sh` read it from the text of this file.
-/

namespace LeanPdf.Shell.App.Menu

/-- The name the running app presents under (window title, About; task 10.5). The executable
remains `viewer`. -/
def appName : String := "LeanPDF"

/-- The licence the app is distributed under (`LICENSE`; task 19.8). -/
def licence : String := "MIT"

/-- Where the source is (task 19.8). -/
def sourceUrl : String := "https://github.com/Beneficial-AI-Foundation/leanpdf"

/-- The store page (task 19.8): the app's page on VeriApps, the store that lists it (VeriLib,
`https://verilib.org`, issues its certificate). -/
def storeUrl : String := "https://veriapps.org/apps/leanpdf"

/-- The About box's line about the app (task 10.5). -/
def aboutDetail : String := "A PDF viewer built in Lean 4 with a formally verified core."

/-- The About box's text under the version (task 19.8, LIN-5): the line about the app, the
licence and the links to the source and the store page (the macOS About panel's credits, which
show the version above them). -/
def aboutCredits : String :=
  s!"{aboutDetail}\n\nLicence: {licence}\nSource: {sourceUrl}\nStore: {storeUrl}"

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

-- The About text (task 19.8, LIN-5): version first, then the licence and both links.
#guard aboutText.startsWith s!"Version {appVersion}\n" &&
  (["Licence: MIT", s!"Source: {sourceUrl}", s!"Store: {storeUrl}"].all fun l =>
    (aboutText.splitOn "\n").contains l)
-- The version is `MAJOR.MINOR.PATCH`, optionally `-SUFFIX` (the shape of the release tags).
#guard match appVersion.splitOn "-" with
  | core :: _ => (core.splitOn ".").length == 3 && (core.splitOn ".").all fun d =>
      !d.isEmpty && d.all Char.isDigit
  | [] => false

/-- A user command of the viewer. -/
inductive Cmd where
  /-- Open a file (dialog). -/
  | openFile
  /-- Save the unsaved marks into the opened PDF file, which is overwritten after a
  confirmation (task 9.r2; task 9.5c wrote `FILE-annotated.pdf`). -/
  | save
  /-- Save the document with its marks to a chosen file (task 9.5c). -/
  | saveAs
  /-- Import marks from an XFDF file (task 9.11; dialog). -/
  | importXfdf
  /-- Export the marks to an XFDF file (task 9.11; dialog, `STEM.xfdf` proposed). -/
  | exportXfdf
  /-- Close the document (the window stays). -/
  | close
  /-- Quit the viewer. -/
  | quit
  /-- Undo the last mark edit (task 10.7). -/
  | undo
  /-- Redo the last undone mark edit (task 10.7). -/
  | redo
  /-- Copy the selection to the clipboard. -/
  | copy
  /-- Select all text of the current page (labelled "Select All on Page": the selection is per
  page, Decisions 19.1 (e); task 19.8, LIN-6). -/
  | selectAll
  /-- Open the find bar. -/
  | find
  /-- Highlight the selection in the current colour (task 9.4). -/
  | highlight
  /-- Add a note to the selection, or at a page point (task 9.4). -/
  | addNote
  /-- Delete the selected mark (task 9.4). -/
  | deleteMark
  /-- Turn the Highlight tool on or off (task 9.8: with it on, selecting text highlights it;
  its pop-over opens with it). -/
  | hlTool
  /-- Show or hide all highlights (task 9.8, the pop-over's "Show all"). -/
  | showAll
  /-- Show/hide the sidebar (outline, thumbnails, …; task 9.r9: every document has
  thumbnails, so it works without an outline too). -/
  | outline
  /-- Zoom in one step. -/
  | zoomIn
  /-- Zoom out one step. -/
  | zoomOut
  /-- Actual size (100 %). -/
  | actualSize
  /-- Fit the page into the window. -/
  | fitPage
  /-- Fit the page width into the window. -/
  | fitWidth
  /-- Rotate the view 90° clockwise. -/
  | rotateCw
  /-- Rotate the view 90° counter-clockwise. -/
  | rotateCcw
  /-- Scroll mode Page: one page (or spread) at a time (task 9.3, PDF.js "Page Scrolling"). -/
  | scrollPage
  /-- Scroll mode Vertical: all pages stacked, scrolled continuously (task 9.3). -/
  | scrollVertical
  /-- Spread mode None: one page per row (task 9.3). -/
  | spreadNone
  /-- Spread mode Odd: pages 1|2, 3|4, … side by side (task 9.3). -/
  | spreadOdd
  /-- Spread mode Even: page 1 alone, then 2|3, 4|5, … (task 9.3). -/
  | spreadEven
  /-- Previous page. -/
  | prevPage
  /-- Next page. -/
  | nextPage
  /-- First page. -/
  | firstPage
  /-- Last page. -/
  | lastPage
  /-- Open the go-to-page bar. -/
  | gotoPage
  /-- Back in the jump history. -/
  | back
  /-- Forward in the jump history. -/
  | forward
  /-- Help → About LeanPDF (task 10.5): a message box with the app name and a line about it. -/
  | about
  deriving DecidableEq, Repr, Inhabited

/-- Every command, in menubar order. -/
def Cmd.all : List Cmd :=
  [.openFile, .save, .saveAs, .importXfdf, .exportXfdf, .close, .quit, .undo, .redo, .copy, .selectAll, .highlight, .addNote, .deleteMark, .hlTool,
   .showAll, .find, .outline, .zoomIn, .zoomOut,
   .actualSize, .fitPage, .fitWidth, .rotateCw, .rotateCcw, .scrollPage, .scrollVertical,
   .spreadNone, .spreadOdd, .spreadEven, .prevPage, .nextPage, .firstPage,
   .lastPage, .gotoPage, .back, .forward, .about]

/-- Menu label. -/
def Cmd.label : Cmd → String
  | .openFile => "Open..."
  | .save => "Save"
  | .saveAs => "Save As..."
  | .importXfdf => "Import annotations..."
  | .exportXfdf => "Export annotations..."
  | .close => "Close"
  | .quit => "Quit"
  | .undo => "Undo"
  | .redo => "Redo"
  | .copy => "Copy"
  | .selectAll => "Select All on Page"
  | .find => "Find..."
  | .highlight => "Highlight selection"
  | .addNote => "Add note..."
  | .deleteMark => "Delete mark"
  | .hlTool => "Highlight tool"
  | .showAll => "Show all highlights"
  | .outline => "Sidebar"
  | .zoomIn => "Zoom in"
  | .zoomOut => "Zoom out"
  | .actualSize => "Actual size"
  | .fitPage => "Fit page"
  | .fitWidth => "Fit width"
  | .rotateCw => "Rotate right"
  | .rotateCcw => "Rotate left"
  | .scrollPage => "Page Scrolling"
  | .scrollVertical => "Vertical Scrolling"
  | .spreadNone => "No Spreads"
  | .spreadOdd => "Odd Spreads"
  | .spreadEven => "Even Spreads"
  | .prevPage => "Previous page"
  | .nextPage => "Next page"
  | .firstPage => "First page"
  | .lastPage => "Last page"
  | .gotoPage => "Go to page..."
  | .back => "Back"
  | .forward => "Forward"
  | .about => s!"About {appName}"

/-! ## Keys per platform (task 9.r3)

On macOS (Tk's `aqua` windowing system) every accelerator uses the Command key: each
binding with the primary modifier (Control) gets its Command twin, and menu labels take
Tk's aqua accelerator syntax (`Command-S`, `Command-Shift-S`, `Option-Left`), which Tk's
aqua menus draw as ⌘S, ⇧⌘S, ⌥←. Elsewhere (X11, Windows) nothing changes: Control
bindings and `Ctrl+S` labels. A Tk menu's accelerator is only a label on every platform
(on aqua Tk ignores the key equivalents of its own menus and leaves the keys to the
bindings, `tkMacOSXMenu.c` `tkMenuItemInvoke:`), so the bindings of
`App/Menu.lean` (`platformScript`) are what makes the keys work. -/

/-- The windowing system the key mapping is for (`tk windowingsystem`). -/
inductive Platform where
  /-- macOS (`aqua`): Command is the accelerator modifier. -/
  | aqua
  /-- X11 or Windows (`x11`, `win32`): Control. -/
  | other
  deriving DecidableEq, Repr, Inhabited

/-- A key as the user presses it: modifiers, the Tk keysym and the key's name in labels. -/
structure Key where
  /-- With the primary modifier (Ctrl, ⌘ on macOS). -/
  primary : Bool := false
  /-- With Shift. -/
  shift : Bool := false
  /-- With Alt (Option on macOS). -/
  alt : Bool := false
  /-- With the Control key itself beside the primary modifier: only in macOS keys (⌃⌘S;
  task 10.9), where the primary modifier is Command. -/
  ctrl : Bool := false
  /-- Tk keysym; a letter in lower case. -/
  sym : String
  /-- The key's name in accelerator labels (`O`, `+`, `F9`, `PageUp`, `Left`). -/
  shown : String
  deriving DecidableEq, Repr, Inhabited

/-- The accelerator label of a key: `Ctrl+Shift+S`, `Alt+Left` on X11/Windows (as before
task 9.r3); `Command-Shift-S`, `Option-Left` on aqua (Tk's aqua accelerator modifier
names, drawn as ⌘ ⇧ ⌥ glyphs). -/
def Key.label (p : Platform) (k : Key) : String :=
  match p with
  | .other =>
    (if k.primary || k.ctrl then "Ctrl+" else "") ++ (if k.shift then "Shift+" else "") ++
      (if k.alt then "Alt+" else "") ++ k.shown
  | .aqua =>
    (if k.ctrl then "Control-" else "") ++ (if k.primary then "Command-" else "") ++
      (if k.shift then "Shift-" else "") ++ (if k.alt then "Option-" else "") ++ k.shown

/-- A key with the primary modifier. -/
def primaryKey (sym shown : String) (shift : Bool := false) : Key :=
  { primary := true, shift, sym, shown }

/-- A key without modifiers. -/
def plainKey (sym shown : String) : Key :=
  { sym, shown }

/-- The key shown as the command's accelerator on X11/Windows (the bindings of the plain
keys live in `Viewer.setupScript`; a menu accelerator is only a label in Tk). -/
def Cmd.key : Cmd → Option Key
  | .openFile => some (primaryKey "o" "O")
  | .save => some (primaryKey "s" "S")
  | .saveAs => some (primaryKey "s" "S" (shift := true))
  | .close => some (primaryKey "w" "W")
  | .quit => some (primaryKey "q" "Q")
  | .undo => some (primaryKey "z" "Z")
  | .redo => some (primaryKey "z" "Z" (shift := true))
  | .copy => some (primaryKey "c" "C")
  | .selectAll => some (primaryKey "a" "A")
  | .find => some (primaryKey "f" "F")
  | .gotoPage => some (primaryKey "g" "G")
  | .highlight => some (plainKey "h" "H")
  | .deleteMark => some (plainKey "Delete" "Delete")
  | .outline => some (plainKey "F9" "F9")
  | .zoomIn => some (plainKey "plus" "+")
  | .zoomOut => some (plainKey "minus" "-")
  | .actualSize => some (plainKey "0" "0")
  | .fitPage => some (plainKey "f" "F")
  | .fitWidth => some (plainKey "w" "W")
  | .rotateCw => some (plainKey "r" "R")
  | .rotateCcw => some { shift := true, sym := "R", shown := "R" }
  | .prevPage => some (plainKey "Prior" "PageUp")
  | .nextPage => some (plainKey "Next" "PageDown")
  | .firstPage => some (plainKey "Home" "Home")
  | .lastPage => some (plainKey "End" "End")
  | .back => some { alt := true, sym := "Left", shown := "Left" }
  | .forward => some { alt := true, sym := "Right", shown := "Right" }
  | .importXfdf | .exportXfdf | .addNote | .hlTool | .showAll | .scrollPage | .about
  | .scrollVertical | .spreadNone | .spreadOdd | .spreadEven => none

/-- Every primary-modifier key that runs the command from the main window (bound on the
toplevel `.`): its accelerator plus alternatives (`=` and keypad `+` zoom in too). -/
def Cmd.primaryKeys : Cmd → List Key
  | .zoomIn => [primaryKey "plus" "+", primaryKey "equal" "=", primaryKey "KP_Add" "+"]
  | .zoomOut => [primaryKey "minus" "-", primaryKey "KP_Subtract" "-"]
  | .actualSize => [primaryKey "0" "0"]
  | c => match c.key with
    | some k => if k.primary then [k] else []
    | none => []

/-- The Command keys of the command on macOS (task 10.9; `primary` = Command, bound on `.`
by `platformScript` on aqua only, beside the X11 keys, which stay). The first is the menu
accelerator there. By default the Command twins of `primaryKeys` (⌘O, ⌘S, ⇧⌘S, ⌘W, ⌘Q,
⌘C, ⌘A, ⌘F, ⌘+ / ⌘= / ⌘−, ⌘0). Where macOS has its own convention (Preview, HIG) it wins:
Go to page ⌥⌘G (⌘G is Find next, `Action.findNext`), Back / Forward ⌘[ / ⌘], First / Last
page ⌘↑ / ⌘↓, Sidebar ⌃⌘S (the HIG's Show Sidebar), Highlight ⌃⌘H, Rotate right / left
⌘R / ⌘L, Fit page ⌘9 (Preview's Zoom to Fit). The plain keys (`h`, `F9`, `r`, `Home`, …)
work on both platforms. -/
def Cmd.macKeys : Cmd → List Key
  | .gotoPage => [{ primary := true, alt := true, sym := "g", shown := "G" }]
  | .back => [primaryKey "bracketleft" "["]
  | .forward => [primaryKey "bracketright" "]"]
  | .firstPage => [primaryKey "Up" "Up"]
  | .lastPage => [primaryKey "Down" "Down"]
  | .outline => [{ primary := true, ctrl := true, sym := "s", shown := "S" }]
  | .highlight => [{ primary := true, ctrl := true, sym := "h", shown := "H" }]
  | .rotateCw => [primaryKey "r" "R"]
  | .rotateCcw => [primaryKey "l" "L"]
  | .fitPage => [primaryKey "9" "9"]
  | c => c.primaryKeys

/-- The key shown on platform `p`: on aqua the first macOS key (⌘+, ⌘−, ⌘0 for the zoom
commands, the macOS convention, and the keys of `Cmd.macKeys`), else the X11 key (plain keys
such as PageUp or `w` are the same on both). -/
def Cmd.keyOn (p : Platform) (c : Cmd) : Option Key :=
  match p with
  | .aqua => c.macKeys.head?.orElse fun _ => c.key
  | .other => c.key

/-- Accelerator text shown in the menus on platform `p` (empty: none). -/
def Cmd.accelOn (p : Platform) (c : Cmd) : String :=
  ((c.keyOn p).map (Key.label p)).getD ""

/-- Accelerator text on X11/Windows (`accelOn .other`). -/
def Cmd.accel (c : Cmd) : String :=
  c.accelOn .other

/-- Key actions of the main window that are not menubar commands (task 10.9). -/
inductive Action where
  /-- Find the next hit of the find bar's query. -/
  | findNext
  /-- Find the previous hit. -/
  | findPrev
  deriving DecidableEq, Repr, Inhabited

/-- Every key action. -/
def Action.all : List Action := [.findNext, .findPrev]

/-- What the action does (the key table of `SRC/DOC/viewer.md`). -/
def Action.name : Action → String
  | .findNext => "Find next"
  | .findPrev => "Find previous"

/-- The X11 keys (plain, bound in `Viewer.setupScript` on `.` and the find bar): F3 /
Shift+F3 (Ctrl+G is Go to page on X11, as before). -/
def Action.x11Keys : Action → List Key
  | .findNext => [plainKey "F3" "F3"]
  | .findPrev => [{ shift := true, sym := "F3", shown := "F3" }]

/-- The macOS Command keys (bound by `platformScript` on aqua, on `.` and in the find bar):
⌘G / ⇧⌘G, the macOS Find Next / Find Previous. F3 stays. -/
def Action.macKeys : Action → List Key
  | .findNext => [primaryKey "g" "G"]
  | .findPrev => [primaryKey "g" "G" (shift := true)]

/-- Index of the underlined (mnemonic) character of the label. -/
def Cmd.underline : Cmd → Nat
  | .openFile => 0
  | .save => 0
  | .saveAs => 5
  | .importXfdf => 0
  | .exportXfdf => 0
  | .close => 0
  | .quit => 0
  | .undo => 0
  | .redo => 0
  | .copy => 0
  | .selectAll => 7
  | .find => 0
  | .highlight => 0
  | .addNote => 4
  | .deleteMark => 0
  | .hlTool => 10
  | .showAll => 0
  | .outline => 0
  | .zoomIn => 5
  | .zoomOut => 5
  | .actualSize => 0
  | .fitPage => 4
  | .fitWidth => 4
  | .rotateCw => 7
  | .rotateCcw => 7
  | .scrollPage => 5
  | .scrollVertical => 0
  | .spreadNone => 0
  | .spreadOdd => 1
  | .spreadEven => 0
  | .prevPage => 0
  | .nextPage => 0
  | .firstPage => 0
  | .lastPage => 0
  | .gotoPage => 0
  | .back => 0
  | .forward => 0
  | .about => 0

/-- What the enabled rules look at. -/
structure Ctx where
  /-- A document with at least one page is open. -/
  hasDoc : Bool := false
  /-- Current page (0-based). -/
  page : Nat := 0
  /-- Number of pages. -/
  pages : Nat := 0
  /-- Some text is selected. -/
  hasSel : Bool := false
  /-- The document has an outline. -/
  hasOutline : Bool := false
  /-- A mark (highlight or note) is selected (task 9.4). -/
  hasMark : Bool := false
  /-- The back stack is not empty. -/
  canBack : Bool := false
  /-- The forward stack is not empty. -/
  canForward : Bool := false
  /-- There are marks not saved into the file yet (task 9.5c). -/
  dirty : Bool := false
  /-- There is a mark edit to undo (task 10.7). -/
  canUndo : Bool := false
  /-- There is an undone mark edit to redo (task 10.7). -/
  canRedo : Bool := false
  /-- The current page is in the first spread (task 9.3: Previous has nowhere to go in the
  facing modes even when `page > 0`). -/
  onFirst : Bool := false
  /-- The current page is in the last spread (task 9.3). -/
  onLast : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- Whether the command can run in `c` (menu entries and toolbar buttons are disabled
otherwise; the handlers check again, so a key on a disabled command does nothing). -/
def Cmd.enabled (c : Ctx) : Cmd → Bool
  | .openFile | .quit | .about => true
  | .copy | .highlight => c.hasDoc && c.hasSel
  | .deleteMark => c.hasDoc && c.hasMark
  | .undo => c.hasDoc && c.canUndo
  | .redo => c.hasDoc && c.canRedo
  | .save => c.hasDoc && c.dirty
  | .outline => c.hasDoc
  | .prevPage | .firstPage => c.hasDoc && c.page > 0 && !c.onFirst
  | .nextPage | .lastPage => c.hasDoc && c.page + 1 < c.pages && !c.onLast
  | .back => c.hasDoc && c.canBack
  | .forward => c.hasDoc && c.canForward
  | .saveAs | .importXfdf | .exportXfdf | .close | .selectAll | .find | .addNote | .hlTool | .showAll | .zoomIn | .zoomOut | .actualSize | .fitPage | .fitWidth
  | .rotateCw | .rotateCcw | .gotoPage | .scrollPage | .scrollVertical | .spreadNone
  | .spreadOdd | .spreadEven => c.hasDoc

/-- A menu entry. -/
inductive Entry where
  /-- A command entry. -/
  | cmd (c : Cmd)
  /-- A check entry bound to the Tcl variable `var` (the viewer keeps it in step). -/
  | check (c : Cmd) (var : String)
  /-- The highlight-colour cascade `path` (radio entries of `Marks.Color.all`, task 9.4). -/
  | colors (path : String)
  /-- A separator. -/
  | sep
  deriving DecidableEq, Repr, Inhabited

/-- The command of an entry. -/
def Entry.cmd? : Entry → Option Cmd
  | .cmd c | .check c _ => some c
  | .colors _ | .sep => none

/-- One cascade of the menubar. -/
structure Menu where
  /-- Tk path of the menu widget (a child of `.menubar`). -/
  path : String
  /-- Cascade label. -/
  label : String
  /-- Underlined character of the label. -/
  underline : Nat
  /-- Entries, top to bottom. -/
  entries : List Entry
  deriving Repr, Inhabited

/-- Tcl variable that mirrors whether the sidebar is shown (View → Sidebar check). -/
def outlineVar : String := "::leanpdf::outlineOn"

/-- Tcl variable holding the scroll mode (`View.ScrollMode.key`; the View menu's and the
overflow menu's radio entries, task 9.3). -/
def scrollVar : String := "::leanpdf::scrollMode"

/-- Tcl variable holding the spread mode (`View.SpreadMode.key`, task 9.3). -/
def spreadVar : String := "::leanpdf::spreadMode"

/-- The radio variable and value of a view-mode command (task 9.3): the menus show these
commands as radio entries, checked while the mode is on. -/
def Cmd.radio? : Cmd → Option (String × String)
  | .scrollPage => some (scrollVar, "page")
  | .scrollVertical => some (scrollVar, "vertical")
  | .spreadNone => some (spreadVar, "none")
  | .spreadOdd => some (spreadVar, "odd")
  | .spreadEven => some (spreadVar, "even")
  | _ => none

/-- Tcl variable that mirrors whether the Highlight tool is on (Edit → Highlight tool). -/
def hlToolVar : String := "::leanpdf::hlTool"

/-- Tcl variable that mirrors "Show all" (Edit → Show all highlights, the pop-over switch). -/
def showAllVar : String := "::leanpdf::showAll"

/-- The menubar: File / Edit / View / Go / Help. -/
def menubar : List Menu :=
  [ ⟨".menubar.file", "File", 0, [.cmd .openFile, .cmd .save, .cmd .saveAs, .sep, .cmd .importXfdf,
      .cmd .exportXfdf, .sep, .cmd .close, .sep, .cmd .quit]⟩,
    ⟨".menubar.edit", "Edit", 0,
      [.cmd .undo, .cmd .redo, .sep, .cmd .copy, .cmd .selectAll, .sep, .cmd .highlight, .colors ".menubar.edit.hl",
       .cmd .addNote, .cmd .deleteMark, .sep, .check .hlTool hlToolVar,
       .check .showAll showAllVar, .sep, .cmd .find]⟩,
    ⟨".menubar.view", "View", 0,
      [.check .outline outlineVar, .sep, .cmd .zoomIn, .cmd .zoomOut, .cmd .actualSize,
       .cmd .fitPage, .cmd .fitWidth, .sep, .cmd .rotateCw, .cmd .rotateCcw, .sep,
       .cmd .scrollPage, .cmd .scrollVertical, .sep, .cmd .spreadNone, .cmd .spreadOdd,
       .cmd .spreadEven]⟩,
    ⟨".menubar.go", "Go", 0,
      [.cmd .prevPage, .cmd .nextPage, .cmd .firstPage, .cmd .lastPage, .sep, .cmd .gotoPage,
       .sep, .cmd .back, .cmd .forward]⟩,
    ⟨".menubar.help", "Help", 0, [.cmd .about]⟩ ]

/-- Label of the highlight-colour cascades (Edit menu, context menu). -/
def colorsLabel : String := "Highlight colour"

/-- Label of the highlight-colour cascade in the context menu (Plan: "Highlight (color
submenu)"). -/
def popColorsLabel : String := "Highlight"

/-- The mark entries of the context menu, appended after Copy / Select All on Page / Find…: a
separator, the Highlight colour cascade (`.pop.hl`), Add note…, Delete mark. -/
def popupMarks : List Entry :=
  [.sep, .colors ".pop.hl", .cmd .addNote, .cmd .deleteMark]

/-- Every command entry of the menubar as (menu path, entry index, command); the index counts
separators, as Tk's menu indices do (menus have no tear-off entry). -/
def entryList : List (String × Nat × Cmd) :=
  menubar.flatMap fun m =>
    (List.range m.entries.length).zip m.entries |>.filterMap fun (i, e) =>
      e.cmd?.map fun c => (m.path, i, c)

/-- The enabled state of every menubar entry (`entryList` order) in `c` (the toolbar adds its
buttons and the overflow menu: `Toolbar.states`). -/
def entryStates (c : Ctx) : List Bool :=
  entryList.map (fun (_, _, k) => k.enabled c)

/-- Where `cmd` sits in the menubar: menu path and entry index. -/
def locate (cmd : Cmd) : Option (String × Nat) :=
  (entryList.find? (·.2.2 == cmd)).map fun (p, i, _) => (p, i)

/-- A display text naming keys the X11 way (status messages, tooltips: `Ctrl+O`) in the
platform's form: on aqua the macOS glyphs (`⌘O`, `⇧⌘S`, `⌥`). -/
def Platform.keyText (p : Platform) (s : String) : String :=
  match p with
  | .other => s
  | .aqua => (((s.replace "Ctrl+Shift+" "⇧⌘").replace "Ctrl+" "⌘").replace "Alt+" "⌥").replace
      "(F9)" "(⌃⌘S)"

-- Every command is in the menubar exactly once.
#guard Cmd.all.all fun c => (entryList.filter (·.2.2 == c)).length == 1
#guard entryList.length == Cmd.all.length
-- Labels are unique (Tk's `invoke {Label}` finds entries by label).
#guard (Cmd.all.map Cmd.label).eraseDups.length == Cmd.all.length
-- Mnemonics point into the label.
#guard Cmd.all.all fun c => c.underline < c.label.length
#guard appName == "LeanPDF" && Cmd.about.label == "About LeanPDF"
-- Select all is per page and says so (Decisions 19.1 (e), LIN-6).
#guard Cmd.selectAll.label == "Select All on Page"
#guard menubar.map (·.label) == ["File", "Edit", "View", "Go", "Help"]
-- Separators count in Tk indices.
#guard locate .quit == some (".menubar.file", 9)
#guard locate .importXfdf == some (".menubar.file", 4) && locate .exportXfdf == some (".menubar.file", 5)
#guard locate .save == some (".menubar.file", 1) && locate .saveAs == some (".menubar.file", 2)
#guard locate .back == some (".menubar.go", 7)
#guard locate .zoomIn == some (".menubar.view", 2)
#guard locate .highlight == some (".menubar.edit", 6)
#guard locate .deleteMark == some (".menubar.edit", 9)
#guard locate .hlTool == some (".menubar.edit", 11)
#guard locate .showAll == some (".menubar.edit", 12)
#guard locate .find == some (".menubar.edit", 14)
#guard locate .undo == some (".menubar.edit", 0) && locate .redo == some (".menubar.edit", 1)
-- Enabled rules.
#guard (Cmd.all.filter (Cmd.enabled {})) == [.openFile, .quit, .about]
#guard let c : Ctx := { hasDoc := true, page := 0, pages := 3 }
  !Cmd.prevPage.enabled c && !Cmd.firstPage.enabled c && Cmd.nextPage.enabled c &&
  Cmd.lastPage.enabled c && !Cmd.copy.enabled c && Cmd.outline.enabled c &&
  !Cmd.back.enabled c && Cmd.zoomIn.enabled c && !Cmd.highlight.enabled c &&
  Cmd.addNote.enabled c && !Cmd.deleteMark.enabled c && Cmd.hlTool.enabled c &&
  Cmd.showAll.enabled c
#guard let c : Ctx :=
    { hasDoc := true, page := 2, pages := 3, hasSel := true, hasOutline := true, canBack := true }
  Cmd.prevPage.enabled c && !Cmd.nextPage.enabled c && !Cmd.lastPage.enabled c &&
  Cmd.copy.enabled c && Cmd.outline.enabled c && Cmd.back.enabled c && !Cmd.forward.enabled c &&
  Cmd.highlight.enabled c
#guard Cmd.deleteMark.enabled { hasDoc := true, pages := 1, hasMark := true }
-- Undo / Redo (task 10.7) need a document and a step in their direction.
#guard !Cmd.undo.enabled { hasDoc := true, pages := 1 } && !Cmd.redo.enabled { hasDoc := true, pages := 1 } &&
  Cmd.undo.enabled { hasDoc := true, pages := 1, canUndo := true } &&
  Cmd.redo.enabled { hasDoc := true, pages := 1, canRedo := true } && !Cmd.undo.enabled { canUndo := true }
#guard Cmd.undo.accelOn .aqua == "Command-Z" && Cmd.redo.accelOn .aqua == "Command-Shift-Z"
-- Save needs unsaved marks; Save As only a document.
#guard !Cmd.save.enabled { hasDoc := true, pages := 1 } && Cmd.saveAs.enabled { hasDoc := true, pages := 1 } &&
  Cmd.save.enabled { hasDoc := true, pages := 1, dirty := true } && !Cmd.saveAs.enabled {}
-- XFDF import/export (task 9.11) need a document only.
#guard Cmd.importXfdf.enabled { hasDoc := true, pages := 1 } && Cmd.exportXfdf.enabled { hasDoc := true, pages := 1 } &&
  !Cmd.importXfdf.enabled {} && !Cmd.exportXfdf.enabled {}
-- A one-page document: no paging either way.
#guard let c : Ctx := { hasDoc := true, page := 0, pages := 1 }
  !Cmd.prevPage.enabled c && !Cmd.nextPage.enabled c
#guard (entryStates {}).length == entryList.length
-- View modes (task 9.3): radio entries at the end of the View menu, two groups.
#guard locate .scrollVertical == some (".menubar.view", 12) && locate .spreadEven == some (".menubar.view", 16)
#guard (Cmd.all.filter (·.radio?.isSome)).map (·.radio?.map Prod.fst) ==
  [some scrollVar, some scrollVar, some spreadVar, some spreadVar, some spreadVar]
-- In the facing modes Previous/Next follow the spreads, not only the page number.
#guard let c : Ctx := { hasDoc := true, page := 1, pages := 4, onFirst := true }
  !Cmd.prevPage.enabled c && !Cmd.firstPage.enabled c && Cmd.nextPage.enabled c
#guard let c : Ctx := { hasDoc := true, page := 2, pages := 4, onLast := true }
  !Cmd.nextPage.enabled c && !Cmd.lastPage.enabled c && Cmd.prevPage.enabled c

-- Keys per platform (task 9.r3). The X11/Windows labels are the ones before 9.r3.
#guard Cmd.all.map Cmd.accel ==
  ["Ctrl+O", "Ctrl+S", "Ctrl+Shift+S", "", "", "Ctrl+W", "Ctrl+Q", "Ctrl+Z", "Ctrl+Shift+Z", "Ctrl+C", "Ctrl+A", "H", "",
   "Delete", "", "", "Ctrl+F", "F9", "+", "-", "0", "F", "W", "R", "Shift+R", "", "", "", "",
   "", "PageUp", "PageDown", "Home", "End", "Ctrl+G", "Alt+Left", "Alt+Right", ""]
-- aqua: Command labels (Tk draws them as ⌘S, ⇧⌘S, ⌥←).
#guard Cmd.save.accelOn .aqua == "Command-S" && Cmd.saveAs.accelOn .aqua == "Command-Shift-S" &&
  Cmd.openFile.accelOn .aqua == "Command-O" && Cmd.find.accelOn .aqua == "Command-F" &&
  Cmd.copy.accelOn .aqua == "Command-C" && Cmd.selectAll.accelOn .aqua == "Command-A" &&
  Cmd.quit.accelOn .aqua == "Command-Q" && Cmd.close.accelOn .aqua == "Command-W" &&
  Cmd.gotoPage.accelOn .aqua == "Command-Option-G"
#guard Cmd.zoomIn.accelOn .aqua == "Command-+" && Cmd.zoomOut.accelOn .aqua == "Command--" &&
  Cmd.actualSize.accelOn .aqua == "Command-0"
-- macOS conventions (task 10.9; Preview, HIG).
#guard Cmd.back.accelOn .aqua == "Command-[" && Cmd.forward.accelOn .aqua == "Command-]" &&
  Cmd.rotateCw.accelOn .aqua == "Command-R" && Cmd.rotateCcw.accelOn .aqua == "Command-L" &&
  Cmd.outline.accelOn .aqua == "Control-Command-S" &&
  Cmd.highlight.accelOn .aqua == "Control-Command-H" &&
  Cmd.firstPage.accelOn .aqua == "Command-Up" && Cmd.lastPage.accelOn .aqua == "Command-Down" &&
  Cmd.fitPage.accelOn .aqua == "Command-9" && Cmd.fitWidth.accelOn .aqua == "W" &&
  Cmd.prevPage.accelOn .aqua == "PageUp" && Cmd.deleteMark.accelOn .aqua == "Delete"
-- Every command with a key on X11 has one on macOS, and the reverse.
#guard Cmd.all.all fun c => (c.keyOn .aqua).isSome == c.key.isSome
-- No Ctrl label on aqua, no Command label elsewhere.
#guard Cmd.all.all fun c => !((c.accelOn .aqua).startsWith "Ctrl") &&
  !((c.accelOn .other).startsWith "Command")
-- Exactly the commands with Control bindings on `.` in `Viewer.setupScript`.
#guard (Cmd.all.filter (!·.primaryKeys.isEmpty)) ==
  [.openFile, .save, .saveAs, .close, .quit, .undo, .redo, .copy, .selectAll, .find, .zoomIn, .zoomOut,
   .actualSize, .gotoPage]
#guard Cmd.all.all fun c => c.primaryKeys.all (·.primary)
-- Task 10.9: every command with a Ctrl key has Command keys on macOS (its twin, or the macOS
-- convention), and every macOS key uses Command.
#guard Cmd.all.all fun c => c.primaryKeys.isEmpty || !c.macKeys.isEmpty
#guard Cmd.all.all fun c => c.macKeys.all (·.primary)
#guard Action.all.all fun a => a.macKeys.all (·.primary) && a.x11Keys.all (!·.primary)
#guard (Cmd.all.filter fun c => c.macKeys != c.primaryKeys) ==
  [.highlight, .outline, .fitPage, .rotateCw, .rotateCcw, .firstPage, .lastPage, .gotoPage,
   .back, .forward]
#guard Platform.aqua.keyText "Save (Ctrl+S)" == "Save (⌘S)" &&
  Platform.aqua.keyText "Press Ctrl+Shift+S" == "Press ⇧⌘S" &&
  Platform.other.keyText "Save (Ctrl+S)" == "Save (Ctrl+S)"
#guard Platform.aqua.keyText "Toggle sidebar (F9)" == "Toggle sidebar (⌃⌘S)" &&
  Platform.other.keyText "Toggle sidebar (F9)" == "Toggle sidebar (F9)"

/-! ## The files-touched panel (task 17.8)

Help → Files touched… shows the capability monitor's file log (`Effect.Monitor.log`, read by
the passive operation `Effect.Op.filesTouched`). The window's list is `panelRows log`: one row
per log entry, in order, numbered from 1 (the sequence number of the access), with the kind and
the path. By `panel_eq_fsOps` the rows are those of the trace's file projection
(`Effect.filesTouched_eq_fsOps`), so the panel lists every file the viewer touched, the
substitute fonts read at startup included. The rows and the summary reach Tcl as data in
variables (`Viewer.setVar`), never in script text. -/

/-- The panel's name of a log entry's kind. -/
def kindName : Effect.FileKind → String
  | .read => "read"
  | .write => "write"
  | .mkdir => "created folder"
  | .query => "query"
  | .font => "font (startup)"
  | .list => "list"
  | .authority => "X authority"

/-- Row `i` (0-based) of the panel: `N  KIND  PATH`, `N = i + 1`. -/
def panelRow (i : Nat) (e : Effect.FileEntry) : String :=
  let n := toString (i + 1)
  let k := kindName e.kind
  String.ofList (List.replicate (4 - min 4 n.length) ' ') ++ n ++ "  " ++ k ++
    String.ofList (List.replicate (14 - min 14 k.length) ' ') ++ "  " ++ e.path

/-- **The panel's rows**: one per log entry, in order. -/
def panelRows (log : List Effect.FileEntry) : List String :=
  log.mapIdx panelRow

/-- The panel's summary line: how many entries of each kind (the startup fonts as one count). Listed
folders and the X authority file, which only the lean-gtk viewer can have, are named when there are
any. -/
def panelSummary (log : List Effect.FileEntry) : String :=
  let n (k : Effect.FileKind) := (log.filter (·.kind == k)).length
  s!"{log.length} entries: {n .font} font files read at startup, {n .read} reads, " ++
    s!"{n .write} writes, {n .mkdir} folders created, {n .query} queries" ++
    (if n .list == 0 then "" else s!", {n .list} folders listed") ++
    (if n .authority == 0 then "" else ", the X authority file read at startup")

/-- The panel has exactly one row per log entry. -/
theorem panelRows_length (log : List Effect.FileEntry) : (panelRows log).length = log.length := by
  simp [panelRows]

/-- Row `i` of the panel renders entry `i` of the log. -/
theorem panelRows_getElem (log : List Effect.FileEntry) (i : Nat)
    (h : i < (panelRows log).length) :
    (panelRows log)[i] = panelRow i (log[i]'(by simpa [panelRows_length] using h)) := by
  simp [panelRows]

/-- **The panel is the trace's file projection**: in every reachable configuration of every
`App` program, the rows rendered from the monitor's log are the rows of the trace's file
operations (`Effect.filesTouched_eq_fsOps`). -/
theorem panel_eq_fsOps {α : Type} (mc : Effect.MonitorConfig) (p : Effect.App α)
    (c : Effect.Config) (hr : Effect.App.Reach mc p c) :
    panelRows c.mon.log = panelRows (c.trace.flatMap Effect.Event.files) := by
  rw [Effect.filesTouched_eq_fsOps mc p c hr]

#guard panelRows [⟨.font, "/f/a.t1"⟩, ⟨.read, "/d/open file.pdf"⟩, ⟨.write, "/d/c.pdf"⟩] ==
  ["   1  font (startup)  /f/a.t1", "   2  read            /d/open file.pdf",
   "   3  write           /d/c.pdf"]
#guard panelSummary [⟨.font, "a"⟩, ⟨.font, "b"⟩, ⟨.read, "c"⟩] ==
  "3 entries: 2 font files read at startup, 1 reads, 0 writes, 0 folders created, 0 queries"
#guard panelSummary [⟨.authority, "a"⟩, ⟨.list, "b"⟩, ⟨.list, "c"⟩] ==
  "3 entries: 0 font files read at startup, 0 reads, 0 writes, 0 folders created, 0 queries, " ++
    "2 folders listed, the X authority file read at startup"
#guard panelRows [⟨.authority, "/h/.Xauthority"⟩, ⟨.list, "/h"⟩] ==
  ["   1  X authority     /h/.Xauthority", "   2  list            /h"]

end LeanPdf.Shell.App.Menu
