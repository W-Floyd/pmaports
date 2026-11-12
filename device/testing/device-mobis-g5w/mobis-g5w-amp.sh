#!/bin/sh
# The amp follows the LIVI shell's sound server. Its mute and volume are the micom's, so
# the default sink's state is mirrored onto them with stock's own frames
# (captured from the stock micomd's UART, sent through micomd's control socket,
# which refuses anything not on its allowed list):
#   mute: 0x020B set; the first unmute brings the amp up as stock does on a
#   source switch (set, mode Media, volume, then 0x0238 release), later ones
#   only release.
#   volume: the I2S card's "Master Playback Volume" (0-35, no register behind
#   it), which the sound server takes for hardware volume, so the samples stay
#   at full scale; each change becomes a 0x0203 frame at that level. Every
#   session starts at START, not at what the last one left: the amp's ceiling
#   is too loud to come back to unasked. So nothing is ever stored: each frame
#   carries bit 7, stock's "don't keep as the last volume", as stock sets for
#   a volume it won't return to (MicomAudioService.sendVolumeCommandToMicom).
#   Without it the micom writes its EEPROM on every step of the knob.
C=/run/micomd.ctl
SET=ff850201020b0003020170
MODE=ff850201020100030e0077
REL=ff85020102380003020042
# without the card's control (an older kernel), the lowest volume stock sent
FALLBACK=22
START=40%

# Fails while the socket is unreachable: micomd recreates it root-only when it
# moves to the car's variant, before its unit hands it to wheel again.
send() { micomd -send "$C" "$1" >/dev/null 2>&1; }

level() {
	v=$(amixer -c 0 cget name='Master Playback Volume' 2>/dev/null |
		sed -n 's/^  : values=\([0-9]*\).*/\1/p')
	echo "${v:-$FALLBACK}"
}

# 0x0203, header 85 02 01 02, payload level | 0x80; the checksum works out to
# 0x7a XOR the payload.
volume_frame() {
	b=$(($1 | 0x80))
	printf 'ff85020102030002%02x%02x' $b $((0x7a ^ b))
}

# micomd's control socket and the sound server come up with the shell.
until [ -S "$C" ] && pactl info >/dev/null 2>&1; do sleep 1; done
pactl set-sink-volume @DEFAULT_SINK@ "$START"

# A step counts as done only once micomd took its frames; a failed one is
# retried on the next event or tick.
state=
ready=
sent=
apply() {
	case "$(pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null)" in
	*yes)
		[ "$state" = muted ] && return
		send $SET || return
		state=muted
		;;
	*no)
		l=$(level)
		if [ -z "$ready" ]; then
			send $SET && send $MODE && send "$(volume_frame "$l")" || return
			sent=$l
			ready=1
			# stock waits 0.2-1.3 s before the release
			sleep 0.3
		fi
		if [ "$state" != up ]; then
			send $REL || return
			state=up
		fi
		if [ "$l" != "$sent" ]; then
			send "$(volume_frame "$l")" || return
			sent=$l
		fi
		;;
	esac
}

retry=
try() {
	if apply; then
		retry=
	else
		[ -n "$retry" ] || echo "micomd took no frame on $C, retrying" >&2
		retry=1
	fi
}

try
# Ticks drive the retries; both end with the sound server, and the unit
# restarts the script for the next one.
{
	pactl subscribe &
	while kill -0 $! 2>/dev/null; do
		sleep 2
		echo tick
	done
} | while read -r l; do
	case "$l" in
	tick) [ -n "$retry" ] && try ;;
	*"on sink "* | *"on server"*) try ;;
	esac
done
