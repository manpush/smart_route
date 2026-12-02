#!/bin/sh
# Rebuild vpn_clients4 / direct_clients4 nft sets from UCI client sections.
# Called by /etc/init.d/awg-policy (start) and awg-monitor-action (set-client).
VPN_FILE=/etc/awg-monitor/vpn-clients4.list
DIRECT_FILE=/etc/awg-monitor/direct-clients4.list

vpn=""
direct=""

for sec in $(uci -q show awg-monitor 2>/dev/null | sed -n 's/^awg-monitor\.\([^.=]*\)=client$/\1/p'); do
    ip=$(uci -q get "awg-monitor.$sec.ip" 2>/dev/null)
    policy=$(uci -q get "awg-monitor.$sec.policy" 2>/dev/null)
    case "$ip" in ''|*[!0-9.]*) continue;; esac
    case "$policy" in
        vpn)    vpn="$vpn $ip";;
        direct) direct="$direct $ip";;
    esac
done

apply_set() {
    set="$1"; ips="$2"; file="$3"
    nft flush set inet awg_mark "$set" 2>/dev/null
    [ -n "$ips" ] && nft add element inet awg_mark "$set" "{ $ips }" 2>/dev/null
    printf '%s\n' $ips | sed '/^$/d' > "$file"
}

apply_set vpn_clients4 "$vpn" "$VPN_FILE"
apply_set direct_clients4 "$direct" "$DIRECT_FILE"
