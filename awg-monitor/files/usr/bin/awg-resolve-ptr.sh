#!/bin/sh
# Resolve reverse DNS (PTR) for all IPs in blocked4/suspect4/dead4 -> cache.
# Run by cron every 30 min; awg-monitor-status reads the cache for the UI.
CACHE=/etc/awg-monitor/ptr-cache

ips=$( { nft list set inet awg_mark blocked4; \
         nft list set inet awg_mark suspect4; \
         nft list set inet awg_mark dead4; } 2>/dev/null \
    | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | sort -u )

: > "$CACHE"
for ip in $ips; do
    case "$ip" in ''|*[!0-9.]*) continue;; esac
    name=$(nslookup "$ip" 1.1.1.1 2>/dev/null | grep 'name = ' | head -1 | sed 's/.*name = //')
    [ -n "$name" ] || name='-'
    echo "$ip $name" >> "$CACHE"
done
