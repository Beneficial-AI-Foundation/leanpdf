#!/usr/bin/env bash
# The assertions build (Plan.md §4 S1, §7; tasks 13.10 and 29.14). Run from anywhere:
#   SRC/TOOLS/asserts.sh [--work DIR] [--jobs N] [--corpus DIR] [--no-build] [--smoke] [--seed N]
#
# Lake compiles the C that Lean generates with -DNDEBUG, which removes every assert of lean.h,
# among them `assert(i < size)` behind each proof-carrying read a[i]'h. A compiler or runtime
# mistake that breaks a proof's assumption then goes unseen. lean.h has no such assert behind the
# writes a.set i v h, nor behind any FloatArray access; SRC/NATIVE/c/leanpdf_assert_generated.h adds
# them for this build (task 29.14a). This script builds `tests`, `fuzz`,
# `inspect`, `worker` (and `worker-probe`, `worker-fake`, `assert-rig`) from the same sources with
# those asserts live, and runs on that build:
#   rig      assert-rig (SRC/LEAN/TEST/Tests/AssertRig.lean) reads or writes out of range with a forged
#            proof, once for each kind of access, and must abort, with 64 `C` bytes on its stdin
#            left unread; its control must not. Then
#            SRC/TOOLS/assert-abort-test.sh --no-build: no object can ask on stdin.
#   suites   every suite of `tests`, the ones that measure time last and with nothing beside them.
#   fuzz     every target of SRC/TOOLS/fuzz.sh, smoke and long profile.
#   files    `inspect --view text` and `--view raster` on every PDF of SRC/TEST/adversarial, and on
#            every PDF directly in the corpus folder.
# Exit status 0 when everything passed and no assertion fired, 1 otherwise, 2 on a usage or setup
# error. The summary goes to stdout, DIR/summary.txt and, in CI, $GITHUB_STEP_SUMMARY; logs: DIR/logs.
#
#   --work DIR    the workspace (default .lake/asserts-ws); a path without spaces
#   --jobs N      compile jobs, and parts run side by side (default: the number of processors, but
#                 at most one per 3 GiB of memory)
#   --corpus DIR  the corpus folder (default SRC/TEST/corpus/files); skipped when it has no PDF
#   --no-build    use the workspace's last build; the sources are not copied again
#   --smoke       leave out the fuzzer's long profile (the summary says so)
#   --seed N      the fuzzer's seed, instead of the fixed ones of SRC/TOOLS/fuzz.sh
# Environment: LEANPDF_TIME_SCALE (default here 2, on Windows 3): the whole factor that the suites themselves
# apply to their time budgets; no budget is edited. Live asserts cost 6 % more processor time in
# the median and 22 % at most (measured 2026-12-24, 28 runs of `inspect`), so 2 is the next whole
# number above the cost. GitHub's Windows runner took up to 1.83 times as long as its Linux runner on
# one file of the adversarial suite (0.95 in the median; CI logs of 2026-12-24, 73 calls of 50 ms and
# more); with the 22 % that is 2.2, so 3.
# The scaling suite's ratio t(2n) <= 3 t(n) has no factor. The fuzzer measures processor time and how
# fast the machine and this build are, and adjusts its budgets itself (`machineFactor` in
# SRC/LEAN/TEST/Tests/Fuzz/Main.lean, task 29.16).
# A part that fails prints the lines of its log that say why, so that a CI log explains itself.
# FUZZ_LONG_SECONDS, FUZZ_LONG_TARGET_SECONDS: see SRC/TOOLS/fuzz.sh.
# ASSERTS_FILE_TIMEOUT (default 600), ASSERTS_PART_TIMEOUT (default 2400): seconds until a run of
# `inspect`, or any other part, is stopped and counted as failed.
#
# COVERED: the C generated for this package, jpeg2000 and jbig2, with the inline functions of
# lean.h compiled into it, and our own C (its asserts are live in every build).
# NOT COVERED: Lean's prebuilt runtime and libraries (Init, Std, GMP, libuv, the C library) stay
# release builds, and with them an access made there or through a closure (`arr.set` passed as a
# function). Reads of a String at a proved position (lean_string_get_byte_fast,
# lean_string_utf8_get_fast, lean_string_utf8_next_fast) have no assert. The viewers and the macOS
# app are not built.
#
# HOW. The workspace is a copy of the sources with a .lake of its own: Lake remembers -K options, so
# -Kasserts=1 must never run in the normal checkout, and the suites start .lake/build/bin/worker.
# lakefile.lean's option reaches this package only. The two decoder packages get the same flags
# through CCC_OVERRIDE_OPTIONS, which every clang reads, Lean's own on all platforms included. There
# -DLEANPDF_GENERATED_C takes the place of -DNDEBUG, which only generated C has: our own C must not
# get lean.h before its first line.
# Lake's traces do not see that variable, so the workspace's objects are removed when the flags
# or the header change, and the objects are checked after the build.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"   # SRC/TOOLS -> the repository root
work="$repo/.lake/asserts-ws" jobs="" corpus="$repo/SRC/TEST/corpus/files" build=1
profiles="long smoke" seed=""
usage() { echo "usage: $0 [--work DIR] [--jobs N] [--corpus DIR] [--no-build] [--smoke] [--seed N]" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --work) work="${2:?--work needs a directory}"; shift ;;
    --jobs) jobs="${2:?--jobs needs a number}"; shift ;;
    --corpus) corpus="${2:?--corpus needs a directory}"; shift ;;
    --no-build) build=0 ;;
    --smoke) profiles=smoke ;;
    --seed) seed="${2:?--seed needs a number}"; shift ;;
    -h|--help) sed -n '2,59p' "$0"; exit 0 ;;
    *) usage ;;
  esac
  shift
