# Next-build patch set

This directory holds the build-fork changes for the next JIDU6J11 image.

`build/build.sh` applies **automatically**: the package trees in `packages/`,
`build/configs/config`, and `patches/kernel/config-jidu6j11`. The rest —
`config.diffconfig` and the `dts/` fragments — is documentation for a manual
fork change; the DTS fragments are deliberately **not** applied by the kit
because their memory addresses and PSCI idle parameters need validation on
hardware.

Nothing here touches the router's flash path: `scripts/flash.sh`,
`/lib/upgrade/platform.sh` and the three load-bearing constants are unchanged
by design.

Apply in this order.

## 1. Packages

Copy both trees into the fork's package directory (or add this repo as a feed):

```
cp -a packages/jidu6j11-tweaks     <build>/package/jidu6j11-tweaks
cp -a packages/luci-app-jidu6j11   <build>/package/luci-app-jidu6j11
```

`jidu6j11-tweaks` is the whole configuration surface. It installs
`/etc/config/jidu6j11`, `/etc/init.d/jidu6j11` and
`/etc/uci-defaults/90-jidu6j11` into `/rom`, so a factory reset restores the
defaults and a settings-keeping sysupgrade keeps the user's edits.

`luci-app-jidu6j11` adds the System → JIDU6J11 Tweaks page. If the LuCI tree
has dropped the Lua CBI runtime, add `+luci-compat` to `LUCI_DEPENDS`.

## 2. Kernel config

Merge `kernel/config-jidu6j11` into
`target/linux/qualcommbe/config-6.18` (the exact path `build/build.sh` appends
to; there is no `/ipq95xx/` segment). The important ones:

| Symbol | Why |
| :--- | :--- |
| `CONFIG_ARM_PSCI_CPUIDLE`, `CONFIG_DT_IDLE_STATES` | Without an idle driver `/sys/devices/system/cpu/cpuidle/` stays empty, which is why four cores never idle today |
| `CONFIG_PSTORE_RAM`, `CONFIG_IKCONFIG_PROC` | The only way to see why a reboot happened; today a crash leaves nothing behind |
| `CONFIG_TCP_CONG_BBR` | Selectable congestion control, no longer a fixed value |
| `CONFIG_NF_FLOW_TABLE`, `CONFIG_NFT_FLOW_OFFLOAD` | Software flow offloading |

**Two of these need device-tree to actually work**, and the kit does not supply
it yet:

- `CONFIG_ARM_PSCI_CPUIDLE` + `CONFIG_DT_IDLE_STATES` make the driver *look* for
  CPU idle states. `dts/jidu6j11-idle-states.dtsi` defines them but is **not**
  `#include`d by the board DTS, so no states are found and
  `/sys/devices/system/cpu/cpuidle/state0..N` stays empty. Until that fragment is
  included and validated on hardware, these symbols buy nothing.
- `CONFIG_PSTORE_RAM` gives the kernel the pstore code, but without a
  `ramoops` `reserved-memory` node (`dts/jidu6j11-ramoops.dtsi`, address still a
  placeholder) there is no backing store, so `/sys/fs/pstore/` exists and stays
  empty. Verify with `ls /sys/fs/pstore/ramoops-0`, not just the mount point.

## 3. Device tree

`dts/jidu6j11-ramoops.dtsi` and `dts/jidu6j11-idle-states.dtsi` are includes
for the board DTS. **Both contain placeholders that must be checked on
hardware before shipping**:

- The ramoops region must sit in a reserved-memory window that is neither used
  by the kernel nor by a remoteproc. Verify against `/proc/iomem` on a booted
  device before picking the address.
- The PSCI suspend parameters and latencies are a starting point. Confirm the
  CPU actually enters the states (`/sys/devices/system/cpu/cpuidle/state*/usage`
  should increment) and that the device does not hang under load.

Do not ship the idle-states patch until the second check passes.

## 4. Package selection

`config.diffconfig` is a `diffconfig`-style fragment: it turns off the modules
the image loads but never uses (btrfs, ntfs/exfat/ext4/vfat/fuse, the USB
stack, IPsec, PPTP, L2TP, bonding, IPVS, the twelve `nf_nathelper` ALGs,
btop/htop/e2fsprogs) and turns on BBR, SQM and `luci-ssl`.

Keep `kmod-nft-offload`, `kmod-nf-flow`, `kmod-ifb` and `kmod-sched-cake`.

## 5. LED defaults

Handled by `jidu6j11-tweaks` itself: `/etc/uci-defaults/90-jidu6j11` seeds
`config led` sections the first time the image boots, and only if none exist.
Today the three LEDs (`blue:status`, `green:status`, `red:status`) are
completely unused; the `reset` button already works through the existing
`/etc/rc.button/reset`, so no button config is added.

## 6. Hotplug scripts

The image ships `ath12k` hotplug scripts while the driver is `ath11k`:

- `/etc/hotplug.d/ieee80211/11-ath12k-trigger` greps `DRIVER=ath12k_pci`, which
  never matches `ath11k_pci`, so its "restart slow radios" workaround is inert.
- `/etc/hotplug.d/firmware/11-ath12k-caldata` only has an `askey,sbe1v1k` case
  and falls through to `*) exit 1` for `jiorouter,ax6000-jidu6j11`.

Either delete both from the fork's `files/` tree (they come from
`wifi-scripts`/the fork overlay), or rename and port the trigger to
`ath11k_pci`. Verify Wi-Fi still associates after removal.

## 7. Vermagic and the package feed

Rebuild the **entire image at one commit** — kernel, rootfs and packages. The
current image has a kernel built at `r35861+927-7b7cf1454a` and a rootfs at
`r35553+2591-fdb162fb81`, which is the real cause of the kmod/vermagic
failures. Then publish the package feed from that same commit and point
`/etc/apk/repositories.d/customfeeds.list` at it. Pinning only the rootfs
revision does not fix this.

## 8. Verify

Run the checks in the plan's Phase 4 against the flashed image. The two that
matter most for stability:

```
ls /sys/devices/system/cpu/cpuidle/ | grep -c state   # > 0
test -d /sys/fs/pstore && echo pstore-ok
```

Do not edit `scripts/flash.sh` or the `platform.sh` constants. If a change
ever requires it, change every copy and `docs/HOW_IT_WORKS.md` together, and
re-verify against the stock `/proc/mtd` first. `scripts/check-invariants.sh`
fails if the copies diverge.