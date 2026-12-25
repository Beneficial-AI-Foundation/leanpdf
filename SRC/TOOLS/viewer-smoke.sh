#!/usr/bin/env bash
# Smoke test of the native viewer (tasks 8.2a–8.2d, 9.1–9.4, 9.5c, 9.5g, 9.6–9.9, 9.11, 9.r1, 9.r2, 9.r3, 9.r4, 9.r6, 9.r8, 9.r9, 9.r10, 9.r11b, 9.r12, 16.4; SRC/DOC/viewer.md). Run from the repo root.
#   SRC/TOOLS/viewer-smoke.sh [--no-build]
#
# Builds `viewer` and its test executable `viewer-test` (task 17.4a; needs Tcl/Tk 9.0 development
# files), then runs `viewer-test` (the viewer plus the smoke drivers) headless in smoke
# mode (LEANPDF_VIEWER_SMOKE=DIR) on
#   1. a generated two-page PDF (SRC/TOOLS/viewer-smoke-pdf.py), shown at fit page (`f`; the
#      viewer opens in Automatic Zoom): page 1 must contain non-white
#      pixels, the viewer must reach page 2 through a Tk key event (from the prefetch cache),
#      and page 2 (/Rotate 90) must come out landscape; then, driven by key events: 100 %,
#      zoom in (125 %), zoom out twice (75 %), rotate (sizes and non-white pixel counts must
#      scale/swap accordingly); at 200 % the zoom must keep the window centre on the page
#      centre (C2 anchoring), Down/Next must scroll within the page, repeated Next must reach
#      page 2 and Prior at its top the bottom of page 1;
#   1d. a generated two-page text PDF (LEANPDF_VIEWER_SMOKE_MODE=text): select all + copy
#      gives the page text, double click a word, drag a range, search across pages (8.2c);
#   1e. a generated three-page PDF with page labels, an outline, an internal and a URI link
#      (LEANPDF_VIEWER_SMOKE_MODE=nav): outline clicks, link hover/click, back/forward, the
#      URI confirmation dialog and clipboard, Ctrl+G with labels, F9 (8.2d);
#   1f. the same PDF through the menubar (LEANPDF_VIEWER_SMOKE_MODE=menu): File / Edit / View /
#      Go entries invoked by their .menubar paths, enabled states (9.1); mouse wheel across page
#      boundaries both ways, small deltas, Shift+wheel (9.2);
#   1g. the toolbar and sidebar after PDF.js (LEANPDF_VIEWER_SMOKE_MODE=toolbar) on that PDF and
#      on the two-page one without an outline: page field, arrows, zoom drop-down, overflow
#      menu, tool states (Highlight enabled since 9.4, the others disabled), sidebar shown/hidden
#      with its toggle (also without an outline since 9.r9: thumbnails), disclosure triangles (9.7);
#   1h. highlights and notes on the text PDF (LEANPDF_VIEWER_SMOKE_MODE=marks): highlight,
#      recolour, delete (pixel colours), a note at a point with its popup, marks kept across
#      zoom, rotation and page changes (9.4);
#   1i. the selection bubble and the Highlight pop-over (LEANPDF_VIEWER_SMOKE_MODE=bubble) on the
#      text PDF: bubble highlight, edit bubble recolour via its picker and delete, pop-over
#      swatch, tool-mode highlight on mouse-up, thickness slider, Show all off/on (pixels),
#      comment, Escape and page change dismiss (9.8);
#   1j. saving marks into the PDF (LEANPDF_VIEWER_SMOKE_MODE=save, then =reopen on the saved
#      file): unsaved indicator, Save / Save As / quit and close prompts, saved marks restored
#      and selectable, no duplicates; qpdf --check, original bytes a prefix (cmp -n), mutool
#      shows the highlight (9.5c); Save overwrites the opened file after the first-overwrite
#      question, keeps its mode, refuses a read-only or changed-on-disk file; the
#      unsaved-changes prompt on Quit, Ctrl+W and the close button (Cancel keeps the window,
#      Don't Save leaves the file untouched, Save saves) (9.r2); then (LEANPDF_VIEWER_SMOKE_MODE=edit on a copy of the
#      result) saved marks recoloured, deleted, commented and edited, saved, reopened, and a
#      third revision on top; qpdf --check, prefixes, no duplicate ids, mutool shows the new
#      colour and not the deleted highlight (9.5g); note icons at the end of their text, and
#      those of earlier files (28.8);
#   1j''. XFDF (LEANPDF_VIEWER_SMOKE_MODE=xfdf) on a copy of the text PDF: highlight + comment +
#      note, File → Export annotations… (the comment as <contents> inside the <highlight>),
#      every mark deleted, import brings them back (pixels, texts, status counts), re-import
#      adds nothing, hostile files (SRC/TEST/xfdf/) and broken ones show an error and change
#      nothing (9.11);
#   1j'''. Add text and Draw (LEANPDF_VIEWER_SMOKE_MODE=editors) on a copy of the text PDF: a
#      text box placed, typed, edited (double click), recoloured and resized from the pop-over;
#      two strokes drawn as one drawing; saved and reopened (read back, painted by the
#      renderer); the text box moved by dragging and saved; both deleted and saved; qpdf
#      --check, prefixes, mutool shows the text and the strokes (9.9); a change of the pen
#      leaves every drawing as it was, the next stroke is a new mark (28.3);
#   1k. view modes (LEANPDF_VIEWER_SMOKE_MODE=modes) on a generated three-page text PDF, each mode
#      chosen through the View menu: continuous (three page frames, the wheel scrolls the
#      document and the page field follows 1, 2, 3, a highlight on page 2, a search hit on page
#      3 scrolled into view), continuous facing (pages 1|2 side by side, the highlight drawn),
#      facing (two pages, Next/Previous by two, a wheel notch turns a spread), even spreads
#      (1 alone, then 2|3), back to single page (9.3);
#   1l. Tcl lockdown (LEANPDF_VIEWER_SMOKE_MODE=lockdown): Tk send from another interpreter on
#      the display fails and hostile X resources reach no widget; with LEANPDF_VIEWER_DRIVE=1
#      send works (8.7); the belt: socket, exec and send are gone from the interpreter, open
#      and file stay, and Tk's own file dialog still picks a file on X11 (17.6);
#   29.13b. Tcl's own environment variables: TCL_LIBRARY, TK_LIBRARY, TCLLIBPATH and TCL9_0_TM_PATH
#      point at folders with scripts that would leave a file behind; none runs, the viewer works;
#   1m. non-blocking rendering (LEANPDF_VIEWER_SMOKE_MODE=async) on a PDF with a slow page 1
#      (viewer-smoke-pdf.py --slow): placeholder, a timer runs and zoom/End/Home return at once
#      while it renders, End shows page 2 meanwhile, the old zoom's render is discarded (8.8);
#   1n. the consolidated Phase 9 / M9 run (LEANPDF_VIEWER_SMOKE_MODE=m9, then =m9-reopen) on two
#      generated fixtures and on real papers (LEANPDF_SMOKE_PAPERS, default the git-ignored
#      SRC/TEST/corpus/files/arxiv-1706.03762.pdf when present): menubar, page box, zoom drop-down, the
#      wheel end to end in all four view modes, bubble highlight + note + Add text + Draw, Save ->
#      Close -> reopen (pixels), XFDF export/import round trip, a fresh process on the saved file
#      (free text visible on screen before any click, with and without substitute fonts, 9.r5),
#      qpdf, byte prefix, mutool (9.6);
#   1o. wheel flow (LEANPDF_VIEWER_SMOKE_MODE=wheelflow) on the four-page M9 fixture and the M9
#      papers: a fresh file opens in Vertical Scrolling; bursts of small trackpad and wheel
#      deltas cross page boundaries without stalling, going back or jumping in every view mode
#      (9.r1); every other case runs with LEANPDF_VIEWER_VIEW=single unless it says otherwise;
#   1p. platform keys and the icon (LEANPDF_VIEWER_SMOKE_MODE=keys, as installed and with
#      LEANPDF_VIEWER_PLATFORM=aqua): accelerator labels, Command twins of the Ctrl bindings,
#      ::tk::mac::Quit, the six icon sizes, _NET_WM_ICON when xprop is installed (9.r3);
#   1q. the review of 2026-11-23 (LEANPDF_VIEWER_SMOKE_MODE=r4): the view-mode drop-down next to
#      the page count in sync with the View and » menus, the float bubble's Add comment, no
#      intermediate page position when the outline closes or opens at Page Fit (9.r4);
#   1r. the save dialogs (LEANPDF_VIEWER_SMOKE_MODE=savedlg, as installed and with
#      LEANPDF_VIEWER_PLATFORM=aqua): keyboard of the three-way prompt, Save As… / Export
#      options, extensions, long/odd names, refused targets, a vanished file (9.r6);
#   1s. document open settings (LEANPDF_VIEWER_SMOKE_MODE=opensettings) on generated files:
#      every /PageLayout, /PageMode with an outline, /OpenAction destinations (page 3 at
#      150 %, Fit, a named one), JavaScript/URI open actions ignored, ViewerPreferences
#      (hiding, DisplayDocTitle, R2L, FullScreen, FitWindow/CenterWindow), then a file without
#      settings opens in the defaults again (9.r8);
#   1t. closing a note popup without Save (LEANPDF_VIEWER_SMOKE_MODE=noteclose): Escape in the
#      text widget, Cancel and the window's close button discard a new note (typed or empty),
#      switching to another popup saves typed text, and stored text stays; an empty highlight comment
#      goes, the highlight stays (9.r12);
#   16.4. moving notes and the note editor's modes (LEANPDF_VIEWER_SMOKE_MODE=notemove): read-only
#      on open, double-click edits, Return saves, Ctrl+Return newline, Escape discards, a
#      click-away saves; a drag of the icon moves a note (one undo step), a highlight's comment
#      stays its comment; Save and reopen keep the places; a saved note moves via the preview;
#   1u. the thumbnails panel (LEANPDF_VIEWER_SMOKE_MODE=thumbs) on generated files: view buttons
#      per content, lazy rendering, click / keyboard / highlight following the main view, the
#      image budget, rotation, /PageMode /UseThumbs, the toggle without an outline; and
#      (=thumbperf, reported only) timings and memory on the corpus paper when present (9.r9);
#   1v. attachments panel (LEANPDF_VIEWER_SMOKE_MODE=attach): the panel lists a generated
#      file's attachments (name tree with kids + file attachment annotation) without decoding,
#      Save attachment as... writes exactly the decoded bytes, refused targets, UseAttachments
#      opens the panel, an icon click selects its row, no Attachments button without (9.r10);
#   1w. layers panel (LEANPDF_VIEWER_SMOKE_MODE=layers) on generated files with optional
#      content: /PageMode /UseOC opens it, the tree follows /Order (heading, nesting, locked,
#      groups not in /Order under "Additional Layers"),
#      toggling an OFF group paints its content and makes its word findable, a radio member
#      turns its sibling off, the locked group stays, thumbnails follow, Save keeps the state
#      and leaves /OCProperties alone, reopening restores the defaults, no Layers button
#      without optional content (9.r11b);
#   10.10. highlight fills (LEANPDF_VIEWER_SMOKE_MODE=tint): on Aqua the selection and search hits
#      are translucent photo items over the page (ink visible through, paper tinted, composited
#      from the probed pixels), on X11 the hits are stippled rectangles and the selection photo
#      items; the selection is one band per line, joined lines touching (10.18); drawing times
#      printed;
#   2. a malformed and a non-PDF file: the viewer must exit normally with an error in the
#      status line; a file that cannot open shows a message in the page area and leaves the
#      title at "LeanPDF" (19.7, LIN-4);
#   19.m5. in the same window (1l drive control), open a repaired file, a bad file and a
#      plain file in turn, checking the title, status and page-area error at each step;
#   19.7. a page over a limit (the 1 GiB flate bomb) says so in a plain sentence (LIN-3);
#   22.4. the open file's flags: a repaired file (also one without pages), an encrypted one and
#      a plain one: "(repaired)" / "(encrypted)" in the title, what they mean in the status line;
#   12.5. honest UI for hidden content (LEANPDF_VIEWER_SMOKE_MODE=honest): copy of a `3 Tr`
#      line announces its invisible characters, the trusted identity line in document full
#      screen and with hidden chrome, the revision-retention notice after deleting a saved
#      mark and saving;
#   12.2c. the document worker (LEANPDF_VIEWER_SMOKE_MODE=worker): pages rendered by the worker
#      process, no event blocked while a (test-hook) slow render runs, a stalled render killed
#      after the deadline with the status saying so, a fresh worker for the same document and
#      for the next file, render times in-process vs through the worker; (12.2d) the page text
#      index and links read by the worker equal the in-process ones;
#   29.9. opening through the worker (LEANPDF_VIEWER_SMOKE_MODE=opening): a stalled open ends at the
#      deadline with a message, the window goes on meanwhile, the next file opens (at once when it
#      is opened while the other one stalls); hostile files; what arrives after the document
#      (outline, font warning, attachments); then (=fallback) no worker: the release viewer opens
#      nothing, the development build works in its own process.
#   29.10. saving and previewing through the worker (LEANPDF_VIEWER_SMOKE_MODE=saving, =saving-deaf):
#      stalled saves and previews end at the deadline, the window goes on, the file stays as it was.
#   29.12c. worker starts (LEANPDF_VIEWER_SMOKE_MODE=starts): a worker killed before its first answer is
#      replaced; one that refuses to run is not.
#   29.11. a full page (LEANPDF_VIEWER_SMOKE_MODE=full): a mark that would leave a page with more
#      annotations than readers look at is refused when it is made, and Save takes what was made; two
#      highlights on one text with a comment (29.8d).
#   16.12. deep zoom (LEANPDF_VIEWER_SMOKE_MODE=deepzoom) on the two-page PDF and the corpus
#      paper: at 800 % (and 600 %) the page is tiled, the visible tiles are at full resolution
#      (each equal to the core's region render, the highlight composited per tile), scrolling
#      brings new tiles, two tiled pages in one view stay within the photo pool, 100 % leaves
#      no tile behind (issue #38).
#   29.6. pages and tiles drawn partly (LEANPDF_VIEWER_SMOKE_MODE=stopped): the status text and the
#      note on the canvas when the render work allowance is spent, at 100 % and 800 %.
#   28.18. external links (LEANPDF_VIEWER_SMOKE_MODE=links): the dialog, and what is opened, with a
#      stand-in for the browser (LEANPDF_SMOKE_OPENER); no run opens a real address.
# Uses $DISPLAY when an X server answers there, else `xvfb-run -a`; on macOS the viewer runs
# natively on Tk Aqua (task 10.11, SRC/DOC/viewer.md "Smoke test on macOS"). Ends with a summary of
# the cases passed / skipped / failed. Exit 0 on success.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"   # SRC/TOOLS -> the repository root
cd "$repo"

if [ "${1:-}" != "--no-build" ]; then
  # Task 12.2c: the viewer renders through the `worker` executable next to it. Task 17.4a: the
  # smoke steps and the drive hook live in `viewer-test`; the shipped `viewer` is checked from
  # outside (case 17.4a).
  lake build viewer viewer-dev viewer-test worker
fi
# Every case drives the window through the smoke steps: `viewer-test`. `$shipped` is the
# shipped `viewer` (case 17.4a: no test hook in it).
viewer="$repo/.lake/build/bin/viewer-test"
shipped="$repo/.lake/build/bin/viewer"
[ -x "$repo/.lake/build/bin/worker" ] || { echo "viewer-smoke: no worker executable: the viewer opens nothing without it (task 29.9)" >&2; exit 1; }
[ -x "$viewer" ] || { echo "viewer-smoke: $viewer not built" >&2; exit 1; }
[ -x "$shipped" ] || { echo "viewer-smoke: $shipped not built" >&2; exit 1; }

# Pick the platform (task 10.11): on macOS (Darwin) the viewer runs natively on Tk Aqua, its
# window shown on screen, with no X server; everywhere else the X logic below is unchanged.
# `wrap=(env)` keeps "${wrap[@]}" non-empty for bash 3.2 (/bin/bash on macOS) under set -u.
platform=x11
if [ "$(uname -s)" = Darwin ]; then platform=aqua; fi

# Per-case results for the summary at the end. case_begin NAME starts a case (the global
# `fail` flag is saved and cleared), case_end records it as passed or failed and merges the
# flag back; skip_case NAME REASON records a case (or a variant of one) that cannot run on
# this platform. A failure outside any case is reported as such.
cases_pass=(); cases_fail=(); cases_skip=()
cur_case=""; fail_saved=0
# Tcl errors (task 10.20): `run_viewer` appends every `Tcl error` line the viewer prints on
# stdout or stderr to $tcl_log; a case fails when it added any (the lines are printed).
tcl_log=""; tcl_seen=0
tcl_count() { if [ -f "$tcl_log" ]; then wc -l < "$tcl_log" | tr -d ' '; else echo 0; fi; }
case_begin() {
  if [ -n "$cur_case" ]; then case_end; fi
  cur_case="$1"; fail_saved="$fail"; fail=0; tcl_seen="$(tcl_count)"
}
case_end() {
  [ -n "$cur_case" ] || return 0
  if [ "$(tcl_count)" -gt "$tcl_seen" ]; then
    echo "FAIL: $cur_case: the viewer printed Tcl errors:" >&2
    tail -n +"$((tcl_seen + 1))" "$tcl_log" | sed 's/^/  /' >&2
    fail=1
  fi
  if [ "$fail" = 0 ]; then cases_pass+=("$cur_case"); else cases_fail+=("$cur_case"); fi
  if [ "$fail_saved" != 0 ]; then fail=1; fi
  cur_case=""; fail_saved=0
}
skip_case() {
  echo "viewer-smoke: SKIP ($platform): $1 — $2"
  cases_skip+=("$1 — $2")
}
# known_bug NAME REASON (macOS only): the case NAME is expected to fail there because of a
# real viewer bug (not a test-environment difference); its checks still run and fail, and the
# summary names the bug next to the failure.
known_bugs=()
known_bug() {
  if [ "$platform" = aqua ]; then known_bugs+=("$1|$2"); fi
}

# Pick a display.
wrap=()
if [ "$platform" = aqua ]; then
  wrap=(env)
  echo "viewer-smoke: using Tk Aqua (macOS; the viewer window appears on screen)"
  # A locked screen (front application loginwindow) gives no app the keyboard focus or full
  # screen: the focus-dependent cases (1q, 1r, 1s, 1t) then fail.
  if [ "${LEANPDF_SMOKE_FOREGROUND:-}" = 1 ] && command -v lsappinfo >/dev/null 2>&1 \
      && lsappinfo info -only name "$(lsappinfo front)" 2>/dev/null | grep -q loginwindow; then
    echo "viewer-smoke: WARNING (aqua): the screen is locked; focus-dependent cases will fail" >&2
  fi
elif [ -n "${DISPLAY:-}" ] && { command -v xdpyinfo >/dev/null 2>&1 && xdpyinfo >/dev/null 2>&1 \
    || [ -S "/tmp/.X11-unix/X${DISPLAY#*:}" ]; }; then
  echo "viewer-smoke: using DISPLAY=$DISPLAY"
elif command -v xvfb-run >/dev/null 2>&1; then
  wrap=(xvfb-run -a -s "-screen 0 1280x1024x24")
  echo "viewer-smoke: using xvfb-run"
else
  echo "viewer-smoke: no X display and no xvfb-run" >&2
  exit 1
fi

# File size and permission bits (GNU stat on Linux, BSD stat on macOS); cmp_prefix A B:
# A's bytes are a prefix of B (BSD `cmp -n` reports EOF when A ends at the limit).
if [ "$platform" = aqua ]; then
  file_size() { stat -f %z "$1"; }
  file_mode() { stat -f %Lp "$1"; }
  cmp_prefix() { head -c "$(file_size "$1")" "$2" | cmp - "$1"; }
else
  file_size() { stat -c %s "$1"; }
  file_mode() { stat -c %a "$1"; }
  cmp_prefix() { cmp -n "$(file_size "$1")" "$1" "$2"; }
fi

# Background mode (task 10.11, the macOS default): the shim (SRC/NATIVE/c/tk_shim.c) makes a smoke run
# never activate and keeps its windows invisible and off screen, so the user can keep working
# (since 10.16 it also blocks Tk's own activation requests and native full screen;
# LEANPDF_SMOKE_TRACE_ACTIVATION=1 logs each blocked call).
# With no active application Tk has no keyboard focus: checks that read the focus are relaxed
# (the focus part is dropped) and 1q is skipped. LEANPDF_SMOKE_FOREGROUND=1 runs the old
# foreground mode (windows on screen, the app activated: leave the machine alone meanwhile).
LEANPDF_SMOKE_BG=0
if [ "$platform" = aqua ] && [ "${LEANPDF_SMOKE_FOREGROUND:-}" != 1 ]; then
  LEANPDF_SMOKE_BG=1
  echo "viewer-smoke: background mode (windows hidden, never activated; LEANPDF_SMOKE_FOREGROUND=1 for the foreground run)"
fi
export LEANPDF_SMOKE_BG

# Time scale (tasks 13.c5, 29.15): LEANPDF_TIME_SCALE, a whole number, 1 unless set. It multiplies the
# worker's deadlines, the run timeouts and the bounds on elapsed time, for a slower build of the same
# program (SRC/TOOLS/sanitize.sh). The bounds on how long the window may stand still are not scaled.
tscale="${LEANPDF_TIME_SCALE:-1}"
case "$tscale" in
  ''|*[!0-9]*|0) echo "viewer-smoke: LEANPDF_TIME_SCALE must be a whole number above 0, not '$tscale'" >&2; exit 2 ;;
esac
export LEANPDF_TIME_SCALE="$tscale"   # the python checks below read it
if [ "$tscale" != 1 ]; then
  export LEANPDF_WORKER_DEADLINE_MS=$((20000 * tscale))   # `Viewer.workerDeadlineMs`
  echo "viewer-smoke: time scale $tscale"
fi

work="$(mktemp -d)"
tcl_log="$work/tcl-errors.log"
# Task 17.4b: every `viewer-test` run appends its capability monitor's refusal count and a
# forged-grant check here (`Viewer.Smoke.refusalReport`); case "17.4b zero refusals" checks it.
export LEANPDF_SMOKE_REFUSALS="$work/refusals.log"
if [ -n "${LEANPDF_SMOKE_KEEP:-}" ]; then
  echo "viewer-smoke: keeping the outputs in $work (LEANPDF_SMOKE_KEEP)"
else
  trap 'rm -rf "$work"' EXIT
fi

# run_viewer DIR FILE: smoke-mode run with a 60 s timeout (`viewer_timeout=S` before the call: S s; times
# LEANPDF_TIME_SCALE). Files open in vertical scrolling
# since 9.r1; the cases written for the single-page view keep it through LEANPDF_VIEWER_VIEW
# (set it empty for the real default, as case 1o does).
run_viewer() {
  mkdir -p "$1"
  local o e rc=0
  o="$(mktemp)"; e="$(mktemp)"
  LEANPDF_VIEWER_VIEW="${LEANPDF_VIEWER_VIEW-single}" LEANPDF_VIEWER_SMOKE="$1" \
    timeout "$((${viewer_timeout:-60} * tscale))" "${wrap[@]}" "$viewer" "$2" >"$o" 2>"$e" || rc=$?
  cat "$o"; cat "$e" >&2
  grep -h 'Tcl error' "$o" "$e" >> "$tcl_log" || true
  rm -f "$o" "$e"
  return "$rc"
}

# ppm_stats FILE: prints "W H NONWHITE" for a binary PPM (P6, maxval 255).
ppm_stats() {
  python3 -I -c '
import sys
d = open(sys.argv[1], "rb").read()
parts, i = [], 0
while len(parts) < 4:
    while d[i:i+1].isspace(): i += 1
    if d[i:i+1] == b"#":
        while d[i:i+1] not in (b"\n", b""): i += 1
        continue
    j = i
    while not d[j:j+1].isspace(): j += 1
    parts.append(d[i:j]); i = j
i += 1
assert parts[0] == b"P6" and parts[3] == b"255", parts
w, h = int(parts[1]), int(parts[2])
px = d[i:i + 3 * w * h]
assert len(px) == 3 * w * h, "short pixel data"
nonwhite = sum(1 for k in range(0, len(px), 3) if px[k:k+3] != b"\xff\xff\xff")
print(w, h, nonwhite)
' "$1"
}

fail=0

case_begin "1 two-page PDF"
# 1. Two-page vector PDF.
python3 -I "$here/viewer-smoke-pdf.py" "$work/two.pdf"
run_viewer "$work/out" "$work/two.pdf"
cat "$work/out/state.txt"
read -r w1 h1 n1 < <(ppm_stats "$work/out/page-1.ppm")
read -r w2 h2 n2 < <(ppm_stats "$work/out/page-2.ppm")
echo "page 1: ${w1}x${h1}, $n1 non-white pixels"
echo "page 2: ${w2}x${h2}, $n2 non-white pixels"
if [ "$n1" -lt $((w1 * h1 / 10)) ]; then echo "FAIL: page 1 is (nearly) blank" >&2; fail=1; fi
if [ "$n2" -lt 100 ]; then echo "FAIL: page 2 is (nearly) blank" >&2; fail=1; fi
if [ "$w2" -le "$h2" ]; then echo "FAIL: page 2 (/Rotate 90) is not landscape" >&2; fail=1; fi
grep -q '^page: 2/2$' "$work/out/state.txt" || { echo "FAIL: Next key did not reach page 2" >&2; fail=1; }
grep -q '^title: two.pdf - page 2/2 - LeanPDF$' "$work/out/state.txt" \
  || { echo "FAIL: unexpected window title" >&2; fail=1; }
grep -q '^status: .*from cache' "$work/out/state.txt" \
  || { echo "FAIL: page 2 was not prefetched into the cache" >&2; fail=1; }

case_begin "1a zoom/rotation"
# 1a. Zoom and rotation (task 8.2b): image sizes and ink scale with the zoom; rotation swaps.
read -r wa ha na < <(ppm_stats "$work/out/zoom-100.ppm")
read -r wi hi ni < <(ppm_stats "$work/out/zoom-in.ppm")
read -r wo ho no < <(ppm_stats "$work/out/zoom-out.ppm")
read -r wr hr nr < <(ppm_stats "$work/out/rot.ppm")
echo "100%: ${wa}x${ha} ($na); in: ${wi}x${hi} ($ni); out: ${wo}x${ho} ($no); rotated: ${wr}x${hr} ($nr)"
# within LO HI NUM DEN: LO <= NUM/DEN <= HI
within() { python3 -I -c 'import sys; lo, hi, n, d = map(float, sys.argv[1:]); sys.exit(0 if d > 0 and lo <= n / d <= hi else 1)' "$@"; }
within 1.22 1.28 "$wi" "$wa" || { echo "FAIL: zoom in is not 125%" >&2; fail=1; }
within 0.72 0.78 "$wo" "$wa" || { echo "FAIL: zoom out is not 75%" >&2; fail=1; }
within 1.45 1.68 "$ni" "$na" || { echo "FAIL: ink does not grow with zoom in" >&2; fail=1; }
within 0.50 0.62 "$no" "$na" || { echo "FAIL: ink does not shrink with zoom out" >&2; fail=1; }
if [ "$wr" != "$ho" ] || [ "$hr" != "$wo" ]; then echo "FAIL: rotation did not swap the sides" >&2; fail=1; fi
within 0.95 1.05 "$nr" "$no" || { echo "FAIL: rotated page has different ink" >&2; fail=1; }

case_begin "1b scrolling/anchoring"
# 1b. Scrolling and C2 anchoring at 200% (view.txt from the viewer's smoke mode).
cat "$work/out/view.txt"
python3 -I -c '
import sys
v = {}
for line in open(sys.argv[1]):
    k, _, val = line.partition(": ")
    v[k] = val.strip()
f = lambda k: [float(x) for x in v[k].split()]
errs = []
for ax in ("x0", "y0"):
    a, b = f(ax)
    if abs((a + b) / 2 - 0.5) > 0.01: errs.append(ax + ": zoom did not keep the centre fixed")
if not f("y-down")[0] > f("y0")[0]: errs.append("Down did not scroll")
if v["page-after-pagedown"] != "1" or not f("y-pagedown")[0] > f("y-down")[0]:
    errs.append("Next did not scroll within the page")
if v["page-after-pagedowns"] != "2" or f("y-page2")[0] != 0.0:
    errs.append("repeated Next did not reach the top of page 2")
if v["page-after-prior"] != "1" or f("y-prior")[1] != 1.0:
    errs.append("Prior at the top of page 2 did not reach the bottom of page 1")
