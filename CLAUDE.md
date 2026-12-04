# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repository is

A **documentation + tooling repository and build kit** for replacing the stock firmware of the Jio AX6000 (model `JIDU6J11`, Qualcomm **IPQ9574/IPQ9554**, OpenWrt target `qualcommbe/ipq95xx`) with OpenWrt entirely over SSH. `build/build.sh` (driven by `Makefile`) produces the images from a pinned upstream tree; the repo also carries the flashing tools and the guides.

Firmware binaries (`*.ubi`, `*.bin`, `*.itb`, `*.zip`) are **gitignored**. `build/build.sh` writes them to `dist/` (also gitignored); do not commit images.

### Repository layout

| Path | Purpose |
| :--- | :--- |
| `scripts/flash.sh` | Phase-1 flasher, runs on the *stock* BusyBox firmware |
| `scripts/flash.bat` | Windows one-click driver |
| `scripts/check-invariants.sh` | Guards the load-bearing constants and line endings; run before committing |
| `Makefile` | Entry point: `make fetch`, `make config`, `make image`, `make clean`, `make dist` |
| `build/` | The build kit: `build.sh`, pinned `.config`, `commit.txt`, `ubinize.cfg` |
| `work/`, `dist/` | Generated and gitignored: cloned OpenWrt tree and output images |
| `patches/apply-tree.sh` | Ports the device onto the pinned upstream tree; called by `build.sh` before defconfig |
| `docs/FINDINGS.md` | Reverse-engineering evidence for the 1.8 GHz floor and reboot cause |
| `packages/jidu6j11-tweaks/` | The whole configuration surface: `/etc/config/jidu6j11`, its init script and first-boot seeding |
| `packages/luci-app-jidu6j11/` | Lua CBI page for the same tunables |
| `patches/` | Kernel config, device-tree fragments, `diffconfig`, `platform.sh` — everything `apply-tree.sh` consumes |
| `docs/` | User and maintainer guides |

## Commands

### Build (from the repository root)

Host needs Linux, ~25 GB free disk and 8 GB RAM; the first build downloads a toolchain and takes hours. Dependencies (also installed by `.devcontainer/devcontainer.json` and CI):

```bash
sudo apt-get update
sudo apt-get install -y build-essential clang flex bison g++ gawk \
  gettext git libncurses-dev libssl-dev python3-setuptools rsync \
  swig unzip zlib1g-dev file wget cpio zstd patch
```

```bash
make fetch         # clone the pinned commit into work/openwrt
make config        # install packages, kernel fragment, DTS/platform patches, feeds, defconfig
make image         # config + compile + collect dist/ artifacts
JOBS=8 make image  # override parallelism (default: nproc, fallback 4)
make clean         # delete work/ and dist/
make dist          # create jidu6j11-build-kit.tar.gz
```

`make image` already includes fetch and config. `build/build.sh` also accepts `SRC=/path/to/openwrt` and `DIST=/path/to/out`.

**Pinned tree:** `build/configs/commit.txt` must stay an exact SHA; never substitute a moving branch. `fetch` no-ops once `work/openwrt` exists, so after changing the pin run `make clean` or delete `work/openwrt` — otherwise you keep rebuilding the old tree.

**Kernel fragment path:** the fragment lands at `target/linux/qualcommbe/config-6.18` in the OpenWrt tree (there is no `ipq95xx` path component). `apply-tree.sh` is idempotent; edit `patches/`, never the generated copy under `work/openwrt`.

### Checks

There is no unit-test or lint suite. Run the invariant check after changing scripts, patch/platform code, constants, or duplicated documentation:

```bash
bash scripts/check-invariants.sh
make verify                          # boot-layout check on dist/ artifacts
cd dist && sha256sum -c SHA256SUMS   # only after a build
```

`make verify` runs `scripts/verify-image.py`, which `build.sh` also calls during `collect`. It rejects a factory UBI whose `kernel` volume has no initramfs, a FIT without `load/entry = 0x41000000`, a missing/wrong UBI volume name or autoresize, and a sysupgrade tar with the wrong `CONTROL`/root layout. A kernel-only UBI panics while `bootcmd` points at that slot, so this is the pre-flash gate.

