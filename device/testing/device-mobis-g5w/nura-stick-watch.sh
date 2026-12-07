#!/bin/sh
# Reboots when the USB stick is pulled. The root and /home are files on it, so
# nothing works after, and the reboot hands the unit back to the vendor Android.
# Once the stick is gone only builtins run (nothing can be read from it): sysfs
# is RAM, the polls are builtins, and sysrq reboots without touching a disk.
dev=$(awk '$2 == "/mnt/nura-stick" { print $1 }' /proc/mounts | tail -n 1)
name=${dev#/dev/}
[ -n "$name" ] && [ -e "/sys/class/block/$name" ] || { echo "nura: no stick to watch"; exit 0; }
echo 1 > /proc/sys/kernel/sysrq 2>/dev/null
gone=0
while :; do
	if [ -e "/sys/class/block/$name" ]; then
		gone=0
	else
		# Twice in a row: a stick that flickers on a bump is not pulled.
		gone=$((gone + 1))
		if [ "$gone" -ge 2 ]; then
			echo "nura: $name is gone, rebooting" > /dev/kmsg
			echo b > /proc/sysrq-trigger
			exec reboot -f
		fi
	fi
	sleep 1
done
