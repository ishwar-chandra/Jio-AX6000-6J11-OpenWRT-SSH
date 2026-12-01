#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Apply the tree fixes the public JIDU6J11 branch lacks. Called by
# build/build.sh after cloning and before defconfig.
#
# 1. DTS: the public branch labels the merged region "firmware" at 160 MiB and
#    keeps a "customfs" partition inside it. The stock Jio layout and the
#    U-Boot environment used by this device expect one "ubi" region of
#    0xe100000 at 0x1700000. Rewrite the label and size, drop customfs.
# 2. platform.sh: the public branch has no jiorouter_initial_setup(), so it
#    never rewrites the U-Boot environment from the phase-1 idle slot to the
#    merged partition. Install the release-equivalent script.

set -eu

SRC=${1:?usage: apply-tree.sh <openwrt-src>}
DTS=$SRC/target/linux/qualcommbe/dts/ipq9574-jiorouter-ax6000-jidu6j11.dts
PLT=$SRC/target/linux/qualcommbe/ipq95xx/base-files/lib/upgrade/platform.sh

[ -f "$DTS" ] || { echo "apply-tree: missing $DTS" >&2; exit 1; }
[ -f "$PLT" ] || { echo "apply-tree: missing $PLT" >&2; exit 1; }

python3 - "$DTS" <<'PY'
import re, sys

path = sys.argv[1]
s = open(path).read()

# Merged region: "firmware" 0x0a000000 -> "ubi" 0x0e100000.
s = re.sub(r'label = "firmware";', 'label = "ubi";', s)
s = re.sub(r'reg = <0x01700000 0x0a000000>;', 'reg = <0x01700000 0x0e100000>;', s)

# customfs now sits inside the merged region; remove the whole node.
s = re.sub(r'\n\t*partition@0b700000 \{.*?\n\t*\};', '', s, flags=re.S)

open(path, 'w').write(s)
PY

grep -q 'label = "ubi"' "$DTS" || { echo "apply-tree: DTS label patch failed" >&2; exit 1; }
grep -q '0x01700000 0x0e100000' "$DTS" || { echo "apply-tree: DTS size patch failed" >&2; exit 1; }
if grep -qi 'customfs' "$DTS"; then
	echo "apply-tree: customfs still present" >&2
	exit 1
fi

install -m 0644 "$(dirname "$0")/platform.sh" "$PLT"
grep -q 'jiorouter_initial_setup' "$PLT" || { echo "apply-tree: platform.sh not installed" >&2; exit 1; }

# 3. image/ipq95xx.mk: the sysupgrade metadata must advertise the DTB
#    compatible (comma form), not the hyphenated profile name, otherwise
#    LuCI/sysupgrade rejects the image on the running device.
MK=$SRC/target/linux/qualcommbe/image/ipq95xx.mk
[ -f "$MK" ] || { echo "apply-tree: missing $MK" >&2; exit 1; }
python3 - "$MK" <<'PY'
import re, sys

p = sys.argv[1]
s = open(p).read()
if 'SUPPORTED_DEVICES := jiorouter,ax6000-jidu6j11' not in s:
    s = re.sub(
        r'(?m)^([ \t]*)DEVICE_VARIANT := JIDU6J11[ \t]*$',
        r'\1DEVICE_VARIANT := JIDU6J11\n\1SUPPORTED_DEVICES := jiorouter,ax6000-jidu6j11',
        s,
        count=1,
    )
if 'BOARD_NAME := jiorouter,ax6000-jidu6j11' not in s:
    s = re.sub(
        r'(?m)^([ \t]*)DEVICE_VARIANT := JIDU6J11[ \t]*$',
        r'\1DEVICE_VARIANT := JIDU6J11\n\1BOARD_NAME := jiorouter,ax6000-jidu6j11',
        s,
        count=1,
    )
open(p, 'w').write(s)
PY
grep -q 'SUPPORTED_DEVICES := jiorouter,ax6000-jidu6j11' "$MK" || {
	echo "apply-tree: SUPPORTED_DEVICES patch failed" >&2
	exit 1
}
grep -q 'BOARD_NAME := jiorouter,ax6000-jidu6j11' "$MK" || {
	echo "apply-tree: BOARD_NAME patch failed" >&2
	exit 1
}

# 4. The public device block omits the 2.4 GHz board-data package, so the
#    built-in ath11k radio has no BDF and never starts. Add it (and make sure
#    the IPQ9574 firmware package is present).
python3 - "$MK" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
need = "ipq-wifi-jiorouter_ax6000-jidu6j11"
if need not in s:
    s = s.replace(
        "ath11k-firmware-ipq9574 \\",
        "ath11k-firmware-ipq9574 " + need + " \\",
        1,
    )
open(p, 'w').write(s)
PY
grep -q 'ipq-wifi-jiorouter_ax6000-jidu6j11' "$MK" || {
	echo "apply-tree: ipq-wifi package patch failed" >&2
	exit 1
}

echo "apply-tree: patched DTS, platform.sh and SUPPORTED_DEVICES"
# 5. Kernel point release: the pin carries 6.18.34; track upstream 6.18.64.
KFILE=$SRC/target/linux/generic/kernel-6.18
if [ -f "$KFILE" ]; then
	python3 - "$KFILE" <<'PY'
import re, sys
p = sys.argv[1]
s = open(p).read()
s = re.sub(r'LINUX_VERSION-6\.18 = \.\d+', 'LINUX_VERSION-6.18 = .64', s)
s = re.sub(r'LINUX_KERNEL_HASH-6\.18\.\d+ = .*',
           'LINUX_KERNEL_HASH-6.18.64 = 020d45510c539972e6f14c5c71566878d3b7ef56fb082b3e09134f2ebaade562',
           s)
open(p, 'w').write(s)
PY
fi

# 6. That PPP backport does not apply to 6.18.64; it is optional, drop it.
rm -f "$SRC"/target/linux/generic/backport-6.18/625-v7.0-ppp-enable-TX-scatter-gather.patch
rm -f "$SRC"/target/linux/generic/backport-6.18/706-v7.2-bus-mhi-host-pci_generic-round-up-nr_irqs-to-a-power-of-two.patch
