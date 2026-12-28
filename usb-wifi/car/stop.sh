#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Ends the temporary test: the installed app and settings are visible again.
R=${ROOT:-}; BIN=$R/opt/carplay/carplayd; CONF=$R/var/local/data/CarPlay/carplay.conf
for p in $R/proc/[0-9]*; do case "$(readlink $p/exe 2>/dev/null)" in *carplayd*) kill "${p##*/}"; echo "asked carplayd ${p##*/} to stop";; esac; done
n=0; while [ $n -lt 10 ]; do left=""; for p in $R/proc/[0-9]*; do case "$(readlink $p/exe 2>/dev/null)" in *carplayd*) left=1;; esac; done; [ -z "$left" ] && break; sleep 1; n=$((n+1)); done
for m in "$CONF" "$BIN"; do grep -q " $m " /proc/mounts && { umount "$m" || umount -l "$m"; }; done
grep -qE " ($BIN|$CONF) " /proc/mounts && { echo "overlay still active: restart the head unit"; exit 1; }
echo "Original app and settings restored. The driver stays loaded until a restart."