CI (`.github/workflows/build.yml`) runs the invariant check, then `make image`, on `v*` tags and manual dispatch, and attaches `dist/*` to the release.

### Flashing operations

These run against a live router on the user's LAN. **Do not execute `flash.sh` or the `.bat` from this machine** — they destroy the router's stock partition layout with no recovery path.

```bash
# Manual flash, phase 1 — run on the stock router (192.168.31.1)
scp -O dist/openwrt-qualcommbe-*-initramfs-factory.ubi scripts/flash.sh root@192.168.31.1:/tmp/
ssh root@192.168.31.1 "sed -i 's/\r$//' /tmp/flash.sh; sh /tmp/flash.sh"

# Manual flash, phase 2 — run against temporary OpenWrt (192.168.1.1)
scp -O dist/openwrt-qualcommbe-*-sysupgrade.bin root@192.168.1.1:/tmp/sysupgrade.bin
ssh root@192.168.1.1 "sysupgrade -v -n /tmp/sysupgrade.bin"
```

One-click path: `scripts/flash.bat` (Windows, drives both phases with 90-second waits and filename auto-detection). `scripts/flash.sh` honours `FACTORY=/tmp/<image>.ubi` and `DRY_RUN=1` (prints the plan, writes nothing) when reviewing a change, but still must not run on the development host.

## Architecture

### Two-phase install (A/B dual-boot slot scheme)

1. **Factory phase** — `scripts/flash.sh` runs on the *stock* Jio firmware. It reads `/proc/cmdline` (`ubi.mtd=`), determines the active slot (`rootfs` or `rootfs_1`), picks the opposite idle slot, resolves its MTD device via `/proc/mtd`, and derives offset/size from `/sys/class/mtd/$DEV/{offset,size}`. It then `ubidetach` + `ubiformat`s the idle slot with the initramfs image and rewrites the U-Boot environment (`mtdids`, `mtdparts`, `bootcmd`) so the next boot loads the `kernel` volume to RAM at `0x44000000`. Stock firmware in the active slot is left intact, so this phase is reversible.
2. **Sysupgrade phase** — hands off to `jiorouter_initial_setup()` in `patches/platform.sh` (installed over the upstream copy by `apply-tree.sh`), which replaces `mtdparts` with a single `mtdparts=nand0:0xe100000@0x1700000(ubi)` spanning both former slots and sets `CI_UBIPART="ubi"`. This is the irreversible step; there is no stock recovery partition afterwards.

The offset/size/address constants above are shared by `scripts/flash.sh`, `patches/platform.sh`, `docs/HOW_IT_WORKS.md`, `README.md`, and `CLAUDE.md`. Changing one without the others produces a soft brick; `scripts/check-invariants.sh` guards them.

### Build pipeline

`make image` → `build/build.sh build` → `configure` (fetch, `apply_kit`, feeds, defconfig) → `compile` → `collect`. `apply_kit` copies `packages/`, installs `build/configs/config`, appends `patches/kernel/config-jidu6j11` to the tree's `config-6.18`, then runs `apply-tree.sh`, which patches four places: the device DTS (rename `firmware`→`ubi`, resize to `0xe100000@0x1700000`, drop `customfs`), `image/ipq95xx.mk` (device block), `02_network` (LAN/WAN mapping), and `platform.sh`. `collect` normalises `openwrt-snapshot-*` names to `openwrt-qualcommbe-*`, builds the factory UBI with `ubinize`, packs the package feed, and writes `SHA256SUMS` (excluding itself).

### Configuration surface

The rule for tuning: **nothing may be hard-coded.** Any numeric default belongs in `/etc/config/jidu6j11` (shipped in `/rom`, so a factory reset restores it and sysupgrade keeps it), never in a static `/etc/sysctl.d` fragment. The init script reads UCI and generates `/etc/sysctl.d/99-jidu6j11.conf`; that generated file is an artifact and must stay out of any keep list. Keep LuCI CBI controls aligned with the UCI file and init-script behavior.

