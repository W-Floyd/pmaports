#!/bin/sh
# udhcpc's script for nura-bt-pan's link: its address and the default route,
# and its DNS through systemd-resolved (/etc/resolv.conf is resolved's stub).
case "$1" in
deconfig)
	ip addr flush dev "$interface"
	ip link set "$interface" up
	resolvectl revert "$interface" 2>/dev/null
	;;
bound | renew)
	ip addr flush dev "$interface"
	ip addr add "$ip/${mask:-24}" dev "$interface"
	for r in $router; do
		ip route replace default via "$r" dev "$interface"
		break
	done
	[ -z "$dns" ] || resolvectl dns "$interface" $dns
	resolvectl domain "$interface" "~."
	;;
esac
