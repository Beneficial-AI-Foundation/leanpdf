#!/usr/bin/env bash
# Issue #15. Run inside a disposable clean container from the source-build job.
set -euo pipefail

# Check a loaded page, not the temporary title shown before the worker replies.
if [[ ${1-} == check-window ]]; then
    unset LD_LIBRARY_PATH
    .lake/build/bin/viewer SRC/TEST/fixtures-write/classic.pdf &
    pid=$!
    trap 'kill "$pid" 2>/dev/null || true' EXIT
    for ((i=0; i<300; i++)); do
        kill -0 "$pid"
        windows=$(xwininfo -root -tree)
        if grep -F 'classic.pdf - page 1/2 - LeanPDF' <<<"$windows"; then exit 0; fi
        sleep 0.1
    done
    echo "$windows" >&2
    exit 1
fi

case "${1-}" in
    ubuntu)
        # Read package names as data. Never execute Markdown as a shell command.
        line=$(sed -n '/^<!-- linux-source-packages -->$/{n;n;p;}' README.md)
        prefix='sudo apt-get install -y --no-install-recommends '
        [[ $line == "$prefix"* ]]
        read -ra packages <<<"${line#"$prefix"}"
        (( ${#packages[@]} ))
        for pkg in "${packages[@]}"; do [[ $pkg =~ ^[a-z0-9][a-z0-9.+-]+$ ]]; done
        export DEBIAN_FRONTEND=noninteractive
        apt-get update
        apt-get install -y --no-install-recommends "${packages[@]}"
        ;;
    arch)
        pacman -Syu --noconfirm --needed git curl gcc make python pkgconf libx11 libxft zlib
        ;;
    *) exit 2 ;;
esac

curl -fsSL "https://raw.githubusercontent.com/leanprover/elan/${ELAN_INIT_REF}/elan-init.sh" -o /tmp/elan-init.sh
sh /tmp/elan-init.sh -y --default-toolchain none
export PATH="$HOME/.elan/bin:$PATH"

SRC/TOOLS/build-tcltk.sh "$HOME/.local/leanpdf-tk"
export PKG_CONFIG_PATH="$HOME/.local/leanpdf-tk/lib/pkgconfig"
[[ $(pkg-config --modversion tk) == 9.0.4 ]]
if [[ $1 == arch ]]; then
    lake build viewer worker
    exit 0
fi

# README build order with the private Tk already visible.
lake build
lake build tests fuzz
lake exe tests | tee /tmp/tests.log
[[ $(grep -c '^\[PASS\]' /tmp/tests.log) -ge 55 ]]
lake build viewer worker
xvfb-run -a "$0" check-window

expect_failure() {
    if "$@" >/tmp/expected.log 2>&1; then
        echo "Unexpected success: $*" >&2
        exit 1
    fi
    cat /tmp/expected.log
    if grep -Ei 'undefined (symbol|reference)|ld.lld: error' /tmp/expected.log; then exit 1; fi
}

# Hide the prefix to simulate a first build without Tk, then expose it again.
env -u PKG_CONFIG_PATH lake -R build
expect_failure lake build viewer worker
grep -F 'lake -R build viewer worker' /tmp/expected.log
lake -R build viewer worker

# Only the old system package is visible. Ubuntu can suffix its pkg-config file.
unset PKG_CONFIG_PATH
apt-get install -y --no-install-recommends tk8.6-dev
if ! pkg-config --exists tk; then
    mkdir /tmp/old-tk
    ln -s "$(pkg-config --variable=pcfiledir tk8.6)/tk8.6.pc" /tmp/old-tk/tk.pc
    export PKG_CONFIG_PATH=/tmp/old-tk
fi
[[ $(pkg-config --modversion tk) == 8.6.* ]]
expect_failure lake -R build viewer
grep -F 'Tk 9.0 is required' /tmp/expected.log | grep -F 'SRC/TOOLS/build-tcltk.sh'
