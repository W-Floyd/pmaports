#!/bin/sh
# Confirms the slot (nura/tries back to 0). When this image starts LIVI, only
# once it has stayed up: a kiosk that crashes in a loop must not count as a good
# boot, or NEMESIS.sh would never go back to the other slot.
cd /mnt/nura-stick/nura || exit 1
if systemctl cat livi-kiosk.service >/dev/null 2>&1; then
	sleep 30
	systemctl is-active --quiet livi-kiosk.service || {
		echo "nura: livi-kiosk is not running: slot not confirmed"
		exit 1
	}
fi
echo 0 > tries.new && mv tries.new tries && sync
