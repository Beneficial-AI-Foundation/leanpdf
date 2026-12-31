import LeanPdf.Core.Error
import LeanPdf.Core.Font.Std14
import LeanPdf.Shell.App.Links

/-!
# The effect layer: capabilities, operations, programs, the reference monitor (task 17.3)

Plan.md §6 "Phase 17 — Capability theorems"; ledger Decisions "2026-12-10 (17.1)" §1–§5.

The shell's effects become Lean values. A program is an `App α`, a deep embedding with
`pure`, `bind`, `op`, `throw` and `tryCatch` constructors over the signature `Op`: one
constructor per primitive the shell may perform. `Op.cap` maps each primitive to its
`Capability`; the enum *includes* `camera`, `microphone` and `network`, and `no_camera`,
`no_microphone`, `no_network` prove that no operation maps to them.

The **reference monitor** `Policy.check` is a pure function of a `Monitor` state and an
operation. The interpreter (`LeanPdf.Shell.Run`) applies it before every primitive and does
not perform a refused one; the model semantics `App.Reach` (a relation over configurations of
threads, with an oracle for every result, Tk callbacks and forked tasks as more threads)
applies exactly the same check. The policy theorems therefore hold **for every `App`
program**, whatever its event order or nesting:

* `fs_ops_user_justified`: every file read names a grant minted earlier in the trace by an
  open or save dialog, a file dropped on the window, a file that macOS hands to the viewer because
  the user opened it with the app, an overwrite confirmation or the command line (in the lean-gtk viewer also by its own report of what the user chose, below); every write
  names a
  writable grant (save dialog, confirmation, inspector command-line output, or a file directly
  inside an output directory); every metadata query names a granted path, its folder, or a
  resolved name of an allowed query; the startup font read happens only before the first
  event handler is installed (or confinement, or `endStartup`), and so does the read of the X
  authority file; a folder is listed only for an open file chooser. `fs_ops_covered`: every
  operation with a file-system capability is one of these, so there is no delete.
* `tclStream_safe`: no `tcl`/`tclScript` operation in any trace contains `socket`, `open`,
  `exec`, `file` or `send` as a Tcl word (`Tcl.forbidden`, conservative tokenizer
  `Tcl.scriptTokens`).
* `openUri_confirmed` (task 28.17): every web address handed to the browser is one that
  `Links.openable` accepts (`http`/`https`, printable) and that the user confirmed earlier in the
  trace, as exactly that text, each confirmation serving for one opening; in the lean-gtk viewer the
  confirmation is its own report (`web_address_confirmed_tk`: not in the others). `browser_ops_covered`:
  no other operation has the `browser` capability.
* `filesTouched_eq_fsOps`: the monitor's file log is the trace's file projection; the passive
  `Op.filesTouched` reads it for the viewer's panel without changing it
  (`filesTouched_log_unchanged`, task 17.8).

**Two window toolkits** (tasks 30.7a, 30.7b, `SRC/DOC/gtk-shell-design.md` §5). `MonitorConfig.toolkit` says
which one an executable has, and `Policy.check` first asks whether the operation belongs to it
(`Op.fits`). The Tk viewer, the inspector and the worker have `tk`, the default: every operation of
the lean-gtk viewer's window is refused for them (`other_toolkit_never_issued`,
`tk_no_display_op`). The lean-gtk viewer has `leanGtk`, for which every Tk operation is refused and
the window is a connection to the local display (`display_ops_local`).

**Who says "the user chose this file"** (task 30.7b, design note §5.4). In the Tk viewer the
interpreter returns a dialog's answer. The lean-gtk viewer draws its file chooser and its questions in
its own window on every system, except the file panels of macOS and Windows. There the program itself
states the answer (`Op.windowAnswer`, `UserMint.inWindow`). The monitor checks only that the answer was
on offer (`Monitor.mayAnswer`), not that a person gave it, and it has nothing to check a dropped file
against. That the program reports only what the user confirmed is for theorems about that program.

The lists of `Monitor` are for the proofs. The interpreter holds the same state as an `Effect.Live`
(`Shell/Effect/Live.lean`, task 29.23a), proved equal, so that a long session stays fast.

This module follows the Core rules: pure, no `partial`, no `!`, no `sorry`.
-/

namespace LeanPdf.Shell.Effect

open LeanPdf LeanPdf.Core.Font

/-! ## Capabilities and grants -/

/-- What an operation can do to the world (Decisions 17.1 §2). The last three exist so that
their absence is a statement: no `Op` maps to them. -/
inductive Capability where
  /-- Read a file's contents. -/
  | fsRead
  /-- Write a file (or create a directory). -/
  | fsWrite
  /-- Ask about a path (exists, is a folder, resolved name, writable). -/
  | fsMeta
  /-- Tcl/Tk: scripts, photo images, dialogs, the event loop. -/
  | ui
  /-- Our own document worker: spawn, send, receive, kill. -/
  | worker
  /-- The process's standard streams. -/
  | stdio
  /-- Monotonic time and sleeping. -/
  | clock
  /-- The date and the time of day (`Op.currentDate` only). It is not `clock`, which counts from an unknown
  moment: a date in a file tells its reader when the user was at work. -/
  | date
  /-- Randomness from the operating system. -/
  | random
  /-- Environment variables (a fixed set) and the command line. -/
  | env
  /-- Exit, tasks, references, startup phase and self-confinement. -/
  | lifecycle
  /-- Hand a web address to the system's web browser, another program (`Op.openUri` only,
  `browser_ops_covered`). It is not `network`: the browser connects, this program does not. -/
  | browser
  /-- The window of the lean-gtk viewer: the connection to the local display server, or the calls of
  the macOS and Windows window shims. -/
  | display
  /-- A camera. No operation has it (`no_camera`). -/
  | camera
  /-- A microphone. No operation has it (`no_microphone`). -/
  | microphone
  /-- The network. No operation has it (`no_network`). -/
  | network
  deriving DecidableEq, Repr

/-- Where a grant comes from. -/
inductive Source where
  /-- An open dialog's answer (readable). -/
  | openDialog
  /-- A save dialog's answer (writable). -/
  | saveDialog
  /-- An overwrite confirmation of an opened file (`Op.askChoice`; writable). -/
  | confirmed
  /-- A path named on the command line (readable). -/
  | cli
  /-- An output path named on the command line of the inspector (writable). -/
  | cliOutput
  /-- A file dropped on the window (`Op.takeDrop`; readable only, so writing into it needs a
  confirmation, as for a file from the open dialog). -/
  | drop
  /-- A file that macOS hands to the lean-gtk viewer because the user opened it with the app: a double click in the
  Finder, Open With, the Dock icon, `open -a` (`NativeDrop.opened`; readable only, as a dropped one). -/
  | handed
  deriving DecidableEq, Repr

/-- A **grant**: permission to touch `path`. Any value can be built, but the monitor only
honours grants it minted itself (`Monitor.grants`). -/
structure Grant where
  /-- The path. -/
  path : String
  /-- Where it came from. -/
  source : Source
  deriving DecidableEq, Repr

/-- Whether a grant allows writing. -/
def Grant.writable (g : Grant) : Bool :=
  match g.source with
  | .saveDialog | .confirmed | .cliOutput => true
  | .openDialog | .cli | .drop | .handed => false

/-- The folder of `path` (`.` when it has none); `Viewer.dirOf`. -/
def parentOf (path : String) : String :=
  match (path : System.FilePath).parent with
  | some d => if d.toString.isEmpty then "." else d.toString
  | none => "."

#guard parentOf "paper.pdf" == "." && parentOf "/tmp/x/paper.pdf" == "/tmp/x"

/-- `isChildPath` with the rules of Windows (`windows`) or of the other systems. Windows also reads `\\` between the parts
of a path, `:` before the name of a stream or behind a drive, and drops dots and spaces at the end of a name (`.. ` is the
folder above), so there a name with any of these is refused. -/
def isChildOn (windows : Bool) (dir p : String) : Bool :=
  let pre := (dir ++ "/").toList
  let cs := p.toList
  if pre.isPrefixOf cs then
    let rest := cs.drop pre.length
    !rest.isEmpty && !rest.contains '/' && rest != ['.'] && rest != ['.', '.'] &&
      !(windows && (rest.any (fun c => c == '\\' || c == ':') || rest.getLast?.any fun c => c == '.' || c == ' '))
  else false

/-- Whether `p` names a file directly inside the folder `dir`: `dir/NAME` with `NAME`
non-empty, without `/`, and neither `.` nor `..`; on Windows see `isChildOn`. -/
def isChildPath (dir p : String) : Bool := isChildOn System.Platform.isWindows dir p

#guard ["a\\..\\..\\b", "a:b", ".. ", "...", "a.pdf ", "C:"].all fun n => !isChildOn true "C:/d" ("C:/d/" ++ n) && isChildOn false "/d" ("/d/" ++ n)
#guard isChildOn true "C:/d" "C:/d/a b.pdf" && isChildOn true "C:" "C:/a.pdf" && isChildOn true "//s/t" "//s/t/a.pdf"

#guard isChildPath "out" "out/page-1.svg" && !isChildPath "out" "out/a/b" &&
  !isChildPath "out" "out/.." && !isChildPath "out" "out/" && !isChildPath "out" "outx/a"

/-- `name` with the extension `ext` added unless it already ends in `.ext` (ignoring case);
`Save.withExt`. -/
def withExt (name ext : String) : String :=
  if name.toLower.endsWith ("." ++ ext.toLower) then name else s!"{name}.{ext}"

#guard withExt "/d/a" "pdf" == "/d/a.pdf" && withExt "/d/a.PDF" "pdf" == "/d/a.PDF"

/-- A metadata query. -/
inductive MetaQuery where
  /-- Whether the path exists. -/
  | pathExists
  /-- Whether it is a folder. -/
  | isDir
  /-- Its resolved absolute name (`IO.FS.realPath`; throws when it does not exist). -/
  | realPath
  /-- Whether it is writable (by this process). -/
  | writable
  /-- Its size in bytes (`System.FilePath.metadata`; throws when it does not exist). -/
  | size
  deriving DecidableEq, Repr

/-- The answer type of a metadata query. -/
def MetaQuery.Result : MetaQuery → Type
  | .realPath => String
  | .pathExists | .isDir | .writable => Bool
  | .size => Nat

