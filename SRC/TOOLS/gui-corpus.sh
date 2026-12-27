#!/usr/bin/env bash
# The lean-gtk viewer on the corpus (task 30.15; SRC/DOC/viewer-corpus.md, "The lean-gtk viewer").
# Run from anywhere; needs a build with the option gtk:
#
#   lake -R -Kgtk=true build && lake build viewer-gtk-test worker inspect
#   SRC/TOOLS/gui-corpus.sh [--jobs N] [--json OUT] [--out DIR] [--corpus DIR] [--timeout SEC]
#                         [--no-session] [--no-corpus] [--no-again] [FILE.pdf ...]
#
# 1. Corpus pass: every PDF (default: DIR/*.pdf, DIR = SRC/TEST/corpus/files) is opened in a window of
#    1600x1000 on an X server of its own and gone through with Go > Next page. The program is the viewer
#    with its real host, monitor and worker; viewer-gtk-test --drive gives the steps
#    (SRC/LEAN/CODE/LeanPdf/Shell/Gui/Test/Corpus.lean says what it records). N files at a time (default 3).
# 2. What was slow is measured again, one file at a time, and these numbers count: every file with a page
#    over 300 ms (--no-again leaves this out).
# 3. Sessions on three papers: open, an entry of the outline, Back, search a word, select the hit with a double
#    click, copy it (Ctrl+C from xdotool; another program reads the clipboard), highlight it, a note about it,
#    undo both, make both again, save, open the file again with the chooser, the last page, zoom in, close, quit. A
#    session works on a copy in --out; `inspect` then reads the saved file. Needs xdotool and wish.
# The thresholds are those of SRC/DOC/viewer-corpus.md. The exit status is 0 if they hold.
# The logs stay in --out (default .lake/build/gui-corpus). GUI_DISPLAY is the first display number (140).
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../.."
jobs=3 json="" out=.lake/build/gui-corpus corpus=SRC/TEST/corpus/files limit=300 session=1 pass=1 again=1
base="${GUI_DISPLAY:-140}"
files=()
while [ $# -gt 0 ]; do
  case "$1" in
    --jobs) jobs="$2"; shift ;;
    --json) json="$2"; shift ;;
    --out) out="$2"; shift ;;
    --corpus) corpus="$2"; shift ;;
    --timeout) limit="$2"; shift ;;
    --no-session) session=0 ;;
    --no-corpus) pass=0 ;;
    --no-again) again=0 ;;
    -h|--help) sed -n '2,23p' "$0"; exit 0 ;;
    -*) echo "gui-corpus: unknown option $1" >&2; exit 2 ;;
    *) files+=("$1") ;;
  esac
  shift
done
exe=.lake/build/bin/viewer-gtk-test
[ -x "$exe" ] && [ -x .lake/build/bin/worker ] && [ -x .lake/build/bin/inspect ] \
  || { echo "gui-corpus: $exe, worker or inspect is not built (lake -R -Kgtk=true build; lake build viewer-gtk-test worker inspect)" >&2; exit 2; }
for p in Xvfb $([ "$session" = 0 ] || echo xdotool wish); do
  command -v "$p" >/dev/null || { echo "gui-corpus: $p is missing" >&2; exit 2; }