done
case "$jobs" in *[!0-9]*|0) usage ;; esac
case "$seed" in *[!0-9]*) usage ;; esac
t0=$SECONDS

# ------------------------------------------------------------------------------- workspace
marker=.asserts-workspace
if [ -d "$work" ] && [ -n "$(ls -A "$work")" ] && [ ! -e "$work/$marker" ]; then
  echo "asserts: $work exists and is not a workspace of this script" >&2; exit 2
fi
mkdir -p "$work"
work="$(cd "$work" && pwd)"
: > "$work/$marker"
if [ -d "$corpus" ]; then corpus="$(cd "$corpus" && pwd)"; fi
exe="" native="$work" py=python3 bash=bash scale=2
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    exe=.exe; native="$(cygpath -m "$work")"; corpus="$(cygpath -m "$corpus")"; scale=3
    # A Windows program that starts `bash` gets the one of System32 (WSL's), not this one.
    bash="$(cygpath -m "$(command -v bash)")"; case "$bash" in *.exe) ;; *) bash="$bash.exe" ;; esac
    # `python3` may be missing, or the stand-in that opens the Microsoft Store.
    python3 -I -c '' > /dev/null 2>&1 || py=python
    # Git Bash rewrites variables that look like lists of paths when it starts a Windows program.
    export MSYS2_ENV_CONV_EXCL="CCC_OVERRIDE_OPTIONS${MSYS2_ENV_CONV_EXCL:+;$MSYS2_ENV_CONV_EXCL}"
    ;;
esac
export LEANPDF_TIME_SCALE="${LEANPDF_TIME_SCALE:-$scale}"
case "$native" in *" "*) echo "asserts: the workspace path must have no spaces: $native" >&2; exit 2 ;; esac
logs="$work/logs"
rm -rf "$logs"
mkdir -p "$logs"
commit="$(git -C "$repo" rev-parse HEAD)"
[ -z "$(git -C "$repo" status --porcelain)" ] || commit="$commit with uncommitted changes"

if [ -z "$jobs" ]; then
  # Windows has no sysconf: assume the 12 GiB that allow 4 jobs.
  jobs="$("$py" -I -c 'import os
