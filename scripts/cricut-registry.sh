#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 visner
#
# Register the Cricut as a USB serial device (COM3) in the Wine prefix.
set -e
export WINEPREFIX="${WINEPREFIX:-$HOME/Games/cricut}" WINEDEBUG=-all
# The cutter is usually /dev/ttyACM0, but another ACM device (a modem, an Arduino) can take that
# name first. udev's by-id link names the Cricut itself (the vendor reads "Cricut Inc" on a Maker 3,
# "Provo Craft & Novelty Inc" on an Explore Air 2, so match on the model name); an argument overrides both.
TTY="${1:-}"
if [ -z "$TTY" ]; then
    for p in /dev/serial/by-id/usb-*Cricut*-if00; do
        [ -e "$p" ] && TTY="$(readlink -f "$p")" && break
    done
fi
TTY="${TTY:-/dev/ttyACM0}"
[ -c "$TTY" ] || { echo "No Cricut found at $TTY: plug it in and switch it on"; exit 1; }
# --export quotes the values, so text from the device (its serial) is never run as a command
eval "$(udevadm info --export -q property -n "$TTY" | grep -E '^ID_(VENDOR_ID|MODEL_ID|REVISION|SERIAL_SHORT)=')"
[ "${ID_VENDOR_ID:-}" = 20d3 ] || { echo "$TTY is not a Cricut"; exit 1; }
[[ "${ID_MODEL_ID:-}" =~ ^[0-9a-fA-F]{4}$ && "${ID_REVISION:-}" =~ ^[0-9a-fA-F]{4}$ && "${ID_SERIAL_SHORT:-}" =~ ^[A-Za-z0-9._-]+$ ]] \
    || { echo "Couldn't read the cutter's USB model, revision or serial from $TTY"; exit 1; }
[ -d "$WINEPREFIX/dosdevices" ] || { echo "No Wine prefix at $WINEPREFIX"; exit 1; }
VID=${ID_VENDOR_ID^^} PID=${ID_MODEL_ID^^} REV=${ID_REVISION} SER=$ID_SERIAL_SHORT
INST="USB\\VID_${VID}&PID_${PID}\\${SER}"
ENUM="HKLM\\System\\CurrentControlSet\\Enum\\$INST"

ln -sfn "$TTY" "$WINEPREFIX/dosdevices/com3"

wine reg add "$ENUM" /v DeviceDesc   /d "USB Serial Device" /f
wine reg add "$ENUM" /v FriendlyName /d "USB Serial Device (COM3)" /f
wine reg add "$ENUM" /v Mfg          /d "Provo Craft & Novelty Inc" /f
wine reg add "$ENUM" /v HardwareID   /t REG_MULTI_SZ /d "USB\\VID_${VID}&PID_${PID}&REV_${REV}\\0USB\\VID_${VID}&PID_${PID}" /f
wine reg add "$ENUM" /v CompatibleIDs /t REG_MULTI_SZ /d "USB\\Class_02&SubClass_02&Prot_01\\0USB\\Class_02&SubClass_02\\0USB\\Class_02" /f
wine reg add "$ENUM" /v Class        /d Ports /f
wine reg add "$ENUM" /v ClassGUID    /d "{4d36e978-e325-11ce-bfc1-08002be10318}" /f
wine reg add "$ENUM" /v Service      /d usbser /f
wine reg add "$ENUM" /v ConfigFlags  /t REG_DWORD /d 0 /f
wine reg add "$ENUM\\Device Parameters" /v PortName /d COM3 /f

# Device interfaces: USB device + COM port, marked as present (Linked=1)
for G in "{A5DCBF10-6530-11D2-901F-00C04FB951ED}" "{86E0D1E0-8089-11D0-9CE4-08003E301F73}"; do
    NAME="##?#USB#VID_${VID}&PID_${PID}#${SER}#$G"
    KEY="HKLM\\System\\CurrentControlSet\\Control\\DeviceClasses\\${G,,}\\$NAME"
    wine reg add "$KEY" /v DeviceInstance /d "$INST" /f
    wine reg add "$KEY\\#" /v SymbolicLink /d "\\\\?\\USB#VID_${VID}&PID_${PID}#${SER}#$G" /f
    wine reg add "$KEY\\#\\Control" /v Linked /t REG_DWORD /d 1 /f
done
echo "Registered $INST as COM3 ($TTY)"
