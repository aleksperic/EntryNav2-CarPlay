#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests carplay-supervisor, install.sh and uninstall.sh against a pretend head unit in a temporary
# folder. Loads no driver and touches nothing outside it. Works on a computer and on the unit.
HERE=$(cd "$(dirname "$0")" && pwd); T=$(mktemp -d /tmp/usbwifi-test.XXXXXX) || exit 1; trap 'rm -rf "$T"' EXIT
BAD=0; N=0
fakes() {
    mkdir -p "$T/bin"
    printf '#!/bin/sh\necho 3.12.25-FR21.0\n' > "$T/bin/uname"
    printf '#!/bin/sh\nexit 0\n' > "$T/bin/sleep"; cp "$T/bin/sleep" "$T/bin/sync"
    printf '#!/bin/sh\nmkdir -p "$ROOT/sys/module/rfkill"\n' > "$T/bin/modprobe"
    cat > "$T/bin/insmod" <<'F'
#!/bin/sh
m=$(basename "$1" .ko); echo "insmod $m" >> "$ROOT/calls"
[ -f "$ROOT/var/local/data/CarPlay/usbwifi.loading" ] || echo "NO NOTE" >> "$ROOT/calls"
[ "$FAIL" = "$m" ] && exit 1
[ "$CRASH" = "$m" ] && { kill -9 $PPID; exit 1; }
mkdir -p "$ROOT/sys/module/$m"; [ $m = 8852bu ] && [ "$FAIL" != wlan ] && mkdir -p "$ROOT/sys/class/net/wlan0"; exit 0
F
    command -v md5sum >/dev/null || printf '#!/bin/sh\nif [ "$1" = -c ]; then while read s f; do [ "$(md5 -q "$f")" = "$s" ] || exit 1; done < "$2"; else for f in "$@"; do echo "$(md5 -q "$f")  $f"; done; fi\n' > "$T/bin/md5sum"
    chmod 755 "$T"/bin/*
}
unit() {  # a fresh unit with the adapter in state $1: disk, wifi or none
    rm -rf "$T/r"; ROOT=$T/r; export ROOT; unset FAIL CRASH
    mkdir -p "$ROOT/opt/carplay" "$ROOT/var/local/data/CarPlay" "$ROOT/tmp/entry-carplay-service" "$ROOT/proc" "$ROOT/sys/module" "$ROOT/sys/class/net" "$ROOT/sys/bus/usb/devices/3-1"
    echo x > "$ROOT/opt/carplay/.installed-by-entrycarplay"
    printf '#!/bin/sh\necho "OLD $*"\n' > "$ROOT/opt/carplay/carplayd"; chmod 755 "$ROOT/opt/carplay/carplayd"
    printf 'enabled=1\nwireless=0\nwired=0\naudio_output=bluetooth\n' > "$ROOT/var/local/data/CarPlay/carplay.conf"
    case $1 in disk) usb 0bda 1a2b;; wifi) usb 35bc 0108;; esac
}
usb() { echo "$1" > "$ROOT/sys/bus/usb/devices/3-1/idVendor"; echo "$2" > "$ROOT/sys/bus/usb/devices/3-1/idProduct"; }
package() {
    rm -rf "$T/p"; mkdir "$T/p"; cp "$HERE/carplay-supervisor" "$HERE/install.sh" "$HERE/uninstall.sh" "$HERE/wireless.conf" "$T/p/"
    printf '#!/bin/sh\ncase "$1" in --firewall-cleanup) echo cleanup >> "$ROOT/calls";; *) echo "NEW $*";; esac\n' > "$T/p/carplayd"
    printf '#!/bin/sh\necho "switch $1" >> "$ROOT/calls"\n[ "$FAIL" = switch ] || { echo 35bc > "$ROOT/sys/bus/usb/devices/3-1/idVendor"; echo 0108 > "$ROOT/sys/bus/usb/devices/3-1/idProduct"; }\n' > "$T/p/usbswitch.armv7"
    echo cfg > "$T/p/cfg80211.ko"; echo drv > "$T/p/8852bu.ko"
    (cd "$T/p" && md5sum carplayd cfg80211.ko 8852bu.ko usbswitch.armv7 wireless.conf carplay-supervisor uninstall.sh > MD5SUMS)
}
start() { sh "$ROOT/opt/carplay/carplay-supervisor" --service 2>&1; }
ok() { N=$((N+1)); if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; echo "$OUT" | sed 's/^/     /'; BAD=$((BAD+1)); fi; }
is_new() { echo "$OUT" | grep -q "^NEW --service --config"; }
is_old() { echo "$OUT" | grep -q "^OLD --service$" && ! echo "$OUT" | grep -q "^NEW"; }
NOTE=var/local/data/CarPlay/usbwifi.loading
PATH=$T/bin:$PATH; export PATH; fakes; package

unit disk; before=$(md5sum "$ROOT/opt/carplay/carplayd" "$ROOT/var/local/data/CarPlay/carplay.conf"); OUT=$(sh "$T/p/install.sh" 2>&1)
ok "install" 'echo "$OUT" | grep -q "^INSTALLED" && [ -x "$ROOT/opt/carplay/carplay-supervisor" ]'
OUT=$(start); ok "adapter as a disk: switched, driver loaded, wireless app" 'is_new && [ "$(tr "\n" , < "$ROOT/calls")" = "switch 3-1,insmod cfg80211,insmod 8852bu,cleanup," ] && [ ! -f "$ROOT/$NOTE" ]'
ok "settings: wireless on, the others kept, installed file untouched" 'c="$ROOT/tmp/entry-usbwifi.conf"; [ "$(grep -c "^wireless=" "$c")" = 1 ] && grep -q "^wireless=1" "$c" && grep -q "^audio_output=bluetooth" "$c" && [ "$before" = "$(md5sum "$ROOT/opt/carplay/carplayd" "$ROOT/var/local/data/CarPlay/carplay.conf")" ]'
: > "$ROOT/calls"; OUT=$(start); ok "second start: no driver work" 'is_new && [ "$(cat "$ROOT/calls")" = cleanup ]'
: > "$ROOT/var/local/data/CarPlay/usb"; OUT=$(start); ok "cable chosen in the menu: installed app" 'is_old'
rm "$ROOT/var/local/data/CarPlay/usb"; : > "$ROOT/tmp/entry-carplay-service/STOP"; OUT=$(start); ok "stopped while starting: nothing starts" '! is_new && ! is_old'
OUT=$(sh "$T/p/install.sh" 2>&1); ok "install again" 'echo "$OUT" | grep -q "^INSTALLED"'
OUT=$(sh "$ROOT/opt/carplay/usbwifi/uninstall.sh" 2>&1); ok "uninstall leaves the installed app as it was" 'echo "$OUT" | grep -q "^REMOVED" && [ "$(ls "$ROOT/opt/carplay")" = carplayd ] && [ "$before" = "$(md5sum "$ROOT/opt/carplay/carplayd" "$ROOT/var/local/data/CarPlay/carplay.conf")" ]'
fresh() { unit "$1"; sh "$T/p/install.sh" >/dev/null 2>&1; }
fresh none; OUT=$(start); ok "no adapter: installed app" 'is_old'
for f in switch cfg80211 8852bu wlan; do fresh disk; FAIL=$f; export FAIL; OUT=$(start); ok "$f fails: installed app, may try again" 'is_old && [ ! -f "$ROOT/$NOTE" ]'; done
fresh disk; CRASH=8852bu; export CRASH; OUT=$(start 2>&1); unset CRASH; rm -rf "$ROOT"/sys/module/* "$ROOT/tmp/"entry-usbwifi*; : > "$ROOT/calls"; OUT=$(start)
ok "unit crashed while loading: installed app, driver left alone" 'is_old && [ -f "$ROOT/$NOTE" ] && [ ! -s "$ROOT/calls" ]'
fresh wifi; mkdir "$ROOT/sys/module/cfg80211"; OUT=$(start); ok "a foreign cfg80211: installed app" 'is_old && [ ! -f "$ROOT/calls" ]'
unit disk; echo broken > "$T/p/8852bu.ko"; OUT=$(sh "$T/p/install.sh" 2>&1); ok "damaged package: refused, nothing written" 'echo "$OUT" | grep -q "^STOP" && [ "$(ls "$ROOT/opt/carplay")" = carplayd ]'
echo "$N checks, $BAD failed"; [ $BAD = 0 ]