done
if [ ${#files[@]} -eq 0 ]; then
  for f in "$corpus"/*.pdf; do if [ -f "$f" ]; then files+=("$f"); fi; done
fi
if [ "$pass" = 1 ] && [ ${#files[@]} -eq 0 ]; then
  echo "gui-corpus: no PDF in $corpus (SRC/DOC/corpus.md says how to fetch them)" >&2; exit 2
fi
mkdir -p "$out"
export LEANPDF_VIEWER_GEOMETRY=1600x1000 LEANPDF_VIEWER_VIEW=continuous

# copying DISPLAY OUT PID: the part of the step "copy" that needs the user. Presses Ctrl+C until something is
# on the clipboard (without a selection the viewer does nothing), writes what another program reads there into
# OUT, and presses Escape: then nothing is selected any more and the session goes on.
copying() {
  local clip=""
  : > "$2"
  printf '%s\n' 'wm withdraw .' 'if {[catch {clipboard get -type UTF8_STRING} t]} {exit 1}' \
    'puts -nonewline $t' 'exit' > "$2.tcl"
  while kill -0 "$3" 2> /dev/null; do
    DISPLAY=":$1" xdotool key ctrl+c 2> /dev/null || true
    # lean-gtk does not answer a request that comes while the clipboard is being claimed again.
    sleep 0.3
    if clip="$(DISPLAY=":$1" timeout 5 wish "$2.tcl" 2> /dev/null)"; then
      printf '%s' "$clip" > "$2"
      DISPLAY=":$1" xdotool key Escape
      return 0
    fi
  done
}

# one DISPLAY LOG FILE [ARG...]: one run with an X server of its own. LOG.code gets the exit code
# (124: the time was over), LOG.err what was printed.
one() {
  local display="$1" log="$2" file="$3" xvfb viewer code=0; shift 3
  : > "$log"
  Xvfb ":$display" -screen 0 1600x1000x24 -nolisten tcp > /dev/null 2>&1 &
  xvfb=$!
  for _ in $(seq 100); do [ -S "/tmp/.X11-unix/X$display" ] && break; sleep 0.05; done
  DISPLAY=":$display" timeout --kill-after=5 "$limit" "$exe" "--drive=$log" "$@" "$file" \
    > "$log.err" 2>&1 < /dev/null & viewer=$!
  if [ $# -gt 0 ]; then copying "$display" "$log.clip" "$viewer"; fi
  wait "$viewer" || code=$?
  echo "$code" > "$log.code"
  kill "$xvfb" 2> /dev/null || true
  wait "$xvfb" 2> /dev/null || true
}

# many N SUFFIX FILE...: the files in N lines at the same time.
many() {
  local n="$1" suffix="$2" k pids=(); shift 2
  for k in $(seq 0 $((n - 1))); do
    ( i=0
      for f in "$@"; do
        if [ $((i % n)) = "$k" ]; then one $((base + k)) "$out/$(basename "$f" .pdf).$suffix" "$f"; fi
        i=$((i + 1))
      done ) &
    pids+=($!)
  done
  wait "${pids[@]}"
}

names=() slow=()
if [ "$pass" = 1 ]; then
  many "$jobs" log "${files[@]}"
  for f in "${files[@]}"; do
    n="$(basename "$f" .pdf)"; names+=("$n"); : > "$out/$n.alone"
    if awk -F'\t' '($1 == "render" && $3 > 300) || ($1 == "page" && $4 > 300) { s = 1 } END { exit !s }' "$out/$n.log"
    then slow+=("$f"); fi
  done
  if [ "$again" = 1 ] && [ ${#slow[@]} -gt 0 ]; then
    echo "gui-corpus: ${#slow[@]} files again, one at a time"
    many 1 alone "${slow[@]}"
  fi
fi
sessions=()
if [ "$session" = 1 ]; then
  for s in "arxiv-2201.11903|8 Conclusions|arithmetic" "www.ntsb.gov-AIR2201|Conclusion|airplane" \
      "arxiv-2303.08774|Risks & mitigations|benchmark"; do
    n="${s%%|*}"; sessions+=("$n")
    if [ -f "$corpus/$n.pdf" ]; then
      # Never the file of the corpus: the session writes.
      cp -f "$corpus/$n.pdf" "$out/$n.pdf"; chmod u+w "$out/$n.pdf"
      one "$base" "$out/$n.session" "$out/$n.pdf" "--session=${s#*|}"
      # The saved file: what was there, unchanged, and behind it the marks; and it opens without repair.
      { cmp -s -n "$(stat -c %s "$corpus/$n.pdf")" "$corpus/$n.pdf" "$out/$n.pdf" && echo prefix
        .lake/build/bin/inspect "$out/$n.pdf" | grep -E '^open: +strict' | tr -s ' '
        .lake/build/bin/inspect "$out/$n.pdf" objects | grep -c 'NM (leanpdf-mark-'
      } > "$out/$n.saved" 2>&1 || true
    else : > "$out/$n.session"; echo missing > "$out/$n.session.code"; fi
  done
fi

python3 -I - "$out" "$json" "${#sessions[@]}" ${sessions[@]+"${sessions[@]}"} ${names[@]+"${names[@]}"} <<'PY'
import json, os, statistics, sys
out, dest, k = sys.argv[1], sys.argv[2], int(sys.argv[3])
sessions, names = sys.argv[4:4 + k], sys.argv[4 + k:]

STEPS = ("outline back search select copy search-again select-again highlight note undo "
         "search-more select-more mark note-more save reopen last zoom close").split()

def records(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return [l.rstrip("\n").split("\t") for l in f if l.strip()]

def p95(xs):
    xs = sorted(xs)
    return xs[(len(xs) * 95 + 99) // 100 - 1] if xs else 0.0

def read(path):
    r = {"pages": 0, "open_ms": None, "shown": {}, "render": {}, "wait": {}, "steps": [], "failed": None,
         "turn_ms": None, "long": 0, "viewer_mib": 0, "worker_mib": 0, "refused": None}
    for rec in records(path):
        if rec[0] == "opened": r["pages"], r["open_ms"] = int(rec[1]), float(rec[2])
        elif rec[0] == "failed": r["failed"] = " ".join(rec[1:])
        elif rec[0] == "page": r["shown"][int(rec[1])] = rec[2]; r["wait"][int(rec[1])] = float(rec[3])
        elif rec[0] == "render": r["render"][int(rec[1])] = float(rec[2])
        elif rec[0] == "step": r["steps"].append(rec[1:])
        elif rec[0] == "turn": r["turn_ms"] = float(rec[1])
        elif rec[0] == "long": r["long"] = int(rec[1])
        elif rec[0] == "memory": r["viewer_mib"], r["worker_mib"] = int(rec[1]) / 1024, int(rec[2]) / 1024
        elif rec[0] == "refused": r["refused"] = int(rec[1])
    with open(path + ".code") as f: r["code"] = f.read().strip()
    with open(path + ".err", encoding="utf-8", errors="replace") as f: r["printed"] = f.read().strip()[:500]
    return r

files, times, waits = {}, [], []
for n in names:
    alone = os.path.join(out, n + ".alone")
    r = read(os.path.join(out, n + ".log"))
    if os.path.getsize(alone):
        a = read(alone)
        # The numbers of the run alone count, but no fault of the first run is forgotten.
        for key in ("refused", "long"): a[key] = max(a[key] or 0, r[key] or 0)
        if a["code"] == "0": a["code"] = r["code"]
        r = dict(a, alone=True)
    files[n] = r
    times += r["render"].values(); waits += r["wait"].values()

bad = []
if names:
    print(f"{'file':<28}{'pages':>6}{'shown':>6}{'open':>8}{'median':>8}{'p95':>8}{'max':>8}{'turn':>7}{'viewer':>8}{'worker':>8}")
for n, r in files.items():
    ts = list(r["render"].values()) or [0.0]
    shown = sum(1 for s in r["shown"].values() if s in ("ok", "partly"))
    print(f"{n:<28}{r['pages']:>6}{shown:>6}{r['open_ms'] or 0:>8.0f}{statistics.median(ts):>8.0f}{p95(ts):>8.0f}"
          f"{max(ts):>8.0f}{r['turn_ms'] or 0:>7.0f}{r['viewer_mib']:>8.0f}{r['worker_mib']:>8.0f}")
    why = []
    if r["failed"] or not r["pages"]: why.append("not opened: " + str(r["failed"]))
    if shown < r["pages"]: why.append(f"{r['pages'] - shown} pages not shown")
    partly = [p for p, s in r["shown"].items() if s == "partly"]
    if partly: why.append(f"pages drawn partly: {partly}")
    if r["code"] != "0": why.append("exit code " + r["code"])
    if r["printed"]: why.append("printed: " + r["printed"])
    if why: bad.append((n, why))
for n, why in bad: print(f"gui-corpus: {n}: " + "; ".join(why))

every = list(files.values())
runs, held, passed = [], {}, 0
for n in sessions:
    code = open(os.path.join(out, n + ".session.code")).read().strip()
    if code == "missing":
        print(f"session {n}: the file is missing"); continue
    r = held[n] = read(os.path.join(out, n + ".session")); runs.append(r)
    with open(os.path.join(out, n + ".session.clip"), encoding="utf-8") as f: r["copied"] = f.read()
    # What was selected, as the log has it, is what the other program found on the clipboard.
    chosen = next((s[2].split(', "', 1)[1][:-1] for s in r["steps"] if s[0] == "select" and ', "' in s[2]), None)
    copied = bool(r["copied"]) and " ".join(r["copied"].split()) == " ".join((chosen or "").split())
    # The text of the find bar begins with the word in quotes.
    word = next((s[2].split(', "', 1)[1].split('"')[0] for s in r["steps"] if s[0] == "search" and ', "' in s[2]), None)
    copied = copied and word is not None and word.lower() in r["copied"].lower()
    with open(os.path.join(out, n + ".saved")) as f: saved = f.read().split("\n")[:3]
    r["saved"] = saved
    good = [s[0] for s in r["steps"]] == STEPS and saved == ["prefix", "open: strict", "2"] and all(s[1] == "ok" for s in r["steps"]) and copied and r["code"] == "0"
    passed += good
    print(f"session {n}: {'passed' if good else 'FAILED'}, opened with {r['pages']} pages in {r['open_ms'] or 0:.0f} ms")
    for s in r["steps"]: print("  " + "  ".join(s))
    print(f"  the clipboard, read by another program: {r['copied']!r}{'' if copied else ' (NOT what was selected)'}")
    print(f"  the saved file, read by inspect: {', '.join(saved)} marks of ours, expected prefix, open: strict, 2")

both = every + runs
over = [t for t in times if t > 500]
mib = max((max(r["viewer_mib"], r["worker_mib"]) for r in both), default=0)
result = {
    "all_open": all(r["pages"] and not r["failed"] for r in every),
    "all_pages": all(sum(s in ("ok", "partly") for s in r["shown"].values()) == r["pages"] for r in every),
    "no_crash": all(r["code"] == "0" for r in both),
    "no_hang": all(r["long"] == 0 for r in both) and max(times + waits, default=0) <= 5000,
    "p95_500_ms": p95(times) <= 500,
    "memory_1_gib": mib <= 1024,
    "zero_refusals": all(r["refused"] == 0 for r in both),
    "sessions": passed == len(sessions)}
if names:
    print(f"files {sum(1 for r in every if r['pages'])}/{len(every)}, pages "
          f"{sum(sum(s in ('ok', 'partly') for s in r['shown'].values()) for r in every)}/{sum(r['pages'] for r in every)}")
    print(f"page asked for to there: median {statistics.median(times or [0]):.0f}, p95 {p95(times):.0f}, max {max(times or [0]):.0f} ms; "
          f"over 500 ms: {len(over)}, over 1 s: {sum(t > 1000 for t in times)}")
    print(f"Next page to complete view: median {statistics.median(waits or [0]):.0f}, p95 {p95(waits):.0f}, max {max(waits or [0]):.0f} ms")
    opens = [r["open_ms"] for r in every if r["open_ms"] is not None] or [0]
    print(f"start to first view: median {statistics.median(opens):.0f}, max {max(opens):.0f} ms; "
          f"longest turn of the window: {max(r['turn_ms'] or 0 for r in every):.0f} ms")
    print(f"peak memory: viewer {max(r['viewer_mib'] for r in every):.0f}, worker {max(r['worker_mib'] for r in every):.0f} MiB")
print("gui-corpus: thresholds: " + ", ".join(f"{k} {'yes' if v else 'NO'}" for k, v in result.items()))
if dest:
    with open(dest, "w", encoding="utf-8") as f:
        json.dump({"files": files, "sessions": held, "thresholds": result}, f, indent=1)
ok = all(result.values())
print(f"gui-corpus: summary: {'the thresholds hold' if ok else 'the thresholds do NOT hold'}")
sys.exit(0 if ok else 1)
PY