### Constraints that shape edits

- **`scripts/flash.sh` runs on BusyBox `ash` in the stock Jio firmware.** Keep it POSIX `sh`: no bashisms, no `local`, no arrays. Prefer shell built-ins and BusyBox tools (`ubidetach`, `ubiformat`, `fw_setenv`). Build and patch scripts are likewise POSIX `sh`; the init scripts under `packages/` run on OpenWrt and may use `local`.
- **Run `scripts/check-invariants.sh` before committing.** It fails if `0x44000000`, the `ubi read` command, or `0xe100000@0x1700000` drift between code and docs, if line endings flip, or if a static `files/etc/sysctl.d/*jidu6j11.conf` reappears.
- **Line endings are load-bearing** and enforced by `.gitattributes`. `*.sh` must stay LF (CRLF causes `illegal option` errors on the router); `*.bat` must stay CRLF. The check also rejects CRLF in the extensionless `init.d/jidu6j11`, `uci-defaults/90-jidu6j11`, and `usr/sbin/jidu6j11-thermal`.
- **Never hardcode MTD numbers or slot names.** Units differ (`mtd23` vs `mtd24`) depending on which Jio OTA toggled the active slot. All detection must remain dynamic through `/proc/cmdline`, `/proc/mtd`, and `/sys/class/mtd/` — this is the stated reason the script exists in its current form.
- **MTD partition labels are case-sensitive.** `patches/platform.sh` looks up `0:APPSBLENV`; the DTS must keep the uppercase labels the working device ships (`0:APPSBLENV`, `0:SBL1`, `Jio-Reserved`, `MFG`, `0:BDF`). `check-invariants.sh` guards this. Only `firmware`/`customfs` stay lowercase because `apply-tree.sh` rewrites/removes them by those names.
- **Only `*-initramfs-factory.ubi` works with this method.** The `*-squashfs-factory.ubi` variant from the same OpenWrt build requires `bootargs` that `flash.sh` deliberately does not set, and soft-bricks the device. Any change that adds `bootargs` handling must be reflected in both the script and `docs/TROUBLESHOOTING.md`.
- The UBI kernel volume must **not** set `vol_flags=autoresize` — U-Boot should read only the ~6 MiB FIT image so it does not clobber upper DRAM.
- `patches/config.diffconfig` and the `jidu6j11-idle-states.dtsi` / `jidu6j11-ramoops.dtsi` fragments are **not applied automatically**; the latter carry hardware-validation placeholders. Do not ship them as enabled device-tree changes without testing.
- `docs/evidence/` holds historical copies of the old shipped tuning as evidence only; never install them from a package.
- Kernel modules must come from the package feed built at the same commit as the image; an unrelated upstream snapshot feed fails vermagic checks.
- Commit subjects follow the existing log: `fix:`, `fix(build):`, `build:` — imperative and lowercase.

### Documentation is duplicated by design

The three exploit payloads and the partition constants appear verbatim in several files:

| Content | Locations |
| :--- | :--- |
| Three WebUI password-injection payloads | `README.md` §1.2, `docs/HOW_IT_WORKS.md`, `docs/TROUBLESHOOTING.md` (two places) |
| Partition merge offsets (`0xe100000@0x1700000`) | `README.md` §How It Works, `docs/HOW_IT_WORKS.md`, `patches/platform.sh` |
| `ubinize` invocation and `ubinize.cfg` | `docs/HOW_IT_WORKS.md`, `docs/BUILDING_FIRMWARE.md` |
| U-Boot `mtdparts`/`bootcmd` | `scripts/flash.sh`, `patches/platform.sh`, `docs/HOW_IT_WORKS.md` |

When editing any of these, propagate to every copy. Cross-file anchors (`../README.md#step-1-enable-ssh-on-stock-firmware`) break silently if headings are renamed. `AGENTS.md` in the working tree mirrors this file for other agents; keep them consistent if it is kept.
