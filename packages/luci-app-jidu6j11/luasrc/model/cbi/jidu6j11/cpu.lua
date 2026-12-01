-- SPDX-License-Identifier: GPL-2.0-only
-- CPU frequency profile and floor.

local sys = require "luci.sys"

local m, s, o, v

m = Map("jidu6j11", translate("JIDU6J11 Tweaks: CPU"),
	translate("The profile name is written into cpufreq when that package is present. " ..
		"The floor is applied directly, so the cpufreq cooling device can use its full range " ..
		"under a thermal trip."))

m.apply_on_parse = true
m.on_after_commit = function()
	sys.call("/etc/init.d/jidu6j11 reload >/dev/null 2>&1")
end

s = m:section(NamedSection, "cpu", "cpu")
s.addremove = false
s.anonymous = true

v = s:option(Flag, "enabled", translate("Enable"))
v.default = "1"
v.rmempty = false

v = s:option(ListValue, "profile", translate("Profile"))
v:value("eco",         translate("Eco (936-1200 MHz)"))
v:value("balanced",    translate("Balanced (936-1800 MHz)"))
v:value("performance", translate("Performance (936-2208 MHz)"))
v:value("keep",        translate("Keep whatever cpufreq currently has"))
v:value("none",        translate("Do not touch frequency"))
v.default = "performance"
v.rmempty = false
v.description = translate("The profile sets the range. Setting min/max below overrides it.")

v = s:option(ListValue, "governor", translate("Governor"))
v:value("schedutil",    "schedutil")
v:value("performance",  "performance")
v.default = "schedutil"

v = s:option(Value, "min_freq", translate("Minimum frequency (kHz)"))
v.datatype = "uinteger"
v.rmempty = true
v.placeholder = translate("from profile")
v.description = translate("Blank inherits the profile's floor (936000). Keeping it at the " ..
	"floor is what lets thermal throttling work.")

v = s:option(Value, "max_freq", translate("Maximum frequency (kHz)"))
v.datatype = "uinteger"
v.rmempty = true
v.placeholder = translate("from profile")

v = s:option(Value, "boost", translate("Boost"))
v.default = "0"
v.datatype = "uinteger"
v.placeholder = "0"

return m