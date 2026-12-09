#!/bin/sh
# Brings a LIVI config written by an older image up to this one's preset: LIVI
# reads its preset.d only for keys its config lacks, and it writes every key.
# Each step runs once per config (its marker) and leaves a value the user set.
d=${NURA_LIVI_DIR:-/home/user/.config/LIVI}
mkdir -p "$d" || exit 1

# The MFi coprocessor: i2c-0 with its reset line, gpa 11, as the power pin. LIVI's
# defaults (bus 2, no pin) mean nobody chose; an older LIVI lacked the keys.
m=$d/.nura-mfi-i2c0
if [ ! -e "$m" ]; then
	for f in "$d/config.json" "$d/backup.json"; do
		[ -e "$f" ] || continue
		jq -e '(.carPlayMfiI2cBus // 2) == 2 and (.carPlayMfiPowerGpio // -1) == -1' \
			"$f" >/dev/null || continue
		# Written over in place, keeping the file's owner and mode.
		jq '.carPlayMfiI2cBus = 0 | .carPlayMfiPowerGpio = 11' "$f" > "$f.nura" &&
			cat "$f.nura" > "$f" && rm "$f.nura" &&
			echo "nura: ${f##*/}: MFi coprocessor on i2c-0, pin 11"
	done
	touch "$m"
fi
