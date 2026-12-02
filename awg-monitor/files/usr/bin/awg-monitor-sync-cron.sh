#!/bin/sh
# Rebuild cron entries for probe + antizapret from UCI.
CRON=/etc/crontabs/root
TMP=$(mktemp)
grep -v -E 'awg-probe\.sh|update-antizapret\.sh' "$CRON" > "$TMP" 2>/dev/null

enabled=$(uci -q get awg-monitor.reactive.enabled 2>/dev/null); [ -n "$enabled" ] || enabled=1
probe_interval=$(uci -q get awg-monitor.reactive.probe_interval 2>/dev/null); [ -n "$probe_interval" ] || probe_interval=1
az_enabled=$(uci -q get awg-monitor.antizapret.enabled 2>/dev/null); [ -n "$az_enabled" ] || az_enabled=1
az_interval=$(uci -q get awg-monitor.antizapret.interval 2>/dev/null); [ -n "$az_interval" ] || az_interval=24

if [ "$enabled" = "1" ]; then
    if [ "$probe_interval" -eq 1 ] 2>/dev/null; then
        echo "* * * * * /usr/bin/awg-probe.sh" >> "$TMP"
    else
        echo "*/$probe_interval * * * * /usr/bin/awg-probe.sh" >> "$TMP"
    fi
fi
if [ "$az_enabled" = "1" ] && [ "$az_interval" -gt 0 ] 2>/dev/null; then
    echo "0 */$az_interval * * * /usr/bin/update-antizapret.sh" >> "$TMP"
fi
mv "$TMP" "$CRON"
/etc/init.d/cron restart 2>/dev/null
