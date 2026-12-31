#!/usr/bin/env bash
# The lean-gtk viewer on a real display: the cases that need one (task 30.15; the account is
# SRC/DOC/viewer-gtk-differences.md, "D"). Everything else is tested without a display by viewer-gtk-test.
# Run from anywhere; needs a build of:
#
#   lake build viewer-gtk viewer-gtk-times worker inspect
#   SRC/TOOLS/gui-smoke.sh [--list] [--jobs N] [--part I/N] [--out DIR] [CASE...]
#
# CASE: a name of --list, or the beginning of one that ends with a dot. --part I/N runs every N-th case;
# --jobs N runs N cases at the same time (default 3); the cases that measure always run alone, at the end.
# Each run has an X server of its own (Xvfb, no window manager) and input from xdotool. The program is
# `viewer-gtk-times`: the viewer, unchanged, with an interpreter that also counts the frames and the
# operations that the monitor refused. The cases that start `viewer-gtk` itself say so. Every run must end
# by Ctrl+Q with exit code 0 and without a refusal (gui.policy.zero) unless its case is about another end.
#
# The outputs stay in --out (default .lake/build/gui-smoke): one folder a case, with the last picture of
# each run. GUI_DISPLAY is the first display number (default 160). The exit status is 0 if no case failed.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../.." || exit 2
repo="$PWD"

# ---- The cases: name, and what it shows. The function `case_…` has the name with _ for . and -.
all_cases=(
  "gui.open.basic|a file is opened and drawn; End, Home; the title follows"
  "gui.start.cli|viewer-gtk: help, usage, no file, a missing file, a name with a dash, no display, window size and view from the environment"
  "gui.ship.no-hooks|viewer-gtk: it runs, and has no test code or test variable in it"
  "gui.work.none|viewer-gtk without its worker beside it opens no window"
  "gui.open.stall|viewer-gtk with a worker that never answers: the window is alive and quits"
  "gui.window.title|title and class as the window system has them"
  "gui.window.close|unsaved marks: the window manager, Ctrl+W and Ctrl+Q ask; Return is Cancel; Don't Save and Save end"
  "gui.open.drop|files of another program: a text is not taken, a list of files opens one after the question"
  "gui.chooser.grant|started without a file: the chooser opens a file, by keyboard; Escape; no HOME"
  "gui.save.reopen|save, Save As over a file, inspect and a new viewer read the marks; rights stay; read-only folder"
  "gui.link.confirm|Open in Browser hands the address once to a browser of the test; one that fails"
  "gui.start.cookie|viewer-gtk on a server that asks for a cookie: with it, and without it no window"
  "gui.window.fullscreen|a document asks for full screen: the strip of the toolkit, the page, Escape"
  "gui.open.settings|a document names its page, zoom, panel and title and hides the bars; Escape brings them back"
  "gui.view.wheel|the wheel scrolls, Control and the wheel zoom"
  "gui.view.deep|800 %: tiles, a sharp edge, scrolling there"
  "gui.view.side-area|the scrollbar dragged with the side bar open"
  "gui.view.scale|two device pixels for each logical one"
  "gui.view.scale-change|the scale of the screen: 3/2 at the start; 1, then 2, 3/2 and 1 while a page is shown"
  "gui.view.no-shm|without memory shared with the server"
  "gui.menu.mouse|a menu opened and used with the pointer"
  "gui.select.copy|text selected with a drag beside the open side bar; another program reads the clipboard"
  "gui.marks.highlight-note|a word highlighted, a note typed with the keyboard, saved, read again, undone"
  "gui.marks.text-draw|a stroke of the pen in another colour, undone; a text typed on the page"
  "gui.text.clipboard|copy, cut and paste in the find bar, the page field, a note and an added text; the other side is another program"
  "gui.text.altgr|the layouts de and de,ru: @ and € with AltGr, and Cyrillic, in the find bar and a note"
  "gui.tool.cursors|the shape of the pointer as the server shows it: text, a link, paper, the tools, pages that move under it; no frame for a move"
  "gui.select.scroll|scrolling with all of the text selected; frame times"
  "gui.view.speed|scrolling after a click on the page keeps its fast path; frame times"
)

jobs=3 part="" list=0 out=.lake/build/gui-smoke
base="${GUI_DISPLAY:-160}"
names=()
while [ $# -gt 0 ]; do
  case "$1" in
    --list) list=1 ;;
    --jobs) jobs="$2"; shift ;;
    --part) part="$2"; shift ;;
    --out) out="$2"; shift ;;
    -h|--help) sed -n '2,21p' "$0"; exit 0 ;;
    -*) echo "gui-smoke: unknown option $1" >&2; exit 2 ;;
    *) names+=("$1") ;;
  esac
  shift
done

