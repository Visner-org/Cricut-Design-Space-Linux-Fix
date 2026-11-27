#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 visner
#
# Download the current full Design Space installer for Windows from Cricut's
# update server and check its SHA-512 hash. Usage: download-installer.sh [folder]
# Prints only the installer's path on stdout (for INSTALLER="$(...)"); messages go to stderr.
set -e
DEST="${1:-$PWD}"
BASE="https://software.cricut.com/prod/win32-x64"
MANIFEST="$(curl -fsSL "$BASE/latest.json")"
read -r FILE HASH < <(python3 -c 'import json,sys; m=json.loads(sys.argv[1]); print(m["latestInstallFile"], m["latestUpdateFileHash"] if m["latestUpdateFile"]==m["latestInstallFile"] else "")' "$MANIFEST")
[[ "$FILE" =~ ^CricutDesignSpace-Install-v[0-9A-Za-z._-]+\.exe$ && "$FILE" != *..* ]] \
    || { echo "Unexpected file name in manifest: $FILE" >&2; exit 1; }

check() { echo "$HASH  $1" | sha512sum -c --quiet - 2>/dev/null; }

mkdir -p "$DEST"
if [ -n "$HASH" ] && [ -f "$DEST/$FILE" ] && check "$DEST/$FILE"; then
    echo "Already downloaded, SHA-512 OK" >&2
    echo "$DEST/$FILE"
    exit 0
fi
# Download to .part (resumable) and only give it its real name once it checks out
echo "Downloading $FILE" >&2
curl -fL --progress-bar -C - -o "$DEST/$FILE.part" "$BASE/$FILE"
if [ -n "$HASH" ]; then
    check "$DEST/$FILE.part" || { rm -f "$DEST/$FILE.part"; echo "SHA-512 mismatch: deleted the download, run this again" >&2; exit 1; }
    echo "SHA-512 OK" >&2
else
    echo "No hash in the manifest for this file; skipped the check" >&2
fi
mv -f "$DEST/$FILE.part" "$DEST/$FILE"
echo "$DEST/$FILE"
