#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Removes wireless CarPlay; EntryNav2-CarPlay stays as it was. The driver stays loaded until a restart.
R=${ROOT:-}; O=$R/opt/carplay; RW=""
grep -q "usbwifi" "$O/carplay-supervisor" 2>/dev/null || [ -d "$O/usbwifi" ] || { echo "not installed"; exit 0; }
for p in "$R"/proc/[0-9]*; do case "$(readlink "$p/exe" 2>/dev/null)" in *carplayd*) echo "STOP: CarPlay is running: stop it in the menu first"; exit 1;; esac; done
if ! touch "$O/.w" 2>/dev/null; then mount -o remount,rw / || { echo "STOP: cannot make / writable"; exit 1; }; RW=1; fi
rm -f "$O/.w"
if grep -q "usbwifi" "$O/carplay-supervisor" 2>/dev/null; then rm -f "$O/carplay-supervisor"; fi
rm -rf "$O/usbwifi" "$O/usbwifi.new"
rm -f "$R/var/local/data/CarPlay/usbwifi.loading" "$R/var/local/data/CarPlay/usbwifi.disable" "$R/tmp/entry-usbwifi.conf"
[ -z "$RW" ] || { sync; mount -o remount,ro / || echo "WARNING: / is still writable until a restart"; }
[ -e "$O/carplay-supervisor" ] || [ -d "$O/usbwifi" ] && { echo "STOP: something is left in $O"; exit 1; }
echo "REMOVED: the installed app is in use again"
