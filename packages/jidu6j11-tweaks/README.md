# jidu6j11-tweaks

The complete configuration surface for the Jio AX6000 (JIDU6J11). Every value
the firmware used to bake into the filesystem is now a UCI option here.

Because `/etc/config/jidu6j11` is installed in `/rom`:

- `firstboot` (factory reset) restores the shipped defaults;
- a settings-keeping `sysupgrade` preserves the user's edits;
- the generated `/etc/sysctl.d/99-jidu6j11.conf` is rewritten from UCI on every
  boot and is never kept across an upgrade.

## Resolution order

For each tunable the init script resolves, in order:

1. `jidu6j11.override.<key>` — explicit override;
2. `jidu6j11.<active profile>.<key>` — the profile selected by
   `jidu6j11.settings.profile`;
3. `jidu6j11.default.<key>`.

A value of `auto` means "leave the kernel's own default alone".

## Profiles

| Section | Purpose |
| :--- | :--- |
| `profile default` | OpenWrt and kernel defaults. Shipped active. |
| `profile low_memory` | The previous build's aggressive values. |

Switch with one option:

```sh
uci set jidu6j11.settings.profile='low_memory'
uci commit jidu6j11
/etc/init.d/jidu6j11 reload
```

Profiles are ordinary sections. Copy `default` under a new name to add your own.

## Sections

| Section | Options |
| :--- | :--- |
| `settings` | `enabled`, `profile` |
| `profile <name>` | `tcp_rmem`, `tcp_wmem`, `tcp_mem`, `netdev_max_backlog`, `congestion`, `default_qdisc`, `swappiness`, `vfs_cache_pressure`, `min_free_kbytes`, `conntrack_*` |
| `override` | any key from a profile; wins over the profile |
| `cpu` | `enabled`, `profile` (eco/balanced/performance/keep/none; default performance), `governor`, `min_freq`, `max_freq` (blank = profile range), `boost` |
| `zram` | `enabled`, `size_percent`, `size_mb`, `compressor` (lz4/lz4hc/zstd) |
| `flow` | `enabled`, `offload`, `offload_hw` |
| `log` | `enabled`, `log_size`, `persistent`, `interval` |
| `debug` | `enabled`, `kernel_panic`, `panic_on_warn`, `harvest_pstore` |
| `thermal` | `enabled`, `temp_low`, `temp_high`, `temp_max`, `freq_high`, `freq_max`, `interval` |
| `schedule` | `enabled`, `night_start`, `night_end`, `night_max_freq` |
| `watchdog` | `enabled`, `timeout` |
| `wireless` | seed-only: `country`, `txpower_2g/5g`, `htmode_2g/5g`, `encryption`, `pmf` |
| `ipv6` | seed-only: `lan_ip6assign`, `ra` |

## Behaviour worth knowing

- **Seed-only sections.** `wireless` and `ipv6` are applied once by
  `/etc/uci-defaults/90-jidu6j11`, and only where the target option is still
  unset. Existing radio and network settings are never overwritten, so this
  cannot fight a user's own LuCI changes.
- **CPU floor.** `cpu.min_freq` defaults to the 936000 hardware floor via the
  profile. This is what lets the CPU downclock at idle and lets the cpufreq
  cooling device use its full range under a thermal trip. Pinning it at
  1.8 GHz leaves only one usable throttling step.
- **Thermal guard (opt-in, default off).** `/usr/sbin/jidu6j11-thermal` runs
  under procd and, when `thermal.enabled=1`, lowers `scaling_max_freq` at
  `temp_high` (85 °C) and again at `temp_max` (95 °C), restoring the profile
  ceiling below `temp_low` (70 °C). It never writes `scaling_min_freq`. Off by
  default so the kernel's own 110/120 °C trips are the only throttle, exactly
  as in official OpenWrt.
- **Night schedule (opt-in, default off).** Between `night_start` and
  `night_end` the ceiling is lowered to `night_max_freq`. Idle is already at
  the floor, so this only affects background load.
- **cpufreq interaction.** When the downstream `cpufreq` package is present,
  `cpu.profile` is written into `cpufreq.settings.profile` and re-applied on
  boot. Use `profile keep` to adopt whatever cpufreq already has, or `none` to
  leave it alone.
- **zram.** The compressor is only changed when the swap device holds no data;
  otherwise the change is skipped with a log message.
- **Watchdog.** procd owns `/dev/watchdog0`. This package never opens a second
  watchdog; it only adjusts the timeout when the driver exposes a writable one.
- **Flow offload and SQM conflict.** Enabling SQM requires turning
  `flow.offload` off, because offloading bypasses the qdisc.
- **IPv6 is a check, not a rewrite.** The init script logs a warning when LAN
  advertises IPv6 with no upstream default route; it does not modify your
  network configuration.

## Inspecting the result

```sh
uci show jidu6j11
cat /etc/sysctl.d/99-jidu6j11.conf      # generated, do not edit
logread | grep jidu6j11
/etc/init.d/jidu6j11 reload             # re-apply after an edit
```