/-- The environment variables a program may read (a fixed set; Decisions 17.1 §3). The
test-only knobs of `viewer-test` (`LEANPDF_VIEWER_PLATFORM`, `LEANPDF_WORKER_DEADLINE_MS`,
task 17.4a) are not in it: the shipped executables must not even contain their names. -/
inductive EnvKey where
  /-- `HOME`. -/
  | home
  /-- `LEANPDF_FONT_DIR`. -/
  | fontDir
  /-- `LEANPDF_SUBST_FONTS`. -/
  | substFonts
  /-- `LEANPDF_PAGE`. -/
  | page
  /-- `LEANPDF_RASTER_DIR` (an inspector output folder). -/
  | rasterDir
  /-- `LEANPDF_RASTER_FORMAT`. -/
  | rasterFormat
  /-- `LEANPDF_STREAM`. -/
  | stream
  /-- `LEANPDF_STREAM_OUT` (an inspector output file). -/
  | streamOut
  /-- `LEANPDF_SVG_DIR` (an inspector output folder). -/
  | svgDir
  /-- `LEANPDF_SVG_TEXT`. -/
  | svgText
  /-- `LEANPDF_TEXT_GLYPHS`. -/
  | textGlyphs
  /-- `LEANPDF_DPI` (the inspector's `raster` view). -/
  | dpi
  /-- `LEANPDF_VIEWER_GEOMETRY`. -/
  | viewerGeometry
  /-- `LEANPDF_VIEWER_VIEW`. -/
  | viewerView
  /-- `LEANPDF_VIEWER_WORKER`. -/
  | viewerWorker
  /-- `DISPLAY` (the lean-gtk viewer on Linux only, `Op.fits`). -/
  | display
  deriving DecidableEq, Repr

/-- The variable's name. -/
def EnvKey.name : EnvKey → String
  | .home => "HOME"
  | .fontDir => "LEANPDF_FONT_DIR"
  | .substFonts => "LEANPDF_SUBST_FONTS"
  | .page => "LEANPDF_PAGE"
  | .rasterDir => "LEANPDF_RASTER_DIR"
  | .rasterFormat => "LEANPDF_RASTER_FORMAT"
  | .stream => "LEANPDF_STREAM"
  | .streamOut => "LEANPDF_STREAM_OUT"
  | .svgDir => "LEANPDF_SVG_DIR"
  | .svgText => "LEANPDF_SVG_TEXT"
  | .textGlyphs => "LEANPDF_TEXT_GLYPHS"
  | .dpi => "LEANPDF_DPI"
  | .viewerGeometry => "LEANPDF_VIEWER_GEOMETRY"
  | .viewerView => "LEANPDF_VIEWER_VIEW"
  | .viewerWorker => "LEANPDF_VIEWER_WORKER"
  | .display => "DISPLAY"

/-- Whether the variable names an inspector output path (its value may become a writable
command-line grant, `Op.cliGrant`). -/
def EnvKey.isOutput : EnvKey → Bool
  | .rasterDir | .streamOut | .svgDir => true
  | _ => false

/-- A file dialog (`tk_getOpenFile` / `tk_getSaveFile`, rendered by the interpreter's
backend). -/
structure DialogSpec where
  /-- The window title. -/
  title : String
  /-- `-initialdir`. -/
  initialDir : Option String := none
  /-- `-initialfile` (save dialogs). -/
  initialFile : Option String := none
  /-- Further Tk options (`-filetypes …`, `Save.saveDialogOptions`), passed as quoted words. -/
  options : List String := []
  /-- Save dialogs: the extension the program adds when the answer lacks it
  (`withExt`); the monitor grants that name too. -/
  ext : Option String := none
  /-- Which of the program's dialogs this is (e.g. `saveAs`, `attachment`, `xfdfExport`); a
  backend may route it to its own Tcl procedure. -/
  kind : String := ""
  deriving Repr

/-- A choice dialog (`::leanpdf::choose`): buttons `(key, label)`, the default and cancel
keys; answering `grantKey` with a target confirms writing into that target. -/
structure ChoiceSpec where
  /-- The window title. -/
  title : String
  /-- The question. -/
  msg : String
  /-- The default key. -/
  dflt : String
  /-- The key of Escape and the close button. -/
  cancel : String := "cancel"
  /-- The buttons, in display order. -/
  buttons : List (String × String)
  /-- The key that authorizes writing into the target. -/
  grantKey : String
  /-- Which of the program's questions this is (e.g. `yesno`: a two-button message box); a
  backend may render it its own way. -/
  kind : String := ""
  deriving Repr

/-- The substitute-font search (`Fonts.SearchConfig`, `Worker.workerFaces`). -/
structure FontReq where
  /-- The home folder (`~/Library/Fonts`). -/
  home : Option String := none
  /-- Further font folders (`$LEANPDF_FONT_DIR`, the worker's `--font-dir=`). -/
  userDirs : List String := []
  /-- No substitute fonts at all. -/
  noSubst : Bool := false
  /-- Also fonts for the scripts that the toolkit's own fonts do not have (`Fonts.scriptFiles`). -/
  scripts : Bool := false
  deriving Repr

/-- A substitute face found at startup (`Fonts.Found`). -/
structure FontFace where
  /-- The standard-14 face. -/
  face : Std14
  /-- The file. -/
  path : String
  /-- Its contents. -/
  bytes : ByteArray
  /-- The face index in the file. -/
  index : Nat
  /-- It was found for `FontReq.scripts` and replaces no standard face. -/
  script : Bool := false

/-- A worker process started by `Op.workerSpawn` (an index into the interpreter's table). -/
structure WorkerId where
  /-- The index. -/
  id : Nat
  deriving DecidableEq, Repr

/-- What the user chose in the dialog that shows an external link's address (`Op.askUri`). -/
inductive UriAnswer where
  /-- Open the address in the web browser: the confirmation that permits one `Op.openUri`. -/
  | openInBrowser
  /-- Copy the address to the clipboard. Permits no opening. -/
  | copy
  /-- Do nothing (the Cancel button, Escape, Return on the default button, closing the
  dialog). -/
  | cancel
  deriving DecidableEq, Repr

/-- What a file entry of the log records. -/
inductive FileKind where
  /-- A content read. -/
  | read
  /-- A write. -/
  | write
  /-- A folder created. -/
  | mkdir
  /-- A metadata query. -/
  | query
  /-- A substitute font read at startup. -/
  | font
  /-- A folder listed for the file chooser in the lean-gtk viewer's window. -/
  | list
  /-- The X authority file read at startup by the lean-gtk viewer. -/
  | authority
  deriving DecidableEq, Repr

/-- One entry of the files-touched log. -/
structure FileEntry where
  /-- What was done. -/
  kind : FileKind
  /-- The path. -/
  path : String
  deriving DecidableEq, Repr

/-! ## The window of the lean-gtk viewer (tasks 30.7a, 30.7b) -/

/-- Which window toolkit an executable has. `tk` is also the value of the programs without a
window (the worker, the inspector). -/
inductive Toolkit where
  /-- Tcl/Tk, or no window. -/
  | tk
  /-- lean-gtk. -/
  | leanGtk
  deriving DecidableEq, Repr

/-- An open connection to the local display server (an index into the interpreter's table). -/
structure DisplayId where
  /-- The index. -/
  id : Nat
  deriving DecidableEq, Repr

/-- A block of memory shared with the display server (an index into the interpreter's table). -/
structure ShmId where
  /-- The index. -/
  id : Nat
  deriving DecidableEq, Repr

/-- What a wait on a display connection found. All false: the time is over. -/
structure DisplayReady where
  /-- Bytes can be read. -/
  readable : Bool
  /-- Bytes can be written. -/
  writable : Bool
  /-- The server closed the connection. -/
  hangup : Bool
  /-- The connection is broken. -/
  error : Bool
  /-- A signal ended the wait, or a promise that a task of this program resolved (`Op.resolve`). -/
  interrupted : Bool
  deriving DecidableEq, Repr

/-- The X credentials for a local display: the file read, if any, and the name and data of the cookie
(both empty: connect without one). -/
structure Authority where
  /-- The file whose contents were read. -/
  path : Option String
  /-- The name of the authorization protocol. -/
  name : ByteArray
  /-- The cookie. -/
  data : ByteArray

/-- One entry of a listed folder. -/
structure DirEntry where
  /-- Its name, without the folder. -/
  name : String
  /-- Whether it is a folder, or a symbolic link to one. -/
  isDir : Bool
  deriving DecidableEq, Repr

/-- What the transfer call of macOS or the file dialog of Windows returned: the raw reply for
lean-gtk, and the path that the interpreter read out of it. -/
structure NativeChoice where
  /-- The reply as the shim gave it. -/
  reply : ByteArray
  /-- The chosen file; `none`: the reply names none. -/
  path : Option String
  /-- Whether the panel was one for saving. -/
  save : Bool

/-- The files of a native drop, or files that macOS hands to the viewer: the raw reply for lean-gtk, and the paths that
the interpreter read out of it. -/
structure NativeDrop where
  /-- The reply as the shim gave it. -/
  reply : ByteArray
  /-- The dropped files. -/
  paths : List String
  /-- macOS only: the files that the user opened with the app (`Source.handed`). -/
  opened : List String := []

/-- `name` in the folder `dir`, as lean-gtk's `FileChooser.child`. -/
def childPath (dir name : String) : String :=
  dir ++ (if dir.endsWith "/" then "" else "/") ++ name

#guard childPath "/" "a" == "/a" && childPath "/d" "a" == "/d/a" && childPath "/d/" "a" == "/d/a"

/-- Whether `p` is `q` or a folder above it, compared as text. -/
def isAbove (p q : String) : Bool := p == q || p == "/" || q.startsWith (if p.endsWith "/" then p else p ++ "/")

#guard isAbove "/d" "/d" && isAbove "/" "/d/e" && isAbove "/d" "/d/e" && !isAbove "/d" "/dd" &&
  !isAbove "/d/e" "/d"
-- The root of a drive is named with the `/`.
#guard isAbove "C:/" "C:/d/e" && !isAbove "C:/" "D:/d" && !isAbove "C:/d/" "C:/de"

/-- The file chooser that the lean-gtk viewer draws in its own window, as far as the monitor knows
it. -/
structure Chooser where
  /-- A save dialog. -/
  save : Bool
  /-- The folders it knows: the first one, and the folders seen in listings. -/
  folders : List String
  /-- The folders listed. -/
  listed : List String := []
  /-- The files seen in listings. -/
  files : List String := []
  deriving DecidableEq, Repr

/-- A chooser may list a folder it knows, or one above it. -/
def Chooser.mayList (c : Chooser) (p : String) : Bool := c.folders.any (isAbove p)

/-- The answer of the user to a question that the lean-gtk viewer drew in its own window, as the viewer
reports it. -/
inductive WindowAnswer where
  /-- The file confirmed in the open chooser. -/
  | opened (path : String)
  /-- The file confirmed in the save chooser. -/
  | saved (path : String)
  /-- A file dropped on the window (X11: the name comes from the display connection). -/
  | dropped (path : String)
  /-- Writing into this file is confirmed. -/
  | overwrite (target : Grant)
  /-- Opening this web address is confirmed. -/
  | link (address : String)
  deriving DecidableEq, Repr

/-- The grants of an answer. -/
def WindowAnswer.mints : WindowAnswer → List Grant
  | .opened p => [⟨p, .openDialog⟩]
  | .saved p => [⟨p, .saveDialog⟩]
  | .dropped p => [⟨p, .drop⟩]
  | .overwrite t => [⟨t.path, .confirmed⟩]
  | .link _ => []

/-- The web address that an answer confirms for opening. -/
def WindowAnswer.confirms : WindowAnswer → Option String
  | .link a => some a
  | .opened _ | .saved _ | .dropped _ | .overwrite _ => none

/-- An answer in words, for traces and refusals. -/
def WindowAnswer.label : WindowAnswer → String
  | .opened p => s!"opened {p}"
  | .saved p => s!"saved {p}"
  | .dropped p => s!"dropped {p}"
  | .overwrite t => s!"overwrite {t.path}"
  | .link a => s!"link {a}"

/-- The calls of lean-gtk's macOS and Windows window shims, one constructor per function. The
answers of four can carry a file that the user chose, dropped or opened with the app, and give a grant
(`WindowCall.mints`): `macTransfer`, `macFiles`, `winChosen` and `winFiles`. -/
inductive WindowCall where
  /-- macOS: monotonic time. -/
  | macNow
  /-- macOS: open the window. -/
  | macOpen (w h : UInt32) (title : String)
  /-- macOS: the title and the size limits. -/
  | macConfigure (title : String) (minW minH maxW maxH : UInt32)
  /-- macOS: close the window. -/
  | macClose
  /-- macOS: the next event, waiting at most `ms` milliseconds. -/
  | macNext (ms : UInt32)
  /-- macOS: show these pixels. -/
  | macPresent (w h : UInt32) (pixels : ByteArray)
  /-- macOS: the pixels that the window shows. -/
  | macReadback (w h budget : UInt32)
  /-- macOS: how many shared surfaces the window server uses. -/
  | macSurfacesInUse
  /-- macOS: make a shared surface. -/
  | macSurfaceCreate (slot w h : UInt32)
  /-- macOS: write rows into a surface. -/
  | macSurfaceWrite (slot row : UInt32) (rows : ByteArray)
  /-- macOS: show a surface. -/
  | macSurfaceShow (slot : UInt32)
  /-- macOS: drop all surfaces. -/
  | macSurfacesClear
  /-- macOS: the menu bar. -/
  | macService (revision : UInt64) (rows : Array (String × Array (String × UInt32 × Bool)))
  /-- macOS: the accessibility tree. -/
  | macAccessibility (revision : UInt64) (rows : Array (ByteArray × String × String))
  /-- macOS: the clipboard and the file panels. `op`: 1 read the clipboard, 2 write it, 3 open panel,
  4 save panel, 5 folder panel, 6 poll a panel, 7 revoke. Only a poll returns a chosen file. -/
  | macTransfer (op : UInt32) (serial expiry : UInt64) (data : ByteArray) (cap : UInt32)
  /-- macOS: the files that a record of the window told with this number: dropped on the window, or opened with the app
  in the Finder or the Dock. The answer keeps the two apart. -/
  | macFiles (serial cap : UInt32)
  /-- macOS: whether the place over which files are dragged takes them. -/
  | macDragAnswer (takes : Bool)
  /-- macOS: ask for full screen, or to leave it; `false`: nothing was asked, as a change is under way. -/
  | macFullScreen (on : Bool)
  /-- macOS: the shape of the pointer over the window. -/
  | macPointer (shape : UInt32)
  /-- macOS: the largest content of a window on the main screen: width times 2^32 plus height. -/
  | macRoom
  /-- macOS: where the input method writes and shows its window. -/
  | macIme (editor x0 y0 x1 y1 : UInt32)
  /-- Windows: monotonic time. -/
  | winNow
  /-- Windows: open the window. -/
  | winOpen (w h : UInt32) (title : String)
  /-- Windows: the title, the size limits and full screen. -/
  | winConfigure (title : String) (minW minH maxW maxH : UInt32) (full : Bool)
  /-- Windows: close the window. -/
  | winClose
  /-- Windows: the next event, waiting at most `ns` nanoseconds. -/
  | winNext (ns : UInt64)
  /-- Windows: show these rows of pixels. -/
  | winPresent (w h row : UInt32) (rows : ByteArray)
  /-- Windows: the pixels that the window shows. -/
  | winReadback (w h : UInt32)
  /-- Windows: put text on the clipboard. -/
  | winCopy (units : ByteArray) (deadline : UInt64)
  /-- Windows: the clipboard's text, at most `most` units. -/
  | winPaste (most : Nat)
  /-- Windows: the files of the drop `serial`; `none`: there is no such drop. -/
  | winFiles (serial : UInt32)
  /-- Windows: show a file dialog for files that match `pattern` (`*.pdf`; empty: all), with the ending `extension` for a
  name written without one. Its answer comes by `winChosen`. -/
  | winDialog (serial mode : UInt32) (title pattern extension : String) (deadline : UInt64)
  /-- Windows: the answer of a file dialog; `none`: not yet. -/
  | winChosen
  /-- Windows: the system's colours and text size. -/
  | winAppearance
  /-- Windows: the shape of the pointer over the window. -/
  | winPointer (shape : UInt32)
  /-- Windows: where the input method shows its window. -/
  | winIme (serial x0 y0 x1 y1 : UInt32)
  /-- Windows: the accessibility tree. -/
  | winPublish (revision : UInt64) (rows : Array (ByteArray × String × String))
  /-- Windows: the next request of an accessibility client. -/
  | winRequest
  /-- Windows: the largest content of a window beside the task bar of the main screen, in units of 1/96 inch: width times
  2^32 plus height. -/
  | winRoom

/-- The answer type of a window call. -/
def WindowCall.Result : WindowCall → Type
  | .macNow | .winNow => Nat
  | .macOpen .. | .macConfigure .. | .macClose | .macPresent .. | .macSurfacesClear
  | .macService .. | .macAccessibility .. | .macDragAnswer _ | .macPointer _ | .macIme ..
  | .winOpen .. | .winConfigure .. | .winClose
  | .winPresent .. | .winDialog .. | .winPointer _ | .winIme .. | .winPublish .. => Unit
  | .macNext _ | .winNext _ | .winPaste _ | .winRequest => Option ByteArray
  | .macReadback .. | .winReadback .. | .winAppearance => ByteArray
  | .macSurfacesInUse | .macSurfaceCreate .. | .macSurfaceWrite .. | .macSurfaceShow _ => UInt32
  | .winCopy .. | .macFullScreen _ => Bool
  | .macRoom | .winRoom => UInt64
  | .macTransfer .. => NativeChoice
  | .macFiles .. => NativeDrop
  | .winChosen => Option NativeChoice
  | .winFiles _ => Option NativeDrop

/-- The grant of a native panel's answer. -/
def NativeChoice.mints (c : NativeChoice) : List Grant :=
  c.path.toList.map (⟨·, if c.save then .saveDialog else .openDialog⟩)

/-- The grants of a native panel (on macOS code 6, the poll of a panel), a native file drop or files opened with the app: what
the interpreter returned. -/
def WindowCall.mints : (c : WindowCall) → c.Result → List Grant
  | .macTransfer op .. => fun r => if op = 6 then NativeChoice.mints r else []
  | .macFiles .. => fun r => (r : NativeDrop).paths.map (⟨·, .drop⟩) ++ (r : NativeDrop).opened.map (⟨·, .handed⟩)
  | .winChosen => fun r => match r with
    | some c => c.mints
    | none => []
  | .winFiles _ => fun r => match r with
    | some d => d.paths.map (⟨·, .drop⟩)
    | none => []
  | .winPointer _ => fun _ => []
  | _ => fun _ => []

/-! ## Operations and programs -/

mutual
/-- **The operations**, one constructor per primitive (Decisions 17.1 §3). There is no
operation for a camera, a microphone, the network, starting a process other than our worker and
the system's opener of a confirmed web address (`openUri`), or deleting a file. -/
inductive Op : Type → Type 1 where
  /-- Capped read of the grant's file (`Read.readFile`). -/
  | readFile (g : Grant) (cap : Nat) (kind : LimitKind) : Op (Except Error ByteArray)
  /-- Write the grant's file in place (`IO.FS.writeBinFile`; the inspector's outputs). -/
  | writeFile (g : Grant) (bytes : ByteArray) : Op Unit
  /-- Atomic write (`Save.writeAtomic`): temporary sibling, read back, rename; the temporary
  file is removed on failure inside this one primitive. `keepMode`: the replaced file's
  permissions are copied first; `resolve`: symbolic links in the grant's path are resolved
  first (`IO.FS.realPath`, falling back to the path). -/
  | writeFileAtomic (g : Grant) (bytes : ByteArray) (keepMode resolve : Bool) : Op Unit
  /-- Create the grant's folder and its parents (`IO.FS.createDirAll`). -/
  | createDirAll (g : Grant) : Op Unit
  /-- A metadata query about a path. -/
  | query (q : MetaQuery) (path : String) : Op q.Result
  /-- Find and read the substitute fonts (`Fonts.findFacesIn`); only during startup. -/
  | startupFonts (req : FontReq) : Op (List FontFace)
  /-- The grant of a path named on the command line (or by an inspector output variable);
  `output`: writable (allowed only when the monitor is configured with `cliOutputs`). -/
  | cliGrant (path : String) (output : Bool) : Op Grant
  /-- The open dialog: the grant of the chosen file, `none` when cancelled. -/
  | askOpen (spec : DialogSpec) : Op (Option Grant)
  /-- The save dialog: the grant of the chosen file, `none` when cancelled. -/
  | askSave (spec : DialogSpec) : Op (Option Grant)
  /-- Take the next file dropped on the window: its read-only grant (source `drop`), `none` when
  no dropped file is waiting. The path comes from the interpreter's backend, never from the
  program, so an event that reports a drop need not carry it. -/
  | takeDrop : Op (Option Grant)
  /-- A choice dialog; answering `spec.grantKey` with a `target` mints a writable
  (`confirmed`) grant of the target's path. Returns the chosen key. -/
  | askChoice (spec : ChoiceSpec) (target : Option Grant) : Op String
  /-- The external-link dialog: shows exactly `address` and asks whether to open it in the web
  browser, copy it, or neither. The answer `openInBrowser` mints the permission for one `openUri`
  of exactly this text. The program supplies nothing but the address, so it cannot make the dialog
  say something else; the dialog offers opening only for a `Links.openable` address. -/
  | askUri (address : String) : Op UriAnswer
  /-- Hand `address` to the system's web browser. Allowed only for a `Links.openable` text with an
  unused confirmation by `askUri`, and uses that confirmation up, also when the opening then
  fails. An opening that did not happen returns `.error` with the reason, fit to be shown. -/
  | openUri (address : String) : Op (Except String Unit)
  /-- Load Tcl/Tk and register `::leanpdf::emit`. -/
  | uiInit : Op Unit
  /-- Evaluate one Tcl command of literal (quoted) words; throws on a Tcl error. -/
  | tcl (words : List String) : Op String
  /-- Evaluate a Tcl script (the program's constant scripts); throws on a Tcl error. -/
  | tclScript (script : String) : Op String
  /-- Replace the pixels of a Tk photo image (RGBA). -/
  | photoPut (name : String) (w h : UInt32) (rgba : ByteArray) : Op Unit
  /-- Install the handler of `::leanpdf::emit` (user events); ends the startup phase. -/
  | uiSetHandler (h : Array String → App Unit) : Op Unit
  /-- Run the Tk event loop until the main window is gone or `uiQuit`. -/
  | uiMainLoop : Op Unit
  /-- Make the event loop return. -/
  | uiQuit : Op Unit
  /-- Start our document worker (the executable is fixed by the interpreter) with these
  arguments, an empty environment, piped stdin/stdout. -/
  | workerSpawn (args : Array String) : Op WorkerId
  /-- Write bytes to the worker's stdin and flush. -/
  | workerSend (w : WorkerId) (bytes : ByteArray) : Op Unit
  /-- Read exactly `n` bytes from the worker's stdout (fewer only at end of output);
  `presize`: allocate the buffer at once. -/
  | workerRecv (w : WorkerId) (n : Nat) (presize : Bool) : Op ByteArray
  /-- The worker's exit status if it has exited (reaps it). -/
  | workerPoll (w : WorkerId) : Op (Option UInt32)
  /-- Kill (unless exited) and reap the worker; its exit status. -/
  | workerKill (w : WorkerId) : Op (Option UInt32)
  /-- The tail of a **reaped** worker's stderr (task 18.9: its last 256 bytes,
  `Worker.Stop.tailBytes`; empty while the worker has not been reaped by `workerPoll` or
  `workerKill`, so the read never waits on a live worker). Untrusted text. -/
  | workerStderr (w : WorkerId) : Op ByteArray
  /-- Where our worker executable is and whether it exists (nothing else is asked about it). -/
  | workerFound : Op (String × Bool)
  /-- Whether this process (and so the worker, the same build on the same machine) is x64 code
  emulated on an ARM64 machine: the worker then runs without its dynamic-code mitigation
  (ledger Decisions 2026-12-15 (21.5b)). Nothing is read but the process's own machine type. -/
  | x64Emulated : Op Bool
  /-- One read of at most `n` bytes from stdin (empty at end of input). -/
  | readStdin (n : Nat) : Op ByteArray
  /-- Write to stdout (and flush). -/
  | writeStdout (bytes : ByteArray) (flush : Bool) : Op Unit
  /-- Write to stderr (and flush). -/
  | writeStderr (bytes : ByteArray) (flush : Bool) : Op Unit
  /-- Monotonic time in nanoseconds. -/
  | monoNanos : Op Nat
  /-- Sleep `ms` milliseconds. -/
  | sleep (ms : UInt32) : Op Unit
  /-- Operating-system randomness: `n` bytes of `/dev/urandom` followed by `n` bytes of
  `IO.getRandomBytes`, a failing source left out (`Save.freshSeed`). -/
  | randomBytes (n : Nat) : Op ByteArray
  /-- Read an environment variable of the fixed set. -/
  | getEnv (k : EnvKey) : Op (Option String)
  /-- Flush stdout and stderr, then exit the process. -/
  | exit (code : UInt8) : Op Empty
  /-- End the startup phase (no further `startupFonts`). -/
  | endStartup : Op Unit
  /-- The monitor's files-touched log so far (`Monitor.log`), for the viewer's panel (task
  17.8). Passive: it reads the interpreter's own monitor, touches no file and changes no
  state (`filesTouched_log_unchanged`). -/
  | filesTouched : Op (List FileEntry)
  /-- The worker: the number of environment entries. -/
  | selfEnvCount : Op Nat
  /-- The worker: install the resource fences. -/
  | selfFence (memBytes : UInt64) (cpuS : UInt32) : Op String
  /-- The worker: confine the process (ends the startup phase). -/
  | selfConfine : Op String
  /-- The worker: re-arm the CPU-time fence. -/
  | selfArmCpu : Op Unit
  /-- A new mutable reference. -/
  | newRef {α : Type} (a : α) : Op (IO.Ref α)
  /-- Read a reference. -/
  | getRef {α : Type} (r : IO.Ref α) : Op α
  /-- Write a reference. -/
  | setRef {α : Type} (r : IO.Ref α) (a : α) : Op Unit
  /-- Atomically modify a reference, returning a value. -/
  | modifyGetRef {α β : Type} (r : IO.Ref α) (f : α → β × α) : Op β
  /-- Run a program as a task (`dedicated`: on its own thread). -/
  | fork {α : Type} (p : App α) (dedicated : Bool) : Op (Task (Except IO.Error α))
  /-- Wait for a task. -/
  | await {α : Type} (t : Task α) : Op α
  /-- Wait for the first of several tasks. -/
  | awaitAny {α : Type} (t : Task α) (ts : List (Task α)) : Op α
  /-- Whether a task has finished. -/
  | poll {α : Type} (t : Task α) : Op Bool
  /-- Request cancellation of a task. -/
  | cancel {α : Type} (t : Task α) : Op Unit
  /-- A new promise (its task: `IO.Promise.result?`). -/
  | newPromise {α : Type} [Nonempty α] : Op (IO.Promise α)
  /-- Resolve a promise. In the lean-gtk viewer this also ends the present or the next wait of the program's own
  window (`displayWait`, `WindowCall.macNext`, `WindowCall.winNext`), so that it can look at what is there now. Only
  this program's own window is woken; nothing is told to anybody else. -/
  | resolve {α : Type} (p : IO.Promise α) (a : α) : Op Unit
  /-- The lean-gtk viewer shows a file chooser in its own window, starting at the folder `start`: the
  home folder, or a name that an allowed operation returned. -/
  | chooserBegin (save : Bool) (start : String) : Op Unit
  /-- The chooser is gone. -/
  | chooserEnd : Op Unit
  /-- The X credentials for the local display `n`, from the X authority file, which the interpreter
  finds; only during startup. -/
  | startupAuthority (n : Nat) : Op Authority
  /-- The entries of a folder that the open file chooser may show; `none`: it cannot be read. -/
  | listDir (path : String) : Op (Option (List DirEntry))
  /-- The lean-gtk viewer states what the user answered in the viewer's own window. The monitor checks
  that this answer was on offer (`Monitor.mayAnswer`), not that a person gave it. -/
  | windowAnswer (a : WindowAnswer) : Op Unit
  /-- Connect to the local display server number `n`; ends the startup phase. No operation can name a
  host. -/
  | displayConnect (n : Nat) : Op DisplayId
  /-- Read at most `most` bytes; `none`: try again, empty: the server is gone. -/
  | displayRead (d : DisplayId) (most : Nat) : Op (Option ByteArray)
  /-- Write from `offset` on; the number of bytes taken. -/
  | displayWrite (d : DisplayId) (bytes : ByteArray) (offset : Nat) : Op Nat
  /-- Wait at most `ns` nanoseconds (`none`: no limit) until bytes can be read, or written too when
  `writable`; `resolve` ends it early. -/
  | displayWait (d : DisplayId) (writable : Bool) (ns : Option Nat) : Op DisplayReady
  /-- Close the connection. -/
  | displayClose (d : DisplayId) : Op Unit
  /-- A new block of shared memory of `size` bytes. -/
  | displayReserve (size : Nat) : Op ShmId
  /-- Copy bytes into a block. -/
  | displayFill (m : ShmId) (offset : Nat) (bytes : ByteArray) : Op Unit
  /-- Send a packet together with the block's descriptor; the number of bytes taken. -/
  | displayAttach (d : DisplayId) (m : ShmId) (packet : ByteArray) : Op Nat
  /-- A call of the macOS or Windows window shim. Opening the window ends the startup phase. -/
  | window (c : WindowCall) : Op c.Result
  /-- The date and the time of day, in seconds since 1970-01-01 00:00 UTC. No time zone comes with it. Only the
  lean-gtk viewer may ask (the Tk viewer has the date from Tcl), for the marks that it saves. -/
  | currentDate : Op Int

/-- **A program**: a deep embedding, so a `bind` never re-traverses its left side. -/
inductive App : Type → Type 1 where
  /-- A value. -/
  | pure {α : Type} (a : α) : App α
  /-- Sequencing. -/
  | bind {α β : Type} (m : App β) (f : β → App α) : App α
  /-- One operation. -/
  | op {α : Type} (o : Op α) : App α
  /-- Raise an error. -/
  | throw {α : Type} (e : IO.Error) : App α
  /-- Handle an error raised by `m`. -/
  | tryCatch {α : Type} (m : App α) (h : IO.Error → App α) : App α
end

instance : Monad App where
  pure := App.pure
  bind := App.bind

instance : MonadExceptOf IO.Error App where
  throw := App.throw
  tryCatch := App.tryCatch

instance : MonadFinally App where
  tryFinally' x f := do
    let a ← App.tryCatch x fun e => do
      discard (f none)
      App.throw e
    let b ← f (some a)
    return (a, b)

instance {α : Type} : Inhabited (App α) := ⟨App.throw (IO.userError "unreachable")⟩

/-- Performs one operation. -/
def App.perform {α : Type} (o : Op α) : App α := App.op o

/-- A value computed when the program reaches this point (not when it is built): use it for
pure work inside `fork`, whose argument is otherwise evaluated eagerly. -/
def App.lazy {α : Type} (f : Unit → α) : App α := App.bind (App.pure ()) fun u => App.pure (f u)

/-- Exit the process. -/
def App.exit {α : Type} (code : UInt8) : App α :=
  App.bind (App.op (Op.exit code)) fun e => nomatch e

/-! ## Capabilities of the operations -/

/-- **The capability of each operation.** -/
def Op.cap {α : Type} : Op α → Capability
  | .readFile .. | .startupFonts _ | .startupAuthority _ => .fsRead
  | .writeFile .. | .writeFileAtomic .. | .createDirAll _ => .fsWrite
  | .query .. | .listDir _ => .fsMeta
  | .askOpen _ | .askSave _ | .takeDrop | .askChoice .. | .askUri _ | .uiInit | .tcl _
  | .tclScript _ | .photoPut .. | .uiSetHandler _ | .uiMainLoop | .uiQuit => .ui
  | .workerSpawn _ | .workerSend .. | .workerRecv .. | .workerPoll _ | .workerKill _
  | .workerStderr _ | .workerFound | .x64Emulated => .worker
  | .readStdin _ | .writeStdout .. | .writeStderr .. => .stdio
  | .monoNanos | .sleep _ => .clock
  | .currentDate => .date
  | .randomBytes _ => .random
  | .getEnv _ | .cliGrant .. => .env
  | .chooserBegin .. | .chooserEnd | .windowAnswer _ => .ui
  | .displayConnect _ | .displayRead .. | .displayWrite .. | .displayWait .. | .displayClose _
  | .displayReserve _ | .displayFill .. | .displayAttach .. | .window _ => .display
  | .openUri _ => .browser
  | .exit _ | .endStartup | .filesTouched | .selfEnvCount | .selfFence .. | .selfConfine
  | .selfArmCpu
  | .newRef _ | .getRef _ | .setRef .. | .modifyGetRef .. | .fork .. | .await _ | .awaitAny ..
  | .poll _ | .cancel _ | @Op.newPromise _ _ | .resolve .. => .lifecycle

/-- **No operation uses a camera.** -/
theorem no_camera : ∀ {α : Type} (o : Op α), o.cap ≠ .camera := by
  intro α o; cases o <;> simp [Op.cap]

/-- **No operation uses a microphone.** -/
theorem no_microphone : ∀ {α : Type} (o : Op α), o.cap ≠ .microphone := by
  intro α o; cases o <;> simp [Op.cap]

/-- **No operation uses the network.** `openUri` hands an address the user confirmed to the web
browser, another program, which then connects; it is labelled `browser`. -/
theorem no_network : ∀ {α : Type} (o : Op α), o.cap ≠ .network := by
  intro α o; cases o <;> simp [Op.cap]

/-! ## Tcl words (the `tclStream_safe` check) -/

namespace Tcl

/-- The Tcl commands the stream must never name (Decisions 17.1 §5). -/
def forbidden : List String := ["socket", "open", "exec", "file", "send"]

/-- Separators of the conservative tokenizer: white space and the Tcl metacharacters
`[ ] { } " ; $ \`, plus `:` (so `::open` yields `open`) and `( )`. -/
def isSep (c : Char) : Bool :=
  c.isWhitespace || c == '[' || c == ']' || c == '{' || c == '}' || c == '"' || c == ';' ||
    c == '$' || c == '\\' || c == ':' || c == '(' || c == ')'

/-- The non-empty pieces of `s` between separators. -/
def tokens (s : String) : List String :=
  (s.splitToList isSep).filter (· != "")

/-- Backslash sequences resolved conservatively: `\n`, `\t`, `\r`, `\v`, `\f`, `\a`, `\b`
and backslash-newline become a space (they separate words when substituted), any other
`\c` becomes `c`. -/
def unescape : List Char → List Char
  | '\\' :: c :: rest =>
    (if c == 'n' || c == 't' || c == 'r' || c == 'v' || c == 'f' || c == 'a' || c == 'b' ||
        c == '\n' then ' ' else c) :: unescape rest
  | c :: rest => c :: unescape rest
  | [] => []

/-- Whether `cs` has a numeric backslash escape (`\xHH`, `\uHHHH`, `\UHHHHHHHH`, `\ooo`),
which could spell any word: such scripts are refused. -/
def numericEscape : List Char → Bool
  | '\\' :: c :: rest =>
    c == 'x' || c == 'u' || c == 'U' || ('0' ≤ c && c ≤ '7') || numericEscape rest
  | _ :: rest => numericEscape rest
  | [] => false

/-- **The words of a script**, conservatively: the tokens of the text as written and of the
text with backslash sequences resolved (`unescape`). Over-approximates the command names
that appear literally in the text, as written or after backslash substitution; it does not
cover names computed when the script runs (`[string cat op en]`, a variable's value, a
`subst` result), so it is a check on the text, not on what Tcl will execute. -/
def scriptTokens (s : String) : List String :=
  tokens s ++ tokens (String.ofList (unescape s.toList))

/-- Commands and options whose arguments Tcl evaluates as scripts (`after`, `bind`, `eval`,
`-command`, …): a `tcl` command containing one is tokenized deeply. -/
def evalWord (w : String) : Bool :=
  ["eval", "uplevel", "after", "bind", "subst", "interp", "namespace", "source", "catch",
    "if", "while", "for", "foreach", "lmap", "proc", "apply", "try", "time", "timerate",
    "trace", "switch", "dict", "wm", "coroutine", "tailcall", "yieldto", "expr",
    "fileevent", "chan", "load", "package", "unknown", "rename", "upvar", "vwait"].contains w ||
    w.endsWith "command"

/-- The words the check examines in the command of literal words `ws`: every word as it is
(each quoted word is one Tcl word), the tokens of the command name, and, when the command
contains an `evalWord`, the tokens of every word. -/
def wordsTokens (ws : List String) : List String :=
  ws ++ (match ws with | w :: _ => scriptTokens w | [] => []) ++
    (if ws.any evalWord then ws.flatMap scriptTokens else [])

#guard tokens "set x [open f]; ::exec ls" == ["set", "x", "open", "f", "exec", "ls"]
#guard !(scriptTokens "puts -file filename; fileevent x").any (forbidden.contains ·)
#guard (scriptTokens "ex\\\nopen").contains "open"
#guard (scriptTokens "ex\\ec").contains "exec"
#guard numericEscape "\\x65xec".toList && !numericEscape "a\\nb\\\\x".toList
#guard !(wordsTokens [".status", "configure", "-text", "open cancelled"]).any (forbidden.contains ·)
#guard (wordsTokens ["after", "10", "open cancelled"]).contains "open"
#guard (wordsTokens ["::exec", "ls"]).contains "exec"

end Tcl

/-- The Tcl words of a `tcl`/`tclScript` operation (empty for every other one). -/
def Op.tclTokens {α : Type} : Op α → List String
  | .tcl ws => Tcl.wordsTokens ws
  | .tclScript s => Tcl.scriptTokens s
  | _ => []

/-- Whether a `tcl`/`tclScript` operation has a numeric backslash escape where it would be
evaluated. -/
def Op.tclNumericEscape {α : Type} : Op α → Bool
  | .tcl ws => ws.any Tcl.evalWord && ws.any (fun w => Tcl.numericEscape w.toList)
  | .tclScript s => Tcl.numericEscape s.toList
  | _ => false

/-! ## Events and the monitor -/

/-- A step of a trace. -/
inductive Event : Type 1 where
  /-- An operation passed the monitor and its primitive started. -/
  | issue {α : Type} (o : Op α)
  /-- The primitive returned `r`. -/
  | ret {α : Type} (o : Op α) (r : α)
  /-- The primitive raised `e`. -/
  | fail {α : Type} (o : Op α) (e : IO.Error)
  /-- The monitor refused the operation: its primitive did not run. -/
  | refuse {α : Type} (o : Op α) (why : String)
  /-- Tk called the installed handler with these words. -/
  | callback (args : Array String)

/-- The grants a returned operation mints. -/
def Op.retMints : {α : Type} → Op α → α → List Grant
  | _, .askOpen _ => fun r => match r with
    | some g => [⟨g.path, .openDialog⟩]
    | none => []
  | _, .askSave spec => fun r => match r with
    | some g => ⟨g.path, .saveDialog⟩ :: (match spec.ext with
      | some e => [⟨withExt g.path e, .saveDialog⟩]
      | none => [])
    | none => []
  | _, .takeDrop => fun r => match r with
    | some g => [⟨g.path, .drop⟩]
    | none => []
  | _, .askChoice spec t => fun key => match t with
    | some t => if key == spec.grantKey then [⟨t.path, .confirmed⟩] else []
    | none => []
  | _, .window c => fun r => c.mints r
  | _, _ => fun _ => []

/-- The grants an issued operation mints (`cliGrant`, `windowAnswer`). -/
def Op.issueMints {α : Type} : Op α → List Grant
  | .cliGrant p out => [⟨p, if out then .cliOutput else .cli⟩]
  | .windowAnswer a => a.mints
  | _ => []

/-- The grants an event mints. -/
def Event.mints : Event → List Grant
  | .issue o => o.issueMints
  | .ret o r => o.retMints r
  | _ => []

/-- The address a returned operation confirms for opening: `askUri` answered
`openInBrowser`. -/
def Op.retConfirmsUri : {α : Type} → Op α → α → Option String
  | _, .askUri address => fun answer => match answer with
    | .openInBrowser => some address
    | .copy | .cancel => none
  | _, _ => fun _ => none

/-- The address an issued operation confirms for opening: the lean-gtk viewer's report. -/
def Op.issueConfirmsUri {α : Type} : Op α → Option String
  | .windowAnswer a => a.confirms
  | _ => none

/-- The address that the user confirmed for opening in this event, if any: the external-link
dialog that showed it was answered `openInBrowser`, or the lean-gtk viewer reported the confirmation
in its own window. -/
def Event.confirmedUri : Event → Option String
  | .issue o => o.issueConfirmsUri
  | .ret o r => o.retConfirmsUri r
  | _ => none

/-- The address an issued operation hands to the browser. -/
def Op.opensUri {α : Type} : Op α → Option String
  | .openUri address => some address
  | _ => none

/-- The address that this event hands to the web browser, if any: an `openUri` that passed the
monitor. -/
def Event.openedUri : Event → Option String
  | .issue o => o.opensUri
  | _ => none

/-- A resolved name returned by a `realPath` query. -/
def Op.retResolved : {α : Type} → Op α → α → List String
  | _, .query q _ => match q with
    | .realPath => fun r => [r]
    | .pathExists | .isDir | .writable | .size => fun _ => []
  | _, _ => fun _ => []

/-- The paths an event makes queryable: each minted grant's path and folder, each resolved
name and its folder. -/
def Event.metaNames (e : Event) : List String :=
  let resolved := match e with
    | .ret o r => o.retResolved r
    | _ => []
  (e.mints.map (·.path) ++ resolved).flatMap fun p => [p, parentOf p]

/-- The files-touched entries of an issued operation. -/
def Op.issueFiles {α : Type} : Op α → List FileEntry
  | .readFile g .. => [⟨.read, g.path⟩]
  | .writeFile g _ | .writeFileAtomic g .. => [⟨.write, g.path⟩]
  | .createDirAll g => [⟨.mkdir, g.path⟩]
  | .query _ p => [⟨.query, p⟩]
  | .listDir p => [⟨.list, p⟩]
  | _ => []

/-- The files-touched entries of a returned operation (the fonts and the X authority file read at
startup). -/
def Op.retFiles : {α : Type} → Op α → α → List FileEntry
  | _, .startupFonts _ => fun fs => fs.map fun f => ⟨.font, f.path⟩
  | _, .startupAuthority _ => fun a => a.path.toList.map (⟨.authority, ·⟩)
  | _, _ => fun _ => []

/-- **The file projection of an event.** -/
def Event.files : Event → List FileEntry
  | .issue o => o.issueFiles
  | .ret o r => o.retFiles r
  | _ => []

/-- Whether an issued operation ends the startup phase. -/
def Op.endsStartup {α : Type} : Op α → Bool
  | .uiSetHandler _ | .selfConfine | .endStartup | .displayConnect _
  | .window (.macOpen ..) | .window (.winOpen ..) => true
  | _ => false

/-- Whether an event ends the startup phase. -/
def Event.endsStartup : Event → Bool
  | .issue o => o.endsStartup
  | _ => false

/-- Output paths read from the environment (`EnvKey.isOutput`). -/
def Op.retEnv : {α : Type} → Op α → α → List String
  | _, .getEnv k => fun r => match r with
    | some v => if k.isOutput then [v] else []
    | none => []
  | _, _ => fun _ => []

/-- The output paths an event reads from the environment. -/
def Event.envOutputs : Event → List String
  | .ret o r => o.retEnv r
  | _ => []

/-- A short printable name of an operation and its data (traces in tests and logs). -/
def Op.label {α : Type} : Op α → String
  | .readFile g cap _ => s!"readFile {g.path} {cap}"
  | .writeFile g b => s!"writeFile {g.path} {b.size}"
  | .writeFileAtomic g b _ _ => s!"writeFileAtomic {g.path} {b.size}"
  | .createDirAll g => s!"createDirAll {g.path}"
  | .query q p => s!"query {reprStr q} {p}"
  | .startupFonts _ => "startupFonts"
  | .cliGrant p out => s!"cliGrant {p} {out}"
  | .askOpen s => s!"askOpen {s.title}"
  | .askSave s => s!"askSave {s.title}"
  | .takeDrop => "takeDrop"
  | .askChoice s _ => s!"askChoice {s.title}"
  | .askUri a => s!"askUri {a}"
  | .openUri a => s!"openUri {a}"
  | .uiInit => "uiInit"
  | .tcl ws => s!"tcl {ws}"
  | .tclScript sc => s!"tclScript {sc.length}"
  | .photoPut n w h _ => s!"photoPut {n} {w}x{h}"
  | .uiSetHandler _ => "uiSetHandler"
  | .uiMainLoop => "uiMainLoop"
  | .uiQuit => "uiQuit"
  | .workerSpawn _ => "workerSpawn"
  | .workerSend w b => s!"workerSend {w.id} {b.size}"
  | .workerRecv w n _ => s!"workerRecv {w.id} {n}"
  | .workerPoll w => s!"workerPoll {w.id}"
  | .workerKill w => s!"workerKill {w.id}"
  | .workerStderr w => s!"workerStderr {w.id}"
  | .workerFound => "workerFound"
  | .x64Emulated => "x64Emulated"
  | .readStdin n => s!"readStdin {n}"
  | .writeStdout b _ => s!"writeStdout {b.size}"
  | .writeStderr b _ => s!"writeStderr {b.size}"
  | .monoNanos => "monoNanos"
  | .sleep ms => s!"sleep {ms}"
  | .randomBytes n => s!"randomBytes {n}"
  | .getEnv k => s!"getEnv {k.name}"
  | .exit c => s!"exit {c}"
  | .endStartup => "endStartup"
  | .filesTouched => "filesTouched"
  | .selfEnvCount => "selfEnvCount"
  | .selfFence .. => "selfFence"
  | .selfConfine => "selfConfine"
  | .selfArmCpu => "selfArmCpu"
  | .newRef _ => "newRef"
  | .getRef _ => "getRef"
  | .setRef .. => "setRef"
  | .modifyGetRef .. => "modifyGetRef"
  | .fork .. => "fork"
  | .await _ => "await"
  | .awaitAny .. => "awaitAny"
  | .poll _ => "poll"
  | .cancel _ => "cancel"
  | @Op.newPromise _ _ => "newPromise"
  | .resolve .. => "resolve"
  | .chooserBegin sv p => s!"chooserBegin {sv} {p}"
  | .chooserEnd => "chooserEnd"
  | .startupAuthority n => s!"startupAuthority {n}"
  | .listDir p => s!"listDir {p}"
  | .windowAnswer a => s!"windowAnswer {a.label}"
  | .displayConnect n => s!"displayConnect {n}"
  | .displayRead d n => s!"displayRead {d.id} {n}"
  | .displayWrite d b off => s!"displayWrite {d.id} {b.size} {off}"
  | .displayWait d w _ => s!"displayWait {d.id} {w}"
  | .displayClose d => s!"displayClose {d.id}"
  | .displayReserve n => s!"displayReserve {n}"
  | .displayFill m off b => s!"displayFill {m.id} {off} {b.size}"
  | .displayAttach d m b => s!"displayAttach {d.id} {m.id} {b.size}"
  | .window _ => "window"
  | .currentDate => "currentDate"

/-- A printable form of a result (`_` where it is not data worth comparing). -/
def Op.retLabel : {α : Type} → Op α → α → String
  | _, .readFile .. => fun r => match r with
    | .ok b => s!"ok {b.size}"
    | .error e => s!"error {reprStr e}"
  | _, .query q _ => match q with
    | .realPath => fun r => r
    | .pathExists | .isDir | .writable => fun (r : Bool) => toString r
    | .size => fun (r : Nat) => toString r
  | _, .cliGrant .. => fun g => g.path
  | _, .askOpen _ | _, .askSave _ | _, .takeDrop => fun r => match r with
    | some g => g.path
    | none => "none"
  | _, .askChoice .. | _, .tcl _ | _, .tclScript _ => fun r => r
  | _, .askUri _ => fun r => match r with
    | .openInBrowser => "openInBrowser"
    | .copy => "copy"
    | .cancel => "cancel"
  | _, .openUri _ => fun r => match r with
    | .ok () => "ok"
    | .error why => s!"error {why}"
  | _, .getEnv _ => fun r => toString r
  | _, .startupFonts _ => fun fs => toString (fs.map (·.path))
  | _, .readStdin _ | _, .randomBytes _ | _, .workerRecv .. | _, .workerStderr _ =>
    fun b => toString b.size
  | _, .filesTouched => fun l => toString l.length
  | _, .currentDate => fun s => toString s
  | _, .startupAuthority _ => fun a => s!"{a.path} {a.name.size} {a.data.size}"
  | _, .listDir _ => fun r => match r with
    | some es => toString (es.map (·.name))
    | none => "none"
  | _, _ => fun _ => "_"

/-- A printable form of an event. -/
def Event.label : Event → String
  | .issue o => s!"issue {o.label}"
  | .ret o r => s!"ret {o.label} = {o.retLabel r}"
  | .fail o e => s!"fail {o.label}: {e}"
  | .refuse o why => s!"refuse {o.label}: {why}"
  | .callback args => s!"callback {args}"

/-- `1` for a refusal. -/
def Event.refusals : Event → Nat
  | .refuse .. => 1
  | _ => 0

/-- The monitor's fixed configuration. -/
structure MonitorConfig where
  /-- The command line (paths named there may become grants). -/
  args : List String := []
  /-- Whether command-line paths may be writable (the inspector's outputs). -/
  cliOutputs : Bool := false
  /-- The window toolkit of this executable; only the lean-gtk viewer sets `leanGtk`. -/
  toolkit : Toolkit := .tk

/-- **The monitor state.** -/
structure Monitor where
  /-- The configuration. -/
  cfg : MonitorConfig
  /-- The grants minted so far. -/
  grants : List Grant := []
  /-- The paths metadata queries may name. -/
  metaPaths : List String := []
  /-- Output paths read from the environment. -/
  envOutputs : List String := []
  /-- Whether the startup phase lasts. -/
  startup : Bool := true
  /-- The files-touched log, in order. -/
  log : List FileEntry := []
  /-- How many operations were refused. -/
  refusals : Nat := 0
  /-- The web addresses the user confirmed and that were not opened yet, one entry per
  confirmation. -/
  uris : List String := []
  /-- The home folders read from the environment (`EnvKey.home`). -/
  homes : List String := []
  /-- The display connections opened. -/
  displays : List DisplayId := []
  /-- The file chooser that is open in the lean-gtk viewer's window. -/
  chooser : Option Chooser := none

/-- The initial monitor. -/
def Monitor.init (cfg : MonitorConfig) : Monitor := { cfg }

/-- The unused confirmations of web addresses after an event: a confirmation adds one, an opening
takes one of the same text away. One confirmation serves for **one** opening, unlike a file grant:
the user answered for this one click, and a program that kept the permission could open the page
again, any number of times, without asking. A failed opening uses it up too; the next click asks
again. -/
def Event.urisAfter (uris : List String) (e : Event) : List String :=
  (match e.openedUri with
    | some address => uris.erase address
    | none => uris) ++ e.confirmedUri.toList

/-- The home folder a returned operation read from the environment. -/
def Op.retHome : {α : Type} → Op α → α → List String
  | _, .getEnv k => fun r => if k == .home then r.toList else []
  | _, _ => fun _ => []

/-- The home folder an event reads from the environment. -/
def Event.homes : Event → List String
  | .ret o r => o.retHome r
  | _ => []

/-- The display connection a returned operation opened. -/
def Op.retDisplay : {α : Type} → Op α → α → List DisplayId
  | _, .displayConnect _ => fun d => [d]
  | _, _ => fun _ => []

/-- The display connection an event opens. -/
def Event.displays : Event → List DisplayId
  | .ret o r => o.retDisplay r
  | _ => []

/-- What a listing adds to the chooser. -/
def Op.retListed : {α : Type} → Op α → α → Chooser → Chooser
  | _, .listDir p => fun r c => match r with
    | none => c
    | some es => { c with
        listed := c.listed ++ [p]
        folders := c.folders ++ (es.filter (·.isDir)).map (childPath p ·.name)
        files := c.files ++ (es.filter (!·.isDir)).map (childPath p ·.name) }
  | _, _ => fun _ c => c

/-- What an issued operation does to the chooser. A chosen file closes it: one chooser gives at most one
grant. -/
def Op.chooserIssue {α : Type} (c : Option Chooser) : Op α → Option Chooser
  | .chooserBegin save start => some { save, folders := [start] }
  | .chooserEnd | .windowAnswer (.opened _) | .windowAnswer (.saved _) => none
  | _ => c

/-- The chooser after an event. -/
def Event.chooserAfter (c : Option Chooser) : Event → Option Chooser
  | .issue o => o.chooserIssue c
  | .ret o r => c.map (o.retListed r)
  | _ => c

/-- **The monitor after an event.** -/
def Monitor.after (s : Monitor) (e : Event) : Monitor :=
  { s with grants := s.grants ++ e.mints
           metaPaths := s.metaPaths ++ e.metaNames
           envOutputs := s.envOutputs ++ e.envOutputs
           startup := s.startup && !e.endsStartup
           log := s.log ++ e.files
           refusals := s.refusals + e.refusals
           uris := e.urisAfter s.uris
           homes := s.homes ++ e.homes
           displays := s.displays ++ e.displays
           chooser := e.chooserAfter s.chooser }

/-- The monitor's verdict. -/
inductive Decision where
  /-- Perform the primitive. -/
  | allow
  /-- Do not perform it. -/
  | refuse (why : String)
  deriving DecidableEq, Repr

/-- `allow` when `b`, else `refuse why`. -/
def Decision.need (b : Bool) (why : String) : Decision :=
  if b then .allow else .refuse why

/-- An allowing `need` had its condition. -/
theorem Decision.need_allow {b : Bool} {why : String} (h : Decision.need b why = .allow) :
    b = true := by
  cases b <;> simp_all [Decision.need]

/-- Whether the monitor honours `g` for reading: it minted it. -/
def Monitor.canRead (s : Monitor) (g : Grant) : Bool := s.grants.contains g

/-- Whether the monitor honours `g` for writing: it minted it and it is writable, or it names a
file directly inside a minted command-line output folder. -/
def Monitor.canWrite (s : Monitor) (g : Grant) : Bool :=
  (s.grants.contains g && g.writable) ||
    s.grants.any fun d => d.source == .cliOutput && isChildPath d.path g.path

/-- Whether `p` is named by the command line (an argument, or the value of an `--opt=` one) or
by an inspector output variable read earlier. -/
def Monitor.cliNamed (s : Monitor) (p : String) : Bool :=
  s.cfg.args.any (fun a => a == p || a.endsWith ("=" ++ p)) || s.envOutputs.contains p

/-- Whether the monitor lets `address` go to the web browser: it may be opened at all
(`Links.openable`), and the user confirmed exactly this text and it was not opened since. -/
def Monitor.canOpenUri (s : Monitor) (address : String) : Bool :=
  App.Links.openable address && s.uris.contains address

/-- The toolkit an operation belongs to; `none`: any program may ask for it. -/
def Op.toolkit? {α : Type} : Op α → Option Toolkit
  | .uiInit | .tcl _ | .tclScript _ | .photoPut .. | .uiSetHandler _ | .uiMainLoop | .uiQuit
  | .askOpen _ | .askSave _ | .takeDrop | .askChoice .. | .askUri _ => some .tk
  | .getEnv k => if k == .display then some .leanGtk else none
  | .startupAuthority _ | .listDir _ | .chooserBegin .. | .chooserEnd | .windowAnswer _
  | .displayConnect _ | .displayRead .. | .displayWrite .. | .displayWait .. | .displayClose _
  | .displayReserve _ | .displayFill .. | .displayAttach .. | .window _ | .currentDate => some .leanGtk
  | _ => none

/-- Whether a program with toolkit `t` may ask for `o` at all. -/
def Op.fits {α : Type} (o : Op α) (t : Toolkit) : Bool :=
  match o.toolkit? with
  | some k => k == t
  | none => true

/-- Whether a file chooser may start at `start`: a path that metadata queries may name, or the home
folder. -/
def Monitor.mayStartChooser (s : Monitor) (start : String) : Bool :=
  s.metaPaths.contains start || s.homes.contains start

/-- Whether the chooser, the grants and the address allow this answer: whether it was on offer. For a
dropped file nothing is known but that a display is connected and that the path is absolute. -/
def Monitor.mayAnswer (s : Monitor) : WindowAnswer → Bool
  | .opened p => s.chooser.any fun c => !c.save && c.files.contains p
  | .saved p => s.chooser.any fun c => c.save && c.listed.any fun d =>
      isChildPath (if d.endsWith "/" then (d.dropEnd 1).toString else d) p
  | .dropped p => !s.displays.isEmpty && p.startsWith "/"
  | .overwrite t => s.grants.contains t
  | .link a => App.Links.openable a

/-- The rules of the operations, once the toolkit fits. -/
def Policy.rule (s : Monitor) : {α : Type} → Op α → Decision
  | _, .readFile g .. => .need (s.canRead g) s!"read of {g.path}: no grant"
  | _, .writeFile g _ | _, .writeFileAtomic g .. | _, .createDirAll g =>
    .need (s.canWrite g) s!"write of {g.path}: no writable grant"
  | _, .query _ p => .need (s.metaPaths.contains p) s!"query of {p}: not a granted path"
  | _, .startupFonts _ => .need s.startup "font read after startup"
  | _, .cliGrant p out =>
    .need (s.cliNamed p && (!out || s.cfg.cliOutputs)) s!"{p} is not a command-line path"
  | _, .askChoice _ (some t) => .need (s.grants.contains t) s!"confirm of {t.path}: no grant"
  | _, .openUri address =>
    .need (s.canOpenUri address) s!"opening of {address}: not a confirmed web address"
  | _, .tcl ws =>
    .need (!(Op.tcl ws).tclTokens.any (Tcl.forbidden.contains ·) &&
      !(Op.tcl ws).tclNumericEscape) "a forbidden Tcl word"
  | _, .tclScript sc =>
    .need (!(Op.tclScript sc).tclTokens.any (Tcl.forbidden.contains ·) &&
      !(Op.tclScript sc).tclNumericEscape) "a forbidden Tcl word"
  | _, .chooserBegin _ start =>
    .need (s.mayStartChooser start) s!"chooser at {start}: not a known folder"
  | _, .startupAuthority _ => .need s.startup "X authority read after startup"
  | _, .listDir p => .need (s.chooser.any (·.mayList p)) s!"listing of {p}: no chooser shows it"
  | _, .windowAnswer a => .need (s.mayAnswer a) s!"answer {a.label}: not offered"
  | _, .displayRead d _ | _, .displayWrite d .. | _, .displayWait d .. | _, .displayClose d
  | _, .displayAttach d .. => .need (s.displays.contains d) "not a display connection"
  | _, _ => .allow

/-- The words of a refusal by the toolkit. -/
def Policy.wrongToolkit : String := "not an operation of this program's window toolkit"

/-- **The reference monitor**: the operation belongs to this executable's window toolkit
(`Op.fits`), and its rule allows it. -/
def Policy.check (s : Monitor) {α : Type} (o : Op α) : Decision :=
  if o.fits s.cfg.toolkit then Policy.rule s o else .refuse Policy.wrongToolkit

/-- An allowed operation fits the toolkit, and its rule allowed it. -/
theorem Policy.check_allow {s : Monitor} {α : Type} {o : Op α} (h : Policy.check s o = .allow) :
    o.fits s.cfg.toolkit = true ∧ Policy.rule s o = .allow := by
  unfold Policy.check at h
  split at h
  · exact ⟨‹_›, h⟩
  · cases h

/-- The error a refused operation raises (the interpreter and the model alike). -/
def Policy.refusalError (why : String) : IO.Error :=
  .userError s!"capability monitor refused: {why}"

/-- Operations the monitor always allows and that leave its state alone: the interpreter may
skip the monitor for them when it does not record (`passive_transparent`). The operations of a window
toolkit are not among them: the other toolkit's programs may not ask for them. -/
def Op.passive {α : Type} : Op α → Bool
  | .workerSpawn _ | .workerSend ..
  | .workerRecv .. | .workerPoll _ | .workerKill _ | .workerStderr _ | .workerFound | .x64Emulated
  | .readStdin _
  | .writeStdout ..
  | .writeStderr .. | .monoNanos | .sleep _ | .randomBytes _ | .exit _ | .filesTouched
  | .selfEnvCount
  | .selfFence .. | .selfArmCpu | .newRef _ | .getRef _ | .setRef .. | .modifyGetRef ..
  | .fork .. | .await _ | .awaitAny .. | .poll _ | .cancel _ | @Op.newPromise _ _ | .resolve .. => true
  | _ => false

/-- A passive operation is allowed in every state and changes nothing. -/
theorem passive_transparent {α : Type} (o : Op α) (h : o.passive = true) (s : Monitor) :
    Policy.check s o = .allow ∧ s.after (.issue o) = s ∧ ∀ r, s.after (.ret o r) = s := by
  cases o <;> simp_all [Op.passive, Policy.check, Policy.rule, Op.fits, Op.toolkit?, Event.homes,
    Event.displays, Event.chooserAfter, Op.retHome, Op.retDisplay, Op.chooserIssue, Monitor.after,
    Event.mints, Event.metaNames,
    Event.envOutputs, Event.endsStartup, Event.files, Event.refusals, Op.issueMints,
    Op.retMints, Op.retResolved, Op.retEnv, Op.issueFiles, Op.retFiles, Op.endsStartup,
    Event.urisAfter, Event.openedUri, Event.confirmedUri, Op.opensUri, Op.retConfirmsUri,
    Op.issueConfirmsUri, Op.retListed]

/-! ## The model semantics -/

/-- A continuation: what to do with a value of type `α` to finish with a `β`. -/
inductive Stack : Type → Type → Type 1 where
  /-- Finished. -/
  | done {β : Type} : Stack β β
  /-- Continue with `f`. -/
  | bind {α γ β : Type} (f : α → App γ) (k : Stack γ β) : Stack α β
  /-- An error handler around the rest. -/
  | handle {α β : Type} (h : IO.Error → App α) (k : Stack α β) : Stack α β

/-- A thread of the model. -/
inductive Thread : Type 1 where
  /-- Running `p` with continuation `k`. -/
  | run {α β : Type} (p : App α) (k : Stack α β)
  /-- Waiting for the result of `o`, which passed the monitor. -/
  | wait {α β : Type} (o : Op α) (k : Stack α β)

/-- Silent steps of a thread (no operation). -/
inductive Thread.Silent : Thread → Thread → Prop
  /-- Enter a `bind`. -/
  | bind {α γ β : Type} (m : App γ) (f : γ → App α) (k : Stack α β) :
      Thread.Silent (.run (.bind m f) k) (.run m (.bind f k))
  /-- Enter a `tryCatch`. -/
  | tryCatch {α β : Type} (m : App α) (h : IO.Error → App α) (k : Stack α β) :
      Thread.Silent (.run (.tryCatch m h) k) (.run m (.handle h k))
  /-- A value meets a continuation. -/
  | pureBind {α γ β : Type} (a : α) (f : α → App γ) (k : Stack γ β) :
      Thread.Silent (.run (.pure a) (.bind f k)) (.run (f a) k)
  /-- A value leaves a handler. -/
  | pureHandle {α β : Type} (a : α) (h : IO.Error → App α) (k : Stack α β) :
      Thread.Silent (.run (.pure a) (.handle h k)) (.run (.pure a) k)
  /-- An error skips a continuation. -/
  | throwBind {α γ β : Type} (e : IO.Error) (f : α → App γ) (k : Stack γ β) :
      Thread.Silent (.run (App.throw (α := α) e) (.bind f k)) (.run (App.throw (α := γ) e) k)
  /-- An error meets a handler. -/
  | throwHandle {α β : Type} (e : IO.Error) (h : IO.Error → App α) (k : Stack α β) :
      Thread.Silent (.run (App.throw e) (.handle h k)) (.run (h e) k)

/-- A finished thread. -/
inductive Thread.Done : Thread → Prop
  /-- With a value. -/
  | pure {β : Type} (a : β) : Thread.Done (.run (.pure a) (Stack.done (β := β)))
  /-- With an error. -/
  | throw {β : Type} (e : IO.Error) : Thread.Done (.run (App.throw (α := β) e) Stack.done)

/-- The threads an issued operation starts (`fork`). -/
def Op.spawned {α : Type} : Op α → List Thread
  | .fork p _ => [.run p .done]
  | _ => []

/-- The handlers an issued operation installs (`uiSetHandler`). -/
def Op.handlers {α : Type} : Op α → List (Array String → App Unit)
  | .uiSetHandler h => [h]
  | _ => []

/-- A configuration of the model. -/
structure Config where
  /-- The threads (the main program, forked tasks, running Tk callbacks). -/
  threads : List Thread
  /-- The installed event handlers. -/
  handlers : List (Array String → App Unit)
  /-- The monitor. -/
  mon : Monitor
  /-- The trace so far, in order. -/
  trace : List Event

/-- **One step of the model.** Any thread may step (interleaving); an operation is checked by
`Policy.check` exactly as the interpreter checks it; every result comes from an oracle (any
value of the result type, or any error); an installed handler may be called at any time with
any words. -/
inductive Step : Config → Config → Prop
  /-- A silent thread step. -/
  | silent (pre post : List Thread) (t t' : Thread) hs m tr :
      Thread.Silent t t' →
      Step ⟨pre ++ t :: post, hs, m, tr⟩ ⟨pre ++ t' :: post, hs, m, tr⟩
  /-- A finished thread leaves. -/
  | finish (pre post : List Thread) (t : Thread) hs m tr :
      Thread.Done t → Step ⟨pre ++ t :: post, hs, m, tr⟩ ⟨pre ++ post, hs, m, tr⟩
  /-- An allowed operation starts. -/
  | issue {α β : Type} (pre post : List Thread) (o : Op α) (k : Stack α β) hs m tr :
      Policy.check m o = .allow →
      Step ⟨pre ++ .run (.op o) k :: post, hs, m, tr⟩
        ⟨pre ++ .wait o k :: post ++ o.spawned, hs ++ o.handlers, m.after (.issue o),
          tr ++ [.issue o]⟩
  /-- A refused operation raises `Policy.refusalError` instead. -/
  | refuse {α β : Type} (pre post : List Thread) (o : Op α) (k : Stack α β) hs m tr why :
      Policy.check m o = .refuse why →
      Step ⟨pre ++ .run (.op o) k :: post, hs, m, tr⟩
        ⟨pre ++ .run (App.throw (Policy.refusalError why)) k :: post, hs,
          m.after (.refuse o why), tr ++ [.refuse o why]⟩
  /-- An operation returns (the oracle's `r`). -/
  | ret {α β : Type} (pre post : List Thread) (o : Op α) (k : Stack α β) hs m tr (r : α) :
      Step ⟨pre ++ .wait o k :: post, hs, m, tr⟩
        ⟨pre ++ .run (.pure r) k :: post, hs, m.after (.ret o r), tr ++ [.ret o r]⟩
  /-- An operation fails (the oracle's `e`). -/
  | fail {α β : Type} (pre post : List Thread) (o : Op α) (k : Stack α β) hs m tr
      (e : IO.Error) :
      Step ⟨pre ++ .wait o k :: post, hs, m, tr⟩
        ⟨pre ++ .run (App.throw e) k :: post, hs, m.after (.fail o e), tr ++ [.fail o e]⟩
  /-- Tk calls an installed handler. -/
  | callback (ts : List Thread) hs m tr (h : Array String → App Unit) (args : Array String) :
      h ∈ hs →
      Step ⟨ts, hs, m, tr⟩
        ⟨ts ++ [.run (h args) .done], hs, m.after (.callback args), tr ++ [.callback args]⟩

/-- **The reachable configurations of a program** `p` under the monitor configuration `mc`. -/
inductive App.Reach {α : Type} (mc : MonitorConfig) (p : App α) : Config → Prop
  /-- The start: one thread, nothing installed, the initial monitor, an empty trace. -/
  | start : App.Reach mc p ⟨[.run p .done], [], Monitor.init mc, []⟩
  /-- One more step. -/
  | step {c c' : Config} : App.Reach mc p c → Step c c' → App.Reach mc p c'

/-! ## An executable run of the model (for the test suite) -/

/-- An oracle: the result (or error) of each operation. -/
structure Oracle where
  /-- The answer to an operation. -/
  answer : {β : Type} → Op β → Except IO.Error β

/-- **The model run of one thread** for at most `n` steps: the same steps as `Step` with the
oracle's answers, every operation answered at once (forked tasks and callbacks never
scheduled). Returns the monitor, the trace and the thread reached. `simulate_reach` shows the
result is a reachable configuration. -/
def simulate (o : Oracle) : Nat → Monitor → List Event → Thread → Monitor × List Event × Thread
  | 0, m, tr, t => (m, tr, t)
  | n + 1, m, tr, .run (.bind x f) k => simulate o n m tr (.run x (.bind f k))
  | n + 1, m, tr, .run (.tryCatch x h) k => simulate o n m tr (.run x (.handle h k))
  | n + 1, m, tr, .run (.pure a) (.bind f k) => simulate o n m tr (.run (f a) k)
  | n + 1, m, tr, .run (.pure a) (.handle _ k) => simulate o n m tr (.run (.pure a) k)
  | _ + 1, m, tr, t@(.run (.pure _) .done) => (m, tr, t)
  | n + 1, m, tr, .run (.throw e) (.bind _ k) => simulate o n m tr (.run (.throw e) k)
  | n + 1, m, tr, .run (.throw e) (.handle h k) => simulate o n m tr (.run (h e) k)
  | _ + 1, m, tr, t@(.run (.throw _) .done) => (m, tr, t)
  | n + 1, m, tr, .run (.op op) k =>
    match Policy.check m op with
    | .allow => simulate o n (m.after (.issue op)) (tr ++ [.issue op]) (.wait op k)
    | .refuse why =>
      simulate o n (m.after (.refuse op why)) (tr ++ [.refuse op why])
        (.run (.throw (Policy.refusalError why)) k)
  | n + 1, m, tr, .wait op k =>
    match o.answer op with
    | .ok r => simulate o n (m.after (.ret op r)) (tr ++ [.ret op r]) (.run (.pure r) k)
    | .error e => simulate o n (m.after (.fail op e)) (tr ++ [.fail op e]) (.run (.throw e) k)

/-- **The model run is a run of the model**: from a reachable configuration whose first thread
is `t`, `simulate` reaches a reachable configuration. -/
theorem simulate_reach {α : Type} (mc : MonitorConfig) (p : App α) (o : Oracle) (n : Nat)
    (m : Monitor) (tr : List Event) (t : Thread) (rest : List Thread)
    (hs : List (Array String → App Unit)) (h : App.Reach mc p ⟨t :: rest, hs, m, tr⟩) :
    ∃ rest' hs', App.Reach mc p
      ⟨(simulate o n m tr t).2.2 :: rest', hs', (simulate o n m tr t).1,
        (simulate o n m tr t).2.1⟩ := by
  induction n, m, tr, t using simulate.induct (o := o) generalizing rest hs with
  | case1 => exact ⟨rest, hs, by simpa [simulate] using h⟩
  | case2 n m tr _ _ _ x f k ih =>
    simp only [simulate]
    exact ih rest hs (.step h (.silent [] rest _ _ hs m tr (.bind x f k)))
  | case3 n m tr _ _ x hh k ih =>
    simp only [simulate]
    exact ih rest hs (.step h (.silent [] rest _ _ hs m tr (.tryCatch x hh k)))
  | case4 n m tr _ _ a _ f k ih =>
    simp only [simulate]
    exact ih rest hs (.step h (.silent [] rest _ _ hs m tr (.pureBind a f k)))
  | case5 n m tr _ _ a hh k ih =>
    simp only [simulate]
    exact ih rest hs (.step h (.silent [] rest _ _ hs m tr (.pureHandle a hh k)))
  | case6 => exact ⟨rest, hs, by simpa [simulate] using h⟩
  | case7 n m tr _ _ e _ f k ih =>
    simp only [simulate]
    exact ih rest hs (.step h (.silent [] rest _ _ hs m tr (.throwBind e f k)))
  | case8 n m tr _ _ e hh k ih =>
    simp only [simulate]
    exact ih rest hs (.step h (.silent [] rest _ _ hs m tr (.throwHandle e hh k)))
  | case9 => exact ⟨rest, hs, by simpa [simulate] using h⟩
  | case10 n m tr _ _ op k hc ih =>
    simp only [simulate, hc]
    exact ih (rest ++ op.spawned) (hs ++ op.handlers)
      (.step h (.issue [] rest op k hs m tr hc))
  | case11 n m tr _ _ op k why hc ih =>
    simp only [simulate, hc]
    exact ih rest hs (.step h (.refuse [] rest op k hs m tr why hc))
  | case12 n m tr _ _ op k r hc ih =>
    simp only [simulate, hc]
    exact ih rest hs (.step h (.ret [] rest op k hs m tr r))
  | case13 n m tr _ _ op k e hc ih =>
    simp only [simulate, hc]
    exact ih rest hs (.step h (.fail [] rest op k hs m tr e))

/-! ## The invariant: the monitor is the fold of the trace, every event was checked -/

/-- What the monitor required of an event in state `s`. -/
def Event.Checked (s : Monitor) : Event → Prop
  | .issue o => Policy.check s o = .allow
  | _ => True

/-- Every event of a trace was checked against the monitor state before it. -/
def Checked : Monitor → List Event → Prop
  | _, [] => True
  | s, e :: es => e.Checked s ∧ Checked (s.after e) es

/-- `Checked` splits over an append. -/
theorem checked_append (s : Monitor) (l₁ l₂ : List Event) :
    Checked s (l₁ ++ l₂) ↔ Checked s l₁ ∧ Checked (l₁.foldl Monitor.after s) l₂ := by
  induction l₁ generalizing s with
  | nil => simp [Checked]
  | cons e es ih => simp [Checked, ih, and_assoc]

/-- The fields of the monitor after a trace. -/
theorem foldl_after (s : Monitor) (l : List Event) :
    (l.foldl Monitor.after s).cfg = s.cfg ∧
    (l.foldl Monitor.after s).grants = s.grants ++ l.flatMap Event.mints ∧
    (l.foldl Monitor.after s).metaPaths = s.metaPaths ++ l.flatMap Event.metaNames ∧
    (l.foldl Monitor.after s).envOutputs = s.envOutputs ++ l.flatMap Event.envOutputs ∧
    (l.foldl Monitor.after s).startup = (s.startup && l.all (fun e => !e.endsStartup)) ∧
    (l.foldl Monitor.after s).log = s.log ++ l.flatMap Event.files := by
  induction l generalizing s with
  | nil => simp
  | cons e es ih =>
    obtain ⟨h1, h2, h3, h4, h5, h6⟩ := ih (s.after e)
    simp only [List.foldl_cons]
    refine ⟨by rw [h1]; rfl, by rw [h2]; simp [Monitor.after], by rw [h3]; simp [Monitor.after],
      by rw [h4]; simp [Monitor.after], by rw [h5]; simp [Monitor.after, Bool.and_assoc],
      by rw [h6]; simp [Monitor.after]⟩

/-- **The invariant of reachable configurations.** -/
theorem reach_inv {α : Type} {mc : MonitorConfig} {p : App α} {c : Config}
    (h : App.Reach mc p c) :
    c.mon = c.trace.foldl Monitor.after (Monitor.init mc) ∧ Checked (Monitor.init mc) c.trace := by
  induction h with
  | start => simp [Checked]
  | step _ hs ih =>
    obtain ⟨hm, hc⟩ := ih
    cases hs <;> simp only at hm hc ⊢ <;>
      first
      | exact ⟨hm, hc⟩
      | refine ⟨by rw [hm, List.foldl_append]; rfl, (checked_append _ _ _).2 ⟨hc, ?_⟩⟩
        simp only [Checked, Event.Checked, and_true]
        try (rw [← hm]; assumption)

/-- An issued event in a reachable trace passed the check against the monitor that the
events before it built. -/
theorem reach_issue_checked {α β : Type} {mc : MonitorConfig} {p : App α} {c : Config}
    (h : App.Reach mc p c) {pre post : List Event} {o : Op β}
    (he : c.trace = pre ++ Event.issue o :: post) :
    Policy.check (pre.foldl Monitor.after (Monitor.init mc)) o = .allow := by
  have hc := (reach_inv h).2
  rw [he, checked_append] at hc
  exact hc.2.1

/-! ## The theorems -/

/-- **A user-justified mint**: the event that created a grant. -/
inductive UserMint : Event → Grant → Prop
  /-- The open dialog returned the file. -/
  | opened (spec : DialogSpec) (g : Grant) :
      UserMint (.ret (.askOpen spec) (some g)) ⟨g.path, .openDialog⟩
  /-- The save dialog returned the file. -/
  | saved (spec : DialogSpec) (g : Grant) :
      UserMint (.ret (.askSave spec) (some g)) ⟨g.path, .saveDialog⟩
  /-- The save dialog returned the file without the dialog's extension, which was added. -/
  | savedExt (spec : DialogSpec) (g : Grant) (e : String) :
      spec.ext = some e →
      UserMint (.ret (.askSave spec) (some g)) ⟨withExt g.path e, .saveDialog⟩
  /-- A file dropped on the window was taken. -/
  | dropped (g : Grant) :
      UserMint (.ret .takeDrop (some g)) ⟨g.path, .drop⟩
  /-- The user confirmed writing into `t` in a choice dialog. -/
  | confirmed (spec : ChoiceSpec) (t : Grant) :
      UserMint (.ret (.askChoice spec (some t)) spec.grantKey) ⟨t.path, .confirmed⟩
  /-- A command-line path (`cliGrant`, allowed only for a path named by the command line or
  an inspector output variable). -/
  | cli (p : String) (out : Bool) :
      UserMint (.issue (.cliGrant p out)) ⟨p, if out then .cliOutput else .cli⟩
  /-- A native panel or a native file drop of the lean-gtk viewer (macOS, Windows) returned it, or macOS handed it to the
  viewer because the user opened it with the app. -/
  | native (c : WindowCall) (r : c.Result) (g : Grant) :
      g ∈ c.mints r → UserMint (.ret (.window c) r) g
  /-- The lean-gtk viewer stated that the user chose it in a dialog that the viewer itself drew, or
  dropped it on its window. This is the program's report; the monitor only checked that the answer
  was on offer. -/
  | inWindow (a : WindowAnswer) (g : Grant) :
      g ∈ a.mints → UserMint (.issue (.windowAnswer a)) g

/-- Every grant a returned operation mints is a `UserMint`. -/
theorem retMints_user {α : Type} (o : Op α) (r : α) (g : Grant) (h : g ∈ o.retMints r) :
    UserMint (.ret o r) g := by
  cases o <;> simp [Op.retMints] at h
  case askOpen spec =>
    cases r <;> simp at h
    subst h; exact .opened _ _
  case askSave spec =>
    cases r with
    | none => simp at h
    | some g0 =>
      simp only at h
      rcases List.mem_cons.1 h with h | h
      · subst h; exact .saved _ _
      · cases hx : spec.ext with
        | none => simp [hx] at h
        | some e => simp [hx] at h; subst h; exact .savedExt _ _ _ hx
  case takeDrop =>
    cases r <;> simp at h
    subst h; exact .dropped _
  case askChoice spec t =>
    cases t with
    | none => simp at h
    | some t =>
      simp only at h
      by_cases hk : r = spec.grantKey
      · subst hk; simp at h; subst h; exact .confirmed _ _
      · simp [hk] at h
  case window c => exact .native c r g h

/-- Every grant an event mints is a `UserMint`. -/
theorem mints_user (e : Event) (g : Grant) (h : g ∈ e.mints) : UserMint e g := by
  cases e with
  | issue o =>
    cases o <;> simp [Event.mints, Op.issueMints] at h
    case cliGrant => subst h; exact .cli _ _
    case windowAnswer a => exact .inWindow a g h
  | ret o r => exact retMints_user o r g h
  | _ => simp [Event.mints] at h

/-- The grant an issued read uses. -/
def Event.readTarget : Event → Option Grant
  | .issue (.readFile g ..) => some g
  | _ => none

/-- The grant an issued write uses. -/
def Event.writeTarget : Event → Option Grant
  | .issue (.writeFile g _) | .issue (.writeFileAtomic g ..) | .issue (.createDirAll g) => some g
  | _ => none

/-- The path an issued metadata query names. -/
def Event.metaTarget : Event → Option String
  | .issue (.query _ p) => some p
  | _ => none

/-- Whether the event issues the startup font read. -/
def Event.isFontRead : Event → Bool
  | .issue (.startupFonts _) => true
  | _ => false

/-- The folder an issued listing names. -/
def Event.listTarget : Event → Option String
  | .issue (.listDir p) => some p
  | _ => none

/-- Whether the event issues the read of the X authority file. -/
def Event.isAuthorityRead : Event → Bool
  | .issue (.startupAuthority _) => true
  | _ => false

/-- Whether the event opens or closes a file chooser in the viewer's window. -/
def Event.turnsChooser : Event → Bool
  | .issue (.chooserBegin ..) | .issue .chooserEnd | .issue (.windowAnswer (.opened _))
  | .issue (.windowAnswer (.saved _)) => true
  | _ => false

/-- `k` is the first folder of a chooser, or a folder that a listing in `mid` showed. -/
def FolderShown (start : String) (mid : List Event) (k : String) : Prop :=
  k = start ∨ ∃ q es x, Event.ret (.listDir q) (some es) ∈ mid ∧ x ∈ es ∧ x.isDir = true ∧
    k = childPath q x.name

/-- After `pre` a file chooser is open in the viewer's window: `chooserBegin save start`
was issued and no chooser was opened or closed since. `path` is a folder it knows, or one above. -/
def ChooserShows (pre : List Event) (save : Bool) (start path : String) : Prop :=
  ∃ before mid, pre = before ++ .issue (.chooserBegin save start) :: mid ∧
    (∀ e' ∈ mid, e'.turnsChooser = false) ∧ ∃ k, FolderShown start mid k ∧ isAbove path k = true

/-- What the monitor knows of an open chooser comes from the trace since it was opened. -/
theorem chooser_from_trace (mc : MonitorConfig) (l : List Event) (c : Chooser)
    (h : (l.foldl Monitor.after (Monitor.init mc)).chooser = some c) :
    ∃ before mid, l = before ++ .issue (.chooserBegin c.save (c.folders.headD "")) :: mid ∧
      (∀ e' ∈ mid, e'.turnsChooser = false) ∧
      (∀ k ∈ c.folders, FolderShown (c.folders.headD "") mid k) ∧
      (∀ f ∈ c.files, ∃ q es x, Event.ret (.listDir q) (some es) ∈ mid ∧ x ∈ es ∧
        x.isDir = false ∧ f = childPath q x.name) ∧
      (∀ q ∈ c.listed, ∃ es, Event.ret (.listDir q) (some es) ∈ mid) := by
  suffices ∀ r : List Event, ∀ c, (r.reverse.foldl Monitor.after (Monitor.init mc)).chooser = some c →
      ∃ before mid start rest, r.reverse = before ++ .issue (.chooserBegin c.save start) :: mid ∧
        c.folders = start :: rest ∧
        (∀ e' ∈ mid, e'.turnsChooser = false) ∧
        (∀ k ∈ c.folders, FolderShown start mid k) ∧
        (∀ f ∈ c.files, ∃ q es x, Event.ret (.listDir q) (some es) ∈ mid ∧ x ∈ es ∧
          x.isDir = false ∧ f = childPath q x.name) ∧
        (∀ q ∈ c.listed, ∃ es, Event.ret (.listDir q) (some es) ∈ mid) by
    obtain ⟨b, m, st, rest, h1, h2, h3⟩ := this l.reverse c (by simpa using h)
    refine ⟨b, m, ?_⟩
    simp only [h2, List.headD_cons]
    rw [List.reverse_reverse] at h1
    exact ⟨h1, h2 ▸ h3⟩
  intro r
  induction r with
  | nil => intro c h; simp [Monitor.init] at h
  | cons e r ih =>
    intro c h
    simp only [List.reverse_cons, List.foldl_append, List.foldl_cons, List.foldl_nil] at h ⊢
    -- An event that leaves the chooser alone or lengthens it.
    have grow : ∀ c₀, (r.reverse.foldl Monitor.after (Monitor.init mc)).chooser = some c₀ →
        e.turnsChooser = false → c₀.save = c.save →
        (c = c₀ ∨ ∃ q es, e = Event.ret (.listDir q) (some es) ∧ c = Op.retListed (.listDir q) (some es) c₀) →
        ∃ before mid start rest, r.reverse ++ [e] = before ++ .issue (.chooserBegin c.save start) :: mid ∧
          c.folders = start :: rest ∧
          (∀ e' ∈ mid, e'.turnsChooser = false) ∧
          (∀ k ∈ c.folders, FolderShown start mid k) ∧
          (∀ f ∈ c.files, ∃ q es x, Event.ret (.listDir q) (some es) ∈ mid ∧ x ∈ es ∧
            x.isDir = false ∧ f = childPath q x.name) ∧
          (∀ q ∈ c.listed, ∃ es, Event.ret (.listDir q) (some es) ∈ mid) := by
      intro c₀ h₀ ht hs hc
      obtain ⟨b, m, st, rest, h1, h2, h3, h4, h5, h6⟩ := ih c₀ h₀
      have wide : ∀ k, FolderShown st m k → FolderShown st (m ++ [e]) k := by
        rintro k (h | ⟨q, es, x, hm, hx⟩)
        · exact .inl h
        · exact .inr ⟨q, es, x, List.mem_append_left _ hm, hx⟩
      have old5 : ∀ f ∈ c₀.files, ∃ q es x, Event.ret (.listDir q) (some es) ∈ m ++ [e] ∧ x ∈ es ∧
          x.isDir = false ∧ f = childPath q x.name := fun f hf =>
        let ⟨q, es, x, hm, hx⟩ := h5 f hf; ⟨q, es, x, List.mem_append_left _ hm, hx⟩
      have old6 : ∀ q ∈ c₀.listed, ∃ es, Event.ret (.listDir q) (some es) ∈ m ++ [e] := fun q hq =>
        let ⟨es, hm⟩ := h6 q hq; ⟨es, List.mem_append_left _ hm⟩
      have h3' : ∀ e' ∈ m ++ [e], e'.turnsChooser = false := by
        intro e' he'
        rcases List.mem_append.1 he' with h | h
        · exact h3 e' h
        · rw [List.mem_singleton.1 h]; exact ht
      rcases hc with rfl | ⟨q, es, rfl, rfl⟩
      · exact ⟨b, m ++ [e], st, rest, by simp [h1], h2, h3', fun k hk => wide k (h4 k hk), old5, old6⟩
      · refine ⟨b, m ++ [_], st, rest ++ (es.filter (·.isDir)).map (childPath q ·.name),
          by simp [h1, Op.retListed], by simp [Op.retListed, h2], h3', ?_, ?_, ?_⟩
        · intro k hk
          rcases List.mem_append.1 hk with hk | hk
          · exact wide k (h4 k hk)
          · obtain ⟨x, hx, rfl⟩ := List.mem_map.1 hk
            obtain ⟨hx, hd⟩ := List.mem_filter.1 hx
            exact .inr ⟨q, es, x, by simp, hx, hd, rfl⟩
        · intro f hf
          rcases List.mem_append.1 hf with hf | hf
          · exact old5 f hf
          · obtain ⟨x, hx, rfl⟩ := List.mem_map.1 hf
            obtain ⟨hx, hd⟩ := List.mem_filter.1 hx
            exact ⟨q, es, x, by simp, hx, by simpa using hd, rfl⟩
        · intro d hd
          rcases List.mem_append.1 hd with hd | hd
          · exact old6 d hd
          · rw [List.mem_singleton.1 hd]; exact ⟨es, by simp⟩
    change e.chooserAfter _ = some c at h
    cases e with
    | issue o =>
      by_cases hb : (Event.issue o).turnsChooser = true
      · cases o <;> simp [Event.turnsChooser] at hb
        case windowAnswer a => cases a <;> simp [Event.chooserAfter, Op.chooserIssue] at h hb
        · rename_i sv st
          simp only [Event.chooserAfter, Op.chooserIssue, Option.some.injEq] at h
          subst h
          exact ⟨r.reverse, [], st, [], rfl, rfl, by simp, by simp [FolderShown], by simp, by simp⟩
        · simp [Event.chooserAfter, Op.chooserIssue] at h
      · have hb : (Event.issue o).turnsChooser = false := by simpa using hb
        refine grow c ?_ hb rfl (.inl rfl)
        cases o with
        | windowAnswer a =>
          cases a <;> first
            | exact h
            | simp [Event.turnsChooser] at hb
        | _ =>
          first
            | exact h
            | simp [Event.turnsChooser] at hb
    | ret o x =>
      obtain ⟨c₀, h₀, rfl⟩ := Option.map_eq_some_iff.1 h
      cases o
      case listDir q =>
        cases x with
        | none => exact grow c₀ h₀ rfl rfl (.inl rfl)
        | some es => exact grow c₀ h₀ rfl rfl (.inr ⟨q, es, rfl, rfl⟩)
      all_goals exact grow c₀ h₀ rfl rfl (.inl rfl)
    | fail o x => exact grow c h rfl rfl (.inl rfl)
    | refuse o x => exact grow c h rfl rfl (.inl rfl)
    | callback a => exact grow c h rfl rfl (.inl rfl)

/-- The target of an overwrite confirmation: of the question that a dialog of the interpreter asks, or of the
lean-gtk viewer's report that the user agreed in a question of its own. -/
def Op.confirmTarget {α : Type} : Op α → Option Grant
  | .askChoice _ target => target
  | .windowAnswer a => match a with
    | .overwrite t => some t
    | _ => none
  | _ => none

/-- `Op.confirmTarget` of an issued operation. -/
def Event.confirmTarget : Event → Option Grant
  | .issue o => o.confirmTarget
  | _ => none

/-- **Every operation with a file-system capability is a read, a write, a metadata query, the
startup font read, a folder listing or the startup read of the X authority file**, each covered by `fs_ops_user_justified`; there is no other file
operation, in particular no delete. -/
theorem fs_ops_covered {α : Type} (o : Op α)
    (h : o.cap = .fsRead ∨ o.cap = .fsWrite ∨ o.cap = .fsMeta) :
    (Event.issue o).readTarget.isSome ∨ (Event.issue o).writeTarget.isSome ∨
      (Event.issue o).metaTarget.isSome ∨ (Event.issue o).isFontRead ∨
      (Event.issue o).listTarget.isSome ∨ (Event.issue o).isAuthorityRead := by
  cases o <;> simp_all [Op.cap, Event.readTarget, Event.writeTarget, Event.metaTarget,
    Event.isFontRead, Event.listTarget, Event.isAuthorityRead]

/-- **File operations happen only at the user's request.** In every reachable trace of every
program, for an event `e` with the events `pre` before it:
* a read's grant was minted in `pre` by an open or save dialog, a file dropped on the window, a file that
  macOS hands to the viewer because the user opened it with the app, a confirmation or the command line (`UserMint`);
* a write's grant was minted in `pre` and is writable (save dialog, confirmation, inspector
  output), or names a file directly inside an inspector output folder minted in `pre`;
* a metadata query names a path made queryable in `pre` (a minted grant's path or folder, or
  a resolved name of an allowed query, or its folder);
* the startup font read comes before any event that ends startup (handler installed,
  confinement, `endStartup`);
* an overwrite confirmation's target was minted in `pre`, also when the lean-gtk viewer reports it;
* a folder is listed only while a file chooser of the lean-gtk viewer is open, and it is a folder that
  this chooser knows (its first one, or one seen in a listing) or one above (`ChooserShows`);
* the X authority file is read before any event that ends startup.

`UserMint` includes the lean-gtk viewer's own report of what the user chose (`UserMint.inWindow`). -/
theorem fs_ops_user_justified {α : Type} (mc : MonitorConfig) (p : App α) (c : Config)
    (hr : App.Reach mc p c) (pre post : List Event) (e : Event)
    (he : c.trace = pre ++ e :: post) :
    (∀ g, e.readTarget = some g → ∃ e' ∈ pre, UserMint e' g) ∧
    (∀ g, e.writeTarget = some g →
      (∃ e' ∈ pre, UserMint e' g ∧ g.writable = true) ∨
      (∃ d, ∃ e' ∈ pre, UserMint e' d ∧ d.source = .cliOutput ∧ isChildPath d.path g.path = true)) ∧
    (∀ path, e.metaTarget = some path → ∃ e' ∈ pre, path ∈ e'.metaNames) ∧
    (e.isFontRead = true → ∀ e' ∈ pre, e'.endsStartup = false) ∧
    (∀ t, e.confirmTarget = some t → ∃ e' ∈ pre, UserMint e' t) ∧
    (∀ path, e.listTarget = some path → ∃ save start, ChooserShows pre save start path) ∧
    (e.isAuthorityRead = true → ∀ e' ∈ pre, e'.endsStartup = false) := by
  obtain ⟨-, hg, hmeta, -, hst, -⟩ := foldl_after (Monitor.init mc) pre
  have init : (Monitor.init mc).grants = [] ∧ (Monitor.init mc).metaPaths = [] ∧
      (Monitor.init mc).startup = true := ⟨rfl, rfl, rfl⟩
  have minted : ∀ g, g ∈ (pre.foldl Monitor.after (Monitor.init mc)).grants →
      ∃ e' ∈ pre, UserMint e' g := by
    intro g hm
    rw [hg, init.1, List.nil_append, List.mem_flatMap] at hm
    obtain ⟨e', he', hm⟩ := hm
    exact ⟨e', he', mints_user e' g hm⟩
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · intro g hg'
    cases e with
    | issue o =>
      cases o <;> simp [Event.readTarget] at hg'
      subst hg'
      exact minted _ (List.contains_iff_mem.1 (Decision.need_allow (Policy.check_allow (reach_issue_checked hr he)).2))
    | _ => simp [Event.readTarget] at hg'
  · intro g hg'
    have go : (pre.foldl Monitor.after (Monitor.init mc)).canWrite g = true →
        (∃ e' ∈ pre, UserMint e' g ∧ g.writable = true) ∨
        (∃ d, ∃ e' ∈ pre, UserMint e' d ∧ d.source = .cliOutput ∧
          isChildPath d.path g.path = true) := by
      intro hc
      simp only [Monitor.canWrite, Bool.or_eq_true, Bool.and_eq_true, List.any_eq_true,
        beq_iff_eq] at hc
      rcases hc with ⟨hc, hw⟩ | ⟨d, hd, hs, hch⟩
      · exact .inl ((minted g (List.contains_iff_mem.1 hc)).elim fun e' ⟨h1, h2⟩ =>
          ⟨e', h1, h2, hw⟩)
      · obtain ⟨e', h1, h2⟩ := minted d hd
        exact .inr ⟨d, e', h1, h2, hs, hch⟩
    cases e with
    | issue o =>
      cases o <;> simp [Event.writeTarget] at hg' <;> subst hg' <;>
        exact go (Decision.need_allow (Policy.check_allow (reach_issue_checked hr he)).2)
    | _ => simp [Event.writeTarget] at hg'
  · intro path hp
    cases e with
    | issue o =>
      cases o <;> simp [Event.metaTarget] at hp
      subst hp
      have hc := List.contains_iff_mem.1 (Decision.need_allow (Policy.check_allow (reach_issue_checked hr he)).2)
      rw [hmeta, init.2.1, List.nil_append, List.mem_flatMap] at hc
      exact hc
    | _ => simp [Event.metaTarget] at hp
  · intro hf
    cases e with
    | issue o =>
      cases o <;> simp [Event.isFontRead] at hf
      have hc := Decision.need_allow (Policy.check_allow (reach_issue_checked hr he)).2
      rw [hst, init.2.2, Bool.true_and, List.all_eq_true] at hc
      intro e' he'
      simpa using hc e' he'
    | _ => simp [Event.isFontRead] at hf
  · intro t ht
    cases e with
    | issue o =>
      have hc := (Policy.check_allow (reach_issue_checked hr he)).2
      cases o <;> simp [Event.confirmTarget, Op.confirmTarget] at ht
      · subst ht
        exact minted _ (List.contains_iff_mem.1 (Decision.need_allow hc))
      · rename_i a
        cases a <;> simp at ht
        subst ht
        exact minted _ (List.contains_iff_mem.1 (Decision.need_allow hc))
    | _ => simp [Event.confirmTarget] at ht
  · intro path hp
    cases e with
    | issue o =>
      cases o <;> simp [Event.listTarget] at hp
      subst hp
      have hc := Decision.need_allow (Policy.check_allow (reach_issue_checked hr he)).2
      obtain ⟨c, h1, h2⟩ := (Option.any_eq_true ..).1 hc
      obtain ⟨k, hk, ha⟩ := List.any_eq_true.1 h2
      obtain ⟨before, mid, h3, h4, h5, -, -⟩ := chooser_from_trace mc pre c h1
      exact ⟨c.save, _, before, mid, h3, h4, k, h5 k hk, ha⟩
    | _ => simp [Event.listTarget] at hp
  · intro hf
    cases e with
    | issue o =>
      cases o <;> simp [Event.isAuthorityRead] at hf
      have hc := Decision.need_allow (Policy.check_allow (reach_issue_checked hr he)).2
      rw [hst, init.2.2, Bool.true_and, List.all_eq_true] at hc
      intro e' he'
      simpa using hc e' he'
    | _ => simp [Event.isAuthorityRead] at hf

/-- An event that confirms `address` is the answer `openInBrowser` to the dialog that showed
exactly `address`, or the lean-gtk viewer's report of exactly `address`. -/
theorem confirmedUri_eq {e : Event} {address : String} (h : e.confirmedUri = some address) :
    e = .ret (.askUri address) .openInBrowser ∨ e = .issue (.windowAnswer (.link address)) := by
  cases e with
  | ret o r =>
    cases o <;> simp [Event.confirmedUri, Op.retConfirmsUri] at h
    cases r <;> simp at h
    subst h; exact .inl rfl
  | issue o =>
    cases o <;> simp [Event.confirmedUri, Op.issueConfirmsUri] at h
    rename_i a
    cases a <;> simp [WindowAnswer.confirms] at h
    subst h; exact .inr rfl
  | _ => simp [Event.confirmedUri] at h

/-- **The unused confirmations are counted exactly**: over a checked trace, for every address,
those left at the end plus the openings are those at the start plus the confirmations. -/
theorem uris_count (address : String) (s : Monitor) (l : List Event) (h : Checked s l) :
    (l.foldl Monitor.after s).uris.count address + (l.filterMap Event.openedUri).count address =
      s.uris.count address + (l.filterMap Event.confirmedUri).count address := by
  induction l generalizing s with
  | nil => simp
  | cons e es ih =>
    obtain ⟨he, hes⟩ := h
    have ih := ih _ hes
    -- One event: what it takes away was there, because the check passed.
    have one : (e.urisAfter s.uris).count address + e.openedUri.toList.count address =
        s.uris.count address + e.confirmedUri.toList.count address := by
      cases ho : e.openedUri with
      | none => simp [Event.urisAfter, ho, List.count_append]
      | some a =>
        have hmem : a ∈ s.uris := by
          cases e with
          | issue o =>
            cases o <;> simp [Event.openedUri, Op.opensUri] at ho
            subst ho
            have hc := Decision.need_allow (Policy.check_allow he).2
            simp only [Monitor.canOpenUri, Bool.and_eq_true] at hc
            exact List.contains_iff_mem.1 hc.2
          | _ => simp [Event.openedUri] at ho
        have hp := (List.perm_cons_erase hmem).count_eq address
        simp only [Event.urisAfter, ho, List.count_append, Option.toList_some]
        rw [hp, List.count_cons, List.count_cons, List.count_nil]
        omega
    have split (f : Event → Option String) : ((e :: es).filterMap f).count address =
        (f e).toList.count address + (es.filterMap f).count address := by
      cases hf : f e <;> simp [hf, List.count_cons, Nat.add_comm]
    rw [List.foldl_cons, split, split]
    have hu : (s.after e).uris = e.urisAfter s.uris := rfl
    rw [hu] at ih
    omega

/-- **A web address is opened only after the user confirmed exactly it** (task 28.17). In every
reachable trace of every program, when an operation hands `address` to the web browser:
* the address may be opened at all (`Links.openable`; `Links.openable_web`: printable ASCII, and
  `http://` or `https://`);
* earlier in the trace the dialog that showed exactly this text was answered `openInBrowser`, or the
  lean-gtk viewer reported that the user confirmed exactly this text in its window;
* the confirmations of this text so far outnumber its earlier openings, so each confirmation
  serves for one opening only. -/
theorem openUri_confirmed {α : Type} (mc : MonitorConfig) (p : App α) (c : Config)
    (hr : App.Reach mc p c) (pre post : List Event) (address : String)
    (he : c.trace = pre ++ Event.issue (Op.openUri address) :: post) :
    App.Links.openable address = true ∧
    (Event.ret (Op.askUri address) .openInBrowser ∈ pre ∨
      Event.issue (Op.windowAnswer (.link address)) ∈ pre) ∧
    (pre.filterMap Event.openedUri).count address <
      (pre.filterMap Event.confirmedUri).count address := by
  have hk := (reach_inv hr).2
  rw [he, checked_append] at hk
  have hc := Decision.need_allow (Policy.check_allow (reach_issue_checked hr he)).2
  simp only [Monitor.canOpenUri, Bool.and_eq_true] at hc
  have hpos := List.count_pos_iff.2 (List.contains_iff_mem.1 hc.2)
  have hcount := uris_count address _ pre hk.1
  have h0 : (Monitor.init mc).uris.count address = 0 := rfl
  have hlt : (pre.filterMap Event.openedUri).count address <
      (pre.filterMap Event.confirmedUri).count address := by omega
  refine ⟨hc.1, ?_, hlt⟩
  obtain ⟨e', hm, hconf⟩ :=
    List.mem_filterMap.1 (List.count_pos_iff.1 (Nat.lt_of_le_of_lt (Nat.zero_le _) hlt))
  rcases confirmedUri_eq hconf with h | h
  · exact .inl (h ▸ hm)
  · exact .inr (h ▸ hm)

/-- **Only confirmed web addresses are opened**: `openUri_confirmed` with the meaning of
`Links.openable` written out, the form of the primary spec `LeanPdfSpec.web_address_confirmed`. -/
theorem web_address_confirmed {α : Type} (mc : MonitorConfig) (p : App α) (c : Config)
    (hr : App.Reach mc p c) (pre post : List Event) (address : String)
    (he : c.trace = pre ++ Event.issue (Op.openUri address) :: post) :
    (Event.ret (Op.askUri address) .openInBrowser ∈ pre ∨
      Event.issue (Op.windowAnswer (.link address)) ∈ pre) ∧
    (pre.filterMap Event.openedUri).count address <
      (pre.filterMap Event.confirmedUri).count address ∧
    (∀ ch ∈ address.toList, 0x21 ≤ ch.toNat ∧ ch.toNat ≤ 0x7E) ∧
    ("http://".toList <+: address.toList.map Char.toLower ∨
      "https://".toList <+: address.toList.map Char.toLower) :=
  have h := openUri_confirmed mc p c hr pre post address he
  ⟨h.2.1, h.2.2, App.Links.openable_web h.1⟩

/-- **Every operation with the `browser` capability is an `openUri`**, so `openUri_confirmed`
covers them all. -/
theorem browser_ops_covered {α : Type} (o : Op α) (h : o.cap = .browser) :
    (Event.issue o).openedUri.isSome := by
  cases o <;> simp_all [Op.cap, Event.openedUri, Op.opensUri]

/-- The Tcl words of an issued event. -/
def Event.tclTokens : Event → List String
  | .issue o => o.tclTokens
  | _ => []

/-- Whether an issued event's Tcl has a numeric escape where it would be evaluated. -/
def Event.tclNumericEscape : Event → Bool
  | .issue o => o.tclNumericEscape
  | _ => false

/-- An environment value enters `envOutputs` only as the answer to a `getEnv` of an output
variable. -/
theorem mem_envOutputs {path : String} {e : Event} (h : path ∈ e.envOutputs) :
    ∃ k, k.isOutput = true ∧ e = .ret (.getEnv k) (some path) := by
  cases e with
  | ret o r =>
    cases o <;> simp [Event.envOutputs, Op.retEnv] at h
    case getEnv k =>
      cases r with
      | none => simp at h
      | some v =>
        by_cases hk : k.isOutput = true
        · simp [hk] at h; subst h; exact ⟨k, hk, rfl⟩
        · simp [hk] at h
  | _ => simp [Event.envOutputs] at h

/-- **Command-line grants name only command-line paths** (the rule `Monitor.cliNamed` that
`fs_ops_user_justified`'s `UserMint.cli` leaves to the monitor). In every reachable trace of
every program, an issued `cliGrant path out` names a command-line argument (`path` itself or
an argument ending in `=path`), or a value that an earlier `getEnv` of an output variable
returned; and a writable one (`out`) needs a monitor configured for outputs (the
inspector). -/
theorem cliGrant_named {α : Type} (mc : MonitorConfig) (p : App α) (c : Config)
    (hr : App.Reach mc p c) (pre post : List Event) (path : String) (out : Bool)
    (he : c.trace = pre ++ Event.issue (Op.cliGrant path out) :: post) :
    ((∃ a ∈ mc.args, a = path ∨ a.endsWith ("=" ++ path) = true) ∨
      ∃ e' ∈ pre, ∃ k, k.isOutput = true ∧ e' = .ret (.getEnv k) (some path)) ∧
    (out = true → mc.cliOutputs = true) := by
  have hc := Decision.need_allow (Policy.check_allow (reach_issue_checked hr he)).2
  obtain ⟨hcfg, -, -, henv, -, -⟩ := foldl_after (Monitor.init mc) pre
  simp only [Monitor.cliNamed, hcfg, henv, Bool.and_eq_true, Bool.or_eq_true,
    List.any_eq_true, beq_iff_eq] at hc
  obtain ⟨hn, ho⟩ := hc
  refine ⟨?_, fun hout => ?_⟩
  · rcases hn with ⟨a, ha, h⟩ | h
    · exact .inl ⟨a, ha, h⟩
    · right
      have h' : path ∈ (Monitor.init mc).envOutputs ++ pre.flatMap Event.envOutputs :=
        List.contains_iff_mem.1 h
      simp only [Monitor.init, List.nil_append, List.mem_flatMap] at h'
      obtain ⟨e', he', hm⟩ := h'
      exact ⟨e', he', mem_envOutputs hm⟩
  · simp [hout] at ho; simpa [Monitor.init] using ho

/-- **The Tcl stream is safe**: in every reachable trace of every program, no issued `tcl` or
`tclScript` operation contains `socket`, `open`, `exec`, `file` or `send` among its Tcl words
(`Tcl.wordsTokens`, `Tcl.scriptTokens`), nor a numeric backslash escape where Tcl would
evaluate it. (Every other event has no Tcl words.) -/
theorem tclStream_safe {α : Type} (mc : MonitorConfig) (p : App α) (c : Config)
    (hr : App.Reach mc p c) (e : Event) (he : e ∈ c.trace) :
    (∀ w ∈ e.tclTokens, w ∉ Tcl.forbidden) ∧ e.tclNumericEscape = false := by
  obtain ⟨pre, post, hsplit⟩ := List.append_of_mem he
  cases e with
  | issue o =>
    have hk := reach_issue_checked hr hsplit
    cases o
    case tcl ws =>
      have hc := Decision.need_allow (Policy.check_allow hk).2
      simp only [Bool.and_eq_true, Bool.not_eq_true', List.any_eq_false] at hc
      exact ⟨fun w hw hf => hc.1 w hw (List.contains_iff_mem.2 hf), hc.2⟩
    case tclScript sc =>
      have hc := Decision.need_allow (Policy.check_allow hk).2
      simp only [Bool.and_eq_true, Bool.not_eq_true', List.any_eq_false] at hc
      exact ⟨fun w hw hf => hc.1 w hw (List.contains_iff_mem.2 hf), hc.2⟩
    all_goals simp [Event.tclTokens, Event.tclNumericEscape, Op.tclTokens, Op.tclNumericEscape]
  | _ => simp [Event.tclTokens, Event.tclNumericEscape]

/-- The words of a `tcl` command are among its checked Tcl words. -/
theorem tcl_words_checked (ws : List String) (w : String) (h : w ∈ ws) :
    w ∈ (Event.issue (Op.tcl ws)).tclTokens := by
  simp [Event.tclTokens, Op.tclTokens, Tcl.wordsTokens, h]

/-- **The files-touched list is complete**: the monitor's log equals the file projection of
the trace (`Event.files`: reads, writes, folders created, metadata queries, startup fonts). -/
theorem filesTouched_eq_fsOps {α : Type} (mc : MonitorConfig) (p : App α) (c : Config)
    (hr : App.Reach mc p c) : c.mon.log = c.trace.flatMap Event.files := by
  rw [(reach_inv hr).1, (foldl_after _ _).2.2.2.2.2]
  rfl

/-- **Reading the log does not change it** (task 17.8): `Op.filesTouched` is passive, so it is
allowed in every state, has the `lifecycle` capability (not a file-system one), adds no entry
to the log and leaves the whole monitor as it was, whatever answer it returns. -/
theorem filesTouched_log_unchanged (s : Monitor) :
    Op.filesTouched.cap = .lifecycle ∧ Policy.check s Op.filesTouched = .allow ∧
    s.after (.issue Op.filesTouched) = s ∧ (∀ r, s.after (.ret Op.filesTouched r) = s) ∧
    Event.files (.issue Op.filesTouched) = [] ∧ ∀ r, Event.files (.ret Op.filesTouched r) = [] :=
  ⟨rfl, (passive_transparent _ rfl s).1, (passive_transparent _ rfl s).2.1,
    (passive_transparent _ rfl s).2.2, rfl, fun _ => rfl⟩

/-- The refusal count is the number of refusal events (17.4b asserts zero). -/
theorem refusals_eq {α : Type} (mc : MonitorConfig) (p : App α) (c : Config)
    (hr : App.Reach mc p c) : c.mon.refusals = (c.trace.map Event.refusals).sum := by
  rw [(reach_inv hr).1]
  suffices ∀ (s : Monitor) (l : List Event),
      (l.foldl Monitor.after s).refusals = s.refusals + (l.map Event.refusals).sum by
    simpa [Monitor.init] using this (Monitor.init mc) c.trace
  intro s l
  induction l generalizing s with
  | nil => simp
  | cons e es ih => simp [ih, Monitor.after, Nat.add_assoc]

/-- The capability of an event (a callback is `ui`). -/
def Event.cap : Event → Capability
  | .issue o | .ret o _ | .fail o _ | .refuse o _ => o.cap
  | .callback _ => .ui

/-- No event of any trace uses a camera. -/
theorem no_camera_trace (e : Event) : e.cap ≠ .camera := by
  cases e <;> simp [Event.cap, no_camera]

/-- No event of any trace uses a microphone. -/
theorem no_microphone_trace (e : Event) : e.cap ≠ .microphone := by
  cases e <;> simp [Event.cap, no_microphone]

/-- No event of any trace uses the network. -/
theorem no_network_trace (e : Event) : e.cap ≠ .network := by
  cases e <;> simp [Event.cap, no_network]

/-! ## The two window toolkits (task 30.7a) -/

/-- **An operation of the other window toolkit is never issued**, by any program. -/
theorem other_toolkit_never_issued {α β : Type} {mc : MonitorConfig} {p : App α} {c : Config}
    (hr : App.Reach mc p c) (o : Op β) (h : o.fits mc.toolkit = false) :
    Event.issue o ∉ c.trace := by
  intro hm
  obtain ⟨pre, post, he⟩ := List.append_of_mem hm
  have hf := (Policy.check_allow (reach_issue_checked hr he)).1
  rw [(foldl_after _ _).1] at hf
  simp [Monitor.init, h] at hf

/-- **The operations of the lean-gtk viewer's window**: the connection to the local display server,
its shared memory, the calls of the macOS and Windows window shims, and the notices that a file
chooser in the window opened or closed, and the viewer's report of what the user answered in it. -/
def Op.isDisplayOp {α : Type} : Op α → Bool
  | .displayConnect _ | .displayRead .. | .displayWrite .. | .displayWait .. | .displayClose _
  | .displayReserve _ | .displayFill .. | .displayAttach .. | .window _
  | .chooserBegin .. | .chooserEnd | .windowAnswer _ => true
  | _ => false

/-- The display connection an operation uses, if any. -/
def Op.usesDisplay {α : Type} : Op α → Option DisplayId
  | .displayRead d _ | .displayWrite d .. | .displayWait d .. | .displayClose d
  | .displayAttach d .. => some d
  | _ => none

/-- **For the programs that exist without lean-gtk nothing is added**: under the configuration of the
Tk viewer, the inspector and the worker (`tk`, the default) no reachable trace issues an operation of
the lean-gtk viewer's window, one with the capability `display`, a folder listing, a read of the X
authority file, or a read of `DISPLAY` (the last part covers every operation of that toolkit). -/
theorem tk_no_display_op {α β : Type} {mc : MonitorConfig} {p : App α} {c : Config}
    (ht : mc.toolkit = .tk) (hr : App.Reach mc p c) (o : Op β) (hm : Event.issue o ∈ c.trace) :
    o.isDisplayOp = false ∧ o.cap ≠ .display ∧ o.toolkit? ≠ some .leanGtk := by
  have hf : o.fits .tk = true := by
    cases h : o.fits .tk
    · exact absurd hm (other_toolkit_never_issued hr o (ht ▸ h))
    · rfl
  refine ⟨?_, ?_, fun h => by simp [Op.fits, h] at hf⟩ <;>
    cases o <;> simp_all [Op.fits, Op.toolkit?, Op.isDisplayOp, Op.cap]

/-- **In the programs that exist without lean-gtk a web address is opened only after the dialog for it
was answered**: `web_address_confirmed` as it read before the lean-gtk viewer, for the configuration of
the Tk viewer, the inspector and the worker; the form of `LeanPdfSpec.web_address_confirmed_tk`. -/
theorem web_address_confirmed_tk {α : Type} (mc : MonitorConfig) (p : App α) (c : Config)
    (ht : mc.toolkit = .tk) (hr : App.Reach mc p c) (pre post : List Event) (address : String)
    (he : c.trace = pre ++ Event.issue (Op.openUri address) :: post) :
    Event.ret (Op.askUri address) .openInBrowser ∈ pre ∧
    (pre.filterMap Event.openedUri).count address <
      (pre.filterMap Event.confirmedUri).count address ∧
    (∀ ch ∈ address.toList, 0x21 ≤ ch.toNat ∧ ch.toNat ≤ 0x7E) ∧
    ("http://".toList <+: address.toList.map Char.toLower ∨
      "https://".toList <+: address.toList.map Char.toLower) := by
  have h := web_address_confirmed mc p c hr pre post address he
  refine ⟨h.1.resolve_right fun hw => ?_, h.2⟩
  exact other_toolkit_never_issued hr _ (by rw [ht]; rfl) (he ▸ List.mem_append_left _ hw)

/-- The display connections after a trace. -/
theorem foldl_displays (s : Monitor) (l : List Event) :
    (l.foldl Monitor.after s).displays = s.displays ++ l.flatMap Event.displays := by
  induction l generalizing s with
  | nil => simp
  | cons e l ih => rw [List.foldl_cons, ih]; simp [Monitor.after]

/-- **The lean-gtk viewer's window is the local display and nothing else.** In every reachable trace
of every program under the lean-gtk configuration, an issued operation with the capability `ui` or
`display` is one of `Op.isDisplayOp` (so none is a Tk operation), and an operation on a display
connection uses one that an earlier `displayConnect n` returned, with `n` the number of a local
display. -/
theorem display_ops_local {α β : Type} (mc : MonitorConfig) (p : App α) (c : Config)
    (hk : mc.toolkit = .leanGtk) (hr : App.Reach mc p c) (pre post : List Event) (o : Op β)
    (he : c.trace = pre ++ Event.issue o :: post) :
    (o.cap = .ui ∨ o.cap = .display → o.isDisplayOp = true) ∧
    ∀ d, o.usesDisplay = some d → ∃ n : Nat, Event.ret (Op.displayConnect n) d ∈ pre := by
  obtain ⟨hfit, hrule⟩ := Policy.check_allow (reach_issue_checked hr he)
  rw [(foldl_after _ _).1] at hfit
  refine ⟨fun hc => ?_, fun d hd => ?_⟩
  · have : o.fits .leanGtk = true := by simpa [Monitor.init, hk] using hfit
    cases o <;> simp_all [Op.cap, Op.fits, Op.toolkit?, Op.isDisplayOp]
  · have hmem : d ∈ (pre.foldl Monitor.after (Monitor.init mc)).displays := by
      cases o <;> simp only [Op.usesDisplay, Option.some.injEq, reduceCtorEq] at hd <;>
        subst hd <;> exact List.contains_iff_mem.1 (Decision.need_allow hrule)
    rw [foldl_displays] at hmem
    simp only [Monitor.init, List.nil_append, List.mem_flatMap] at hmem
    obtain ⟨e, hm, hin⟩ := hmem
    cases e with
    | ret o r =>
      cases o <;> simp [Event.displays, Op.retDisplay] at hin
      subst hin; exact ⟨_, hm⟩
    | _ => simp [Event.displays] at hin

end LeanPdf.Shell.Effect
