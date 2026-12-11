#!/bin/sh
# systemd-shutdown runs this last, right before the reboot: after journald has
# stopped, the processes it could kill are gone and the file systems it could
# unmount are. What happened since (the kernel's log of that end) is otherwise
# lost, so it goes to the stick's nura-logs/shutdown.txt. The stick stays
# mounted (read-only by then: data.img on it keeps it busy), or is mounted again.
m=/mnt/nura-stick
if grep -q " $m " /proc/mounts; then
	mount -o remount,rw "$m" || exit 0
	again=
else
	mount -t vfat -o rw,noatime /dev/sda1 "$m" 2>/dev/null || exit 0
	again=1
fi
[ -d "$m/nura-logs" ] || exit 0
{
	echo "== systemd-shutdown: $1, uptime $(cut -d' ' -f1 /proc/uptime)"
	echo "-- processes"
	ps -o pid,stat,args 2>/dev/null || ps
	echo "-- mounts"
	cat /proc/mounts
	echo "-- loop devices"
	losetup -a 2>/dev/null
	echo "-- kernel log"
	dmesg
} > "$m/nura-logs/shutdown.txt" 2>&1
sync
if [ -n "$again" ]; then
	umount "$m"
else
	mount -o remount,ro "$m"
fi
exit 0
