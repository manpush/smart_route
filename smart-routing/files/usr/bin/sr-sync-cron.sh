#!/bin/sh
# Rebuild cron entries for the prober and the domain-list updater from UCI.
CRON=/etc/crontabs/root
TMP=$(mktemp)
grep -v -E 'sr-probe\.sh|update-domains\.sh' "$CRON" > "$TMP" 2>/dev/null

enabled=$(uci -q get smart-routing.reactive.enabled 2>/dev/null); [ -n "$enabled" ] || enabled=1
probe_interval=$(uci -q get smart-routing.reactive.probe_interval 2>/dev/null); [ -n "$probe_interval" ] || probe_interval=1
dm_enabled=$(uci -q get smart-routing.domains.enabled 2>/dev/null); [ -n "$dm_enabled" ] || dm_enabled=1
dm_interval=$(uci -q get smart-routing.domains.interval 2>/dev/null); [ -n "$dm_interval" ] || dm_interval=24

if [ "$enabled" = "1" ]; then
    if [ "$probe_interval" -eq 1 ] 2>/dev/null; then
        echo "* * * * * /usr/bin/sr-probe.sh" >> "$TMP"
    else
        echo "*/$probe_interval * * * * /usr/bin/sr-probe.sh" >> "$TMP"
    fi
fi
if [ "$dm_enabled" = "1" ] && [ "$dm_interval" -gt 0 ] 2>/dev/null; then
    echo "0 */$dm_interval * * * /usr/bin/update-domains.sh" >> "$TMP"
fi
mv "$TMP" "$CRON"
/etc/init.d/cron restart 2>/dev/null
