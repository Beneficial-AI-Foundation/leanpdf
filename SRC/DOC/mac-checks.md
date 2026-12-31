# Checks that need a Mac

Everything that this project could not check without a real Mac, in one list. It is written for a person or an agent
at a Mac who has not seen the work before. The work itself is Phase 30 of [progress.md](../../progress.md) (pull request #39, branch
`phase-30-lean-gtk-viewer`). Started 2026-12-27.

There are two programs:

* **`LeanPdf.app`**, the app that exists today (Swift, `SRC/NATIVE/macos/`). Part A.
* **`LeanPdfGtk.app`**, the additional viewer on lean-gtk. Parts B to D.

## State: what can be run now

| Part | Subject | Ready |
|---|---|---|
| A | The app that exists today | **yes** |
| B | The new viewer shows a file | **yes**, since 2026-12-27: it runs in real windows on the CI's macOS 26 (display of scale 1 only) |
| C | The new viewer with files, menus, input methods, trackpad | **yes**; run on Linux with a stand-in for AppKit, not on a Mac |
| D | Speed and the finished bundles | D2 to D4 **yes**, as soon as the job `macos-gtk` or the release dry run has uploaded the zip; D1 **yes**, since 2026-12-28 |

A part is run only when this table says yes. The loop that builds the viewer changes the table and adds the exact commands of a part when it
becomes ready.

## Rules

1. macOS 26 on Apple silicon, with the Xcode command line tools and elan. Write down the macOS version, the Mac, the displays with their scale, and
   the commit (`git rev-parse HEAD`).
2. Copy PDFs into a new folder and work on the copies. Never save into `SRC/TEST/`. The corpus is fetched by
   `python3 -I SRC/TOOLS/corpus/pinned.py --fetch`.
3. Do not change code, a test, a limit or an expected value to make a check pass. A defect is written down, not repaired.
4. A check that was not made is "not tried", with the reason. It is never "ok".
5. The column **Who** says what a check needs. *Agent*: a command shows the result. *Screen*: someone must see the window; an agent
   can do it if it may take screenshots and send input (System Settings → Privacy & Security: Screen Recording and Accessibility; the
   person at the Mac decides on that). *Person*: hands, a trackpad, a second display or a judgement.
