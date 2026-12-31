#!/usr/bin/env bash
# Planted-violation fixtures for the capability scan (task 17.3b; Plan.md section 6 "Phase 17").
# Run from the repo root:  SRC/TOOLS/capscan-fixtures/run.sh [-q]
#   -q  print each scan's output only when its verdict is unexpected (used by check-hygiene.sh)
#
# Compiles the fixture modules under SRC/LEAN/TOOLS/capscan-fixtures/CapscanFixture/ (they import only
# Init/Std, a few seconds) into a temporary directory with `lean -o`, then runs the real scan
# (SRC/LEAN/TOOLS/capscan.lean: environment import, graph extraction, check) on them as executables of a
# fixture project whose interpreter is CapscanFixture.Run, and checks each verdict:
#   clean     main reaches files/clock only through Run; refs and tasks  -> pass
#   bad-fs    IO.FS.readFile in a partial def outside Run                 -> fail
#   bad-net   Std.Async.TCP socket + an own @[extern] outside Run          -> fail
#   bad-init  IO.getEnv in an `initialize` not reachable from main         -> fail
#   clean-dep main calls clean code of the fixture dependency CapscanDep     -> pass
#   bad-dep   main calls CapscanDep.idct, a pure-typed @[extern] (task 22.6) -> fail
#   bad-dep-init  CapscanDep.Boot's `initialize` reads IO.getEnv (task 22.6) -> fail
#   bad-csimp   main calls a harmless function that a @[csimp] lemma replaces by one that
#               reads the environment (task 29.13a)                      -> fail
#   bad-local-csimp  the same by a `local` one, seen in the compiled code -> fail
#   bad-implemented-by  @[implemented_by] on the second function of a recursive pair -> fail
#   bad-fs with its module allowlisted                                     -> pass
#   clean with a stale allowlist entry                                     -> fail
# and for the lean-gtk viewer (task 30.8), with a stand-in for the package (LeanGtk*, same folder):
#   gtk-clean    a lean-gtk viewer that uses a clean toolkit module       -> pass
#   gtk-in-tk    the same program as an ordinary executable (D30 (5))     -> fail
#   gtk-unused   an ordinary executable that only imports such a module   -> fail
#   gtk-driver   Run calls lean-gtk's transport: an @[extern] and a file read in it (D30 (2)) -> fail
#   gtk-umbrella, gtk-sound  an import of LeanGtk, of LeanGtk.Audio.Mix (D30 (5), (6)) -> fail
#   gtk-fast     a local @[csimp] in lean-gtk: to a clean function passes, to one that reads the
#                environment fails; in our own module it fails as in any executable
#   gtk-peer     Run's own @[extern] with the type of lean-gtk's          -> pass
#   gtk-bad-peer a missing borrow mark; a C symbol lean-gtk does not have -> fail
# and the C-API policy check (task 18.4) on a fixture library (FfiLib: fx_zoom pure, fx_open
# reads a file through Run: fs, fs.query) with policies written below:
#   ffi-clean    every export within its policy line                       -> pass
#   ffi-planted  FfiPlanted's fx_view_toolbar (policy: none) reaches IO.getEnv
#                through the FFI-reachable helper module FfiUtil            -> fail
#   ffi-nopolicy an export with no policy line                             -> fail
#   ffi-pair     FfiPair's fx_count calls the C symbol fx_open, which is a Lean function that
#                reads a file; its line names the @[extern] only (task 29.13a) -> fail
#   ffi-stale    a policy class no longer reached / a line for a gone export -> fail
# Exit 0 when every case gives the expected verdict.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../../.." && pwd)"
fxdir="$repo/SRC/LEAN/TOOLS/capscan-fixtures"   # the fixture modules (task 19.2a: Lean under SRC/LEAN)
cd "$repo"
quiet=0
if [ "${1:-}" = "-q" ]; then quiet=1; fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# The entries of LEAN_PATH: on Windows `;` is between them, and Lean does not know Git Bash's `/tmp`.
sep=:
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) sep=';'; tmp="$(cygpath -m "$tmp")" ;; esac

lp="$(lake env printenv LEAN_PATH)"
export LEAN_PATH="$tmp$sep$lp"
mkdir -p "$tmp/CapscanFixture/Run" "$tmp/CapscanDep" "$tmp/LeanGtk/Audio" "$tmp/LeanGtk/Driver"
# the fixture dependency (task 22.6) first: it is not a project module and not in the toolchain
for m in Idct Boot; do
  lean -R "$fxdir" -o "$tmp/CapscanDep/$m.olean" "$fxdir/CapscanDep/$m.lean"
