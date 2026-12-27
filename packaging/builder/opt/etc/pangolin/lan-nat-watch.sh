#!/bin/sh
# Re-add LAN gateway iptables rules if KeeneticOS (ndm) rebuilds/flushes its
# chains at runtime. Started detached by S99pangolin-client-<name>; writes
# nothing to disk and exits when the client process is gone.
# Usage: lan-nat-watch.sh <iptables-path> <interface> <client-pidfile>

PATH=/opt/sbin:/opt/bin:/opt/usr/sbin:/opt/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin
export PATH

IPT=$1
IFACE=$2
CPID=$3

[ -n "$IPT" ] && [ -n "$IFACE" ] && [ -n "$CPID" ] || exit 1

while [ -f "$CPID" ] && kill -0 "$(cat "$CPID" 2>/dev/null)" 2>/dev/null; do
    "$IPT" -C FORWARD -o "$IFACE" -j ACCEPT 2>/dev/null || "$IPT" -I FORWARD 1 -o "$IFACE" -j ACCEPT 2>/dev/null
    "$IPT" -C FORWARD -i "$IFACE" -j ACCEPT 2>/dev/null || "$IPT" -I FORWARD 1 -i "$IFACE" -j ACCEPT 2>/dev/null
    "$IPT" -t nat -C POSTROUTING -o "$IFACE" -j MASQUERADE 2>/dev/null || "$IPT" -t nat -A POSTROUTING -o "$IFACE" -j MASQUERADE 2>/dev/null
    sleep 15
done
