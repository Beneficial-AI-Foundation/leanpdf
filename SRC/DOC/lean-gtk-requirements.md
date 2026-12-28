# Requirements on lean-gtk (G1–G10)

Ledger task 30.3, Phase 30 of [progress.md](../../progress.md), Decision D30. Written 2026-12-26.

LeanPDF has a second viewer as a preview, [`viewer-gtk`](viewer-gtk.md), on
[lean-gtk](https://github.com/Beneficial-AI-Foundation/lean-gtk). This document says what that viewer
needs from lean-gtk, what is there at the commit we pin, how we will test it, and what we do without it.
It is for the developers of lean-gtk and for later agents of this repository. Nothing here is built in
LeanPDF; an unmet requirement is lean-gtk's work or a listed difference.

**How to read it**

* **Update, 2026-12-28 (30.25):** the pin is `e85bc076`. The summary below says what is met there. The sections after it are mostly as they were
  written for the first pin, and their word "not met" is about that one, unless they say otherwise.
* **Update, 2026-12-26 (30.6):** the pin is now `28c5ac5`, with pull requests #27–#30 and #34–#37 merged. So G4a and G4b
  are met, the second half of G4h too (an open menu stays open, a sent shortcut no longer ends the program), and N8.
  The rest of this document describes the commit it was read at.
* It was read at lean-gtk `55d37cb` (2026-12-24, its `main`). Paths such as `LeanGtk/…`, `c/…`, `docs/…` and
  `scripts/…` are in lean-gtk at that commit. Paths that start with `SRC/` are in this repository.
* **The first version was established by reading.** Nothing was built or run for it. "Met" means met
  by the source. Our own run of the acceptance test decides.
* Issue and pull request states are those of 2026-12-26. All those named here were open.
* **We do not call `Driver.run`.** `viewer-gtk` fills the records `XHost.Ops` (`LeanGtk/Backend/X11/Host.lean:32`),
  `Mac.Loop.Ops` (`LeanGtk/Backend/Mac/Loop.lean:348`) and `Win.Loop.Ops` (`LeanGtk/Backend/Win/Loop.lean:784`)
  with its own monad, so that our reference monitor sees every operation (D30 (2)). A feature that exists
  only in `LeanGtk/Driver/` is therefore not met for us. The other side of this: our operations see the
  native records before the loop does, which makes some fallbacks possible that a user of `Driver.run` does
  not have. Those are marked "host route". None of them has been tried.

## Summary

| ID | Requirement | State at the pin | Issue or pull request | Fallback here | Ledger row |
|---|---|---|---|---|---|
| G1a | Windows backend | met, not run by us | [PR #25](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/25) (merged) | none needed | 30.17 |
| G1b | Links on Windows and macOS (`openURI`) | not met | none | full: our `Op.openUri` | 30.12, 30.16, 30.17 |
| G1c | Windows files on network paths | not met | none | none | 30.17 |
| G2 | Speed of a frame | met on X11, measured in 30.9 | none | none: it is a gate | 30.9, 30.21 |
| G3 | Late answer to an application effect | met at `1a8751e4`, used since 30.28 | [#40](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/40) | a timer of 250 ms beside it | 30.9, 30.14, then 30.28 |
| G4a | macOS: start from an app bundle | met since `28c5ac5` | [PR #35](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/35) | none | 30.16 |
| G4b | macOS: title and size bounds follow the view | met since `28c5ac5` | [PR #27](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/27) | none for the title | 30.16 |
| G4c | macOS: full screen | met, used since 30.16b, not tried by hand | [#41](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/41) | none | 30.30 |
| G4d | macOS: files dropped on the window | met, used since 30.16b, not tried by hand | [#42](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/42) | Open command | 30.31 |
| G4e | macOS: files opened from Finder and the Dock | **met** at our pin (built in 30.34), but a refused name is not told | [#24](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/24) | command line, Open command | 30.34 |
| G4f | macOS: input methods | built there, never tried by us with an input method | [#43](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/43) | paste | 30.32 |
| G4g | macOS: application menu | met, used since 30.16b, not tried by hand | [#33](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/33) | About and Quit in our own menus | 30.35 |
| G4h | macOS: menu shortcuts as key equivalents, a menu that stays open | the second half is met since `28c5ac5`, the first is not. A choice can be lost while frames are drawn: [#54](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/54) | key equivalents: none; [PR #36](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/36), [PR #37](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/37) | shortcuts work through the key route | 30.16 |
| G4i | System file dialogs from a menu choice, with a filter; on Linux too | met on macOS and Windows, used since 30.16b and 30.17b; not on Linux | [#26](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/26) | key or button; in-window chooser | 30.37 |
| G5a | Pinch gesture | met on macOS, used since 30.16b, not tried on a trackpad | [#45](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/45) | zoom keys and buttons | 30.33 |
| G5b | Fine scrolling on two axes | met on macOS and Windows, not on X11 | none | 48-unit steps, animated | 30.11 |
| G6a | The scale of the window | met since the pin `9ee19493` (lean-gtk PR #46) | [#44](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/44) | not needed any more | 30.29, done on Linux |
| G6b | Pointer shapes | met since the pin `9ee19493` (lean-gtk PR #46) | [#31](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/31) | none | 30.36, done on Linux |
| G6c | Page canvas, scrollbars, divider | partly | none | full: composed here | 30.11, 30.13 |
| G6d | Check marks, radio groups and submenus in menus | not met | none | the mark as text in the title, flat menus | 30.13 |
| G7a | Fonts for other scripts | partly | none | our own font bytes, `.ttf` only | 30.18 |
| G7b | Shaping of complex scripts | not met | none | none | 30.18 |
| G7c | Input methods on X11 and Windows | partly | none (macOS: G4f) | paste | 30.18 |
| G8 | Native Wayland services | not met | none | full: X11 through XWayland | none (D30 (10)) |
| G9a | A dependency beside our `Tests.*` modules | met | [#39](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/39), closed | none needed | 30.6, 30.27 |
| G9b | macOS link without sound | not met by the script | none | full: our own link recipe | 30.16 |
| G9c | Transport primitives usable by another host | not met | none | full: our own `@[extern]`s | 30.8, 30.16, 30.17 |
| G10 | Packaging | Windows partly, macOS and Linux not met | none | full: our own scripts | 30.16, 30.22 |

What blocked what: G2 could have stopped the phase (30.9), and did not. No other unmet requirement stops a
row other than the one that picks it up.

Needs that G1–G10 do not cover are in [the last section](#not-in-g1g10). The first of them, the wheel
without a position, touches row 30.11.

## The acceptance tests

The tests use executables that Phase 30 creates: `viewer-gtk` (30.9), `viewer-gtk-test`,
`SRC/TOOLS/gui-smoke.sh` and `SRC/TOOLS/gui-corpus.sh` (30.15), the suites `SRC/LEAN/TEST/GuiTests/` and `LeanPdfGtk.app` (30.16). They are built with
`lake build viewer-gtk viewer-gtk-test worker`.

The test document is `SRC/TEST/corpus/files/arxiv-1706.03762.pdf`, called FILE below. "Reference machine" is
the machine of row 30.5. A test marked *by hand* needs a person at the machine; the person writes down the
system version and what was seen.

## G1 Windows

### G1a Windows backend

* **State:** met by reading, not run by us. The tag `v1.0.0-rc1` does not have it.
* **Evidence:** the operations are `Win.Loop.Ops` (`LeanGtk/Backend/Win/Loop.lean:784–821`): window, title,
  bounds and full screen (`configure`, :790), events, pixels, clipboard, file drops, file dialogs, input
  methods, screen readers. All of it is in the loop and not only in the driver. One window per program
  (`LeanGtk/Backend/Win/Loop.lean:236`), x86-64 only (`docs/windows.md:5`). The C needs the clang of MSYS2's
  CLANG64; without it the build succeeds with a shim that refuses to open a window (`lakefile.lean:69–75`,
  :93–103). lean-gtk's evidence is one ARM64 virtual machine and CI, no physical PC, and no test with a
  Chinese or Japanese input method (`docs/safety.md:93–101`).
* **Need:** M30 asks for the same viewer on Windows x86-64.
* **Acceptance test:** on `windows-latest` in CI, with CLANG64 installed, build `viewer-gtk.exe` and
  `worker.exe`. Start it with FILE. Seen: the title names the file; page 1 is not blank in the read-back;
  Page Down changes the page in the title; a real `WM_DROPFILES` message (`SRC/TOOLS/wm-dropfiles.py`) with a
  second PDF opens that one; closing the window ends the process with code 0. Then the same by hand on a PC
  with Windows 11 at 150 % scale.
* **Fallback:** none needed. The Tk viewer keeps shipping for Windows.
* **Issue:** none open. The backend came with [PR #25](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/25).
  [PR #34](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/34) (the window opens on the free part of the screen) is open and useful to us, not required.
* **Row:** 30.17.

### G1b Links on Windows and macOS

* **State:** not met.
* **Evidence:** `openURI` is declined as "desktop services" by both loops
  (`LeanGtk/Backend/Win/Loop.lean:285–286`, `LeanGtk/Backend/Mac/Loop.lean:174–175`). The program goes on; the refusal
  is counted. On X11 links need the portal connection (`docs/safety.md:108–109`), which excludes input methods
  (see [N3](#not-in-g1g10)).
* **Need:** an external link opens in the browser after the user confirms the address.
* **Acceptance test:** on each system, open `SRC/TEST/fixtures-uri/nonascii-uri.pdf`, click a link on the page,
  choose *Open in Browser*. Seen: the monitor's log has one `openUri` with exactly the address shown, after
  the confirmation, and none after *Cancel*. In CI the opener is replaced by a recorder; by hand the
  browser opens the address.
* **Fallback:** full. We do not use `Cmd.openURI`. The viewer sends an application effect that becomes our
  `Op.openUri` (`SRC/LEAN/CODE/LeanPdf/Shell/Effect.lean:371`), which runs `xdg-open`, `/usr/bin/open` or
  `ShellExecuteW` (`SRC/LEAN/CODE/LeanPdf/Shell/Run/Tk.lean:23–26`) after a confirmation. The code for this is in the
  Tk backend today and must be made available to the new one. On X11 this also frees the one desktop
  connection for IBus.
* **Issue:** none. We do not ask for it.
* **Rows:** 30.12, 30.16, 30.17.

### G1c Windows files on network paths

* **State:** not met.
* **Evidence:** a dropped file must be on a drive with a letter, and one other name refuses the whole drop
  (`LeanGtk/Backend/Win/Drop.lean:54–59`, :72). Dialogs and font folders refuse network paths too
  (`docs/safety.md:93–94`).
* **Need:** a PDF on a file server opens like a local one. The Tk viewer has no such rule in the toolkit.
* **Acceptance test:** on Windows, share a folder as `\\localhost\pdf` with FILE in it. Drop
  `\\localhost\pdf\FILE` on the window, then choose it in the Open dialog. Seen: the document opens both times
  and the files-touched list shows the network path.
* **Fallback:** none in the toolkit's dialog and drop. A share mapped to a drive letter passes the name check.
* **Issue:** none.
* **Row:** 30.17 reports it; the difference account lists it.

## G2 Speed

* **State:** met on X11: measured on 2026-12-27 in 30.9 (`viewer-baseline.md`, "The walking skeleton (30.9)"). At scale 2 only with
  shared memory. macOS and Windows are measured in 30.21.
* **Evidence:** scene S4, "scroll four pages at 150 % on 1920×1080" (`docs/perf/protocol.md:66`), has a p95 of
  0.71 ms on a Mac and 0.83 ms on Linux, and 1.3 ms and 1.4 ms in the pixel order of an X11 window; the target is
  8 ms (`docs/perf/final.md`, "Against the targets"). **These times are the preparation of a frame on the processor. They contain no
  window system, compositor or screen** (`docs/perf/final.md`, "What the figures do not say"). On X11 the
  pixels can go through shared memory, if the host fills `reserve` (`LeanGtk/Backend/X11/Host.lean:59–60`); on
  macOS through reused surfaces, if the host passes them to `perform` (`LeanGtk/Backend/Mac/Loop.lean:381–385`).
  Both are ours to fill; with `Driver.run` they come by themselves.
* **Need:** the gates of D30 (9): scrolling a continuous document at 1920×1080 with p95 ≤ 16.7 ms per frame at
  scale 1 and ≤ 33 ms at scale 2; page display p95 ≤ 500 ms on the corpus; no event over 5 s; at most
  1 GiB of memory.
* **Acceptance test:** on the reference machine under Xvfb at 1920×1080, `viewer-gtk` opens FILE in the
  continuous layout with all pages rendered once. Send 600 wheel events, 8 ms apart. Per frame, measure from the
  arrival of the event in our `read` to the end of the `write` that carries the frame, at scale 1 and 2, five rounds.
  Seen: the p95 of every round is under the gate, and the shared-memory path was used (its count of attached
  segments is not zero). Then `SRC/TOOLS/gui-corpus.sh` over the 81 files. On macOS and Windows the same
  session in 30.21, from `next` to the end of `present`.
* **Fallback:** none. If 30.9 misses the gate, the phase stops there with the numbers.
* **Issue:** none; N11 is a wish that came out of the measurement.
* **Rows:** 30.9 (gate), 30.21.

## G3 A late answer to an application effect

* **State:** met at `1a8751e4`, and used since 30.28 (`gtk-shell-design.md` §7): `Jobs.Ops.defer` and `Jobs.Ops.arrived`
  (`LeanGtk/Backend/Jobs.lean`), `XHost.Ops.bell`, `lgtk_mac_wake`, `lgtk_win_wake`. Of the acceptance test: (1) is lean-gtk's
  own (`Spec/Correctness/LateLoop.lean`, `MacLate.lean`, `WinLate.lean`); ours are the cases `gui.work.ring` and `gui.work.deaf`,
  `display-probe`, and the smoke programs for macOS and Windows. (2) on X11 with other steps (40 jumps of 7 pages): median 3 to 4 ms at
  scale 1 and 8 ms at scale 2. The p95 is under 16.7 ms in one of three runs at scale 1 and in two of three at scale 2
  (`viewer-baseline.md`), so it is **not met in every run**. (3) **not met**: 6 to 9 wake-ups in 5 s, as with the timer; not traced.
  (2) and (3) are not measured on macOS and Windows.
* **Before that,** at the first pin: the handler is `effect : ε → m (Option ρ)` (`LeanGtk/Backend/Jobs.lean:105`) and is called in
  the loop (:116). `none` acknowledges the effect; no later answer is possible
  (`LeanGtk/Backend/X11/Host.lean:214`). It is a property of the `Ops` records, so our own host has the same
  limit. The runtime itself takes late answers: `Embed.Input.effectDone`
  (`LeanGtk/App/Embed.lean:80`), but no loop offers it. The loops wait on the display and at most one bus
  (`LeanGtk/Backend/X11/Host.lean:44–45`), or on the shim's event queue on macOS and Windows.
* **Need:** pages and tiles are rendered by a separate confined process. Its answers come through a pipe after
  milliseconds or seconds. The window must go on meanwhile and show a page when it is ready.
* **Acceptance test:** (1) A suite in `GuiTests` runs each loop on scripted `Ops` with a handler that says
  "later" and answers after 200 ms. Seen: input and frames continue in between; the message arrives exactly once;
  between request and answer the loop asks for no wake-up; an unknown or repeated answer is refused and
  the run goes on. (2) `viewer-gtk` on X11: scroll FILE at 300 % so that new tiles are needed. Measure the time from
  the worker's answer in our `read` to the frame that shows it. Seen: p95 under one frame (16.7 ms). (3) Idle for
  5 s with FILE open: 0 wake-ups. (2) and (3) are repeated on macOS and Windows.
* **Fallback:** two routes, both still there (`Options.route`), neither the default.
  * *Timer route* (planned in 30.9): the handler sends the request and returns `none`; `Cmd.after` asks again
    every 15 ms while requests are open. Cost: up to 15 ms per answer and about 67 wake-ups a second meanwhile.
  * *Task route* (host route, found for this document): the host also supplies `launch` and
    `check : τ → m (Option μ)` (`LeanGtk/Backend/Jobs.lean:106–107`). If our `check` returns the task's message
    only when a worker answer is ready, a `Cmd.task` becomes "tell me when". The loops ask a running
    task every 2 ms (`LeanGtk/Backend/X11/Loop.lean:310`, `LeanGtk/Backend/Mac/Loop.lean:327`,
    `LeanGtk/Backend/Win/Loop.lean:493`). Cost: up to 2 ms per answer, and up to 500 wake-ups a second while
    a request is open. All tasks of the program then have this meaning. 30.9 can compare the two.
* **Issue:** [#40](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/40). It names the `Ops` records of the three loops, which is what we need.
* **Rows:** 30.9 and 30.14 with the fallback, 30.28 for the real thing.

## G4 macOS

One window only (`LeanGtk/Backend/Mac/Loop.lean:134`). That is enough: our viewers show one document in one
window. No run of lean-gtk's mock PDF viewer in a macOS window is on record (`docs/migration/safe-pdf.md`,
R-PDF-11). The C is lean-gtk's shim, so none of the parts below that need a new AppKit call can be filled from
our side without a shim of our own, which D30 (2) does not plan.

### G4a Start from an app bundle

* **State:** not met.
* **Evidence:** the shim's `main` ends with a failure if `setActivationPolicy:` answers NO
  (`c/macos/lgtk_appkit.m:789–790`). In a bundle macOS has set the policy already and answers NO, as PR #35
  measured on macOS 15.
* **Need:** `LeanPdfGtk.app` is a bundle.
* **Acceptance test:** build `LeanPdfGtk.app`. Run `LeanPdfGtk.app/Contents/MacOS/viewer-gtk FILE` from a shell, then
  `open LeanPdfGtk.app`, then double-click it in Finder (by hand; PR #35 did not try that). Seen: three times a
  window that stays; the first shows FILE.
* **Fallback:** none. An unbundled binary starts, but has no icon, name or document types.
* **Issue:** [PR #35](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/35), also part of [PR #38](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/38).
* **Row:** 30.16 waits for it.

### G4b Title and size bounds follow the view

* **State:** not met.
* **Evidence:** the title goes to `openWindow` once (`LeanGtk/Backend/Mac/Loop.lean:145`, :350); `Mac.Loop.Ops`
  has no `configure`, which Windows has. `docs/safety.md:112–113` says so.
* **Need:** the title names the document, the page and the flags *repaired* and *encrypted*. We need no size bounds.
* **Acceptance test:** on macOS, open FILE, go to page 2, open a repaired file. Read the title with
  `SRC/TOOLS/window-title.py` or from the window list. Seen: the name and page 2, then the new name
  with `(repaired)`, each within one second.
* **Fallback:** none for the title bar. The status line inside the window shows the same text.
* **Issue:** [PR #27](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/27) (also in #38). It adds a call to `Mac.Loop`, so our `Ops` record gains a field when the pin
  moves.
* **Row:** 30.16.

### G4c Full screen

* **State:** not met. X11 and Windows have it (`LeanGtk/Backend/X11/WmState.lean:189`,
  `LeanGtk/Backend/Win/Loop.lean:102–103`).
* **Evidence:** no call in `c/macos/lgtk_appkit.h` (the whole interface is lines 57–112);
  `docs/safety.md:112`.
* **Need:** View → Full Screen, and documents that ask for it with `/PageMode /FullScreen`. The user can always
  leave with Escape, and the model knows the state.
* **Acceptance test:** by hand on macOS: enter and leave by our command; enter by the green button and leave
  by Escape; open a file with `/PageMode /FullScreen`. After each step compare the model (status line of
  `viewer-gtk-test`) with the window. Seen: they agree; the identity line is visible in full screen; the old size
  and place come back.
* **Fallback:** none.
* **Issue:** [#41](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/41).
* **Row:** 30.30.

### G4d Files dropped on the window

* **State:** not met.
* **Evidence:** the shim does not register for drags, and its event list has no tag for a drop
  (`c/macos/lgtk_appkit.h:23–29`); `docs/safety.md:113`. `onFileDrop` exists for X11 and Windows
  (`LeanGtk/Tree/Node.lean:236`).
* **Need:** dropping a PDF on the window opens it. Both our shells have it (the Tk one not on macOS).
* **Acceptance test:** by hand on macOS from Finder: one PDF; three files of which the second is a PDF; a file named
  `Prüfung 試験.pdf`; a folder; a file with a line break in its name. Seen: the rules of
  `SRC/LEAN/CODE/LeanPdf/Shell/App/Drop.lean` with their status texts, one grant per file in the monitor's log, and
  no end of the program for the refused ones.
* **Fallback:** the Open command.
* **Issue:** [#42](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/42).
* **Row:** 30.31.

### G4e Files opened from Finder and the Dock

* **State:** met at our pin: `Mac.Service.Config.opened`, one message for each file after the first frame. Built in 30.34.
* **Still missing:** if one name of an action is refused (no `file:` URL; `//`, `.` or `..` in it, a line break, a control or
  bidirectional character), all files of the action are, and only `Stats` counts it: the program cannot tell the user
  (`LeanGtk/Backend/Mac/Loop.lean:415`, `Backend/Mac/Files.lean:317, 426`). Nor does a message say how many files belong to the
  action, so the viewer waits 50 ms for the next one.
* **Need:** double click, Open With and a drop on the Dock icon open the document.
* **Acceptance test:** on macOS, install `LeanPdfGtk.app`. Run `open -a LeanPdfGtk FILE` with the app closed, and
  again with a second file while it runs. Seen: each document is shown, with a grant from the system in
  the log; with unsaved marks in the first, the save question comes before the second opens.
* **Fallback:** a path on the command line, and the Open command.
* **Issue:** [#24](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/24).
* **Row:** 30.34.

### G4f Input methods

* **State:** not met.
* **Evidence:** `keyDown:` sends `event.characters` (`c/macos/lgtk_appkit.m:185`, :198); there is no
  `NSTextInputClient`; `docs/safety.md:114–115`. The decoder calls itself "basic key input without an IME"
  (`LeanGtk/Backend/Mac/Event.lean:69`).
* **Need:** notes, text boxes and the find bar in Chinese, Japanese and Korean. Dead keys, too: whether
  `event.characters` composes them was not checked, here or in #43.
* **Acceptance test:** by hand on macOS with the Japanese and Pinyin input methods: type 日本語 and 中文 in a
  note, a text box and the find bar; with the US layout type Option-E, then E. Seen: the unfinished text in the
  field, the candidate window at the caret, Return ends the composition and not the note, the saved
  PDF has the text in `/Contents` (`inspect`), and é.
* **Fallback:** paste.
* **Issue:** [#43](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/43).
* **Row:** 30.32.

### G4g The application menu

* **State:** not met.
* **Evidence:** the shim adds an empty first menu (`c/macos/lgtk_appkit.m:289–291`). A quit from the Dock does
  arrive, as a close request (:777–781).
* **Need:** About, Hide, Hide Others and Quit where a Mac user looks for them. Quit asks about unsaved marks.
* **Acceptance test:** by hand on macOS: open the first menu. Choose About, then Hide with ⌘H, then add a
  note and choose Quit. Seen: our About view; the app hides; the save question; Cancel keeps the window.
* **Fallback:** partly. About and Quit in menus of our own; ⌘Q through the key route. No Hide.
* **Issue:** [#33](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/33).
* **Row:** 30.35.

### G4h Menu shortcuts and an open menu

* **State:** not met.
* **Evidence:** `keyEquivalent` is empty for every item (`c/macos/lgtk_appkit.m:297`, :303), on purpose
  (`LeanGtk/Backend/Mac/Menu.lean:16–17`). The checked menu keeps the shortcut as text in a field `hint`
  (`LeanGtk/Backend/Mac/Menu.lean:31`), but the item that the shim gets has a title, a tag and an enabled flag only
  (`c/macos/lgtk_appkit.h:54`). The text would read `Meta+O`, not ⌘O (`LeanGtk/Widgets/Menu.lean:38–40`). The backend publishes the menu again with every frame
  (`LeanGtk/Backend/Mac/Backend.lean:92–96`), which closes an open menu, as PR #36 found. PR #37: a shortcut sent by another program
  ends the program.
* **Need:** a menu that shows ⌘O and ⌘S at the right, as every Mac app does. A menu that stays open while a
  page arrives. No end of the program through a foreign key event.
* **Acceptance test:** by hand on macOS: open the File menu while pages of FILE are still being rendered.
  Seen: it stays open for 5 s, and shows ⌘O beside Open. Press ⌘O. Seen: one open panel, not two.
  Then `osascript -e 'tell application "System Events" to keystroke "g" using {command down, option down}'`. Seen: the go-to
  field; the program runs on.
* **Fallback:** the shortcuts themselves work, through the key events and `Shortcut.routeEvent`. Our item titles
  can carry the key as text. For an open menu and foreign keys: none.
* **Issue:** key equivalents: **none** (#33 mentions only ⌘Q and ⌘H). The rest: [PR #36](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/36), [PR #37](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/37), both in #38.
* **Row:** 30.16.

### G4i System file dialogs

* **State:** partly. macOS and Windows have native dialogs in the loop, if the program gives a message for
  the answer (`LeanGtk/Backend/Mac/Loop.lean:258–263`, `LeanGtk/Backend/Win/Loop.lean:807–811`).
* **Evidence:** a choice in the macOS menu gives no activation (`LeanGtk/Backend/Mac/Backend.lean:163`), and a dialog
  needs one, so File → Open cannot open the panel. The request has an id, a mode and a title only
  (`LeanGtk/App/Cmd.lean:36–44`): no type filter. X11 declines the command (`LeanGtk/Backend/X11/Host.lean:198`).
* **Need:** Open and Save As from the menu, the toolbar and the keys, with the system's dialog and PDF files
  first. On Linux the path of a grant must be the one the user confirmed (`chooser_grant_is_selection`).
* **Acceptance test:** on macOS (by hand) and Windows: Open from the menu, the toolbar and the key. Seen: the
  system's dialog three times, only PDF files selectable; the chosen file opens with one grant in the log. Cancel
  changes nothing. On Linux with a desktop portal: the same with the desktop's dialog; without a portal: the
  in-window chooser.
* **Fallback:** macOS: ⌘O and the toolbar button carry an activation and open the panel; from the menu the
  in-window `FileChooser` opens (`LeanGtk/App/Fs.lean:111`), fed by our own `listDir`. X11: the chooser always.
* **Issue:** [#26](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/26). It does not ask for a suggested file name, see [N4](#not-in-g1g10).
* **Row:** 30.37.

## G5 Gestures

### G5a Pinch

* **State:** not met on any system.
* **Evidence:** `RawEvent` has pointer, scroll, key, text and window events only
  (`LeanGtk/Event/Input.lean:87–98`). The shim has no `magnifyWithEvent:`.
* **Need:** two fingers zoom the page about the pointer, as in the Swift app.
* **Acceptance test:** (1) `GuiTests`: recorded events began, changed ×10, ended through the macOS decoder and the
  program. Seen: the zoom is the product of the changes, inside 25–800 %; the page point under the pointer stays
  within one pixel; a cancelled gesture leaves a valid state. (2) By hand on a Mac trackpad with FILE.
* **Fallback:** keys, buttons and the zoom menu. Ctrl+wheel only about the centre, see [N1](#not-in-g1g10).
* **Issue:** [#45](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/45).
* **Row:** 30.33.

### G5b Fine scrolling on two axes

* **State:** met by reading on macOS (`c/macos/lgtk_appkit.m:157–160`, `LeanGtk/Backend/Mac/Event.lean:139`) and
  Windows (`docs/windows.md`, "Wheel"). Not met on X11.
* **Evidence:** the X11 wheel is buttons 4 to 7 with fixed steps of 48 units, one axis per event
  (`LeanGtk/Backend/X11/Translate.lean:92–99`), never `precise`.
* **Need:** a trackpad moves the page by the distance of the fingers, also diagonally (Phase 28).
* **Acceptance test:** macOS and Windows, by hand: a slow diagonal swipe over FILE at 300 %. Seen: both axes move
  together, by less than 48 units per event. X11: a real touchpad on a desktop with XInput 2; under Xvfb,
  recorded events.
* **Fallback:** on X11 steps of 48 units with an animated offset. Diagonal movement becomes a sequence of
  steps on both axes.
* **Issue:** none for X11. #45 speaks of XInput 2.4 for pinching only.
* **Row:** 30.11; the difference account lists it.

## G6 The page canvas

### G6a The scale of the window

* **State:** met by `Sub.scale` since the pin `9ee19493` (30.29). Acceptance test (1) passes, and a change of the scale
  in a real X11 window too; (2), by hand on macOS and Windows, is open.
* **Evidence (at the older pin `55d37cb`):** `TiledCanvas.Layout.scale` must be the window's scale and is 1 by default
  (`LeanGtk/Widgets/TiledCanvas.lean:33–34`). `WindowEvent.resized` has a logical size
  (`LeanGtk/Event/Input.lean:80–81`), and `Sub` has no case for a scale (`LeanGtk/App/Sub.lean:30–47`). lean-gtk
  measured the result at scale 2: the page covers 195×244 device pixels instead of 390×488
  (`docs/migration/safe-pdf.md`, "The scale of the screen").
* **Need:** the worker renders each page and tile at its exact size in device pixels, so the scale must be in
  the model.
* **Acceptance test:** (1) `GuiTests` on the headless backend at scale 1, 3/2 and 2, with no scale set by hand: page 1
  covers the same logical rectangle each time, the requested pixel sizes are 1, 3/2 and 2 times the first, and
  a change while running asks for new pages. (2) By hand on macOS and Windows: move the window between
  two monitors of different scale. Seen: sharp text on both, same size on the desk.
* **Fallback:** yes.
  * X11: `Driver.Config.scale` (`LeanGtk/Backend/X11/Loop.lean:33`), which `XHost.connect` reads
    (`LeanGtk/Backend/X11/Host.lean:314`), and the same value for the canvas. The window no longer follows its monitor.
  * macOS and Windows, *host route*: the geometry record carries the scale (`c/macos/lgtk_appkit.h:34–35`;
    `docs/windows.md`, "Event record", `dpi`), and it passes through our own `next` before the loop gets it. Our host
    can keep the last value, and the program can ask for it with an application effect, from `init` and after
    every `WindowEvent.resized`. After a change one frame is drawn with the old value. This would give macOS a
    fallback, which lean-gtk's own documentation says does not exist for users of `Driver.Mac.run`.
* **Issue:** [#44](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/44).
* **Rows:** 30.9 and 30.11 with the fallback, 30.29.

### G6b Pointer shapes

* **State:** met since the pin `9ee19493` (30.36). Acceptance tests (1) and (2) pass; (3), by hand on macOS and Windows, is
  open. The target of a link in the status line still needs N2.
* **Evidence (at the older pin `55d37cb`):** `LeanGtk/Backend/X11/Cursor.lean` has shapes and requests, but no backend or driver uses it, only a test. The Win32
  shim sets the arrow for its window class (`c/win/lgtk_win.c:780`); the AppKit shim sets nothing.
  `docs/safety.md:116`.
* **Need:** I-beam over text, hand over links and marks, crosshair for drawing (`Toolbar.cursorFor`; table in
  `SRC/DOC/viewer.md`, "Select-text tool and cursors"). The shape depends on what is drawn under the pointer
  within one page view, so a function of the position suits us better than one shape per view. #31 names both.
* **Acceptance test:** (1) `GuiTests`: move the pointer over text, link, mark and margin with each tool; the shape asked
  for equals `Toolbar.cursorFor`. (2) X11: read the cursor back with XFixes in `gui-smoke.sh`. (3) By hand on macOS and Windows.
* **Fallback:** none for the shape. A link can be a view of its own with `onHover`, and show its target in
  the status line.
* **Issue:** [#31](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/31).
* **Row:** 30.36.

### G6c Page canvas, scrollbars, divider

* **State:** partly. The parts to build them are there.
* **Evidence:** `TiledCanvas` shows one page (`LeanGtk/Widgets/TiledCanvas.lean:22–25`). `Scrollbar` is vertical
  (`LeanGtk/Widgets/Scrollbar.lean:6`). `NavigationSplitView` takes a fixed width and has no divider to drag
  (`LeanGtk/Widgets/SplitView.lean:46–59`).
* **Need:** continuous and facing layouts, scrollbars on both axes, a sidebar with a width that the user drags.
* **Acceptance test:** `GuiTests` headless with FILE: in each of the four layouts the visible pages are where
  `Shell/App/View.lean` puts them; dragging each scrollbar to its end shows the last page or the right edge;
  dragging the divider by 100 units makes the sidebar 100 units wider and lays out the pages again.
* **Fallback:** full, and planned. `View.lean` computes the layouts. A custom view has `draw` and `onAdjust`
  (`LeanGtk/Tree/Node.lean:161`, :240) and `DragGesture` gives the displacement of a drag (:208–212). What cannot be
  composed is reported by 30.11 and 30.13 and added here.
* **Issue:** none, on purpose.
* **Rows:** 30.11, 30.13.

### G6d Check marks, radio groups and submenus

* **State:** not met, in the drawn menu and in the native one.
* **Evidence:** `Menu.Item` has a key, title, message, enabled flag and shortcut (`LeanGtk/Widgets/Menu.lean:14–24`);
  the native item a title, tag and enabled flag (`c/macos/lgtk_appkit.h:54`).
* **Need:** the scroll and spread modes are radio groups; Sidebar, Highlight tool and Show all highlights are
  check items; Highlight colour is a submenu (`SRC/DOC/viewer.md`, "Menubar (9.1)").
* **Acceptance test:** `GuiTests`: open the View menu after choosing Odd Spreads. Seen: exactly one entry of each group
  is marked, and the accessibility tree says so. By hand on macOS: real check marks in the native menu.
* **Fallback:** a mark (✓) in the title, and the five colours as five entries. A screen reader reads the mark as text.
  Check first that the embedded font has the character.
* **Issue:** none.
* **Row:** 30.13.

## G7 Text in the interface

This is about outline titles, file names, notes and fields. Page content is not affected: our worker renders it.
Default of P0 (e): differences are listed and do not hold the build back.

### G7a Fonts

* **State:** partly.
* **Evidence:** six embedded faces of Inter and JetBrains Mono (`LeanGtk/Text/FontAsset.lean:9–18`). No system
  font search. One granted folder on Linux and Windows; on macOS the driver refuses it (`docs/safety.md:480–481`,
  `c/macos/lgtk_posix.c:63–67`). Only `.ttf` files (`LeanGtk/Tree/FontDiscovery.lean:32`), at most 256 entries
  (:68). Fonts with CFF outlines and TrueType collections are refused (`LeanGtk/Text/Font/Sfnt.lean:258–259`).
* **Need:** titles and file names in Greek, Cyrillic, Chinese, Japanese, Korean, Arabic, Hebrew and Devanagari show
  letters, not boxes. Tk and AppKit draw them today.
* **Acceptance test:** the test set of 30.18: one PDF with outline titles in the eight scripts, opened on each system
  with its usual fonts. Seen: no missing-glyph box in the outline panel, the title of the find result and the note popup;
  `GuiTests` checks that no glyph is number 0.
* **Fallback:** partly. `FontDirectory.catalog` and `install` are pure (`LeanGtk/Tree/FontDiscovery.lean:75`, :92) and
  take names and bytes. The X11 record has a field `startupFonts` (`LeanGtk/Backend/X11/Host.lean:37`); on macOS and
  Windows the fonts are in the configuration that we build. So our monitored font read can supply them on all
  three systems, macOS included. Two limits remain: many system fonts for Chinese, Japanese and Korean are
  `.ttc` or CFF files and are refused; and `SRC/LEAN/CODE/LeanPdf/Shell/Fonts/Search.lean` searches
  only substitutes for the 14 standard fonts, so 30.18 must add the search for other scripts.
* **Issue:** none.
* **Row:** 30.18.

### G7b Shaping

* **State:** not met.
* **Evidence:** bidirectional text is there; shaping is for left-to-right text
  (`LeanGtk/Text/Shape2.lean:6`), and complex scripts are "Tier 2 (after 1.0, not scheduled)" (`Plan.md:66`).
* **Need:** joined Arabic letters; Devanagari in the right order.
* **Acceptance test:** the outline titles العربية and हिन्दी from the test set of G7a, by a reader of the script or
  against a picture made by the Tk viewer with the same font.
* **Fallback:** none.
* **Issue:** none.
* **Row:** 30.18.

### G7c Input methods on X11 and Windows

* **State:** partly.
* **Evidence:** X11: IBus, single-line fields only (`LeanGtk/Backend/IBus/Adapter.lean:32`,
  `docs/safety.md:114–115`), and not together with screen readers or portals (N3). Windows: IMM32 in the loop
  (`LeanGtk/Backend/Win/Loop.lean:814–815`), never tested with Chinese or Japanese (`docs/safety.md:97–98`).
  macOS: G4f. Wayland: none.
* **Need:** the note editor and text boxes have several lines, and on X11 they are the ones that miss it.
* **Acceptance test:** Linux with IBus and the Pinyin engine, Windows with Microsoft Pinyin, by hand: type 中文 in the
  find bar and in a note of three lines. Seen: the unfinished text, then the text once; Return ends the
  composition only. In CI on Linux: a scripted IBus peer, as lean-gtk's `scripts/ibus-peer.py`.
* **Fallback:** paste.
* **Issue:** none for several lines on X11.
* **Row:** 30.18.

A related limit: text that wraps in a stack is cut to one line unless it has a frame with a width and a height
(`docs/safety.md:63–66`). It concerns our warnings and the External link dialog. Fallback: give the frame.

## G8 Native Wayland

* **State:** not met.
* **Evidence:** clipboard, dialogs, links and notifications are declined (`LeanGtk/Backend/Wayland/Loop.lean:200–204`).
  Input methods are missing (`docs/safety.md:115`). The driver ran against `weston` without a screen, not in a daily
  desktop (`docs/safety.md:139–140`).
* **Need:** none in this phase. D30 (10): Linux means X11, also inside a Wayland session.
* **Acceptance test:** for the fallback, by hand on a GNOME or KDE Wayland session with XWayland: open FILE, copy text
  into a native Wayland editor, drop a PDF from the file manager, and look at the text at scale 2. Seen: copy
  and drop work; the text is sharp, or the difference account says it is not. The requirement itself would be tested with
  the same steps and `DISPLAY` unset.
* **Fallback:** full: XWayland. A desktop without XWayland keeps the Tk viewer's limits, as Tk needs X11 too.
* **Issue:** none. We do not ask for it now ([#40](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/40) says the Wayland loop is not needed for LeanPDF).
* **Row:** none. 30.26 hands it on.

## G9 Building as our dependency

### G9a Beside our `Tests.*` modules

* **State:** met (30.27, pin `e7e51ab5`).
* **Evidence:** with `libraryOnly` set to `"true"` lean-gtk's `lakefile.lean` leaves out its library `Tests` and everything that
  needs it. Before, both had a library that takes every module below `Tests`, and the names clashed (#39).
* **Need:** `lake build tests` of this repository must go on working with lean-gtk as a dependency.
* **Acceptance test:** in a clean clone with the `require` and `libraryOnly` set:
  `lake build && lake build tests fuzz && lake exe tests`, then `lake build viewer-gtk`. Seen: all pass; no
  file of lean-gtk's `Tests/` is compiled; `viewer`, `worker` and `inspect` are byte for byte as before.
* **Fallback:** none needed. Until 30.27 the `require` stood behind a build option of ours.
* **Issue:** [#39](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/39).
* **Rows:** 30.6, 30.27.

### G9b macOS link without sound

* **State:** not met by lean-gtk's script.
* **Evidence:** `scripts/macos-lean.sh --driver` always adds the sound shim and AudioToolbox (lines 103–105 and
  113–117), and it compiles one file only (`docs/safety.md:133–134`).
* **Need:** the viewer has no sound code and no sound library, by guard (D30 (6)).
* **Acceptance test:** build `LeanPdfGtk.app`; run `python3 -I SRC/TOOLS/capability-scan.py` on its binary and `otool -L`.
  Seen: no AudioToolbox and no symbol `lgtk_audio_*`; the program opens a window.
* **Fallback:** full: our own recipe in `SRC/NATIVE/macos/gtk/` with `c/macos/lgtk_appkit.m` and
  `lgtk_appkit_lean.c`.
* **Issue:** none. We do not ask for it.
* **Row:** 30.16.

### G9c Transport primitives

* **State:** not met.
* **Evidence:** the foreign functions are `private` in `LeanGtk/Driver/Posix.lean:10–17`,
  `LeanGtk/Driver/Mac.lean:5–18` and `LeanGtk/Driver/Win.lean:10–28`.
* **Need:** a host that fills the `Ops` records needs the same C functions.
* **Acceptance test:** a script compares name and Lean type of every `@[extern "lgtk_…"]` in our
  `Shell/Run/Display*.lean` with lean-gtk's `Driver/` at the pin. Seen: equal; a planted wrong type fails. It runs at
  every move of the pin.
* **Fallback:** full: our own declarations on the same symbols, with that check.
* **Issue:** none. Public declarations in a small module of their own would remove the check.
* **Rows:** 30.8, 30.16, 30.17.

## G10 Packaging

* **State:** Windows partly, macOS and Linux not met.
* **Evidence:** `scripts/win-program.py:1–11` gives a copy of an executable an icon, a name, a version and a manifest. It is not signed,
  and there is no installer. There is no recipe for an `.app`: PR #35 makes the start from a bundle work and builds a
  small one inside its smoke test, no more. `docs/migration/safe-pdf.md` says packages: "None".
* **Need:** the bundles of 30.22 for three systems.
* **Acceptance test:** the checks of 30.22: each bundle unpacks on a clean machine and opens FILE; no Tcl or Tk inside;
  on Linux `readelf -d` shows no X, font or sound library; on macOS both apps run side by side; on Windows
  Explorer shows our icon and name, and the program opens no console.
* **Fallback:** full: our packaging scripts exist for the other two shells (`SRC/TOOLS/packaging/`). On Windows
  `win-program.py` can be used, or our resource file.
* **Issue:** none. We do not ask for it.
* **Rows:** 30.16, 30.17, 30.22.

## Not in G1–G10

Needs found by comparing `SRC/DOC/viewer.md` and `SRC/DOC/macos-design.md` with the widgets and backends at the
pin. None has an issue, unless one is named. The most important first.

| | Need | At the pin | Way round |
|---|---|---|---|
| N1 | **Zoom about the pointer with Ctrl or ⌘ and the wheel** (rows 30.11 and 30.33 both assume the pointer) | `ScrollEvent` has the position and the modifiers (`LeanGtk/Event/Input.lean:42–53`), but a view gets only `Adjustment.wheel delta` (`LeanGtk/Event/Dispatch.lean:84`, `LeanGtk/Tree/Node.lean:203`), and no subscription passes scroll events on (`LeanGtk/App/Route.lean:341–347`) | Follow Ctrl with `Sub.rawKeys` and zoom about the centre of the window. Host route on macOS and Windows: our `next` sees the scroll record. On X11 none short of decoding the wire a second time |
| N2 | **Where the pointer is while no button is down**: target of a link in the status line, pointer shape | `onHover` says in or out (`LeanGtk/Tree/Node.lean:237`); no message for a move | One small view per link with `onHover`. #31 would cover the shape |
| N3 | **Input methods, screen readers and links at once on X11** | One desktop connection: `Channel` is display, desktop or IBus (`LeanGtk/Backend/X11/Host.lean:62–66`, `docs/safety.md:117`) | Links through our own `Op`. Input methods or screen readers, not both |
| N4 | **A suggested file name and folder in Save As**, attachment save and XFDF export | `DialogRequest` has none (`LeanGtk/App/Cmd.lean:36–44`); both shims set only the title (`c/macos/lgtk_appkit.m:447`, `c/win/lgtk_win.c:995–996`). #26 does not name it | None in the native dialogs. The in-window chooser takes a name as input (`LeanGtk/Widgets/FileChooser.lean:46`) and starts in a folder of our choice (`LeanGtk/App/Fs.lean:111`) |
| N5 | **Fields and the note editor**: Enter in the page field and find bar; undo the page field when it loses the focus; Return saves a note, Ctrl+Return makes a line | `TextField` has no handler for Enter (`docs/safety.md:132`), no handler reports the focus (`LeanGtk/Tree/Node.lean:232–246`), Return in the editor always inserts a line, and nothing with Ctrl (`LeanGtk/Event/EditorInput.lean:123`). A field in a stack is as wide as its text (`docs/safety.md:70–71`) | Enter through `Sub.rawKeys` or `Sub.activated`, as lean-gtk's sample does. For notes (30.12b) the program takes the line back out. It does not know the caret, because `TextEditor.editable` reports the text only: so Ctrl+Return works after typing, and after an arrow key or a click it says to press Shift+Return. A key handler before the editor, or the selection in `onChange`, would settle it |
| N6 | **Resize and place the window**: `/FitWindow`, `/CenterWindow` | A program cannot resize its window (`docs/safety.md:116`); `initial` counts only at the start (`LeanGtk/App/Scene.lean:29–31`) | Ignore both settings and say so. [PR #30](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/30) tells the free room on macOS and Windows, no more |
| N7 | **The identity line in full screen names the file and its path** | The protected strip shows the application's name only (`LeanGtk/Widgets/WindowChrome.lean:30–31`) | A line of our own below the strip, without the strip's theorem |
| N8 | **Icon and class of the X11 window** | No setting (`LeanGtk/Backend/X11/Loop.lean:20–56`) | [PR #29](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/29); it changes `X11/Host.lean`, so it reaches us too |
| N9 | **The pointer refuses a drop that would open nothing** | On Windows it shows a permitted drop everywhere (`docs/safety.md:94–95`) | The status line says why. Same as the Tk viewer |
| N15 | *Met since the pin `594e7174`.* **X11: a peer that has gone must not end the program** (found 2026-12-27) | A program sends `ConvertSelection` for the clipboard and closes its display: `viewer-gtk` ends with "X11 protocol error: server error at sequence 80, opcode 18" (ChangeProperty), 3 of 3 runs. A drag source that closes after `XdndDrop`: opcode 25 (SendEvent), 5 of 13 runs. The rule is written down in `SelectionWire.lean` and `XdndPeer.lean` ("every connection error is terminal") | None for the clipboard; the viewer takes no drops until 30.14b. Need: `BadWindow` for a request that only answers a foreign window ends that transfer, not the client. Filed: [lean-gtk #47](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/47) |
| N17 | *Met since the pin `e85bc076`* ([#49](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/49)). **Copy, cut and paste in a live field** (found by 30.15a) | `Spec/Security/FieldClipboard.lean` and `FieldPaste.lean`: the field does them at the key, and the program hears only of the new text. Shown by `gui.text.clipboard` (30.40) | — |
| N18 | *Met since the pin `e85bc076`* ([#48](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/48)). **AltGr on X11** (found by 30.18) | Shown by `gui.text.altgr` (30.39) | — |

Checked, and no requirement:

* **Several documents or windows.** macOS and Windows allow one window. Neither of our shells shows more than one
  document; About, questions and the files-touched list can be sheets or popovers. Tabs (issue #13 here) would need
  more, and [#32](https://github.com/Beneficial-AI-Foundation/lean-gtk/issues/32) with them.
* **Selecting beyond the edge of the view.** The point of a captured drag can lie outside the frame
  (`LeanGtk/Tree/Node.lean:198–203`). Scrolling meanwhile is a timer of ours.
* **Tooltips.** `onHover`, `Cmd.after` and `Layer.tooltip` (`LeanGtk/Widgets/Layer.lean:25`), text only.
* **Notes with several lines.** `TextEditor.editable` (`LeanGtk/Widgets/TextEditor.lean:198`), apart from N5 and G7c.
* **A password field.** `SecureField` exists (`LeanGtk/Widgets/SecureField.lean:18`). Neither of our shells asks for a
  password today; both open encrypted files with the empty one.
* **Thumbnails of different heights.** Rows of a lazy list have one height (`LeanGtk/Widgets/Lazy.lean:4`). Centre them,
  or draw the list as a custom view.
* **X11 without `~/.Xauthority`** ([PR #28](https://github.com/Beneficial-AI-Foundation/lean-gtk/pull/28)). The cookie is read by our own `credentials`
  (`LeanGtk/Backend/X11/Host.lean:36`), and the pull request changes only the driver's version of it, so this is ours to do right.
* **Printing** is out of scope; neither shell has it.

## When the pin moves

Read this document again against the new commit: the state column, the line numbers, and the fields of the three `Ops`
records. Run the acceptance test of every requirement that the new commit claims to meet, and write the result and the
commit here before the ledger row is set to `todo`.

**N10: a tap without details** (found by 30.4). `onTap` of a view takes one message (`LeanGtk/View/Modifiers.lean:89`): no
position, button, click count or modifier keys. Selecting a word or a line, the context menu, placing a note and
Shift+click need them. Way round, not tried: `Sub.activated` or our own `next` (30.12). No issue.

**N11: a frame when both shared blocks are busy** (found by 30.9). lean-gtk then sends the whole frame through the socket
(`Backend/X11/Shm.lean`, `Share.plan`), 32 MiB at scale 2, which is slower still, so a server that is behind falls further behind. Waiting for
a block, or merging the frames, would avoid it. Way round, in use: at most one scroll step per 8 ms (`Gui.stepNs`). No issue.

**N12: opaque pixels and small loops** (found by 30.11 and 30.13). `Surface.clampTo` (`Graphics/Surface.lean:355`) lacks `@[inline]` and
is called for each colour of each pixel, opaque ones too: 47 % of the samples while scrolling at 800 % and scale 2, 24 to 44 % at the
usual zoom. A path with a transform is computed pixel by pixel (`Tree/Fast/Spans.lean:276`), and every frame shapes and paints all text
again (`App/Snapshot.lean:85`); we keep texts and icons as images (`Gui/Stills.lean`). The gates hold without it.

**N13: the clipboard in `STRING`** (found by 30.12a). On X11 lean-gtk offers a copied text only as `UTF8_STRING`. Programs that ask for
`STRING` get nothing; the Tk viewer serves both.

**N14: multiply when drawing** (found by 30.12b). A highlight multiplies the page's colours; every paint of lean-gtk
covers what is below by its opacity (`LeanGtk/Graphics/Denote.lean:99`). Built instead: the page's pixels under each
highlight are multiplied once and drawn as images over the page (`Gui/Edit/Sheet.lean`). A wish, not a need.

**N16: the sign on a key while Ctrl is held, on Windows** (30.49, by reading). `ToUnicodeEx` gives no printable text then
(`c/win/lgtk_win.c:208`), and `Backend/Win/Keymap.lean:62` (`plain`) puts back letters and digits only, by the virtual-key code. So
`+` and `-` arrive as `.other` with that code, and the `-` of a French keyboard, on the key 6, as `6`, which nobody can tell from
the 6 of another keyboard. Smallest change: when Ctrl is down and the text is empty or a control character, `types` asks
`ToUnicodeEx` once more with Ctrl cleared in its copy of the state (flag 4 as before), and the text is used if it is one ASCII
sign that is no letter and no digit; `events` commits no text while Ctrl is held, so nothing is typed. Then Ctrl with a key for
digits means the sign on it on a French keyboard (Ctrl and `&`, no more Ctrl and 1), which lean-gtk has to weigh; a field of its
own in `KeyEvent` would leave both. In use meanwhile: five codes in `Gui/Command.lean`, `meant`; for the French `-` nothing. Not filed.

**N19: a view with handlers that does not take the focus** (found by 30.56). Every view with a pointer handler can take the focus
(`LeanGtk/Event/Focus.lean:29`, `App/Route.lean:40`), so a press on a cell of the side bar shows the focus ring there, during Ctrl and drag too.
Smallest change: a modifier that keeps a view out of the focus order. A wish. Not filed.
