# Build kit

Everything needed to produce the JIDU6J11 OpenWrt images from a clean host.
It clones one pinned upstream tree, drops this repository's packages and
kernel fragment on top, builds, and writes the release artifacts to `dist/`.
Nothing is flashed.

## Prerequisites

- Linux host, ~25 GB free, 8 GB RAM recommended (4 GB works with `-j2`)
- `git make gcc g++ unzip bzip2 gawk flex bison python3 perl cpio zstd patch`
- `rsync` is optional: the tree only uses it in its host prereq check, so the
  script installs a version-only shim when it is missing
- `binutils` for `ubinize` (OpenWrt builds it into `staging_dir/host/bin`, and
  the script falls back to the host copy)

## Use

```sh
make fetch        # clone the pinned tree into work/openwrt
make config       # apply packages + kernel fragment, run defconfig
make image        # compile and collect images into dist/
```

Or run the script directly:

```sh
build/build.sh            # full build
build/build.sh clean      # remove work/ and dist/
SRC=/path/to/openwrt build/build.sh build
JOBS=8 build/build.sh build
```

## What is pinned

| | |
|---|---|
| Source | `https://github.com/openwrt/openwrt.git` (mirrors `REMOTE` in `build/build.sh`) |
| Commit | `build/configs/commit.txt` |
| Build config | `build/configs/config` — full `.config` snapshot |
| Kernel fragment | `patches/kernel/config-jidu6j11` — appended to `target/linux/qualcommbe/config-6.18` |
| Packages | `packages/jidu6j11-tweaks`, `packages/luci-app-jidu6j11` |

The tree is cloned at the pinned SHA, not just a branch, so a moved branch does
not silently change the output. Fetching the exact SHA is required: if it cannot
be fetched the script stops with an error rather than building an unknown tree.
If the checked-out SHA does not match the pin, the script prints a warning but
continues, so check the `build.sh` log for a SHA mismatch line.

## Outputs

```
dist/openwrt-qualcommbe-ipq95xx-jiorouter_ax6000-jidu6j11-initramfs-factory.ubi
dist/openwrt-qualcommbe-ipq95xx-jiorouter_ax6000-jidu6j11-initramfs-uImage.itb
dist/openwrt-qualcommbe-ipq95xx-jiorouter_ax6000-jidu6j11-squashfs-sysupgrade.bin
dist/packages-ipq95xx.zip          (or .tar.gz if zip is absent)
dist/SHA256SUMS
```

Flash with `scripts/flash.sh` exactly as the main README describes. The factory
image must be the **initramfs** `.ubi`, never a squashfs-factory image.

## Why not the fork's own build script

`Sandiep/OpenWRT-JIDU6x11-Builds/build.sh` clones the branch and runs plain
`make`. It does not pin a commit, does not include this kit's configuration
package, and produces the same 1.8 GHz floor the released image shipped with.
See `docs/FINDINGS.md` for the evidence.