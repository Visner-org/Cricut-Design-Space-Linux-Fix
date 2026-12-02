#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 visner
#
# Install the launcher and menu entry, register the cricut:// login handler,
# and remove the shortcuts the installer made through Wine (they crash with EBADF).
set -e
export WINEPREFIX="${WINEPREFIX:-$HOME/Games/cricut}"
BIN="$HOME/.local/bin"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
DESKTOP_DIR="$(xdg-user-dir DESKTOP 2>/dev/null || echo "$HOME/Desktop")"

mkdir -p "$BIN" "$APPS" "${XDG_CONFIG_HOME:-$HOME/.config}"
# Bake in the prefix (and the Wine folder, below) so a non-default WINEPREFIX keeps working from the
# menu. The values are written with printf %q, never pasted into sed or a double-quoted string, so
# a path with quotes, $ or backticks can't run anything when the launcher starts. A WINEPREFIX set
# by whoever starts the launcher still wins.
WINEPREFIX="$(realpath -m "$WINEPREFIX")"

# Wine that is only on PATH in this shell (WineHQ's packages unpacked into a folder, a custom
# build): the menu entry starts with the desktop's PATH and would run another Wine or none at all,
# so bake this Wine's folder into the launcher.
WINE_DIR="$(dirname "$(command -v wine || echo /usr/bin/wine)")"
BAKE_PATH=
case ":/usr/bin:/bin:/usr/local/bin:$HOME/.local/bin:" in
    *":$WINE_DIR:"*) ;;
    *) BAKE_PATH=1 ;;
esac

TMP="$(mktemp "$BIN/.cricut-design-space.XXXXXX")"
while IFS= read -r line || [ -n "$line" ]; do
    if [[ $line == 'export WINEPREFIX='* ]]; then
        [ -n "$BAKE_PATH" ] && printf 'export PATH=%q:"$PATH"\n' "$WINE_DIR"
        printf 'export WINEPREFIX=${WINEPREFIX:-%q} WINEDEBUG=-all WINEDLLOVERRIDES="winemenubuilder.exe=d"\n' "$WINEPREFIX"
    else
        printf '%s\n' "$line"
    fi
done < "$(dirname "$0")/cricut-design-space" > "$TMP"
chmod 755 "$TMP"
mv -f "$TMP" "$BIN/cricut-design-space"

# Wine exported from a distrobox (Bazzite and other immutable distros): run the whole
# launcher inside the box, so its log redirect gives Wine a real file, not a podman pipe (EBADF)
# Exec= in a .desktop file: a path with spaces needs double quotes (and none of " ` $ \ is allowed)
case "$BIN" in
    *[\"\`\$\\]*) echo "Can't make a menu entry for $BIN: it contains a quote, backtick, \$ or backslash" >&2; exit 1 ;;
    *" "*) EXEC="\"$BIN/cricut-design-space\" %u" ;;
    *) EXEC="$BIN/cricut-design-space %u" ;;
esac
WINE_BIN="$(command -v wine || true)"
if [ -n "$WINE_BIN" ] && head -n 20 "$WINE_BIN" | grep -aq '^# distrobox_binary'; then
    BOX="$(sed -n 's/^# name: //p' "$WINE_BIN" | head -n 1)"
    if [[ "$BOX" =~ ^[A-Za-z0-9._-]+$ ]]; then
        EXEC="distrobox enter $BOX -- $EXEC"
    else
        echo "Warning: couldn't read the distrobox name from $WINE_BIN; the menu entry starts the launcher outside the box" >&2
    fi
fi

cat > "$APPS/cricut-design-space.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Cricut Design Space
Comment=Cricut Design Space (Wine)
Exec=$EXEC
Icon=applications-graphics
Categories=Graphics;
MimeType=x-scheme-handler/cricut;
StartupWMClass=cricut design space.exe
DESKTOP

# Wine writes the installer's shortcuts a few seconds after it exits; wait so they aren't recreated after cleanup
for _ in $(seq 30); do pgrep -u "$(id -u)" -f winemenubuilder >/dev/null || break; sleep 1; done
rm -f "$DESKTOP_DIR/Cricut Design Space.desktop" "$DESKTOP_DIR/Cricut Design Space.lnk" \
      "$APPS/wine/Programs/Cricut Design Space.desktop"
# Wine's file associations for this prefix (.reg, .chm, .vbs, ...). Wine writes
# Exec=env "WINEPREFIX=<prefix>" ..., so match that exactly: not other prefixes that start the same.
for f in "$APPS"/wine-extension-*.desktop; do
    [ -f "$f" ] && grep -q -F "\"WINEPREFIX=$WINEPREFIX\"" "$f" && rm -f -- "$f"
done

update-desktop-database "$APPS" 2>/dev/null || true
xdg-mime default cricut-design-space.desktop x-scheme-handler/cricut
echo "Launcher installed: $BIN/cricut-design-space"