mem = os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES") if hasattr(os, "sysconf") else 12 << 30
print(max(1, min(os.cpu_count() or 1, mem // (3 << 30))))')"
  jobs="${jobs%$'\r'}"
fi

# ----------------------------------------------------------------------------------- build
targets=(tests fuzz inspect worker worker-probe worker-fake assert-rig)
bin="$work/.lake/build/bin"
if [ "$build" = 1 ]; then
  echo "== asserts: copying the sources to $work"
  rm -rf "$work/SRC"
  (cd "$repo" && git ls-files -z -co --exclude-standard \
    | while IFS= read -r -d '' f; do [ ! -e "$f" ] || printf '%s\0' "$f"; done \
    | tar --null -T - -cf -) | tar -xf - -C "$work"
  # The pinned decoders, from the normal checkout if it has them (no download); not their builds.
  for p in "$repo"/.lake/packages/*/; do
    p="$(basename "$p")"
    [ -d "$repo/.lake/packages/$p/.git" ] && [ ! -d "$work/.lake/packages/$p" ] || continue
    mkdir -p "$work/.lake/packages/$p"
    (cd "$repo/.lake/packages/$p" && tar --exclude ./.lake -cf - .) | tar -xf - -C "$work/.lake/packages/$p"
  done
  header="$native/SRC/NATIVE/c/leanpdf_assert_generated.h"
  # `#` keeps clang from printing each edit.
  flags="# s/^-DNDEBUG\$/-DLEANPDF_GENERATED_C/ +-include +$header"
  key="$flags $(cat "$work/SRC/NATIVE/c/leanpdf_assert.h" "$header" | git hash-object --stdin)"
  if [ "$(cat "$work/.asserts-flags" 2>/dev/null || true)" != "$key" ]; then
    find "$work/.lake" -type f \( -name '*.c.o' -o -name '*.c.o.*' \) -exec rm -f {} + 2>/dev/null || true
    printf '%s\n' "$key" > "$work/.asserts-flags"
  fi
  if [ -n "$exe" ]; then
    seen="$(CCC_OVERRIDE_OPTIONS="$flags" "$py" -I -c 'import os; print(os.environ["CCC_OVERRIDE_OPTIONS"])' | tr -d '\r')"
    if [ "$seen" != "$flags" ]; then
      echo "asserts: the compiler flags do not reach a Windows program as they are, so no assert would be live" >&2
      printf '  sent: %s\n  seen: %s\n' "$flags" "$seen" >&2
      exit 2
    fi
  fi
  echo "== asserts: building ${targets[*]} ($jobs jobs; log $logs/build.log)"
  if ! (cd "$work" && CCC_OVERRIDE_OPTIONS="$flags" LAKE_ARTIFACT_CACHE=false LEAN_NUM_THREADS="$jobs" \
        lake -R -Kasserts=1 build "${targets[@]}") > "$logs/build.log" 2>&1; then
    tail -40 "$logs/build.log"
    echo "asserts: the build failed" >&2
    exit 1
  fi
fi
t_build=$((SECONDS - t0))
for t in "${targets[@]}"; do
  [ -x "$bin/$t$exe" ] || { echo "asserts: $bin/$t$exe is missing (run without --no-build)" >&2; exit 2; }
done

# ----------------------------------------------------------------------- everything on it
# bash 3.2 has no `wait -n` and macOS no `timeout`, so the parts are run from Python.
cd "$work"
status=0
# -X utf8: on Windows a pipe has the ANSI code page, which cannot hold every line of a log.
"$py" -I -X utf8 - "$native" "$corpus" "$jobs" "$exe" "$commit" "$t_build" "$bash" "$profiles" "$seed" <<'PY' || status=$?
import concurrent.futures, glob, os, re, signal, subprocess, sys, threading, time

work, corpus, jobs, exe, commit, t_build, bash, profiles, seed = sys.argv[1:10]
profiles = profiles.split()
jobs = int(jobs)
BIN = os.path.join(work, ".lake", "build", "bin")
LOGS = os.path.join(work, "logs")
FILE_TIMEOUT = int(os.environ.get("ASSERTS_FILE_TIMEOUT", "600"))
PART_TIMEOUT = int(os.environ.get("ASSERTS_PART_TIMEOUT", "2400"))
FIRED = b"ASSERTION VIOLATION"  # leanpdf_assert.h and the runtime's own handler
posix = os.name == "posix"
summary, failed, fired = [], [], []
lock = threading.Lock()


def program(name):
    return os.path.join(BIN, name + exe)


def fail(what):
    with lock:
        failed.append(what)
        print("FAIL: " + what, flush=True)


def ending(rc):
    if rc is None:
        return "timeout"
    if rc < 0:
        try:
            return "signal " + signal.Signals(-rc).name
        except ValueError:
            return "signal %d" % -rc
    return "exit %d" % rc if rc < 1 << 16 else "exit 0x%08X" % rc  # Windows: NTSTATUS


TELLING = re.compile(rb"FAIL|replay with|CRASH|VIOLATION|PANIC|uncaught|[Ee]rror:|Sanitizer")


def excerpt(text, most=30):
    """The lines of a failed part's output that say why: the telling ones, or else the last ones."""
    lines = text.splitlines()
    told = list(dict.fromkeys(x for x in lines if TELLING.search(x)))
    if len(told) > most:
        told = told[:most] + [b"... and %d more such lines" % (len(told) - most)]
    return "".join("    | %s\n" % x[:600].decode("utf-8", "replace") for x in told or lines[-15:])


def run(name, cmd, timeout=PART_TIMEOUT, env=None, ok=(0,), expect_fire=False):
    """Runs cmd in the workspace with its output in logs/NAME.log; returns (exit code, output)."""
    log = os.path.join(LOGS, re.sub(r"[^\w.+-]", "_", name) + ".log")
    e = dict(os.environ, **(env or {}))
    with open(log, "wb") as out:
        p = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT,
                             cwd=work, env=e, start_new_session=posix)
        try:
            rc = p.wait(timeout)
        except subprocess.TimeoutExpired:
            if posix:
                os.killpg(p.pid, signal.SIGKILL)
            else:  # and what it started
                subprocess.run(["taskkill", "/F", "/T", "/PID", str(p.pid)], stdin=subprocess.DEVNULL,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                p.kill()
            p.wait()
            rc = None
    with open(log, "rb") as f:
        text = f.read()
    if not expect_fire:
        if FIRED in text:
            with lock:
                fired.append(name)
            at = text.index(FIRED)
            fail("%s: an assertion fired: %s" % (
                name, " | ".join(text[at:at + 300].decode("utf-8", "replace").splitlines()[:4])))
        if rc not in ok:
            fail("%s: %s (%s)" % (name, ending(rc), log))
            with lock:
                print(excerpt(text), end="", flush=True)
    return rc, text


# ---- the objects: live asserts in all three packages, and by the lakefile option in ours
def objects():
    # Accessors with an assert in lean.h; a module that calls one must have the failure path.
    uses = re.compile(rb"\blean_(ctor_get|array_[fu]get(_borrowed)?|byte_array_[fu]get)\(")
    # Those with an assert in leanpdf_assert_generated.h. Its mark is in every object compiled with it;
    # the asserts themselves need not be: the compiler drops one that a comparison just before it proves.
    writes = re.compile(rb"\blean_(array_[fu](set|swap)|byte_array_[fu]set|float_array_[fu][gs]et)\(")
    counts = []
    wcounts = []
    pkgs = [("leanpdf", ".lake/build/ir")] + [
        (p, ".lake/packages/%s/.lake/build/ir" % p) for p in ("jpeg2000", "jbig2")]
    for pkg, d in pkgs:
        need = live = wneed = wlive = 0
        for root, _, files in os.walk(os.path.join(work, d)):
            for f in files:
                if not re.search(r"\.c\.o(\.export|\.noexport)?$", f):
                    continue
                with open(os.path.join(root, f[:f.rindex(".c.o") + 2]), "rb") as h:
                    source = h.read()
                with open(os.path.join(root, f), "rb") as h:
                    code = h.read()
                if writes.search(source):
                    wneed += 1
                    if b"leanpdf_assert_generated: writes are asserted" in code:
                        wlive += 1
                    else:
                        fail("objects: %s was not compiled with the asserts for its writes" % os.path.join(d, f))
                if not uses.search(source):
                    continue
                need += 1
                if b"leanpdf_assert_fail" in code:
                    live += 1
                else:
                    fail("objects: %s has no live assert" % os.path.join(d, f))
                if pkg == "leanpdf":
                    with open(os.path.join(root, f + ".trace"), "rb") as h:
                        if b"-UNDEBUG" not in h.read():
                            fail("objects: %s was not built with -Kasserts=1" % f)
        if not need or not wneed:
            fail("objects: none found for " + pkg)
        counts.append("%s %d of %d" % (pkg, live, need))
        wcounts.append("%s %d of %d" % (pkg, wlive, wneed))
    summary.append("objects      : with live asserts, of those that call an asserting accessor: "
                   + ", ".join(counts))
    summary.append("               of those that write by a proof or use a FloatArray: " + ", ".join(wcounts))


# ---- the rig: an out-of-range access must abort
READS = ("array", "bytes")  # asserted by lean.h; the others by leanpdf_assert_generated.h
WRITES = ("array-set", "array-uset", "array-swap", "array-uswap", "bytes-set", "bytes-uset",
          "floats-get", "floats-uget", "floats-set", "floats-uset")


def rig():
    rc, text = run("rig-control", [program("assert-rig"), "control"], 60)
    good = rc == 0 and b"control ok" in text
    for mode in READS + WRITES:
        cmd = [program("assert-rig"), mode]
        if posix:
            log = os.path.join(LOGS, "rig-%s-stderr.log" % mode)
            cmd = ["python3", "-I", "SRC/TOOLS/assert-stdin-check.py", "--expect", "abort",
                   "--log", log, "--"] + cmd
            rc, text = run("rig-" + mode, cmd, 90, expect_fire=True)
            aborted = rc == 0
            with open(log, "rb") as f:
                said = f.read()
        else:  # abort() of the Windows C runtime: a fast-fail exception (UCRT), or status 3
            rc, text = run("rig-" + mode, cmd, 90, expect_fire=True)
            aborted = rc is not None and rc & 0xFFFFFFFF in (3, 0xC0000409) and FIRED in text
            said = text
        if mode in WRITES and b"leanpdf_assert_generated.h" not in said:
            aborted = False
        print("rig %s: %s" % (mode, text.decode("utf-8", "replace").strip()), flush=True)
        if not aborted:
            good = False
            fail("rig: the out-of-range access of mode `%s` did not abort at its assert (%s): this build "
                 "lacks live asserts, and the rest proves nothing" % (mode, ending(rc)))
    summary.append("rig          : " + ("control passes; all %d kinds of out-of-range access abort" % len(READS + WRITES) if good
                                        else "FAILED"))
    rc, text = run("assert-abort-test", [bash, "SRC/TOOLS/assert-abort-test.sh", "--no-build"], 300,
                   expect_fire=True)
    if rc != 0:
        fail("assert-abort-test.sh: " + ending(rc))
        print(excerpt(text), end="", flush=True)
    line = re.search(rb"\d+ objects, \d+ referencing lean_notify_assert", text)
    summary.append("no prompt    : %s; assert-abort-test.sh %s" % (
        line.group().decode() if line else "?", "PASS" if rc == 0 else "FAIL"))


# ---- the suites
# These measure time or run against a deadline: after everything else, one at a time.
TIMED = ("adversarial", "scaling", "raster-clip", "worker", "worker-confinement", "worker-stop",
         "uri-shown", "prev-cycle-budget", "dct")
with open("SRC/LEAN/TEST/Tests/Main.lean", encoding="utf-8") as f:
    SUITES = re.findall(r'\{ name := "([^"]+)", run :=', f.read())
verdicts = {}


def suites(name, chosen):
    env = {"LEANPDF_TEST_SKIP": ",".join(s for s in SUITES if s not in chosen)}
    _, text = run(name, [program("tests")], env=env)
    for v, s in re.findall(rb"^\[(PASS|FAIL)\] (\S+)", text, re.M):
        verdicts[s.decode()] = v.decode()


# ---- the fuzzer
iters = {"smoke": 0, "long": 0}


def fuzz_targets():
    """The target names, from the fuzzer's usage text."""
    p = subprocess.run([program("fuzz"), "--help"], cwd=work, stdin=subprocess.DEVNULL,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    m = re.search(r"targets: ([\w, -]+)", p.stdout.decode("utf-8", "replace"))
    return [t.strip() for t in m.group(1).split(",")] if m else []


def fuzz(profile, target):
    # fuzz.sh holds the profiles; its `lake build` goes to a stand-in that does nothing, because
    # several Lake processes cannot build in one workspace.
    env = {"PATH": os.path.join(work, "shim") + os.pathsep + os.environ["PATH"]}
    rc, text = run("fuzz-%s-%s" % (profile, target),
                  [bash, "SRC/TOOLS/fuzz.sh", profile, "--target", target]
                  + (["--seed", seed] if seed else []), env=env)
    m = re.search(rb"^fuzz: summary: targets=1 iters=(\d+) failures=0 ", text, re.M)
    if m:
        with lock:
            iters[profile] += int(m.group(1))
    elif rc == 0:
        fail("fuzz %s %s: no summary line without failures" % (profile, target))


# ---- files through the inspector: 0 is opened, 1 is rejected or a page failed
results = {}


def inspect(kind, path, view):
    rel = os.path.relpath(path, corpus if kind == "corpus" else "SRC/TEST/adversarial")
    rc, text = run("%s-%s-%s" % (kind, view, rel), [program("inspect"), "--view", view, path],
                   FILE_TIMEOUT, ok=(0, 1))
    with lock:
        r = results.setdefault(kind, {})
        r[rc] = r.get(rc, 0) + 1


os.makedirs("shim", exist_ok=True)
with open("shim/lake", "w", newline="\n") as f:
    f.write("#!/bin/sh\nexit 0\n")
os.chmod("shim/lake", 0o755)

t0 = time.time()
objects()
rig()
if failed:
    sys.exit("asserts: this build cannot catch a failed assertion; nothing else was run")

free = [s for s in SUITES if s not in TIMED]
shards = max(1, min(jobs, 6))
targets = fuzz_targets()
if not targets or not free:
    fail("no fuzz targets or no suites found")
adversarial = sorted(glob.glob("SRC/TEST/adversarial/**/*.pdf", recursive=True))
corpus_files = sorted(glob.glob(os.path.join(glob.escape(corpus), "*.pdf")))
if not adversarial:
    fail("no adversarial files found")
# The long parts first.
parts = [(fuzz, "long", t) for t in targets if "long" in profiles]
parts += [(suites, "suites-%d" % (i + 1), free[i::shards]) for i in range(shards)]
parts += [(inspect, "corpus", f, "raster") for f in corpus_files]
parts += [(inspect, "adversarial", f, v) for f in adversarial for v in ("raster", "text")]
parts += [(inspect, "corpus", f, "text") for f in corpus_files]
parts += [(fuzz, "smoke", t) for t in targets]
print("== asserts: %d parts, %d side by side, then the timed suites" % (len(parts), jobs), flush=True)
with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
    for done in concurrent.futures.as_completed([pool.submit(*p) for p in parts]):
        done.result()
t1 = time.time()
print("== asserts: %d s; now the timed suites alone" % (t1 - t0), flush=True)
suites("suites-timed", TIMED)
t2 = time.time()

missing = [s for s in SUITES if s not in verdicts]
if missing:
    fail("suites without a verdict: " + ", ".join(missing))
bad = [s for s in SUITES if verdicts.get(s) == "FAIL"]
summary.append("suites       : %d of %d passed (LEANPDF_TIME_SCALE=%s)%s" % (
    sum(v == "PASS" for v in verdicts.values()), len(SUITES), os.environ["LEANPDF_TIME_SCALE"],
    "; failed: " + ", ".join(bad) if bad else ""))
for p in ("smoke", "long"):
    summary.append("fuzz %-8s: %d targets, %d iterations%s" % (
        p, len(targets), iters[p], ", seed " + seed if seed else "") if p in profiles
        else "fuzz %-8s: left out (--smoke)" % p)
for kind, files in (("adversarial", adversarial), ("corpus", corpus_files)):
    if files:
        r = results.get(kind, {})
        if not r.get(0):
            fail("%s: not one file opened" % kind)
        other = {ending(k): n for k, n in r.items() if k not in (0, 1)}
        summary.append("%-13s: %d files, text and raster: %d runs exit 0, %d exit 1, others: %s" % (
            kind, len(files), r.get(0, 0), r.get(1, 0), other or "none"))
    else:
        summary.append("%-13s: skipped, no PDF in %s" % (kind, corpus))

lines = ["Assertions build (SRC/TOOLS/asserts.sh)", "commit       : " + commit] + summary + [
    "not covered  : Lean's prebuilt runtime and libraries; String reads at a proved position",
    "time         : build %s s, side by side %d s, timed suites %d s (%d jobs)" % (
        t_build, t1 - t0, t2 - t1, jobs),
    "assertions   : %d parts with a failed assertion%s" % (
        len(fired), ": " + ", ".join(fired) if fired else ""),
    "result       : " + ("FAIL (%d)" % len(failed) if failed else "PASS")]
print("\n" + "\n".join(lines))
with open("summary.txt", "w", encoding="utf-8") as f:
    f.write("\n".join(lines + ["FAIL: " + x for x in failed]) + "\n")
if os.environ.get("GITHUB_STEP_SUMMARY"):
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
        f.write("```\n" + "\n".join(lines + ["FAIL: " + x for x in failed]) + "\n```\n")
sys.exit(1 if failed else 0)
PY
exit "$status"
