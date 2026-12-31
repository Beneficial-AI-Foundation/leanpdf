#!/bin/sh
# Adds this extracted copy of the LeanPDF preview to the application menu of the current user. The names are its
# own (leanpdf-gtk): the entry of LeanPDF itself stays, and no file type is taken. README.txt says how to remove it.
set -eu
here=$(dirname "$(readlink -f "$0")")
data=${XDG_DATA_HOME:-"$HOME/.local/share"}
case "$here" in
  *'
'*) echo "Cannot put a newline in a desktop entry path" >&2; exit 1 ;;
esac

# Two levels of escaping (desktop string, then quoted argument), and % doubled, as in LeanPDF's own
# installer. The launcher is an argument of sh because GIO looks for the program before it reads %%.
exe=$(printf '%s/leanpdf-gtk\n' "$here" | sed 's/[\\"$`]/\\&/g; s/\\/\\\\/g; s/%/%%/g')
entry=$(while IFS= read -r line; do
  case "$line" in
    Exec=*) printf 'Exec=/bin/sh "%s" %%f\n' "$exe" ;;
    *) printf '%s\n' "$line" ;;
  esac
done < "$here/leanpdf-gtk.desktop")

apps=$data/applications
icons=$data/icons/hicolor/512x512/apps
mkdir -p "$apps" "$icons"
cp "$here/leanpdf-gtk.png" "$icons/leanpdf-gtk.png"
# In one step, so that the desktop never reads half an entry.
printf '%s\n' "$entry" > "$apps/.leanpdf-gtk.new"
mv -f "$apps/.leanpdf-gtk.new" "$apps/leanpdf-gtk.desktop"
echo "Added: $apps/leanpdf-gtk.desktop"
echo "       $icons/leanpdf-gtk.png"
