#!/bin/sh
# Refresh antizapret (itdoginfo allow-domains) -> dnsmasq nftset conf.
TMP=$(mktemp)
CONF=/etc/dnsmasq.d/antizapret.conf
SRC1=$(uci -q get awg-monitor.antizapret.url_primary 2>/dev/null)
SRC2=$(uci -q get awg-monitor.antizapret.url_fallback 2>/dev/null)
DNS=$(uci -q get awg-monitor.antizapret.dns_server 2>/dev/null); [ -n "$DNS" ] || DNS=1.1.1.1
MIN=$(uci -q get awg-monitor.antizapret.min_domains 2>/dev/null); [ -n "$MIN" ] || MIN=100
[ -n "$SRC1" ] || SRC1="https://raw.githubusercontent.com/itdoginfo/allow-domains/main/Russia/inside-dnsmasq-nfset.lst"
[ -n "$SRC2" ] || SRC2="https://cdn.jsdelivr.net/gh/itdoginfo/allow-domains@main/Russia/inside-dnsmasq-nfset.lst"

curl -s --max-time 60 "$SRC1" -o "$TMP" || curl -s --max-time 60 "$SRC2" -o "$TMP"

if grep -q '^nftset=/' "$TMP" && [ "$(wc -l < "$TMP")" -gt "$MIN" ]; then
    awk -F/ -v dns="$DNS" '/^nftset=/{print "nftset=/"$2"/4#inet#awg_mark#blocked4"; print "server=/"$2"/"dns}' "$TMP" > "$CONF.new"
    mv "$CONF.new" "$CONF"
    /etc/init.d/dnsmasq reload
    logger -t antizapret "updated: $(wc -l < "$CONF") lines"
else
    logger -t antizapret "update failed (empty/invalid), keeping old list"
fi
rm -f "$TMP"
