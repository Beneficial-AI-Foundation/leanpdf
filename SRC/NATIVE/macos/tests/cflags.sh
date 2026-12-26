# Sourced (not run) by SRC/NATIVE/macos/build.sh and SRC/NATIVE/macos/tests/run_*.sh (Phase 29,
# task 29.3; from the old branch's task 13.11): the extra compile flags of the C API glue
# (SRC/NATIVE/macos/leanpdf_*.c) and of the C test programs.
#
#   harden   stack canaries, _FORTIFY_SOURCE=2 (needs -O1 or more; -U first since the compiler
#            may predefine it) and format-string warnings. The same list as `hardenFlags` in
#            lakefile.lean.
# shellcheck shell=bash
harden=(-fstack-protector-strong -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=2 -Wformat -Wformat-security)
