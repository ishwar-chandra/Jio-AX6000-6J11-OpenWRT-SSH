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
want scripts/flash.sh        '0x44000000' 'kernel load address'
want docs/HOW_IT_WORKS.md    '0x44000000' 'kernel load address'
want CLAUDE.md               '0x44000000' 'kernel load address'

# The boot command must still read the kernel volume at that address.
want scripts/flash.sh        'ubi read 0x44000000 kernel' 'bootcmd read command'
want docs/HOW_IT_WORKS.md    'ubi read 0x44000000 kernel' 'bootcmd read command'

# Merged partition geometry.
want README.md               '0xe100000@0x1700000' 'merged UBI partition'
want docs/HOW_IT_WORKS.md    '0xe100000@0x1700000' 'merged UBI partition'

# Line endings: .sh must be LF, .bat must be CRLF.
for f in scripts/*.sh; do
	[ -f "$f" ] || continue
	if grep -q "$cr" "$f"; then
		echo "CRLF: $f must use LF line endings"
		fail=1
	fi
done
for f in scripts/*.bat; do
	[ -f "$f" ] || continue
	if ! grep -q "$cr" "$f"; then
		echo "LF: $f must use CRLF line endings"
		fail=1
	fi
done

# The generated sysctl fragment must never be shipped as a static file.
if [ -e files/etc/sysctl.d/90-jidu6j11.conf ]; then
	echo "STATIC TUNING: files/etc/sysctl.d/90-jidu6j11.conf must be removed; use /etc/config/jidu6j11"
	fail=1
fi

[ "$fail" -eq 0 ] && echo "invariants OK"
exit "$fail"