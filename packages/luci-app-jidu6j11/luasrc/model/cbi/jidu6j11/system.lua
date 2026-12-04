-- SPDX-License-Identifier: GPL-2.0-only
-- Logging, crash capture, watchdog, and one-time seed hints.

local sys = require "luci.sys"

local m, s, o

m = Map("jidu6j11", translate("JIDU6J11 Tweaks: System"),
	translate("Persistent logging and crash capture are what make an unexplained reboot diagnosable."))

m.apply_on_parse = true
m.on_after_commit = function()
	sys.call("/etc/init.d/jidu6j11 reload >/dev/null 2>&1")
end

s = m:section(NamedSection, "log", "log", translate("Logging"))
s.addremove = false
s.anonymous = true

o = s:option(Flag, "enabled", translate("Enable"))
o.default = "1"
o.rmempty = false

o = s:option(Value, "log_size", translate("Ring buffer size (KiB)"))
o.default = "512"
o.datatype = "uinteger"

o = s:option(Flag, "persistent", translate("Mirror logs to /overlay/jidu6j11-logs"))
o.default = "1"

o = s:option(Value, "interval", translate("Mirror interval (minutes)"))
o.default = "5"
o.datatype = "range(1,60)"

s = m:section(NamedSection, "debug", "debug", translate("Crash capture"))
s.addremove = false
s.anonymous = true

o = s:option(Flag, "enabled", translate("Enable"))
o.default = "1"
o.rmempty = false

o = s:option(Value, "kernel_panic", translate("Panic timeout (seconds)"))
o.default = "10"
o.datatype = "uinteger"
o.description = translate("Time allowed to flush logs after a panic before the reboot.")

o = s:option(Value, "panic_on_warn", translate("panic_on_warn"))
o.default = "0"
o.datatype = "bool"
o.description = translate("Leave at 0. Setting 1 turns kernel warnings into reboots.")

o = s:option(Value, "panic_on_oops", translate("panic_on_oops"))
o.default = "0"
o.datatype = "bool"
o.description = translate("OpenWrt defaults to 1, which turns any kernel oops into a " ..
	"reboot after the panic timeout. 0 lets the oops be logged and survived.")

o = s:option(Flag, "harvest_pstore", translate("Save /sys/fs/pstore after a crash"))
o.default = "1"

s = m:section(NamedSection, "thermal", "thermal", translate("Thermal guard"))
s.addremove = false
s.anonymous = true
s.description = translate("Lowers the CPU ceiling when the SoC heats up and restores it " ..
	"after the temperature falls below the low threshold. The frequency floor is never " ..
	"touched, so idle downclocking keeps working.")

o = s:option(Flag, "enabled", translate("Enable"))
o.default = "0"
o.rmempty = false

o = s:option(Value, "temp_low", translate("Restore ceiling below (C)"))
o.default = "70"
o.datatype = "uinteger"

o = s:option(Value, "temp_high", translate("Cap to freq_high at (C)"))
o.default = "85"
o.datatype = "uinteger"

o = s:option(Value, "temp_max", translate("Cap to freq_max at (C)"))
o.default = "95"
o.datatype = "uinteger"

o = s:option(Value, "freq_high", translate("Hot ceiling (kHz)"))
o.default = "1800000"
o.datatype = "uinteger"

o = s:option(Value, "freq_max", translate("Hottest ceiling (kHz)"))
o.default = "936000"
o.datatype = "uinteger"

o = s:option(Value, "interval", translate("Sample interval (s)"))
o.default = "5"
o.datatype = "range(1,60)"

s = m:section(NamedSection, "schedule", "schedule", translate("Night schedule"))
s.addremove = false
s.anonymous = true
s.description = translate("Optional nightly ceiling. Idle already drops to 936 MHz, so this " ..
	"only affects background load overnight.")

o = s:option(Flag, "enabled", translate("Enable"))
o.default = "0"
o.rmempty = false

o = s:option(Value, "night_start", translate("Night starts (HHMM)"))
o.default = "2300"
o.datatype = "range(0,2359)"

o = s:option(Value, "night_end", translate("Night ends (HHMM)"))
o.default = "0700"
o.datatype = "range(0,2359)"

o = s:option(Value, "night_max_freq", translate("Night ceiling (kHz)"))
o.default = "1800000"
o.datatype = "uinteger"

s = m:section(NamedSection, "watchdog", "watchdog", translate("Watchdog"))
s.addremove = false
s.anonymous = true

o = s:option(Flag, "enabled", translate("Enable"))
o.default = "1"
o.rmempty = false

o = s:option(Value, "timeout", translate("Timeout (seconds)"))
o.default = "30"
o.datatype = "uinteger"
o.description = translate("procd owns /dev/watchdog0. This only changes the timeout when " ..
	"the driver exposes a writable one; it never opens a second watchdog.")

s = m:section(NamedSection, "wireless", "wireless", translate("Wi-Fi seed values"))
s.addremove = false
s.anonymous = true
s.description = translate("Applied once, on first boot and after a factory reset, and only " ..
	"where the option is still unset. Existing radio settings are never overwritten. " ..
	"Every radio is also brought up automatically as an open AP so the device is " ..
	"reachable without Ethernet.")
o = s:option(Flag, "enabled", translate("Bring radios up on a fresh install"))
o.default = "1"
o.rmempty = false

o = s:option(Value, "ssid", translate("Default SSID"))
o.default = "Openwrt"
o.datatype = "maxlength(32)"
o.description = translate("Used only for the automatically created open AP. No password is set, " ..
	"so change the SSID or add encryption in Network > Wireless afterwards.")

o = s:option(Value, "country", translate("Regulatory country"))
o.default = "IN"
o.datatype = "maxlength(2)"

o = s:option(Value, "txpower_2g", translate("2.4 GHz txpower (dBm)"))
o.default = "20"
o.datatype = "uinteger"

o = s:option(Value, "txpower_5g", translate("5 GHz txpower (dBm)"))
o.default = "23"
o.datatype = "uinteger"

o = s:option(ListValue, "htmode_2g", translate("2.4 GHz HT mode"))
o:value("HE20", "HE20")
o:value("HE40", "HE40")
o.default = "HE20"

o = s:option(ListValue, "htmode_5g", translate("5 GHz HT mode"))
o:value("HE80", "HE80")
o:value("HE160", "HE160")
o.default = "HE160"

o = s:option(ListValue, "encryption", translate("Encryption seed"))
o:value("sae-mixed", translate("WPA2/WPA3 mixed"))
o:value("sae", translate("WPA3 only"))
o:value("psk2", translate("WPA2 only"))
o.default = "sae-mixed"

o = s:option(Value, "pmf", translate("Protected management frames"))
o.default = "1"
o.datatype = "uinteger"

s = m:section(NamedSection, "ipv6", "ipv6", translate("IPv6 seed values"))
s.addremove = false
s.anonymous = true
s.description = translate("Seed-only. The init script warns when LAN advertises IPv6 but the " ..
	"uplink has no default IPv6 route; it never rewrites your network config.")

o = s:option(Value, "lan_ip6assign", translate("LAN IPv6 prefix length (0 = off)"))
o.default = "0"
o.datatype = "uinteger"

o = s:option(ListValue, "ra", translate("Router advertisement"))
o:value("disabled", translate("Disabled"))
o:value("server", translate("Server"))
o.default = "disabled"

return m