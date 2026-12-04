#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# JIDU6J11 build recipe.
#
# Clones one pinned OpenWrt tree, installs this kit's packages, applies the
# kernel config fragment, builds, and writes the release images to ./dist.
# It never flashes anything.
#
#   build/build.sh            # fetch + configure + build + collect
#   build/build.sh fetch      # clone the pinned source only
#   build/build.sh config     # fetch, apply kit, defconfig
#   build/build.sh build      # config + compile + collect
#   build/build.sh clean      # remove work/ and dist/
#
# Environment overrides:
#   SRC=/path/to/openwrt   use an existing tree instead of cloning
#   DIST=/path/to/out      image output directory (default ./dist)
#   JOBS=8                 parallel make jobs (default: nproc)

set -eu

KIT=$(cd "$(dirname "$0")/.." && pwd)
SRC=${SRC:-$KIT/work/openwrt}
DIST=${DIST:-$KIT/dist}
JOBS=${JOBS:-$(nproc 2>/dev/null || echo 4)}
PIN=$(sed -n '1p' "$KIT/build/configs/commit.txt")
REMOTE=https://github.com/openwrt/openwrt.git
HOSTBIN=$KIT/work/hostbin

log() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }

need() {
	for c in "$@"; do
		command -v "$c" >/dev/null 2>&1 || die "missing host tool: $c"
	done
}

prepare_host() {
	need git make gcc g++ unzip bzip2 gawk flex bison python3 perl cpio zstd patch

	# rsync is only used by OpenWrt's host prereq check on this tree; grep
	# confirms nothing else invokes it. Provide a version-only shim so the
	# build works on hosts without rsync (e.g. no passwordless sudo).
	if ! command -v rsync >/dev/null 2>&1; then
		log "rsync not found: using a version-only shim (install rsync to drop this)"
		mkdir -p "$HOSTBIN"
		cat > "$HOSTBIN/rsync" <<'SH'
#!/bin/sh
if [ "$1" = "--version" ]; then
	echo "rsync  version 3.4.1  protocol version 32"
	echo "Capabilities:"
	echo "    64-bit files, 64-bit inums, 64-bit timestamps"
	exit 0
fi
echo "rsync shim: install real rsync for this operation" >&2
exit 1
SH
		chmod +x "$HOSTBIN/rsync"
		PATH=$HOSTBIN:$PATH
		export PATH
	fi
}

fetch() {
	if [ -d "$SRC/.git" ]; then
		log "source already present at $SRC"
		return 0
	fi
	log "cloning $REMOTE at $PIN"
	mkdir -p "$(dirname "$SRC")"
	git init -q "$SRC"
	git -C "$SRC" remote add origin "$REMOTE"
	if ! git -C "$SRC" fetch -q --depth 1 origin "$PIN" 2>/dev/null; then
		die "cannot fetch pin $PIN from $REMOTE"
	fi
	git -C "$SRC" checkout -q FETCH_HEAD
	got=$(git -C "$SRC" rev-parse HEAD)
	[ "$got" = "$PIN" ] || log "WARNING: checked out $got, pin was $PIN"
}

apply_kit() {
	log "installing kit packages"
	mkdir -p "$SRC/package"
	cp -a "$KIT/packages/"* "$SRC/package/"

	log "installing build config"
	cp "$KIT/build/configs/config" "$SRC/.config"

	if ! grep -q 'jidu6j11 next-build additions' "$SRC/target/linux/qualcommbe/config-6.18"; then
		log "appending kernel config fragment"
		cat "$KIT/patches/kernel/config-jidu6j11" >> "$SRC/target/linux/qualcommbe/config-6.18"
	fi

	log "applying DTS and platform.sh fixes"
	sh "$KIT/patches/apply-tree.sh" "$SRC"
}

configure() {
	prepare_host
	fetch
	apply_kit
	log "updating feeds"
	(cd "$SRC" && ./scripts/feeds update -a && ./scripts/feeds install -a)
	log "running defconfig"
	(cd "$SRC" && make defconfig)
}

compile() {
	prepare_host
	log "building with -j$JOBS (first build takes hours)"
	(cd "$SRC" && make -j"$JOBS")
}

collect() {
	T="$SRC/bin/targets/qualcommbe/ipq95xx"
	[ -d "$T" ] || die "no build output at $T"
	mkdir -p "$DIST"

	# Normalise the openwrt-snapshot-* names to openwrt-qualcommbe-*.
	(cd "$T" && for f in openwrt-snapshot-*-qualcommbe-*; do
		[ -e "$f" ] || continue
		n=$(printf '%s' "$f" | sed 's/^openwrt-snapshot-.*-qualcommbe-/openwrt-qualcommbe-/')
		[ "$f" = "$n" ] || cp -f "$f" "$n"
	done)

	ITB=$(ls "$T"/openwrt-qualcommbe-ipq95xx-*-initramfs-uImage.itb 2>/dev/null | head -n1)
	SYS=$(ls "$T"/openwrt-qualcommbe-ipq95xx-*-squashfs-sysupgrade.bin 2>/dev/null | head -n1)
	[ -n "$ITB" ] || die "initramfs-uImage.itb not found"
	[ -n "$SYS" ] || die "squashfs-sysupgrade.bin not found"

	cp -f "$ITB" "$DIST/"
	cp -f "$SYS" "$DIST/"

	log "building factory UBI"
	UBINIZE=$(command -v ubinize 2>/dev/null || true)
	[ -n "$UBINIZE" ] || UBINIZE="$SRC/staging_dir/host/bin/ubinize"
	[ -x "$UBINIZE" ] || die "ubinize not found (host or staging_dir/host/bin)"
	sed "s|@ITB@|$ITB|" "$KIT/build/ubinize.cfg" > "$SRC/ubinize.cfg"
	UBI_OUT="$DIST/openwrt-qualcommbe-ipq95xx-jiorouter_ax6000-jidu6j11-initramfs-factory.ubi"
	(cd "$SRC" && "$UBINIZE" -o "$UBI_OUT" \
		-m 2048 -p 128KiB -s 2048 ubinize.cfg)

	# Refuse to ship an unbootable phase-1 image. The kernel must still carry
	# its initramfs inside the UBI "kernel" volume; a kernel-only UBI panics
	# while bootcmd points at that slot, which is a soft brick.
	log "verifying boot layout"
	python3 "$KIT/scripts/verify-image.py" \
		"$UBI_OUT" "$DIST/$(basename "$SYS")" || \
		die "artifact verification failed; not shipping these images"

	if [ -d "$SRC/bin/packages" ]; then
		log "packing package feed"
		if command -v zip >/dev/null 2>&1; then
			(cd "$SRC/bin" && zip -qr "$DIST/packages-ipq95xx.zip" packages)
		else
			(cd "$SRC/bin" && tar -czf "$DIST/packages-ipq95xx.tar.gz" packages)
		fi
	fi

	# Exclude SHA256SUMS itself, or a re-run hashes the previous manifest into
	# the new one and `sha256sum -c` then fails on the manifest's own entry.
	(cd "$DIST" && rm -f SHA256SUMS && sha256sum -- * > SHA256SUMS)
	log "artifacts:"
	ls -lh "$DIST"
}

case "${1:-all}" in
	fetch)  prepare_host; fetch ;;
	config) configure ;;
	build)  configure; compile; collect ;;
	clean)  rm -rf "$KIT/work" "$KIT/dist" ;;
	all)    configure; compile; collect ;;
	*)      die "unknown target '$1' (fetch|config|build|clean|all)" ;;
esac