for e in errs: print("FAIL: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out/view.txt" || fail=1

case_begin "1c odd file name"
# 1c. A file name full of Tcl metacharacters reaches the title verbatim (no script injection:
# every data word goes through the proved `Tcl.quote`).
odd='odd [exit 7] $HOME {x" \.pdf'
cp "$work/two.pdf" "$work/$odd"
run_viewer "$work/out-odd" "$work/$odd"
grep -qxF "title: $odd - page 2/2 - LeanPDF" "$work/out-odd/state.txt" \
  || { echo "FAIL: odd file name not shown verbatim" >&2; fail=1; }
echo "odd name: $(grep '^title:' "$work/out-odd/state.txt")"
case_begin "25.3 persistent page font warning"
# A receipt with unembedded Helvetica, then a page using an embedded TrueType font.
receipt="$work/$(printf '%0116d' 0).pdf"
python3 -I -c '
import sys
font = open("SRC/TEST/fonts/tiny.ttf", "rb").read()
objs = [b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R 5 0 R] /Count 2 >>"]
for i, text in enumerate([b"Total 30.00", b"A"]):
    c = b"BT /F 18 Tf 72 700 Td (" + text + b") Tj ET\n"
    objs.append(b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents %d 0 R "
                b"/Resources << /Font << /F %d 0 R >> >> >>" % (4 + 2*i, 7 + i))
    objs.append(b"<< /Length %d >>\nstream\n" % len(c) + c + b"endstream")
objs += [b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
         b"<< /Type /Font /Subtype /TrueType /BaseFont /Tiny /FirstChar 65 /LastChar 65 "
         b"/Widths [600] /Encoding /WinAnsiEncoding /FontDescriptor 9 0 R >>",
         b"<< /Type /FontDescriptor /FontName /Tiny /Flags 32 /FontBBox [0 0 600 800] "
         b"/ItalicAngle 0 /Ascent 800 /Descent -200 /CapHeight 700 /StemV 80 /FontFile2 10 0 R >>",
         b"<< /Length %d /Length1 %d >>\nstream\n" % (len(font), len(font)) + font + b"\nendstream"]
out = bytearray(b"%PDF-1.4\n")
offs = []
for i, body in enumerate(objs, start=1):
    offs.append(len(out))
    out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
x = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
out += b"".join(b"%010d 00000 n \n" % o for o in offs)
out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
open(sys.argv[1], "wb").write(out)
' "$receipt"
# Supply a real test program under the expected alias, independent of the host fonts.
mkdir -p "$work/fonts"
cp SRC/TEST/fonts/tiny.pfb "$work/fonts/NimbusSans-Regular.pfb"
for subst in 0 1; do
  d="$work/out-warning-$subst"
  LEANPDF_SUBST_FONTS="$subst" LEANPDF_FONT_DIR="$work/fonts" LEANPDF_VIEWER_SMOKE_MODE=fontWarning \
    run_viewer "$d" "$receipt"
  cat "$d/warning.txt"
  python3 -I -c '
import sys
enabled = sys.argv[2] == "1"
lines = open(sys.argv[1]).read().splitlines()
assert len(lines) == 7, lines
for step, line in zip("open find zoom status embedded return narrow".split(), lines):
    info, msg, status = line.split("|", 2)
    name, page, found, packed, w, h, rw, rh = info.split()
    assert name == step and int(page) == (step == "embedded"), line
    assert (found == "true") == enabled, line
    assert "no substitute" not in status and "Some text" not in status, line
    if step == "find": assert "hit 1/1" in status, line
    if step == "status": assert status == "another message", line
    if enabled or step == "embedded":
        assert packed == "false" and not msg, line
    else:
        assert packed == "true" and msg.startswith("Some text on this page"), line
        assert "Helvetica" in msg and "LEANPDF_FONT_DIR" in msg, line
        if sys.platform.startswith("linux"):
            assert "fonts-urw-base35" in msg and "fonts-texgyre" in msg, line
            assert int(w) == (640 if step == "narrow" else 1200), line
        assert 0 < int(rw) <= int(w) and 0 < int(rh) <= int(h), line
' "$d/warning.txt" "$subst" || fail=1
done


case_begin "1d text/select/search"
# 1d. Selection, copy and search (task 8.2c) on a generated two-page text PDF (Helvetica):
# Ctrl+A + Ctrl+C must put the page text (as the inspector's text view extracts it) on the
# clipboard; a double click on "safe" copies "safe"; a drag from the first glyph to the end of
# "world" copies "Hello safe world"; searching "ZEBRA  crossing" moves to page 2 and reports
# hit 1/1 and, with both pages indexed, "1 of 1 in the document" (task 19.8); an absent phrase
# reports "not found".
python3 -I -c '
import sys
# The renderer does not paint non-embedded standard fonts, so a black marker rectangle lies
# under "safe": x = 72 + 18 * 2.556 (Helvetica widths of "Hello ") = 118.008, width
# 18 * 1.890 = 34.02, from the baseline up 0.7 em.
pages = [b"0 g 118.008 700 34.02 12.6 re f\n"
         b"BT /F1 18 Tf 72 700 Td (Hello safe world) Tj 0 -30 Td (Second line here) Tj ET\n",
         b"BT /F1 18 Tf 72 700 Td (A zebra crossing on page two) Tj ET\n"]
objs = [b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R 5 0 R] /Count 2 >>"]
for i, c in enumerate(pages):
    objs.append(b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents %d 0 R "
                b"/Resources << /Font << /F1 7 0 R >> >> >>" % (4 + 2 * i))
    objs.append(b"<< /Length %d >>\nstream\n" % len(c) + c + b"endstream")
objs.append(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
out = bytearray(b"%PDF-1.4\n")
offs = []
for i, body in enumerate(objs, start=1):
    offs.append(len(out))
    out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
x = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
out += b"".join(b"%010d 00000 n \n" % o for o in offs)
out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
open(sys.argv[1], "wb").write(out)
' "$work/text.pdf"
mkdir -p "$work/out-text"
# The marker check below needs the non-embedded Helvetica text to stay unpainted (only the
# marker is dark), so substitute fonts (task 7.7) are switched off for this run.
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=text run_viewer "$work/out-text" "$work/text.pdf"
LEANPDF_PAGE=1 "$repo/.lake/build/bin/inspect" --json --view text "$work/text.pdf" > "$work/text.json" || true
for f in clip-all word drag; do echo "$f: $(cat "$work/out-text/$f.txt" | tr '\n' '|')"; done
cat "$work/out-text/sel.txt" "$work/out-text/find.txt"
python3 -I -c '
import json, sys
d = sys.argv[1]
expected = None
for line in open(sys.argv[2]):
    o = json.loads(line)
    if o.get("page") == 1: expected = o["text"]
rd = lambda n: open(d + "/" + n, encoding="utf-8").read()
kv = lambda n: dict(l.split(": ", 1) for l in rd(n).splitlines() if ": " in l)
errs = []
if expected is None or not expected.strip(): errs.append("inspector extracted no text for page 1")
elif rd("clip-all.txt") != expected:
    errs.append("select-all + copy %r != page text %r" % (rd("clip-all.txt"), expected))
if rd("word.txt") != "safe": errs.append("double click did not select the word: %r" % rd("word.txt"))
if rd("drag.txt") != "Hello safe world": errs.append("drag selection: %r" % rd("drag.txt"))
s = kv("sel.txt")
if int(s["sel-items"]) < 2: errs.append("select-all drew no highlight per line")
f = kv("find.txt")
if f["page"] != "2": errs.append("search did not move to page 2")
if "hit 1/1 on page 2, 1 of 1 in the document" not in f["status"]: errs.append("search status: " + f["status"])
if int(f["hit-items"]) < 1: errs.append("search hit not highlighted")
if "hit 1/1 on page 2, 1 of 1 in the document (wrapped)" not in f["status-f3"]: errs.append("F3: " + f["status-f3"])
if "hit 1/1 on page 2" not in f["status-shift-f3"]: errs.append("Shift+F3: " + f["status-shift-f3"])
if "not found" not in f["status-absent"]: errs.append("absent query: " + f["status-absent"])
if f["hit-items-closed"] != "0": errs.append("closing the search left highlights")
# The highlight of "safe" (canvas coordinates, minus the image offset) must cover the marker
# under the word in the rendered page (an independent check of the page <-> device mapping):
# >= 95% of all dark pixels of the page inside it, >= 50% of it dark.
r = rd("word-rect.txt").split("\n")
x0, y0, x1, y1 = (float(v) for v in r[0].split()[:4])
ix, iy = (int(v) for v in r[1].split())
p = open(d + "/text-page-1.ppm", "rb").read()
magic, size, _, px = p.split(b"\n", 3)  # Tk writes "P6\nW H\n255\n" + pixels
w, h = (int(v) for v in size.split())
dark = tot = 0
for y in range(max(0, int(y0) - iy), min(h, int(y1) - iy)):
    for x in range(max(0, int(x0) - ix), min(w, int(x1) - ix)):
        tot += 1
        k = 3 * (y * w + x)
        dark += px[k] < 128
alldark = sum(1 for k in range(0, 3 * w * h, 3) if px[k] < 128)
if tot == 0 or alldark == 0 or dark * 2 < tot or dark * 100 < 95 * alldark:
    errs.append("word highlight %s does not cover the marker (%d/%d dark, %d on the page)"
                % (r[0], dark, tot, alldark))
print("word highlight %s: %d/%d dark pixels (%d on the page)" % (r[0], dark, tot, alldark))
for e in errs: print("FAIL: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-text" "$work/text.json" || fail=1

case_begin "1e nav"
# 1e. Outline, links, history, page labels (task 8.2d) on a generated three-page PDF labelled
# i, ii, 1 (LEANPDF_VIEWER_SMOKE_MODE=nav): the outline panel opens with Intro, Chapter (a
# UTF-16 title) > Section; hovering the internal link shows a hand cursor and its target, a
# click jumps to page 3, Alt+Left/Alt+Right walk the history; the URI link (an address full
# of Tcl metacharacters) shows the confirmation dialog with the exact address, which (auto-
# confirmed) lands on the clipboard; clicking Section goes to page 2 (named destination),
# Chapter at 200 % to page 3 scrolled to its /XYZ top 400; Ctrl+G accepts labels ("ii" ->
# page 2, the label "1" -> page 3) and rejects unknown ones; F9 hides the outline.
python3 -I -c '
import sys
uri = b"https://example.org/p?q=[exit_7]&v=$HOME{x}\\"
pages = [b"0.8 g 72 600 228 40 re f 0.6 g 72 500 228 40 re f\n",
         b"0.5 g 100 100 200 200 re f\n",
         b"0 g 72 380 400 20 re f\n"]
objs = {
    1: b"<< /Type /Catalog /Pages 2 0 R /Outlines 9 0 R /Names << /Dests 13 0 R >> "
       b"/PageLabels << /Nums [0 << /S /r >> 2 << /S /D >>] >> >>",
    2: b"<< /Type /Pages /Kids [3 0 R 5 0 R 7 0 R] /Count 3 >>",
    9: b"<< /Type /Outlines /First 10 0 R /Last 11 0 R /Count 3 >>",
    10: b"<< /Title (Intro) /Parent 9 0 R /Next 11 0 R /Dest [3 0 R /Fit] >>",
    11: b"<< /Title <FEFF0043006800610070007400650072> /Parent 9 0 R /Prev 10 0 R "
        b"/First 12 0 R /Last 12 0 R /Count 1 /Dest [7 0 R /XYZ 0 400 0] >>",
    12: b"<< /Title (Section) /Parent 11 0 R /Dest (sec) >>",
    13: b"<< /Names [(sec) [5 0 R /XYZ null null null]] >>",
    14: b"<< /Type /Annot /Subtype /Link /Rect [72 600 300 640] /Border [0 0 0] "
        b"/Dest [7 0 R /Fit] >>",
    15: b"<< /Type /Annot /Subtype /Link /Rect [72 500 300 540] /Border [0 0 0] "
        b"/A << /S /URI /URI (" + uri.replace(b"\\", b"\\\\") + b") >> >>",
}
for i, c in enumerate(pages):
    annots = b" /Annots [14 0 R 15 0 R]" if i == 0 else b""
    objs[3 + 2 * i] = (b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents %d 0 R"
                       % (4 + 2 * i) + annots + b" >>")
    objs[4 + 2 * i] = b"<< /Length %d >>\nstream\n" % len(c) + c + b"endstream"
n = max(objs) + 1
out = bytearray(b"%PDF-1.4\n")
offs = {}
for k in sorted(objs):
    offs[k] = len(out)
    out += b"%d 0 obj\n" % k + objs[k] + b"\nendobj\n"
x = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % n
out += b"".join(b"%010d 00000 n \n" % offs[k] for k in range(1, n))
out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (n, x)
open(sys.argv[1], "wb").write(out)
open(sys.argv[2], "wb").write(uri)
' "$work/nav.pdf" "$work/nav-uri.txt"
mkdir -p "$work/out-nav"
LEANPDF_VIEWER_SMOKE_MODE=nav run_viewer "$work/out-nav" "$work/nav.pdf"
cat "$work/out-nav/nav.txt"
echo "uri shown: $(cat "$work/out-nav/uri-shown.txt"); clipboard: $(cat "$work/out-nav/uri-clip.txt")"
python3 -I -c '
import sys
d = sys.argv[1]
uri = open(sys.argv[2], encoding="ascii").read()
v = dict(l.split(": ", 1) for l in open(d + "/nav.txt", encoding="utf-8").read().splitlines()
         if ": " in l)
rd = lambda n: open(d + "/" + n, encoding="utf-8").read()
want = {
    "title0": "nav.pdf - page i (1/3) - LeanPDF",
    "outline-shown": "true",
    "outline-titles": "Intro|Chapter|Section",
    "outline-depths": "[0, 0, 1]",
    "links-page1": "2",
    "cursor-internal": "hand2",
    "status-hover-internal": "go to page 1 (3/3)",
    "page-after-link": "3",
    "title-after-link": "nav.pdf - page 1 (3/3) - LeanPDF",
    "page-after-back": "1",
    "page-after-forward": "3",
    "page-after-back2": "1",
    "cursor-uri": "hand2",
    "status-hover-uri": "external link (click to see the address): " + uri,
    "page-after-uri": "1",
    "page-after-outline-section": "2",
    "title-after-outline-section": "nav.pdf - page ii (2/3) - LeanPDF",
    "page-after-outline-chapter": "3",
    "page-after-goto-ii": "2",
    "page-after-goto-1": "3",
    "page-after-goto-nope": "3",
    "outline-shown-after-f9": "false",
    "panes-after-f9": ".v",
}
errs = ["%s: %r, expected %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
if rd("uri-shown.txt") != uri: errs.append("dialog showed %r, not %r" % (rd("uri-shown.txt"), uri))
if rd("uri-clip.txt") != uri: errs.append("clipboard holds %r, not %r" % (rd("uri-clip.txt"), uri))
if "not opened" not in v.get("status-after-uri", ""): errs.append("URI status: %r" % v.get("status-after-uri"))
if "no page with label" not in v.get("status-goto-nope", ""): errs.append("Ctrl+G nope: %r" % v.get("status-goto-nope"))
# Chapter: /XYZ top 400 on a 792 pt page puts the window top at (792 - 400) / 792 of the page.
y = float(v.get("yview-after-outline-chapter", "0 0").split()[0])
if not 0.45 <= y <= 0.53: errs.append("outline /XYZ position not applied: yview %r" % y)
for e in errs: print("FAIL: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-nav" "$work/nav-uri.txt" || fail=1

case_begin "1f menubar"
# 1f. Menubar (task 9.1) on the same three-page PDF (LEANPDF_VIEWER_SMOKE_MODE=menu): the
# menubar File / Edit / View / Go is attached to the window with the expected entries; every
# action is invoked through `.menubar.*` entries: Go (next, last, first, previous, Go to
# page..., Back, Forward; entries are disabled where they cannot run), View (Outline check,
# zoom, fit, rotate), Edit (Find..., Select All on Page), File (Close, then Quit ends the run).
# Task 19.8: Select all is labelled "Select All on Page" (menubar and context menu), and the
# About box names the version, the MIT licence and the source and store links.
# Wheel (task 9.2, generated Tk 9 <MouseWheel> events): in fit page one notch turns a page
# each way; at 200 % notches scroll page 1 to its bottom and only the one notch after that
# turns to the top of page 2; eleven 1/12-notch deltas up do not turn back, the twelfth does
# (to the bottom of page 1); twelve 1/12 notches scroll as far as one notch.
# Shift+wheel scrolls horizontally to the edge without turning the page.
mkdir -p "$work/out-menu"
LEANPDF_VIEWER_SMOKE_MODE=menu run_viewer "$work/out-menu" "$work/nav.pdf"
cat "$work/out-menu/menu.txt"
python3 -I -c '
import sys
v = dict(l.split(": ", 1) for l in open(sys.argv[1], encoding="utf-8").read().splitlines()
         if ": " in l)
want = {
    "menubar": ".menubar",
    "cascades": "File|Edit|View|Go|Help",
    "entries.menubar.file": "Open...|Save|Save As...|Import annotations...|Export annotations...|Close|Quit",
    "entries.menubar.edit": "Undo|Redo|Copy|Select All on Page|Highlight selection|Highlight colour|Add note...|Delete mark|Highlight tool|Show all highlights|Find...",
    "entries.menubar.view": "Sidebar|Zoom in|Zoom out|Actual size|Fit page|Fit width|Rotate right|Rotate left|"
                            "Page Scrolling|Vertical Scrolling|No Spreads|Odd Spreads|Even Spreads",
    "entries.menubar.go": "Previous page|Next page|First page|Last page|Go to page...|Back|Forward",
    "entries.menubar.help": "About LeanPDF|Files touched...",
    "entries.pop": "Copy|Select All on Page|Find...",
    "states-page1": "Previous page=disabled,Next page=normal,First page=disabled,Last page=normal,"
                    "Back=disabled,Forward=disabled,Copy=disabled,Sidebar=normal",
    "toolbar-prev-page1": "disabled",
    "page-after-next": "2",
    "page-after-last": "3",
    "states-page3": "Previous page=normal,Next page=disabled,First page=normal,Last page=disabled,"
                    "Back=disabled,Forward=disabled",
    "page-after-next-at-end": "3",
    "page-after-first": "1",
    "page-after-prev-at-start": "1",
    "goto-bar-mapped": "1",
    "page-after-goto": "2",
    "states-after-goto": "Back=normal,Forward=disabled",
    "page-after-back": "1",
    "page-after-forward": "2",
    "outline-after-view-outline": "false 0",
    "outline-after-view-outline2": "true 1",
    "zoom-actual": "100",
    "zoom-in": "125",
    "zoom-out": "100",
    "mode-fit-width": "fit width",
    "mode-fit-page": "fit page",
    "rot-after-right": "90",
    "rot-after-left": "0",
    "find-bar-mapped": "1",
    "title-after-close": "LeanPDF",
    "states-after-close": "Close=disabled,Next page=disabled,Zoom in=disabled,Open...=normal,Quit=normal",
}
want.update({
    "page-after-wheel-fit-down": "2",
    "page-after-wheel-fit-up": "1",
    "wheel-zoom": "200",
    "wheel-down-events-at-end": "1",
    "page-after-wheel-down": "2",
    "page-after-11-tiny-up": "2",
    "page-after-12-tiny-up": "1",
    "page-after-shift-wheel": "1",
})
errs = ["%s: %r, expected %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
if "no text" not in v.get("status-select-all", ""): errs.append("Select all: %r" % v.get("status-select-all"))
import re
about = v.get("about", "")
for want_about in (r"Version \d+\.\d+\.\d+", r"Licence: MIT", r"Source: https://github\.com/Beneficial-AI-Foundation/leanpdf",
                   r"Store: https://veriapps\.org/apps/leanpdf", r"About LeanPDF"):
    if not re.search(want_about, about): errs.append("About box lacks %r: %r" % (want_about, about))
f = lambda k: [float(x) for x in v.get(k, "").split()] if v.get(k) else []
try:
    if int(v["wheel-down-events"]) < 3: errs.append("the wheel turned page 1 without scrolling it")
    if f("y-before-turn")[1] != 1.0: errs.append("the page turned before its bottom: %r" % v["y-before-turn"])
    if f("y-after-wheel-down")[0] != 0.0: errs.append("page 2 not shown at its top: %r" % v["y-after-wheel-down"])
    if f("y-after-tiny-up")[1] != 1.0: errs.append("page 1 not shown at its bottom: %r" % v["y-after-tiny-up"])
    y0, y1, y2 = f("y-frac")
    one = 1.5 / int(v["region-h"])
    if not y0 - y1 > 0.01 or abs((y0 - y1) - (y1 - y2)) > one:
        errs.append("12 small deltas did not scroll one notch: %r" % v["y-frac"])
    x0, x1, xa, xb = f("shift-wheel")
    if not (x1 > x0 and xb == 1.0): errs.append("Shift+wheel did not scroll horizontally: %r" % v["shift-wheel"])
except (KeyError, ValueError) as e:
    errs.append("wheel results missing: %r" % e)
for e in errs: print("FAIL: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-menu/menu.txt" || fail=1

case_begin "1g toolbar"
# 1g. Toolbar and sidebar after PDF.js (task 9.7, LEANPDF_VIEWER_SMOKE_MODE=toolbar), on the
# three-page PDF with labels i, ii, 1 and an outline, and on the two-page PDF without one:
# layout of the three toolbar groups; the sidebar opens (with its toggle shown and pressed)
# only with an outline; the page field shows the label or number and "(k of N)" / "of N";
# generated clicks on the arrows page (and are disabled at the ends); Enter in the page field
# jumps (number, label), an out-of-range number or text reverts to the current page, leaving
# the field reverts it; End/Home update the field; the zoom drop-down lists the twelve PDF.js
# choices, shows the chosen one, and shows custom zooms reached with -/+ as a percentage; the
# overflow menu pages; Highlight (9.4), Add comment, Add text and Draw (9.9) are enabled,
# Add image is disabled and ignores clicks (there is no Print button); a disclosure triangle
# collapses and expands its subtree; the toggle button hides and shows the sidebar.
mkdir -p "$work/out-tb-nav" "$work/out-tb-two"
LEANPDF_VIEWER_SMOKE_MODE=toolbar run_viewer "$work/out-tb-nav" "$work/nav.pdf"
LEANPDF_VIEWER_SMOKE_MODE=toolbar run_viewer "$work/out-tb-two" "$work/two.pdf"
cat "$work/out-tb-nav/toolbar.txt" "$work/out-tb-two/toolbar.txt"
python3 -I -c '
import sys
def load(path):
    return dict(l.split(": ", 1) for l in open(path, encoding="utf-8").read().splitlines() if ": " in l)
nav, two = load(sys.argv[1]), load(sys.argv[2])
layout_r = ".bar.r=.bar.select,.bar.highlight,.bar.comment,.bar.text,.bar.draw,.bar.image,.bar.s3,.bar.save,.bar.s4,.bar.more"
layout_m = ".bar.m=.bar.zout,.bar.s2,.bar.zin,.bar.zoom"
common = {
    "zoom-label0": "Automatic Zoom",
    "zoom-sel0": "auto",
    "zoom-menu": "Automatic Zoom|Actual Size|Page Fit|Page Width|50%|75%|100%|125%|150%|200%|300%|400%",
    "more-menu": "Open...|Import annotations...|Export annotations...|Find...|Go to page...|First page|Last page|Rotate right|Rotate left|"
                 "Page Scrolling|Vertical Scrolling|No Spreads|Odd Spreads|Even Spreads",
    "states0": ".bar.prev=disabled,.bar.next=normal,.bar.zout=normal,.bar.zin=normal,.bar.more=normal",
    "tools": ".bar.highlight=normal,.bar.comment=normal,.bar.text=normal,.bar.draw=normal," +
        ",".join(w + "=disabled" for w in [".bar.image", ".bar.save"]),  # Save: no unsaved marks
    "status-unchanged-after-tool": "true",
    "history-after-entry": "2",
}
want_nav = dict(common, **{
    "pages": "3", "has-outline": "true", "sidebar-shown": "true", "panes": ".ol .v",
    "toggle-mapped": "1",
    "layout": ".bar.l=.bar.sidebar,.bar.s0,.bar.prev,.bar.s1,.bar.next,.bar.pg,.bar.of,.bar.vmode " + layout_m + " " + layout_r,
    "field0": "i", "of0": "(1 of 3)",
    "after-next": "2 ii (2 of 3)", "after-next-prev": "2 ii", "after-prev-at-start": "1 i",
    "entry-last": "3 1", "entry-999": "3 1", "entry-abc": "3 1", "entry-first": "1 i",
    "entry-revert": "1 i", "key-end": "3 1", "key-home": "1 i",
    "more-last": "3 1", "more-first": "1 i",
    "child-visible": "true", "child-visible-after-collapse": "false",
    "child-visible-after-expand": "true",
    "toggle-pressed0": "1", "after-toggle": "false .v 0", "after-toggle2": "true .ol .v",
})
want_two = dict(common, **{
    "pages": "2", "has-outline": "false", "sidebar-shown": "false", "panes": ".v",
    "toggle-mapped": "1",
    "toggle-pressed0": "0", "after-toggle": "true .ol .v 1", "after-toggle2": "false .v",
    "layout": ".bar.l=.bar.sidebar,.bar.s0,.bar.prev,.bar.s1,.bar.next,.bar.pg,.bar.of,.bar.vmode " + layout_m + " " + layout_r,
    "field0": "1", "of0": "of 2",
    "after-next": "2 2 of 2", "after-next-prev": "1 1", "after-prev-at-start": "1 1",
    "entry-last": "2 2", "entry-999": "2 2", "entry-abc": "2 2", "entry-first": "1 1",
    "entry-revert": "1 1", "key-end": "2 2", "key-home": "1 1",
    "more-last": "2 2", "more-first": "1 1",
})
errs = []
for name, v, want in (("nav", nav, want_nav), ("two", two, want_two)):
    errs += ["%s %s: %r, expected %r" % (name, k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
    if name == "two":
        errs += ["two: unexpected %s" % k for k in ("child-visible",) if k in v]
    # Zoom: label | radio value | shown percentage.
    zw = {"zoom-page-width": ("Page Width", "page-width", None),
          "zoom-page-fit": ("Page Fit", "page-fit", None),
          "zoom-actual": ("Actual Size", "actual", 100),
          "zoom-150": ("150%", "150", 150),
          "zoom-in-200": ("200%", "200", 200),
          "zoom-out-125": ("125%", "125", 125),
          "zoom-custom-33": ("33%", "", 33),
          "zoom-auto": ("Automatic Zoom", "auto", None)}
    for k, (lbl, sel, pct) in zw.items():
        parts = v.get(k, "||").split("|")
        if parts[0] != lbl or parts[1] != sel or (pct is not None and abs(int(parts[2]) - pct) > 1):
            errs.append("%s %s: %r, expected %s|%s|%s" % (name, k, v.get(k), lbl, sel, pct))
for e in errs: print("FAIL: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-tb-nav/toolbar.txt" "$work/out-tb-two/toolbar.txt" || fail=1

case_begin "1h marks"
# 1h. Highlights and notes (task 9.4, LEANPDF_VIEWER_SMOKE_MODE=marks) on the text PDF of 1d
# (page 1 white except the black marker under "safe"; substitute fonts off): a double click on
# "world" + the toolbar's Highlight turns its pixels PDF.js yellow (#FFFF98); Edit > Highlight
# colour > Green recolours it (#53FFBC); "safe" + Edit > Highlight selection highlights in
# green with multiply (the black marker stays black, the paper above it turns green); a click
# selects the "world" highlight and Delete makes it white again; right button at a blank
# point + Add note... opens the note popup, its text (Tcl metacharacters) is saved verbatim
# (the popup stays open in view mode, task 16.4) and the icon is drawn where the model puts
# it; a click on the icon reopens the popup with that text, read-only, which is edited after
# Edit; zoom in, rotation, page 2 (no marks) and back keep the marks
# in place; Edit > Delete mark removes the selected note; ids are never reused.
mkdir -p "$work/out-marks"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=marks run_viewer "$work/out-marks" "$work/text.pdf"
cat "$work/out-marks/marks.txt"
python3 -I -c '
import sys
v = dict(l.split(": ", 1) for l in open(sys.argv[1], encoding="utf-8").read().splitlines()
         if ": " in l)
white, yellow, green, black = "255 255 255", "255 255 152", "83 255 188", "0 0 0"
want = {
    "world-before": white,
    "sel-before-highlight": "true",
    "marks-after-highlight": "1",
    "world-yellow": yellow,
    "sel-after-highlight": "false",
    "selected-after-highlight": "true",
    "world-green": green,
    "color-var": "green",
    "edit-highlight-state": "normal",
    "marks-after-edit-highlight": "2",
    "safe-marker": black,
    "safe-above-marker": green,
    "selected-world": "true",
    "marks-after-delete": "1",
    "world-after-delete": white,
    "pop-delete-state": "disabled",
    "pop-entries": "separator Highlight|Add note...|Delete mark",
    "note-popup": "1",
    "marks-after-note": "2",
    "note-text-ok": "true",
    "note-popup-after-save": "1",
    "note-icon": "true true",
    "note-popup-reopened": "1",
    "note-popup-text-ok": "true",
    "note-reopened-state": "disabled",
    "note-edited-ok": "true",
    "zoom-safe": black + "|" + green,
    "zoom-note-icon": "true true",
    "rot-deg": "90",
    "rot-safe": black + "|" + green,
    "rot-note-icon": "true true",
    "page2-mark-items": "2 0",
    "back-safe": "1 " + black + "|" + green,
    "back-note-icon": "true true",
    "edit-delete-state0": "disabled",
    "edit-delete-state1": "normal",
    "marks-after-note-delete": "1 0",
    "ids": "[2] next 4",
}
errs = ["%s: %r, expected %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
try:
    if not int(v["zoom-pct1"]) > int(v["zoom-pct0"]): errs.append("zoom in did not zoom")
except (KeyError, ValueError) as e:
    errs.append("zoom results missing: %r" % e)
if "choose the highlight colour" not in v.get("status-highlight-nosel", ""):
    errs.append("Highlight without a selection: %r" % v.get("status-highlight-nosel"))
for e in errs: print("FAIL: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-marks/marks.txt" || fail=1

case_begin "1i bubble"
# 1i. Selection bubble and Highlight pop-over (task 9.8, LEANPDF_VIEWER_SMOKE_MODE=bubble) on the
# text PDF of 1d: a drag over "world" shows the float bubble at the end of the selection; its
# Highlight button highlights in yellow (pixels) and the edit bubble replaces it; a click on
# blank paper dismisses it; a click on the highlight brings the edit bubble back, which follows
# a zoom; its colour button opens the picker and the blue row recolours the highlight; its
# Delete removes it (white again). The toolbar's Highlight button without a selection turns the
# tool on and opens the pop-over (right-aligned under the button); its pink swatch makes pink
# current; with the tool on a drag over "safe" highlights at once in pink; the slider follows a
# press and a drag (thickness 20, then 24); "Show all" off makes the paper white again (and the
# hidden highlight cannot be selected), on brings the pink back; the edit bubble's Comment adds
# a note anchored to the highlight and reopens it later; Escape closes the pop-over and
# dismisses the bubble; with the tool off (Edit menu) a new selection's bubble goes on Escape
# and on a page change.
mkdir -p "$work/out-bubble"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=bubble run_viewer "$work/out-bubble" "$work/text.pdf"
cat "$work/out-bubble/bubble.txt"
python3 -I -c '
import sys
v = dict(l.split(": ", 1) for l in open(sys.argv[1], encoding="utf-8").read().splitlines()
         if ": " in l)
white, yellow, blue, pink = "255 255 255", "255 255 152", "128 235 255", "255 203 230"
want = {
    "bubble0": "none 0",
    "sel-world": "true",
    "bubble-float": "float true",
    "bubble-at-end": "true",
    "marks-after-bubble-highlight": "1",
    "world-yellow": yellow,
    "bubble-after-highlight": "edit true",
    "bubble-after-blank": "none 0",
    "bubble-edit": "edit true",
    "bubble-zoom": "edit true",
    "picker-open": "true true",
    "world-blue": blue,
    "picker-closed": "true 0",
    "bubble-after-pick": "edit",
    "marks-after-bubble-delete": "0",
    "world-after-delete": white,
    "bubble-after-delete": "none 0",
    "popover": "1 1 1",
    "popover-right-aligned": "true",
    "color-after-swatch": "pink pink",
    "marks-tool": "1 false",
    "safe-pink": pink,
    "thickness": "20 24",
    "showall-off": white + " 0",
    "hidden-not-selectable": "true",
    "showall-on": pink + " 1",
    "bubble-safe": "edit",
    "comment-popup": "1 2",
    "comment-anchored": "true",
    "comment-reopened": "1 On safe 2",
    "before-escape": "edit 1 2",
    "after-escape": "none 0 0 true",
    "tool-off": "false 0",
    "float-again": "float 2",
    "float-escape": "none false",
    "page-change": "2 none 0",
}
errs = ["%s: %r, expected %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
for e in errs: print("FAIL: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-bubble/bubble.txt" || fail=1

case_begin "1j save/reopen"
# 1j. Saving marks into the PDF (tasks 9.5c, 9.r2; LEANPDF_VIEWER_SMOKE_MODE=save, then =reopen)
# on a copy of the text PDF of 1d (mode 640): a highlight on "world" and a note make the title
# start with "* " and enable Save; Quit, Ctrl+W and the window's close button answered Cancel
# keep them (the unsaved-changes prompt asked); Ctrl+S asks before the first overwrite —
# Cancel writes nothing, Overwrite writes the marks into the opened file and reopens it (the
# highlight now drawn by the renderer from its /AP: yellow pixels; the note text restored); a
# second Ctrl+S has nothing to save; the saved highlight can be selected; a new highlight +
# Ctrl+S appends to the same file without a question (3 marks, distinct ids); Save As writes
# saveas.pdf; with a new note Ctrl+S on a read-only saveas.pdf and on one changed on disk is
# refused (file unchanged); Ctrl+W answered Don't Save closes and leaves the file untouched.
# The reopen run restores the 3 marks (pixels, note popup text), refuses then (after Yes)
# performs Save As onto the opened file, and with a last note Quit answered Cancel keeps the
# window, Quit answered Save saves it and quits (the save on quit is the prompt's answer —
# task 9.r2 removed nothing silent here: there never was a save without the prompt).
# Externally: `qpdf --check` on the written files, the original bytes (and the first saved
# revision) are a byte-for-byte prefix of the later files (`cmp -n`), each mark's annotation
# object is written exactly once, the overwritten file kept its mode 640 and no temporary
# file is left, and `mutool draw` shows the highlight.
mkdir -p "$work/save" "$work/out-save" "$work/out-reopen"
cp "$work/text.pdf" "$work/save/text.pdf"
chmod 640 "$work/save/text.pdf"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=save run_viewer "$work/out-save" "$work/save/text.pdf"
cat "$work/out-save/save.txt"
cp "$work/save/text.pdf" "$work/out-save/after-run1.pdf" 2>/dev/null || true
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=reopen run_viewer "$work/out-reopen" "$work/save/text.pdf"
cat "$work/out-reopen/reopen.txt"
python3 -I -c '
import sys
def kv(p):
    return dict(l.split(": ", 1) for l in open(p, encoding="utf-8").read().splitlines() if ": " in l)
v, r = kv(sys.argv[1]), kv(sys.argv[2])
yellow = "255 255 152"
want = {
    "dirty0": "false false disabled disabled",
    "dirty1": "true true normal normal 2",
    "quit-cancel": "1 true true",
    "close-cancel": "true true",
    "wm-delete": "::leanpdf::quit",
    "wm-close-cancel": "1 true true true",
    "overwrite-cancel": "true true true true",
    "saved-path": "true true true",
    "after-save": "2 2 false false disabled",
    "world-after-save": yellow,
    "note-after-save": "true 0",
    "save-nothing": "true true",
    "saved-selected": "true",
    "dirty2": "true true",
    "second-save": "true 3 false true",
    "file-marks": "3 3",
    "save-as": "true true 3 false",
    "dirty3": "true true",
    "read-only": "true true true true",
    "changed-on-disk": "true true true true",
    "close-discard": "true true 3 3 true",
}
want_r = {
    "restored": "3 3 false false true",
    "world-px": yellow,
    "note-text": "true 0",
    "note-popup": "1 true",
    "dirty1": "true true",
    "overwrite-no": "true true true",
    "overwrite-yes": "true false 4 4 4",
    "dirty2": "true true",
    "quit-ask": "1 true true",
}
errs = ["save %s: %r, expected %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
errs += ["reopen %s: %r, expected %r" % (k, r.get(k), w) for k, w in want_r.items() if r.get(k) != w]
for e in errs: print("FAIL: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-save/save.txt" "$work/out-reopen/reopen.txt" || fail=1
# Quit answered Save in the reopen run saved the last note: 5 marks, each annotation object
# written once.
python3 -I -c '
import sys
d = open(sys.argv[1], "rb").read()
n = d.count(b"(leanpdf-mark-") + d.count(b"<" + b"leanpdf-mark-".hex().upper().encode())  # strings are written in hex
print("annotated file: %d bytes, %d mark annotations, %d revisions" % (len(d), n, d.count(b"startxref")))
sys.exit(0 if n == 5 and d.count(b"startxref") == 5 else 1)
' "$work/save/text.pdf" || { echo "FAIL: Quit answered Save did not save, or marks were duplicated" >&2; fail=1; }
[ "$(file_mode "$work/save/text.pdf")" = 640 ] || { echo "FAIL: the overwritten file lost its mode 640: $(file_mode "$work/save/text.pdf")" >&2; fail=1; }
! ls -A "$work/save" "$work/out-save" | grep -q '\.tmp$' || { echo "FAIL: a temporary file was left behind" >&2; fail=1; }
for f in "$work/save/text.pdf" "$work/out-save/saveas.pdf"; do
  if command -v qpdf >/dev/null 2>&1; then
    qpdf --check "$f" >/dev/null 2>&1 || { echo "FAIL: qpdf --check $f" >&2; fail=1; }
  else echo "viewer-smoke: qpdf missing, check skipped"; fi
done
# S8: the original bytes are a prefix of every written file, each revision of the next one.
for pair in "text.pdf out-save/first.pdf" "out-save/first.pdf out-save/after-run1.pdf" \
    "out-save/after-run1.pdf save/text.pdf" "text.pdf out-save/saveas.pdf"; do
  set -- $pair
  cmp_prefix "$work/$1" "$work/$2" \
    || { echo "FAIL: $1 is not a prefix of $2" >&2; fail=1; }
done
# Another reader draws the highlight: mutool at 72 dpi, inside the box of "world".
if command -v mutool >/dev/null 2>&1; then
  mutool draw -q -r 72 -c rgb -F pnm -o "$work/out-save/mutool.ppm" "$work/out-save/saveas.pdf" 1
  python3 -I -c '
import sys
d = open(sys.argv[1], "rb").read()
parts, i = [], 0
while len(parts) < 4:
    while d[i:i+1].isspace(): i += 1
    j = i
    while not d[j:j+1].isspace(): j += 1
    parts.append(d[i:j]); i = j
i += 1
w, h = int(parts[1]), int(parts[2])
box = [l.split(": ", 1)[1] for l in open(sys.argv[2], encoding="utf-8") if l.startswith("world-box: ")][0]
x0, y0, x1, y1 = map(float, box.split())
n = yel = 0
for y in range(int(792 - y1) + 2, int(792 - y0) - 1):
    for x in range(int(x0) + 2, int(x1) - 1):
        o = i + 3 * (y * w + x)
        r, g, b = d[o], d[o + 1], d[o + 2]
        n += 1
        if r > 240 and g > 240 and 135 < b < 170: yel += 1
print("mutool: %d/%d yellow pixels in the world box" % (yel, n))
sys.exit(0 if n and yel * 3 >= n else 1)
' "$work/out-save/mutool.ppm" "$work/out-save/save.txt" || { echo "FAIL: mutool does not show the highlight" >&2; fail=1; }
else echo "viewer-smoke: mutool missing, check skipped"; fi

case_begin "1j' edit"
# 1j'. Editing saved marks (task 9.5g, LEANPDF_VIEWER_SMOKE_MODE=edit) on a copy of the
# text.pdf left by the reopen run (5 saved marks): the whole-page highlight and the
# "safe" highlight are deleted, the "world" highlight recoloured green and commented, a note's
# text edited; the pages follow at once (preview); Ctrl+S writes one revision into the opened
# file and reopens it (4 marks: the comment as /Contents + /Popup of the highlight, restored
# with its id); a second round (blue, comment deleted) adds a third revision on top (3 marks).
# Externally: qpdf --check, each revision a byte prefix of the next, no duplicate ids, and
# mutool draws "world" in the new colour and "safe" without a highlight.
# Then the place of note icons (task 28.8, D28 (4), D29; `noteIcons` and `earlyIcons` in
# Smoke/Save.lean) on icons.pdf, with text boxes 18, 12 and 9 units high: each icon on
# the upper-right corner of its text, 14, 9.6 and 8 units; an anchor of three lines; two
# notes ending at one place; the Tk items and a click per icon; all at 100 % and 125 %, before
# Save As and after the reopen; files with the icon places of before D26 (20 units), of the
# margin of D26 (14 units) and with a dragged icon. Externally: qpdf --check on the saved files.
mkdir -p "$work/edit" "$work/out-edit"
python3 -I -c '
import sys
c = (b"BT /F1 18 Tf 72 700 Td (Hello safe world) Tj ET\n"
     b"BT /F1 12 Tf 72 640 Td (Small print starts on this line) Tj "
     b"0 -15 Td (runs on over a second one) Tj 0 -15 Td (and ends here after three) Tj ET\n"
     b"BT /F1 9 Tf 72 560 Td (Tiny words too) Tj ET\n")
objs = [b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R "
        b"/Resources << /Font << /F1 5 0 R >> >> >>",
        b"<< /Length %d >>\nstream\n" % len(c) + c + b"endstream",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"]
out = bytearray(b"%PDF-1.4\n")
offs = []
for i, body in enumerate(objs, start=1):
    offs.append(len(out))
    out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
x = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
out += b"".join(b"%010d 00000 n \n" % o for o in offs)
out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
open(sys.argv[1], "wb").write(out)
' "$work/out-edit/icons.pdf"
cp "$work/save/text.pdf" "$work/edit/text-annotated.pdf"
cp "$work/save/text.pdf" "$work/out-edit/before.pdf"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=edit run_viewer "$work/out-edit" "$work/edit/text-annotated.pdf"
cat "$work/out-edit/edit.txt"
python3 -I -c '
import sys
v = dict(l.split(": ", 1) for l in open(sys.argv[1], encoding="utf-8").read().splitlines() if ": " in l)
green, blue = "83 255 188", "128 235 255"
want = {
    "restored": "5 false false",
    "del-all": "4 true true true true",
    "recolour": "(some green) " + green,
    "preview-text": "true true 1 1 true true",
    "comment": "true 4",
    "del-safe": "true true",
    "pending": "5 true true",
    "saved": "true 4 false false true",
    "after-world": "(some green) " + green,
    "after-safe": "true true",
    "after-comment": "true true true",
    "icon-end": "ok", "icon-lines": "ok", "icon-pair": "ok", "icon-items": "ok",
    "icon-click": "ok", "icon-reopened": "ok",
    "icon-before-d26-open": "ok", "icon-before-d26-saved": "ok",
    "icon-margin-open": "ok", "icon-margin-saved": "ok",
    "icon-dragged-open": "ok", "icon-dragged-saved": "ok",
    "after-note": "true",
    "file-marks1": "4 4",
    "third": "3 false (some blue) true " + blue,
    "file-marks2": "3 3",
}
errs = ["edit %s: %r, expected %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
for e in errs: print("FAIL: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-edit/edit.txt" || fail=1
for f in "$work/out-edit/edit1.pdf" "$work/edit/text-annotated.pdf" "$work"/out-edit/icons-*saved.pdf; do
  if command -v qpdf >/dev/null 2>&1; then
    qpdf --check "$f" >/dev/null 2>&1 || { echo "FAIL: qpdf --check $f" >&2; fail=1; }
  else echo "viewer-smoke: qpdf missing, check skipped"; fi
done
for pair in "out-edit/before.pdf out-edit/edit1.pdf" "out-edit/edit1.pdf edit/text-annotated.pdf"; do
  set -- $pair
  cmp_prefix "$work/$1" "$work/$2" \
    || { echo "FAIL: $1 is not a prefix of $2" >&2; fail=1; }
done
if command -v mutool >/dev/null 2>&1; then
  mutool draw -q -r 72 -c rgb -F pnm -o "$work/out-edit/edit1.ppm" "$work/out-edit/edit1.pdf" 1
  mutool draw -q -r 72 -c rgb -F pnm -o "$work/out-edit/final.ppm" "$work/edit/text-annotated.pdf" 1
  python3 -I -c '
import sys
def ppm(p):
    d = open(p, "rb").read()
    parts, i = [], 0
    while len(parts) < 4:
        while d[i:i+1].isspace(): i += 1
        j = i
        while not d[j:j+1].isspace(): j += 1
        parts.append(d[i:j]); i = j
    return d, i + 1, int(parts[1])
def box(name):
    b = [l.split(": ", 1)[1] for l in open(sys.argv[3], encoding="utf-8") if l.startswith(name + ": ")][0]
    return list(map(float, b.split()))
def share(p, b, test):
    d, i, w = ppm(p)
    x0, y0, x1, y1 = b
    n = k = 0
    for y in range(int(792 - y1) + 2, int(792 - y0) - 1):
        for x in range(int(x0) + 2, int(x1) - 1):
            o = i + 3 * (y * w + x)
            n += 1
            if test(d[o], d[o + 1], d[o + 2]): k += 1
    return k, n
green = lambda r, g, b: r < 110 and g > 240 and 170 < b < 205
blue = lambda r, g, b: 110 < r < 145 and 220 < g < 245 and b > 240
tinted = lambda r, g, b: max(r, g, b) - min(r, g, b) > 40
ok = True
for p, col, cname in ((sys.argv[1], green, "green"), (sys.argv[2], blue, "blue")):
    name = p.rsplit("/", 1)[-1]
    k, n = share(p, box("world-box"), col)
    print("mutool %s: %d/%d %s pixels in the world box" % (name, k, n, cname))
    ok = ok and n > 0 and k * 3 >= n
    k, n = share(p, box("safe-box"), tinted)
    print("mutool %s: %d/%d tinted pixels in the safe box" % (name, k, n))
    ok = ok and n > 0 and k == 0
sys.exit(0 if ok else 1)
' "$work/out-edit/edit1.ppm" "$work/out-edit/final.ppm" "$work/out-edit/edit.txt" \
    || { echo "FAIL: mutool does not show the edited marks" >&2; fail=1; }
else echo "viewer-smoke: mutool missing, check skipped"; fi

case_begin "1j encrypted"
# Encrypted input (LEANPDF_VIEWER_SMOKE_MODE=encrypted): Ctrl+S with a note must not crash; until
# task 9.5f the writer's refusal shows in the status line before any question (task 9.r2) and
# nothing is written ("refused": the file byte for byte unchanged), afterwards the opened file
# is written ("saved").
mkdir -p "$work/enc" "$work/out-enc"
cp SRC/TEST/adversarial/encrypted/rc4-128.pdf "$work/enc/rc4-128.pdf"
LEANPDF_VIEWER_SMOKE_MODE=encrypted run_viewer "$work/out-enc" "$work/enc/rc4-128.pdf"
cat "$work/out-enc/encrypted.txt"
grep -qx 'alive: 1' "$work/out-enc/encrypted.txt" && grep -qE '^outcome: (refused|saved)$' "$work/out-enc/encrypted.txt" \
  || { echo "FAIL: saving an encrypted file" >&2; fail=1; }
if grep -qx 'outcome: refused' "$work/out-enc/encrypted.txt"; then
  grep -q '^status: cannot save to rc4-128.pdf: ' "$work/out-enc/encrypted.txt" \
    && grep -qx 'asked: false' "$work/out-enc/encrypted.txt" \
    && cmp -s SRC/TEST/adversarial/encrypted/rc4-128.pdf "$work/enc/rc4-128.pdf" \
    || { echo "FAIL: encrypted refusal not shown, asked first, or the file was written" >&2; fail=1; }
fi

case_begin "1j'' xfdf"
# 1j''. XFDF import/export (task 9.11, LEANPDF_VIEWER_SMOKE_MODE=xfdf, `Viewer.Smoke.smokeXfdf`) on a
# copy of the text PDF: a highlight on "world" with a comment and a note are exported through
# File → Export annotations… (the dialog answered by ::leanpdf::autoPath) into marks.xfdf,
# which must hold the comment in the standard form <highlight …><contents>…</contents><popup …/>
# and no separate <text> for it; all marks deleted, the import restores them (yellow pixels,
# comment and note text equal, unsaved) with the status "3 imported, 0 already present, 0
# skipped"; a second import adds nothing; the hostile samples of SRC/TEST/xfdf/, a missing and a
# non-XFDF file each give "cannot import NAME: …" and leave the marks unchanged.
mkdir -p "$work/xfdf" "$work/out-xfdf"
cp "$work/text.pdf" "$work/xfdf/text.pdf"
for f in billion-laughs xxe undeclared-entity acrobat; do cp "SRC/TEST/xfdf/$f.xfdf" "$work/out-xfdf/"; done
printf '<?xml version="1.0"?>\n<fdf><annots/></fdf>\n' > "$work/out-xfdf/not-xfdf.xfdf"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=xfdf run_viewer "$work/out-xfdf" "$work/xfdf/text.pdf"
cat "$work/out-xfdf/xfdf.txt"
python3 -I -c '
import re, sys
v = dict(l.split(": ", 1) for l in open(sys.argv[1], encoding="utf-8").read().splitlines() if ": " in l)
yellow = "255 255 152"
want = {
    "marks": "3 2 true true true",
    "world-px": yellow,
    "menu-states": "normal normal",
    "export-status": "exported 3 mark(s) to marks.xfdf",
    "export-default": "text.xfdf",
    "removed": "0 255 255 255",
    "import-status": "marks.xfdf: 3 imported, 0 already present, 0 skipped",
    "imported": "3 2 true true true",
    "imported-px": yellow + " true",
    "reimport-status": "marks.xfdf: 0 imported, 3 already present, 0 skipped",
    "reimported": "3 2 true true true",
    "acrobat": "6",
}
for n in ("billion-laughs", "xxe", "undeclared-entity", "missing", "not-xfdf"):
    want["hostile %s.xfdf" % n] = "true true 1"
errs = ["xfdf %s: %r, expected %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
a = v.get("acrobat-status", "")
if not a.startswith("acrobat.xfdf: 3 imported, 0 already present, 2 skipped"):
    errs.append("xfdf acrobat-status: %r" % a)
for n, frag in (("billion-laughs", "document type declarations"), ("xxe", "document type declarations"),
                ("undeclared-entity", "unknown entity &nbsp;"), ("not-xfdf", "not an XFDF file")):
    if frag not in v.get("hostile-status %s.xfdf" % n, ""):
        errs.append("xfdf hostile-status %s: %r" % (n, v.get("hostile-status %s.xfdf" % n)))
# The exported file: the comment in the standard form, inside its highlight, and nowhere else.
x = open(sys.argv[2], encoding="utf-8").read()
if not re.search("<highlight [^>]*name=\"leanpdf-mark-1\"[^>]*><contents>Comment ✓ &lt;&amp;&gt;</contents>"
                 "<popup [^>]*name=\"leanpdf-mark-1-popup-2\"[^>]*/></highlight>", x):
    errs.append("marks.xfdf: no <highlight ...><contents> comment")
if x.count("<text ") != 1 or "name=\"leanpdf-mark-2\"" in x:
    errs.append("marks.xfdf: the comment is also a separate element")
for e in errs: print("FAIL: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-xfdf/xfdf.txt" "$work/out-xfdf/marks.xfdf" || fail=1

case_begin "1j''' editors"
# 1j'''. Add text and Draw (task 9.9, LEANPDF_VIEWER_SMOKE_MODE=editors, `Viewer.Smoke.smokeEditors`)
# on a copy of the text PDF (substitute fonts on, so the saved free text is painted): Add text
# turns its mode and pop-over on; a click at (100, 400) opens a text box, typed text + Escape
# make a free-text mark; a double click edits it, a click elsewhere commits; the pop-over's red
# swatch and size slider restyle it; Draw: blue, thickness 4, two strokes = one drawing;
# Ctrl+S (Overwrite) writes into text.pdf and reopens it (both marks read back exactly, drawn by the
# renderer: text pixels, a blue stroke pixel); the text box dragged 50 units right, saved;
# Delete and the drawing's bubble Delete remove both, saved (none left, white paper).
# Then the pen (task 28.3, D28 (1)): a change of colour, thickness or opacity in the Draw
# pop-over changes no drawing, keeps the selection and adds no undo step, and the next stroke is
# a mark of its own; strokes with unchanged settings join; also after Draw off and on, with an
# older drawing selected and for drawings saved in the file.
# Externally: qpdf --check, the original a prefix of the first save and that of the final
# file, and mutool draws the red text and the blue strokes of the first save.
mkdir -p "$work/editors" "$work/out-editors"
cp "$work/text.pdf" "$work/editors/text.pdf"
LEANPDF_VIEWER_SMOKE_MODE=editors run_viewer "$work/out-editors" "$work/editors/text.pdf"
cat "$work/out-editors/editors.txt"
python3 -I -c '
import sys
v = dict(l.split(": ", 1) for l in open(sys.argv[1], encoding="utf-8").read().splitlines() if ": " in l)
kept = " marks=true selected=true undo=true dirty=true"
inks = ["2 [3, 3] 4 100 #0060DF", "1 [3] 4 100 #D70022", "1 [3] 8 100 #D70022",
        "2 [3, 3] 8 50 #D70022", "1 [3] 3 100 #058B00", "1 [3] 6 75 #D76E00"]
def pens(n, depth):
    return " | ".join("ink " + d for d in inks[:n]) + " depth=%d" % depth
want = {
    "text-mode": "true 1 normal", "editor-open": "1 true", "edit-open": "true",
    "draw-mode": "true 1 normal", "drawn": "2 ink 2 [5, 4] 4 100 #0060DF 2",
    "modes-off": "true 0", "saved": "2 2 false 2 2",
    "after-save-ink": "ink 2 [5, 4] 4 100 #0060DF", "canvas-after-save": "0 0",
    "moved": "true true", "moved-saved": "true false 2 2",
    "text-selected": "true (some true)", "ink-selected": "true (some true)",
    "deleted": "0 true true", "deleted-saved": "0 false 0 0",
    "after-delete-pixels": "0 255 255 255",
    # task 28.3 (D28 (1)): the pen settings change no drawing and add no undo step
    "pen-start": "4 100 #0060DF", "pen-same": pens(1, 2), "pen-colour": "4 100 #D70022" + kept,
    "pen-colour-stroke": pens(2, 3), "pen-thick": "8 100 #D70022" + kept,
    "pen-thick-stroke": pens(3, 4), "pen-opacity": "8 50 #D70022" + kept,
    "pen-opacity-stroke": pens(4, 6), "pen-off-on": "3 100 #058B00" + kept,
    "pen-off-on-stroke": pens(5, 7), "pen-older-selected": "true",
    "pen-older": "6 75 #D76E00" + kept, "pen-older-stroke": pens(6, 8),
    "pen-saved": pens(6, 0) + " 6 6 6", "pen-saved-selected": "true",
    "pen-saved-change": "2 50 #8000D7" + kept,
    "pen-saved-stroke": "ink 1 [3] 2 50 #8000D7 depth=1 7 true", "pen-undo": "true false depth=0",
}
# task 9.r5: without a substitute Helvetica the saved free text is drawn on the canvas
if v.get("subst") != "true": want["canvas-after-save"] = "1 0"
errs = ["editors %s: %r, expected %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
starts = {"text-added": ("1 text Hello text ", " 10 #000000 1 0"),
          "text-edited": ("text Edited text ✓ ", " 10 #000000 true"),
          "text-styled": ("text Edited text ✓ ", " 20 #D70022 20"),
          "after-save-text": ("text Edited text ✓ ", " 20 #D70022")}
for k, (a, b) in starts.items():
    x = v.get(k, "")
    if not (x.startswith(a) and x.endswith(b)):
        errs.append("editors %s: %r, expected %r...%r" % (k, x, a, b))
if v.get("subst") == "true" and v.get("text-pixels") != "true":
    errs.append("editors: the saved free text is not painted")
px = [int(t) for t in v.get("ink-px", "255 255 255").split()]
if not (px[2] > 150 and px[0] < 100):
    errs.append("editors: the saved stroke is not blue: %r" % v.get("ink-px"))
for e in errs: print("FAIL: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-editors/editors.txt" || fail=1
for f in "$work/out-editors/editors1.pdf" "$work/editors/text.pdf"; do
  if command -v qpdf >/dev/null 2>&1; then
    qpdf --check "$f" >/dev/null 2>&1 || { echo "FAIL: qpdf --check $f" >&2; fail=1; }
  else echo "viewer-smoke: qpdf missing, check skipped"; fi
done
for pair in "text.pdf out-editors/editors1.pdf" "out-editors/editors1.pdf editors/text.pdf"; do
  set -- $pair
  cmp_prefix "$work/$1" "$work/$2" \
    || { echo "FAIL: $1 is not a prefix of $2" >&2; fail=1; }
done
if command -v mutool >/dev/null 2>&1; then
  mutool draw -q -r 72 -c rgb -F pnm -o "$work/out-editors/mutool.ppm" "$work/out-editors/editors1.pdf" 1
  python3 -I -c '
import sys
d = open(sys.argv[1], "rb").read()
parts, i = [], 0
while len(parts) < 4:
    while d[i:i+1].isspace(): i += 1
    j = i
    while not d[j:j+1].isspace(): j += 1
    parts.append(d[i:j]); i = j
i += 1
w, h = int(parts[1]), int(parts[2])
px = d[i:]
v = dict(l.split(": ", 1) for l in open(sys.argv[2], encoding="utf-8").read().splitlines() if ": " in l)
x0, y0, x1, y1 = (float(t) for t in v["text-box"].split())
red = n = 0
for y in range(int(792 - y1), int(792 - y0)):
    for x in range(int(x0), int(x1)):
        k = 3 * (y * w + x); r, g, b = px[k], px[k + 1], px[k + 2]; n += 1
        if r > 150 and g < 90 and b < 110: red += 1
mx, my = (float(t) for t in v["ink-mid"].split())
blue = 0
for y in range(int(792 - my) - 1, int(792 - my) + 2):
    for x in range(int(mx) - 1, int(mx) + 2):
        k = 3 * (y * w + x)
        if px[k + 2] > 150 and px[k] < 100: blue += 1
print("mutool: %d/%d red pixels in the text box, %d/9 blue at the stroke" % (red, n, blue))
sys.exit(0 if red > 20 and blue >= 5 else 1)
' "$work/out-editors/mutool.ppm" "$work/out-editors/editors.txt" || { echo "FAIL: mutool does not show the free text and the strokes" >&2; fail=1; }
else echo "viewer-smoke: mutool missing, check skipped"; fi

case_begin "1k view modes"
# 1k. View modes (task 9.3) on a three-page text PDF (Helvetica, substitute fonts off: white
# pages): `Alpha` on page 1, `Bravo` on page 2 (y 400), `zebra` on page 3. Every mode through its
# View menu entry (LEANPDF_VIEWER_SMOKE_MODE=modes, `Viewer.Smoke.smokeModes`).
python3 -I -c '
import sys
pages = [b"BT /F1 18 Tf 72 700 Td (Alpha on page one) Tj ET\n",
         b"BT /F1 18 Tf 72 400 Td (Bravo on page two) Tj ET\n",
         b"BT /F1 18 Tf 72 700 Td (A zebra on page three) Tj ET\n"]
n = len(pages)
objs = [b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [%s] /Count %d >>" % (b" ".join(b"%d 0 R" % (3 + 2 * i) for i in range(n)), n)]
for i, c in enumerate(pages):
    objs.append(b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents %d 0 R "
                b"/Resources << /Font << /F1 %d 0 R >> >> >>" % (4 + 2 * i, 3 + 2 * n))
    objs.append(b"<< /Length %d >>\nstream\n" % len(c) + c + b"endstream")
objs.append(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
out = bytearray(b"%PDF-1.4\n")
offs = []
for i, body in enumerate(objs, start=1):
    offs.append(len(out))
    out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
x = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
out += b"".join(b"%010d 00000 n \n" % o for o in offs)
out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
open(sys.argv[1], "wb").write(out)
' "$work/modes.pdf"
mkdir -p "$work/out-modes"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=modes run_viewer "$work/out-modes" "$work/modes.pdf"
cat "$work/out-modes/modes.txt"
python3 -I -c '
import sys
v = dict(l.split(": ", 1) for l in open(sys.argv[1], encoding="utf-8").read().splitlines()
         if ": " in l)
yellow = "255 255 152"
want = {
    "frames-single": "1",
    "scroll-var": "vertical", "frames-continuous": "3", "slots-continuous": "1,2,3",
    "wheel-pages-seen": "1,2,3", "wheel-monotone": "true", "page-at-end": "3",
    "page-after-home": "1 1", "page-after-next": "2 2", "zoom-anchor": "true 2",
    "sel-page": "2", "marks": "[2]", "hl-continuous": yellow,
    "page-after-find": "3 3", "hit-in-view": "true",
    "spread-var": "odd", "cfacing-rows": "true", "hl-cfacing": yellow,
    "facing-frames": "2 1,2 1", "hl-facing": yellow,
    "facing-next": "3 3 3", "facing-next-state": "disabled", "facing-next-at-end": "3",
    "facing-prev": "1 1,2", "facing-wheel": "3 3", "facing-wheel-up": "1 1,2",
    "even-first": "1 1", "even-next": "2 2,3", "even-next-state": "disabled", "hl-even": yellow,
    "single-again": "2 2 1",
}
errs = ["%s: %r, expected %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
# The place of the hit on its page, then the document-wide count (task 19.8; its exact form
# depends on how many pages are indexed by then).
fs = v.get("find-status", "")
if not (fs.startswith("\"zebra\": hit 1/1 on page 3, ") and " in the document" in fs):
    errs.append("find-status: %r" % fs)
if "error" in v: errs.append("smoke step failed: %s" % v["error"])
try:
    rh, ch = map(int, v["region-vs-canvas"].split())
    if rh < 3 * ch: errs.append("the continuous scroll region is not three pages high: %d" % rh)
    if int(v["wheel-notches"]) < 10: errs.append("the wheel went through the document too fast")
    if v["wheel-end"].split()[1] not in ("1.0", "1"): errs.append("the wheel did not reach the end")
    if v["y-after-home"].split()[0] not in ("0.0", "0"): errs.append("Home did not go to the top")
    if not 2 <= int(v["max-photos"]) <= 3: errs.append("photos kept: %s" % v["max-photos"])
except (KeyError, ValueError) as e:
    errs.append("missing or bad value: %r" % e)
for e in errs: print("FAIL: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-modes/modes.txt" || fail=1

case_begin "29.13b Tcl environment variables"
# 29.13b. Tcl runs script files that these variables choose, the first ones before the shim has
#     deleted `exec`. Each folder holds what Tcl would look for there; each script creates a file. One
#     run for each variable, because the first script that runs could keep the next from being read.
tclenv="$work/tclenv"
mkdir -p "$tclenv/tcl" "$tclenv/tk" "$tclenv/path" "$tclenv/tm"
mark() { echo "close [open {$tclenv/ran-$1} w]"; }
mark TCL_LIBRARY > "$tclenv/tcl/init.tcl"
mark TK_LIBRARY > "$tclenv/tk/tk.tcl"
{ echo "# Tcl autoload index file, version 2.0"; mark TCLLIBPATH; } > "$tclenv/path/tclIndex"
mark TCLLIBPATH > "$tclenv/path/pkgIndex.tcl"
mark TCL9_0_TM_PATH > "$tclenv/tm/msgcat-1.99.tm"
for setting in "TCL_LIBRARY=$tclenv/tcl" "TK_LIBRARY=$tclenv/tk" "TCLLIBPATH=$tclenv/path" \
    "TCL9_0_TM_PATH=$tclenv/tm"; do
  name="${setting%%=*}"
  if ! (export "$setting"; run_viewer "$work/out-tclenv-$name" "$work/two.pdf") > "$tclenv/log" 2>&1; then
    cat "$tclenv/log" >&2
    echo "FAIL: the viewer does not work with $name set" >&2; fail=1
  fi
  if [ -e "$tclenv/ran-$name" ]; then echo "FAIL: $name chose a script that ran in the viewer" >&2; fail=1; fi
done
echo "Tcl environment variables: $(find "$tclenv" -name 'ran-*' | wc -l | tr -d ' ') of 4 chosen scripts ran"

case_begin "1l lockdown"
# 1l. Tcl lockdown (task 8.7; LEANPDF_VIEWER_SMOKE_MODE=lockdown): HOME holds a hostile
#     ~/.Xdefaults (script-valued resources that would create the file `pwned`), and a second
#     Tk interpreter on the same display tries `send` into the viewer. Without the test hook
#     the viewer has no `send` command, is not in `winfo interps`, every send fails, and the
#     resources reach no widget; with LEANPDF_VIEWER_DRIVE=1 the send works (the corpus
#     driver's path; on X11 a synchronous send answered by the viewer also counts, task
#     10.c2). The other interpreter also checks that it got the hostile resources
#     itself (so the guard, not a missing resource file, is what the test sees).
#     Task 17.6, the belt: after start-up the interpreter has no `socket`, `exec` or `send`
#     (with the drive hook only `send` is left), still has `open` and `file`, and on X11 Tk's
#     own file dialog, scripted, returns the opened document (`dialog-pick`).
#     Task 28.c11: on macOS a send needs the user's permission for this copy of viewer-test (System
#     Settings, Privacy & Security, Automation), and the first one shows a question on the user's
#     screen. A background run never causes that question: the control first asks macOS whether the
#     permission is there (ae-permission.py) and is skipped when it is not.
#     LEANPDF_SMOKE_FOREGROUND=1 sends anyway, so that the user can answer.
lockwish=""
for w in wish9.0 wish; do
  if command -v "$w" >/dev/null; then lockwish="$w"; break; fi
done
if [ -z "$lockwish" ]; then
  echo "viewer-smoke: wish missing, lockdown case skipped"
  skip_case "19.m5 open transitions" "wish missing"
else
  # ae-permission.py PID: whether this program may send Tcl scripts (the Apple event misc/dosc) to
  # the process PID: 0 yes, -1743 the user refused, -1744 macOS would have to ask. Never asks.
  cat > "$work/ae-permission.py" <<'PY'
import ctypes, sys
code = lambda s: int.from_bytes(s, "big")
lib = ctypes.CDLL("/System/Library/Frameworks/CoreServices.framework/CoreServices")
u32, ptr = ctypes.c_uint32, ctypes.c_void_p
lib.AECreateDesc.argtypes = [u32, ptr, ctypes.c_long, ptr]
lib.AECreateDesc.restype = ctypes.c_int16
ask = lib.AEDeterminePermissionToAutomateTarget
ask.argtypes = [ptr, u32, u32, ctypes.c_ubyte]
ask.restype = ctypes.c_int32
target = ctypes.create_string_buffer(16)  # an AEDesc (12 bytes)
pid = ctypes.c_int32(int(sys.argv[1]))
if lib.AECreateDesc(code(b"kpid"), ctypes.byref(pid), 4, target) != 0: sys.exit("no address for the process")
print(ask(target, code(b"misc"), code(b"dosc"), 0))
PY
  cat > "$work/attacker.tcl" <<'TCL'
wm withdraw .
lassign $argv dir plat
namespace eval ::leanpdf {}
set t0 [clock milliseconds]
while {![file exists $dir/up] && [clock milliseconds] - $t0 < 40000} { after 50 }
set f [open $dir/attack.txt w]
entry .ctl
puts $f "control-resources: [.ctl cget -validate] [.ctl cget -validatecommand]"
.ctl configure -validate none
puts $f "interps: [winfo interps]"
set ok 0
# The viewer started with LEANPDF_VIEWER_DRIVE=1 reports its unique application name in
# lockdown.txt (task 10.19): the control sends to exactly that one, asynchronously (a send the
# viewer never services blocks until it exits), and the viewer proves the script ran by
# creating $dir/sent; the attacker polls for the file. Without it (the lockdown run) every
# registered interpreter (X11: the display is the test's own) or, on Aqua, only the usual names
# (`winfo interps` there lists every Tk interpreter of the user, including other runs' and
# foreign programs, which must not be sent scripts) are tried.
set vname ""
catch {
  set lf [open $dir/lockdown.txt]
  foreach l [split [read $lf] "\n"] {
    if {[string match "appname: *" $l]} { set vname [string range $l 9 end] }
  }
  close $lf
}
# Reuse the drive control's uniquely named test window for 19.m5. Answer each File > Open
# dialog via the smoke hook, so all three opens go through the viewer's normal grant path.
proc checkTransitions {viewer dir log} {
  foreach name {broken garbage plain} {
    send $viewer [list set ::leanpdf::autoPath $dir/$name.pdf]
    lassign [send $viewer {
      .menubar.file invoke Open...
      set ::leanpdf::autoPath {}
      list [wm title .] [.status cget -text] [.c itemcget openerr -text]
    }] title status message
    puts $log "$name: $title | $status | $message"
    if {$name ne "broken" && [regexp {; (repaired|encrypted) } $status]} {
      error "$name retained file flags"
    }
    switch $name {
      broken {
        if {$title ne "broken.pdf (repaired) - page 1/1 - LeanPDF" ||
            ![string match {*; repaired (*} $status] || $message ne ""} {
          error "missing repair flag or unexpected page error"
        }
      }
      garbage {
        if {$title ne "LeanPDF" || ![string match {*garbage.pdf could not be opened.*} $status] ||
            ![string match {garbage.pdf could not be opened.*is damaged or is not a PDF file*} $message]} {
          error "failed open did not clear the title and show the error on the page"
        }
      }
      plain {
        if {$title ne "plain.pdf - page 1/1 - LeanPDF" ||
            ![string match {*plain.pdf: page 1/1,*} $status] || $message ne ""} {
          error "plain file did not replace the failure"
        }
      }
    }
  }
}
set permission 0
if {$vname ne "" && $plat eq "aqua"} {
  if {[catch {exec python3 -I [file dirname [info script]]/ae-permission.py [lindex [split $vname -] end]} permission]} {
    set permission "unknown: [string map {\n { }} $permission]"
  }
  puts $f "send-permission: $permission"
}
if {$permission in {-1743 -1744} && !([info exists env(LEANPDF_SMOKE_FOREGROUND)] && $env(LEANPDF_SMOKE_FOREGROUND) eq "1")} {
  # No send: it would show a question on the user's screen, or the user has refused.
} elseif {$vname ne ""} {
  set t1 [clock milliseconds]
  set code [catch {send -async $vname "close \[open $dir/sent w\]; set ::leanpdf::lockSent 1"} r]
  puts $f "send-async $vname: $code $r"
  # Task 10.c2: on X11 an asynchronous send is a property change that sits in Xlib's output
  # buffer until the client flushes it; `after 50` alone never does, `update` does.
  update
  while {![file exists $dir/sent] && [clock milliseconds] - $t1 < 15000} { after 50; update }
  puts $f "sent-file: [file exists $dir/sent] after [expr {[clock milliseconds] - $t1}] ms"
  if {[file exists $dir/sent]} { incr ok } elseif {$plat ne "aqua"} {
    # X11 (task 10.c1 diagnostic, 10.c2 control): a synchronous send that comes back from the
    # viewer with its Tk version and application name also proves that a send reaches the
    # viewer (it ran the script); otherwise its error says why the viewer refused (Tk ignores
    # sends when the X server's host list lets other hosts in: "X server insecure"). One the
    # viewer never services returns once it exits (at most ~20 s).
    flush $f
    set code [catch {send $vname {list [package provide Tk] [tk appname]}} r]
    puts $f "send-sync $vname: $code $r"
    if {$code == 0 && [lindex $r 1] eq $vname} { incr ok; puts $f "send-sync-ok: 1" }
  }
  if {$ok} {
    if {[catch {checkTransitions $vname $dir $f} err]} {
      puts $f "transitions failed: $err"
    } else {
      puts $f "transitions passed"
    }
  }
} else {
  set cands [expr {$plat eq "aqua" ? {tk viewer leanpdf} : [concat [winfo interps] tk viewer leanpdf]}]
  foreach i [lsort -unique $cands] {
    if {$i eq [tk appname]} continue
    set code [catch {send $i {set ::leanpdf::lockSent 1}} r]
    puts $f "send $i: $code $r"
    if {$code == 0} { incr ok }
  }
}
puts $f "sends-ok: $ok"
close $f
close [open $dir/attacked w]
exit
TCL
  # lock_run DIR [ENV...]: the viewer (smoke mode lockdown) and the attacker on one display.
  lock_run() {
    local d="$1"; shift
    mkdir -p "$d/home"
    cat > "$d/home/.Xdefaults" <<XD
*Entry.validate: all
*Entry.validateCommand: exec touch $d/pwned
*TEntry.validate: all
*TEntry.validateCommand: exec touch $d/pwned
*Menu.postCommand: exec touch $d/pwned
*Menu.tearOffCommand: exec touch $d/pwned
*takeFocus: exec touch $d/pwned
*Entry.textVariable: ::leanpdf::btn(cmd,.bar.save)
*Toplevel.container: 1
XD
    # X11 (task 10.c1): Tk executes a received send only when the X server is "secure" (access
    # control on, no host-based entries but SI:localuser/localgroup). The test's own server
    # gets its host list printed (xhost.txt) and cleared of other entries first; the
    # lockdown run's expectations do not depend on it (its viewer has no send at all).
    env HOME="$d/home" LEANPDF_VIEWER_SMOKE="$d" LEANPDF_VIEWER_SMOKE_MODE=lockdown "$@" \
      timeout "$((60 * tscale))" "${wrap[@]}" bash -c '
        if [ "$6" != aqua ] && command -v xhost >/dev/null 2>&1; then
          { echo "before:"; xhost; } > "$5/xhost.txt" 2>&1
          xhost - >/dev/null 2>&1
          xhost 2>/dev/null | tail -n +2 | while read -r h; do
            case "$h" in
              SI:localuser:*|SI:localgroup:*|"") ;;
              *) xhost "-$(printf %s "${h%%:*}" | tr "[:upper:]" "[:lower:]"):${h#*:}" >/dev/null 2>&1 ;;
            esac
          done
          { echo "after:"; xhost; } >> "$5/xhost.txt" 2>&1
        fi
        "$1" "$2" & v=$!; "$3" "$4" "$5" "$6"; wait $v' _ \
      "$viewer" "$work/two.pdf" "$lockwish" "$work/attacker.tcl" "$d" "$platform"
  }
  # aqua_send_works: two plain wish processes, one asynchronous send between them (15 s).
  aqua_send_works() {
    local b="$work/send-base"
    rm -rf "$b"; mkdir -p "$b"
    cat > "$b/srv.tcl" <<'TCL'
wm withdraw .
tk appname leanpdf-send-baseline
close [open [lindex $argv 0]/up w]
after 20000 exit
TCL
    cat > "$b/cli.tcl" <<'TCL'
wm withdraw .
set d [lindex $argv 0]
set t0 [clock milliseconds]
while {![file exists $d/up] && [clock milliseconds] - $t0 < 10000} { after 50 }
catch {send -async leanpdf-send-baseline "close \[open $d/got w\]"}
set t0 [clock milliseconds]
while {![file exists $d/got] && [clock milliseconds] - $t0 < 15000} { after 50 }
exit
TCL
    "$lockwish" "$b/srv.tcl" "$b" & local sv=$!
    "$lockwish" "$b/cli.tcl" "$b"
    kill "$sv" 2>/dev/null || true
    wait "$sv" 2>/dev/null || true
    [ -e "$b/got" ]
  }
  lock_run "$work/out-lock" || { echo "FAIL: lockdown run failed" >&2; fail=1; }
  cat "$work/out-lock/lockdown.txt" "$work/out-lock/attack.txt" 2>/dev/null || true
  python3 -I -c '
import os, sys
d = sys.argv[1]
def kv(name):
    try:
        text = open(os.path.join(d, name), encoding="utf-8").read()
    except FileNotFoundError:
        return {}
    return dict(l.split(": ", 1) for l in text.splitlines() if ": " in l)
v, a = kv("lockdown.txt"), kv("attack.txt")
want = {"send-command": "[]", "pg-validate": "[none] []", "more-postcommand": "[]",
        "root-takefocus": "[]", "probe-entry": "[none] [] [] []", "probe-menu": "[] []",
        "probe-toplevel": "[] [] [0]", "attacked-file": "true",
        "belt-left": "[]", "belt-kept": "[open, file]",
        "dialog-pick": "skipped" if sys.argv[2] == "aqua" else "two.pdf"}
errs = ["%s: %r, expected %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
if "error" in v: errs.append("smoke step failed: %s" % v["error"])
if a.get("sends-ok") != "0": errs.append("a send into the viewer worked: %r" % a)
if not a.get("control-resources", "").startswith("all exec touch"):
    errs.append("the hostile resources were not loaded (control): %r" % a.get("control-resources"))
if sys.argv[2] == "aqua":
    # On Tk Aqua `winfo interps` lists every Tk interpreter of the user, not of one display,
    # so other Tk programs may appear. Every send must fail as "no application" or inside an
    # interpreter without ::leanpdf (not a viewer: the viewer always has that namespace).
    for k, r in a.items():
        if k.startswith("send ") and not (r.startswith("1 no application named")
                or r.startswith("1 can\x27t set \"::leanpdf::lockSent\": parent namespace doesn\x27t exist")):
            errs.append("%s: %r (a registered viewer?)" % (k, r))
elif a.get("interps", "").split() not in ([], ["attacker.tcl"]):
    errs.append("the viewer is still registered: %r" % a.get("interps"))
if os.path.exists(os.path.join(d, "pwned")): errs.append("a hostile resource ran (pwned exists)")
for e in errs: print("FAIL: lockdown: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-lock" "$platform" || fail=1
  mkdir -p "$work/out-drive"
  cp SRC/TEST/golden/header/broken-startxref.pdf "$work/out-drive/broken.pdf"
  printf 'this is not a PDF\n' > "$work/out-drive/garbage.pdf"
  cp SRC/TEST/golden/header/minimal-valid.pdf "$work/out-drive/plain.pdf"
  lock_run "$work/out-drive" LEANPDF_VIEWER_DRIVE=1 || { echo "FAIL: drive-hook run failed" >&2; fail=1; }
  cat "$work/out-drive/attack.txt" 2>/dev/null || true
  # Task 17.6: the drive hook keeps only `send` of the belt's commands.
  grep '^belt-left: ' "$work/out-drive/lockdown.txt" 2>/dev/null || true
  grep -qx 'belt-left: \[send\]' "$work/out-drive/lockdown.txt" 2>/dev/null \
    || { echo "FAIL: with LEANPDF_VIEWER_DRIVE=1 the belt did not keep exactly send" >&2; fail=1; }
  [ ! -f "$work/out-drive/xhost.txt" ] || sed 's/^/xhost: /' "$work/out-drive/xhost.txt"
  if ! grep -q '^sends-ok: [1-9]' "$work/out-drive/attack.txt" 2>/dev/null; then
    # The control failed, or macOS has no permission for it (send-permission, above).
    # If Tk Aqua cannot deliver a send between two plain wish processes
    # either (task 10.19: AppleEvents are not dispatched in a session with a locked screen),
    # the control is inconclusive in this session: skipped, not failed. Any other failure
    # stays one.
    if [ "$platform" = aqua ] && [ "${LEANPDF_SMOKE_FOREGROUND:-}" != 1 ] \
        && grep -qxE 'send-permission: -174[34]' "$work/out-drive/attack.txt" 2>/dev/null; then
      skip_case "1l drive control" "macOS has no permission to send to this copy of viewer-test; LEANPDF_SMOKE_FOREGROUND=1 lets it ask the user"
    elif [ "$platform" = aqua ] && ! aqua_send_works; then
      skip_case "1l drive control" "Tk Aqua send does not deliver between two plain wish processes in this session (locked screen?)"
    else
      echo "FAIL: with LEANPDF_VIEWER_DRIVE=1 send does not reach the viewer" >&2; fail=1
    fi
  fi
  [ ! -e "$work/out-drive/pwned" ] || { echo "FAIL: a hostile resource ran with the hook" >&2; fail=1; }
  if grep -q '^sends-ok: [1-9]' "$work/out-drive/attack.txt" 2>/dev/null; then
    case_begin "19.m5 open transitions"
    grep -qx 'transitions passed' "$work/out-drive/attack.txt" \
      || { echo "FAIL: repaired → failed → plain in one window" >&2; fail=1; }
  else
    skip_case "19.m5 open transitions" "Tk drive control unavailable"
  fi
fi

case_begin "1m async"
# 1m. Non-blocking rendering (task 8.8; LEANPDF_VIEWER_SMOKE_MODE=async, no event waits for a
#     render): page 1 of the generated PDF strokes 3000 curves and takes the renderer seconds.
#     While it renders the window shows the placeholder, a 20 ms Tcl timer keeps firing, a
#     zoom change returns at once, and End shows the light page 2 (page field 2) while page 1
#     still renders; the render for the old zoom is discarded (stale) and page 1 finally shows
#     at the new zoom. Since task 12.2c the renders go through the document worker, one at a
#     time: the old zoom's render is cancelled (the worker killed and restarted), so "during"
#     may count one render instead of two, and page 2 preempts page 1's render.
python3 -I "$here/viewer-smoke-pdf.py" --slow 3000 "$work/slow.pdf"
LEANPDF_VIEWER_SMOKE_MODE=async run_viewer "$work/out-async" "$work/slow.pdf" \
  || { echo "FAIL: async run failed" >&2; fail=1; }
cat "$work/out-async/async.txt" 2>/dev/null || true
python3 -I -c '
import re, sys
try:
    t = open(sys.argv[1], encoding="utf-8").read()
except FileNotFoundError:
    t = "error: no async.txt"
v = dict(l.split(": ", 1) for l in t.splitlines() if ": " in l)
errs = []
def need(cond, msg):
    if not cond: errs.append(msg)
def num(k, rx, i=1):
    m = re.search(rx, v.get(k, ""))
    return int(m.group(i)) if m else -1
if "error" in v: errs.append("smoke step failed: %s" % v["error"])
need(re.match(r"page 1 photo false jobs [1-9]\d* placeholders 1$", v.get("start", "")),
     "no placeholder while page 1 renders: %r" % v.get("start"))
need(0 <= num("zoom-event-ms", r"(\d+)") < 250, "the zoom event blocked: %r" % v.get("zoom-event-ms"))
need(v.get("after-zoom") == "jobs 2 photo false placeholders 1",
     "after zoom: %r (expected the old and the new render running)" % v.get("after-zoom"))
need(num("ticks", r"(\d+)") >= 5, "the timer did not run while rendering: %r" % v.get("ticks"))
need(re.match(r"jobs [12] photo false placeholders 1$", v.get("during", "")), "during: %r" % v.get("during"))
need(0 <= num("end-event-ms", r"(\d+)") < 250, "End blocked: %r" % v.get("end-event-ms"))
need(re.match(r"page 2 field 2 photo true slow-jobs [1-9]", v.get("page2", "")),
     "page 2 not shown while page 1 renders: %r" % v.get("page2"))
need(0 <= num("home-event-ms", r"(\d+)") < 250, "Home blocked: %r" % v.get("home-event-ms"))
need(num("final", r"stale (\d+)") >= 1, "no stale render discarded: %r" % v.get("final"))
need(re.match(r"page 1 jobs 0 ", v.get("final", "")), "final: %r" % v.get("final"))
m = re.match(r"(\d+)x(\d+) slot (\d+)x(\d+)$", v.get("final-photo", ""))
need(m and m.group(1) == m.group(3) and m.group(2) == m.group(4),
     "page 1 photo does not match its slot (new zoom): %r" % v.get("final-photo"))
need("rendered in" in v.get("status", ""), "status: %r" % v.get("status"))
need("done" in t, "the run did not finish")
for e in errs: print("FAIL: async: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-async/async.txt" || fail=1

case_begin "1n m9"
# 1n. The consolidated Phase 9 / M9 run (task 9.6; LEANPDF_VIEWER_SMOKE_MODE=m9, then =m9-reopen
#     in a fresh process; `Viewer.Smoke.smokeM9`): menubar entries; toolbar page box, arrows and zoom
#     drop-down; the wheel alone reads the document end to end in single, continuous, facing and
#     continuous facing mode (every spread passed in order, the page box ends on the last
#     page's spread, the view at its bottom); the selection bubble's Highlight on the first
#     five-letter word, a note, Add text (red) and Draw (blue); Ctrl+S, File → Close, reopened
#     from disk: the four marks equal and drawn by the renderer (pixels); XFDF export, every
#     mark deleted (no colour left), import brings the same four back; a second process on
#     the saved file restores them (pixels) and shows the free text on screen before any click,
#     with and without substitute fonts (task 9.r5); qpdf --check, the original a byte prefix, and
#     `mutool draw` shows all four. Runs on two generated fixtures (3 and 4 pages: an odd and
#     an even last spread) and on real papers: LEANPDF_SMOKE_PAPERS (space-separated paths),
#     default SRC/TEST/corpus/files/arxiv-1706.03762.pdf when present (git-ignored; skipped otherwise).
m9_fixture() {  # m9_fixture OUT NPAGES
  python3 -I -c '
import sys
n = int(sys.argv[2])
words = ["Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot"]
pages = [b"BT /F1 18 Tf 72 700 Td (%s on page %d of the fixture) Tj ET\n" % (words[i % 6].encode(), i + 1)
         for i in range(n)]
objs = [b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [%s] /Count %d >>" % (b" ".join(b"%d 0 R" % (3 + 2 * i) for i in range(n)), n)]
for i, c in enumerate(pages):
    objs.append(b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents %d 0 R "
                b"/Resources << /Font << /F1 %d 0 R >> >> >>" % (4 + 2 * i, 3 + 2 * n))
    objs.append(b"<< /Length %d >>\nstream\n" % len(c) + c + b"endstream")
objs.append(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
out = bytearray(b"%PDF-1.4\n")
offs = []
for i, body in enumerate(objs, start=1):
    offs.append(len(out))
    out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
x = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
out += b"".join(b"%010d 00000 n \n" % o for o in offs)
out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
open(sys.argv[1], "wb").write(out)
' "$1" "$2"
}
# m9_case NAME SOURCE: the whole M9 sequence on a copy of SOURCE in $work/m9-NAME.
m9_case() {
  local d="$work/m9-$1" src="$2"
  mkdir -p "$d/out" "$d/out2"
  cp "$src" "$d/$1.pdf"
  echo "viewer-smoke: M9 run on $1 ($(basename "$src"))"
  LEANPDF_VIEWER_SMOKE_MODE=m9 run_viewer "$d/out" "$d/$1.pdf" || { echo "FAIL: m9 $1: run failed" >&2; fail=1; }
  if ! cmp -s "$src" "$d/$1.pdf"; then
    LEANPDF_VIEWER_SMOKE_MODE=m9-reopen run_viewer "$d/out2" "$d/$1.pdf" \
      || { echo "FAIL: m9 $1: reopen run failed" >&2; fail=1; }
    # Task 9.r5: the saved free text must be visible on screen right after opening, before any
    # click — also without a substitute Helvetica (as on macOS without Ghostscript/TeX Gyre
    # fonts), where the renderer cannot paint its non-embedded font and the canvas draws it.
    mkdir -p "$d/out3"
    LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=m9-reopen run_viewer "$d/out3" "$d/$1.pdf" \
      || { echo "FAIL: m9 $1: reopen run without substitute fonts failed" >&2; fail=1; }
    for o in out2 out3; do
      st=$(sed -n 's/^screen-text: //p' "$d/$o/m9-reopen.txt" 2>/dev/null)
      echo "viewer-smoke: m9 $1 ($o) screen-text: $st"
      case "$st" in
        skipped*) echo "viewer-smoke: ImageMagick import missing, screen check skipped" ;;
        *) [ "${st%% *}" -ge 3 ] 2>/dev/null \
             || { echo "FAIL: m9 $1 ($o): reopened free text not visible on screen: $st" >&2; fail=1; } ;;
      esac
      # still visible after rotating (90°, back) and in vertical / single page mode (the
      # Page Width and page-change shots are reported only: the box may be scrolled away)
      sa=$(sed -n 's/^screen-after: //p' "$d/$o/m9-reopen.txt" 2>/dev/null)
      echo "viewer-smoke: m9 $1 ($o) screen-after: $sa"
      for k in rot90 rot0 vertical single; do
        v=$(printf '%s\n' "$sa" | tr ' ' '\n' | sed -n "s/^$k=\([0-9a-z]*\)\/.*/\1/p")
        case "$v" in
          skipped) ;;
          *) [ "${v:-0}" -ge 3 ] 2>/dev/null \
               || { echo "FAIL: m9 $1 ($o): free text not visible on screen after $k: $v" >&2; fail=1; } ;;
        esac
      done
    done
  fi
  cat "$d/out/m9.txt" "$d/out2/m9-reopen.txt" 2>/dev/null | grep -v '^saved-status' || true
  python3 -I -c '
import sys
def kv(p):
    try:
        t = open(p, encoding="utf-8").read()
    except FileNotFoundError:
        return {"error": "missing %s" % p}
    return dict(l.split(": ", 1) for l in t.splitlines() if ": " in l)
name, v, r = sys.argv[1], kv(sys.argv[2]), kv(sys.argv[3])
errs = []
def need(c, msg):
    if not c: errs.append(msg)
for x in (v, r):
    if "error" in x: errs.append("smoke step failed: %s" % x["error"])
try:
    n = int(v.get("pages", "0"))
    need(n >= 2, "pages: %r" % v.get("pages"))
    want = {"menubar": ".menubar", "menus": "File,Edit,View,Go,Help", "arrow-next": "2", "arrow-prev": "1",
            "bubble": "float true", "bubble-highlight": "1 edit", "note": "2",
            "saved": "true false 4 4", "closed": "true 0 LeanPDF", "reopened": "true 4 4 false false",
            "canvas-items": "0 0 0", "export": "exported 4 mark(s) to m9.xfdf",
            "removed": "0 hl=0 note=0 text=0 ink=0", "back-to-single": "1 1",
            "import": "m9.xfdf: 4 imported, 0 already present, 0 skipped"}
    for k, w in want.items(): need(v.get(k) == w, "%s: %r, expected %r" % (k, v.get(k), w))
    need(v.get("menu-entries", "").endswith(" bad="), "menu entries: %r" % v.get("menu-entries"))
    last = v.get("pagebox-last", "").split()
    need(last[:1] == [str(n)], "page box Enter on the last page: %r" % v.get("pagebox-last"))
    need(v.get("pagebox-abc", "").split() == last[:2], "page box text did not revert: %r" % v.get("pagebox-abc"))
    need(v.get("pagebox-first", "").startswith("1 "), "page box back to 1: %r" % v.get("pagebox-first"))
    for k, lbl in (("zoom-width", "Page Width|"), ("zoom-fit", "Page Fit|"), ("zoom-auto", "Automatic Zoom|")):
        need(v.get(k, "").startswith(lbl), "%s: %r" % (k, v.get(k)))
    for mode, spreads in (("single", n), ("continuous", n), ("facing", (n - 1) // 2 + 1), ("cfacing", (n - 1) // 2 + 1)):
        w = dict(t.split("=", 1) for t in v.get("wheel-" + mode, "").split() if "=" in t)
        ok = (w.get("seen") == ",".join(str(i) for i in range(1, spreads + 1)) and
              w.get("spreads") == str(spreads) and w.get("monotone") == "true" and
              w.get("last") == "true" and w.get("bottom") == "true")
        need(ok, "the wheel did not read the document end to end in %s mode: %r" % (mode, v.get("wheel-" + mode)))
    t = v.get("text", "")
    need(t.startswith("3 text M9 text ") and t.endswith(" 16 #D70022"), "text: %r" % t)
    dr = v.get("draw", "")
    need(dr.startswith("4 ink 2 [5, 5] 4 100 ") and dr.endswith(" true"), "draw: %r" % dr)
    before = v.get("marks-before", "")
    need(before.count(" | ") == 3, "marks-before: %r" % before)
    for k, x in (("marks-reopened", v), ("marks-imported", v), ("marks (fresh process)", r)):
        got = x.get(k.split()[0])
        need(got == before, "%s differ: %r vs %r" % (k, got, before))
    need(r.get("restored") == "4 4 false", "fresh process restored: %r" % r.get("restored"))
    def px(s):
        return {a: int(b) for a, b in (t.split("=") for t in s.split())}
    for k, x in (("pixels-reopened", v), ("pixels", r)):
        p = px(x.get(k, "hl=0 note=0 text=0 ink=0"))
        need(p["hl"] >= 5 and p["note"] >= 5 and p["text"] >= 3 and p["ink"] >= 3,
             "%s: a mark is not drawn: %r" % (k, x.get(k)))
    need(px(v.get("imported-hl", "hl=0"))["hl"] >= 5, "imported highlight not drawn: %r" % v.get("imported-hl"))
    c = [int(t) for t in v.get("imported-canvas", "0 0 0").split()]
    need(all(x >= 1 for x in c), "imported note/text/drawing not on the canvas: %r" % c)
except (KeyError, ValueError, IndexError) as e:
    errs.append("missing or bad value: %r" % e)
for e in errs: print("FAIL: m9 %s: %s" % (name, e), file=sys.stderr)
sys.exit(1 if errs else 0)
' "$1" "$d/out/m9.txt" "$d/out2/m9-reopen.txt" || fail=1
  # Save wrote into the opened copy (task 9.r2); $src stays the original.
  cmp -s "$src" "$d/$1.pdf" && { echo "FAIL: m9 $1: nothing saved" >&2; fail=1; return; }
  if command -v qpdf >/dev/null 2>&1; then
    qpdf --check "$d/$1.pdf" >/dev/null 2>&1 || { echo "FAIL: m9 $1: qpdf --check" >&2; fail=1; }
  else echo "viewer-smoke: qpdf missing, check skipped"; fi
  cmp_prefix "$src" "$d/$1.pdf" \
    || { echo "FAIL: m9 $1: the original is not a prefix of the saved file" >&2; fail=1; }
  if command -v mutool >/dev/null 2>&1; then
    mutool draw -q -r 72 -c rgb -F pnm -o "$d/mutool.ppm" "$d/$1.pdf" 1
    python3 -I -c '
import sys
d = open(sys.argv[1], "rb").read()
parts, i = [], 0
while len(parts) < 4:
    while d[i:i+1].isspace(): i += 1
    j = i
    while not d[j:j+1].isspace(): j += 1
    parts.append(d[i:j]); i = j
i += 1
w, h = int(parts[1]), int(parts[2])
px = d[i:]
v = dict(l.split(": ", 1) for l in open(sys.argv[2], encoding="utf-8").read().splitlines() if ": " in l)
cx0, cy0, cx1, cy1 = (float(t) for t in v["cropbox"].split())
tests = {"hl": lambda r, g, b: r > 200 and g > 200 and b < 200,
         "note": lambda r, g, b: r > 200 and g > 200 and b < 200,
         "text": lambda r, g, b: r > 150 and g < 90 and b < 110,
         "ink": lambda r, g, b: b > 150 and r < 100}
need = {"hl": 5, "note": 5, "text": 3, "ink": 3}
got = {}
for part in v["boxes"].split(";"):
    kind, *nums = part.split()
    x0, y0, x1, y1 = (float(t) for t in nums)
    n = 0
    for y in range(max(0, int(cy1 - y1)), min(h, int(cy1 - y0) + 1)):
        for x in range(max(0, int(x0 - cx0)), min(w, int(x1 - cx0) + 1)):
            k = 3 * (y * w + x)
            if tests[kind](px[k], px[k + 1], px[k + 2]): n += 1
    got[kind] = n
print("mutool: coloured pixels per mark: %r" % got)
bad = [k for k in need if got.get(k, 0) < need[k]]
if bad: print("FAIL: mutool does not show %s" % bad, file=sys.stderr)
sys.exit(1 if bad else 0)
' "$d/mutool.ppm" "$d/out/m9.txt" || { echo "FAIL: m9 $1: mutool check" >&2; fail=1; }
  else echo "viewer-smoke: mutool missing, check skipped"; fi
}
m9_fixture "$work/m9three.pdf" 3
m9_fixture "$work/m9four.pdf" 4
m9_case three "$work/m9three.pdf"
m9_case four "$work/m9four.pdf"
m9papers="${LEANPDF_SMOKE_PAPERS-SRC/TEST/corpus/files/arxiv-1706.03762.pdf}"
for p in $m9papers; do
  if [ -f "$p" ]; then m9_case "paper-$(basename "$p" .pdf)" "$p"
  else echo "viewer-smoke: $p missing, M9 paper run skipped"; fi
done

case_begin "1o wheelflow"
# 1o. Wheel flow across page boundaries and the default view mode (task 9.r1;
#     LEANPDF_VIEWER_SMOKE_MODE=wheelflow, `Viewer.Smoke.smokeWheelFlow`), on the four-page M9 fixture
#     and the M9 papers, opened without LEANPDF_VIEWER_VIEW: the file opens in Vertical
#     Scrolling without spreads (state and View menu radio variables); then in single,
#     continuous, facing and continuous facing mode at Page Width, and single at Page Fit, a
#     trackpad-like burst of 12 px <TouchpadScroll> deltas with +-1 px sideways jitter and a
#     burst of third-notch <MouseWheel> deltas, 8 ms apart and never pausing, must reach page 5
#     (or the last page) without going back; the longest run of events that move nothing is at
#     most the page-turn push (a quarter view of trackpad travel on a page that fits, a notch
#     for the wheel) and zero in the vertical modes; no step jumps further than one event plus
#     the push carried onto a new page. Last (28.22), in the page and the vertical scroll mode at
#     400 % with the sidebar open: the canvas starts right of the sidebar, both edges of the page can
#     be scrolled into view, and one <TouchpadScroll> with both deltas moves both axes. Every burst
#     stops after 300 events that move nothing or 20 s, the run (150 s timeout) after 140 s with an `error:`
#     line; the viewer writes wheelflow.txt line by line and prints `wheelflow-progress:`
#     lines, and a failed run shows what it wrote and the end of its trace.
wheelflow_case() {  # wheelflow_case NAME PDF
  local d="$work/wheelflow-$1"
  if ! viewer_timeout=150 LEANPDF_VIEWER_VIEW= LEANPDF_VIEWER_SMOKE_MODE=wheelflow run_viewer "$d" "$2"; then
    echo "FAIL: wheelflow $1: run failed" >&2; fail=1
    [ ! -f "$d/wheelflow.txt" ] || sed "s/^/wheelflow $1 partial: /" "$d/wheelflow.txt" >&2
    [ ! -f "$d/wheelflow-trace.txt" ] || tail -n 5 "$d/wheelflow-trace.txt" | sed "s/^/wheelflow $1 trace: /" >&2
    return
  fi
  python3 -I -c '
import math, sys
name, path = sys.argv[1], sys.argv[2]
lines = open(path, encoding="utf-8").read().splitlines()
errs = []
v = dict(l.split(": ", 1) for l in lines if ": " in l)
if "error" in v: errs.append("smoke step failed: %s" % v["error"])
if v.get("default") != "scroll=vertical spread=none radio=vertical none continuous=1":
    errs.append("a fresh file is not in Vertical Scrolling: %r" % v.get("default"))
seen = 0
for l in lines:
    if not l.startswith("flow-"): continue
    seen += 1
    label, rest = l[5:].split(": ", 1)
    f = dict(t.split("=", 1) for t in rest.split())
    view = int(f["view"])
    pad = label.endswith("-pad")
    vertical = label.startswith("continuous")
    step = 12 if pad else math.ceil(view / 30) + 1
    stall_max = 0 if vertical else (math.ceil(view / 4 / 12) + 1 if pad else 3)
    step_max = step if vertical else 2 * step
    if f["reached"] != "true": errs.append("%s stopped on page %s after %s events in %s ms (stopped=%s)" % (label, f["page"], f["events"], f["ms"], f.get("stopped")))
    if f["back"] != "0": errs.append("%s went backwards %s times" % (label, f["back"]))
    if int(f["max-stall"]) > stall_max: errs.append("%s stalled for %s events (max %d)" % (label, f["max-stall"], stall_max))
    if int(f["max-step"]) > step_max: errs.append("%s jumped %s px (max %d)" % (label, f["max-step"], step_max))
    print("wheelflow %s: %s" % (name, l))
if seen != 10: errs.append("expected 10 bursts, got %d (%r)" % (seen, lines[:3]))
for label in ("single", "continuous"):
    l = v.get("area-" + label, "")
    print("wheelflow %s: area-%s: %s" % (name, label, l))
    f = {k: int(x) for k, x in (t.split("=", 1) for t in l.split())}
    if not f: errs.append("no line area-%s" % label); continue
    if f["sidebar"] != 1 or f["beside"] < 0: errs.append("%s: the page area is not beside the sidebar: %s" % (label, l))
    if f["page"] <= f["view"]: errs.append("%s: the page is not wider than its area at 400 %%: %s" % (label, l))
    if f["left"] < 1 or f["right"] < 1: errs.append("%s: an edge of the page cannot be reached: %s" % (label, l))
    if abs(f["dx"] - 30) > 1 or abs(f["dy"] - 20) > 1: errs.append("%s: a diagonal gesture of 30 x 20 px moved the view by %d x %d" % (label, f["dx"], f["dy"]))
for e in errs: print("FAIL: wheelflow %s: %s" % (name, e), file=sys.stderr)
sys.exit(1 if errs else 0)
' "$1" "$d/wheelflow.txt" || fail=1
}
wheelflow_case four "$work/m9four.pdf"
for p in $m9papers; do
  if [ -f "$p" ]; then wheelflow_case "paper-$(basename "$p" .pdf)" "$p"; fi
done

case_begin "1p keys"
# 1p. Platform keys and the icon (task 9.r3, LEANPDF_VIEWER_SMOKE_MODE=keys, `Viewer.Smoke.smokeKeys`)
#     on the text PDF, twice: as installed here (X11: Ctrl labels, no Command binding) and
#     with LEANPDF_VIEWER_PLATFORM=aqua (the macOS mapping on X11, where Tk's Command is
#     Meta): Command-S labels, Command twins of every Ctrl binding (Save, Save As both ways,
#     Quit also in the find bar), ::tk::mac::Quit = File -> Quit, the Save tooltip as ⌘S,
#     Command+A selects all; 10.9: the macOS conventions (⌘G/⇧⌘G find, ⌥⌘G go to page,
#     ⌘[ back, ⌘↑ first page, ⌃⌘S sidebar, ⌘L rotate left, ⌘9 fit page, ⌘. in dialogs) and
#     their labels, none of them on X11. Both: the six embedded icons load at their sizes and, when xprop
#     is installed, the window carries _NET_WM_ICON starting with the 512 px image.
for kp in x11 aqua; do
  if [ "$kp" = x11 ] && [ "$platform" = aqua ]; then
    skip_case "1p keys (x11 variant)" "Tk Aqua cannot install the X11 key mapping; the aqua run checks the native one"
    continue
  fi
  if [ "$kp" = aqua ]; then
    LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=keys LEANPDF_VIEWER_PLATFORM=aqua \
      run_viewer "$work/out-keys-$kp" "$work/text.pdf" || true
  else
    LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=keys run_viewer "$work/out-keys-$kp" "$work/text.pdf" || true
  fi
  cat "$work/out-keys-$kp/keys.txt" 2>/dev/null | cut -c1-160 || true
  python3 -I -c '
import sys
kp, path = sys.argv[1], sys.argv[2]
try: lines = open(path, encoding="utf-8").read().splitlines()
except OSError: print("FAIL: keys %s: no keys.txt" % kp, file=sys.stderr); sys.exit(1)
v = {}
for l in lines:
    k, _, r = l.partition(": ")
    v[k] = r
errs = []
def want(k, x):
    if v.get(k) != x: errs.append("%s = %r, want %r" % (k, v.get(k), x))
if "done" not in lines: errs.append("not done: %r" % lines[-1:])
for n in (16, 32, 64, 128, 256, 512): want("icon%d" % n, "%dx%d" % (n, n))
if "net-wm-icon" in v and not v["net-wm-icon"].startswith("_NET_WM_ICON(CARDINAL) = 512, 512"):
    errs.append("net-wm-icon: %r" % v["net-wm-icon"])
if kp == "aqua":
    want("accel-open", "Command-O"); want("accel-save", "Command-S")
    want("accel-saveas", "Command-Shift-S"); want("accel-quit", "Command-Q")
    want("accel-zoomin", "Command-+"); want("accel-back", "Command-[")  # 10.9: was Option-Left
    want("accel-pop-copy", "Command-C"); want("accel-pop-delete", "Delete")
    want("bind <Control-Key-s>", "[::leanpdf::emit save]")
    want("bind <Command-Key-s>", "[::leanpdf::emit save]")
    want("bind <Command-Key-S>", "[::leanpdf::emit saveAs]")
    want("bind <Shift-Command-Key-s>", "[::leanpdf::emit saveAs]")
    want("bind <Command-Key-q>", "[::leanpdf::emit quit]")
    want("bind <Command-Key-plus>", "[::leanpdf::emit zoom in]")
    want("bind-find", "[::leanpdf::emit quit]")
    want("mac-quit", "[::tk::mac::Quit] [::leanpdf::emit quit]")
    want("save-tip", "Save (⌘S)")
    if "⌘C copies" not in v.get("status-selectall", ""): errs.append("Command+A: %r" % v.get("status-selectall"))
    # 10.9: macOS conventions (Preview, HIG).
    want("accel-goto", "Command-Option-G"); want("accel-first", "Command-Up")
    want("accel-forward", "Command-]"); want("accel-outline", "Control-Command-S")
    want("accel-rotccw", "Command-L")
    want("bind <Command-Key-g>", "[::leanpdf::emit find next $::leanpdf::query]")
    want("bind <Command-Key-G>", "[::leanpdf::emit find prev $::leanpdf::query]")
    want("bind <Option-Command-Key-g>", "[::leanpdf::showGoto]")
    want("bind <Control-Key-g>", "[::leanpdf::showGoto]")
    want("bind <Command-Key-bracketleft>", "[::leanpdf::emit back]")
    want("bind <Command-Key-Up>", "[::leanpdf::emit first]")
    want("bind <Control-Command-Key-s>", "[::leanpdf::emit outlineToggle]")
    want("bind <Command-Key-l>", "[::leanpdf::emit rotate ccw]")
    want("bind <Command-Key-9>", "[::leanpdf::emit zoom fitpage]")
    want("bind-find-next", "[::leanpdf::emit find next $::leanpdf::query; break]")
    want("cancelBind", "[bind $w <Command-Key-period> $script]")
else:
    want("accel-open", "Ctrl+O"); want("accel-save", "Ctrl+S")
    want("accel-saveas", "Ctrl+Shift+S"); want("accel-quit", "Ctrl+Q")
    want("accel-zoomin", "+"); want("accel-back", "Alt+Left"); want("accel-pop-copy", "Ctrl+C")
    want("bind <Control-Key-s>", "[::leanpdf::emit save]")
    want("bind <Control-Key-S>", "[::leanpdf::emit saveAs]")
    for s in ("<Command-Key-s>", "<Command-Key-S>", "<Shift-Command-Key-s>", "<Command-Key-q>"):
        want("bind " + s, "[]")
    want("bind-find", "[]")
    want("mac-quit", "[] []")
    want("save-tip", "Save (Ctrl+S)")
    if "Ctrl+C copies" not in v.get("status-selectall", ""): errs.append("Ctrl+A: %r" % v.get("status-selectall"))
    # 10.9: X11 keeps Ctrl+G = Go to page, Alt+Left, Home, F9, Shift+R; no Command binding.
    want("accel-goto", "Ctrl+G"); want("accel-first", "Home"); want("accel-forward", "Alt+Right")
    want("accel-outline", "F9"); want("accel-rotccw", "Shift+R")
    want("bind <Control-Key-g>", "[::leanpdf::showGoto]")
    for s in ("<Command-Key-g>", "<Command-Key-G>", "<Option-Command-Key-g>", "<Command-Key-bracketleft>",
              "<Command-Key-Up>", "<Control-Command-Key-s>", "<Command-Key-l>", "<Command-Key-9>"):
        want("bind " + s, "[]")
    want("bind-find-next", "[]"); want("cancelBind", "[]")
for e in errs: print("FAIL: keys %s: %s" % (kp, e), file=sys.stderr)
sys.exit(1 if errs else 0)
' "$kp" "$work/out-keys-$kp/keys.txt" || fail=1
done

case_begin "1q r4"
# 1q. Review 2026-11-23 (task 9.r4, LEANPDF_VIEWER_SMOKE_MODE=r4, `Viewer.Smoke.smokeR4`), in the
#     default view (Vertical Scrolling): the toolbar's view-mode drop-down next to the page
#     count (its four entries, each invoked, scroll/spread variables and icon; the View menu's
#     Even Spreads and the » menu's Vertical Scrolling followed by it; Two Pages keeps even
#     spreads); on the text PDF the float bubble has Highlight and Add comment, and Add comment
#     adds one note anchored to the selection, opens its popup and closes the bubble; on the
#     outline PDF (and the M9 papers when they have an outline), at Page Fit in Single Page and
#     Vertical Scrolling, closing and opening the outline moves the page frame straight from
#     its start to its final position (sampled at every canvas <Configure> and every 2 ms):
#     no intermediate x, in the canvas or on the screen.
r4_case() {
  local name="$1" pdf="$2" d="$work/out-r4-$1"
  LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_VIEW= LEANPDF_VIEWER_SMOKE_MODE=r4 run_viewer "$d" "$pdf" || true
  python3 -I -c '
import re, sys
name, path = sys.argv[1], sys.argv[2]
try: lines = open(path, encoding="utf-8").read().splitlines()
except OSError: print("FAIL: r4 %s: no r4.txt" % name, file=sys.stderr); sys.exit(1)
v = {}
for l in lines:
    k, _, r = l.partition(": ")
    v[k] = r
errs = []
def starts(k, x):
    if not v.get(k, "").startswith(x): errs.append("%s = %r, want %r..." % (k, v.get(k), x))
if "done" not in lines: errs.append("not done: %r" % lines[-1:])
starts("view0", "vertical vertical none icon=vertical items=2 on=1")
if v.get("view-entries") != "Single Page|Vertical Scrolling|Two Pages|Two Pages Scrolling":
    errs.append("entries %r" % v.get("view-entries"))
if not v.get("view-left", "").endswith(".bar.next .bar.pg .bar.of .bar.vmode"):
    errs.append("view-mode button not after the page count: %r" % v.get("view-left"))
starts("view-tip", "View mode: Vertical Scrolling")
for k, want in (("single", "single page none icon=single items=1"),
                ("two", "two page odd icon=two items=2"),
                ("two-scroll", "two-scroll vertical odd icon=two-scroll items=4"),
                ("vertical", "vertical vertical none icon=vertical items=2")):
    starts("view-" + k, want)
    st = v.get("view-" + k, "").split(" state=")[-1].split(" slots")[0]
    if st != " ".join(want.split()[1:3]): errs.append("view-%s: state %r" % (k, st))
starts("menu-even", "two-scroll vertical even icon=two-scroll")
starts("view-two-even", "two page even icon=two")
starts("more-vertical", "two-scroll vertical even icon=two-scroll")
starts("menu-none", "vertical vertical none icon=vertical")
if name == "text":
    if "[highlight, comment]" not in v.get("bubble", ""): errs.append("bubble: %r" % v.get("bubble"))
    if v.get("bubble-in-region") != "true": errs.append("bubble outside the scroll region")
    if v.get("bubble-bind") != "::leanpdf::bubTip b:comment {Add comment}":
        errs.append("tooltip %r" % v.get("bubble-bind"))
    if v.get("bubble-tip") != "1 Add comment": errs.append("tooltip shown: %r" % v.get("bubble-tip"))
    starts("comment", "added=1 note-on-selection=true popup=1 bubble-after=false sel-after=false")
outl = [k for k in v if k.startswith("outline-")]
if name == "nav" and len(outl) != 4: errs.append("outline cases: %r" % outl)
for k in outl:
    samples = re.findall(r"\{(\w+) (\d+) (\S+) (\S+) (\S+)\}", v[k])
    want_shown = "shown=true" if "-open-" in k else "shown=false"
    if not v[k].startswith(want_shown): errs.append("%s: %r" % (k, v[k][:20]))
    if not any(s[0] == "conf" for s in samples): errs.append("%s: the canvas never changed size" % k)
    for col, what in ((2, "x"), (4, "screen x")):
        seq = []
        for s in samples:
            if not seq or seq[-1] != s[col]: seq.append(s[col])
        if len(seq) > 2 or "none" in seq:
            errs.append("%s: %s went %s (intermediate position)" % (k, what, " -> ".join(seq)))
        else:
            print("r4 %s %s: %s %s (%d samples)" % (name, k, what, " -> ".join(seq), len(samples)))
for e in errs: print("FAIL: r4 %s: %s" % (name, e), file=sys.stderr)
sys.exit(1 if errs else 0)
' "$name" "$d/r4.txt" || fail=1
}
if [ "$LEANPDF_SMOKE_BG" = 1 ]; then
  skip_case "1q r4" "background mode: without an active app the run times out (seen with a locked screen); LEANPDF_SMOKE_FOREGROUND=1 runs it"
else
r4_case text "$work/text.pdf"
r4_case nav "$work/nav.pdf"
for p in $m9papers; do
  if [ -f "$p" ]; then r4_case "paper-$(basename "$p" .pdf)" "$p"; fi
done
fi

case_begin "1r savedlg"
# 1r. Save dialogs (task 9.r6, LEANPDF_VIEWER_SMOKE_MODE=savedlg, `Viewer.Smoke.smokeSaveDialogs`) on
#     a copy of the text PDF alone in a folder, as installed and with
#     LEANPDF_VIEWER_PLATFORM=aqua: the three-way prompt from the keyboard (Return on the
#     default, Tab to Cancel + Return cancels, Escape, Space; focus back on the canvas); Save
#     As… options (-filetypes off aqua only, -defaultextension .pdf, the file's folder); a
#     240-character name, a dotted name without .pdf (gets it), the extended name of an
#     existing file (asks; No keeps it), a read-only file, a folder, a read-only folder
#     (refused, still unsaved, Save enabled), spaces/Tcl metacharacters/quotes/non-ASCII; Export
#     onto the opened PDF (writes NAME.pdf.xfdf, the PDF unchanged) and without .xfdf; the
#     opened file deleted behind the viewer's back (asks, creates nothing); no temporary file.
for sp in x11 aqua; do
  if [ "$sp" = x11 ] && [ "$platform" = aqua ]; then
    skip_case "1r savedlg (x11 variant)" "the X11 dialog options do not apply on Tk Aqua; the aqua run checks the native ones"
    continue
  fi
  sd="$work/savedlg-$sp"
  mkdir -p "$sd"
  cp "$work/text.pdf" "$sd/text.pdf"
  if [ "$sp" = aqua ]; then
    LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=savedlg LEANPDF_VIEWER_PLATFORM=aqua \
      run_viewer "$work/out-savedlg-$sp" "$sd/text.pdf" || true
  else
    LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=savedlg run_viewer "$work/out-savedlg-$sp" "$sd/text.pdf" || true
  fi
  cat "$work/out-savedlg-$sp/savedlg.txt" 2>/dev/null | cut -c1-160 || true
  python3 -I -c '
import sys
sp, path, root = sys.argv[1], sys.argv[2], sys.argv[3] == "0"
try: lines = open(path, encoding="utf-8").read().splitlines()
except OSError: print("FAIL: savedlg %s: no savedlg.txt" % sp, file=sys.stderr); sys.exit(1)
v = dict(l.split(": ", 1) for l in lines if ": " in l)
want = {
    "choose-return": "overwrite .c", "choose-tab-cancel": "cancel .c",
    "choose-escape": "cancel .c", "choose-space": "saveas .c",
    "dialog-dir": "true text-annotated.pdf",
    "dialog-filetypes": "false true true" if sp == "aqua" else "true false true",
    "long-name": "true true", "dotted-name": "true true true", "ext-exists": "true true true",
    "read-only": "true true", "folder": "true", "ro-folder": "true true",
    "refused-state": "true true normal", "weird-name": "true true true false",
    "export-onto-pdf": "true true true", "vanished": "true true true",
}
if root: want.pop("read-only"); want.pop("ro-folder")  # root writes anyway
import os
if os.environ.get("LEANPDF_SMOKE_BG") == "1":  # no keyboard focus in background mode
    for k in ("choose-return", "choose-tab-cancel", "choose-escape", "choose-space"):
        want[k] = want[k].split()[0]; v[k] = v.get(k, "").split(" ")[0]
errs = ["%s = %r, want %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
xe = v.get("export-ext", "")
if not xe.startswith("true true %s " % ("false" if sp == "aqua" else "true")) or not xe.endswith(".xfdf"):
    errs.append("export-ext = %r" % xe)
if "done" not in lines: errs.append("not done: %r" % lines[-1:])
for e in errs: print("FAIL: savedlg %s: %s" % (sp, e), file=sys.stderr)
sys.exit(1 if errs else 0)
' "$sp" "$work/out-savedlg-$sp/savedlg.txt" "$(id -u)" || fail=1
  if find "$sd" -name '*.tmp' | grep -q .; then
    echo "FAIL: savedlg $sp: a temporary file was left behind: $(find "$sd" -name '*.tmp')" >&2; fail=1
  fi
  chmod -R u+w "$sd" 2>/dev/null || true
done

case_begin "1s opensettings"
# 1s. Document open settings (task 9.r8, LEANPDF_VIEWER_SMOKE_MODE=opensettings,
#     `Viewer.Smoke.smokeOpenSettings`), in the real default view: generated five-page PDFs with an
#     outline, each opened in turn through the File → Open path: every /PageLayout (view mode
#     and the View menu's variables; TwoColumnRight/TwoPageRight put page 1 alone on the
#     right), /PageMode UseOutlines / UseNone / UseThumbs (outline open / closed / thumbnails
#     open, task 9.r9), /OpenAction [page 3 /XYZ 0 792 1.5] (page 3
#     at 150 %, its top at the window top), the user's Two Pages + Actual Size kept by the
#     reopen after Save (`keepView`), [p1 /Fit] (Page Fit), a GoTo to a named destination in a
#     /Names /Dests tree (page 4, Page Width), JavaScript and URI open actions (ignored, noted),
#     /ViewerPreferences HideToolbar + HideMenubar + HideWindowUI + DisplayDocTitle (window
#     title from /Info /Title; Escape shows them again), TwoPageLeft + /Direction /R2L (page 1
#     right of page 2), FullScreen with /NonFullScreenPageMode /UseOutlines (outline closed,
#     Escape leaves and opens it), FitWindow + CenterWindow at /XYZ zoom 0.5; then a file
#     without settings opens in Vertical Scrolling, Automatic Zoom, page 1 (nothing carried
#     over).
mkdir -p "$work/os"
python3 -I -c '
import sys
out = sys.argv[1]
def pdf(cat, title):
    objs = {1: "<< /Type /Catalog /Pages 2 0 R /Outlines 13 0 R " + cat + " >>",
            2: "<< /Type /Pages /Kids [3 0 R 4 0 R 5 0 R 6 0 R 7 0 R] /Count 5 /MediaBox [0 0 612 792] >>"}
    for i in range(5):
        objs[3 + i] = "<< /Type /Page /Parent 2 0 R /Contents %d 0 R >>" % (8 + i)
        c = "0.%d g 72 72 %d %d re f" % (2 + i, 100 + 60 * i, 100 + 100 * i)
        objs[8 + i] = "<< /Length %d >>\nstream\n%s\nendstream" % (len(c), c)
    objs[13] = "<< /Type /Outlines /First 14 0 R /Last 15 0 R /Count 2 >>"
    objs[14] = "<< /Title (One) /Parent 13 0 R /Next 15 0 R /Dest [3 0 R /Fit] >>"
    objs[15] = "<< /Title (Four) /Parent 13 0 R /Prev 14 0 R /Dest [6 0 R /Fit] >>"
    objs[16] = "<< /Title (%s) >>" % title
    body, offs = b"%PDF-1.7\n", {}
    for n in sorted(objs):
        offs[n] = len(body)
        body += ("%d 0 obj\n%s\nendobj\n" % (n, objs[n])).encode("latin-1")
    x = len(body)
    body += b"xref\n0 17\n0000000000 65535 f \n" + b"".join(b"%010d 00000 n \n" % offs[n] for n in range(1, 17))
    body += ("trailer\n<< /Size 17 /Root 1 0 R /Info 16 0 R >>\nstartxref\n%d\n%%%%EOF\n" % x).encode()
    return body
cases = {"none": ""}
for l in ["SinglePage", "OneColumn", "TwoColumnLeft", "TwoColumnRight", "TwoPageLeft", "TwoPageRight"]:
    cases["layout-" + l] = "/PageLayout /" + l
for m in ["UseOutlines", "UseNone", "UseThumbs"]:
    cases["mode-" + m] = "/PageMode /" + m
cases["xyz"] = "/OpenAction [5 0 R /XYZ 0 792 1.5]"
cases["fit"] = "/PageMode /UseOutlines /OpenAction [3 0 R /Fit]"
cases["named"] = "/OpenAction << /S /GoTo /D (four) >> /Names << /Dests << /Names [(four) [6 0 R /FitH 792]] >> >>"
cases["js"] = "/OpenAction << /S /JavaScript /JS (app.alert\\(1\\)) >>"
cases["uri"] = "/OpenAction << /S /URI /URI (https://example.org/) >>"
cases["prefs"] = "/ViewerPreferences << /HideToolbar true /HideMenubar true /HideWindowUI true /DisplayDocTitle true >>"
cases["window"] = "/OpenAction [3 0 R /XYZ null null 0.5] /ViewerPreferences << /FitWindow true /CenterWindow true >>"
cases["r2l"] = "/PageLayout /TwoPageLeft /ViewerPreferences << /Direction /R2L >>"
cases["full"] = "/PageMode /FullScreen /ViewerPreferences << /NonFullScreenPageMode /UseOutlines >>"
for name, cat in cases.items():
    open("%s/%s.pdf" % (out, name), "wb").write(pdf(cat, "Open Settings Test" if name == "prefs" else "unused"))
' "$work/os"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_VIEW= LEANPDF_VIEWER_SMOKE_MODE=opensettings \
  run_viewer "$work/out-os" "$work/os/none.pdf" || true
python3 -I -c '
import re, sys
try: lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError: print("FAIL: opensettings: no opensettings.txt", file=sys.stderr); sys.exit(1)
rows = {}
for l in lines:
    name, _, rest = l.partition(": ")
    head, _, status = rest.partition(" status=")
    d = dict(p.split("=", 1) for p in re.split(r" (?=[a-z]+=)", head) if "=" in p)
    d["status"] = status
    rows[name] = d
errs = []
def want(name, **kv):
    r = rows.get(name)
    if r is None: errs.append("%s: missing" % name); return
    for k, v in kv.items():
        k = k.rstrip("_")
        if r.get(k) != v: errs.append("%s: %s = %r, want %r" % (name, k, r.get(k), v))
def has(name, k, part):
    if part not in rows.get(name, {}).get(k, ""): errs.append("%s: %s lacks %r" % (name, k, part))
if "done" not in lines: errs.append("not done: %r" % lines[-1:])
default = dict(view="vertical,none", vars="vertical,none", rtl="false", zoom="Automatic Zoom",
               page="1", outline="true", bar="1", menu=".menubar", ys="1")
want("start", **default)
for l, v in [("SinglePage", "page,none"), ("OneColumn", "vertical,none"),
             ("TwoColumnLeft", "vertical,odd"), ("TwoColumnRight", "vertical,even"),
             ("TwoPageLeft", "page,odd"), ("TwoPageRight", "page,even")]:
    want("layout-" + l, view=v, vars=v, zoom="Automatic Zoom", page="1")
aqua = sys.argv[2] == "aqua"
for l in ["TwoColumnRight", "TwoPageRight"]:
    xs = rows.get("layout-" + l, {}).get("xs", "")
    if aqua:
        # The canvas width differs on Tk Aqua (native widgets), so the pixel x does: page 1
        # alone sits centred between the two columns of TwoColumnLeft (xs 0@L,1@R).
        m = re.match(r"0@(\d+),1@(\d+)$", rows.get("layout-TwoColumnLeft", {}).get("xs", ""))
        m1 = re.match(r"0@(\d+)", xs)
        ok = m and m1 and abs(int(m1.group(1)) - (int(m.group(1)) + int(m.group(2))) / 2) <= 1
    else:
        ok = xs.startswith("0@237")
    if not ok:
        errs.append("%s: page 1 not alone on the right: %r" % (l, rows.get("layout-" + l, {}).get("xs")))
want("mode-UseOutlines", outline="true"); want("mode-UseNone", outline="false")
want("mode-UseThumbs", outline="true", panel="thumbnails")
if "not available" in rows.get("mode-UseThumbs", {}).get("status", ""): errs.append("mode-UseThumbs: note left")
want("mode-UseOutlines", panel="outline"); want("full-escape", panel="outline")
want("xyz", page="3", zoom="150%", off="0", view="vertical,none")
want("xyz-user", view="page,odd", zoom="Actual Size")
want("xyz-keep", view="page,odd", zoom="Actual Size")
want("fit", zoom="Page Fit", page="1", outline="true")
want("named", page="4", zoom="Page Width", off="0")
want("js", page="1", zoom="Automatic Zoom"); has("js", "status", "open action /JavaScript ignored (not executed)")
want("uri", page="1"); has("uri", "status", "open action /URI ignored (not executed)")
want("prefs", bar="0", menu="", ys="0"); has("prefs", "title", "Open Settings Test - page 1/5 - LeanPDF")
has("prefs", "status", "Escape shows them")
want("prefs-escape", bar="1", menu=".menubar", ys="1")
want("r2l", view="page,odd", rtl="true")
m = re.match(r"0@(\d+),1@(\d+)$", rows.get("r2l", {}).get("xs", ""))
if not m or int(m.group(1)) <= int(m.group(2)): errs.append("r2l: page 1 not right of page 2: %r" % rows.get("r2l", {}).get("xs"))
# Without a window manager (Xvfb) `wm attributes . -fullscreen` reads back 0; Tk Aqua has one.
import os
fs = "true,1" if aqua and os.environ.get("LEANPDF_SMOKE_BG") != "1" else "true,0"
want("full", full=fs, outline="false"); has("full", "status", "full screen (Escape leaves)")
want("full-escape", full="false,0", outline="true")
want("window", zoom="50%")
if rows.get("window", {}).get("geom", "").startswith("1200x960"): errs.append("window: FitWindow did not resize")
want("none", **default); has("none", "title", "none.pdf - page 1/5")
for n in ["start", "layout-OneColumn", "xyz", "js", "prefs", "r2l", "full", "window", "none"]:
    r = rows.get(n, {})
    print("opensettings %s: %s %s %s p%s outline=%s full=%s bar=%s rtl=%s" % (n, r.get("view"), r.get("zoom"), r.get("geom"), r.get("page"), r.get("outline"), r.get("full"), r.get("bar"), r.get("rtl")))
for e in errs: print("FAIL: opensettings %s" % e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-os/opensettings.txt" "$platform" || fail=1

case_begin "1t noteclose"
# 1t. Closing a note popup without Save (task 9.r12, LEANPDF_VIEWER_SMOKE_MODE=noteclose,
#     `Viewer.Smoke.smokeNoteClose`) on the text PDF: a new note + Escape (focus in the text widget)
#     -> no note, no icon; typed draft + Escape -> removed, switching notes saves the draft; that
#     note saved (shown in view mode after its Save, task 16.4), reopened by a click (read-only:
#     the clear does nothing) + Escape -> kept with its text, still saved; an
#     empty saved note reopened + Escape -> removed, an unsaved change (`*`); an empty
#     highlight comment + Escape -> the comment goes, the highlight stays; white space only
#     on a selection -> removed; Cancel and the window's close button as Escape; Add note…
#     while an empty note's popup is open removes that note; a note deleted while its popup
#     is open closes the popup, a stale close (stale editor events) is ignored.
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=noteclose run_viewer "$work/out-noteclose" "$work/text.pdf" || true
cat "$work/out-noteclose/noteclose.txt" 2>/dev/null | cut -c1-160 || true
python3 -I -c '
import sys
try: lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError: print("FAIL: noteclose: no noteclose.txt", file=sys.stderr); sys.exit(1)
v = dict(l.split(": ", 1) for l in lines if ": " in l)
want = {
    "menu-open": "notes=1 icons=true popup=1  focus=.note.t",
    "menu-esc": "notes=0 icons=false popup=0 ",
    "typed-esc": "notes=0 icons=false popup=0 <gone> dirty=false star=false status=note discarded",
    "undo-cancel": "notes=1 icons=true popup=0 ",
    "redo-cancel": "notes=0 icons=false popup=0 <gone>",
    "switch-typed": "notes=2 icons=true popup=1 typed text status=note saved (10 characters)",
    "saved-clear-esc": "notes=1 icons=false popup=0 typed text shown=typed text dirty=false star=false",
    "saved-empty-before": "notes=2 icons=false popup=1  star=false",
    "saved-empty-open": "1",
    "saved-empty-esc": "notes=1 icons=false popup=0 <gone> dirty=true star=true",
    "comment-open": "1 anchored=true",
    "comment-esc": "notes=1 icons=false popup=0 <gone> highlight=true",
    "selection-blank-esc": "notes=1 icons=false popup=0 <gone>",
    "cancel-empty": "notes=1 icons=false popup=0 <gone>",
    "cancel-typed": "notes=1 icons=false popup=0 <gone> status=note discarded",
    "wm-empty": "notes=1 icons=false popup=0 <gone>",
    "wm-typed": "notes=1 icons=false popup=0 <gone> status=note discarded",
    "switch": "notes=2 icons=true popup=1 <gone> other=true for=true",
    "switch-esc": "notes=1 icons=false popup=0 <gone>",
    "deleted-open": "notes=1 icons=false popup=0 <gone>",
    "stale-close": "notes=1 icons=false popup=0 ",
    "texts": "[typed text]",
}
import os, re
if os.environ.get("LEANPDF_SMOKE_BG") == "1":  # no keyboard focus in background mode
    nf = lambda s: re.sub(r" ?focus=\S*", "", s)
    want = {k: nf(w) for k, w in want.items()}; v = {k: nf(x) for k, x in v.items()}
errs = ["%s = %r, want %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
if "done" not in lines: errs.append("not done: %r" % lines[-1:])
for e in errs: print("FAIL: noteclose: %s" % e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-noteclose/noteclose.txt" || fail=1

case_begin "16.4 notemove"
# 16.4. Moving notes and the note editor's modes (task 16.4, LEANPDF_VIEWER_SMOKE_MODE=notemove,
#     `Viewer.smokeNoteMove`) on a copy of the text PDF: a new note opens in edit (Save and
#     Cancel); Return saves and shows view (read-only, Edit and Delete); Return in view does
#     nothing; a double click in the text edits; Ctrl+Return inserts a newline without saving;
#     Escape in edit discards; Edit + Save; Edit + a press on the page saves and closes; a click
#     on the icon opens view, a double click on it edits, Escape twice closes. A press on the
#     icon with 2 px of movement is a click (opens, nothing moved); a 60x40 px drag moves the
#     canvas items with the pointer (move cursor) and on release moves the note by that
#     distance in page space, one undo step (undo/redo); a highlight's comment dragged away
#     stays its comment with a dashed leader line. Save (Overwrite) and a reopen from disk keep
#     both places and the comment tie; the saved note (drawn by the renderer) dragged 50 px
#     down shows a canvas icon while dragged and is rendered at its new place from the
#     preview (paper at the old place); saved and reopened again it stays there.
mkdir -p "$work/notemove" "$work/out-notemove"
cp "$work/text.pdf" "$work/notemove/text.pdf"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=notemove run_viewer "$work/out-notemove" "$work/notemove/text.pdf" || true
cat "$work/out-notemove/notemove.txt" 2>/dev/null | cut -c1-160 || true
python3 -I -c '
import sys
try: lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError: print("FAIL: notemove: no notemove.txt", file=sys.stderr); sys.exit(1)
v = dict(l.split(": ", 1) for l in lines if ": " in l)
view, edit = "view disabled [.note.b.edit .note.b.del]", "edit normal [.note.b.cancel .note.b.save]"
want = {
    "new": edit,
    "enter": view + " line one",
    "enter-view": view + " line one",
    "dblclick": edit,
    "newline": edit + " 2 line one",
    "escape": view + " line one",
    "savebtn": view + " line one more",
    "clickaway": "closed line one more!",
    "reopen": view + " line one more!",
    "icon-dblclick": edit,
    "esc-esc": view + " closed",
    "jitter": "true " + view + " true",
    "dragging": "true fleur true",
    "moved": "true true 1 true closed true",
    "move-undo": "true",
    "move-redo": "true",
    "comment-moved": "true true 0 1 true",
    "saved": "false true true true",
    "reopened": "2 true true true true true",
    "saved-dragging": "0 true true",
    "saved-moved": "true true true true true 1",
    "saved-reopened": "true true false",
}
errs = ["%s = %r, want %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
if "done" not in lines: errs.append("not done: %r" % lines[-1:])
for e in errs: print("FAIL: notemove: %s" % e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-notemove/notemove.txt" || fail=1

case_begin "1u thumbs"
# 1u. Thumbnails panel (task 9.r9, LEANPDF_VIEWER_SMOKE_MODE=thumbs, `Viewer.Smoke.smokeThumbs`) on
#     generated files: th-outline.pdf (60 pages, an outline, page 5 /Rotate 90) opens with the
#     outline and both view buttons (Thumbnails, Document outline); the Thumbnails button shows
#     the panel with only the visible thumbnails and the margin rendered (lazy); a click on
#     thumbnail 3 goes to page 3; Go to page 40 moves the highlight (scrolled into view); Down,
#     Down, Return in the panel go to page 42; the panel scrolled to the end keeps at most the
#     budget of images; a rotation lays the thumbnails out rotated; th-thumbs.pdf
#     (/PageMode /UseThumbs, no outline) opens with the thumbnails, only the Thumbnails button,
#     no "not available" note; th-plain.pdf (3 pages, nothing) opens closed with the sidebar
#     toggle shown, and the toggle opens the thumbnails.
mkdir -p "$work/th"
python3 -I -c '
import sys
out = sys.argv[1]
def pdf(n, cat, outline, rot=()):
    kids = " ".join("%d 0 R" % (10 + 2 * i) for i in range(n))
    objs = {1: "<< /Type /Catalog /Pages 2 0 R %s%s >>" % ("/Outlines 3 0 R " if outline else "", cat),
            2: "<< /Type /Pages /Kids [%s] /Count %d /MediaBox [0 0 612 792] >>" % (kids, n)}
    if outline:
        objs[3] = "<< /Type /Outlines /First 4 0 R /Last 5 0 R /Count 2 >>"
        objs[4] = "<< /Title (Start) /Parent 3 0 R /Next 5 0 R /Dest [10 0 R /Fit] >>"
        objs[5] = "<< /Title (Middle) /Parent 3 0 R /Prev 4 0 R /Dest [%d 0 R /Fit] >>" % (10 + 2 * (n // 2))
    for i in range(n):
        r = " /Rotate 90" if i in rot else ""
        objs[10 + 2 * i] = "<< /Type /Page /Parent 2 0 R /Contents %d 0 R%s >>" % (11 + 2 * i, r)
        c = "0.%d g 72 %d 300 200 re f 0 0 1 rg 400 600 100 100 re f" % (1 + i % 8, 72 + 8 * i)
        objs[11 + 2 * i] = "<< /Length %d >>\nstream\n%s\nendstream" % (len(c), c)
    body, offs = b"%PDF-1.7\n", {}
    for k in sorted(objs):
        offs[k] = len(body)
        body += ("%d 0 obj\n%s\nendobj\n" % (k, objs[k])).encode("latin-1")
    x, size = len(body), max(objs) + 1
    body += ("xref\n0 %d\n" % size).encode()
    for k in range(size):
        body += (b"%010d 00000 n \n" % offs[k]) if k in offs else b"0000000000 65535 f \n"
    body += ("trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (size, x)).encode()
    return body
open(out + "/th-outline.pdf", "wb").write(pdf(60, "", True, rot=(4,)))
open(out + "/th-thumbs.pdf", "wb").write(pdf(60, "/PageMode /UseThumbs", False))
open(out + "/th-plain.pdf", "wb").write(pdf(3, "", False))
' "$work/th"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_VIEW= LEANPDF_VIEWER_SMOKE_MODE=thumbs \
  run_viewer "$work/out-th" "$work/th/th-outline.pdf" || true
cut -c1-220 "$work/out-th/thumbs.txt" 2>/dev/null || true
python3 -I -c '
import re, sys
try: lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError: print("FAIL: thumbs: no thumbs.txt", file=sys.stderr); sys.exit(1)
rows = {}
for l in lines:
    name, _, rest = l.partition(": ")
    head, _, status = rest.partition(" status=")
    d = dict(p.split("=", 1) for p in re.split(r" (?=[a-z0-9-]+=)", head) if "=" in p)
    d["status"] = status
    d["raw"] = rest
    rows[name] = d
errs = []
def want(name, **kv):
    r = rows.get(name)
    if r is None: errs.append("%s: missing" % name); return
    for k, v in kv.items():
        k = k.replace("_", "-")
        if r.get(k) != v: errs.append("%s: %s = %r, want %r" % (name, k, r.get(k), v))
def num(name, k): return int(rows.get(name, {}).get(k, "-1"))
if "done" not in lines: errs.append("not done: %r" % lines[-1:])
want("outline-open", shown="true", panel="outline", buttons="thumbnails,outline", toggle="1",
     head="Document outline", rendered="0")
want("thumbs-open", shown="true", panel="thumbnails", buttons="thumbnails,outline", head="Thumbnails",
     slots="60", marked="1")
vis, ren = num("thumbs-open", "visible"), num("thumbs-open", "rendered")
if not (0 < vis and 0 < ren <= vis + 2 * 3 and ren < 60):
    errs.append("thumbs-open: not lazy: visible=%d rendered=%d" % (vis, ren))
if rows.get("rot-slot", {}).get("raw") != "98x76 98x127": errs.append("rot-slot: %r" % rows.get("rot-slot", {}).get("raw"))
want("click-3", page="3", marked="3")
want("main-40", page="40", marked="40")
f = num("main-40", "first-visible")
if not (f <= 40 < f + num("main-40", "visible")): errs.append("main-40: thumbnail 40 not in view (first %d)" % f)
want("keys-down2", page="40", sel="42")
want("keys-return", page="42", marked="42", sel="0")
if num("scrolled-end", "max-have") > 40 or num("scrolled-end", "have") > 40:
    errs.append("scrolled-end: over the budget: %r" % rows.get("scrolled-end", {}).get("raw"))
if num("scrolled-end", "photos") != num("scrolled-end", "have"):
    errs.append("scrolled-end: photos %d != kept %d" % (num("scrolled-end", "photos"), num("scrolled-end", "have")))
want("rotated", slots="60", marked="42"); want("rotated-slots", slot1="98x76", slot5="98x127")
want("usethumbs", shown="true", panel="thumbnails", buttons="thumbnails", toggle="1", head="Thumbnails", page="1")
if "not available" in rows.get("usethumbs", {}).get("status", "x not available"): errs.append("usethumbs: note %r" % rows.get("usethumbs", {}).get("status"))
if not (0 < num("usethumbs", "rendered") < 60): errs.append("usethumbs: rendered %d" % num("usethumbs", "rendered"))
want("plain", shown="false", buttons="", toggle="1")
want("plain-toggle", shown="true", panel="thumbnails", buttons="thumbnails", rendered="3", have="3")
want("plain-toggle2", shown="false")
for e in errs: print("FAIL: thumbs %s" % e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-th/thumbs.txt" || fail=1
case_begin "1u thumbperf (reported only)"
# Performance (task 9.r9, LEANPDF_VIEWER_SMOKE_MODE=thumbperf), reported only: the
# git-ignored corpus paper when present.
for f in SRC/TEST/corpus/files/arxiv-1706.03762.pdf; do
  [ -f "$f" ] || continue
  LEANPDF_VIEWER_VIEW= LEANPDF_VIEWER_SMOKE_MODE=thumbperf run_viewer "$work/out-thperf" "$f" || true
  tr '\n' ' ' < "$work/out-thperf/thumbperf.txt" 2>/dev/null | sed 's/^/thumbperf: /'; echo
done

case_begin "1v attach"
# 1v. Attachments panel (task 9.r10, LEANPDF_VIEWER_SMOKE_MODE=attach, `Viewer.Smoke.smokeAttach`)
#     on generated PDFs: att.pdf (/PageMode /UseAttachments, an outline, /EmbeddedFiles tree
#     with kids: hello.txt (plain, /Desc, /Params) and data.bin (FlateDecode, no /Size), an
#     external file specification, a file attachment annotation on page 2 whose /UF is
#     "../../etc/evil:name.txt" with a right-to-left override) opens on the attachments panel
#     with both switcher buttons; Save attachment as... writes exactly the decoded bytes of
#     every embedded file (compared with the generator's payloads and with pdfdetach when
#     installed), proposes the sanitized name (evil_name.txt), refuses the external one, the
#     opened PDF (unchanged), a read-only file (unchanged), a read-only folder and a folder;
#     listing decodes nothing (data.bin: "?" until its tooltip probe); a click on the
#     annotation's icon opens the panel on its row; outline.pdf and noatt.pdf (no
#     attachments) have no Show Attachments button.
mkdir -p "$work/att" "$work/out-att"
python3 -I -c '
import sys, zlib
out = sys.argv[1]
hello = b"Hello from an attachment.\n"
data = bytes(range(256)) * 40
evil = b"note \xe2\x9c\x93 inside\n"
def pdf(cat, pages, extra):
    objs = {1: "<< /Type /Catalog /Pages 2 0 R " + cat + " >>",
            2: "<< /Type /Pages /Kids [%s] /Count %d /MediaBox [0 0 612 792] >>" % (
                " ".join("%d 0 R" % (3 + i) for i in range(len(pages))), len(pages))}
    for i, annots in enumerate(pages):
        objs[3 + i] = "<< /Type /Page /Parent 2 0 R /Contents 9 0 R %s >>" % annots
    c = "0.6 g 72 600 300 100 re f"
    objs[9] = "<< /Length %d >>\nstream\n%s\nendstream" % (len(c), c)
    objs.update(extra)
    n = max(objs) + 1
    body, offs = b"%PDF-1.7\n", {}
    for k in sorted(objs):
        offs[k] = len(body)
        v = objs[k]
        if isinstance(v, str): v = v.encode("latin-1")
        body += b"%d 0 obj\n" % k + v + b"\nendobj\n"
    x = len(body)
    body += b"xref\n0 %d\n0000000000 65535 f \n" % n
    body += b"".join((b"%010d 00000 n \n" % offs[k]) if k in offs else b"0000000000 65535 f \n" for k in range(1, n))
    body += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (n, x)
    return body
def stream(d, raw):
    return b"<< " + d.encode() + b" /Length %d >>\nstream\n" % len(raw) + raw + b"\nendstream"
outline = {20: "<< /Type /Outlines /First 21 0 R /Last 21 0 R /Count 1 >>",
           21: "<< /Title (Start) /Parent 20 0 R /Dest [3 0 R /Fit] >>"}
uf = "".join("%04X" % ord(ch) for ch in "../../etc/evil:name.txt‮")
att = {10: "<< /Kids [11 0 R 12 0 R] >>",
       11: "<< /Limits [(data.bin) (hello.txt)] /Names [(data.bin) 14 0 R (hello.txt) 13 0 R] >>",
       12: "<< /Limits [(z) (z)] /Names [(z) 15 0 R] >>",
       13: "<< /Type /Filespec /F (hello.txt) /UF (hello.txt) /Desc (A greeting) /EF << /F 16 0 R >> >>",
       14: "<< /Type /Filespec /F (data.bin) /EF << /F 17 0 R >> >>",
       15: "<< /Type /Filespec /F (external.pdf) >>",
       16: stream("/Type /EmbeddedFile /Subtype /text#2Fplain /Params << /Size %d /CreationDate (D:20251123101500Z) /ModDate (D:20251124) >>" % len(hello), hello),
       17: stream("/Type /EmbeddedFile /Filter /FlateDecode", zlib.compress(data)),
       18: "<< /Type /Annot /Subtype /FileAttachment /Rect [400 600 430 640] /FS 19 0 R /Contents (attached) /AP << /N 22 0 R >> >>",
       19: "<< /Type /Filespec /F (evil.txt) /UF <FEFF" + uf + "> /EF << /F 23 0 R >> >>",
       22: stream("/Type /XObject /Subtype /Form /BBox [0 0 30 40]", b"0 0 1 rg 0 0 30 40 re f"),
       23: stream("/Type /EmbeddedFile", evil)}
att.update(outline)
open(out + "/att.pdf", "wb").write(pdf("/PageMode /UseAttachments /Outlines 20 0 R /Names << /EmbeddedFiles 10 0 R >>", ["", "/Annots [18 0 R]"], att))
open(out + "/outline.pdf", "wb").write(pdf("/Outlines 20 0 R", ["", ""], outline))
open(out + "/noatt.pdf", "wb").write(pdf("", ["", ""], {}))
for n, b in [("hello", hello), ("data", data), ("evil", evil)]:
    open("%s/%s.expect" % (out, n), "wb").write(b)
' "$work/att"
cp "$work/att/att.pdf" "$work/att/att.orig"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_VIEW= LEANPDF_VIEWER_SMOKE_MODE=attach \
  run_viewer "$work/out-att" "$work/att/att.pdf" || true
cut -c1-200 "$work/out-att/attach.txt" 2>/dev/null || true
if command -v pdfdetach >/dev/null 2>&1; then
  mkdir -p "$work/att/detach"
  pdfdetach -saveall -o "$work/att/detach" "$work/att/att.pdf" >/dev/null 2>&1 || true
fi
python3 -I -c '
import os, sys
att, outd = sys.argv[1], sys.argv[2]
try: lines = open(outd + "/attach.txt", encoding="utf-8").read().splitlines()
except OSError: print("FAIL: attach: no attach.txt", file=sys.stderr); sys.exit(1)
v = dict(l.split(": ", 1) for l in lines if ": " in l)
errs = []
def want(k, part):
    if part not in v.get(k, ""): errs.append("%s = %r lacks %r" % (k, v.get(k), part))
if "done" not in lines: errs.append("not done: %r" % lines[-1:])
want("start", "shown=true panel=attachments outlineBtn=1 attBtn=1 list=1 toggle=1 atts=4")
want("rows", "data.bin|?;hello.txt|26 B;external.pdf|\u2014;../../etc/evil:name.txt|16 B")
want("tip0", "Stored: ")
want("tip0", "(compressed)")
want("probed", "data.bin|10 KB;hello.txt|26 B")
want("tip1", "A greeting / Type: text/plain / Created: 2025-11-23 10:15 / Modified: 2025-11-24")
read = lambda p: open(p, "rb").read()
expect = {0: "data", 1: "hello", 3: "evil"}
for k, n in expect.items():
    want("save-%d" % k, "saved attachment")
    p = "%s/save-%d.bin" % (outd, k)
    if not os.path.exists(p) or read(p) != read("%s/%s.expect" % (att, n)):
        errs.append("save-%d: bytes differ from %s" % (k, n))
want("save-3", "proposed=evil_name.txt")
want("save-1", "proposed=hello.txt")
want("save-2", "cannot save attachment external.pdf: not embedded")
if os.path.exists(outd + "/save-2.bin"): errs.append("save-2: external file written")
want("refused-pdf", "is the opened document")
want("refused-ro", "is read-only")
want("refused-rodir", "is not writable")
want("refused-folder", "is a folder")
if read(att + "/att.pdf") != read(att + "/att.orig"): errs.append("the opened PDF changed")
if read(outd + "/ro.bin") != b"read-only\n": errs.append("the read-only file changed")
if os.path.exists(outd + "/rodir/x.bin"): errs.append("written into the read-only folder")
want("select-a1", "attachment hello.txt (26 B)")
want("menu", "Save attachment as…")
want("switch-outline", "shown=true panel=outline outlineBtn=1 attBtn=1")
want("switch-outline", "list=0")
want("switch-attachments", "panel=attachments outlineBtn=1 attBtn=1")
want("switch-attachments", "list=1")
want("toggle-off", "shown=false panel=attachments")
want("toggle-on", "shown=true panel=attachments")
want("icon", "shown=true panel=attachments")
want("icon", "sel=a3 entry=3")
want("outline", "shown=true panel=outline outlineBtn=1 attBtn=0 list=0 toggle=1 atts=0")
want("noatt", "shown=false")
want("noatt", "attBtn=0 list=0 toggle=1 atts=0")
d = att + "/detach"
if os.path.isdir(d):
    for k, name in [(0, "data.bin"), (1, "hello.txt")]:
        p = os.path.join(d, name)
        if os.path.exists(p) and read(p) != read("%s/save-%d.bin" % (outd, k)):
            errs.append("save-%d differs from pdfdetach" % k)
for e in errs: print("FAIL: attach: %s" % e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/att" "$work/out-att" || fail=1

case_begin "1w layers"
# 1w. Layers panel (task 9.r11b, LEANPDF_VIEWER_SMOKE_MODE=layers, `Viewer.Smoke.smokeLayers`) on
#     generated PDFs (none in the corpus has optional content): oc.pdf (/PageMode /UseOC; one
#     page whose squares and words are in the groups Base ON, Extra OFF, Notes ON, the radio
#     pair English ON / French OFF under the UTF-16 heading "Languages" + U+202E, Locked
#     (locked, ON, nested under Notes by an unlabelled array), Orphan (ON, not in /Order:
#     listed under the collapsed "Additional Layers" heading, as PDF.js), and
#     an OCMD AllOn(Base, Extra)); oc-nomode.pdf (no page mode: Layers button, sidebar closed),
#     oc-noorder.pdf (no /Order: every group by name) and plain.pdf (/UseOC without
#     /OCProperties: no button, no note). The viewer runs on a copy (saved.pdf), adds a note,
#     saves it (incremental update) and opens it again.
mkdir -p "$work/oc" "$work/out-oc"
python3 -I -c '
import sys
out = sys.argv[1]
def pdf(objs):
    n = max(objs) + 1
    body, offs = b"%PDF-1.7\n", {}
    for k in sorted(objs):
        offs[k] = len(body)
        v = objs[k]
        if isinstance(v, str): v = v.encode("latin-1")
        body += b"%d 0 obj\n" % k + v + b"\nendobj\n"
    x = len(body)
    body += b"xref\n0 %d\n0000000000 65535 f \n" % n
    body += b"".join((b"%010d 00000 n \n" % offs[k]) if k in offs else b"0000000000 65535 f \n" for k in range(1, n))
    body += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (n, x)
    return body
def sq(tag, rgb, x, y, word=None):
    s = "/OC /%s BDC %s rg %d %d 100 100 re f" % (tag, rgb, x, y)
    if word: s += " BT /F1 20 Tf %d %d Td (%s) Tj ET" % (x, y - 30, word)
    return s + " EMC\n"
c = (sq("oa", "1 0 0", 50, 600, "alpha") + sq("ob", "0 0 1", 200, 600, "bravo") +
     sq("om", "0 0.6 0", 350, 600) + sq("oe", "1 0.5 0", 50, 400, "english") +
     sq("of", "0.5 0 0.5", 200, 400, "french") + sq("ol", "0.3 0.3 0.3", 350, 400) +
     sq("on", "0 0.5 0.5", 50, 200) + "0 g BT /F1 20 Tf 50 120 Td (always visible) Tj ET\n")
label = "<FEFF" + "".join("%04X" % ord(ch) for ch in "Languages‮") + ">"
def doc(cat, props):
    objs = {1: "<< /Type /Catalog /Pages 2 0 R " + cat + " >>",
            2: "<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [0 0 612 792] >>",
            3: "<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> "
               "/Properties << /oa 10 0 R /ob 11 0 R /om 20 0 R /oe 13 0 R /of 14 0 R /ol 15 0 R /on 16 0 R >> >> >>",
            4: "<< /Length %d >>\nstream\n%sendstream" % (len(c), c),
            5: "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            20: "<< /Type /OCMD /OCGs [10 0 R 11 0 R] /P /AllOn >>"}
    for k, nm in [(10, "Base"), (11, "Extra"), (12, "Notes"), (13, "English"), (14, "French"),
                  (15, "Locked"), (16, "Orphan")]:
        objs[k] = "<< /Type /OCG /Name (%s) >>" % nm
    if props is not None:
        objs[1] = objs[1][:-3] + " /OCProperties 21 0 R >>"
        objs[21] = props
    return pdf(objs)
ocgs = "/OCGs [10 0 R 11 0 R 12 0 R 13 0 R 14 0 R 15 0 R 16 0 R]"
d = "/Name (Default) /OFF [11 0 R 14 0 R] /RBGroups [[13 0 R 14 0 R]] /Locked [15 0 R]"
order = "/Order [10 0 R 11 0 R [%s 13 0 R 14 0 R] 12 0 R [15 0 R]]" % label
props = "<< %s /D << %s %s >> >>" % (ocgs, d, order)
open(out + "/oc.pdf", "wb").write(doc("/PageMode /UseOC", props))
open(out + "/oc-nomode.pdf", "wb").write(doc("", props))
open(out + "/oc-noorder.pdf", "wb").write(doc("/PageMode /UseOC", "<< %s /D << %s >> >>" % (ocgs, d)))
open(out + "/plain.pdf", "wb").write(doc("/PageMode /UseOC", None))
 ' "$work/oc"
cp "$work/oc/oc.pdf" "$work/oc/saved.pdf"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=layers \
  run_viewer "$work/out-oc" "$work/oc/saved.pdf" || true
cut -c1-200 "$work/out-oc/layers.txt" 2>/dev/null || true
python3 -I -c '
import sys
ocd, outd = sys.argv[1], sys.argv[2]
try: lines = open(outd + "/layers.txt", encoding="utf-8").read().splitlines()
except OSError: print("FAIL: layers: no layers.txt", file=sys.stderr); sys.exit(1)
v = dict(l.split(": ", 1) for l in lines if ": " in l)
errs = []
def want(k, part):
    if part not in v.get(k, ""): errs.append("%s = %r lacks %r" % (k, v.get(k), part))
def lacks(k, part):
    if part in v.get(k, ""): errs.append("%s = %r has %r" % (k, v.get(k), part))
if "done" not in lines: errs.append("not done: %r" % lines[-1:])
white, blue, green, orange, purple = "(255 255 255)", "(0 0 255)", "(0 153 0)", "(255 128 0)", "(128 0 128)"
want("start", "shown=true panel=layers layersBtn=true list=1 rows=9 title=Layers")
lacks("start", "not available")
tree = "0:Base:1;0:Extra:0;0:[Languages];1:English:1;1:French:0;0:Notes:1;1:Locked:1:locked;0:[Additional Layers];1:Orphan:1:hidden"
want("rows", tree)
want("additional-open", ";0:[Additional Layers];1:Orphan:1")
lacks("additional-open", "Orphan:1:hidden")
want("orphan-off", "1:Orphan:0")
want("px-orphan", "orphan=%s" % white)
want("px-orphan-on", "orphan=(0 128 128)")
want("px-start", "base=(255 0 0) extra=%s ocmd=%s en=%s fr=%s locked=(77 77 77) orphan=(0 128 128)" % (white, white, orange, white))
want("text-start", "alpha=1 bravo=0 english=1 french=0 always=1")
want("thumb-start", "have=true px=%s" % white)
want("extra-on", "0:Extra:1;")
want("px-extra", "extra=%s ocmd=%s" % (blue, green))
want("text-extra", "bravo=1")
want("french-on", "1:English:0;1:French:1;")
want("px-french", "en=%s fr=%s" % (white, purple))
want("text-french", "english=0 french=1")
want("locked", "1:Locked:1:locked")
want("locked", "status=layer Locked is locked")
want("px-locked", "locked=(77 77 77)")
want("collapsed", "1:English:0:hidden;1:French:1:hidden;")
want("expanded", "1:English:0;1:French:1;")
want("thumb-after", "have=true px=%s" % blue)
want("saved", "dirty=false status=saved 1 new")
want("saved-rows", "0:Extra:1;0:[Languages];1:English:0;1:French:1;")
want("px-saved", "extra=%s ocmd=%s en=%s fr=%s" % (blue, green, white, purple))
want("reopened", "shown=true panel=layers layersBtn=true")
want("reopened-rows", tree)
want("px-reopened", "extra=%s ocmd=%s en=%s fr=%s" % (white, white, orange, white))
want("text-reopened", "alpha=1 bravo=0 english=1 french=0")
want("oc-nomode", "shown=false")
want("oc-nomode", "layersBtn=true")
want("oc-noorder", "shown=true panel=layers layersBtn=true list=1 rows=7")
lacks("oc-noorder-rows", "Additional")
want("oc-noorder-rows", "0:Base:1;0:Extra:0;0:Notes:1;0:English:1;0:French:0;0:Locked:1:locked;0:Orphan:1")
want("plain", "shown=false")
want("plain", "layersBtn=false")
lacks("plain", "not available")
# Save wrote an incremental update that leaves /OCProperties (and the catalog) alone.
orig = open(ocd + "/oc.pdf", "rb").read()
saved = open(ocd + "/saved.pdf", "rb").read()
if not saved.startswith(orig) or len(saved) <= len(orig):
    errs.append("saved.pdf is not an incremental update of oc.pdf")
else:
    tail = saved[len(orig):]
    for bad in [b"OCProperties", b"/OCGs", b"/ON", b"/OFF", b"\n1 0 obj", b"\n21 0 obj"]:
        if bad in tail: errs.append("the update writes %r" % bad)
for e in errs: print("FAIL: layers: %s" % e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/oc" "$work/out-oc" || fail=1
if command -v qpdf >/dev/null 2>&1; then
  qpdf --check "$work/oc/saved.pdf" >/dev/null 2>&1 || { echo "FAIL: layers: qpdf --check saved.pdf" >&2; fail=1; }
fi

case_begin "2 bad inputs"
# 2. Bad inputs: the viewer must not crash and must report the error.
printf 'this is not a PDF\n' > "$work/garbage.pdf"
for f in "$work/garbage.pdf" "SRC/TEST/adversarial/pages-kids-cycle.pdf" "$work/missing.pdf"; do
  d="$work/bad-$(basename "$f" .pdf)"
  if run_viewer "$d" "$f"; then
    status="$(grep '^status:' "$d/state.txt" || true)"
    echo "$(basename "$f"): $status"
    case "$status" in
      *cannot*|*error*|*could\ not\ be\ opened*|*no\ pages*|*page\ 1/*) ;;
      *) echo "FAIL: no error shown for $f" >&2; fail=1 ;;
    esac
    # Task 19.7 (LIN-4): a file that cannot open shows a message in the page area and the
    # window keeps the no-document title.
    case "$status" in
      *could\ not\ be\ opened*)
        grep '^open-message:' "$d/state.txt" || true
        grep -qx 'title: LeanPDF' "$d/state.txt" \
          || { echo "FAIL: the window took the name of $f: $(grep '^title:' "$d/state.txt")" >&2; fail=1; }
        grep -q '^open-message: .* could not be opened\. | ' "$d/state.txt" \
          || { echo "FAIL: no message in the page area for $f" >&2; fail=1; } ;;
    esac
  else
    echo "FAIL: viewer exited with an error on $f" >&2
    fail=1
  fi
done
for want in "garbage:is damaged or is not a PDF file" "missing:could not be read"; do
  grep -q "^open-message: .*${want#*:}" "$work/bad-${want%%:*}/state.txt" 2>/dev/null \
    || { echo "FAIL: ${want%%:*}.pdf: the page area does not say \"${want#*:}\"" >&2; fail=1; }
done
case_end

case_begin "19.7 limit message"
# 19.7 (LIN-3). A page whose content stream expands past the 256 MiB limit (the 1 GiB flate
# bomb): the page frame says so in a plain sentence, no internal name (`LimitKind`, `LeanPdf.`)
# anywhere in the window's texts.
d="$work/bomb"
if run_viewer "$d" "SRC/TEST/adversarial/bombs/flate-1g.pdf"; then
  grep -E '^(title|status|page-message):' "$d/state.txt" || true
  grep -q '^page-message: Page 1 was not drawn\. | The document uses a stream whose data is larger than the 256 MiB limit\.$' "$d/state.txt" \
    || { echo "FAIL: 19.7: no plain limit message on page 1" >&2; fail=1; }
  if grep -q -E 'LimitKind|LeanPdf\.' "$d/state.txt"; then
    echo "FAIL: 19.7: an internal name reaches the window" >&2; fail=1
  fi
else
  echo "FAIL: 19.7: viewer exited with an error on the bomb" >&2; fail=1
fi
case_end

# New cases go here, each starting with `case_begin "NAME"` so the summary names it.

case_begin "22.4 repaired/encrypted flags"
# 22.4. The open file's flags (H6, `State.flagText`/`flagNote`): a repairable file (the golden
# broken-startxref.pdf, startxref beyond the end of the file), the same file with an empty page
# tree (the zero-page status message), an encrypted file (rc4-128.pdf, empty user password)
# and a plain one: the title says "(repaired)" / "(encrypted)" and the status line explains
# it; the plain file has neither.
mkdir -p "$work/flags"
cp SRC/TEST/golden/header/broken-startxref.pdf "$work/flags/broken.pdf"
sed 's#/Kids \[3 0 R\] /Count 1#/Kids [] /Count 0#' SRC/TEST/golden/header/broken-startxref.pdf \
  > "$work/flags/broken-empty.pdf"
cp SRC/TEST/adversarial/encrypted/rc4-128.pdf "$work/flags/rc4-128.pdf"
cp SRC/TEST/golden/header/minimal-valid.pdf "$work/flags/plain.pdf"
flag_check() { # NAME TITLE-REGEX STATUS-REGEX
  local d="$work/out-flags-$1"
  run_viewer "$d" "$work/flags/$1.pdf" || { echo "FAIL: flags: viewer exited with an error on $1.pdf" >&2; fail=1; return; }
  grep -E '^(title|status):' "$d/state.txt" | sed "s/^/  $1: /"
  grep -qE "^title: $2\$" "$d/state.txt" || { echo "FAIL: flags: $1.pdf: title" >&2; fail=1; }
  grep -qE "^status: $3" "$d/state.txt" || { echo "FAIL: flags: $1.pdf: status line" >&2; fail=1; }
}
flag_check broken 'broken\.pdf \(repaired\) - page 1/1 - LeanPDF' \
  '.*; repaired \(the file is damaged: it was opened by the repair path'
flag_check broken-empty 'broken-empty\.pdf \(repaired\) - no pages - LeanPDF' \
  '.*: the document has no pages; repaired \(the file is damaged'
flag_check rc4-128 'rc4-128\.pdf \(encrypted\) - page 1/1 - LeanPDF' \
  '.*; encrypted \(opened with the empty user password\)'
flag_check plain 'plain\.pdf - page 1/1 - LeanPDF' '.*'
if grep -qE 'repaired|encrypted' "$work/out-flags-plain/state.txt"; then
  echo "FAIL: flags: a plain file is flagged" >&2; fail=1
fi
case_end

case_begin "1x undo"
# 1x. Delete and undo/redo on marks (task 10.7, LEANPDF_VIEWER_SMOKE_MODE=undo, `Viewer.Smoke.smokeUndo`)
# on a copy of the text PDF of 1d: Backspace removes the selected highlight, Ctrl+Z restores it
# (pixels), Ctrl+Shift+Z removes it again, undoing everything is clean (Undo disabled); a
# note's text edit and creation are undone and redone; after Ctrl+S (Overwrite) the saved
# highlight is deleted with Delete and restored with Ctrl+Z (clean again, drawn from the
# file), then recoloured green and saved: the file holds both marks; with the highlight
# selected, Backspace and Delete typed into the find entry and a note popup edit their text
# (marks and page unchanged). Task 28.6: Delete and Backspace delete the note whose popup is
# open and not in edit mode (n: a point note, c: the comment of the highlight h), typed in the
# popup or in the main window, and undo restores it; repeats of the key delete no other mark;
# in edit mode, the page field and the free-text box they edit text. Clicks carry -time and take `world`'s position from the current
# view each time (task 10.14: on Aqua untimed clicks were double clicks selecting the word, so
# the note became the highlight's comment and went with it). Externally: qpdf --check.
mkdir -p "$work/undo" "$work/out-undo"
cp "$work/text.pdf" "$work/undo/text.pdf"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=undo run_viewer "$work/out-undo" "$work/undo/text.pdf"
cat "$work/out-undo/undo.txt"
python3 -I -c '
import sys
v = dict(l.split(": ", 1) for l in open(sys.argv[1], encoding="utf-8").read().splitlines() if ": " in l)
want = {
    "start": "0 white disabled disabled",
    "highlighted": "1 tinted true normal disabled",
    "select-click": "true false",
    "backspace": "true 0 white normal disabled",
    "undo-delete": "1 tinted true normal normal",
    "redo-delete": "0 white normal disabled",
    "undo-all": "0 white false false disabled normal",
    "undo-empty": "0 nothing to undo",
    "redo-highlight": "1 tinted normal normal",
    "note": "true first normal disabled",
    "note-anchor": "(some point)",
    "note-edited": "second",
    "note-undo1": "first",
    "note-undo2": "[]",
    "note-undo3": "<none> 1",
    "note-redo": "first 2 normal normal",
    "saved": "true 2 false false tinted disabled disabled",
    "saved-select": "true false",
    "saved-delete": "true 1 true true white normal",
    "saved-undo": "2 false false tinted disabled true true",
    "resaved": "2 false (some green) 83 255 188 disabled disabled",
    "file-marks": "2 2",
    "find-keys": "ad 2 true false true",
    "note-keys": "fst 2 true",
    "note-far": "true point false",
    "note-inside": "quads false",
    "popup-open-Delete": "disabled-n nch sel=n",
    "popup-Delete": "closed ch sel=- note deleted",
    "popup-undo-Delete": "nch sel=- first",
    "popup-open-BackSpace": "disabled-n nch sel=n",
    "popup-BackSpace": "closed ch sel=- note deleted",
    "popup-undo-BackSpace": "nch sel=- first",
    "edit-Delete": "fist normal-n nch sel=n",
    "edit-BackSpace": "fst normal-n nch sel=n",
    "edit-main": "fst normal-n nch sel=n",
    "comment-Delete.c": "disabled-c nch sel=h | closed nh sel=- | nh sel=-",
    "comment-BackSpace.c": "disabled-c nch sel=h | closed nh sel=- | nh sel=-",
    "comment-Delete.note.b.edit": "disabled-c nch sel=h | closed nh sel=- | nh sel=-",
    "comment-BackSpace.note.b.edit": "disabled-c nch sel=h | closed nh sel=- | nh sel=-",
    "page-keys": "14 nch sel=h",
    "box-keys": "ad nch sel=h mapped=1",
}
errs = ["undo %s: %r, expected %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
for e in errs: print("FAIL: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-undo/undo.txt" || fail=1
if command -v qpdf >/dev/null 2>&1; then
  qpdf --check "$work/undo/text.pdf" >/dev/null 2>&1 || { echo "FAIL: undo: qpdf --check" >&2; fail=1; }
else echo "viewer-smoke: qpdf missing, check skipped"; fi
case_begin "10.6 dismiss"
# 10.6. Escape and click-away dismiss every transient (task 10.6, LEANPDF_VIEWER_SMOKE_MODE=dismiss,
#     `Viewer.Smoke.smokeDismiss`, rule in `Toolbar.Transient`) on the text PDF: the find bar closes
#     on a drag on the page (which still selects) and on Escape; Ctrl+F closes the go-to bar;
#     a press inside the go-to bar keeps it, one on the status line closes it; the Highlight
#     and Add text pop-overs stay on presses inside them and on the page, close on a press
#     elsewhere and on Escape (tool / mode stay on); the colour picker closes on a press off
#     the page; a note popup closes on a press on the page keeping its typed text (9.r12) and,
#     on Escape in the main window (the typed draft goes).
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=dismiss run_viewer "$work/out-dismiss" "$work/text.pdf" || true
cat "$work/out-dismiss/dismiss.txt" 2>/dev/null | cut -c1-160 || true
python3 -I -c '
import sys
try: lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError: print("FAIL: dismiss: no dismiss.txt", file=sys.stderr); sys.exit(1)
v = dict(l.split(": ", 1) for l in lines if ": " in l)
want = {
    "find-open": "1 focus=.find.e",
    "find-drag": "0 sel=true focus=.c",
    "find-esc": "0",
    "goto-open": "1",
    "goto-rival": "goto=0 find=1",
    "goto-inside": "1",
    "goto-away": "0",
    "hl-open": "1 tool=true",
    "hl-inside": "1",
    "hl-page": "1",
    "hl-away": "0 tool=true",
    "hl-reopen": "1 tool=true",
    "hl-esc": "0 tool=true",
    "hl-off": "false",
    "ed-open": "1 text=true",
    "ed-away": "0 text=true",
    "ed-esc": "0 text=true",
    "picker-open": "true",
    "picker-away": "false false",
    "note-inside": "1",
    "note-away": "popup=0 notes=1 text=kept by a click away",
    "note-open": "popup=1 notes=2",
    "note-esc": "popup=0 notes=1",
}
import os, re
if os.environ.get("LEANPDF_SMOKE_BG") == "1":  # no keyboard focus in background mode
    nf = lambda s: re.sub(r" ?focus=\S*", "", s)
    want = {k: nf(w) for k, w in want.items()}; v = {k: nf(x) for k, x in v.items()}
errs = ["%s = %r, want %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
if "done" not in lines: errs.append("not done: %r" % lines[-1:])
for e in errs: print("FAIL: dismiss: %s" % e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-dismiss/dismiss.txt" || fail=1

case_begin "10.10 tint"
# 10.10. Highlight fills (LEANPDF_VIEWER_SMOKE_MODE=tint, `Viewer.Smoke.smokeTint`) on a generated page:
# "Hello safe world" over a black marker under "safe" (as 1d), then 40 lines of 14 "safe"s
# (561 search hits; Helvetica unpainted). On Aqua the selection (Ctrl+A) and the search hits
# are translucent photo image items above the page image (one photo per colour and size,
# none left once closed); the probed fill pixels composited over the probed page pixels keep
# the marker's ink dark and tint white paper (selection blue, current hit orange, other hits
# yellow). Background mode cannot capture the window, so the composite is computed here from
# the two image pixels and the stacking order. On X11 the hits stay stippled rectangles; the
# selection is photo items on both platforms (10.18). Drawing times are printed, not checked.
# Selection bands (10.18): Ctrl+A draws one band per line (41), each spanning its line's full
# width; the 40 body lines' bands touch (each bottom is the next top), the heading's band is not
# joined to them (paragraph break); a selection from mid line 3 to mid line 5 draws 3 bands
# (start glyph to line end, full line, line start to end glyph) that touch, and the paper
# between two selected lines is tinted (a sel photo pixel with alpha there).
python3 -I -c '
import sys
lines = b"".join(b"0 -15 Td (%s) Tj\n" % (b"safe " * 14) for _ in range(40))
c = (b"0 g 118.008 700 34.02 12.6 re f\n"
     b"BT /F1 18 Tf 72 700 Td (Hello safe world) Tj ET\n"
     b"BT /F1 12 Tf 72 675 Td " + lines + b"ET\n")
objs = [b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R "
        b"/Resources << /Font << /F1 5 0 R >> >> >>",
        b"<< /Length %d >>\nstream\n" % len(c) + c + b"endstream",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"]
out = bytearray(b"%PDF-1.4\n")
offs = []
for i, body in enumerate(objs, start=1):
    offs.append(len(out))
    out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
x = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
out += b"".join(b"%010d 00000 n \n" % o for o in offs)
out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
open(sys.argv[1], "wb").write(out)
' "$work/tint.pdf"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=tint run_viewer "$work/out-tint" "$work/tint.pdf" \
  || { echo "FAIL: tint: run failed" >&2; fail=1; }
cat "$work/out-tint/tint.txt" 2>/dev/null || true
python3 -I -c '
import re, sys
try: lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError: print("FAIL: tint: no tint.txt", file=sys.stderr); sys.exit(1)
v = dict(l.split(": ", 1) for l in lines if ": " in l)
errs = []
if "done" not in lines: errs.append("not done: %r" % lines[-1:])
aqua = v.get("aqua") == "true"
if aqua != (sys.argv[2] == "aqua"): errs.append("aqua = %r on %s" % (v.get("aqua"), sys.argv[2]))
kind = "image" if aqua else "rectangle"
kv = lambda k: dict(re.findall(r"(\w+)=(\S+)", v.get(k, "")))
sel, hit, closed = kv("sel"), kv("hit"), kv("closed")
if sel.get("kind") != "image": errs.append("selection drawn as %r, want image (both platforms, 10.18)" % sel.get("kind"))
if hit.get("kind") != kind: errs.append("hits drawn as %r, want %s" % (hit.get("kind"), kind))
if int(sel.get("items", 0)) != 41: errs.append("select-all: %r items, want one band per line (41)" % sel.get("items"))
# Selection bands (10.18).
bands = lambda k: [tuple(int(t) for t in b.split(",")) for b in v.get(k, "").split(";") if b.count(",") == 3]
sb, lx = bands("sel-bands"), [tuple(int(t) for t in b.split(",")) for b in v.get("sel-lines", "").split(";") if "," in b]
print("tint sel-bands: %d bands, first %r, last %r" % (len(sb), sb[:2], sb[-1:]))
if len(sb) != 41 or len(lx) != 41: errs.append("select-all: %d bands, %d lines, want 41" % (len(sb), len(lx)))
else:
    for i, (b, l) in enumerate(zip(sb, lx)):
        if abs(b[0] - l[0]) > 1 or abs(b[2] - l[1]) > 1: errs.append("band %d x %r, line %r" % (i, (b[0], b[2]), l)); break
    for i in range(1, 40):
        if sb[i][3] != sb[i + 1][1]: errs.append("bands %d/%d do not touch: %r %r" % (i, i + 1, sb[i], sb[i + 1])); break
    if sb[0][3] >= sb[1][1]: errs.append("heading band joined to the body: %r %r" % (sb[0], sb[1]))
    if not all(b[3] - b[1] >= 15 for b in sb[1:]): errs.append("body bands thinner than a line: %r" % sb[1:3])
s3 = bands("sel3-bands")
ends = [int(t) for t in v.get("sel3-ends", "").split(",") if t.lstrip("-").isdigit()]
print("tint sel3: %r ends %r" % (s3, ends))
if len(s3) != 3 or len(ends) != 2 or len(lx) != 41: errs.append("3-line selection: %r ends %r" % (s3, v.get("sel3-ends")))
else:
    (f, m, l) = s3
    if abs(f[0] - ends[0]) > 1 or abs(f[2] - lx[3][1]) > 1: errs.append("first band %r: want start %d to line end %d" % (f, ends[0], lx[3][1]))
    if abs(m[0] - lx[4][0]) > 1 or abs(m[2] - lx[4][1]) > 1: errs.append("interior band %r: want line %r" % (m, lx[4]))
    if abs(l[0] - lx[5][0]) > 1 or abs(l[2] - ends[1]) > 1: errs.append("last band %r: want line start %d to end %d" % (l, lx[5][0], ends[1]))
    if f[3] != m[1] or m[3] != l[1]: errs.append("3-line bands do not touch: %r" % (s3,))
gap = re.search(r"sel=image\((\d+) (\d+) (\d+) (\d+)\)", v.get("sel3-gap", ""))
if not gap or int(gap.group(4)) == 0: errs.append("paper between selected lines not tinted: %r" % v.get("sel3-gap"))
if int(hit.get("items", 0)) != 561: errs.append("search: %r hit items, want 561" % hit.get("items"))
if "hit 1/561 on page 1" not in v.get("hit", ""): errs.append("search status: %r" % v.get("hit"))
# 29.10 (13.68): the find bar takes room from the page area, which is drawn again 100 ms later.
print("tint hit-later: %s" % v.get("hit-later"))
later = re.match(r"canvas \((\d+), (\d+)\) -> \((\d+), (\d+)\) calm=true status=", v.get("hit-later", ""))
if not later or later.group(2) == later.group(4): errs.append("opening the find bar did not resize the page area: %r" % v.get("hit-later"))
if "hit 1/561 on page 1" not in v.get("hit-later", ""): errs.append("the later redraw replaced the search result: %r" % v.get("hit-later"))
if closed != {"items": "0", "photos": "0"}: errs.append("after closing: %r" % v.get("closed"))
if aqua and int(hit.get("photos", 99)) > 12:
    errs.append("561 hits made %r photos (one per colour and size expected)" % hit.get("photos"))
def probe(k):
    # [(tag, kind, (r, g, b, a) or None)] bottom to top
    out = []
    for part in v.get(k, "").split(";"):
        m = re.match(r"([^=]*)=(\w+)(?:\(([^)]*)\))?$", part)
        if not m: continue
        px = tuple(int(t) for t in m.group(3).split()) if m.group(3) and m.group(3)[0].isdigit() else None
        out.append((m.group(1), m.group(2), px))
    return out
over = lambda a, f, p: (f * a + p * (255 - a) + 127) // 255
def comp(k, tag, rgb, alpha):
    items = probe(k)
    pg = [i for i, t in enumerate(items) if t[0] == "pimg"]
    fl = [i for i, t in enumerate(items) if t[0] == tag]
    if not pg or not fl: errs.append("%s: page or %s item missing: %r" % (k, tag, v.get(k))); return None
    if fl[-1] < pg[0]: errs.append("%s: the fill lies under the page image" % k)
    p, f = items[pg[0]][2], items[fl[-1]][2]
    if p is None or f is None or len(f) != 4: errs.append("%s: pixels %r" % (k, v.get(k))); return None
    if f[:3] != rgb or not alpha[0] <= f[3] <= alpha[1]:
        errs.append("%s: fill pixel %r, want %r at alpha %r" % (k, f, rgb, alpha))
    c = tuple(over(f[3], f[i], p[i]) for i in range(3))
    print("tint %s: page %r + fill %r -> %r" % (k, p[:3], f, c))
    return p[:3], c
lum = lambda c: (299 * c[0] + 587 * c[1] + 114 * c[2]) // 1000
# The selection is a photo fill on both platforms (10.18), the hits on Aqua only.
rs = [comp("sel-ink", "sel", (56, 116, 242), (64, 128)), comp("sel-paper", "sel", (56, 116, 242), (64, 128))]
if None not in rs:
    (pi, si), (pp, sp) = rs
    # The ink shows through: the fill over the marker stays much darker than over paper.
    if lum(si) + 100 > lum(sp): errs.append("selection hides the ink: %r vs paper %r" % (si, sp))
    if not (sp[2] - sp[0] > 40 and sp[0] < 230 and sp[0] > 100): errs.append("selection paper tint %r" % (sp,))
if aqua:
    r = [comp("hit-ink", "hit", (255, 165, 0), (96, 160)), comp("hit-paper", "hit", (255, 255, 0), (96, 160))]
    if None not in r and None not in rs:
        (pi, si), (pp, sp) = rs
        (hpi, hi), (hpp, hp) = r
        if max(pi + hpi) > 64 or min(pp + hpp) < 250: errs.append("probe points: ink %r %r, paper %r %r" % (pi, hpi, pp, hpp))
        if lum(hi) + 60 > lum(hp): errs.append("current hit hides the ink: %r vs paper %r" % (hi, hp))
        # The paper is tinted, not white and not opaque colour.
        if not (hp[0] > 240 and hp[1] > 240 and 80 < hp[2] < 200): errs.append("hit paper tint %r" % (hp,))
for k in ("ms-sel", "ms-hits", "ms-all", "ms-all-other", "ms-fullpage-photo"):
    print("tint %s: %s" % (k, v.get(k)))
for e in errs: print("FAIL: tint: %s" % e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-tint/tint.txt" "$platform" || fail=1

case_begin "10.8 tools"
# 10.8. Select-text tool and cursors (LEANPDF_VIEWER_SMOKE_MODE=tools, `Viewer.Smoke.smokeTools`, model
#     `Toolbar.Mode` / `Toolbar.cursorFor`) on a page with "Hello safe world" and a link over
#     blank paper: Select text is the default tool, pressed; the canvas cursor is the I-beam
#     over text, the hand over the link, the default arrow on blank paper; Draw unpresses
#     Select text and shows the crosshair (at once and over text); its button again gives
#     Select text back; Escape keeps Highlight on, the Select text button ends it; Add text
#     shows the I-beam over the link.
python3 -I -c '
import sys
c = b"BT /F1 18 Tf 72 700 Td (Hello safe world) Tj ET\n"
objs = [b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R "
        b"/Resources << /Font << /F1 5 0 R >> >> /Annots [6 0 R] >>",
        b"<< /Length %d >>\nstream\n" % len(c) + c + b"endstream",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
        b"<< /Type /Annot /Subtype /Link /Rect [72 500 300 540] /Border [0 0 0] /Dest [3 0 R /Fit] >>"]
out = bytearray(b"%PDF-1.4\n")
offs = []
for i, body in enumerate(objs, start=1):
    offs.append(len(out))
    out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
x = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
out += b"".join(b"%010d 00000 n \n" % o for o in offs)
out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
open(sys.argv[1], "wb").write(out)
' "$work/tools.pdf"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=tools run_viewer "$work/out-tools" "$work/tools.pdf" || true
cat "$work/out-tools/tools.txt" 2>/dev/null || true
python3 -I -c '
import sys
try: lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError: print("FAIL: tools: no tools.txt", file=sys.stderr); sys.exit(1)
v = dict(l.split(": ", 1) for l in lines if ": " in l)
want = {
    "tool0": "select select=1 highlight=0 text=0 draw=0",
    "select-state": "normal",
    "cursor-text": "[xterm]",
    "cursor-link": "[hand2]",
    "cursor-empty": "[]",
    "draw-on": "draw select=0 highlight=0 text=0 draw=1",
    "cursor-draw-still": "[crosshair]",
    "cursor-draw-text": "[crosshair]",
    "draw-off": "select select=1 highlight=0 text=0 draw=0",
    "cursor-after-draw": "[xterm]",
    "hl-on": "highlight select=0 highlight=1 text=0 draw=0 popover=true",
    "hl-esc": "highlight select=0 highlight=1 text=0 draw=0 popover=false",
    "select-btn": "select select=1 highlight=0 text=0 draw=0 popover=false",
    "select-again": "select select=1 highlight=0 text=0 draw=0",
    "text-on": "text select=0 highlight=0 text=1 draw=0",
    "cursor-text-link": "[xterm]",
    "cursor-select-link": "[hand2]",
}
errs = ["%s = %r, want %r" % (k, v.get(k), w) for k, w in want.items() if v.get(k) != w]
if "done" not in lines: errs.append("not done: %r" % lines[-1:])
for e in errs: print("FAIL: tools: %s" % e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-tools/tools.txt" || fail=1

case_begin "12.5 honest"
# 12.5. Honest UI for hidden content (LEANPDF_VIEWER_SMOKE_MODE=honest, `Viewer.Smoke.smokeHonest`)
#     on generated files: select all + copy on a page with a `3 Tr` line copies it and says
#     how many copied characters the page does not show; the trusted identity line (.ident,
#     file name and path, drawn by the viewer outside the page) is packed in document full
#     screen (/PageMode /FullScreen) and while /HideToolbar hides the toolbar, and gone after
#     Escape and on a plain file; saving a highlight gives no notice, deleting that saved
#     highlight and saving again gives the revision-retention notice.
mkdir -p "$work/honest"
python3 -I -c '
import sys
out = sys.argv[1]
def pdf(cat, content):
    objs = {1: "<< /Type /Catalog /Pages 2 0 R " + cat + " >>",
            2: "<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [0 0 612 792] >>",
            3: "<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
            4: "<< /Length %d >>\nstream\n%s\nendstream" % (len(content), content),
            5: "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"}
    body, offs = b"%PDF-1.7\n", {}
    for n in sorted(objs):
        offs[n] = len(body)
        body += ("%d 0 obj\n%s\nendobj\n" % (n, objs[n])).encode("latin-1")
    x = len(body)
    body += b"xref\n0 6\n0000000000 65535 f \n" + b"".join(b"%010d 00000 n \n" % offs[n] for n in range(1, 6))
    body += ("trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % x).encode()
    return body
text = "BT /F1 24 Tf 72 700 Td (Visible line) Tj ET BT /F1 24 Tf 3 Tr 72 650 Td (hidden words) Tj ET"
open(out + "/ocr.pdf", "wb").write(pdf("", text))
open(out + "/full.pdf", "wb").write(pdf("/PageMode /FullScreen", text))
open(out + "/prefs.pdf", "wb").write(pdf("/ViewerPreferences << /HideToolbar true >>", text))
' "$work/honest"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=honest run_viewer "$work/out-honest" "$work/honest/ocr.pdf" || true
cat "$work/out-honest/honest.txt" 2>/dev/null || true
python3 -I -c '
import sys
try: lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError: print("FAIL: honest: no honest.txt", file=sys.stderr); sys.exit(1)
v = dict(l.split(": ", 1) for l in lines if ": " in l)
errs = []
def has(k, *parts):
    for p in parts:
        if p not in v.get(k, ""): errs.append("%s lacks %r: %r" % (k, p, v.get(k)))
def lacks(k, p):
    if k not in v or p in v[k]: errs.append("%s has %r (or is missing): %r" % (k, p, v.get(k)))
has("copy", "hidden-in-clipboard=true", "status=copied ", "; the copied text includes 12 characters that are not visible on the page")
has("plain", "ident= ")
for f in ["full", "prefs"]:
    has(f, "ident=pack", "text=LeanPDF is showing %s.pdf (" % f, "/%s.pdf) - this line is drawn by LeanPDF" % f)
    has(f + "-escape", "ident= full=false")
has("full", "full=true", "full screen (Escape leaves)")
has("prefs", "the document hides parts of the window")
has("save1", "marks=1 saved=1", "status=saved 1 new, changed or deleted mark(s)")
lacks("save1", "deleted mark(s) are still")
has("deleted", "dirty=true deletedSaved=1")
has("save2", "marks=0", "note: the 1 deleted mark(s) are still in the file" + chr(39) + "s earlier revision (Save only appends an update) and can be recovered from it")
if "done" not in lines: errs.append("not done: %r" % lines[-1:])
for e in errs: print("FAIL: honest: %s" % e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-honest/honest.txt" || fail=1

case_begin "12.2c worker"
# 12.2c. The document worker (LEANPDF_VIEWER_SMOKE_MODE=worker, `Viewer.Smoke.smokeWorker`, deadline
#     LEANPDF_WORKER_DEADLINE_MS=4000): the two-page PDF's pages come from the worker; render
#     times in the viewer process and through the worker are printed (reported only);
#     (a) no-block: workers that sleep 1.5 s before each render (`Worker.TestHooks`), no event
#     waiting for renders, a 10 ms Tcl heartbeat: the zoom event returns at once, the largest
#     heartbeat gap stays under 250 ms, the page arrives; (b) kill/restart: workers that sleep
#     ten minutes: after the deadline the page and the status line say "rendering stopped: the
#     document took too long", the worker was killed (timeouts counted); (c) the same document
#     renders again in a fresh worker; (d) the next file (the corpus paper of
#     LEANPDF_SMOKE_WORKER_PAPER when present, else the nav PDF of 1e) opens, renders and has
#     its outline, read by its own worker.
wpaper="${LEANPDF_SMOKE_WORKER_PAPER-SRC/TEST/corpus/files/arxiv-1706.03762.pdf}"
mkdir -p "$work/out-worker"
if [ -n "$wpaper" ] && [ -f "$wpaper" ]; then cp "$wpaper" "$work/out-worker/next.pdf"
else cp "$work/nav.pdf" "$work/out-worker/next.pdf"; fi
if [ ! -x "$repo/.lake/build/bin/worker" ]; then
  echo "FAIL: worker: no worker executable" >&2; fail=1
else
  LEANPDF_VIEWER_SMOKE_MODE=worker LEANPDF_WORKER_DEADLINE_MS=$((4000 * tscale)) \
    run_viewer "$work/out-worker" "$work/two.pdf" || { echo "FAIL: worker run failed" >&2; fail=1; }
  cat "$work/out-worker/worker.txt" 2>/dev/null || true
  python3 -I -c '
import os, re, sys
try: lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError: print("FAIL: worker: no worker.txt", file=sys.stderr); sys.exit(1)
v = dict(l.split(": ", 1) for l in lines if ": " in l)
errs = []
def need(cond, msg):
    if not cond: errs.append(msg)
def num(k, rx):
    m = re.search(rx, v.get(k, ""))
    return int(m.group(1)) if m else -1
if "error" in v: errs.append("smoke step failed: %s" % v["error"])
need(re.match(r"page 1 image \d+x\d+ worker-renders [1-9]", v.get("open", "")), "open: %r" % v.get("open"))
need(num("open", r"spawns (\d+)") == 1, "open: one worker expected: %r" % v.get("open"))
need("worker" in v.get("measure-a", ""), "measure-a: %r" % v.get("measure-a"))
# Task 12.2d: the page text index and links came from the worker and equal the in-process ones.
need(num("text", r"worker-texts (\d+)") >= 1 and "same-text true" in v.get("text", "")
     and num("text", r"chars (\d+)") >= 0, "text: %r" % v.get("text"))
need(num("text", r"worker-links (\d+)") >= 1 and "same-links true" in v.get("text", ""),
     "links: %r" % v.get("text"))
print("worker: text: %s" % v.get("text"))
need(0 <= num("a-event-ms", r"(\d+)") < 250, "the zoom event blocked: %r" % v.get("a-event-ms"))
need(v.get("noblock", "").startswith("image "), "no-block: no page image: %r" % v.get("noblock"))
need(num("noblock", r"elapsed-ms (\d+)") >= 1500, "no-block: the stall did not happen: %r" % v.get("noblock"))
need(0 <= num("noblock", r"max-gap-ms (\d+)") < 250, "no-block: the heartbeat stalled: %r" % v.get("noblock"))
need(0 <= num("b-event-ms", r"(\d+)") < 250, "the zoom event blocked (b): %r" % v.get("b-event-ms"))
need("error: rendering stopped: the document took too long" in v.get("stalled", ""), "stalled page: %r" % v.get("stalled"))
need(num("stalled", r"timeouts (\d+)") >= 1, "no timeout counted: %r" % v.get("stalled"))
S = int(os.environ["LEANPDF_TIME_SCALE"])
need(4000 * S <= num("stalled", r"elapsed-ms (\d+)") < 30000 * S, "stalled: elapsed: %r" % v.get("stalled"))
need(0 <= num("stalled", r"max-gap-ms (\d+)") < 250, "stalled: the heartbeat stalled: %r" % v.get("stalled"))
need("cannot render: rendering stopped: the document took too long" in v.get("stalled-status", ""), "status: %r" % v.get("stalled-status"))
need(v.get("respawn", "").startswith("image ") and num("respawn", r"spawns (\d+)") > num("stalled", r"spawns (\d+)"),
     "same document in a fresh worker: %r" % v.get("respawn"))
need(re.match(r"page 1/\d+ image \d+x\d+ outline [1-9]", v.get("next", "")), "next file: %r" % v.get("next"))
need(num("next", r"spawns (\d+)") > num("respawn", r"spawns (\d+)"), "next file: no new worker: %r" % v.get("next"))
need("rendered in" in v.get("next-status", ""), "next status: %r" % v.get("next-status"))
need("done" in lines, "the run did not finish")
for k in ["measure-a", "measure-b"]: print("worker: %s: %s" % (k, v.get(k)))
for e in errs: print("FAIL: worker: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-worker/worker.txt" || fail=1
fi

case_begin "29.9 opening"
# 29.9. Opening through the document worker (LEANPDF_VIEWER_SMOKE_MODE=opening,
#     `Viewer.Smoke.smokeOpening`, deadline LEANPDF_WORKER_DEADLINE_MS=4000, substitute fonts off).
#     The viewer reads the file, the worker parses it. A reading session (text, links, search, a
#     mark, thumbnails) leaves this process without a parse (`parsed false`). Then every open
#     returns at once while a 10 ms Tcl heartbeat runs, whose largest gap stays under 250 ms:
#     (stall, facts) workers that sleep ten minutes before `openDoc` or `docFacts`: at the deadline
#     there is no document and the window says "the document took too long"; (next) the next file
#     opens, its outline after it; (again) the reopen of a save keeps page,
#     outline panel and message; (att) the size and the bytes of an attachment; (b) b.pdf, opened
#     while a.pdf stalls, is there long before the deadline of a.pdf, its font warning after it; (closed) a stalled open that is
#     closed leaves nothing behind; (bad) a file that is no PDF; (wide, long) hostile files.
O="$work/out-opening"; mkdir -p "$O"
for f in stall a; do cp "$work/two.pdf" "$O/$f.pdf"; done
cp "$work/text.pdf" "$O/b.pdf"   # Helvetica, not embedded: a font warning
cp "$work/nav.pdf" "$O/next.pdf"
cp "$work/att/att.pdf" "$O/att.pdf"
printf 'this is not a PDF\n' > "$O/garbage.pdf"
cp SRC/TEST/adversarial/wide-dict.pdf "$O/wide.pdf"
cp SRC/TEST/adversarial/long-path.pdf "$O/long.pdf"
LEANPDF_SUBST_FONTS=0 LEANPDF_VIEWER_SMOKE_MODE=opening LEANPDF_WORKER_DEADLINE_MS=$((4000 * tscale)) \
  viewer_timeout=120 run_viewer "$O" "$work/text.pdf" || { echo "FAIL: opening run failed" >&2; fail=1; }
cat "$O/opening.txt" 2>/dev/null || true
python3 -I -c '
import os, re, sys
S = int(os.environ["LEANPDF_TIME_SCALE"])
try: lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError: print("FAIL: opening: no opening.txt", file=sys.stderr); sys.exit(1)
v = dict(l.split(": ", 1) for l in lines if ": " in l)
errs = []
def need(cond, msg):
    if not cond: errs.append(msg)
def num(k, rx):
    m = re.search(rx, v.get(k, ""))
    return int(m.group(1)) if m else -1
if "error" in v: errs.append("smoke step failed: %s" % v["error"])
need(re.match(r"doc true pages 2 image \d+x\d+ parsed false worker-renders [1-9]\d* text [1-9]\d* links 0 worker-links [1-9]\d* marks 1 ",
              v.get("open", "")), "reading session: %r" % v.get("open"))
need("hit 1/" in v.get("open-found", ""), "search: %r" % v.get("open-found"))
opened = ["next", "b", "wide", "long", "att"]
for p in ["stall", "facts", "closed", "bad"] + opened:
    need(0 <= num(p + "-event-ms", r"(\d+)") < 250, "%s: the event blocked: %r" % (p, v.get(p + "-event-ms")))
    need(0 <= num(p, r"max-gap-ms (\d+)") < 250, "%s: the heartbeat stalled: %r" % (p, v.get(p)))
    need("parsed false" in v.get(p, ""), "%s: parsed in this process: %r" % (p, v.get(p)))
for p in ["stall", "facts", "a"]:
    f = "a.pdf" if p == "a" else "stall.pdf"
    need(v.get(p + "-meanwhile") == "opening true title %s - LeanPDF status opening %s..." % (f, f),
         "%s: meanwhile: %r" % (p, v.get(p + "-meanwhile")))
for p in ["stall", "facts"]:
    need(v.get(p, "").startswith("doc false pages 0 "), "%s: a document opened: %r" % (p, v.get(p)))
    need(4000 * S <= num(p, r"elapsed-ms (\d+)") < 30000 * S, "%s: elapsed: %r" % (p, v.get(p)))
    need("stall.pdf: cannot open: the document took too long (no answer within %d s" % (4 * S) in v.get(p + "-status", ""),
         "%s: status: %r" % (p, v.get(p + "-status")))
    need(v.get(p + "-area", "").startswith("stall.pdf could not be opened. |  | The document took too long"),
         "%s: page area: %r" % (p, v.get(p + "-area")))
    need(v.get(p + "-title") == "LeanPDF", "%s: title: %r" % (p, v.get(p + "-title")))
need(num("stall", r"timeouts (\d+)") == 1 and num("facts", r"timeouts (\d+)") == 2, "timeouts: %r %r" % (v.get("stall"), v.get("facts")))
for p in opened:
    need(re.match(r"doc true pages [1-9]\d* image \d+x\d+ ", v.get(p, "")), "%s: %r" % (p, v.get(p)))
    need("rendered in" in v.get(p + "-status", "") and v.get(p + "-area", "") == "",
         "%s: status: %r" % (p, v.get(p + "-status")))
need(re.search(r" outline [1-9]\d* sidebar true .* font-warning false ", v.get("next", "")), "next: outline: %r" % v.get("next"))
need(" font-warning true " in v.get("b", ""), "b: no font warning: %r" % v.get("b"))
need(num("next", r"spawns (\d+)") > num("facts", r"spawns (\d+)"), "next: no fresh worker: %r" % v.get("next"))
need(re.search(r"^doc true .* outline [1-9]\d* sidebar true ", v.get("again", "")), "again: %r" % v.get("again"))
need(v.get("again-status") == "the save\x27s words; and a note", "again: status: %r" % v.get("again-status"))
need(v.get("again-view") == "page 2 panel outline", "again: view: %r" % v.get("again-view"))
need(re.match(r"[12] ", v.get("att-asked", "")), "att: nothing asked: %r" % v.get("att-asked"))
need(re.match(r"10 KB \| saved attachment data.bin \(10240 bytes\) to saved.bin", v.get("att-got", "")), "att: %r" % v.get("att-got"))
need(v.get("a", "").startswith("opening true doc false "), "a: not stalled: %r" % v.get("a"))
need(num("b", r"elapsed-ms (\d+)") < 2000 * S, "b waited for a: %r" % v.get("b"))
need(num("b", r"timeouts (\d+)") == 2, "b: a ran into its deadline: %r" % v.get("b"))
need(v.get("closed", "").startswith("doc false pages 0 ") and v.get("closed-status", "").startswith("No file.")
     and v.get("closed-area") == "", "closed: %r %r" % (v.get("closed"), v.get("closed-status")))
need("garbage.pdf could not be opened. This file is damaged or is not a PDF file" in v.get("bad-status", ""),
     "bad: %r" % v.get("bad-status"))
need("done" in lines, "the run did not finish")
for e in errs: print("FAIL: opening: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$O/opening.txt" || fail=1

case_begin "29.9 no worker"
# 29.9. Without a worker (LEANPDF_VIEWER_SMOKE_MODE=fallback, `Viewer.Smoke.smokeFallback`; ledger,
#     Phase 29, P0 (a)). As released: LEANPDF_VIEWER_WORKER=0 changes nothing but a note in the
#     status line, and without a worker executable (LEANPDF_VIEWER_WORKER_EXE names a missing one)
#     nothing opens and the window says why; so with a worker that cannot confine itself (a
#     stand-in that ends with that exit code). With the operations `viewer-dev` passes
#     (LEANPDF_VIEWER_TEST_FALLBACK=1): the pages, the text and the outline come from this process
#     both times, and the status line says so.
printf '#!/bin/sh\nexit 4\n' > "$work/unconfined"; chmod +x "$work/unconfined"
for variant in release-off release-missing release-unconfined dev-off dev-missing; do
  d="$work/out-fallback-$variant"; rm -rf "$d"
  ( case "$variant" in dev-*) export LEANPDF_VIEWER_TEST_FALLBACK=1;; esac
    case "$variant" in
      *-off) export LEANPDF_VIEWER_WORKER=0;;
      *-missing) export LEANPDF_VIEWER_WORKER_EXE="$work/no-such-worker";;
      *-unconfined) export LEANPDF_VIEWER_WORKER_EXE="$work/unconfined";;
    esac
    LEANPDF_VIEWER_SMOKE_MODE=fallback run_viewer "$d" "$work/nav.pdf" ) \
    || { echo "FAIL: no worker: the $variant run failed" >&2; fail=1; }
done
python3 -I -c '
import re, sys
errs = []
def get(variant):
    try: ls = open("%s/out-fallback-%s/fallback.txt" % (sys.argv[1], variant), encoding="utf-8").read().splitlines()
    except OSError: errs.append("%s: no fallback.txt" % variant); return {}
    return dict(l.split(": ", 1) for l in ls if ": " in l)
missing = "no document worker at %s/no-such-worker" % sys.argv[1]
drawn = r"doc true worker false parsed true pages 3 image \d+x\d+ worker-renders 0$"
want = {  # state, read, status (text in it), page area (start)
  "release-off": (r"doc true worker true parsed false pages 3 image \d+x\d+ worker-renders [1-9]", True,
                  "; LEANPDF_VIEWER_WORKER=0 ignored (it works only in viewer-dev)", ""),
  "release-missing": (r"doc false worker false parsed false pages 0 none worker-renders 0$", False,
                      "nav.pdf: cannot open: " + missing,
                      "nav.pdf could not be opened. |  | LeanPDF opens documents only in its document worker, and there is " + missing),
  "release-unconfined": (r"doc false worker true parsed false pages 0 none worker-renders 0$", False,
                         "nav.pdf: cannot open: the document worker stopped: it could not confine itself (exit 4)",
                         "nav.pdf could not be opened. |  | The document worker stopped: it could not confine itself (exit 4)"),
  "dev-off": (drawn, True, "; development build: pages render in this process (LEANPDF_VIEWER_WORKER=0)", ""),
  "dev-missing": (drawn, True, "; " + missing + " (development build: pages render in this process)", ""),
}
for k, (state, read, status, area) in want.items():
    v = get(k)
    print("no worker: %s: %s | %s | %s" % (k, v.get("state"), v.get("read"), v.get("status")))
    if not re.match(state, v.get("state", "")): errs.append("%s: state %r" % (k, v.get("state")))
    if bool(re.match(r"text ok links [1-9]\d* outline [1-9]", v.get("read", ""))) != read:
        errs.append("%s: read %r" % (k, v.get("read")))
    if status not in v.get("status", ""): errs.append("%s: status %r" % (k, v.get("status")))
    if not v.get("area", "").startswith(area) or (area == "" and v.get("area", "") != ""):
        errs.append("%s: page area %r" % (k, v.get("area")))
for e in errs: print("FAIL: no worker: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work" || fail=1
# The real `viewer-dev` starts without a worker and keeps running, as the shipped viewer does in case
# 17.4a. It has no background mode, so on macOS only a foreground run does this.
viewer_dev="$repo/.lake/build/bin/viewer-dev"
if [ ! -x "$viewer_dev" ]; then
  skip_case "29.9 viewer-dev" "viewer-dev not built (lake build viewer-dev)"
elif [ "$LEANPDF_SMOKE_BG" = 1 ]; then
  skip_case "29.9 viewer-dev" "background mode: viewer-dev would show its window; LEANPDF_SMOKE_FOREGROUND=1 runs it"
else
  rc=0
  "${wrap[@]}" timeout 6 env LEANPDF_VIEWER_WORKER=0 "$viewer_dev" "$work/two.pdf" >/dev/null 2>&1 || rc=$?
  echo "no worker: viewer-dev with LEANPDF_VIEWER_WORKER=0: exit $rc"
  [ "$rc" = 124 ] || { echo "FAIL: no worker: viewer-dev did not keep running (exit $rc)" >&2; fail=1; }
fi

case_begin "29.10 saving"
# 29.10. Saves and previews through the document worker (LEANPDF_VIEWER_SMOKE_MODE=saving,
#     `Viewer.Smoke.smokeSaving`, deadline LEANPDF_WORKER_DEADLINE_MS=3000): a save and its reopen;
#     a preview of a changed saved mark, one that stalls while text and links are still answered;
#     `saveBuild` and `strictCheck` stalled: every command that could lose a mark waits with a word,
#     the page still turns, and at the deadline the save ends with a message, the file and the marks
#     as they were; a refused save; Save As… with a stroke being drawn; an encrypted file; the
#     viewer has parsed nothing in any of it. Then (=saving-deaf) a checking worker that never reads
#     what it is sent, with a file larger than a pipe holds: the same ending at the deadline. Each
#     check writes `ok NAME` or `FAIL NAME: DETAIL`. The files that must stay are compared here too.
S="$work/out-saving"; D="$work/out-deaf"; mkdir -p "$S" "$D"
python3 -I -c '
import sys
def pdf(path, pad=0, extra=None):
    font = b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>"
    objs = [b"<< /Type /Catalog /Pages 2 0 R%s >>" % (b" /Perms << /DocMDP 9 0 R >>" if extra else b""),
            b"<< /Type /Pages /Kids [3 0 R 5 0 R] /Count 2 >>"]
    for i, t in enumerate([b"Hello safe world", b"The second page"]):
        c = b"BT /F1 18 Tf 72 700 Td (%s) Tj ET\n" % t
        objs += [b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents %d 0 R "
                 b"/Resources << /Font << /F1 7 0 R >> >> >>" % (4 + 2 * i),
                 b"<< /Length %d >>\nstream\n" % len(c) + c + b"endstream"]
    objs += [font, b"<< /Length %d >>\nstream\n" % pad + b"x" * pad + b"\nendstream"]
    if extra: objs.append(extra)
    out, offs = bytearray(b"%PDF-1.7\n"), []
    for i, body in enumerate(objs, start=1):
        offs.append(len(out)); out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
    x = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
    out += b"".join(b"%010d 00000 n \n" % o for o in offs)
    out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
    open(path, "wb").write(out)
s, d = sys.argv[1:]
pdf(s + "/doc.pdf"); pdf(s + "/other.pdf")
pdf(s + "/cert.pdf", extra=b"<< /Type /Sig /Filter /Adobe.PPKLite /SubFilter /adbe.pkcs7.detached "
    b"/Reference [<< /Type /SigRef /TransformMethod /DocMDP "
    b"/TransformParams << /Type /TransformParams /P 1 /V /1.2 >> >>] >>")
pdf(d + "/doc.pdf", pad=8 << 20)
' "$S" "$D"
cp SRC/TEST/adversarial/encrypted/rc4-128.pdf "$S/enc.pdf"
cp "$S/cert.pdf" "$work/saving-cert.pdf"; cp "$S/other.pdf" "$work/saving-other.pdf"
cp "$D/doc.pdf" "$work/saving-deaf.pdf"
# The checking worker is the one started without substitute fonts.
printf '#!/bin/sh\nfor a in "$@"; do [ "$a" = --no-subst ] && exec /bin/sleep 60; done\nexec /usr/bin/env -i "%s" "$@"\n' \
  "$repo/.lake/build/bin/worker" > "$work/deaf-worker"
chmod +x "$work/deaf-worker"
# Once before the clock runs: macOS asks Apple about a new script at its first launch, usually in 0.2 s;
# when no answer comes it waits 3 s, the deadline below (twice on 2026-12-24). With empty input the
# worker ends at once.
timeout 60 "$work/deaf-worker" < /dev/null > /dev/null 2>&1 || true
LEANPDF_VIEWER_SMOKE_MODE=saving LEANPDF_WORKER_DEADLINE_MS=$((3000 * tscale)) viewer_timeout=120 \
  run_viewer "$S" "$S/doc.pdf" || { echo "FAIL: saving run failed" >&2; fail=1; }
LEANPDF_VIEWER_SMOKE_MODE=saving-deaf LEANPDF_WORKER_DEADLINE_MS=$((3000 * tscale)) \
  LEANPDF_VIEWER_WORKER_EXE="$work/deaf-worker" run_viewer "$D" "$D/doc.pdf" \
  || { echo "FAIL: saving-deaf run failed" >&2; fail=1; }
for r in "$S" "$D"; do
  touch "$r/saving.txt"
  echo "$(basename "$r"): $(grep -c '^ok ' "$r/saving.txt" || true) checks passed"
  if grep -vE '^(ok .*|done)$' "$r/saving.txt" >&2; then echo "FAIL: 29.10 saving" >&2; fail=1; fi
  [ "$(tail -n 1 "$r/saving.txt")" = done ] || { echo "FAIL: $r: the run did not reach its end" >&2; fail=1; }
done
cmp "$S/cert.pdf" "$work/saving-cert.pdf" && cmp "$S/other.pdf" "$work/saving-other.pdf" \
  && cmp "$D/doc.pdf" "$work/saving-deaf.pdf" || { echo "FAIL: 29.10: a refused save changed a file" >&2; fail=1; }

case_begin "29.12c worker starts"
# 29.12c. A worker that is killed before its first answer is replaced, twice at most, before it is sent
#     any document (LEANPDF_VIEWER_SMOKE_MODE=starts, `Viewer.Smoke.smokeStarts`: 30 workers tried
#     once each, then 30 started as the viewer does). On macOS Tcl's fork handler rarely gets a worker
#     killed; here stand-ins do it: one that kills itself in two of three starts, and one that exits
#     with 4, as a worker that cannot confine itself, which must not be tried again. By hand:
#     =starts-long, 2,000 each.
D="$work/out-starts"; mkdir -p "$D"
printf '#!/bin/sh\necho x >> "%s"\nn=$(/usr/bin/wc -l < "%s")\n[ $((n %% 3)) = 0 ] || kill -9 $$\nexec /usr/bin/env -i "%s" "$@"\n' \
  "$D/count" "$D/count" "$repo/.lake/build/bin/worker" > "$D/dying-worker"
printf '#!/bin/sh\necho x >> "%s"\nexit 4\n' "$D/count4" > "$D/refusing-worker"
chmod +x "$D/dying-worker" "$D/refusing-worker"
starts_run() { # starts_run NAME WORKER ONE-TRY-LOST VIEWER-LOST
  mkdir -p "$D/$1"
  LEANPDF_VIEWER_SMOKE_MODE=starts LEANPDF_VIEWER_WORKER_EXE="$2" run_viewer "$D/$1" "$work/two.pdf" \
    || { echo "FAIL: 29.12c: the run $1 failed" >&2; fail=1; }
  sed "s/^/starts $1: /" "$D/$1/starts.txt"
  grep -q "^one try: 30 started, $3 without an answer" "$D/$1/starts.txt" \
    && grep -q "^as the viewer: 30 started, $4 without an answer" "$D/$1/starts.txt" \
    || { echo "FAIL: 29.12c $1: expected $3 and $4 workers without an answer" >&2; fail=1; }
}
starts_run dying "$D/dying-worker" 20 0
starts_run refusing "$D/refusing-worker" 30 30
[ "$(wc -l < "$D/count4" | tr -d ' ')" -le 62 ] \
  || { echo "FAIL: 29.12c: a worker that refuses to run was started again" >&2; fail=1; }

case_begin "29.11 full page"
# 29.11. A page with 4,090 annotations of another program (LEANPDF_VIEWER_SMOKE_MODE=full,
#     `Viewer.Smoke.smokeFull`): six marks are made, among them two highlights on one word with a
#     comment (29.8d) and a note at the page's corner; every kind of seventh mark and an import are
#     refused with a word; the save works; the first of the two highlights is deleted and the comment
#     stays. Each check writes `ok NAME` or `FAIL NAME: DETAIL`.
F="$work/out-full"; mkdir -p "$F"
python3 -I -c '
import sys
n = 4090
objs = [b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [3 0 R 5 0 R] /Count 2 >>"]
for i, t in enumerate([b"Hello safe world", b"The second page"]):
    c = b"BT /F1 18 Tf 72 700 Td (%s) Tj ET\n" % t
    a = b"" if i else b" /Annots [%s]" % b" ".join(b"%d 0 R" % (8 + k) for k in range(n))
    objs += [b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents %d 0 R "
             b"/Resources << /Font << /F1 7 0 R >> >>%s >>" % (4 + 2 * i, a),
             b"<< /Length %d >>\nstream\n" % len(c) + c + b"endstream"]
objs.append(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
objs += [b"<< /Type /Annot /Subtype /Square /Rect [%d 20 %d 25] /NM (other-%d) >>"
         % (k % 500, k % 500 + 5, k) for k in range(n)]
out, offs = bytearray(b"%PDF-1.7\n"), []
for i, body in enumerate(objs, start=1):
    offs.append(len(out)); out += b"%d 0 obj\n" % i + body + b"\nendobj\n"
x = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
out += b"".join(b"%010d 00000 n \n" % o for o in offs)
out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x)
open(sys.argv[1] + "/full.pdf", "wb").write(out)
open(sys.argv[1] + "/more.xfdf", "w").write(
    "<xfdf><annots><text page=\"1\" rect=\"300,300,314,314\"><contents>fits</contents></text>"
    "<text page=\"0\" rect=\"300,300,314,314\"><contents>does not</contents></text></annots></xfdf>")
' "$F"
cp "$F/full.pdf" "$work/full-orig.pdf"
LEANPDF_VIEWER_SMOKE_MODE=full viewer_timeout=120 run_viewer "$F" "$F/full.pdf" \
  || { echo "FAIL: full page run failed" >&2; fail=1; }
touch "$F/full.txt"
echo "full page: $(grep -c '^ok ' "$F/full.txt" || true) checks passed"
if grep -vE '^(ok .*|done)$' "$F/full.txt" >&2; then echo "FAIL: 29.11 full page" >&2; fail=1; fi
[ "$(tail -n 1 "$F/full.txt")" = done ] || { echo "FAIL: full page: the run did not reach its end" >&2; fail=1; }
cmp_prefix "$work/full-orig.pdf" "$F/full.pdf" || { echo "FAIL: 29.11: the original is not a prefix" >&2; fail=1; }
if command -v qpdf >/dev/null 2>&1; then
  qpdf --check "$F/full.pdf" >/dev/null || { echo "FAIL: 29.11: qpdf --check" >&2; fail=1; }
fi

case_begin "16.12 deepzoom"
# 16.12. Deep zoom with tiles (issue #38; LEANPDF_VIEWER_SMOKE_MODE=deepzoom,
#     `Viewer.Smoke.smokeDeepZoom`, Vertical Scrolling) on the two-page PDF and on the corpus
#     paper of LEANPDF_SMOKE_DEEPZOOM_PAPER (default SRC/TEST/corpus/files/arxiv-1706.03762.pdf, skipped
#     when missing): a highlight on page 1, then 800 %: the page is tiled (its whole image above
#     the 10 Mpx cap, no photo of it, no "zoom limited" note, the status says 800 %), every
#     visible tile is shown (as many as `View.viewVisible` expects) at full resolution (photo
#     size = tile size, item at the tile's place), each checked tile's image equals the core's
#     region render of its window byte for byte, each tile photo equals that image with the
#     highlight multiplied in at the tile's offset (`Marks.compositeAt`; some tiles show it);
#     a scroll brings new tiles and drops those that left; a burst of scrolls cancels renders
#     and leaves no tile render or work reservation behind; a view across pages 1 and 2 keeps
#     both pages' tiles within the photo pool's room; page 2 (/Rotate 90 on the fixture) and
#     600 % likewise; back at 100 % no tile, tile item or tile photo is left and the page photo
#     is back. Every photo holds its reservation (`photoMismatch` 0), nothing is refused.
#     Time to sharp at 800 % and the peak memory are printed.
dzpaper="${LEANPDF_SMOKE_DEEPZOOM_PAPER-SRC/TEST/corpus/files/arxiv-1706.03762.pdf}"
dz_check() {
  python3 -I -c '
import re, sys
name = sys.argv[2]
try: lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError: print("FAIL: deepzoom %s: no deepzoom.txt" % name, file=sys.stderr); sys.exit(1)
v = dict(l.split(": ", 1) for l in lines if ": " in l)
errs = []
def need(c, m):
    if not c: errs.append(m)
def n(k):
    try: return int(v.get(k, "-1"))
    except ValueError: return -1
if "error" in v: errs.append("smoke step failed: %s" % v["error"])
need("done" in lines, "the run did not finish")
def tiled(tag, pct, marked=False, check=True):
    need(v.get(tag + "-tiled") == "true", "%s: page not tiled" % tag)
    need(abs(n(tag + "-zoom-pct") - pct) <= 1, "%s: zoom %s" % (tag, v.get(tag + "-zoom-pct")))
    need("%d%%" % pct in v.get(tag + "-status", ""), "%s: status %r" % (tag, v.get(tag + "-status")))
    need("zoom limited" not in v.get(tag + "-status", ""), "%s: zoom limited note" % tag)
    need(n(tag + "-image-px") > n(tag + "-page-pixels") > 0, "%s: image not above the cap" % tag)
    need(v.get(tag + "-has-photo") == "false", "%s: a whole-page photo of a tiled page" % tag)
    need(n(tag + "-tiles") > 0 and n(tag + "-tiles-err") == 0, "%s: tiles %s, errors %s" % (tag, v.get(tag + "-tiles"), v.get(tag + "-tiles-err")))
    need(n(tag + "-visible") == n(tag + "-visible-expected") > 0, "%s: visible tiles %s of %s" % (tag, v.get(tag + "-visible"), v.get(tag + "-visible-expected")))
    need(n(tag + "-missing") == 0, "%s: %s tiles missing" % (tag, v.get(tag + "-missing")))
    need(n(tag + "-items") == n(tag + "-tiles") == n(tag + "-photos"), "%s: items %s photos %s tiles %s" % (tag, v.get(tag + "-items"), v.get(tag + "-photos"), v.get(tag + "-tiles")))
    need(n(tag + "-fullres-bad") == 0, "%s: %s tiles not at full resolution" % (tag, v.get(tag + "-fullres-bad")))
    if check:
        need(n(tag + "-checked") > 0, "%s: no tile checked" % tag)
        need(n(tag + "-region-bad") == 0, "%s: %s tiles differ from the region render" % (tag, v.get(tag + "-region-bad")))
        need(n(tag + "-photo-bad") == 0, "%s: %s tile photos differ from the composited tile" % (tag, v.get(tag + "-photo-bad")))
    if marked: need(n(tag + "-marked") > 0, "%s: the highlight is in no tile" % tag)
    need(0 <= n(tag + "-tile-bytes") <= n(tag + "-room"), "%s: tiles hold %s of %s" % (tag, v.get(tag + "-tile-bytes"), v.get(tag + "-room")))
    need(0 < n(tag + "-photo-used") <= n(tag + "-photo-ceiling"), "%s: photo pool %s" % (tag, v.get(tag + "-photo-used")))
    need(n(tag + "-mismatch") == 0, "%s: photo reservations mismatch %s" % (tag, v.get(tag + "-mismatch")))
tiled("z800", 800, marked=True)
tiled("scroll", 800)
need(n("scroll-new") > 0 and n("scroll-gone") > 0, "scrolling: new %s gone %s" % (v.get("scroll-new"), v.get("scroll-gone")))
tiled("burst", 800)
need(n("burst-tile-jobs-end") == 0 and n("burst-pool-used-end") == 0, "burst: tile jobs %s, work pool %s left" % (v.get("burst-tile-jobs-end"), v.get("burst-pool-used-end")))
tiled("two", 800)
need(len([p for p in v.get("two-tile-pages", "").split(",") if p]) == 2, "two pages: tiles of pages %r" % v.get("two-tile-pages"))
if n("pages") > 1: tiled("rot", 800)
tiled("z600", 600)
need(v.get("z100-tiled") == "false" and n("z100-tiles") == 0 and n("z100-items") == 0 and n("z100-photos") == 0,
     "100 %%: tiles left: tiled %s tiles %s items %s photos %s" % (v.get("z100-tiled"), v.get("z100-tiles"), v.get("z100-items"), v.get("z100-photos")))
need(v.get("z100-has-photo") == "true" and "tiles" not in v.get("z100-status", ""), "100 %%: page photo %s, status %r" % (v.get("z100-has-photo"), v.get("z100-status")))
need(n("z100-mismatch") == 0, "100 %: photo reservations mismatch")
need(0 < n("photo-peak") <= n("z800-photo-ceiling"), "photo peak %s" % v.get("photo-peak"))
need(n("photo-refused") == 0, "photos refused: %s" % v.get("photo-refused"))
print("deepzoom %s: time to sharp at 800 %%: %s ms; %s tiles put, %s rendered (%s ms), %s cancelled; visible at 800 %%: %s; photo peak %.1f MiB; VmHWM %.1f MiB; worker %s"
      % (name, v.get("time-to-sharp-ms"), v.get("tiles-put"), v.get("tile-renders"), v.get("tile-render-ms"), v.get("tiles-cancelled"),
         v.get("z800-visible"), n("photo-peak") / 1048576, n("hwm-kib") / 1024, v.get("worker")))
for e in errs: print("FAIL: deepzoom %s: %s" % (name, e), file=sys.stderr)
sys.exit(1 if errs else 0)
' "$1" "$2"
}
mkdir -p "$work/out-deepzoom"
LEANPDF_VIEWER_VIEW= LEANPDF_VIEWER_SMOKE_MODE=deepzoom run_viewer "$work/out-deepzoom" "$work/two.pdf" \
  || { echo "FAIL: deepzoom: run failed" >&2; fail=1; }
dz_check "$work/out-deepzoom/deepzoom.txt" two.pdf || fail=1
if [ -n "$dzpaper" ] && [ -f "$dzpaper" ]; then
  mkdir -p "$work/out-deepzoom-paper"
  LEANPDF_VIEWER_VIEW= LEANPDF_VIEWER_SMOKE_MODE=deepzoom run_viewer "$work/out-deepzoom-paper" "$dzpaper" \
    || { echo "FAIL: deepzoom: paper run failed" >&2; fail=1; }
  dz_check "$work/out-deepzoom-paper/deepzoom.txt" "$(basename "$dzpaper")" || fail=1
else
  echo "viewer-smoke: deepzoom: no corpus paper ($dzpaper); the fixture only"
fi

case_begin "29.6 stopped"
# 29.6. A page or tile whose render work allowance is spent (LEANPDF_VIEWER_SMOKE_MODE=stopped,
#     `Viewer.Smoke.smokeStopped`, on `viewer-smoke-pdf.py --stopped`; no test hook: the file
#     itself needs more work than allowed): the status line says "page drawn partly: render work
#     limit reached" and a note says it on the page; at 800 % the note is on every stopped tile
#     beside complete ones without it, the status follows the view, and going back renders
#     nothing again.
python3 -I "$here/viewer-smoke-pdf.py" --stopped "$work/stopped.pdf"
mkdir -p "$work/out-stopped"
LEANPDF_VIEWER_VIEW= LEANPDF_VIEWER_SMOKE_MODE=stopped run_viewer "$work/out-stopped" "$work/stopped.pdf" \
  || { echo "FAIL: stopped: run failed" >&2; fail=1; }
python3 -I -c '
import sys
try: lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError: print("FAIL: stopped: no stopped.txt", file=sys.stderr); sys.exit(1)
v = dict(l.split(": ", 1) for l in lines if ": " in l)
errs = []
def need(c, m):
    if not c: errs.append(m)
def n(k):
    try: return int(v.get(k, "-1"))
    except ValueError: return -1
text = "page drawn partly: render work limit reached"
if "error" in v: errs.append("smoke step failed: %s" % v["error"])
need("done" in lines, "the run did not finish")
def says(tag, yes):
    s = v.get(tag + "-status", "")
    need(s != "" and (text in s) == yes, "%s: status %r" % (tag, s))
    need("cannot render" not in s, "%s: an error in the status %r" % (tag, s))
for tag in ("p1", "back"):
    says(tag, True)
    need(v.get(tag + "-tiled") == "false" and v.get(tag + "-page-note") == text, "%s: note on the page: %r" % (tag, v.get(tag + "-page-note")))
says("p2", False)
need(v.get("p2-page-note", "") == "", "p2: a note on a complete page: %r" % v.get("p2-page-note"))
need(n("p2-renders") == n("p1-renders") == n("back-renders") > 0, "page 1 was rendered again: %s, %s, %s" % (v.get("p1-renders"), v.get("p2-renders"), v.get("back-renders")))
for tag in ("top", "again"):
    says(tag, True)
    need(v.get(tag + "-tiled") == "true" and n(tag + "-tiles-err") == 0, "%s: tiled %s, errors %s" % (tag, v.get(tag + "-tiled"), v.get(tag + "-tiles-err")))
    need(0 < n(tag + "-partial") < n(tag + "-tiles"), "%s: %s of %s tiles drawn partly" % (tag, v.get(tag + "-partial"), v.get(tag + "-tiles")))
    need(n(tag + "-noted") == n(tag + "-partial"), "%s: %s of %s stopped tiles carry the note" % (tag, v.get(tag + "-noted"), v.get(tag + "-partial")))
says("away", False)
need(v.get("away-tiled") == "true" and n("away-tiles") > 0 and n("away-partial") == 0, "away: %s tiles, %s partly" % (v.get("away-tiles"), v.get("away-partial")))
need(n("again-renders") == n("top-renders"), "a stopped tile was rendered again: %s then %s" % (v.get("top-renders"), v.get("again-renders")))
print("stopped: page 1: %s" % v.get("p1-status"))
print("stopped: 800 %%: %s; %s of %s tiles in view drawn partly" % (v.get("top-status"), v.get("top-partial"), v.get("top-tiles")))
for e in errs: print("FAIL: stopped: %s" % e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-stopped/stopped.txt" || fail=1

case_begin "17.4a shipped viewer"
# 17.4a. The test hooks are only in `viewer-test`: the shipped `viewer` binary contains none of
#     the test-only variable names (control: `viewer-test` contains the first), its usage text
#     names none, and under LEANPDF_VIEWER_SMOKE (+ _MODE, DRIVE, PLATFORM) it neither runs a
#     smoke step nor exits: still up after 6 s, nothing written into the smoke directory.
#     Task 17.6: nor the C shim's macOS background-mode variables (`viewer-test` sets the
#     shim's options through `leanpdf_tk_test_options`; the shim reads no environment).
for v in LEANPDF_VIEWER_SMOKE LEANPDF_VIEWER_DRIVE LEANPDF_VIEWER_SHOT LEANPDF_VIEWER_PLATFORM \
    LEANPDF_WORKER_DEADLINE_MS LEANPDF_SMOKE_FOREGROUND LEANPDF_SMOKE_TRACE_ACTIVATION \
    LEANPDF_SMOKE_OPENER LEANPDF_VIEWER_TEST_FALLBACK LEANPDF_VIEWER_WORKER_EXE opener-fails; do
  n="$(LC_ALL=C grep -a -c "$v" "$shipped" || true)"
  echo "shipped viewer: $v: $n"
  [ "$n" = 0 ] || { echo "FAIL: the shipped viewer contains $v" >&2; fail=1; }
done
[ "$(LC_ALL=C grep -a -c LEANPDF_VIEWER_SMOKE "$viewer" || true)" != 0 ] \
  || { echo "FAIL: control: viewer-test does not contain LEANPDF_VIEWER_SMOKE" >&2; fail=1; }
if "$shipped" --help | grep -q LEANPDF_VIEWER_SMOKE; then
  echo "FAIL: the shipped viewer's usage names LEANPDF_VIEWER_SMOKE" >&2; fail=1
fi
"$viewer" --help | grep -q LEANPDF_VIEWER_SMOKE \
  || { echo "FAIL: viewer-test's usage does not name LEANPDF_VIEWER_SMOKE" >&2; fail=1; }
# The shipped viewer has no background mode: on macOS its window would come up on the user's screen.
if [ "$LEANPDF_SMOKE_BG" = 1 ]; then
  skip_case "17.4a shipped viewer, the run" "background mode: the shipped viewer would show its window; LEANPDF_SMOKE_FOREGROUND=1 runs it"
else
  mkdir -p "$work/out-shipped"
  rc=0
  "${wrap[@]}" timeout 6 env LEANPDF_VIEWER_SMOKE="$work/out-shipped" LEANPDF_VIEWER_SMOKE_MODE=text \
    LEANPDF_VIEWER_DRIVE=1 LEANPDF_VIEWER_PLATFORM=aqua "$shipped" "$work/two.pdf" \
    >/dev/null 2>&1 || rc=$?
  echo "shipped viewer under LEANPDF_VIEWER_SMOKE: exit $rc, files: $(ls -A "$work/out-shipped" | wc -l | tr -d ' ')"
  [ "$rc" = 124 ] || { echo "FAIL: the shipped viewer did not keep running under LEANPDF_VIEWER_SMOKE (exit $rc)" >&2; fail=1; }
  [ -z "$(ls -A "$work/out-shipped")" ] || { echo "FAIL: the shipped viewer wrote smoke files" >&2; fail=1; }
fi

case_begin "17.8 files touched"
# 17.8. The files-touched panel (LEANPDF_VIEWER_SMOKE_MODE=files, `Viewer.Smoke.smokeFiles`;
#     substitute fonts on): Help → Files touched… opens `.files` listing the capability
#     monitor's file log (`Op.filesTouched`): the startup fonts first (at least one; CI installs
#     fonts-urw-base35, macOS has its system fonts), then the opened file (read); Close hides
#     it; after File → Save As… of a copy whose name holds Tcl metacharacters and refused
#     command words (`open file [exec] $x.pdf`) the reopened panel also lists the copy
#     (write, then read: the viewer opens it) and nothing else than the opened file, the copy
#     and their folder; the first list is a prefix of the second; the rows equal
#     `Menu.panelRows` of the log; reading the log changed nothing; no monitor refusal.
mkdir -p "$work/out-files"
python3 -I "$here/viewer-smoke-pdf.py" "$work/out-files/doc.pdf"
LEANPDF_VIEWER_SMOKE_MODE=files run_viewer "$work/out-files" "$work/out-files/doc.pdf" \
  || { echo "FAIL: files-touched run failed" >&2; fail=1; }
python3 -I -c '
import os, re, sys
try: lines = open(sys.argv[1], encoding="utf-8").read().splitlines()
except OSError: print("FAIL: files touched: no files.txt", file=sys.stderr); sys.exit(1)
v = {}
rows = {"row1": [], "row2": []}
for l in lines:
    k, _, x = l.partition(": ")
    if k in rows: rows[k].append(x)
    else: v[k] = x
errs = []
def need(cond, msg):
    if not cond: errs.append(msg)
if "error" in v: errs.append("smoke step failed: %s" % v["error"])
def parse(rs, key):
    out = []
    for i, r in enumerate(rs):
        m = re.match(r"^ *(\d+)  (.{14})  (.*)$", r)
        if not m: errs.append("%s: bad row %r" % (key, r)); continue
        need(int(m.group(1)) == i + 1, "%s: row %d numbered %s" % (key, i + 1, m.group(1)))
        out.append((m.group(2).strip(), m.group(3)))
    return out
r1, r2 = parse(rows["row1"], "row1"), parse(rows["row2"], "row2")
opened, copy = v.get("opened", "?"), v.get("copy", "?")
real = lambda p: os.path.realpath(p)
allowed = {real(opened), real(copy), real(os.path.dirname(opened))}
need(v.get("state1") == "normal" and v.get("state2") == "normal", "panel not shown: %r %r" % (v.get("state1"), v.get("state2")))
need(v.get("closed") == "withdrawn", "Close did not hide the panel: %r" % v.get("closed"))
nf = sum(1 for k, _ in r1 if k == "font (startup)")
need(nf >= 1, "no startup font entry")
need(all(k == "font (startup)" for k, _ in r1[:nf]), "the startup fonts are not listed first")
need(("%d font files read at startup" % nf) in v.get("sum1", ""), "summary: %r" % v.get("sum1"))
need(("read", opened) in r1, "the opened file is not listed as read")
need(v.get("save-as") == "true true", "save as: %r" % v.get("save-as"))
need(r2[:len(r1)] == r1, "the first list is not a prefix of the second")
need(("write", copy) in r2, "the saved copy is not listed as written")
need(r2.index(("write", copy)) < r2.index(("read", copy)) if ("read", copy) in r2 and ("write", copy) in r2 else False,
     "the copy is not written then read")
bad = [(k, p) for k, p in r2 if k != "font (startup)" and (k not in ("read", "write", "query") or real(p) not in allowed)]
need(not bad, "unexpected entries: %r" % bad)
need(sum(1 for k, _ in r2 if k == "font (startup)") == nf, "font entries after startup")
need(v.get("rows-eq-log", "").startswith("true "), "rows != Menu.panelRows log: %r" % v.get("rows-eq-log"))
need(v.get("log-unchanged") == "true", "reading the log changed it")
need(v.get("refusals") == "0", "monitor refusals: %r" % v.get("refusals"))
print("files touched: %d startup fonts, %d entries after the save" % (nf, len(r2)))
for e in errs: print("FAIL: files touched: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$work/out-files/files.txt" || fail=1

case_begin "28.15/28.16 dropped files"
# 28.15, 28.16. Files dropped on the window (LEANPDF_VIEWER_SMOKE_MODE=drop,
#     `Viewer.Smoke.smokeDrop`), through the shim's test hook: the queue (a path, a URI list with a
#     comment and entries that name no local file, a new drop replacing the old, the bounds; on
#     macOS `::tk::mac::OpenDocument`); then the viewer: which file opens, the refusals with their
#     words, unsaved marks (Cancel, Don't Save, Save), text being typed in a text box or a note
#     (also for File > Open, Close, Quit, Save, Save As and the export: 28.c6), and drops while a dialog is up. The run writes `ok NAME` or
#     `FAIL NAME: DETAIL` for each check into drop.txt.
#     On X11 then real drags by another client of the display (SRC/TOOLS/xdnd-source.py): text is
#     not accepted; a list among three and among five types opens its first PDF; a list over the
#     bound and one without a PDF are refused; a source that is gone ends neither the viewer nor
#     the open document.
drop_out="$work/out-drop"
mkdir -p "$drop_out"
python3 -I "$here/viewer-smoke-pdf.py" "$drop_out/doc.pdf"
if [ "$platform" = aqua ]; then
  viewer_timeout=120 LEANPDF_VIEWER_SMOKE_MODE=drop run_viewer "$drop_out" "$drop_out/doc.pdf" \
    || { echo "FAIL: drop run failed" >&2; fail=1; }
else
  cp "$drop_out/doc.pdf" "$drop_out/x one.pdf"
  cp "$drop_out/doc.pdf" "$drop_out/x two.PDF"
  printf 'file://%s/x%%20one.pdf\r\nfile://%s/x%%20two.PDF\r\n' "$drop_out" "$drop_out" > "$drop_out/two.uris"
  printf 'file://%s/x%%20two.PDF\n' "$drop_out" > "$drop_out/five.uris"
  printf 'file://%s/none.txt\r\n' "$drop_out" > "$drop_out/text.uris"
  printf 'file://%s/doc.pdf\r\n' "$drop_out" > "$drop_out/doc.uris"
  python3 -I -c 'print("file:///a.pdf\n" * 10001)' > "$drop_out/many.uris"
  # The viewer writes one line COUNT|FILE|STATUS every 100 ms into `seen`. `expect WHAT PATTERN`
  # waits (at most 20 s) until that line matches the extended regular expression.
  LEANPDF_VIEWER_VIEW=single LEANPDF_VIEWER_SMOKE="$drop_out" LEANPDF_VIEWER_SMOKE_MODE=drop \
    timeout "$((240 * tscale))" "${wrap[@]}" bash -c '
      "$1" "$2/doc.pdf" & v=$!
      for _ in $(seq 1200); do [ -e "$2/up" ] && break; kill -0 $v 2>/dev/null || break; sleep 0.1; done
      src="$3/xdnd-source.py"
      drag() { echo "== $1"; python3 -I -u "$src" "$@" 2>&1 || echo "exit $?"; }
      expect() {
        local what="$1" want="$2" l="" i
        for i in $(seq 200); do
          l="$(cat "$d/seen" 2>/dev/null)"
          if printf "%s\n" "$l" | grep -qE "$want"; then echo "ok $what" >> "$d/drags-seen.txt"; return; fi
          sleep 0.1
        done
        echo "FAIL $what: the viewer shows \"$l\", want $want" >> "$d/drags-seen.txt"
      }
      # Five more lines of `seen`: the viewer lives and has answered every event before them.
      alive() {
        local n; n="$(cut -d "|" -f 1 "$d/seen" 2>/dev/null)"; n=${n:-0}
        for _ in $(seq 200); do
          [ "$(cut -d "|" -f 1 "$d/seen" 2>/dev/null || echo 0)" -ge $((n + 5)) ] 2>/dev/null && return
          sleep 0.1
        done
        echo "FAIL $1: the viewer does not go on" >> "$d/drags-seen.txt"
      }
      d="$2"
      { alive start
        drag text; alive text; expect "drag of text: the document stays" "^[0-9]+[|]doc[.]pdf[|]"
        drag uris "$d/two.uris"
        expect "drag of two PDFs: the first opens" "^[0-9]+[|]x one[.]pdf[|].*; opened x one[.]pdf; 1 other file ignored\$"
        drag types "$d/five.uris"
        expect "drag with five types: the PDF opens" "^[0-9]+[|]x two[.]PDF[|].*/x two[.]PDF: "
        drag uris "$d/many.uris"
        expect "too many files: refused" "^[0-9]+[|]x two[.]PDF[|]nothing could be opened: "
        drag uris "$d/text.uris"
        expect "drag of a text file: refused" "^[0-9]+[|]x two[.]PDF[|]cannot open none[.]txt: not a PDF file\$"
        drag gone; alive gone; expect "source gone: the document stays" "^[0-9]+[|]x two[.]PDF[|]"
        drag uris "$d/doc.uris"
        expect "a drag afterwards opens" "^[0-9]+[|]doc[.]pdf[|].*/doc[.]pdf: "; } > "$d/drags.txt"
      : > "$d/dragged"
      wait $v' _ "$viewer" "$drop_out" "$here" > "$drop_out/log" 2>&1 \
    || { echo "FAIL: drop run failed" >&2; fail=1; }
  cat "$drop_out/log" "$drop_out/drags.txt" "$drop_out/drags-seen.txt" || fail=1
  grep 'Tcl error' "$drop_out/log" >> "$tcl_log" || true
fi
python3 -I -c '
import sys
d, platform = sys.argv[1], sys.argv[2]
def read(n):
    try: return open(d + "/" + n, encoding="utf-8").read()
    except OSError: return ""
got = read("drop.txt").splitlines()
errs = [l for l in got if not l.startswith("ok ") and l != "done"]
n = sum(l.startswith("ok ") for l in got)
if got[-1:] != ["done"]: errs.append("the run did not reach its end; last lines: %r" % got[-2:])
if platform != "aqua":
    ok = "version 5\nstatus 1 copy\nasked text/uri-list\nfinished 1\n"
    uris = "== uris\n" + ok
    drags = ("== text\nversion 5\nstatus 0\n" + uris + "== types\n" + ok
             + uris.replace("finished 1", "finished 0") + uris + "== gone\nversion 5\ngone\n" + uris)
    if read("drags.txt") != drags: errs.append("drags.txt is\n%swant\n%s" % (read("drags.txt"), drags))
    seen = read("drags-seen.txt").splitlines()
    errs += [l for l in seen if not l.startswith("ok ")]
    if len(seen) != 7: errs.append("%d checks of the drags, want 7" % len(seen))
print("dropped files: %d checks passed" % n)
for e in errs: print("FAIL: dropped files: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$drop_out" "$platform" || fail=1

case_begin "28.18 external links"
# 28.18. The External link dialog (LEANPDF_VIEWER_SMOKE_MODE=links, `Viewer.Smoke.smokeLinks`) on a
#     document the run makes itself: Cancel, Return, Escape, closing and Copy open nothing; Open in
#     Browser starts the opener once with exactly the shown address; no such button for a `file:`
#     address or one with a quote or a backslash; a long address can be read to its end; an opener
#     that fails, is missing or runs on. The opener is always a stand-in, never a browser:
#     `viewer-test` starts only the program LEANPDF_SMOKE_OPENER names, and nothing without it.
#     The stand-in also reports what it got from the viewer besides its argument.
links_out="$work/out-links"
mkdir -p "$links_out"
python3 -I "$here/viewer-smoke-pdf.py" "$links_out/doc.pdf"
printf '#!%s -I\n' "$(command -v python3)" > "$links_out/opener"
cat >> "$links_out/opener" <<'EOF'
import os, stat, sys, time
d = os.environ["LEANPDF_VIEWER_SMOKE"]
def pipes():
    out = []
    for fd in range(3, 256):
        try: m = os.fstat(fd).st_mode
        except OSError: continue
        if stat.S_ISFIFO(m) or stat.S_ISSOCK(m): out.append(fd)
    return out
null = os.stat(os.devnull).st_rdev
std = [stat.S_ISCHR(os.fstat(i).st_mode) and os.fstat(i).st_rdev == null for i in range(3)]
with open(d + "/got", "a") as f:
    print("null", all(std), "session", os.getsid(0) == os.getpid(), "cwd", os.getcwd(), "pipes", pipes(), file=f)
with open(d + "/pids", "a") as f: print(os.getpid(), file=f)
with open(d + "/opened.txt", "a") as f: print(len(sys.argv) - 1, *sys.argv[1:2], file=f)
if "opener-fails" in sys.argv[1]: sys.exit(3)
if "opener-hangs" in sys.argv[1]: time.sleep(6)
EOF
chmod +x "$links_out/opener"
LEANPDF_SMOKE_OPENER="$links_out/opener" viewer_timeout=120 LEANPDF_VIEWER_SMOKE_MODE=links \
  run_viewer "$links_out" "$links_out/doc.pdf" || { echo "FAIL: links run failed" >&2; fail=1; }
python3 -I -c '
import sys
d = sys.argv[1]
def read(n):
    try: return open(d + "/" + n, encoding="utf-8").read().splitlines()
    except OSError: return []
got = read("links.txt")
errs = [l for l in got if not l.startswith("ok ") and l != "done"]
if got[-1:] != ["done"]: errs.append("the run did not reach its end; last lines: %r" % got[-2:])
if len(got) < 90: errs.append("only %d lines" % len(got))
want = "null True session True cwd / pipes []"
child = read("got")
if len(child) != 6: errs.append("the opener ran %d times, want 6" % len(child))
errs += ["the opener got: %s; want: %s" % (l, want) for l in child if l != want]
print("external links: %d checks passed" % sum(l.startswith("ok ") for l in got))
for e in errs: print("FAIL: external links: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
' "$links_out" || fail=1

case_begin "17.4b zero refusals"
# 17.4b. The viewer runs as an `App` program through the interpreter's reference monitor
#     (Plan.md §6 "Phase 17 — Capability theorems"): every `viewer-test` run above reported its
#     monitor's refusal count at exit — it must be 0 (the viewer only touches files the user
#     chose, only Tcl the check allows) — and a forged grant (a read of a path no dialog named,
#     claimed to be an open dialog's answer) issued afterwards must have been refused.
runs=0; bad=0
if [ -f "$LEANPDF_SMOKE_REFUSALS" ]; then
  runs=$(wc -l < "$LEANPDF_SMOKE_REFUSALS" | tr -d ' ')
  bad=$(grep -cv '^refusals 0 forged refused ' "$LEANPDF_SMOKE_REFUSALS" || true)
fi
echo "zero refusals: $runs viewer-test runs reported, $bad with a refusal or an allowed forged grant"
[ "$runs" -ge 30 ] || { echo "FAIL: only $runs viewer-test runs reported their monitor" >&2; fail=1; }
if [ "$bad" != 0 ]; then
  echo "FAIL: monitor refusals:" >&2
  grep -v '^refusals 0 forged refused ' "$LEANPDF_SMOKE_REFUSALS" | sed 's/^/  /' >&2
  fail=1
fi

# Summary (task 10.11): cases passed / skipped (with the reason) / failed on this platform.
case_end
if [ "$fail" != 0 ] && [ "${#cases_fail[@]}" = 0 ]; then cases_fail+=("(a check outside any case_begin)"); fi
echo "viewer-smoke: summary ($platform): ${#cases_pass[@]} passed, ${#cases_skip[@]} skipped, ${#cases_fail[@]} failed"
for c in ${cases_skip[@]+"${cases_skip[@]}"}; do echo "viewer-smoke:   skipped: $c"; done
for c in ${cases_fail[@]+"${cases_fail[@]}"}; do
  why=""
  for k in ${known_bugs[@]+"${known_bugs[@]}"}; do
    if [ "${k%%|*}" = "$c" ]; then why=" (KNOWN-MAC-BUG: ${k#*|})"; fi
  done
  echo "viewer-smoke:   FAILED: $c$why"
done
if [ "$fail" = 0 ]; then echo "viewer-smoke: OK"; else echo "viewer-smoke: FAILED" >&2; fi
exit $fail
