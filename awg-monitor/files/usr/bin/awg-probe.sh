#!/bin/sh
# Reactive-layer prober: verify suspect4 IPs through VPN via TCP connect.
exec 9>/var/run/awg-probe.lock
flock -n 9 || exit 0

SUSPECT_LIST=/etc/awg-monitor/suspect4.list
BLOCKED_LIST=/etc/awg-monitor/blocked4.list
DEAD_LIST=/etc/awg-monitor/dead4.list
BATCH=20

timeout=$(uci -q get awg-monitor.reactive.probe_timeout 2>/dev/null) || timeout=4
ports=$(uci -q get awg-monitor.reactive.probe_ports 2>/dev/null) || ports="443 80"
log_level=$(uci -q get awg-monitor.storage.log_level 2>/dev/null); [ -n "$log_level" ] || log_level=info
ttl=$(uci -q get awg-monitor.storage.dead4_ttl 2>/dev/null); [ -n "$ttl" ] || ttl=0

prio() { case "$1" in warn) echo 1;; info) echo 2;; debug) echo 3;; *) echo 2;; esac; }
LP=$(prio "$log_level")
log() { [ "$(prio "$1")" -le "$LP" ] && logger -t "$2" "$3"; }

# expire dead4 entries older than ttl (runs even when VPN is down)
if [ "$ttl" -gt 0 ] 2>/dev/null; then
    now=$(date +%s)
    awk -v now="$now" -v ttl="$ttl" '$1!="" && ($2=="" || (now-$2)>ttl) { print $1 }' "$DEAD_LIST" 2>/dev/null | while read -r ip; do
        nft delete element inet awg_mark dead4 "{ $ip }" 2>/dev/null
        log debug awg-probe "dead4 expired: $ip"
    done
    awk -v now="$now" -v ttl="$ttl" '$1!="" && !($2=="" || (now-$2)>ttl)' "$DEAD_LIST" > "$DEAD_LIST.new" 2>/dev/null && mv "$DEAD_LIST.new" "$DEAD_LIST"
fi

# VPN not up -> nothing more to do
ip route show table 100 | grep -q '^default' || exit 0

tcp_ok() {
    ip="$1"; port="$2"
    curl -s -o /dev/null --connect-timeout "$timeout" "http://$ip:$port/" 2>/dev/null
    rc=$?
    [ "$rc" -ne 28 ] && [ "$rc" -ne 7 ]
}

for ip in $(sort -u "$SUSPECT_LIST" 2>/dev/null | head -"$BATCH"); do
    case "$ip" in *[!0-9.]*) continue;; esac
    [ -z "$ip" ] && continue
    ok=0
    for port in $ports; do
        if tcp_ok "$ip" "$port"; then ok=1; break; fi
    done
    if [ "$ok" = 1 ]; then
        nft add element inet awg_mark blocked4 "{ $ip }" 2>/dev/null
        nft delete element inet awg_mark suspect4 "{ $ip }" 2>/dev/null
        grep -qx "$ip" "$BLOCKED_LIST" 2>/dev/null || echo "$ip" >> "$BLOCKED_LIST"
        log info awg-probe "OK via VPN: $ip"
    else
        nft add element inet awg_mark dead4 "{ $ip }" 2>/dev/null
        nft delete element inet awg_mark suspect4 "{ $ip }" 2>/dev/null
        grep -q "^$ip " "$DEAD_LIST" 2>/dev/null || echo "$ip $(date +%s)" >> "$DEAD_LIST"
        log warn awg-probe "DEAD: $ip"
    fi
done
nft list set inet awg_mark suspect4 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | sort -u > "$SUSPECT_LIST"
