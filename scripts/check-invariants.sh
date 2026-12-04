#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Fail if the load-bearing constants diverge across the files that must agree,
# or if line endings drift. These are the values that soft-brick the router if
# one copy changes without the others.
#
# Usage: scripts/check-invariants.sh   (exit 0 = OK, 1 = mismatch)

cd "$(dirname "$0")/.." || exit 2

fail=0
cr=$(printf '\r')

want() {
	# $1 = file, $2 = literal, $3 = label
	if grep -qF -- "$2" "$1" 2>/dev/null; then
		return 0
	fi
	echo "MISSING: $3 ('$2') not found in $1"
	fail=1
}

# Kernel load address must agree everywhere it is quoted.
# patches/platform.sh is the phase-2 copy: it is the one that writes the
# permanent install, so drift there bricks just as badly as drift in flash.sh.
want scripts/flash.sh        '0x44000000' 'kernel load address'
want docs/HOW_IT_WORKS.md    '0x44000000' 'kernel load address'
want CLAUDE.md               '0x44000000' 'kernel load address'
want patches/platform.sh     '0x44000000' 'kernel load address'

# The boot command must still read the kernel volume at that address.
want scripts/flash.sh        'ubi read 0x44000000 kernel' 'bootcmd read command'
want docs/HOW_IT_WORKS.md    'ubi read 0x44000000 kernel' 'bootcmd read command'
want patches/platform.sh     'ubi read 0x44000000 kernel' 'bootcmd read command'

# Merged partition geometry.
want README.md               '0xe100000@0x1700000' 'merged UBI partition'
want docs/HOW_IT_WORKS.md    '0xe100000@0x1700000' 'merged UBI partition'
want patches/platform.sh     '0xe100000@0x1700000' 'merged UBI partition'

# MTD labels are case-sensitive and the phase-2 hook looks one up by name.
# The shipped DTB uses uppercase "0:APPSBLENV"; a lowercase label makes
# find_mtd_index fail and aborts a fresh two-phase install.
DTS=patches/dts/ipq9574-jiorouter-ax6000-jidu6j11.dts
want "$DTS"                  'label = "0:APPSBLENV"' 'APPSBLENV partition label'
want patches/platform.sh     'find_mtd_index 0:APPSBLENV' 'phase-2 env partition lookup'
if grep -qF 'label = "0:appsblenv"' "$DTS" 2>/dev/null; then
	echo "CASE: $DTS uses lowercase '0:appsblenv'; platform.sh looks up '0:APPSBLENV'"
	fail=1
fi

# Line endings: .sh must be LF, .bat must be CRLF.
#
# Cover the scripts that run on the router, including the three with no ".sh"
# extension in the name: .../etc/init.d/jidu6j11, .../etc/uci-defaults/90-jidu6j11
# and .../etc/hotplug.d/ieee80211/20-jidu6j11-ap. CRLF in any of them causes the
# same BusyBox "illegal option" failure the *.sh rule guards against.
# Built as a newline-separated list: tracked *.sh files, plus these hardcoded
# extensionless ones. Duplicates are removed by the case guard below.
SHELL_FILES='scripts/flash.sh
scripts/check-invariants.sh
patches/apply-tree.sh
patches/platform.sh
packages/jidu6j11-tweaks/files/etc/init.d/jidu6j11
packages/jidu6j11-tweaks/files/etc/uci-defaults/90-jidu6j11
packages/jidu6j11-tweaks/files/etc/hotplug.d/ieee80211/20-jidu6j11-ap
packages/jidu6j11-tweaks/files/usr/sbin/jidu6j11-thermal'

# Re-checking a file twice is harmless, so no de-duplication is needed.
for f in $(git ls-files '*.sh'); do
	SHELL_FILES="$SHELL_FILES
$f"
done

for f in $(git ls-files '*.bat'); do
	[ -f "$f" ] || continue
	if ! grep -q "$cr" "$f" 2>/dev/null; then
		echo "LF: $f must use CRLF line endings"
		fail=1
	fi
done

for f in $SHELL_FILES; do
	[ -f "$f" ] || continue
	if grep -q "$cr" "$f" 2>/dev/null; then
		echo "CRLF: $f must use LF line endings"
		fail=1
	fi
done

# The generated sysctl fragment must never be shipped as a static file.
# The artifact is named 99-jidu6j11.conf (init.d writes that name); 90- was the
# old released-image name. Match both so neither can slip in.
for static_conf in $(git ls-files 'files/etc/sysctl.d/*jidu6j11.conf'); do
	echo "STATIC TUNING: $static_conf must be removed; use /etc/config/jidu6j11"
	fail=1
done
if [ -e files/etc/sysctl.d/99-jidu6j11.conf ]; then
	echo "STATIC TUNING: files/etc/sysctl.d/99-jidu6j11.conf must be removed; use /etc/config/jidu6j11"
	fail=1
fi

[ "$fail" -eq 0 ] && echo "invariants OK"
exit "$fail"