#!/bin/sh
# Internet through a paired phone's Bluetooth sharing (its NAP), beside the
# access point LIVI runs on wlan0 for Android Auto. Every 10 s: without a link,
# a connected paired device that offers NAP is asked for one (BlueZ's Network1,
# which makes bnepN); with one, udhcpc holds its lease (nura-bt-pan-dhcp). The
# link goes when the phone stops sharing or leaves, and the search starts again.
NAP=00001116-0000-1000-8000-00805f9b34fb
iface= dhcp= said=
say() { [ "$1" = "$said" ] || echo "nura-bt-pan: $1"; said=$1; }
while :; do
	if [ -n "$iface" ] && [ ! -e "/sys/class/net/$iface" ]; then
		say "$iface gone"
		[ -z "$dhcp" ] || kill "$dhcp" 2>/dev/null
		iface= dhcp=
	fi
	if [ -z "$iface" ]; then
		for mac in $(bluetoothctl devices Paired 2>/dev/null | awk '{ print $2 }'); do
			info=$(bluetoothctl info "$mac" 2>/dev/null)
			case $info in *"Connected: yes"*) ;; *) continue ;; esac
			case $info in *"$NAP"*) ;; *) continue ;; esac
			dev=/org/bluez/hci0/dev_$(echo "$mac" | tr : _)
			# Already up (this service restarted): take it as it is.
			if busctl get-property org.bluez "$dev" org.bluez.Network1 Connected 2>/dev/null | grep -q true; then
				out=$(busctl get-property org.bluez "$dev" org.bluez.Network1 Interface 2>&1)
			elif ! out=$(busctl call org.bluez "$dev" org.bluez.Network1 Connect s nap 2>&1); then
				say "$mac offers sharing but does not connect: $out"
				continue
			fi
			iface=$(echo "$out" | sed -n 's/^s "\(.*\)"$/\1/p')
			[ -n "$iface" ] || continue
			say "$iface from $mac"
			udhcpc -f -i "$iface" -s /usr/libexec/nura-bt-pan-dhcp &
			dhcp=$!
			break
		done
	fi
	sleep 10
done
