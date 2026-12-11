#!/bin/sh
# The volume keys of micomd's "micom keys" input (KEY_VOLUMEDOWN 114, KEY_VOLUMEUP
# 115) move the amp one level, as stock does: the I2S card's "Master Playback
# Volume" holds stock's levels 0-45, and the sound server takes it for its
# hardware volume, so LIVI follows the system volume and mobis-g5w-amp mirrors
# it onto the amp. Nothing else maps these keys: LIVI only binds the ones in
# 50-mobis-g5w.json.
# One 16-byte input_event (armv7: 8 bytes of time, type, code, 4 bytes of value)
# per read, so no tool has to flush a pipe; type 1 is a key, value 1 a press, 2 a repeat.
CTL="name=Master Playback Volume"
# Without the card's control (an older kernel), the sound server's volume.
STEP=3%
step() {
	v=$(amixer -c 0 cget "$CTL" 2>/dev/null | sed -n 's/^  : values=\([0-9]*\).*/\1/p')
	if [ -z "$v" ]; then
		pactl set-sink-volume @DEFAULT_SINK@ "$1$STEP"
		return
	fi
	v=$((v $1 1))
	[ "$v" -ge 0 ] && [ "$v" -le 45 ] || return 0
	amixer -c 0 -q cset "$CTL" "$v"
}
until pactl info >/dev/null 2>&1; do sleep 1; done
while :; do
	dev=$(awk '/^N: Name="micom keys"/ { f = 1 } f && /^H:/ { for (i = 1; i <= NF; i++) if ($i ~ /^event/) { print "/dev/input/" $i; exit } }' /proc/bus/input/devices)
	[ -n "$dev" ] && [ -r "$dev" ] || { sleep 2; continue; }
	while ev=$(dd if="$dev" bs=16 count=1 2>/dev/null | od -An -tu2 -j8 -N8); do
		case $ev in
		*" 1 115 1 0" | *" 1 115 2 0") step + ;;
		*" 1 114 1 0" | *" 1 114 2 0") step - ;;
		esac
		[ -n "$ev" ] || break
	done
	sleep 1
done
