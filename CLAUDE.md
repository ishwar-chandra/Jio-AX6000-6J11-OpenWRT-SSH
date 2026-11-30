# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repository is

A **documentation + tooling repository and build kit** for replacing the stock firmware of the Jio AX6000 (model `JIDU6J11`, Qualcomm **IPQ9574/IPQ9554**, OpenWrt target `qualcommbe/ipq95xx`) with OpenWrt entirely over SSH. `build/build.sh` (driven by `Makefile`) produces the images from a pinned upstream tree; the repo also carries the flashing tools and the guides.

Firmware binaries (`*.ubi`, `*.bin`, `*.itb`, `*.zip`) are **gitignored**. `build/build.sh` writes them to `dist/` (also gitignored); do not commit images.

### Repository layout

| Path | Purpose |
| :--- | :--- |
| `scripts/flash.sh` | Phase-1 flasher, runs on the *stock* BusyBox firmware |
| `scripts/Jio_6J11_OpenWrt_Flasher.bat` | Windows one-click driver |
| `scripts/check-invariants.sh` | Guards the load-bearing constants and line endings; run before committing |
| `Makefile` | Entry point: `make fetch`, `make config`, `make image`, `make clean`, `make dist` |
| `build/` | The build kit: `build.sh`, pinned `.config`, `ubinize.cfg`, docs |
| `work/`, `dist/` | Generated and gitignored: cloned OpenWrt tree and output images |
| `docs/FINDINGS.md` | Reverse-engineering evidence for the 1.8 GHz floor and reboot cause |
| `packages/jidu6j11-tweaks/` | The whole configuration surface: `/etc/config/jidu6j11`, its init script and first-boot seeding |
| `packages/luci-app-jidu6j11/` | LuCI page for the same tunables |
| `patches/` | Kernel config, device-tree fragments, `diffconfig`, LED seeding — everything the build fork consumes |
| `docs/` | User and maintainer guides |

The rule for tuning: **nothing may be hard-coded.** Any numeric default belongs in `/etc/config/jidu6j11` (shipped in `/rom`, so a factory reset restores it and sysupgrade keeps it), never in a static `/etc/sysctl.d` fragment. The generated `/etc/sysctl.d/99-jidu6j11.conf` is an artifact and must stay out of any keep list.

## Commands

There are no build or test commands. The actions that matter are the flashing operations, all of which run against a live router on the user's LAN:

```bash
# Manual flash, phase 1 — run on the stock router (192.168.31.1)
scp -O openwrt-qualcommbe-*-initramfs-factory.ubi flash.sh root@192.168.31.1:/tmp/
ssh root@192.168.31.1 "sed -i 's/\r$//' /tmp/flash.sh; sh /tmp/flash.sh"

# Manual flash, phase 2 — run against temporary OpenWrt (192.168.1.1)
scp -O openwrt-qualcommbe-*-sysupgrade.bin root@192.168.1.1:/tmp/sysupgrade.bin
ssh root@192.168.1.1 "sysupgrade -v -n /tmp/sysupgrade.bin"
```

One-click path: `scripts/Jio_6J11_OpenWrt_Flasher.bat` (Windows, drives both phases with 90-second waits and filename auto-detection).

Do not execute `flash.sh` or the `.bat` from this machine. They destroy the router's stock partition layout with no recovery path.

## Architecture

Two-phase install, exploiting an A/B dual-boot slot scheme:

1. **Factory phase** — `scripts/flash.sh` runs on the *stock* Jio firmware. It reads `/proc/cmdline` (`ubi.mtd=`), determines the active slot (`rootfs` or `rootfs_1`), picks the opposite idle slot, resolves its MTD device via `/proc/mtd`, and derives offset/size from `/sys/class/mtd/$DEV/{offset,size}`. It then `ubidetach` + `ubiformat`s the idle slot with the initramfs image and rewrites the U-Boot environment (`mtdids`, `mtdparts`, `bootcmd`) so the next boot loads the `kernel` volume to RAM at `0x44000000`. Stock firmware in the active slot is left intact, so this phase is reversible.
2. **Sysupgrade phase** — hands off to OpenWrt's `jiorouter_initial_setup()` in the upstream `platform.sh`, which replaces `mtdparts` with a single `mtdparts=nand0:0xe100000@0x1700000(ubi)` spanning both former slots. This is the irreversible step; there is no stock recovery partition afterwards.

The offset/size/address constants above are shared by `scripts/flash.sh`, `docs/HOW_IT_WORKS.md`, and the upstream OpenWrt platform code. Changing one without the others produces a soft brick.

### Constraints that shape edits

- **`scripts/flash.sh` runs on BusyBox `ash` in the stock Jio firmware.** Keep it POSIX `sh`: no bashisms, no `local`, no arrays. Prefer shell built-ins and BusyBox tools (`ubidetach`, `ubiformat`, `fw_setenv`). The package init scripts in `packages/` run on OpenWrt instead and may use `local`, as the shipped `cpufreq` script does.
- **Run `scripts/check-invariants.sh` before committing.** It fails if `0x44000000`, the `ubi read` command, or `0xe100000@0x1700000` drift between code and docs, if line endings flip, or if a static `files/etc/sysctl.d/90-jidu6j11.conf` reappears.
- **Line endings are load-bearing** and enforced by `.gitattributes`. `*.sh` must stay LF (CRLF causes `illegal option` errors on the router); `*.bat` must stay CRLF. Never normalize either.
- **Never hardcode MTD numbers or slot names.** Units differ (`mtd23` vs `mtd24`) depending on which Jio OTA toggled the active slot. All detection must remain dynamic — this is the stated reason the script exists in its current form.
- **Only `*-initramfs-factory.ubi` works with this method.** The `*-squashfs-factory.ubi` variant from the same OpenWrt build requires `bootargs` that `flash.sh` deliberately does not set, and soft-bricks the device. Any change that adds `bootargs` handling must be reflected in both the script and `docs/TROUBLESHOOTING.md`.
- The UBI kernel volume must **not** set `vol_flags=autoresize` — U-Boot should read only the ~6 MiB FIT image so it does not clobber upper DRAM.

### Documentation is duplicated by design

The three exploit payloads and the partition constants appear verbatim in several files:

| Content | Locations |
| :--- | :--- |
| Three WebUI password-injection payloads | `README.md` §1.2, `docs/HOW_IT_WORKS.md`, `docs/TROUBLESHOOTING.md` (two places) |
| Partition merge offsets (`0xe100000@0x1700000`) | `README.md` §How It Works, `docs/HOW_IT_WORKS.md` |
| `ubinize` invocation and `ubinize.cfg` | `docs/HOW_IT_WORKS.md`, `docs/BUILDING_FIRMWARE.md` |
| U-Boot `mtdparts`/`bootcmd` | `scripts/flash.sh`, `docs/HOW_IT_WORKS.md` |

When editing any of these, propagate to every copy. Cross-file anchors (`../README.md#step-1-enable-ssh-on-stock-firmware`) break silently if headings are renamed.
