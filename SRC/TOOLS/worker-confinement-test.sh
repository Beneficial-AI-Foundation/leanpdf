#!/usr/bin/env bash
# Platform test of the document worker's confinement (task 12.2b; SRC/DOC/safety.md §2.4).
# Run from the repo root.
#   SRC/TOOLS/worker-confinement-test.sh [--no-build]
#
# Builds `worker` and the test-only `worker-probe` (both default targets), then:
#   1. starts the production `worker` with a non-empty environment: it must refuse to serve
#      (exit status 3) and write nothing to stdout;
#   2. starts it the way the client does (empty environment, cwd /) with empty input: it must
#      confine itself and exit 0 at end of input;
#   3. runs `worker-probe --parent PDF` with LEANPDF_PROBE_TOKEN set: the parent listens on
#      127.0.0.1 and starts a confined child exactly like the client starts the worker
#      (`Worker.spawn`: empty environment, cwd /) plus an unconfined control child. The
#      confined child must be denied: reading /etc/hosts, re-reading a font file it read at
#      startup, creating a file in /tmp, listing /, connecting to the parent's port, seeing
#      LEANPDF_PROBE_TOKEN, spawning /bin/echo, and on Linux reading the parent's RLIMIT_CPU
#      with prlimit64 (EPERM; task 18.1, issue #41); and must still re-arm its CPU fence and
#      read its own limit (prlimit64 pid 0), run a thread and render page 1. The control child must be allowed all of them (the probes can detect access).
# Every probe line is printed. Rendering through the confined worker byte-for-byte against
# in-process rendering is the `worker` suite of `lake exe tests`; the same checks as here
# are the `worker-confinement` suite.
#
# Windows (task 20.4; Git Bash in the `windows` job of .github/workflows/windows.yml): the same
# three steps with `.exe` names. The probe's confined child is the worker's stage 2 (AppContainer
# SafePDF.Worker + job object); its file probes are the user file, a repository file and the
# user's temporary directory, an OS file (hosts) may be read (contained) or denied, it spawns cmd.exe and
# opens the parent process instead of prlimit64, and three weakened workers must refuse to
# serve (exit 4). See LeanPdf.Shell.Worker.Probe.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"   # SRC/TOOLS -> the repository root
cd "$repo"

build=1
case "${1:-}" in
  --no-build) build=0 ;;
  "") ;;
  *) echo "usage: $0 [--no-build]" >&2; exit 2 ;;
esac

if [ "$build" = 1 ]; then
  lake build worker worker-probe
fi

# Task 20.4: on Windows (Git Bash) the executables end in .exe.
win=0
case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) win=1 ;; esac
exe=""
[ "$win" = 1 ] && exe=".exe"
worker="$repo/.lake/build/bin/worker$exe"
probe="$repo/.lake/build/bin/worker-probe$exe"
pdf="$repo/SRC/TEST/golden/text/latin.pdf"
for f in "$worker" "$probe"; do
  [ -x "$f" ] || { echo "missing $f (run without --no-build)" >&2; exit 2; }
done

status=0
echo "== $(uname -s) $(uname -m)"

echo "== 1. production worker with a non-empty environment"
set +e
out="$(cd / && LEANPDF_PROBE_TOKEN=secret "$worker" </dev/null 2>/dev/null)"
code=$?
set -e
if [ "$code" = 3 ] && [ -z "$out" ]; then
  echo "refused: exit 3, no output (ok)"
else
  echo "FAIL: expected exit 3 and no output, got exit $code"
  status=1
fi

echo "== 2. production worker as the client starts it (empty environment, cwd /)"
set +e
err="$(cd / && env -i "$worker" </dev/null 2>&1 >/dev/null)"
code=$?
set -e
if [ "$code" = 0 ]; then
  echo "confined and served until end of input: exit 0 (ok)"
  [ -n "$err" ] && echo "stderr: $err"
elif [ "$win" = 1 ] && [ "$code" = 3 ]; then
  # Git Bash cannot start a Windows program with an empty environment: its runtime adds
  # variables such as SYSTEMROOT to every native child, so the worker refuses (exit 3). The
  # empty-environment start is the probe's confined child below and the `worker` suite.
  echo "skipped on Windows: Git Bash's env -i still passes variables (exit 3: $err)"
else
  echo "FAIL: exit $code: $err"
  status=1
fi

echo "== 3. probes (confined child and unconfined control)"
set +e
LEANPDF_PROBE_TOKEN="probe-token-$$" "$probe" --parent "$pdf"
code=$?
set -e
[ "$code" = 0 ] || { echo "FAIL: worker-probe exit $code"; status=1; }

if [ "$status" = 0 ]; then
  echo "worker-confinement-test: PASS"
else
  echo "worker-confinement-test: FAIL"
fi
exit $status
