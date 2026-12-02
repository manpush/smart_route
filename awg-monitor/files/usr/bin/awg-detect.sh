#!/bin/sh
# Reactive-layer detector: poll conntrack for SYN_SENT [UNREPLIED] flows,
# add their destination to suspect4 (level 1).
SUSPECT_LIST=/etc/awg-monitor/suspect4.list

is_public() {
    case "$1" in
        10.*|127.*|0.*|169.254.*|192.168.*) return 1;;
        172.1[6-9].*|172.2[0-9].*|172.3[0-1].*) return 1;;
        224.*|239.*|255.*) return 1;;
        *) return 0;;
    esac
}

interval=$(uci -q get awg-monitor.reactive.detect_interval 2>/dev/null) || interval=15
log_level=$(uci -q get awg-monitor.storage.log_level 2>/dev/null); [ -n "$log_level" ] || log_level=info
MAX_SUSPECT=500

prio() { case "$1" in warn) echo 1;; info) echo 2;; debug) echo 3;; *) echo 2;; esac; }
LP=$(prio "$log_level")
log() { [ "$(prio "$1")" -le "$LP" ] && logger -t "$2" "$3"; }

while true; do
    sz=$(nft list set inet awg_mark suspect4 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | sort -u | wc -l)
    if [ "$sz" -lt "$MAX_SUSPECT" ] 2>/dev/null; then
        conntrack -L -p tcp 2>/dev/null | grep 'SYN_SENT' | grep 'UNREPLIED' | grep -v ' mark=[1-9]' | while read -r line; do
            dst=$(echo "$line" | grep -oE 'dst=[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | head -1 | cut -d= -f2)
            [ -z "$dst" ] && continue
            is_public "$dst" || continue
            nft get element inet awg_mark blocked4 "{ $dst }" >/dev/null 2>&1 && continue
            nft get element inet awg_mark suspect4 "{ $dst }" >/dev/null 2>&1 && continue
            nft get element inet awg_mark dead4 "{ $dst }" >/dev/null 2>&1 && continue
            if nft add element inet awg_mark suspect4 "{ $dst }" 2>/dev/null; then
                grep -qx "$dst" "$SUSPECT_LIST" 2>/dev/null || echo "$dst" >> "$SUSPECT_LIST"
                log info awg-detect "suspect: $dst"
            fi
        done
    else
        log warn awg-detect "suspect4 full ($sz), skipping scan (VPN off?)"
    fi
    log debug awg-detect "scan done, suspect4=$sz"
    sleep "$interval"
done