done
for m in Run Clean BadFs BadNet BadInit FfiLib FfiUtil FfiPlanted CleanDep BadDep BadDepInit \
    BadCsimp BadLocalCsimp BadImplementedBy FfiPair BadModuleCsimp BadModuleInit; do
  lean -R "$fxdir" -o "$tmp/CapscanFixture/$m.olean" "$fxdir/CapscanFixture/$m.lean"
done
# the stand-in for lean-gtk; $tmp comes first, so it is used even when the real one is built
for m in LeanGtk/View LeanGtk/Audio/Mix LeanGtk/Driver/Posix LeanGtk/Fast LeanGtk CapscanFixture/Run/Gtk \
    CapscanFixture/Run/Peer CapscanFixture/Run/BadPeer CapscanFixture/GtkClean \
    CapscanFixture/GtkUnused CapscanFixture/BadGtkDriver CapscanFixture/BadGtkUmbrella \
    CapscanFixture/BadGtkSound CapscanFixture/GtkFast CapscanFixture/BadGtkFast; do
  lean -R "$fxdir" -o "$tmp/$m.olean" "$fxdir/$m.lean"
done

common=(--project CapscanFixture --run CapscanFixture.Run --olean-dir "$tmp")
status=0
# expect NAME EXPECTED-EXIT ARGS...   (with want=TEXT before it, the output must contain TEXT)
expect() {
  local text="${want:-}" name="$1" want="$2"; shift 2
  local got=0
  out="$(lean --run SRC/LEAN/TOOLS/capscan.lean "${common[@]}" "$@" 2>&1)" || got=$?
  if ! grep -qF -- "$text" <<<"$out"; then got="$got without [$text]"; fi
  if [ "$quiet" = 0 ] || [ "$got" != "$want" ]; then printf '%s\n' "$out" | sed 's/^/    /'; fi
  if [ "$got" = "$want" ]; then
    echo "[ok] $name: exit $got as expected"
  else
    echo "[FAIL] $name: exit $got, expected $want"
    status=1
  fi
}

expect "clean fixture passes"             0 --exe clean=CapscanFixture.Clean
expect "planted IO.FS.readFile fails"     1 --exe bad-fs=CapscanFixture.BadFs
expect "planted TCP + @[extern] fails"    1 --exe bad-net=CapscanFixture.BadNet
expect "planted initialize getEnv fails"  1 --exe bad-init=CapscanFixture.BadInit
expect "clean dependency use passes"      0 --exe clean-dep=CapscanFixture.CleanDep
expect "planted dependency pure @[extern] fails" 1 --exe bad-dep=CapscanFixture.BadDep
expect "planted dependency initialize getEnv fails" 1 --exe bad-dep-init=CapscanFixture.BadDepInit
want="CapscanFixture.BadCsimp.noisy → IO.getEnv" \
  expect "planted getEnv behind @[csimp] fails" 1 --exe bad-csimp=CapscanFixture.BadCsimp
want="CapscanFixture.BadLocalCsimp.run → CapscanFixture.BadLocalCsimp.noisy (compiled code calls it" \
  expect "planted getEnv behind a local @[csimp] fails" 1 --exe bad-local-csimp=CapscanFixture.BadLocalCsimp
# the same two in files that start with `module`, whose compiled code is in an .ir file
want="CapscanFixture.BadModuleCsimp.run → _private.CapscanFixture.BadModuleCsimp.0.CapscanFixture.BadModuleCsimp.noisy (compiled code calls it" \
  expect "planted getEnv behind a local @[csimp] in a module file fails" 1 \
  --exe bad-module-csimp=CapscanFixture.BadModuleCsimp
want="IO.getEnv" \
  expect "planted initialize getEnv in a module file fails" 1 --exe bad-module-init=CapscanFixture.BadModuleInit
want="CapscanFixture.BadImplementedBy.noisy → IO.getEnv" \
  expect "planted getEnv behind @[implemented_by] in a recursive pair fails" 1 \
  --exe bad-implemented-by=CapscanFixture.BadImplementedBy
expect "allowlisted planted module passes" 0 --exe bad-fs=CapscanFixture.BadFs \
  --allow CapscanFixture.BadFs
expect "stale allowlist entry fails"      1 --exe clean=CapscanFixture.Clean \
  --allow CapscanFixture.BadFs
# the lean-gtk viewer
expect "gtk-clean: a lean-gtk viewer passes" 0 --gtk-exe gtk-clean=CapscanFixture.GtkClean
want="[MODULE] gtk-in-tk imports LeanGtk.View: a lean-gtk module in an executable that is not" \
  expect "gtk-in-tk: lean-gtk in another executable fails" 1 --exe gtk-in-tk=CapscanFixture.GtkClean
want="[MODULE] gtk-unused imports LeanGtk.View: a lean-gtk module in an executable that is not" \
  expect "gtk-unused: an unused import of lean-gtk fails" 1 --exe gtk-unused=CapscanFixture.GtkUnused
