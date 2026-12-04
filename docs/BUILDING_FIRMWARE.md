# Building from source (manual)

The automated path is `make image`; see `build/README.md`. This page is the
same procedure written out step by step, for when you want to see or change
what the script does.

## Prerequisites

- Linux host, ~25 GB free, 8 GB RAM recommended
- `git make gcc g++ unzip bzip2 gawk flex bison python3 perl cpio zstd patch`
- `rsync` (optional; the tree only uses it in its host prereq check)

## Step 1: Clone the pinned source

The kit pins one commit in `build/configs/commit.txt` and clones it from
upstream, mirroring `REMOTE` in `build/build.sh`. Fetching the exact SHA is
required — do not substitute a branch, or you will build an unknown tree:

```bash
git init openwrt
cd openwrt
git remote add origin https://github.com/openwrt/openwrt.git
git fetch --depth 1 origin "$(cat ../build/configs/commit.txt)" || exit 1
git checkout FETCH_HEAD
git rev-parse HEAD
```

## Step 2: Install the feeds

```bash
./scripts/feeds update -a
./scripts/feeds install -a
```

## Step 3: Install the kit

From the repository root:

```bash
cp -a packages/* openwrt/package/
cp build/configs/config openwrt/.config
cat patches/kernel/config-jidu6j11 >> openwrt/target/linux/qualcommbe/config-6.18
```

The config snapshot selects `CONFIG_TARGET_qualcommbe_ipq95xx_DEVICE_jiorouter_ax6000-jidu6j11`
and both kit packages. The kernel fragment adds CPU idle plumbing, pstore and
IKCONFIG, BBR, flow-table symbols, and disables panic-on-oops.

## Step 4: Configure

```bash
cd openwrt
make defconfig
```

The `ipq95xx` target is `qualcommbe/ipq95xx`, profile
`DEVICE_jiorouter_ax6000-jidu6j11`. If you prefer `menuconfig`, the relevant
lines are:

| Option | Value |
| :--- | :--- |
| **Target System** | `Qualcomm Technologies, Inc. IPQ50xx/IPQ60xx/IPQ807x/IPQ95xx` (`qualcommbe`) |
| **Subtarget** | `Qualcomm IPQ95xx` |
| **Target Profile** | `Jio AX6000 (JIDU6J11)` |

## Step 5: Build

```bash
make -j$(nproc)
```

The first build downloads and compiles the toolchain, so it takes hours. Later
builds are incremental.

## Step 6: Locate the output

```
bin/targets/qualcommbe/ipq95xx/
```

| File | Purpose |
| :--- | :--- |
| `openwrt-qualcommbe-ipq95xx-jiorouter_ax6000-jidu6j11-initramfs-uImage.itb` | FIT image for the factory UBI |
| `openwrt-qualcommbe-ipq95xx-jiorouter_ax6000-jidu6j11-squashfs-sysupgrade.bin` | Permanent sysupgrade |

The build also emits a `*-squashfs-factory.ubi`. Do not use it with the SSH
flashing method: it needs `bootargs` that `flash.sh` does not set and will
soft-brick the router.

## Step 7: Create the factory UBI

```bash
ubinize -o openwrt-qualcommbe-ipq95xx-jiorouter_ax6000-jidu6j11-initramfs-factory.ubi \
    -m 2048 -p 128KiB -s 2048 ubinize.cfg
```

with `ubinize.cfg` exactly as shipped in `build/ubinize.cfg`:

```ini
[kernel]
mode=ubi
image=<absolute path to the initramfs-uImage.itb>
vol_id=0
vol_name=kernel
vol_type=dynamic
vol_alignment=1
```

The geometry matches the SPI-NAND: `-m 2048` (2 KiB page), `-p 128KiB`
(eraseblock), `-s 2048` (sub-page). Do not add `vol_flags=autoresize`.

## Step 8: Flash

Use `scripts/flash.sh` or `scripts/flash.bat` exactly as the
main README describes. Phase 1 takes the initramfs `.ubi`, phase 2 the
`-squashfs-sysupgrade.bin`.

## Package feed

Kernel modules must match the kernel in the image. Publish the feed built from
the same commit (`bin/packages/`, or `dist/packages-ipq95xx.zip` written by the
kit) and point `/etc/apk/repositories.d/customfeeds.list` at it. An upstream
snapshot mirror builds against a different kernel hash and will reject
`kmod-*` packages.