# What `viewer-gtk` has, has differently, or lacks

Ledger task 30.4, Phase 30 of [progress.md](../../progress.md), Decision D30 (7). Written 2026-12-26 as a plan; brought to what is
built on 2026-12-28 (30.25).

This account compares the preview viewer [`viewer-gtk`](viewer-gtk.md) with the two viewers that ship: the Tk viewer (Linux,
Windows; [viewer.md](viewer.md)) and the Swift app (macOS; [macos-design.md](macos-design.md)). Both keep
shipping. Nothing here is taken away from anyone.

**`viewer-gtk` exists, as a preview in no release.** Its column says what is built. The tasks that built a part updated its rows. 30.25 checked the
cells that still said *planned* against the sources and the names of the test cases, and ran nothing.

**How to read it**

* **New viewer**: *built* or *yes* (it does the same), *differently* (it does it another way; the cell says
  how), *lacks* or *will lack*. *Built on Linux* means that it was seen or tested there; the program is the same on macOS and Windows,
  where CI runs the headless cases (**H** and **W** in Part 2) too. A cell without a platform is about all three.
* **Row or need**: `30.x` is the ledger row that builds it. `G…` and `N…` are in the requirements document. `P0` is the
  ledger's list of the human's choices. **gap n** means that neither a row nor a requirement covers it (§1.14).
* *Met since 2026-12-26*: in lean-gtk since its PR #38, and in the commit that we pin.
* **New test case**: names are defined in Part 2. "—" means none.
* **macOS since 30.16a**: the viewer is built as `LeanPdfGtk.app`. 30.16a ran in real windows on the CI's macOS 26. What a cell calls
  *built for macOS (30.16b)* was run on Linux only, with a stand-in for AppKit (`SRC/NATIVE/macos/gtk/fake.sh`). §1.17 lists it.
* **Windows since 30.17a**: the viewer is built as `viewer-gtk-win.exe`. It was compiled and linked for Windows and
  run on Linux with a stand-in for Win32 (`SRC/NATIVE/windows/gtk/fake.sh`). On the CI's Windows the window of 30.17a opened,
  took input and closed. What a cell calls *built for Windows (30.17b)* was run with the stand-in only. §1.18 lists it.
* *Built on Linux* in a row about files or links: with 30.7b and 30.14b. macOS and Windows followed with 30.16b and 30.17b.
* "Mac" keys are those of the Swift app. The Tk keys are those of Linux and Windows.

## Part 1: features

### 1.1 Opening and files

