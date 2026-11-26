#!/bin/sh
# Availability monitor: poll conntrack for TCP flows that received no reply
# over the primary link (SYN_SENT [UNREPLIED]) and queue their destination
# IPs for backup-path verification (probe4).
PROBE_LIST=/etc/smart-routing/probe4.list

is_public() {
    case "$1" in
        10.*|127.*|0.*|169.254.*|192.168.*) return 1;;
        172.1[6-9].*|172.2[0-9].*|172.3[0-1].*) return 1;;
        224.*|239.*|255.*) return 1;;
        *) return 0;;
    esac
}

interval=$(uci -q get smart-routing.reactive.detect_interval 2>/dev/null) || interval=15
log_level=$(uci -q get smart-routing.storage.log_level 2>/dev/null); [ -n "$log_level" ] || log_level=info
MAX_PROBE=500

prio() { case "$1" in warn) echo 1;; info) echo 2;; debug) echo 3;; *) echo 2;; esac; }
LP=$(prio "$log_level")
log() { [ "$(prio "$1")" -le "$LP" ] && logger -t "$2" "$3"; }

while true; do
    sz=$(nft list set inet srt_mark probe4 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | sort -u | wc -l)
    if [ "$sz" -lt "$MAX_PROBE" ] 2>/dev/null; then
        conntrack -L -p tcp 2>/dev/null | grep 'SYN_SENT' | grep 'UNREPLIED' | while read -r line; do
            dst=$(echo "$line" | grep -oE 'dst=[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | head -1 | cut -d= -f2)
            [ -z "$dst" ] && continue
            is_public "$dst" || continue
            nft get element inet srt_mark backup4 "{ $dst }" >/dev/null 2>&1 && continue
            nft get element inet srt_mark probe4 "{ $dst }" >/dev/null 2>&1 && continue
            nft get element inet srt_mark dead4 "{ $dst }" >/dev/null 2>&1 && continue
            if nft add element inet srt_mark probe4 "{ $dst }" 2>/dev/null; then
                grep -qx "$dst" "$PROBE_LIST" 2>/dev/null || echo "$dst" >> "$PROBE_LIST"
                log info sr-detect "candidate: $dst"
            fi
        done
    else
        log warn sr-detect "probe queue full ($sz), skipping scan"
    fi
    log debug sr-detect "scan done, probe4=$sz"
    sleep "$interval"
done
