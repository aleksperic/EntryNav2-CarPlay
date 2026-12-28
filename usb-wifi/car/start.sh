#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Temporary wireless CarPlay for EntryNav2 with a TP-Link Archer TX20U Nano (AX1800).
# Overlays the installed app with bind mounts; stop.sh or a restart undoes everything.
# Never changes the Wi-Fi region.
W=${W:-/tmp/wtest}; R=${ROOT:-}; BIN=$R/opt/carplay/carplayd; DATA=$R/var/local/data/CarPlay; CONF=$DATA/carplay.conf
die() { echo "STOP: $*"; exit 1; }
running() { for p in $R/proc/[0-9]*; do case "$(readlink $p/exe 2>/dev/null)" in *carplayd*) echo "${p##*/}";; esac; done; }
[ "$(uname -r)" = "3.12.25-FR21.0" ] || [ -n "$ROOT" ] || die "wrong kernel $(uname -r)"
for f in "$W/carplayd" "$BIN" "$CONF"; do [ -f "$f" ] || die "missing $f"; done
grep -qE " ($BIN|$CONF) " /proc/mounts && die "test already active; run stop.sh first"
[ -e "$DATA/usb" ] && die "untick 'USB cable instead of wireless' in Media > Apple CarPlay first"
[ -z "$(running)" ] || die "CarPlay is running; stop it in the menu first"
if [ -z "$ROOT" ] && [ ! -d /sys/class/net/wlan0 ]; then
    dev=""; for d in /sys/bus/usb/devices/*; do
        case "$(cat $d/idVendor 2>/dev/null):$(cat $d/idProduct 2>/dev/null)" in
            0bda:1a2b) "$W/usbswitch.armv7" "${d##*/}" || die "mode switch failed"; sleep 4; dev=1; break;;
            35bc:0108) dev=1; break;;
        esac; done
    [ -n "$dev" ] || die "adapter not found; plug it in"
    lsmod | grep -q '^rfkill ' || modprobe rfkill || die "rfkill failed"
    lsmod | grep -q '^cfg80211 ' || insmod "$W/cfg80211.ko" || die "cfg80211 failed"
    lsmod | grep -q '^8852bu ' || insmod "$W/8852bu.ko" || die "driver failed"
    n=0; while [ ! -d /sys/class/net/wlan0 ] && [ $n -lt 10 ]; do sleep 1; n=$((n+1)); done
    [ -d /sys/class/net/wlan0 ] || die "wlan0 did not appear"
fi
# Installed settings, with only the wireless ones replaced.
grep -vE '^[[:space:]]*(wireless|wired|wifi_[a-z]+|mfi_i2c|bt_dial|bt_dial_takeover|bt_music_return|voice_key_idrive|log_level)[[:space:]]*=' "$CONF" > "$W/carplay.conf" || die "cannot copy settings"
cat >> "$W/carplay.conf" <<C
wireless=1
wired=0
mfi_i2c=/dev/i2c-0:0x10
wifi_backend=hostapd
wifi_interface=wlan0
wifi_channel=${CHANNEL:-6}
wifi_country=
wifi_dhcp=1
bt_music_return=1
bt_dial=1
bt_dial_takeover=1
voice_key_idrive=1
log_level=debug
C
chmod 755 "$W/carplayd"
mount --bind "$W/carplayd" "$BIN" || die "cannot overlay the app"
mount --bind "$W/carplay.conf" "$CONF" || { umount "$BIN"; die "cannot overlay the settings"; }
echo "READY: $("$BIN" --version 2>&1 | head -n 1)"
echo "Now select Media > Apple CarPlay > Start Apple CarPlay."
