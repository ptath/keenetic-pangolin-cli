#!/bin/sh
# Wait for the WAN default route (up to ~90s) and then start the given client
# init script. Used at boot so rc.unslung is not blocked (Keenetic watchdog is
# 30s). Writes nothing to disk.
# Usage: wait-net-start.sh /opt/etc/init.d/S99pangolin-client-<name>

PATH=/opt/sbin:/opt/bin:/opt/usr/sbin:/opt/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH

INIT=$1
[ -n "$INIT" ] || exit 1

i=0
while [ "$i" -lt 45 ]; do
    if ip route 2>/dev/null | grep -qE '^(default|0\.0\.0\.0/0)'; then
        sleep 2
        "$INIT" start >/dev/null 2>&1
        exit 0
    fi
    sleep 2
    i=$((i + 1))
done
exit 1
