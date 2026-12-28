#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Installs wireless CarPlay next to EntryNav2-CarPlay. Replaces and changes nothing that is there.
# Run it from the folder with: carplayd cfg80211.ko 8852bu.ko usbswitch.armv7 wireless.conf
# carplay-supervisor uninstall.sh MD5SUMS. The driver files go last into use: the supervisor.
R=${ROOT:-}; SRC=$(cd "$(dirname "$0")" && pwd); O=$R/opt/carplay; D=$O/usbwifi; NEW=$O/usbwifi.new
FILES="carplayd cfg80211.ko 8852bu.ko usbswitch.armv7 wireless.conf carplay-supervisor uninstall.sh"
RW=""
back() { [ -z "$RW" ] || { sync; mount -o remount,ro / || echo "WARNING: / is still writable until a restart"; RW=""; }; }
die() { echo "STOP: $*"; [ -d "$NEW" ] && rm -rf "$NEW"; back; exit 1; }
[ "$(uname -r)" = "3.12.25-FR21.0" ] || die "wrong kernel $(uname -r)"
[ -f "$O/.installed-by-entrycarplay" ] && [ -f "$O/carplayd" ] || die "EntryNav2-CarPlay is not installed"
grep -q " $O/carplayd " /proc/mounts && die "the temporary test is active: run its stop.sh first"
for p in "$R"/proc/[0-9]*; do case "$(readlink "$p/exe" 2>/dev/null)" in *carplayd*) die "CarPlay is running: stop it in the menu first";; esac; done
if [ -e "$O/carplay-supervisor" ] && ! grep -q "usbwifi" "$O/carplay-supervisor"; then die "another carplay-supervisor is installed"; fi
cd "$SRC" || die "no source folder"
for f in $FILES; do [ -f "$f" ] || die "missing $f"; done
md5sum -c MD5SUMS >/dev/null 2>&1 || die "a file is damaged"
[ "$(df -k "$O" | tail -n 1 | awk '{print $(NF-2)}')" -gt 30000 ] || die "not enough space"
if ! touch "$O/.w" 2>/dev/null; then mount -o remount,rw / || die "cannot make / writable"; RW=1; fi
rm -f "$O/.w"; rm -rf "$NEW"; mkdir "$NEW" || die "cannot write"
cp $FILES MD5SUMS "$NEW/" || die "copy failed"
chmod 755 "$NEW/carplayd" "$NEW/usbswitch.armv7" "$NEW/carplay-supervisor" "$NEW/uninstall.sh"
chmod 644 "$NEW/cfg80211.ko" "$NEW/8852bu.ko" "$NEW/wireless.conf"
sync; (cd "$NEW" && md5sum -c MD5SUMS >/dev/null 2>&1) || die "the copy is damaged"
rm -f "$O/carplay-supervisor"; rm -rf "$D"; mv "$NEW" "$D" || die "rename failed"
cp "$D/carplay-supervisor" "$O/carplay-supervisor.new" && chmod 755 "$O/carplay-supervisor.new" && sync &&
    mv "$O/carplay-supervisor.new" "$O/carplay-supervisor" || die "could not switch it on; the installed app is as before"
back
echo "INSTALLED: $("$D/carplayd" --version 2>&1 | head -n 1)"
echo "Undo: sh $D/uninstall.sh"
