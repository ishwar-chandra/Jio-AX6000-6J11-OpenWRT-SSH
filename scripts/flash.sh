#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# JIDU6J11 phase-1 flasher.
#
# Runs on the stock Jio firmware. Writes the initramfs image to the idle A/B
# slot and points U-Boot at it; the active slot is left untouched.
#
# Environment:
#   FACTORY=/tmp/image.ubi   image to flash (default: first *factory.ubi in /tmp)
#   DRY_RUN=1                print the plan and exit without writing
#
# Exit status: 0 on success (the device reboots), non-zero on any check.

set -eu

FACTORY=${FACTORY:-}
DRY_RUN=${DRY_RUN:-0}

say()  { printf '[jid] %s\n' "$*"; }
warn() { printf '[jid] warning: %s\n' "$*" >&2; }
fail() { printf '[jid] error: %s\n' "$*" >&2; exit 1; }

require_tools() {
	for t in ubidetach ubiformat fw_setenv fw_printenv awk sed dd head wc sleep sync reboot; do
		command -v "$t" >/dev/null 2>&1 || fail "required tool not found: $t"
	done
}

choose_image() {
	if [ -n "$FACTORY" ]; then
		[ -f "$FACTORY" ] || fail "image not found: $FACTORY"
		printf '%s\n' "$FACTORY"
		return 0
	fi
	# Only the initramfs factory image works: flash.sh sets bootcmd but not
	# bootargs, so a squashfs-factory image (which needs bootargs to find its
	# rootfs on NAND) soft-bricks the device. Never pick it silently.
	# The unquoted glob leaves the literal pattern when nothing matches, which
	# the -f test catches (verified under BusyBox ash).
	for f in /tmp/*factory.ubi; do
		case "$f" in
			*squashfs*) continue ;;
		esac
		[ -f "$f" ] || continue
		printf '%s\n' "$f"
		return 0
	done
	fail "no *initramfs-factory.ubi in /tmp (a *squashfs-factory.ubi would soft-brick: it needs bootargs)"
}

# Print "<mtdN> <hexsize>" for a partition label, empty if absent.
mtd_by_label() {
	awk -v label="$1" '
		$NF == "\"" label "\"" {
			dev = $1
			sub(/:$/, "", dev)
			print dev, $2
			exit
		}
	' /proc/mtd
}

active_slot() {
	tr ' ' '\n' < /proc/cmdline | sed -n 's/^ubi\.mtd=//p' | head -n 1
}

idle_slot_for() {
	case "$1" in
		rootfs)   printf 'rootfs_1\n' ;;
		rootfs_1) printf 'rootfs\n' ;;
		*)        fail "unexpected active slot: $1" ;;
	esac
}

main() {
	[ "$(id -u)" = "0" ] || fail "run as root"
	require_tools

	img=$(choose_image)
	[ -s "$img" ] || fail "image is empty: $img"

	magic=$(dd if="$img" bs=1 count=4 2>/dev/null || true)
	[ "$magic" = "UBI#" ] || fail "$img is not a UBI image (magic '$magic')"

	active=$(active_slot)
	[ -n "$active" ] || fail "cannot read ubi.mtd= from /proc/cmdline"
	idle=$(idle_slot_for "$active")

	say "image       : $img"
	say "active slot : $active"
	say "target slot : $idle"

	set -- $(mtd_by_label "$idle")
	dev=${1:-}
	mtd_hex=${2:-}
	[ -n "$dev" ] || fail "partition '$idle' not present in /proc/mtd"
	num=${dev#mtd}
	off=$(printf '0x%x' "$(cat "/sys/class/mtd/$dev/offset")")

	if [ -r "/sys/class/mtd/$dev/size" ]; then
		slot_bytes=$(cat "/sys/class/mtd/$dev/size")
		siz=$(printf '0x%x' "$slot_bytes")
	else
		slot_bytes=$((0x$mtd_hex))
		siz="0x$mtd_hex"
	fi

	img_bytes=$(wc -c < "$img")
	[ "$img_bytes" -le "$slot_bytes" ] || \
		fail "image is $img_bytes bytes but the slot holds only $slot_bytes"

	say "device      : /dev/$dev (mtd $num)"
	say "offset/size : $off / $siz"
	say "image bytes : $img_bytes"

	if [ "$DRY_RUN" = "1" ]; then
		say "dry run: would detach UBI, write the image and rewrite the environment"
		return 0
	fi

	say "backing up the current U-Boot environment to /tmp/uboot-env.backup"
	fw_printenv > /tmp/uboot-env.backup 2>/dev/null || warn "could not read the environment"

	say "detaching existing UBI on mtd $num (if any)"
	ubidetach -m "$num" 2>/dev/null || true

	say "writing the image; do not power off"
	ubiformat "/dev/$dev" -y -f "$img"

	say "pointing U-Boot at $idle"
	fw_setenv mtdids 'nand0=nand0'
	fw_setenv mtdparts "mtdparts=nand0:${siz}@${off}(${idle})"
	fw_setenv bootcmd "ubi detach; ubi part ${idle}; ubi read 0x44000000 kernel; bootm 0x44000000"
	sync

	say "finished; rebooting in 5 seconds"
	sleep 5
	reboot
}

main "$@"