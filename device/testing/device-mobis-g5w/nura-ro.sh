#!/bin/sh
# shellcheck disable=SC1091
# Boot a read-only postmarketOS root from a FAT USB stick (the builder's -m ro).
# The stick:
#
#   nura/current             A or B: the slot NEMESIS.sh boots, and passes as nura.slot=
#   nura/<slot>/rootfs.sqfs  the root file system, squashfs, never written here
#   nura/data.img            ext4: the upper layer of /etc, and /var and /home;
#                            made here if the stick does not already have one
#
# Only for a command line with pmos_root=/run/nura/root (the slot's cmdline);
# nura-loop.sh boots nura/os.img otherwise. The whole root is mounted at
# /sysroot here, so the stock mount_root_partition is a no-op; pmos_root names
# the slot's loop device, so wait_root_partition finds "a" root, and the stock
# fsck/resize steps see squashfs and pass it by. The image's /etc/fstab must
# hold a non-comment line and neither / nor /boot by UUID, or init_2nd.sh waits
# for a pmOS_boot partition.
#
# Hooks run as `sh hook`: only mounts and files reach init_2nd.sh. Test
# overrides: NURA_CMDLINE, NURA_DEVS, NURA_STICK, NURA_SYSROOT, NURA_RUN,
# NURA_DATA_MIB.
[ -f ./init_functions.sh ] && . ./init_functions.sh
command -v get_uptime_seconds >/dev/null ||
	get_uptime_seconds() { cut -d. -f1 /proc/uptime; }

CMDLINE=$(cat "${NURA_CMDLINE:-/proc/cmdline}")
case " $CMDLINE " in *" pmos_root=/run/nura/root "*) ;; *) exit 0 ;; esac

RUN=${NURA_RUN:-/run/nura}
STICK=${NURA_STICK:-/run/nura-stick}
SYSROOT=${NURA_SYSROOT:-/sysroot}
DEVS=${NURA_DEVS:-"/dev/sd[a-z][0-9]* /dev/sd[a-z]"}
DATA_MIB=${NURA_DATA_MIB:-1024}
N=$STICK/nura

die() { echo "nura: $*"; exit 1; }

for m in loop vfat nls_cp437 nls_iso8859_1 usb_storage uas sd_mod squashfs overlay ext4; do
	modprobe "$m" 2>/dev/null || true
done

# The first FAT file system holding nura/current.
find_stick() {
	local dev start
	mkdir -p "$STICK"
	start=$(get_uptime_seconds)
	while :; do
		for dev in $DEVS; do
			[ -b "$dev" ] || continue
			# uid/gid: the system's first user owns the stick's files (usb/sync -w).
			mount -t vfat -o rw,flush,noatime,uid=10000,gid=10000 "$dev" "$STICK" 2>/dev/null || continue
			[ -f "$N/current" ] && { echo "nura: stick is $dev"; return 0; }
			umount "$STICK"
		done
		[ "$(get_uptime_seconds)" -ge $((start + 30)) ] && return 1
		sleep 0.5
	done
}

find_stick || die "no stick with nura/current"

# No console on the unit: this stage's kernel log goes to the stick until
# nura-stick.sh stops it.
mkdir -p "$STICK/nura-logs" 2>/dev/null
(
	while :; do
		dmesg > "$STICK/nura-logs/initramfs-dmesg.txt" 2>&1
		sleep 5
	done
) >/dev/null 2>&1 &
echo $! > /run/nura-dmesg.pid

# NEMESIS.sh's choice wins: it loaded this slot's kernel and initramfs, and
# the root's /lib/modules must match them.
slot=
set -f
for w in $CMDLINE; do
	case $w in nura.slot=?) slot=${w#nura.slot=} ;; esac
done
set +f
[ -n "$slot" ] || slot=$(tr -dc AB < "$N/current" | cut -c1)
case $slot in A | B) ;; *) die "no slot in nura.slot= or nura/current" ;; esac
SQ=$N/$slot/rootfs.sqfs
[ -f "$SQ" ] || die "no nura/$slot/rootfs.sqfs"

mkdir -p "$RUN" "$SYSROOT"
# --direct-io: no second page cache copy of the stick's blocks; not every file
# system takes it.
root=$(losetup --show -f -r --direct-io=on "$SQ" 2>/dev/null) ||
	root=$(losetup --show -f -r "$SQ") || die "cannot attach nura/$slot/rootfs.sqfs"