6. Results go into the section [Results](#results) of this file: one row for each check, with a screenshot or the output for a defect. Commit
   on a branch of its own and open a pull request. Do not edit `progress.md`.

## Part A: the app that exists today

Build and the checks without a window:

```sh
lake build
SRC/NATIVE/macos/build.sh        # SRC/NATIVE/macos/build/LeanPdf.app
SRC/NATIVE/macos/tests/run_all.sh --no-build
SRC/TOOLS/macos-smoke.sh --no-build
```

| ID | Check | Expected | Who |
|---|---|---|---|
| A0 | The four commands above | exit code 0 each | Agent |
| A1 | Open a large file; scroll another document while it opens | scrolling is smooth; `opening NAME...` can be read, and does not flicker for small files | Person |
| A2 | Save a large file with a new mark; scroll and zoom meanwhile | the window goes on; the view does not jump when the file is read again | Screen |
| A3 | ⌘W, ⌘Q and a drop from Finder while it saves | each is refused with a message that one notices; the saved file is whole | Screen |
| A4 | The sheets "Overwrite" and "unsaved marks" | they look and answer as the texts say; Cancel changes nothing | Screen |
| A5 | Type in a note or a text box while an XFDF file is imported | the typed text stays | Screen |
| A6 | Sidebar open, 400 % and 800 %; then show and hide the sidebar and drag its edge at Page Width | both edges of the page can be reached; the page keeps the width of the view | Screen |
| A7 | A diagonal swipe on the trackpad at 400 % in continuous mode; a vertical one at Page Width | both axes move together; the vertical one does not shift the page sideways | Person |
| A8 | ⌫ on a selected mark, and on an open note | the mark or the note goes; ⌘Z brings it back | Screen |
| A9 | Drag from Finder: a PDF onto the page, the sidebar, the toolbar and the Dock icon (app running and not); a `.txt`; a PDF while there are unsaved marks | the PDF opens; the `.txt` is refused with a message; the question about the marks comes first | Person |
| A10 | The note icon at the end of a highlight, in our app; after a save, the file in Preview and Acrobat | ours is at the end of the highlight and covers no text; there the comment opens from the highlight (it has no icon), and a note on the page shows its icon | Person |
| A11 | Click an `https` link, and an outline item with an address; a very long address | the warning with the whole address, which scrolls; Return, Escape and ⌘. cancel; only Open in Browser opens it | Screen |

## Part B: the new viewer shows a file (30.16a)

```sh
lake build LeanPdfGtk LeanPdfGtkMac macosGtkLib worker
lake build macosGtkApp      # SRC/NATIVE/macos/gtk/build/LeanPdfGtk.app
SRC/NATIVE/macos/gtk/build/LeanPdfGtk.app/Contents/MacOS/LeanPdfGtk FILE.pdf; echo $?
open -n SRC/NATIVE/macos/gtk/build/LeanPdfGtk.app --args /full/path/FILE.pdf
```

Known and no defect here: since 30.16b the menus are in
the menu bar of the system and no longer in the window (Part C).

| ID | Check | Expected | Who |
|---|---|---|---|
| B1 | Start with a PDF on the command line, by the program inside the bundle and by `open` | the page shows; the title names the file; exit code 0 after closing | Agent, Screen |
| B2 | Scroll with a mouse wheel and with the trackpad, slowly, fast, and diagonally at 300 % | smooth; the axes move together; the page follows the fingers | Person |
| B3 | Zoom by keys, buttons and menu | the same place stays in view; the text becomes sharp | Screen |
| B4 | Move the window between two displays of different scale | sharp on both; the same size on the desk; the same place in view | Person |
| B6 | Select text, ⌘C, paste into TextEdit; then copy in LeanPDF, quit it and paste | the same text; what happens after quitting is written down | Screen |
| B7 | Highlight, note, text and drawing, each with undo and redo | as in the app that exists today | Screen |
| B8 | Change between light and dark mode while it runs (System Settings, Appearance) | bars, side panel and the colour around the pages follow; the pages stay white; place and zoom stay | Screen |
| B9 | Outline titles and notes in Chinese, Japanese, Korean, Arabic, Hebrew and Devanagari | letters, no empty boxes; the reading order is right. Which font was used is written down | Screen |
| B10 | Leave a document open for a minute and look at Activity Monitor | about 0 % of the processor; the memory is written down | Agent |
| B11 | Both apps installed, both open the same file | neither disturbs the other | Screen |
| B12 | `SRC/NATIVE/macos/gtk/native.sh links` | exit code 0 | Agent |
| B13 | `SRC/NATIVE/macos/gtk/native.sh smoke FILE` (it overwrites the clipboard) | `smoke: passed`, 0 refused by the monitor; `build/native/smoke/window.png` shows the page | Agent |
| B14 | `native.sh app FILE`, then `native.sh open FILE` | exit code 0 each; the pictures show the page; `open-second.png` shows the second file and `open-start.png` the file that the program was started with; whether wheel events from outside arrived is written down (in CI they did not: the window was not the active one) | Agent, Screen |
| B15 | ⌘Q, the red button and Quit in the first menu, each with and without an unsaved mark | the question comes when there is one; Cancel keeps the window; no crash report | Screen |
| B16 | Start on the smallest built-in display | the window is no larger than the screen between menu bar and Dock (since 30.16b); its size is written down | Screen |
| B17 | The green button, ⌘M, ⌘H, and back | the picture is whole each time | Screen |
| B18 | — | since 30.16b this is C1 and C5 | — |

## Part C: files, menus, input, trackpad (30.16b, 30.30–30.35)

Build as in Part B. Then, with the bundle's own program, so that its messages are in the terminal:

```sh
APP=SRC/NATIVE/macos/gtk/build/LeanPdfGtk.app
SRC/NATIVE/macos/gtk/native.sh smoke FILE.pdf    # menu rows, pinch, About, full screen by played input; overwrites the clipboard
$APP/Contents/MacOS/LeanPdfGtk FILE.pdf; echo $?
$APP/Contents/MacOS/LeanPdfGtk; echo $?          # without a file: an empty window that says how to open one
```

Known and no defect here: the panels start without a name and without our folder; a file that exists is asked about twice in Save As, by the
panel and by us; an attachment is saved with a chooser drawn in the window; the menus show `✓` and the keys as part of the titles and have no
lines between groups. lean-gtk's pull request #51, which is not in the pin, repairs two things on macOS 27: there a click on `File > Open…` may
bring the chooser in the window in place of the panel, and a drop on a text may be refused. Write down which happens on which version.

| ID | Check | Expected | Who |
|---|---|---|---|
| C1 | Open from the menu bar, from the `»` menu of the toolbar and with ⌘O; Return and Escape in the panel; Open while there are unsaved marks | the system's panel each time, only PDFs offered; Escape says `open cancelled` and changes nothing; the question about the marks comes first | Screen |
| C2 | Save; Save As over an existing file; a read-only file; a file that another program changed meanwhile | the question comes where it should; the file can be read in Preview and Acrobat; a refused save leaves the original whole. Compare `shasum` before and after | Screen |
| C3 | A file with mode 0600: Save, then `stat -f %Lp FILE` | still 600 | Agent |
| C4 | Import and export of XFDF, saving an attachment | as in the app that exists today | Screen |
| C5 | Drop on the window from Finder: one PDF; three files of which the second is a PDF; `Prüfung 試験.pdf`; a folder; a file with a line break in its name | the PDF opens; the refusals have their texts; the program goes on | Person |
| C6 | `open -a "$PWD/$APP" FILE` with the app closed; again with a second file while it runs (`native.sh open FILE` does both) | each file shows, in the one window; with an unsaved mark the question comes first, and Cancel keeps the document | Screen |
| C7 | Put the app into Applications and open it once. In the Finder: the menu Open With of a PDF; drop a PDF on the Dock icon, app running and not; Get Info of one PDF, Open with: LeanPDF (lean-gtk), then double click it, app running and not | the menu lists `LeanPDF (lean-gtk)`; the file opens each time, in front, and in the one window. Write down if a window in the Dock (⌘M before) comes back by itself | Person |
| C7a | In the Finder choose three files, the second a PDF, and Open With; then `Prüfung 100 % 試験.pdf`; a `.txt` dropped on the Dock icon with ⌘⌥ held; a PDF while the Open panel, a question or a note is open; a PDF from an iCloud folder that is not downloaded | the PDF opens and `2 other files ignored` is said; the name is right in the title; the `.txt` is refused with a message; `cannot open “…” while a dialog is open`, and the dialog stays; the note keeps its text; for iCloud write down what happens | Person |
| C8 | Which app opens PDFs by double click after the installation, before and after the first start: `swift -e 'import AppKit; import UniformTypeIdentifiers; print(NSWorkspace.shared.urlForApplication(toOpen: UTType.pdf)!)'` | the one from before (Preview, if nothing else was chosen): LeanPdfGtk does not take over, beside `LeanPdf.app` too | Agent |
| C9 | First menu: About; ⌘H; Hide Others; Show All; add a note, then ⌘Q | our About; the app hides; the question about unsaved marks; Cancel keeps the window | Screen |
| C10 | Hold a menu open while pages are still being drawn | the menu stays open and works | Person |
| C11 | Full screen by our command, left by the green button; entered by the green button, left by Escape; a file with `/PageMode /FullScreen` | the program and the window agree each time; the line with the file's name shows; the old size and place come back | Screen |
| C12 | Japanese and Pinyin input: 日本語 and 中文 in a note, a text box and the find bar | the unfinished text shows in the field; the candidates are at the caret; Return ends the composition and not the note; after a save `inspect` shows the text in `/Contents` | Person |
| C13 | US keyboard: Option-E, then E; the emoji picker; hold a key for the accent menu | é; the emoji; the menu, or a repeated letter (write down which) | Person |
| C14 | Pinch over a page, slowly and fast, to both limits | zoom about the fingers, between 25 % and 800 % | Person |
| C15 | Click an `https` link | the viewer asks first; the browser opens only after the yes | Screen |
| C16 | VoiceOver on: the menus, the toolbar, the page | the names are read; what is missing is written down | Person |
| C17 | Pointer over text, a link, a mark, the paper, the sidebar's divider, and with Draw and Add text | I-beam, hand, hand, arrow, double arrow, crosshair, I-beam | Screen |
| C18 | Dark mode: start in dark; change to light and back with a text in the find bar, then with a note, a question and the panel of files open; set Appearance to Auto; switch Increase contrast on and off (Accessibility, Display) | the bars are light in the first frame only: write down if that flash is seen. Everything around the pages follows, the pages stay white, texts and panels stay. The title bar is the system's. With Increase contrast only the text fields change. The accent colour of the system is not used | Screen |
| C19 | A PDF with an attachment icon on the page: click the icon | the side bar opens with the attachments and the row of this one is selected | Screen |

| C19 | The menus of the menu bar, one by one: greyed rows without a document, `✓` at the view modes, a key in each title; each row once | as in the window on Linux; Quit and About only in the first menu; greyed while a question of ours is open | Screen |
| C20 | Click Open and at once click again, twice and fast; press keys while the panel is open; close the window with the panel open | one panel; the keys go to the panel; the program goes on or ends, and never hangs | Person |
| C21 | Save As to a new name, then to the name of a file that exists: Replace in the panel, then Cancel in our question | the new file opens; after Cancel the other file is unchanged (`shasum`) | Screen |
| C22 | A PDF whose outline has a title with a zero character, with VoiceOver on and the sidebar open | the program goes on | Screen |
| C23 | Start without a file | an empty window whose status line says `No file. Press ⌘O or Open... to choose a PDF.`, and no panel | Screen |

## Part D: speed and bundles (30.21–30.23)

| ID | Check | Expected | Who |
|---|---|---|---|
| D1 | The measurements of [viewer-baseline.md](viewer-baseline.md) on this Mac, for both apps, alone on the machine | p95 of a frame ≤ 16.7 ms at 1920 × 1080 and scale 1, ≤ 33 ms at scale 2; p95 of a page asked for ≤ 500 ms; memory ≤ 1 GiB. The frames in a full-size window matter most: on GitHub's shared Macs they were within the limit in 9 of 20 sessions | Agent |
| D2 | The zip of the release dry run, downloaded with a browser and started from Downloads | what Gatekeeper says, word for word; the app starts | Person |
| D3 | The bundle of the app that exists today: its file list beside that of the last release | the same | Agent |
| D4 | Artifact `LeanPDF-gtk-macos-arm64-preview` unpacked once, then `SRC/TOOLS/packaging/macos/try-gtk.sh LeanPDF-gtk-macos-arm64.zip OUT SRC/NATIVE/macos/build/LeanPdf.app` (the app from Part A) | exit code 0; `OUT/bundle-LeanPdf.png` and `OUT/bundle-LeanPdfGtk.png` show the same document | Agent |

D1 for the new viewer, with the corpus fetched (rule 2) and nothing else running; the window may take the whole screen, and its size is printed:

```sh
F=SRC/TEST/corpus/files; lake build macosGtkApp      # also builds the measuring program in build/test
python3 -I SRC/TOOLS/gui-times.py --scroll --size 1920x1080 --runs 5 --json scroll.json SRC/NATIVE/macos/gtk/build/test/LeanPdfGtkSmoke $F/arxiv-1706.03762.pdf $F/arxiv-2303.08774.pdf
python3 -I SRC/TOOLS/gui-times.py --pages --json pages.json SRC/NATIVE/macos/gtk/build/test/LeanPdfGtkSmoke $F/arxiv-*.pdf
```

## Results

One row for each check. Newest run last.

| Date | Commit | macOS, Mac, displays | ID | Result (ok, defect, not tried) | Notes |
|---|---|---|---|---|---|
| 2026-12-28 | `c62f9e9c`, and with the round scroll bar (not committed then) | 27.2.1, MacBook Pro Mac17,6 (M5 Max); built-in at scale 2, external 1920 × 1080 at scale 1 | D1 | ok, on a machine that was not quiet | p95 of a frame: 7.3 ms at 1920 × 1018 and scale 1; 12.3 and, with more load, 18.5 at 3456 × 1956 and scale 2; with the round bar 7.2 and 14.8. p95 of a page asked for: 210 ms, `LeanPdf.app` 218. Largest peak 391 MiB. A Docker sandbox ran beside it. Tables: [viewer-baseline.md](viewer-baseline.md), "A real Mac" |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the row above | A0 | ok | `lake build`, `run_all.sh --no-build` and `macos-smoke.sh --no-build` ended with 0; smoke: 37 passed, 7 skipped, 0 failed. `build.sh` had been run at `c62f9e9c`; the round bar changes nothing of this app |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the row above | B1 | ok | The program inside the bundle: page, title `paper.pdf - page 1/15 - LeanPDF`, exit code 0. By `open`: page and title; that way tells no exit code |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the row above | B10 | ok | 0.07 s of processor time in a minute (0.1 %). In an earlier run, with the window active and somebody using the Mac, 1.2 s (2 %), cause not looked for. Footprint 222 MB, peak 251 MB; the worker's resident memory 77 MiB |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the row above | B12 | ok | Exit code 0 |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the row above | B13 | ok | `smoke: passed`, 16 of 16 steps, 0 refused by the monitor; Zoom out of the menu bar (30.46) worked in this one run |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the row above | B14 | ok | `app` and `open` ended with 0. The wheel events from outside did not arrive (the window was not active). `open` passed with a copy of the bundle under another identifier, `org.baif.leanpdf.gtk.check`: in the first try a person's own viewer was running, and `open -a` gave the files to that one, so `native.sh open` fails while another copy runs. Pictures of the whole screen were left out |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the row above | C3 | not tried | Save needs input into the window; no permission for that was given |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the row above | C6 | ok in part | Closed, and a second file while it runs: each shows, in the one window (B14). The question about unsaved marks was not tried |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the row above | C8 | ok in part | Preview before and after the first starts, with a `LeanPdf.app` in Applications. LeanPdfGtk itself was not put into Applications |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the row above | D3 | not tried | There is no release to compare with |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the row above | D4 | not tried | The artifact was not downloaded |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the rows above, tried by a person | B2, C14 | defect: laggy at times | Scrolling at 300 % and pinching work, but are "a bit slow and laggy sometimes". File and zoom at which it lags: not known yet. D1 does not show it: it scrolls two papers with played wheel input at the first zoom, not at 300 % and not with a pinch |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the rows above, tried by a person | B4 | ok | Between the built-in display and the external one |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the rows above, tried by a person | C5, C7, C7a | ok | The person's answer was "check" for the whole group; the single steps, and what the check asks to write down, were not reported |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the rows above, tried by a person | C16 | ok | "Works"; nothing missing was reported |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the rows above, tried by a person | C10, C20 | not tried | Left out by the person |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the rows above, tried by a person | C12, C13 | not tried | Left out by the person, so row 30.32 stays open |
| 2026-12-28 | `c62f9e9c` with the round scroll bar (not committed then) | as in the rows above, tried by a person | D2 | not tried | The person did not know where the zip is |
| 2026-12-28 | `LeanPdf.app`; which build was not said | as in the rows above, tried by a person | A1, A7, A9, A10 | ok, but slow | All of it works; "a little slow, particularly scrolling larger files and text selection". Which files: not known yet |
| 2026-12-28 | `c62f9e9c` with the round scroll bar and the changes against the lag (not committed then) | as in the first row, played input | B2, C14 | better, a person has not tried it again | Selecting keeps up with 120 inputs a second (before: 25). Scrolling at 300 % handles 46 (27) and a pinch 41, so both could still run behind; with lean-gtk `ec6d5ed7` (its issues 59, 60, 61) all of them keep up. `LeanPdf.app`: selecting costs a fifth, and 1500 pages scroll without a late turn. Tables: [viewer-baseline.md](viewer-baseline.md), "Lag on a Mac" |
