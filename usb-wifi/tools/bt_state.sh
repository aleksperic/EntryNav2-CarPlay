#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Read-only: prints what keeps the car's Bluetooth connection manager busy (any value that is not 0),
# every 2 s. A CarPlay call is answered "busy" (status=5) then.  usage: bt_state.sh [times]
# The offsets fit only libevo_btappl.so of /etc/version 202207190806.
[ "$(cat /etc/version)" = 202207190806 ] || { echo "other software version: the offsets do not fit"; exit 1; }
P=""; for p in /proc/[0-9]*; do if grep -q "libevo_btappl.so" $p/maps 2>/dev/null; then P=${p#/proc/}; break; fi; done
B=0x$(grep "libevo_btappl.so" /proc/$P/maps | awk '$3=="00000000"{split($1,a,"-");print a[1];exit}')
echo "process $(cat /proc/$P/comm) $P base $B"
w() { dd if=/proc/$P/mem bs=4 skip=$(( ($1) / 4 )) count=1 2>/dev/null | hexdump -v -e '1/4 "%08x"'; }
b() { a=$(( $1 )); v=0x$(w $((a - a % 4))); echo $(( (v >> (8 * (a % 4))) & 255 )); }
G=$((B + 0x130140))
cm=0x$(w $((G + 0x39a8)))
ptr() { x=0x$(w $((G + $1))); echo 0x$(w $x); }
in=$(ptr 0x3828); ar=$(ptr 0x3bf4); pa=$(ptr 0x3b7c); sv=$(ptr 0x3e30); fu=$(ptr 0x3ba0)
i=0; while [ $i -lt ${1:-4} ]; do
echo "$(cut -d' ' -f1 /proc/uptime) cm=$(w $((cm + 0x3900))) sdp=$(w $((cm + 0x39e8))) name=$(b $((cm + 0x3a0e))) disc=$(w $((cm + 0x3a10))) pairing=$(b $((pa + 6))) incoming=$(b $((in + 0x28))) autorecon=$(b $((ar + 0x2f))) autocon=$(b $((ar + 0x12))) srv=$(w $sv) fun=$(b $fu) todo=$(w $((cm + 0x3910)))$(w $((cm + 0x3914))) target_fn=$(w $((cm + 0x3918)))"
i=$((i+1)); sleep 2; done
