#!/bin/sh
# Backup-path verifier: check probe4 candidates over the backup link and pin
# the confirmed ones to backup4 (dead4 for unreachable-on-both).
exec 9>/var/run/sr-probe.lock
flock -n 9 || exit 0

PROBE_LIST=/etc/smart-routing/probe4.list
BACKUP_LIST=/etc/smart-routing/backup4.list
DEAD_LIST=/etc/smart-routing/dead4.list
BATCH=20

timeout=$(uci -q get smart-routing.reactive.probe_timeout 2>/dev/null) || timeout=4
ports=$(uci -q get smart-routing.reactive.probe_ports 2>/dev/null) || ports="443 80"
log_level=$(uci -q get smart-routing.storage.log_level 2>/dev/null); [ -n "$log_level" ] || log_level=info
ttl=$(uci -q get smart-routing.storage.dead4_ttl 2>/dev/null); [ -n "$ttl" ] || ttl=0

prio() { case "$1" in warn) echo 1;; info) echo 2;; debug) echo 3;; *) echo 2;; esac; }
LP=$(prio "$log_level")
log() { [ "$(prio "$1")" -le "$LP" ] && logger -t "$2" "$3"; }

# expire dead4 entries older than ttl (runs even when backup link is down)
if [ "$ttl" -gt 0 ] 2>/dev/null; then
    now=$(date +%s)
    awk -v now="$now" -v ttl="$ttl" '$1!="" && ($2=="" || (now-$2)>ttl) { print $1 }' "$DEAD_LIST" 2>/dev/null | while read -r ip; do
        nft delete element inet srt_mark dead4 "{ $ip }" 2>/dev/null
        log debug sr-probe "dead4 expired: $ip"
    done
    awk -v now="$now" -v ttl="$ttl" '$1!="" && !($2=="" || (now-$2)>ttl)' "$DEAD_LIST" > "$DEAD_LIST.new" 2>/dev/null && mv "$DEAD_LIST.new" "$DEAD_LIST"
fi

# backup link not up -> nothing more to do
ip route show table 100 | grep -q '^default' || exit 0

tcp_ok() {
    ip="$1"; port="$2"
    curl -s -o /dev/null --connect-timeout "$timeout" "http://$ip:$port/" 2>/dev/null
    rc=$?
    [ "$rc" -ne 28 ] && [ "$rc" -ne 7 ]
}

for ip in $(sort -u "$PROBE_LIST" 2>/dev/null | head -"$BATCH"); do
    case "$ip" in *[!0-9.]*) continue;; esac
    [ -z "$ip" ] && continue
    ok=0
    for port in $ports; do
        if tcp_ok "$ip" "$port"; then ok=1; break; fi
    done
    if [ "$ok" = 1 ]; then
        nft add element inet srt_mark backup4 "{ $ip }" 2>/dev/null
        nft delete element inet srt_mark probe4 "{ $ip }" 2>/dev/null
        grep -qx "$ip" "$BACKUP_LIST" 2>/dev/null || echo "$ip" >> "$BACKUP_LIST"
        log info sr-probe "backup path OK: $ip"
    else
        nft add element inet srt_mark dead4 "{ $ip }" 2>/dev/null
        nft delete element inet srt_mark probe4 "{ $ip }" 2>/dev/null
        grep -q "^$ip " "$DEAD_LIST" 2>/dev/null || echo "$ip $(date +%s)" >> "$DEAD_LIST"
        log warn sr-probe "unreachable: $ip"
    fi
done
nft list set inet srt_mark probe4 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | sort -u > "$PROBE_LIST"
