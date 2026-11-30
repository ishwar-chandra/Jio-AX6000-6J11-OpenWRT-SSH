# Why the released image ran hot, never throttled, and rebooted

Reverse-engineering notes for the `v1.0.1` (5 Nov 2026, kernel 6.18.60) image.
Everything below was read out of the shipped `squashfs-sysupgrade.bin` and the
runtime device tree; nothing is inferred from the repository's documentation.

## The culprit, in one line

The shipped image contains `/etc/config/cpufreq`, whose default profile pins
the CPU minimum frequency to 1.8 GHz:

```
config settings 'settings'
	option profile 'performance'

config profile 'performance'
	option governor 'schedutil'
	option min_freq '1800000'
	option max_freq '2208000'
```

It is applied by `/etc/init.d/cpufreq` (enabled as `S19cpufreq`):

```sh
echo "$min_freq" > "$dir/scaling_min_freq"
```

That single write is the whole problem.

## Why it breaks throttling

The kernel device tree (parsed from the runtime FDT; identical in upstream
Linux `arch/arm64/boot/dts/qcom/ipq9574.dtsi`) defines:

| Property | Value |
| :--- | :--- |
| CPU OPPs | 936, 1104, 1200, 1416, 1488, 1800, 2208 MHz |
| `cpu0..3-thermal` passive trip | 110 °C |
| `cpu0..3-thermal` critical trip | 120 °C |
| cooling map | `cooling-device = <&cpu0 THERMAL_NO_LIMIT THERMAL_NO_LIMIT>` |
| `idle-states` | **absent** (upstream has none for IPQ9574) |

The cooling map is correct and is allowed to use every OPP. But with
`scaling_min_freq = 1800000`, six of the seven OPPs are unreachable, so the
110 °C passive trip can only pull the ceiling from 2208 down to 1800 MHz. If
load continues past that, the next event is the 120 °C critical trip, whose
action is an emergency power-off/reset. The same pin also keeps the CPU at
1.8 GHz while idle, which is why the box sat near 50 °C with nothing running.

## Shipped vs upstream

| | Upstream `ipq9574.dtsi` | Shipped image |
| :--- | :--- | :--- |
| OPP table | 936–2208 MHz | identical |
| CPU thermal trips | passive 110 °C, critical 120 °C | identical |
| Cooling map | `THERMAL_NO_LIMIT` | identical |
| CPU idle states | none | none |
| cpufreq floor | kernel default (936 MHz) | **pinned 1800 MHz** |
| sysctl | kernel defaults | `90-jidu6j11.conf` (512 KiB TCP, `time_wait=20`, checksum off) |

Only the last two rows are downstream changes. They are the regression.

## The release is not reproducible from the published source

`Sandiep/openwrt` public branches: `JIDU6J11`, `JIDU6J11-PR`, `main`,
`qualcommbe-IPQ95XX-patches`, `qualcommbe-ath11k-ahb`, `temp-JIDU6J11-PR`.
GitHub code search returns **0** results in all of them for `cpufreq.settings`
and for `90-jidu6j11`. The branch `build.sh` uses (`JIDU6J11`, `ef46cf7`) has
no `cpufreq` package at all.

The released image was therefore built from an unpublished tree that adds
exactly the two files that cause the regression.

## Upstream / official status

Official OpenWrt does not support this device yet. Five pull requests exist
against `openwrt/openwrt`; two are open:

- #26498 — `SahilB69/openwrt:jidu6j11`
- #26551 — `AliLostInTheDark/openwrt:jiorouter-jidu6j11`

Per #26551 the hardware is the JioRouter AX6000 family (JIDU6111/6411/6611/
6711/6811/6911), an Arcadyan AL02-based IPQ9554/IPQ9574 board: 512 MiB RAM,
256 MiB SPI-NAND, QCA8075 5-port GbE, QCN9074 4×4 Wi-Fi 6 on PCIe, USB 3.0.

So "exact official" cannot be flashed today. This kit instead reproduces the
official **mechanism**: full OPP range, `schedutil`, kernel thermal only.

## What this build changes

- No `cpufreq` package and no `/etc/config/cpufreq`. CPU runs 936–2208 MHz
  under `schedutil`; idle sits at 936 MHz.
- No static `/etc/sysctl.d/90-jidu6j11.conf`. Values come from
  `/etc/config/jidu6j11`, defaulting to stock kernel values.
- `panic_on_oops=0` and `kernel.panic=10` instead of OpenWrt's
  `panic_on_oops=1` + 3 s, so an oops is logged and survived rather than
  looking like a silent reboot.
- Persistent kernel-log mirror to `/overlay/jidu6j11-logs/`, and the
  `PSTORE*`/`IKCONFIG_PROC` kernel symbols, so the next reset leaves evidence.

## What is not proven

The reboot mechanism above is consistent with every observation, but no log
from the reset survived (logs were RAM-only, no pstore). It is not confirmed
that any particular reboot was a 120 °C critical trip. The Wi-Fi firmware is
unchanged (2023 `evalQ` build), so an ath11k assert remains possible; it would
now be captured in `/overlay/jidu6j11-logs/`.

## Method and limitations

- Rootfs extracted with `7z` from `squashfs-sysupgrade.bin` (SquashFS 4.0, xz).
- Device tree parsed from `/sys/firmware/fdt` and from the FIT `kernel` file
  with a small FDT parser; thermal zones cross-checked via `/proc/device-tree`.
- Live device inspected read-only over SSH.
- Live web search was unavailable in the environment used for this analysis;
  upstream data came from the authenticated GitHub API and the kernel source.
- REA MCP tools were not registered in that environment, so extraction used
  standard tooling (7z, cpio, a local FDT parser).