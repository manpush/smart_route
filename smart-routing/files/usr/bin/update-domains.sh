#!/bin/sh
# Refresh the proactive domain list -> dnsmasq nftset config.
TMP=$(mktemp)
CONF=/etc/dnsmasq.d/domains.conf
SRC1=$(uci -q get smart-routing.domains.url_primary 2>/dev/null)
SRC2=$(uci -q get smart-routing.domains.url_fallback 2>/dev/null)
DNS=$(uci -q get smart-routing.domains.dns_server 2>/dev/null); [ -n "$DNS" ] || DNS=1.1.1.1
MIN=$(uci -q get smart-routing.domains.min_domains 2>/dev/null); [ -n "$MIN" ] || MIN=100
[ -n "$SRC1" ] || SRC1="https://raw.githubusercontent.com/itdoginfo/allow-domains/main/Russia/inside-dnsmasq-nfset.lst"
[ -n "$SRC2" ] || SRC2="https://cdn.jsdelivr.net/gh/itdoginfo/allow-domains@main/Russia/inside-dnsmasq-nfset.lst"

curl -s --max-time 60 "$SRC1" -o "$TMP" || curl -s --max-time 60 "$SRC2" -o "$TMP"

if grep -q '^nftset=/' "$TMP" && [ "$(wc -l < "$TMP")" -gt "$MIN" ]; then
    awk -F/ -v dns="$DNS" '/^nftset=/{print "nftset=/"$2"/4#inet#srt_mark#backup4"; print "server=/"$2"/"dns}' "$TMP" > "$CONF.new"
    mv "$CONF.new" "$CONF"
    /etc/init.d/dnsmasq reload
    logger -t sr-domains "updated: $(wc -l < "$CONF") lines"
else
    logger -t sr-domains "update failed (empty/invalid), keeping old list"
fi
rm -f "$TMP"