chosen=() i=0
for c in "${all_cases[@]}"; do
  n="${c%%|*}" take=1
  if [ ${#names[@]} -gt 0 ]; then
    take=0
    for w in "${names[@]}"; do
      if [ "$w" = "$n" ] || { [ "${w%.}" != "$w" ] && [ "${n#"$w"}" != "$n" ]; }; then take=1; fi
    done
  fi
  [ "$take" = 1 ] || continue
  i=$((i + 1))
  if [ -n "$part" ] && [ $(((i - 1) % ${part#*/} + 1)) != "${part%/*}" ]; then continue; fi
  if [ "$list" = 1 ]; then printf '%s\t%s\n' "$n" "${c#*|}"; else chosen+=("$n"); fi
done
[ "$list" = 0 ] || exit 0
[ ${#chosen[@]} -gt 0 ] || { echo "gui-smoke: no such case (--list shows them)" >&2; exit 2; }

bin="$repo/.lake/build/bin"
for p in viewer-gtk viewer-gtk-times worker inspect; do
  [ -x "$bin/$p" ] || { echo "gui-smoke: $p is not built (lake build $p)" >&2; exit 2; }
done
for p in Xvfb xdotool xwd xprop python3 wish; do
  command -v "$p" > /dev/null || { echo "gui-smoke: $p is missing" >&2; exit 2; }
done
mkdir -p "$out"; out="$(cd "$out" && pwd)"

# ---- Files and pixels: standard library only.
cat > "$out/tools.py" <<'PY'
import sys
COLOURS = [(255, 0, 0), (0, 0, 255), (0, 153, 0), (204, 0, 204), (0, 153, 153), (153, 102, 0)]

def pdf(path, pages, w, h, extra=""):
    """Pages filled with their colours, but for a white margin of 20 points."""
    out, at = b"%PDF-1.7\n", []
    kids = " ".join(f"{3 + 2 * i} 0 R" for i in range(pages))
    objects = [f"<< /Type /Catalog /Pages 2 0 R {extra} >>", f"<< /Type /Pages /Count {pages} /Kids [{kids}] >>"]
    for i in range(pages):
        r, g, b = (c / 255 for c in COLOURS[i % len(COLOURS)])
        s = f"{r:.3f} {g:.3f} {b:.3f} rg 20 20 {w - 40} {h - 40} re f\n"
        objects += [f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {w} {h}] /Contents {4 + 2 * i} 0 R >>",
                    f"<< /Length {len(s)} >>\nstream\n{s}\nendstream"]
    for i, o in enumerate(objects):
        at.append(len(out)); out += f"{i + 1} 0 obj\n{o}\nendobj\n".encode()
    start = len(out)
    out += f"xref\n0 {len(at) + 1}\n0000000000 65535 f \n".encode() + b"".join(b"%010d 00000 n \n" % a for a in at)
    out += f"trailer << /Size {len(at) + 1} /Root 1 0 R >>\nstartxref\n{start}\n%%EOF\n".encode()
    open(path, "wb").write(out)

BAR = (204, 238, 255)

def words(path, pages, lines):
    """Pages with lines of Courier 20 pt, 12 points a letter; the first line lies on a pale bar as wide as it is.
    A line that begins with > is a link to the last page."""
    out, at = b"%PDF-1.7\n", []
    kids = " ".join(f"{4 + 2 * i} 0 R" for i in range(pages))
    objects = ["<< /Type /Catalog /Pages 2 0 R >>", f"<< /Type /Pages /Count {pages} /Kids [{kids}] >>",
               "<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>"]
    for i in range(pages):
        s = f"0.8 {238 / 255:.4f} 1 rg 72 694 {12 * len(lines[0])} 22 re f 0 g /F1 20 Tf\n"
        s += "\n".join(f"BT 72 {700 - 24 * k} Td ({l}) Tj ET" for k, l in enumerate(lines))
        links = " ".join(f"<< /Type /Annot /Subtype /Link /Border [0 0 0] /Rect [72 {694 - 24 * k} {72 + 12 * len(l)} {716 - 24 * k}] /Dest [{2 + 2 * pages} 0 R /Fit] >>"
                         for k, l in enumerate(lines) if l.startswith(">"))
        objects += [f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents {5 + 2 * i} 0 R /Annots [{links}] /Resources << /Font << /F1 3 0 R >> >> >>",
                    f"<< /Length {len(s)} >>\nstream\n{s}\nendstream"]
    for i, o in enumerate(objects):
        at.append(len(out)); out += f"{i + 1} 0 obj\n{o}\nendobj\n".encode()
    start = len(out)
    out += f"xref\n0 {len(at) + 1}\n0000000000 65535 f \n".encode() + b"".join(b"%010d 00000 n \n" % a for a in at)
    out += f"trailer << /Size {len(at) + 1} /Root 1 0 R >>\nstartxref\n{start}\n%%EOF\n".encode()
    open(path, "wb").write(out)

def picture(path):
    """An XWD file of a 24-bit TrueColor window: width, height, a function for a pixel."""
    d = open(path, "rb").read()
    head = [int.from_bytes(d[4 * i:4 * i + 4], "big") for i in range(25)]
    size, w, h, order, bpp, line, colours = head[0], head[4], head[5], head[7], head[11], head[12], head[19]
    if bpp != 32: sys.exit(f"{path}: {bpp} bits a pixel")
    start = size + 12 * colours
    def at(x, y):
        p = d[start + y * line + 4 * x:start + y * line + 4 * x + 4]
        return (p[2], p[1], p[0]) if order == 0 else (p[1], p[2], p[3])
    return w, h, at

if sys.argv[1] == "pdf":      # OUT PAGES W H [EXTRA]
    pdf(sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]), " ".join(sys.argv[6:]))
elif sys.argv[1] == "colours":  # XWD: how many pixels of the picture have the colour of each page
    w, h, at = picture(sys.argv[2])
    seen = [0] * len(COLOURS)
    for y in range(0, h, 4):
        for x in range(0, w, 4):
            c = at(x, y)
            if c in COLOURS: seen[COLOURS.index(c)] += 16
    print(*seen)
elif sys.argv[1] == "words":  # OUT PAGES LINE...
    words(sys.argv[2], int(sys.argv[3]), sys.argv[4:])
elif sys.argv[1] == "bar":    # XWD: the largest box of the pale bar's colour (a thumbnail has a small one), x0 y0 x1 y1
    w, h, at = picture(sys.argv[2])
    best = (0, 0, 0, 0)
    for y in range(h):
        x = 0
        while x < w:
            start = x
            while x < w and at(x, y) == BAR: x += 1
            if x - start > best[2] - best[0] + 1: best = (start, y, x - 1, y)
            x += 1
    x0, y0, x1, y1 = best
    while y1 + 1 < h and at(x0, y1 + 1) == BAR: y1 += 1
    print(x0, y0, x1, y1)
elif sys.argv[1] == "count":  # XWD R G B: how many pixels have this colour
    w, h, at = picture(sys.argv[2])
    c = tuple(int(v) for v in sys.argv[3:6])
    print(sum(at(x, y) == c for y in range(h) for x in range(w)))
elif sys.argv[1] == "edge":   # XWD Y: the widest run of pixels that are neither white nor a page's, between both
    w, h, at = picture(sys.argv[2])
    y, runs, state, n = int(sys.argv[3]), [], None, 0
    for x in range(w):
        c = at(x, y)
        kind = "white" if c == (255, 255, 255) else "page" if c in COLOURS else None
        if kind is None: n += 1
        else:
            if state and kind != state: runs.append(n)
            state, n = kind, 0
    print(max(runs) if runs else -1)
elif sys.argv[1] == "icon":   # XWD XWD: the middle of the yellow that only the second has
    (w, h, a), (_, _, b) = picture(sys.argv[2]), picture(sys.argv[3])
    seen = [(x, y) for y in range(70, h - 30) for x in range(w) if b(x, y) == (255, 255, 152) != a(x, y)] or [(0, 0)]
    print(sum(p[0] for p in seen) // len(seen), sum(p[1] for p in seen) // len(seen))
elif sys.argv[1] == "delete":  # WINDOW: what a window manager sends when its close button is pressed
    import ctypes as C, ctypes.util
    x, L = C.CDLL(ctypes.util.find_library("X11") or "libX11.so.6"), C.c_ulong
    x.XOpenDisplay.restype, x.XInternAtom.restype = C.c_void_p, L
    x.XInternAtom.argtypes, x.XCloseDisplay.argtypes = [C.c_void_p, C.c_char_p, C.c_int], [C.c_void_p]
    x.XSendEvent.argtypes = [C.c_void_p, L, C.c_int, C.c_long, C.c_void_p]
    class Message(C.Structure):
        _fields_ = [("type", C.c_int), ("serial", L), ("send", C.c_int), ("display", C.c_void_p), ("window", L),
                    ("kind", L), ("format", C.c_int), ("l", C.c_long * 5), ("pad", C.c_long * 24)]
    d, w = x.XOpenDisplay(None), int(sys.argv[2])
    m = Message(type=33, window=w, kind=x.XInternAtom(d, b"WM_PROTOCOLS", 0), format=32)
    m.l[0] = x.XInternAtom(d, b"WM_DELETE_WINDOW", 0)
    x.XSendEvent(d, w, 0, 0, C.byref(m)); x.XCloseDisplay(d)
elif sys.argv[1] == "cursor":  # FILE: the shape that the server shows now, compared with the glyphs of its cursor
    # font in FILE, which the first call makes, before the viewer starts. The arrow is the desktop's cursor.
    import ctypes as C, os
    os.environ["XCURSOR_CORE"] = "1"  # no themes
    x, fixes = C.CDLL("libX11.so.6"), C.CDLL("libXfixes.so.3")
    class Shape(C.Structure):
        _fields_ = [(f, C.c_short) for f in "x y".split()] + [(f, C.c_ushort) for f in "w h xhot yhot".split()] + [
            ("serial", C.c_ulong), ("pixels", C.POINTER(C.c_ulong)), ("atom", C.c_ulong), ("name", C.c_char_p)]
    x.XOpenDisplay.restype, x.XDefaultRootWindow.restype, x.XCreateFontCursor.restype = C.c_void_p, C.c_ulong, C.c_ulong
    fixes.XFixesGetCursorImage.restype = C.POINTER(Shape)
    d = C.c_void_p(x.XOpenDisplay(None)); root = C.c_ulong(x.XDefaultRootWindow(d))
    def shown():
        i = fixes.XFixesGetCursorImage(d).contents
        return i.w, i.h, i.xhot, i.yhot, tuple(i.pixels[k] & 0xFFFFFFFF for k in range(i.w * i.h))
    if not os.path.exists(sys.argv[2]):
        with open(sys.argv[2], "w") as f:
            for n, glyph in dict(hand=60, text=152, crosshair=34, move=52, horizontal=108).items():
                if x.XGrabPointer(d, root, 0, 0, 1, 1, 0, C.c_ulong(x.XCreateFontCursor(d, glyph)), 0): sys.exit("no grab")
                x.XSync(d, 0); print(n, shown(), file=f)
                x.XUngrabPointer(d, 0); x.XSync(d, 0)
            print("arrow", shown(), file=f)
    now = str(shown())
    print(next((n for n, s in (l.rstrip("\n").split(" ", 1) for l in open(sys.argv[2])) if s == now), "unknown"))
elif sys.argv[1] == "monitor":  # W H MM_W MM_H: the screen is one monitor of this size on the desk from now on
    import ctypes as C
    x, rr = C.CDLL("libX11.so.6"), C.CDLL("libXrandr.so.2")
    class Monitor(C.Structure):
        _fields_ = [("name", C.c_ulong)] + [(f, C.c_int) for f in
            "primary automatic count x y width height mm_width mm_height".split()] + [("outputs", C.c_void_p)]
    x.XOpenDisplay.restype, x.XDefaultRootWindow.restype, x.XInternAtom.restype = C.c_void_p, C.c_ulong, C.c_ulong
    rr.XRRSetMonitor.restype = rr.XRRDeleteMonitor.restype = None
    w, h, mw, mh = map(int, sys.argv[2:6])
    d = C.c_void_p(x.XOpenDisplay(None)); root = C.c_ulong(x.XDefaultRootWindow(d))
    # The server refuses a name that is there already, and to delete one that is not there.
    quiet = C.CFUNCTYPE(C.c_int, C.c_void_p, C.c_void_p)(lambda *_: 0); x.XSetErrorHandler(quiet)
    name = C.c_ulong(x.XInternAtom(d, b"LeanPDF-Test", 0)); rr.XRRDeleteMonitor(d, root, name)
    m = Monitor(name.value, 1, 0, 0, 0, 0, w, h, mw, mh, None)
    rr.XRRSetMonitor(d, root, C.byref(m))
    # Xvfb does not announce a monitor by itself; it does announce another size on the desk.
    rr.XRRSetScreenSize(d, root, w, h, mw, mh); x.XSync(d, 0); x.XCloseDisplay(d)
elif sys.argv[1] == "page":   # XWD INDEX: the box of the pixels in the colour of this page, x0 y0 x1 y1
    w, h, at = picture(sys.argv[2])
    c = COLOURS[int(sys.argv[3])]
    xs = [x for x in range(w) if any(at(x, y) == c for y in range(0, h, 4))]
    ys = [y for y in range(h) if any(at(x, y) == c for x in range(0, w, 4))]
    print(xs[0], ys[0], xs[-1], ys[-1]) if xs and ys else print(0, 0, 0, 0)
elif sys.argv[1] == "differ":  # XWD XWD [X0 Y0 X1 Y1]: how many pixels differ, every second one looked at
    (w, h, a), (_, _, b) = picture(sys.argv[2]), picture(sys.argv[3])
    x0, y0, x1, y1 = map(int, sys.argv[4:8] or (0, 0, w, h))
    print(sum(a(x, y) != b(x, y) for y in range(y0, y1, 2) for x in range(x0, x1, 2)))
elif sys.argv[1] == "frames":  # RAW NS: median time of a frame in microseconds before and after NS, and their numbers
    # A frame: from the end of the last wait that blocked, or of the frame before if there was none since,
    # to the end of the write after a filled block (as `frames` in GuiTests/FrameTimes.lean).
    wake, filled, before, after = None, False, [], []
    for l in open(sys.argv[2]):
        kind, start, stop = l.split()[0].split(".")[-1], int(l.split()[1]), int(l.split()[2])
        if kind == "wait" and stop - start >= 100000: wake = stop
        elif kind == "fill": filled = True
        elif kind in ("write", "attach") and filled and wake:
            (before if stop < int(sys.argv[3]) else after).append(stop - wake)
            filled, wake = False, stop
    # The first ten of each part belong to what came before: the open, the click.
    mid = [sorted(x[10:] or [0])[len(x[10:]) // 2] // 1000 for x in (before, after)]
    print(*mid, len(before), len(after))
PY
py() { python3 -I "$out/tools.py" "$@"; }

# ---- Keys by their code, with the XTest extension: xdotool looks for a key that has the letter, and changes the
# keyboard if there is none, so it cannot show what a layout gives.
cat > "$out/press.py" <<'PY'
"""press.py key CODE[+CODE...] ...: each group of keys pressed together. press.py group N: the layout N (from 0)."""
import ctypes as c, sys, time
x, t = c.CDLL("libX11.so.6"), c.CDLL("libXtst.so.6")
x.XOpenDisplay.restype, x.XOpenDisplay.argtypes = c.c_void_p, [c.c_char_p]
x.XSync.argtypes = [c.c_void_p, c.c_int]
x.XCloseDisplay.argtypes = [c.c_void_p]
x.XkbLockGroup.argtypes = [c.c_void_p, c.c_uint, c.c_uint]
t.XTestFakeKeyEvent.argtypes = [c.c_void_p, c.c_uint, c.c_int, c.c_ulong]
d = x.XOpenDisplay(None)
if not d: sys.exit("press: no display")
if sys.argv[1] == "group":
    if not x.XkbLockGroup(d, 0x100, int(sys.argv[2])): sys.exit("press: no XKB")
else:
    for group in sys.argv[2:]:
        codes = [int(k) for k in group.split("+")]
        for k in codes: t.XTestFakeKeyEvent(d, k, 1, 0)
        for k in reversed(codes): t.XTestFakeKeyEvent(d, k, 0, 0)
        x.XSync(d, 0); time.sleep(0.03)
x.XSync(d, 0); x.XCloseDisplay(d)
PY
press() { python3 -I "$out/press.py" key "$@"; }
group() { python3 -I "$out/press.py" group "$1"; }

# ---- One run of the viewer.
fails=0
fail() { echo "FAIL: $name: $*"; fails=$((fails + 1)); }
note() { echo "  $name: $*"; }
expect() { # expect WHAT GOT WANT
  if [ "$2" != "$3" ]; then fail "$1: '$2', expected '$3'"; fi
}

xvfb="" viewer="" window=""
server() { # server W H
  # -noreset: what a case sets up before the viewer starts stays when its client goes.
  Xvfb "$DISPLAY" -screen 0 "$1x$2x24" -nolisten tcp -noreset > /dev/null 2>&1 &
  xvfb=$!
  for _ in $(seq 100); do [ -S "/tmp/.X11-unix/X${DISPLAY#:}" ] && return 0; sleep 0.05; done
  fail "the X server does not start"; return 1
}
server_off() { if [ -n "$xvfb" ]; then kill "$xvfb" 2> /dev/null; wait "$xvfb" 2> /dev/null; xvfb=""; fi; }

title() { xprop -id "$window" _NET_WM_NAME 2> /dev/null | sed 's/^[^"]*"//; s/"$//'; }
# until_title PATTERN: waits until the title matches the pattern of the shell.
until_title() {
  local t=""
  for _ in $(seq 200); do
    t="$(title)"
    # shellcheck disable=SC2254
    case "$t" in $1) return 0 ;; esac
    sleep 0.05
  done
  fail "the title is '$t', expected '$1'"; return 1
}
# start PROGRAM ARG...: starts it and waits for its window.
start() {
  "$@" > "$dir/run.out" 2>&1 < /dev/null &
  viewer=$!; window=""
  for _ in $(seq 200); do
    window="$(xdotool search --onlyvisible --name LeanPDF 2> /dev/null | tail -1)"
    [ -n "$window" ] && return 0
    kill -0 "$viewer" 2> /dev/null || break
    sleep 0.05
  done
  fail "no window: $(head -c 300 "$dir/run.out")"; return 1
}
picture() { xwd -silent -root > "$dir/$1.xwd" 2> /dev/null || fail "no picture"; }
settle() { sleep "${1:-0.4}"; }
keys() { xdotool key --delay 30 "$@"; }
click() { xdotool mousemove "$1" "$2"; sleep 0.05; xdotool click "${3:-1}"; sleep 0.05; }
# ended WANTED-CODE: waits for the end.
ended() {
  local code=0
  for _ in $(seq 200); do kill -0 "$viewer" 2> /dev/null || break; sleep 0.05; done
  if kill -0 "$viewer" 2> /dev/null; then
    fail "it does not end"; kill -9 "$viewer"; wait "$viewer" 2> /dev/null; viewer=""; return 1
  fi
  wait "$viewer"; code=$?; viewer=""
  expect "exit code" "$code" "$1"
}
# quit: the last picture, Ctrl+Q, the exit code, and what the monitor refused.
quit() {
  [ -n "$viewer" ] || return 1
  picture end; keys ctrl+q; ended 0
  if grep -q "^refused by the monitor" "$dir/run.out"; then
    expect "refused by the monitor" "$(sed -n 's/^refused by the monitor: //p' "$dir/run.out")" 0
  elif [ "${1:-}" != shipped ]; then fail "no report of the monitor"; fi
}
session() { # session W H PROGRAM...: server and viewer
  local w="$1" h="$2"; shift 2
  export LEANPDF_VIEWER_GEOMETRY="${geometry:-${w}x$h}"
  server "$w" "$h" && start "$@"
}
has() { # has WHAT INDEX: the colour of page INDEX (from 0) is in the last picture
  local seen; read -ra seen <<< "$(py colours "$dir/$1.xwd")"
  [ "${seen[$2]:-0}" -gt 5000 ]
}

# bar PICTURE: where the first line of a file of `words` is: x0 y0 x1 y1 and the middle my.
bar() {
  read -r x0 y0 x1 y1 <<< "$(py bar "$dir/$1.xwd")"; my=$(((y0 + y1) / 2))
  [ $((x1 - x0)) -gt 100 ] || { fail "the line is not on the screen: $x0 $y0 $x1 $y1"; return 1; }
}
# sweep X Y X Y: a drag with the first button.
sweep() {
  xdotool mousemove "$1" "$2"; sleep 0.05; xdotool mousedown 1; sleep 0.05
  xdotool mousemove $((($1 + $3) / 2)) $((($2 + $4) / 2)); sleep 0.05
  xdotool mousemove "$3" "$4"; sleep 0.05; xdotool mouseup 1; sleep 0.1
}
# clipboard: what another program gets from it.
clipboard() {
  printf '%s\n' 'wm withdraw .' 'if {[catch {clipboard get -type UTF8_STRING} t]} {set t "none: $t"}' \
    'fconfigure stdout -encoding utf-8; puts -nonewline $t' 'exit' > "$dir/clip.tcl"
  timeout 5 wish "$dir/clip.tcl"
}

# lend TEXT: another program puts TEXT on the clipboard, and stays, as it must to give it. (No -type: with UTF8_STRING Tk
# would send the text in Latin-1 and call it STRING.)
lender=""
lend() {
  lend_off; : > "$dir/lent"
  printf '%s' "$1" > "$dir/lend.txt"
  printf '%s\n' 'wm withdraw .' "set f [open {$dir/lend.txt}]; fconfigure \$f -encoding utf-8 -translation lf" \
    'clipboard clear; clipboard append [read $f]; update' \
    "set g [open {$dir/lent} w]; puts \$g ready; close \$g" 'after 60000 exit' > "$dir/lend.tcl"
  wish "$dir/lend.tcl" & lender=$!
  for _ in $(seq 100); do [ -s "$dir/lent" ] && return 0; sleep 0.05; done
  fail "the other program does not take the clipboard"
}
lend_off() { if [ -n "$lender" ]; then kill "$lender" 2> /dev/null; wait "$lender" 2> /dev/null; lender=""; fi; }

# ---- The cases.
times="$bin/viewer-gtk-times" shipped="$bin/viewer-gtk"

case_gui_open_basic() {
  py pdf "$dir/three.pdf" 3 612 792
  session 1200 900 "$times" "$dir/three.pdf" || return
  until_title "three.pdf - page 1/3 - LeanPDF"; settle; picture first
  has first 0 || fail "the first page is not drawn"
  keys End; until_title "three.pdf - page 3/3 - LeanPDF"; settle; picture last
  has last 2 || fail "the last page is not drawn"
  if has last 0; then fail "the first page is still there"; fi
  keys Home; until_title "three.pdf - page 1/3 - LeanPDF"
  quit
}

case_gui_start_cli() {
  local code word
  py pdf "$dir/small.pdf" 3 300 200
  py pdf "$dir/-odd.pdf" 3 300 200
  for word in --help -h; do
    "$shipped" "$word" > "$dir/cli.out" 2> "$dir/cli.err"; code=$?
    expect "$word" "$code" 0; grep -q "^usage: " "$dir/cli.out" || fail "$word: no usage text"
  done
  "$shipped" "$dir/small.pdf" "$dir/-odd.pdf" > "$dir/cli.out" 2>&1; code=$?
  expect "two files" "$code" 2; grep -q "^usage: " "$dir/cli.out" || fail "no usage text"
  # A window opens without a file, and asks for one; Ctrl+Q belongs to the chooser, so Escape comes first. For a file
  # that is not there the reason is in the window, as in the Tk viewer.
  session 700 500 "$shipped" || return
  until_title "LeanPDF"; settle; keys Escape; quit shipped; server_off
  session 700 500 "$shipped" "$dir/missing.pdf" || return
  until_title "LeanPDF"; quit shipped; server_off
  # A name may start with a dash.
  pushd "$dir" > /dev/null || return
  session 700 500 "$shipped" -odd.pdf; popd > /dev/null || return
  until_title "-odd.pdf - page 1/3 - LeanPDF"; quit shipped; server_off
  ( unset DISPLAY; timeout 20 "$shipped" "$dir/small.pdf" ) > "$dir/cli.out" 2>&1; code=$?
  expect "DISPLAY is not set" "$code" 3; [ -s "$dir/cli.out" ] || fail "no reason without a display"
  timeout 20 "$shipped" "$dir/small.pdf" > "$dir/cli.out" 2>&1; code=$?
  expect "no server at DISPLAY" "$code" 3
  # Size and view from the environment. The window is high enough for three pages.
  export LEANPDF_VIEWER_VIEW=single geometry=700x900
  session 1000 1000 "$shipped" "$dir/small.pdf" || return
  until_title "small.pdf - page 1/3 - LeanPDF"
  expect "window size" "$(xdotool getwindowgeometry --shell "$window" | grep -E 'WIDTH|HEIGHT' | tr '\n' ' ')" "WIDTH=700 HEIGHT=900 "
  settle; picture single
  if ! has single 0 || has single 1; then fail "LEANPDF_VIEWER_VIEW=single shows another page"; fi
  quit shipped; server_off
  export LEANPDF_VIEWER_VIEW=continuous
  session 1000 1000 "$shipped" "$dir/small.pdf" || return
  keys 0; settle; picture continuous
  if ! has continuous 0 || ! has continuous 1; then fail "LEANPDF_VIEWER_VIEW=continuous does not show two pages"; fi
  quit shipped
  unset LEANPDF_VIEWER_VIEW geometry
}

case_gui_ship_no_hooks() {
  local word
  py pdf "$dir/one.pdf" 1 612 792
  strings -n 6 "$shipped" > "$dir/strings.txt"
  for word in "Gui.Test" "viewer-gtk-test" "gui.open.basic" LEANPDF_SMOKE LEANPDF_VIEWER_SMOKE LEANPDF_VIEWER_DRIVE LEANPDF_WORKER_DEADLINE; do
    if grep -qF "$word" "$dir/strings.txt"; then fail "$word is in viewer-gtk"; fi
  done
  if [ "$(nm "$shipped" 2> /dev/null | grep -c Gui_Test)" != 0 ]; then fail "a symbol of the test driver is in viewer-gtk"; fi
  # The search finds what it should: the driver is in the test program.
  if [ -x "$bin/viewer-gtk-test" ]; then
    [ "$(nm "$bin/viewer-gtk-test" | grep -c Gui_Test)" != 0 ] || fail "the search finds no symbol in viewer-gtk-test either"
  else note "viewer-gtk-test is not built: the search itself was not checked"; fi
  session 1000 800 "$shipped" "$dir/one.pdf" || return
  until_title "one.pdf - page 1/1 - LeanPDF"
  quit shipped
}

# alone: a copy of viewer-gtk in a folder without the worker.
alone() { mkdir -p "$dir/alone"; cp -f "$shipped" "$dir/alone/viewer-gtk"; }

case_gui_work_none() {
  local code
  py pdf "$dir/one.pdf" 1 612 792
  alone; if [ -e "$dir/alone/worker" ]; then mv "$dir/alone/worker" "$dir/alone/worker.old"; fi
  server 800 600 || return
  timeout 20 "$dir/alone/viewer-gtk" "$dir/one.pdf" > "$dir/run.out" 2>&1; code=$?
  expect "exit code" "$code" 1
  grep -q "no document worker" "$dir/run.out" || fail "no reason: $(head -c 300 "$dir/run.out")"
}

case_gui_open_stall() {
  local worker
  py pdf "$dir/one.pdf" 1 612 792
  alone; printf '#!/bin/sh\nexec sleep 300\n' > "$dir/alone/worker"; chmod +x "$dir/alone/worker"
  session 1000 800 "$dir/alone/viewer-gtk" "$dir/one.pdf" || return
  until_title "one.pdf - LeanPDF"; settle; picture opening
  worker="$(pgrep -P "$viewer" sleep)"
  [ -n "$worker" ] || fail "the stand-in for the worker does not run"
  keys F10; settle; picture menu
  [ "$(py differ "$dir/opening.xwd" "$dir/menu.xwd")" -gt 1000 ] || fail "no menu opens while a file is opened"
  keys Escape
  quit shipped
  for _ in $(seq 100); do kill -0 "$worker" 2> /dev/null || break; sleep 0.05; done
  if [ -n "$worker" ] && kill -0 "$worker" 2> /dev/null; then fail "the worker is left running"; kill "$worker"; fi
}

case_gui_window_title() {
  py pdf "$dir/a [b] \$c.pdf" 2 612 792
  session 1000 800 "$times" "$dir/a [b] \$c.pdf" || return
  until_title "a \[b\] \$c.pdf - page 1/2 - LeanPDF"
  expect "WM_CLASS" "$(xprop -id "$window" WM_CLASS)" 'WM_CLASS(STRING) = "lean-gtk", "LeanPDF"'
  xprop -id "$window" WM_PROTOCOLS | grep -q WM_DELETE_WINDOW || fail "the window cannot be closed by a window manager"
  xprop -id "$window" _NET_WM_ICON 2> /dev/null | grep -q "Icon" || note "the window has no icon yet (planned: rows 30.16, 30.17)"
  keys Next Next; settle
  keys ctrl+w; until_title "LeanPDF"
  quit
}

# unsaved [PROGRAM]: words.pdf is open with one highlight; the picture `lit` has it.
unsaved() {
  local x0 y0 x1 y1 my w
  py words "$dir/words.pdf" 2 "first line to mark" "second line"
  session 1200 900 "${1:-$shipped}" "$dir/words.pdf" || return 1
  until_title "words.pdf - page 1/2 - LeanPDF"; settle; picture plain; bar plain || { quit shipped; return 1; }
  w=$(((x1 - x0 + 1) / 18))
  xdotool mousemove $((x0 + 8 * w)) "$my"; sleep 0.05; xdotool click --repeat 2 --delay 60 1; settle 0.2
  keys h; until_title "\* words.pdf - page 1/2 - LeanPDF"
  keys Escape; settle; picture lit
}

case_gui_window_close() {
  local way
  unsaved || return
  for way in ctrl+q ctrl+w button; do
    if [ "$way" = button ]; then py delete "$window"; else keys "$way"; fi
    settle; picture "ask-$way"
    [ "$(py differ "$dir/lit.xwd" "$dir/ask-$way.xwd")" -gt 50000 ] || fail "$way: no question"
    keys Return; settle; picture "back-$way"
    kill -0 "$viewer" 2> /dev/null || { fail "$way, then Return: the viewer is gone"; return; }
    until_title "\* words.pdf - page 1/2 - LeanPDF"
    [ "$(py differ "$dir/lit.xwd" "$dir/back-$way.xwd" 0 70 1200 860)" -lt 40 ] || fail "$way: the page is not as before"
  done
  # Shift+Tab goes from Cancel to Don't Save: the file stays as it was.
  cp -f "$dir/words.pdf" "$dir/before.pdf"
  keys ctrl+q; settle 0.2; keys shift+Tab; settle 0.2; picture ring; keys Return; ended 0
  cmp -s "$dir/before.pdf" "$dir/words.pdf" || fail "Don't Save has written the file"
  server_off
  # Tab goes to Save, which writes and then ends.
  unsaved || return
  keys ctrl+q; settle 0.2; keys Tab Return; ended 0
  saved_marks "$dir/words.pdf" 1; grown "$dir/before.pdf" "$dir/words.pdf"
  server_off
  # Quit does not wait for a file that is read and never ends: a pipe that nobody writes to.
  [ -p "$dir/pipe.pdf" ] || mkfifo "$dir/pipe.pdf"
  session 1200 900 "$shipped" "$dir/words.pdf" || return
  until_title "words.pdf - page 1/2 - LeanPDF"
  keys ctrl+o; settle; xdotool type --delay 30 "pipe.pdf"; keys Return; settle 1; picture reading
  keys ctrl+q; ended 0
}

# saved_marks FILE N: our inspector finds N marks in the file.
saved_marks() {
  local n
  "$bin/inspect" "$1" > "$dir/inspect.txt" 2>&1 || fail "inspect refuses $(basename "$1")"
  n="$("$bin/inspect" "$1" objects 2>&1 | grep -o '/Subtype */Highlight' | wc -l)"
  expect "marks in $(basename "$1")" "$n" "$2"
}
# grown OLD NEW: NEW is OLD with something behind it.
grown() {
  local size; size="$(stat -c %s "$1")"
  if [ "$(stat -c %s "$2")" -le "$size" ] || ! cmp -s -n "$size" "$1" "$2"; then
    fail "$(basename "$2") is not $(basename "$1") with an update behind it"
  fi
}

case_gui_open_drop() {
  local source="$repo/SRC/TOOLS/xdnd-source.py" said
  py words "$dir/other.pdf" 3 "another file"
  unsaved "$times" || return
  printf 'file://%s\r\n' "$dir/other.pdf" "$dir/run.out" > "$dir/list"
  drag() { said="$(timeout 20 python3 -I "$source" "$@" 2>&1 | tr '\n' ' ')"; settle; }
  drag text "$dir/list" 1000
  case "$said" in *"status 0 "*) ;; *) fail "a dragged text: $said" ;; esac
  # A source that closes its display right after its drop: the viewer stays, with its mark (lean-gtk issue 47).
  local n
  for n in 1 2 3 4 5; do
    drag gone "$dir/list" 1000
    kill -0 "$viewer" 2> /dev/null || { fail "drop $n of a source that has gone ends the viewer"; return; }
    keys Escape; settle 0.2
  done
  until_title "\* words.pdf - page 1/2 - LeanPDF"
  # The files ask about the mark first; Cancel keeps it, Don't Save opens the PDF file among them.
  drag uris "$dir/list" 1000
  case "$said" in *"status 1 "*"asked text/uri-list"*"finished 1"*) ;; *) fail "dropped files: $said" ;; esac
  picture asked; until_title "\* words.pdf - page 1/2 - LeanPDF"
  keys Escape; settle; picture back
  [ "$(py differ "$dir/lit.xwd" "$dir/back.xwd" 0 70 1200 860)" -lt 40 ] || fail "the page is not as before"
  drag uris "$dir/list" 1000
  keys shift+Tab Return; until_title "other.pdf - page 1/3 - LeanPDF"
  quit
}

case_gui_chooser_grant() {
  mkdir -p "$dir/home/papers"
  py words "$dir/home/papers/one.pdf" 2 "a line"; py words "$dir/home/two.pdf" 3 "a line"
  local home="$HOME"
  export HOME="$dir/home"
  session 1200 900 "$times" || { export HOME="$home"; return; }
  # The chooser is there at once: its first row is the folder.
  until_title "LeanPDF"; settle; picture chooser
  keys Down Return; settle; keys Down Return
  until_title "one.pdf - page 1/2 - LeanPDF"
  # By its name, from the folder of the opened file; one that is not there is refused, Escape ends it.
  keys ctrl+o; settle; xdotool type --delay 30 "none.pdf"; keys Return; settle; picture refused; keys Escape; settle
  until_title "one.pdf - page 1/2 - LeanPDF"
  quit; server_off
  unset HOME
  session 1200 900 "$times"
  until_title "LeanPDF"; settle; picture homeless; keys Return; settle; keys Escape; settle; quit
  export HOME="$home"
}

case_gui_save_reopen() {
  unsaved "$times" || return
  cp -f "$dir/words.pdf" "$dir/before.pdf"; chmod 600 "$dir/words.pdf"
  if [ -e "$dir/shut" ]; then chmod 755 "$dir/shut"; fi
  mkdir -p "$dir/shut"; printf x > "$dir/taken.pdf"; chmod 640 "$dir/taken.pdf"
  keys ctrl+s; settle; picture ask
  cmp -s "$dir/before.pdf" "$dir/words.pdf" || fail "written before the answer"
  keys Tab Return; until_title "words.pdf - page 1/2 - LeanPDF"; settle; picture saved
  grown "$dir/before.pdf" "$dir/words.pdf"; saved_marks "$dir/words.pdf" 1
  expect "rights after Save" "$(stat -c %a "$dir/words.pdf")" 600
  # Over another file: the name is chosen in the field, Return takes it, Tab goes to Replace.
  keys ctrl+shift+s; settle; keys ctrl+a; xdotool type --delay 30 "taken"; keys Return; settle; picture replace
  expect "before the answer" "$(cat "$dir/taken.pdf")" x
  keys Tab Return; until_title "taken.pdf - page 1/2 - LeanPDF"
  cmp -s "$dir/words.pdf" "$dir/taken.pdf" || fail "Save As wrote another document"
  expect "rights after Save As" "$(stat -c %a "$dir/taken.pdf")" 640
  # A folder that cannot be written is refused before anything is written.
  if [ "$(id -u)" != 0 ]; then
    chmod 555 "$dir/shut"
    keys ctrl+shift+s; settle; keys Down Return; settle; keys Return; settle; picture shut
    expect "the read-only folder" "$(ls -A "$dir/shut")" ""
    chmod 755 "$dir/shut"
  fi
  quit; server_off
  session 1200 900 "$times" "$dir/taken.pdf" || return
  until_title "taken.pdf - page 1/2 - LeanPDF"; settle; picture again
  [ "$(py count "$dir/again.xwd" 204 238 152)" -gt 500 ] || fail "a new viewer does not show the highlight"
  quit
}

case_gui_link_confirm() {
  local x0 y0 x1 y1 my old="$PATH" web='https://example.org/a%20b?x=1&y=2;z=$HOME'
  mkdir -p "$dir/bin" "$dir/none"
  # The browser of the test: it notes its arguments. Nothing of this reaches a network.
  printf '#!/bin/sh\necho "$#:$1" >> "%s"\n[ ! -e "%s" ]\n' "$dir/asked.txt" "$dir/fails" > "$dir/bin/xdg-open"
  chmod +x "$dir/bin/xdg-open"; : > "$dir/asked.txt"
  if [ -e "$dir/fails" ]; then mv "$dir/fails" "$dir/fails.old"; fi
  py words "$dir/words.pdf" 2 "a line that is a link"
  python3 -I - "$dir/words.pdf" "$dir/link.pdf" "$web" <<'PY'
import re, sys
d = open(sys.argv[1], "rb").read()
o = re.search(rb"4 0 obj\n<<(.*?)>>\nendobj", d, re.S)
start = len(d)
link = b"<< /Type /Annot /Subtype /Link /Rect [72 694 324 716] /Border [0 0 0] /A << /S /URI /URI (%s) >> >>" % sys.argv[3].encode()
d += b"4 0 obj\n<<%s/Annots [%s] >>\nendobj\n" % (o.group(1).replace(b"/Annots [] ", b""), link)  # a key twice is refused
size, prev = re.search(rb"/Size (\d+)", d).group(1), re.search(rb"startxref\n(\d+)", d).group(1)
at = len(d)
d += b"xref\n4 1\n%010d 00000 n \ntrailer << /Size %s /Root 1 0 R /Prev %s >>\nstartxref\n%d\n%%%%EOF\n" % (start, size, prev, at)
open(sys.argv[2], "wb").write(d)
PY
  export PATH="$dir/bin:$PATH"
  session 1200 900 "$times" "$dir/link.pdf" || { export PATH="$old"; return; }
  until_title "link.pdf - page 1/2 - LeanPDF"; settle 0.8; picture plain
  bar plain || { quit; export PATH="$old"; return; }
  # Return is Cancel: nothing is opened.
  click $((x0 + 60)) "$my"; settle 0.8; picture ask
  [ "$(py differ "$dir/plain.xwd" "$dir/ask.xwd")" -gt 5000 ] || fail "no question about the link"
  keys Return; settle
  expect "after Cancel" "$(cat "$dir/asked.txt")" ""
  click $((x0 + 60)) "$my"; settle 0.8; click 634 529; settle 1.5; picture opened
  expect "the browser of the test" "$(cat "$dir/asked.txt")" "1:$web"
  # The second opening needs a second yes; the browser fails, and the window says so.
  : > "$dir/fails"
  click $((x0 + 60)) "$my"; settle 0.8; click 634 529; settle 1.5; picture failed
  expect "asked twice" "$(grep -c . "$dir/asked.txt")" 2
  [ "$(py differ "$dir/opened.xwd" "$dir/failed.xwd" 0 860 1200 900)" -gt 20 ] || fail "the failure is not told"
  # With the keyboard: Tab goes from Cancel to Open in Browser, and Space or Return presses it.
  click $((x0 + 60)) "$my"; settle 0.8; keys Tab; settle 0.2; picture tab; keys space; settle 1.5
  expect "yes by Space" "$(grep -c . "$dir/asked.txt")" 3
  click $((x0 + 60)) "$my"; settle 0.8; keys Tab Return; settle 1.5
  expect "yes by Return" "$(grep -c . "$dir/asked.txt")" 4
  quit; export PATH="$old"
}

case_gui_start_cookie() {
  local code cookie
  cookie="$(python3 -I -c 'import os; print(os.urandom(16).hex())')"
  py pdf "$dir/three.pdf" 3 612 792
  # An authority file with one entry: family 256 (local), the name of this host, the display.
  python3 -I - "$dir/auth" "$(uname -n)" "${DISPLAY#:}" "$cookie" <<'PY'
import sys
def part(b): return len(b).to_bytes(2, "big") + b
open(sys.argv[1], "wb").write(b"\x01\x00" + part(sys.argv[2].encode()) + part(sys.argv[3].encode()) +
    part(b"MIT-MAGIC-COOKIE-1") + part(bytes.fromhex(sys.argv[4])))
PY
  Xvfb "$DISPLAY" -screen 0 1200x900x24 -nolisten tcp -auth "$dir/auth" > /dev/null 2>&1 &
  xvfb=$!
  for _ in $(seq 100); do [ -S "/tmp/.X11-unix/X${DISPLAY#:}" ] && break; sleep 0.05; done
  : > "$dir/no-auth"
  XAUTHORITY="$dir/no-auth" timeout 20 "$shipped" "$dir/three.pdf" > "$dir/cli.out" 2>&1; code=$?
  expect "without the cookie" "$code" 3; [ -s "$dir/cli.out" ] || fail "no reason without the cookie"
  export XAUTHORITY="$dir/auth" LEANPDF_VIEWER_GEOMETRY=1200x900
  start "$shipped" "$dir/three.pdf" || { unset XAUTHORITY; return; }
  until_title "three.pdf - page 1/3 - LeanPDF"; settle; picture first
  has first 0 || fail "the page is not drawn"
  if grep -aq "$cookie" "$dir/run.out"; then fail "the cookie is in the output"; fi
  quit shipped; unset XAUTHORITY
}

case_gui_window_fullscreen() {
  py pdf "$dir/full.pdf" 2 612 792 "/PageMode /FullScreen"
  export geometry=900x700
  session 1000 800 "$times" "$dir/full.pdf" || return
  until_title "full.pdf - page 1/2 - LeanPDF"; settle; picture full
  # There is no window manager here, so the window keeps its size; the strip is there all the same.
  has full 0 || fail "the page is not drawn"
  keys Escape; settle; picture window
  [ "$(py differ "$dir/full.xwd" "$dir/window.xwd")" -gt 1000 ] || fail "Escape changes nothing"
  quit; unset geometry
}

case_gui_open_settings() {
  local x0 y0 x1 y1
  # Page 3 with its height 500 at the top, at 150 % (1.5 * 4/3 pixels a point, as a number of 64ths: 2).
  py pdf "$dir/asks.pdf" 6 612 792 "/OpenAction [7 0 R /XYZ 0 500 1.5] /PageMode /UseThumbs /PageLayout /OneColumn" \
    "/ViewerPreferences << /HideToolbar true /HideMenubar true /HideWindowUI true /FitWindow true >>"
  session 1200 900 "$times" "$dir/asks.pdf" || return
  until_title "asks.pdf - page 3/6 - LeanPDF"; settle 1; picture asks
  has asks 2 || fail "the page of the action is not drawn"
  expect "window size" "$(xdotool getwindowgeometry --shell "$window" | grep -E 'WIDTH|HEIGHT' | tr '\n' ' ')" "WIDTH=1200 HEIGHT=900 "
  # From the height 500 to the page's lower margin at 20 there are 960 pixels: the page reaches from below the identity
  # line (24 pixels) to the status line (25). With the bars it begins 45 pixels lower.
  read -r x0 y0 x1 y1 <<< "$(py page "$dir/asks.xwd" 2)"
  if [ "$y0" -gt 200 ] || [ "$y1" -lt 870 ]; then fail "page 3 is at $x0 $y0 $x1 $y1"; fi
  expect "the line above the page" "$(py count "$dir/asks.xwd" 21 20 26 | awk '{ print ($1 > 10000) }')" 1
  keys Escape; settle; picture bars
  expect "the line after Escape" "$(py count "$dir/bars.xwd" 21 20 26 | awk '{ print ($1 > 10000) }')" 0
  keys Home; until_title "asks.pdf - page 1/6 - LeanPDF"
  quit
}

case_gui_view_wheel() {
  local before
  py pdf "$dir/six.pdf" 6 612 792
  session 1200 900 "$times" "$dir/six.pdf" || return
  until_title "six.pdf - page 1/6 - LeanPDF"; settle
  xdotool mousemove 600 500; xdotool click --repeat 60 --delay 17 5
  until_title "six.pdf - page [3-6]/6 - LeanPDF"
  xdotool click --repeat 80 --delay 17 4
  until_title "six.pdf - page 1/6 - LeanPDF"; settle; picture before
  before="$(py colours "$dir/before.xwd")"
  xdotool keydown ctrl; xdotool click --repeat 5 --delay 60 5; xdotool keyup ctrl; settle; picture after
  [ "$before" != "$(py colours "$dir/after.xwd")" ] || fail "Control and the wheel do not zoom"
  xdotool click --repeat 30 --delay 17 5
  until_title "six.pdf - page [2-6]/6 - LeanPDF"
  quit
}

case_gui_view_deep() {
  local wide
  py pdf "$dir/two.pdf" 2 612 792
  session 1200 900 "$times" "$dir/two.pdf" || return
  until_title "two.pdf - page 1/2 - LeanPDF"
  keys plus plus plus plus plus plus plus plus plus plus plus plus plus plus; settle 1
  has_page() { picture deep; has deep 0; }
  has_page || fail "nothing is drawn at 800 %"
  # To the left edge of the page: 20 points of margin are 212 pixels.
  xdotool mousemove 600 500; xdotool keydown shift; xdotool click --repeat 60 --delay 17 4; xdotool keyup shift; settle 1
  picture edge; wide="$(py edge "$dir/edge.xwd" 500)"
  if [ "$wide" -lt 0 ] || [ "$wide" -gt 2 ]; then fail "the edge at 800 % is $wide pixels wide"; fi
  keys Next Next Next; settle 1; has_page || fail "nothing is drawn after scrolling at 800 %"
  quit
}

case_gui_view_side_area() {
  py pdf "$dir/six.pdf" 6 612 792
  session 1200 900 "$times" "$dir/six.pdf" || return
  until_title "six.pdf - page 1/6 - LeanPDF"
  picture closed; keys F9; settle; picture open
  [ "$(py differ "$dir/closed.xwd" "$dir/open.xwd")" -gt 1000 ] || fail "F9 does not open the side bar"
  # The thumb of the vertical scrollbar, at the right edge below the tool bar.
  xdotool mousemove 1193 90; xdotool mousedown 1; sleep 0.05
  for y in 200 350 500 650 800 895; do xdotool mousemove 1193 "$y"; sleep 0.03; done
  xdotool mouseup 1
  until_title "six.pdf - page 6/6 - LeanPDF"; settle; picture last
  has last 5 || fail "the last page is not drawn after the drag"
  xdotool mousemove 700 500; xdotool click --repeat 90 --delay 17 4
  until_title "six.pdf - page 1/6 - LeanPDF"
  quit
}

case_gui_view_scale() {
  py pdf "$dir/three.pdf" 3 612 792
  export geometry=900x700
  session 1800 1400 "$times" --scale=2 "$dir/three.pdf" || return
  until_title "three.pdf - page 1/3 - LeanPDF"
  expect "window size" "$(xdotool getwindowgeometry --shell "$window" | grep -E 'WIDTH|HEIGHT' | tr '\n' ' ')" "WIDTH=1800 HEIGHT=1400 "
  settle; picture first; has first 0 || fail "the page is not drawn"
  keys End; until_title "three.pdf - page 3/3 - LeanPDF"
  quit; unset geometry
}

case_gui_view_scale_change() {
  local dpi mw mh
  py pdf "$dir/three.pdf" 3 200 150
  wide() { # wide PICTURE DPI: 160 of the 200 points of page 2 are coloured, and the page is shown at 100 %
    local x0 y0 x1 y1 off
    read -r x0 y0 x1 y1 <<< "$(py page "$dir/$1.xwd" 1)"
    note "$1: page 2 is $((x1 - x0 + 1)) pixels wide"
    off=$((x1 - x0 + 1 - 160 * $2 / 72))
    if [ "$off" -lt -4 ] || [ "$off" -gt 4 ]; then fail "$1: the page has a wrong width, $x0 $y0 $x1 $y1"; fi
  }
  # 1200 x 900 pixels are 318, 212 or 159 mm wide at 96, 144 or 192 dots an inch.
  # The program that ships, on a screen with 3/2 at the start.
  export LEANPDF_VIEWER_GEOMETRY=800x600
  server 1200 900 && py monitor 1200 900 212 159 && start "$shipped" "$dir/three.pdf" || return
  until_title "three.pdf - page 1/3 - LeanPDF"
  expect "window size" "$(xdotool getwindowgeometry --shell "$window" | grep -E 'WIDTH|HEIGHT' | tr '\n' ' ')" "WIDTH=1200 HEIGHT=900 "
  keys 0; settle; picture start-144; wide start-144 144
  quit shipped; server_off
  # Changes while page 2 is shown.
  session 1200 900 "$times" --scale=screen "$dir/three.pdf" || return
  until_title "three.pdf - page 1/3 - LeanPDF"
  keys 0 Next; until_title "three.pdf - page 2/3 - LeanPDF"; settle; picture at-start; wide at-start 96
  for dpi in "192 159 119" "144 212 159" "96 318 238"; do
    read -r dpi mw mh <<< "$dpi"
    py monitor 1200 900 "$mw" "$mh"; settle 0.8; picture "at-$dpi"; wide "at-$dpi" "$dpi"
    expect "title at $dpi dpi" "$(title)" "three.pdf - page 2/3 - LeanPDF"
  done
  expect "back at 96 dpi: pixels that differ" "$(py differ "$dir/at-start.xwd" "$dir/at-96.xwd")" 0
  quit
}

case_gui_view_no_shm() {
  py pdf "$dir/three.pdf" 3 612 792
  session 1200 900 "$times" --no-shm "$dir/three.pdf" || return
  until_title "three.pdf - page 1/3 - LeanPDF"; settle; picture first
  has first 0 || fail "the page is not drawn"
  xdotool mousemove 600 500; xdotool click --repeat 60 --delay 17 5
  until_title "three.pdf - page 3/3 - LeanPDF"
  quit
  grep -q "^shared blocks: *0," "$dir/run.out" || fail "a block of shared memory was made"
}

case_gui_menu_mouse() {
  py pdf "$dir/three.pdf" 3 612 792
  session 1200 900 "$times" "$dir/three.pdf" || return
  until_title "three.pdf - page 1/3 - LeanPDF"; settle; picture closed
  click 153 14; settle; picture menu          # Go
  [ "$(py differ "$dir/closed.xwd" "$dir/menu.xwd")" -gt 1000 ] || fail "a click on Go opens no menu"
  keys Down Return; until_title "three.pdf - page 2/3 - LeanPDF"
  click 153 14; click 200 45                  # Previous page
  until_title "three.pdf - page 1/3 - LeanPDF"
  # A click in the page while a menu is open only closes the menu.
  click 153 14; click 600 600; settle; picture again
  quit
}

case_gui_select_copy() {
  local x0 y0 x1 y1 my
  py words "$dir/words.pdf" 2 "first line to copy" "second line"
  session 1200 900 "$times" "$dir/words.pdf" || return
  until_title "words.pdf - page 1/2 - LeanPDF"
  keys F9; settle; picture open; bar open || { quit; return; }
  sweep $((x0 + 3)) "$my" $((x1 - 3)) "$my"; settle; picture selected
  [ "$(py differ "$dir/open.xwd" "$dir/selected.xwd")" -gt 1000 ] || fail "nothing looks selected"
  keys ctrl+c; settle 0.2
  expect "the clipboard" "$(clipboard)" "first line to copy"
  # Ten programs that ask for it and close their display before the answer (lean-gtk issue 47), then one that waits.
  python3 -I "$repo/SRC/TOOLS/xclip-gone.py" 10 > "$dir/gone.txt" 2>&1 || fail "$(tail -1 "$dir/gone.txt")"
  settle; kill -0 "$viewer" 2> /dev/null || { fail "a program that has gone ends the viewer"; return; }
  expect "the clipboard after that" "$(clipboard)" "first line to copy"
  # Part of the line, from right to left; then a word with two clicks.
  local w=$(((x1 - x0 + 1) / 18))
  keys Escape; settle 0.6
  sweep $((x0 + 10 * w - 2)) "$my" $((x0 + 6 * w + 2)) "$my"; keys ctrl+c; settle 0.2
  expect "a part of it" "$(clipboard)" "line"
  keys Escape; settle 0.6
  xdotool mousemove $((x0 + 16 * w)) "$my"; sleep 0.05; xdotool click --repeat 2 --delay 60 1; settle 0.2
  keys ctrl+c; settle 0.2
  expect "a word" "$(clipboard)" "copy"
  quit
}

case_gui_marks_highlight_note() {
  local x0 y0 x1 y1 my w text=()
  py words "$dir/words.pdf" 2 "first line to mark" "second line"
  session 1200 900 "$times" "$dir/words.pdf" || return
  until_title "words.pdf - page 1/2 - LeanPDF"; settle; picture plain; bar plain || { quit; return; }
  w=$(((x1 - x0 + 1) / 18))
  xdotool mousemove $((x0 + 8 * w)) "$my"; sleep 0.05; xdotool click --repeat 2 --delay 60 1; settle 0.2
  keys h; until_title "\* words.pdf - page 1/2 - LeanPDF"
  keys Escape; settle; picture lit
  # The pale bar under yellow, about four letters wide.
  [ "$(py count "$dir/lit.xwd" 204 238 152)" -gt 500 ] || fail "no highlight is seen"
  click 1000 48; settle                       # Add comment, in the middle of the view
  picture empty
  xdotool type --delay 30 "a note, typed"; settle 0.2; picture typed
  keys Return; settle 0.2
  # Saved in the marks: closed, and opened again with a double click on the icon, it has the same text, compared
  # as it is drawn.
  keys Escape; settle 0.6; picture closed
  read -r x0 y0 <<< "$(py icon "$dir/lit.xwd" "$dir/closed.xwd")"
  text=($((x0 + 30)) $((y0 + 20)) $((x0 + 300)) $((y0 + 60)))
  xdotool mousemove "$x0" "$y0"; sleep 0.05; xdotool click --repeat 2 --delay 60 1; settle; picture again
  [ "$(py differ "$dir/empty.xwd" "$dir/typed.xwd" "${text[@]}")" -gt 60 ] || fail "no text is seen in the note"
  [ "$(py differ "$dir/typed.xwd" "$dir/again.xwd" "${text[@]}")" -lt 40 ] || fail "the note opens again with another text"
  keys Escape Escape; settle 0.2
  keys ctrl+z ctrl+z ctrl+z; until_title "words.pdf - page 1/2 - LeanPDF"
  settle; picture undone
  expect "highlight after Undo" "$(py count "$dir/undone.xwd" 204 238 152)" 0
  quit
}

case_gui_marks_text_draw() {
  py words "$dir/words.pdf" 2 "a line" "second line"
  session 1200 900 "$times" "$dir/words.pdf" || return
  until_title "words.pdf - page 1/2 - LeanPDF"; settle
  click 1064 48; settle 0.2; click 916 121; settle 0.2; picture pen     # Draw; the second colour
  sweep 300 500 700 700; until_title "\* words.pdf - page 1/2 - LeanPDF"; settle; picture drawn
  # A line 450 pixels long, one point thick. Its edges are blended, so all that changed is counted.
  [ "$(py differ "$dir/pen.xwd" "$dir/drawn.xwd")" -gt 200 ] || fail "no stroke is seen"
  keys ctrl+z; until_title "words.pdf - page 1/2 - LeanPDF"
  click 1032 48; settle 0.2; click 400 600; settle 0.2                  # Add text
  xdotool type --delay 30 "typed"; settle 0.2; keys Escape
  until_title "\* words.pdf - page 1/2 - LeanPDF"
  keys ctrl+z; until_title "words.pdf - page 1/2 - LeanPDF"
  quit
}

case_gui_text_clipboard() {
  local x0 y0 x1 y1 my long
  py words "$dir/words.pdf" 12 "first line to copy" "second line"
  session 1200 900 "$times" "$dir/words.pdf" || return
  until_title "words.pdf - page 1/12 - LeanPDF"; settle; picture open; bar open || { quit; return; }
  # The find bar: from the viewer to the other program and back.
  keys ctrl+f; settle 0.2; xdotool type --delay 30 "second line"; settle 0.2
  keys ctrl+a ctrl+c; settle 0.2
  expect "copied from the find bar" "$(clipboard)" "second line"
  lend "über 5 €"; keys ctrl+x; settle 0.2
  expect "cut from the find bar" "$(clipboard)" "second line"
  lend "über 5 €"; keys ctrl+v; settle 0.2; keys Home ctrl+v; settle 0.2; picture find
  keys ctrl+a ctrl+c; settle 0.2
  expect "pasted twice" "$(clipboard)" "über 5 €über 5 €"
  lend "$(printf 'two\nlines')"; keys ctrl+a ctrl+v; settle 0.2; keys ctrl+a ctrl+c; settle 0.2
  expect "lines in the find bar" "$(clipboard)" "two lines"
  long="$(printf 'w%.0s' $(seq 5000))"
  lend "$long"; keys ctrl+a ctrl+v; settle; picture long; keys ctrl+a ctrl+c; settle 0.2
  expect "a long text in the find bar" "$(clipboard | wc -c)" 1000
  # The keyboard goes back to the pages: Ctrl+C is theirs again.
  keys Escape; settle; sweep $((x0 + 3)) "$my" $((x1 - 3)) "$my"; settle; keys ctrl+c; settle 0.2
  expect "copied from the page" "$(clipboard)" "first line to copy"
  # The page field.
  lend "7"; click 154 48; settle 0.2; keys ctrl+v; settle 0.2; keys Return
  until_title "words.pdf - page 7/12 - LeanPDF"
  # A note: with its lines.
  click 1000 48; settle; lend "$(printf 'one\ntwo')"; keys ctrl+v; settle 0.2; picture note
  keys ctrl+a ctrl+c; settle 0.2
  expect "copied from a note" "$(clipboard)" "$(printf 'one\ntwo')"
  keys Return Escape; until_title "\\* words.pdf - page 7/12 - LeanPDF"; settle
  # An added text.
  click 1032 48; settle 0.2; click 400 600; settle 0.2; lend "a pasted text"; keys ctrl+v; settle 0.2
  keys shift+Home ctrl+x; settle 0.2
  expect "cut from an added text" "$(clipboard)" "a pasted text"
  keys ctrl+v; settle 0.2; picture text; keys Escape; settle
  lend_off
  keys ctrl+z ctrl+z ctrl+z; until_title "words.pdf - page 7/12 - LeanPDF"
  quit
}

case_gui_text_altgr() {
  # Codes: Control 37, Shift 50, AltGr 108, Q 24, E 26, A 38, C 54.
  local names
  command -v setxkbmap > /dev/null || { fail "setxkbmap is missing"; return; }
  py words "$dir/words.pdf" 2 "first line" "second line"
  session 1200 900 "$times" "$dir/words.pdf" || return
  until_title "words.pdf - page 1/2 - LeanPDF"; settle
  for names in de de,ru; do
    setxkbmap "$names" || { fail "no layout $names"; quit; return; }
    group 0; settle 0.2
    press 37+41 37+38; settle 0.2                        # Control+F, Control+A: the find bar, over its old text
    press 24 108+24 108+26 50+26; settle 0.2
    picture "find-${names/,/-}"
    press 37+38 37+54; settle 0.2
    expect "$names, the find bar" "$(clipboard)" "q@€E"
    if [ "$names" = de,ru ]; then
      group 1; press 37+38 24 50+24; group 0; press 108+24; settle 0.2
      press 37+38 37+54; settle 0.2
      expect "$names, the second layout and back" "$(clipboard)" "йЙ@"
    fi
    press 9; settle
    click 1000 48; settle                                # Add comment
    press 108+24 108+26; settle 0.2; picture "note-${names/,/-}"
    press 37+38 37+54; settle 0.2
    expect "$names, a note" "$(clipboard)" "@€"
    press 9; settle; press 9; settle
  done
  setxkbmap us; settle 0.2
  quit
}

case_gui_tool_cursors() {
  local x0 y0 x1 y1 my start before after n m i
  py words "$dir/words.pdf" 2 "some words to point at" "> a link"
  export LEANPDF_VIEWER_GEOMETRY=1200x900
  : > "$dir/cursors.txt" && mv "$dir/cursors.txt" "$dir/cursors.old"
  server 1200 900 || return
  expect "the desktop" "$(py cursor "$dir/cursors.txt")" arrow
  start "$times" "--raw=$dir/raw.txt" "$dir/words.pdf" || return
  until_title "words.pdf - page 1/2 - LeanPDF"; settle 0.8; picture page
  bar page || return
  local line=$(((x1 - x0) * 2 / 22))             # 24 points; the first line is 22 letters of 12 points
  shape() { settle 0.15; expect "$1" "$(py cursor "$dir/cursors.txt")" "$2"; }
  xdotool mousemove $((x0 + 40)) "$my"; shape "over text" text
  xdotool mousemove $((x0 + 30)) $((my + line)); shape "over a link" hand
  xdotool mousemove $((x0 + 40)) $((my + 6 * line)); shape "over paper" arrow
  xdotool mousemove 600 20; shape "over the menus" arrow
  # A drag keeps the shape of its press.
  xdotool mousemove $((x0 + 40)) "$my" mousedown 1; settle 0.1
  xdotool mousemove $((x0 + 60)) $((my + 6 * line)); shape "a drag from text over paper" text
  xdotool mouseup 1; shape "after the drag" arrow
  keys Escape; settle
  click 1064 48; settle 0.2; xdotool mousemove $((x0 + 40)) $((my + 6 * line)); shape "Draw" crosshair
  click 1032 48; settle 0.2; xdotool mousemove $((x0 + 40)) $((my + 6 * line)); shape "Add text" text
  click 936 48; settle 0.2; xdotool mousemove $((x0 + 40)) $((my + 6 * line)); shape "Select text" arrow
  # The pages move under a pointer that rests.
  keys 0; settle 0.8; picture large; bar large || return
  xdotool mousemove $((x0 + 40)) "$my"; shape "text at 100 %" text
  xdotool click --repeat 3 --delay 30 5; settle; shape "the text has gone" arrow
  xdotool click --repeat 3 --delay 30 4; settle; shape "it is back" text
  # 300 moves over text, link and paper: no frame.
  settle 1; start="$(python3 -I -c 'import time; print(time.monotonic_ns())')"
  for i in $(seq 100); do
    xdotool mousemove $((x0 + 40 + i)) "$my" mousemove $((x0 + 30)) $((my + 32)) mousemove $((x0 + 40)) $((my + 160 + i))
  done
  settle 0.5
  keys ctrl+q; ended 0
  read -r before after n m <<< "$(py frames "$dir/raw.txt" "$start")"
  note "300 moves of the pointer: $m frames"
  if [ "$m" -gt 1 ]; then fail "moving the pointer draws frames"; fi
  expect "refused by the monitor" "$(sed -n 's/^refused by the monitor: //p' "$dir/run.out")" 0
}

case_gui_select_scroll() {
  local start before after n m lines=()
  for n in $(seq 25); do lines+=("line $n with words to select"); done
  py words "$dir/words.pdf" 6 "${lines[@]}"
  export geometry=1920x1080
  session 1920 1080 "$times" "--raw=$dir/raw.txt" "$dir/words.pdf" || return
  unset geometry
  until_title "words.pdf - page 1/6 - LeanPDF"; settle 1
  notches() {
    for _ in $(seq 6); do
      xdotool click --repeat 15 --delay 34 5; xdotool click --repeat 15 --delay 34 4
    done
  }
  click 1700 1000; notches; settle; picture plain
  start="$(python3 -I -c 'import time; print(time.monotonic_ns())')"
  keys ctrl+a; settle 1; picture selected
  [ "$(py differ "$dir/plain.xwd" "$dir/selected.xwd")" -gt 10000 ] || fail "nothing looks selected"
  notches
  quit
  read -r before after n m <<< "$(py frames "$dir/raw.txt" "$start")"
  note "median of a frame: $before us without a selection ($n frames), $after us with all of the text selected ($m)"
  if [ "$n" -lt 60 ] || [ "$m" -lt 60 ]; then fail "too few frames"; fi
  # Shared runners differ in speed by more than half (12.7 ms without a selection on one, 7.0 ms on another), and the
  # selection adds 29 to 36 % there. On a slow one its cost is judged beside the frames without it, not by the gate alone.
  if [ "$before" -gt 16700 ]; then fail "scrolling is over the gate of 16.7 ms"; fi
  if [ "$after" -gt 16700 ] && [ $((after * 10)) -gt $((before * 15)) ]; then
    fail "scrolling with a selection is over the gate of 16.7 ms, and more than half slower than without"
  fi
  note "p95 of all: $(sed -n 's/^frames, pages there: .* p95 \([0-9.]*\) .*/\1/p' "$dir/run.out") ms (the gate on a quiet machine: 16.7 ms; reported only)"
}

case_gui_view_speed() {
  local start before after n m
  py pdf "$dir/six.pdf" 6 612 792
  export geometry=1920x1080
  session 3840 2160 "$times" --scale=2 "--raw=$dir/raw.txt" "$dir/six.pdf" || return
  unset geometry
  until_title "six.pdf - page 1/6 - LeanPDF"; settle 1
  # Short ways to and fro: nothing is asked of the worker.
  notches() {
    for _ in $(seq 6); do
      xdotool click --repeat 15 --delay 34 5; xdotool click --repeat 15 --delay 34 4
    done
  }
  xdotool mousemove 1800 1000; notches; settle
  start="$(python3 -I -c 'import time; print(time.monotonic_ns())')"
  click 1800 1000; settle; notches
  quit
  # A ring around the clicked canvas, or anything else over the pages, would make lean-gtk draw all of the
  # canvas for every frame (SRC/DOC/gtk-shell-design.md, section 8): half as long again at this size.
  read -r before after n m <<< "$(py frames "$dir/raw.txt" "$start")"
  note "median of a frame at scale 2: $before us before the click ($n frames), $after us after it ($m)"
  if [ "$n" -lt 60 ] || [ "$m" -lt 60 ]; then fail "too few frames"; fi
  if [ "$after" -gt $((before * 5 / 4)) ]; then fail "scrolling is slower after a click on the page"; fi
  note "p95 of all: $(sed -n 's/^frames, pages there: .* p95 \([0-9.]*\) .*/\1/p' "$dir/run.out") ms (the gate on a quiet machine: 33 ms; reported only)"
}

# ---- Running them.
run_case() { # run_case NAME DISPLAY
  name="$1" fails=0 dir="$out/$1" xvfb="" viewer=""
  export DISPLAY=":$2"
  mkdir -p "$dir"; : > "$dir/run.out"
  "case_$(echo "$name" | tr '.-' '__')"
  if [ -n "$viewer" ]; then kill "$viewer" 2> /dev/null; wait "$viewer" 2> /dev/null; fi
  lend_off; server_off
  if [ "$fails" = 0 ]; then echo "ok    $name"; echo ok > "$dir/result"
  else echo "FAIL  $name ($fails)"; echo FAIL > "$dir/result"; fi
}

quiet=() last=()
for n in "${chosen[@]}"; do
  : > "$out/$n.txt"
  if [ "$n" = gui.view.speed ] || [ "$n" = gui.select.scroll ]; then last+=("$n"); else quiet+=("$n"); fi
done
pids=()
for k in $(seq 0 $((jobs - 1))); do
  ( i=0
    for n in ${quiet[@]+"${quiet[@]}"}; do
      if [ $((i % jobs)) = "$k" ]; then run_case "$n" $((base + k)) 2>&1 | tee "$out/$n.txt"; fi
      i=$((i + 1))
    done ) &
  pids+=($!)
done
wait "${pids[@]}"
for n in ${last[@]+"${last[@]}"}; do run_case "$n" "$base" 2>&1 | tee "$out/$n.txt"; done

passed=0 failed=()
for n in "${chosen[@]}"; do
  if grep -q "^ok    $n" "$out/$n.txt"; then passed=$((passed + 1)); else failed+=("$n"); fi
done
echo "gui-smoke: summary: $passed passed, ${#failed[@]} failed${failed[*]:+: ${failed[*]}}"
[ ${#failed[@]} = 0 ]
