-- SPDX-License-Identifier: GPL-2.0-only
-- General: profile selection and per-key overrides.

local sys = require "luci.sys"
local http = require "luci.http"
local dispatcher = require "luci.dispatcher"

local m, s, o

m = Map("jidu6j11", translate("JIDU6J11 Tweaks"),
	translate("Every tunable for the Jio AX6000 (JIDU6J11). Nothing here is hard-coded: " ..
		"an empty override inherits from the active profile, and a value of " ..
		"'auto' leaves the kernel default alone."))

m.apply_on_parse = true
m.on_after_commit = function()
	sys.call("/etc/init.d/jidu6j11 reload >/dev/null 2>&1")
end

s = m:section(NamedSection, "settings", "settings", translate("Settings"))
s.addremove = false
s.anonymous = true

o = s:option(Flag, "enabled", translate("Enable"))
o.default = "1"
o.rmempty = false

o = s:option(ListValue, "profile", translate("Active profile"))
o:value("default", translate("Default (OpenWrt and kernel values)"))
o:value("low_memory", translate("Low memory (previous build values)"))
o.default = "default"
o.rmempty = false
o.description = translate("The profile supplies the TCP buffer, conntrack, swappiness and " ..
	"cache-pressure defaults. Profiles are plain sections in /etc/config/jidu6j11 and can " ..
	"be copied and edited.")

o = s:option(Button, "_reset", translate("Restore factory defaults"))
o.inputtitle = translate("Reset to defaults")
o.inputstyle = "reset"
o.write = function()
	sys.call("cp /rom/etc/config/jidu6j11 /etc/config/jidu6j11 2>/dev/null")
	sys.call("/etc/init.d/jidu6j11 reload >/dev/null 2>&1")
	http.redirect(dispatcher.build_url("admin", "system", "jidu6j11", "general"))
end

s = m:section(NamedSection, "override", "override", translate("Overrides"))
s.addremove = false
s.anonymous = true
s.description = translate("Leave a field empty to inherit the value from the active profile.")

local function val(name, title)
	local v = s:option(Value, name, title)
	v.rmempty = true
	v.placeholder = translate("inherit")
	return v
end

val("tcp_rmem",           translate("TCP receive buffer (min default max)"))
val("tcp_wmem",           translate("TCP send buffer (min default max)"))
val("tcp_mem",            translate("TCP memory pages (min pressure max)"))
val("netdev_max_backlog", translate("Network device backlog"))
val("congestion",         translate("TCP congestion control"))
val("default_qdisc",      translate("Default queueing discipline"))
val("tcp_mtu_probing",    translate("TCP MTU probing (0=off, 1=on, 2=always)"))
val("swappiness",         translate("vm.swappiness"))
val("vfs_cache_pressure", translate("vm.vfs_cache_pressure"))
val("min_free_kbytes",    translate("vm.min_free_kbytes"))
val("conntrack_established", translate("Conntrack: established timeout (s)"))
val("conntrack_time_wait",   translate("Conntrack: TIME_WAIT timeout (s)"))
val("conntrack_fin_wait",    translate("Conntrack: FIN_WAIT timeout (s)"))
val("conntrack_close_wait",  translate("Conntrack: CLOSE_WAIT timeout (s)"))
val("conntrack_udp",         translate("Conntrack: UDP timeout (s)"))
val("conntrack_udp_stream",  translate("Conntrack: UDP stream timeout (s)"))
val("conntrack_checksum",    translate("Conntrack: checksum validation (0 or 1)"))

return m