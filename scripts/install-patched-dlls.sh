#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 visner
#
# Install patched propsys + windows.devices.enumeration for Design Space's device helpers, and
# patched gdiplus for its printer helper. Nothing else in the prefix uses them.
# Re-run after a Design Space update (it replaces the plugin folders) or a Wine update.
set -e
export WINEPREFIX="${WINEPREFIX:-$HOME/Games/cricut}" WINEDEBUG=-all
P="$WINEPREFIX/drive_c/users/$USER/AppData/Local/Programs/Cricut Design Space/resources/plugins"
W="$WINEPREFIX/drive_c/windows"
OUT="$WINEPREFIX/patched-dlls"

# With a Wine build folder, or the unpacked prebuilt DLLs from a release (x86/ and x64/ folders):
# save fresh copies in the prefix. Without either: reuse the saved copies.
if [ -n "$1" ]; then
    mkdir -p "$OUT/x86" "$OUT/x64"
    for dll in propsys windows.devices.enumeration gdiplus; do
        if [ -f "$1/x86/$dll.dll" ]; then
            cp "$1/x86/$dll.dll" "$OUT/x86/"
            cp "$1/x64/$dll.dll" "$OUT/x64/"
        else
            cp "$1/dlls/$dll/i386-windows/$dll.dll"   "$OUT/x86/"
            cp "$1/dlls/$dll/x86_64-windows/$dll.dll" "$OUT/x64/"
        fi
    done
    # setupapi is only patched on Wine 11.18 and later. Drop an older copy if this set has none.
    rm -f "$OUT/x86/setupapi.dll" "$OUT/x64/setupapi.dll"
    if [ -f "$1/x86/setupapi.dll" ] && [ -f "$1/x64/setupapi.dll" ]; then
        cp "$1/x86/setupapi.dll" "$OUT/x86/"
        cp "$1/x64/setupapi.dll" "$OUT/x64/"
    elif [ -f "$1/dlls/setupapi/i386-windows/setupapi.dll" ] && [ -f "$1/dlls/setupapi/x86_64-windows/setupapi.dll" ]; then
        cp "$1/dlls/setupapi/i386-windows/setupapi.dll"   "$OUT/x86/"
        cp "$1/dlls/setupapi/x86_64-windows/setupapi.dll" "$OUT/x64/"
    fi
fi
[ -f "$OUT/x86/propsys.dll" ] || { echo "No patched DLLs yet: pass the build folder"; exit 1; }
[ -f "$OUT/x86/gdiplus.dll" ] || { echo "No patched gdiplus yet: rebuild with the current patch and pass the build folder"; exit 1; }
# Check all six before changing anything, so a missing one can't leave the prefix half patched
for arch in x86 x64; do
    for dll in propsys windows.devices.enumeration gdiplus; do
        [ -f "$OUT/$arch/$dll.dll" ] || { echo "Missing $arch/$dll.dll: pass the full build folder again"; exit 1; }
    done
done
[ -d "$P" ] || { echo "Design Space isn't installed in $WINEPREFIX"; exit 1; }

# Stop this prefix's Wine (closes Design Space): DLLs it has loaded stay in use until then
echo "Closing Design Space and Wine for $WINEPREFIX"
wineserver -k 2>/dev/null || true
wineserver -w 2>/dev/null || true

# Blank Wine's builtin marker so the loader uses these copies instead of the stock builtins
for f in "$OUT"/x86/*.dll "$OUT"/x64/*.dll; do
    python3 - "$f" <<'PY'
import sys
p = sys.argv[1]; b = bytearray(open(p, 'rb').read())
if b[0x40:0x50] == b"Wine builtin DLL":
    b[0x40:0x50] = b"Patched for CDS "; open(p, 'wb').write(b)
PY
done

# propsys: Wine 11.17 loads it from the helper's own folder (CricutDevice.exe is 32-bit,
# CricutDeviceIO.exe 64-bit); Wine 11.21 loads it from the system folder, so it goes in both places.
# A Design Space update can rename or drop a helper folder: skip it with a warning, don't stop halfway.
for pair in "device-common:x86" "device-common-next:x86" "cricut-device-io:x64"; do
    dir=${pair%%:*}; arch=${pair##*:}
    if [ -d "$P/$dir" ]; then
        cp --remove-destination "$OUT/$arch/propsys.dll" "$P/$dir/"
    else
        echo "Warning: no plugins/$dir in this Design Space version; skipped it"
    fi
done

# propsys: see above. windows.devices.enumeration: WinRT loads it by full system path.
# gdiplus: a Wine "known DLL", always loaded from the system folder, so a copy next to the helper is ignored.
for pair in "syswow64:x86" "system32:x64"; do
    dir=${pair%%:*}; arch=${pair##*:}
    for dll in propsys windows.devices.enumeration gdiplus; do
        if [ -f "$W/$dir/$dll.dll" ] && [ ! -f "$W/$dir/$dll.dll.orig" ]; then
            cp "$W/$dir/$dll.dll" "$W/$dir/$dll.dll.orig"
        fi
        cp --remove-destination "$OUT/$arch/$dll.dll" "$W/$dir/"
    done
done

# Prefer these copies for the helpers only; everything else keeps Wine's builtins
for exe in CricutDevice.exe CricutDeviceIO.exe; do
    for dll in propsys windows.devices.enumeration; do
        wine reg add "HKCU\\Software\\Wine\\AppDefaults\\$exe\\DllOverrides" /v "$dll" /d native,builtin /f >/dev/null
    done
done

# setupapi (Wine 11.18 and later): keeps the cutter's serial uppercase, as the Cricut account has it
if [ -f "$OUT/x86/setupapi.dll" ] && [ -f "$OUT/x64/setupapi.dll" ]; then
    for pair in "syswow64:x86" "system32:x64"; do
        dir=${pair%%:*}; arch=${pair##*:}
        if [ -f "$W/$dir/setupapi.dll" ] && [ ! -f "$W/$dir/setupapi.dll.orig" ]; then
            cp "$W/$dir/setupapi.dll" "$W/$dir/setupapi.dll.orig"
        fi
        cp --remove-destination "$OUT/$arch/setupapi.dll" "$W/$dir/"
    done
    for exe in CricutDevice.exe CricutDeviceIO.exe; do
        wine reg add "HKCU\\Software\\Wine\\AppDefaults\\$exe\\DllOverrides" /v setupapi /d native,builtin /f >/dev/null
    done
else
    # An earlier run may have installed one built for another Wine version: put the original back
    for dir in syswow64 system32; do
        if [ -f "$W/$dir/setupapi.dll.orig" ]; then mv -f "$W/$dir/setupapi.dll.orig" "$W/$dir/setupapi.dll"; fi
    done
    for exe in CricutDevice.exe CricutDeviceIO.exe; do
        wine reg delete "HKCU\\Software\\Wine\\AppDefaults\\$exe\\DllOverrides" /v setupapi /f >/dev/null 2>&1 || true
    done
    echo "Note: no patched setupapi here. Wine 11.18 and later may need it (README, Step 4)"
fi
wine reg add "HKCU\\Software\\Wine\\AppDefaults\\CricutSystemPrinter.exe\\DllOverrides" /v gdiplus /d native,builtin /f >/dev/null
echo "Patched DLLs installed."
