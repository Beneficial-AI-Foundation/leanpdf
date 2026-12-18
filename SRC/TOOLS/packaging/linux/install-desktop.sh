#!/bin/sh
# Register this extracted copy for the current user, without relying on the desktop's PATH.
set -eu
here=$(dirname "$(readlink -f "$0")")
data=${XDG_DATA_HOME:-"$HOME/.local/share"}
case "$here" in
  *'
'*) echo "Cannot put a newline in a desktop entry path" >&2; exit 1 ;;
esac

# Exec has two levels of escaping (desktop string, then quoted argument).
# Double literal percent signs so they cannot become field codes like %f.
exe=$(printf '%s/leanpdf\n' "$here" | sed 's/[\\"$`]/\\&/g; s/\\/\\\\/g; s/%/%%/g')
apps=$data/applications
mkdir -p "$apps"
install -Dm644 "$here/leanpdf.png" "$data/icons/hicolor/512x512/apps/leanpdf.png"
tmp=$(mktemp "$apps/.leanpdf.XXXXXX")
trap 'rm -f "$tmp"' EXIT
while IFS= read -r line; do
  case "$line" in
    # GIO checks the executable before decoding %% escapes. Pass the launcher
    # as a script argument so even a directory containing % works.
    Exec=*) printf 'Exec=/bin/sh "%s" %%f\n' "$exe" ;;
    *) printf '%s\n' "$line" ;;
  esac
done < "$here/leanpdf.desktop" > "$tmp"
chmod 644 "$tmp"
mv -f "$tmp" "$apps/leanpdf.desktop"
if command -v update-desktop-database >/dev/null; then
  update-desktop-database "$apps"
fi