| Feature | Linux/Windows (Tk) | macOS (Swift) | New viewer | Row or need | New test case |
|---|---|---|---|---|---|
| Open a file, `Cmd.openFile` | Ctrl+O, menu, `»` menu; Tk or Windows dialog | ⌘O, menu; system panel | built on Linux. Differently: Linux has a chooser drawn in the window, which lists a folder in the background and says so if it takes long; built for macOS (30.16b): the system's panel; built for Windows (30.17b): the system's dialog | 30.14b, 30.37, G4i | `gui.chooser.grant` |
| Only PDF files offered in the dialog | yes, with "All files" | yes | built on Linux, also "All files"; built for macOS (30.16b) and Windows (30.17b), without "All files" | 30.14b, 30.37, G4i | `gui.chooser.grant` |
| Dialog starts in a sensible folder | Save and Import: that of the opened file | Save: that of the opened file; else the system's choice | built on Linux: that of the opened file, else home; macOS and Windows lack it: the system's choice | 30.14b, N4 | `gui.chooser.grant` |
| The app asks for a file when started without one | yes | yes | built on Linux. The in-window chooser may start before any file is open only if `HOME` is set; without it the chooser says so and lists nothing | 30.14b | `gui.start.cli`, `gui.chooser.grant` |
| Drop a file on the window: rules, refusals, "N other files ignored" | yes | yes | built on Linux; the refusals have the words of `App/Drop.lean`. Differently: a drag with time stamp 0 is refused by lean-gtk; "N other files ignored" is said once, not beside every later status; built for macOS (30.16b) and Windows (30.17b) | 30.14b, 30.31, G4d | `gui.open.drop` |
| A drag that would open nothing is refused while over the window | no | yes | will lack; the status line says why after the drop | N9 | `gui.open.drop` |
| Files on a Windows network path | yes (no rule against it in the toolkit; not tested) | not applicable | lacks in dialog and drop, unless the share has a drive letter. The dialog's choice of such a file opens the chooser in the window, which shows shares; after such a drop nothing is said. On the command line it works as a path with a drive (30.17b, checked with made-up paths) | 30.17, G1c | `gui.open.drop` |
| Open from the file manager | Linux: desktop file; Windows: Open With starts the program with the path | Finder, Dock icon, `open -a`, also while running | Linux: built (30.22), the bundle's installer adds a menu entry of its own; it names no file type, so the preview is not proposed for PDFs. Windows: by the program's icon only (§1.18). macOS: built (30.34, §1.17), also while running; in the menu Open With and not the default app | 30.22, 30.34, G4e | `gui.os.open-document` |
| Recent documents | no | system list (Dock menu) | will lack | **gap 7** | — |
| Close the document, `Cmd.close` | Ctrl+W; the window stays, empty | ⌘W closes the window | built on Linux: asks about unsaved marks; on macOS as in Tk, since the window is the only one | 30.14a | `gui.window.close` |
| Quit, `Cmd.quit` | Ctrl+Q, close button | ⌘Q, Dock, application menu | built on Linux: asks about unsaved marks; also while a file is read that never ends (a pipe, a network folder), where the Tk window stands still; built for macOS (30.16b): in the application menu, with the same question | 30.14a, 30.35, 30.42, G4g | `gui.window.close` |
| Repaired and encrypted (empty password) files open | yes | yes | built | 30.14 | `gui.warn.flags` |
| Opening never stalls the window; 20 s limit; a newer open replaces an older one | yes; the window is empty meanwhile | yes; the old document stays meanwhile | as Tk. The file of the command line: built on Linux; Close ends an open under way. A second file: built on Linux | 30.14b | `gui.open.stall` |
| Without the worker program nothing opens, with a message | yes | yes | built, differently: no window opens, and the program ends with exit code 1 | 30.14 | `gui.work.none` |
| Several documents or tabs | no | no | no | not planned (issue #13) | — |
| Printing | no | no | no | out of scope | — |

### 1.2 Pages, zoom, scrolling

| Feature | Linux/Windows (Tk) | macOS (Swift) | New viewer | Row or need | New test case |
|---|---|---|---|---|---|
| Next page, `Cmd.nextPage` | toolbar ∨, Go menu | same | built on Linux | 30.13 | `gui.view.pages` |
| Previous page, `Cmd.prevPage` | toolbar ∧, Go menu | same | built on Linux | 30.13 | `gui.view.pages` |
| First page, `Cmd.firstPage` | Home | ⌘↑, Home | built on Linux | 30.13 | `gui.view.pages` |
| Last page, `Cmd.lastPage` | End | ⌘↓, End | built on Linux | 30.13 | `gui.view.pages` |
| Page keys: Page Up and Down, Space, arrows; next page at the edge | yes | yes | built on Linux | 30.11 | `gui.view.anchor` |
| Zoom in, `Cmd.zoomIn` | `+`, `=`, also with Ctrl | ⌘+ | built on Linux; with Ctrl a step shows after about 93 ms, in Tk after 18 (30.21, [viewer-baseline.md](viewer-baseline.md#where-the-time-goes-1)) | 30.11 | `gui.view.zoom-rotate` |
| Zoom out, `Cmd.zoomOut` | `-`, also with Ctrl | ⌘− | built on Linux | 30.11 | `gui.view.zoom-rotate` |
| Actual size, `Cmd.actualSize` | `0`, Ctrl+0 | ⌘0 | built on Linux | 30.11 | `gui.view.zoom-rotate` |
| Fit page, `Cmd.fitPage` | `f` | ⌘9 | built on Linux | 30.11 | `gui.view.zoom-rotate` |
| Fit width, `Cmd.fitWidth` | `w` | `w` | built on Linux | 30.11 | `gui.view.zoom-rotate` |
| Automatic Zoom and the preset list (50–400 %) | yes | yes | built on Linux | 30.11, 30.13 | `gui.toolbar.fields` |
| Zoom keeps the point in the window's centre | yes | yes | built on Linux | 30.11 | `gui.view.anchor` |
| Zoom about the pointer with the wheel | Ctrl+wheel | ⌘+wheel | built, differently: about the middle of the cell of 32 points under the pointer, at most 16 points away from it in each direction, in a window of any size. Only the block of 8 × 8 cells under the pointer has its cells (30.57). When the pointer comes to another block, the first turn waits for the cells, one frame; if Ctrl is let go before that frame, the zoom is about the middle of the block, at most 128 points away | 30.11, 30.57, N1 | `gui.view.wheel` |
| Pinch zoom, live | no | yes | built for macOS (30.16b), about the pointer | 30.33, G5a | `gui.zoom.pinch` |
| Rotate right, `Cmd.rotateCw` | `r` | ⌘R | built on Linux | 30.11 | `gui.view.zoom-rotate` |
| Rotate left, `Cmd.rotateCcw` | `R` | ⌘L | built on Linux | 30.11 | `gui.view.zoom-rotate` |
| Page Scrolling, `Cmd.scrollPage` | View, `»` and drop-down | View, drop-down | built on Linux | 30.11, 30.13 | `gui.view.modes` |
| Vertical Scrolling, `Cmd.scrollVertical` | same; the default | same; the default | built on Linux | 30.11, 30.13 | `gui.view.modes` |
| No Spreads, `Cmd.spreadNone` | same | same | built on Linux | 30.11, 30.13 | `gui.view.modes` |
| Odd Spreads, `Cmd.spreadOdd` | same | same | built on Linux | 30.11, 30.13 | `gui.view.modes` |
| Even Spreads, `Cmd.spreadEven` | same | same | built on Linux | 30.11, 30.13 | `gui.view.modes` |
| Wheel turns the page after a push past the edge and flows on | yes | yes | built on Linux | 30.11 | `gui.view.wheel` |
| Trackpad scrolls by fine distances | yes | yes | built for macOS and Windows (macOS: seen with the trackpad's pixels in CI, §1.17; not tried by hand); Linux differently: steps of 48 units, animated | 30.11, G5b | `gui.view.wheel` |
| Diagonal scrolling | yes | yes | built for macOS and Windows, both axes in one step (`Canvas.wheel`), not tried by hand; Linux differently: alternating steps | 30.11, G5b | `gui.view.wheel` |
| Shift+wheel scrolls sideways | yes | yes (system) | built; the wheel reaches a view without its modifiers, so the canvas follows Shift by its key events | 30.11, N1 | `gui.view.wheel` |
| Momentum, rubber band, overlay scroll bars | no | yes | will lack rubber band and overlay bars; momentum not checked | P0 (d) | — |
| Scroll bars on both axes | yes | yes | built on Linux, composed here | 30.11, G6c | `gui.view.anchor` |
| Deep zoom to 800 % in sharp tiles | yes | yes | built on Linux | 30.11 | `gui.view.deep` |
| New picture fades in over the scaled old one | no | yes | will lack | **gap 8** | — |
| Jumps slide to their target; off with Reduce motion | no | yes | will lack; the page jumps, as in Tk | **gap 8** | — |
| Sharp at the screen's scale; follows a move to another screen | scale read at start | yes | built on Linux: lean-gtk says the scale with the first view and after every change, and what was in view stays. Right after a change the old pictures are shown stretched, thumbnails as blank sheets, until the new ones come. macOS: built, by the same message, not tried with two screens; Windows: built; the smoke run in CI plays a move to a display with twice the scale and back (§1.18) | 30.11, 30.17a, 30.29 | `gui.view.scale` |
| "Rendering…" on a page not ready yet; the window goes on | yes | yes | built on Linux; the answer of the worker ends the wait of the window | 30.11, 30.14, 30.28, G3 | `gui.work.async` |
| A page or tile drawn partly says so, with a dashed frame | yes | yes | built, differently: the status line says it, "page drawn partly" as long as the page is shown; no frame | **gap 5** | `gui.view.stopped` |
| A page that hits a limit shows a plain sentence | yes | error text in the page | built, differently: the sentence is in the status line, nothing in the page | **gap 5** | `gui.open.limit` |

### 1.3 Selection and copy

| Feature | Linux/Windows (Tk) | macOS (Swift) | New viewer | Row or need | New test case |
|---|---|---|---|---|---|
| Select text by dragging, within a page | yes | yes | yes, also over several pages; at the edge the pages scroll | 30.12 | `gui.select.copy` |
| Double click selects a word | yes | yes | yes; we count the clicks (§1.15) | 30.12 | `gui.select.copy` |
| Triple click selects a line | no | yes | yes | 30.12 | `gui.select.copy` |
| Shift+click extends the selection | no | yes | will lack | **gap 9** | — |
| Copy, `Cmd.copy` | Ctrl+C, Edit, context menu | ⌘C, Edit, context menu | yes | 30.12 | `gui.select.copy` |
| Select All on Page, `Cmd.selectAll` | Ctrl+A | ⌘A | yes | 30.12 | `gui.select.copy` |
| Selection as one band per line, in blue | `#3874f2` at 35 % | the system's accent colour | yes, as Tk; the accent colour will lack on macOS | 30.12, **gap 10** | `gui.look.fills` |
| Copy says how many characters are not visible | yes | yes | yes | 30.12 | `gui.warn.honest` |
| Cut, copy and paste in a field, a note that is typed, an added text | Ctrl+X, Ctrl+C, Ctrl+V | ⌘X, ⌘C, ⌘V | yes, by lean-gtk's fields since the pin `e85bc076`: at the caret, over what is selected, one Undo for a paste. Edit > Copy is about the pages, also while a field has the keyboard: a menu cannot act on a field in lean-gtk. No menu with the mouse in a field. A note or an added text grows to 20000 characters at most, and the status line says so | 30.40 | `gui.text.clipboard` |

### 1.4 Find

| Feature | Linux/Windows (Tk) | macOS (Swift) | New viewer | Row or need | New test case |
|---|---|---|---|---|---|
| Find, `Cmd.find` | Ctrl+F; a bar under the toolbar | ⌘F; a field in the toolbar | yes, as a bar; the search goes along with the typing | 30.12, 30.13 | `gui.find.wrap` |
| Find next, `Action.findNext` | F3; Return in the bar | ⌘G, F3; Return | yes: F3 everywhere, Return in the bar; ⌘G not yet | 30.12, N5 | `gui.find.wrap` |
| Find previous, `Action.findPrev` | Shift+F3; Shift+Return in the bar | ⇧⌘G, Shift+F3 | yes; same | 30.12, N5 | `gui.find.wrap` |
| All hits marked, the current one in orange; counts per page and document | yes | yes | yes | 30.12 | `gui.find.wrap` |
| One search stops at 400 pages or 60 s and can go on | yes | yes | yes | 30.12, 30.14 | `gui.find.wrap` |

### 1.5 Links and jumps

| Feature | Linux/Windows (Tk) | macOS (Swift) | New viewer | Row or need | New test case |
|---|---|---|---|---|---|
| Click on an internal link jumps | yes | yes | yes | 30.12 | `gui.nav.jump` |
| External link: exact address shown; Open in Browser, Copy Address, Cancel (default) | Tk dialog | system sheet | yes, differently: a panel in our window. Linux: Open in Browser runs `xdg-open` as the Tk viewer does, once for each yes. The keyboard is on Cancel; Tab and Shift+Tab go round the buttons, Return and Space press the one with the ring. In Tk Return is Cancel wherever the keyboard is | 30.12, 30.14b, 30.42, G1b | `gui.link.confirm` |
| An address that macOS would rewrite is not opened | not applicable | yes | differently: opened through `/usr/bin/open`; whether that rewrites it was not checked | 30.16 | `gui.link.confirm` |
| Target of a link in the status line under the pointer | yes | no; the cursor only | not yet: moves without a button do not arrive. A small view over each link would hear them, but would take the presses from the canvas | N2 | `gui.nav.jump` |
| Go to page, `Cmd.gotoPage` | Ctrl+G; a bar | ⌥⌘G; the page field | built on Linux | 30.13, N5 | `gui.nav.jump` |
| Back, `Cmd.back` | Alt+Left | ⌘[ | built on Linux | 30.13 | `gui.nav.jump` |
| Forward, `Cmd.forward` | Alt+Right | ⌘] | built on Linux | 30.13 | `gui.nav.jump` |

### 1.6 Marks and notes

| Feature | Linux/Windows (Tk) | macOS (Swift) | New viewer | Row or need | New test case |
|---|---|---|---|---|---|
| Highlight the selection, `Cmd.highlight` | `h`, toolbar, bubble | ⌃⌘H, toolbar, bubble | built on Linux | 30.12 | `gui.marks.highlight-note` |
| Five colours; recolour a highlight | cascade menus, pop-over, bubble | same | built on Linux; the menu differently: five flat entries until G6d | 30.12, G6d | `gui.marks.highlight-note` |
| Highlight tool, `Cmd.hlTool`, with its pop-over | yes | yes | built on Linux; the check mark as text | 30.12, G6d | `gui.marks.bubble` |
| Show all highlights, `Cmd.showAll` | yes | yes | built on Linux; the check mark as text | 30.12, G6d | `gui.marks.bubble` |
| Bubble after a selection | Highlight, Add comment | five colours, Comment | built on Linux; as Tk, over `Bubble` unchanged | 30.12 | `gui.marks.bubble` |
| Bubble on a selected highlight: colour, comment, delete | yes | yes | built on Linux | 30.12 | `gui.marks.bubble` |
| Add note, `Cmd.addNote`: at a point, on a selection, on a highlight | yes | yes | built on Linux | 30.12 | `gui.marks.highlight-note` |
| Note editor opens read-only; a new note opens for typing | yes | yes | built on Linux, differently: no text can be selected in a note that is only shown; the font is the window's, not Helvetica | 30.12 | `gui.note.move` |
| Return saves the note, Ctrl+Return makes a new line | yes | ⌘Return | built on Linux: the program takes the new line of lean-gtk's editor back out. Ctrl+Return makes one where the caret is known: after typing. After an arrow key or a click in the text it says to press Shift+Return, which always works | 30.12, N5 | `gui.note.move` |
| Cancel and Escape discard a draft; a click elsewhere keeps it (Phase 24) | yes | yes | built on Linux | 30.12 | `gui.note.close` |
| Move a note by its icon, with a leader line | yes | yes | built on Linux | 30.12 | `gui.note.move` |
| Icon at the end of the text, no overlaps (Phases 26, 28) | yes | yes | built on Linux | 30.12 | `gui.marks.icon-place` |
| Delete the selected mark, `Cmd.deleteMark` | Delete, BackSpace | ⌫, fn+⌫ | built on Linux | 30.12 | `gui.marks.undo` |
| Undo, `Cmd.undo` | Ctrl+Z | ⌘Z | built on Linux | 30.12 | `gui.marks.undo` |
| Redo, `Cmd.redo` | Ctrl+Shift+Z | ⇧⌘Z | built on Linux | 30.12 | `gui.marks.undo` |
| Add text: place, edit by double click, move, colour, size | yes | yes | built on Linux; while it is typed the text has the window's font, not Helvetica; the page shows Helvetica once the text is saved | 30.12 | `gui.marks.text-draw` |
| Draw: colour, thickness, opacity for the next strokes (Phase 28) | yes | yes | built on Linux | 30.12 | `gui.marks.text-draw` |
| Cut and paste a mark | no | ⌘X, ⌘V | will lack | **gap 4** | — |
| A page that is full refuses a new mark with a reason | yes | yes | built on Linux as in Tk (`Doc.capCheck`) | 30.12, D30 (12) | `gui.marks.full` |

### 1.7 Sidebar

| Feature | Linux/Windows (Tk) | macOS (Swift) | New viewer | Row or need | New test case |
|---|---|---|---|---|---|
| Show or hide the sidebar, `Cmd.outline` | F9, toolbar | ⌃⌘S, F9, toolbar | built on Linux | 30.13 | `gui.toolbar.fields` |
| It opens by itself with a document that has an outline | yes, before the first page; if the outline takes long, later, and the page moves | not compared | built on Linux, as Tk: the first page waits for the outline, at most 60 ms (the worker takes 1 to 6) | 30.56 | `gui.side.before` |
| Drag its edge to resize it | yes | yes | built on Linux, composed here | 30.13, G6c | `gui.side.divider` |
| Pages laid out and fitted in the area beside it (Phase 28) | yes | yes; it floats over the page | built on Linux, as Tk | 30.11 | `gui.view.side-area` |
| Thumbnails, rendered when needed; click or Up, Down, Return | yes | yes | built on Linux; the rows of a lazy list have one height | 30.13 | `gui.side.thumbs` |
| Outline as a tree with open and close | yes | yes | built on Linux; titles on one line, where Tk wraps them; boxes for a script without a font (§1.13) | 30.13, G7a | `gui.nav.jump` |
| Attachments: list, tooltip, size on demand | yes; size probe stops at 16 MB | yes; no 16 MB stop | built, as Tk | 30.13, 30.14 | `gui.side.attach` |
| Save attachment as, with a cleaned name proposed | yes | yes | built on Linux; the name is proposed only by the in-window chooser. An attachment is never opened or started, and as in Tk nothing is said about programs | 30.14b, N4 | `gui.side.attach` |
| Click on an attachment's icon on the page selects its row | yes | yes | lacks; no row names it | **gap 14** | — |
| Layers with check boxes, radio groups and locks | yes | yes | built on Linux | 30.13 | `gui.side.layers` |

### 1.8 Menus, toolbar, shortcuts

| Feature | Linux/Windows (Tk) | macOS (Swift) | New viewer | Row or need | New test case |
|---|---|---|---|---|---|
| Menu bar from the command table, entries enabled by rule | in the window | system menu bar | built on Linux; built for macOS (30.16b): in the system's menu bar, and no longer in the window | 30.13, 30.16 | `gui.menu.commands` |
| Shortcut shown beside each entry | yes | yes (⌘O) | built for Linux and Windows; built for macOS (30.16b), differently: `⇧⌘S` is part of the title, not a key equivalent of the row | 30.13, 30.16, G4h | `gui.keys.table` |
| An open menu stays open while pages arrive | yes | yes | built. macOS: the menu stays, but a choice made while pictures arrive can be lost ([lean-gtk #54](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/54)) | 30.16, 30.46, G4h | `gui.menu.commands` |
| Menus by keyboard: Alt+letter, also from a field; F10; arrows, Enter, Escape; the underlined letters in an open menu | yes | system | built on Linux, by our own keys and drawing (30.13, 30.18); the context menu and the `»` menu have no letters, as in Tk; Alt alone does nothing | 30.18 | `gui.keys.table`, `GuiText` |
| Tab | goes round all widgets | system | built on Linux: round the fields and controls of the bars above the pages, with a blue ring; Enter or Space presses, Escape goes back. Not into the side bar | 30.18, N5 | `gui.keys.tab` |
| Check marks, radio groups, submenus | yes | yes | built on Linux, differently: a drawn mark, flat menus; built for macOS (30.16b): `✓` in the title, flat menus without lines between the groups | 30.13, G6d | `gui.menu.marks` |
| Context menu on the page | yes | yes | built on Linux | 30.13 | `gui.menu.context` |
| Toolbar: groups, pressed tool, disabled buttons, tooltips | yes, after PDF.js | system toolbar, SF Symbols | built on Linux, drawn by lean-gtk | 30.13 | `gui.toolbar.fields` |
| `»` menu with further commands | always there | the system's, when space is short | built on Linux | 30.13 | `gui.toolbar.fields` |
| Page field with labels, `of N`; reverts on a wrong entry | yes | yes | built on Linux; Return and leaving the field need our own route | 30.13, N5 | `gui.toolbar.fields` |
| View-mode drop-down that follows the menus | yes | yes | built on Linux | 30.13 | `gui.view.mode-menu` |
| Select text, Highlight, Add comment, Add text, Draw: one active tool | yes | yes | built on Linux | 30.12, 30.13 | `gui.tool.cursors` |
| Pointer shape: I-beam, hand, crosshair | yes | yes, and a highlighter | built on Linux, as Tk, also under a pointer at rest. Text and links are known 150 ms after the pages rest; until then the arrow. Built for macOS (30.16b) and Windows (30.17c) by the same rule | 30.16b, 30.17c, 30.36 | `gui.tool.cursors` |
| Escape and a click elsewhere close what is open | yes | yes | built on Linux | 30.13 | `gui.input.dismiss` |
| About, `Cmd.about` | Help menu | application menu | built on Linux; built for macOS (30.16b): in the application menu, and shows ours | 30.13, 30.35, G4g | `gui.menu.about` |
| Hide, Hide Others, Show All | not applicable | yes | the shim of lean-gtk brings them | 30.35, G4g | `gui.os.appmenu` |
| Services menu; Window menu (Minimize, Zoom, Bring All to Front) | not applicable | yes | will lack | **gap 7** | — |
| Files touched list | Help menu; proved equal to the monitor's log | Window menu; kept by the Swift code, not proved | built on Linux, from the monitor's log on all three | 30.13 | `gui.files.panel` |

### 1.9 Window and full screen

| Feature | Linux/Windows (Tk) | macOS (Swift) | New viewer | Row or need | New test case |
|---|---|---|---|---|---|
| Title: `*` when unsaved, name, flags, page and label | yes | name; page and zoom as subtitle; edited dot; flags beside it | built on Linux, as Tk; macOS met since 2026-12-26 | 30.13, 30.16, G4b | `gui.window.title` |
| Icon in the title bar that can be dragged as the file | no | yes | will lack | **gap 7** | — |
| Full screen by a command | no | View → Enter Full Screen, green button | Linux and Windows: no, as Tk; built for macOS (30.16b), also ⌃⌘F | 30.13, 30.30, G4c | `gui.window.fullscreen` |
| Full screen asked for by the document; Escape leaves | yes | yes | built on Linux; built for macOS (30.16b); Windows: by the same code, not tried in a real window | 30.13, 30.30, G4c | `gui.window.fullscreen` |
| Identity line in full screen: name and path of the file | yes | yes | built on Linux, differently: our own line under lean-gtk's strip, which names only the program | 30.13, N7 | `gui.warn.honest` |
| Icon and class of the window; icon of the program | yes | app bundle | the class is `LeanPDF` on Linux, and the menu entry of the bundle names it (30.22); icon of the program built on all three; X11 met since 2026-12-26 | 30.16, 30.17, 30.22, N8 | `gui.window.title` |
| Status line with page, zoom, notes, errors | bottom strip | subtitle, and a pill that fades | built on Linux, as the strip | 30.13 | `gui.window.title` |

### 1.10 Warnings and notices

| Feature | Linux/Windows (Tk) | macOS (Swift) | New viewer | Row or need | New test case |
|---|---|---|---|---|---|
| "Some text on this page may not be drawn" (Phase 25) | yes, a line of its own | no | built on Linux | 30.13 | `gui.warn.fonts` |
| Repaired, encrypted: what it means | title and status line | title bar flags | built on Linux | 30.13 | `gui.warn.flags` |
| Deleted saved marks can be recovered from the file | after a save | after a save | built on Linux (it is an update, the old bytes stay) | 30.14b | `gui.warn.honest` |
| Windows on ARM: weaker protection under x64 emulation | warning at start, status line | not applicable | built (§1.18): the text of Tk in a window of the viewer, with the button Continue, once at each start; the note in the status line stays | 30.17c | `gui.warn.emulation` |

### 1.11 Password, save, XFDF

| Feature | Linux/Windows (Tk) | macOS (Swift) | New viewer | Row or need | New test case |
|---|---|---|---|---|---|
| Ask for a password | no; only the empty one is tried | no; same | no, as today: 30.14a found no prompt in the Tk viewer and added none | not planned | — |
| Save into the opened file, `Cmd.save`: appended, checked by a second worker, written at once | Ctrl+S | ⌘S | built on Linux. Differently: Return is Cancel in the question, not Overwrite; the file is compared once more right before the write | 30.14b | `gui.save.reopen` |
| Save As, `Cmd.saveAs` | Ctrl+Shift+S | ⇧⌘S | built on Linux. Differently: Linux in-window, and a name that was free is not overwritten if another program takes it meanwhile, and a name with `/` is refused there; macOS and Windows the system's dialog. There an existing file is asked about twice, by the system and by us (§1.17) | 30.14b, 30.37, G4i | `gui.save.targets` |
| `NAME-annotated.pdf` and the folder proposed | yes | yes | built on Linux; macOS and Windows lack it: an empty name | 30.14b, N4 | `gui.save.targets` |
| Missing `.pdf` added; folder, read-only file refused | yes | yes | built on Linux | 30.14b | `gui.save.targets` |
| Questions: first overwrite, changed on disk, unsaved marks | Tk dialogs | system sheets | built on Linux. Differently: drawn in our window on all three; Cancel has the keyboard in every question, in Tk it is the first button; names stand in quotes and are cut to 60 characters; the text of "Unsaved marks" is the confirmation, so Save there does not ask again | 30.14a, 30.14b | `gui.save.question` |
| Text being typed is kept on save, close, quit and open | yes | yes | built on Linux. Differently: a note that is only shown closes on Save and Export | 30.14a, 30.14b | `gui.save.question` |
| Scroll and turn pages while a save runs; edits wait with a message | yes | yes | built on Linux | 30.14b | `gui.save.stall` |
| Change, recolour, delete marks saved earlier | yes | yes | built on Linux: the worker draws the page with the changes | 30.12, 30.14b | `gui.save.edit` |
| Save into an encrypted file | yes | yes | built on Linux | 30.14b | `gui.save.encrypted` |
| The date of a mark: `/M` that of the save, `/CreationDate` that of the first one; UTC, to the second | yes, from Tcl | yes, from Lean | built: the same bytes as in Tk, from the operation `currentDate`, one question a save. If the system does not give the date both are empty, where the Tk viewer would write 1970 or not save | 30.47 | `gui.save.date` |
| Import annotations, `Cmd.importXfdf` | yes | yes | built on Linux | 30.14b | `gui.xfdf.roundtrip` |
| Export annotations, `Cmd.exportXfdf` | yes | yes | built on Linux; name proposed on Linux only; the file has no date (the Tk viewer and the macOS app write one): `currentDate` is allowed for saved marks only | 30.14b, 30.47, N4 | `gui.xfdf.roundtrip` |

**How far the file cases go (30.14b).** The cases with `/disk` in their name (`Gui/Test/Cases/RealFiles.lean`) run the
program with its worker and monitor on real files, and compare what the disk holds afterwards: Save, Save As, rights,
read-only files and folders, a file changed or made meanwhile, workers that are killed. The others play against files
that the test makes up (`Gui/Test/Disk.lean`): the words and the keys. On a display `gui.save.reopen`,
`gui.chooser.grant`, `gui.window.close`, `gui.open.drop` and `gui.link.confirm` do it with the real window; `inspect`
reads the saved files. By hand: a full disk, a symbolic link, encrypted files on a display, the saved file in the Tk viewer.

### 1.12 Document open settings

| Feature | Linux/Windows (Tk) | macOS (Swift) | New viewer | Row or need | New test case |
|---|---|---|---|---|---|
| `/PageLayout`: page or continuous, one or two pages | yes | yes | built, as Tk | 30.38 | `gui.open.settings/layouts` |
| `/PageMode`: which sidebar panel is open | yes | yes | built, as Tk; when full screen ends before the outline is there, `/NonFullScreenPageMode` holds | 30.38 | `gui.open.settings/panels` |
| `/OpenAction`: page, place, zoom; other actions never run | yes | yes | built, as Tk; the place stays at the top while bars, panels and the window's size change, until the user moves. Other actions never run | 30.38 | `gui.open.settings/action`, `/never` |
| `/DisplayDocTitle`: the document's title in the title bar | yes | yes | built, as Tk | 30.38 | `gui.open.settings`, `/damaged` |
| `/HideToolbar`, `/HideMenubar`, `/HideWindowUI`; Escape shows all | yes | note only | built, as Tk; the identity line is shown meanwhile, and the status line has the file's name in place of its path, so that the way back can be read | 30.38 | `gui.open.settings/hidden`, `/next` |
| `/Direction /R2L`: spreads mirrored | yes | yes | built, as Tk | 30.11, 30.38 | `gui.open.settings/layouts` |
| `/FitWindow`, `/CenterWindow` | yes | not honoured | will lack: a program cannot resize or move its window. The status line says that they are ignored | N6, 30.38 | `gui.open.settings/window` |
| Notes about settings that were not honoured | yes | yes | built, with Tk's words; they come after the notes on how to get the bars back, and stay after a save | 30.38 | `gui.open.settings/damaged` |
| A save opens the file again: the settings are not applied again | yes | yes | built, as Tk | 30.38 | `gui.open.settings/saved` |

### 1.13 Text and input, accessibility, look, command line

The test set (30.18) is `SRC/TEST/text/scripts.tsv`: titles, page labels, attachment names and texts to type in Latin
with diacritics, Greek, Cyrillic, Chinese, Japanese, Korean, Arabic, Hebrew, Devanagari and two mixtures of directions;
`SRC/TEST/text/make.py` makes the PDF. **Linux was seen on screen** (Debian under Xvfb, both viewers side by side, 27
December 2026). **What is said of macOS and Windows was read in the source, not seen.**

| Feature | Linux/Windows (Tk) | macOS (Swift) | New viewer | Row or need | New test case |
|---|---|---|---|---|---|
| Titles, labels, file names in Latin with diacritics, Greek, Cyrillic | drawn | system (read) | drawn on Linux, from the toolkit's own Inter; cut only where the row ends | 30.18 | `gui.text.scripts`, `gui.text.widths` |
| Hebrew, Arabic, Devanagari, Chinese, Japanese, Korean | drawn if a font of the system has them. On the test machine Korean and Devanagari were boxes | system (read) | drawn if a font of the system has them, one TrueType file for each group of scripts (`Shell/Fonts/Scripts.lean`), read at the start with the other fonts and named in the files-touched list. Seen on the test machine: Chinese, Japanese, Hebrew, Arabic; Korean and Devanagari are boxes there too, for want of a font (with one they were drawn). The places of the fonts on Fedora, Arch, Windows and macOS are not checked | 30.18, G7a | `gui.text.scripts` |
| Direction: right to left, and mixtures | Tk on Linux draws the letters from left to right, so Hebrew and Arabic are the wrong way round | system (read) | drawn in reading order in titles, names, status line and tooltips: **better than Tk**. Not in the three fields: there the letters stand from left to right, as in Tk | 30.18, G7b | `gui.text.scripts` |
| Arabic joined, Devanagari in order | not on Linux: Arabic letters stand apart | system (read) | lacks: each letter has its plain form; vowel signs of Devanagari stand after the letter, not before it | 30.18, G7b | — |
| A text that no font has | boxes | system (read) | boxes, one for each character, never an empty line. The tooltip has the same boxes. The file name, the page label and a title that the document asks for can also be read in the window's title, which the window manager draws with fonts of its own; **an outline title cannot be read in another way** | 30.18 | `gui.text.scripts` |
| Typing in the fields: other layouts, dead keys, Compose | yes | system (read) | yes on Linux for de, fr, ru, gr, il, ara, in, and for a second group (`us,ru`); dead keys and Compose. AltGr gives `@` and `€` with `de` and `de,ru` (30.39). With a Russian layout alone Ctrl+F does nothing, as in Tk | 30.18, 30.39, G7c | `gui.text.typing`, `gui.text.altgr`; other layouts by hand |
| Paste into the page field, the go-to bar, the find bar | yes, at the caret | system (read) | yes, at the caret, on one line; the first 1000 characters, and the status line says so if there were more (in the find bar until the search says what it found) | 30.18, 30.40 | `gui.text.clipboard`, `GuiText` |
| Input methods in fields and notes | Tk has XIM; not tried, there is none on the test machine | yes (read) | Linux: none. lean-gtk has only IBus, over a second connection that the design (§4.1) does not open. Windows: built for fields, with the stand-in only (§1.18). Built for macOS (30.16b): lean-gtk's fields tell the system their caret; tried only without an input method | 30.32, G4f, G7c, N3, **gap 3** | `gui.text.ime` |
| Screen readers | no labels of ours | labels on some controls (read) | every control has a name and a role, every field a name; icons have none, a button's text is there twice, once as the button and once as a text. Built for macOS (30.16b): lean-gtk's tree is handed to the system (§1.17). Windows: lean-gtk's tree is handed to the system (§1.18). Linux: nothing is handed out, for want of a second connection. Never tried with a screen reader | N3, **gap 2** | `gui.a11y.tree` |
| Dark mode | no | yes; pages stay white | built: a second set of colours for everything around the pages (`Chrome/Colours.lean`), lean-gtk's fields in the same mode, pages unchanged. It follows the system, also while the window is open, and there is no choice in a menu. Linux: only from the theme name of the desktop's XSETTINGS manager (a name that ends with `-dark`, or `HighContrastInverse`); without one, or with another name, light. macOS and Windows: §1.17, §1.18, tried with the stand-ins only. Scrolling costs about 2 ms more per frame than in light (95 % of the frames within 10.3 ms at scale 1 and 24.6 ms at scale 2, instead of 7.2 and 21.9), because lean-gtk fills the window with one colour, fixed at the start, and we paint over it | 30.44 | `gui.look.dark` |
| System look | after PDF.js | Liquid Glass, SF Symbols, native fields | built on Linux, differently: lean-gtk's own look on all three | 30.13, P0 (d) | — |
| File as argument | `viewer FILE` | yes | built on Linux; a name may start with a dash; a file that cannot be read leaves an empty window that says why | 30.14a | `gui.start.cli` |
| `--help`, usage error 2, no display 3 | yes | no | built on Linux; differently: without its worker the viewer ends with 1 | 30.14a | `gui.start.cli` |
| `LEANPDF_VIEWER_GEOMETRY`, `LEANPDF_VIEWER_VIEW` | yes | no | built on Linux; differently: `LEANPDF_VIEWER_WORKER` is not read, the worker stands beside the program | 30.14a | `gui.start.cli` |
| `LEANPDF_FONT_DIR`, `LEANPDF_SUBST_FONTS` for page fonts | yes | yes, through the worker | built: both go to the worker as in Tk | 30.14 | `gui.warn.fonts` |

**Fonts for the other scripts.** What stands in the way is not a statement: `fs_ops_user_justified` and
`fs_ops_covered` allow any font file that `Op.startupFonts` reads before the window opens. But which files it reads is
fixed in the interpreter (`Shell/Run.lean`, `Shell/Fonts/Search.lean`), which the worker and the Tk viewer share. 30.18
built the window's side: the faces of that read stand behind the toolkit's own (`Gui/Chrome/Fonts.lean`). The other
side was tried in a copy: a request `FontReq.scripts` and a fixed list of files, one for each group of scripts. With
it Hebrew, Arabic, Chinese, Japanese, Korean and Devanagari were all drawn, the statements and proofs compiled
unchanged, and the window appeared 5 to 8 ms later (two series of 20 starts, medians 41.7 instead of 34.6 ms and 22.7 instead of 17.7). lean-gtk refuses collections (`.ttc`), CFF fonts
and some plain files (`NanumGothic.ttf`, for its table of names).

### 1.14 Gaps: no row and no requirement

Found by comparing the tables above with the text of rows 30.10–30.18 and 30.27–30.37 and with G1–G10 and N1–N9. Gap 14 was found by 30.25.

| Gap | What is missing | Who has it today | Where it could go |
|---|---|---|---|
| gap 1 | Closed by 30.38: document open settings. The window's size and place stay with N6 | both | — |
| gap 2 | Screen readers on Linux: the one desktop connection is unused by design. The names are there and tested (30.18) | macOS | 30.13 and 30.16; Linux: a requirement beside N3 |
| gap 3 | Input methods on Linux. G7c's acceptance test needs IBus; the design note (§4.1) opens no second connection, which rules IBus out: confirmed by 30.18. It does not rule out XIM, the older protocol that Tk uses over the display's own connection; lean-gtk does not have it | Tk's own support | a requirement for lean-gtk |
| gap 4 | Cut and paste of marks | macOS | 30.12 |
| gap 5 | Partly closed: the status line says "page drawn partly" and why a page cannot be drawn. The dashed frame and a text in the page are missing | both | a listed difference |
| gap 6 | Closed: menus by keyboard are built by us (30.13, 30.18) | Tk | — |
| gap 7 | Recent documents, the file icon in the title bar, Services, the Window menu | macOS | 30.16 lists them as missing, or a requirement |
| gap 8 | Fade after a zoom, sliding jumps, Reduce motion | macOS | 30.11, or a listed difference |
| gap 9 | Shift+click | macOS | 30.12 |
| gap 10 | The accent colour. lean-gtk reports dark, contrast, motion and text size, not the accent | macOS | a listed difference |
| gap 11 | Closed by 30.14a: command line help, exit codes, the two `LEANPDF_VIEWER_*` variables | Tk | — |
| gap 12 | Closed by 30.40: copy, cut and paste in the find bar, the page field, notes and added texts, with lean-gtk [#49](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/49) | both | — |
| gap 13 | *Closed 2026-12-27.* **Another program that goes away ended the viewer** (X11): it asked for the copied text, or dropped a file, and closed its display before the answer | Linux | met by lean-gtk `594e7174` ([#47](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/47)); shown by `gui.open.drop` and `gui.select.copy` (30.41) |
| gap 14 | A click on a file attachment's icon on the page does nothing; the side bar lists the attachment | both | a row of its own, or a listed difference |

### 1.15 One need for lean-gtk that N1–N9 do not name

By reading at `55d37cb`: a view hears a tap (`onTap`) without its place, count, button or modifier keys, and views have no
double-tap gesture (`LeanGtk/Tree/Node.lean`, `Handlers`; `docs/safety.md`, "Missing from the API"). Word
and line selection, the context menu at a point, placing a note and Shift+click need them. The way round is
`Sub.activated` (`LeanGtk/App/Sub.lean`), which passes on every button press and release; we count the clicks and find
the view ourselves. Built so in 30.12a and 30.13. Moves come from `onAdjust .point`, which a view gets while the primary button is
held since a press on it, also outside of it. For the time between clicks we start a timer.

### 1.16 What a user would miss most, in order

As built on 2026-12-28. "Built" for macOS means what §1.17 says about it.

1. macOS: opening a PDF from Finder or the Dock (G4e) is built since 30.34, dropping one on the window since 30.16b.
2. Pinch zoom on macOS is built since 30.16b. Everywhere, zoom with the wheel exactly about the pointer (N1; now up to 16 points beside it).
3. **Typing and reading Chinese, Japanese, Korean, Arabic or Indic scripts** in notes, titles and file names (G4f, G7, gap 3).
   For the people concerned this comes first.
4. *Met by 30.38:* documents open the way they ask to (gap 1), except for the window's size and place (N6).
5. **The system's file dialog** on Linux (G4i); macOS and Windows have it. The proposed file name in Save As there (N4).
6. macOS: full screen (G4c) is built since 30.16b.
7. **macOS: VoiceOver** (gap 2). Built since 30.16b, not tried with it. For the people concerned this comes first.
8. *Met by 30.36:* the pointer's shape over text and links.
9. **Linux: smooth trackpad scrolling** (G5b).
10. **macOS: shortcuts at the right edge of the menus** (G4h), Services and the Window menu (gap 7), cut and paste of marks (gap 4). Hide and the
    other entries of the application menu are built.

### 1.17 What `LeanPdfGtk.app` has after 30.16b

"Built" is the reading of the sources and the run with the stand-in for AppKit on Linux (`fake.sh`), not a Mac. The rows marked
*CI* ran on the CI's macOS 26 with 30.16a.

| What | State | Stays for |
|---|---|---|
| A file named on the command line, its pages, scrolling with the pixels of the trackpad, two pixels a point | CI (at scale 1) | — |
| ⌘ in place of Ctrl, the button order of the system; copy and paste | CI | — |
| Title of the window | CI, as on Linux, at most 1000 characters; no subtitle, no edited dot | gap 7 |
| Size at the start | built: 1200 x 960, or less if the screen has no room for it; `LEANPDF_VIEWER_GEOMETRY` counts as it is | — |
| Application menu: About, Hide, Hide Others, Show All, Quit | built; About shows ours, Quit asks about unsaved marks as the red button does | — |
| Menu bar of the system for our commands | built, and the bar in the window is gone. lean-gtk's rows have only a title: so `✓` and the key are in the title, and lines between groups are missing. `/HideMenubar` of a document has no effect | G4h, G6d |
| Open, Import, Save As, Export | built with the system's panels, only for files of the type. The panel is asked for with the last action of the user, at most 4 s old; without one, or if there is no panel, the chooser in the window opens. The panel gets no name and no folder to begin with | N4 |
| Saving over a file that is there | asked twice: by the panel and by us. Our question is the one that `writes_only_allowed` speaks of | — |
| Saving an attachment | with the chooser in the window, because the panel cannot be given its name | N4 |
| Started without a file | an empty window that says how to open one: a panel needs an action of the user | — |
| Files dropped on the window | built, with the rules and texts of Linux. The names and the grants come from the shim's record of the drop | — |
| Files opened from the Finder, the Dock or by `open -a` | built, at the start and while the viewer runs; the grant comes from the event of the system and is for reading only. As `LeanPdf.app`: of several files the first PDF opens, or else the first that is no folder; unsaved marks are asked about first; `LSHandlerRank` Alternate. Differently: a file that comes while a question, a panel or a chooser is open or a file is being read is refused in the status line, as a drop is, where `LeanPdf.app` opens it after its sheet; a window in the Dock is not brought back by us. lean-gtk takes no address that is not a `file:` URL, and no name with a line break, a control or a bidirectional character; it then refuses all files of that action, and the user is told nothing | 30.34 |
| Full screen | built: View, ⌃⌘F, the green button, Escape, `/PageMode /FullScreen` | — |
| Shapes of the pointer | built, as on Linux | — |
| Pinch to zoom | built: about the pointer, 25 % to 800 %, in steps of 1 % | — |
| Input methods, dead keys, the accent menu | built by lean-gtk for its fields; we hand on the place of the caret. Not tried with an input method | 30.32 |
| VoiceOver | built: names, roles and actions. A zero character in a name becomes a space, because lean-gtk ends the run for one. Not tried with VoiceOver | gap 2 |
| Dark mode | built: lean-gtk tells the appearance once after the first frame and with each change; until then the window is light. The accent colour is not told (gap 10). Increased contrast changes only lean-gtk's own fields | C18 in [mac-checks.md](mac-checks.md) |

### 1.18 What `viewer-gtk-win.exe` has after 30.49

"Built" is the reading of the sources, a program linked for Windows on Linux, and the run on Linux with the stand-in for
Win32; not Windows. The CI job `windows-gtk` runs it there; what it checks is in
[windows-verification.md](windows-verification.md).

| What | State | Stays for |
|---|---|---|
| A file named on the command line, its pages, scrolling, zoom with Ctrl and the wheel, the scale of the screen | built | — |
| Copy and paste | built | — |
| Title of the window, at most 1000 characters; icon | built; the title as in Tk | — |
| Input methods in fields | built: lean-gtk hands them over | — |
| Screen readers (UI Automation) | built: lean-gtk's tree is handed over; when that fails, the viewer goes on without it | — |
| Warning when an x64 program runs on an ARM machine | built; only such a machine shows that Windows answers the question as expected | — |
| Ctrl with `+`, `-` and `0`, also on the number pad | built (30.49). While Ctrl is held lean-gtk tells these keys only by their virtual-key code; `Gui/Command.lean`, `meant`, knows five of them. Unlike on Linux, Ctrl and Shift with `-` zoom out too. **Lacks: Ctrl and `-` on a French keyboard**, where `-` is on the key 6 and arrives as 6 (its number pad works), and a `+` that is not on the key which Windows calls plus, as on a Swiss keyboard | N16 |
| Open, save, import and export with the dialog of the system | built: one filter, no "All files", no name and no folder proposed, no file on a share without a drive letter. After a failure of the dialog the chooser in the window opens | G4i, N4, G1c |
| Saving an attachment | with the chooser in the window, as on macOS, because the dialog cannot be given its name | N4 |
| The chooser in the window | built with drives and shares. It shows `/` between folders. Up ends at the drive or the share: another drive is reached only by the dialog or by a file that is open there | — |
| Names that Windows cannot have (`NUL`, `a.pdf:b`, a dot or a space at the end) | refused in the field of the chooser; repaired in the name proposed for an attachment | — |
| Saving a file | built: the access list and the marks "hidden" and "system" stay. If another program has the file open, nothing is changed and the status line says so. **Not kept**: other streams of the file (the mark of a download), encryption by Windows, and the owner. Other names of the same file (hard links) keep the old contents | — |
| A file that is there, whose full name Windows does not say | Save As, export and attachment do not replace it, because it could be the opened document; the user is asked for another name | — |
| Links to the web | built: after the question, by `ShellExecuteExW` with the address alone. The rules are those of the other systems | — |
| Files dropped on the window | built, on the pages and the bars. If one of several files is on a share, lean-gtk refuses all and does not tell the program | G1c |
| Shapes of the pointer | built, by the rule of the other systems | — |
| Usage text, a missing worker, a window that does not open | built. The program has no console window, unlike `viewer.exe`. Into a pipe or a file as ever; at a start from a command line on that console, after the prompt, because a shell does not wait for a program with a window; otherwise in a message box. A note about a stopped worker gets no box: it goes to a console or nowhere, and the status line says it | — |
| Size of the window at the start | built (30.49): 1200 by 960 in units of 1/96 inch, as in Tk, or on a side with less room what the main screen has beside the task bar, with the frame of the window; never below 200. `LEANPDF_VIEWER_GEOMETRY` is taken as it is. If Windows does not say the room: 1200 by 960. The room is that of the main screen, also when Windows opens the window on another one | W1 |
| Dark mode | built. The first frame has light bars, because the program is told after it. **Contrast themes**: our bars are light or dark as the theme is, in our colours and not in those of the theme, which lean-gtk does not tell; its own fields get its set with more contrast. The title bar follows the ordinary setting (lean-gtk) | lean-gtk |
| Installed program, "Open with" | no installer and no entry of its own in "Open with": the preview is a zip with `LeanPDF-gtk.exe` and `worker.exe` (30.22). Started with a file's name, or with a file dropped on its icon, it opens that file | — |

## Part 2: test cases

Enumerated from the scripts at commit `9a800465`.

| Source | Cases | Ledger said |
|---|---|---|
| `SRC/TOOLS/viewer-smoke.sh` (Tk, Linux) | **54** | 45 |
| `SRC/TOOLS/macos-smoke.sh` (Swift; not run by CI) | **37**, and 6 declared skips | 30 |
| `SRC/TOOLS/viewer-smoke-windows.sh` | **5** | 2 |
| `SRC/TOOLS/viewer-boundary-windows.sh` | **3** | not named |
| `SRC/TOOLS/viewer-corpus.sh` | corpus pass, **14** session checks on each of 3 papers, **8** thresholds | "corpus sessions" |
| `SRC/TOOLS/macos-corpus.sh` | corpus pass and the same 3 papers | not named |
| `SRC/TOOLS/interleave.sh` | **1** scenario | not named |
| Swift self-tests, `SRC/NATIVE/macos/App/SelfTest*.swift` | **63** functions with checks, in 9 files | not counted |

**Where a new case runs**

* **H**: headless, the pure program on lean-gtk's headless backend; answers of the worker and of files are scripted.
* **W**: no display, but the real worker and real files. Row 30.15 has to say how the test driver joins our
  interpreter to the headless backend; if it cannot, these become D.
* **D**: a real display (`gui-smoke.sh` under Xvfb; the desktop of the CI runner on macOS and Windows).
* **—**: no new case, with the reason.

Several old cases may lead to one new case, and one old case to two. A new case for something marked *will lack*
is written when its row or gap is closed.

### 2.1 `viewer-smoke.sh`

| Case | Checks | New case | Runs |
|---|---|---|---|
| `1 two-page PDF` | opens, pages drawn, Page Down, title | `gui.open.basic`, `gui.view.pages` | W, and D once per platform |
| `1a zoom/rotation` | zoom steps, fits, both rotations, page size and pixels | `gui.view.zoom-rotate` | H |
| `1b scrolling/anchoring` | scroll bars, keys, point kept on zoom | `gui.view.anchor` | H |
| `1c odd file name` | brackets, spaces, quotes in the name | `gui.open.odd-name` | W |
| `25.3 persistent page font warning` | the font warning stays while its page shows | `gui.warn.fonts` | H |
| `1d text/select/search` | select, copy, find, hits, wrap | `gui.select.copy`, `gui.find.wrap` | H; the clipboard D |
| `1e nav` | links, outline, back, forward, labels, go to page | `gui.nav.jump` | H |
| `1f menubar` | entries, keys, enabled state against the table | `gui.menu.commands` | H; native macOS menu D |
| `1g toolbar` | buttons, page field, tooltips, `»` menu | `gui.toolbar.fields` | H |
| `1h marks` | highlight, note, undo, pixels | `gui.marks.highlight-note` | H |
| `1i bubble` | selection bubble, edit bubble, Highlight pop-over | `gui.marks.bubble` | H |
| `1j save/reopen` | save, byte prefix, reopen, marks as saved | `gui.save.reopen` | W |
| `1j' edit` | saved marks edited and deleted, preview, new revision | `gui.save.edit` | W |
| `1j encrypted` | save into an encrypted file | `gui.save.encrypted` | W |
| `1j'' xfdf` | export, import, malformed file | `gui.xfdf.roundtrip` | W |
| `1j''' editors` | Add text and Draw, saved and read back | `gui.marks.text-draw` | H; reopen W |
| `1k view modes` | every scroll and spread mode, layout | `gui.view.modes` | H |
| `29.13b Tcl environment variables` | Tcl's start-up variables have no effect | — no Tcl; the environment is read only by the host | |
| `1l lockdown` | `send`, `exec`, `socket` removed from Tcl | — no interpreter; replaced by the import guard of 30.8 | |
| `19.m5 open transitions` | nothing of the old document stays after an open | `gui.open.transitions` | H |
| `1m async` | late pages, stale answers dropped, no waiting | `gui.work.async` | H, W |
| `1n m9` | session over the milestone's papers: modes, zoom, back | `gui.session.m9` | W |
| `1o wheelflow` | wheel across page edges in every mode | `gui.view.wheel` | H |
| `1p keys` | shortcuts per platform; window icon | `gui.keys.table`; the icon in `gui.window.title` | H; icon D |
| `1q r4` | mode drop-down follows the menus; bubble comment; no flicker on toggling the sidebar | `gui.view.mode-menu` | H; flicker D |
| `1r savedlg` | proposed name, extension, refused targets, questions | `gui.save.targets`, `gui.save.question` | H, W |
| `1s opensettings` | what the document asks for on opening | `gui.open.settings` | H, W |
| `1t noteclose` | drafts kept or dropped on each way of closing | `gui.note.close` | H |
| `16.4 notemove` | note modes, Return, dragging an icon | `gui.note.move` | H |
| `1u thumbs` | lazy thumbnails, current page, keys | `gui.side.thumbs` | H |
| `1u thumbperf (reported only)` | time to fill the panel; no limit | `gui.perf.thumbs`, reported by 30.21 | D |
| `1v attach` | list, exact bytes, hostile names, size probe | `gui.side.attach` | H, W |
| `1w layers` | toggles, radio groups, locks, pixels | `gui.side.layers` | H, W |
| `2 bad inputs` | malformed, not a PDF, missing: message, no crash | `gui.open.bad` | W |
| `19.7 limit message` | a page over a limit says so in plain words | `gui.open.limit` | W |
| `22.4 repaired/encrypted flags` | title and status line | `gui.warn.flags` | H |
| `1x undo` | delete, undo, redo, also of saved marks | `gui.marks.undo` | H, W |
| `10.6 dismiss` | Escape and click-away for each open thing | `gui.input.dismiss` | H |
| `10.10 tint` | colours of selection and hits over ink and paper | `gui.look.fills` | H |
| `10.8 tools` | one active tool; pointer shapes | `gui.tool.cursors` | H, D |
| `12.5 honest` | hidden text, identity line, retention notice | `gui.warn.honest` | H |
| `12.2c worker` | pages from the worker; killed and hung workers replaced | `gui.work.restart`, `gui.work.hurry` | W |
| `29.9 opening` | stalled opens end at the deadline, window alive | `gui.open.stall` | W; heartbeat D |
| `29.9 no worker` | without a worker nothing opens | `gui.work.none` | W |
| `29.10 saving` | stalled saves and previews; nothing lost | `gui.save.stall` | W; heartbeat D |
| `29.12c worker starts` | a worker that dies at once is replaced at most twice | `gui.work.starts` | W |
| `29.11 full page` | a full page refuses a mark; the save works | `gui.marks.full` | H, W |
| `16.12 deepzoom` | sharp tiles up to 800 %, bounded memory | `gui.view.deep` | H; pixels D |
| `29.6 stopped` | partly drawn page or tile is marked, not asked again | `gui.view.stopped` | W |
| `17.4a shipped viewer` | no test hook in the shipped program | `gui.ship.no-hooks` | W; the start D |
| `17.8 files touched` | the list equals the monitor's log | `gui.files.panel` | H |
| `28.15/28.16 dropped files` | which file opens, refusals, unsaved marks | `gui.open.drop` | H; a real drag D |
| `28.18 external links` | exact address, default Cancel, opener failures | `gui.link.confirm` | H; a stand-in opener W |
| `17.4b zero refusals` | the monitor refused nothing in any run; a forged grant is refused | `gui.policy.zero` | every H, W and D run |

Two cases have no new case, both about Tcl. The other 52 have one.

### 2.2 `macos-smoke.sh`

| Case | What differs from the Tk case | New case | Runs |
|---|---|---|---|
| `1 two-page PDF` | — | `gui.open.basic` | W, D |
| `1a zoom/rotation` | — | `gui.view.zoom-rotate` | H |
| `1b scrolling/anchoring` | — | `gui.view.anchor` | H |
| `1c odd file name` | — | `gui.open.odd-name` | W |
| `1d text/select/search` | triple click, Shift+click | `gui.select.copy`, `gui.find.wrap` | H |
| `1e nav` | — | `gui.nav.jump` | H |
| `1f menubar` | native menu, application menu | `gui.menu.commands`, `gui.os.appmenu` | H, D |
| `1g toolbar` | system toolbar | `gui.toolbar.fields` | H |
| `1h marks/undo/tools` | — | `gui.marks.highlight-note`, `gui.marks.undo` | H |
| `1h end-of-text comments` | icon at the end of the text | `gui.marks.icon-place` | H |
| `1hx cut/paste marks` | ⌘X, ⌘V on a mark | — gap 4; `gui.marks.cut-paste` if it is built | H |
| `1t noteclose` | — | `gui.note.close` | H |
| `1j save/reopen/edit` | — | `gui.save.reopen`, `gui.save.edit` | W |
| `1j encrypted` | — | `gui.save.encrypted` | W |
| `1j'' xfdf` | — | `gui.xfdf.roundtrip` | W |
| `1j''' editors` | — | `gui.marks.text-draw` | H, W |
| `1k view modes` | — | `gui.view.modes` | H |
| `1m async` | — | `gui.work.async`, `gui.work.ring`, `gui.work.deaf` | H, W |
| `1o wheelflow` | — | `gui.view.wheel` | H |
| `1p keys` | Mac keys | `gui.keys.table` | H |
| `1q r4` | — | `gui.view.mode-menu` | H |
| `1r savedlg` | system panels | `gui.save.targets`, `gui.save.question` | H, W |
| `1s opensettings` | notes for what is not honoured | `gui.open.settings` | H, W |
| `1u thumbs` | — | `gui.side.thumbs` | H |
| `28.10 sidebar area` | pages laid out beside the sidebar | `gui.view.side-area` | H |
| `28.13 drop to open` | the window as target; Finder and Dock | `gui.open.drop`, `gui.os.open-document` | H, D |
| `28.19 external links` | rewritten addresses refused | `gui.link.confirm` | H, W |
| `1v attach` | no 16 MB stop | `gui.side.attach` | H, W |
| `1w layers` | — | `gui.side.layers` | H, W |
| `10.10 dark mode` | paper white, surroundings dark | `gui.look.dark` | H; the system's switch D |
| `M11 retina 1x/2x` | scale changes while running | `gui.view.scale`, `gui.view.scale-change` | H, D; two screens by hand |
| `29.6 stopped` | — | `gui.view.stopped` | W |
| `2 bad inputs` | — | `gui.open.bad` | W |
| `12.2c worker` | — | `gui.work.restart` | W |
| `29.12b opening` | the old document stays | `gui.open.stall` | W, D |
| `29.12b saving` | — | `gui.save.stall` | W, D |
| `29.11 full page` | — | `gui.marks.full` | H, W |

The six declared skips of the script: `1p keys (icon sizes)`, `1u thumbperf (reported only)`, `1l lockdown` (no Tcl),
`1n m9`, `1i bubble buttons` and `12.5 identity line in full screen`. The new build is to run the last three on macOS
as `gui.session.m9`, `gui.marks.bubble` and `gui.warn.honest`; the real full screen there waits for G4c.

### 2.3 Windows

`windows.yml` runs `viewer-smoke-windows.sh` twice, without and with the worker; `release.yml` once, with it.

| Script: case | Checks | New case | Runs |
|---|---|---|---|
| smoke: `1` | opens, draws, title | `gui.open.basic` | D |
| smoke: `1a` | zoom and rotation | `gui.view.zoom-rotate` | H |
| smoke: `28.16` | dropped files, with a real `WM_DROPFILES` | `gui.open.drop` | H, D |
| smoke: `28.18` | external links with a stand-in browser | `gui.link.confirm` | H, W |
| smoke: `29.9` | opening through the worker; only with `SMOKE_WORKER=1` | `gui.open.stall` | W |
| boundary: `no-worker` | the shipped program opens nothing without its worker | `gui.work.none` | W, D |
| boundary: `saving` | stalled saves | `gui.save.stall` | W |
| boundary: `prefix` | a planted Tcl folder is not run | — no Tcl. The new program links only DLLs of Windows, and lean-gtk loads the others from System32 only; the job `windows-gtk` compares the list | |

All H and W cases of 2.1 are to run on Windows too, which is far more than the five of today. Since 30.17b none of
them needs `/bin/sh`: `Gui/Test/System.lean` kills, suspends and replaces the worker and closes files and folders with
what each system has. One case differs there: Windows has no signals, so a worker that dies at the start is not
replaced (`Client.killedBySignal`), and `gui.work.starts` checks that the window says why.

### 2.4 Corpus sessions

`gui-corpus.sh` (30.15) takes the place of both corpus scripts. It needs a display for the times and memory.

| Item of `viewer-corpus.sh` | Checks | New case |
|---|---|---|
| corpus pass | all 81 files, 2,450 pages, one by one with Next page | `gui.corpus.pages` |
| session: `open` | the paper opens | `gui.corpus.session` |
| session: `outline-jump` | a click in the outline | same |
| session: `search` | hits found and shown | same |
| session: `select-copy` | copied text | same |
| session: `quad-note` | a note on a selection | same |
| session: `highlight` | a highlight | same |
| session: `note` | a note at a point | same |
| session: `note-modes` | read-only and edit | same |
| session: `comment` | a comment on a highlight | same |
| session: `unsaved-mark` | the unsaved sign | same |
| session: `save` | Save As | same |
| session: `close` | closing | same |
| session: `reopen-marks` | marks read back | same |
| session: `reopen-moved` | the moved note is where it was put | same |
| threshold: `all_open` | every file opens | `gui.corpus.pages` |
| threshold: `all_displayed` | every page shows | same |
| threshold: `no_crash` | no crash | same |
| threshold: `no_hang` | nothing longer than 5 s | same |
| threshold: `p95_le_500ms` | 95 % of the page turns within 500 ms | same |
| threshold: `rss_le_1gib` | memory of the viewer | same |
| threshold: `session` | the three sessions pass | `gui.corpus.session` |
| threshold: `zero_refusals` | the monitor refused nothing | `gui.policy.zero` |

The papers are `arxiv-2201.11903`, `www.ntsb.gov-AIR2201` and `arxiv-2303.08774`. The saved files are also checked with
`qpdf`, for the byte prefix and, where it is installed, with pdf.js; that carries over. `macos-corpus.sh` does the same
passes in the Swift app (one new counterpart: `gui-corpus.sh` on macOS, which no row names).

`interleave.sh` overlaps zoom, search, thumbnails, page changes and deep zoom, and checks the memory of the viewer
and its workers and that every reservation is returned: `gui.budget.interleave`, D. 30.21 repeated the scenario from outside, with
memory only (`SRC/TOOLS/viewer-memory.py --interleave`); there is no case with that name.

### 2.5 Swift self-tests

CI runs them through `selftest.sh`. They call the app's classes, so none carries over as code. The table says
which new case checks the same behaviour. Helper functions with checks of their own are listed too.

| File | Functions | New case |
|---|---|---|
| `SelfTest` | `run` (start, menus, toolbar, rendering, dark mode) | `gui.menu.commands`, `gui.toolbar.fields`, `gui.look.dark` |
| | `deleteKeyBasics` | `gui.keys.table` |
| | `zoomAndRotation` | `gui.view.zoom-rotate` |
| `SelfTestNav` | `viewingParity` | `gui.view.modes`, `gui.nav.jump` |
| | `diagonalWheel` | `gui.view.wheel` |
| | `deepZoom`, `checkTiles`, `checkTileDrawn` | `gui.view.deep` |
| | `openSettings` | `gui.open.settings` |
| `SelfTestText` | `textParity`, `selection` | `gui.select.copy` |
| | `find`, `findAcrossPages` | `gui.find.wrap` |
| | `links` | `gui.nav.jump` |
| `SelfTestLinks` | `externalLinks` | `gui.link.confirm` |
| `SelfTestSidebar` | `openInSidebar`, `sidebarChecks` | `gui.side.thumbs`, `gui.side.attach`, `gui.side.layers` |
| | `clipViewInsets` | — AppKit only |
| | `pageAreaBesideSidebar`, `turnAtEnds`, `areaChecks` | `gui.view.side-area` |
| `SelfTestMarks` | `marksParity`, `highlightChecks`, `noteChecks` | `gui.marks.highlight-note` |
| | `contextCopyChecks` | `gui.menu.context` |
| | `endOfTextPixels`, `endOfTextChecks`, `noteIconDrawChecks`, `noteGlyphChecks` | `gui.marks.icon-place` |
| | `noteModeChecks`, `noteMoveChecks` | `gui.note.move` |
| | `freeTextChecks`, `inkChecks`, `penChange`, `penStroke`, `penSelect`, `penChecks` | `gui.marks.text-draw` |
| | `undoChecks`, `deleteKeyChecks`, `editKeys` | `gui.marks.undo` |
| | `savedCopy`, `savedChecks` | `gui.save.edit` |
| `SelfTestSave` | `settle`, `saveParity` | `gui.save.reopen`, `gui.save.question`, `gui.xfdf.roundtrip` |
| | `dropToOpen`, `mainQueueDone`, `dropTextViews`, `fileDrop` | `gui.open.drop` |
| | `closeWithOpenText` | `gui.save.question` |
| | `dockOpen` | `gui.os.open-document` |
| `SelfTestWait` | `waiting`, `stalledOpens`, `questionDuringOpen`, `releases` | `gui.open.stall` |
| | `stalledSaves`, `saveThenEdit`, `xfdfInBackground` | `gui.save.stall` |
| `SelfTestCutPaste` | `outlineSlide`, `slidingJumps` | — gap 8; the target of the jump is in `gui.nav.jump` |
| | `pageFieldWidth` | `gui.toolbar.fields` |
| | `cutAndPaste`, `cutPaste` | — gap 4 |
| | `highlightCursor` | `gui.tool.cursors`: an I-beam as in Tk, no highlighter |

### 2.6 New cases without an old one

| New case | Checks | Runs | Row |
|---|---|---|---|
| `gui.chooser.grant` | the in-window chooser opens exactly the file it showed, also from a folder with 20 000 files; the system dialog on macOS and Windows | H, W, D; system dialogs D | 30.14a, 30.14b, 30.37 |
| `gui.policy.refused` | the monitor refuses the user's answers (forced): the viewer goes on and says so, has no grant, opens and writes nothing, and the mark is saved afterwards; for a link in `gui.link.confirm` | H | 30.20 |
| `gui.start.cli` | file argument, help, usage error, no display | W, D | 30.14a |
| `gui.start.cookie` | a server that asks for a cookie: the window opens with it, and not without | D | 30.14b |
| `gui.window.close` | close and quit ask about unsaved marks | H, D | 30.14a |
| `gui.window.title` | title follows document and page; icon and class | H, D | 30.13, 30.16, 30.17 |
| `gui.window.fullscreen` | in, out by Escape, asked for by a document | H, D | 30.13, 30.30 |
| `gui.menu.marks` | ✓ and flat entries agree with the state | H | 30.13 |
| `gui.menu.about` | text and version | H | 30.13 |
| `gui.side.before` | the side bar that opens with a document is there before its first page; a slow outline holds up no page | H | 30.56 |
| `gui.side.divider` | dragging the edge; pages laid out again | H | 30.13 |
| `gui.warn.emulation` | the warning on x64 emulation | H | 30.17c |
| `gui.text.scripts`, `gui.text.widths` | titles and labels in eleven samples are drawn, right to left in order; the widths are the font's | H | 30.18 |
| `gui.text.typing` | every script typed into the three fields | H; layouts by hand | 30.18 |
| `gui.text.altgr` | `@` and `€` with AltGr in the find bar and a note, layouts `de` and `de,ru`; Cyrillic in the second one | D | 30.39 |
| `gui.text.clipboard` | copy, cut, paste in every field, long texts and lines; whose Ctrl+C it is; with another program | H, D | 30.40 |
| `gui.keys.tab` | Tab goes round the bars, and Enter presses only what is marked | H | 30.18 |
| `gui.text.ime` | what can be typed with an input method | by hand | 30.18, 30.32 |
| `gui.a11y.tree` | every button and field has a name | H; a screen reader by hand | gap 2 |
| `gui.zoom.pinch` | zoom about the fingers | by hand on macOS | 30.33 |

## Part 3: only in the new viewer

Built, unless a row says otherwise. The statements are described in [viewer-gtk.md](viewer-gtk.md#what-is-proved).

| What | Today | Row |
|---|---|---|
| One program for three systems: the same model, update and views, so a feature comes to all at once | two programs | 30.10–30.14 |
| The file operations of the window on macOS and Windows go through the same monitor as on Linux, inside the statement `fs_ops_user_justified` | macOS: Swift code, outside the statement | 30.7b, 30.16, 30.17 |
| The files-touched panel proved to show the log it was given, on all three systems (`panel_scene_eq_log`); that this is the monitor's log is trusted | Tk viewer: its rows are proved to be formatted from the log. macOS app: nothing | 30.13, 30.19 |
| No Tcl in the process, hence nothing to lock down | Tk viewer: Tcl with commands removed | 30.8, 30.9 |
| Statements about the window: `display_ops_local`, `viewer_effects_monitored`, `privileged_after_gesture` (its part 3 is about web addresses), `chooser_grant_is_selection` | none | 30.7a, 30.7b, 30.19, 30.20 |
| The monitor never refuses the viewer | for reading, writing, comparing and looking up files proved if the answers are honest (`viewer_file_requests_allowed`); the rest asserted by tests | 30.20 |
| The warning about missing fonts on macOS | Tk only | 30.13 |
| Full screen by a command on Linux and Windows: **not built** | only when the document asks | — |
| The same headless test sessions on Linux, macOS and Windows, without a window: CI runs them on all three | 54, 37 and 5 different cases | 30.15–30.17 |
| A Linux bundle without Tcl, Tk and their X libraries: built (30.22), `LeanPDF-gtk-linux-<arch>.tar.gz`; the programs link the C library only. Without `inspect` | bundled | 30.22 |

What the statements do not cover: lean-gtk's own native code and the systems' libraries stay trusted, as Tk and
AppKit are today.
