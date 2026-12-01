#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Port the JIDU6J11 device onto the pinned upstream OpenWrt tree. Called by
# build/build.sh after cloning and before defconfig.
#
# The base is upstream openwrt/openwrt at the 6.18.60 kernel point release --
# the same kernel the v1.0.1 snapshot build shipped. Upstream carries the
# qualcommbe/ipq95xx target, the IPQ9574 AHB driver support
# (package/kernel/mac80211/patches/ath11k/953-wifi-ath11k-support-ipq9574.patch)
# and the IPQ9574 firmware package, so only the device itself is missing:
#
#   1. the device tree                       target/linux/qualcommbe/dts/
#   2. the image definition                  target/linux/qualcommbe/image/ipq95xx.mk
#   3. the LAN/WAN mapping                   .../ipq95xx/base-files/etc/board.d/02_network
#   4. the sysupgrade platform hook          .../ipq95xx/base-files/lib/upgrade/platform.sh
#
# Step 4 installs this kit's own release-equivalent platform.sh, which adds
# jiorouter_initial_setup() (rewrites the U-Boot environment for the merged
# partition) and sets CI_UBIPART="ubi".

set -eu

SRC=${1:?usage: apply-tree.sh <openwrt-src>}
HERE=$(cd "$(dirname "$0")" && pwd)

DTS=$SRC/target/linux/qualcommbe/dts/ipq9574-jiorouter-ax6000-jidu6j11.dts
MK=$SRC/target/linux/qualcommbe/image/ipq95xx.mk
NET=$SRC/target/linux/qualcommbe/ipq95xx/base-files/etc/board.d/02_network
PLT=$SRC/target/linux/qualcommbe/ipq95xx/base-files/lib/upgrade/platform.sh

for f in "$MK" "$NET" "$PLT"; do
	[ -f "$f" ] || { echo "apply-tree: missing $f" >&2; exit 1; }
done

# ---------------------------------------------------------------- 1. DTS
#
# The device tree comes from the public JIDU6J11 branch. Its NAND layout is
# the pre-merge one: a "firmware" region of 160 MiB plus a "customfs"
# partition inside it. The stock Jio layout, this kit's flasher and the
# U-Boot environment all expect a single "ubi" region of 0xe100000 at
# 0x1700000, so rewrite the label and size and drop customfs.

install -m 0644 "$HERE/dts/ipq9574-jiorouter-ax6000-jidu6j11.dts" "$DTS"

python3 - "$DTS" <<'PY'
import re, sys

path = sys.argv[1]
s = open(path).read()

s = re.sub(r'label = "firmware";', 'label = "ubi";', s)
s = re.sub(r'reg = <0x01700000 0x0a000000>;', 'reg = <0x01700000 0x0e100000>;', s)
s = re.sub(r'\n\t*partition@0b700000 \{.*?\n\t*\};', '', s, flags=re.S)

open(path, 'w').write(s)
PY

grep -q 'label = "ubi"' "$DTS" || { echo "apply-tree: DTS label patch failed" >&2; exit 1; }
grep -q '0x01700000 0x0e100000' "$DTS" || { echo "apply-tree: DTS size patch failed" >&2; exit 1; }
if grep -qi 'customfs' "$DTS"; then
	echo "apply-tree: customfs still present" >&2
	exit 1
fi

# ------------------------------------------------------- 2. image definition

if ! grep -q 'Device/jiorouter_ax6000-jidu6j11' "$MK"; then
	cat "$HERE/device-ipq95xx.mk" >> "$MK"
fi
grep -q 'Device/jiorouter_ax6000-jidu6j11' "$MK" || {
	echo "apply-tree: device block not installed" >&2
	exit 1
}

# --------------------------------------------------------- 3. LAN/WAN mapping

python3 - "$NET" <<'PY'
import re, sys

path = sys.argv[1]
s = open(path).read()

if 'jiorouter,ax6000-jidu6j11' in s:
    sys.exit(0)

lines = s.splitlines(True)
for i, line in enumerate(lines):
    if re.match(r'^[ \t]*\*\)', line):
        break
else:
    sys.exit("02_network: no fallback branch to anchor on")

block = (
    "\tjiorouter,ax6000-jidu6j11)\n"
    "\t\tucidef_set_interfaces_lan_wan \"lan1 lan2 lan3 lan4\" \"wan\"\n"
    "\t\t;;\n"
)

lines.insert(i, block)
open(path, 'w').write(''.join(lines))
PY

grep -q 'jiorouter,ax6000-jidu6j11' "$NET" || {
	echo "apply-tree: 02_network patch failed" >&2
	exit 1
}

# ------------------------------------------------------ 4. sysupgrade hook

install -m 0644 "$HERE/platform.sh" "$PLT"
grep -q 'jiorouter_initial_setup' "$PLT" || {
	echo "apply-tree: platform.sh not installed" >&2
	exit 1
}

echo "apply-tree: device ported (DTS, image block, 02_network, platform.sh)"
