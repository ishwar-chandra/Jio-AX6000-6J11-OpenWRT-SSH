# Jio AX6000 (JIDU6J11) — OpenWrt build kit

> **Build and install OpenWrt on the Jio AX6000 (JIDU6J11) over SSH — no UART, no screwdriver.**

![OpenWrt](https://img.shields.io/badge/OpenWrt-SNAPSHOT-blue)
![Target](https://img.shields.io/badge/Target-qualcommbe%2Fipq95xx-informational)
![Device](https://img.shields.io/badge/Device-Jio%20JIDU6J11-orange)
![Method](https://img.shields.io/badge/Method-SSH%20Only-green)
![License](https://img.shields.io/badge/License-GPL--3.0-blue)

---

## Disclaimer

> **For educational and research use, on hardware you own.**
>
> - Flashing custom firmware **voids the Jio/Reliance warranty**.
> - The final `sysupgrade` **permanently overwrites** the stock firmware. There is no stock recovery partition.
> - Interrupting the flash (power loss) **can brick the device**.
> - You accept full responsibility for any damage or data loss.
>
> See **[DISCLAIMER.md](DISCLAIMER.md)** for the full legal text.

---

## Table of Contents

- [What this is](#what-this-is)
- [Hardware](#hardware)
- [Repository layout](#repository-layout)
- [Build outputs](#build-outputs)
- [Prerequisites](#prerequisites)
- [Flashing guide](#flashing-guide)
  - [Step 1: Enable SSH on stock firmware](#step-1-enable-ssh-on-stock-firmware)
  - [Step 2: Back up the MFG partition](#step-2-back-up-the-mfg-partition)
  - [Method 1: One-click flasher](#method-1-one-click-flasher)
  - [Method 2: Manual flash](#method-2-manual-flash)
- [Post-install](#post-install)
  - [Set a root password](#set-a-root-password)
  - [Tuning and power management](#tuning-and-power-management)
  - [Installing extra packages](#installing-extra-packages)
  - [Disk space](#disk-space)
- [How the install works](#how-the-install-works)
- [Building the image](#building-the-image)
- [FAQ](#faq)
- [Troubleshooting](#troubleshooting)
- [Credits](#credits)
- [License](#license)

---

## What this is

A build kit and flashing toolset for the Jio AX6000 (model **JIDU6J11**), a
Qualcomm **IPQ9574/IPQ9554** Wi-Fi 6 router (`qcom,ipq9574`, OpenWrt target
`qualcommbe/ipq95xx`).

It contains:

- a reproducible build that produces the firmware images from a pinned
  upstream OpenWrt tree;
- a configuration package that exposes every tunable as UCI, shipped in
  `/rom` so a factory reset restores it;
- a LuCI page for those tunables;
- a fully SSH-based flashing path for a device that has never been opened.

The image follows **official kernel behaviour** for this SoC: `schedutil`
across the full OPP range (936 MHz–2.208 GHz), kernel thermal trips as the only
throttle, and no artificial frequency floor. The evidence behind that choice is
in **[docs/FINDINGS.md](docs/FINDINGS.md)**.

---

## Hardware

| | |
| :--- | :--- |
| SoC | Qualcomm IPQ9574 (reports `qcom,ipq9574`; IPQ9554/9570 silicon variants exist) |
| RAM | 512 MiB nominal, 434 MiB visible to Linux |
| Flash | 256 MiB Winbond SPI-NAND, 2 KiB pages, 128 KiB eraseblocks |
| Ethernet | QCA8075, 5 ports (4 LAN + 1 WAN) |
| 2.4 GHz | `ath11k`, built-in |
| 5 GHz | QCN9074 4×4 Wi-Fi 6 on PCIe (`ath11k_pci`) |
| USB | USB 3.0 |

---

## Repository layout

```
Makefile                      make fetch | config | image | clean | dist
build/                        the build recipe (build.sh, pinned .config, ubinize.cfg)
packages/jidu6j11-tweaks/     UCI config, init script, thermal daemon, first-boot seeding
packages/luci-app-jidu6j11/   LuCI page for the tunables
patches/                      kernel config fragment, package delta, deferred DTS fragments
scripts/flash.sh              phase-1 flasher (runs on the stock firmware)
scripts/flash.bat              Windows one-click driver
scripts/check-invariants.sh   guards the flash-layout constants and line endings
docs/                         BUILDING_FIRMWARE, FINDINGS, HOW_IT_WORKS, TROUBLESHOOTING
```

---

## Build outputs

`make image` writes to `dist/`:

| File | Purpose |
| :--- | :--- |
| `openwrt-qualcommbe-ipq95xx-jiorouter_ax6000-jidu6j11-initramfs-factory.ubi` | Phase 1, boots a temporary OpenWrt from RAM |
| `openwrt-qualcommbe-ipq95xx-jiorouter_ax6000-jidu6j11-squashfs-sysupgrade.bin` | Phase 2, permanent install |
| `openwrt-qualcommbe-ipq95xx-jiorouter_ax6000-jidu6j11-initramfs-uImage.itb` | Raw FIT for the temporary image |
| `packages-ipq95xx.zip` | Matching package feed for `apk` |
| `SHA256SUMS` | Checksums |

Use **only** the `initramfs` `.ubi` for phase 1. A `squashfs-factory.ubi` needs
`bootargs` that `flash.sh` does not set and will soft-brick the router.

Verify the images before flashing — a truncated upload is indistinguishable from
a bad image until the router fails to boot:

```bash
cd dist && sha256sum -c SHA256SUMS
```

---

## Prerequisites

**Building**

- Linux host, ~25 GB free disk, 8 GB RAM recommended
- `git make gcc g++ unzip bzip2 gawk flex bison python3 perl cpio zstd patch`
- `rsync` optional; the build script provides a version-only shim if it is
  missing (the tree never invokes it)

**Flashing**

- The Jio AX6000 on stock firmware
- An Ethernet cable from the PC to a LAN port
- OpenSSH (`ssh -V`); on Windows use the built-in client or the one-click `.bat`

---

## Flashing guide

### Step 1: Enable SSH on stock firmware

The stock firmware disables SSH. Its WebUI password form passes input to a
shell without sanitisation, so three crafted "passwords" enable a root shell.
Connect to `http://192.168.31.1`, open the password-change form, and submit
these three values in order, one submit each:

**1. Clear the root password**
```text
Aa1$(passwd${IFS}-d${IFS}root)
```

**2. Kill the restricted SSH daemon**
```text
Cc2$(killall${IFS}dropbear)
```

**3. Start a passwordless SSH daemon**
```text
Dd3$(dropbear${IFS}-B)
```

How it works: `Aa1`/`Cc2`/`Dd3` satisfy the password complexity rules;
`$(...)` is shell command substitution executed as root; `${IFS}` substitutes
for a space, which the form filters.

Verify:
```bash
ssh root@192.168.31.1
```
You should get a root shell without a password. `exit` to disconnect.

### Step 2: Back up the MFG partition

The `mfg` partition holds your device's MAC address, serial, default Wi-Fi keys
and the U-Boot/UART login password. Back it up before flashing. The device
number varies by unit, so resolve it by an **exact** name match (`grep -i mfg`
also matches names such as `MFG_DATA`, which would silently dump the wrong
partition):

```bash
ssh root@192.168.31.1 'for d in $(awk "{n=\$NF; gsub(/\"/,\"\",n); sub(/^0:/,\"\",n); if (n==\"MFG\") print \$1}" /proc/mtd); do cat "/dev/$d" > /tmp/mfg.bin; done; wc -c /tmp/mfg.bin 2>/dev/null || echo "NO MFG PARTITION FOUND - check /proc/mtd"' && scp -O root@192.168.31.1:/tmp/mfg.bin .
```

Confirm the byte count is non-zero and matches the partition size in `/proc/mtd`
before moving on. Without this file you have no UART password, and UART is the
only recovery path after a soft brick.

Read the credentials:
```bash
strings mfg.bin | grep -i -E "pass|pwd|uboot|jidu|user"
```

Keep `mfg.bin` safe. It is your only route back if you ever need UART recovery.

### Method 1: One-click flasher

1. Complete Step 1.
2. Put the factory `.ubi`, the `sysupgrade.bin`, `flash.sh` and `flash.bat` in
   one folder.
3. Run `flash.bat`.

It auto-detects the images, connects to `192.168.31.1`, uploads to `/tmp`,
flashes the idle slot, sets the U-Boot environment, waits 90 s, uploads the
sysupgrade to `192.168.1.1`, applies it, and waits 90 s again.

### Method 2: Manual flash

```bash
ssh-keygen -R 192.168.31.1

scp -O openwrt-qualcommbe-*-initramfs-factory.ubi flash.sh root@192.168.31.1:/tmp/

ssh root@192.168.31.1 "sed -i 's/\r$//' /tmp/flash.sh; sh /tmp/flash.sh"
```

`flash.sh` reads `/proc/cmdline` and `/proc/mtd` to find the idle slot, formats
it, writes the U-Boot environment and reboots. Wait 90 s, then:

```bash
ping 192.168.1.1
ssh-keygen -R 192.168.1.1

scp -O openwrt-qualcommbe-*-squashfs-sysupgrade.bin root@192.168.1.1:/tmp/sysupgrade.bin
ssh root@192.168.1.1 "sysupgrade -v -n /tmp/sysupgrade.bin"
```

Wait another 90 s. LuCI is at `http://192.168.1.1`.

---

## Post-install

### Wi-Fi on first boot

Both radios come up automatically as an open AP named **Openwrt** — no
password — so the router is reachable over Wi-Fi right after a flash or a
factory reset, even without an Ethernet cable. The AP is bridged to `lan`, so
it hands out the usual `192.168.1.x` DHCP lease.

The AP is seeded only once per radio: change the SSID or add WPA2/WPA3 in
*Network → Wireless* (or `/etc/config/wireless`) and later boots keep your
settings. `uci set jidu6j11.wireless.enabled='0'` restores the stock
disabled-radio behaviour on the next factory reset.

### Set a root password

LuCI → **System → Administration**, or:
```bash
ssh root@192.168.1.1
passwd
```

### Tuning and power management

Every tunable lives in `/etc/config/jidu6j11`, shipped in `/rom`. A factory
reset restores the defaults; a settings-keeping sysupgrade preserves your
edits.

- **LuCI:** *System → JIDU6J11 Tweaks* (General, CPU, Network, System).
- **Shell:** `uci show jidu6j11`.

**CPU.** The default profile is `performance`, which is the full official
range: 936 MHz at idle, up to 2.208 GHz under load, governed by `schedutil`.

| Profile | Range |
| :--- | :--- |
| `eco` | 936 MHz – 1.2 GHz |
| `balanced` | 936 MHz – 1.8 GHz |
| `performance` | 936 MHz – 2.208 GHz |
| `keep` / `none` | leave the range alone |

> Note there are **two unrelated profile options** in the same config file:
> `jidu6j11.cpu.profile` above selects the CPU frequency range, while
> `jidu6j11.settings.profile` (`default` / `low_memory`) selects the sysctl and
> conntrack defaults. Setting one does not affect the other. See
> `packages/jidu6j11-tweaks/README.md` for the full resolution order.

```bash
uci set jidu6j11.cpu.profile='balanced'
uci commit jidu6j11
/etc/init.d/jidu6j11 reload
```

`min_freq` / `max_freq` override the profile range if you need an exact value.

**Thermal.** The kernel's own trips handle safety: passive at 110 °C, critical
at 120–125 °C, with the cooling device allowed every OPP. Two optional extras
ship disabled:

```bash
uci set jidu6j11.thermal.enabled='1'     # earlier userspace cap: 85 C -> 1.8 GHz, 95 C -> 936 MHz
uci set jidu6j11.schedule.enabled='1'    # nightly ceiling, 23:00-07:00
uci commit jidu6j11
/etc/init.d/jidu6j11 reload
```

**Diagnostics.** `panic_on_oops=0` and a 10 s panic timeout mean a kernel oops
is logged and survived instead of rebooting. Kernel and system logs are
mirrored to `/overlay/jidu6j11-logs/`, so the next reset leaves evidence.

> Upstream Linux `ipq9574.dtsi` defines no CPU idle states, so idle cores stop
> their clocks (WFI) but do not enter a deeper power state. That is the current
> state of upstream support.

### Installing extra packages

The image ships a package feed matching its kernel. Publish the feed built by
`make image` (`dist/packages-ipq95xx.zip`, or `.tar.gz` if the build host has no
`zip`) or point `/etc/apk/repositories.d/customfeeds.list` at a matching host,
then:

```bash
apk update
apk add <package-name>
```

To install a package offline, upload it and add it directly:

```bash
scp -O <package-name>.apk root@192.168.1.1:/tmp/
ssh root@192.168.1.1 "apk add --allow-untrusted /tmp/<package-name>.apk"
```

Kernel modules require a package feed built from the same commit as the image;
an upstream snapshot mirror will reject them on kernel hash.

### Disk space

```
Filesystem                Size      Used Available Use% Mounted on
/dev/ubi0_2             177.5M    196.0K    172.6M   0% /overlay
```

| Volume | Name | Size | Purpose |
| :--- | :--- | :--- | :--- |
| `ubi0_0` | `kernel` | ~5 MiB | Kernel FIT |
| `ubi0_1` | `rootfs` | ~12 MiB | Read-only squashfs (`/rom`) |
| `ubi0_2` | `rootfs_data` | ~194 MiB | Writable overlay (`/overlay`, ~172 MB usable) |
| `ubi0_127` | `provisioning` | 248 KiB | UBI metadata |

---

## How the install works

1. **Phase 1.** The stock firmware uses A/B slots (`rootfs` / `rootfs_1`).
   `flash.sh` writes the initramfs image to the **idle** slot and points
   U-Boot at it. The stock firmware in the active slot is untouched, so this
   phase is reversible.
2. **Phase 2.** `sysupgrade` rewrites the U-Boot environment with a single
   `mtdparts=nand0:0xe100000@0x1700000(ubi)` and installs a unified UBI volume
   across both former slots. This is irreversible.

See **[docs/HOW_IT_WORKS.md](docs/HOW_IT_WORKS.md)** for the full detail.

---

## Building the image

```bash
make fetch     # clone the pinned OpenWrt tree into work/openwrt
make config    # install packages, append the kernel fragment, defconfig
make image     # compile, create the factory UBI, collect into dist/
make dist      # optional: tar the whole kit
```

See **[build/README.md](build/README.md)** for the pinned commit, prerequisites
and artifact list. `docs/BUILDING_FIRMWARE.md` has the equivalent manual steps.

---

## FAQ

**Can I go back to stock firmware?** No. After sysupgrade the dual-boot layout
is replaced by one unified partition.

**Is phase 1 safe?** Yes; it writes only the idle slot. Phase 2 writes the whole
NAND area and must not be interrupted.

**Why do units show different MTD numbers?** Jio OTA updates toggle the active
slot. The scripts detect it dynamically; never hardcode `mtd23`/`mtd24`.

**Which radio runs what?** 2.4 GHz on the SoC's built-in `ath11k`; 5 GHz on the
QCN9074 PCIe card (`ath11k_pci`).

---

## Troubleshooting

See **[docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)**.

---

## Credits

- **[@Sandiep](https://github.com/Sandiep)** — downstream device support,
  device-tree work and kernel packaging for this hardware.
- **[@themayankraut](https://github.com/themayankraut/Jio-AX6000-6J11-OpenWRT-SSH)**
  — published the earlier snapshot build that this project was tested and
  validated against before the current build kit existed. No files from that
  repository are used here; the current scripts are an independent rewrite.
- **OpenWrt Project** — [openwrt.org](https://openwrt.org/).
- Qualcomm IPQ9574/IPQ95xx kernel and OpenWrt contributors.

---

## License

GNU General Public License v3.0 — see [LICENSE](LICENSE).