mount -t squashfs -o ro "$root" "$SYSROOT" || die "cannot mount nura/$slot/rootfs.sqfs"
ln -sf "$root" "$RUN/root"
echo "$slot" > "$RUN/slot"
echo "nura: root is slot $slot ($root)"

# data.img, made now if the stick has none yet, or RAM when it cannot be made
# or is broken: the system still boots, and forgets its changes.
D=$RUN/data
mkdir -p "$D"
data_img() {
	local dloop rc
	if [ ! -f "$N/data.img" ]; then
		echo "nura: making nura/data.img (${DATA_MIB} MiB)"
		# FAT has no holes: fallocate (or, failing that, truncate) sizes it in
		# full before mkfs.ext4 writes to it, as the builder's own make does.
		fallocate -l "${DATA_MIB}M" "$N/data.img.new" 2>/dev/null ||
			truncate -s "${DATA_MIB}M" "$N/data.img.new" || { echo "nura: cannot allocate data.img"; return 1; }
		mkfs.ext4 -q -F -L nura_data -E root_owner=0:0,lazy_itable_init=0,lazy_journal_init=0 "$N/data.img.new" ||
			{ echo "nura: mkfs.ext4 failed"; rm -f "$N/data.img.new"; return 1; }
		mv "$N/data.img.new" "$N/data.img"
	fi
	dloop=$(losetup --show -f "$N/data.img") || { echo "nura: cannot attach data.img"; return 1; }
	# Power goes with the ignition: replay the journal, and repair rather than
	# stop, since nobody is there to run fsck.
	e2fsck -p "$dloop" >/dev/null 2>&1
	rc=$?
	if [ $rc -ge 4 ]; then
		echo "nura: data.img: e2fsck -p returned $rc, repairing with -y"
		e2fsck -fy "$dloop" >/dev/null 2>&1
		rc=$?
	fi
	[ $rc -lt 4 ] && mount -t ext4 -o rw,noatime "$dloop" "$D" && return 0
	echo "nura: data.img unusable (e2fsck $rc)"
	losetup -d "$dloop" 2>/dev/null
	return 1
}
if ! data_img; then
	echo "nura: WARNING: /etc, /var and /home are in RAM this boot"
	mount -t tmpfs -o mode=755 nura-data "$D" || die "cannot mount a tmpfs"
fi
mkdir -p "$D/etc.upper" "$D/etc.work" "$D/var" "$D/home"
# /var and /home start as the image's own. Bound, not layered: what a later
# image adds there is not seen (systemd-tmpfiles makes the usual directories).
if [ ! -e "$D/.seeded" ]; then
	cp -a "$SYSROOT/var/." "$D/var/" && cp -a "$SYSROOT/home/." "$D/home/" &&
		touch "$D/.seeded"
fi

# Accounts the image added since these files were copied up (a new package's
# system user) would be hidden by the copies: append the missing names.
for f in passwd group shadow gshadow; do
	u=$D/etc.upper/$f
	[ -f "$u" ] && [ -f "$SYSROOT/etc/$f" ] || continue
	awk -F: 'NR == FNR { have[$1] = 1; next } !($1 in have)' "$u" "$SYSROOT/etc/$f" > "$u.nura-new"
	if [ -s "$u.nura-new" ]; then
		echo "nura: /etc/$f: added $(cut -d: -f1 "$u.nura-new" | tr '\n' ' ')"
		cat "$u.nura-new" >> "$u"
	fi
	rm -f "$u.nura-new"
done

# The lower layer changes under the upper with every slot switch: none of the
# features that record it (index, redirects, metacopy).
mount -t overlay overlay \
	-o "lowerdir=$SYSROOT/etc,upperdir=$D/etc.upper,workdir=$D/etc.work,index=off,redirect_dir=off,metacopy=off" \
	"$SYSROOT/etc" || die "cannot mount the /etc overlay"
mount --bind "$D/var" "$SYSROOT/var" || die "cannot bind /var"
mount --bind "$D/home" "$SYSROOT/home" || die "cannot bind /home"

# data.img stays reachable from the system, as the stick does (nura-stick.sh).
mount --move "$D" "$SYSROOT/mnt/nura-data" || echo "nura: no /mnt/nura-data in the image"
exit 0