want="LeanGtk.Driver.Posix.connect → _private.LeanGtk.Driver.Posix.0.LeanGtk.Driver.Posix.openFd (@[extern])" \
  expect "gtk-driver: an @[extern] inside lean-gtk fails" 1 --gtk-exe gtk-driver=CapscanFixture.BadGtkDriver
want="LeanGtk.Driver.Posix.cookie → IO.FS.readBinFile" \
  expect "gtk-driver: a file read inside lean-gtk fails" 1 --gtk-exe gtk-driver=CapscanFixture.BadGtkDriver
want="[MODULE] gtk-umbrella imports LeanGtk: the umbrella of lean-gtk" \
  expect "gtk-umbrella: the umbrella fails" 1 --gtk-exe gtk-umbrella=CapscanFixture.BadGtkUmbrella
want="[MODULE] gtk-sound imports LeanGtk.Audio.Mix: a sound module of lean-gtk" \
  expect "gtk-sound: a sound module fails" 1 --gtk-exe gtk-sound=CapscanFixture.BadGtkSound
want="1 calls seen only in the compiled code of lean-gtk" \
  expect "gtk-fast: a clean local @[csimp] in lean-gtk passes" 0 --gtk-exe gtk-fast=CapscanFixture.GtkFast
want="LeanGtk.Fast.noisy → IO.getEnv" \
  expect "gtk-fast: getEnv behind a local @[csimp] in lean-gtk fails" 1 \
  --gtk-exe gtk-fast=CapscanFixture.BadGtkFast
want="CapscanFixture.BadLocalCsimp.run → CapscanFixture.BadLocalCsimp.noisy (compiled code calls it" \
  expect "gtk-fast: a local @[csimp] of our own in a lean-gtk viewer fails" 1 \
  --gtk-exe gtk-fast=CapscanFixture.BadLocalCsimp
want="1 @[extern]s compared with [LeanGtk.Driver.Posix], 0 faults" \
  expect "gtk-peer: the same type passes" 0 --extern-peers CapscanFixture.Run.Peer=LeanGtk.Driver.Posix
want="openSocket: the type for lgtk_connect is not that of LeanGtk.Driver.Posix.openFd" \
  expect "gtk-bad-peer: a missing borrow mark fails" 1 \
  --extern-peers CapscanFixture.Run.BadPeer=LeanGtk.Driver.Posix
want="gone: no @[extern] for lgtk_gone" \
  expect "gtk-bad-peer: an unknown C symbol fails" 1 \
  --extern-peers CapscanFixture.Run.BadPeer=LeanGtk.Driver.Posix
# C-API policies (one SYMBOL CLASS... line per export, `-` for none, `[init:fx]` for initialisers)
printf '%s\n' 'fx_zoom -' 'fx_open fs fs.query' '[init:fx] -' > "$tmp/pol-lib"
cp "$tmp/pol-lib" "$tmp/pol-planted"; echo 'fx_view_toolbar -' >> "$tmp/pol-planted"
printf '%s\n' 'fx_open fs fs.query' '[init:fx] -' > "$tmp/pol-nozoom"
printf '%s\n' 'fx_zoom clock' 'fx_open fs fs.query' '[init:fx] -' > "$tmp/pol-staleclass"
cp "$tmp/pol-lib" "$tmp/pol-gone"; echo 'fx_gone -' >> "$tmp/pol-gone"
lib=(--ffi fx=CapscanFixture.FfiLib)
expect "ffi-clean: exports within policy pass"      0 "${lib[@]}" --policy "$tmp/pol-lib"
expect "ffi-planted: getEnv in FFI-reachable module fails" 1 --ffi fx=CapscanFixture.FfiPlanted \
  --policy "$tmp/pol-planted"
cp "$tmp/pol-lib" "$tmp/pol-pair"; echo 'fx_count extern:CapscanFixture.FfiPair.openC' >> "$tmp/pol-pair"
want="fx_count: reaches fs (via" \
  expect "ffi-pair: file read behind an @[extern]/@[export] pair fails" 1 --ffi fx=CapscanFixture.FfiPair \
  --policy "$tmp/pol-pair"
expect "ffi-nopolicy: export without a line fails"  1 "${lib[@]}" --policy "$tmp/pol-nozoom"
expect "ffi-stale: class no longer reached fails"   1 "${lib[@]}" --policy "$tmp/pol-staleclass"
expect "ffi-stale: line for a gone export fails"    1 "${lib[@]}" --policy "$tmp/pol-gone"
if [ "$status" = 0 ]; then echo "capscan fixtures: all as expected"; else echo "capscan fixtures: FAILED"; fi
exit $status
