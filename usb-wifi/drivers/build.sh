#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Builds cfg80211.ko and 8852bu.ko for the EntryNav2 kernel 3.12.25-FR21.0. See README.md.
# usage: build.sh KERNEL_DIR CAR_DIR DRIVER_DIR OUT_DIR
#   KERNEL_DIR  clean TI kernel source, commit cd575864034585878e26f45e14d2ed02e095a033 (gets patched)
#   CAR_DIR     the folder prepare_from_car.py was run on
#   DRIVER_DIR  morrownr/rtl8852bu-20250826, commit b6a299b4fe95cb6a37eec27a6c3b21cbaa6abfa8
# Needs arm-linux-gnueabihf-gcc 6 (Debian 9 "stretch"), make, bc, patch.
set -euo pipefail
[ $# -eq 4 ] || { sed -n '3,9p' "$0"; exit 2; }
HERE=$(cd "$(dirname "$0")" && pwd); K=$(cd "$1" && pwd); CAR=$(cd "$2" && pwd); DRV=$(cd "$3" && pwd)
mkdir -p "$4"; OUT=$(cd "$4" && pwd); JOBS=${JOBS:-4}
export ARCH=arm SUBARCH=arm CROSS_COMPILE=${CROSS_COMPILE:-arm-linux-gnueabihf-}
[ "$(${CROSS_COMPILE}gcc -dumpversion | cut -d. -f1)" = 6 ] || { echo "GCC 6 is needed: it is the version these drivers were tested with"; exit 1; }
[ -f "$CAR/config" ] && [ -f "$CAR/Module.symvers" ] || { echo "run prepare_from_car.py first"; exit 1; }

echo "== kernel source"
cd "$K"
if [ ! -f .entrynav2 ]; then
    grep -qx "SUBLEVEL = 25" Makefile || { echo "wrong kernel source, see KERNEL_DIR above"; exit 1; }
    patch -p1 < "$HERE/kernel-3.12.25-FR21.0.patch"
    # Without -fno-pie a compiler that defaults to PIE gives wrong structure layouts.
    sed -i 's/^EXTRAVERSION =.*/EXTRAVERSION = -FR21.0/; s/^CC\t\t= $(CROSS_COMPILE)gcc$/& -fno-pie/' Makefile
    grep -q 'gcc -fno-pie$' Makefile
    cp include/linux/compiler-gcc4.h include/linux/compiler-gcc6.h
    touch .scmversion .entrynav2
fi
sed 's/^CONFIG_LOCALVERSION_AUTO=y/# CONFIG_LOCALVERSION_AUTO is not set/' "$CAR/config" > .config
(yes "" 2>/dev/null || true) | make oldconfig > "$OUT/kernel.log" 2>&1
make -j"$JOBS" modules_prepare >> "$OUT/kernel.log" 2>&1
[ "$(make -s kernelrelease)" = 3.12.25-FR21.0 ] || { echo "wrong kernel release"; exit 1; }
cp "$CAR/Module.symvers" Module.symvers

echo "== cfg80211"
make -j"$JOBS" M=net/wireless modules > "$OUT/cfg80211.log" 2>&1

echo "== 8852bu"
cd "$DRV"
grep -q compat312 Makefile || sed -i "1i EXTRA_CFLAGS += -include $HERE/compat312.h" Makefile
make -j"$JOBS" KSRC="$K" KVER=3.12.25-FR21.0 KBUILD_EXTRA_SYMBOLS="$K/net/wireless/Module.symvers" modules > "$OUT/8852bu.log" 2>&1

cp "$K/net/wireless/cfg80211.ko" "$DRV/8852bu.ko" "$OUT/"
${CROSS_COMPILE}strip --strip-debug "$OUT/cfg80211.ko" "$OUT/8852bu.ko"

echo "== check"
bad=0
for m in cfg80211 8852bu; do
    # Every symbol a module needs must be exported by the car or by our cfg80211.
    miss=$(${CROSS_COMPILE}nm -u "$OUT/$m.ko" | awk '{print $NF}' | sort -u |
        grep -vxF -f <(cut -f2 "$CAR/Module.symvers" "$K/net/wireless/Module.symvers") || true)
    magic=$(strings "$OUT/$m.ko" | grep '^vermagic=')
    echo "$m.ko: $magic"
    [ "$magic" = "vermagic=3.12.25-FR21.0 SMP preempt mod_unload modversions ARMv7 p2v8 " ] || { echo "  wrong version string"; bad=1; }
    [ -z "$miss" ] || { echo "  not on the car: $miss"; bad=1; }
done
[ $bad = 0 ] && echo "OK: $OUT/cfg80211.ko $OUT/8852bu.ko"
exit $bad
