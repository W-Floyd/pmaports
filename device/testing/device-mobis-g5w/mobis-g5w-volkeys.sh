#!/bin/sh
# The volume keys of micomd's "micom keys" input (KEY_VOLUMEDOWN 114, KEY_VOLUMEUP
# 115) change the sound server's volume; LIVI follows the system volume and
# mobis-g5w-amp mirrors it onto the amp. Nothing else maps these keys: LIVI
# only binds the ones in 50-mobis-g5w.json.
# One 16-byte input_event (armv7: 8 bytes of time, type, code, 4 bytes of value)
# per read, so no tool has to flush a pipe; type 1 is a key, value 1 a press, 2 a repeat.
STEP=3%
until pactl info >/dev/null 2>&1; do sleep 1; done
while :; do
	dev=$(awk '/^N: Name="micom keys"/ { f = 1 } f && /^H:/ { for (i = 1; i <= NF; i++) if ($i ~ /^event/) { print "/dev/input/" $i; exit } }' /proc/bus/input/devices)
	[ -n "$dev" ] && [ -r "$dev" ] || { sleep 2; continue; }
	while ev=$(dd if="$dev" bs=16 count=1 2>/dev/null | od -An -tu2 -j8 -N8); do
		case $ev in
		*" 1 115 1 0" | *" 1 115 2 0") pactl set-sink-volume @DEFAULT_SINK@ +$STEP ;;
		*" 1 114 1 0" | *" 1 114 2 0") pactl set-sink-volume @DEFAULT_SINK@ -$STEP ;;
		esac
		[ -n "$ev" ] || break
	done
	sleep 1
done
